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

import Foundation

// MARK: parts of a mesh

extension Kraken.SculptSurface
{
  /// The closed bodies the surface is made of, each facing outward, with everything that has an open edge kept together
  /// as one more.
  var bodies: [Kraken.SculptSurface]
  {
    let owners = owners
    let groups = Dictionary(grouping: stride(from: 0,
                                             to: triangles.count - 2,
                                             by: 3)) { owners[Int(triangles[$0])] }
    guard groups.count > 1 else { return [self] }

    let ordered = groups.sorted { $0.key < $1.key }.map(\.value)
    let open = ordered.filter { !isClosed($0) }.flatMap(\.self)
    let closed = ordered.filter(isClosed).map
    { starts in
      let body = body(starts)
      return body.volume < 0 ? body.flipped : body
    }
    return open.isEmpty ? closed : [body(open)] + closed
  }

  /// For every point, the lowest point that a walk along the triangles reaches from it.
  private var owners: [Int32]
  {
    var above = (0 ..< Int32(points.count)).map(\.self)

    func top(_ point: Int32) -> Int32
    {
      var at = point
      while above[Int(at)] != at
      {
        above[Int(at)] = above[Int(above[Int(at)])]
        at = above[Int(at)]
      }
      return at
    }

    for t in stride(from: 0,
                    to: triangles.count - 2,
                    by: 3)
    {
      for corner in triangles[t + 1 ... t + 2]
      {
        let a = top(triangles[t])
        let b = top(corner)
        above[Int(max(a, b))] = min(a, b)
      }
    }
    return above.indices.map { top(Int32($0)) }
  }

  /// Whether every edge of the triangles that start at the given corners has a triangle on both sides.
  private func isClosed(_ starts: [Int]) -> Bool
  {
    var uses: [SIMD2<Int32>: Int] = [:]
    uses.reserveCapacity(starts.count * 2)
    for t in starts
    {
      for k in 0 ..< 3
      {
        let a = triangles[t + k]
        let b = triangles[t + (k + 1) % 3]
        if a != b { uses[SIMD2(min(a, b), max(a, b)), default: 0] += 1 }
      }
    }
    return uses.values.allSatisfy { $0 == 2 }
  }

  /// The triangles that start at the given corners as a surface of its own.
  private func body(_ starts: [Int]) -> Kraken.SculptSurface
  {
    var out = Kraken.SculptSurface()
    var moved: [Int32: Int32] = [:]
    for corner in starts.flatMap({ triangles[$0 ... $0 + 2] })
    {
      if let known = moved[corner]
      {
        out.triangles.append(known)
        continue
      }

      let index = Int32(out.points.count)
      moved[corner] = index
      out.triangles.append(index)
      out.points.append(points[Int(corner)])
      if normals.count == points.count { out.normals.append(normals[Int(corner)]) }
      if colors.count == points.count { out.colors.append(colors[Int(corner)]) }
      if mask.count == points.count { out.mask.append(mask[Int(corner)]) }
    }

    return out
  }

  /// The surface facing the other way.
  private var flipped: Kraken.SculptSurface
  {
    var out = self
    out.normals = normals.map { -$0 }
    out.triangles = stride(from: 0,
                           to: triangles.count - 2,
                           by: 3).flatMap
    { t in
      [
        triangles[t],
        triangles[t + 2],
        triangles[t + 1],
      ]
    }
    return out
  }

  /// The volume inside, which is negative for a surface that faces inward. It is measured from one of the surface's own
  /// points, so a small shape far from the middle keeps its precision.
  private var volume: Float
  {
    guard let middle = points.first else { return 0 }

    return stride(from: 0,
                  to: triangles.count - 2,
                  by: 3).reduce(0)
    { sum, t in
      let a = points[Int(triangles[t])] - middle
      let b = points[Int(triangles[t + 1])] - middle
      let c = points[Int(triangles[t + 2])] - middle
      let across = SIMD3(b.y * c.z - b.z * c.y,
                         b.z * c.x - b.x * c.z,
                         b.x * c.y - b.y * c.x)
      return sum + (a * across).sum() / 6
    }
  }
}

// MARK: melting

extension Kraken.SculptVolume
{
  /// Returns clay made from a mesh. Closed bodies that run into each other melt into one piece, with nothing left of the
  /// walls that were inside another body.
  static func melted(_ surface: Kraken.SculptSurface,
                     voxel: Float,
                     base: SIMD4<UInt8>) -> Kraken.SculptVolume
  {
    let bodies = surface.bodies
    let volume = fromMesh(bodies[0],
                          voxel: voxel,
                          base: base)
    for body in bodies.dropFirst()
    {
      volume.join(fromMesh(body,
                           voxel: voxel,
                           base: base))
    }
    return volume
  }

  /// Adds the clay of another volume with the same voxels.
  private func join(_ other: Kraken.SculptVolume)
  {
    for k in other.inside
    {
      restore(k, .inside)
    }

    for (k, brick) in other.bricks where !inside.contains(k)
    {
      let mine = densify(k)
      for i in 0 ..< Kraken.SculptBrick.count where brick.distance[i] < mine.distance[i]
      {
        mine.distance[i] = brick.distance[i]
        mine.color[i] = brick.color[i]
        mine.mask[i] = brick.mask[i]
      }
    }
    compact(Array(other.bricks.keys))
  }
}
