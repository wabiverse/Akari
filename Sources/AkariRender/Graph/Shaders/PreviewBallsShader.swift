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
  /// The shader drawn by the `preview balls` pass. A gray and a mirror ball in the lower right corner show the light the
  /// material preview has, as seen from where the view looks.
  struct PreviewBallsShader: FullscreenShader
  {
    let name = "preview-balls"

    var uniforms: [Declaration]
    {
      Sampler(IrradianceBuffer.irradiance, .samplerCube)
      Sampler(PrefilteredBuffer.prefiltered, .samplerCube)
      Samplers.domeMap
      Uniforms.view
      Uniforms.previewBalls
      Uniforms.zUp
      Uniforms.iblTint
      Uniforms.iblEnabled
      Uniforms.domeEnabled
      Uniforms.domeFromWorld
      Uniforms.domeColor
      Uniforms.sunDirection
      Uniforms.sunIrradiance
    }

    let fragmentGLSL = ShaderLibrary.metalOnly

    let fragmentMSL = #"""
      //@main
      {
        float2 pixel = var.texCoord * u_previewBalls.xy;
        float radius = u_previewBalls.z;
        float inset = radius + u_previewBalls.w;
        float2 mirrorAt = float2(u_previewBalls.x - inset, inset);
        float2 grayAt = mirrorAt - float2(radius * 2.4, 0.0);

        bool mirror = distance(pixel, mirrorAt) < distance(pixel, grayAt);
        float2 across = (pixel - (mirror ? mirrorAt : grayAt)) / radius;
        float reach = length(across);
        float cover = saturate((1.0 - reach) * radius + 0.5);
        if (cover <= 0.0) discard_fragment();

        float3x3 invView = transpose(float3x3(u_view[0].xyz, u_view[1].xyz, u_view[2].xyz));

        float3 color;
        if (mirror) {
          // A whole sky fits on a few pixels here, so each of them takes the average of what it covers. Both balls are
          // seen straight on, so the picture on them doesn't bend toward the corner.
          float3x3 turn = float3x3(u_domeFromWorld[0].xyz, u_domeFromWorld[1].xyz, u_domeFromWorld[2].xyz);
          float3 sum = float3(0.0);
          for (int i = 0; i < 64; ++i) {
            float2 part = (float2(i % 8, i / 8) + 0.5) / 8.0 - 0.5;
            float2 p = across + part / radius;
            p /= max(length(p), 1.0);
            float3 n = float3(p, sqrt(max(1.0 - dot(p, p), 0.0)));
            float3 R = normalize(invView * (2.0 * n.z * n - float3(0.0, 0.0, 1.0)));

            if (u_domeEnabled > 0.0) {
              float3 d = normalize(turn * R);
              float2 uv = float2((atan2(d.z, d.x) + 0.5 * M_PI_F) / (2.0 * M_PI_F), acos(clamp(d.y, -1.0, 1.0)) / M_PI_F);
              sum += min(textureLod(u_domeMap, float2(fract(uv.x), uv.y), 0.0).rgb, float3(16.0)) * u_domeColor.rgb;
            } else {
              float3 sky = mix(R, float3(R.x, R.z, -R.y), u_zUp);
              sum += u_prefiltered_texture.sample(u_prefiltered_texture_smp, sky, level(0.0)).rgb * u_iblTint.rgb;
            }
          }
          color = sum / 64.0;
        } else {
          float3 n = float3(across, sqrt(max(1.0 - reach * reach, 0.0)));
          float3 N = normalize(invView * n);
          float3 sky = mix(N, float3(N.x, N.z, -N.y), u_zUp);
          float3 around = u_irradiance_texture.sample(u_irradiance_texture_smp, sky, level(0.0)).rgb * u_iblTint.rgb * u_iblEnabled;
          float3 sun = u_sunIrradiance.rgb * saturate(dot(N, normalize(u_sunDirection.xyz))) / M_PI_F;
          color = 0.5 * (around + sun);
        }
        o_final_texture = float4(color, cover);
      }
      """#
  }
}
