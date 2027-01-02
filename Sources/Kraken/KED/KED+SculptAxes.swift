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
import SwiftCrossUI
#if os(macOS)
  import AppKit
#else
  import UIKit
#endif

extension Kraken
{
  /// The axes in the corner of the sculpt viewport. A drag on them turns the view, and a click on one looks along it.
  @MainActor
  struct SculptAxes: View
  {
    let sculpt: Sculpt

    var body: some View
    {
      NativeView(make: { [sculpt] in SculptAxesView(sculpt: sculpt) },
                 size: { _ in ViewSize(SculptAxesView.side, SculptAxesView.side) })
        .padding(10)
    }
  }

  final class SculptAxesView: CanvasView
  {
    static let side = 96.0

    private let sculpt: Sculpt
    private let ticker = Ticker()
    private var shown: SculptCamera?
    private var drag: (start: CGPoint, last: CGPoint, moved: Bool)?

    private static let names = [
      "X",
      "Y",
      "Z",
    ]
    private static let reach = 34.0
    private static let radius = 9.0

    init(sculpt: Sculpt)
    {
      self.sculpt = sculpt
      super.init()
    }

    #if os(macOS)
      override func viewDidMoveToWindow()
      {
        super.viewDidMoveToWindow()
        follow()
      }
    #else
      override func didMoveToWindow()
      {
        super.didMoveToWindow()
        follow()
      }
    #endif

    private func follow()
    {
      ticker.run(window != nil)
      { [weak self] in
        guard let self, sculpt.viewCamera != shown else { return }

        invalidate()
      }
    }

    /// An end of an axis: which one, where it shows, and the way it points in the viewport's upright world.
    private struct End
    {
      var axis: Int
      var isPositive: Bool
      var way: SIMD3<Float>
      var point: CGPoint
      var depth: Float
    }

    /// The ends of the axes, with the nearest one last.
    private var ends: [End]
    {
      guard let camera = sculpt.viewCamera else { return [] }

      let view = camera.view
      return (0 ..< 6).map
      { i in
        var axis = SIMD4<Float>.zero
        axis[i / 2] = i % 2 == 0 ? 1 : -1
        let way = sculpt.upright * axis
        let seen = view * way
        return End(axis: i / 2,
                   isPositive: i % 2 == 0,
                   way: SIMD3(way.x, way.y, way.z),
                   point: CGPoint(x: Double(bounds.midX) + Double(seen.x) * Self.reach,
                                  y: Double(bounds.midY) - Double(seen.y) * Self.reach),
                   depth: seen.z)
      }
      .sorted { $0.depth < $1.depth }
    }

    override func pointerDown(at point: CGPoint)
    {
      drag = (point, point, false)
    }

    override func pointerDragged(to point: CGPoint)
    {
      guard var drag else { return }

      drag.moved = drag.moved || hypot(point.x - drag.start.x, point.y - drag.start.y) > 3
      if drag.moved
      {
        sculpt.viewport?.camera.orbit(dx: Float(point.x - drag.last.x), dy: Float(point.y - drag.last.y))
      }
      drag.last = point
      self.drag = drag
    }

    override func pointerUp(at _: CGPoint)
    {
      defer { drag = nil }
      guard let drag,
            !drag.moved,
            let end = ends.last(where: { hypot($0.point.x - drag.start.x, $0.point.y - drag.start.y) < Self.radius + 3 })
      else { return }

      sculpt.viewport?.camera.look(from: end.way)
    }

    override func pointerCancelled()
    {
      drag = nil
    }

    override func draw(_: CGRect)
    {
      shown = sculpt.viewCamera
      for end in ends
      {
        let color = LayoutView.axisColors[end.axis]
        let ball = CGRect(x: end.point.x - Self.radius,
                          y: end.point.y - Self.radius,
                          width: Self.radius * 2,
                          height: Self.radius * 2)
        if end.isPositive
        {
          let line = PlatformBezierPath()
          line.move(to: CGPoint(x: bounds.midX, y: bounds.midY))
          line.line(to: end.point)
          line.lineWidth = 2
          color.setStroke()
          line.stroke()
        }

        let disc = PlatformBezierPath(ovalIn: ball.insetBy(dx: 0.5, dy: 0.5))
        color.withAlphaComponent(end.isPositive ? 1 : 0.35).setFill()
        disc.fill()
        color.setStroke()
        disc.lineWidth = 1
        disc.stroke()
        if end.isPositive { write(Self.names[end.axis], in: ball) }
      }
    }

    private func write(_ name: String,
                       in ball: CGRect)
    {
      let attributes: [NSAttributedString.Key: Any] = [
        .font: PlatformFont.systemFont(ofSize: 10, weight: .semibold),
        .foregroundColor: PlatformColor.black,
      ]
      let size = (name as NSString).size(withAttributes: attributes)
      (name as NSString).draw(at: CGPoint(x: ball.midX - size.width / 2, y: ball.midY - size.height / 2),
                              withAttributes: attributes)
    }
  }
}

extension Kraken.SculptCamera
{
  /// Looks at the target from `way`.
  mutating func look(from way: SIMD3<Float>)
  {
    let d = Akari.Math.unit(way)
    pitch = min(max(asin(min(max(d.y, -1), 1)), -1.55), 1.55)
    yaw = abs(d.y) > 0.999 ? 0 : atan2(d.x, d.z)
  }
}
