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
import AkariRender
import CxxStdlib
import Foundation
import HdAkari
import HydraKit
import protocol SwiftCrossUI.ObservableObject
import struct SwiftCrossUI.ViewSize
#if os(macOS)
  import AppKit
  import UniformTypeIdentifiers
#endif
import class SwiftCrossUI.Published

extension Kraken
{
  /// The 3D viewport's editing state: its modes, tools, selection and 3D cursor.
  @MainActor
  final class Layout: ObservableObject
  {
    enum Mode
    {
      case object
      case edit
      /// Posing a character's bones, which control Tab does.
      case pose
      /// Building the skeleton itself, which Tab does with a character's bones.
      case bones
      /// Painting how much of a mesh follows each bone.
      case weights

      /// Whether a character is posing in it.
      var poses: Bool
      {
        self == .pose
          || self == .bones
          || self == .weights
      }
    }

    enum Tool: Int, CaseIterable
    {
      case select
      case cursor
      case move
      case rotate
      case scale
      case transform

      var title: String
      {
        switch self
        {
          case .select: "Select"
          case .cursor: "Cursor"
          case .move: "Move"
          case .rotate: "Rotate"
          case .scale: "Scale"
          case .transform: "Transform"
        }
      }

      var help: String
      {
        switch self
        {
          case .select: "Picks what you click, or everything inside a box you drag"
          case .cursor: "Places the 3D cursor, where new objects appear"
          case .move: "Moves the selection along the arrows. G moves it freely"
          case .rotate: "Turns the selection around the rings. R turns it freely"
          case .scale: "Resizes the selection along the handles. S resizes it freely"
          case .transform: "Moves, turns and resizes with one set of handles"
        }
      }
    }

    enum Tab: String, CaseIterable
    {
      case layout = "Layout"
      case modeling = "Modeling"
      case sculpting = "Sculpting"
      /// Lays a mesh's uvs out beside the mesh.
      case uvs = "UV Editing"
      /// Paints on the pictures that materials read, in the viewport and on the picture itself.
      case painting = "Texture Paint"
      case shading = "Shading"
      /// Grooms hair by hand, on the mesh that is selected or the hair the scene already has.
      case grooming = "Strands"
      /// Plays the clips of a rigged character, picked from a list down the side.
      case animation = "Animation"
      /// Builds meshes, materials and game logic out of nodes, with the result above them.
      case nodes = "Nodes"
      /// Writes and runs swift beside the scene it changes.
      case scripting = "Scripting"
      /// Dressing a set out of the asset libraries, with objects down the side and materials along the bottom.
      case assets = "Assets"
      /// Plays the stage as a game. Godot runs it, and Akari draws it.
      case game = "Game"
    }

    struct Widget
    {
      var path: String
      var kind: Kraken.SceneEdit.WidgetKind
      var world: Akari.Math.Double4x4
      var size: Double
      var size2: Double
      var angle: Double
      var focalLength: Double
      var horizontalAperture: Double
      var verticalAperture: Double
      var orthographic = false
    }

    struct Placement
    {
      var local: Akari.Math.Double4x4
      var parent: Akari.Math.Double4x4

      var world: Akari.Math.Double4x4
      {
        parent * local
      }
    }

    @Published var tab: Tab = .layout
    {
      didSet
      {
        // A character picked before the tab opened still needs its pictures.
        if tab == .animation, oldValue != tab, let character = inspector.character
        {
          PoseThumbnails.shared.prepare(character: character,
                                        layout: self)
        }
        // Each tab opens with all of its areas and no popup.
        if oldValue != tab
        {
          maximized = nil
          showsOverlayOptions = false
          showsGizmoOptions = false
          showsShadingOptions = false
        }
      }
    }

    /// The usd skel characters of the scene, found when the animation tab opens.
    @Published var characters: [String] = []
    @Published var mode: Mode = .object

