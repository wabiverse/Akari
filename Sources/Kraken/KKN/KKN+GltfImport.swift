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

extension Kraken
{
  /// Reads gltf files. A character comes in as a usd skel character, with its skeleton, the weights that bind its
  /// meshes and every animation as a clip. Anything else comes in as plain meshes.
  enum GltfImport
  {
    typealias Pose = Kraken.GameStage
    typealias Matrix = Pose.Matrix
    typealias Failure = MeshImport.Failure

    nonisolated static let extensions: Set<String> = [
      "glb",
      "gltf",
    ]

    // MARK: the file

    /// The parts of a gltf file's json that Kraken reads.
    struct Contents: Decodable
    {
      struct Buffer: Decodable
      {
        var uri: String?
      }

      struct View: Decodable
      {
        var buffer: Int
        var byteOffset: Int?
        var byteLength: Int?
        var byteStride: Int?
      }

      struct Accessor: Decodable
      {
        struct Sparse: Decodable {}

        var bufferView: Int?
        var byteOffset: Int?
        var componentType: Int
        var normalized: Bool?
        var count: Int
        var type: String
        var sparse: Sparse?
      }

      struct Node: Decodable
      {
        var name: String?
        var children: [Int]?
        var mesh: Int?
        var skin: Int?
        var matrix: [Double]?
        var translation: [Double]?
        var rotation: [Double]?
        var scale: [Double]?
      }

      struct Mesh: Decodable
      {
        struct Primitive: Decodable
        {
          var attributes: [String: Int]
          var indices: Int?
          var material: Int?
          var mode: Int?
        }

        var name: String?
        var primitives: [Primitive]
      }

      struct Skin: Decodable
      {
        var joints: [Int]
        var inverseBindMatrices: Int?
      }

      struct Animation: Decodable
      {
        struct Channel: Decodable
        {
          struct Target: Decodable
          {
            var node: Int?
            var path: String
          }

          var sampler: Int
          var target: Target
        }

        struct Sampler: Decodable
        {
          var input: Int
          var output: Int
          var interpolation: String?
        }

        var name: String?
        var channels: [Channel]
        var samplers: [Sampler]
      }

      var extensionsRequired: [String]?
      var buffers: [Buffer]?
      var bufferViews: [View]?
      var accessors: [Accessor]?
      var nodes: [Node]?
      var meshes: [Mesh]?
      var skins: [Skin]?
      var animations: [Animation]?
      var materials: [Paint]?
      var textures: [Texture]?
      var images: [Picture]?
      var samplers: [Wrap]?
    }

    /// The skeleton of a character, with every parent before its children.
    struct Skeleton
    {
      /// The node each joint is.
      var nodes: [Int] = []
      var names: [String] = []
      var rest: [Matrix] = []
      var bind: [Matrix] = []
    }

    struct Mesh
    {
      var part: MeshImport.Part
      /// How the points follow the skeleton's joints, or nil for a mesh that no joint moves.
      var weights: SkinWeights?
    }

    /// The movement of one node over a clip.
    struct Track
    {
      enum Channel: String
      {
        case translation
        case rotation
        case scale
      }

      var node: Int
      var channel: Channel
      var times: [Double]
      var values: [Double]
      var interpolation: String

