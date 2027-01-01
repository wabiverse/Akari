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

/// Steps that run in order, which the declarative forms of the timeline, posing, the workspace and sculpting are made
/// of.
public struct Step
{
  let run: () -> Void

  public init(_ run: @escaping () -> Void)
  {
    self.run = run
  }
}

@resultBuilder
public enum StepBuilder
{
  public static func buildExpression(_ step: Step) -> [Step]
  {
    [step]
  }

  public static func buildExpression(_ steps: [Step]) -> [Step]
  {
    steps
  }

  public static func buildBlock(_ parts: [Step]...) -> [Step]
  {
    parts.flatMap(\.self)
  }

  public static func buildOptional(_ part: [Step]?) -> [Step]
  {
    part ?? []
  }

  public static func buildEither(first: [Step]) -> [Step]
  {
    first
  }

  public static func buildEither(second: [Step]) -> [Step]
  {
    second
  }

  public static func buildArray(_ parts: [[Step]]) -> [Step]
  {
    parts.flatMap(\.self)
  }
}

/// Reads a number from a reply, whether or not json gave it as a whole number.
func number(_ value: Any?) -> Double
{
  (value as? NSNumber)?.doubleValue ?? 0
}

public var timeline: Timeline
{
  Timeline.current
}

/// The timeline and the output properties' frame range and rate, and the playhead.
public final class Timeline
{
  public static let current = Timeline()

  private init() {}

  @discardableResult
  private func change(_ arguments: [String: Any] = [:]) -> [String: Any]
  {
    Connection.shared.call("timeline", arguments) as? [String: Any] ?? [:]
  }

  /// The first and last frame.
  public var frames: ClosedRange<Int>
  {
    get
    {
      let state = change()
      let start = Int(number(state["start"]))
      return start ... max(Int(number(state["end"])), start)
    }
    set
    {
      change([
        "start": newValue.lowerBound,
        "end": newValue.upperBound,
      ])
    }
  }

  /// Frames per second, where fractional rates such as 23.976 are kept exactly.
  public var fps: Double
  {
    get { number(change()["fps"]) }
    set { change(["fps": newValue]) }
  }

  /// How fast the viewport plays, from 0.01 to 16, where 1 is the stage's own rate.
  public var speed: Double
  {
    get { number(change()["speed"]) }
    set { change(["speed": newValue]) }
  }

  /// The playhead. Setting it waits until the viewport shows the new frame, so a key set right after lands on it.
  public var frame: Double
  {
    get { number(change()["frame"]) }
    set { change(["frame": newValue]) }
  }

  /// Plays from the playhead, or from a frame.
  public func play(from frame: Double? = nil)
  {
    var arguments: [String: Any] = ["play": true]
    if let frame { arguments["frame"] = frame }
    change(arguments)
  }

  public func pause()
  {
    change(["play": false])
  }
}

/// A named stretch inside a clip, such as the frames an attack can hit on.
public struct Moment: Sendable
{
  public var name: String
  public var start: Double
  public var end: Double
}

/// An animation a character can play.
public struct Clip: Sendable
{
  public var name: String
  public var path: String
  public var start: Double
  public var end: Double
  public var keys: Int
  public var seconds: Double
  public var moments: [Moment]
}

/// A usd skel character's rig and clips, found from any prim that belongs to the character.
public final class Rig
{
  public let prim: Prim

  /// This is nil when the prim isn't part of a usd skel character.
  public init?(_ prim: Prim)
  {
    guard (try? Kraken.call("animation", ["path": prim.path])) is [String: Any] else { return nil }

    self.prim = prim
  }

  private var info: [String: Any]
  {
    Connection.shared.call("animation", ["path": prim.path]) as? [String: Any] ?? [:]
  }

  /// The path of the character's skel root.
  public var root: String
  {
    info["root"] as? String ?? ""
  }

  /// The path of its skeleton.
  public var skeleton: String
  {
    info["skeleton"] as? String ?? ""
  }

  /// How many joints the skeleton has.
  public var jointCount: Int
  {
    Int(number(info["joints"]))
  }

