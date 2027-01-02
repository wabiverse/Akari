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

extension Kraken
{
  /// A mesh's faces as triangles in the world, each with its place on the picture.
  struct PaintSurface
  {
    struct Triangle
    {
      var points: (SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)
      var places: (SIMD2<Float>, SIMD2<Float>, SIMD2<Float>)
      var normal: SIMD3<Float>
      var low: SIMD3<Float>
      var high: SIMD3<Float>
    }

    /// Where the brush touches the mesh.
    struct Spot
    {
      var point: SIMD3<Float>
      var normal: SIMD3<Float>
      var place: SIMD2<Float>
    }

    let triangles: [Triangle]

    init(_ map: UVMap,
         _ points: [SIMD3<Float>],
         in world: Akari.Math.Double4x4)
    {
      let placed = points.map
      { p in
        let q = world * SIMD4(SIMD3<Double>(p), 1)
        return SIMD3<Float>(Float(q.x), Float(q.y), Float(q.z))
      }

      var triangles: [Triangle] = []
      for (f, face) in map.faces.enumerated() where face.count > 2
      {
        let corner = map.starts[f]
        let a = placed[face[0]]
        for k in 1 ..< face.count - 1
        {
          let b = placed[face[k]]
          let c = placed[face[k + 1]]
          let normal = Akari.Math.cross(b - a, c - a)
          triangles.append(Triangle(points: (a, b, c),
                                    places: (map.places[corner], map.places[corner + k], map.places[corner + k + 1]),
                                    normal: UVProjection.unit(normal, or: SIMD3(0, 1, 0)),
                                    low: Akari.Math.min(a, Akari.Math.min(b, c)),
                                    high: Akari.Math.max(a, Akari.Math.max(b, c))))
        }
      }
      self.triangles = triangles
    }

    /// Runs `body` over the triangles in blocks at once, and returns what each block gave.
    private func search<Found: Sendable>(_ body: @Sendable (Range<Int>) -> Found?) -> [Found]
    {
      let block = 4096
      var found = [Found?](repeating: nil, count: (triangles.count + block - 1) / block)
      found.withUnsafeMutableBufferPointer
      { found in
        nonisolated(unsafe) let found = found
        DispatchQueue.concurrentPerform(iterations: found.count)
        { b in
          found[b] = body(b * block ..< min((b + 1) * block, triangles.count))
        }
      }
      return found.compactMap(\.self)
    }

    /// Returns where a ray first meets the mesh.
    func hit(from origin: SIMD3<Float>,
             along direction: SIMD3<Float>) -> Spot?
    {
      search { nearest(in: $0, origin, direction) }.min { $0.distance < $1.distance }.map(\.spot)
    }

    private func nearest(in range: Range<Int>,
                         _ origin: SIMD3<Float>,
                         _ direction: SIMD3<Float>) -> (distance: Float, spot: Spot)?
    {
      var best: (distance: Float, triangle: Int, u: Float, v: Float)?
      for i in range
      {
        let (a, b, c) = triangles[i].points
        let p = Akari.Math.cross(direction, c - a)
        let determinant = Akari.Math.dot(b - a, p)
        guard abs(determinant) > 1e-14 else { continue }

        let from = origin - a
        let u = Akari.Math.dot(from, p) / determinant
        guard u >= 0, u <= 1 else { continue }

        let q = Akari.Math.cross(from, b - a)
        let v = Akari.Math.dot(direction, q) / determinant
        guard v >= 0, u + v <= 1 else { continue }

        let distance = Akari.Math.dot(c - a, q) / determinant
        if distance > 1e-6, distance < best?.distance ?? .infinity { best = (distance, i, u, v) }
      }

      return best.map
      { best in
        let triangle = triangles[best.triangle]
        let w = 1 - best.u - best.v
        let place = triangle.places.0 * w + triangle.places.1 * best.u + triangle.places.2 * best.v
        return (best.distance, Spot(point: origin + direction * best.distance,
                                    normal: triangle.normal,
                                    place: place))
      }
    }