    /// The icons of object, edit and sculpt mode, which are the same in their menu, the header and the touch bar.
    static let objectSymbol = "cube"
    static let editSymbol = "point.3.filled.connected.trianglepath.dotted"
    static let sculptSymbol = "hand.draw.fill"
    static let groomSymbol = "comb.fill"
    static let poseSymbol = "figure.stand"
    static let weightsSymbol = "paintbrush"

    /// The drawn icon of the mode the viewport is in, which is the same in its menu and the header.
    var modeIcon: ModeIcon
    {
      guard tab != .sculpting else { return .sculpt }
      guard tab != .grooming else { return .groom }
      guard tab != .painting else { return .paint }

      return switch mode
      {
        case .object: .object
        case .edit,
             .bones: .edit
        case .pose: .pose
        case .weights: .weights
      }
    }

    /// The system symbol of the mode the viewport is in, for the touch bar's button.
    var modeSymbol: String
    {
      guard tab != .sculpting else { return Self.sculptSymbol }
      guard tab != .grooming else { return Self.groomSymbol }

      return switch mode
      {
        case .object: Self.objectSymbol
        case .edit,
             .bones: Self.editSymbol
        case .pose: Self.poseSymbol
        case .weights: Self.weightsSymbol
      }
    }

    /// The name of the mode the viewport is in, which is the same in its header, its menu and the corner of the
    /// viewport.
    var modeName: String
    {
      guard tab != .sculpting else { return "Sculpt Mode" }
      guard tab != .grooming else { return "Groom Mode" }
      guard tab != .painting else { return "Texture Paint" }

      return switch mode
      {
        case .object: "Object Mode"
        case .edit,
             .bones: "Edit Mode"
        case .pose: "Pose Mode"
        case .weights: "Weight Paint"
      }
    }

    @Published var shading: ViewportShading = .rendered
    @Published var tool: Tool = .select
    /// The axes that Edit Mode changes both sides of a mesh across.
    @Published var mirror = MirrorAxes()
    @Published var selectMode: SelectMode = .vertex
    @Published var selection: [String] = []
    /// The light probe bake the viewport is waiting on, for the status bar and the touch top bar.
    var probeBake: Akari.RenderEngine.ProbeBake?
    {
      bakeWatch.bake
    }

    /// The bake progress has its own model, so that a progress tick only redraws the progress and not every panel.
    let bakeWatch = BakeWatch()

    /// Whether the add panel views library assets in a studio instead of adding them, kept between launches.
    @Published var viewsAssets = UserDefaults.standard.bool(forKey: Layout.viewsAssetsKey)
    {
      didSet
      {
        UserDefaults.standard.set(viewsAssets, forKey: Self.viewsAssetsKey)
        if !viewsAssets { viewer.close() }
      }
    }

    private static let viewsAssetsKey = "KrakenViewsAssets"

    /// The studio the add panel shows assets in while it views them.
    lazy var viewer = AssetViewer(host: hydra, scene: engine)
    @Published var overlays = true
    {
      didSet { applyOverlays() }
    }

    /// What the overlays draw while they are on.
    @Published var overlayParts = OverlayParts()
    {
      didSet { applyOverlays() }
    }

    /// The sky the material preview is lit by.
    @Published var previewSky = PreviewSky()
    {
      didSet { applyPreviewSky() }
    }

    /// The gizmos that show over the scene.
    @Published var gizmos = Gizmos()

    /// Whether the options of the gizmos are open under their button in the header.
    @Published var showsGizmoOptions = false

    /// Whether the options of the shading are open under their button in the header.
    @Published var showsShadingOptions = false

    /// Whether the options of the overlays are open under their button in the header.
    @Published var showsOverlayOptions = false

    /// Whether a game runs in the viewport. The viewport then shows only the game, with none of the editor's overlays
    /// and tools.
    @Published private(set) var playsGame = false
    {
      didSet { applyOverlays() }
    }

    /// Called by the game session to tell the layout as the game starts and stops.
    func gameRuns(_ runs: Bool)
    {
      guard runs != playsGame else { return }

      playsGame = runs
      driver?.outlinesSelection = !runs
      settings?.outlinesSelection = !runs

      // A popup menu left open would sit over the game, so it closes as the game starts.
      #if os(macOS)
        if runs { MenuPanel.closeAll() }
      #endif
    }

