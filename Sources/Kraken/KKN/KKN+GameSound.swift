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

extension Kraken
{
  /// What a game sounds like: clips that play where they happen in the world, and music under them.
  ///
  /// Every position is in meters with y up, the way the game holds them.
  @MainActor
  final class GameSound
  {
    /// One clip as a script asks for it.
    struct Clip
    {
      /// The sound file, beside the scene, in the asset library or anywhere by its whole path.
      var file: String
      /// Where it is heard from, or nil for one that is heard the same everywhere.
      var place: SIMD3<Double>?
      /// How loud it is, where 1 is as recorded.
      var volume = 1.0
      /// How fast it plays, which raises and lowers it. It goes from a half to 2.
      var pitch = 1.0
      /// How long before it starts, in seconds, which is how thunder trails its lightning.
      var delay = 0.0
    }

    /// A stretch of music as a script asks for it.
    struct Music
    {
      var file: String
      var volume = 1.0
      /// Where in the file it starts, in seconds.
      var start = 0.0
      /// The stretch it goes round in once it gets there, in seconds. Nil plays on to the end.
      var loop: ClosedRange<Double>?
      /// How long it takes to take over from what was playing, in seconds.
      var fade = 1.0
    }

    /// How loud the player wants everything, from 0 to 1. The preferences set it.
    struct Levels: Equatable
    {
      var isMuted = false
      var volume = 1.0
      var effects = 1.0
      var music = 1.0
      /// Whether a controller shakes along with the game.
      var vibrates = true

      /// The gain for a slider's place. Squaring it makes the middle of the slider sound half as loud.
      static func gain(_ level: Double) -> Double
      {
        let level = min(max(level, 0), 1)
        return level * level
      }

      /// The gain for everything that is heard.
      var master: Double
      {
        isMuted ? 0 : Self.gain(volume)
      }
    }

    static var levels = Levels()

    #if canImport(AVFAudio)
      /// An engine stays on the output it started on, so a new one is made whenever the output changes.
      private var engine = AVAudioEngine()
      private var space = AVAudioEnvironmentNode()
      /// Everything that is heard comes together here on its way through the limiter.
      private var mix = AVAudioMixerNode()
      /// The music on its own, so that its volume can be set apart from the rest.
      private var score = AVAudioMixerNode()
      /// The levels the engine has now.
      private var shown: Levels?
      private var voices: [Voice] = []
      /// The two players music goes back and forth between, so that one stretch fades into the next.
      private var decks: [Deck] = []
      private var playing = 0
      private var buffers: [String: AVAudioPCMBuffer] = [:]
      private var missing: Set<String> = []
      private var isReady = false
      private var isPaused = false
      /// The output the engine started on.
      private var output: UInt32 = 0
      #if os(macOS)
        private var outputWatch: Akari.SoundOutput.Watch?
      #endif
      private var watchesOutput = false
      /// Goes up each time the output changes, so that a burst of changes is followed once.
      private var changes = 0
      /// Music that waits for the game to go on after the output changed while it was paused.
      private var waiting: Music?

