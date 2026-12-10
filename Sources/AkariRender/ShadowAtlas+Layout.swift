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
  /// lod tiles per side of one tilemap's internal quadtree.
  static let tilemapRes = 32
  static let lodMax = 5
  static let lodCount = lodMax + 1
  /// the tiles of every level of a tilemap, 32 squared down to 1
  static let tilesPerTilemap: Int =
  {
    var total = 0
    var size = tilemapRes
    for _ in 0 ... lodMax
    {
      total += size * size
      size >>= 1
    }

    return total
  }()

  /// the maximum number of concurrent output streams the gpu supports.
  static let maxAmplificationViews = Akari.GPU.Capabilities.current.maxAmplificationViews

  /// bound by the deferred shader's four `pointShadow` targets.
  static let maxPunctualLights = 16
  static let facesPerLight = 6
  /// punctual tilemaps take the first slots
  static let maxPunctualTilemaps = maxPunctualLights * facesPerLight
  static let maxDirectionalTilemaps = Int(ShadowSettings.maxLevels)
  static let directionalTilemapBase = maxPunctualTilemaps
  /// one render view per cube face and lod, after the directional views.
  static let punctualViewBase = maxDirectionalTilemaps
  static let maxViews = maxDirectionalTilemaps + maxPunctualTilemaps * lodCount
  static let maxPunctualViews = maxPunctualTilemaps * lodCount
  static let maxTilemaps = maxPunctualTilemaps + maxDirectionalTilemaps
  static let maxTiles = maxTilemaps * tilesPerTilemap
  /// gpu chunk culling per run, one run per view at worst plus the instanced punctual slot.
  static let maxRuns = maxViews + 1
  /// culled replay slots below this belong to the camera.
  static let cullSlotBase = 2
  /// runs whose instances are culled to them, each a copy of every instance's transform, the rest draw them all.
  static let maxInstanceCullRuns = 4
  /// instances under this radius in a run's finest texels aren't drawn into it.
  static let instanceMinTexels: Float = 0.5
  /// the most static redraws a frame, the rest wait on their coarser level, tiles dynamic casters moved over always draw
  static let renderTileBudget = 64
  /// the static redraws a playing frame takes, the camera keeps revealing tiles and they fill in over a few frames instead of one
  static let playbackTileBudget = 16
  /// visible stale pages refreshed while the sun moves
  static let movingSunTileBudget = 256
  /// set on a view's published render slot when its stale tiles outnumber the frame's budget
  static let backlogBit: UInt32 = 0x8000_0000
  /// set beside the backlog bit on a view whose stale tiles all wait on a later frame's budget, the host skips drawing it
  static let waitingBit: UInt32 = 0x4000_0000
  /// reports in a row without a backlog before the tiles count as all drawn
  static let backlogClearedAfter = 4
  /// moved caster boxes tracked per frame, past this neighbors are merged.
  static let maxMovedCasters = 4096

  /// pages per atlas layer, one per amplified view.
  static let pagesPerLayer = maxAmplificationViews
  static let maxPage = Akari.GPU.Capabilities.current.shadowPages
  static let poolLayers = maxPage / pagesPerLayer
  /// the radix a page id's packed x and y use
  static let pagePackRadix = 64
  /// texels per page.
  static let pageResolution = 256
  /// the lod every point light face draws at whatever the camera sees, 2048 squared as 8 by 8 pages
  static let punctualLevel = 2
  /// the pages one cube takes at `punctualLevel`
  static let punctualCubePages = facesPerLight * (tilemapRes >> punctualLevel) * (tilemapRes >> punctualLevel)
  /// the share of the pool still lights keep whole, every face resident so turning the camera never waits on a page
  static let residentPoolShare = 2
  /// frames a light holds still before its whole cube is kept resident
  static let residentAfterFrames = 30
  static let pageShift = 8

  static let flagIsAllocated: UInt32 = 1 << 28
  static let flagDoUpdate: UInt32 = 1 << 29
  static let flagIsRendered: UInt32 = 1 << 30
  static let flagIsUsed: UInt32 = 1 << 31
  /// only moved dynamic casters touched the tile, it's redrawn from its static page.
  static let flagDynamicUpdate: UInt32 = 1 << 13

  /// frames in flight, the depth of every written ring.
  static let bufferRing = 3
  static let levelParamsStride = 16
  /// texels per row of `data`.
  static let dataTextureWidth = 6

  static func punctualUniforms(_ uniform: Akari.ComputeUniform) -> String
  {
    (0 ..< maxPunctualLights).map { "uniform vec4 \(uniform.name($0));" }.joined(separator: "\n")
  }

  static func punctualCalls(_ call: (Int) -> String) -> String
  {
    (0 ..< maxPunctualLights).map { "if (lightCount > \($0)) \(call($0));" }.joined(separator: "\n")
  }

  static func flatIndex(tileX: Int,
                        tileY: Int,
                        lod: Int) -> Int
  {
    var base = 0
    var size = tilemapRes
    for _ in 0 ..< lod
    {
      base += size * size
      size >>= 1
    }

    return base + tileY * size + tileX
  }

  static func decodeFlatIndex(_ index: Int) -> (lod: Int, x: Int, y: Int)
  {
    var remaining = index
    var size = tilemapRes
    var lod = 0
    while remaining >= size * size
    {
      remaining -= size * size
      size >>= 1
      lod += 1
    }

    return (lod, remaining % size, remaining / size)
  }
}
