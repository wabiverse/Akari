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

extension Kraken.GltfImport
{
  /// The parts of a gltf file's materials that Kraken reads.
  struct Paint: Decodable
  {
    struct Map: Decodable
    {
      var index: Int
      var texCoord: Int?
      /// How strong a normal map is.
      var scale: Double?
    }

    struct Rough: Decodable
    {
      var baseColorFactor: [Double]?
      var baseColorTexture: Map?
      var metallicFactor: Double?
      var roughnessFactor: Double?
      var metallicRoughnessTexture: Map?
    }

    struct Extras: Decodable
    {
      struct Strength: Decodable { var emissiveStrength: Double? }

      struct Bend: Decodable { var ior: Double? }

      struct Coat: Decodable
      {
        var clearcoatFactor: Double?
        var clearcoatRoughnessFactor: Double?
      }

      var strength: Strength?
      var bend: Bend?
      var coat: Coat?

      enum CodingKeys: String, CodingKey
      {
        case strength = "KHR_materials_emissive_strength"
        case bend = "KHR_materials_ior"
        case coat = "KHR_materials_clearcoat"
      }
    }

    var name: String?
    var pbrMetallicRoughness: Rough?
    var normalTexture: Map?
    var occlusionTexture: Map?
    var emissiveTexture: Map?
    var emissiveFactor: [Double]?
    var alphaMode: String?
    var alphaCutoff: Double?
    var doubleSided: Bool?
    var extensions: Extras?
  }

  struct Texture: Decodable
  {
    var source: Int?
    var sampler: Int?
  }

  struct Picture: Decodable
  {
    var uri: String?
    var bufferView: Int?
  }

  struct Wrap: Decodable
  {
    var wrapS: Int?
    var wrapT: Int?
  }

  /// A picture that a material reads, either a file of its own or bytes from inside the gltf.
  enum Source
  {
    case file(URL)
    case bytes(Data)
  }

  /// Every material of a file with the pictures they read.
  struct Paints
  {
    var materials: [Paint] = []
    var textures: [Texture] = []
    var wraps: [Wrap] = []
    /// The pictures by their place in the file. One that can't be read is nil.
    var pictures: [Source?] = []

    nonisolated init() {}
  }

  /// Finds the bytes or the file of every picture. A picture outside the gltf's own folder isn't followed.
  nonisolated static func paints(_ contents: Contents,
                                 _ buffers: [Data],
                                 beside url: URL) -> Paints
  {
    var out = Paints()
    out.materials = contents.materials ?? []
    out.textures = contents.textures ?? []
    out.wraps = contents.samplers ?? []
    let folder = url.deletingLastPathComponent().standardizedFileURL
    let views = contents.bufferViews ?? []
    out.pictures = (contents.images ?? []).map
    { picture in
      if let v = picture.bufferView, views.indices.contains(v), buffers.indices.contains(views[v].buffer)
      {
        let data = buffers[views[v].buffer]
        let from = views[v].byteOffset ?? 0
        guard let size = views[v].byteLength,
              from >= 0,
              size > 0,
              from <= data.count,
              size <= data.count - from
        else { return nil }

        return .bytes(data.subdata(in: data.startIndex + from ..< data.startIndex + from + size))
      }
      guard let uri = picture.uri else { return nil }

      if uri.hasPrefix("data:"), let comma = uri.firstIndex(of: ",")
      {
        return Data(base64Encoded: String(uri[uri.index(after: comma)...])).map { .bytes($0) }
      }
      let file = folder.appendingPathComponent(uri.removingPercentEncoding ?? uri).standardizedFileURL
      guard file.path.hasPrefix(folder.path + "/"), FileManager.default.fileExists(atPath: file.path) else { return nil }

      return .file(file)
    }
    return out
  }

  /// Writes the materials that the meshes use as preview surfaces in a scope of their own under `root`, and returns each
  /// one's path by its place in the file. Pictures from inside the gltf are written to `folder`.
  nonisolated static func author(_ stage: UsdStage,
                                 _ paints: Paints,
                                 used: Set<Int>,
                                 under root: Pixar.SdfPath,
                                 pictures folder: URL?) -> [Int: Pixar.SdfPath]
  {
    let wanted = used.filter { paints.materials.indices.contains($0) }.sorted()
    guard !wanted.isEmpty else { return [:] }

    let scope = Kraken.SceneEdit.uniqueChild(stage, root, "Materials")
    _ = stage.DefinePrim(scope, .scope)
    let files = files(paints,
                      folder,
                      beside: Kraken.Authoring.identifier(Kraken.Authoring.department(stage)))
    var made: [Int: Pixar.SdfPath] = [:]
    for i in wanted
    {
      let paint = paints.materials[i]
      let path = Kraken.SceneEdit.uniqueChild(stage, scope, paint.name ?? "Material")
      write(stage,
            paint,
            paints,
            files,
            at: path)
      made[i] = path
    }
    return made
  }

