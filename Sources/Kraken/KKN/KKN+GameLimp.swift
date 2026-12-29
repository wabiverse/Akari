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
import Foundation
import LabAvatar

extension Kraken.GameRigs
{
  /// A rig whose bones physics carries, because its character is dead or out cold.
  struct Limp
  {
    typealias Stage = Kraken.GameStage

    /// The joint that each of the physics bones carries.
    let joints: [Int]
    /// The world scale of each of those joints, which physics leaves out.
    private let scales: [SIMD3<Double>]
    /// The seconds since the bones last moved.
    var rested = 0.0

    /// One bone of a person and how it hangs from the one above it.
    private struct Part
    {
      var parts: [Humanoid]
      var parent: Int?
      /// The part it reaches to.
      var end: [Humanoid]
      /// In meters and kilograms, for someone whose hips are 0.9 meters up.
      var radius: Double
      var mass: Double
      var swing = 0.0
      var twist = 0.0
      /// How far it bends in degrees, and whether it bends ahead like an elbow or back like a knee.
      var bend: (degrees: Double, isAhead: Bool)?
    }

    private static let body = [
      Part(parts: [.hips],
           end: [.chest, .upperChest, .neck],
           radius: 0.12,
           mass: 14),
      Part(parts: [.chest, .upperChest],
           parent: 0,
           end: [.neck, .head],
           radius: 0.13,
           mass: 18,
           swing: 35,
           twist: 20),
      Part(parts: [.neck, .head],
           parent: 1,
           end: [],
           radius: 0.09,
           mass: 5,
           swing: 40,
           twist: 35),
      Part(parts: [.leftUpperArm],
           parent: 1,
           end: [.leftLowerArm],
           radius: 0.05,
           mass: 2.5,
           swing: 100,
           twist: 40),
      Part(parts: [.leftLowerArm],
           parent: 3,
           end: [.leftHand],
           radius: 0.045,
           mass: 2,
           bend: (140, true)),
      Part(parts: [.rightUpperArm],
           parent: 1,
           end: [.rightLowerArm],
           radius: 0.05,
           mass: 2.5,
           swing: 100,
           twist: 40),
      Part(parts: [.rightLowerArm],
           parent: 5,
           end: [.rightHand],
           radius: 0.045,
           mass: 2,
           bend: (140, true)),
      Part(parts: [.leftUpperLeg],
           parent: 0,
           end: [.leftLowerLeg],
           radius: 0.07,
           mass: 8,
           swing: 65,
           twist: 20),
      Part(parts: [.leftLowerLeg],
           parent: 7,
           end: [.leftFoot],
           radius: 0.055,
           mass: 4,
           bend: (140, false)),
      Part(parts: [.rightUpperLeg],
           parent: 0,
           end: [.rightLowerLeg],
           radius: 0.07,
           mass: 8,
           swing: 65,
           twist: 20),
      Part(parts: [.rightLowerLeg],
           parent: 9,
           end: [.rightFoot],
           radius: 0.055,
           mass: 4,
           bend: (140, false)),
    ]

    /// Finds the bones of a person in a rig, standing the way `skel` has them and moving the way they moved from `was`
    /// over the last `step` seconds. Returns nil for a rig that isn't a person.
    static func start(_ rig: Stage.Rig,
                      skel: [Stage.Matrix],
                      was: [Stage.Matrix],
                      push: SIMD3<Double>,
                      step: Double,
                      world: Stage.Matrix,
                      space: Stage.Space) -> (limp: Limp, bones: [Game.LimpBone])?
    {
      var joints: [Humanoid: Int] = [:]
      for (joint, part) in Humanoid.named(rig.names, parents: rig.parents)
      {
        joints[part] = min(joints[part] ?? joint, joint)
      }

      var rest: [Stage.Matrix] = []
      for j in rig.rest.indices
      {
        let local = Stage.matrix(rig.rest[j])
        rest.append(rig.parents[j] < 0 ? local : Stage.multiply(local, rest[rig.parents[j]]))
      }
      let stood = rest.map { Stage.multiply($0, world) }
      func place(_ m: Stage.Matrix) -> SIMD3<Double>
      {
        space.game(Stage.row(m, 3)) * space.metersPerUnit
      }
      func first(_ parts: [Humanoid]) -> Int?
      {
        parts.lazy.compactMap { joints[$0] }.first
      }

      guard let hips = joints[.hips], let foot = joints[.leftFoot], let head = joints[.head] else { return nil }

      let up = SIMD3(0.0, 1.0, 0.0)
      let size = max((place(stood[hips]) - place(stood[foot])).y / 0.8, 0.1)

      // The way it faces at rest, from its left side and up.
      guard let left = joints[.leftUpperLeg], let right = joints[.rightUpperLeg] else { return nil }

      let ahead = Akari.Math.normalize(Akari.Math.cross(place(stood[left]) - place(stood[right]), up))
      var carried: [Int] = []
      var bones: [Game.LimpBone] = []
      for part in body
      {
        guard let joint = first(part.parts) else { return nil }

        let from = place(stood[joint])
        let tip = first(part.end).map { place(stood[$0]) } ?? place(stood[head]) + up * 0.12 * size
        let way = Akari.Math.normalize(tip - from)
        let hangs: Game.LimpBone.Joint = part.bend.map
        {
          .hinge(axis: Akari.Math.normalize(Akari.Math.cross(way, $0.isAhead ? ahead : -ahead)),
                 bend: $0.degrees * .pi / 180)
        } ?? .ball(swing: part.swing * .pi / 180,
                   twist: part.twist * .pi / 180)
        let now = Stage.multiply(skel[joint], world)
        let before = Stage.multiply(was[joint], world)
        var velocity = step > 1e-6 ? (place(now) - place(before)) / step : .zero
        let speed = Akari.Math.length(velocity)
        if speed > 6 { velocity *= 6 / speed }
        velocity += push
        bones.append(Game.LimpBone(parent: part.parent,
                                   joint: hangs,
                                   rest: Stage.pose(stood[joint], space),
                                   pose: Stage.pose(now, space),
                                   tip: tip,
                                   radius: part.radius * size,
                                   mass: part.mass * size * size * size,
                                   velocity: velocity))
        carried.append(joint)
      }
      return (Limp(joints: carried,
                   scales: carried.map { Stage.scale(Stage.multiply(skel[$0], world)) }), bones)
    }

