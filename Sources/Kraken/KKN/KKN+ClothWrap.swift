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

extension Kraken.GameRigs
{
  /// Keeps limbs inside the cloth that hangs around all of them, the way a robe is drawn tight across both legs in a long
  /// stride. The solver only keeps single strands off a limb, so one that swings far would slip out between two of them.
  ///
  /// Each strand has a direction it faces out in. Every joint of it is held at least as far out that way as the limbs
  /// reach at its height, which leaves it free to swing anywhere outside of them.
  struct ClothWrap
  {
    typealias Stage = Kraken.GameStage

    /// One strand of the cloth, from its root down.
    private struct Strand
    {
      var joints: [Int]
      /// Which way it faces out from the body at rest.
      var out: SIMD3<Double>
    }

    /// A place in the skeleton and how it is turned there.
    private struct Place
    {
      var position: SIMD3<Double>
      var rotation: SIMD4<Double>
    }

    /// The part of a limb between two joints, in the pose at hand.
    private struct Limb
    {
      var from: SIMD3<Double>
      var to: SIMD3<Double>
      var radius: Double
    }

    /// The joints of the limbs inside, which the solver leaves to this.
    let inside: Set<Int>

    /// The joint that the strands hang from.
    private let holder: Int
    /// In order around the body.
    private let strands: [Strand]
    private let limbs: [(from: Int, to: Int, radius: Double)]
    /// The way down along the cloth at rest, as the holder sees it.
    private let down: SIMD3<Double>
    /// How much further out the strands are held so that the cloth between two of them, which cuts the corner, clears the
    /// limbs too.
    private let spare: Double
    /// How far a strand may lean to the side of the ones beside it for each unit it stands out from the body.
    private let lean: Double
    private let margin: Double
    private let parents: [Int]

    /// Nil for a chain that doesn't hang all the way around, such as a cape.
    init?(_ chains: Stage.Chains,
          chain: Int,
          parents: [Int],
          rest: [Stage.Joint])
    {
      let roots = [chains.roots[chain]] + chains.strands.filter { $0.chain == chain }.map(\.joint)
      let holder = parents[roots[0]]
      guard !chains.spans.isEmpty,
            holder >= 0,
            roots.count > 3,
            roots.allSatisfy({ parents[$0] == holder })
      else { return nil }

      let places = Self.places(rest, parents)
      let middle = places[holder].position
      let lines = roots.map { Self.line(from: $0, parents) }
      let falls = lines.map { places[$0[$0.count - 1]].position - places[$0[0]].position }
      let fall = Akari.Math.normalize(falls.reduce(.zero, +))

      // Find which way each strand faces, and put them in order around the body.
      let side = Self.across(fall)
      let front = Akari.Math.cross(fall, side)
      var around: [(angle: Double, joints: [Int], out: SIMD3<Double>)] = []
      for joints in lines
      {
        let halfway = places[joints[joints.count / 2]].position - middle
        let level = halfway - fall * Akari.Math.dot(halfway, fall)
        guard Akari.Math.length(level) > 1e-6 else { return nil }

        around.append((atan2(Akari.Math.dot(level, front), Akari.Math.dot(level, side)),
                       joints,
                       Akari.Math.normalize(level)))
      }
      around.sort { $0.angle < $1.angle }

      let widest = 2 * Double.pi / 3
      let gaps = around.indices.map
      { i -> Double in
        let next = i + 1 < around.count ? around[i + 1].angle : around[0].angle + 2 * .pi
        return next - around[i].angle
      }
      guard gaps.allSatisfy({ $0 < widest }) else { return nil }

      let unturned = Self.inverse(places[holder].rotation)
      self.holder = holder
      self.parents = parents
      strands = around.map { Strand(joints: $0.joints, out: Stage.turned($0.out, by: unturned)) }
      down = Stage.turned(fall, by: unturned)
      let half = Double.pi / Double(around.count)
      spare = 1 / (cos(half) * cos(half))
      lean = tan(half)
      margin = chains.settings[chain].radius
      limbs = chains.spans.flatMap
      { span in
        [
          (span.first, span.firstEnd, span.radius),
          (span.second, span.secondEnd, span.radius),
        ]
      }
      inside = Set(chains.spans.flatMap { [$0.first, $0.second] })
    }

