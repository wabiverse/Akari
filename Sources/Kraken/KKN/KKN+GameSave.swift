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
import CxxStdlib
import Foundation
import HdAkari
import HydraKit
import LatticeCore
import LatticeUSD

extension Kraken
{
  /// One moment of a running game: where things stand, how characters are posed, what shows, what the game put in and
  /// the numbers it remembers.
  ///
  /// It is copied out of the game at once and holds nothing of the stage, so it can be written while the game plays on.
  struct GameSave
  {
    /// Where a prim stands inside its parent.
    struct Place
    {
      var local: GameStage.Matrix
      /// Whether it stands on its own in the world, wherever its parent goes.
      var isLoose = false
    }

    /// How a body flies, in stage units and degrees per second.
    struct Motion: Equatable
    {
      var velocity: SIMD3<Float>
      var turning: SIMD3<Float>
    }

    /// How a prim meets the others.
    struct Body: Equatable
    {
      /// Whether others are stopped by it.
      var isSolid = true
      /// Whether physics carries the bones of its rig.
      var isLimp = false
    }

    /// How the joints of one skeleton stand inside their parents.
    struct Pose
    {
      var names: [String]
      var joints: [GameStage.Joint]
    }

    /// A model the game put in, which stands on a prim of its own.
    struct Spawn
    {
      var path: String
      /// The model's file and the prim in it, which is empty for the file's default one.
      var file: String
      var prim: String
      /// What turns and scales a model made for other units or another up axis, or nil when it fits as it is.
      var fit: GameStage.Matrix?
    }

    /// How long the game had been played, in seconds.
    var time = 0.0
    var values: [String: Double] = [:]
    /// What stands elsewhere than the scene has it.
    var places: [String: Place] = [:]
    var motions: [String: Motion] = [:]
    /// What others walk through, or what has gone limp.
    var bodies: [String: Body] = [:]
    var shown: [String: Bool] = [:]
    /// The pose of each skeleton, by the skeleton's path.
    var poses: [String: Pose] = [:]
    var spawned: [Spawn] = []
  }
}

// MARK: rows

/// Something a save keeps about a prim, as the usd attributes that hold it.
private protocol SavedRow: LatticeComponent
{
  static var attributes: [USDAttributeSpec] { get }

  /// A value for each of the attributes.
  var values: [LatticeUSDValue] { get }

  /// Reads it back, or returns nil when the prim doesn't have it.
  init?(at path: String,
        in source: USDStageSource)
}

extension Kraken.GameSave.Place: SavedRow
{
  fileprivate static let attributes = [
    USDAttributeSpec("xformOp:transform", "matrix4d"),
    USDAttributeSpec("xformOpOrder", "token[]", isUniform: true),
  ]

  /// What an op order starts with when the prim leaves its parents' transforms out.
  private static let reset = "!resetXformStack!"

  /// Whether the layer moves the prim in another way than a save of Kraken's does, which is one matrix.
  fileprivate static func isForeign(at path: String,
                                    in source: USDStageSource) -> Bool
  {
    let ops = source.attributeNames(at: path).filter { $0.hasPrefix("xformOp:") }
    guard case let .stringArray(order)? = source.attributeValue(at: path, attribute: "xformOpOrder")
    else { return !ops.isEmpty }

    return ops != ["xformOp:transform"] || order.filter { $0 != reset } != ["xformOp:transform"]
  }

  fileprivate var values: [LatticeUSDValue]
  {
    [
      .double16(Kraken.GameXforms.lattice(local)),
      .stringArray((isLoose ? [Self.reset] : []) + ["xformOp:transform"]),
    ]
  }

  fileprivate init?(at path: String,
                    in source: USDStageSource)
  {
    guard case let .double16(matrix)? = source.attributeValue(at: path,
                                                              attribute: "xformOp:transform") else { return nil }

    local = Kraken.GameXforms.matrix(matrix)
    if case let .stringArray(order)? = source.attributeValue(at: path, attribute: "xformOpOrder")
    {
      isLoose = order.first == Self.reset
    }
  }
}

extension Kraken.GameSave.Motion: SavedRow
{
  fileprivate static let attributes = [
    USDAttributeSpec("physics:velocity", "vector3f"),
    USDAttributeSpec("physics:angularVelocity", "vector3f"),
  ]

  fileprivate var values: [LatticeUSDValue]
  {
    [
      LatticeUSDValue(velocity),
      LatticeUSDValue(turning),
    ]
  }

