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

import Kraken

// The Ashen Wayfarer fights Edrath, the Hollow Vicar in SoulslikeGameShowcase.usda.
//
// WASD           move                     mouse          camera
// LMB            light attack             shift LMB      heavy attack, hold to charge
// RMB            guard                    F, shift RMB   parry
// RMB and LMB    shield bash              shift LMB after a block is a guard counter
// space          roll, backstep when standing, hold to sprint
// V              jump                     C              crouch
// Q              lock on                  alt            walk
// R              flask
// E              rest at the fire, go through the fog
// right, left    switch what the right or the left hand holds
// E LMB          two hand the sword       E RMB          two hand the shield
// X              put everything away or draw it again
//
// The fight measures in meters, seconds and degrees, and `meter` turns meters into the stage's units. The clips mark
// their akari:clip:<cue> windows and the script acts on those, so the timing lives with the animation.

/// How many stage units make a meter.
let meter = 1 / scene.metersPerUnit

let camera = game["/World/Camera"]

// MARK: - places

/// Where things stand on the way, in meters.
enum Place
{
  /// The foot of the fog in the castle's arch, which is the hall's door too.
  static let gate = Vec3(0, 8.46, -73.2)
  /// Where she starts to push through the fog and where that leaves her, from the gate. The camera needs its whole reach
  /// between her and the fog, or it ends up against her head.
  static let before = 1.07
  static let after = -4.5
  /// How far down the cave her eyes start to adjust to the light outside, and where they are done.
  static let dusk = 24.0 ... 42.0
  /// How deep in the cave everything outside comes in on her way out, well before any of it can be seen, and how deep it
  /// goes away again.
  static let deep = 76.0 ... 84.0

  /// Her spot in front of the gate or past it, on the line through its middle.
  static func line(_ along: Double) -> Vec3
  {
    (gate + Vec3(0, 0, along)) * meter
  }
}

// MARK: - tuning

/// Every number that the fight is balanced by, in meters, seconds, degrees and points.
enum Tuning
{
  static let health = 100.0
  static let rivalHealth = 520.0
  static let stamina = 100.0
  static let posture = 100.0
  static let flasks = 5

  static let flaskHeal = 60.0
  /// The share of a blow's damage that reaches her, and the seconds after one lands before another can.
  static let harm = 0.65
  static let mercy = 0.8

  /// The stamina that comes back each second, and the part of it that comes back behind a raised guard.
  static let staminaRegen = 60.0
  static let guardedRegen = 0.35
  /// A charged blow burns focus to land harder, and a riposte and each clean hit win some of it back.
  static let focus = 100.0
  static let chargedFocus = 20.0
  static let chargedBoost = 1.25
  static let riposteFocus = 25.0
  static let hitFocus = 4.0
  /// How much of the health that her guard let through slips out of reach each second.
  static let regainFade = 4.0
  /// The seconds after spending stamina before it starts coming back.
  static let winded = 0.35
  /// The seconds that a press waits for her to come free.
  static let buffer = 0.5
  /// The seconds she can stand free after a light attack and still go on to the next one in her string.
  static let stringGrace = 0.6
  static let sprintCost = 10.0

  /// How hard the wind blows on her cape deep in the cave and out in the court, and how far along the way from the
  /// cave's mouth it changes from one to the other.
  static let caveWind = 0.15
  static let courtWind = 1.5
  static let mouth = 22.0 ... 34.0

  static let walk = 1.4
  /// How fast she walks ahead and sideways, and how fast she runs sideways and backward.
  static let stroll = 1.15
  static let sidewalk = 0.85
  static let sidestep = 1.7
  static let backpedal = 2.4
  /// How fast she goes when she stays low, and how far one loop of that walk carries her.
  static let crouch = 1.9
  static let crouchStride = 1.32
  /// How far off she can lock on to someone, in meters.
  static let lockReach = 22.0
  static let jog = 4.6
  static let strafe = 4.2
  static let sprint = 7.0
  /// The speed that akari:game:speed gives a fighter on the stage. The paces are shares of it.
  static let baseSpeed = 5.0
  static let accel = 18.0
  /// How fast she leaves the ground in a jump, the seconds she springs before she does, and how little she can change
  /// her way through the air.
  static let jumpSpeed = 4.4
  static let jumpWait = 0.1
  static let airAccel = 5.0
  /// The seconds it takes her to go down into a crouch or to stand up out of one.
  static let crouching = 0.42
  /// The seconds that space is held before it sprints instead of rolling.
  static let sprintHold = 0.22

  /// The longest that a heavy attack is held back charging.
  static let chargeHold = 1.0
  /// How long after it goes up a guard takes a blow perfectly, and how long it must rest between two tries.
  static let perfectGuard = 0.38
  static let perfectRest = 0.1
  /// How long a parry turns blows aside, and how long nothing can touch her in a roll, from the moment they start.
  static let parry = 0.42
  static let dodge = 0.56
  /// How long a tap holds the guard up, so one that comes too early still blocks, and how long after a blow has landed a
  /// guard or a parry still takes it back.
  static let tap = 0.6
  static let late = 0.12
  /// The seconds before a blow falls that the blade glints, which is the time to answer it.
  static let glint = 0.4
  /// How far round from straight ahead a guard and a parry reach.
  static let guardArc = 100.0
  static let parryPosture = 40.0
  static let perfectPosture = 26.0
  /// How much faster the husks' posture gives way than Edrath's.
  static let huskPosture = 1.5
  /// The seconds her posture rests before it mends, and how fast it mends.
  static let postureRest = 2.5
  static let postureMend = 12.0
  /// How long Edrath's posture hangs by a thread once it is spent. A heavy blow, a parry or a perfect guard breaks it
  /// in that time, and nothing lighter will.
  static let postureHangs = 7.0

  static let riposteReach = 3.0
  /// How close she has to be to reach Edrath the same way, whose size keeps her further off.
  static let giantReach = 3.4
  static let riposteArc = 100.0
  /// How much bigger Edrath stands than he is modeled.
  static let giant = 1.95
  static let ring = 15.0
}

// MARK: - what she holds

/// Something a hand can hold, with the joint it hangs from and the place it goes when she puts it away.
struct Weapon: Equatable
{
  var name: String
  var joint: String
  var stow: String

  static let sword = Weapon(name: "Ashen Katana",
                            joint: "Weapon",
                            stow: "SwordHip")
  static let shield = Weapon(name: "Silver Grooved Shield",
                             joint: "Shield",
                             stow: "Away")
}

/// Which weapon both hands are on.
enum Grip
{
  case each
  case right
  case left
}

/// The set of clips she moves with, named the way the clips end.
enum Hold: String
{
  case both = ""
  case blade = "Blade"
  case twoHanded = "Two"
  case shield = "Shield"
  case wall = "Wall"
  case bare = "Bare"
  /// Edrath at his full height, with all four arms open.
  case risen = "Risen"

  var hasSword: Bool
  {
    self == .both
      || self == .blade
      || self == .twoHanded
  }

  /// How many light attacks follow on from each other.
  var lights: Int
  {
    self == .wall || self == .shield ? 3 : 4
  }

  /// How hard a blow hurts and how much it shakes a guard, relative to the sword in one hand.
  var power: (damage: Double, posture: Double)
  {
    switch self
    {
      case .both,
           .blade: (1, 1)
      case .twoHanded: (1.3, 1.35)
      case .wall: (0.9, 1.7)
      case .shield,
           .bare: (0.5, 0.75)
      case .risen: (1.1, 1.1)
    }
  }

  /// The part of a blocked blow that still gets through, and the stamina that each point of it costs.
  var block: (leaks: Double, cost: Double)
  {
    switch self
    {
      case .both,
           .shield: (0.22, 1.5)
      case .wall: (0.08, 1)
      case .twoHanded: (0.42, 1.9)
      case .blade: (0.5, 2.2)
      case .bare,
           .risen: (0.75, 3)
    }
  }
}

// MARK: - attacks

/// One of Edrath's own attacks, named the way its clip is.
enum Rite: String
{
  /// The crook of the cane dragged low through everything in front of him.
  case sweep
  /// Back the other way, at the height of a head.
  case back
  /// The cane raised, held there and brought down through the floor.
  case fell
  /// The foot of the cane driven straight out.
  case jab
  /// The claws of his free hand, raked across.
  case rake
  /// The back of that hand, for whoever is under the cane.
  case cuff
  /// A rush with the cane trailing behind him, torn up out of the floor at the end.
  case drag
  /// He draws himself up and puts his whole weight on the cane as it comes down.
  case slam
  /// All the way round with the cane at the end of his arm.
  case whirl
  /// Up off the floor and down on her.
  case leap
  /// The cane struck three times on the floor, each with a ring that runs out from it.
  case litany

  /// How far off in meters it can be started and still reach.
  var reach: Double
  {
    switch self
    {
      case .cuff: 2
      case .rake: 2.8
      case .slam: 3.9
      case .back: 4.2
      case .sweep: 4.6
      case .fell: 5
      case .drag: 4.7
      case .jab,
           .whirl: 5.6
      case .leap: 9.4
      case .litany: 11
    }
  }

  /// Its damage, how much it breaks her guard, and how hard it lands from 0 to 1.
  var weight: (damage: Double, posture: Double, strength: Double)
  {
    switch self
    {
      case .sweep: (20, 18, 0.62)
      case .back: (19, 18, 0.62)
      case .fell: (32, 30, 0.9)
      case .jab: (22, 16, 0.55)
      case .rake: (18, 14, 0.5)
      case .cuff: (11, 10, 0.35)
      case .drag: (27, 24, 0.8)
      case .slam: (46, 40, 1)
      case .whirl: (24, 22, 0.75)
      case .leap: (40, 36, 1)
      case .litany: (24, 20, 0.7)
    }
  }

  /// How far off in meters she must stand for the swing not to pass over her. He gives ground as he winds up when she is
  /// closer.
  var room: Double
  {
    switch self
    {
      case .cuff,
           .slam,
           .litany,
           .leap: 0
      case .rake: 2.4
      case .sweep,
           .back,
           .jab,
           .fell,
           .drag,
           .whirl: 3
    }
  }

  /// Whether nothing but a roll or a perfect guard stops it, which a red light warns of.
  var isPerilous: Bool
  {
    self == .slam
      || self == .leap
      || self == .litany
  }

  /// How far round where it lands the floor throws her off, in meters, or nil when only the blow itself hurts.
  var blast: Double?
  {
    switch self
    {
      case .fell: 1.9
      case .slam: 3.2
      case .leap: 3
      default: nil
    }
  }
}

/// An attack, played by the clip of its name for what she holds.
enum Strike: Equatable
{
  case rite(Rite)
  case light(Int)
  case heavy
  case charged
  case heavy2
  case running
  case rolling
  case counter
  case bash
  case riposte

  var clip: String
  {
    switch self
    {
      case let .rite(rite): rite.rawValue
      case let .light(n): "light\(n)"
      case .heavy: "heavy"
      case .charged: "heavyCharged"
      case .heavy2: "heavy2"
      case .running: "runAttack"
      case .rolling: "rollAttack"
      case .counter: "guardCounter"
      case .bash: "bash"
      case .riposte: "riposte"
    }
  }

  /// Its damage, how much it breaks the other's posture, what it costs in stamina, and how hard it lands from 0 to 1.
  var weight: (damage: Double, posture: Double, cost: Double, strength: Double)
  {
    switch self
    {
      case let .rite(rite): (rite.weight.damage, rite.weight.posture, 0, rite.weight.strength)
      case .light(4): (13, 13, 14, 0.45)
      case .light: (10, 9, 12, 0.32)
      case .heavy: (20, 22, 24, 0.65)
      case .charged: (30, 40, 8, 0.9)
      case .heavy2: (22, 24, 22, 0.65)
      case .running: (14, 14, 16, 0.45)
      case .rolling: (11, 10, 12, 0.35)
      case .counter: (21, 36, 18, 0.75)
      case .bash: (4, 20, 14, 0.4)
      case .riposte: (42, 0, 0, 1)
    }
  }

  var isHeavy: Bool
  {
    weight.strength > 0.6
  }

  /// How much faster she winds up than her clip does, so a blow answers the button at once and still lands with all of
  /// its weight.
  var haste: Double
  {
    switch self
    {
      case .rite,
           .riposte,
           .charged: 1
      case .running: 1.15
      case .heavy: 1.25
      case .light(3),
           .heavy2: 1.6
      default: 1.35
    }
  }

  /// How far off in meters it can be started and still reach.
  var reach: Double
  {
    switch self
    {
      case let .rite(rite): rite.reach
      case .running: 3.6
      default: 2.8
    }
  }

  var isPerilous: Bool
  {
    if case let .rite(rite) = self { return rite.isPerilous }
    return false
  }
}

/// A blow on its way to someone.
struct Blow
{
  var damage: Double
  var posture: Double
  var strength: Double
  var isHeavy: Bool
  /// Whether it throws her off her feet.
  var launches: Bool
  /// Whether it can't be parried, and breaks any guard that isn't perfect.
  var isPerilous = false
  var from: Fighter
}

enum Outcome
{
  case missed
  case parried
  case blocked
  case hit
}

/// The windows that the clips mark.
enum Cue: String, CaseIterable
{
  case hit
  case rip
  case land
  case chain
  case cancel
  case charge
  case invulnerable
  case parry
  case counter
  case open
}

/// When a clip's cue starts and ends, read once from the stage.
enum Windows
{
  private static var known: [String: (Double, Double)?] = [:]

  static func of(_ clip: String,
                 _ cue: String,
                 in rig: String) -> (from: Double, to: Double)?
  {
    let key = rig + clip + ":" + cue
    if let window = known[key] { return window.map { ($0.0, $0.1) } }

    var window: (Double, Double)?
    if case let .numbers(span)? = scene[rig + clip]?["akari:clip:" + cue], span.count == 2
    {
      window = (span[0], span[1])
    }
    known[key] = .some(window)
    return window.map { ($0.0, $0.1) }
  }
}

// MARK: - geometry

/// Turns `v` the way xformOp:rotateXYZ turns a prim, in degrees.
func turned(_ v: Vec3,
            by degrees: Vec3) -> Vec3
{
  let r = degrees * .pi / 180
  var p = Vec3(v.x, v.y * cos(r.x) - v.z * sin(r.x), v.y * sin(r.x) + v.z * cos(r.x))
  p = Vec3(p.x * cos(r.y) + p.z * sin(r.y), p.y, p.z * cos(r.y) - p.x * sin(r.y))
  return Vec3(p.x * cos(r.z) - p.y * sin(r.z), p.x * sin(r.z) + p.y * cos(r.z), p.z)
}

/// Returns the turn about +y in degrees that points +z along `direction`.
func yaw(toward direction: Vec3) -> Double
{
  atan2(direction.x, direction.z) * 180 / .pi
}

/// Returns the way an entity faces, read from where its rotation points +z.
func yaw(of entity: Entity) -> Double
{
  yaw(toward: turned(Vec3(0, 0, 1),
                     by: entity.rotation))
}

/// Returns the rotation that points +z along `direction`.
func aimed(along direction: Vec3) -> Vec3
{
  let d = direction.normalized
  return Vec3(-asin(clamp(d.y, -1, 1)) * 180 / .pi, atan2(d.x, d.z) * 180 / .pi, 0)
}

/// Returns the level direction that a turn about +y faces.
func ahead(_ yaw: Double) -> Vec3
{
  let r = yaw * .pi / 180
  return Vec3(sin(r), 0, cos(r))
}

/// Returns the vector with its height left out.
func level(_ v: Vec3) -> Vec3
{
  Vec3(v.x, 0, v.z)
}

/// Returns a point `height` meters above `v`.
func raised(_ v: Vec3,
            _ height: Double) -> Vec3
{
  v + Vec3(0, height * meter, 0)
}

/// Returns the turn in degrees from one way to another, the short way round.
func angle(from: Double,
           to: Double) -> Double
{
  let turn = (to - from).truncatingRemainder(dividingBy: 360)
  if turn > 180 { return turn - 360 }
  if turn < -180 { return turn + 360 }
  return turn
}

func mix(_ a: Vec3,
         _ b: Vec3,
         _ t: Double) -> Vec3
{
  a + (b - a) * t
}

func clamp(_ x: Double,
           _ low: Double,
           _ high: Double) -> Double
{
  min(max(x, low), high)
}

/// Returns whether something with this chance happens.
func chance(_ odds: Double) -> Bool
{
  Double.random(in: 0 ..< 1) < odds
}

/// Returns one of `options`, each as likely as its weight.
func pick<Option>(_ options: [(option: Option, weight: Double)]) -> Option?
{
  var left = Double.random(in: 0 ..< 1) * options.reduce(0) { $0 + max($1.weight, 0) }
  for (option, weight) in options where weight > 0
  {
    left -= weight
    if left <= 0 { return option }
  }
  return nil
}

/// A straight length of a weapon in the world, and how thick it strikes in meters.
struct Edge
{
  var base: Vec3
  var tip: Vec3
  var radius = 0.05

  func point(_ t: Double) -> Vec3
  {
    mix(base, tip, t)
  }
}

/// The part of a body between two of its joints, which is where a blow can land on it.
struct Limb
{
  var from: Vec3
  var to: Vec3
  var radius: Double

  /// Every stretch of a body that its rig may have a hitbox for.
  static let all = [
    ("Hips", "Chest"),
    ("Chest", "Neck"),
    ("Neck", "Head"),
    ("UpperArmL", "ForearmL"),
    ("UpperArmR", "ForearmR"),
    ("ForearmL", "HandL"),
    ("ForearmR", "HandR"),
    ("ThighL", "CalfL"),
    ("ThighR", "CalfR"),
    ("CalfL", "FootL"),
    ("CalfR", "FootR"),
  ]

  /// Returns how far apart the middles of this and `edge` pass, and where on each they come closest.
  func nearest(to edge: Edge) -> (gap: Double, on: Vec3, edge: Vec3)
  {
    let u = to - from
    let v = edge.tip - edge.base
    let w = from - edge.base
    let uu = max(u.dot(u), 1e-12)
    let vv = max(v.dot(v), 1e-12)
    let uv = u.dot(v)
    let uw = u.dot(w)
    let vw = v.dot(w)
    let slant = uu * vv - uv * uv
    var a = slant > 1e-9 * uu * vv ? clamp((uv * vw - uw * vv) / slant, 0, 1) : 0
    let b = clamp((uv * a + vw) / vv, 0, 1)
    a = clamp((uv * b - uw) / uu, 0, 1)
    let on = mix(from, to, a)
    let other = edge.point(b)
    return ((on - other).length, on, other)
  }
}

/// The hitboxes of a body, which the rig keeps with its skeleton and which move with its joints. The capsule that the
/// stage gives a fighter only keeps it out of walls and out of others.
struct Shape
{
  private struct Part
  {
    var from: String
    var to: String
    /// How far it runs on past the second joint, and how wide it is, in stage units.
    var past: Double
    var radius: Double
  }

  private let parts: [Part]

  /// Reads the hitboxes of the rig at `path`.
  init(rig path: String)
  {
    let size = scene[path]?["xformOp:scale"].vector?.x ?? 1
    let skeleton = scene[path + "/Skeleton"]
    parts = Limb.all.compactMap
    { from, to in
      guard case let .numbers(box)? = skeleton?["akari:game:hitbox:\(from):\(to)"], box.count == 2 else { return nil }

      return Part(from: from,
                  to: to,
                  past: box[0] * size,
                  radius: box[1] * size)
    }
  }

  /// Returns the hitboxes where the body holds them this frame, leaving out those that reach to a joint in `without`.
  func limbs(of entity: Entity) -> [Limb]
  {
    parts.compactMap
    { part in
      guard let from = entity.socket(part.from), let to = entity.socket(part.to) else { return nil }

      return Limb(from: from,
                  to: to + (to - from).normalized * part.past,
                  radius: part.radius)
    }
  }

  /// Returns where an edge that swung from `was` to `now` this frame first touches one of `limbs`, on its skin. The
  /// swing is followed round its arc in small steps, so nothing is missed on a slow frame.
  static func struck(_ limbs: [Limb],
                     from was: Edge?,
                     to now: Edge) -> Vec3?
  {
    let was = was ?? now
    let far = max((now.tip - was.tip).length, (now.base - was.base).length)
    let steps = Int(clamp((far / (0.1 * meter)).rounded(.up), 1, 40))
    let old = was.tip - was.base
    let new = now.tip - now.base
    for step in 1 ... steps
    {
      let t = Double(step) / Double(steps)
      let base = mix(was.base, now.base, t)
      let way = mix(old.normalized, new.normalized, t).normalized
      let edge = Edge(base: base,
                      tip: base + way * (old.length + (new.length - old.length) * t),
                      radius: now.radius)
      var best: (depth: Double, at: Vec3)?
      for limb in limbs
      {
        let near = limb.nearest(to: edge)
        let depth = limb.radius + edge.radius * meter - near.gap
        guard depth > 0, depth > best?.depth ?? 0 else { continue }

        best = (depth, near.on + (near.edge - near.on).normalized * min(limb.radius, near.gap))
      }
      if let best { return best.at }
    }
    return nil
  }
}

/// The cues that a rig's clip is in this frame, and the ones that just began.
struct Cues
{
  private var on: Set<Cue> = []
  private var rose: Set<Cue> = []

  mutating func read(_ entity: Entity)
  {
    let now = Set(Cue.allCases.filter { entity.isIn($0.rawValue) })
    rose = now.subtracting(on)
    on = now
  }

  func isIn(_ cue: Cue) -> Bool
  {
    on.contains(cue)
  }

  func began(_ cue: Cue) -> Bool
  {
    rose.contains(cue)
  }

  mutating func reset()
  {
    on = []
    rose = []
  }
}

// MARK: - what is heard

/// The sounds of the fight. Each has a few takes, and none is heard twice in a row.
enum Noise
{
  case swing(isHeavy: Bool)
  case clash
  case block
  case parry
  case hit(isHeavy: Bool)
  case shatter
  case slam
  case step(isHeavy: Bool)
  case roll
  case flask
  case bell
  case fog

  private static var last: [String: Int] = [:]

  private var takes: (name: String, count: Int)
  {
    switch self
    {
      case let .swing(isHeavy): isHeavy ? ("SwingHeavy", 3) : ("Swing", 4)
      case .clash: ("Clash", 5)
      case .block: ("Block", 4)
      case .parry: ("Parry", 3)
      case let .hit(isHeavy): isHeavy ? ("HitHeavy", 3) : ("Hit", 4)
      case .shatter: ("Shatter", 2)
      case .slam: ("Slam", 3)
      case let .step(isHeavy): isHeavy ? ("StepHeavy", 4) : ("Step", 6)
      case .roll: ("Roll", 2)
      case .flask: ("Flask", 1)
      case .bell: ("Bell", 1)
      case .fog: ("FogGate", 1)
    }
  }

