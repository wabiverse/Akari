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
  /// The properties akari adds to usd prims. The world's properties sit on the stage's render settings.
  struct Properties: Usd.Namespace
  {
    public static let namespace = "akari"

    /// Turns the fog on or off.
    public let volumetrics = Usd.Property<Bool?>()
    /// A light that always keeps full quality shadows.
    public let hero = Usd.Property<Bool?>()
    /// A skel animation whose root joint carries the character through the world.
    public let rootMotion = Usd.Property<Bool?>()
    /// The clip beside this one that moves the joints this one leaves out, such as the fingers of an empty hand. It
    /// loops on its own.
    public let under = Usd.Property<String?>()
    /// Whether a skeleton's feet stay where they stand while a game plays, which they do unless this turns it off.
    public let plantsFeet = Usd.Property<Bool?>()
    public let sun = Sun()
    public let clouds = Clouds()
    public let volume = Volume()
    public let light = Light()
    public let game = Game()
    public let cloth = Cloth()
    public let title = Title()
    public let audio = Audio()

    public init()
    {}

    /// What a prim does while a game runs.
    public struct Game: Usd.Namespace
    {
      /// The game engine class that runs the prim, which is either a swift behavior or one of the engine's own classes.
      public let behavior = Usd.Property<Tf.Token?>()
      /// The name of a place that play can start from, which is where this prim stands and the way it faces.
      public let start = Usd.Property<String?>()
      /// The prim a follow camera stays behind.
      public let target = Usd.RelationshipKey()
      /// How fast the behavior moves or turns, in meters or degrees per second.
      public let speed = Usd.Property<Float?>()
      /// The upward speed a jump starts with, in meters per second.
      public let jump = Usd.Property<Float?>()
      /// Whether the arrow keys walk a player the way the letter keys do. False leaves them to the game.
      public let arrows = Usd.Property<Bool?>()
      /// Whether the keys walk a player at all. It is false for a player that only a script moves.
      public let keyed = Usd.Property<Bool?>()
      /// How far a follow camera stays from its target, in meters.
      public let distance = Usd.Property<Float?>()
      /// How far above its target a follow camera aims, in meters.
      public let height = Usd.Property<Float?>()
      /// The model that a game put here as it ran, as its file and then the prim in it between angle brackets when it
      /// isn't the file's default one.
      public let spawned = Usd.Property<String?>()
      /// Whether others are stopped by the prim as the game starts, which they are unless it says otherwise.
      public let solid = Usd.Property<Bool?>()
      /// Whether physics carries the bones of the rig it wears from the start, for someone who lies dead.
      public let limp = Usd.Property<Bool?>()
      public let save = Save()

      public init()
      {}
    }

    /// What a saved game keeps besides the prims it changed, on a prim of its own.
    public struct Save: Usd.Namespace
    {
      /// How long the game had been played, in seconds.
      public let time = Usd.Property<Double?>()
      /// The numbers the game remembers, as a name for each value.
      public let names = Usd.Property<Vt.TokenArray?>()
      public let values = Usd.Property<Vt.DoubleArray?>()

      public init()
      {}
    }

    /// Words, a picture or a color laid over the camera's finished frame.
    public struct Title: Usd.Namespace
    {
      /// What it shows, which is Text, Image or Color. A prim without it is no title.
      public let kind = Usd.Property<Tf.Token?>()
      public let text = Usd.Property<String?>()
      /// The font's family. The system's font is used without one.
      public let font = Usd.Property<String?>()
      /// How heavy the letters are: Light, Regular, Medium or Bold.
      public let weight = Usd.Property<Tf.Token?>()
      /// How tall the capitals or the picture are, as a share of the frame's height.
      public let size = Usd.Property<Float?>()
      /// The extra room between letters, as a share of their height.
      public let tracking = Usd.Property<Float?>()
      /// Where its middle sits, from 0 at the left to 1 at the right.
      public let x = Usd.Property<Float?>()
      /// Where its middle sits, from 0 at the bottom to 1 at the top.
      public let y = Usd.Property<Float?>()
      public let color = Usd.Property<Pixar.GfVec3f?>()
      public let opacity = Usd.Property<Float?>()

      public init()
      {}
    }

    /// How a sound on the stage is heard.
    public struct Audio: Usd.Namespace
    {
      /// How close the camera hears it at its full loudness, in meters. It gets quieter from there on.
      public let reach = Usd.Property<Float?>()

      public init()
      {}
    }

    /// What a light shows besides the light it gives.
    public struct Light: Usd.Namespace
    {
      /// Whether the camera sees the light itself. A dome hidden from the camera still lights the scene.
      public let cameraVisible = Usd.Property<Bool?>()
      /// False hides the light itself from what is seen through glass, but it still lights what lies behind the glass.
      public let refractionVisible = Usd.Property<Bool?>()
      /// False leaves the light out of the light probes' bounce, for lights that move every frame.
      public let probes = Usd.Property<Bool?>()

      public init()
      {}
    }

    /// The default sky's sun.
    public struct Sun: Usd.Namespace
    {
      /// This goes from -1 at midnight to 1 at noon.
      public let height = Usd.Property<Float?>()
      /// The size of the disk, in degrees.
      public let angle = Usd.Property<Float?>()
      /// Turns the sun and moon around the up axis, in degrees. Zero keeps the sky's own bearing.
      public let azimuth = Usd.Property<Float?>()
      /// How far the moon is above the horizon at midnight, in degrees.
      public let moonHeight = Usd.Property<Float?>()
      /// How bright the moon and the sky it lights are. One is a full moon.
      public let moonStrength = Usd.Property<Float?>()
      /// The temperature of the moon's light, in kelvin.
      public let moonTemperature = Usd.Property<Float?>()

      public init()
      {}
    }

    /// The layer of cloud over the default sky.
    public struct Clouds: Usd.Namespace
    {
      /// Turns the clouds on or off.
      public let enable = Usd.Property<Bool?>()
      /// How much of the sky they cover, from 0 to 1.
      public let coverage = Usd.Property<Float?>()
      /// How high they float, in kilometers.
      public let altitude = Usd.Property<Float?>()
      /// How wide a cloud is, in kilometers.
      public let size = Usd.Property<Float?>()
      /// How thick a cloud is to look through.
      public let density = Usd.Property<Float?>()
      /// How soft their edges are, from 0 to 1.
      public let softness = Usd.Property<Float?>()
      /// How far the wind has torn them into streaks.
      public let tear = Usd.Property<Float?>()
      /// How far the wind has carried them, in kilometers.
      public let drift = Usd.Property<Float?>()
      /// How much of their shadow they throw over the stage, from 0 to 1.
      public let shadows = Usd.Property<Float?>()
      /// How bright the higher cloud above them is where it shows through, from none at 0.
      public let glow = Usd.Property<Float?>()
      /// How much fine billow they have when seen up close, from the soft layer at 0 to ragged heaps at 1.
      public let detail = Usd.Property<Float?>()

      public init()
      {}
    }

    /// The fog.
    public struct Volume: Usd.Namespace
    {
      /// The density per meter.
      public let density = Usd.Property<Float?>()
      public let anisotropy = Usd.Property<Float?>()
      /// The distance in meters.
      public let maxDistance = Usd.Property<Float?>()

      public init()
      {}
    }
  }
}