      /// Returns the value at a time in seconds.
      nonisolated func value(at time: Double) -> SIMD4<Double>
      {
        let width = channel == .rotation ? 4 : 3
        let cubic = interpolation == "CUBICSPLINE"

        /// A cubic key holds the tangent coming in, the value and the tangent going out.
        func key(_ i: Int,
                 _ part: Int = 1) -> SIMD4<Double>
        {
          let from = cubic ? (i * 3 + part) * width : i * width
          var out = SIMD4<Double>()
          for k in 0 ..< width
          {
            out[k] = values[from + k]
          }
          return out
        }

        guard let last = times.indices.last else { return SIMD4() }
        guard time > times[0] else { return key(0) }
        guard time < times[last] else { return key(last) }

        var low = 0
        var high = last
        while high - low > 1
        {
          let middle = (low + high) / 2
          if times[middle] <= time { low = middle } else { high = middle }
        }
        if interpolation == "STEP" { return key(low) }

        let span = times[high] - times[low]
        let t = (time - times[low]) / span
        var from = key(low)
        var to = key(high)
        if cubic
        {
          let t2 = t * t
          let t3 = t2 * t
          from = from * (2 * t3 - 3 * t2 + 1) + key(low, 2) * (span * (t3 - 2 * t2 + t))
          to = to * (3 * t2 - 2 * t3) + key(high, 0) * (span * (t3 - t2))
          return channel == .rotation ? Pose.normalized(from + to) : from + to
        }
        if channel == .rotation
        {
          return Pose.mix(Pose.Joint(rotation: from),
                          Pose.Joint(rotation: to),
                          t).rotation
        }
        return from + (to - from) * t
      }
    }

    struct Clip
    {
      var name: String
      var seconds: Double
      var tracks: [Track]
    }

    /// Everything read from one file, y up and in meters as gltf always is.
    struct Scene
    {
      var nodes: [Pose.Joint] = []
      var parents: [Int] = []
      var skeleton: Skeleton?
      var meshes: [Mesh] = []
      var clips: [Clip] = []
      var paints = Paints()

      /// Returns where a node stands in the file, given where each one stands in its parent.
      nonisolated func world(_ node: Int,
                             _ locals: [Pose.Joint]) -> Matrix
      {
        var out = Pose.matrix(locals[node])
        var p = parents[node]
        while p >= 0
        {
          out = Pose.multiply(out, Pose.matrix(locals[p]))
          p = parents[p]
        }
        return out
      }

      /// Returns every joint of the skeleton in its parent joint's space, given where each node stands in its parent.
      /// Nodes between two joints are folded into the lower one.
      nonisolated func pose(_ locals: [Pose.Joint]) -> [Matrix]
      {
        guard let skeleton else { return [] }

        let joints = Set(skeleton.nodes)
        return skeleton.nodes.map
        { node in
          var out = Pose.matrix(locals[node])
          var p = parents[node]
          while p >= 0, !joints.contains(p)
          {
            out = Pose.multiply(out, Pose.matrix(locals[p]))
            p = parents[p]
          }
          return out
        }
      }

      /// Returns every joint of the skeleton in its parent joint's space at a time in seconds of a clip.
      nonisolated func pose(_ clip: Clip,
                            at time: Double) -> [Matrix]
      {
        var locals = nodes
        for track in clip.tracks
        {
          let v = track.value(at: time)
          switch track.channel
          {
            case .translation: locals[track.node].translation = SIMD3(v.x, v.y, v.z)
            case .rotation: locals[track.node].rotation = Pose.normalized(v)
            case .scale: locals[track.node].scale = SIMD3(v.x, v.y, v.z)
          }
        }
        return pose(locals)
      }
    }

    // MARK: reading

