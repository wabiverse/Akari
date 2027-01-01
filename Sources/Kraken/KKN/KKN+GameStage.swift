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
import AkariGame
import AkariRender
import CxxStdlib
import Foundation
import HdAkari
import HydraKit

extension Kraken
{
  /// Reads a game out of the usd physics on a stage, along with where each prim it moves draws.
  enum GameStage
  {
    /// How the stage sits relative to the game, which runs in meters with y up.
    struct Space
    {
      var metersPerUnit: Double
      var zUp: Bool

      /// Turns a stage direction into a game direction.
      func game(_ v: SIMD3<Double>) -> SIMD3<Double>
      {
        zUp ? SIMD3(v.x, v.z, -v.y) : v
      }

      /// Turns a game direction into a stage direction.
      func stage(_ v: SIMD3<Double>) -> SIMD3<Double>
      {
        zUp ? SIMD3(v.x, -v.z, v.y) : v
      }
    }

    /// What writing a moved prim back needs, read once as the game starts.
    struct Placement
    {
      /// The world scale along the prim's axes, which the game leaves out of its poses.
      var scale: SIMD3<Double>
      /// The nearest ancestor that also moves in the game.
      var mover: String?
      /// The prim's and its parent's world matrices as the scene has them.
      var world: Matrix
      var parent: Matrix
      /// Whether the prim stands on its own in the world, wherever its parent goes.
      var isLoose = false
      /// How the scene sends a dynamic body off, or nil for a prim that physics doesn't carry.
      var motion: GameSave.Motion?
      /// The prim and every prim under it that no other mover holds, each with where it sits inside the prim's world
      /// matrix, so that the game can hand hydra a world matrix for each one as the prim moves.
      var drawn: [(path: String, offset: Matrix)] = []
    }

    /// A named place that play can start from, in stage units and degrees.
    struct Start
    {
      var name: String
      var position: SIMD3<Double>
      var rotation: SIMD3<Double>
    }

    /// A game read off a stage, with what it takes to write it back.
    struct Reading
    {
      var scene = Game.Scene()
      var space: Space
      var placements: [String: Placement] = [:]
      /// The camera the viewport looks through while the game plays.
      var camera: String?
      /// The usd skel rigs the game poses, each with its clips.
      var rigs: [Rig] = []
      /// What others walk through or what lies limp from the start.
      var bodies: [String: GameSave.Body] = [:]
      /// What shows along with each prim that the stage has invisible, for when the game brings it in.
      var contents: [String: [String]] = [:]
      /// The places play can start from, in the order the stage has them.
      var starts: [Start] = []
      /// The prim the game's camera follows, which is who starts there.
      var player: String?
      /// the prims that game graphs work with
      var cast: Set<String> = []
      /// A layer with nothing but the scene's own metadata, such as its units and frame range, which a save starts from.
      var header = ""

      /// Returns the world matrix of a prim's parent, with whatever carries it standing where `worlds` has it.
      func parent(of placement: Placement,
                  in worlds: [String: Matrix]) -> Matrix
      {
        guard let mover = placement.mover,
              let now = worlds[mover],
              let before = placements[mover]?.world
        else { return placement.parent }

        return multiply(local(placement.parent, in: before), now)
      }
    }

    // MARK: reading

