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

extension Kraken
{
  /// The UI's icons, drawn in a unit square as layers of shapes.
  struct IconPart: Shape
  {
    enum Kind
    {
      case videoBody
      case videoLens
      case bulbGlass
      case bulbBase
      case selectBox
      case pointer
      case ring
      case crosshair
      case moveLines
      case moveHeads
      case rotateArc
      case rotateHead
      case scaleSmall
      case scaleCorner
      case scaleLine
      case scaleHead
      case renderHump
      case renderBody
      case renderBands
      case renderFinder
      case renderLight
      case printerTop
      case printerLegs
      case printerSheet
      case sheetMountain
      case sheetSun
      case drop
      case sceneDot
      case sceneRing
      case sceneLens
      case earth
      case continents
      case orbit
      case objectCorners
      case objectSquare
      case materialRing
      case materialQuarters
      case sliderTracks
      case sliderKnobs
      case stackBars
      case nodeWires
      case nodeBoxes
      case shirt
      case hairs
      case meshEdges
      case meshVerts
      case figureHead
      case figureLimbs
    }

    let kind: Kind

    nonisolated func path(in b: Path.Rect) -> Path
    {
      let p = { (x: Double, y: Double) in SIMD2(b.x + x * b.width, b.y + y * b.height) }
      let r =
      { (x: Double, y: Double, w: Double, h: Double) in
        Path.Rect(x: b.x + x * b.width,
                  y: b.y + y * b.height,
                  width: w * b.width,
                  height: h * b.height)
      }

      let s = b.width
      func triangle(_ a: (Double, Double),
                    _ c: (Double, Double),
                    _ d: (Double, Double)) -> Path
      {
        Path().move(to: p(a.0, a.1)).addLine(to: p(c.0, c.1)).addLine(to: p(d.0, d.1)).addLine(to: p(a.0, a.1))
      }

      switch kind
      {
        case .videoBody:
          return rounded(r(0.04, 0.26, 0.62, 0.48), 0.1 * s)
        case .videoLens:
          return triangle((0.7, 0.5), (0.96, 0.26), (0.96, 0.74))
        case .bulbGlass:
          return Path()
            .addCircle(center: p(0.5, 0.38), radius: 0.32 * s)
            .addRectangle(r(0.34, 0.5, 0.32, 0.22))
        case .bulbBase:
          return rounded(r(0.34, 0.76, 0.32, 0.18), 0.06 * s)
        case .selectBox:
          var path = Path()
          for (a, z) in [
            ((0.06, 0.06), (0.94, 0.06)),
            ((0.94, 0.06), (0.94, 0.62)),
            ((0.06, 0.06), (0.06, 0.94)),
            ((0.06, 0.94), (0.52, 0.94)),
          ]
          {
            let steps = 4
            for k in 0 ..< steps
            {
              let t0 = Double(k) / Double(steps)
              let t1 = t0 + 0.55 / Double(steps)
              path = path.move(to: p(a.0 + (z.0 - a.0) * t0, a.1 + (z.1 - a.1) * t0))
                .addLine(to: p(a.0 + (z.0 - a.0) * t1, a.1 + (z.1 - a.1) * t1))
            }
          }

          return path
        case .pointer:
          return Path()
            .move(to: p(0.56, 0.46)).addLine(to: p(0.56, 1.0)).addLine(to: p(0.68, 0.88))
            .addLine(to: p(0.78, 1.0)).addLine(to: p(0.86, 0.94)).addLine(to: p(0.76, 0.84))
            .addLine(to: p(0.92, 0.82)).addLine(to: p(0.56, 0.46))
        case .ring:
          return Path().addCircle(center: p(0.5, 0.5), radius: 0.3 * s)
        case .crosshair:
          return Path()
            .move(to: p(0.5, 0.0)).addLine(to: p(0.5, 0.34)).move(to: p(0.5, 0.66)).addLine(to: p(0.5, 1.0))
            .move(to: p(0.0, 0.5)).addLine(to: p(0.34, 0.5)).move(to: p(0.66, 0.5)).addLine(to: p(1.0, 0.5))
        case .moveLines:
          return Path()
            .move(to: p(0.5, 0.16)).addLine(to: p(0.5, 0.84))
            .move(to: p(0.16, 0.5)).addLine(to: p(0.84, 0.5))
        case .moveHeads:
          return triangle((0.5, 0.0), (0.34, 0.2), (0.66, 0.2))
            .addSubpath(triangle((0.5, 1.0), (0.34, 0.8), (0.66, 0.8)))
            .addSubpath(triangle((0.0, 0.5), (0.2, 0.34), (0.2, 0.66)))
            .addSubpath(triangle((1.0, 0.5), (0.8, 0.34), (0.8, 0.66)))
        case .rotateArc:
          return Path()
            .move(to: p(0.5 + 0.38 * cos(0.35), 0.5 + 0.38 * sin(0.35)))
            .addArc(center: p(0.5, 0.5),
                    radius: 0.38 * s,
                    startAngle: 0.35,
                    endAngle: 1.75 * .pi,
                    clockwise: true)
        case .rotateHead:
          let tip = (0.5 + 0.38 * cos(1.75 * .pi), 0.5 + 0.38 * sin(1.75 * .pi))
          return triangle((tip.0 + 0.2, tip.1 + 0.04), (tip.0 - 0.06, tip.1 - 0.14), (tip.0 - 0.02, tip.1 + 0.18))
        case .scaleSmall:
          return Path().addRectangle(r(0.04, 0.6, 0.36, 0.36))
        case .scaleCorner:
          return Path()
            .move(to: p(0.04, 0.42)).addLine(to: p(0.04, 0.04)).addLine(to: p(0.96, 0.04)).addLine(to: p(0.96, 0.96))
            .addLine(to: p(0.58, 0.96))
        case .scaleLine:
          return Path().move(to: p(0.4, 0.6)).addLine(to: p(0.78, 0.22))
        case .scaleHead:
          return triangle((0.86, 0.14), (0.52, 0.22), (0.78, 0.48))
        case .renderHump:
          return rounded(r(0.22, 0.02, 0.3, 0.24), 0.07 * s)
        case .renderBody:
          return rounded(r(0.04, 0.18, 0.92, 0.78), 0.06 * s)
        case .renderBands:
          return Path().addRectangle(r(0.0, 0.14, 1.0, 0.16)).addRectangle(r(0.0, 0.84, 1.0, 0.16))
        case .renderFinder:
          return Path().addRectangle(r(0.72, 0.3, 0.24, 0.54))
            .move(to: p(0.72, 0.56)).addLine(to: p(0.96, 0.56))
        case .renderLight:
          return Path().addRectangle(r(0.76, 0.02, 0.14, 0.06))
        case .printerTop:
          return rounded(r(0.0, 0.0, 1.0, 0.3), 0.06 * s)
        case .printerLegs:
          return Path().addRectangle(r(0.0, 0.28, 0.14, 0.28)).addRectangle(r(0.86, 0.28, 0.14, 0.28))
        case .printerSheet:
          return Path().addRectangle(r(0.21, 0.36, 0.58, 0.64))
        case .sheetMountain:
          return triangle((0.27, 0.9), (0.44, 0.62), (0.61, 0.9))
            .addSubpath(triangle((0.5, 0.9), (0.62, 0.74), (0.74, 0.9)))
        case .sheetSun:
          return Path().addCircle(center: p(0.64, 0.52), radius: 0.06 * s)
        case .drop:
          return Path()
            .move(to: p(0.3, 0.0))
            .addCubicCurve(control1: p(0.34, 0.24),
                           control2: p(0.58, 0.44),
                           to: p(0.58, 0.72))
            .addArc(center: p(0.3, 0.72),
                    radius: 0.28 * s,
                    startAngle: 0,
                    endAngle: .pi,
                    clockwise: true)
            .addCubicCurve(control1: p(0.02, 0.44),
                           control2: p(0.26, 0.24),
                           to: p(0.3, 0.0))
        case .sceneDot:
          return Path().addCircle(center: p(0.86, 0.14), radius: 0.13 * s)
        case .sceneRing:
          return Path().addCircle(center: p(0.75, 0.73), radius: 0.24 * s)
        case .sceneLens:
          return Path().addCircle(center: p(0.7, 0.71), radius: 0.08 * s)
        case .earth:
          return Path().addCircle(center: p(0.46, 0.54), radius: 0.36 * s)
        case .continents:
          return Path()
            .addSubpath(ellipse(p(0.34, 0.44), 0.1 * s, 0.13 * s))
            .addSubpath(ellipse(p(0.56, 0.7), 0.13 * s, 0.08 * s))
        case .orbit:
          // A ring tilted up to the right, around the globe.
          var path = Path()
          let angle = -0.7
          let steps = 40
          for k in 0 ... steps
          {
            let t = Double(k) / Double(steps) * 2 * .pi
            let x = 0.54 * cos(t)
            let y = 0.2 * sin(t)
            let q = p(0.5 + x * cos(angle) - y * sin(angle), 0.5 + x * sin(angle) + y * cos(angle))
            path = k == 0 ? path.move(to: q) : path.addLine(to: q)
          }

          return path
        case .objectCorners:
          var path = Path()
          for (x, y, dx, dy) in [
            (0.04, 0.06, 1.0, 1.0),
            (0.96, 0.06, -1.0, 1.0),
            (0.04, 0.94, 1.0, -1.0),
            (0.96, 0.94, -1.0, -1.0),
          ]
          {
            path = path.move(to: p(x, y + dy * 0.26)).addLine(to: p(x, y)).addLine(to: p(x + dx * 0.26, y))
          }

          return path
        case .objectSquare:
          return Path().addRectangle(r(0.22, 0.28, 0.56, 0.5))
        case .sliderTracks:
          return [0.2, 0.5, 0.8].reduce(Path()) { path, y in path.move(to: p(0.06, y)).addLine(to: p(0.94, y)) }
        case .sliderKnobs:
          return [
            (0.68, 0.2),
            (0.3, 0.5),
            (0.58, 0.8),
          ].reduce(Path())
          { path, knob in
            path.addCircle(center: p(knob.0, knob.1), radius: 0.13 * s)
          }
        case .stackBars:
          return [
            (0.10, 0.14, 0.80),
            (0.10, 0.42, 0.62),
            (0.10, 0.70, 0.44),
          ].reduce(Path())
          { path, bar in
            path.addRectangle(r(bar.0,
                                bar.1,
                                bar.2,
                                0.16))
          }
        case .nodeWires:
          // Two boxes that both lead into a third.
          return Path()
            .move(to: p(0.3, 0.24))
            .addLine(to: p(0.7, 0.5))
            .addLine(to: p(0.3, 0.76))
        case .nodeBoxes:
          return Path()
            .addRectangle(r(0.06, 0.1, 0.34, 0.28))
            .addRectangle(r(0.06, 0.62, 0.34, 0.28))
            .addRectangle(r(0.6, 0.36, 0.34, 0.28))
        case .shirt:
          // A shirt laid flat, with its sleeves out and a dip for the neck.
          return Path()
            .move(to: p(0.34, 0.1))
            .addLine(to: p(0.42, 0.2))
            .addLine(to: p(0.58, 0.2))
            .addLine(to: p(0.66, 0.1))
            .addLine(to: p(0.96, 0.32))
            .addLine(to: p(0.84, 0.5))
            .addLine(to: p(0.74, 0.44))
            .addLine(to: p(0.74, 0.9))
            .addLine(to: p(0.26, 0.9))
            .addLine(to: p(0.26, 0.44))
            .addLine(to: p(0.16, 0.5))
            .addLine(to: p(0.04, 0.32))
            .addLine(to: p(0.34, 0.1))
        case .hairs:
          // Three hairs that bend over to the same side.
          return [0.0, 0.26, 0.52].reduce(Path())
          { path, x in
            path
              .move(to: p(0.1 + x, 0.9))
              .addQuadCurve(control: p(0.06 + x, 0.3), to: p(0.42 + x, 0.12))
          }
        case .meshEdges:
          // A triangle with a line from its top to the middle of its base.
          return Path()
            .move(to: p(0.5, 0.1))
            .addLine(to: p(0.1, 0.86))
            .addLine(to: p(0.9, 0.86))
            .addLine(to: p(0.5, 0.1))
            .move(to: p(0.5, 0.1))
            .addLine(to: p(0.5, 0.86))
        case .meshVerts:
          return [
            (0.5, 0.1),
            (0.1, 0.86),
            (0.9, 0.86),
            (0.5, 0.86),
          ].reduce(Path())
          { path, corner in
            path.addCircle(center: p(corner.0, corner.1), radius: 0.1 * s)
          }
        case .figureHead:
          return Path().addCircle(center: p(0.58, 0.14), radius: 0.11 * s)
        case .figureLimbs:
          // A figure mid stride, with its body leaning forward and one arm and one leg swung back.
          return Path()
            .move(to: p(0.54, 0.32))
            .addLine(to: p(0.44, 0.6))
            .move(to: p(0.26, 0.42))
            .addLine(to: p(0.38, 0.32))
            .addLine(to: p(0.54, 0.32))
            .addLine(to: p(0.66, 0.48))
            .addLine(to: p(0.84, 0.46))
            .move(to: p(0.44, 0.6))
            .addLine(to: p(0.62, 0.72))
            .addLine(to: p(0.6, 0.92))
            .move(to: p(0.44, 0.6))
            .addLine(to: p(0.32, 0.78))
            .addLine(to: p(0.14, 0.8))
        case .materialRing:
          return Path().addCircle(center: p(0.5, 0.5), radius: 0.42 * s)
        case .materialQuarters:
          let c = p(0.5, 0.5)
          let radius = 0.42 * s
          return Path()
            .move(to: c).addLine(to: p(0.08, 0.5))
            .addArc(center: c,
                    radius: radius,
                    startAngle: .pi,
                    endAngle: 1.5 * .pi,
                    clockwise: true)
            .addLine(to: c)
            .move(to: c).addLine(to: p(0.92, 0.5))
            .addArc(center: c,
                    radius: radius,
                    startAngle: 0,
                    endAngle: .pi / 2,
                    clockwise: true)
            .addLine(to: c)
      }
    }

