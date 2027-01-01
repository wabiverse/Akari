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
import LabGL

public extension Akari.Geom
{
  /// Gathers meshes into one vertex and index buffer pair, and draws it whenever either buffer would overflow or on the
  /// last `draw`.
  final class Batch
  {
    /// LabGL's vertex, position, color, UV and normal, and its spare slot, followed by the tangent frame that carries
    /// the triangle.
    public static let vertexFloats = 18
    public static let vertexStride = vertexFloats * MemoryLayout<Float>.stride // 72

    private let maxVerts: Int
    private let maxIndices: Int
    /// Caps one mapped buffer pair, so a batch of hundreds of thousands of meshes doesn't grow to gigabytes. Appending
    /// past the cap flushes first.
    private static let batchVertexCap = 1 << 20
    private static let batchIndexCap = 3 << 20
    /// Where appending writes. These are the buffers that `draw` hands the capture, mapped from a file, or held in
    /// memory when the disk is full.
    private var vertBuf: UnsafeMutablePointer<Float>?
    private var idxBuf: UnsafeMutablePointer<Int32>?
    private var vOff = 0
    private var iOff = 0
    /// The index ranges that are drawn separately so the shadow pass can cull by chunk.
    static let chunkIndices = 6000
    private var chunkStarts: [Int] = [0]
    /// The world bounds of each chunk, min then max.
    private var chunkBounds: [Float] = Batch.emptyBounds
    /// The prims in each chunk.
    private var chunkPrims: [Set<Int32>] = [[]]
    private static let emptyBounds: [Float] = [
      .greatestFiniteMagnitude,
      .greatestFiniteMagnitude,
      .greatestFiniteMagnitude,
      -.greatestFiniteMagnitude,
      -.greatestFiniteMagnitude,
      -.greatestFiniteMagnitude,
    ]
    private var boundsMin = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
    private var boundsMax = SIMD3<Float>(repeating: -.greatestFiniteMagnitude)
    /// One world AABB per appended mesh, min then max, six floats each.
    public private(set) var casterBounds: [Float] = []
    /// A key for each caster that changes whenever it moves or deforms.
    public private(set) var casterKeys: [UInt64] = []

    /// One prototype's index range, the instance set it draws with, and how many instances it draws.
    fileprivate struct InstanceGroup
    {
      var indexStart: Int
      var indexCount: Int
      var set: UInt64
      var count: Int
      /// The bounds before each instance's transform is applied, which the culls use.
      var bounds: [Float]
      var lod: SIMD2<Float>
    }

    private var instanceGroups: [InstanceGroup] = []
    /// How many times a prototype's own size an instance caster cell measures across.
    private static let instancesPerCasterCell: Float = 8
    /// The instance sets this flush draws with. Each one is uploaded once, up to the most instances any group draws.
    private var instanceSets: [UInt64: Akari.Geom.Matrices] = [:]
    private var liveSets: [UInt64: String] = [:]
    private var drawnInstances: [UInt64: Int] = [:]
    /// The group of each set that is still open to the next prototype's indices, per level of detail.
    private var openRuns: [SIMD4<UInt64>: Int] = [:]

    private let expands: Bool
    /// Prototype vertices stay in object space, and each group draws once per transform.
    private let instanced: Bool
    /// Where the Ptex faces of each draw's triangles go, along with this flush's faces, one per triangle.
    private let ptexFaces: PtexFaces?
    private var triangleFaces: [UInt32] = []

    public init(vertexCount: Int,
                indexCount: Int,
                largestVertexCount: Int = 0,
                largestIndexCount: Int = 0,
                expands: Bool = false,
                instanced: Bool = false,
                ptexFaces: PtexFaces? = nil)
    {
      self.expands = expands
      self.instanced = instanced
      self.ptexFaces = ptexFaces

      // A single mesh larger than the cap still has to fit in its batch.
      maxVerts = min(max(expands ? indexCount : vertexCount, largestVertexCount, 1),
                     max(Self.batchVertexCap, largestVertexCount, 1),
                     Int(Int32.max) / Self.vertexStride)
      maxIndices = min(max(indexCount, largestIndexCount, 1),
                       max(Self.batchIndexCap, largestIndexCount, 1),
                       Int(Int32.max) / MemoryLayout<Int32>.stride)
    }

    deinit
    {
      vertBuf?.deallocate()
      idxBuf?.deallocate()
    }

    private var vertexCount: Int
    {
      vOff / Self.vertexFloats
    }

    public var indexCount: Int
    {
      iOff
    }

    /// The world bounds of everything appended so far, or nil until the first vertex.
    public var worldBounds: (min: SIMD3<Float>, max: SIMD3<Float>)?
    {
      boundsMin.x <= boundsMax.x ? (boundsMin, boundsMax) : nil
    }

    private func ensureBuffers() -> Bool
    {
      if vertBuf != nil, idxBuf != nil { return true }
      vertBuf = .allocate(capacity: maxVerts * Self.vertexFloats)
      idxBuf = .allocate(capacity: maxIndices)
      return true
    }

