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
  /// The waves of the water plane, shared by its surface and the caustics under it.
  static let waterMSL = #"""
    // Each wave's direction in xy, its length in meters in z, and its slope in w. Uneven angles make the caustics a
    // loose net.
    constant float4 waterWaveTable[8] = { float4(1.0, 0.2, 7.0, 0.07), float4(0.6, 1.0, 3.1, 0.06),
                                          float4(-0.7, 0.5, 1.3, 0.05), float4(0.2, -1.0, 0.55, 0.035),
                                          float4(-0.921, -0.391, 0.8, 0.04), float4(0.94, 0.342, 0.42, 0.03),
                                          float4(-0.766, 0.643, 0.33, 0.025), float4(-0.423, -0.906, 0.27, 0.02) };

    // The long waves that a wide water raises on top of the ripples, with lengths in meters before they grow with its
    // width.
    constant float4 waterSwellTable[4] = { float4(0.866, 0.5, 7.0, 0.045), float4(0.208, 0.978, 5.1, 0.04),
                                           float4(0.996, -0.087, 3.7, 0.035), float4(0.559, 0.829, 2.6, 0.03) };

    // The ripples' directions once the wind has room to line them up behind the swell. They are still spread out so the
    // caustics form a net.
    constant float2 waterWindTable[8] = { float2(0.866, 0.5), float2(0.469, 0.883), float2(0.982, -0.191), float2(0.035, 0.999),
                                          float2(0.978, 0.208), float2(0.743, 0.669), float2(0.906, -0.423), float2(0.225, 0.974) };

    // The open sea's three tiles of waves, with whether each is on in x, how steep it is in y, and every wave's slope
    // variance in z.
    struct WaterOcean
    {
      texture2d<float> tile0;
      texture2d<float> tile1;
      texture2d<float> tile2;
      float4 state;
    };

    // Returns the open sea's slope at p in meters, with each tile read at the mip whose texels are a quarter of the
    // shortest wave kept.
    float2 waterOceanSlope(WaterOcean ocean, float2 p, float shortest)
    {
      constexpr sampler wrap(address::repeat, filter::linear, mip_filter::linear);
      float2 g = float2(0.0);
      float3 lengths = float3(250.0, 37.0, 5.3);
      float3 lod = max(log2(max(shortest, 1e-4) / (4.0 * lengths / 256.0)), 0.0);
      g += ocean.tile0.sample(wrap, p / lengths.x, level(lod.x)).xy;
      g += ocean.tile1.sample(wrap, p / lengths.y, level(lod.y)).xy;
      g += ocean.tile2.sample(wrap, p / lengths.z, level(lod.z)).xy;
      return g * ocean.state.y;
    }

    // Returns the slope variance of the sea's waves shorter than `shortest`, spread evenly over the octaves from 4 cm
    // to the longest.
    float waterOceanVariance(WaterOcean ocean, float shortest)
    {
      return ocean.state.z * ocean.state.y * ocean.state.y * saturate(log2(max(shortest, 0.04) / 0.04) / 11.0);
    }

    // Returns how much longer the swell runs over `fetch` meters of water, which is none over a pool or a pond.
    float waterSwellScale(float fetch)
    {
      return clamp(sqrt(fetch / 60.0), 1.0, 8.0);
    }

    // Returns how far the water is from a pool toward open sea, which is 0 up to 60 meters across and 1 from 240.
    float waterOpen(float fetch)
    {
      return saturate((waterSwellScale(fetch) - 1.0) * 0.5);
    }

    // Returns a swell wave at its length over `fetch`, with its slope fading in as the water widens.
    float4 waterSwell(int i, float fetch)
    {
      float scale = waterSwellScale(fetch);
      float4 wave = waterSwellTable[i];
      return float4(wave.xy, wave.z * scale, wave.w * waterOpen(fetch));
    }

    // Returns how much longer and steeper the ripples run over `fetch` meters. They grow slower than the swell, so a
    // shallow bed still focuses them.
    float waterRippleScale(float fetch)
    {
      return sqrt(waterSwellScale(fetch));
    }

    // The ripples grow with the water, so the caustics they draw keep pace with the waves on top.
    float4 waterWave(int i, float fetch)
    {
      if (i >= 8) return waterSwell(i - 8, fetch);

      float scale = waterRippleScale(fetch);
      float4 wave = waterWaveTable[i];
      float2 direction = mix(wave.xy, waterWindTable[i] * length(wave.xy), waterOpen(fetch));
      return float4(direction, wave.z * scale, wave.w * scale);
    }

    // Returns the finest wave that still draws its own caustic at `depth`, since the sun's half degree disc smears
    // anything shorter.
    float waterCausticShortest(float depth, float shortest)
    {
      return max(shortest, depth * 0.0093 * 3.0);
    }

    // Returns a random value from 0 to 1 for a cell.
    float hash21(float2 p)
    {
      p = fract(p * float2(123.34, 456.21));
      p += dot(p, p + 45.32);
      return fract(p.x * p.y);
    }

    // Value noise blended along a quintic curve.
    float vnoise(float2 p)
    {
      float2 i = floor(p);
      float2 f = fract(p);
      float2 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);

      float a = hash21(i);
      float b = hash21(i + float2(1.0, 0.0));
      float c = hash21(i + float2(0.0, 1.0));
      float d = hash21(i + float2(1.0, 1.0));

      return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
    }

    // Returns an offset from -1 to 1 from two octaves of value noise.
    float2 fbmWarp2(float2 p, float time)
    {
      const float2x2 rot = float2x2(0.8, -0.6, 0.6, 0.8);

      // The octaves drift in slightly different directions so the warp flows.
      float2 p1 = p + float2(time * 0.15, -time * 0.11);
      float2 n1 = float2(vnoise(p1), vnoise(p1 + float2(17.3, 31.7)));

      float2 p2 = rot * (p * 2.03) + float2(-time * 0.21, time * 0.17);
      float2 n2 = float2(vnoise(p2), vnoise(p2 + float2(43.1, 11.9)));

      // Weight the octaves and center them on zero.
      return ((n1 * 0.65 + n2 * 0.35) - 0.5) * 2.0;
    }

    // Warps where the waves are read, so the lines bend without doubling up.
    float2 waterWarp(float2 p, float time, float shortest, float fetch)
    {
      float size = max(shortest, 0.45 * waterRippleScale(fetch));
      float frequency = 1.5 / size;
      float fade = shortest > 0.0 ? saturate((1.0 / frequency) / shortest - 1.0) : 1.0;
      return p + fbmWarp2(p * frequency, time) * (size * 0.22 * fade);
    }

    // Returns how much of a wave shows. Waves too short for a pixel to hold fade out.
    float waterWeight(float4 wave, float shortest)
    {
      return shortest > 0.0 ? saturate(wave.z / shortest - 1.0) : 1.0;
    }

    // The open sea around p, with how hard the wind blows on each group of waves and how far their crests have
    // wandered.
    struct WaterPatch
    {
      float3 gusts;
      float4 meander;
    };

    // Patches many waves wide drift downwind, so the summed waves stop repeating across the sea.
    WaterPatch waterPatch(float2 p, float time, float fetch)
    {
      WaterPatch patch = { float3(1.0), float4(0.0) };
      float open = waterOpen(fetch);
      if (open <= 0.0) return patch;

      float2 drift = waterWindTable[0] * time * 0.6;
      float2 ripples = (p - drift) / (15.0 * waterRippleScale(fetch));
      float2 swell = (p - drift * 0.5) / (20.0 * waterSwellScale(fetch));
      float3 n = float3(vnoise(ripples), vnoise(ripples + float2(37.1, 11.3)), vnoise(swell + float2(5.7, 63.9)));
      patch.gusts = mix(float3(1.0), 0.3 + 1.4 * n, open);

      // The crests bend over a few patches, each wave by its own mix of two slow fields.
      float4 m = float4(vnoise(ripples * 0.6 + float2(71.3, 2.9)), vnoise(ripples * 0.6 + float2(13.7, 91.1)),
                        vnoise(swell * 0.8 + float2(29.3, 47.9)), vnoise(swell * 0.8 + float2(83.1, 17.3)));
      patch.meander = (m - 0.5) * (2.0 * open);
      return patch;
    }

    // Returns the gust a wave feels, which is its share of the wind patches at p.
    float waterGust(int i, WaterPatch patch)
    {
      return i >= 8 ? patch.gusts.z : ((i & 1) ? patch.gusts.y : patch.gusts.x);
    }

    // Returns how far a wave's crests have wandered at p, in radians of its phase, up to a cycle and a half either way.
    float waterMeander(int i, WaterPatch patch)
    {
      float angle = float(i) * 2.39996;
      float2 m = i >= 8 ? patch.meander.zw : patch.meander.xy;
      return 9.42478 * dot(m, float2(cos(angle), sin(angle)));
    }

    // Returns the slope of the summed waves at p in meters.
    float2 waterSineSlope(float2 p, float time, float shortest, float fetch)
    {
      WaterPatch patch = waterPatch(p, time, fetch);
      float2 g = float2(0.0);
      for (int i = 0; i < 12; ++i) {
        float4 wave = waterWave(i, fetch);
        float weight = waterWeight(wave, shortest);
        if (weight <= 0.0 || wave.w <= 0.0) continue;

        float2 d = normalize(wave.xy);
        float k = 6.2831853 / wave.z;
        float phase = k * dot(d, p) + time * sqrt(9.81 * k) + waterMeander(i, patch);
        g += d * wave.w * cos(phase) * weight * waterGust(i, patch);
      }

      // The slopes are held a little low, so a seabed a few meters down gets single crisp lines.
      return g * 0.85;
    }

    // Returns how far the water is toward the open sea's waves, which is 0 over a pool and 1 once it is wide.
    float waterOceanWeight(WaterOcean ocean, float fetch)
    {
      return ocean.state.x > 0.5 ? waterOpen(fetch) : 0.0;
    }

    // Returns the slope of the waves at p in meters, using the summed waves over a pool and the sea's spectrum over
    // open water.
    float2 waterSlope(WaterOcean ocean, float2 p, float time, float shortest, float fetch)
    {
      float open = waterOceanWeight(ocean, fetch);
      if (open >= 1.0) return waterOceanSlope(ocean, p, shortest);
      float2 g = waterSineSlope(p, time, shortest, fetch);
      return open > 0.0 ? mix(g, waterOceanSlope(ocean, p, shortest), open) : g;
    }

    // Returns the slope variance of the summed waves that are too short for a pixel to hold, which is what they leave
    // behind as roughness.
    float waterSineVariance(float shortest, float fetch)
    {
      float variance = 0.0;
      for (int i = 0; i < 12; ++i) {
        float4 wave = waterWave(i, fetch);
        float weight = waterWeight(wave, shortest);
        float slope = wave.w * 0.85;
        variance += 0.5 * slope * slope * (1.0 - weight * weight);
      }

      return variance;
    }

    // Returns the slope variance of the waves that are too short for a pixel to hold.
    float waterSlopeVariance(WaterOcean ocean, float shortest, float fetch)
    {
      float open = waterOceanWeight(ocean, fetch);
      if (open >= 1.0) return waterOceanVariance(ocean, shortest);
      return mix(waterSineVariance(shortest, fetch), waterOceanVariance(ocean, shortest), open);
    }

    // Returns where light coming down along `incident` lands at a depth under the surface point s, with z up.
    float2 waterLanding(WaterOcean ocean, float2 s, float3 incident, float depth, float ior, float time, float shortest, float fetch)
    {
      float2 g = waterSlope(ocean, s, time, shortest, fetch);
      float3 r = refract(incident, normalize(float3(-g, 1.0)), 1.0 / ior);
      if (r.z > -1e-3) return s;

      return s + r.xy * (depth / -r.z);
    }

    // Returns how much brighter the waves make the light reaching p, which is the area it left the surface over the
    // area it lands on.
    float waterCaustic(WaterOcean ocean, float2 p, float depth, float3 incident, float ior, float time, float shortest, float fetch)
    {
      if (depth <= 0.0 || incident.z > -1e-3) return 1.0;

      shortest = waterCausticShortest(depth, shortest);
      // The sea's spectrum never repeats, so only the summed waves need their lines bent.
      if (waterOceanWeight(ocean, fetch) < 1.0) p = waterWarp(p, time, shortest, fetch);

      // Walk back up the ray to the surface point it came through, first on calm water and then with the waves.
      float3 calm = refract(incident, float3(0.0, 0.0, 1.0), 1.0 / ior);
      float2 s = p - calm.xy * (depth / -calm.z);
      s += p - waterLanding(ocean, s, incident, depth, ior, time, shortest, fetch);

      // Use a small patch so the thin lines stay delicate.
      float e = 0.008;
      float2 here = waterLanding(ocean, s, incident, depth, ior, time, shortest, fetch);
      float2 dx = waterLanding(ocean, s + float2(e, 0.0), incident, depth, ior, time, shortest, fetch) - here;
      float2 dy = waterLanding(ocean, s + float2(0.0, e), incident, depth, ior, time, shortest, fetch) - here;
      float spread = abs(dx.x * dy.y - dx.y * dy.x) / (e * e);

      // A focus gathers light without end, so the lines are held to a finite brightness.
      return min(1.0 / sqrt(spread * spread + 0.0004), 25.0);
    }

    // Returns the slope of the summed waves at p, with how it changes across p stored in h as xx, xy and yy.
    float2 waterSineSlopeCurve(float2 p, float time, float shortest, float fetch, thread float3& h)
    {
      WaterPatch patch = waterPatch(p, time, fetch);
      float2 g = float2(0.0);
      h = float3(0.0);
      for (int i = 0; i < 12; ++i) {
        float4 wave = waterWave(i, fetch);
        float weight = waterWeight(wave, shortest);
        if (weight <= 0.0 || wave.w <= 0.0) continue;

        float2 d = normalize(wave.xy);
        float k = 6.2831853 / wave.z;
        float phase = k * dot(d, p) + time * sqrt(9.81 * k) + waterMeander(i, patch);
        float a = wave.w * weight * waterGust(i, patch);
        g += d * a * cos(phase);

        float bend = -a * k * sin(phase);
        h += float3(d.x * d.x, d.x * d.y, d.y * d.y) * bend;
      }

      h *= 0.85;
      return g * 0.85;
    }

    // Returns the slope of the waves at p, with how it changes across p stored in h as xx, xy and yy. The sea's is
    // found by differences a quarter wave apart.
    float2 waterSlopeCurve(WaterOcean ocean, float2 p, float time, float shortest, float fetch, thread float3& h)
    {
      float open = waterOceanWeight(ocean, fetch);
      float3 sine = float3(0.0);
      float2 g = open < 1.0 ? waterSineSlopeCurve(p, time, shortest, fetch, sine) : float2(0.0);
      if (open <= 0.0) {
        h = sine;
        return g;
      }

      float e = max(shortest * 0.25, 0.02);
      float2 x = (waterOceanSlope(ocean, p + float2(e, 0.0), shortest) - waterOceanSlope(ocean, p - float2(e, 0.0), shortest)) / (2.0 * e);
      float2 y = (waterOceanSlope(ocean, p + float2(0.0, e), shortest) - waterOceanSlope(ocean, p - float2(0.0, e), shortest)) / (2.0 * e);
      h = mix(sine, float3(x.x, 0.5 * (x.y + y.x), y.y), open);
      return mix(g, waterOceanSlope(ocean, p, shortest), open);
    }

    // Returns how far light drifts sideways per meter of depth once the surface slope g bends it.
    float2 waterDrift(float3 incident, float2 g, float ior)
    {
      float3 r = refract(incident, normalize(float3(-g, 1.0)), 1.0 / ior);
      return r.z > -1e-3 ? float2(0.0) : r.xy / -r.z;
    }

    // Returns the caustic from every surface point that sends light to p, each found by Newton steps from its own seed.
    float waterCausticAll(WaterOcean ocean, float2 p, float depth, float3 incident, float ior, float time, float shortest, float fetch)
    {
      if (depth <= 0.0 || incident.z > -1e-3) return 1.0;

      shortest = waterCausticShortest(depth, shortest);
      // The sea's spectrum never repeats, so only the summed waves need their lines bent.
      if (waterOceanWeight(ocean, fetch) < 1.0) p = waterWarp(p, time, shortest, fetch);

      float3 calm = refract(incident, float3(0.0, 0.0, 1.0), 1.0 / ior);
      float2 center = p - calm.xy * (depth / -calm.z);

      // Find how far the steepest waves can bend the light.
      float slope = 0.0;
      for (int i = 0; i < 12; ++i) {
        float4 wave = waterWave(i, fetch);
        slope += wave.w * waterWeight(wave, shortest) * mix(1.0, 1.7, waterOpen(fetch));
      }
      slope = mix(slope, 3.0 * sqrt(ocean.state.z) * ocean.state.y / 0.85, waterOceanWeight(ocean, fetch));
      float reach = depth * slope * 0.85 * (1.0 - 1.0 / ior) / (-calm.z) * 1.15 + 1e-3;

      const int seeds = 5;
      float2 roots[8];
      int found = 0;
      float total = 0.0;
      for (int gy = 0; gy < seeds; ++gy) {
        for (int gx = 0; gx < seeds; ++gx) {
          float2 s = center + (float2(gx, gy) + 0.5 - 0.5 * float(seeds)) * (2.0 * reach / float(seeds));
          float2 miss = float2(1e9);
          float det = 0.0;

          for (int k = 0; k < 5; ++k) {
            float3 h;
            float2 g = waterSlopeCurve(ocean, s, time, shortest, fetch, h);
            float2 q = waterDrift(incident, g, ior);
            float2 qx = (waterDrift(incident, g + float2(1e-3, 0.0), ior) - q) * 1e3;
            float2 qy = (waterDrift(incident, g + float2(0.0, 1e-3), ior) - q) * 1e3;

            float2 dx = float2(1.0, 0.0) + depth * (qx * h.x + qy * h.y);
            float2 dy = float2(0.0, 1.0) + depth * (qx * h.y + qy * h.z);
            miss = s + q * depth - p;
            det = dx.x * dy.y - dx.y * dy.x;
            if (dot(miss, miss) < 1e-8) break;

            float safe = abs(det) > 1e-4 ? det : (det < 0.0 ? -1e-4 : 1e-4);
            float2 step = float2(dy.y * miss.x - dy.x * miss.y, dx.x * miss.y - dx.y * miss.x) / safe;
            s -= step * min(1.0, 0.5 * reach / max(length(step), 1e-6));
          }

          // A seed that found nothing, or found the same point as another seed, adds nothing.
          if (dot(miss, miss) > 4e-6) continue;

          bool fresh = found < 8;
          for (int j = 0; j < found; ++j) fresh = fresh && distance(roots[j], s) > 2e-3;
          if (!fresh) continue;

          roots[found++] = s;
          total += min(1.0 / sqrt(det * det + 0.0004), 25.0);
        }
      }

      return min(total, 50.0);
    }

    // Returns the share of light coming down along `incident` that the calm surface lets through.
    float waterThrough(float3 incident, float ior)
    {
      float f0 = pow((ior - 1.0) / (ior + 1.0), 2.0);
      return 1.0 - (f0 + (1.0 - f0) * pow(1.0 - saturate(-incident.z), 5.0));
    }

    // Returns the share of light that reaches p through the surface and the waves, from every surface point or only the
    // nearest.
    float waterLight(WaterOcean ocean, float2 p, float depth, float3 incident, float ior, float time, float shortest, float fetch, bool every)
    {
      float through = waterThrough(incident, ior);
      return through * (every ? waterCausticAll(ocean, p, depth, incident, ior, time, shortest, fetch)
                              : waterCaustic(ocean, p, depth, incident, ior, time, shortest, fetch));
    }
    """#

  /// The sun and the local lights as they reach a point under the water plane. The shader that includes it says with
  /// `resolveWater` whether it handles water at all.
  static let underWaterMSL = #"""
    // Returns how much light reaches p through the water above it, gathered into caustics by the waves, or 1 above
    // the water. `splat` is the caustic already splatted here, -1 to search for it instead, or -2 for none where the
    // splat missed.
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

      // The splatted caustics fade out from 6 to 8 meters down, since the sun's disc blurs them away by then.
      if (splat >= 0.0) return waterThrough(down, u.u_water.z) * mix(splat, 1.0, saturate(depth * 0.5 - 3.0));
      if (splat < -1.5) return waterThrough(down, u.u_water.z);

      return waterLight(ocean, across * mpu, depth, down, u.u_water.z, u.u_waterWaves.x, shortest, u.u_waterWaves.w, u.u_waterWaves.z > 0.5);
    }

    // Returns the share of the sun that calm water would reflect onto a surface at p facing n, or 0 where it can't.
    float offWater(float3 p, float3 n, float3 travel, constant Uniforms& u)
    {
      if (!resolveWater || u.u_water.y < 0.5) return 0.0;

      bool zUp = u.u_zUp > 0.5;
      float3 at = zUp ? p : p.xzy;
      float3 down = zUp ? travel : travel.xzy;
      float3 up = down * float3(1.0, 1.0, -1.0);
      float height = at.z - u.u_water.x;
      float facing = -dot(up, zUp ? n : n.xzy);
      if (height <= 0.0 || facing <= 0.0 || down.z > -1e-3) return 0.0;

      float2 s = at.xy - up.xy * (height / up.z);
      float2 along = float2(dot(s, u.u_waterTurn.xy), s.y * u.u_waterTurn.x - s.x * u.u_waterTurn.y);
      if (any(along < u.u_waterBounds.xy) || any(along > u.u_waterBounds.zw)) return 0.0;

      // It fades out from 6 to 8 meters up, where the splatted caustics end.
      return facing * (1.0 - waterThrough(down, u.u_water.z)) * saturate(4.0 - height * u.u_waterColor.w * 0.5);
    }
    """#
}
