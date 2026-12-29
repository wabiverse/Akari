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
import HdAkari
import HydraKit
import LabGL

extension Akari.Geom.Deformer
{
  func layOut(_ mesh: Akari.Geom.Recorder.RawMesh,
              spacing: Float,
              shares: Bool) -> Block
  {
    let count = mesh.points.size()
    let topology: Akari.Geom.Topology
    if let cached = topologies[mesh.key],
       cached.revision == mesh.topologyRevision,
       cached.topology.vertexFaceStart.count == count + 1
    {
      topology = cached.topology
    }
    else
    {
      let (_, tris, uvs) = Akari.Geom.flatten(points: Pixar.VtVec3fArray(),
                                              tris: mesh.tris,
                                              uvs: mesh.uvs)
      topology = Akari.Geom.topology(trisFlat: tris,
                                     uvsFlat: uvs,
                                     pointCount: count)
      topologies[mesh.key] = (mesh.topologyRevision, topology)
    }

    let triCount = count > 0 ? topology.triIndices.count / 3 : 0
    var block = Block(topologyRevision: mesh.topologyRevision,
                      flipWinding: mesh.flipWinding,
                      spacing: spacing,
                      skinRevision: mesh.skinRevision,
                      shading: Self.shading(mesh),
                      shares: shares,
                      pointCount: count,
                      triCount: triCount,
                      faces: [],
                      corners: [],
                      uvs: [],
                      starts: [0],
                      list: [])
    guard triCount > 0 else { return block }
    block.faces.reserveCapacity(triCount * 4)
    block.corners.reserveCapacity(triCount * 6)
    block.uvs.reserveCapacity(triCount * 6)
    let hidden = spacing == Self.ownEdges
      ? Self.innerEdges(mesh, topology)
      : Self.hiddenEdges(mesh,
                         triangles: topology.triIndices,
                         spacing: spacing)
    let order: (Int, Int, Int) = mesh.flipWinding ? (0, 2, 1) : (0, 1, 2)

    // Authored normals turn with the surface around their point, so the layout keeps that surface's normals too.
    let given = Self.authoredNormals(mesh) ? Akari.Geom.flatten(points: mesh.normals) : []
    if !given.isEmpty
    {
      block.cornerNormals.reserveCapacity(triCount * 12)
      block.restNormals = Self.smoothNormals(Akari.Geom.flatten(points: mesh.points),
                                             triangles: topology.triIndices,
                                             count: count)
    }

    // A skinned mesh without authored normals keeps the faces that each corner averages instead.
    let averaged = block.shading == 4
      ? Self.averagedFaces(Akari.Geom.flatten(points: mesh.points), topology)
      : []
    if !averaged.isEmpty
    {
      block.cornerNormals.reserveCapacity(triCount * 12)
      block.restNormals = [Float](repeating: 0, count: count * 4)
    }

    for t in 0 ..< triCount
    {
      let i0 = Int(topology.triIndices[t * 3])
      let i1 = Int(topology.triIndices[t * 3 + 1])
      let i2 = Int(topology.triIndices[t * 3 + 2])
      let valid = i0 >= 0
        && i0 < count
        && i1 >= 0
        && i1 < count
        && i2 >= 0
        && i2 < count
      block.faces += valid ? [
        Int32(i0),
        Int32(i1),
        Int32(i2),
        0,
      ] : [-1, -1, -1, 0]
      let index = [
        i0,
        i1,
        i2,
      ]
      var bits: Int32 = 0
      if !hidden.isEmpty
      {
        if hidden[t] & (1 << order.0) != 0 { bits |= 1 }
        if hidden[t] & (1 << order.1) != 0 { bits |= 2 }
        if hidden[t] & (1 << order.2) != 0 { bits |= 4 }
      }

      for c in [order.0, order.1, order.2]
      {
        block.corners.append(Int32(valid ? index[c] : 0))
        block.corners.append(Int32(t) | (bits << 28))
        block.uvs.append(topology.triUvs[(t * 3 + c) * 2])
        block.uvs.append(topology.triUvs[(t * 3 + c) * 2 + 1])

        if !averaged.isEmpty
        {
          let faces = averaged[t * 3 + c]
          block.cornerNormals += [
            faces.x,
            faces.y,
            faces.z,
            faces.w,
          ]
        }
        guard !given.isEmpty else { continue }

        // The winding repair swapped this triangle's last two corners, and its normals along with them.
        let repaired = !topology.flipped.isEmpty && topology.flipped[t]
        let o = (t * 3 + (repaired && c != 0 ? 3 - c : c)) * 3
        block.cornerNormals += [
          given[o],
          given[o + 1],
          given[o + 2],
          0,
        ]
      }
    }

    if shares
    {
      Self.shareVertices(&block)
    }
    else
    {
      block.indices = Array(0 ..< Int32(triCount * 3))
    }

    block.starts.reserveCapacity(count + 1)
    block.list.reserveCapacity(topology.vertexFaces.count)
    for p in 0 ..< count
    {
      for k in Int(topology.vertexFaceStart[p]) ..< Int(topology.vertexFaceStart[p + 1])
      {
        block.list.append(topology.vertexFaces[k])
      }

      block.starts.append(Int32(block.list.count))
    }

    if ShadowPieces.count(ofCorners: triCount * 3) > 1
    {
      let points = Akari.Geom.flatten(points: mesh.points)
      block.nearbyFirst = Akari.Geom.Batch.Pieces.nearbyFirst(triCount)
      { corner in
        let point = Int(block.faces[corner / 3 * 4 + corner % 3])
        return point < 0 ? .zero : SIMD3(points[point * 3], points[point * 3 + 1], points[point * 3 + 2])
      }
    }

    return block
  }