  public var clips: [Clip]
  {
    (info["clips"] as? [[String: Any]] ?? []).map
    { clip in
      Clip(name: clip["name"] as? String ?? "",
           path: clip["path"] as? String ?? "",
           start: number(clip["start"]),
           end: number(clip["end"]),
           keys: Int(number(clip["keys"])),
           seconds: number(clip["seconds"]),
           moments: (clip["moments"] as? [[String: Any]] ?? []).map
           {
             Moment(name: $0["name"] as? String ?? "",
                    start: number($0["start"]),
                    end: number($0["end"]))
           })
    }
  }

  /// Previews a clip by its name or path, as clicking it in the animation tab does.
  public func play(_ clip: String)
  {
    Connection.shared.call("animation.play", [
      "path": prim.path,
      "clip": clip,
    ])
  }

  /// Where a joint is in the world on the current frame, in meters. Nil names the root joint.
  public func joint(_ name: String? = nil) -> Vec3?
  {
    prim.joint(name)
  }

  /// Fits a clip of another character to this one, the way the animation tab's retarget panel does, and returns the path
  /// of the new clip. A clip that already has the name is replaced.
  @discardableResult
  public func retarget(_ clip: String,
                       of source: Rig,
                       as name: String? = nil,
                       _ options: RetargetOptions = RetargetOptions()) -> String
  {
    var arguments = options.json
    arguments["path"] = root
    arguments["source"] = source.root
    arguments["clip"] = clip
    if let name { arguments["name"] = name }
    return Connection.shared.call("animation.retarget", arguments) as? String ?? ""
  }

  /// Plants the feet of a clip in place, the way the animation tab's foot planting panel does, and returns how far one
  /// loop of it goes in meters. That is the stride a gait has to be played at for its feet to stay put.
  @discardableResult
  public func plant(_ clip: String,
                    _ options: PlantOptions = PlantOptions()) -> Double
  {
    var arguments = options.json
    arguments["path"] = root
    arguments["clip"] = clip
    return number(Connection.shared.call("animation.plant", arguments))
  }

  /// Returns where a joint goes through a clip in meters, one place for each key and measured from the character.
  public func trace(_ joints: [String],
                    in clip: String) -> [[Vec3]]
  {
    let places = Connection.shared.call("animation.trace", [
      "path": root,
      "clip": clip,
      "joints": joints,
    ]) as? [[[Any]]] ?? []
    return places.map { $0.map { Vec3(number($0[0]), number($0[1]), number($0[2])) } }
  }

  /// Names stretches of a clip in seconds, such as when an attack can hit.
  public func mark(_ clip: String,
                   _ moments: [String: ClosedRange<Double>])
  {
    Connection.shared.call("animation.moments", [
      "path": root,
      "clip": clip,
      "moments": moments.mapValues { [$0.lowerBound, $0.upperBound] },
    ])
  }

  /// Starts posing the character, the same as pressing tab on it in the viewport.
  @discardableResult
  public func pose() -> Posing
  {
    let posing = Connection.shared.call("pose.start", ["path": prim.path]) as? [String: Any] ?? [:]
    return Posing(rig: self,
                  root: posing["root"] as? String ?? "",
                  joints: posing["joints"] as? [String] ?? [])
  }
}

/// How the feet of a clip are planted.
public struct PlantOptions: Sendable
{
  /// How far a standing foot may slide before it takes a step instead, in meters.
  public var drift = 0.05
  /// How high the steps are, where 1 is natural.
  public var lift = 1.0
  /// How much the body sinks and leans over its feet, where 1 is natural.
  public var weight = 1.0
  /// Holds both feet where they start and end, for a blow that only rocks the body.
  public var stays = false
  /// Plays around. A clip that comes back to its first pose in place is seen as a loop without this.
  public var loops = false

  public init(stays: Bool = false,
              loops: Bool = false)
  {
    self.stays = stays
    self.loops = loops
  }

  var json: [String: Any]
  {
    [
      "drift": drift,
      "lift": lift,
      "weight": weight,
      "stays": stays,
      "loops": loops,
    ]
  }
}

/// How a clip of one character is fitted to another.
public struct RetargetOptions: Sendable
{
  /// The arms that keep the held clip's pose.
  public enum Arms: String, Sendable
  {
    case none
    case left
    case right
    case both
  }