    /// A large mesh's triangles, regrouped into pieces that each cover one small part of it, so the culls can skip the
    /// parts out of view.
    public struct Pieces
    {
      var indices: [Int32]
      var faces: [UInt32] = []
      /// Where each piece starts in the indices.
      var starts: [Int]

      /// Returns nil for a mesh that is small enough to stay in one piece.
      init?(of indices: UnsafeBufferPointer<Int32>,
            verts: UnsafeBufferPointer<Float>,
            faces: UnsafeBufferPointer<UInt32>)
      {
        let triangles = indices.count / 3
        let count = Int((Double(indices.count) / Double(Batch.chunkIndices)).rounded())
        guard count > 1 else { return nil }

        let order = Self.nearbyFirst(triangles)
        { index in
          let v = Int(indices[index]) * 8
          return SIMD3(verts[v], verts[v + 1], verts[v + 2])
        }

        // Triangles keep their own order inside a piece, which is the order the vertices are stored in.
        starts = (0 ..< count).map { $0 * triangles / count * 3 }
        var pieceOf = [Int32](repeating: 0, count: triangles)
        for piece in 0 ..< count
        {
          let end = piece + 1 < count ? starts[piece + 1] / 3 : triangles
          for place in starts[piece] / 3 ..< end
          {
            pieceOf[Int(order[place])] = Int32(piece)
          }
        }

        var next = starts
        self.indices = [Int32](repeating: 0, count: triangles * 3)
        if faces.count == triangles { self.faces = [UInt32](repeating: 0, count: triangles) }

        for triangle in 0 ..< triangles
        {
          let piece = Int(pieceOf[triangle])
          let place = next[piece]
          next[piece] += 3

          for corner in 0 ..< 3
          {
            self.indices[place + corner] = indices[triangle * 3 + corner]
          }

          if !self.faces.isEmpty { self.faces[place / 3] = faces[triangle] }
        }
      }

      /// Returns the triangles in an order that keeps neighbors together, by the morton code of each one's center.
      public static func nearbyFirst(_ triangles: Int,
                                     corner: (Int) -> SIMD3<Float>) -> [Int32]
      {
        var lo = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
        var hi = -lo
        for index in 0 ..< triangles * 3
        {
          lo = pointwiseMin(lo, corner(index))
          hi = pointwiseMax(hi, corner(index))
        }

        // Ten bits an axis, over cells that are the same size every way.
        let scale = 1023 / max((hi - lo).max(), 1e-12) / 3
        let codes = (0 ..< triangles).map
        { triangle -> UInt32 in
          let sum = corner(triangle * 3) + corner(triangle * 3 + 1) + corner(triangle * 3 + 2)
          let cell = ((sum - lo * 3) * scale).clamped(lowerBound: .zero, upperBound: SIMD3(repeating: 1023))
          return spread(UInt32(cell.x)) | spread(UInt32(cell.y)) << 1 | spread(UInt32(cell.z)) << 2
        }

        // A radix sort, ten bits at a time from the lowest.
        var order = (0 ..< Int32(triangles)).map(\.self)
        var sorted = order
        for shift in stride(from: UInt32(0),
                            to: 30,
                            by: 10)
        {
          var place = [Int](repeating: 0, count: 1025)
          for code in codes
          {
            place[Int((code >> shift) & 1023) + 1] += 1
          }

          for digit in 1 ..< 1025
          {
            place[digit] += place[digit - 1]
          }

          for triangle in order
          {
            let digit = Int((codes[Int(triangle)] >> shift) & 1023)
            sorted[place[digit]] = triangle
            place[digit] += 1
          }

          swap(&order, &sorted)
        }

        return order
      }

      /// Moves ten bits apart, so two other axes fit between them.
      private static func spread(_ value: UInt32) -> UInt32
      {
        var x = value & 0x3FF
        x = (x | (x << 16)) & 0x0300_00FF
        x = (x | (x << 8)) & 0x0300_F00F
        x = (x | (x << 4)) & 0x030C_30C3
        x = (x | (x << 2)) & 0x0924_9249
        return x
      }
    }

    /// Appends one mesh's vertices and indices, moving positions and normals into world space as it writes them into
    /// the GPU buffers.
    public func append(localVerts: UnsafeBufferPointer<Float>,
                       localIndices: UnsafeBufferPointer<Int32>,
                       worldMatrix: UnsafePointer<Float>,
                       normalMatrix: [Float],
                       primId: Int32,
                       key: UInt64,
                       ptexFaces: UnsafeBufferPointer<UInt32> = .init(start: nil, count: 0))
    {
      guard let pieces = Pieces(of: localIndices,
                                verts: localVerts,
                                faces: ptexFaces)
      else
      {
        return append(localVerts: localVerts,
                      localIndices: localIndices,
                      starts: [0],
                      worldMatrix: worldMatrix,
                      normalMatrix: normalMatrix,
                      primId: primId,
                      key: key,
                      ptexFaces: ptexFaces)
      }

      pieces.indices.withUnsafeBufferPointer
      { indices in
        pieces.faces.withUnsafeBufferPointer
        { faces in
          append(localVerts: localVerts,
                 localIndices: indices,
                 starts: pieces.starts,
                 worldMatrix: worldMatrix,
                 normalMatrix: normalMatrix,
                 primId: primId,
                 key: key,
                 ptexFaces: faces)
        }
      }
    }

