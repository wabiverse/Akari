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

/// The kinds of prim that shift a adds.
public enum Kind: String, CaseIterable, Sendable
{
  case plane
  case cube
  case circle
  case uvSphere = "uvsphere"
  case icoSphere = "icosphere"
  case cylinder
  case cone
  case torus
  case grid
  case pointLight = "point"
  case sunLight = "sun"
  case spotLight = "spot"
  case areaLight = "area"
  case cylinderLight = "tube"
  case domeLight = "dome"
  case camera, empty
  case sound
  /// A single bone, and a person in a t pose that is rigged and ready to pose.
  case armature
  case human
}

/// What a title over the camera's frame shows.
public enum TitleKind: String, CaseIterable, Sendable
{
  case text
  case image
  case color
}

/// Add options, in meters.
public struct AddOptions: Sendable
{
  public var radius: Double?
  public var depth: Double?
  public var size: Double?
  public var vertices: Int?
  public var rings: Int?
  public var subdivisions: Int?
  public var cuts: Int?
  public var majorRadius: Double?
  public var minorRadius: Double?
  public var majorSegments: Int?
  public var minorSegments: Int?

  public init(radius: Double? = nil,
              depth: Double? = nil,
              size: Double? = nil,
              vertices: Int? = nil,
              rings: Int? = nil,
              subdivisions: Int? = nil,
              cuts: Int? = nil,
              majorRadius: Double? = nil,
              minorRadius: Double? = nil,
              majorSegments: Int? = nil,
              minorSegments: Int? = nil)
  {
    self.radius = radius
    self.depth = depth
    self.size = size
    self.vertices = vertices
    self.rings = rings
    self.subdivisions = subdivisions
    self.cuts = cuts
    self.majorRadius = majorRadius
    self.minorRadius = minorRadius
    self.majorSegments = majorSegments
    self.minorSegments = minorSegments
  }

  var json: [String: Any]
  {
    var o: [String: Any] = [:]
    let pairs: [(String, Any?)] = [
      ("radius", radius),
      ("depth", depth),
      ("size", size),
      ("vertices", vertices),
      ("rings", rings),
      ("subdivisions", subdivisions),
      ("cuts", cuts),
      ("majorRadius", majorRadius),
      ("minorRadius", minorRadius),
      ("majorSegments", majorSegments),
      ("minorSegments", minorSegments),
    ]
    for (key, value) in pairs
    {
      if let value { o[key] = value }
    }
    return o
  }
}

/// The numpad views. `orthographic` switches between perspective and orthographic, like numpad 5.
public enum View: String, Sendable
{
  case front
  case back
  case top
  case bottom
  case right
  case left
  case all
  case selected
  case camera
  case orthographic
}

public enum Shading: String, Sendable
{
  case wireframe
  case solid
  case material
  case rendered
}

/// Render features the view turns on and off.
public enum Feature: String, CaseIterable, Sendable
{
  case imageBasedLighting = "ibl"
  case lightProbes = "probes"
  case shadows
  case reflections = "ssr"
  case globalIllumination = "ssgi"
  case temporalAA = "taa", bloom, depthOfField = "dof", volumes, rayTracing = "raytracing"
  case dynamicResolution = "dynamic", motionBlur = "motionblur"
}

/// The fps counter.
public struct Stats: Sendable
{
  public var fps: Double
  public var milliseconds: Double
  public var gpuMilliseconds: Double
}

/// A pass and the gpu time it took per frame.
public struct PassTime: Sendable
{
  public var name: String
  public var milliseconds: Double
}

/// The open scene.
public var scene: Scene
{
  Scene.current
}

public final class Scene
{
  public static let current = Scene()

  private init() {}

  /// Makes a new file, like File > New.
  @discardableResult
  public static func new(up: Axis = .z,
                         keepStarter: Bool = false) -> Scene
  {
    Connection.shared.call("new", [
      "upAxis": up.rawValue.uppercased(),
      "keep": keepStarter,
    ])
    return current
  }

  /// Opens a file, like File > Open.
  @discardableResult
  public static func open(_ path: String) -> Scene
  {
    Connection.shared.call("open", ["path": resolve(path)])
    return current
  }