    /// Whether the game fills the screen, with every editor bar and panel put away around its viewport.
    @Published private(set) var gameFillsScreen = false

    /// Called by the game session to tell the layout as the game fills the screen and leaves it.
    func gameFills(_ fills: Bool)
    {
      guard fills != gameFillsScreen else { return }

      gameFillsScreen = fills
    }

    /// The shot's layers, strongest first, and the department layer that edits go to.
    @Published var layers: [(identifier: String, name: String)] = []
    @Published var department = ""

    /// The variant that edits go into, or nil while editing the layer itself.
    @Published var editingVariant: String?

    /// The render settings the HUD edits, for scripts.
    var settings: HUDState?
    {
      didSet { settings?.world = world }
    }

    @Published var xray = false
    @Published var showsToolbar = true
    /// Whether the viewport draws every empty. When this is off, an empty only shows while it is selected.
    @Published var showsEmpties = false

    /// Whether transforms snap to whole steps the way a held ctrl key makes them, for when there is no keyboard.
    @Published var snaps = false

    /// The screen's safe area as the touch layout last saw it, which SwiftCrossUI's own size misses after a rotation.
    @Published var safeArea: ViewSize?

    /// Whether picks add to the selection the way a held shift key makes them, for when there is no keyboard.
    @Published var extendsSelection = false

    weak var viewport: LayoutView?
    /// The swift console, once it was opened.
    weak var console: SwiftConsole?
    var cursor = SIMD3<Double>.zero
    var widgets: [Widget] = []
    var placements: [String: Placement] = [:]
    /// The selected prims that are groups, like an xform that holds other prims. The viewport marks each one's pivot
    /// with a small axis marker, since a group has no drawing of its own.
    var selectedGroups: [String] = []
    var mesh: EditMesh?
    var meshWorld = Akari.Math.Double4x4.identity

    /// The message the viewport shows at the bottom. Every message is also posted to the info log, and failures post as
    /// errors.
    var status = ""
    {
      didSet
      {
        statusSerial += 1
        MessageBus.shared.post(.status, status, level: MessageBus.level(of: status))
      }
    }

    /// Counts up with every status message, so that the viewport shows a repeated message again.
    private(set) var statusSerial = 0

    /// The live numbers shown while a transform or a light handle is dragged. They replace the status message but never
    /// go to the log.
    var readout = ""
    {
      didSet { readoutSince = Date() }
    }

    /// The bevel just made in edit mode, kept until something else changes the mesh so that its panel can retune it.
    @Published var lastBevel: Bevel.Last?

    private(set) var readoutSince = Date.distantPast

    let hydra: Hydra.RenderEngine
    let engine: Akari.RenderEngine
    let inspector: Inspector
    /// The character the animation tab poses from its avars.
    let posing = PoseSession()
    /// The clip the animation tab plays on a character, straight to the renderer.
    let clipPreview = ClipPreview()
    /// How the animation tab fits another character's clips to the selected one.
    let retargeting = RetargetSession()
    let footPlanting = FootPlantSession()
    /// The tracks of clips that the sequence editor shows.
    let sequencing = SequenceSession()
    /// The garment that drapes in the viewport.
    let cloth = Cloth.Session()
    /// The hair that is groomed in the viewport.
    let groom = Groom.Session()
    /// The picture and uvs that the image and uv editors show.
    let images = ImageSession()
    /// Painting on the pictures of the selected mesh's material.
    let painting = TexturePainting()
    /// The node graph being edited.
    let nodes = Nodes.Session()

    /// The renderer the scene's viewport draws with, kept for as long as the layout lives.
    lazy var viewportRenderer = ViewportRenderer(hydra: hydra)

    /// Keyframe editing for the properties, the viewport and the dope sheet.
    lazy var keyframes = Keyframes(layout: self)

    /// The sky and fog that the world tab edits and keys.
    lazy var world = WorldState(layout: self)

