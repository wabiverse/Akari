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

extension Akari.ShadowAtlas
{
  /// Returns the pool page a packed tile owns.
  static let storePageFunction = """
    uint storePageOf(uint packed)
    {
      return ((packed >> 6u) & 127u) * \(pagePackRadix)u + (packed & 7u) + ((packed >> 3u) & 7u) * 8u;
    }
    """

  /// Returns whether a tile is waiting on a full redraw of its page.
  static let storeWaitsFunction = """
    bool storeWaits(uint packed)
    {
      uint resident = \(flagIsUsed | flagIsAllocated)u;
      return (packed & resident) == resident
        && (packed & \(flagDoUpdate)u) != 0u
        && (packed & \(flagIsRendered)u) == 0u;
    }
    """

  /// Returns whether a tile's static page holds what the static casters drew for it.
  static let storeHoldsFunction = """
    bool storeHolds(uint packed)
    {
      return (packed & \(flagIsAllocated)u) != 0u
        && ((packed & \(flagDoUpdate)u) == 0u || (packed & \(flagIsRendered)u) != 0u);
    }
    """

  /// The texel of a pool page this thread covers.
  static let storeTexelBody = """
      uint layer = page / \(pagesPerLayer)u;
      uint2 texel = uint2((page % \(pagesPerLayer)u) * \(pageResolution)u + gid.x, gid.y);
    """

  // MARK: restore

  /// A staged tile that is still waiting on its redraw takes the stored static page instead. With no dynamic casters in
  /// the scene, the page is all the tile holds, so it counts as drawn and shows this frame. Otherwise the dynamic
  /// casters draw over it.
  static let storeRestoreBody = """
      if (gid >= uint(u_params.x)) return;
      uint tile = staged[gid * 2u];
      uint packed = tiles_buf[tile];
      if (!storeWaits(packed)) return;

      // The check run leaves the tile to redraw, and compares the two afterwards.
      if (u_params.y == 0)
      {
        tiles_buf[tile] = u_params.z != 0
          ? (packed & ~\(flagDoUpdate | flagDynamicUpdate)u) | \(flagIsRendered)u
          : (packed & ~\(flagDoUpdate)u) | \(flagDynamicUpdate)u;
      }
    """

  static let storeRestoreGLSL = """
    #version 430
    layout(local_size_x = 64, local_size_y = 1, local_size_z = 1) in;
    layout(std430, binding = 0) buffer Tiles { uint tiles_buf[]; };
    layout(std430, binding = 1) buffer Staged { uint staged[]; };
    layout(std430, binding = 2) buffer RestoreList { uint restore_list[]; };
    layout(std430, binding = 3) buffer RestoreArgs { uint restore_args[]; };
    uniform ivec4 u_params;
    #define uint2 uvec2
    \(storePageFunction)
    \(storeWaitsFunction)
    void main()
    {
      uint gid = gl_GlobalInvocationID.x;
      \(storeRestoreBody)
      uint n = atomicAdd(restore_args[2], 1u);
      restore_list[n * 4u] = tile;
      restore_list[n * 4u + 1u] = storePageOf(packed);
      restore_list[n * 4u + 2u] = staged[gid * 2u + 1u];
    }
    """

  static let storeRestoreMSL = """
    #include <metal_stdlib>
    using namespace metal;
    struct U { int4 params; };
    \(storePageFunction)
    \(storeWaitsFunction)
    kernel void compute_main(constant U& u [[buffer(0)]],
                             device uint* tiles_buf [[buffer(1)]],
                             device const uint* staged [[buffer(2)]],
                             device uint* restore_list [[buffer(3)]],
                             device atomic_uint* restore_args [[buffer(4)]],
                             uint gid [[thread_position_in_grid]])
    {
      int4 u_params = u.params;
      \(storeRestoreBody)
      uint n = atomic_fetch_add_explicit(&restore_args[2], 1u, memory_order_relaxed);
      restore_list[n * 4u] = tile;
      restore_list[n * 4u + 1u] = storePageOf(packed);
      restore_list[n * 4u + 2u] = staged[gid * 2u + 1u];
    }
    """