    /// Reads a file and the buffers beside it.
    nonisolated static func read(_ url: URL,
                                 _ options: MeshImport.Options = MeshImport.Options()) throws -> Scene
    {
      let data = try Data(contentsOf: url)
      let (json, binary) = try chunks(data, url)
      let contents: Contents
      do
      {
        contents = try JSONDecoder().decode(Contents.self, from: json)
      }
      catch
      {
        throw Failure(description: "\(url.lastPathComponent) isn't a gltf file Kraken can read")
      }

      if let needed = contents.extensionsRequired?.first(where: { $0.hasPrefix("KHR_draco") || $0.hasPrefix("EXT_meshopt") })
      {
        throw Failure(description: "\(url.lastPathComponent) is compressed with \(needed), which Kraken doesn't read")
      }

      let buffers = try (contents.buffers ?? []).map
      { buffer -> Data in
        guard let uri = buffer.uri else { return binary }

        if uri.hasPrefix("data:"), let comma = uri.firstIndex(of: ",")
        {
          return Data(base64Encoded: String(uri[uri.index(after: comma)...])) ?? Data()
        }

        // A buffer sits beside its file, so a name that leads anywhere else isn't followed.
        let name = uri.removingPercentEncoding ?? uri
        let folder = url.deletingLastPathComponent().standardizedFileURL
        let file = folder.appendingPathComponent(name).standardizedFileURL
        guard file.path.hasPrefix(folder.path + "/")
        else { throw Failure(description: "\(url.lastPathComponent) names a buffer outside its own folder") }

        return try Data(contentsOf: file)
      }
      var found = try scene(contents, buffers)
      if options.takesMaterials
      {
        found.paints = paints(contents,
                              buffers,
                              beside: url)
      }
      if !options.takesAnimations { found.clips = [] }
      found.meshes = !options.takesMeshes ? [] : found.meshes.map
      { mesh in
        var mesh = mesh
        if options.mergesVertices
        {
          let (part, kept) = MeshImport.merged(mesh.part)
          mesh.part = part
          mesh.weights = mesh.weights?.taking(kept)
        }
        mesh.part = MeshImport.shaded(mesh.part, options.shading)
        return mesh
      }
      return found
    }

    /// Splits a binary gltf into its json and its buffer. A text one is all json.
    private nonisolated static func chunks(_ data: Data,
                                           _ url: URL) throws -> (json: Data, binary: Data)
    {
      func word(_ at: Int) -> Int
      {
        data.withUnsafeBytes { Int($0.loadUnaligned(fromByteOffset: at, as: UInt32.self).littleEndian) }
      }

      guard data.count >= 20, word(0) == 0x4654_6C67 else { return (data, Data()) }

      var json = Data()
      var binary = Data()
      var at = 12
      while at + 8 <= data.count
      {
        let size = word(at)
        let kind = word(at + 4)
        guard at + 8 + size <= data.count else { throw Failure(description: "\(url.lastPathComponent) is cut short") }

        let chunk = data.subdata(in: at + 8 ..< at + 8 + size)
        if kind == 0x4E4F_534A { json = chunk } else if kind == 0x004E_4942 { binary = chunk }
        at += 8 + size
      }
      return (json, binary)
    }

    /// Returns the numbers an accessor holds and how many make up one element.
    private nonisolated static func numbers(_ contents: Contents,
                                            _ buffers: [Data],
                                            _ index: Int) throws -> (values: [Double], width: Int)
    {
      let widths = [
        "SCALAR": 1,
        "VEC2": 2,
        "VEC3": 3,
        "VEC4": 4,
        "MAT4": 16,
      ]
      let sizes = [
        5120: 1,
        5121: 1,
        5122: 2,
        5123: 2,
        5125: 4,
        5126: 4,
      ]
      guard let accessors = contents.accessors,
            accessors.indices.contains(index),
            accessors[index].sparse == nil,
            accessors[index].count >= 0,
            let width = widths[accessors[index].type],
            let size = sizes[accessors[index].componentType]
      else { throw Failure(description: "the file stores its numbers in a way Kraken doesn't read") }

      let accessor = accessors[index]
      guard let v = accessor.bufferView
      else
      {
        return ([Double](repeating: 0,
                         count: accessor.count * width), width)
      }
      guard let views = contents.bufferViews, views.indices.contains(v), buffers.indices.contains(views[v].buffer)
      else { throw Failure(description: "the file is missing some of its numbers") }

      let view = views[v]
      let data = buffers[view.buffer]
      let step = view.byteStride ?? width * size
      let start = (view.byteOffset ?? 0) + (accessor.byteOffset ?? 0)
      guard start >= 0,
            step > 0,
            accessor.count == 0 || start + (accessor.count - 1) * step + width * size <= data.count
      else { throw Failure(description: "the file is cut short") }

      let normalized = accessor.normalized ?? false
      var values: [Double] = []
      values.reserveCapacity(accessor.count * width)
      data.withUnsafeBytes
      { raw in
        for i in 0 ..< accessor.count
        {
          for k in 0 ..< width
          {
            let at = start + i * step + k * size
            switch accessor.componentType
            {
              case 5120:
                let n = Double(raw.loadUnaligned(fromByteOffset: at, as: Int8.self))
                values.append(normalized ? max(n / 127, -1) : n)
              case 5121:
                let n = Double(raw[at])
                values.append(normalized ? n / 255 : n)
              case 5122:
                let n = Double(Int16(littleEndian: raw.loadUnaligned(fromByteOffset: at, as: Int16.self)))
                values.append(normalized ? max(n / 32767, -1) : n)
              case 5123:
                let n = Double(UInt16(littleEndian: raw.loadUnaligned(fromByteOffset: at, as: UInt16.self)))
                values.append(normalized ? n / 65535 : n)
              case 5125:
                values.append(Double(UInt32(littleEndian: raw.loadUnaligned(fromByteOffset: at,
                                                                            as: UInt32.self))))
              default:
                let bits = UInt32(littleEndian: raw.loadUnaligned(fromByteOffset: at, as: UInt32.self))
                values.append(Double(Float(bitPattern: bits)))
            }
          }
        }
      }
      return (values, width)
    }

