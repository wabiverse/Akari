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
import HydraKit

public extension Akari
{
  enum Geom
  {
    /// Builds a mesh straight from the USD arrays.
    public static func buildMesh(points: Pixar.VtVec3fArray,
                                 tris: Pixar.VtVec3iArray,
                                 uvs: Pixar.VtVec2fArray,
                                 verts: inout [Float],
                                 indices: inout [Int32],
                                 flipWinding: Bool = false)
    {
      let (pointsFlat, trisFlat, uvsFlat) = flatten(points: points,
                                                    tris: tris,
                                                    uvs: uvs)
      buildMesh(pointsFlat: pointsFlat,
                trisFlat: trisFlat,
                uvsFlat: uvsFlat,
                verts: &verts,
                indices: &indices,
                flipWinding: flipWinding)
    }

    /// Copies the USD points into a plain Swift array.
    public static func flatten(points: Pixar.VtVec3fArray) -> [Float]
    {
      let ptCount = points.size()
      var pointsFlat = [Float](repeating: 0, count: ptCount * 3)
      if ptCount > 0
      {
        pointsFlat.withUnsafeMutableBufferPointer
        {
          Pixar.HdAkariCopyPointsFlat(points, $0.baseAddress!)
        }
      }

      return pointsFlat
    }

    /// Copies the USD point, triangle and UV arrays into plain Swift arrays.
    public static func flatten(points: Pixar.VtVec3fArray,
                               tris: Pixar.VtVec3iArray,
                               uvs: Pixar.VtVec2fArray,
                               expandsConstantUv: Bool = true) -> (points: [Float], tris: [Int32], uvs: [Float])
    {
      let ptCount = points.size()
      var pointsFlat = [Float](repeating: 0, count: ptCount * 3)
      if ptCount > 0
      {
        pointsFlat.withUnsafeMutableBufferPointer
        {
          Pixar.HdAkariCopyPointsFlat(points, $0.baseAddress!)
        }
      }

      let triCount = tris.size()
      var trisFlat = [Int32](repeating: -1, count: triCount * 3)
      if triCount > 0
      {
        trisFlat.withUnsafeMutableBufferPointer
        {
          Pixar.HdAkariCopyTriangles(tris, $0.baseAddress!)
        }
      }

      // There are two floats of UV per corner. A constant UV comes as one value, so dense generated geometry doesn't
      // copy it for every corner.
      let corners = !expandsConstantUv && uvs.size() == 1 ? 1 : triCount * 3
      var uvsFlat = [Float](repeating: 0, count: corners * 2)
      if corners > 0
      {
        uvsFlat.withUnsafeMutableBufferPointer
        {
          Pixar.HdAkariCopyUVs(uvs, $0.baseAddress!, corners)
        }
      }

      return (pointsFlat, trisFlat, uvsFlat)
    }

    /// What a mesh build needs from its triangles alone, which is reused while only its points move.
    public struct Topology: Sendable
    {
      /// The triangle corners as indices into the points, with the winding repaired.
      var triIndices: [Int32]
      /// Two floats per corner, swapped along with the winding.
      var triUvs: [Float]
      /// The triangles around each point, which are `vertexFaces[vertexFaceStart[p] ..< vertexFaceStart[p + 1]]`.
      var vertexFaceStart: [Int32]
      var vertexFaces: [Int32]
      /// The triangles that the repair turned over, or empty when it turned none.
      var flipped: [Bool]
    }

