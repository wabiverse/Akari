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

extension Akari.LabFXEngine
{
  /// Lists the static triangles that touch a pixel, so the view never draws the rest. A dense scene seen from afar has
  /// millions of triangles that fall between the pixels, and each of them costs as much to set up as one that shows.
  ///
  /// The list keeps the order of the triangles, and it leaves out only what the rasterizer would have dropped, so the
  /// picture is the same with it or without it.
  struct VisibleTriangles
  {
    var kernels = Akari.ComputeKernels<VisibleTrianglesKernel>()
    /// Draws the listed triangles. Each buffer pair has a run of draws of falling size for either layer, and the ones
    /// that add up to its count are kept.
    var capture: LabGLCaptureBuffer?
    var parts: [Part] = []

    /// Where each group of triangles starts, how many it holds and the static draw it belongs to.
    var groups: GLuint = 0
    /// A bit for each triangle of a group that shows, for the front layer and the back layer.
    var masks: GLuint = 0
    /// The position of every vertex on its own. Reading it out of the whole vertex takes six times the memory traffic,
    /// which is most of what listing the triangles costs.
    var positions: GLuint = 0
    var copiedPositions = false
    /// The triangles listed ahead of each block of groups.
    var blocks: GLuint = 0
    /// What the kernels know of each part.
    var info: GLuint = 0
    /// The triangles each part lists, for either layer.
    var totals: GLuint = 0
    /// The indices of the listed triangles, which the capture owns once it has recorded them.
    var indices: GLuint = 0
    var ownsIndices = true
    /// Which of the capture's draws to keep, for the front layer and then the back layer.
    var kept: GLuint = 0
    /// Which static draws still have to be drawn whole.
    var whole: GLuint = 0

    var blockCount = 0
    var drawCount = 0
    var staticDraws = 0
    /// The recording of the static capture that the lists were laid out for.
    var generation: UInt64 = .max
    /// The list holds this frame's triangles.
    var encoded = false

    /// One vertex and index buffer pair of the static capture.
    struct Part
    {
      var vertices: GLuint
      var firstVertex: Int
      var vertexCount: Int
      var indices: GLuint
      var firstGroup: Int
      var groupCount: Int
    }
  }

  enum VisibleTrianglesKernel: Akari.ComputeKernelName
  {
    case copyPositions
    case classify
    case sum
    case place
    case gather

    static let label = "visible-triangles"

    var msl: String
    {
      switch self
      {
        case .copyPositions: copyPositionsMSL
        case .classify: classifyTrianglesMSL
        case .sum: sumTrianglesMSL
        case .place: placeTrianglesMSL
        case .gather: gatherTrianglesMSL
      }
    }

    var threadgroup: SIMD3<Int>
    {
      self == .place ? SIMD3(1, 1, 1) : SIMD3(64, 1, 1)
    }
  }

  /// The capture's slots for the triangles the view sees and for the ones that face away behind them.
  static let visibleFrontSlot: UInt32 = 0
  static let visibleBackSlot: UInt32 = 1

  /// Scenes with fewer triangles than this draw them all, since listing them would cost more than it saves.
  static let visibleTrianglesFrom = 1_000_000

  /// The triangles in a group, and the groups in a block.
  private static let groupSize = 64