    /// Appends one mesh whose pieces start at `starts` in its indices. A mesh in one piece shares its chunk with the
    /// meshes around it.
    private func append(localVerts: UnsafeBufferPointer<Float>,
                        localIndices: UnsafeBufferPointer<Int32>,
                        starts: [Int],
                        worldMatrix m: UnsafePointer<Float>,
                        normalMatrix n: [Float],
                        primId: Int32,
                        key: UInt64,
                        ptexFaces faces: UnsafeBufferPointer<UInt32>)
    {
      let vertCount = expands ? localIndices.count : localVerts.count / 8
      if vOff + vertCount * Self.vertexFloats > maxVerts * Self.vertexFloats
        || iOff + localIndices.count > maxIndices
      {
        draw()
      }

      guard ensureBuffers(), let vertBuf, let idxBuf else { return }

      let baseVertex = Int32(vertexCount)
      let (m0, m1, m2, m4, m5, m6) = (m[0], m[1], m[2], m[4], m[5], m[6])
      let (m8, m9, m10, m12, m13, m14) = (m[8], m[9], m[10], m[12], m[13], m[14])
      let (n0, n1, n2, n3, n4, n5, n6, n7, n8) = (n[0], n[1], n[2], n[3], n[4], n[5], n[6], n[7], n[8])

      // Materials come from the atlas, so the color slot carries the prim id.
      let id = Float(primId)

      var minX = Float.greatestFiniteMagnitude
      var minY = minX
      var minZ = minX
      var maxX = -Float.greatestFiniteMagnitude
      var maxY = maxX
      var maxZ = maxX
      do
      {
        let src = localVerts
        var d = vertBuf + vOff
        for v in 0 ..< vertCount
        {
          let s = (expands ? Int(localIndices[v]) : v) * 8
          let px = src[s + 0]
          let py = src[s + 1]
          let pz = src[s + 2]
          let nx = src[s + 3]
          let ny = src[s + 4]
          let nz = src[s + 5]

          let wx = m0 * px + m4 * py + m8 * pz + m12
          let wy = m1 * px + m5 * py + m9 * pz + m13
          let wz = m2 * px + m6 * py + m10 * pz + m14
          minX = wx < minX ? wx : minX
          maxX = wx > maxX ? wx : maxX
          minY = wy < minY ? wy : minY
          maxY = wy > maxY ? wy : maxY
          minZ = wz < minZ ? wz : minZ
          maxZ = wz > maxZ ? wz : maxZ

          d[0] = wx
          d[1] = wy
          d[2] = wz
          d[3] = 1

          // A static vertex's previous position is where it is now.
          d[4] = id
          d[5] = wx
          d[6] = wy
          d[7] = wz

          d[8] = src[s + 6]
          d[9] = src[s + 7]

          d[10] = n0 * nx + n1 * ny + n2 * nz
          d[11] = n3 * nx + n4 * ny + n5 * nz
          d[12] = n6 * nx + n7 * ny + n8 * nz
          d[13] = 0
          d[14] = 0
          d[15] = 0
          d[16] = 0
          d[17] = 0

          d += Self.vertexFloats
        }
      }

      vOff += vertCount * Self.vertexFloats

      let hasBounds = minX <= maxX
      if hasBounds
      {
        boundsMin = pointwiseMin(boundsMin, SIMD3(minX, minY, minZ))
        boundsMax = pointwiseMax(boundsMax, SIMD3(maxX, maxY, maxZ))
        casterBounds += [
          minX,
          minY,
          minZ,
          maxX,
          maxY,
          maxZ,
        ]
        casterKeys.append(key)
      }

      do
      {
        let src = localIndices
        let dst = idxBuf + iOff
        for j in 0 ..< src.count
        {
          dst[j] = (expands ? Int32(j) : src[j]) &+ baseVertex
        }
      }

      let open = iOff - chunkStarts[chunkStarts.count - 1]
      if open >= Self.chunkIndices || (starts.count > 1 && open > 0)
      {
        openChunk(at: iOff)
      }

      if starts.count > 1
      {
        for (piece, start) in starts.enumerated()
        {
          if piece > 0 { openChunk(at: iOff + start) }
          chunkPrims[chunkPrims.count - 1].insert(primId)

          let end = piece + 1 < starts.count ? starts[piece + 1] : localIndices.count
          var lo = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
          var hi = -lo
          for j in iOff + start ..< iOff + end
          {
            let vertex = vertBuf + Int(idxBuf[j]) * Self.vertexFloats
            let point = SIMD3(vertex[0], vertex[1], vertex[2])
            lo = pointwiseMin(lo, point)
            hi = pointwiseMax(hi, point)
          }

          if lo.x <= hi.x { growChunk(lo, hi) }
        }
      }
      else
      {
        chunkPrims[chunkPrims.count - 1].insert(primId)
        if hasBounds { growChunk(SIMD3(minX, minY, minZ), SIMD3(maxX, maxY, maxZ)) }
      }

      appendFaces(faces, triangles: localIndices.count / 3)
      iOff += localIndices.count
    }