    private func rounded(_ rect: Path.Rect,
                         _ k: Double) -> Path
    {
      let (l, t, r, bottom) = (rect.x, rect.y, rect.x + rect.width, rect.y + rect.height)
      return Path()
        .move(to: SIMD2(l + k, t))
        .addLine(to: SIMD2(r - k, t))
        .addQuadCurve(control: SIMD2(r, t), to: SIMD2(r, t + k))
        .addLine(to: SIMD2(r, bottom - k))
        .addQuadCurve(control: SIMD2(r, bottom), to: SIMD2(r - k, bottom))
        .addLine(to: SIMD2(l + k, bottom))
        .addQuadCurve(control: SIMD2(l, bottom), to: SIMD2(l, bottom - k))
        .addLine(to: SIMD2(l, t + k))
        .addQuadCurve(control: SIMD2(l, t), to: SIMD2(l + k, t))
    }

    private func ellipse(_ c: SIMD2<Double>,
                         _ rx: Double,
                         _ ry: Double) -> Path
    {
      let k = 0.5523
      return Path()
        .move(to: SIMD2(c.x, c.y - ry))
        .addCubicCurve(control1: SIMD2(c.x + rx * k, c.y - ry),
                       control2: SIMD2(c.x + rx, c.y - ry * k),
                       to: SIMD2(c.x + rx, c.y))
        .addCubicCurve(control1: SIMD2(c.x + rx, c.y + ry * k),
                       control2: SIMD2(c.x + rx * k, c.y + ry),
                       to: SIMD2(c.x, c.y + ry))
        .addCubicCurve(control1: SIMD2(c.x - rx * k, c.y + ry),
                       control2: SIMD2(c.x - rx, c.y + ry * k),
                       to: SIMD2(c.x - rx, c.y))
        .addCubicCurve(control1: SIMD2(c.x - rx, c.y - ry * k),
                       control2: SIMD2(c.x - rx * k, c.y - ry),
                       to: SIMD2(c.x, c.y - ry))
    }
  }