public extension Akari
{
  /// The per prim attributes in the `primvars:ri:attributes` namespace that mean the same thing to akari, since usdlux
  /// has no camera visibility of its own.
  struct RenderManAttributes: Usd.Namespace
  {
    public static let namespace = "primvars:ri:attributes"

    public let visibility = Visibility()

    public init()
    {}

    public struct Visibility: Usd.Namespace
    {
      /// Zero hides the prim from the camera.
      public let camera = Usd.Property<Int32?>()

      public init()
      {}
    }
  }
}

public extension Akari
{
  /// The light inputs in the `inputs:ri:light` namespace that mean the same thing to akari.
  struct RenderManLight: Usd.Namespace
  {
    public static let namespace = "inputs:ri:light"

    /// False leaves the light out of what is seen through glass.
    public let visibleInRefractionPath = Usd.Property<Bool?>()

    public init()
    {}
  }
}

public extension Akari
{
  /// Akari's light settings spelled as primvars. The renderer reads these before the plain akari ones.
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
  /// The sky and fog a stage authors on its render settings prim. Each value is nil for what it leaves to the render
  /// settings.
  struct StageWorld: Equatable, Sendable
  {
    public var sunHeight: Float?
    /// The azimuth in degrees.
    public var sunAngle: Float?
    /// The azimuth in degrees.
    public var sunAzimuth: Float?
    /// How high the moon rides at midnight, in degrees.
    public var moonHeight: Float?
    public var moonStrength: Float?
    /// The temperature in kelvin.
    public var moonTemperature: Float?
    public var density: Float?
    public var anisotropy: Float?
    public var maxDistance: Float?
    /// Whether the stage turns the fog on or off. It is nil when the stage leaves that to the render settings.
    public var volumetrics: Bool?
    /// Whether the stage turns the clouds on or off. It is nil when the stage leaves that to the render settings.
    public var clouds: Bool?
    public var cloudCoverage: Float?
    /// The altitude in kilometers.
    public var cloudAltitude: Float?
    /// The size in kilometers.
    public var cloudSize: Float?
    public var cloudDensity: Float?
    public var cloudSoftness: Float?
    public var cloudTear: Float?
    /// The drift in kilometers.
    public var cloudDrift: Float?
    public var cloudShadows: Float?
    public var cloudGlow: Float?
    public var cloudDetail: Float?
    /// Every other render setting the prim authors, by its akari key, laid over the render settings.
    public var settings: [String: RenderEngine.HydraSetting.Value] = [:]

