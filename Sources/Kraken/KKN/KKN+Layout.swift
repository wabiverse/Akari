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
import simd
import protocol SwiftCrossUI.ObservableObject
import struct SwiftCrossUI.ViewSize
#if os(macOS)
  import AppKit
  import UniformTypeIdentifiers
#endif
import class SwiftCrossUI.Published

extension Kraken
{
  /// the 3d viewport's editing state, its modes, tools, selection and 3d cursor
  @MainActor
  final class Layout: ObservableObject
  {
    enum Mode
    {
      case object
      case edit
    }

    enum Tool: Int, CaseIterable
    {
      case select
      case cursor
      case move
      case rotate
      case scale
      case transform
    }

    enum Tab: String, CaseIterable
    {
      case layout = "Layout"
      /// dressing a set out of the asset libraries, objects down the side and materials along the bottom
      case assets = "Assets"
      case modeling = "Modeling"
      case shading = "Shading"
      case sculpting = "Sculpting"
    }

    struct Widget
    {
      var path: String
      var kind: Kraken.SceneEdit.WidgetKind
      var world: simd_double4x4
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
      var local: simd_double4x4
      var parent: simd_double4x4

      var world: simd_double4x4
      {
        parent * local
      }
    }

    @Published var tab: Tab = .layout
    @Published var mode: Mode = .object

    /// the icons of object, edit and sculpt mode, the same in their menu, the header and the touch bar
    static let objectSymbol = "cube"
    static let editSymbol = "point.3.filled.connected.trianglepath.dotted"
    static let sculptSymbol = "hand.draw.fill"

    /// the icon of the mode the viewport is in
    var modeSymbol: String
    {
      tab == .sculpting ? Self.sculptSymbol : mode == .edit ? Self.editSymbol : Self.objectSymbol
    }

    @Published var shading: ViewportShading = .rendered
    @Published var tool: Tool = .select
    @Published var selectMode: SelectMode = .vertex
    @Published var selection: [String] = []
    /// the light probe bake the viewport is waiting on, for the status bar and the touch top bar
    var probeBake: Akari.RenderEngine.ProbeBake?
    {
      bakeWatch.bake
    }

    /// its own model, so a progress tick only redraws the progress and not every panel
    let bakeWatch = BakeWatch()

    /// the add panel views library assets in a studio instead of adding them, kept between launches
    @Published var viewsAssets = UserDefaults.standard.bool(forKey: Layout.viewsAssetsKey)
    {
      didSet
      {
        UserDefaults.standard.set(viewsAssets, forKey: Self.viewsAssetsKey)
        if !viewsAssets { viewer.close() }
      }
    }

    private static let viewsAssetsKey = "KrakenViewsAssets"

    /// the studio the add panel shows assets in while it views them
    lazy var viewer = AssetViewer(host: hydra, scene: engine)
    @Published var overlays = true
    {
      didSet { applyOverlays() }
    }

    /// the shot's layers, strongest first, and the department layer edits go to
    @Published var layers: [(identifier: String, name: String)] = []
    @Published var department = ""

    /// the variant edits go into, nil while editing the layer itself
    @Published var editingVariant: String?

    /// the render settings the hud edits, for scripts
    var settings: HUDState?
    {
      didSet { settings?.world = world }
    }
    @Published var xray = false
    @Published var showsToolbar = true

    /// transforms snap to whole steps the way a held ctrl does, for when there's no keyboard
    @Published var snaps = false

    /// the screen's safe area as the touch layout last saw it, which swiftcrossui's own size misses after a rotation
    @Published var safeArea: ViewSize?

    /// picks add to the selection the way a held shift does, for when there's no keyboard
    @Published var extendsSelection = false

    weak var viewport: LayoutView?
    var cursor = SIMD3<Double>.zero
    var widgets: [Widget] = []
    var placements: [String: Placement] = [:]
    var mesh: EditMesh?
    var meshWorld = matrix_identity_double4x4

    /// the message the viewport shows at the bottom. every message is also posted to the info log, and failures post as errors
    var status = ""
    {
      didSet
      {
        statusSerial += 1
        MessageBus.shared.post(.status, status, level: MessageBus.level(of: status))
      }
    }

    /// counts up with every status message, so the viewport shows a repeated message again
    private(set) var statusSerial = 0

    /// the live numbers shown while a transform or a light handle is dragged. they replace the status message but never go to the log
    var readout = ""
    {
      didSet { readoutSince = Date() }
    }

    private(set) var readoutSince = Date.distantPast

    let hydra: Hydra.RenderEngine
    let engine: Akari.RenderEngine
    let inspector: Inspector

    /// the renderer the scene's viewport draws with, kept for as long as the layout lives.
    lazy var viewportRenderer = ViewportRenderer(hydra: hydra)

    /// keyframe editing for the properties, viewport and dope sheet
    lazy var keyframes = Keyframes(layout: self)

    /// the sky and fog the world tab edits and keys
    lazy var world = WorldState(layout: self)

    /// the sculpting session the sculpting tab works in
    lazy var sculpt: Sculpt =
    {
      let sculpt = Sculpt()
      sculpt.layout = self
      return sculpt
    }()

    let driver: Akari.FrameDriver?

    /// the stage up axis and units, kept current as scenes open and change
    var isZUp: Bool
    var metersPerUnit: Double

    /// whether anything was edited since the scene was opened or last saved
    var edited = false

    /// the scene's file, nil for a new scene that only lives in memory
    var sceneURL: URL?

    /// the app's part of a scene change, its title, render output, playback range and probes
    var adoptStage: (@MainActor (URL?, [Double]) -> Void)?