  static func resolve(_ path: String) -> String
  {
    let expanded = (path as NSString).expandingTildeInPath
    if expanded.hasPrefix("/") { return expanded }

    // A script file reads and writes beside itself. The console has no script file, so its paths start from the open
    // scene's folder, or from the Documents folder while the scene is untitled.
    let folder = if let script = ProcessInfo.processInfo.environment["KRAKEN_SCRIPT"]
    {
      URL(fileURLWithPath: script).deletingLastPathComponent()
    }
    else if let file = current.file
    {
      URL(fileURLWithPath: file).deletingLastPathComponent()
    }
    else
    {
      FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
        ?? FileManager.default.homeDirectoryForCurrentUser
    }

    return folder.appendingPathComponent(expanded).standardizedFileURL.path
  }

  /// Saves the file, like File > Save.
  public func save(to path: String? = nil)
  {
    Connection.shared.call("save", path.map { ["path": Scene.resolve($0)] } ?? [:])
  }

  /// Reads the scene's files again after another program changed them, like the refresh button in the top bar. A file
  /// with unsaved edits is left alone, and the count of those is returned.
  @discardableResult
  public func reload() -> Int
  {
    (Connection.shared.call("reload") as? [String: Any])?["kept"] as? Int ?? 0
  }

  private var info: [String: Any]
  {
    Connection.shared.call("stage") as? [String: Any] ?? [:]
  }

  /// The file, or nil.
  public var file: String?
  {
    let path = info["path"] as? String ?? ""
    return path.isEmpty ? nil : path
  }

  public var up: Axis
  {
    get { (info["upAxis"] as? String) == "Y" ? .y : .z }
    set { Connection.shared.call("stage", ["upAxis": newValue.rawValue.uppercased()]) }
  }

  /// How many meters one stage unit is, which is the stage's metersPerUnit. Setting it can be undone, and it is saved
  /// with the scene.
  public var metersPerUnit: Double
  {
    get { info["metersPerUnit"] as? Double ?? 1 }
    set { Connection.shared.call("stage", ["metersPerUnit": newValue]) }
  }

  /// How many kilograms one unit of mass on the stage is, which is the stage's kilogramsPerUnit. Setting it can be
  /// undone, and it is saved with the scene.
  public var kilogramsPerUnit: Double
  {
    get { info["kilogramsPerUnit"] as? Double ?? 1 }
    set { Connection.shared.call("stage", ["kilogramsPerUnit": newValue]) }
  }

  /// How many time codes go by in a second, which sets how fast every key on the stage plays. Set it before keying, as
  /// the keys stay on their time codes. Setting it can be undone, and it is saved with the scene.
  public var timeCodesPerSecond: Double
  {
    get { info["timeCodesPerSecond"] as? Double ?? 24 }
    set { Connection.shared.call("stage", ["timeCodesPerSecond": newValue]) }
  }

  /// The default prim, which is what references get.
  public var defaultPrim: Prim?
  {
    get { (info["defaultPrim"] as? String).flatMap { $0.isEmpty ? nil : self[$0] } }
    set { Connection.shared.call("stage", ["defaultPrim": newValue?.path ?? "/"]) }
  }

  /// The file's documentation.
  public var documentation: String = ""
  {
    didSet { Connection.shared.call("stage", ["doc": documentation]) }
  }

  /// Whether the view follows what gets built.
  public var follow: Bool = false
  {
    didSet { Connection.shared.call("follow", ["on": follow]) }
  }

  /// The 3D cursor.
  public var cursor: Vec3
  {
    get { (["v": Connection.shared.call("cursor")] as [String: Any]).vector("v") }
    set { Connection.shared.call("cursor", ["location": json(newValue)]) }
  }

  /// The prim at a path.
  public subscript(_ path: String) -> Prim?
  {
    guard let info = (try? Kraken.call("get", ["path": path])) as? [String: Any] else { return nil }
    return Prim.make(path: path, type: info["type"] as? String ?? "")
  }

  /// Every prim.
  public var prims: [Prim]
  {
    (Connection.shared.call("prims") as? [[String: Any]] ?? []).map
    {
      Prim.make(path: $0["path"] as? String ?? "", type: $0["type"] as? String ?? "")
    }
  }

  public var materials: [Material]
  {
    (Connection.shared.call("materials") as? [String] ?? []).map { Material(path: $0, type: "Material") }
  }