    public static func topology(trisFlat: [Int32],
                                uvsFlat: [Float],
                                pointCount: Int) -> Topology
    {
      var triIndices = trisFlat

      // The UVs are either two floats per corner or one constant pair.
      var triUvs = uvsFlat.count == trisFlat.count * 2 || uvsFlat.count == 2 && !trisFlat.isEmpty
        ? uvsFlat : [Float](repeating: 0, count: trisFlat.count * 2)
      let flipped = repairWinding(&triIndices, &triUvs)

      let triCount = triIndices.count / 3
      func valid(_ t: Int) -> Bool
      {
        (0 ..< 3).allSatisfy { triIndices[t * 3 + $0] >= 0 && Int(triIndices[t * 3 + $0]) < pointCount }
      }

      var start = [Int32](repeating: 0, count: pointCount + 1)
      for t in 0 ..< triCount where valid(t)
      {
        for c in 0 ..< 3
        {
          start[Int(triIndices[t * 3 + c]) + 1] += 1
        }
      }

      for p in 0 ..< pointCount
      {
        start[p + 1] += start[p]
      }

      var fill = start
      var faces = [Int32](repeating: 0, count: Int(start[pointCount]))
      for t in 0 ..< triCount where valid(t)
      {
        for c in 0 ..< 3
        {
          let p = Int(triIndices[t * 3 + c])
          faces[Int(fill[p])] = Int32(t)
          fill[p] += 1
        }
      }

      return Topology(triIndices: triIndices,
                      triUvs: triUvs,
                      vertexFaceStart: start,
                      vertexFaces: faces,
                      flipped: flipped)
    }

    /// Builds the indexed triangle stream with auto smooth normals, splitting vertices at hard edges.
    public static func buildMesh(pointsFlat: [Float],
                                 trisFlat: [Int32],
                                 uvsFlat: [Float],
                                 verts: inout [Float],
                                 indices: inout [Int32],
                                 flipWinding: Bool = false)
    {
      var sources: [Int32] = []
      buildMesh(pointsFlat: pointsFlat,
                topology: topology(trisFlat: trisFlat,
                                   uvsFlat: uvsFlat,
                                   pointCount: pointsFlat.count / 3),
                verts: &verts,
                indices: &indices,
                sources: &sources,
                flipWinding: flipWinding)
    }

