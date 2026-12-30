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
import Foundation
import HdAkari
import HydraKit
import LabAvatar
import protocol SwiftCrossUI.ObservableObject
import class SwiftCrossUI.Published

extension Kraken
{
  /// Fits a clip of one character to the body of another. Every part of the body turns the way it does on the first
  /// character, and LabAvatar's Momentum solver then brings the whole body along so that the hands and feet reach where
  /// they should at the second one's own size, with the weight carried where the first one carries it.
  enum Retarget
  {
    typealias Pose = Kraken.GameStage
    typealias Matrix = Pose.Matrix
    typealias Rig = Posing.Rig
    typealias Transform = AvatarRig.Transform

    /// An arm that keeps the pose of the held clip.
    enum Arms: String, CaseIterable, CustomStringConvertible
    {
      case none
      case left
      case right
      case both

      var description: String
      {
        rawValue.capitalized
      }

      nonisolated func holds(_ part: Humanoid) -> Bool
      {
        switch part
        {
          case .leftShoulder,
               .leftUpperArm,
               .leftLowerArm,
               .leftHand: self == .left || self == .both
          case .rightShoulder,
               .rightUpperArm,
               .rightLowerArm,
               .rightHand: self == .right || self == .both
          default: false
        }
      }
    }

    struct Options: Equatable
    {
      /// The stretch of the clip to take, in seconds from its first key, or all of it.
      var start: Double?
      var end: Double?
      /// How fast the clip runs, where 2 takes half as long.
      var speed = 1.0
      /// Whether the clip runs from its end to its start, which turns a walk into a walk backward.
      var reversed = false
      /// Whether left and right change places.
      var mirrored = false
      /// Whether the clip carries the character through the world, on the joint above the hips when there is one.
      var travels = true
      /// How much of the way the clip really goes, where 0.5 rolls half as far.
      var distance = 1.0
      /// The meters that the character is carried ahead on top of the clip's own way, or back below zero. Most of it
      /// goes early, so a blow that lands knocks it back and lets it settle. It turns with the heading.
      var push = 0.0
      /// How far the legs and the way they travel turn to the left, in degrees. The chest and the head keep facing
      /// ahead, so a walk ahead becomes a step to the side.
      var heading = 0.0
      /// How much of the clip's bob is kept, where 0.5 lets the hips rise and fall half as far. It is what makes a run
      /// look heavy or light.
      var bob = 1.0
      /// How long the steps of a gait are, where 0.5 steps half as far. Shorter steps come quicker at the same speed.
      var step = 1.0
      /// How far the body above the legs tips ahead on top of the clip's own lean, in degrees. Below zero stands it up.
      var lean = 0.0
      /// Whether something long that the right hand holds, like a staff, slides through it to stay out of the floor.
      var slides = false
      /// Whether the right hand keeps something it leans on, like a cane, where the held clip has it. Only the swing of the
      /// clip's own hand moves it, so the body goes over it rather than taking it along.
      var plants = false
      /// How high a planted cane is lifted and stamped down again, in arms. It rises as far as the clip's own hand does,
      /// straight up from where it stands, instead of swinging along with it.
      var stamps = 0.0
      /// How firmly the weight stays where the first character carries it. Zero lets it fall where it may.
      var balance = 1.0
      /// How hard the body keeps its turns while its hands and feet are brought into place, where 1 is natural.
      var stiffness = 1.0
      /// A clip of the second character that poses every joint the first one doesn't have, such as what the hands hold.
      var hold: String?
      /// The arms that keep the held clip's pose, for a shield held up through a walk.
      var arms = Arms.none
      /// Whether the hands stay turned on the forearms the way they are in the held clip, so a sword that is carried
      /// points the same way however the arm swings.
      var wrists = false
      /// How much of each arm's own swing is kept, where 0 leaves the arm the way the held clip has it. An arm that carries
      /// a sword or a shield swings less than an empty one.
      var swingLeft = 1.0
      var swingRight = 1.0
      /// How far below level what the right hand carries points, straight ahead, in degrees. Zero leaves it as it is.
      var droop = 0.0
      /// Whether the left hand keeps its grip on what the right hand carries, as it does in the held clip.
      var grips = false
      /// Whether the body faces ahead and stays over its place however the clip turns and wanders, for motion that was
      /// captured from an actor crossing a room.
      var steadies = false
      /// Whether the end of the clip meets its start, for a stretch of a longer clip that plays in a loop.
      var closes = false
      /// The seconds over which the clip leaves the held pose and comes back to it.
      var easeIn = 0.0
      var easeOut = 0.0
      /// Whether the motion goes on from the end of the clip that already has the name, from where it left the body.
      var continues = false
      /// The seconds over which a clip that goes on from another one leaves the pose that one ended in.
      var blend = 0.0
      /// The named stretches of the new clip, in seconds.
      var moments: [String: ClosedRange<Double>] = [:]

      /// How much of its own swing a part keeps, which is all of it for anything but an arm.
      nonisolated func swing(of part: Humanoid) -> Double
      {
        switch part
        {
          case .leftUpperArm,
               .leftLowerArm,
               .leftHand: swingLeft
          case .rightUpperArm,
               .rightLowerArm,
               .rightHand: swingRight
          default: 1
        }
      }
    }

    struct Failure: Error, CustomStringConvertible
    {
      var description: String
    }

    // MARK: bodies

    /// A character's body, and how each part of it would lie if it stood straight with its arms out to the sides.
    struct Body
    {
      let rig: Rig
      let solver: AvatarRig
      let joints: [Humanoid: Int]
      /// The joint above the hips that carries the whole body, if the skeleton has one.
      let carrier: Int?
      /// Every joint at rest, in its parent and in the skeleton.
      let rest: [Transform]
      let placed: [Transform]
      /// The turn from the skeleton's space to the body's, where x is to its left, y is up and z is ahead.
      let frame: SIMD4<Double>
      /// How each joint is turned in the body's space when it stands straight with its arms out.
      let straight: [Int: SIMD4<Double>]
      let leg: Double
      let arm: Double
      /// Where the weight sits from the hips at rest, which is further back for a body with a pack or a cloak.
      let weight: SIMD3<Double>