    /// The keys the world reads as its own sky and fog, which a stage sun gives way to.
    private static let skyAndFog: Set<String> = [
      "akari:sun:height",
      "akari:sun:angle",
      "akari:sun:azimuth",
      "akari:sun:moonHeight",
      "akari:sun:moonStrength",
      "akari:sun:moonTemperature",
      "akari:volume:density",
      "akari:volume:anisotropy",
      "akari:volume:maxDistance",
      "akari:volumetrics",
      "akari:clouds:enable",
      "akari:clouds:coverage",
      "akari:clouds:altitude",
      "akari:clouds:size",
      "akari:clouds:density",
      "akari:clouds:softness",
      "akari:clouds:tear",
      "akari:clouds:drift",
      "akari:clouds:shadows",
      "akari:clouds:glow",
      "akari:clouds:detail",
    ]

    public init()
    {}

    /// Builds the world from the values a render settings prim authors, by attribute name, the way hydra hands them
    /// over.
    public init(_ values: [String: RenderEngine.HydraSetting.Value])
    {
      sunHeight = values["akari:sun:height"]?.number
      sunAngle = values["akari:sun:angle"]?.number
      sunAzimuth = values["akari:sun:azimuth"]?.number
      moonHeight = values["akari:sun:moonHeight"]?.number
      moonStrength = values["akari:sun:moonStrength"]?.number
      moonTemperature = values["akari:sun:moonTemperature"]?.number
      density = values["akari:volume:density"]?.number
      anisotropy = values["akari:volume:anisotropy"]?.number
      maxDistance = values["akari:volume:maxDistance"]?.number
      volumetrics = values["akari:volumetrics"]?.flag
      clouds = values["akari:clouds:enable"]?.flag
      cloudCoverage = values["akari:clouds:coverage"]?.number
      cloudAltitude = values["akari:clouds:altitude"]?.number
      cloudSize = values["akari:clouds:size"]?.number
      cloudDensity = values["akari:clouds:density"]?.number
      cloudSoftness = values["akari:clouds:softness"]?.number
      cloudTear = values["akari:clouds:tear"]?.number
      cloudDrift = values["akari:clouds:drift"]?.number
      cloudShadows = values["akari:clouds:shadows"]?.number
      cloudGlow = values["akari:clouds:glow"]?.number
      cloudDetail = values["akari:clouds:detail"]?.number

      settings = values.filter { !Self.skyAndFog.contains($0.key) && RenderEngine.HydraSetting.named($0.key) != nil }
    }

    /// Reads the world at `timeCode` from the prim at `settings`.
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
      moonHeight = Self.number(akari.sun.moonHeight, at: time)
      moonStrength = Self.number(akari.sun.moonStrength, at: time)
      moonTemperature = Self.number(akari.sun.moonTemperature, at: time)
      density = Self.number(akari.volume.density, at: time)
      anisotropy = Self.number(akari.volume.anisotropy, at: time)
      maxDistance = Self.number(akari.volume.maxDistance, at: time)
      volumetrics = prim.at(timeCode).akari.volumetrics
      clouds = prim.at(timeCode).akari.clouds.enable
      cloudCoverage = Self.number(akari.clouds.coverage, at: time)
      cloudAltitude = Self.number(akari.clouds.altitude, at: time)
      cloudSize = Self.number(akari.clouds.size, at: time)
      cloudDensity = Self.number(akari.clouds.density, at: time)
      cloudSoftness = Self.number(akari.clouds.softness, at: time)
      cloudTear = Self.number(akari.clouds.tear, at: time)
      cloudDrift = Self.number(akari.clouds.drift, at: time)
      cloudShadows = Self.number(akari.clouds.shadows, at: time)
      cloudGlow = Self.number(akari.clouds.glow, at: time)
      cloudDetail = Self.number(akari.clouds.detail, at: time)

      // The rest of the akari attributes come over as the kinds hydra hands a render delegate.
      for authored in Pixar.HdAkariRenderSettingValues(stage, settings, timeCode)
      {
        let key = String(authored.name)
        guard !Self.skyAndFog.contains(key), RenderEngine.HydraSetting.named(key) != nil else { continue }

        self.settings[key] = RenderEngine.HydraSetting.Value(kind: authored.kind,
                                                             numbers: SIMD3(authored.x, authored.y, authored.z),
                                                             text: String(authored.text))
      }
    }