    /// Lays a file out as a skeleton, its meshes and its clips.
    private nonisolated static func scene(_ contents: Contents,
                                          _ buffers: [Data]) throws -> Scene
    {
      let nodes = contents.nodes ?? []
      var out = Scene()
      out.nodes = nodes.map(joint)
      out.parents = [Int](repeating: -1, count: nodes.count)
      for (i, node) in nodes.enumerated()
      {
        for child in node.children ?? [] where nodes.indices.contains(child)
          && child != i
          && out.parents[child] < 0
        {
          out.parents[child] = i
        }
      }

      // A chain of parents that never ends would hang every walk up it.
      for i in nodes.indices
      {
        var steps = 0
        var p = out.parents[i]
        while p >= 0
        {
          steps += 1
          guard steps <= nodes.count else { throw Failure(description: "the file's nodes hold each other in a circle") }

          p = out.parents[p]
        }
      }

      let skins = contents.skins ?? []
      out.skeleton = try skeleton(contents, buffers, out)
      var index: [Int: Int] = [:]
      for (i, node) in (out.skeleton?.nodes ?? []).enumerated()
      {
        index[node] = i
      }

      let meshes = contents.meshes ?? []
      for (i, node) in nodes.enumerated()
      {
        guard let m = node.mesh, meshes.indices.contains(m) else { continue }

        let skin = node.skin.flatMap { skins.indices.contains($0) ? skins[$0] : nil }
        for primitive in meshes[m].primitives where (primitive.mode ?? 4) == 4
        {
          guard var mesh = try mesh(contents,
                                    buffers,
                                    primitive,
                                    joints: skin?.joints.map { index[$0] ?? -1 })
          else { continue }

          mesh.part.name = meshes[m].name ?? node.name ?? "Mesh"
          mesh.part.material = primitive.material
          if let look = primitive.material, let materials = contents.materials, materials.indices.contains(look)
          {
            mesh.part.doubleSided = materials[look].doubleSided ?? false
          }
          // Joints place a skinned mesh, and its node places any other.
          if mesh.weights == nil { move(&mesh.part, by: out.world(i, out.nodes)) }
          out.meshes.append(mesh)
        }
      }

      for (i, animation) in (contents.animations ?? []).enumerated()
      {
        var clip = Clip(name: animation.name ?? "Clip_\(i + 1)",
                        seconds: 0,
                        tracks: [])
        for channel in animation.channels
        {
          guard let node = channel.target.node,
                nodes.indices.contains(node),
                let path = Track.Channel(rawValue: channel.target.path),
                animation.samplers.indices.contains(channel.sampler)
          else { continue }

          let sampler = animation.samplers[channel.sampler]
          let track = try Track(node: node,
                                channel: path,
                                times: numbers(contents, buffers, sampler.input).values,
                                values: numbers(contents, buffers, sampler.output).values,
                                interpolation: sampler.interpolation ?? "LINEAR")
          let needed = track.times.count * (path == .rotation ? 4 : 3) * (track.interpolation == "CUBICSPLINE" ? 3 : 1)
          guard !track.times.isEmpty, track.values.count >= needed else { continue }

          clip.seconds = max(clip.seconds, track.times[track.times.count - 1])
          clip.tracks.append(track)
        }
        if !clip.tracks.isEmpty { out.clips.append(clip) }
      }
      return out
    }