  /// The icon colors.
  enum IconColor
  {
    static let grey = Color(srgbWhite: 0.753)
    static let greyDim = Color(srgbWhite: 0.569)
    static let world = Color(srgbRed: 0.765, green: 0.4, blue: 0.435)
    static let object = Color(srgbRed: 0.929, green: 0.616, blue: 0.365)
    static let objectDim = Color(srgbRed: 0.655, green: 0.471, blue: 0.322)
    static let data = Color(srgbRed: 0.035, green: 0.69, blue: 0.537)
    static let material = Color(srgbRed: 0.765, green: 0.4, blue: 0.435)
    static let modifier = Color(srgbRed: 0.353, green: 0.557, blue: 0.796)
  }

  /// A properties tab's icon.
  @MainActor
  struct TabIcon: View
  {
    enum Kind
    {
      case render
      case output
      case scene
      case world
      case object
      case modifiers
      case nodes
      case cloth
      case groom
      case camera
      case light
      case mesh
      case animation
      case material
      case properties
    }

    let kind: Kind
    let background: Double
    var size = 14.0

    var body: some View
    {
      let gap = Color(srgbWhite: background)
      let line = StrokeStyle(width: 1.1 * size / 14,
                             cap: .round,
                             join: .round)
      return ZStack
      {
        switch kind
        {
          case .render:
            IconPart(kind: .renderHump).stroke(IconColor.grey, style: line)
            IconPart(kind: .renderBody).fill(gap)
            IconPart(kind: .renderBody).stroke(IconColor.grey, style: line)
            IconPart(kind: .renderBands).fill(IconColor.grey)
            IconPart(kind: .renderFinder).stroke(IconColor.grey, style: line)
            IconPart(kind: .renderLight).fill(IconColor.greyDim)
          case .output:
            IconPart(kind: .printerTop).fill(IconColor.grey)
            IconPart(kind: .printerLegs).fill(IconColor.grey)
            IconPart(kind: .printerSheet).stroke(gap, style: StrokeStyle(width: 1.4))
            IconPart(kind: .printerSheet).fill(IconColor.greyDim)
            IconPart(kind: .sheetMountain).fill(gap)
            IconPart(kind: .sheetSun).fill(gap)
          case .scene:
            IconPart(kind: .drop).fill(IconColor.grey)
            IconPart(kind: .sceneDot).fill(IconColor.grey)
            IconPart(kind: .sceneRing).fill(gap)
            IconPart(kind: .sceneRing).stroke(IconColor.grey, style: line)
            IconPart(kind: .sceneLens).fill(IconColor.grey)
          case .world:
            IconPart(kind: .orbit).stroke(IconColor.world, style: line)
            IconPart(kind: .earth).stroke(gap, style: StrokeStyle(width: 1.6))
            IconPart(kind: .earth).fill(IconColor.world)
            IconPart(kind: .continents).fill(gap)
          case .object:
            IconPart(kind: .objectCorners).stroke(IconColor.objectDim, style: StrokeStyle(width: 1.1))
            IconPart(kind: .objectSquare).fill(IconColor.object)
          case .modifiers:
            IconPart(kind: .stackBars).fill(IconColor.modifier)
          case .nodes:
            IconPart(kind: .nodeWires).stroke(IconColor.modifier, style: line)
            IconPart(kind: .nodeBoxes).fill(IconColor.modifier)
          case .cloth:
            IconPart(kind: .shirt).fill(IconColor.modifier)
          case .groom:
            IconPart(kind: .hairs).stroke(IconColor.modifier, style: StrokeStyle(width: 1.4 * size / 14,
                                                                                 cap: .round,
                                                                                 join: .round))
          case .camera:
            IconPart(kind: .videoBody).fill(IconColor.data)
            IconPart(kind: .videoLens).fill(IconColor.data)
          case .light:
            IconPart(kind: .bulbGlass).fill(IconColor.data)
            IconPart(kind: .bulbBase).fill(IconColor.data)
          case .mesh:
            IconPart(kind: .meshEdges).stroke(IconColor.data, style: line)
            IconPart(kind: .meshVerts).fill(IconColor.data)
          case .animation:
            IconPart(kind: .figureLimbs).stroke(IconColor.data, style: StrokeStyle(width: 1.5 * size / 14,
                                                                                   cap: .round,
                                                                                   join: .round))
            IconPart(kind: .figureHead).fill(IconColor.data)
          case .material:
            IconPart(kind: .materialQuarters).fill(IconColor.material)
            IconPart(kind: .materialRing).stroke(IconColor.material, style: line)
          case .properties:
            IconPart(kind: .sliderTracks).stroke(IconColor.greyDim, style: line)
            IconPart(kind: .sliderKnobs).fill(gap)
            IconPart(kind: .sliderKnobs).stroke(IconColor.grey, style: line)
        }
      }
      .frame(width: size, height: size)
    }
  }