    private func openChunk(at index: Int)
    {
      chunkStarts.append(index)
      chunkBounds += Self.emptyBounds
      chunkPrims.append([])
    }

    /// Grows the last chunk's bounds around a box.
    private func growChunk(_ lo: SIMD3<Float>,
                           _ hi: SIMD3<Float>)
    {
      let o = chunkBounds.count - 6
      for axis in 0 ..< 3
      {
        chunkBounds[o + axis] = min(chunkBounds[o + axis], lo[axis])
        chunkBounds[o + 3 + axis] = max(chunkBounds[o + 3 + axis], hi[axis])
      }
    }

    /// Appends an instanced prototype's vertices once in its instancer's space, along with the instance sets that each
    /// draw it once.
    public func appendInstanced(localVerts: UnsafeBufferPointer<Float>,
                                localIndices: UnsafeBufferPointer<Int32>,
                                worldMatrix m: [Float],
                                normalMatrix n: [Float],
                                draws: [Akari.Geom.Recorder.InstanceDraw],
                                primId: Int32,
                                key: UInt64,
                                ptexFaces faces: UnsafeBufferPointer<UInt32> = .init(start: nil, count: 0))
    {
      let draws = draws.filter { $0.count > 0 && $0.transforms.count >= $0.count * 16 }
      guard !draws.isEmpty else { return }
      let vertCount = localVerts.count / 8
      if vOff + vertCount * Self.vertexFloats > maxVerts * Self.vertexFloats
        || iOff + localIndices.count > maxIndices
      {
        draw()
      }

      guard ensureBuffers(), let vertBuf, let idxBuf else { return }

      let baseVertex = Int32(vertexCount)
      let (lo, hi) = writeInstancedVertices(localVerts,
                                            count: vertCount,
                                            worldMatrix: m,
                                            normalMatrix: n,
                                            primId: primId,
                                            into: vertBuf + vOff)
      let (minX, minY, minZ, maxX, maxY, maxZ) = (lo.x, lo.y, lo.z, hi.x, hi.y, hi.z)
      vOff += vertCount * Self.vertexFloats

      do
      {
        let src = localIndices
        let dst = idxBuf + iOff
        for j in 0 ..< src.count
        {
          dst[j] = src[j] &+ baseVertex
        }
      }

      // Each draw's world bounds are taken over its instances, one cell of instances apiece, so changing how many
      // instances a set keeps only redraws shadows nearby.
      var protoMin = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
      var protoMax = SIMD3<Float>(repeating: -.greatestFiniteMagnitude)
      let cellSize = max(maxX - minX,
                         maxY - minY,
                         maxZ - minZ,
                         1e-6) * Self.instancesPerCasterCell
      var cells: [SIMD3<Int32>: (min: SIMD3<Float>, max: SIMD3<Float>, key: UInt64)] = [:]

      // A coarser level casts shadows where its finest level does.
      let casts = draws.contains { $0.lod.y == .infinity }
      for draw in draws
      {
        if minX <= maxX, casts
        {
          addCasterCells(draw,
                         lo: lo,
                         hi: hi,
                         cellSize: cellSize,
                         into: &cells,
                         protoMin: &protoMin,
                         protoMax: &protoMax)
        }

        addInstanceGroup(draw,
                         indexCount: localIndices.count,
                         lo: lo,
                         hi: hi)
      }

      if protoMin.x <= protoMax.x
      {
        boundsMin = pointwiseMin(boundsMin, protoMin)
        boundsMax = pointwiseMax(boundsMax, protoMax)
      }

      for (cell, entry) in cells
      {
        casterBounds += [
          entry.min.x,
          entry.min.y,
          entry.min.z,
          entry.max.x,
          entry.max.y,
          entry.max.z,
        ]
        var cellKey = (key ^ entry.key) &* 1_099_511_628_211
        cellKey = (cellKey ^ UInt64(UInt32(bitPattern: cell.x))) &* 1_099_511_628_211
        cellKey = (cellKey ^ UInt64(UInt32(bitPattern: cell.y))) &* 1_099_511_628_211
        cellKey = (cellKey ^ UInt64(UInt32(bitPattern: cell.z))) &* 1_099_511_628_211
        casterKeys.append(cellKey)
      }

      appendFaces(faces, triangles: localIndices.count / 3)
      iOff += localIndices.count
    }

