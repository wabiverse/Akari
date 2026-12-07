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
import AkariRender

public extension Akari.RenderEngine
{
  /// a render setting hydra hosts like usdview list and edit, keyed by its hydra token
  struct HydraSetting: Sendable
  {
    /// a setting's value in the four kinds hydra hosts show, a check box, a whole number, a number and text
    public enum Value: Equatable, Sendable
    {
      case flag(Bool)
      case int(Int)
      case float(Float)
      case string(String)

      /// reads the value as true or false. a number is true when it isn't zero
      var flag: Bool
      {
        switch self
        {
          case let .flag(on): on
          case let .int(n): n != 0
          case let .float(x): x != 0
          case let .string(text): ["1", "true", "on", "yes"].contains(text.lowercased())
        }
      }

      /// reads the value as a number, or nil when the text isn't one
      var number: Float?
      {
        switch self
        {
          case let .flag(on): on ? 1 : 0
          case let .int(n): Float(n)
          case let .float(x): x
          case let .string(text): Float(text)
        }
      }

      /// reads the value as text
      var text: String
      {
        switch self
        {
          case let .flag(on): on ? "true" : "false"
          case let .int(n): String(n)
          case let .float(x): String(x)
          case let .string(text): text
        }
      }
    }

    public let key: String
    public let name: String
    let get: @Sendable (RenderSettings) -> Value
    let set: @Sendable (inout RenderSettings, Value) -> Void

    /// every setting a hydra host can edit, quality first as picking a tier resets the features
    public static let all: [HydraSetting] = [
      choice("akari:quality", "Quality", RenderQuality.allCases, \.quality)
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
      HydraSetting(key: "akari:sun:angle", name: "Sun Angle (degrees)",
                   get: { .float($0.light.sunAngle * 180 / .pi) },
                   set: { settings, value in
                     if let degrees = value.number { settings.light.sunAngle = min(max(degrees, 0), 180) * .pi / 180 }
                   }),
      HydraSetting(key: "akari:sun:azimuth", name: "Sun Azimuth (degrees)",
                   get: { .float($0.light.sunAzimuth * 180 / .pi) },
                   set: { settings, value in
                     if let degrees = value.number { settings.light.sunAzimuth = min(max(degrees, -180), 180) * .pi / 180 }
                   }),
      choice("akari:viewTransform", "View Transform", Akari.Color.ViewTransform.allCases, \.color.viewTransform),
      choice("akari:look", "Look", Akari.Color.Look.allCases, \.color.look),
      number("akari:exposure", "Exposure", \.color.exposure) { $0 },
      number("akari:gamma", "Gamma", \.color.gamma) { max($0, 0.01) },
      choice("akari:upscaler", "Upscaler", Upscaler.allCases, \.upscaler),
      number("akari:supersampling", "Supersampling (1, 1.33, 1.5, 2)", \.supersampling) { RenderSettings.supersamplingStep($0) },
      whole("akari:samples", "Viewport Samples", \.samples) { max($0, 1) },
      whole("akari:renderSamples", "Render Samples", \.renderSamples) { max($0, 1) },
      whole("akari:targetFrameRate", "Target Frame Rate", \.targetFrameRate) { min(max($0, 1), 240) },
      whole("akari:cloudSteps", "Cloud March Steps", \.planetCloudMarchSteps) { min(max($0, 1), 256) },
    ]

    /// the setting with `key`, nil for one akari doesn't own
    public static func named(_ key: String) -> HydraSetting?
    {
      byKey[key]
    }

    private static let byKey = Dictionary(uniqueKeysWithValues: all.map { ($0.key, $0) })

    private static func feature(_ key: String, _ name: String, _ feature: RenderFeatures) -> HydraSetting
    {
      HydraSetting(key: key, name: name,
                   get: { .flag($0.features.contains(feature)) },
                   set: { settings, value in
                     if value.flag { settings.features.insert(feature) } else { settings.features.remove(feature) }
                   })
    }

    private static func flag(_ key: String, _ name: String, _ path: WritableKeyPath<RenderSettings, Bool> & Sendable) -> HydraSetting
    {
      HydraSetting(key: key, name: name, get: { .flag($0[keyPath: path]) }, set: { $0[keyPath: path] = $1.flag })
    }

    private static func number(_ key: String, _ name: String, _ path: WritableKeyPath<RenderSettings, Float> & Sendable,
                               _ clamp: @escaping @Sendable (Float) -> Float) -> HydraSetting
    {
      HydraSetting(key: key, name: name,
                   get: { .float($0[keyPath: path]) },
                   set: { settings, value in
                     if let x = value.number, x.isFinite { settings[keyPath: path] = clamp(x) }
                   })
    }

    private static func whole(_ key: String, _ name: String, _ path: WritableKeyPath<RenderSettings, Int> & Sendable,
                              _ clamp: @escaping @Sendable (Int) -> Int) -> HydraSetting
    {
      HydraSetting(key: key, name: name,
                   get: { .int($0[keyPath: path]) },
                   set: { settings, value in
                     if let x = value.number, x.isFinite { settings[keyPath: path] = clamp(Int(x.rounded())) }
                   })
    }

