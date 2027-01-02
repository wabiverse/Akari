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
import SwiftCrossUI
#if os(macOS)
  import AppKit
  import AppKitBackend
  import MetalKit
#else
  import UIKit
#endif

extension Kraken
{
  /// The viewport's camera from the last frame, used for drawing over it and casting rays into it.
  struct ViewCamera
  {
    let view: Akari.Math.Double4x4
    let projection: Akari.Math.Double4x4
    let size: CGSize
    let viewProjection: Akari.Math.Double4x4
    let inverse: Akari.Math.Double4x4
    let eye: SIMD3<Double>
    let forward: SIMD3<Double>
    let perspective: Bool

    init?(_ engine: Akari.RenderEngine,
          size: CGSize)
    {
      guard let camera = engine.viewportCamera,
            size.width > 1,
            size.height > 1,
            camera.view.isFinite,
            camera.projection.isFinite
      else { return nil }
      func wide(_ m: Akari.Math.Float4x4) -> Akari.Math.Double4x4
      {
        Akari.Math.Double4x4(columns: (SIMD4<Double>(m.columns.0), SIMD4<Double>(m.columns.1),
                                       SIMD4<Double>(m.columns.2), SIMD4<Double>(m.columns.3)))
      }

      view = wide(camera.view)
      projection = wide(camera.projection)
      self.size = size
      viewProjection = projection * view
      inverse = viewProjection.inverse
      let world = view.inverse
      eye = SIMD3(world.columns.3.x, world.columns.3.y, world.columns.3.z)
      forward = -Akari.Math.unit(SIMD3(world.columns.2.x, world.columns.2.y, world.columns.2.z))
      perspective = abs(projection.columns.3.w) < 1e-6
    }

    func project(_ p: SIMD3<Double>) -> CGPoint?
    {
      let c = viewProjection * SIMD4(p, 1)
      guard c.w > 1e-9 else { return nil }
      return CGPoint(x: (c.x / c.w * 0.5 + 0.5) * size.width, y: (0.5 - c.y / c.w * 0.5) * size.height)
    }

    func ray(_ point: CGPoint) -> (origin: SIMD3<Double>, direction: SIMD3<Double>)
    {
      let x = Double(point.x / size.width) * 2 - 1
      let y = 1 - Double(point.y / size.height) * 2
      func unproject(_ z: Double) -> SIMD3<Double>
      {
        let h = inverse * SIMD4(x,
                                y,
                                z,
                                1)
        return SIMD3(h.x, h.y, h.z) / h.w
      }

      let a = unproject(0.25)
      let b = unproject(0.75)
      var direction = Akari.Math.unit(b - a)
      if Akari.Math.dot(direction, forward) < 0 { direction = -direction }
      return (perspective ? eye : a - direction * 1e6, direction)
    }

    /// The world units a pixel spans at `p`.
    func pixelSize(at p: SIMD3<Double>) -> Double
    {
      let depth = perspective ? max(Akari.Math.dot(p - eye, forward), 1e-6) : 1
      return 2 * depth / (abs(projection.columns.1.y) * Double(size.height))
    }

    func facing(_ p: SIMD3<Double>,
                _ normal: SIMD3<Double>) -> Bool
    {
      Akari.Math.dot(normal, perspective ? eye - p : -forward) > 0
    }
  }
}

extension Kraken
{
  /// Draws the viewport overlays and runs the tools, modal transforms and hotkeys over the hydra viewport, by mouse or
  /// touch.
  final class LayoutView: PlatformView
  {
    enum Handle: Equatable
    {
      case move(Int)
      case plane(Int)
      case free
      case rotate(Int)
      case view
      case scale(Int)
      case uniform
    }

    struct Modal
    {
      enum Kind
      {
        case translate
        case rotate
        case scale
        case inset
        case crease
        case bevel
      }

      /// The bevel being dragged: how far the drag has gone, where shift began a fine drag, and whether it shapes the
      /// profile.
      var bevel = Kraken.Bevel.Settings()
      var reference: Float = 1
      var dragged = 1.0
      var slack = 0.0
      var fine: (raw: Double, value: Double)?
      var profiling = false

