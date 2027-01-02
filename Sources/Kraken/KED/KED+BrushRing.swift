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
#if os(macOS)
  import AppKit
#else
  import UIKit
#endif

extension Kraken
{
  /// The circle that lies on a surface under the pointer, as wide as the brush reaches. Every viewport shows this one. It
  /// is a layer of its own, so that it moves without the view under it drawing again.
  @MainActor
  final class BrushRing
  {
    /// Where the brush touches, which way the surface faces there, and how far it reaches.
    struct Spot
    {
      var center: SIMD3<Double>
      var normal: SIMD3<Double>
      var radius: Double
    }

    private static let sides = 64

    private let line = CAShapeLayer()
    /// The same circle a little wider and dark, which keeps it in sight over light surfaces.
    private let edge = CAShapeLayer()

    init()
    {
      for (layer, color, width) in [
        (edge, CGColor(gray: 0, alpha: 0.45), 2.75),
        (line, CGColor(gray: 0.95, alpha: 0.95), 1.25),
      ]
      {
        layer.fillColor = nil
        layer.strokeColor = color
        layer.lineWidth = width
      }
      edge.addSublayer(line)
    }

    /// Lays the circle on a spot over `view`, or takes it away when there is none. `project` returns where a place of the
    /// world shows, from the view's top left.
    func show(_ spot: Spot?,
              over view: PlatformView,
              _ project: (SIMD3<Double>) -> CGPoint?)
    {
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      defer { CATransaction.commit() }

      guard let spot,
            let path = path(around: spot,
                            in: view,
                            project)
      else
      {
        edge.isHidden = true
        return
      }

      edge.isHidden = false
      edge.path = path
      line.path = path
      #if os(macOS)
        let host = view.layer
      #else
        let host: CALayer? = view.layer
      #endif
      if edge.superlayer !== host { host?.addSublayer(edge) }
    }

    private func path(around spot: Spot,
                      in view: PlatformView,
                      _ project: (SIMD3<Double>) -> CGPoint?) -> CGPath?
    {
      #if os(macOS)
        let height = view.isFlipped ? nil : view.bounds.height
      #else
        let height: CGFloat? = nil
      #endif

      let normal = Akari.Math.unit(spot.normal)
      let side = Akari.Math.unit(Akari.Math.cross(normal, abs(normal.y) < 0.95 ? SIMD3(0, 1, 0) : SIMD3(1, 0, 0)))
      let other = Akari.Math.cross(normal, side)
      // a little above the surface, so that it doesn't sink into what bulges
      let center = spot.center + normal * spot.radius * 0.01

      let path = CGMutablePath()
      for k in 0 ..< Self.sides
      {
        let angle = Double(k) / Double(Self.sides) * 2 * .pi
        guard var p = project(center + (side * cos(angle) + other * sin(angle)) * spot.radius), p.x.isFinite, p.y.isFinite
        else { return nil }

        if let height { p.y = height - p.y }
        if k == 0 { path.move(to: p) } else { path.addLine(to: p) }
      }
      path.closeSubpath()
      return path
    }
  }
}
