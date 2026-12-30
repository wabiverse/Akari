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

public extension Akari.RenderEngine
{
  /// A render setting keyed by its akari token, which is the name hydra hosts edit it by and the attribute the stage's
  /// render settings prim authors it as.
  struct HydraSetting: Sendable
  {
    /// A setting's value in the kinds that hydra hosts and the stage hold: a check box, a whole number, a number, text,
    /// and three numbers.
    public enum Value: Equatable, Sendable
    {
      case flag(Bool)
      case int(Int)
      case float(Float)
      case string(String)
      case vector(SIMD3<Double>)

      /// A value handed across from c++ as its kind code, three numbers and text, which are the kinds `report` hands
      /// out.
      public init(kind: Int32,
                  numbers: SIMD3<Double>,
                  text: String)
      {
        switch kind
        {
          case 0: self = .flag(numbers.x != 0)
          case 1: self = .int(Int(numbers.x.rounded()))
          case 2: self = .float(Float(numbers.x))
          case 4: self = .vector(numbers)
          default: self = .string(text)
        }
      }

      /// The kind code, three numbers and text that c++ is handed the value as.
      public var parts: (kind: Int32, numbers: SIMD3<Double>, text: String)
      {
        switch self
        {
          case let .flag(on): (0, SIMD3<Double>(on ? 1 : 0, 0, 0), "")
          case let .int(n): (1, SIMD3<Double>(Double(n), 0, 0), "")
          case let .float(x): (2, SIMD3<Double>(Double(x), 0, 0), "")
          case let .string(text): (3, SIMD3<Double>.zero, text)
          case let .vector(v): (4, v, "")
        }
      }

      /// Reads the value as true or false. A number is true when it isn't zero.
      public var flag: Bool
      {
        switch self
        {
          case let .flag(on): on
          case let .int(n): n != 0
          case let .float(x): x != 0
          case let .string(text): [
              "1",
              "true",
              "on",
              "yes",
            ].contains(text.lowercased())
          case let .vector(v): v != .zero
        }
      }

      /// Reads the value as a number, or nil when the text isn't one.
      public var number: Float?
      {
        switch self
        {
          case let .flag(on): on ? 1 : 0
          case let .int(n): Float(n)
          case let .float(x): x
          case let .string(text): Float(text)
          case .vector: nil
        }
      }

      /// Reads the value as text.
      public var text: String
      {
        switch self
        {
          case let .flag(on): on ? "true" : "false"
          case let .int(n): String(n)
          case let .float(x): String(x)
          case let .string(text): text
          case let .vector(v): "\(v.x) \(v.y) \(v.z)"
        }
      }

      /// Reads the value as three numbers. A single number fills all three.
      public var numbers: SIMD3<Double>?
      {
        switch self
        {
          case let .vector(v): return v
          default:
            guard let x = number else { return nil }
            return SIMD3(repeating: Double(x))
        }
      }
    }

    public let key: String
    public let name: String
    /// The usd value type the stage authors the setting as, such as float or token.
    public let type: String
    public let get: @Sendable (RenderSettings) -> Value
    public let set: @Sendable (inout RenderSettings, Value) -> Void

