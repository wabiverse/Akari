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
import HydraKit
import OpenUSDKit

extension Kraken.SceneEdit
{
  /// The normals a mesh came with, when they say more than its faces do. They stay on the parts an edit leaves alone.
  struct KeptNormals
  {
    /// How closely two directions have to agree to count as the same one, as a cosine.
    private static let same: Float = 0.995
    /// The widest corner that still shades round, as a cosine.
    private static let round: Float = 0.766
    /// The share of corners that have to differ from what the faces alone would give.
    private static let least: Float = 0.01

    private let former: Kraken.Decimate.Input
    private let normals: [SIMD3<Float>]

    /// Reads the normals of a mesh, or returns nil when smoothing its faces gives the same ones.
    nonisolated init?(_ prim: UsdPrim,
                      _ mesh: Mesh)
    {
      var former = Kraken.Decimate.Input()
      former.points = vectors(mesh.points, as: SIMD3<Float>.self)
      former.counts = mesh.counts
      former.indices = mesh.indices
      guard let normals = Kraken.Decimate.normals(prim, Pixar.UsdGeomMesh(prim), former),
            !normals.isEmpty,
            normals.count == former.indices.count else { return nil }

      let plain = smoothNormals(former.points,
                                former.counts,
                                former.indices,
                                sharp: Kraken.Edge.set(mesh.sharp))
      let different = zip(normals, plain).count { Akari.Math.dot($0, $1) < Self.same }
      guard Float(different) > Float(normals.count) * Self.least else { return nil }

      self.former = former
      self.normals = normals
    }

    /// Puts them back on every face that still lies where the mesh did. New faces beside those take up their normals, so
    /// the shading has no seam.
    nonisolated func put(on prim: UsdPrim,
                         _ points: [SIMD3<Float>],
                         _ counts: [Int32],
                         _ indices: [Int32])
    {
      guard let surface = Kraken.FormerSurface(points: former.points,
                                               counts: former.counts,
                                               indices: former.indices) else { return }

      var mesh = Pixar.UsdGeomMesh(prim)
      guard var now = Kraken.Decimate.normals(prim,
                                              mesh,
                                              Kraken.Decimate.Input(points: points,
                                                                    counts: counts,
                                                                    indices: indices)) else { return }

      let under = surface.faces(under: points, counts, indices)
      let kept = surface.corners(normals,
                                 under: under,
                                 points,
                                 counts,
                                 indices)
      let isStill = surface.still(under: under,
                                  points,
                                  counts,
                                  indices)
      guard kept.count == now.count else { return }

      var shared = [SIMD3<Float>](repeating: .zero, count: points.count)
      for corner in now.indices where isStill[corner]
      {
        now[corner] = unit(kept[corner], or: now[corner])
        shared[Int(indices[corner])] += now[corner]
      }

      for corner in now.indices where !isStill[corner]
      {
        let beside = unit(shared[Int(indices[corner])], or: .zero)
        if Akari.Math.dot(beside, now[corner]) > Self.round { now[corner] = beside }
      }

      _ = mesh.GetNormalsAttr().Set(vec3fArray(now), Pixar.UsdTimeCode.Default())
      _ = mesh.SetNormalsInterpolation(.faceVarying)
    }

    private nonisolated func unit(_ way: SIMD3<Float>,
                                  or other: SIMD3<Float>) -> SIMD3<Float>
    {
      Akari.Math.lengthSquared(way) > 1e-12 ? Akari.Math.unit(way) : other
    }
  }
}
