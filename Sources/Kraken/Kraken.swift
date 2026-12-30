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
import AkariHydra
import AkariRender
import CxxStdlib
import Foundation
import HdAkari
import HydraKit
import SwiftCrossUI

#if os(Android)
  import AndroidBackend
#elseif os(Linux)
  import GtkBackend
#elseif os(Windows)
  import WinUIBackend
#elseif os(macOS)
  import AppKitBackend
#else
  import UIKitBackend
#endif

// Kraken, the universal realtime creation suite, rendered by akari.
#if !os(macOS)
  // Only macOS supports headless renders for now.
  @main
#endif
struct Kraken: App
{
  typealias Backend = PlatformBackend

  let hydra: Hydra.RenderEngine
  let engine: Akari.RenderEngine

  let driver: any Akari.HydraFrameDriver
  let settings: HUDState
  let layout: Layout
  let renderJob: RenderJob
  let timeline: Timeline
  let isHeadlessRender: Bool
  /// Whether Kraken runs in the background, where it opens no window.
  let isWindowless: Bool

  @State var scene: Kraken.SceneFile

  init()
  {
    // A child that dies, like the language server or the repl, or a script client that hangs up, would otherwise take
    // Kraken down with it on the next write. The write fails with an error instead.
    #if !os(Windows)
      signal(SIGPIPE, SIG_IGN)
    #endif

    #if os(macOS)
      WindowChrome.useThinScrollBars()
    #endif

    // The engine compiles its shaders before there is a window, so the bus listens first.
    MessageBus.shared.listenToEngine()

    Lib.StageManager.raiseOpenFileLimit()
    Lib.StageManager.enterWorkingFolder()

    Lib.StageManager.searchLibrary()
    Lib.StageManager.registerSchemas()
    Pixar.Bundler.shared.setup(.resources)

    Lib.StageManager.registerAkariPlugin()

    let args = Kraken.parseArgs()
    let render = args.render
    #if os(macOS)
      isHeadlessRender = render.backgroundWorker
      isWindowless = render.background
    #else
      isHeadlessRender = false
      isWindowless = false
    #endif

    var renderSettings = RenderSettings(quality: render.quality ?? Kraken.HUDState.openingQuality)
    renderSettings.subdivision = args.viewport.refineLevel
    engine = Akari.RenderEngine(settings: renderSettings)
    registerAkariRenderer(engine: engine)

    let newScene: (stage: UsdStage, fileURL: URL?) = Lib.StageManager.openOrCreateStage()

    engine.labfx.setStageUpAxis(isZUp: UsdGeom.getUpAxis(for: newScene.stage) == .z)
    engine.labfx.setStageMetersPerUnit(UsdGeom.getMetersPerUnit(for: newScene.stage))

    let lattice = args.latticeMotion.flatMap { LatticeBulbDriver(motionFile: $0) }

    // Akari reads what the meshes ask for off this stage, so it has to know the stage before hydra syncs anything.
    Pixar.HdAkariSetSyncStage(newScene.stage)

    // Hydra only looks for scene indices while it builds its render index, so the one that games move prims through
    // comes first.
    Kraken.GameXforms.shared.register()

    hydra = Hydra.RenderEngine(stage: newScene.stage,
                               selectionColor: Pixar.GfVec4f(1.0,
                                                             Float(0xA0) / 255,
                                                             Float(0x28) / 255,
                                                             1.0),
                               selectionOutlineWidth: 8,
                               rendererPluginId: Tf.Token(Akari.rendererPluginId))

    // Subdivision surfaces draw their cage by default, and `--refine-level` overrides it.
    hydra.complexity = RenderSettings.complexity(subdivision: engine.settings.subdivision)
    Lib.StageManager.frameStartView(hydra)

    // A scene opened at launch skips the layout's own open, so its modifier stacks are evaluated here.
    let stageHost = hydra
    stageHost.performOnFrameQueue { Kraken.Modifiers.syncAll(stageHost.stage, stageHost.currentTimeCode) }
    let frameDriver = Akari.FrameDriver(hydra: hydra, akari: engine)
    driver = frameDriver

    engine.adoptColorManagement(of: newScene.stage)

    let cameraView = Akari.CameraView(hydra: hydra, akari: engine)
    frameDriver.cameraView = cameraView

    let playback = Akari.Playback(hydra: hydra, akari: engine)
    frameDriver.playback = playback
    playback.onTime = { stage, time in Kraken.Modifiers.follow(stage, time) }
    if let lattice
    {
      lattice.inner = frameDriver
      lattice.time = { (playback.frame - playback.range.lowerBound) / playback.timeCodesPerSecond }
      hydra.frameDelegate = lattice
    }

    // A running game's moves go into the store before the rest of the frame.
    let gameXforms = Kraken.GameXforms.shared
    if let lattice { gameXforms.inner = lattice } else { gameXforms.inner = frameDriver }
    hydra.frameDelegate = gameXforms
    cameraView.heldTransform = { gameXforms.world($0) }

    let newRenderJob = RenderJob(renderer: Akari.FinalRender(hydra: hydra, akari: engine),
                                 cameraView: cameraView,
                                 playback: playback,
                                 defaultPath: RenderJob.defaultOutputPath(for: newScene.fileURL),
                                 arguments: render)
    renderJob = newRenderJob
    ScriptServer.renderJob = newRenderJob

    timeline = Timeline(playback: playback)
    if !isHeadlessRender
    {
      let probeTimes = Akari.Playback.probeBakeTimes(newScene.stage)
      playback.planSunBakes(newScene.stage)
      Task { @MainActor in await playback.prebakeProbes(at: probeTimes) }
      if let frame = args.viewport.frame { playback.seek(to: frame) }
      if args.viewport.play { playback.play() }
    }

    settings = HUDState(engine: engine, hydra: hydra)
    let newLayout = Layout(engine: engine,
                           hydra: hydra,
                           driver: frameDriver)
    newLayout.settings = settings
    newLayout.world.reload()
    layout = newLayout

    // The workspace ties the timeline to the scene, and without a window there is no workspace.
    if isWindowless
    {
      newLayout.adoptStage = { _, _ in newRenderJob.adoptStage() }
      newLayout.timelineToSave = { newRenderJob.timelineToSave }
      newLayout.adoptTimeCodes = { newRenderJob.adoptTimeCodes($0) }
    }

    // Scripts given with s run once the window is up.
    let scripts = args.scripts
    if !isHeadlessRender, scripts.socket { ScriptServer.start(newLayout, shared: true) }

    // The saved preferences reach the caches and the recovery before either one is first used.
    _ = Preferences.shared

    #if os(macOS)
      if !isWindowless { WindowChrome.install() }
    #endif

    // Keeps a copy of unsaved work, and offers to restore it after a crash. Nobody could answer that offer without a
    // window.
    if !isWindowless { Recovery.start(newLayout) }
    PoseThumbnails.shared.isShown = !isWindowless
    if !isHeadlessRender, !scripts.files.isEmpty
    {
      DispatchQueue.main.asyncAfter(deadline: .now() + 2)
      {
        MainActor.assumeIsolated { ScriptHost.runLaunchScripts(scripts, layout: newLayout) }
      }
    }
    scene = Kraken.SceneFile(fileURL: newScene.fileURL)

    Console.success("first light, rendering with \(Akari.rendererPluginId) on \(Akari.GPU.Capabilities.current)",
                    from: .akari)
  }