    /// Builds the triangles with their normals, which are flat for faceted meshes and authored when given, and records
    /// each triangle's source in `sources`.
    public static func buildMesh(pointsFlat: [Float],
                                 topology: Topology,
                                 verts: inout [Float],
                                 indices: inout [Int32],
                                 sources: inout [Int32],
                                 flipWinding: Bool = false,
                                 subdivided: Bool = false,
                                 faceted: Bool = false,
                                 normals: [Float] = [])
    {
      let triIndices = topology.triIndices
      let triUvs = topology.triUvs
      let triCount = triIndices.count / 3
      let ptCount = min(pointsFlat.count / 3, topology.vertexFaceStart.count - 1)

      verts.reserveCapacity(verts.count + ptCount * 8)
      indices.reserveCapacity(indices.count + triCount * 3)

      let (smooth, faceNormals, faceValid, faceAreas) = Self.normals(pointsFlat,
                                                                     triIndices: triIndices,
                                                                     pointCount: ptCount)
      let authored = !subdivided && normals.count == triCount * 9
      let autoSmooth = !subdivided
        && !faceted
        && !authored
      let vertexIsSmooth: [Bool] = if subdivided
      {
        [Bool](repeating: true, count: ptCount)
      }
      else if faceted || authored
      {
        [Bool](repeating: false, count: ptCount)
      }
      else
      {
        smoothVertices(topology,
                       pointCount: ptCount,
                       smooth: smooth,
                       faceNormals: faceNormals,
                       faceValid: faceValid)
      }

      /// Returns the authored normal of a corner, which follows the corner when the winding repair swapped it.
      func authoredNormal(_ idx: Int,
                          _ c: Int) -> SIMD3<Float>
      {
        let repaired = !topology.flipped.isEmpty && topology.flipped[idx]
        let original = repaired && c != 0 ? 3 - c : c
        let o = (idx * 3 + original) * 3
        return SIMD3(normals[o], normals[o + 1], normals[o + 2])
      }

      /// A corner at a creased point averages the faces around it that are within the crease angle of its own face.
      func creaseNormal(_ p: Int,
                        _ idx: Int) -> SIMD3<Float>
      {
        let own = faceNormals[idx]
        var sum = SIMD3<Float>(repeating: 0)
        for a in Int(topology.vertexFaceStart[p]) ..< Int(topology.vertexFaceStart[p + 1])
        {
          let f = Int(topology.vertexFaces[a])
          if faceValid[f], Akari.Math.dot(faceNormals[f], own) > Self.creaseCos { sum += faceNormals[f] * faceAreas[f] }
        }

        let length = Akari.Math.length(sum)
        return length > 1e-8 ? sum / length : own
      }

      // Corners that share a point, UV and normal weld into one vertex.
      let base = Int32(verts.count / 8)
      var head = [Int32](repeating: -1, count: ptCount)
      var next: [Int32] = []
      var owner: [Int32] = []
      next.reserveCapacity(ptCount)
      owner.reserveCapacity(ptCount)

      func emitCorner(_ idx: Int,
                      _ c: Int)
      {
        let p = Int(triIndices[idx * 3 + c])
        let uo = triUvs.count == 2 ? 0 : (idx * 3 + c) * 2
        let uv = SIMD2<Float>(triUvs[uo], triUvs[uo + 1])

        // Authored and creased normals weld wherever the corners of a point agree on them.
        let given: SIMD3<Float>? = if authored
        {
          authoredNormal(idx, c)
        }
        else if autoSmooth, !vertexIsSmooth[p]
        {
          creaseNormal(p, idx)
        }
        else
        {
          nil
        }

        let face = vertexIsSmooth[p] || given != nil ? -1 : Int32(idx)

        // A face owned corner is the only corner of its face at this point.
        var slot = face < 0 ? head[p] : -1
        while slot >= 0
        {
          let o = Int(slot + base) * 8
          let sameNormal = given.map { verts[o + 3] == $0.x && verts[o + 4] == $0.y && verts[o + 5] == $0.z } ?? true
          if owner[Int(slot)] == face, verts[o + 6] == uv.x, verts[o + 7] == uv.y, sameNormal
          {
            indices.append(slot + base)
            return
          }

          slot = next[Int(slot)]
        }

        let n = given ?? (face < 0 ? smooth[p] : faceNormals[idx])
        indices.append(appendVertex(p,
                                    n,
                                    uv,
                                    pointsFlat,
                                    &verts))
        next.append(head[p])
        owner.append(face)
        head[p] = Int32(next.count - 1)
      }

      for idx in 0 ..< triCount
      {
        guard faceValid[idx] else { continue }

        let repaired = !topology.flipped.isEmpty && topology.flipped[idx]
        sources.append(Int32(idx) | (flipWinding != repaired ? Int32.min : 0))

        if flipWinding
        {
          emitCorner(idx, 0)
          emitCorner(idx, 2)
          emitCorner(idx, 1)
        }
        else
        {
          emitCorner(idx, 0)
          emitCorner(idx, 1)
          emitCorner(idx, 2)
        }
      }
    }

    /// Computes the unit normal and area of each triangle, and the area weighted smooth normal of each point.
    private static func normals(_ pointsFlat: [Float],
                                triIndices: [Int32],
                                pointCount ptCount: Int)
      -> (smooth: [SIMD3<Float>], faces: [SIMD3<Float>], valid: [Bool], areas: [Float])
    {
      let triCount = triIndices.count / 3

      func point(_ i: Int32) -> SIMD3<Float>
      {
        let o = Int(i) * 3
        return SIMD3<Float>(pointsFlat[o], pointsFlat[o + 1], pointsFlat[o + 2])
      }

      var smooth = [SIMD3<Float>](repeating: .zero, count: ptCount)
      var faceNormals = [SIMD3<Float>](repeating: .zero, count: triCount)
      var faceValid = [Bool](repeating: false, count: triCount)
      var faceAreas = [Float](repeating: 0, count: triCount)

      for idx in 0 ..< triCount
      {
        let i0 = triIndices[idx * 3 + 0]
        let i1 = triIndices[idx * 3 + 1]
        let i2 = triIndices[idx * 3 + 2]
        guard i0 >= 0, i1 >= 0, i2 >= 0, Int(i0) < ptCount, Int(i1) < ptCount, Int(i2) < ptCount else { continue }

        let p0 = point(i0)
        let p1 = point(i1)
        let p2 = point(i2)
        let fn = Akari.Math.cross(p1 - p0, p2 - p0)
        let fnLen = Akari.Math.length(fn)
        guard fnLen > 1e-8 else { continue }

        faceNormals[idx] = fn / fnLen
        faceAreas[idx] = fnLen * 0.5
        faceValid[idx] = true
        smooth[Int(i0)] += fn
        smooth[Int(i1)] += fn
        smooth[Int(i2)] += fn
      }

      for i in smooth.indices
      {
        let smoothLen = Akari.Math.length(smooth[i])
        smooth[i] = smoothLen > 1e-8
          ? smooth[i] / smoothLen
          : SIMD3<Float>(0, 1, 0)
      }

      return (smooth, faceNormals, faceValid, faceAreas)
    }