    private static let blended: [WritableKeyPath<StageWorld, Float?> & Sendable] = [
      \.sunHeight,
      \.sunAngle,
      \.sunAzimuth,
      \.moonHeight,
      \.moonStrength,
      \.moonTemperature,
      \.density,
      \.anisotropy,
      \.maxDistance,
      \.cloudCoverage,
      \.cloudAltitude,
      \.cloudSize,
      \.cloudDensity,
      \.cloudSoftness,
      \.cloudTear,
      \.cloudDrift,
      \.cloudShadows,
      \.cloudGlow,
      \.cloudDetail,
    ]

    /// Returns the world `share` of the way toward another. Every number both of them author is blended, and the rest
    /// comes from whichever is nearer.
    public func mixed(toward other: StageWorld,
                      by share: Float) -> StageWorld
    {
      guard share > 0 else { return self }
      guard share < 1 else { return other }

      var out = share < 0.5 ? self : other
      for key in Self.blended
      {
        if let a = self[keyPath: key], let b = other[keyPath: key] { out[keyPath: key] = a + (b - a) * share }
      }
      for (name, a) in settings
      {
        switch (a, other.settings[name])
        {
          case let (.float(a), .float(b)):
            out.settings[name] = .float(a + (b - a) * share)
          case let (.vector(a), .vector(b)):
            out.settings[name] = .vector(a + (b - a) * Double(share))
          default:
            break
        }
      }
      return out
    }

    /// Returns a light's camera and glass visibility at a frame. Akari's own attributes win over the `ri:` ones, the
    /// way the renderer reads them.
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

    /// Reads a float, or a double from a file that authored one.
    private static func number(_ attribute: Usd.Attribute,
                               at time: Usd.TimeCode) -> Float?
    {
      guard attribute.isValid else { return nil }
      return attribute.get(Float.self, at: time) ?? attribute.get(Double.self, at: time).map { Float($0) }
    }

    /// The prim that holds the world, or nil while the stage has none. The prim the stage names as its render settings
    /// comes first, then the places akari authored the world before the stage named one.
    public static func settingsPath(_ stage: UsdStage) -> Sdf.Path?
    {
      let named = String(Pixar.HdAkariStageRenderSettingsPath(stage))
      let candidates = (named.isEmpty ? [] : [Sdf.Path(named)]) + [
        Sdf.Path("/World/RenderSettings"),
        newSettingsPath(stage),
      ]
      return candidates.first { stage.GetPrimAtPath($0).IsValid() }
    }

    /// Where the world is authored on a stage without one, which is under its default prim so it travels with it.
    public static func newSettingsPath(_ stage: UsdStage) -> Sdf.Path
    {
      let root = stage.GetDefaultPrim()
      return Sdf.Path((root.IsValid() ? root.GetPath().string : "") + "/RenderSettings")
    }

    /// Puts the authored sky over `light`.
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

      // This turns the default sky, and turns a stage sun only once the sun height replaces it.
      if let sunAzimuth
      {
        light.sunAzimuth = sunAzimuth * .pi / 180
      }
      if let moonHeight { light.highestMoon = min(max(moonHeight, 0), 85) }
      if let moonStrength { light.moonStrength = max(moonStrength, 0) }
      if let moonTemperature { light.moonTemperature = min(max(moonTemperature, 1000), 10000) }

      if let clouds { light.clouds.enabled = clouds }
      if let cloudCoverage { light.clouds.coverage = cloudCoverage }
      if let cloudAltitude { light.clouds.altitude = cloudAltitude }
      if let cloudSize { light.clouds.size = cloudSize }
      if let cloudDensity { light.clouds.density = cloudDensity }
      if let cloudSoftness { light.clouds.softness = cloudSoftness }
      if let cloudTear { light.clouds.tear = cloudTear }
      if let cloudDrift { light.clouds.drift = cloudDrift }
      if let cloudShadows { light.clouds.shadows = cloudShadows }
      if let cloudGlow { light.clouds.glow = max(cloudGlow, 0) }
      if let cloudDetail { light.clouds.detail = min(max(cloudDetail, 0), 1) }
    }

    /// Puts the authored fog over `volume`.
    public func apply(to volume: inout VolumeSettings)
    {
      if let density { volume.density = density }
      if let anisotropy { volume.anisotropy = anisotropy }
      if let maxDistance { volume.maxDistance = maxDistance }
    }

    /// Puts everything the stage authors over `settings`, the render settings first and the sky and fog after them.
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