  /// Copies each restored tile's staged page into its static page and its shown page. A dynamic draw later copies over
  /// the shown one.
  static let storeRestoreCopyGLSL = """
    #version 430
    layout(local_size_x = 16, local_size_y = 16, local_size_z = 1) in;
    layout(std430, binding = 0) buffer RestoreList { uint restore_list[]; };
    layout(r32ui, binding = 0) uniform readonly uimage2DArray u_staging;
    layout(r32ui, binding = 1) uniform writeonly uimage2DArray u_static;
    layout(r32ui, binding = 2) uniform writeonly uimage2DArray u_atlas;
    #define uint2 uvec2
    void main()
    {
      uvec3 gid = gl_GlobalInvocationID;
      uint page = restore_list[gid.z * 4u + 1u];
      uint slot = restore_list[gid.z * 4u + 2u];
      \(storeTexelBody)
      uvec4 depth = imageLoad(u_staging, ivec3(ivec2(gid.xy), int(slot)));
      imageStore(u_static, ivec3(ivec2(texel), int(layer)), depth);
      imageStore(u_atlas, ivec3(ivec2(texel), int(layer)), depth);
    }
    """

  static let storeRestoreCopyMSL = """
    #include <metal_stdlib>
    using namespace metal;
    kernel void compute_main(device const uint* restore_list [[buffer(1)]],
                             texture2d_array<uint, access::read> u_staging [[texture(0)]],
                             texture2d_array<uint, access::write> u_static [[texture(1)]],
                             texture2d_array<uint, access::write> u_atlas [[texture(2)]],
                             uint3 gid [[thread_position_in_grid]])
    {
      uint page = restore_list[gid.z * 4u + 1u];
      uint slot = restore_list[gid.z * 4u + 2u];
      \(storeTexelBody)
      uint4 depth = u_staging.read(gid.xy, slot);
      u_static.write(depth, texel, layer);
      u_atlas.write(depth, texel, layer);
    }
    """

  // MARK: what still waits

  /// A stored tile that is still waiting after the restore sits this frame out instead of redrawing. Its coarser level
  /// stands in until its page streams in, and then every waiting stored tile is listed for the next frames to read back
  /// and load. The pool keeps a waiting tile's page, so the held tile keeps it and the restore fills it later.
  static let storeHoldBody = """
      if (gid >= \(storeTiles)u) return;
      uint packed = tiles_buf[gid];
      if (!storeWaits(packed)) return;

      // Only a tile the store holds a page for can be loaded, so only those are held and listed.
      uint generation = generations[gid / \(tilesPerTilemap)u];
      if (generation == 0u || captured[gid] != generation) return;
      if (u_params.z != 0)
      {
        // The frame the hold started and the last frame it held. A tile that was not held last frame starts over.
        uint frame = uint(u_params.x);
        uint2 hold = uint2(held[gid * 2u], held[gid * 2u + 1u]);
        if (hold.y + 1u != frame) hold.x = frame;
        if (frame - hold.x < uint(u_params.y))
        {
          held[gid * 2u] = hold.x;
          held[gid * 2u + 1u] = frame;
          tiles_buf[gid] = packed & ~\(flagIsUsed)u;
        }
      }
    """

  static let storeHoldGLSL = """
    #version 430
    layout(local_size_x = 64, local_size_y = 1, local_size_z = 1) in;
    layout(std430, binding = 0) buffer Tiles { uint tiles_buf[]; };
    layout(std430, binding = 1) buffer Generations { uint generations[]; };
    layout(std430, binding = 2) buffer Captured { uint captured[]; };
    layout(std430, binding = 3) buffer Held { uint held[]; };
    layout(std430, binding = 4) buffer Needed { uint needed[]; };
    layout(std430, binding = 5) buffer Report { uint report[]; };
    uniform ivec4 u_params;
    #define uint2 uvec2
    \(storeWaitsFunction)
    void main()
    {
      uint gid = gl_GlobalInvocationID.x;
      \(storeHoldBody)
      uint n = atomicAdd(needed[0], 1u);
      if (n < \(storeNeedsReported)u) report[\(storeReportHeader)u + n] = gid;
    }
    """

