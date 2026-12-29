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

extension Akari.RenderGraph
{
  /// Cooks the Hosek Wilkie clear sky into the environment cube, using meshula's clear sky models under the BSD 3
  /// clause license.
  struct HosekWilkieShader: ShaderProgram
  {
    /// Whether this bakes the sky without its clouds, into the clear copy the background lays its clouds over.
    var clear = false

    /// The runtime hands the model's table to a shader named for the model, bare or with the labfx_sky_ prefix, so the
    /// clear bake takes the prefixed spelling of the same model.
    var name: String
    {
      clear ? "labfx_sky_hosek-wilkie" : "hosek-wilkie"
    }

    var uniforms: [Declaration]
    {
      Uniforms.sunHeight
      Uniforms.sunAzimuth
      Uniforms.moonHighest
      Uniforms.moonTint
      Uniforms.skySunDirection
      Uniforms.skySunIrradiance
      Uniforms.zUp
      Uniforms.skyClouds
      Uniforms.skyCloudLook
      Uniforms.skyCloudGlow
      Uniforms.skyCloudDetail
    }

    var stages: [Stage]
    {
      Stage(.compute,
            glsl: variant(Self.computeGLSL),
            msl: variant(Self.computeMSL))
    }

    /// The bake as written, or the clear one that skips the clouds and writes the clear copy.
    private func variant(_ source: String) -> String
    {
      guard clear else { return source }

      return source
        .replacingOccurrences(of: "bool CLEAR_SKY = false;", with: "bool CLEAR_SKY = true;")
        .replacingOccurrences(of: "o_envCube_texture", with: "o_skyClear_texture")
    }

    static let computeGLSL = #"""
      const bool CLEAR_SKY = false;
      \#(ShaderLibrary.skyCloudsGLSL)
      const float PI = 3.14159265358979323846;
      const float SKY_SCALE = 0.02;
      const float SKY_CEILING = 4.0;
      const vec3 MOON_SKY = vec3(0.0825, 0.0825, 0.0868);  // skyMoonIrradiance over skySunIrradiance
      const float MOON_START = -0.09;  // LightSettings.moonRise

      // `sunAzimuth` turns the sun from its original bearing, and zero keeps the sky as it was.
      const float SUN_AZ0= 0.674742;      // atan2(0.4, 0.5)
      const float SUN_R0  = 0.640312;      // length(vec2(0.4, 0.5))

      vec3 cubeFaceDir(vec2 uv, int face)
      {
        float u = uv.x * 2.0 - 1.0;
        float v = uv.y * 2.0 - 1.0;
        if (face == 0) return normalize(vec3( 1.0, -v, -u));
        if (face == 1) return normalize(vec3(-1.0, -v,  u));
        if (face == 2) return normalize(vec3( u,  1.0, -v));
        if (face == 3) return normalize(vec3( u, -1.0,  v));
        if (face == 4) return normalize(vec3( u, -v,  1.0));
        return normalize(vec3(-u, -v, -1.0));
      }

      float hosekWilkieSkyRadiance(mat3 config, float cosTheta, float gamma)
      {
        cosTheta = max(cosTheta, 0.0);
        float expM = exp(config[1][1] * gamma);
        float rayM = cos(gamma) * cos(gamma);
        float mieM = (1.0 + rayM) / pow(1.0 + config[2][2] * config[2][2]
                     - 2.0 * config[2][2] * cos(gamma), 1.5);
        float zenith = sqrt(cosTheta);
        return (1.0 + config[0][0] * exp(config[0][1] / (cosTheta + 0.01)))
             * (config[0][2] + config[1][0] * expM
                + config[1][2] * rayM + config[2][0] * mieM
                + config[2][1] * zenith);
      }

