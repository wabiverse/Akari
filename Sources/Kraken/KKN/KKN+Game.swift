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

import AkariGame
import AkariRender
import Foundation
import HydraKit
import SwiftCrossUI
import protocol SwiftCrossUI.ObservableObject
import class SwiftCrossUI.Published
#if os(macOS)
  import AppKit
#endif

extension Kraken
{
  /// Plays the stage as a game. Godot runs it, and Akari draws the prims it moves.
  @MainActor
  final class GameSession: ObservableObject
  {
    enum State
    {
      case stopped
      case starting
      case playing
      case paused
    }

    @Published private(set) var state = State.stopped
    {
      didSet
      {
        if state != .stopped
        {
          awaitsScript = false
          playsAgain = false
        }
        Self.takesInput = state != .stopped
        layout?.gameRuns(state != .stopped)
      }
    }

    /// Whether a game is running, whether starting, playing or paused. While it is, every editor shortcut stands aside
    /// and the game takes the keys.
    private(set) static var takesInput = false

    /// What the game bar says about the running game.
    @Published var status = ""
    /// Something that went wrong in the game, which shows in place of the status for a while.
    @Published var warning: String?
    /// What the script running the game shows over it.
    @Published var hud = HUD()
    /// Whether the game holds the mouse, hiding it and using it to turn the camera.
    @Published private(set) var holdsMouse = false

    /// The controller that plays the game, as it was when it connected, or nil when there is none.
    @Published private(set) var pad: Game.Pad?

    /// Whether the game fills the whole screen, with the editor's bars and panels put away.
    @Published private(set) var fullscreen = false
    #if os(macOS)
      /// Whether the window went full screen for the game, so that it comes back out when the game does.
      private var tookScreen = false
    #endif

    /// The names of the places the open scene lets play start from.
    @Published private(set) var starts: [String] = []
    /// The place that play starts from, or nil for where the scene has everyone.
    @Published var startPoint: String?
    /// The games saved in the open scene, newest first.
    @Published var saves: [GameSave.Slot] = []
    /// The saved game that the next play goes on from, or nil to start over.
    var continued: GameSave.Slot?
    /// Whether the script that runs the game asked for autosaves, or nil when it leaves that to the preferences.
    var autosavesHere: Bool?
    /// The numbers the game remembers, which its script keeps and a save writes down.
    var values: [String: Double] = [:]
    /// The models the game put in since it started.
    var spawned: [GameSave.Spawn] = []
    /// What others walk through now, or what has gone limp.
    var bodies: [String: GameSave.Body] = [:]
    /// The start place that the player is at, which autosaves once for every visit.
    var rest: String?
    /// Whether play is waiting for the stage's script to compile and start the game.
    private(set) var awaitsScript = false
    /// Whether the view is held black until the script that started the game shows its first frame.
    private var isCovered = false
    /// The longest the view stays black for a script that only starts the game and never follows it, in seconds.
    private let longestCover = 10.0
    /// How many times play has waited for a script, which tells the latest wait from the ones before it.
    private var asks = 0
    /// Whether to play once the script of the game that just stopped has ended.
    private var playsAgain = false

    weak var layout: Layout?

    var reading: GameStage.Reading?
    /// what the user was already told a graph can't do in this game
    var told: Set<String> = []
    private var timer: Timer?
    /// The game seconds since play started, leaving out the paused ones.
    private(set) var time = 0.0
    /// How long the saved game that this one goes on from had been played, in seconds.
    private(set) var timePlayedBefore = 0.0
    /// How many times the game has stepped since play started.
    private(set) var frame = 0
    /// How many games have started, which tells this one from the ones before it.
    private(set) var runs = 0
    private var lastTick: Date?
    /// The scripts waiting for the next frame.
    private var waiting: [CheckedContinuation<Void, Never>] = []
    /// The camera the viewport looked through before the game took it over.
    private var viewCamera: String?
    /// The usd skel rigs the game poses, carried by the entities that move them.
    private(set) var rigs: GameRigs?
    /// Each mover's world matrix as it last moved, which carries the rigs inside it.
    private(set) var moverWorlds: [String: GameStage.Matrix] = [:]
    /// The prims that a joint of someone's rig carries, like the flame on a torch.
    var riders: [String: (carrier: String, socket: String)] = [:]
    /// What the game sounds like.
    let sound = GameSound()
    /// The last strike of lightning that was given its thunder.
    private var lastStrike: Int?
    /// When a hit stop lets go, the speed it holds the game at, and the seconds it takes to come back from that.
    private var hitStopEnds: Date?
    private var hitStopScale = 1.0
    private var hitStopEase = 0.0
    #if os(macOS)
      private var heldModifiers: NSEvent.ModifierFlags = []
      /// The observers that tell the game when the app went to the background or the window stopped taking keys.
      private var focusWatchers: [NSObjectProtocol] = []
      /// The app's menu bar and delegate as they were when the game started. The editor's shortcuts live in them.
      private var appState: (menu: NSMenu?, delegate: (any NSApplicationDelegate)?)?
    #endif

