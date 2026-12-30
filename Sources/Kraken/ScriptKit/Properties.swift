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

// MARK: reading and writing

public extension Scene
{
  /// The prim at a path as the type it is, such as a camera, a light or a material, or nil when it is something else.
  subscript<T: Prim>(_ path: String,
                     as _: T.Type) -> T?
  {
    self[path] as? T
  }
}

extension Prim
{
  /// A number attribute, its schema default when it isn't authored.
  func number(_ name: String) -> Double
  {
    let n = self[name].number ?? 0
    return n.isNaN ? 0 : n
  }

  /// A color or vector attribute.
  func triple(_ name: String) -> Vec3
  {
    self[name].vector ?? Vec3(0, 0, 0)
  }

  /// An on or off attribute.
  func flag(_ name: String) -> Bool
  {
    number(name) != 0
  }

  /// The text of a token, string or asset attribute.
  func text(_ name: String) -> String
  {
    Connection.shared.call("attr.text", [
      "path": path,
      "name": name,
    ]) as? String ?? ""
  }

  /// The settings the object tabs show that aren't plain attributes.
  var panel: [String: Any]
  {
    Connection.shared.call("prim.values", ["path": path]) as? [String: Any] ?? [:]
  }

  /// Sets one of those settings through the same call its checkbox or dropdown makes.
  func setPanel(_ name: String,
                _ value: Any)
  {
    Connection.shared.call("prim.set", [
      "path": path,
      "name": name,
      "value": value,
    ])
  }
}

/// What a prim is for, which decides when it draws.
public enum Purpose: String, Sendable, CaseIterable
{
  case `default`
  case render
  case proxy
  case guide
}

/// How a camera projects.
public enum Projection: String, Sendable, CaseIterable
{
  case perspective
  case orthographic
}

// MARK: the object tab

/// How an object moves in a game, as the In a Game panel says it.
public enum GameMotion: String, Sendable
{
  case still = "Stays Put"
  case falls = "Falls and Rolls"
  case guided = "Moved by the Game"
}

public extension Prim
{
  /// Keys an attribute at the playhead, or on a frame, like pressing i over its control.
  func key(_ attribute: String,
           on frame: Double? = nil)
  {
    menu("key", attribute, on: frame)
  }

  /// Takes the key off an attribute at the playhead, or on a frame, like alt i over its control.
  func unkey(_ attribute: String,
             on frame: Double? = nil)
  {
    menu("unkey", attribute, on: frame)
  }

  /// Clears every key of an attribute and keeps the value it has at the playhead, like shift alt i.
  func clearKeys(_ attribute: String)
  {
    menu("clearKeys", attribute)
  }

  /// Puts an attribute back to its default value, like reset to default value in its right-click menu. Returns false
  /// when it has no default to go back to, and the attribute stays as it is either way.
  @discardableResult
  func reset(_ attribute: String) -> Bool
  {
    menu("reset", attribute)
  }

  @discardableResult
  private func menu(_ action: String,
                    _ attribute: String,
                    on frame: Double? = nil) -> Bool
  {
    if let frame { timeline.frame = frame }
    return Connection.shared.call("attr.menu", [
      "path": path,
      "name": attribute,
      "action": action,
    ]) as? Bool ?? false
  }

  /// Whether it shows in viewports and renders.
  var visible: Bool
  {
    get { panel["visible"] as? Bool ?? true }
    set { setPanel("visible", newValue) }
  }

  /// Whether things run into it in a game.
  var isSolid: Bool
  {
    get { panel["gameSolid"] as? Bool ?? false }
    set { setPanel("gameSolid", newValue) }
  }

  /// How it moves in a game.
  var gameMotion: GameMotion
  {
    get { (panel["gameMotion"] as? String).flatMap(GameMotion.init(rawValue:)) ?? .still }
    set { setPanel("gameMotion", newValue.rawValue) }
  }

  /// The name of the swift behavior that runs it in a game, or nothing.
  var gameBehavior: String
  {
    get { panel["gameBehavior"] as? String ?? "" }
    set { setPanel("gameBehavior", newValue) }
  }

  /// The name that the start menu lists it by, or nothing.
  var startPoint: String
  {
    get { panel["gameStart"] as? String ?? "" }
    set { setPanel("gameStart", newValue) }
  }

  /// Whether it is on the stage at all, an inactive prim and everything under it being left out.
  var active: Bool
  {
    get { panel["active"] as? Bool ?? true }
    set { setPanel("active", newValue) }
  }

  /// Whether copies of it share one instance.
  var instanceable: Bool
  {
    get { panel["instanceable"] as? Bool ?? false }
    set { setPanel("instanceable", newValue) }
  }

