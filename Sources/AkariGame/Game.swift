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

/// A realtime game that Godot runs while Akari draws the USD stage it moves.
public enum Game
{
  /// Where an entity stands and which way it faces, in meters with y up.
  public struct Pose: Equatable, Sendable
  {
    /// The direction that the entity calls x.
    public var x: SIMD3<Double>
    /// The direction that the entity calls y.
    public var y: SIMD3<Double>
    /// The direction that the entity calls z.
    public var z: SIMD3<Double>
    public var origin: SIMD3<Double>

    public static let identity = Pose(x: SIMD3(1, 0, 0),
                                      y: SIMD3(0, 1, 0),
                                      z: SIMD3(0, 0, 1),
                                      origin: .zero)

    public init(x: SIMD3<Double>,
                y: SIMD3<Double>,
                z: SIMD3<Double>,
                origin: SIMD3<Double>)
    {
      self.x = x
      self.y = y
      self.z = z
      self.origin = origin
    }
  }

  /// The outline that physics collides with, sized in meters.
  public enum Shape: Equatable, Sendable
  {
    case box(halfExtents: SIMD3<Double>)
    case sphere(radius: Double)
    /// A capsule that stands along y. The height counts both round ends.
    case capsule(radius: Double,
                 height: Double)
    /// A cylinder that stands along y.
    case cylinder(radius: Double,
                  height: Double)
    /// The smallest convex hull around the points.
    case convex(points: [SIMD3<Float>])
    /// Every three indices make a triangle. Only bodies that never move can use this shape.
    case triangles(points: [SIMD3<Float>],
                   indices: [Int32])
  }

  /// A shape placed relative to the body it belongs to.
  public struct Collider: Equatable, Sendable
  {
    public var shape: Shape
    public var offset: Pose

    public init(_ shape: Shape,
                offset: Pose = .identity)
    {
      self.shape = shape
      self.offset = offset
    }
  }

  /// How physics moves a body.
  public enum Motion: Equatable, Sendable
  {
    /// The body never moves and only gets in the way.
    case fixed
    /// Gravity, contacts and forces move the body.
    case dynamic
    /// The body is moved by its behavior and pushes dynamic bodies aside.
    case kinematic
  }

  /// What physics knows about an entity.
  public struct Body: Equatable, Sendable
  {
    public var motion: Motion
    public var colliders: [Collider]
    /// The mass in kilograms. A nil value lets physics work it out from the shapes.
    public var mass: Double?
    /// The velocity in meters per second.
    public var velocity: SIMD3<Double> = .zero
    /// The angular velocity in radians per second.
    public var angularVelocity: SIMD3<Double> = .zero
    public var friction = 0.5
    public var bounce = 0.0
    /// whether the game places it anew on every frame, so it stands right there instead of easing between physics steps
    public var isPlaced = false
    /// whether it only feels what touches it and stops nothing
    public var isSensor = false

    public init(motion: Motion,
                colliders: [Collider])
    {
      self.motion = motion
      self.colliders = colliders
    }
  }

  /// A value that a behavior reads off its entity.
  public enum Setting: Equatable, Sendable
  {
    case number(Double)
    case flag(Bool)
    case text(String)
    case vector(SIMD3<Double>)
  }

  /// One USD prim that takes part in the game.
  public struct Entity: Equatable, Sendable, Identifiable
  {
    /// The path of the prim that the entity moves.
    public var id: String
    public var pose: Pose
    public var body: Body?
    /// The Godot class that runs the entity, or nil for a plain body.
    public var behavior: String?
    public var settings: [String: Setting] = [:]

    public init(id: String,
                pose: Pose,
                body: Body? = nil,
                behavior: String? = nil)
    {
      self.id = id
      self.pose = pose
      self.body = body
      self.behavior = behavior
    }
  }

  /// Everything that a game starts from.
  public struct Scene: Equatable, Sendable
  {
    /// The gravity in meters per second squared.
    public var gravity = SIMD3<Double>(0, -9.81, 0)
    public var entities: [Entity] = []

    public init()
    {}
  }

  /// The behaviors that every game can use without writing any code, by their Godot class names.
  public enum Behavior
  {
    /// Turns around its up axis and carries whatever rides on it.
    public static let spin = "AkariSpin"
    /// Walks, turns and jumps with the keyboard, relative to the follow camera.
    public static let player = "AkariPlayer"
    /// Orbits behind its target with the mouse.
    public static let followCamera = "AkariFollowCamera"

    public static let all = [
      spin,
      player,
      followCamera,
    ]
  }

  /// What the player does while the game has the keyboard and mouse.
  public enum Input: Equatable, Sendable
  {
    /// A key by the name that Godot gives it, like W, Space, Shift or Escape.
    case key(String,
             pressed: Bool)
    /// How far the mouse moved in points, with x to the right and y down.
    case mouseMotion(SIMD2<Double>)
    /// The left button is one, the right is two and the middle is three.
    case mouseButton(Int,
                     pressed: Bool)
  }

  /// What the player did since the controls were last read.
  public struct Controls: Equatable, Sendable
  {
    /// The keys and buttons that are down now. Mouse buttons go by Mouse1, Mouse2 and Mouse3.
    public var held: Set<String> = []
    /// The keys and buttons that went down since the last read, even ones already let go.
    public var pressed: Set<String> = []
    /// How far the mouse moved since the last read, in points, with x to the right and y down.
    public var mouse = SIMD2<Double>.zero
    /// The controller, or nil while none is connected.
    public var pad: Pad?

    public init() {}
  }

  /// How an entity stands and moves at one moment, along with what it touches.
  public struct Sample: Equatable, Sendable
  {
    public var pose: Pose
    /// The velocity in meters per second.
    public var velocity: SIMD3<Double>
    /// The ids of the entities that it touches.
    public var touching: [String]

    public init(pose: Pose,
                velocity: SIMD3<Double>,
                touching: [String])
    {
      self.pose = pose
      self.velocity = velocity
      self.touching = touching
    }
  }
}

extension Game.Controls
{
  /// Notes a key, button or mouse motion that the player made.
  mutating func record(_ input: Game.Input)
  {
    switch input
    {
      case let .key(name, pressed):
        hold(name,
             pressed)
      case let .mouseButton(index, pressed):
        hold("Mouse\(index)",
             pressed)
      case let .mouseMotion(delta):
        mouse += delta
    }
  }

  /// Notes what a controller holds now, or that it is gone.
  mutating func record(_ now: Game.Pad?)
  {
    let down = now?.held ?? []
    for name in held where name.hasPrefix("Pad") && !down.contains(name)
    {
      hold(name, false)
    }
    for name in down.subtracting(held)
    {
      hold(name, true)
    }
    pad = now
  }

  private mutating func hold(_ name: String,
                             _ down: Bool)
  {
    if down
    {
      held.insert(name)
      pressed.insert(name)
    }
    else
    {
      held.remove(name)
    }
  }
}
