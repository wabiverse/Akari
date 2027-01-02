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

import CxxStdlib
import Foundation
import HdAkari
import HydraKit

/// Where the corners of a mesh's faces lie on a picture.
extension Kraken.SceneEdit
{
  /// Returns two numbers for every corner of every face, or none when the mesh has no uvs.
  nonisolated static func uvs(_ stage: UsdStage,
                              _ path: String) -> [Float]
  {
    guard let prim = prim(stage, path) else { return [] }

    var primvar = uvSet(prim)
    guard primvar.HasValue(), primvar.GetInterpolation() == .faceVarying else { return [] }

    return places(&primvar)
  }

  /// Returns a place for every point of a mesh, or none when it has no uvs. A point whose faces disagree takes the place
  /// that the first of them gives it.
  nonisolated static func pointUVs(_ stage: UsdStage,
                                   _ path: String,
                                   corners: [Int32],
                                   count: Int) -> [SIMD2<Float>]
  {
    guard let prim = prim(stage, path) else { return [] }

    var primvar = uvSet(prim)
    guard primvar.HasValue() else { return [] }

    let found = vectors(places(&primvar), as: SIMD2<Float>.self)
    guard primvar.GetInterpolation() == .faceVarying else { return found.count == count ? found : [] }
    guard found.count == corners.count else { return [] }

    var points = [SIMD2<Float>](repeating: .zero, count: count)
    for (corner, place) in zip(corners, found).reversed()
    {
      points[Int(corner)] = place
    }
    return points
  }

  /// The uvs of a mesh, which are the ones with the usual name, or the first of another name.
  private nonisolated static func uvSet(_ prim: UsdPrim) -> Pixar.UsdGeomPrimvar
  {
    let primvars = Pixar.UsdGeomPrimvarsAPI(prim)
    let usual = primvars.GetPrimvar(.primaryUVSet)
    guard !usual.HasValue() else { return usual }

    return primvars.GetPrimvarsWithValues().first { $0.__GetTypeNameUnsafe() == .texCoord2fArray } ?? usual
  }

  /// Two numbers for everything that the primvar has a value for.
  private nonisolated static func places(_ primvar: inout Pixar.UsdGeomPrimvar) -> [Float]
  {
    #if compiler(>=6.4) && canImport(Usd)
      let values = primvar.GetAttrConsuming()
    #else
      let values = primvar.GetAttr()
    #endif
    let places = Pixar.HdAkariArrayNumbers(values, 0).map { Float($0) }
    let shared = primvar.GetIndicesAttr()
    guard shared.isValid else { return places }

    return Pixar.HdAkariArrayNumbers(shared, 0).flatMap
    { corner in
      [
        places[Int(corner) * 2],
        places[Int(corner) * 2 + 1],
      ]
    }
  }

  /// Writes two numbers for every corner of every face. Corners that share a place share one value, since a smooth
  /// mesh would otherwise keep every place four times over.
  nonisolated static func setUVs(_ stage: UsdStage,
                                 _ path: String,
                                 _ corners: [Float])
  {
    Kraken.Authoring.edit(stage, path) { prim, _ in writeUVs(corners, to: prim) }
  }

  @discardableResult
  nonisolated static func writeUVs(_ corners: [Float],
                                   to prim: UsdPrim) -> Bool
  {
    let (places, indices) = shared(corners)
    let array: Pixar.VtVec2fArray = places.withUnsafeBufferPointer { Overlay.vtArray($0.baseAddress, $0.count) }
    let old = uvSet(prim)
    let name = old.HasValue() ? old.GetPrimvarName() : .primaryUVSet
    let primvar = Pixar.UsdGeomPrimvarsAPI(prim).CreatePrimvar(name,
                                                               .texCoord2fArray,
                                                               .faceVarying,
                                                               -1)
    return primvar.Set(array, Pixar.UsdTimeCode.Default())
      && primvar.SetIndices(intArray(indices), Pixar.UsdTimeCode.Default())
  }

  /// Returns every place once, in the order they are first met, and which one each corner is at.
  private nonisolated static func shared(_ corners: [Float]) -> (places: [Pixar.GfVec2f], indices: [Int32])
  {
    var known: [SIMD2<Float>: Int32] = [:]
    var places: [Pixar.GfVec2f] = []
    var indices: [Int32] = []
    known.reserveCapacity(corners.count / 8)
    indices.reserveCapacity(corners.count / 2)

    for i in stride(from: 0,
                    to: corners.count - 1,
                    by: 2)
    {
      let place = SIMD2(corners[i], corners[i + 1])
      if let index = known[place]
      {
        indices.append(index)
        continue
      }

      let index = Int32(places.count)
      known[place] = index
      places.append(Pixar.GfVec2f(place.x, place.y))
      indices.append(index)
    }
    return (places, indices)
  }
}
