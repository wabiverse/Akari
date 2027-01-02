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

extension Kraken.Groom
{
  /// The joints that move one place, and how much each of them does.
  nonisolated struct Pull
  {
    private(set) var joints = SIMD16<Int32>.zero
    private(set) var weights = SIMD16<Float>.zero
    /// How many of the seats are taken, from the first on.
    private(set) var count = 0

    /// Adds some of what moves another place.
    mutating func add(_ other: Pull,
                      times part: Float)
    {
      guard part > 0 else { return }
      guard count > 0
      else
      {
        self = other
        weights *= part
        return
      }

      for seat in 0 ..< other.count
      {
        add(other.joints[seat], other.weights[seat] * part)
      }
    }

    /// Adds what moves a point of a skin.
    mutating func add(_ skin: Kraken.SkinWeights,
                      at point: Int,
                      times part: Float)
    {
      for place in point * skin.width ..< (point + 1) * skin.width
      {
        let weight = skin.values[place] * part
        if weight > 0 { add(skin.joints[place], weight) }
      }
    }

    mutating func add(_ joint: Int32,
                      _ weight: Float)
    {
      let seat = Self.first(joints .== joint)
      if seat < count { weights[seat] += weight }
      else if count < SIMD16<Float>.scalarCount
      {
        joints[count] = joint
        weights[count] = weight
        count += 1
      }
      else
      {
        // A place with more joints than there are seats loses its weakest.
        let weakest = Self.first(weights .== -Self.most(-weights))
        guard weight > weights[weakest] else { return }

        joints[weakest] = joint
        weights[weakest] = weight
      }
    }

    /// Whether a joint has a real part in moving it.
    func holds(_ joint: Int32) -> Bool
    {
      let seat = Self.first(joints .== joint)
      return seat < count && weights[seat] > 0.1
    }

    /// The four joints that move it the most, with weights that add up to one in steps of a 255th. Finer steps don't
    /// show, and a file of these packs far smaller.
    func strongest() -> (joints: SIMD4<Int32>, weights: SIMD4<Float>)
    {
      var joints = joints.lowHalf.lowHalf
      var kept = weights.lowHalf.lowHalf
      var left = weights
      for place in 0 ..< (count > 4 ? 4 : 0)
      {
        let most = Self.most(left)
        let seat = Self.first(left .== most)
        joints[place] = self.joints[seat]
        kept[place] = most
        left[seat] = 0
      }

      let total = kept.sum()
      return (joints, total > 0 ? (kept / total * 255).rounded(.toNearestOrAwayFromZero) / 255 : kept)
    }

    /// The greatest of the weights, found by halving.
    private static func most(_ weights: SIMD16<Float>) -> Float
    {
      let eight = pointwiseMax(weights.lowHalf, weights.highHalf)
      let four = pointwiseMax(eight.lowHalf, eight.highHalf)
      let two = pointwiseMax(four.lowHalf, four.highHalf)
      return max(two.x, two.y)
    }

    /// The first seat where `mask` holds, or 16 where it holds nowhere.
    private static func first(_ mask: SIMDMask<SIMD16<Int32>>) -> Int
    {
      let seats = SIMD16<Int32>(0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15)
      let held = SIMD16<Int32>(repeating: 16).replacing(with: seats, where: mask)
      let eight = pointwiseMin(held.lowHalf, held.highHalf)
      let four = pointwiseMin(eight.lowHalf, eight.highHalf)
      let two = pointwiseMin(four.lowHalf, four.highHalf)
      return Int(min(two.x, two.y))
    }
  }
}
