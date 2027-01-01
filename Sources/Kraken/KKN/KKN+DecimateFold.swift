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

extension Kraken.Decimate
{
  /// Folds points into their neighbors, the cheapest fold first, until few enough triangles are left.
  struct Folder
  {
    private typealias Quadric = Kraken.SculptSimplify.Quadric

    /// A point that could fold into a neighbor. The stamp tells whether anything around them changed since.
    private struct Fold
    {
      var from: Int32
      var into: Int32
      var stamp: UInt32
    }

    /// The corner that a triangle takes over when one of its points folds away.
    private struct Move
    {
      var face: Int
      var slot: Int
      var corner: Int32
    }

    /// Two corners whose uvs are this close share a uv.
    private static let sameUV: Float = 1e-6

    /// How far the outline of a piece of the uv map may move, which is about a texel of a 4k texture.
    private static let outline: Float = 0.0002

    /// The normals of two corners that differ by more than this many degrees sit on a crease.
    private static let crease: Float = cos(60 * .pi / 180)

    /// An outline that turns by more than 60 degrees at a point has a tip there, as the cosine between its two edges.
    private static let tip = -0.5

    /// The most that one fold may turn a triangle, as a cosine.
    private static let turn = 0.9

    private let points: [SIMD3<Double>]
    private let uvs: [SIMD2<Float>]
    private let normals: [SIMD3<Float>]
    private let tolerance: Double

    private var tris: [SIMD3<Int32>] = []
    private var corners: [SIMD3<Int32>] = []
    private var faces: [Int32] = []
    private var alive: [Bool] = []
    private var around: [[Int32]]

    private var isGone: [Bool]
    private var isOpen: [Bool]
    private var isPinned: [Bool]
    private var isSeam: [Bool]
    private var quadrics: [Quadric]
    private var stamps: [UInt32]

    /// How far the outline of the mesh has moved beside each point so far.
    private var drift: [Double]

    private var folds: [Fold] = []
    private var heap = Kraken.Remesh.Heap()

    /// How many triangles are left.
    private(set) var triangles = 0

    init(_ input: Input,
         deviation: Double)
    {
      let count = input.points.count
      points = input.points.map { SIMD3<Double>($0) }
      uvs = input.uvs
      normals = input.normals
      tolerance = Self.size(of: points) * max(deviation, 0)

      around = [[Int32]](repeating: [], count: count)
      isGone = [Bool](repeating: false, count: count)
      isOpen = [Bool](repeating: false, count: count)
      isPinned = [Bool](repeating: false, count: count)
      isSeam = [Bool](repeating: false, count: count)
      quadrics = [Quadric](repeating: Quadric(), count: count)
      stamps = [UInt32](repeating: 0, count: count)
      drift = [Double](repeating: 0, count: count)

      cutFaces(input)
      gatherPlanes(openEdges: findOpenEdges())
      findSeams()
      pin(input)
      pinTips()
    }

    /// Returns the length of the diagonal of the box around the points.
    private static func size(of points: [SIMD3<Double>]) -> Double
    {
      guard let first = points.first else { return 0 }

      var low = first
      var high = first
      for p in points
      {
        low = Akari.Math.min(low, p)
        high = Akari.Math.max(high, p)
      }

      return Akari.Math.length(high - low)
    }
  }
}

// MARK: reading the mesh

private extension Kraken.Decimate.Folder
{
  /// Cuts every face that is drawn into triangles, each corner remembering which one it was.
  mutating func cutFaces(_ input: Kraken.Decimate.Input)
  {
    var offset = 0
    for (f, count) in input.counts.enumerated()
    {
      defer { offset += Int(count) }
      guard count > 2, !input.holes.contains(f) else { continue }

      for k in 1 ..< Int(count) - 1
      {
        let slots = SIMD3(0, Int32(k), Int32(k + 1)) &+ Int32(offset)
        let tri = SIMD3(input.indices[Int(slots.x)], input.indices[Int(slots.y)], input.indices[Int(slots.z)])
        guard !any(tri .== SIMD3(tri.y, tri.z, tri.x)) else { continue }

        for c in 0 ..< 3
        {
          around[Int(tri[c])].append(Int32(tris.count))
        }
        tris.append(tri)
        corners.append(slots)
        faces.append(Int32(f))
      }
    }

    alive = [Bool](repeating: true, count: tris.count)
    triangles = tris.count
  }