    /// The sculpting session that the sculpting tab works in.
    lazy var sculpt: Sculpt =
    {
      let sculpt = Sculpt()
      sculpt.layout = self
      return sculpt
    }()

    /// The game that the game tab plays.
    lazy var shadingWatch = ShadingWatch(layout: self)

    lazy var game: GameSession =
    {
      let game = GameSession()
      game.layout = self
      return game
    }()

    let driver: Akari.FrameDriver?

    /// The stage's up axis and units, kept current as scenes open and as edits, undo and redo change them.
    @Published var stageMetrics: StageMetrics

    /// The stage's up axis and units, as a panel shows them.
    struct StageMetrics: Equatable
    {
      var isZUp: Bool
      var metersPerUnit: Double
      var kilogramsPerUnit: Double
      var timeCodesPerSecond: Double
    }

    /// Whether the stage's up axis is z.
    var isZUp: Bool
    {
      stageMetrics.isZUp
    }

    /// How many meters one unit of the stage is.
    var metersPerUnit: Double
    {
      stageMetrics.metersPerUnit
    }

    /// Whether anything was edited since the scene was opened or last saved.
    var edited = false

    /// The scene's file, or nil for a new scene that only lives in memory.
    var sceneURL: URL?

    /// The app's part of a scene change: its title, render output, playback range and probes.
    var adoptStage: (@MainActor (URL?, [Double]) -> Void)?

    /// Toggles in and out of the render camera's view, which is what numpad 0 does.
    var toggleCamera: (@MainActor () -> Void)?

    /// Whether the viewport looks through a camera of the scene.
    var looksThroughCamera: (@MainActor () -> Bool)?

    /// Opens the preferences, which is what command comma does.
    var showPreferences: (@MainActor () -> Void)?

    /// Whether the orbit view projects parallel rays.
    @Published var orthographic = false

    /// Whether the orthographic view came from an axis snap. Orbiting away then turns it back to perspective.
    var axisOrthographic = false

    /// Bumped whenever the scene's prims change, for the views that list them.
    var sceneRevision = 0
    /// Counts each write of the mesh in Edit Mode.
    private(set) var meshRevision = 0
    /// Counts everything that can change what a mesh looks like.
    var surfaceRevision: Int
    {
      keyframes.revision &+ meshRevision
    }

    /// Whether the outliner lists every prim on the stage, including material networks, rather than only the scene.
    var outlinerShowsEverything = false

    /// The sizes of the workspace's areas. They are kept in their own object so that dragging an edge only lays out the
    /// areas it resizes.
    let areas = AreaSizes()

    /// Shows a script in the script editor, once the workspace has one.
    var openScript: (URL) -> Void = { _ in }

    /// What each area shows when it differs from the tab, keyed by tab and area.
    @Published var areaKinds: [String: AreaKind] = [:]
    /// The areas that splitting made inside each workspace area, keyed by tab and area. An area that was never split
    /// has none.
    @Published var areaTrees: [String: AreaNode] = [:]
    /// the split areas as an edge drags them, which take the place of the ones above until it lets go
    var draggedTrees: [String: AreaNode] = [:]
    /// The workspace areas that joins took in, keyed by tab and area. They stay away until something brings them back.
    @Published var goneAreas: Set<String> = []
    /// Hides a workspace area that a join took in, when the workspace can hide it. The workspace sets it.
    var hidesArea: ((AreaSlot) -> Bool)?
    /// Whether the workspace's toggles and the open tab show a workspace area. The workspace sets it.
    var showsArea: ((AreaSlot) -> Bool)?
    /// Viewports shown outside the middle area, keyed by tab and area.
    var extraViewports: [String: ExtraViewport] = [:]
    /// The area filling the window, or none when every area shows.
    @Published var maximized: AreaSlot?
    /// Shows an editor in an area. The workspace sets this to make room for it.
    lazy var pickArea: (AreaKind, AreaSlot) -> Void =
    { [weak self] kind, slot in self?.setAreaKind(kind,
                                                  in: slot) }

    /// Set while a modal transform owns the selection's placements, or while a light handle owns its widget.
    var dragging: Drag?
    {
      didSet { engine.labfx.isEditing = dragging != nil }
    }

