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

extension Kraken
{
  /// Reads mesh files that aren't usd and writes them into the stage as usd meshes.
  enum MeshImport
  {
    /// A direction in a file.
    enum Axis: String, CaseIterable
    {
      case x
      case y
      case z
      case minusX = "-x"
      case minusY = "-y"
      case minusZ = "-z"

      nonisolated var direction: SIMD3<Float>
      {
        switch self
        {
          case .x: SIMD3(1, 0, 0)
          case .y: SIMD3(0, 1, 0)
          case .z: SIMD3(0, 0, 1)
          case .minusX: SIMD3(-1, 0, 0)
          case .minusY: SIMD3(0, -1, 0)
          case .minusZ: SIMD3(0, 0, -1)
        }
      }
    }

    /// How an imported surface is shaded.
    enum Shading: String, CaseIterable
    {
      /// By the normals in the file.
      case normals
      case flat
      case smooth

      var label: String
      {
        switch self
        {
          case .normals: "Use Normal Data"
          case .flat: "Flat Shading"
          case .smooth: "Smooth Shading"
        }
      }
    }

    struct Options
    {
      /// The number of meters in one unit of the file, so a printer stl in millimeters takes 0.001.
      var scale: Float = 1

      /// The axes the file faces and points up along, or nil for the usual ones of its format.
      var forward: Axis?
      var up: Axis?

      /// The longest side a model may have in meters. A bigger one is scaled down by tens until it fits, and zero lets
      /// every size through.
      var clamp: Float = 0

      /// Whether an obj comes in as one mesh for each of its objects, or for each of its groups.
      var splitsObjects = true
      var splitsGroups = false

      var shading = Shading.normals

      /// Whether points in the same place become one. Gltf files cut a surface apart along its seams.
      var mergesVertices = false

      /// Which parts of a gltf file come in.
      var takesMeshes = true
      var takesAnimations = true
      var takesMaterials = true

      /// The folder for pictures that come out of a file.
      var pictures: URL?

      init() {}

      /// Returns the file's directions that become right, ahead and up.
      nonisolated func axes(_ format: FileFormat) -> (right: SIMD3<Float>, forward: SIMD3<Float>, up: SIMD3<Float>)
      {
        let u = (up ?? format.axes.up).direction
        var f = (forward ?? format.axes.forward).direction
        if abs((f * u).sum()) > 0.5
        {
          // A file can't face the way it points up, so it faces the way files with that axis up usually do.
          f = (abs(u.y) > 0.5 ? Axis.minusZ : .y).direction
        }
        let right = SIMD3(f.y * u.z - f.z * u.y, f.z * u.x - f.x * u.z, f.x * u.y - f.y * u.x)
        return (right, f, u)
      }
    }

    /// One object of a file, with its points still in the file's units and axes.
    struct Part
    {
      var name = "Mesh"
      var points: [SIMD3<Float>] = []
      var counts: [Int32] = []
      var indices: [Int32] = []

      /// A uv for every face corner, or empty when the file has none.
      var uvs: [SIMD2<Float>] = []

      /// A normal for every face corner, or empty when the file has none.
      var normals: [SIMD3<Float>] = []

      /// The material of the file that the part wears, by its place in the file.
      var material: Int?

      /// Whether the part shows from behind too.
      var doubleSided = false
    }

    struct Failure: Error, CustomStringConvertible
    {
      var description: String
    }

    /// What a file holds.
    enum Found
    {
      case meshes([Part], GltfImport.Paints)
      /// A skeleton with the meshes it moves and its animations.
      case character(GltfImport.Scene)
    }

    /// Reads a character from a file that holds one, and otherwise every object that has faces.
    nonisolated static func find(_ url: URL,
                                 _ options: Options = Options()) throws -> Found
    {
      let format = FileFormat(of: url)
      if format == .bvh { return try .character(BvhImport.read(url)) }
      guard format == .gltf else { return try .meshes(read(url, options), GltfImport.Paints()) }

      let scene = try GltfImport.read(url, options)
      if scene.skeleton != nil { return .character(scene) }

      let parts = scene.meshes.map(\.part)
      guard !parts.isEmpty else { throw Failure(description: "\(url.lastPathComponent) has no faces") }

      return .meshes(parts, scene.paints)
    }