  /// Lays out the lists for what the static capture just recorded.
  func layOutVisibleTriangles(_ recorded: [Akari.Geom.Batch.Recorded])
  {
    var visible = geometry.visible
    defer { geometry.visible = visible }

    release(&visible)

    let triangles = recorded.reduce(0) { $0 + $1.triangles }
    guard triangles >= Self.visibleTrianglesFrom, let staticCapture = geometry.staticCapture else { return }

    visible.generation = labgl.captureGeneration(staticCapture)

    if visible.kernels.isEmpty
    {
      visible.kernels = .precompile()
      _ = visible.kernels.wait()
    }

    guard visible.kernels.allBuilt else { return }

    var groups: [SIMD4<UInt32>] = []
    var info: [UInt32] = []
    var runs: [(part: Int, draws: [Range<Int>])] = []
    var draw = 0
    var room = 0
    var vertices = 0

    groups.reserveCapacity(triangles / Self.groupSize * 5 / 4)
    for (index, flush) in recorded.enumerated()
    {
      let firstGroup = groups.count
      let firstDraw = draw

      // A streamed texture finds its texels by a triangle's place in its draw, which a list would change.
      let lists = !flush.streamsFaces

      for chunk in flush.chunks
      {
        if lists
        {
          for start in stride(from: chunk.lowerBound,
                              to: chunk.upperBound,
                              by: Self.groupSize * 3)
          {
            groups.append(SIMD4(UInt32(start),
                                UInt32(min((chunk.upperBound - start) / 3, Self.groupSize)),
                                UInt32(draw),
                                0))
          }
        }

        draw += 1
      }

      let groupCount = groups.count - firstGroup
      while groups.count % Self.groupSize != 0
      {
        groups.append(.zero)
      }

      visible.parts.append(.init(vertices: flush.vertices,
                                 firstVertex: vertices,
                                 vertexCount: lists ? flush.vertexCount : 0,
                                 indices: flush.indices,
                                 firstGroup: firstGroup,
                                 groupCount: groupCount))

      if lists { vertices += flush.vertexCount }

      // There is room for half of the triangles or more. A part that shows more than its room is drawn whole.
      var top = 6
      while (2 << top) < flush.triangles / 2
      {
        top += 1
      }

      let sizes = (6 ... top).reversed().map { 1 << $0 }
      info += [
        UInt32(firstGroup / Self.groupSize),
        UInt32((groups.count - firstGroup) / Self.groupSize),
        UInt32(firstDraw),
        UInt32(draw - firstDraw),
        UInt32(room),
        UInt32(room + sizes.reduce(0, +)),
        UInt32(top),
        lists ? UInt32(visible.drawCount) : .max,
      ]

      guard lists else { continue }

      var draws: [Range<Int>] = []
      for size in sizes + sizes
      {
        draws.append(room ..< room + size)
        room += size
      }

      runs.append((index, draws))
      visible.drawCount += draws.count
    }

    visible.blockCount = groups.count / Self.groupSize
    visible.staticDraws = draw

    guard visible.drawCount > 0, let capture = labgl.captureCreate()
    else
    {
      visible.parts = []
      return
    }

    labgl.captureClear(capture)
    visible.capture = capture

    let written = LGL_BUFFER_COMPUTE_READ | LGL_BUFFER_COMPUTE_WRITE
    let word = MemoryLayout<UInt32>.size
    visible.groups = upload(groups)
    visible.info = upload(info)
    visible.masks = gl.createBuffer(usage: written, sizeBytes: GLsizei(groups.count * 4 * word))
    visible.positions = gl.createBuffer(usage: written, sizeBytes: GLsizei(vertices * 3 * word))
    visible.blocks = gl.createBuffer(usage: written, sizeBytes: GLsizei(visible.blockCount * 2 * word))
    visible.totals = gl.createBuffer(usage: written, sizeBytes: GLsizei(recorded.count * 2 * word))
    visible.kept = gl.createBuffer(usage: written, sizeBytes: GLsizei(visible.drawCount * 2 * word))
    visible.whole = gl.createBuffer(usage: written, sizeBytes: GLsizei(draw * word))
    visible.indices = gl.createBuffer(usage: written | LGL_BUFFER_INDEX | LGL_BUFFER_CAPTURE_ADOPT,
                                      sizeBytes: GLsizei(room * 3 * word))

    guard [
      visible.groups,
      visible.info,
      visible.masks,
      visible.positions,
      visible.blocks,
      visible.totals,
      visible.kept,
      visible.whole,
      visible.indices,
    ].allSatisfy({ $0 != 0 })
    else { return release(&visible) }

    print("[akari/triangles] \(triangles) static triangles in \(recorded.count) parts, "
      + "listed from \((vertices * 12) >> 20) MB of positions into \((room * 12) >> 20) MB")

    gl.bindTexture(target: GL_TEXTURE_2D, texture: 0)
    labgl.captureStart(capture)

    // The vertices stay the static capture's own. Buffer names are never used twice, so whichever capture lets go of
    // them last deletes nothing.
    for run in runs
    {
      Akari.Geom.Batch.record(run.draws,
                              of: visible.indices,
                              vertices: recorded[run.part].vertices)
    }

    labgl.captureStop()
    visible.ownsIndices = false
  }