  /// The stretch of the clip to take, in seconds, or all of it.
  public var span: ClosedRange<Double>?
  /// How fast the clip runs, where 2 takes half as long.
  public var speed = 1.0
  /// Runs the clip from its end to its start.
  public var reversed = false
  /// Changes left and right over.
  public var mirrored = false
  /// Carries the character through the world on its root joint.
  public var travels = true
  /// How much of the way the clip really goes, where 0.5 rolls half as far.
  public var distance = 1.0
  /// The meters that the character is carried ahead on top of the clip's own way, or back below zero.
  public var push = 0.0
  /// How far the legs and the way they travel turn to the left, in degrees, while the chest keeps facing ahead.
  public var heading = 0.0
  /// How much of the clip's bob is kept, where 0.5 lets the hips rise and fall half as far.
  public var bob = 1.0
  /// How long the steps of a gait are, where 0.5 steps half as far. Shorter steps come quicker at the same speed.
  public var step = 1.0
  /// How far the body above the legs tips ahead on top of the clip's own lean, in degrees.
  public var lean = 0.0
  /// Slides something long in the right hand, like a staff, through it to stay out of the floor.
  public var slides = false
  /// Keeps something the right hand leans on, like a cane, where the held clip has it, but for the swing of the clip.
  public var plants = false
  /// How high a planted cane is lifted and stamped down again with the clip's own hand, in arms.
  public var stamps = 0.0
  /// Faces the body ahead and keeps it over its place however the clip turns and wanders, for captured motion.
  public var steadies = false
  /// Makes the end of the clip meet its start, for a stretch of a longer clip that plays in a loop.
  public var closes = false
  /// How firmly the weight stays where the first character carries it.
  public var balance = 1.0
  /// How hard the body keeps its turns while its hands and feet are brought into place.
  public var stiffness = 1.0
  /// A clip of this character that poses the joints the other one doesn't have, such as a sword in the hand.
  public var hold: String?
  public var arms = Arms.none
  /// Keeps the hands turned on the forearms the way they are in the held clip, for a sword that is only carried.
  public var wrists = false
  /// How much of each arm's own swing is kept, where 0 leaves the arm the way the held clip has it.
  public var swingLeft = 1.0
  public var swingRight = 1.0
  /// How far below level what the right hand carries points, in degrees. Zero leaves it as it is.
  public var droop = 0.0
  /// Keeps the left hand on what the right hand carries, as in the held clip.
  public var grips = false
  /// The seconds over which the clip leaves the held pose and comes back to it.
  public var easeIn = 0.0
  public var easeOut = 0.0
  /// Goes on from the end of the clip that already has the name, from where it left the body.
  public var continues = false
  /// The seconds over which a clip that goes on from another one leaves the pose that one ended in.
  public var blend = 0.0
  /// The named stretches of the new clip, in seconds.
  public var moments: [String: ClosedRange<Double>] = [:]

  public init() {}

  var json: [String: Any]
  {
    var o: [String: Any] = [
      "speed": speed,
      "reversed": reversed,
      "mirrored": mirrored,
      "travels": travels,
      "distance": distance,
      "push": push,
      "bob": bob,
      "step": step,
      "lean": lean,
      "slides": slides,
      "plants": plants,
      "stamps": stamps,
      "steadies": steadies,
      "closes": closes,
      "continues": continues,
      "blend": blend,
      "heading": heading,
      "balance": balance,
      "stiffness": stiffness,
      "arms": arms.rawValue,
      "wrists": wrists,
      "swingLeft": swingLeft,
      "swingRight": swingRight,
      "droop": droop,
      "grips": grips,
      "easeIn": easeIn,
      "easeOut": easeOut,
      "moments": moments.mapValues { [$0.lowerBound, $0.upperBound] },
    ]
    if let span
    {
      o["start"] = span.lowerBound
      o["end"] = span.upperBound
    }
    if let hold { o["hold"] = hold }
    return o
  }
}

public extension Prim
{
  /// The rig of the usd skel character this prim belongs to, or nil.
  var rig: Rig?
  {
    Rig(self)
  }
}

