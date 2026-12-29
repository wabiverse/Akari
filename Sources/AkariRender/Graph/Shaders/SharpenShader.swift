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
  /// The shader drawn by the `sharpen` pass. It sharpens each pixel against its four neighbors, as far as it can go
  /// without leaving the range of colors around it, and it holds back where a lone pixel looks like grain.
  ///
  /// It follows the robust contrast adaptive sharpening of AMD's FidelityFX Super Resolution.
  struct SharpenShader: FullscreenShader
  {
    let name = "sharpen"

    var uniforms: [Declaration]
    {
      Sampler(TaaBuffer.final)
      Uniforms.exposure
      Uniforms.sharpening
    }

    let fragmentGLSL = #"""
      // The sharpening works on colors from 0 to 1, so the frame's light is squeezed in there and let out again.
      vec3 squeezed(ivec2 p, ivec2 last, float gain)
      {
        vec3 c = max(texelFetch(u_final_texture, clamp(p, ivec2(0), last), 0).rgb, 0.0) * gain;
        return c / (1.0 + max(c.r, max(c.g, c.b)));
      }

      float luma(vec3 c)
      {
        return 0.5 * (c.r + c.b) + c.g;
      }

      void main()
      {
        ivec2 p = ivec2(gl_FragCoord.xy);
        ivec2 last = textureSize(u_final_texture, 0) - 1;
        float gain = exp2(exposure);
        vec3 b = squeezed(p + ivec2(0, -1), last, gain);
        vec3 d = squeezed(p + ivec2(-1, 0), last, gain);
        vec3 e = squeezed(p, last, gain);
        vec3 f = squeezed(p + ivec2(1, 0), last, gain);
        vec3 h = squeezed(p + ivec2(0, 1), last, gain);
        float bL = luma(b), dL = luma(d), eL = luma(e), fL = luma(f), hL = luma(h);
        float spread = max(max(max(bL, dL), max(fL, hL)), eL) - min(min(min(bL, dL), min(fL, hL)), eL);
        float grain = clamp(abs(0.25 * (bL + dL + fL + hL) - eL) / max(spread, 1e-5), 0.0, 1.0);

        vec3 low = min(min(b, d), min(f, h));
        vec3 high = max(max(b, d), max(f, h));
        vec3 under = min(low, e) / max(4.0 * high, 1e-5);
        vec3 over = (1.0 - max(high, e)) / min(4.0 * low - 4.0, -1e-5);
        vec3 lobes = max(-under, over);
        float lobe = max(-0.1875, min(max(lobes.r, max(lobes.g, lobes.b)), 0.0)) * sharpening * (1.0 - 0.5 * grain);
        vec3 c = clamp((lobe * (b + d + f + h) + e) / (4.0 * lobe + 1.0), 0.0, 0.9999);
        o_sharpened_texture = vec4(c / (1.0 - max(c.r, max(c.g, c.b))) / gain, texelFetch(u_final_texture, p, 0).a);
      }
      """#

    let fragmentMSL = #"""
      // The sharpening works on colors from 0 to 1, so the frame's light is squeezed in there and let out again.
      float3 squeezed(texture2d<float> tex, int2 p, int2 last, float gain)
      {
        float3 c = max(tex.read(uint2(clamp(p, int2(0), last))).rgb, 0.0) * gain;
        return c / (1.0 + max3(c.r, c.g, c.b));
      }

      float luma(float3 c)
      {
        return 0.5 * (c.r + c.b) + c.g;
      }

      //@main
      {
        int2 p = int2(gl_FragCoord.xy);
        int2 last = int2(u_final_texture.get_width(), u_final_texture.get_height()) - 1;
        float gain = exp2(exposure);
        float3 b = squeezed(u_final_texture, p + int2(0, -1), last, gain);
        float3 d = squeezed(u_final_texture, p + int2(-1, 0), last, gain);
        float3 e = squeezed(u_final_texture, p, last, gain);
        float3 f = squeezed(u_final_texture, p + int2(1, 0), last, gain);
        float3 h = squeezed(u_final_texture, p + int2(0, 1), last, gain);
        float bL = luma(b), dL = luma(d), eL = luma(e), fL = luma(f), hL = luma(h);
        float spread = max(max(max(bL, dL), max(fL, hL)), eL) - min(min(min(bL, dL), min(fL, hL)), eL);
        float grain = saturate(abs(0.25 * (bL + dL + fL + hL) - eL) / max(spread, 1e-5));

        float3 low = min(min(b, d), min(f, h));
        float3 high = max(max(b, d), max(f, h));
        float3 under = min(low, e) / max(4.0 * high, 1e-5);
        float3 over = (1.0 - max(high, e)) / min(4.0 * low - 4.0, -1e-5);
        float3 lobes = max(-under, over);
        float lobe = max(-0.1875, min(max3(lobes.r, lobes.g, lobes.b), 0.0)) * sharpening * (1.0 - 0.5 * grain);
        float3 c = clamp((lobe * (b + d + f + h) + e) / (4.0 * lobe + 1.0), 0.0, 0.9999);
        o_sharpened_texture = float4(c / (1.0 - max3(c.r, c.g, c.b)) / gain, u_final_texture.read(uint2(p)).a);
      }
      """#
  }
}
