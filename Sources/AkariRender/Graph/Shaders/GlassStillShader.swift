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
  /// Averages a still view's glass over the upscaled frames.
  struct GlassStillShader: FullscreenShader
  {
    let name = "glass-still"

    var uniforms: [Declaration]
    {
      Sampler(TaaBuffer.final)
      Sampler(GlassStillHistoryBuffer.glassStillHistory)
      Sampler(GlassFrontBuffer.glassFront)
      Uniforms.glassStill
    }

    // Refraction near a rim flickers with the jitter, so glass and the pixels next to it are averaged over frames.

    let fragmentGLSL = #"""
      void main()
      {
        ivec2 pixel = ivec2(gl_FragCoord.xy);
        vec4 current = texelFetch(u_final_texture, pixel, 0);
        float alpha = u_glassStill.x;
        if (alpha > 0.0 && alpha < 1.0) {
          vec2 size = vec2(textureSize(u_final_texture, 0));
          ivec2 glassSize = textureSize(u_glassFront_texture, 0);
          ivec2 g = ivec2((vec2(pixel) + 0.5) / size * vec2(glassSize));
          bool glass = false;
          for (int y = -1; y <= 1; ++y) {
            for (int x = -1; x <= 1; ++x) {
              glass = glass || texelFetch(u_glassFront_texture, clamp(g + ivec2(x, y), ivec2(0), glassSize - 1), 0).w > 0.5;
            }
          }
          vec4 kept = texelFetch(u_glassStillHistory_texture, pixel, 0);
          if (glass && !any(isnan(kept)) && !any(isinf(kept))) current.rgb = mix(kept.rgb, current.rgb, alpha);
        }
        o_glassStill_texture = current;
      }
      """#

    let fragmentMSL = #"""
      //@main
      {
        uint2 pixel = uint2(gl_FragCoord.xy);
        float4 current = u_final_texture.read(pixel);
        float alpha = u_glassStill.x;
        if (alpha > 0.0 && alpha < 1.0) {
          float2 size = float2(u_final_texture.get_width(), u_final_texture.get_height());
          int2 glassSize = int2(u_glassFront_texture.get_width(), u_glassFront_texture.get_height());
          int2 g = int2((float2(pixel) + 0.5) / size * float2(glassSize));
          bool glass = false;
          for (int y = -1; y <= 1; ++y) {
            for (int x = -1; x <= 1; ++x) {
              glass = glass || u_glassFront_texture.read(uint2(clamp(g + int2(x, y), int2(0), glassSize - 1))).w > 0.5;
            }
          }
          float4 kept = u_glassStillHistory_texture.read(pixel);
          if (glass && all(isfinite(kept))) current.rgb = mix(kept.rgb, current.rgb, alpha);
        }
        o_glassStill_texture = current;
      }
      """#
  }

  /// Keeps the averaged frame for the next frame to blend into.
  struct GlassStillCopyShader: FullscreenShader
  {
    let name = "glass-still-copy"

    var uniforms: [Declaration]
    {
      Sampler(GlassStillBuffer.glassStill)
    }

    let fragmentGLSL = #"""
      void main()
      {
        o_glassStillHistory_texture = texelFetch(u_glassStill_texture, ivec2(gl_FragCoord.xy), 0);
      }
      """#

    let fragmentMSL = #"""
      //@main
      {
        o_glassStillHistory_texture = u_glassStill_texture.read(uint2(gl_FragCoord.xy));
      }
      """#
  }
}