    /// Writes a prototype's vertices moved into its instancer's space, and returns their bounds there.
    private func writeInstancedVertices(_ localVerts: UnsafeBufferPointer<Float>,
                                        count vertCount: Int,
                                        worldMatrix m: [Float],
                                        normalMatrix n: [Float],
                                        primId: Int32,
                                        into destination: UnsafeMutablePointer<Float>) -> (SIMD3<Float>, SIMD3<Float>)
    {
      let id = Float(primId)
      let (m0, m1, m2, m4, m5, m6) = (m[0], m[1], m[2], m[4], m[5], m[6])
      let (m8, m9, m10, m12, m13, m14) = (m[8], m[9], m[10], m[12], m[13], m[14])
      let (n0, n1, n2, n3, n4, n5, n6, n7, n8) = (n[0], n[1], n[2], n[3], n[4], n[5], n[6], n[7], n[8])

      var minX = Float.greatestFiniteMagnitude
      var minY = minX
      var minZ = minX
      var maxX = -Float.greatestFiniteMagnitude
      var maxY = maxX
      var maxZ = maxX
      do
      {
        let src = localVerts
        var d = destination
        for v in 0 ..< vertCount
        {
          let s = v * 8
          let px = src[s + 0]
          let py = src[s + 1]
          let pz = src[s + 2]
          let nx = src[s + 3]
          let ny = src[s + 4]
          let nz = src[s + 5]
          let wx = m0 * px + m4 * py + m8 * pz + m12
          let wy = m1 * px + m5 * py + m9 * pz + m13
          let wz = m2 * px + m6 * py + m10 * pz + m14
          minX = wx < minX ? wx : minX
          maxX = wx > maxX ? wx : maxX
          minY = wy < minY ? wy : minY
          maxY = wy > maxY ? wy : maxY
          minZ = wz < minZ ? wz : minZ
          maxZ = wz > maxZ ? wz : maxZ

          d[0] = wx
          d[1] = wy
          d[2] = wz
          d[3] = 1

          // The previous position stays in the instancer's space too, since the shader applies the instance.
          d[4] = id
          d[5] = wx
          d[6] = wy
          d[7] = wz

          d[8] = src[s + 6]
          d[9] = src[s + 7]

          d[10] = n0 * nx + n1 * ny + n2 * nz
          d[11] = n3 * nx + n4 * ny + n5 * nz
          d[12] = n6 * nx + n7 * ny + n8 * nz
          d[13] = 0
          d[14] = 0
          d[15] = 0
          d[16] = 0
          d[17] = 0

          d += Self.vertexFloats
        }
      }

      return (SIMD3(minX, minY, minZ), SIMD3(maxX, maxY, maxZ))
    }

    /// Bins each instance's bounds into caster cells, keyed by the sum of the instances' matrix hashes.
    private func addCasterCells(_ draw: Akari.Geom.Recorder.InstanceDraw,
                                lo: SIMD3<Float>,
                                hi: SIMD3<Float>,
                                cellSize: Float,
                                into cells: inout [SIMD3<Int32>: (min: SIMD3<Float>, max: SIMD3<Float>, key: UInt64)],
                                protoMin: inout SIMD3<Float>,
                                protoMax: inout SIMD3<Float>)
    {
      let (minX, minY, minZ, maxX, maxY, maxZ) = (lo.x, lo.y, lo.z, hi.x, hi.y, hi.z)
      draw.transforms.withUnsafeBufferPointer
      { m in
        for i in 0 ..< draw.count
        {
          let o = i * 16
          let m0 = m[o]
          let m1 = m[o + 1]
          let m2 = m[o + 2]
          let m4 = m[o + 4]
          let m5 = m[o + 5]
          let m6 = m[o + 6]
          let m8 = m[o + 8]
          let m9 = m[o + 9]
          let m10 = m[o + 10]
          let m12 = m[o + 12]
          let m13 = m[o + 13]
          let m14 = m[o + 14]
          var instanceMin = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
          var instanceMax = SIMD3<Float>(repeating: -.greatestFiniteMagnitude)
          for corner in 0 ..< 8
          {
            let px = corner & 1 == 0 ? minX : maxX
            let py = corner & 2 == 0 ? minY : maxY
            let pz = corner & 4 == 0 ? minZ : maxZ
            let wx = m0 * px + m4 * py + m8 * pz + m12
            let wy = m1 * px + m5 * py + m9 * pz + m13
            let wz = m2 * px + m6 * py + m10 * pz + m14
            instanceMin = pointwiseMin(instanceMin, SIMD3(wx, wy, wz))
            instanceMax = pointwiseMax(instanceMax, SIMD3(wx, wy, wz))
          }

          var instanceKey: UInt64 = 14_695_981_039_346_656_037
          for k in 0 ..< 16
          {
            instanceKey = (instanceKey ^ UInt64(m[o + k].bitPattern)) &* 1_099_511_628_211
          }

          let center = ((instanceMin + instanceMax) * 0.5 / cellSize).rounded(.down)
          let cell = center.x.isFinite
            && center.y.isFinite
            && center.z.isFinite
            ? SIMD3<Int32>(pointwiseMax(pointwiseMin(center, SIMD3(repeating: 1e9)), SIMD3(repeating: -1e9)))
            : .zero
          let entry = cells[cell] ?? (instanceMin, instanceMax, 0)

          // Because the hashes are summed, the order a set keeps its instances in doesn't change the key.
          cells[cell] = (pointwiseMin(entry.min, instanceMin), pointwiseMax(entry.max, instanceMax), entry.key &+ instanceKey)
          protoMin = pointwiseMin(protoMin, instanceMin)
          protoMax = pointwiseMax(protoMax, instanceMax)
        }
      }
    }