  /// Marks the points on open edges, pins the ones where more than two triangles meet at an edge, and returns which
  /// edges are open, three for each triangle.
  mutating func findOpenEdges() -> [Bool]
  {
    var edges: [(key: UInt64, slot: Int)] = []
    edges.reserveCapacity(tris.count * 3)
    for (t, tri) in tris.enumerated()
    {
      for k in 0 ..< 3
      {
        let a = UInt64(tri[k])
        let b = UInt64(tri[(k + 1) % 3])
        edges.append((min(a, b) << 32 | max(a, b), t * 3 + k))
      }
    }
    edges.sort { $0.key < $1.key }

    var open = [Bool](repeating: false, count: edges.count)
    var start = 0
    while start < edges.count
    {
      var end = start + 1
      while end < edges.count, edges[end].key == edges[start].key
      {
        end += 1
      }

      let a = Int(edges[start].key >> 32)
      let b = Int(edges[start].key & 0xFFFF_FFFF)
      if end - start == 1
      {
        open[edges[start].slot] = true
        isOpen[a] = true
        isOpen[b] = true
      }
      else if end - start > 2
      {
        isPinned[a] = true
        isPinned[b] = true
      }
      start = end
    }

    return open
  }

  /// Gives each point the planes of its triangles, and a wall standing up from every open edge so it keeps its outline.
  mutating func gatherPlanes(openEdges: [Bool])
  {
    for (t, tri) in tris.enumerated()
    {
      let facing = facing(tri)
      let area = Akari.Math.length(facing)
      guard area > 1e-14 else { continue }

      let normal = facing / area
      let plane = Quadric(plane: normal,
                          through: points[Int(tri.x)],
                          area: area)
      for k in 0 ..< 3
      {
        quadrics[Int(tri[k])] += plane
        guard openEdges[t * 3 + k] else { continue }

        let p = Int(tri[k])
        let q = Int(tri[(k + 1) % 3])
        let along = points[q] - points[p]
        let wall = Akari.Math.cross(along, normal)
        let length = Akari.Math.length(wall)
        guard length > 1e-12 else { continue }

        let fence = Quadric(plane: wall / length,
                            through: points[p],
                            area: Akari.Math.lengthSquared(along) * 10)
        quadrics[p] += fence
        quadrics[q] += fence
      }
    }
  }

  /// Marks the points whose corners disagree on their uv or their shading.
  mutating func findSeams()
  {
    var first = [Int32](repeating: -1, count: points.count)
    for (t, tri) in tris.enumerated()
    {
      for k in 0 ..< 3
      {
        let p = Int(tri[k])
        if first[p] < 0
        {
          first[p] = corners[t][k]
        }
        else if !matches(first[p], corners[t][k])
        {
          isSeam[p] = true
        }
      }
    }
  }

  /// Pins the points that must stay, along with the ones where two face sets meet.
  mutating func pin(_ input: Kraken.Decimate.Input)
  {
    for p in input.pinned where Int(p) < points.count
    {
      isPinned[Int(p)] = true
    }

    guard input.groups.count == input.counts.count else { return }

    var group = [Int32?](repeating: nil, count: points.count)
    for (t, tri) in tris.enumerated()
    {
      let mine = input.groups[Int(faces[t])]
      for k in 0 ..< 3
      {
        let p = Int(tri[k])
        if let known = group[p], known != mine { isPinned[p] = true }
        group[p] = mine
      }
    }
  }

  /// Pins the points where the outline turns sharply, like the ends of a strand of hair or a fray in cloth.
  mutating func pinTips()
  {
    for p in points.indices where isOpen[p] && !isPinned[p]
    {
      let ways = neighbors(p).filter { near in around[p].count { uses($0, near) } == 1 }
        .map { Akari.Math.normalize(points[Int($0)] - points[p]) }
      isPinned[p] = ways.count != 2 || Akari.Math.dot(ways[0], ways[1]) > Self.tip
    }
  }

  /// Returns whether two corners share their uv and are shaded as one surface.
  func matches(_ a: Int32,
               _ b: Int32) -> Bool
  {
    let a = Int(a)
    let b = Int(b)
    if !uvs.isEmpty, Akari.Math.distanceSquared(uvs[a], uvs[b]) > Self.sameUV * Self.sameUV { return false }
    return normals.isEmpty || Akari.Math.dot(normals[a], normals[b]) >= Self.crease
  }
}

// MARK: folding