    private nonisolated static func joint(_ node: Contents.Node) -> Pose.Joint
    {
      if let m = node.matrix, m.count == 16
      {
        // Gltf writes a matrix a column at a time, which reads the same as usd's rows.
        var matrix = Matrix()
        for k in 0 ..< 16
        {
          matrix[k] = m[k]
        }
        return Pose.joint(matrix)
      }

      var out = Pose.Joint()
      if let t = node.translation, t.count == 3 { out.translation = SIMD3(t[0], t[1], t[2]) }
      if let r = node.rotation, r.count == 4
      {
        out.rotation = Pose.normalized(SIMD4(r[0],
                                             r[1],
                                             r[2],
                                             r[3]))
      }
      if let s = node.scale, s.count == 3 { out.scale = SIMD3(s[0], s[1], s[2]) }
      return out
    }

    /// Gathers the joints of every skin into one skeleton, or returns nil when nothing is skinned.
    private nonisolated static func skeleton(_ contents: Contents,
                                             _ buffers: [Data],
                                             _ scene: Scene) throws -> Skeleton?
    {
      let nodes = contents.nodes ?? []
      var binds: [Int: Matrix] = [:]
      for skin in contents.skins ?? []
      {
        let inverse = try skin.inverseBindMatrices.map { try numbers(contents, buffers, $0).values } ?? []
        for (k, node) in skin.joints.enumerated() where nodes.indices.contains(node) && binds[node] == nil
        {
          guard inverse.count >= (k + 1) * 16
          else
          {
            binds[node] = scene.world(node, scene.nodes)
            continue
          }

          var m = Matrix()
          for i in 0 ..< 16
          {
            m[i] = inverse[k * 16 + i]
          }
          binds[node] = Pose.gf(m).GetInverse().simd
        }
      }
      guard !binds.isEmpty else { return nil }

      // Walks down from the top so that every joint comes after its parent, and names each by its path.
      var out = Skeleton()
      func add(_ node: Int,
               under path: String)
      {
        var path = path
        if let bind = binds[node]
        {
          let name = Posing.identifier(nodes[node].name ?? "Joint_\(node)")
          path += (path.isEmpty ? "" : "/") + name
          // Two joints of one parent may share a name in the file, and usd needs each path once.
          if out.names.contains(path) { path += "_\(node)" }
          out.nodes.append(node)
          out.names.append(path)
          out.bind.append(bind)
        }
        for child in nodes[node].children ?? [] where nodes.indices.contains(child)
          && scene.parents[child] == node
        {
          add(child, under: path)
        }
      }
      for i in nodes.indices where scene.parents[i] < 0
      {
        add(i, under: "")
      }

      var placed = scene
      placed.skeleton = out
      out.rest = placed.pose(scene.nodes)
      return out
    }

