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
  /// the disk of the default sky's sun or moon, one at its center and zero off it
  static let skyDiskMSL = #"""
    // the disk darkens toward its limb, softens its edge over a pixel and sets behind the horizon
    float skyDisk(float3 direction, float3 sun, float radius, float pixel, float height)
    {
      float away = length(direction - sun);
      float across = saturate(away / max(radius, 1e-4));
      float limb = 1.0 - 0.6 * (1.0 - sqrt(1.0 - across * across));

      float inside = 1.0 - smoothstep(radius - 0.5 * pixel, radius + 0.5 * pixel, away);
      return limb * inside * smoothstep(-pixel, pixel, height);
    }
    """#

  /// the same disk for the gl backend
  static let skyDiskGLSL = #"""
    float skyDisk(vec3 direction, vec3 sun, float radius, float pixel, float height)
    {
      float away = length(direction - sun);
      float across = clamp(away / max(radius, 1e-4), 0.0, 1.0);
      float limb = 1.0 - 0.6 * (1.0 - sqrt(1.0 - across * across));

      float inside = 1.0 - smoothstep(radius - 0.5 * pixel, radius + 0.5 * pixel, away);
      return limb * inside * smoothstep(-pixel, pixel, height);
    }
    """#

  /// how much of the dome reaches a point through the sky maps, for the lighting pass and for faces reflections find hidden
  static let skyVisibilityMSL = #"""
    // how much of the dome reaches a point, tested along each sky map's direction, the ground below left to the probes
    float skyVisibility(float3 pos, float3 nor, float noise, texture2d<float> skyMap, texture2d<float> views,
                        constant Uniforms& u)
    {
      if (u.u_skyMaps.w < 0.5) return 1.0;
      float tile = u.u_skyMaps.x;
      float texel = u.u_skyMaps.y;
      float depthPerWorld = u.u_skyMaps.z;
      float3 p = pos + nor * (2.0 * texel);
      float blocked = 0.0;
      for (int i = 0; i < 16; ++i) {
        float3 dir = views.read(uint2(4, i)).xyz;
        float facing = dot(nor, dir);
        if (facing < 0.05) continue;
        float4x4 m = float4x4(views.read(uint2(0, i)), views.read(uint2(1, i)), views.read(uint2(2, i)), views.read(uint2(3, i)));
        float4 c = m * float4(p, 1.0);
        float2 uv = c.xy * 0.5 + 0.5;
        if (any(uv <= 0.0) || any(uv >= 1.0)) continue;
        int2 origin = int2(i % 4, i / 4) * int(tile);
        int2 last = int2(int(tile) - 1);
        float2 center = uv * tile;
        float angle = noise * 6.2831853 + float(i) * 2.399963;

        // a tilted surface drifts toward the map across a wide footprint, so the bias grows with the reach
        float slope = min(sqrt(1.0 - facing * facing) / facing, 4.0) * texel * depthPerWorld;
        float bias = 2.0 * texel * depthPerWorld;

        // the nearer what blocks this direction, the narrower the soft edge it leaves between neighboring directions
        float found = 0.0, reach = 0.0;
        for (int k = 0; k < 4; ++k) {
          float a = angle + float(k) * 1.5707963;
          int2 t = clamp(int2(center + float2(cos(a), sin(a)) * 12.0), int2(0), last);
          float z = skyMap.read(uint2(origin + t)).x;
          if (z > c.z + bias + 12.0 * slope) { found += 1.0; reach += z - c.z; }
        }
        float z0 = skyMap.read(uint2(origin + clamp(int2(center), int2(0), last))).x;
        if (z0 > c.z + bias) { found += 1.0; reach += z0 - c.z; }
        if (found == 0.0) continue;

        float radius = clamp(0.35 * reach / found / depthPerWorld / texel, 1.0, 16.0);
        float shade = 0.0;
        for (int k = 0; k < 8; ++k) {
          float r = sqrt((float(k) + 0.5) / 8.0) * radius;
          float a = angle + float(k) * 2.399963;
          int2 t = clamp(int2(center + float2(cos(a), sin(a)) * r), int2(0), last);
          shade += skyMap.read(uint2(origin + t)).x > c.z + bias + r * slope ? 1.0 : 0.0;
        }
        blocked += shade / 8.0 * facing;
      }

      // the views facing straight up sum to half their count, a full cosine lobe
      return saturate(1.0 - blocked / 8.0);
    }
    """#
}