    var hidden: [String] = []

    var widgetPaths: [String] = []
    var rescan = true
    var refreshing = false

    /// The undo history. It only changes on the frame queue, in order with the edits it records.
    let history = History()

    /// Returns the frame range and rate that a save writes into the scene, or nil when the user hasn't changed them.
    var timelineToSave: (@MainActor () -> Authoring.Timeline?)?

    /// Brings the playback and the renders up to the stage's time codes per second after an edit changes them.
    var adoptTimeCodes: (@MainActor (Double) -> Void)?

    /// The current selection. Each action stores it so that undo and redo can select it again.
    private var step: Selection
    {
      Selection(prims: selection,
                verts: mesh?.verts ?? [],
                edges: mesh?.edges ?? [],
                faces: mesh?.selectedFaces ?? [])
    }

    var tabShading: [Tab: ViewportShading] = [
      .layout: .solid,
      .assets: .rendered,
      .modeling: .solid,
      .shading: .materialPreview,
      .sculpting: .solid,
      .uvs: .solid,
      .painting: .materialPreview,
      .grooming: .rendered,
      .animation: .rendered,
      .nodes: .rendered,
      .scripting: .solid,
      .game: .rendered,
    ]
    let transformWriter = Writer()
    private let meshWriter = Writer()
    let lightWriter = Writer()
    private var timer: Timer?

    init(engine: Akari.RenderEngine,
         hydra: Hydra.RenderEngine,
         driver: any Akari.HydraFrameDriver)
    {
      self.engine = engine
      self.hydra = hydra
      self.driver = driver as? Akari.FrameDriver
      inspector = Inspector(hydra: hydra)
      stageMetrics = StageMetrics(isZUp: UsdGeom.getUpAxis(for: hydra.stage) == .z,
                                  metersPerUnit: UsdGeom.getMetersPerUnit(for: hydra.stage),
                                  kilogramsPerUnit: Pixar.HdAkariStageKilogramsPerUnit(hydra.stage),
                                  timeCodesPerSecond: hydra.stage.GetTimeCodesPerSecond())

      self.driver?.select(objects: [])
      if let launch = Kraken.parseArgs().viewport.shading { tabShading[tab] = launch }
      setShading(tabShading[tab] ?? .solid)
      if !Kraken.parseArgs().viewport.overlays { overlays = false }
      skydome = Kraken.Skydome.first
      applyOverlays()
      inspector.layout = self
      posing.layout = self
      cloth.layout = self
      groom.layout = self
      nodes.layout = self
      images.layout = self
      painting.layout = self
      clipPreview.layout = self
      sequencing.layout = self

      // Every action, undo and redo goes to the message bus, so that the info log reads like the history.
      history.onChange =
      { event, _ in
        guard !event.isEmpty else { return }

        let undoing = event.hasPrefix("Undo ") || event.hasPrefix("Redo ")
        MessageBus.shared.post(undoing ? .history : .edit, event)
      }

      MessageBus.shared.listenToUSD()

      let timer = Timer(timeInterval: 0.2, repeats: true)
      { [weak self] _ in
        MainActor.assumeIsolated
        {
          self?.refresh()
          self?.followBake()
          self?.shadingWatch.look()
          MessageBus.shared.collectUSD()
        }
      }

      RunLoop.main.add(timer, forMode: .common)
      self.timer = timer
    }

    /// Picks up the viewport's light probe bake progress.
    private func followBake()
    {
      let bake = engine.probeBake
      if bake != bakeWatch.bake { bakeWatch.bake = bake }
    }

    /// The light probe bake progress.
    final class BakeWatch: ObservableObject
    {
      @Published var bake: Akari.RenderEngine.ProbeBake?
    }

    /// One meter in the stage's units.
    var unit: Double
    {
      1 / max(metersPerUnit, 1e-9)
    }

    var active: String?
    {
      selection.last
    }

    var up: SIMD3<Double>
    {
      isZUp ? SIMD3(0, 0, 1) : SIMD3(0, 1, 0)
    }