    /// Moves the strands of a swung pose out of the limbs. `up` is the way up in the skeleton's space.
    func hold(_ locals: inout [Stage.Joint],
              up: SIMD3<Double>)
    {
      let swung = Self.places(locals, parents)
      let held = swung[holder]
      let hanging = Stage.turned(down, by: held.rotation)
      let sum = hanging - up
      let fall = Akari.Math.length(sum) > 0.2 ? Akari.Math.normalize(sum) : hanging
      let limbs = limbs.map
      {
        Limb(from: swung[$0.from].position,
             to: swung[$0.to].position,
             radius: $0.radius + margin)
      }

      // Each strand gets an axis out and one to the side, both level.
      let axes = strands.map
      { strand -> (out: SIMD3<Double>, side: SIMD3<Double>) in
        let way = Stage.turned(strand.out, by: held.rotation)
        let level = way - fall * Akari.Math.dot(way, fall)
        let out = Akari.Math.length(level) > 1e-3 ? Akari.Math.normalize(level) : Self.across(fall)
        return (out, Akari.Math.cross(fall, out))
      }

      var positions = strands.map { swung[$0.joints[0]].position }
      var turns = strands.map { _ in [SIMD4<Double>]() }
      for level in 1 ..< (strands.map(\.joints.count).max() ?? 1)
      {
        let steps = strands.map
        { strand -> SIMD3<Double> in
          guard level < strand.joints.count else { return .zero }

          return swung[strand.joints[level]].position - swung[strand.joints[level - 1]].position
        }
        let goals = goals(from: positions,
                          steps,
                          axes,
                          limbs,
                          around: held.position,
                          fall)

        for i in strands.indices where level < strands[i].joints.count
        {
          let length = Akari.Math.length(steps[i])
          let way = goals[i] - positions[i]
          guard length > 1e-9, Akari.Math.length(way) > 1e-9
          else
          {
            turns[i].append(SIMD4(0, 0, 0, 1))
            continue
          }

          turns[i].append(Self.aim(steps[i] / length, Akari.Math.normalize(way)))
          positions[i] += Akari.Math.normalize(way) * length
        }
      }

      for (strand, turns) in zip(strands, turns)
      {
        turn(strand.joints,
             by: turns,
             swung,
             &locals)
      }
    }

    /// Returns where each strand's next joint should go, given the joints it hangs from and the steps down it has swung to.
    private func goals(from positions: [SIMD3<Double>],
                       _ steps: [SIMD3<Double>],
                       _ axes: [(out: SIMD3<Double>, side: SIMD3<Double>)],
                       _ limbs: [Limb],
                       around middle: SIMD3<Double>,
                       _ fall: SIMD3<Double>) -> [SIMD3<Double>]
    {
      let rounds = 4
      var goals = zip(positions, steps).map { $0 + $1 }
      let count = goals.count
      for _ in 0 ..< rounds
      {
        let places = goals.indices.map
        { i -> SIMD3<Double> in
          let p = goals[i] - middle
          let deep = Akari.Math.dot(p, fall)
          let reach = Self.reach(of: limbs,
                                 along: axes[i].out,
                                 around: middle,
                                 fall,
                                 deep: deep)
          return SIMD3(max(Akari.Math.dot(p, axes[i].out), reach > 0 ? reach * spare : reach), Akari.Math.dot(p, axes[i].side), deep)
        }

        for i in goals.indices
        {
          // Keep a strand between its neighbors, so that none of them cross and turn the cloth inside out.
          let beside = (places[(i + 1) % count].y + places[(i + count - 1) % count].y) / 2
          let room = lean * max(places[i].x, Akari.Math.length(steps[i]) / 2)
          let aside = min(max(places[i].y, beside - room), beside + room)

          let goal = middle + axes[i].out * places[i].x + axes[i].side * aside + fall * places[i].z
          let way = goal - positions[i]
          let far = Akari.Math.length(way)
          if far > 1e-9 { goals[i] = positions[i] + way * (Akari.Math.length(steps[i]) / far) }
        }
      }
      return goals
    }

