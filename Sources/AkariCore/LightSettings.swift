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

/// scene light settings.
public struct LightSettings: Sendable
{
  /// sun height, for the day and night approximation
  public var sunHeight: Float = 0.6
  /// turns the sky's sun and moon around the up axis in radians, zero sets the sun where it always has
  public var sunAzimuth: Float = 0
  /// angular diameter of the sun disk in radians, the real sun's half a degree as seen from earth.
  public var sunAngle: Float = Self.realSunAngle
  /// the sun's angular diameter from earth, what usdlux and kraken's added suns author
  public static let realSunAngle: Float = 0.526 * .pi / 180
  /// sun height and sun angle replace the stage's own dome and sun, otherwise they light it as authored.
  public var overridesStageSun = false
  /// sun angle alone replaces the size of the stage's own sun, which keeps its place in the sky
  public var overridesSunAngle = false
  /// whether the procedural sky and its sun light the scene, off a flat grey world stands in and stage lights still light as authored
  public var showsSky = true
  /// shadow atlas configuration.
  public var shadow = ShadowSettings()

  public init()
  {}

  public init(sunHeight: Float, shadow: ShadowSettings = ShadowSettings())
  {
    self.sunHeight = sunHeight
    self.shadow = shadow
  }

  /// how far the sky's sun is above the horizon in radians, under zero once it has set
  public var sunElevation: Float
  {
    Akari.Math.radians(min(max(sunHeight + 0.01, -1), 1) * 75)
  }

  /// how far the sky's moon is above the horizon in radians. it comes up from just under the horizon once the sun has set into
  /// twilight and stays low like a summer moon, so it shows in a view of the land and leaves a path on the water
  public var moonElevation: Float
  {
    let climb = Akari.Math.saturate((Self.moonRise - sunHeight) / (1 + Self.moonRise))
    return Akari.Math.radians(climb * (Self.highestMoon + 0.5) - 0.5)
  }

  /// how far the moon is above the horizon at midnight in degrees
  public static let highestMoon: Float = 25

  /// the sun height the moon starts rising at, the sun six degrees down and the sky gone to twilight
  public static let moonRise: Float = -0.09

  /// whether the sky shines its moon rather than its sun, which keeps lighting until it has set into twilight
  public var moonIsUp: Bool
  {
    sunHeight <= Self.moonRise
  }

  /// the world direction toward the sky's sun, which sets along its own bearing
  public var sunDirection: SIMD3<Float>
  {
    let c = cos(sunElevation)
    return Akari.Math.normalize(SIMD3<Float>(bearing.x * c, sin(sunElevation), bearing.z * c))
  }

  /// the world direction toward the sky's moon, which rises opposite the sun
  public var moonDirection: SIMD3<Float>
  {
    let c = cos(moonElevation)
    return Akari.Math.normalize(SIMD3<Float>(-bearing.x * c, sin(moonElevation), -bearing.z * c))
  }

  /// the level direction the sky's sun sets toward, turned by the azimuth the same way the sky shader turns it
  private var bearing: SIMD3<Float>
  {
    Self.turn(SIMD3(0.4, 0, -0.5), by: sunAzimuth, around: SIMD3(0, 1, 0))
  }

  /// turns a level direction around `up` by `azimuth`
  public static func turn(_ level: SIMD3<Float>, by azimuth: Float, around up: SIMD3<Float>) -> SIMD3<Float>
  {
    level * cos(azimuth) + Akari.Math.cross(level, up) * sin(azimuth)
  }
}