  var body: some Scene
  {
    WindowGroup("\(scene.title) ∙ Kraken (Akari v\(Akari.version))")
    {
      Workspace(engine: engine,
                hydra: hydra,
                driver: driver,
                settings: settings,
                layout: layout,
                renderJob: renderJob,
                timeline: timeline,
                scene: $scene)
        .environment(\.colorScheme, .dark)
    }
    .defaultSize(width: WorkspaceSize.first.x,
                 height: WorkspaceSize.first.y)
    .defaultLaunchBehavior(isWindowless ? .suppressed : .presented)

    // The preferences open in a window of their own where the platform has more than one window.
    Window("Preferences", id: PreferencesView.windowID)
    {
      PreferencesView()
        .environment(\.colorScheme, .dark)
    }
    .defaultSize(width: PreferencesView.defaultWidth,
                 height: PreferencesView.defaultHeight)
    .defaultLaunchBehavior(.suppressed)
  }
}

extension Kraken
{
  /// the kernel holds the scene, its authoring and the models the editors show
  enum Kernel {}

  /// the editors draw and drive each kind of area, like the viewport and the outliner
  enum Editors {}

  /// the interface holds the widgets the editors and the window are built from
  enum UI {}

  /// the window manager lays out the areas, the menus and the status bar
  enum WM {}

  /// the library holds the platform, console and file helpers everything else uses
  enum Lib {}
}
