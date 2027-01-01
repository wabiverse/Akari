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
  /// Directions spread evenly over all ways there are, which points take theirs from by number. A number packs far
  /// smaller in a file than a direction, and the nearest one is never more than about a degree off.
  nonisolated enum Directions
  {
    /// How many there are to each side of the square that the ball of directions unfolds into.
    private static let side = 128

    static let all: [SIMD3<Float>] = (0 ..< side * side).map
    { i in
      let x = (Float(i % side) + 0.5) / Float(side) * 2 - 1
      let y = (Float(i / side) + 0.5) / Float(side) * 2 - 1
      let z = 1 - abs(x) - abs(y)
      let fold = max(-z, 0)
      return unit(SIMD3(x + (x < 0 ? fold : -fold), y + (y < 0 ? fold : -fold), z), or: SIMD3(0, 1, 0))
    }

    /// Returns the numbers of the directions nearest to `ways`, which are all one unit long.
    static func nearest(to ways: [SIMD3<Float>]) -> [Int32]
    {
      let block = 16384
      var numbers = [Int32](repeating: 0, count: ways.count)
      numbers.withUnsafeMutableBufferPointer
      { numbers in
        Kraken.concurrently((ways.count + block - 1) / block)
        { b in
          for i in b * block ..< min((b + 1) * block, ways.count)
          {
            numbers[i] = nearest(to: ways[i])
          }
        }
      }
      return numbers
    }

    private static func nearest(to way: SIMD3<Float>) -> Int32
    {
      let size = pointwiseMax(way, -way).sum()
      let flat = SIMD2(way.x, way.y) / max(size, 1e-6)
      let other = SIMD2(1 - abs(flat.y), 1 - abs(flat.x))
      let folded = way.z < 0 ? SIMD2(flat.x < 0 ? -other.x : other.x, flat.y < 0 ? -other.y : other.y) : flat
      let cell = ((folded + 1) / 2 * Float(side)).clamped(lowerBound: .zero,
                                                          upperBound: SIMD2(repeating: Float(side - 1)))
      return Int32(cell.y) * Int32(side) + Int32(cell.x)
    }
  }
}