    /// Reads every object in the file that has faces.
    nonisolated static func read(_ url: URL,
                                 _ options: Options = Options()) throws -> [Part]
    {
      guard let format = FileFormat(of: url)
      else
      {
        throw Failure(description: "\(url.lastPathComponent) isn't a mesh file Kraken reads")
      }

      let data = try Data(contentsOf: url, options: .mappedIfSafe)
      let name = url.deletingPathExtension().lastPathComponent

      let parts = switch format
      {
        case .obj: OBJReader.read(data, options, name: name)
        case .stl: readSTL(data, name: name).map { shaded($0, options.shading) }
        case .gltf: try GltfImport.read(url, options).meshes.map(\.part)
        case .bvh: [Part]()
      }

      let found = parts.filter { !$0.counts.isEmpty }
      guard !found.isEmpty else { throw Failure(description: "\(url.lastPathComponent) has no faces") }

      return found
    }

    /// Returns a part with the normals that the shading asks for. A part without normals is drawn smooth.
    nonisolated static func shaded(_ part: Part,
                                   _ shading: Shading) -> Part
    {
      guard shading != .normals else { return part }

      var out = part
      out.normals = []
      guard shading == .flat else { return out }

      var first = 0
      for count in part.counts.map(Int.init)
      {
        // The sum over the edges is the face's normal, however many corners it has.
        var normal = SIMD3<Float>()
        for k in 0 ..< count
        {
          let a = part.points[Int(part.indices[first + k])]
          let b = part.points[Int(part.indices[first + (k + 1) % count])]
          normal += SIMD3((a.y - b.y) * (a.z + b.z), (a.z - b.z) * (a.x + b.x), (a.x - b.x) * (a.y + b.y))
        }
        out.normals += [SIMD3<Float>](repeating: normal, count: count)
        first += count
      }
      return out
    }

    /// Joins the points of a part that sit in the same place. Returns the part and the points that were kept.
    nonisolated static func merged(_ part: Part) -> (part: Part, kept: [Int])
    {
      var out = part
      out.points = []
      var kept: [Int] = []
      var seen: [SIMD3<Float>: Int32] = [:]
      let places = part.points.enumerated().map
      { i, p -> Int32 in
        if let same = seen[p] { return same }

        let place = Int32(out.points.count)
        seen[p] = place
        out.points.append(p)
        kept.append(i)
        return place
      }
      out.indices = part.indices.map { places[Int($0)] }
      return (out, kept)
    }

    /// Returns the scale to import at, brought down by tens until the longest side fits the clamp.
    nonisolated static func fitted(_ points: some Sequence<SIMD3<Float>>,
                                   _ options: Options) -> Float
    {
      guard options.clamp > 0, options.scale.isFinite else { return options.scale }

      var low = SIMD3<Float>(repeating: .infinity)
      var high = SIMD3<Float>(repeating: -.infinity)
      for p in points
      {
        low = pointwiseMin(low, p)
        high = pointwiseMax(high, p)
      }
      let side = (high - low).max() * abs(options.scale)
      guard side.isFinite, side > options.clamp else { return options.scale }

      return options.scale * pow(10, -log10(side / options.clamp).rounded(.up))
    }

    /// Writes the parts as meshes under one new prim named after the file, and returns its path.
    nonisolated static func author(_ stage: UsdStage,
                                   _ parts: [Part],
                                   _ paints: GltfImport.Paints = GltfImport.Paints(),
                                   named name: String,
                                   format: FileFormat,
                                   options: Options,
                                   at xyz: SIMD3<Double> = .zero,
                                   under parentPath: String? = nil) -> String
    {
      var options = options
      options.scale = fitted(parts.lazy.flatMap(\.points), options)
      let sized = options
      let destination = SceneEdit.home(stage, under: parentPath)
      let path = SceneEdit.uniqueChild(stage, destination.path, name)

      return Kraken.Authoring.inDepartment(stage, for: path)
      { () -> String in
        // A file with one object becomes one mesh, and a file with more becomes meshes under an xform.
        // Materials go in a scope beside the meshes that wear them, so they need the xform too.
        let root: UsdPrim
        let used = Set(parts.compactMap(\.material)).filter { paints.materials.indices.contains($0) }
        if parts.count == 1, used.isEmpty
        {
          root = mesh(stage,
                      path,
                      parts[0],
                      format,
                      sized)
        }
        else
        {
          root = UsdGeom.Xform.define(stage, path: path).GetPrim()
          let looks = GltfImport.author(stage,
                                        paints,
                                        used: used,
                                        under: path,
                                        pictures: options.pictures)

          for part in parts
          {
            let child = SceneEdit.uniqueChild(stage, path, part.name)
            _ = mesh(stage,
                     child,
                     part,
                     format,
                     sized,
                     looks: looks)
          }
        }

        SceneEdit.place(root,
                        at: xyz,
                        in: destination)
        return path.string
      }
    }

