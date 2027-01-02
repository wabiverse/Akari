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

import HydraKit
import OpenUSDKit

extension Kraken.SceneEdit
{
  /// The faces of a mesh that have another material than the mesh itself, by the path of that material.
  nonisolated static func faceMaterials(_ prim: UsdPrim,
                                        _ t: Pixar.UsdTimeCode = .Default()) -> [String: Set<Int32>]
  {
    var binding = Pixar.UsdShadeMaterialBindingAPI(prim)
    return binding.GetMaterialBindSubsets().reduce(into: [:])
    { found, subset in
      found[materialPath(subset.GetPrim()), default: []].formUnion(ints(subset.GetIndicesAttr(), t))
    }
  }

  /// Gives some faces of a mesh a material. Ones that get the mesh's own material only leave the face set they were in.
  nonisolated static func assign(_ stage: UsdStage,
                                 _ path: String,
                                 faces: Set<Int32>,
                                 material: String) -> Bool
  {
    guard !faces.isEmpty, prim(stage, material)?.isA(.material) == true else { return false }

    return Kraken.Authoring.edit(stage, path)
    { prim, _ in
      guard prim.isA(.mesh), !prim.IsInstanceProxy() else { return false }

      var binding = Pixar.UsdShadeMaterialBindingAPI(prim)
      for subset in binding.GetMaterialBindSubsets()
      {
        let indices = subset.GetIndicesAttr()
        let had = ints(indices, .Default())
        let left = had.filter { !faces.contains($0) }
        if left.count < had.count { _ = indices.Set(intArray(left), .Default()) }
      }

      if material != materialPath(prim)
      {
        add(faces.sorted(),
            to: material,
            on: prim,
            stage)
      }
      return true
    }
  }

  /// Adds faces to the face set that binds a material, or makes one when the mesh has none yet.
  nonisolated static func add(_ faces: [Int32],
                              to material: String,
                              on prim: UsdPrim,
                              _ stage: UsdStage,
                              _ t: Pixar.UsdTimeCode = .Default())
  {
    var binding = Pixar.UsdShadeMaterialBindingAPI(prim)
    if let subset = binding.GetMaterialBindSubsets().first(where: { materialPath($0.GetPrim()) == material })
    {
      let indices = subset.GetIndicesAttr()
      _ = indices.Set(intArray(ints(indices, t) + faces), .Default())
      return
    }

    let bound = stage.GetPrimAtPath(Sdf.Path(material))
    let place = uniqueChild(stage, prim.GetPath(), bound.name.string)
    let subset = binding.CreateMaterialBindSubset(Tf.Token(place.string.split(separator: "/").last.map(String.init) ?? ""),
                                                  intArray(faces),
                                                  Tf.Token("face"))
    _ = UsdShade.MaterialBindingAPI.apply(subset.GetPrim()).bind(Pixar.UsdShadeMaterial(bound))
  }
}