    init()
    {
      saveOnQuit()
    }

    /// Picks up controllers as they connect, from when the game bar first shows.
    func watchPads()
    {
      Game.Runtime.shared.ignoresPads = Kraken.isQuiet
      Game.Runtime.shared.watchPads { [weak self] in self?.pad = $0 }
    }

    var isRunning: Bool
    {
      state == .playing || state == .paused
    }

    /// Whether games run on this platform.
    var isAvailable: Bool
    {
      Game.Runtime.isAvailable
    }

    /// Lists the places the open scene lets play start from, and the games saved in it.
    func findStarts()
    {
      findSaves()
      layout?.onStage
      { [weak self] stage in
        let found = GameStage.starts(stage)
        DispatchQueue.main.async
        { [weak self] in
          guard let self, found != starts else { return }

          starts = found
          if let startPoint, !found.contains(startPoint) { self.startPoint = nil }
        }
      }
    }

    /// Puts the player at the place that play starts from, before the first frame.
    private func begin(_ reading: GameStage.Reading)
    {
      guard
        let startPoint,
        let player = reading.player,
        let start = reading.starts.first(where: { $0.name == startPoint })
      else { return }

      apply([
        .place(player,
               position: start.position,
               rotation: start.rotation),
      ])
      if let camera = reading.camera { apply([.recenter(camera, atOnce: true)]) }
    }

    /// Picks the place that play starts from, or nil for where the scene has everyone. A paused game starts over there.
    func choose(_ start: String?)
    {
      startPoint = start
      continued = nil
      startOver()
    }

    /// Plays a paused game from the place that was just picked for it.
    func startOver()
    {
      guard state == .paused else { return }

      stop()
      play()
    }

    /// Reads the game off the stage and starts it, or carries on from a pause. `caller` is the script that asks, if one
    /// does.
    func play(caller: URL? = nil)
    {
      if state == .paused { return resume() }
      guard state == .stopped, let layout else { return }

      guard isAvailable
      else
      {
        status = "Games need Godot, which runs on the Mac for now"
        return
      }

      // A stage with a script beside it under its own name is played by that script, which starts the game itself. That
      // way, playing again after a stop runs the game's logic again and not just its bodies.
      let script = layout.sceneURL.flatMap(ScriptHost.script)
      if let script, caller.map(ScriptHost.runningKey) != ScriptHost.runningKey(script)
      {
        play(by: script, layout)
      }
      else if script == nil, caller == nil
      {
        playGraphs(layout)
      }
      else
      {
        isCovered = caller != nil
        playStage(layout)
      }
    }

    /// Hands the game to a script, which starts it.
    private func play(by script: URL,
                      _ layout: Layout)
    {
      // A script that is still ending belongs to the last game, so this one waits for it and then runs a new one.
      guard !awaitsScript else { return }

      awaitsScript = true
      asks += 1
      let asked = asks
      if ScriptHost.isRunning(script)
      {
        playsAgain = true
        status = "Waiting for the last game to end"
      }
      else
      {
        ScriptHost.run([script],
                       layout: layout)
      }

      ScriptHost.whenEnded(script)
      { [weak self] in
        guard let self, awaitsScript, asks == asked else { return }

        let again = playsAgain
        playsAgain = false
        awaitsScript = false
        status = ""
        if again { play() } else { wake() }
      }
    }