    /// Returns how far out the limbs reach at a depth, or far behind the middle where there are none.
    private static func reach(of limbs: [Limb],
                              along out: SIMD3<Double>,
                              around middle: SIMD3<Double>,
                              _ fall: SIMD3<Double>,
                              deep: Double) -> Double
    {
      var reach = -Double.infinity
      for limb in limbs
      {
        let from = limb.from - middle
        let to = limb.to - middle
        let (near, far) = (Akari.Math.dot(from, out), Akari.Math.dot(to, out))
        let (top, bottom) = (Akari.Math.dot(from, fall), Akari.Math.dot(to, fall))

        let drop = bottom - top
        let t = abs(drop) > 1e-9 ? min(max((deep - top) / drop, 0), 1) : 0.5
        let off = deep - (top + drop * t)
        guard abs(off) < limb.radius else { continue }

        // A limb that leans is cut through at a slant, which reaches further than its radius but never past its ends.
        let slant = abs(drop) > 1e-9 ? (far - near) / drop : 0
        let round = (limb.radius * limb.radius - off * off).squareRoot()
        let cut = near + (far - near) * t + round * (1 + slant * slant).squareRoot()
        reach = max(reach, min(cut, max(near, far) + round))
      }
      return reach
    }

    /// Turns the joints of a strand in the skeleton's space and writes them back inside their parents.
    private func turn(_ joints: [Int],
                      by turns: [SIMD4<Double>],
                      _ swung: [Place],
                      _ locals: inout [Stage.Joint])
    {
      guard let last = turns.last else { return }

      var above = swung[holder].rotation
      for (k, joint) in joints.enumerated()
      {
        let turned = Stage.product(k < turns.count ? turns[k] : last, swung[joint].rotation)
        locals[joint].rotation = Stage.normalized(Stage.product(Self.inverse(above), turned))
        above = turned
      }
    }

    // MARK: poses

    /// Returns a joint and the ones below it, following the first child each time.
    private static func line(from root: Int,
                             _ parents: [Int]) -> [Int]
    {
      var joints = [root]
      while let child = parents.firstIndex(of: joints[joints.count - 1])
      {
        joints.append(child)
      }
      return joints
    }

    /// Returns every joint in the skeleton's space, for joints that come after their parents.
    private static func places(_ locals: [Stage.Joint],
                               _ parents: [Int]) -> [Place]
    {
      var places: [Place] = []
      places.reserveCapacity(locals.count)
      for (i, local) in locals.enumerated()
      {
        guard parents[i] >= 0
        else
        {
          places.append(Place(position: local.translation, rotation: local.rotation))
          continue
        }

        let above = places[parents[i]]
        places.append(Place(position: above.position + Stage.turned(local.translation, by: above.rotation),
                            rotation: Stage.normalized(Stage.product(above.rotation, local.rotation))))
      }
      return places
    }

    /// Returns a unit direction square to another one.
    private static func across(_ way: SIMD3<Double>) -> SIMD3<Double>
    {
      let other = abs(way.x) < 0.7 ? SIMD3<Double>(1, 0, 0) : SIMD3<Double>(0, 0, 1)
      return Akari.Math.normalize(Akari.Math.cross(way, other))
    }

    private static func inverse(_ q: SIMD4<Double>) -> SIMD4<Double>
    {
      SIMD4(-q.x,
            -q.y,
            -q.z,
            q.w)
    }

    /// Returns the shortest rotation taking one unit direction onto another.
    private static func aim(_ from: SIMD3<Double>,
                            _ to: SIMD3<Double>) -> SIMD4<Double>
    {
      let d = Akari.Math.dot(from, to)
      if d < -0.999999 { return SIMD4(across(from), 0) }

      return Stage.normalized(SIMD4(Akari.Math.cross(from, to), 1 + d))
    }
  }
}
