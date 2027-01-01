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
import LabGL

extension Akari.Geom.Deformer
{
  /// Cuts the moving meshes into small pieces for the shadows. A light next to a character sees a different part of it
  /// from each side, and without the pieces every side draws all of it.
  struct ShadowPieces
  {
    /// The corners one piece draws, and where its points are listed.
    struct Piece
    {
      var corners: Range<Int>
      var points: Range<Int>
    }

    var kernels = Akari.ComputeKernels<ShadowPiecesKernel>()
    /// The pieces of each laid out mesh.
    var ofMesh: [[Piece]] = []
    /// The points of every piece, each once.
    var points: [Int32] = []
    /// The recorded draw of the camera's capture that each drawn piece belongs to.
    var draws: [Int] = []

    var pointList: GLuint = 0
    /// Where each drawn piece's points start, how many it has, and its draw.
    var table: GLuint = 0
    var bounds: GLuint = 0

    /// The bounds are older than the vertices.
    var isStale = true
    /// The draws left out of the bounds that were written last.
    var hidden: [Int] = []

    /// How many pieces a mesh with this many corners is cut into.
    static func count(ofCorners corners: Int) -> Int
    {
      max(Int((Double(corners) / Double(Akari.Geom.Batch.chunkIndices)).rounded()), 1)
    }

    /// Lets go of the layout and keeps the kernels.
    mutating func releaseBuffers()
    {
      for buffer in [
        pointList,
        table,
        bounds,
      ] where buffer != 0
      {
        gl.deleteBuffer(buffer)
      }

      let kernels = kernels
      self = ShadowPieces()
      self.kernels = kernels
    }
  }

  enum ShadowPiecesKernel: Akari.ComputeKernelName
  {
    case bounds

    static let label = "shadow-pieces"

    var glsl: String
    {
      ""
    }

    var msl: String
    {
      boundsMSL
    }

    var threadgroup: SIMD3<Int>
    {
      SIMD3(boundsLanes, 1, 1)
    }
  }

  /// The threads that share one piece's points.
  private static let boundsLanes = 512
  /// The fewest threads that any GPU runs side by side as one SIMD group.
  private static let narrowestGroup = 4

  /// Adds the shadow triangles of `block`, whose points start at `pointBase`, piece by piece.
  func appendShadow(_ block: Block,
                    pointBase: Int32)
  {
    let triangles = block.triCount
    let count = block.nearbyFirst.isEmpty ? 1 : ShadowPieces.count(ofCorners: triangles * 3)
    var listedBy = [Int32](repeating: -1, count: block.pointCount)
    var pieces: [ShadowPieces.Piece] = []

    arrays.shadow.reserveCapacity(arrays.shadow.count + triangles * 3)
    for piece in 0 ..< count
    {
      let firstCorner = arrays.shadow.count
      let firstPoint = shadowPieces.points.count
      for place in piece * triangles / count ..< (piece + 1) * triangles / count
      {
        let triangle = block.nearbyFirst.isEmpty ? place : Int(block.nearbyFirst[place])
        for k in 0 ..< 3
        {
          let point = block.faces[triangle * 4 + k]
          guard point >= 0
          else
          {
            arrays.shadow.append(0)
            continue
          }

          arrays.shadow.append(point + pointBase)
          if listedBy[Int(point)] != Int32(piece)
          {
            listedBy[Int(point)] = Int32(piece)
            shadowPieces.points.append(point + pointBase)
          }
        }
      }

      pieces.append(.init(corners: firstCorner ..< arrays.shadow.count,
                          points: firstPoint ..< shadowPieces.points.count))
    }

    shadowPieces.ofMesh.append(pieces)
  }

  /// Records a draw for each piece of the meshes that aren't hidden, and lists the pieces for the kernel that bounds
  /// them.
  func recordShadow(into capture: OpaquePointer)
  {
    var pieces: [ShadowPieces.Piece] = []
    shadowPieces.draws = []
    var draw = 0
    for (index, mesh) in meshes.enumerated() where !undrawn.contains(mesh.key)
    {
      for piece in shadowPieces.ofMesh[index]
      {
        pieces.append(piece)
        shadowPieces.draws.append(draw)
      }

      draw += 1
    }

    buffers.shadowVertices = record(into: capture,
                                    vertexCount: pointCount,
                                    indices: arrays.shadow,
                                    draws: pieces.map(\.corners))
    layOutBounds(of: pieces)
  }

  /// Makes the buffers that the bounds are worked out from.
  private func layOutBounds(of pieces: [ShadowPieces.Piece])
  {
    for buffer in [
      shadowPieces.pointList,
      shadowPieces.table,
      shadowPieces.bounds,
    ] where buffer != 0
    {
      gl.deleteBuffer(buffer)
    }

    shadowPieces.pointList = 0
    shadowPieces.table = 0
    shadowPieces.bounds = 0
    shadowPieces.isStale = true
    if shadowPieces.kernels.isEmpty
    {
      shadowPieces.kernels = .precompile()
      _ = shadowPieces.kernels.wait()
    }

    guard shadowPieces.kernels.allBuilt, !pieces.isEmpty else { return }

    shadowPieces.pointList = upload(shadowPieces.points)
    shadowPieces.table = upload(zip(pieces, shadowPieces.draws).map
    {
      SIMD4<UInt32>(UInt32($0.points.lowerBound),
                    UInt32($0.points.count),
                    UInt32($1),
                    0)
    })
    shadowPieces.bounds = gl.createBuffer(usage: LGL_BUFFER_COMPUTE_READ | LGL_BUFFER_COMPUTE_WRITE,
                                          sizeBytes: GLsizei(pieces.count * 6 * MemoryLayout<Float>.stride))
  }

