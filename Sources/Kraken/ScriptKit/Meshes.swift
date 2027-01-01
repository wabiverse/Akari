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

/// The points, faces and sharp edges of a mesh, in its own space.
public struct MeshData
{
  public var points: [Vec3]
  public var faces: [[Int]]

  /// The two points of every sharp edge.
  public var sharp: [SIMD2<Int>]

  /// Where every corner of every face lies on a picture, in the order the faces list them. Without any, pictures and
  /// patterns have nothing to lie on.
  public var uvs: [SIMD2<Double>]

  /// The color painted on every point, or none when it isn't painted. Writing a mesh keeps the paint it has.
  public private(set) var colors: [Vec3] = []

  public init(points: [Vec3],
              faces: [[Int]],
              sharp: [SIMD2<Int>] = [],
              uvs: [SIMD2<Double>] = [])
  {
    self.points = points
    self.faces = faces
    self.sharp = sharp
    self.uvs = uvs
  }

  var json: [String: Any]
  {
    [
      "points": packed(points.flatMap
      {
        [
          Float($0.x),
          Float($0.y),
          Float($0.z),
        ]
      }),
      "counts": packed(faces.map { Int32($0.count) }),
      "indices": packed(faces.flatMap { $0.map(Int32.init) }),
      "sharp": packed(sharp.flatMap
      {
        [
          Int32($0.x),
          Int32($0.y),
        ]
      }),
      "uvs": packed(uvs.flatMap
      {
        [
          Float($0.x),
          Float($0.y),
        ]
      }),
    ]
  }

  /// Numbers as they lie in memory, since writing out millions of them in digits takes far longer than using them.
  private func packed(_ numbers: [some Any]) -> String
  {
    numbers.withUnsafeBytes { Data($0).base64EncodedString() }
  }

  init(_ reply: [String: Any])
  {
    let flat = reply["points"] as? [Double] ?? []
    let counts = reply["counts"] as? [Int] ?? []
    let indices = reply["indices"] as? [Int] ?? []
    let pairs = reply["sharp"] as? [Int] ?? []

    points = stride(from: 0,
                    to: flat.count - 2,
                    by: 3).map { Vec3(flat[$0], flat[$0 + 1], flat[$0 + 2]) }

    var faces: [[Int]] = []
    var start = 0
    for count in counts
    {
      faces.append(Array(indices[start ..< start + count]))
      start += count
    }
    self.faces = faces

    sharp = stride(from: 0,
                   to: pairs.count - 1,
                   by: 2).map { SIMD2(pairs[$0], pairs[$0 + 1]) }

    let places = reply["uvs"] as? [Double] ?? []
    uvs = stride(from: 0,
                 to: places.count - 1,
                 by: 2).map { SIMD2(places[$0], places[$0 + 1]) }

    let paint = reply["colors"] as? [Double] ?? []
    colors = stride(from: 0,
                    to: paint.count - 2,
                    by: 3).map { Vec3(paint[$0], paint[$0 + 1], paint[$0 + 2]) }
  }
}

/// How remesh rebuilds a mesh.
public struct RemeshOptions
{
  /// The rough number of faces the result should have.
  public var faces = 5000

  /// The edge length to aim for, in the mesh's units, instead of a face count when it is above zero.
  public var edge = 0.0

  /// Edges whose faces meet at more than this many degrees become loops of the result. Zero turns this off.
  public var sharpAngle = 40.0

  /// How strongly the loops follow the bends of the surface.
  public var curvature = 0.0

  /// The local axis the result mirrors across, or nil for none.
  public var symmetry: Axis?

  /// Splits every face once, so the result is nothing but quads.
  public var pureQuads = true

  /// The relaxing passes that even out the result on the surface.
  public var smoothing = 8

  /// The number of seconds after which every stage hurries to the end.
  public var timeLimit = 30.0

  /// Leaves out loose parts with less than this share of the whole surface, from 0 to 1.
  public var smallestPart = 0.0

  /// The curves in mesh space that the loops should run along, like rings around eyes.
  public var guides: [[Vec3]] = []

