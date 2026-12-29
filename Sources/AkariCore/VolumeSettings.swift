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

/// How the volume should fill the view through the froxel grid.
public struct VolumeSettings: Sendable
{
  /// The fog density per meter. There is no fog unless the stage or the user asks for it.
  public var density: Float = 0
  /// The Henyey-Greenstein phase anisotropy.
  public var anisotropy: Float = 0.3
  /// The view depth in meters that the froxel grid reaches, clamped to the camera's far plane.
  public var maxDistance: Float = 100
  /// Attenuates the light reaching each froxel by the fog between it and the light.
  public var shadows = false
  /// How many levels coarser the sun shadow is for the fog.
  public var sunShadowLevelBias: Int = 2
  /// The distance in meters at which the haze thickens. What stands nearer keeps its contrast, and at 0 the haze is even
  /// all the way.
  public var hazeStart: Float = 0

  public init()
  {}

  public init(density: Float,
              anisotropy: Float = 0.3,
              maxDistance: Float = 100,
              shadows: Bool = false,
              sunShadowLevelBias: Int = 2)
  {
    self.density = density
    self.anisotropy = anisotropy
    self.maxDistance = maxDistance
    self.shadows = shadows
    self.sunShadowLevelBias = sunShadowLevelBias
  }
}
