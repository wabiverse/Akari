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
import HydraKit

extension Kraken.Layout
{
  /// Keeps edges as the seams of a mesh, in Edit Mode or out of it.
  func setSeams(_ seams: Set<Kraken.Edge>,
                on path: String)
  {
    if mesh?.path == path
    {
      editMesh("Mark Seams") { mesh, _ in mesh.seams = seams.intersection(mesh.allEdges) }
      return
    }

    let pairs = Kraken.Edge.pairs(seams)
    checkpoint("Mark Seams")
    onStage
    { stage in
      Kraken.Authoring.edit(stage, path)
      { prim, _ in
        Kraken.SceneEdit.writePairs(pairs, to: prim, Kraken.SceneEdit.seamsName)
        return true
      }
    }
  }

  /// Where points of the active mesh show in the viewport, from 0 to 1 across its shorter side.
  var viewPlace: ((SIMD3<Float>) -> SIMD2<Float>)?
  {
    guard let camera = viewport?.camera, let active, let world = placements[active]?.world else { return nil }

    let side = min(camera.size.width, camera.size.height)
    func place(of point: SIMD3<Float>) -> SIMD2<Float>
    {
      let place = world * SIMD4(SIMD3<Double>(point), 1)
      guard let spot = camera.project(SIMD3(place.x, place.y, place.z)) else { return .zero }

      return SIMD2(Float(spot.x / side), Float((camera.size.height - spot.y) / side))
    }

    return place(of:)
  }
}

extension Kraken.UVMap
{
  /// The edges of the mesh where its uvs are cut, or where it ends.
  static func borders(of map: Kraken.UVMap) -> Set<Kraken.Edge>
  {
    let welds = map.welds()
    let points = map.points
    var uses: [Kraken.Edge: [Kraken.Edge]] = [:]
    for f in map.faces.indices
    {
      let corners = map.corners(of: f)
      for c in corners
      {
        let next = c + 1 == corners.upperBound ? corners.lowerBound : c + 1
        uses[Kraken.Edge(points[c], points[next]), default: []].append(Kraken.Edge(welds[c], welds[next]))
      }
    }
    return Set(uses.filter { Set($0.value).count > 1 }.keys)
  }
}
