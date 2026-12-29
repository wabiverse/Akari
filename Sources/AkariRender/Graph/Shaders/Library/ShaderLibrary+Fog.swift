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
  static let fogMSL = #"""
    float fogHash(float3 p)
    {
      p = fract(p * 0.3183099 + 0.1);
      p *= 17.0;
      return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
    }

    float fogNoise(float3 x)
    {
      float3 i = floor(x), f = x - i;
      f = f * f * (3.0 - 2.0 * f);
      return mix(mix(mix(fogHash(i), fogHash(i + float3(1, 0, 0)), f.x),
                     mix(fogHash(i + float3(0, 1, 0)), fogHash(i + float3(1, 1, 0)), f.x), f.y),
                 mix(mix(fogHash(i + float3(0, 0, 1)), fogHash(i + float3(1, 0, 1)), f.x),
                     mix(fogHash(i + float3(0, 1, 1)), fogHash(i + float3(1, 1, 1)), f.x), f.y), f.z);
    }

    float fogFbm(float3 p, int octaves)
    {
      float sum = 0.0, amplitude = 0.5, norm = 0.0;
      for (int i = 0; i < octaves; ++i) {
        sum += fogNoise(p) * amplitude;
        norm += amplitude;
        amplitude *= 0.5;
        p = float3x3(float3(0.0, 0.8, 0.6), float3(-0.8, 0.36, -0.48), float3(-0.6, -0.48, 0.64)) * p * 2.03;
      }
      return sum / norm;
    }

    /// Returns the fog's density at `world`. It is an even haze plus a floor layer broken into wind blown wisps, parted
    /// and dragged by the disturbers.
    float fogDensity(float3 world, float base, float4 noise, float4 flow, float4 layer, float zUp, texture2d<float> disturbers,
                     texture3d<float> sim, sampler simSmp, float4 simMin, float4 simMax)
    {
      if (simMin.w > 0.5) {
        float3 uvw = (world - simMin.xyz) / max(simMax.xyz - simMin.xyz, float3(1e-4));
        if (zUp < 0.5) uvw = uvw.xzy;
        if (all(uvw >= 0.0) && all(uvw <= 1.0)) {
          // The simulated fog is drawn per pixel by its own march, so only the haze is left here.
          return layer.z;
        }
      }

      float3 up = zUp > 0.5 ? float3(0.0, 0.0, 1.0) : float3(0.0, 1.0, 0.0);
      float height = dot(world, up) - layer.x;
      float profile = layer.y > 0.0 ? exp(-max(height, 0.0) / layer.y) : 1.0;

      float keep = 1.0;
      float3 drag = float3(0.0);
      float poured = 0.0;
      int count = int(layer.w);
      for (int i = 0; i < count; ++i) {
        float4 pr = disturbers.read(uint2(0, i));
        float4 motion = disturbers.read(uint2(1, i));
        float3 v = motion.xyz;
        float3 d = world - pr.xyz;
        float dist = length(d);
        float r = max(pr.w, 1e-3);

        // A disturber with a negative lift pours fog out instead of parting it, making a bank that lies thick on the
        // floor.
        if (motion.w < 0.0) {
          float above = dot(d, up);
          float outward = length(d - up * above) / r;
          float pour = -motion.w * (1.0 - smoothstep(0.1, 1.0, outward)) * exp(-max(above, 0.0) / (0.2 * r));

          // The bank billows and rolls over itself as the wind carries it along, in rolls that grow with it.
          if (pour > 1e-4) {
            float t = flow.w;
            float3 q = (world - drag - flow.xyz * t) / max(2.2, 0.14 * r);
            q += (float3(fogFbm(q * 0.6 + float3(0.0, -t * 0.12, 0.0), 2), fogFbm(q * 0.6 + float3(5.2, 1.3, 7.1 + t * 0.1), 2),
                         fogFbm(q * 0.6 + float3(2.8, 9.4 - t * 0.08, 3.3), 2)) * 2.0 - 1.0) * 1.3;
            float billow = smoothstep(0.3, 0.72, fogFbm(q, 4));
            poured += pour * (0.12 + 1.6 * billow * billow);
          }
          continue;
        }

        keep *= mix(1.0, smoothstep(0.35 * r, 1.1 * r, dist), saturate(0.4 + length(v) * 0.5));
        float speed = length(v);
        if (speed > 1e-3) {
          float3 dir = v / speed;
          float behind = saturate(-dot(d, dir) / (3.0 * r) + 0.4);
          float wake = exp(-dot(d, d) / (4.0 * r * r)) * behind;

          // The fog is dragged along and rolled about the axis across the motion, curling behind it.
          float3 axis = normalize(cross(dir, up) + float3(1e-5, 0.0, 0.0));
          drag += (v * 0.25 + cross(axis, d) * (speed * 0.6 / r)) * wake * 0.5;
        }
      }

      float density = base * profile;
      if (noise.x > 0.0 && density > 0.0) {
        float t = flow.w;

        float3 q = (world - drag - flow.xyz * t) / max(noise.y, 1e-4);
        float churn = 0.6 + 1.6 * noise.w;
        float3 slow = q * 0.45 + float3(0.0, 0.0, t * (0.05 + 0.25 * noise.w));
        float3 warp = float3(fogFbm(slow, 3), fogFbm(slow + float3(5.2, 1.3, 7.1), 3), fogFbm(slow + float3(2.8, 9.4, 3.3), 3)) * 2.0 - 1.0;
        q += warp * churn;

        // The noise is ridged along fbm's middle isosurface, so the fog gathers into rolling sheets and tendrils with
        // clear air between them.
        float n = fogFbm(q, int(noise.z));
        float sheet = saturate(1.0 - abs(n - 0.5) * 10.0);
        float wisps = sheet * sheet * 3.2 + smoothstep(0.56, 0.68, n) * 1.2;
        density *= mix(1.0, wisps, noise.x);
      }

      return (density + poured + layer.z) * keep;
    }
    """#

  /// One depth boundary of the integrated froxel fog at froxel `f`, read smoothly across the froxels round it.
  static let volumeBoundaryMSL = #"""
    // a froxel spans eight pixels, so a straight bilinear read draws its grid wherever the fog thickens from one froxel
    // to the next. a cubic b-spline read from four bilinear taps joins the froxels smoothly instead
    float4 volumeBoundary(int b, float2 f, float2 grid, float2 atlasSize,
                          texture2d<float> integrated, sampler integratedSmp)
    {
      if (b == 0) return float4(0.0, 0.0, 0.0, 1.0);
      float2 origin = float2(float((b - 1) % 8), float((b - 1) / 8)) * grid;

      float2 cell = f - 0.5;
      float2 i = floor(cell);
      float2 t = cell - i;
      float2 t2 = t * t;
      float2 t3 = t2 * t;
      float2 w0 = (1.0 - 3.0 * t + 3.0 * t2 - t3) / 6.0;
      float2 w1 = (4.0 - 6.0 * t2 + 3.0 * t3) / 6.0;
      float2 w2 = (1.0 + 3.0 * t + 3.0 * t2 - 3.0 * t3) / 6.0;
      float2 w3 = t3 / 6.0;
      float2 g0 = w0 + w1;
      float2 g1 = w2 + w3;
      float2 low = clamp(i - 0.5 + w1 / g0, float2(0.5), grid - 0.5);
      float2 high = clamp(i + 1.5 + w3 / g1, float2(0.5), grid - 0.5);

      float4 a = integrated.sample(integratedSmp, (origin + low) / atlasSize);
      float4 c = integrated.sample(integratedSmp, (origin + float2(high.x, low.y)) / atlasSize);
      float4 d = integrated.sample(integratedSmp, (origin + float2(low.x, high.y)) / atlasSize);
      float4 e = integrated.sample(integratedSmp, (origin + high) / atlasSize);
      return g0.y * (g0.x * a + g1.x * c) + g1.y * (g0.x * d + g1.x * e);
    }
    """#

  /// The integrated froxel fog between the eye and a view depth, as light added in rgb and the share let through in a.
  /// The opaque resolve lays it over what it shades, and the transparent composite over the glass and water in front.
  static let volumeFogMSL = #"""
    \#(volumeBoundaryMSL)

    float4 volumeFog(float2 fragCoord, float viewDepth,
                     texture2d<float> integrated, sampler integratedSmp, constant Uniforms& u)
    {
      if (u.u_volume.z < 0.5) return float4(0.0, 0.0, 0.0, 1.0);
      float2 atlasSize = float2(integrated.get_width(), integrated.get_height());
      float2 grid = u.u_volumeRange.zw;
      float2 f = clamp(fragCoord / (8.0 * u.u_halfScale.xy), float2(0.5), grid - 0.5);
      float t = sqrt(saturate((viewDepth - u.u_volumeRange.x) / (u.u_volumeRange.y - u.u_volumeRange.x))) * 64.0;
      int b = min(int(t), 63);
      return mix(volumeBoundary(b, f, grid, atlasSize, integrated, integratedSmp),
                 volumeBoundary(b + 1, f, grid, atlasSize, integrated, integratedSmp), t - float(b));
    }

    // Lays the fog in front of a see through surface over it. What the surface lets through was read from the
    // resolve, which already fogged it all the way back, so only the surface's own light takes the near fog, and the
    // near fog's glow comes in for the share the surface keeps from passing.
    float3 fogInFront(float3 color, float3 through, float3 passes, float4 fog)
    {
      return (color - through) * fog.a + through + (1.0 - passes) * fog.rgb;
    }
    """#

  /// The same boundary read for the GL backend, from the shader's own integrated fog sampler.
  static let volumeBoundaryGLSL = #"""
    vec4 volumeBoundary(int b, vec2 f, vec2 grid, vec2 atlasSize)
    {
      if (b == 0) return vec4(0.0, 0.0, 0.0, 1.0);
      vec2 origin = vec2(float((b - 1) % 8), float((b - 1) / 8)) * grid;

      vec2 cell = f - 0.5;
      vec2 i = floor(cell);
      vec2 t = cell - i;
      vec2 t2 = t * t;
      vec2 t3 = t2 * t;
      vec2 w0 = (1.0 - 3.0 * t + 3.0 * t2 - t3) / 6.0;
      vec2 w1 = (4.0 - 6.0 * t2 + 3.0 * t3) / 6.0;
      vec2 w2 = (1.0 + 3.0 * t + 3.0 * t2 - 3.0 * t3) / 6.0;
      vec2 w3 = t3 / 6.0;
      vec2 g0 = w0 + w1;
      vec2 g1 = w2 + w3;
      vec2 low = clamp(i - 0.5 + w1 / g0, vec2(0.5), grid - 0.5);
      vec2 high = clamp(i + 1.5 + w3 / g1, vec2(0.5), grid - 0.5);

      vec4 a = texture(u_volumeIntegrated_texture, (origin + low) / atlasSize);
      vec4 c = texture(u_volumeIntegrated_texture, (origin + vec2(high.x, low.y)) / atlasSize);
      vec4 d = texture(u_volumeIntegrated_texture, (origin + vec2(low.x, high.y)) / atlasSize);
      vec4 e = texture(u_volumeIntegrated_texture, (origin + high) / atlasSize);
      return g0.y * (g0.x * a + g1.x * c) + g1.y * (g0.x * d + g1.x * e);
    }
    """#

  /// The same fog for the GL backend, read from the resolve's own samplers.
  static let volumeFogGLSL = #"""
    \#(volumeBoundaryGLSL)

    vec4 volumeFog(vec2 fragCoord, float viewDepth)
    {
      if (u_volume.z < 0.5) return vec4(0.0, 0.0, 0.0, 1.0);
      vec2 atlasSize = vec2(textureSize(u_volumeIntegrated_texture, 0));
      vec2 grid = u_volumeRange.zw;
      vec2 f = clamp(fragCoord / (8.0 * u_halfScale.xy), vec2(0.5), grid - 0.5);
      float u = sqrt(clamp((viewDepth - u_volumeRange.x) / (u_volumeRange.y - u_volumeRange.x), 0.0, 1.0)) * 64.0;
      int b = min(int(u), 63);
      return mix(volumeBoundary(b, f, grid, atlasSize), volumeBoundary(b + 1, f, grid, atlasSize), u - float(b));
    }
    """#
}