  static let storeHoldMSL = """
    #include <metal_stdlib>
    using namespace metal;
    struct U { int4 params; };
    \(storeWaitsFunction)
    kernel void compute_main(constant U& u [[buffer(0)]],
                             device uint* tiles_buf [[buffer(1)]],
                             device const uint* generations [[buffer(2)]],
                             device const uint* captured [[buffer(3)]],
                             device uint* held [[buffer(4)]],
                             device atomic_uint* needed [[buffer(5)]],
                             device uint* report [[buffer(6)]],
                             uint gid [[thread_position_in_grid]])
    {
      int4 u_params = u.params;
      \(storeHoldBody)
      uint n = atomic_fetch_add_explicit(&needed[0], 1u, memory_order_relaxed);
      if (n < \(storeNeedsReported)u) report[\(storeReportHeader)u + n] = gid;
    }
    """

  /// Stamps the report with its frame and how many tiles it lists, and keeps the running totals.
  static let storeReportBody = """
      if (gid != 0u) return;
      uint n = needed[0];
      report[0] = uint(u_params.x);
      report[1] = min(n, \(storeNeedsReported)u);
      report[2] = restore_args[2];
      report[3] = 0u;
      counters[2] += restore_args[2];
      counters[3] += n;
      needed[0] = 0u;
    """

  static let storeReportGLSL = """
    #version 430
    layout(local_size_x = 64, local_size_y = 1, local_size_z = 1) in;
    layout(std430, binding = 0) buffer Needed { uint needed[]; };
    layout(std430, binding = 1) buffer RestoreArgs { uint restore_args[]; };
    layout(std430, binding = 2) buffer Counters { uint counters[]; };
    layout(std430, binding = 3) buffer Report { uint report[]; };
    uniform ivec4 u_params;
    void main()
    {
      uint gid = gl_GlobalInvocationID.x;
      \(storeReportBody)
    }
    """

  static let storeReportMSL = """
    #include <metal_stdlib>
    using namespace metal;
    struct U { int4 params; };
    kernel void compute_main(constant U& u [[buffer(0)]],
                             device uint* needed [[buffer(1)]],
                             device const uint* restore_args [[buffer(2)]],
                             device uint* counters [[buffer(3)]],
                             device uint* report [[buffer(4)]],
                             uint gid [[thread_position_in_grid]])
    {
      int4 u_params = u.params;
      \(storeReportBody)
    }
    """

  // MARK: capture

  /// Counts the pages whose static casters were drawn this frame. A restored page took the dynamic path and isn't
  /// counted.
  static let storeDrawnBody = """
      if (gid >= \(storeTiles)u) return;
      uint packed = tiles_buf[gid];
      uint drawn = \(flagIsUsed | flagIsRendered | flagDoUpdate)u;
      if ((packed & drawn) != drawn) return;
    """

  static let storeDrawnGLSL = """
    #version 430
    layout(local_size_x = 64, local_size_y = 1, local_size_z = 1) in;
    layout(std430, binding = 0) buffer Tiles { uint tiles_buf[]; };
    layout(std430, binding = 1) buffer Counters { uint counters[]; };
    void main()
    {
      uint gid = gl_GlobalInvocationID.x;
      \(storeDrawnBody)
      atomicAdd(counters[4], 1u);
    }
    """

  static let storeDrawnMSL = """
    #include <metal_stdlib>
    using namespace metal;
    kernel void compute_main(device const uint* tiles_buf [[buffer(1)]],
                             device atomic_uint* counters [[buffer(2)]],
                             uint gid [[thread_position_in_grid]])
    {
      \(storeDrawnBody)
      atomic_fetch_add_explicit(&counters[4], 1u, memory_order_relaxed);
    }
    """

