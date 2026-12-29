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
  /// Finds where a packed UV lands in the material atlas.
  static let atlasPlaceMSL = #"""
    // Returns the atlas UV and gives back the cell size, so the caller can scale its derivatives.
    float2 atlasPlace(float2 packedUv,
                      texture2d<float> constants,
                      thread float2 &scale)
    {
      float2 band = floor(packedUv * 0.25);
      float2 local = packedUv - band * 4.0 - 0.5;
      int packedRow = int(band.x) * 64 + int(band.y);

      // Row zero means the UV is already an atlas UV.
      float4 rect = float4(0.0, 0.0, -1.0, -1.0);
      if (packedRow > 0) {
        uint row = uint(packedRow - 1);
        rect = constants.read(uint2((row & 127u) * 4u, row >> 7u));
      }
      scale = abs(rect.zw);

      // A UDIM cell stores a negative size and clamps, and any other cell wraps.
      float2 st = rect.z > 0.0 ? fract(local) : saturate(local);
      return rect.xy + st * scale;
    }
    """#

  /// Finds where a packed UV lands in the material atlas, for GLSL.
  static let atlasPlaceGLSL = #"""
    // Returns the atlas UV and gives back the cell size, so the caller can scale its derivatives.
    vec2 atlasPlace(vec2 packedUv,
                    out vec2 scale)
    {
      vec2 band = floor(packedUv * 0.25);
      vec2 local = packedUv - band * 4.0 - 0.5;
      int packedRow = int(band.x) * 64 + int(band.y);

      // Row zero means the UV is already an atlas UV.
      vec4 rect = vec4(0.0, 0.0, -1.0, -1.0);
      if (packedRow > 0) {
        int row = packedRow - 1;
        rect = texelFetch(u_materialConstants, ivec2((row & 127) * 4, row >> 7), 0);
      }
      scale = abs(rect.zw);

      // A UDIM cell stores a negative size and clamps, and any other cell wraps.
      vec2 st = rect.z > 0.0 ? fract(local) : clamp(local, 0.0, 1.0);
      return rect.xy + st * scale;
    }
    """#
}
