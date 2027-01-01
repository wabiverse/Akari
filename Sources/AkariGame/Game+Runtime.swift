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

#if canImport(SwiftGodot)
  import AppKit
  import CGodot
  import SwiftGodot

  public extension Game
  {
    /// Runs Godot inside the app on the main thread, with one instance for as long as the app lives.
    @MainActor
    final class Runtime
    {
      public static let shared = Runtime()

      /// Whether this platform can run games.
      public static let isAvailable = true

      public enum Failure: Error
      {
        case godotFailedToStart
        case noSceneTree
      }

      private var instance: GodotInstance?
      /// What libgodot made the instance from, which it takes back to destroy the instance.
      private var handle: LGDExtensionObjectPtr?
      private var world: Node3D?
      private var nodes: [String: Node3D] = [:]
      /// The bodies that walk on their own, which are the player and everyone it fights.
      private(set) var characters: [CharacterBody3D] = []
      /// The entity id of each node, keyed by its Godot instance id, to name what a body touches.
      private var ids: [UInt: String] = [:]
      private var sent: [String: Pose] = [:]
      /// The entities that have gone limp.
      private var limp: [String: LimpBody] = [:]
      private var controls = Controls()
      /// When the controller was last read, which its camera turn is timed by.
      private var padRead = Date()
      private var registrations: [ObjectIdentifier: () -> Void] = [:]

      /// Whether a game is loaded and running.
      public private(set) var isRunning = false

      /// How many entities the loaded game moves.
      public var entityCount: Int
      {
        nodes.count
      }

      /// Whether the game holds still. Godot keeps stepping, so the game carries on from the same moment.
      public var isPaused: Bool
      {
        get { instance != nil && (Engine.getMainLoop() as? SceneTree)?.paused == true }
        set
        {
          guard instance != nil else { return }

          (Engine.getMainLoop() as? SceneTree)?.paused = newValue
        }
      }

      private init()
      {
        register(AkariSpin.self)
        register(AkariPlayer.self)
        register(AkariFollowCamera.self)
      }

      /// Adds a Swift class that games can name as a behavior.
      public func register<T: Object>(_ type: T.Type)
      {
        let registration = { SwiftGodot.register(type: T.self) }
        registrations[ObjectIdentifier(type)] = registration

        if instance != nil { registration() }
      }

      /// Returns the node that runs the entity of the prim at `path`.
      public func node(at path: String) -> Node3D?
      {
        nodes[path]
      }

      /// Builds the scene in Godot and starts it running.
      public func load(_ scene: Scene) throws
      {
        try boot()
        unload()

        guard let tree = Engine.getMainLoop() as? SceneTree else { throw Failure.noSceneTree }

        let root = tree.root
        let world = Node3D()
        world.name = "World"

        if let space = root.world3d?.space
        {
          let strength = (scene.gravity * scene.gravity).sum().squareRoot()
          let direction = strength > 0 ? scene.gravity / strength : SIMD3(0, -1, 0)
          PhysicsServer3D.areaSetParam(area: space,
                                       param: .gravity,
                                       value: Variant(strength))
          PhysicsServer3D.areaSetParam(area: space,
                                       param: .gravityVector,
                                       value: Variant(Vector3(direction)))
        }

        // Every node is placed and given its settings before it enters the tree, so its behavior starts where the prim
        // stands.
        fill(world, with: scene.entities)

        root.addChild(node: world)
        self.world = world
        isRunning = true
      }

      /// Puts more entities into the game that is running.
      public func add(_ entities: [Entity])
      {
        guard let world else { return }

        fill(world, with: entities)
      }

      /// Takes entities out of the game that is running.
      public func remove(_ ids: [String])
      {
        for id in ids
        {
          sent[id] = nil
          limp[id] = nil
          guard let node = nodes.removeValue(forKey: id) else { continue }

          self.ids[UInt(node.getInstanceId())] = nil
          node.queueFree()
        }
        characters = nodes.values.compactMap { $0 as? CharacterBody3D }
      }

      private func fill(_ world: Node3D,
                        with entities: [Entity])
      {
        for entity in entities
        {
          let node = Self.node(for: entity)
          world.addChild(node: node)
          nodes[entity.id] = node
          ids[UInt(node.getInstanceId())] = entity.id
          sent[entity.id] = entity.pose
        }
        characters = nodes.values.compactMap { $0 as? CharacterBody3D }
      }

      /// Runs Godot for the time that passed and returns the entities that moved since the last step.
      public func step() -> [String: Pose]
      {
        guard isRunning, let instance else { return [:] }

        readPad()
        _ = instance.iteration()

        var moved: [String: Pose] = [:]
        for (path, node) in nodes where node.isInsideTree()
        {
          let pose = Pose(node.getGlobalTransformInterpolated())
          guard pose != sent[path] else { continue }

          moved[path] = pose
          sent[path] = pose
        }

        return moved
      }

      /// Lets the controller walk whoever the keys walk and turn the camera.
      private func readPad()
      {
        let pad = Pads.shared.read()
        controls.record(pad)
        AkariPlayer.stick = pad?.left ?? .zero
        AkariPlayer.jumps = pad?.held.contains("PadSouth") == true

        let now = Date()
        defer { padRead = now }
        guard let look = pad?.right, look != .zero else { return }

        // It turns slowly near the middle, for a fine aim, and fast at the rim.
        let far = (look * look).sum().squareRoot()
        let step = min(now.timeIntervalSince(padRead), 0.05)
        AkariFollowCamera.active?.turn(yaw: look.x * far * 3.1 * step,
                                       pitch: -look.y * far * 1.9 * step)
      }

      /// Whether the controller shakes along with the game.
      public var vibrates: Bool
      {
        get { Pads.shared.vibrates }
        set { Pads.shared.vibrates = newValue }
      }

      /// Whether controllers are left alone, so that a game can run without taking over the one in someone's hands.
      public var ignoresPads: Bool
      {
        get { Pads.shared.ignoresPads }
        set { Pads.shared.ignoresPads = newValue }
      }

      /// Starts listening for controllers. The one that would play goes to `change` now and each time one comes or goes,
      /// or nil when there is none.
      public func watchPads(_ change: @escaping @MainActor (Pad?) -> Void)
      {
        Pads.shared.onChange = change
      }

      /// The controller in use, or nil while there is none.
      public var pad: Pad?
      {
        Pads.shared.read()
      }

      /// Hands what the player does to the game.
      public func send(_ input: Input)
      {
        guard isRunning else { return }

        controls.record(input)
        if let event = input.event { SwiftGodot.Input.parseInputEvent(event) }
      }

      /// Lets go of every key and button the player holds, for when the app can no longer hear them come up.
      public func releaseAll()
      {
        for name in controls.held
        {
          if name.hasPrefix("Mouse"), let index = Int(name.dropFirst(5))
          {
            send(.mouseButton(index,
                              pressed: false))
          }
          else
          {
            send(.key(name,
                      pressed: false))
          }
        }
      }

      /// Returns what the player did since the last call, and starts the presses and mouse motion over.
      public func takeControls() -> Controls
      {
        defer
        {
          controls.pressed = []
          controls.mouse = .zero
        }

        return controls
      }

      /// Returns how the entity with `id` stands and moves now, or nil when the game has no such entity.
      public func sample(_ id: String) -> Sample?
      {
        guard let node = nodes[id], node.isInsideTree() else { return nil }

        return Sample(pose: Pose(node.getGlobalTransformInterpolated()),
                      velocity: Self.velocity(of: node),
                      touching: touching(node))
      }

      /// Puts the entity with `id` at a pose. A kinematic body pushes what it moves into on the way.
      public func place(_ id: String,
                        at pose: Pose)
      {
        nodes[id]?.globalTransform = Transform3D(pose)
      }

      /// where the entity stands right now, without the easing between physics steps that `sample` has
      public func pose(of id: String) -> Pose?
      {
        guard let node = nodes[id], node.isInsideTree() else { return nil }

        return Pose(node.globalTransform)
      }

      /// everything the entity with `id` overlaps, whether physics moves either of them or not
      public func overlapping(_ id: String) -> [String]
      {
        guard let node = nodes[id], node.isInsideTree() else { return [] }

        return overlapping(node)
      }

      /// whether physics carries the entity along, so that it can be pushed or sent off at a speed
      public func hasMomentum(_ id: String) -> Bool
      {
        nodes[id] is RigidBody3D || nodes[id] is CharacterBody3D
      }

      /// whether the game looks through a camera that it can shake
      public var hasCamera: Bool
      {
        AkariFollowCamera.active != nil
      }

      /// Sets how fast a dynamic body or a character moves, in meters per second.
      public func setVelocity(_ velocity: SIMD3<Double>,
                              of id: String)
      {
        switch nodes[id]
        {
          case let rigid as RigidBody3D:
            rigid.linearVelocity = Vector3(velocity)
          case let character as CharacterBody3D:
            character.velocity = Vector3(velocity)
          default:
            break
        }
      }

      /// How fast a dynamic body moves in meters and turns in radians per second, or nil for anything else.
      public func motion(of id: String) -> (velocity: SIMD3<Double>, turning: SIMD3<Double>)?
      {
        guard let rigid = nodes[id] as? RigidBody3D else { return nil }

        return (rigid.linearVelocity.simd, rigid.angularVelocity.simd)
      }

      /// Gives a dynamic body a kick through its center in newton seconds. A player takes it as a change of speed.
      public func push(_ id: String,
                       impulse: SIMD3<Double>)
      {
        switch nodes[id]
        {
          case let rigid as RigidBody3D:
            rigid.applyCentralImpulse(Vector3(impulse))
          case let player as AkariPlayer:
            player.push(Vector3(impulse))
          default:
            break
        }
      }

      /// Lets the player with `id` walk at `walk` of its speed and turn at `turn` of its turn rate. Passing 1 for both
      /// gives the keys back to it in full.
      public func steer(_ id: String,
                        walk: Double,
                        turn: Double,
                        accel: Double? = nil,
                        facesWalk: Bool? = nil)
      {
        guard let player = nodes[id] as? AkariPlayer else { return }

        player.walking = max(walk, 0)
        player.turning = max(turn, 0)
        if let accel { player.accel = max(accel, 0) }
        if let facesWalk { player.facesWalk = facesWalk }
      }

      /// Walks the player with `id` along `course` in place of the keys, facing the entity with `focus`. Passing nil
      /// gives each back to the keys and the camera.
      public func drive(_ id: String,
                        course: SIMD3<Double>?,
                        focus: String?,
                        speed: Double? = nil)
      {
        guard let player = nodes[id] as? AkariPlayer else { return }

        let share = speed.map { player.share(of: $0) } ?? 1
        player.course = course.map { Vector3($0 * share) }
        player.focus = focus.flatMap { nodes[$0] }
      }

      /// Carries the player with `id` along at the speed of the clip it plays, in meters per second.
      public func carry(_ id: String,
                        velocity: SIMD3<Double>)
      {
        (nodes[id] as? AkariPlayer)?.carry(Vector3(velocity))
      }

      /// Whether others are stopped by the entity with `id`. One that isn't solid still stands on the ground.
      public func setSolid(_ id: String,
                           _ solid: Bool)
      {
        (nodes[id] as? CollisionObject3D)?.collisionLayer = solid ? 1 : 0
      }

      /// Lets the entity with `id` go limp, with physics carrying each of its bones from here on. Nobody is stopped by
      /// it anymore, but whoever walks through it shoves it along. No bones picks it up again.
      public func goLimp(_ id: String,
                         _ bones: [LimpBone])
      {
        limp.removeValue(forKey: id)?.remove()
        setSolid(id, bones.isEmpty)
        guard !bones.isEmpty, let world else { return }

        limp[id] = LimpBody(bones,
                            in: world)
      }

      /// How the bones of a limp entity lie now, and whether any of them still moves.
      public func limpBones(_ id: String) -> (poses: [Pose], isMoving: Bool)?
      {
        limp[id].map { ($0.poses, $0.isMoving) }
      }

      /// How fast the game's time runs against real time. A hit stop drops it for a moment.
      public var timeScale: Double
      {
        get { instance != nil ? Engine.timeScale : 1 }
        set
        {
          guard instance != nil else { return }

          Engine.timeScale = newValue
        }
      }

      /// Shakes the follow camera by `amount`, from a tap at 0.1 to a quake at 1. The shake dies away by itself.
      public func shake(_ amount: Double)
      {
        AkariFollowCamera.active?.shake(amount)
        Pads.shared.shake(amount)
      }

      /// Jumps the follow camera in by `amount`, from a nudge at 0.1 to a lunge at 1. It eases back out by itself.
      public func punch(_ amount: Double)
      {
        AkariFollowCamera.active?.punch(amount)
      }

      /// Keeps the entity with `target` in view of the follow camera `id`. Passing nil hands the camera back to the
      /// mouse.
      public func lock(_ id: String,
                       on target: String?,
                       height: Double,
                       room: Double = 0)
      {
        guard let camera = nodes[id] as? AkariFollowCamera else { return }

        camera.lock = target.flatMap { nodes[$0] }
        camera.lockHeight = height
        camera.lockRoom = room
      }

      /// Swings the follow camera `id` round behind its target, or cuts there, when it isn't locked on to anything.
      public func recenter(_ id: String,
                           atOnce: Bool = false)
      {
        (nodes[id] as? AkariFollowCamera)?.recenter(atOnce: atOnce)
      }

      /// Returns which of `others` stand in plain view of the entity `id`. Characters never hide each other.
      public func sees(_ id: String,
                       _ others: [String]) -> [String]
      {
        guard let node = nodes[id], node.isInsideTree(), let space = node.getWorld3d()?.directSpaceState else { return [] }

        let characters = TypedArray(nodes.values.compactMap { ($0 as? AkariPlayer)?.getRid() })
        let eye = Vector3(x: 0,
                          y: 1.5,
                          z: 0)
        return others.filter
        { other in
          guard let mark = nodes[other], mark.isInsideTree() else { return false }

          let ray = PhysicsRayQueryParameters3D()
          ray.from = node.globalPosition + eye
          ray.to = mark.globalPosition + eye
          ray.collisionMask = 1
          ray.exclude = characters
          return space.intersectRay(Node3D.self, parameters: ray) == nil
        }
      }

      /// Films a cutscene with the follow camera `id` from `spot` looking at `mark` in the game's meters, easing there
      /// over `seconds`. Leaving them out hands the camera back to following.
      public func film(_ id: String,
                       from spot: SIMD3<Double>?,
                       at mark: SIMD3<Double>?,
                       over seconds: Double)
      {
        guard let camera = nodes[id] as? AkariFollowCamera else { return }

        camera.film(from: spot.map { Vector3(x: Float($0.x), y: Float($0.y), z: Float($0.z)) },
                    at: mark.map { Vector3(x: Float($0.x), y: Float($0.y), z: Float($0.z)) },
                    over: seconds)
      }

      /// Stops the game and frees everything it built. Godot itself keeps running for the next game.
      public func unload()
      {
        world?.queueFree()
        world = nil
        nodes = [:]
        characters = []
        ids = [:]
        sent = [:]
        limp = [:]
        controls = Controls()
        isRunning = false
        isPaused = false
        timeScale = 1

        // One more frame lets Godot free the nodes that the game left.
        _ = instance?.iteration()
      }

      /// Starts Godot the first time a game loads.
      private func boot() throws
      {
        guard instance == nil else { return }

        let project = try Self.writeProject()
        let arguments = [
          Bundle.main.executablePath ?? "Kraken",
          "--path",
          project.path,
          "--display-driver",
          "headless",
          "--rendering-driver",
          "dummy",
          "--disable-crash-handler",
        ]

        // Godot sets itself up as a whole Mac app, so the app keeps its own delegate, menu and dock icon.
        let app = NSApplication.shared
        let delegate = app.delegate
        let menu = app.mainMenu
        let policy = app.activationPolicy()
        defer
        {
          app.delegate = delegate
          app.mainMenu = menu
          app.setActivationPolicy(policy)
        }

        let handle = Self.withArguments(arguments)
        {
          libgodot_create_godot_instance($0, $1, Self.initialize)
        }

        guard let handle else { throw Failure.godotFailedToStart }

        // From here on, Godot holds what its own exit handlers lock, so it has to end before the app exits.
        self.handle = handle
        Self.endBeforeExit()

        guard let instance: GodotInstance = getOrInitSwiftObject(nativeHandle: handle,
                                                                 ownership: .borrowed),
          instance.start()
        else
        {
          // If Godot made its instance but couldn't start it, it is taken down now rather than left for the exit.
          shutdown()
          throw Failure.godotFailedToStart
        }

        // Headless Godot would sleep seven milliseconds every frame, since it never draws.
        OS.lowProcessorUsageModeSleepUsec = 0
        self.instance = instance
      }

      /// Whether the app already ends Godot before it exits.
      private static var endsBeforeExit = false

      /// Ends Godot when the app quits, and also from an exit handler for an exit that skips quitting, before the
      /// library's own handlers run.
      private static func endBeforeExit()
      {
        guard !endsBeforeExit else { return }

        endsBeforeExit = true

        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification,
                                               object: nil,
                                               queue: .main)
        { _ in
          MainActor.assumeIsolated { Runtime.shared.shutdown() }
        }

        // Handlers registered after the library loaded run before its own static destructors.
        atexit
        {
          guard Thread.isMainThread else { return }

          MainActor.assumeIsolated { Runtime.shared.shutdown() }
        }
      }

      /// Ends Godot for good, which the app needs before it exits.
      public func shutdown()
      {
        guard let handle else { return }

        unload()
        instance = nil
        self.handle = nil
        libgodot_destroy_godot_instance(handle)
      }

      /// Registers the behaviors once Godot can take classes.
      private func registerBehaviors()
      {
        for registration in registrations.values
        {
          registration()
        }
      }

      /// Connects Swift to Godot as it starts. Godot calls this back from inside create.
      private static let initialize: LGDExtensionInitializationFunction =
      { getProcAddress, library, initialization in
        guard let getProcAddress, let library, let initialization else { return 0 }

        initializeSwiftModule(unsafeBitCast(getProcAddress, to: OpaquePointer.self),
                              unsafeBitCast(library, to: OpaquePointer.self),
                              initialization,
                              initHook:
                              { level in
                                guard level == .scene else { return }

                                MainActor.assumeIsolated { Runtime.shared.registerBehaviors() }
                              },
                              deInitHook: { _ in },
                              minimumInitializationLevel: .core)
        return 1
      }

      /// Writes the empty Godot project that every game runs inside. It goes outside the app bundle, since Godot writes
      /// next to it.
      private static func writeProject() throws -> URL
      {
        let folder = FileManager.default.temporaryDirectory.appending(path: "akari-game")
        let cache = folder.appending(path: ".godot")
        try FileManager.default.createDirectory(at: cache,
                                                withIntermediateDirectories: true)

        try project.write(to: folder.appending(path: "project.godot"),
                          atomically: true,
                          encoding: .utf8)
        try mainScene.write(to: folder.appending(path: "main.tscn"),
                            atomically: true,
                            encoding: .utf8)
        try "list=[]\n".write(to: cache.appending(path: "global_script_class_cache.cfg"),
                              atomically: true,
                              encoding: .utf8)
        return folder
      }

      /// The Godot project. Physics runs on Jolt and moves smoothly between its fixed steps.
      private static let project = """
        config_version=5

        [application]

        config/name="Akari Game"
        run/main_scene="res://main.tscn"

        [physics]

        common/physics_interpolation=true
        3d/physics_engine="Jolt Physics"

        """

      private static let mainScene = """
        [gd_scene format=3]

        [node name="Root" type="Node"]

        """

      /// Calls `body` with the arguments laid out the way a C main function takes them.
      private static func withArguments<T>(_ arguments: [String],
                                           _ body: (Int32, UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>) -> T) -> T
      {
        let strings = arguments.map { strdup($0) }
        defer { strings.forEach { free($0) } }

        var pointers = strings + [nil]
        return pointers.withUnsafeMutableBufferPointer { body(Int32(arguments.count), $0.baseAddress!) }
      }
    }
  }

  private extension Game.Runtime
  {
    /// Returns the ids of the entities a node touches, for a dynamic body by its contacts and for a character by what
    /// it slid along.
    func touching(_ node: Node3D) -> [String]
    {
      var hits: [Object] = []

      if let rigid = node as? RigidBody3D
      {
        hits = rigid.getCollidingBodies().compactMap(\.self)
      }
      else if let character = node as? CharacterBody3D
      {
        for index in 0 ..< character.getSlideCollisionCount()
        {
          if let hit = character.getSlideCollision(slideIdx: index)?.getCollider() { hits.append(hit) }
        }
      }

      return hits.compactMap { ids[UInt($0.getInstanceId())] }
    }

    /// where the bodies that only feel others are, past the ones that stop things and the limp ones
    static let sensorLayer: UInt32 = 1 << 2

    /// how near two bodies have to be to touch, in meters
    static let reach = 0.01

    /// finds everything whose shape overlaps one of the node's, which physics only reports by itself for what it moves
    func overlapping(_ node: Node3D) -> [String]
    {
      guard let body = node as? CollisionObject3D, let space = body.getWorld3d()?.directSpaceState else { return [] }

      var found: Set<String> = []
      for case let child as CollisionShape3D in body.getChildren()
      {
        guard let shape = child.shape, !(shape is ConcavePolygonShape3D) else { continue }

        let query = PhysicsShapeQueryParameters3D()
        query.shape = shape
        query.transform = child.globalTransform
        query.margin = Self.reach
        query.collisionMask = 1 | Self.sensorLayer
        query.exclude = TypedArray([body.getRid()])

        for hit in space.intersectShape(parameters: query)
        {
          guard let id = hit["collider_id"].flatMap(Int64.init) else { continue }

          if let path = ids[UInt(bitPattern: Int(id))] { found.insert(path) }
        }
      }
      return found.sorted()
    }

    /// Returns how fast a node moves, which is zero for bodies that physics does not move.
    static func velocity(of node: Node3D) -> SIMD3<Double>
    {
      switch node
      {
        case let rigid as RigidBody3D:
          rigid.linearVelocity.simd
        case let character as CharacterBody3D:
          character.velocity.simd
        default:
          .zero
      }
    }

    /// Makes the Godot node for an entity, which is the behavior class when the entity names one and the body
    /// otherwise.
    static func node(for entity: Game.Entity) -> Node3D
    {
      let node = behavior(entity.behavior) ?? body(entity.body)
      node.name = StringName(entity.id.split(separator: "/").last.map(String.init) ?? "Entity")
      node.transform = Transform3D(entity.pose)

      for (key, setting) in entity.settings
      {
        node.setMeta(name: StringName(key),
                     value: setting.variant)
      }

      if let body = entity.body
      {
        configure(node,
                  body)
      }

      return node
    }

    /// Makes the Godot class that a behavior names, or returns nil when Godot has no class by that name.
    ///
    /// A script behavior has no Godot class, so its prim gets a plain body that the script moves.
    static func behavior(_ name: String?) -> Node3D?
    {
      guard let name, ClassDB.classExists(class: StringName(name)) else { return nil }

      return ClassDB.instantiate(class: StringName(name))?.asObject(Node3D.self)
    }

    /// Makes the Godot body that moves the way the entity asks.
    static func body(_ body: Game.Body?) -> Node3D
    {
      switch body?.motion
      {
        case .fixed:
          StaticBody3D()
        case .dynamic:
          RigidBody3D()
        case .kinematic:
          AnimatableBody3D()
        case nil:
          Node3D()
      }
    }

    /// Gives a node the shapes, mass and surface of its body.
    static func configure(_ node: Node3D,
                          _ body: Game.Body)
    {
      guard let collider = node as? CollisionObject3D else { return }

      for each in body.colliders
      {
        let shape = CollisionShape3D()
        shape.shape = shape3D(each.shape)
        shape.transform = Transform3D(each.offset)
        collider.addChild(node: shape)
      }

      if body.isSensor
      {
        collider.collisionLayer = sensorLayer
        collider.collisionMask = 0
      }

      // synced to physics, a body holds on to its old place until the next step, which loses all but one move in between
      if body.isPlaced, let mover = collider as? AnimatableBody3D, !(mover is AkariSpin)
      {
        mover.syncToPhysics = false
        mover.physicsInterpolationMode = .off
      }

      let surface = PhysicsMaterial()
      surface.friction = body.friction
      surface.bounce = body.bounce

      if let rigid = collider as? RigidBody3D
      {
        rigid.physicsMaterialOverride = surface
        rigid.linearVelocity = Vector3(body.velocity)
        rigid.angularVelocity = Vector3(body.angularVelocity)
        if let mass = body.mass, mass > 0 { rigid.mass = mass }

        // The body reports what it touches, which behaviors ask for.
        rigid.contactMonitor = true
        rigid.maxContactsReported = 8
      }
      else if let fixed = collider as? StaticBody3D
      {
        fixed.physicsMaterialOverride = surface
      }
    }

    /// Makes the Godot shape for a collider shape.
    static func shape3D(_ shape: Game.Shape) -> Shape3D
    {
      switch shape
      {
        case let .box(halfExtents):
          let box = BoxShape3D()
          box.size = Vector3(halfExtents * 2)
          return box

        case let .sphere(radius):
          let sphere = SphereShape3D()
          sphere.radius = radius
          return sphere

        case let .capsule(radius, height):
          let capsule = CapsuleShape3D()
          capsule.radius = radius
          capsule.height = height
          return capsule

        case let .cylinder(radius, height):
          let cylinder = CylinderShape3D()
          cylinder.radius = radius
          cylinder.height = height
          return cylinder

        case let .convex(points):
          let hull = ConvexPolygonShape3D()
          hull.points = PackedVector3Array(points.map(Vector3.init))
          return hull

        case let .triangles(points, indices):
          // Godot takes a triangle soup, with each triangle's three corners one after another.
          let soup = ConcavePolygonShape3D()
          soup.data = PackedVector3Array(indices.map { Vector3(points[Int($0)]) })
          soup.backfaceCollision = true
          return soup
      }
    }
  }

  private extension Game.Input
  {
    /// The Godot event for what the player did.
    var event: InputEvent?
    {
      switch self
      {
        case let .key(name, pressed):
          let key = OS.findKeycodeFromString(name)
          guard key != .none else { return nil }

          let event = InputEventKey()
          event.keycode = key
          event.physicalKeycode = key
          event.pressed = pressed
          return event

        case let .mouseMotion(delta):
          let event = InputEventMouseMotion()
          event.relative = Vector2(x: Float(delta.x),
                                   y: Float(delta.y))
          return event

        case let .mouseButton(index, pressed):
          let event = InputEventMouseButton()
          event.buttonIndex = MouseButton(rawValue: Int64(index)) ?? .left
          event.pressed = pressed
          return event
      }
    }
  }

  private extension Game.Setting
  {
    var variant: Variant
    {
      switch self
      {
        case let .number(value):
          Variant(value)
        case let .flag(value):
          Variant(value)
        case let .text(value):
          Variant(value)
        case let .vector(value):
          Variant(Vector3(value))
      }
    }
  }

  extension Vector3
  {
    init(_ v: SIMD3<Double>)
    {
      self.init(SIMD3<Float>(v))
    }

    init(_ v: SIMD3<Float>)
    {
      self.init(x: v.x,
                y: v.y,
                z: v.z)
    }

    var simd: SIMD3<Double>
    {
      SIMD3<Double>(SIMD3(x, y, z))
    }
  }

  extension Transform3D
  {
    /// Goes through Godot so the axes land as the columns of the basis.
    init(_ pose: Game.Pose)
    {
      self.init(xAxis: Vector3(pose.x),
                yAxis: Vector3(pose.y),
                zAxis: Vector3(pose.z),
                origin: Vector3(pose.origin))
    }
  }

  extension Game.Pose
  {
    /// Godot keeps a basis as its rows, so each axis is read down a column.
    init(_ transform: Transform3D)
    {
      let rows = transform.basis
      self.init(x: SIMD3(Double(rows.x.x), Double(rows.y.x), Double(rows.z.x)),
                y: SIMD3(Double(rows.x.y), Double(rows.y.y), Double(rows.z.y)),
                z: SIMD3(Double(rows.x.z), Double(rows.y.z), Double(rows.z.z)),
                origin: transform.origin.simd)
    }
  }

