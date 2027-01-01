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

/// The game the open stage plays in the game tab.
public var game: Game
{
  Game.current
}

/// Plays the open stage as a game. Godot runs its physics and akari draws every frame.
///
/// The stage is the game. Usd physics says what collides and what falls, a prim names the
/// behavior that runs it in akari:game:behavior, and everything the game moves lands in the
/// session layer, so stopping puts every prim back where the stage has it.
public final class Game
{
  public static let current = Game()

  public enum State: String, Sendable
  {
    case stopped
    case starting
    case playing
    case paused
  }

  /// Makes a behavior for an entity, by the name prims give it.
  private var kinds: [String: (Entity) -> any Behavior] = [:]
  private var entities: [String: Entity] = [:]
  /// the behavior each prim names, by its path
  private(set) var behaviors: [String: String] = [:]
  /// The behaviors running now and the prims they run, in prim path order so every run goes the same way.
  private var running: [(path: String, behavior: any Behavior)] = []
  /// What the behaviors asked for this frame, sent with the request for the next one.
  private var commands: [[String: Any]] = []

  /// What the game shows over the viewport while it plays.
  public let hud = HUD()

  /// Numbers the game remembers by name, which its graphs share. They are saved with the game and are there again when it
  /// goes on from a save.
  public var values: [String: Double] = [:]
  /// The values as the app last heard them.
  private var sentValues: [String: Double] = [:]

  /// Whether a script runs the game now, so that what it asks for goes along with the next frame.
  private var runs = false

  /// Where play is on the scene's timeline.
  private var clock = (seconds: 0.0, start: 1, rate: 24.0)

  private init() {}

  public var state: State
  {
    State(rawValue: Connection.shared.call("game.state") as? String ?? "") ?? .stopped
  }

  /// Opens the game tab and plays the stage.
  ///
  /// With `start` it begins at the prim of that name in akari:game:start instead of where the stage has the player, so a
  /// fight or a room deep in a level can be tried without walking there.
  public func play(from start: String? = nil)
  {
    if let start { startPoint = start }
    Connection.shared.call("game.play", ["script": Kraken.scriptPath])
  }

  /// Plays the stage on from a saved game.
  public func play(saved name: String)
  {
    Connection.shared.call("game.play", [
      "script": Kraken.scriptPath,
      "saved": name,
    ])
  }

  /// The names of the games saved in the open scene, newest first.
  public var saves: [String]
  {
    Connection.shared.call("game.saves") as? [String] ?? []
  }

  /// Saves the game as it stands now, over the save that has this name already.
  ///
  /// The save is a usd layer of its own over the scene. It holds where everything the game moved stands, how characters
  /// are posed, what shows, what was spawned and `values`. It can be opened and edited like any other scene, and
  /// `play(saved:)` goes on from it. Nothing is written until this is called, and the game doesn't wait for the file.
  public func save(_ name: String = "Save")
  {
    send([
      "op": "save",
      "name": name,
    ])
  }

  /// Whether this game saves itself when the player gets to a place that play can start from, when it stops and when
  /// Kraken quits. The preferences decide for a game that doesn't say.
  public var autosave = false
  {
    didSet
    {
      send([
        "op": "autosave",
        "value": autosave,
      ])
    }
  }

  /// Writes the moment into the scene itself, in the layer being edited and as one undo step, so that it stays once the
  /// game stops.
  public func keep()
  {
    send(["op": "keep"])
  }

  /// Puts a model into the running game and returns it, ready to be moved.
  ///
  /// The model is one of the asset library's by its name, or a usd file beside the scene. It brings its physics, its
  /// clips and its behaviors along. It is gone when the game stops, and a save or `keep()` holds on to it. When there is
  /// no such model the game says so and plays on, and this is nil.
  @discardableResult
  public func spawn(_ asset: String,
                    at place: Vec3,
                    rotation: Vec3 = .zero,
                    named name: String? = nil) -> Entity?
  {
    spawn(asset,
          at: [place],
          rotation: rotation,
          named: name).first
  }

  /// Puts a model into the running game at every one of these places, which costs no more than one does.
  @discardableResult
  public func spawn(_ asset: String,
                    at places: [Vec3],
                    rotation: Vec3 = .zero,
                    named name: String? = nil) -> [Entity]
  {
    var ask: [String: Any] = [
      "asset": asset,
      "at": places.map(json),
      "rotation": json(rotation),
    ]
    ask["name"] = name
    let reply = Connection.shared.call("game.spawn", ask) as? [String: Any] ?? [:]
    let named = reply["behaviors"] as? [String: String] ?? [:]
    behaviors.merge(named) { $1 }
    if runs { start(named) }
    return (reply["paths"] as? [String] ?? []).map(entity)
  }

  /// The places the stage lets play start from, by the names their prims give in akari:game:start.
  public var starts: [String]
  {
    Connection.shared.call("game.starts") as? [String] ?? []
  }

  /// The place that play starts from, which is also picked in the game bar, or nil for where the stage has the player.
  public var startPoint: String?
  {
    get
    {
      let name = Connection.shared.call("game.startPoint") as? String ?? ""
      return name.isEmpty ? nil : name
    }
    set { Connection.shared.call("game.startPoint", ["name": newValue ?? ""]) }
  }

  /// Whether an area that was just shown or hidden, or the detail for a view that was just cut to, is still being built
  /// in the background. The old one stays drawn until the new one is whole.
  public private(set) var isStreaming = false

  /// The frame of the scene's timeline that play has come to, which starts at the first one.
  public var timelineFrame: Double
  {
    Double(clock.start) + clock.seconds * clock.rate
  }