  /// Plays it at a point, or everywhere without one.
  func play(at point: Vec3? = nil,
            volume: Double = 1,
            pitch: Double = 1)
  {
    let (name, count) = takes
    var take = 1
    if count > 1
    {
      take = Int.random(in: 1 ..< count)
      if take >= Self.last[name] ?? count { take += 1 }
      Self.last[name] = take
    }
    game.sound(count > 1 ? "\(name)\(take).wav" : "\(name).wav",
               at: point,
               volume: volume,
               pitch: pitch * Double.random(in: 0.95 ... 1.05))
  }
}

/// What plays under the game. The boss's music is one long piece, and each part of the fight has its own stretch of it.
enum Score: Equatable
{
  /// Air in the cave and out on the bridge.
  case cave
  case night
  /// The hush behind the fog, which waits for her to walk up the hall.
  case hush
  /// The swell that lands as the boss turns to her.
  case swell
  /// The drive that runs into the full beat, and the beat itself on every try after the first.
  case fight
  case again
  /// The breakdown as the boss changes, and the climax for as long as the rest of the fight takes.
  case breakdown
  case climax
  case ending

  /// The piece in the library's Sounds folder. It opens with its own last ten seconds, so its quiet end runs into its
  /// quiet start and the hush can go round. The beat comes in at 29.84 and again at 114.05.
  private static let theme = "BossFight.mp3"

  /// The loud parts of the piece are turned down the most, so the blows are heard over all of it. Both loops are a
  /// whole number of bars long, so the beat never trips where they close.
  func play()
  {
    switch self
    {
      case .cave: game.music("Wind.wav",
                             loop: 0 ... 16,
                             volume: 0.5,
                             fade: 4)
      case .night: game.music("Wind.wav",
                              loop: 0 ... 16,
                              volume: 1,
                              fade: 4)
      case .hush: game.music(Self.theme,
                             from: 2.112,
                             loop: 2.112 ... 21.51,
                             volume: 0.44,
                             fade: 2)
      case .swell: game.music(Self.theme,
                              from: 22.9,
                              volume: 0.43,
                              fade: 0.8)
      case .fight: game.music(Self.theme,
                              from: 27.7,
                              loop: 32.5095 ... 116.72,
                              volume: 0.37,
                              fade: 1.2)
      case .again: game.music(Self.theme,
                              from: 29.4,
                              loop: 32.5095 ... 116.72,
                              volume: 0.37,
                              fade: 0.4)
      case .breakdown: game.music(Self.theme,
                                  from: 107.65,
                                  volume: 0.62,
                                  fade: 0.8)
      case .climax: game.music(Self.theme,
                               from: 29.84,
                               loop: 32.505 ... 66.1892,
                               volume: 0.47,
                               fade: 0.25)
      case .ending: game.music(Self.theme,
                               from: 147,
                               volume: 0.41,
                               fade: 1.5)
    }
  }
}

// MARK: - sparks and fire

/// A shower of hair thin sparks thrown by one blow, which waits dark until the next blow.
final class Burst: Behavior
{
  static let name = "Burst"

  /// Every kind is a shape of its own, so what happened is read at a glance.
  enum Kind: String
  {
    /// Dull chips that fall off a guard.
    case block
    /// One clean ring behind a bright star, for a blow turned aside at the right moment.
    case parry
    /// A red cut, for a blow that got through.
    case hit
    /// A longer one, for a blow that fells or staggers.
    case heavy
    /// A sun of even rays, for a guard or a posture that breaks.
    case shatter
    /// A star that beats twice over someone whose posture is spent.
    case opening
    /// The light that runs along a blade just before it falls.
    case glint
    /// Chips thrown low all round by something heavy on the floor.
    case slam
    /// A few embers that lift and go out.
    case embers

    /// The clip that shows it. Cuts lean either way, so blows in a row don't look alike.
    var clip: String
    {
      self == .hit && Bool.random() ? "hitBack" : rawValue
    }
  }

  let entity: Entity
  /// When it was last thrown, so the one that has rested longest goes next.
  private(set) var thrown = -1.0

  init(_ entity: Entity)
  {
    self.entity = entity
    fight.bursts.append(self)
  }

  func start()
  {
    entity.play("dark", fade: 0)
  }

  func update(_: Frame) {}

  func throwOut(_ kind: Kind,
                at point: Vec3,
                now: Double)
  {
    thrown = now

    // It stands on the near side of whatever was struck, so no robe or shield hides it.
    let near = (camera.position - point).normalized * 0.45 * meter
    entity.place(at: point + near,
                 rotation: Vec3(0, yaw(toward: level(camera.position - point)), 0))
    entity.play(kind.clip, fade: 0)
  }
}

/// Golden motes that lift out of the dead like fireflies, wander for a moment and pour into her.
final class Wisp: Behavior
{
  static let name = "Wisp"

  let entity: Entity
  /// What it carries, which is nothing while it waits for the next one to die.
  private(set) var runes = 0
  private var age = 0.0
  private var from = Vec3.zero
  private var drift = Vec3.zero
  private var flight = 0.6
  /// How far to the side its way to her bends, in meters.
  private var bend = 0.0
  private var last = Vec3.zero
  /// The way its head points, which follows where it goes.
  private var course = Vec3(0, 1, 0)
  private var isStreaming = false

  init(_ entity: Entity)
  {
    self.entity = entity
    fight.wisps.append(self)
  }

  func start()
  {
    entity.play("dark", fade: 0)
  }

  /// Rises from `point` after `delay` seconds with its share of the runes.
  func release(_ runes: Int,
               from point: Vec3,
               delay: Double)
  {
    self.runes = runes
    from = point
    age = -delay
    flight = Double.random(in: 0.55 ... 0.8)
    drift = ahead(Double.random(in: 0 ... 360)) * Double.random(in: 0.1 ... 0.45)
      + Vec3(0, Double.random(in: 0.6 ... 1.3), 0)
    bend = Double.random(in: 0.25 ... 0.6) * (Bool.random() ? 1 : -1)
    course = Vec3(0, 1, 0)
    last = point
    isStreaming = false
    entity.position = raised(point, -40)
  }

  /// Puts it out and hands back what it was carrying.
  func spend() -> Int
  {
    defer { runes = 0 }
    if runes > 0
    {
      entity.play("dark", fade: 0)
      entity.position = raised(from, -40)
    }
    return runes
  }

  func update(_ frame: Frame)
  {
    guard runes > 0 else { return }

    let was = age
    age += min(frame.delta, 0.1)
    guard age >= 0 else { return }

    if was < 0
    {
      entity.play("hang",
                  fade: 0.7,
                  loop: true)
    }

    // It drifts up out of the body and slows, then leaves faster and faster for her heart on a wide bend.
    let rise = 1 - exp(-2.4 * age)
    let sway = Vec3(sin(age * 1.7 + flight * 40), 0, cos(age * 1.3 + flight * 40)) * 0.06
    let hung = from + (drift * rise + sway) * meter
    let heart = raised(hero.position, 1.1)
    let gone = max(age - 1.05, 0) / flight
    guard gone < 1
    else
    {
      fight.gather(self)
      return
    }

    if gone > 0, !isStreaming
    {
      isStreaming = true
      entity.play("stream",
                  fade: 0.25,
                  loop: true)
    }

    let way = level(heart - hung)
    let side = Vec3(way.z, 0, -way.x).normalized
    let at = mix(hung, heart, gone * gone * gone) + side * bend * sin(gone * gone * .pi) * meter

    // The head turns into its course a little late, so the swarm swings through the bend behind it.
    let step = at - last
    last = at
    if step.length > 1e-5 { course = mix(course, step.normalized, 1 - exp(-12 * frame.delta)).normalized }
    entity.place(at: at,
                 rotation: Vec3(-asin(min(max(course.y, -1), 1)) * 180 / .pi,
                                atan2(course.x, course.z) * 180 / .pi,
                                0))
  }
}

/// A fire that burns where the scene puts it.
final class Flame: Behavior
{
  static let name = "Flame"

  let entity: Entity
  /// The flame and its light, without the iron that holds them. The iron is part of the still world, which is built
  /// again whenever a piece of it comes or goes.
  private let fire: Entity
  /// How far off it still burns. The fires along the bridge are seen from its other end.
  private let reach: Double
  private var home = Vec3.zero

  init(_ entity: Entity)
  {
    self.entity = entity
    fire = game[entity.path + "/Fire"]
    reach = entity.path.contains("/Outside/") || entity.path.contains("/Rest/") ? 90 : 18
  }

  func start()
  {
    home = entity.position
    entity.play("flame",
                fade: 0,
                loop: true)
  }

  func update(_: Frame)
  {
    // A torch past the next bend would still light and shadow everything through the rock. The way back out is longer
    // than the way in, so pacing on the edge never makes it blink.
    let away = (hero.entity.position - home).length / meter
    fire.isVisible = away < (fire.isVisible ? reach + 3 : reach)
  }
}

/// A crate, a barrel or an urn, which falls apart when something runs, rolls or swings into it.
final class Wreck: Behavior
{
  static let name = "Wreck"

  private enum Kind: String, CaseIterable
  {
    case crate = "Crate"
    case barrel = "Barrel"
    case urn = "Urn"

    /// How tall it stands and how far it reaches out from its middle, in meters.
    var size: (tall: Double, wide: Double)
    {
      switch self
      {
        case .crate: (0.72, 0.42)
        case .barrel: (0.92, 0.34)
        case .urn: (0.58, 0.23)
      }
    }
  }

  let entity: Entity
  private let kind: Kind
  private(set) var isBroken = false
  /// The runes someone left in it, in every third urn.
  private let runes: Int

  init(_ entity: Entity)
  {
    self.entity = entity
    let name = entity.path.split(separator: "/").last.map(String.init) ?? ""
    kind = Kind.allCases.first { name.hasPrefix($0.rawValue) } ?? .crate
    let number = Int(name.drop { !$0.isNumber }) ?? 0
    runes = kind == .urn && number % 3 == 0 ? 35 : 0
    fight.wrecks.append(self)
  }

  func update(_: Frame) {}

  /// What a blade has to pass through to break it.
  var limb: Limb
  {
    Limb(from: raised(entity.position, kind.size.wide * 0.8),
         to: raised(entity.position, kind.size.tall - kind.size.wide * 0.5),
         radius: kind.size.wide)
  }

  /// Whether someone standing at `place` is up against it.
  func isTouched(from place: Vec3) -> Bool
  {
    let high = (place.y - entity.position.y) / meter
    return level(place - entity.position).length / meter < kind.size.wide + 0.55
      && high > -1.6
      && high < kind.size.tall
  }

  /// Whether it stands on `other`.
  func rests(on other: Wreck) -> Bool
  {
    entity.position.y > other.entity.position.y + 0.3 * meter
      && level(entity.position - other.entity.position).length / meter < 0.9
  }

  /// Breaks it, with its pieces thrown along `push` in meters a second.
  func smash(_ push: Vec3)
  {
    guard !isBroken else { return }

    isBroken = true
    entity.goLimp(push: push * meter)
    let middle = raised(entity.position, kind.size.tall / 2)
    if kind == .urn
    {
      Noise.shatter.play(at: middle,
                         volume: 0.7,
                         pitch: 0.8)
    }
    else
    {
      Noise.block.play(at: middle, pitch: 0.62)
      Noise.hit(isHeavy: true).play(at: middle,
                                    volume: 0.6,
                                    pitch: 0.7)
    }
    if runes > 0 { fight.spill(runes, from: middle) }
  }

  /// The name a save knows it by.
  var name: String
  {
    entity.path.split(separator: "/").last.map(String.init) ?? ""
  }

  /// Leaves it in the pieces it was in when the game was saved.
  func stayBroken()
  {
    isBroken = true
    entity.goLimp()
  }

  /// Puts it back together.
  func mend()
  {
    guard isBroken else { return }

    isBroken = false
    entity.goLimp(false)
  }
}

/// The golden light right outside the cave where she can rest.
final class Rest: Behavior
{
  static let name = "Rest"

  let entity: Entity

  init(_ entity: Entity)
  {
    self.entity = entity
    fight.haven = self
  }

  func start() {}

  func update(_: Frame) {}
}

/// Fire that runs out over the floor in a circle from where something struck it.
final class Ring: Behavior
{
  static let name = "Ring"

  /// How a ring runs, which is also written into its clip.
  private enum Run
  {
    static let from = 0.8
    static let to = 13.2
    static let seconds = 1.55
  }

  let entity: Entity
  private(set) var thrown = -1.0
  private let light: Entity
  private var age: Double?
  private var length = 0.0
  /// What the ring does to whoever it runs over, or nil when it only burns.
  private var blow: Blow?
  private var center = Vec3.zero
  private var was = 0.0

  init(_ entity: Entity)
  {
    self.entity = entity
    light = game[entity.path + "/Light"]
    fight.rings.append(self)
  }

  func start()
  {
    entity.play("dark", fade: 0)
    entity.isVisible = false
  }

  /// Sends a ring all the way out, which strikes her with `blow` as it passes.
  func run(from point: Vec3,
           with blow: Blow,
           now: Double)
  {
    light(at: point,
          "ring",
          lasts: 2,
          now: now)
    self.blow = blow
    was = Run.from
  }

  /// Bursts where something landed and dies away.
  func burst(at point: Vec3,
             now: Double)
  {
    light(at: point,
          "burst",
          lasts: 1,
          now: now)
    blow = nil
  }

  private func light(at point: Vec3,
                     _ clip: String,
                     lasts seconds: Double,
                     now: Double)
  {
    thrown = now
    age = 0
    length = seconds
    center = point
    entity.isVisible = true
    light.isVisible = true
    entity.place(at: point,
                 rotation: Vec3(0, Double.random(in: 0 ... 360), 0))
    entity.play(clip, fade: 0)
  }

  func update(_ frame: Frame)
  {
    guard var age else { return }

    age += frame.delta
    self.age = age
    if age > length * 0.6 { light.isVisible = false }
    if age > length
    {
      self.age = nil
      entity.isVisible = false
      return
    }

    guard let blow else { return }

    let front = Run.from + (Run.to - Run.from) * min(age / Run.seconds, 1)
    let gap = level(hero.position - center).length / meter
    defer { was = front }
    guard gap < front + 0.35, gap > was - 0.45, !hero.isDead else { return }

    // A roll goes through it, and so does a guard raised as it arrives.
    let toward = level(center - hero.position).normalized
    if hero.receive(blow,
                    at: raised(hero.position + toward * 0.4 * meter, 0.8)) != .missed
    {
      self.blow = nil
    }
  }
}

/// The red glow at the end of his cane that warns of a blow no guard stops.
final class Warning: Behavior
{
  static let name = "Warning"

  let entity: Entity

  init(_ entity: Entity)
  {
    self.entity = entity
  }

  func update(_: Frame)
  {
    let spot = fight.peril
    entity.isVisible = spot != nil
    if let spot { entity.position = spot }
  }
}

/// Fog and cloth, which play the one clip they have for as long as the game runs.
final class Drift: Behavior
{
  static let name = "Drift"

  let entity: Entity

  init(_ entity: Entity)
  {
    self.entity = entity
  }

  func start()
  {
    entity.play(entity.path.hasSuffix("/FogGate") ? "drift" : "wind",
                fade: 0,
                loop: true)
  }

  func update(_: Frame)
  {}
}

// MARK: - a fighter

/// A move that is asked for, by the keys or by the rival's own wits.
enum Ask: Equatable
{
  case roll
  case jump
  case light
  case heavy
  case bash
  case parry
  case flask
  case twoHand(Grip)
  case switchRight
  case switchLeft
  case sheathe
  /// A named attack out of a routine, at a share of its speed until the blow falls.
  case perform(Strike, windup: Double)
}

enum Pace
{
  case walk
  case jog
  case sprint
}

/// What a fighter wants this frame.
struct Intent
{
  /// The way to go on the ground, or zero to stand.
  var course = Vec3.zero
  var pace = Pace.jog
  /// Whether to stay low, which is slower and harder to notice.
  var isCrouching = false
  var isGuarding = false
  /// Whether the guard was asked for anew this frame, even out of one still held.
  var raisesGuard = false
  /// Whether the heavy attack is still held back.
  var isHolding = false
  var asks: [Ask] = []
}

/// One arm, with what its hand switches between and whether it is drawn.
struct Arm
{
  /// The weapon is moved to her back or into her hand partway through `clip`.
  struct Job
  {
    var clip: String
    var age = 0.0
    var swaps: Double
    var length: Double
    var draws: Bool
    var isSwapped = false
  }

  var slots: [Weapon?]
  var slot = 0
  var isDrawn = true
  var job: Job?
  let clavicle: String
  let side: String

  var weapon: Weapon?
  {
    slots[slot]
  }
}

final class Fighter
{
  enum Action: Equatable
  {
    case free
    /// In a jump, from the spring until her feet are back on the ground.
    case leaping
    case landing
    case rolling
    case striking(Strike)
    case charging(Double)
    case parrying
    /// A blow taken on her guard.
    case blocking
    case reeling
    /// Parried, guard broken or staggered, when she can be riposted.
    case opened
    /// Held by a riposte until it lets her go.
    case seized
    case down
    case rising
    /// Posed by a cutscene, when nothing can touch her.
    case staged
    case dead
  }

  enum Rank
  {
    case player
    case foe
    /// Swings on through blows that would stop anyone else.
    case boss
  }

  /// How far along a jump is, and how fast she went into it.
  private struct Leap
  {
    var age = 0.0
    var speed = 0.0
    var isUp = false
    var isFalling = false
  }

  let entity: Entity
  private let shape: Shape
  let rank: Rank
  /// Where the stage keeps her clips.
  let rig: String
  /// The ground she guards, or nil to go anywhere.
  var post: (center: Vec3, radius: Double)?
  /// The runes she leaves behind.
  var worth = 0
  /// What she has put her runes into, where she rests.
  private(set) var growth = Growth()
  private let baseHealth: Double
  let maxFlasks: Int
  weak var foe: Fighter?

  private(set) var health: Double
  private(set) var stamina = Tuning.stamina
  private(set) var focus = Tuning.focus
  /// Whether the charged blow in flight burned focus to land harder.
  private var isFocused = false
  private(set) var posture = 0.0
  /// Health lost through her guard, which landing blows of her own wins back while it lasts.
  private(set) var regain = 0.0
  private(set) var flasks: Int
  private(set) var action = Action.free
  private(set) var cues = Cues()
  private(set) var grip = Grip.each
  private(set) var isSheathed = false
  /// The seconds into the flask she drinks, or nil when she isn't drinking.
  private(set) var drinking: Double?
  /// How many attacks she has started, so a new one can be told apart from the last.
  private(set) var strikes = 0
  /// What came of her last attack.
  private(set) var lastOutcome: Outcome?

  private var right = Arm(slots: [
    .sword,
    nil,
  ],
  clavicle: "ClavicleR",
  side: "Right")
  private var left = Arm(slots: [
    .shield,
    nil,
  ],
  clavicle: "ClavicleL",
  side: "Left")
  private var intent = Intent()
  private var delta = 0.016
  private var asked: (ask: Ask, age: Double)?
  private var string = 0
  /// The seconds she has stood free since her last light attack.
  private var stringRest = 0.0
  private var winded = 0.0
  private var mending = 0.0
  /// The seconds her guard has been up, and the seconds since it last went up.
  private var guardAge = 0.0
  private var guardRest = 1.0
  private var isGuardFresh = false
  /// Whether the guard was asked for in the middle of something and still waits to go up.
  private var wantsGuard = false
  /// How far the guard has come up over her walk, from 0 to 1.
  private var guardShare = 0.0
  /// The seconds until a parry or a perfect guard lets her go, sooner than its clip would.
  private var releaseIn: Double?
  /// The share of its speed that the attack under way winds up at.
  private var windup = 1.0
  private var isWinding = false
  /// The way a roll turns her as it starts, and the time it has left to do so.
  private var turning: (to: Double, left: Double)?
  private var isMoving = false
  private var heading = Vec3(0, 0, 1)
  private var hasLanded = false
  private var lastEdges: [Edge] = []
  private var sent = (walk: -1.0, turn: -1.0, facesWalk: false, accel: 0.0)
  /// The jump under way.
  private var leap = Leap()
  /// Whether she is low, and the seconds left until she is all the way down or up.
  private var isLow = false
  private var lowering = 0.0
  private(set) var home: (position: Vec3, rotation: Vec3)?
  private var isReady = false
  private var victim: Fighter?
  /// Whether each foot is off the ground, and whether the swing under way has been heard.
  private var lifted: [String: Bool] = [:]
  private var hasSwung = false
  /// The seconds since what she does now began.
  private var age = 0.0
  /// The seconds until another blow can land on her.
  private var mercy = 0.0
  /// The last blow that got through to her, what it took and the seconds since.
  private var regret: (blow: Blow, point: Vec3, health: Double, posture: Double, age: Double)?
  /// How far in meters Edrath gives ground in the attack under way, and how quickly he comes to a stand again, in meters
  /// per second each second.
  private var yields = 0.0
  private static let yielding = 6.0
  /// Whether the blow under way has glinted, and whether the roll under way has slipped one.
  private var hasGlinted = false
  private var hasSlipped = false
  /// Whether Edrath stands at his full height.
  private(set) var hasRisen = false
  /// How many times he has struck the hour in the attack under way.
  private var struck = 0
  /// The seconds since he fell.
  private(set) var fallen = 0.0

  init(_ path: String,
       health: Double,
       flasks: Int,
       rank: Rank)
  {
    entity = game[path]
    shape = Shape(rig: path + "/Rig")
    rig = path + "/Rig/Clips/"
    self.health = health
    self.flasks = flasks
    self.rank = rank
    baseHealth = health
    maxFlasks = flasks
    guard rank != .player else { return }

    // The husks carry a blade and nothing else, and Edrath never lets go of his cane.
    left.slots = [nil]
    left.isDrawn = false
  }

  /// Sets where she comes back to once she has fallen.
  func rest(at position: Vec3,
            facing yaw: Double)
  {
    home = (position, Vec3(0, yaw, 0))
  }

  var maxHealth: Double
  {
    baseHealth + growth.added(.vigor)
  }

  var maxStamina: Double
  {
    Tuning.stamina + growth.added(.endurance)
  }

  var maxFocus: Double
  {
    Tuning.focus + growth.added(.mind)
  }

