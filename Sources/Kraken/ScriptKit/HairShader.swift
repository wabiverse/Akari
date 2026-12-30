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

import Foundation

/// How hair scatters light: off its face, once around inside, and straight through. A color map tints the light inside.
public final class HairShader: SurfaceShader
{
  /// The color of what scatters all around, which a color map takes the place of.
  public var diffuseColor: Vec3
  {
    get { color("diffuseColor") }
    set { set("diffuseColor", newValue) }
  }

  /// How much light scatters all around, as it does deep inside light hair.
  public var diffuseGain: Double
  {
    get { input("diffuseGain") }
    set { set("diffuseGain", newValue) }
  }

  /// The tint of the highlight off the face of the hair.
  public var faceColor: Vec3
  {
    get { color("specularColorR") }
    set { set("specularColorR", newValue) }
  }

  public var faceGain: Double
  {
    get { input("specularGainR") }
    set { set("specularGainR", newValue) }
  }

  /// How far that highlight spreads along the hair, in degrees.
  public var faceCone: Double
  {
    get { input("specularConeAngleR") }
    set { set("specularConeAngleR", newValue) }
  }

  /// The tint of the light that bounces once inside the hair, which gives it its second highlight.
  public var innerColor: Vec3
  {
    get { color("specularColorTRT") }
    set { set("specularColorTRT", newValue) }
  }

  public var innerGain: Double
  {
    get { input("specularGainTRT") }
    set { set("specularGainTRT", newValue) }
  }

  public var innerCone: Double
  {
    get { input("specularConeAngleTRT") }
    set { set("specularConeAngleTRT", newValue) }
  }

  /// How bright the glints in the second highlight are.
  public var glintGain: Double
  {
    get { input("specularGainGLINTS") }
    set { set("specularGainGLINTS", newValue) }
  }

  public var glintWidth: Double
  {
    get { input("specularGlintWidth") }
    set { set("specularGlintWidth", newValue) }
  }

  /// The tint of the light that comes straight through the hair, which lights its outline from behind.
  public var throughColor: Vec3
  {
    get { color("specularColorTT") }
    set { set("specularColorTT", newValue) }
  }

  public var throughGain: Double
  {
    get { input("specularGainTT") }
    set { set("specularGainTT", newValue) }
  }

  public var throughCone: Double
  {
    get { input("specularConeAngleTT") }
    set { set("specularConeAngleTT", newValue) }
  }

  /// How far the scales of the hair lean, in degrees, which moves its highlights along it.
  public var scaleTilt: Double
  {
    get { input("specularOffset") }
    set { set("specularOffset", newValue) }
  }

  public var ior: Double
  {
    get { input("specularIor") }
    set { set("specularIor", newValue) }
  }

  public var presence: Double
  {
    get { input("presence") }
    set { set("presence", newValue) }
  }

  public var glowGain: Double
  {
    get { input("glowGain") }
    set { set("glowGain", newValue) }
  }

  public var glowColor: Vec3
  {
    get { color("glowColor") }
    set { set("glowColor", newValue) }
  }
}