      nonisolated init?(_ rig: Rig)
      {
        let rest = FullBody.rigid(Posing.forward(rig, rig.restJointToParent), rig.parents)
        let bones = rig.names.indices.map
        {
          AvatarRig.Bone(name: rig.names[$0],
                         parent: rig.parents[$0],
                         rest: rest[$0])
        }
        guard let solver = AvatarRig(bones: bones, body: FullBody.parts(rig)) else { return nil }

        let joints = solver.joints
        let placed = solver.globals(rest)
        let up = Akari.Math.normalize(solver.up)
        let ahead = Akari.Math.normalize(solver.forward)
        let frame = Posing.conjugate(Pose.quaternion(x: Akari.Math.cross(up, ahead),
                                                     y: up,
                                                     z: ahead))
        func place(_ part: Humanoid) -> SIMD3<Double>
        {
          joints[part].map { placed[$0].translation } ?? SIMD3()
        }

        // The limbs of two characters may rest in different poses, so each one is measured from lying straight.
        var straight: [Int: SIMD4<Double>] = [:]
        for joint in joints.values
        {
          straight[joint] = Posing.multiply(frame, placed[joint].rotation)
        }
        func lay(_ limb: [Humanoid],
                 along: SIMD3<Double>,
                 tip: Bool)
        {
          let upper = Posing.rotate(frame, place(limb[1]) - place(limb[0]))
          let lower = Posing.rotate(frame, place(limb[2]) - place(limb[1]))
          let first = Posing.between(upper, along)
          let second = Posing.multiply(Posing.between(Posing.rotate(first, lower), along), first)
          for (part, turn) in zip(limb, [
            first,
            second,
            second,
          ]) where tip || part != limb[2]
          {
            guard let joint = joints[part], let was = straight[joint] else { continue }

            straight[joint] = Pose.normalized(Posing.multiply(turn, was))
          }
        }
        for (limb, along, tip) in Self.limbs
        {
          lay(limb,
              along: along,
              tip: tip)
        }

        func length(_ limb: [Humanoid]) -> Double
        {
          Akari.Math.length(place(limb[1]) - place(limb[0])) + Akari.Math.length(place(limb[2]) - place(limb[1]))
        }
        self.rig = rig
        self.solver = solver
        self.joints = joints
        self.rest = rest
        self.placed = placed
        self.frame = frame
        self.straight = straight
        leg = length(Self.limbs[2].joints)
        arm = length(Self.limbs[0].joints)
        let above = joints[.hips].map { rig.parents[$0] } ?? -1
        carrier = above >= 0 ? above : nil
        solver.begin(rest)
        weight = solver.solve(AvatarRig.Settings(limits: false)) == nil
          ? SIMD3()
          : Posing.rotate(frame, solver.centerOfMass - place(.hips))
        guard leg > 1e-9, arm > 1e-9 else { return nil }
      }

      private nonisolated static let limbs: [(joints: [Humanoid], along: SIMD3<Double>, tip: Bool)] = [
        ([
          .leftUpperArm,
          .leftLowerArm,
          .leftHand,
        ], SIMD3(1, 0, 0), true),
        ([
          .rightUpperArm,
          .rightLowerArm,
          .rightHand,
        ], SIMD3(-1, 0, 0), true),
        ([
          .leftUpperLeg,
          .leftLowerLeg,
          .leftFoot,
        ], SIMD3(0, -1, 0), false),
        ([
          .rightUpperLeg,
          .rightLowerLeg,
          .rightFoot,
        ], SIMD3(0, -1, 0), false),
      ]

      /// Takes a place in the skeleton to one in the body's space.
      nonisolated func inward(_ v: SIMD3<Double>) -> SIMD3<Double>
      {
        Posing.rotate(frame, v)
      }

      nonisolated func outward(_ v: SIMD3<Double>) -> SIMD3<Double>
      {
        Posing.rotate(Posing.conjugate(frame), v)
      }

      nonisolated func place(_ part: Humanoid,
                             _ placed: [Transform]) -> SIMD3<Double>?
      {
        joints[part].map { inward(placed[$0].translation) }
      }

      /// The middle of the shoulders.
      nonisolated func shoulders(_ placed: [Transform]) -> SIMD3<Double>
      {
        ((place(.leftUpperArm, placed) ?? SIMD3()) + (place(.rightUpperArm, placed) ?? SIMD3())) / 2
      }
    }

    // MARK: motion

    /// How a body stands at one moment, in terms that fit any body.
    private struct Stance
    {
      /// How far each part is turned from standing straight.
      var turns: [Humanoid: SIMD4<Double>] = [:]
      /// How far the carrier has moved and turned since the start of the clip, in legs.
      var travel = SIMD3<Double>()
      /// Where the hips and the feet are against where they rest, in legs.
      var hips = SIMD3<Double>()
      var feet: [Humanoid: SIMD3<Double>] = [:]
      /// Where the hands are from the middle of the shoulders, in arms.
      var hands: [Humanoid: SIMD3<Double>] = [:]
      /// How far the weight has moved from the hips since the body stood at rest, in legs.
      var weight = SIMD3<Double>()

      nonisolated init() {}
    }

    private nonisolated static let feet: [Humanoid] = [
      .leftFoot,
      .rightFoot,
    ]

    private nonisolated static let hands: [Humanoid] = [
      .leftHand,
      .rightHand,
    ]

    /// Reads how a body stands in a pose of its own rig.
    private nonisolated static func stance(_ body: Body,
                                           _ jointToParent: [Matrix],
                                           from start: SIMD3<Double>,
                                           weighed: Bool) -> Stance
    {
      let locals = FullBody.rigid(Posing.forward(body.rig, jointToParent), body.rig.parents)
      let placed = body.solver.globals(locals)
      var out = Stance()
      for (part, joint) in body.joints
      {
        guard let straight = body.straight[joint] else { continue }

        let now = Posing.multiply(body.frame, placed[joint].rotation)
        out.turns[part] = Pose.normalized(Posing.multiply(now, Posing.conjugate(straight)))
      }
      if let carrier = body.carrier
      {
        out.travel = body.inward(placed[carrier].translation - body.placed[carrier].translation) - start
      }
      func moved(_ part: Humanoid) -> SIMD3<Double>
      {
        guard let now = body.place(part, placed), let rest = body.place(part, body.placed) else { return SIMD3() }

        return (now - rest - start) / body.leg
      }
      out.hips = moved(.hips)
      for foot in feet
      {
        out.feet[foot] = moved(foot)
      }
      let middle = body.shoulders(placed)
      for hand in hands
      {
        guard let place = body.place(hand, placed) else { continue }

        out.hands[hand] = (place - middle) / body.arm
      }
      if weighed
      {
        body.solver.begin(locals)
        if body.solver.solve(AvatarRig.Settings(limits: false)) != nil, let hips = body.place(.hips, placed)
        {
          out.weight = (body.inward(body.solver.centerOfMass) - hips - body.weight) / body.leg
        }
      }
      out.travel /= body.leg
      return out
    }

    /// Where the carrier starts, so that a clip cut from the middle of a longer one still begins at the origin.
    private nonisolated static func start(_ body: Body,
                                          _ jointToParent: [Matrix]) -> SIMD3<Double>
    {
      guard let carrier = body.carrier else { return SIMD3() }

      let placed = Posing.forward(body.rig, jointToParent)
      let moved = body.inward(Pose.row(placed[carrier], 3) - body.placed[carrier].translation)
      return SIMD3(moved.x, 0, moved.z)
    }

    private nonisolated static func across(_ part: Humanoid) -> Humanoid
    {
      let name = part.rawValue
      if name.hasPrefix("left") { return Humanoid(rawValue: "right" + name.dropFirst(4)) ?? part }
      if name.hasPrefix("right") { return Humanoid(rawValue: "left" + name.dropFirst(5)) ?? part }

      return part
    }

