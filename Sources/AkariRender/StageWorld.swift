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
import CxxStdlib
import Foundation
import HdAkari
import HydraKit

public extension Akari
{
  /// the properties akari adds to usd prims, the world's sit on the stage's render settings
  struct Properties: Usd.Namespace
  {
    public static let namespace = "akari"

    /// turns the fog on or off
    public let volumetrics = Usd.Property<Bool?>()
    /// a light that always keeps full quality shadows
    public let hero = Usd.Property<Bool?>()
    public let sun = Sun()
    public let volume = Volume()
    public let light = Light()

    public init()
    {}

    /// what a light shows besides the light it gives
    public struct Light: Usd.Namespace
    {
      /// whether the camera sees the light itself, a dome hidden from it still lights the scene
      public let cameraVisible = Usd.Property<Bool?>()
      /// false hides the light itself from what is seen through glass, it still lights what lies behind the glass
      public let refractionVisible = Usd.Property<Bool?>()
      /// false leaves the light out of the light probes' bounce, for lights that move every frame
      public let probes = Usd.Property<Bool?>()

      public init()
      {}
    }

    /// the default sky's sun
    public struct Sun: Usd.Namespace
    {
      /// from -1 at midnight to 1 at noon
      public let height = Usd.Property<Float?>()
      /// the size of the disk in degrees
      public let angle = Usd.Property<Float?>()
      /// turns the sun and moon around the up axis in degrees, zero keeps the sky's own bearing
      public let azimuth = Usd.Property<Float?>()

      public init()
      {}
    }

    /// the fog
    public struct Volume: Usd.Namespace
    {
      /// per meter
      public let density = Usd.Property<Float?>()
      public let anisotropy = Usd.Property<Float?>()
      /// in meters
      public let maxDistance = Usd.Property<Float?>()

      public init()
      {}
    }
  }
}

public extension Akari
{
  /// renderman's per prim attributes that mean the same thing to akari, usdlux has no camera visibility of its own
  struct RenderManAttributes: Usd.Namespace
  {
    public static let namespace = "primvars:ri:attributes"

    public let visibility = Visibility()

    public init()
    {}

    public struct Visibility: Usd.Namespace
    {
      /// zero hides the prim from the camera
      public let camera = Usd.Property<Int32?>()

      public init()
      {}
    }
  }
}

public extension Akari
{
  /// renderman's light inputs that mean the same thing to akari
  struct RenderManLight: Usd.Namespace
  {
    public static let namespace = "inputs:ri:light"

    /// false leaves the light out of what is seen through glass
    public let visibleInRefractionPath = Usd.Property<Bool?>()

    public init()
    {}
  }
}

public extension Akari
{
  /// akari's light settings spelled as primvars, the renderer reads these before the plain akari ones
  struct Primvars: Usd.Namespace
  {
    public static let namespace = "primvars:akari"

    public let light = Properties.Light()

    public init()
    {}
  }
}

public extension Usd.Properties
{
  var akari: Akari.Properties
  {
    .shared
  }

  var akariPrimvars: Akari.Primvars
  {
    .shared
  }

  var renderMan: Akari.RenderManAttributes
  {
    .shared
  }

  var renderManLight: Akari.RenderManLight
  {
    .shared
  }
}

public extension Akari
{
  /// the sky and fog a stage authors on its render settings prim, nil for what it leaves to the render settings
  struct StageWorld: Equatable, Sendable
  {
    public var sunHeight: Float?
    /// in degrees
    public var sunAngle: Float?
    /// in degrees
    public var sunAzimuth: Float?
    public var density: Float?
    public var anisotropy: Float?
    public var maxDistance: Float?
    /// whether the stage turns the fog on or off, nil when it leaves that to the render settings
    public var volumetrics: Bool?
    /// every other render setting the prim authors, by its akari key, laid over the render settings
    public var settings: [String: RenderEngine.HydraSetting.Value] = [:]

    /// the keys the world reads as its own sky and fog, which a stage sun gives way to
    private static let skyAndFog: Set<String> = [
      "akari:sun:height", "akari:sun:angle", "akari:sun:azimuth",
      "akari:volume:density", "akari:volume:anisotropy", "akari:volume:maxDistance",
      "akari:volumetrics",
    ]

    public init()
    {}

    /// the world from the values a render settings prim authors, by attribute name, the way hydra hands them over
    public init(_ values: [String: RenderEngine.HydraSetting.Value])
    {
      sunHeight = values["akari:sun:height"]?.number
      sunAngle = values["akari:sun:angle"]?.number
      sunAzimuth = values["akari:sun:azimuth"]?.number
      density = values["akari:volume:density"]?.number
      anisotropy = values["akari:volume:anisotropy"]?.number
      maxDistance = values["akari:volume:maxDistance"]?.number
      volumetrics = values["akari:volumetrics"]?.flag

      settings = values.filter { !Self.skyAndFog.contains($0.key) && RenderEngine.HydraSetting.named($0.key) != nil }
    }

