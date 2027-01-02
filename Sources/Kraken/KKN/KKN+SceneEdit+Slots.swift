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

/// Which pictures materials read.
extension Kraken.SceneEdit
{
  /// The inputs of a surface that can read a picture, and what they take from it.
  private nonisolated static let readers: [(input: Kraken.ShaderInput, use: TextureUse)] = [
    (.diffuseColor, .color),
    (.specularFaceColor, .color),
    (.specularRoughness, .number),
    (.bumpNormal, .normal),
    (.presence, .number),
    (.glowColor, .color),
  ]

  /// Returns the inputs of a mesh's material that can read a picture, with the picture each of them reads. A mesh
  /// without a material has none.
  nonisolated static func slots(_ stage: UsdStage,
                                of path: String) -> [Kraken.TexturePainting.Slot]
  {
    guard let prim = prim(stage, path), let material = boundMaterial(prim) else { return [] }

    let (shader, isPxr) = surfaceShader(material)
    let surface = shader.GetPrim()
    guard surface.isValid, !surface.IsInstanceProxy() else { return [] }

    return readers.map
    { input, use in
      let name = isPxr ? input : previewInput(input)
      var color = Pixar.GfVec3f(0.8, 0.8, 0.8)
      if use == .color { _ = surface.attribute(named: name.attribute)?.Get(&color, Pixar.UsdTimeCode.Default()) }
      return Kraken.TexturePainting.Slot(input: name,
                                         shader: surface.GetPath().string,
                                         use: use,
                                         color: SIMD3(color[0], color[1], color[2]),
                                         file: picture(stage, on: surface, name))
    }
  }

  /// The pictures a mesh's material reads, with its color first.
  nonisolated static func pictures(_ stage: UsdStage,
                                   on path: String) -> [URL]
  {
    slots(stage, of: path).compactMap(\.file)
  }

  /// Every picture that the scene's materials read.
  nonisolated static func pictures(_ stage: UsdStage) -> [URL]
  {
    var found = Set<URL>()
    for path in materials(stage)
    {
      let material = Pixar.UsdShadeMaterial(stage.GetPrimAtPath(Sdf.Path(path)))
      let surface = surfaceShader(material).shader.GetPrim()
      guard surface.isValid else { continue }

      for input in Kraken.ShaderInput.allCases
      {
        if let file = picture(stage, on: surface, input) { found.insert(file) }
      }
    }
    return found.sorted { $0.lastPathComponent < $1.lastPathComponent }
  }

  /// The input of a UsdPreviewSurface that stands for one of a PxrSurface.
  private nonisolated static func previewInput(_ input: Kraken.ShaderInput) -> Kraken.ShaderInput
  {
    pictured.first { $0.from == input }?.to ?? input
  }
}