  /// Returns the asset path of every picture, after writing the ones that come from inside the gltf. The path is relative
  /// when the picture sits under the folder of the layer that names it, so that the two can move together.
  private nonisolated static func files(_ paints: Paints,
                                        _ folder: URL?,
                                        beside layer: String) -> [String?]
  {
    let home = !layer.hasPrefix("/") ? nil : URL(fileURLWithPath: layer).deletingLastPathComponent().standardizedFileURL.path + "/"
    return paints.pictures.enumerated().map
    { i, picture -> String? in
      let file: URL
      switch picture
      {
        case nil:
          return nil
        case let .file(url):
          file = url
        case let .bytes(data):
          guard let folder else { return nil }

          let kind = data.starts(with: [0xFF, 0xD8]) ? "jpg" : data.starts(with: Array("RIFF".utf8)) ? "webp" : "png"
          file = folder.appendingPathComponent("image\(i).\(kind)")
          do
          {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: file, options: .atomic)
          }
          catch
          {
            Console.error("couldn't write \(file.lastPathComponent): \(error)", from: .akari)
            return nil
          }
      }
      let path = file.standardizedFileURL.path
      if let home, path.hasPrefix(home) { return "./" + path.dropFirst(home.count) }

      return path
    }
  }

  private nonisolated static func write(_ stage: UsdStage,
                                        _ paint: Paint,
                                        _ paints: Paints,
                                        _ files: [String?],
                                        at path: Pixar.SdfPath)
  {
    let material = UsdShade.Material.define(stage, path: path)
    var surface = UsdShade.Shader.define(stage, path: path.AppendChild(Tf.Token("PreviewSurface")))
    _ = surface.createIdAttr(.usdPreviewSurface)
    _ = material.createSurfaceOutput().ConnectToSource(surface.CreateOutput(.surface, .token))

    func input(_ name: Kraken.ShaderInput,
               _ value: Double)
    {
      _ = surface.CreateInput(name.token, .float).set(Float(value))
    }
    func color(_ values: [Double]) -> Pixar.GfVec3f
    {
      Pixar.GfVec3f(Float(values[0]), Float(values[1]), Float(values[2]))
    }

    /// Makes an input and returns its attribute, which takes the kinds of value that an input doesn't.
    func attribute(_ shader: inout UsdShade.Shader,
                   _ name: Tf.Token,
                   _ type: Sdf.ValueTypeName) -> Usd.Attribute
    {
      _ = shader.CreateInput(name, type)
      return shader.GetPrim().GetAttribute(Tf.Token("inputs:" + name.string))
    }

    /// Makes the shader that reads a map, with the factor its values are multiplied by.
    func texture(_ map: Paint.Map?,
                 _ name: String,
                 isColor: Bool,
                 scale: Pixar.GfVec4f = Pixar.GfVec4f(1, 1, 1, 1),
                 bias: Pixar.GfVec4f? = nil) -> UsdShade.Shader?
    {
      guard let map,
            paints.textures.indices.contains(map.index),
            let source = paints.textures[map.index].source,
            files.indices.contains(source),
            let file = files[source]
      else { return nil }

      let readerPath = path.AppendChild(Tf.Token("Reader"))
      var reader = UsdShade.Shader.define(stage, path: readerPath)
      _ = reader.createIdAttr(.usdPrimvarReaderFloat2)
      _ = attribute(&reader, Tf.Token("varname"), .string).Set(std.string("st"), Pixar.UsdTimeCode.Default())

      var shader = UsdShade.Shader.define(stage, path: path.AppendChild(Tf.Token(name)))
      _ = shader.createIdAttr(.usdUVTexture)
      _ = attribute(&shader, Kraken.ShaderInput.file.token, .asset).set(Pixar.SdfAssetPath(std.string(file)))
      _ = attribute(&shader, Tf.Token("sourceColorSpace"), .token)
        .Set(Tf.Token(isColor ? "sRGB" : "raw"), Pixar.UsdTimeCode.Default())
      _ = shader.CreateInput(Tf.Token("st"), .float2).ConnectToSource(reader.CreateOutput(Tf.Token("result"), .float2))
      let wrap = paints.textures[map.index].sampler.flatMap { paints.wraps.indices.contains($0) ? paints.wraps[$0] : nil }
      for (name, mode) in [
        ("wrapS", wrap?.wrapS),
        ("wrapT", wrap?.wrapT),
      ]
      {
        let how = mode == 33071 ? "clamp" : mode == 33648 ? "mirror" : "repeat"
        _ = attribute(&shader, Tf.Token(name), .token).Set(Tf.Token(how), Pixar.UsdTimeCode.Default())
      }
      if scale != Pixar.GfVec4f(1, 1, 1, 1) { _ = attribute(&shader, Tf.Token("scale"), .float4).Set(scale, Pixar.UsdTimeCode.Default()) }
      if let bias { _ = attribute(&shader, Tf.Token("bias"), .float4).Set(bias, Pixar.UsdTimeCode.Default()) }
      return shader
    }
    func connect(_ name: Kraken.ShaderInput,
                 _ type: Sdf.ValueTypeName,
                 to shader: UsdShade.Shader,
                 _ channel: String)
    {
      var shader = shader
      let output = shader.CreateOutput(Tf.Token(channel), channel == "rgb" ? .float3 : .float)
      _ = surface.CreateInput(name.token, type).ConnectToSource(output)
    }

    let base = paint.pbrMetallicRoughness
    let tint = base?.baseColorFactor.flatMap { $0.count == 4 ? $0 : nil } ?? [1, 1, 1, 1]
    let isClear = paint.alphaMode == "BLEND" || paint.alphaMode == "MASK"
    if let map = texture(base?.baseColorTexture,
                         "BaseColor",
                         isColor: true,
                         scale: Pixar.GfVec4f(Float(tint[0]),
                                              Float(tint[1]),
                                              Float(tint[2]),
                                              Float(tint[3])))
    {
      connect(.diffuseColor,
              .color3f,
              to: map,
              "rgb")
      if isClear
      {
        connect(.opacity,
                .float,
                to: map,
                "a")
      }
    }
    else
    {
      _ = surface.CreateInput(Kraken.ShaderInput.diffuseColor.token, .color3f).set(color(tint))
      if isClear { input(.opacity, tint[3]) }
    }
    if paint.alphaMode == "MASK" { input(.opacityThreshold, paint.alphaCutoff ?? 0.5) }

    // One picture holds the roughness in green and the metalness in blue.
    let rough = base?.roughnessFactor ?? 1
    let metal = base?.metallicFactor ?? 1
    if let map = texture(base?.metallicRoughnessTexture,
                         "RoughMetal",
                         isColor: false,
                         scale: Pixar.GfVec4f(1,
                                              Float(rough),
                                              Float(metal),
                                              1))
    {
      connect(.roughness,
              .float,
              to: map,
              "g")
      connect(.metallic,
              .float,
              to: map,
              "b")
    }
    else
    {
      input(.roughness, rough)
      input(.metallic, metal)
    }

    let bump = Float(paint.normalTexture?.scale ?? 1)
    if let map = texture(paint.normalTexture,
                         "Normal",
                         isColor: false,
                         scale: Pixar.GfVec4f(2 * bump,
                                              2 * bump,
                                              2,
                                              1),
                         bias: Pixar.GfVec4f(-bump,
                                             -bump,
                                             -1,
                                             0))
    {
      connect(.normal,
              .normal3f,
              to: map,
              "rgb")
    }
    if let map = texture(paint.occlusionTexture, "Occlusion", isColor: false)
    {
      connect(.occlusion,
              .float,
              to: map,
              "r")
    }

    let strength = paint.extensions?.strength?.emissiveStrength ?? 1
    let glow = (paint.emissiveFactor.flatMap { $0.count == 3 ? $0 : nil } ?? [0, 0, 0]).map { $0 * strength }
    if glow.contains(where: { $0 > 0 })
    {
      if let map = texture(paint.emissiveTexture,
                           "Emissive",
                           isColor: true,
                           scale: Pixar.GfVec4f(Float(glow[0]),
                                                Float(glow[1]),
                                                Float(glow[2]),
                                                1))
      {
        connect(.emissiveColor,
                .color3f,
                to: map,
                "rgb")
      }
      else
      {
        _ = surface.CreateInput(Kraken.ShaderInput.emissiveColor.token, .color3f).set(color(glow))
      }
    }

    if let ior = paint.extensions?.bend?.ior { input(.ior, ior) }
    if let coat = paint.extensions?.coat, let much = coat.clearcoatFactor, much > 0
    {
      input(.clearcoat, much)
      input(.clearcoatRoughness, coat.clearcoatRoughnessFactor ?? 0)
    }
  }
}