    /// Reads the game the stage describes at `time`, or with `spawned` only what these prims bring to a game that
    /// already runs, where `movers` are the prims it moves.
    nonisolated static func read(_ stage: UsdStage,
                                 at time: Double,
                                 spawned: [String]? = nil,
                                 among movers: [String] = []) -> Reading
    {
      let space = space(of: stage)
      var reading = Reading(space: space)
      let t = Usd.TimeCode(time)
      // OpenUSDKit has no xform cache, and one walk shares the ancestors of every prim.
      var cache = Pixar.UsdGeomXformCache(t)
      let graphs = spawned == nil ? Nodes.Logic.read(stage) : []
      let cast = Nodes.Logic.cast(graphs)
      let feels = graphs.contains { Nodes.Logic.feels($0.graph) }
      reading.cast = cast
      var movers = movers
      var physicsScene: UsdPrim?
      var skeletons: [UsdPrim] = []

      func visit(_ prim: UsdPrim,
                 body: String?)
      {
        guard prim.isActive, !prim.IsAbstract() else { return }

        if physicsScene == nil, prim.isA(UsdPhysics.Scene.schemaType) { physicsScene = prim }
        if prim.typeName.string == "Skeleton" { skeletons.append(prim) }

        let path = prim.path.string
        if isInvisible(prim) { reading.contents[path] = contents(of: prim) }
        if let name: String = prim.akari.game.start, !name.isEmpty
        {
          let place = pose(cache.GetLocalToWorldTransform(prim).simd, space)
          reading.starts.append(Start(name: name,
                                      position: space.stage(place.origin) / space.metersPerUnit,
                                      rotation: degrees(x: space.stage(place.x),
                                                        y: space.stage(place.y),
                                                        z: space.stage(place.z))))
        }

        let rigid = isRigidBody(prim)
        let behavior: Tf.Token? = prim.akari.game.behavior
        let collides = isCollider(prim)
        // what a behavior or a graph moves goes where it is told, whatever it runs into
        let guided = behavior != nil
          || cast.contains(path)
          || isSpawned(prim)

        // A collider outside any body never moves, so it stands as a body of its own.
        let fixed = collides
          && body == nil
          && !rigid
          && !guided
        if rigid
          || guided
          || fixed
        {
          let world = cache.GetLocalToWorldTransform(prim).simd
          var entity = Game.Entity(id: path,
                                   pose: pose(world, space))
          entity.behavior = behavior.map(\.string)
          entity.settings = settings(prim)
          entity.body = self.body(prim,
                                  motion: rigid ? motion(prim) : guided ? .kinematic : .fixed,
                                  world: world,
                                  cache: &cache,
                                  space: space,
                                  time: t,
                                  feels: feels
                                    && cast.contains(path)
                                    && !rigid
                                    && behavior == nil)
          entity.body?.isPlaced = guided && !rigid

          reading.scene.entities.append(entity)
          let isLoose = Pixar.UsdGeomXformable(prim).GetResetXformStack()
          var placement = Placement(scale: scale(world),
                                    mover: isLoose ? nil : movers.last { isAncestor($0, of: path) },
                                    world: world,
                                    parent: isLoose ? identity : cache.GetParentToWorldTransform(prim).simd,
                                    isLoose: isLoose)
          if rigid, motion(prim) == .dynamic { placement.motion = launch(prim) }
          if rigid || guided
          {
            placement.drawn = drawn(under: prim,
                                    world: world,
                                    cache: &cache)
          }
          reading.placements[path] = placement
          movers.append(path)

          let body = GameSave.Body(isSolid: prim.akari.game.solid ?? true,
                                   isLimp: prim.akari.game.limp ?? false)
          if body != GameSave.Body() { reading.bodies[path] = body }

          if prim.isA(.camera), behavior != nil, reading.camera == nil
          {
            reading.camera = path
            if case let .text(target)? = entity.settings["target"] { reading.player = target }
          }
        }

        // The colliders under a body or a behavior belong to it, not to bodies of their own.
        let owner = rigid || guided ? path : body
        for child in prim.children
        {
          visit(child,
                body: owner)
        }
      }

      // The pseudo root holds no attributes, so the walk starts at the prims under it.
      let roots = spawned.map { $0.map { stage.GetPrimAtPath(Sdf.Path($0)) }.filter(\.isValid) }
      for prim in roots ?? stage.getPseudoRoot().children
      {
        visit(prim,
              body: nil)
      }
      reading.scene.gravity = gravity(physicsScene, space)
      if spawned == nil { reading.header = header(stage) }

      // The rigs come last, since each one moves with the nearest mover above it.
      for skeleton in skeletons
      {
        if let rig = rig(skeleton,
                         stage: stage,
                         movers: movers,
                         cache: &cache,
                         time: t)
        {
          reading.rigs.append(rig)
        }
      }

      return reading
    }

