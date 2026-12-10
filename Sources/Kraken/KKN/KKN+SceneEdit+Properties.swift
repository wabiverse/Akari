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

import CxxStdlib
import Foundation
import HdAkari
import HydraKit
import simd

extension Kraken.SceneEdit
{
  nonisolated static func describe(_ attribute: Usd.Attribute,
                                   _ t: Pixar.UsdTimeCode) -> Attribute
  {
    var value = Pixar.VtValue()
    _ = attribute.Get(&value, t)
    return describe(attribute.name,
                    value,
                    type: attribute.typeName,
                    animated: attribute.GetNumTimeSamples() > 0)
  }

  nonisolated static func describe(_ name: Tf.Token,
                                   _ value: Pixar.VtValue,
                                   type: Sdf.ValueTypeName,
                                   animated: Bool) -> Attribute
  {
    var numbers = [Double](repeating: 0, count: 3)
    let count = Int(Pixar.HdAkariValueNumbers(value, &numbers))
    let text = String(Pixar.HdAkariDescribeValue(value))
    return Attribute(name: name,
                     isColor: type == Sdf.ValueTypeName.color3f
                       || type == Sdf.ValueTypeName.color3d
                       || type == Sdf.ValueTypeName.color3h,
                     value: animated ? text + "  (animated)" : text,
                     components: count == 1 || count == 3 ? count : 0,
                     values: numbers)
  }

  /// `shader`'s definition in the sdr registry, nil when none is registered.
  nonisolated static func definition(_ shader: Pixar.UsdShadeShader) -> Pixar.SdrShaderNode?
  {
    var id = Tf.Token()
    guard shader.GetShaderId(&id) else { return nil }

    #if compiler(>=6.4) && canImport(Usd)
      return Pixar.SdrRegistry.GetInstance().GetShaderNodeByIdentifier(id, Pixar.TfTokenVector())
    #else
      return Pixar.SdrRegistry.GetInstance().__GetShaderNodeByIdentifierUnsafe(id, Pixar.TfTokenVector()).pointee
    #endif
  }

  /// the type `name` takes when `prim` is a shader whose definition has that input.
  nonisolated static func definedType(_ prim: UsdPrim,
                                      _ name: Tf.Token) -> Sdf.ValueTypeName?
  {
    let namespace = Tf.Token.inputs.string

    #if compiler(>=6.4) && canImport(Usd)
      guard prim.isA(.shader),
            name.string.hasPrefix(namespace),
            let property = definition(Pixar.UsdShadeShader(prim))?.GetShaderInput(Tf.Token(String(name.string.dropFirst(namespace.count))))
      else { return nil }
    #else
      guard prim.isA(.shader),
            name.string.hasPrefix(namespace),
            let property = definition(Pixar.UsdShadeShader(prim))?.__GetShaderInputUnsafe(Tf.Token(String(name.string.dropFirst(namespace.count)))).pointee
      else { return nil }
    #endif

    return property.sdfType
  }

  nonisolated static func boundMaterial(_ prim: UsdPrim) -> Pixar.UsdShadeMaterial?
  {
    func bound(_ p: UsdPrim) -> Pixar.UsdShadeMaterial?
    {
      let material = Pixar.UsdShadeMaterialBindingAPI(p).ComputeBoundMaterial(.allPurpose, nil, true)
      return material.GetPrim().isValid ? material : nil
    }

    if let material = bound(prim) { return material }

    let range = Pixar.UsdPrimRange(prim, Pixar.UsdTraverseInstanceProxies())
    for child in IteratorSequence(range)
    {
      if !child.isA(.gprim) { continue }

      if let material = bound(child) { return material }
    }

    return nil
  }