    /// Every setting akari reads from a hydra host or the stage, with quality first since picking a tier resets the
    /// features.
    public static let all: [HydraSetting] = [
      choice("akari:quality",
             "Quality",
             RenderQuality.allCases,
             \.quality)
      { settings, quality in
        settings.quality = quality
        settings.features = RenderSettings.features(for: quality)
      },
      feature("akari:feature:ibl", "Image Based Lighting", .imageBasedLighting),
      feature("akari:feature:probes", "Light Probes", .lightProbes),
      feature("akari:feature:shadows", "Shadows", .shadowMaps),
      feature("akari:feature:ssr", "Screen Space Reflections", .screenSpaceReflections),
      feature("akari:feature:ssgi", "Screen Space GI", .screenSpaceGI),
      feature("akari:feature:taa", "Temporal AA", .temporalAA),
      feature("akari:feature:bloom", "Bloom", .bloom),
      feature("akari:feature:dof", "Depth of Field", .depthOfField),
      feature("akari:feature:volumes", "Volumetrics", .volumetrics),
      feature("akari:feature:raytracing", "Ray Tracing", .hardwareRayTracing),
      feature("akari:feature:dynamicResolution", "Dynamic Resolution", .dynamicResolution),
      feature("akari:feature:motionBlur", "Motion Blur", .motionBlur),
      flag("akari:sky", "Sky", \.light.showsSky),
      flag("akari:sun:override", "Override Stage Sun", \.light.overridesStageSun),
      number("akari:sun:height", "Sun Height (-1 to 1)", \.light.sunHeight) { min(max($0, -1), 1) },
      HydraSetting(key: "akari:sun:angle",
                   name: "Sun Angle (degrees)",
                   type: "float",
                   get: { .float($0.light.sunAngle * 180 / .pi) },
                   set: { settings, value in
                     if let degrees = value.number { settings.light.sunAngle = min(max(degrees, 0), 180) * .pi / 180 }
                   }),
      HydraSetting(key: "akari:sun:azimuth",
                   name: "Sun Azimuth (degrees)",
                   type: "float",
                   get: { .float($0.light.sunAzimuth * 180 / .pi) },
                   set: { settings, value in
                     if let degrees = value.number { settings.light.sunAzimuth = min(max(degrees, -180), 180) * .pi / 180 }
                   }),
      number("akari:sun:moonHeight", "Moon Height (degrees)", \.light.highestMoon) { min(max($0, 0), 85) },
      number("akari:sun:moonStrength", "Moon Strength", \.light.moonStrength) { max($0, 0) },
      number("akari:sun:moonTemperature", "Moon Temperature (kelvin)", \.light.moonTemperature) { min(max($0, 1000), 10000) },
      flag("akari:clouds:enable", "Clouds", \.light.clouds.enabled),
      number("akari:clouds:coverage", "Cloud Coverage (0 to 1)", \.light.clouds.coverage) { min(max($0, 0), 1) },
      number("akari:clouds:altitude", "Cloud Altitude (kilometers)", \.light.clouds.altitude) { max($0, 0.05) },
      number("akari:clouds:size", "Cloud Size (kilometers)", \.light.clouds.size) { max($0, 0.05) },
      number("akari:clouds:density", "Cloud Density", \.light.clouds.density) { max($0, 0) },
      number("akari:clouds:softness", "Cloud Softness (0 to 1)", \.light.clouds.softness) { min(max($0, 0), 1) },
      number("akari:clouds:tear", "Cloud Tear", \.light.clouds.tear) { max($0, 0) },
      number("akari:clouds:drift", "Cloud Drift (kilometers)", \.light.clouds.drift) { $0 },
      number("akari:clouds:shadows", "Cloud Shadows (0 to 1)", \.light.clouds.shadows) { min(max($0, 0), 1) },
      number("akari:clouds:glow", "Cloud Glow", \.light.clouds.glow) { max($0, 0) },
      number("akari:clouds:detail", "Cloud Detail (0 to 1)", \.light.clouds.detail) { min(max($0, 0), 1) },
      flag("akari:lightning:enable", "Lightning", \.light.lightning.enabled),
      number("akari:lightning:rate", "Lightning Rate (strikes a minute)", \.light.lightning.rate) { min(max($0, 0), 50) },
      number("akari:lightning:strength", "Lightning Strength", \.light.lightning.strength) { max($0, 0) },
      degrees("akari:lightning:azimuth",
              "Lightning Azimuth (degrees)",
              \.light.lightning.azimuth,
              in: -180 ... 180),
      degrees("akari:lightning:spread",
              "Lightning Spread (degrees)",
              \.light.lightning.spread,
              in: 0 ... 180),
      color("akari:sky:color", "Sky Color", \.light.skyColor),
      number("akari:sky:light", "Sky Light", \.light.skyLight) { max($0, 0) },
      choice("akari:viewTransform",
             "View Transform",
             Akari.Color.ViewTransform.allCases,
             \.color.viewTransform),
      choice("akari:look",
             "Look",
             Akari.Color.Look.allCases,
             \.color.look),
      number("akari:exposure", "Exposure", \.color.exposure) { $0 },
      number("akari:gamma", "Gamma", \.color.gamma) { max($0, 0.01) },
      flag("akari:autoExposure:enable", "Auto Exposure", \.autoExposure.enabled),
      number("akari:autoExposure:strength", "Auto Exposure Strength", \.autoExposure.strength) { min(max($0, 0), 1) },
      number("akari:autoExposure:speed", "Auto Exposure Speed", \.autoExposure.speed) { max($0, 0) },
      number("akari:autoExposure:minimum", "Auto Exposure Minimum (stops)", \.autoExposure.minimum) { min(max($0, -16), 16) },
      number("akari:autoExposure:maximum", "Auto Exposure Maximum (stops)", \.autoExposure.maximum) { min(max($0, -16), 16) },
      choice("akari:upscaler",
             "Upscaler",
             Upscaler.allCases,
             \.upscaler),
      number("akari:sharpening", "Sharpening", \.sharpening) { min(max($0, 0), 1) },
      flag("akari:frameGeneration", "Frame Generation", \.generatesFrames),
      number("akari:supersampling", "Supersampling (1, 1.33, 1.5, 2)", \.supersampling) { RenderSettings.supersamplingStep($0) },
      whole("akari:samples", "Viewport Samples", \.samples) { max($0, 1) },
      whole("akari:renderSamples", "Render Samples", \.renderSamples) { max($0, 1) },
      whole("akari:subdivision", "Viewport Max Subdivision", \.subdivision) { min(max($0, 0), 8) },
      whole("akari:renderSubdivision", "Render Max Subdivision", \.renderSubdivision) { min(max($0, 0), 8) },
      whole("akari:targetFrameRate", "Target Frame Rate", \.targetFrameRate) { min(max($0, 1), 240) },
      whole("akari:cloudSteps", "Cloud March Steps", \.planetCloudMarchSteps) { min(max($0, 1), 256) },
      whole("akari:renderCloudSteps", "Render Cloud March Steps", \.renderPlanetCloudMarchSteps) { min(max($0, 1), 256) },
      number("akari:shadow:lodBias", "Shadow Clipmap LOD Bias", \.light.shadow.levelLodBias) { min(max($0, -8), 8) },
      number("akari:shadow:maxDistance", "Shadow Max Distance (meters)", \.light.shadow.maxDistance) { max($0, 0.1) },
      flag("akari:shadow:streamPages", "Stream Shadow Pages", \.streamsShadowPages),
      number("akari:ssr:maxRoughness", "Reflection Max Roughness", \.reflection.maxRoughness) { min(max($0, 0), 1) },
      number("akari:bloom:threshold", "Bloom Threshold", \.bloom.threshold) { max($0, 0) },
      number("akari:bloom:smoothness", "Bloom Smoothness", \.bloom.smoothness) { min(max($0, 0), 1) },
      number("akari:bloom:maximum", "Bloom Maximum", \.bloom.maximum) { max($0, 0) },
      number("akari:bloom:strength", "Bloom Strength", \.bloom.strength) { max($0, 0) },
      number("akari:bloom:saturation", "Bloom Saturation", \.bloom.saturation) { max($0, 0) },
      color("akari:bloom:tint", "Bloom Tint", \.bloom.tint),
      number("akari:bloom:streaks", "Bloom Streaks", \.bloom.streaks) { max($0, 0) },
      number("akari:bloom:ghosts", "Bloom Ghosts", \.bloom.ghosts) { max($0, 0) },
      number("akari:vignette:strength", "Vignette Strength", \.vignette.strength) { min(max($0, 0), 1) },
      number("akari:vignette:softness", "Vignette Softness", \.vignette.softness) { min(max($0, 0.01), 1) },
      text("akari:dof:focusObject", "Focus Object", \.depthOfField.focusObject),
      point("akari:dof:focusPoint", "Focus Point", \.depthOfField.focusPoint),
      number("akari:dof:maxSize", "Depth of Field Max Size (pixels)", \.depthOfField.maxSize) { max($0, 1) },
      flag("akari:volume:shadows", "Volume Shadows", \.volume.shadows),
      number("akari:volume:hazeStart", "Haze Start (meters)", \.volume.hazeStart) { max($0, 0) },
    ]