  /// A material, found by name.
  public func material(named name: String) -> Material?
  {
    materials.first { $0.name == name }
  }

  /// Adds a primitive, like the shift a menu. With no parent, it goes inside the selected group as shift a does, unless
  /// `followsSelection` is false, and then it goes under the default prim. It lands on the 3D cursor unless a location
  /// is given.
  @discardableResult
  public func add(_ kind: Kind,
                  _ name: String? = nil,
                  in parent: Prim? = nil,
                  at location: Vec3? = nil,
                  _ options: AddOptions = AddOptions(),
                  followsSelection: Bool = true) -> Prim
  {
    var args: [String: Any] = [
      "kind": kind.rawValue,
      "options": options.json,
      "followsSelection": followsSelection,
    ]
    if let name { args["name"] = name }
    if let parent { args["parent"] = parent.path }
    if let location { args["location"] = json(location) }
    let made = Connection.shared.call("add", args) as? [String: Any] ?? [:]
    return Prim.make(path: made["path"] as? String ?? "", type: made["type"] as? String ?? "")
  }

  /// Lays words, a picture or a flat color over the camera's finished frame, in the viewport and in renders. Its look and
  /// place are the prim's akari:title attributes, which can be keyed.
  @discardableResult
  public func addTitle(_ kind: TitleKind,
                       _ name: String? = nil,
                       text: String? = nil,
                       image: String? = nil) -> Prim
  {
    var args: [String: Any] = ["kind": kind.rawValue]
    if let name { args["name"] = name }
    if let text { args["text"] = text }
    if let image { args["image"] = image }
    let path = Connection.shared.call("title.add", args) as? String ?? ""
    return Prim.make(path: path, type: "Scope")
  }

  /// The group that `add` puts a prim in when no parent is given, the same group that Add > in the viewport uses. It is
  /// the selected prim when that is the only one selected and it is an xform, a scope or a prim without a type, and
  /// nil otherwise.
  public var addTarget: Prim?
  {
    let path = Connection.shared.call("addtarget") as? String ?? ""
    return path.isEmpty ? nil : self[path]
  }

  /// A cylinder between two heights.
  @discardableResult
  public func cylinder(_ name: String,
                       radius: Double,
                       z: ClosedRange<Double>,
                       center: (x: Double, y: Double) = (0, 0),
                       vertices: Int = 32,
                       in parent: Prim? = nil) -> Mesh
  {
    add(.cylinder,
        name,
        in: parent,
        at: Vec3(center.x, center.y, z.middle),
        AddOptions(radius: radius,
                   depth: z.span,
                   vertices: vertices)) as! Mesh
  }

  /// A new material.
  @discardableResult
  public func material(_ name: String,
                       in scope: Prim? = nil) -> Material
  {
    var args: [String: Any] = ["name": name]
    if let scope { args["scope"] = scope.path }
    return Material(path: Connection.shared.call("material.new", args) as? String ?? "", type: "Material")
  }

  /// Removes prims, like pressing x.
  public func remove(_ prims: Prim...)
  {
    Connection.shared.call("remove", ["paths": prims.map(\.path)])
  }

  /// Selects prims.
  public func select(_ prims: Prim...)
  {
    Connection.shared.call("select", ["paths": prims.map(\.path)])
  }

  /// Selects prims and every prim under them, and returns the paths that are now selected.
  @discardableResult
  public func selectHierarchy(_ prims: Prim...) -> [String]
  {
    Connection.shared.call("select.hierarchy", ["paths": prims.map(\.path)]) as? [String] ?? []
  }

  /// Joins meshes into the last one given, which keeps its name and transform, and returns it.
  @discardableResult
  public func join(_ prims: Prim...) -> Prim?
  {
    Connection.shared.call("join", ["paths": prims.map(\.path)])
    return prims.last.flatMap { scene[$0.path] }
  }

  public func view(_ view: View)
  {
    Connection.shared.call("view", ["view": view.rawValue])
  }

  /// Where the view camera is and where it looks.
  public struct ViewCamera
  {
    public var eye: Vec3
    public var forward: Vec3
    public var focus: Vec3
    /// The stage camera the viewport looks through, or nil in the viewport's own view.
    public var through: String?
  }