    /// Faces that meet within 30 degrees shade smoothly across their edge, while sharper edges stay crisp.
    static let creaseCos: Float = 0.8660254

    /// Returns the points whose faces all meet within the crease angle, and so share one smooth normal.
    private static func smoothVertices(_ topology: Topology,
                                       pointCount ptCount: Int,
                                       smooth: [SIMD3<Float>],
                                       faceNormals: [SIMD3<Float>],
                                       faceValid: [Bool]) -> [Bool]
    {
      let faceStart = topology.vertexFaceStart
      let vertexFaces = topology.vertexFaces
      var vertexIsSmooth = [Bool](repeating: true, count: ptCount)

      // A point is still smooth when every face is within half the crease angle of its normal.
      let halfCreaseCos: Float = 0.9659258 // cos of 15 degrees

      for v in 0 ..< ptCount
      {
        let faces = Int(faceStart[v]) ..< Int(faceStart[v + 1])
        guard faces.count > 1 else { continue }

        if faces.count > 32
        {
          vertexIsSmooth[v] = faces.allSatisfy
          { a in
            !faceValid[Int(vertexFaces[a])]
              || Akari.Math.dot(faceNormals[Int(vertexFaces[a])], smooth[v]) > halfCreaseCos
          }

          continue
        }

        outer: for a in faces where faceValid[Int(vertexFaces[a])]
        {
          for b in (a + 1) ..< faces.upperBound where faceValid[Int(vertexFaces[b])]
          {
            if Akari.Math.dot(faceNormals[Int(vertexFaces[a])], faceNormals[Int(vertexFaces[b])]) <= creaseCos
            {
              vertexIsSmooth[v] = false
              break outer
            }
          }
        }
      }

      return vertexIsSmooth
    }

