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

public extension Akari
{
  /// The timeline plays at the scene's frame rate between its start and end, with the stage's sounds in time.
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
    private let sounds = SoundPlayer()
    /// The stage's sounds are read again when play starts and after one is edited.
    private var soundsAreStale = true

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
      sounds.adopt(StageSound.read(hydra.stage))
    }

    /// Takes the range, rate and soundtrack of the stage the viewport shows now, on the frame queue.
    public func adoptStage()
    {
      guard let hydra else { return }
      let info = Pixar.HdAkariInspectStage(hydra.stage)
      let timeCodesPerSecond = info.timeCodesPerSecond > 0 ? info.timeCodesPerSecond : 24
      silence()
      anchor = nil
      sounds.adopt(StageSound.read(hydra.stage))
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

    /// How fast the animation plays against the stage's own rate, such as 0.5 for half speed. The sounds follow it.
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

    /// How loud every stage's sounds play, from 0 to 1.
    public static var volume: Double
    {
      get { levelLock.withLock { levels.volume } }
      set { levelLock.withLock { levels.volume = min(max(newValue, 0), 1) } }
    }

    /// What sounds that stand in the scene are placed for.
    public static var listening: Listening
    {
      get { levelLock.withLock { levels.listening } }
      set { levelLock.withLock { levels.listening = newValue } }
    }

    private static let levelLock = NSLock()
    private nonisolated(unsafe) static var levels = SoundPlayer.Levels()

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
        soundsAreStale = true
        epoch += 1
      }
    }

    /// Picks up a sound that was added, removed or edited, going on from the same place when the timeline is playing.
    public func soundsChanged()
    {
      lock.withLock
      {
        soundsAreStale = true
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
        soundsAreStale = true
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

      sounds.set(Self.levelLock.withLock { Self.levels })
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

      defer { moveSounds(at: hydra.currentTimeCode) }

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
      readSounds()
      guard forward, !sounds.sounds.isEmpty
      else
      {
        silence()
        return
      }

      moveSounds(at: timeCode)
      sounds.play(at: timeCode,
                  rate: rate,
                  timeCodesPerSecond: timeCodesPerSecond,
                  range: range)
      audible = true
    }

    private func readSounds()
    {
      let isStale = lock.withLock
      {
        defer { soundsAreStale = false }
        return soundsAreStale
      }
      guard isStale, let hydra else { return }

      sounds.adopt(StageSound.read(hydra.stage))
    }

    /// Hears the stage's sounds from the camera the viewport looks through, where they are at a time.
    private func moveSounds(at time: Double)
    {
      guard !sounds.sounds.isEmpty, let hydra, let camera = akari?.viewportCamera else { return }

      let meters = UsdGeom.getMetersPerUnit(for: hydra.stage)
      sounds.move(StageSound.voices(sounds.sounds,
                                    on: hydra.stage,
                                    at: time,
                                    in: range),
                  ears: StageSound.Ears(view: Matrix4(camera.view),
                                        metersPerUnit: meters))
    }

    private func silence()
    {
      guard audible else { return }
      audible = false
      sounds.stop()
    }
  }
}
