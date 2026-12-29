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

/// The scene's light settings.
public struct LightSettings: Sendable
{
  /// The sun height, which drives the day and night approximation.
  public var sunHeight: Float = 0.6
  /// Turns the sky's sun and moon around the up axis, in radians. Zero puts the sun where it has always been.
  public var sunAzimuth: Float = 0
  /// The angular diameter of the sun disk in radians. It defaults to the real sun's half a degree as seen from earth.
  public var sunAngle: Float = Self.realSunAngle
  /// The sun's angular diameter as seen from earth, which is what UsdLux and the suns that Kraken adds author.
  public static let realSunAngle: Float = 0.526 * .pi / 180
  /// When this is on, the sun height and sun angle replace the stage's own dome and sun. Otherwise the stage's dome and
  /// sun light it as authored.
  public var overridesStageSun = false
  /// When this is on, the sun angle alone replaces the size of the stage's own sun, and the sun keeps its place in the
  /// sky.
  public var overridesSunAngle = false
  /// Whether the procedural sky and its sun light the scene. When this is off, a flat grey world stands in, and the
  /// stage's lights still light it as authored.
  public var showsSky = true
  /// The shadow atlas configuration.
  public var shadow = ShadowSettings()
  /// The layer of cloud over the default sky, lit by its sun or its moon.
  public var clouds = SkyClouds()
  /// The storm behind the default sky.
  public var lightning = Lightning()
  /// The color laid over the default sky and its clouds, both as they are seen and as they light the scene.
  public var skyColor = SIMD3<Float>(repeating: 1)
  /// How much of its light the sky throws on the scene, without changing how bright it looks. A low one leaves the
  /// shadows to the sun or the moon.
  public var skyLight: Float = 1

  public init()
  {}

  public init(sunHeight: Float,
              shadow: ShadowSettings = ShadowSettings())
  {
    self.sunHeight = sunHeight
    self.shadow = shadow
  }

  /// How far the sky's sun is above the horizon, in radians. It goes below zero once the sun has set.
  public var sunElevation: Float
  {
    Akari.Math.radians(min(max(sunHeight + 0.01, -1), 1) * 75)
  }

  /// How far the sky's moon is above the horizon, in radians. It comes up from just under the horizon once the sun has
  /// set into twilight, and it stays low like a summer moon, so it shows in a view of the land and leaves a path on the
  /// water.
  public var moonElevation: Float
  {
    let climb = Akari.Math.saturate((Self.moonRise - sunHeight) / (1 + Self.moonRise))
    return Akari.Math.radians(climb * (highestMoon + 0.5) - 0.5)
  }

  /// How far the moon is above the horizon at midnight, in degrees. A low moon shows in a view of the land, and a high
  /// one rides over a castle seen from below.
  public var highestMoon: Float = Self.defaultHighestMoon

  /// How high the moon rides at midnight unless a scene says otherwise, in degrees.
  public static let defaultHighestMoon: Float = 25

  /// How bright the moon and the sky it lights are, where 1 is a full moon as akari has always shone it.
  public var moonStrength: Float = 1

  /// The temperature of the moon's light, in kelvin. Moonlight is close to white, and a night is given its blue by a
  /// higher one.
  public var moonTemperature: Float = Self.whiteMoon

  /// The temperature of a white moon, in kelvin.
  public static let whiteMoon: Float = 6500

  /// The sun height at which the moon starts rising, when the sun is six degrees down and the sky has gone to twilight.
  public static let moonRise: Float = -0.09

  /// Whether the sky shines its moon rather than its sun. The sun keeps lighting until it has set into twilight.
  public var moonIsUp: Bool
  {
    sunHeight <= Self.moonRise
  }

  /// The world direction toward the sky's sun, which sets along its own bearing.
  public var sunDirection: SIMD3<Float>
  {
    let c = cos(sunElevation)
    return Akari.Math.normalize(SIMD3<Float>(bearing.x * c, sin(sunElevation), bearing.z * c))
  }

  /// The world direction toward the sky's moon, which rises opposite the sun.
  public var moonDirection: SIMD3<Float>
  {
    let c = cos(moonElevation)
    return Akari.Math.normalize(SIMD3<Float>(-bearing.x * c, sin(moonElevation), -bearing.z * c))
  }

  /// The level direction that the sky's sun sets toward, turned by the azimuth the same way the sky shader turns it.
  private var bearing: SIMD3<Float>
  {
    Self.turn(SIMD3(0.4, 0, -0.5),
              by: sunAzimuth,
              around: SIMD3(0, 1, 0))
  }

  /// Turns a level direction around `up` by `azimuth`.
  public static func turn(_ level: SIMD3<Float>,
                          by azimuth: Float,
                          around up: SIMD3<Float>) -> SIMD3<Float>
  {
    level * cos(azimuth) + Akari.Math.cross(level, up) * sin(azimuth)
  }
}