  /// Gives the corners at a point one shared vertex when they have the same UV and either the same normal or the same
  /// averaged faces, and packs the vertices in the order the triangles first use them. Each corner of a broken triangle
  /// keeps a vertex of its own.
  private static func shareVertices(_ block: inout Block)
  {
    let cornerCount = block.triCount * 3
    let normals = block.cornerNormals.count == cornerCount * 4
    var corners: [Int32] = []
    var uvs: [Float] = []
    var cornerNormals: [Float] = []
    var indices: [Int32] = []
    indices.reserveCapacity(cornerCount)

    // Each point chains its vertices so far, newest first.
    var newest = [Int32](repeating: -1, count: block.pointCount)
    var older: [Int32] = []

    for c in 0 ..< cornerCount
    {
      let point = block.corners[c * 2]
      let uv = SIMD2(block.uvs[c * 2],
                     block.uvs[c * 2 + 1])
      let normal = normals
        ? SIMD4(block.cornerNormals[c * 4],
                block.cornerNormals[c * 4 + 1],
                block.cornerNormals[c * 4 + 2],
                block.cornerNormals[c * 4 + 3])
        : .zero

      /// Compares bit patterns, so only values that are exactly equal ever share a vertex.
      func matches(_ vertex: Int) -> Bool
      {
        guard
          uvs[vertex * 2].bitPattern == uv.x.bitPattern,
          uvs[vertex * 2 + 1].bitPattern == uv.y.bitPattern
        else { return false }
        guard normals else { return true }

        return cornerNormals[vertex * 4].bitPattern == normal.x.bitPattern
          && cornerNormals[vertex * 4 + 1].bitPattern == normal.y.bitPattern
          && cornerNormals[vertex * 4 + 2].bitPattern == normal.z.bitPattern
          && cornerNormals[vertex * 4 + 3].bitPattern == normal.w.bitPattern
      }

      let isWhole = block.faces[(c / 3) * 4] >= 0
      var vertex = isWhole ? newest[Int(point)] : -1
      while vertex >= 0, !matches(Int(vertex))
      {
        vertex = older[Int(vertex)]
      }

      if vertex < 0
      {
        vertex = Int32(older.count)
        older.append(isWhole ? newest[Int(point)] : -1)
        if isWhole { newest[Int(point)] = vertex }

        corners.append(point)
        corners.append(block.corners[c * 2 + 1])
        uvs.append(uv.x)
        uvs.append(uv.y)
        if normals
        {
          cornerNormals.append(normal.x)
          cornerNormals.append(normal.y)
          cornerNormals.append(normal.z)
          cornerNormals.append(normal.w)
        }
      }

      indices.append(vertex)
    }

    block.corners = corners
    block.uvs = uvs
    block.cornerNormals = cornerNormals
    block.indices = indices
  }

