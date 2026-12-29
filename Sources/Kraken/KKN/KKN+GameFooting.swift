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

extension Kraken.GameRigs
{
  /// Keeps the feet of a running character where they stand. Blends between clips, turns and changes of pace all drag a
  /// foot that carries weight, so it is held to the ground until it has to go too far, and one that has to glide to its
  /// next place is lifted there.
  struct Footing
  {
    typealias Stage = Kraken.GameStage
    typealias Joint = Stage.Joint
    typealias Posing = Kraken.Posing

    private struct Leg
    {
      var thigh: Int
      var calf: Int
      var foot: Int
      /// The bottom of the heel and the ball of the foot from the ankle, turned with the foot.
      var heel: SIMD3<Double>
      var ball: SIMD3<Double>
      /// Which way the knee points, turned with the thigh.
      var knee: SIMD3<Double>
      /// How far the foot stands from where the clip has it, in meters in the world, and how fast that goes away.
      var shift = SIMD3<Double>()
      var rate = SIMD3<Double>()
      var lift = 0.0
      var liftRate = 0.0
      var isHeld = false
      /// Where both ends of the foot were a step ago, before anything was added to them.
      var was: (heel: SIMD3<Double>, ball: SIMD3<Double>)?
    }

    private var legs: [Leg]
    private let hips: Int
    private let parents: [Int]
    private let up: SIMD3<Double>
    /// How long a leg is, in the skeleton's units.
    private let length: Double
    private var sunk = 0.0

    init?(_ rig: Stage.Rig)
    {
      let parts = Humanoid.named(rig.names, parents: rig.parents)
      func joint(_ part: Humanoid) -> Int?
      {
        parts.first { $0.value == part }?.key
      }
      guard let hips = joint(.hips) else { return nil }

      parents = rig.parents
      self.hips = hips
      let placed = Self.placed(rig.rest, rig.parents)
      var found: [Leg] = []
      var long = 0.0
      var up = SIMD3<Double>()
      for (thigh, calf, foot, toes) in [
        (Humanoid.leftUpperLeg, Humanoid.leftLowerLeg, Humanoid.leftFoot, Humanoid.leftToes),
        (Humanoid.rightUpperLeg, Humanoid.rightLowerLeg, Humanoid.rightFoot, Humanoid.rightToes),
      ]
      {
        guard let thigh = joint(thigh),
              let calf = joint(calf),
              let foot = joint(foot),
              let toes = joint(toes)
        else { return nil }

        let ankle = placed[foot].translation
        let hip = placed[thigh].translation
        long = Akari.Math.length(placed[calf].translation - hip) + Akari.Math.length(ankle - placed[calf].translation)

        // The skeleton stands on its own floor, straight down whichever of its axes the legs run along.
        let way = hip - ankle
        let most = max(abs(way.x), abs(way.y), abs(way.z))
        up = SIMD3(abs(way.x) == most ? 1 : 0,
                   abs(way.y) == most ? 1 : 0,
                   abs(way.z) == most ? 1 : 0) * (way[abs(way.x) == most ? 0 : abs(way.y) == most ? 1 : 2] < 0 ? -1 : 1)
        func grounded(_ place: SIMD3<Double>) -> SIMD3<Double>
        {
          place - up * Akari.Math.dot(place, up)
        }
        var ahead = grounded(placed[toes].translation - ankle)
        ahead = Akari.Math.normalize(ahead)
        let back = Posing.conjugate(placed[foot].rotation)
        found.append(Leg(thigh: thigh,
                         calf: calf,
                         foot: foot,
                         heel: Posing.rotate(back, grounded(ankle) - ahead * (long * 0.064) - ankle),
                         ball: Posing.rotate(back, grounded(placed[toes].translation) - ankle),
                         knee: Posing.rotate(Posing.conjugate(placed[thigh].rotation), ahead)))
      }
      guard long > 1e-9 else { return nil }

      legs = found
      length = long
      self.up = up
    }

    private static func placed(_ locals: [Joint],
                               _ parents: [Int]) -> [Joint]
    {
      var out: [Joint] = []
      out.reserveCapacity(locals.count)
      for (local, parent) in zip(locals, parents)
      {
        guard parent >= 0
        else
        {
          out.append(local)
          continue
        }

        out.append(Joint(translation: out[parent].translation + Posing.rotate(out[parent].rotation, local.translation),
                         rotation: Stage.normalized(Posing.multiply(out[parent].rotation, local.rotation))))
      }
      return out
    }