    /// Returns the setting with `key`, or nil for one akari doesn't own.
    public static func named(_ key: String) -> HydraSetting?
    {
      byKey[key]
    }

    /// Lays `values` over `settings` in the order of `all`, so a quality tier lands before the features it resets.
    public static func apply(_ values: [String: Value],
                             to settings: inout RenderSettings)
    {
      guard !values.isEmpty else { return }

      for setting in all
      {
        if let value = values[setting.key] { setting.set(&settings, value) }
      }
    }

    private static let byKey = Dictionary(uniqueKeysWithValues: all.map { ($0.key, $0) })

    private static func feature(_ key: String,
                                _ name: String,
                                _ feature: RenderFeatures) -> HydraSetting
    {
      HydraSetting(key: key,
                   name: name,
                   type: "bool",
                   get: { .flag($0.features.contains(feature)) },
                   set: { settings, value in
                     if value.flag { settings.features.insert(feature) } else { settings.features.remove(feature) }
                   })
    }

    private static func flag(_ key: String,
                             _ name: String,
                             _ path: WritableKeyPath<RenderSettings, Bool> & Sendable) -> HydraSetting
    {
      HydraSetting(key: key,
                   name: name,
                   type: "bool",
                   get: { .flag($0[keyPath: path]) },
                   set: { $0[keyPath: path] = $1.flag })
    }

    private static func number(_ key: String,
                               _ name: String,
                               _ path: WritableKeyPath<RenderSettings, Float> & Sendable,
                               _ clamp: @escaping @Sendable (Float) -> Float) -> HydraSetting
    {
      HydraSetting(key: key,
                   name: name,
                   type: "float",
                   get: { .float($0[keyPath: path]) },
                   set: { settings, value in
                     if let x = value.number, x.isFinite { settings[keyPath: path] = clamp(x) }
                   })
    }

