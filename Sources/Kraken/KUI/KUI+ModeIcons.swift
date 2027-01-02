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

import Foundation
import SwiftCrossUI
#if os(macOS)
  import AppKit
#else
  import UIKit
#endif

extension Kraken
{
  /// The icon of an interaction mode. It is a line drawing in a unit square, drawn the way the prim icons are, so the
  /// mode picker in the header and its menu show the same square icon at the same weight for every mode.
  enum ModeIcon: CaseIterable
  {
    case object
    case edit
    case sculpt
    case paint
    case groom
    case pose
    case weights

    var shape: Outline
    {
      Outline(icon: self)
    }

    /// Strokes the icon into a top down rect of a native view.
    func draw(in rect: CGRect,
              color: PlatformColor,
              width: CGFloat = 1.2)
    {
      #if os(macOS)
        guard let context = NSGraphicsContext.current?.cgContext else { return }
      #else
        guard let context = UIGraphicsGetCurrentContext() else { return }
      #endif

      let bounds = Path.Rect(x: rect.minX,
                             y: rect.minY,
                             width: rect.width,
                             height: rect.height)
      context.saveGState()
      context.addPath(shape.path(in: bounds).cgPath)
      context.setStrokeColor(color.cgColor)
      context.setLineWidth(width)
      context.setLineCap(.round)
      context.setLineJoin(.round)
      context.strokePath()
      context.restoreGState()
    }

    #if os(macOS)
      /// Draws the icon into an image for menu items. It is square so a menu never squashes it.
      func image(size: CGFloat = 14,
                 color: PlatformColor = PlatformColor(white: 0.9, alpha: 1)) -> NSImage
      {
        NSImage(size: NSSize(width: size, height: size), flipped: true)
        { rect in
          draw(in: rect.insetBy(dx: 1, dy: 1), color: color)
          return true
        }
      }
    #else
      /// Draws the icon into an image for menu items. It is square so a menu never squashes it.
      func image(size: CGFloat = 18,
                 color: PlatformColor = .white) -> UIImage
      {
        UIGraphicsImageRenderer(size: CGSize(width: size, height: size)).image
        { _ in
          draw(in: CGRect(x: 1,
                          y: 1,
                          width: size - 2,
                          height: size - 2),
               color: color,
               width: 1.3)
        }
      }
    #endif

    /// The outline of a mode's icon, which SwiftCrossUI views and native views both stroke.
    struct Outline: Shape
    {
      let icon: ModeIcon

      nonisolated func path(in b: Path.Rect) -> Path
      {
        let side = min(b.width, b.height)
        let x0 = b.x + (b.width - side) / 2
        let y0 = b.y + (b.height - side) / 2
        let p = { (x: Double, y: Double) in SIMD2(x0 + x * side, y0 + y * side) }

        func lines(_ points: [(Double, Double)],
                   closed: Bool = false) -> Path
        {
          guard let first = points.first else { return Path() }

          var path = Path().move(to: p(first.0, first.1))
          for point in points.dropFirst()
          {
            path = path.addLine(to: p(point.0, point.1))
          }
          return closed ? path.addLine(to: p(first.0, first.1)) : path
        }

        func ring(_ x: Double,
                  _ y: Double,
                  _ r: Double) -> Path
        {
          Path().addCircle(center: p(x, y), radius: r * side)
        }

        switch icon
        {
          case .object:
            // The cube the add menu draws, for an object picked whole.
            return lines([
              (0.5, 0.06),
              (0.9, 0.27),
              (0.9, 0.73),
              (0.5, 0.94),
              (0.1, 0.73),
              (0.1, 0.27),
            ],
            closed: true)
              .addSubpath(lines([
                (0.1, 0.27),
                (0.5, 0.48),
                (0.9, 0.27),
              ]))
              .addSubpath(lines([
                (0.5, 0.48),
                (0.5, 0.94),
              ]))
          case .edit:
            // Two faces sharing an edge, with a ring on every point the way edit mode draws its vertices.
            return lines([
              (0.14, 0.82),
              (0.3, 0.2),
              (0.86, 0.36),
              (0.62, 0.86),
            ], closed: true)
              .addSubpath(lines([
                (0.3, 0.2),
                (0.62, 0.86),
              ]))
              .addSubpath(ring(0.14, 0.82, 0.07))
              .addSubpath(ring(0.3, 0.2, 0.07))
              .addSubpath(ring(0.86, 0.36, 0.07))
              .addSubpath(ring(0.62, 0.86, 0.07))
          case .sculpt:
            // A brush laying a wave of clay.
            return lines([
              (0.9, 0.08),
              (0.56, 0.42),
            ])
            .addSubpath(lines([
              (0.6, 0.36),
              (0.64, 0.5),
              (0.46, 0.62),
              (0.38, 0.54),
              (0.5, 0.36),
            ], closed: true))
            .addSubpath(Path()
              .move(to: p(0.08, 0.86))
              .addCubicCurve(control1: p(0.24, 0.66),
                             control2: p(0.36, 0.98),
                             to: p(0.52, 0.82))
              .addCubicCurve(control1: p(0.66, 0.68),
                             control2: p(0.8, 0.94),
                             to: p(0.92, 0.82)))
          case .paint:
            // A brush over a picture.
            return lines([
              (0.92, 0.08),
              (0.64, 0.36),
            ])
            .addSubpath(lines([
              (0.68, 0.3),
              (0.7, 0.46),
              (0.46, 0.56),
              (0.54, 0.3),
            ], closed: true))
            .addSubpath(lines([
              (0.38, 0.24),
              (0.1, 0.24),
              (0.1, 0.9),
              (0.76, 0.9),
              (0.76, 0.62),
            ]))
            .addSubpath(lines([
              (0.1, 0.78),
              (0.3, 0.6),
              (0.5, 0.78),
            ]))
          case .groom:
            // Three strands that grow side by side and fall the same way.
            return [
              0.0,
              0.24,
              0.48,
            ].reduce(Path())
            { strands, x in
              strands.addSubpath(Path()
                .move(to: p(0.36 + x, 0.08))
                .addCubicCurve(control1: p(0.02 + x, 0.34),
                               control2: p(0.5 + x, 0.58),
                               to: p(0.14 + x, 0.92)))
            }
          case .pose:
            // A figure mid stride with an arm raised. It is as wide as it is tall, so it fills the same square the
            // others fill.
            return ring(0.5, 0.14, 0.1)
              .addSubpath(lines([
                (0.5, 0.26),
                (0.5, 0.58),
              ]))
              .addSubpath(lines([
                (0.2, 0.1),
                (0.3, 0.3),
                (0.5, 0.36),
                (0.7, 0.44),
                (0.84, 0.6),
              ]))
              .addSubpath(lines([
                (0.2, 0.92),
                (0.34, 0.74),
                (0.5, 0.58),
                (0.64, 0.74),
                (0.8, 0.92),
              ]))
          case .weights:
            // A brush over a bone, for painting how much follows it.
            return lines([
              (0.92, 0.08),
              (0.6, 0.4),
            ])
            .addSubpath(lines([
              (0.66, 0.34),
              (0.68, 0.5),
              (0.44, 0.58),
              (0.52, 0.34),
            ], closed: true))
            .addSubpath(lines([
              (0.24, 0.8),
              (0.72, 0.8),
            ]))
            .addSubpath(ring(0.15, 0.8, 0.09))
            .addSubpath(ring(0.81, 0.8, 0.09))
        }
      }
    }
  }
}