  /// A number that follows keys through the scene's timeline.
  public func along(_ keys: [(frame: Double, value: Double)]) -> Double
  {
    let (before, after, share) = around(keys)
    return before + (after - before) * share
  }

  /// A place, direction or color that follows keys through the scene's timeline.
  public func along(_ keys: [(frame: Double, value: Vec3)]) -> Vec3
  {
    let (before, after, share) = around(keys)
    return before + (after - before) * share
  }

  /// Anything else that has keys, which holds each one until the next.
  public func along<Value>(_ keys: [(frame: Double, value: Value)]) -> Value
  {
    around(keys).before
  }

  private func around<Value>(_ keys: [(frame: Double, value: Value)]) -> (before: Value, after: Value, share: Double)
  {
    let now = timelineFrame
    guard let next = keys.firstIndex(where: { $0.frame > now }) else { return (keys[keys.count - 1].value, keys[keys.count - 1].value, 0) }
    guard next > 0 else { return (keys[0].value, keys[0].value, 0) }

    let before = keys[next - 1]
    let after = keys[next]
    return (before.value, after.value, (now - before.frame) / (after.frame - before.frame))
  }

  public func pause()
  {
    Connection.shared.call("game.pause")
  }

  /// Ends the game, which puts every prim back where the stage has it.
  public func stop()
  {
    Connection.shared.call("game.stop")
  }

  /// Adds a behavior, which then runs every prim whose akari:game:behavior names it.
  public func register<B: Behavior>(_: B.Type)
  {
    kinds[B.name] = { B($0) }
  }

  /// The prim at `path`, as the game moves it.
  public subscript(_ path: String) -> Entity
  {
    entity(path)
  }

  /// The prim, as the game moves it.
  public func entity(_ prim: Prim) -> Entity
  {
    entity(prim.path)
  }

  /// Plays the stage and runs it a frame at a time until the game stops.
  ///
  /// Every frame, the behaviors update in prim path order, then `update` runs. A paused game
  /// waits without updating anything, and the call returns once the game stops.
  public func run(_ update: ((Frame) -> Void)? = nil)
  {
    if state == .stopped { play() }
    clock = (0, Timeline.current.frames.lowerBound, Timeline.current.fps)
    runs = true
    defer { runs = false }

    var first = true
    var last = 0.0

    while true
    {
      var ask: [String: Any] = [
        "commands": commands,
        "watch": Array(entities.keys),
        "first": first,
        "feel": entities.values.filter(\.feels).map(\.path),
      ]
      ask["hud"] = hud.take()
      if values != sentValues, !first
      {
        ask["values"] = values
        sentValues = values
      }
      let lookers = entities.values.filter { !$0.looksFor.isEmpty }
      if !lookers.isEmpty
      {
        ask["sight"] = Dictionary(uniqueKeysWithValues: lookers.map { ($0.path, $0.looksFor.map(\.path)) })
      }
      let reply = Connection.shared.call("game.frame", ask) as? [String: Any] ?? [:]
      commands = []
      for (path, seen) in reply["sight"] as? [String: [String]] ?? [:]
      {
        entities[path]?.seen = Set(seen)
      }

      let now = State(rawValue: reply["state"] as? String ?? "") ?? .stopped
      guard now == .playing || now == .paused else { break }

      for (path, sample) in reply["entities"] as? [String: [String: Any]] ?? [:]
      {
        entities[path]?.absorb(sample)
      }

      if first
      {
        behaviors = reply["behaviors"] as? [String: String] ?? [:]
        values.merge(reply["values"] as? [String: Double] ?? [:]) { $1 }
        last = reply["before"] as? Double ?? 0
        start(behaviors)
        first = false
      }

      isStreaming = reply["streaming"] as? Bool ?? false
      let time = reply["time"] as? Double ?? last
      let frame = Frame(reply,
                        delta: time - last)
      last = time
      clock.seconds = time

      guard now == .playing else { continue }

      for (_, behavior) in running
      {
        behavior.update(frame)
      }
      update?(frame)
    }

    running = []
    entities = [:]
    commands = []
    hud.clear()
  }

  /// Makes a behavior for every prim that names a registered one, then starts them all.
  private func start(_ named: [String: String])
  {
    let made = named.sorted { $0.key < $1.key }.compactMap
    { path, name in
      kinds[name].map { (path: path, behavior: $0(entity(path))) }
    }
    running += made
    made.forEach { $0.behavior.start() }
  }

  /// Lets go of an entity that leaves the game, along with whatever is inside it and the behaviors that run them.
  fileprivate func forget(_ entity: Entity)
  {
    func isInside(_ path: String) -> Bool
    {
      path == entity.path || path.hasPrefix(entity.path + "/")
    }

    entities = entities.filter { !isInside($0.key) }
    behaviors = behaviors.filter { !isInside($0.key) }
    running.removeAll { isInside($0.path) }
  }

  private func entity(_ path: String) -> Entity
  {
    if let known = entities[path] { return known }

    let made = Entity(path: path)
    entities[path] = made
    return made
  }

  /// Asks for something to happen to a prim before the next frame.
  fileprivate func send(_ command: [String: Any])
  {
    // A script that doesn't run the game itself, like one in the console, has no next frame to send it along with.
    guard !runs, state != .stopped else { return commands.append(command) }

    Connection.shared.call("game.command", command.merging(["values": values]) { $1 })
  }

  /// Slows the whole game to `scale` of its speed for `seconds` of real time, which is the freeze a hard hit lands
  /// with. It comes back to full speed over `ease` seconds more, or at once.
  public func hitStop(_ seconds: Double,
                      scale: Double = 0.05,
                      ease: Double = 0)
  {
    send([
      "op": "hitstop",
      "seconds": seconds,
      "scale": scale,
      "ease": ease,
    ])
  }

