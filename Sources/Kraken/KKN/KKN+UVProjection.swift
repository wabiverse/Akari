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
  /// Ways to lay a mesh out flat.
  enum UVProjection
  {
    typealias Point = SIMD3<Float>
    typealias Place = SIMD2<Float>

    /// Lays out faces that point about the same way together, each group seen straight on.
    static func smart(_ map: UVMap,
                      _ points: [Point],
                      on faces: [Int],
                      angle: Float = 66 * .pi / 180,
                      margin: Float = 0.005) -> UVMap
    {
      var map = map
      let charts = charts(map,
                          points,
                          of: faces,
                          angle: angle)
      for chart in charts
      {
        let along = chart.reduce(Point.zero) { $0 + normal(map.faces[$1], points) * UVMap.area(map.faces[$1], points) }
        flatten(&map,
                points,
                chart,
                along: unit(along, or: normal(map.faces[chart[0]], points)))
      }
      map.pack(charts, margin: margin)
      return map
    }

    /// Projects each face along the axis it faces the most.
    static func cube(_ map: UVMap,
                     _ points: [Point],
                     on faces: [Int]) -> UVMap
    {
      var map = map
      let (low, high) = bounds(map, points, faces)
      let size = max((high - low).max(), 1e-9)
      for f in faces
      {
        let n = normal(map.faces[f], points)
        let k = [
          abs(n.x),
          abs(n.y),
          abs(n.z),
        ]
        let axis = k.firstIndex(of: k.max() ?? 0) ?? 0
        let (u, v) = [
          (2, 1),
          (0, 2),
          (0, 1),
        ][axis]
        for c in map.corners(of: f)
        {
          let p = (points[map.faces[f][c - map.starts[f]]] - low) / size
          map.places[c] = Place(p[u], p[v])
        }
      }
      return map
    }

    /// Wraps the faces around an upright cylinder or a ball in their middle.
    static func round(_ map: UVMap,
                      _ points: [Point],
                      on faces: [Int],
                      isBall: Bool,
                      up: Int = 1) -> UVMap
    {
      var map = map
      let (low, high) = bounds(map, points, faces)
      let middle = (low + high) * 0.5
      let height = max(high[up] - low[up], 1e-9)
      for f in faces
      {
        let corners = map.faces[f].map { points[$0] - middle }
        let places = round(corners,
                           isBall: isBall,
                           up: up,
                           height: height)
        map.places.replaceSubrange(map.corners(of: f), with: places)
      }
      return map
    }

    /// Places the corners of one face around a cylinder or a ball.
    static func round(_ corners: [Point],
                      isBall: Bool,
                      up: Int,
                      height: Float = 2) -> [Place]
    {
      let across = (up + 1) % 3
      let away = (up + 2) % 3
      var around = turns(corners.map { atan2($0[away], $0[across]) })

      // a corner on the axis is at no angle of its own, so it goes in the middle of the others
      let isOnAxis = corners.map { hypot($0[away], $0[across]) < 1e-5 * height }
      if isOnAxis.contains(true), isOnAxis.contains(false)
      {
        let others = turns(zip(corners, isOnAxis).filter { !$1 }.map { atan2($0.0[away], $0.0[across]) })
        let middle = others.reduce(0, +) / Float(others.count)
        var next = others.makeIterator()
        around = isOnAxis.map { $0 ? middle : next.next() ?? middle }
      }

      return zip(corners, around).map
      { p, turn in
        let rise = isBall ? asin(min(max(p[up] / max(Akari.Math.length(p), 1e-9), -1), 1)) / .pi : p[up] / height
        return Place(turn, rise + 0.5)
      }
    }

    /// Angles as shares of a whole turn from 0 to 1. A face over the seam would stretch all the way back, so all of it
    /// stays on the side that it is on.
    static func turns(_ angles: [Float]) -> [Float]
    {
      var turns = angles.map { $0 / (2 * .pi) + 0.5 }
      let widest = turns.max() ?? 0
      for i in turns.indices where widest - turns[i] > 0.5
      {
        turns[i] += 1
      }

      let middle = turns.reduce(0, +) / Float(max(turns.count, 1))
      return middle > 1 ? turns.map { $0 - 1 } : turns
    }

    /// Lays the faces out as `place` sees them, such as the way they look in the viewport.
    static func seen(_ map: UVMap,
                     _ points: [Point],
                     on faces: [Int],
                     _ place: (Point) -> Place) -> UVMap
    {
      var map = map
      for f in faces
      {
        for c in map.corners(of: f)
        {
          map.places[c] = place(points[map.faces[f][c - map.starts[f]]])
        }
      }
      return map
    }

    /// Gives every face the whole picture.
    static func reset(_ map: UVMap,
                      on faces: [Int]) -> UVMap
    {
      var map = map
      for f in faces
      {
        let corners = map.corners(of: f)
        for (i, c) in corners.enumerated()
        {
          if corners.count == 4
          {
            map.places[c] = [
              Place(0, 0),
              Place(1, 0),
              Place(1, 1),
              Place(0, 1),
            ][i]
            continue
          }

          let turn = Float(i) / Float(corners.count) * 2 * .pi
          map.places[c] = 0.5 + 0.5 * Place(cos(turn), sin(turn))
        }
      }
      return map
    }

    // MARK: groups of faces

    /// The faces that hang together across edges that aren't cut.
    static func connected(_ map: UVMap,
                          _ faces: [Int],
                          cut: Set<Edge>) -> [[Int]]
    {
      var owner: [Edge: Int] = [:]
      var groups = Groups(faces.count)
      for (i, f) in faces.enumerated()
      {
        for edge in EditMesh.edges(of: map.faces[f]) where !cut.contains(edge)
        {
          if let other = owner[edge] { groups.join(i, other) } else { owner[edge] = i }
        }
      }
      return groups.lists.map { $0.map { faces[$0] } }
    }

    /// Connected faces that point about the same way.
    static func charts(_ map: UVMap,
                       _ points: [Point],
                       of faces: [Int],
                       angle: Float = 66 * .pi / 180) -> [[Int]]
    {
      facing(faces.map { normal(map.faces[$0], points) },
             faces.map { UVMap.area(map.faces[$0], points) },
             within: cos(angle))
        .flatMap { connected(map, $0.map { faces[$0] }, cut: []) }
    }

    /// Groups normals around the largest faces, where each is within the cosine `limit` of its group's first.
    private static func facing(_ normals: [Point],
                               _ areas: [Float],
                               within limit: Float) -> [[Int]]
    {
      var left = normals.indices.sorted { areas[$0] > areas[$1] }
      var groups: [[Int]] = []
      while let first = left.first
      {
        let axis = normals[first]
        var group: [Int] = []
        var rest: [Int] = []
        for i in left
        {
          if i == first
            || Akari.Math.dot(normals[i], axis) >= limit
          {
            group.append(i)
          }
          else { rest.append(i) }
        }
        groups.append(group)
        left = rest
      }
      return groups
    }

    // MARK: places

    static func normal(_ face: [Int],
                       _ points: [Point]) -> Point
    {
      guard face.count > 2 else { return Point(0, 1, 0) }

      var sum = Point.zero
      let a = points[face[0]]
      for i in 1 ..< face.count - 1
      {
        sum += Akari.Math.cross(points[face[i]] - a, points[face[i + 1]] - a)
      }
      return unit(sum, or: Point(0, 1, 0))
    }

    static func unit(_ v: Point,
                     or other: Point) -> Point
    {
      let length = Akari.Math.length(v)
      return length > 1e-20 ? v / length : other
    }

    /// Two directions across `normal`.
    static func across(_ normal: Point) -> (u: Point, v: Point)
    {
      let up = abs(normal.y) < 0.9 ? Point(0, 1, 0) : Point(0, 0, normal.y > 0 ? -1 : 1)
      let u = unit(Akari.Math.cross(up, normal), or: Point(1, 0, 0))
      return (u, Akari.Math.cross(normal, u))
    }

    private static func flatten(_ map: inout UVMap,
                                _ points: [Point],
                                _ faces: [Int],
                                along normal: Point)
    {
      let (u, v) = across(normal)
      for f in faces
      {
        for c in map.corners(of: f)
        {
          let p = points[map.faces[f][c - map.starts[f]]]
          map.places[c] = Place(Akari.Math.dot(p, u), Akari.Math.dot(p, v))
        }
      }
    }

    private static func bounds(_ map: UVMap,
                               _ points: [Point],
                               _ faces: [Int]) -> (low: Point, high: Point)
    {
      var low = Point(repeating: .infinity)
      var high = Point(repeating: -.infinity)
      for f in faces
      {
        for i in map.faces[f]
        {
          low = Akari.Math.min(low, points[i])
          high = Akari.Math.max(high, points[i])
        }
      }
      return (low, high)
    }
  }

  /// Opens a mesh along its seams and lays it flat with its angles kept, by least squares conformal maps. Where the
  /// seams don't open it far enough, it is cut further.
  struct UVUnwrap
  {
    typealias Place = SIMD2<Float>

    /// Faces that lie flat together, with a place for each of their corners.
    private typealias Piece = (faces: [Int], places: [Place])

    let points: [SIMD3<Float>]
    let seams: Set<Edge>
    /// The axis that points up, which decides where cuts show the least.
    var up = 1

    /// Unwraps the faces and packs what comes out.
    func run(_ map: UVMap,
             on faces: [Int],
             margin: Float = 0.005) -> UVMap
    {
      let islands = UVProjection.connected(map, faces, cut: seams)
      var opened = [[Piece]](repeating: [], count: islands.count)
      opened.withUnsafeMutableBufferPointer
      { opened in
        nonisolated(unsafe) let opened = opened
        DispatchQueue.concurrentPerform(iterations: islands.count)
        {
          opened[$0] = open(map,
                            islands[$0],
                            along: seams)
        }
      }

      var map = map
      let pieces = opened.flatMap(\.self)
      for piece in pieces
      {
        for (c, place) in zip(piece.faces.flatMap { Array(map.corners(of: $0)) }, piece.places)
        {
          map.places[c] = place
        }
      }
      let laid = pieces.map(\.faces)
      map.average(laid, over: points)
      map.pack(laid, margin: margin)
      return map
    }

    // MARK: opening

    /// Lays connected faces flat in one piece when they can be, then apart at their sharp edges, and otherwise by the way
    /// they face.
    private func open(_ map: UVMap,
                      _ faces: [Int],
                      along seams: Set<Edge>,
                      isApart: Bool = false) -> [Piece]
    {
      let cuts = UVCuts(map,
                        points,
                        on: faces,
                        seams: seams,
                        up: up)
      if let found = cuts.find(keepsSeams: !isApart)
      {
        let places = flatten(map, faces, along: seams.union(found))
        if (cuts.hasSeams && !isApart) || isEven(map, faces, places) { return [(faces, places)] }
      }

      let edges = seams.union(cuts.sharpEdges)
      let parts = isApart ? [] : UVProjection.connected(map, faces, cut: edges)
      if parts.count > 1
      {
        return parts.flatMap
        {
          open(map,
               $0,
               along: edges,
               isApart: true)
        }
      }
      return UVProjection.charts(map, points, of: faces).map { ($0, flatten(map, $0, along: seams)) }
    }

    /// Whether nearly all of the faces keep about the size they have next to each other, and none is turned over.
    private func isEven(_ map: UVMap,
                        _ faces: [Int],
                        _ places: [Place]) -> Bool
    {
      var start = 0
      let sizes = faces.map
      { f -> SIMD2<Float> in
        let corners = places[start ..< start + map.faces[f].count]
        start += corners.count
        return SIMD2(UVMap.area(corners), UVMap.area(map.faces[f], points))
      }
      let whole = sizes.reduce(.zero, +)
      guard whole.x > 0, whole.y > 0 else { return false }

      let off = sizes.reduce(Float.zero)
      { sum, size in
        let share = size.x / whole.x
        let real = size.y / whole.y
        return share > real * 0.25 && share < real * 4 ? sum : sum + real
      }
      return off < 0.05
    }

    /// A triangle of an island, with what each of its corners weighs in how far its angles are off.
    private struct Triangle
    {
      var corners: SIMD3<Int32>
      var a: Place
      var b: Place
      var c: Place
    }

    /// Returns a place for every corner of the island's faces, in order.
    private func flatten(_ map: UVMap,
                         _ faces: [Int],
                         along cuts: Set<Edge>) -> [Place]
    {
      let (numbers, spots) = Self.split(faces.map { map.faces[$0] }, cut: cuts)
      let triangles = triangles(map, faces, numbers)
      let normal = faces.reduce(SIMD3<Float>.zero)
      { sum, f in
        sum + UVProjection.normal(map.faces[f], points) * UVMap.area(map.faces[f], points)
      }
      let (u, v) = UVProjection.across(UVProjection.unit(normal, or: SIMD3(0, 1, 0)))

      // a look from straight on is close enough to start from
      let start = spots.map { Place(Akari.Math.dot(points[$0], u), Akari.Math.dot(points[$0], v)) }
      guard let (first, second) = farthest(spots), !triangles.isEmpty else { return numbers.map { start[$0] } }

      let solved = solve(triangles,
                         from: start,
                         held: [
                           first: .zero,
                           second: Place(Akari.Math.length(points[spots[first]] - points[spots[second]]), 0),
                         ])
      return numbers.map { solved[$0] }
    }

    /// Numbers the island's points, where a point on a seam counts once for each side of it. Returns a number for every
    /// corner, and the point that each number stands for.
    static func split(_ faces: [[Int]],
                      cut: Set<Edge>) -> (numbers: [Int], spots: [Int])
    {
      let corners = faces.flatMap(\.self)
      var starts: [Int] = []
      var count = 0
      for face in faces
      {
        starts.append(count)
        count += face.count
      }

      var groups = Groups(corners.count)
      var sides: [Edge: (Int, Int)] = [:]
      for (i, face) in faces.enumerated()
      {
        for k in face.indices
        {
          let edge = Edge(face[k], face[(k + 1) % face.count])
          guard !cut.contains(edge) else { continue }

          // the two ends of the side, by the lower point first
          let here = starts[i] + k
          let next = starts[i] + (k + 1) % face.count
          let ends = corners[here] == edge.a ? (here, next) : (next, here)
          guard let other = sides[edge]
          else
          {
            sides[edge] = ends
            continue
          }

          groups.join(ends.0, other.0)
          groups.join(ends.1, other.1)
        }
      }

      var numbers = [Int](repeating: 0, count: corners.count)
      var spots: [Int] = []
      for (number, group) in groups.lists.enumerated()
      {
        spots.append(corners[group[0]])
        for c in group
        {
          numbers[c] = number
        }
      }
      return (numbers, spots)
    }

    private func triangles(_ map: UVMap,
                           _ faces: [Int],
                           _ numbers: [Int]) -> [Triangle]
    {
      var out: [Triangle] = []
      var start = 0
      for f in faces
      {
        let face = map.faces[f]
        defer { start += face.count }
        guard face.count > 2 else { continue }

        for k in 1 ..< face.count - 1
        {
          let p = points[face[0]]
          let along = points[face[k]] - p
          let beside = points[face[k + 1]] - p
          let normal = Akari.Math.cross(along, beside)
          let double = Akari.Math.length(normal)
          let length = Akari.Math.length(along)
          guard double > 1e-14, length > 1e-10 else { continue }

          // the triangle laid flat, with its first corner in the middle and its second to the right
          let x = along / length
          let y = Akari.Math.cross(normal / double, x)
          let b = Place(length, 0)
          let c = Place(Akari.Math.dot(beside, x), Akari.Math.dot(beside, y))
          let weight = 1 / double.squareRoot()
          out.append(Triangle(corners: SIMD3(Int32(numbers[start]), Int32(numbers[start + k]), Int32(numbers[start + k + 1])),
                              a: (c - b) * weight,
                              b: -c * weight,
                              c: b * weight))
        }
      }
      return out
    }

    /// Two points far apart, which are held still so the rest can settle around them.
    private func farthest(_ spots: [Int]) -> (Int, Int)?
    {
      guard spots.count > 1 else { return nil }

      func far(from i: Int) -> Int
      {
        let p = points[spots[i]]
        return spots.indices.max
        {
          Akari.Math.length(points[spots[$0]] - p) < Akari.Math.length(points[spots[$1]] - p)
        } ?? i
      }
      let first = far(from: 0)
      let second = far(from: first)
      return first == second ? nil : (first, second)
    }

    /// Multiplies two places as complex numbers.
    @inline(__always)
    private static func times(_ a: Place,
                              _ b: Place) -> Place
    {
      Place(a.x * b.x - a.y * b.y, a.x * b.y + a.y * b.x)
    }

    @inline(__always)
    private static func turned(_ a: Place) -> Place
    {
      Place(a.x, -a.y)
    }

    /// Finds the places that leave the angles of every triangle the least off, by conjugate gradients.
    private func solve(_ triangles: [Triangle],
                       from start: [Place],
                       held: [Int: Place]) -> [Place]
    {
      var x = start
      for (i, place) in held
      {
        x[i] = place
      }

      func off(_ x: [Place]) -> [Place]
      {
        triangles.map
        { t in
          Self.times(t.a, x[Int(t.corners.x)]) + Self.times(t.b, x[Int(t.corners.y)]) + Self.times(t.c, x[Int(t.corners.z)])
        }
      }

      func back(_ r: [Place]) -> [Place]
      {
        var out = [Place](repeating: .zero, count: x.count)
        for (t, r) in zip(triangles, r)
        {
          out[Int(t.corners.x)] += Self.times(Self.turned(t.a), r)
          out[Int(t.corners.y)] += Self.times(Self.turned(t.b), r)
          out[Int(t.corners.z)] += Self.times(Self.turned(t.c), r)
        }
        for i in held.keys
        {
          out[i] = .zero
        }
        return out
      }

      var weights = [Float](repeating: 0, count: x.count)
      for t in triangles
      {
        weights[Int(t.corners.x)] += Akari.Math.dot(t.a, t.a)
        weights[Int(t.corners.y)] += Akari.Math.dot(t.b, t.b)
        weights[Int(t.corners.z)] += Akari.Math.dot(t.c, t.c)
      }
      let ease = weights.map { $0 > 1e-20 ? 1 / $0 : 0 }

      func sum(_ a: [Place],
               _ b: [Place]) -> Double
      {
        zip(a, b).reduce(0) { $0 + Double(Akari.Math.dot($1.0, $1.1)) }
      }

      var r = off(x).map { -$0 }
      var s = back(r)
      var z = zip(s, ease).map { $0 * $1 }
      var p = z
      var gamma = sum(s, z)
      let first = gamma
      let most = min(max(200, Int(Double(x.count).squareRoot()) * 20), 6000)
      for _ in 0 ..< most
      {
        guard gamma > first * 1e-12, gamma > 0 else { break }

        let q = off(p)
        let length = sum(q, q)
        guard length > 0 else { break }

        let step = Float(gamma / length)
        for i in x.indices
        {
          x[i] += p[i] * step
        }
        for i in r.indices
        {
          r[i] -= q[i] * step
        }
        s = back(r)
        z = zip(s, ease).map { $0 * $1 }

        let next = sum(s, z)
        let keep = Float(next / gamma)
        for i in p.indices
        {
          p[i] = z[i] + p[i] * keep
        }
        gamma = next
      }
      return x
    }
  }
}