  /// Makes a buffer that holds `values`.
  private func upload(_ values: [some Any]) -> GLuint
  {
    values.withUnsafeBytes
    { bytes in
      let buffer = gl.createBuffer(usage: LGL_BUFFER_COMPUTE_READ | LGL_BUFFER_MAP_WRITE,
                                   sizeBytes: GLsizei(bytes.count))
      guard buffer != 0, let base = bytes.baseAddress else { return 0 }

      gl.mapBuffer(buffer)?.copyMemory(from: base, byteCount: bytes.count)
      gl.unmapBuffer(buffer)
      return buffer
    }
  }

  /// Lets go of the lists and keeps the kernels.
  private func release(_ visible: inout VisibleTriangles)
  {
    if let capture = visible.capture { labgl.captureDestroy(capture) }

    for buffer in [
      visible.groups,
      visible.masks,
      visible.positions,
      visible.blocks,
      visible.info,
      visible.totals,
      visible.kept,
      visible.whole,
      visible.ownsIndices ? visible.indices : 0,
    ] where buffer != 0
    {
      gl.deleteBuffer(buffer)
    }

    let kernels = visible.kernels
    visible = VisibleTriangles()
    visible.kernels = kernels
  }

  func releaseVisibleTriangles()
  {
    release(&geometry.visible)
  }

  /// Lists the triangles of the static draws in `visibility` that touch a pixel, and returns which draws are left to
  /// draw whole. Returns nil when there are no lists, so every draw is.
  func encodeVisibleTriangles(among visibility: GLuint,
                              draws: Int,
                              viewProjection: Akari.Matrix4) -> GLuint?
  {
    var visible = geometry.visible
    visible.encoded = false
    defer { geometry.visible = visible }

    guard
      let capture = visible.capture,
      let recorded = geometry.staticCapture,
      visible.generation == labgl.captureGeneration(recorded),
      visible.staticDraws == draws
    else { return nil }

    if !visible.copiedPositions
    {
      let copy = visible.kernels[.copyPositions]
      for part in visible.parts where part.vertexCount > 0
      {
        copy.set(.params, SIMD4<Int32>(Int32(part.firstVertex),
                                       Int32(part.vertexCount),
                                       0,
                                       0))
        copy.bind(part.vertices, visible.positions)
        copy.dispatch((part.vertexCount + 63) / 64)
      }

      visible.copiedPositions = true
    }

    let classify = visible.kernels[.classify]
    for part in visible.parts where part.groupCount > 0
    {
      classify.set(.viewProj, viewProjection)
      classify.set(.screen, SIMD4<Float>(Float(sizes.render.width),
                                         Float(sizes.render.height),
                                         0,
                                         0))
      classify.set(.params, SIMD4<Int32>(Int32(part.firstGroup),
                                         Int32(part.firstVertex),
                                         0,
                                         0))
      classify.bind(visible.positions,
                    part.indices,
                    visible.groups,
                    visibility,
                    visible.masks)
      classify.dispatch(part.groupCount)
    }

    let sum = visible.kernels[.sum]
    sum.set(.params, SIMD4<Int32>(Int32(visible.blockCount),
                                  0,
                                  0,
                                  0))
    sum.bind(visible.masks, visible.blocks)
    sum.dispatch((visible.blockCount + 63) / 64)

    let place = visible.kernels[.place]
    place.set(.params, SIMD4<Int32>(Int32(visible.drawCount),
                                    0,
                                    0,
                                    0))
    place.bind(visible.info,
               visible.blocks,
               visible.totals,
               visible.kept,
               visible.whole,
               visibility,
               visible.indices)
    place.dispatch(visible.parts.count)

    let gather = visible.kernels[.gather]
    for (index, part) in visible.parts.enumerated() where part.groupCount > 0
    {
      gather.set(.params, SIMD4<Int32>(Int32(index),
                                       Int32(part.firstGroup),
                                       0,
                                       0))
      gather.bind(part.indices,
                  visible.groups,
                  visible.masks,
                  visible.blocks,
                  visible.info,
                  visible.totals,
                  visible.indices)
      gather.dispatch((part.groupCount + Self.groupSize - 1) / Self.groupSize)
    }

    let front = labgl.captureEncodeCulled(capture,
                                          visibility: visible.kept,
                                          offset: 0,
                                          slot: Self.visibleFrontSlot,
                                          instanceStride: 0) != 0
    let back = labgl.captureEncodeCulled(capture,
                                         visibility: visible.kept,
                                         offset: Int32(visible.drawCount * MemoryLayout<UInt32>.size),
                                         slot: Self.visibleBackSlot,
                                         instanceStride: 0) != 0
    visible.encoded = front && back
    return visible.encoded ? visible.whole : nil
  }