  /// Returns which of its point's faces each triangle corner averages into its normal, which are the ones within 30
  /// degrees of its own face at rest. Each number holds 24 of them as bits, in the order the point lists its faces, and
  /// -1 in x takes them all. A point with more faces than fit leaves -2 in x with the corner's own triangle beside it,
  /// so the GPU compares them every frame.
  private static func averagedFaces(_ points: [Float],
                                    _ topology: Akari.Geom.Topology) -> [SIMD4<Float>]
  {
    let triangles = topology.triIndices
    let count = points.count / 3
    func point(_ i: Int) -> SIMD3<Float>
    {
      SIMD3(points[i * 3],
            points[i * 3 + 1],
            points[i * 3 + 2])
    }

    // Each face's unit normal, or zero when it has no area.
    var normals = [SIMD3<Float>](repeating: .zero, count: triangles.count / 3)
    for t in normals.indices
    {
      let a = Int(triangles[t * 3])
      let b = Int(triangles[t * 3 + 1])
      let c = Int(triangles[t * 3 + 2])
      guard min(a, b, c) >= 0, max(a, b, c) < count else { continue }

      let n = Akari.Math.cross(point(b) - point(a), point(c) - point(a))
      let length = (n * n).sum().squareRoot()
      if length > 1e-8 { normals[t] = n / length }
    }

    let all = SIMD4<Float>(-1, 0, 0, 0)
    var averaged = [SIMD4<Float>](repeating: all, count: triangles.count)
    for corner in triangles.indices
    {
      let p = Int(triangles[corner])
      let own = normals[corner / 3]
      guard p >= 0, p < count, own != .zero else { continue }

      let start = Int(topology.vertexFaceStart[p])
      let end = Int(topology.vertexFaceStart[p + 1])
      guard end - start <= 96
      else
      {
        averaged[corner] = SIMD4(-2,
                                 Float(corner / 3),
                                 0,
                                 0)
        continue
      }

      var bits = SIMD4<Int32>.zero
      var takesAll = true
      for at in 0 ..< end - start
      {
        let other = normals[Int(topology.vertexFaces[start + at])]
        if (own * other).sum() > 0.8660254
        {
          bits[at / 24] |= 1 << Int32(at % 24)
        }
        else if other != .zero
        {
          takesAll = false
        }
      }

      if !takesAll { averaged[corner] = SIMD4<Float>(bits) }
    }

    return averaged
  }

  /// Returns the area weighted smooth normal of each point, four floats each, pointing up where a point touches no
  /// face.
  private static func smoothNormals(_ points: [Float],
                                    triangles: [Int32],
                                    count: Int) -> [Float]
  {
    var sums = [SIMD3<Float>](repeating: .zero, count: count)
    func point(_ i: Int) -> SIMD3<Float>
    {
      SIMD3(points[i * 3], points[i * 3 + 1], points[i * 3 + 2])
    }

    for t in stride(from: 0,
                    to: triangles.count - 2,
                    by: 3)
    {
      let a = Int(triangles[t])
      let b = Int(triangles[t + 1])
      let c = Int(triangles[t + 2])
      guard a >= 0, b >= 0, c >= 0, a < count, b < count, c < count else { continue }

      let n = Akari.Math.cross(point(b) - point(a), point(c) - point(a))
      sums[a] += n
      sums[b] += n
      sums[c] += n
    }

    var out: [Float] = []
    out.reserveCapacity(count * 4)
    for sum in sums
    {
      let length = Akari.Math.length(sum)
      let n = length > 1e-8 ? sum / length : SIMD3<Float>(0, 1, 0)
      out += [n.x, n.y, n.z, 0]
    }

    return out
  }

  /// Returns each triangle's edges that aren't the mesh's own.
  private static func innerEdges(_ mesh: Akari.Geom.Recorder.RawMesh,
                                 _ topology: Akari.Geom.Topology) -> [UInt8]
  {
    let count = topology.triIndices.count / 3
    guard mesh.innerEdges.size() == count else { return [] }

    return (0 ..< count).map
    { triangle in
      let bits = mesh.innerEdges[triangle]
      guard !topology.flipped.isEmpty, topology.flipped[triangle] else { return bits }

      // The winding repair swapped its last two corners, and the edges across from them along with it.
      return bits & 1 | (bits & 2) << 1 | (bits & 4) >> 1
    }
  }

