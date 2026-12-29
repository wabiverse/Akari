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
import Foundation
import HydraKit
import SwiftCrossUI
#if os(macOS)
  import AppKit
  import AppKitBackend
  import MetalKit
#endif

extension Kraken
{
  /// An area that is laid out from the sizes its edges drag. It watches the sizes itself, so a drag rebuilds only this
  /// area and leaves the views around it as they are.
  struct AreaSized<Content: View>: View
  {
    let sizes: AreaSizes
    /// The counter of the area this view holds. Only a change to this area's sizes rebuilds it.
    @State private var watch: AreaWatch
    let content: (AreaSizes) -> Content

    init(_ sizes: AreaSizes,
         watching watch: AreaWatch,
         @ViewBuilder content: @escaping (AreaSizes) -> Content)
    {
      self.sizes = sizes
      _watch = State(wrappedValue: watch)
      self.content = content
    }

    var body: some View
    {
      content(sizes)
    }
  }

  /// The edge between two areas. Drag it to resize, or double click it to reset.
  struct AreaEdge: View
  {
    enum Axis
    {
      /// Between side by side areas, dragged left and right.
      case vertical
      /// Between stacked areas, dragged up and down.
      case horizontal
    }

    let axis: Axis
    /// Called with the distance moved in points.
    let drag: (Double) -> Void
    let reset: () -> Void
    /// The sizes it drags, the size its area shows, and whether that area comes after the edge.
    /// With these the drag moves the areas directly, and each area lays out its contents in its new room.
    var sizes: AreaSizes?
    var shown: (() -> Double)?
    var shownBelow = false
    /// ends a drag that has no sizes of its own, and is told whether the drag was cancelled
    var ended: ((Bool) -> Void)?

    init(axis: Axis,
         sizes: AreaSizes? = nil,
         shown: (() -> Double)? = nil,
         shownBelow: Bool = false,
         drag: @escaping (Double) -> Void,
         reset: @escaping () -> Void,
         ended: ((Bool) -> Void)? = nil)
    {
      self.axis = axis
      self.sizes = sizes
      self.shown = shown
      self.shownBelow = shownBelow
      self.drag = drag
      self.reset = reset
      self.ended = ended
    }

    static let thickness = 4.0

    var body: some View
    {
      #if os(macOS)
        NativeView(make: { AreaEdgeView() },
                   update: { view in
                     view.vertical = axis == .vertical
                     view.sizes = sizes
                     view.shown = shown
                     view.shownBelow = shownBelow
                     view.onDrag = drag
                     view.onReset = reset
                     view.onEnd = ended
                     view.needsDisplay = true
                   },
                   size: { room in
                     axis == .vertical
                       ? ViewSize(Self.thickness, room.height ?? 10)
                       : ViewSize(room.width ?? 10, Self.thickness)
                   })
      #else
        Rectangle()
          .fill(Color(srgbWhite: 0.094))
          .frame(width: axis == .vertical ? 1 : nil, height: axis == .horizontal ? 1 : nil)
      #endif
    }
  }

  #if os(macOS)
    final class AreaEdgeView: NSView
    {
      var vertical = true
      var onDrag: (Double) -> Void = { _ in }
      var onReset: () -> Void = {}
      var onEnd: ((Bool) -> Void)?
      var sizes: AreaSizes?
      var shown: (() -> Double)?
      var shownBelow = false
      /// Set while any edge is dragged, so the status bar shows the drag's keys.
      static var dragging = false
      /// Whether this drag moves views directly.
      private var native = false
      /// The area size when the drag started.
      private var shownAtStart: Double?
      /// The sizes when the drag started, put back when it is cancelled.
      private var sizesAtStart: [Double] = []
      /// Where the pointer went down, and where it is now.
      private var grab: NSPoint?
      private var last: NSPoint?
      /// Where the edge was when the drag started, from the top or left of the window.
      private var edgeAtStart = 0.0
      /// How far the edge has moved, which stays behind the pointer while an area is at its smallest or largest.
      private var moved = 0.0
      private var escape: Any?
      /// Applies the drag once per display frame, in step with the screen's refresh rate.
      private var frameLink: CADisplayLink?

      override var isFlipped: Bool
      {
        true
      }

      override func acceptsFirstMouse(for _: NSEvent?) -> Bool
      {
        true
      }