      var kind: Kind
      var axis: Int?
      var plane = false
      var local = false
      var along: SIMD3<Double>?
      var start: CGPoint
      var pivot: SIMD3<Double>
      var numeric = ""
      var originals: [String: Layout.Placement] = [:]
      var mesh: EditMesh?
      var mirroring = EditMesh.Mirroring()
      var confirmOnRelease = false
    }

    var layout: Layout

    var isPicking: @MainActor () -> Bool = { false }
    /// Whether a top bar menu, drawn over the viewport, is open and taking the clicks.
    var isMenuOpen: @MainActor () -> Bool = { false }
    var closeMenu: @MainActor () -> Void = {}
    var toggleCamera: @MainActor () -> Void = {}
    var isLookingThrough: @MainActor () -> Bool = { false }

    #if os(macOS)
      private var monitor: Any?
    #else
      /// The touch state, kept on the view so the gesture callbacks share it.
      var touch = TouchState()
    #endif
    private var timer: Timer?
    weak var metal: PlatformView?
    var mouse = CGPoint.zero
    var press: (point: CGPoint, extend: Bool)?
    /// A press on the navigation gizmo. Dragging it orbits the view, and clicking a ball snaps the view to that axis.
    var navigationDrag: (start: CGPoint, last: CGPoint, moved: Bool)?
    /// The button under the axes that is pressed, and where the pointer last was.
    var viewButtonPress: (button: ViewButton, last: CGPoint)?
    var hoveredViewButton: ViewButton?
    var box: CGRect?
    var boxArmed = false
    var orbiting = false
    var modal: Modal?
    /// Trackpad scrolling gathered toward the next bevel segment.
    var bevelScroll = 0.0
    /// Where the pointer stood when shift e started leaning the pose, kept while it leans.
    var leanFrom: CGFloat?
    var hover: Handle?
    /// The circle around the pointer while it holds a brush.
    let brushRing = Kraken.BrushRing()
    var loopCutArmed = false
    var pie: Pie?
    var loopPress: CGPoint?
    var loopOrbiting = false
    var loopCut: (edge: Edge, ring: [Edge])?
    var widgetHits: [(path: String, points: [CGPoint])] = []
    var shownStatus = ""
    var shownSerial = -1
    var statusSince = Date.distantPast
    var lightDrag: (handle: LightHandle, widget: Layout.Widget, placement: Layout.Placement, from: SIMD3<Double>)?
    var lightHover: LightHandle?
    /// A library asset or usd file being dragged over the viewport.
    var assetDrop: AssetDrop?

    // The grid overlay's axis lines in GridOverlayShader use these same three colors.
    static let red = PlatformColor(red: 1, green: 0.2, blue: 0.32, alpha: 1)
    static let green = PlatformColor(red: 0.54, green: 0.86, blue: 0, alpha: 1)
    static let blue = PlatformColor(red: 0.17, green: 0.56, blue: 1, alpha: 1)
    static let selected = PlatformColor(red: 0.95, green: 0.45, blue: 0.1, alpha: 1)
    static let activeColor = PlatformColor(red: 1, green: 0.67, blue: 0.25, alpha: 1)
    static let wire = PlatformColor(white: 0, alpha: 0.85)
    static let crease = PlatformColor(red: 0.86, green: 0.2, blue: 0.86, alpha: 1)
    static let sharpEdge = PlatformColor(red: 0, green: 0.85, blue: 0.95, alpha: 1)
    static let seam = PlatformColor(red: 0.95, green: 0.2, blue: 0.15, alpha: 1)
    static let accent = PlatformColor(red: 0.278, green: 0.447, blue: 0.702, alpha: 1)
    static let axisColors = [
      red,
      green,
      blue,
    ]

    init(layout: Layout)
    {
      self.layout = layout
      super.init(frame: .zero)

      // Bones, gizmos and lines that run past the viewport stay off the bars around it.
      clipsToBounds = true
      #if os(macOS)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
      #else
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
        isMultipleTouchEnabled = true
        installGestures()
      #endif
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder)
    {
      fatalError("init(coder:) is not supported")
    }

    #if os(macOS)
      override var isFlipped: Bool
      {
        true
      }