  /// Returns each triangle's edges that lie inside the cells, `spacing` wide, that its rest surface is cut into, so a
  /// dense mesh draws a sparse wireframe.
  private static func hiddenEdges(_ mesh: Akari.Geom.Recorder.RawMesh,
                                  triangles: [Int32],
                                  spacing: Float) -> [UInt8]
  {
    let count = mesh.points.size()
    guard spacing > 0, triangles.count >= 3, count > 0 else { return [] }
    let m = mesh.worldMatrix
    let det = m.count == 16
      ? m[0] * (m[5] * m[10] - m[6] * m[9]) - m[1] * (m[4] * m[10] - m[6] * m[8]) + m[2] * (m[4] * m[9] - m[5] * m[8]) : 1
    let cellSize = spacing / max(Float(cbrt(Double(abs(det)))), 1e-6)
    let points = (0 ..< count).map { SIMD3<Float>(mesh.points[$0][0], mesh.points[$0][1], mesh.points[$0][2]) }
    func hash(_ g: SIMD3<Int32>) -> SIMD3<Float>
    {
      var h = UInt32(bitPattern: g.x &* 73_856_093 ^ g.y &* 19_349_663 ^ g.z &* 83_492_791)
      var out = SIMD3<Float>()
      for k in 0 ..< 3
      {
        h ^= h >> 16
        h = h &* 0x7FEB_352D
        h ^= h >> 15
        h = h &* 0x846C_A68B
        h ^= h >> 16
        out[k] = Float(h & 0xFFFF) / 65535
      }

      return out
    }

    func cell(_ p: SIMD3<Float>) -> SIMD3<Int32>
    {
      let g = SIMD3<Int32>(p / cellSize, rounding: .down)
      var best = g
      var distance = Float.infinity
      for dz: Int32 in -1 ... 1
      {
        for dy: Int32 in -1 ... 1
        {
          for dx: Int32 in -1 ... 1
          {
            let n = g &+ SIMD3(dx, dy, dz)
            let seed = (SIMD3<Float>(n) + 0.1 + hash(n) * 0.8) * cellSize
            let d = ((seed - p) * (seed - p)).sum()
            if d < distance
            {
              distance = d
              best = n
            }
          }
        }
      }

      return best
    }

    let triCount = triangles.count / 3
    var cells = [SIMD3<Int32>](repeating: .zero, count: triCount)
    /// Welds by position, so a UV seam isn't taken for a cell's edge.
    func weld(_ p: Int32) -> SIMD3<Int32>
    {
      let q = points[Int(p)] / (cellSize * 1e-3)
      return SIMD3<Int32>(q, rounding: .toNearestOrEven)
    }

    var welded = [SIMD3<Int32>](repeating: .zero, count: count)
    for p in 0 ..< count
    {
      welded[p] = weld(Int32(p))
    }

    struct Edge: Hashable
    { var a: SIMD3<Int32>
      var b: SIMD3<Int32>
    }
    var edges: [Edge: [Int32]] = [:]
    edges.reserveCapacity(triCount * 2)
    func key(_ a: Int32,
             _ b: Int32) -> Edge
    {
      let wa = welded[Int(a)]
      let wb = welded[Int(b)]
      let less = wa.x != wb.x ? wa.x < wb.x : wa.y != wb.y ? wa.y < wb.y : wa.z < wb.z
      return less ? Edge(a: wa, b: wb) : Edge(a: wb, b: wa)
    }

    for t in 0 ..< triCount
    {
      let i = (0 ..< 3).map { triangles[t * 3 + $0] }
      guard i.allSatisfy({ $0 >= 0 && Int($0) < count }) else { continue }
      cells[t] = cell((points[Int(i[0])] + points[Int(i[1])] + points[Int(i[2])]) / 3)
      for c in 0 ..< 3
      {
        edges[key(i[(c + 1) % 3], i[(c + 2) % 3]), default: []].append(Int32(t))
      }
    }

    var hidden = [UInt8](repeating: 0, count: triCount)
    for t in 0 ..< triCount
    {
      let i = (0 ..< 3).map { triangles[t * 3 + $0] }
      guard i.allSatisfy({ $0 >= 0 && Int($0) < count }) else { continue }
      for c in 0 ..< 3
      {
        let shared = edges[key(i[(c + 1) % 3], i[(c + 2) % 3])] ?? []
        if shared.count > 1, shared.allSatisfy({ cells[Int($0)] == cells[t] }) { hidden[t] |= 1 << c }
      }
    }

    return hidden
  }
}