  /// Aims the view camera. While the viewport looks through a stage camera, a focus alone moves that camera by the same
  /// amount, keeping its rotation, and its focus is where it stands. The move is for the view only: the stage keeps the
  /// camera where it is, and the move goes away when you leave the camera. A distance, pitch or yaw aims the viewport's
  /// own view.
  @discardableResult
  public func camera(focus: Vec3? = nil,
                     distance: Double? = nil,
                     pitch: Double? = nil,
                     yaw: Double? = nil) -> ViewCamera
  {
    var args: [String: Any] = [:]
    if let focus { args["focus"] = json(focus) }
    if let distance { args["distance"] = distance }
    if let pitch { args["pitch"] = pitch }
    if let yaw { args["yaw"] = yaw }
    let placed = Connection.shared.call("camera", args) as? [String: Any] ?? [:]
    let through = placed["through"] as? String ?? ""
    return ViewCamera(eye: placed.vector("eye"),
                      forward: placed.vector("forward"),
                      focus: placed.vector("focus"),
                      through: through.isEmpty ? nil : through)
  }

  /// Sets the view's sun, from 1 at noon down to minus 1 at night.
  public func sun(height: Double)
  {
    Connection.shared.call("sun", ["height": height])
  }

  /// Shows or hides the sky behind the scene.
  public func sky(_ on: Bool)
  {
    Connection.shared.call("sky", ["on": on])
  }

  /// Turns a view render feature on or off.
  public func feature(_ feature: Feature,
                      _ on: Bool = true)
  {
    Connection.shared.call("feature", [
      "name": feature.rawValue,
      "on": on,
    ])
  }

  /// The viewport's fps and frame time.
  public var stats: Stats
  {
    let stats = Connection.shared.call("stats") as? [String: Any] ?? [:]
    return Stats(fps: stats["fps"] as? Double ?? 0,
                 milliseconds: stats["ms"] as? Double ?? 0,
                 gpuMilliseconds: stats["gpu"] as? Double ?? 0)
  }

  /// Returns the gpu time of each pass over the last second, longest first. The first read turns timing on and waits
  /// for frames.
  public var passTimes: [PassTime]
  {
    for attempt in 0 ..< 4
    {
      let passes = Connection.shared.call("passes") as? [[String: Any]] ?? []
      if !passes.isEmpty || attempt == 3
      {
        return passes.map
        {
          PassTime(name: $0["name"] as? String ?? "",
                   milliseconds: $0["ms"] as? Double ?? 0)
        }
      }
      Thread.sleep(forTimeInterval: 0.6)
    }
    return []
  }

  /// Turns pass timing off now, instead of waiting for it to time out.
  public func stopPassTiming()
  {
    Connection.shared.call("passes", ["enabled": false])
  }

  /// Builds things that only the viewport shows and that never get saved.
  public func session(_ body: () -> Void)
  {
    Connection.shared.call("session", ["on": true])
    body()
    Connection.shared.call("session", ["on": false])
  }

  /// Sets the view's depth of field on a prim or a distance.
  public func depthOfField(focus prim: Prim? = nil,
                           distance: Double? = nil,
                           fStop: Double = 2.8,
                           maxSize: Double? = nil)
  {
    var args: [String: Any] = [
      "on": true,
      "fStop": fStop,
      "focus": prim?.path ?? "",
    ]
    if let distance { args["distance"] = distance }
    if let maxSize { args["maxSize"] = maxSize }
    Connection.shared.call("dof", args)
  }

  /// Turns the view's depth of field off.
  public func depthOfFieldOff()
  {
    Connection.shared.call("dof", ["on": false])
  }

  public var shading: Shading = .solid
  {
    didSet { Connection.shared.call("shading", ["mode": shading.rawValue]) }
  }

  /// Lights the material preview with one of the skies that come with the app, turned by `rotation` degrees.
  public func preview(sky: Sky,
                      strength: Double = 1,
                      rotation: Double = 0,
                      opacity: Double = 1,
                      blur: Double = 0.5,
                      spheres: Bool = true)
  {
    Connection.shared.call("shading.sky", [
      "sky": sky.rawValue,
      "strength": strength,
      "rotation": rotation,
      "opacity": opacity,
      "blur": blur,
      "spheres": spheres,
    ])
  }

