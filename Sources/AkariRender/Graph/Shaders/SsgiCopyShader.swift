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
  /// The shader drawn by the `ssgi history` pass.
  struct SsgiCopyShader: FullscreenShader
  {
    let name = "ssgi-copy"

    var uniforms: [Declaration]
    {
      Sampler(SsgiAccumBuffer.ssgiAccum)
      Sampler(SsgiAccumBuffer.ssgiSpecAccum)
      Sampler(SsgiAccumBuffer.ssgiBentAccum)
    }

    let fragmentGLSL = #"""
      void main()
      {
        o_ssgiHistory_texture = texelFetch(u_ssgiAccum_texture, ivec2(gl_FragCoord.xy), 0);
        o_ssgiSpecHistory_texture = texelFetch(u_ssgiSpecAccum_texture, ivec2(gl_FragCoord.xy), 0);
        o_ssgiBentHistory_texture = texelFetch(u_ssgiBentAccum_texture, ivec2(gl_FragCoord.xy), 0);
      }
      """#

    let fragmentMSL = #"""
      //@main
      {
        o_ssgiHistory_texture = u_ssgiAccum_texture.read(uint2(gl_FragCoord.xy));
        o_ssgiSpecHistory_texture = u_ssgiSpecAccum_texture.read(uint2(gl_FragCoord.xy));
        o_ssgiBentHistory_texture = u_ssgiBentAccum_texture.read(uint2(gl_FragCoord.xy));
      }
      """#
  }
}