  /// The viewport's tool icons, all the same size.
  @MainActor
  struct ToolIcon: View
  {
    let tool: Layout.Tool

    var body: some View
    {
      let ink = Color(srgbWhite: 0.92)
      let line = StrokeStyle(width: 1.3, cap: .round, join: .round)
      return ZStack
      {
        switch tool
        {
          case .select:
            IconPart(kind: .selectBox).stroke(ink, style: line)
            IconPart(kind: .pointer).fill(ink)
          case .cursor:
            IconPart(kind: .ring).stroke(Color(srgbRed: 1, green: 0.3, blue: 0.3),
                                         style: StrokeStyle(width: 1.6))
            IconPart(kind: .crosshair).stroke(ink, style: line)
          case .move:
            IconPart(kind: .moveLines).stroke(ink, style: line)
            IconPart(kind: .moveHeads).fill(ink)
          case .rotate:
            IconPart(kind: .rotateArc).stroke(ink, style: StrokeStyle(width: 1.6, cap: .round))
            IconPart(kind: .rotateHead).fill(ink)
          case .scale:
            IconPart(kind: .scaleCorner).stroke(ink, style: line)
            IconPart(kind: .scaleSmall).fill(ink)
            IconPart(kind: .scaleLine).stroke(ink, style: line)
            IconPart(kind: .scaleHead).fill(ink)
          case .transform:
            IconPart(kind: .ring).stroke(ink, style: line)
            IconPart(kind: .moveLines).stroke(ink, style: line)
            IconPart(kind: .moveHeads).fill(ink)
        }
      }
      .frame(width: Double(Self.size), height: Double(Self.size))
    }

