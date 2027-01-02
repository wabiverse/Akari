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
  /// The shader drawn by the `upscale sanitize` pass.
  struct UpscaleSanitizeShader: FullscreenShader
  {
    let name = "upscale-sanitize"

    var uniforms: [Declaration]
    {
      Sampler(ColorBuffer.final)
      Sampler(GBuffer.position)
      Sampler(GBuffer.normal)
      Sampler(GBuffer.velocity)
      Sampler(TransparentResolvedBuffer.tSurface)
      Uniforms.view
      Uniforms.invProj
      Uniforms.prevViewProj
      Uniforms.currViewProj
      Uniforms.viewGrid
    }

    let fragmentGLSL = #"""
      \#(ShaderLibrary.cameraGLSL)
      void main()
      {
        ivec2 p = ivec2(gl_FragCoord.xy);
        o_upscaleColor_texture = texelFetch(u_final_texture, p, 0);
        vec2 motion = texelFetch(u_velocity_texture, p, 0).xy;
        if (texelFetch(u_normal_texture, p, 0).a < 0.5) {
          vec3 posEye = eyeRay(gl_FragCoord.xy / vec2(textureSize(u_final_texture, 0)) * 2.0 - 1.0, u_invProj) * 1e7;
          vec4 world = inverse(u_view) * vec4(posEye, 1.0);
          vec4 prevClip = u_prevViewProj * world;
          vec4 currClip = u_currViewProj * world;
          motion = prevClip.w > 0.0 ? (prevClip.xy / prevClip.w - currClip.xy / currClip.w) * 0.5 : vec2(0.0);
        }

        // An edge moves with whatever is nearest beside it, or it breaks up into steps as it passes over what is behind.
        float nearest = texelFetch(u_normal_texture, p, 0).a < 0.5 ? -1e9 : texelFetch(u_position_texture, p, 0).z;
        for (int y = -1; y <= 1; ++y) {
          for (int x = -1; x <= 1; ++x) {
            ivec2 beside = p + ivec2(x, y);
            if (any(lessThan(beside, ivec2(0))) || any(greaterThanEqual(beside, textureSize(u_final_texture, 0)))) continue;
            if (texelFetch(u_normal_texture, beside, 0).a < 0.5) continue;
            float z = texelFetch(u_position_texture, beside, 0).z;
            if (z <= nearest) continue;
            nearest = z;
            motion = texelFetch(u_velocity_texture, beside, 0).xy;
          }
        }
        bool finite = !any(isnan(motion)) && !any(isinf(motion));
        motion = finite ? clamp(motion, -2.0, 2.0) : vec2(0.0);
        o_upscaleVelocity_texture = vec4(motion, 0.0, 0.0);

        // What glass bends and reflects moves apart from the glass, so once it moves its old frames would trail behind.
        float glass = clamp(texelFetch(u_tSurface_texture, p, 0).g, 0.0, 1.0);
        float moves = clamp(length(motion * vec2(textureSize(u_final_texture, 0))), 0.0, 1.0);
        o_upscaleReactive_texture = vec4(0.8 * glass * moves);
      }
      """#

    let fragmentMSL = #"""
      \#(ShaderLibrary.cameraMSL)
      \#(ShaderLibrary.grainMSL)
      \#(ShaderLibrary.strandMSL)
      \#(ShaderLibrary.movingHairMSL)
      //@main
      {
        // The neural pass in metalfx fails on nan or inf, so it only ever sees finite, bounded color.
        float4 c = u_final_texture.read(uint2(gl_FragCoord.xy));
        o_upscaleColor_texture = float4(select(float3(0.0), clamp(c.rgb, float3(0.0), float3(65000.0)), isfinite(c.rgb)), 1.0);

        // The sky has no geometry to give it motion, so metalfx would hold it still under a turning camera.
        uint2 p = uint2(gl_FragCoord.xy);
        float2 size = float2(u_final_texture.get_width(), u_final_texture.get_height());
        float2 motion = u_velocity_texture.read(p).xy;
        float kind = u_normal_texture.read(p).a;
        if (kind < 0.5) {
          float3 posEye = eyeRay(gl_FragCoord.xy / size * 2.0 - 1.0, u_invProj) * 1e7;
          float3x3 invView = float3x3(
            float3(u_view[0][0], u_view[1][0], u_view[2][0]),
            float3(u_view[0][1], u_view[1][1], u_view[2][1]),
            float3(u_view[0][2], u_view[1][2], u_view[2][2])
          );
          float3 world = invView * (posEye - float3(u_view[3][0], u_view[3][1], u_view[3][2]));
          float4 prevClip = u_prevViewProj * float4(world, 1.0);
          float4 currClip = u_currViewProj * float4(world, 1.0);
          motion = prevClip.w > 0.0 ? (prevClip.xy / prevClip.w - currClip.xy / currClip.w) * 0.5 : float2(0.0);
        }

        // An edge moves with whatever is nearest beside it, or it breaks up into steps as it passes over what is behind.
        float nearest = kind < 0.5 ? -1e9 : u_position_texture.read(p).z;
        for (int y = -1; y <= 1; ++y) {
          for (int x = -1; x <= 1; ++x) {
            int2 beside = int2(p) + int2(x, y);
            if (any(beside < 0) || any(beside >= int2(size)) || u_normal_texture.read(uint2(beside)).a < 0.5) continue;
            float z = u_position_texture.read(uint2(beside)).z;
            if (z <= nearest) continue;
            nearest = z;
            motion = u_velocity_texture.read(uint2(beside)).xy;
          }
        }

        // Clamp the motion too, since metalfx scales it in half precision and large values overflow.
        motion = clamp(select(float2(0.0), motion, isfinite(motion)), -2.0, 2.0);
        float4 hair = isStrand(kind)
          ? float4(evenStrand(p, max(u_viewGrid.y, 1e-6), u_final_texture, u_position_texture, u_normal_texture), 1.0)
          : fillHair(p, u_final_texture, u_velocity_texture, u_normal_texture, motion);
        if (hair.a > 0.0 && all(isfinite(hair.rgb))) {
          o_upscaleColor_texture.rgb = mix(o_upscaleColor_texture.rgb, clamp(hair.rgb, 0.0, 65000.0),
                                           saturate(length(motion * size)));
        }
        o_upscaleVelocity_texture = float4(motion, 0.0, 0.0);

        // What glass bends and reflects moves apart from the glass, so once it moves its old frames would trail behind.
        float glass = saturate(u_tSurface_texture.read(p).g);
        o_upscaleReactive_texture = float4(0.8 * glass * saturate(length(motion * size)));
      }
      """#
  }
}