    /// Plays a stage that has no script of its own by the logic of its graphs, or as it stands when it has none.
    private func playGraphs(_ layout: Layout)
    {
      guard !awaitsScript else { return }

      awaitsScript = true
      asks += 1
      let asked = asks
      let scene = layout.sceneURL
      layout.onStage
      { [weak self] stage in
        let graphs = Nodes.Logic.read(stage)
        let logic = Nodes.Logic(graphs)
        for (graph, _) in graphs
        {
          let mine = logic.faults.filter { $0.key.hasPrefix(graph.path + "/") }
          Nodes.Reports.shared.keep(faults: mine, of: graph.path)
        }
        let script = logic.save(for: scene)

        DispatchQueue.main.async
        { [weak self] in
          guard let self, state == .stopped, asks == asked else { return }

          awaitsScript = false
          if let script { play(by: script, layout) } else { playStage(layout) }
        }
      }
    }

    /// Reads the game off the stage and starts it.
    private func playStage(_ layout: Layout)
    {
      state = .starting
      status = "Starting"
      AssetThumbnails.shared.hold()

      let time = layout.hydra.currentTimeCode
      let slot = continued
      continued = nil
      layout.onStage
      { [weak self] stage in
        let save = slot.flatMap
        {
          GameSave(contentsOf: $0.file,
                   space: GameStage.space(of: stage))
        }
        save?.place(on: stage)
        let reading = GameStage.read(stage, at: time)
        DispatchQueue.main.async
        { [weak self] in
          if let slot, save == nil { self?.warn("\(slot.name) can't be read, so the game starts over") }
          self?.start(reading, from: save)
        }
      }
    }

    func pause()
    {
      guard state == .playing else { return }

      Game.Runtime.shared.isPaused = true
      sound.pause()
      releaseMouse()
      state = .paused
    }

    func resume()
    {
      guard state == .paused else { return }

      Game.Runtime.shared.isPaused = false
      sound.resume()
      state = .playing
    }

    func togglePause()
    {
      state == .paused ? resume() : pause()
    }

    /// Fills the screen with the game, or puts it back in its window.
    func toggleFullscreen()
    {
      setFullscreen(!fullscreen)
    }

    func setFullscreen(_ fills: Bool)
    {
      guard fills != fullscreen, !fills || state != .stopped else { return }

      fullscreen = fills
      layout?.gameFills(fills)

      // The window goes full screen with the game unless it already was, and leaves full screen with the game only if
      // it went full screen for it.
      #if os(macOS)
        guard let window = NSApp.mainWindow ?? NSApp.keyWindow else { return }

        let isFull = window.styleMask.contains(.fullScreen)
        if fills, !isFull
        {
          tookScreen = true
          window.toggleFullScreen(nil)
        }
        else if !fills, tookScreen
        {
          tookScreen = false
          if isFull { window.toggleFullScreen(nil) }
        }
      #endif
    }

    /// Ends the game and puts every prim back where the stage keeps it.
    func stop()
    {
      guard state != .stopped else { return }

      autosave()
      setFullscreen(false)
      timer?.invalidate()
      timer = nil
      unwatchFocus()

      // The keys still held are let go in Godot before it unloads, or the next game would start with them down.
      Game.Runtime.shared.releaseAll()
      Game.Runtime.shared.unload()
      releaseMouse()
      handBackInput()

      // Every prim the game held goes back to where the stage keeps it. Nothing was authored on the stage, so there is
      // nothing to take back.
      GameXforms.shared.releaseAll()
      rigs?.release()
      rigs = nil
      moverWorlds = [:]
      riders = [:]
      endHitStop()
      if let layout, reading != nil { layout.driver?.cameraView?.look(through: viewCamera) }

      layout?.engine.labfx.setGameSeconds(nil)
      layout?.engine.labfx.place = nil
      sound.stop()
      lastStrike = nil
      reading = nil
      takeOffSpawned()
      values = [:]
      autosavesHere = nil
      bodies = [:]
      told = []
      warning = nil
      viewCamera = nil
      state = .stopped
      status = ""
      AssetThumbnails.shared.letGo()
      hud = HUD()
      isCovered = false
      lastTick = nil
      wake()
    }