    /// reads the world at `timeCode` from the prim at `settings`
    public init(_ stage: UsdStage,
                _ settings: Sdf.Path?,
                at timeCode: Double)
    {
      guard let settings else { return }

      let prim = stage.GetPrimAtPath(settings)
      guard prim.IsValid() else { return }

      let time = Usd.TimeCode(timeCode)
      let akari = prim.attributes.akari

      sunHeight = Self.number(akari.sun.height, at: time)
      sunAngle = Self.number(akari.sun.angle, at: time)
      sunAzimuth = Self.number(akari.sun.azimuth, at: time)
      density = Self.number(akari.volume.density, at: time)
      anisotropy = Self.number(akari.volume.anisotropy, at: time)
      maxDistance = Self.number(akari.volume.maxDistance, at: time)
      volumetrics = prim.at(timeCode).akari.volumetrics

      // the rest of the akari attributes come over as the kinds hydra hands a render delegate
      for authored in Pixar.HdAkariRenderSettingValues(stage, settings, timeCode)
      {
        let key = String(authored.name)
        guard !Self.skyAndFog.contains(key), RenderEngine.HydraSetting.named(key) != nil else { continue }

        self.settings[key] = RenderEngine.HydraSetting.Value(kind: authored.kind,
                                                             numbers: SIMD3(authored.x, authored.y, authored.z),
                                                             text: String(authored.text))
      }
    }

    /// a light's camera and glass visibility at a frame, akari's own wins over renderman's the way the renderer reads them
    public static func rayVisibility(_ prim: UsdPrim,
                                     _ time: Double) -> (camera: Bool, glass: Bool)
    {
      let keyed = prim.at(time)
      let renderManCamera: Int32? = keyed.renderMan.visibility.camera
      let primvarCamera: Bool? = keyed.akariPrimvars.light.cameraVisible
      let plainCamera: Bool? = keyed.akari.light.cameraVisible
      let camera: Bool = primvarCamera
        ?? plainCamera
        ?? renderManCamera.map { $0 != 0 }
        ?? true
      let glass: Bool = keyed.akariPrimvars.light.refractionVisible
        ?? keyed.akari.light.refractionVisible
        ?? keyed.renderManLight.visibleInRefractionPath
        ?? true
      return (camera, glass)
    }

    /// reads a float, or a double from a file that authored one
    private static func number(_ attribute: Usd.Attribute,
                               at time: Usd.TimeCode) -> Float?
    {
      guard attribute.isValid else { return nil }
      return attribute.get(Float.self, at: time) ?? attribute.get(Double.self, at: time).map { Float($0) }
    }

    /// the prim that holds the world, nil while the stage has none. the prim the stage names as its render settings comes
    /// first, then the places akari authored the world before the stage named one
    public static func settingsPath(_ stage: UsdStage) -> Sdf.Path?
    {
      let named = String(Pixar.HdAkariStageRenderSettingsPath(stage))
      let candidates = (named.isEmpty ? [] : [Sdf.Path(named)]) + [
        Sdf.Path("/World/RenderSettings"),
        newSettingsPath(stage),
      ]
      return candidates.first { stage.GetPrimAtPath($0).IsValid() }
    }

    /// where the world is authored on a stage without one, under its default prim so it travels with it
    public static func newSettingsPath(_ stage: UsdStage) -> Sdf.Path
    {
      let root = stage.GetDefaultPrim()
      return Sdf.Path((root.IsValid() ? root.GetPath().string : "") + "/RenderSettings")
    }

    /// puts the authored sky over `light`
    public func apply(to light: inout LightSettings)
    {
      if let sunHeight
      {
        light.sunHeight = min(max(sunHeight, -1), 1)
        light.overridesStageSun = true
      }

      if let sunAngle
      {
        light.sunAngle = min(max(sunAngle, 0), 180) * .pi / 180
        light.overridesSunAngle = true
      }

      // turns the default sky, and a stage sun only once the sun height replaces it
      if let sunAzimuth
      {
        light.sunAzimuth = sunAzimuth * .pi / 180
      }
    }

    /// puts the authored fog over `volume`
    public func apply(to volume: inout VolumeSettings)
    {
      if let density { volume.density = density }
      if let anisotropy { volume.anisotropy = anisotropy }
      if let maxDistance { volume.maxDistance = maxDistance }
    }

    /// puts everything the stage authors over `settings`, the render settings first and the sky and fog after them
    public func apply(to settings: inout RenderSettings)
    {
      RenderEngine.HydraSetting.apply(self.settings, to: &settings)
      apply(to: &settings.light)
      apply(to: &settings.volume)

      if let volumetrics
      {
        if volumetrics { settings.features.insert(.volumetrics) } else { settings.features.remove(.volumetrics) }
      }
    }
  }
}