  fileprivate init?(at path: String,
                    in source: USDStageSource)
  {
    guard let velocity = source.attributeValue(at: path, attribute: "physics:velocity")?.simd3,
          let turning = source.attributeValue(at: path, attribute: "physics:angularVelocity")?.simd3
    else { return nil }

    self.velocity = velocity
    self.turning = turning
  }
}

extension Kraken.GameSave.Body: SavedRow
{
  fileprivate static let attributes = [
    USDAttributeSpec("akari:game:solid", "bool"),
    USDAttributeSpec("akari:game:limp", "bool"),
  ]

  fileprivate var values: [LatticeUSDValue]
  {
    [
      .bool(isSolid),
      .bool(isLimp),
    ]
  }

  fileprivate init?(at path: String,
                    in source: USDStageSource)
  {
    guard case let .bool(isSolid)? = source.attributeValue(at: path, attribute: "akari:game:solid"),
          case let .bool(isLimp)? = source.attributeValue(at: path, attribute: "akari:game:limp")
    else { return nil }

    self.isSolid = isSolid
    self.isLimp = isLimp
  }
}

private extension Kraken.GameSave
{
  /// Whether a prim shows.
  struct Showing: SavedRow
  {
    var isShown: Bool

    static let attributes = [USDAttributeSpec("visibility", "token")]

    var values: [LatticeUSDValue]
    {
      [.string(isShown ? "inherited" : "invisible")]
    }

    init(_ isShown: Bool)
    {
      self.isShown = isShown
    }

    init?(at path: String,
          in source: USDStageSource)
    {
      guard case let .string(visibility)? = source.attributeValue(at: path,
                                                                  attribute: "visibility") else { return nil }

      isShown = visibility != "invisible"
    }
  }
}

extension Kraken.GameSave.Pose: SavedRow
{
  fileprivate static let attributes = [
    USDAttributeSpec("joints", "token[]", isUniform: true),
    USDAttributeSpec("translations", "float3[]"),
    USDAttributeSpec("rotations", "quatf[]"),
    USDAttributeSpec("scales", "half3[]"),
  ]

  fileprivate var values: [LatticeUSDValue]
  {
    [
      .stringArray(names),
      .float3Array(LatticeUSDArray(copying: joints.map { LatticeFloat3(SIMD3<Float>($0.translation)) })),
      .float4Array(LatticeUSDArray(copying: joints.map { LatticeFloat4(SIMD4<Float>($0.rotation)) })),
      .float3Array(LatticeUSDArray(copying: joints.map { LatticeFloat3(SIMD3<Float>($0.scale)) })),
    ]
  }

  fileprivate init?(at path: String,
                    in source: USDStageSource)
  {
    guard case let .stringArray(names)? = source.attributeValue(at: path, attribute: "joints"),
          case let .float3Array(translations)? = source.attributeValue(at: path, attribute: "translations"),
          case let .float4Array(rotations)? = source.attributeValue(at: path, attribute: "rotations"),
          case let .float3Array(scales)? = source.attributeValue(at: path, attribute: "scales")
    else { return nil }

    let places = translations.withUnsafeBufferPointer { $0.map { SIMD3<Double>($0.simd) } }
    let turns = rotations.withUnsafeBufferPointer { $0.map { SIMD4<Double>($0.simd) } }
    let sizes = scales.withUnsafeBufferPointer { $0.map { SIMD3<Double>($0.simd) } }
    guard places.count == names.count, turns.count == names.count, sizes.count == names.count else { return nil }

    self.names = names
    joints = names.indices.map
    {
      Kraken.GameStage.Joint(translation: places[$0],
                             rotation: Kraken.GameStage.normalized(turns[$0]),
                             scale: sizes[$0])
    }
  }
}

// MARK: writing

extension Kraken.GameSave
{
  /// The prim that holds what a save keeps besides the prims it changed.
  private static let progress = "/GameSave"

  /// Returns the path of the clip that holds the saved pose of a skeleton, which sits beside it.
  static func clip(for skeleton: String) -> String
  {
    let name = skeleton.split(separator: "/").last ?? ""
    return skeleton.dropLast(name.count) + "GamePose_" + name
  }

