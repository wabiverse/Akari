/* -----------------------------------------------------------------
 * :: :  A  K  A  R  I  :                                         ::
 * -----------------------------------------------------------------
 * Redistribution  and  use  in  source  and  binary  forms, with or
 * without  modification,  are permitted provided that the following
 * conditions are met:
 *
 * 1. Redistributions of source code must retain the above copyright
 *    notice, this list of conditions and the following disclaimer.
 *
 * 2. Redistributions  in  binary  form  must  reproduce  the  above
 *    copyright  notice,  this  list of conditions and the following
 *    disclaimer   in   the  documentation  and/or  other  materials
 *    provided with the distribution.
 *
 * 3. Neither the name of  the copyright holder nor the names of its
 *    contributors  may  be  used  to  endorse  or  promote products
 *    derived  from  this  software  without  specific prior written
 *    permission.
 *
 * THIS   SOFTWARE   IS   PROVIDED  BY  THE  COPYRIGHT  HOLDERS  AND
 * CONTRIBUTORS  "AS  IS"  AND  ANY  EXPRESS  OR IMPLIED WARRANTIES,
 * INCLUDING,   BUT  NOT  LIMITED  TO,  THE  IMPLIED  WARRANTIES  OF
 * MERCHANTABILITY   AND   FITNESS  FOR  A  PARTICULAR  PURPOSE  ARE
 * DISCLAIMED.   IN   NO   EVENT   SHALL  THE  COPYRIGHT  HOLDER  OR
 * CONTRIBUTORS  BE  LIABLE  FOR  ANY  DIRECT, INDIRECT, INCIDENTAL,
 * SPECIAL,  EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT
 * LIMITED  TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF
 * USE,  DATA,  OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED
 * AND  ON  ANY  THEORY  OF  LIABILITY,  WHETHER IN CONTRACT, STRICT
 * LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN
 * ANY  WAY  OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE
 * POSSIBILITY OF SUCH DAMAGE.
 *
 *                               Copyright (C) 2026 Wabi Foundation.
 *                                              All rights reserved.
 * -----------------------------------------------------------------
 *  . x x x . o o o . x x x . : : : .    o  x  o    . : : : .
 * ----------------------------------------------------------------- */

import AkariCore
import Foundation
import HdAkari
import HydraKit
#if canImport(AVFoundation)
  import AVFoundation
#endif

public extension Akari
{
  /// The timeline plays at the scene's frame rate between its start and end, with the stage's soundtrack in time.
  final class Playback: @unchecked Sendable
  {
    public weak var hydra: Hydra.RenderEngine?
    public weak var akari: Akari.RenderEngine?

    /// Called on the frame queue before a frame that shows another time than the one before it.
    public var onTime: (@Sendable (UsdStage, Double) -> Void)?
    private var shownTime = Double.nan

    private let lock = NSLock()
    private var direction = 0.0
    private var _range: ClosedRange<Double>
    private var _frameRate: Double
    private var _timeCodesPerSecond: Double
    private var _speed = 1.0
    private var pendingSeek: Double?
    private var epoch = 0

    private var anchor: (timeCode: Double, uptime: Double, epoch: Int)?
    private var audible = false
    private var soundtrack: Soundtrack?

    public init(hydra: Hydra.RenderEngine,
                akari: Akari.RenderEngine)
    {
      self.hydra = hydra
      self.akari = akari
      let info = Pixar.HdAkariInspectStage(hydra.stage)
      let timeCodesPerSecond = info.timeCodesPerSecond > 0 ? info.timeCodesPerSecond : 24
      _range = Self.range(info, authored: hydra.stage.HasAuthoredTimeCodeRange())
      _frameRate = info.framesPerSecond > 0 ? info.framesPerSecond : timeCodesPerSecond
      _timeCodesPerSecond = timeCodesPerSecond
      let path = String(info.soundtrack)
      soundtrack = path.isEmpty ? nil : Soundtrack(url: URL(fileURLWithPath: path),
                                                   startTimeCode: info.soundtrackStartTimeCode,
                                                   mediaOffset: info.soundtrackMediaOffset,
                                                   gain: info.soundtrackGain,
                                                   timeCodesPerSecond: timeCodesPerSecond)
    }

