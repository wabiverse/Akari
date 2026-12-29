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
import Foundation

extension Kraken
{
  /// The parts of a surface that are open sheets, such as a shield or a cape, and where their rims are. A sheet has no
  /// inside, so it becomes clay with a small thickness behind it, while a closed form fills solid.
  struct SculptRims
  {
    /// The perimeter squared over the area, past which an opening makes a part a sheet. A form with a small hole in it
    /// still fills solid.
    private static let smallHole: Float = 0.05

    /// Whether each triangle is part of a sheet.
    private let sheets: [Bool]
    /// The open edges of each triangle, one bit each for ab, bc and ca.
    private let edges: [UInt8]
    /// Whether each corner of each triangle is on a rim, one bit each for a, b and c.
    private let corners: [UInt8]

    /// Finds the rims of a surface, or returns nil when it has none.
    init?(_ surface: SculptSurface)
    {
      let tris = surface.triangles
      let count = tris.count / 3
      guard count > 0, !Self.open(tris).isEmpty else { return nil }

      // Points that share a place are one point here, because a mesh splits them along its texture seams.
      let points = surface.points
      var places: [SIMD3<Float>: Int32] = [:]
      places.reserveCapacity(points.count)
      let place = points.indices.map
      { i -> Int32 in
        // adding zero makes a negative zero positive
        let p = points[i] + SIMD3<Float>(repeating: 0)
        if let found = places[p] { return found }

        places[p] = Int32(i)
        return Int32(i)
      }
      let welded = tris.map { place[Int($0)] }
      let open = Self.open(welded)
      guard !open.isEmpty else { return nil }

      // each connected part is found by joining the points of its triangles
      var parents = Array(Int32(0) ..< Int32(points.count))
      func root(_ i: Int32) -> Int32
      {
        var at = i
        while parents[Int(at)] != at
        {
          parents[Int(at)] = parents[Int(parents[Int(at)])]
          at = parents[Int(at)]
        }
        return at
      }

      for t in 0 ..< count
      {
        let a = root(welded[t * 3])
        parents[Int(root(welded[t * 3 + 1]))] = a
        parents[Int(root(welded[t * 3 + 2]))] = a
      }

      var area: [Int32: Float] = [:]
      var perimeter: [Int32: Float] = [:]
      var rim = [Bool](repeating: false, count: points.count)
      for t in 0 ..< count
      {
        let a = points[Int(tris[t * 3])]
        let ab = points[Int(tris[t * 3 + 1])] - a
        let ac = points[Int(tris[t * 3 + 2])] - a
        area[root(welded[t * 3]), default: 0] += Akari.Math.length(Akari.Math.cross(ab, ac)) / 2
      }

      var edges = [UInt8](repeating: 0, count: count)
      for at in open
      {
        let t = at / 3
        let k = at % 3
        let one = Int(welded[at])
        let two = Int(welded[t * 3 + (k + 1) % 3])
        edges[t] |= 1 << UInt8(k)
        rim[one] = true
        rim[two] = true
        perimeter[root(welded[at]), default: 0] += Akari.Math.length(points[two] - points[one])
      }

      var sheets = [Bool](repeating: false, count: count)
      var corners = [UInt8](repeating: 0, count: count)
      for t in 0 ..< count
      {
        let part: Int32 = root(welded[t * 3])
        let around: Float = perimeter[part] ?? 0
        let covered: Float = area[part] ?? 0
        sheets[t] = around * around > Self.smallHole * covered

        for k in 0 ..< 3 where rim[Int(welded[t * 3 + k])]
        {
          corners[t] |= 1 << UInt8(k)
        }
      }

      self.sheets = sheets
      self.edges = edges
      self.corners = corners
    }

    /// Returns where each edge that only one triangle uses starts in the list of corners.
    private static func open(_ tris: [Int32]) -> [Int]
    {
      var edges: [(key: UInt64, at: Int)] = []
      edges.reserveCapacity(tris.count)
      for at in 0 ..< tris.count / 3 * 3
      {
        let one = tris[at]
        let two = tris[at % 3 == 2 ? at - 2 : at + 1]
        guard one != two else { continue }

        let low = UInt64(min(one, two))
        let high = UInt64(max(one, two))
        edges.append((low << 32 | high, at))
      }
      edges.sort { $0.key < $1.key }

      var found: [Int] = []
      for i in edges.indices
      {
        if i > 0, edges[i - 1].key == edges[i].key { continue }
        if i + 1 < edges.count, edges[i + 1].key == edges[i].key { continue }

        found.append(edges[i].at)
      }
      return found
    }

    /// Returns the signed distance to the clay of a sheet, or nil when the triangle is part of a closed form.
    ///
    /// - Parameters:
    ///   - t: The nearest triangle.
    ///   - weights: How much of a, b and c the nearest point on it is.
    ///   - away: The way from the nearest point to where the distance is wanted.
    ///   - normal: The way the surface faces at the nearest point.
    ///   - half: Half the thickness of the clay.
    func distance(_ t: Int,
                  weights: SIMD3<Float>,
                  away: SIMD3<Float>,
                  normal: SIMD3<Float>,
                  half: Float) -> Float?
    {
      guard sheets[t] else { return nil }

      let far = Akari.Math.length(away)
      let height = Akari.Math.dot(away, normal)
      guard onRim(t, weights)
      else
      {
        // the clay is behind the surface, so its front stays where the mesh was
        return abs((height < 0 ? -far : far) + half) - half
      }

      // past the rim, the clay rounds off
      let beside = max(far * far - height * height, 0)
      let middle = height + half
      return (beside + middle * middle).squareRoot() - half
    }

    private func onRim(_ t: Int,
                       _ weights: SIMD3<Float>) -> Bool
    {
      // a point on a corner has two weights of zero, and a point on an edge has one
      if weights.x >= 1 { return corners[t] & 1 != 0 }
      if weights.y >= 1 { return corners[t] & 2 != 0 }
      if weights.z >= 1 { return corners[t] & 4 != 0 }
      if weights.z <= 0 { return edges[t] & 1 != 0 }
      if weights.x <= 0 { return edges[t] & 2 != 0 }
      if weights.y <= 0 { return edges[t] & 4 != 0 }
      return false
    }
  }
}
