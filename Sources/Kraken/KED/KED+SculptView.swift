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
import MetalKit
import SwiftCrossUI
#if os(macOS)
  import AppKit
#else
  import UIKit
#endif

extension Kraken
{
  /// The sculpt viewport's turntable camera, which turns about the world's up axis.
  struct SculptCamera: Equatable
  {
    var target = SIMD3<Float>(0, 0, 0)
    var distance: Float = 2.2
    var yaw: Float = 0.45
    var pitch: Float = 0.12
    var fov: Float = 0.6

    var offset: SIMD3<Float>
    {
      SIMD3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) * distance
    }

    var eye: SIMD3<Float>
    {
      target + offset
    }

    var forward: SIMD3<Float>
    {
      Akari.Math.unit(-offset)
    }

    var view: Akari.Math.Float4x4
    {
      let f = forward
      let s = Akari.Math.unit(Akari.Math.cross(f, SIMD3(0, 1, 0)))
      let u = Akari.Math.cross(s, f)
      let e = eye
      return Akari.Math.Float4x4(columns: (SIMD4(s.x,
                                                 u.x,
                                                 -f.x,
                                                 0), SIMD4(s.y,
                                                           u.y,
                                                           -f.y,
                                                           0), SIMD4(s.z,
                                                                     u.z,
                                                                     -f.z,
                                                                     0),
                                           SIMD4(-Akari.Math.dot(s, e),
                                                 -Akari.Math.dot(u, e),
                                                 Akari.Math.dot(f, e),
                                                 1)))
    }

    func projection(aspect: Float) -> Akari.Math.Float4x4
    {
      // Far enough away to take in the scene around the sculpt.
      let near = max(distance * 0.01, 1e-4)
      let far = distance * 2000 + 100
      let y = 1 / tan(fov * 0.5)
      let x = y / max(aspect, 1e-4)
      let z = far / (near - far)
      return Akari.Math.Float4x4(columns: (SIMD4(x,
                                                 0,
                                                 0,
                                                 0), SIMD4(0,
                                                           y,
                                                           0,
                                                           0), SIMD4(0,
                                                                     0,
                                                                     z,
                                                                     -1), SIMD4(0,
                                                                                0,
                                                                                z * near,
                                                                                0)))
    }

    /// The world size of a screen point one unit in front of the eye.
    func pixelScale(height: Float) -> Float
    {
      2 * tan(fov * 0.5) / max(height, 1)
    }

    func ray(_ point: CGPoint,
             in size: CGSize) -> (origin: SIMD3<Float>, direction: SIMD3<Float>)
    {
      let aspect = Float(size.width / max(size.height, 1))
      let inverse = (projection(aspect: aspect) * view).inverse
      let x = Float(point.x / max(size.width, 1)) * 2 - 1
      let y = 1 - Float(point.y / max(size.height, 1)) * 2
      let near = inverse * SIMD4(x,
                                 y,
                                 0,
                                 1)
      let far = inverse * SIMD4(x,
                                y,
                                1,
                                1)
      let a = SIMD3(near.x, near.y, near.z) / near.w
      let b = SIMD3(far.x, far.y, far.z) / far.w
      return (eye, Akari.Math.unit(b - a))
    }

    mutating func orbit(dx: Float,
                        dy: Float)
    {
      yaw -= dx * 0.008
      pitch = min(max(pitch + dy * 0.008, -1.55), 1.55)
    }

    mutating func pan(dx: Float,
                      dy: Float,
                      height: Float)
    {
      let scale = pixelScale(height: height) * distance
      let s = Akari.Math.unit(Akari.Math.cross(forward, SIMD3(0, 1, 0)))
      let u = Akari.Math.cross(s, forward)
      target += (-s * dx + u * dy) * scale
    }

    mutating func zoom(_ factor: Float)
    {
      distance = min(max(distance * factor, 0.05), 200)
    }

    /// Stands where a scene camera does and looks the same way, orbiting at the depth of `subject`.
    mutating func stand(where camera: Akari.Math.Float4x4,
                        near subject: SIMD4<Float>)
    {
      let eye = SIMD3(camera.columns.3.x, camera.columns.3.y, camera.columns.3.z)
      let back = Akari.Math.unit(SIMD3(camera.columns.2.x, camera.columns.2.y, camera.columns.2.z))
      let depth = Akari.Math.dot(eye - SIMD3(subject.x, subject.y, subject.z), back)

      pitch = asin(min(max(back.y, -1), 1))
      yaw = atan2(back.x, back.z)
      distance = max(depth, 0.1)
      target = eye - back * distance
    }