  /// Shows or hides a part of what the viewport draws over the scene.
  public func show(_ part: Part,
                   _ shows: Bool = true)
  {
    Connection.shared.call("viewport.show", [part.rawValue: shows])
  }

  /// A sky for the material preview.
  public enum Sky: String, Sendable, CaseIterable
  {
    case city = "City"
    case courtyard = "Courtyard"
    case forest = "Forest"
    case interior = "Interior"
    case night = "Night"
    case studio = "Studio"
    case sunrise = "Sunrise"
    case sunset = "Sunset"
  }

  /// What the viewport draws over the scene.
  public enum Part: String, Sendable, CaseIterable
  {
    case overlays
    case grid
    case cursor
    case extras
    case origins
    case gizmos
    case navigation
    case tools
    case lights
  }
}

/// An attribute value.
public enum Value: Sendable, ExpressibleByFloatLiteral, ExpressibleByIntegerLiteral, ExpressibleByBooleanLiteral,
  ExpressibleByArrayLiteral, ExpressibleByStringLiteral, CustomStringConvertible
{
  case number(Double)
  case numbers([Double])
  case flag(Bool)
  case token(String)

  public init(floatLiteral value: Double)
  {
    self = .number(value)
  }

  public init(integerLiteral value: Int)
  {
    self = .number(Double(value))
  }

  public init(booleanLiteral value: Bool)
  {
    self = .flag(value)
  }

  public init(arrayLiteral elements: Double...)
  {
    self = .numbers(elements)
  }

  public init(stringLiteral value: String)
  {
    self = .token(value)
  }

  public static func vector(_ v: Vec3) -> Value
  {
    .numbers([v.x, v.y, v.z])
  }

  public var number: Double?
  {
    switch self
    {
      case let .number(n): n
      case let .numbers(a): a.first
      case let .flag(b): b ? 1 : 0
      case .token: nil
    }
  }

  public var vector: Vec3?
  {
    if case let .numbers(a) = self, a.count == 3 { return Vec3(a[0], a[1], a[2]) }
    return nil
  }

  public var description: String
  {
    switch self
    {
      case let .number(n): "\(n)"
      case let .numbers(a): "\(a)"
      case let .flag(b): "\(b)"
      case let .token(t): t
    }
  }

  var json: Any
  {
    switch self
    {
      case let .number(n): n
      case let .numbers(a): a
      case let .flag(b): b
      case let .token(t): t
    }
  }
}

/// A prim, found by path.
public class Prim: Hashable, CustomStringConvertible
{
  public internal(set) var path: String
  public let type: String

  required init(path: String,
                type: String)
  {
    self.path = path
    self.type = type
  }

  static func make(path: String,
                   type: String) -> Prim
  {
    switch type
    {
      case "Mesh": Mesh(path: path, type: type)
      case "Material": Material(path: path, type: type)
      case "Camera": Camera(path: path, type: type)
      case "SpatialAudio": Sound(path: path, type: type)
      case _ where type.hasSuffix("Light"): Light(path: path, type: type)
      default: Prim(path: path, type: type)
    }
  }

  public static func == (a: Prim,
                         b: Prim) -> Bool
  {
    a.path == b.path
  }

  public func hash(into hasher: inout Hasher)
  {
    hasher.combine(path)
  }

  public var description: String
  {
    "\(type) \(path)"
  }

  private var info: [String: Any]
  {
    Connection.shared.call("get", ["path": path]) as? [String: Any] ?? [:]
  }

  /// The name. Setting it renames the prim and fixes what points at it.
  public var name: String
  {
    get { String(path.split(separator: "/").last ?? "") }
    set
    {
      path = Connection.shared.call("rename", [
        "path": path,
        "name": newValue,
      ]) as? String ?? path
    }
  }

  /// The parent. Setting it works like ctrl p, keeping the prim in place.
  public var parent: Prim?
  {
    get
    {
      let up = (path as NSString).deletingLastPathComponent
      return up == "/" ? nil : scene[up]
    }
    set
    {
      let moved = Connection.shared.call("parent", [
        "paths": [path],
        "parent": newValue?.path ?? "/",
      ]) as? [String]
      path = moved?.first ?? path
    }
  }

  public var children: [Prim]
  {
    (info["children"] as? [String] ?? []).compactMap { scene[$0] }
  }

