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

public extension Game
{
  /// One bone of a body that has gone limp.
  struct LimpBone: Sendable
  {
    /// How a bone hangs from the one above it.
    public enum Joint: Sendable
    {
      /// Swings within a cone and twists, both in radians, like a shoulder.
      case ball(swing: Double,
                twist: Double)
      /// Bends one way about an axis up to an angle in radians, like a knee.
      case hinge(axis: SIMD3<Double>,
                 bend: Double)
      /// Hangs from nothing, like a stave of a broken barrel.
      case free
    }

    /// The bone it hangs from, which comes before it, or nil for the hips.
    public var parent: Int?
    public var joint: Joint
    /// How it stands when the body is at rest, which is what its joint is measured from. Its origin is the joint.
    public var rest: Pose
    /// How it stands as the body goes limp.
    public var pose: Pose
    /// Where the bone ends at rest.
    public var tip: SIMD3<Double>
    public var radius: Double
    public var mass: Double
    public var velocity: SIMD3<Double>
    /// How fast it turns, in radians per second.
    public var spin = SIMD3<Double>.zero
    /// Half its size along its own axes when it is a block, or nil for a rounded bone.
    public var half: SIMD3<Double>?

    /// Makes a loose block.
    public init(half: SIMD3<Double>,
                pose: Pose,
                mass: Double,
                velocity: SIMD3<Double>,
                spin: SIMD3<Double>)
    {
      self.init(parent: nil,
                joint: .free,
                rest: pose,
                pose: pose,
                tip: pose.origin,
                radius: 0,
                mass: mass,
                velocity: velocity)
      self.spin = spin
      self.half = half
    }

    public init(parent: Int?,
                joint: Joint,
                rest: Pose,
                pose: Pose,
                tip: SIMD3<Double>,
                radius: Double,
                mass: Double,
                velocity: SIMD3<Double>)
    {
      self.parent = parent
      self.joint = joint
      self.rest = rest
      self.pose = pose
      self.tip = tip
      self.radius = radius
      self.mass = mass
      self.velocity = velocity
    }
  }
}