    /// Writes one part as a polygon mesh in the stage's units and up axis.
    private nonisolated static func mesh(_ stage: UsdStage,
                                         _ path: Pixar.SdfPath,
                                         _ part: Part,
                                         _ format: FileFormat,
                                         _ options: Options,
                                         looks: [Int: Pixar.SdfPath] = [:]) -> UsdPrim
    {
      let unit = SceneEdit.units(stage)
      let yUp = SceneEdit.yUp(stage)
      let axes = options.axes(format)

      /// The stage helpers take z-up meters.
      func zUp(_ p: SIMD3<Float>) -> SIMD3<Float>
      {
        SIMD3((p * axes.right).sum(), (p * axes.forward).sum(), (p * axes.up).sum())
      }

      var moved = part
      moved.points = part.points.map { SceneEdit.toStage(zUp($0) * options.scale, unit: unit, yUp: yUp) }
      moved.normals = part.normals.map { SceneEdit.toStage(zUp($0), unit: 1, yUp: yUp) }
      return mesh(stage,
                  path,
                  moved,
                  looks: looks)
    }

    /// Writes one part as a polygon mesh with its points as they are.
    @discardableResult
    nonisolated static func mesh(_ stage: UsdStage,
                                 _ path: Pixar.SdfPath,
                                 _ part: Part,
                                 looks: [Int: Pixar.SdfPath] = [:]) -> UsdPrim
    {
      let time = Pixar.UsdTimeCode.Default()
      let mesh = UsdGeom.Mesh.define(stage, path: path)
      _ = mesh.CreateSubdivisionSchemeAttr(Pixar.VtValue(), false).Set(Tf.Token.none_, time)

      if part.doubleSided { _ = mesh.CreateDoubleSidedAttr(Pixar.VtValue(), false).Set(true, time) }

      SceneEdit.author(mesh,
                       part.points,
                       part.counts,
                       part.indices)

      // Normals that the file brings replace the ones worked out from the faces.
      if !part.normals.isEmpty
      {
        let normals = part.normals.map
        { v in
          let length = (v * v).sum().squareRoot()
          return length > 0 ? v / length : v
        }

        _ = mesh.GetNormalsAttr().Set(SceneEdit.vec3fArray(normals), time)
      }

      if !part.uvs.isEmpty
      {
        let vectors = part.uvs.map { Pixar.GfVec2f($0.x, $0.y) }
        let uvs: Pixar.VtVec2fArray = vectors.withUnsafeBufferPointer { Overlay.vtArray($0.baseAddress, $0.count) }
        let primvar = Pixar.UsdGeomPrimvarsAPI(mesh.GetPrim()).CreatePrimvar(.primaryUVSet, .texCoord2fArray, .faceVarying, -1)
        _ = primvar.Set(uvs, time)
      }

      if let look = part.material.flatMap({ looks[$0] })
      {
        _ = UsdShade.MaterialBindingAPI.apply(mesh.GetPrim()).bind(Pixar.UsdShadeMaterial(stage.GetPrimAtPath(look)))
      }
      return mesh.GetPrim()
    }

    /// Reads a binary or text stl as one welded part per solid.
    nonisolated static func readSTL(_ data: Data,
                                    name: String) -> [Part]
    {
      if let corners = binarySTL(data) { return [weld(corners, name: name)] }

      return textSTL(data, name: name)
    }

    /// Returns the corners of every triangle when the data is a binary stl of exactly the size its count says.
    private nonisolated static func binarySTL(_ data: Data) -> [SIMD3<Float>]?
    {
      guard data.count >= 84 else { return nil }

      return data.withUnsafeBytes
      { raw -> [SIMD3<Float>]? in
        let triangles = Int(raw.loadUnaligned(fromByteOffset: 80, as: UInt32.self).littleEndian)
        guard data.count == 84 + triangles * 50 else { return nil }

        func float(_ at: Int) -> Float
        {
          Float(bitPattern: raw.loadUnaligned(fromByteOffset: at, as: UInt32.self).littleEndian)
        }

        // Each triangle is a normal, three corners and two spare bytes.
        var corners: [SIMD3<Float>] = []
        corners.reserveCapacity(triangles * 3)

        for t in 0 ..< triangles
        {
          for k in 0 ..< 3
          {
            let at = 84 + t * 50 + 12 + k * 12
            corners.append(SIMD3(float(at), float(at + 4), float(at + 8)))
          }
        }

        return corners
      }
    }

