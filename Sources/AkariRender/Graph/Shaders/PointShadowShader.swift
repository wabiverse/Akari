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
  /// The shader drawn by the `point shadows` pass.
  struct PointShadowShader: FullscreenShader
  {
    let name = "point-shadow"

    var uniforms: [Declaration]
    {
      Sampler(GBuffer.normal)
      Sampler(GBuffer.position)
      Samplers.shadowAtlas
      Samplers.shadowData
      Samplers.shadowPagetable
      Uniforms.view
      Uniforms.proj
      Uniforms.viewGrid
      Uniforms.punctualShadowEnabled
      Uniforms.halfScale
      Uniforms.pointLightCount
      Uniforms.shadowedPointLightCount
      Samplers.pointLightData
      Uniforms.frameIndex
      Uniforms.taa
      Sampler(GlassNearBuffer.glassNear)
      Sampler(GlassNearBuffer.glassNearNormal)
      Sampler(GlassTransmitBuffer.glassTransmit)
      Samplers.glassLights
    }

    let fragmentGLSL = #"""
      vec4 pointLightPosIntensity(int i)
      {
        return texelFetch(u_pointLightData, ivec2(0, i), 0);
      }

      vec4 pointLightColorRadius(int i)
      {
        return texelFetch(u_pointLightData, ivec2(1, i), 0);
      }

      int punctualFaceIndex(vec3 lL)
      {
        vec3 aP = abs(lL);
        if (aP.x > aP.y && aP.x > aP.z) return lL.x > 0.0 ? 1 : 2;
        if (aP.y > aP.x && aP.y > aP.z) return lL.y > 0.0 ? 3 : 4;
        return lL.z > 0.0 ? 5 : 0;
      }

      vec3 punctualFaceLocal(int face, vec3 lL)
      {
        if (face == 1) return vec3(-lL.y, lL.z, -lL.x);
        if (face == 2) return vec3(lL.y, lL.z, lL.x);
        if (face == 3) return vec3(lL.x, lL.z, -lL.y);
        if (face == 4) return vec3(-lL.x, lL.z, lL.y);
        if (face == 5) return vec3(lL.x, -lL.y, -lL.z);
        return lL;
      }

      int punctualTileOffset(ivec2 tile, int lod)
      {
        int base = 0, size = 32;
        for (int l = 0; l < lod; l++) { base += size * size; size >>= 1; }
        return base + tile.y * size + tile.x;
      }

      float punctualLinearDepth(float depth01, vec2 nearFar)
      {
        return nearFar.x * nearFar.y / (nearFar.y - depth01 * (nearFar.y - nearFar.x));
      }

      vec2 punctualTap(vec3 lT, int lightIdx, int lod, vec2 nearFar, float biasWorld,
                       inout int cacheKey, inout vec4 cacheSlot)
      {
        int face = punctualFaceIndex(lT);
        vec3 fT = punctualFaceLocal(face, lT);
        float z = max(abs(fT.z), 1e-6);
        float zb = max(z - biasWorld, nearFar.x);
        float tapDepth = nearFar.y * (zb - nearFar.x) / ((nearFar.y - nearFar.x) * zb);
        int tilesPerSide = 32 >> lod;
        vec2 tileFloat = clamp(fT.xy / z * 0.5 + 0.5, 0.0, 0.999999) * float(tilesPerSide);
        ivec2 tile = ivec2(tileFloat);

        int key = face * 2048 + punctualTileOffset(tile, lod);
        if (key != cacheKey) {
          cacheSlot = texelFetch(u_shadow_pagetable, ivec2(key - face * 2048, lightIdx * 6 + face), 0);
          cacheKey = key;
        }
        vec4 slot = cacheSlot;
        if (slot.z < 0.5) return vec2(-1.0, tapDepth);

        vec2 frac = tileFloat - vec2(tile);
        uint v = texelFetch(u_shadow_atlas, ivec3(int(slot.y) * 256 + int(frac.x * 256.0),
                                                  int(frac.y * 256.0), int(slot.x)), 0).r;
        return vec2(v == 0xFFFFFFFFu ? 1.0 : uintBitsToFloat(v), tapDepth);
      }

      float punctualShadow(int lightIdx, vec3 worldPos, vec3 N, vec3 lightPos, vec3 halfU, vec3 halfV, float NoL,
                           float noise, float lodBias, int tapCount, out float texelWorld)
      {
        texelWorld = 1e6;
        if (u_punctualShadowEnabled < 0.5) return 1.0;
        vec3 lL = worldPos - lightPos + texelFetch(u_shadow_data, ivec2(4, lightIdx * 6), 0).xyz;
        float distanceToLight = max(max(abs(lL.x), abs(lL.y)), abs(lL.z));
        if (distanceToLight < 1e-6) return 1.0;
        int face = punctualFaceIndex(lL);
        vec3 fL = punctualFaceLocal(face, lL);
        int tilemapIndex = lightIdx * 6 + face;
        float receiverZ = max(abs(fL.z), 1e-6);
        vec2 uvBase = clamp(fL.xy / receiverZ * 0.5 + 0.5, 0.0, 0.999999);
        vec2 nearFar = texelFetch(u_shadow_data, ivec2(5, tilemapIndex), 0).xy;

        // Every face draws at one level regardless of what the camera sees, and a page that is still streaming in falls
        // back to a coarser level.
        int start = min(\#(Akari.ShadowAtlas.punctualLevel) + int(lodBias), 5);
        int lod = -1;
        int tilesPerSide = 32;
        int cacheKey = -1;
        vec4 cacheSlot = vec4(0.0);
        for (int l = start; l <= 5; ++l) {
          tilesPerSide = 32 >> l;
          ivec2 tile = clamp(ivec2(uvBase * float(tilesPerSide)), ivec2(0), ivec2(tilesPerSide - 1));
          cacheKey = face * 2048 + punctualTileOffset(tile, l);
          cacheSlot = texelFetch(u_shadow_pagetable, ivec2(cacheKey - face * 2048, tilemapIndex), 0);
          if (cacheSlot.z > 0.5) { lod = l; break; }
        }
        if (lod < 0) return 1.0;

        float worldPerTile = 2.0 * receiverZ / float(tilesPerSide);
        texelWorld = worldPerTile / 256.0;
        float across = dot(N, lL);
        lL += N * texelWorld * 1.5;
        float tanTheta = sqrt(max(1.0 - NoL * NoL, 0.0)) / max(NoL, 0.05);
        float biasWorld = texelWorld * (1.0 + min(tanTheta, 4.0));

        // A point of the light looks past a blocker onto a spot of the light's own view that lies `spread` of the way out
        // toward it, where `spread` is how far the blocker is from the surface over how far it is from the light. So the
        // taps have the shape of the light, and a wide softbox softens sideways more than up and down.
        float wide = max(length(halfU), length(halfV));
        float least = min(2.5 * texelWorld / max(wide, 1e-4), worldPerTile / max(wide, 1e-4));
        float most = max(min((receiverZ - nearFar.x) / max(nearFar.x, 1e-4), worldPerTile / max(wide, 1e-4)), least);

        // A tap that slides along the surface toward the light comes nearer with it. It never goes deeper, since skin curves
        // away from the flat plane it would follow and would shade itself, and never nearer than what it looks for.
        float plane = min(dot(N, lL), -1e-5);

        // Every turn of the taps also starts them at its own distance from the middle, so 16 turns cover the light evenly.
        float ring = fract(noise * 9.888544);
        float spreadSum = 0.0;
        float blockers = 0.0;
        float nearest = 1e6;
        vec2 spiral;

        // A small light's first search reaches so far out that it can pass over a blocker right in front of it. When it saw
        // one but none that counts, it looks again only as far out as what it saw can reach.
        for (int search = 0; search < 2 && blockers <= 0.0; ++search) {
          float widest = 0.0;
          spiral = vec2(cos(noise * 6.2831853), sin(noise * 6.2831853));
          for (int i = 0; i < tapCount; ++i) {
            // The search crowds toward the middle, and only counts a blocker near enough to the light to reach this far out.
            float away = (float(i) + ring) / float(tapCount);
            vec3 dir = lL + (halfU * spiral.x + halfV * spiral.y) * (away * most);
            spiral = vec2(spiral.x * -0.73736887 - spiral.y * 0.67549029, spiral.x * 0.67549029 + spiral.y * -0.73736887);
            vec2 t = punctualTap(dir / clamp(dot(N, dir) / plane, 1.0, 1.0 + 0.5 * away * most), lightIdx, lod, nearFar, biasWorld,
                                 cacheKey, cacheSlot);
            if (t.x >= 0.0 && t.x < t.y) {
              float blockerZ = punctualLinearDepth(t.x, nearFar);
              float spread = max(receiverZ - blockerZ, 0.0) / max(blockerZ, 1e-4);
              widest = max(widest, spread);
              if (away * most > max(spread, least)) continue;
              float share = away + 0.02;
              spreadSum += spread * share;
              blockers += share;
              nearest = min(nearest, spread);
            }
          }
          if (widest <= 0.0) return 1.0;
          if (blockers <= 0.0) most = clamp(widest, least, most);
        }

        // Neither way is softened by less than two and a half texels, or thin strands would print the texels on the skin.
        float reach = blockers > 0.0 ? clamp(spreadSum / blockers, least, most) : least;
        vec3 softU = halfU * max(reach, 2.5 * texelWorld / max(length(halfU), 1e-4));
        vec3 softV = halfV * max(reach, 2.5 * texelWorld / max(length(halfV), 1e-4));
        float slide = max(reach, 2.5 * texelWorld / max(wide, 1e-4));
        float lit = 0.0;
        float taps = 0.0;
        uint reached = 0u;
        spiral = vec2(cos(noise * 6.2831853), sin(noise * 6.2831853));
        for (int i = 0; i < tapCount; ++i) {
          float far = sqrt((float(i) + ring) / float(tapCount));
          // A part of the light counts for as much as it can light the surface, and one below the surface's own horizon not
          // at all, or the folds of a cloth would let through light that never reaches them.
          float facing = dot(N, halfU * spiral.x + halfV * spiral.y) * far - across;
          vec3 dir = lL + (softU * spiral.x + softV * spiral.y) * far;
          spiral = vec2(spiral.x * -0.73736887 - spiral.y * 0.67549029, spiral.x * 0.67549029 + spiral.y * -0.73736887);
          if (facing <= 0.0) continue;

          vec2 t = punctualTap(dir / clamp(dot(N, dir) / plane, 1.0, 1.0 + 0.5 * far * slide), lightIdx, lod, nearFar, biasWorld,
                               cacheKey, cacheSlot);
          if (t.x < 0.0) continue;
          if (t.y <= t.x) {
            lit += facing;
            reached |= 1u << uint(i);
          }
          taps += facing;
        }
        float seen = taps > 0.0 ? lit / taps : 0.0;

        // Something right in front of the surface and something far off soften very differently, and their average is too
        // wide for the near one. The near one is looked up again as wide as it alone would soften, and a part of the light
        // gets in only when neither covers it.
        nearest = clamp(nearest, least, most);
        if (seen <= 0.0 || nearest > 0.5 * reach) return seen;

        softU = halfU * max(nearest, 2.5 * texelWorld / max(length(halfU), 1e-4));
        softV = halfV * max(nearest, 2.5 * texelWorld / max(length(halfV), 1e-4));
        slide = max(nearest, 2.5 * texelWorld / max(wide, 1e-4));
        lit = 0.0;
        taps = 0.0;
        spiral = vec2(cos(noise * 6.2831853), sin(noise * 6.2831853));
        for (int i = 0; i < tapCount; ++i) {
          float far = sqrt((float(i) + ring) / float(tapCount));
          float facing = dot(N, halfU * spiral.x + halfV * spiral.y) * far - across;
          vec3 dir = lL + (softU * spiral.x + softV * spiral.y) * far;
          spiral = vec2(spiral.x * -0.73736887 - spiral.y * 0.67549029, spiral.x * 0.67549029 + spiral.y * -0.73736887);
          if (facing <= 0.0) continue;

          vec2 t = punctualTap(dir / clamp(dot(N, dir) / plane, 1.0, 1.0 + 0.5 * far * slide), lightIdx, lod, nearFar, biasWorld,
                               cacheKey, cacheSlot);
          if (t.x < 0.0) continue;

          bool isLit = t.y <= t.x;
          float blockerZ = punctualLinearDepth(t.x, nearFar);
          bool isNear = !isLit && receiverZ - blockerZ <= 2.0 * nearest * blockerZ;

          lit += !isNear && ((reached >> uint(i)) & 1u) != 0u ? facing : 0.0;
          taps += facing;
        }
        return taps > 0.0 ? lit / taps : seen;
      }

      \#(ShaderLibrary.cameraGLSL)
      \#(ShaderLibrary.contactShadowGLSL)

      void main()
      {
        ivec2 fullSize = textureSize(u_position_texture, 0);
        ivec2 fp = min(ivec2(floor(gl_FragCoord.xy) * u_halfScale.xy), fullSize - 1);
        vec4 n = texelFetch(u_normal_texture, fp, 0);
        vec3 posEye = texelFetch(u_position_texture, fp, 0).xyz;
        o_pointShadowGuide_texture = vec4(normalize(n.xyz), posEye.z);

        o_pointShadowRaw0_texture = vec4(1.0);
        o_pointShadowRaw1_texture = vec4(1.0);
        o_pointShadowRaw2_texture = vec4(1.0);
        o_pointShadowRaw3_texture = vec4(1.0);
        if (n.a < 0.5 || u_punctualShadowEnabled < 0.5) return;

        mat4 invView = inverse(u_view);
        vec3 worldPos = (invView * vec4(posEye, 1.0)).xyz;
        vec3 N = normalize(mat3(invView) * n.xyz);

        // Each pixel of a 4 by 4 cell turns the taps its own way, and the blur averages exactly one cell, so the pattern
        // cancels out within the frame and nothing crawls or flickers. Only a final render, which averages many frames, also
        // turns them from one to the next.
        float turn = u_taa.w > 0.5 ? 0.618034 * float(frameIndex % 64) : 0.0;
        uvec2 cell = uvec2(gl_FragCoord.xy) & 3u;
        uint mixed = cell.x ^ cell.y;
        uint order = ((mixed & 1u) << 3) | ((cell.y & 1u) << 2) | (mixed & 2u) | ((cell.y & 2u) >> 1);
        float noise = fract((float(order) + 0.5) / 16.0 + turn);

        mat4 shadows = mat4(vec4(1.0), vec4(1.0), vec4(1.0), vec4(1.0));
        int count = int(min(u_shadowedPointLightCount, 16.0));

        // Every light in reach is looked up however faint it is, because where the bright ones are blocked, a faint one
        // is all the light there is.
        for (int i = 0; i < count; ++i) {
          vec4 posIntensity = pointLightPosIntensity(i);
          vec4 colorRadius = pointLightColorRadius(i);
          vec3 toLight = posIntensity.xyz - worldPos;
          float d = length(toLight);
          vec4 tier = texelFetch(u_pointLightData, ivec2(2, i), 0);
          if (d * d > colorRadius.w * colorRadius.w * posIntensity.w
                      * max(colorRadius.x, max(colorRadius.y, colorRadius.z)) * (tier.w > 0.5 ? 1000.0 : 100.0)) continue;

          // A surface turned away from the whole light is dark. A thin edge beside it may borrow this value.
          vec4 shape = texelFetch(u_pointLightData, ivec2(3, i), 0);
          float above = dot(N, toLight) + abs(dot(N, shape.xyz)) + abs(dot(N, texelFetch(u_pointLightData, ivec2(4, i), 0).xyz))
                      + (shape.w < 0.0 ? 0.0 : colorRadius.w);
          if (above < 0.0) {
            shadows[i >> 2][i & 3] = 0.0;
            continue;
          }

          float NoL = dot(N, toLight / max(d, 1e-6));

          // The light as two half axes. A flat light's taps fill an oval that spreads as wide as its rectangle does, and a round
          // light looks the same from everywhere.
          vec3 toward = toLight / max(d, 1e-6);
          vec3 halfU = shape.xyz * 1.1547;
          vec3 halfV = texelFetch(u_pointLightData, ivec2(4, i), 0).xyz * 1.1547;
          if (shape.w >= 0.0) {
            halfU = normalize(cross(toward, abs(toward.y) < 0.99 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0))) * colorRadius.w;
            halfV = cross(toward, halfU);
          }
          float size = max(sqrt(length(halfU) * length(halfV)), 1e-6);

          float texelWorld;
          shadows[i >> 2][i & 3] = punctualShadow(i, worldPos, N, posIntensity.xyz, halfU, halfV, max(NoL, 0.0),
                                                  noise, tier.z, tier.w > 0.5 ? 16 : 12, texelWorld);
          if (shadows[i >> 2][i & 3] > 0.01) {
            // The map holds everything but what its own texels blur over, so the short ray on screen stops there. A longer one
            // would run into loose hair and speckle the skin behind it.
            float spread = size / sqrt(max(d * d - size * size, 1e-8));
            vec3 lightEye = normalize((u_view * vec4(toLight, 0.0)).xyz);
            shadows[i >> 2][i & 3] *= contactShadow(posEye, normalize(n.xyz), lightEye, min(min(0.25 * max(u_viewGrid.y, 1e-6), 0.5 * d), 12.0 * texelWorld),
                                                    8, spread, noise);
          }
        }

        o_pointShadowRaw0_texture = shadows[0];
        o_pointShadowRaw1_texture = shadows[1];
        o_pointShadowRaw2_texture = shadows[2];
        o_pointShadowRaw3_texture = shadows[3];
      }
      """#

    let fragmentMSL = #"""
      int punctualFaceIndex(float3 lL)
      {
        float3 aP = abs(lL);
        if (aP.x > aP.y && aP.x > aP.z) return lL.x > 0.0 ? 1 : 2;
        if (aP.y > aP.x && aP.y > aP.z) return lL.y > 0.0 ? 3 : 4;
        return lL.z > 0.0 ? 5 : 0;
      }

      float3 punctualFaceLocal(int face, float3 lL)
      {
        if (face == 1) return float3(-lL.y, lL.z, -lL.x);
        if (face == 2) return float3(lL.y, lL.z, lL.x);
        if (face == 3) return float3(lL.x, lL.z, -lL.y);
        if (face == 4) return float3(-lL.x, lL.z, lL.y);
        if (face == 5) return float3(lL.x, -lL.y, -lL.z);
        return lL;
      }

      int punctualTileOffset(int2 tile, int lod)
      {
        int base = 0, size = 32;
        for (int l = 0; l < lod; l++) { base += size * size; size >>= 1; }
        return base + tile.y * size + tile.x;
      }

      float punctualLinearDepth(float depth01, float2 nearFar)
      {
        return nearFar.x * nearFar.y / (nearFar.y - depth01 * (nearFar.y - nearFar.x));
      }

      float2 punctualTap(float3 lT, int lightIdx, int lod, float2 nearFar, float biasWorld,
                         thread int& cacheKey, thread float4& cacheSlot,
                         texture2d_array<uint> atlasTex, texture2d<float> pageTableTex)
      {
        int face = punctualFaceIndex(lT);
        float3 fT = punctualFaceLocal(face, lT);
        float z = max(abs(fT.z), 1e-6);
        float zb = max(z - biasWorld, nearFar.x);
        float tapDepth = nearFar.y * (zb - nearFar.x) / ((nearFar.y - nearFar.x) * zb);
        int tilesPerSide = 32 >> lod;
        float2 tileFloat = clamp(fT.xy / z * 0.5 + 0.5, 0.0, 0.999999) * float(tilesPerSide);
        int2 tile = int2(tileFloat);

        int key = face * 2048 + punctualTileOffset(tile, lod);
        if (key != cacheKey) {
          cacheSlot = pageTableTex.read(uint2(key - face * 2048, lightIdx * 6 + face));
          cacheKey = key;
        }
        float4 slot = cacheSlot;
        if (slot.z < 0.5) return float2(-1.0, tapDepth);

        float2 frac = tileFloat - float2(tile);
        uint v = atlasTex.read(uint2(uint(slot.y) * 256u + uint(frac.x * 256.0),
                                     uint(frac.y * 256.0)), uint(slot.x)).r;
        return float2(v == 0xFFFFFFFFu ? 1.0 : as_type<float>(v), tapDepth);
      }

      float punctualShadow(int lightIdx, float3 worldPos, float3 N, float3 lightPos, float3 halfU, float3 halfV, float NoL,
                           float noise, float lodBias, int tapCount,
                           texture2d_array<uint> atlasTex, sampler atlasSmp,
                           texture2d<float> dataTex, texture2d<float> pageTableTex,
                           constant Uniforms& u, float ignoreNear, float moved,
                           thread float& texelWorld)
      {
        texelWorld = 1e6;
        if (u.u_punctualShadowEnabled < 0.5) return 1.0;

        // A shivering light's pages are held where they were drawn, so they are looked up from there.
        float3 lL = worldPos - lightPos + dataTex.read(uint2(4, lightIdx * 6)).xyz;
        float distanceToLight = max(max(abs(lL.x), abs(lL.y)), abs(lL.z));
        if (distanceToLight < 1e-6) return 1.0;
        int face = punctualFaceIndex(lL);
        float3 fL = punctualFaceLocal(face, lL);
        int tilemapIndex = lightIdx * 6 + face;
        float receiverZ = max(abs(fL.z), 1e-6);
        float2 uvBase = clamp(fL.xy / receiverZ * 0.5 + 0.5, 0.0, 0.999999);
        float2 nearFar = dataTex.read(uint2(5, tilemapIndex)).xy;

        // A tube's own hilt and the hand holding it sit inside its length, where the map from its center would make a
        // hard disc.
        float nearCut = ignoreNear > nearFar.x ? nearFar.y * (ignoreNear - nearFar.x) / ((nearFar.y - nearFar.x) * ignoreNear) : -1.0;

        // Every face draws at one level regardless of what the camera sees, and a page that is still streaming in falls
        // back to a coarser level.
        int start = min(\#(Akari.ShadowAtlas.punctualLevel) + int(lodBias), 5);
        int lod = -1;
        int tilesPerSide = 32;
        int cacheKey = -1;
        float4 cacheSlot = float4(0.0);
        for (int l = start; l <= 5; ++l) {
          tilesPerSide = 32 >> l;
          int2 tile = clamp(int2(uvBase * float(tilesPerSide)), int2(0), int2(tilesPerSide - 1));
          cacheKey = face * 2048 + punctualTileOffset(tile, l);
          cacheSlot = pageTableTex.read(uint2(cacheKey - face * 2048, tilemapIndex));
          if (cacheSlot.z > 0.5) { lod = l; break; }
        }
        if (lod < 0) return 1.0;

        float worldPerTile = 2.0 * receiverZ / float(tilesPerSide);
        texelWorld = worldPerTile / 256.0;
        float across = dot(N, lL);
        lL += N * texelWorld * 1.5;
        float tanTheta = sqrt(max(1.0 - NoL * NoL, 0.0)) / max(NoL, 0.05);

        // A moving light's pages can lag a frame behind, so the bias allows for how far it moved.
        float biasWorld = texelWorld * (1.0 + min(tanTheta, 4.0)) + moved * 2.0;

        // A point of the light looks past a blocker onto a spot of the light's own view that lies `spread` of the way out
        // toward it, where `spread` is how far the blocker is from the surface over how far it is from the light. So the
        // taps have the shape of the light, and a wide softbox softens sideways more than up and down.
        float wide = max(length(halfU), length(halfV));
        float least = min(2.5 * texelWorld / max(wide, 1e-4), worldPerTile / max(wide, 1e-4));
        float most = max(min((receiverZ - nearFar.x) / max(nearFar.x, 1e-4), worldPerTile / max(wide, 1e-4)), least);

        // A tap that slides along the surface toward the light comes nearer with it. It never goes deeper, since skin curves
        // away from the flat plane it would follow and would shade itself, and never nearer than what it looks for.
        float plane = min(dot(N, lL), -1e-5);

        // Every turn of the taps also starts them at its own distance from the middle, so 16 turns cover the light evenly.
        float ring = fract(noise * 9.888544);
        float spreadSum = 0.0;
        float blockers = 0.0;
        float nearest = 1e6;
        float2 spiral;

        // A small light's first search reaches so far out that it can pass over a blocker right in front of it. When it saw
        // one but none that counts, it looks again only as far out as what it saw can reach.
        for (int search = 0; search < 2 && blockers <= 0.0; ++search) {
          float widest = 0.0;
          spiral = float2(cos(noise * 6.2831853), sin(noise * 6.2831853));
          for (int i = 0; i < tapCount; ++i) {
            // The search crowds toward the middle, and only counts a blocker near enough to the light to reach this far out.
            float away = (float(i) + ring) / float(tapCount);
            float3 dir = lL + (halfU * spiral.x + halfV * spiral.y) * (away * most);
            spiral = float2(spiral.x * -0.73736887 - spiral.y * 0.67549029, spiral.x * 0.67549029 + spiral.y * -0.73736887);
            float2 t = punctualTap(dir / clamp(dot(N, dir) / plane, 1.0, 1.0 + 0.5 * away * most), lightIdx, lod, nearFar, biasWorld,
                                 cacheKey, cacheSlot, atlasTex, pageTableTex);
            if (t.x >= 0.0 && t.x < t.y && t.x > nearCut) {
              float blockerZ = punctualLinearDepth(t.x, nearFar);
              float spread = max(receiverZ - blockerZ, 0.0) / max(blockerZ, 1e-4);
              widest = max(widest, spread);
              if (away * most > max(spread, least)) continue;
              float share = away + 0.02;
              spreadSum += spread * share;
              blockers += share;
              nearest = min(nearest, spread);
            }
          }
          if (widest <= 0.0) return 1.0;
          if (blockers <= 0.0) most = clamp(widest, least, most);
        }

        // Neither way is softened by less than two and a half texels, or thin strands would print the texels on the skin.
        float reach = blockers > 0.0 ? clamp(spreadSum / blockers, least, most) : least;
        float3 softU = halfU * max(reach, 2.5 * texelWorld / max(length(halfU), 1e-4));
        float3 softV = halfV * max(reach, 2.5 * texelWorld / max(length(halfV), 1e-4));
        float slide = max(reach, 2.5 * texelWorld / max(wide, 1e-4));
        float lit = 0.0;
        float taps = 0.0;
        uint reached = 0u;
        spiral = float2(cos(noise * 6.2831853), sin(noise * 6.2831853));
        for (int i = 0; i < tapCount; ++i) {
          float far = sqrt((float(i) + ring) / float(tapCount));
          // A part of the light counts for as much as it can light the surface, and one below the surface's own horizon not
          // at all, or the folds of a cloth would let through light that never reaches them.
          float facing = dot(N, halfU * spiral.x + halfV * spiral.y) * far - across;
          float3 dir = lL + (softU * spiral.x + softV * spiral.y) * far;
          spiral = float2(spiral.x * -0.73736887 - spiral.y * 0.67549029, spiral.x * 0.67549029 + spiral.y * -0.73736887);
          if (facing <= 0.0) continue;

          float2 t = punctualTap(dir / clamp(dot(N, dir) / plane, 1.0, 1.0 + 0.5 * far * slide), lightIdx, lod, nearFar, biasWorld,
                               cacheKey, cacheSlot, atlasTex, pageTableTex);
          if (t.x < 0.0) continue;
          if (t.y <= t.x || t.x <= nearCut) {
            lit += facing;
            reached |= 1u << uint(i);
          }
          taps += facing;
        }
        float seen = taps > 0.0 ? lit / taps : 0.0;

        // Something right in front of the surface and something far off soften very differently, and their average is too
        // wide for the near one. The near one is looked up again as wide as it alone would soften, and a part of the light
        // gets in only when neither covers it.
        nearest = clamp(nearest, least, most);
        if (seen <= 0.0 || nearest > 0.5 * reach) return seen;

        softU = halfU * max(nearest, 2.5 * texelWorld / max(length(halfU), 1e-4));
        softV = halfV * max(nearest, 2.5 * texelWorld / max(length(halfV), 1e-4));
        slide = max(nearest, 2.5 * texelWorld / max(wide, 1e-4));
        lit = 0.0;
        taps = 0.0;
        spiral = float2(cos(noise * 6.2831853), sin(noise * 6.2831853));
        for (int i = 0; i < tapCount; ++i) {
          float far = sqrt((float(i) + ring) / float(tapCount));
          float facing = dot(N, halfU * spiral.x + halfV * spiral.y) * far - across;
          float3 dir = lL + (softU * spiral.x + softV * spiral.y) * far;
          spiral = float2(spiral.x * -0.73736887 - spiral.y * 0.67549029, spiral.x * 0.67549029 + spiral.y * -0.73736887);
          if (facing <= 0.0) continue;

          float2 t = punctualTap(dir / clamp(dot(N, dir) / plane, 1.0, 1.0 + 0.5 * far * slide), lightIdx, lod, nearFar, biasWorld,
                               cacheKey, cacheSlot, atlasTex, pageTableTex);
          if (t.x < 0.0) continue;

          bool isLit = t.y <= t.x || t.x <= nearCut;
          float blockerZ = punctualLinearDepth(t.x, nearFar);
          bool isNear = !isLit && receiverZ - blockerZ <= 2.0 * nearest * blockerZ;

          lit += !isNear && ((reached >> uint(i)) & 1u) != 0u ? facing : 0.0;
          taps += facing;
        }
        return taps > 0.0 ? lit / taps : seen;
      }

      \#(ShaderLibrary.cameraMSL)
      \#(ShaderLibrary.contactShadowMSL)

      \#(ShaderLibrary.glassLightMSL)

      //@main
      {
        int2 fullSize = int2(u_position_texture.get_width(), u_position_texture.get_height());
        uint2 fp = uint2(min(int2(floor(gl_FragCoord.xy) * u_halfScale.xy), fullSize - 1));
        float4 n = u_normal_texture.read(fp);
        float3 posEye = u_position_texture.read(fp).xyz;
        o_pointShadowGuide_texture = float4(normalize(n.xyz), posEye.z);

        o_pointShadowRaw0_texture = float4(1.0);
        o_pointShadowRaw1_texture = float4(1.0);
        o_pointShadowRaw2_texture = float4(1.0);
        o_pointShadowRaw3_texture = float4(1.0);
        if (n.a >= 0.5 && u_punctualShadowEnabled >= 0.5) {
          float3x3 invView = float3x3(
            float3(u_view[0][0], u_view[1][0], u_view[2][0]),
            float3(u_view[0][1], u_view[1][1], u_view[2][1]),
            float3(u_view[0][2], u_view[1][2], u_view[2][2])
          );

          float3 worldPos = invView * (posEye - float3(u_view[3][0], u_view[3][1], u_view[3][2]));
          float3 N = normalize(invView * n.xyz);

          // Each pixel of a 4 by 4 cell turns the taps its own way, and the blur averages exactly one cell, so the pattern
          // cancels out within the frame and nothing crawls or flickers. Only a final render, which averages many frames, also
          // turns them from one to the next.
          float turn = u_taa.w > 0.5 ? 0.618034 * float(frameIndex % 64) : 0.0;
          uint2 cell = uint2(gl_FragCoord.xy) & 3u;
          uint mixed = cell.x ^ cell.y;
          uint order = ((mixed & 1u) << 3) | ((cell.y & 1u) << 2) | (mixed & 2u) | ((cell.y & 2u) >> 1);
          float noise = fract((float(order) + 0.5) / 16.0 + turn);

          float4x4 shadows = float4x4(float4(1.0), float4(1.0), float4(1.0), float4(1.0));
          int count = int(min(u_shadowedPointLightCount, 16.0));

          // Every light in reach is looked up however faint it is, because where the bright ones are blocked, a faint
          // one is all the light there is.
          for (int i = 0; i < count; ++i) {
            float4 posIntensity = u_pointLightData.read(uint2(0, i));
            float4 colorRadius = u_pointLightData.read(uint2(1, i));
            float3 toLight = posIntensity.xyz - worldPos;
            float d = length(toLight);
            float4 tier = u_pointLightData.read(uint2(2, i));
            float range = colorRadius.w * colorRadius.w * posIntensity.w
                        * max(colorRadius.x, max(colorRadius.y, colorRadius.z)) * (tier.w > 0.5 ? 1000.0 : 100.0);
            if (d * d > range) continue;

            // A surface turned away from the whole light is dark. A thin edge beside it may borrow this value.
            float4 tube = u_pointLightData.read(uint2(3, i));
            float above = dot(N, toLight) + abs(dot(N, tube.xyz)) + abs(dot(N, u_pointLightData.read(uint2(4, i)).xyz))
                        + (tube.w < 0.0 ? 0.0 : colorRadius.w);
            if (above < 0.0) {
              shadows[i >> 2][i & 3] = 0.0;
              continue;
            }

            float NoL = dot(N, toLight / max(d, 1e-6));

            // Ease the shadow out toward where it stops being looked up, so it has no hard edge.
            float keep = 1.0 - smoothstep(0.5, 1.0, d * d / range);
            // The light as two half axes. A flat light's taps fill an oval that spreads as wide as its rectangle does, and a round
            // light looks the same from everywhere.
            float3 toward = toLight / max(d, 1e-6);
            float3 halfU = tube.xyz * 1.1547;
            float3 halfV = u_pointLightData.read(uint2(4, i)).xyz * 1.1547;
            if (tube.w >= 0.0) {
              halfU = normalize(cross(toward, abs(toward.y) < 0.99 ? float3(0.0, 1.0, 0.0) : float3(1.0, 0.0, 0.0))) * colorRadius.w;
              halfV = cross(toward, halfU);
            }
            float size = max(sqrt(length(halfU) * length(halfV)), 1e-6);

            float3 lightEye = normalize((u_view * float4(toLight, 0.0)).xyz);
            float through = min(throughHair(n.a, NoL, noise, max(u_viewGrid.y, 1e-6)), 0.25 * d);

            float texelWorld;
            float visible = punctualShadow(i, worldPos + toward * through, N, posIntensity.xyz, halfU, halfV,
                                           isStrand(n.a) ? 1.0 : max(NoL, 0.0),
                                           noise, tier.z, tier.w > 0.5 ? 16 : 12,
                                           u_shadow_atlas, u_shadow_atlas_smp,
                                           u_shadow_data, u_shadow_pagetable, _u,
                                           tube.w > 0.0 ? length(tube.xyz) * 1.25 : 0.0,
                                           u_pointLightData.read(uint2(4, i)).w,
                                           texelWorld);
            if (visible > 0.01) {
              // The map holds everything but what its own texels blur over, so the short ray on screen stops there. A longer one
              // would run into loose hair and speckle the skin behind it.
              float spread = size / sqrt(max(d * d - size * size, 1e-8));
              visible *= contactShadow(posEye + lightEye * through, normalize(n.xyz), lightEye, min(min(0.25 * max(u_viewGrid.y, 1e-6), 0.5 * d), 12.0 * texelWorld), 8,
                                       spread, noise, u_position_texture, u_normal_texture, _u);
            }

            // Glass between here and the light blocks it too, so its shadow filters and blends like opaque ones.
            if (i < \#(GlassAtlas.localLights) && visible > 0.0) {
              float behind;
              visible *= glassVisible(worldPos, \#(GlassAtlas.localTile(slot: 0)) + i, u_glassLights,
                                      u_glassNear_texture, u_glassNearNormal_texture, u_glassTransmit_texture, noise, behind);
            }

            visible = mix(1.0, visible, keep);

            // A tube's ends light past the terminator that its center map sees, so only trust the map when facing the
            // center.
            if (tube.w > 0.0) visible = max(visible, saturate(1.0 - NoL * 10.0));

            shadows[i >> 2][i & 3] = visible;
          }

          o_pointShadowRaw0_texture = shadows[0];
          o_pointShadowRaw1_texture = shadows[1];
          o_pointShadowRaw2_texture = shadows[2];
          o_pointShadowRaw3_texture = shadows[3];
        }
      }
      """#
  }
}