    /// Returns a stance with left and right changed over.
    private nonisolated static func mirrored(_ stance: Stance) -> Stance
    {
      func flip(_ v: SIMD3<Double>) -> SIMD3<Double>
      {
        SIMD3(-v.x, v.y, v.z)
      }
      var out = stance
      out.turns = [:]
      for (part, q) in stance.turns
      {
        out.turns[across(part)] = SIMD4(q.x,
                                        -q.y,
                                        -q.z,
                                        q.w)
      }
      out.feet = [:]
      for (part, place) in stance.feet
      {
        out.feet[across(part)] = flip(place)
      }
      out.hands = [:]
      for (part, place) in stance.hands
      {
        out.hands[across(part)] = flip(place)
      }
      out.travel = flip(stance.travel)
      out.hips = flip(stance.hips)
      out.weight = flip(stance.weight)
      return out
    }

    /// Turns a stretch of captured motion until the body faces ahead over all of it, and counts the even part of its way
    /// as travel, so what is left of it is the sway of the body.
    private nonisolated static func steadied(_ stances: [Stance],
                                             _ body: Body) -> [Stance]
    {
      func rest(_ part: Humanoid) -> SIMD3<Double>
      {
        (body.place(part, body.placed) ?? SIMD3()) / body.leg
      }
      var ahead = SIMD3<Double>()
      for stance in stances
      {
        guard let hips = stance.turns[.hips] else { continue }

        let way = Posing.rotate(hips, SIMD3(0, 0, 1))
        ahead += Akari.Math.normalize(SIMD3(way.x, 0, way.z))
      }
      guard Akari.Math.length(ahead) > 1e-6, let first = stances.first, let last = stances.last else { return stances }

      let turn = Posing.axis(SIMD3(0, 1, 0), -atan2(ahead.x, ahead.z))
      let begun = first.hips
      let gone = (last.hips - begun) / Double(max(stances.count - 1, 1))

      // The body sways to both sides of its way, so the way runs through the middle of it.
      let middle = stances.enumerated().reduce(SIMD3<Double>())
      { sum, each in
        sum + each.element.hips - begun - gone * Double(each.offset)
      } / Double(stances.count)

      // Actors watch the floor or the edge of the room, so the head is brought back until it looks ahead on the whole.
      var looks = SIMD3<Double>()
      for stance in stances
      {
        guard let head = stance.turns[.head] else { continue }

        looks += Posing.rotate(turn, Posing.rotate(head, SIMD3(0, 0, 1)))
      }
      let aside = atan2(looks.x, looks.z)
      let down = atan2(-looks.y, Akari.Math.length(SIMD3(looks.x, 0, looks.z)))
      func level(_ share: Double) -> SIMD4<Double>
      {
        Posing.multiply(Posing.axis(SIMD3(1, 0, 0), -down * share), Posing.axis(SIMD3(0, 1, 0), -aside * share))
      }

      return stances.enumerated().map
      { i, stance in
        var out = stance
        for (part, was) in stance.turns
        {
          out.turns[part] = Pose.normalized(Posing.multiply(turn, was))
        }
        for (part, share) in [
          (Humanoid.neck, 0.5),
          (Humanoid.head, 0.95),
        ]
        {
          guard let was = out.turns[part] else { continue }

          out.turns[part] = Pose.normalized(Posing.multiply(level(share), was))
        }
        var origin = begun + middle
        origin.y = 0
        let way = SIMD3(gone.x, 0, gone.z) * Double(i)
        out.travel = Posing.rotate(turn, way)
        out.hips = Posing.rotate(turn, stance.hips - origin)
        for (part, place) in stance.feet
        {
          // Where a foot rests beside the body turns with it too.
          out.feet[part] = Posing.rotate(turn, place + rest(part) - rest(.hips) - origin) - rest(part) + rest(.hips)
        }
        for (part, place) in stance.hands
        {
          out.hands[part] = Posing.rotate(turn, place)
        }
        out.weight = Posing.rotate(turn, stance.weight)
        return out
      }
    }

    /// Spreads what is left between the end of a loop and its start over all of it, so that it plays around without a
    /// seam.
    private nonisolated static func closed(_ stances: [Stance]) -> [Stance]
    {
      guard let first = stances.first, let last = stances.last, stances.count > 2 else { return stances }

      return stances.enumerated().map
      { i, stance in
        let share = Double(i) / Double(stances.count - 1) - 0.5
        var out = stance
        for (part, was) in stance.turns
        {
          guard let from = first.turns[part], let to = last.turns[part] else { continue }

          let left = Posing.multiply(from, Posing.conjugate(to))
          let whole = left.w < 0 ? -left : left
          let sine = Akari.Math.length(SIMD3(whole.x, whole.y, whole.z))
          guard sine > 1e-9 else { continue }

          let angle = 2 * atan2(sine, whole.w)
          let undo = Posing.axis(SIMD3(whole.x, whole.y, whole.z) / sine, angle * share)
          out.turns[part] = Pose.normalized(Posing.multiply(undo, was))
        }
        func meet(_ from: SIMD3<Double>,
                  _ to: SIMD3<Double>) -> SIMD3<Double>
        {
          (from - to) * share
        }
        let way = last.travel - first.travel
        out.hips += meet(first.hips + way, last.hips)
        for part in feet
        {
          guard let from = first.feet[part], let to = last.feet[part] else { continue }

          out.feet[part]? += meet(from + way, to)
        }
        for part in hands
        {
          guard let from = first.hands[part], let to = last.hands[part] else { continue }

          out.hands[part]? += meet(from, to)
        }
        out.weight += meet(first.weight, last.weight)
        return out
      }
    }

    /// Evens out how far the hips fall from the highest they get, and brings the feet closer to under the body. Holding
    /// the hips at their usual height instead would fold the legs up under a run while it is off the ground.
    private nonisolated static func paced(_ stance: Stance,
                                          under top: Double,
                                          _ options: Options) -> Stance
    {
      var out = stance
      out.hips.y = top + (stance.hips.y - top) * options.bob
      for (part, place) in stance.feet
      {
        let under = SIMD3(stance.travel.x, place.y, stance.travel.z)
        out.feet[part] = under + (place - under) * options.step
      }
      return out
    }

    /// Lowers the hips wherever a foot is further off than its leg reaches, since a leg that is too short locks its knee
    /// and jitters there. The hips ease down and up over the `span` frames around it, all the way around a loop.
    private nonisolated static func sunk(_ stances: [Stance],
                                         on body: Body,
                                         over span: Int,
                                         loops: Bool) -> [Stance]
    {
      let most = 0.985
      let sinks = stances.map
      { stance in
        feet.compactMap
        { foot -> Double? in
          guard let limb = limbs[foot],
                let hip = body.place(limb.top, body.placed),
                let ankle = body.place(foot, body.placed),
                let place = stance.feet[foot]
          else { return nil }

          let way = (ankle - hip) / body.leg + place - stance.hips
          let below = Swift.max(most * most - way.x * way.x - way.z * way.z, 0.25).squareRoot()
          return Swift.max(-way.y - below, 0)
        }.max() ?? 0
      }
      guard sinks.count > 2, sinks.contains(where: { $0 > 0 }) else { return stances }

      // The last frame of a loop is its first one again.
      let turns = sinks.count - 1
      func around(_ values: [Double],
                  _ frame: Int) -> [Double]
      {
        (-span ... span).map
        {
          let at = frame + $0
          return values[loops ? (at % turns + turns) % turns : Swift.min(Swift.max(at, 0), turns)]
        }
      }
      let deepest = sinks.indices.map { around(sinks, $0).max() ?? 0 }
      return stances.enumerated().map
      { frame, stance in
        var out = stance
        let near = around(deepest, frame)
        out.hips.y -= near.reduce(0, +) / Double(near.count)
        return out
      }
    }