      override func resetCursorRects()
      {
        addCursorRect(bounds, cursor: vertical ? Cursors.columns : Cursors.rows)
      }

      override func mouseDown(with event: NSEvent)
      {
        if event.clickCount == 2
        {
          onReset()
          return
        }

        grab = event.locationInWindow
        last = event.locationInWindow
        moved = 0
        edgeAtStart = edgePosition()
        sizesAtStart = sizes?.snapshot() ?? []
        Self.dragging = true
        Akari.LabFXEngine.resizingArea = true
        HeldDrawables.hold(in: window)
        needsDisplay = true

        native = sizes != nil && shown != nil
        if native
        {
          sizes?.holding = true
          shownAtStart = shown?()
          NativeAreas.begin()
        }

        // Escape puts the areas back the way they were.
        escape = NSEvent.addLocalMonitorForEvents(matching: .keyDown)
        { [weak self] event in
          guard event.keyCode == 53 else { return event }

          MainActor.assumeIsolated { self?.endDrag(cancelled: true) }
          return nil
        }

        // The mouse moves at its own rate, which beats against the screen's. The drag is gathered between frames and
        // applied once per frame by the display link, so each frame moves the edge exactly once, at 120 Hz on a
        // ProMotion display.
        let link = displayLink(target: self, selector: #selector(frameArrived(_:)))
        link.add(to: .main, forMode: .common)
        frameLink = link
      }

      /// set while a script holds the button through posted events, which the hardware button state never sees
      static var scriptHoldsButton = false

      /// when each move of a scripted drag happened and how long it held the main thread, so a script can tell how
      /// smoothly the edge followed the pointer
      static var scriptMoves: [(at: CFTimeInterval, took: CFTimeInterval)] = []

      @objc private func frameArrived(_: CADisplayLink)
      {
        let held = Self.scriptHoldsButton || NSEvent.pressedMouseButtons & 1 != 0
        guard held
        else
        {
          endDrag(cancelled: false)
          return
        }

        let start = CACurrentMediaTime()
        let before = moved
        applyDrag()

        // every area the edge touches lays out in the same frame, so nothing in them trails behind the edge
        AreaLayouts.layOutWaiting()
        if moved != before { window?.layoutIfNeeded() }
        HeldDrawables.follow()

        if Self.scriptHoldsButton, moved != before
        {
          Self.scriptMoves.append((start, CACurrentMediaTime() - start))
        }
      }

      override func mouseDragged(with event: NSEvent)
      {
        guard grab != nil else { return }

        // The pointer can run ahead of the edge while it drags, so the edge's cursor stays with it.
        (vertical ? Cursors.columns : Cursors.rows).set()
        last = event.locationInWindow
      }

      override func mouseUp(with _: NSEvent)
      {
        endDrag(cancelled: false)
      }

      override func viewWillMove(toWindow newWindow: NSWindow?)
      {
        super.viewWillMove(toWindow: newWindow)
        if newWindow == nil, grab != nil { endDrag(cancelled: false) }
      }

      private func endDrag(cancelled: Bool)
      {
        guard grab != nil else { return }
        if cancelled { sizes?.restore(sizesAtStart) } else { applyDrag() }
        frameLink?.invalidate()
        frameLink = nil
        if let escape { NSEvent.removeMonitor(escape) }
        escape = nil
        grab = nil
        last = nil
        Self.dragging = false
        Akari.LabFXEngine.resizingArea = false
        HeldDrawables.release()

        // Lay out once where the drag ended, or put the views back if nothing changed.
        if native, shownAtStart == shown?() { NativeAreas.restore() }
        if !native
        {
          onEnd?(cancelled)
          if let host = AreaHostView.around(self) { AreaLayouts.resized(host, always: true) }
        }
        AreaLayouts.layOutWaiting()
        if native { sizes?.holding = false }
        native = false
        needsDisplay = true
      }

      /// The middle of the edge from the top or left of the window.
      private func edgePosition() -> Double
      {
        let middle = convert(CGPoint(x: bounds.midX, y: bounds.midY), to: nil)
        let height = window?.contentView?.bounds.height ?? 0
        return vertical ? Double(middle.x) : Double(height - middle.y)
      }

      /// Moves the edge to follow the pointer. Holding control snaps it to a quarter, third or half of the window.
      private func applyDrag()
      {
        guard let grab, let last else { return }

        var want = vertical ? Double(last.x - grab.x) : Double(grab.y - last.y)
        if NSEvent.modifierFlags.contains(.control), let size = window?.contentView?.bounds.size
        {
          let length = Double(vertical ? size.width : size.height)
          let target = edgeAtStart + want
          let snaps = [0.25, 1.0 / 3, 0.5, 2.0 / 3, 0.75].map { $0 * length }
          if let snap = snaps.min(by: { abs($0 - target) < abs($1 - target) }), abs(snap - target) < 24
          {
            want = snap - edgeAtStart
          }
        }

        let delta = (want - moved).rounded()
        guard delta != 0 else { return }

        let before = shown?()
        onDrag(delta)
        guard native
        else
        {
          moved += delta

          // the area that was split divides its room again, and the areas inside it follow
          if let host = AreaHostView.around(self) { AreaLayouts.resized(host, always: true) }
          return
        }
        guard let before, let after = shown?(), after != before else { return }

        // Positive moves right or down.
        let step = (after - before) * (shownBelow ? -1 : 1)
        moved += step
        if !NativeAreas.moveBoundary(at: self,
                                     by: CGFloat(step),
                                     vertical: vertical)
        {
          // without native areas to move nothing else would follow the edge, so the areas lay out at once
          NativeAreas.begin()
          sizes?.flushHeld()
        }
      }

      override func draw(_: NSRect)
      {
        AreaChromeView.gap.setFill()
        bounds.fill()
        guard grab != nil else { return }
        NSColor(white: 0.45, alpha: 1).setFill()
        vertical
          ? NSRect(x: bounds.midX - 1,
                   y: 0,
                   width: 2,
                   height: bounds.height).fill()
          : NSRect(x: 0,
                   y: bounds.midY - 1,
                   width: bounds.width,
                   height: 2).fill()
      }
    }

