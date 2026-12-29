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

extension Akari.RenderGraph
{
  /// Where each glass light's maps sit in the shared atlases. Tile 0 is for the sun, and tile 1 plus k is for shadow
  /// slot k.
  enum GlassAtlas
  {
    static let tile = 512
    static let columns = 5
    static let rows = 4
    static let width = tile * columns
    static let height = tile * rows

    /// The local lights that glass casts light and caustics for, which is as many as cast shadows.
    static let localLights = Akari.ShadowAtlas.maxPunctualLights
    static let tiles = 1 + localLights
    static let sunTile = 0

    static func localTile(slot: Int) -> Int
    {
      1 + slot
    }

    /// Returns a tile's lower left texel.
    static func origin(_ tile: Int) -> SIMD2<Int>
    {
      SIMD2(tile % columns, tile / columns) &* Self.tile
    }

    /// The number of texels in each light's row of glass data. The row holds the map matrix, whether the map ran and
    /// its size, and the sun direction or light position. After those come the caustic matrix and the share of the
    /// caustic tile's samples traced so far, as `causticColumn` describes.
    static let dataWidth = 11
    /// The texel where the caustic matrix's four columns begin. The texel after them holds the share of the tile's
    /// samples traced so far in x, and how far the shading softens the caustics in y.
    static let causticColumn = 6
    static let causticFillColumn = 10

    /// How much wider than the glass map's widest side a caustic tile reaches. A lens can spread light well past the
    /// glass, so the tile is made square and much wider to keep that light from being cut off at its edge.
    static let causticWidening: Float = 2.5
  }
}