    /// Returns how the stage is measured.
    nonisolated static func space(of stage: UsdStage) -> Space
    {
      Space(metersPerUnit: UsdGeom.getMetersPerUnit(for: stage),
            zUp: UsdGeom.getUpAxis(for: stage) == .z)
    }

    /// Returns the names of the places the stage lets play start from.
    nonisolated static func starts(_ stage: UsdStage) -> [String]
    {
      func names(under prim: UsdPrim) -> [String]
      {
        prim.children.filter(\.isActive).flatMap
        { child -> [String] in
          let name: String? = child.akari.game.start
          return (name.map { $0.isEmpty ? [] : [$0] } ?? []) + names(under: child)
        }
      }

      return names(under: stage.getPseudoRoot())
    }

    /// Returns whether the stage has this very prim invisible, whatever is above it.
    private nonisolated static func isInvisible(_ prim: UsdPrim) -> Bool
    {
      UsdGeom.Imageable(prim).visibility == .invisible
    }

    /// Returns every prim under this one that shows whenever it does, which leaves out what is invisible by itself.
    private nonisolated static func contents(of prim: UsdPrim) -> [String]
    {
      prim.children
        .filter { $0.isActive && !isInvisible($0) }
        .flatMap { [$0.path.string] + contents(of: $0) }
    }

    /// Returns the prim and the prims under it that move along with it, each with its world matrix inside the prim's,
    /// down to the next prim that moves on its own.
    private nonisolated static func drawn(under mover: UsdPrim,
                                          world: Matrix,
                                          cache: inout Pixar.UsdGeomXformCache) -> [(path: String, offset: Matrix)]
    {
      var drawn: [(path: String, offset: Matrix)] = [(mover.path.string, identity)]

      func gather(_ prim: UsdPrim)
      {
        for child in prim.children where child.isActive
          && !isRigidBody(child)
          && !hasBehavior(child)
        {
          drawn.append((child.path.string, local(cache.GetLocalToWorldTransform(child).simd,
                                                 in: world)))
          gather(child)
        }
      }

      gather(mover)
      return drawn
    }

    /// Returns whether the prim is a rigid body that physics moves.
    nonisolated static func isRigidBody(_ prim: UsdPrim) -> Bool
    {
      prim.hasAPI(UsdPhysics.RigidBodyAPI.schemaType)
        && UsdPhysics.RigidBodyAPI(prim).physics.rigidBodyEnabled
    }

    /// Returns whether the prim collides with others.
    nonisolated static func isCollider(_ prim: UsdPrim) -> Bool
    {
      prim.hasAPI(UsdPhysics.CollisionAPI.schemaType)
        && UsdPhysics.CollisionAPI(prim).physics.collisionEnabled
    }

    /// Returns whether a game put the prim on the stage, in this run or in the one that was saved.
    private nonisolated static func isSpawned(_ prim: UsdPrim) -> Bool
    {
      let model: String? = prim.akari.game.spawned
      return model != nil
    }

    /// Returns how the stage sends a rigid body off.
    private nonisolated static func launch(_ prim: UsdPrim) -> GameSave.Motion
    {
      let physics = UsdPhysics.RigidBodyAPI(prim).physics
      return GameSave.Motion(velocity: physics.velocity.simd,
                             turning: physics.angularVelocity.simd)
    }

    /// Returns a layer that has only the root metadata of the scene's own layer, as text.
    private nonisolated static func header(_ stage: UsdStage) -> String
    {
      let root = Sdf.Path.absoluteRootPath()
      let scene = stage.getRootLayer()
      let header = Pixar.SdfLayer.CreateAnonymous(std.string("Header.usda"),
                                                  Pixar.SdfLayer.FileFormatArguments())
      for field in scene.pointee.ListFields(root) where !structure.contains(field.string)
      {
        header.pointee.SetField(root, field, scene.pointee.GetField(root, field))
      }

      var text = std.string()
      return header.pointee.ExportToString(&text) ? String(text) : "#usda 1.0\n"
    }

