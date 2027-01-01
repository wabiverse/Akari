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

extension Kraken
{
  /// Thins a mesh into fewer triangles by folding points into their neighbors, where that bends the surface least.
  ///
  /// Every point, corner and face that stays is one the mesh already had, so its uvs, skin weights, paint and
  /// materials all come along.
  enum Decimate
  {
    struct Options
    {
      /// The share of the triangles to keep, from 0 to 1.
      var ratio: Double = 0.5

      /// The number of triangles to aim for instead of a share, when above zero.
      var triangles = 0

      /// How far the surface may move, as a share of the size of the mesh. The mesh stops here even when it has more
      /// triangles than asked for.
      var deviation: Double = 0.003

      init() {}

      /// Returns the number of triangles a mesh of `count` should end up with.
      func target(of count: Int) -> Int
      {
        triangles > 0 ? min(triangles, count) : Int((Double(count) * min(max(ratio, 0), 1)).rounded())
      }
    }

    struct Input
    {
      var points: [SIMD3<Float>] = []
      var counts: [Int32] = []
      var indices: [Int32] = []

      /// One uv for each corner, or empty when the mesh has none.
      var uvs: [SIMD2<Float>] = []

      /// One normal for each corner.
      var normals: [SIMD3<Float>] = []

      /// The faces that are never drawn, which are left out.
      var holes: Set<Int> = []

      /// A number for each face that differs between faces of different face sets, or empty when there are none.
      var groups: [Int32] = []

      /// The points that never move, like the ends of a crease.
      var pinned: Set<Int32> = []
    }

    /// The triangles that stay, each part named by where it was in the input.
    struct Result
    {
      var points: [Int32] = []
      var corners: [Int32] = []
      var faces: [Int32] = []

      /// The points of each triangle, numbered in the order of `points`.
      var triangles: [SIMD3<Int32>] = []

      var stats = Stats()
    }

    struct Stats
    {
      var inputTriangles = 0
      var triangles = 0
      var seconds = 0.0
    }

    /// Returns the thinned mesh, or nil when the input has no triangles to work on.
    static func run(_ input: Input,
                    options: Options) -> Result?
    {
      let start = Date()
      var folder = Folder(input, deviation: options.deviation)
      let count = folder.triangles
      guard count > 0 else { return nil }

      folder.fold(to: options.target(of: count))

      var result = folder.packed()
      result.stats = Stats(inputTriangles: count,
                           triangles: folder.triangles,
                           seconds: Date().timeIntervalSince(start))
      return result
    }
  }
}