    /// Where a joint is in the skeleton, read up through the few joints above it.
    private func place(_ joint: Int,
                       _ locals: [Joint]) -> Joint
    {
      var out = locals[joint]
      var parent = parents[joint]
      while parent >= 0
      {
        let above = locals[parent]
        out = Joint(translation: above.translation + Posing.rotate(above.rotation, out.translation),
                    rotation: Posing.multiply(above.rotation, out.rotation))
        parent = parents[parent]
      }
      out.rotation = Stage.normalized(out.rotation)
      return out
    }

    /// Forgets where the feet stood, for a body that physics carries or one that is somewhere else at once.
    mutating func reset()
    {
      for i in legs.indices
      {
        legs[i].shift = SIMD3()
        legs[i].rate = SIMD3()
        legs[i].lift = 0
        legs[i].liftRate = 0
        legs[i].isHeld = false
        legs[i].was = nil
      }
      sunk = 0
    }

    /// Holds the feet of a pose over a step of `delta` seconds. `world` carries the skeleton, and `unit` is how many
    /// meters a stage unit is.
    mutating func step(_ delta: Double,
                       locals: inout [Joint],
                       world: Stage.Matrix,
                       unit: Double)
    {
      guard delta > 1e-6 else { return }

      let axes = (Stage.row(world, 0), Stage.row(world, 1), Stage.row(world, 2))
      let scale = Akari.Math.length(axes.0) * unit
      guard scale > 1e-9 else { return }

      func outside(_ v: SIMD3<Double>) -> SIMD3<Double>
      {
        (axes.0 * v.x + axes.1 * v.y + axes.2 * v.z) * unit
      }
      func inside(_ v: SIMD3<Double>) -> SIMD3<Double>
      {
        SIMD3(Akari.Math.dot(v, axes.0),
              Akari.Math.dot(v, axes.1),
              Akari.Math.dot(v, axes.2)) * unit / (scale * scale)
      }
      let origin = Stage.row(world, 3) * unit
      let high = Akari.Math.normalize(outside(up))

      // Both springs below are solved exactly over the step, so a slow frame can't throw a foot off.

      // Everything is measured against a person's leg, so a giant is held as firmly as a child.
      let size = length * scale / 0.78
      let quick = size.squareRoot()
      var short = 0.0
      var goals: [(leg: Int, ankle: Joint, goal: SIMD3<Double>)] = []
      for i in legs.indices
      {
        var leg = legs[i]
        let ankle = place(leg.foot, locals)
        let heel = ankle.translation + Posing.rotate(ankle.rotation, leg.heel)
        let ball = ankle.translation + Posing.rotate(ankle.rotation, leg.ball)
        let now = (heel: origin + outside(heel), ball: origin + outside(ball))
        let highs = (heel: Akari.Math.dot(heel, up) * scale, ball: Akari.Math.dot(ball, up) * scale)
        let low = min(highs.heel, highs.ball)
        guard let was = leg.was
        else
        {
          leg.was = now
          legs[i] = leg
          continue
        }

        leg.was = now
        let onBall = Self.smooth(0.5 + (highs.heel - highs.ball) / (0.03 * size))
        let moved = (now.heel - was.heel) + ((now.ball - was.ball) - (now.heel - was.heel)) * onBall
        let speed = Akari.Math.length(moved) / delta
        if speed > 14 * quick
        {
          // It was put somewhere else.
          leg.shift = SIMD3()
          leg.rate = SIMD3()
          leg.isHeld = false
          legs[i] = leg
          continue
        }

        let flat = moved - high * Akari.Math.dot(moved, high)
        if leg.isHeld
        {
          let next = leg.shift - flat
          if low > 0.05 * size
            || speed > 1.3 * quick
            || Akari.Math.length(next) > 0.13 * size
          {
            leg.isHeld = false
            leg.rate = SIMD3()
          }
          else { leg.shift = next }
        }
        else if low < 0.03 * size, speed < 0.5 * quick
        {
          leg.isHeld = true
          leg.shift -= flat
        }
        if !leg.isHeld
        {
          let pull = 22 / quick
          let gone = exp(-pull * delta)
          let carried = (leg.rate + leg.shift * pull) * delta
          leg.rate = (leg.rate - carried * pull) * gone
          leg.shift = (leg.shift + carried) * gone
        }

        // A foot that glides along the floor to where it belongs steps there instead.
        let glides = !leg.isHeld
          && low < 0.025 * size
          && speed > 0.6 * quick
        let wanted = glides ? min(0.02 + 0.012 * speed / quick, 0.05) * size : 0
        let spring = 26 / quick
        let gone = exp(-spring * delta)
        let off = leg.lift - wanted
        let carried = (leg.liftRate + off * spring) * delta
        leg.liftRate = (leg.liftRate - carried * spring) * gone
        leg.lift = max(wanted + (off + carried) * gone, 0)
        legs[i] = leg

        let whole = leg.shift + high * leg.lift
        guard Akari.Math.length(whole) > 1e-4 * size else { continue }

        let goal = ankle.translation + inside(whole)
        goals.append((i, ankle, goal))
        let hip = place(leg.thigh, locals).translation
        let way = goal - hip
        let along = Akari.Math.dot(way, up)
        let aside = Akari.Math.length(way - up * along)
        let most = length * 0.99
        let below = max(most * most - aside * aside, 0).squareRoot()
        short = max(short, -along - below)
      }

      // The hips give a little where a leg would have to be longer than it is.
      sunk += (min(short, length * 0.06) - sunk) * min(20 * delta, 1)
      if sunk > length * 1e-4
      {
        let above = parents[hips] < 0 ? Joint() : place(parents[hips], locals)
        locals[hips].translation -= Posing.rotate(Posing.conjugate(above.rotation), up) * sunk
        for leg in legs.indices where !goals.contains(where: { $0.leg == leg })
        {
          let ankle = place(legs[leg].foot, locals)
          goals.append((leg, ankle, ankle.translation + up * sunk))
        }
      }
      for (i, ankle, goal) in goals
      {
        bend(legs[i],
             to: goal,
             turned: ankle.rotation,
             &locals)
      }
    }

