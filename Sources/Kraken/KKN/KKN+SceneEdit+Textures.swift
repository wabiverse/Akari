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

extension Kraken.SceneEdit
{
  /// What a shader input takes from a picture, which decides the reader it goes through.
  enum TextureUse
  {
    case color
    case number
    case normal
  }

  /// Puts a picture on a shader's input. An input that already reads one reads the new one in its place, with
  /// everything else about it kept.
  @discardableResult
  nonisolated static func setTexture(_ stage: UsdStage,
                                     _ shaderPath: String,
                                     _ name: Tf.Token,
                                     _ file: URL,
                                     as use: TextureUse) -> Bool
  {
    guard let surface = prim(stage, shaderPath), !surface.IsInstanceProxy() else { return false }

    if let (reader, input) = pictureReader(of: surface, name)
    {
      return Kraken.Authoring.edit(stage, reader)
      { prim, _ in
        prim.attribute(named: input)?.set(Pixar.SdfAssetPath(std.string(link(to: file, stage)))) ?? false
      }
    }

    Kraken.Authoring.inDepartment(stage, for: surface.getPath())
    {
      var id = Tf.Token()
      let isPreview = Pixar.UsdShadeShader(surface).GetShaderId(&id)
        && id == UsdShade.Shader.ShaderId.usdPreviewSurface.getToken()
      let reader = isPreview
        ? previewReader(stage,
                        beside: surface,
                        name,
                        file,
                        as: use)
        : pxrReader(stage,
                    beside: surface,
                    name,
                    file,
                    as: use)

      var shader = Pixar.UsdShadeShader(surface)
      _ = shader.CreateInput(plain(name), use.type).ConnectToSource(reader)
    }
    return true
  }

  /// Takes the picture off a shader's input, which goes back to its own value.
  @discardableResult
  nonisolated static func clearTexture(_ stage: UsdStage,
                                       _ shaderPath: String,
                                       _ name: Tf.Token) -> Bool
  {
    Kraken.Authoring.edit(stage, shaderPath)
    { prim, _ in
      guard let attribute = prim.attribute(named: name) else { return false }

      _ = attribute.ClearConnections()
      // One that comes from a referenced file can only be covered with an empty list.
      return !attribute.HasAuthoredConnections() || attribute.SetConnections(Sdf.PathVector())
    }
  }

  /// Sets the picture a light shines through, or takes it off with no file.
  @discardableResult
  nonisolated static func setLightTexture(_ stage: UsdStage,
                                          _ path: String,
                                          _ file: URL?) -> Bool
  {
    Kraken.Authoring.edit(stage, path)
    { prim, _ in
      let name = UsdLux.RectLight.names.inputs.texture.file
      guard let attribute = prim.attribute(named: name) ?? prim.createAttribute(name: name,
                                                                                typeName: .asset,
                                                                                custom: false)
      else { return false }

      return attribute.set(Pixar.SdfAssetPath(std.string(file.map { link(to: $0, stage) } ?? "")))
    }
  }

  // MARK: other apps' copy

  /// Gives a material whose only look is `shader`'s PxrSurface a UsdPreviewSurface on its universal surface, or returns
  /// nil when it is no such material.
  nonisolated static func addPreview(_ stage: UsdStage,
                                     for shader: UsdPrim) -> UsdPrim?
  {
    var owner = shader.GetParent()
    while owner.isValid, !owner.isA(.material)
    {
      owner = owner.GetParent()
    }
    guard owner.isValid, !owner.IsInstanceProxy() else { return nil }

    let material = Pixar.UsdShadeMaterial(owner)
    let universal = material.GetSurfaceOutput(.universalRenderContext)
    let hasPreview = universal.IsDefined() && universal.HasConnectedSource()
    guard !hasPreview,
          isSurface(shader,
                    of: material,
                    in: .riRenderContext) else { return nil }

    var added: UsdPrim?
    Kraken.Authoring.inDepartment(stage, for: owner.getPath())
    {
      let path = uniqueChild(stage, owner.getPath(), "PreviewSurface")
      var preview = UsdShade.Shader.define(stage, path: path)
      _ = preview.createIdAttr(.usdPreviewSurface)
      _ = material.createSurfaceOutput().ConnectToSource(preview.CreateOutput(.surface, .token))
      added = preview.GetPrim()
    }
    return added
  }

  private nonisolated static func isSurface(_ shader: UsdPrim,
                                            of material: Pixar.UsdShadeMaterial,
                                            in context: Tf.Token) -> Bool
  {
    var contexts = Pixar.TfTokenVector()
    contexts.push_back(context)
    let source = material.ComputeSurfaceSource(contexts, nil, nil)
    var id = Tf.Token()
    return source.GetPrim().isValid
      && source.GetPrim().GetPath() == shader.GetPath()
      && source.GetShaderId(&id)
      && id == UsdShade.Shader.ShaderId.pxrSurface.getToken()
  }

