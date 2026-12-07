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
  /// the icon drawn beside a prim, a line drawing in a unit square that the add menu and the swift console share
  enum PrimIcon: CaseIterable
  {
    case plane
    case cube
    case circle
    case uvSphere
    case icoSphere
    case cylinder
    case cone
    case torus
    case grid
    case pointLight
    case sunLight
    case spotLight
    case areaLight
    case tubeLight
    case domeLight
    case camera
    case empty
    case scope
    case mesh
    case material

    /// picks the icon for an entry of the add menu
    init(_ kind: AddKind)
    {
      self = switch kind
      {
        case .plane: .plane
        case .cube: .cube
        case .circle: .circle
        case .uvsphere: .uvSphere
        case .icosphere: .icoSphere
        case .cylinder: .cylinder
        case .cone: .cone
        case .torus: .torus
        case .grid: .grid
        case .point: .pointLight
        case .sun: .sunLight
        case .spot: .spotLight
        case .area: .areaLight
        case .tube: .tubeLight
        case .dome: .domeLight
        case .camera: .camera
        case .empty: .empty
      }
    }

    /// picks the icon for a word of script like a builder or a kind, or nil when the word names no prim
    init?(script word: String)
    {
      switch word
      {
        case "Plane",
             "plane":
          self = .plane
        case "Cube",
             "cube":
          self = .cube
        case "circle":
          self = .circle
        case "Sphere",
             "uvSphere":
          self = .uvSphere
        case "icoSphere":
          self = .icoSphere
        case "Cylinder",
             "cylinder":
          self = .cylinder
        case "Cone",
             "cone":
          self = .cone
        case "Torus",
             "torus":
          self = .torus
        case "grid":
          self = .grid
        case "PointLight",
             "pointLight":
          self = .pointLight
        case "SunLight",
             "sunLight":
          self = .sunLight
        case "spotLight":
          self = .spotLight
        case "AreaLight",
             "areaLight":
          self = .areaLight
        case "CylinderLight",
             "cylinderLight":
          self = .tubeLight
        case "camera":
          self = .camera
        case "Xform",
             "empty":
          self = .empty
        case "Scope":
          self = .scope
        case "Surface",
             "material",
             "Material":
          self = .material
        case "Mesh",
             "EditMesh":
          self = .mesh
        default:
          return nil
      }
    }

    /// the color of the icon in the swift console, the same color the highlighting gives the word that makes it
    var tint: PlatformColor
    {
      switch self
      {
        case .cube:
          Synthwave.pink
        case .uvSphere,
             .icoSphere:
          Synthwave.cyan
        case .cylinder:
          Synthwave.violet
        case .cone:
          Synthwave.orange
        case .torus:
          Synthwave.magenta
        case .plane,
             .circle,
             .grid,
             .mesh:
          Synthwave.mint
        case .pointLight,
             .sunLight,
             .spotLight,
             .areaLight,
             .tubeLight,
             .domeLight:
          Synthwave.gold
        case .camera:
          Synthwave.green
        case .empty,
             .scope:
          Synthwave.lavender
        case .material:
          Synthwave.coral
      }
    }

    var shape: Outline
    {
      Outline(icon: self)
    }

    /// strokes the icon into a top down rect of a native view
    func draw(in rect: CGRect,
              color: PlatformColor,
              width: CGFloat = 1)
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
      /// draws the icon into an image for menu items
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
      /// draws the icon into an image for menu items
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

    /// the outline of an icon, which SwiftCrossUI views and native views both stroke
    struct Outline: Shape
    {
      let icon: PrimIcon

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

        /// squashes a circle into an ellipse, or the part of one from start to end going clockwise on screen
        func ellipse(_ x: Double,
                     _ y: Double,
                     _ rx: Double,
                     _ ry: Double,
                     from start: Double = 0,
                     to end: Double = 2 * .pi) -> Path
        {
          let squash = AffineTransform(linearTransform: SIMD4(rx * side,
                                                              0,
                                                              0,
                                                              ry * side),
                                       translation: p(x, y))
          let unit = end - start >= 2 * .pi
            ? Path().addCircle(center: .zero, radius: 1)
            : Path().move(to: SIMD2(cos(start), sin(start)))
            .addArc(center: .zero,
                    radius: 1,
                    startAngle: start,
                    endAngle: end,
                    clockwise: true)
          return Path().addSubpath(unit.applyTransform(squash))
        }

        func rays(_ x: Double,
                  _ y: Double,
                  inner: Double,
                  outer: Double,
                  count: Int) -> Path
        {
          (0 ..< count).reduce(Path())
          { path, k in
            let a = Double(k) * 2 * .pi / Double(count)
            return path
              .move(to: p(x + inner * cos(a), y + inner * sin(a)))
              .addLine(to: p(x + outer * cos(a), y + outer * sin(a)))
          }
        }

        func corner(_ k: Int,
                    _ r: Double) -> (Double, Double)
        {
          let a = (Double(k) * 60 - 90) * .pi / 180
          return (0.5 + r * cos(a), 0.5 + r * sin(a))
        }

        switch icon
        {
          case .plane:
            return lines([
              (0.06, 0.72),
              (0.32, 0.28),
              (0.94, 0.28),
              (0.68, 0.72),
            ], closed: true)
          case .cube:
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
          case .circle:
            return ring(0.5, 0.5, 0.42)
          case .uvSphere:
            return ring(0.5, 0.5, 0.44)
              .addSubpath(ellipse(0.5, 0.5, 0.44, 0.15))
              .addSubpath(ellipse(0.5, 0.5, 0.17, 0.44))
          case .icoSphere:
            let hexagon = (0 ..< 6).map { corner($0, 0.46) }
            return lines(hexagon, closed: true)
              .addSubpath(lines([
                corner(1, 0.46),
                corner(3, 0.46),
                corner(5, 0.46),
              ], closed: true))
          case .cylinder:
            return ellipse(0.5, 0.22, 0.36, 0.13)
              .addSubpath(lines([
                (0.14, 0.22),
                (0.14, 0.78),
              ]))
              .addSubpath(lines([
                (0.86, 0.22),
                (0.86, 0.78),
              ]))
              .addSubpath(ellipse(0.5, 0.78, 0.36, 0.13, from: 0, to: .pi))
          case .cone:
            return lines([
              (0.14, 0.76),
              (0.5, 0.06),
              (0.86, 0.76),
            ])
            .addSubpath(ellipse(0.5, 0.76, 0.36, 0.13))
          case .torus:
            return ellipse(0.5, 0.5, 0.46, 0.3)
              .addSubpath(ellipse(0.5, 0.47, 0.17, 0.08))
          case .grid:
            return lines([
              (0.08, 0.08),
              (0.92, 0.08),
              (0.92, 0.92),
              (0.08, 0.92),
            ], closed: true)
              .addSubpath(lines([
                (0.36, 0.08),
                (0.36, 0.92),
              ]))
              .addSubpath(lines([
                (0.64, 0.08),
                (0.64, 0.92),
              ]))
              .addSubpath(lines([
                (0.08, 0.36),
                (0.92, 0.36),
              ]))
              .addSubpath(lines([
                (0.08, 0.64),
                (0.92, 0.64),
              ]))
          case .pointLight:
            return ring(0.5, 0.38, 0.28)
              .addSubpath(lines([
                (0.38, 0.72),
                (0.62, 0.72),
              ]))
              .addSubpath(lines([
                (0.41, 0.86),
                (0.59, 0.86),
              ]))
          case .sunLight:
            return ring(0.5, 0.5, 0.18)
              .addSubpath(rays(0.5, 0.5, inner: 0.3, outer: 0.46, count: 8))
          case .spotLight:
            return ring(0.5, 0.18, 0.11)
              .addSubpath(lines([
                (0.42, 0.27),
                (0.12, 0.9),
              ]))
              .addSubpath(lines([
                (0.58, 0.27),
                (0.88, 0.9),
              ]))
              .addSubpath(ellipse(0.5, 0.9, 0.38, 0.06, from: 0, to: .pi))
          case .areaLight:
            return lines([
              (0.14, 0.12),
              (0.86, 0.12),
              (0.86, 0.42),
              (0.14, 0.42),
            ], closed: true)
              .addSubpath(lines([
                (0.26, 0.56),
                (0.18, 0.88),
              ]))
              .addSubpath(lines([
                (0.5, 0.56),
                (0.5, 0.9),
              ]))
              .addSubpath(lines([
                (0.74, 0.56),
                (0.82, 0.88),
              ]))
          case .tubeLight:
            return lines([
              (0.28, 0.36),
              (0.72, 0.36),
            ])
            .addSubpath(lines([
              (0.28, 0.64),
              (0.72, 0.64),
            ]))
            .addSubpath(ellipse(0.28, 0.5, 0.14, 0.14, from: 0.5 * .pi, to: 1.5 * .pi))
            .addSubpath(ellipse(0.72, 0.5, 0.14, 0.14, from: 1.5 * .pi, to: 2.5 * .pi - 0.0001))
          case .domeLight:
            return ellipse(0.5, 0.72, 0.42, 0.56, from: .pi, to: 2 * .pi - 0.0001)
              .addSubpath(lines([
                (0.06, 0.72),
                (0.94, 0.72),
              ]))
              .addSubpath(ellipse(0.5, 0.72, 0.42, 0.1, from: 0, to: .pi))
          case .camera:
            return lines([
              (0.06, 0.3),
              (0.62, 0.3),
              (0.62, 0.72),
              (0.06, 0.72),
            ], closed: true)
              .addSubpath(lines([
                (0.62, 0.51),
                (0.94, 0.3),
                (0.94, 0.72),
              ], closed: true))
          case .empty:
            return lines([
              (0.5, 0.06),
              (0.5, 0.94),
            ])
            .addSubpath(lines([
              corner(1, 0.44),
              corner(4, 0.44),
            ]))
            .addSubpath(lines([
              corner(2, 0.44),
              corner(5, 0.44),
            ]))
          case .scope:
            return lines([
              (0.08, 0.2),
              (0.4, 0.2),
              (0.5, 0.32),
              (0.92, 0.32),
              (0.92, 0.84),
              (0.08, 0.84),
            ],
            closed: true)
          case .mesh:
            return lines([
              (0.5, 0.1),
              (0.92, 0.86),
              (0.08, 0.86),
            ], closed: true)
              .addSubpath(ring(0.5, 0.1, 0.05))
              .addSubpath(ring(0.92, 0.86, 0.05))
              .addSubpath(ring(0.08, 0.86, 0.05))
          case .material:
            return ring(0.5, 0.5, 0.44)
              .addSubpath(ellipse(0.36, 0.34, 0.09, 0.07))
        }
      }
    }
  }
}