  /// Jumps the follow camera in toward what it follows, from a nudge at 0.1 to a lunge at 1. It eases back out by
  /// itself.
  public func punch(_ amount: Double)
  {
    send([
      "op": "punch",
      "amount": amount,
    ])
  }

  /// Shakes the follow camera, from a tap at 0.1 to a quake at 1. The shake dies away by itself.
  public func shake(_ amount: Double)
  {
    send([
      "op": "shake",
      "amount": amount,
    ])
  }

  /// Plays a sound where it happens in the world, in the stage's own units, or the same everywhere without a place.
  ///
  /// The file is found beside the scene, in the Sounds folder of the asset library, or by its whole path. The pitch goes
  /// from a half to 2, and the delay is in seconds.
  public func sound(_ file: String,
                    at place: Vec3? = nil,
                    volume: Double = 1,
                    pitch: Double = 1,
                    delay: Double = 0)
  {
    var command: [String: Any] = [
      "op": "sound",
      "file": file,
      "volume": volume,
      "pitch": pitch,
      "delay": delay,
    ]
    command["at"] = place.map(json)
    send(command)
  }

  /// Fades to a stretch of music over some seconds.
  ///
  /// It starts at `start` seconds into the file, and goes round in `loop` once it gets there. Without a loop it plays on
  /// to its end.
  public func music(_ file: String,
                    from start: Double = 0,
                    loop: ClosedRange<Double>? = nil,
                    volume: Double = 1,
                    fade: Double = 1)
  {
    var command: [String: Any] = [
      "op": "music",
      "file": file,
      "from": start,
      "volume": volume,
      "fade": fade,
    ]
    command["loop"] = loop.map { [$0.lowerBound, $0.upperBound] }
    send(command)
  }

  /// Fades the music out over some seconds.
  public func endMusic(fade: Double = 2)
  {
    send([
      "op": "music",
      "fade": fade,
    ])
  }

  /// Lets lightning strike now, at an azimuth in degrees around the sky or anywhere in its storm.
  public func strike(azimuth: Double? = nil)
  {
    var command: [String: Any] = ["op": "strike"]
    command["azimuth"] = azimuth
    send(command)
  }

  /// Draws with another render settings prim of the stage, which holds a sky, fog and exposure of its own, so a hall can
  /// be lit apart from the hills outside.
  ///
  /// With `next` its numbers blend `share` of the way from 0 to 1 into that prim's, the way eyes adjust on the walk out
  /// of a cave. Nil goes back to the one the stage names, and so does the end of the game.
  public func useSettings(_ path: String?,
                          toward next: String? = nil,
                          by share: Double = 0)
  {
    var command: [String: Any] = [
      "op": "settings",
      "share": share,
    ]
    command["prim"] = path
    command["toward"] = next
    send(command)
  }

  /// How hard the wind blows on every cloth, with 1 for its own breeze and 0 for still air. The cloth eases to it.
  public func setWind(_ strength: Double)
  {
    send([
      "op": "wind",
      "strength": strength,
    ])
  }
}

/// Game logic for the prims that name it in akari:game:behavior.
///
/// A behavior keeps the entity it gets, reads and sets its position, rotation and velocity
/// in the stage's own units, and runs once a frame for as long as the game plays.
public protocol Behavior: AnyObject
{
  /// The name prims give in akari:game:behavior, which is the type name unless it says otherwise.
  static var name: String { get }

  init(_ entity: Entity)

  /// Runs once before the first frame.
  func start()

  /// Runs every frame the game plays.
  func update(_ frame: Frame)
}

public extension Behavior
{
  static var name: String
  {
    String(describing: Self.self)
  }

  func start() {}
}

/// One prim the game moves, in the stage's own units and axes.
public final class Entity: Hashable, CustomStringConvertible
{
  public let path: String

  private var known = false
  private var sampledPosition = Vec3.zero
  private var sampledRotation = Vec3.zero
  private var sampledVelocity = Vec3.zero
  private var touchingPaths: [String] = []
  private var sampledClip = ""
  private var sampledClipTime = 0.0
  private var sampledClipLength = 0.0
  private var sampledEvents: Set<String> = []
  private var sampledSockets: [String: Vec3] = [:]

  init(path: String)
  {
    self.path = path
  }

  public static func == (a: Entity,
                         b: Entity) -> Bool
  {
    a.path == b.path
  }

  public func hash(into hasher: inout Hasher)
  {
    hasher.combine(path)
  }

  public var description: String
  {
    "Entity \(path)"
  }

  /// The prim on the stage, for its attributes, its material and the rest of what usd keeps.
  public var prim: Prim?
  {
    scene[path]
  }

  /// Where it is in the world.
  public var position: Vec3
  {
    get
    {
      load()
      return sampledPosition
    }
    set
    {
      sampledPosition = newValue
      game.send([
        "op": "place",
        "path": path,
        "position": json(newValue),
      ])
    }
  }

  /// Where the scene has it and how it is turned there. It stays the same wherever the game moves it, and in a game that
  /// goes on from a save.
  public var home: (position: Vec3, rotation: Vec3)
  {
    let home = Connection.shared.call("game.home", ["path": path]) as? [String: Any] ?? [:]
    return (home.vector("position"), home.vector("rotation"))
  }

  /// Its world rotation in degrees, turned about x, then y, then z, like xformOp:rotateXYZ.
  public var rotation: Vec3
  {
    get
    {
      load()
      return sampledRotation
    }
    set
    {
      sampledRotation = newValue
      game.send([
        "op": "place",
        "path": path,
        "rotation": json(newValue),
      ])
    }
  }

