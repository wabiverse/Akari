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

#if canImport(CoreText)
  import CoreText
#endif

extension Kraken
{
  /// The outlines of words in a font, laid out ready to be made solid.
  struct TextOutline
  {
    typealias Point = SIMD2<Float>

    enum Side: String, CaseIterable
    {
      case center = "Center"
      case left = "Left"
      case right = "Right"
    }

    /// One closed line around ink or around a hole in it.
    private(set) var contours: [[Point]] = []

    /// The font families on this machine.
    static let families: [String] =
    {
      #if canImport(CoreText)
        let names = CTFontManagerCopyAvailableFontFamilyNames() as? [String] ?? []
        return names.filter { !$0.hasPrefix(".") }.sorted()
      #else
        return []
      #endif
    }()

    /// Lays out lines of words with capitals about as tall as `size`.
    init(_ words: String,
         family: String,
         isBold: Bool,
         size: Float,
         spacing: Float,
         side: Side)
    {
      #if canImport(CoreText)
        // curves are cut finer when the font is drawn large, so it is laid out large and scaled down
        let scale = 100.0
        var font = CTFontCreateWithName(family as CFString, scale, nil)
        if isBold,
           let bold = CTFontCreateCopyWithSymbolicTraits(font,
                                                         scale,
                                                         nil,
                                                         .boldTrait,
                                                         .boldTrait)
        {
          font = bold
        }
        let unit = size / max(Float(CTFontGetCapHeight(font)), 1)

        for (row, line) in words.components(separatedBy: "\n").enumerated()
        {
          let drop = Point(0, Float(row) * Float(scale) * 1.15)
          contours += Self.line(line,
                                font,
                                spacing: Double(spacing) * scale,
                                side: side)
            .map
            { contour in
              contour.map { ($0 - drop) * unit }
            }
        }
      #endif
    }
  }
}

#if canImport(CoreText)
  private extension Kraken.TextOutline
  {
    static func line(_ words: String,
                     _ font: CTFont,
                     spacing: Double,
                     side: Side) -> [[Point]]
    {
      let attributes: [CFString: Any] = [
        kCTFontAttributeName: font,
        kCTKernAttributeName: spacing,
      ]
      guard let styled = CFAttributedStringCreate(nil, words as CFString, attributes as CFDictionary)
      else { return [] }

      let laid = CTLineCreateWithAttributedString(styled)
      let width = Float(CTLineGetTypographicBounds(laid,
                                                   nil,
                                                   nil,
                                                   nil) - spacing)
      let shift: Float = switch side
      {
        case .center: -width / 2
        case .left: 0
        case .right: -width
      }

      var out: [[Point]] = []
      for run in CTLineGetGlyphRuns(laid) as? [CTRun] ?? []
      {
        let count = CTRunGetGlyphCount(run)
        var glyphs = [CGGlyph](repeating: 0, count: count)
        var places = [CGPoint](repeating: .zero, count: count)
        CTRunGetGlyphs(run, CFRange(), &glyphs)
        CTRunGetPositions(run, CFRange(), &places)

        let drawn = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName]
        let used = drawn.map { $0 as! CTFont } ?? font
        for (glyph, place) in zip(glyphs, places)
        {
          guard let path = CTFontCreatePathForGlyph(used, glyph, nil) else { continue }

          let at = Point(Float(place.x) + shift, Float(place.y))
          out += flattened(path).map { $0.map { $0 + at } }
        }
      }
      return out
    }

    /// A glyph's curves as straight pieces, without points that lie on top of each other.
    static func flattened(_ path: CGPath) -> [[Point]]
    {
      let steps = 8
      var out: [[Point]] = []
      var current: [Point] = []

      func close()
      {
        if let first = current.first, let last = current.last, Self.length(first - last) < 1e-3
        {
          current.removeLast()
        }
        if current.count > 2 { out.append(current) }
        current = []
      }

      func add(_ point: Point)
      {
        if let last = current.last, Self.length(point - last) < 1e-3 { return }

        current.append(point)
      }

      path.applyWithBlock
      { element in
        let points = element.pointee.points
        func point(_ i: Int) -> Point
        {
          Point(Float(points[i].x), Float(points[i].y))
        }

        switch element.pointee.type
        {
          case .moveToPoint:
            close()
            add(point(0))
          case .addLineToPoint:
            add(point(0))
          case .addQuadCurveToPoint:
            let from = current.last ?? point(0)
            for step in 1 ... steps
            {
              let t = Float(step) / Float(steps)
              let s = 1 - t
              let start: Point = from * (s * s)
              let bend: Point = point(0) * (2 * s * t)
              let end: Point = point(1) * (t * t)
              add(start + bend + end)
            }
          case .addCurveToPoint:
            let from = current.last ?? point(0)
            for step in 1 ... steps
            {
              let t = Float(step) / Float(steps)
              let s = 1 - t
              let start: Point = from * (s * s * s)
              let first: Point = point(0) * (3 * s * s * t)
              let second: Point = point(1) * (3 * s * t * t)
              let end: Point = point(2) * (t * t * t)
              add(start + first + second + end)
            }
          case .closeSubpath:
            close()
          @unknown default:
            break
        }
      }
      close()
      return out
    }
  }
