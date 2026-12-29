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
  /// The shader drawn by the `sky open` pass. It computes how much of the dome reaches each gbuffer pixel through the sky
  /// maps.
  ///
  /// The lighting pass reads it back instead of walking the sky maps itself, since its own registers were what held it
  /// back. It uses the same normal, position and noise that the lighting pass would use, so the value comes out the same.
  struct SkyOpenShader: FullscreenShader
  {
    let name = "sky-open"

    var uniforms: [Declaration]
    {
      Sampler(GBuffer.position)
      Sampler(GBuffer.normal)
      Sampler(GBuffer.specular)
      Uniforms.view
      Uniforms.proj
      Uniforms.frameIndex
      Samplers.skyMap
      Samplers.skyViews
      Uniforms.skyMaps
    }

    let fragmentGLSL = #"""
      \#(ShaderLibrary.skyVisibilityGLSL)

      void main()
      {
        ivec2 gbufferPixel = ivec2(gl_FragCoord.xy);
        vec4 normalSample = texelFetch(u_normal_texture, gbufferPixel, 0);
        if (normalSample.a < 0.5) {
          o_skyOpen_texture = vec4(1.0);
          return;
        }

        vec3 posEye = texelFetch(u_position_texture, gbufferPixel, 0).xyz;
        mat4 invViewFull = inverse(u_view);
        mat3 invView = mat3(invViewFull);
        vec3 worldPos = (invViewFull * vec4(posEye, 1.0)).xyz;
        vec3 N = normalize(invView * normalSample.xyz);

        vec2 noisePixel = gl_FragCoord.xy + 5.588238 * float(frameIndex % 64);
        float noise = fract(52.9829189 * fract(dot(noisePixel, vec2(0.06711056, 0.00583715))));
        o_skyOpen_texture = vec4(skyVisibility(worldPos, N, noise));
      }
      """#

    let fragmentMSL = #"""
      \#(ShaderLibrary.cameraMSL)
      constexpr constant float PI = 3.14159265358979;
      \#(ShaderLibrary.flakeNormalMSL)
      \#(ShaderLibrary.skyVisibilityMSL)

      //@main
      {
        uint2 gbufferPixel = uint2(gl_FragCoord.xy);
        float4 normalSample = u_normal_texture.read(gbufferPixel);
        float open = 1.0;
        if (normalSample.a >= 0.5) {
          float3 posEye = u_position_texture.read(gbufferPixel).xyz;
          float3x3 invView = float3x3(
            float3(u_view[0][0], u_view[1][0], u_view[2][0]),
            float3(u_view[0][1], u_view[1][1], u_view[2][1]),
            float3(u_view[0][2], u_view[1][2], u_view[2][2])
          );
          float3 worldPos = invView * (posEye - float3(u_view[3][0], u_view[3][1], u_view[3][2]));
          float3 N = normalize(invView * normalSample.xyz);

          // A flaky coat tilts the normal that the lighting pass tests the dome along.
          float coatCode = floor(u_specular_texture.read(gbufferPixel).a * 255.0 + 0.5);
          if (coatCode >= 128.0 && coatCode < 243.0) {
            N = flakeNormal(worldPos, N, pixelSizeAt(-posEye.z, u_proj, float(u_position_texture.get_height())));
          }

          float2 noisePixel = gl_FragCoord.xy + 5.588238 * float(frameIndex % 64);
          float noise = fract(52.9829189 * fract(dot(noisePixel, float2(0.06711056, 0.00583715))));
          open = skyVisibility(worldPos, N, noise, u_skyMap, u_skyViews, _u);
        }
        o_skyOpen_texture = float4(open);
      }
      """#
  }
}