    /// a pick from an enum, shown as text listing the choices, matched on the raw value or the label ignoring case and spaces
    private static func choice<T: RawRepresentable<String> & CustomStringConvertible & Sendable>(
      _ key: String, _ name: String, _ cases: [T], _ path: WritableKeyPath<RenderSettings, T> & Sendable,
      apply: (@Sendable (inout RenderSettings, T) -> Void)? = nil) -> HydraSetting
    {
      let squash: @Sendable (String) -> String = { $0.lowercased().filter { !$0.isWhitespace } }
      // a long list of choices would stretch the host's dialog, those show only the name
      let label = cases.count > 6 ? name : "\(name) (\(cases.map(\.rawValue).joined(separator: ", ")))"

      return HydraSetting(key: key, name: label,
                          get: { .string($0[keyPath: path].rawValue) },
                          set: { settings, value in
                            let wanted = squash(value.text)
                            guard let picked = cases.first(where: { squash($0.rawValue) == wanted || squash($0.description) == wanted }) else { return }
                            if let apply { apply(&settings, picked) } else { settings[keyPath: path] = picked }
                          })
    }
  }

  /// the live value of the hydra setting `key`, nil for one akari doesn't own
  func hydraSetting(_ key: String) -> HydraSetting.Value?
  {
    HydraSetting.named(key)?.get(settings)
  }

  /// edits the hydra setting `key`, false for one akari doesn't own
  @discardableResult
  func setHydraSetting(_ key: String, _ value: HydraSetting.Value) -> Bool
  {
    guard let setting = HydraSetting.named(key) else { return false }

    // hydra replays every setting when a renderer starts, an unchanged one must not rebuild the graph
    let current = settings
    var edited = current
    setting.set(&edited, value)
    if setting.get(edited) != setting.get(current) { settings = edited }
    return true
  }
}

/// the c callback a setting is reported through, a key, a label, a kind code, a number and text
public typealias SettingCallback = @convention(c) (UnsafePointer<CChar>?, UnsafePointer<CChar>?, Int32, Double,
                                            UnsafePointer<CChar>?, UnsafeMutableRawPointer?) -> Void

private func activeEngine(_ raw: UnsafeMutableRawPointer?) -> Akari.RenderEngine?
{
  guard let raw else { return nil }
  return Unmanaged<Akari.RenderEngine>.fromOpaque(raw).takeUnretainedValue()
}

/// hands one setting value to c++ as its kind code, a number and text
private func report(_ key: String, _ name: String, _ value: Akari.RenderEngine.HydraSetting.Value,
                    _ cb: SettingCallback, _ ctx: UnsafeMutableRawPointer?)
{
  let kind: Int32
  let number: Double
  var text = ""
  switch value
  {
    case let .flag(on): kind = 0; number = on ? 1 : 0
    case let .int(n): kind = 1; number = Double(n)
    case let .float(x): kind = 2; number = Double(x)
    case let .string(s): kind = 3; number = 0; text = s
  }

  key.withCString
  { key in
    name.withCString
    { name in
      text.withCString { cb(key, name, kind, number, $0, ctx) }
    }
  }
}

/// every setting with the value the engine draws with now as its default, so hydra pushing the defaults back changes nothing
@_cdecl("AKRenderEngineSettingDescriptors")
public func AKRenderEngineSettingDescriptors(_ engine: UnsafeMutableRawPointer?, _ cb: SettingCallback, _ ctx: UnsafeMutableRawPointer?)
{
  guard let engine = activeEngine(engine) else { return }
  let live = engine.settings
  for setting in Akari.RenderEngine.HydraSetting.all
  {
    report(setting.key, setting.name, setting.get(live), cb, ctx)
  }
}

@_cdecl("AKRenderEngineGetSetting")
public func AKRenderEngineGetSetting(_ engine: UnsafeMutableRawPointer?, _ key: UnsafePointer<CChar>?,
                                     _ cb: SettingCallback, _ ctx: UnsafeMutableRawPointer?) -> Bool
{
  guard let engine = activeEngine(engine), let key else { return false }
  let name = String(cString: key)
  guard let value = engine.hydraSetting(name) else { return false }

  report(name, name, value, cb, ctx)
  return true
}

@_cdecl("AKRenderEngineSetSetting")
public func AKRenderEngineSetSetting(_ engine: UnsafeMutableRawPointer?, _ key: UnsafePointer<CChar>?,
                                     _ kind: Int32, _ number: Double, _ text: UnsafePointer<CChar>?) -> Bool
{
  guard let engine = activeEngine(engine), let key else { return false }

  let value: Akari.RenderEngine.HydraSetting.Value = switch kind
  {
    case 0: .flag(number != 0)
    case 1: .int(Int(number))
    case 2: .float(Float(number))
    default: .string(text.map { String(cString: $0) } ?? "")
  }

  return engine.setHydraSetting(String(cString: key), value)
}