      /// How many sounds are heard at once. Past it, the one that is closest to its end gives way.
      private static let mostVoices = 32
      private static let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 1)
      private static let flatFormat = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2)

      private struct Voice
      {
        let player: AVAudioPlayerNode
        /// When the sound it plays runs out.
        var ends = Date.distantPast
      }

      /// One player of music.
      @MainActor
      private final class Deck
      {
        let player = AVAudioPlayerNode()
        var level: Float = 0
        var target: Float = 0
        /// How much the level moves in a second.
        var speed: Float = 1
        /// What it plays and how far into the file that is, in seconds.
        var music: Music?
        var place = 0.0
        /// This goes up with every new stretch, so that a loop left over from an older one stops queueing itself.
        var turn = 0
      }
    #endif

    /// The folder of the scene the game plays, where its sounds are looked for first.
    var folder: URL?

    // MARK: playing

    func play(_ clip: Clip)
    {
      #if canImport(AVFAudio)
        guard
          prepare(),
          let buffer = buffer(clip.file),
          let slot = freeVoice()
        else { return }

        let player = voices[slot].player
        let rate = min(max(clip.pitch, 0.5), 2)
        let length = Double(buffer.frameLength) / buffer.format.sampleRate / rate
        voices[slot].ends = Date(timeIntervalSinceNow: clip.delay + length)
        player.stop()
        player.volume = Float(max(clip.volume, 0))
        player.rate = Float(rate)
        if let place = clip.place
        {
          player.renderingAlgorithm = .equalPowerPanning
          player.position = AVAudio3DPoint(x: Float(place.x),
                                           y: Float(place.y),
                                           z: Float(place.z))
          player.reverbBlend = 0.25
        }
        else
        {
          player.renderingAlgorithm = .stereoPassThrough
          player.reverbBlend = 0.1
        }

        let start = clip.delay > 0
          ? AVAudioTime(hostTime: mach_absolute_time() + AVAudioTime.hostTime(forSeconds: clip.delay))
          : nil
        player.scheduleBuffer(buffer, at: nil)
        player.play(at: start)
      #endif
    }

    /// Fades from the music that is playing to another stretch, or to silence when there is none.
    func play(_ music: Music?,
              fade: Double = 1)
    {
      #if canImport(AVFAudio)
        guard music != nil || isReady, prepare() else { return }

        let fade = music?.fade ?? fade
        let old = decks[playing]
        old.target = 0
        old.speed = max(old.level, 0.01) / Float(max(fade, 0.01))
        waiting = nil
        guard let music else { return }
        guard let url = find(music.file), let file = try? AVAudioFile(forReading: url)
        else
        {
          report(music.file)
          return
        }

        playing = 1 - playing
        let deck = decks[playing]
        deck.turn += 1
        deck.player.stop()
        engine.disconnectNodeOutput(deck.player)
        engine.connect(deck.player,
                       to: score,
                       format: file.processingFormat)
        deck.music = music
        deck.place = music.start
        deck.level = 0
        deck.target = Float(max(music.volume, 0))
        deck.speed = deck.target / Float(max(fade, 0.01))
        deck.player.volume = 0

        let ends = music.loop?.upperBound ?? .infinity
        schedule(file,
                 from: music.start,
                 to: ends,
                 on: deck,
                 loop: music.loop)

        // one round is always queued behind the one that plays, so the loop closes without a gap
        if let loop = music.loop
        {
          schedule(file,
                   from: loop.lowerBound,
                   to: loop.upperBound,
                   on: deck,
                   loop: loop)
        }
        deck.player.play()
      #endif
    }

    /// Moves the ears to the camera and the fades along. The axes are the camera's own, in the game's world.
    func update(ears: (place: SIMD3<Float>, forward: SIMD3<Float>, up: SIMD3<Float>)?,
                over seconds: Double)
    {
      #if canImport(AVFAudio)
        guard isReady else { return }

        level()
        if let ears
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
        }

        for deck in decks
        {
          track(deck)
        }

        for deck in decks where deck.level != deck.target
        {
          let step = deck.speed * Float(seconds)
          deck.level = deck.level < deck.target ? min(deck.level + step, deck.target) : max(deck.level - step, deck.target)

          // loudness is heard by its power, so two decks that cross this way stay as loud as one
          deck.player.volume = deck.target > 0 ? deck.target * sqrt(deck.level / deck.target) : deck.level
          if deck.level == 0, deck.target == 0
          {
            deck.turn += 1
            deck.music = nil
            deck.player.stop()
          }
        }
      #endif
    }

    func pause()
    {
      #if canImport(AVFAudio)
        isPaused = true
        if isReady { engine.pause() }
      #endif
    }

    func resume()
    {
      #if canImport(AVFAudio)
        isPaused = false
        if let waiting { play(waiting) }
        else if isReady { try? engine.start() }
      #endif
    }

    /// Ends every sound at once, when the game stops.
    func stop()
    {
      #if canImport(AVFAudio)
        isPaused = false
        waiting = nil
        drop()
        buffers = [:]
        missing = []
      #endif
    }

    // MARK: the engine

    #if canImport(AVFAudio)
      /// Starts the sound engine on the first sound, so a silent game never opens the speakers.
      private func prepare() -> Bool
      {
        if isReady, engine.isRunning { return true }
        guard !isPaused else { return false }

        watchOutput()
        if voices.isEmpty { build() }
        engine.prepare()
        isReady = (try? engine.start()) != nil
        return isReady
      }

      /// Makes an engine on the output that is in use now, with every player in place.
      private func build()
      {
        engine = AVAudioEngine()
        #if os(macOS)
          Akari.SoundOutput.use(engine)
        #endif
        space = AVAudioEnvironmentNode()
        mix = AVAudioMixerNode()
        score = AVAudioMixerNode()
        shown = nil
        output = Self.currentOutput()

        engine.attach(space)
        engine.attach(mix)
        engine.attach(score)
        engine.connect(space,
                       to: mix,
                       format: Self.flatFormat)
        engine.connect(score,
                       to: mix,
                       format: Self.flatFormat)
        for _ in 0 ..< Self.mostVoices
        {
          let player = AVAudioPlayerNode()
          engine.attach(player)
          engine.connect(player,
                         to: space,
                         format: Self.format)
          voices.append(Voice(player: player))
        }
        for _ in 0 ..< 2
        {
          let deck = Deck()
          engine.attach(deck.player)
          engine.connect(deck.player,
                         to: score,
                         format: Self.flatFormat)
          decks.append(deck)
        }
        limit()
        level()

        // a stone hall rings, and what is far away is quieter
        space.reverbParameters.enable = true
        space.reverbParameters.loadFactoryReverbPreset(.cathedral)
        space.reverbParameters.level = -8
        space.distanceAttenuationParameters.distanceAttenuationModel = .inverse
        space.distanceAttenuationParameters.referenceDistance = 4
        space.distanceAttenuationParameters.rolloffFactor = 0.8
      }

      /// Puts a limiter after the mix. Blows, thunder and music together go far past full scale, and an output cuts off
      /// whatever is past it.
      private func limit()
      {
        let limiter = AVAudioUnitEffect(audioComponentDescription: AudioComponentDescription(
          componentType: kAudioUnitType_Effect,
          componentSubType: kAudioUnitSubType_PeakLimiter,
          componentManufacturer: kAudioUnitManufacturer_Apple,
          componentFlags: 0,
          componentFlagsMask: 0
        ))
        engine.attach(limiter)
        engine.connect(mix,
                       to: limiter,
                       format: Self.flatFormat)
        engine.connect(limiter,
                       to: engine.mainMixerNode,
                       format: Self.flatFormat)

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

        // room for a few sounds at once before the limiter has to turn anything down
        mix.outputVolume = 0.7
      }

      /// Follows the volumes in the preferences. The whole mix is turned down after the limiter, so a quiet game isn't
      /// squashed any more than a loud one.
      private func level()
      {
        let levels = Self.levels
        guard levels != shown else { return }

        shown = levels
        engine.mainMixerNode.outputVolume = Kraken.isQuiet ? 0 : Float(0.95 * levels.master)
        space.outputVolume = Float(Levels.gain(levels.effects))
        score.outputVolume = Float(Levels.gain(levels.music))
      }

      /// Ends every sound and lets go of the engine and its players.
      private func drop()
      {
        for voice in voices
        {
          voice.player.stop()
        }
        for deck in decks
        {
          deck.turn += 1
          deck.player.stop()
        }
        engine.stop()
        voices = []
        decks = []
        playing = 0
        isReady = false
      }

      // MARK: the output

      /// Listens for headphones that are plugged in, taken out or picked in the system's settings.
      private func watchOutput()
      {
        guard !watchesOutput else { return }

        watchesOutput = true
        NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange,
                                               object: nil,
                                               queue: .main)
        { [weak self] _ in
          MainActor.assumeIsolated { self?.outputChanged() }
        }

        #if os(macOS)
          outputWatch = Akari.SoundOutput.Watch(on: .main)
          { [weak self] in
            MainActor.assumeIsolated { self?.outputChanged() }
          }
        #endif
      }

      /// Waits for the system to settle on an output, since headphones change it several times as they connect.
      private func outputChanged()
      {
        changes += 1
        let change = changes
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25)
        {
          MainActor.assumeIsolated
          {
            guard change == self.changes else { return }

            self.followOutput()
          }
        }
      }

      /// Moves the sound to the output in use now, with the music going on from where it was.
      private func followOutput()
      {
        guard !voices.isEmpty, !engine.isRunning || output != Self.currentOutput() else { return }

        let deck = decks[playing]
        var music = deck.target > 0 ? deck.music : nil
        music?.start = deck.place
        music?.fade = 0.2
        drop()

        if isPaused { waiting = music ?? waiting }
        else if let music { play(music) }
      }

      /// The system's current output device. Only the Mac has more than one to choose from.
      private static func currentOutput() -> UInt32
      {
        #if os(macOS)
          Akari.SoundOutput.current ?? 0
        #else
          0
        #endif
      }

      /// Keeps up with how far into its file a deck is.
      private func track(_ deck: Deck)
      {
        guard
          let music = deck.music,
          let now = deck.player.lastRenderTime,
          now.isSampleTimeValid,
          let time = deck.player.playerTime(forNodeTime: now)
        else { return }

        var place = music.start + max(Double(time.sampleTime) / time.sampleRate, 0)
        if let loop = music.loop, place > loop.upperBound
        {
          let length = max(loop.upperBound - loop.lowerBound, 0.01)
          place = loop.lowerBound + (place - loop.upperBound).truncatingRemainder(dividingBy: length)
        }
        deck.place = place
      }

      // MARK: clips and files

      private func freeVoice() -> Int?
      {
        voices.indices.min { voices[$0].ends < voices[$1].ends }
      }

      /// Queues a stretch of a file, and the loop after it for as long as this stretch stays on.
      private func schedule(_ file: AVAudioFile,
                            from start: Double,
                            to end: Double,
                            on deck: Deck,
                            loop: ClosedRange<Double>?)
      {
        let rate = file.processingFormat.sampleRate
        let first = min(max(AVAudioFramePosition(start * rate), 0), file.length)
        let last = end.isFinite ? min(AVAudioFramePosition(end * rate), file.length) : file.length
        guard last > first else { return }

        let turn = deck.turn
        deck.player.scheduleSegment(file,
                                    startingFrame: first,
                                    frameCount: AVAudioFrameCount(last - first),
                                    at: nil,
                                    completionCallbackType: .dataConsumed)
        { @Sendable [weak self] _ in
          guard let loop else { return }

          DispatchQueue.main.async
          {
            MainActor.assumeIsolated
            {
              guard let self, deck.turn == turn else { return }

              self.schedule(file,
                            from: loop.lowerBound,
                            to: loop.upperBound,
                            on: deck,
                            loop: loop)
            }
          }
        }
      }

      /// Reads a clip once, mixed down to one channel so that it can be placed in the world.
      private func buffer(_ file: String) -> AVAudioPCMBuffer?
      {
        if let known = buffers[file] { return known }
        guard
          let url = find(file),
          let format = Self.format,
          let source = try? AVAudioFile(forReading: url),
          let read = AVAudioPCMBuffer(pcmFormat: source.processingFormat,
                                      frameCapacity: AVAudioFrameCount(source.length)),
          (try? source.read(into: read)) != nil,
          let converter = AVAudioConverter(from: source.processingFormat, to: format)
        else
        {
          report(file)
          return nil
        }

        let ratio = format.sampleRate / source.processingFormat.sampleRate
        let capacity = AVAudioFrameCount(Double(read.frameLength) * ratio) + 1024
        guard let made = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return nil }

        nonisolated(unsafe) var isRead = false
        nonisolated(unsafe) let input = read
        converter.convert(to: made, error: nil)
        { _, status in
          status.pointee = isRead ? .endOfStream : .haveData
          defer { isRead = true }
          return isRead ? nil : input
        }
        buffers[file] = made
        return made
      }

      private func find(_ file: String) -> URL?
      {
        let path = (file as NSString).expandingTildeInPath
        var places = [URL(fileURLWithPath: path)]
        if !path.hasPrefix("/")
        {
          places = [
            folder?.appendingPathComponent(path),
            Bundle.akariResource("AssetLibrary",
                                 in: "Akari_Kraken")?.appendingPathComponent("Sounds/" + path),
          ].compactMap(\.self)
        }
        return places.first { FileManager.default.fileExists(atPath: $0.path) }
      }

      /// Says once that a sound could not be read.
      private func report(_ file: String)
      {
        guard missing.insert(file).inserted else { return }
        MessageBus.shared.post(.engine, "The sound \(file) could not be read", level: .warning)
      }
    #endif
  }
}