#endif

// MARK: solid letters

extension Kraken.TextOutline
{
  /// A line around ink with the holes that are cut out of it. The ink runs counterclockwise and the holes clockwise.
  private struct Island
  {
    var ink: [Point]
    var holes: [[Point]] = []
  }

  /// Letters as thick as `depth`, their edges cut back by `bevel`, standing on the line they are written on.
  func solid(depth: Float,
             bevel: Float) -> Kraken.Nodes.Shape
  {
    var points: [SIMD3<Float>] = []
    var counts: [Int32] = []
    var indices: [Int32] = []

    func face(_ corners: [Int])
    {
      counts.append(Int32(corners.count))
      indices += corners.map(Int32.init)
    }

    let half = max(depth, 0) / 2
    let cut = min(max(bevel, 0), half)
    for island in islands()
    {
      var rims: [(front: Int, back: Int, count: Int)] = []
      let outline = [island.ink] + island.holes
      let front = Self.cutBack(outline, by: cut)
      for (contour, inner) in zip(outline, front.lines)
      {
        // four rings go around each line: the front edge, the two sides and the back edge
        let base = points.count
        points += inner.map { SIMD3($0, half) }
        points += contour.map { SIMD3($0, half - cut) }
        points += contour.map { SIMD3($0, cut - half) }
        points += inner.map { SIMD3($0, -half) }

        let count = contour.count
        for ring in 0 ..< 3 where half > 0
        {
          for i in 0 ..< count
          {
            let next = (i + 1) % count
            let near = base + ring * count
            face([
              near + i,
              near + count + i,
              near + count + next,
              near + next,
            ])
          }
        }
        rims.append((base, base + count * 3, count))
      }

      for corners in front.faces
      {
        func index(_ corner: (line: Int, point: Int),
                   isFront: Bool) -> Int
        {
          (isFront ? rims[corner.line].front : rims[corner.line].back) + corner.point
        }

        face(corners.map { index($0, isFront: true) })
        if half > 0 { face(corners.reversed().map { index($0, isFront: false) }) }
      }
    }
    return Kraken.Nodes.Shape(points: points,
                              counts: counts,
                              indices: indices)
  }

  /// Sorts the lines into ink and holes by how many others each one lies in.
  private func islands() -> [Island]
  {
    let depths = contours.enumerated().map
    { i, contour in
      contours.enumerated().count(where: { $0.offset != i && Self.holds($0.element, contour[0]) })
    }

    var out: [Island] = []
    var owners: [Int: Int] = [:]
    for (i, contour) in contours.enumerated() where depths[i].isMultiple(of: 2)
    {
      owners[i] = out.count
      out.append(Island(ink: Self.area(contour) > 0 ? contour : contour.reversed()))
    }

    for (i, contour) in contours.enumerated() where !depths[i].isMultiple(of: 2)
    {
      let owner = owners.keys.first { depths[$0] == depths[i] - 1 && Self.holds(contours[$0], contour[0]) }
      guard let owner, let place = owners[owner] else { continue }

      out[place].holes.append(Self.area(contour) < 0 ? contour : contour.reversed())
    }
    return out
  }

  private static func area(_ line: [Point]) -> Float
  {
    line.indices.map { cross(line[$0], line[($0 + 1) % line.count]) }.reduce(0, +) / 2
  }

  private static func length(_ way: Point) -> Float
  {
    (way * way).sum().squareRoot()
  }

  private static func unit(_ way: Point) -> Point
  {
    let length = length(way)
    return length > 0 ? way / length : .zero
  }

  private static func cross(_ a: Point,
                            _ b: Point) -> Float
  {
    a.x * b.y - a.y * b.x
  }

  private static func holds(_ line: [Point],
                            _ point: Point) -> Bool
  {
    var isInside = false
    for (i, a) in line.enumerated()
    {
      let b = line[(i + 1) % line.count]
      guard (a.y > point.y) != (b.y > point.y) else { continue }

      if point.x < (b.x - a.x) * (point.y - a.y) / (b.y - a.y) + a.x { isInside.toggle() }
    }
    return isInside
  }

  /// A line moved into the ink, so that ink shrinks and holes grow. Sharp corners move no more than twice as far.
  private static func inset(_ line: [Point],
                            by distance: Float) -> [Point]
  {
    guard distance > 0 else { return line }

    return line.indices.map
    { i in
      let before = Self.unit(line[i] - line[(i + line.count - 1) % line.count])
      let after = Self.unit(line[(i + 1) % line.count] - line[i])
      let normals = Point(-before.y, before.x) + Point(-after.y, after.x)
      let length = Self.length(normals)
      guard length > 1e-4 else { return line[i] }

      return line[i] + normals / length * (distance * min(2 / length, 2))
    }
  }