    /// The triangles that a ball touches and that face the same way as `normal`.
    func near(_ point: SIMD3<Float>,
              within radius: Float,
              facing normal: SIMD3<Float>) -> [Int]
    {
      search
      { range in
        let found = range.filter
        { i in
          let triangle = triangles[i]
          let nearest = point.clamped(lowerBound: triangle.low, upperBound: triangle.high)
          return Akari.Math.distanceSquared(nearest, point) < radius * radius
            && Akari.Math.dot(triangle.normal, normal) > 0.05
        }
        return found.isEmpty ? nil : found
      }
      .flatMap(\.self)
    }

    /// Visits the texels of a picture that a triangle covers, and the ones no further than `bleed` from it. The visit
    /// gets each texel's number, the point of the mesh it lies on, and whether it is inside the triangle.
    func visit(_ i: Int,
               _ width: Int,
               _ height: Int,
               bleed: Float,
               _ body: (Int, SIMD3<Float>, Bool) -> Void)
    {
      let triangle = triangles[i]
      let size = SIMD2(Float(width), Float(height))
      func texel(_ place: SIMD2<Float>) -> SIMD2<Float>
      {
        SIMD2(place.x, 1 - place.y) * size
      }

      let a = texel(triangle.places.0)
      let b = texel(triangle.places.1)
      let c = texel(triangle.places.2)
      let ab = b - a
      let ac = c - a
      let double = ab.x * ac.y - ab.y * ac.x
      guard abs(double) > 1e-9 else { return }

      let low = Akari.Math.max(Akari.Math.min(a, Akari.Math.min(b, c)) - bleed, .zero).rounded(.down)
      let high = Akari.Math.min(Akari.Math.max(a, Akari.Math.max(b, c)) + bleed, size - 1).rounded(.up)
      guard all(low .<= high) else { return }

      for y in Int(low.y) ... Int(high.y)
      {
        for x in Int(low.x) ... Int(high.x)
        {
          let p = SIMD2(Float(x), Float(y)) + 0.5 - a
          let u = (p.x * ac.y - p.y * ac.x) / double
          let v = (ab.x * p.y - ab.y * p.x) / double
          let isInside = u >= 0
            && v >= 0
            && u + v <= 1

          // a texel beside the triangle takes the nearest point of it
          var share = SIMD2(u, v)
          if !isInside
          {
            share = Akari.Math.max(share, .zero)
            let sum = share.x + share.y
            if sum > 1 { share /= sum }
            let away = share.x * ab + share.y * ac - p
            guard Akari.Math.length(away) <= bleed else { continue }
          }

          let point = triangle.points.0 * (1 - share.x - share.y)
            + triangle.points.1 * share.x
            + triangle.points.2 * share.y
          body(y * width + x, point, isInside)
        }
      }
    }

    /// Which texels of a picture lie on the mesh.
    func owned(_ width: Int,
               _ height: Int) -> [Bool]
    {
      var owned = [Bool](repeating: false, count: width * height)
      for i in triangles.indices
      {
        visit(i,
              width,
              height,
              bleed: 0) { texel, _, _ in owned[texel] = true }
      }
      return owned
    }
  }

  /// One stroke of paint on a picture, from the press to the release.
  @MainActor
  final class PaintStroke
  {
    typealias Texel = Picture.Texel

    struct Brush
    {
      var tool: PaintTool
      var blend: PaintBlend
      var falloff: SculptFalloff
      var color: SIMD3<Float>
      var strength: Float
    }

    /// A part of a picture, in texels from the top left.
    struct Area: Equatable
    {
      var x: Int
      var y: Int
      var width: Int
      var height: Int

      func union(_ other: Area?) -> Area
      {
        guard let other else { return self }

        let left = min(x, other.x)
        let top = min(y, other.y)
        return Area(x: left,
                    y: top,
                    width: max(x + width, other.x + other.width) - left,
                    height: max(y + height, other.y + other.height) - top)
      }
    }