    /// Reads a text stl, which lists each corner as a vertex line and may hold several solids.
    private nonisolated static func textSTL(_ data: Data,
                                            name: String) -> [Part]
    {
      var parts: [Part] = []
      var corners: [SIMD3<Float>] = []
      var solid = name

      for line in String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline)
      {
        let words = line.split(whereSeparator: \.isWhitespace)
        guard let first = words.first else { continue }

        switch first
        {
          case "vertex" where words.count >= 4:
            corners.append(SIMD3(Float(words[1]) ?? 0, Float(words[2]) ?? 0, Float(words[3]) ?? 0))
          case "solid":
            solid = words.count > 1 ? words.dropFirst().joined(separator: " ") : name
          case "endsolid" where !corners.isEmpty:
            parts.append(weld(corners, name: solid))
            corners = []
          default:
            break
        }
      }

      if !corners.isEmpty { parts.append(weld(corners, name: solid)) }

      return parts
    }

    /// Joins triangle corners that sit on the same point into one shared vertex.
    private nonisolated static func weld(_ corners: [SIMD3<Float>],
                                         name: String) -> Part
    {
      var part = Part(name: name)
      var seen = [SIMD3<Float>: Int32]()
      seen.reserveCapacity(corners.count / 2)
      part.indices.reserveCapacity(corners.count)

      for p in corners
      {
        if let i = seen[p]
        {
          part.indices.append(i)
          continue
        }

        let i = Int32(part.points.count)
        seen[p] = i
        part.points.append(p)
        part.indices.append(i)
      }

      part.counts = [Int32](repeating: 3, count: corners.count / 3)
      return part
    }
  }
}

extension Kraken.MeshImport
{
  /// Reads a Wavefront file line by line into one part per object or group, as the options ask.
  private struct OBJReader
  {
    /// A part as the reader fills it in, with its corners still pointing into the file-wide lists.
    struct Building
    {
      var name: String
      var counts: [Int32] = []
      var points: [Int32] = []
      var uvs: [Int32] = []
      var normals: [Int32] = []
    }

    private let bytes: [UInt8]
    private var positions: [SIMD3<Float>] = []
    private var uvList: [SIMD2<Float>] = []
    private var normalList: [SIMD3<Float>] = []
    private var parts: [Part] = []
    private var current: Building
    private let options: Options

    private init(_ data: Data,
                 _ options: Options,
                 name: String)
    {
      current = Building(name: name)
      self.options = options
      // strtof and strtol stop at the zero on the end.
      bytes = [UInt8](data) + [0]
    }

    static func read(_ data: Data,
                     _ options: Options,
                     name: String) -> [Part]
    {
      var reader = OBJReader(data, options, name: name)
      return reader.read()
    }

    private mutating func read() -> [Part]
    {
      let bytes = bytes
      bytes.withUnsafeBufferPointer
      { buffer in
        var scanner = LineScanner(buffer)

        while !scanner.atEnd
        {
          readLine(&scanner)
          scanner.nextLine()
        }
      }

      parts.append(finish(current))
      return parts
    }

    private mutating func readLine(_ scanner: inout LineScanner)
    {
      switch scanner.keyword()
      {
        case "v":
          positions.append(SIMD3(scanner.number(), scanner.number(), scanner.number()))
        case "vt":
          uvList.append(SIMD2(scanner.number(), scanner.number()))
        case "vn":
          normalList.append(SIMD3(scanner.number(), scanner.number(), scanner.number()))
        case "f":
          readFace(&scanner)
        case "o" where options.splitsObjects,
             "g" where options.splitsGroups:
          startPart(scanner.rest())
        default:
          break
      }
    }