  /// Puts one more point into a skill, which she feels at once.
  func grow(_ skill: Growth.Skill)
  {
    growth.points[skill, default: 0] += 1
    health = maxHealth
    stamina = maxStamina
    focus = maxFocus
  }

  /// Puts away whatever she holds, and returns whether there was anything to put away.
  func putAway() -> Bool
  {
    let holds = !isSheathed && hold != .bare
    isSheathed = true
    return holds
  }

  /// Takes out again what `putAway` put away.
  func takeOut()
  {
    isSheathed = false
  }

  /// Takes up what she had put her runes into and how she was when the game was saved.
  func resume(_ growth: Growth = Growth(),
              health: Double,
              focus: Double = Tuning.focus,
              flasks: Int = 0)
  {
    self.growth = growth
    self.health = health
    self.focus = focus
    self.flasks = flasks
    stamina = maxStamina
  }

  /// Lies where it fell before the game was saved.
  func stayDown()
  {
    health = 0
    fallen = 1
    begin(.dead)
    entity.isSolid = false
  }

  /// Makes her whole again where she stands, with every flask filled.
  func restore()
  {
    health = maxHealth
    stamina = maxStamina
    focus = maxFocus
    posture = 0
    regain = 0
    flasks = maxFlasks
  }

  /// How fast she throws herself at what is in her way, or nil while she only walks up to it.
  var charge: Vec3?
  {
    let velocity = level(entity.velocity) / meter
    let speed = velocity.length
    if action == .rolling, speed > 0.5 { return velocity }
    return speed > (isPlayer ? 5.6 : 1.8) ? velocity : nil
  }

  var isPlayer: Bool
  {
    rank == .player
  }

  // MARK: what others read

  var position: Vec3
  {
    entity.position
  }

  var facing: Double
  {
    yaw(of: entity)
  }

  var isDead: Bool
  {
    action == .dead
  }

  var isStriking: Bool
  {
    if case .striking = action { return true }
    return false
  }

  /// What each hand has picked, or nil for a bare fist.
  var rightItem: Weapon?
  {
    right.weapon
  }

  var leftItem: Weapon?
  {
    left.weapon
  }

  /// What she holds now, which picks the clips she moves with.
  var hold: Hold
  {
    if rank == .boss { return hasRisen ? .risen : .both }

    let sword = right.isDrawn && right.weapon != nil
    let shield = left.isDrawn && left.weapon == .shield
    switch (sword, shield)
    {
      case (true, true): return .both
      case (true, false): return grip == .right ? .twoHanded : .blade
      case (false, true): return grip == .left ? .wall : .shield
      case (false, false): return .bare
    }
  }

  var isSwapping: Bool
  {
    right.job != nil || left.job != nil
  }

  /// Returns how far apart in meters the two stand.
  func gap(to other: Fighter) -> Double
  {
    level(other.position - position).length / meter
  }

  /// Returns whether `strike` would start if it were asked for now.
  func isReady(for strike: Strike) -> Bool
  {
    switch action
    {
      case .free: !isSwapping && drinking == nil
      case .striking: cues.isIn(.chain) || cues.isIn(.cancel)
      case .rolling: cues.isIn(.cancel) || (strike == .rolling && cues.isIn(.chain))
      case .blocking: cues.isIn(.cancel)
      default: false
    }
  }

  /// Whether she stays low, which keeps her from being noticed.
  var isCrouching: Bool
  {
    intent.isCrouching && action == .free
  }

  /// Whether the guard is up and would take a blow.
  var isGuarding: Bool
  {
    intent.isGuarding
      && drinking == nil
      && (action == .free || action == .blocking)
  }

  /// Whether an attack of hers has spent its blow and left her open to be punished.
  var isRecovering: Bool
  {
    guard case let .striking(strike) = action,
          let hit = Windows.of(strike.clip + hold.rawValue, "hit", in: rig)
    else { return false }

    return entity.clipTime > hit.to
  }

  /// The seconds until her attack can land, or nil when none is on its way.
  var strikesIn: Double?
  {
    guard case let .striking(strike) = action,
          let hit = Windows.of(strike.clip + hold.rawValue, "hit", in: rig),
          entity.clipTime < hit.to
    else { return nil }

    // The last stretch before it falls goes by at full speed.
    let drop = hit.from * 0.72
    return max(drop - entity.clipTime, 0) / windup + max(hit.from - max(entity.clipTime, drop), 0)
  }

  /// Returns whether `other` stands where she could riposte her.
  func isOpen(to other: Fighter) -> Bool
  {
    guard action == .opened, cues.isIn(.open) else { return false }

    let toward = level(other.position - position)
    return toward.length / meter < (isBig ? Tuning.giantReach : Tuning.riposteReach)
      && abs(angle(from: facing, to: yaw(toward: toward))) < Tuning.riposteArc
  }

  // MARK: a frame

  func update(_ intent: Intent,
              _ frame: Frame)
  {
    delta = min(frame.delta, 0.1)
    if !isReady
    {
      isReady = true
      home = home ?? (isPlayer ? (entity.position, entity.rotation) : entity.home)
      if !isBig
      {
        for held in [
          "Torch",
          "Flask",
        ]
        {
          entity.mount(held,
                       at: "Away",
                       fade: 0)
        }
      }
    }

    age += delta
    mercy = max(0, mercy - delta)
    let wasGuarding = self.intent.isGuarding
    self.intent = intent
    cues.read(entity)
    breathe()
    tread()
    if !isBig { swap() }
    drink()
    releaseIn = releaseIn.map { $0 - delta }
    regain = max(0, regain - Tuning.regainFade * delta)
    guardShare += ((intent.isGuarding ? 1 : 0) - guardShare) * (1 - exp(-16 * delta))
    if let turn = turning
    {
      // A roll swings her round to its line over its first steps.
      let off = angle(from: facing, to: turn.to)
      entity.rotation = Vec3(0, facing + off * min(1, delta / max(turn.left, 0.001)), 0)
      turning = turn.left > delta ? (turn.to, turn.left - delta) : nil
    }

    // A guard that has rested goes up fresh, and takes a blow perfectly for a moment.
    guardRest += delta
    wantsGuard = intent.isGuarding
      && (wantsGuard || intent.raisesGuard)
      && action != .free
    if intent.isGuarding
    {
      if !wasGuarding || intent.raisesGuard
      {
        guardAge = 0
        isGuardFresh = guardRest > Tuning.perfectRest
        guardRest = 0
      }
      guardAge += delta
    }

    if let last = regret { regret = last.age + delta > Tuning.late ? nil : (last.blow, last.point, last.health, last.posture, last.age + delta) }
    if intent.raisesGuard || intent.asks.contains(.parry), takesBack() { return }

    if let was = asked { asked = was.age + delta > Tuning.buffer ? nil : (was.ask, was.age + delta) }
    if let ask = intent.asks.last { asked = (ask, 0) }

    switch action
    {
      case .free:
        stringRest += delta
        if stringRest > Tuning.stringGrace { string = 0 }
        if !fight.isOver { act() }
        if action == .free { stride() }
      case .leaping:
        soar()
      case .landing,
           .rolling,
           .parrying,
           .reeling,
           .opened,
           .blocking:
        recover()
      case let .striking(strike):
        land(strike)
        if isStriking { recover() }
      case let .charging(held):
        charge(held + delta)
      case .seized:
        // He gets up inside the clip, while anyone else is thrown to the floor by it.
        if entity.clipDone, isBig, health > 0
        {
          begin(.free)
          stride()
        }
        else if entity.clipDone { health > 0 ? rise() : fall(playing: isBig) }
      case .down:
        if entity.clipDone { rise() }
      case .rising:
        recover()
      case .staged:
        aim(walk: 0, turn: 0)
      case .dead:
        fallen += delta
        aim(walk: 0, turn: 0)
    }
  }

  // MARK: on a stage

  /// Plays a clip for a cutscene and holds it until `leaveStage`.
  func pose(_ clip: String,
            fade: Double = 0.25,
            speed: Double = 1,
            loop: Bool = false,
            held: Bool = true)
  {
    if action != .staged { begin(.staged) }
    dropFlask()
    entity.play(clip + (held ? hold.rawValue : ""),
                fade: fade,
                speed: speed,
                loop: loop)
  }

  func leaveStage()
  {
    guard action == .staged else { return }

    begin(.free)
    stride()
  }

  /// Draws him up to his full height with his cloak torn open for his other arms, or bends him over his cane again.
  func stand(tall: Bool)
  {
    hasRisen = tall
    game[entity.path + "/Rig/Patches"].isVisible = !tall
    game[entity.path + "/Rig/Shreds"].isVisible = tall
  }

  /// Whether his posture is spent and one heavy blow would break him.
  var isHanging: Bool
  {
    isBig
      && posture >= Tuning.posture
      && action != .opened
  }

  /// Turns her to look at `point`.
  func face(_ point: Vec3)
  {
    entity.rotation = Vec3(0, yaw(toward: level(point - position)), 0)
  }

  /// Sounds a step whenever a foot comes down.
  private func tread()
  {
    guard isPlayer || hero.gap(to: self) < 18 else { return }

    // The ankle stands a hand above the ground, and higher on someone bigger.
    let size = isBig ? Tuning.giant : 1
    for foot in [
      "FootL",
      "FootR",
    ]
    {
      guard let ankle = entity.socket(foot) else { continue }

      let height = (ankle.y - position.y) / meter / size
      if height > (isBig ? 0.15 : 0.19) { lifted[foot] = true }
      guard height < (isBig ? 0.12 : 0.14), lifted[foot] == true else { continue }

      lifted[foot] = false
      let speed = level(entity.velocity).length / meter
      let share = clamp(speed / Tuning.sprint, 0.12, 1)
      Noise.step(isHeavy: isBig).play(at: ankle, volume: isBig ? 0.9 : 0.3 + 0.7 * share)
      if isBig { game.shake(0.1 * clamp(1.2 - hero.gap(to: self) / 14, 0, 1)) }
    }
  }

  /// Whether she is far bigger than a person, and sounds it.
  var isBig: Bool
  {
    rank == .boss
  }

  private func breathe()
  {
    winded -= delta
    mending -= delta
    if mending <= 0, action != .opened { posture = max(0, posture - Tuning.postureMend * delta) }

    switch action
    {
      case .free where intent.pace == .sprint && intent.course != .zero && drinking == nil:
        stamina = max(0, stamina - Tuning.sprintCost * delta)
        winded = Tuning.winded
      case .free,
           .reeling,
           .blocking,
           .opened,
           .down,
           .rising:
        guard winded <= 0 else { return }

        let share = intent.isGuarding ? Tuning.guardedRegen : 1
        stamina = min(maxStamina, stamina + Tuning.staminaRegen * share * delta)
      default:
        break
    }
  }

  /// Takes the breath a dodge costs, as far as there is any. She is never too winded to get out of the way.
  private func spendWhatIsLeft(_ cost: Double)
  {
    guard isPlayer else { return }

    stamina = max(0, stamina - cost)
    winded = Tuning.winded
  }

  private func spend(_ cost: Double) -> Bool
  {
    // A routine is never cut short for breath, since its rests are written into it.
    guard isPlayer else { return true }

    guard cost == 0 || stamina > 0 else { return false }

    stamina = max(0, stamina - cost)
    winded = Tuning.winded
    return true
  }

  // MARK: her weapons

  /// Moves each weapon toward where it should be, one arm at a time, over whatever the rest of her does.
  private func swap()
  {
    step(&right,
         wanted: !isSheathed && grip != .left)
    step(&left,
         wanted: !isSheathed && grip != .right)
  }

  private func step(_ arm: inout Arm,
                    wanted: Bool)
  {
    guard var job = arm.job
    else
    {
      guard arm.isDrawn != wanted, action != .dead, action != .seized else { return }

      let clip = (wanted ? "draw" : "stow") + arm.side
      let window = Windows.of(clip, "swap", in: rig)
      arm.job = Arm.Job(clip: clip,
                        swaps: window?.from ?? 0.4,
                        length: 0.9,
                        draws: wanted)
      if arm.slots.contains(where: { $0 != nil }), arm.weapon != nil
      {
        entity.layer(clip,
                     over: arm.clavicle,
                     fade: 0.12)
      }
      return
    }

    job.age += delta
    if job.age >= job.swaps, !job.isSwapped
    {
      job.isSwapped = true
      arm.isDrawn = job.draws
      if let weapon = arm.weapon
      {
        entity.mount(weapon.joint,
                     at: job.draws ? nil : weapon.stow,
                     fade: 0.12)
      }
    }
    arm.job = job.age >= job.length ? nil : job
  }

  /// Puts what a hand holds away and takes the next thing in its place.
  private func turnOver(_ arm: inout Arm)
  {
    if arm.isDrawn, let weapon = arm.weapon
    {
      entity.layer("stow" + arm.side,
                   over: arm.clavicle,
                   fade: 0.12)
      entity.mount(weapon.joint,
                   at: weapon.stow,
                   fade: 0.35)
    }
    arm.slot = (arm.slot + 1) % arm.slots.count
    if arm.isDrawn, let weapon = arm.weapon
    {
      entity.layer("draw" + arm.side,
                   over: arm.clavicle,
                   fade: 0.12)
      entity.mount(weapon.joint,
                   at: nil,
                   fade: 0.35)
    }
  }

  private func drink()
  {
    guard let age = drinking else { return }

    let now = age + delta
    let heal = Windows.of("drink", "heal", in: rig)?.from ?? 0.8
    if age < heal, now >= heal
    {
      health = min(maxHealth, health + Tuning.flaskHeal)
      fight.glow(at: entity.socket("Chest") ?? raised(position, 1.3))
    }
    drinking = now > 1.35 ? nil : now

    // The flask is only in her hand while the clip holds it there, and out of sight the rest of the time.
    if age < 0.15, now >= 0.15
    {
      entity.mount("Flask",
                   at: nil,
                   fade: 0)
    }
    if drinking == nil
    {
      entity.mount("Flask",
                   at: "Away",
                   fade: 0)
    }
  }

  private func dropFlask()
  {
    guard drinking != nil else { return }

    drinking = nil
    entity.mount("Flask",
                 at: "Away",
                 fade: 0)
    entity.endLayer(over: "ClavicleL",
                    fade: 0.1)
    entity.endLayer(over: "Neck",
                    fade: 0.1)
  }

  // MARK: acting

  /// Starts what was asked for last, when there is stamina for it.
  private func act()
  {
    guard let ask = asked?.ask else { return }

    // A swap or a flask has to finish before anything but a roll.
    let isBusy = isSwapping || drinking != nil
    if isBusy, ask != .roll { return }

    asked = nil
    switch ask
    {
      case .roll where intent.course == .zero || isBig:
        spendWhatIsLeft(8)
        tumble("backstep")

      case .roll:
        spendWhatIsLeft(15)
        turning = (yaw(toward: intent.course), 0.09)
        tumble("roll")

      case .jump:
        guard !isBig else { return }

        dropFlask()
        string = 0
        leap = Leap(speed: level(entity.velocity).length / meter)
        begin(.leaping)
        play("jump",
             fade: 0.1)

      case .light:
        if let foe, foe.isOpen(to: self) { return riposte(foe) }

        if intent.pace == .sprint, intent.course != .zero
        {
          strike(.running)
        }
        else
        {
          strike(.light(string % hold.lights + 1))
          string += 1
        }

      case .heavy:
        strike(.heavy)

      case .bash:
        strike(hold == .both || hold == .shield ? .bash : .light(1))

      case .parry:
        spendWhatIsLeft(8)
        begin(.parrying)
        play("parry",
             fade: 0.04)

      case .flask:
        guard flasks > 0 else { return }

        flasks -= 1
        drinking = 0
        Noise.flask.play(at: entity.socket("Head"))
        for joint in [
          "ClavicleL",
          "Neck",
        ]
        {
          entity.layer("drink",
                       over: joint,
                       fade: 0.15)
        }

      case let .twoHand(side):
        let arm = side == .right ? right : left
        guard arm.weapon != nil else { return }

        isSheathed = false
        grip = grip == side ? .each : side

      case .switchRight:
        grip = .each
        turnOver(&right)

      case .switchLeft:
        grip = .each
        turnOver(&left)

      case .sheathe:
        isSheathed.toggle()

      case let .perform(next, windup):
        strike(next, windup: windup)
    }
  }

  /// Carries her through a jump. She springs, keeps the speed she had, and lands once she stops falling.
  private func soar()
  {
    leap.age += delta
    if !leap.isUp, leap.age >= Tuning.jumpWait
    {
      leap.isUp = true
      entity.push(Vec3(0, Tuning.jumpSpeed * meter, 0))
      Noise.step(isHeavy: false).play(at: position)
    }
    aim(walk: max(leap.speed, Tuning.walk) / Tuning.baseSpeed,
        turn: 0.35,
        facesWalk: sent.facesWalk,
        accel: leap.isUp ? Tuning.airAccel : Tuning.accel)

    let rise = entity.velocity.y / meter
    if leap.isUp, rise < -0.8 { leap.isFalling = true }
    guard (leap.isFalling && rise > -0.2) || leap.age > 6 else { return }

    // Running on out of it, or down into her knees and up again when she stands.
    Noise.step(isHeavy: true).play(at: position, volume: 0.5)
    if intent.course == .zero
    {
      begin(.landing)
      play("jumpLand",
           fade: 0.08)
    }
    else
    {
      begin(.free)
      stride()
    }
  }

  private func tumble(_ clip: String)
  {
    dropFlask()
    string = 0
    begin(.rolling)
    aim(walk: 0, turn: 0)
    play(clip,
         fade: 0.1)
    isBig ? Noise.step(isHeavy: true).play(at: position) : Noise.roll.play(at: position)
  }

  private func strike(_ strike: Strike,
                      windup: Double = 1)
  {
    guard spend(strike.weight.cost) else { return }

    self.windup = isPlayer ? windup * strike.haste : windup
    isWinding = self.windup != 1
    if case .light = strike {} else { string = 0 }
    stringRest = 0
    strikes += 1
    struck = 0
    lastOutcome = nil
    lastEdges = []
    begin(.striking(strike))
    if isPlayer, !fight.isLocked, strike != .riposte { turning = (swingYaw, 0.12) }
    play(strike.clip,
         fade: isPlayer ? 0.08 : 0.14)
    if isWinding { entity.setClipSpeed(self.windup) }
    if strike.isPerilous { fight.warn(of: strike) }

    // He slides back a step to swing at someone right under him.
    yields = 0
    if case let .rite(rite) = strike, let foe
    {
      let short = min(rite.room - gap(to: foe), 1.6)
      guard short > 0.2 else { return }

      yields = short
      entity.push(level(position - foe.position).normalized * (2 * Self.yielding * short).squareRoot() * meter)
    }
  }

  /// Which way a swing goes without a lock. It follows the stick, and leans on to someone close who stands about there.
  private var swingYaw: Double
  {
    let wanted = intent.course == .zero ? facing : yaw(toward: intent.course)
    let close = fight.foes
      .filter { !$0.isDead && gap(to: $0) < 4.5 }
      .map { yaw(toward: level($0.position - position)) }
      .filter { abs(angle(from: wanted, to: $0)) < 50 }
      .min { abs(angle(from: wanted, to: $0)) < abs(angle(from: wanted, to: $1)) }
    return close ?? wanted
  }

  /// Holds the heavy attack back while the button stays down, then lets it go.
  private func charge(_ held: Double)
  {
    aim(walk: 0, turn: 0.4)
    if intent.isHolding, held < Tuning.chargeHold
    {
      action = .charging(held)
      return
    }
    strike(.charged)
    guard isStriking else { return begin(.free) }

    isFocused = focus >= Tuning.chargedFocus
    if isFocused { focus -= Tuning.chargedFocus }
  }

  private func riposte(_ foe: Fighter)
  {
    let toward = level(foe.position - position).normalized
    let spot = foe.position - toward * (foe.isBig ? 1.75 : 1.3) * meter
    entity.place(at: Vec3(spot.x, position.y, spot.z),
                 rotation: Vec3(0, yaw(toward: toward), 0))
    victim = foe
    foe.seize(by: self)
    strike(.riposte)
    aim(walk: 0, turn: 0)
  }

  /// Whether she has come far enough out of a swing or a roll to walk on. An attack or another roll may start sooner,
  /// so the follow through keeps its weight and the buttons still answer at once.
  private var canWalkOut: Bool
  {
    let share: Double
    switch action
    {
      case .striking: share = 0.4
      case .rolling: share = 0.25
      default: return true
    }
    guard let window = Windows.of(entity.clip,
                                  "cancel",
                                  in: rig),
      entity.clipLength > window.from else { return true }

    return entity.clipTime >= window.from + share * (entity.clipLength - window.from)
  }

  /// Whether she can drop what she does for a roll or a guard. A swing can be dropped until it falls and as soon as it
  /// has, and a blow only holds her for a moment.
  private var canBreakOff: Bool
  {
    switch action
    {
      case let .striking(strike):
        guard strike != .riposte,
              let hit = Windows.of(strike.clip + hold.rawValue, "hit", in: rig)
        else { return false }

        return entity.clipTime < hit.from - 0.03 || entity.clipTime > hit.to + 0.03
      case .reeling: return age > (entity.clipLength > 0.9 ? 0.45 : 0.18)
      case .rising: return age > 0.55
      case .blocking: return age > 0.1
      default: return false
    }
  }

  /// Rolls or guards out of what she does, and returns whether she did.
  private func breaksOff() -> Bool
  {
    guard isPlayer, !fight.isOver, canBreakOff else { return false }

    if asked?.ask == .roll
    {
      begin(.free)
      act()
      if action == .free { stride() }
      return true
    }
    guard wantsGuard, action != .blocking else { return false }

    // The guard counts as fresh from when it can go up, however long ago it was asked for.
    guardAge = 0
    guardRest = 0
    isGuardFresh = true
    asked = nil
    begin(.free)
    stride()
    return true
  }

  /// Lets the next move start in the clip's windows, or once it has played through.
  private func recover()
  {
    if breaksOff() { return }

    let isFree = cues.isIn(.cancel) || releaseIn.map { $0 <= 0 } ?? false
    switch action
    {
      case .landing,
           .rolling,
           .opened,
           .parrying,
           .reeling: aim(walk: 0, turn: 0)
      default: break
    }

    if let ask = asked?.ask, !fight.isOver
    {
      // An attack straight out of a roll or a blocked blow has a clip of its own.
      if action == .rolling, ask == .light, cues.isIn(.chain) || isFree
      {
        asked = nil
        return strike(.rolling)
      }
      if action == .blocking, ask == .heavy, cues.isIn(.counter)
      {
        asked = nil
        return strike(.counter)
      }
      if case let .striking(last) = action, cues.isIn(.chain)
      {
        if ask == .heavy, last == .heavy || last == .charged, hold.hasSword
        {
          asked = nil
          return strike(.heavy2)
        }
        if ask == .light || ask == .heavy
        {
          begin(.free)
          return act()
        }
      }
      if case .perform = ask, cues.isIn(.chain)
      {
        begin(.free)
        return act()
      }
      if isFree
      {
        begin(.free)
        act()
        if action != .free { return }
      }
    }

    // Her string carries on if the next light attack comes soon after she walks out of this one.
    if entity.clipDone || (isFree && (intent.isGuarding || (intent.course != .zero && canWalkOut)))
    {
      begin(.free)
      stride()
    }
  }