  /// The inputs of a PxrSurface that can read a picture, with the ones that take their place on a UsdPreviewSurface.
  private nonisolated static let pictured: [(from: Kraken.ShaderInput, to: Kraken.ShaderInput, use: TextureUse)] = [
    (.diffuseColor, .diffuseColor, .color),
    (.specularFaceColor, .diffuseColor, .color),
    (.specularRoughness, .roughness, .number),
    (.presence, .opacity, .number),
    (.glowColor, .emissiveColor, .color),
    (.bumpNormal, .normal, .normal),
  ]

  /// Sets or takes off a picture on a PxrSurface and on its copy for other apps.
  nonisolated static func pickTexture(_ stage: UsdStage,
                                      _ shaderPath: String,
                                      _ name: Tf.Token,
                                      _ file: URL?,
                                      as use: TextureUse)
  {
    if let file
    {
      setTexture(stage,
                 shaderPath,
                 name,
                 file,
                 as: use)
    }
    else { clearTexture(stage, shaderPath, name) }

    guard let shader = prim(stage, shaderPath) else { return }

    if file == nil,
       let preview = previewOf(shader),
       let copy = pictured.first(where: { $0.from.token == plain(name) })
    {
      clearTexture(stage, preview.GetPath().string, copy.to.attribute)
    }
    syncPreview(stage, shader)
  }

  /// Has the UsdPreviewSurface read the pictures its PxrSurface does. A metal's color is what it reflects.
  nonisolated static func copyTextures(_ stage: UsdStage,
                                       from shader: UsdPrim,
                                       to preview: UsdPrim,
                                       isMetal: Bool)
  {
    for pair in pictured where pair.to != .diffuseColor
      || pair.from == (isMetal ? .specularFaceColor : .diffuseColor)
    {
      // RenderMan's own texture files mean nothing to other apps
      guard let file = picture(stage, on: shader, pair.from),
            file.pathExtension.lowercased() != "tex",
            picture(stage, on: preview, pair.to) != file else { continue }

      setTexture(stage,
                 preview.GetPath().string,
                 pair.to.token,
                 file,
                 as: pair.use)
    }
  }

  /// The file of the picture an input reads.
  private nonisolated static func picture(_ stage: UsdStage,
                                          on surface: UsdPrim,
                                          _ input: Kraken.ShaderInput) -> URL?
  {
    guard let (path, name) = pictureReader(of: surface, input.token),
          let attribute = stage.GetPrimAtPath(Sdf.Path(path)).attribute(named: name) else { return nil }

    var asset = Pixar.SdfAssetPath()
    guard attribute.Get(&asset, Pixar.UsdTimeCode.Default()) else { return nil }

    #if compiler(>=6.4) && canImport(Usd)
      let resolved = String(asset.GetResolvedPathConsuming())
    #else
      let resolved = String(asset.GetResolvedPath())
    #endif
    return resolved.isEmpty ? nil : URL(fileURLWithPath: resolved).standardizedFileURL
  }

  // MARK: reading pictures

  /// The shader that reads the picture on an input, by its path and the attribute that names the file.
  private nonisolated static func pictureReader(of surface: UsdPrim,
                                                _ name: Tf.Token) -> (path: String, input: Tf.Token)?
  {
    let input = Pixar.UsdShadeShader(surface).GetInput(plain(name))
    // asking an input that isn't there for its connection aborts
    guard input.IsDefined(), input.HasConnectedSource() else { return nil }

    let producers = input.GetValueProducingAttributes(false)
    for i in 0 ..< Int(producers.size())
    {
      let reader = producers[i].GetPrim()
      for file in [
        Kraken.ShaderInput.file,
        .filename,
      ] where reader.attribute(named: file.attribute) != nil
      {
        return (reader.GetPath().string, file.attribute)
      }
    }
    return nil
  }

  /// Makes RenderMan's reader of a picture, and returns the output to plug in.
  private nonisolated static func pxrReader(_ stage: UsdStage,
                                            beside surface: UsdPrim,
                                            _ name: Tf.Token,
                                            _ file: URL,
                                            as use: TextureUse) -> Pixar.UsdShadeOutput
  {
    var reader = newReader(stage,
                           beside: surface,
                           name,
                           use == .normal ? "PxrNormalMap" : "PxrTexture")
    setAsset(&reader,
             Kraken.ShaderInput.filename.token,
             file,
             stage)
    guard use != .normal else { return reader.CreateOutput(Tf.Token("resultN"), .normal3f) }

    // Only a color saved for the screen has a curve to undo.
    let isEncoded = use == .color && ![
      "exr",
      "hdr",
      "tex",
      "ptx",
    ].contains(file.pathExtension.lowercased())
    _ = reader.CreateInput(Tf.Token("linearize"), .int)
    _ = reader.GetPrim().GetAttribute(Tf.Token("inputs:linearize")).Set(Int32(isEncoded ? 1 : 0), Pixar.UsdTimeCode.Default())
    return use == .color
      ? reader.CreateOutput(Tf.Token("resultRGB"), .color3f)
      : reader.CreateOutput(Tf.Token("resultR"), .float)
  }