  /// Picks a few static pages per frame that the store doesn't hold yet for this light's placement.
  static let storeCaptureGLSL = """
    #version 430
    layout(local_size_x = 64, local_size_y = 1, local_size_z = 1) in;
    layout(std430, binding = 0) buffer Tiles { uint tiles_buf[]; };
    layout(std430, binding = 1) buffer Generations { uint generations[]; };
    layout(std430, binding = 2) buffer Captured { uint captured[]; };
    layout(std430, binding = 3) buffer CaptureArgs { int capture_args[]; };
    layout(std430, binding = 4) buffer Capture { uint capture[]; };
    uniform ivec4 u_params;
    \(storePageFunction)
    \(storeHoldsFunction)
    void main()
    {
      uint gid = gl_GlobalInvocationID.x;
      if (gid >= \(storeTiles)u) return;
      uint generation = generations[gid / \(tilesPerTilemap)u];
      uint packed = tiles_buf[gid];
      if (generation == 0u || captured[gid] == generation || !storeHolds(packed)) return;

      int n = atomicAdd(capture_args[2], 1);
      if (n >= u_params.x)
      {
        atomicAdd(capture_args[2], -1);
        return;
      }

      captured[gid] = generation;
      capture[n * 2] = gid;
      capture[n * 2 + 1] = storePageOf(packed);
    }
    """

  static let storeCaptureMSL = """
    #include <metal_stdlib>
    using namespace metal;
    struct U { int4 params; };
    \(storePageFunction)
    \(storeHoldsFunction)
    kernel void compute_main(constant U& u [[buffer(0)]],
                             device const uint* tiles_buf [[buffer(1)]],
                             device const uint* generations [[buffer(2)]],
                             device uint* captured [[buffer(3)]],
                             device atomic_int* capture_args [[buffer(4)]],
                             device uint* capture [[buffer(5)]],
                             uint gid [[thread_position_in_grid]])
    {
      if (gid >= \(storeTiles)u) return;
      uint generation = generations[gid / \(tilesPerTilemap)u];
      uint packed = tiles_buf[gid];
      if (generation == 0u || captured[gid] == generation || !storeHolds(packed)) return;

      int n = atomic_fetch_add_explicit(&capture_args[2], 1, memory_order_relaxed);
      if (n >= u.params.x)
      {
        atomic_fetch_add_explicit(&capture_args[2], -1, memory_order_relaxed);
        return;
      }

      captured[gid] = generation;
      capture[n * 2] = gid;
      capture[n * 2 + 1] = storePageOf(packed);
    }
    """

  /// Copies each picked page's static texels after the list, where the cpu writes them to the store file.
  static let storeCaptureCopyGLSL = """
    #version 430
    layout(local_size_x = 16, local_size_y = 16, local_size_z = 1) in;
    layout(std430, binding = 0) buffer Capture { uint capture[]; };
    layout(r32ui, binding = 0) uniform readonly uimage2DArray u_static;
    #define uint2 uvec2
    void main()
    {
      uvec3 gid = gl_GlobalInvocationID;
      uint page = capture[gid.z * 2u + 1u];
      \(storeTexelBody)
      uint at = \(storeCaptureHeader)u + gid.z * \(pageResolution * pageResolution)u + gid.y * \(pageResolution)u + gid.x;
      capture[at] = imageLoad(u_static, ivec3(ivec2(texel), int(layer))).x;
    }
    """

  static let storeCaptureCopyMSL = """
    #include <metal_stdlib>
    using namespace metal;
    kernel void compute_main(device uint* capture [[buffer(1)]],
                             texture2d_array<uint, access::read> u_static [[texture(0)]],
                             uint3 gid [[thread_position_in_grid]])
    {
      uint page = capture[gid.z * 2u + 1u];
      \(storeTexelBody)
      uint at = \(storeCaptureHeader)u + gid.z * \(pageResolution * pageResolution)u + gid.y * \(pageResolution)u + gid.x;
      capture[at] = u_static.read(texel, layer).x;
    }
    """

  // MARK: check

