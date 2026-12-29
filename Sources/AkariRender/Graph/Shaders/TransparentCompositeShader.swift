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
  /// The shader drawn by the `transparent composite` pass.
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
      Sampler(BackGBuffer.backPosition)
      Sampler(BackGBuffer.backNormal)
      Sampler(BackGBuffer.backDiffuse)
      Sampler(BackGBuffer.backMaterial)
      Sampler(IrradianceBuffer.irradiance, .samplerCube)
      Samplers.skyMap
      Samplers.skyViews
      Uniforms.skyMaps
      Samplers.probeVolume
      Uniforms.probeGridSize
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
      Samplers.primBoxes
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
      Sampler(VolumeIntegratedBuffer.volumeIntegrated)
      Uniforms.volume
      Uniforms.volumeRange
      Uniforms.halfScale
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
        + "constexpr constant bool resolveWater = true;\n" + ShaderLibrary.underWaterMSL + "\n"
        + ShaderLibrary.probeVolumeMSL + "\n" + ShaderLibrary.skyVisibilityMSL + "\n"
        + ShaderLibrary.lightShapingMSL + "\n" + ShaderLibrary.volumeFogMSL + "\n" + Self.lensMSL + "\n" + mainMSL
    }

    /// Traces a view ray through glass and its reflection.
    static let lensMSL = #"""
      // Returns where an eye space point lands on screen, in pixels, matching the way the g-buffer is laid out.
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

      // Returns whether an opaque surface on screen stands in front of an eye space point, so a light shut inside a box
      // never shows.
      static bool opaqueBefore(float3 p, float4x4 proj, float2 size, bool flipY, texture2d<float> position, texture2d<float> normal)
      {
        if (p.z > -1e-3) return false;

        float2 pixel = lensPixel(p, proj, size, flipY);
        if (!onScreen(pixel, size)) return false;

        float2 positionSize = float2(position.get_width(), position.get_height());
        uint2 at = uint2(clamp(pixel / size * positionSize, float2(0.0), positionSize - 1.0));
        return normal.read(at).a >= 0.5 && position.read(at).z > p.z + 0.01 * abs(p.z);
      }

      // Returns how far to trust a ray's spot on screen, which is less the farther past the screen's edge it landed.
      static float landTrust(float2 land, float2 size)
      {
        float2 past = max(max(-land, land - size), float2(0.0));
        return 1.0 - smoothstep(0.0, max(size.x, size.y), length(past));
      }

      // What is known of the scene past what the camera sees.
      struct FarSide
      {
        // The sides of solids that face away from the camera.
        texture2d<float> positions;
        texture2d<float> normals;

        // The box each prim fills, as three rows that take a place in the world to the box's own space.
        texture2d<float> boxes;
        float4x4 invView;

        // Returns whether an eye space point is within the box of a prim, which is always so when its box is unknown.
        // Returns whether the box of a prim is known, which it is not for skinned and instanced meshes.
        bool knows(float prim) const
        {
          int id = int(prim + 0.5);
          int perRow = int(boxes.get_width()) / 3;
          int row = id / max(perRow, 1);
          return id >= 0 && perRow > 0 && row < int(boxes.get_height()) && any(boxes.read(uint2((id % perRow) * 3, row)) != 0.0);
        }

        // Returns whether an eye space point is within the box of a prim, which is always so when its box is unknown.
        bool reaches(float3 eye, float prim) const
        {
          int id = int(prim + 0.5);
          int perRow = int(boxes.get_width()) / 3;
          int row = id / max(perRow, 1);
          if (id < 0 || perRow < 1 || row >= int(boxes.get_height())) return true;

          float4 world = float4((invView * float4(eye, 1.0)).xyz, 1.0);
          uint2 at = uint2((id % perRow) * 3, row);
          float3 inBox = float3(dot(boxes.read(at), world), dot(boxes.read(at + uint2(1, 0)), world), dot(boxes.read(at + uint2(2, 0)), world));
          return all(abs(inBox) <= 1.001);
        }
      };

      // Returns whether the surface under a pixel belongs to a closed solid whose far side is known, with both sides. An
      // open sheet has no inside, and the far side of some other prim says nothing of how deep this one reaches.
      static bool solidAt(float2 pixel, float2 size, texture2d<float> positions, FarSide farSide,
                          thread float4 &nearSide, thread float4 &awaySide)
      {
        uint2 at = uint2(clamp(pixel, float2(0.0), size - 1.0));
        nearSide = positions.read(at);
        awaySide = farSide.positions.read(at);
        float mark = farSide.normals.read(at).a;
        return mark > 0.5 && mark < 1.5 && abs(awaySide.w - nearSide.w) < 0.5 && awaySide.z < nearSide.z;
      }

      // Where a ray landed on something that the camera did not draw there.
      struct Landing
      {
        // 0 for a spot the camera sees, 1 for the far side of a solid, and 2 for a surface that carries on behind
        // whatever hides it.
        int kind;

        // The pixel that holds the surface's color, and the spot and the normal of a surface that carries on.
        float2 source;
        float3 at;
        float3 normal;
      };

      // Returns the plane a drawn surface lies in around a pixel, from its positions rather than its normals, since
      // those carry bumps.
      static bool planeAt(float2 pixel, float2 size, texture2d<float> positions, texture2d<float> normals,
                          thread float3 &position, thread float3 &normal)
      {
        int2 last = int2(size) - 1;
        int2 at = clamp(int2(pixel), int2(0), last);
        float4 here = positions.read(uint2(at));
        float4 bumped = normals.read(uint2(at));
        if (bumped.a < 0.5) return false;

        // Each side takes the neighbor of the same prim that is nearest in depth, so the plane never leans over an edge.
        float3 across[2] = { float3(0.0), float3(0.0) };
        bool found = true;
        for (int k = 0; k < 2; ++k) {
          int2 step = k == 0 ? int2(4, 0) : int2(0, 4);
          float nearest = 1e30;
          for (int s = -1; s <= 1; s += 2) {
            int2 beside = at + step * s;
            if (any(beside < 0) || any(beside > last)) continue;

            float4 p = positions.read(uint2(beside));
            if (abs(p.w - here.w) > 0.5 || normals.read(uint2(beside)).a < 0.5 || abs(p.z - here.z) >= nearest) continue;
            nearest = abs(p.z - here.z);
            across[k] = (p.xyz - here.xyz) * float(s);
          }
          found = found && nearest < 1e29;
        }

        position = here.xyz;
        normal = normalize(bumped.xyz);
        if (found) {
          float3 even = cross(across[0], across[1]);
          if (dot(even, even) > 1e-20) {
            even = normalize(even);
            normal = dot(even, normal) < 0.0 ? -even : even;
          }
        }
        return true;
      }

      // Moves a pixel at the edge of a surface into it, so that what is measured around it belongs to that surface.
      // Returns false when the surface does not show there.
      static bool wellInside(thread float2 &pixel, float prim, float2 size, texture2d<float> positions, texture2d<float> normals)
      {
        // The edge itself can fall on the texel of whatever stands beside it.
        float3 normal = float3(0.0);
        bool found = false;
        for (int k = 0; k < 9 && !found; ++k) {
          float turn = 0.7853982 * float(k);
          float2 near = clamp(pixel + (k == 0 ? float2(0.0) : 2.0 * float2(cos(turn), sin(turn))), float2(0.0), size - 1.0);
          float4 n = normals.read(uint2(near));
          if (n.a < 0.5 || abs(positions.read(uint2(near)).w - prim) > 0.5) continue;

          found = true;
          pixel = near;
          normal = normalize(n.xyz);
        }
        if (!found) return false;

        float2 toward = float2(0.0);
        float count = 0.0;
        for (int k = 0; k < 8; ++k) {
          float turn = 0.7853982 * float(k);
          float2 aside = float2(cos(turn), sin(turn)) * 0.04 * size.y;
          if (!onScreen(pixel + aside, size)) continue;

          uint2 at = uint2(pixel + aside);
          float4 n = normals.read(at);
          if (n.a < 0.5 || abs(positions.read(at).w - prim) > 0.5 || dot(normalize(n.xyz), normal) < 0.5) continue;
          toward += aside;
          count += 1.0;
        }
        if (count < 1.0 || count > 7.0) return true;

        float2 moved = clamp(pixel + 1.2 * toward / count, float2(0.0), size - 1.0);
        float4 n = normals.read(uint2(moved));
        if (n.a >= 0.5 && abs(positions.read(uint2(moved)).w - prim) < 0.5 && dot(normalize(n.xyz), normal) > 0.5) pixel = moved;
        return true;
      }

      // Returns whether a ray meets the plane of the surface of a prim near a pixel between two points along it.
      static bool carriesOn(float3 from, float3 out, float2 pixel, float prim, float lo, float hi, float2 size,
                            texture2d<float> positions, texture2d<float> normals, FarSide farSide,
                            thread float &meet, thread Landing &landing)
      {
        float3 position, normal;
        if (!wellInside(pixel, prim, size, positions, normals)) return false;
        if (!planeAt(pixel, size, positions, normals, position, normal)) return false;

        // The plane is laid over a wide ring around the pixel, since the slope of one ripple points a far ray anywhere.
        float3 ring[8];
        bool held[8];
        float3 middle = position;
        float count = 1.0;
        for (int k = 0; k < 8; ++k) {
          float turn = 0.7853982 * float(k);
          float2 beside = pixel + float2(cos(turn), sin(turn)) * 0.04 * size.y;
          held[k] = false;
          if (!onScreen(beside, size)) continue;

          float4 p = positions.read(uint2(beside));
          float4 n = normals.read(uint2(beside));
          if (abs(p.w - prim) > 0.5 || n.a < 0.5 || dot(normalize(n.xyz), normal) < 0.5) continue;
          ring[k] = p.xyz;
          held[k] = true;
          middle += p.xyz;
          count += 1.0;
        }

        float3 wide = float3(0.0);
        for (int k = 0; k < 8; ++k) {
          int next = (k + 1) % 8;
          if (held[k] && held[next]) wide += cross(ring[k] - position, ring[next] - position);
        }

        float3 center = position;
        if (dot(wide, wide) > 1e-20) {
          wide = normalize(wide);
          normal = dot(wide, normal) < 0.0 ? -wide : wide;
          position = middle / count;
        }

        float facing = dot(out, normal);
        if (facing > -1e-4) return false;

        float along = dot(position - from, normal) / facing;
        if (along < lo || along > hi) return false;

        // The surface ends somewhere, such as a floor with nothing around it.
        if (!farSide.reaches(from + out * along, prim)) return false;

        // Only something flat carries on. A post or a ball bends away within a few of its own radii, always to the same
        // side, while ripples even out. A surface that does not reach around the pixel is too small to tell.
        if (count < 4.0) return false;

        float bend = 0.0;
        for (int k = 0; k < 8; ++k) {
          if (!held[k]) continue;
          float3 toward = ring[k] - center;
          bend += 2.0 * dot(toward, normal) / max(dot(toward, toward), 1e-12);
        }
        if (length(from + out * along - position) * abs(bend) / (count - 1.0) > 1.5) return false;

        meet = along;
        landing.kind = 2;
        landing.source = pixel;
        landing.at = from + out * along;
        landing.normal = normal;
        return true;
      }

      // Returns whether the camera sees past a flat surface somewhere on the straight way from a pixel it shows at to a
      // spot solved for on its plane. The surface ended before that spot, such as a wall with open sky beside it.
      static bool endsBefore(float3 spot, float2 pixel, float2 size, texture2d<float> positions, texture2d<float> normals,
                             float4x4 proj, bool flipY)
      {
        float4 here = positions.read(uint2(clamp(pixel, float2(0.0), size - 1.0)));
        float hereDepth = -here.z;
        float spotDepth = max(-spot.z, 0.05);
        for (int i = 1; i <= 16; ++i) {
          // Even steps on screen, which crowd toward the nearer end along the surface.
          float s = float(i) / 17.0;
          float along = s * hereDepth / (s * hereDepth + (1.0 - s) * spotDepth);
          float3 q = mix(here.xyz, spot, along);
          if (q.z > -0.05) break;

          float2 p = lensPixel(q, proj, size, flipY);
          if (!onScreen(p, size)) break;

          uint2 at = uint2(p);
          if (normals.read(at).a < 0.5) return true;

          float4 there = positions.read(at);
          if (abs(there.w - here.w) > 0.5 && there.z < q.z - 0.02 - 0.02 * abs(q.z)) return true;
        }

        return false;
      }

      // Returns the sharp environment along an eye space direction, before its tint.
      static float3 lensEnvironment(float3 direction, float4x4 invView, float zUp, texturecube<float> environment, sampler smp)
      {
        float3 w = normalize((invView * float4(direction, 0.0)).xyz);
        return environment.sample(smp, mix(w, float3(w.x, w.z, -w.y), zUp), level(0.0)).rgb;
      }

      // Follows a ray past the probe it starts beside, until it is farther out than what the probe sees that way.
      // Returns the direction from the probe to that spot, with `along` at zero when the ray ends in open sky, and false
      // when it went behind something for good, where the probe cannot see it.
      static bool probeLands(float3 from, float3 toward, float4 sphere, int probe, float farthest, texture2d<float> atlas,
                             sampler smp, thread float3 &look, thread float &along)
      {
        // Above one, the spot is farther out than what the probe sees there.
        auto depthAt = [&](float t) {
          float3 q = from + toward * t - sphere.xyz;
          return length(q) * probeSphereNearness(atlas, smp, probe, normalize(q));
        };

        // The steps grow with the distance, since the probe's texels do too.
        float before = 0.0;
        float t = sphere.w * 0.05;
        bool wasBehind = false;
        along = 0.0;
        look = toward;
        for (int i = 0; i < 40; ++i) {
          bool behind = depthAt(t) > 1.0;
          if (behind && !wasBehind) {
            float lo = before, hi = t;
            for (int k = 0; k < 7; ++k) {
              float mid = 0.5 * (lo + hi);
              if (depthAt(mid) > 1.0) hi = mid;
              else lo = mid;
            }

            // The ray lands where the distance passes through the surface. Where it jumps instead, the ray only went
            // behind something, and it may come out again on the other side.
            if (depthAt(hi) < 1.1) {
              along = hi;
              look = normalize(from + toward * along - sphere.xyz);
              return true;
            }
          }
          if (t >= farthest) return !behind;

          wasBehind = behind;
          before = t;
          t = min(t * 1.15 + sphere.w * 0.05, farthest);
        }

        return !wasBehind;
      }

      // Returns what the sphere probe around the glass sees along a leaving ray. It returns false where no probe holds
      // the glass or the ray went where it cannot see, and tells how far away the ray landed.
      static bool lensProbe(float3 start, float3 direction, float4x4 invView, int count,
                            texture2d<float> atlas, sampler smp, texture2d<float> info, float3 boxMin, float3 boxMax,
                            float spread, thread float3& radiance, thread float &landedAt, thread float &width)
      {
        landedAt = 0.0;
        float3 from = (invView * float4(start, 1.0)).xyz;
        float3 toward = normalize((invView * float4(direction, 0.0)).xyz);
        int best = -1;
        float nearest = 1e30;
        for (int i = 0; i < count; ++i) {
          float4 sphere = info.read(uint2(i, 0));
          if (info.read(uint2(i, 1)).x <= 0.0) continue;
          // The corner of a cube stands the root of three from the middle, in half widths.
          float d = length(from - sphere.xyz) / max(sphere.w, 1e-6);
          if (d < 1.8 && d < nearest) {
            nearest = d;
            best = i;
          }
        }
        if (best < 0) return false;
        width = info.read(uint2(best, 0)).w;

        float3 look;
        float farthest = 2.0 * length(boxMax - boxMin) + length(from - 0.5 * (boxMin + boxMax));
        if (!probeLands(from, toward, info.read(uint2(best, 0)), best, farthest, atlas, smp, look, landedAt)) return false;

        // Rough glass sees a wide patch, which the probe holds in its blurred levels.
        float level = min(4.0 * sqrt(0.5 * spread), 3.0);

        // The probe is coarse, so it is blurred over about a texel to keep edges smooth through a lens.
        float3 t1 = normalize(cross(look, abs(look.y) < 0.99 ? float3(0.0, 1.0, 0.0) : float3(1.0, 0.0, 0.0)));
        float3 t2 = cross(look, t1);

        int mip = int(level);
        radiance = mix(probeSphereMip(atlas, smp, best, mip, look), probeSphereMip(atlas, smp, best, mip + 1, look), fract(level));
        if (level > 0.5) return true;

        radiance *= 0.2;
        for (int k = 0; k < 4; ++k) {
          float a = 1.5707963 * float(k) + 0.7853982;
          radiance += probeSphereMip(atlas, smp, best, 0, normalize(look + (t1 * cos(a) + t2 * sin(a)) * \#(1.6 / Float(Akari.LightProbes.octResolution)))) * 0.2;
        }
        return true;
      }

      // Returns the nearest sphere light the ray hits. Lights stand in front of the probe and the environment.
      static bool lensLight(float3 start, float3 direction, float4x4 invView, int count, texture2d<float> lights,
                            thread float3 &radiance, thread float &distance)
      {
        float3 from = (invView * float4(start, 1.0)).xyz;
        float3 toward = normalize((invView * float4(direction, 0.0)).xyz);
        float nearest = 1e30;

        for (int i = 0; i < count; ++i) {
          // Every ray here came through glass, and a light hidden from refraction never shows in glass.
          if (lights.read(uint2(5, i)).w > 0.5) continue;

          float4 posIntensity = lights.read(uint2(0, i));
          float4 colorRadius = lights.read(uint2(1, i));
          float4 tube = lights.read(uint2(3, i));
          float3 offset = from - posIntensity.xyz;
          float t = -1.0;

          if (tube.w < 0.0) {
            // A rect is hit on its own face, and it is lit only from its front unless it is double sided.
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

          // A light hidden from the camera still shows through glass, with its usdlux shaping toward the ray just as it
          // lights the scene.
          nearest = t;
          radiance = colorRadius.rgb * posIntensity.w * lightShaping(lights, i, -toward);
        }

        distance = nearest;
        return nearest < 1e30;
      }

      // Returns what a smooth metal that a bent view ray lands on mirrors of the lights along that ray. Its gloss
      // spreads each light wider at the same power.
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

          // The light fades from its own radius out to the spread, which holds the same power as its sharp disc.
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

      // Returns how much the glass mirror changes at a pixel when the scene it reflects is on screen. Its reflected ray
      // is marched to the first surface, and that surface takes the place of the environment the glass already
      // reflects, fading back to it toward the screen edges. A ray that lands on the far side of a solid gives that
      // pixel in farPixel and its share in farShare, and the caller adds the light there. What the screen does not hold
      // is left to the caller too, as the share of the mirror that is still missing.
      static float3 glassReflection(uint2 px, float2 size, float4x4 proj, float ior, float noise,
                                    texture2d<float> front, texture2d<float> frontNormal,
                                    texture2d<float> positions, texture2d<float> normals, FarSide farSide,
                                    thread uint2 &farPixel, thread float &farShare,
                                    thread float3 &from, thread float3 &toward, thread float &missing,
                                    texture2d<float> lit, sampler smp,
                                    float4x4 invView, float zUp, float3 tint,
                                    texturecube<float> environment, sampler environmentSmp)
      {
        float3 p = front.read(px).xyz;
        float3 n = normalize(frontNormal.read(px).xyz);
        float3 v = -towardEye(p, proj);
        float3 r = reflect(v, n);
        float2 here = lensPixel(p, proj, size, false);
        float2 center = float2(px) + 0.5;

        // Flips y only on a clear win, so pixels across the screen's middle never disagree by rounding alone.
        float upright = abs(here.y - center.y);
        float mirrored = abs(size.y - here.y - center.y);
        bool flipY = mirrored < upright - 1.0;
        float f0 = (ior - 1.0) / (ior + 1.0);
        f0 *= f0;
        float F = f0 + (1.0 - f0) * pow(1.0 - saturate(dot(n, -v)), 5.0);
        from = p;
        toward = r;
        missing = F;

        // Marches across the screen with perspective correct depth in at most 48 noisy strides, then halves in on the
        // crossing. The ray runs on until it leaves the screen, since a puddle mirrors walls many times farther off
        // than itself.
        float far = max(-p.z, 1.0) * 100.0;
        if (r.z > 0.0) far = min(far, (-0.01 - p.z) / r.z);
        float3 end = p + r * far;
        float2 s0 = lensPixel(p, proj, size, flipY);
        float2 s1 = lensPixel(end, proj, size, flipY);
        float2 delta = s1 - s0;
        float k0 = 1.0 / p.z, k1 = 1.0 / end.z;

        // The part past the screen's edge is cut off, and depth stays perspective correct because it is linear on screen.
        float inside = 1.0;
        if (delta.x > 0.0) inside = min(inside, (size.x - 1.0 - s0.x) / delta.x);
        if (delta.x < 0.0) inside = min(inside, -s0.x / delta.x);
        if (delta.y > 0.0) inside = min(inside, (size.y - 1.0 - s0.y) / delta.y);
        if (delta.y < 0.0) inside = min(inside, -s0.y / delta.y);
        inside = saturate(inside);
        delta *= inside;
        k1 = mix(k0, k1, inside);
        float pixels = max(abs(delta.x), abs(delta.y));
        if (pixels < 2.0) return float3(0.0);

        // The strides are two pixels, with fewer where the glass faces the view and barely mirrors.
        float strides = mix(16.0, 48.0, saturate((F - f0) * 6.0));
        int steps = int(clamp(pixels * 0.5, 2.0, strides));
        float before = 0.0;
        float lastZ = p.z;
        float passedId = -1.0;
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
            passedId = -1.0;
            continue;
          }

          float sceneZ = positions.read(at).z;

          // A ray that was behind a solid and comes into it lands on the side that faces away from the camera.
          float4 nearSide, awaySide;
          bool solid = solidAt(sp, size, positions, farSide, nearSide, awaySide);
          bool passes = solid && rayZ < awaySide.z;
          if (solid && !passes && abs(passedId - nearSide.w) < 0.5) {
            float lo = before, hi = f;
            for (int k = 0; k < 6; ++k) {
              float mid = 0.5 * (lo + hi);
              float4 midNear, midAway;
              if (solidAt(s0 + delta * mid, size, positions, farSide, midNear, midAway) && abs(midNear.w - nearSide.w) < 0.5 &&
                  1.0 / mix(k0, k1, mid) < midAway.z) {
                lo = mid;
              } else {
                hi = mid;
              }
            }

            float2 hp = clamp(s0 + delta * lo, float2(0.0), size - 1.0);
            float2 edge = min(hp, size - hp) / (0.2 * size);
            farPixel = uint2(hp);
            farShare = F * saturate(min(edge.x, edge.y)) * (1.0 - smoothstep(0.75, 1.0, lo));
            missing = F - farShare;
            return lensEnvironment(r, invView, zUp, environment, environmentSmp) * tint * -farShare;
          }
          passedId = passes ? nearSide.w : -1.0;

          // Only a surface facing the ray can be hit, so a surface the ray passes behind isn't reflected again along
          // its back.
          if (rayZ < sceneZ && !passes && sceneZ - rayZ < thickness && dot(hitNormal.xyz, r) < 0.0) {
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

            // Fade out toward the screen's edges and the end of the ray, so hits give way to misses gradually.
            float2 edge = min(hp, size - hp) / (0.2 * size);
            float fade = saturate(min(edge.x, edge.y)) * (1.0 - smoothstep(0.75, 1.0, hi));

            // Read through a small disc that widens the farther the ray went, which adds a touch of blur like a mirror
            // that is not quite perfect.
            float blur = 1.0 + 6.0 * hi;
            float3 c = lit.read(uint2(hp)).rgb * 2.0;
            for (int k = 0; k < 4; ++k) {
              float a = 1.5707963 * float(k) + 6.2831853 * noise;
              c += lit.read(uint2(clamp(hp + float2(cos(a), sin(a)) * blur, float2(0.0), size - 1.0))).rgb;
            }
            float3 sky = lensEnvironment(r, invView, zUp, environment, environmentSmp) * tint;
            missing = F * (1.0 - fade);
            return (c / 6.0 - sky) * F * fade;
          }
          before = f;
        }
        return float3(0.0);
      }

      // What a view ray through glass ends on.
      constant int lensNone = 0;
      constant int lensHit = 1;
      constant int lensAway = 2;

      // What a ray landed on: the opaque scene, another glass in front, or the glass behind this one.
      constant int landOpaque = 0;
      constant int landGlass = 1;
      constant int landBehind = 2;

      // Returns the near and far side of one glass under a pixel, from whichever layer holds it.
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

      // Averages the normals of nearby texels that agree, so curves blend and flat edges stay sharp.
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

      // Returns where a ray leaves a side, on the first plane it crosses among the texels around it.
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

      // Returns 0 while a point is inside the glass, 1 once it has left the near side, and 2 once it has left the far
      // side or the outline.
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

      // Marches a ray inside the glass until it leaves, then bisects to the crossing.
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

        // Returns the side the ray just crossed, read a little past it, or just inside at the outline.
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

      // Returns the other glass under a texel, which is the one behind when the nearest is this glass.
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

      // Returns the other glass under a spot, when it covers most of the four texels around it.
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

      // Returns whether another glass on screen stands between a point and the spot a ray reaches.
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

      // Returns how much light inside the glass reflects back off a side, using the exact dielectric fresnel.
      static float exitFresnel(float cosInside, float ior)
      {
        float sinOut = ior * sqrt(saturate(1.0 - cosInside * cosInside));
        if (sinOut >= 1.0) return 1.0;

        float cosOut = sqrt(1.0 - sinOut * sinOut);
        float s = (ior * cosInside - cosOut) / (ior * cosInside + cosOut);
        float p = (ior * cosOut - cosInside) / (ior * cosOut + cosInside);
        return 0.5 * (s * s + p * p);
      }

      // Carries a ray through one glass until it gets out. The weight is the share that leaves, and the rest echoes
      // inside.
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

        // A ray that never gets out looks along its last direction.
        if (!left) {
          from = at;
          dir = toward;
        }
        return left;
      }

      // Returns the opaque scene under a spot, when it covers most of the four texels around it.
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

      // Finds where a ray crosses another glass's near side between two steps, returning true when that glass is there.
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

      // Finds where a ray crosses the surface it was in front of between two steps, returning true when the scene is
      // there.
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

      // Marches a leaving ray to the first surface behind it. Returns 0 for nothing, 1 for the scene and 2 for another
      // glass. landing says whether it is a spot that the camera drew.
      static int lensLand(float3 from, float3 out, float id, bool others, int steps,
                          texture2d<float> front, texture2d<float> back, texture2d<float> front2, texture2d<float> back2,
                          texture2d<float> frontNormal, texture2d<float> frontNormal2,
                          texture2d<float> positions, texture2d<float> normals, FarSide farSide, float4x4 proj, float2 size, bool flipY,
                          thread float &t, thread float &reach, thread float &glassId, thread int &kind, thread float2 &glassPixel,
                          thread Landing &landing)
      {
        landing.kind = 0;
        float planeId = -1.0;
        float passedId = -1.0;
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
        float hiddenPrim = -1.0;
        float seenZ = from.z;
        float hiddenAt = 0.0;
        bool seen = false;
        bool clear = false;
        float seenAt = 0.0;
        float3 seenPos = from;
        float3 hiderPos = float3(0.0);
        float3 hiderNormal = float3(0.0);
        bool hiderSolid = false;

        // The last three surfaces the ray passed in front of, each with the pixel it was last seen at and its prim.
        float3 passed[3] = { float3(-1.0), float3(-1.0), float3(-1.0) };
        auto remember = [&](float2 pixel, float prim) {
          int slot = 2;
          for (int k = 0; k < 2; ++k) {
            if (abs(passed[k].z - prim) < 0.5) {
              slot = k;
              break;
            }
          }
          for (int k = slot; k > 0; --k) passed[k] = passed[k - 1];
          passed[0] = float3(pixel, prim);
        };

        // A ray that is out of sight when the march ends, or that leaves the screen, never showed what it reached. The
        // floor or the wall that it passed in front of carries on behind whatever hides it and past the screen's edge,
        // so the ray lands where it first meets one of those. A ray that meets none goes on out of the scene.
        //
        // A ray that was never stopped may run on past the march to a far floor. One that shows again behind a surface
        // hit something before that, which is what `limit` holds it to.
        auto landsUnseen = [&](bool ended, float limit) {
          if (wasHidden && seen) {
            float lo = seenAt, hi = hiddenAt;
            for (int k = 0; k < 7; ++k) {
              float mid = 0.5 * (lo + hi);
              float3 m = from + out * mid;
              uint2 at = uint2(clamp(lensPixel(m, proj, size, flipY), float2(0.0), size - 1.0));
              if (normals.read(at).a >= 0.5 && m.z < positions.read(at).z) {
                hi = mid;
              } else {
                lo = mid;
              }
            }

            float2 last = clamp(lensPixel(from + out * lo, proj, size, flipY), float2(0.0), size - 1.0);
            uint2 at = uint2(last);
            if (normals.read(at).a >= 0.5) remember(last, positions.read(at).w);
          }

          float nearest = limit;
          bool found = false;
          for (int k = 0; k < 3; ++k) {
            if (passed[k].z < 0.0) continue;

            float meet;
            Landing spot;
            if (!carriesOn(from, out, passed[k].xy, passed[k].z, 0.0, nearest, size, positions, normals, farSide, meet, spot)) continue;

            // On screen, something has to stand in front of the spot. Otherwise the surface would have been seen there,
            // so it ends before it.
            float2 pixel = lensPixel(spot.at, proj, size, flipY);
            if (onScreen(pixel, size)) {
              uint2 at = uint2(pixel);
              if (normals.read(at).a < 0.5) continue;

              // Where the camera sees the same surface there, the ray lands on what was drawn.
              float4 there = positions.read(at);
              bool drawn = abs(there.w - passed[k].z) < 0.5 && abs(dot(there.xyz - spot.at, spot.normal)) < 0.02 + 0.02 * abs(spot.at.z);
              if (drawn) spot.kind = 0;
              if (!drawn && there.z < spot.at.z - 0.01 - 0.005 * abs(spot.at.z)) continue;
            }

            if (spot.kind != 0 && endsBefore(spot.at, spot.source, size, positions, normals, proj, flipY)) continue;

            nearest = meet;
            landing = spot;
            glassPixel = passed[k].xy;
            found = true;
          }

          if (found) {
            // The spot was solved for rather than marched to, so it is trusted however far it lies.
            t = nearest;
            reach = max(reach, 2.0 * t);
            glassId = 0.0;
            return 1;
          }

          // Nothing is known of what lies behind an open sheet that hid the ray from the start, so the sheet stands in.
          if (!ended || !wasHidden || seen || hiderSolid || clear) return 0;
          t = hiddenAt;
          glassId = 0.0;
          glassPixel = lensPixel(from + out * t, proj, size, flipY);
          return 1;
        };

        for (int i = 1; i <= steps; ++i) {
          float s = float(i) / float(steps);
          float step = reach * s * s;
          float3 q = from + out * step;
          float2 sp = lensPixel(q, proj, size, flipY);

          // A ray leaving the screen may have hit what it was in front of, since that surface's plane carries on past
          // the screen's edge.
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
              scene = sceneMeet > before && farSide.reaches(from + out * sceneMeet, planeId) &&
                      sceneTexel(scenePixel, size, positions, normals, edgePos, edgeNormal) &&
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

            return landsUnseen(true, 100.0 * reach);
          }

          float thickness = max(0.03 + 0.01 * abs(q.z), 1.5 * abs(q.z - lastZ));
          lastZ = q.z;

          // Another glass is hit once the ray is between its sides, or has passed its near side since the last step.
          float4 near, far;
          bool other = others && otherGlass(sp, id, size, front, back, front2, back2, near, far, kind);
          bool glass = other && q.z <= near.z && (q.z >= far.z - thickness || wasBeforeGlass);

          // A ray near a glass edge can cross its near side between two steps, so that crossing is solved for directly.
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

          // The scene is hit where the ray passes just behind it or crosses the plane it was in front of.
          bool opaque = false;
          float3 scenePos, sceneNormal;
          if (!glass && sceneTexel(sp, size, positions, normals, scenePos, sceneNormal)) {
            bool behind = q.z < scenePos.z;
            bool samePlane = havePlane && wasInFront && abs(dot(scenePos - planePos, planeNormal)) < 0.01 + 0.005 * abs(scenePos.z);

            // The far side of a solid was drawn too, so a ray that slips behind one either goes into it there or passes
            // behind it. A ray that was in front of the same solid is left to the tests against its near side.
            float4 nearSide, awaySide;
            bool solid = solidAt(sp, size, positions, farSide, nearSide, awaySide);
            bool fromFront = wasInFront && abs(planeId - nearSide.w) < 0.5;
            bool passes = solid && !fromFront && q.z < awaySide.z;

            // A long step can go from in front of a wall to under the floor before it, straight through a thin slab. The
            // ray went through when it was still in front of the solid where that first shows, and around it otherwise.
            float within = step;
            if (solid && !fromFront && behind && wasInFront) {
              float lo = before, hi = step;
              float4 entryNear = nearSide, entryAway = awaySide;
              for (int k = 0; k < 6; ++k) {
                float mid = 0.5 * (lo + hi);
                float2 mp = lensPixel(from + out * mid, proj, size, flipY);
                float4 midNear, midAway;
                if (onScreen(mp, size) && solidAt(mp, size, positions, farSide, midNear, midAway) && abs(midNear.w - nearSide.w) < 0.5) {
                  hi = mid;
                  entryNear = midNear;
                  entryAway = midAway;
                } else {
                  lo = mid;
                }
              }

              float entry = from.z + out.z * hi;
              fromFront = entry >= entryNear.z;
              passes = entry < entryAway.z;

              // The far side starts at the outline and only gets deeper from there, so a ray that is behind it at first
              // can still go in through the side of the solid before the step ends.
              for (int k = 1; k <= 12 && passes; ++k) {
                float along = mix(hi, step, float(k) / 12.0);
                float2 mp = lensPixel(from + out * along, proj, size, flipY);
                float4 midNear, midAway;
                if (!onScreen(mp, size) || !solidAt(mp, size, positions, farSide, midNear, midAway) || abs(midNear.w - nearSide.w) > 0.5) continue;

                float z = from.z + out.z * along;
                if (z < midAway.z || z > midNear.z) continue;
                passes = false;
                within = along;
                nearSide = midNear;
                awaySide = midAway;
              }
            }
            if (solid && !fromFront && !passes && (behind || abs(passedId - nearSide.w) < 0.5)) {
              float lo = before, hi = within;
              float2 hitPixel = lensPixel(from + out * within, proj, size, flipY);
              for (int k = 0; k < 8; ++k) {
                float mid = 0.5 * (lo + hi);
                float3 m = from + out * mid;
                float2 mp = lensPixel(m, proj, size, flipY);
                float4 midNear, midAway;
                if (onScreen(mp, size) && solidAt(mp, size, positions, farSide, midNear, midAway) &&
                    abs(midNear.w - nearSide.w) < 0.5 && m.z >= midAway.z) {
                  hi = mid;
                  hitPixel = mp;
                  nearSide = midNear;
                  awaySide = midAway;
                } else {
                  lo = mid;
                }
              }

              float hitZ = from.z + out.z * hi;
              // A ray only goes into a solid through a face that points toward it, never through the underside of the
              // floor it comes down on. Where both sides could take it, the nearer one does.
              uint2 hitTexel = uint2(clamp(hitPixel, float2(0.0), size - 1.0));
              bool farFaces = dot(out, farSide.normals.read(hitTexel).xyz) < 0.0;
              bool nearFaces = dot(out, normals.read(hitTexel).xyz) < 0.0;
              bool onFar = farFaces && (!nearFaces || hitZ - awaySide.z < nearSide.z - hitZ);

              // The near side of something flat, such as a wall, was met before this spot.
              if (!onFar) {
                remember(hitPixel, nearSide.w);
                if (landsUnseen(false, hi)) return 1;
              }

              landing.kind = onFar ? 1 : 0;
              landing.source = hitPixel;
              t = hi;
              glassId = 0.0;
              glassPixel = hitPixel;
              return 1;
            }

            passedId = passes ? nearSide.w : -1.0;
            opaque = behind && !passes && (solid || scenePos.z - q.z < thickness || samePlane);

            // A ray that goes out of sight behind a nearer surface, such as a post in front of a wall, can reach the wall while the
            // post hides it. When it comes back into view already behind the wall, it was in front of the wall when it went out of
            // sight, so it hit the wall somewhere behind the post. A surface no farther than the one that hid the ray, like another
            // texel of the same post, only hides it further.
            //
            // The floor behind a post is hidden the same way, but the ray comes back into view over the floor in front of the post,
            // which is nearer than the post. So a ray also lands on a surface other than the one that hid it when it was on the near
            // side of that surface's plane where it was last in sight and is on the far side now. It crossed the plane while it was
            // hidden, so it hit that surface somewhere out of sight.
            float3 n = normalize(sceneNormal);
            bool level = dot(n, hiderNormal) > 0.9 && abs(dot(scenePos - hiderPos, hiderNormal)) < 0.01 + 0.005 * abs(scenePos.z);
            bool hider = abs(nearSide.w - hiddenPrim) < 0.5 || level;
            bool farther = seenZ >= scenePos.z && scenePos.z < hiddenBy - thickness;
            bool crossed = !hider && dot(seenPos - scenePos, n) > 0.0 && dot(q - scenePos, n) < 0.0;
            if (behind && !opaque && wasHidden && !(hider && passes) && (farther || crossed)) {
              // The ray lands where that surface first shows between the last step and this one, along the edge of the
              // surface that hid it, rather than at this step. The steps grow along the march, so landing at the step
              // would cut the edge into stairs.
              float lo = before, hi = step;
              for (int k = 0; k < 6; ++k) {
                float mid = 0.5 * (lo + hi);
                float2 mp = lensPixel(from + out * mid, proj, size, flipY);
                float3 midPos, midNormal;
                bool shows = onScreen(mp, size) && sceneTexel(mp, size, positions, normals, midPos, midNormal) &&
                             abs(positions.read(uint2(mp)).w - nearSide.w) < 0.5 &&
                             abs(dot(midPos - scenePos, n)) < 0.01 + 0.005 * abs(midPos.z);
                if (shows) {
                  hi = mid;
                } else {
                  lo = mid;
                }
              }

              // The ray met that surface before this, where whatever hid it was still in the way. A solid that bends
              // away does not carry on, so a ray behind all of it went around it.
              //
              // The surfaces it passed before it was hidden may lie nearer than the one that shows now, so the first of
              // them all counts.
              glassPixel = lensPixel(from + out * hi, proj, size, flipY);
              remember(glassPixel, nearSide.w);
              if (landsUnseen(false, hi)) return 1;

              t = hi;
              glassPixel = lensPixel(from + out * hi, proj, size, flipY);
              if (carriesOn(from, out, glassPixel, nearSide.w, 0.0, hi, size, positions, normals, farSide, t, landing) || !passes) {
                glassId = 0.0;
                return 1;
              }
            }
            bool hides = behind && !opaque;
            if (hides && !wasHidden) {
              hiddenAt = step;
              hiderSolid = solid;
              hiderPos = scenePos;
              hiderNormal = n;
            }
            wasHidden = hides;
            if (wasHidden) {
              hiddenBy = scenePos.z;
              hiddenPrim = nearSide.w;
            } else {
              hiddenPrim = -1.0;
              seenZ = q.z;
              seen = true;
              seenAt = step;
              seenPos = q;
            }

            wasInFront = !behind;
            havePlane = true;
            planePos = scenePos;
            planeNormal = normalize(sceneNormal);
            planeId = nearSide.w;
            if (!behind) remember(sp, nearSide.w);
          } else if (!glass) {
            // A ray passing the edge of a surface may have hit it between the steps.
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
            hiddenPrim = -1.0;
            passedId = -1.0;

            // Nothing was drawn here, so what the ray passed before says nothing of what comes next.
            seen = false;
            clear = true;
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

            // The search ends on the outline of something else when that stood in front of the surface between the steps.
            // The ray met the surface behind it, so it is solved for like any hidden spot.
            if (!glass) {
              float landedOn = positions.read(uint2(sp)).w;
              float2 found = clamp(lensPixel(from + out * hi, proj, size, flipY), float2(0.0), size - 1.0);
              if (abs(positions.read(uint2(found)).w - landedOn) > 0.5) {
                remember(sp, landedOn);
                if (landsUnseen(false, step)) return 1;
                hi = step;
              }
            }

            t = hi;
            return glass ? 2 : 1;
          }

          before = step;
        }

        return landsUnseen(true, 100.0 * reach);
      }

      // Returns how much a thin spot of glass belongs to a solid instead of a pane. The rim of a ball is as thin as a
      // pane, and so is all of a ball that is far away, but its sides are not parallel or curve within its thickness.
      static float glassSolid(uint2 px, float3 p, float id, float thick, texture2d<float> frontNormal, texture2d<float> front,
                              texture2d<float> backNormal, float4x4 proj, float2 size)
      {
        float3 n = normalize(frontNormal.read(px).xyz);
        float turn = 0.0;
        for (int k = 0; k < 4; ++k) {
          int2 step = (k & 1) == 0 ? int2(2, 0) : int2(0, 2);
          uint2 beside = uint2(clamp(int2(px) + (k < 2 ? step : -step), int2(0), int2(size) - 1));
          if (abs(front.read(beside).w - id) > 0.5) continue;

          turn = max(turn, length(normalize(frontNormal.read(beside).xyz) - n));
        }

        float curve = turn * saturate(dot(n, towardEye(p, proj))) / (2.0 * pixelSizeAt(-p.z, proj, size.y));
        float apart = dot(n, normalize(backNormal.read(px).xyz));
        return max(smoothstep(0.15, 0.5, curve * thick), smoothstep(-0.97, -0.8, apart));
      }

      // Bends a view ray through the glass and through one more glass behind it, along with the share of light that
      // leaves each.
      static int lensUV(uint2 px, float2 size, float4x4 proj, float ior,
                        texture2d<float> front, texture2d<float> frontNormal, texture2d<float> back, texture2d<float> backNormal,
                        texture2d<float> front2, texture2d<float> frontNormal2, texture2d<float> back2, texture2d<float> backNormal2,
                        texture2d<float> positions, texture2d<float> normals, FarSide farSide, thread Landing &landing,
                        thread float3 *echoFrom, thread float3 *echoDir, thread float *echoWeight,
                        thread float2 &uv, thread float2 &glassUV, thread float3 &start, thread float3 &away, thread float &sure,
                        thread int &landed, thread float &weight, thread float &behindWeight,
                        thread float3 &glanceFrom, thread float3 &glance, thread float &glanceShare, thread bool &flipped)
      {
        float4 f = front.read(px);
        float3 p = f.xyz;
        float id = f.w;

        // A thin pane like a windshield only warps a little where it curves and never lenses like a solid. Flutes cut
        // into one face still bend the light fully, so a headlight lens spreads its bulb across the whole glass.
        float4 otherSide = back.read(px);
        float flutes = smoothstep(0.03, 0.15, fract(frontNormal.read(px).w));
        bool open = abs(otherSide.w - id) > 0.5;
        float thick = abs(otherSide.z - p.z);
        if (open || thick < 0.02 * abs(p.z)) {
          float solid = open ? 0.0 : glassSolid(px, p, id, thick, frontNormal, front, backNormal, proj, size);
          ior = 1.0 + (ior - 1.0) * mix(0.2, 1.0, max(flutes, solid));
        }

        float2 here = lensPixel(p, proj, size, false);
        float2 center = float2(px) + 0.5;

        // Flips y only on a clear win, so rounding never splits the middle of the screen.
        float upright = abs(here.y - center.y);
        float mirrored = abs(size.y - here.y - center.y);
        bool flipY = mirrored < upright - 1.0;
        flipped = flipY;
        landing.kind = 0;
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

          // an open sheet like a puddle has no far side, so the ray goes on into whatever lies under it
          bool left = layer == 0 && open;
          if (!left) {
            left = lensThrough(from, dir, id, ior, stride, front, frontNormal, back, backNormal, front2, frontNormal2, back2, backNormal2,
                               proj, size, flipY, 2, share, echoFrom + 2 * layer, echoDir + 2 * layer, echoWeight + 2 * layer);
          }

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
                             positions, normals, farSide, proj, size, flipY, t, reach, glassId, kind, glassPixel, landing);
          if (met == 0) return lensAway;

          float2 land = lensPixel(from + dir * t, proj, size, flipY);
          float2 hit = clamp(land, float2(0.5), size - 0.5);
          if (met == 1) {
            // The trust fades past the screen's edge and toward the end of the march.
            sure = landTrust(land, size) * (1.0 - smoothstep(0.8, 1.0, t / reach));
            uv = hit / size;
            return lensHit;
          }

          // The ray goes into the other glass through its near side.
          //
          // The layer that drew it is looked up at the pixel its color is read from, since a step of the march may have
          // met it in the other layer. Reading the wrong one takes the color of the glass in front of it.
          auto layerAt = [&](float2 pixel) {
            uint2 at = uint2(clamp(pixel, float2(0.0), size - 1.0));
            if (abs(front.read(at).w - glassId) < 0.5) return landGlass;
            return abs(front2.read(at).w - glassId) < 0.5 ? landBehind : landOpaque;
          };

          landed = layerAt(hit);
          if (landed == landOpaque) {
            landed = layerAt(glassPixel);
            if (landed == landOpaque) landed = kind;
            hit = clamp(glassPixel, float2(0.5), size - 0.5);
          }

          glassUV = hit / size;
          id = glassId;
          from = from + dir * t;
          if (!glassTexel(front, frontNormal, front2, frontNormal2, hit, id, size, n) &&
              !glassTexel(front, frontNormal, front2, frontNormal2, glassPixel, id, size, n)) {
            return lensAway;
          }

          if (dot(n, dir) > 0.0) n = -n;

          // The other glass also reflects some light off its outside, and more at glancing angles.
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

        bool zUp = u_zUp > 0.5;
        float mpu = u_waterColor.w;
        float3 upW = zUp ? float3(0.0, 0.0, 1.0) : float3(0.0, 1.0, 0.0);

        // Red is absorbed within a few meters while blue green carries, according to the water's own color.
        float3 absorb = (1.0 - u_waterColor.rgb) * 0.45 + float3(0.02, 0.01, 0.015);
        float3 skyAmbient = u_prefiltered_texture.sample(u_prefiltered_texture_smp, mix(upW, float3(upW.x, upW.z, -upW.y), u_zUp), level(6.0)).rgb * u_iblTint.rgb * u_iblEnabled;
        float3 scatter = u_waterColor.rgb * skyAmbient * 0.06;
        float ior = u_water.z;
        float time = u_waterWaves.x;
        WaterOcean ocean = { u_ocean0, u_ocean1, u_ocean2, u_waterOcean };

        // The shortest wave a pixel holds, with its footprint stretched along a grazing view.
        auto waveFootprint = [&](float distance, float grazing) {
          return 4.0 * pixelSizeAt(distance / mpu, u_proj, size.y) * mpu / max(grazing, 0.1);
        };

        // The summed waves and their slope in meters. The waves a pixel can't hold are left out so they don't alias.
        auto waveNormal = [&](float2 p, float distance, float grazing) {
          float2 g = waterSlope(ocean, p, time, waveFootprint(distance, grazing), u_waterWaves.w);
          return zUp ? normalize(float3(-g.x, -g.y, 1.0)) : normalize(float3(-g.x, 1.0, -g.y));
        };

        // The waves that were left out still tilt the light, so far water turns rougher instead of turning into a
        // mirror.
        auto waveRoughness = [&](float distance, float grazing) {
          float alpha = max(u_water.w, 0.02);
          alpha *= alpha;
          return sqrt(sqrt(alpha * alpha + 2.0 * waterSlopeVariance(ocean, waveFootprint(distance, grazing), u_waterWaves.w)));
        };
        auto environment = [&](float3 r, float rough) {
          return u_prefiltered_texture.sample(u_prefiltered_texture_smp, mix(r, float3(r.x, r.z, -r.y), u_zUp), level(rough * 5.0)).rgb * u_iblTint.rgb * u_iblEnabled;
        };

        // Returns what a ray under the water sees of a color that lies `far` along it. The water dims it on the way, and
        // a ray that comes to the surface first sees the sky through snell's window. `path` is how far the ray went.
        auto throughWater = [&](float3 start, float3 toward, float far, float3 color, thread float &path) {
          float rise = dot(toward, upW);
          float surfaceAt = abs(rise) > 1e-6 ? (u_water.x - dot(start, upW)) / rise : -1.0;
          float3 at = start + toward * surfaceAt;
          float2 across = zUp ? at.xy : at.xz;
          float2 along = float2(dot(across, u_waterTurn.xy), across.y * u_waterTurn.x - across.x * u_waterTurn.y);
          bool inside = all(along >= u_waterBounds.xy) && all(along <= u_waterBounds.zw);

          path = min(far, 1e6);
          if (surfaceAt > 0.0 && surfaceAt < far && inside) {
            path = surfaceAt;
            float3 N = waveNormal(across * mpu, surfaceAt * mpu, abs(rise));
            float3 out = refract(toward, -N, ior);
            color = dot(out, out) > 1e-6 ? environment(out, waveRoughness(surfaceAt * mpu, abs(rise))) : scatter * 4.0;
          }

          float3 T = exp(-absorb * path * mpu);
          return color * T + scatter * (1.0 - T);
        };

        // What lies behind the nearest glass is composited on its own, so here the nearest glass adds only its own
        // surface and tint.
        float4 nearest = u_glassFront_texture.read(px);
        bool lens = u_glass.z > 0.5 && nearest.w > 0.5;

        // How the nearest glass looks. Its far side holds its index of refraction and whether it is a thin sheet or reflects
        // nothing, and its near side its roughness. See `GlassViewShader`.
        float glassIor = u_transparency.y, glassRough = 0.0, glassReflects = 1.0;
        bool glassThin = false;
        if (lens) {
          glassRough = saturate((floor(u_glassFrontNormal_texture.read(px).w) - 1.0) / 31.0);
          if (abs(u_glassBack_texture.read(px).w - nearest.w) < 0.5) {
            float code = u_glassBackNormal_texture.read(px).w;
            glassIor = max(fmod(code, 4.0), 1.0);
            glassThin = fmod(code, 8.0) >= 4.0;
            glassReflects = code < 8.0 ? 1.0 : 0.0;
          }
        }
        if (lens) {
          acc = max(acc - u_bColor_texture.read(px), float4(0.0));
          refl = max(refl - u_bReflect_texture.read(px), float4(0.0));
          tr = max(tr - u_bTransmit_texture.read(px), float4(0.0));
        }
        if (!(acc.a <= 1e-6 && tr.a <= 1e-6 && dot(tr.rgb, float3(1.0)) <= 1e-6 && dot(refl.rgb, float3(1.0)) <= 1e-6)) {
          float2 uv = (gl_FragCoord.xy + float2(off.x, -off.y) / max(off.w, 1e-6) * max(off.z, 0.0) * size.y) / size;
          float3 background = u_final_texture.sample(u_final_texture_smp, clamp(uv, float2(0.0), float2(1.0)), level(0.0)).rgb;

          int lightCount = int(min(u_pointLightCount, 256.0));
          bool lensFlipped = false;
          bool lensBehind = false;

          // Returns the color drawn at a spot, blended only between pixels of the surface it lies on, so a ray that lands
          // right beside a post never picks up the post's edge.
          auto drawnColor = [&](float2 at) {
            float2 spot = clamp(at, float2(0.0), float2(1.0)) * size;
            uint2 last = uint2(size) - 1;
            float prim = u_position_texture.read(min(uint2(spot), last)).w;
            float2 corner = floor(spot - 0.5);
            float2 part = spot - 0.5 - corner;

            float3 sum = float3(0.0);
            float total = 0.0;
            for (int k = 0; k < 4; ++k) {
              float2 step = float2(float(k & 1), float(k >> 1));
              uint2 beside = min(uint2(max(corner + step, float2(0.0))), last);
              if (abs(u_position_texture.read(beside).w - prim) > 0.5) continue;

              float2 share = mix(1.0 - part, part, step);
              sum += u_final_texture.read(beside).rgb * share.x * share.y;
              total += share.x * share.y;
            }
            return sum / max(total, 1e-4);
          };

          // Rough glass scatters a ray at both of its faces, so it sees a patch of what it lands on that grows with how far
          // away that is.
          float scatter = glassThin ? 0.0 : 3.0 * (glassIor - 1.0) * glassRough * glassRough;
          auto frosted = [&](float2 at, float away, float depth, float3 sharp) {
            float radius = min(scatter * away / max(pixelSizeAt(depth, u_proj, size.y), 1e-6), 0.15 * size.y);
            if (radius < 1.0) return sharp;

            float3 sum = sharp;
            float count = 1.0;
            for (int k = 0; k < 16; ++k) {
              float turn = 2.399963 * float(k) + 6.2831853 * noise;
              float2 spot = at + float2(cos(turn), sin(turn)) * radius * sqrt((float(k) + noise) / 16.0) / size;
              if (any(spot < 0.0) || any(spot > 1.0)) continue;

              // what stands in front of the glass is not seen through it
              if (u_position_texture.read(min(uint2(spot * size), uint2(size) - 1)).z > nearest.z) continue;
              sum += u_final_texture.sample(u_final_texture_smp, spot, level(0.0)).rgb;
              count += 1.0;
            }
            return sum / count;
          };

          // Returns the room's light on a surface that faces along an eye space normal.
          auto roomLight = [&](float3 eye, float3 eyeNormal) {
            float3 worldPos = (u_waterInvView * float4(eye, 1.0)).xyz;
            float3 worldNormal = normalize((u_waterInvView * float4(eyeNormal, 0.0)).xyz);
            float3 skyward = mix(worldNormal, float3(worldNormal.x, worldNormal.z, -worldNormal.y), u_zUp);

            float3 dome = u_irradiance_texture.sample(u_irradiance_texture_smp, skyward, level(0.0)).rgb * u_iblTint.rgb * u_iblEnabled;
            dome *= skyVisibility(worldPos, worldNormal, noise, u_skyMap, u_skyViews, _u);
            return probeVolumeIrradiance(worldPos, worldNormal, dome, u_probe_volume, _u);
          };

          // Returns the sun's light there, with its shadow and the water it came through.
          auto sunLight = [&](float3 eye, float3 eyeNormal) {
            float3 worldPos = (u_waterInvView * float4(eye, 1.0)).xyz;
            float3 worldNormal = normalize((u_waterInvView * float4(eyeNormal, 0.0)).xyz);
            float3 L = normalize(u_sunDirection.xyz);
            float facing = saturate(dot(worldNormal, L));
            if (facing <= 0.0 || all(u_sunIrradiance.rgb <= 0.0)) return float3(0.0);

            float3 lifted = eye + eyeNormal * (0.01 + 0.002 * abs(eye.z));
            float sun = facing * sunVisibility(lifted, 0, u_shadow_atlas, u_shadow_data, u_shadow_pagetable, _u);
            if (sun <= 0.0) return float3(0.0);

            float shortest = 4.0 * pixelSizeAt(-eye.z, u_proj, size.y) * u_waterColor.w;
            return u_sunIrradiance.rgb * (sun / 3.14159265 * underWater(ocean, worldPos, -L, shortest, -1.0, _u));
          };

          // Returns the light on a surface that the camera never saw. It is lit here from its own color, the room's light
          // along its normal and the sun. The far side of a solid was drawn with its own color, while a floor or a wall
          // that carries on takes the color it had where it was last in sight.
          FarSide farSide = { u_backPosition_texture, u_backNormal_texture, u_primBoxes, u_waterInvView };
          auto hiddenLight = [&](Landing landing) {
            uint2 at = uint2(clamp(landing.source, float2(0.0), size - 1.0));
            float3 eye = landing.at;
            float3 eyeNormal = landing.normal;
            float4 albedo, material;
            if (landing.kind == 1) {
              eye = u_backPosition_texture.read(at).xyz;
              eyeNormal = normalize(u_backNormal_texture.read(at).xyz);
              albedo = u_backDiffuse_texture.read(at);
              material = u_backMaterial_texture.read(at);
            } else {
              // A patch of the surface is averaged, so its grain does not smear into streaks. What the patch shows past
              // this same light, such as the glow of the lamps around it, is taken along.
              float prim = u_position_texture.read(at).w;
              float count = 0.0;
              float shownSum = 0.0;
              float knownSum = 0.0;
              float3 extra = float3(60000.0);
              float3 around = roomLight(u_position_texture.read(at).xyz, eyeNormal);
              albedo = float4(0.0);
              material = u_material_texture.read(at);
              for (int k = 0; k < 8; ++k) {
                float turn = 2.399963 * float(k);
                float2 spot = landing.source + float2(cos(turn), sin(turn)) * 0.02 * size.y * sqrt((float(k) + 0.5) / 8.0);
                uint2 beside = uint2(clamp(spot, float2(0.0), size - 1.0));
                if (abs(u_position_texture.read(beside).w - prim) > 0.5) continue;

                float4 diffuse = u_diffuse_texture.read(beside);
                float3 known = diffuse.rgb * (1.0 - saturate(material.g)) * (around + sunLight(u_position_texture.read(beside).xyz, eyeNormal));
                float3 shown = u_final_texture.read(beside).rgb;
                extra = min(extra, shown - known);
                shownSum += dot(shown, float3(0.2126, 0.7152, 0.0722));
                knownSum += dot(known, float3(0.2126, 0.7152, 0.0722));
                albedo += diffuse;
                count += 1.0;
              }
              albedo = count > 0.0 ? albedo / count : u_diffuse_texture.read(at);
              extra = count > 0.0 ? max(extra, float3(0.0)) : float3(0.0);

              // Where the patch shows darker than this light, the surface is shaded by what stands around it, and that
              // shade carries on with it.
              float shade = clamp(shownSum / max(knownSum, 1e-6), 0.5, 1.0);
              return albedo.rgb * (1.0 - saturate(material.g)) * (roomLight(eye, eyeNormal) + sunLight(eye, eyeNormal)) * shade + extra;
            }

            float3 light = roomLight(eye, eyeNormal) + sunLight(eye, eyeNormal);
            return albedo.rgb * (1.0 - saturate(material.g)) * light + float3(material.b, material.a, albedo.a);
          };

          // Returns what a ray sees off the screen: a light it hits, the glass probe or the environment.
          float probeLandedAt = 0.0;
          float probeWidth = 0.0;
          auto lensBeyond = [&](float3 start, float3 away, bool environment, bool lights, thread float3 &color) {
            bool beyond = lensProbe(start, away, u_waterInvView, int(u_probeGridMax.w), u_probe_sphere, u_probe_sphere_smp,
                                    u_probe_info, u_probeGridMin.xyz, u_probeGridMax.xyz, scatter, color, probeLandedAt, probeWidth);

            // A ray that leaves toward a textured dome reads its full image, since the probe is a coarse capture.
            if (environment && probeLandedAt <= 0.0 && u_domeEnabled > 0.0) beyond = false;
            if (!beyond && environment) {
              beyond = true;
              color = lensEnvironment(away, u_waterInvView, u_zUp, u_prefiltered_texture, u_prefiltered_texture_smp) *
                      u_iblTint.rgb * u_iblEnabled;

              // A textured dome is read from its full size image, since its cube is too coarse for a lens.
              if (u_domeEnabled > 0.0) {
                float3 dw = normalize((u_waterInvView * float4(away, 0.0)).xyz);
                float3 dd = normalize(float3x3(u_domeFromWorld[0].xyz, u_domeFromWorld[1].xyz, u_domeFromWorld[2].xyz) * dw);
                float2 duv = float2((atan2(dd.z, dd.x) + 1.5707963) / 6.2831853, acos(clamp(dd.y, -1.0, 1.0)) / 3.1415927);
                float3 dome = textureLod(u_domeMap, float2(fract(duv.x), duv.y), 0.0).rgb * u_domeColor.rgb;
                color = mix(color, dome * u_iblEnabled, u_domeEnabled);
              }

              // A dome hidden from refraction leaves nothing for a ray through glass to find.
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

          // Returns what the view ray sees through the glass, with the share of light leaving along it in w.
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
            Landing landing;

            int result = lensUV(px, size, u_proj, glassThin ? 1.0001 : glassIor, u_glassFront_texture, u_glassFrontNormal_texture,
                                u_glassBack_texture, u_glassBackNormal_texture, u_glassBehindFront_texture, u_glassBehindFrontNormal_texture,
                                u_glassBehindBack_texture, u_glassBehindBackNormal_texture, u_position_texture, u_normal_texture,
                                farSide, landing, echoFrom, echoDir, echoWeight, traced, glassUV, start, away, sure, landed, weight, behindWeight,
                                glanceFrom, glance, glanceShare, flipped);
            lensFlipped = flipped;
            lensBehind = landed != landOpaque;

            // The thin rim the trace misses looks straight through, matching what lies past the edge.
            float2 at = result == lensNone ? gl_FragCoord.xy / size : (result == lensHit ? traced : uv);
            float3 seen = drawnColor(at);

            // A lamp behind its lens stands in front of the reflector the ray lands on.
            float landedAt = 0.0;
            float seenAt = 1e30;
            if (result == lensHit) {
              float3 lit = float3(-1.0);
              float lightAt;
              float2 positionSize = float2(u_position_texture.get_width(), u_position_texture.get_height());
              uint2 landedPixel = uint2(clamp(at * positionSize, float2(0.0), positionSize - 1.0));
              float3 landedEye = u_position_texture.read(landedPixel).xyz;
              if (landing.kind == 1) landedEye = u_backPosition_texture.read(uint2(landing.source)).xyz;
              if (landing.kind == 2) landedEye = landing.at;
              if (landing.kind != 0) seen = hiddenLight(landing);

              landedAt = length(landedEye - start);
              seenAt = landedAt;
              if (lensLight(start, away, u_waterInvView, lightCount, u_pointLightData, lit, lightAt) && lightAt < length(landedEye - start)) {
                seen = lit;
              } else if (landing.kind == 0) {
                // A coated metal keeps its base roughness in the coat code. Flaked paint scatters too much to mirror
                // the lamp.
                seen = frosted(at, landedAt, -landedEye.z, seen);
                float4 specularSample = u_specular_texture.read(landedPixel);
                float coatCode = floor(specularSample.a * 255.0 + 0.5);
                float2 material = u_material_texture.read(landedPixel).rg;
                if (coatCode >= 8.0 && coatCode < 243.0) material.r = coatCode >= 128.0 ? 1.0 : saturate(max((coatCode - 16.0) / 104.0, 0.045));

                // The scene was shaded for the straight view, so a lens that bends the ray makes a reflector mirror the
                // lamp somewhere else.
                float3 mirror = lensMirror(away, landedEye, u_normal_texture.read(landedPixel).xyz, material,
                                           u_diffuse_texture.read(landedPixel).rgb, specularSample.rgb,
                                           u_waterInvView, lightCount, u_pointLightData);
                seen = max(seen, mirror);
              }

              // The camera only sees the front of things, so a ray that weaves between them can be matched to the wrong
              // one. The probe looks out from the glass itself, so where the two disagree on how far the ray went, the
              // probe is right. Where they agree the camera's color stays, since the probe knows nothing of the shade
              // and the light that glass throws. It does not follow what moves, and those meshes have no box.
              float3 around;
              if (seen.x != lit.x && farSide.knows(u_position_texture.read(landedPixel).w) &&
                  lensBeyond(start, away, false, false, around) && probeLandedAt > 0.0) {
                // The two are compared by how far the probe's spot stands off the surface the camera landed on. Along the
                // ray, one that skims a floor would be far off for the smallest error in height.
                float3 facing = landing.kind == 2 ? landing.normal : u_normal_texture.read(landedPixel).xyz;
                float off = abs(probeLandedAt - landedAt) * (landing.kind == 1 ? 1.0 : abs(dot(away, normalize(facing))));
                float apart = off / max(landedAt, 2.0 * probeWidth);
                float wrong = max(smoothstep(0.05, 0.15, apart), smoothstep(0.02, 0.1, scatter));
                seen = mix(seen, around, wrong);
                seenAt = mix(landedAt, probeLandedAt, wrong);
              }
            }

            // Off the screen, the ray reads the glass probe or the environment.
            if (result != lensNone && sure < 1.0) {
              float3 beyondColor = float3(0.0);
              if (lensBeyond(start, away, result == lensAway, true, beyondColor)) seen = mix(beyondColor, seen, sure);
            }

            // Under water, the way from the glass to where the ray ends is water too. A ray that never lands goes on
            // through open water, like the view beside the glass.
            if (u_water.y > 0.5 && result != lensNone) {
              float3 startWorld = (u_waterInvView * float4(start, 1.0)).xyz;
              float3 awayWorld = normalize((u_waterInvView * float4(away, 0.0)).xyz);
              if (dot(startWorld, upW) < u_water.x) {
                float path;
                seen = throughWater(startWorld, awayWorld, seenAt, seen, path);
              }
            }

            // What the other glass reflects toward this ray, read off screen when it is not on screen.
            float3 mirrored = float3(0.0);
            if (landed != landOpaque && glanceShare > 0.0) {
              float gt, greach, gid;
              int gkind = landOpaque;
              float2 gpixel;
              float gsure = 0.0;
              Landing glanding;

              int gmet = lensLand(glanceFrom, glance, 0.0, false, 64, u_glassFront_texture, u_glassBack_texture,
                                  u_glassBehindFront_texture, u_glassBehindBack_texture,
                                  u_glassFrontNormal_texture, u_glassBehindFrontNormal_texture,
                                  u_position_texture, u_normal_texture, farSide, u_proj, size, flipped, gt, greach, gid, gkind, gpixel, glanding);
              if (gmet == 1) {
                float2 gland = lensPixel(glanceFrom + glance * gt, u_proj, size, flipped);
                float2 ghit = clamp(gland, float2(0.5), size - 0.5);
                gsure = landTrust(gland, size) * (1.0 - smoothstep(0.8, 1.0, gt / greach));
                mirrored = glanding.kind != 0 ? hiddenLight(glanding) : u_final_texture.sample(u_final_texture_smp, ghit / size, level(0.0)).rgb;
              }

              if (gsure < 1.0) {
                float3 gbeyond = float3(0.0);
                lensBeyond(glanceFrom, glance, true, true, gbeyond);
                mirrored = mix(gbeyond, mirrored, gsure);
              }
            }

            // Another glass the ray passed through adds its own surface and tint.
            if (landed != landOpaque) {
              float4 qAcc = u_bColor_texture.sample(u_bColor_texture_smp, glassUV, level(0.0));
              float4 qRefl = u_bReflect_texture.sample(u_bReflect_texture_smp, glassUV, level(0.0));
              float4 qTr = u_bTransmit_texture.sample(u_bTransmit_texture_smp, glassUV, level(0.0));
              if (landed == landGlass) {
                qAcc = max(u_tColor_texture.sample(u_tColor_texture_smp, glassUV, level(0.0)) - qAcc, float4(0.0));
                qRefl = max(u_tReflect_texture.sample(u_tReflect_texture_smp, glassUV, level(0.0)) - qRefl, float4(0.0));
                qTr = max(u_tTransmit_texture.sample(u_tTransmit_texture_smp, glassUV, level(0.0)) - qTr, float4(0.0));
              }

              // Light that reflected inside the other glass leaves it somewhere else, so it is read off screen.
              seen *= behindWeight;
              for (int k = 2; k < 4; ++k) {
                float3 beyondColor = float3(0.0);
                if (echoWeight[k] > 0.0 && lensBeyond(echoFrom[k], echoDir[k], true, true, beyondColor)) {
                  seen += beyondColor * echoWeight[k];
                }
              }

              // Light reflecting off the outside of the other glass never gets into it.
              float into = glanceShare > 0.0 ? 1.0 - glanceShare : 1.0;
              float3 outside = glanceShare > 0.0 ? mirrored * glanceShare : qRefl.rgb;
              seen = qAcc.rgb / max(qAcc.a, 1e-6) * (1.0 - exp(-qTr.a)) + outside + seen * exp(-qTr.rgb) * into;
            }

            return float4(seen, weight);
          };

          if (lens) {
            // Two reflections inside the glass are read off screen, and a light only shows when no other glass blocks
            // it.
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

          // Glass turns into a mirror at grazing views, which carries the traced image out to the silhouette.
          float grazing = 1.0;
          if (u_glass.z > 0.5) {
            float4 fn = u_glassFrontNormal_texture.read(px);
            if (fn.w > 0.5) {
              float3 vd = normalize(u_glassFront_texture.read(px).xyz);
              float c = saturate(dot(-vd, normalize(fn.xyz)));
              float f0 = (glassIor - 1.0) / (glassIor + 1.0);
              f0 *= f0;
              grazing = 1.0 - (f0 + (1.0 - f0) * pow(1.0 - c, 5.0));
            }
          }
          float3 passes = exp(-tr.rgb) * grazing;
          float3 through = background * passes;
          color = surface + through;
          if (lens && glassReflects > 0.5) {
            uint2 farPixel = uint2(0);
            float farShare = 0.0;
            float missing = 0.0;
            float3 mirrorFrom = float3(0.0);
            float3 mirrorToward = float3(0.0, 0.0, -1.0);
            float clear = 1.0 - smoothstep(0.1, 0.4, glassRough);
            color += clear * glassReflection(px, size, u_proj, glassIor, noise, u_glassFront_texture, u_glassFrontNormal_texture,
                                     u_position_texture, u_normal_texture, farSide, farPixel, farShare,
                                     mirrorFrom, mirrorToward, missing,
                                     u_final_texture, u_final_texture_smp,
                                     u_waterInvView, u_zUp, u_iblTint.rgb * u_iblEnabled,
                                     u_prefiltered_texture, u_prefiltered_texture_smp);

            // Off the screen the glass mirrors what its probe saw, so a wall beside it hides the sky. Under water it keeps
            // mirroring the open water, since the probe knows nothing of the shade the glass throws on the floor.
            bool sunken = u_water.y > 0.5 && dot((u_waterInvView * float4(mirrorFrom, 1.0)).xyz, upW) < u_water.x;
            float3 around;
            if (missing > 0.0 && !sunken && lensBeyond(mirrorFrom, mirrorToward, false, false, around)) {
              float3 sky = lensEnvironment(mirrorToward, u_waterInvView, u_zUp, u_prefiltered_texture, u_prefiltered_texture_smp) *
                           u_iblTint.rgb * u_iblEnabled;
              color += clear * (around - sky) * missing;
            }

            if (farShare > 0.0) {
              Landing mirroredFar;
              mirroredFar.kind = 1;
              mirroredFar.source = float2(farPixel) + 0.5;
              color += hiddenLight(mirroredFar) * farShare * clear;
            }
          }

          // The fog between the eye and the nearest glass lies over the glass's own light and reflections.
          float glassDepth = lens ? -nearest.z : tz.y / max(tz.x, 1e-6);
          color = fogInFront(color, through, passes,
                             volumeFog(gl_FragCoord.xy, glassDepth, u_volumeIntegrated_texture, u_volumeIntegrated_texture_smp, _u));
          float share = dot(surface, float3(0.2126, 0.7152, 0.0722)) / max(dot(color, float3(0.2126, 0.7152, 0.0722)), 1e-6);

          // A closed glass focuses what lies behind it close to itself, so the lens focuses on the glass.
          surfaceOut = float4(tz.x / max(tz.y, 1e-6), lens ? 1.0 : saturate(max(share, coverage)), 0.0, 1.0);
        }

        // The water plane. A ray is tested against the sheet with waves, and the result combines a screen space
        // reflection, refraction with depth absorption, and the view from below.
        if (u_water.y > 0.5) {
          float2 baseUV = gl_FragCoord.xy / size;
          float4 gpos = u_position_texture.read(px);
          bool opaque = u_normal_texture.read(px).a >= 0.5;
          // The ray starts on the camera plane under the pixel, which is the eye itself for perspective.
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

          if (!under && inside && t > 0.0 && t < dOpaque) {
            float3 N = waveNormal(hp * mpu, t * mpu, abs(dirH));
            float3 V = -dirW;
            float NoV = saturate(dot(N, V));
            float f0 = pow((ior - 1.0) / (ior + 1.0), 2.0);
            float F = f0 + (1.0 - f0) * pow(1.0 - NoV, 5.0);

            // What's under the surface, bent by its slope and dimmed by the depth it's seen through.
            float thickness = opaque ? (dOpaque - t) * mpu : 60.0;
            float2 tilt = (zUp ? N.xy : N.xz) * 0.04 * saturate(thickness * 0.5);
            float3 below = u_final_texture.sample(u_final_texture_smp, clamp(baseUV + tilt, float2(0.0), float2(1.0)), level(0.0)).rgb;
            float3 T = exp(-absorb * thickness);
            float3 refracted = below * T + scatter * (1.0 - T);

            // The reflection is marched against the scene in screen space before falling back to the sky.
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

            // The glint of the sun or moon off the waves, widened by the size of its disk.
            float3 L = normalize(u_sunDirection.xyz);
            float3 H = normalize(V + L);
            float a2 = pow(max(rough * rough, 0.002) + 0.5 * tan(u_sunDirection.w), 2.0);
            float NoH = saturate(dot(N, H)), NoL = saturate(dot(N, L));
            float D = a2 / (3.14159265 * pow(NoH * NoH * (a2 - 1.0) + 1.0, 2.0));

            // The waves that send the light to the eye are tilted halfway toward it, so far water isn't a mirror for a
            // high moon.
            float Fh = f0 + (1.0 - f0) * pow(1.0 - saturate(dot(V, H)), 5.0);

            // The waves in front hide part of the waves behind them, and most of them on far water.
            float hidden = NoL * sqrt(NoV * NoV * (1.0 - a2) + a2) + NoV * sqrt(NoL * NoL * (1.0 - a2) + a2);
            float3 glint = u_sunIrradiance.rgb * NoL * Fh * D * 0.5 / max(hidden, 0.02);

            // Land and everything on it shadows the glint, and four taps around the pixel soften its edge.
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

            // The surface fades in over the first 25 cm of depth, since a hard waterline stairsteps once it's upscaled.
            float shore = opaque ? saturate(thickness * abs(dirH) * 4.0) : 1.0;
            float3 passes = (1.0 - shore) + T * (1.0 - F) * shore;
            float3 through = color * (1.0 - shore) + below * T * (1.0 - F) * shore;
            color = mix(color, mix(refracted, reflection, F) + glint, shore);

            // The fog between the eye and the water lies over its reflection and the light it scatters.
            float waterDepth = -(u_waterView * float4(hitW, 1.0)).z;
            color = fogInFront(color, through, passes,
                               volumeFog(gl_FragCoord.xy, waterDepth, u_volumeIntegrated_texture, u_volumeIntegrated_texture_smp, _u));
            surfaceOut = float4(1.0 / max(t, 1e-2), 1.0, 0.0, 1.0);
          } else if (under) {
            // Under water, everything is seen through the water, and the surface is seen from below through snell's
            // window. The water in front of a glass ends at the glass, and the ray through it was already dimmed by the
            // water behind.
            float path;
            color = throughWater(camW, dirW, lens ? length(nearest.xyz - startEye) : dOpaque, color, path);
            surfaceOut = float4(1.0 / max(path, 1e-2), 1.0, 0.0, 1.0);
          }
        }
        o_tResolved_texture = float4(min(color, float3(60000.0)), 1.0);
        o_tSurface_texture = surfaceOut;
      }
      """#
  }
}
