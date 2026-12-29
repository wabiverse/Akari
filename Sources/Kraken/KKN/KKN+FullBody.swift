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
import LabAvatar

extension Kraken
{
  /// Poses a character's whole body at once. Pulling a hand brings the arm, the shoulders, the spine and the hips
  /// along as far as they need to go, while the feet and every pinned bone stay where they stand. LabAvatar solves for
  /// all of the joints together, and the result is written to the same avars that turning a bone by hand sets.
  @MainActor
  final class FullBody
  {
    typealias Pose = Posing.Pose
    typealias Matrix = Posing.Matrix

    /// What the body holds on to while a part of it is pulled.
    struct Hold: Equatable
    {
      /// Whether both feet stay planted where they stand, except one that is being pulled.
      var feet = true
      /// Whether the body's weight stays over the planted feet.
      var balance = false
      /// Whether joints stay within what a body can do.
      var limits = true
      /// Whether the head keeps facing the way it does.
      var head = true
      /// How hard the rest of the body holds its pose, where 1 is natural.
      var stiffness = 1.0
      /// The bones an animator pinned in place.
      var pins: Set<Int> = []
    }

    let rig: Posing.Rig
    /// The bones that make up the body.
    let joints: [Int]
    /// The shoulder or hip above and the hand or foot below each elbow and knee, which stay put when that is pulled.
    private let limbs: [Int: (top: Int, end: Int)]
    private let feet: [Int]
    private let solver: AvatarRig
    /// The head at rest, and the axes the body stands on at rest: across to its side, up, and ahead where it faces.
    private let head: (rest: Matrix, axes: Matrix)?

    /// The pose that a pull started from.
    private var from: Posing.Solved?
    private var began: [AvatarRig.Transform] = []
    private var placed: [AvatarRig.Transform] = []
    /// The avars each bone held when the pull started, by joint and channel.
    private var was: [Int: [String: Double]] = [:]
    /// The bones the pull has moved so far. They keep being written, so one that comes back is put back.
    private var touched: Set<Int> = []

    /// Reads the body out of a rig, or returns nil when its joints aren't named like a body's.
    init?(_ rig: Posing.Rig)
    {
      let rest = Self.rigid(Posing.forward(rig, rig.restJointToParent), rig.parents)
      let bones = rig.names.indices.map
      {
        AvatarRig.Bone(name: rig.names[$0],
                       parent: rig.parents[$0],
                       rest: rest[$0])
      }
      guard let solver = AvatarRig(bones: bones, body: Self.parts(rig)) else { return nil }

      self.rig = rig
      self.solver = solver
      joints = solver.joints.values.sorted()
      feet = [
        Humanoid.leftFoot,
        .rightFoot,
      ].compactMap { solver.joints[$0] }
      var limbs: [Int: (top: Int, end: Int)] = [:]
      for (top, mid, end) in [
        (Humanoid.leftUpperArm, Humanoid.leftLowerArm, Humanoid.leftHand),
        (.rightUpperArm, .rightLowerArm, .rightHand),
        (.leftUpperLeg, .leftLowerLeg, .leftFoot),
        (.rightUpperLeg, .rightLowerLeg, .rightFoot),
      ]
      {
        guard let top = solver.joints[top], let mid = solver.joints[mid], let end = solver.joints[end] else { continue }

        limbs[mid] = (top, end)
      }
      self.limbs = limbs
      head = Self.head(solver, Posing.forward(rig, rig.restJointToParent))
    }

    /// Finds how the head faces at rest, from the hips up to it and from the heels out to the toes.
    private static func head(_ solver: AvatarRig,
                             _ rest: [Matrix]) -> (rest: Matrix, axes: Matrix)?
    {
      func place(_ part: Humanoid) -> SIMD3<Double>?
      {
        solver.joints[part].map { Pose.row(rest[$0], 3) }
      }

      guard let joint = solver.joints[.head],
            let top = place(.head),
            let hips = place(.hips),
            let heel = place(.leftFoot),
            let toes = place(.leftToes)
      else { return nil }

      let up = Akari.Math.normalize(top - hips)
      let ahead = toes - heel
      let level = ahead - up * Akari.Math.dot(ahead, up)
      guard Akari.Math.length(level) > 1e-9 else { return nil }

      return (rest[joint], axes(facing: level, up: up))
    }