    let picture: Picture
    let brush: Brush
    /// The picture as it was before the stroke.
    private let before: [Texel]
    /// How much of the brush each texel has had, so that going over a place again in one stroke doesn't add up.
    private var cover: [Float]
    private(set) var touched: Area?

    init(on picture: Picture,
         _ brush: Brush)
    {
      self.picture = picture
      self.brush = brush
      before = Array(picture.texels)
      cover = brush.tool == .draw ? [Float](repeating: 0, count: before.count) : []
    }

    // MARK: on the picture

    /// Puts the brush down on the picture. `reach` is how far it goes, and `step` how far it moved, in parts of the picture.
    func dab(at place: SIMD2<Float>,
             reach: SIMD2<Float>,
             step: SIMD2<Float>) -> Area?
    {
      let size = SIMD2(Float(picture.width), Float(picture.height))
      let middle = SIMD2(place.x, 1 - place.y) * size
      let radius = Akari.Math.max(reach * size, SIMD2(repeating: 0.5))
      let low = Akari.Math.max((middle - radius).rounded(.down), .zero)
      let high = Akari.Math.min((middle + radius).rounded(.up), size - 1)
      guard all(low .<= high) else { return nil }

      let area = Area(x: Int(low.x),
                      y: Int(low.y),
                      width: Int(high.x - low.x) + 1,
                      height: Int(high.y - low.y) + 1)
      var weights = [Float](repeating: 0, count: area.width * area.height)
      for y in 0 ..< area.height
      {
        for x in 0 ..< area.width
        {
          let p = SIMD2(Float(area.x + x), Float(area.y + y)) + 0.5
          weights[y * area.width + x] = brush.falloff(Akari.Math.length((p - middle) / radius)) * brush.strength
        }
      }
      paint(area, weights, step: step)
      return area
    }

    // MARK: on the mesh

    /// Puts the brush down on the mesh, over every texel within `radius` of the spot.
    func dab(at spot: PaintSurface.Spot,
             radius: Float,
             step: SIMD2<Float>,
             on surface: PaintSurface,
             owned: [Bool]) -> Area?
    {
      let near = surface.near(spot.point,
                              within: radius,
                              facing: spot.normal)
      guard !near.isEmpty else { return nil }

      let width = picture.width
      var found: [(texel: Int, weight: Float)] = []
      var low = SIMD2(Int.max, Int.max)
      var high = SIMD2(-1, -1)
      for i in near
      {
        surface.visit(i,
                      width,
                      picture.height,
                      bleed: 2)
        { texel, point, isInside in
          // paint runs a little past the edge of the uvs, but never onto the texels of another face
          guard isInside || !owned[texel] else { return }

          let weight = brush.falloff(Akari.Math.distance(point, spot.point) / radius) * brush.strength
          guard weight > 0 else { return }

          found.append((texel, weight))
          let at = SIMD2(texel % width, texel / width)
          low = SIMD2(min(low.x, at.x), min(low.y, at.y))
          high = SIMD2(max(high.x, at.x), max(high.y, at.y))
        }
      }
      guard !found.isEmpty else { return nil }

      let area = Area(x: low.x,
                      y: low.y,
                      width: high.x - low.x + 1,
                      height: high.y - low.y + 1)
      var weights = [Float](repeating: 0, count: area.width * area.height)
      for (texel, weight) in found
      {
        let i = (texel / width - area.y) * area.width + texel % width - area.x
        weights[i] = max(weights[i], weight)
      }
      paint(area, weights, step: step)
      return area
    }

    // MARK: paint

    private func paint(_ area: Area,
                       _ weights: [Float],
                       step: SIMD2<Float>)
    {
      touched = area.union(touched)
      switch brush.tool
      {
        case .draw: draw(area, weights)
        case .soften: soften(area, weights)
        case .smear: smear(area, weights, by: step)
        case .fill: break
      }
      picture.changed()
    }