  public init(faces: Int = 5000,
              edge: Double = 0,
              sharpAngle: Double = 40,
              curvature: Double = 0,
              symmetry: Axis? = nil,
              pureQuads: Bool = true,
              smoothing: Int = 8,
              timeLimit: Double = 30,
              smallestPart: Double = 0,
              guides: [[Vec3]] = [])
  {
    self.faces = faces
    self.edge = edge
    self.sharpAngle = sharpAngle
    self.curvature = curvature
    self.symmetry = symmetry
    self.pureQuads = pureQuads
    self.smoothing = smoothing
    self.timeLimit = timeLimit
    self.smallestPart = smallestPart
    self.guides = guides
  }

  var json: [String: Any]
  {
    [
      "faces": faces,
      "edge": edge,
      "sharpAngle": sharpAngle,
      "curvature": curvature,
      "symmetry": symmetry?.rawValue ?? "none",
      "pureQuads": pureQuads,
      "smallestPart": smallestPart,
      "smoothing": smoothing,
      "timeLimit": timeLimit,
      "guides": guides.map { guide in guide.map { [$0.x, $0.y, $0.z] } },
    ]
  }
}

/// What a remesh made of one mesh.
public struct RemeshResult: CustomStringConvertible
{
  public var path: String
  public var inputTriangles: Int
  public var quads: Int
  public var others: Int
  public var irregular: Int
  public var openEdges: Int
  public var seconds: Double
  public var hurried: Bool

  init(_ reply: [String: Any])
  {
    path = reply["path"] as? String ?? ""
    inputTriangles = reply["inputTriangles"] as? Int ?? 0
    quads = reply["quads"] as? Int ?? 0
    others = reply["others"] as? Int ?? 0
    irregular = reply["irregular"] as? Int ?? 0
    openEdges = reply["openEdges"] as? Int ?? 0
    seconds = reply["seconds"] as? Double ?? 0
    hurried = reply["hurried"] as? Bool ?? false
  }

  public var description: String
  {
    "\(path) \(inputTriangles) tris to \(quads) quads, \(irregular) irregular, \(openEdges) open edges in "
      + String(format: "%.1f s", seconds)
  }
}

/// How a decimate thins a mesh, with the same options as its panel.
public struct DecimateOptions: Sendable
{
  /// The share of the triangles to keep, from 0 to 1.
  public var ratio = 0.5
  /// The number of triangles to aim for instead of a share, when above zero.
  public var triangles = 0
  /// How far the surface may move, as a share of the size of the mesh. The mesh stops here even when it has more
  /// triangles than asked for.
  public var deviation = 0.003

  public init(ratio: Double = 0.5,
              triangles: Int = 0,
              deviation: Double = 0.003)
  {
    self.ratio = ratio
    self.triangles = triangles
    self.deviation = deviation
  }

  var json: [String: Any]
  {
    [
      "ratio": ratio,
      "triangles": triangles,
      "deviation": deviation,
    ]
  }
}

/// What a decimate made of one mesh.
public struct DecimateResult: CustomStringConvertible
{
  public var path: String
  public var inputTriangles: Int
  public var triangles: Int
  public var seconds: Double
  /// Why the mesh was left as it was, or nil when it was thinned.
  public var refusal: String?

  init(_ reply: [String: Any])
  {
    path = reply["path"] as? String ?? ""
    inputTriangles = reply["inputTriangles"] as? Int ?? 0
    triangles = reply["triangles"] as? Int ?? 0
    seconds = reply["seconds"] as? Double ?? 0
    refusal = reply["refusal"] as? String
  }

  public var description: String
  {
    if let refusal { return "\(path) \(refusal)" }
    return "\(path) \(inputTriangles) tris to \(triangles) in " + String(format: "%.1f s", seconds)
  }
}

/// The settings of the import dialog. Each one only matters to the formats that have it.
public struct ImportSettings: Sendable
{
  public enum Shading: String, Sendable
  {
    /// By the normals in the file.
    case normals
    case flat
    case smooth
  }

  /// The direction the file faces, as an axis with a minus before it for the far way, such as "-z".
  public var forward: String?
  /// The longest side an obj may have in meters. A bigger one is scaled down by tens, and zero lets every size through.
  public var clampBounds = 0.0
  /// Brings in one mesh for each object of an obj, or for each of its groups.
  public var splitObjects = true
  public var splitGroups = false
  public var shading = Shading.normals
  /// Joins the points of a gltf that sit in the same place.
  public var mergeVertices = false
  /// Which parts of a gltf come in.
  public var meshes = true
  public var materials = true
  public var animations = true