  var purpose: Purpose
  {
    get { Purpose(rawValue: panel["purpose"] as? String ?? "") ?? .default }
    set { setPanel("purpose", newValue.rawValue) }
  }

  /// Its model kind, such as component or assembly, empty when it has none.
  var kind: String
  {
    panel["kind"] as? String ?? ""
  }
}

// MARK: cameras

/// A camera, with the settings its object data tab shows. Lengths on the sensor are in millimeters.
public final class Camera: Prim
{
  public var projection: Projection
  {
    get { Projection(rawValue: panel["projection"] as? String ?? "") ?? .perspective }
    set { setPanel("projection", newValue.rawValue) }
  }

  public var focalLength: Double
  {
    get { number("focalLength") }
    set { self["focalLength"] = .number(newValue) }
  }

  /// How far the lens shifts across the sensor.
  public var shiftX: Double
  {
    get { number("horizontalApertureOffset") }
    set { self["horizontalApertureOffset"] = .number(newValue) }
  }

  public var shiftY: Double
  {
    get { number("verticalApertureOffset") }
    set { self["verticalApertureOffset"] = .number(newValue) }
  }

  /// The nearest and farthest the camera sees, in scene units.
  public var clipRange: (start: Double, end: Double)
  {
    get
    {
      let n = self["clippingRange"]
      guard case let .numbers(a) = n, a.count >= 2 else { return (1, 1_000_000) }

      return (a[0], a[1])
    }
    set { self["clippingRange"] = .numbers([newValue.start, newValue.end]) }
  }

  public var sensorWidth: Double
  {
    get { number("horizontalAperture") }
    set { self["horizontalAperture"] = .number(newValue) }
  }

  public var sensorHeight: Double
  {
    get { number("verticalAperture") }
    set { self["verticalAperture"] = .number(newValue) }
  }

  /// How far away the camera is focused, in scene units.
  public var focusDistance: Double
  {
    get { number("focusDistance") }
    set { self["focusDistance"] = .number(newValue) }
  }

  public var fStop: Double
  {
    get { number("fStop") }
    set { self["fStop"] = .number(newValue) }
  }

  /// When the shutter opens and closes, in frames around the current one.
  public var shutterOpen: Double
  {
    get { number("shutter:open") }
    set { self["shutter:open"] = .number(newValue) }
  }

  public var shutterClose: Double
  {
    get { number("shutter:close") }
    set { self["shutter:close"] = .number(newValue) }
  }
}

// MARK: lights

public extension Light
{
  /// Whether the color comes from a black body temperature.
  var usesColorTemperature: Bool
  {
    get { flag("inputs:enableColorTemperature") }
    set { self["inputs:enableColorTemperature"] = .flag(newValue) }
  }

  /// The black body temperature in kelvin.
  var colorTemperature: Double
  {
    get { number("inputs:colorTemperature") }
    set { self["inputs:colorTemperature"] = .number(newValue) }
  }

  /// Whether the light gives the same power whatever its size.
  var normalize: Bool
  {
    get { flag("inputs:normalize") }
    set { self["inputs:normalize"] = .flag(newValue) }
  }

  /// How much it lights diffuse surfaces.
  var diffuse: Double
  {
    get { number("inputs:diffuse") }
    set { self["inputs:diffuse"] = .number(newValue) }
  }

  /// How much it shows in reflections.
  var specular: Double
  {
    get { number("inputs:specular") }
    set { self["inputs:specular"] = .number(newValue) }
  }

  /// How wide a distant light looks from the ground, in degrees.
  var angle: Double
  {
    get { number("inputs:angle") }
    set { self["inputs:angle"] = .number(newValue) }
  }

  var castsShadows: Bool
  {
    get { self["inputs:shadow:enable"].number.map { $0.isNaN || $0 != 0 } ?? true }
    set { self["inputs:shadow:enable"] = .flag(newValue) }
  }

  var shadowColor: Vec3
  {
    get { triple("inputs:shadow:color") }
    set { self["inputs:shadow:color"] = .vector(newValue) }
  }

  /// How wide a spot opens, in degrees.
  var coneAngle: Double
  {
    get { number("inputs:shaping:cone:angle") }
    set { self["inputs:shaping:cone:angle"] = .number(newValue) }
  }

  var coneSoftness: Double
  {
    get { number("inputs:shaping:cone:softness") }
    set { self["inputs:shaping:cone:softness"] = .number(newValue) }
  }

  /// How much the light gathers toward its middle.
  var focus: Double
  {
    get { number("inputs:shaping:focus") }
    set { self["inputs:shaping:focus"] = .number(newValue) }
  }