    /// Slows the game to `scale` of its speed for `seconds` of real time, which is the freeze a hard hit lands with. It
    /// comes back to full speed over `ease` seconds more.
    func hitStop(_ seconds: Double,
                 scale: Double,
                 ease: Double = 0)
    {
      guard isRunning, seconds > 0 else { return }

      let runtime = Game.Runtime.shared
      runtime.timeScale = min(runtime.timeScale, max(scale, 0.01))
      hitStopScale = runtime.timeScale
      hitStopEase = hitStopEnds == nil ? ease : max(hitStopEase, ease)
      let ends = Date().addingTimeInterval(seconds)
      hitStopEnds = max(hitStopEnds ?? ends, ends)
    }

    /// Holds the game slow until its hit stop lets go, then brings it back to speed.
    private func easeHitStop(_ now: Date)
    {
      guard let hitStopEnds, now >= hitStopEnds else { return }

      let share = hitStopEase > 0 ? now.timeIntervalSince(hitStopEnds) / hitStopEase : 1
      guard share < 1 else { return endHitStop() }

      Game.Runtime.shared.timeScale = hitStopScale + (1 - hitStopScale) * share * share
    }

    private func endHitStop()
    {
      hitStopEnds = nil
      Game.Runtime.shared.timeScale = 1
    }

    /// Takes what a script shows over the game, and lifts the black that hid the scene until it did. A script that has
    /// seen a frame and shows nothing has nothing to hide.
    func show(_ next: HUD?,
              hasSeenFrame: Bool)
    {
      if let next { hud = next }
      else if isCovered, hasSeenFrame { hud.dark = 0 }
      else { return }

      isCovered = false
    }

    /// Waits until the game has stepped once more, or has stopped.
    func nextFrame() async
    {
      guard isRunning
        || state == .starting
        || awaitsScript else { return }

      await withCheckedContinuation { waiting.append($0) }
    }

    private func wake()
    {
      let woken = waiting
      waiting = []
      woken.forEach { $0.resume() }
    }

    private func start(_ read: GameStage.Reading,
                       from save: GameSave?)
    {
      spawned = save?.spawned ?? []
      guard state == .starting, let layout else { return takeOffSpawned() }

      var reading = read
      let resumed = save?.resume(&reading) ?? [:]
      do
      {
        try Game.Runtime.shared.load(reading.scene)
      }
      catch
      {
        state = .stopped
        status = "Godot could not start"
        AssetThumbnails.shared.letGo()
        handBackInput()
        takeOffSpawned()
        wake()
        return
      }

      self.reading = reading
      GameXforms.shared.adopt(contents: reading.contents)
      rigs = GameRigs(reading.rigs,
                      space: reading.space)
      moverWorlds = [:]
      riders = [:]
      hud.dark = isCovered ? 1 : 0
      state = .playing
      watchFocus()
      #if os(macOS)
        // The game hears its keys from the viewport, so whatever had them before, like the script editor, lets go of
        // them.
        layout.viewport?.takeKeys()
      #endif
      status = "\(reading.scene.entities.count) game objects"
      time = save?.time ?? 0
      timePlayedBefore = time
      values = save?.values ?? [:]
      frame = 0
      runs += 1
      lastTick = Date()
      if let save { carryOn(reading, from: save, resumed) } else { begin(reading) }
      bodies = reading.bodies.merging(save?.bodies ?? [:]) { $1 }
      settle(bodies)
      rest = startNearby()

      // The viewport looks through the game camera while the game plays.
      if let camera = reading.camera, let cameraView = layout.driver?.cameraView
      {
        viewCamera = cameraView.lookedThrough
        cameraView.look(through: camera)
      }

      let timer = Timer(timeInterval: 1.0 / 120,
                        repeats: true)
      { [weak self] _ in
        MainActor.assumeIsolated { self?.tick() }
      }
      RunLoop.main.add(timer,
                       forMode: .common)
      self.timer = timer
    }

    /// Puts everything where a saved game left it, before the first frame. What still stands where the scene has it is
    /// left to the stage.
    private func carryOn(_ reading: GameStage.Reading,
                         from save: GameSave,
                         _ worlds: [String: GameStage.Matrix])
    {
      for (path, world) in worlds
      {
        guard let placement = reading.placements[path],
              GameStage.differs(world, from: placement.world, reading.space)
        else { continue }

        draw(placement,
             of: path,
             at: world)
      }
      for (path, isShown) in save.shown
      {
        GameXforms.shared.hide(path, !isShown)
      }
      if let camera = reading.camera { apply([.recenter(camera, atOnce: true)]) }
    }