    /// Draws the viewports one frame at a time while an edge moves, so a heavy scene never holds the edge back. The
    /// last frame fills the area without being squashed until the next one is ready.
    @MainActor
    enum HeldDrawables
    {
      private struct Held
      {
        let view: MTKView
        let paused: Bool
        let placement: NSView.LayerContentsPlacement
        let clips: Bool
      }

      private static var held: [Held] = []
      private static var drawing = false
      private weak static var layout: Layout?

      static func listen(_ layout: Layout)
      {
        self.layout = layout
      }

      /// Draws the viewports whose size changed, unless their last frame is still on its way.
      static func follow()
      {
        // the sculpt draws itself, one frame at a time, without waiting for the scene
        for item in held where !item.paused
        {
          guard let sculpt = item.view as? SculptView, !sculpt.isBusy else { continue }

          let size = pixels(of: sculpt)
          guard size.width >= 1,
                size.height >= 1,
                size != sculpt.drawableSize
          else { continue }

          sculpt.drawableSize = size
          sculpt.draw()
        }

        guard !drawing, let layout else { return }

        var drew = false
        for item in held where !item.paused && item.view.delegate is Hydra.MTLRenderer
        {
          let size = pixels(of: item.view)
          guard size.width >= 1,
                size.height >= 1,
                size != item.view.drawableSize
          else { continue }

          item.view.drawableSize = size
          item.view.draw()
          drew = true
        }
        guard drew else { return }

        // every viewport draws on this queue, so the frames are through once it gets here
        drawing = true
        layout.hydra.performOnFrameQueue
        {
          DispatchQueue.main.async
          {
            MainActor.assumeIsolated { drawing = false }
          }
        }
      }

      private static func pixels(of view: MTKView) -> CGSize
      {
        let scale = view.window?.backingScaleFactor ?? 1
        return CGSize(width: view.bounds.width * scale, height: view.bounds.height * scale)
      }

      static func hold(in window: NSWindow?)
      {
        release()
        guard let root = window?.contentView else { return }

        var stack: [NSView] = [root]
        while let view = stack.popLast()
        {
          if let metal = view as? MTKView, metal.autoResizeDrawable
          {
            held.append(Held(view: metal,
                             paused: metal.isPaused,
                             placement: metal.layerContentsPlacement,
                             clips: metal.clipsToBounds))
            // a frame taller than its view would cover the header above it
            metal.clipsToBounds = true
            metal.autoResizeDrawable = false
            metal.isPaused = true
            metal.layerContentsPlacement = .scaleProportionallyToFill
          }
          stack.append(contentsOf: view.subviews)
        }
      }

