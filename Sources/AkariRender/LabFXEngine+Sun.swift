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
import Foundation
import HdAkari
import HydraKit
import LabFX
import LabGL

extension Akari.LabFXEngine
{
  static let interactiveSunBakeThreshold = 2 * Float.pi / 180

  func sunBakeDistance(height: Float, azimuth: Float) -> Float
  {
    var current = LightSettings()
    current.sunHeight = height
    current.sunAzimuth = azimuth

    var baked = LightSettings()
    baked.sunHeight = environment.bakedSunHeight
    baked.sunAzimuth = environment.bakedSunAzimuth

    let currentDirection = current.moonIsUp ? current.moonDirection : current.sunDirection
    let bakedDirection = baked.moonIsUp ? baked.moonDirection : baked.sunDirection
    return acos(min(max(Akari.Math.dot(currentDirection, bakedDirection), -1), 1))
  }

  /// call once right after opening the usd stage
  public func setStageUpAxis(isZUp: Bool)
  {
    stageIsZUp = isZUp
  }

  /// call once right after opening the usd stage
  public func setStageMetersPerUnit(_ metersPerUnit: Double)
  {
    stageMetersPerUnit = metersPerUnit > 0 ? Float(metersPerUnit) : 1
  }

  /// the sun direction in world space, following the opened usd stage's up axis
  func worldSpaceSunDirection(_ light: LightSettings) -> SIMD3<Float>
  {
    if !light.overridesStageSun, let authored = authoredSunDirection { return Akari.Math.normalize(authored) }
    return skyLight(light).direction
  }

  /// the stage's own sun, from its distant light or its dome
  var authoredSunDirection: SIMD3<Float>?
  {
    environment.distantSun?.direction ?? dome?.sunDirection
  }

  private var stageUp: SIMD3<Float>
  {
    stageIsZUp ? SIMD3(0, 0, 1) : SIMD3(0, 1, 0)
  }

  /// the stage sun's bearing raised to the sun height elevation, plus the moon rising opposite it
  func swungSun(_ light: LightSettings) -> (sun: SIMD3<Float>, moon: SIMD3<Float>)?
  {
    guard light.overridesStageSun, let authored = authoredSunDirection else { return nil }

    let up = stageUp
    let level = authored - up * Akari.Math.dot(authored, up)
    let authoredBearing = Akari.Math.length(level) > 1e-4 ? Akari.Math.normalize(level) : (stageIsZUp ? SIMD3(0, -1, 0) : SIMD3(0, 0, 1))
    let bearing = LightSettings.turn(authoredBearing, by: light.sunAzimuth, around: up)
    return (bearing * cos(light.sunElevation) + up * sin(light.sunElevation),
            -bearing * cos(light.moonElevation) + up * sin(light.moonElevation))
  }

  /// the sky's own sun and moon in stage space, turned to the stage sun's bearing when the sliders replace one
  private func skySunAndMoon(_ light: LightSettings) -> (sun: SIMD3<Float>, moon: SIMD3<Float>)
  {
    if let swung = swungSun(light) { return swung }

    let (sun, moon) = (light.sunDirection, light.moonDirection)
    return stageIsZUp ? (SIMD3(sun.x, -sun.z, sun.y), SIMD3(moon.x, -moon.z, moon.y)) : (sun, moon)
  }

  /// the sun above the air, with the sky it adds up to a neutral white on level ground
  static let skySunIrradiance: Float = 3.456

  /// the moon at its highest
  static let skyMoonIrradiance = SIMD3<Float>(0.95, 0.95, 1) * 0.3

  /// how much of the sun's or moon's light gets through the air at an elevation in radians
  private static func skyTransmittance(_ elevation: Float) -> SIMD3<Float>
  {
    sunTransmittance(.earth, bottom: 6360, top: 6460, r: 6360.002, mu: max(sin(elevation), 0))
  }

  /// the same for the moon at its highest
  private static let highestMoonTransmittance = skyTransmittance(LightSettings.highestMoon * .pi / 180)