  /// Makes the preview surface's reader of a picture, laid out by the mesh's own uvs, and returns the output to plug in.
  private nonisolated static func previewReader(_ stage: UsdStage,
                                                beside surface: UsdPrim,
                                                _ name: Tf.Token,
                                                _ file: URL,
                                                as use: TextureUse) -> Pixar.UsdShadeOutput
  {
    let now = Pixar.UsdTimeCode.Default()
    var places = newReader(stage,
                           beside: surface,
                           name,
                           "UsdPrimvarReader_float2")
    _ = places.CreateInput(Tf.Token("varname"), .string)
    _ = places.GetPrim().GetAttribute(Tf.Token("inputs:varname")).Set(std.string("st"), now)

    var reader = newReader(stage,
                           beside: surface,
                           name,
                           "UsdUVTexture")
    setAsset(&reader,
             Kraken.ShaderInput.file.token,
             file,
             stage)
    _ = reader.CreateInput(Tf.Token("sourceColorSpace"), .token)
    _ = reader.GetPrim().GetAttribute(Tf.Token("inputs:sourceColorSpace"))
      .Set(Tf.Token(use == .color ? "auto" : "raw"), now)
    _ = reader.CreateInput(Tf.Token("st"), .float2).ConnectToSource(places.CreateOutput(Tf.Token("result"), .float2))

    if use == .normal
    {
      for (name, value) in [
        ("scale", Pixar.GfVec4f(2, 2, 2, 1)),
        ("bias", Pixar.GfVec4f(-1, -1, -1, 0)),
      ]
      {
        _ = reader.CreateInput(Tf.Token(name), .float4)
        _ = reader.GetPrim().GetAttribute(Tf.Token("inputs:" + name)).Set(value, now)
      }
    }
    return use == .number
      ? reader.CreateOutput(Tf.Token("r"), .float)
      : reader.CreateOutput(Tf.Token("rgb"), .float3)
  }

  private nonisolated static func newReader(_ stage: UsdStage,
                                            beside surface: UsdPrim,
                                            _ name: Tf.Token,
                                            _ id: String) -> UsdShade.Shader
  {
    let title = plain(name).string
    let suffix = id.hasPrefix("UsdPrimvar") ? "Places" : "Texture"
    let path = uniqueChild(stage, surface.getPath().GetParentPath(), title.prefix(1).uppercased() + title.dropFirst() + suffix)
    let shader = UsdShade.Shader.define(stage, path: path)
    _ = shader.CreateIdAttr(Pixar.VtValue(Tf.Token(id)), false)
    return shader
  }

  private nonisolated static func setAsset(_ shader: inout UsdShade.Shader,
                                           _ name: Tf.Token,
                                           _ file: URL,
                                           _ stage: UsdStage)
  {
    _ = shader.CreateInput(name, .asset)
    shader.GetPrim().GetAttribute(Tf.Token("inputs:" + name.string)).set(Pixar.SdfAssetPath(std.string(link(to: file,
                                                                                                            stage))))
  }

  // MARK: names

  /// An input's name without the `inputs:` its attribute has.
  private nonisolated static func plain(_ name: Tf.Token) -> Tf.Token
  {
    let full = name.string
    return full.hasPrefix("inputs:") ? Tf.Token(String(full.dropFirst("inputs:".count))) : name
  }

  /// How the layer being edited names a file, relative to itself when the file is somewhere under its folder, so that
  /// the two can move together.
  nonisolated static func link(to file: URL,
                               _ stage: UsdStage) -> String
  {
    let layer = Kraken.Authoring.identifier(Kraken.Authoring.department(stage))
    let home = URL(fileURLWithPath: layer).deletingLastPathComponent().standardizedFileURL.path + "/"
    let path = file.standardizedFileURL.path
    return layer.hasPrefix("/") && path.hasPrefix(home) ? "./" + path.dropFirst(home.count) : path
  }
}

private extension Kraken.SceneEdit.TextureUse
{
  var type: Sdf.ValueTypeName
  {
    switch self
    {
      case .color: .color3f
      case .number: .float
      case .normal: .normal3f
    }
  }
}
