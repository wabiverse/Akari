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
  /// drawn by the `transparent composite` pass.
  struct TransparentCompositeShader: FullscreenShader
  {
    let name = "transparent-composite"

    var uniforms: [Declaration]
    {
      Uniforms.iblTint
      Uniforms.frameIndex
      Sampler(ColorBuffer.final)
      Sampler(TransparentAccumBuffer.tColor)
      Sampler(TransparentAccumBuffer.tReflect)
      Sampler(TransparentAccumBuffer.tTransmit)
      Sampler(TransparentAccumBuffer.tOffset)
      Sampler(TransparentAccumBuffer.tDepth)
      Sampler(GBuffer.position)
      Sampler(GBuffer.normal)
      Sampler(GBuffer.diffuse)
      Sampler(GBuffer.material)
      Sampler(GBuffer.specular)
      Sampler(PrefilteredBuffer.prefiltered, .samplerCube)
      Samplers.domeMap
      Uniforms.domeEnabled
      Uniforms.domeFromWorld
      Uniforms.domeColor
      Uniforms.proj
      Uniforms.invProj
      Uniforms.waterView
      Uniforms.waterInvView
      Uniforms.water
      Uniforms.waterColor
      Uniforms.waterBounds
      Uniforms.waterTurn
      Uniforms.waterWaves
      Uniforms.waterOcean
      Samplers.ocean0
      Samplers.ocean1
      Samplers.ocean2
      Uniforms.sunDirection
      Uniforms.sunIrradiance
      Samplers.shadowAtlas
      Samplers.shadowData
      Samplers.shadowPagetable
      Uniforms.shadowEnabled
      Uniforms.shadowLevelCount
      Uniforms.eyeToLightRotation
      Uniforms.directionalRefOffset
      Uniforms.shadowLodRange
      Uniforms.iblEnabled
      Uniforms.zUp
      Uniforms.transparency
      Uniforms.glass
      Uniforms.throughGlass
      Samplers.probeSphere
      Samplers.probeInfo
      Uniforms.probeGridMin
      Uniforms.probeGridMax
      Uniforms.pointLightCount
      Samplers.pointLightData
      Sampler(GlassFrontBuffer.glassFront)
      Sampler(GlassFrontBuffer.glassFrontNormal)
      Sampler(GlassBackBuffer.glassBack)
      Sampler(GlassBackBuffer.glassBackNormal)
      Sampler(TransparentBehindBuffer.bColor)
      Sampler(TransparentBehindBuffer.bReflect)
      Sampler(TransparentBehindBuffer.bTransmit)
      Sampler(GlassBehindFrontBuffer.glassBehindFront)
      Sampler(GlassBehindFrontBuffer.glassBehindFrontNormal)
      Sampler(GlassBehindBackBuffer.glassBehindBack)
      Sampler(GlassBehindBackBuffer.glassBehindBackNormal)
    }

    let fragmentGLSL = #"""
      void main()
      {
        o_tResolved_texture = texelFetch(u_final_texture, ivec2(gl_FragCoord.xy), 0);
        o_tSurface_texture = vec4(0.0);
      }
      """#

    var fragmentMSL: String
    {
      ShaderLibrary.cameraMSL + "\n" + ShaderLibrary.probeSphereMSL + "\n" + ShaderLibrary.waterMSL + "\n" + ShaderLibrary.sunVisibilityMSL + "\n"
        + ShaderLibrary.lightShapingMSL + "\n" + Self.lensMSL + "\n" + mainMSL
    }

    /// traces a view ray through glass and its reflection
    static let lensMSL = #"""
      // where an eye space point lands on screen, in pixels, the way the g-buffer is laid out.
      static float2 lensPixel(float3 p, float4x4 proj, float2 size, bool flipY)
      {
        float4 c = proj * float4(p, 1.0);
        float2 pixel = (c.xy / max(c.w, 1e-6) * 0.5 + 0.5) * size;
        return flipY ? float2(pixel.x, size.y - pixel.y) : pixel;
      }

      static bool onScreen(float2 pixel, float2 size)
      {
        return all(pixel >= 0.0) && all(pixel < size);
      }

      // whether an opaque surface on screen stands in front of an eye space point, a light shut inside a box never shows
      static bool opaqueBefore(float3 p, float4x4 proj, float2 size, bool flipY, texture2d<float> position, texture2d<float> normal)
      {
        if (p.z > -1e-3) return false;

        float2 pixel = lensPixel(p, proj, size, flipY);
        if (!onScreen(pixel, size)) return false;

        float2 positionSize = float2(position.get_width(), position.get_height());
        uint2 at = uint2(clamp(pixel / size * positionSize, float2(0.0), positionSize - 1.0));
        return normal.read(at).a >= 0.5 && position.read(at).z > p.z + 0.01 * abs(p.z);
      }

      // how far to trust a ray's spot on screen, less the farther past the screen's edge it landed
      static float landTrust(float2 land, float2 size)
      {
        float2 past = max(max(-land, land - size), float2(0.0));
        return 1.0 - smoothstep(0.0, max(size.x, size.y), length(past));
      }

      // the sharp environment along an eye space direction, before its tint
      static float3 lensEnvironment(float3 direction, float4x4 invView, float zUp, texturecube<float> environment, sampler smp)
      {
        float3 w = normalize((invView * float4(direction, 0.0)).xyz);
        return environment.sample(smp, mix(w, float3(w.x, w.z, -w.y), zUp), level(0.0)).rgb;
      }

      // what the sphere probe around the glass sees along a leaving ray, false where no probe holds the glass
      static bool lensProbe(float3 start, float3 direction, float4x4 invView, int count,
                            texture2d<float> atlas, sampler smp, texture2d<float> info, float3 boxMin, float3 boxMax,
                            thread float3& radiance)
      {
        float3 from = (invView * float4(start, 1.0)).xyz;
        float3 toward = normalize((invView * float4(direction, 0.0)).xyz);
        int best = -1;
        float nearest = 1e30;
        for (int i = 0; i < count; ++i) {
          float4 sphere = info.read(uint2(i, 0));
          if (info.read(uint2(i, 1)).x <= 0.0) continue;
          float d = length(from - sphere.xyz);
          if (d < sphere.w * 1.5 && d < nearest) {
            nearest = d;
            best = i;
          }
        }
        if (best < 0) return false;

        // the probe was captured from its own middle, so the ray is read where it leaves the scene's box
        float3 look = toward;
        if (all(from > boxMin) && all(from < boxMax)) {
          float3 bound = select(boxMin, boxMax, toward > 0.0);
          float3 across = (bound - from) / select(float3(1e-6), toward, abs(toward) > 1e-6);
          float leave = min(across.x, min(across.y, across.z));
          if (leave > 0.0) look = normalize(from + toward * leave - info.read(uint2(best, 0)).xyz);
        }

        // the probe is coarse, so it is blurred over about a texel to keep edges smooth through a lens
        float3 t1 = normalize(cross(look, abs(look.y) < 0.99 ? float3(0.0, 1.0, 0.0) : float3(1.0, 0.0, 0.0)));
        float3 t2 = cross(look, t1);

        radiance = probeSphereMip(atlas, smp, best, 0, look) * 0.2;
        for (int k = 0; k < 4; ++k) {
          float a = 1.5707963 * float(k) + 0.7853982;
          radiance += probeSphereMip(atlas, smp, best, 0, normalize(look + (t1 * cos(a) + t2 * sin(a)) * 0.025)) * 0.2;
        }
        return true;
      }

      // the nearest sphere light the ray hits, lights stand in front of the probe and the environment
      static bool lensLight(float3 start, float3 direction, float4x4 invView, int count, texture2d<float> lights,
                            thread float3 &radiance, thread float &distance)
      {
        float3 from = (invView * float4(start, 1.0)).xyz;
        float3 toward = normalize((invView * float4(direction, 0.0)).xyz);
        float nearest = 1e30;

        for (int i = 0; i < count; ++i) {
          // every ray here came through glass, which a light hidden from refraction never shows in
          if (lights.read(uint2(5, i)).w > 0.5) continue;

          float4 posIntensity = lights.read(uint2(0, i));
          float4 colorRadius = lights.read(uint2(1, i));
          float4 tube = lights.read(uint2(3, i));
          float3 offset = from - posIntensity.xyz;
          float t = -1.0;

          if (tube.w < 0.0) {
            // a rect is hit on its own face, lit only from its front unless it is double sided
            float3 hx = tube.xyz, hy = lights.read(uint2(4, i)).xyz;
            float3 nL = cross(hx, hy);
            float facing = dot(nL, toward);
            if (abs(facing) < 1e-8 || (facing < 0.0 && lights.read(uint2(5, i)).z < 0.5)) continue;

            t = -dot(nL, offset) / facing;
            float3 hit = offset + toward * t;
            if (abs(dot(hit, hx)) > dot(hx, hx) || abs(dot(hit, hy)) > dot(hy, hy)) continue;
          } else {
            if (colorRadius.w <= 0.0) continue;

            float b = dot(offset, toward);
            float disc = b * b - (dot(offset, offset) - colorRadius.w * colorRadius.w);
            if (disc < 0.0) continue;
            t = -b - sqrt(disc);
          }

          if (t <= 0.0 || t >= nearest) continue;

          // a light hidden from the camera still shows through glass, its usdlux shaping toward the ray as it lights the scene
          nearest = t;
          radiance = colorRadius.rgb * posIntensity.w * lightShaping(lights, i, -toward);
        }

        distance = nearest;
        return nearest < 1e30;
      }

      // what a smooth metal a bent view ray lands on mirrors of the lights along that ray, its gloss spreads each light wider at the same power
      static float3 lensMirror(float3 incoming,
                               float3 at,
                               float3 normal,
                               float2 material,
                               float3 baseColor,
                               float3 specular,
                               float4x4 invView,
                               int count,
                               texture2d<float> lights)
      {
        float metallic = material.g;
        if (metallic < 0.5 || material.r > 0.5) return float3(0.0);

        float3 n = normalize(normal);
        float cosIn = -dot(incoming, n);
        if (cosIn <= 0.0) return float3(0.0);

        float3 bounce = reflect(incoming, n);
        float3 from = (invView * float4(at + n * (0.002 * abs(at.z)), 1.0)).xyz;
        float3 toward = normalize((invView * float4(bounce, 0.0)).xyz);
        float roughness = material.r * material.r;
        float3 f0 = mix(specular, baseColor, metallic);
        float3 fresnel = f0 + (1.0 - f0) * pow(1.0 - cosIn, 5.0);

        float3 mirrored = float3(0.0);
        for (int i = 0; i < count; ++i) {
          if (lights.read(uint2(5, i)).w > 0.5) continue;

          float4 posIntensity = lights.read(uint2(0, i));
          float4 colorRadius = lights.read(uint2(1, i));
          if (colorRadius.w <= 0.0) continue;

          float3 offset = posIntensity.xyz - from;
          float along = dot(offset, toward);
          if (along <= 0.0) continue;

          // the light fades from its own radius out to the spread, which holds the same power as its sharp disc
          float radius = colorRadius.w;
          float spread = radius + along * roughness;
          float miss = length(offset - toward * along);
          if (miss >= spread) continue;

          float edge = spread > radius * 1.001 ? 1.0 - smoothstep(radius, spread, miss) : 1.0;
          float keep = 3.0 * radius * radius / (radius * radius + radius * spread + spread * spread);
          float3 shaping = lightShaping(lights, i, normalize(from - posIntensity.xyz));
          mirrored += colorRadius.rgb * posIntensity.w * shaping * edge * keep;
        }

        return mirrored * fresnel;
      }

      // what the glass mirrors at a pixel, its reflected ray marched to the first surface behind, faded toward the screen edges
      static float3 glassReflection(uint2 px, float2 size, float4x4 proj, float ior, float noise,
                                    texture2d<float> front, texture2d<float> frontNormal,
                                    texture2d<float> positions, texture2d<float> normals,
                                    texture2d<float> lit, sampler smp)
      {
        float3 p = front.read(px).xyz;
        float3 n = normalize(frontNormal.read(px).xyz);
        float3 v = -towardEye(p, proj);
        float3 r = reflect(v, n);
        float2 here = lensPixel(p, proj, size, false);
        float2 center = float2(px) + 0.5;

        // flips y only on a clear win, so pixels across the screen's middle never disagree by rounding alone
        float upright = abs(here.y - center.y);
        float mirrored = abs(size.y - here.y - center.y);
        bool flipY = mirrored < upright - 1.0;
        float f0 = (ior - 1.0) / (ior + 1.0);
        f0 *= f0;
        float F = f0 + (1.0 - f0) * pow(1.0 - saturate(dot(n, -v)), 5.0);

        // marches across the screen with perspective correct depth in at most 48 noisy strides, then halves in on the crossing
        float far = max(-p.z, 1.0) * 2.0;
        if (r.z > 0.0) far = min(far, (-0.01 - p.z) / r.z);
        float3 end = p + r * far;
        float2 s0 = lensPixel(p, proj, size, flipY);
        float2 s1 = lensPixel(end, proj, size, flipY);
        float2 delta = s1 - s0;
        float pixels = max(abs(delta.x), abs(delta.y));
        if (pixels < 2.0) return float3(0.0);

        // two pixel strides, fewer where the glass faces the view and barely mirrors
        float strides = mix(16.0, 48.0, saturate((F - f0) * 6.0));
        int steps = int(clamp(pixels * 0.5, 2.0, strides));
        float k0 = 1.0 / p.z, k1 = 1.0 / end.z;
        float before = 0.0;
        float lastZ = p.z;
        for (int i = 1; i <= steps; ++i) {
          float f = (float(i) + noise) / float(steps);
          if (f > 1.0) break;
          float2 sp = s0 + delta * f;
          if (!onScreen(sp, size)) return float3(0.0);
          float rayZ = 1.0 / mix(k0, k1, f);
          float thickness = max(0.03 + 0.01 * abs(rayZ), 1.5 * abs(rayZ - lastZ));
          lastZ = rayZ;
          uint2 at = uint2(sp);
          float4 hitNormal = normals.read(at);
          if (hitNormal.a < 0.5) {
            before = f;
            continue;
          }

          float sceneZ = positions.read(at).z;

          // only a surface facing the ray can be hit, so one the ray passes behind isn't reflected again along its back
          if (rayZ < sceneZ && sceneZ - rayZ < thickness && dot(hitNormal.xyz, r) < 0.0) {
            float lo = before, hi = f;
            for (int k = 0; k < 6; ++k) {
              float mid = 0.5 * (lo + hi);
              float2 mp = s0 + delta * mid;
              if (1.0 / mix(k0, k1, mid) < positions.read(uint2(clamp(mp, float2(0.0), size - 1.0))).z) {
                hi = mid;
              } else {
                lo = mid;
              }
            }
            float2 hp = clamp(s0 + delta * hi, float2(0.0), size - 1.0);

            // fading out toward the screen's edges and the end of the ray, so hits give way to misses gradually.
            float2 edge = min(hp, size - hp) / (0.2 * size);
            float fade = saturate(min(edge.x, edge.y)) * (1.0 - smoothstep(0.75, 1.0, hi));

            // read through a small disc that widens the farther the ray went, a touch of blur like a not quite perfect mirror.
            float blur = 1.0 + 6.0 * hi;
            float3 c = lit.read(uint2(hp)).rgb * 2.0;
            for (int k = 0; k < 4; ++k) {
              float a = 1.5707963 * float(k) + 6.2831853 * noise;
              c += lit.read(uint2(clamp(hp + float2(cos(a), sin(a)) * blur, float2(0.0), size - 1.0))).rgb;
            }
            return c / 6.0 * F * fade;
          }
          before = f;
        }
        return float3(0.0);
      }

      // what a view ray through glass ends on
      constant int lensNone = 0;
      constant int lensHit = 1;
      constant int lensAway = 2;

      // what a ray landed on, the opaque scene, another glass in front or the glass behind this one
      constant int landOpaque = 0;
      constant int landGlass = 1;
      constant int landBehind = 2;

      // the near and far side of one glass under a pixel, from whichever layer holds it
      static bool glassLayer(uint2 at, float id, texture2d<float> front, texture2d<float> back,
                             texture2d<float> front2, texture2d<float> back2,
                             thread float4 &near, thread float4 &far, thread bool &second)
      {
        near = front.read(at);
        second = abs(near.w - id) > 0.5;
        if (second) near = front2.read(at);
        if (abs(near.w - id) > 0.5) return false;

        far = second ? back2.read(at) : back.read(at);
        return abs(far.w - id) < 0.5;
      }

      // averages the normals of nearby texels that agree, so curves blend and flat edges stay sharp
      static bool glassTexel(texture2d<float> surfaces, texture2d<float> normals, texture2d<float> surfaces2, texture2d<float> normals2,
                             float2 pixel, float id, float2 size, thread float3 &normal)
      {
        float2 p = clamp(pixel, float2(0.5), size - 0.5) - 0.5;
        int2 base = int2(floor(p));
        float2 f = p - float2(base);
        uint2 middle = uint2(clamp(pixel, float2(0.0), size - 1.0));
        float3 center;
        if (abs(surfaces.read(middle).w - id) < 0.5) center = normals.read(middle).xyz;
        else if (abs(surfaces2.read(middle).w - id) < 0.5) center = normals2.read(middle).xyz;
        else return false;

        float3 sum = float3(0.0);
        for (int k = 0; k < 4; ++k) {
          int2 corner = int2(k & 1, k >> 1);
          uint2 at = uint2(clamp(base + corner, int2(0), int2(size) - 1));
          float w = (corner.x == 1 ? f.x : 1.0 - f.x) * (corner.y == 1 ? f.y : 1.0 - f.y) + 1e-4;
          float3 n;
          if (abs(surfaces.read(at).w - id) < 0.5) n = normals.read(at).xyz;
          else if (abs(surfaces2.read(at).w - id) < 0.5) n = normals2.read(at).xyz;
          else continue;
          if (dot(n, center) > 0.9) sum += n * w;
        }

        normal = normalize(dot(sum, sum) > 1e-12 ? sum : center);
        return true;
      }

      // where a ray leaves a side, on the first plane it crosses among the texels around it
      static bool glassFace(float3 from, float3 dir, float2 pixel, float id, float2 size,
                            texture2d<float> surfaces, texture2d<float> normals, texture2d<float> surfaces2, texture2d<float> normals2,
                            thread float &t, thread float3 &normal)
      {
        if (!glassTexel(surfaces, normals, surfaces2, normals2, pixel, id, size, normal)) return false;

        float2 p = clamp(pixel, float2(0.5), size - 0.5) - 0.5;
        int2 base = int2(floor(p));
        bool edge = false;
        float nearest = 1e30;
        float3 faceNormal = normal;

        for (int k = 0; k < 4; ++k) {
          uint2 at = uint2(clamp(base + int2(k & 1, k >> 1), int2(0), int2(size) - 1));
          float4 s = surfaces.read(at);
          float3 n = normals.read(at).xyz;
          if (abs(s.w - id) > 0.5) {
            s = surfaces2.read(at);
            n = normals2.read(at).xyz;
          }
          if (abs(s.w - id) > 0.5) continue;

          n = normalize(n);
          if (dot(n, normal) < 0.9) edge = true;

          float facing = dot(dir, n);
          if (facing <= 1e-4) continue;

          float meet = dot(s.xyz - from, n) / facing;
          if (meet > 0.0 && meet < nearest) {
            nearest = meet;
            faceNormal = n;
          }
        }

        if (nearest < 1e29) {
          t = nearest;
          if (edge) normal = faceNormal;
        }
        return true;
      }

      // 0 while a point is inside the glass, 1 once it left the near side, 2 once it left the far side or outline
      static int glassSide(float3 q, float3 dir, float id, float slack,
                           texture2d<float> front, texture2d<float> frontNormal, texture2d<float> back, texture2d<float> backNormal,
                           texture2d<float> front2, texture2d<float> frontNormal2, texture2d<float> back2, texture2d<float> backNormal2,
                           float4x4 proj, float2 size, bool flipY)
      {
        float2 pixel = lensPixel(q, proj, size, flipY);
        if (!onScreen(pixel, size)) return 2;

        uint2 at = uint2(pixel);
        float4 near, far;
        bool second;
        if (!glassLayer(at, id, front, back, front2, back2, near, far, second)) return 2;

        if (q.z < far.z - slack) {
          float3 n = second ? backNormal2.read(at).xyz : backNormal.read(at).xyz;
          return dot(n, dir) > 0.0 ? 2 : 0;
        }

        if (q.z > near.z + slack) {
          float3 n = second ? frontNormal2.read(at).xyz : frontNormal.read(at).xyz;
          return dot(n, dir) > 0.0 ? 1 : 0;
        }

        return 0;
      }

      // marches a ray inside the glass until it leaves, then bisects to the crossing
      static bool glassLeave(float3 from, float3 dir, float id, float stride,
                             texture2d<float> front, texture2d<float> frontNormal, texture2d<float> back, texture2d<float> backNormal,
                             texture2d<float> front2, texture2d<float> frontNormal2, texture2d<float> back2, texture2d<float> backNormal2,
                             float4x4 proj, float2 size, bool flipY, thread float3 &exit, thread float3 &normal)
      {
        float slack = stride * 0.5;
        float before = 0.0;
        float t = stride;
        int side = 0;

        for (int i = 0; i < 40; ++i) {
          side = glassSide(from + dir * t, dir, id, slack, front, frontNormal, back, backNormal,
                           front2, frontNormal2, back2, backNormal2, proj, size, flipY);
          if (side != 0) break;

          before = t;
          t *= 1.2;
        }

        if (side == 0) return false;

        float lo = before, hi = t;
        for (int k = 0; k < 8; ++k) {
          float mid = 0.5 * (lo + hi);
          int s = glassSide(from + dir * mid, dir, id, slack, front, frontNormal, back, backNormal,
                            front2, frontNormal2, back2, backNormal2, proj, size, flipY);
          if (s == 0) {
            lo = mid;
          } else {
            hi = mid;
            side = s;
          }
        }

        // the side the ray just crossed, read a little past it or just inside at the outline
        float crossed = hi;
        bool found = false;
        for (int k = 0; k < 2 && !found; ++k) {
          float2 pixel = lensPixel(from + dir * (k == 0 ? hi : lo), proj, size, flipY);
          found = side == 1 ? glassFace(from, dir, pixel, id, size, front, frontNormal, front2, frontNormal2, crossed, normal)
                            : glassFace(from, dir, pixel, id, size, back, backNormal, back2, backNormal2, crossed, normal);
        }

        exit = from + dir * crossed;
        return found && dot(normal, dir) > 0.0;
      }

      // the other glass under a texel, the one behind when the nearest is this glass
      static bool otherTexel(uint2 at, float id, texture2d<float> front, texture2d<float> back,
                             texture2d<float> behindFront, texture2d<float> behindBack,
                             thread float4 &near, thread float4 &far, thread int &kind)
      {
        near = front.read(at);
        if (near.w > 0.5 && abs(near.w - id) > 0.5) {
          far = back.read(at);
          kind = landGlass;
          return true;
        }

        near = behindFront.read(at);
        if (near.w > 0.5 && abs(near.w - id) > 0.5) {
          far = behindBack.read(at);
          kind = landBehind;
          return true;
        }

        return false;
      }

      // the other glass under a spot, when it covers most of the four texels around it
      static bool otherGlass(float2 spot, float id, float2 size, texture2d<float> front, texture2d<float> back,
                             texture2d<float> behindFront, texture2d<float> behindBack,
                             thread float4 &near, thread float4 &far, thread int &kind)
      {
        float2 p = clamp(spot, float2(0.5), size - 0.5) - 0.5;
        int2 base = int2(floor(p));
        float2 f = p - float2(base);
        float other = 0.0;
        float cover = 0.0;
        float best = 0.0;

        for (int k = 0; k < 4; ++k) {
          int2 corner = int2(k & 1, k >> 1);
          uint2 at = uint2(clamp(base + corner, int2(0), int2(size) - 1));
          float w = (corner.x == 1 ? f.x : 1.0 - f.x) * (corner.y == 1 ? f.y : 1.0 - f.y);
          float4 n, b;
          int which;
          if (!otherTexel(at, id, front, back, behindFront, behindBack, n, b, which)) continue;
          if (other > 0.5 && abs(n.w - other) > 0.5) continue;

          other = n.w;
          cover += w;
          if (w >= best) {
            best = w;
            near = n;
            far = b;
            kind = which;
          }
        }

        return cover > 0.5;
      }

      // whether another glass on screen stands between a point and the spot a ray reaches
      static bool glassBetween(float3 from, float3 dir, float length, float id, float2 size, texture2d<float> front, texture2d<float> back,
                               texture2d<float> behindFront, texture2d<float> behindBack, float4x4 proj, bool flipY)
      {
        for (int i = 1; i <= 8; ++i) {
          float3 q = from + dir * (length * float(i) / 9.0);
          if (q.z > -1e-3) break;

          float2 pixel = lensPixel(q, proj, size, flipY);
          if (!onScreen(pixel, size)) continue;

          float4 near, far;
          int kind;
          if (!otherGlass(pixel, id, size, front, back, behindFront, behindBack, near, far, kind)) continue;
          if (q.z <= near.z && q.z >= far.z) return true;
        }

        return false;
      }

      // how much light inside the glass reflects back off a side, by the exact dielectric fresnel
      static float exitFresnel(float cosInside, float ior)
      {
        float sinOut = ior * sqrt(saturate(1.0 - cosInside * cosInside));
        if (sinOut >= 1.0) return 1.0;

        float cosOut = sqrt(1.0 - sinOut * sinOut);
        float s = (ior * cosInside - cosOut) / (ior * cosInside + cosOut);
        float p = (ior * cosOut - cosInside) / (ior * cosOut + cosInside);
        return 0.5 * (s * s + p * p);
      }

      // carries a ray through one glass until it gets out, weight is the share that leaves and echoes the rest
      static bool lensThrough(thread float3 &from, thread float3 &dir, float id, float ior, float stride,
                              texture2d<float> front, texture2d<float> frontNormal, texture2d<float> back, texture2d<float> backNormal,
                              texture2d<float> front2, texture2d<float> frontNormal2, texture2d<float> back2, texture2d<float> backNormal2,
                              float4x4 proj, float2 size, bool flipY, int echoes, thread float &weight,
                              thread float3 *echoFrom, thread float3 *echoDir, thread float *echoWeight)
      {
        float3 at = from, toward = dir;
        float inside = 1.0;
        int echoed = 0;
        bool left = false;
        weight = 1.0;

        for (int bounce = 0; bounce < 8; ++bounce) {
          float3 exit, n;
          if (!glassLeave(at, toward, id, stride, front, frontNormal, back, backNormal, front2, frontNormal2, back2, backNormal2,
                          proj, size, flipY, exit, n)) {
            break;
          }

          float3 out = refract(toward, -n, ior);
          if (dot(out, out) > 1e-6) {
            float reflects = exitFresnel(dot(toward, n), ior);
            if (left) {
              echoFrom[echoed] = exit;
              echoDir[echoed] = normalize(out);
              echoWeight[echoed] = echoed == echoes - 1 ? inside : inside * (1.0 - reflects);
              if (++echoed == echoes) return true;
            } else {
              left = true;
              from = exit;
              dir = normalize(out);
              weight = 1.0 - reflects;
              if (echoes == 0) return true;
            }

            inside *= reflects;
          }

          toward = reflect(toward, n);
          at = exit - n * stride * 0.25;
        }

        // a ray that never gets out looks along its last direction
        if (!left) {
          from = at;
          dir = toward;
        }
        return left;
      }

      // the opaque scene under a spot, when it covers most of the four texels around it
      static bool sceneTexel(float2 spot, float2 size, texture2d<float> positions, texture2d<float> normals,
                             thread float3 &position, thread float3 &normal)
      {
        float2 p = clamp(spot, float2(0.5), size - 0.5) - 0.5;
        int2 base = int2(floor(p));
        float2 f = p - float2(base);
        float cover = 0.0;
        float best = 0.0;

        for (int k = 0; k < 4; ++k) {
          int2 corner = int2(k & 1, k >> 1);
          uint2 at = uint2(clamp(base + corner, int2(0), int2(size) - 1));
          float w = (corner.x == 1 ? f.x : 1.0 - f.x) * (corner.y == 1 ? f.y : 1.0 - f.y);
          float4 n = normals.read(at);
          if (n.a < 0.5) continue;

          cover += w;
          if (w >= best) {
            best = w;
            position = positions.read(at).xyz;
            normal = n.xyz;
          }
        }

        return cover > 0.5;
      }

      // where a ray crosses another glass's near side between two steps, true when that glass is there
      static bool glassSideMeet(float3 from, float3 out, float3 planePos, float3 planeNormal, float planeId,
                                float before, float step, float id, float2 size,
                                texture2d<float> front, texture2d<float> back, texture2d<float> front2, texture2d<float> back2,
                                float4x4 proj, bool flipY, thread float &meet, thread int &kind, thread float2 &pixel)
      {
        float facing = dot(out, planeNormal);
        if (facing > -1e-4) return false;

        meet = dot(planePos - from, planeNormal) / facing;
        if (meet <= before || meet > step) return false;

        float3 spot = from + out * meet;
        pixel = lensPixel(spot, proj, size, flipY);
        float4 near, far;
        if (!onScreen(pixel, size)) return false;
        if (!otherGlass(pixel, id, size, front, back, front2, back2, near, far, kind) || abs(near.w - planeId) > 0.5) return false;

        return abs(dot(near.xyz - spot, planeNormal)) < 0.01 + 0.005 * abs(spot.z);
      }

      // where a ray crosses the surface it was in front of between two steps, true when the scene is there
      static bool scenePlaneMeet(float3 from, float3 out, float3 planePos, float3 planeNormal, float before, float step, float2 size,
                                 texture2d<float> positions, texture2d<float> normals, float4x4 proj, bool flipY,
                                 thread float &meet, thread float2 &pixel)
      {
        float facing = dot(out, planeNormal);
        if (facing > -1e-4) return false;

        meet = dot(planePos - from, planeNormal) / facing;
        pixel = lensPixel(from + out * meet, proj, size, flipY);
        float3 position, normal;
        return meet > before && meet <= step && onScreen(pixel, size) && sceneTexel(pixel, size, positions, normals, position, normal);
      }

      // marches a leaving ray to the first surface behind it, 0 for nothing, 1 for the scene, 2 for another glass
      static int lensLand(float3 from, float3 out, float id, bool others, int steps,
                          texture2d<float> front, texture2d<float> back, texture2d<float> front2, texture2d<float> back2,
                          texture2d<float> frontNormal, texture2d<float> frontNormal2,
                          texture2d<float> positions, texture2d<float> normals, float4x4 proj, float2 size, bool flipY,
                          thread float &t, thread float &reach, thread float &glassId, thread int &kind, thread float2 &glassPixel)
      {
        reach = max(-from.z, 1.0) * 2.0;
        if (out.z > 0.0) reach = min(reach, (-0.05 - from.z) / out.z);
        if (reach <= 0.0) return 0;

        float before = 0.0;
        float lastZ = from.z;
        bool wasInFront = false;
        bool wasBeforeGlass = false;
        bool haveSide = false;
        float4 side = float4(0.0);
        float2 sidePixel = float2(0.0);
        bool havePlane = false;
        float3 planePos = float3(0.0);
        float3 planeNormal = float3(0.0);
        bool wasHidden = false;
        float hiddenBy = 0.0;
        float seenZ = from.z;
        float hiddenAt = 0.0;
        bool seen = false;
        float seenAt = 0.0;
        float3 seenPos = from;
        float3 hiderPos = float3(0.0);
        float3 hiderNormal = float3(0.0);

        for (int i = 1; i <= steps; ++i) {
          float s = float(i) / float(steps);
          float step = reach * s * s;
          float3 q = from + out * step;
          float2 sp = lensPixel(q, proj, size, flipY);

          // a ray leaving the screen may have hit what it was in front of, whose plane carries on past the screen's edge
          if (!onScreen(sp, size)) {
            float sceneMeet = 0.0, glassMeet;
            float2 scenePixel = float2(0.0), glassPixelOut;
            int glassKind;
            float3 n;

            bool scene = false;
            float facing = dot(out, planeNormal);
            if (havePlane && wasInFront && facing < -1e-4) {
              sceneMeet = dot(planePos - from, planeNormal) / facing;
              scenePixel = clamp(lensPixel(from + out * sceneMeet, proj, size, flipY), float2(0.5), size - 0.5);
              float3 edgePos, edgeNormal;
              scene = sceneMeet > before && sceneTexel(scenePixel, size, positions, normals, edgePos, edgeNormal) &&
                      abs(dot(edgePos - planePos, planeNormal)) < 0.01 + 0.005 * abs(edgePos.z);
            }

            bool other = haveSide && glassTexel(front, frontNormal, front2, frontNormal2, sidePixel, side.w, size, n) &&
                         glassSideMeet(from, out, side.xyz, normalize(n), side.w, before, step, id, size, front, back, front2, back2,
                                       proj, flipY, glassMeet, glassKind, glassPixelOut);

            if (other && (!scene || glassMeet < sceneMeet)) {
              t = glassMeet;
              glassId = side.w;
              kind = glassKind;
              glassPixel = glassPixelOut;
              return 2;
            }

            if (scene) {
              t = sceneMeet;
              glassId = 0.0;
              glassPixel = scenePixel;
              return 1;
            }

            // a ray that leaves the screen while a nearer surface hides it lands where it was last in sight, as it does when the
            // march ends.
            if (wasHidden) {
              t = seen ? seenAt : hiddenAt;
              glassId = 0.0;
              glassPixel = lensPixel(from + out * t, proj, size, flipY);
              return 1;
            }

            return 0;
          }

          float thickness = max(0.03 + 0.01 * abs(q.z), 1.5 * abs(q.z - lastZ));
          lastZ = q.z;

          // another glass is hit once the ray is between its sides or passed its near side since the last step
          float4 near, far;
          bool other = others && otherGlass(sp, id, size, front, back, front2, back2, near, far, kind);
          bool glass = other && q.z <= near.z && (q.z >= far.z - thickness || wasBeforeGlass);

          // a ray near a glass edge can cross its near side between two steps, so that crossing is solved for directly
          bool inFront = other && q.z > near.z;
          if (others && !glass && !(inFront && haveSide && abs(near.w - side.w) < 0.5)) {
            float meet;
            int meetKind;
            float2 meetPixel;
            float4 crossed = side;
            float3 n;
            bool met = haveSide && glassTexel(front, frontNormal, front2, frontNormal2, sidePixel, side.w, size, n) &&
                       glassSideMeet(from, out, side.xyz, normalize(n), side.w, before, step, id, size, front, back, front2, back2,
                                     proj, flipY, meet, meetKind, meetPixel);

            if (!met && other && q.z < near.z && !wasBeforeGlass &&
                glassTexel(front, frontNormal, front2, frontNormal2, sp, near.w, size, n)) {
              crossed = near;
              met = glassSideMeet(from, out, near.xyz, normalize(n), near.w, before, step, id, size, front, back, front2, back2,
                                  proj, flipY, meet, meetKind, meetPixel);
            }

            if (met) {
              t = meet;
              glassId = crossed.w;
              kind = meetKind;
              glassPixel = meetPixel;
              return 2;
            }
          }

          wasBeforeGlass = inFront;
          haveSide = inFront;
          if (inFront) {
            side = near;
            sidePixel = sp;
          }

          // the scene is hit where the ray passes just behind it or crosses the plane it was in front of
          bool opaque = false;
          float3 scenePos, sceneNormal;
          if (!glass && sceneTexel(sp, size, positions, normals, scenePos, sceneNormal)) {
            bool behind = q.z < scenePos.z;
            bool samePlane = havePlane && wasInFront && abs(dot(scenePos - planePos, planeNormal)) < 0.01 + 0.005 * abs(scenePos.z);
            opaque = behind && (scenePos.z - q.z < thickness || samePlane);

            // a ray that goes out of sight behind a nearer surface, such as a post in front of a wall, can reach the wall while the
            // post hides it. When it comes back into view already behind the wall, it was in front of the wall when it went out of
            // sight, so it hit the wall somewhere behind the post. A surface no farther than the one that hid the ray, like another
            // texel of the same post, only hides it further.
            //
            // the floor behind a post is hidden the same way, but the ray comes back into view over the floor in front of the post,
            // which is nearer than the post. So a ray also lands on a surface other than the one that hid it when it was on the near
            // side of that surface's plane where it was last in sight and is on the far side now. It crossed the plane while it was
            // hidden, so it hit that surface somewhere out of sight.
            float3 n = normalize(sceneNormal);
            bool hider = abs(dot(scenePos - hiderPos, hiderNormal)) < 0.01 + 0.005 * abs(scenePos.z);
            bool farther = seenZ >= scenePos.z && scenePos.z < hiddenBy - thickness;
            bool crossed = !hider && dot(seenPos - scenePos, n) > 0.0 && dot(q - scenePos, n) < 0.0;
            if (behind && !opaque && wasHidden && (farther || crossed)) {
              // the ray lands where that surface first shows between the last step and this one, along the edge of the surface that
              // hid it, rather than at this step. The steps grow along the march, so landing at the step would cut the edge into stairs.
              float lo = before, hi = step;
              for (int k = 0; k < 6; ++k) {
                float mid = 0.5 * (lo + hi);
                float2 mp = lensPixel(from + out * mid, proj, size, flipY);
                float3 midPos, midNormal;
                bool shows = onScreen(mp, size) && sceneTexel(mp, size, positions, normals, midPos, midNormal) &&
                             abs(dot(midPos - scenePos, n)) < 0.01 + 0.005 * abs(midPos.z);
                if (shows) {
                  hi = mid;
                } else {
                  lo = mid;
                }
              }

              t = hi;
              glassId = 0.0;
              glassPixel = lensPixel(from + out * hi, proj, size, flipY);
              return 1;
            }
            bool hides = behind && !opaque;
            if (hides && !wasHidden) {
              hiddenAt = step;
              hiderPos = scenePos;
              hiderNormal = n;
            }
            wasHidden = hides;
            if (wasHidden) {
              hiddenBy = scenePos.z;
            } else {
              seenZ = q.z;
              seen = true;
              seenAt = step;
              seenPos = q;
            }

            wasInFront = !behind;
            havePlane = true;
            planePos = scenePos;
            planeNormal = normalize(sceneNormal);
          } else if (!glass) {
            // a ray passing the edge of a surface may have hit it between the steps
            float meet;
            float2 mp;
            if (havePlane && wasInFront &&
                scenePlaneMeet(from, out, planePos, planeNormal, before, step, size, positions, normals, proj, flipY, meet, mp)) {
              t = meet;
              glassId = 0.0;
              glassPixel = mp;
              return 1;
            }

            wasInFront = false;
            havePlane = false;
            wasHidden = false;
            seenZ = q.z;
            seenPos = q;
          }

          if (glass || opaque) {
            glassId = glass ? near.w : 0.0;
            glassPixel = sp;

            float lo = before, hi = step;
            for (int k = 0; k < 7; ++k) {
              float mid = 0.5 * (lo + hi);
              float3 m = from + out * mid;
              uint2 mp = uint2(clamp(lensPixel(m, proj, size, flipY), float2(0.0), size - 1.0));

              float surfaceZ = positions.read(mp).z;
              if (glass) {
                float4 g = front.read(mp);
                if (abs(g.w - glassId) > 0.5) g = front2.read(mp);
                surfaceZ = abs(g.w - glassId) < 0.5 ? g.z : -1e30;
              }

              if (m.z < surfaceZ) {
                hi = mid;
              } else {
                lo = mid;
              }
            }

            t = hi;
            return glass ? 2 : 1;
          }

          before = step;
        }

        // a ray that is still out of sight when the march ends never showed what it reached. What lies behind the surface that hid it
        // most likely carries on from what the ray last passed in front of, such as the floor or wall beside a post, so it lands where
        // it was last in sight. A ray that was hidden from its first step takes the surface that hid it. Either is a better guess than
        // the sky, which it would otherwise show.
        if (wasHidden) {
          t = seen ? seenAt : hiddenAt;
          glassId = 0.0;
          glassPixel = lensPixel(from + out * t, proj, size, flipY);
          return 1;
        }

        return 0;
      }

      // bends a view ray through the glass and one more behind it, with the share of light that leaves each
      static int lensUV(uint2 px, float2 size, float4x4 proj, float ior,
                        texture2d<float> front, texture2d<float> frontNormal, texture2d<float> back, texture2d<float> backNormal,
                        texture2d<float> front2, texture2d<float> frontNormal2, texture2d<float> back2, texture2d<float> backNormal2,
                        texture2d<float> positions, texture2d<float> normals,
                        thread float3 *echoFrom, thread float3 *echoDir, thread float *echoWeight,
                        thread float2 &uv, thread float2 &glassUV, thread float3 &start, thread float3 &away, thread float &sure,
                        thread int &landed, thread float &weight, thread float &behindWeight,
                        thread float3 &glanceFrom, thread float3 &glance, thread float &glanceShare, thread bool &flipped)
      {
        float4 f = front.read(px);
        float3 p = f.xyz;
        float id = f.w;

        // a pane far thinner than it is far away, a windshield, only warps a little where it curves, it never lenses like a solid
        // flutes cut into one face still bend the light fully, a headlight lens spreads its bulb across the whole glass
        float4 farSide = back.read(px);
        float flutes = smoothstep(0.03, 0.15, frontNormal.read(px).w - 1.0);
        if (abs(farSide.w - id) > 0.5 || abs(farSide.z - p.z) < 0.02 * abs(p.z)) ior = 1.0 + (ior - 1.0) * mix(0.2, 1.0, flutes);
        float2 here = lensPixel(p, proj, size, false);
        float2 center = float2(px) + 0.5;

        // flips y only on a clear win, so rounding never splits the middle of the screen
        float upright = abs(here.y - center.y);
        float mirrored = abs(size.y - here.y - center.y);
        bool flipY = mirrored < upright - 1.0;
        flipped = flipY;
        glanceShare = 0.0;

        float3 dir = -towardEye(p, proj);
        float3 n = normalize(frontNormal.read(px).xyz);
        float3 from = p;
        sure = 0.0;
        landed = landOpaque;
        weight = 1.0;
        behindWeight = 1.0;
        glassUV = float2(0.0);
        start = p;
        away = dir;

        for (int layer = 0; layer < 2; ++layer) {
          float3 inside = refract(dir, n, 1.0 / ior);
          if (dot(inside, inside) < 1e-6) return layer == 0 ? lensNone : lensAway;

          dir = inside;

          float stride = 2.0 * pixelSizeAt(-from.z, proj, size.y);
          float share = 1.0;
          bool left = lensThrough(from, dir, id, ior, stride, front, frontNormal, back, backNormal, front2, frontNormal2, back2, backNormal2,
                                  proj, size, flipY, 2, share, echoFrom + 2 * layer, echoDir + 2 * layer, echoWeight + 2 * layer);

          if (layer == 0) {
            weight = share;
          } else {
            behindWeight = share;
          }

          start = from;
          away = normalize(dir);
          if (!left) return lensAway;

          float t, reach, glassId;
          float2 glassPixel;
          int kind = landOpaque;
          int met = lensLand(from, dir, id, layer == 0, 64, front, back, front2, back2, frontNormal, frontNormal2,
                             positions, normals, proj, size, flipY, t, reach, glassId, kind, glassPixel);
          if (met == 0) return lensAway;

          float2 land = lensPixel(from + dir * t, proj, size, flipY);
          float2 hit = clamp(land, float2(0.5), size - 0.5);
          if (met == 1) {
            // trust fades past the screen's edge and toward the end of the march
            sure = landTrust(land, size) * (1.0 - smoothstep(0.8, 1.0, t / reach));
            uv = hit / size;
            return lensHit;
          }

          // into the other glass through its near side
          landed = kind;
          glassUV = hit / size;
          id = glassId;
          from = from + dir * t;
          if (!glassTexel(front, frontNormal, front2, frontNormal2, hit, id, size, n) &&
              !glassTexel(front, frontNormal, front2, frontNormal2, glassPixel, id, size, n)) {
            return lensAway;
          }

          if (dot(n, dir) > 0.0) n = -n;

          // the other glass also reflects some light off its outside, more at glancing angles
          if (layer == 0) {
            float f0 = (ior - 1.0) / (ior + 1.0);
            f0 *= f0;
            glanceShare = f0 + (1.0 - f0) * pow(1.0 - saturate(-dot(dir, n)), 5.0);
            glance = reflect(dir, n);
            glanceFrom = from + n * (0.002 * abs(from.z));
          }
        }

        return lensAway;
      }
      """#

    let mainMSL = #"""
      //@main
      {
        uint2 px = uint2(gl_FragCoord.xy);
        float2 size = float2(u_final_texture.get_width(), u_final_texture.get_height());
        float4 acc = u_tColor_texture.read(px);
        float4 refl = u_tReflect_texture.read(px);
        float4 tr = u_tTransmit_texture.read(px);
        float4 off = u_tOffset_texture.read(px);
        float4 tz = u_tDepth_texture.read(px);
        float3 color = u_final_texture.read(px).rgb;
        float4 surfaceOut = float4(0.0);
        float noise = fract(52.9829189 * fract(dot(gl_FragCoord.xy + 5.588238 * float(frameIndex % 64), float2(0.06711056, 0.00583715))));

        // what lies behind the nearest glass is composited on its own, so here the nearest glass adds only its own surface and tint
        float4 nearest = u_glassFront_texture.read(px);
        bool lens = u_glass.z > 0.5 && nearest.w > 0.5;
        if (lens) {
          acc = max(acc - u_bColor_texture.read(px), float4(0.0));
          refl = max(refl - u_bReflect_texture.read(px), float4(0.0));
          tr = max(tr - u_bTransmit_texture.read(px), float4(0.0));
        }
        if (!(acc.a <= 1e-6 && tr.a <= 1e-6 && dot(tr.rgb, float3(1.0)) <= 1e-6 && dot(refl.rgb, float3(1.0)) <= 1e-6)) {
          float2 uv = (gl_FragCoord.xy + float2(off.x, -off.y) / max(off.w, 1e-6) * max(off.z, 0.0) * size.y) / size;
          float3 background = u_final_texture.sample(u_final_texture_smp, clamp(uv, float2(0.0), float2(1.0)), level(0.0)).rgb;

          int lightCount = int(min(u_pointLightCount, 64.0));
          bool lensFlipped = false;
          bool lensBehind = false;

          // what a ray sees off the screen, from a light it hits, the glass probe or the environment
          auto lensBeyond = [&](float3 start, float3 away, bool environment, bool lights, thread float3 &color) {
            // a ray that leaves for a textured dome reads its full image, the probe sphere is a coarse capture warped by its own small radius
            bool beyond = environment && u_domeEnabled > 0.0
                          ? false
                          : lensProbe(start, away, u_waterInvView, int(u_probeGridMax.w), u_probe_sphere, u_probe_sphere_smp,
                                      u_probe_info, u_probeGridMin.xyz, u_probeGridMax.xyz, color);
            if (!beyond && environment) {
              beyond = true;
              color = lensEnvironment(away, u_waterInvView, u_zUp, u_prefiltered_texture, u_prefiltered_texture_smp) *
                      u_iblTint.rgb * u_iblEnabled;

              // a textured dome is read from its full size image, its cube is too coarse for a lens
              if (u_domeEnabled > 0.0) {
                float3 dw = normalize((u_waterInvView * float4(away, 0.0)).xyz);
                float3 dd = normalize(float3x3(u_domeFromWorld[0].xyz, u_domeFromWorld[1].xyz, u_domeFromWorld[2].xyz) * dw);
                float2 duv = float2((atan2(dd.z, dd.x) + 1.5707963) / 6.2831853, acos(clamp(dd.y, -1.0, 1.0)) / 3.1415927);
                float3 dome = textureLod(u_domeMap, float2(fract(duv.x), duv.y), 0.0).rgb * u_domeColor.rgb;
                color = mix(color, dome * u_iblEnabled, u_domeEnabled);
              }

              // a dome hidden from refraction leaves nothing for a ray through glass to find
              color *= u_throughGlass.y;
            }

            float3 lit;
            float lightAt;
            if (lights && lensLight(start, away, u_waterInvView, lightCount, u_pointLightData, lit, lightAt) &&
                !opaqueBefore(start + away * lightAt, u_proj, size, lensFlipped, u_position_texture, u_normal_texture)) {
              beyond = true;
              color = lit;
            }

            return beyond;
          };

          // what the view ray sees through the glass, with the share of light leaving along it in w
          float3 echoFrom[4], echoDir[4];
          float echoWeight[4] = { 0.0, 0.0, 0.0, 0.0 };
          auto lensView = [&]() {
            float2 traced, glassUV;
            float3 start, away;
            float sure, weight, behindWeight;
            int landed;
            float3 glanceFrom, glance;
            float glanceShare;
            bool flipped;

            int result = lensUV(px, size, u_proj, u_transparency.y, u_glassFront_texture, u_glassFrontNormal_texture,
                                u_glassBack_texture, u_glassBackNormal_texture, u_glassBehindFront_texture, u_glassBehindFrontNormal_texture,
                                u_glassBehindBack_texture, u_glassBehindBackNormal_texture, u_position_texture, u_normal_texture,
                                echoFrom, echoDir, echoWeight, traced, glassUV, start, away, sure, landed, weight, behindWeight,
                                glanceFrom, glance, glanceShare, flipped);
            lensFlipped = flipped;
            lensBehind = landed != landOpaque;

            // the thin rim the trace misses looks straight through, matching what lies past the edge
            float2 at = result == lensNone ? gl_FragCoord.xy / size : (result == lensHit ? traced : uv);
            float3 seen = u_final_texture.sample(u_final_texture_smp, clamp(at, float2(0.0), float2(1.0)), level(0.0)).rgb;

            // a lamp behind its lens stands in front of the reflector the ray lands on
            if (result == lensHit) {
              float3 lit;
              float lightAt;
              float2 positionSize = float2(u_position_texture.get_width(), u_position_texture.get_height());
              uint2 landedPixel = uint2(clamp(at * positionSize, float2(0.0), positionSize - 1.0));
              float3 landedEye = u_position_texture.read(landedPixel).xyz;
              if (lensLight(start, away, u_waterInvView, lightCount, u_pointLightData, lit, lightAt) && lightAt < length(landedEye - start)) {
                seen = lit;
              } else {
                // a coated metal keeps its base roughness in the coat code, flaked paint scatters too much to mirror the lamp
                float4 specularSample = u_specular_texture.read(landedPixel);
                float coatCode = floor(specularSample.a * 255.0 + 0.5);
                float2 material = u_material_texture.read(landedPixel).rg;
                if (coatCode >= 8.0) material.r = coatCode >= 128.0 ? 1.0 : saturate(max((coatCode - 16.0) / 104.0, 0.045));

                // the scene was shaded for the straight view, a lens that bends the ray makes a reflector mirror the lamp elsewhere
                float3 mirror = lensMirror(away, landedEye, u_normal_texture.read(landedPixel).xyz, material,
                                           u_diffuse_texture.read(landedPixel).rgb, specularSample.rgb,
                                           u_waterInvView, lightCount, u_pointLightData);
                seen = max(seen, mirror);
              }
            }

            // off the screen the ray reads the glass probe or the environment
            if (result != lensNone && sure < 1.0) {
              float3 beyondColor = float3(0.0);
              if (lensBeyond(start, away, result == lensAway, true, beyondColor)) seen = mix(beyondColor, seen, sure);
            }

            // what the other glass reflects toward this ray, read off screen when it is not on it
            float3 mirrored = float3(0.0);
            if (landed != landOpaque && glanceShare > 0.0) {
              float gt, greach, gid;
              int gkind = landOpaque;
              float2 gpixel;
              float gsure = 0.0;

              int gmet = lensLand(glanceFrom, glance, 0.0, false, 64, u_glassFront_texture, u_glassBack_texture,
                                  u_glassBehindFront_texture, u_glassBehindBack_texture,
                                  u_glassFrontNormal_texture, u_glassBehindFrontNormal_texture,
                                  u_position_texture, u_normal_texture, u_proj, size, flipped, gt, greach, gid, gkind, gpixel);
              if (gmet == 1) {
                float2 gland = lensPixel(glanceFrom + glance * gt, u_proj, size, flipped);
                float2 ghit = clamp(gland, float2(0.5), size - 0.5);
                gsure = landTrust(gland, size) * (1.0 - smoothstep(0.8, 1.0, gt / greach));
                mirrored = u_final_texture.sample(u_final_texture_smp, ghit / size, level(0.0)).rgb;
              }

              if (gsure < 1.0) {
                float3 gbeyond = float3(0.0);
                lensBeyond(glanceFrom, glance, true, true, gbeyond);
                mirrored = mix(gbeyond, mirrored, gsure);
              }
            }

            // another glass the ray passed through adds its own surface and tint
            if (landed != landOpaque) {
              float4 qAcc = u_bColor_texture.sample(u_bColor_texture_smp, glassUV, level(0.0));
              float4 qRefl = u_bReflect_texture.sample(u_bReflect_texture_smp, glassUV, level(0.0));
              float4 qTr = u_bTransmit_texture.sample(u_bTransmit_texture_smp, glassUV, level(0.0));
              if (landed == landGlass) {
                qAcc = max(u_tColor_texture.sample(u_tColor_texture_smp, glassUV, level(0.0)) - qAcc, float4(0.0));
                qRefl = max(u_tReflect_texture.sample(u_tReflect_texture_smp, glassUV, level(0.0)) - qRefl, float4(0.0));
                qTr = max(u_tTransmit_texture.sample(u_tTransmit_texture_smp, glassUV, level(0.0)) - qTr, float4(0.0));
              }

              // light that reflected inside the other glass leaves it elsewhere, read off screen
              seen *= behindWeight;
              for (int k = 2; k < 4; ++k) {
                float3 beyondColor = float3(0.0);
                if (echoWeight[k] > 0.0 && lensBeyond(echoFrom[k], echoDir[k], true, true, beyondColor)) {
                  seen += beyondColor * echoWeight[k];
                }
              }

              // light reflecting off the outside of the other glass never gets into it
              float into = glanceShare > 0.0 ? 1.0 - glanceShare : 1.0;
              float3 outside = glanceShare > 0.0 ? mirrored * glanceShare : qRefl.rgb;
              seen = qAcc.rgb / max(qAcc.a, 1e-6) * (1.0 - exp(-qTr.a)) + outside + seen * exp(-qTr.rgb) * into;
            }

            return float4(seen, weight);
          };

          if (lens) {
            // two reflections inside the glass are read off screen, a light only shows when no other glass blocks it
            float4 view = lensView();
            background = view.rgb * view.w;

            for (int k = 0; k < 2; ++k) {
              if (echoWeight[k] <= 0.0) continue;

              float3 beyondColor = float3(0.0);
              bool beyond = lensBeyond(echoFrom[k], echoDir[k], true, false, beyondColor);

              float3 lit;
              float lightAt;
              if (!lensBehind && lensLight(echoFrom[k], echoDir[k], u_waterInvView, lightCount, u_pointLightData, lit, lightAt) &&
                  !opaqueBefore(echoFrom[k] + echoDir[k] * lightAt, u_proj, size, lensFlipped, u_position_texture, u_normal_texture) &&
                  !glassBetween(echoFrom[k], echoDir[k], lightAt, nearest.w, size, u_glassFront_texture, u_glassBack_texture,
                                u_glassBehindFront_texture, u_glassBehindBack_texture, u_proj, lensFlipped)) {
                beyond = true;
                beyondColor = lit;
              }

              if (beyond) background += beyondColor * echoWeight[k];
            }
          }

          float coverage = 1.0 - exp(-tr.a);
          float3 surface = acc.rgb / max(acc.a, 1e-6) * coverage + refl.rgb;

          // glass turns to a mirror at grazing views, which carries the traced image out to the silhouette
          float grazing = 1.0;
          if (u_glass.z > 0.5) {
            float4 fn = u_glassFrontNormal_texture.read(px);
            if (fn.w > 0.5) {
              float3 vd = normalize(u_glassFront_texture.read(px).xyz);
              float c = saturate(dot(-vd, normalize(fn.xyz)));
              grazing = 1.0 - (0.04 + 0.96 * pow(1.0 - c, 5.0));
            }
          }
          float3 through = background * exp(-tr.rgb) * grazing;
          color = surface + through;
          if (u_glass.z > 0.5 && u_glassFront_texture.read(px).w > 0.5) {
            color += glassReflection(px, size, u_proj, u_transparency.y, noise, u_glassFront_texture, u_glassFrontNormal_texture,
                                     u_position_texture, u_normal_texture, u_final_texture, u_final_texture_smp);
          }
          float share = dot(surface, float3(0.2126, 0.7152, 0.0722)) / max(dot(color, float3(0.2126, 0.7152, 0.0722)), 1e-6);

          // a closed glass focuses what lies behind it close to itself, so the lens focuses on the glass
          surfaceOut = float4(tz.x / max(tz.y, 1e-6), lens ? 1.0 : saturate(max(share, coverage)), 0.0, 1.0);
        }

        // the water plane, a ray against the sheet with waves, a screen space reflection, refraction with depth absorption and the view from below
        if (u_water.y > 0.5) {
          bool zUp = u_zUp > 0.5;
          float mpu = u_waterColor.w;
          float3 upW = zUp ? float3(0.0, 0.0, 1.0) : float3(0.0, 1.0, 0.0);
          float2 baseUV = gl_FragCoord.xy / size;
          float4 gpos = u_position_texture.read(px);
          bool opaque = u_normal_texture.read(px).a >= 0.5;
          // the ray starts on the camera plane under the pixel, which is the eye itself for perspective
          float3 startEye = eyeAtDepth(baseUV * 2.0 - 1.0, 0.0, u_invProj);
          float3 dirEye = eyeRay(baseUV * 2.0 - 1.0, u_invProj);
          float3 camW = (u_waterInvView * float4(startEye, 1.0)).xyz;
          float3 dirW = normalize((u_waterInvView * float4(dirEye, 0.0)).xyz);
          float dOpaque = opaque ? length(gpos.xyz - startEye) : 1e30;
          float camH = dot(camW, upW), dirH = dot(dirW, upW);
          float t = abs(dirH) > 1e-6 ? (u_water.x - camH) / dirH : -1.0;
          bool under = camH < u_water.x;
          float3 hitW = camW + dirW * t;
          float2 hp = zUp ? hitW.xy : hitW.xz;
          float2 along = float2(dot(hp, u_waterTurn.xy), hp.y * u_waterTurn.x - hp.x * u_waterTurn.y);
          bool inside = all(along >= u_waterBounds.xy) && all(along <= u_waterBounds.zw);

          // red goes within a few meters, blue green carries, by the water's own color.
          float3 absorb = (1.0 - u_waterColor.rgb) * 0.45 + float3(0.02, 0.01, 0.015);
          float3 skyAmbient = u_prefiltered_texture.sample(u_prefiltered_texture_smp, mix(upW, float3(upW.x, upW.z, -upW.y), u_zUp), level(6.0)).rgb * u_iblTint.rgb * u_iblEnabled;
          float3 scatter = u_waterColor.rgb * skyAmbient * 0.06;
          float ior = u_water.z;
          float time = u_waterWaves.x;
          WaterOcean ocean = { u_ocean0, u_ocean1, u_ocean2, u_waterOcean };

          // the shortest wave a pixel holds, its footprint stretched along a grazing view
          auto waveFootprint = [&](float distance, float grazing) {
            return 4.0 * pixelSizeAt(distance / mpu, u_proj, size.y) * mpu / max(grazing, 0.1);
          };

          // summed waves, their slope in meters, the ones a pixel can't hold left out so they don't alias.
          auto waveNormal = [&](float2 p, float distance, float grazing) {
            float2 g = waterSlope(ocean, p, time, waveFootprint(distance, grazing), u_waterWaves.w);
            return zUp ? normalize(float3(-g.x, -g.y, 1.0)) : normalize(float3(-g.x, 1.0, -g.y));
          };

          // the waves left out still tilt the light, so far water turns rougher instead of into a mirror.
          auto waveRoughness = [&](float distance, float grazing) {
            float alpha = max(u_water.w, 0.02);
            alpha *= alpha;
            return sqrt(sqrt(alpha * alpha + 2.0 * waterSlopeVariance(ocean, waveFootprint(distance, grazing), u_waterWaves.w)));
          };
          auto environment = [&](float3 r, float rough) {
            return u_prefiltered_texture.sample(u_prefiltered_texture_smp, mix(r, float3(r.x, r.z, -r.y), u_zUp), level(rough * 5.0)).rgb * u_iblTint.rgb * u_iblEnabled;
          };

          if (!under && inside && t > 0.0 && t < dOpaque) {
            float3 N = waveNormal(hp * mpu, t * mpu, abs(dirH));
            float3 V = -dirW;
            float NoV = saturate(dot(N, V));
            float f0 = pow((ior - 1.0) / (ior + 1.0), 2.0);
            float F = f0 + (1.0 - f0) * pow(1.0 - NoV, 5.0);

            // what's under the surface, bent by its slope and dimmed by the depth it's seen through.
            float thickness = opaque ? (dOpaque - t) * mpu : 60.0;
            float2 tilt = (zUp ? N.xy : N.xz) * 0.04 * saturate(thickness * 0.5);
            float3 below = u_final_texture.sample(u_final_texture_smp, clamp(baseUV + tilt, float2(0.0), float2(1.0)), level(0.0)).rgb;
            float3 T = exp(-absorb * thickness);
            float3 refracted = below * T + scatter * (1.0 - T);

            // the reflection, marched against the scene in screen space before falling back to the sky.
            float3 R = reflect(dirW, N);
            R = normalize(R + upW * max(0.02 - dot(R, upW), 0.0));
            float rough = waveRoughness(t * mpu, abs(dirH));
            float3 reflection = environment(R, rough);
            float s = 0.2 / mpu;
            for (int i = 0; i < 40; ++i) {
              float3 q = hitW + R * s;
              float4 qe = u_waterView * float4(q, 1.0);
              float4 qc = u_proj * qe;
              if (qc.w <= 1e-4) break;
              float2 quv = qc.xy / qc.w * 0.5 + 0.5;
              if (any(quv < float2(0.0)) || any(quv > float2(1.0))) break;
              uint2 qpx = uint2(quv * size);
              if (u_normal_texture.read(qpx).a >= 0.5) {
                float sceneZ = -u_position_texture.read(qpx).z, rayZ = -qe.z;
                if (rayZ > sceneZ && rayZ - sceneZ < s * 0.35 + 0.1 / mpu) {
                  float2 edge = min(quv, 1.0 - quv);
                  float fade = saturate(min(edge.x, edge.y) * 12.0);
                  reflection = mix(reflection, u_final_texture.read(qpx).rgb, fade);
                  break;
                }
              }
              s *= 1.18;
            }

            // the glint of the sun or moon off the waves, widened by the size of its disk
            float3 L = normalize(u_sunDirection.xyz);
            float3 H = normalize(V + L);
            float a2 = pow(max(rough * rough, 0.002) + 0.5 * tan(u_sunDirection.w), 2.0);
            float NoH = saturate(dot(N, H)), NoL = saturate(dot(N, L));
            float D = a2 / (3.14159265 * pow(NoH * NoH * (a2 - 1.0) + 1.0, 2.0));

            // the waves that send the light to the eye are tilted halfway toward it, so far water isn't a mirror for a high moon
            float Fh = f0 + (1.0 - f0) * pow(1.0 - saturate(dot(V, H)), 5.0);

            // the waves in front hide part of the ones behind, most of them on far water
            float hidden = NoL * sqrt(NoV * NoV * (1.0 - a2) + a2) + NoV * sqrt(NoL * NoL * (1.0 - a2) + a2);
            float3 glint = u_sunIrradiance.rgb * NoL * Fh * D * 0.5 / max(hidden, 0.02);

            // land and everything on it shadows the glint, four taps around the pixel soften its edge
            if (max(glint.r, max(glint.g, glint.b)) > 1e-5) {
              float spread = max(1.5 * pixelSizeAt(t, u_proj, size.y), 0.05 / mpu);
              float turn = 6.2831853 * fract(52.9829189 * fract(dot(gl_FragCoord.xy + 5.588238 * float(frameIndex % 64), float2(0.06711056, 0.00583715))));
              float lit = 0.0;
              for (int i = 0; i < 4; ++i) {
                float2 o = spread * float2(cos(turn + 1.5707963 * float(i)), sin(turn + 1.5707963 * float(i)));
                float3 at = hitW + (zUp ? float3(o, 0.0) : float3(o.x, 0.0, o.y));
                lit += 0.25 * sunVisibility((u_waterView * float4(at, 1.0)).xyz, 0, u_shadow_atlas, u_shadow_data, u_shadow_pagetable, _u);
              }
              glint *= lit;
            }

            // the surface fades in over the first 25 cm of depth, a hard waterline stairsteps once it's upscaled
            float shore = opaque ? saturate(thickness * abs(dirH) * 4.0) : 1.0;
            color = mix(color, mix(refracted, reflection, F) + glint, shore);
            surfaceOut = float4(1.0 / max(t, 1e-2), 1.0, 0.0, 1.0);
          } else if (under) {
            // under water everything is seen through it, the surface from below through snell's window.
            bool upward = t > 0.0 && t < dOpaque && inside;
            float path = upward ? t : min(dOpaque, 1e6);
            float3 seen = color;
            if (upward) {
              float3 N = waveNormal(hp * mpu, t * mpu, abs(dirH));
              float3 out = refract(dirW, -N, ior);
              seen = dot(out, out) > 1e-6 ? environment(out, waveRoughness(t * mpu, abs(dirH))) : scatter * 4.0;
            }
            float3 T = exp(-absorb * path * mpu);
            color = seen * T + scatter * (1.0 - T);
            surfaceOut = float4(1.0 / max(path, 1e-2), 1.0, 0.0, 1.0);
          }
        }
        o_tResolved_texture = float4(min(color, float3(60000.0)), 1.0);
        o_tSurface_texture = surfaceOut;
      }
      """#
  }
}
