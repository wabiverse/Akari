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
  /// Keeps which way a surface's uvs run beside its prim's number, for highlights that are drawn out along them. The
  /// direction is an angle around the normal, held in less than half a step of the number, so whoever rounds the number
  /// still finds the prim.
  static let grainMSL = """
    // Two directions on the surface that only depend on its normal.
    inline float2x3 grainAxes(float3 N)
    {
      float side = N.z >= 0.0 ? 1.0 : -1.0;
      float a = -1.0 / (side + N.z);
      float b = N.x * N.y * a;
      return float2x3(float3(1.0 + side * N.x * N.x * a, side * b, -side * N.x), float3(b, side + N.y * N.y * a, -N.y));
    }

    // A highlight looks the same both ways along its grain, so half a turn holds every direction.
    inline float grainCode(float3 N, float3 along)
    {
      if (dot(along, along) < 1e-30) return 0.0;

      float2x3 axes = grainAxes(N);
      return fract(atan2(dot(along, axes[1]), dot(along, axes[0])) / 3.14159265 + 1.0) * 0.48;
    }

    inline float3 grainDirection(float3 N, float prim)
    {
      float2x3 axes = grainAxes(N);
      float angle = fract(prim) / 0.48 * 3.14159265;
      return axes[0] * cos(angle) + axes[1] * sin(angle);
    }
    """
}