#else

  public extension Game
  {
    /// Stands in where Godot does not run yet. Every game stays stopped.
    @MainActor
    final class Runtime
    {
      public static let shared = Runtime()
      public static let isAvailable = false

      public private(set) var isRunning = false
      public var isPaused = false
      public let entityCount = 0

      private init()
      {}

      public func load(_: Scene) throws
      {}

      public func step() -> [String: Pose]
      {
        [:]
      }

      public func send(_: Input)
      {}

      public var vibrates = true

      public var ignoresPads = false

      public func watchPads(_: @escaping @MainActor (Pad?) -> Void)
      {}

      public var pad: Pad?
      {
        nil
      }

      public func releaseAll()
      {}

      public func takeControls() -> Controls
      {
        Controls()
      }

      public func sample(_: String) -> Sample?
      {
        nil
      }

      public func place(_: String,
                        at _: Pose)
      {}

      public func pose(of _: String) -> Pose?
      {
        nil
      }

      public func overlapping(_: String) -> [String]
      {
        []
      }

      public func add(_: [Entity])
      {}

      public func remove(_: [String])
      {}

      public func motion(of _: String) -> (velocity: SIMD3<Double>, turning: SIMD3<Double>)?
      {
        nil
      }

      public func hasMomentum(_: String) -> Bool
      {
        false
      }

      public var hasCamera: Bool
      {
        false
      }

      public func setVelocity(_: SIMD3<Double>,
                              of _: String)
      {}

      public func setSolid(_: String,
                           _: Bool)
      {}

      public func goLimp(_: String,
                         _: [LimpBone])
      {}

      public func limpBones(_: String) -> (poses: [Pose], isMoving: Bool)?
      {
        nil
      }

      public func push(_: String,
                       impulse _: SIMD3<Double>)
      {}

      public func lock(_: String,
                       on _: String?,
                       height _: Double,
                       room _: Double = 0)
      {}

      public func recenter(_: String,
                           atOnce _: Bool = false)
      {}

      public func film(_: String,
                       from _: SIMD3<Double>?,
                       at _: SIMD3<Double>?,
                       over _: Double)
      {}

      public func sees(_: String,
                       _: [String]) -> [String]
      {
        []
      }

      public func steer(_: String,
                        walk _: Double,
                        turn _: Double,
                        accel _: Double? = nil,
                        facesWalk _: Bool? = nil)
      {}

      public func drive(_: String,
                        course _: SIMD3<Double>?,
                        focus _: String?,
                        speed _: Double? = nil)
      {}

      public func carry(_: String,
                        velocity _: SIMD3<Double>)
      {}

      public var timeScale = 1.0

      public func shake(_: Double)
      {}

      public func punch(_: Double)
      {}

      public func unload()
      {}

      public func shutdown()
      {}
    }
  }

#endif