  /// Moves and turns it in one placement, where setting position and rotation one after the other would place it twice.
  public func place(at position: Vec3,
                    rotation: Vec3)
  {
    sampledPosition = position
    sampledRotation = rotation
    game.send([
      "op": "place",
      "path": path,
      "position": json(position),
      "rotation": json(rotation),
    ])
  }

  /// moves it on from where it stands, which adds up right however many times a frame it is asked
  public func move(by offset: Vec3)
  {
    load()
    sampledPosition += offset
    game.send([
      "op": "move",
      "path": path,
      "by": json(offset),
    ])
  }

  /// turns it on from how it stands, by degrees around the axes of the world, as far around as it goes, which rotation
  /// tells from the next frame on
  public func turn(by degrees: Vec3)
  {
    game.send([
      "op": "turn",
      "path": path,
      "by": json(degrees),
    ])
  }

  /// How fast it moves, in stage units per second, which a dynamic body or a character takes.
  public var velocity: Vec3
  {
    get
    {
      load()
      return sampledVelocity
    }
    set
    {
      sampledVelocity = newValue
      game.send([
        "op": "velocity",
        "path": path,
        "value": json(newValue),
      ])
    }
  }

  /// whether anything has asked what it touches, which the game only looks for then
  private(set) var feels = false

  /// The entities it touched on the last frame.
  public var touching: [Entity]
  {
    feels = true
    load()
    return touchingPaths.map { game[$0] }
  }

  /// Whether it touched the entity on the last frame.
  public func touches(_ other: Entity) -> Bool
  {
    feels = true
    load()
    return touchingPaths.contains(other.path)
  }

  /// Takes it out of the game again, for something the game spawned. Anything else only goes out of sight, with
  /// `isVisible`.
  public func despawn()
  {
    game.forget(self)
    game.send([
      "op": "despawn",
      "path": path,
    ])
  }

  /// Whether it draws and lights the scene. False keeps something the game isn't using yet, like a spark waiting to be
  /// thrown, out of the frame and out of the shadows without touching the stage. True also shows a prim that the stage
  /// itself has invisible. The stage has its way again once the game stops.
  public var isVisible: Bool = true
  {
    didSet
    {
      guard isVisible != sentVisible else { return }

      sentVisible = isVisible
      game.send([
        "op": "visible",
        "path": path,
        "value": isVisible,
      ])
    }
  }

  /// Lets physics carry every bone of the rig it wears, for someone who is dead or out cold. It falls on from the pose
  /// it holds, lies on whatever ground there is, and is shoved aside by whoever walks through it without stopping them.
  /// Passing false takes the bones back, so a clip can play on them again.
  ///
  /// A rig that is made of pieces, like a barrel, falls apart into them instead. They set off with `push`, in stage
  /// units per second.
  public func goLimp(_ isLimp: Bool = true,
                     push: Vec3 = Vec3(0, 0, 0))
  {
    game.send([
      "op": "limp",
      "path": path,
      "value": isLimp,
      "push": [
        push.x,
        push.y,
        push.z,
      ],
    ])
  }

  /// Whether others are stopped by it. A player that isn't solid still stands on the ground.
  public var isSolid: Bool = true
  {
    didSet
    {
      guard isSolid != sentSolid else { return }

      sentSolid = isSolid
      game.send([
        "op": "solid",
        "path": path,
        "value": isSolid,
      ])
    }
  }

  /// What the game last heard about `isVisible` and `isSolid`. It has heard nothing when it goes on from a save, where
  /// either can be off already.
  private var sentVisible: Bool?
  private var sentSolid: Bool?

  /// Kicks a dynamic body through its center, or kicks a player, who takes it as a change of speed that dies away.
  public func push(_ impulse: Vec3)
  {
    game.send([
      "op": "push",
      "path": path,
      "impulse": json(impulse),
    ])
  }

  /// Keeps `target` in view of this follow camera, looking at it from `height` above its origin, with the player facing
  /// it. `room` moves the camera that much farther back, which keeps something big in the frame. Nil hands the camera
  /// back to the mouse.
  public func lock(on target: Entity?,
                   height: Double = 1.5,
                   room: Double = 0)
  {
    var command: [String: Any] = [
      "op": "lock",
      "path": path,
      "height": height,
      "room": room,
    ]
    command["target"] = target?.path
    game.send(command)
  }

  /// Swings this follow camera round behind the player, or cuts there, when it isn't locked on to anything.
  public func recenter(atOnce: Bool = false)
  {
    game.send([
      "op": "recenter",
      "path": path,
      "atOnce": atOnce,
    ])
  }

  /// The entities that this one keeps an eye out for. From the next frame on, `sees` tells which of them stand in plain
  /// view.
  public var looksFor: [Entity] = []
  fileprivate(set) var seen: Set<String> = []

  /// Whether nothing solid stands between this entity and `other`, which has to be one it looks for.
  public func sees(_ other: Entity) -> Bool
  {
    seen.contains(other.path)
  }

  /// Films a cutscene with this follow camera, easing to `spot` with its eye on `mark` over `seconds`, or cutting there
  /// at once when there are none.
  public func film(from spot: Vec3,
                   at mark: Vec3,
                   over seconds: Double = 0)
  {
    game.send([
      "op": "film",
      "path": path,
      "from": json(spot),
      "at": json(mark),
      "seconds": seconds,
    ])
  }