    /// Breaks something into its pieces, which fly off the way it was struck and out from its middle.
    static func shatter(_ rig: Stage.Rig,
                        skel: [Stage.Matrix],
                        push: SIMD3<Double>,
                        world: Stage.Matrix,
                        space: Stage.Space) -> (limp: Limp, bones: [Game.LimpBone])?
    {
      let stood = skel.map { Stage.multiply($0, world) }
      func place(_ m: Stage.Matrix) -> SIMD3<Double>
      {
        space.game(Stage.row(m, 3)) * space.metersPerUnit
      }

      let joints = rig.pieces.indices.filter { (rig.pieces[$0] * rig.pieces[$0]).sum() > 0 }
      guard !joints.isEmpty else { return nil }

      let middle = joints.reduce(SIMD3<Double>.zero) { $0 + place(stood[$1]) } / Double(joints.count)
      let bones = joints.map
      { j -> Game.LimpBone in
        let at = place(stood[j])
        let half = rig.pieces[j] * Stage.scale(stood[j]) * space.metersPerUnit
        let out = at - middle
        let away = out / max((out * out).sum().squareRoot(), 1e-6)
        let share = Double.random(in: 0.35 ... 1.1)
        let burst = away * Double.random(in: 0.5 ... 1.6) + SIMD3(0, Double.random(in: 0.2 ... 1.8), 0)
        let spin = SIMD3(Double.random(in: -9 ... 9), Double.random(in: -9 ... 9), Double.random(in: -9 ... 9))
        return Game.LimpBone(half: half,
                             pose: Stage.pose(stood[j], space),
                             mass: max(half.x * half.y * half.z * 8 * 600, 0.1),
                             velocity: push * share + burst,
                             spin: spin)
      }
      return (Limp(joints: joints,
                   scales: joints.map { Stage.scale(stood[$0]) }), bones)
    }

    private init(joints: [Int],
                 scales: [SIMD3<Double>])
    {
      self.joints = joints
      self.scales = scales
    }

    /// Puts the joints where physics has carried them, with every other joint riding on its parent.
    func lay(_ poses: [Game.Pose],
             over locals: inout [Stage.Joint],
             parents: [Int],
             world: Stage.Matrix,
             space: Stage.Space)
    {
      guard poses.count == joints.count else { return }

      let out = Self.inverse(world)
      var placed: [Int: Stage.Matrix] = [:]
      for (k, joint) in joints.enumerated()
      {
        placed[joint] = Stage.multiply(Stage.world(poses[k],
                                                   scale: scales[k],
                                                   space), out)
      }

      var skel: [Stage.Matrix] = []
      skel.reserveCapacity(locals.count)
      for j in locals.indices
      {
        let parent = parents[j]
        if let held = placed[j]
        {
          locals[j] = Stage.joint(parent < 0 ? held : Stage.multiply(held, Self.inverse(skel[parent])))
          skel.append(held)
        }
        else
        {
          let local = Stage.matrix(locals[j])
          skel.append(parent < 0 ? local : Stage.multiply(local, skel[parent]))
        }
      }
    }

    /// Returns the inverse of a matrix whose axes stand square to each other, whatever their lengths.
    private static func inverse(_ m: Stage.Matrix) -> Stage.Matrix
    {
      let x = Stage.row(m, 0)
      let y = Stage.row(m, 1)
      let z = Stage.row(m, 2)
      let a = x / max((x * x).sum(), 1e-18)
      let b = y / max((y * y).sum(), 1e-18)
      let c = z / max((z * z).sum(), 1e-18)
      let t = Stage.row(m, 3)
      return Stage.matrix(x: SIMD3(a.x, b.x, c.x),
                          y: SIMD3(a.y, b.y, c.y),
                          z: SIMD3(a.z, b.z, c.z),
                          origin: -SIMD3((t * a).sum(), (t * b).sum(), (t * c).sum()))
    }
  }
}