    /// Records the draw's instance set, extending the open run it continues or starting a new one.
    private func addInstanceGroup(_ draw: Akari.Geom.Recorder.InstanceDraw,
                                  indexCount: Int,
                                  lo: SIMD3<Float>,
                                  hi: SIMD3<Float>)
    {
      let (minX, minY, minZ, maxX, maxY, maxZ) = (lo.x, lo.y, lo.z, hi.x, hi.y, hi.z)
      if instanceSets[draw.key] == nil { instanceSets[draw.key] = draw.transforms }
      if let live = draw.livePrototype { liveSets[draw.key] = live }
      drawnInstances[draw.key] = max(drawnInstances[draw.key] ?? 0, draw.count)

      // A run of prototypes that draw the same instances at the same level is one draw.
      let run = SIMD4(draw.key,
                      UInt64(draw.lod.x.bitPattern),
                      UInt64(draw.lod.y.bitPattern),
                      draw.bounds.map { $0.reduce(14_695_981_039_346_656_037) { ($0 ^ UInt64($1.bitPattern)) &* 1_099_511_628_211 } } ?? 0)
      if let open = openRuns[run],
         instanceGroups[open].count == draw.count,
         instanceGroups[open].indexStart + instanceGroups[open].indexCount == iOff
      {
        let last = instanceGroups[open]
        instanceGroups[open].indexCount += indexCount
        if draw.bounds != nil { return }
        instanceGroups[open].bounds = [
          min(last.bounds[0], minX),
          min(last.bounds[1], minY),
          min(last.bounds[2], minZ),
          max(last.bounds[3], maxX),
          max(last.bounds[4], maxY),
          max(last.bounds[5], maxZ),
        ]
        return
      }

      openRuns[run] = instanceGroups.count
      instanceGroups.append(InstanceGroup(indexStart: iOff,
                                          indexCount: indexCount,
                                          set: draw.key,
                                          count: draw.count,
                                          bounds: draw.bounds ?? [
                                            minX,
                                            minY,
                                            minZ,
                                            maxX,
                                            maxY,
                                            maxZ,
                                          ],
                                          lod: draw.lod))
    }

    private func appendFaces(_ faces: UnsafeBufferPointer<UInt32>,
                             triangles: Int)
    {
      guard ptexFaces != nil else { return }
      if faces.count == triangles { triangleFaces += faces } else
      {
        triangleFaces += repeatElement(.max,
                                       count: triangles)
      }
    }

    /// A flush's bytes, written to the geometry cache where it has room, and otherwise kept in memory.
    fileprivate enum Bytes
    {
      case packed(Akari.Geom.GeometryCache.Slice)
      case memory([UInt8])

      init(_ bytes: UnsafeRawBufferPointer)
      {
        if let slice = Akari.Geom.GeometryCache.shared.pack([bytes]) { self = .packed(slice) } else { self = .memory(Array(bytes)) }
      }

      /// The size in bytes, which a file rounds up to whole pages.
      var count: Int
      {
        switch self
        {
          case let .packed(slice): slice.length
          case let .memory(bytes): bytes.count
        }
      }

      func buffer(_ usage: GLuint) -> GLuint
      {
        switch self
        {
          case let .packed(slice):
            return Akari.Geom.GeometryCache.shared.buffer(usage: usage | LGL_BUFFER_CAPTURE_ADOPT, slice)
          case let .memory(bytes):
            let buffer = gl.createBuffer(usage: usage | LGL_BUFFER_MAP_WRITE | LGL_BUFFER_CAPTURE_ADOPT,
                                         sizeBytes: GLsizei(bytes.count))
            bytes.withUnsafeBytes
            {
              gl.mapBuffer(buffer)?.copyMemory(from: $0.baseAddress!,
                                               byteCount: $0.count)
            }
            return buffer
        }
      }
    }

    /// One filled buffer pair and its draws, sealed on any thread and recorded on the render thread.
    public struct Flush: @unchecked Sendable
    {
      fileprivate var vertices: Bytes
      fileprivate var indices: Bytes
      fileprivate var chunks: [(range: Range<Int>, bounds: ArraySlice<Float>, prims: Set<Int32>)]
      fileprivate var groups: [InstanceGroup]
      fileprivate var sets: [(key: UInt64, transforms: Bytes?, live: (path: String, transforms: Akari.Geom.Matrices)?)]
      fileprivate var triangleFaces: [UInt32]

      /// The prims in each draw. An instanced flush gives none.
      var drawPrims: [Set<Int32>]
      {
        chunks.map(\.prims)
      }
    }

    /// What a batch made with `defers` set leaves for `record`, rather than drawing as it fills.
    public private(set) var flushes: [Flush] = []
    private var defers = false

    /// Keeps each flush in `flushes` for a later `record`, so filling the batch makes no GL calls.
    public func deferDraws()
    {
      defers = true
    }

    /// Hands the filled buffers to the capture with one draw per chunk, and resets for the next batch.
    public func draw()
    {
      guard let flush = seal() else { return }
      if defers { flushes.append(flush) } else
      {
        Self.record(flush,
                    instanced: instanced,
                    ptexFaces: ptexFaces)
      }
    }