    /// The axes of something that faces a way and stands as upright as it can.
    private static func axes(facing way: SIMD3<Double>,
                             up: SIMD3<Double>) -> Matrix
    {
      let ahead = Akari.Math.normalize(way)
      let side = Akari.Math.normalize(Akari.Math.cross(up, ahead))
      return Pose.matrix(x: side,
                         y: Akari.Math.cross(ahead, side),
                         z: ahead,
                         origin: SIMD3(repeating: 0))
    }

    /// The part of the body each bone is, by its name. Many rigs number the bones of their spine and name no chest, so
    /// there the bones between the spine and the neck are the chest.
    nonisolated static func parts(_ rig: Posing.Rig) -> [Int: Humanoid]
    {
      var parts = Humanoid.named(rig.names, parents: rig.parents)
      guard !parts.values.contains(.chest),
            let spine = parts.first(where: { $0.value == .spine })?.key,
            let neck = parts.first(where: { $0.value == .neck })?.key
      else { return parts }

      var between: [Int] = []
      var p = rig.parents[neck]
      while p >= 0, p != spine
      {
        between.insert(p, at: 0)
        p = rig.parents[p]
      }
      guard p == spine, let first = between.first else { return parts }

      parts[first] = .chest
      if let last = between.last, last != first, !parts.values.contains(.upperChest) { parts[last] = .upperChest }
      return parts
    }

    /// Whether a bone can be pulled. The toes turn on their own, since pulling them says nothing about the body.
    func pulls(_ joint: Int) -> Bool
    {
      guard let part = solver.body[joint] else { return false }

      return part != .leftToes && part != .rightToes
    }

    /// The bones that stay where they stand while nothing pulls them.
    func held(_ hold: Hold) -> Set<Int>
    {
      hold.feet ? hold.pins.union(feet) : hold.pins
    }

    // MARK: pulling

    /// Starts a pull from a pose. `values` are the avars the active bone shows, so a turn past a full circle keeps
    /// counting from where it was.
    func begin(_ solved: Posing.Solved,
               active: Int?,
               values: [String: Double])
    {
      from = solved
      began = Self.rigid(solved.jointToSkeleton, rig.parents)
      placed = solver.globals(began)
      touched = []
      was = [:]
      for joint in joints
      {
        let now = Posing.channels(rig,
                                  joint: joint,
                                  jointToParent: solved.jointToParent[joint])
        var held: [String: Double] = [:]
        for (k, channel) in Posing.jointChannels.enumerated()
        {
          held[channel] = joint == active ? values[channel] ?? now[k] : now[k]
        }
        was[joint] = held
      }
      solver.begin(began)
    }

    /// Returns the avars that bring the pulled bones to their places in skeleton space, by joint and channel, or
    /// nothing when no pose does.
    func pull(_ places: [Int: SIMD3<Double>],
              holding hold: Hold) -> [Int: [String: Double]]
    {
      solver.clear()

      var places = places
      var held = held(hold)
      if places.count == 1,
         let (joint, place) = places.first,
         let end = limbs[joint]?.end,
         let swung = swivel(joint, toward: place)
      {
        places[joint] = swung
        held.insert(end)
        // The rest of the body has no reason to move, so the hips and chest hold still while the limb swings.
        held.formUnion([
          Humanoid.hips,
          .chest,
        ].compactMap { solver.joints[$0] })
      }
      held.subtract(places.keys)

      for joint in held where joints.contains(joint)
      {
        solver.move(joint,
                    to: placed[joint].translation,
                    weight: 100)
        solver.turn(joint,
                    to: placed[joint].rotation,
                    weight: 20)
      }
      for (joint, place) in places
      {
        solver.move(joint,
                    to: place,
                    weight: 10)
        // A foot lifted off the ground stays level until it is turned.
        if feet.contains(joint)
        {
          solver.turn(joint,
                      to: placed[joint].rotation,
                      weight: 2)
        }
      }
      if hold.head, let head = solver.joints[.head], !held.contains(head)
      {
        solver.turn(head,
                    to: placed[head].rotation,
                    weight: 0.5)
      }
      if hold.balance, let ground = support(held)
      {
        solver.balance(over: ground,
                       weight: 5)
      }
      return solve(hold, held: held)
    }

