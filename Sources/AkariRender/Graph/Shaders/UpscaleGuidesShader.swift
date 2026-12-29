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
  /// The shader drawn by the `upscale guides` pass. It tells the denoising upscaler what each pixel is made of, so it
  /// can take the grain off the lighting and leave the textures alone.
  struct UpscaleGuidesShader: FullscreenShader
  {
    let name = "upscale-guides"

    var uniforms: [Declaration]
    {
      Sampler(GBuffer.diffuse)
      Sampler(GBuffer.position)
      Sampler(GBuffer.normal)
      Sampler(GBuffer.material)
      Sampler(GBuffer.specular)
      Sampler(TransparentResolvedBuffer.tSurface)
      Uniforms.view
    }

    let fragmentGLSL = #"""
      // Karis' fit of how much a surface reflects toward the eye.
      vec3 reflected(vec3 f0, float roughness, float NoV)
      {
        vec4 r = roughness * vec4(-1.0, -0.0275, -0.572, 0.022) + vec4(1.0, 0.0425, 1.04, -0.04);
        float a = min(r.x * r.x, exp2(-9.28 * NoV)) * r.x + r.y;
        vec2 ab = vec2(-1.04, 1.04) * a + r.zw;
        return f0 * ab.x + ab.y;
      }

      void main()
      {
        ivec2 p = ivec2(gl_FragCoord.xy);
        vec4 n = texelFetch(u_normal_texture, p, 0);
        // What is behind glass or water says nothing about what is seen there, so those pixels count as bare light.
        if (n.a < 0.5 || texelFetch(u_tSurface_texture, p, 0).g > 0.5) {
          o_guideDiffuse_texture = vec4(1.0);
          o_guideSpecular_texture = vec4(0.0);
          o_guideNormal_texture = vec4(0.0, 0.0, 1.0, 0.0);
          o_guideRoughness_texture = vec4(1.0);
          return;
        }

        vec3 base = clamp(texelFetch(u_diffuse_texture, p, 0).rgb, 0.0, 1.0);
        vec2 material = clamp(texelFetch(u_material_texture, p, 0).rg, 0.0, 1.0);
        vec3 f0 = mix(texelFetch(u_specular_texture, p, 0).rgb, base, material.g);
        vec3 N = normalize(n.xyz);
        vec3 V = normalize(-texelFetch(u_position_texture, p, 0).xyz);
        o_guideDiffuse_texture = vec4(base * (1.0 - material.g), 1.0);
        o_guideSpecular_texture = vec4(clamp(reflected(f0, material.r, clamp(dot(N, V), 0.0, 1.0)), 0.0, 1.0), 1.0);
        o_guideNormal_texture = vec4(transpose(mat3(u_view)) * N, 0.0);
        o_guideRoughness_texture = vec4(material.r);
      }
      """#

    let fragmentMSL = #"""
      // Karis' fit of how much a surface reflects toward the eye.
      float3 reflected(float3 f0, float roughness, float NoV)
      {
        float4 r = roughness * float4(-1.0, -0.0275, -0.572, 0.022) + float4(1.0, 0.0425, 1.04, -0.04);
        float a = min(r.x * r.x, exp2(-9.28 * NoV)) * r.x + r.y;
        float2 ab = float2(-1.04, 1.04) * a + r.zw;
        return f0 * ab.x + ab.y;
      }

      //@main
      {
        uint2 p = uint2(gl_FragCoord.xy);
        float4 n = u_normal_texture.read(p);
        // What is behind glass or water says nothing about what is seen there, so those pixels count as bare light.
        if (n.a < 0.5 || u_tSurface_texture.read(p).g > 0.5) {
          o_guideDiffuse_texture = float4(1.0);
          o_guideSpecular_texture = float4(0.0);
          o_guideNormal_texture = float4(0.0, 0.0, 1.0, 0.0);
          o_guideRoughness_texture = float4(1.0);
        } else {
          float3 base = saturate(u_diffuse_texture.read(p).rgb);
          float2 material = saturate(u_material_texture.read(p).rg);
          float3 f0 = mix(u_specular_texture.read(p).rgb, base, material.g);
          float3 N = normalize(n.xyz);
          float3 V = normalize(-u_position_texture.read(p).xyz);
          float3x3 invView = transpose(float3x3(u_view[0].xyz, u_view[1].xyz, u_view[2].xyz));
          o_guideDiffuse_texture = float4(base * (1.0 - material.g), 1.0);
          o_guideSpecular_texture = float4(saturate(reflected(f0, material.r, saturate(dot(N, V)))), 1.0);
          o_guideNormal_texture = float4(invView * N, 0.0);
          o_guideRoughness_texture = float4(material.r);
        }
      }
      """#
  }
}