    /// Fits a box in view.
    mutating func frame(_ lo: SIMD3<Float>,
                        _ hi: SIMD3<Float>)
    {
      target = (lo + hi) * 0.5
      distance = max(Akari.Math.length(hi - lo) * 0.5 / tan(fov * 0.5) * 1.1, 0.1)
    }
  }

  /// The sculpt viewport, a metal view that draws the sculpt and turns pointer input into strokes and camera moves.
  final class SculptView: MTKView, MTKViewDelegate
  {
    var sculpt: Sculpt
    var camera = SculptCamera()
    {
      didSet { sculpt.viewCamera = camera }
    }

    /// Where a point of the scene shows, from the view's top left, or nil when it is behind the camera.
    func project(_ point: SIMD3<Double>) -> CGPoint?
    {
      project(point, in: sculpt.upright)
    }

    /// Where a point of the space that `frame` turns into the view's shows.
    private func project(_ point: SIMD3<Double>,
                         in frame: Akari.Math.Float4x4) -> CGPoint?
    {
      guard window != nil, bounds.height > 0 else { return nil }

      let aspect = Float(bounds.width / bounds.height)
      let clip = camera.projection(aspect: aspect) * camera.view * frame * SIMD4(SIMD3<Float>(point), 1)
      guard clip.w > 0 else { return nil }

      return CGPoint(x: Double(clip.x / clip.w + 1) / 2 * bounds.width,
                     y: Double(1 - clip.y / clip.w) / 2 * bounds.height)
    }

    private var renderer: SculptRenderer?
    private var drawn = 0
    private var navigating: Navigation?
    private var last = CGPoint.zero
    private var hasCursor = false
    /// The corners of the box being dragged, and whether it clears instead of masking.
    private var marquee: (from: CGPoint, to: CGPoint, inverts: Bool)?
    private let marqueeLine = CAShapeLayer()
    private let ring = BrushRing()
    private var framed = 0
    /// The other mesh the button went down on, and where.
    private var pressed: (path: String, point: CGPoint)?

    enum Navigation
    {
      case orbit
      case pan
      case zoom
    }

    init(sculpt: Sculpt)
    {
      self.sculpt = sculpt
      let device = MTLCreateSystemDefaultDevice()
      super.init(frame: .zero, device: device)
      colorPixelFormat = .bgra8Unorm
      framebufferOnly = true
      preferredFramesPerSecond = 120
      delegate = self
      if let device { renderer = SculptRenderer(device: device, pixelFormat: colorPixelFormat) }
      if renderer == nil { sculpt.status = "Couldn't start the sculpt renderer" }

      #if os(macOS)
        layer?.isOpaque = true
      #else
        isMultipleTouchEnabled = true
        #if os(iOS)
          addInteraction(pencilInteraction)
        #endif
        addGestureRecognizer(UIHoverGestureRecognizer(target: self, action: #selector(hovered(_:))))
      #endif

      if let kept = sculpt.viewCamera { camera = kept }
      else if let box = worldBounds { camera.frame(box.lo, box.hi) }
      framed = sculpt.frameRequest
      sculpt.viewport = self
    }

    @available(*, unavailable)
    required init(coder _: NSCoder)
    {
      fatalError("init(coder:) is not supported")
    }

    // MARK: drawing

    /// Whether the gpu is still on the last frame, so a new one would be skipped.
    var isBusy: Bool
    {
      renderer?.isBusy ?? false
    }

    func mtkView(_: MTKView,
                 drawableSizeWillChange _: CGSize) {}

    func draw(in _: MTKView)
    {
      // The tab moved on while this view stayed in place, so the scene's viewport takes over again.
      guard sculpt.layout?.tab == .sculpting
      else
      {
        if scene?.isPaused == true { pauseScene(false) }
        return
      }

      if scene == nil || scene?.isPaused == false { pauseScene(true) }
      sculpt.step()
      guard let renderer else { return }

      // A requested view wins over framing everything, in whatever order the two arrive.
      if var requested = sculpt.requestedCamera
      {
        // Widens the view until a pixel covers as much as it did in the taller layout viewport, comparing heights in
        // points.
        if let height = sculpt.requestedHeight, height > 1, bounds.height > 1
        {
          let seen = height / Self.pixelScale(of: scene)
          requested.fov = 2 * atan(tan(requested.fov * 0.5) * Float(bounds.height) / seen)
        }

        camera = requested
        sculpt.requestedCamera = nil
        sculpt.requestedHeight = nil
        framed = sculpt.frameRequest
      }
      else if framed != sculpt.frameRequest
      {
        framed = sculpt.frameRequest
        frameAll()
      }

      let size = drawableSize
      let scale = Float(size.height / max(bounds.height, 1))
      var u = renderer.uniforms(sculpt,
                                camera: camera,
                                width: Int(size.width),
                                height: Int(size.height),
                                scale: scale)

      showRing()

      var h = Hasher()
      h.combine(sculpt.revision)
      h.combine(sculpt.pencilRevision)
      h.combine(sculpt.sceneRevision)
      withUnsafeBytes(of: &u) { h.combine(bytes: $0) }
      let state = h.finalize()

      // A frame still on the gpu is left to finish instead of being waited on, so the window keeps taking clicks.
      guard state != drawn
        || sculpt.isStroking,
        !renderer.isBusy,
        let drawable = currentDrawable else { return }
      let repaint = state != drawn
      drawn = state
      renderer.draw(sculpt,
                    camera: camera,
                    drawable: drawable,
                    scale: scale,
                    repaint: repaint)
    }

    /// The scene's viewport under this one, paused while sculpting so the gpu belongs entirely to the sculpt.
    private weak var scene: MTKView?

    /// The number of pixels per point in a view's drawable, read from the view itself since each view picks its own.
    private static func pixelScale(of view: MTKView?) -> Float
    {
      guard let view, view.bounds.height > 1, view.drawableSize.height > 1
      else
      {
        #if os(macOS)
          return Float(view?.window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 1)
        #elseif os(visionOS)
          return Float((view?.traitCollection ?? .current).displayScale)
        #else
          return Float(view?.window?.screen.scale ?? UIScreen.main.scale)
        #endif
      }

      return Float(view.drawableSize.height / view.bounds.height)
    }

    /// Lets the scene's viewport draw again, for leaving the sculpting tab.
    func resumeScene()
    {
      pauseScene(false)
    }

    private func pauseScene(_ paused: Bool)
    {
      if paused, scene == nil, let root = window.flatMap({ Self.root(of: $0) })
      {
        scene = Self.find(root) { $0 is MTKView && !($0 is SculptView) } as? MTKView
      }

      scene?.isPaused = paused
    }

    private static func find(_ view: PlatformView,
                             _ match: (PlatformView) -> Bool) -> PlatformView?
    {
      if match(view) { return view }
      for child in view.subviews
      {
        if let found = find(child, match) { return found }
      }

      return nil
    }

    #if os(macOS)
      private static func root(of window: NSWindow) -> NSView?
      {
        window.contentView
      }
    #else
      private static func root(of window: UIWindow) -> UIView?
      {
        window
      }
    #endif

    func dismantle()
    {
      pauseScene(false)
      isPaused = true
      sculpt.viewport = nil
    }

    /// The sculpt's bounds where it sits in the scene.
    private var worldBounds: (lo: SIMD3<Float>, hi: SIMD3<Float>)?
    {
      guard let box = sculpt.volume.bounds else { return nil }

      var lo = SIMD3<Float>(repeating: .infinity)
      var hi = SIMD3<Float>(repeating: -.infinity)
      for corner in 0 ..< 8
      {
        let p = SIMD3(corner & 1 == 0 ? box.lo.x : box.hi.x, corner & 2 == 0 ? box.lo.y : box.hi.y, corner & 4 == 0 ? box.lo.z : box.hi.z)
        let placed = sculpt.frame * SIMD4(p, 1)
        lo = Akari.Math.min(lo, SIMD3(placed.x, placed.y, placed.z))
        hi = Akari.Math.max(hi, SIMD3(placed.x, placed.y, placed.z))
      }

      return (lo, hi)
    }

    /// Frames the whole sculpt.
    func frameAll()
    {
      sculpt.settle()
      guard let box = worldBounds else { return }
      camera.frame(box.lo, box.hi)
    }

    /// A pointer position in the sculpt's own space. The camera looks at the scene, and the brushes work on the sculpt.
    private func pointer(_ point: CGPoint,
                         pressure: Float = 1,
                         invert: Bool = false,
                         smooth: Bool = false) -> SculptPointer
    {
      let ray = camera.ray(point, in: bounds.size)
      let back = sculpt.frame.inverse
      func place(_ p: SIMD3<Float>) -> SIMD3<Float>
      {
        let q = back * SIMD4(p, 1)
        return SIMD3(q.x, q.y, q.z)
      }

      func turn(_ d: SIMD3<Float>) -> SIMD3<Float>
      {
        let q = back * SIMD4(d, 0)
        return Akari.Math.unit(SIMD3(q.x, q.y, q.z))
      }

      return SculptPointer(origin: place(ray.origin),
                           direction: turn(ray.direction),
                           eye: place(camera.eye),
                           forward: turn(camera.forward),
                           pixelScale: camera.pixelScale(height: Float(bounds.height)),
                           perspective: true,
                           pressure: max(pressure, 0.05),
                           invert: invert,
                           smooth: smooth)
    }

    /// The mesh around the sculpt under a point, or nil when the sculpt itself is in front there.
    private func piece(at point: CGPoint) -> String?
    {
      let ray = camera.ray(point, in: bounds.size)
      let own = pointer(point)
      var reach = Float.infinity
      if let hit = sculpt.volume.raycast(origin: own.origin, direction: own.direction)
      {
        let placed = sculpt.frame * SIMD4(hit, 1)
        reach = Akari.Math.distance(SIMD3(placed.x, placed.y, placed.z), ray.origin)
      }
      return sculpt.piece(from: ray.origin,
                          along: ray.direction,
                          sculptAt: reach)
    }

    /// Whether the brush circle shows, which the tools that don't brush leave out.
    private var showsRing: Bool
    {
      hasCursor
        && sculpt.showsRing
        && (sculpt.tool == .brush || sculpt.tool == .shape)
    }

    private func showRing()
    {
      let spot = showsRing ? sculpt.cursor.map
      {
        BrushRing.Spot(center: SIMD3<Double>($0.center),
                       normal: SIMD3<Double>($0.normal),
                       radius: Double($0.radius))
      } : nil
      ring.show(spot, over: self) { project($0, in: sculpt.frame) }
    }

    // MARK: tools

    /// Starts what the tool in hand does. Returns false when the press missed, and the view turns instead.
    private func press(_ p: CGPoint,
                       pressure: Float = 1,
                       invert: Bool = false,
                       smooth: Bool = false) -> Bool
    {
      let at = pointer(p,
                       pressure: pressure,
                       invert: invert,
                       smooth: smooth)
      switch sculpt.tool
      {
        case .brush:
          return sculpt.begin(at)
        case .shape:
          sculpt.hover(at)
          guard sculpt.cursor != nil else { return false }

          sculpt.insertShape()
          return true
        case .boxMask,
             .boxTrim:
          guard sculpt.primPath != nil else { return false }

          marquee = (p, p, invert)
          return true
        case .move,
             .rotate,
             .scale:
          return sculpt.beginDrag(at)
      }
    }

    private func drag(_ p: CGPoint,
                      pressure: Float = 1,
                      invert: Bool = false,
                      smooth: Bool = false)
    {
      if marquee != nil
      {
        marquee?.to = p
        showMarquee()
        return
      }

      let at = pointer(p,
                       pressure: pressure,
                       invert: invert,
                       smooth: smooth)
      if sculpt.drag != nil { sculpt.drag(to: at) }
      else if sculpt.tool == .brush { sculpt.move(at) }
    }

    private func release()
    {
      if let box = marquee
      {
        marquee = nil
        showMarquee()
        guard abs(box.to.x - box.from.x) > 2, abs(box.to.y - box.from.y) > 2 else { return }

        use(sculpt.tool,
            from: box.from,
            to: box.to,
            inverts: box.inverts)
      }
      else if sculpt.drag != nil { sculpt.endDrag() }
      else { sculpt.end() }
    }

    /// Drops what the press started, as if it never happened.
    private func drop()
    {
      if marquee != nil
      {
        marquee = nil
        showMarquee()
      }
      else if sculpt.drag != nil { sculpt.cancelDrag() }
      else { sculpt.cancel() }
    }

    /// Masks or trims the box between two points of the view.
    func use(_ tool: SculptTool,
             from: CGPoint,
             to: CGPoint,
             inverts: Bool = false)
    {
      let corners = [
        from,
        CGPoint(x: to.x, y: from.y),
        to,
        CGPoint(x: from.x, y: to.y),
      ]
      guard let box = SculptBox(corners: corners.map { pointer($0) }) else { return }

      if tool == .boxTrim { sculpt.trim(box) } else { sculpt.mask(in: box, clears: inverts) }
    }

    private func showMarquee()
    {
      guard let box = marquee
      else
      {
        marqueeLine.removeFromSuperlayer()
        return
      }

      let y = { [height = bounds.height] (y: CGFloat) in Self.isFlippedLayer ? y : height - y }
      let path = CGMutablePath()
      path.addRect(CGRect(x: min(box.from.x, box.to.x),
                          y: min(y(box.from.y), y(box.to.y)),
                          width: abs(box.to.x - box.from.x),
                          height: abs(box.to.y - box.from.y)))
      marqueeLine.path = path
      marqueeLine.fillColor = CGColor(gray: 1, alpha: 0.06)
      marqueeLine.strokeColor = CGColor(gray: 1, alpha: 0.9)
      marqueeLine.lineDashPattern = [4, 4]
      #if os(macOS)
        if marqueeLine.superlayer == nil { layer?.addSublayer(marqueeLine) }
      #else
        if marqueeLine.superlayer == nil { layer.addSublayer(marqueeLine) }
      #endif
    }

    /// Whether the view's layer counts down from its top, like its points do.
    private static var isFlippedLayer: Bool
    {
      #if os(macOS)
        false
      #else
        true
      #endif
    }

    private func navigate(_ mode: Navigation,
                          by delta: CGPoint)
    {
      switch mode
      {
        case .orbit: camera.orbit(dx: Float(delta.x), dy: Float(delta.y))
        case .pan: camera.pan(dx: Float(delta.x),
                              dy: Float(delta.y),
                              height: Float(bounds.height))
        case .zoom: camera.zoom(exp(Float(delta.y) * 0.01))
      }
    }

    /// The brushes, shapes and views as a menu at a point, which is what a right click or a long press opens.
    private var brushEntries: [MenuEntry]
    {
      let sculpt = sculpt
      var entries = SculptBrush.groups.flatMap
      { group in
        group.map { brush in MenuEntry(title: brush.rawValue,
                                       checked: sculpt.brush == brush) { sculpt.brush = brush } }
          + [MenuEntry.separator]
      }

      entries.append(MenuEntry.submenu("Add Shape", SculptShape.allCases.map
        { shape in
          MenuEntry(title: shape.rawValue)
          {
            sculpt.shape = shape
            sculpt.insertShape()
          }
        }))
      entries.append(MenuEntry(title: "Frame All") { [weak self] in self?.frameAll() })
      return entries
    }

    #if os(macOS)

      // MARK: mouse and trackpad

      override var acceptsFirstResponder: Bool
      {
        true
      }

      override func viewDidMoveToWindow()
      {
        super.viewDidMoveToWindow()
        window?.acceptsMouseMovedEvents = true
        window?.makeFirstResponder(self)
        if window != nil { DispatchQueue.main.async { [weak self] in self?.pauseScene(true) } } else { pauseScene(false) }
      }

      override func updateTrackingAreas()
      {
        super.updateTrackingAreas()
        for area in trackingAreas
        {
          removeTrackingArea(area)
        }
        addTrackingArea(NSTrackingArea(rect: bounds,
                                       options: [
                                         .mouseMoved,
                                         .mouseEnteredAndExited,
                                         .activeInKeyWindow,
                                         .inVisibleRect,
                                       ],
                                       owner: self))
      }

      private func location(_ event: NSEvent) -> CGPoint
      {
        let p = convert(event.locationInWindow, from: nil)
        return CGPoint(x: p.x, y: bounds.height - p.y)
      }

      /// A tablet pen's pressure. A mouse or trackpad always presses fully.
      private func pressure(_ event: NSEvent) -> Float
      {
        event.subtype == .tabletPoint ? Float(event.pressure) : 1
      }

      override func mouseDown(with event: NSEvent)
      {
        window?.makeFirstResponder(self)
        let p = location(event)
        last = p
        let flags = event.modifierFlags
        let invert = flags.contains(.option) || flags.contains(.control)

        // A click on another mesh opens that one to sculpt, and a drag from it turns the view.
        pressed = nil
        if flags.isDisjoint(with: [.command, .shift, .option, .control]),
           !sculpt.isStroking,
           !sculpt.tool.dragsBox,
           !sculpt.tool.transforms,
           let piece = piece(at: p)
        {
          pressed = (piece, p)
          navigating = .orbit
          return
        }

        if !flags.contains(.command),
           press(p,
                 pressure: pressure(event),
                 invert: invert,
                 smooth: flags.contains(.shift))
        {
          hasCursor = true
          return
        }

        navigating = flags.contains(.shift)
          || flags.contains(.option) ? .pan : flags.contains(.command) ? .zoom : .orbit
      }

      override func mouseDragged(with event: NSEvent)
      {
        let p = location(event)
        defer { last = p }

        if let navigating
        {
          navigate(navigating, by: CGPoint(x: p.x - last.x, y: p.y - last.y))
          return
        }

        let flags = event.modifierFlags
        drag(p,
             pressure: pressure(event),
             invert: flags.contains(.option) || flags.contains(.control),
             smooth: flags.contains(.shift))
      }

      override func mouseUp(with event: NSEvent)
      {
        if navigating == nil { release() }
        navigating = nil

        let p = location(event)
        if let pressed, hypot(p.x - pressed.point.x, p.y - pressed.point.y) < 4 { sculpt.layout?.select([pressed.path]) }
        pressed = nil
      }

      override func mouseMoved(with event: NSEvent)
      {
        hasCursor = true
        sculpt.hover(pointer(location(event)))
        // Sculpting shows a fine cross at the brush's center inside the brush circle.
        Cursors.show(Cursors.edit, over: self)
      }

      override func mouseExited(with _: NSEvent)
      {
        hasCursor = false
      }

      override func otherMouseDown(with event: NSEvent)
      {
        last = location(event)
        let flags = event.modifierFlags
        navigating = flags.contains(.shift) ? .pan : flags.contains(.control) ? .zoom : .orbit
      }

      override func otherMouseDragged(with event: NSEvent)
      {
        mouseDragged(with: event)
      }

      override func otherMouseUp(with _: NSEvent)
      {
        navigating = nil
      }

      override func rightMouseDown(with event: NSEvent)
      {
        Kraken.MenuPanel.show(Kraken.MenuEntry.menu(brushEntries),
                              at: convert(event.locationInWindow, from: nil),
                              in: self)
      }

      override func scrollWheel(with event: NSEvent)
      {
        let flags = event.modifierFlags
        if event.hasPreciseScrollingDeltas
        {
          // Two fingers on a trackpad turn the view. With shift they slide it, and with command they zoom.
          let delta = CGPoint(x: -event.scrollingDeltaX, y: -event.scrollingDeltaY)
          if flags.contains(.command) || flags.contains(.control) { camera.zoom(exp(Float(delta.y) * 0.01)) }
          else { navigate(flags.contains(.shift) ? .pan : .orbit, by: CGPoint(x: -delta.x, y: -delta.y)) }
        }
        else
        {
          camera.zoom(exp(Float(-event.scrollingDeltaY) * 0.08))
        }
      }

      override func magnify(with event: NSEvent)
      {
        camera.zoom(exp(Float(-event.magnification)))
      }

      override func smartMagnify(with _: NSEvent)
      {
        frameAll()
      }

      override func keyDown(with event: NSEvent)
      {
        guard let characters = event.charactersIgnoringModifiers?.lowercased(), let key = characters.first
        else
        {
          super.keyDown(with: event)
          return
        }

        let flags = event.modifierFlags
        if flags.contains(.command)
        {
          switch key
          {
            case "z": flags.contains(.shift) ? sculpt.redo() : sculpt.undo()
            default: super.keyDown(with: event)
          }

          return
        }

        // More or less surface, the remesh shortcut that sculptors reach for.
        if flags.contains(.control), key == "r"
        {
          flags.contains(.shift) ? sculpt.reduceDetail() : sculpt.addDetail()
          return
        }

        if handleKey(key, shift: flags.contains(.shift)) { return }
        super.keyDown(with: event)
      }
    #else

      // MARK: touch and pencil

      private var touches: [UITouch] = []
      private var strokeTouch: UITouch?
      private var strokeBegan = Date.distantPast
      private var tapStarted: (count: Int, time: Date, moved: Bool)?
      private var pinch: (center: CGPoint, distance: CGFloat)?
      #if os(iOS)
        private let pencilInteraction = UIPencilInteraction()
      #endif

      override func didMoveToWindow()
      {
        super.didMoveToWindow()
        #if os(iOS)
          pencilInteraction.delegate = self
        #endif
        if window != nil { DispatchQueue.main.async { [weak self] in self?.pauseScene(true) } } else { pauseScene(false) }
      }

      private func pressure(_ touch: UITouch) -> Float
      {
        guard touch.type == .pencil, touch.maximumPossibleForce > 0 else { return 1 }
        return Float(touch.force / touch.maximumPossibleForce)
      }

      private func twoFingers() -> (center: CGPoint, distance: CGFloat)?
      {
        guard touches.count >= 2 else { return nil }
        let a = touches[0].location(in: self)
        let b = touches[1].location(in: self)
        return (CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2), hypot(a.x - b.x, a.y - b.y))
      }

      override func touchesBegan(_ began: Set<UITouch>,
                                 with _: UIEvent?)
      {
        for touch in began
        {
          touches.append(touch)

          // A pencil always sculpts, and once a pencil shows up, fingers only steer.
          if touch.type == .pencil
          {
            sculpt.fingersSculpt = false
            guard strokeTouch == nil else { continue }
            let p = touch.location(in: self)
            last = p
            if press(p, pressure: pressure(touch))
            {
              strokeTouch = touch
              strokeBegan = Date()
              hasCursor = true
            }
            else
            {
              navigating = .orbit
            }

            continue
          }
        }

        let fingers = touches.filter { $0.type != .pencil }
        if tapStarted == nil
          || fingers.count > tapStarted!.count
        {
          tapStarted = (fingers.count, tapStarted?.time ?? Date(), false)
        }

        if fingers.count >= 2
        {
          // A second finger landing just after the first turns the first finger's stroke into a pinch.
          if let stroke = strokeTouch, stroke.type != .pencil
          {
            if Date().timeIntervalSince(strokeBegan) < 0.3 { drop() } else { release() }
            strokeTouch = nil
          }

          navigating = nil
          pinch = twoFingers()
          return
        }

        guard fingers.count == 1, strokeTouch == nil, let finger = fingers.first, began.contains(finger) else { return }
        let p = finger.location(in: self)
        last = p
        if sculpt.fingersSculpt, press(p)
        {
          strokeTouch = finger
          strokeBegan = Date()
          hasCursor = true
        }
        else
        {
          navigating = .orbit
        }
      }

      override func touchesMoved(_ moved: Set<UITouch>,
                                 with event: UIEvent?)
      {
        if let stroke = strokeTouch, moved.contains(stroke)
        {
          for touch in event?.coalescedTouches(for: stroke) ?? [stroke]
          {
            drag(touch.location(in: self), pressure: pressure(touch))
          }
        }

        if var started = tapStarted, !started.moved
        {
          started.moved = moved.contains
          {
            hypot($0.location(in: self).x - $0.previousLocation(in: self).x,
                  $0.location(in: self).y - $0.previousLocation(in: self).y) > 6
          }
          tapStarted = started
        }

        if let before = pinch, let now = twoFingers()
        {
          camera.pan(dx: Float(now.center.x - before.center.x),
                     dy: Float(now.center.y - before.center.y),
                     height: Float(bounds.height))
          if now.distance > 1, before.distance > 1 { camera.zoom(Float(before.distance / now.distance)) }
          pinch = now
          return
        }

        if let navigating, let touch = moved.first(where: { $0 !== strokeTouch })
        {
          let p = touch.location(in: self)
          navigate(navigating, by: CGPoint(x: p.x - last.x, y: p.y - last.y))
          last = p
        }
      }

      override func touchesEnded(_ ended: Set<UITouch>,
                                 with _: UIEvent?)
      {
        finish(ended, cancelled: false)
      }

      override func touchesCancelled(_ cancelled: Set<UITouch>,
                                     with _: UIEvent?)
      {
        finish(cancelled, cancelled: true)
      }

      private func finish(_ lifted: Set<UITouch>,
                          cancelled: Bool)
      {
        if let stroke = strokeTouch, lifted.contains(stroke)
        {
          cancelled ? drop() : release()
          strokeTouch = nil
          hasCursor = false
        }

        touches.removeAll { lifted.contains($0) }
        if touches.count < 2 { pinch = nil }

        // A two finger tap undoes and a three finger tap redoes.
        if touches.isEmpty
        {
          if let tap = tapStarted, !tap.moved, Date().timeIntervalSince(tap.time) < 0.3
          {
            if tap.count == 2 { sculpt.undo() }
            if tap.count == 3 { sculpt.redo() }
          }

          tapStarted = nil
          navigating = nil
        }
        else if let finger = touches.first
        {
          last = finger.location(in: self)
          if strokeTouch == nil, pinch == nil { navigating = .orbit }
        }
      }

      @objc private func hovered(_ recognizer: UIHoverGestureRecognizer)
      {
        switch recognizer.state
        {
          case .began,
               .changed:
            hasCursor = true
            sculpt.hover(pointer(recognizer.location(in: self)))
          default:
            hasCursor = false
        }
      }
    #endif

    /// The meshes that can be added to sculpt, placed under the pointer. The new mesh is selected, so it is sculpted
    /// next.
    func showAdd()
    {
      guard let entries = sculpt.layout?.viewport?.entries(.sculptAdd), !entries.isEmpty else { return }

      #if os(macOS)
        let p = window.map
        {
          convert($0.mouseLocationOutsideOfEventStream,
                  from: nil)
        } ?? CGPoint(x: bounds.midX,
                     y: bounds.midY)
        MenuPanel.show(MenuEntry.menu(entries),
                       at: p,
                       in: self)
      #else
        MenuEntry.present(entries,
                          from: self,
                          at: CGPoint(x: bounds.midX, y: bounds.midY))
      #endif
    }

    /// The keys sculpting answers to. Returns true when one was used.
    func handleKey(_ key: Character,
                   shift: Bool) -> Bool
    {
      if let brush = SculptBrush.allCases.first(where: { $0.key == key }), !shift
      {
        sculpt.brush = brush
        return true
      }

      if sculpt.brushKey(String(key), shift: shift) { return true }

      if key == "\u{1b}", marquee != nil || sculpt.drag != nil
      {
        drop()
        return true
      }

      switch key
      {
        case "x": sculpt.mirror[.x].toggle()
        case "y": sculpt.mirror[.y].toggle()
        case "z": sculpt.mirror[.z].toggle()
        case "1": sculpt.shading = .clay
        case "2": sculpt.shading = .studio
        case "3": sculpt.shading = .painterly
        case "f",
             ".": frameAll()
        case "=",
             "+": camera.zoom(0.85)
        case "-",
             "_": camera.zoom(1 / 0.85)
        case "a": shift ? showAdd() : sculpt.insertShape()
        case "l": sculpt.lazy = sculpt.lazy > 0 ? 0 : 0.5
        default: return false
      }

      return true
    }
  }

  /// Hosts the sculpt viewport in the workspace.
  struct SculptCanvas: View
  {
    let sculpt: Sculpt

    var body: some View
    {
      NativeView(make: { [sculpt] in SculptView(sculpt: sculpt) },
                 update: { [sculpt] view in view.sculpt = sculpt },
                 size: { ViewSize($0.width ?? 800, $0.height ?? 600) })
    }
  }
}

extension Kraken.SculptView: Kraken.Dismantling {}

#if os(iOS)
  extension Kraken.SculptView: UIPencilInteractionDelegate
  {
    /// A double tap on the pencil flips the brush between adding and taking away.
    func pencilInteractionDidTap(_: UIPencilInteraction)
    {
      sculpt.invert.toggle()
    }
  }
#endif