  /// A letter's lines cut back as far as they go without crossing themselves, up to `distance`, and the triangles that
  /// fill them. Thin strokes and tight corners hold less of a cut than the rest of the letters.
  private static func cutBack(_ outline: [[Point]],
                              by distance: Float) -> (lines: [[Point]], faces: [[(line: Int, point: Int)]])
  {
    var reach = distance
    for _ in 0 ..< 6 where reach > 0
    {
      let lines = outline.map { inset($0, by: reach) }
      let faces = filled(lines)
      if isSound(lines, faces) { return (lines, faces) }

      reach *= 0.7
    }
    return (outline, filled(outline))
  }

  /// Whether triangles lie side by side without any of them turned over onto another.
  private static func isSound(_ lines: [[Point]],
                              _ faces: [[(line: Int, point: Int)]]) -> Bool
  {
    var signed: Float = 0
    var covered: Float = 0
    for corners in faces
    {
      let size = area(corners.map { lines[$0.line][$0.point] })
      signed += size
      covered += abs(size)
    }
    return covered <= signed * 1.002
  }

  /// Triangles that fill the first line without the holes that the others cut out of it.
  private static func filled(_ lines: [[Point]]) -> [[(line: Int, point: Int)]]
  {
    var loop = lines[0].indices.map { (line: 0, point: $0) }
    func at(_ corner: (line: Int, point: Int)) -> Point
    {
      lines[corner.line][corner.point]
    }

    // each hole is joined to the outside by a cut that is walked both ways, from the hole furthest right to the left
    let holes = lines.indices.dropFirst().sorted
    {
      (lines[$0].map(\.x).max() ?? 0) > (lines[$1].map(\.x).max() ?? 0)
    }
    for hole in holes
    {
      guard let start = lines[hole].indices.max(by: { lines[hole][$0].x < lines[hole][$1].x }) else { continue }

      let from = lines[hole][start]
      let ends = loop.indices.sorted { Self.length(at(loop[$0]) - from) < Self.length(at(loop[$1]) - from) }
      let join = ends.first { isClear(from, at(loop[$0]), loop.map(at), lines[hole]) } ?? ends[0]
      let around = (0 ... lines[hole].count).map { (line: hole, point: (start + $0) % lines[hole].count) }
      loop.insert(contentsOf: around + [loop[join]], at: join + 1)
    }

    // cut in doubles around the first point, since small letters far along a line lose the last digits of a float
    let origin = SIMD2<Double>(lines[0][0])
    var places = loop.map { SIMD2<Double>(at($0)) - origin }
    var out: [[(line: Int, point: Int)]] = []
    while loop.count > 3
    {
      let ear = bestEar(places)
      let count = loop.count
      out.append([
        loop[(ear + count - 1) % count],
        loop[ear],
        loop[(ear + 1) % count],
      ])
      loop.remove(at: ear)
      places.remove(at: ear)
    }
    return out + [loop]
  }

  private static func cross(_ a: SIMD2<Double>,
                            _ b: SIMD2<Double>) -> Double
  {
    a.x * b.y - a.y * b.x
  }

  /// The corner to cut off next: the roundest one that nothing else reaches into. Points that lie on a straight line are
  /// taken first, since they hold no ink and would keep the corners beside them from being cut.
  private static func bestEar(_ loop: [SIMD2<Double>]) -> Int
  {
    let count = loop.count
    var best = (place: 0, score: -Double.infinity)

    for i in loop.indices
    {
      let a = loop[(i + count - 1) % count]
      let b = loop[i]
      let c = loop[(i + 1) % count]
      let twice = cross(b - a, c - b)
      let sides = [
        b - a,
        c - b,
        a - c,
      ].map { ($0 * $0).sum() }
      let longest = max(sides.max() ?? 0, 1e-24)

      // a corner that doesn't turn is only a point along an edge, or the tip of a cut that is walked both ways
      if abs(twice) < longest * 1e-7 { return i }
      guard twice > 0 else { continue }

      let score = twice / longest
      guard score > best.score,
            isOpen(loop,
                   a,
                   b,
                   c,
                   slack: longest * 1e-9) else { continue }

      best = (i, score)
    }
    return best.place
  }

  /// Whether no other point of the loop lies in a corner or on the side that closes it.
  private static func isOpen(_ loop: [SIMD2<Double>],
                             _ a: SIMD2<Double>,
                             _ b: SIMD2<Double>,
                             _ c: SIMD2<Double>,
                             slack: Double) -> Bool
  {
    !loop.contains
    { p in
      guard p != a, p != b, p != c else { return false }

      return cross(b - a, p - a) >= -slack
        && cross(c - b, p - b) >= -slack
        && cross(a - c, p - c) >= -slack
    }
  }

  /// Whether a straight cut runs from one point to another without crossing a line.
  private static func isClear(_ a: Point,
                              _ b: Point,
                              _ lines: [Point]...) -> Bool
  {
    lines.allSatisfy
    { line in
      line.indices.allSatisfy
      { i in
        let c = line[i]
        let d = line[(i + 1) % line.count]
        if c == a
          || d == a
          || c == b
          || d == b
        {
          return true
        }

        let isBeside = (cross(b - a, c - a) > 0) == (cross(b - a, d - a) > 0)
        let isBeyond = (cross(d - c, a - c) > 0) == (cross(d - c, b - c) > 0)
        return isBeside || isBeyond
      }
    }
  }
}