    /// Takes the range, rate and soundtrack of the stage the viewport shows now, on the frame queue.
    public func adoptStage()
    {
      guard let hydra else { return }
      let info = Pixar.HdAkariInspectStage(hydra.stage)
      let timeCodesPerSecond = info.timeCodesPerSecond > 0 ? info.timeCodesPerSecond : 24
      silence()
      anchor = nil
      let path = String(info.soundtrack)
      soundtrack = path.isEmpty ? nil : Soundtrack(url: URL(fileURLWithPath: path),
                                                   startTimeCode: info.soundtrackStartTimeCode,
                                                   mediaOffset: info.soundtrackMediaOffset,
                                                   gain: info.soundtrackGain,
                                                   timeCodesPerSecond: timeCodesPerSecond)
      lock.withLock
      {
        direction = 0
        _range = Self.range(info, authored: hydra.stage.HasAuthoredTimeCodeRange())
        _frameRate = info.framesPerSecond > 0 ? info.framesPerSecond : timeCodesPerSecond
        _timeCodesPerSecond = timeCodesPerSecond
        epoch += 1
      }

      hydra.currentTimeCode = range.lowerBound

      // The probes bake ahead for the new stage's sun, just as they do for the stage a launch opens.
      planSunBakes(hydra.stage)
    }

    /// The range a stage plays, which is the output's default range when the stage authors none, as the timeline shows.
    private static func range(_ info: Pixar.HdAkariStageInfo,
                              authored: Bool) -> ClosedRange<Double>
    {
      guard authored
      else
      {
        let output = OutputSettings()
        return Double(output.frameStart) ... Double(output.frameEnd)
      }

      return info.startTimeCode ... max(info.endTimeCode, info.startTimeCode)
    }

    public var isPlaying: Bool
    {
      lock.withLock { direction != 0 }
    }

    public var isReversed: Bool
    {
      lock.withLock { direction < 0 }
    }

    public var hasSoundtrack: Bool
    {
      soundtrack != nil
    }

    /// The frames played, with the start and end inclusive.
    public var range: ClosedRange<Double>
    {
      get { lock.withLock { _range } }
      set { lock.withLock { _range = newValue } }
    }

    /// The frames each second is cut into. More of them play the same animation more smoothly.
    public var frameRate: Double
    {
      get { lock.withLock { _frameRate } }
      set
      {
        lock.withLock
        {
          _frameRate = newValue
          epoch += 1
        }
      }
    }

    /// How fast the animation plays against the stage's own rate, such as 0.5 for half speed. The soundtrack follows
    /// it.
    public var speed: Double
    {
      get { lock.withLock { _speed } }
      set
      {
        lock.withLock
        {
          _speed = max(newValue, 0.01)
          epoch += 1
        }
      }
    }

    /// The stage's time codes per second, which is how fast its animation runs.
    public var timeCodesPerSecond: Double
    {
      get { lock.withLock { _timeCodesPerSecond } }
      set
      {
        lock.withLock
        {
          _timeCodesPerSecond = newValue
          epoch += 1
        }
      }
    }

    /// How loud every soundtrack plays, from 0 to 1.
    public static var volume: Double
    {
      get { levelLock.withLock { level } }
      set { levelLock.withLock { level = min(max(newValue, 0), 1) } }
    }

    private static let levelLock = NSLock()
    private nonisolated(unsafe) static var level = 1.0

    /// The current frame, including a seek that has not been applied yet.
    public var frame: Double
    {
      lock.withLock { pendingSeek } ?? hydra?.currentTimeCode ?? 0
    }

    /// The frame the viewport shows, which a seek only reaches once a frame is drawn there.
    public var shownFrame: Double
    {
      hydra?.currentTimeCode ?? 0
    }

    /// Whether a seek is waiting for the next frame to be drawn.
    public var isSeeking: Bool
    {
      lock.withLock { pendingSeek != nil }
    }

    public func play(reverse: Bool = false)
    {
      lock.withLock
      {
        direction = reverse ? -1 : 1
        epoch += 1
      }
    }

    public func pause()
    {
      lock.withLock { direction = 0 }
    }

    /// Plays, or pauses when it is already playing that way.
    public func toggle(reverse: Bool = false)
    {
      lock.withLock
      {
        direction = direction == (reverse ? -1 : 1) ? 0 : reverse ? -1 : 1
        epoch += 1
      }
    }

    public func seek(to frame: Double)
    {
      lock.withLock
      {
        pendingSeek = frame
        epoch += 1
      }
    }

