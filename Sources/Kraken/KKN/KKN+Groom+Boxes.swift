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
import AkariRender

extension Kraken.Groom
{
  /// Boxes around a mesh's triangles, in groups of four inside bigger ones, which finds the nearest triangle while
  /// testing only a few of them.
  nonisolated struct Boxes
  {
    /// Four boxes side by side, so all of them are tested at once.
    private struct Group
    {
      var low = (SIMD4<Float>(repeating: .infinity), SIMD4<Float>(repeating: .infinity), SIMD4<Float>(repeating: .infinity))
      var high = (SIMD4<Float>(repeating: -.infinity),
                  SIMD4<Float>(repeating: -.infinity),
                  SIMD4<Float>(repeating: -.infinity))

      subscript(_ i: Int) -> (low: SIMD3<Float>, high: SIMD3<Float>)
      {
        get { (SIMD3(low.0[i], low.1[i], low.2[i]), SIMD3(high.0[i], high.1[i], high.2[i])) }
        set
        {
          (low.0[i], low.1[i], low.2[i]) = (newValue.low.x, newValue.low.y, newValue.low.z)
          (high.0[i], high.1[i], high.2[i]) = (newValue.high.x, newValue.high.y, newValue.high.z)
        }
      }

      /// The box around all four.
      var whole: (low: SIMD3<Float>, high: SIMD3<Float>)
      {
        (SIMD3(low.0.min(), low.1.min(), low.2.min()), SIMD3(high.0.max(), high.1.max(), high.2.max()))
      }

      /// How far `p` is from each box, squared. An empty one is endlessly far away.
      func away(from p: SIMD3<Float>) -> SIMD4<Float>
      {
        let x = pointwiseMax(pointwiseMax(low.0 - p.x, p.x - high.0), .zero)
        let y = pointwiseMax(pointwiseMax(low.1 - p.y, p.y - high.1), .zero)
        let z = pointwiseMax(pointwiseMax(low.2 - p.z, p.z - high.2), .zero)
        return x * x + y * y + z * z
      }
    }

    /// The triangles in an order that keeps neighbors together, four to each group of the lowest level.
    private let order: [Int32]
    /// Every level after the other from the lowest up, where group `i` holds the groups from `i * 4` below it.
    private var groups: [Group] = []
    private var starts: [Int] = []

    init(of triangles: [SIMD3<Int32>],
         _ points: [SIMD3<Float>])
    {
      let order = Akari.Geom.Batch.Pieces.nearbyFirst(triangles.count) { points[Int(triangles[$0 / 3][$0 % 3])] }
      self.order = order

      addLevel(over: order.count)
      { i in
        let corners = triangles[Int(order[i])]
        let a = points[Int(corners.x)]
        let b = points[Int(corners.y)]
        let c = points[Int(corners.z)]
        return (pointwiseMin(pointwiseMin(a, b), c), pointwiseMax(pointwiseMax(a, b), c))
      }
      while let start = starts.last, groups.count - start > 1
      {
        let below = groups[start...]
        addLevel(over: below.count) { below[start + $0].whole }
      }
    }

    private mutating func addLevel(over count: Int,
                                   _ box: (Int) -> (low: SIMD3<Float>, high: SIMD3<Float>))
    {
      starts.append(groups.count)
      for first in stride(from: 0,
                          to: count,
                          by: 4)
      {
        var group = Group()
        for i in first ..< min(first + 4, count)
        {
          group[i - first] = box(i)
        }
        groups.append(group)
      }
    }

    /// Visits the triangles that may be closer to `p` than `best`, the nearest boxes first. `visit` lowers `best` when
    /// its triangle is closer.
    func search(from p: SIMD3<Float>,
                within best: inout Float,
                _ visit: (_ triangle: Int, _ best: inout Float) -> Void)
    {
      guard !order.isEmpty else { return }

      groups.withUnsafeBufferPointer
      { groups in
        search(groups,
               level: starts.count - 1,
               group: 0,
               from: p,
               within: &best,
               visit)
      }
    }

    private func search(_ groups: UnsafeBufferPointer<Group>,
                        level: Int,
                        group: Int,
                        from p: SIMD3<Float>,
                        within best: inout Float,
                        _ visit: (_ triangle: Int, _ best: inout Float) -> Void)
    {
      var away = groups[starts[level] + group].away(from: p)
      for _ in 0 ..< 4
      {
        let nearest = away.min()
        guard nearest < best, let slot = (0 ..< 4).first(where: { away[$0] == nearest }) else { return }

        away[slot] = .infinity
        let inside = group * 4 + slot
        if level == 0
        {
          visit(Int(order[inside]), &best)
        }
        else
        {
          search(groups,
                 level: level - 1,
                 group: inside,
                 from: p,
                 within: &best,
                 visit)
        }
      }
    }
  }
}