  // MARK: landing a blow

  /// Where blows can land on this body now.
  private var limbs: [Limb]
  {
    shape.limbs(of: entity)
  }

  /// Returns the parts of what she holds that strike, as they are this frame.
  private func edges(_ strike: Strike) -> [Edge]
  {
    let way = ahead(facing)
    if case let .rite(rite) = strike { return edges(rite) }
    if strike == .bash || hold == .wall
    {
      guard let shield = entity.socket("Shield") else { return [] }

      return [Edge(base: shield,
                   tip: shield + way * 0.4 * meter,
                   radius: 0.24)]
    }
    if hold.hasSword
    {
      guard let hand = entity.socket("HandR"), let tip = entity.socket("Blade") else { return [] }

      let reach = (tip - hand).normalized
      return [Edge(base: hand + reach * 0.12 * meter, tip: tip + reach * 0.08 * meter)]
    }
    return [
      "HandR",
      "HandL",
    ].compactMap(entity.socket).map { Edge(base: $0, tip: $0 + way * 0.22 * meter, radius: 0.08) }
  }

  /// Returns the parts of Edrath that a blow of his strikes with. Once his other arms are open their claws follow his free
  /// hand.
  private func edges(_ rite: Rite) -> [Edge]
  {
    let parts: [(base: String, tip: String, past: Double, radius: Double)] = switch rite
    {
      case .rake: [("ForearmL", "HandL", 0.45, 0.2)] + (hasRisen ? [("DeepElbowL", "DeepHandL", 0.5, 0.2)] : [])
      case .cuff: [("ForearmL", "HandL", 0.25, 0.18)]
      case .litany: []
      default: [("CaneFoot", "Blade", 0.12, 0.16)]
    }
    return parts.compactMap
    { part in
      guard let from = entity.socket(part.base), let to = entity.socket(part.tip) else { return nil }

      return Edge(base: from,
                  tip: to + (to - from).normalized * part.past * meter,
                  radius: part.radius)
    }
  }

  /// Shakes the floor where a blow of Edrath's comes down, and sends out the rings of his litany.
  private func shakeFloor(_ rite: Rite)
  {
    let weight = rite.weight
    let blow = Blow(damage: weight.damage,
                    posture: weight.posture,
                    strength: weight.strength,
                    isHeavy: true,
                    launches: rite != .litany,
                    isPerilous: rite.isPerilous,
                    from: self)
    if rite == .litany
    {
      guard struck < 3,
            let next = Windows.of(rite.rawValue + hold.rawValue, "beat\(struck + 1)", in: rig),
            entity.clipTime >= next.from
      else { return }

      struck += 1
      let foot = entity.socket("CaneFoot") ?? position
      fight.chant(at: Vec3(foot.x, position.y, foot.z),
                  with: blow,
                  count: struck)
      return
    }

    guard cues.began(.land), let blast = rite.blast else { return }

    let spot = entity.socket("Blade") ?? position + ahead(facing) * 3 * meter
    let point = Vec3(spot.x, position.y, spot.z)
    fight.crash(at: point, isGreat: rite != .fell)
    guard !hasLanded, level(hero.position - point).length / meter < blast else { return }

    let outcome = hero.receive(blow, at: raised(hero.position, 0.9))
    if outcome != .missed
    {
      hasLanded = true
      lastOutcome = outcome
    }
  }

  private func land(_ strike: Strike)
  {
    // The heavy attack that is held back stays there and charges.
    if strike == .heavy, cues.isIn(.charge), intent.isHolding
    {
      begin(.charging(0))
      play("heavyHold",
           fade: 0.1,
           loop: true)
      return
    }

    let isHitting = cues.isIn(.hit)

    // The air parts a moment before the blade gets there.
    let sweeps = Windows.of(strike.clip + hold.rawValue, "hit", in: rig)?.from ?? 0.3
    if !hasSwung, entity.clipTime > sweeps - 0.07
    {
      hasSwung = true
      Noise.swing(isHeavy: isBig || strike.isHeavy).play(at: entity.socket("Blade") ?? raised(position, 1.2),
                                                         volume: 0.55 + 0.45 * strike.weight.strength,
                                                         pitch: isBig ? 0.8 : 1)
    }

    if !isPlayer, !hasGlinted, let left = strikesIn, left < Tuning.glint
    {
      hasGlinted = true
      if let blade = entity.socket("Blade") { fight.glinted(at: blade) }
    }

    // She follows her mark through the windup only, so a step aside at the right moment gets clear.
    let falls = Windows.of(strike.clip + hold.rawValue, "hit", in: rig)?.from ?? 0.3
    aim(walk: 0,
        turn: strike == .riposte || entity.clipTime > falls * 0.8 ? 0 : 0.5,
        accel: yields > 0 ? Self.yielding : Tuning.accel)

    // A blow held in the air comes down at full speed.
    if isWinding, entity.clipTime > falls * 0.72
    {
      isWinding = false
      windup = 1
      entity.setClipSpeed(1)
    }

    let weight = strike.weight
    let power = hold.power
    if strike == .riposte
    {
      let point = entity.socket("Blade") ?? raised(position, 1.2)
      if isHitting, !hasLanded
      {
        hasLanded = true
        victim?.wound(weight.damage * power.damage * 0.6)
        fight.impact(at: point, strength: 0.8)
      }
      if cues.began(.rip)
      {
        victim?.wound(weight.damage * power.damage * 0.4)
        fight.impact(at: point, strength: 1)
        focus = min(maxFocus, focus + Tuning.riposteFocus)
        victim = nil
      }
      return
    }

    if case let .rite(rite) = strike { shakeFloor(rite) }
    else if cues.began(.land) { fight.quake(at: raised(position + ahead(facing) * 1.1 * meter, 0.05)) }

    let now = edges(strike)
    defer { lastEdges = now }
    if isHitting
    {
      fight.breakThrough(with: now,
                         from: lastEdges,
                         by: self)
    }
    guard isHitting, !hasLanded else { return }

    for foe in isPlayer ? fight.foes : [hero] where !foe.isDead
    {
      if reach(foe,
               with: now,
               strike,
               weight,
               power)
      {
        return
      }
    }
  }

  /// Returns whether any of `now`'s edges swept through `foe` this frame and did something.
  private func reach(_ foe: Fighter,
                     with now: [Edge],
                     _ strike: Strike,
                     _ weight: (damage: Double, posture: Double, cost: Double, strength: Double),
                     _ power: (damage: Double, posture: Double)) -> Bool
  {
    guard gap(to: foe) < (isBig ? 12 : 5) else { return false }

    let limbs = foe.limbs
    for (i, edge) in now.enumerated()
    {
      let was = i < lastEdges.count ? lastEdges[i] : nil
      guard let point = Shape.struck(limbs,
                                     from: was,
                                     to: edge) else { continue }

      let boost = strike == .charged && isFocused ? Tuning.chargedBoost : 1
      let blow = Blow(damage: weight.damage * boost * growth.might * (strike == .bash ? 1 : power.damage),
                      posture: weight.posture * power.posture,
                      strength: weight.strength,
                      isHeavy: strike.isHeavy,
                      launches: strike == .charged
                        || (strike == .running && hold == .wall)
                        || (isBig && weight.strength > 0.78),
                      isPerilous: strike.isPerilous,
                      from: self)
      let outcome = foe.receive(blow, at: point)
      guard outcome != .missed else { continue }

      hasLanded = true
      lastOutcome = outcome
      if outcome == .hit
      {
        focus = min(maxFocus, focus + Tuning.hitFocus)

        // A blow that lands wins back some of what her guard let through.
        let back = min(regain, blow.damage * 0.8)
        health = min(maxHealth, health + back)
        regain -= back
      }
      return true
    }
    return false
  }

  // MARK: taking a blow

  /// Takes a blow at `point` and returns what came of it.
  func receive(_ blow: Blow,
               at point: Vec3) -> Outcome
  {
    if isDead
      || action == .seized
      || action == .staged
      || fight.isOver
      || cues.isIn(.invulnerable)
      || mercy > 0
    {
      return .missed
    }
    if isPlayer, action == .rolling, age < Tuning.dodge
    {
      if !hasSlipped
      {
        // A blow slipped at the last moment gives her some breath back.
        hasSlipped = true
        stamina = min(maxStamina, stamina + 12)
        focus = min(maxFocus, focus + Tuning.hitFocus)
        fight.slipped(at: raised(position, 1))
      }
      return .missed
    }

    let toward = level(blow.from.position - position)
    let side = angle(from: facing, to: yaw(toward: toward))
    let isFaced = abs(side) < Tuning.guardArc

    if action == .parrying,
       isPlayer ? age < Tuning.parry : cues.isIn(.parry),
       isFaced,
       !blow.isPerilous
    {
      // She comes out of a parry at once, in time to answer it.
      stamina = min(maxStamina, stamina + 15)
      releaseIn = 0.12
      blow.from.deflect()
      fight.parried(at: point)
      return .parried
    }

    dropFlask()
    if isGuarding, isFaced
    {
      return block(blow,
                   at: point,
                   from: toward)
    }

    regain = 0
    let wasHanging = isHanging
    if isPlayer { regret = (blow, point, health, posture, 0) }
    health = max(floor, health - blow.damage * (isPlayer ? Tuning.harm : 1))
    if isPlayer { mercy = Tuning.mercy }
    shaken(by: blow.posture)
    fight.bled(at: point,
               strength: blow.strength,
               isPlayer: isPlayer)
    if health == 0
    {
      if !isPlayer { fight.finished(at: point) }
      fall(playing: true)
      return .hit
    }
    if posture >= Tuning.posture, !isBig || blow.isHeavy
    {
      stagger()
      return .hit
    }
    if isHanging, !wasHanging { fight.hung(self) }

    // A boss only gives from the waist up, and not at all while she swings.
    if rank == .boss
    {
      if action == .free
      {
        entity.layer("hitLight" + hold.rawValue,
                     over: "Spine",
                     fade: 0.06)
      }
      return .hit
    }

    // A heavy blow of her own that is under way is not stopped by a light one.
    if case let .striking(strike) = action, strike.isHeavy, !blow.isHeavy, hold == .twoHanded || hold == .wall
    {
      return .hit
    }

    string = 0
    if blow.launches
    {
      entity.rotation = Vec3(0, yaw(toward: toward), 0)
      begin(.down)
      play("knockdown",
           fade: 0.06,
           held: false)
    }
    else
    {
      let way = abs(side) < 50 ? "" : abs(side) > 130 ? "Back" : side > 0 ? "Left" : "Right"
      begin(.reeling)
      play((blow.isHeavy ? "hitHeavy" : "hitLight") + way,
           fade: 0.05)
    }
    return .hit
  }

  /// Takes back a blow that landed only just before she guarded, as if the guard had been in time.
  private func takesBack() -> Bool
  {
    guard let late = regret, !isDead, !fight.isOver else { return false }

    regret = nil
    let toward = level(late.blow.from.position - position)
    guard abs(angle(from: facing, to: yaw(toward: toward))) < Tuning.guardArc else { return false }

    health = late.health
    posture = late.posture
    mercy = 0
    guardAge = 0
    isGuardFresh = true
    _ = block(late.blow,
              at: late.point,
              from: toward)
    return true
  }

  /// Takes a blow on the guard, and takes it perfectly when the guard has only just gone up.
  private func block(_ blow: Blow,
                     at point: Vec3,
                     from toward: Vec3) -> Outcome
  {
    // The frame that the guard went up in is not counted against it, so a slow frame never costs a good guard.
    if isGuardFresh, guardAge - delta < Tuning.perfectGuard
    {
      // Another guard may follow at once, and so may a blow of her own.
      guardRest = 1
      releaseIn = 0.1
      stamina = min(maxStamina, stamina + 10)
      focus = min(maxFocus, focus + Tuning.hitFocus)

      // It wins back some of what her guard let through before.
      let back = min(regain, 8)
      health = min(maxHealth, health + back)
      regain -= back
      fight.clashed(at: point,
                    strength: 0.7,
                    isPerfect: true)
      begin(.blocking)
      play("guardHit", fade: 0.04)
      blow.from.recoil()
      return .blocked
    }

    let cost = (blow.damage + blow.posture * 0.5) * hold.block.cost
    let isBroken = cost > stamina || blow.isPerilous
    stamina = max(0, stamina - cost)
    winded = Tuning.winded
    let leaked = min(blow.damage * (blow.isPerilous ? 0.6 : hold.block.leaks) * (isPlayer ? Tuning.harm : 1), health - 1)
    health -= leaked
    regain += leaked
    entity.push(toward.normalized * -(1.2 + 3 * blow.strength) * meter)
    fight.clashed(at: point,
                  strength: isBroken ? 0.9 : blow.strength,
                  isPerfect: false)
    if isBroken
    {
      begin(.opened)
      play("guardBreak", fade: 0.05)
    }
    else
    {
      begin(.blocking)
      play("guardHit", fade: 0.04)
    }
    return .blocked
  }

  /// Her blow rang off a perfect guard. It breaks her posture in the end, and until then it throws a husk back and jars
  /// Edrath's arms.
  func recoil()
  {
    shaken(by: Tuning.perfectPosture)
    if posture >= Tuning.posture { return stagger() }

    if isBig
    {
      entity.layer("hitLight" + hold.rawValue,
                   over: "Spine",
                   fade: 0.05)
      return
    }
    string = 0
    entity.push(ahead(facing) * -2 * meter)
    begin(.reeling)
    play("hitLight", fade: 0.04)
  }

  /// Her blow was turned aside, which leaves her open.
  func deflect()
  {
    shaken(by: Tuning.parryPosture)
    string = 0
    if posture >= Tuning.posture { return stagger() }

    begin(.opened)
    play("deflected",
         fade: 0.05)
  }

  func shaken(by amount: Double)
  {
    posture = min(Tuning.posture, posture + amount * (isPlayer ? Tuning.harm : rank == .foe ? Tuning.huskPosture : 1))
    mending = isHanging ? Tuning.postureHangs : Tuning.postureRest
  }

  /// Her posture gives way and she drops to a knee.
  func stagger()
  {
    posture = 0
    begin(.opened)
    play("stagger",
         fade: 0.08,
         held: isBig)
    fight.broke(self)
  }

  /// Holds her still for a riposte.
  func seize(by other: Fighter)
  {
    entity.rotation = Vec3(0, yaw(toward: level(other.position - position)), 0)
    dropFlask()
    begin(.seized)
    aim(walk: 0, turn: 0)
    play("riposted",
         fade: 0.06,
         held: isBig)
  }

  /// Takes damage with nothing to stop it.
  func wound(_ damage: Double)
  {
    health = max(floor, health - damage)
  }

  /// Dies from falling out of the world.
  func plunge()
  {
    health = 0
    fall(playing: true)
  }

  /// Edrath can't die before he has stood up.
  private var floor: Double
  {
    isBig && !hasRisen ? 1 : 0
  }

  private func rise()
  {
    begin(.rising)
    play("getUp",
         fade: 0.1,
         held: false)
  }

  private func fall(playing: Bool)
  {
    fallen = 0
    begin(.dead)
    entity.isSolid = false
    if playing
    {
      play("death",
           fade: 0.1,
           held: isBig)
    }
    fight.fell(self)
  }

  // MARK: walking

  /// How fast someone goes in each gait in meters a second, and how far one loop of it carries them.
  private struct Gait
  {
    var walk = Tuning.walk
    /// How fast someone walks sideways.
    var sidewalk = Tuning.walk
    var strafe = Tuning.strafe
    /// How fast someone runs backward.
    var backpedal = Tuning.strafe
    var jog = Tuning.jog
    var sprint = Tuning.sprint
    var strides = (walk: 1.31, sidestep: 1.29, backwalk: 1.29, run: 3.77, siderun: 3.7, backrun: 3.7, sprint: 4.7)
    /// Whether there are clips for running sideways and for sprinting.
    var hasAll = true

    static let hers = Gait(walk: Tuning.stroll,
                           sidewalk: Tuning.sidewalk,
                           strafe: Tuning.sidestep,
                           backpedal: Tuning.backpedal,
                           strides: (walk: 1.14, sidestep: 0.86, backwalk: 0.93, run: 2.78, siderun: 1.05, backrun: 1.06, sprint: 4.25))
    static let husk = Gait(strides: (walk: 0.98, sidestep: 0.79, backwalk: 0.79, run: 3.44, siderun: 3.33, backrun: 3.33, sprint: 4.25))
    /// Edrath bent over his cane, and at his full height.
    static let bowed = Gait(walk: 1.5,
                            sidewalk: 1.5,
                            strafe: 1.5,
                            backpedal: 1.5,
                            jog: 2.7,
                            sprint: 3.1,
                            strides: (1.37 * Tuning.giant, 0.98 * Tuning.giant, 0.98 * Tuning.giant, 1.58 * Tuning.giant, 1, 1, 1),
                            hasAll: false)
    static let risen = Gait(walk: 1.9,
                            sidewalk: 1.9,
                            strafe: 1.9,
                            backpedal: 1.9,
                            jog: 3.9,
                            sprint: 4.8,
                            strides: (1.38 * Tuning.giant, 0.97 * Tuning.giant, 0.97 * Tuning.giant, 2.50 * Tuning.giant, 1, 1, 1),
                            hasAll: false)
  }

  /// Blends the gaits by how fast and which way she really moves, so her feet stay planted.
  private func stride()
  {
    let gait = isPlayer ? Gait.hers : !isBig ? .husk : hasRisen ? .risen : .bowed
    let isLocked = !isPlayer || fight.isLocked
    let isSprinting = intent.pace == .sprint
      && drinking == nil
      && stamina > 0
      && !intent.isGuarding
    let aside = isLocked && intent.course != .zero
      ? abs(angle(from: facing, to: yaw(toward: intent.course)))
      : 0
    let running = aside > 130 ? gait.backpedal : aside > 40 ? gait.strafe : gait.jog
    let pace = intent.isCrouching
      ? Tuning.crouch
      : intent.pace == .walk
      || intent.isGuarding
      || drinking != nil
      ? aside > 40 && aside <= 130 ? gait.sidewalk : gait.walk
      : isSprinting ? gait.sprint : running
    aim(walk: pace / Tuning.baseSpeed,
        turn: 1,
        facesWalk: isSprinting)

    // Going down into a crouch and up out of it takes its time, whether she stands or walks.
    lowering = max(lowering - delta, 0)
    if intent.isCrouching != isLow
    {
      isLow = intent.isCrouching
      lowering = Tuning.crouching
    }

    let velocity = level(entity.velocity) / meter
    let speed = velocity.length
    guard speed > 0.3 || intent.course != .zero
    else
    {
      let stand = intent.isCrouching ? "crouch" : intent.isGuarding && drinking == nil ? "guard" : "idle"
      if isMoving || entity.clip != stand + hold.rawValue
      {
        // A guard comes up quickly, and everything else settles.
        isMoving = false
        play(stand,
             fade: stand == "guard" ? 0.08 : max(lowering, 0.3),
             loop: true)
      }
      return
    }

    if speed > 0.05 { heading = (heading + (velocity / speed - heading) * min(1, 12 * delta)).normalized }
    let forward = heading.dot(ahead(facing))
    let leftward = heading.dot(ahead(facing + 90))
    let ways = [
      ("", max(forward, 0)),
      ("Back", max(-forward, 0)),
      ("Left", max(leftward, 0)),
      ("Right", max(-leftward, 0)),
    ]
    let total = max(ways.reduce(0) { $0 + $1.1 }, 1e-6)

    if intent.isCrouching
    {
      var low: [String: Double] = [:]
      for (way, share) in ways where share > 0.001
      {
        low["crouchWalk" + way + hold.rawValue] = share / total
      }
      entity.blend(low,
                   cycles: max(speed, 0.4) / Tuning.crouchStride,
                   fade: lowering > 0 ? Tuning.crouching : 0.25)
      isMoving = true
      return
    }

    let ran = clamp((speed - gait.walk) / (gait.jog - gait.walk), 0, 1)
    let sprinted = gait.hasAll ? clamp((speed - gait.jog) / (gait.sprint - gait.jog), 0, 1) : 0
    let guardUp = drinking == nil ? guardShare : 0
    var weights: [String: Double] = [:]
    var stride = 0.0
    for (way, share) in ways where share > 0.001
    {
      // Each gait with its share and how far one loop of it goes.
      let isAhead = way.isEmpty
      let isBack = way == "Back"
      let backed = clamp((speed - gait.walk) / max(gait.backpedal - gait.walk, 0.01), 0, 1)
      let sided = clamp((speed - gait.sidewalk) / max(gait.strafe - gait.sidewalk, 0.01), 0, 1)
      let runs = gait.hasAll || isAhead ? isBack ? backed : isAhead ? ran : sided : 0
      let run = isAhead ? gait.strides.run : isBack ? gait.strides.backrun : gait.strides.siderun
      let step = isAhead ? gait.strides.walk : isBack ? gait.strides.backwalk : gait.strides.sidestep
      for (clip, part, reach) in [
        ("guardWalk" + way, (1 - runs) * guardUp, step),
        ("walk" + way, (1 - runs) * (1 - guardUp), step),
        ("run" + way, runs * (1 - (isAhead ? sprinted : 0)), run),
        ("sprint", isAhead ? sprinted : 0, gait.strides.sprint),
      ] where part * share > 0.001
      {
        weights[clip + hold.rawValue, default: 0] += part * share / total
        stride += reach * part * share / total
      }
    }
    entity.blend(weights,
                 cycles: max(speed, 0.6) / max(stride, 0.5),
                 fade: lowering > 0 ? Tuning.crouching : 0.25)
    isMoving = true
  }