  var focusTint: Vec3
  {
    get { triple("inputs:shaping:focusTint") }
    set { self["inputs:shaping:focusTint"] = .vector(newValue) }
  }

  /// Whether the camera sees the light itself.
  var cameraVisible: Bool
  {
    get { panel["cameraVisible"] as? Bool ?? true }
    set { setPanel("cameraVisible", newValue) }
  }

  /// Whether glass shows the light.
  var throughGlass: Bool
  {
    get { panel["throughGlass"] as? Bool ?? true }
    set { setPanel("throughGlass", newValue) }
  }

  /// Whether the light bounces into the light probes.
  var lightProbes: Bool
  {
    get { panel["lightProbes"] as? Bool ?? true }
    set { setPanel("lightProbes", newValue) }
  }

  /// Whether the light keeps full quality shadows.
  var heroShadows: Bool
  {
    get { panel["heroShadows"] as? Bool ?? false }
    set { setPanel("heroShadows", newValue) }
  }

  /// The image a dome or rect light shows.
  var textureFile: String
  {
    panel["textureFile"] as? String ?? ""
  }

  /// The color space the texture is read in, as the menu names it.
  var textureColorSpace: String
  {
    panel["textureColorSpace"] as? String ?? ""
  }
}

// MARK: materials

public extension Material
{
  /// The shader the material tab edits, a pxr surface when the material has one.
  private var surfacePath: String
  {
    Connection.shared.call("material.shader", ["material": path]) as? String ?? ""
  }

  /// The material's pxr surface, the look akari and renderman shade, or nil when it has none.
  var pxrSurface: PxrSurface?
  {
    let shader = surfacePath
    return !shader.isEmpty
      && identifier(of: shader) == "PxrSurface" ? PxrSurface(path: shader, type: "Shader") : nil
  }

  /// The material's preview surface, or nil when it has none.
  var previewSurface: PreviewSurface?
  {
    let shader = surfacePath
    let shaded = [
      "PxrSurface",
      "PxrMarschnerHair",
    ]
    return shader.isEmpty
      || shaded.contains(identifier(of: shader)) ? nil : PreviewSurface(path: shader, type: "Shader")
  }

  /// The material's hair shader, or nil while it shades as a surface.
  var hair: HairShader?
  {
    let shader = surfacePath
    return !shader.isEmpty
      && identifier(of: shader) == "PxrMarschnerHair" ? HairShader(path: shader, type: "Shader") : nil
  }

  /// Makes a pxr surface scatter light as hair does, and keeps its color map, its normal map and its presence.
  @discardableResult
  func shadeAsHair() -> HairShader?
  {
    if let hair { return hair }
    guard let pxrSurface else { return nil }

    Connection.shared.call("material.hair", ["shader": pxrSurface.path])
    return hair
  }

  /// Makes hair shade as a pxr surface again.
  func shadeAsSurface()
  {
    guard let hair else { return }

    Connection.shared.call("material.hair", [
      "shader": hair.path,
      "on": false,
    ])
  }

  private func identifier(of shader: String) -> String
  {
    Connection.shared.call("attr.text", [
      "path": shader,
      "name": "info:id",
    ]) as? String ?? ""
  }
}

/// How a specular lobe works out its fresnel: from face and edge colors, or from an index of refraction.
public enum Fresnel: Double, Sendable, CaseIterable
{
  case artistic = 0
  case physical = 1
}

/// How a specular lobe fades out from the middle of its highlight. Ggx leaves a wide glow around it and beckmann doesn't.
public enum HighlightModel: Double, Sendable, CaseIterable
{
  case beckmann = 0
  case ggx = 1
}

/// A shader's inputs, written the way the material tab writes them.
public class SurfaceShader: Prim
{
  func input(_ name: String) -> Double
  {
    number("inputs:" + name)
  }

  func color(_ name: String) -> Vec3
  {
    triple("inputs:" + name)
  }

  func set(_ name: String,
           _ value: Double)
  {
    Connection.shared.call("attr.set", [
      "path": path,
      "name": "inputs:" + name,
      "value": value,
    ])
  }

  func set(_ name: String,
           _ value: Vec3)
  {
    Connection.shared.call("attr.set", [
      "path": path,
      "name": "inputs:" + name,
      "value": [value.x, value.y, value.z],
    ])
  }
}

/// A pxr surface, with every input akari shades, lobe by lobe in the order the material tab shows them.
public final class PxrSurface: SurfaceShader
{
  // diffuse

  public var diffuseColor: Vec3
  {
    get { color("diffuseColor") }
    set { set("diffuseColor", newValue) }
  }