    /// The root fields that name what a layer is made of rather than describe it.
    private nonisolated static let structure: Set<String> = [
      "subLayers",
      "subLayerOffsets",
      "primChildren",
      "primOrder",
    ]

    /// Returns whether a Swift or Godot class runs the prim.
    nonisolated static func hasBehavior(_ prim: UsdPrim) -> Bool
    {
      let behavior: Tf.Token? = prim.akari.game.behavior
      return behavior != nil
    }

    private nonisolated static func motion(_ prim: UsdPrim) -> Game.Motion
    {
      UsdPhysics.RigidBodyAPI(prim).physics.kinematicEnabled ? .kinematic : .dynamic
    }

    /// Returns the gravity of the first physics scene, or earth gravity down the up axis when there is none.
    private nonisolated static func gravity(_ scene: UsdPrim?,
                                            _ space: Space) -> SIMD3<Double>
    {
      let down = SIMD3<Double>(0, -1, 0)
      guard let scene else { return down * 9.81 }

      let physics = UsdPhysics.Scene(scene).physics
      let authored = vector(physics.gravityDirection)
      let direction = authored == .zero ? down : Akari.Math.normalize(space.game(authored))

      // A negative strength asks for earth gravity, whatever the units are.
      let strength = physics.gravityMagnitude < 0 ? 9.81 : Double(physics.gravityMagnitude) * space.metersPerUnit
      return direction * strength
    }

    /// Returns the values a behavior reads, keyed by the names its Swift class asks for.
    private nonisolated static func settings(_ prim: UsdPrim) -> [String: Game.Setting]
    {
      let game = prim.akari.game
      var settings: [String: Game.Setting] = [:]

      if let speed: Float = game.speed { settings["speed"] = .number(Double(speed)) }
      if let jump: Float = game.jump { settings["jump"] = .number(Double(jump)) }
      if let arrows: Bool = game.arrows { settings["arrows"] = .number(arrows ? 1 : 0) }
      if let keyed: Bool = game.keyed { settings["keyed"] = .number(keyed ? 1 : 0) }
      if let distance: Float = game.distance { settings["distance"] = .number(Double(distance)) }
      if let height: Float = game.height { settings["height"] = .number(Double(height)) }
      if let target = game.target.first { settings["target"] = .text(target.string) }

      return settings
    }

    // MARK: bodies

    /// Returns the body of a prim, with every collider at or under it that no other body owns. One that `feels` and has
    /// none takes the shapes it shows, which tell what it touches and stop nothing.
    private nonisolated static func body(_ prim: UsdPrim,
                                         motion: Game.Motion,
                                         world: Matrix,
                                         cache: inout Pixar.UsdGeomXformCache,
                                         space: Space,
                                         time: Usd.TimeCode,
                                         feels: Bool = false) -> Game.Body
    {
      let owner = rigid(world)
      var colliders: [Game.Collider] = []
      var isSensor = false

      func gather(_ prim: UsdPrim)
      {
        if isSensor ? prim.isA(.gprim) : isCollider(prim),
           let shape = shape(prim,
                             motion: motion,
                             world: cache.GetLocalToWorldTransform(prim).simd,
                             owner: owner,
                             space: space,
                             time: time)
        {
          colliders.append(shape)
        }

        // A rigid body or a behavior further down gathers its own colliders.
        for child in prim.children where !isRigidBody(child) && !hasBehavior(child)
        {
          gather(child)
        }
      }

      gather(prim)
      if feels, colliders.isEmpty
      {
        isSensor = true
        gather(prim)
      }

      var body = Game.Body(motion: motion,
                           colliders: colliders)
      body.isSensor = isSensor
      surface(prim, &body)

      if prim.hasAPI(UsdPhysics.MassAPI.schemaType)
      {
        let mass = Double(UsdPhysics.MassAPI(prim).physics.mass)
        body.mass = mass > 0 ? mass : nil
      }

      if motion == .dynamic
      {
        let physics = UsdPhysics.RigidBodyAPI(prim).physics
        body.velocity = space.game(vector(physics.velocity)) * space.metersPerUnit
        body.angularVelocity = space.game(vector(physics.angularVelocity)) * .pi / 180
      }

      return body
    }