  /// Sends how much of her walk and turn she has, only when it changes.
  private func aim(walk: Double,
                   turn: Double,
                   facesWalk: Bool = false,
                   accel: Double = Tuning.accel)
  {
    if !isPlayer
    {
      entity.drive(along: walk > 0 ? intent.course : .zero,
                   facing: foe?.entity)
    }
    guard sent != (walk, turn, facesWalk, accel) else { return }

    sent = (walk, turn, facesWalk, accel)
    entity.steer(walk: walk,
                 turn: turn,
                 accel: accel,
                 facesWalk: facesWalk)
  }

  /// Plays a clip, using the one for what she holds unless there is only one.
  private func play(_ clip: String,
                    fade: Double,
                    loop: Bool = false,
                    held: Bool = true)
  {
    entity.play(clip + (held ? hold.rawValue : ""),
                fade: fade,
                loop: loop)
  }

  private func begin(_ next: Action)
  {
    action = next
    isMoving = false
    hasLanded = false
    hasSwung = false
    hasGlinted = false
    hasSlipped = false
    age = 0
    releaseIn = nil
    if next != .rolling { turning = nil }
    cues.reset()
  }

  /// Puts her back where the game began, whole again.
  func reset()
  {
    health = maxHealth
    stamina = maxStamina
    focus = maxFocus
    posture = 0
    flasks = maxFlasks
    string = 0
    asked = nil
    victim = nil
    isSheathed = false
    grip = .each
    regain = 0
    mercy = 0
    regret = nil
    fallen = 0
    entity.isSolid = true
    if isBig
    {
      stand(tall: false)
      begin(.free)
      play("idle",
           fade: 0,
           loop: true)
      if let home
      {
        entity.place(at: home.position,
                     rotation: home.rotation)
      }
      return
    }
    right.slot = 0
    left.slot = 0
    entity.endLayer(over: left.clavicle, fade: 0)
    right.isDrawn = true
    left.isDrawn = rank != .foe
    right.job = nil
    left.job = nil
    dropFlask()
    entity.mount("Weapon", at: nil)
    entity.mount("Shield", at: nil)
    begin(.free)
    play("idle",
         fade: 0.2,
         loop: true)
    if let home
    {
      entity.place(at: home.position,
                   rotation: home.rotation)
    }
  }
}

// MARK: - the keys

/// Reads the player's keys into what she wants.
struct Keys
{
  /// The seconds that space has been held, or nil while it is up.
  private var space: Double?
  /// Whether the press of space under way has rolled already.
  private var hasRolled = false
  /// The seconds that a tap still holds the guard up, long enough to catch the blow it was meant for.
  private var guarded = 0.0
  /// Whether a click of the left stick has her crouching, until another click or anything quick stands her up.
  private var crouches = false

  mutating func read(_ frame: Frame) -> Intent
  {
    var intent = Intent()
    intent.course = course(frame)

    // On a controller R1 and R2 strike, L1 guards, L2 parries, and holding the top button takes the sword or the shield in
    // both hands.
    let shift = frame.isHeld(.shift)
    let both = frame.isHeld(.e) || frame.isHeld(.padNorth)
    let raises = frame.wasPressed(.rightMouse) || frame.wasPressed(.padL1)
    intent.raisesGuard = raises
      && !shift
      && !both
    guarded = intent.raisesGuard ? Tuning.tap : guarded - frame.delta
    intent.isGuarding = (frame.isHeld(.rightMouse)
      || frame.isHeld(.padL1)
      || guarded > 0)
      && !shift
      && !both
    intent.isHolding = frame.isHeld(.leftMouse) || frame.isHeld(.padR2)

    if frame.wasPressed(.leftMouse) || frame.wasPressed(.padR1)
    {
      intent.asks.append(both ? .twoHand(.right) : shift ? .heavy : intent.isGuarding ? .bash : .light)
    }
    if frame.wasPressed(.padR2) { intent.asks.append(.heavy) }
    if raises, both { intent.asks.append(.twoHand(.left)) }
    if frame.wasPressed(.f)
      || frame.wasPressed(.padL2)
      || (frame.wasPressed(.rightMouse) && shift)
    {
      intent.asks.append(.parry)
    }
    if frame.wasPressed(.r) || frame.wasPressed(.padWest) { intent.asks.append(.flask) }
    if frame.wasPressed(.right) || frame.wasPressed(.padRight) { intent.asks.append(.switchRight) }
    if frame.wasPressed(.left) || frame.wasPressed(.padLeft) { intent.asks.append(.switchLeft) }
    if frame.wasPressed(Key("X")) || frame.wasPressed(.padDown) { intent.asks.append(.sheathe) }

    // With a foe about, space rolls the moment it goes down and sprints on if it is held. Otherwise a tap rolls as it
    // comes up, so that holding it goes straight into a sprint.
    let rolls = frame.wasPressed(.space) || frame.wasPressed(.padEast)
    if rolls
    {
      hasRolled = fight.isPressed
      if hasRolled { intent.asks.append(.roll) }
    }
    if frame.isHeld(.space) || frame.isHeld(.padEast)
    {
      space = rolls ? 0 : (space ?? 0) + frame.delta
    }
    else
    {
      if !hasRolled, let held = space, held < Tuning.sprintHold { intent.asks.append(.roll) }
      else if !hasRolled, space == nil, rolls { intent.asks.append(.roll) }
      space = nil
    }
    if frame.wasPressed(.padSouth) || frame.wasPressed(Key("V")) { intent.asks.append(.jump) }

    // The stick takes her from a slow walk to a run as it is tilted further.
    let isSprinting = (space ?? 0) >= Tuning.sprintHold
    intent.pace = isSprinting ? .sprint : frame.isHeld(.option) ? .walk : .jog

    // She can change what she holds and drink while she is low. Everything else stands her up.
    if frame.wasPressed(.padL3) || frame.wasPressed(Key("C")) { crouches.toggle() }
    let isQuick = intent.asks.contains
    { ask in
      switch ask
      {
        case .flask,
             .switchRight,
             .switchLeft,
             .sheathe: false
        default: true
      }
    }
    if isQuick
      || isSprinting
      || intent.isGuarding
      || hero.isDead
    {
      crouches = false
    }
    intent.isCrouching = crouches
    return intent
  }

  /// Returns where the keys point on the ground from the camera's point of view.
  private func course(_ frame: Frame) -> Vec3
  {
    let forward = (frame.isHeld(.w) ? 1.0 : 0) - (frame.isHeld(.s) ? 1.0 : 0) + (frame.pad?.left.y ?? 0)
    let right = (frame.isHeld(.d) ? 1.0 : 0) - (frame.isHeld(.a) ? 1.0 : 0) + (frame.pad?.left.x ?? 0)
    guard forward != 0 || right != 0 else { return .zero }

    // While locked on, W closes in on the rival and A and D circle her, however far the camera still has to swing
    // round.
    let line = hero.foe.map { level($0.position - hero.position) } ?? .zero
    if fight.isLocked, line.length > 0.01 * meter
    {
      let look = line.normalized
      let side = Vec3(-look.z, 0, look.x)
      return (look * forward + side * right).normalized
    }

    let look = level(turned(Vec3(0, 0, -1), by: camera.rotation)).normalized
    let side = level(turned(Vec3(1, 0, 0), by: camera.rotation)).normalized
    return (look * forward + side * right).normalized
  }
}

// MARK: - the foes' wits

/// One step of a routine.
enum Beat
{
  /// An attack at a share of its speed until the blow falls, so a slow one hangs in the air and then drops.
  case strike(Strike, windup: Double = 1)
  /// A heavy blow held back for some seconds before it comes down.
  case charge(Double)
  /// A spring back out of reach.
  case hop
  /// A roll past the other's side.
  case slip
  /// Stands and watches for a moment.
  case wait(Double)
}

/// A routine learned by heart and the same every time, so whoever fights it can learn it too.
struct Dance
{
  var name: String
  /// How far off in meters it starts from, nearest and farthest.
  var from: (near: Double, far: Double)
  /// How close it walks in before the first beat.
  var reach: Double
  var pace = Pace.jog
  var beats: [Beat]
  /// How long she stands open when it is over, which is the other's turn.
  var rest: Double
  var weight = 1.0

  /// Edrath bent over his cane, slow to start and hard to stop, with every blow swung through from one side to the other.
  static let measured = [
    Dance(name: "reaping",
          from: (1.9, 6.5),
          reach: Rite.sweep.reach,
          pace: .walk,
          beats: [
            .strike(.rite(.sweep)),
            .strike(.rite(.back), windup: 0.85),
          ],
          rest: 1.4,
          weight: 2),
    Dance(name: "reaping and fall",
          from: (2.3, 6.5),
          reach: Rite.sweep.reach,
          beats: [
            .strike(.rite(.sweep), windup: 1.1),
            .strike(.rite(.back)),
            .strike(.rite(.fell), windup: 0.7),
          ],
          rest: 1.8,
          weight: 1.6),
    Dance(name: "claws",
          from: (1.9, 5.5),
          reach: Rite.rake.reach,
          beats: [
            .strike(.rite(.rake)),
            .strike(.rite(.sweep), windup: 1.15),
          ],
          rest: 1.3,
          weight: 1.5),
    Dance(name: "long arm",
          from: (3.4, 8),
          reach: Rite.jab.reach,
          pace: .walk,
          beats: [
            .strike(.rite(.jab)),
            .strike(.rite(.jab), windup: 0.7),
          ],
          rest: 1.2,
          weight: 1.5),
    Dance(name: "furrow",
          from: (5, 18),
          reach: Rite.drag.reach,
          pace: .sprint,
          beats: [
            .strike(.rite(.drag)),
            .strike(.rite(.fell), windup: 0.8),
          ],
          rest: 1.7,
          weight: 2.5),
    Dance(name: "under the cane",
          from: (0, 2.3),
          reach: Rite.cuff.reach,
          beats: [
            .strike(.rite(.cuff)),
            .strike(.rite(.back), windup: 0.9),
          ],
          rest: 1.1,
          weight: 2.5),
    Dance(name: "his whole weight",
          from: (0, 6),
          reach: Rite.slam.reach,
          pace: .walk,
          beats: [
            .strike(.rite(.slam)),
          ],
          rest: 1.6,
          weight: 1.2),
    Dance(name: "room to swing",
          from: (0, 3.2),
          reach: 3.2,
          beats: [
            .hop,
            .wait(0.25),
            .strike(.rite(.drag)),
          ],
          rest: 1.6),
  ]

  /// Edrath at his full height, quick on his feet, with nothing left to bend him.
  static let unbound = [
    Dance(name: "long count",
          from: (2.2, 7),
          reach: Rite.sweep.reach,
          beats: [
            .strike(.rite(.sweep)),
            .strike(.rite(.back)),
            .strike(.rite(.sweep), windup: 0.75),
            .strike(.rite(.fell), windup: 0.55),
          ],
          rest: 1.7,
          weight: 2),
    Dance(name: "all the way round",
          from: (2.1, 6),
          reach: Rite.whirl.reach,
          beats: [
            .strike(.rite(.whirl)),
            .strike(.rite(.back), windup: 0.8),
          ],
          rest: 1.4,
          weight: 1.6),
    Dance(name: "down on her",
          from: (6.8, 18),
          reach: Rite.leap.reach,
          pace: .sprint,
          beats: [
            .strike(.rite(.leap)),
            .strike(.rite(.sweep), windup: 0.85),
          ],
          rest: 1.6,
          weight: 3),
    Dance(name: "the litany",
          from: (0, 9),
          reach: 9,
          beats: [
            .hop,
            .strike(.rite(.litany)),
          ],
          rest: 1.4,
          weight: 1.1),
    Dance(name: "held breath",
          from: (2.6, 6),
          reach: Rite.fell.reach,
          beats: [
            .strike(.rite(.fell), windup: 0.5),
            .strike(.rite(.rake)),
            .strike(.rite(.back), windup: 0.7),
          ],
          rest: 1.6,
          weight: 1.5),
    Dance(name: "leave and return",
          from: (0, 3.6),
          reach: 3.6,
          beats: [
            .hop,
            .strike(.rite(.jab)),
            .strike(.rite(.whirl), windup: 0.85),
          ],
          rest: 1.5,
          weight: 1.6),
    Dance(name: "longer arm",
          from: (4, 8.5),
          reach: Rite.jab.reach,
          beats: [
            .strike(.rite(.jab)),
            .strike(.rite(.jab), windup: 0.65),
            .strike(.rite(.sweep)),
          ],
          rest: 1.4,
          weight: 1.5),
  ]
}

/// Plays its routines one after another, keeps its distance between them, and answers what the other does.
final class Mind
{
  private enum Phase
  {
    /// Circles out of reach until it is ready.
    case watching
    /// Walks in for the first beat of a routine.
    case closing(Dance)
    /// In the middle of a routine, at one of its beats.
    case dancing(Dance, beat: Int)
    /// The routine is over and it stands open.
    case resting
  }

  /// How it behaves, apart from its routines.
  struct Temper
  {
    /// The seconds it circles between routines, the least and the most.
    var patience = (0.5, 1.4)
    /// How likely it is to guard, slip or turn a blow aside while it circles.
    var wary = 0.5
    /// How many blows it takes in a row before it springs away.
    var bears = 3
    /// How far away it circles, in meters.
    var distance = 3.9

    /// Edrath never guards or slips a blow. He bears more of them, and springs back once he has had enough.
    static let bowed = Temper(patience: (0.2, 0.7),
                              wary: 0,
                              bears: 4,
                              distance: 5.2)
    static let risen = Temper(patience: (0.1, 0.4),
                              wary: 0,
                              bears: 3,
                              distance: 4.8)
  }

  let me: Fighter
  private let foe: Fighter
  var dances: [Dance]
  var temper: Temper
  private var phase = Phase.watching
  private var clock = 0.0
  private var until = 1.0
  private var turnsAt = 0.0
  private var side = 1.0
  private var last = ""
  /// The attack counted when the beat began, and whether its beat has been asked for yet.
  private var asked = false
  private var began = 0.0
  /// How many attacks it had started when it asked for this beat's.
  private var seenOwn = 0
  private var seen = 0
  private var guardsUntil = 0.0
  private var answer: (ask: Ask, at: Double)?
  private var health = 0.0
  private var taken = 0
  private var takenAt = 0.0

  init(_ me: Fighter,
       against foe: Fighter,
       dances: [Dance],
       temper: Temper = Temper())
  {
    self.me = me
    self.foe = foe
    self.dances = dances
    self.temper = temper
    health = me.health
  }

  /// Whether it is attacking or on its way to attacking.
  var isPressing: Bool
  {
    switch phase
    {
      case .closing,
           .dancing: true
      case .watching,
           .resting: false
    }
  }

  func reset()
  {
    watch(for: 1)
    answer = nil
    guardsUntil = 0
    last = ""
    seen = foe.strikes
    health = me.health
    taken = 0
  }

  /// Returns what it does this frame. `mayPress` is false while others already have their turn.
  func think(_ frame: Frame,
             mayPress: Bool = true) -> Intent
  {
    clock += frame.delta
    var intent = Intent()
    guard !fight.isOver, !foe.isDead else { return intent }

    let toward = level(foe.position - me.position).normalized
    let across = Vec3(toward.z, 0, -toward.x) * side
    let gap = me.gap(to: foe)
    count()

    // Anything that takes the move out of its hands ends the routine.
    switch me.action
    {
      case .opened,
           .reeling,
           .seized,
           .down,
           .rising,
           .staged:
        watch(for: 0.5)
        return intent
      default:
        break
    }

    // An open foe is run down and run through.
    if foe.isOpen(to: me), !me.isBig
    {
      intent.course = toward
      intent.asks = [.light]
      watch(for: 1)
      return intent
    }

    switch phase
    {
      case .watching:
        circle(&intent,
               gap,
               toward,
               across)
        notice(gap)
        if let due = answer, clock >= due.at
        {
          answer = nil
          intent.asks = [due.ask]
          intent.course = due.ask == .roll ? (across - toward * 0.3).normalized : .zero
          return intent
        }
        intent.isGuarding = clock < guardsUntil

        // A flask in reach is never let go by.
        let isDrinking = foe.drinking.map { $0 > 0.2 && $0 < 0.9 } ?? false
        if mayPress,
           clock > until
           || (isDrinking && gap < 11),
           !intent.isGuarding,
           me.action == .free
        {
          choose(gap, isDrinking)
        }

      case let .closing(dance):
        if clock > until { return watched(intent) }

        if gap <= dance.reach || dance.beats.first.map(isEvasive) ?? false
        {
          phase = .dancing(dance, beat: 0)
          asked = false
          began = clock
          return carry(dance,
                       0,
                       intent,
                       gap,
                       toward,
                       across)
        }
        intent.course = toward
        intent.pace = gap > 6 && dance.pace == .jog ? .sprint : dance.pace

      case let .dancing(dance, beat):
        return carry(dance,
                     beat,
                     intent,
                     gap,
                     toward,
                     across)

      case .resting:
        // It holds still and gets its breath back, unless it has had enough.
        if taken >= temper.bears
        {
          taken = 0
          intent.asks = [.roll]
          watch(for: 0.35)
          return intent
        }
        if clock > until { watch(for: Double.random(in: temper.patience.0 ... temper.patience.1)) }
    }

    // It keeps to the ground it guards.
    if let post = me.post, intent.course != .zero
    {
      let out = level(me.position - post.center)
      if out.length > post.radius * meter, intent.course.dot(out) > 0
      {
        side = -side
        intent.course = (toward - out.normalized * 0.6).normalized
      }
    }
    return intent
  }

  // MARK: between routines

  private func watch(for seconds: Double)
  {
    phase = .watching
    until = clock + seconds
  }

  private func watched(_ intent: Intent) -> Intent
  {
    watch(for: 0.3)
    return intent
  }

  private func rest(_ dance: Dance)
  {
    phase = .resting
    until = clock + dance.rest
    taken = 0
  }

  /// Counts blows taken close together, which it only bears so many of.
  private func count()
  {
    if me.health < health
    {
      taken = clock - takenAt < 1.6 ? taken + 1 : 1
      takenAt = clock
    }
    health = me.health
  }

  /// Walks round the other just out of reach, changing its mind about the direction now and then.
  private func circle(_ intent: inout Intent,
                      _ gap: Double,
                      _ toward: Vec3,
                      _ across: Vec3)
  {
    if clock > turnsAt
    {
      side = chance(0.5) ? 1 : -1
      turnsAt = clock + Double.random(in: 1.4 ... 3)
    }
    let drift = clamp((gap - temper.distance) * 0.8, -1, 1.4)
    intent.course = (across + toward * drift).normalized
    intent.pace = gap > temper.distance + 3 ? .jog : .walk
  }

  /// Sees an attack a human moment after it starts and settles on one answer to it.
  private func notice(_ gap: Double)
  {
    guard foe.strikes != seen, let lands = foe.strikesIn else { return }

    seen = foe.strikes
    guard gap < 4, chance(temper.wary) else { return }

    let reaction = Double.random(in: 0.16 ... 0.28)
    let canGuard = me.hold == .both || me.hold == .twoHanded
    switch pick([
      ("guard", canGuard ? 3 : 0),
      ("slip", 2),
      ("parry", canGuard ? 0.7 : 0),
    ])
    {
      case "guard":
        guardsUntil = clock + lands + 0.45
      case "parry":
        answer = (.parry, clock + max(reaction, lands - 0.14 + Double.random(in: -0.05 ... 0.08)))
      case "slip":
        answer = (.roll, clock + max(reaction, lands - 0.16))
      default:
        break
    }
  }

  /// Picks a routine that starts from here, never the one it just did.
  private func choose(_ gap: Double,
                      _ isDrinking: Bool)
  {
    let fitting = dances.filter { gap >= $0.from.near && gap <= $0.from.far && $0.name != last }
    let hurried = isDrinking ? fitting.filter { $0.pace == .sprint } : []
    guard let dance = pick((hurried.isEmpty ? fitting : hurried).map { ($0, $0.weight) }) else { return watch(for: 0.4) }

    last = dance.name
    phase = .closing(dance)
    until = clock + 4
  }

  // MARK: in a routine

  private func isEvasive(_ beat: Beat) -> Bool
  {
    switch beat
    {
      case .hop,
           .slip: true
      case .strike,
           .charge,
           .wait: false
    }
  }

  /// Asks for the beat it is at until it starts, then moves on to the next.
  private func carry(_ dance: Dance,
                     _ beat: Int,
                     _ intent: Intent,
                     _ gap: Double,
                     _ toward: Vec3,
                     _ across: Vec3) -> Intent
  {
    var intent = intent
    guard beat < dance.beats.count
    else
    {
      // The last blow plays out, and then it is the other's turn.
      if me.action == .free || me.isRecovering { rest(dance) }
      return intent
    }

    func next()
    {
      phase = .dancing(dance, beat: beat + 1)
      asked = false
      began = clock
    }

    switch dance.beats[beat]
    {
      case let .strike(strike, windup):
        if asked, me.strikes != seenOwn || me.action == .free && clock - began > 1.2
        {
          next()
          return intent
        }
        // Between blows, it keeps after someone who backs off, and gives up on someone who got well away.
        if me.action == .free
        {
          if gap > strike.reach + 4.2, beat > 0
          {
            rest(dance)
            return intent
          }
          if gap > strike.reach, clock - began < 1.1
          {
            intent.course = toward
            intent.pace = strike == .running ? .sprint : .jog
            return intent
          }
        }
        if me.isReady(for: strike)
        {
          if !asked { seenOwn = me.strikes }
          asked = true
          intent.asks = [.perform(strike, windup: windup)]
        }

      case let .charge(seconds):
        if asked
        {
          // The heavy attack winds up, hangs there and is let go.
          intent.isHolding = clock - began < 0.5 + seconds
          if me.action == .striking(.charged)
            || clock - began > 2.5
            || (me.action == .free && clock - began > 0.5)
          {
            next()
          }
        }
        else if me.isReady(for: .heavy)
        {
          asked = true
          began = clock
          intent.isHolding = true
          intent.asks = [.perform(.heavy, windup: 1)]
        }

      case .hop:
        if asked, me.action == .rolling
        {
          next()
          return intent
        }
        asked = true
        intent.asks = [.roll]

      case .slip:
        if asked, me.action == .rolling
        {
          next()
          return intent
        }
        asked = true
        intent.course = (toward + across * 0.9).normalized
        intent.asks = [.roll]

      case let .wait(seconds):
        if me.action != .free { began = clock }
        if clock - began >= seconds { next() }
    }
    return intent
  }
}

// MARK: - the fight

/// A bar that shows what was just lost for a moment, then drains it away.
struct Drain
{
  private(set) var value = 1.0
  private(set) var trail = 1.0
  /// How much went since the bar last settled.
  private(set) var lost = 0.0
  private var rested = 0.0