  nonisolated static func inspect(_ stage: UsdStage,
                                  _ path: String,
                                  _ time: Double) -> Prim
  {
    guard let prim = prim(stage, path) else { return Prim() }
    let t = Pixar.UsdTimeCode(time)
    var out = Prim(valid: true, typeName: prim.typeName)
    var kind = Tf.Token()
    if Pixar.UsdModelAPI(prim).GetKind(&kind) { out.kind = kind.string }
    out.active = prim.IsActive()
    out.instanceable = prim.IsInstanceable()
    out.camera = prim.isA(.camera)
    out.light = prim.hasAPI(.lightAPI)
    if out.camera { _ = Pixar.UsdGeomCamera(prim).GetProjectionAttr().Get(&out.projection, t) }
    out.route = Kraken.Authoring.site(stage, path)?.label ?? ""
    if prim.isA(.imageable)
    {
      let imageable = Pixar.UsdGeomImageable(prim)
      out.visible = !invisible(prim, t)
      _ = imageable.GetPurposeAttr().Get(&out.purpose, Pixar.UsdTimeCode.Default())
    }

    out.geometry = prim.isA(.gprim) || (prim.IsModel()
      && !out.camera
      && !out.light)
    out.attributes = prim.GetAuthoredAttributes().map { describe($0, t) }
    guard out.geometry, let material = boundMaterial(prim) else { return out }
    out.material = material.GetPath().string
    var ri = Pixar.TfTokenVector()
    ri.push_back(.riRenderContext)
    let rman = material.ComputeSurfaceSource(ri, nil, nil)
    var id = Tf.Token()
    let lookdev = rman.GetPrim().isValid
      && rman.GetShaderId(&id)
      && id == UsdShade.Shader.ShaderId.pxrSurface.getToken()
    var contexts = Pixar.TfTokenVector()
    contexts.push_back(.universalRenderContext)
    contexts.push_back(.riRenderContext)
    let shader = lookdev ? rman : material.ComputeSurfaceSource(contexts, nil, nil)
    guard shader.GetPrim().isValid else { return out }
    out.shader = shader.GetPath().string
    out.materialRoute = Kraken.Authoring.site(stage, out.shader)?.label ?? ""
    func described(_ input: Pixar.UsdShadeInput) -> Attribute
    {
      #if compiler(>=6.4) && canImport(Usd)
        var a = describe(input.GetAttrConsuming(), t)
      #else
        var a = describe(input.GetAttr(), t)
      #endif
      a.texture = source(of: input, t)
      return a
    }

    // every input the definition has, at its default until authored, on the page the definition puts it.
    var listed = Set<Tf.Token>()
    if let node = definition(shader)
    {
      for name in node.shaderInputNames
      {
        #if compiler(>=6.4) && canImport(Usd)
          guard let property = node.GetShaderInput(name) else { continue }
        #else
          let property = node.__GetShaderInputUnsafe(name).pointee
        #endif

        let input = shader.GetInput(name)
        var a = input.IsDefined() ? described(input)
          : describe(Tf.Token(Tf.Token.inputs.string + name.string),
                     property.defaultValueAsSdfType,
                     type: property.sdfType,
                     animated: false)
        a.label = property.label.string
        a.page = property.page.string
        a.options = property.options.map
        {
          Option(label: $0.label.string,
                 value: Double($0.value.string) ?? 0)
        }
        a.checkbox = property.widget == .checkBox
        out.inputs.append(a)
        listed.insert(name)
      }
    }

    for input in shader.GetInputs(true) where !listed.contains(input.GetBaseName())
    {
      out.inputs.append(described(input))
    }

    return out
  }

  /// the texture file, or else the shader, feeding `input`, empty when nothing does.
  nonisolated static func source(of input: Pixar.UsdShadeInput,
                                 _ t: Pixar.UsdTimeCode) -> String
  {
    guard input.HasConnectedSource() else { return "" }
    let producers = input.GetValueProducingAttributes(false)
    for i in 0 ..< Int(producers.size())
    {
      let shader = producers[i].GetPrim()
      for input in [
        Kraken.ShaderInput.file,
        .filename,
      ]
      {
        guard let attribute = shader.attribute(named: input.attribute) else { continue }
        var file = Pixar.SdfAssetPath()
        guard attribute.Get(&file, t) else { continue }
        #if compiler(>=6.4)
          let path = String(file.GetAssetPathConsuming())
        #else
          let path = String(file.GetAssetPath())
        #endif
        if !path.isEmpty { return URL(fileURLWithPath: path).lastPathComponent }
      }

      return shader.name.string
    }

    return ""
  }

  nonisolated static func values(_ stage: UsdStage,
                                 _ path: String,
                                 _ names: [Tf.Token],
                                 _ time: Double) -> [Double]
  {
    let p = prim(stage, path)
    let t = Pixar.UsdTimeCode(time)
    return names.flatMap
    { name -> [Double] in
      var n = [Double](repeating: .nan, count: 3)
      if let p, let attribute = p.attribute(named: name)
      {
        var value = Pixar.VtValue()
        if attribute.Get(&value, t) { _ = Pixar.HdAkariValueNumbers(value, &n) }
      }

      return n
    }
  }