    /// Reads the corners of a face as position, uv and normal indices, with minus one for a missing one.
    private mutating func readFace(_ scanner: inout LineScanner)
    {
      var corners: [(Int32, Int32, Int32)] = []

      while let p = scanner.index(positions.count)
      {
        var t: Int32 = -1
        var n: Int32 = -1

        if scanner.skip("/")
        {
          t = scanner.index(uvList.count) ?? -1
          if scanner.skip("/") { n = scanner.index(normalList.count) ?? -1 }
        }

        corners.append((p, t, n))
      }

      guard corners.count >= 3 else { return }

      current.counts.append(Int32(corners.count))
      for (p, t, n) in corners
      {
        current.points.append(p)
        current.uvs.append(t)
        current.normals.append(n)
      }
    }

    /// Starts a new part at an object or group line, or names the current one while it has no faces yet.
    private mutating func startPart(_ name: String)
    {
      guard !current.counts.isEmpty
      else
      {
        if !name.isEmpty { current.name = name }
        return
      }

      parts.append(finish(current))
      current = Building(name: name.isEmpty ? current.name : name)
    }

    /// Keeps only the points the faces use, and numbers them from zero.
    private func finish(_ building: Building) -> Part
    {
      var part = Part(name: building.name)
      var local = [Int32: Int32]()
      part.counts = building.counts
      part.indices.reserveCapacity(building.points.count)

      for p in building.points
      {
        if let i = local[p]
        {
          part.indices.append(i)
          continue
        }

        let i = Int32(part.points.count)
        local[p] = i
        part.points.append(positions[Int(p)])
        part.indices.append(i)
      }

      // Uvs and normals only count when every corner has one.
      if !building.uvs.contains(where: { $0 < 0 }) { part.uvs = building.uvs.map { uvList[Int($0)] } }
      if !building.normals.contains(where: { $0 < 0 }) { part.normals = building.normals.map { normalList[Int($0)] } }

      return part
    }
  }

  /// Walks the bytes of a text file one line and one value at a time.
  private struct LineScanner
  {
    private let buffer: UnsafeBufferPointer<UInt8>
    private let text: UnsafePointer<CChar>
    private var i = 0

    init(_ buffer: UnsafeBufferPointer<UInt8>)
    {
      self.buffer = buffer
      text = UnsafeRawPointer(buffer.baseAddress!).assumingMemoryBound(to: CChar.self)
    }

    /// The last byte is the zero the reader added.
    var atEnd: Bool
    {
      i >= buffer.count - 1
    }

    private var atLineEnd: Bool
    {
      atEnd
        || buffer[i] == 0x0A
        || buffer[i] == 0x0D
    }

    private mutating func skipSpaces()
    {
      while !atLineEnd, buffer[i] == 0x20 || buffer[i] == 0x09
      {
        i += 1
      }
    }

    /// Moves past the end of this line and any blank lines after it.
    mutating func nextLine()
    {
      while !atLineEnd
      {
        i += 1
      }
      while !atEnd, atLineEnd
      {
        i += 1
      }
    }

    /// Returns the first word of the line.
    mutating func keyword() -> String
    {
      skipSpaces()
      let start = i
      while !atLineEnd, buffer[i] != 0x20, buffer[i] != 0x09
      {
        i += 1
      }

      return String(decoding: buffer[start ..< i], as: UTF8.self)
    }

    /// Returns the rest of the line without its surrounding spaces.
    mutating func rest() -> String
    {
      skipSpaces()
      let start = i
      while !atLineEnd
      {
        i += 1
      }

      return String(decoding: buffer[start ..< i], as: UTF8.self).trimmingCharacters(in: .whitespaces)
    }

    mutating func number() -> Float
    {
      skipSpaces()
      var stop: UnsafeMutablePointer<CChar>?
      let value = strtof(text + i, &stop)
      if let stop { i = text.distance(to: stop) }

      return value
    }

    /// Reads a one-based index, or a negative one counted back from the end, as a zero-based index.
    mutating func index(_ count: Int) -> Int32?
    {
      skipSpaces()
      guard !atLineEnd else { return nil }

      var stop: UnsafeMutablePointer<CChar>?
      let value = Int(strtol(text + i, &stop, 10))
      guard let stop, text.distance(to: stop) > i else { return nil }

      i = text.distance(to: stop)
      return Int32(value < 0 ? count + value : value - 1)
    }

    /// Steps over the character when it comes next.
    mutating func skip(_ character: Character) -> Bool
    {
      guard !atLineEnd, buffer[i] == character.asciiValue else { return false }

      i += 1
      return true
    }
  }
}
