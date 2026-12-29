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
  /// The texel where each light's shaping starts, after its six texels and its outline points.
  static let lightShapingTexel = 6 + Akari.Lux.PointLight.maxOutlinePoints

  static let lightShapingMSL = #"""
    /// Applies the UsdLux shaping of the light in row `i` toward `toPoint`, which is the unit direction from the light
    /// to the shaded point. Its focus scales by the axis cosine to a power and fades to the focus tint, and its cone
    /// cuts off past the cutoff with a smoothstep from where the soft edge starts.
    float3 lightShaping(texture2d<float> lightData, int i, float3 toPoint)
    {
      float4 axisFocus = lightData.read(uint2(\#(lightShapingTexel), i));
      float4 tintCutoff = lightData.read(uint2(\#(lightShapingTexel + 1), i));
      float smoothStart = lightData.read(uint2(\#(lightShapingTexel + 2), i)).x;
      float cosOff = clamp(dot(axisFocus.xyz, toPoint), -1.0, 1.0);
      float3 shaping = float3(1.0);
      if (axisFocus.w > 0.0) {
        shaping = mix(tintCutoff.rgb, float3(1.0), pow(abs(cosOff), axisFocus.w));
      }
      if (tintCutoff.w < 3.14159) {
        float off = acos(cosOff);
        float edge = off > tintCutoff.w ? 0.0
                   : smoothStart < tintCutoff.w ? 1.0 - smoothstep(smoothStart, tintCutoff.w, off) : 1.0;
        shaping *= edge;
      }
      return shaping;
    }

    /// Returns what the light in row `i` lets through for a shadow of `shade`, fading to the light's UsdLux shadow
    /// color where it is blocked.
    float3 lightShadowed(texture2d<float> lightData, int i, float shade)
    {
      return mix(lightData.read(uint2(\#(lightShapingTexel + 2), i)).yzw, float3(1.0), shade);
    }
    """#

  static let lightShapingGLSL = #"""
    /// Applies the UsdLux shaping of the light in row `i` toward `toPoint`, which is the unit direction from the light
    /// to the shaded point.
    vec3 lightShaping(sampler2D lightData, int i, vec3 toPoint)
    {
      vec4 axisFocus = texelFetch(lightData, ivec2(\#(lightShapingTexel), i), 0);
      vec4 tintCutoff = texelFetch(lightData, ivec2(\#(lightShapingTexel + 1), i), 0);
      float smoothStart = texelFetch(lightData, ivec2(\#(lightShapingTexel + 2), i), 0).x;
      float cosOff = clamp(dot(axisFocus.xyz, toPoint), -1.0, 1.0);
      vec3 shaping = vec3(1.0);
      if (axisFocus.w > 0.0) {
        shaping = mix(tintCutoff.rgb, vec3(1.0), pow(abs(cosOff), axisFocus.w));
      }
      if (tintCutoff.w < 3.14159) {
        float off = acos(cosOff);
        float edge = off > tintCutoff.w ? 0.0
                   : smoothStart < tintCutoff.w ? 1.0 - smoothstep(smoothStart, tintCutoff.w, off) : 1.0;
        shaping *= edge;
      }
      return shaping;
    }

    /// Returns what the light in row `i` lets through for a shadow of `shade`, fading to the light's UsdLux shadow
    /// color where it is blocked.
    vec3 lightShadowed(sampler2D lightData, int i, float shade)
    {
      return mix(texelFetch(lightData, ivec2(\#(lightShapingTexel + 2), i), 0).yzw, vec3(1.0), shade);
    }
    """#

  /// Lambert's polygon integral clipped to the horizon, which a rect or glowing mesh lights and highlights with.
  static let polygonLightMSL = #"""
    // Returns one edge of the Lambert polygon integral, using a rational fit instead of acos.
    float lambertArc(float3 a, float3 b)
    {
      float x = dot(a, b);
      float y = abs(x);
      float fit = (0.8543985 + (0.4965155 + 0.0145206 * y) * y) / (3.4175940 + (4.1616724 + y) * y);
      float arcOverSine = x > 0.0 ? fit : 0.5 * rsqrt(max(1.0 - x * x, 1e-7)) - fit;
      return 6.2831853 * arcOverSine * (a.x * b.y - a.y * b.x);
    }

    // Adds a clipped polygon's next vertex to its running edge integral, where the horizon is the z = 0 plane. Each
    // vertex is normalized once as it joins, and both edges meeting there share it.
    void polygonStep(float3 a, float3 b, thread float3& first, thread float3& last, thread bool& started, thread float& sum)
    {
      if (a.z >= 0.0) {
        float3 an = normalize(a);
        if (started) sum += lambertArc(last, an); else first = an;
        last = an;
        started = true;
      }
      if ((a.z >= 0.0) != (b.z >= 0.0)) {
        float3 cn = normalize(a + (b - a) * (a.z / (a.z - b.z)));
        if (started) sum += lambertArc(last, cn); else first = cn;
        last = cn;
        started = true;
      }
    }
    """#
}