    /// Takes the filled buffers and their draws, writes the bytes out, and resets for the next batch.
    private func seal() -> Flush?
    {
      guard vOff > 0, let vertBuf, let idxBuf else { return nil }

      var chunks: [(range: Range<Int>, bounds: ArraySlice<Float>, prims: Set<Int32>)] = []
      if !instanced
      {
        for (c, start) in chunkStarts.enumerated()
        {
          let end = c + 1 < chunkStarts.count ? chunkStarts[c + 1] : iOff
          if end > start { chunks.append((start ..< end, chunkBounds[c * 6 ..< c * 6 + 6], chunkPrims[c])) }
        }
      }

      let sets = instanceSets.map
      { key, transforms -> (key: UInt64, transforms: Bytes?, live: (path: String, transforms: Akari.Geom.Matrices)?) in
        if let live = liveSets[key] { return (key, nil, (live, transforms)) }
        let floats = min(transforms.count, (drawnInstances[key] ?? 0) * 16)
        return (key, transforms.withUnsafeBytes { Bytes(UnsafeRawBufferPointer(rebasing: $0[0 ..< floats * MemoryLayout<Float>.stride])) }, nil)
      }

      let flush = Flush(vertices: Bytes(UnsafeRawBufferPointer(start: vertBuf,
                                                               count: vOff * MemoryLayout<Float>.stride)),
                        indices: Bytes(UnsafeRawBufferPointer(start: idxBuf,
                                                              count: iOff * MemoryLayout<Int32>.stride)),
                        chunks: chunks,
                        groups: instanceGroups,
                        sets: sets,
                        triangleFaces: triangleFaces)

      vOff = 0
      iOff = 0
      chunkStarts = [0]
      chunkBounds = Self.emptyBounds
      chunkPrims = [[]]
      triangleFaces.removeAll(keepingCapacity: true)
      instanceGroups.removeAll(keepingCapacity: true)
      instanceSets.removeAll(keepingCapacity: true)
      liveSets.removeAll(keepingCapacity: true)
      drawnInstances.removeAll(keepingCapacity: true)
      openRuns.removeAll(keepingCapacity: true)
      return flush
    }

    /// Points the next draw at its triangles' faces, when any of them stream or have edges to leave out.
    private static func drawFaces(_ indices: Range<Int>,
                                  _ flush: Flush,
                                  _ ptexFaces: PtexFaces?)
    {
      guard let ptexFaces, indices.upperBound / 3 <= flush.triangleFaces.count else { return }
      let faces = flush.triangleFaces[indices.lowerBound / 3 ..< indices.upperBound / 3]
      guard faces.contains(where: { $0 != .max }) else { return }
      labgl.captureNextDrawBase(ptexFaces.add(faces))
    }

    /// The buffers a flush was recorded with, and the indices each of its draws covers.
    struct Recorded
    {
      var vertices: GLuint
      var vertexCount: Int
      var indices: GLuint
      var chunks: [Range<Int>]
      var streamsFaces: Bool

      var triangles: Int
      {
        chunks.reduce(0) { $0 + $1.count } / 3
      }
    }

    /// Records draws of `triangles`, whose indices are in `indices`, into the recording capture.
    static func record(_ triangles: [Range<Int>],
                       of indices: GLuint,
                       vertices: GLuint)
    {
      bind(vertices: vertices, indices: indices)

      for range in triangles
      {
        gl.drawElements(mode: GL_TRIANGLES,
                        count: Int32(range.count * 3),
                        type: GL_UNSIGNED_INT,
                        indices: .init(bitPattern: range.lowerBound * 3 * MemoryLayout<Int32>.stride))
      }

      unbind()
    }

    /// Hands a buffer pair to the recording capture and points the vertex arrays at it.
    private static func bind(vertices vb: GLuint,
                             indices ib: GLuint)
    {
      // Unmapping is where the recording capture takes the buffers over.
      gl.unmapBuffer(vb)
      gl.unmapBuffer(ib)

      gl.bindBuffer(target: GL_ARRAY_BUFFER, buffer: vb)
      gl.bindBuffer(target: GL_ELEMENT_ARRAY_BUFFER, buffer: ib)

      gl.enableClientState(GL_VERTEX_ARRAY)
      gl.enableClientState(GL_COLOR_ARRAY)
      gl.enableClientState(GL_TEXTURE_COORD_ARRAY)
      gl.enableClientState(GL_NORMAL_ARRAY)

      // These are float offsets into the interleaved vertex that `append` writes.
      let stride = GLsizei(Self.vertexStride)
      let floatBytes = MemoryLayout<Float>.stride
      gl.vertexPointer(size: 4,
                       type: GL_FLOAT,
                       stride: stride,
                       pointer: .init(bitPattern: 0 * floatBytes))
      gl.colorPointer(size: 4,
                      type: GL_FLOAT,
                      stride: stride,
                      pointer: .init(bitPattern: 4 * floatBytes))
      gl.texCoordPointer(size: 2,
                         type: GL_FLOAT,
                         stride: stride,
                         pointer: .init(bitPattern: 8 * floatBytes))
      gl.normalPointer(type: GL_FLOAT,
                       stride: stride,
                       pointer: .init(bitPattern: 10 * floatBytes))
    }