extension Kraken.Decimate.Folder
{
  /// Folds points away until `target` triangles are left, or until no fold stays close enough to the surface.
  mutating func fold(to target: Int)
  {
    guard triangles > target else { return }

    for p in points.indices
    {
      offer(p)
    }

    while triangles > target, let (_, next) = heap.pop()
    {
      let fold = folds[Int(next)]
      let a = Int(fold.from)
      let b = Int(fold.into)
      guard !isGone[a],
            !isGone[b],
            fold.stamp == stamps[a] &+ stamps[b],
            staysClose(a, b),
            outlineMove(a, into: b).distance <= tolerance,
            let shared = sharedFaces(a, b),
            !turns(a, into: b, shared),
            let moves = takenCorners(a, into: b, shared) else { continue }

      apply(a,
            into: b,
            shared,
            moves)
    }
  }

  /// Returns what is left, the points renumbered in the order the triangles use them.
  func packed() -> Kraken.Decimate.Result
  {
    var result = Kraken.Decimate.Result()
    var renumbered = [Int32](repeating: -1, count: points.count)
    for t in tris.indices where alive[t]
    {
      var tri = SIMD3<Int32>.zero
      for k in 0 ..< 3
      {
        let p = Int(tris[t][k])
        if renumbered[p] < 0
        {
          renumbered[p] = Int32(result.points.count)
          result.points.append(Int32(p))
        }
        tri[k] = renumbered[p]
        result.corners.append(corners[t][k])
      }
      result.triangles.append(tri)
      result.faces.append(faces[t])
    }
    return result
  }
}

private extension Kraken.Decimate.Folder
{
  /// Returns the points that share an edge with `p`.
  func neighbors(_ p: Int) -> [Int32]
  {
    var near: [Int32] = []
    for t in around[p]
    {
      let tri = tris[Int(t)]
      for k in 0 ..< 3 where Int(tri[k]) != p && !near.contains(tri[k])
      {
        near.append(tri[k])
      }
    }
    return near
  }

  func slot(of p: Int,
            in t: Int) -> Int
  {
    tris[t].indices.first { tris[t][$0] == Int32(p) } ?? 0
  }

  func uses(_ t: Int32,
            _ p: Int32) -> Bool
  {
    any(tris[Int(t)] .== p)
  }

  /// Returns the way a triangle faces, as long as twice its area.
  func facing(_ tri: SIMD3<Int32>) -> SIMD3<Double>
  {
    let a = points[Int(tri.x)]
    return Akari.Math.cross(points[Int(tri.y)] - a, points[Int(tri.z)] - a)
  }

  /// Returns twice the area of the uv triangle between two edges, below zero when it is turned over.
  static func area(_ a: SIMD2<Float>,
                   _ b: SIMD2<Float>) -> Float
  {
    Akari.Math.dot(a, SIMD2(b.y, -b.x))
  }

  /// Queues every fold of `a` into a neighbor. A point on an open edge only slides along that edge.
  mutating func offer(_ a: Int)
  {
    guard !isGone[a], !isPinned[a] else { return }

    for near in neighbors(a)
    {
      let b = Int(near)
      if isOpen[a], around[a].count(where: { uses($0, near) }) != 1 { continue }
      if isSeam[a], !isSeam[b], !isOpen[b], !isPinned[b] { continue }

      let cost = (quadrics[a] + quadrics[b]).error(points[b])
      heap.push(Float(max(cost, 0)), Int32(folds.count))
      folds.append(Fold(from: Int32(a),
                        into: near,
                        stamp: stamps[a] &+ stamps[b]))
    }
  }

  /// Returns whether the surface around both points stays within the tolerance.
  func staysClose(_ a: Int,
                  _ b: Int) -> Bool
  {
    let sum = quadrics[a] + quadrics[b]
    guard sum.area > 0 else { return true }

    return max(sum.error(points[b]), 0) <= tolerance * tolerance * sum.area
  }

  /// Returns how far the outline will have moved once `a` is folded along it into `b`, and the point on the other side
  /// of `a`. The tips of thin pieces like hair and frayed cloth stay where they are because of this.
  func outlineMove(_ a: Int,
                   into b: Int) -> (distance: Double, beside: Int?)
  {
    guard isOpen[a] else { return (0, nil) }

    let beside = neighbors(a).first
    { near in
      Int(near) != b && around[a].count { uses($0, near) } == 1
    }
    guard let beside else { return (drift[a], nil) }

    let from = points[Int(beside)]
    let edge = points[b] - from
    let share = Akari.Math.dot(points[a] - from, edge) / max(Akari.Math.lengthSquared(edge), 1e-18)
    let nearest = from + edge * min(max(share, 0), 1)
    return (drift[a] + Akari.Math.distance(points[a], nearest), Int(beside))
  }