    /// Spreads a turn of an arm that happens all at once over the moments around it. An elbow may swing from one side of
    /// its shoulder to the other between two poses that both reach the same place, which no real arm does in one frame.
    private nonisolated static func calmed(_ poses: inout [[Transform]],
                                           _ body: Body,
                                           _ rate: Double)
    {
      guard poses.count > 2 else { return }

      // How far a joint may lie from halfway between the poses before and after it, in radians.
      let most = 22 * .pi / 180 * (30 / rate) * (30 / rate)
      let arms: [Humanoid] = [
        .leftUpperArm,
        .leftLowerArm,
        .leftHand,
        .rightUpperArm,
        .rightLowerArm,
        .rightHand,
      ]
      for joint in arms.compactMap({ body.joints[$0] })
      {
        for _ in 0 ..< 24
        {
          var worst = 0.0
          let was = poses.map { $0[joint] }
          for i in 1 ..< was.count - 1
          {
            let middle = mix(was[i - 1], was[i + 1], 0.5)
            let same = min(abs((middle.rotation * was[i].rotation).sum()), 1)
            let off = 2 * acos(same)
            guard off > most else { continue }

            worst = max(worst, off)
            poses[i][joint].rotation = mix(was[i], middle, 0.6 * (off - most) / off).rotation
          }
          if worst < most * 1.05 { break }
        }
      }
    }

    /// Slides what the right hand holds through it along its own length, until neither end is in the floor. The ends are
    /// the two joints on it that lie the furthest apart.
    private nonisolated static func slide(_ poses: inout [[Transform]],
                                          _ body: Body,
                                          _ gap: Double)
    {
      let rig = body.rig
      guard let hand = body.joints[.rightHand] else { return }

      var found: (held: Int, near: Int, far: Int, length: Double)?
      for held in rig.names.indices where rig.parents[held] == hand
      {
        let ends = rig.names.indices.filter { rig.parents[$0] == held }
        for a in ends
        {
          for b in ends where b > a
          {
            let length = Akari.Math.length(body.rest[a].translation - body.rest[b].translation)
            if length > found?.length ?? 0 { found = (held, a, b, length) }
          }
        }
      }
      guard let found else { return }

      let up = body.outward(SIMD3(0, 1, 0))
      var moves = poses.map
      { pose -> Double in
        var world = Transform.identity
        var chain = [found.held]
        while let last = chain.last, rig.parents[last] >= 0
        {
          chain.append(rig.parents[last])
        }
        for joint in chain.reversed()
        {
          world = Transform(translation: world.translation + Posing.rotate(world.rotation, pose[joint].translation),
                            rotation: Pose.normalized(Posing.multiply(world.rotation, pose[joint].rotation)))
        }
        let ends = [found.near, found.far].map
        { Akari.Math.dot(world.translation + Posing.rotate(world.rotation, pose[$0].translation), up) }
        let low = min(ends[0], ends[1])
        let steep = abs(ends[1] - ends[0]) / found.length
        guard low < gap, steep > 0.05 else { return 0 }

        // Nothing slides further than half its length, or it would leave the hand.
        let way = min((gap - low) / steep, found.length * 0.5)
        return ends[0] < ends[1] ? way : -way
      }

      // It slides with the swing and not in jumps from one frame to the next.
      for _ in 0 ..< 3
      {
        let was = moves
        for i in moves.indices
        {
          let even = (was[max(i - 1, 0)] + was[i] * 2 + was[min(i + 1, was.count - 1)]) / 4
          moves[i] = abs(even) > abs(was[i]) ? even : was[i]
        }
      }
      for i in poses.indices where moves[i] != 0
      {
        let held = poses[i][found.held]
        let along = Akari.Math.normalize(poses[i][found.far].translation - poses[i][found.near].translation)
        poses[i][found.held].translation += Posing.rotate(held.rotation, along) * moves[i]
      }
    }

    /// Turns the right hand until what it carries points ahead and below level, a little out from the leg beside it.
    private nonisolated static func drooped(_ poses: inout [[Transform]],
                                            _ body: Body,
                                            _ degrees: Double)
    {
      let rig = body.rig
      guard let hand = body.joints[.rightHand] else { return }

      var found: (grip: Int, tip: Int, length: Double)?
      for grip in rig.names.indices where rig.parents[grip] == hand
      {
        for tip in rig.names.indices where rig.parents[tip] == grip
        {
          let length = Akari.Math.length(body.rest[tip].translation)
          if length > found?.length ?? 0 { found = (grip, tip, length) }
        }
      }
      guard let found else { return }

      let down = degrees * .pi / 180
      let way = body.outward(SIMD3(-0.12, -sin(down), cos(down)))
      for i in poses.indices
      {
        let placed = body.solver.globals(poses[i])
        let points = placed[found.tip].translation - placed[found.grip].translation
        let turned = Posing.multiply(Posing.between(points, way), placed[hand].rotation)
        let arm = rig.parents[hand] < 0 ? Transform.identity : placed[rig.parents[hand]]
        poses[i][hand].rotation = Pose.normalized(Posing.multiply(Posing.conjugate(arm.rotation), turned))
      }
    }

    /// Tips the body above the legs ahead, a little more from each bone of the back to the next.
    private nonisolated static func leaned(_ stance: Stance,
                                           _ degrees: Double) -> Stance
    {
      let legs: Set<Humanoid> = [
        .leftUpperLeg,
        .leftLowerLeg,
        .leftFoot,
        .leftToes,
        .rightUpperLeg,
        .rightLowerLeg,
        .rightFoot,
        .rightToes,
      ]
      var out = stance
      for (part, turn) in stance.turns where !legs.contains(part)
      {
        let share = part == .hips ? 0.4 : part == .spine ? 0.7 : 1
        out.turns[part] = Pose.normalized(Posing.multiply(Posing.axis(SIMD3(1, 0, 0), degrees * share * .pi / 180), turn))
      }
      return out
    }