  public init() {}

  var json: [String: Any]
  {
    var o: [String: Any] = [
      "clamp": clampBounds,
      "splitObjects": splitObjects,
      "splitGroups": splitGroups,
      "shading": shading.rawValue,
      "mergeVertices": mergeVertices,
      "meshes": meshes,
      "materials": materials,
      "animations": animations,
    ]
    if let forward { o["forward"] = forward }
    return o
  }
}

public extension Scene
{
  /// File import. Reads a wavefront obj, an stl or a gltf into the scene, where scale is the number of meters in one file
  /// unit. A gltf character comes in with its skeleton, its skin weights and its animations as clips. The settings are the
  /// ones that the import dialog shows.
  @discardableResult
  func importMesh(_ file: String,
                  _ name: String? = nil,
                  in parent: Prim? = nil,
                  at location: Vec3? = nil,
                  scale: Double = 1,
                  up: Axis? = nil,
                  _ settings: ImportSettings = ImportSettings()) -> Prim
  {
    var args = settings.json
    args["file"] = Scene.resolve(file)
    args["scale"] = scale
    if let name { args["name"] = name }
    if let parent { args["parent"] = parent.path }
    if let location { args["location"] = json(location) }
    if let up { args["up"] = up.rawValue }

    let made = Connection.shared.call("mesh.import", args) as? [String: Any] ?? [:]
    return Prim.make(path: made["path"] as? String ?? "", type: made["type"] as? String ?? "")
  }

  /// Writes the data into the mesh at path, making a new mesh there when there isn't one.
  @discardableResult
  func mesh(_ path: String,
            _ data: MeshData) -> Mesh
  {
    var args = data.json
    args["path"] = path
    Connection.shared.call("mesh.write", args)

    return Mesh(path: path, type: "Mesh")
  }

  /// Remeshes several meshes as one undo step.
  @discardableResult
  func remesh(_ meshes: [Mesh],
              _ options: RemeshOptions = RemeshOptions()) -> [RemeshResult]
  {
    var args = options.json
    args["paths"] = meshes.map(\.path)

    let built = Connection.shared.call("mesh.remesh", args) as? [[String: Any]] ?? []
    return built.map(RemeshResult.init)
  }

  /// Decimates several meshes as one undo step.
  @discardableResult
  func decimate(_ meshes: [Mesh],
                _ options: DecimateOptions = DecimateOptions()) -> [DecimateResult]
  {
    var args = options.json
    args["paths"] = meshes.map(\.path)

    let thinned = Connection.shared.call("mesh.decimate", args) as? [[String: Any]] ?? []
    return thinned.map(DecimateResult.init)
  }
}

public extension Mesh
{
  /// The points, faces and sharp edges in mesh space. Setting it rewrites the mesh.
  var data: MeshData
  {
    get { MeshData(Connection.shared.call("mesh.data", ["path": path]) as? [String: Any] ?? [:]) }
    set { Scene.current.mesh(path, newValue) }
  }

  /// Shades the mesh smoothly across its faces, or flat on each of them, as the Object menu does.
  func shade(smooth: Bool)
  {
    Connection.shared.call("mesh.shade", [
      "path": path,
      "smooth": smooth,
    ])
  }

  /// Makes every modifier part of the mesh, as Apply does in the Modifiers tab. It is written once the scene is saved.
  func applyModifiers()
  {
    Connection.shared.call("mesh.apply", ["path": path])
  }

  /// Rebuilds the mesh as clean quads that follow its shape and sharp edges.
  @discardableResult
  func remesh(_ options: RemeshOptions = RemeshOptions()) -> RemeshResult
  {
    Scene.current.remesh([self], options).first ?? RemeshResult(["path": path])
  }

  /// Thins the mesh into fewer triangles, and keeps its uvs, skin weights and materials.
  @discardableResult
  func decimate(_ options: DecimateOptions = DecimateOptions()) -> DecimateResult
  {
    Scene.current.decimate([self], options).first ?? DecimateResult(["path": path])
  }
}
