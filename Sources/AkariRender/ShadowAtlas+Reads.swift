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

/// Caustics are traced against the shadow pages and kept for as long as those pages stay as they were. A character that
/// breathes near a light draws some of its pages on every frame, yet few of its caustic rays ever pass there.
///
/// The trace marks what it looks at in two ways. A page drawn from scratch counts as a change when the trace looked at
/// its tile. A tile can be wide, so a moving caster only counts when the trace looked at the finer cells it covers.
extension Akari.ShadowAtlas
{
  /// One total for each punctual slot, and one for the sun.
  static let readCountSlots = maxPunctualLights + 1

  /// The cells on a side of a tilemap, with one bit for each.
  static let readCellRes = tilemapRes * 8
  static let readWordsPerTilemap = readCellRes * readCellRes / 32

  /// Whether the marked tiles are counted, or every drawn page of a light counts as a change.
  private var countsReads: Bool
  {
    readCountReadback != 0
      && [
        Kernel.readFill,
        .readCount,
        .readMovedPunctual,
        .readMovedSun,
        .readPublish,
      ].allSatisfy { kernels[$0].isBuilt }
  }

  /// Returns a number that changes when the pages change where light was traced against them. The slot is a punctual
  /// light's, or nil for the sun. It trails the gpu by a few frames.
  func pageRevision(slot: Int?) -> UInt64
  {
    guard countsReads else { return drawnRevision(slot: slot) }

    let index = slot ?? Self.maxPunctualLights
    var size: GLsizei = 0
    guard
      index < Self.readCountSlots,
      let raw = gl.computeReadbackLatest(readCountReadback, size: &size),
      size == GLsizei(Self.readCountSlots * MemoryLayout<UInt32>.size)
    else { return 0 }

    return UInt64(raw.assumingMemoryBound(to: UInt32.self)[index])
  }

  /// Returns the count of the frames that drew any page of a punctual slot's light, or of the sun when the slot is nil.
  func drawnRevision(slot: Int?) -> UInt64
  {
    guard let slot else { return sunPageRevision }

    return slot < punctualPageRevisions.count ? punctualPageRevisions[slot] : 0
  }

  /// Marks everything a light's pages cover as looked at or not. A light starts with nothing marked before its first
  /// trace, and with all of it when what was traced isn't known.
  func markRead(slot: Int?,
                read: Bool)
  {
    guard countsReads else { return }

    let tilemaps = slot == nil ? Self.maxDirectionalTilemaps : Self.facesPerLight
    let first = slot.map { $0 * Self.facesPerLight } ?? Self.directionalTilemapBase
    let kernel = kernels[.readFill]
    for (buffer, stride) in [
      (Buffer.readTiles, Self.tilesPerTilemap),
      (.readCells, Self.readWordsPerTilemap),
    ]
    {
      let count = tilemaps * stride
      kernel.set(.params, SIMD4<Float>(Float(first * stride),
                                       Float(count),
                                       read ? 1 : 0,
                                       0))
      kernel.bind(buffers[buffer])
      kernel.dispatch((count + 63) / 64)
    }
  }

  /// Counts the marked tiles this frame draws from scratch, once the page table has picked them, and copies the totals
  /// out. The moved casters are counted as their tiles are tagged.
  func dispatchReadCount()
  {
    guard countsReads else { return }

    kernels[.readCount].bind(buffers[.readTiles],
                             buffers[.renderMapStatic],
                             frame[.slotOfView],
                             buffers[.readCounts])
    kernels[.readCount].dispatch((Self.maxTiles + 63) / 64)

    kernels[.readPublish].bind(buffers[.readCounts], gl.computeReadbackCurrentBuffer(readCountReadback))
    kernels[.readPublish].readback(readCountReadback, at: 1)
    kernels[.readPublish].dispatch(1)
  }

  static let readFillMSL = """
    #include <metal_stdlib>
    using namespace metal;
    struct U { float4 params; };
    kernel void compute_main(constant U& u [[buffer(0)]],
                             device uint* read_tiles [[buffer(1)]],
                             uint gid [[thread_position_in_grid]])
    {
      if (gid >= uint(u.params.y)) return;
      read_tiles[uint(u.params.x) + gid] = u.params.z > 0.5 ? 0xFFFFFFFFu : 0u;
    }
    """