  /// Draws the listed triangles into the gbuffer, after the draws that were left whole.
  func renderVisibleTriangles()
  {
    guard geometry.visible.encoded, let capture = geometry.visible.capture else { return }

    runtime.setMeshCapture(.meshStatic, buffer: capture)
    runtime.setMeshCaptureCulledSlot(.meshStatic, slot: Int32(Self.visibleFrontSlot))
    runtime.renderPass(.geometry)
    runtime.setMeshCapture(.meshStatic, buffer: geometry.staticCapture)
  }

  /// Draws the triangles listed for one layer.
  func drawVisibleTriangles(slot: UInt32)
  {
    guard geometry.visible.encoded, let capture = geometry.visible.capture else { return }
    labgl.capturePlaybackIndirectCulled(capture, slot: slot)
  }

  /// Copies each vertex's position out of the static capture's vertices.
  private static let copyPositionsMSL = """
    #include <metal_stdlib>
    using namespace metal;
    struct U { int4 params; };
    kernel void compute_main(constant U& u [[buffer(0)]],
                             device const float* vertices [[buffer(1)]],
                             device packed_float3* positions [[buffer(2)]],
                             uint vertex_id [[thread_position_in_grid]])
    {
      if (int(vertex_id) >= u.params.y) return;
      device const float* v = vertices + vertex_id * \(Akari.Geom.Batch.vertexFloats)u;
      positions[uint(u.params.x) + vertex_id] = packed_float3(v[0], v[1], v[2]);
    }
    """