  /// Returns the triangles on the edge between two points, or nil when folding it would pinch the surface.
  func sharedFaces(_ a: Int,
                   _ b: Int) -> [Int32]?
  {
    let shared = around[a].filter { uses($0, Int32(b)) }
    guard !shared.isEmpty else { return nil }

    let others = neighbors(b)
    let common = neighbors(a).count { others.contains($0) }
    return common == shared.count ? shared : nil
  }

  /// Returns whether a triangle that stays would turn over, fold flat or lean too far.
  func turns(_ a: Int,
             into b: Int,
             _ shared: [Int32]) -> Bool
  {
    for t in around[a] where !shared.contains(t)
    {
      let tri = tris[Int(t)]
      let before = facing(tri)
      let after = facing(tri.replacing(with: Int32(b), where: tri .== Int32(a)))
      let length = Akari.Math.length(after)
      if length < 1e-14 || Akari.Math.dot(before, after) <= Self.turn * Akari.Math.length(before) * length
      {
        return true
      }
    }
    return false
  }

  /// Returns the corner each triangle around `a` takes from `b`, or nil when that would tear the uv map.
  private func takenCorners(_ a: Int,
                            into b: Int,
                            _ shared: [Int32]) -> [Move]?
  {
    var moves: [Move] = []
    for t in around[a] where !shared.contains(t)
    {
      let t = Int(t)
      let k = slot(of: a, in: t)

      // a point on a seam takes the corner that lies on the same side of it
      let match = isSeam[a]
        ? shared.first { matches(corners[Int($0)][slot(of: a, in: Int($0))], corners[t][k]) }
        : shared.first
      guard let match else { return nil }

      let move = Move(face: t,
                      slot: k,
                      corner: corners[Int(match)][slot(of: b, in: Int(match))])
      guard uvs.isEmpty || keepsMap(move, a) else { return nil }

      moves.append(move)
    }
    return moves
  }

  /// Returns whether a triangle keeps its side up in the uv map and stays inside the outline of its piece.
  private func keepsMap(_ move: Move,
                        _ a: Int) -> Bool
  {
    let mine = corners[move.face]
    let was = uvs[Int(mine[move.slot])]
    let now = uvs[Int(move.corner)]
    let next = uvs[Int(mine[(move.slot + 1) % 3])]
    let last = uvs[Int(mine[(move.slot + 2) % 3])]

    guard Self.area(next - was, last - was) * Self.area(next - now, last - now) >= 0 else { return false }
    guard isSeam[a] else { return true }

    for k in 1 ... 2
    {
      let other = tris[move.face][(move.slot + k) % 3]
      let across = around[a].first { Int($0) != move.face && uses($0, other) }
      guard let across else { continue }

      let theirs = uvs[Int(corners[Int(across)][slot(of: a, in: Int(across))])]
      guard Akari.Math.distanceSquared(theirs, was) > Self.sameUV * Self.sameUV else { continue }

      let from = k == 1 ? next : last
      let edge = now - from
      let share = Akari.Math.dot(was - from, edge) / max(Akari.Math.lengthSquared(edge), 1e-18)
      let nearest = from + edge * min(max(share, 0), 1)
      if Akari.Math.distanceSquared(was, nearest) > Self.outline * Self.outline { return false }
    }
    return true
  }

  /// Folds `a` into `b` and offers the folds around them again.
  private mutating func apply(_ a: Int,
                              into b: Int,
                              _ shared: [Int32],
                              _ moves: [Move])
  {
    let outline = outlineMove(a, into: b)
    drift[b] = max(drift[b], outline.distance)
    if let beside = outline.beside { drift[beside] = max(drift[beside], outline.distance) }

    for t in shared
    {
      alive[Int(t)] = false
      for k in 0 ..< 3 where Int(tris[Int(t)][k]) != a
      {
        around[Int(tris[Int(t)][k])].removeAll { $0 == t }
      }
    }
    triangles -= shared.count

    for move in moves
    {
      tris[move.face][move.slot] = Int32(b)
      corners[move.face][move.slot] = move.corner
      around[b].append(Int32(move.face))
    }

    around[a] = []
    isGone[a] = true
    quadrics[b] += quadrics[a]

    let near = neighbors(b)
    stamps[b] &+= 1
    for n in near
    {
      stamps[Int(n)] &+= 1
    }

    offer(b)
    for n in near
    {
      offer(Int(n))
    }
  }
}
