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

  /// Returns `shader`'s definition in the sdr registry, or nil when none is registered.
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

  /// Returns the numbers of the default that the definition of the shader at `path` gives the input `name`, or nil
  /// when it isn't a shader input with a default.
  nonisolated static func definedDefault(_ stage: UsdStage,
                                         _ path: String,
                                         _ name: Tf.Token) -> [Double]?
  {
    let namespace = Tf.Token.inputs.string
    guard let prim = prim(stage, path), prim.isA(.shader), name.string.hasPrefix(namespace) else { return nil }
    let input = Tf.Token(String(name.string.dropFirst(namespace.count)))

    #if compiler(>=6.4) && canImport(Usd)
      guard let property = definition(Pixar.UsdShadeShader(prim))?.GetShaderInput(input) else { return nil }
    #else
      guard let property = definition(Pixar.UsdShadeShader(prim))?.__GetShaderInputUnsafe(input).pointee else { return nil }
    #endif

    var n = [Double](repeating: .nan, count: 3)
    let count = Int(Pixar.HdAkariValueNumbers(property.defaultValueAsSdfType, &n))
    guard count > 0 else { return nil }

    return Array(n.prefix(count))
  }

  /// Returns the type that `name` takes when `prim` is a shader whose definition has that input.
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

  /// Returns what each attribute of the prim at `path` does, by attribute name. The descriptions come from the
  /// attributes' schemas and shader nodes.
  nonisolated static func documentation(_ stage: UsdStage,
                                        _ path: String) -> [String: String]
  {
    var docs: [String: String] = [:]
    for entry in Pixar.HdAkariPropertyDocs(stage, std.string(path)).map({ String($0) })
    {
      guard let tab = entry.firstIndex(of: "\t") else { continue }

      docs[String(entry[..<tab])] = String(entry[entry.index(after: tab)...])
    }
    return docs
  }

  /// Sets an attribute back to its default value in the department layer, on the given frame when the attribute is
  /// animated.
  @discardableResult
  nonisolated static func resetToDefault(_ stage: UsdStage,
                                         _ path: String,
                                         _ name: String,
                                         _ time: Double) -> Bool
  {
    Kraken.Authoring.inDepartment(stage, for: Sdf.Path(path))
    {
      Pixar.HdAkariResetToDefault(stage,
                                  std.string(path),
                                  std.string(name),
                                  time)
    }
  }

  /// Returns the shader the material tab edits for `material`: its pxr surface when it has one, which is the look
  /// akari shades, and otherwise its universal surface. The flag tells whether it is the pxr surface.
  nonisolated static func surfaceShader(_ material: Pixar.UsdShadeMaterial) -> (shader: Pixar.UsdShadeShader,
                                                                                isPxrSurface: Bool)
  {
    var ri = Pixar.TfTokenVector()
    ri.push_back(.riRenderContext)
    let rman = material.ComputeSurfaceSource(ri, nil, nil)
    var id = Tf.Token()
    let lookdev = rman.GetPrim().isValid
      && rman.GetShaderId(&id)
      && id == UsdShade.Shader.ShaderId.pxrSurface.getToken()
    if lookdev { return (rman, true) }
    if isHair(rman) { return (rman, false) }

    var contexts = Pixar.TfTokenVector()
    contexts.push_back(.universalRenderContext)
    contexts.push_back(.riRenderContext)
    return (material.ComputeSurfaceSource(contexts, nil, nil), false)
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
    out.isMaterial = prim.isA(.material)
    // A material that is picked on its own is edited directly, and geometry edits the material that is bound to it.
    let edited: Pixar.UsdShadeMaterial? = out.isMaterial ? Pixar.UsdShadeMaterial(prim)
      : out.geometry ? boundMaterial(prim) : nil
    guard let material = edited else { return out }
    out.material = material.GetPath().string
    let (shader, lookdev) = surfaceShader(material)
    guard shader.GetPrim().isValid else { return out }
    out.shader = shader.GetPath().string
    out.isPxrSurface = lookdev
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

    out.isHair = isHair(shader)
    if out.isHair
    {
      out.inputs = hairInputs(of: shader, described: described)
      return out
    }

    // Every input the definition has is listed, at its default until authored, on the page the definition puts it on.
    var listed = Set<Tf.Token>()
    if let node = definition(shader)
    {
      for name in node.shaderInputNames
      {
        // a pxr surface lists only the inputs that akari shades, so every control changes the picture
        if lookdev, !Pixar.HdAkariPxrSurfaceShades(name)
        {
          listed.insert(name)
          continue
        }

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
        a.label = lookdev ? Kraken.PxrSurfaceLayout.labels[name.string] ?? property.label.string : property.label.string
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

  /// Returns the texture file, or otherwise the shader, feeding `input`, or an empty string when nothing does.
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

  /// Returns the numbers the attribute holds at `time`, as many as its value has, or none when it has no value a
  /// number can show.
  nonisolated static func numbers(_ stage: UsdStage,
                                  _ path: String,
                                  _ name: Tf.Token,
                                  _ time: Double) -> [Double]
  {
    guard let attribute = prim(stage, path)?.attribute(named: name) else { return [] }

    var value = Pixar.VtValue()
    var n = [Double](repeating: .nan, count: 3)
    guard attribute.Get(&value, Pixar.UsdTimeCode(time)) else { return [] }

    let count = Int(Pixar.HdAkariValueNumbers(value, &n))
    return Array(n.prefix(count))
  }

  /// Animated attributes get a key at `time`, since their time samples would override a default value.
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

  /// Applies usdlux's shaping or shadow api to a light before one of its inputs is written, because hydra reads them as
  /// schema inputs.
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

  /// Writes up to three numbers to `attribute`, converted to its type, at `time`.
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

  /// Tags an attribute with the color space its value is in. An empty color space clears the tag back to the default.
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

  /// Marks a prim of a referenced file as deleted. Such a prim can only be turned off, so the mark tells it apart from
  /// one that was unchecked and should stay in the outliner to be checked again.
  nonisolated static var deletedKey: Pixar.TfToken
  {
    Tf.Token("akari:deleted")
  }

  /// Returns whether a prim was deleted rather than turned off.
  nonisolated static func deleted(_ prim: UsdPrim) -> Bool
  {
    !prim.IsActive() && prim.HasCustomDataKey(deletedKey)
  }

  @discardableResult
  nonisolated static func setActive(_ stage: UsdStage,
                                    _ path: String,
                                    _ active: Bool) -> Bool
  {
    Kraken.Authoring.edit(stage, path)
    { prim, _ in
      if prim.HasCustomDataKey(deletedKey) { prim.ClearCustomDataByKey(deletedKey) }
      return prim.SetActive(active)
    }
  }

  @discardableResult
  nonisolated static func setInstanceable(_ stage: UsdStage,
                                          _ path: String,
                                          _ instanceable: Bool) -> Bool
  {
    Kraken.Authoring.edit(stage, path) { prim, _ in prim.SetInstanceable(instanceable) }
  }

  /// Returns the UsdPreviewSurface on the universal surface of the material whose ri surface is `shader`.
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

  /// Writes `shader`'s PxrSurface onto the UsdPreviewSurface that other apps draw, with HdAkari's mapping. A material
  /// without one gets it on its first edit, and pictures are read the same way on both.
  nonisolated static func syncPreview(_ stage: UsdStage,
                                      _ shader: UsdPrim)
  {
    guard let preview = previewOf(shader) ?? addPreview(stage, for: shader) else { return }
    let t = Pixar.UsdTimeCode.Default()
    let pxr = Pixar.UsdShadeShader(shader)
    let surface = Pixar.UsdShadeShader(preview)

    /// An input that a shader doesn't have comes back without a prim, which usd throws on, rather than just being
    /// invalid.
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
    copyTextures(stage,
                 from: shader,
                 to: preview,
                 isMetal: look.metallic > 0.5)
  }

  /// Returns every material on the stage by path.
  nonisolated static func materials(_ stage: UsdStage) -> [String]
  {
    stage.traverse().filter { $0.isA(.material) }.map { $0.GetPath().string }
  }

  /// Binds the material at `material` to the prim at `path`.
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

  /// Makes a new material in a scope, bound to a prim when one is given.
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