      void main()
      {
        ivec3 gid = ivec3(gl_GlobalInvocationID);
        ivec2 texel = gid.xy;
        int face = gid.z;
        ivec2 size = imageSize(o_envCube_texture);
        if (texel.x >= size.x || texel.y >= size.y || face >= 6) return;

        float u = (float(texel.x) + 0.5) / float(size.x);
        float v = (float(texel.y) + 0.5) / float(size.y);
        vec3 dir = cubeFaceDir(vec2(u, v), face);

        // The sky fades out as the sun sinks below the horizon, and the moon lights it from the other side.
        float nightFade = smoothstep(-0.3, 0.05, sunHeight);
        vec3 lights[2] = vec3[2](vec3(nightFade), MOON_SKY * moonTint.rgb * smoothstep(0.0, 0.05, MOON_START - sunHeight) * (1.0 - nightFade));
        vec3 total = vec3(0.0);
        // the sky high overhead, which lights the clouds from above
        vec3 overhead = vec3(0.0);
        vec3 overheadDir = normalize(vec3(0.15, 1.0, 0.1));

        float skyCosTheta = max(dir.y, 0.001);
        vec3 horizonDir = normalize(vec3(dir.x, 0.0, dir.z));
        float horizonCosTheta = 0.0;

        float sigma = 0.12;
        float gaussianFactor = exp(-(dir.y * dir.y) / (2.0 * sigma * sigma));

        for (int light = 0; light < 2; light++) {
          if (lights[light].z <= 0.0) continue;

          // The moon comes up once the sun is six degrees down, rising from just under the horizon to its highest point
          // at midnight.
          float moon = clamp((MOON_START - sunHeight) / (1.0 + MOON_START), 0.0, 1.0) * (moonHighest + 0.5) - 0.5;

          // The height runs from the horizon at 0 to 75 degrees up at 1.
          float height = light == 0 ? sunHeight : moon / 75.0 - 0.01;
          float elevation = clamp(height + 0.01, 0.0, 1.0) * 75.0 * PI / 180.0;
          float azimuth = SUN_AZ0 + sunAzimuth + (light == 0 ? 0.0 : PI);
          float level = SUN_R0 * cos(elevation);
          vec3 lightDir = normalize(vec3(level * sin(azimuth), sin(elevation), -level * cos(azimuth)));

          float gammaSky = acos(clamp(dot(dir, lightDir), -1.0, 1.0));
          float gammaHorizon = acos(clamp(dot(horizonDir, lightDir), -1.0, 1.0));
          float gammaOverhead = acos(clamp(dot(overheadDir, lightDir), -1.0, 1.0));

          // Blend the model's coefficients for this elevation.
          float se = pow(clamp(height, 0.0, 1.0), 1.0 / 3.0);
          float remE = 1.0 - se;
          float e0 = remE*remE*remE*remE*remE;
          float e1 = 5.0*remE*remE*remE*remE*se;
          float e2 = 10.0*remE*remE*remE*se*se;
          float e3 = 10.0*remE*remE*se*se*se;
          float e4 = 5.0*remE*se*se*se*se;
          float e5 = se*se*se*se*se;

          vec3 skyColor = vec3(0.0), horizonColor = vec3(0.0), overheadColor = vec3(0.0);

          for (int ch = 0; ch < 3; ch++) {
            int chOff = ch * 1080;
            int radOff = 3240 + ch * 120;
            mat3 cfg;

            for (int i = 0; i < 9; i++) {
              int b = chOff + 54 + i;
              float lo = e0*hosek_wilkie_data.values[b] + e1*hosek_wilkie_data.values[b+9]
                       + e2*hosek_wilkie_data.values[b+18] + e3*hosek_wilkie_data.values[b+27]
                       + e4*hosek_wilkie_data.values[b+36] + e5*hosek_wilkie_data.values[b+45];

              int b2 = chOff + 108 + i;
              float hi = e0*hosek_wilkie_data.values[b2] + e1*hosek_wilkie_data.values[b2+9]
                       + e2*hosek_wilkie_data.values[b2+18] + e3*hosek_wilkie_data.values[b2+27]
                       + e4*hosek_wilkie_data.values[b2+36] + e5*hosek_wilkie_data.values[b2+45];
              cfg[i / 3][i % 3] = 0.8 * lo + 0.2 * hi;
            }

            int rb = radOff + 6;
            float radLo = e0*hosek_wilkie_data.values[rb] + e1*hosek_wilkie_data.values[rb+1]
                        + e2*hosek_wilkie_data.values[rb+2] + e3*hosek_wilkie_data.values[rb+3]
                        + e4*hosek_wilkie_data.values[rb+4] + e5*hosek_wilkie_data.values[rb+5];
            rb = radOff + 12;
            float radHi = e0*hosek_wilkie_data.values[rb] + e1*hosek_wilkie_data.values[rb+1]
                        + e2*hosek_wilkie_data.values[rb+2] + e3*hosek_wilkie_data.values[rb+3]
                        + e4*hosek_wilkie_data.values[rb+4] + e5*hosek_wilkie_data.values[rb+5];
            float rad = 0.8 * radLo + 0.2 * radHi;

            skyColor[ch] = hosekWilkieSkyRadiance(cfg, skyCosTheta, gammaSky) * rad;
            horizonColor[ch] = hosekWilkieSkyRadiance(cfg, horizonCosTheta, gammaHorizon) * rad;
            overheadColor[ch] = hosekWilkieSkyRadiance(cfg, overheadDir.y, gammaOverhead) * rad;
          }

          total += mix(skyColor, horizonColor, gaussianFactor * 0.5) * lights[light];
          overhead += overheadColor * lights[light];
        }

        vec3 color = total * SKY_SCALE;

        // the clouds lie over the sky here for the lighting and the reflections, and the background draws them again
        // sharp over the clear copy
        if (!CLEAR_SKY && u_skyCloudLook.w > 0.5) {
          vec3 light = mix(u_skySunDirection.xyz, vec3(u_skySunDirection.x, u_skySunDirection.z, -u_skySunDirection.y), u_zUp);
          vec3 above = skyOvercast(overhead * SKY_SCALE, u_skySunIrradiance.rgb, u_skyClouds);
          vec4 clouds = skyClouds(dir, light, u_skySunIrradiance.rgb, above, 2.0 / float(size.x), u_skyClouds, u_skyCloudLook,
                                  u_skyCloudGlow, u_skyCloudDetail);
          color = skyOvercast(color, u_skySunIrradiance.rgb, u_skyClouds) * clouds.a + clouds.rgb;
        }

        imageStore(o_envCube_texture, ivec3(texel, face),
                   vec4(clamp(color, vec3(0.0), vec3(SKY_CEILING)), 1.0));
      }
      """#

    static let computeMSL = #"""
      constexpr constant bool CLEAR_SKY = false;
      \#(ShaderLibrary.skyCloudsMSL)
      constexpr constant float PI = 3.14159265358979323846;
      constexpr constant float SKY_SCALE = 0.02;
      constexpr constant float SKY_CEILING = 4.0;
      constexpr constant float3 MOON_SKY = float3(0.0825, 0.0825, 0.0868);  // skyMoonIrradiance over skySunIrradiance
      constexpr constant float MOON_START = -0.09;  // LightSettings.moonRise