    /// Returns the friction and bounce of the physics material bound to the prim, resolving bindings the way usdshade
    /// does.
    private nonisolated static func surface(_ prim: UsdPrim,
                                            _ body: inout Game.Body)
    {
      // OpenUSDKit binds materials but leaves resolving them to usdshade, which knows about strengths and purposes.
      let material = UsdShade.MaterialBindingAPI(prim).ComputeBoundMaterial(physicsPurpose, nil, true).GetPrim()
      guard material.isValid, material.hasAPI(UsdPhysics.MaterialAPI.schemaType) else { return }

      let physics = UsdPhysics.MaterialAPI(material).physics
      body.friction = Double(physics.dynamicFriction)
      body.bounce = Double(physics.restitution)
    }

    /// The material purpose that usd physics binds its materials under.
    private nonisolated static let physicsPurpose = Tf.Token("physics")

    /// Returns the shape a collider prim gives its body, placed relative to the body.
    private nonisolated static func shape(_ prim: UsdPrim,
                                          motion: Game.Motion,
                                          world: Matrix,
                                          owner: Matrix,
                                          space: Space,
                                          time: Usd.TimeCode) -> Game.Collider?
    {
      let size = scale(world) * space.metersPerUnit
      let offset = relative(rigid(world),
                            to: owner,
                            space: space)

      if prim.isA(.cube)
      {
        let half = UsdGeom.Cube(prim).at(time).size / 2
        return Game.Collider(.box(halfExtents: size * half),
                             offset: offset)
      }

      if prim.isA(.sphere)
      {
        let radius = UsdGeom.Sphere(prim).at(time).radius
        return Game.Collider(.sphere(radius: radius * size.max()),
                             offset: offset)
      }

      if prim.isA(.capsule)
      {
        let capsule = UsdGeom.Capsule(prim)
        let values = capsule.at(time)
        let axis = Axis(capsule.axis.token)
        let radius = values.radius * axis.across(size)
        let height = values.height * axis.along(size) + 2 * radius
        return Game.Collider(.capsule(radius: radius,
                                      height: height),
                             offset: axis.standing(offset))
      }

      if prim.isA(.cylinder)
      {
        let cylinder = UsdGeom.Cylinder(prim)
        let values = cylinder.at(time)
        let axis = Axis(cylinder.axis.token)
        return Game.Collider(.cylinder(radius: values.radius * axis.across(size),
                                       height: values.height * axis.along(size)),
                             offset: axis.standing(offset))
      }

      if prim.isA(.mesh)
      {
        return mesh(prim,
                    motion: motion,
                    size: size,
                    offset: offset,
                    time: time)
      }

      return bounds(prim,
                    size: size,
                    offset: offset,
                    time: time)
    }