    /// Bends a leg until its ankle is at a place in the skeleton, with the knee going on pointing the way it does.
    private func bend(_ leg: Leg,
                      to goal: SIMD3<Double>,
                      turned foot: SIMD4<Double>,
                      _ locals: inout [Joint])
    {
      let thigh = place(leg.thigh, locals)
      let calf = place(leg.calf, locals)
      let ankle = place(leg.foot, locals)
      let first = calf.translation - thigh.translation
      let second = ankle.translation - calf.translation
      let upper = Akari.Math.length(first)
      let lower = Akari.Math.length(second)
      let way = goal - thigh.translation
      let far = Akari.Math.length(way)
      guard upper > 1e-9, lower > 1e-9, far > 1e-9 else { return }

      let reach = min(max(far, abs(upper - lower) * 1.02), (upper + lower) * 0.997)
      let line = Akari.Math.normalize(first + second)
      let along = way / far
      let shown = first - line * Akari.Math.dot(first, line)
      let points = shown + Posing.rotate(thigh.rotation, leg.knee) * (upper * 0.05)

      // The leg swings over as a whole first, and then its knee opens or folds in the plane it already bends in.
      let swing = Posing.between(line, along)
      let ahead = Posing.rotate(swing, points)
      let out = ahead - along * Akari.Math.dot(ahead, along)
      guard Akari.Math.length(out) > 1e-9 else { return }

      let near = (upper * upper + reach * reach - lower * lower) / (2 * reach)
      let aside = max(upper * upper - near * near, 0).squareRoot()
      let knee = along * near + Akari.Math.normalize(out) * aside
      let raised = Posing.multiply(Posing.between(Posing.rotate(swing, first), knee), swing)
      let folded = Posing.multiply(Posing.between(Posing.rotate(swing, second), along * reach - knee), swing)

      let above = parents[leg.thigh] < 0 ? Joint() : place(parents[leg.thigh], locals)
      let newThigh = Stage.normalized(Posing.multiply(raised, thigh.rotation))
      let newCalf = Stage.normalized(Posing.multiply(folded, calf.rotation))
      locals[leg.thigh].rotation = Stage.normalized(Posing.multiply(Posing.conjugate(above.rotation), newThigh))
      locals[leg.calf].rotation = Stage.normalized(Posing.multiply(Posing.conjugate(newThigh), newCalf))
      locals[leg.foot].rotation = Stage.normalized(Posing.multiply(Posing.conjugate(newCalf), foot))
    }

    private static func smooth(_ x: Double) -> Double
    {
      let t = min(max(x, 0), 1)
      return t * t * (3 - 2 * t)
    }
  }
}
