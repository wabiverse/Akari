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
  /// How close the guides lie together at every point along them, which is how much room the strands of each one have.
  nonisolated struct Crowd
  {
    private let along: Int
    /// How many blocks of 16 guides there are.
    private let blocks: Int
    /// The guides side by side for each step along them, so that many are measured at once.
    private let x: [SIMD16<Float>]
    private let y: [SIMD16<Float>]
    private let z: [SIMD16<Float>]

    init(_ guides: Guides)
    {
      let blocks = (guides.count + 15) / 16
      along = guides.along
      self.blocks = blocks

      // Blocks that aren't full end in guides that are too far away to count.
      let far = SIMD16<Float>(repeating: 1e6)
      var x = [SIMD16<Float>](repeating: far, count: blocks * guides.along)
      var y = x
      var z = x
      for guide in 0 ..< guides.count
      {
        for k in 0 ..< guides.along
        {
          let p = guides.points[guide * guides.along + k]
          let block = k * blocks + guide / 16
          x[block][guide % 16] = p.x
          y[block][guide % 16] = p.y
          z[block][guide % 16] = p.z
        }
      }
      self.x = x
      self.y = y
      self.z = z
    }

    /// Returns how much room there is around a guide at `p`, `k` steps along it, and which way leads out of the guides
    /// that lie within `reach`. That way is short in the middle of them and up to one long at their edge.
    func room(at p: SIMD3<Float>,
              _ k: Int,
              within reach: Float) -> (radius: Float, out: SIMD3<Float>)
    {
      let scale = 1 / (reach * reach)
      var sum = SIMD16<Float>.zero
      var outX = SIMD16<Float>.zero
      var outY = SIMD16<Float>.zero
      var outZ = SIMD16<Float>.zero
      for block in k * blocks ..< (k + 1) * blocks
      {
        let dx = p.x - x[block]
        let dy = p.y - y[block]
        let dz = p.z - z[block]
        let weight = pointwiseMax(1 - (dx * dx + dy * dy + dz * dz) * scale, .zero)
        sum += weight
        outX += weight * dx
        outY += weight * dy
        outZ += weight * dz
      }

      let total = max(sum.sum(), 1)
      let out = SIMD3(outX.sum(), outY.sum(), outZ.sum()) / (total * reach) * 3
      return (reach / (2 * total).squareRoot(), out / max(Akari.Math.length(out), 1))
    }
  }
}