      static func release()
      {
        for item in held
        {
          item.view.autoResizeDrawable = true
          item.view.drawableSize = pixels(of: item.view)
          item.view.layerContentsPlacement = item.placement
          item.view.clipsToBounds = item.clips
          item.view.isPaused = item.paused
          item.view.needsDisplay = true
        }
        held = []
      }
    }

    /// Moves the boundary between two areas by editing the constraints around them, and leaves their contents to each
    /// area's host.
    @MainActor
    enum NativeAreas
    {
      /// Constraints the drag changed, with their original constants.
      private static var changed: [(constraint: NSLayoutConstraint, constant: CGFloat)] = []
      /// the areas the drag resized
      private static var hosts: [AreaHostView] = []

      /// Starts a new drag.
      static func begin()
      {
        changed = []
        hosts = []
        AreaLayouts.clear()
      }

      /// Puts back every constant the drag changed.
      static func restore()
      {
        for change in changed
        {
          change.constraint.constant = change.constant
        }
        for host in hosts
        {
          AreaLayouts.resized(host)
        }
        changed = []
        hosts = []
      }

      /// Moves a constant by `delta`, remembering the original.
      private static func move(_ constraint: NSLayoutConstraint,
                               by delta: CGFloat)
      {
        if !changed.contains(where: { $0.constraint === constraint })
        {
          changed.append((constraint, constraint.constant))
        }
        let sized = constraint.firstAttribute == .width || constraint.firstAttribute == .height
        constraint.constant = sized ? max(constraint.constant + delta, 0) : constraint.constant + delta
      }

      /// Moves the boundary at `edge` by `delta`, right or down when positive. Returns false
      /// without changing anything when the views are not laid out as areas.
      static func moveBoundary(at edge: NSView,
                               by delta: CGFloat,
                               vertical: Bool) -> Bool
      {
        var chain: NSView = edge
        while let stack = chain.superview
        {
          defer { chain = stack }
          guard let i = stack.subviews.firstIndex(where: { $0 === chain }) else { continue }

          // A side panel keeps its edge on the far side, so the area after it gives way.
          if vertical,
             let after = shownSibling(after: i,
                                      in: stack,
                                      vertical: vertical),
             trails(edge,
                    in: chain)
          {
            guard let chainStart = start(chain,
                                         in: stack,
                                         vertical: vertical),
              let chainSize = size(chain, vertical: vertical),
              let afterStart = start(after,
                                     in: stack,
                                     vertical: vertical),
              size(after, vertical: vertical) != nil,
              chainSize.constant > AreaEdge.thickness + 0.5,
              abs(chainStart.constant + chainSize.constant - afterStart.constant) < 0.5
            else { continue }

            guard holdsArea(after) else { return false }

            grow(chain,
                 by: delta,
                 holding: edge,
                 vertical: vertical)
            move(afterStart, by: delta)
            stretch(after,
                    by: -delta,
                    vertical: vertical)
            return true
          }

          guard let above = shownSibling(before: i,
                                         in: stack,
                                         vertical: vertical) else { continue }
          guard let aboveSize = size(above, vertical: vertical),
                let aboveStart = start(above,
                                       in: stack,
                                       vertical: vertical),
                let chainStart = start(chain,
                                       in: stack,
                                       vertical: vertical),
                let chainSize = size(chain, vertical: vertical),
                abs(aboveStart.constant + aboveSize.constant - chainStart.constant) < 0.5
          else { continue }

          // Stop at the bars around the workspace.
          guard holdsArea(above) else { return false }

          // The edge is its own view between the two areas, or the top of the area below.
          let below: NSView
          if chainSize.constant <= AreaEdge.thickness + 0.5
          {
            // An edge at the end of a stack belongs to the area before it.
            guard let next = shownSibling(after: i,
                                          in: stack,
                                          vertical: vertical)
            else
            {
              if vertical { continue }
              return false
            }

            below = next
            guard let belowStart = start(below,
                                         in: stack,
                                         vertical: vertical),
              size(below, vertical: vertical) != nil,
              abs(chainStart.constant + chainSize.constant - belowStart.constant) < 0.5,
              holdsArea(below)
            else { return false }

            move(chainStart, by: delta)
          }
          else
          {
            below = chain
          }

          stretch(above,
                  by: delta,
                  vertical: vertical)
          if let belowStart = start(below,
                                    in: stack,
                                    vertical: vertical)
          {
            move(belowStart, by: delta)
          }
          stretch(below,
                  by: -delta,
                  vertical: vertical)
          return true
        }
        return false
      }