  mutating func follow(_ now: Double,
                       _ dt: Double)
  {
    if now < value
    {
      lost += value - now
      rested = 0
    }
    value = now
    rested += dt

    if rested > 0.7 { trail -= 0.7 * dt }
    trail = max(trail, now)
    if rested > 1.6 { lost = 0 }
  }
}

/// Runes in hand, and the ones just won that tick over into them.
struct Purse
{
  private(set) var bank = 0
  /// Runes won and not yet counted in.
  private(set) var pending = 0
  private var rested = 0.0
  private var rate = 0.0
  private var part = 0.0

  mutating func win(_ runes: Int)
  {
    pending += runes
    rested = 0
    rate = max(Double(pending) / 1.1, 60)
  }

  init(holding runes: Int = 0)
  {
    bank = runes
  }

  /// Takes everything out of it.
  mutating func empty() -> Int
  {
    defer { self = Purse() }
    return bank + pending
  }

  /// Pays with what she has, and returns whether that was enough. Runes still being counted in can be spent too.
  mutating func pay(_ runes: Int) -> Bool
  {
    guard bank + pending >= runes else { return false }

    bank += pending - runes
    pending = 0
    return true
  }

  mutating func tick(_ dt: Double)
  {
    rested += dt
    guard pending > 0, rested > 0.05 else { return }

    // It counts up fast and slows into the last few.
    part += max(rate * min(1, Double(pending) / (rate * 0.35)), 24) * dt
    let moved = min(Int(part), pending)
    part -= Double(moved)
    pending -= moved
    bank += moved
  }
}

/// What she has put her runes into, and what the next point costs.
struct Growth
{
  enum Skill: String, CaseIterable
  {
    case vigor = "Vigor"
    case mind = "Mind"
    case endurance = "Endurance"
    case strength = "Strength"

    /// How much one point adds.
    var gain: Double
    {
      switch self
      {
        case .vigor: 8
        case .mind,
             .endurance: 6
        case .strength: 0.06
      }
    }

    var says: String
    {
      switch self
      {
        case .vigor: "How much she can take before she falls"
        case .mind: "The focus that charged blows burn"
        case .endurance: "The stamina to swing, roll and run"
        case .strength: "How hard every blow lands"
      }
    }
  }

  static let start = 10
  var points: [Skill: Int] = [:]

  var level: Int
  {
    1 + points.values.reduce(0, +)
  }

  var cost: Int
  {
    Int(160 * pow(1.14, Double(level - 1)) / 10) * 10
  }

  var might: Double
  {
    1 + added(.strength)
  }

  func added(_ skill: Skill) -> Double
  {
    Double(points[skill] ?? 0) * skill.gain
  }

  func value(_ skill: Skill) -> Int
  {
    Self.start + (points[skill] ?? 0)
  }
}

/// Her rest at the fire, from when she turns to it until she stands again.
struct Camp
{
  enum Step
  {
    /// Puts her weapons away and turns to the fire.
    case turning
    case lowering
    case resting
    case rising
  }

  var step = Step.turning
  /// The seconds she has been in this step.
  var age = 0.0
  let fire: Vec3
  let from: Vec3
  let spot: Vec3
  let turnFrom: Double
  let turnTo: Double
  /// Whether she had something in her hands, which comes out again once she is up.
  let wasArmed: Bool
  var hasTouched = false
  var picked = 0
  /// How far the menu has faded in.
  var shown = 0.0
  /// Whether the stick came back to the middle since it last moved the pick.
  var isStickHome = true
}

// MARK: - cutscenes

/// Returns a spot for the camera and what it looks at, set out from where a fighter stands and faces, in meters.
func view(of fighter: Fighter,
          ahead out: Double,
          left: Double,
          up: Double,
          at height: Double = 1.4) -> (spot: Vec3, mark: Vec3)
{
  let way = ahead(fighter.facing)
  let side = ahead(fighter.facing + 90)
  return (raised(fighter.position + (way * out + side * left) * meter, up), raised(fighter.position, height))
}

/// A run of shots and the things that happen along them.
final class Film
{
  typealias View = () -> (spot: Vec3, mark: Vec3)

  /// Cuts to one view and drifts to another while it lasts.
  struct Shot
  {
    var seconds: Double
    var from: View
    var to: View
  }

  private let shots: [Shot]
  private var events: [(at: Double, act: () -> Void)]
  private let done: () -> Void
  private var age = 0.0
  private var shot = -1
  private var shotAt = 0.0
  private var isDrifting = false
  /// Runs on every frame with the seconds since the film started.
  private let during: ((Double) -> Void)?
  /// What the camera looks at, for the focus to sit on.
  private(set) var mark = Vec3.zero

  init(_ shots: [Shot],
       events: [(at: Double, act: () -> Void)],
       during: ((Double) -> Void)? = nil,
       done: @escaping () -> Void)
  {
    self.shots = shots
    self.during = during
    self.events = events.sorted { $0.at < $1.at }
    self.done = done
  }

  /// Moves it on and returns whether it is still running.
  func run(_ dt: Double) -> Bool
  {
    age += dt
    while let next = events.first, next.at <= age
    {
      events.removeFirst()
      next.act()
    }
    during?(age)
    if shot < 0 || age >= shotAt + shots[shot].seconds
    {
      shotAt = shot < 0 ? 0 : shotAt + shots[shot].seconds
      shot += 1
      guard shot < shots.count
      else
      {
        finish()
        return false
      }

      let cut = shots[shot].from()
      mark = cut.mark
      camera.film(from: cut.spot, at: cut.mark)
      isDrifting = false
    }
    else if !isDrifting
    {
      isDrifting = true
      let end = shots[shot].to()
      mark = end.mark
      camera.film(from: end.spot,
                  at: end.mark,
                  over: shots[shot].seconds)
    }
    return true
  }

  /// Cuts to the end, with everything that was still to happen done.
  func finish()
  {
    events.forEach { $0.act() }
    events = []
    camera.stopFilming()
    done()
  }
}

// MARK: - the stalkers in the cave

/// One of the things that live in the cave, which stands dead still until someone comes near.
final class Stalker
{
  let fighter: Fighter
  private let mind: Mind
  private(set) var isAwake = false
  private var gone = 0.0
  private var isLimp = false
  private var health = Drain()

  /// Whether it is out of the way, as it is when play starts from a place past where it stands.
  private(set) var isPassed = false
  /// where it stood before it was taken away
  private var stand = Vec3.zero

  /// The bar over its head, shown from when it wakes until its last blow has drained away.
  var bar: HUD.Bar?
  {
    guard isAwake || health.trail < 1,
          gone < 1.2,
          fighter.gap(to: hero) < 20
    else { return nil }

    return HUD.Bar(at: raised(fighter.position, 2.05),
                   health.value,
                   trail: health.trail)
  }

  /// What they know, which is short and savage, with a long wind up to read.
  static let dances = [
    Dance(name: "cleave",
          from: (0, 8),
          reach: 2.2,
          pace: .walk,
          beats: [
            .strike(.light(1), windup: 0.55),
          ],
          rest: 1.4,
          weight: 2),
    Dance(name: "back and forth",
          from: (0, 8),
          reach: 2.1,
          beats: [
            .strike(.light(1), windup: 0.7),
            .strike(.light(2), windup: 0.85),
          ],
          rest: 1.7,
          weight: 1.5),
    Dance(name: "rush",
          from: (3.5, 12),
          reach: 3.2,
          pace: .sprint,
          beats: [
            .strike(.running),
          ],
          rest: 1.8),
    Dance(name: "drop",
          from: (0, 6),
          reach: 2.4,
          pace: .walk,
          beats: [
            .strike(.heavy, windup: 0.5),
          ],
          rest: 2,
          weight: 0.8),
  ]

  init(_ path: String)
  {
    fighter = Fighter(path,
                      health: 55,
                      flasks: 0,
                      rank: .foe)
    fighter.worth = 240
    fighter.foe = hero
    mind = Mind(fighter,
                against: hero,
                dances: Self.dances,
                temper: .init(patience: (0.4, 1.8),
                              wary: 0.08,
                              bears: 4,
                              distance: 3.2))
  }

  var isPressing: Bool
  {
    isAwake
      && !fighter.isDead
      && mind.isPressing
  }

  /// Takes it away, or stands it back in its place.
  func pass(_ passed: Bool)
  {
    guard passed != isPassed else { return }

    isPassed = passed
    fighter.entity.isVisible = !passed
    if passed { stand = fighter.entity.home.position }

    // it falls the whole time it is away, so it comes back to where it stood and not to so much above where it is
    fighter.entity.position = passed ? raised(stand, -60) : stand
    fighter.entity.velocity = .zero
  }

  /// What a save keeps of it, which is nothing while it is whole and in its place.
  var kept: Double?
  {
    if isPassed { return Self.passed }

    return fighter.health < fighter.maxHealth ? max(fighter.health, 0) : nil
  }

  private static let passed = -1.0

  /// Goes on as it was when the game was saved.
  func resume(_ kept: Double)
  {
    guard kept > 0
    else
    {
      if kept < 0 { return pass(true) }

      // It has long stopped moving, so only its weight is left for whoever walks into it.
      gone = 5
      isLimp = true
      fighter.stayDown()
      fighter.entity.goLimp()
      return
    }

    fighter.resume(health: kept)
  }

  func update(_ frame: Frame,
              mayPress: Bool)
  {
    guard !isPassed else { return }

    let gap = fighter.gap(to: hero)

    // Far off ones are left alone, so a long cave costs no more than the stretch she is in.
    guard gap < 26 else { return }

    makeWay()
    health.follow(max(fighter.health, 0) / fighter.maxHealth, min(frame.delta, 0.1))
    if fighter.isDead
    {
      gone += frame.delta
      if gone < 5 { fighter.update(Intent(), frame) }

      // It buckles inside its clip, and from there it is dead weight that lies where it falls until she shoves it.
      if !isLimp, fighter.fallen > 0.45
      {
        isLimp = true
        fighter.entity.goLimp()
      }
      return
    }
    // Someone who stays low gets much closer before it notices.
    if !isAwake, gap < (hero.isCrouching ? 2.6 : 7.5) || fighter.health < fighter.maxHealth { isAwake = true }
    if isAwake, gap > 20 || hero.isDead { isAwake = false }
    fighter.update(isAwake && !fight.isDark ? mind.think(frame, mayPress: mayPress) : Intent(), frame)
  }

  /// Hides it while the camera is right up against it, where it would fill the whole view.
  private func makeWay()
  {
    let chest = raised(fighter.position, 1.1)
    let isInTheWay = camera.position.distance(to: chest) / meter < 1
    if fighter.entity.isVisible == isInTheWay { fighter.entity.isVisible = !isInTheWay }
  }

  func reset()
  {
    guard !isPassed else { return }

    isAwake = false
    gone = 0
    health = Drain()
    if isLimp { fighter.entity.goLimp(false) }
    isLimp = false
    fighter.reset()
    mind.reset()
  }
}

// MARK: - the fight

/// The fight as a whole, what it throws and shows over the game, and how it starts over.
final class Fight
{
  var bursts: [Burst] = []
  var rings: [Ring] = []
  var wisps: [Wisp] = []
  var wrecks: [Wreck] = []
  var haven: Rest?
  /// The controller she is played with, or nil while none is connected.
  private var pad: Pad?
  /// Everyone who can be struck, with Edrath first.
  private(set) var foes: [Fighter] = []
  private(set) var stalkers: [Stalker] = []
  private(set) var isEngaged = false
  private(set) var isOver = false
  private(set) var isLocked = false
  /// Where she last stood on something, and how high she was a frame ago.
  private var footing: Vec3?
  private var height = 0.0
  /// The seconds since the one she is locked on to died, and since she last had it in sight.
  private var mourned = 0.0
  private var unseen = 0.0
  /// Whether the right stick came back to the middle since the last flick, and the seconds before the next one counts.
  private var isStickHome = true
  private var flickRest = 0.0
  /// How far the mouse went to the right just now, in points, which fades quickly.
  private var swipe = 0.0
  private(set) var film: Film?
  private var isUnbound = false
  /// Whether she has been met before, in which case the meeting is not shown again.
  private var hasMet = false
  private var hasWon = false
  private var clock = 0.0
  /// How many blows in a row she has turned aside at the right moment, and the seconds since the last.
  private var streak = 0
  private var streakRest = 0.0
  /// The blow no guard stops that is on its way, and when its warning goes out.
  private var warning: (rite: Rite, until: Double)?
  /// How hard the wind was last told to blow.
  private var wind = -1.0
  /// The seconds since the fight ended.
  private var since = 0.0
  private var tint = 0.0
  private var tintColor = Vec3(0.8, 0.05, 0.02)
  private var curtain = 0.0
  /// How black the screen is. Past one it waits a moment more, so the places around her can start to come in.
  private var dark = 1.25
  /// How high on her foe the lock on dot sits, eased so it never jolts with her chest.
  private var markHeight: Double?
  private var heroHealth = Drain()
  private var heroFocus = Drain()
  private var heroStamina = Drain()
  private var rivalHealth = Drain()
  private var purse = Purse()
  /// The big words across the middle, and how far they have faded in.
  private var banner: HUD.Banner?
  private var lastBanner: HUD.Banner?
  private var bannerShown = 0.0
  /// The seconds until the words over her rest fade, and whether they were shown before.
  private var resting = 0.0
  private var hasKept = false
  /// Her rest at the fire, or nil while she is on her feet.
  private var camp: Camp?
  /// What she could take or do where she stands, kept while it fades out.
  private var prompted: HUD.Notice?
  private var promptShown = 0.0
  /// The last thing she picked up and the seconds since.
  private var found: (item: HUD.Notice, age: Double)?
  /// Whether she is in the hall, with everything outside put away.
  private(set) var isInside = false
  /// Whether the open country and the hall are in the scene, which they are from a little before she could see them.
  private var hasOutside = false
  private var hasHall = false
  /// How far her eyes have adjusted to the light outside the cave, as last sent.
  private var eyes = -1.0
  /// What plays under the game now.
  private var score: Score?
  private let fog = game["/World/FogGate"]
  /// The wall in the fog that nobody walks through, and where it stands.
  private let shut = game["/World/FogGate/Shut"]
  private var shutHome = Vec3.zero
  /// Runes left where she fell.
  private var stain: (runes: Int, at: Vec3, glowed: Double)?

  /// The wind dies down in the shelter of the rock and rises as she comes out into the court. It is sent only when it
  /// changes enough to see.
  private func weather()
  {
    let deep = hero.position.z / meter
    let out = isInside
      ? 0
      : 1 - min(max((deep - Tuning.mouth.lowerBound) / (Tuning.mouth.upperBound - Tuning.mouth.lowerBound), 0), 1)
    let strength = Tuning.caveWind + (Tuning.courtWind - Tuning.caveWind) * out
    guard abs(strength - wind) > 0.02 else { return }

    wind = strength
    game.setWind(strength)
  }

  /// Lets her eyes adjust on the way out of the cave, and leaves out whatever she can't see from where she is.
  private func adjust()
  {
    let along = hero.position.z / meter
    if hasWon, film == nil, isInside != (along < Place.gate.z) { enter(!isInside) }
    stream(along)
    guard !isInside else { return }

    if along < Tuning.mouth.lowerBound, film == nil, !hasWon { play(.night) }
    else if along > Tuning.mouth.upperBound { play(.cave) }

    let share = clamp((Place.dusk.upperBound - along) / (Place.dusk.upperBound - Place.dusk.lowerBound), 0, 1)
    guard abs(share - eyes) > 0.004 || (share != eyes && (share == 0 || share == 1)) else { return }

    eyes = share
    game.useSettings("/Render/Cave",
                     toward: "/Render/Settings",
                     by: share)
  }

  private func play(_ next: Score)
  {
    guard next != score else { return }

    score = next
    next.play()
  }

  /// Brings the next place in while she still can't see it, and puts away the ones she has left behind. Each comes in
  /// earlier than it goes out again, so pacing over a line never builds anything twice.
  private func stream(_ along: Double)
  {
    let toGate = along - Place.gate.z
    hasOutside = isInside
      ? hasWon && toGate > (hasOutside ? -22 : -16)
      : along < (hasOutside ? Place.deep.upperBound : Place.deep.lowerBound)
    hasHall = isInside || toGate < (hasHall ? 30 : 24)
    game["/World/Outside"].isVisible = hasOutside
    game["/World/Cave"].isVisible = !isInside || hasOutside
    game["/World/Hall"].isVisible = hasHall

    // The night outside the hall's door is a dark card, which would cover the fog from out here.
    game["/World/Hall/Room/Geometry/Dark"].isVisible = isInside
  }

  /// Moves her into the hall, or out of it again.
  private func enter(_ inside: Bool)
  {
    isInside = inside
    stream(hero.position.z / meter)

    // The hall looks empty until he has come down into it once.
    rival.entity.isVisible = inside && hasMet
    haven?.entity.isVisible = !inside
    if inside { game.useSettings("/Render/Hall") } else { eyes = -1 }
  }

  /// Finds everyone the scene has put in the way.
  func muster()
  {
    shutHome = shut.home.position
    enter(hero.position.z / meter < Place.gate.z)
    if isInside { play(.hush) }
    stalkers = (0 ..< 32)
      .map { "/World/Stalkers/S\($0)" }
      .filter { scene[$0] != nil }
      .map(Stalker.init)

    foes = [rival] + stalkers.map(\.fighter)
    rival.post = (rival.entity.home.position, 14)
    if game.values[Kept.runes] != nil { return resume() }

    // The cave runs down to its mouth, so whatever stands above her when play starts is behind her already.
    for stalker in stalkers
    {
      stalker.pass(stalker.fighter.position.z > hero.position.z + meter)
    }
    stage()
  }

  /// Bows him over his cane where he waits for her, as still as the statues along the wall.
  private func stage()
  {
    rival.pose("descend",
               fade: 0,
               speed: 0.0001)
    rival.entity.isVisible = false
    rival.entity.isSolid = false
  }

  // MARK: saved games

  /// The names of the numbers that a saved game keeps. Skills, stalkers and wrecks go by names of their own.
  private enum Kept
  {
    static let runes = "runes"
    static let health = "health"
    static let focus = "focus"
    static let flasks = "flasks"
    static let hasMet = "met Edrath"
    static let hasWon = "beat Edrath"
    static let isUnbound = "unbound Edrath"
    static let rival = "Edrath's health"
    static let hasKept = "kept the hour"
    static let restYaw = "rest yaw"
    static let lost = "lost runes"

    static func skill(_ skill: Growth.Skill) -> String
    {
      skill.rawValue.lowercased()
    }

    static func stalker(_ number: Int) -> String
    {
      "stalker \(number)"
    }

    static func wreck(_ wreck: Wreck) -> String
    {
      "broke " + wreck.name
    }

    /// A place, as a number for each axis.
    static func place(_ name: String,
                      _ at: Vec3) -> [String: Double]
    {
      [
        name + " x": at.x,
        name + " y": at.y,
        name + " z": at.z,
      ]
    }

    static func place(_ name: String) -> Vec3
    {
      Vec3(number(name + " x"), number(name + " y"), number(name + " z"))
    }

    static func number(_ name: String) -> Double
    {
      game.values[name, default: 0]
    }

    static func says(_ name: String) -> Bool
    {
      number(name) != 0
    }
  }

  /// Writes down what she has won and lost so far, which every save of the game takes along.
  private func remember()
  {
    let carried = wisps.reduce(0) { $0 + $1.runes }
    var now = [
      Kept.runes: Double(purse.bank + purse.pending + carried),
      Kept.health: hero.health,
      Kept.focus: hero.focus,
      Kept.flasks: Double(hero.flasks),
      Kept.hasMet: hasMet ? 1 : 0,
      Kept.hasWon: hasWon ? 1 : 0,
      Kept.isUnbound: isUnbound ? 1 : 0,
      Kept.rival: rival.health,
      Kept.hasKept: hasKept ? 1 : 0,
    ]
    for skill in Growth.Skill.allCases
    {
      now[Kept.skill(skill)] = Double(hero.growth.points[skill] ?? 0)
    }
    if let home = hero.home
    {
      now.merge(Kept.place("rest", home.position)) { $1 }
      now[Kept.restYaw] = home.rotation.y
    }
    if let stain
    {
      now[Kept.lost] = Double(stain.runes)
      now.merge(Kept.place(Kept.lost, stain.at)) { $1 }
    }
    for (i, stalker) in stalkers.enumerated()
    {
      now[Kept.stalker(i)] = stalker.kept
    }
    for wreck in wrecks where wreck.isBroken
    {
      now[Kept.wreck(wreck)] = 1
    }
    if now != game.values { game.values = now }
  }

  /// Goes on from a saved game, with everything she had won and lost by then.
  private func resume()
  {
    var growth = Growth()
    for skill in Growth.Skill.allCases
    {
      growth.points[skill] = Int(Kept.number(Kept.skill(skill)))
    }
    hero.resume(growth,
                health: Kept.number(Kept.health),
                focus: Kept.number(Kept.focus),
                flasks: Int(Kept.number(Kept.flasks)))
    hero.rest(at: Kept.place("rest"),
              facing: Kept.number(Kept.restYaw))
    purse = Purse(holding: Int(Kept.number(Kept.runes)))
    hasKept = Kept.says(Kept.hasKept)
    if Kept.says(Kept.lost) { stain = (Int(Kept.number(Kept.lost)), Kept.place(Kept.lost), 0) }

    for (i, stalker) in stalkers.enumerated()
    {
      if let kept = game.values[Kept.stalker(i)] { stalker.resume(kept) }
    }
    for wreck in wrecks where Kept.says(Kept.wreck(wreck))
    {
      wreck.stayBroken()
    }

    hasMet = Kept.says(Kept.hasMet)
    hasWon = Kept.says(Kept.hasWon)
    resumeRival()
    enter(isInside)

    // She had fallen already, so she wakes where she last rested.
    if hero.health <= 0 { restart() }
  }

  /// Has Edrath as he was: silent, waiting to be met, or in the middle of the fight.
  private func resumeRival()
  {
    if hasWon
    {
      rival.stand(tall: true)
      rival.stayDown()
      fog.isVisible = false
      shut.position = raised(shutHome, -40)
      return
    }
    guard hasMet else { return stage() }

    rival.resume(health: Kept.number(Kept.rival))
    isUnbound = Kept.says(Kept.isUnbound)
    guard isUnbound else { return }

    rival.stand(tall: true)
    mind.dances = Dance.unbound
    mind.temper = .risen
  }