  /// The location, in meters.
  public var location: Vec3
  {
    get { info.vector("location") }
    set { transform(location: newValue) }
  }

  /// The rotation, in degrees.
  public var rotation: Vec3
  {
    get { info.vector("rotation") }
    set { transform(rotation: newValue) }
  }

  public var scale: Vec3
  {
    get { info.vector("scale") }
    set { transform(scale: newValue) }
  }

  /// Sets several transform parts at once.
  @discardableResult
  public func transform(location: Vec3? = nil,
                        rotation: Vec3? = nil,
                        scale: Vec3? = nil) -> Self
  {
    var args: [String: Any] = ["path": path]
    if let location { args["location"] = json(location) }
    if let rotation { args["rotation"] = json(rotation) }
    if let scale { args["scale"] = json(scale) }
    Connection.shared.call("transform", args)
    return self
  }

  /// The bound material.
  public var material: Material?
  {
    get
    {
      let path = info["material"] as? String ?? ""
      return path.isEmpty ? nil : Material(path: path, type: "Material")
    }
    set
    {
      guard let newValue else { return }
      Connection.shared.call("material.bind", [
        "path": path,
        "material": newValue.path,
      ])
    }
  }

  /// An attribute, by name.
  public subscript(_ attribute: String) -> Value
  {
    get
    {
      let numbers = Connection.shared.call("attr.get", [
        "path": path,
        "name": attribute,
      ]) as? [Double] ?? []
      return numbers.count == 1 ? .number(numbers[0]) : .numbers(numbers)
    }
    set
    {
      if case let .token(t) = newValue
      {
        Connection.shared.call("token.set", [
          "path": path,
          "name": attribute,
          "value": t,
        ])
      }
      else
      {
        Connection.shared.call("attr.set", [
          "path": path,
          "name": attribute,
          "value": newValue.json,
        ])
      }
    }
  }

  /// Sets an attribute.
  @discardableResult
  public func set(_ attribute: String,
                  _ value: Value) -> Self
  {
    self[attribute] = value
    return self
  }

  /// Where a joint of the character this prim belongs to is in the world on the current frame, posed by the clip it
  /// plays, in meters. `name` is the joint's path or its last name, and nil means the first joint, which is the root.
  /// Returns nil when there is no such joint.
  public func joint(_ name: String? = nil) -> Vec3?
  {
    var arguments: [String: Any] = ["path": path]
    if let name { arguments["name"] = name }
    guard let found = (try? Kraken.call("joint", arguments)) as? [String: Any], found["world"] != nil else { return nil }

    return found.vector("world")
  }

  public func select()
  {
    Connection.shared.call("select", ["paths": [path]])
  }

  public func remove()
  {
    Connection.shared.call("remove", ["paths": [path]])
  }

  /// Changes the prim's schema type, such as "Scope", keeping its children and properties. A type that can't move drops
  /// the transform.
  @discardableResult
  public func retype(_ type: String) -> Prim?
  {
    Connection.shared.call("retype", [
      "path": path,
      "type": type,
    ])
    return scene[path]
  }

  /// A variant set.
  public func variantSet(_ name: String) -> VariantSet
  {
    VariantSet(prim: self, name: name)
  }

  public var variantSets: [VariantSet]
  {
    (Connection.shared.call("variants", ["path": path]) as? [[String: Any]] ?? []).map
    {
      VariantSet(prim: self, name: $0["name"] as? String ?? "")
    }
  }
}

/// A variant set and its variants.
public struct VariantSet
{
  public let prim: Prim
  public let name: String

  private var info: [String: Any]
  {
    (Connection.shared.call("variants", ["path": prim.path]) as? [[String: Any]] ?? []).first { $0["name"] as? String == name } ?? [:]
  }

  public var variants: [String]
  {
    info["variants"] as? [String] ?? []
  }

  public var selection: String?
  {
    get { (info["selection"] as? String).flatMap { $0.isEmpty ? nil : $0 } }
    nonmutating set
    {
      guard let newValue else { return }
      Connection.shared.call("variant.select", [
        "path": prim.path,
        "set": name,
        "variant": newValue,
      ])
    }
  }