    /// Lets others through what isn't solid, and lets go of the bones of whatever lies limp.
    func settle(_ bodies: [String: GameSave.Body])
    {
      for (path, body) in bodies
      {
        Game.Runtime.shared.setSolid(path, body.isSolid)
        if body.isLimp { rigs?.goLimp(path, true, push: .zero) }
      }
    }

    /// Has hydra draw a prim and everything it carries with the prim at `world` from the next frame on.
    func draw(_ placement: GameStage.Placement,
              of path: String,
              at world: GameStage.Matrix)
    {
      moverWorlds[path] = world
      GameXforms.shared.post(Dictionary(uniqueKeysWithValues: placement.drawn.map
        { drawn in
          (drawn.path, GameStage.multiply(drawn.offset, world))
        }))
    }

    /// Forgets where something that is taken out of the game stood.
    func forget(_ path: String)
    {
      moverWorlds[path] = nil
      riders[path] = nil
      bodies[path] = nil
    }

    /// Runs the game on and hands the prims it moved to the next frame.
    private func tick()
    {
      // A paused game keeps ticking, so that Godot holds it still instead of catching up on resume.
      guard isRunning, let reading else { return }

      let now = Date()
      easeHitStop(now)

      // Game time runs at Godot's speed, so a hit stop holds the clips and the scripts still along with the bodies.
      var delta = 0.0
      if state == .playing, let lastTick { delta = now.timeIntervalSince(lastTick) * Game.Runtime.shared.timeScale }
      time += delta
      layout?.engine.labfx.setGameSeconds(time)
      listen(for: delta)
      lastTick = now
      frame += 1
      if isCovered, time - timePlayedBefore > longestCover { show(nil, hasSeenFrame: true) }
      if frame % 30 == 0 { autosaveAtRest() }

      // Scripts run once the frame is stepped, even on a frame where nothing moved.
      defer { wake() }

      Game.Runtime.shared.vibrates = GameSound.levels.vibrates
      Game.Runtime.shared.ignoresPads = Kraken.isQuiet
      let moved = Game.Runtime.shared.step()
      #if os(macOS)
        restoreApp()
      #endif

      // The rigs the camera can see are posed every frame, since an idle rig still breathes while nothing moves it.
      defer
      {
        let carried = rigs?.step(delta,
                                 movers: moverWorlds,
                                 camera: reading.camera.flatMap { moverWorlds[$0] },
                                 isDrawn: GameXforms.shared.takeDrawn()) ?? [:]
        for (path, velocity) in carried
        {
          Game.Runtime.shared.carry(path,
                                    velocity: velocity)
        }
        carryRiders(reading)
      }
      guard !moved.isEmpty else { return }

      // Lattice carries the moves to hydra as transform dirty bits, with each drawn prim at its own world matrix, since
      // hydra has flattened the stage by then. The stage itself is never authored while the game plays.
      var worlds: [String: GameStage.Matrix] = [:]
      for (path, pose) in moved
      {
        guard let placement = reading.placements[path] else { continue }

        let world = GameStage.world(pose,
                                    scale: placement.scale,
                                    reading.space)
        moverWorlds[path] = world
        for drawn in placement.drawn
        {
          worlds[drawn.path] = GameStage.multiply(drawn.offset,
                                                  world)
        }
      }

      GameXforms.shared.post(worlds)
    }

    /// Puts every rider where its joint has just been posed, so it is drawn there in the same frame.
    private func carryRiders(_ reading: GameStage.Reading)
    {
      let runtime = Game.Runtime.shared
      for (path, seat) in riders
      {
        guard let placement = reading.placements[path],
              let place = rigs?.socket(seat.socket, of: seat.carrier),
              var pose = runtime.sample(path)?.pose
        else { continue }

        pose.origin = reading.space.game(place) * reading.space.metersPerUnit
        draw(placement,
             of: path,
             at: GameStage.world(pose,
                                 scale: placement.scale,
                                 reading.space))
      }
    }

    // MARK: sound