  /// Ends the cutscene and lets this camera follow the player again, gliding back in behind it over `seconds` or cutting
  /// there when there are none.
  public func stopFilming(over seconds: Double = 0)
  {
    game.send([
      "op": "film",
      "path": path,
      "seconds": seconds,
    ])
  }

  /// Lets this player walk at `walk` of its speed and turn at `turn` of its turn rate, so a swing or a roll can hold it
  /// to its line. Passing 1 for both gives the keys back in full. `accel` sets how fast its walk builds up and dies
  /// away, in meters per second each second, and is left as it was when nil. `facesWalk` turns the player to face where
  /// it walks, even while the camera is locked on.
  public func steer(walk: Double,
                    turn: Double,
                    accel: Double? = nil,
                    facesWalk: Bool? = nil)
  {
    var command: [String: Any] = [
      "op": "steer",
      "path": path,
      "walk": walk,
      "turn": turn,
    ]
    if let accel { command["accel"] = accel }
    if let facesWalk { command["facesWalk"] = facesWalk }
    game.send(command)
  }

  /// Walks this player along `course` on the ground in place of the keys, up to one long, and keeps it facing `focus`.
  /// Leaving either out gives it back to the keys and the camera. It walks at its own speed, or at `speed` in stage units
  /// per second.
  public func drive(along course: Vec3?,
                    facing focus: Entity? = nil,
                    at speed: Double? = nil)
  {
    var command: [String: Any] = [
      "op": "drive",
      "path": path,
    ]
    if let course { command["course"] = json(course) }
    if let focus { command["focus"] = focus.path }
    if let speed { command["speed"] = speed }
    game.send(command)
  }

  /// Starts the skel animation `clip` on the rig this entity carries, fading it in over `fade` seconds from the pose it
  /// holds, so a clip that is cut short blends on from where it was.
  public func play(_ clip: String,
                   fade: Double = 0.12,
                   speed: Double = 1,
                   loop: Bool = false)
  {
    sampledClip = clip
    sampledClipTime = 0
    sampledEvents = []
    game.send([
      "op": "play",
      "path": path,
      "clip": clip,
      "fade": fade,
      "speed": speed,
      "loops": loop,
    ])
  }

  /// Mixes looping skel animations by weight on one shared stride, at `cycles` strides a second, so a walk and a run
  /// blended by speed keep their feet planted. The first call fades in over `fade` seconds from the pose it holds,
  /// later calls only move the weights and the rate, and `play` hands the rig back to a single clip.
  public func blend(_ clips: [String: Double],
                    cycles: Double,
                    fade: Double = 0.25)
  {
    sampledClip = ""
    sampledClipTime = 0
    sampledClipLength = 0
    sampledEvents = []
    game.send([
      "op": "blend",
      "path": path,
      "clips": clips,
      "cycles": cycles,
      "fade": fade,
    ])
  }

  /// Plays a clip on one joint and everything under it, while the rest of the body keeps moving as it was.
  public func layer(_ clip: String,
                    over joint: String = "Spine",
                    fade: Double = 0.15,
                    loop: Bool = false)
  {
    game.send([
      "op": "layer",
      "path": path,
      "clip": clip,
      "over": joint,
      "fade": fade,
      "loops": loop,
    ])
  }

  /// Lets the joints layered from `joint` on go back to what the rest of the body plays.
  public func endLayer(over joint: String = "Spine",
                       fade: Double = 0.2)
  {
    game.send([
      "op": "layer",
      "path": path,
      "over": joint,
      "fade": fade,
    ])
  }

  /// Holds a joint and everything under it at another joint, like a sword on a back. Nil gives it back to its parent,
  /// and `Away` puts it out of sight.
  public func mount(_ joint: String,
                    at place: String?,
                    fade: Double = 0.1)
  {
    var command: [String: Any] = [
      "op": "mount",
      "path": path,
      "joint": joint,
      "fade": fade,
    ]
    if let place { command["at"] = place }
    game.send(command)
  }

  /// Keeps it at a socket of the rig that `carrier` wears, like a flame on a torch, in the very frame that the rig moves.
  /// Nil lets it go where it is.
  public func ride(on carrier: Entity?,
                   at socket: String = "")
  {
    var command: [String: Any] = [
      "op": "ride",
      "path": path,
      "socket": socket,
    ]
    if let carrier { command["on"] = carrier.path }
    game.send(command)
  }

  /// Changes how fast the rig's clip plays without starting it again. 0 holds it on its pose.
  public func setClipSpeed(_ speed: Double)
  {
    game.send([
      "op": "clipSpeed",
      "path": path,
      "speed": speed,
    ])
  }

  /// The clip its rig plays, or empty when it carries no rig.
  public var clip: String
  {
    load()
    return sampledClip
  }

  /// The number of seconds into its clip.
  public var clipTime: Double
  {
    load()
    return sampledClipTime
  }

  /// How long its clip runs, in seconds.
  public var clipLength: Double
  {
    load()
    return sampledClipLength
  }

  /// Whether its clip has played through, which a clip that loops never does.
  public var clipDone: Bool
  {
    load()
    return sampledClipLength > 0 && sampledClipTime >= sampledClipLength - 1e-6
  }

  /// Whether the clip is inside the event it names as akari:clip:<event>, like the frames a swing can hit in.
  public func isIn(_ event: String) -> Bool
  {
    load()
    return sampledEvents.contains(event)
  }

  /// Where a socket joint of its rig is in the world, like the tip of a blade, or nil when the rig names no such
  /// socket.
  public func socket(_ name: String) -> Vec3?
  {
    load()
    return sampledSockets[name]
  }