    /// Where an elbow or knee pulled toward a place ends up when its limb's two ends stay put, which is on the circle it
    /// can swing around the line between them. A limb held nearly straight has no such circle and is pulled freely.
    private func swivel(_ joint: Int,
                        toward place: SIMD3<Double>) -> SIMD3<Double>?
    {
      guard let limb = limbs[joint] else { return nil }

      let top = placed[limb.top].translation
      let line = placed[limb.end].translation - top
      let span = Akari.Math.length(line)
      guard span > 1e-9 else { return nil }

      let along = line / span
      let bend = placed[joint].translation - top
      let center = top + along * Akari.Math.dot(bend, along)
      let radius = Akari.Math.length(placed[joint].translation - center)
      guard radius > 0.1 * span else { return nil }

      let way = place - center
      let across = way - along * Akari.Math.dot(way, along)
      guard Akari.Math.length(across) > 1e-3 * radius else { return placed[joint].translation }

      return center + Akari.Math.normalize(across) * radius
    }

    /// Returns the avars that turn the head to face a place in skeleton space, with the neck and spine helping.
    func look(at place: SIMD3<Double>,
              holding hold: Hold) -> [Int: [String: Double]]
    {
      guard let head = solver.joints[.head] else { return [:] }

      solver.clear()
      var held = hold.pins.union(feet)
      if let hips = solver.joints[.hips] { held.insert(hips) }
      held.remove(head)
      for joint in held where joints.contains(joint)
      {
        solver.move(joint,
                    to: placed[joint].translation,
                    weight: 100)
        solver.turn(joint,
                    to: placed[joint].rotation,
                    weight: 20)
      }
      // The chest only helps when the neck can't turn far enough, so the arms stay about where they were posed.
      if let chest = solver.joints[.chest], !held.contains(chest)
      {
        solver.turn(chest,
                    to: placed[chest].rotation,
                    weight: 2)
      }
      solver.aim(head,
                 at: place,
                 weight: 5)
      // Facing a place says nothing about how the head tips to the side, so it is turned upright as well.
      if let rest = self.head
      {
        let up = Pose.row(rest.axes, 1)
        let way = place - placed[head].translation
        if Akari.Math.length(Akari.Math.cross(up, way)) > 1e-3 * Akari.Math.length(way)
        {
          let turn = Pose.multiply(Pose.gf(rest.axes).GetInverse().simd, Self.axes(facing: way, up: up))
          solver.turn(head,
                      to: Self.rigid([Pose.multiply(rest.rest, turn)], [-1])[0].rotation,
                      weight: 5)
        }
      }
      return solve(hold, held: held)
    }

    /// The middle of the feet that stand, heel to toe, which the body's weight rests over.
    private func support(_ held: Set<Int>) -> SIMD3<Double>?
    {
      let standing = [
        (Humanoid.leftFoot, Humanoid.leftToes),
        (.rightFoot, .rightToes),
      ].compactMap
      { foot, toes -> SIMD3<Double>? in
        guard let foot = solver.joints[foot], held.contains(foot) else { return nil }
        guard let toes = solver.joints[toes] else { return placed[foot].translation }

        return (placed[foot].translation + placed[toes].translation) / 2
      }
      guard !standing.isEmpty else { return nil }

      return standing.reduce(SIMD3(repeating: 0), +) / Double(standing.count)
    }