    public func jump(toEnd: Bool)
    {
      let range = range
      seek(to: toEnd ? range.upperBound : range.lowerBound)
    }

    public func step(by frames: Int)
    {
      seek(to: frame.rounded(.down) + Double(frames))
    }

    /// The first frame each of the stage's authored light probes shows.
    public static func probeBakeTimes(_ stage: UsdStage) -> [Double]
    {
      var times = [Double](repeating: 0, count: 16)
      let count = times.withUnsafeMutableBufferPointer { Int(Pixar.HdAkariProbeBakeTimes(stage, $0.baseAddress!, 16)) }
      return Array(times.prefix(count))
    }

    /// Gives the light probes every sun direction in the stage, so they can bake them before playback.
    public func planSunBakes(_ stage: UsdStage)
    {
      let capacity = Akari.LightProbes.maxSunBakes
      var directions = [Float](repeating: 0, count: capacity * 3)
      let count = directions.withUnsafeMutableBufferPointer
      {
        Int(Pixar.HdAkariSunDirections(stage,
                                       $0.baseAddress!,
                                       Int32(capacity),
                                       Akari.LightProbes.sunSpacingDegrees))
      }
      let suns = (0 ..< count).map
      {
        SIMD3(directions[$0 * 3], directions[$0 * 3 + 1], directions[$0 * 3 + 2])
      }
      akari?.labfx.lightProbes.plannedSunDirections = suns.isEmpty ? skySuns(stage, capacity: capacity) : suns
    }

    /// Returns where the default sky's sun and moon stand along its keyed heights and azimuths.
    private func skySuns(_ stage: UsdStage,
                         capacity: Int) -> [SIMD3<Float>]
    {
      guard let settings = Akari.StageWorld.settingsPath(stage) else { return [] }

      let prim = stage.GetPrimAtPath(settings)
      let sun = prim.attributes.akari.sun
      let keys = Set(sun.height.timeSamples + sun.azimuth.timeSamples).sorted()
      guard keys.count > 1, let first = keys.first, let last = keys.last else { return [] }

      let zUp = UsdGeom.getUpAxis(for: stage) == .z
      let spacing = cos(Float(Akari.LightProbes.sunSpacingDegrees) * .pi / 180)
      var light = LightSettings()
      var suns: [SIMD3<Float>] = []

      for time in stride(from: first,
                         through: last,
                         by: 1) where suns.count < capacity
      {
        let world = prim.at(time).akari.sun
        light.sunHeight = world.height ?? light.sunHeight
        light.sunAzimuth = world.azimuth.map { $0 * .pi / 180 } ?? light.sunAzimuth

        let sky = light.moonIsUp ? light.moonDirection : light.sunDirection
        let sun = zUp ? SIMD3(sky.x, -sky.z, sky.y) : sky
        if !suns.contains(where: { Akari.Math.dot($0, sun) > spacing }) { suns.append(sun) }
      }

      return suns
    }

    /// Bakes the light probes at `times` as the stage loads, then comes back, so playback never waits on a bake.
    public func prebakeProbes(at times: [Double]) async
    {
      guard !times.isEmpty, let akari, let hydra else { return }
      let home = hydra.currentTimeCode
      let began = ProcessInfo.processInfo.systemUptime
      defer { print("[akari] light probes baked at \(times.map { Int($0) }) in \(String(format: "%.1f", ProcessInfo.processInfo.systemUptime - began)) s") }
      for time in times
      {
        seek(to: time)
        let deadline = ProcessInfo.processInfo.systemUptime + 120

        // A few frames are drawn there first, so the probes it shows have been seen.
        while hydra.currentTimeCode != time, ProcessInfo.processInfo.systemUptime < deadline
        {
          try? await Task.sleep(for: .milliseconds(20))
        }

        let seen = akari.viewportFrames + 3
        while akari.viewportFrames < seen, ProcessInfo.processInfo.systemUptime < deadline
        {
          try? await Task.sleep(for: .milliseconds(20))
        }
        while akari.labfx.lightProbes.isBaking, ProcessInfo.processInfo.systemUptime < deadline
        {
          try? await Task.sleep(for: .milliseconds(100))
        }
      }

      seek(to: home)
    }

