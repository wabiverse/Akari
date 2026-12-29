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
  /// The shader drawn by the `transparent` pass.
  struct MeshTransparentShader: ShaderProgram
  {
    /// Every transparent surface, or only those behind the nearest glass.
    enum Layer
    {
      case all
      case behind
    }

    var layer: Layer = .all

    var name: String
    {
      layer == .all ? "mesh-transparent" : "mesh-transparent-behind"
    }

    var uniforms: [Declaration]
    {
      Uniforms.iblTint
      Samplers.materialAtlas
      Samplers.colorAtlas
      Samplers.normalAtlas
      Samplers.emissiveAtlas
      Samplers.materialConstants
      Samplers.primStyle
      Sampler(GBuffer.position)
      Sampler(GBuffer.normal)
      Sampler(PrefilteredBuffer.prefiltered, .samplerCube)
      Sampler(IrradianceBuffer.irradiance, .samplerCube)
      Uniforms.prevViewProj
      Uniforms.currViewProj
      Uniforms.view
      Uniforms.proj
      Uniforms.sunDirection
      Uniforms.sunIrradiance
      Uniforms.iblEnabled
      Uniforms.zUp
      Uniforms.transparency
      Uniforms.frameIndex
      Uniforms.pointLightCount
      Samplers.pointLightData
      Samplers.ltcMatrix
      Samplers.ltcAmplitude
      if layer == .behind { Sampler(GlassFrontBuffer.glassFront) }
    }

    var varyings: [Declaration]
    {
      Varying<SIMD3<Float>>("posEye")
      Varying<SIMD3<Float>>("normalEye")
      Varying<SIMD2<Float>>("uv")
      Varying<Float>("primId")
      Varying<SIMD4<Float>>("currClip")
      Varying<SIMD4<Float>>("prevClip")
      Varying<SIMD3<Float>>("posWorld")
      Varying<SIMD3<Float>>("bary")
      Varying<Float>("assembled")
      Varying<SIMD4<Float>>("vcolor")
      Varying<Float>("tri")
    }

    var stages: [Stage]
    {
      Stage(.vertex,
            glsl: vertexGLSL,
            msl: vertexMSL)
      {
        Attribute<SIMD4<Float>>("a_position", .position)
        Attribute<SIMD4<Float>>("a_color", .color)
        Attribute<SIMD3<Float>>("a_normal", .normal)
        Attribute<SIMD2<Float>>("a_uv", .texcoord)
        Attribute<SIMD4<Float>>("a_tangent", .tangent)
      }
      Stage(.fragment,
            glsl: ShaderLibrary.metalOnly,
            msl: fragmentMSL)
    }

    let vertexGLSL = #"""
      void main()
      {
        vec4 ep = u_modelview * vec4(a_position.xyz, 1.0);
        var.posEye = ep.xyz;
        var.normalEye = normalize(u_normalMatrix * a_normal);
        var.uv = a_uv;
        var.primId = a_color.r;
        var.currClip = u_currViewProj * vec4(a_position.xyz, 1.0);
        var.prevClip = u_prevViewProj * vec4(a_color.yzw, 1.0);
        var.posWorld = a_position.xyz;
        var.tri = a_tangent.x;

        float hidden = floor(a_position.w / 8.0);
        float cornerCode = a_position.w - hidden * 8.0;
        float corner = floor(cornerCode * 0.5);
        var.assembled = clamp(cornerCode - corner * 2.0, 0.0, 1.0);
        var.bary = corner < 0.5 ? vec3(1.0, 0.0, 0.0) : corner < 1.5 ? vec3(0.0, 1.0, 0.0) : vec3(0.0, 0.0, 1.0);

        float packed = a_uv.x < 0.0 ? a_uv.y - 1.0 : -1.0;
        var.vcolor = packed >= 0.0 ? vec4(floor(packed / 65536.0), mod(floor(packed / 256.0), 256.0), mod(packed, 256.0), 255.0) / 255.0
                                   : vec4(0.0);

        gl_Position = u_modelviewProjection * vec4(a_position.xyz, 1.0);
      }
      """#

    let vertexMSL = #"""
      //@main
      {
        float4 objPos = float4(a_position.xyz, 1.0);
        float4 worldPos = u_instance * objPos;
        float4 ep = u_modelview * objPos;
        var.posEye = ep.xyz;
        var.normalEye = normalize(u_normalMatrix * a_normal);
        var.uv = a_uv;
        var.primId = a_color.r;
        var.currClip = u_currViewProj * worldPos;
        var.prevClip = u_prevViewProj * (u_instance * float4(a_color.yzw, 1.0));
        var.posWorld = worldPos.xyz;
        var.tri = a_tangent.x;

        float hidden = floor(a_position.w / 8.0);
        float cornerCode = a_position.w - hidden * 8.0;
        float corner = floor(cornerCode * 0.5);
        var.assembled = saturate(cornerCode - corner * 2.0);
        var.bary = corner < 0.5 ? float3(1.0, 0.0, 0.0) : corner < 1.5 ? float3(0.0, 1.0, 0.0) : float3(0.0, 0.0, 1.0);

        float packed = a_uv.x < 0.0 ? a_uv.y - 1.0 : -1.0;
        var.vcolor = packed >= 0.0 ? float4(floor(packed / 65536.0), fmod(floor(packed / 256.0), 256.0), fmod(packed, 256.0), 255.0) / 255.0
                                   : float4(0.0);

        gl_Position = u_modelviewProjection * objPos;
      }
      """#

    var fragmentMSL: String
    {
      #"""
      \#(ShaderLibrary.cameraMSL)
      \#(ShaderLibrary.styleMSL)
      \#(ShaderLibrary.lightShapingMSL)
      \#(ShaderLibrary.polygonLightMSL)
      \#(ShaderLibrary.glassSurfaceMSL)

      // Returns whether a lamp's light reaches the glass from a spot, by walking to it across the screen. Only a surface the
      // way goes into blocks it, and never one that it passes behind.
      float lightSeen(float3 from, float3 to, float phase, uint2 px, float4x4 proj, texture2d<float> positions, texture2d<float> normals)
      {
        const int steps = 24;
        float2 size = float2(positions.get_width(), positions.get_height());
        auto pixelOf = [&](float3 p) {
          float4 clip = proj * float4(p, 1.0);
          return (clip.xy / max(clip.w, 1e-6) * 0.5 + 0.5) * size;
        };

        float2 here = pixelOf(from), center = float2(px) + 0.5;
        bool flipped = abs(size.y - here.y - center.y) < abs(here.y - center.y) - 1.0;
        float lastZ = from.z;
        bool wasSeen = true;
        for (int k = 1; k <= steps; ++k) {
          // What blocks a lamp mostly stands close by, so the steps crowd toward the glass.
          float along = (float(k) - phase) / float(steps);
          float3 at = mix(from, to, along * along);
          if (at.z > -1e-3) return 1.0;

          float2 pixel = pixelOf(at);
          if (flipped) pixel.y = size.y - pixel.y;
          if (any(pixel < 0.0) || any(pixel >= size)) return 1.0;

          uint2 texel = uint2(pixel);
          float gap = normals.read(texel).a >= 0.5 ? positions.read(texel).z - at.z : -1.0;
          bool seen = gap <= 0.01 * abs(at.z);
          if (!seen && wasSeen && gap <= abs(at.z - lastZ) + 0.02 * abs(at.z)) return 0.0;

          wasSeen = seen;
          lastZ = at.z;
        }
        return 1.0;
      }

      // Returns how much of a lamp's light reaches the glass. A rough highlight gathers from a patch of the lamp and not
      // from one spot, so it is hidden bit by bit as something moves across that patch.
      float lightReaches(float3 from, float3 to, float3 acrossX, float3 acrossY, float noise, uint2 px, float4x4 proj,
                         texture2d<float> positions, texture2d<float> normals)
      {
        const int rays = 6;
        float seen = 0.0;
        for (int k = 0; k < rays; ++k) {
          float turn = 2.399963 * float(k) + 6.2831853 * noise;
          float wide = sqrt((float(k) + noise) / float(rays));
          float phase = fract(noise + 0.618034 * float(k));
          seen += lightSeen(from, to + (acrossX * cos(turn) + acrossY * sin(turn)) * wide, phase, px, proj, positions, normals);
        }
        return seen / float(rays);
      }

      //@main
      {
        if (styleTexel(u_primStyle, var.primId, 4).y < 0.5) discard_fragment();

        int row = int(-var.uv.x + 0.5) - 1;
        float2 atlasScale;
        float2 auv = atlasPlace(var.uv, u_materialConstants, atlasScale);
        gradient2d atlasGrad = gradient2d(dfdx(var.uv) * atlasScale, dfdy(var.uv) * atlasScale);
        float4 mat = u_material_atlas.sample(u_material_atlas_smp, auv, atlasGrad);
        float3 albedo = u_color_atlas.sample(u_color_atlas_smp, auv, atlasGrad).rgb;
        float3 emission = float3(0.0);
        if (row >= 0) {
          // 128 material rows share a scanline. See `MaterialAtlas.constantsRowsPerLine`.
          uint line = uint(row) >> 7u;
          uint base = uint(row & 127) * 4u;
          float4 c0 = u_materialConstants.read(uint2(base, line));
          float4 c1 = u_materialConstants.read(uint2(base + 1u, line));
          emission = u_materialConstants.read(uint2(base + 2u, line)).rgb;
          mat = float4(c1.r, c1.g, c0.a, c1.b);
          albedo = c0.rgb;
        }

        if (var.vcolor.w > 0.5) albedo *= var.vcolor.rgb;
        if (mat.a > 0.01 || mat.b >= 0.98) discard_fragment();

        uint2 px = uint2(gl_FragCoord.xy);
        if (u_normal_texture.read(px).a >= 0.5 && var.posEye.z < u_position_texture.read(px).z - 1e-4 * abs(var.posEye.z)) discard_fragment();
        \#(layer == .behind ? Self.behindTest : "")

        float3x3 invView = float3x3(
          float3(u_view[0][0], u_view[1][0], u_view[2][0]),
          float3(u_view[0][1], u_view[1][1], u_view[2][1]),
          float3(u_view[0][2], u_view[1][2], u_view[2][2])
        );

        float3 Ne = normalize(var.normalEye);
        float3 Ve = towardEye(var.posEye, u_proj);
        bool back = dot(Ne, Ve) < 0.0;
        if (back) Ne = -Ne;
        float3x3 toEye = transpose(invView);
        float3 N = invView * Ne;
        float3 V = invView * Ve;

        float3 L = normalize(u_sunDirection.xyz);
        float NoV = saturate(dot(N, V));
        float alpha = saturate(mat.b);
        float roughness = max(mat.r * mat.r, 0.002);
        float4 glass = glassBend(var.uv, u_transparency.y, u_materialConstants);
        float f0 = pow((glass.x - 1.0) / (glass.x + 1.0), 2.0) * glass.z;
        float F = f0 + (glass.z - f0) * pow(1.0 - NoV, 5.0);

        // This is the same sun that the lighting pass shades with.
        float3 sun = u_sunIrradiance.rgb;

        float3 R = reflect(-V, N);
        float3 sky = mix(R, float3(R.x, R.z, -R.y), u_zUp);
        float3 reflection = u_prefiltered_texture.sample(u_prefiltered_texture_smp, sky, level(mat.r * 5.0)).rgb * u_iblTint.rgb * u_iblEnabled * F;

        float3 H = normalize(V + L);
        float NoH = saturate(dot(N, H));
        float a2 = roughness * roughness;
        float d = NoH * NoH * (a2 - 1.0) + 1.0;
        float NoL = dot(N, L);
        reflection += sun * saturate(NoL) * F * a2 / (3.14159265 * d * d) * 0.25 / max(NoV * saturate(NoL), 0.05);

        // Heitz's linearly transformed cosine turns the glass's GGX lobe into a clamped cosine, for area light
        // highlights.
        float2 ltcUv = float2(sqrt(roughness), sqrt(1.0 - NoV)) * (63.0 / 64.0) + 0.5 / 64.0;
        float4 ltcM = u_ltcMatrix.sample(u_ltcMatrix_smp, ltcUv);
        float2 ltcA = u_ltcAmplitude.sample(u_ltcAmplitude_smp, ltcUv).xy;
        float3 T1 = V - N * dot(V, N);
        T1 = dot(T1, T1) > 1e-10 ? normalize(T1) : normalize(cross(N, abs(N.z) < 0.9 ? float3(0.0, 0.0, 1.0) : float3(1.0, 0.0, 0.0)));
        float3x3 ltcInverse = float3x3(float3(ltcM.x, 0.0, ltcM.y), float3(0.0, 1.0, 0.0), float3(ltcM.z, 0.0, ltcM.w))
                            * transpose(float3x3(T1, cross(N, T1), N));
        float ltcGain = f0 * (ltcA.x - ltcA.y) + ltcA.y * glass.z;

        float noise = fract(52.9829189 * fract(dot(gl_FragCoord.xy + 5.588238 * float(frameIndex % 64), float2(0.06711056, 0.00583715))));

        // Each light's highlight off the outside of the glass, aimed at the nearest point on the light and widened by
        // its size.
        int lights = back ? 0 : int(min(u_pointLightCount, 256.0));
        for (int i = 0; i < lights; ++i) {
          float4 posIntensity = u_pointLightData.read(uint2(0, i));
          float4 colorRadius = u_pointLightData.read(uint2(1, i));
          float specular = u_pointLightData.read(uint2(2, i)).y;
          float4 tube = u_pointLightData.read(uint2(3, i));
          float3 toLight = posIntensity.xyz - var.posWorld;
          float distSq = max(dot(toLight, toLight), colorRadius.w * colorRadius.w);
          float reach = colorRadius.w * colorRadius.w * posIntensity.w * max(colorRadius.x, max(colorRadius.y, colorRadius.z)) * 1000.0;
          if (distSq > reach || specular <= 0.0) continue;

          float window = 1.0 - (distSq / reach) * (distSq / reach);
          float radius = colorRadius.w;
          float lineEnergy = 0.0;

          if (tube.w > 0.0) {
            float3 full = 2.0 * tube.xyz;
            float rd = dot(R, full);
            float t = saturate((dot(R, toLight - tube.xyz) * rd - dot(toLight - tube.xyz, full)) / max(dot(full, full) - rd * rd, 1e-6));
            toLight = toLight - tube.xyz + full * t;
            distSq = max(dot(toLight, toLight), tube.w * tube.w);
            radius = tube.w;
            lineEnergy = 2.0 * length(full) / (3.14159265 * tube.w);
          } else if (tube.w < 0.0) {
            float3 hx = tube.xyz, hy = u_pointLightData.read(uint2(4, i)).xyz;
            float4 shape = u_pointLightData.read(uint2(5, i));

            // A double sided glowing mesh highlights from its back as it does from its front.
            if (dot(cross(hx, hy), toLight) <= 0.0) {
              if (shape.z < 0.5) continue;
              hx = -hx;
            }

            // The exact GGX integral over the polygon gives the sharp mirror image of the light.
            float specularSum = 0.0;
            float3 specularFirst = float3(0.0), specularLast = float3(0.0);
            bool specularStarted = false;
            if (tube.w < -1.5) {
              int points = int(shape.y);
              for (int k = 0; k < points; ++k) {
                float3 a = u_pointLightData.read(uint2(6 + k, i)).xyz - var.posWorld;
                float3 b = u_pointLightData.read(uint2(6 + (k + 1) % points, i)).xyz - var.posWorld;
                polygonStep(ltcInverse * a, ltcInverse * b, specularFirst, specularLast, specularStarted, specularSum);
              }
            } else {
              float3 corners[4] = { toLight - hx - hy, toLight + hx - hy, toLight + hx + hy, toLight - hx + hy };
              for (int k = 0; k < 4; ++k) {
                polygonStep(ltcInverse * corners[k], ltcInverse * corners[(k + 1) & 3], specularFirst, specularLast,
                            specularStarted, specularSum);
              }
            }
            if (specularStarted) specularSum += lambertArc(specularLast, specularFirst);

            float mirrored = ltcGain * (0.5 * abs(specularSum) / 3.14159265);
            if (mirrored <= 1e-5) continue;

            // The share of the lamp that the highlight gathers from, which is all of it once the glass is rough.
            float gathered = saturate(2.0 * roughness * length(toLight) / max(max(length(hx), length(hy)), 1e-6));

            // The spot on the light that the glass mirrors, or the nearest to it.
            float3 nL = normalize(cross(hx, hy));
            float rn = dot(nL, R);
            float3 hit = rn > 1e-4 ? R * (dot(nL, toLight) / rn) - toLight : R - nL * rn;
            toLight += hx * clamp(dot(hit, hx) / max(dot(hx, hx), 1e-12), -1.0, 1.0)
                     + hy * clamp(dot(hit, hy) / max(dot(hy, hy), 1e-12), -1.0, 1.0);
            reflection += colorRadius.rgb * lightShaping(u_pointLightData, i, normalize(var.posWorld - posIntensity.xyz))
                        * posIntensity.w * specular * window * window * mirrored
                        * lightReaches(var.posEye, var.posEye + toEye * toLight, toEye * hx * gathered, toEye * hy * gathered, noise, px,
                                       u_proj, u_position_texture, u_normal_texture);
            continue;
          }

          float sinSigmaSqr = min(radius * radius / distSq, 0.9999);
          float3 centerToRay = dot(toLight, R) * R - toLight;
          float3 Ls = normalize(toLight + centerToRay * saturate(radius / max(length(centerToRay), 1e-6)));
          float NoLs = dot(N, Ls);
          if (NoLs <= 0.0) continue;

          float3 Hs = normalize(V + Ls);
          float NoHs = saturate(dot(N, Hs));
          float widened = saturate(roughness + radius / (2.0 * sqrt(distSq)));
          float normalization = (roughness / widened) * (roughness / widened);
          float along = widened / (widened + length(tube.w > 0.0 ? tube.xyz : float3(0.0)) / sqrt(distSq));
          normalization *= 1.0 + lineEnergy * along * along;
          // The lobe keeps the surface roughness, and the light's size only changes the normalization.
          float dw = NoHs * NoHs * (a2 - 1.0) + 1.0;
          float D = a2 / (3.14159265 * dw * dw) * normalization;

          float3 lit = colorRadius.rgb * lightShaping(u_pointLightData, i, normalize(var.posWorld - posIntensity.xyz))
                     * posIntensity.w * specular * window * window
                     * F * D * 0.25 / max(NoV * NoLs, 0.05) * 3.14159265 * sinSigmaSqr * NoLs;
          if (all(lit <= 1e-5)) continue;

          float3 sideX = normalize(cross(Ls, abs(Ls.z) < 0.9 ? float3(0.0, 0.0, 1.0) : float3(1.0, 0.0, 0.0))) * radius;
          reflection += lit * lightReaches(var.posEye, var.posEye + toEye * (Ls * sqrt(distSq)), toEye * sideX, toEye * cross(Ls, sideX),
                                           noise, px, u_proj, u_position_texture, u_normal_texture);
        }

        float3 Ns = mix(N, float3(N.x, N.z, -N.y), u_zUp);
        float3 irradiance = u_irradiance_texture.sample(u_irradiance_texture_smp, Ns, level(0.0)).rgb * u_iblTint.rgb * u_iblEnabled;
        float3 diffuse = albedo * (irradiance + sun / 3.14159265 * (saturate(NoL) + u_transparency.z * saturate(-NoL))) + emission;

        float depth = max(-var.posEye.z * u_transparency.x, 1e-3);
        float w = alpha * clamp(0.03 / (1e-5 + pow(depth / 200.0, 4.0)), 1e-2, 3e3);

        // The far side is only seen bent through the near side, so it adds just the light it absorbs and no surface of
        // its own.
        float3 transmit = (1.0 - alpha) * (back ? 1.0 : 1.0 - F) * mix(float3(1.0), albedo, saturate(1.0 - alpha));
        float3 refracted = refract(-Ve, Ne, 1.0 / u_transparency.y);
        float2 offset = (refracted.xy + Ve.xy) * (1.0 - alpha) * 2.0 * u_transparency.w / depthDivide(-var.posEye.z, u_proj, 1e-4);
        float wo = (1.0 - alpha) * w + 1e-3;

        \#(layer == .all ? Self.allOutputs : Self.behindOutputs)
      }
      """#
    }

    /// Only what lies behind the nearest glass and is not that glass itself.
    private static let behindTest = "float4 nearestGlass = u_glassFront_texture.read(px); if (nearestGlass.w < 0.5 || abs(nearestGlass.w - (var.primId + 1.0)) < 0.5 || var.posEye.z > nearestGlass.z - 1e-4 * abs(var.posEye.z)) discard_fragment();"

    private static let allOutputs = #"""
      o_tColor_texture = back ? float4(0.0) : float4(diffuse * alpha * w, alpha * w);
      o_tReflect_texture = back ? float4(0.0) : float4(reflection * (1.0 - alpha * 0.5), 0.0);
      o_tTransmit_texture = float4(-log(max(transmit, float3(1e-4))), -log(max(1.0 - alpha, 1e-4)));
      o_tOffset_texture = float4(offset * wo, back ? -var.posEye.z : var.posEye.z, wo);
      o_tDepth_texture = float4(1.0 / max(-var.posEye.z, 1e-2), 1.0, 0.0, 0.0);

      float2 tMotion = (var.prevClip.xy / var.prevClip.w - var.currClip.xy / var.currClip.w) * 0.5;
      bool tUsable = var.prevClip.w > 1e-6 && all(isfinite(tMotion));
      float tCover = saturate(alpha + dot(emission, float3(0.1)));
      o_tVelocity_texture = float4((tUsable ? clamp(tMotion, float2(-1.0), float2(1.0)) : float2(0.0)) * tCover, 0.0, tCover);
      """#

    private static let behindOutputs = #"""
      o_bColor_texture = back ? float4(0.0) : float4(diffuse * alpha * w, alpha * w);
      o_bReflect_texture = back ? float4(0.0) : float4(reflection * (1.0 - alpha * 0.5), 0.0);
      o_bTransmit_texture = float4(-log(max(transmit, float3(1e-4))), -log(max(1.0 - alpha, 1e-4)));
      """#
  }
}