  /// Writes the moment to the layer that `stage` is editing, which is told about it in a few rounds however much there
  /// is. `folder` is where that layer's file is, which its asset paths start from.
  func write(to stage: UsdStage,
             inside folder: URL?)
  {
    let source = USDStageSource(stage: stage)
    for spawn in spawned
    {
      spawn.define(on: stage,
                   inside: folder)
    }

    bind(on: stage, source)
    write(places, to: source)
    write(motions, to: source)
    write(bodies, to: source)
    write(shown.mapValues(Showing.init), to: source)
    write(Dictionary(uniqueKeysWithValues: poses.map { (Self.clip(for: $0), $1) }), to: source)
  }

  /// Makes the clips that hold the poses and has each skeleton play its own.
  private func bind(on stage: UsdStage,
                    _ source: USDStageSource)
  {
    guard !poses.isEmpty else { return }

    source.overridePrims(at: poses.keys.sorted().flatMap
    {
      [
        $0,
        Self.clip(for: $0),
      ]
    })
    USDChanges.batched
    {
      for skeleton in poses.keys
      {
        let clip = Sdf.Path(Self.clip(for: skeleton))
        let prim = stage.GetPrimAtPath(clip)
        _ = prim.SetSpecifier(Pixar.SdfSpecifierDef)
        _ = prim.SetTypeName(Tf.Token("SkelAnimation"))
        Kraken.Animation.bindMotion(stage.GetPrimAtPath(Sdf.Path(skeleton))).targets = [clip]
      }
    }
  }

  /// Hands rows to lattice, which makes the prims and attributes the layer lacks and then sets every value at once.
  private func write<Row: SavedRow>(_ rows: [String: Row],
                                    to source: USDStageSource)
  {
    let store = LatticeStore()
    let paths = LatticePathTable(framePhase: store.framePhase)
    let start = store.currentTick
    store.advanceChangeTick()

    for (path, row) in rows.sorted(by: { $0.key < $1.key })
    {
      paths.bind(store.spawn(row),
                 to: path,
                 lookupKey: source.lookupKey(for: path))
    }

    USDPopulationSync(store: store,
                      paths: paths,
                      source: source)
      .writeBackChanged(Row.self,
                        to: Row.attributes,
                        since: start) { _, row in row.values }
  }

  /// Writes the moment as a layer of its own over `scene`, whose root metadata `header` holds, and returns whether it
  /// got there. The file is only replaced once the new one is whole.
  func save(to file: URL,
            over scene: URL,
            header: String) -> Bool
  {
    let folder = file.deletingLastPathComponent()
    let stage = UsdStage.createInMemory("GameSave.usda")
    let layer = stage.getRootLayer()
    guard layer.pointee.ImportFromString(std.string(header)) else { return false }

    write(to: stage,
          inside: folder)
    remember(on: stage)

    // The scene goes under a copy that no stage has open, so that saving never opens the scene a second time.
    let whole = Pixar.SdfLayer.CreateAnonymous(std.string("GameSave.usda"),
                                               Pixar.SdfLayer.FileFormatArguments())
    whole.pointee.TransferContent(layer)
    whole.pointee.InsertSubLayerPath(std.string(Kraken.SceneEdit.assetPath(scene.path, inside: folder)), 0)
    return Self.export(whole, to: file)
  }

  /// Writes down the time and the game's own numbers.
  private func remember(on stage: UsdStage)
  {
    let save = stage.DefinePrim(Sdf.Path(Self.progress), .scope).akari.game.save
    save.time = time

    let known = values.sorted { $0.key < $1.key }
    var names = Vt.TokenArray()
    var numbers = Vt.DoubleArray()
    for (name, value) in known
    {
      names.push_back(Tf.Token(name))
      numbers.push_back(value)
    }
    save.names = names
    save.values = numbers
  }

  private static func export(_ layer: Pixar.SdfLayerRefPtr,
                             to file: URL) -> Bool
  {
    let folder = file.deletingLastPathComponent()
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

    let temporary = folder.appendingPathComponent(".\(UUID().uuidString.prefix(8)).usda")
    guard layer.pointee.Export(std.string(temporary.path),
                               std.string(),
                               Pixar.SdfLayer.FileFormatArguments()),
      rename(temporary.path, file.path) == 0
    else
    {
      try? FileManager.default.removeItem(at: temporary)
      return false
    }

    return true
  }
}

// MARK: reading