    /// Moves time along, on the frame queue before each frame.
    func advance()
    {
      guard let hydra else { return }

      defer
      {
        if hydra.currentTimeCode != shownTime
        {
          shownTime = hydra.currentTimeCode
          onTime?(hydra.stage, shownTime)
        }
      }

      soundtrack?.setVolume(Self.volume)
      let (direction, range, frameRate, rate, seek, epoch) = lock.withLock
      {
        defer { pendingSeek = nil }
        // A slower speed runs the time codes slower, and the frame rate still cuts each wall-clock second into that
        // many frames.
        return (self.direction, _range, _frameRate, _timeCodesPerSecond * _speed, pendingSeek, self.epoch)
      }

      if let seek { hydra.currentTimeCode = seek }
      akari?.labfx.isPlaying = direction != 0

      guard direction != 0, rate > 0, frameRate > 0
      else
      {
        anchor = nil
        silence()
        return
      }

      // Time codes run at the stage's own rate, and the frame rate only decides how many frames show along the way,
      // like a render.
      let step = rate / frameRate
      let end = range.upperBound + step

      let now = ProcessInfo.processInfo.systemUptime
      if anchor?.epoch != epoch
      {
        var start = hydra.currentTimeCode
        if start < range.lowerBound
          || start >= end
        {
          start = direction > 0 ? range.lowerBound : range.upperBound
        }
        restart(at: start,
                now: now,
                epoch: epoch,
                forward: direction > 0,
                rate: rate)
      }

      guard let anchor else { return }

      var t = anchor.timeCode + direction * (now - anchor.uptime) * rate
      if t >= end
      {
        t = range.lowerBound + (t - end).truncatingRemainder(dividingBy: end - range.lowerBound)
        restart(at: t,
                now: now,
                epoch: epoch,
                forward: true,
                rate: rate)
      }
      else if t < range.lowerBound
      {
        t = range.upperBound - (range.lowerBound - t).truncatingRemainder(dividingBy: end - range.lowerBound)
        restart(at: t,
                now: now,
                epoch: epoch,
                forward: false,
                rate: rate)
      }

      let frame = range.lowerBound + ((t - range.lowerBound) / step + 1e-6).rounded(.down) * step
      hydra.currentTimeCode = min(frame, range.upperBound)
      akari?.labfx.playbackFrame = Int((hydra.currentTimeCode / step).rounded())
    }

    private func restart(at timeCode: Double,
                         now: Double,
                         epoch: Int,
                         forward: Bool,
                         rate: Double)
    {
      anchor = (timeCode, now, epoch)
      if forward, let soundtrack
      {
        soundtrack.play(at: timeCode, frameRate: rate)
        audible = true
      }
      else
      {
        silence()
      }
    }

    private func silence()
    {
      guard audible else { return }
      audible = false
      soundtrack?.stop()
    }
  }
}

