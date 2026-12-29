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
  /// Carries a rig from one clip to the next by the difference between them. The difference starts at the speed the rig
  /// already moves and dies away, so that the next clip answers at once and no joint jumps or stops dead.
  struct Inertia
  {
    private var shifts: [SIMD3<Double>] = []
    private var shiftRates: [SIMD3<Double>] = []
    private var turns: [SIMD3<Double>] = []
    private var turnRates: [SIMD3<Double>] = []
    private var scales: [SIMD3<Double>] = []
    private let stiffness: Double
    private var age = 0.0

    /// The fastest a joint carries over, in meters and radians per second.
    private static let fastestShift = 4.0
    private static let fastestTurn = 18.0

    /// Takes the pose the rig holds and the one it held a step before, along with the same two poses of the clip it
    /// moves to.
    init(from held: [Joint],
         before: [Joint],
         to next: [Joint],
         nextBefore: [Joint],
         step: Double,
         fade: Double)
    {
      stiffness = 6 / max(fade, 1e-3)
      let rate = step > 1e-6 ? 1 / step : 0
      for j in next.indices
      {
        let shift = held[j].translation - next[j].translation
        let shiftBefore = before[j].translation - nextBefore[j].translation
        shifts.append(shift)
        shiftRates.append(Self.held((shift - shiftBefore) * rate,
                                    to: Self.fastestShift))

        let turn = Self.turn(from: next[j].rotation, to: held[j].rotation)
        let spin = Self.turn(from: before[j].rotation, to: held[j].rotation)
        let nextSpin = Self.turn(from: nextBefore[j].rotation, to: next[j].rotation)
        turns.append(turn)
        turnRates.append(Self.held((spin - nextSpin) * rate,
                                   to: Self.fastestTurn))
        scales.append(held[j].scale - next[j].scale)
      }
    }

    var isSpent: Bool
    {
      age * stiffness > 10
    }

    mutating func advance(_ delta: Double)
    {
      age += delta
    }

    /// Adds what is left of the difference to the clip's pose.
    func apply(to pose: inout [Joint])
    {
      let decay = exp(-stiffness * age)
      for j in pose.indices
      {
        let shift = (shifts[j] + (shiftRates[j] + shifts[j] * stiffness) * age) * decay
        let turn = (turns[j] + (turnRates[j] + turns[j] * stiffness) * age) * decay
        pose[j].translation += shift
        pose[j].rotation = Self.turned(pose[j].rotation, by: turn)
        pose[j].scale += scales[j] * (1 + stiffness * age) * decay
      }
    }

    private static func held(_ v: SIMD3<Double>,
                             to most: Double) -> SIMD3<Double>
    {
      let length = Akari.Math.length(v)
      return length > most ? v * (most / length) : v
    }

    /// Returns the axis and angle in radians that turn one rotation onto another, the short way round.
    private static func turn(from a: SIMD4<Double>,
                             to b: SIMD4<Double>) -> SIMD3<Double>
    {
      var q = Kraken.GameStage.product(b, SIMD4(-a.x,
                                                -a.y,
                                                -a.z,
                                                a.w))
      if q.w < 0 { q = -q }
      let axis = SIMD3(q.x, q.y, q.z)
      let sine = Akari.Math.length(axis)
      return sine < 1e-9 ? axis * 2 : axis * (2 * atan2(sine, q.w) / sine)
    }

    private static func turned(_ q: SIMD4<Double>,
                               by turn: SIMD3<Double>) -> SIMD4<Double>
    {
      let angle = Akari.Math.length(turn)
      let axis = angle < 1e-9 ? turn * 0.5 : turn * (sin(angle / 2) / angle)
      return Kraken.GameStage.normalized(Kraken.GameStage.product(SIMD4(axis, cos(angle / 2)), q))
    }
  }
}