public extension Scene
{
  /// Places a model from the asset library the way dropping it in does: at the origin, standing on the ground, facing
  /// the front and selected. Names match ignoring spaces and case, so "AshenWayfarer" finds "Ashen Wayfarer".
  @discardableResult
  func place(_ asset: String) -> Prim
  {
    let path = Connection.shared.call("asset.place", ["name": asset]) as? String ?? ""
    guard let prim = scene[path] else { Connection.die("couldn't place \(asset)") }

    return prim
  }
}

/// Copies a model into My Assets in the asset library, with every texture and layer it uses. It stays there from then on,
/// whatever happens to the file it came from.
public func importAsset(_ file: String)
{
  _ = Connection.shared.call("asset.import", ["file": file])
}

/// A model from the asset library, placed and then moved under its parent.
public func Asset(_ name: String,
                  @SceneBuilder _ children: () -> [Node] = { [] }) -> Node
{
  Node("Asset \"\(name)\"",
       make: { parent in
         let prim = scene.place(name)
         if let parent { prim.parent = parent }
         return prim
       },
       children: children())
}

/// The values a pose keys on one joint. Rotations are in degrees about the joint's rest axes, x first, and translations
/// are in the parent joint's space in stage units. Ik blends the end joint of a two joint limb toward its goal, which
/// is in skeleton space, and pole turns the knee or elbow about the line to the goal, in degrees. Channels left nil
/// keep whatever they already have.
public struct Channels: Sendable
{
  public var rx: Double?
  public var ry: Double?
  public var rz: Double?
  public var tx: Double?
  public var ty: Double?
  public var tz: Double?
  /// How many times its rest size the bone is, which the bones under it share.
  public var size: Double?
  public var ik: Double?
  public var goal: Vec3?
  public var pole: Double?

  public init(rx: Double? = nil,
              ry: Double? = nil,
              rz: Double? = nil,
              tx: Double? = nil,
              ty: Double? = nil,
              tz: Double? = nil,
              size: Double? = nil,
              ik: Double? = nil,
              goal: Vec3? = nil,
              pole: Double? = nil)
  {
    self.rx = rx
    self.ry = ry
    self.rz = rz
    self.tx = tx
    self.ty = ty
    self.tz = tz
    self.size = size
    self.ik = ik
    self.goal = goal
    self.pole = pole
  }

  var json: [String: Double]
  {
    var o: [String: Double] = [:]
    o["rx"] = rx
    o["ry"] = ry
    o["rz"] = rz
    o["tx"] = tx
    o["ty"] = ty
    o["tz"] = tz
    o["size"] = size
    o["ik"] = ik
    o["goalX"] = goal?.x
    o["goalY"] = goal?.y
    o["goalZ"] = goal?.z
    o["pole"] = pole
    return o
  }
}

/// Channels by joint name, where a joint is named by its full path in the skeleton or by its last part. Joints that are
/// left out keep whatever they already have.
public struct Pose: Sendable, ExpressibleByDictionaryLiteral
{
  public var joints: [String: Channels]

  public init(_ joints: [String: Channels])
  {
    self.joints = joints
  }

  public init(dictionaryLiteral elements: (String, Channels)...)
  {
    joints = Dictionary(elements) { _, last in last }
  }

  public subscript(_ joint: String) -> Channels?
  {
    get { joints[joint] }
    set { joints[joint] = newValue }
  }

  var json: [String: [String: Double]]
  {
    joints.mapValues(\.json)
  }
}

/// A capsule from a bone to one below it that a blow can land on.
public struct HitShape: Sendable
{
  public var end: String
  public var radius: Double
  /// How far it runs on past the end bone.
  public var past: Double

  public init(to end: String,
              radius: Double,
              past: Double = 0)
  {
    self.end = end
    self.radius = radius
    self.past = past
  }
}

/// A bone to add, with the joint it hangs under and where it stands in the skeleton.
public struct Bone: Sendable
{
  public var name: String
  public var parent: String
  public var place: Vec3

  public init(_ name: String,
              under parent: String,
              at place: Vec3)
  {
    self.name = name
    self.parent = parent
    self.place = place
  }
}

