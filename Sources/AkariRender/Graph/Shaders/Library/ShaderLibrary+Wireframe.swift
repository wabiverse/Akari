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

extension Akari.RenderGraph.ShaderLibrary
{
  /// Tells the mesh's own edges from the ones that only split or refine a face, which a wireframe leaves out. Bit k of an
  /// inner edge code stands for the edge across from corner k.
  static let wireframeMSL = """
    // A triangle with a Ptex face has its corners' places around the quad instead of a code, and the one edge that joins
    // opposite places is the split.
    inline uint innerEdges(uint entry)
    {
      if (entry == 0xFFFFFFFFu) return 0u;
      if ((entry >> 24) == 255u) return entry & 7u;

      uint3 place = uint3(entry >> 18, entry >> 20, entry >> 22) & 3u;
      uint inner = 0u;
      for (uint k = 0u; k < 3u; ++k)
      {
        if (((place[(k + 1u) % 3u] ^ place[(k + 2u) % 3u]) & 3u) == 2u) inner |= 1u << k;
      }
      return inner;
    }

    // Whether a pixel of a triangle's outline is only on inner edges. A corner's weight is zero all along the edge across
    // from it, and a pixel where two edges meet belongs to both.
    inline bool isInnerEdge(float3 weights, uint inner)
    {
      if (inner == 0u) return false;
      float3 own = select(weights, float3(1.0), bool3((inner & 1u) != 0u, (inner & 2u) != 0u, (inner & 4u) != 0u));
      return min(own.x, min(own.y, own.z)) > 1e-3;
    }
    """
}