  /// animated attributes get a key at `time`, since their time samples would override a default value.
  @discardableResult
  nonisolated static func setValue(_ stage: UsdStage,
                                   _ path: String,
                                   _ name: Tf.Token,
                                   _ values: [Double],
                                   type: Sdf.ValueTypeName,
                                   time timeCode: Double? = nil) -> Bool
  {
    guard !values.isEmpty else { return false }
    let source = prim(stage, path)?.attribute(named: name)
    let wrote = Kraken.Authoring.edit(stage, path)
    { prim, _ in
      var attribute = prim.attribute(named: name)
      if attribute == nil
      {
        attribute = source.map { prim.CreateAttribute(name, $0.typeName, $0.IsCustom(), $0.GetVariability()) }
          ?? prim.createAttribute(name: name, typeName: definedType(prim, name) ?? type)
      }

      guard let attribute, attribute.isValid else { return false }
      let time = timeCode.map { attribute.GetNumTimeSamples() > 0 ? Pixar.UsdTimeCode($0) : Pixar.UsdTimeCode.Default() }
        ?? Pixar.UsdTimeCode.Default()
      return assign(attribute, values, time)
    }

    if wrote, let shader = prim(stage, path) { syncPreview(stage, shader) }
    return wrote
  }

  /// applies usdlux's shaping or shadow api to a light before one of its inputs is written, hydra reads them as schema inputs
  nonisolated static func applyLightSchema(_ stage: UsdStage,
                                           _ path: String,
                                           for name: Tf.Token)
  {
    let schema = name.string.hasPrefix("inputs:shaping:") ? "ShapingAPI" : name.string.hasPrefix("inputs:shadow:") ? "ShadowAPI" : nil
    guard let schema, let current = prim(stage, path), !current.HasAPI(Tf.Token(schema)) else { return }
    _ = Kraken.Authoring.edit(stage, path)
    { prim, _ in
      prim.AddAppliedSchema(Tf.Token(schema))
    }
  }

  /// writes up to three numbers to `attribute`, converted to its type, at `time`.
  nonisolated static func assign(_ attribute: Usd.Attribute,
                                 _ values: [Double],
                                 _ time: Pixar.UsdTimeCode) -> Bool
  {
    guard !values.isEmpty else { return false }
    let x = values[0]
    let y = values.count > 1 ? values[1] : x
    let z = values.count > 2 ? values[2] : x
    switch attribute.typeName
    {
      case .float: return attribute.set(Float(x), time: time)
      case .double: return attribute.set(x, time: time)
      case .int: return attribute.set(Int32(x.rounded()), time: time)
      case .bool: return attribute.set(x != 0, time: time)
      case .float2: return attribute.Set(Pixar.GfVec2f(Float(x), Float(y)), time)
      case .double2: return attribute.Set(Pixar.GfVec2d(x, y), time)
      case .color3f,
           .float3,
           .vector3f,
           .normal3f,
           .point3f: return attribute.set(Pixar.GfVec3f(Float(x), Float(y), Float(z)), time: time)
      case .color3d,
           .double3,
           .vector3d,
           .normal3d,
           .point3d: return attribute.set(Pixar.GfVec3d(x, y, z), time: time)
      default: return false
    }
  }

  @discardableResult
  nonisolated static func setToken(_ stage: UsdStage,
                                   _ path: String,
                                   _ name: Tf.Token,
                                   _ value: Tf.Token) -> Bool
  {
    Kraken.Authoring.edit(stage, path)
    { prim, _ in
      let attribute = prim.attribute(named: name) ?? prim.createAttribute(name: name, typeName: .token)
      return attribute?.Set(value, Pixar.UsdTimeCode.Default()) ?? false
    }
  }

  /// tags an attribute with the color space its value is in, an empty one clears the tag back to the default
  @discardableResult
  nonisolated static func setColorSpace(_ stage: UsdStage,
                                        _ path: String,
                                        _ name: Tf.Token,
                                        _ space: Tf.Token) -> Bool
  {
    Kraken.Authoring.edit(stage, path)
    { prim, _ in
      guard let attribute = prim.attribute(named: name) else { return false }
      if space.IsEmpty() { return attribute.ClearColorSpace() }

      attribute.SetColorSpace(space)
      return true
    }
  }