/// How bones swing, as the sliders of the physics panel set it.
public struct Swing: Sendable
{
  public var damping: Double
  public var stiffness: Double
  /// How far the bones stay from the body.
  public var radius: Double
  /// How far a bone may turn from its pose, in degrees, where 0 is as far as it likes.
  public var limit: Double
  /// How much of the character's own moving and turning the bones follow.
  public var follow: Double
  public var turnFollow: Double
  /// How much of a deep lean the bones leave out, from 0 to 1, so a cape falls straight down from someone who bends over.
  public var hang: Double
  /// Whether strands that lie side by side are held to each other, as Hold Strands Together does in the physics panel.
  public var isHeldTogether: Bool

  public init(damping: Double = 0.1,
              stiffness: Double = 0.05,
              radius: Double = 0.03,
              limit: Double = 0,
              follow: Double = 0.8,
              turnFollow: Double = 0.8,
              hang: Double = 0,
              isHeldTogether: Bool = true)
  {
    self.damping = damping
    self.stiffness = stiffness
    self.radius = radius
    self.limit = limit
    self.follow = follow
    self.turnFollow = turnFollow
    self.hang = hang
    self.isHeldTogether = isHeldTogether
  }

  var numbers: [Double]
  {
    [
      damping,
      stiffness,
      radius,
      limit,
      follow,
      turnFollow,
    ]
  }
}

/// A character that is being posed. Each key is one undo step and one column of keys in the dope sheet.
public final class Posing
{
  public let rig: Rig
  /// The path of the character's skel root.
  public let root: String
  /// Every joint's name, root first.
  public let joints: [String]

  init(rig: Rig,
       root: String,
       joints: [String])
  {
    self.rig = rig
    self.root = root
    self.joints = joints
  }

  /// Picks bones as clicking them in the viewport does. None picks nothing.
  public func pick(_ joints: String...)
  {
    pick(joints)
  }

  public func pick(_ joints: [String])
  {
    Connection.shared.call("pose.pick", ["joints": joints])
  }

  /// What dragging in the viewport works on, as the header's Pose, Bones and Weights buttons pick it.
  public enum Work: String, CaseIterable, Sendable
  {
    case pose = "Pose"
    case bones = "Bones"
    case weights = "Weights"
  }

  public func work(on work: Work)
  {
    Connection.shared.call("rig", [
      "do": "work",
      "work": work.rawValue,
    ])
  }

  /// Binds meshes to the character's bones with automatic weights. A mesh outside the character moves in under it.
  /// With joints given, only those bones move them.
  public func bind(_ meshes: Prim...,
                   to joints: [String]? = nil)
  {
    var arguments: [String: Any] = [
      "do": "bind",
      "paths": meshes.map(\.path),
    ]
    if let joints { arguments["joints"] = joints }
    Connection.shared.call("rig", arguments)
  }

  /// Binds a mesh with each of its points following one bone alone, named in the order of the points. This is what
  /// painting full weights by hand comes to, for shapes whose parts move on their own.
  public func bind(_ mesh: Prim,
                   points bones: [String])
  {
    Connection.shared.call("rig", [
      "do": "bind",
      "paths": [mesh.path],
      "points": bones,
    ])
  }

  /// Binds meshes with the weights of one that is bound already, so trims and linings move with the cloth they sit on.
  public func bind(_ meshes: Prim...,
                   like bound: Prim)
  {
    Connection.shared.call("rig", [
      "do": "bind",
      "paths": meshes.map(\.path),
      "like": bound.path,
    ])
  }

  /// Lets a bound mesh follow the ones it lies on wherever it is close to them, so a cloak goes along with the arm under
  /// it. It follows them fully up to half of `reach` away and not at all past it. With joints given, only the parts under
  /// it that follow those count.
  public func lay(_ mesh: Prim,
                  over bodies: Prim...,
                  reach: Double,
                  following joints: [String]? = nil)
  {
    var arguments: [String: Any] = [
      "do": "bind",
      "paths": [mesh.path],
      "over": bodies.map(\.path),
      "reach": reach,
    ]
    if let joints { arguments["joints"] = joints }
    Connection.shared.call("rig", arguments)
  }