  public var diffuseGain: Double
  {
    get { input("diffuseGain") }
    set { set("diffuseGain", newValue) }
  }

  // primary specular

  public var specularFresnel: Fresnel
  {
    get { Fresnel(rawValue: input("specularFresnelMode")) ?? .artistic }
    set { set("specularFresnelMode", newValue.rawValue) }
  }

  public var specularFaceColor: Vec3
  {
    get { color("specularFaceColor") }
    set { set("specularFaceColor", newValue) }
  }

  public var specularEdgeColor: Vec3
  {
    get { color("specularEdgeColor") }
    set { set("specularEdgeColor", newValue) }
  }

  public var specularIor: Vec3
  {
    get { color("specularIor") }
    set { set("specularIor", newValue) }
  }

  public var specularExtinction: Vec3
  {
    get { color("specularExtinctionCoeff") }
    set { set("specularExtinctionCoeff", newValue) }
  }

  public var specularRoughness: Double
  {
    get { input("specularRoughness") }
    set { set("specularRoughness", newValue) }
  }

  /// How far the highlight is drawn out, across the uvs' u above zero and along it below.
  public var specularAnisotropy: Double
  {
    get { input("specularAnisotropy") }
    set { set("specularAnisotropy", newValue) }
  }

  public var specularHighlight: HighlightModel
  {
    get { HighlightModel(rawValue: input("specularModelType")) ?? .beckmann }
    set { set("specularModelType", newValue.rawValue) }
  }

  // rough specular

  public var roughSpecularFresnel: Fresnel
  {
    get { Fresnel(rawValue: input("roughSpecularFresnelMode")) ?? .artistic }
    set { set("roughSpecularFresnelMode", newValue.rawValue) }
  }

  public var roughSpecularFaceColor: Vec3
  {
    get { color("roughSpecularFaceColor") }
    set { set("roughSpecularFaceColor", newValue) }
  }

  public var roughSpecularEdgeColor: Vec3
  {
    get { color("roughSpecularEdgeColor") }
    set { set("roughSpecularEdgeColor", newValue) }
  }

  public var roughSpecularIor: Vec3
  {
    get { color("roughSpecularIor") }
    set { set("roughSpecularIor", newValue) }
  }

  public var roughSpecularExtinction: Vec3
  {
    get { color("roughSpecularExtinctionCoeff") }
    set { set("roughSpecularExtinctionCoeff", newValue) }
  }

  public var roughSpecularRoughness: Double
  {
    get { input("roughSpecularRoughness") }
    set { set("roughSpecularRoughness", newValue) }
  }

  /// How far the highlight is drawn out, across the uvs' u above zero and along it below.
  public var roughSpecularAnisotropy: Double
  {
    get { input("roughSpecularAnisotropy") }
    set { set("roughSpecularAnisotropy", newValue) }
  }

  public var roughSpecularHighlight: HighlightModel
  {
    get { HighlightModel(rawValue: input("roughSpecularModelType")) ?? .beckmann }
    set { set("roughSpecularModelType", newValue.rawValue) }
  }

  // clear coat

  public var clearcoatFresnel: Fresnel
  {
    get { Fresnel(rawValue: input("clearcoatFresnelMode")) ?? .artistic }
    set { set("clearcoatFresnelMode", newValue.rawValue) }
  }

  public var clearcoatFaceColor: Vec3
  {
    get { color("clearcoatFaceColor") }
    set { set("clearcoatFaceColor", newValue) }
  }

  public var clearcoatEdgeColor: Vec3
  {
    get { color("clearcoatEdgeColor") }
    set { set("clearcoatEdgeColor", newValue) }
  }

  public var clearcoatIor: Vec3
  {
    get { color("clearcoatIor") }
    set { set("clearcoatIor", newValue) }
  }

  public var clearcoatExtinction: Vec3
  {
    get { color("clearcoatExtinctionCoeff") }
    set { set("clearcoatExtinctionCoeff", newValue) }
  }

  public var clearcoatRoughness: Double
  {
    get { input("clearcoatRoughness") }
    set { set("clearcoatRoughness", newValue) }
  }

  /// How far the highlight is drawn out, across the uvs' u above zero and along it below.
  public var clearcoatAnisotropy: Double
  {
    get { input("clearcoatAnisotropy") }
    set { set("clearcoatAnisotropy", newValue) }
  }

  public var clearcoatHighlight: HighlightModel
  {
    get { HighlightModel(rawValue: input("clearcoatModelType")) ?? .beckmann }
    set { set("clearcoatModelType", newValue.rawValue) }
  }