      /// The nearest view before `index` that takes up room. Hidden areas leave empty views.
      private static func shownSibling(before index: Int,
                                       in stack: NSView,
                                       vertical: Bool) -> NSView?
      {
        stack.subviews[..<index].last(where: { extent($0, vertical: vertical) > 0.5 })
      }

      /// The nearest view after `index` that takes up room.
      private static func shownSibling(after index: Int,
                                       in stack: NSView,
                                       vertical: Bool) -> NSView?
      {
        stack.subviews[(index + 1)...].first(where: { extent($0, vertical: vertical) > 0.5 })
      }

      /// The size of a view along the drag axis.
      private static func extent(_ view: NSView,
                                 vertical: Bool) -> CGFloat
      {
        size(view, vertical: vertical)?.constant ?? (vertical ? view.frame.width : view.frame.height)
      }

      /// Whether a view is or holds a workspace area.
      private static func holdsArea(_ view: NSView) -> Bool
      {
        var level = [view]
        while !level.isEmpty
        {
          if level.contains(where: { $0 is AreaChromeView }) { return true }
          level = level.flatMap(\.subviews)
        }
        return false
      }

      /// Whether `edge` is on the right side of `view`.
      private static func trails(_ edge: NSView,
                                 in view: NSView) -> Bool
      {
        guard edge !== view, edge.isDescendant(of: view) else { return false }

        return abs(edge.convert(edge.bounds, to: nil).maxX - view.convert(view.bounds, to: nil).maxX) < 0.5
      }

      /// Resizes a view by `delta` and moves `edge` on its far side with it.
      private static func grow(_ view: NSView,
                               by delta: CGFloat,
                               holding edge: NSView,
                               vertical: Bool)
      {
        guard let constraint = size(view, vertical: vertical) else { return }

        let old = constraint.constant
        move(constraint, by: delta)

        guard let holder = view.subviews.first(where: { $0 === edge || edge.isDescendant(of: $0) }) else { return }

        var edgeStart: CGFloat?
        if let holderSize = size(holder, vertical: vertical), holderSize.constant <= AreaEdge.thickness + 0.5
        {
          let place = start(holder,
                            in: view,
                            vertical: vertical)
          edgeStart = place?.constant
          if let place { move(place, by: delta) }
        }
        else
        {
          grow(holder,
               by: delta,
               holding: edge,
               vertical: vertical)
        }

        for child in view.subviews where child !== holder
        {
          guard let childSize = size(child, vertical: vertical)
          else
          {
            child.needsDisplay = true
            continue
          }

          let childEnd = (start(child,
                                in: view,
                                vertical: vertical)?.constant ?? 0) + childSize.constant
          if abs(childEnd - old) < 0.5 || edgeStart.map({ abs(childEnd - $0) < 0.5 }) == true
          {
            stretch(child,
                    by: delta,
                    vertical: vertical)
          }
        }
      }

      /// Resizes a view by `delta`, along with the views inside it that reach its far side.
      private static func stretch(_ view: NSView,
                                  by delta: CGFloat,
                                  vertical: Bool)
      {
        guard let constraint = size(view, vertical: vertical) else { return }

        let old = constraint.constant
        move(constraint, by: delta)

        if let host = view as? AreaHostView
        {
          if !hosts.contains(where: { $0 === host }) { hosts.append(host) }
          AreaLayouts.resized(host)
          return
        }

        for child in view.subviews
        {
          // Views pinned to their container follow it and only need a redraw.
          guard let childSize = size(child, vertical: vertical)
          else
          {
            child.needsDisplay = true
            continue
          }

          let childStart = start(child,
                                 in: view,
                                 vertical: vertical)?.constant ?? 0
          if abs(childStart + childSize.constant - old) < 0.5
          {
            stretch(child,
                    by: delta,
                    vertical: vertical)
          }
        }
      }

      /// The constant width or height of a view.
      private static func size(_ view: NSView,
                               vertical: Bool) -> NSLayoutConstraint?
      {
        let attribute: NSLayoutConstraint.Attribute = vertical ? .width : .height
        return view.constraints.first
        {
          $0.isActive
            && $0.firstItem === view
            && $0.firstAttribute == attribute
            && $0.secondItem == nil
        }
      }