    private func draw(_ area: Area,
                      _ weights: [Float])
    {
      let brush = brush
      let width = picture.width
      let texels = picture.texels
      cover.withUnsafeMutableBufferPointer
      { cover in
        nonisolated(unsafe) let cover = cover
        nonisolated(unsafe) let texels = texels
        let before = before
        Kraken.concurrently(area.height)
        { y in
          for x in 0 ..< area.width
          {
            let weight = weights[y * area.width + x]
            let i = (area.y + y) * width + area.x + x
            guard weight > cover[i] else { continue }

            cover[i] = weight
            let under = SIMD4<Float>(before[i]) / 255
            texels[i] = Self.texel(brush.blend(under, brush.color, weight))
          }
        }
      }
    }

    /// Evens each texel out with the ones around it.
    private func soften(_ area: Area,
                        _ weights: [Float])
    {
      let old = copy(area)
      for y in 0 ..< area.height
      {
        for x in 0 ..< area.width where weights[y * area.width + x] > 0
        {
          var sum = SIMD4<Float>.zero
          for dy in -2 ... 2
          {
            for dx in -2 ... 2
            {
              let row = min(max(y + dy, 0), area.height - 1)
              let column = min(max(x + dx, 0), area.width - 1)
              sum += old[row * area.width + column]
            }
          }
          blend(area,
                x,
                y,
                old[y * area.width + x],
                sum / 25,
                weights[y * area.width + x])
        }
      }
    }

    /// Drags the paint along with the brush.
    private func smear(_ area: Area,
                       _ weights: [Float],
                       by step: SIMD2<Float>)
    {
      // a step over a seam lands somewhere else on the picture
      guard Akari.Math.length(step) < 0.2 else { return }

      let old = copy(area)
      let dx = Int((step.x * Float(picture.width)).rounded())
      let dy = Int((-step.y * Float(picture.height)).rounded())
      guard dx != 0 || dy != 0 else { return }

      for y in 0 ..< area.height
      {
        for x in 0 ..< area.width where weights[y * area.width + x] > 0
        {
          let row = min(max(y - dy, 0), area.height - 1)
          let column = min(max(x - dx, 0), area.width - 1)
          blend(area,
                x,
                y,
                old[y * area.width + x],
                old[row * area.width + column],
                weights[y * area.width + x])
        }
      }
    }

    private func copy(_ area: Area) -> [SIMD4<Float>]
    {
      var out: [SIMD4<Float>] = []
      out.reserveCapacity(area.width * area.height)
      for y in area.y ..< area.y + area.height
      {
        for x in area.x ..< area.x + area.width
        {
          out.append(SIMD4<Float>(picture.texels[y * picture.width + x]) / 255)
        }
      }
      return out
    }

    private func blend(_ area: Area,
                       _ x: Int,
                       _ y: Int,
                       _ from: SIMD4<Float>,
                       _ to: SIMD4<Float>,
                       _ weight: Float)
    {
      picture.texels[(area.y + y) * picture.width + area.x + x] = Self.texel(from + (to - from) * weight)
    }

    private nonisolated static func texel(_ color: SIMD4<Float>) -> Texel
    {
      Texel((color * 255).rounded(.toNearestOrAwayFromZero).clamped(lowerBound: .zero,
                                                                    upperBound: SIMD4(repeating: 255)))
    }

    /// Fills the picture, or only the patch of like color that `place` is in.
    func fill(from place: SIMD2<Float>?,
              threshold: Float = 0.1)
    {
      let all = Area(x: 0,
                     y: 0,
                     width: picture.width,
                     height: picture.height)
      let chosen = place.flatMap { patch(around: $0, threshold) }
      for i in picture.texels.indices where chosen?[i] ?? true
      {
        let under = SIMD4<Float>(before[i]) / 255
        picture.texels[i] = Self.texel(brush.blend(under, brush.color, brush.strength))
      }
      touched = all
      picture.changed()
    }