    /// Turns the legs and the way they travel to the left, with the hips and the back turning part of the way.
    private nonisolated static func headed(_ stance: Stance,
                                           _ degrees: Double) -> Stance
    {
      func turn(_ share: Double) -> SIMD4<Double>
      {
        Posing.axis(SIMD3(0, 1, 0), degrees * share * .pi / 180)
      }
      let shares: [Humanoid: Double] = [
        .hips: 0.55,
        .spine: 0.3,
        .leftUpperLeg: 0.8,
        .leftLowerLeg: 0.8,
        .leftFoot: 0.6,
        .leftToes: 0.6,
        .rightUpperLeg: 0.8,
        .rightLowerLeg: 0.8,
        .rightFoot: 0.6,
        .rightToes: 0.6,
      ]
      var out = stance
      for (part, share) in shares
      {
        out.turns[part] = stance.turns[part].map { Pose.normalized(Posing.multiply(turn(share), $0)) }
      }
      let whole = turn(1)
      out.travel = Posing.rotate(whole, stance.travel)

      // Each foot steps along the new way from where it rests, so the feet stay as far apart as they stand.
      let ground = SIMD3(stance.hips.x, 0, stance.hips.z)
      out.hips = Posing.rotate(whole, ground) + SIMD3(0, stance.hips.y, 0)
      for (part, place) in stance.feet
      {
        out.feet[part] = Posing.rotate(whole, place)
      }
      return out
    }

    /// A part of the body that a character may be without, and the nearest one that moves the way it would.
    private nonisolated static func turn(_ part: Humanoid,
                                         _ stance: Stance,
                                         _ body: Body) -> SIMD4<Double>?
    {
      // A back with fewer bones takes the turn of the highest one it stands for, so the shoulders still face right.
      if part == .chest, body.joints[.upperChest] == nil, let upper = stance.turns[.upperChest] { return upper }
      if part == .spine, body.joints[.chest] == nil, let upper = stance.turns[.upperChest] ?? stance.turns[.chest] { return upper }
      if let turn = stance.turns[part] { return turn }

      return part == .upperChest ? stance.turns[.chest] : nil
    }

    // MARK: fitting

    /// The arms and legs, each with the way its middle joint points when the body stands straight with its arms out.
    private nonisolated static let limbs: [Humanoid: (top: Humanoid, middle: Humanoid, bend: SIMD3<Double>)] = [
      .leftHand: (.leftUpperArm, .leftLowerArm, SIMD3(0, 0, -1)),
      .rightHand: (.rightUpperArm, .rightLowerArm, SIMD3(0, 0, -1)),
      .leftFoot: (.leftUpperLeg, .leftLowerLeg, SIMD3(0, 0, 1)),
      .rightFoot: (.rightUpperLeg, .rightLowerLeg, SIMD3(0, 0, 1)),
    ]

    /// How far apart the ends of a limb may be when it would have to be `far`, as shares of its whole length. An elbow and
    /// a knee fold only so tight and never lock straight, and they ease into both so nothing stops dead there.
    private nonisolated static func eased(_ far: Double) -> Double
    {
      let least = 0.3
      let snug = 0.42
      let easy = 0.82
      let most = 0.97
      if far < snug { return least + (snug - least) * exp((far - snug) / (snug - least)) }
      return far > easy ? easy + (most - easy) * (1 - exp((easy - far) / (most - easy))) : far
    }

    /// Bends an arm or a leg until its end is at a place in the skeleton, with the middle joint pointing the way the limb
    /// bends. The solver starts from here, so it never finds a knee or an elbow that bends backward on its own.
    nonisolated static func reach(_ locals: inout [Transform],
                                  _ end: Humanoid,
                                  of body: Body,
                                  to place: SIMD3<Double>,
                                  turned: SIMD4<Double>,
                                  bending: SIMD3<Double>? = nil)
    {
      guard let limb = limbs[end],
            let top = body.joints[limb.top],
            let middle = body.joints[limb.middle],
            let tip = body.joints[end],
            let straight = body.straight[top]
      else { return }

      let parents = body.rig.parents
      let placed = body.solver.globals(locals)
      let root = placed[top].translation
      let first = placed[middle].translation - root
      let second = placed[tip].translation - placed[middle].translation
      let upper = Akari.Math.length(first)
      let lower = Akari.Math.length(second)
      let way = place - root
      let far = Akari.Math.length(way)
      guard upper > 1e-9, lower > 1e-9, far > 1e-9 else { return }

      // Where the middle joint points now. A limb that is nearly straight doesn't show it, so the way it always bends
      // takes over as it straightens.
      let line = Akari.Math.normalize(first + second)
      let shown = first - line * Akari.Math.dot(first, line)
      let turn = Posing.multiply(Posing.multiply(body.frame, placed[top].rotation), Posing.conjugate(straight))
      let natural = body.outward(Posing.rotate(turn, limb.bend))
      let bend = shown + natural * (upper * 0.05)

      // The furthest it may stretch, short of locking.
      let least = end == .leftHand || end == .rightHand ? (upper + lower) * 0.3 : abs(upper - lower) * 1.02
      let reach = Swift.min(Swift.max(far, least), (upper + lower) * 0.995)
      let along = way / far
      let new = bending ?? bend
      let out = new - along * Akari.Math.dot(new, along)
      guard Akari.Math.length(out) > 1e-9, Akari.Math.length(Akari.Math.cross(first, bend)) > 1e-12 else { return }

      let near = (upper * upper + reach * reach - lower * lower) / (2 * reach)
      let aside = Swift.max(upper * upper - near * near, 0).squareRoot()
      let elbow = along * near + Akari.Math.normalize(out) * aside

      /// Each bone turns with the plane the limb bends in, so neither twists about its own length.
      func axes(_ bone: SIMD3<Double>,
                _ line: SIMD3<Double>,
                _ bend: SIMD3<Double>) -> SIMD4<Double>
      {
        let x = Akari.Math.normalize(bone)
        let across = Akari.Math.cross(line, bend)
        let z = Akari.Math.normalize(across - x * Akari.Math.dot(across, x))
        return Pose.quaternion(x: x,
                               y: Akari.Math.cross(z, x),
                               z: z)
      }
      func change(_ was: SIMD3<Double>,
                  _ now: SIMD3<Double>) -> SIMD4<Double>
      {
        Posing.multiply(axes(now, along, out), Posing.conjugate(axes(was, line, bend)))
      }
      let raised = change(first, elbow)
      let folded = change(second, along * reach - elbow)

      func inside(_ rotation: SIMD4<Double>,
                  _ joint: Int,
                  _ carried: SIMD4<Double>) -> SIMD4<Double>
      {
        guard parents[joint] >= 0 else { return Pose.normalized(rotation) }

        let parent = Posing.multiply(carried, placed[parents[joint]].rotation)
        return Pose.normalized(Posing.multiply(Posing.conjugate(parent), rotation))
      }
      locals[top].rotation = inside(Posing.multiply(raised, placed[top].rotation), top, SIMD4(0, 0, 0, 1))
      locals[middle].rotation = inside(Posing.multiply(folded, placed[middle].rotation), middle, raised)
      locals[tip].rotation = inside(turned, tip, folded)
    }