  private func upload(_ values: [some Any]) -> GLuint
  {
    values.withUnsafeBytes
    { bytes in
      let buffer = gl.createBuffer(usage: LGL_BUFFER_COMPUTE_READ | LGL_BUFFER_MAP_WRITE,
                                   sizeBytes: GLsizei(max(bytes.count, 16)))
      guard buffer != 0, let base = bytes.baseAddress else { return buffer }

      gl.mapBuffer(buffer)?.copyMemory(from: base, byteCount: bytes.count)
      gl.unmapBuffer(buffer)
      return buffer
    }
  }

  /// The prim of each draw of the shadow capture.
  var shadowDrawPrims: [Int32]
  {
    guard shadowCapture != nil else { return drawPrims }
    guard let last = shadowPieces.draws.last, last < drawPrims.count else { return [] }
    return shadowPieces.draws.map { drawPrims[$0] }
  }

  /// The bounds of each draw of the shadow capture. The glass is put where no light sees it when its shadow comes from
  /// somewhere else.
  func shadowBounds(leavingOutGlass: Bool) -> Akari.ShadowAtlas.DrawBounds
  {
    let hidden = leavingOutGlass ? glassDrawIndices : []
    let pieces = shadowPieces.draws.count
    guard
      shadowPieces.bounds != 0,
      shadowPieces.table != 0,
      shadowPieces.pointList != 0,
      buffers.shadowVertices != 0,
      !buffers.glassDraws.isEmpty,
      buffers.glassDraws[cursor] != 0
    else
    {
      // Each piece takes the bounds of its whole mesh.
      let left = Set(hidden)
      return .values(shadowPieces.draws.flatMap
      {
        left.contains($0)
          || ($0 + 1) * 6 > drawBounds.count ? Self.nowhere : Array(drawBounds[$0 * 6 ..< $0 * 6 + 6])
      })
    }

    if shadowPieces.isStale || hidden != shadowPieces.hidden
    {
      let kernel = shadowPieces.kernels[.bounds]
      kernel.set(.params, SIMD4<Int32>(leavingOutGlass ? 1 : 0,
                                       0,
                                       0,
                                       0))
      kernel.bind(shadowPieces.table,
                  shadowPieces.pointList,
                  buffers.shadowVertices,
                  buffers.glassDraws[cursor],
                  shadowPieces.bounds)
      kernel.dispatch(pieces)
      shadowPieces.isStale = false
      shadowPieces.hidden = hidden
    }

    return .buffer(shadowPieces.bounds)
  }

  /// Bounds each piece by its points, with a little room for the rounding of the views they are drawn in.
  private static let boundsMSL = """
    #include <metal_stdlib>
    using namespace metal;
    struct U { int4 params; };
    kernel void compute_main(constant U& u [[buffer(0)]],
                             const device uint4* pieces [[buffer(1)]],
                             const device int* piece_points [[buffer(2)]],
                             const device float* verts [[buffer(3)]],
                             const device uint* glass [[buffer(4)]],
                             device float* bounds [[buffer(5)]],
                             uint piece [[threadgroup_position_in_grid]],
                             uint lane [[thread_index_in_threadgroup]],
                             uint group [[simdgroup_index_in_threadgroup]],
                             uint groups [[simdgroups_per_threadgroup]])
    {
      threadgroup float3 lows[\(boundsLanes / narrowestGroup)];
      threadgroup float3 highs[\(boundsLanes / narrowestGroup)];
      uint4 info = pieces[piece];
      float3 lo = float3(1e30), hi = float3(-1e30);
      for (uint k = lane; k < info.y; k += \(boundsLanes)u)
      {
        const device float* v = verts + piece_points[info.x + k] * \(Akari.Geom.Batch.vertexStride / 4);
        float3 p = float3(v[0], v[1], v[2]);
        lo = min(lo, p);
        hi = max(hi, p);
      }
      lo = simd_min(lo);
      hi = simd_max(hi);
      if (simd_is_first())
      {
        lows[group] = lo;
        highs[group] = hi;
      }
      threadgroup_barrier(mem_flags::mem_threadgroup);
      if (lane != 0u) return;

      for (uint k = 0u; k < groups; ++k)
      {
        lo = min(lo, lows[k]);
        hi = max(hi, highs[k]);
      }
      // A hidden mesh collapses to a point and draws nothing.
      bool drawn = info.y != 0u && any(lo != hi) && (u.params.x == 0 || glass[info.z] == 0u);
      if (!drawn) { lo = float3(1e30); hi = lo; }
      else
      {
        float3 room = max(abs(lo), abs(hi)) * 1e-5;
        lo -= room;
        hi += room;
      }

      device float* b = bounds + piece * 6u;
      b[0] = lo.x; b[1] = lo.y; b[2] = lo.z;
      b[3] = hi.x; b[4] = hi.y; b[5] = hi.z;
    }
    """
}
