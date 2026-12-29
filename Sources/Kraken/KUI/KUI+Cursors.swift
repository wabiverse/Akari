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

#if os(macOS)
  import AppKit

  extension Kraken
  {
    /// The pointer shapes Kraken shows for what the pointer would do where it is, or for what a drag is doing.
    @MainActor
    enum Cursors
    {
      /// Moving something freely, like a grab, the move handles, or panning an editor's view.
      static let move = drawn(size: 20)
      { rect in
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let arm: CGFloat = 8
        let head: CGFloat = 3
        let path = NSBezierPath()
        path.move(to: CGPoint(x: c.x - arm, y: c.y))
        path.line(to: CGPoint(x: c.x + arm, y: c.y))
        path.move(to: CGPoint(x: c.x, y: c.y - arm))
        path.line(to: CGPoint(x: c.x, y: c.y + arm))
        for (dx, dy) in [
          (1.0, 0.0),
          (-1.0, 0.0),
          (0.0, 1.0),
          (0.0, -1.0),
        ]
        {
          let tip = CGPoint(x: c.x + dx * arm, y: c.y + dy * arm)
          path.move(to: CGPoint(x: tip.x - dx * head - dy * head, y: tip.y - dy * head - dx * head))
          path.line(to: tip)
          path.line(to: CGPoint(x: tip.x - dx * head + dy * head, y: tip.y - dy * head + dx * head))
        }
        return path
      }

      /// Turning the view around its focus.
      static let orbit = drawn(size: 20)
      { rect in
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let radius: CGFloat = 6.5
        let head: CGFloat = 3
        let path = NSBezierPath()

        // Two arcs around the middle, each ending in an arrowhead, show the turn.
        for start in [30.0, 210.0]
        {
          path.appendArc(withCenter: c,
                         radius: radius,
                         startAngle: start,
                         endAngle: start + 120)
          let end = (start + 120) * .pi / 180
          let tip = CGPoint(x: c.x + radius * cos(end), y: c.y + radius * sin(end))
          let along = CGPoint(x: -sin(end), y: cos(end))
          let out = CGPoint(x: cos(end), y: sin(end))
          path.move(to: CGPoint(x: tip.x - along.x * head + out.x * head,
                                y: tip.y - along.y * head + out.y * head))
          path.line(to: tip)
          path.line(to: CGPoint(x: tip.x - along.x * head - out.x * head,
                                y: tip.y - along.y * head - out.y * head))
          path.move(to: CGPoint(x: c.x + radius * cos((start + 120 + 60) * .pi / 180),
                                y: c.y + radius * sin((start + 120 + 60) * .pi / 180)))
        }
        return path
      }

      /// Zooming the view by dragging up and down.
      static let zoom = NSCursor.resizeUpDown

      /// Dragging an edge between areas side by side, or splitting an area into two side by side.
      static let columns = NSCursor.columnResize
      /// Dragging an edge between areas one above the other, or splitting an area into two stacked.
      static let rows = NSCursor.rowResize
      /// Picking and editing points, like edit mode, sculpting, a box select or an area's corner.
      static let edit = NSCursor.crosshair
      /// Sliding a value or keys along a line.
      static let slide = NSCursor.resizeLeftRight

      /// The chevron over an area that joining would remove, pointing the way the joined area grows.
      static func join(_ direction: JoinDirection) -> NSCursor
      {
        chevrons[direction] ?? .arrow
      }

      private static let chevrons = Dictionary(uniqueKeysWithValues: JoinDirection.allCases.map { ($0, chevron($0)) })

      private static func chevron(_ direction: JoinDirection) -> NSCursor
      {
        let along = switch direction
        {
          case .left: CGPoint(x: -1, y: 0)
          case .right: CGPoint(x: 1, y: 0)
          case .up: CGPoint(x: 0, y: 1)
          case .down: CGPoint(x: 0, y: -1)
        }

        return drawn(size: 32,
                     width: 4,
                     cap: .butt,
                     join: .miter)
        { rect in
          let c = CGPoint(x: rect.midX, y: rect.midY)
          let arm: CGFloat = 9
          let reach: CGFloat = 4.5
          func at(_ forward: CGFloat,
                  _ side: CGFloat) -> CGPoint
          {
            CGPoint(x: c.x + along.x * forward - along.y * side, y: c.y + along.y * forward + along.x * side)
          }

          let path = NSBezierPath()
          path.move(to: at(-reach, arm))
          path.line(to: at(reach, 0))
          path.line(to: at(-reach, -arm))
          return path
        }
      }

      enum JoinDirection: CaseIterable
      {
        case left
        case right
        case up
        case down
      }

      /// A cursor drawn as a white `path` with a dark outline, so it reads on any background. It is drawn at twice
      /// its size, so it stays sharp on a retina screen.
      private static func drawn(size: CGFloat,
                                width: CGFloat = 1.6,
                                cap: NSBezierPath.LineCapStyle = .round,
                                join: NSBezierPath.LineJoinStyle = .round,
                                _ path: (CGRect) -> NSBezierPath) -> NSCursor
      {
        let image = NSImage(size: NSSize(width: size, height: size))
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil,
                                            pixelsWide: Int(size * 2),
                                            pixelsHigh: Int(size * 2),
                                            bitsPerSample: 8,
                                            samplesPerPixel: 4,
                                            hasAlpha: true,
                                            isPlanar: false,
                                            colorSpaceName: .deviceRGB,
                                            bytesPerRow: 0,
                                            bitsPerPixel: 0)
        else { return .arrow }

        bitmap.size = image.size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        let shape = path(CGRect(x: 0,
                                y: 0,
                                width: size,
                                height: size))
        shape.lineCapStyle = cap
        shape.lineJoinStyle = join
        shape.lineWidth = width + 2.4
        NSColor(white: 0, alpha: 0.85).setStroke()
        shape.stroke()
        shape.lineWidth = width
        NSColor.white.setStroke()
        shape.stroke()
        NSGraphicsContext.restoreGraphicsState()

        image.addRepresentation(bitmap)
        return NSCursor(image: image, hotSpot: NSPoint(x: size / 2, y: size / 2))
      }

      /// Shows `cursor` while the pointer is over `view` itself, not over a view laid on top of it, and the window
      /// is in front. Views call it as the pointer moves and as their state changes.
      static func show(_ cursor: NSCursor,
                       over view: NSView)
      {
        // An area's corner keeps the pointer's shape while the pointer is over it or drags from it.
        guard !AreaCorners.holdsCursor,
              let window = view.window,
              window.isKeyWindow,
              let frame = window.contentView?.superview
        else { return }

        let point = Kraken.Pointer.location(in: window)
        guard let hit = frame.hitTest(frame.convert(point, from: nil)),
              hit === view || hit.isDescendant(of: view)
        else
        {
          // Once the pointer leaves for a view on top, like a toolbar button, the shape this view set goes back
          // to the arrow.
          if shownBy == ObjectIdentifier(view)
          {
            shownBy = nil
            NSCursor.arrow.set()
          }
          return
        }

        shownBy = ObjectIdentifier(view)
        if NSCursor.current !== cursor { cursor.set() }
      }

      /// The view whose shape the pointer shows, if one set it.
      private static var shownBy: ObjectIdentifier?
    }
  }
#endif