    /// Solves for the targets and turns the pose into avars.
    private func solve(_ hold: Hold,
                       held: Set<Int>) -> [Int: [String: Double]]
    {
      guard let from,
            let solved = solver.solve(AvatarRig.Settings(limits: hold.limits,
                                                         stiffness: hold.stiffness))
      else { return [:] }

      let hips = solver.joints[.hips]
      let now = solver.globals(solved)
      var out: [Int: [String: Double]] = [:]
      for joint in joints
      {
        let turned = 1 - abs((solved[joint].rotation * began[joint].rotation).sum()) > 1e-8
        let step = solved[joint].translation - began[joint].translation
        let moved = joint == hips && Akari.Math.length(step) > 1e-9
        guard turned
          || moved
          || touched.contains(joint) else { continue }

        touched.insert(joint)
        out[joint] = turn(joint, to: solved[joint].rotation)
        if joint == hips
        {
          // The solver's step is in the parent's axes at the skeleton's scale, and the avars are at the parent's own.
          let parent = rig.parents[joint]
          let scale = parent < 0 ? 1 : Akari.Math.length(Pose.row(from.jointToSkeleton[parent], 0))
          for (k, channel) in Posing.jointChannels[3 ..< 6].enumerated()
          {
            out[joint]?[channel] = (was[joint]?[channel] ?? 0) + step[k] / max(scale, 1e-9)
          }
        }
      }

      // A limb on ik takes its goal along. The goal of one that holds its place never moved, so it isn't keyed, unless
      // the limb is only partly on ik.
      for end in from.goals.keys where joints.contains(end) && (blended(end, from) || !held.contains(end))
      {
        whole(end,
              of: solved,
              from,
              &out)
        let place = now[end].translation
        out[end, default: [:]]["goalX"] = place.x
        out[end, default: [:]]["goalY"] = place.y
        out[end, default: [:]]["goalZ"] = place.z
      }
      straighten(&out, from)
      return out
    }

    /// Whether a limb is partly on ik, between its own turns and its goal.
    private func blended(_ end: Int,
                         _ from: Posing.Solved) -> Bool
    {
      (from.blends[end] ?? 1) < 0.9999
    }

    /// Gives a limb that is partly on ik a turn for each of its bones. Its own turns and its goal then make the same
    /// pose, so it stands the same however much of each it takes.
    private func whole(_ end: Int,
                       of pose: [AvatarRig.Transform],
                       _ from: Posing.Solved,
                       _ out: inout [Int: [String: Double]])
    {
      guard blended(end, from) else { return }

      let mid = rig.parents[end]
      for joint in [
        end,
        mid,
        rig.parents[mid],
      ] where joints.contains(joint) && out[joint] == nil
      {
        out[joint] = turn(joint, to: pose[joint].rotation)
      }
    }

    /// The solver has already turned the knees and elbows, so a limb it moved has no pole left to turn them again.
    private func straighten(_ out: inout [Int: [String: Double]],
                            _ solved: Posing.Solved)
    {
      for (end, pole) in solved.poles where abs(pole) > 1e-6
      {
        let mid = rig.parents[end]
        guard out[end] != nil
          || out[mid] != nil
          || out[rig.parents[mid]] != nil else { continue }

        out[end, default: [:]]["pole"] = 0
      }
    }

    /// The turn avars that give a bone a rotation in its parent's space, counted on from what it held.
    private func turn(_ joint: Int,
                      to rotation: SIMD4<Double>) -> [String: Double]
    {
      let rest = Pose.joint(rig.restJointToParent[joint]).rotation
      let degrees = Posing.degrees(Pose.normalized(Posing.multiply(Posing.conjugate(rest), rotation)))
      var out: [String: Double] = [:]
      for k in 0 ..< 3
      {
        let channel = Posing.jointChannels[k]
        let held = was[joint]?[channel] ?? 0
        out[channel] = degrees[k] + ((held - degrees[k]) / 360).rounded() * 360
      }
      return out
    }

    // MARK: mirroring

