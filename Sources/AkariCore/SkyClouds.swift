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

/// A layer of cloud over the default sky, which its sun or moon lights through and the wind tears into rags.
public struct SkyClouds: Equatable, Sendable
{
  /// Whether the sky has the layer at all.
  public var enabled = false
  /// How much of the sky the layer covers, from a clear sky at 0 to an overcast one at 1.
  public var coverage: Float = 0.55
  /// How high the layer floats, in kilometers.
  public var altitude: Float = 2
  /// How wide a cloud is, in kilometers.
  public var size: Float = 3
  /// How thick a cloud is to look through, where 1 hides the moon behind its middle.
  public var density: Float = 1
  /// How soft the edges of a cloud are, from hard at 0 to a haze at 1.
  public var softness: Float = 0.3
  /// How far the wind has torn the clouds into streaks and rags, from round heaps at 0.
  public var tear: Float = 0.6
  /// How far the wind has carried the clouds, in kilometers, which a key moves them by over time.
  public var drift: Float = 0
  /// How much of their shadow the clouds throw over the stage, from none at 0 to all of it at 1.
  public var shadows: Float = 1
  /// How bright the higher cloud above the layer is where it shows through the thin parts, from none at 0 to white cloud
  /// facing the sun or moon at 1.
  public var glow: Float = 0
  /// How much fine billow the clouds have when seen up close, from the soft layer at 0 to ragged heaps at 1.
  public var detail: Float = 0

  public init()
  {}

  /// The coverage, the altitude, the size and the density, as the sky shaders read them.
  public var shape: SIMD4<Float>
  {
    SIMD4(enabled ? min(max(coverage, 0), 1) : 0,
          max(altitude, 0.05),
          max(size, 0.05),
          max(density, 0))
  }

  /// The softness, the tear, the drift, and the share of their shadow over 1, or 0 when the layer is off, as the sky
  /// shaders read them.
  public var look: SIMD4<Float>
  {
    SIMD4(min(max(softness, 0), 1),
          max(tear, 0),
          drift,
          enabled && coverage > 0 ? 1 + min(max(shadows, 0), 1) : 0)
  }
}