      override var isOpaque: Bool
      {
        false
      }

      /// Clicks go through to the viewport, and the event monitor reads them on the way.
      override func hitTest(_: NSPoint) -> NSView?
      {
        nil
      }

      override func viewDidMoveToWindow()
      {
        super.viewDidMoveToWindow()
        guard window != nil, monitor == nil else { return }
        window?.acceptsMouseMovedEvents = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: [
          .keyDown,
          .keyUp,
          .leftMouseDown,
          .leftMouseDragged,
          .leftMouseUp,
          .rightMouseDown,
          .rightMouseUp,
          .otherMouseDown,
          .otherMouseDragged,
          .otherMouseUp,
          .mouseMoved,
          .scrollWheel,
          .flagsChanged,
        ])
        { [weak self] event in
          let consumed = MainActor.assumeIsolated { self?.handle(event) ?? false }
          return consumed ? nil : event
        }

        attach()
        acceptAssetDrops()
      }

      /// Ctrl snaps a transform to whole steps while it is held.
      var snapping: Bool
      {
        NSEvent.modifierFlags.contains(.control) || layout.snaps
      }
    #else
      override func didMoveToWindow()
      {
        super.didMoveToWindow()
        if window != nil, timer == nil { attach() }
      }

      /// The snap toggle stands in for a held ctrl.
      var snapping: Bool
      {
        layout.snaps
      }
    #endif

    /// Starts following the layout once the view is on screen.
    private func attach()
    {
      layout.viewport = self
      let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true)
      { [weak self] _ in
        MainActor.assumeIsolated
        {
          self?.redrawIfChanged()
          #if os(macOS)
            if let self { Kraken.Cursors.show(self.contextCursor, over: self) }
          #endif
        }
      }