      // `sunAzimuth` turns the sun from its original bearing, and zero keeps the sky as it was.
      constexpr constant float SUN_AZ0 = 0.674742;      // atan2(0.4, 0.5)
      constexpr constant float SUN_R0  = 0.640312;      // length(float2(0.4, 0.5))

      float3 cubeFaceDir(float2 uv, int face)
      {
        float u = uv.x * 2.0 - 1.0;
        float v = uv.y * 2.0 - 1.0;
        if (face == 0) return normalize(float3( 1.0, -v, -u));
        if (face == 1) return normalize(float3(-1.0, -v,  u));
        if (face == 2) return normalize(float3( u,  1.0,  v));
        if (face == 3) return normalize(float3( u, -1.0, -v));
        if (face == 4) return normalize(float3( u, -v,  1.0));
        return normalize(float3(-u, -v, -1.0));
      }

      float hosekWilkieSkyRadiance(float3x3 config, float cosTheta, float gamma)
      {
        cosTheta = max(cosTheta, 0.0);
        float expM = exp(config[1][1] * gamma);
        float rayM = cos(gamma) * cos(gamma);
        float mieM = (1.0 + rayM) / pow(1.0 + config[2][2] * config[2][2]
                     - 2.0 * config[2][2] * cos(gamma), 1.5);
        float zenith = sqrt(cosTheta);
        return (1.0 + config[0][0] * exp(config[0][1] / (cosTheta + 0.01)))
             * (config[0][2] + config[1][0] * expM
                + config[1][2] * rayM + config[2][0] * mieM
                + config[2][1] * zenith);
      }