    /// Reads one primitive's triangles. `joints` are the skeleton's joints in the order the skin names them.
    private nonisolated static func mesh(_ contents: Contents,
                                         _ buffers: [Data],
                                         _ primitive: Contents.Mesh.Primitive,
                                         joints: [Int]?) throws -> Mesh?
    {
      func attribute(_ name: String,
                     _ width: Int) throws -> [Double]?
      {
        guard let accessor = primitive.attributes[name] else { return nil }

        let found = try numbers(contents, buffers, accessor)
        return found.width == width ? found.values : nil
      }
      guard let positions = try attribute("POSITION", 3), !positions.isEmpty else { return nil }

      let count = positions.count / 3
      var corners = try primitive.indices.map { try numbers(contents, buffers, $0).values.map { Int($0) } } ?? Array(0 ..< count)
      corners.removeLast(corners.count % 3)
      guard !corners.isEmpty, corners.allSatisfy({ $0 >= 0 && $0 < count }) else { return nil }

      var part = MeshImport.Part()
      part.points = (0 ..< count).map
      {
        SIMD3(Float(positions[$0 * 3]), Float(positions[$0 * 3 + 1]), Float(positions[$0 * 3 + 2]))
      }
      part.indices = corners.map { Int32($0) }
      part.counts = [Int32](repeating: 3, count: corners.count / 3)
      if let normals = try attribute("NORMAL", 3), normals.count == count * 3
      {
        part.normals = corners.map { SIMD3(Float(normals[$0 * 3]), Float(normals[$0 * 3 + 1]), Float(normals[$0 * 3 + 2])) }
      }
      if let uvs = try attribute("TEXCOORD_0", 2), uvs.count == count * 2
      {
        // Gltf counts a texture's rows from the top, and usd from the bottom.
        part.uvs = corners.map { SIMD2(Float(uvs[$0 * 2]), Float(1 - uvs[$0 * 2 + 1])) }
      }

      guard let joints,
            let which = try attribute("JOINTS_0", 4),
            let much = try attribute("WEIGHTS_0", 4),
            which.count == count * 4,
            much.count == count * 4
      else { return Mesh(part: part, weights: nil) }

      let more = try attribute("JOINTS_1", 4) ?? []
      let moreMuch = try attribute("WEIGHTS_1", 4) ?? []
      let shares = (0 ..< count).map
      { point -> [(joint: Int, weight: Float)] in
        var out: [(joint: Int, weight: Float)] = []
        for (names, weights) in [
          (which, much),
          (more, moreMuch),
        ] where names.count == count * 4 && weights.count == count * 4
        {
          for k in point * 4 ..< (point + 1) * 4
          {
            let joint = Int(names[k])
            guard weights[k] > 0, joints.indices.contains(joint), joints[joint] >= 0 else { continue }

            out.append((joints[joint], Float(weights[k])))
          }
        }
        return out
      }
      return Mesh(part: part, weights: SkinWeights(points: shares))
    }

    private nonisolated static func move(_ part: inout MeshImport.Part,
                                         by m: Matrix)
    {
      part.points = part.points.map { SIMD3<Float>(Rigging.place(SIMD3<Double>($0), m)) }
      // The inverse transpose keeps normals square to a surface that is scaled unevenly.
      let back = Pose.gf(m).GetInverse().simd
      part.normals = part.normals.map
      { n in
        let v = SIMD3<Double>(n)
        return SIMD3<Float>(Akari.Math.normalize(SIMD3(back[0] * v.x + back[1] * v.y + back[2] * v.z,
                                                       back[4] * v.x + back[5] * v.y + back[6] * v.z,
                                                       back[8] * v.x + back[9] * v.y + back[10] * v.z)))
      }
    }

    // MARK: writing