    private func patch(around place: SIMD2<Float>,
                       _ threshold: Float) -> [Bool]?
    {
      let x = Int((place.x * Float(picture.width)).rounded(.down))
      let y = Int(((1 - place.y) * Float(picture.height)).rounded(.down))
      guard x >= 0, y >= 0, x < picture.width, y < picture.height else { return nil }

      let start = y * picture.width + x
      let color = SIMD4<Float>(before[start]) / 255
      var found = [Bool](repeating: false, count: before.count)
      var left = [start]
      found[start] = true
      while let i = left.popLast()
      {
        let column = i % picture.width
        for (next, isThere) in [
          (i - 1, column > 0),
          (i + 1, column < picture.width - 1),
          (i - picture.width, i >= picture.width),
          (i + picture.width, i + picture.width < before.count),
        ] where isThere && !found[next]
        {
          let away = SIMD4<Float>(before[next]) / 255 - color
          guard max(away.max(), -away.min()) <= threshold else { continue }

          found[next] = true
          left.append(next)
        }
      }
      return found
    }

    // MARK: undo

    /// What the stroke changed, for undo.
    func record() -> PaintRecord?
    {
      guard let touched else { return nil }

      var old: [Texel] = []
      var new: [Texel] = []
      old.reserveCapacity(touched.width * touched.height)
      new.reserveCapacity(touched.width * touched.height)
      for y in touched.y ..< touched.y + touched.height
      {
        let row = y * picture.width + touched.x ..< y * picture.width + touched.x + touched.width
        old += before[row]
        new += picture.texels[row]
      }
      return PaintRecord(picture: picture,
                         area: touched,
                         before: old,
                         after: new)
    }
  }

  /// What a stroke changed on a picture.
  @MainActor
  struct PaintRecord
  {
    let picture: Picture
    let area: PaintStroke.Area
    let before: [Picture.Texel]
    let after: [Picture.Texel]

    func put(back: Bool)
    {
      let from = back ? before : after
      for y in 0 ..< area.height
      {
        for x in 0 ..< area.width
        {
          picture.texels[(area.y + y) * picture.width + area.x + x] = from[y * area.width + x]
        }
      }
      picture.changed()
    }
  }

  /// The brushes that paint on pictures.
  enum PaintTool: String, CaseIterable
  {
    case draw = "Draw"
    case soften = "Soften"
    case smear = "Smear"
    case fill = "Fill"

    var symbol: String
    {
      switch self
      {
        case .draw: "paintbrush.pointed.fill"
        case .soften: "drop.fill"
        case .smear: "hand.point.up.left.fill"
        case .fill: "paintbrush.fill"
      }
    }

    var help: String
    {
      switch self
      {
        case .draw: "Paints with the color"
        case .soften: "Evens colors out where it goes"
        case .smear: "Drags paint along with the pointer"
        case .fill: "Fills the patch of like color under the pointer"
      }
    }
  }

  /// How a brush's color goes over the color that is there.
  enum PaintBlend: String, CaseIterable, CustomStringConvertible
  {
    case mix = "Mix"
    case darken = "Darken"
    case multiply = "Multiply"
    case lighten = "Lighten"
    case add = "Add"
    case subtract = "Subtract"
    case eraseAlpha = "Erase Alpha"
    case addAlpha = "Add Alpha"

    var description: String
    {
      rawValue
    }

    func callAsFunction(_ under: SIMD4<Float>,
                        _ color: SIMD3<Float>,
                        _ weight: Float) -> SIMD4<Float>
    {
      let old = SIMD3(under.x, under.y, under.z)
      let new: SIMD3<Float> = switch self
      {
        case .mix: color
        case .darken: Akari.Math.min(old, color)
        case .multiply: old * color
        case .lighten: Akari.Math.max(old, color)
        case .add: old + color
        case .subtract: old - color
        case .eraseAlpha,
             .addAlpha: old
      }

      let mixed = old + (new - old) * weight
      let alpha = switch self
      {
        case .eraseAlpha: under.w * (1 - weight)
        case .addAlpha: under.w + (1 - under.w) * weight
        // paint over nothing is there from then on
        default: max(under.w, weight)
      }
      return SIMD4(mixed, alpha)
    }
  }
}
