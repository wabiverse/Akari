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
  /// A short shadow ray through the depth on screen, for the last touch where a surface meets another that the shadow
  /// maps are too coarse to hold. Needs the camera helpers.
  static let contactShadowMSL = #"""
    // Whether what the normal buffer says of a pixel is a strand of hair.
    bool isStrand(float code)
    {
      return abs(fract(code) - 0.875) < 0.06;
    }

    // How far a light got into hair before a strand stopped it, or 0 for anything else. Every strand lets some light on
    // to the next, so the light fades over a few millimeters instead of ending at the first one. Light from behind would
    // have to come through what the hair lies on, so none of it gets in.
    float throughHair(float code, float facing, float noise, float unitsPerMeter)
    {
      float depth = isStrand(code) ? -0.004 * log(max(1.0 - noise, 0.02)) * unitsPerMeter : 0.0;
      return depth * smoothstep(0.0, 0.4, facing);
    }

    // Returns how far away a depth looks through an ordinary lens, since a long lens brings it closer.
    float apparentDistance(float depth, float4x4 proj)
    {
      float zoom = 2.4142 / max(abs(proj[1][1]), 1e-6);
      return isOrthographic(proj) ? zoom : abs(depth) * min(zoom, 1.0);
    }

    // Returns the screen space contact shadow toward a light, which is 0 when something on screen blocks it.
    float contactShadow(float3 posEye, float3 normalEye, float3 lightEye, float rayLength, int steps, float spread,
                        float noise, texture2d<float> positionTex, texture2d<float> normalTex, constant Uniforms& u)
    {
      // Small things seen up close need a smaller ray, or it takes them to be deeper than they are.
      float metre = min(max(u.u_viewGrid.y, 1e-6), 0.4 * apparentDistance(posEye.z, u.u_proj));
      rayLength = min(rayLength, 0.25 * metre);
      float2 size = float2(positionTex.get_width(), positionTex.get_height());
      float bias = 0.002 * apparentDistance(posEye.z, u.u_proj);
      float3 start = posEye + normalEye * bias;
      float stride = rayLength / float(steps);

      // The screen only shows the front of things. A ray far behind one has passed it, so only a ray that went in
      // through the front since the last step is blocked. The shadow maps see everything else.
      float thickness = max(0.03 * metre, abs(lightEye.z) * stride + 2.0 * bias);

      float occlusion = 0.0;
      for (int i = 1; i <= steps; ++i) {
        float along = stride * (float(i) - noise);
        float3 p = start + lightEye * along;
        float4 clip = u.u_proj * float4(p, 1.0);
        if (clip.w <= 0.0) break;
        float2 uv = clip.xy / clip.w * 0.5 + 0.5;
        if (any(uv < float2(0.0)) || any(uv >= float2(1.0))) break;
        uint2 pixel = uint2(uv * size);
        // A cutout is thin strands or leaves, which are no solid thing to run into. The shadow maps hold those.
        float kind = normalTex.read(pixel).a;
        if (kind < 0.5 || fract(kind) > 0.5) continue;
        float depthGap = positionTex.read(pixel).z - p.z;

        // A blocker deeper inside the light's cone covers more of the light.
        float cone = max(spread * along, bias);
        if (depthGap > bias && depthGap < thickness) occlusion = max(occlusion, saturate((depthGap - bias) / cone));
      }
      return 1.0 - occlusion;
    }
    """#

  /// The same helpers for the GL backend.
  static let contactShadowGLSL = #"""
    float apparentDistance(float depth, mat4 proj)
    {
      float zoom = 2.4142 / max(abs(proj[1][1]), 1e-6);
      return isOrthographic(proj) ? zoom : abs(depth) * min(zoom, 1.0);
    }

    float contactShadow(vec3 posEye, vec3 normalEye, vec3 lightEye, float rayLength, int steps, float spread, float noise)
    {
      float metre = min(max(u_viewGrid.y, 1e-6), 0.4 * apparentDistance(posEye.z, u_proj));
      rayLength = min(rayLength, 0.25 * metre);
      ivec2 size = textureSize(u_position_texture, 0);
      float bias = 0.002 * apparentDistance(posEye.z, u_proj);
      vec3 start = posEye + normalEye * bias;
      float stride = rayLength / float(steps);
      float thickness = max(0.03 * metre, abs(lightEye.z) * stride + 2.0 * bias);

      float occlusion = 0.0;
      for (int i = 1; i <= steps; ++i) {
        float along = stride * (float(i) - noise);
        vec3 p = start + lightEye * along;
        vec4 clip = u_proj * vec4(p, 1.0);
        if (clip.w <= 0.0) break;
        vec2 uv = clip.xy / clip.w * 0.5 + 0.5;
        if (any(lessThan(uv, vec2(0.0))) || any(greaterThanEqual(uv, vec2(1.0)))) break;
        ivec2 pixel = ivec2(uv * vec2(size));
        float kind = texelFetch(u_normal_texture, pixel, 0).a;
        if (kind < 0.5 || fract(kind) > 0.5) continue;
        float depthGap = texelFetch(u_position_texture, pixel, 0).z - p.z;

        float cone = max(spread * along, bias);
        if (depthGap > bias && depthGap < thickness) occlusion = max(occlusion, clamp((depthGap - bias) / cone, 0.0, 1.0));
      }
      return 1.0 - occlusion;
    }
    """#
}