  static let readCountMSL = """
    #include <metal_stdlib>
    using namespace metal;
    kernel void compute_main(const device uint* read_tiles [[buffer(1)]],
                             const device uint* render_map [[buffer(2)]],
                             const device int* slot_of_view [[buffer(3)]],
                             device atomic_uint* read_counts [[buffer(4)]],
                             uint gid [[thread_position_in_grid]])
    {
      int index = int(gid);
      if (index >= \(maxTiles) || read_tiles[index] == 0u) return;

      int slot = index / \(tilesPerTilemap);
      int local = index % \(tilesPerTilemap);
      bool drawn = false;
      if (slot < \(maxPunctualTilemaps)) {
        int lod = 0, first = 0, size = \(tilemapRes);
        while (lod < \(lodMax) && local >= first + size * size) { first += size * size; size >>= 1; ++lod; }
        int rel = local - first;
        int view = \(punctualViewBase) + slot * \(lodCount) + lod;
        int entry = (rel / size) * \(tilemapRes) + rel % size;
        drawn = render_map[view * \(tilemapRes * tilemapRes) + entry] != 0xFFFFFFFFu;
      } else if (local < \(tilemapRes * tilemapRes)) {
        for (int view = 0; view < \(maxDirectionalTilemaps) && !drawn; ++view) {
          drawn = slot_of_view[view] == slot && render_map[view * \(tilemapRes * tilemapRes) + local] != 0xFFFFFFFFu;
        }
      }
      if (!drawn) return;

      int light = slot < \(maxPunctualTilemaps) ? slot / \(facesPerLight) : \(maxPunctualLights);
      atomic_fetch_add_explicit(&read_counts[light], 1u, memory_order_relaxed);
    }
    """

  /// Whether any cell from `lo` to `hi` of a tilemap is marked, with a cell to spare on every side.
  private static let looksMSL = """
    #include <metal_stdlib>
    using namespace metal;
    #define vec2 float2
    #define vec3 float3
    inline bool looksWithin(const device uint* read_cells, int tilemap, float2 lo, float2 hi)
    {
      int2 a = int2(clamp(floor(lo) - 1.0, 0.0, \(Float(readCellRes))));
      int2 b = int2(clamp(floor(hi) + 1.0, -1.0, \(Float(readCellRes - 1))));
      if (a.x > b.x || a.y > b.y) return false;
      int first = a.x >> 5, last = b.x >> 5;
      for (int y = a.y; y <= b.y; ++y) {
        int row = tilemap * \(readWordsPerTilemap) + y * \(readCellRes / 32);
        for (int word = first; word <= last; ++word) {
          uint mask = 0xFFFFFFFFu;
          if (word == first) mask &= 0xFFFFFFFFu << uint(a.x & 31);
          if (word == last) mask &= 0xFFFFFFFFu >> uint(31 - (b.x & 31));
          if ((read_cells[row + word] & mask) != 0u) return true;
        }
      }
      return false;
    }
    """

  static let readMovedPunctualMSL = """
    \(looksMSL)
    \(tagUsagePunctualMSLCommon)
    struct U { int boxCount; int lightCount; float4 lightPos[\(maxPunctualLights)]; };
    #define lightPosition(i) u.lightPos[i].xyz
    kernel void compute_main(constant U& u [[buffer(0)]],
                             device const float* boxes [[buffer(1)]],
                             const device uint* read_cells [[buffer(2)]],
                             device atomic_uint* read_counts [[buffer(3)]],
                             uint gid [[thread_position_in_grid]])
    {
      int u_boxCount = u.boxCount;
      int u_lightCount = u.lightCount;
      \(boxFaceBody)
      if (looksWithin(read_cells, light * 6 + face, uvMin * \(Float(readCellRes)), uvMax * \(Float(readCellRes))))
        atomic_fetch_add_explicit(&read_counts[light], 1u, memory_order_relaxed);
    }
    """

  static let readMovedSunMSL = """
    \(looksMSL)
    struct U
    {
      int u_casterCount;
      int u_slotCount;
      float3 u_lightX;
      float3 u_lightY;
      float3 u_cameraWorld;
    };
    kernel void compute_main(constant U& u [[buffer(0)]],
                             device float* caster_bounds [[buffer(1)]],
                             device float* level_params [[buffer(2)]],
                             const device uint* read_cells [[buffer(3)]],
                             device atomic_uint* read_counts [[buffer(4)]],
                             uint gid [[thread_position_in_grid]])
    {
      int u_casterCount = u.u_casterCount;
      int u_slotCount = u.u_slotCount;
      float3 u_lightX = u.u_lightX;
      float3 u_lightY = u.u_lightY;
      float3 u_cameraWorld = u.u_cameraWorld;
      \(casterLevelBody)
      float cells = \(Float(readCellRes / tilemapRes));
      if (looksWithin(read_cells, \(directionalTilemapBase) + level, tmin * cells, tmax * cells))
        atomic_fetch_add_explicit(&read_counts[\(maxPunctualLights)], 1u, memory_order_relaxed);
    }
    """

  static let readPublishMSL = """
    #include <metal_stdlib>
    using namespace metal;
    kernel void compute_main(const device uint* read_counts [[buffer(1)]],
                             device uint* published [[buffer(2)]],
                             uint gid [[thread_position_in_grid]])
    {
      if (gid < \(readCountSlots)u) published[gid] = read_counts[gid];
    }
    """
}