    /// Returns the shape of a mesh collider, the way its approximation asks for.
    private nonisolated static func mesh(_ prim: UsdPrim,
                                         motion: Game.Motion,
                                         size: SIMD3<Double>,
                                         offset: Game.Pose,
                                         time: Usd.TimeCode) -> Game.Collider?
    {
      let mesh = SceneEdit.mesh(prim,
                                time.GetValue())
      guard mesh.valid else { return nil }

      let scale = SIMD3<Float>(size)
      let flat = mesh.points
      let points: [SIMD3<Float>] = stride(from: 0,
                                          to: flat.count - 2,
                                          by: 3).map
      { i in
        let point = SIMD3<Float>(flat[i],
                                 flat[i + 1],
                                 flat[i + 2])
        return point * scale
      }

      typealias Approximation = UsdPhysics.MeshCollisionAPI.Approximation
      let approximation: Approximation? = prim.hasAPI(UsdPhysics.MeshCollisionAPI.schemaType)
        ? UsdPhysics.MeshCollisionAPI(prim).physics.approximation
        : nil

      if approximation == Approximation.boundingCube || approximation == Approximation.boundingSphere
      {
        return bounds(prim,
                      size: size,
                      offset: offset,
                      time: time,
                      round: approximation == Approximation.boundingSphere)
      }

      // A mesh with no approximation, or with none or a simplification, asks to collide with its own triangles.
      let exact = approximation.map { $0 == Approximation.none || $0 == Approximation.meshSimplification } ?? true

      // Only bodies that never move can collide with every triangle. The rest use the hull.
      guard exact, motion == .fixed else { return Game.Collider(.convex(points: points), offset: offset) }

      // Triangles are a hollow shell, so whoever is shoved into one walks out through its other side. A mesh that is its
      // own hull, like a box or a pillar, is solid all the way through instead.
      let triangles = fan(mesh.counts, mesh.indices)
      let shape: Game.Shape = isHull(points, triangles)
        ? .convex(points: points)
        : .triangles(points: points, indices: triangles)
      return Game.Collider(shape, offset: offset)
    }

    /// The most points a mesh can have and still collide as a hull, which keeps the check and the hull cheap.
    private nonisolated static let mostHullPoints = 128

    /// Whether a mesh is closed and bulges outward everywhere, so that it is the same shape as its hull.
    private nonisolated static func isHull(_ points: [SIMD3<Float>],
                                           _ triangles: [Int32]) -> Bool
    {
      guard (4 ... mostHullPoints).contains(points.count) else { return false }

      return isClosed(points, triangles) && isConvex(points, triangles)
    }

    /// Whether every edge has a face on both sides. Points in the same place count as one.
    private nonisolated static func isClosed(_ points: [SIMD3<Float>],
                                             _ triangles: [Int32]) -> Bool
    {
      struct Edge: Hashable
      {
        var from: SIMD3<Float>
        var to: SIMD3<Float>
      }

      var open: [Edge: Int] = [:]
      for start in stride(from: 0,
                          to: triangles.count,
                          by: 3)
      {
        let corners = (0 ..< 3).map { points[Int(triangles[start + $0])] }
        for side in 0 ..< 3
        {
          let from = corners[side]
          let to = corners[(side + 1) % 3]
          open[Edge(from: from, to: to), default: 0] += 1
          open[Edge(from: to, to: from), default: 0] -= 1
        }
      }

      return open.values.allSatisfy { $0 == 0 }
    }

    /// Whether every point lies on one side of every face, with some of them off it.
    private nonisolated static func isConvex(_ points: [SIMD3<Float>],
                                             _ triangles: [Int32]) -> Bool
    {
      let low = points.reduce(points[0], pointwiseMin)
      let high = points.reduce(points[0], pointwiseMax)
      let slack = (high - low).max() * 1e-4

      return stride(from: 0,
                    to: triangles.count,
                    by: 3).allSatisfy
      { start in
        let corner = points[Int(triangles[start])]
        let normal = Akari.Math.cross(points[Int(triangles[start + 1])] - corner,
                                      points[Int(triangles[start + 2])] - corner)
        let size = Akari.Math.length(normal)
        guard size > 0 else { return true }

        let heights = points.map { Akari.Math.dot($0 - corner, normal) / size }
        let above = heights.max() ?? 0
        let below = heights.min() ?? 0
        return (above <= slack) != (below >= -slack)
      }
    }

    /// Returns a box or ball around what the prim shows, for prims with no shape of their own.
    private nonisolated static func bounds(_ prim: UsdPrim,
                                           size: SIMD3<Double>,
                                           offset: Game.Pose,
                                           time: Usd.TimeCode,
                                           round: Bool = false) -> Game.Collider?
    {
      guard let box = localBounds(prim, time) else { return nil }

      let half = (box.max - box.min) / 2 * size
      var placed = offset
      placed.origin += offset.x * ((box.min.x + box.max.x) / 2 * size.x)
        + offset.y * ((box.min.y + box.max.y) / 2 * size.y)
        + offset.z * ((box.min.z + box.max.z) / 2 * size.z)

      return Game.Collider(round ? .sphere(radius: half.max()) : .box(halfExtents: half),
                           offset: placed)
    }