    /// Keeps the ears at the camera, and lets thunder follow the lightning in the sky she stands under. The app's own
    /// settings know nothing of the place the game is in.
    private func listen(for delta: Double)
    {
      sound.folder = layout?.sceneURL?.deletingLastPathComponent()
      sound.update(ears: ears(),
                   over: delta)

      guard
        let flash = layout?.engine.authoredSettings.light.lightning.flash(at: time),
        flash.strike != lastStrike
      else { return }

      lastStrike = flash.strike
      thunder(after: 0.7 + 2.8 * Double(flash.seed))
    }

    /// Lets thunder roll some seconds from now. The longer it takes, the further away it was and the softer it is.
    func thunder(after seconds: Double)
    {
      sound.play(GameSound.Clip(file: "Thunder\(Int.random(in: 1 ... 4)).wav",
                                volume: max(1 - 0.2 * seconds, 0.3),
                                pitch: Double.random(in: 0.88 ... 1.08),
                                delay: seconds))
    }

    /// Where the viewport's camera is and which way it looks, in the game's meters with y up.
    private func ears() -> (place: SIMD3<Float>, forward: SIMD3<Float>, up: SIMD3<Float>)?
    {
      guard let view = layout?.engine.viewportCamera?.view, let space = reading?.space else { return nil }

      let camera = view.inverse
      func turned(_ v: SIMD4<Float>) -> SIMD3<Float>
      {
        SIMD3<Float>(space.game(SIMD3(Double(v.x), Double(v.y), Double(v.z))))
      }
      return (place: turned(camera.columns.3) * Float(space.metersPerUnit),
              forward: -turned(camera.columns.2),
              up: turned(camera.columns.1))
    }

    // MARK: input

    #if os(macOS)

      /// Takes the keyboard and mouse while a game runs, and returns true when the event belongs to the game.
      ///
      /// Every key belongs to the game from the moment it starts until it stops, paused or not, so no editor shortcut
      /// fires under it. Escape is the one way out: it lets go of the mouse first and then stops the game. Command
      /// period stops the game at once.
      func handle(_ event: NSEvent,
                  inside: Bool) -> Bool
      {
        guard state != .stopped else { return false }

        let runtime = Game.Runtime.shared
        let playing = state == .playing

        switch event.type
        {
          case .keyDown where event.keyCode == Self.escape:
            holdsMouse ? releaseMouse() : stop()
            return true

          // The Mac never sends the key up for a key pressed with command held, so those keys would stay down in the
          // game. They go to neither the game nor the editor.
          case .keyDown where event.modifierFlags.contains(.command):
            if event.charactersIgnoringModifiers == "." { stop() }

            // Control command F fills the screen with the game, as it does for any Mac window.
            if event.modifierFlags.contains(.control),
               event.charactersIgnoringModifiers?.lowercased() == "f",
               !event.isARepeat
            {
              toggleFullscreen()
            }

            // Control command M mutes the sound, for a game that fills the screen or holds the mouse.
            if event.modifierFlags.contains(.control),
               event.charactersIgnoringModifiers?.lowercased() == "m",
               !event.isARepeat
            {
              Preferences.shared.binding(\.sound.isMuted).wrappedValue.toggle()
            }
            return true

          case .keyDown,
               .keyUp:
            // A key let go while paused is still let go in the game, so nothing stays held once it resumes.
            guard playing || event.type == .keyUp, let name = Self.keyName(event) else { return true }

            if !event.isARepeat
            {
              runtime.send(.key(name,
                                pressed: event.type == .keyDown))
            }
            return true

          case .flagsChanged:
            if playing { sendModifiers(event.modifierFlags) }
            return true

          // A click on the view carries a paused game on, the way the pause button would.
          case .leftMouseDown where inside && state == .paused:
            resume()
            holdMouse()
            return true

          case .leftMouseDown where inside && playing:
            holdMouse()
            runtime.send(.mouseButton(1,
                                      pressed: true))
            return true

          case .leftMouseUp where holdsMouse:
            runtime.send(.mouseButton(1,
                                      pressed: false))
            return true

          // Godot numbers the right button 2, which scripts read as Mouse2.
          case .rightMouseDown where inside && playing:
            holdMouse()
            runtime.send(.mouseButton(2,
                                      pressed: true))
            return true

          case .rightMouseUp where holdsMouse:
            runtime.send(.mouseButton(2,
                                      pressed: false))
            return true

          case .mouseMoved where holdsMouse,
               .leftMouseDragged where holdsMouse,
               .rightMouseDragged where holdsMouse:
            runtime.send(.mouseMotion(SIMD2(Double(event.deltaX),
                                            Double(event.deltaY))))
            return true

          // The rest of the mouse input over the viewport, like the wheel or the middle button, belongs to the game
          // too, so the editor neither zooms nor orbits nor selects under it.
          default:
            return holdsMouse || inside
        }
      }