  public var clearcoatThickness: Double
  {
    get { input("clearcoatThickness") }
    set { set("clearcoatThickness", newValue) }
  }

  public var clearcoatAbsorptionTint: Vec3
  {
    get { color("clearcoatAbsorptionTint") }
    set { set("clearcoatAbsorptionTint", newValue) }
  }

  // glass

  public var refractionGain: Double
  {
    get { input("refractionGain") }
    set { set("refractionGain", newValue) }
  }

  public var reflectionGain: Double
  {
    get { input("reflectionGain") }
    set { set("reflectionGain", newValue) }
  }

  public var refractionColor: Vec3
  {
    get { color("refractionColor") }
    set { set("refractionColor", newValue) }
  }

  public var glassRoughness: Double
  {
    get { input("glassRoughness") }
    set { set("glassRoughness", newValue) }
  }

  public var glassIor: Double
  {
    get { input("glassIor") }
    set { set("glassIor", newValue) }
  }

  // scattering

  public var subsurfaceGain: Double
  {
    get { input("subsurfaceGain") }
    set { set("subsurfaceGain", newValue) }
  }

  public var subsurfaceColor: Vec3
  {
    get { color("subsurfaceColor") }
    set { set("subsurfaceColor", newValue) }
  }

  public var singlescatterGain: Double
  {
    get { input("singlescatterGain") }
    set { set("singlescatterGain", newValue) }
  }

  public var singlescatterColor: Vec3
  {
    get { color("singlescatterColor") }
    set { set("singlescatterColor", newValue) }
  }

  public var fuzzGain: Double
  {
    get { input("fuzzGain") }
    set { set("fuzzGain", newValue) }
  }

  public var fuzzColor: Vec3
  {
    get { color("fuzzColor") }
    set { set("fuzzColor", newValue) }
  }

  /// How far the fibers lean, in degrees. A wide cone spreads their light further in from the edges.
  public var fuzzConeAngle: Double
  {
    get { input("fuzzConeAngle") }
    set { set("fuzzConeAngle", newValue) }
  }

  public var iridescenceGain: Double
  {
    get { input("iridescenceFaceGain") }
    set { set("iridescenceFaceGain", newValue) }
  }

  public var iridescencePrimaryColor: Vec3
  {
    get { color("iridescencePrimaryColor") }
    set { set("iridescencePrimaryColor", newValue) }
  }

  public var iridescenceSecondaryColor: Vec3
  {
    get { color("iridescenceSecondaryColor") }
    set { set("iridescenceSecondaryColor", newValue) }
  }

  // glow and globals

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

  /// How much of the surface is there, where 1 is solid and 0 is gone.
  public var presence: Double
  {
    get { input("presence") }
    set { set("presence", newValue) }
  }

  public var irradianceTint: Vec3
  {
    get { color("irradianceTint") }
    set { set("irradianceTint", newValue) }
  }
}

/// A usd preview surface, with its inputs.
public final class PreviewSurface: SurfaceShader
{
  public var diffuseColor: Vec3
  {
    get { color("diffuseColor") }
    set { set("diffuseColor", newValue) }
  }

  public var emissiveColor: Vec3
  {
    get { color("emissiveColor") }
    set { set("emissiveColor", newValue) }
  }

  public var usesSpecularWorkflow: Bool
  {
    get { input("useSpecularWorkflow") != 0 }
    set { set("useSpecularWorkflow", Double(newValue ? 1 : 0)) }
  }

  public var specularColor: Vec3
  {
    get { color("specularColor") }
    set { set("specularColor", newValue) }
  }

  public var metallic: Double
  {
    get { input("metallic") }
    set { set("metallic", newValue) }
  }

  public var roughness: Double
  {
    get { input("roughness") }
    set { set("roughness", newValue) }
  }

  public var clearcoat: Double
  {
    get { input("clearcoat") }
    set { set("clearcoat", newValue) }
  }

  public var clearcoatRoughness: Double
  {
    get { input("clearcoatRoughness") }
    set { set("clearcoatRoughness", newValue) }
  }

  public var opacity: Double
  {
    get { input("opacity") }
    set { set("opacity", newValue) }
  }

  public var opacityThreshold: Double
  {
    get { input("opacityThreshold") }
    set { set("opacityThreshold", newValue) }
  }

  public var ior: Double
  {
    get { input("ior") }
    set { set("ior", newValue) }
  }

  public var displacement: Double
  {
    get { input("displacement") }
    set { set("displacement", newValue) }
  }

  public var occlusion: Double
  {
    get { input("occlusion") }
    set { set("occlusion", newValue) }
  }
}