    /// An angle the stage keeps in degrees and the settings in radians.
    private static func degrees(_ key: String,
                                _ name: String,
                                _ path: WritableKeyPath<RenderSettings, Float> & Sendable,
                                in range: ClosedRange<Float>) -> HydraSetting
    {
      HydraSetting(key: key,
                   name: name,
                   type: "float",
                   get: { .float($0[keyPath: path] * 180 / .pi) },
                   set: { settings, value in
                     guard let x = value.number, x.isFinite else { return }
                     settings[keyPath: path] = min(max(x, range.lowerBound), range.upperBound) * .pi / 180
                   })
    }

    private static func whole(_ key: String,
                              _ name: String,
                              _ path: WritableKeyPath<RenderSettings, Int> & Sendable,
                              _ clamp: @escaping @Sendable (Int) -> Int) -> HydraSetting
    {
      HydraSetting(key: key,
                   name: name,
                   type: "int",
                   get: { .int($0[keyPath: path]) },
                   set: { settings, value in
                     if let x = value.number, x.isFinite { settings[keyPath: path] = clamp(Int(x.rounded())) }
                   })
    }

    private static func text(_ key: String,
                             _ name: String,
                             _ path: WritableKeyPath<RenderSettings, String> & Sendable) -> HydraSetting
    {
      HydraSetting(key: key,
                   name: name,
                   type: "string",
                   get: { .string($0[keyPath: path]) },
                   set: { $0[keyPath: path] = $1.text })
    }

    private static func finite(_ v: SIMD3<Double>) -> Bool
    {
      v.x.isFinite
        && v.y.isFinite
        && v.z.isFinite
    }

    /// A color, authored as a color3f so other tools show it with a color picker.
    private static func color(_ key: String,
                              _ name: String,
                              _ path: WritableKeyPath<RenderSettings, SIMD3<Float>> & Sendable) -> HydraSetting
    {
      HydraSetting(key: key,
                   name: name,
                   type: "color3f",
                   get: { .vector(SIMD3<Double>($0[keyPath: path])) },
                   set: { settings, value in
                     if let v = value.numbers, finite(v) { settings[keyPath: path] = SIMD3<Float>(pointwiseMax(v, .zero)) }
                   })
    }

    /// A position in a prim's own space, authored as a point3d.
    private static func point(_ key: String,
                              _ name: String,
                              _ path: WritableKeyPath<RenderSettings, SIMD3<Double>> & Sendable) -> HydraSetting
    {
      HydraSetting(key: key,
                   name: name,
                   type: "point3d",
                   get: { .vector($0[keyPath: path]) },
                   set: { settings, value in
                     if let v = value.numbers, finite(v) { settings[keyPath: path] = v }
                   })
    }

    /// A pick from an enum, shown as text listing the choices, and matched on the raw value or on the label ignoring
    /// case and spaces.
    private static func choice<T: RawRepresentable<String> & CustomStringConvertible & Sendable>(
      _ key: String,
      _ name: String,
      _ cases: [T],
      _ path: WritableKeyPath<RenderSettings, T> & Sendable,
      apply: (@Sendable (inout RenderSettings, T) -> Void)? = nil
    ) -> HydraSetting
    {
      let squash: @Sendable (String) -> String = { $0.lowercased().filter { !$0.isWhitespace } }
      // A long list of choices would stretch the host's dialog, so those show only the name.
      let label = cases.count > 6 ? name : "\(name) (\(cases.map(\.rawValue).joined(separator: ", ")))"

      return HydraSetting(key: key,
                          name: label,
                          type: "token",
                          get: { .string($0[keyPath: path].rawValue) },
                          set: { settings, value in
                            let wanted = squash(value.text)
                            guard let picked = cases.first(where: { squash($0.rawValue) == wanted || squash($0.description) == wanted }) else { return }
                            if let apply { apply(&settings, picked) } else { settings[keyPath: path] = picked }
                          })
    }
  }

  /// Returns the live value of the hydra setting `key`, or nil for one akari doesn't own.
  func hydraSetting(_ key: String) -> HydraSetting.Value?
  {
    HydraSetting.named(key)?.get(settings)
  }

  /// Edits the hydra setting `key`. Returns false for one akari doesn't own.
  @discardableResult
  func setHydraSetting(_ key: String,
                       _ value: HydraSetting.Value) -> Bool
  {
    guard let setting = HydraSetting.named(key) else { return false }

    // Hydra replays every setting when a renderer starts, so an unchanged one must not rebuild the graph.
    let current = settings
    var edited = current
    setting.set(&edited, value)
    if setting.get(edited) != setting.get(current) { settings = edited }
    return true
  }
}