  @discardableResult
  nonisolated static func setActive(_ stage: UsdStage,
                                    _ path: String,
                                    _ active: Bool) -> Bool
  {
    Kraken.Authoring.edit(stage, path) { prim, _ in prim.SetActive(active) }
  }

  @discardableResult
  nonisolated static func setInstanceable(_ stage: UsdStage,
                                          _ path: String,
                                          _ instanceable: Bool) -> Bool
  {
    Kraken.Authoring.edit(stage, path) { prim, _ in prim.SetInstanceable(instanceable) }
  }

  /// the UsdPreviewSurface on the universal surface of the material whose ri surface is `shader`.
  nonisolated static func previewOf(_ shader: UsdPrim) -> UsdPrim?
  {
    var p = shader.GetParent()
    while p.isValid, !p.isA(.material)
    {
      p = p.GetParent()
    }
    guard p.isValid else { return nil }
    let material = Pixar.UsdShadeMaterial(p)
    func source(_ context: Tf.Token,
                _ id: UsdShade.Shader.ShaderId) -> UsdPrim?
    {
      var contexts = Pixar.TfTokenVector()
      contexts.push_back(context)
      let s = material.ComputeSurfaceSource(contexts, nil, nil)
      var found = Tf.Token()
      guard s.GetPrim().isValid, s.GetShaderId(&found), found == id.getToken() else { return nil }
      return s.GetPrim()
    }

    guard let rman = source(.riRenderContext, .pxrSurface), rman.GetPath() == shader.GetPath() else { return nil }
    return source(.universalRenderContext, .usdPreviewSurface)
  }

  /// writes `shader`'s PxrSurface onto its preview with HdAkari's mapping, skipping connected inputs.
  nonisolated static func syncPreview(_ stage: UsdStage,
                                      _ shader: UsdPrim)
  {
    guard let preview = previewOf(shader) else { return }
    let t = Pixar.UsdTimeCode.Default()
    let pxr = Pixar.UsdShadeShader(shader)
    let surface = Pixar.UsdShadeShader(preview)

    /// an input a shader doesn't have comes back without a prim, which usd throws on, not just invalid.
    func authored(_ s: Pixar.UsdShadeShader,
                  _ input: Kraken.ShaderInput) -> Pixar.UsdShadeInput?
    {
      let found = s.GetInput(input.token)
      return found.IsDefined() ? found : nil
    }

    func connected(_ s: Pixar.UsdShadeShader,
                   _ input: Kraken.ShaderInput) -> Bool
    {
      authored(s, input)?.HasConnectedSource() ?? false
    }

    var pxrSurface = Pixar.HdAkariPxrSurface()
    for input in pxr.GetInputs(true)
    {
      #if compiler(>=6.4) && canImport(Usd)
        let attribute = input.GetAttrConsuming()
      #else
        let attribute = input.GetAttr()
      #endif
      var value = Pixar.VtValue()
      if attribute.Get(&value, t) { _ = Pixar.HdAkariSetPxrSurfaceInput(&pxrSurface, input.GetBaseName(), value) }
    }

    let look = Pixar.HdAkariApproximatePxrSurface(pxrSurface)
    let base = SIMD3(look.color[0], look.color[1], look.color[2])
    let emissive = SIMD3(look.emissive[0], look.emissive[1], look.emissive[2])
    let floats: [(Kraken.ShaderInput, Float, [Kraken.ShaderInput])] = [
      (.metallic, look.metallic, [.diffuseGain, .specularFaceColor]),
      (.roughness, look.roughness, [.specularRoughness]),
      (.opacity, look.opacity, [.presence]),
    ]
    let colors: [(Kraken.ShaderInput, SIMD3<Float>, [Kraken.ShaderInput])] = [
      (.diffuseColor, base, [.diffuseColor, .specularFaceColor]),
      (.emissiveColor, emissive, [.glowColor, .glowGain]),
    ]
    let free =
    { (input: Kraken.ShaderInput, from: [Kraken.ShaderInput]) in
      !connected(surface, input) && !from.contains(where: { connected(pxr, $0) })
    }

    _ = Kraken.Authoring.edit(stage, preview.GetPath().string)
    { prim, _ in
      var target = Pixar.UsdShadeShader(prim)
      for (input, value, from) in floats where free(input, from)
      {
        _ = target.CreateInput(input.token, .float).set(value)
      }

      for (input, value, from) in colors where free(input, from)
      {
        _ = target.CreateInput(input.token, .color3f).set(Pixar.GfVec3f(value.x, value.y, value.z))
      }

      return true
    }
  }