  /// Marks the triangles of a group that touch a pixel. The slack around each triangle covers the rasterizer's own
  /// rounding, and a triangle that reaches behind the eye is always kept.
  private static let classifyTrianglesMSL = """
    #include <metal_stdlib>
    using namespace metal;
    struct U { float4x4 viewProj; float4 screen; int4 params; };

    kernel void compute_main(constant U& u [[buffer(0)]],
                             device const packed_float3* positions [[buffer(1)]],
                             device const uint* indices [[buffer(2)]],
                             device const uint4* groups [[buffer(3)]],
                             device const uint* visibility [[buffer(4)]],
                             device uint* masks [[buffer(5)]],
                             uint place [[threadgroup_position_in_grid]],
                             uint lane [[thread_index_in_threadgroup]])
    {
      threadgroup atomic_uint words[4];
      if (lane < 4u) atomic_store_explicit(&words[lane], 0u, memory_order_relaxed);
      threadgroup_barrier(mem_flags::mem_threadgroup);

      uint group = uint(u.params.x) + place;
      uint4 range = groups[group];
      bool front = lane < range.y && visibility[range.z] != 0u;
      bool back = front;
      if (front)
      {
        device const uint* corners = indices + range.x + lane * 3u;
        uint first = uint(u.params.y);
        float3 i = positions[first + corners[0]];
        float3 j = positions[first + corners[1]];
        float3 k = positions[first + corners[2]];
        float4 a = u.viewProj * float4(i, 1.0);
        float4 b = u.viewProj * float4(j, 1.0);
        float4 c = u.viewProj * float4(k, 1.0);
        float nearest = min(a.w, min(b.w, c.w));
        if (nearest > 1e-3)
        {
          float2 size = u.screen.xy;
          float2 p = (a.xy / a.w * 0.5 + 0.5) * size;
          float2 q = (b.xy / b.w * 0.5 + 0.5) * size;
          float2 r = (c.xy / c.w * 0.5 + 0.5) * size;

          // The vertex shader rounds its products in another order, by an amount that grows with the size of the terms.
          float3 reach = max(abs(i), max(abs(j), abs(k)));
          float4 terms = abs(u.viewProj[0]) * reach.x + abs(u.viewProj[1]) * reach.y
            + abs(u.viewProj[2]) * reach.z + abs(u.viewProj[3]);
          float slack = 0.02 + 1e-6 * max(terms.x, max(terms.y, terms.w)) * max(size.x, size.y) / nearest;
          float2 lo = min(p, min(q, r)) - slack;
          float2 hi = max(p, max(q, r)) + slack;

          // A pixel is covered by its center.
          bool missed = any(ceil(lo - 0.5) > floor(hi - 0.5)) || any(hi < 0.0) || any(lo > size);
          front = !missed;

          float2 along = q - p;
          float2 across = r - p;
          float area = along.x * across.y - along.y * across.x;
          float2 extent = hi - lo;
          back = front && !(area > 2.0 * slack * (extent.x + extent.y));
        }
      }

      uint bit = 1u << (lane & 31u);
      if (front) atomic_fetch_or_explicit(&words[lane >> 5u], bit, memory_order_relaxed);
      if (back) atomic_fetch_or_explicit(&words[2u + (lane >> 5u)], bit, memory_order_relaxed);
      threadgroup_barrier(mem_flags::mem_threadgroup);
      if (lane < 4u) masks[group * 4u + lane] = atomic_load_explicit(&words[lane], memory_order_relaxed);
    }
    """

  /// Counts the listed triangles of each block.
  private static let sumTrianglesMSL = """
    #include <metal_stdlib>
    using namespace metal;
    struct U { int4 params; };
    kernel void compute_main(constant U& u [[buffer(0)]],
                             device const uint4* masks [[buffer(1)]],
                             device uint2* blocks [[buffer(2)]],
                             uint block [[thread_position_in_grid]])
    {
      if (int(block) >= u.params.x) return;
      uint2 count = 0u;
      for (uint i = 0u; i < 64u; ++i)
      {
        uint4 bits = popcount(masks[block * 64u + i]);
        count += uint2(bits.x + bits.y, bits.z + bits.w);
      }
      blocks[block] = count;
    }
    """

  /// Where a listed triangle goes, which is in the largest draws first. The draws kept are the ones whose sizes add up
  /// to the count, rounded up to the smallest of them.
  private static let trianglePlaceMSL = """
    static uint rounded(uint count)
    {
      return (count + 63u) & ~63u;
    }

    static uint slotOf(uint at, uint count, uint top)
    {
      uint sizes = rounded(count);
      uint start = 0u;
      for (int bit = int(top); bit >= 6; --bit)
      {
        uint size = 1u << uint(bit);
        if ((sizes & size) != 0u)
        {
          if (at < size) return start + at;
          at -= size;
        }
        start += size;
      }
      return start;
    }
    """