    /// Returns the avars that flip the pose left to right. With `only` some bones given, each of them is copied to the
    /// other side instead and nothing else changes.
    func mirrored(only: Set<Int> = []) -> [Int: [String: Double]]
    {
      guard let from else { return [:] }

      let side = Akari.Math.normalize(Akari.Math.cross(solver.forward, solver.up))
      let rest = Self.rigid(Posing.forward(rig, rig.restJointToParent), rig.parents)
      let stands = solver.globals(rest)
      func above(_ joint: Int) -> SIMD4<Double>
      {
        let parent = rig.parents[joint]
        return parent < 0 ? SIMD4(0, 0, 0, 1) : stands[parent].rotation
      }

      var out: [Int: [String: Double]] = [:]
      var posed = began
      for joint in joints
      {
        guard let part = solver.body[joint], let other = solver.joints[Self.across(part)] else { continue }
        guard only.isEmpty || (only.contains(joint) && other != joint) else { continue }

        // How far the bone is turned from rest, seen in the skeleton's axes, flips over the plane down the middle.
        let turned = Posing.multiply(above(joint),
                                     Posing.multiply(began[joint].rotation,
                                                     Posing.conjugate(stands[joint].rotation)))
        let axis = SIMD3(turned.x, turned.y, turned.z)
        let flipped = side * (2 * Akari.Math.dot(side, axis)) - axis
        let rotation = Pose.normalized(Posing.multiply(Posing.conjugate(above(other)),
                                                       Posing.multiply(SIMD4(flipped, turned.w),
                                                                       stands[other].rotation)))
        posed[other].rotation = rotation
        out[other] = turn(other, to: rotation)

        if part == .hips
        {
          let step = Posing.rotate(above(joint), began[joint].translation - rest[joint].translation)
          let across = step - side * (2 * Akari.Math.dot(side, step))
          let local = Posing.rotate(Posing.conjugate(above(joint)), across)
          posed[joint].translation = rest[joint].translation + local
          let parent = rig.parents[joint]
          let scale = parent < 0 ? 1 : Akari.Math.length(Pose.row(from.jointToSkeleton[parent], 0))
          for (k, channel) in Posing.jointChannels[3 ..< 6].enumerated()
          {
            out[joint]?[channel] = local[k] / max(scale, 1e-9)
          }
        }
      }

      let now = solver.globals(posed)
      for end in from.goals.keys where out[end] != nil || only.isEmpty
      {
        whole(end,
              of: posed,
              from,
              &out)
        let place = now[end].translation
        out[end, default: [:]]["goalX"] = place.x
        out[end, default: [:]]["goalY"] = place.y
        out[end, default: [:]]["goalZ"] = place.z
      }
      straighten(&out, from)
      return out
    }

    /// The same part of the body on the other side, or the part itself down the middle.
    private static func across(_ part: Humanoid) -> Humanoid
    {
      let name = part.rawValue
      if name.hasPrefix("left") { return Humanoid(rawValue: "right" + name.dropFirst(4)) ?? part }
      if name.hasPrefix("right") { return Humanoid(rawValue: "left" + name.dropFirst(5)) ?? part }

      return part
    }

    /// Every joint in its parent's space without any scale, which is how the solver takes a pose.
    nonisolated static func rigid(_ jointToSkeleton: [Matrix],
                                  _ parents: [Int]) -> [AvatarRig.Transform]
    {
      let joints = jointToSkeleton.map { Pose.joint($0) }
      return joints.indices.map
      { i in
        let joint = joints[i]
        guard parents[i] >= 0
        else
        {
          return AvatarRig.Transform(translation: joint.translation,
                                     rotation: joint.rotation)
        }

        let parent = joints[parents[i]]
        let back = Posing.conjugate(parent.rotation)
        return AvatarRig.Transform(translation: Posing.rotate(back, joint.translation - parent.translation),
                                   rotation: Pose.normalized(Posing.multiply(back, joint.rotation)))
      }
    }
  }
}
