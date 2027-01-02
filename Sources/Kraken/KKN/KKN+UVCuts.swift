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
  /// Finds where to cut connected faces so that they lie flat in one piece. Cuts run between the corners of the shape,
  /// along its sharp edges and around the back where they can.
  struct UVCuts
  {
    typealias Point = SIMD3<Float>

    /// An edge that two of the faces share, with what it costs to cut.
    private struct Side
    {
      let edge: Edge
      let faces: (Int, Int)
      let cost: Float
      let isSharp: Bool
    }

    /// How far the angles around a point are from a full turn before it has to be cut open to lie flat.
    private static let bend: Float = 0.5
    /// More corners than this would leave a rag of cuts.
    private static let mostCorners = 96
    private static let sharp: Float = 0.77

    private let points: [Point]
    private let up: Int
    private let faces: [[Int]]
    private let sides: [Side]
    /// The edges that are open already, at seams and around holes.
    private let open: Set<Edge>
    let hasSeams: Bool
    private let verts: [Int]

    init(_ map: UVMap,
         _ points: [Point],
         on list: [Int],
         seams: Set<Edge>,
         up: Int)
    {
      let faces = list.map { map.faces[$0] }
      let normals = faces.map { UVProjection.normal($0, points) }
      let middle = Self.middle(faces.flatMap(\.self), points)

      var owners: [Edge: [Int]] = [:]
      for (f, face) in faces.enumerated()
      {
        for edge in EditMesh.edges(of: face)
        {
          owners[edge, default: []].append(f)
        }
      }

      var sides: [Side] = []
      var open = Set<Edge>()
      for (edge, owners) in owners.sorted(by: { ($0.key.a, $0.key.b) < ($1.key.a, $1.key.b) })
      {
        guard owners.count == 2, owners[0] != owners[1], !seams.contains(edge)
        else
        {
          open.insert(edge)
          continue
        }

        let isSharp = Akari.Math.dot(normals[owners[0]], normals[owners[1]]) < Self.sharp
        sides.append(Side(edge: edge,
                          faces: (owners[0], owners[1]),
                          cost: Self.cost(edge,
                                          points,
                                          around: middle,
                                          up: up) * (isSharp ? 0.3 : 1),
                          isSharp: isSharp))
      }

      self.points = points
      self.up = up
      self.faces = faces
      self.sides = sides
      self.open = open
      hasSeams = !seams.isDisjoint(with: owners.keys)
      verts = Array(Set(faces.flatMap(\.self))).sorted()
    }

    private static func middle(_ verts: [Int],
                               _ points: [Point]) -> Point
    {
      verts.reduce(Point.zero) { $0 + points[$1] } / Float(max(verts.count, 1))
    }

    /// Long cuts cost more, and so do those up the sides and across the front, where they would show.
    private static func cost(_ edge: Edge,
                             _ points: [Point],
                             around middle: Point,
                             up: Int) -> Float
    {
      let along = points[edge.b] - points[edge.a]
      let length = max(Akari.Math.length(along), 1e-9)
      let out = UVProjection.unit((points[edge.a] + points[edge.b]) * 0.5 - middle, or: .zero)
      let front = up == 1 ? out.z : -out.y
      return length * (1 + 0.1 * abs(along[up]) / length + 0.05 * front)
    }

    /// The edges where the faces meet at an angle.
    var sharpEdges: [Edge]
    {
      sides.filter(\.isSharp).map(\.edge)
    }

    /// Returns the edges to cut, or nil when the faces bend in too many places to lie flat in one piece. Faces that have
    /// seams are only cut further when those don't open them all the way.
    func find(keepsSeams: Bool = true) -> Set<Edge>?
    {
      let isSeamed = keepsSeams && hasSeams
      if isSeamed, isDisk(open) { return [] }

      var corners = isSeamed ? [] : corners
      guard corners.count <= Self.mostCorners else { return nil }

      if open.isEmpty, corners.count < 2 { corners = ends }
      var cuts = open.union(paths(between: corners))
      if !isDisk(cuts) { cuts.formUnion(loops(around: cuts)) }
      return cuts.subtracting(open)
    }

    // MARK: what has to be cut

    /// The points that the faces around can't lie flat at.
    private var corners: [Int]
    {
      var angles: [Int: Float] = [:]
      for face in faces
      {
        for (k, v) in face.enumerated()
        {
          let before = UVProjection.unit(points[face[(k + face.count - 1) % face.count]] - points[v],
                                         or: .zero)
          let after = UVProjection.unit(points[face[(k + 1) % face.count]] - points[v], or: .zero)
          angles[v, default: 0] += acos(min(max(Akari.Math.dot(before, after), -1), 1))
        }
      }

      let free = Set(verts).subtracting(open.flatMap { [$0.a, $0.b] })
      return free.filter { abs(2 * .pi - (angles[$0] ?? 0)) > Self.bend }.sorted()
    }

    /// The lowest and highest points, for a shape that is round all over.
    private var ends: [Int]
    {
      let low = verts.min { points[$0][up] < points[$1][up] }
      let high = verts.max { points[$0][up] < points[$1][up] }
      return [
        low,
        high,
      ].compactMap(\.self)
    }

    // MARK: paths

    /// How far every point is from the nearest source, and the way back to it.
    private struct Reach
    {
      var distance: [Int: Float] = [:]
      var back: [Int: Int] = [:]
      var source: [Int: Int] = [:]

      func path(from v: Int) -> [Edge]
      {
        var path: [Edge] = []
        var v = v
        while let next = back[v]
        {
          path.append(Edge(v, next))
          v = next
        }
        return path
      }
    }

    private func reach(from sources: some Sequence<Int>) -> Reach
    {
      var beside: [Int: [(vert: Int, cost: Float)]] = [:]
      for side in sides
      {
        beside[side.edge.a, default: []].append((side.edge.b, side.cost))
        beside[side.edge.b, default: []].append((side.edge.a, side.cost))
      }

      var reach = Reach()
      var heap = Remesh.Heap()
      for v in sources
      {
        reach.distance[v] = 0
        reach.source[v] = v
        heap.push(0, Int32(v))
      }
      while let (distance, item) = heap.pop()
      {
        let v = Int(item)
        guard distance <= reach.distance[v] ?? .infinity else { continue }

        for (next, cost) in beside[v] ?? [] where distance + cost < reach.distance[next] ?? .infinity
        {
          reach.distance[next] = distance + cost
          reach.back[next] = v
          reach.source[next] = reach.source[v]
          heap.push(distance + cost, Int32(next))
        }
      }
      return reach
    }

    /// The cheapest edges that join the corners to each other and to what is open already.
    private func paths(between corners: [Int]) -> Set<Edge>
    {
      let sources = Set(corners).union(open.flatMap { [$0.a, $0.b] })
      guard sources.count > 1 else { return [] }

      let numbers = Dictionary(uniqueKeysWithValues: sources.sorted().enumerated().map { ($1, $0) })
      var groups = Groups(sources.count)
      for edge in open
      {
        groups.join(numbers[edge.a] ?? 0, numbers[edge.b] ?? 0)
      }

      let reach = reach(from: sources.sorted())
      let bridges = sides.compactMap
      { side -> (side: Side, length: Float, ends: (Int, Int))? in
        guard let a = reach.source[side.edge.a].flatMap({ numbers[$0] }),
              let b = reach.source[side.edge.b].flatMap({ numbers[$0] }),
              a != b else { return nil }

        return (side, (reach.distance[side.edge.a] ?? 0) + side.cost + (reach.distance[side.edge.b] ?? 0), (a, b))
      }
      .sorted { $0.length < $1.length }

      var cuts = Set<Edge>()
      for bridge in bridges where groups.root(bridge.ends.0) != groups.root(bridge.ends.1)
      {
        groups.join(bridge.ends.0, bridge.ends.1)
        cuts.insert(bridge.side.edge)
        cuts.formUnion(reach.path(from: bridge.side.edge.a))
        cuts.formUnion(reach.path(from: bridge.side.edge.b))
      }
      return cuts
    }

    /// Whether the faces are one sheet without holes once they are cut, which is when points and faces outnumber the
    /// edges by one.
    private func isDisk(_ cuts: Set<Edge>) -> Bool
    {
      let joined = sides.count { !cuts.contains($0.edge) }
      let corners = faces.reduce(0) { $0 + $1.count }
      let edges = corners - joined
      return UVUnwrap.split(faces, cut: cuts).spots.count - edges + faces.count == 1
    }

    /// The shortest cuts that open what goes all the way around, such as a ring.
    private func loops(around cuts: Set<Edge>) -> Set<Edge>
    {
      let sources = cuts.isEmpty ? Array(verts.prefix(1)) : Set(cuts.flatMap { [$0.a, $0.b] }).sorted()
      let reach = reach(from: sources)
      let tree = Set(reach.back.map { Edge($0.key, $0.value) })

      // the faces are joined across everything else, across the longest way around first
      let crossings = sides.filter { !cuts.contains($0.edge) && !tree.contains($0.edge) }
        .map { ($0, (reach.distance[$0.edge.a] ?? 0) + $0.cost + (reach.distance[$0.edge.b] ?? 0)) }
        .sorted { $0.1 > $1.1 }

      var groups = Groups(faces.count)
      var loops = Set<Edge>()
      for (side, _) in crossings
      {
        guard groups.root(side.faces.0) == groups.root(side.faces.1)
        else
        {
          groups.join(side.faces.0, side.faces.1)
          continue
        }

        loops.insert(side.edge)
        loops.formUnion(reach.path(from: side.edge.a))
        loops.formUnion(reach.path(from: side.edge.b))
      }
      return loops
    }
  }
}