  /// Turns the counts into places, and picks the draws that hold each part's list. A part with no room for its list
  /// leaves its draws whole.
  private static let placeTrianglesMSL = """
    #include <metal_stdlib>
    using namespace metal;
    struct U { int4 params; };
    \(trianglePlaceMSL)
    kernel void compute_main(constant U& u [[buffer(0)]],
                             device const uint* info [[buffer(1)]],
                             device uint2* blocks [[buffer(2)]],
                             device uint2* totals [[buffer(3)]],
                             device uint* kept [[buffer(4)]],
                             device uint* whole [[buffer(5)]],
                             device const uint* visibility [[buffer(6)]],
                             device packed_uint3* listed [[buffer(7)]],
                             uint part [[thread_position_in_grid]])
    {
      device const uint* p = info + part * 8u;
      uint2 count = 0u;
      for (uint block = p[0]; block < p[0] + p[1]; ++block)
      {
        uint2 here = blocks[block];
        blocks[block] = count;
        count += here;
      }

      uint top = p[6];
      bool lists = p[7] != 0xFFFFFFFFu && rounded(count.x) <= (2u << top) - 64u;
      totals[part] = lists ? count : uint2(0xFFFFFFFFu);
      for (uint draw = p[2]; draw < p[2] + p[3]; ++draw)
      {
        whole[draw] = lists ? 0u : visibility[draw];
      }
      if (p[7] == 0xFFFFFFFFu) return;

      uint draws = top - 5u;
      uint all = uint(u.params.x);
      for (uint layer = 0u; layer < 2u; ++layer)
      {
        uint size = lists ? count[layer] : 0u;
        for (uint i = 0u; i < draws; ++i)
        {
          uint draw = p[7] + layer * draws + i;
          kept[draw + layer * all] = (rounded(size) >> (top - i)) & 1u;
          kept[draw + (1u - layer) * all] = 0u;
        }

        // A triangle with one corner three times over draws nothing.
        for (uint at = size; at < rounded(size); ++at)
        {
          listed[p[4u + layer] + slotOf(at, size, top)] = packed_uint3(0u, 0u, 0u);
        }
      }
    }
    """

  /// Copies the indices of the listed triangles into place.
  private static let gatherTrianglesMSL = """
    #include <metal_stdlib>
    using namespace metal;
    struct U { int4 params; };
    \(trianglePlaceMSL)
    kernel void compute_main(constant U& u [[buffer(0)]],
                             device const uint* indices [[buffer(1)]],
                             device const uint4* groups [[buffer(2)]],
                             device const uint4* masks [[buffer(3)]],
                             device const uint2* blocks [[buffer(4)]],
                             device const uint* info [[buffer(5)]],
                             device const uint2* totals [[buffer(6)]],
                             device packed_uint3* listed [[buffer(7)]],
                             uint place [[threadgroup_position_in_grid]],
                             uint lane [[thread_index_in_threadgroup]])
    {
      uint part = uint(u.params.x);
      uint2 total = totals[part];
      if (total.x == 0xFFFFFFFFu) return;

      threadgroup uint2 counts[64];
      uint block = uint(u.params.y) / 64u + place;
      uint group = block * 64u + lane;
      uint4 mask = masks[group];
      uint4 bits = popcount(mask);
      counts[lane] = uint2(bits.x + bits.y, bits.z + bits.w);
      threadgroup_barrier(mem_flags::mem_threadgroup);

      uint2 at = blocks[block];
      for (uint i = 0u; i < lane; ++i)
      {
        at += counts[i];
      }

      device const uint* p = info + part * 8u;
      uint first = groups[group].x;
      for (uint word = 0u; word < 4u; ++word)
      {
        uint layer = word >> 1u;
        uint left = mask[word];
        while (left != 0u)
        {
          uint triangle = (word & 1u) * 32u + ctz(left);
          left &= left - 1u;
          device const uint* corners = indices + first + triangle * 3u;
          listed[p[4u + layer] + slotOf(at[layer], total[layer], p[6])] = packed_uint3(corners[0], corners[1], corners[2]);
          at[layer] += 1u;
        }
      }
    }
    """
}