    /// Returns the prim's bounds in its own space, or nil for a prim that shows nothing.
    private nonisolated static func localBounds(_ prim: UsdPrim,
                                                _ time: Usd.TimeCode) -> (min: SIMD3<Double>, max: SIMD3<Double>)?
    {
      var cache = SceneEdit.bboxCache(time)
      let range = cache.ComputeUntransformedBound(prim).ComputeAlignedRange()
      guard !range.IsEmpty() else { return nil }

      #if compiler(>=6.4) && canImport(Usd)
        return (range.GetMinConsuming().simd, range.GetMaxConsuming().simd)
      #else
        return (range.GetMin().simd, range.GetMax().simd)
      #endif
    }

    /// Splits polygons into triangles that fan out from their first corner.
    private nonisolated static func fan(_ counts: [Int32],
                                        _ indices: [Int32]) -> [Int32]
    {
      var triangles: [Int32] = []
      var start = 0

      for count in counts.map(Int.init)
      {
        for corner in stride(from: 1,
                             to: count - 1,
                             by: 1)
        {
          triangles.append(indices[start])
          triangles.append(indices[start + corner])
          triangles.append(indices[start + corner + 1])
        }

        start += count
      }

      return triangles
    }

    /// The axis a capsule or cylinder stands along. Godot stands them along y.
    private enum Axis
    {
      case x
      case y
      case z

      init(_ token: Tf.Token)
      {
        switch token.string
        {
          case "X":
            self = .x
          case "Y":
            self = .y
          default:
            self = .z
        }
      }

      /// Returns the scale along the axis.
      func along(_ scale: SIMD3<Double>) -> Double
      {
        switch self
        {
          case .x:
            scale.x
          case .y:
            scale.y
          case .z:
            scale.z
        }
      }

      /// Returns the largest scale across the axis, which the round sides follow.
      func across(_ scale: SIMD3<Double>) -> Double
      {
        switch self
        {
          case .x:
            max(scale.y, scale.z)
          case .y:
            max(scale.x, scale.z)
          case .z:
            max(scale.x, scale.y)
        }
      }

      /// Turns an offset so that the y axis Godot stands shapes along points down this axis.
      func standing(_ pose: Game.Pose) -> Game.Pose
      {
        var turned = pose
        switch self
        {
          case .x:
            turned.x = -pose.y
            turned.y = pose.x
          case .y:
            break
          case .z:
            turned.y = pose.z
            turned.z = -pose.y
        }

        return turned
      }
    }

    // MARK: poses

    /// A usd matrix as simd, row major like usd, so that the axes are its first three rows and the position is its
    /// last.
    typealias Matrix = SIMD16<Double>

    /// Returns the length of each axis of a world matrix.
    nonisolated static func scale(_ m: Matrix) -> SIMD3<Double>
    {
      SIMD3(Akari.Math.length(row(m, 0)),
            Akari.Math.length(row(m, 1)),
            Akari.Math.length(row(m, 2)))
    }

    /// Returns a world matrix with the scale taken out of its axes.
    nonisolated static func rigid(_ m: Matrix) -> Matrix
    {
      matrix(x: Akari.Math.normalize(row(m, 0)),
             y: Akari.Math.normalize(row(m, 1)),
             z: Akari.Math.normalize(row(m, 2)),
             origin: row(m, 3))
    }

    /// Returns the game pose of a stage world matrix.
    nonisolated static func pose(_ m: Matrix,
                                 _ space: Space) -> Game.Pose
    {
      let r = rigid(m)
      return Game.Pose(x: space.game(row(r, 0)),
                       y: space.game(row(r, 1)),
                       z: space.game(row(r, 2)),
                       origin: space.game(row(r, 3)) * space.metersPerUnit)
    }

