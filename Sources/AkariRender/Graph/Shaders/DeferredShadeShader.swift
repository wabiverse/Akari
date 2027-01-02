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
  /// The shader drawn by the `resolve` pass.
  struct DeferredShadeShader: FullscreenShader
  {
    /// The variant that the resolve pass swaps to while the scene has no water and no planet, with their code compiled
    /// out.
    static let leanName = "deferred-shade-lean"

    /// The variant that the resolve pass swaps to while the scene has a planet but no water, with only the water code
    /// compiled out.
    static let dryName = "deferred-shade-dry"

    /// Which code the resolve compiles in. Otherwise the water and atmosphere code hold registers that the rest of the
    /// shader needs.
    enum Variant
    {
      case full
      case dry
      case lean
    }

    var variant = Variant.full

    var name: String
    {
      switch variant
      {
        case .full: "deferred-shade"
        case .dry: Self.dryName
        case .lean: Self.leanName
      }
    }

    var uniforms: [Declaration]
    {
      Uniforms.iblTint
      Sampler(PlanetCloudMapBuffer.planetCloudMap)
      Sampler(GBuffer.normal)
      Sampler(GBuffer.position)
      Sampler(GBuffer.diffuse)
      Sampler(GBuffer.material)
      Sampler(GBuffer.specular)
      Sampler(EnvCubeBuffer.envCube, .samplerCube)
      Sampler(SkyClearBuffer.skyClear, .samplerCube)
      Uniforms.skyClouds
      Uniforms.skyCloudLook
      Uniforms.skyCloudScale
      Uniforms.skyCloudGlow
      Uniforms.skyCloudDetail
      Sampler(PrefilteredBuffer.prefiltered, .samplerCube)
      Sampler(IrradianceBuffer.irradiance, .samplerCube)
      Sampler(DfgBuffer.dfg)
      Samplers.domeMap
      Samplers.shadowAtlas
      Samplers.shadowData
      Samplers.shadowPagetable
      Uniforms.view
      Uniforms.iblEnabled
      Uniforms.domeEnabled
      Uniforms.domeBackground
      Uniforms.domeFromWorld
      Uniforms.domeColor
      Uniforms.sunIrradiance
      Uniforms.lightning
      Uniforms.lightningDirection
      Uniforms.lightningSky
      Uniforms.skyDisk
      Uniforms.skySunDirection
      Uniforms.skySunIrradiance
      Uniforms.viewShading
      Uniforms.viewGrid
      Uniforms.proj
      Uniforms.invProj
      Uniforms.zUp
      Uniforms.sunDirection
      Uniforms.shadowEnabled
      Uniforms.shadowLevelCount
      Uniforms.shadowBias
      Uniforms.eyeToLightRotation
      Uniforms.directionalRefOffset
      Uniforms.shadowLodRange
      Uniforms.punctualShadowEnabled
      Uniforms.pointLightCount
      Uniforms.glassOccluderCount
      Uniforms.shadowedPointLightCount
      Samplers.pointLightData
      Uniforms.lightTileInfo
      Samplers.lightTiles
      Samplers.glassOccluders
      Samplers.ltcMatrix
      Samplers.ltcAmplitude
      Uniforms.pointLightPosIntensity0
      Uniforms.pointLightPosIntensity1
      Uniforms.pointLightPosIntensity2
      Uniforms.pointLightPosIntensity3
      Uniforms.pointLightColorRadius0
      Uniforms.pointLightColorRadius1
      Uniforms.pointLightColorRadius2
      Uniforms.pointLightColorRadius3
      Sampler(SsgiAccumBuffer.ssgiAccum)
      Sampler(SsgiAccumBuffer.ssgiSpecAccum)
      Sampler(SsgiAccumBuffer.ssgiBentAccum)
      Sampler(SsgiPrepBuffer.ssgiDepth)
      Sampler(SsgiPrepBuffer.ssgiNormal)
      Uniforms.ssgi
      Sampler(PointShadowBuffer.pointShadow0)
      Sampler(PointShadowBuffer.pointShadow1)
      Sampler(PointShadowBuffer.pointShadow2)
      Sampler(PointShadowBuffer.pointShadow3)
      Sampler(PointShadowRawBuffer.pointShadowGuide)
      Sampler(VolumeIntegratedBuffer.volumeIntegrated)
      Uniforms.volume
      Uniforms.volumeRange
      Sampler(SsrAccumBuffer.ssrAccum)
      Sampler(SsrBuffer.ssrGuide)
      Sampler(SunShadowSoftBuffer.sunShadowSoft)
      Sampler(GlassCausticBuffer.glassCaustic)
      Sampler(GlassCausticBuffer.glassCausticDepth)
      Samplers.glassLights
      Sampler(WaterCausticBuffer.waterCaustic)
      Sampler(GlassFrontBuffer.glassFront)
      Uniforms.glass
      Uniforms.throughGlass
      Uniforms.water
      Uniforms.waterBounds
      Uniforms.waterTurn
      Uniforms.waterColor
      Uniforms.waterWaves
      Uniforms.waterOcean
      Samplers.ocean0
      Samplers.ocean1
      Samplers.ocean2
      Uniforms.ssr
      Uniforms.halfScale
      Uniforms.renderScale
      Uniforms.horizonScan
      Samplers.probeVolume
      Samplers.probeSphere
      Samplers.probeInfo
      Samplers.filmTable
      Uniforms.probeGridMin
      Uniforms.probeGridMax
      Uniforms.probeGridSize
      Sampler(SkyOpenBuffer.skyOpen)
      Uniforms.probeStandIn
      Uniforms.probeSpheresShaded
      Sampler(AtmosTransmittanceBuffer.atmosTransmittance)
      Sampler(AtmosAerialBuffer.atmosAerial)
      Samplers.primStyle
      Uniforms.atmosphere
      Uniforms.atmosRayleigh
      Uniforms.atmosMie
      Uniforms.atmosMieExtra
      Uniforms.atmosOzone
      Uniforms.atmosGround
      Uniforms.atmosCamera
      Uniforms.atmosSun
      Uniforms.atmosFrame
      Uniforms.atmosPlanetFromWorld
      Uniforms.planet
      Uniforms.planetTerrain
      Uniforms.planetOcean
      Uniforms.planetClouds
      Uniforms.planetCity
      Uniforms.planetCloudShape
      Uniforms.planetPaletteA
      Uniforms.planetPaletteB
      Uniforms.planetLook
      Uniforms.planetStyle
      Uniforms.frameIndex
    }

    let fragmentGLSL = #"""
      \#(ShaderLibrary.cameraGLSL)
      \#(ShaderLibrary.skyDiskGLSL)
      \#(ShaderLibrary.skyCloudsGLSL)
      \#(ShaderLibrary.skyLightningGLSL)
      \#(ShaderLibrary.lightShapingGLSL)
      const float PI = 3.14159265358979;

      // A surface that reflects nothing head on reflects nothing at a glance either.
      float grazing(vec3 f0)
      {
        return max(f0.r, max(f0.g, f0.b)) > 0.0 ? 1.0 : 0.0;
      }

      vec3 F_Schlick(vec3 f0, float VoH)
      {
        float f = pow(1.0 - VoH, 5.0) * grazing(f0);
        return f + f0 * (1.0 - f);
      }

      float D_GGX(float roughness, float NoH)
      {
        float a = NoH * roughness;
        float k = min(roughness / (1.0 - NoH * NoH + a * a), 453.5);
        return k * k * (1.0 / PI);
      }

      float V_SmithGGXCorrelatedFast(float roughness, float NoV, float NoL)
      {
        return 0.5 / mix(2.0 * NoL * NoV, NoL + NoV, roughness);
      }

      vec3 toSkySpace(vec3 v)
      {
        return mix(v, vec3(v.x, v.z, -v.y), u_zUp);
      }

      vec4 pointLightPosIntensity(int i)
      {
        vec4 v = u_pointLightPosIntensity0;
        if (i == 1)      v = u_pointLightPosIntensity1;
        else if (i == 2) v = u_pointLightPosIntensity2;
        else if (i == 3) v = u_pointLightPosIntensity3;
        return v;
      }

      vec4 pointLightColorRadius(int i)
      {
        vec4 v = u_pointLightColorRadius0;
        if (i == 1)      v = u_pointLightColorRadius1;
        else if (i == 2) v = u_pointLightColorRadius2;
        else if (i == 3) v = u_pointLightColorRadius3;
        return v;
      }

      float sphereIrradiance(float cosTheta, float sinSigmaSqr)
      {
        if (cosTheta * cosTheta > sinSigmaSqr) return PI * sinSigmaSqr * max(cosTheta, 0.0);
        float sinTheta = sqrt(max(1.0 - cosTheta * cosTheta, 1e-6));
        float x = sqrt(1.0 / sinSigmaSqr - 1.0);
        float y = clamp(-x * (cosTheta / sinTheta), -1.0, 1.0);
        float sinThetaSqrtY = sinTheta * sqrt(1.0 - y * y);
        return max((cosTheta * acos(y) - x * sinThetaSqrtY) * sinSigmaSqr + atan(sinThetaSqrtY / x), 0.0);
      }

      // Interreflection returns some of the light that occlusion removed, more so on bright surfaces.
      vec3 multiBounce(float visibility, vec3 albedo)
      {
        vec3 a = 2.0404 * albedo - 0.3324;
        vec3 b = -4.7951 * albedo + 0.6417;
        vec3 c = 2.7552 * albedo + 0.6903;
        return max(vec3(visibility), ((visibility * a + b) * visibility + c) * visibility);
      }

      // A partly present surface covers every other pixel or so, and the ones between its own are not cracks in it.
      bool partlyPresent(ivec2 pixel)
      {
        return abs(fract(texelFetch(u_normal_texture, pixel, 0).a) - 0.625) < 0.06;
      }

      // Returns how much light gets into a gap between panels that is a few pixels wide, which is narrower than the
      // half resolution scan can see.
      float creaseVisibility(ivec2 pixel, vec3 posEye, vec3 normalEye, float noise)
      {
        if (u_ssgi.z < 0.5) return 1.0;
        ivec2 size = textureSize(u_position_texture, 0);
        float footprint = pixelSizeAt(-posEye.z, u_proj, float(size.y));

        // Gaps are looked for as far across as a picture at full size would, or a small one would take the open space
        // between two legs for a crack.
        float share = min(u_renderScale.y, 1.0);
        float reach = 32.0 * footprint * share;
        float open = 1.0;
        float occluded = 0.0;
        for (int i = 0; i < 4; ++i) {
          float angle = (float(i) + noise) * (PI / 4.0);
          vec2 direction = vec2(cos(angle), sin(angle));
          for (int k = 0; k < 2; ++k) {
            float radius = (1.5 + 2.5 * float(k) + 2.0 * noise) * share;
            ivec2 offset = ivec2(round(direction * max(radius, 1.0)));
            ivec2 atA = clamp(pixel + offset, ivec2(0), size - 1);
            ivec2 atB = clamp(pixel - offset, ivec2(0), size - 1);
            if (partlyPresent(atA) || partlyPresent(atB)) continue;

            vec3 a = texelFetch(u_position_texture, atA, 0).xyz;
            vec3 b = texelFetch(u_position_texture, atB, 0).xyz;

            // The background holds no position and reads as the eye itself, so it counts as infinitely far away.
            bool skyA = a.z >= 0.0;
            bool skyB = b.z >= 0.0;

            // Treat a slit that is far taller than it is wide as a separate object in front, so it does not get
            // outlined.
            float width = 2.0 * length(vec2(offset)) * footprint;

            // Measure heights above the surface's own plane, so a floor sloping toward the eye beside an object is
            // never a gap.
            float heightA = dot(a - posEye, normalEye);
            float heightB = dot(b - posEye, normalEye);
            float depth = min(skyA ? -1e30 : heightA, skyB ? -1e30 : heightB);
            float far = max(skyA ? 1e30 : heightA, skyB ? 1e30 : heightB);
            float deep = max(depth, 0.0) * clamp(2.0 - far / (8.0 * width), 0.0, 1.0);

            // A pixel can be wider than the gap it shows, which would make the gap look too open.
            float halfWidth = min(0.5 * width, radius * footprint);
            open = min(open, halfWidth / sqrt(halfWidth * halfWidth + deep * deep));

            // A panel edge rolling into the gap faces the panel across it, close by.
            vec3 toA = a - posEye, toB = b - posEye;
            float la = length(toA), lb = length(toB);
            occluded += skyA ? 0.0 : clamp(dot(toA, normalEye) / max(la, 1e-6) - 0.15, 0.0, 1.0) * clamp(1.0 - la / reach, 0.0, 1.0);
            occluded += skyB ? 0.0 : clamp(dot(toB, normalEye) / max(lb, 1e-6) - 0.15, 0.0, 1.0) * clamp(1.0 - lb / reach, 0.0, 1.0);
          }
        }

        // Half the samples land on the surface's own side, so a facing panel filling the rest shuts the gap.
        return min(open, clamp(1.0 - occluded / 8.0, 0.0, 1.0));
      }

      vec3 finiteColor(vec3 c)
      {
        bvec3 bad = equal(floatBitsToUint(c) & 0x7F800000u, uvec3(0x7F800000u));
        return mix(clamp(c, 0.0, 65000.0), vec3(0.0), bad);
      }

      \#(ShaderLibrary.volumeFogGLSL)

      vec4 ssgiUpsample(sampler2D accum, ivec2 pixel, vec3 posEye, vec3 normalEye)
      {
        if (u_ssgi.z < 0.5) return vec4(0.0, 0.0, 0.0, 1.0);
        ivec2 halfSize = textureSize(accum, 0);
        vec2 hc = (vec2(pixel) + 0.5) / u_halfScale.xy - 0.5;
        ivec2 base = ivec2(floor(hc));
        vec2 f = hc - vec2(base);
        vec4 sum = vec4(0.0);
        float weight = 0.0;
        for (int i = 0; i < 4; ++i) {
          ivec2 o = ivec2(i & 1, i >> 1);
          ivec2 h = clamp(base + o, ivec2(0), halfSize - 1);
          float bilinear = (o.x == 1 ? f.x : 1.0 - f.x) * (o.y == 1 ? f.y : 1.0 - f.y);
          float dz = abs(texelFetch(u_ssgiDepth_texture, h, 0).x - posEye.z);
          float w = bilinear * exp(-dz / max(0.02 * abs(posEye.z), 1e-3))
                  * pow(max(dot(texelFetch(u_ssgiNormal_texture, h, 0).xyz, normalEye), 0.0), 8.0) + 1e-4 * bilinear;
          sum += texelFetch(accum, h, 0) * w;
          weight += w;
        }
        return sum / weight;
      }

      mat4 pointShadowUpsample(ivec2 pixel, vec3 posEye, vec3 normalEye)
      {
        if (u_punctualShadowEnabled < 0.5 || u_shadowedPointLightCount < 0.5) return mat4(vec4(1.0), vec4(1.0), vec4(1.0), vec4(1.0));
        ivec2 halfSize = textureSize(u_pointShadow0_texture, 0);
        vec2 hc = (vec2(pixel) + 0.5) / u_halfScale.xy - 0.5;
        ivec2 base = ivec2(floor(hc));
        vec2 f = hc - vec2(base);
        mat4 sum = mat4(0.0);
        float weight = 0.0;
        for (int i = 0; i < 4; ++i) {
          ivec2 o = ivec2(i & 1, i >> 1);
          ivec2 h = clamp(base + o, ivec2(0), halfSize - 1);
          vec4 guide = texelFetch(u_pointShadowGuide_texture, h, 0);
          float bilinear = (o.x == 1 ? f.x : 1.0 - f.x) * (o.y == 1 ? f.y : 1.0 - f.y);
          float w = bilinear * exp(-abs(guide.w - posEye.z) / max(0.02 * abs(posEye.z), 1e-3))
                  * pow(max(dot(guide.xyz, normalEye), 0.0), 8.0) + 1e-4 * bilinear;
          sum += mat4(texelFetch(u_pointShadow0_texture, h, 0), texelFetch(u_pointShadow1_texture, h, 0),
                      texelFetch(u_pointShadow2_texture, h, 0), texelFetch(u_pointShadow3_texture, h, 0)) * w;
          weight += w;
        }

        // An edge thinner than the half size pixels can miss all four, so look further along the same surface.
        if (weight < 0.01) {
          for (int i = 0; i < 49; ++i) {
            ivec2 h = clamp(base + ivec2(i % 7, i / 7) - 3, ivec2(0), halfSize - 1);
            vec4 guide = texelFetch(u_pointShadowGuide_texture, h, 0);
            vec2 away = vec2(h) - hc;
            float w = exp(-dot(away, away) / 4.0 - abs(guide.w - posEye.z) / max(0.02 * abs(posEye.z), 1e-3))
                    * pow(max(dot(guide.xyz, normalEye), 0.0), 8.0);
            sum += mat4(texelFetch(u_pointShadow0_texture, h, 0), texelFetch(u_pointShadow1_texture, h, 0),
                        texelFetch(u_pointShadow2_texture, h, 0), texelFetch(u_pointShadow3_texture, h, 0)) * w;
            weight += w;
          }
        }
        return sum * (1.0 / weight);
      }

      vec4 ssrUpsample(ivec2 pixel, vec3 posEye, vec3 normalEye, float roughness)
      {
        if (u_ssr.z < 0.5) return vec4(0.0);
        ivec2 halfSize = textureSize(u_ssrAccum_texture, 0);
        vec2 hc = (vec2(pixel) + 0.5) / u_halfScale.zw - 0.5;
        ivec2 base = ivec2(floor(hc));

        // A mirror keeps the plain bilinear footprint, while a glossy lobe widens it so the leftover grain melts into
        // the blur it already has.
        float radius = mix(1.0, 2.0, clamp(roughness * 5.0, 0.0, 1.0));
        vec4 sum = vec4(0.0);
        float weight = 0.0;
        for (int i = 0; i < 16; ++i) {
          ivec2 o = ivec2(i & 3, i >> 2) - 1;
          ivec2 h = clamp(base + o, ivec2(0), halfSize - 1);
          vec4 guide = texelFetch(u_ssrGuide_texture, h, 0);
          vec2 d = abs(vec2(base + o) - hc) / radius;
          float tent = max(1.0 - d.x, 0.0) * max(1.0 - d.y, 0.0);

          // This is looser than an exact match, so a pixel blends its texels rather than snapping to one in blocks.
          float w = tent * exp(-abs(guide.w - posEye.z) / max(0.04 * abs(posEye.z), 1e-3))
                  * pow(max(dot(guide.xyz, normalEye), 0.0), 4.0);
          sum += texelFetch(u_ssrAccum_texture, h, 0) * w;
          weight += w;
        }
        if (weight < 1e-4 || sum.a < 1e-4) return vec4(0.0);
        return vec4(sum.rgb / sum.a, sum.a / weight * clamp(weight * 10.0, 0.0, 1.0));
      }

      // Returns where this pixel's tile keeps its list of lights, or minus one while the tile lists aren't ready.
      ivec2 tileLights(ivec2 pixel)
      {
        if (u_lightTileInfo.x < 0.5) return ivec2(-1);
        ivec2 tile = pixel / int(u_lightTileInfo.y);
        return ivec2(tile.x * 4, tile.y);
      }

      // Returns the sixty four lights from light i on in a tile's list, sixteen to a channel, or all of them while the
      // lists aren't ready.
      vec4 tileChunk(ivec2 tile, int i)
      {
        if (tile.x < 0) return vec4(65535.0);
        return texelFetch(u_lightTiles, tile + ivec2(i >> 6, 0), 0);
      }

      // Returns whether light i is in a tile's list.
      bool lightInTile(vec4 chunk, int i)
      {
        return (uint(chunk[(i >> 4) & 3]) & (1u << uint(i & 15))) != 0u;
      }

      vec3 pointLightRadiance(vec3 worldPos, vec3 N, vec3 V, float NoV,
                              float roughness, vec3 f0, vec3 diffuseColor, mat4 shadows, ivec2 tile)
      {
        vec3 color = vec3(0.0);
        int count = int(min(u_pointLightCount, 256.0));
        vec4 chunk = vec4(0.0);
        for (int i = 0; i < count; ++i) {
          // A light that can't reach any pixel of this tile can't reach this one, so it is skipped before its texels
          // are read.
          if ((i & 63) == 0) chunk = tileChunk(tile, i);
          if (!lightInTile(chunk, i)) continue;

          vec4 posIntensity = texelFetch(u_pointLightData, ivec2(0, i), 0);
          vec4 colorRadius = texelFetch(u_pointLightData, ivec2(1, i), 0);
          vec2 lobes = texelFetch(u_pointLightData, ivec2(2, i), 0).xy;

          vec3 toLight = posIntensity.xyz - worldPos;
          float distSq = max(dot(toLight, toLight), colorRadius.w * colorRadius.w);
          if (distSq > colorRadius.w * colorRadius.w * posIntensity.w
                        * max(colorRadius.x, max(colorRadius.y, colorRadius.z)) * 1000.0) continue;
          vec3 L = normalize(toLight);
          float cosTheta = dot(N, L);
          float sinSigmaSqr = min(colorRadius.w * colorRadius.w / distSq, 0.9999);
          float irradiance = sphereIrradiance(cosTheta, sinSigmaSqr);
          if (irradiance <= 0.0) continue;

          float NoL = max(cosTheta, 0.0);
          vec3 R = reflect(-V, N);
          vec3 centerToRay = dot(toLight, R) * R - toLight;
          vec3 Ls = normalize(toLight + centerToRay
                              * clamp(colorRadius.w / max(length(centerToRay), 1e-6), 0.0, 1.0));
          float NoLs = max(dot(N, Ls), 0.0);
          float widened = clamp(roughness + colorRadius.w / (2.0 * sqrt(distSq)), 0.0, 1.0);
          float normalization = (roughness / widened) * (roughness / widened);

          vec3 H = normalize(V + Ls);
          float NoH = max(dot(N, H), 0.0);
          float LoH = max(dot(Ls, H), 0.0);
          float D = D_GGX(roughness, NoH);
          float Vis = V_SmithGGXCorrelatedFast(roughness, NoV, max(NoLs, 1e-4));
          vec3 F = F_Schlick(f0, LoH);

          vec3 kD = vec3(1.0) - F;
          vec3 Fr = D * Vis * F * (PI * sinSigmaSqr * NoLs * normalization);
          vec3 Fd = (kD * diffuseColor / PI) * irradiance;

          vec3 shaping = lightShaping(u_pointLightData, i, normalize(worldPos - posIntensity.xyz));
          color += (Fd * lobes.x + Fr * lobes.y) * colorRadius.xyz * shaping * posIntensity.w
                 * lightShadowed(u_pointLightData, i, i < int(u_shadowedPointLightCount) ? shadows[i >> 2][i & 3] : 1.0);
        }
        return color;
      }

      void main()
      {
        ivec2 gbufferPixel = ivec2(gl_FragCoord.xy);
        vec4 normalSample = texelFetch(u_normal_texture, gbufferPixel, 0);
        vec3 normalEye = normalSample.xyz;
        vec3 posEye = texelFetch(u_position_texture, gbufferPixel, 0).xyz;
        vec3 diffuse = texelFetch(u_diffuse_texture, gbufferPixel, 0).xyz;
        vec2 materialSample = texelFetch(u_material_texture, gbufferPixel, 0).rg;

        mat4 invViewFull = inverse(u_view);
        mat3 invView = mat3(invViewFull);
        vec3 worldPos = (invViewFull * vec4(posEye, 1.0)).xyz;

        if (u_viewShading.x > 1.5) {
          vec3 n = normalize(normalEye);
          float studio = 0.25 + 0.6 * clamp(dot(n, normalize(vec3(-0.35, 0.55, 0.75))), 0.0, 1.0)
                       + 0.25 * clamp(dot(n, normalize(vec3(0.6, -0.15, 0.5))), 0.0, 1.0);
          vec3 shade = u_viewShading.x > 2.5 ? vec3(u_viewShading.z) : vec3(0.8 * studio);
          o_final_texture = vec4(normalSample.a < 0.5 ? vec3(u_viewShading.y) : shade, 1.0);
          return;
        }

        if (normalSample.a < 0.5) {
          if (u_iblEnabled > 0.0) {
            vec3 rayEye = eyeRay(var.texCoord * 2.0 - 1.0, u_invProj);
            vec3 worldDir = invView * rayEye;
            vec3 sky = texture(u_envCube_texture, toSkySpace(worldDir)).rgb * u_iblTint.rgb;
            if (u_viewShading.x > 0.5 && u_viewShading.z > 0.0) sky = textureLod(u_prefiltered_texture, toSkySpace(worldDir), u_viewShading.z).rgb * u_iblTint.rgb;
            else if (u_domeEnabled > 0.0) {
              vec3 d = normalize(mat3(u_domeFromWorld) * worldDir);
              vec2 uv = vec2((atan(d.z, d.x) + 0.5 * PI) / (2.0 * PI), acos(clamp(d.y, -1.0, 1.0)) / PI);
              sky = mix(sky, textureLod(u_domeMap, vec2(fract(uv.x), uv.y), 0.0).rgb * u_domeColor.rgb, u_domeEnabled);
            }

            // the clouds are drawn sharp over the clear sky, and the sun or moon shines through their gaps
            float through = 1.0;
            if (u_skyCloudLook.w > 0.5 && u_viewShading.x < 0.5 && u_domeEnabled <= 0.0) {
              vec3 s = normalize(toSkySpace(worldDir));
              vec3 cloudLight = u_skySunIrradiance.rgb * u_iblTint.rgb;
              vec3 clear = texture(u_skyClear_texture, s).rgb * u_iblTint.rgb;
              vec3 overhead = texture(u_skyClear_texture, normalize(vec3(0.15, 1.0, 0.1))).rgb * u_iblTint.rgb;
              clear = skyOvercast(clear, cloudLight, u_skyClouds);
              overhead = skyOvercast(overhead, cloudLight, u_skyClouds);
              float spread = pixelSizeAt(1.0, u_proj, float(textureSize(u_normal_texture, 0).y));
              vec4 clouds = skyClouds(s, toSkySpace(normalize(u_skySunDirection.xyz)), cloudLight, overhead, spread,
                                      u_skyClouds, u_skyCloudLook, u_skyCloudGlow, u_skyCloudDetail);
              sky = clear * clouds.a + clouds.rgb;
              through = clouds.a;
            }

            if (u_skyDisk.w > 0.5 && u_viewShading.x < 0.5 && !isOrthographic(u_proj)) {
              float pixel = pixelSizeAt(1.0, u_proj, float(textureSize(u_normal_texture, 0).y));
              sky += u_skyDisk.rgb * skyDisk(worldDir, normalize(u_skySunDirection.xyz), u_skySunDirection.w, pixel, toSkySpace(worldDir).y)
                   * through;
            }
            if (u_lightning.w > 0.5 && u_viewShading.x < 0.5 && !isOrthographic(u_proj)) {
              float pixel = pixelSizeAt(1.0, u_proj, float(textureSize(u_normal_texture, 0).y));
              sky += skyLightning(normalize(toSkySpace(worldDir)), toSkySpace(normalize(u_lightningDirection.xyz)),
                                  u_lightning, u_lightningDirection.w, 1.0 - through, pixel);
            }
            sky *= u_domeBackground;
            if (u_viewShading.x > 0.5) sky = mix(vec3(u_viewShading.y), sky, u_viewShading.w);
            vec4 fog = volumeFog(gl_FragCoord.xy, u_volumeRange.y);
            o_final_texture = vec4(sky * fog.a + fog.rgb, 1.0);
          } else {
            o_final_texture = vec4(diffuse, 1.0);
          }
          return;
        }

        vec3 N = normalize(invView * normalEye);
        vec3 V = invView * towardEye(posEye, u_proj);
        float NoV = max(dot(N, V), 1e-4);

        float perceptualRoughness = clamp(materialSample.r, 0.045, 1.0);
        float roughness = perceptualRoughness * perceptualRoughness;
        float metallic = clamp(materialSample.g, 0.0, 1.0);
        vec3 baseColor = diffuse;

        // What the surface reflects when facing the eye, from its index of refraction or its specular color.
        vec3 specular = texelFetch(u_specular_texture, gbufferPixel, 0).rgb;
        vec3 f0 = mix(specular, baseColor, metallic);
        vec3 diffuseColor = baseColor * (1.0 - metallic);

        vec3 L = normalize(u_sunDirection.xyz);

        vec2 noisePixel = gl_FragCoord.xy + 5.588238 * float(frameIndex % 64);
        float noise = fract(52.9829189 * fract(dot(noisePixel, vec2(0.06711056, 0.00583715))));
        float noiseB = fract(52.9829189 * fract(dot(noisePixel.yx, vec2(0.06711056, 0.00583715))));

        vec3 color = vec3(0.0);
        float cosTheta = dot(N, L);
        float sinSigma = sin(u_sunDirection.w);
        float sinSigmaSqr = max(sinSigma * sinSigma, 1e-7);
        float sunIrradiance = sphereIrradiance(cosTheta, sinSigmaSqr) / (PI * sinSigmaSqr);
        if (sunIrradiance > 0.0) {
          float NoL = max(cosTheta, 0.0);
          float tanSigma = tan(u_sunDirection.w);
          vec3 R = reflect(-V, N);
          vec3 centerToRay = dot(L, R) * R - L;
          vec3 Ls = normalize(L + centerToRay * clamp(tanSigma / max(length(centerToRay), 1e-6), 0.0, 1.0));
          float NoLs = max(dot(N, Ls), 0.0);
          float widened = clamp(roughness + 0.5 * tanSigma, 0.0, 1.0);
          float normalization = (roughness / widened) * (roughness / widened);

          vec3 H = normalize(V + Ls);
          float NoH = max(dot(N, H), 0.0);
          float LoH = max(dot(Ls, H), 0.0);
          float D = D_GGX(roughness, NoH);

          float Vis = V_SmithGGXCorrelatedFast(roughness, NoV, max(NoLs, 1e-4));
          vec3 F = F_Schlick(f0, LoH);

          vec3 kD = vec3(1.0) - F;
          vec3 Fr = D * Vis * F * NoLs * normalization;
          vec3 Fd = (kD * diffuseColor / PI) * sunIrradiance;

          float shadow = texelFetch(u_sunShadowSoft_texture, gbufferPixel, 0).r;
          shadow *= skyCloudShadow(toSkySpace(worldPos) * u_skyCloudScale, toSkySpace(L), u_skyClouds, u_skyCloudLook);

          color += (Fd + Fr) * u_sunIrradiance.rgb * shadow;
        }

        color += pointLightRadiance(worldPos, N, V, NoV, roughness, f0, diffuseColor,
                                    pointShadowUpsample(gbufferPixel, posEye, normalEye), tileLights(gbufferPixel));

        vec2 dfgTexel = 0.5 / vec2(textureSize(u_dfg_texture, 0));
        vec3 dfg = texture(u_dfg_texture, clamp(vec2(NoV, perceptualRoughness), dfgTexel, 1.0 - dfgTexel)).rgb;
        vec3 E = f0 * dfg.x + dfg.y * grazing(f0);
        vec3 energyCompensation = 1.0 + f0 * (1.0 / max(dfg.x + dfg.y, 1e-4) - 1.0);

        vec3 r = reflect(-V, N);
        r = mix(r, N, roughness * roughness);

        float lod = 5.0 * perceptualRoughness;
        lod = clamp(lod, 0.0, 5.0);

        vec3 prefilteredRadiance = textureLod(u_prefiltered_texture, toSkySpace(r), lod).rgb * u_iblTint.rgb;

        vec4 gi = ssgiUpsample(u_ssgiAccum_texture, gbufferPixel, posEye, normalEye);

        // The dome reaches under a car only past what the sky maps hold, which the half resolution scan never sees.
        float skyOpen = texelFetch(u_skyOpen_texture, gbufferPixel, 0).r;
        gi.a = min(gi.a, skyOpen);
        float specularOcclusion = clamp(pow(NoV + gi.a, exp2(-16.0 * roughness - 1.0)) - 1.0 + gi.a, 0.0, 1.0);
        vec3 irradiance = texture(u_irradiance_texture, toSkySpace(N)).rgb * u_iblTint.rgb;
        vec3 Fd = diffuseColor * irradiance * multiBounce(gi.a, diffuseColor) * (1.0 - E);

        vec4 reflection = ssrUpsample(gbufferPixel, posEye, normalEye, perceptualRoughness);
        vec3 traced = mix(prefilteredRadiance * specularOcclusion * u_iblEnabled, reflection.rgb, reflection.a);
        vec4 horizon = ssgiUpsample(u_ssgiSpecAccum_texture, gbufferPixel, posEye, normalEye);
        float horizonMix = u_horizonScan.y * clamp((perceptualRoughness - u_horizonScan.x) / 0.2, 0.0, 1.0);
        vec3 Fr = E * energyCompensation
                * mix(traced, horizon.rgb + prefilteredRadiance * horizon.a * u_iblEnabled, horizonMix);

        color += Fd * u_iblEnabled + Fr + diffuseColor * gi.rgb * (1.0 - E);

        // The clouds a strike lights up shine on whatever sees the sky, most of all from its own side.
        if (u_lightningSky.w > 0.5) {
          float facing = 0.6 + 0.4 * dot(N, normalize(u_lightningDirection.xyz));

          // The sky maps count the ground a wall or a ceiling faces as open, and none of a strike comes from there.
          float below = 0.5 - 0.5 * toSkySpace(N).y + 0.04;
          float cloudsSeen = clamp((skyOpen - below) / max(1.0 - below, 0.2), 0.0, 1.0);
          color += diffuseColor * u_lightningSky.rgb * facing * cloudsSeen * gi.a * (1.0 - E);
        }

        // A gap between panels lets in only what reaches down it, and no shadow map or half resolution scan resolves
        // it.
        color *= creaseVisibility(gbufferPixel, posEye, normalize(normalEye), noise);

        color += vec3(texelFetch(u_material_texture, gbufferPixel, 0).ba,
                      texelFetch(u_diffuse_texture, gbufferPixel, 0).w);

        vec4 fog = volumeFog(gl_FragCoord.xy, -posEye.z);
        color = color * fog.a + fog.rgb;

        o_final_texture = vec4(finiteColor(color), 1.0);
      }
      """#

    var fragmentMSL: String
    {
      """
      constexpr constant bool resolveWater = \(variant == .full);
      constexpr constant bool resolveAtmosphere = \(variant != .lean);

      """ + Self.fragmentBodyMSL
    }

    /// How much rounder a lobe with Beckmann's short tails looks to tables that hold GGX.
    private static let beckmannBlur = 0.908

    /// How many narrow lobes stand in for a drawn out one that reflects the sky.
    private static let strands = 6

    static let fragmentBodyMSL = #"""
      \#(ShaderLibrary.cameraMSL)
      \#(ShaderLibrary.grainMSL)
      \#(ShaderLibrary.hairMSL)
      \#(ShaderLibrary.lightShapingMSL)
      \#(ShaderLibrary.waterMSL)
      \#(ShaderLibrary.glassCausticMSL)
      \#(ShaderLibrary.atmosphereMSL)
      \#(ShaderLibrary.styleMSL)
      \#(ShaderLibrary.skyDiskMSL)
      \#(ShaderLibrary.skyCloudsMSL)
      \#(ShaderLibrary.skyLightningMSL)
      constexpr constant float PI = 3.14159265358979;

      // A surface that reflects nothing head on reflects nothing at a glance either.
      float grazing(float3 f0)
      {
        return max3(f0.r, f0.g, f0.b) > 0.0 ? 1.0 : 0.0;
      }

      // Schlick's curve from the color facing the eye to the one at a glance. RenderMan lets both be painted and the
      // exponent be shaped.
      float3 F_Schlick(float3 f0, float3 f90, float shape, float VoH)
      {
        return f0 + (f90 - f0) * pow(1.0 - VoH, shape);
      }

      // Splits what a lobe reflects into how much it takes of each of its two colors, from the split the tables hold for
      // an exponent of five.
      float2 fresnelSplit(float whole, float glancing, float shape)
      {
        float turned = pow(saturate(glancing / max(whole, 1e-5)), shape / 5.0) * whole;
        return float2(whole - turned, turned);
      }

      float D_GGX(float roughness, float NoH)
      {
        float a = NoH * roughness;
        float k = min(roughness / (1.0 - NoH * NoH + a * a), 453.5);
        return k * k * (1.0 / PI);
      }

      float V_SmithGGXCorrelatedFast(float roughness, float NoV, float NoL)
      {
        return 0.5 / mix(2.0 * NoL * NoV, NoL + NoV, roughness);
      }

      float3 toSkySpace(float3 v, float zUp)
      {
        return mix(v, float3(v.x, v.z, -v.y), zUp);
      }

      float4 pointLightPosIntensity(int i, constant Uniforms& u)
      {
        float4 v = u.u_pointLightPosIntensity0;
        if (i == 1)      v = u.u_pointLightPosIntensity1;
        else if (i == 2) v = u.u_pointLightPosIntensity2;
        else if (i == 3) v = u.u_pointLightPosIntensity3;
        return v;
      }

      float4 pointLightColorRadius(int i, constant Uniforms& u)
      {
        float4 v = u.u_pointLightColorRadius0;
        if (i == 1)      v = u.u_pointLightColorRadius1;
        else if (i == 2) v = u.u_pointLightColorRadius2;
        else if (i == 3) v = u.u_pointLightColorRadius3;
        return v;
      }

      float sphereIrradiance(float cosTheta, float sinSigmaSqr)
      {
        if (cosTheta * cosTheta > sinSigmaSqr) return PI * sinSigmaSqr * max(cosTheta, 0.0);
        float sinTheta = sqrt(max(1.0 - cosTheta * cosTheta, 1e-6));
        float x = sqrt(1.0 / sinSigmaSqr - 1.0);
        float y = clamp(-x * (cosTheta / sinTheta), -1.0, 1.0);
        float sinThetaSqrtY = sinTheta * sqrt(1.0 - y * y);
        return max((cosTheta * acos(y) - x * sinThetaSqrtY) * sinSigmaSqr + atan(sinThetaSqrtY / x), 0.0);
      }

      // Returns the share of the sky light that reaches a point past the glass, where each glass counts as a tinted
      // sphere.
      float3 glassSkyLight(float3 pos, float3 nor, texture2d<float> occluders, float count)
      {
        float3 lit = float3(1.0);
        for (int i = 0; i < int(min(count, 32.0)); ++i) {
          float4 sphere = occluders.read(uint2(0, i));
          float3 through = occluders.read(uint2(1, i)).rgb;
          float3 toward = sphere.xyz - pos;
          float l = length(toward);
          if (l <= sphere.w) continue;

          // The cosine weighted share of the hemisphere that the sphere covers above the horizon.
          float nl = dot(nor, toward / l);
          float h2 = (l / sphere.w) * (l / sphere.w);
          float k2 = 1.0 - h2 * nl * nl;
          float covered = max(nl, 0.0) / h2;
          if (k2 > 0.0) {
            covered = nl * acos(-nl * sqrt((h2 - 1.0) / max(1.0 - nl * nl, 1e-6))) - sqrt(k2 * (h2 - 1.0));
            covered = (covered / h2 + atan(sqrt(k2 / (h2 - 1.0)))) / PI;
          }

          lit *= 1.0 - saturate(covered) * (1.0 - through);
        }
        return lit;
      }

      // Interreflection returns some of the light that occlusion removed, more so on bright surfaces.
      float3 multiBounce(float visibility, float3 albedo)
      {
        float3 a = 2.0404 * albedo - 0.3324;
        float3 b = -4.7951 * albedo + 0.6417;
        float3 c = 2.7552 * albedo + 0.6903;
        return max(float3(visibility), ((visibility * a + b) * visibility + c) * visibility);
      }

      // A partly present surface covers every other pixel or so, and the ones between its own are not cracks in it.
      bool partlyPresent(int2 pixel, texture2d<float> normals)
      {
        return abs(fract(normals.read(uint2(pixel)).a) - 0.625) < 0.06;
      }

      // Returns how much light gets into a gap between panels that is a few pixels wide, which is narrower than the
      // half resolution scan can see.
      float creaseVisibility(int2 pixel, float3 posEye, float3 normalEye, float noise, texture2d<float> positions,
                             texture2d<float> normals, constant Uniforms& u)
      {
        if (u.u_ssgi.z < 0.5) return 1.0;
        int2 size = int2(positions.get_width(), positions.get_height());
        float footprint = pixelSizeAt(-posEye.z, u.u_proj, float(size.y));

        // Gaps are looked for as far across as a picture at full size would, or a small one would take the open space
        // between two legs for a crack.
        float share = min(u.u_renderScale.y, 1.0);
        float reach = 32.0 * footprint * share;
        float open = 1.0;
        float occluded = 0.0;
        for (int i = 0; i < 4; ++i) {
          float angle = (float(i) + noise) * (PI / 4.0);
          float2 direction = float2(cos(angle), sin(angle));
          for (int k = 0; k < 2; ++k) {
            float radius = (1.5 + 2.5 * float(k) + 2.0 * noise) * share;
            int2 offset = int2(round(direction * max(radius, 1.0)));
            int2 atA = clamp(pixel + offset, int2(0), size - 1);
            int2 atB = clamp(pixel - offset, int2(0), size - 1);
            if (partlyPresent(atA, normals) || partlyPresent(atB, normals)) continue;

            float3 a = positions.read(uint2(atA)).xyz;
            float3 b = positions.read(uint2(atB)).xyz;

            // The background holds no position and reads as the eye itself, so it counts as infinitely far away.
            bool skyA = a.z >= 0.0;
            bool skyB = b.z >= 0.0;

            // Treat a slit that is far taller than it is wide as a separate object in front, so it does not get
            // outlined.
            float width = 2.0 * length(float2(offset)) * footprint;

            // Measure heights above the surface's own plane, so a floor sloping toward the eye beside an object is
            // never a gap.
            float heightA = dot(a - posEye, normalEye);
            float heightB = dot(b - posEye, normalEye);
            float depth = min(skyA ? -1e30 : heightA, skyB ? -1e30 : heightB);
            float far = max(skyA ? 1e30 : heightA, skyB ? 1e30 : heightB);
            float deep = max(depth, 0.0) * saturate(2.0 - far / (8.0 * width));

            // A pixel can be wider than the gap it shows, which would make the gap look too open.
            float halfWidth = min(0.5 * width, radius * footprint);
            open = min(open, halfWidth / sqrt(halfWidth * halfWidth + deep * deep));

            // A panel edge rolling into the gap faces the panel across it, close by.
            float3 toA = a - posEye, toB = b - posEye;
            float la = length(toA), lb = length(toB);
            occluded += skyA ? 0.0 : saturate(dot(toA, normalEye) / max(la, 1e-6) - 0.15) * saturate(1.0 - la / reach);
            occluded += skyB ? 0.0 : saturate(dot(toB, normalEye) / max(lb, 1e-6) - 0.15) * saturate(1.0 - lb / reach);
          }
        }

        // Half the samples land on the surface's own side, so a facing panel filling the rest shuts the gap.
        return min(open, saturate(1.0 - occluded / 8.0));
      }

      float3 finiteColor(float3 c)
      {
        bool3 bad = (as_type<uint3>(c) & 0x7F800000u) == 0x7F800000u;
        return select(clamp(c, 0.0, 65000.0), float3(0.0), bad);
      }

      \#(ShaderLibrary.volumeFogMSL)

      // Brings the half resolution GI, bent normal and horizon light up to this pixel, using one set of depth and
      // normal weights for all three.
      void ssgiUpsample(uint2 pixel, float3 posEye, float3 normalEye,
                        texture2d<float> accum, texture2d<float> bentAccum, texture2d<float> horizonAccum,
                        texture2d<float> depth, texture2d<float> normal, constant Uniforms& u,
                        thread float4 &gi, thread float4 &bent, thread float4 &horizon)
      {
        if (u.u_ssgi.z < 0.5) {
          gi = float4(0.0, 0.0, 0.0, 1.0);
          bent = float4(0.0, 0.0, 0.0, 1.0);
          horizon = float4(0.0, 0.0, 0.0, 1.0);
          return;
        }
        int2 halfSize = int2(accum.get_width(), accum.get_height());
        float2 hc = (float2(pixel) + 0.5) / u.u_halfScale.xy - 0.5;
        int2 base = int2(floor(hc));
        float2 f = hc - float2(base);
        float4 giSum = float4(0.0), bentSum = float4(0.0), horizonSum = float4(0.0);
        float weight = 0.0;
        for (int i = 0; i < 4; ++i) {
          int2 o = int2(i & 1, i >> 1);
          uint2 h = uint2(clamp(base + o, int2(0), halfSize - 1));
          float bilinear = (o.x == 1 ? f.x : 1.0 - f.x) * (o.y == 1 ? f.y : 1.0 - f.y);
          float dz = abs(depth.read(h).x - posEye.z);
          float w = bilinear * exp(-dz / max(0.02 * abs(posEye.z), 1e-3))
                  * pow(max(dot(normal.read(h).xyz, normalEye), 0.0), 8.0) + 1e-4 * bilinear;
          giSum += accum.read(h) * w;
          bentSum += bentAccum.read(h) * w;
          horizonSum += horizonAccum.read(h) * w;
          weight += w;
        }
        gi = giSum / weight;
        bent = bentSum / weight;
        horizon = horizonSum / weight;
      }

      float4x4 pointShadowUpsample(uint2 pixel, float3 posEye, float3 normalEye,
                                   texture2d<float> shadows0, texture2d<float> shadows1,
                                   texture2d<float> shadows2, texture2d<float> shadows3,
                                   texture2d<float> guides, constant Uniforms& u)
      {
        if (u.u_punctualShadowEnabled < 0.5 || u.u_shadowedPointLightCount < 0.5) return float4x4(float4(1.0), float4(1.0), float4(1.0), float4(1.0));
        int2 halfSize = int2(shadows0.get_width(), shadows0.get_height());
        float2 hc = (float2(pixel) + 0.5) / u.u_halfScale.xy - 0.5;
        int2 base = int2(floor(hc));
        float2 f = hc - float2(base);
        float4x4 sum = float4x4(0.0);
        float weight = 0.0;
        for (int i = 0; i < 4; ++i) {
          int2 o = int2(i & 1, i >> 1);
          uint2 h = uint2(clamp(base + o, int2(0), halfSize - 1));
          float4 guide = guides.read(h);
          float bilinear = (o.x == 1 ? f.x : 1.0 - f.x) * (o.y == 1 ? f.y : 1.0 - f.y);
          float w = bilinear * exp(-abs(guide.w - posEye.z) / max(0.02 * abs(posEye.z), 1e-3))
                  * pow(max(dot(guide.xyz, normalEye), 0.0), 8.0) + 1e-4 * bilinear;
          sum += float4x4(shadows0.read(h), shadows1.read(h), shadows2.read(h), shadows3.read(h)) * w;
          weight += w;
        }

        // An edge thinner than the half size pixels can miss all four, so look further along the same surface.
        if (weight < 0.01) {
          for (int i = 0; i < 49; ++i) {
            uint2 h = uint2(clamp(base + int2(i % 7, i / 7) - 3, int2(0), halfSize - 1));
            float4 guide = guides.read(h);
            float2 away = float2(h) - hc;
            float w = exp(-dot(away, away) / 4.0 - abs(guide.w - posEye.z) / max(0.02 * abs(posEye.z), 1e-3))
                    * pow(max(dot(guide.xyz, normalEye), 0.0), 8.0);
            sum += float4x4(shadows0.read(h), shadows1.read(h), shadows2.read(h), shadows3.read(h)) * w;
            weight += w;
          }
        }
        return sum * (1.0 / weight);
      }

      float4 ssrUpsample(uint2 pixel, float3 posEye, float3 normalEye, float roughness,
                         texture2d<float> radianceTex, texture2d<float> guideTex, constant Uniforms& u)
      {
        if (u.u_ssr.z < 0.5) return float4(0.0);
        int2 halfSize = int2(radianceTex.get_width(), radianceTex.get_height());
        float2 hc = (float2(pixel) + 0.5) / u.u_halfScale.zw - 0.5;
        int2 base = int2(floor(hc));

        // A mirror keeps the plain bilinear footprint, while a glossy lobe widens it so the leftover grain melts into
        // the blur it already has.
        float radius = u.u_halfScale.z < 1.01 ? 1.0 : mix(1.0, 2.0, saturate(roughness * 5.0));
        float4 sum = float4(0.0);
        float weight = 0.0;
        for (int i = 0; i < 16; ++i) {
          int2 o = int2(i & 3, i >> 2) - 1;
          uint2 h = uint2(clamp(base + o, int2(0), halfSize - 1));
          float4 guide = guideTex.read(h);
          float2 d = abs(float2(base + o) - hc) / radius;
          float tent = max(1.0 - d.x, 0.0) * max(1.0 - d.y, 0.0);

          // This is looser than an exact match, so a pixel blends its texels rather than snapping to one in blocks.
          float w = tent * exp(-abs(guide.w - posEye.z) / max(0.04 * abs(posEye.z), 1e-3))
                  * pow(max(dot(guide.xyz, normalEye), 0.0), 4.0);
          sum += radianceTex.read(h) * w;
          weight += w;
        }
        if (weight < 1e-4 || sum.a < 1e-4) return float4(0.0);
        return float4(sum.rgb / sum.a, sum.a / weight * saturate(weight * 10.0));
      }

      \#(ShaderLibrary.probeVolumeMSL)

      \#(ShaderLibrary.probeSphereMSL)

      // Returns the color of one interference order using the Belcour and Barla fit.
      float3 filmSensitivity(float opd,
                             float3 shift)
      {
        float phase = 2.0 * PI * opd * 1.0e-9;
        float3 val = float3(5.4856e-13, 4.4201e-13, 5.2481e-13);
        float3 pos = float3(1.6810e+06, 1.7953e+06, 2.2084e+06);
        float3 spread = float3(4.3278e+09, 9.3046e+09, 6.6121e+09);
        float3 xyz = val * sqrt(2.0 * PI * spread) * cos(pos * phase + shift) * exp(-phase * phase * spread);
        xyz.x += 9.7470e-14 * sqrt(2.0 * PI * 4.5282e+09) * cos(2.2399e+06 * phase + shift.x) * exp(-4.5282e+09 * phase * phase);
        xyz /= 1.0685e-7;
        float3x3 toRec709 = float3x3(float3(3.2404542, -0.9692660, 0.0556434),
                                     float3(-1.5371385, 1.8760108, -0.2040259),
                                     float3(-0.4985314, 0.0415560, 1.0572252));
        return toRec709 * xyz;
      }

      // Returns how much a thin film over the base reflects, using the Belcour and Barla Airy sum.
      float3 filmReflectance(float cosTheta,
                             float thickness,
                             float filmIor,
                             float3 baseF0)
      {
        float eta = filmIor;
        float cos2Sq = 1.0 - (1.0 - cosTheta * cosTheta) / (eta * eta);
        if (cos2Sq <= 0.0) return float3(1.0);
        float cos2 = sqrt(cos2Sq);

        float r0 = (eta - 1.0) / (eta + 1.0);
        float R12 = r0 * r0 + (1.0 - r0 * r0) * pow(1.0 - cosTheta, 5.0);
        float T121 = 1.0 - R12;
        float phi21 = PI;

        float3 rootF0 = sqrt(clamp(baseF0, float3(0.0), float3(0.9999)));
        float3 baseIor = (1.0 + rootF0) / (1.0 - rootF0);
        float3 r1 = (baseIor - eta) / (baseIor + eta);
        float3 R23 = r1 * r1 + (1.0 - r1 * r1) * pow(1.0 - cos2, 5.0);
        float3 phi23 = select(float3(0.0), float3(PI), baseIor < eta);

        float opd = 2.0 * eta * thickness * cos2;
        float3 phi = phi21 + phi23;
        float3 R123 = clamp(R12 * R23, 0.0, 0.9999);
        float3 r123 = sqrt(R123);
        float3 Rs = T121 * T121 * R23 / (1.0 - R123);
        float3 reflected = R12 + Rs;
        float3 Cm = Rs - T121;
        for (int m = 1; m <= 2; ++m) {
          Cm *= r123;
          reflected += Cm * 2.0 * filmSensitivity(float(m) * opd, float(m) * phi);
        }

        // Fade to the bare surface below thirty nanometers, where a film stops showing color.
        float3 bare = baseF0 + (1.0 - baseF0) * pow(1.0 - cosTheta, 5.0);
        return mix(bare, max(reflected, float3(0.0)), smoothstep(0.0, 30.0, thickness));
      }

      // Turns the film reflectance at the view angle back into a facing reflectance for the Schlick lobes.
      float3 filmFacing(float NoV,
                        float4 film,
                        float3 baseF0)
      {
        float c = max(NoV, 0.25);
        float rise = pow(1.0 - c, 5.0);
        return saturate((filmReflectance(c, film.x, film.y, baseF0) - rise) / (1.0 - rise));
      }

      // Only the authored spheres light surfaces. The ones fitted around glass come after them and are for the view
      // through the glass.
      float3 probeSphereRadiance(float3 worldPos, float3 R, float perceptualRoughness, float3 fallback,
                                 texture2d<float> atlas, sampler smp, texture2d<float> info,
                                 constant Uniforms& u)
      {
        int count = int(u.u_probeSpheresShaded);
        float lod = saturate(perceptualRoughness) * 4.0;
        int mip = min(int(lod), 3);
        float blend = lod - float(mip);
        float3 result = fallback;
        for (int i = 0; i < count; ++i) {
          float4 sphere = info.read(uint2(i, 0));
          float3 d = worldPos - sphere.xyz;
          float dist = length(d);
          if (dist >= sphere.w) continue;
          float w = saturate((sphere.w - dist) / (0.2 * sphere.w)) * info.read(uint2(i, 1)).x;
          if (w <= 0.0) continue;
          float b = dot(d, R);
          float hit = -b + sqrt(max(b * b - dot(d, d) + sphere.w * sphere.w, 0.0));
          float3 dir = normalize(mix(normalize(d + R * hit), R, perceptualRoughness * perceptualRoughness));
          float3 radiance = mix(probeSphereMip(atlas, smp, i, mip, dir),
                                probeSphereMip(atlas, smp, i, mip + 1, dir), blend);
          result = mix(result, radiance, w);
        }
        return result;
      }

      \#(ShaderLibrary.polygonLightMSL)

      \#(ShaderLibrary.underWaterMSL)

      \#(ShaderLibrary.flakeNormalMSL)

      // One shading lobe that the local lights land on, which is either the base or the coat over it.
      // A specular lobe as RenderMan lays it down.
      struct Reflectance {
        float3 f0;
        float3 f90;
        float shape;
        float perceptual;
        // which way its uvs run, how far that draws the highlight out, and whether its tails are as short as Beckmann's.
        // All are zero for a plain one.
        float3 grain;
        float anisotropy;
        float beckmann;
      };

      Reflectance dielectric(float3 f0, float perceptual)
      {
        return { f0, float3(grazing(f0)), 5.0, perceptual, float3(0.0), 0.0, 0.0 };
      }

      // What a PxrSurface has past a base color, a metallic and a roughness, from its column of the film table.
      struct SurfaceLobes {
        bool on;
        // how much of what the base and the coat reflect is taken from what lies under them
        float dims;
        float coatDims;
        // the variance of its Oren Nayar diffuse and the exponent of its falloff
        float2 diffuse;
        // the rough specular and the iridescence, which have no color when they are off
        Reflectance extra[2];
        bool hasExtra;
        Hair hair;
      };

      float3 hueColor(float3 hsv)
      {
        float3 wheel = saturate(abs(fract(hsv.x + float3(0.0, 2.0 / 3.0, 1.0 / 3.0)) * 6.0 - 3.0) - 1.0);
        return hsv.z * mix(float3(1.0), wheel, hsv.y);
      }

      // The rainbow of a PxrSurface at an angle. Its artistic mode sweeps the hues between two colors and back, and its
      // physical one interferes in a film as thick as the row says.
      float3 rainbow(float NoV, float4 face, float4 edge, float4 look, float shape)
      {
        float gain = mix(face.w, edge.w, pow(1.0 - NoV, shape));
        float sweep = (1.0 - pow(NoV, look.y)) * look.z;
        if (look.w > 0.0) {
          const float index = 1.35;
          float path = 4.0 * PI * index * look.w * sqrt(1.0 - (1.0 - NoV * NoV) / (index * index));
          return gain * saturate(0.5 + 0.39 * cos(path / float3(655.0, 608.0, 579.0)));
        }

        float along = 1.0 - abs(1.0 - 2.0 * fract(0.5 * sweep));
        return gain * hueColor(mix(face.xyz, edge.xyz, along));
      }

      // Whether a lobe has Beckmann's short tails, from the bits of the ones that have GGX's.
      float hasShortTails(float wideTails, int bit)
      {
        return (int(wideTails + 0.5) & bit) == 0 ? 1.0 : 0.0;
      }

      // Smith's share of a Beckmann surface that its own bumps hide, by how steep the view is against its roughness.
      float beckmannHidden(float steepness)
      {
        return steepness < 1.6 ? (1.0 - steepness * (1.259 - 0.396 * steepness)) / (steepness * (3.535 + 2.181 * steepness)) : 0.0;
      }

      // How rough a GGX lobe has to be to reflect its surroundings as this one does, since the sky maps and the probes
      // hold GGX.
      float blurOf(Reflectance reflects)
      {
        return reflects.beckmann > 0.5 ? reflects.perceptual * \#(Self.beckmannBlur) : reflects.perceptual;
      }

      // How rough the lobe is along its uvs and across them. RenderMan narrows one way and leaves the other alone. A light
      // of some size, as its radius over its distance, softens both by how widely its own rays spread.
      float2 roughnessAlong(Reflectance reflects, float size)
      {
        float roughness = reflects.perceptual * reflects.perceptual;
        float2 width = roughness * float2(1.0 + min(reflects.anisotropy, 0.0), 1.0 - max(reflects.anisotropy, 0.0));
        return sqrt(max(width * width, 4e-6) + 0.125 * size * size);
      }

      // The two directions of the lobe on the surface.
      float2x3 grainFrame(Reflectance reflects, float3 N)
      {
        float3 along = reflects.grain - N * dot(N, reflects.grain);
        if (dot(along, along) < 1e-6) along = cross(N, abs(N.z) < 0.9 ? float3(0.0, 0.0, 1.0) : float3(1.0, 0.0, 0.0));
        along = normalize(along);
        return float2x3(along, cross(N, along));
      }

      // How much light the surface's bumps turn from L to V, with their shadowing and without Fresnel.
      float bumps(Reflectance reflects, float3 N, float3 V, float3 L, float3 H, float NoV, float NoL, float size)
      {
        float NoH = max(dot(N, H), 0.0);
        if (reflects.beckmann < 0.5 && reflects.anisotropy == 0.0) {
          float roughness = reflects.perceptual * reflects.perceptual;
          return D_GGX(roughness, NoH) * V_SmithGGXCorrelatedFast(roughness, NoV, max(NoL, 1e-4));
        }

        float2x3 frame = grainFrame(reflects, N);
        float2 width = roughnessAlong(reflects, size);
        float2 slope = float2(dot(frame[0], H), dot(frame[1], H)) / width;
        float2 seen = float2(dot(frame[0], V), dot(frame[1], V)) * width;
        float2 lit = float2(dot(frame[0], L), dot(frame[1], L)) * width;
        NoL = max(NoL, 1e-4);

        if (reflects.beckmann < 0.5) {
          float k = dot(slope, slope) + NoH * NoH;
          float shadowing = NoL * length(float3(seen, NoV)) + NoV * length(float3(lit, NoL));
          return 0.5 / (PI * width.x * width.y * k * k * max(shadowing, 1e-6));
        }

        float facing = max(NoH * NoH, 1e-4);
        float D = exp(-dot(slope, slope) / facing) / (PI * width.x * width.y * facing * facing);
        return D / (4.0 * NoV * NoL * (1.0 + beckmannHidden(NoV / max(length(seen), 1e-6))
                                       + beckmannHidden(NoL / max(length(lit), 1e-6))));
      }

      // The highlight of a round light, before its brightness. The mirror shows the light's disk, which the closest point
      // of it to the reflection stands in for, and a rougher surface blurs the whole light into one soft spot.
      float3 roundHighlight(Reflectance reflects, float3 N, float3 V, float3 L, float3 closest, float NoV, float size)
      {
        float roughness = reflects.perceptual * reflects.perceptual;
        bool isPlain = reflects.beckmann < 0.5 && reflects.anisotropy == 0.0;
        float soft = isPlain ? 0.0 : reflects.anisotropy != 0.0 ? 1.0 : smoothstep(0.5, 1.5, roughness / max(size, 1e-6));

        float3 disk = float3(0.0), spot = float3(0.0);
        if (soft < 1.0) {
          float NoL = max(dot(N, closest), 0.0);
          float3 H = normalize(V + closest);
          float kept = roughness / clamp(roughness + 0.5 * size, 0.0, 1.0);
          float3 F = F_Schlick(reflects.f0, reflects.f90, reflects.shape, max(dot(closest, H), 0.0));
          disk = bumps(reflects, N, V, closest, H, NoV, NoL, 0.0) * F * (NoL * kept * kept);
        }
        if (soft > 0.0) {
          float NoL = max(dot(N, L), 0.0);
          float3 H = normalize(V + L);
          float3 F = F_Schlick(reflects.f0, reflects.f90, reflects.shape, max(dot(L, H), 0.0));
          spot = bumps(reflects, N, V, L, H, NoV, NoL, size) * F * NoL;
        }
        return mix(disk, spot, soft);
      }

      // One of the narrow, even lobes that a drawn out one is made of, leaned over along its wide direction. Their
      // normals are spread the way the wide direction's own slopes are.
      Reflectance strand(Reflectance reflects, float3 N, int which, float jitter, thread float3 &leaned)
      {
        float2x3 frame = grainFrame(reflects, N);
        float2 width = roughnessAlong(reflects, 0.0);
        float wide = max(width.x, width.y), narrow = min(width.x, width.y);
        float at = 2.0 * (float(which) + 0.02 + 0.96 * jitter) / float(\#(Self.strands)) - 1.0;
        float reach = sqrt(max(wide * wide - narrow * narrow, 0.0));

        // the places that split a bell curve, or the longer tails of GGX, into even shares
        float tail = log(max(1.0 - at * at, 1e-6));
        float middle = 4.3308 + 0.5 * tail;
        float slope = reflects.beckmann > 0.5 ? sign(at) * sqrt(max(sqrt(middle * middle - tail / 0.147) - middle, 0.0))
                                              : at / max(sqrt(1.0 - at * at), 0.05);
        leaned = normalize(N + (width.x > width.y ? frame[0] : frame[1]) * (reach * slope));

        Reflectance thin = reflects;
        thin.perceptual = sqrt(narrow);
        thin.anisotropy = 0.0;
        return thin;
      }

      SurfaceLobes surfaceLobes(int column, float NoV, texture2d<float> table, float3 grain)
      {
        SurfaceLobes lobes;
        lobes.on = column > 0 && table.read(uint2(column, 1)).w > 0.0;
        lobes.dims = 1.0;
        lobes.coatDims = 1.0;
        lobes.diffuse = float2(0.0, 1.0);
        lobes.hasExtra = false;
        lobes.hair = noHair();
        lobes.extra[0] = lobes.extra[1] = { float3(0.0), float3(0.0), 5.0, 1.0, float3(0.0), 0.0, 0.0 };
        if (!lobes.on) return lobes;

        float4 diffuse = table.read(uint2(column, 9));
        lobes.diffuse = diffuse.xy;
        lobes.dims = diffuse.z;
        lobes.coatDims = table.read(uint2(column, 8)).w;
        lobes.hair = readHair(column, table, grain);

        float4 rough = table.read(uint2(column, 2));
        if (rough.w > 0.0) {
          float4 edge = table.read(uint2(column, 3));
          float4 brushed = table.read(uint2(column, 10));
          lobes.extra[0] = { rough.rgb, edge.rgb, edge.w, max(rough.w, 0.045), grain, brushed.y, hasShortTails(brushed.w, 2) };
          lobes.hasExtra = true;
        }

        float4 glancing = table.read(uint2(column, 5));
        if (glancing.w > 0.0) {
          float4 look = table.read(uint2(column, 6));
          float3 seen = rainbow(NoV, table.read(uint2(column, 4)), glancing, look, diffuse.w);
          lobes.extra[1] = { seen, seen, 5.0, max(look.x, 0.045), float3(0.0), 0.0, 0.0 };
          lobes.hasExtra = true;
        }
        return lobes;
      }

      // How a PxrSurface's diffuse turns away from a plain one under light from one side. The variance roughens it as
      // Oren and Nayar do, and the exponent narrows it around the normal.
      float diffuseShape(float3 N, float3 V, float3 L, float NoV, float2 diffuse)
      {
        float shaped = 1.0;
        float NoL = saturate(dot(N, L));
        if (diffuse.y != 1.0) shaped = 0.5 * (diffuse.y + 1.0) * pow(max(NoL, 1e-3), diffuse.y - 1.0);
        if (diffuse.x > 0.0) {
          float A = 1.0 - 0.5 * diffuse.x / (diffuse.x + 0.33), B = 0.45 * diffuse.x / (diffuse.x + 0.09);
          shaped *= A + B * max(dot(L, V) - NoL * NoV, 0.0) / max(max(NoL, NoV), 1e-3);
        }
        return shaped;
      }

      // The same under light from everywhere, which the exponent leaves alone.
      float diffuseShapeAround(float NoV, float variance)
      {
        if (variance <= 0.0) return 1.0;
        float A = 1.0 - 0.5 * variance / (variance + 0.33), B = 0.45 * variance / (variance + 0.09);
        float c = clamp(NoV, 0.02, 1.0), s = sqrt(1.0 - c * c);
        return A + B / PI * (s * (acos(c) - s * c) + 2.0 / 3.0 * s / c * (1.0 - s * s * s));
      }

      struct LightLobe {
        float3 N;
        float NoV;
        float roughness;
        Reflectance reflects;
        // how much of what it reflects its diffuse goes without, and how that diffuse falls off
        float dims;
        float2 diffuse;
        float3 diffuseColor;
        float3 T1;
        float3x3 ltcInverse;
        float3 ltcGain;
        bool wantDiffuse;
        float hiddenMirror;
        // the color of its fuzz and how it spreads, which is zero without any
        float4 fuzz;
        Hair hair;
      };

      // How much of the light around it a cloth's fuzz gives back to the eye, fitted to the two lobes below.
      float fuzzAlbedo(float NoV, float spread)
      {
        if (spread < 0.0) return (0.031 - 0.662 * spread) * exp(NoV * (0.681 / spread - 0.062));

        float narrow = 1.0 / spread;
        return (0.36 + 0.09 * narrow) * pow(1.0 - NoV, 1.6 + 0.21 * narrow) + max(0.17 - 0.027 * narrow, 0.03);
      }

      // Marschner's highlight on a hair that stands straight out of the surface, softened by how the light meets the
      // surface, which is the fuzz of a PxrSurface. The cone is in radians, and the scales are fitted to RenderMan. The
      // light's size keeps a surface that faces it from flaring up. The surface's own cosine is left out of both lobes.
      float standingHairLobe(float3 V, float3 L, float NoL, float NoV, float lightSize, float cone)
      {
        float width = 0.6267 * cone;
        float tail = exp(-0.5 * (asin(min(NoL, 1.0)) + asin(min(NoV, 1.0))) / width);
        float along = tail / (width * (1.0 + tail) * (1.0 + tail));

        float across = sqrt(max(1.0 - NoL * NoL, 0.0) + 0.5 * lightSize + 0.0025);
        float turn = (dot(L, V) - NoL * NoV) / (across * max(sqrt(1.0 - min(NoV * NoV, 1.0)), 0.05));
        float around = sqrt(saturate(0.5 + 0.5 * turn));
        return 0.136 * along * around / across;
      }

      // Estevez and Kulla's lobe for the fibers that lie about on a cloth, which is the sheen of MaterialX.
      float sheenLobe(float NoL, float NoV, float NoH, float roughness)
      {
        float narrow = 1.0 / roughness;
        float D = (2.0 + narrow) * pow(max(1.0 - NoH * NoH, 0.0), 0.5 * narrow) / (2.0 * PI);
        return D / (4.0 * max(NoL + NoV - NoL * NoV, 1e-3));
      }

      // The light a cloth's fuzz turns to the eye. The spread is a sheen's roughness above zero and a hair's cone below.
      float fuzzLobe(float3 N, float3 V, float3 L, float NoV, float lightSize, float spread)
      {
        float NoL = saturate(dot(N, L));
        if (spread < 0.0) return standingHairLobe(V, L, NoL, NoV, lightSize, -spread);
        return sheenLobe(NoL, NoV, max(dot(N, normalize(V + L)), 0.0), spread);
      }

      // The same over a rect light, which is too wide at a rim to stand in for with its center. It averages four Gauss
      // points by the light each one sends.
      float rectFuzz(float3 N, float3 V, float NoV, float3 toCenter, float3 rectX, float3 rectY, float spread)
      {
        float3 across = cross(rectX, rectY);
        float quarter = length(rectX) * length(rectY) / PI;
        float sum = 0.0, total = 0.0;
        for (int k = 0; k < 4; ++k) {
          float3 point = toCenter + rectX * ((k & 1) == 0 ? -0.57735 : 0.57735) + rectY * (k < 2 ? -0.57735 : 0.57735);
          float pointSqr = max(dot(point, point), 1e-8);
          float3 L = point / sqrt(pointSqr);
          float weight = max(dot(N, L), 0.0) * abs(dot(across, L)) / pointSqr;

          sum += weight * fuzzLobe(N, V, L, NoV, min(quarter / pointSqr, 0.9999), spread);
          total += weight;
        }
        return sum / max(total, 1e-6);
      }

      LightLobe lightLobe(float3 N, float3 V, float NoV, Reflectance reflects, float3 diffuseColor, float hiddenMirror,
                          texture2d<float> ltcMatrix, sampler ltcMatrixSmp,
                          texture2d<float> ltcAmplitude, sampler ltcAmplitudeSmp)
      {
        LightLobe lobe;
        lobe.N = N;
        lobe.NoV = NoV;
        lobe.roughness = reflects.perceptual * reflects.perceptual;
        lobe.reflects = reflects;
        lobe.dims = 1.0;
        lobe.diffuse = float2(0.0, 1.0);
        lobe.diffuseColor = diffuseColor;
        lobe.hiddenMirror = hiddenMirror;
        lobe.fuzz = float4(0.0);
        lobe.hair = noHair();

        // Heitz's linearly transformed cosine turns this roughness and view's lobe into a clamped cosine, for area
        // light highlights.
        float2 ltcUv = float2(reflects.perceptual, sqrt(1.0 - NoV)) * (63.0 / 64.0) + 0.5 / 64.0;
        float4 ltcM = ltcMatrix.sample(ltcMatrixSmp, ltcUv);
        float2 ltcA = ltcAmplitude.sample(ltcAmplitudeSmp, ltcUv).xy;
        float3 T1 = V - N * dot(V, N);
        T1 = dot(T1, T1) > 1e-10 ? normalize(T1) : normalize(cross(N, abs(N.z) < 0.9 ? float3(0.0, 0.0, 1.0) : float3(1.0, 0.0, 0.0)));
        lobe.T1 = T1;
        lobe.ltcInverse = float3x3(float3(ltcM.x, 0.0, ltcM.y), float3(0.0, 1.0, 0.0), float3(ltcM.z, 0.0, ltcM.w))
                        * transpose(float3x3(T1, cross(N, T1), N));
        float2 split = fresnelSplit(ltcA.x, ltcA.y, reflects.shape);
        lobe.ltcGain = reflects.f0 * split.x + reflects.f90 * split.y;

        // A coat or a metal has no diffuse color, so its polygon integrals only need to know whether the light clears
        // the horizon.
        lobe.wantDiffuse = any(diffuseColor > 0.0);
        return lobe;
      }

      // How much of a bell curve around the origin the edge from a to b cuts off, as an angle. The edges of a closed
      // outline add up to a full turn times the share of the curve inside of it.
      float bellEdge(float2 a, float2 b)
      {
        float2 along = b - a;
        float reach = length(along);
        if (reach < 1e-7) return 0.0;

        float area = a.x * b.y - a.y * b.x;
        float off = area / reach;
        float from = atan2(dot(a, along) / reach, abs(off));
        float to = atan2(dot(b, along) / reach, abs(off));

        // Gauss's three point rule over the angle that the edge spans
        float3 nearness = cos(0.5 * (from + to) + 0.5 * (to - from) * float3(-0.7745967, 0.0, 0.7745967));
        float3 outside = exp(-min(off * off / max(nearness * nearness, 1e-9), 80.0));
        return atan2(area, dot(a, b)) - sign(off) * 0.5 * (to - from) * dot(outside, float3(5.0, 8.0, 5.0) / 9.0);
      }

      // The same for the arc between two directions to a light, given with V in the frame of the lobe. Each direction
      // stands for the slope of the bumps that turn it to V, and those slopes are what a Beckmann surface spreads like a
      // bell curve. An arc bends on its way there, so it is taken in halves.
      float bellArc(float3 a, float3 b, float3 V, float2 width)
      {
        float3 middle = normalize(a + b);
        float2 from = (V.xy + a.xy) / (max(V.z + a.z, 1e-4) * width);
        float2 halfway = (V.xy + middle.xy) / (max(V.z + middle.z, 1e-4) * width);
        float2 to = (V.xy + b.xy) / (max(V.z + b.z, 1e-4) * width);
        return bellEdge(from, halfway) + bellEdge(halfway, to);
      }

      // The highlight that a rect or a glowing mesh leaves on a lobe with Beckmann's bumps, from the sum around its outline
      // above the horizon. The closest point to the mirror's stands in for the light where the highlight hardly changes.
      float3 outlineHighlight(LightLobe lobe, int i, float3 worldPos, float3 V, float3 toLight, float3 closest,
                              float3 rectX, float3 rectY, float4 tube, float4 shape, texture2d<float> lightData)
      {
        bool isMesh = tube.w < -1.5;
        int points = isMesh ? int(shape.y) : 4;
        float3 corners[4] = { toLight - rectX - rectY, toLight + rectX - rectY, toLight + rectX + rectY, toLight - rectX + rectY };

        float2x3 frame = grainFrame(lobe.reflects, lobe.N);
        float3x3 toFrame = transpose(float3x3(frame[0], frame[1], lobe.N));
        float2 width = roughnessAlong(lobe.reflects, 0.0);
        float3 view = toFrame * V;
        view.z = max(view.z, 1e-4);

        float sum = 0.0;
        float3 first = float3(0.0), last = float3(0.0);
        bool started = false;
        float3 a = toFrame * (isMesh ? lightData.read(uint2(6, i)).xyz - worldPos : corners[0]);
        for (int k = 1; k <= points; ++k) {
          int next = k % points;
          float3 b = toFrame * (isMesh ? lightData.read(uint2(6 + next, i)).xyz - worldPos : corners[next]);
          if (a.z >= 0.0) {
            float3 corner = normalize(a);
            if (started) sum += bellArc(last, corner, view, width); else first = corner;
            last = corner;
            started = true;
          }
          if ((a.z >= 0.0) != (b.z >= 0.0)) {
            float3 crossing = normalize(a + (b - a) * (a.z / (a.z - b.z)));
            if (started) sum += bellArc(last, crossing, view, width); else first = crossing;
            last = crossing;
            started = true;
          }
          a = b;
        }
        if (!started) return float3(0.0);
        sum += bellArc(last, first, view, width);

        float3 H = normalize(V + closest);
        float VoH = max(dot(V, H), 1e-4);
        float NoH = max(dot(lobe.N, H), 1e-2);
        float2 seen = view.xy * width, lit = (toFrame * closest).xy * width;
        float shadowing = 1.0 + beckmannHidden(lobe.NoV / max(length(seen), 1e-6))
                        + beckmannHidden(max(dot(lobe.N, closest), 1e-4) / max(length(lit), 1e-6));
        float3 F = F_Schlick(lobe.reflects.f0, lobe.reflects.f90, lobe.reflects.shape, VoH);
        return F * (saturate(abs(sum) / (2.0 * PI)) * min(VoH / (lobe.NoV * NoH), 1e3) / shadowing);
      }

      // Returns what one light gives one lobe before its color, shaping, falloff, water and shadow. w is 0 when the
      // light is below the horizon.
      float4 lobeLight(LightLobe lobe, int i, float3 worldPos, float3 V, float3 lightToward, float lightDistSq,
                       float4 colorRadius, float2 lobes, float4 tube, float3 rectX, float3 rectY, float4 shape,
                       bool hiddenThroughGlass, texture2d<float> lightData)
      {
        float3 N = lobe.N;
        float NoV = lobe.NoV;
        float roughness = lobe.roughness;
        float3 diffuseColor = lobe.diffuseColor;
        float3 T1 = lobe.T1;
        float3x3 ltcInverse = lobe.ltcInverse;
        float3 ltcGain = lobe.ltcGain;
        bool wantDiffuse = lobe.wantDiffuse;
        float mirrorKeep = hiddenThroughGlass ? lobe.hiddenMirror : 1.0;
        float3 toLight = lightToward;
        float distSq = lightDistSq;

        float3 L = normalize(toLight);
        float cosTheta = dot(N, L);
        float3 R = reflect(-V, N);
        float radius = colorRadius.w;
        float sinSigmaSqr = min(radius * radius / distSq, 0.9999);
        float irradiance = 0.0;
        float lineEnergy = 0.0;
        float facing = 1.0;
        float3 areaSpecular = float3(-1.0);
        if (tube.w > 0.0) {
          // Picott's line integral over the part of the tube above the horizon, with Karis's closest point for the
          // highlight.
          float3 l0 = toLight - tube.xyz, l1 = toLight + tube.xyz;
          float n0 = dot(N, l0), n1 = dot(N, l1);
          if (n0 < 0.0 && n1 > 0.0) l0 += (l1 - l0) * (n0 / (n0 - n1));
          else if (n1 < 0.0 && n0 > 0.0) l1 += (l0 - l1) * (n1 / (n1 - n0));
          float len0 = length(l0), len1 = length(l1);
          float3 ld = l1 - l0;
          if (max(n0, n1) > 0.0) {
            irradiance = min(2.0 * tube.w * length(ld) * (max(dot(N, l0), 0.0) / max(len0, 1e-6) + max(dot(N, l1), 0.0) / max(len1, 1e-6))
                             / max(len0 * len1 + dot(l0, l1), tube.w * tube.w), PI);
          }
          float3 full = 2.0 * tube.xyz;
          float rd = dot(R, full);
          float t = saturate((dot(R, toLight - tube.xyz) * rd - dot(toLight - tube.xyz, full)) / max(dot(full, full) - rd * rd, 1e-6));
          toLight = toLight - tube.xyz + full * t;
          distSq = max(dot(toLight, toLight), tube.w * tube.w);
          radius = tube.w;
          sinSigmaSqr = min(radius * radius / distSq, 0.9999);
          lineEnergy = 2.0 * length(full) / (PI * tube.w);
        } else if (tube.w < 0.0) {
          // Lambert's exact polygon integral over the rect clipped to the horizon, with the closest point to the
          // reflection for the Fresnel term.
          float3 hx = rectX, hy = rectY;

          // The diffuse integral is taken in the shading frame and the highlight's integral in the cosine's frame, both
          // clipped to their horizon.
          float3x3 shading = transpose(float3x3(T1, cross(N, T1), N));
          float sum = 0.0, specularSum = 0.0;
          float3 first = float3(0.0), last = float3(0.0), specularFirst = float3(0.0), specularLast = float3(0.0);
          bool started = false, specularStarted = false;
          if (tube.w < -1.5) {
            // A glowing mesh lights a point exactly as its outline does.
            int points = int(shape.y);
            for (int k = 0; k < points; ++k) {
              float3 a = lightData.read(uint2(6 + k, i)).xyz - worldPos;
              float3 b = lightData.read(uint2(6 + (k + 1) % points, i)).xyz - worldPos;
              if (wantDiffuse) polygonStep(shading * a, shading * b, first, last, started, sum);
              else started = started || dot(N, a) >= 0.0;
              polygonStep(ltcInverse * a, ltcInverse * b, specularFirst, specularLast, specularStarted, specularSum);
            }
          } else {
            float3 corners[4] = { toLight - hx - hy, toLight + hx - hy, toLight + hx + hy, toLight - hx + hy };
            for (int k = 0; k < 4; ++k) {
              float3 a = corners[k], b = corners[(k + 1) & 3];
              if (wantDiffuse) polygonStep(shading * a, shading * b, first, last, started, sum);
              else started = started || dot(N, a) >= 0.0;
              polygonStep(ltcInverse * a, ltcInverse * b, specularFirst, specularLast, specularStarted, specularSum);
            }
          }
          if (started && wantDiffuse) sum += lambertArc(last, first);
          if (specularStarted) specularSum += lambertArc(specularLast, specularFirst);

          // Without a diffuse color, the irradiance only gates the highlight, so a vertex above the horizon is all it
          // needs.
          irradiance = wantDiffuse ? 0.5 * abs(sum) : (started ? 1.0 : 0.0);
          areaSpecular = ltcGain * (0.5 * abs(specularSum) / PI);
          float3 nL = normalize(cross(hx, hy));
          facing = saturate(dot(nL, normalize(toLight)));
          float rn = dot(nL, R);
          float3 hit = rn > 1e-4 ? R * (dot(nL, toLight) / rn) - toLight : R - nL * rn;
          toLight += hx * clamp(dot(hit, hx) / max(dot(hx, hx), 1e-12), -1.0, 1.0)
                   + hy * clamp(dot(hit, hy) / max(dot(hy, hy), 1e-12), -1.0, 1.0);
          if (lobe.reflects.beckmann > 0.5 || lobe.reflects.anisotropy != 0.0) {
            areaSpecular = outlineHighlight(lobe, i, worldPos, V, lightToward, normalize(toLight), rectX, rectY, tube, shape,
                                            lightData);
          }
          distSq = max(dot(toLight, toLight), 1e-8);
          radius = sqrt(4.0 * length(hx) * length(hy) / PI);
          sinSigmaSqr = min(radius * radius / distSq, 0.9999);
        } else {
          irradiance = sphereIrradiance(cosTheta, sinSigmaSqr);
        }

        // A hair is lit from all around, and one light in front of it and one behind it take different paths.
        float3 strand = float3(0.0);
        if (lobe.hair.on) strand = hairLobe(lobe.hair, N, V, L, sinSigmaSqr) * (PI * sinSigmaSqr * facing * lobes.y);
        if (irradiance <= 0.0) return float4(strand, lobe.hair.on ? 1.0 : 0.0);

        float3 centerToRay = dot(toLight, R) * R - toLight;
        float3 Ls = normalize(toLight + centerToRay
                              * clamp(radius / max(length(centerToRay), 1e-6), 0.0, 1.0));
        float widened = clamp(roughness + radius / (2.0 * sqrt(distSq)), 0.0, 1.0);
        float along = widened / (widened + length(tube.xyz) / sqrt(distSq));
        float normalization = 1.0 + lineEnergy * along * along;

        float3 H = normalize(V + Ls);
        float LoH = max(dot(Ls, H), 0.0);
        float3 F = F_Schlick(lobe.reflects.f0, lobe.reflects.f90, lobe.reflects.shape, LoH);
        float3 kD = float3(1.0) - lobe.dims * F;
        float3 Fd = (kD * diffuseColor / PI) * irradiance;
        if (lobe.diffuse.x > 0.0 || lobe.diffuse.y != 1.0) Fd *= diffuseShape(N, V, normalize(lightToward), NoV, lobe.diffuse);
        if (lobe.fuzz.w != 0.0) {
          bool isRect = tube.w < 0.0 && tube.w > -1.5;
          float fuzz = isRect ? rectFuzz(N, V, NoV, lightToward, rectX, rectY, lobe.fuzz.w)
                              : fuzzLobe(N, V, L, NoV, sinSigmaSqr, lobe.fuzz.w);
          Fd += lobe.fuzz.rgb * (fuzz * irradiance);
        }

        // A rect or glowing mesh gets its highlight from the exact GGX integral over its polygon, and the rest use the
        // closest point.
        float3 Fr = areaSpecular;
        if (areaSpecular.x < 0.0) {
          Fr = roundHighlight(lobe.reflects, N, V, normalize(toLight), Ls, NoV, radius / sqrt(distSq))
             * (PI * sinSigmaSqr * normalization * facing);
        }
        return float4(Fd * lobes.x + Fr * lobes.y * mirrorKeep + strand, 1.0);
      }

      // Returns where this pixel's tile keeps its list of lights, or minus one while the tile lists aren't ready.
      int2 tileLights(uint2 pixel, constant Uniforms& u)
      {
        if (u.u_lightTileInfo.x < 0.5) return int2(-1);
        int2 tile = int2(pixel / uint(u.u_lightTileInfo.y));
        return int2(tile.x * 4, tile.y);
      }

      // Returns the sixty four lights from light i on in a tile's list, sixteen to a channel, or all of them while the
      // lists aren't ready.
      float4 tileChunk(int2 tile, int i, texture2d<float> tiles)
      {
        if (tile.x < 0) return float4(65535.0);
        return tiles.read(uint2(tile + int2(i >> 6, 0)));
      }

      // Adds the light that every local light puts on the base and on a coat over it. Each light is shaped, shadowed
      // and searched for under water first, and one that brings nothing here is never integrated.
      void pointLightRadiance(float3 worldPos, float3 baseN, float3 coatN, float3 V, float baseNoV, float coatNoV,
                              Reflectance baseReflects, Reflectance coatReflects, float3 baseDiffuse,
                              SurfaceLobes surface, float4 fuzz, bool coated, float waterShortest, WaterOcean ocean, float4x4 shadows,
                              float baseHiddenMirror, float coatHiddenMirror, texture2d<float> lightData,
                              int2 tile, texture2d<float> tiles,
                              texture2d<float> ltcMatrix, sampler ltcMatrixSmp,
                              texture2d<float> ltcAmplitude, sampler ltcAmplitudeSmp, constant Uniforms& u,
                              thread float3 &baseColor, thread float3 &coatColor)
      {
        int count = int(min(u.u_pointLightCount, 256.0));
        LightLobe base = lightLobe(baseN, V, baseNoV, baseReflects, baseDiffuse, baseHiddenMirror,
                                   ltcMatrix, ltcMatrixSmp, ltcAmplitude, ltcAmplitudeSmp);
        LightLobe coat = base;
        base.fuzz = fuzz;
        base.hair = surface.hair;
        base.dims = surface.dims;
        base.diffuse = surface.diffuse;
        base.wantDiffuse = base.wantDiffuse || fuzz.w != 0.0 || surface.hair.on;
        if (coated) {
          coat = lightLobe(coatN, V, coatNoV, coatReflects, float3(0.0), coatHiddenMirror,
                           ltcMatrix, ltcMatrixSmp, ltcAmplitude, ltcAmplitudeSmp);
        }

        LightLobe extra[2] = { base, base };
        for (int k = 0; surface.hasExtra && k < 2; ++k) {
          if (all(surface.extra[k].f90 <= 0.0) && all(surface.extra[k].f0 <= 0.0)) continue;
          extra[k] = lightLobe(baseN, V, baseNoV, surface.extra[k], float3(0.0), baseHiddenMirror,
                               ltcMatrix, ltcMatrixSmp, ltcAmplitude, ltcAmplitudeSmp);
        }
        baseColor = float3(0.0);
        coatColor = float3(0.0);

        // A light that can't reach any pixel of this tile can't reach this one, so only the lights in the tile's list
        // are visited, in the order they are stored in.
        float4 chunk = float4(0.0);
        uint listed = 0u;
        int next = 0;
        while (true) {
          while (listed == 0u && next < count) {
            if ((next & 63) == 0) chunk = tileChunk(tile, next, tiles);
            listed = uint(chunk[(next >> 4) & 3]);
            if (count - next < 16) listed &= (1u << uint(count - next)) - 1u;
            next += 16;
          }
          if (listed == 0u) break;

          int i = next - 16 + int(ctz(listed));
          listed &= listed - 1u;

          // Through glass, a light hidden from refraction still lights the surface. Only the image of it that a mirror
          // shows is gone.
          bool hiddenThroughGlass = lightData.read(uint2(5, i)).w > 0.5;

          float4 posIntensity = lightData.read(uint2(0, i));
          float4 colorRadius = lightData.read(uint2(1, i));
          float2 lobes = lightData.read(uint2(2, i)).xy;
          float4 tube = lightData.read(uint2(3, i));

          float3 lightToward = posIntensity.xyz - worldPos;
          float lightDistSq = max(dot(lightToward, lightToward), colorRadius.w * colorRadius.w);

          float reach = colorRadius.w * colorRadius.w * posIntensity.w * max(colorRadius.x, max(colorRadius.y, colorRadius.z)) * 1000.0;
          if (lightDistSq > reach) continue;
          float window = 1.0 - (lightDistSq / reach) * (lightDistSq / reach);
          window *= window;

          // A rect lights from its front, and a double sided glowing mesh lights from its back as it does from its
          // front.
          float3 rectX = float3(0.0), rectY = float3(0.0);
          float4 shape = float4(0.0);
          if (tube.w < 0.0) {
            rectX = tube.xyz;
            rectY = lightData.read(uint2(4, i)).xyz;
            shape = lightData.read(uint2(5, i));
            if (dot(cross(rectX, rectY), lightToward) <= 0.0) {
              if (shape.z < 0.5) continue;
              rectX = -rectX;
            }
          }

          float shade = i < int(u.u_shadowedPointLightCount) ? shadows[i >> 2][i & 3] : 1.0;

          // A light under the water, or one adding nothing here, skips the caustic search.
          bool aboveWater = (u.u_zUp > 0.5 ? posIntensity.z : posIntensity.y) > u.u_water.x;
          float water = 1.0;
          if (aboveWater && posIntensity.w * window * shade > 0.0) {
            water = underWater(ocean, worldPos, normalize(worldPos - posIntensity.xyz), waterShortest, -1.0, u);
          }
          float3 shaping = lightShaping(lightData, i, normalize(worldPos - posIntensity.xyz));
          float3 shadowed = lightShadowed(lightData, i, shade);

          // Outside its cone, fully blocked or under dark water, a light adds nothing, so its integrals are skipped.
          if (all(shaping * shadowed == 0.0) || water * window * posIntensity.w == 0.0) continue;

          float4 lit = lobeLight(base, i, worldPos, V, lightToward, lightDistSq, colorRadius, lobes, tube, rectX, rectY, shape,
                                 hiddenThroughGlass, lightData);
          if (lit.w > 0.0) baseColor += lit.rgb * colorRadius.xyz * shaping * posIntensity.w * window * water * shadowed;
          for (int k = 0; surface.hasExtra && k < 2; ++k) {
            if (all(surface.extra[k].f90 <= 0.0) && all(surface.extra[k].f0 <= 0.0)) continue;
            float4 more = lobeLight(extra[k], i, worldPos, V, lightToward, lightDistSq, colorRadius, lobes, tube, rectX, rectY,
                                    shape, hiddenThroughGlass, lightData);
            if (more.w > 0.0) baseColor += more.rgb * colorRadius.xyz * shaping * posIntensity.w * window * water * shadowed;
          }
          if (coated) {
            float4 coatLit = lobeLight(coat, i, worldPos, V, lightToward, lightDistSq, colorRadius, lobes, tube, rectX, rectY,
                                       shape, hiddenThroughGlass, lightData);
            if (coatLit.w > 0.0) coatColor += coatLit.rgb * colorRadius.xyz * shaping * posIntensity.w * window * water * shadowed;
          }
        }
      }

      // The sun's highlight off one lobe, before its color. The closest point of its disk to the reflection stands in for
      // it.
      float3 sunHighlight(float3 N, float3 V, float3 L, float NoV, float tanSigma, Reflectance reflects)
      {
        float3 R = reflect(-V, N);
        float3 toRay = dot(L, R) * R - L;
        float3 Ls = normalize(L + toRay * clamp(tanSigma / max(length(toRay), 1e-6), 0.0, 1.0));
        return roundHighlight(reflects, N, V, L, Ls, NoV, tanSigma);
      }

      // What a lobe reflects of the sky maps and the probes, before how strongly it reflects.
      float3 reflectedEvenly(float3 worldPos, float3 N, float3 V, float blur, texturecube<float> sky, sampler skySmp,
                             texture2d<float> probe, sampler probeSmp, texture2d<float> probeInfo, constant Uniforms& u)
      {
        float roughness = blur * blur;
        float3 toward = mix(reflect(-V, N), N, roughness * roughness);
        float3 around = sky.sample(skySmp, toSkySpace(toward, u.u_zUp), level(clamp(5.0 * blur, 0.0, 5.0))).rgb
                      * u.u_iblTint.rgb * u.u_iblEnabled;
        return probeSphereRadiance(worldPos, toward, blur, around, probe, probeSmp, probeInfo, u);
      }

      float3 reflectedAround(float3 worldPos, float3 N, float3 V, Reflectance reflects, float jitter, texturecube<float> sky,
                             sampler skySmp, texture2d<float> probe, sampler probeSmp, texture2d<float> probeInfo,
                             constant Uniforms& u)
      {
        if (reflects.anisotropy == 0.0) {
          return reflectedEvenly(worldPos, N, V, blurOf(reflects), sky, skySmp, probe, probeSmp, probeInfo, u);
        }

        float3 sum = float3(0.0);
        for (int k = 0; k < \#(Self.strands); ++k) {
          float3 leaned;
          Reflectance thin = strand(reflects, N, k, jitter, leaned);
          sum += reflectedEvenly(worldPos, leaned, V, blurOf(thin), sky, skySmp, probe, probeSmp, probeInfo, u);
        }
        return sum / float(\#(Self.strands));
      }

      //@main
      {
        uint2 gbufferPixel = uint2(gl_FragCoord.xy);
        float4 normalSample = u_normal_texture.read(gbufferPixel);
        float3 normalEye = normalSample.xyz;
        float3 posEye = u_position_texture.read(gbufferPixel).xyz;
        float3 diffuse = u_diffuse_texture.read(gbufferPixel).xyz;
        float2 materialSample = u_material_texture.read(gbufferPixel).rg;

        float3x3 invView = float3x3(
          float3(u_view[0][0], u_view[1][0], u_view[2][0]),
          float3(u_view[0][1], u_view[1][1], u_view[2][1]),
          float3(u_view[0][2], u_view[1][2], u_view[2][2])
        );

        float3 worldPos = invView * (posEye - float3(u_view[3][0], u_view[3][1], u_view[3][2]));

        if (normalSample.a < 0.5) {
          if (u_iblEnabled > 0.0) {
            float3 rayEye = eyeRay(var.texCoord * 2.0 - 1.0, u_invProj);
            float3 worldDir = invView * rayEye;
            float3 sky = texture(u_envCube_texture, toSkySpace(worldDir, u_zUp)).rgb * u_iblTint.rgb;
            if (u_viewShading.x > 0.5 && u_viewShading.z > 0.0) sky = textureLod(u_prefiltered_texture, toSkySpace(worldDir, u_zUp), u_viewShading.z).rgb * u_iblTint.rgb;
            else if (u_domeEnabled > 0.0) {
              float3x3 rot = float3x3(u_domeFromWorld[0].xyz, u_domeFromWorld[1].xyz, u_domeFromWorld[2].xyz);
              float3 d = normalize(rot * worldDir);
              float2 uv = float2((atan2(d.z, d.x) + 0.5 * PI) / (2.0 * PI), acos(clamp(d.y, -1.0, 1.0)) / PI);
              sky = mix(sky, textureLod(u_domeMap, float2(fract(uv.x), uv.y), 0.0).rgb * u_domeColor.rgb, u_domeEnabled);
            }

            // the clouds are drawn sharp over the clear sky, and the sun or moon shines through their gaps
            float through = 1.0;
            if (u_skyCloudLook.w > 0.5 && u_viewShading.x < 0.5 && u_domeEnabled <= 0.0) {
              float3 s = normalize(toSkySpace(worldDir, u_zUp));
              float3 cloudLight = u_skySunIrradiance.rgb * u_iblTint.rgb;
              float3 clear = texture(u_skyClear_texture, s).rgb * u_iblTint.rgb;
              float3 overhead = texture(u_skyClear_texture, normalize(float3(0.15, 1.0, 0.1))).rgb * u_iblTint.rgb;
              clear = skyOvercast(clear, cloudLight, u_skyClouds);
              overhead = skyOvercast(overhead, cloudLight, u_skyClouds);
              float spread = pixelSizeAt(1.0, u_proj, float(u_normal_texture.get_height()));
              float4 clouds = skyClouds(s, toSkySpace(normalize(u_skySunDirection.xyz), u_zUp), cloudLight, overhead,
                                        spread, u_skyClouds, u_skyCloudLook, u_skyCloudGlow, u_skyCloudDetail);
              sky = clear * clouds.a + clouds.rgb;
              through = clouds.a;
            }

            // Parallel view rays see no disk, since all of them would hit it at once.
            if (u_skyDisk.w > 0.5 && u_viewShading.x < 0.5 && !isOrthographic(u_proj)) {
              float pixel = pixelSizeAt(1.0, u_proj, float(u_normal_texture.get_height()));
              sky += u_skyDisk.rgb * skyDisk(worldDir, normalize(u_skySunDirection.xyz), u_skySunDirection.w, pixel, toSkySpace(worldDir, u_zUp).y)
                   * through;
            }
            if (u_lightning.w > 0.5 && u_viewShading.x < 0.5 && !isOrthographic(u_proj)) {
              float pixel = pixelSizeAt(1.0, u_proj, float(u_normal_texture.get_height()));
              sky += skyLightning(normalize(toSkySpace(worldDir, u_zUp)), toSkySpace(normalize(u_lightningDirection.xyz), u_zUp),
                                  u_lightning, u_lightningDirection.w, 1.0 - through, pixel);
            }
            sky *= u_domeBackground;
            if (u_viewShading.x > 0.5) sky = mix(float3(u_viewShading.y), sky, u_viewShading.w);
            float4 fog = volumeFog(gl_FragCoord.xy, u_volumeRange.y,
                                   u_volumeIntegrated_texture, u_volumeIntegrated_texture_smp, _u);
            o_final_texture = float4(sky * fog.a + fog.rgb, 1.0);
          } else {
            o_final_texture = float4(diffuse, 1.0);
          }
        } else {
          float3 N = normalize(invView * normalEye);
          float3 V = invView * towardEye(posEye, u_proj);
          float NoV = max(dot(N, V), 1e-4);

          float perceptualRoughness = saturate(max(materialSample.r, 0.045));
          float roughness = perceptualRoughness * perceptualRoughness;
          float metallic = saturate(materialSample.g);
          float3 baseColor = diffuse;

          // What the surface reflects when facing the eye, from its index of refraction or its specular color.
          float4 specularSample = u_specular_texture.read(gbufferPixel);
          float3 specular = specularSample.rgb;

          // A coated surface keeps its coat's roughness in the gbuffer and its base's roughness in the code, since the
          // coat draws over the base.
          float coatCode = floor(specularSample.a * 255.0 + 0.5);
          bool cloth = coatCode >= 243.0;
          bool coated = coatCode >= 8.0 && coatCode < 243.0;
          float coatPerceptual = perceptualRoughness;
          float3 coatN = N;
          if (coated) {
            bool flaky = coatCode >= 128.0;
            perceptualRoughness = saturate(max((coatCode - (flaky ? 136.0 : 16.0)) / 104.0, 0.045));
            roughness = perceptualRoughness * perceptualRoughness;
            if (flaky) {
              N = flakeNormal(worldPos, N, pixelSizeAt(-posEye.z, u_proj, float(u_position_texture.get_height())));
              NoV = max(dot(N, V), 1e-4);
            }
          }
          float3 f0 = mix(specular, baseColor, metallic);
          float3 diffuseColor = baseColor * (1.0 - metallic);

          // A thin film colors the dielectric lobe it lies on, which is the coat's on a coated surface and the base's
          // otherwise.
          float3 coatF0 = float3(0.04);
          int filmRow = int(normalSample.a - 0.5);
          float3 grain = invView * grainDirection(normalize(normalEye), u_position_texture.read(gbufferPixel).w);
          SurfaceLobes surface = surfaceLobes(filmRow, NoV, u_filmTable, grain);
          if (surface.hair.on) {
            // the hair grows along the v of its uvs, and its map tints every path that goes through it
            surface.hair.along = normalize(cross(N, grain));
            if (u_filmTable.read(uint2(filmRow, 1)).w > 5.5) {
              surface.hair.inside *= baseColor;
              surface.hair.through *= baseColor;
            }
            diffuseColor *= u_filmTable.read(uint2(filmRow, 9)).w;
          }
          bool hasFilm = filmRow > 0 && !cloth && !surface.on;
          if (hasFilm) {
            float4 film = u_filmTable.read(uint2(filmRow, 0));
            if (coated) {
              coatF0 = filmFacing(max(dot(coatN, V), 1e-4), film, coatF0);
            } else {
              f0 = filmFacing(NoV, film, f0);
            }
          }

          Reflectance baseReflects = dielectric(f0, perceptualRoughness);
          Reflectance coatReflects = dielectric(coatF0, coatPerceptual);
          if (surface.on) {
            float4 edge = u_filmTable.read(uint2(filmRow, 1));
            baseReflects.f90 = edge.rgb;
            baseReflects.shape = edge.w;

            float4 brushed = u_filmTable.read(uint2(filmRow, 10));
            baseReflects.grain = grain;
            baseReflects.anisotropy = brushed.x;
            baseReflects.beckmann = hasShortTails(brushed.w, 1);
            if (coated) {
              float4 coatFace = u_filmTable.read(uint2(filmRow, 7));
              coatReflects = { coatFace.rgb, u_filmTable.read(uint2(filmRow, 8)).rgb, coatFace.w, coatPerceptual,
                               grain, brushed.z, hasShortTails(brushed.w, 4) };
            }
          }

          float4 fuzz = (cloth || surface.on) && filmRow > 0 ? u_filmTable.read(uint2(filmRow, 0)) : float4(0.0);
          float fuzzSeen = 0.0;
          if (fuzz.w != 0.0) fuzzSeen = fuzzAlbedo(NoV, fuzz.w);

          // What the fibers of a sheen give back never reaches the weave under them. RenderMan's fuzz only adds.
          if (fuzz.w > 0.0) {
            float keep = 1.0 - max(fuzz.r, max(fuzz.g, fuzz.b)) * min(fuzzSeen, 1.0);
            f0 *= keep;
            baseReflects.f0 *= keep;
            baseReflects.f90 *= keep;
            diffuseColor *= keep;
          }

          float3 L = normalize(u_sunDirection.xyz);

          float2 noisePixel = gl_FragCoord.xy + 5.588238 * float(frameIndex % 64);
          float noise = fract(52.9829189 * fract(dot(noisePixel, float2(0.06711056, 0.00583715))));
          float noiseB = fract(52.9829189 * fract(dot(noisePixel.yx, float2(0.06711056, 0.00583715))));

          float3 color = float3(0.0);
          float3 sunLight = float3(0.0);
          float3 sunShadow = float3(1.0);

          // Seen through glass, a light hidden from refraction still lights this point, but a mirror here no longer
          // shows its image. A rough surface blurs that image into the light it gets anyway, so only the smooth lobes
          // lose it.
          bool hidesThroughGlass = u_throughGlass.x > 0.5 || u_throughGlass.y < 0.5 || u_throughGlass.z < 0.5;
          bool behindGlass = hidesThroughGlass && u_glass.z > 0.5 && u_glassFront_texture.read(gbufferPixel).w > 0.5;
          float mirror = behindGlass ? 1.0 - smoothstep(0.05, 0.35, perceptualRoughness) : 0.0;
          float coatMirror = behindGlass ? 1.0 - smoothstep(0.05, 0.35, coatPerceptual) : 0.0;
          float domeSeen = mix(1.0, u_throughGlass.y, mirror);
          float sunSeen = mix(1.0, u_throughGlass.z, mirror);
          float coatDomeSeen = mix(1.0, u_throughGlass.y, coatMirror);
          float coatSunSeen = mix(1.0, u_throughGlass.z, coatMirror);

          // Waves shorter than four pixels fade out of the caustics.
          float waterShortest = 4.0 * pixelSizeAt(-posEye.z, u_proj, float(u_position_texture.get_height())) * u_waterColor.w;
          WaterOcean ocean = { u_ocean0, u_ocean1, u_ocean2, u_waterOcean };

          float cosTheta = dot(N, L);
          float sinSigma = sin(u_sunDirection.w);
          float sinSigmaSqr = max(sinSigma * sinSigma, 1e-7);
          float sunIrradiance = sphereIrradiance(cosTheta, sinSigmaSqr) / (PI * sinSigmaSqr);

          // The caustics are read from each glass light's tile of the caustic atlas, through that light's view, the
          // same way its shadows are read.
          float3 sunCaustic = float3(0.0), localCaustic = float3(0.0);
          bool wantSunCaustic = u_glass.x > 0.5 && sunIrradiance > 0.0;
          if (wantSunCaustic) {
            sunCaustic = glassCaustic(worldPos, N, \#(GlassAtlas.sunTile), noise, u_glassLights, u_glassCaustic_texture, u_glassCausticDepth_texture);
          }
          if (u_glass.y > 0.5) {
            uint causticTiles = uint(u_glass.w);
            for (int slot = 0; slot < \#(GlassAtlas.localLights); ++slot) {
              int tile = \#(GlassAtlas.localTile(slot: 0)) + slot;
              if (((causticTiles >> uint(tile)) & 1u) == 0u) continue;
              localCaustic += glassCaustic(worldPos, N, tile, noise, u_glassLights, u_glassCaustic_texture, u_glassCausticDepth_texture);
            }
          }
          float3 coatSun = float3(0.0);
          if (sunIrradiance > 0.0 || surface.hair.on) {
            float NoL = max(cosTheta, 0.0);
            float tanSigma = tan(u_sunDirection.w);
            float3 Fr = sunHighlight(N, V, L, NoV, tanSigma, baseReflects);
            for (int k = 0; surface.hasExtra && k < 2; ++k) Fr += sunHighlight(N, V, L, NoV, tanSigma, surface.extra[k]);

            float3 kD = float3(1.0) - surface.dims * F_Schlick(baseReflects.f0, baseReflects.f90, baseReflects.shape,
                                                               max(dot(L, normalize(V + L)), 0.0));
            float3 Fd = (kD * diffuseColor / PI) * sunIrradiance * diffuseShape(N, V, L, NoV, surface.diffuse);
            if (fuzz.w != 0.0) Fd += fuzz.rgb * (fuzzLobe(N, V, L, NoV, sinSigmaSqr, fuzz.w) * sunIrradiance);
            if (surface.hair.on) Fd += hairLobe(surface.hair, N, V, L, sinSigmaSqr);

            float shadow = u_sunShadowSoft_texture.read(gbufferPixel).r;

            // the clouds of the default sky throw their own shadows over the stage
            shadow *= skyCloudShadow(toSkySpace(worldPos, u_zUp) * u_skyCloudScale, toSkySpace(L, u_zUp), u_skyClouds, u_skyCloudLook);

            float3 sunColor = u_sunIrradiance.rgb;
            if (resolveAtmosphere && u_atmosphere.x > 0.5) {
              Atmosphere atm = makeAtmosphere(u_atmosphere, u_atmosRayleigh, u_atmosMie, u_atmosMieExtra, u_atmosOzone, u_atmosGround);
              float3 p = u_atmosCamera.xyz + invView * posEye * u_atmosFrame.x;
              float r = length(p);
              AtmosphereSurface surface;
              surface.planetFromWorld = float3x3(u_atmosPlanetFromWorld[0].xyz, u_atmosPlanetFromWorld[1].xyz, u_atmosPlanetFromWorld[2].xyz);
              surface.zUp = u_zUp;
              surface.planet = makePlanet(u_planet, u_planetTerrain, u_planetOcean, u_planetClouds, u_planetCity, u_planetCloudShape, u_planetPaletteA, u_planetPaletteB, u_planetLook, u_planetStyle);
              sunColor = u_atmosSun.rgb * atmosphereSunTransmittance(atm, r, dot(p, L) / r,
                                                                     u_atmosTransmittance_texture, u_atmosTransmittance_texture_smp)
                       * atmosphereCloudShadow(atm, surface, p, L, u_planetCloudMap_texture, u_planetCloudMap_texture_smp);
            }

            // The shadow already holds what glass between here and the sun takes away, and the caustics bring some of
            // it back.
            float3 lit = float3(shadow);

            // The sun reaches points under the water through the waves. The search is skipped in full shadow.
            if (shadow > 0.0) {
              // The caustics that the sun's rays splatted onto the sea floor, relative to what calm water would bring.
              float splat = -1.0;
              if (resolveWater && u_waterWaves.y > 0.5) {
                float4 w = u_waterCaustic_texture.read(gbufferPixel);
                splat = w.g > 0.05 ? min(w.r / min(w.g, 1.0), 50.0) : -2.0;
              }
              lit *= underWater(ocean, worldPos, -L, waterShortest, splat, _u);
            }

            // The glass caustics already include the water the light came through.
            lit += sunCaustic;
            color += (Fd + Fr * sunSeen) * sunColor * lit;
            sunLight = sunColor;
            sunShadow = lit;

            // The coat's own highlight comes off its smooth face, and the flakes under it catch the light separately.
            if (coated) {
              coatSun = sunHighlight(coatN, V, L, max(dot(coatN, V), 1e-4), tanSigma, coatReflects) * sunColor * lit * coatSunSeen;
            }
          }

          float4x4 pointShadows = pointShadowUpsample(gbufferPixel, posEye, normalEye, u_pointShadow0_texture,
                                                      u_pointShadow1_texture, u_pointShadow2_texture,
                                                      u_pointShadow3_texture, u_pointShadowGuide_texture, _u);
          // The coat's highlights from every local light come with the base's, as a clear dielectric over whatever the
          // base reflects.
          float3 pointLit = float3(0.0);
          float3 coatPoint = float3(0.0);
          pointLightRadiance(worldPos, N, coatN, V, NoV, max(dot(coatN, V), 1e-4), baseReflects, coatReflects,
                             diffuseColor, surface, fuzz, coated, waterShortest, ocean, pointShadows, 1.0 - mirror, 1.0 - coatMirror,
                             u_pointLightData, tileLights(gbufferPixel, _u), u_lightTiles, u_ltcMatrix, u_ltcMatrix_smp,
                             u_ltcAmplitude, u_ltcAmplitude_smp, _u, pointLit, coatPoint);

          // The sun also comes back up off the water, gathered by the waves into the caustics splatted here.
          if (resolveWater && u_waterWaves.y > 0.5) {
            float bounced = offWater(worldPos, N, -L, _u);
            float4 w = u_waterCaustic_texture.read(gbufferPixel);
            if (bounced > 0.0 && w.g > 0.05) {
              pointLit += (1.0 - surface.dims * f0) * diffuseColor / PI * u_sunIrradiance.rgb * bounced * min(w.r / min(w.g, 1.0), 50.0);
            }
          }
          color += pointLit;

          // Every local light's caustics arrive added up as irradiance, and its glass shadow is already in its point
          // shadow.
          color += diffuseColor / PI * localCaustic;

          float2 dfgTexel = 0.5 / float2(u_dfg_texture.get_width(), u_dfg_texture.get_height());
          float3 dfg = texture(u_dfg_texture, clamp(float2(NoV, blurOf(baseReflects)), dfgTexel, 1.0 - dfgTexel)).rgb;
          float2 split = fresnelSplit(dfg.x + dfg.y, dfg.y, baseReflects.shape);
          float3 E = baseReflects.f0 * split.x + baseReflects.f90 * split.y;
          float3 energyCompensation = 1.0 + surface.dims * f0 * (1.0 / max(dfg.x + dfg.y, 1e-4) - 1.0);

          float3 prefilteredRadiance = reflectedAround(worldPos, N, V, baseReflects, noise, u_prefiltered_texture,
                                                       u_prefiltered_texture_smp, u_probe_sphere, u_probe_sphere_smp,
                                                       u_probe_info, _u) * domeSeen;

          float4 gi, bent, horizon;
          ssgiUpsample(gbufferPixel, posEye, normalEye, u_ssgiAccum_texture, u_ssgiBentAccum_texture, u_ssgiSpecAccum_texture,
                       u_ssgiDepth_texture, u_ssgiNormal_texture, _u, gi, bent, horizon);

          // The dome reaches under a car only past what the sky maps hold, which the half resolution scan never sees.
          float skyOpen = u_skyOpen_texture.read(gbufferPixel).r;
          gi.a = min(gi.a, skyOpen);
          float specularOcclusion = clamp(pow(NoV + gi.a, exp2(-16.0 * roughness - 1.0)) - 1.0 + gi.a, 0.0, 1.0);

          // Sample ambient light along the bent normal, which is the most open direction around the surface.
          float3 bentEye = bent.xyz;
          float3 bentN = dot(bentEye, bentEye) > 0.25 ? normalize(invView * bentEye) : N;
          float3 irradiance = texture(u_irradiance_texture, toSkySpace(bentN, u_zUp)).rgb * u_iblTint.rgb * u_iblEnabled;
          float3 skyIrradiance = irradiance;
          irradiance = probeVolumeIrradiance(worldPos, bentN, irradiance, u_probe_volume, _u);

          // Probes that are still baking hold none of the shade the scene casts on itself, so the sky maps stand in for
          // it until they land.
          if (u_probeStandIn > 0.0) irradiance = mix(irradiance, skyIrradiance * skyOpen, u_probeStandIn);

          // The clouds a strike lights up shine on whatever sees the sky, most of all from its own side.
          if (u_lightningSky.w > 0.5) {
            // The sky maps count the ground a wall or a ceiling faces as open, and none of a strike comes from there.
            float below = 0.5 - 0.5 * toSkySpace(N, u_zUp).y + 0.04;
            float cloudsSeen = saturate((skyOpen - below) / max(1.0 - below, 0.2));
            irradiance += u_lightningSky.rgb * (0.6 + 0.4 * dot(bentN, normalize(u_lightningDirection.xyz))) * cloudsSeen;
          }
          irradiance *= glassSkyLight(worldPos, N, u_glassOccluders, u_glassOccluderCount);
          float3 Fd = diffuseColor * irradiance * multiBounce(gi.a, diffuseColor) * (1.0 - surface.dims * E)
                    * diffuseShapeAround(NoV, surface.diffuse.x);

          // Trace screen space reflections with the coat roughness on a coated surface.
          float4 reflection = ssrUpsample(gbufferPixel, posEye, normalEye, coated ? coatPerceptual : perceptualRoughness,
                                          u_ssrAccum_texture, u_ssrGuide_texture, _u);
          float baseTrace = coated ? saturate(1.0 - (perceptualRoughness - coatPerceptual) / 0.15) : 1.0;
          float3 traced = mix(prefilteredRadiance * specularOcclusion, reflection.rgb, reflection.a * baseTrace);
          float horizonMix = u_horizonScan.y * saturate((perceptualRoughness - u_horizonScan.x) / 0.2);
          float3 Fr = E * energyCompensation
                    * mix(traced, horizon.rgb + prefilteredRadiance * horizon.a, horizonMix);

          color += Fd + Fr + diffuseColor * gi.rgb * (1.0 - surface.dims * E);
          color += fuzz.rgb * fuzzSeen * (irradiance * gi.a + gi.rgb);

          // Light from everywhere comes back off a hair in a wide highlight, and through it where the hair is thin,
          // which is at its outline.
          if (surface.hair.on) {
            Reflectance strand = dielectric(float3(0.04), 0.5);
            float3 around = reflectedAround(worldPos, N, V, strand, noise, u_prefiltered_texture, u_prefiltered_texture_smp,
                                            u_probe_sphere, u_probe_sphere_smp, u_probe_info, _u) * domeSeen;

            // The sky maps know nothing of a cave or a room, so only as much of them shows as the probes let in here.
            float letIn = saturate(dot(irradiance, float3(1.0)) / max(dot(skyIrradiance, float3(1.0)), 1e-5));
            color += hairAround(surface.hair) * (around * specularOcclusion * letIn + gi.rgb);

            float rim = (1.0 - NoV) * (1.0 - NoV);
            color += surface.hair.through * irradiance * (rim * rim * gi.a);
          }

          // The rough specular and the iridescence reflect the sky maps at their own roughness, and what the screen traced
          // wherever that comes close to the roughness it was traced at.
          for (int k = 0; surface.hasExtra && k < 2; ++k) {
            Reflectance more = surface.extra[k];
            float2 moreDfg = texture(u_dfg_texture, clamp(float2(NoV, blurOf(more)), dfgTexel, 1.0 - dfgTexel)).rg;
            float2 moreSplit = fresnelSplit(moreDfg.x + moreDfg.y, moreDfg.y, more.shape);
            float moreRough = more.perceptual * more.perceptual;
            float3 around = reflectedAround(worldPos, N, V, more, noise, u_prefiltered_texture, u_prefiltered_texture_smp,
                                            u_probe_sphere, u_probe_sphere_smp, u_probe_info, _u) * domeSeen;
            float open = clamp(pow(NoV + gi.a, exp2(-16.0 * moreRough - 1.0)) - 1.0 + gi.a, 0.0, 1.0);
            float alike = coated ? 0.0 : saturate(1.0 - abs(more.perceptual - perceptualRoughness) / 0.15);
            color += (more.f0 * moreSplit.x + more.f90 * moreSplit.y) * mix(around * open, reflection.rgb, reflection.a * alike);
          }

          // The coat reflects a dielectric's few percent of everything around it, and what it reflects never reaches
          // the base.
          if (coated) {
            float coatRough = coatPerceptual * coatPerceptual;
            float cNoV = max(dot(coatN, V), 1e-4);
            float3 cdfg = texture(u_dfg_texture, clamp(float2(cNoV, blurOf(coatReflects)), dfgTexel, 1.0 - dfgTexel)).rgb;
            float2 coatSplit = fresnelSplit(cdfg.x + cdfg.y, cdfg.y, coatReflects.shape);
            float3 coatE = coatReflects.f0 * coatSplit.x + coatReflects.f90 * coatSplit.y;

            // A film colors the coat at the angle it is seen from. Its fringes crowd where the paint turns away, and a
            // facing value would lose them.
            if (hasFilm) {
              float4 film = u_filmTable.read(uint2(filmRow, 0));
              float3 seen = filmReflectance(cNoV, film.x, film.y, float3(0.04)) * (cdfg.x + cdfg.y);
              coatE = mix(coatE, seen, smoothstep(0.0, 30.0, film.x));
            }
            float3 coatRadiance = reflectedAround(worldPos, coatN, V, coatReflects, noise, u_prefiltered_texture,
                                                  u_prefiltered_texture_smp, u_probe_sphere, u_probe_sphere_smp,
                                                  u_probe_info, _u) * coatDomeSeen;
            float coatOcclusion = clamp(pow(cNoV + gi.a, exp2(-16.0 * coatRough - 1.0)) - 1.0 + gi.a, 0.0, 1.0);
            float3 coatTraced = mix(coatRadiance * coatOcclusion, reflection.rgb, reflection.a);
            color = color * (1.0 - surface.coatDims * coatE) + coatE * coatTraced + coatSun + coatPoint;
          }

          // A gap between panels lets in only what reaches down it, and no shadow map or half resolution scan resolves
          // it.
          color *= creaseVisibility(int2(gbufferPixel), posEye, normalize(normalEye), noise, u_position_texture, u_normal_texture, _u);

          float primId = u_position_texture.read(gbufferPixel).w;
          float4 style0 = styleTexel(u_primStyle, primId, 0);
          float4 style1 = styleTexel(u_primStyle, primId, 1);
          float inside = styleInside(style1, style0.w, worldPos);
          float shadingModel = mix(max(style0.x - 1.0, 0.0), style0.x, inside);
          if (shadingModel < 4.999) {
            float NoLs = saturate(dot(N, L));
            float shininess = clamp(2.0 / max(roughness * roughness, 1e-3) - 2.0, 4.0, 1024.0);
            float3 Hs = normalize(V + L);
            float3 highlight = sunLight * NoLs * pow(saturate(dot(N, Hs)), shininess) * (shininess + 8.0) / (8.0 * PI)
                             * mix(float3(0.3), baseColor, metallic);
            float3 lambert = baseColor / PI * sunLight * NoLs + baseColor * irradiance * 0.6 + pointLit;
            float3 radiosity = baseColor / PI * sunLight * NoLs * sunShadow + Fd + diffuseColor * gi.rgb * (1.0 - surface.dims * E)
                             + highlight * sunShadow + pointLit;
            float3 models[6] = { float3(0.0), lambert, lambert, lambert + highlight, radiosity, color };
            int lo = int(floor(shadingModel));
            color = mix(models[lo], models[min(lo + 1, 5)], shadingModel - float(lo));
          }
          if (style0.z > 0.5) color *= style1.w < 0.0 ? 0.0 : inside;

          color += float3(u_material_texture.read(gbufferPixel).ba, u_diffuse_texture.read(gbufferPixel).w);
          if (style1.w > 1e-3) {
            float4 style3 = styleTexel(u_primStyle, primId, 3);
            float ring = (distance(worldPos, style1.xyz) - style1.w) / max(style0.w, 1e-3);
            color += style3.rgb * style3.w * exp(-ring * ring) * step(shadingModel, 4.999);
          }

          if (resolveAtmosphere && u_atmosphere.x > 0.5) {
            float2 screenUv = gl_FragCoord.xy / float2(u_normal_texture.get_width(), u_normal_texture.get_height());
            float4 aerial = atmosphereAerial(u_atmosAerial_texture, u_atmosAerial_texture_smp, screenUv,
                                             length(posEye) * u_atmosFrame.x, u_atmosphere.w);
            color = color * aerial.a + aerial.rgb * u_atmosSun.rgb * u_atmosSun.w;
          }

          float4 fog = volumeFog(gl_FragCoord.xy, -posEye.z,
                                 u_volumeIntegrated_texture, u_volumeIntegrated_texture_smp, _u);
          color = color * fog.a + fog.rgb;

          o_final_texture = float4(finiteColor(color), 1.0);
        }
        if (u_viewShading.x > 1.5) {
          float3 n = normalize(normalEye);
          float studio = 0.25 + 0.6 * saturate(dot(n, normalize(float3(-0.35, 0.55, 0.75))))
                       + 0.25 * saturate(dot(n, normalize(float3(0.6, -0.15, 0.5))));
          float3 shade = u_viewShading.x > 2.5 ? float3(u_viewShading.z) : float3(0.8 * studio);
          o_final_texture = float4(normalSample.a < 0.5 ? float3(u_viewShading.y) : shade, 1.0);
        }
      }
      """#
  }
}
