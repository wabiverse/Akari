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
  /// the waves of the water plane, shared by its surface and the caustics under it
  static let waterMSL = #"""
    // each wave's direction in xy, length in meters in z and slope in w, uneven angles make the caustics a loose net
    constant float4 waterWaveTable[8] = { float4(1.0, 0.2, 7.0, 0.07), float4(0.6, 1.0, 3.1, 0.06),
                                          float4(-0.7, 0.5, 1.3, 0.05), float4(0.2, -1.0, 0.55, 0.035),
                                          float4(-0.921, -0.391, 0.8, 0.04), float4(0.94, 0.342, 0.42, 0.03),
                                          float4(-0.766, 0.643, 0.33, 0.025), float4(-0.423, -0.906, 0.27, 0.02) };

    // a random value from 0 to 1 for a cell
    float hash21(float2 p)
    {
      p = fract(p * float2(123.34, 456.21));
      p += dot(p, p + 45.32);
      return fract(p.x * p.y);
    }

    // value noise blended along a quintic curve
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

    // an offset from -1 to 1 from two octaves of value noise
    float2 fbmWarp2(float2 p, float time)
    {
      const float2x2 rot = float2x2(0.8, -0.6, 0.6, 0.8);

      // the octaves drift in slightly different directions so the warp flows
      float2 p1 = p + float2(time * 0.15, -time * 0.11);
      float2 n1 = float2(vnoise(p1), vnoise(p1 + float2(17.3, 31.7)));

      float2 p2 = rot * (p * 2.03) + float2(-time * 0.21, time * 0.17);
      float2 n2 = float2(vnoise(p2), vnoise(p2 + float2(43.1, 11.9)));

      // weighted and centered on zero
      return ((n1 * 0.65 + n2 * 0.35) - 0.5) * 2.0;
    }

    // warps where the waves are read, so the lines bend without doubling up
    float2 waterWarp(float2 p, float time, float shortest)
    {
      float size = max(shortest, 0.45);
      float frequency = 1.5 / size;
      float fade = shortest > 0.0 ? saturate((1.0 / frequency) / shortest - 1.0) : 1.0;
      return p + fbmWarp2(p * frequency, time) * (size * 0.22 * fade);
    }

    // how much of a wave shows, waves too short for a pixel to hold fade out
    float waterWeight(float4 wave, float shortest)
    {
      return shortest > 0.0 ? saturate(wave.z / shortest - 1.0) : 1.0;
    }

    // the slope of the waves at p in meters
    float2 waterSlope(float2 p, float time, float shortest)
    {
      float2 g = float2(0.0);
      for (int i = 0; i < 8; ++i) {
        float4 wave = waterWaveTable[i];
        float weight = waterWeight(wave, shortest);
        if (weight <= 0.0) continue;

        float2 d = normalize(wave.xy);
        float k = 6.2831853 / wave.z;
        float phase = k * dot(d, p) + time * sqrt(9.81 * k);
        g += d * wave.w * cos(phase) * weight;
      }

      // the slopes are held a little low so a seabed a few meters down gets single crisp lines
      return g * 0.85;
    }

    // where light coming down along incident lands at a depth under the surface point s, with z up
    float2 waterLanding(float2 s, float3 incident, float depth, float ior, float time, float shortest)
    {
      float2 g = waterSlope(s, time, shortest);
      float3 r = refract(incident, normalize(float3(-g, 1.0)), 1.0 / ior);
      if (r.z > -1e-3) return s;

      return s + r.xy * (depth / -r.z);
    }

    // how much brighter the waves make the light reaching p, the area it left the surface over the area it lands on
    float waterCaustic(float2 p, float depth, float3 incident, float ior, float time, float shortest)
    {
      if (depth <= 0.0 || incident.z > -1e-3) return 1.0;

      p = waterWarp(p, time, shortest);

      // walks back up the ray to the surface point it came through, first calm and then with the waves
      float3 calm = refract(incident, float3(0.0, 0.0, 1.0), 1.0 / ior);
      float2 s = p - calm.xy * (depth / -calm.z);
      s += p - waterLanding(s, incident, depth, ior, time, shortest);

      // a small patch so the thin lines stay delicate
      float e = 0.008;
      float2 here = waterLanding(s, incident, depth, ior, time, shortest);
      float2 dx = waterLanding(s + float2(e, 0.0), incident, depth, ior, time, shortest) - here;
      float2 dy = waterLanding(s + float2(0.0, e), incident, depth, ior, time, shortest) - here;
      float spread = abs(dx.x * dy.y - dx.y * dy.x) / (e * e);

      // a focus gathers light without end, so the lines are held to a finite brightness
      return min(1.0 / sqrt(spread * spread + 0.0004), 25.0);
    }

    // the slope of the waves at p, with how it changes across p in h as xx, xy and yy
    float2 waterSlopeCurve(float2 p, float time, float shortest, thread float3& h)
    {
      float2 g = float2(0.0);
      h = float3(0.0);
      for (int i = 0; i < 8; ++i) {
        float4 wave = waterWaveTable[i];
        float weight = waterWeight(wave, shortest);
        if (weight <= 0.0) continue;

        float2 d = normalize(wave.xy);
        float k = 6.2831853 / wave.z;
        float phase = k * dot(d, p) + time * sqrt(9.81 * k);
        float a = wave.w * weight;
        g += d * a * cos(phase);

        float bend = -a * k * sin(phase);
        h += float3(d.x * d.x, d.x * d.y, d.y * d.y) * bend;
      }

      h *= 0.85;
      return g * 0.85;
    }

    // how far light drifts sideways per meter of depth once the surface slope g bends it
    float2 waterDrift(float3 incident, float2 g, float ior)
    {
      float3 r = refract(incident, normalize(float3(-g, 1.0)), 1.0 / ior);
      return r.z > -1e-3 ? float2(0.0) : r.xy / -r.z;
    }

    // the caustic from every surface point that sends light to p, each found by newton steps from its own seed
    float waterCausticAll(float2 p, float depth, float3 incident, float ior, float time, float shortest)
    {
      if (depth <= 0.0 || incident.z > -1e-3) return 1.0;

      p = waterWarp(p, time, shortest);

      float3 calm = refract(incident, float3(0.0, 0.0, 1.0), 1.0 / ior);
      float2 center = p - calm.xy * (depth / -calm.z);

      // how far the steepest the waves get can bend the light
      float slope = 0.0;
      for (int i = 0; i < 8; ++i) slope += waterWaveTable[i].w * waterWeight(waterWaveTable[i], shortest);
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
            float2 g = waterSlopeCurve(s, time, shortest, h);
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

          // a seed that found nothing or the same point as another adds nothing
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

    // the share of light reaching p through the surface and the waves, from every surface point or only the nearest
    float waterLight(float2 p, float depth, float3 incident, float ior, float time, float shortest, bool every)
    {
      float f0 = pow((ior - 1.0) / (ior + 1.0), 2.0);
      float through = 1.0 - (f0 + (1.0 - f0) * pow(1.0 - saturate(-incident.z), 5.0));
      return through * (every ? waterCausticAll(p, depth, incident, ior, time, shortest)
                              : waterCaustic(p, depth, incident, ior, time, shortest));
    }
    """#
}