  /// A number the prim keeps for its behavior in akari:game:name, or else `fallback`.
  public func setting(_ name: String,
                      _ fallback: Double) -> Double
  {
    prim?["akari:game:\(name)"].number ?? fallback
  }

  /// Takes what the game reported on a frame.
  func absorb(_ sample: [String: Any])
  {
    sampledPosition = sample.vector("position")
    sampledRotation = sample.vector("rotation")
    sampledVelocity = sample.vector("velocity")
    touchingPaths = sample["touching"] as? [String] ?? []
    sampledClip = sample["clip"] as? String ?? ""
    sampledClipTime = sample["clipTime"] as? Double ?? 0
    sampledClipLength = sample["clipLength"] as? Double ?? 0
    sampledEvents = Set(sample["events"] as? [String] ?? [])
    sampledSockets = [:]
    for (name, value) in sample["sockets"] as? [String: Any] ?? [:]
    {
      if let v = value as? [Double], v.count == 3 { sampledSockets[name] = Vec3(v[0], v[1], v[2]) }
    }
    known = true
  }

  /// Asks the game where it is when no frame has reported it yet.
  private func load()
  {
    guard !known, let sample = Connection.shared.call("game.entity", ["path": path]) as? [String: Any] else { return }

    absorb(sample)
  }
}

/// What the game shows over the viewport, such as the player's bars, a boss bar and a banner, sent with the next frame.
public final class HUD
{
  /// A bar filled from 0 to 1.
  public struct Meter: Equatable
  {
    public var label: String
    public var value: Double
    public var color: Vec3
    /// How full the bar was a moment ago, drawn pale behind it so a loss is seen draining away.
    public var trail: Double
    /// How long the bar is compared with the others.
    public var length: Double
    /// A few words at the far end of the bar, like the damage just dealt.
    public var note: String

    public init(_ label: String,
                _ value: Double,
                color: Vec3,
                trail: Double = 0,
                length: Double = 1,
                note: String = "")
    {
      self.label = label
      self.value = value
      self.color = color
      self.trail = trail
      self.length = length
      self.note = note
    }
  }

  /// A small bar over a point in the world, filled from 0 to 1.
  public struct Bar: Equatable
  {
    public var at: Vec3
    public var value: Double
    /// How full the bar was a moment ago, drawn pale behind it.
    public var trail: Double

    public init(at: Vec3,
                _ value: Double,
                trail: Double = 0)
    {
      self.at = at
      self.value = value
      self.trail = trail
    }
  }

  /// One of the four framed slots in the bottom left, showing what a hand holds or the item at hand.
  public struct Slot: Equatable
  {
    public enum Place: String
    {
      case up
      case left
      case right
      case down
    }

    /// The picture in the slot.
    public enum Icon: String
    {
      case none
      case sword
      case shield
      case fist
      case flask
      case rune
      case torch
    }

    public var place: Place
    public var icon: Icon
    /// How many are left, or nil for something that doesn't run out.
    public var count: Int?
    /// Whether it is out and in use now.
    public var isLit: Bool

    public init(_ place: Place,
                _ icon: Icon,
                count: Int? = nil,
                isLit: Bool = true)
    {
      self.place = place
      self.icon = icon
      self.count = count
      self.isLit = isLit
    }
  }

  /// Big text across the middle of the view, with a smaller line under it when `subtitle` is not empty.
  public struct Banner: Equatable
  {
    public var text: String
    public var color: Vec3
    public var subtitle: String
    /// How far it has faded in, from 0 to 1.
    public var shown: Double

    public init(_ text: String,
                color: Vec3 = [1, 1, 1],
                subtitle: String = "",
                shown: Double = 1)
    {
      self.text = text
      self.color = color
      self.subtitle = subtitle
      self.shown = shown
    }
  }

  /// A list to choose from down the left of the view, under a title, with one row picked.
  public struct Menu: Equatable
  {
    public struct Row: Equatable
    {
      public var text: String
      /// What it is now, at the end of the row, and what choosing it would make it. Empty leaves either out.
      public var value: String
      public var next: String
      /// Whether it can be chosen. A row that can't is drawn dim.
      public var isOpen: Bool

      public init(_ text: String,
                  value: String = "",
                  next: String = "",
                  isOpen: Bool = true)
      {
        self.text = text
        self.value = value
        self.next = next
        self.isOpen = isOpen
      }
    }

    public var title: String
    public var subtitle: String
    public var rows: [Row]
    public var picked: Int
    /// A line under the rows about the picked one.
    public var note: String
    /// How far it has faded in, from 0 to 1.
    public var shown: Double

    public init(_ title: String,
                subtitle: String = "",
                rows: [Row],
                picked: Int = 0,
                note: String = "",
                shown: Double = 1)
    {
      self.title = title
      self.subtitle = subtitle
      self.rows = rows
      self.picked = picked
      self.note = note
      self.shown = shown
    }
  }

  /// Something the player can do or has just been given, shown as a key or an icon beside a few words.
  public struct Notice: Equatable
  {
    public var text: String
    /// The key that does it, or empty for none.
    public var key: String
    public var icon: Slot.Icon
    /// How far it has faded in, from 0 to 1.
    public var shown: Double

    public init(_ text: String,
                key: String = "",
                icon: Slot.Icon = .none,
                shown: Double = 1)
    {
      self.text = text
      self.key = key
      self.icon = icon
      self.shown = shown
    }
  }

  /// One of the game's controls, with the keys that do it and what it does.
  public struct Control: Equatable
  {
    public var keys: [String]
    public var action: String