  /// Compares a staged page with the one the redraw just drew for the same tile, texel for texel.
  static let storeVerifyGLSL = """
    #version 430
    layout(local_size_x = 16, local_size_y = 16, local_size_z = 1) in;
    layout(std430, binding = 0) buffer Tiles { uint tiles_buf[]; };
    layout(std430, binding = 1) buffer RestoreList { uint restore_list[]; };
    layout(std430, binding = 2) buffer Counters { uint counters[]; };
    layout(r32ui, binding = 0) uniform readonly uimage2DArray u_staging;
    layout(r32ui, binding = 1) uniform readonly uimage2DArray u_static;
    #define uint2 uvec2
    \(storePageFunction)
    void main()
    {
      uvec3 gid = gl_GlobalInvocationID;
      uint tile = restore_list[gid.z * 4u];
      uint page = restore_list[gid.z * 4u + 1u];
      uint slot = restore_list[gid.z * 4u + 2u];
      uint packed = tiles_buf[tile];
      if ((packed & \(flagIsRendered)u) == 0u || storePageOf(packed) != page) return;

      \(storeTexelBody)
      uint stored = imageLoad(u_staging, ivec3(ivec2(gid.xy), int(slot))).x;
      uint drawn = imageLoad(u_static, ivec3(ivec2(texel), int(layer))).x;
      if (stored != drawn) atomicAdd(counters[0], 1u);
      atomicAdd(counters[1], 1u);
    }
    """

  static let storeVerifyMSL = """
    #include <metal_stdlib>
    using namespace metal;
    \(storePageFunction)
    kernel void compute_main(device const uint* tiles_buf [[buffer(1)]],
                             device const uint* restore_list [[buffer(2)]],
                             device atomic_uint* counters [[buffer(3)]],
                             texture2d_array<uint, access::read> u_staging [[texture(0)]],
                             texture2d_array<uint, access::read> u_static [[texture(1)]],
                             uint3 gid [[thread_position_in_grid]])
    {
      uint tile = restore_list[gid.z * 4u];
      uint page = restore_list[gid.z * 4u + 1u];
      uint slot = restore_list[gid.z * 4u + 2u];
      uint packed = tiles_buf[tile];
      if ((packed & \(flagIsRendered)u) == 0u || storePageOf(packed) != page) return;

      \(storeTexelBody)
      uint stored = u_staging.read(gid.xy, slot).x;
      uint drawn = u_static.read(texel, layer).x;
      if (stored != drawn) atomic_fetch_add_explicit(&counters[0], 1u, memory_order_relaxed);
      atomic_fetch_add_explicit(&counters[1], 1u, memory_order_relaxed);
    }
    """

  // MARK: adopt

  /// A tile whose page an earlier run left on disk counts as captured under its tilemap's generation, so it is held and
  /// restored instead of redrawn.
  static let storeAdoptGLSL = """
    #version 430
    layout(local_size_x = 64, local_size_y = 1, local_size_z = 1) in;
    layout(std430, binding = 0) buffer Generations { uint generations[]; };
    layout(std430, binding = 1) buffer Captured { uint captured[]; };
    layout(std430, binding = 2) buffer Adopted { uint adopted[]; };
    uniform ivec4 u_params;
    void main()
    {
      uint gid = gl_GlobalInvocationID.x;
      if (gid >= uint(u_params.x)) return;
      uint tile = adopted[gid];
      captured[tile] = generations[tile / \(tilesPerTilemap)u];
    }
    """

  static let storeAdoptMSL = """
    #include <metal_stdlib>
    using namespace metal;
    struct U { int4 params; };
    kernel void compute_main(constant U& u [[buffer(0)]],
                             device const uint* generations [[buffer(1)]],
                             device uint* captured [[buffer(2)]],
                             device const uint* adopted [[buffer(3)]],
                             uint gid [[thread_position_in_grid]])
    {
      if (gid >= uint(u.params.x)) return;
      uint tile = adopted[gid];
      captured[tile] = generations[tile / \(tilesPerTilemap)u];
    }
    """
}