#if os(macOS)
  import SwiftGodot

  /// The rigid bodies that stand in for a character's bones once it has gone limp.
  ///
  /// The bones hit the world and whoever walks through them, but nothing is ever stopped by them. That way the fallen
  /// can be waded through and shoved aside.
  @MainActor
  final class LimpBody
  {
    /// The layer that the bones are on, which nobody collides with.
    private static let layer: UInt32 = 1 << 1

    private let root = Node3D()
    private var bodies: [RigidBody3D] = []

    init(_ bones: [Game.LimpBone],
         in world: Node3D)
    {
      world.addChild(node: root)
      for bone in bones
      {
        let body = RigidBody3D()
        body.collisionLayer = Self.layer
        body.collisionMask = 1
        body.mass = bone.mass
        body.linearDamp = 0.4
        body.angularDamp = bone.half == nil ? 3 : 0.8
        body.continuousCd = true

        let surface = PhysicsMaterial()
        surface.friction = bone.half == nil ? 0.9 : 0.65
        surface.bounce = bone.half == nil ? 0 : 0.18
        body.physicsMaterialOverride = surface

        if let half = bone.half
        {
          let block = BoxShape3D()
          block.size = Vector3(pointwiseMax(half, SIMD3(repeating: 0.008)) * 2)
          let shape = CollisionShape3D()
          shape.shape = block
          body.addChild(node: shape)
          body.transform = Transform3D(bone.rest)
          root.addChild(node: body)
          bodies.append(body)
          continue
        }

        // The capsule runs from the joint to the end of the bone.
        let along = bone.rest.inside(bone.tip)
        let length = max((along * along).sum().squareRoot(), 1e-4)
        let capsule = CapsuleShape3D()
        capsule.radius = bone.radius
        capsule.height = max(length + bone.radius, bone.radius * 2)
        let shape = CollisionShape3D()
        shape.shape = capsule
        shape.transform = Transform3D(Game.Pose.standing(along / length,
                                                         at: along / 2))
        body.addChild(node: shape)

        body.transform = Transform3D(bone.rest)
        root.addChild(node: body)
        bodies.append(body)
      }

      // The joints are made while the body stands at rest, so that every limit is measured from there.
      for (i, bone) in bones.enumerated()
      {
        guard let parent = bone.parent else { continue }

        join(bodies[i],
             to: bodies[parent],
             bone)
      }

      for (body, bone) in zip(bodies, bones)
      {
        body.globalTransform = Transform3D(bone.pose)
        body.linearVelocity = Vector3(bone.velocity)
        body.angularVelocity = Vector3(bone.spin)
        body.resetPhysicsInterpolation()
      }
    }

    private func join(_ body: RigidBody3D,
                      to parent: RigidBody3D,
                      _ bone: Game.LimpBone)
    {
      let joint: Joint3D
      let turn: Game.Pose
      switch bone.joint
      {
        case .free:
          return

        case let .ball(swing, twist):
          let ball = ConeTwistJoint3D()
          ball.swingSpan = swing
          ball.twistSpan = twist
          joint = ball
          let way = bone.tip - bone.rest.origin
          // The cone opens around the x axis of the joint.
          turn = .standing(way / max((way * way).sum().squareRoot(), 1e-9),
                           at: bone.rest.origin).rolled

        case let .hinge(axis, bend):
          let hinge = HingeJoint3D()
          hinge.setFlag(.useLimit, enabled: true)
          hinge.setParam(.limitLower, value: Game.LimpBone.bends.lowerBound * bend)
          hinge.setParam(.limitUpper, value: Game.LimpBone.bends.upperBound * bend)
          joint = hinge
          turn = Game.Pose.standing(axis, at: bone.rest.origin).tipped
      }
      joint.transform = Transform3D(turn)
      root.addChild(node: joint)
      joint.nodeA = parent.getPath()
      joint.nodeB = body.getPath()
    }

    /// Whether any bone still moves.
    var isMoving: Bool
    {
      bodies.contains { !$0.sleeping }
    }

    var poses: [Game.Pose]
    {
      bodies.map { Game.Pose($0.getGlobalTransformInterpolated()) }
    }

    func remove()
    {
      root.queueFree()
      bodies = []
    }
  }

  private extension Game.LimpBone
  {
    /// The way Godot counts the angle of a hinge as the bone bends about its axis.
    static let bends = -1.0 ... 0.0
  }

  private extension Game.Pose
  {
    /// Takes a place in the world to one in the pose's own space.
    func inside(_ place: SIMD3<Double>) -> SIMD3<Double>
    {
      let from = place - origin
      return SIMD3((from * x).sum(), (from * y).sum(), (from * z).sum())
    }

    /// Returns a pose whose y axis points along `way`.
    static func standing(_ way: SIMD3<Double>,
                         at origin: SIMD3<Double>) -> Game.Pose
    {
      let other: SIMD3<Double> = abs(way.x) < 0.8 ? SIMD3(1, 0, 0) : SIMD3(0, 0, 1)
      func cross(_ a: SIMD3<Double>,
                 _ b: SIMD3<Double>) -> SIMD3<Double>
      {
        SIMD3(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x)
      }
      let side = cross(way, other)
      let z = side / (side * side).sum().squareRoot()
      return Game.Pose(x: cross(way, z),
                       y: way,
                       z: z,
                       origin: origin)
    }

    /// The same pose with its y axis moved to x.
    var rolled: Game.Pose
    {
      Game.Pose(x: y,
                y: -x,
                z: z,
                origin: origin)
    }

    /// The same pose with its y axis moved to z.
    var tipped: Game.Pose
    {
      Game.Pose(x: x,
                y: -z,
                z: y,
                origin: origin)
    }
  }
#endif