    /// Fits a stance to a body and returns each joint in its parent's space.
    private nonisolated static func fit(_ stance: Stance,
                                        to body: Body,
                                        holding held: [Transform],
                                        swinging middle: SIMD3<Double>,
                                        lifting heights: ClosedRange<Double>,
                                        _ options: Options) -> [Transform]
    {
      let rig = body.rig
      let back = Posing.conjugate(body.frame)
      var parts: [Int: Humanoid] = [:]
      for (part, joint) in body.joints
      {
        parts[joint] = part
      }

      // The travel goes on the carrier. A body without one is moved by its hips, which hold the travel already.
      let travel = SIMD3(stance.travel.x, 0, stance.travel.z)
      let still = travel * (options.travels ? 1 - options.distance : 1)
      var locals = held
      var placed: [Transform] = []
      placed.reserveCapacity(locals.count)
      for joint in rig.names.indices
      {
        let p = rig.parents[joint]
        let parent = p < 0 ? Transform.identity : placed[p]
        func inside(_ place: SIMD3<Double>) -> SIMD3<Double>
        {
          Posing.rotate(Posing.conjugate(parent.rotation), place - parent.translation)
        }
        func turned(_ rotation: SIMD4<Double>) -> SIMD4<Double>
        {
          Pose.normalized(Posing.multiply(Posing.conjugate(parent.rotation), rotation))
        }

        if joint == body.carrier
        {
          locals[joint] = body.rest[joint]
          if options.travels
          {
            locals[joint].translation = inside(body.placed[joint].translation + body.outward((travel - still) * body.leg))
          }
        }
        else if let part = parts[joint],
                !options.arms.holds(part),
                !(options.wrists && hands.contains(part)),
                let turn = turn(part, stance, body),
                let straight = body.straight[joint]
        {
          locals[joint].rotation = turned(Posing.multiply(back, Posing.multiply(turn, straight)))
          let swing = options.swing(of: part)
          if swing < 1 { locals[joint].rotation = mix(held[joint], locals[joint], swing).rotation }
          if part == .hips
          {
            let place = body.placed[joint].translation + body.outward((stance.hips - still) * body.leg)
            locals[joint].translation = inside(place)
          }
        }
        placed.append(Transform(translation: parent.translation + Posing.rotate(parent.rotation, locals[joint].translation),
                                rotation: Pose.normalized(Posing.multiply(parent.rotation, locals[joint].rotation))))
      }

      // Where the feet and the hands go, and how hard they are held there.
      var goals: [(part: Humanoid, joint: Int, place: SIMD3<Double>, faces: SIMD4<Double>, pull: Double, turn: Double)] = []
      for foot in feet
      {
        guard let joint = body.joints[foot], let place = stance.feet[foot] else { continue }

        goals.append((foot,
                      joint,
                      body.placed[joint].translation + body.outward((place - still) * body.leg),
                      placed[joint].rotation,
                      50,
                      20))
      }
      if options.plants, let joint = body.joints[.rightHand]
      {
        let stands = body.solver.globals(held)
        let from = body.carrier.map { stands[$0] } ?? .identity
        let to = body.carrier.map { placed[$0] } ?? .identity
        let turn = Posing.multiply(to.rotation, Posing.conjugate(from.rotation))
        let high = Swift.max(body.inward(stands[joint].translation - from.translation).y, 1e-6)
        let hand = stance.hands[.rightHand] ?? middle
        let risen = (hand.y - heights.lowerBound) / Swift.max(heights.upperBound - heights.lowerBound, 1e-6)
        let swing = options.arms.holds(.rightHand) ? SIMD3()
          : options.stamps > 0 ? SIMD3(0, risen * options.stamps * body.arm, 0)
          : (hand - middle) * body.arm

        // The end on the floor goes twice as far as the hand, the way it does when a body walks over it.
        let tilt = Posing.axis(SIMD3(1, 0, 0), -asin(Akari.Math.clamp(swing.z / high, -0.5, 0.5)))
        let tilted = Posing.multiply(Posing.multiply(back, tilt), body.frame)
        goals.append((.rightHand,
                      joint,
                      to.translation + Posing.rotate(turn, stands[joint].translation - from.translation + body.outward(swing)),
                      Pose.normalized(Posing.multiply(turn, Posing.multiply(tilted, stands[joint].rotation))),
                      50,
                      20))
      }
      let shoulders = body.shoulders(placed)
      for hand in hands where !options.arms.holds(hand) && !(options.plants && hand == .rightHand)
      {
        guard let joint = body.joints[hand], let place = stance.hands[hand] else { continue }
        guard !(options.grips && hand == .leftHand) else { continue }

        // Arms of another length would fold shut where the first character's only bend, so the hand keeps its distance. A
        // calmer arm no longer reaches where the clip's does, so its hand stays where the arm has it.
        let isCalm = options.swing(of: hand) < 1
        var to = isCalm ? placed[joint].translation : body.outward(shoulders + place * body.arm)
        if !isCalm, let shoulder = limbs[hand].flatMap({ body.joints[$0.top] })
        {
          let way = to - placed[shoulder].translation
          let far = max(Akari.Math.length(way) / body.arm, 1e-6)
          to = placed[shoulder].translation + way * (min(eased(far), max(far, 0.42)) / far)
        }
        goals.append((hand,
                      joint,
                      to,
                      placed[joint].rotation,
                      2,
                      10))
      }
      for goal in goals
      {
        reach(&locals,
              goal.part,
              of: body,
              to: goal.place,
              turned: goal.faces)
      }

      let solver = body.solver
      solver.begin(locals)
      for goal in goals
      {
        solver.move(goal.joint,
                    to: goal.place,
                    weight: goal.pull)
        solver.turn(goal.joint,
                    to: goal.faces,
                    weight: goal.turn)
      }
      if let hips = body.joints[.hips]
      {
        solver.move(hips,
                    to: placed[hips].translation,
                    weight: 1)
        if options.balance > 0, let at = body.place(.hips, placed)
        {
          solver.balance(over: body.outward(at + body.weight + stance.weight * body.leg),
                         weight: options.balance)
        }
      }
      if let head = body.joints[.head]
      {
        solver.turn(head,
                    to: placed[head].rotation,
                    weight: 2)
      }
      let settings = AvatarRig.Settings(limits: false,
                                        stiffness: options.stiffness)
      /// The solver may still pull a hand in against its shoulder, so an elbow that folds too tight opens again.
      func opened(_ found: [Transform]) -> [Transform]
      {
        var out = found
        let at = solver.globals(found)
        for hand in hands where !options.arms.holds(hand)
        {
          guard let joint = body.joints[hand],
                let shoulder = limbs[hand].flatMap({ body.joints[$0.top] }),
                Akari.Math.length(at[joint].translation - at[shoulder].translation) < body.arm * 0.3
          else { continue }

          reach(&out,
                hand,
                of: body,
                to: at[joint].translation,
                turned: at[joint].rotation)
        }
        return out
      }
      guard let solved = solver.solve(settings).map(opened) else { return locals }
      guard options.grips,
            let left = body.joints[.leftHand],
            let right = body.joints[.rightHand]
      else { return solved }

      // The left hand closes on the grip once the right hand is settled, since the two carry one thing between them.
      let holding = solver.globals(held)
      let from = Posing.conjugate(holding[right].rotation)
      let apart = Posing.rotate(from, holding[left].translation - holding[right].translation)
      let twist = Posing.multiply(from, holding[left].rotation)
      let now = solver.globals(solved)
      let hold = Pose.normalized(Posing.multiply(now[right].rotation, twist))
      let across = Posing.rotate(now[right].rotation, apart)

      // One hand can swing wider than two that hold the same thing, so both come in until the left one reaches it too, and
      // move off a shoulder they are too close to.
      var main = now[right].translation
      func near(_ shoulder: Humanoid,
                _ offset: SIMD3<Double>)
      {
        guard let joint = body.joints[shoulder] else { return }

        let way = main + offset - now[joint].translation
        let far = max(Akari.Math.length(way) / body.arm, 1e-6)
        main += way * ((eased(far) - far) / far)
      }
      for _ in 0 ..< 12
      {
        near(.leftUpperArm, across)
        near(.rightUpperArm, SIMD3())
      }
      let grip = main + across

      // Its elbow hangs down and out while the arm reaches ahead, and is carried along as the arm swings elsewhere.
      let chest = stance.turns[.upperChest] ?? stance.turns[.chest] ?? SIMD4(0, 0, 0, 1)
      var bend: SIMD3<Double>?
      if let shoulder = body.joints[.leftUpperArm]
      {
        let way = Posing.rotate(Posing.conjugate(chest), body.inward(grip - now[shoulder].translation))
        let swung = Posing.between(SIMD3(-0.15, -0.35, 0.92), way)
        bend = body.outward(Posing.rotate(chest, Posing.rotate(swung, SIMD3(0.6, -0.8, 0))))
      }
      var gripping = solved
      reach(&gripping,
            .rightHand,
            of: body,
            to: main,
            turned: now[right].rotation)
      reach(&gripping,
            .leftHand,
            of: body,
            to: grip,
            turned: hold,
            bending: bend)
      solver.begin(gripping)
      for part in feet + [.rightHand]
      {
        guard let joint = body.joints[part] else { continue }

        solver.move(joint,
                    to: joint == right ? main : now[joint].translation,
                    weight: 50)
        solver.turn(joint,
                    to: now[joint].rotation,
                    weight: 20)
      }
      solver.move(left,
                  to: grip,
                  weight: 50)
      solver.turn(left,
                  to: hold,
                  weight: 20)
      return solver.solve(settings).map(opened) ?? gripping
    }