    /// Keys are named as the status bar draws them: LMB, RMB, Mouse and Wheel for the mouse, and anything else as a
    /// key. The names of a controller's buttons, like PadSouth, draw as the icons printed on the one that is connected,
    /// with PadLS and PadRS for its sticks.
    public init(_ keys: String...,
                does action: String)
    {
      self.keys = keys
      self.action = action
    }
  }

  /// The game's controls, which the status bar shows in place of the editor's while the game plays in a window.
  public var controls: [Control] = []
  {
    didSet { changed = changed || controls != oldValue }
  }

  /// The player's bars, at the top left.
  public var meters: [Meter] = []
  {
    didSet { changed = changed || meters != oldValue }
  }

  /// What the player holds and carries, at the bottom left.
  public var slots: [Slot] = []
  {
    didSet { changed = changed || slots != oldValue }
  }

  /// The point in the world that a lock on dot sits over. Nil hides it.
  public var mark: Vec3?
  {
    didSet { changed = changed || mark != oldValue }
  }

  /// Small health bars, each hung over a point in the world, like an enemy's head.
  public var bars: [Bar] = []
  {
    didSet { changed = changed || bars != oldValue }
  }

  /// The wide bar along the bottom, with its name above it. Nil hides it.
  public var boss: Meter?
  {
    didSet { changed = changed || boss != oldValue }
  }

  /// A thin bar under the boss bar that fills from its middle outward, showing how near the boss is to breaking. Nil
  /// hides it.
  public var posture: Meter?
  {
    didSet { changed = changed || posture != oldValue }
  }

  /// How strongly the whole view is tinted by `flashColor` this frame, from 0 for none to 1, for a blow that lands.
  public var flash = 0.0
  {
    didSet { changed = changed || flash != oldValue }
  }

  public var flashColor: Vec3 = [0.8, 0.05, 0.02]
  {
    didSet { changed = changed || flashColor != oldValue }
  }

  /// The banner. Nil hides it.
  public var banner: Banner?
  {
    didSet { changed = changed || banner != oldValue }
  }

  /// A list to choose from, like the one where the player rests. Nil hides it.
  public var menu: Menu?
  {
    didSet { changed = changed || menu != oldValue }
  }

  /// What the player could do here, like picking up an item within reach. Nil hides it.
  public var prompt: Notice?
  {
    didSet { changed = changed || prompt != oldValue }
  }

  /// An item the player has just been given, shown over the prompt. Nil hides it.
  public var item: Notice?
  {
    didSet { changed = changed || item != oldValue }
  }

  /// A line under the player's bars.
  public var caption = ""
  {
    didSet { changed = changed || caption != oldValue }
  }

  /// The runes the player has banked, at the bottom right. Nil hides the count.
  public var runes: Int?
  {
    didSet { changed = changed || runes != oldValue }
  }

  /// The runes just won, shown over the count while it ticks up. 0 hides them.
  public var gained = 0
  {
    didSet { changed = changed || gained != oldValue }
  }

  /// How far the black bars of a cutscene have closed in from above and below, from 0 to 1.
  public var curtain = 0.0
  {
    didSet { changed = changed || curtain != oldValue }
  }

  /// How far the whole view has faded to black, from 0 to 1.
  public var dark = 0.0
  {
    didSet { changed = changed || dark != oldValue }
  }

  var changed = false

  init() {}

  func clear()
  {
    meters = []
    slots = []
    mark = nil
    bars = []
    menu = nil
    prompt = nil
    item = nil
    boss = nil
    posture = nil
    flash = 0
    banner = nil
    caption = ""
    runes = nil
    gained = 0
    curtain = 0
    dark = 0
    controls = []
    changed = false
  }

  /// What the next frame sends, or nil when nothing has changed since the last one.
  func take() -> [String: Any]?
  {
    guard changed else { return nil }

    changed = false
    func json(_ meter: Meter) -> [String: Any]
    {
      [
        "label": meter.label,
        "value": meter.value,
        "color": [
          meter.color.x,
          meter.color.y,
          meter.color.z,
        ],
        "trail": meter.trail,
        "length": meter.length,
        "note": meter.note,
      ]
    }

    var hud: [String: Any] = [
      "meters": meters.map(json),
      "caption": caption,
      "gained": gained,
      "curtain": curtain,
      "dark": dark,
      "controls": controls.map
      { control in
        [
          "keys": control.keys,
          "action": control.action,
        ]
      },
    ]
    hud["slots"] = slots.map
    { slot -> [String: Any] in
      var json: [String: Any] = [
        "place": slot.place.rawValue,
        "icon": slot.icon.rawValue,
        "lit": slot.isLit,
      ]
      json["count"] = slot.count
      return json
    }
    if let mark
    {
      hud["mark"] = [
        mark.x,
        mark.y,
        mark.z,
      ]
    }
    hud["bars"] = bars.map
    { bar in
      [
        bar.at.x,
        bar.at.y,
        bar.at.z,
        bar.value,
        bar.trail,
      ]
    }
    for (name, notice) in [
      ("prompt", prompt),
      ("item", item),
    ]
    {
      guard let notice else { continue }

      hud[name] = [
        "text": notice.text,
        "key": notice.key,
        "icon": notice.icon.rawValue,
        "shown": notice.shown,
      ]
    }
    if let menu
    {
      hud["menu"] = [
        "title": menu.title,
        "subtitle": menu.subtitle,
        "picked": menu.picked,
        "note": menu.note,
        "shown": menu.shown,
        "rows": menu.rows.map
        { row in
          [
            "text": row.text,
            "value": row.value,
            "next": row.next,
            "open": row.isOpen,
          ] as [String: Any]
        },
      ] as [String: Any]
    }
    hud["boss"] = boss.map(json)
    hud["posture"] = posture.map(json)
    if let runes { hud["runes"] = runes }
    if flash > 0
    {
      hud["flash"] = [
        flashColor.x,
        flashColor.y,
        flashColor.z,
        min(flash, 1),
      ]
    }
    if let banner
    {
      hud["banner"] = [
        "text": banner.text,
        "subtitle": banner.subtitle,
        "shown": banner.shown,
        "color": [
          banner.color.x,
          banner.color.y,
          banner.color.z,
        ],
      ]
    }

    return hud
  }
}