      /// The constant left or top of a view in `parent`.
      private static func start(_ view: NSView,
                                in parent: NSView,
                                vertical: Bool) -> NSLayoutConstraint?
      {
        let attribute: NSLayoutConstraint.Attribute = vertical ? .left : .top
        return parent.constraints.first
        {
          $0.isActive
            && $0.firstItem === view
            && $0.firstAttribute == attribute
            && $0.secondItem === parent
            && $0.secondAttribute == attribute
        }
      }
    }

    /// Rounds an area and registers it by name.
    final class AreaChromeView: NSView
    {
      static let gap = NSColor(white: 0.094, alpha: 1)
      static let radius: CGFloat = 6

      /// Area containers by name, so keys can find the area under the pointer. Areas can share a name, like the
      /// outliner and properties in the sidebar.
      private static var areas: [String: NSHashTable<NSView>] = [:]

      /// The window and combined frame of the areas named `name`.
      static func frame(named name: String) -> (window: NSWindow, frame: NSRect)?
      {
        let views = areas[name]?.allObjects.filter { $0.window != nil && !$0.isHiddenOrHasHiddenAncestor } ?? []
        guard let window = views.first?.window else { return nil }

        let frame = views.filter { $0.window === window }
          .map { $0.convert($0.bounds, to: nil) }
          .reduce(NSRect.null) { $0.union($1) }
        return (window, frame)
      }

      var names: [String] = []
      private var tracking: NSTrackingArea?

      override func hitTest(_: NSPoint) -> NSView?
      {
        nil
      }

      override func updateTrackingAreas()
      {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero,
                                  options: [
                                    .mouseEnteredAndExited,
                                    .activeInKeyWindow,
                                    .inVisibleRect,
                                  ],
                                  owner: self,
                                  userInfo: nil)
        addTrackingArea(area)
        tracking = area
      }

      override func mouseEntered(with _: NSEvent)
      {
        if let container { AreaOutlinePanel.shared.show(over: container) }
      }

      override func mouseExited(with _: NSEvent)
      {
        if let container { AreaOutlinePanel.shared.hide(from: container) }
      }

      override func viewDidMoveToWindow()
      {
        super.viewDidMoveToWindow()
        if window == nil, let container { AreaOutlinePanel.shared.hide(from: container) }
        attach()
      }

      /// The container shared with the area, skipping any wrappers around this view.
      private var container: NSView?
      {
        var view: NSView = self
        while let parent = view.superview, parent.subviews.count == 1
        {
          view = parent
        }
        return view.superview
      }

      func attach()
      {
        guard window != nil, let container else { return }
        container.wantsLayer = true
        container.layer?.cornerRadius = Self.radius
        container.layer?.masksToBounds = true
        for name in names
        {
          let views = Self.areas[name] ?? .weakObjects()
          views.add(container)
          Self.areas[name] = views
        }
      }
    }

    /// draws the border around the area under the pointer, above the editors and below every other popup
    @MainActor
    final class AreaOutlinePanel
    {
      static let shared = AreaOutlinePanel()

      private let view = AreaOutlineView()
      private weak var area: NSView?
      private var observer: NSObjectProtocol?

      private init()
      {}

      func show(over area: NSView)
      {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        self.area = area
        area.postsFrameChangedNotifications = true
        observer = NotificationCenter.default.addObserver(forName: NSView.frameDidChangeNotification,
                                                          object: area,
                                                          queue: .main)
        { [weak self] _ in
          MainActor.assumeIsolated { self?.place() }
        }
        place()
      }

      func hide(from area: NSView)
      {
        guard area === self.area else { return }

        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        self.area = nil
        close()
      }

      private func close()
      {
        view.removeFromSuperview()
      }

      /// Covers only the visible part of the area.
      private func place()
      {
        guard let area, let window = area.window, let layer = PopupLayer.layer(for: window) else { return close() }

        var frame = area.convert(area.bounds, to: nil)
        var outer = area.superview
        while let view = outer
        {
          frame = frame.intersection(view.convert(view.bounds, to: nil))
          outer = view.superview
        }
        guard !frame.isEmpty else { return close() }

        view.frame = layer.convert(frame, from: nil)
        view.needsDisplay = true

        guard view.superview !== layer else { return }

        // the outline goes below every menu, tooltip and splash screen that is already open
        layer.addSubview(view,
                         positioned: .below,
                         relativeTo: nil)
      }
    }