    /// Returns the stage world matrix of a game pose, with the prim's scale put back.
    nonisolated static func world(_ pose: Game.Pose,
                                  scale: SIMD3<Double>,
                                  _ space: Space) -> Matrix
    {
      matrix(x: space.stage(pose.x) * scale.x,
             y: space.stage(pose.y) * scale.y,
             z: space.stage(pose.z) * scale.z,
             origin: space.stage(pose.origin) / space.metersPerUnit)
    }

    /// Returns where a rigid world matrix stands inside another one, in meters.
    private nonisolated static func relative(_ m: Matrix,
                                             to owner: Matrix,
                                             space: Space) -> Game.Pose
    {
      let r = local(m,
                    in: owner)
      return Game.Pose(x: row(r, 0),
                       y: row(r, 1),
                       z: row(r, 2),
                       origin: row(r, 3) * space.metersPerUnit)
    }

    /// Returns whether two matrices are further apart than a game rounds, which keeps where things stand in single
    /// precision.
    nonisolated static func differs(_ a: Matrix,
                                    from b: Matrix,
                                    _ space: Space) -> Bool
    {
      let apart = a - b
      let turn = 1e-4 * scale(b).max()
      return (0 ..< 3).contains { Akari.Math.length(row(apart, $0)) > turn }
        || Akari.Math.length(row(apart, 3)) * space.metersPerUnit > 2e-4
    }

    /// Returns a world matrix as seen from inside a parent world matrix.
    nonisolated static func local(_ world: Matrix,
                                  in parent: Matrix) -> Matrix
    {
      (gf(world) * gf(parent).GetInverse()).simd
    }

    /// Returns the usd matrix that holds a simd one.
    nonisolated static func gf(_ m: Matrix) -> Gf.Matrix4d
    {
      var matrix = Gf.Matrix4d(1)
      matrix.simd = m
      return matrix
    }

    /// Returns a matrix built from its three axes and its position.
    nonisolated static func matrix(x: SIMD3<Double>,
                                   y: SIMD3<Double>,
                                   z: SIMD3<Double>,
                                   origin: SIMD3<Double>) -> Matrix
    {
      Matrix(lowHalf: SIMD8(lowHalf: SIMD4(x, 0),
                            highHalf: SIMD4(y, 0)),
             highHalf: SIMD8(lowHalf: SIMD4(z, 0),
                             highHalf: SIMD4(origin, 1)))
    }

    nonisolated static func row(_ m: Matrix,
                                _ i: Int) -> SIMD3<Double>
    {
      let halves = i < 2 ? m.lowHalf : m.highHalf
      let r = i % 2 == 0 ? halves.lowHalf : halves.highHalf
      return SIMD3(r.x, r.y, r.z)
    }

    private nonisolated static func vector(_ v: Gf.Vec3f) -> SIMD3<Double>
    {
      SIMD3<Double>(v.simd)
    }

    nonisolated static func isAncestor(_ ancestor: String,
                                       of path: String) -> Bool
    {
      path.hasPrefix(ancestor + "/")
    }

    // MARK: moving

    /// The matrix that leaves a prim where it is.
    nonisolated static let identity = Matrix(1,
                                             0,
                                             0,
                                             0,
                                             0,
                                             1,
                                             0,
                                             0,
                                             0,
                                             0,
                                             1,
                                             0,
                                             0,
                                             0,
                                             0,
                                             1)

    /// Returns `a` times `b` for row-major matrices, so that `offset` times a mover's world matrix is the world matrix
    /// of a prim inside it.
    nonisolated static func multiply(_ a: Matrix,
                                     _ b: Matrix) -> Matrix
    {
      var product = Matrix()
      for i in 0 ..< 4
      {
        for j in 0 ..< 4
        {
          var sum = 0.0
          for k in 0 ..< 4
          {
            sum += a[i * 4 + k] * b[k * 4 + j]
          }
          product[i * 4 + j] = sum
        }
      }

      return product
    }
  }
}