/// One frame of the game, with what the player did since the last one.
public struct Frame: Sendable
{
  /// How many times the game has stepped since play started.
  public let number: Int
  /// Game seconds since play started, leaving out the paused ones.
  public let time: Double
  /// Game seconds since the last frame.
  public let delta: Double
  /// How far the mouse moved since the last frame, in points, with x to the right and y down.
  public let mouse: SIMD2<Double>

  /// The controller that is connected, or nil when there is none. The keys and the mouse play along with it.
  public let pad: Pad?

  private let held: Set<String>
  private let pressed: Set<String>

  init(_ reply: [String: Any],
       delta: Double)
  {
    number = reply["frame"] as? Int ?? 0
    time = reply["time"] as? Double ?? 0
    self.delta = delta
    let moved = reply["mouse"] as? [Double] ?? []
    mouse = moved.count == 2 ? SIMD2(moved[0], moved[1]) : .zero
    pad = (reply["pad"] as? [String: Any]).map(Pad.init)
    held = Set(reply["held"] as? [String] ?? [])
    pressed = Set(reply["pressed"] as? [String] ?? [])
  }

  /// Whether the key is down now.
  public func isHeld(_ key: Key) -> Bool
  {
    held.contains(key.name)
  }

  /// Whether the key went down since the last frame, which counts a tap even when the key is already up again.
  public func wasPressed(_ key: Key) -> Bool
  {
    pressed.contains(key.name)
  }
}

/// A controller in the player's hands. Its buttons are read as keys, like `frame.wasPressed(.padSouth)`.
public struct Pad: Sendable
{
  /// Whose names its buttons go by.
  public enum Family: String, Sendable
  {
    case xbox
    case playstation
    case nintendo
  }

  public let family: Family
  /// The sticks, with x to the right and y up, each at most one long.
  public let left: SIMD2<Double>
  public let right: SIMD2<Double>

  init(_ reply: [String: Any])
  {
    func stick(_ name: String) -> SIMD2<Double>
    {
      let tilt = reply[name] as? [Double] ?? []
      return tilt.count == 2 ? SIMD2(tilt[0], tilt[1]) : .zero
    }
    family = (reply["family"] as? String).flatMap(Family.init) ?? .xbox
    left = stick("left")
    right = stick("right")
  }

  /// Returns what is printed on one of its buttons, for telling the player what to press.
  public func label(_ key: Key) -> String
  {
    let names: [Key: (xbox: String, playstation: String, nintendo: String)] = [
      .padSouth: ("A", "Cross", "B"),
      .padEast: ("B", "Circle", "A"),
      .padWest: ("X", "Square", "Y"),
      .padNorth: ("Y", "Triangle", "X"),
      .padL1: ("LB", "L1", "L"),
      .padR1: ("RB", "R1", "R"),
      .padL2: ("LT", "L2", "ZL"),
      .padR2: ("RT", "R2", "ZR"),
      .padL3: ("LS", "L3", "LS"),
      .padR3: ("RS", "R3", "RS"),
      .padMenu: ("Menu", "Options", "+"),
      .padOptions: ("View", "Create", "-"),
    ]
    guard let name = names[key] else { return key.name.replacingOccurrences(of: "Pad", with: "D-Pad ") }

    return switch family
    {
      case .xbox: name.xbox
      case .playstation: name.playstation
      case .nintendo: name.nintendo
    }
  }
}

/// A key or mouse button, by the name godot gives it.
public struct Key: Hashable, Sendable, ExpressibleByStringLiteral
{
  public let name: String

  public init(_ name: String)
  {
    self.name = name
  }

  public init(stringLiteral name: String)
  {
    self.name = name
  }

  public static let a = Key("A")
  public static let d = Key("D")
  public static let e = Key("E")
  public static let f = Key("F")
  public static let r = Key("R")
  public static let q = Key("Q")
  public static let s = Key("S")
  public static let w = Key("W")
  public static let space = Key("Space")
  public static let enter = Key("Enter")
  public static let tab = Key("Tab")
  public static let shift = Key("Shift")
  public static let control = Key("Ctrl")
  public static let option = Key("Alt")
  public static let up = Key("Up")
  public static let down = Key("Down")
  public static let left = Key("Left")
  public static let right = Key("Right")
  public static let leftMouse = Key("Mouse1")
  public static let rightMouse = Key("Mouse2")

  // The buttons of a controller go by where they sit, since every maker prints something else on them.
  public static let padSouth = Key("PadSouth")
  public static let padEast = Key("PadEast")
  public static let padWest = Key("PadWest")
  public static let padNorth = Key("PadNorth")
  public static let padL1 = Key("PadL1")
  public static let padR1 = Key("PadR1")
  public static let padL2 = Key("PadL2")
  public static let padR2 = Key("PadR2")
  public static let padL3 = Key("PadL3")
  public static let padR3 = Key("PadR3")
  public static let padUp = Key("PadUp")
  public static let padDown = Key("PadDown")
  public static let padLeft = Key("PadLeft")
  public static let padRight = Key("PadRight")
  public static let padMenu = Key("PadMenu")
  public static let padOptions = Key("PadOptions")
}