    final class AreaOutlineView: PassthroughView
    {
      static let color = NSColor(white: 0.3, alpha: 1)

      override func draw(_: NSRect)
      {
        let outline = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5),
                                   xRadius: AreaChromeView.radius,
                                   yRadius: AreaChromeView.radius)
        outline.lineWidth = 1
        Self.color.setStroke()
        outline.stroke()
      }
    }

  #endif
}

extension Kraken
{
  /// Follows how far a header row is scrolled sideways.
  @MainActor
  final class HeaderScroll
  {
    #if os(macOS)
      fileprivate weak var view: NSScrollView?
    #endif

    init()
    {}

    /// How far the row is scrolled from its start, in points.
    var offset: Double
    {
      #if os(macOS)
        Double(view?.contentView.bounds.minX ?? 0)
      #else
        0
      #endif
    }
  }

  /// the environment key for the width a header row fills
  struct HeaderWidthKey: EnvironmentKey
  {
    static let defaultValue = 0.0
  }

  /// lays out a header row as wide as its area, reading the width from the environment so a relayout never keeps an old one
  struct HeaderFill<Row: View>: View
  {
    @Environment(\.headerWidth) var width

    var row: Row
    var height: Double

    var body: some View
    {
      row
        .frame(minWidth: width,
               idealWidth: width,
               alignment: .leading)
        .frame(height: height)
    }
  }
}

extension EnvironmentValues
{
  /// the width a header row fills, which is the width of its area
  var headerWidth: Double
  {
    get { self[Kraken.HeaderWidthKey.self] }
    set { self[Kraken.HeaderWidthKey.self] = newValue }
  }
}

extension View
{
  /// Styles a view as a rounded workspace area. Names let keys find it, and areas can share a name.
  @MainActor
  func area(_ names: String...) -> some View
  {
    #if os(macOS)
      background(Kraken.NativeView(make: { Kraken.AreaChromeView() },
                                   update: { view in
                                     view.names = names
                                     view.attach()
                                   },
                                   size: { ViewSize($0.width ?? 0, $0.height ?? 0) }))
    #else
      self
    #endif
  }

  /// Lays `content` over this view at `alignment`, but never lets it grow past `room`.
  ///
  /// A plain overlay that is wider or taller than the view it sits on makes the pair grow, which pushes the other
  /// overlays and the view itself out of a narrow area. This one is cut at the edges of `room` instead, so the view
  /// keeps the area's size and the overlay stays pinned to its corner.
  @MainActor
  func overlay(within room: ViewSize,
               alignment: Alignment,
               @ViewBuilder content: () -> some View) -> some View
  {
    overlay(alignment: alignment)
    {
      content()
        .frame(maxWidth: room.width,
               maxHeight: room.height,
               alignment: alignment)
        .cornerRadius(0)
    }
  }

  /// Lays out an editor's header row, as tall as `height`, across the width of the area it is in.
  ///
  /// The row fills the area when it fits. In a narrower area its buttons keep their places from the area's leading
  /// edge and run past the trailing edge, where they fade out, and the trackpad, or Shift with the wheel, scrolls the
  /// row sideways to reach them. Every editor's header goes through this, wherever its area sits.
  ///
  /// `scroll`, when given, follows how far the row is scrolled, for a popup that opens under one of its buttons.
  @MainActor
  func headerRow(height: Double,
                 scroll: Kraken.HeaderScroll? = nil) -> some View
  {
    GeometryReader
    { proxy in
      #if os(macOS)
        ScrollView([.horizontal, .vertical])
        {
          Kraken.HeaderFill(row: self,
                            height: height)
        }
        .inspect(.afterUpdate)
        { view in
          // the row scrolls without bars or bounce since a header shows its own edges
          view.hasHorizontalScroller = false
          view.hasVerticalScroller = false
          view.horizontalScrollElasticity = .none
          view.verticalScrollElasticity = .none

          Kraken.EdgeFade.attach(to: view)
          scroll?.view = view
        }
        .environment(\.headerWidth, proxy.size.width)
      #else
        ScrollView(.horizontal)
        {
          Kraken.HeaderFill(row: self,
                            height: height)
        }
        .environment(\.headerWidth, proxy.size.width)
      #endif
    }
    .frame(height: height)
  }
}