    /// Writes a character into the stage under one skel root named after its file, with each animation as a clip, and
    /// returns its path.
    nonisolated static func author(_ stage: UsdStage,
                                   _ scene: Scene,
                                   named name: String,
                                   options: MeshImport.Options,
                                   at xyz: SIMD3<Double> = .zero,
                                   under parentPath: String? = nil) -> String?
    {
      guard let skeleton = scene.skeleton else { return nil }

      // A character can't stand inside another one, so in a file that is one it goes beside it.
      var home = SceneEdit.home(stage, under: parentPath)
      if parentPath == nil, home.prim.isValid, home.prim.typeName.string == "SkelRoot"
      {
        home = (UsdPrim(), Sdf.Path.absoluteRootPath())
      }
      let path = SceneEdit.uniqueChild(stage, home.path, name)
      let rate = max(stage.GetTimeCodesPerSecond(), 1)
      Kraken.Authoring.inDepartment(stage, for: path)
      {
        let root = stage.DefinePrim(path, Tf.Token("SkelRoot"))
        let bones = path.AppendChild(Tf.Token("Skeleton"))
        let rig = stage.DefinePrim(bones, Tf.Token("Skeleton"))
        Rigging.define(rig,
                       names: skeleton.names,
                       rest: skeleton.rest,
                       bind: skeleton.bind)
        _ = rig.AddAppliedSchema(Tf.Token("SkelBindingAPI"))
        _ = root.AddAppliedSchema(Tf.Token("SkelBindingAPI"))
        let relationship = root.CreateRelationship(Rigging.skeletonName, false)
        relationship.targets = [bones]

        let looks = GltfImport.author(stage,
                                      scene.paints,
                                      used: Set(scene.meshes.compactMap(\.part.material)),
                                      under: path,
                                      pictures: options.pictures)
        for mesh in scene.meshes
        {
          let child = SceneEdit.uniqueChild(stage, path, mesh.part.name)
          let prim = MeshImport.mesh(stage,
                                     child,
                                     mesh.part,
                                     looks: looks)
          guard let weights = mesh.weights else { continue }

          Rigging.attach(prim,
                         to: bones,
                         weights: weights,
                         names: skeleton.names,
                         bind: Pose.identity)
        }

        for clip in scene.clips
        {
          let child = SceneEdit.uniqueChild(stage, path, clip.name)
          let prim = stage.DefinePrim(child, Tf.Token("SkelAnimation"))
          let last = max(Int((clip.seconds * rate).rounded()), 1)
          let poses = (0 ... last).map { scene.pose(clip, at: Double($0) / rate) }
          for (frame, pose) in poses.enumerated()
          {
            _ = Pixar.HdAkariWriteSkelPose(prim,
                                           Posing.vector(skeleton.names),
                                           Posing.doubles(pose.flatMap(Posing.numbers)),
                                           Double(frame))
          }
          Posing.markSequence(prim,
                              start: 0,
                              end: Double(last))
        }

        SceneEdit.place(root,
                        at: xyz,
                        in: home)
      }
      stand(stage, path.string, options)
      return path.string
    }

    /// Turns and scales a character from the file's meters, y up, to the stage's own.
    private nonisolated static func stand(_ stage: UsdStage,
                                          _ path: String,
                                          _ options: MeshImport.Options)
    {
      let unit = Double(SceneEdit.units(stage) * options.scale)
      let yUp = SceneEdit.yUp(stage)
      let axes = options.axes(.gltf)

      /// Where one of the file's axes points on the stage.
      func turned(_ axis: SIMD3<Float>) -> SIMD3<Double>
      {
        let zUp = SIMD3((axis * axes.right).sum(), (axis * axes.forward).sum(), (axis * axes.up).sum())
        return SIMD3<Double>(SceneEdit.toStage(zUp,
                                               unit: 1,
                                               yUp: yUp)) * unit
      }
      let turn = Pose.matrix(x: turned(SIMD3(1, 0, 0)),
                             y: turned(SIMD3(0, 1, 0)),
                             z: turned(SIMD3(0, 0, 1)),
                             origin: .zero)
      guard turn != Pose.identity else { return }

      var cache = Pixar.UsdGeomXformCache(Pixar.UsdTimeCode.Default())
      var resets = false
      let placed = cache.GetLocalTransformation(stage.GetPrimAtPath(Sdf.Path(path)), &resets).simd
      let local = Pose.multiply(turn, placed)
      SceneEdit.setTransform(stage, path, (0 ..< 16).map { local[$0] })
    }
  }
}