  /// Sends runes floating out of `point` to her, shared between `count` wisps that leave one after another.
  private func release(_ runes: Int,
                       from point: Vec3,
                       count: Int)
  {
    let free = wisps.filter { $0.runes == 0 }.prefix(min(count, runes))
    guard !free.isEmpty
    else
    {
      purse.win(runes)
      return
    }

    var left = runes
    for (i, wisp) in free.enumerated()
    {
      let share = left / (free.count - i)
      left -= share
      wisp.release(share,
                   from: point,
                   delay: Double(i) * 0.09)
    }
  }

  /// Lets the few runes in a broken urn out.
  func spill(_ runes: Int,
             from point: Vec3)
  {
    release(runes,
            from: point,
            count: 1)
  }

  /// Breaks whatever a swing passes through.
  func breakThrough(with now: [Edge],
                    from last: [Edge],
                    by fighter: Fighter)
  {
    for wreck in wrecks where !wreck.isBroken
      && level(wreck.entity.position - fighter.position).length / meter < 5
    {
      for (i, edge) in now.enumerated()
      {
        let was = i < last.count ? last[i] : edge
        guard Shape.struck([wreck.limb],
                           from: was,
                           to: edge) != nil else { continue }

        let swept = level(edge.tip - was.tip).normalized
        smash(wreck, swept * 2.6 + ahead(fighter.facing) * 1.4)
        break
      }
    }
  }

  /// Breaks whatever someone rolls or charges into.
  private func breakPast(_ fighter: Fighter)
  {
    guard !fighter.isDead, let charge = fighter.charge else { return }

    let way = charge.normalized
    for wreck in wrecks where !wreck.isBroken && wreck.isTouched(from: fighter.position)
    {
      guard way.dot(level(wreck.entity.position - fighter.position).normalized) > -0.1 else { continue }

      smash(wreck, way * min(charge.length, 6) * 0.75)
      if fighter.isPlayer { game.shake(0.12) }
    }
  }

  /// Breaks it, and whatever stood on it comes down with it.
  private func smash(_ wreck: Wreck,
                     _ push: Vec3)
  {
    wreck.smash(push)
    for other in wrecks where !other.isBroken && other.rests(on: wreck)
    {
      other.smash(push * 0.5)
    }
  }

  /// She turns to the fire to rest at it, just far enough off to stretch a leg out beside it.
  private func rest(at fire: Vec3)
  {
    lock(nil)
    let away = level(hero.position - fire).normalized
    let spot = fire + away * (1.45 * meter)
    camp = Camp(fire: fire,
                from: hero.position,
                spot: Vec3(spot.x, hero.position.y, spot.z),
                turnFrom: hero.facing,
                turnTo: yaw(toward: away * -1),
                wasArmed: hero.putAway())
    hero.pose("idleBare",
              fade: 0.3,
              loop: true,
              held: false)
  }

  /// Her hand reaches the fire, which makes her whole and wakes everything she put down. She comes back here from now on.
  private func touch(_ fire: Vec3)
  {
    hero.restore()
    hero.rest(at: fire + Vec3(-1.2, 0, -0.4) * meter,
              facing: 180)
    for stalker in stalkers
    {
      stalker.pass(false)
      stalker.reset()
    }
    wrecks.forEach { $0.mend() }
    throwOut(.embers, at: raised(fire, 0.7))
    Noise.bell.play(at: fire,
                    volume: 0.35,
                    pitch: 1.5)
    guard !hasKept else { return }

    hasKept = true
    banner = HUD.Banner("THE HOUR IS KEPT",
                        color: Vec3(0.95, 0.72, 0.32))
    resting = 2.2
  }

  /// Carries her rest along, from the turn to the fire through the menu until she has her feet under her again.
  private func keepCamp(_ frame: Frame,
                        _ dt: Double)
  {
    guard var now = camp else { return }

    now.age += dt
    switch now.step
    {
      case .turning:
        let t = clamp(now.age / 0.45, 0, 1)
        let eased = t * t * (3 - 2 * t)
        if t < 1 || hero.position != now.spot
        {
          hero.entity.place(at: mix(now.from, now.spot, eased),
                            rotation: Vec3(0, now.turnFrom + angle(from: now.turnFrom,
                                                                   to: now.turnTo) * eased, 0))
        }
        // Her hands are free before she holds one out to the fire.
        if now.age > (now.wasArmed ? 0.95 : 0.5)
        {
          now.step = .lowering
          now.age = 0
          hero.pose("restDown",
                    fade: 0.3,
                    held: false)
          watch(now)
        }
      case .lowering:
        if now.age > 1.1, !now.hasTouched
        {
          now.hasTouched = true
          touch(now.fire)
        }
        if now.age > 3.3 { now.shown = min(now.shown + dt / 0.6, 1) }
        if now.age > 3.85
        {
          now.step = .resting
          now.age = 0
          hero.pose("rest",
                    fade: 0.4,
                    loop: true,
                    held: false)
        }
      case .resting:
        now.shown = min(now.shown + dt / 0.6, 1)
        if choose(frame, &now)
        {
          now.step = .rising
          now.age = 0
          hero.pose("restUp",
                    fade: 0.2,
                    held: false)
          camera.stopFilming(over: 2.1)
        }
      case .rising:
        now.shown = max(now.shown - dt / 0.35, 0)
        if now.age > 2.05
        {
          camp = nil
          if now.wasArmed { hero.takeOut() }
          hero.leaveStage()
          return
        }
    }
    camp = now
  }

  /// Glides the camera round to the open side of the fire, with room for the menu on the left of her.
  private func watch(_ camp: Camp)
  {
    let toFire = ahead(camp.turnTo)
    let side = ahead(camp.turnTo + 90)
    let spots = [
      side,
      side * -1,
    ].map { camp.spot + (toFire * 1.1 + $0 * 3.1) * meter }
    let spot = spots.min { abs($0.x) < abs($1.x) } ?? spots[0]
    let mark = camp.spot + toFire * (0.65 * meter)
    let look = level(mark - spot).normalized
    let left = Vec3(look.z, 0, -look.x)
    camera.film(from: raised(spot, 1.05),
                at: raised(mark + left * (0.75 * meter), 0.62),
                over: 3)
  }

  /// Moves the pick up and down and carries out what is chosen. Returns whether she gets up.
  private func choose(_ frame: Frame,
                      _ camp: inout Camp) -> Bool
  {
    let count = Growth.Skill.allCases.count + 1
    let stick = frame.pad?.left.y ?? 0
    if abs(stick) < 0.35 { camp.isStickHome = true }
    var move = 0
    if frame.wasPressed(.up)
      || frame.wasPressed(.w)
      || frame.wasPressed(.padUp)
    {
      move = -1
    }
    if frame.wasPressed(.down)
      || frame.wasPressed(.s)
      || frame.wasPressed(.padDown)
    {
      move = 1
    }
    if camp.isStickHome, abs(stick) > 0.6
    {
      camp.isStickHome = false
      move = stick > 0 ? -1 : 1
    }
    camp.picked = (camp.picked + move + count) % count

    if frame.wasPressed(.padSouth) { return true }

    guard frame.wasPressed(.enter)
      || frame.wasPressed(.e)
      || frame.wasPressed(.padEast) else { return false }
    guard camp.picked < count - 1 else { return true }

    if purse.pay(hero.growth.cost)
    {
      hero.grow(Growth.Skill.allCases[camp.picked])
      throwOut(.embers, at: raised(camp.fire, 0.6))
      Noise.bell.play(at: camp.fire,
                      volume: 0.25,
                      pitch: 1.9)
    }
    return false
  }

  /// What the menu shows while she rests, or nil while it is away.
  private var menu: HUD.Menu?
  {
    guard let camp, camp.shown > 0 else { return nil }

    let growth = hero.growth
    let canPay = purse.bank + purse.pending >= growth.cost
    let skills = Growth.Skill.allCases
    let isLeaving = camp.picked == skills.count
    return HUD.Menu("Level Up",
                    subtitle: "Level \(growth.level)   ·   \(growth.cost) runes for the next",
                    rows: skills.map
                    {
                      HUD.Menu.Row($0.rawValue,
                                   value: "\(growth.value($0))",
                                   next: "\(growth.value($0) + 1)",
                                   isOpen: canPay)
                    } + [HUD.Menu.Row("Get Up")],
                    picked: camp.picked,
                    note: isLeaving ? "Back to the road" : skills[camp.picked].says,
                    shown: camp.shown)
  }

  /// A wisp has reached her, and what it carried goes in her purse.
  func gather(_ wisp: Wisp)
  {
    purse.win(wisp.spend())
  }

  /// One of them has fallen.
  func fell(_ fighter: Fighter)
  {
    guard !isOver else { return }

    if !fighter.isPlayer
    {
      release(fighter.worth,
              from: raised(fighter.position, 0.7),
              count: fighter === rival ? 12 : 5)
      throwOut(.embers, at: raised(fighter.position, 1.1))
    }
    guard fighter === hero || fighter === rival
    else
    {
      return
    }

    isOver = true
    since = 0
    lock(nil)
    game.hitStop(0.35,
                 scale: 0.12,
                 ease: 0.6)
    guard fighter === rival
    else
    {
      let runes = purse.empty() + wisps.map { $0.spend() }.reduce(0, +)
      stain = runes > 0 ? (runes, footing ?? hero.position, 0) : nil
      score = nil
      game.endMusic(fade: 2.5)
      Noise.bell.play(volume: 0.8, pitch: 0.7)
      banner = HUD.Banner("YOU DIED",
                          color: Vec3(0.55, 0.07, 0.06))
      return
    }

    hasWon = true
    fog.isVisible = false
    shut.position = raised(shutHome, -40)
    showEnd()
  }

  // MARK: cutscenes

  /// She lays a hand on the fog and pushes through, and the hall is there on the other side.
  private func showCrossing()
  {
    lock(nil)
    shut.position = raised(shutHome, -40)
    hero.entity.place(at: Place.line(Place.before),
                      rotation: Vec3(0, 180, 0))
    hero.pose("throughFog", fade: 0.12)
    let mist = raised(Place.line(0.5), 1.4)
    film = Film([
      .init(seconds: 2.45,
            from: { (raised(Place.line(3.9), 1.75) + Vec3(1.15, 0, 0) * meter, raised(Place.line(0.4), 1.5)) },
            to: { (raised(Place.line(3.1), 1.65) + Vec3(0.85, 0, 0) * meter, raised(Place.line(0), 1.5)) }),
      .init(seconds: 2.05,
            from: { (raised(Place.line(-4.6), 1.35) + Vec3(-1.3, 0, 0) * meter, raised(Place.line(-0.7), 1.35)) },
            to: { (raised(Place.line(-5.2), 1.45) + Vec3(-1.1, 0, 0) * meter, raised(Place.line(-1.2), 1.35)) }),
    ],
    events: [
      (0.85, { [self] in
        Noise.fog.play(at: mist)
        throwOut(.embers, at: mist)
      }),
      (2.45, { [self] in
        enter(true)
        play(.hush)
      }),
      (3.0, { [self] in throwOut(.embers, at: raised(Place.line(-0.5), 1.3)) }),
    ],
    done: { [self] in
      film = nil
      hero.entity.place(at: Place.line(Place.after),
                        rotation: Vec3(0, 180, 0))
      shut.position = shutHome
      hero.leaveStage()
    })
  }

  /// The hall is empty. Something taps on the stone high above her, she looks up into the dark, and he comes down out of
  /// it onto his cane.
  private func showMeeting()
  {
    lock(nil)
    let spot = rival.position
    let above = raised(spot, Self.perch)
    let falls = 6.4
    let lands = falls + (Windows.of("descend", "land", in: rival.rig)?.from ?? 1.24)
    hero.face(spot)
    rival.face(hero.position)
    hero.pose("idle", loop: true)

    /// A view of the floor he comes down on, which stays there while he is still in the air.
    func floor(_ out: Double,
               _ left: Double,
               _ up: Double,
               at height: Double) -> (spot: Vec3, mark: Vec3)
    {
      let way = ahead(rival.facing)
      let side = ahead(rival.facing + 90)
      return (raised(spot + (way * out + side * left) * meter, up), raised(spot, height))
    }

    film = Film([
      // her back, small in the empty hall
      .init(seconds: 2.8,
            from: { (view(of: hero, ahead: -4.2, left: 1.1, up: 0.8).spot, raised(spot, 2.4)) },
            to: { (view(of: hero, ahead: -3.2, left: 0.9, up: 1.0).spot, raised(spot, 3.4)) }),
      // her face, as she looks up
      .init(seconds: 1.8,
            from: { view(of: hero, ahead: 1.5, left: -0.75, up: 1.3, at: 1.52) },
            to: { view(of: hero, ahead: 1.25, left: -0.65, up: 1.2, at: 1.58) }),
      // up the piers into the dark, where nothing moves until he is already falling
      .init(seconds: 2.6,
            from: { (view(of: hero, ahead: 1.2, left: 1.8, up: 0.35).spot, raised(spot, 8.5)) },
            to: { (view(of: hero, ahead: 1.4, left: 1.7, up: 0.35).spot, raised(spot, 6.5)) }),
      // down on the floor, where he lands
      .init(seconds: 2.2,
            from: { floor(7.4, 2.5, 0.4, at: 2.4) },
            to: { floor(7.0, 2.3, 0.45, at: 1.5) }),
      // the hood that lifts out of the cloak
      .init(seconds: 3.0,
            from: { floor(4.6, -1.5, 0.9, at: 1.7) },
            to: { floor(5.6, -1.0, 0.8, at: 2.5) }),
    ],
    events: [
      (0.9, { [self] in tap(at: above, 0.35) }),
      (1.7, { [self] in tap(at: above, 0.5) }),
      (3.0, { [self] in tap(at: above, 0.8) }),
      (falls, { [self] in
        rival.pose("descend", fade: 0)
        rival.entity.isVisible = true
        Noise.swing(isHeavy: true).play(at: above, pitch: 0.55)
      }),
      (lands, { [self] in
        play(.swell)
        game.hitStop(0.12,
                     scale: 0.05,
                     ease: 0.3)
        crash(at: spot, isGreat: true)
      }),
    ],
    during: { age in
      guard age >= falls, age < lands + 0.1 else { return }

      // He drops from rest, and is on the floor when his clip lands.
      let gone = clamp((age - falls) / (lands - falls), 0, 1)
      rival.entity.position = raised(spot, Self.perch * (1 - gone * gone))
    },
    done: { [self] in
      rival.entity.position = spot
      rival.entity.isVisible = true
      rival.entity.isSolid = true
      rival.leaveStage()
      rival.face(hero.position)
      engage()
    })
  }

  /// How high over the floor he waits for her, in meters.
  private static let perch = 13.0

  /// His cane on the stone somewhere above.
  private func tap(at point: Vec3,
                   _ weight: Double)
  {
    Noise.slam.play(at: point,
                    volume: weight,
                    pitch: 1.5)
    Noise.bell.play(at: point,
                    volume: 0.4 * weight,
                    pitch: 0.5)
    game.shake(0.12 * weight)
  }

  private func engage()
  {
    film = nil
    if !hasMet { hero.rest(at: Place.line(5), facing: 180) }
    if !isUnbound { play(hasMet ? .again : .fight) }
    hasMet = true
    isEngaged = true
    hero.leaveStage()
    mind.reset()
    lock(rival)
  }

  /// At half his health he goes down on a knee, and stands up with all four arms open.
  private func showUnbinding()
  {
    isUnbound = true
    warning = nil
    lock(nil)
    play(.breakdown)

    // Both go to the middle of the hall, where there is room for his other arms to open.
    let middle = Place.line(-25.5)
    rival.entity.place(at: middle, rotation: .zero)
    hero.entity.place(at: middle + Vec3(0, 0, 7) * meter,
                      rotation: Vec3(0, 180, 0))
    hero.pose("idle", loop: true)
    rival.pose("breaking", fade: 0.15)
    let crack: (Double) -> Void =
    { [self] weight in
      Noise.shatter.play(at: raised(middle, 2.5),
                         volume: weight,
                         pitch: 0.6)
      game.shake(0.2 + 0.3 * weight)
    }
    film = Film([
      .init(seconds: 1.8,
            from: { view(of: rival, ahead: 4.6, left: 1.7, up: 0.7, at: 1.8) },
            to: { view(of: rival, ahead: 3.7, left: 1.4, up: 0.6, at: 1.5) }),
      .init(seconds: 2.1,
            from: { view(of: rival, ahead: 3.0, left: -2.1, up: 1.3, at: 1.7) },
            to: { view(of: rival, ahead: 3.5, left: -1.9, up: 1.0, at: 1.8) }),
      .init(seconds: 1.9,
            from: { view(of: rival, ahead: 5.4, left: 2.2, up: 0.5, at: 1.3) },
            to: { view(of: rival, ahead: 5.0, left: 1.6, up: 0.45, at: 1.5) }),
      .init(seconds: 2.7,
            from: { view(of: rival, ahead: 4.0, left: -1.1, up: 0.4, at: 1.8) },
            to: { view(of: rival, ahead: 5.4, left: -0.6, up: 0.45, at: 2.4) }),
    ],
    events: [
      (0.7, { [self] in quake(at: middle) }),
      (1.6, { crack(0.35) }),
      (2.3, { crack(0.6) }),
      (3.1, { [self] in
        rival.stand(tall: true)
        flash(Vec3(0.85, 0.8, 1), 0.5)
        crash(at: middle, isGreat: true)
        Noise.shatter.play(at: raised(middle, 2), pitch: 0.7)
        Noise.bell.play(pitch: 0.5)
      }),
      (6.4, { [self] in
        ring(at: middle)
        Noise.bell.play(pitch: 0.75)
        game.shake(0.55)
        play(.climax)
      }),
    ],
    done: { [self] in
      // Skipping ahead skips what brings the music in as well.
      play(.climax)
      mind.dances = Dance.unbound
      mind.temper = .risen
      rival.leaveStage()
      engage()
    })
  }

  /// He lets himself down at last, and what burned in him goes out.
  private func showEnd()
  {
    let last = rival.position
    play(.ending)
    film = Film([
      .init(seconds: 3.4,
            from: { view(of: rival, ahead: 4.8, left: 2.2, up: 0.7, at: 2.1) },
            to: { view(of: rival, ahead: 4.2, left: 2.8, up: 0.5, at: 1.1) }),
      .init(seconds: 2.0,
            from: { view(of: hero, ahead: 1.6, left: -0.7, up: 1.35, at: 1.5) },
            to: { view(of: hero, ahead: 2.0, left: -0.5, up: 1.4, at: 1.5) }),
      .init(seconds: 4.2,
            from: { (raised(last, 1.9) + ahead(hero.facing) * -5.2 * meter, raised(last, 0.7)) },
            to: { (raised(last, 4.6) + ahead(hero.facing) * -8 * meter, raised(last, 1.4)) }),
    ],
    events: [
      (1.5, { [self] in throwOut(.embers, at: raised(last, 0.4)) }),
      (4.9, { [self] in
        throwOut(.embers, at: raised(last, 0.3))
        Noise.bell.play()
        banner = HUD.Banner("THE VICAR IS SILENT",
                            color: Vec3(0.86, 0.74, 0.48))
      }),
      (6.2, { [self] in throwOut(.embers, at: raised(last, 0.6)) }),
      (7.4, { [self] in throwOut(.embers, at: raised(last, 1.0)) }),
    ],
    done: { [self] in
      film = nil
      banner = nil
    })
  }

  // MARK: feedback

  /// Whether anyone who would hurt her is about.
  var isPressed: Bool
  {
    isEngaged
      || isLocked
      || stalkers.contains { $0.isAwake && !$0.fighter.isDead && $0.fighter.gap(to: hero) < 10 }
  }

  /// An attack turned aside by a parry.
  func parried(at point: Vec3)
  {
    ring(at: point,
         volume: 1)
    game.hitStop(0.14,
                 scale: 0.02,
                 ease: 0.3)
    game.shake(0.3)
    game.punch(0.7)
    flash(Vec3(1, 0.86, 0.6), 0.16)
    throwOut(.parry, at: point)
    Noise.slam.play(at: point,
                    volume: 0.45,
                    pitch: 0.7)
  }

  /// The ring of a blow turned aside, which goes up a step with each one in a row.
  private func ring(at point: Vec3,
                    volume: Double)
  {
    streak = streakRest < 4 ? streak + 1 : 1
    streakRest = 0
    Noise.parry.play(at: point,
                     volume: volume,
                     pitch: 1 + 0.07 * Double(min(streak - 1, 6)))
    Noise.clash.play(at: point,
                     volume: 0.6 * volume,
                     pitch: 0.85)
  }

  /// The light along a blade that is about to fall.
  func glinted(at point: Vec3)
  {
    throwOut(.glint, at: point)
    Noise.parry.play(at: point,
                     volume: 0.16,
                     pitch: 1.9)
  }

  /// A blow slipped in a roll.
  func slipped(at point: Vec3)
  {
    game.hitStop(0.1,
                 scale: 0.3,
                 ease: 0.22)
    Noise.swing(isHeavy: true).play(at: point,
                                    volume: 0.9,
                                    pitch: 0.7)
  }

  /// The blow that fells someone.
  func finished(at point: Vec3)
  {
    game.hitStop(0.16,
                 scale: 0.04,
                 ease: 0.45)
    game.shake(0.45)
    game.punch(0.8)
    throwOut(.heavy, at: point)
    Noise.hit(isHeavy: true).play(at: point, pitch: 0.8)
    Noise.slam.play(at: point,
                    volume: 0.5,
                    pitch: 0.75)
  }

  /// A blow caught on a guard.
  func clashed(at point: Vec3,
               strength: Double,
               isPerfect: Bool)
  {
    game.hitStop(isPerfect ? 0.1 : 0.03 + 0.03 * strength,
                 scale: 0.04,
                 ease: isPerfect ? 0.2 : 0.06)
    game.shake(isPerfect ? 0.25 : 0.08 + 0.16 * strength)
    throwOut(isPerfect ? .parry : .block, at: point)
    if isPerfect
    {
      // A perfect guard rings where a plain one thuds, so she hears it without looking.
      flash(Vec3(1, 0.9, 0.75), 0.1)
      game.punch(0.45)
      ring(at: point,
           volume: 0.9)
    }
    else
    {
      Noise.block.play(at: point, volume: 0.6 + 0.4 * strength)
      Noise.clash.play(at: point,
                       volume: 0.25 + 0.3 * strength,
                       pitch: 0.9)
    }
  }