    private static func unbind()
    {
      gl.disableClientState(GL_NORMAL_ARRAY)
      gl.disableClientState(GL_TEXTURE_COORD_ARRAY)
      gl.disableClientState(GL_COLOR_ARRAY)
      gl.disableClientState(GL_VERTEX_ARRAY)

      gl.bindBuffer(target: GL_ARRAY_BUFFER, buffer: 0)
      gl.bindBuffer(target: GL_ELEMENT_ARRAY_BUFFER, buffer: 0)
    }

    /// Records a sealed flush's buffers and draws into the recording capture.
    @discardableResult
    static func record(_ flush: Flush,
                       instanced: Bool,
                       ptexFaces: PtexFaces?) -> Recorded
    {
      let vb = flush.vertices.buffer(LGL_BUFFER_VERTEX)
      let ib = flush.indices.buffer(LGL_BUFFER_INDEX)
      bind(vertices: vb, indices: ib)

      if instanced
      {
        var handles: [UInt64: GLuint] = [:]
        for set in flush.sets
        {
          let handle = gl.genInstanceTransforms(count: 1)
          guard handle != 0 else { continue }
          if let live = set.live
          {
            // The buffer is shared and mapped, so the capture adopts it and its writer moves the instances in place.
            let bytes = live.transforms.count * MemoryLayout<Float>.stride
            let buffer = gl.createBuffer(usage: LGL_BUFFER_COMPUTE_READ | LGL_BUFFER_MAP_WRITE | LGL_BUFFER_CAPTURE_ADOPT,
                                         sizeBytes: GLsizei(bytes))
            if buffer != 0, let base = gl.mapBuffer(buffer)
            {
              live.transforms.withUnsafeBytes { base.copyMemory(from: $0.baseAddress!, byteCount: bytes) }
              gl.unmapBuffer(buffer)
              Akari.LiveInstances.publish(live.path, base: base)
              gl.instanceTransformsBuffer(handle, buffer: buffer)
            }
            else
            {
              live.transforms.withUnsafeBufferPointer
              {
                gl.instanceTransformsData(handle: handle,
                                          size: GLsizei(bytes),
                                          transforms: $0.baseAddress,
                                          cullRadius: 0,
                                          usage: GL_STATIC_DRAW)
              }
            }

            handles[set.key] = handle
            continue
          }

          switch set.transforms
          {
            case let .packed(slice):
              // The buffer is read in place from a file, so the capture keeps the buffer instead of a copy.
              let file = Akari.Geom.GeometryCache.shared.buffer(usage: LGL_BUFFER_COMPUTE_READ | LGL_BUFFER_CAPTURE_ADOPT,
                                                                slice)
              gl.unmapBuffer(file)
              gl.instanceTransformsBuffer(handle, buffer: file)
            case let .memory(bytes):
              bytes.withUnsafeBytes
              {
                gl.instanceTransformsData(handle: handle,
                                          size: GLsizei($0.count),
                                          transforms: $0.baseAddress?.assumingMemoryBound(to: Float.self),
                                          cullRadius: 0,
                                          usage: GL_STATIC_DRAW)
              }
            case nil:
              continue
          }

          handles[set.key] = handle
        }

        for group in flush.groups
        {
          guard let handle = handles[group.set] else { continue }
          group.bounds.withUnsafeBufferPointer { labgl.captureNextDrawBounds($0.baseAddress!) }
          if group.lod != SIMD2(0, .infinity) { labgl.captureNextDrawLod(group.lod.x, group.lod.y) }
          drawFaces(group.indexStart ..< group.indexStart + group.indexCount, flush, ptexFaces)
          gl.instancedDrawElements(handle: handle,
                                   mode: GL_TRIANGLES,
                                   count: Int32(group.indexCount),
                                   type: GL_UNSIGNED_INT,
                                   indices: .init(bitPattern: group.indexStart * MemoryLayout<Int32>.stride),
                                   drawCount: Int32(group.count))
        }

        for var handle in handles.values
        {
          gl.deleteInstanceTransforms(count: 1, handles: &handle)
        }
      }
      else
      {
        for chunk in flush.chunks
        {
          Array(chunk.bounds).withUnsafeBufferPointer { labgl.captureNextDrawBounds($0.baseAddress!) }
          drawFaces(chunk.range, flush, ptexFaces)
          gl.drawElements(mode: GL_TRIANGLES,
                          count: Int32(chunk.range.count),
                          type: GL_UNSIGNED_INT,
                          indices: .init(bitPattern: chunk.range.lowerBound * MemoryLayout<Int32>.stride))
        }
      }

      unbind()

      return Recorded(vertices: vb,
                      vertexCount: flush.vertices.count / Self.vertexStride,
                      indices: ib,
                      chunks: flush.chunks.map(\.range),
                      streamsFaces: ptexFaces != nil
                        && flush.triangleFaces.contains(where: PtexFaces.isStreamed))
    }
  }
}