  /// Adds variants.
  @discardableResult
  public func add(_ variants: String...) -> VariantSet
  {
    for variant in variants
    {
      Connection.shared.call("variant.add", [
        "path": prim.path,
        "set": name,
        "variant": variant,
      ])
    }
    return self
  }

  /// Edits inside a variant.
  public func edit(_ variant: String,
                   _ body: () -> Void)
  {
    if !variants.contains(variant) { add(variant) }
    Connection.shared.call("variant.edit", [
      "path": prim.path,
      "set": name,
      "variant": variant,
    ])
    body()
    Connection.shared.call("variant.done")
  }
}

/// How a mesh subdivides as it renders, using the usd subdivision schemes.
public enum Subdivision: String, Sendable
{
  case none
  case catmullClark
  case loop
  case bilinear
}

public final class Mesh: Prim
{
  /// Subdivides the mesh as it renders, with catmull clark unless told otherwise.
  @discardableResult
  public func subdivision(_ scheme: Subdivision = .catmullClark) -> Self
  {
    set("subdivisionScheme", .token(scheme.rawValue))
  }

  /// Tabs into edit mode, runs body, then tabs back out.
  @discardableResult
  public func edit(_ body: (EditMesh) -> Void) -> Self
  {
    let mesh = EditMesh(Connection.shared.call("edit", ["path": path]) as? [String: Any] ?? [:])
    body(mesh)
    Connection.shared.call("object")
    return self
  }
}

/// A light.
public final class Light: Prim
{
  private func input(_ name: String) -> Double
  {
    self["inputs:" + name].number ?? 0
  }

  public var intensity: Double
  {
    get { input("intensity") }
    set { self["inputs:intensity"] = .number(newValue) }
  }

  public var exposure: Double
  {
    get { input("exposure") }
    set { self["inputs:exposure"] = .number(newValue) }
  }

  public var color: Vec3
  {
    get { self["inputs:color"].vector ?? Vec3(1, 1, 1) }
    set { self["inputs:color"] = .vector(newValue) }
  }

  /// A size input in meters, which the stage keeps in its own units.
  private func size(_ name: String) -> Double
  {
    input(name) * scene.metersPerUnit
  }

  private func setSize(_ name: String,
                       _ meters: Double)
  {
    self["inputs:" + name] = .number(meters / max(scene.metersPerUnit, 1e-9))
  }

  /// The radius of sphere, disk and cylinder lights, in meters.
  public var radius: Double
  {
    get { size("radius") }
    set { setSize("radius", newValue) }
  }

  /// The length of a cylinder light, in meters.
  public var length: Double
  {
    get { size("length") }
    set { setSize("length", newValue) }
  }

  /// The size of a rect light, in meters.
  public var width: Double
  {
    get { size("width") }
    set { setSize("width", newValue) }
  }

  public var height: Double
  {
    get { size("height") }
    set { setSize("height", newValue) }
  }
}

/// A material.
public final class Material: Prim
{
  /// Sets a shader input.
  @discardableResult
  public func input(_ name: String,
                    _ value: Value) -> Self
  {
    Connection.shared.call("material.set", [
      "material": path,
      "input": name,
      "value": value.json,
    ])
    return self
  }

  /// Makes the material a metal.
  @discardableResult
  public func metal(_ color: Vec3,
                    roughness: Double) -> Self
  {
    input("diffuseGain", 0).input("specularFaceColor", .vector(color)).input("specularEdgeColor", [1, 1, 1])
      .input("specularRoughness", .number(roughness))
  }

  /// Makes the material a dielectric, like paint or plastic.
  @discardableResult
  public func dielectric(_ color: Vec3,
                         roughness: Double) -> Self
  {
    input("diffuseGain", 1).input("diffuseColor", .vector(color)).input("specularFaceColor", [0.04, 0.04, 0.04])
      .input("specularEdgeColor", [1, 1, 1]).input("specularRoughness", .number(roughness))
  }

  /// Makes the material glow.
  @discardableResult
  public func emission(_ color: Vec3,
                       strength: Double) -> Self
  {
    input("glowColor", .vector(color)).input("glowGain", .number(strength))
  }

  /// Sets the opacity, where 1 is solid and 0 is gone.
  @discardableResult
  public func opacity(_ presence: Double) -> Self
  {
    input("presence", .number(presence))
  }
}