    /// Flips triangles so that each connected piece of the mesh winds the same way.
    private static func repairWinding(_ indices: inout [Int32],
                                      _ uvs: inout [Float]) -> [Bool]
    {
      let triCount = indices.count / 3
      guard triCount > 1, triCount <= 2_000_000 else { return [] }

      func edgeKey(_ a: Int32,
                   _ b: Int32) -> UInt64
      {
        let ua = UInt64(bitPattern: Int64(a))
        let ub = UInt64(bitPattern: Int64(b))
        return ua < ub ? (ua << 32) | ub : (ub << 32) | ua
      }

      // These are flat linked lists over the triangles.
      var adjacencyHead = [Int32](repeating: -1, count: triCount)
      var adjacencyTri: [Int32] = []
      var adjacencyNext: [Int32] = []
      var adjacencySame: [Bool] = []
      adjacencyTri.reserveCapacity(triCount * 2)
      adjacencyNext.reserveCapacity(triCount * 2)
      adjacencySame.reserveCapacity(triCount * 2)

      func connect(_ from: Int,
                   _ to: Int,
                   sameDirection: Bool)
      {
        adjacencyNext.append(adjacencyHead[from])
        adjacencyTri.append(Int32(to))
        adjacencySame.append(sameDirection)
        adjacencyHead[from] = Int32(adjacencyTri.count - 1)
      }

      // Packs the owner triangle and its edge direction into one int, so the table stays small for millions of
      // triangles.
      var edgeFirstOwner: [UInt64: Int64] = [:]
      edgeFirstOwner.reserveCapacity(triCount * 3)

      func processEdge(_ a: Int32,
                       _ b: Int32,
                       _ t: Int)
      {
        let key = edgeKey(a, b)
        let forward = a < b

        if let packed = edgeFirstOwner.removeValue(forKey: key)
        {
          let firstTri = Int(packed >> 1)
          let firstForward = packed & 1 != 0
          let sameDirection = firstForward == forward
          connect(firstTri, t, sameDirection: sameDirection)
          connect(t, firstTri, sameDirection: sameDirection)
        }
        else
        {
          edgeFirstOwner[key] = Int64(t) << 1 | (forward ? 1 : 0)
        }
      }

      for t in 0 ..< triCount
      {
        let v0 = indices[t * 3 + 0]
        let v1 = indices[t * 3 + 1]
        let v2 = indices[t * 3 + 2]
        guard v0 >= 0, v1 >= 0, v2 >= 0, v0 != v1, v1 != v2, v2 != v0 else { continue }

        processEdge(v0, v1, t)
        processEdge(v1, v2, t)
        processEdge(v2, v0, t)
      }

      var visited = [Bool](repeating: false, count: triCount)
      var flip = [Bool](repeating: false, count: triCount)

      for seed in 0 ..< triCount where !visited[seed]
      {
        visited[seed] = true
        var component = [seed]
        var queue = [seed]
        var pairs = 0
        var mismatched = 0

        while let t = queue.popLast()
        {
          var edge = adjacencyHead[t]
          while edge >= 0
          {
            let next = Int(adjacencyNext[Int(edge)])
            let nbr = Int(adjacencyTri[Int(edge)])
            pairs += 1
            if adjacencySame[Int(edge)] { mismatched += 1 }
            if !visited[nbr]
            {
              visited[nbr] = true
              flip[nbr] = adjacencySame[Int(edge)] ? !flip[t] : flip[t]
              component.append(nbr)
              queue.append(nbr)
            }

            edge = Int32(next)
          }
        }

        // A piece that already winds the same way almost everywhere only flips the triangles that its neighbors
        // outvote. A flood from one seed would carry each bad or non manifold edge across everything past it.
        if mismatched * 10 < pairs
        {
          for t in component
          {
            var sides = 0
            var against = 0
            var edge = adjacencyHead[t]
            while edge >= 0
            {
              sides += 1
              if adjacencySame[Int(edge)] { against += 1 }
              edge = adjacencyNext[Int(edge)]
            }

            flip[t] = against * 2 > sides
          }

          continue
        }

        let flippedCount = component.count { flip[$0] }
        if flippedCount * 2 > component.count
        {
          for t in component
          {
            flip[t].toggle()
          }
        }
      }

      for t in 0 ..< triCount where flip[t]
      {
        indices.swapAt(t * 3 + 1, t * 3 + 2)
        guard uvs.count > 2 else { continue }

        let uo = t * 6
        uvs.swapAt(uo + 2, uo + 4)
        uvs.swapAt(uo + 3, uo + 5)
      }

      return flip
    }

    private static func appendVertex(_ p: Int,
                                     _ n: SIMD3<Float>,
                                     _ uv: SIMD2<Float>,
                                     _ pointsFlat: [Float],
                                     _ verts: inout [Float]) -> Int32
    {
      let slot = Int32(verts.count / 8)
      let o = p * 3

      verts.append(pointsFlat[o + 0])
      verts.append(pointsFlat[o + 1])
      verts.append(pointsFlat[o + 2])
      verts.append(n.x)
      verts.append(n.y)
      verts.append(n.z)
      verts.append(uv.x)
      verts.append(uv.y)

      return slot
    }
  }
}

public extension Swift.Array where Element == Float
{
  /// A packed column major matrix as a `GfMatrix4d`, for the transforms in LabGL's immediate mode capture.
  var toMatrix4d: Pixar.GfMatrix4d
  {
    precondition(count == 16, "expected a packed 4x4 matrix (16 floats)")

    var out = Pixar.GfMatrix4d(1.0)
    for r in 0 ..< 4
    {
      for c in 0 ..< 4
      {
        out[r][c] = Double(self[r * 4 + c])
      }
    }

    return out
  }
}