  /// every material on the stage by path
  nonisolated static func materials(_ stage: UsdStage) -> [String]
  {
    stage.traverse().filter { $0.isA(.material) }.map { $0.GetPath().string }
  }

  /// binds the material at `material` to the prim at `path`.
  @discardableResult
  nonisolated static func bindMaterial(_ stage: UsdStage,
                                       _ path: String,
                                       _ material: String) -> Bool
  {
    let found = stage.GetPrimAtPath(Sdf.Path(material))
    guard found.isValid, found.isA(.material) else { return false }
    return Kraken.Authoring.edit(stage, path)
    { prim, _ in
      guard !prim.IsInstanceProxy() else { return false }
      return UsdShade.MaterialBindingAPI.apply(prim).bind(Pixar.UsdShadeMaterial(found))
    }
  }

  nonisolated static func newMaterial(_ stage: UsdStage,
                                      _ path: String) -> String
  {
    guard let target = prim(stage, path), !target.IsInstanceProxy() else { return "" }
    return newMaterial(stage, binding: target)
  }

  /// a new material in a scope, bound to a prim when given
  nonisolated static func newMaterial(_ stage: UsdStage,
                                      binding target: UsdPrim?,
                                      named name: String = "Material",
                                      in scopePath: String = "") -> String
  {
    let department = Kraken.Authoring.department(stage)
    Pixar.HdAkariJournalWatch(department)
    let previous = Kraken.Authoring.editTarget(stage)
    stage.SetEditTarget(Kraken.Authoring.departmentTarget(stage))
    defer { stage.SetEditTarget(previous) }
    let home = stage.GetDefaultPrim()
    let owner: Pixar.SdfPath = home.isValid ? home.getPath() : Sdf.Path.absoluteRootPath()
    let scope = scopePath.isEmpty ? owner.AppendChild(Tf.Token("Materials")) : Sdf.Path(scopePath)
    if !stage.GetPrimAtPath(scope).isValid { _ = stage.DefinePrim(scope, .scope) }
    let materialPath = uniqueChild(stage, scope, name.isEmpty ? "Material" : name)
    let material = UsdShade.Material.define(stage, path: materialPath)
    var shader = UsdShade.Shader.define(stage,
                                        path: materialPath.AppendChild(UsdShade.Shader.ShaderId.pxrSurface.getToken()))
    _ = shader.createIdAttr(.pxrSurface)
    func input(_ input: Kraken.ShaderInput,
               _ type: Sdf.ValueTypeName) -> Pixar.UsdShadeInput
    {
      shader.CreateInput(input.token, type)
    }

    _ = input(.diffuseGain, .float).set(Float(1))
    _ = input(.diffuseColor, .color3f).set(Pixar.GfVec3f(0.8, 0.8, 0.8))
    _ = input(.specularFaceColor, .color3f).set(Pixar.GfVec3f(0.04, 0.04, 0.04))
    _ = input(.specularEdgeColor, .color3f).set(Pixar.GfVec3f(1, 1, 1))
    _ = input(.specularRoughness, .float).set(Float(0.5))
    _ = input(.clearcoatFaceColor, .color3f).set(Pixar.GfVec3f(0, 0, 0))
    _ = input(.clearcoatRoughness, .float).set(Float(0.03))
    _ = input(.glowGain, .float).set(Float(0))
    _ = input(.glowColor, .color3f).set(Pixar.GfVec3f(1, 1, 1))
    _ = input(.presence, .float).set(Float(1))
    let bxdf = shader.CreateOutput(Tf.Token("out"), .token)
    _ = material.createSurfaceOutput(renderContext: .riRenderContext).ConnectToSource(bxdf)
    var preview = UsdShade.Shader.define(stage, path: materialPath.AppendChild(Tf.Token("PreviewSurface")))
    _ = preview.createIdAttr(.usdPreviewSurface)
    let surface = preview.CreateOutput(.surface, .token)
    _ = material.createSurfaceOutput().ConnectToSource(surface)
    if let target, !target.IsInstanceProxy() { _ = UsdShade.MaterialBindingAPI.apply(target).bind(material) }
    syncPreview(stage, shader.GetPrim())
    return materialPath.string
  }
}