  /// Lets go of meshes, which stay where they are.
  public func unbind(_ meshes: Prim...)
  {
    Connection.shared.call("rig", [
      "do": "unbind",
      "paths": meshes.map(\.path),
    ])
  }

  /// Adds a joint under another one, at a place in the skeleton. With symmetric on, a left or right joint gets one on
  /// both sides.
  public func addBone(under joint: String,
                      at place: SIMD3<Double>,
                      symmetric: Bool = true)
  {
    Connection.shared.call("rig", [
      "do": "add",
      "joint": joint,
      "at": [
        place.x,
        place.y,
        place.z,
      ],
      "symmetric": symmetric,
    ])
  }

  /// Adds many named bones at once, as one undo step. Each hangs under a joint that is there or that came before it.
  public func addBones(_ bones: [Bone])
  {
    Connection.shared.call("rig", [
      "do": "add",
      "bones": bones.map
      { bone in
        [
          "name": bone.name,
          "under": bone.parent,
          "at": [
            bone.place.x,
            bone.place.y,
            bone.place.z,
          ],
        ] as [String: Any]
      },
      "symmetric": false,
    ])
  }

  /// Moves a joint to a place in the skeleton, with every other joint staying where it is.
  public func moveBone(_ joint: String,
                       to place: SIMD3<Double>,
                       symmetric: Bool = true)
  {
    Connection.shared.call("rig", [
      "do": "move",
      "joint": joint,
      "at": [
        place.x,
        place.y,
        place.z,
      ],
      "symmetric": symmetric,
    ])
  }

  /// Moves many joints at once, as one undo step, with every other joint staying where it is.
  public func moveBones(_ places: [String: SIMD3<Double>])
  {
    Connection.shared.call("rig", [
      "do": "move",
      "places": places.mapValues { [$0.x, $0.y, $0.z] },
      "symmetric": false,
    ])
  }

  public func renameBone(_ joint: String,
                         to name: String)
  {
    Connection.shared.call("rig", [
      "do": "rename",
      "joint": joint,
      "name": name,
    ])
  }

  /// Deletes bones. The bones above them take over their weights.
  public func deleteBones(_ joints: String...)
  {
    deleteBones(joints)
  }

  public func deleteBones(_ joints: [String])
  {
    Connection.shared.call("rig", [
      "do": "delete",
      "joints": joints,
    ])
  }

  /// Says what a bone does in a game. A socket is a bone that scripts can find, a shield keeps swinging cloth that far
  /// away, and a hit shape is a part of the body that can be struck. Lengths are in the skeleton's units. A shield that
  /// closes the gap keeps its bone and the one on the other side inside the cloth that hangs around both, as a robe does
  /// around two legs.
  public func use(_ joint: String,
                  socket: Bool = false,
                  shield: Double? = nil,
                  closesGap: Bool = false,
                  hit: HitShape? = nil)
  {
    var arguments: [String: Any] = [
      "do": "use",
      "joint": joint,
      "socket": socket,
      "closesGap": closesGap,
    ]
    arguments["shield"] = shield
    arguments["hitTo"] = hit?.end
    arguments["hitRadius"] = hit?.radius
    arguments["hitPast"] = hit?.past
    Connection.shared.call("rig", arguments)
  }

  /// Lets a game break the rig into pieces, each bone taking with it the points that follow it most. Turn it on once
  /// everything is bound.
  public func breaksApart(_ breaks: Bool = true)
  {
    Connection.shared.call("rig", [
      "do": "break",
      "breaks": breaks,
    ])
  }

  /// Swings bones and everything below them with physics. More than one hang side by side as one piece of cloth.
  public func swing(_ joints: [String],
                    named label: String,
                    _ swing: Swing = Swing())
  {
    Connection.shared.call("rig", [
      "do": "swing",
      "roots": joints,
      "label": label,
      "settings": swing.numbers,
      "hang": swing.hang,
      "together": swing.isHeldTogether,
    ])
  }