    // MARK: stage access

    /// Coalesces writes where only the latest one matters, like a drag's transforms or points.
    final class Writer: @unchecked Sendable
    {
      private let lock = NSLock()
      private var pending: (@Sendable (UsdStage) -> Void)?
      private var scheduled = false

      func submit(_ hydra: Hydra.RenderEngine,
                  _ work: @escaping @Sendable (UsdStage) -> Void)
      {
        let schedule = lock.withLock
        {
          pending = work
          defer { scheduled = true }
          return !scheduled
        }

        guard schedule else { return }
        hydra.performOnFrameQueue
        {
          let work = self.lock.withLock
          {
            defer
            {
              self.pending = nil
              self.scheduled = false
            }

            return self.pending
          }

          work?(hydra.stage)
        }
      }
    }

    func onStage(_ work: @escaping @Sendable (UsdStage) -> Void)
    {
      let hydra = hydra
      hydra.performOnFrameQueue { work(hydra.stage) }
    }

    /// Starts a named undoable action. Every stage edit asked for after this call belongs to it until the next action
    /// starts. The action starts on the frame queue in order with the edits, so the history always matches what the
    /// journal recorded.
    func checkpoint(_ name: String = "Edit")
    {
      edited = true
      let selection = step
      let history = history
      onStage
      { stage in
        Authoring.watch(stage)
        history.begin(name, selection: selection)
      }
    }

    /// Throws away the open action and reverts what it changed, for an interaction that was cancelled.
    func cancelAction()
    {
      let history = history
      onStage { _ in history.cancel() }
    }

    func undo()
    {
      if tab == .sculpting
      {
        sculpt.undo()
        return
      }
      if tab == .painting, painting.undo() { return }

      let now = step
      let history = history

      restore(else: "Nothing to undo") { history.undo(selection: now).map { ($0, $0.before) } }
    }

    func redo()
    {
      if tab == .sculpting
      {
        sculpt.redo()
        return
      }
      if tab == .painting, painting.redo() { return }

      let history = history

      restore(else: "Nothing to redo") { history.redo().map { ($0, $0.after ?? $0.before) } }
    }

    /// Moves through the history on the frame queue, then restores the selection, the edit mesh and the panels to
    /// match.
    private func restore(else empty: String,
                         _ move: @escaping @Sendable () -> (action: Action, selection: Selection)?)
    {
      let editing = mode == .edit ? mesh?.path : nil
      let time = hydra.currentTimeCode
      let was = stageMetrics
      nonisolated(unsafe) let engine = engine

      onStage
      { [self] stage in
        let moved = move()
        if moved != nil { Modifiers.resyncGraphs(stage, time) }
        let reloaded = moved == nil ? nil : editing.map { Self.readMesh(stage, $0, time) } ?? nil
        // An undo or redo can change the stage's up axis or units, and everything that follows them follows it.
        let metrics = Self.adoptStageMetrics(stage,
                                             engine: engine,
                                             hydra: hydra,
                                             was: was)

        DispatchQueue.main.async
        { [weak self] in
          guard let self else { return }

          self.stageMetricsAdopted(metrics)
          guard let target = moved?.selection
          else
          {
            self.status = empty
            return
          }

          if editing != nil
          {
            if var next = reloaded
            {
              next.mode = self.selectMode
              let count = next.points.count
              next.verts = target.verts.filter { $0 < count }
              next.edges = target.edges.filter { $0.b < count }
              next.selectedFaces = target.faces.filter { $0 < next.faces.count }
              self.mesh = next
            }
            else
            {
              self.exitEdit()
            }
          }

          self.primsChanged()
          self.select(target.prims)

          // Undo restores the keys too, so refresh them.
          self.inspector.reload()
          self.keyframes.changed(reload: false)
          self.posing.reload()
          self.groom.reload()
        }
      }
    }