    // MARK: clips

    /// Fits clips of the character `source` to the character `target` and writes each as a clip of its own, replacing any
    /// clip that has its name. Returns the paths of the new clips.
    nonisolated static func clips(_ stage: UsdStage,
                                  _ clips: [(path: String, name: String, hold: String?)],
                                  of source: Animation.Character,
                                  to target: Animation.Character,
                                  options: Options) throws -> [String]
    {
      guard let sourceRig = Posing.rig(stage, character: source), let from = Body(sourceRig)
      else { throw Failure(description: "\(source.name) has no body that Kraken can read") }
      guard let targetRig = Posing.rig(stage, character: target), let to = Body(targetRig)
      else { throw Failure(description: "\(target.name) has no body that Kraken can read") }

      return try clips.map
      { each in
        var options = options
        options.hold = each.hold
        return try clip(stage,
                        each.path,
                        from: from,
                        to: to,
                        at: home(of: each.name, target),
                        options: options)
      }
    }

    /// Returns where a clip goes, which is in place of the one with its name or else beside the character's other clips.
    private nonisolated static func home(of name: String,
                                         _ target: Animation.Character) -> Sdf.Path
    {
      let token = Posing.identifier(name)
      if let same = target.clips.first(where: { $0.name == token }) { return Sdf.Path(same.path) }

      let beside = target.clips.first.map { Sdf.Path($0.path).GetParentPath() } ?? Sdf.Path(target.root)
      return beside.AppendChild(Tf.Token(token))
    }

    /// Returns a joint part of the way from one place to another.
    private nonisolated static func mix(_ a: Transform,
                                        _ b: Transform,
                                        _ share: Double) -> Transform
    {
      let mixed = Pose.mix(Pose.Joint(translation: a.translation, rotation: a.rotation),
                           Pose.Joint(translation: b.translation, rotation: b.rotation),
                           share)
      return Transform(translation: mixed.translation, rotation: mixed.rotation)
    }