      /// Gives the editor back everything a game took from it, for every way a game ends: escape, command period, the
      /// stop button, another tab, another stage, or a game that never started.
      private func handBackInput()
      {
        heldModifiers = []
        MenuPanel.closeAll()
        restoreApp()
        layout?.viewport?.takeKeys()
      }

      /// Puts the app's own menu bar and delegate back. Godot can swap them for its own as it runs, and they carry the
      /// editor's menu shortcuts.
      private func restoreApp()
      {
        guard let app = appState else { return }

        if NSApp.mainMenu !== app.menu { NSApp.mainMenu = app.menu }
        if NSApp.delegate !== app.delegate { NSApp.delegate = app.delegate }
      }

      /// Lets go of everything the player holds once the app stops hearing the keyboard and mouse, since keys and
      /// buttons released in the meantime never send their up events and would stay held in the game.
      private func watchFocus()
      {
        unwatchFocus()
        appState = (NSApp.mainMenu, NSApp.delegate)

        let center = NotificationCenter.default
        let names = [
          NSApplication.didResignActiveNotification,
          NSWindow.didResignKeyNotification,
        ]
        focusWatchers = names.map
        { name in
          center.addObserver(forName: name,
                             object: nil,
                             queue: .main)
          { [weak self] _ in
            MainActor.assumeIsolated { self?.letGo() }
          }
        }
      }

      private func unwatchFocus()
      {
        focusWatchers.forEach { NotificationCenter.default.removeObserver($0) }
        focusWatchers = []
      }

      private func letGo()
      {
        guard isRunning else { return }

        Game.Runtime.shared.releaseAll()
        heldModifiers = []
        releaseMouse()
      }

      /// Hides the pointer and keeps it in place, so that the mouse only turns the camera.
      private func holdMouse()
      {
        guard !holdsMouse else { return }

        CGAssociateMouseAndMouseCursorPosition(0)
        NSCursor.hide()
        holdsMouse = true
      }

      private func releaseMouse()
      {
        guard holdsMouse else { return }

        CGAssociateMouseAndMouseCursorPosition(1)
        NSCursor.unhide()
        holdsMouse = false
      }

      /// Sends shift, control and option to the game as keys of their own.
      private func sendModifiers(_ flags: NSEvent.ModifierFlags)
      {
        let keys: [(NSEvent.ModifierFlags, String)] = [
          (.shift, "Shift"),
          (.control, "Ctrl"),
          (.option, "Alt"),
        ]

        for (flag, name) in keys where flags.contains(flag) != heldModifiers.contains(flag)
        {
          Game.Runtime.shared.send(.key(name,
                                        pressed: flags.contains(flag)))
        }

        heldModifiers = flags.intersection([.shift, .control, .option])
      }

      private static let escape: UInt16 = 53

      /// The keys that type nothing, by their Mac key codes and the names Godot gives them.
      private static let namedKeys: [UInt16: String] = [
        36: "Enter",
        48: "Tab",
        49: "Space",
        51: "Backspace",
        123: "Left",
        124: "Right",
        125: "Down",
        126: "Up",
      ]

      /// Returns the name Godot knows a key by, or nil for keys a game cannot use.
      private static func keyName(_ event: NSEvent) -> String?
      {
        if let named = namedKeys[event.keyCode] { return named }

        guard let typed = event.charactersIgnoringModifiers?.uppercased(),
              typed.count == 1,
              typed.first?.isLetter == true || typed.first?.isNumber == true
        else { return nil }

        return typed
      }

    #else

      private func releaseMouse()
      {}

      private func handBackInput()
      {}

      private func watchFocus()
      {}

      private func unwatchFocus()
      {}

    #endif
  }
}