    /// Writes the scene's changed layers. A new scene or a showcase asks for a file first, and `path` saves it as that
    /// file instead.
    func save(as path: String? = nil,
              then done: (@MainActor () -> Void)? = nil)
    {
      guard path != nil || !(isUntitled || isShowcase)
      else
      {
        askSaveAs(then: done)
        return
      }

      // A sculpt waiting to be written goes in first, so that the save carries it.
      if tab == .sculpting { sculpt.flush(now: true) }
      images.savePictures()

      let time = hydra.currentTimeCode
      let timeline = timelineToSave?()
      let history = history
      let name = path.map { URL(fileURLWithPath: $0).lastPathComponent } ?? sceneURL?.lastPathComponent ?? "scene"
      status = "Saving \(name)"

      onStage
      { [self] stage in
        // Close the last interaction's action first, so that the save never lands in the middle of one.
        history.settle()

        // Applying a modifier only reaches the shot here. Everything else it does stays in the session layer.
        Modifiers.flush(stage, Modifiers.stacked(stage), time)

        // The sculpt volumes written so far are what the saved surfaces hash to, so they stay cached.
        SculptCache.claimPending()
        let result = Authoring.save(stage,
                                    as: path,
                                    timeline: timeline)

        DispatchQueue.main.async
        { [weak self] in
          guard let self else { return }

          self.status = result.saved ? "Saved \(name)" : "Couldn't save \(result.failed.joined(separator: ", "))"
          guard result.saved else { return }

          self.edited = false

          // The scene was saved under another name, so that file is the scene from now on.
          if let path
          {
            let saved = URL(fileURLWithPath: path)

            // A showcase takes the script that plays it along, unless there is one of that name already.
            if self.isShowcase, let scene = self.sceneURL, let script = ScriptHost.script(of: scene)
            {
              try? FileManager.default.copyItem(at: script,
                                                to: saved.deletingPathExtension().appendingPathExtension("swift"))
            }

            self.replaceStage(with: saved,
                              asking: false,
                              keepView: true,
                              then: done)
          }
          else
          {
            self.primsChanged()
            done?()
          }
        }
      }
    }

    // MARK: edit mode

    /// Runs `body` on the edit mesh as one undoable edit, then writes the mesh.
    func editMesh(_ name: String = "Edit Mesh",
                  _ body: (inout EditMesh, Akari.Math.Double4x4) -> Void)
    {
      guard var current = mesh else { return }

      lastBevel = nil
      checkpoint(name)
      body(&current, meshWorld)
      mesh = current
      writeMesh()
    }

    /// Closes the gaps between the selected verts that have up to `sides` sides, and returns how many there were.
    @discardableResult
    func fillHoles(sides: Int) -> Int
    {
      var count = 0
      editMesh("Fill Holes") { mesh, _ in count = mesh.fillHoles(sides: sides) }
      return count
    }

    func writeMesh()
    {
      guard let mesh else { return }

      let path = mesh.path
      reopenSculpt(changed: [path])
      let flat = mesh.points.flatMap { [$0.x, $0.y, $0.z] }
      let counts = mesh.faces.map { Int32($0.count) }
      let indices = mesh.faces.flatMap { $0.map(Int32.init) }
      let creased = mesh.creases.sorted { ($0.key.a, $0.key.b) < ($1.key.a, $1.key.b) }
      let creases = creased.flatMap
      {
        [
          Int32($0.key.a),
          Int32($0.key.b),
        ]
      }
      let creaseSharpness = creased.map { $0.value * EditMesh.creaseSharpness }
      let sharp = Edge.pairs(mesh.sharp)
      let seams = Edge.pairs(mesh.seams)

      let time = hydra.currentTimeCode
      meshWriter.submit(hydra)
      { [weak self] stage in
        // The edit goes onto the cage, so the stack's result comes off first and goes back on afterward.
        Modifiers.clearSession(stage, path)
        SceneEdit.setMesh(stage,
                          path,
                          flat,
                          counts,
                          indices,
                          creases: creases,
                          creaseSharpness: creaseSharpness,
                          sharp: sharp,
                          seams: seams)
        Modifiers.sync(stage, path, time)
        DispatchQueue.main.async { [weak self] in self?.meshRevision += 1 }
      }
    }
  }
}