extension Kraken.GameSave
{
  /// Reads a save by itself, without opening the scene under it, or returns nil when there is none to read.
  /// `space` tells how the scene is measured, which says how a spawned model fits in it.
  init?(contentsOf file: URL,
        space: Kraken.GameStage.Space)
  {
    guard FileManager.default.fileExists(atPath: file.path) else { return nil }

    let stage = USDStageSource.openLayer(at: file.path)
    let source = USDStageSource(stage: stage,
                                includesOverrides: true)
    let paths = source.primPaths()
    guard paths.contains(Self.progress) else { return nil }

    places = Self.rows(paths, in: source)
    motions = Self.rows(paths, in: source)
    bodies = Self.rows(paths, in: source)
    shown = (Self.rows(paths, in: source) as [String: Showing]).mapValues(\.isShown)

    followMoves(paths,
                in: source,
                of: file)

    let known = Set(paths)
    for path in paths where known.contains(Self.clip(for: path))
    {
      poses[path] = Pose(at: Self.clip(for: path),
                         in: source)
    }

    let models = paths.filter { stage.GetPrimAtPath(Sdf.Path($0)).akari.game.spawned ?? false }
    let references = models.isEmpty ? [:] : Spawn.references(in: file)
    spawned = models.compactMap
    { path in
      let inner = Spawn.inner(path)
      return (references[path] ?? references[inner]).flatMap
      {
        Spawn(path: path,
              asset: $0.asset,
              prim: $0.prim,
              inside: file.deletingLastPathComponent(),
              space: references[inner] == nil ? nil : space)
      }
    }
    recall(stage.GetPrimAtPath(Sdf.Path(Self.progress)))
  }

  /// Takes over where prims stand that something other than Kraken moved in the save. Any transform ops may say so, and
  /// they can be over ones the scene has, so the save is read together with the scene then.
  private mutating func followMoves(_ paths: [String],
                                    in source: USDStageSource,
                                    of file: URL)
  {
    let moved = paths.filter { Place.isForeign(at: $0, in: source) }
    guard !moved.isEmpty else { return }

    let whole = UsdStage.open(file.path, load: .none)
    let save = whole.getRootLayer()
    if !save.pointee.IsDirty() { _ = save.pointee.Reload(false) }

    for path in moved
    {
      let prim = whole.GetPrimAtPath(Sdf.Path(path))
      guard prim.isValid else { continue }

      var local = Pixar.GfMatrix4d(1.0)
      var isLoose = false
      _ = Pixar.UsdGeomXformable(prim).GetLocalTransformation(&local, &isLoose, Pixar.UsdTimeCode.Default())
      places[path] = Place(local: local.simd, isLoose: isLoose)
    }
  }

  private static func rows<Row: SavedRow>(_ paths: [String],
                                          in source: USDStageSource) -> [String: Row]
  {
    var rows: [String: Row] = [:]
    for path in paths
    {
      rows[path] = Row(at: path,
                       in: source)
    }
    return rows
  }

  /// Reads the time and the game's own numbers back.
  private mutating func recall(_ prim: UsdPrim)
  {
    let save = prim.akari.game.save
    time = save.time ?? 0
    guard let names = save.names, let numbers = save.values else { return }

    for i in 0 ..< min(Int(names.size()), Int(numbers.size()))
    {
      values[names[i].string] = numbers[i]
    }
  }

  /// Has a game that was just read off the stage start from this moment. What the scene itself says stays in the
  /// placements, so that a later save still tells what is different from it.
  func resume(_ reading: inout Kraken.GameStage.Reading) -> [String: Kraken.GameStage.Matrix]
  {
    typealias Stage = Kraken.GameStage

    // Whatever carries something else comes before it, since the way to it is always shorter.
    var worlds: [String: Stage.Matrix] = [:]
    for i in reading.scene.entities.indices.sorted(by: {
      reading.scene.entities[$0].id.utf8.count < reading.scene.entities[$1].id.utf8.count
    })
    {
      let path = reading.scene.entities[i].id
      guard let placement = reading.placements[path], !placement.drawn.isEmpty else { continue }

      let local = places[path]?.local ?? Stage.local(placement.world, in: placement.parent)
      let world = Stage.multiply(local, reading.parent(of: placement, in: worlds))
      worlds[path] = world
      reading.scene.entities[i].pose = Stage.pose(world, reading.space)

      if let motion = motions[path]
      {
        let space = reading.space
        reading.scene.entities[i].body?.velocity = space.game(SIMD3(motion.velocity)) * space.metersPerUnit
        reading.scene.entities[i].body?.angularVelocity = space.game(SIMD3(motion.turning)) * .pi / 180
      }
    }

    for i in reading.rigs.indices
    {
      guard let pose = poses[reading.rigs[i].skeleton] else { continue }

      let index = Dictionary(reading.rigs[i].names.enumerated().map { ($1, $0) }) { first, _ in first }
      var clip = Stage.Clip()
      clip.times = [0]
      clip.joints = pose.names.map { index[$0] ?? -1 }
      clip.keys = [pose.joints]
      reading.rigs[i].clips[Self.held] = clip
      reading.rigs[i].bound = Self.held
    }
    return worlds
  }