      //@main
      {
        uint2 texel = gid.xy;
        uint face = gid.z;
        uint2 size = uint2(o_envCube_texture.get_width(), o_envCube_texture.get_height());
        if (texel.x >= size.x || texel.y >= size.y || face >= 6) return;

        float u = (float(texel.x) + 0.5) / float(size.x);
        float v = (float(texel.y) + 0.5) / float(size.y);
        float3 dir = cubeFaceDir(float2(u, v), int(face));

        // The sky fades out as the sun sinks below the horizon, and the moon lights it from the other side.
        float nightFade = smoothstep(-0.3, 0.05, sunHeight);
        float3 lights[2] = { float3(nightFade), MOON_SKY * moonTint.rgb * smoothstep(0.0, 0.05, MOON_START - sunHeight) * (1.0 - nightFade) };
        float3 total = float3(0.0);
        // the sky high overhead, which lights the clouds from above
        float3 overhead = float3(0.0);
        float3 overheadDir = normalize(float3(0.15, 1.0, 0.1));

        float skyCosTheta = max(dir.y, 0.001);
        float3 horizonDir = normalize(float3(dir.x, 0.0, dir.z));
        float horizonCosTheta = 0.0;

        float sigma = 0.12;
        float gaussianFactor = exp(-(dir.y * dir.y) / (2.0 * sigma * sigma));

        for (int light = 0; light < 2; light++) {
          if (lights[light].z <= 0.0) continue;

          // The moon comes up once the sun is six degrees down, rising from just under the horizon to its highest point
          // at midnight.
          float moon = clamp((MOON_START - sunHeight) / (1.0 + MOON_START), 0.0, 1.0) * (moonHighest + 0.5) - 0.5;

          // The height runs from the horizon at 0 to 75 degrees up at 1.
          float height = light == 0 ? sunHeight : moon / 75.0 - 0.01;
          float elevation = clamp(height + 0.01, 0.0, 1.0) * 75.0 * PI / 180.0;
          float azimuth = SUN_AZ0 + sunAzimuth + (light == 0 ? 0.0 : PI);
          float level = SUN_R0 * cos(elevation);
          float3 lightDir = normalize(float3(level * sin(azimuth), sin(elevation), -level * cos(azimuth)));

          float gammaSky = acos(clamp(dot(dir, lightDir), -1.0, 1.0));
          float gammaHorizon = acos(clamp(dot(horizonDir, lightDir), -1.0, 1.0));
          float gammaOverhead = acos(clamp(dot(overheadDir, lightDir), -1.0, 1.0));

          // Blend the model's coefficients for this elevation.
          float se = pow(clamp(height, 0.0, 1.0), 1.0 / 3.0);
          float remE = 1.0 - se;
          float e0 = remE*remE*remE*remE*remE;
          float e1 = 5.0*remE*remE*remE*remE*se;
          float e2 = 10.0*remE*remE*remE*se*se;
          float e3 = 10.0*remE*remE*se*se*se;
          float e4 = 5.0*remE*se*se*se*se;
          float e5 = se*se*se*se*se;

          float3 skyColor = float3(0.0), horizonColor = float3(0.0), overheadColor = float3(0.0);

          for (int ch = 0; ch < 3; ch++) {
            int chOff = ch * 1080;
            int radOff = 3240 + ch * 120;
            float3x3 cfg;

            for (int i = 0; i < 9; i++) {
              int b = chOff + 54 + i;
              float lo = e0*hosek_wilkie_data.values[b] + e1*hosek_wilkie_data.values[b+9] + e2*hosek_wilkie_data.values[b+18]
                       + e3*hosek_wilkie_data.values[b+27] + e4*hosek_wilkie_data.values[b+36] + e5*hosek_wilkie_data.values[b+45];

              int b2 = chOff + 108 + i;
              float hi = e0*hosek_wilkie_data.values[b2] + e1*hosek_wilkie_data.values[b2+9] + e2*hosek_wilkie_data.values[b2+18]
                       + e3*hosek_wilkie_data.values[b2+27] + e4*hosek_wilkie_data.values[b2+36] + e5*hosek_wilkie_data.values[b2+45];
              cfg[i / 3][i % 3] = 0.8 * lo + 0.2 * hi;
            }

            int rb = radOff + 6;
            float radLo = e0*hosek_wilkie_data.values[rb] + e1*hosek_wilkie_data.values[rb+1] + e2*hosek_wilkie_data.values[rb+2]
                        + e3*hosek_wilkie_data.values[rb+3] + e4*hosek_wilkie_data.values[rb+4] + e5*hosek_wilkie_data.values[rb+5];
            rb = radOff + 12;
            float radHi = e0*hosek_wilkie_data.values[rb] + e1*hosek_wilkie_data.values[rb+1] + e2*hosek_wilkie_data.values[rb+2]
                        + e3*hosek_wilkie_data.values[rb+3] + e4*hosek_wilkie_data.values[rb+4] + e5*hosek_wilkie_data.values[rb+5];
            float rad = 0.8 * radLo + 0.2 * radHi;

            skyColor[ch] = hosekWilkieSkyRadiance(cfg, skyCosTheta, gammaSky) * rad;
            horizonColor[ch] = hosekWilkieSkyRadiance(cfg, horizonCosTheta, gammaHorizon) * rad;
            overheadColor[ch] = hosekWilkieSkyRadiance(cfg, overheadDir.y, gammaOverhead) * rad;
          }

          total += mix(skyColor, horizonColor, gaussianFactor * 0.5) * lights[light];
          overhead += overheadColor * lights[light];
        }

        float3 color = total * SKY_SCALE;

        // the clouds lie over the sky here for the lighting and the reflections, and the background draws them again
        // sharp over the clear copy
        if (!CLEAR_SKY && u_skyCloudLook.w > 0.5) {
          float3 light = mix(u_skySunDirection.xyz, float3(u_skySunDirection.x, u_skySunDirection.z, -u_skySunDirection.y), u_zUp);
          float3 above = skyOvercast(overhead * SKY_SCALE, u_skySunIrradiance.rgb, u_skyClouds);
          float4 clouds = skyClouds(dir, light, u_skySunIrradiance.rgb, above, 2.0 / float(size.x), u_skyClouds, u_skyCloudLook,
                                    u_skyCloudGlow, u_skyCloudDetail);
          color = skyOvercast(color, u_skySunIrradiance.rgb, u_skyClouds) * clouds.a + clouds.rgb;
        }

        o_envCube_texture.write(
            half4(half3(clamp(color, float3(0.0), float3(SKY_CEILING))), 1.0h),
            ushort2(texel), ushort(face));
      }
      """#
  }
}