  /// Keys a pose at the playhead, or on a frame after moving the playhead there.
  @discardableResult
  public func key(_ pose: Pose,
                  on frame: Double? = nil) -> Self
  {
    if let frame
    {
      timeline.pause()
      timeline.frame = frame
    }
    Connection.shared.call("pose.key", ["joints": pose.json])
    return self
  }

  /// Keys a run of poses in one go, as one undo step, which is far quicker than one by one.
  @discardableResult
  public func key(_ poses: [(frame: Double, pose: Pose)]) -> Self
  {
    Connection.shared.call("pose.key", ["frames": poses.map
      {
        [
          "frame": $0.frame,
          "joints": $0.pose.json,
        ] as [String: Any]
      }])
    return self
  }

  /// Opens a clip to be shaped, the way Edit does in the posing panel, and returns its frames.
  @discardableResult
  public func open(_ clip: String) -> ClosedRange<Double>
  {
    let frames = Connection.shared.call("pose.open", ["clip": clip]) as? [String: Any] ?? [:]
    let start = number(frames["start"])
    return start ... max(number(frames["end"]), start)
  }

  /// Bakes the character's motion over a range of frames into a clip of its own and returns the path of it. With physics
  /// the clip keeps the swing of its hair and cloth.
  @discardableResult
  public func bake(_ name: String,
                   over frames: ClosedRange<Double>,
                   physics: Bool = true) -> String
  {
    Connection.shared.call("pose.bake", [
      "name": name,
      "start": frames.lowerBound,
      "end": frames.upperBound,
      "physics": physics,
    ]) as? String ?? ""
  }

  /// Saves the pose that a clip holds a given share of the way through it to the pose library, and keys it at the
  /// playhead with key. Returns the clip's frames.
  @discardableResult
  public func save(clip: String,
                   at share: Double = 0.5,
                   as name: String? = nil,
                   key: Bool = false) -> ClosedRange<Double>
  {
    var arguments: [String: Any] = [
      "clip": clip,
      "at": share,
      "key": key,
    ]
    if let name { arguments["name"] = name }
    let frames = Connection.shared.call("pose.clip", arguments) as? [String: Any] ?? [:]
    let start = number(frames["start"])
    return start ... max(number(frames["end"]), start)
  }

  /// Leans the picked bones from the pose before the playhead, at 0, to the pose after it, at 1, and keys the result.
  public func lean(_ amount: Double)
  {
    Connection.shared.call("pose.between", ["amount": amount])
  }

  /// Moves the between slider through the amounts over the given seconds, with the viewport following it, then keys
  /// where it stops.
  public func lean(through amounts: [Double],
                   over seconds: Double = 1.5)
  {
    Connection.shared.call("pose.between", [
      "amounts": amounts,
      "seconds": seconds,
    ])
  }

  /// Moves every key of the character on one frame to another, as dragging its pose key in the dope sheet does.
  public func move(key from: Double,
                   to: Double)
  {
    Connection.shared.call("pose.move", [
      "from": from,
      "to": to,
    ])
  }
}

/// A value on the world tab.
public enum WorldValue: String, CaseIterable, Sendable
{
  case sunHeight = "Sun Height"
  case sunAngle = "Sun Angle"
  case sunAzimuth = "Sun Azimuth"
  /// How far the moon is above the horizon at midnight, in degrees.
  case moonHeight = "Moon Height"
  /// How bright the moon and the sky it lights are. One is a full moon.
  case moonStrength = "Moon Strength"
  /// The temperature of the moon's light, in kelvin.
  case moonTemperature = "Moon Temperature"
  /// How much of the sky the clouds cover, from 0 to 1.
  case cloudCoverage = "Cloud Coverage"
  /// How high the clouds float, in kilometers.
  case cloudAltitude = "Cloud Altitude"
  /// How wide a cloud is, in kilometers.
  case cloudSize = "Cloud Size"
  /// How thick a cloud is to look through.
  case cloudDensity = "Cloud Density"
  /// How soft their edges are, from 0 to 1.
  case cloudSoftness = "Cloud Softness"
  /// How far the wind has torn them into streaks.
  case cloudTear = "Cloud Tear"
  /// How far the wind has carried them, in kilometers. Key it to move them.
  case cloudDrift = "Cloud Drift"
  /// How much of their shadow the clouds throw over the stage, from 0 to 1.
  case cloudShadows = "Cloud Shadows"
  /// How bright the higher cloud above them is where it shows through, from none at 0.
  case cloudGlow = "Cloud Glow"
  /// How much fine billow they have when seen up close, from the soft layer at 0 to ragged heaps at 1.
  case cloudDetail = "Cloud Detail"
  case density = "Density"
  case anisotropy = "Anisotropy"
  case maxDistance = "Max Distance"
}

