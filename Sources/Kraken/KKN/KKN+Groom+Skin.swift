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

extension Kraken.Groom
{
  /// The skin that hair grows on and can't go through, with its triangles sorted into boxes.
  nonisolated struct Skin
  {
    /// A place on the skin, as a triangle and how far it is toward that triangle's second and third corner.
    struct Spot
    {
      var triangle: Int
      var u: Float
      var v: Float
      var point: SIMD3<Float>
      var normal: SIMD3<Float>
    }

    let points: [SIMD3<Float>]
    let triangles: [SIMD3<Int32>]
    let normals: [SIMD3<Float>]
    let middle: SIMD3<Float>
    /// How far its box reaches from its middle.
    let radius: Float

    private let boxes: Boxes

    init(points: [SIMD3<Float>],
         triangles: [SIMD3<Int32>])
    {
      self.points = points
      self.triangles = triangles
      normals = Self.normals(points, triangles)
      boxes = Boxes(of: triangles, points)

      let low = points.reduce(points.first ?? .zero) { pointwiseMin($0, $1) }
      let high = points.reduce(points.first ?? .zero) { pointwiseMax($0, $1) }
      middle = (low + high) / 2
      radius = Akari.Math.distance(low, high) / 2
    }

    /// Which way is out of the skin at a place above it.
    func outward(at p: SIMD3<Float>,
                 isRoot: Bool) -> SIMD3<Float>
    {
      let fromMiddle = unit(p - middle, or: SIMD3(0, 1, 0))
      guard let near = nearest(to: p, within: .infinity) else { return fromMiddle }

      // Far from the skin there is no telling which side of it a place is on, so the way from it is the way out.
      let far: Float = 0.02
      let gap = p - near.point
      if Akari.Math.lengthSquared(gap) > far * far { return unit(gap, or: fromMiddle) }

      let away = unit(gap, or: near.normal)
      return isRoot || Akari.Math.dot(away, near.normal) < 0 ? near.normal : away
    }

    private static func normals(_ points: [SIMD3<Float>],
                                _ triangles: [SIMD3<Int32>]) -> [SIMD3<Float>]
    {
      // Meshes repeat points along the seams of their uvs, so the ones in the same place share a normal.
      var sums: [SIMD3<Float>: SIMD3<Float>] = [:]
      for triangle in triangles
      {
        let a = points[Int(triangle.x)]
        let b = points[Int(triangle.y)]
        let c = points[Int(triangle.z)]
        let normal = Akari.Math.cross(b - a, c - a)
        for corner in [
          a,
          b,
          c,
        ]
        {
          sums[corner, default: .zero] += normal
        }
      }
      return points.map { Kraken.Groom.unit(sums[$0] ?? .zero, or: SIMD3(0, 1, 0)) }
    }

    func corners(_ triangle: Int) -> (SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)
    {
      let corners = triangles[triangle]
      return (points[Int(corners.x)], points[Int(corners.y)], points[Int(corners.z)])
    }

    /// The place on the skin that is `u` and `v` into a triangle.
    func spot(_ triangle: Int,
              _ u: Float,
              _ v: Float) -> Spot
    {
      let (a, b, c) = corners(triangle)
      let at = triangles[triangle]
      let normal = normals[Int(at.x)] * (1 - u - v) + normals[Int(at.y)] * u + normals[Int(at.z)] * v
      return Spot(triangle: triangle,
                  u: u,
                  v: v,
                  point: a * (1 - u - v) + b * u + c * v,
                  normal: Kraken.Groom.unit(normal, or: SIMD3(0, 1, 0)))
    }

    // MARK: questions

    /// Returns the place on the skin nearest to `p`, or nil when all of it is further than `reach` away.
    func nearest(to p: SIMD3<Float>,
                 within reach: Float) -> Spot?
    {
      var best = reach * reach
      var found: (triangle: Int, u: Float, v: Float)?
      boxes.search(from: p, within: &best)
      { triangle, best in
        let (a, b, c) = corners(triangle)
        let near = Kraken.SculptVolume.closest(p,
                                               a,
                                               b,
                                               c)
        let away = Akari.Math.distanceSquared(near.point, p)
        guard away < best else { return }

        best = away
        found = (triangle, near.v, near.w)
      }
      return found.map { spot($0.triangle, $0.u, $0.v) }
    }

    /// Returns where a ray first meets the skin.
    func hit(from origin: SIMD3<Float>,
             along direction: SIMD3<Float>) -> (distance: Float, spot: Spot)?
    {
      let block = 4096
      var found = [(distance: Float, triangle: Int, u: Float, v: Float)](repeating: (.infinity, -1, 0, 0),
                                                                         count: (triangles.count + block - 1) / block)
      found.withUnsafeMutableBufferPointer
      { found in
        Kraken.concurrently(found.count)
        { b in
          for triangle in b * block ..< min((b + 1) * block, triangles.count)
          {
            let (a, second, third) = corners(triangle)
            let ab = second - a
            let ac = third - a
            let p = Akari.Math.cross(direction, ac)
            let determinant = Akari.Math.dot(ab, p)
            guard abs(determinant) > 1e-14 else { continue }

            let from = origin - a
            let u = Akari.Math.dot(from, p) / determinant
            guard u >= 0, u <= 1 else { continue }

            let q = Akari.Math.cross(from, ab)
            let v = Akari.Math.dot(direction, q) / determinant
            guard v >= 0, u + v <= 1 else { continue }

            let distance = Akari.Math.dot(ac, q) / determinant
            if distance > 1e-6, distance < found[b].distance { found[b] = (distance, triangle, u, v) }
          }
        }
      }
      return found.min { $0.distance < $1.distance }.flatMap
      { best in
        best.triangle < 0 ? nil : (best.distance, spot(best.triangle, best.u, best.v))
      }
    }

    /// Returns `p`, or the nearest place `gap` above the skin when it is under it or too close.
    func clear(_ p: SIMD3<Float>,
               by gap: Float,
               within reach: Float = 0.04) -> SIMD3<Float>
    {
      guard let spot = nearest(to: p, within: reach) else { return p }

      // Hair that hangs past the open edge of a mesh is beside it and not under it.
      let away = Akari.Math.distance(p, spot.point)
      let isUnder = Akari.Math.dot(p - spot.point, spot.normal) < -0.5 * away
      return isUnder || away < gap ? spot.point + spot.normal * gap : p
    }
  }
}