      RunLoop.main.add(timer, forMode: .common)
      self.timer = timer
    }

    #if os(macOS)
      /// The pointer shape for what the pointer would do over the viewport, or for the drag under way.
      var contextCursor: NSCursor
      {
        if let modal
        {
          switch modal.kind
          {
            case .translate: return Kraken.Cursors.move
            default: return Kraken.Cursors.edit
          }
        }

        // Dragging with the middle button orbits, pans with shift and zooms with control or command.
        if orbiting
        {
          let flags = NSEvent.modifierFlags
          if flags.contains(.shift) { return Kraken.Cursors.move }
          if flags.contains(.control) || flags.contains(.command) { return Kraken.Cursors.zoom }
          return Kraken.Cursors.orbit
        }

        if box != nil
          || boxArmed
          || loopCutArmed
        {
          return Kraken.Cursors.edit
        }
        if navigationDrag?.moved == true { return Kraken.Cursors.orbit }
        if viewButtonPress?.button == .pan { return Kraken.Cursors.move }
        if viewButtonPress?.button == .zoom { return Kraken.Cursors.zoom }
        if viewButton(at: mouse) != nil { return .arrow }
        if navigationDrag != nil || overNavigation(mouse) { return .arrow }
        if lightDrag != nil { return Kraken.Cursors.move }
        switch hover
        {
          case .move,
               .plane,
               .free: return Kraken.Cursors.move
          case .rotate,
               .view,
               .scale,
               .uniform: return .arrow
          case nil: break
        }

        let holdsBrush = layout.groom.holdsBrush
          || layout.painting.holdsBrush
          || isWeighting
        return layout.mode == .edit || holdsBrush ? Kraken.Cursors.edit : .arrow
      }
    #endif

    private var drawnState = 0
    private var madeOpaque = false

    /// The view the scene's frames are shown in.
    private weak var shownView: PlatformView?

    /// What the overlay shows, so it repaints only when that changes, and not on every frame over the viewport.
    private var shownState: Int
    {
      var h = Hasher()
      if let c = layout.engine.viewportCamera
      {
        withUnsafeBytes(of: c.view) { h.combine(bytes: $0) }
        withUnsafeBytes(of: c.projection) { h.combine(bytes: $0) }
      }

      h.combine(bounds.width)
      h.combine(bounds.height)
      h.combine(mouse.x)
      h.combine(mouse.y)
      h.combine(layout.selection)
      h.combine(layout.mode == .edit)
      h.combine(layout.tool)
      h.combine(layout.overlays)
      h.combine(layout.overlayParts)
      h.combine(layout.gizmos)
      h.combine(layout.orthographic)
      h.combine(isLookingThrough())
      h.combine(hoveredViewButton)
      h.combine(viewButtonPress?.button)
      h.combine(layout.showsEmpties)
      h.combine(layout.selectedGroups)
      h.combine(layout.playsGame)
      h.combine(layout.game.hud)
      h.combine(layout.xray)
      h.combine(layout.statusSerial)
      h.combine(layout.readout)
      h.combine(layout.cursor.x)
      h.combine(layout.cursor.y)
      h.combine(layout.cursor.z)
      h.combine(layout.widgets.count)
      for widget in layout.widgets.prefix(64)
      {
        withUnsafeBytes(of: widget.world) { h.combine(bytes: $0) }
      }
      if let mesh = layout.mesh
      {
        h.combine(mesh.points.count)
        h.combine(mesh.faces.count)
        h.combine(mesh.verts)
        h.combine(mesh.edges)
        h.combine(mesh.selectedFaces)
        h.combine(mesh.mode)
      }

      for path in layout.selection
      {
        layout.placements[path].map { withUnsafeBytes(of: $0.local) { h.combine(bytes: $0) } }
      }
      h.combine(modal != nil)
      h.combine(layout.posing.version)
      h.combine(layout.cloth.version)
      h.combine(layout.groom.version)
      h.combine(layout.posing.bone)
      h.combine(box?.width)
      h.combine(box?.height)
      h.combine(loopCutArmed)
      h.combine(loopCut?.edge)
      return h.finalize()
    }

    #if os(macOS)
      /// Tells the driver which layer its frames are shown on, once its viewport is in the window and again if that view
      /// is made anew. Previews have metal views of their own, so the view is told apart by the renderer that draws it.
      private func followDisplayLayer()
      {
        guard shownView?.window == nil, let content = window?.contentView else { return }

        let renderer = layout.viewportRenderer.renderer
        shownView = Self.find(content) { ($0 as? MTKView)?.delegate === renderer }
        layout.driver?.displayLayer = shownView?.layer as? CAMetalLayer
      }
    #endif

    private func redrawIfChanged()
    {
      #if os(macOS)
        // The viewport's metal layer starts out non-opaque, which makes the window server blend it every frame.
        if !madeOpaque, let metal = metal ?? window?.contentView.flatMap({ Self.find($0) { $0 is MTKView } })
        {
          self.metal = metal
          metal.layer?.isOpaque = true
          madeOpaque = true
        }
        followDisplayLayer()
      #endif

      let state = shownState
      let fading = Date().timeIntervalSince(statusSince) < 3.2
        || Date().timeIntervalSince(layout.readoutSince) < 3.2
      guard state != drawnState || fading else { return }
      drawnState = state
      invalidate()
    }

    func stop()
    {
      #if os(macOS)
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
      #endif
      timer?.invalidate()
      timer = nil
    }

    var camera: ViewCamera?
    {
      ViewCamera(layout.engine, size: bounds.size)
    }

    // MARK: axes

    /// The stage's own x, y and z axes, so a y up stage shows y pointing up.
    func axis(_ i: Int) -> SIMD3<Double>
    {
      switch i
      {
        case 0: SIMD3(1, 0, 0)
        case 1: SIMD3(0, 1, 0)
        default: SIMD3(0, 0, 1)
      }
    }

    func axisVector(_ modal: Modal) -> SIMD3<Double>?
    {
      if let along = modal.along { return along }
      guard let i = modal.axis else { return nil }
      let a = axis(i)
      guard modal.local else { return a }
      let world = layout.mode == .edit ? layout.meshWorld : layout.active.flatMap { layout.placements[$0]?.world }
      guard let world else { return a }
      let v = world * SIMD4(a, 0)
      let d = SIMD3(v.x, v.y, v.z)
      return Akari.Math.length(d) > 1e-12 ? Akari.Math.unit(d) : a
    }
  }
}