    /// toggles in and out of the render camera's view, what numpad 0 does
    var toggleCamera: (@MainActor () -> Void)?

    /// opens the preferences, what command comma does
    var showPreferences: (@MainActor () -> Void)?

    /// whether the orbit view projects parallel rays
    @Published var orthographic = false

    /// whether the orthographic view came from an axis snap, orbiting away then turns it back to perspective
    var axisOrthographic = false

    /// bumped whenever the scene's prims change, for views listing them
    var sceneRevision = 0

    /// set while a modal transform owns the selection's placements, or a light handle owns its widget
    var dragging: Drag?
    {
      didSet { engine.labfx.isEditing = dragging != nil }
    }

    var hidden: [String] = []

    var widgetPaths: [String] = []
    var rescan = true
    var refreshing = false

    /// the undo history. it only changes on the frame queue, in order with the edits it records
    let history = History()

    /// returns the frame range and rate that a save writes into the scene, or nil when the user hasn't changed them
    var timelineToSave: (@MainActor () -> Authoring.Timeline?)?

    /// the current selection. each action stores it so undo and redo can select it again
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
      isZUp = UsdGeom.getUpAxis(for: hydra.stage) == .z
      metersPerUnit = UsdGeom.getMetersPerUnit(for: hydra.stage)

      self.driver?.select(objects: [])
      if let launch = Kraken.parseArgs().viewport.shading { tabShading[tab] = launch }
      setShading(tabShading[tab] ?? .solid)
      if !Kraken.parseArgs().viewport.overlays { overlays = false }
      applyOverlays()
      inspector.layout = self

      // every action, undo and redo goes to the message bus, so the info log reads like the history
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
          MessageBus.shared.collectUSD()
        }
      }

      RunLoop.main.add(timer, forMode: .common)
      self.timer = timer
    }

    /// picks up the viewport's light probe bake progress
    private func followBake()
    {
      let bake = engine.probeBake
      if bake != bakeWatch.bake { bakeWatch.bake = bake }
    }

    /// the light probe bake progress.
    final class BakeWatch: ObservableObject
    {
      @Published var bake: Akari.RenderEngine.ProbeBake?
    }

    /// one meter in the stage's units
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

    /// coalesces writes where only the latest one matters, like a drag's transforms or points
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

    /// starts a named undoable action. every stage edit asked for after this call belongs to it until the next action starts.
    /// the action starts on the frame queue in order with the edits, so the history always matches what the journal recorded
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

    /// throws away the open action and reverts what it changed, for an interaction that was cancelled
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

      let history = history

      restore(else: "Nothing to redo") { history.redo().map { ($0, $0.after ?? $0.before) } }
    }

    /// moves through the history on the frame queue, then restores the selection, the edit mesh and the panels to match
    private func restore(else empty: String,
                         _ move: @escaping @Sendable () -> (action: Action, selection: Selection)?)
    {
      let editing = mode == .edit ? mesh?.path : nil
      let time = hydra.currentTimeCode

      onStage
      { [self] stage in
        let moved = move()
        let reloaded = moved == nil ? nil : editing.map { Self.readMesh(stage, $0, time) } ?? nil

        DispatchQueue.main.async
        { [weak self] in
          guard let self else { return }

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

          // undo restores the keys too so refresh them
          self.inspector.reload()
          self.keyframes.changed(reload: false)
        }
      }
    }

    /// writes the scene's changed layers. a new scene asks for a file first and `path` saves it as that file instead
    func save(as path: String? = nil,
              then done: (@MainActor () -> Void)? = nil)
    {
      guard path != nil || !isUntitled
      else
      {
        askSaveAs(then: done)
        return
      }

      // a sculpt waiting to be written goes in first so the save carries it
      if tab == .sculpting { sculpt.flush(now: true) }

      let time = hydra.currentTimeCode
      let timeline = timelineToSave?()
      let history = history
      let name = path.map { URL(fileURLWithPath: $0).lastPathComponent } ?? sceneURL?.lastPathComponent ?? "scene"
      status = "Saving \(name)"

      onStage
      { [self] stage in
        // close the last interaction's action first, so the save never lands in the middle of one
        history.settle()

        // applying a modifier only reaches the shot here, everything else it does stays in the session layer
        Modifiers.flush(stage, Modifiers.stacked(stage), time)

        // the sculpt volumes written so far are what the saved surfaces hash to, so they stay cached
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

          // saved under another name, so that file is the scene from now on
          if let path
          {
            self.replaceStage(with: URL(fileURLWithPath: path),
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

    /// runs `body` on the edit mesh as one undoable edit, then writes it
    func editMesh(_ name: String = "Edit Mesh",
                  _ body: (inout EditMesh, simd_double4x4) -> Void)
    {
      guard var current = mesh else { return }

      checkpoint(name)
      body(&current, meshWorld)
      mesh = current
      writeMesh()
    }

    func writeMesh()
    {
      guard let mesh else { return }

      let path = mesh.path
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
      let sharp = mesh.sharp.sorted { ($0.a, $0.b) < ($1.a, $1.b) }.flatMap
      {
        [
          Int32($0.a),
          Int32($0.b),
        ]
      }

      let time = hydra.currentTimeCode
      meshWriter.submit(hydra)
      { stage in
        // the edit goes onto the cage, so the stacks result comes off first and goes back on after
        Modifiers.clearSession(stage, path)
        SceneEdit.setMesh(stage,
                          path,
                          flat,
                          counts,
                          indices,
                          creases: creases,
                          creaseSharpness: creaseSharpness,
                          sharp: sharp)
        Modifiers.sync(stage, path, time)
      }
    }
  }
}
