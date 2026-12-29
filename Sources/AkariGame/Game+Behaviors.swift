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

#if canImport(SwiftGodot)
  import Foundation
  import SwiftGodot

  /// Turns around its up axis at a steady speed.
  @Godot
  public final class AkariSpin: AnimatableBody3D
  {
    /// The turning speed in degrees per second.
    private var speed = 90.0

    override public func _ready()
    {
      speed = setting("speed", speed)
    }

    override public func _physicsProcess(delta: Double)
    {
      rotateObjectLocal(axis: Vector3(x: 0, y: 1, z: 0),
                        angle: speed * .pi / 180 * delta)
    }
  }

  /// A character that walks where the camera looks and jumps off the ground.
  @Godot
  public final class AkariPlayer: CharacterBody3D
  {
    /// The walking speed in meters per second.
    private var speed = 5.0
    /// The upward speed that a jump starts with, in meters per second.
    private var jump = 5.5
    /// How quickly the character turns to face where it walks.
    private var turnRate = 10.0
    /// How quickly a push dies away, per second.
    private var drag = 6.0
    /// How fast its walk speeds up and slows down, in meters per second each second. Zero gives a walk that starts at
    /// full speed and stops dead.
    public var accel = 0.0
    /// The level walk that it has built up toward where the keys point.
    private var stride = Vector3()
    /// What is left of a push on top of the walk, such as a roll or a knockback.
    private var boost = Vector3()
    /// How fast the clip it plays carries it, in meters per second.
    private var travel = Vector3()
    /// Where the controller's left stick points, with y up, and whether its jump button is down.
    nonisolated(unsafe) static var stick = SIMD2<Double>.zero
    nonisolated(unsafe) static var jumps = false
    /// Whether the arrow keys walk it too. A game turns this off to use them for something else.
    private var arrows = true
    /// Whether the keys walk it. This is false for a character that only the game moves.
    private var keyed = true
    /// The direction the game walks it in place of the keys. It lies on the ground and is at most one long.
    public var course: Vector3?
    /// What it faces in place of what the camera locks on to.
    public weak var focus: Node3D?
    /// Whether it faces where it walks even while the camera locks on to something.
    public var facesWalk = false
    /// How much of its walking speed the keys give it now. A game cuts this while the character swings or rolls.
    public var walking = 1.0
    /// How much of its turn rate it turns with now. Zero holds the way it faces.
    public var turning = 1.0

    override public func _ready()
    {
      speed = setting("speed", speed)
      jump = setting("jump", jump)
      turnRate = setting("turnRate", turnRate)
      drag = setting("drag", drag)
      accel = setting("accel", accel)
      arrows = setting("arrows", 1) != 0
      keyed = setting("keyed", 1) != 0
    }

    /// how long a course has to be to walk it at a number of meters per second
    func share(of wanted: Double) -> Double
    {
      speed > 0 ? wanted / speed : 0
    }

    /// Carries it along at the speed of the clip it plays until the next call.
    public func carry(_ velocity: Vector3)
    {
      travel = velocity
    }

    /// A push lands on top of the walk and dies away, and a push upward throws it off the ground until it falls back
    /// down. A character has no mass, so the push counts as meters per second.
    public func push(_ change: Vector3)
    {
      boost += Vector3(x: change.x,
                       y: 0,
                       z: change.z)
      if change.y != 0 { velocity.y += change.y }
    }

    override public func _physicsProcess(delta: Double)
    {
      var velocity = velocity
      let grounded = isOnFloor()

      if !grounded { velocity += getGravity() * delta }
      if grounded, jump > 0, keyed, held(.space) || Self.jumps { velocity.y = Float(jump) }

      let walk = course ?? (keyed ? direction() : Vector3())
      let wanted = walk * (speed * walking)
      if accel > 0
      {
        // The walk builds toward where the keys point at a set rate, so a start and a stop each take a moment.
        let change = wanted - stride
        let most = accel * delta
        if Double(change.length()) > most
        {
          let step: Vector3 = change.normalized() * most
          stride = stride + step
        }
        else
        {
          stride = wanted
        }
      }
      else
      {
        stride = wanted
      }
      velocity.x = stride.x + boost.x + travel.x
      velocity.z = stride.z + boost.z + travel.z
      boost = boost * exp(-drag * delta)

      self.velocity = velocity
      _ = moveAndSlide()

      // The model faces positive z, so it turns until that axis points where it walks, or at what the camera locks on
      // to.
      let target = facesWalk ? nil : focus ?? (keyed ? AkariFollowCamera.active?.lock : nil)
      let ahead = target.map { $0.globalPosition - globalPosition } ?? walk
      if ahead.x != 0 || ahead.z != 0
      {
        let facing = atan2(Double(ahead.x), Double(ahead.z))
        rotation.y = Float(GD.lerpAngle(from: Double(rotation.y),
                                        to: facing,
                                        weight: min(1, turnRate * turning * delta)))
      }
    }

    /// Returns where the keys point on the ground, relative to the follow camera when there is one.
    private func direction() -> Vector3
    {
      let forward = (held(.w, .up) ? 1.0 : 0) - (held(.s, .down) ? 1.0 : 0) + Self.stick.y
      let right = (held(.d, .right) ? 1.0 : 0) - (held(.a, .left) ? 1.0 : 0) + Self.stick.x
      guard forward != 0 || right != 0 else { return Vector3() }

      let yaw = AkariFollowCamera.active?.yaw ?? Double(rotation.y)
      let ahead = Vector3(x: Float(-sin(yaw)),
                          y: 0,
                          z: Float(-cos(yaw)))
      let side = Vector3(x: Float(cos(yaw)),
                         y: 0,
                         z: Float(-sin(yaw)))
      let walk: Vector3 = ahead * forward + side * right
      // A stick that is tilted halfway walks at half the speed.
      return walk.length() > 1 ? walk.normalized() : walk
    }

    /// Returns whether a walking key is down, or the arrow key that does the same thing.
    private func held(_ key: Key,
                      _ arrow: Key) -> Bool
    {
      held(key) || (arrows && held(arrow))
    }

    private func held(_ key: Key) -> Bool
    {
      Input.isPhysicalKeyPressed(keycode: key)
    }
  }

  /// Keeps the camera behind its target. The mouse turns it around.
  @Godot
  public final class AkariFollowCamera: Node3D
  {
    /// The camera that the player walks relative to.
    nonisolated(unsafe) weak static var active: AkariFollowCamera?

    /// The angle around the up axis. Zero looks down negative z.
    private(set) var yaw = 0.0
    private var pitch = 0.3
    private var distance = 6.0
    /// How far above the target the camera aims, in meters.
    private var height = 1.5
    /// The radians that the camera turns for each point the mouse moves.
    private var sensitivity = 0.004
    private weak var target: Node3D?
    /// What the camera keeps in view past its target. The mouse turns the camera again once this is nil.
    public weak var lock: Node3D?
    {
      didSet
      {
        if lock !== oldValue { lockAge = 0 }
        if lock != nil { homing = nil }
      }
    }

    /// The seconds since the camera took up what it locks on to.
    private var lockAge = 0.0
    /// The angle that the camera swings round to on its own, or nil while it does no such thing.
    private var homing: Double?
    /// The height on the locked node that the camera looks at, in meters.
    public var lockHeight = 1.5
    /// How much farther back the camera stands while it is locked on, in meters, which keeps something big in the frame.
    public var lockRoom = 0.0
    /// How far above level the camera sits while it is locked, in radians.
    private var lockPitch = 0.128
    /// How much the camera backs off for each meter between the target and what it locks on to. Zero keeps the target
    /// the same size in a fight as out of one.
    private var lockBack = 0.0
    /// How far off the line between the two fighters a lock holds the camera up close, in radians, so the target never
    /// stands right in front of what it fights.
    private var lockSide = 0.22
    /// The seconds that a lock takes to swing the camera round.
    private var settle = 0.4
    /// Which side of the target the camera watches over while it is locked, from 1 on the right to -1 on the left. It
    /// drifts toward the side the target circles.
    private var shoulder = 1.0
    /// How fast the target circles what it locks on to, in meters per second to the right, smoothed over time.
    private var circling = 0.0
    /// The seconds that the camera takes to drift over to the other shoulder.
    private let drift = 0.9
    /// How far the camera keeps from any wall, in meters, so it slides along rock instead of popping through it.
    private let girth = 0.3
    private lazy var probe = SphereShape3D()
    /// How far the camera turns toward what it locks on to, in radians to the right, so both fighters share the frame.
    private var pan = 0.0
    /// How quickly the camera catches up with its target, per second. Zero gives a camera that never lags.
    private var follow = 0.0
    /// The point it follows, which trails the target by a little.
    private var trail: Vector3?
    /// How far it really stands from its target, which walls can shorten.
    private var reach = 6.0
    /// How hard the camera shakes now, from 0 to 1. It falls away on its own.
    private var trauma = 0.0
    /// How far the camera has jumped in on a blow, from 0 to 1. It eases back out on its own.
    private var punched = 0.0
    /// The real seconds that the camera has run, which drive the shake's wobble.
    private var clock = 0.0
    /// How fast the free camera swings round behind a running target once the mouse rests, per second. Zero never
    /// swings.
    private var swing = 0.6
    /// The seconds that the mouse has rested. The camera only swings on its own after a short rest.
    private var rested = 0.0
    /// Where the target stood last frame, which tells which way it runs.
    private var lastAim: Vector3?

    override public func _ready()
    {
      height = setting("height", height)
      sensitivity = setting("sensitivity", sensitivity)
      lockPitch = setting("lockPitch", lockPitch)
      lockBack = setting("lockBack", lockBack)
      lockSide = setting("lockSide", lockSide)
      settle = setting("settle", settle)
      follow = setting("follow", follow)
      swing = setting("swing", swing)

      // The camera moves every drawn frame, so Godot does not smooth it between physics steps.
      physicsInterpolationMode = .off

      if let path = text("target")
      {
        target = MainActor.assumeIsolated { Game.Runtime.shared.node(at: path) }
      }

      // The camera starts where the stage put it, around the target.
      if let target
      {
        let offset = globalPosition - aim(target)
        distance = setting("distance", Double(offset.length()))
        yaw = atan2(Double(offset.x), Double(offset.z))
        pitch = asin(Double(offset.y) / max(Double(offset.length()), 0.001))
        reach = distance
      }

      Self.active = self
    }

    override public func _input(event: InputEvent?)
    {
      guard let motion = event as? InputEventMouseMotion else { return }

      turn(yaw: Double(motion.relative.x) * sensitivity,
           pitch: Double(motion.relative.y) * sensitivity)
    }

    /// Swings the camera to the right and up over its target, in radians. A lock holds it where it is.
    func turn(yaw right: Double,
              pitch up: Double)
    {
      guard lock == nil else { return }

      yaw -= right
      pitch = min(max(pitch + up, -0.2), 1.3)
      rested = 0
      homing = nil
    }

    /// Returns the angle that puts the camera straight behind `node`, which faces along its own z axis.
    private static func yaw(behind node: Node3D) -> Double
    {
      // a basis keeps its rows, so the way the z axis points is the last of each of them
      let rows = node.globalTransform.basis
      return atan2(-Double(rows.x.z), -Double(rows.z.z))
    }

    /// Swings the camera round to look the way its target faces, or cuts there at once.
    func recenter(atOnce: Bool)
    {
      guard lock == nil, let target else { return }

      let behind = Self.yaw(behind: target)
      if atOnce { yaw = behind }
      homing = atOnce ? nil : behind
      rested = 0
    }

    /// Where a cutscene puts the camera and what it looks at there.
    private struct Shot
    {
      var spot: Vector3
      var mark: Vector3
      var seconds: Double
      var age = 0.0
      var fromSpot: Vector3
      var fromMark: Vector3
    }

    private var shot: Shot?
    /// The shot it is still gliding away from, back to following.
    private var leaving: Shot?
    /// The point looked at last, which the next shot moves on from.
    private var watched = Vector3()

    /// Moves the camera to `spot` looking at `mark` over `seconds`, or cuts there at once when `seconds` is nil.
    /// Leaving them out hands the camera back to following.
    public func film(from spot: Vector3?,
                     at mark: Vector3?,
                     over seconds: Double)
    {
      guard let spot, let mark
      else
      {
        // It glides back in behind its target, or cuts there.
        if seconds > 0, shot != nil, let target
        {
          yaw = Self.yaw(behind: target)
          pitch = lockPitch
          leaving = Shot(spot: globalPosition,
                         mark: watched,
                         seconds: seconds,
                         fromSpot: globalPosition,
                         fromMark: watched)
        }
        shot = nil
        trail = nil
        return
      }

      leaving = nil

      shot = Shot(spot: spot,
                  mark: mark,
                  seconds: seconds,
                  fromSpot: seconds > 0 ? globalPosition : spot,
                  fromMark: seconds > 0 ? watched : mark)
    }

    /// Carries a cutscene's shot along, and returns whether there is one.
    private func films(_ real: Double) -> Bool
    {
      guard var shot else { return false }

      shot.age += real
      let t = shot.seconds > 0 ? min(shot.age / shot.seconds, 1) : 1
      let eased = t * t * (3 - 2 * t)
      self.shot = shot

      // A slight drift keeps a held shot from going dead.
      let drift = Vector3(x: Float(sin(clock * 0.7) * 0.012),
                          y: Float(sin(clock * 0.9 + 1) * 0.01),
                          z: 0)
      let wobble = Vector3(x: Float(sin(clock * 38)),
                           y: Float(sin(clock * 49 + 0.8)),
                           z: Float(sin(clock * 34 + 2.1)))
      watched = shot.fromMark.lerp(to: shot.mark, weight: eased)
      globalPosition = shot.fromSpot.lerp(to: shot.spot,
                                          weight: eased) + drift + wobble * (0.08 * trauma * trauma)
      lookAt(target: watched)
      return true
    }

    /// Adds to the shake. A heavy hit on top of a light one shakes harder than either does alone.
    public func shake(_ amount: Double)
    {
      trauma = min(1, trauma + max(amount, 0))
    }

    /// Jumps the camera in toward its target, from a nudge at 0.1 to a lunge at 1.
    public func punch(_ amount: Double)
    {
      punched = min(1, max(punched, amount))
    }

    override public func _process(delta: Double)
    {
      guard let target else { return }

      // The shake runs on real time, so it carries on through a hit stop that holds everything else still.
      let scale = Engine.timeScale
      let real = scale > 1e-6 ? delta / scale : delta
      clock += real
      trauma = max(0, trauma - real * 1.6)
      punched *= exp(-6 * real)
      if films(real) { return }

      // The camera trails a moving target a little, and a target that is put somewhere else takes the camera along at
      // once.
      let aimed = aim(target)
      var center = aimed
      if follow > 0, let trail, (aimed - trail).length() < 3
      {
        center = trail.lerp(to: aimed,
                            weight: 1 - exp(-follow * delta))
      }
      trail = center

      // Once the mouse rests, the free camera swings round behind a running target, and it swings harder the more the
      // target runs across the view.
      rested += real
      let ran = lastAim.map { aimed - $0 } ?? Vector3()
      lastAim = aimed
      let speed = Double(Vector3(x: ran.x,
                                 y: 0,
                                 z: ran.z).length()) / max(delta, 1e-6)
      if lock == nil, swing > 0, rested > 1.2, speed > 1, speed < 30
      {
        let behind = atan2(-Double(ran.x), -Double(ran.z))
        let across = abs(sin(behind - yaw))
        yaw = GD.lerpAngle(from: yaw,
                           to: behind,
                           weight: min(1, swing * across * delta))
      }

      if let there = homing
      {
        let share = 1 - exp(-10 * real)
        yaw = GD.lerpAngle(from: yaw,
                           to: there,
                           weight: share)
        pitch += (lockPitch - pitch) * share
        if cos(yaw - there) > 0.9999 { homing = nil }
      }

      // A lock swings the camera round behind the target and a little to one side, facing what it locks on to. The swing
      // starts gently, so a lock that jumps to someone else never jerks the view, and then it holds on tighter, so a
      // quick sidestep doesn't slip out of the frame.
      lockAge += delta
      let start = min(lockAge / 0.28, 1)
      let ramp = 0.12 + 0.88 * start * start * (3 - 2 * start)
      let held = min(max((lockAge - 0.35) / 0.6, 0), 1)
      let slack = lock == nil ? settle : settle * 0.6 * (1 - held) + min(settle, 0.2) * held
      let turn = (1 - exp(-delta / max(slack, 0.001))) * (lock == nil ? 1 : ramp)
      var wanted = distance
      var panned = 0.0
      if let lock
      {
        let mark = lock.globalPosition + Vector3(x: 0,
                                                 y: Float(lockHeight),
                                                 z: 0)
        let away = center - mark
        let gap = Double(Vector3(x: away.x,
                                 y: 0,
                                 z: away.z).length())
        let behind = gap > 0.01 ? atan2(Double(away.x), Double(away.z)) : yaw

        // The camera trails the way the target circles, drifting slowly over to that shoulder so that a short step
        // never swings it.
        let sidestep = Double(ran.x) * cos(behind) - Double(ran.z) * sin(behind)
        let sideways = speed < 30 ? sidestep / max(delta, 1e-6) : 0
        circling += (sideways - circling) * (1 - exp(-delta / 0.3))
        var side = shoulder > 0 ? 1.0 : -1.0
        if abs(circling) > 1.2 { side = circling > 0 ? 1 : -1 }
        shoulder += (side - shoulder) * (1 - exp(-delta / drift))

        // From afar, the camera stands straight behind the target, and up close it leans out so the target never hides
        // its rival.
        let aside = lockSide * min(1, 3 / max(gap, 0.01))
        yaw = GD.lerpAngle(from: yaw,
                           to: behind - shoulder * aside,
                           weight: turn)

        // The camera drops and looks up at something taller than the target, and rises over something standing lower.
        let rise = height - min(lockHeight, height) - Double(away.y)
        let climb = atan2(rise, max(gap, 1))
        let level = min(max(lockPitch - climb * 0.6, -0.2), 0.7)
        pitch += (level - pitch) * turn
        wanted += min(gap * lockBack, distance * 0.4) + lockRoom

        // The camera turns halfway toward what it locks on to, which puts the two fighters on either side of the
        // middle.
        let across = Double(away.z) * sin(yaw) - Double(away.x) * cos(yaw)
        let deep = Double(away.x) * sin(yaw) + Double(away.z) * cos(yaw)
        panned = min(max(0.5 * atan2(across, max(reach + deep, 1)), -lockSide), lockSide)
      }
      pan += (panned - pan) * turn

      // A wall behind the camera brings it in at once, and it eases back out when the way is clear.
      let around = Vector3(x: Float(sin(yaw) * cos(pitch)),
                           y: Float(sin(pitch)),
                           z: Float(cos(yaw) * cos(pitch)))
      let clear = open(from: center,
                       along: around,
                       to: wanted)
      reach = clear < reach ? clear : reach + (clear - reach) * min(1, 4 * delta)
      globalPosition = center + around * (reach * (1 - 0.2 * punched))

      let right = Vector3(x: Float(cos(yaw)),
                          y: 0,
                          z: Float(-sin(yaw)))
      let focus = center + right * (tan(pan) * reach)

      // The shake grows with the square of the trauma, so small hits tick and big ones jolt. It wobbles at uneven rates
      // so it never settles into a rhythm.
      var shaken = focus
      if trauma > 0
      {
        let strength = trauma * trauma
        let t = clock * 38
        let wobble = Vector3(x: Float(sin(t) + 0.5 * sin(t * 2.3 + 1.7)),
                             y: Float(sin(t * 1.3 + 0.8) + 0.5 * sin(t * 2.9)),
                             z: Float(sin(t * 0.9 + 2.1)))
        globalPosition = globalPosition + wobble * (0.12 * strength)
        shaken = shaken + wobble * (0.05 * strength)
      }

      if var last = leaving
      {
        last.age += real
        let t = min(last.age / last.seconds, 1)
        let eased = t * t * (3 - 2 * t)
        leaving = t < 1 ? last : nil
        globalPosition = last.fromSpot.lerp(to: globalPosition, weight: eased)
        shaken = last.fromMark.lerp(to: shaken, weight: eased)
      }

      watched = shaken
      lookAt(target: shaken)
    }

    /// Returns how far the camera can stand from `center` along `around` before something solid is in the way.
    private func open(from center: Vector3,
                      along around: Vector3,
                      to distance: Double) -> Double
    {
      guard let space = getWorld3d()?.directSpaceState else { return distance }

      // A ball the size of the lens sweeps out from the target, so a narrow gap in the rock never lets the camera
      // through.
      probe.radius = girth
      let sweep = PhysicsShapeQueryParameters3D()
      sweep.shape = probe
      sweep.transform = Transform3D(basis: Basis(),
                                    origin: center)
      sweep.motion = around * distance

      // No fighter is ever in the way, or one that walks up behind the target would push the camera into its head.
      let fighters = MainActor.assumeIsolated { Game.Runtime.shared.characters }
      sweep.exclude = TypedArray(fighters.map { $0.getRid() })
      guard let safe = space.castMotion(parameters: sweep).first.map(Double.init) else { return distance }

      return safe >= 1 ? distance : max(distance * safe, 0.8)
    }

    /// Returns the point that the camera looks at, above the smoothed target.
    private func aim(_ target: Node3D) -> Vector3
    {
      target.getGlobalTransformInterpolated().origin + Vector3(x: 0,
                                                               y: Float(height),
                                                               z: 0)
    }
  }

  extension Node
  {
    /// Reads a number that the prim gave its entity, or returns `fallback` when it gave none.
    func setting(_ name: String,
                 _ fallback: Double) -> Double
    {
      meta(name).flatMap(Double.init) ?? fallback
    }

    /// Reads text that the prim gave its entity.
    func text(_ name: String) -> String?
    {
      meta(name).flatMap(String.init)
    }

    /// Returns what the prim gave its entity under `name`. It asks only when the prim gave something, since Godot
    /// reports a missing value as an error.
    private func meta(_ name: String) -> Variant?
    {
      let key = StringName(name)
      guard hasMeta(name: key) else { return nil }

      return getMeta(name: key,
                     default: nil)
    }
  }
#endif