  /// A blow that got through.
  func bled(at point: Vec3,
            strength: Double,
            isPlayer: Bool)
  {
    game.hitStop(0.05 + 0.07 * strength,
                 scale: 0.04,
                 ease: 0.05 + 0.12 * strength)
    game.shake(isPlayer ? 0.16 + 0.36 * strength : 0.06 + 0.26 * strength)
    if isPlayer
    {
      streak = 0
      flash(Vec3(0.8, 0.05, 0.02), 0.15 + 0.3 * strength)
    }
    else { game.punch(0.15 + 0.4 * strength) }
    throwOut(strength > 0.75 ? .heavy : .hit, at: point)
    Noise.hit(isHeavy: strength > 0.6).play(at: point, volume: 0.7 + 0.3 * strength)
    if strength > 0.6
    {
      Noise.slam.play(at: point,
                      volume: 0.4,
                      pitch: 0.8)
    }
  }

  func impact(at point: Vec3,
              strength: Double)
  {
    game.hitStop(0.08 + 0.1 * strength,
                 scale: 0.03,
                 ease: 0.25)
    game.shake(0.2 + 0.4 * strength)
    game.punch(0.8 * strength)
    throwOut(.heavy, at: point)
    Noise.hit(isHeavy: true).play(at: point, pitch: 0.9)
  }

  /// Edrath's posture is spent, and whatever heavy lands next breaks it.
  func hung(_ fighter: Fighter)
  {
    let point = raised(fighter.position, 2)
    throwOut(.opening, at: point)
    Noise.bell.play(at: point,
                    volume: 0.7,
                    pitch: 1.5)
  }

  /// Warns of a blow that no guard stops.
  func warn(of strike: Strike)
  {
    guard case let .rite(rite) = strike else { return }

    warning = (rite, clock + 1.05)
    Noise.bell.play(at: raised(rival.position, 2.5),
                    volume: 0.9,
                    pitch: 0.45)
    if let peril { throwOut(.embers, at: peril) }
  }

  /// Where the red light of a warning burns, or nil without one.
  var peril: Vec3?
  {
    guard let warning, clock < warning.until, rival.isStriking else { return nil }

    return rival.entity.socket("Blade")
  }

  /// The cane strikes the floor, and a ring runs out from it that hurts her where it passes.
  func chant(at point: Vec3,
             with blow: Blow,
             count: Int)
  {
    rings.min { $0.thrown < $1.thrown }?.run(from: point,
                                             with: blow,
                                             now: clock)
    game.shake(0.4 + 0.1 * Double(count))
    Noise.bell.play(at: point, pitch: 0.7 + 0.08 * Double(count))
    Noise.slam.play(at: point, pitch: 0.8)
    throwOut(.embers, at: raised(point, 0.1))
  }

  /// Something of Edrath's comes down on the floor hard enough to throw fire.
  func crash(at point: Vec3,
             isGreat: Bool)
  {
    ring(at: point)
    game.shake(isGreat ? 0.9 : 0.55)
    throwOut(.slam, at: raised(point, 0.1))
    if isGreat { throwOut(.embers, at: raised(point, 0.3)) }
    Noise.slam.play(at: point, pitch: isGreat ? 0.72 : 0.9)
  }

  private func ring(at point: Vec3)
  {
    rings.min { $0.thrown < $1.thrown }?.burst(at: point, now: clock)
  }

  /// A posture broken, which opens her to a riposte.
  func broke(_ fighter: Fighter)
  {
    game.hitStop(0.2,
                 scale: 0.03,
                 ease: 0.4)
    game.shake(0.6)
    game.punch(1)
    flash(Vec3(1, 0.8, 0.5), 0.2)
    throwOut(.shatter, at: raised(fighter.position, 1.2))
    Noise.shatter.play(at: raised(fighter.position, 1.2))
  }

  func quake(at point: Vec3)
  {
    game.shake(0.45)
    throwOut(.slam, at: raised(point, 0.1))
    Noise.slam.play(at: point)
  }

  func glow(at point: Vec3)
  {
    throwOut(.embers, at: point)
  }

  /// The burst that has rested longest is the one thrown.
  func throwOut(_ kind: Burst.Kind,
                at point: Vec3)
  {
    bursts.min { $0.thrown < $1.thrown }?.throwOut(kind,
                                                   at: point,
                                                   now: clock)
  }

  private func flash(_ color: Vec3,
                     _ strength: Double)
  {
    tintColor = color
    tint = max(tint, strength)
  }

  // MARK: frames

  /// Returns what the player may do now, which is nothing while a cutscene runs or she rests.
  func allowed(_ intent: Intent) -> Intent
  {
    film == nil
      && camp == nil
      && !isDark ? intent : Intent()
  }

  /// Whether the view is still black, when nobody moves until the player can see.
  var isDark: Bool
  {
    dark >= 1
  }

  /// Remembers where she last stood, and ends a fall that nothing is going to stop.
  private func watchHerStep()
  {
    let at = hero.position
    defer { height = at.y }
    guard !hero.isDead else { return }

    let sinks = (height - at.y) / meter
    if footing == nil || abs(sinks) < 0.02 { footing = at }
    if let footing, (footing.y - at.y) / meter > 14 { hero.plunge() }
  }

  func update(_ frame: Frame)
  {
    let dt = min(frame.delta, 0.1)
    clock += dt
    streakRest += dt
    watchHerStep()
    weather()
    adjust()
    if let film
    {
      if frame.wasPressed(.space)
        || frame.wasPressed(.enter)
        || frame.wasPressed(.padSouth)
      {
        film.finish()
      }
      else if film.run(dt) {}
    }

    // The stalkers take turns, two at once at the most, and only one while she is hurt.
    let most = hero.health < hero.maxHealth * 0.45 ? 1 : 2
    var pressing = stalkers.count(where: \.isPressing)
    for stalker in stalkers
    {
      let isIn = stalker.isPressing
      stalker.update(frame, mayPress: isIn || pressing < most)
      if stalker.isPressing, !isIn { pressing += 1 }
    }

    if film == nil, camp == nil, !isOver
    {
      if isInside, !isEngaged, !rival.isDead, hero.action != .leaping, hero.action != .landing, hero.gap(to: rival) < 12.5 { hasMet ? meetAgain() : showMeeting() }
      if isEngaged, !isUnbound, rival.health < rival.maxHealth * 0.5, rival.action == .free, !hero.isDead { showUnbinding() }
      if hasWon, !isOver { isEngaged = false }
      aimLock(frame)
    }
    breakPast(hero)
    for stalker in stalkers where stalker.isAwake
    {
      breakPast(stalker.fighter)
    }
    keepCamp(frame, dt)
    findThings(frame, dt)
    if resting > 0
    {
      resting -= dt
      if resting <= 0, !isOver { banner = nil }
    }
    showBanner(dt)

    if isOver
    {
      since += dt
      if hero.isDead
      {
        if since > 3, film == nil, frame.wasPressed(.enter) || frame.wasPressed(.padSouth) { restart() }
      }
      else if film == nil
      {
        isOver = false
        isEngaged = false
      }
    }
    purse.tick(dt)
    tint = max(0, tint - 3.5 * dt)
    curtain += ((film == nil ? 0 : 1) - curtain) * (1 - exp(-6 * dt))
    // It stays black until the places around her are whole.
    if dark < 1 || !game.isStreaming { dark = max(0, dark - 0.8 * dt) }
    showBars(dt)
    remember()
  }

  private func meetAgain()
  {
    rival.leaveStage()
    rival.face(hero.position)
    engage()
  }

  /// Locks on to whoever the camera looks at, moves the lock with a flick, and carries it on to the next foe after a
  /// kill.
  private func aimLock(_ frame: Frame)
  {
    let alive = foes.filter { !$0.isDead && hero.gap(to: $0) < Tuning.lockReach + 4 }
    hero.entity.looksFor = alive.map(\.entity)
    let flick = flicked(frame)

    if frame.wasPressed(.q) || frame.wasPressed(.padR3)
    {
      if isLocked { return lock(nil) }

      let best = alive
        .filter { hero.gap(to: $0) < Tuning.lockReach && hero.entity.sees($0.entity) }
        .compactMap { foe in offCenter(foe).map { (foe, abs($0) + hero.gap(to: foe) * 1.5) } }
        .filter { abs(offCenter($0.0) ?? 180) < 50 }
        .min { $0.1 < $1.1 }
      guard let best else { return camera.recenter() }

      return lock(best.0)
    }

    guard isLocked, let foe = hero.foe
    else
    {
      hero.foe = alive.min { hero.gap(to: $0) < hero.gap(to: $1) }
      return
    }

    // The camera rests on a kill for a moment, then goes to whoever is still a threat.
    if foe.isDead
    {
      mourned += frame.delta
      guard mourned > 0.35 else { return }

      let awake = Set(stalkers.filter(\.isAwake).map { ObjectIdentifier($0.fighter) })
      let next = alive
        .filter { hero.gap(to: $0) < 12 && hero.entity.sees($0.entity) }
        .compactMap
        { other -> (Fighter, Double)? in
          guard let off = offCenter(other), abs(off) < 80 else { return nil }

          let isThreat = other.isBig || awake.contains(ObjectIdentifier(other))
          return (other, abs(off) * 0.5 + hero.gap(to: other) * 5 + (isThreat ? 0 : 60))
        }
        .min { $0.1 < $1.1 }
      return lock(next?.0)
    }

    unseen = hero.entity.sees(foe.entity) ? 0 : unseen + frame.delta
    if hero.gap(to: foe) > Tuning.lockReach + 4 || unseen > 2.5 { return lock(nil) }

    if let flick,
       let next = beside(foe,
                         toward: flick,
                         among: alive)
    {
      lock(next)
    }
  }

  /// Returns how many degrees to the right of the camera's middle a foe stands, or nil when it is behind the camera.
  private func offCenter(_ foe: Fighter) -> Double?
  {
    let look = level(turned(Vec3(0, 0, -1), by: camera.rotation)).normalized
    let toward = level(foe.position - camera.position).normalized
    let ahead = look.x * toward.x + look.z * toward.z
    guard ahead > 0 else { return nil }

    return atan2(toward.z * look.x - toward.x * look.z, ahead) * 180 / .pi
  }

  /// Returns the next foe on that side of the one she is locked on to, 1 for the right and -1 for the left.
  private func beside(_ foe: Fighter,
                      toward side: Double,
                      among others: [Fighter]) -> Fighter?
  {
    guard let from = offCenter(foe) else { return nil }

    return others
      .filter { $0 !== foe && hero.gap(to: $0) < Tuning.lockReach && hero.entity.sees($0.entity) }
      .compactMap
      { other -> (Fighter, Double)? in
        guard let off = offCenter(other) else { return nil }

        let across = (off - from) * side
        guard across > 0.5, abs(off) < 60 else { return nil }

        return (other, across + abs(hero.gap(to: other) - hero.gap(to: foe)) * 1.5)
      }
      .min { $0.1 < $1.1 }?.0
  }

  /// Returns which way the right stick or the mouse was just flicked, 1 for the right and -1 for the left. One flick
  /// counts once, however long the stick stays over.
  private func flicked(_ frame: Frame) -> Double?
  {
    flickRest = max(flickRest - frame.delta, 0)
    let stick = frame.pad?.right.x ?? 0
    if abs(stick) < 0.3 { isStickHome = true }
    swipe = swipe * exp(-12 * frame.delta) + frame.mouse.x
    guard isLocked, flickRest == 0
    else
    {
      swipe = 0
      return nil
    }

    let side: Double
    if isStickHome, abs(stick) > 0.6 { side = stick }
    else if abs(swipe) > 90 { side = swipe }
    else { return nil }

    isStickHome = false
    swipe = 0
    flickRest = 0.25
    return side > 0 ? 1 : -1
  }

  /// Handles the fire, the fog and the runes she dropped, each with the key that takes it.
  private func findThings(_ frame: Frame,
                          _ dt: Double)
  {
    var offer: HUD.Notice?
    pad = frame.pad
    let takes = camp == nil && (frame.wasPressed(.e) || frame.wasPressed(.padNorth))
    let key = pad == nil ? "E" : "PadNorth"
    if let haven,
       !isInside,
       !hero.isDead,
       hero.action == .free,
       level(haven.entity.position - hero.position).length / meter < 1.9,
       !stalkers.contains(where: { $0.isAwake && !$0.fighter.isDead })
    {
      offer = HUD.Notice("Rest", key: key)
      if takes
      {
        offer = nil
        rest(at: haven.entity.position)
      }
    }
    let isAtGate = !isInside
      && !hasWon
      && hero.action == .free
      && level(Place.line(1) - hero.position).length / meter < 2.4
    if isAtGate, film == nil
    {
      offer = HUD.Notice("Enter the fog", key: key)
      if takes
      {
        offer = nil
        showCrossing()
      }
    }
    if var left = stain
    {
      let isNear = !hero.isDead && level(left.at - hero.position).length / meter < 1.8
      if isNear, offer == nil { offer = HUD.Notice("Retrieve lost runes", key: key) }
      if isNear, takes
      {
        offer = nil
        release(left.runes,
                from: raised(left.at, 0.2),
                count: 8)
        throwOut(.embers, at: raised(left.at, 0.6))
        stain = nil
      }
      else if clock > left.glowed + 1.3
      {
        left.glowed = clock
        stain = left
        if hero.entity.position.distance(to: left.at) / meter < 25
        {
          throwOut(.embers,
                   at: raised(left.at, 0.3))
        }
      }
    }
    if hero.isDead, since > 3 { offer = HUD.Notice("Try again", key: pad == nil ? "Enter" : "PadSouth") }
    if film != nil || camp != nil { offer = nil }

    // The last thing offered stays up while it fades out.
    prompted = offer ?? prompted
    promptShown += ((offer == nil ? 0 : 1) - promptShown) * (1 - exp(-11 * dt))
    prompted?.shown = promptShown
    game.hud.prompt = promptShown > 0.02 ? prompted : nil

    // What she took is named for a while and then fades.
    if var (item, age) = found
    {
      age += dt
      item.shown = min(age / 0.25, 1) * clamp((3.4 - age) / 0.9, 0, 1)
      found = age < 3.4 ? (item, age) : nil
    }
    game.hud.item = film == nil ? found?.item : nil
  }

  /// Fades the big words across the middle in, and out again once they are done.
  private func showBanner(_ dt: Double)
  {
    lastBanner = banner ?? lastBanner
    bannerShown += ((banner == nil ? 0 : 1) - bannerShown) * (1 - exp(-(banner == nil ? 5 : 2.2) * dt))
    lastBanner?.shown = bannerShown
    game.hud.banner = bannerShown > 0.02 ? lastBanner : nil
  }

  private func showBars(_ dt: Double)
  {
    heroHealth.follow(hero.health / hero.maxHealth, dt)
    heroFocus.follow(hero.focus / hero.maxFocus, dt)
    heroStamina.follow(hero.stamina / hero.maxStamina, dt)
    rivalHealth.follow(rival.health / rival.maxHealth, dt)

    let hud = game.hud
    hud.curtain = curtain > 0.01 ? curtain : 0
    hud.dark = min(dark, 1)
    hud.flashColor = tintColor
    hud.flash = tint
    hud.controls = pad != nil ? [
      HUD.Control("PadLS", does: "Move"),
      HUD.Control("PadL3", does: "Crouch"),
      HUD.Control("PadRS", does: "Look"),
      HUD.Control("PadR3", does: "Lock On"),
      HUD.Control("PadR1", does: "Attack"),
      HUD.Control("PadR2", does: "Heavy"),
      HUD.Control("PadL1", does: "Guard"),
      HUD.Control("PadL2", does: "Parry"),
      HUD.Control("PadEast", does: "Roll, Hold to Sprint"),
      HUD.Control("PadSouth", does: "Jump"),
      HUD.Control("PadNorth", does: "Interact"),
      HUD.Control("PadWest", does: "Flask"),
      HUD.Control("PadNorth", "PadR1", does: "Two Hand"),
      HUD.Control("PadRight", does: "Right Weapon"),
      HUD.Control("PadLeft", does: "Left Weapon"),
      HUD.Control("PadDown", does: "Sheathe"),
    ] : [
      HUD.Control("LMB", does: "Attack"),
      HUD.Control("Shift", "LMB", does: "Heavy"),
      HUD.Control("RMB", does: "Guard"),
      HUD.Control("F", does: "Parry"),
      HUD.Control("Space", does: "Roll"),
      HUD.Control("V", does: "Jump"),
      HUD.Control("Q", does: "Lock On"),
      HUD.Control("E", "LMB", does: "Two Hand"),
      HUD.Control("C", does: "Crouch"),
      HUD.Control("Right", does: "Right Weapon"),
      HUD.Control("Left", does: "Left Weapon"),
      HUD.Control("X", does: "Sheathe"),
    ]

    hud.menu = menu
    if camp != nil
    {
      hud.controls = pad != nil ? [
        HUD.Control("PadUp", "PadDown", does: "Choose"),
        HUD.Control("PadEast", does: "Select"),
        HUD.Control("PadSouth", does: "Get Up"),
      ] : [
        HUD.Control("Up", "Down", does: "Choose"),
        HUD.Control("Enter", does: "Select"),
      ]
    }

    // Nothing stands over a cutscene but its bars, and nothing over the black.
    guard film == nil, !isDark
    else
    {
      hud.meters = []
      hud.slots = []
      hud.mark = nil
      hud.bars = []
      hud.boss = nil
      hud.posture = nil
      hud.runes = hasWon ? purse.bank : nil
      hud.gained = hasWon ? purse.pending : 0
      return
    }

    hud.bars = stalkers.compactMap(\.bar)
    hud.runes = purse.bank
    hud.gained = purse.pending
    hud.meters = [
      HUD.Meter("Health",
                heroHealth.value,
                color: Vec3(0.7, 0.12, 0.1),
                trail: max(heroHealth.trail, (hero.health + hero.regain) / hero.maxHealth),
                length: min(hero.maxHealth / Tuning.health, 1.8)),
      HUD.Meter("Focus",
                heroFocus.value,
                color: Vec3(0.18, 0.36, 0.72),
                trail: heroFocus.trail,
                length: min(0.66 * hero.maxFocus / Tuning.focus, 1.8)),
      HUD.Meter("Stamina",
                heroStamina.value,
                color: Vec3(0.3, 0.55, 0.28),
                trail: heroStamina.trail,
                length: min(0.8 * hero.maxStamina / Tuning.stamina, 1.8)),
    ]
    hud.slots = [
      HUD.Slot(.up,
               .none,
               isLit: false),
      HUD.Slot(.left,
               hero.leftItem == .shield ? .shield : .fist,
               isLit: !hero.isSheathed && hero.grip != .right),
      HUD.Slot(.right,
               hero.rightItem == .sword ? .sword : .fist,
               isLit: !hero.isSheathed && hero.grip != .left),
      HUD.Slot(.down,
               .flask,
               count: hero.flasks,
               isLit: hero.flasks > 0),
    ]

    // The dot stands over her feet and eases toward her chest height, so swings and rolls don't throw it about.
    if isLocked, let foe = hero.foe, !foe.isDead
    {
      let chest = foe.entity.socket("Chest").map { ($0.y - foe.position.y) / meter } ?? 1.25
      let wanted = clamp(chest, 0.6, foe.isBig ? 2.4 : 1.5)
      let eased = markHeight.map { $0 + (wanted - $0) * (1 - exp(-4 * dt)) } ?? wanted
      markHeight = eased
      hud.mark = raised(foe.position, eased)
    }
    else
    {
      markHeight = nil
      hud.mark = nil
    }

    let dealt = (rivalHealth.lost * rival.maxHealth).rounded()
    hud.boss = isEngaged && rival.health > 0
      ? HUD.Meter("Edrath, the Hollow Vicar",
                  rivalHealth.value,
                  color: Vec3(0.62, 0.1, 0.08),
                  trail: rivalHealth.trail,
                  note: dealt > 0 ? "\(Int(dealt))" : "")
      : nil
    hud.posture = isEngaged && rival.posture > 0.5
      ? HUD.Meter("Posture",
                  rival.posture / Tuning.posture,
                  color: rival.isHanging
                    ? mix(Vec3(1, 0.7, 0.28), Vec3(1, 0.97, 0.88), 0.5 + 0.5 * sin(clock * 11))
                    : Vec3(1, 0.7, 0.28))
      : nil
  }

  private func lock(_ foe: Fighter?)
  {
    isLocked = foe != nil
    mourned = 0
    unseen = 0
    isStickHome = false
    if let foe { hero.foe = foe }
    camera.lock(on: foe?.entity,
                height: (foe?.isBig == true ? 1.9 : 1.25) * meter,
                room: (foe?.isBig == true ? 1.5 : 0) * meter)
  }

  /// Puts everyone back, and her at the last place she rested.
  private func restart()
  {
    isEngaged = false
    isOver = false
    tint = 0
    dark = 1.25
    banner = nil
    hero.reset()
    footing = nil
    stalkers.forEach { $0.reset() }
    wrecks.forEach { $0.mend() }

    // She wakes before the gate, or where the game began if she never got that far.
    enter(false)

    // Once she has been beaten, she stays down.
    guard !hasWon else { return }

    isUnbound = false
    warning = nil
    rival.reset()
    if hasMet
    {
      rival.entity.isVisible = true
      rival.entity.isSolid = true
    }
    else
    {
      stage()
    }
    mind.dances = Dance.measured
    mind.temper = .bowed
    mind.reset()
  }
}

/// The point that the lens is focused on, which is her while she plays and whatever a cutscene looks at.
final class Focus: Behavior
{
  static let name = "Focus"

  let entity: Entity

  init(_ entity: Entity)
  {
    self.entity = entity
  }

  func update(_: Frame)
  {
    entity.position = fight.film?.mark ?? raised(hero.position, 1.2)
  }
}

// Play.

let fight = Fight()
let hero = Fighter("/World/Wayfarer",
                   health: Tuning.health,
                   flasks: Tuning.flasks,
                   rank: .player)
let rival = Fighter("/World/Rival",
                    health: Tuning.rivalHealth,
                    flasks: 0,
                    rank: .boss)
hero.foe = rival
rival.foe = hero
rival.worth = 8200

let mind = Mind(rival,
                against: hero,
                dances: Dance.measured,
                temper: .bowed)
var keys = Keys()

game.register(Burst.self)
game.register(Ring.self)
game.register(Warning.self)
game.register(Wisp.self)
game.register(Flame.self)
game.register(Wreck.self)
game.register(Rest.self)
game.register(Focus.self)
game.register(Drift.self)

var hasMustered = false
game.run
{ frame in
  if !hasMustered
  {
    hasMustered = true
    fight.muster()
  }
  hero.update(fight.allowed(keys.read(frame)), frame)
  rival.update(fight.isEngaged
    && fight.film == nil
    && !fight.isDark ? mind.think(frame) : Intent(), frame)
  fight.update(frame)
}