    private nonisolated static func clip(_ stage: UsdStage,
                                         _ path: String,
                                         from: Body,
                                         to: Body,
                                         at made: Sdf.Path,
                                         options: Options) throws -> String
    {
      let prim = stage.GetPrimAtPath(Sdf.Path(path))
      let keys = prim.isValid ? Animation.keyTimes(prim) : []
      guard let first = keys.first, let last = keys.last else { throw Failure(description: "there is no clip at \(path)") }

      let rate = max(stage.GetTimeCodesPerSecond(), 1)
      let begin = Swift.min(first + (options.start ?? 0) * rate, last)
      let finish = Swift.max(Swift.min(options.end.map { first + $0 * rate } ?? last, last), begin)
      let speed = Swift.max(options.speed, 0.01)
      let count = Swift.max(Int(((finish - begin) / speed).rounded()), 1)

      // What the hands hold comes from the held clip, or from the rest pose without one. So does the size of every joint,
      // since a clip hides a prop that isn't in use by shrinking it to nothing.
      var held = to.rest
      var sizes = to.rig.restJointToParent.map { Pose.joint($0).scale }
      if let hold = options.hold
      {
        let clip = stage.GetPrimAtPath(Sdf.Path(hold))
        guard clip.isValid, let time = Animation.keyTimes(clip).first else { throw Failure(description: "there is no clip at \(hold)") }

        let pose = Posing.pose(clip,
                               rig: to.rig,
                               time: time)
        held = FullBody.rigid(Posing.forward(to.rig, pose), to.rig.parents)
        sizes = pose.map { Pose.joint($0).scale }
      }

      let times = (0 ... count).map
      { frame -> Double in
        let share = Double(frame) / Double(count)
        return options.reversed ? finish + (begin - finish) * share : begin + (finish - begin) * share
      }
      let poses = times.map { Posing.pose(prim, rig: from.rig, time: $0) }
      let origin = start(from, poses[0])
      var fitted: [[Transform]] = []
      var stances = poses.map
      {
        stance(from,
               $0,
               from: origin,
               weighed: options.balance > 0)
      }
      if options.steadies { stances = steadied(stances, from) }
      if options.closes { stances = closed(stances) }
      if options.bob != 1 || options.step != 1
      {
        let top = stances.map(\.hips.y).max() ?? 0
        stances = stances.map { paced($0, under: top, options) }
        stances = sunk(stances,
                       on: to,
                       over: Int((rate * 0.06).rounded()),
                       loops: options.closes)
      }
      stances = stances.map
      { was in
        var stance = was
        if options.lean != 0 { stance = leaned(stance, options.lean) }
        if options.mirrored { stance = mirrored(stance) }
        if options.heading != 0 { stance = headed(stance, options.heading) }
        return stance
      }
      let middle = stances.reduce(SIMD3<Double>()) { $0 + ($1.hands[.rightHand] ?? SIMD3()) } / Double(Swift.max(stances.count, 1))
      let heights = stances.compactMap { $0.hands[.rightHand]?.y }
      let lifted = (heights.min() ?? 0) ... (heights.max() ?? 0)
      for stance in stances
      {
        fitted.append(fit(stance,
                          to: to,
                          holding: held,
                          swinging: middle,
                          lifting: lifted,
                          options))
      }
      calmed(&fitted, to, rate)
      if options.droop != 0 { drooped(&fitted, to, options.droop) }

      for frame in fitted.indices
      {
        let seconds = Double(frame) / rate
        let left = Double(count - frame) / rate
        let into = options.easeIn > 0 ? Swift.min(seconds / options.easeIn, 1) : 1
        let out = options.easeOut > 0 ? Swift.min(left / options.easeOut, 1) : 1
        let share = Swift.min(into, out)
        guard share < 1 else { continue }

        let eased = share * share * (3 - 2 * share)
        for joint in held.indices where joint != to.carrier
        {
          fitted[frame][joint] = mix(held[joint], fitted[frame][joint], eased)
        }
      }
      if options.travels, options.push != 0, let carrier = to.carrier
      {
        let turn = options.heading * .pi / 180
        let unit = max(UsdGeom.getMetersPerUnit(for: stage), 1e-9)
        let way = to.outward(SIMD3(sin(turn), 0, cos(turn))) * options.push / unit
        for frame in fitted.indices
        {
          let left = 1 - Double(frame) / Double(count)
          fitted[frame][carrier].translation += way * (1 - left * left)
        }
      }

      Kraken.Authoring.inDepartment(stage, for: made)
      {
        let before = stage.GetPrimAtPath(made)
        let ended = options.continues && before.isValid ? Animation.keyTimes(before).last : nil
        var gone = SIMD3<Double>()
        if let ended, let carrier = to.carrier
        {
          let left = FullBody.rigid(Posing.forward(to.rig, Posing.pose(before,
                                                                       rig: to.rig,
                                                                       time: ended)), to.rig.parents)
          gone = left[carrier].translation - fitted[0][carrier].translation
          for frame in fitted.indices where options.blend > 0
          {
            let share = Double(frame) / rate / options.blend
            guard share < 1 else { break }

            let eased = share * share * (3 - 2 * share)
            for joint in left.indices where joint != carrier
            {
              fitted[frame][joint] = mix(left[joint], fitted[frame][joint], eased)
            }
          }
        }
        // It comes after the blend, which would take a staff through the floor again on its way between two poses.
        if options.slides
        {
          let unit = max(UsdGeom.getMetersPerUnit(for: stage), 1e-9)
          slide(&fitted, to, 0.03 / unit)
        }
        if ended == nil, before.isValid { _ = stage.RemovePrim(made) }
        let clip = stage.DefinePrim(made, Tf.Token("SkelAnimation"))
        // The joints that physics swings are left to it.
        let driven = to.rig.names.indices.filter { !to.rig.swung.contains($0) }
        for (frame, pose) in fitted.enumerated()
        {
          let numbers = driven.flatMap
          { joint -> [Double] in
            let t = joint == to.carrier ? pose[joint].translation + gone : pose[joint].translation
            let r = pose[joint].rotation
            let s = sizes[joint]
            return [
              t.x,
              t.y,
              t.z,
              r.x,
              r.y,
              r.z,
              r.w,
              s.x,
              s.y,
              s.z,
            ]
          }
          _ = Pixar.HdAkariWriteSkelPose(clip,
                                         Posing.vector(driven.map { to.rig.names[$0] }),
                                         Posing.doubles(numbers),
                                         (ended ?? 0) + Double(frame))
        }
        Posing.markSequence(clip,
                            start: 0,
                            end: (ended ?? 0) + Double(count))
        if options.travels, to.carrier != nil { clip.akari.rootMotion = true }
        for (name, span) in options.moments
        {
          Animation.mark(clip, name, span)
        }
      }
      Sequencing.remix(stage, playing: made.string)
      return made.string
    }
  }

  /// What the retarget panel is set to.
  @MainActor
  final class RetargetSession: ObservableObject
  {
    /// The character whose clips are fitted to the selected one.
    @Published private(set) var source: Animation.Character?
    /// The clip to fit, or nil for every clip.
    @Published var clip: String?
    /// The selected character's own clip that poses what the source doesn't have.
    @Published var hold: String?
    /// The selected character's own clip that the new motion is added to the end of.
    @Published var after: String?
    /// What the new clip is called, or nothing to call it what the source does.
    @Published var name = ""
    /// The endings of the clips it is also made for, with commas between them. Each one holds the held clip with that
    /// ending, so one walk is fitted for everything the hands can carry.
    @Published var endings = ""
    @Published var options = Retarget.Options()

    /// The new clip's names and the clips they hold, one for the name alone and one for each ending. An ending whose
    /// held clip the character doesn't have is left out.
    func fits(_ clip: String,
              among held: [String]) -> [(name: String, hold: String?)]
    {
      let base = name.isEmpty ? clip : name
      let more = endings.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
      return [(base, hold)] + more.compactMap
      { ending in
        guard let hold else { return (base + ending, nil) }

        return held.contains(hold + ending) ? (base + ending, hold + ending) : nil
      }
    }

    @Published var working = false

    func choose(_ root: String,
                layout: Layout)
    {
      clip = nil
      options.start = nil
      options.end = nil
      layout.onStage
      { [weak self] stage in
        let found = Animation.character(stage, at: root)
        DispatchQueue.main.async { self?.source = found }
      }
    }
  }
}

extension Kraken.Layout
{
  /// Fits clips of the character at `source` to the one at `target` as one undo step. Each clip is given by its path, the
  /// name the new one takes and the clip whose pose it holds.
  func retarget(_ clips: [(path: String, name: String, hold: String?)],
                of source: String,
                to target: String,
                options: Kraken.Retarget.Options,
                then done: (@MainActor @Sendable (Result<[String], Error>) -> Void)? = nil)
  {
    checkpoint(clips.count == 1 ? "Retarget \(clips[0].name)" : "Retarget Clips")
    status = "Retargeting \(clips.count) clip\(clips.count == 1 ? "" : "s")"
    onStage
    { [weak self] stage in
      let made = Result
      { () throws -> [String] in
        guard let from = Kraken.Animation.character(stage,
                                                    at: source),
          let to = Kraken.Animation.character(stage,
                                              at: target)
        else { throw Kraken.Retarget.Failure(description: "both ends of a retarget are usd skel characters") }

        return try Kraken.Retarget.clips(stage,
                                         clips,
                                         of: from,
                                         to: to,
                                         options: options)
      }
      DispatchQueue.main.async
      {
        guard let self else { return }

        switch made
        {
          case let .success(paths): self.status = "Retargeted \(paths.count) clip\(paths.count == 1 ? "" : "s")"
          case let .failure(error): self.status = "Couldn't retarget, \(error)"
        }
        self.primsChanged()
        self.inspector.load(self.inspector.path)
        done?(made)
      }
    }
  }
}
