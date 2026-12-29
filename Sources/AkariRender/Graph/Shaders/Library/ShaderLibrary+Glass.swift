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
  /// A glass surface's tint and opacity, read the way the transparent pass reads them.
  static let glassSurfaceMSL = #"""
    \#(atlasPlaceMSL)

    // Returns the tint in rgb and the opacity in a, or a negative alpha where the surface is not see through glass.
    float4 glassSurface(float2 uv,
                        float4 vcolor,
                        texture2d<float> materialAtlas,
                        sampler materialSampler,
                        texture2d<float> colorAtlas,
                        sampler colorSampler,
                        texture2d<float> constants)
    {
      float2 scale;
      float2 auv = atlasPlace(uv, constants, scale);
      gradient2d grad = gradient2d(dfdx(uv) * scale, dfdy(uv) * scale);

      float4 mat = materialAtlas.sample(materialSampler, auv, grad);
      float3 albedo = colorAtlas.sample(colorSampler, auv, grad).rgb;

      int row = int(-uv.x + 0.5) - 1;
      if (row >= 0) {
        // 128 material rows share a scanline. See `MaterialAtlas.constantsRowsPerLine`.
        uint line = uint(row) >> 7u;
        uint base = uint(row & 127) * 4u;
        float4 c0 = constants.read(uint2(base, line));
        float4 c1 = constants.read(uint2(base + 1u, line));
        mat = float4(c1.r, c1.g, c0.a, c1.b);
        albedo = c0.rgb;
      }

      if (vcolor.w > 0.5) albedo *= vcolor.rgb;
      return float4(albedo, mat.a > 0.01 || mat.b >= 0.98 ? -1.0 : saturate(mat.b));
    }

    // How a material's glass bends light: its index of refraction in x, one in y for a thin sheet that bends nothing, one
    // in z when it reflects, and its roughness in w. Textured glass takes the index given.
    float4 glassBend(float2 uv, float ior, texture2d<float> constants)
    {
      int row = int(-uv.x + 0.5) - 1;
      if (row < 0) return float4(ior, 0.0, 1.0, 0.0);

      uint line = uint(row) >> 7u;
      uint base = uint(row & 127) * 4u;
      float code = -constants.read(uint2(base + 2u, line)).w;
      float rough = constants.read(uint2(base + 1u, line)).r;
      if (code < 1.0) return float4(ior, 0.0, 1.0, rough);

      // The steps above sixteen hold how rough the glass itself is, apart from the lobes that shine on top of it.
      rough = floor(code / 16.0) / 31.0;
      code = fmod(code, 16.0);
      return float4(fmod(code, 4.0), step(4.0, fmod(code, 8.0)), code < 8.0 ? 1.0 : 0.0, rough);
    }

    // Bends the outward normal by the material normal map, so fluted glass refracts the way it was cut.
    float3 glassBentNormal(float3 N,
                           float3 pos,
                           float2 uv,
                           texture2d<float> normals,
                           sampler normalSampler,
                           texture2d<float> constants)
    {
      // An untextured material keeps its constants row in the UV and has no normal map.
      if (int(-uv.x + 0.5) - 1 >= 0) return N;

      float3 dp1 = dfdx(pos);
      float3 dp2 = dfdy(pos);
      float2 duv1 = dfdx(uv);
      float2 duv2 = dfdy(uv);

      // Rebuild the normal from its red and green tilt, since blue holds the film code.
      float2 scale;
      float2 auv = atlasPlace(uv, constants, scale);
      float2 texel = normals.sample(normalSampler, auv, gradient2d(duv1 * scale, duv2 * scale)).rg;
      float2 tilt = clamp((texel * 255.0 - 128.0) / 127.0, -1.0, 1.0);
      float3 tn = float3(tilt, sqrt(max(1.0 - dot(tilt, tilt), 1e-6)));
      float handedness = sign(duv1.x * duv2.y - duv2.x * duv1.y);
      float3 T = (dp1 * duv2.y - dp2 * duv1.y) * handedness;
      float3 B = (dp2 * duv1.x - dp1 * duv2.x) * handedness;
      T -= N * dot(N, T);
      B -= N * dot(N, B);

      // Normalize each axis separately, because the atlas can stretch u and v by different amounts.
      float tt = dot(T, T);
      float bb = dot(B, B);
      return min(tt, bb) > 1e-30 ? normalize(T * (tn.x * rsqrt(tt)) + B * (tn.y * rsqrt(bb)) + N * tn.z) : N;
    }
    """#

  /// How much of a glass light's direct light reaches a point, read from the light's tile of the glass atlas.
  static var glassLightMSL: String
  {
    typealias Atlas = Akari.RenderGraph.GlassAtlas

    // The share of light glass reflects head on.
    let ior = Akari.LabFXEngine.transparencyIOR
    let headOn = (ior - 1) * (ior - 1) / ((ior + 1) * (ior + 1))
    return #"""
      // Returns whether a texel holds a thin, flat, clear pane. Its alpha counts the pane's surfaces, as the glass maps
      // describe.
      bool glassPane(float4 transmit)
      {
        return transmit.a > 0.5 && transmit.a < 8.5;
      }

      // Returns what the glass blocks of a light's direct light. The caustic splats add the refracted share back, but a
      // pane has none and only blocks what it reflects and absorbs. A point less than `bias` behind the glass still
      // counts as in front of it.
      float glassBlocks(float4 nearSample, float4 nearNormalSample, float4 transmit, float3 toLight, float distance, float bias)
      {
        if (nearNormalSample.w < 0.5 || distance - nearSample.w <= bias) return 0.0;
        if (!glassPane(transmit)) return 1.0;

        float facing = saturate(abs(dot(normalize(nearNormalSample.xyz), toLight)));
        float passed = \#(1 - headOn) * (1.0 - pow(1.0 - facing, 5.0));
        return 1.0 - exp(-transmit.g) * (transmit.a > 1.5 ? passed * passed : passed);
      }

      // The same for a light that looks wide from its glass, which reaches around the glass from most of its area. `glass`
      // holds how near the glass comes to the light and the radius of the disc that the light covers. What lies outside
      // the tile is clear.
      float wideGlassVisible(float2 at, float2 origin, float distance, float2 glass, float texelsPerUnit, float3 toLight,
                             texture2d<float> nearMap, texture2d<float> nearNormal, texture2d<float> transmit, float noise)
      {
        float size = \#(Atlas.tile).0;
        float widest = max(distance - glass.x, 0.0) * glass.y / max(glass.x, 1e-3) * texelsPerUnit;
        if (widest <= 0.0 || any(at < -widest) || any(at > size + widest)) return 1.0;

        float bias = 1.0 / max(texelsPerUnit, 1e-12) + 1e-3 * distance;
        float turn = 6.2831853 * noise;
        float ring = fract(noise * 9.888544);

        // The glass a point can see tells how far the shadow spreads there.
        float behind = 0.0;
        float found = 0.0;
        for (int i = 0; i < 12; ++i) {
          float a = float(i) * 2.3999632 + turn;
          float2 tap = at + float2(cos(a), sin(a)) * (sqrt((float(i) + ring) / 12.0) * widest);
          if (any(tap < 0.0) || any(tap >= size)) continue;
          uint2 t = uint2(origin + tap);
          float gap = distance - nearMap.read(t).w;
          if (nearNormal.read(t).w < 0.5 || gap <= bias) continue;
          behind += gap;
          found += 1.0;
        }
        if (found <= 0.0) return 1.0;

        behind /= found;
        float texels = max(behind * glass.y / max(distance - behind, 1e-3) * texelsPerUnit, 1.0);
        float blocked = 0.0;
        for (int i = 0; i < 12; ++i) {
          float a = float(i) * 2.3999632 + turn;
          float2 tap = at + float2(cos(a), sin(a)) * (sqrt((float(i) + ring) / 12.0) * texels);
          if (any(tap < 0.0) || any(tap >= size)) continue;
          uint2 t = uint2(origin + tap);
          blocked += glassBlocks(nearMap.read(t), nearNormal.read(t), transmit.read(t), toLight, distance, bias);
        }
        return 1.0 - blocked / 12.0;
      }

      // `behind` is how far past the glass the point lies, or 0 where no glass bends the light on its way.
      float glassVisible(float3 worldPos, int tile, texture2d<float> lights, texture2d<float> nearMap,
                         texture2d<float> nearNormal, texture2d<float> transmit, float noise, thread float& behind)
      {
        behind = 0.0;
        float4 settings = lights.read(uint2(4, tile));
        if (settings.x < 0.5) return 1.0;

        float4x4 toClip = float4x4(lights.read(uint2(0, tile)), lights.read(uint2(1, tile)),
                                   lights.read(uint2(2, tile)), lights.read(uint2(3, tile)));
        float4 light = lights.read(uint2(5, tile));
        float4 clip = toClip * float4(worldPos, 1.0);
        if (clip.w <= 1e-6) return 1.0;

        // Find the tile's lower left texel and its size.
        float size = \#(Atlas.tile).0;
        float2 origin = float2(float(tile % \#(Atlas.columns)), float(tile / \#(Atlas.columns))) * size;
        float2 uv = clip.xy / clip.w * 0.5 + 0.5;
        float distance = light.w > 0.5 ? length(worldPos - light.xyz) : -dot(worldPos, light.xyz);

        // How far the tile spreads a unit, one unit away from the light.
        float widening = length(float3(toClip[0][0], toClip[1][0], toClip[2][0]));
        if (light.w > 0.5 && settings.w * widening > 0.25 * settings.z) {
          return wideGlassVisible(uv * size, origin, distance, settings.zw, widening / clip.w * 0.5 * size,
                                  normalize(light.xyz - worldPos), nearMap, nearNormal, transmit, noise);
        }
        if (any(abs(clip.xy / clip.w) >= float2(1.0))) return 1.0;
        uint2 center = uint2(origin + min(uv * size, size - 1.0));
        float4 nearest = nearMap.read(center);

        // A light with size softens what the glass blocks more the further behind the glass a point is, the same way
        // opaque shadows soften.
        behind = nearNormal.read(center).w > 0.5 ? max(distance - nearest.w, 0.0) : 0.0;
        float soft = light.w > 0.5 ? behind * settings.y / max(distance - behind, 1e-3) : behind * settings.y;
        float ndcPerUnit = length(float3(toClip[0][0], toClip[1][0], toClip[2][0])) / clip.w;
        float texels = clamp(soft * ndcPerUnit * 0.5 * size, 1.0, 12.0);

        // The glass's depth is only as exact as one texel of its map, which is measured in the stage's own units.
        float bias = 2.0 / max(ndcPerUnit * size, 1e-12) + 1e-3 * abs(distance);

        // Sample a golden angle spiral inside the light's tile, turned by noise each frame so the temporal resolve
        // smooths the edge.
        float3 toLight = normalize(light.w > 0.5 ? light.xyz - worldPos : light.xyz);
        float turn = 6.2831853 * noise;
        float blocked = 0.0;
        for (int i = 0; i < 12; ++i) {
          float r = sqrt((float(i) + 0.5) / 12.0) * texels;
          float a = float(i) * 2.3999632 + turn;
          uint2 t = uint2(origin + clamp(uv * size + float2(cos(a), sin(a)) * r, float2(0.0), float2(size - 1.0)));
          blocked += glassBlocks(nearMap.read(t), nearNormal.read(t), transmit.read(t), toLight, distance, bias);
        }

        if (glassPane(transmit.read(center))) behind = 0.0;
        return 1.0 - blocked / 12.0;
      }
      """#
  }

  /// Returns the caustics that a glass light's tile of the caustic atlas holds at a point. It reads the tile through
  /// the light's own view, the same way the point shadows read their pages, so it works on any surface whether or not
  /// the camera can see it.
  static var glassCausticMSL: String
  {
    typealias Atlas = Akari.RenderGraph.GlassAtlas
    return #"""
      // Finds where the ray through ndc in a caustic tile meets the plane through the point at clip, which runs along
      // clipX and clipY, as a distance from the light. It returns false when the ray never meets the plane in front of
      // the light.
      bool glassCausticPlaneDistance(float2 ndc, float4 clip, float4 clipX, float4 clipY, float3 worldPos, float3 tangentX,
                                     float3 tangentY, float4 light, thread float &distance)
      {
        float2 c = clip.xy - ndc * clip.w;
        float2 x = clipX.xy - ndc * clipX.w;
        float2 y = clipY.xy - ndc * clipY.w;
        float det = x.x * y.y - y.x * x.y;
        if (abs(det) <= 1e-6 * length(x) * length(y)) return false;

        float u = (y.x * c.y - y.y * c.x) / det;
        float v = (x.y * c.x - x.x * c.y) / det;
        if (clip.w + u * clipX.w + v * clipY.w <= 0.0) return false;

        float3 p = worldPos + tangentX * u + tangentY * v;
        distance = light.w > 0.5 ? length(p - light.xyz) : -dot(p, normalize(light.xyz));
        return true;
      }

      // Samples one tile's caustics at worldPos, softened over a small disc of texels turned by noise. A texel only
      // counts if its caustic landed at about the distance from the light that the surface through worldPos, facing N,
      // has at that texel. That way, a surface hidden from the light behind another one gets none of the light that
      // landed in front of it.
      float3 glassCaustic(float3 worldPos, float3 N, int tile, float noise, texture2d<float> lights, texture2d<float> caustic,
                          texture2d<float> causticDepth)
      {
        float4 fill = lights.read(uint2(\#(Atlas.causticFillColumn), tile));
        if (fill.x <= 0.0) return float3(0.0);

        float4x4 toTile = float4x4(lights.read(uint2(\#(Atlas.causticColumn), tile)), lights.read(uint2(\#(Atlas.causticColumn + 1), tile)),
                                   lights.read(uint2(\#(Atlas.causticColumn + 2), tile)), lights.read(uint2(\#(Atlas.causticColumn + 3), tile)));
        float4 light = lights.read(uint2(5, tile));
        float4 clip = toTile * float4(worldPos, 1.0);
        if (clip.w <= 1e-6) return float3(0.0);
        float2 ndc = clip.xy / clip.w;
        if (any(abs(ndc) >= float2(1.0))) return float3(0.0);

        // Find the tile's lower left texel and its size in texels.
        float size = \#(Atlas.tile).0;
        float2 origin = float2(float(tile % \#(Atlas.columns)), float(tile / \#(Atlas.columns))) * size;
        float2 at = (ndc * 0.5 + 0.5) * size;

        float ndcPerUnit = length(float3(toTile[0][0], toTile[1][0], toTile[2][0])) / clip.w;
        float texelWorld = 2.0 / max(ndcPerUnit * size, 1e-12);

        // The disc is as wide as the softening asks for, but never narrower than a texel or wider than a few dozen of
        // them.
        float radius = clamp(fill.y / texelWorld, 1.0, 24.0);

        // Build the surface through worldPos, facing N, as the tile sees it. A surface the light only grazes, like a
        // floor far ahead of a headlight, stretches each texel a long way away from the light, so every tap expects the
        // distance the surface has under it rather than the distance at worldPos.
        float3 helper = abs(N.y) < 0.99 ? float3(0.0, 1.0, 0.0) : float3(1.0, 0.0, 0.0);
        float3 tangentX = normalize(cross(helper, N));
        float3 tangentY = cross(N, tangentX);
        float4 clipX = toTile * float4(tangentX, 0.0);
        float4 clipY = toTile * float4(tangentY, 0.0);
        float ndcPerTexel = 2.0 / size;

        float3 sum = float3(0.0);
        float total = 0.0;
        float turn = 6.2831853 * noise;
        for (int i = 0; i < 16; ++i) {
          float a = turn + float(i) * 2.399963;
          float r = sqrt((float(i) + 0.5) / 16.0) * radius;
          int2 texel = clamp(int2(floor(at + float2(cos(a), sin(a)) * r)), int2(0), int2(int(size) - 1));
          uint2 t = uint2(origin + float2(texel));
          float4 s = caustic.read(t);

          // A texel that no ray covered holds no caustic for any point. A texel that some rays covered only holds
          // caustics for points at the depth where they landed, which on this surface is the distance under the texel's
          // center, give or take how far the surface runs away from the light across one texel.
          if (s.a > 1e-6) {
            float2 centre = (float2(texel) + 0.5) * ndcPerTexel - 1.0;
            float expected, acrossX, acrossY;
            if (!glassCausticPlaneDistance(centre, clip, clipX, clipY, worldPos, tangentX, tangentY, light, expected)) continue;

            float spread = 0.0;
            if (glassCausticPlaneDistance(centre + float2(ndcPerTexel, 0.0), clip, clipX, clipY, worldPos, tangentX, tangentY, light, acrossX)) {
              spread += abs(acrossX - expected);
            }
            if (glassCausticPlaneDistance(centre + float2(0.0, ndcPerTexel), clip, clipX, clipY, worldPos, tangentX, tangentY, light, acrossY)) {
              spread += abs(acrossY - expected);
            }
            float tolerance = 6.0 * texelWorld + spread + 1e-3 * abs(expected);
            if (abs(expected - causticDepth.read(t).x / s.a) > tolerance) continue;
          }
          sum += s.rgb;
          total += 1.0;
        }

        // The tile sums its samples with weights that add up to one, so a tile that is still filling in holds only part
        // of its light. Dividing by the fill makes up the rest.
        return total > 0.0 ? sum / total / fill.x : float3(0.0);
      }
      """#
  }
}