#if canImport(AVFoundation)

  /// The stage's soundtrack, decoded whole up front so a seek lands on the exact sample.
  private final class Soundtrack: @unchecked Sendable
  {
    private let queue = DispatchQueue(label: "akari.soundtrack")
    private let url: URL
    private let startTimeCode: Double
    private let mediaOffset: Double
    private let gain: Float
    private let timeCodesPerSecond: Double

    private var pcm: AVAudioPCMBuffer?
    private var engine: AVAudioEngine?
    private var player = AVAudioPlayerNode()
    private var varispeed = AVAudioUnitVarispeed()
    /// Where it was started and when, so that it can go on from there on another output.
    private var started: (timeCode: Double, frameRate: Double, at: Date)?
    private var watcher: (any NSObjectProtocol)?
    #if os(macOS)
      private var outputWatch: Akari.SoundOutput.Watch?
    #endif
    /// The volume as it was last set, on the frame queue, and as it plays, on the soundtrack's own.
    private var asked = 1.0
    private var volume: Float = 1

    init?(url: URL,
          startTimeCode: Double,
          mediaOffset: Double,
          gain: Double,
          timeCodesPerSecond: Double)
    {
      guard FileManager.default.fileExists(atPath: url.path) else { return nil }
      self.url = url
      self.startTimeCode = startTimeCode
      self.mediaOffset = mediaOffset
      self.gain = Float(gain)
      self.timeCodesPerSecond = timeCodesPerSecond
      queue.async { self.decode() }
      #if os(macOS)
        outputWatch = Akari.SoundOutput.Watch(on: queue)
        { [weak self] in
          self?.followOutput()
        }
      #endif
    }

    deinit
    {
      if let watcher { NotificationCenter.default.removeObserver(watcher) }
    }

    /// Moves the sound to the output the system uses now, going on from where it was. The old engine keeps the last
    /// output's channels, so a new one is made for this one.
    private func followOutput()
    {
      #if os(macOS)
        if let engine, engine.isRunning, engine.outputNode.auAudioUnit.deviceID == Akari.SoundOutput.current { return }
      #endif

      let playing = started
      if let watcher { NotificationCenter.default.removeObserver(watcher) }
      watcher = nil
      engine?.stop()
      engine = nil
      player = AVAudioPlayerNode()
      varispeed = AVAudioUnitVarispeed()

      guard let playing else { return }

      let passed = Date().timeIntervalSince(playing.at) * playing.frameRate
      play(at: playing.timeCode + passed, frameRate: playing.frameRate)
    }

    private func decode()
    {
      guard
        let file = try? AVAudioFile(forReading: url),
        let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat,
                                      frameCapacity: AVAudioFrameCount(file.length)),
        (try? file.read(into: buffer)) != nil
      else { return }
      pcm = buffer
    }

    func play(at timeCode: Double,
              frameRate: Double)
    {
      queue.async
      { [self] in
        started = (timeCode, frameRate, Date())
        guard let pcm, start(pcm.format) else { return }

        player.stop()
        let speed = frameRate / timeCodesPerSecond
        varispeed.rate = Float(speed)
        player.volume = gain * volume

        let position = (timeCode - startTimeCode) / timeCodesPerSecond + mediaOffset
        let first = AVAudioFramePosition(max(position, 0) * pcm.format.sampleRate)
        guard first < AVAudioFramePosition(pcm.frameLength),
              let rest = Self.tail(of: pcm,
                                   from: first) else { return }
        player.scheduleBuffer(rest)
        if position < 0
        {
          let delay = AVAudioTime.hostTime(forSeconds: -position / speed)
          player.play(at: AVAudioTime(hostTime: mach_absolute_time() + delay))
        }
        else
        {
          player.play()
        }
      }
    }

    func stop()
    {
      queue.async
      { [self] in
        started = nil
        player.stop()
      }
    }

    /// Changes how loud it plays without starting it again.
    func setVolume(_ level: Double)
    {
      guard level != asked else { return }

      asked = level
      queue.async
      { [self] in
        volume = Float(level)
        player.volume = gain * volume
      }
    }

    private func start(_ format: AVAudioFormat) -> Bool
    {
      if let engine, engine.isRunning { return true }
      let engine = engine ?? AVAudioEngine()
      if self.engine == nil
      {
        #if os(macOS)
          Akari.SoundOutput.use(engine)
        #endif
        engine.attach(player)
        engine.attach(varispeed)
        engine.connect(player,
                       to: varispeed,
                       format: format)
        engine.connect(varispeed,
                       to: engine.mainMixerNode,
                       format: format)
        self.engine = engine
        watcher = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange,
                                                         object: engine,
                                                         queue: nil)
        { [weak self] _ in
          guard let self else { return }

          queue.async { self.followOutput() }
        }
      }

      return (try? engine.start()) != nil
    }

    private static func tail(of pcm: AVAudioPCMBuffer,
                             from first: AVAudioFramePosition) -> AVAudioPCMBuffer?
    {
      let count = AVAudioFrameCount(AVAudioFramePosition(pcm.frameLength) - first)
      guard
        let tail = AVAudioPCMBuffer(pcmFormat: pcm.format, frameCapacity: count),
        let source = pcm.floatChannelData,
        let target = tail.floatChannelData
      else { return nil }
      tail.frameLength = count
      let stride = pcm.stride
      for channel in 0 ..< Int(pcm.format.channelCount)
      {
        let offset = pcm.format.isInterleaved ? Int(first) * stride : Int(first)
        let length = pcm.format.isInterleaved ? Int(count) * stride : Int(count)
        target[channel].update(from: source[channel] + offset, count: length)
        if pcm.format.isInterleaved { break }
      }

      return tail
    }
  }

#else

  private final class Soundtrack: @unchecked Sendable
  {
    init?(url _: URL,
          startTimeCode _: Double,
          mediaOffset _: Double,
          gain _: Double,
          timeCodesPerSecond _: Double)
    {
      nil
    }

    func play(at _: Double,
              frameRate _: Double) {}
    func stop() {}
    func setVolume(_: Double) {}
  }

#endif
