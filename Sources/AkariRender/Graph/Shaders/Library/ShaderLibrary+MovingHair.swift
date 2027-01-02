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
  /// Whether what the normal buffer says of a pixel is a strand of hair.
  static let strandMSL = """
    bool isStrand(float code)
    {
      return abs(fract(code) - 0.875) < 0.06;
    }
    """

  /// Evens out hair that moves. Strands are about as thin as a pixel, and each pixel lights them with its own noise. That
  /// settles over the frames while the hair is still, but not while it moves. Needs the strand and grain helpers.
  static let movingHairMSL = """
    // Returns which way a strand runs on screen, in steps of one pixel.
    float2 strandStep(float3 normalEye, float4 position)
    {
      float3 along = cross(normalEye, grainDirection(normalEye, position.w));
      float2 way = along.xy * -position.z + position.xy * along.z;
      float longest = max(abs(way.x), abs(way.y));
      return longest > 1e-9 ? way / longest : float2(0.0);
    }

    // Averages the light on a strand over the few pixels before and after one on it.
    float3 evenStrand(uint2 pixel, float metre, texture2d<float> colorTex, texture2d<float> positionTex,
                      texture2d<float> normalTex)
    {
      float2 size = float2(colorTex.get_width(), colorTex.get_height());
      float4 position = positionTex.read(pixel);
      float3 normalEye = normalize(normalTex.read(pixel).xyz);
      float2 way = strandStep(normalEye, position);

      float4 sum = float4(colorTex.read(pixel).rgb, 1.0);
      for (int k = -3; k <= 3; ++k) {
        float2 at = float2(pixel) + 0.5 + way * float(k);
        if (k == 0 || any(at < 0.0) || any(at >= size)) continue;
        uint2 near = uint2(at);
        float4 there = normalTex.read(near);
        if (!isStrand(there.a) || abs(positionTex.read(near).z - position.z) > 0.01 * metre) continue;
        sum += float4(colorTex.read(near).rgb, 1.0) * exp(-float(k * k) / 6.0) * saturate(dot(normalize(there.xyz), normalEye));
      }
      return sum.rgb / sum.w;
    }

    // Returns the light between strands on either side of a pixel, or a negative alpha where it is no gap in hair. Their
    // motion goes into `motion`.
    float4 fillHair(uint2 pixel, texture2d<float> colorTex, texture2d<float> velocityTex, texture2d<float> normalTex,
                    thread float2 &motion)
    {
      const int2 sides[4] = { int2(1, 0), int2(0, 1), int2(1, 1), int2(1, -1) };
      if (any(pixel == 0) || any(pixel + 1 >= uint2(colorTex.get_width(), colorTex.get_height()))) return float4(-1.0);

      float4 sum = float4(0.0);
      float2 moved = float2(0.0);
      for (int k = 0; k < 4; ++k) {
        uint2 a = uint2(int2(pixel) + sides[k]);
        uint2 b = uint2(int2(pixel) - sides[k]);
        if (!isStrand(normalTex.read(a).a) || !isStrand(normalTex.read(b).a)) continue;
        sum += float4(colorTex.read(a).rgb + colorTex.read(b).rgb, 2.0);
        moved += velocityTex.read(a).xy + velocityTex.read(b).xy;
      }

      // One pair alone is as likely two locks with something real between them.
      if (sum.w < 4.0) return float4(-1.0);
      motion = moved / sum.w;
      return float4(sum.rgb / sum.w, 1.0);
    }
    """
}
