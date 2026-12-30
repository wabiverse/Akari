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
  /// How a hair scatters light, after Marschner. The widths, the tilts and the strengths are fitted to what RenderMan's
  /// hair gives back over every angle of the light and the eye.
  static let hairMSL = """
    struct Hair {
      bool on;
      // which way the hair grows
      float3 along;
      // what each path of the light is tinted by
      float3 face;
      float3 inside;
      float3 through;
      // the cone of each path, in radians
      float3 cones;
      float tilt;
      float f0;
      float glints;
      float glintWidth;
    };

    inline Hair noHair()
    {
      return { false, float3(0.0), float3(0.0), float3(0.0), float3(0.0), float3(1.0), 0.0, 0.0, 0.0, 1.0 };
    }

    inline Hair readHair(int column, texture2d<float> table, float3 along)
    {
      float4 face = table.read(uint2(column, 11));
      if (face.w <= 0.0) return noHair();

      float4 inside = table.read(uint2(column, 12));
      float4 through = table.read(uint2(column, 13));
      float4 shape = table.read(uint2(column, 14));
      return { true, along, face.rgb, inside.rgb, through.rgb, float3(face.w, inside.w, through.w), shape.x, shape.y, shape.z,
               shape.w };
    }

    inline float hairBell(float x, float width)
    {
      float at = x / width;
      return exp(-0.5 * at * at) / (width * 2.5066283);
    }

    // The light that a hair turns to the eye for every bit that reaches it. A wide light blurs each path a little. A
    // light behind the head has all of the hair in its way, so it only gets through around the outline.
    inline float3 hairLobe(Hair hair, float3 N, float3 V, float3 L, float lightSize)
    {
      float reach = smoothstep(-0.4, 0.2, dot(N, L));
      if (reach <= 0.0) return float3(0.0);

      float sinL = clamp(dot(hair.along, L), -0.9999, 0.9999), sinV = clamp(dot(hair.along, V), -0.9999, 0.9999);
      float thetaL = asin(sinL), thetaV = asin(sinV);
      float middle = 0.5 * (thetaL + thetaV);
      float cosL = max(sqrt(1.0 - sinL * sinL), 0.1);

      float3 aroundL = L - hair.along * sinL, aroundV = V - hair.along * sinV;
      float cosTurn = clamp(dot(aroundL, aroundV) * rsqrt(max(dot(aroundL, aroundL) * dot(aroundV, aroundV), 1e-12)), -1.0, 1.0);
      float turn = acos(cosTurn);
      float halfTurn = sqrt(saturate(0.5 + 0.5 * cosTurn));

      float3 cones = hair.cones / 0.1396263;
      float4 widths = float4(0.1136 * cones.x, 0.2151 * cones.y, 0.0662 * cones.z, 0.2983 * cones.y);
      widths = sqrt(widths * widths + lightSize / 16.0);

      float grazing = 1.0 - saturate(cos(0.5 * (thetaV - thetaL)) * halfTurn);
      float squared = grazing * grazing;
      float fresnel = hair.f0 + (1.0 - hair.f0) * squared * squared * grazing;
      float face = 0.1195 * hairBell(middle - 0.82 * hair.tilt, widths.x) * fresnel * pow(max(halfTurn, 1e-4), 3.2) / cosL;

      float across = turn / 0.1981;
      float inside = 0.0323 * hairBell(middle + hair.tilt, widths.y) * (exp(-0.5 * across * across) + 0.0055) / cosL;

      float behind = (3.14159265 - turn) / 0.7195;
      float through = 0.3011 * hairBell(middle + 0.53 * hair.tilt, widths.z) * exp(-0.5 * behind * behind) * pow(cosL, -0.29);

      float off = (turn - 0.141) / (1.128 * hair.glintWidth);
      float glint = 0.0363 * hair.glints * hairBell(middle + 2.31 * hair.tilt, widths.w) * exp(-0.5 * off * off) * cosL;
      return (hair.face * face + hair.inside * (inside + glint) + hair.through * through) * reach;
    }

    // The same under light from everywhere, for the paths that turn the light back.
    inline float3 hairAround(Hair hair)
    {
      return hair.face * 0.031 + hair.inside * (0.035 + 0.039 * hair.glints);
    }
    """
}