    static let size = Lib.FormFactor.isTouch ? 20 : 16
  }

  /// The toolbar down the viewport's left side. While posing or grooming, the tools for that follow under the layout
  /// tools.
  @MainActor
  struct LayoutToolbar: View
  {
    @State private var posing: PoseSession
    /// Watched so that the tools follow what is being worked on and which brush is picked.
    @State private var rigging: RigSession
    @State private var groom: Groom.Session
    @State private var painting: TexturePainting
    let layout: Layout
    /// The height of the viewport. A toolbar taller than it scrolls.
    let room: Double

    init(layout: Layout,
         room: Double = .infinity)
    {
      self.layout = layout
      self.room = room
      _posing = State(wrappedValue: layout.posing)
      _rigging = State(wrappedValue: layout.posing.rigging)
      _groom = State(wrappedValue: layout.groom)
      _painting = State(wrappedValue: layout.painting)
    }

    var body: some View
    {
      if layout.showsToolbar
      {
        let groups = Self.groups(layout, posing)
        if Self.height(groups) > room
        {
          PropertiesScroll { column(groups) }
            .frame(width: Self.cell + Self.inset * 2)
        }
        else
        {
          column(groups)
        }
      }
    }

    private func column(_ groups: [[PoseTools.Item]]) -> some View
    {
      VStack(spacing: Int(Self.spacing))
      {
        ForEach(Layout.Tool.allCases, id: \.self)
        { tool in
          ToolIcon(tool: tool)
            .frame(width: Self.cell, height: Self.cell)
            .background(RoundedRectangle(cornerRadius: Lib.FormFactor.isTouch ? 10 : 4)
              .fill(layout.tool == tool
                && !groom.holdsBrush
                && !painting.holdsBrush
                ? Properties.accent
                : Color(srgbWhite: 0.16, opacity: 0.92)))
            .tip(tool.title, tool.help)
            .onTapGesture
            {
              layout.tool = tool
              groom.isPutDown = true
              painting.isPutDown = true
            }
        }
        ForEach(Array(groups.indices), id: \.self)
        { g in
          Spacer().frame(height: Self.gap)
          ForEach(Array(groups[g].indices), id: \.self) { PoseToolCell(groups[g][$0]) }
        }
      }
      .padding(Int(Self.inset))
    }

    /// The brushes or posing tools that show under the layout tools. A touch screen has the posing tools in a bar of
    /// their own.
    static func groups(_ layout: Layout,
                       _ posing: PoseSession) -> [[PoseTools.Item]]
    {
      if layout.groom.running { return layout.groom.tools }
      if layout.tab == .painting { return layout.painting.tools }
      guard !Lib.FormFactor.isTouch, layout.tab == .animation, posing.isActive else { return [] }

      return PoseTools(posing: posing).groups
    }

    /// How tall the toolbar is with these tools under its own, and the space around it.
    static func height(_ groups: [[PoseTools.Item]]) -> Double
    {
      let cells = Layout.Tool.allCases.count + groups.reduce(0) { $0 + $1.count }
      return Double(cells) * (cell + spacing) - spacing
        + Double(groups.count) * (gap + spacing)
        + inset * 2
    }

    /// The side length of a tool's square.
    static let cell = Lib.FormFactor.isTouch ? 38.0 : 28.0
    static let inset = 8.0
    static let spacing = 2.0
    /// The space that sets each group of tools apart.
    static let gap = 6.0
  }
}
