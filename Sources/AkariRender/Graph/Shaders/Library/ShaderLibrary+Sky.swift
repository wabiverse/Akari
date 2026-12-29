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
  /// The disk of the default sky's sun or moon, which is one at its center and zero off it.
  static let skyDiskMSL = #"""
    // The disk darkens toward its limb, softens its edge over a pixel, and sets behind the horizon.
    float skyDisk(float3 direction, float3 sun, float radius, float pixel, float height)
    {
      float away = length(direction - sun);
      float across = saturate(away / max(radius, 1e-4));
      float limb = 1.0 - 0.6 * (1.0 - sqrt(1.0 - across * across));

      float inside = 1.0 - smoothstep(radius - 0.5 * pixel, radius + 0.5 * pixel, away);
      return limb * inside * smoothstep(-pixel, pixel, height);
    }
    """#

  /// The same disk for the GL backend.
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

  /// How much of the dome reaches a point through the sky maps, for the lighting pass and for the hidden faces that
  /// reflections find.
  static let skyVisibilityMSL = #"""
    // Returns how much of the dome reaches a point, tested along each sky map's direction. The ground below is left to
    // the probes.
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

        // A tilted surface drifts toward the map across a wide footprint, so the bias grows with the reach.
        float slope = min(sqrt(1.0 - facing * facing) / facing, 4.0) * texel * depthPerWorld;
        float bias = 2.0 * texel * depthPerWorld;

        // The nearer the thing that blocks this direction, the narrower the soft edge it leaves between neighboring
        // directions.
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

      // The views facing straight up sum to half their count, which is a full cosine lobe.
      return saturate(1.0 - blocked / 8.0);
    }
    """#

  /// The same visibility for the GL backend.
  static let skyVisibilityGLSL = #"""
    // Returns how much of the dome reaches a point, tested along each sky map's direction. The ground below is left to
    // the probes.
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

        // A tilted surface drifts toward the map across a wide footprint, so the bias grows with the reach.
        float slope = min(sqrt(1.0 - facing * facing) / facing, 4.0) * texel * depthPerWorld;
        float bias = 2.0 * texel * depthPerWorld;

        // The nearer the thing that blocks this direction, the narrower the soft edge it leaves between neighboring
        // directions.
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

      // The views facing straight up sum to half their count, which is a full cosine lobe.
      return clamp(1.0 - blocked / 8.0, 0.0, 1.0);
    }
    """#

  /// The tilted normal of a metal flake under a coat, which the lighting pass and the sky visibility pass have to agree
  /// on.
  static let flakeNormalMSL = #"""
    /// Returns the normal of the metal flake in the world cell under a coat.
    float3 flakeNormal(float3 worldPos, float3 N, float footprint)
    {
      // Real flakes are far smaller than a pixel. Cells of half a pixel or less average out over the jittered frames
      // into a fine glitter.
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

      // The lean follows MaterialX's flake3d, which is a GGX spread of its roughness squared.
      float3 T = normalize(abs(N.y) < 0.99 ? cross(N, float3(0.0, 1.0, 0.0)) : cross(N, float3(1.0, 0.0, 0.0)));
      float3 B = cross(N, T);
      float phi = 2.0 * PI * r0;
      float r = min(r1, 0.98);
      float tanTilt = 0.08 * sqrt(r / (1.0 - r));
      return normalize(N + (T * cos(phi) + B * sin(phi)) * tanTilt);
    }
    """#

  /// The default sky's layer of cloud, lit by its sun or moon, for the sky bake and the background.
  static let skyCloudsMSL = #"""
    // a hash of a lattice point, so the layer needs no texture
    float skyCloudHash(float2 p)
    {
      float3 q = fract(float3(p.x, p.y, p.x) * 0.1031);
      q += dot(q, q.yzx + 33.33);
      return fract((q.x + q.y) * q.z);
    }

    float skyCloudNoise(float2 p)
    {
      float2 i = floor(p);
      float2 f = p - i;
      float2 u = f * f * (3.0 - 2.0 * f);
      float a = skyCloudHash(i);
      float b = skyCloudHash(i + float2(1.0, 0.0));
      float c = skyCloudHash(i + float2(0.0, 1.0));
      float d = skyCloudHash(i + float2(1.0, 1.0));
      return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
    }

    // octaves of noise, the last one faded in by the fraction of `octaves` so the detail never pops
    float skyCloudFbm(float2 p, float octaves)
    {
      float sum = 0.0;
      float amp = 0.5;
      float norm = 0.0;
      for (int i = 0; i < 7; ++i) {
        float w = saturate(octaves - float(i));
        if (w <= 0.0) break;
        sum += amp * w * skyCloudNoise(p);
        norm += amp * w;
        p = float2(1.6 * p.x + 1.2 * p.y, -1.2 * p.x + 1.6 * p.y) + float2(5.3, 1.7);
        amp *= 0.5;
      }
      return sum / max(norm, 1e-4);
    }

    // how much cloud stands over a point `x` km across the layer
    float skyCloudCover(float2 x, float4 shape, float4 look, float octaves)
    {
      float2 p = (x + float2(look.z, 0.35 * look.z)) / shape.z;

      // the wind tears the heaps into rags by warping them with a coarser noise, and draws them out along its way
      float2 warp = float2(skyCloudFbm(p * 0.31 + float2(3.1, 7.7), 3.0),
                           skyCloudFbm(p * 0.31 + float2(-5.2, 1.3), 3.0)) - 0.5;
      p += warp * (2.5 * look.y);
      float n = skyCloudFbm(float2(p.x / (1.0 + look.y), p.y), octaves);

      float edge = mix(0.72, 0.28, shape.x);
      float soft = 0.02 + 0.2 * look.x;

      // an overcast sky has a thin veil over it even between its clouds
      return max(smoothstep(edge - soft, edge + soft, n), 0.7 * smoothstep(0.85, 1.0, shape.x));
    }

    // the sheet is heavier in some places than others, so light comes through where it is thin and the heavy parts hang
    // dark
    float skyCloudHeft(float2 x, float4 shape, float4 look)
    {
      float2 wide = (x + float2(look.z, 0.35 * look.z)) / (2.6 * shape.z);
      float thin = mix(0.06, 0.45, smoothstep(0.85, 1.0, shape.x));
      return mix(thin, 1.0, smoothstep(0.3, 0.68, skyCloudFbm(float2(wide.x / (1.0 + 0.5 * look.y), wide.y) + 11.7, 4.0)));
    }

    // how much of the sun's or moon's light the clouds let through to a point `p` in km. a cloud scatters most of what
    // it takes straight on, so only part of its depth counts against the light
    float skyCloudShadow(float3 p, float3 light, float4 shape, float4 look)
    {
      if (look.w <= 1.0 || light.y <= 0.02) return 1.0;
      float deep = 0.15 + 0.4 * shape.z;
      float2 x = p.xz + light.xz * ((shape.y + 0.4 * deep - p.y) / light.y);
      float cover = skyCloudCover(x, shape, look, 5.0);
      float through = exp(-2.0 * shape.w * cover * cover * skyCloudHeft(x, shape, look) * deep / light.y);
      return mix(1.0, through, look.w - 1.0);
    }

    // under an overcast the clear sky loses its own color to the light the clouds scatter
    float3 skyOvercast(float3 clear, float3 lightE, float4 shape)
    {
      const float3 weights = float3(0.2126, 0.7152, 0.0722);
      float3 grey = lightE * (dot(clear, weights) / max(dot(lightE, weights), 1e-6));
      return mix(clear, grey, smoothstep(0.6, 1.0, shape.x));
    }

    float skyCloudHash3(float3 p)
    {
      p = fract(p * 0.1031);
      p += dot(p, p.zyx + 31.32);
      return fract((p.x + p.y) * p.z);
    }

    // value noise in three dimensions, for the billows that boil up out of the heaps
    float skyCloudNoise3(float3 p)
    {
      float3 i = floor(p);
      float3 f = p - i;
      float3 u = f * f * (3.0 - 2.0 * f);
      float a = mix(skyCloudHash3(i), skyCloudHash3(i + float3(1.0, 0.0, 0.0)), u.x);
      float b = mix(skyCloudHash3(i + float3(0.0, 1.0, 0.0)), skyCloudHash3(i + float3(1.0, 1.0, 0.0)), u.x);
      float c = mix(skyCloudHash3(i + float3(0.0, 0.0, 1.0)), skyCloudHash3(i + float3(1.0, 0.0, 1.0)), u.x);
      float d = mix(skyCloudHash3(i + float3(0.0, 1.0, 1.0)), skyCloudHash3(i + float3(1.0, 1.0, 1.0)), u.x);
      return mix(mix(a, b, u.y), mix(c, d, u.y), u.z);
    }

    float skyCloudPhase(float c, float g)
    {
      float d = 1.0 + g * g - 2.0 * g * c;
      return (1.0 - g * g) / (12.5663706 * d * sqrt(d));
    }

    // the billows a cloud has up close, above 0 on their folds and below it between them. they are much smaller than the
    // heaps and curl round one another
    float skyCloudBillow(float2 x, float4 shape, float4 look, float octaves)
    {
      float2 p = (x + float2(look.z, 0.35 * look.z)) / (0.42 * shape.z);
      p.x /= 1.0 + 0.6 * look.y;
      p += 0.35 * (float2(skyCloudFbm(p * 0.9 + float2(1.7, 9.2), 3.0), skyCloudFbm(p * 0.9 + float2(8.3, 2.8), 3.0)) - 0.5);
      float sum = 0.0;
      float amp = 0.5;
      float norm = 0.0;
      for (int i = 0; i < 7; ++i) {
        float w = clamp(octaves - float(i), 0.0, 1.0);
        if (w <= 0.0) break;
        float n = 2.0 * skyCloudNoise(p) - 1.0;
        sum += amp * w * (1.0 - sqrt(n * n + 0.004));
        norm += amp * w;
        p = float2(1.6 * p.x + 1.2 * p.y, -1.2 * p.x + 1.6 * p.y) + float2(3.3, 7.1);
        amp *= 0.56;
      }
      return norm > 0.0 ? sum / norm - 0.62 : 0.0;
    }

    // the cover with its billows worked into it, most of all along its edges, and thin rags in the breaks
    float skyCloudRagged(float cover, float billow, float detail)
    {
      float edge = 4.0 * cover * (1.0 - cover);
      float crisp = mix(cover, smoothstep(0.08, 0.92, cover), detail);
      float rags = 0.42 * smoothstep(-0.12, 0.34, billow) * (1.0 - cover);
      return saturate(crisp + detail * (billow * (0.35 + 0.9 * edge) + rags));
    }

    // how dense the cloud is at `p` km from the eye, `high` of the way up through the layer. the cloud lies in a
    // shallow sheet that thins softly toward its top and bottom, and fine noise drawn out along the wind wears its thin
    // edges into wisps while the thick middle stays whole
    float skyCloudDensity(float3 p, float high, float4 shape, float4 look, float octaves, bool wisps, float detail)
    {
      float cover = skyCloudCover(p.xz, shape, look, octaves);
      if (cover <= 0.0) return 0.0;
      if (wisps && detail > 0.0) {
        cover = skyCloudRagged(cover, skyCloudBillow(p.xz, shape, look, octaves - 1.2), detail);
      }
      float crown = 0.35 + 0.45 * cover;
      float body = smoothstep(0.0, 0.3, high) * (1.0 - smoothstep(crown * 0.35, crown, high));
      float dense = cover * cover * body;
      float heft = skyCloudHeft(p.xz, shape, look);
      if (!wisps || dense <= 0.0) return dense * heft;
      float3 q = p / (0.05 * shape.z) + float3(look.z / (0.05 * shape.z), 0.0, 0.0);
      q.x *= 0.4;
      float wear = 0.5 * skyCloudNoise3(q) + 0.32 * skyCloudNoise3(q * 3.1) + 0.18 * skyCloudNoise3(q * 8.3);
      float bite = wear * mix(0.25, 0.75, 1.0 - dense);
      return saturate((dense - bite) / max(1.0 - bite, 1e-3)) * heft;
    }

    // the light the layer sends along `d` and how much of the sky behind it shows through, in sky space with y up.
    // `light` points at the sun or moon, `lightE` is its light, `ambient` is the clear sky overhead, `pixel` is the
    // angle a pixel spans, `glow` is how bright the higher cloud above the layer is and `detail` is how much fine billow
    // the cloud has. the ray marches up through the layer, and each step looks toward the light through the cloud above
    // it
    float4 skyClouds(float3 d, float3 light, float3 lightE, float3 ambient, float pixel, float4 shape, float4 look,
                     float glow, float detail)
    {
      if (look.w < 0.5 || d.y <= 0.0) return float4(0.0, 0.0, 0.0, 1.0);

      // the layer is a shell round the earth from its base up through its depth, so it sinks to the horizon instead
      // of running out flat to infinity, and a grazing ray is cut short where the haze would hide the rest anyway
      const float earth = 6360.0;
      float mu = d.y;
      float base = shape.y;
      float deep = 0.15 + 0.4 * shape.z;
      float crown = base + deep;
      float enter = -earth * mu + sqrt(earth * earth * mu * mu + 2.0 * earth * base + base * base);
      float leave = -earth * mu + sqrt(earth * earth * mu * mu + 2.0 * earth * crown + crown * crown);
      leave = min(leave, enter + 30.0 * deep);

      // a pixel spans more of the layer toward the horizon, so the finer octaves fade out there
      float footprint = enter * pixel / max(mu, 0.05);
      float octaves = clamp(log2(shape.z / max(footprint, 1e-4)) - 0.5, 1.0, 7.0);
      float fade = smoothstep(0.0, 0.08, mu);

      float3 l = normalize(light);
      float c = dot(d, l);
      float sigma = 20.0 * shape.w;
      float reach = 0.18 * deep;

      const int steps = 32;
      float dt = (leave - enter) / float(steps);
      float jitter = skyCloudHash(d.xz * 4096.0 + d.y * 977.0);
      float3 sum = float3(0.0);
      float T = 1.0;
      for (int k = 0; k < steps && T > 0.01; ++k) {
        float3 p = d * (enter + (float(k) + jitter) * dt);
        float high = saturate((length(p + float3(0.0, earth, 0.0)) - earth - base) / deep);
        float dense = skyCloudDensity(p, high, shape, look, octaves, true, detail) * fade;
        if (dense <= 1e-3) continue;

        float shade = 0.0;
        for (int j = 1; j <= 4; ++j) {
          float3 q = p + l * (reach * float(j));
          float up = (length(q + float3(0.0, earth, 0.0)) - earth - base) / deep;
          if (up > 1.0 || up < 0.0) break;
          shade += skyCloudDensity(q, up, shape, look, max(octaves - 2.0, 1.0), false, 0.0);
        }
        float depth = sigma * shade * reach;

        // light scattered many times goes deeper and spreads wider, a lobe toward the light silvers the edges round
        // the moon and a weak one back lifts the side away from it
        float3 direct = float3(0.0);
        float a = 1.0;
        float b = 1.0;
        for (int n = 0; n < 5; ++n) {
          float phase = mix(skyCloudPhase(c, 0.75 * a), skyCloudPhase(c, -0.2 * a), 0.3);
          direct += lightE * (b * phase * exp(-depth * a));
          a *= 0.5;
          b *= 0.6;
        }
        float extinction = sigma * dense;
        float powder = 1.0 - exp(-2.0 * extinction * reach);
        direct *= mix(1.0, powder, 0.5);

        // the sky's light comes in from above, so the undersides of the heaps lie in their own shade and the heavier
        // the cloud overhead the darker they are
        float3 sky = ambient * mix(0.05, 0.45, exp(-0.12 * sigma * dense * (1.0 - high) * deep));
        float pass = exp(-extinction * dt);
        sum += T * (direct + sky) * (1.0 - pass);
        T *= pass;
      }

      // the sun or moon lights a higher cloud above the layer, and its light soaks down through the thin parts the same
      // way it reaches the ground, so the breaks in a storm shine and the heavy parts stay dark against them
      if (glow > 0.0) {
        float2 x = d.xz * ((base + 0.4 * deep) / max(mu, 0.02));
        float cover = skyCloudCover(x, shape, look, octaves);
        float heft = skyCloudHeft(x, shape, look);
        if (detail > 0.0) {
          float billow = skyCloudBillow(x, shape, look, octaves - 1.2);
          cover = skyCloudRagged(cover, billow, detail);
          heft *= max(1.0 + 1.6 * detail * billow, 0.1);
        }
        float soaked = exp(-2.0 * shape.w * cover * cover * heft * deep / max(mu, 0.02));

        // the breaks crowd together toward the horizon, where a detailed sky evens them out into haze
        soaked = mix(soaked, mix(0.35, soaked, smoothstep(0.02, 0.2, mu)), detail);
        sum += lightE * (0.31830989 * glow * soaked * fade);
      }
      return float4(sum, T);
    }
    """#

  /// The same layer of cloud for the GL backend.
  static let skyCloudsGLSL = #"""
    float skyCloudHash(vec2 p)
    {
      vec3 q = fract(vec3(p.x, p.y, p.x) * 0.1031);
      q += dot(q, q.yzx + 33.33);
      return fract((q.x + q.y) * q.z);
    }

    float skyCloudNoise(vec2 p)
    {
      vec2 i = floor(p);
      vec2 f = p - i;
      vec2 u = f * f * (3.0 - 2.0 * f);
      float a = skyCloudHash(i);
      float b = skyCloudHash(i + vec2(1.0, 0.0));
      float c = skyCloudHash(i + vec2(0.0, 1.0));
      float d = skyCloudHash(i + vec2(1.0, 1.0));
      return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
    }

    float skyCloudFbm(vec2 p, float octaves)
    {
      float sum = 0.0;
      float amp = 0.5;
      float norm = 0.0;
      for (int i = 0; i < 7; ++i) {
        float w = clamp(octaves - float(i), 0.0, 1.0);
        if (w <= 0.0) break;
        sum += amp * w * skyCloudNoise(p);
        norm += amp * w;
        p = vec2(1.6 * p.x + 1.2 * p.y, -1.2 * p.x + 1.6 * p.y) + vec2(5.3, 1.7);
        amp *= 0.5;
      }
      return sum / max(norm, 1e-4);
    }

    float skyCloudCover(vec2 x, vec4 shape, vec4 look, float octaves)
    {
      vec2 p = (x + vec2(look.z, 0.35 * look.z)) / shape.z;
      vec2 warp = vec2(skyCloudFbm(p * 0.31 + vec2(3.1, 7.7), 3.0),
                       skyCloudFbm(p * 0.31 + vec2(-5.2, 1.3), 3.0)) - 0.5;
      p += warp * (2.5 * look.y);
      float n = skyCloudFbm(vec2(p.x / (1.0 + look.y), p.y), octaves);

      float edge = mix(0.72, 0.28, shape.x);
      float soft = 0.02 + 0.2 * look.x;
      return max(smoothstep(edge - soft, edge + soft, n), 0.7 * smoothstep(0.85, 1.0, shape.x));
    }

    float skyCloudHeft(vec2 x, vec4 shape, vec4 look)
    {
      vec2 wide = (x + vec2(look.z, 0.35 * look.z)) / (2.6 * shape.z);
      float thin = mix(0.06, 0.45, smoothstep(0.85, 1.0, shape.x));
      return mix(thin, 1.0, smoothstep(0.3, 0.68, skyCloudFbm(vec2(wide.x / (1.0 + 0.5 * look.y), wide.y) + 11.7, 4.0)));
    }

    float skyCloudShadow(vec3 p, vec3 light, vec4 shape, vec4 look)
    {
      if (look.w <= 1.0 || light.y <= 0.02) return 1.0;
      float deep = 0.15 + 0.4 * shape.z;
      vec2 x = p.xz + light.xz * ((shape.y + 0.4 * deep - p.y) / light.y);
      float cover = skyCloudCover(x, shape, look, 5.0);
      float through = exp(-2.0 * shape.w * cover * cover * skyCloudHeft(x, shape, look) * deep / light.y);
      return mix(1.0, through, look.w - 1.0);
    }

    vec3 skyOvercast(vec3 clear, vec3 lightE, vec4 shape)
    {
      const vec3 weights = vec3(0.2126, 0.7152, 0.0722);
      vec3 grey = lightE * (dot(clear, weights) / max(dot(lightE, weights), 1e-6));
      return mix(clear, grey, smoothstep(0.6, 1.0, shape.x));
    }

    float skyCloudHash3(vec3 p)
    {
      p = fract(p * 0.1031);
      p += dot(p, p.zyx + 31.32);
      return fract((p.x + p.y) * p.z);
    }

    float skyCloudNoise3(vec3 p)
    {
      vec3 i = floor(p);
      vec3 f = p - i;
      vec3 u = f * f * (3.0 - 2.0 * f);
      float a = mix(skyCloudHash3(i), skyCloudHash3(i + vec3(1.0, 0.0, 0.0)), u.x);
      float b = mix(skyCloudHash3(i + vec3(0.0, 1.0, 0.0)), skyCloudHash3(i + vec3(1.0, 1.0, 0.0)), u.x);
      float c = mix(skyCloudHash3(i + vec3(0.0, 0.0, 1.0)), skyCloudHash3(i + vec3(1.0, 0.0, 1.0)), u.x);
      float d = mix(skyCloudHash3(i + vec3(0.0, 1.0, 1.0)), skyCloudHash3(i + vec3(1.0, 1.0, 1.0)), u.x);
      return mix(mix(a, b, u.y), mix(c, d, u.y), u.z);
    }

    float skyCloudPhase(float c, float g)
    {
      float d = 1.0 + g * g - 2.0 * g * c;
      return (1.0 - g * g) / (12.5663706 * d * sqrt(d));
    }

    float skyCloudBillow(vec2 x, vec4 shape, vec4 look, float octaves)
    {
      vec2 p = (x + vec2(look.z, 0.35 * look.z)) / (0.42 * shape.z);
      p.x /= 1.0 + 0.6 * look.y;
      p += 0.35 * (vec2(skyCloudFbm(p * 0.9 + vec2(1.7, 9.2), 3.0), skyCloudFbm(p * 0.9 + vec2(8.3, 2.8), 3.0)) - 0.5);
      float sum = 0.0;
      float amp = 0.5;
      float norm = 0.0;
      for (int i = 0; i < 7; ++i) {
        float w = clamp(octaves - float(i), 0.0, 1.0);
        if (w <= 0.0) break;
        float n = 2.0 * skyCloudNoise(p) - 1.0;
        sum += amp * w * (1.0 - sqrt(n * n + 0.004));
        norm += amp * w;
        p = vec2(1.6 * p.x + 1.2 * p.y, -1.2 * p.x + 1.6 * p.y) + vec2(3.3, 7.1);
        amp *= 0.56;
      }
      return norm > 0.0 ? sum / norm - 0.62 : 0.0;
    }

    float skyCloudRagged(float cover, float billow, float detail)
    {
      float edge = 4.0 * cover * (1.0 - cover);
      float crisp = mix(cover, smoothstep(0.08, 0.92, cover), detail);
      float rags = 0.42 * smoothstep(-0.12, 0.34, billow) * (1.0 - cover);
      return clamp(crisp + detail * (billow * (0.35 + 0.9 * edge) + rags), 0.0, 1.0);
    }

    float skyCloudDensity(vec3 p, float high, vec4 shape, vec4 look, float octaves, bool wisps, float detail)
    {
      float cover = skyCloudCover(p.xz, shape, look, octaves);
      if (cover <= 0.0) return 0.0;
      if (wisps && detail > 0.0) {
        cover = skyCloudRagged(cover, skyCloudBillow(p.xz, shape, look, octaves - 1.2), detail);
      }
      float crown = 0.35 + 0.45 * cover;
      float body = smoothstep(0.0, 0.3, high) * (1.0 - smoothstep(crown * 0.35, crown, high));
      float dense = cover * cover * body;
      float heft = skyCloudHeft(p.xz, shape, look);
      if (!wisps || dense <= 0.0) return dense * heft;
      vec3 q = p / (0.05 * shape.z) + vec3(look.z / (0.05 * shape.z), 0.0, 0.0);
      q.x *= 0.4;
      float wear = 0.5 * skyCloudNoise3(q) + 0.32 * skyCloudNoise3(q * 3.1) + 0.18 * skyCloudNoise3(q * 8.3);
      float bite = wear * mix(0.25, 0.75, 1.0 - dense);
      return clamp((dense - bite) / max(1.0 - bite, 1e-3), 0.0, 1.0) * heft;
    }

    vec4 skyClouds(vec3 d, vec3 light, vec3 lightE, vec3 ambient, float pixel, vec4 shape, vec4 look, float glow,
                   float detail)
    {
      if (look.w < 0.5 || d.y <= 0.0) return vec4(0.0, 0.0, 0.0, 1.0);

      const float earth = 6360.0;
      float mu = d.y;
      float base = shape.y;
      float deep = 0.15 + 0.4 * shape.z;
      float crown = base + deep;
      float enter = -earth * mu + sqrt(earth * earth * mu * mu + 2.0 * earth * base + base * base);
      float leave = -earth * mu + sqrt(earth * earth * mu * mu + 2.0 * earth * crown + crown * crown);
      leave = min(leave, enter + 30.0 * deep);

      float footprint = enter * pixel / max(mu, 0.05);
      float octaves = clamp(log2(shape.z / max(footprint, 1e-4)) - 0.5, 1.0, 7.0);
      float fade = smoothstep(0.0, 0.08, mu);

      vec3 l = normalize(light);
      float c = dot(d, l);
      float sigma = 20.0 * shape.w;
      float reach = 0.18 * deep;

      const int steps = 32;
      float dt = (leave - enter) / float(steps);
      float jitter = skyCloudHash(d.xz * 4096.0 + d.y * 977.0);
      vec3 sum = vec3(0.0);
      float T = 1.0;
      for (int k = 0; k < steps && T > 0.01; ++k) {
        vec3 p = d * (enter + (float(k) + jitter) * dt);
        float high = clamp((length(p + vec3(0.0, earth, 0.0)) - earth - base) / deep, 0.0, 1.0);
        float dense = skyCloudDensity(p, high, shape, look, octaves, true, detail) * fade;
        if (dense <= 1e-3) continue;

        float shade = 0.0;
        for (int j = 1; j <= 4; ++j) {
          vec3 q = p + l * (reach * float(j));
          float up = (length(q + vec3(0.0, earth, 0.0)) - earth - base) / deep;
          if (up > 1.0 || up < 0.0) break;
          shade += skyCloudDensity(q, up, shape, look, max(octaves - 2.0, 1.0), false, 0.0);
        }
        float depth = sigma * shade * reach;

        vec3 direct = vec3(0.0);
        float a = 1.0;
        float b = 1.0;
        for (int n = 0; n < 5; ++n) {
          float phase = mix(skyCloudPhase(c, 0.75 * a), skyCloudPhase(c, -0.2 * a), 0.3);
          direct += lightE * (b * phase * exp(-depth * a));
          a *= 0.5;
          b *= 0.6;
        }
        float extinction = sigma * dense;
        float powder = 1.0 - exp(-2.0 * extinction * reach);
        direct *= mix(1.0, powder, 0.5);

        vec3 sky = ambient * mix(0.05, 0.45, exp(-0.12 * sigma * dense * (1.0 - high) * deep));
        float pass = exp(-extinction * dt);
        sum += T * (direct + sky) * (1.0 - pass);
        T *= pass;
      }

      if (glow > 0.0) {
        vec2 x = d.xz * ((base + 0.4 * deep) / max(mu, 0.02));
        float cover = skyCloudCover(x, shape, look, octaves);
        float heft = skyCloudHeft(x, shape, look);
        if (detail > 0.0) {
          float billow = skyCloudBillow(x, shape, look, octaves - 1.2);
          cover = skyCloudRagged(cover, billow, detail);
          heft *= max(1.0 + 1.6 * detail * billow, 0.1);
        }
        float soaked = exp(-2.0 * shape.w * cover * cover * heft * deep / max(mu, 0.02));
        soaked = mix(soaked, mix(0.35, soaked, smoothstep(0.02, 0.2, mu)), detail);
        sum += lightE * (0.31830989 * glow * soaked * fade);
      }
      return vec4(sum, T);
    }
    """#

  /// The lightning in the default sky, for the background. It takes its noise from the clouds.
  static let skyLightningMSL = #"""
    // how far a channel has wandered to the side at a height, which is jagged at every size
    float skyBoltPath(float y, float seed)
    {
      float x = 0.0;
      float reach = 0.05;
      float often = 6.0;
      for (int i = 0; i < 6; ++i) {
        x += reach * (2.0 * skyCloudNoise(float2(y * often + seed * 97.0, seed * 31.0 + float(i) * 7.3)) - 1.0);
        reach *= 0.52;
        often *= 2.15;
      }
      return x;
    }

    // the light of a channel seen some way to its side: a hot core, and the air glowing around it
    float skyBoltLight(float away, float width)
    {
      float core = away / width;
      return exp(-core * core) + 0.05 * exp(-away / 0.007) + 0.008 * exp(-away / 0.045);
    }

    // The strike as the sky shows it: the cloud it comes from lit from the inside, and its bolt with the branches that
    // reach out of it. `cloud` is how much cloud the ray meets.
    float3 skyLightning(float3 s, float3 l, float4 strike, float seed, float cloud, float pixel)
    {
      float2 a = normalize(s.xz + float2(1e-5, 0.0));
      float2 b = normalize(l.xz + float2(1e-5, 0.0));
      float x = atan2(b.y * a.x - b.x * a.y, dot(a, b));
      float y = asin(clamp(s.y, -1.0, 1.0));
      float top = asin(clamp(l.y, -1.0, 1.0));

      float2 off = float2(x * cos(y), 0.6 * (y - top));
      float away = dot(off, off);

      // the folds of the cloud stand dark against the light inside it
      float folds = skyCloudFbm(float2(x * 3.0, y * 7.0) + seed * 40.0, 5.0);
      float inside = 0.09 * exp(-away * 60.0) + 0.018 * exp(-away * 7.0);
      float3 light = strike.rgb * (cloud * inside * smoothstep(0.32, 0.72, folds) + 0.004 * exp(-away * 8.0))
                   * smoothstep(-0.02, 0.05, y);
      if (strike.w < 1.5 || abs(x) > 0.5 || y > top || y < -0.03) return light;

      float width = max(0.0011, 0.7 * pixel);
      float start = skyBoltPath(top, seed);
      const float e = 0.002;
      float here = skyBoltPath(y, seed);
      float lean = (skyBoltPath(y + e, seed) - here) / e;
      float bolt = skyBoltLight(abs(x - (here - start)) / sqrt(1.0 + lean * lean), width);

      for (int i = 0; i < 6; ++i) {
        float own = seed + 0.137 * float(i + 1);
        float r = skyCloudHash(float2(own * 91.7, 3.1));
        float q = skyCloudHash(float2(own * 57.3, 8.9));
        float from = top * (0.95 - 0.13 * float(i) - 0.08 * r);
        float length = top * (0.18 + 0.3 * q);
        float along = (from - y) / length;
        if (along < 0.0 || along > 1.0) continue;
        float side = (i % 2 == 0 ? 1.0 : -1.0) * (0.45 + 0.7 * r);
        float path = skyBoltPath(y, own);
        float center = skyBoltPath(from, seed) - start + side * (from - y) + path - skyBoltPath(from, own);
        float slope = (skyBoltPath(y + e, own) - path) / e - side;
        bolt += 0.55 * (1.0 - along) * skyBoltLight(abs(x - center) / sqrt(1.0 + slope * slope), width * (1.0 - 0.4 * along));
      }
      return light + strike.rgb * min(4.0 * bolt, 8.0) * smoothstep(0.0, 0.05, top - y);
    }
    """#

  /// The same lightning for the GL backend.
  static let skyLightningGLSL = #"""
    // how far a channel has wandered to the side at a height, which is jagged at every size
    float skyBoltPath(float y, float seed)
    {
      float x = 0.0;
      float reach = 0.05;
      float often = 6.0;
      for (int i = 0; i < 6; ++i) {
        x += reach * (2.0 * skyCloudNoise(vec2(y * often + seed * 97.0, seed * 31.0 + float(i) * 7.3)) - 1.0);
        reach *= 0.52;
        often *= 2.15;
      }
      return x;
    }

    // the light of a channel seen some way to its side: a hot core, and the air glowing around it
    float skyBoltLight(float away, float width)
    {
      float core = away / width;
      return exp(-core * core) + 0.05 * exp(-away / 0.007) + 0.008 * exp(-away / 0.045);
    }

    // The strike as the sky shows it: the cloud it comes from lit from the inside, and its bolt with the branches that
    // reach out of it. `cloud` is how much cloud the ray meets.
    vec3 skyLightning(vec3 s, vec3 l, vec4 strike, float seed, float cloud, float pixel)
    {
      vec2 a = normalize(s.xz + vec2(1e-5, 0.0));
      vec2 b = normalize(l.xz + vec2(1e-5, 0.0));
      float x = atan(b.y * a.x - b.x * a.y, dot(a, b));
      float y = asin(clamp(s.y, -1.0, 1.0));
      float top = asin(clamp(l.y, -1.0, 1.0));

      vec2 off = vec2(x * cos(y), 0.6 * (y - top));
      float away = dot(off, off);

      // the folds of the cloud stand dark against the light inside it
      float folds = skyCloudFbm(vec2(x * 3.0, y * 7.0) + seed * 40.0, 5.0);
      float inside = 0.09 * exp(-away * 60.0) + 0.018 * exp(-away * 7.0);
      vec3 light = strike.rgb * (cloud * inside * smoothstep(0.32, 0.72, folds) + 0.004 * exp(-away * 8.0))
                   * smoothstep(-0.02, 0.05, y);
      if (strike.w < 1.5 || abs(x) > 0.5 || y > top || y < -0.03) return light;

      float width = max(0.0011, 0.7 * pixel);
      float start = skyBoltPath(top, seed);
      const float e = 0.002;
      float here = skyBoltPath(y, seed);
      float lean = (skyBoltPath(y + e, seed) - here) / e;
      float bolt = skyBoltLight(abs(x - (here - start)) / sqrt(1.0 + lean * lean), width);

      for (int i = 0; i < 6; ++i) {
        float own = seed + 0.137 * float(i + 1);
        float r = skyCloudHash(vec2(own * 91.7, 3.1));
        float q = skyCloudHash(vec2(own * 57.3, 8.9));
        float from = top * (0.95 - 0.13 * float(i) - 0.08 * r);
        float length = top * (0.18 + 0.3 * q);
        float along = (from - y) / length;
        if (along < 0.0 || along > 1.0) continue;
        float side = (i % 2 == 0 ? 1.0 : -1.0) * (0.45 + 0.7 * r);
        float path = skyBoltPath(y, own);
        float center = skyBoltPath(from, seed) - start + side * (from - y) + path - skyBoltPath(from, own);
        float slope = (skyBoltPath(y + e, own) - path) / e - side;
        bolt += 0.55 * (1.0 - along) * skyBoltLight(abs(x - center) / sqrt(1.0 + slope * slope), width * (1.0 - 0.4 * along));
      }
      return light + strike.rgb * min(4.0 * bolt, 8.0) * smoothstep(0.0, 0.05, top - y);
    }
    """#
}
