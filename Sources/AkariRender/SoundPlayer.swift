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
  import AVFAudio
#endif

extension Akari
{
  /// Plays a stage's sounds along with its timeline, each from where it stands.
  ///
  /// It is told what to do on the frame queue and does it on a queue of its own, so a slow sound file or a new output
  /// never holds up a frame.
  final class SoundPlayer: @unchecked Sendable
  {
    /// How loud everything is and what it is heard on.
    struct Levels: Equatable
    {
      var volume = 1.0
      var listening = Listening.automatic
    }

    /// Where the timeline was started, when, and how it runs.
    private struct Start
    {
      var time: Double
      var rate: Double
      var timeCodesPerSecond: Double
      var range: ClosedRange<Double>
      var uptime: Double
    }

    // these belong to the frame queue
    private(set) var sounds: [StageSound] = []
    private var asked: Levels?

    #if canImport(AVFAudio)
      private let queue = DispatchQueue(label: "akari.sound")
      private var seated: [StageSound] = []
      private var clips: [String: AVAudioPCMBuffer] = [:]
      private var mix: SoundMix?
      private var started: Start?
      private var voices: [StageSound.Voice] = []
      private var ears = StageSound.Ears()
      private var levels = Levels()
      private var watcher: (any NSObjectProtocol)?
      #if os(macOS)
        private var outputWatch: SoundOutput.Watch?
      #endif
    #endif

    deinit
    {
      #if canImport(AVFAudio)
        if let watcher { NotificationCenter.default.removeObserver(watcher) }
      #endif
    }

    /// Takes the sounds the stage has now and reads the files that are new.
    func adopt(_ found: [StageSound])
    {
      guard found != sounds else { return }

      sounds = found
      #if canImport(AVFAudio)
        queue.async { [self] in seat(found) }
      #endif
    }

    /// Plays every sound from where it is at a time. The rate is in time codes a second.
    func play(at time: Double,
              rate: Double,
              timeCodesPerSecond: Double,
              range: ClosedRange<Double>)
    {
      #if canImport(AVFAudio)
        let start = Start(time: time,
                          rate: rate,
                          timeCodesPerSecond: timeCodesPerSecond,
                          range: range,
                          uptime: ProcessInfo.processInfo.systemUptime)
        queue.async
        { [self] in
          started = start
          begin()
        }
      #endif
    }

    func stop()
    {
      #if canImport(AVFAudio)
        queue.async
        { [self] in
          started = nil
          mix?.stop()
        }
      #endif
    }

    /// Moves the camera and the sounds to where they are in the frame that is drawn. The voices are in the order of
    /// `sounds`.
    func move(_ voices: [StageSound.Voice],
              ears: StageSound.Ears)
    {
      #if canImport(AVFAudio)
        queue.async
        { [self] in
          self.voices = voices
          self.ears = ears
          if started != nil { mix?.move(voices, ears: ears) }
        }
      #endif
    }

    /// Changes how loud everything is without starting it again.
    func set(_ levels: Levels)
    {
      guard levels != asked else { return }

      asked = levels
      #if canImport(AVFAudio)
        queue.async
        { [self] in
          let isMoved = levels.listening != self.levels.listening
          self.levels = levels
          if isMoved { rebuild() }
          mix?.engine.mainMixerNode.outputVolume = Float(levels.volume)
        }
      #endif
    }
  }
}

#if canImport(AVFAudio)

  // MARK: on the sound queue

  private extension Akari.SoundPlayer
  {
    /// A clip is kept by its file and by whether it was mixed down for a place.
    static func key(_ sound: Akari.StageSound) -> String
    {
      (sound.isSpatial ? "placed " : "flat ") + sound.file
    }

    func seat(_ found: [Akari.StageSound])
    {
      let old = clips
      clips = [:]
      for sound in found where clips[Self.key(sound)] == nil
      {
        let clip = old[Self.key(sound)] ?? Akari.SoundMix.clip(sound)
        if clip == nil { Akari.Log.warning("sound", "\(sound.file) could not be read") }
        clips[Self.key(sound)] = clip
      }

      seated = found
      rebuild()
    }

    /// Lets go of the engine, and goes on from where it was with a new one if it was playing.
    func rebuild()
    {
      if let watcher { NotificationCenter.default.removeObserver(watcher) }
      watcher = nil
      mix?.stop()
      mix?.engine.stop()
      mix = nil
      begin()
    }

    /// Plays from where the timeline has got to since it was started.
    func begin()
    {
      guard let started, !clips.isEmpty else { return }

      if mix?.engine.isRunning != true { open(started) }
      guard let mix else { return }

      let passed = ProcessInfo.processInfo.systemUptime - started.uptime
      mix.move(voices, ears: ears)
      mix.play(at: started.time + passed * started.rate,
               speed: started.rate / started.timeCodesPerSecond,
               in: started.range,
               timeCodesPerSecond: started.timeCodesPerSecond)
    }

    private func open(_: Start)
    {
      watchOutput()
      mix = try? Akari.SoundMix(seated,
                                clips: seated.map { clips[Self.key($0)] },
                                listening: levels.listening)
      guard let mix else { return }

      mix.engine.mainMixerNode.outputVolume = Float(levels.volume)
      guard (try? mix.engine.start()) != nil
      else
      {
        self.mix = nil
        return
      }

      watcher = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange,
                                                       object: mix.engine,
                                                       queue: nil)
      { [weak self] _ in
        guard let self else { return }

        queue.async { self.followOutput() }
      }
    }

    /// Listens for another output from the first sound on, so a silent stage never does.
    private func watchOutput()
    {
      #if os(macOS)
        guard outputWatch == nil else { return }

        outputWatch = Akari.SoundOutput.Watch(on: queue)
        { [weak self] in
          self?.followOutput()
        }
      #endif
    }

    /// Moves the sound to the output the system uses now. The old engine keeps the last output's channels, so a new one
    /// is made for this one.
    private func followOutput()
    {
      #if os(macOS)
        if let engine = mix?.engine,
           engine.isRunning,
           engine.outputNode.auAudioUnit.deviceID == Akari.SoundOutput.current
        {
          return
        }
      #endif
      rebuild()
    }
  }

#endif
