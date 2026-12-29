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

extension Kraken.Cloth
{
  /// The garment as the hand meets it: where its points hang in the world, and the triangles between them.
  struct Surface
  {
    var points: [SIMD3<Double>] = []
    private(set) var corners: [Int32] = []

    init() {}

    init(_ start: Start)
    {
      points = start.points
      corners = Kraken.Remesh.triangulate(start.counts, start.indices, start.points.count)
    }

    /// The lowest and highest corner of the box around it, or nil when it has no points.
    var bounds: (low: SIMD3<Double>, high: SIMD3<Double>)?
    {
      guard let first = points.first else { return nil }

      return points.reduce((low: first, high: first)) { (pointwiseMin($0.low, $1), pointwiseMax($0.high, $1)) }
    }

    func nearest(to place: SIMD3<Double>) -> Int?
    {
      points.indices.min { distance($0, place) < distance($1, place) }
    }

    /// Returns where a ray first meets the garment, and the point nearest to there.
    func hit(from origin: SIMD3<Double>,
             along direction: SIMD3<Double>) -> (point: Int, at: SIMD3<Double>)?
    {
      var nearest = Double.infinity
      var triangle: Int?

      for first in stride(from: 0,
                          to: corners.count - 2,
                          by: 3)
      {
        guard let away = distance(from: origin,
                                  along: direction,
                                  to: first),
          away < nearest else { continue }

        nearest = away
        triangle = first
      }

      guard let triangle else { return nil }

      let at = origin + direction * nearest
      let around = corners[triangle ..< triangle + 3].map(Int.init)
      return around.min { distance($0, at) < distance($1, at) }.map { ($0, at) }
    }

    /// The points along the highest of these open edges, or the highest points of a garment with one edge or none.
    func top(of rims: [[Int]],
             up: Int) -> [Int]
    {
      func height(_ rim: [Int]) -> Double
      {
        rim.reduce(0.0) { $0 + points[$1][up] } / Double(max(rim.count, 1))
      }

      if rims.count > 1 { return rims.max { height($0) < height($1) } ?? [] }

      guard let bounds else { return [] }

      let near = bounds.high[up] - (bounds.high[up] - bounds.low[up]) * 0.03
      return points.indices.filter { points[$0][up] >= near }
    }

    // MARK: measures

    private func distance(_ point: Int,
                          _ place: SIMD3<Double>) -> Double
    {
      Akari.Math.length(points[point] - place)
    }

    /// How far along a ray it meets the triangle whose corners start at `first`, or nil when it misses.
    private func distance(from origin: SIMD3<Double>,
                          along direction: SIMD3<Double>,
                          to first: Int) -> Double?
    {
      let a = points[Int(corners[first])]
      let ab = points[Int(corners[first + 1])] - a
      let ac = points[Int(corners[first + 2])] - a

      let p = Akari.Math.cross(direction, ac)
      let determinant = Akari.Math.dot(ab, p)
      guard abs(determinant) > 1e-14 else { return nil }

      let toOrigin = origin - a
      let u = Akari.Math.dot(toOrigin, p) / determinant
      guard u >= 0, u <= 1 else { return nil }

      let q = Akari.Math.cross(toOrigin, ab)
      let v = Akari.Math.dot(direction, q) / determinant
      guard v >= 0, u + v <= 1 else { return nil }

      let away = Akari.Math.dot(ac, q) / determinant
      return away > 1e-6 ? away : nil
    }
  }
}