  /// The name of the clip that a rig holds until something plays on it.
  private static let held = "GamePose"
}

// MARK: spawned models

extension Kraken.GameSave.Spawn
{
  /// Returns the model that each prim of a file references, by the prim's path.
  static func references(in file: URL) -> [String: (asset: String, prim: String)]
  {
    let found = Pixar.HdAkariReferences(std.string(file.path)).map { String($0) }
    return Dictionary(stride(from: 0,
                             to: found.count,
                             by: 3).map { (found[$0], (found[$0 + 1], found[$0 + 2])) }) { first, _ in first }
  }

  /// Finds a model that a save in `folder` references, or returns nil when its file is gone. `space` is left out for a
  /// model whose own prim takes what turns and scales it.
  init?(path: String,
        asset name: String,
        prim: String,
        inside folder: URL,
        space: Kraken.GameStage.Space?)
  {
    let file = Self.locate(name, from: folder)
    guard let asset = Kraken.AssetScan.describe(file).first(where: { prim.isEmpty || $0.prim == prim }) else { return nil }

    self.init(path: path,
              file: asset.file,
              prim: asset.prim,
              fit: space.flatMap { Self.fit(asset, in: $0) })
  }

  /// Returns the file that a model's asset path names, from a layer in `folder` or in the library that ships with Kraken.
  static func locate(_ name: String,
                     from folder: URL?) -> URL
  {
    if name.hasPrefix("AssetLibrary/"), let library = Kraken.Lib.StageManager.libraryHome
    {
      return library.appendingPathComponent(name)
    }

    return URL(fileURLWithPath: name, relativeTo: folder).standardizedFileURL
  }

  /// Returns what turns and scales a model made for other units or another up axis, or nil when it fits as it is.
  static func fit(_ asset: Kraken.LibraryAsset,
                  in space: Kraken.GameStage.Space) -> Kraken.GameStage.Matrix?
  {
    let fits = asset.isZUp == space.zUp && abs(asset.metersPerUnit / space.metersPerUnit - 1) < 1e-6
    guard !fits else { return nil }

    return Kraken.GameStage.Matrix(Kraken.Layout.array(Kraken.AssetPlace.conform(asset,
                                                                                 zUp: space.zUp,
                                                                                 metersPerUnit: space.metersPerUnit)))
  }

  /// Whether the model is a rigid body itself, rather than something that holds bodies or none.
  static func isBody(_ asset: Kraken.LibraryAsset) -> Bool
  {
    let stage = UsdStage.createInMemory("Model.usda")
    let model = Self(path: "/Model",
                     file: asset.file,
                     prim: asset.prim)
    model.define(on: stage, inside: nil)
    return Kraken.GameStage.isRigidBody(stage.GetPrimAtPath(Sdf.Path(model.path)))
  }

  /// The prim under a spawned one that holds a model which has to be turned or scaled.
  fileprivate static func inner(_ path: String) -> String
  {
    path + "/Model"
  }

  /// Makes the model's prim in the layer that `stage` is editing, standing where its parent is.
  func define(on stage: UsdStage,
              inside folder: URL?)
  {
    // The prim has no type of its own, so the model's comes through the reference. One that has to be turned or scaled
    // sits inside, which leaves the prim the game moves with straight axes.
    let root = stage.DefinePrim(Sdf.Path(path), fit == nil ? Tf.Token() : .xform)
    root.akari.game.spawned = true

    let home = fit == nil ? root : stage.DefinePrim(Sdf.Path(Self.inner(path)), Tf.Token())
    let asset = Kraken.SceneEdit.assetPath(file, inside: folder)
    var references = home.getReferences()
    if prim.isEmpty { references.addReference(assetPath: asset) }
    else { references.addReference(assetPath: asset, primPath: Sdf.Path(prim)) }

    // This replaces whatever transform the model's own root has.
    guard let fit else { return }

    let xform = Pixar.UsdGeomXformable(home)
    _ = xform.ClearXformOpOrder()
    _ = xform.addXformOp(type: .transform,
                         precision: .double).Set(Kraken.GameStage.gf(fit), Pixar.UsdTimeCode.Default())
  }
}
