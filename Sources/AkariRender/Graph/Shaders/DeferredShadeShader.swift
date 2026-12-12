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
  /// drawn by the `resolve` pass.
  struct DeferredShadeShader: FullscreenShader
  {
    /// the variant the resolve pass swaps to while the scene has no water and no planet, their code compiled out
    static let leanName = "deferred-shade-lean"

    /// leaves the water and atmosphere code out, which otherwise holds registers the rest of the shader needs
    var lean = false

    var name: String
    {
      lean ? Self.leanName : "deferred-shade"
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
      Uniforms.skyDisk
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
      Uniforms.horizonScan
      Samplers.probeVolume
      Samplers.probeSphere
      Samplers.probeInfo
      Samplers.filmTable
      Uniforms.probeGridMin
      Uniforms.probeGridMax
      Uniforms.probeGridSize
      Samplers.skyMap
      Samplers.skyViews
      Uniforms.skyMaps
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
      \#(ShaderLibrary.lightShapingGLSL)
      const float PI = 3.14159265358979;

      vec3 F_Schlick(vec3 f0, float VoH)
      {
        float f = pow(1.0 - VoH, 5.0);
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

      // interreflection returns some of the light occlusion removed, more so on bright surfaces.
      vec3 multiBounce(float visibility, vec3 albedo)
      {
        vec3 a = 2.0404 * albedo - 0.3324;
        vec3 b = -4.7951 * albedo + 0.6417;
        vec3 c = 2.7552 * albedo + 0.6903;
        return max(vec3(visibility), ((visibility * a + b) * visibility + c) * visibility);
      }

      // how much light gets into a gap between panels a few pixels wide, narrower than the half resolution scan can see
      float creaseVisibility(ivec2 pixel, vec3 posEye, vec3 normalEye, float noise)
      {
        if (u_ssgi.z < 0.5) return 1.0;
        ivec2 size = textureSize(u_position_texture, 0);
        float footprint = pixelSizeAt(-posEye.z, u_proj, float(size.y));
        float reach = 32.0 * footprint;
        float open = 1.0;
        float occluded = 0.0;
        for (int i = 0; i < 4; ++i) {
          float angle = (float(i) + noise) * (PI / 4.0);
          vec2 direction = vec2(cos(angle), sin(angle));
          for (int k = 0; k < 2; ++k) {
            ivec2 offset = ivec2(round(direction * (1.5 + 2.5 * float(k) + 2.0 * noise)));
            vec3 a = texelFetch(u_position_texture, clamp(pixel + offset, ivec2(0), size - 1), 0).xyz;
            vec3 b = texelFetch(u_position_texture, clamp(pixel - offset, ivec2(0), size - 1), 0).xyz;

            // the background holds no position, it reads as the eye itself, so it counts as infinitely far
            bool skyA = a.z >= 0.0;
            bool skyB = b.z >= 0.0;

            // treats a slit far taller than wide as a separate object in front so it does not get outlined
            float width = 2.0 * length(vec2(offset)) * footprint;

            // heights above the surface's own plane, so a floor sloping toward the eye beside an object is never a gap
            float heightA = dot(a - posEye, normalEye);
            float heightB = dot(b - posEye, normalEye);
            float depth = min(skyA ? -1e30 : heightA, skyB ? -1e30 : heightB);
            float far = max(skyA ? 1e30 : heightA, skyB ? 1e30 : heightB);
            float deep = max(depth, 0.0) * clamp(2.0 - far / (8.0 * width), 0.0, 1.0);
            float halfWidth = 0.5 * width;
            open = min(open, halfWidth / sqrt(halfWidth * halfWidth + deep * deep));

            // a panel edge rolling into the gap faces the panel across it, close by
            vec3 toA = a - posEye, toB = b - posEye;
            float la = length(toA), lb = length(toB);
            occluded += skyA ? 0.0 : clamp(dot(toA, normalEye) / max(la, 1e-6) - 0.15, 0.0, 1.0) * clamp(1.0 - la / reach, 0.0, 1.0);
            occluded += skyB ? 0.0 : clamp(dot(toB, normalEye) / max(lb, 1e-6) - 0.15, 0.0, 1.0) * clamp(1.0 - lb / reach, 0.0, 1.0);
          }
        }

        // half the samples land on the surface's own side, so a facing panel filling the rest shuts it
        return min(open, clamp(1.0 - occluded / 8.0, 0.0, 1.0));
      }

      // how much of the dome reaches a point, tested along each sky map's direction, the ground below left to the probes
      float skyVisibility(vec3 pos, vec3 nor, float noise)
      {
        if (u_skyMaps.w < 0.5) return 1.0;
        float tile = u_skyMaps.x;
        float texel = u_skyMaps.y;
        float depthPerWorld = u_skyMaps.z;
        vec3 p = pos + nor * (2.0 * texel);
        float blocked = 0.0;
        for (int i = 0; i < 16; ++i) {
          vec3 dir = texelFetch(u_skyViews, ivec2(4, i), 0).xyz;
          float facing = dot(nor, dir);
          if (facing < 0.05) continue;
          mat4 m = mat4(texelFetch(u_skyViews, ivec2(0, i), 0), texelFetch(u_skyViews, ivec2(1, i), 0),
                        texelFetch(u_skyViews, ivec2(2, i), 0), texelFetch(u_skyViews, ivec2(3, i), 0));
          vec4 c = m * vec4(p, 1.0);
          vec2 uv = c.xy * 0.5 + 0.5;
          if (any(lessThanEqual(uv, vec2(0.0))) || any(greaterThanEqual(uv, vec2(1.0)))) continue;
          vec2 origin = vec2(float(i % 4), float(i / 4)) * tile;
          vec2 center = uv * tile;
          float angle = noise * 6.2831853 + float(i) * 2.399963;

          // a tilted surface drifts toward the map across a wide footprint, so the bias grows with the reach
          float slope = min(sqrt(1.0 - facing * facing) / facing, 4.0) * texel * depthPerWorld;
          float bias = 2.0 * texel * depthPerWorld;

          // the nearer what blocks this direction, the narrower the soft edge it leaves between neighboring directions
          float found = 0.0, reach = 0.0;
          for (int k = 0; k < 4; ++k) {
            float a = angle + float(k) * 1.5707963;
            vec2 o = vec2(cos(a), sin(a)) * 12.0;
            ivec2 t = clamp(ivec2(center + o), ivec2(0), ivec2(tile) - 1);
            float z = texelFetch(u_skyMap, ivec2(origin) + t, 0).x;
            if (z > c.z + bias + 12.0 * slope) { found += 1.0; reach += z - c.z; }
          }
          ivec2 t0 = clamp(ivec2(center), ivec2(0), ivec2(tile) - 1);
          float z0 = texelFetch(u_skyMap, ivec2(origin) + t0, 0).x;
          if (z0 > c.z + bias) { found += 1.0; reach += z0 - c.z; }
          if (found == 0.0) continue;

          float radius = clamp(0.35 * reach / found / depthPerWorld / texel, 1.0, 16.0);
          float shade = 0.0;
          for (int k = 0; k < 8; ++k) {
            float r = sqrt((float(k) + 0.5) / 8.0) * radius;
            float a = angle + float(k) * 2.399963;
            ivec2 t = clamp(ivec2(center + vec2(cos(a), sin(a)) * r), ivec2(0), ivec2(tile) - 1);
            shade += texelFetch(u_skyMap, ivec2(origin) + t, 0).x > c.z + bias + r * slope ? 1.0 : 0.0;
          }
          blocked += shade / 8.0 * facing;
        }

        // the views facing straight up sum to half their count, a full cosine lobe
        return clamp(1.0 - blocked / 8.0, 0.0, 1.0);
      }

      vec3 finiteColor(vec3 c)
      {
        bvec3 bad = equal(floatBitsToUint(c) & 0x7F800000u, uvec3(0x7F800000u));
        return mix(clamp(c, 0.0, 65000.0), vec3(0.0), bad);
      }

      vec4 volumeBoundary(int b, vec2 f, vec2 grid, vec2 atlasSize)
      {
        if (b == 0) return vec4(0.0, 0.0, 0.0, 1.0);
        vec2 origin = vec2(float((b - 1) % 8), float((b - 1) / 8)) * grid;
        return texture(u_volumeIntegrated_texture, (origin + f) / atlasSize);
      }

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
        return sum * (1.0 / weight);
      }

      vec4 ssrUpsample(ivec2 pixel, vec3 posEye, vec3 normalEye, float roughness)
      {
        if (u_ssr.z < 0.5) return vec4(0.0);
        ivec2 halfSize = textureSize(u_ssrAccum_texture, 0);
        vec2 hc = (vec2(pixel) + 0.5) / u_halfScale.xy - 0.5;
        ivec2 base = ivec2(floor(hc));

        // a mirror keeps the plain bilinear footprint, a glossy lobe widens it so the leftover grain melts into the blur it already has
        float radius = mix(1.0, 2.0, clamp(roughness * 5.0, 0.0, 1.0));
        vec4 sum = vec4(0.0);
        float weight = 0.0;
        for (int i = 0; i < 16; ++i) {
          ivec2 o = ivec2(i & 3, i >> 2) - 1;
          ivec2 h = clamp(base + o, ivec2(0), halfSize - 1);
          vec4 guide = texelFetch(u_ssrGuide_texture, h, 0);
          vec2 d = abs(vec2(base + o) - hc) / radius;
          float tent = max(1.0 - d.x, 0.0) * max(1.0 - d.y, 0.0);

          // looser than an exact match so a pixel blends its texels rather than snapping to one in blocks
          float w = tent * exp(-abs(guide.w - posEye.z) / max(0.04 * abs(posEye.z), 1e-3))
                  * pow(max(dot(guide.xyz, normalEye), 0.0), 4.0);
          sum += texelFetch(u_ssrAccum_texture, h, 0) * w;
          weight += w;
        }
        if (weight < 1e-4 || sum.a < 1e-4) return vec4(0.0);
        return vec4(sum.rgb / sum.a, sum.a / weight * clamp(weight * 10.0, 0.0, 1.0));
      }

      // the lights that can reach this pixel's tile, sixteen to a channel, or every light while the tile lists aren't ready
      vec4 tileLights(ivec2 pixel)
      {
        if (u_lightTileInfo.x < 0.5) return vec4(65535.0);
        return texelFetch(u_lightTiles, pixel / int(u_lightTileInfo.y), 0);
      }

      // whether light i is in a tile's list
      bool lightInTile(vec4 tileMask, int i)
      {
        return (uint(tileMask[i >> 4]) & (1u << uint(i & 15))) != 0u;
      }

      vec3 pointLightRadiance(vec3 worldPos, vec3 N, vec3 V, float NoV,
                              float roughness, vec3 f0, vec3 diffuseColor, mat4 shadows, vec4 tileMask)
      {
        vec3 color = vec3(0.0);
        int count = int(min(u_pointLightCount, 64.0));
        for (int i = 0; i < count; ++i) {
          // a light that can't reach any pixel of this tile can't reach this one, so it is skipped before its texels are read
          if (!lightInTile(tileMask, i)) continue;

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
          if (u_iblEnabled > 0.5) {
            vec3 rayEye = eyeRay(var.texCoord * 2.0 - 1.0, u_invProj);
            vec3 worldDir = invView * rayEye;
            vec3 sky = texture(u_envCube_texture, toSkySpace(worldDir)).rgb * u_iblTint.rgb;
            if (u_viewShading.x > 0.5) sky = textureLod(u_prefiltered_texture, toSkySpace(worldDir), 3.0).rgb * u_iblTint.rgb;
            else if (u_domeEnabled > 0.0) {
              vec3 d = normalize(mat3(u_domeFromWorld) * worldDir);
              vec2 uv = vec2((atan(d.z, d.x) + 0.5 * PI) / (2.0 * PI), acos(clamp(d.y, -1.0, 1.0)) / PI);
              sky = mix(sky, textureLod(u_domeMap, vec2(fract(uv.x), uv.y), 0.0).rgb * u_domeColor.rgb, u_domeEnabled);
            }

            if (u_skyDisk.w > 0.5 && u_viewShading.x < 0.5 && !isOrthographic(u_proj)) {
              float pixel = pixelSizeAt(1.0, u_proj, float(textureSize(u_normal_texture, 0).y));
              sky += u_skyDisk.rgb * skyDisk(worldDir, normalize(u_sunDirection.xyz), u_sunDirection.w, pixel, toSkySpace(worldDir).y);
            }
            sky *= u_domeBackground;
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

        // what the surface reflects facing the eye, from its index of refraction or its specular color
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

          color += (Fd + Fr) * u_sunIrradiance.rgb * shadow;
        }

        color += pointLightRadiance(worldPos, N, V, NoV, roughness, f0, diffuseColor,
                                    pointShadowUpsample(gbufferPixel, posEye, normalEye), tileLights(gbufferPixel));

        vec2 dfgTexel = 0.5 / vec2(textureSize(u_dfg_texture, 0));
        vec3 dfg = texture(u_dfg_texture, clamp(vec2(NoV, perceptualRoughness), dfgTexel, 1.0 - dfgTexel)).rgb;
        vec3 E = f0 * dfg.x + dfg.y;
        vec3 energyCompensation = 1.0 + f0 * (1.0 / max(dfg.x + dfg.y, 1e-4) - 1.0);

        vec3 r = reflect(-V, N);
        r = mix(r, N, roughness * roughness);

        float lod = 5.0 * perceptualRoughness;
        lod = clamp(lod, 0.0, 5.0);

        vec3 prefilteredRadiance = textureLod(u_prefiltered_texture, toSkySpace(r), lod).rgb * u_iblTint.rgb;

        vec4 gi = ssgiUpsample(u_ssgiAccum_texture, gbufferPixel, posEye, normalEye);

        // the dome reaches under a car only past what the sky maps hold, which the half resolution scan never sees
        gi.a = min(gi.a, skyVisibility(worldPos, N, noise));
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

        // a gap between panels lets in only what reaches down it, no shadow map or half resolution scan resolves it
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
      constexpr constant bool resolveWater = \(!lean);
      constexpr constant bool resolveAtmosphere = \(!lean);

      """ + Self.fragmentBodyMSL
    }

    static let fragmentBodyMSL = #"""
      \#(ShaderLibrary.cameraMSL)
      \#(ShaderLibrary.lightShapingMSL)
      \#(ShaderLibrary.waterMSL)
      \#(ShaderLibrary.glassCausticMSL)
      \#(ShaderLibrary.atmosphereMSL)
      \#(ShaderLibrary.styleMSL)
      \#(ShaderLibrary.skyDiskMSL)
      constexpr constant float PI = 3.14159265358979;

      float3 F_Schlick(float3 f0, float VoH)
      {
        float f = pow(1.0 - VoH, 5.0);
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

      // the share of the sky light reaching a point past the glass, each glass counts as a tinted sphere
      float3 glassSkyLight(float3 pos, float3 nor, texture2d<float> occluders, float count)
      {
        float3 lit = float3(1.0);
        for (int i = 0; i < int(min(count, 32.0)); ++i) {
          float4 sphere = occluders.read(uint2(0, i));
          float3 through = occluders.read(uint2(1, i)).rgb;
          float3 toward = sphere.xyz - pos;
          float l = length(toward);
          if (l <= sphere.w) continue;

          // the cosine weighted share of the hemisphere the sphere covers above the horizon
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

      // interreflection returns some of the light occlusion removed, more so on bright surfaces.
      float3 multiBounce(float visibility, float3 albedo)
      {
        float3 a = 2.0404 * albedo - 0.3324;
        float3 b = -4.7951 * albedo + 0.6417;
        float3 c = 2.7552 * albedo + 0.6903;
        return max(float3(visibility), ((visibility * a + b) * visibility + c) * visibility);
      }

      // how much light gets into a gap between panels a few pixels wide, narrower than the half resolution scan can see
      float creaseVisibility(int2 pixel, float3 posEye, float3 normalEye, float noise, texture2d<float> positions,
                             constant Uniforms& u)
      {
        if (u.u_ssgi.z < 0.5) return 1.0;
        int2 size = int2(positions.get_width(), positions.get_height());
        float footprint = pixelSizeAt(-posEye.z, u.u_proj, float(size.y));
        float reach = 32.0 * footprint;
        float open = 1.0;
        float occluded = 0.0;
        for (int i = 0; i < 4; ++i) {
          float angle = (float(i) + noise) * (PI / 4.0);
          float2 direction = float2(cos(angle), sin(angle));
          for (int k = 0; k < 2; ++k) {
            int2 offset = int2(round(direction * (1.5 + 2.5 * float(k) + 2.0 * noise)));
            float3 a = positions.read(uint2(clamp(pixel + offset, int2(0), size - 1))).xyz;
            float3 b = positions.read(uint2(clamp(pixel - offset, int2(0), size - 1))).xyz;

            // the background holds no position, it reads as the eye itself, so it counts as infinitely far
            bool skyA = a.z >= 0.0;
            bool skyB = b.z >= 0.0;

            // treats a slit far taller than wide as a separate object in front so it does not get outlined
            float width = 2.0 * length(float2(offset)) * footprint;

            // heights above the surface's own plane, so a floor sloping toward the eye beside an object is never a gap
            float heightA = dot(a - posEye, normalEye);
            float heightB = dot(b - posEye, normalEye);
            float depth = min(skyA ? -1e30 : heightA, skyB ? -1e30 : heightB);
            float far = max(skyA ? 1e30 : heightA, skyB ? 1e30 : heightB);
            float deep = max(depth, 0.0) * saturate(2.0 - far / (8.0 * width));
            float halfWidth = 0.5 * width;
            open = min(open, halfWidth / sqrt(halfWidth * halfWidth + deep * deep));

            // a panel edge rolling into the gap faces the panel across it, close by
            float3 toA = a - posEye, toB = b - posEye;
            float la = length(toA), lb = length(toB);
            occluded += skyA ? 0.0 : saturate(dot(toA, normalEye) / max(la, 1e-6) - 0.15) * saturate(1.0 - la / reach);
            occluded += skyB ? 0.0 : saturate(dot(toB, normalEye) / max(lb, 1e-6) - 0.15) * saturate(1.0 - lb / reach);
          }
        }

        // half the samples land on the surface's own side, so a facing panel filling the rest shuts it
        return min(open, saturate(1.0 - occluded / 8.0));
      }

      \#(ShaderLibrary.skyVisibilityMSL)

      float3 finiteColor(float3 c)
      {
        bool3 bad = (as_type<uint3>(c) & 0x7F800000u) == 0x7F800000u;
        return select(clamp(c, 0.0, 65000.0), float3(0.0), bad);
      }

      float4 volumeBoundary(int b, float2 f, float2 grid, float2 atlasSize,
                            texture2d<float> integrated, sampler integratedSmp)
      {
        if (b == 0) return float4(0.0, 0.0, 0.0, 1.0);
        float2 origin = float2(float((b - 1) % 8), float((b - 1) / 8)) * grid;
        return integrated.sample(integratedSmp, (origin + f) / atlasSize);
      }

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

      // the half resolution gi, bent normal and horizon light brought up to this pixel, one set of depth and normal weights for all three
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
        return sum * (1.0 / weight);
      }

      float4 ssrUpsample(uint2 pixel, float3 posEye, float3 normalEye, float roughness,
                         texture2d<float> radianceTex, texture2d<float> guideTex, constant Uniforms& u)
      {
        if (u.u_ssr.z < 0.5) return float4(0.0);
        int2 halfSize = int2(radianceTex.get_width(), radianceTex.get_height());
        float2 hc = (float2(pixel) + 0.5) / u.u_halfScale.xy - 0.5;
        int2 base = int2(floor(hc));

        // a mirror keeps the plain bilinear footprint, a glossy lobe widens it so the leftover grain melts into the blur it already has
        float radius = mix(1.0, 2.0, saturate(roughness * 5.0));
        float4 sum = float4(0.0);
        float weight = 0.0;
        for (int i = 0; i < 16; ++i) {
          int2 o = int2(i & 3, i >> 2) - 1;
          uint2 h = uint2(clamp(base + o, int2(0), halfSize - 1));
          float4 guide = guideTex.read(h);
          float2 d = abs(float2(base + o) - hc) / radius;
          float tent = max(1.0 - d.x, 0.0) * max(1.0 - d.y, 0.0);

          // looser than an exact match so a pixel blends its texels rather than snapping to one in blocks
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

      // returns the color of one interference order using the belcour and barla fit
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

      // returns how much a thin film over the base reflects using the belcour and barla airy sum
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

        // fades to the bare surface below thirty nanometers where a film stops showing color
        float3 bare = baseF0 + (1.0 - baseF0) * pow(1.0 - cosTheta, 5.0);
        return mix(bare, max(reflected, float3(0.0)), smoothstep(0.0, 30.0, thickness));
      }

      // turns the film reflectance at the view angle back into a facing reflectance for the schlick lobes
      float3 filmFacing(float NoV,
                        float4 film,
                        float3 baseF0)
      {
        float c = max(NoV, 0.25);
        float rise = pow(1.0 - c, 5.0);
        return saturate((filmReflectance(c, film.x, film.y, baseF0) - rise) / (1.0 - rise));
      }

      // only the authored spheres light surfaces, the ones fitted around glass come after them and are for the view through it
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

      // how much light reaches p through the water above it, gathered into caustics by the waves, 1 above the water
      // splat is the caustic already splatted here, -1 to search for it instead and -2 for none where the splat missed
      float underWater(WaterOcean ocean, float3 p, float3 travel, float shortest, float splat, constant Uniforms& u)
      {
        if (!resolveWater || u.u_water.y < 0.5) return 1.0;

        bool zUp = u.u_zUp > 0.5;
        float mpu = u.u_waterColor.w;
        float2 across = zUp ? p.xy : p.xz;
        float depth = (u.u_water.x - (zUp ? p.z : p.y)) * mpu;
        float2 along = float2(dot(across, u.u_waterTurn.xy), across.y * u.u_waterTurn.x - across.x * u.u_waterTurn.y);
        bool inside = all(along >= u.u_waterBounds.xy) && all(along <= u.u_waterBounds.zw);
        float3 down = zUp ? travel : float3(travel.x, travel.z, travel.y);
        if (!inside || depth <= 0.0 || down.z >= 0.0) return 1.0;
        // the splatted caustics fade out from 6 to 8 meters down, the sun's disc blurs them away by then
        if (splat >= 0.0) return waterThrough(down, u.u_water.z) * mix(splat, 1.0, saturate(depth * 0.5 - 3.0));
        if (splat < -1.5) return waterThrough(down, u.u_water.z);

        return waterLight(ocean, across * mpu, depth, down, u.u_water.z, u.u_waterWaves.x, shortest, u.u_waterWaves.w, u.u_waterWaves.z > 0.5);
      }

      /// returns the normal of the metal flake in the world cell under a coat
      float3 flakeNormal(float3 worldPos, float3 N, float footprint)
      {
        // real flakes are far under a pixel, cells of half a pixel or less average out over the jittered frames into a fine glitter
        float cell = exp2(floor(log2(max(footprint, 0.02)))) * 0.5;
        int3 c = int3(floor(worldPos / cell));
        uint h = uint(c.x) * 73856093u ^ uint(c.y) * 19349663u ^ uint(c.z) * 83492791u;
        h ^= h >> 16;
        h *= 0x7FEB352Du;
        h ^= h >> 15;
        h *= 0x846CA68Bu;
        h ^= h >> 16;
        float r0 = float(h & 0xFFFFu) / 65535.0;
        float r1 = float(h >> 16) / 65535.0;
        uint g = h * 747796405u + 2891336453u;
        g ^= g >> 16;
        if (float(g & 0xFFFFu) / 65535.0 > 0.75) return N;

        // the lean follows materialx's flake3d, a ggx spread of its roughness squared
        float3 T = normalize(abs(N.y) < 0.99 ? cross(N, float3(0.0, 1.0, 0.0)) : cross(N, float3(1.0, 0.0, 0.0)));
        float3 B = cross(N, T);
        float phi = 2.0 * PI * r0;
        float r = min(r1, 0.98);
        float tanTilt = 0.08 * sqrt(r / (1.0 - r));
        return normalize(N + (T * cos(phi) + B * sin(phi)) * tanTilt);
      }

      // one shading lobe the local lights land on, the base or the coat over it
      struct LightLobe {
        float3 N;
        float NoV;
        float roughness;
        float3 f0;
        float3 diffuseColor;
        float3 T1;
        float3x3 ltcInverse;
        float3 ltcGain;
        bool wantDiffuse;
        float hiddenMirror;
      };

      LightLobe lightLobe(float3 N, float3 V, float NoV, float roughness, float3 f0, float3 diffuseColor, float hiddenMirror,
                          texture2d<float> ltcMatrix, sampler ltcMatrixSmp,
                          texture2d<float> ltcAmplitude, sampler ltcAmplitudeSmp)
      {
        LightLobe lobe;
        lobe.N = N;
        lobe.NoV = NoV;
        lobe.roughness = roughness;
        lobe.f0 = f0;
        lobe.diffuseColor = diffuseColor;
        lobe.hiddenMirror = hiddenMirror;

        // heitz's linearly transformed cosine turning this roughness and view's ggx lobe into a clamped cosine, for area light highlights
        float2 ltcUv = float2(sqrt(roughness), sqrt(1.0 - NoV)) * (63.0 / 64.0) + 0.5 / 64.0;
        float4 ltcM = ltcMatrix.sample(ltcMatrixSmp, ltcUv);
        float2 ltcA = ltcAmplitude.sample(ltcAmplitudeSmp, ltcUv).xy;
        float3 T1 = V - N * dot(V, N);
        T1 = dot(T1, T1) > 1e-10 ? normalize(T1) : normalize(cross(N, abs(N.z) < 0.9 ? float3(0.0, 0.0, 1.0) : float3(1.0, 0.0, 0.0)));
        lobe.T1 = T1;
        lobe.ltcInverse = float3x3(float3(ltcM.x, 0.0, ltcM.y), float3(0.0, 1.0, 0.0), float3(ltcM.z, 0.0, ltcM.w))
                        * transpose(float3x3(T1, cross(N, T1), N));
        lobe.ltcGain = f0 * (ltcA.x - ltcA.y) + ltcA.y;

        // a coat or a metal has no diffuse color, its polygon integrals only need to know whether the light clears the horizon
        lobe.wantDiffuse = any(diffuseColor > 0.0);
        return lobe;
      }

      // what one light gives one lobe before its color, shaping, falloff, water and shadow, w is 0 when it is below the horizon
      float4 lobeLight(LightLobe lobe, int i, float3 worldPos, float3 V, float3 lightToward, float lightDistSq,
                       float4 colorRadius, float2 lobes, float4 tube, float3 rectX, float3 rectY, float4 shape,
                       bool hiddenThroughGlass, texture2d<float> lightData)
      {
        float3 N = lobe.N;
        float NoV = lobe.NoV;
        float roughness = lobe.roughness;
        float3 f0 = lobe.f0;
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
          // picott's line integral over the part of the tube above the horizon, karis's closest point for the highlight.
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
          // lambert's exact polygon integral over the rect clipped to the horizon, the closest point to the reflection for the fresnel.
          float3 hx = rectX, hy = rectY;

          // the diffuse integral in the shading frame and the highlight's in the cosine's, both clipped to their horizon
          float3x3 shading = transpose(float3x3(T1, cross(N, T1), N));
          float sum = 0.0, specularSum = 0.0;
          float3 first = float3(0.0), last = float3(0.0), specularFirst = float3(0.0), specularLast = float3(0.0);
          bool started = false, specularStarted = false;
          if (tube.w < -1.5) {
            // a glowing mesh lights a point exactly as its outline does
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

          // without a diffuse color the irradiance only gates the highlight, a vertex above the horizon is all it needs
          irradiance = wantDiffuse ? 0.5 * abs(sum) : (started ? 1.0 : 0.0);
          areaSpecular = ltcGain * (0.5 * abs(specularSum) / PI);
          float3 nL = normalize(cross(hx, hy));
          facing = saturate(dot(nL, normalize(toLight)));
          float rn = dot(nL, R);
          float3 hit = rn > 1e-4 ? R * (dot(nL, toLight) / rn) - toLight : R - nL * rn;
          toLight += hx * clamp(dot(hit, hx) / max(dot(hx, hx), 1e-12), -1.0, 1.0)
                   + hy * clamp(dot(hit, hy) / max(dot(hy, hy), 1e-12), -1.0, 1.0);
          distSq = max(dot(toLight, toLight), 1e-8);
          radius = sqrt(4.0 * length(hx) * length(hy) / PI);
          sinSigmaSqr = min(radius * radius / distSq, 0.9999);
        } else {
          irradiance = sphereIrradiance(cosTheta, sinSigmaSqr);
        }
        if (irradiance <= 0.0) return float4(0.0);

        float3 centerToRay = dot(toLight, R) * R - toLight;
        float3 Ls = normalize(toLight + centerToRay
                              * clamp(radius / max(length(centerToRay), 1e-6), 0.0, 1.0));
        float NoLs = max(dot(N, Ls), 0.0);
        float widened = clamp(roughness + radius / (2.0 * sqrt(distSq)), 0.0, 1.0);
        float normalization = (roughness / widened) * (roughness / widened);
        float along = widened / (widened + length(tube.xyz) / sqrt(distSq));
        normalization *= 1.0 + lineEnergy * along * along;

        float3 H = normalize(V + Ls);
        float NoH = max(dot(N, H), 0.0);
        float LoH = max(dot(Ls, H), 0.0);
        float3 F = F_Schlick(f0, LoH);
        float3 kD = float3(1.0) - F;
        float3 Fd = (kD * diffuseColor / PI) * irradiance;

        // a rect or glowing mesh highlights with the exact ggx integral over its polygon, the rest with the closest point
        float3 Fr = areaSpecular;
        if (areaSpecular.x < 0.0) {
          float D = D_GGX(roughness, NoH);
          float Vis = V_SmithGGXCorrelatedFast(roughness, NoV, max(NoLs, 1e-4));
          Fr = D * Vis * F * (PI * sinSigmaSqr * NoLs * normalization * facing);
        }
        return float4(Fd * lobes.x + Fr * lobes.y * mirrorKeep, 1.0);
      }

      // the lights that can reach this pixel's tile, sixteen to a channel, or every light while the tile lists aren't ready
      float4 tileLights(uint2 pixel, texture2d<float> tiles, constant Uniforms& u)
      {
        if (u.u_lightTileInfo.x < 0.5) return float4(65535.0);
        return tiles.read(pixel / uint(u.u_lightTileInfo.y));
      }

      // whether light i is in a tile's list
      bool lightInTile(float4 tileMask, int i)
      {
        return (uint(tileMask[i >> 4]) & (1u << uint(i & 15))) != 0u;
      }

      // the light every local light puts on the base and on a coat over it
      // each light is shaped, shadowed and searched for under water first, one that brings nothing here is never integrated
      void pointLightRadiance(float3 worldPos, float3 baseN, float3 coatN, float3 V, float baseNoV, float coatNoV,
                              float baseRoughness, float coatRoughness, float3 baseF0, float3 coatF0, float3 baseDiffuse,
                              bool coated, float waterShortest, WaterOcean ocean, float4x4 shadows,
                              float baseHiddenMirror, float coatHiddenMirror, texture2d<float> lightData, float4 tileMask,
                              texture2d<float> ltcMatrix, sampler ltcMatrixSmp,
                              texture2d<float> ltcAmplitude, sampler ltcAmplitudeSmp, constant Uniforms& u,
                              thread float3 &baseColor, thread float3 &coatColor)
      {
        int count = int(min(u.u_pointLightCount, 64.0));
        LightLobe base = lightLobe(baseN, V, baseNoV, baseRoughness, baseF0, baseDiffuse, baseHiddenMirror,
                                   ltcMatrix, ltcMatrixSmp, ltcAmplitude, ltcAmplitudeSmp);
        LightLobe coat = base;
        if (coated) {
          coat = lightLobe(coatN, V, coatNoV, coatRoughness, coatF0, float3(0.0), coatHiddenMirror,
                           ltcMatrix, ltcMatrixSmp, ltcAmplitude, ltcAmplitudeSmp);
        }
        baseColor = float3(0.0);
        coatColor = float3(0.0);

        for (int i = 0; i < count; ++i) {
          // a light that can't reach any pixel of this tile can't reach this one, so it is skipped before its texels are read
          if (!lightInTile(tileMask, i)) continue;

          // through glass a light hidden from refraction still lights the surface, only the image of it a mirror shows is gone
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

          // a rect lights from its front, a double sided glowing mesh lights from its back as it does from its front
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

          // a light under the water or adding nothing here skips the caustic search
          bool aboveWater = (u.u_zUp > 0.5 ? posIntensity.z : posIntensity.y) > u.u_water.x;
          float water = 1.0;
          if (aboveWater && posIntensity.w * window * shade > 0.0) {
            water = underWater(ocean, worldPos, normalize(worldPos - posIntensity.xyz), waterShortest, -1.0, u);
          }
          float3 shaping = lightShaping(lightData, i, normalize(worldPos - posIntensity.xyz));
          float3 shadowed = lightShadowed(lightData, i, shade);

          // outside its cone, fully blocked or under dark water a light adds nothing, so its integrals are skipped
          if (all(shaping * shadowed == 0.0) || water * window * posIntensity.w == 0.0) continue;

          float4 lit = lobeLight(base, i, worldPos, V, lightToward, lightDistSq, colorRadius, lobes, tube, rectX, rectY, shape,
                                 hiddenThroughGlass, lightData);
          if (lit.w > 0.0) baseColor += lit.rgb * colorRadius.xyz * shaping * posIntensity.w * window * water * shadowed;
          if (coated) {
            float4 coatLit = lobeLight(coat, i, worldPos, V, lightToward, lightDistSq, colorRadius, lobes, tube, rectX, rectY,
                                       shape, hiddenThroughGlass, lightData);
            if (coatLit.w > 0.0) coatColor += coatLit.rgb * colorRadius.xyz * shaping * posIntensity.w * window * water * shadowed;
          }
        }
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
          if (u_iblEnabled > 0.5) {
            float3 rayEye = eyeRay(var.texCoord * 2.0 - 1.0, u_invProj);
            float3 worldDir = invView * rayEye;
            float3 sky = texture(u_envCube_texture, toSkySpace(worldDir, u_zUp)).rgb * u_iblTint.rgb;
            if (u_viewShading.x > 0.5) sky = textureLod(u_prefiltered_texture, toSkySpace(worldDir, u_zUp), 3.0).rgb * u_iblTint.rgb;
            else if (u_domeEnabled > 0.0) {
              float3x3 rot = float3x3(u_domeFromWorld[0].xyz, u_domeFromWorld[1].xyz, u_domeFromWorld[2].xyz);
              float3 d = normalize(rot * worldDir);
              float2 uv = float2((atan2(d.z, d.x) + 0.5 * PI) / (2.0 * PI), acos(clamp(d.y, -1.0, 1.0)) / PI);
              sky = mix(sky, textureLod(u_domeMap, float2(fract(uv.x), uv.y), 0.0).rgb * u_domeColor.rgb, u_domeEnabled);
            }

            // parallel view rays see no disk, all of them would hit it at once
            if (u_skyDisk.w > 0.5 && u_viewShading.x < 0.5 && !isOrthographic(u_proj)) {
              float pixel = pixelSizeAt(1.0, u_proj, float(u_normal_texture.get_height()));
              sky += u_skyDisk.rgb * skyDisk(worldDir, normalize(u_sunDirection.xyz), u_sunDirection.w, pixel, toSkySpace(worldDir, u_zUp).y);
            }
            sky *= u_domeBackground;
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

          // what the surface reflects facing the eye, from its index of refraction or its specular color
          float4 specularSample = u_specular_texture.read(gbufferPixel);
          float3 specular = specularSample.rgb;

          // a coated surface keeps its coat's roughness in the gbuffer and its base's in the code, the coat draws over the base
          float coatCode = floor(specularSample.a * 255.0 + 0.5);
          bool coated = coatCode >= 8.0;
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

          // a thin film colors the dielectric lobe it lies on, the coat's on a coated surface and the base's otherwise
          float3 coatF0 = float3(0.04);
          int filmRow = int(normalSample.a - 0.5);
          if (filmRow > 0) {
            float4 film = u_filmTable.read(uint2(filmRow, 0));
            if (coated) {
              coatF0 = filmFacing(max(dot(coatN, V), 1e-4), film, coatF0);
            } else {
              f0 = filmFacing(NoV, film, f0);
            }
          }

          float3 L = normalize(u_sunDirection.xyz);

          float2 noisePixel = gl_FragCoord.xy + 5.588238 * float(frameIndex % 64);
          float noise = fract(52.9829189 * fract(dot(noisePixel, float2(0.06711056, 0.00583715))));
          float noiseB = fract(52.9829189 * fract(dot(noisePixel.yx, float2(0.06711056, 0.00583715))));

          float3 color = float3(0.0);
          float3 sunLight = float3(0.0);
          float3 sunShadow = float3(1.0);

          // seen through glass a light hidden from refraction still lights this point, but a mirror here no longer shows its image
          // a rough surface blurs that image into the light it gets anyway, so only the smooth lobes lose it
          bool hidesThroughGlass = u_throughGlass.x > 0.5 || u_throughGlass.y < 0.5 || u_throughGlass.z < 0.5;
          bool behindGlass = hidesThroughGlass && u_glass.z > 0.5 && u_glassFront_texture.read(gbufferPixel).w > 0.5;
          float mirror = behindGlass ? 1.0 - smoothstep(0.05, 0.35, perceptualRoughness) : 0.0;
          float coatMirror = behindGlass ? 1.0 - smoothstep(0.05, 0.35, coatPerceptual) : 0.0;
          float domeSeen = mix(1.0, u_throughGlass.y, mirror);
          float sunSeen = mix(1.0, u_throughGlass.z, mirror);
          float coatDomeSeen = mix(1.0, u_throughGlass.y, coatMirror);
          float coatSunSeen = mix(1.0, u_throughGlass.z, coatMirror);

          // waves shorter than four pixels fade out of the caustics
          float waterShortest = 4.0 * pixelSizeAt(-posEye.z, u_proj, float(u_position_texture.get_height())) * u_waterColor.w;
          WaterOcean ocean = { u_ocean0, u_ocean1, u_ocean2, u_waterOcean };

          float cosTheta = dot(N, L);
          float sinSigma = sin(u_sunDirection.w);
          float sinSigmaSqr = max(sinSigma * sinSigma, 1e-7);
          float sunIrradiance = sphereIrradiance(cosTheta, sinSigmaSqr) / (PI * sinSigmaSqr);

          // the caustics are read from each glass light's tile of the caustic atlas, through that light's view, the same way its
          // shadows are read.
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
          if (sunIrradiance > 0.0) {
            float NoL = max(cosTheta, 0.0);
            float tanSigma = tan(u_sunDirection.w);
            float3 R = reflect(-V, N);
            float3 centerToRay = dot(L, R) * R - L;
            float3 Ls = normalize(L + centerToRay * clamp(tanSigma / max(length(centerToRay), 1e-6), 0.0, 1.0));
            float NoLs = max(dot(N, Ls), 0.0);
            float widened = clamp(roughness + 0.5 * tanSigma, 0.0, 1.0);
            float normalization = (roughness / widened) * (roughness / widened);

            float3 H = normalize(V + Ls);
            float NoH = max(dot(N, H), 0.0);
            float LoH = max(dot(Ls, H), 0.0);
            float D = D_GGX(roughness, NoH);

            float Vis = V_SmithGGXCorrelatedFast(roughness, NoV, max(NoLs, 1e-4));
            float3 F = F_Schlick(f0, LoH);

            float3 kD = float3(1.0) - F;
            float3 Fr = D * Vis * F * NoLs * normalization;
            float3 Fd = (kD * diffuseColor / PI) * sunIrradiance;

            float shadow = u_sunShadowSoft_texture.read(gbufferPixel).r;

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

            // the shadow already holds what glass between here and the sun takes away, and the caustics bring some back.
            float3 lit = float3(shadow);

            // the sun reaches points under the water through the waves, the search is skipped in full shadow
            if (shadow > 0.0) {
              // the caustics the sun's rays splatted onto the sea floor, over what calm water would bring
              float splat = -1.0;
              if (resolveWater && u_waterWaves.y > 0.5) {
                float4 w = u_waterCaustic_texture.read(gbufferPixel);
                splat = w.g > 0.05 ? min(w.r / min(w.g, 1.0), 50.0) : -2.0;
              }
              lit *= underWater(ocean, worldPos, -L, waterShortest, splat, _u);
            }

            // the glass caustics already include the water the light came through
            lit += sunCaustic;
            color += (Fd + Fr * sunSeen) * sunColor * lit;
            sunLight = sunColor;
            sunShadow = lit;

            // the coat's own highlight off its smooth face, the flakes under it catch the light separately
            if (coated) {
              float coatRough = coatPerceptual * coatPerceptual;
              float cNoV = max(dot(coatN, V), 1e-4);
              float3 cR = reflect(-V, coatN);
              float3 cToRay = dot(L, cR) * cR - L;
              float3 cLs = normalize(L + cToRay * clamp(tanSigma / max(length(cToRay), 1e-6), 0.0, 1.0));
              float cNoLs = max(dot(coatN, cLs), 0.0);
              float cWidened = clamp(coatRough + 0.5 * tanSigma, 0.0, 1.0);
              float cNormalization = (coatRough / cWidened) * (coatRough / cWidened);
              float3 cH = normalize(V + cLs);
              float cD = D_GGX(coatRough, max(dot(coatN, cH), 0.0));
              float cVis = V_SmithGGXCorrelatedFast(coatRough, cNoV, max(cNoLs, 1e-4));
              float3 cF = F_Schlick(coatF0, max(dot(cLs, cH), 0.0));
              coatSun = cD * cVis * cF * cNoLs * cNormalization * sunColor * lit * coatSunSeen;
            }
          }

          float4x4 pointShadows = pointShadowUpsample(gbufferPixel, posEye, normalEye, u_pointShadow0_texture,
                                                      u_pointShadow1_texture, u_pointShadow2_texture,
                                                      u_pointShadow3_texture, u_pointShadowGuide_texture, _u);
          // the coat's highlights from every local light come with the base's, a clear dielectric over whatever the base reflects
          float3 pointLit = float3(0.0);
          float3 coatPoint = float3(0.0);
          pointLightRadiance(worldPos, N, coatN, V, NoV, max(dot(coatN, V), 1e-4), roughness, coatPerceptual * coatPerceptual,
                             f0, coatF0, diffuseColor, coated, waterShortest, ocean, pointShadows, 1.0 - mirror, 1.0 - coatMirror,
                             u_pointLightData, tileLights(gbufferPixel, u_lightTiles, _u), u_ltcMatrix, u_ltcMatrix_smp,
                             u_ltcAmplitude, u_ltcAmplitude_smp, _u, pointLit, coatPoint);
          color += pointLit;

          // every local light's caustics arrive added up as irradiance, its glass shadow already in its point shadow.
          color += diffuseColor / PI * localCaustic;

          float2 dfgTexel = 0.5 / float2(u_dfg_texture.get_width(), u_dfg_texture.get_height());
          float3 dfg = texture(u_dfg_texture, clamp(float2(NoV, perceptualRoughness), dfgTexel, 1.0 - dfgTexel)).rgb;
          float3 E = f0 * dfg.x + dfg.y;
          float3 energyCompensation = 1.0 + f0 * (1.0 / max(dfg.x + dfg.y, 1e-4) - 1.0);

          float3 r = reflect(-V, N);
          r = mix(r, N, roughness * roughness);

          float lod = 5.0 * perceptualRoughness;
          lod = clamp(lod, 0.0, 5.0);

          float3 prefilteredRadiance = textureLod(u_prefiltered_texture, toSkySpace(r, u_zUp), lod).rgb * u_iblTint.rgb * u_iblEnabled;
          prefilteredRadiance = probeSphereRadiance(worldPos, r, perceptualRoughness, prefilteredRadiance,
                                                    u_probe_sphere, u_probe_sphere_smp, u_probe_info, _u) * domeSeen;

          float4 gi, bent, horizon;
          ssgiUpsample(gbufferPixel, posEye, normalEye, u_ssgiAccum_texture, u_ssgiBentAccum_texture, u_ssgiSpecAccum_texture,
                       u_ssgiDepth_texture, u_ssgiNormal_texture, _u, gi, bent, horizon);

          // the dome reaches under a car only past what the sky maps hold, which the half resolution scan never sees
          float skyOpen = skyVisibility(worldPos, N, noise, u_skyMap, u_skyViews, _u);
          gi.a = min(gi.a, skyOpen);
          float specularOcclusion = clamp(pow(NoV + gi.a, exp2(-16.0 * roughness - 1.0)) - 1.0 + gi.a, 0.0, 1.0);

          // sample ambient light along the bent normal, the most open direction around the surface.
          float3 bentEye = bent.xyz;
          float3 bentN = dot(bentEye, bentEye) > 0.25 ? normalize(invView * bentEye) : N;
          float3 irradiance = texture(u_irradiance_texture, toSkySpace(bentN, u_zUp)).rgb * u_iblTint.rgb * u_iblEnabled;
          float3 skyIrradiance = irradiance;
          irradiance = probeVolumeIrradiance(worldPos, bentN, irradiance, u_probe_volume, _u);

          // probes still baking hold none of the shade the scene casts on itself, the sky maps stand in for it until they land
          if (u_probeStandIn > 0.0) irradiance = mix(irradiance, skyIrradiance * skyOpen, u_probeStandIn);
          irradiance *= glassSkyLight(worldPos, N, u_glassOccluders, u_glassOccluderCount);
          float3 Fd = diffuseColor * irradiance * multiBounce(gi.a, diffuseColor) * (1.0 - E);

          // traces screen space reflections with the coat roughness on a coated surface
          float4 reflection = ssrUpsample(gbufferPixel, posEye, normalEye, coated ? coatPerceptual : perceptualRoughness,
                                          u_ssrAccum_texture, u_ssrGuide_texture, _u);
          float baseTrace = coated ? saturate(1.0 - (perceptualRoughness - coatPerceptual) / 0.15) : 1.0;
          float3 traced = mix(prefilteredRadiance * specularOcclusion, reflection.rgb, reflection.a * baseTrace);
          float horizonMix = u_horizonScan.y * saturate((perceptualRoughness - u_horizonScan.x) / 0.2);
          float3 Fr = E * energyCompensation
                    * mix(traced, horizon.rgb + prefilteredRadiance * horizon.a, horizonMix);

          color += Fd + Fr + diffuseColor * gi.rgb * (1.0 - E);

          // the coat reflects a dielectric's few percent of everything around, and what it reflects never reaches the base
          if (coated) {
            float coatRough = coatPerceptual * coatPerceptual;
            float cNoV = max(dot(coatN, V), 1e-4);
            float3 cdfg = texture(u_dfg_texture, clamp(float2(cNoV, coatPerceptual), dfgTexel, 1.0 - dfgTexel)).rgb;
            float3 coatE = coatF0 * cdfg.x + cdfg.y;

            // a film colors the coat at the angle it is seen from, its fringes crowd where the paint turns away and a facing value loses them
            if (filmRow > 0) {
              float4 film = u_filmTable.read(uint2(filmRow, 0));
              float3 seen = filmReflectance(cNoV, film.x, film.y, float3(0.04)) * (cdfg.x + cdfg.y);
              coatE = mix(coatE, seen, smoothstep(0.0, 30.0, film.x));
            }
            float3 cr = reflect(-V, coatN);
            cr = mix(cr, coatN, coatRough * coatRough);
            float3 coatRadiance = textureLod(u_prefiltered_texture, toSkySpace(cr, u_zUp), clamp(5.0 * coatPerceptual, 0.0, 5.0)).rgb
                                * u_iblTint.rgb * u_iblEnabled;
            coatRadiance = probeSphereRadiance(worldPos, cr, coatPerceptual, coatRadiance, u_probe_sphere, u_probe_sphere_smp,
                                               u_probe_info, _u) * coatDomeSeen;
            float coatOcclusion = clamp(pow(cNoV + gi.a, exp2(-16.0 * coatRough - 1.0)) - 1.0 + gi.a, 0.0, 1.0);
            float3 coatTraced = mix(coatRadiance * coatOcclusion, reflection.rgb, reflection.a);
            color = color * (1.0 - coatE) + coatE * coatTraced + coatSun + coatPoint;
          }

          // a gap between panels lets in only what reaches down it, no shadow map or half resolution scan resolves it
          color *= creaseVisibility(int2(gbufferPixel), posEye, normalize(normalEye), noise, u_position_texture, _u);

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
            float3 radiosity = baseColor / PI * sunLight * NoLs * sunShadow + Fd + diffuseColor * gi.rgb * (1.0 - E)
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