public extension Scene
{
  var world: World
  {
    World.current
  }
}

/// The world tab's sun and fog values, which are set and keyed like any other property.
public final class World
{
  public static let current = World()

  private init() {}

  public subscript(_ value: WorldValue) -> Double
  {
    get
    {
      let values = Connection.shared.call("world") as? [String: Any] ?? [:]
      return number((values[value.rawValue] as? [String: Any])?["value"])
    }
    set
    {
      Connection.shared.call("world", [
        "name": value.rawValue,
        "value": newValue,
      ])
    }
  }

  /// Whether the sky has its layer of cloud.
  public var clouds: Bool
  {
    get
    {
      let values = Connection.shared.call("world") as? [String: Any] ?? [:]
      return values["Clouds"] as? Bool ?? false
    }
    set
    {
      Connection.shared.call("world", ["clouds": newValue])
    }
  }

  /// Keys a value at the playhead, or on a frame, setting it first when a number is given.
  public func key(_ value: WorldValue,
                  _ number: Double? = nil,
                  on frame: Double? = nil)
  {
    if let frame { timeline.frame = frame }
    var arguments: [String: Any] = [
      "name": value.rawValue,
      "key": true,
    ]
    if let number { arguments["value"] = number }
    Connection.shared.call("world", arguments)
  }

  /// Takes the key off a value at the playhead.
  public func unkey(_ value: WorldValue)
  {
    Connection.shared.call("world", [
      "name": value.rawValue,
      "key": false,
    ])
  }
}

public extension Scene
{
  /// Sets the frame range and rate, poses the character a rig belongs to when one is given, then runs the steps in
  /// order.
  func animate(_ rig: Rig? = nil,
               frames: ClosedRange<Int>? = nil,
               fps: Double? = nil,
               @StepBuilder _ steps: () -> [Step])
  {
    if let frames { timeline.frames = frames }
    if let fps { timeline.fps = fps }
    if let rig { rig.pose() }
    for step in steps()
    {
      step.run()
    }
  }
}

/// Keys a pose on a frame.
public func Keyframe(_ frame: Double,
                     _ pose: Pose) -> Step
{
  Step
  {
    timeline.pause()
    timeline.frame = frame
    Connection.shared.call("pose.key", ["joints": pose.json])
  }
}

/// Keys the pose that a clip holds a given share of the way through it on a frame, saving it to the pose library under
/// name.
public func KeyFromClip(_ frame: Double,
                        clip: String,
                        at share: Double = 0.5,
                        as name: String? = nil) -> Step
{
  Step
  {
    timeline.pause()
    timeline.frame = frame
    var arguments: [String: Any] = [
      "clip": clip,
      "at": share,
      "key": true,
    ]
    if let name { arguments["name"] = name }
    Connection.shared.call("pose.clip", arguments)
  }
}

/// Leans the joints on a frame from the pose before it, at 0, toward the pose after it, at 1, and keys the result.
public func Between(_ frame: Double,
                    _ joints: [String],
                    _ amount: Double) -> Step
{
  Step
  {
    timeline.pause()
    timeline.frame = frame
    Connection.shared.call("pose.pick", ["joints": joints])
    Connection.shared.call("pose.between", ["amount": amount])
  }
}

/// Moves a pose's keys from one frame to another.
public func Retime(_ from: Double,
                   to: Double) -> Step
{
  Step
  {
    Connection.shared.call("pose.move", [
      "from": from,
      "to": to,
    ])
  }
}

/// Keys a world value on a frame.
public func WorldKey(_ value: WorldValue,
                     _ number: Double,
                     on frame: Double) -> Step
{
  Step { scene.world.key(value, number, on: frame) }
}
