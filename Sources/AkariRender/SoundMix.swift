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
#if canImport(AVFAudio)
  import AudioToolbox
  import AVFAudio
#endif

public extension Akari
{
  /// What sounds that stand somewhere in the world are placed for.
  enum Listening: String, CaseIterable, CustomStringConvertible, Sendable
  {
    /// The system says what is plugged in.
    case automatic = "Automatic"
    /// Each ear gets what a head there would hear, so sounds are also told apart above, below and behind.
    case headphones = "Headphones"
    /// Sounds are spread between the left and right speaker.
    case speakers = "Speakers"

    public var description: String
    {
      rawValue
    }
  }
}

#if canImport(AVFAudio)
  public extension Akari.Listening
  {
    var outputType: AVAudioEnvironmentOutputType
    {
      switch self
      {
        case .automatic: .auto
        case .headphones: .headphones
        case .speakers: .externalSpeakers
      }
    }
  }

  public extension Akari
  {
    /// What every sound engine shares: reading clips and keeping a mix from going past full scale.
    enum SoundTools
    {
      /// Reads a whole sound file as it was recorded.
      public static func read(_ file: URL) -> AVAudioPCMBuffer?
      {
        guard
          let source = try? AVAudioFile(forReading: file),
          let read = AVAudioPCMBuffer(pcmFormat: source.processingFormat,
                                      frameCapacity: AVAudioFrameCount(source.length)),
          (try? source.read(into: read)) != nil
        else { return nil }

        return read
      }

      /// Mixes a clip down to one channel, since only a sound with one channel can be put in a place.
      public static func mono(_ clip: AVAudioPCMBuffer,
                              rate: Double = 48000) -> AVAudioPCMBuffer?
      {
        guard
          let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1),
          let converter = AVAudioConverter(from: clip.format, to: format)
        else { return nil }

        // without this only the left channel is kept
        converter.downmix = true
        let capacity = AVAudioFrameCount(Double(clip.frameLength) * rate / clip.format.sampleRate) + 1024
        guard let made = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return nil }

        nonisolated(unsafe) var isRead = false
        nonisolated(unsafe) let input = clip
        converter.convert(to: made, error: nil)
        { _, status in
          status.pointee = isRead ? .endOfStream : .haveData
          defer { isRead = true }
          return isRead ? nil : input
        }
        return made
      }

      /// Several sounds together go far past full scale, and an output cuts off whatever is past it.
      public static func limiter() -> AVAudioUnitEffect
      {
        let limiter = AVAudioUnitEffect(audioComponentDescription: AudioComponentDescription(
          componentType: kAudioUnitType_Effect,
          componentSubType: kAudioUnitSubType_PeakLimiter,
          componentManufacturer: kAudioUnitManufacturer_Apple,
          componentFlags: 0,
          componentFlagsMask: 0
        ))
        for (parameter, seconds) in [
          (kLimiterParam_AttackTime, Float(0.004)),
          (kLimiterParam_DecayTime, Float(0.05)),
        ]
        {
          AudioUnitSetParameter(limiter.audioUnit,
                                parameter,
                                kAudioUnitScope_Global,
                                0,
                                seconds,
                                0)
        }
        return limiter
      }
    }
  }

  extension Akari
  {
    /// The sounds of a stage on one sound engine, which either plays them or mixes them into a file.
    ///
    /// It isn't safe to use from two threads at once.
    final class SoundMix
    {
      let engine = AVAudioEngine()
      private let space = AVAudioEnvironmentNode()
      private let seats: [Seat?]

      private static let stereo = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2)

      /// One sound with what it plays through.
      private struct Seat
      {
        let sound: StageSound
        let clip: AVAudioPCMBuffer
        let player = AVAudioPlayerNode()
        /// The speed of playback, which raises and lowers a sound like a tape.
        let speed = AVAudioUnitVarispeed()
        /// Where it is and how loud it is are set here.
        let mixer = AVAudioMixerNode()
      }

      /// Reads a sound's file the way the mix needs it.
      static func clip(_ sound: StageSound) -> AVAudioPCMBuffer?
      {
        guard let clip = SoundTools.read(URL(fileURLWithPath: sound.file)) else { return nil }

        return sound.isSpatial ? SoundTools.mono(clip) : clip
      }

      /// Seats the sounds that have a clip. With `offline` it renders into buffers of that many frames instead of playing.
      init(_ sounds: [StageSound],
           clips: [AVAudioPCMBuffer?],
           listening: Listening,
           offline: AVAudioFrameCount? = nil) throws
      {
        seats = zip(sounds, clips).map { sound, clip in clip.map { Seat(sound: sound, clip: $0) } }

        if let offline, let stereo = Self.stereo
        {
          try engine.enableManualRenderingMode(.offline,
                                               format: stereo,
                                               maximumFrameCount: offline)
        }
        #if os(macOS)
          if offline == nil { SoundOutput.use(engine) }
        #endif
        connect(listening: listening)
      }

      private func connect(listening: Listening)
      {
        let seats = seats.compactMap(\.self)
        var out: AVAudioNode = engine.mainMixerNode

        // a soundtrack on its own is played as it was mixed
        if seats.count > 1
        {
          let limiter = SoundTools.limiter()
          let mix = AVAudioMixerNode()
          engine.attach(limiter)
          engine.attach(mix)
          engine.connect(mix,
                         to: limiter,
                         format: Self.stereo)
          engine.connect(limiter,
                         to: engine.mainMixerNode,
                         format: Self.stereo)
          out = mix
        }

        if seats.contains(where: \.sound.isSpatial)
        {
          engine.attach(space)
          engine.connect(space,
                         to: out,
                         format: Self.stereo)
          space.outputType = listening.outputType
          // each sound has a reach of its own, so the falloff is part of its loudness instead
          space.distanceAttenuationParameters.rolloffFactor = 0
        }

        for seat in seats
        {
          engine.attach(seat.player)
          engine.attach(seat.speed)
          engine.attach(seat.mixer)
          engine.connect(seat.player,
                         to: seat.speed,
                         format: seat.clip.format)
          engine.connect(seat.speed,
                         to: seat.mixer,
                         format: seat.clip.format)
          engine.connect(seat.mixer,
                         to: seat.sound.isSpatial ? space : out,
                         format: seat.sound.isSpatial ? seat.clip.format : Self.stereo)
          seat.mixer.renderingAlgorithm = .auto
          seat.mixer.sourceMode = .pointSource
        }
      }

      /// Starts every sound from where it is at `time`. The engine has to be running.
      func play(at time: Double,
                speed: Double,
                in range: ClosedRange<Double>,
                timeCodesPerSecond: Double)
      {
        for seat in seats.compactMap(\.self)
        {
          seat.player.stop()
          seat.speed.rate = Float(speed)
          let clip = seat.clip
          let cue = seat.sound.timing.cue(at: time,
                                          in: range,
                                          timeCodesPerSecond: timeCodesPerSecond,
                                          seconds: Double(clip.frameLength) / clip.format.sampleRate)
          if let cue { schedule(cue, on: seat) }
        }
        for seat in seats.compactMap(\.self)
        {
          seat.player.play()
        }
      }

      private func schedule(_ cue: SoundTiming.Cue,
                            on seat: Seat)
      {
        let rate = seat.clip.format.sampleRate
        let frames = AVAudioFramePosition(seat.clip.frameLength)
        let first = min(AVAudioFramePosition(cue.place * rate), frames)
        let last = min(cue.length.map { first + AVAudioFramePosition($0 * rate) } ?? frames, frames)
        let start = AVAudioTime(sampleTime: AVAudioFramePosition(cue.wait * rate), atRate: rate)
        if let part = Self.part(of: seat.clip,
                                from: first,
                                to: last)
        {
          seat.player.scheduleBuffer(part, at: start)
        }

        // the rounds after the first one go on until the sound is faded out at its end
        if seat.sound.timing.mode.loops, last == frames
        {
          seat.player.scheduleBuffer(seat.clip,
                                     at: nil,
                                     options: .loops)
        }
      }

      func stop()
      {
        for seat in seats.compactMap(\.self)
        {
          seat.player.stop()
        }
      }

      /// Moves the camera and the sounds to where they are now. The voices are in the order the sounds came in.
      func move(_ voices: [StageSound.Voice],
                ears: StageSound.Ears)
      {
        space.listenerPosition = AVAudio3DPoint(x: ears.place.x,
                                                y: ears.place.y,
                                                z: ears.place.z)
        space.listenerVectorOrientation = AVAudio3DVectorOrientation(
          forward: AVAudio3DVector(x: ears.forward.x,
                                   y: ears.forward.y,
                                   z: ears.forward.z),
          up: AVAudio3DVector(x: ears.up.x,
                              y: ears.up.y,
                              z: ears.up.z)
        )

        for case let (seat?, voice) in zip(seats, voices)
        {
          guard seat.sound.isSpatial
          else
          {
            seat.mixer.outputVolume = voice.gain
            continue
          }

          seat.mixer.position = AVAudio3DPoint(x: voice.place.x,
                                               y: voice.place.y,
                                               z: voice.place.z)
          seat.mixer.outputVolume = voice.gain * SoundFalloff.gain(at: Math.distance(voice.place, ears.place),
                                                                   reach: voice.reach)
        }
      }

      /// Copies the stretch of a clip between two frames, or nothing when it is empty.
      private static func part(of clip: AVAudioPCMBuffer,
                               from first: AVAudioFramePosition,
                               to last: AVAudioFramePosition) -> AVAudioPCMBuffer?
      {
        guard first < last else { return nil }
        if first == 0, last == AVAudioFramePosition(clip.frameLength) { return clip }

        let count = AVAudioFrameCount(last - first)
        guard
          let part = AVAudioPCMBuffer(pcmFormat: clip.format, frameCapacity: count),
          let source = clip.floatChannelData,
          let target = part.floatChannelData
        else { return nil }

        // the channels of an interleaved clip share one run of samples
        part.frameLength = count
        let isInterleaved = clip.format.isInterleaved
        let width = isInterleaved ? clip.stride : 1
        for channel in 0 ..< (isInterleaved ? 1 : Int(clip.format.channelCount))
        {
          target[channel].update(from: source[channel] + Int(first) * width, count: Int(count) * width)
        }
        return part
      }
    }
  }

  extension Akari.SoundMix
  {
    /// One frame of a movie, as its sound needs it.
    struct Moment
    {
      var voices: [Akari.StageSound.Voice]
      var ears: Akari.StageSound.Ears
    }

    /// Mixes the sounds of a movie into a file, moving them and the camera with every frame. A movie is heard on any
    /// output, so it is mixed for speakers unless headphones are asked for.
    static func write(_ sounds: [Akari.StageSound],
                      to file: URL,
                      times: [Double],
                      frameRate: Double,
                      timeCodesPerSecond: Double,
                      range: ClosedRange<Double>,
                      listening: Akari.Listening,
                      moment: (Double) -> Moment) throws
    {
      let block: AVAudioFrameCount = 4096
      let mix = try Akari.SoundMix(sounds,
                                   clips: sounds.map(clip),
                                   listening: listening == .automatic ? .speakers : listening,
                                   offline: block)
      let format = mix.engine.manualRenderingFormat
      guard let first = times.first,
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: block) else { return }

      let output = try AVAudioFile(forWriting: file, settings: format.settings)
      let opening = moment(first)
      mix.move(opening.voices, ears: opening.ears)
      try mix.engine.start()
      defer { mix.engine.stop() }

      // a movie that skips frames runs faster, and its sound with it
      let step = times.count > 1 ? times[1] - first : timeCodesPerSecond / frameRate
      mix.play(at: first,
               speed: step * frameRate / timeCodesPerSecond,
               in: range,
               timeCodesPerSecond: timeCodesPerSecond)

      var done: AVAudioFramePosition = 0
      for (frame, time) in times.enumerated()
      {
        let now = moment(time)
        mix.move(now.voices, ears: now.ears)

        let end = AVAudioFramePosition((Double(frame + 1) / frameRate * format.sampleRate).rounded())
        while done < end
        {
          let count = AVAudioFrameCount(min(end - done, AVAudioFramePosition(block)))
          guard try mix.engine.renderOffline(count, to: buffer) == .success else { return }

          try output.write(from: buffer)
          done += AVAudioFramePosition(count)
        }
      }
    }
  }
#endif