  /// the distant light the default sky shines, its sun until the whole disk has set and its moon after that
  func skyLight(_ light: LightSettings) -> (direction: SIMD3<Float>, irradiance: SIMD3<Float>)
  {
    let (sun, moon) = skySunAndMoon(light)
    let elevation = asin(min(max(Akari.Math.dot(sun, stageUp), -1), 1))
    let radius = max(effectiveSunAngle(light), LightSettings.realSunAngle) * 0.5

    // the sun sinks all the way under the horizon before the moon takes over, a planet lights both of its sides by itself
    if elevation > -radius || !light.moonIsUp || atmosphere.planet != nil
    {
      return (sun, Self.skyTransmittance(elevation) * Self.skySunIrradiance * Akari.Math.smoothstep(-radius, radius, elevation))
    }

    // the moon brightens as its disk clears the horizon
    let night = 1 - Akari.Math.smoothstep(-0.3, 0.05, light.sunHeight)
    let risen = Akari.Math.smoothstep(-radius, radius, light.moonElevation)
    let air = Self.skyTransmittance(light.moonElevation) / Self.highestMoonTransmittance
    return (moon, Self.skyMoonIrradiance * air * night * risen)
  }

  /// what a surface facing the sun takes from it, from the stage's distant light, its dome or the default sky
  func sunIrradiance(_ light: LightSettings, iblEnabled: Bool) -> SIMD3<Float>
  {
    let weight = environment.domeWeight
    let domeSun = iblEnabled ? (dome?.sun?.irradiance ?? .zero) * (dome?.color ?? .zero) : .zero
    let stage = environment.distantSun?.irradiance ?? (dome == nil ? nil : domeSun)

    if let stage, weight >= 1 { return stage }

    let sky = iblEnabled ? skyLight(light).irradiance : .zero
    return stage.map { sky + ($0 - sky) * weight } ?? sky
  }

  /// the brightest the sky's sun is drawn, far past white but low enough to bloom and upscale cleanly
  static let skyDiskCeiling: Float = 300

  /// the radiance of the sun or moon disk drawn in the default sky, none behind a stage dome or beside a stage sun
  func skyDisk(_ light: LightSettings, iblEnabled: Bool) -> SIMD4<Float>
  {
    let weight = authoredSunDirection == nil && dome == nil ? 1 : 1 - environment.domeWeight
    guard iblEnabled, weight > 0, atmosphere.planet == nil else { return .zero }

    // the limb darkening in the shader averages 0.8 over the disk
    let sine = sin(max(effectiveSunAngle(light) * 0.5, 1e-4))
    let radiance = skyLight(light).irradiance * weight / (.pi * sine * sine * 0.8)
    return SIMD4(radiance * min(1, Self.skyDiskCeiling / max(radiance.max(), 1e-6)), 1)
  }

  /// the sun height of the stage's own sun unless the hud sliders replace it
  func effectiveSunHeight(_ light: LightSettings) -> Float
  {
    guard !light.overridesStageSun, let authored = authoredSunDirection else { return light.sunHeight }
    let elevation = asin(min(max(Akari.Math.dot(Akari.Math.normalize(authored), stageUp), -1), 1)) * 180 / .pi
    return min(max(elevation / 75 - 0.01, 0.01), 1)
  }

  /// the sun disk's angular diameter from the stage's distant light or dome unless the hud sliders replace it
  func effectiveSunAngle(_ light: LightSettings) -> Float
  {
    guard !light.overridesStageSun, !light.overridesSunAngle else { return light.sunAngle }
    if let distantSun = environment.distantSun { return distantSun.angle }
    if let sun = dome?.sun, sun.angle > 0 { return sun.angle }
    return light.sunAngle
  }

  /// where the stage's sun comes from, a rect light far outside the scene or the dome's file
  enum StageSun: Equatable
  {
    case none
    case rect(LightKey)
    case dome(String)
  }

  /// starts the hud sun sliders where the stage authored its sun, on the first frame each stage sun shows
  func adoptAuthoredSun()
  {
    guard let authored = authoredSunDirection else { return }

    let sun: StageSun = environment.rectSunKey.map { .rect($0) } ?? dome.map { .dome($0.file) } ?? .none
    guard sun != environment.authoredSun else { return }

    environment.authoredSun = sun
    let elevation = asin(min(max(Akari.Math.dot(authored, stageUp), -1), 1)) * 180 / .pi
    onAuthoredSun?(min(max(elevation / 75 - 0.01, 0.01), 1), environment.distantSun?.angle ?? LightSettings.realSunAngle)
  }
}
