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
import HdAkari
import HydraKit

/// Rigs that break apart in a game, one piece for every bone.
extension Kraken.Rigging
{
  private static let piecesName = "akari:game:pieces"

  nonisolated static func breaksApart(_ skeleton: UsdPrim) -> Bool
  {
    skeleton.attribute(named: piecesName)?.HasValue() ?? false
  }

  /// Returns half the size of the box around what each bone carries, along the bone's own axes. A bone that carries
  /// nothing has no size and doesn't fly off.
  nonisolated static func pieces(_ stage: UsdStage,
                                 rig: Kraken.Posing.Rig) -> [SIMD3<Float>]
  {
    var halves = [SIMD3<Double>](repeating: .zero, count: rig.names.count)
    guard rig.skeletonToBind.count == halves.count else { return [] }

    for path in rig.meshes
    {
      guard let shape = shape(stage,
                              mesh: path,
                              rig: rig,
                              time: 0),
        let skin = weights(stage.GetPrimAtPath(Sdf.Path(path)), names: rig.names),
        skin.count == shape.points.count else { continue }

      for (i, point) in shape.points.enumerated()
      {
        guard let holder = skin.shares(i).max(by: { $0.weight < $1.weight }) else { continue }

        let joint = Int(holder.joint)
        let inBone = place(SIMD3<Double>(point), rig.skeletonToBind[joint])
        let reach = SIMD3(abs(inBone.x), abs(inBone.y), abs(inBone.z))
        halves[joint] = pointwiseMax(halves[joint], reach)
      }
    }
    return halves.map { SIMD3<Float>($0) }
  }

  /// Writes the size of every piece, or takes them away again with an empty list.
  nonisolated static func setPieces(_ halves: [SIMD3<Float>],
                                    on skeleton: UsdPrim)
  {
    var skeleton = skeleton
    guard !halves.isEmpty
    else
    {
      if skeleton.attribute(named: piecesName) != nil { _ = skeleton.RemoveProperty(Tf.Token(piecesName)) }
      return
    }

    guard let attribute = skeleton.attribute(named: piecesName)
      ?? skeleton.createAttribute(name: Tf.Token(piecesName),
                                  typeName: Sdf.getValueType(for: .float3Array),
                                  custom: true,
                                  variability: .uniform) else { return }

    _ = attribute.Set(Kraken.SceneEdit.vec3fArray(halves), Pixar.UsdTimeCode.Default())
  }
}

extension Kraken.RigSession
{
  var breaksApart: Bool
  {
    posing?.rig?.breaksApart ?? false
  }

  /// Lets a game break the rig into what each bone carries, or keeps it whole, as one undo step.
  func setBreaksApart(_ breaks: Bool)
  {
    guard let posing, let layout, let rig = posing.rig, rig.breaksApart != breaks else { return }

    layout.checkpoint("Breaks Apart")
    layout.onStage
    { stage in
      let halves = breaks ? Kraken.Rigging.pieces(stage, rig: rig) : []
      Kraken.Authoring.edit(stage, rig.skeleton)
      { prim, _ in
        Kraken.Rigging.setPieces(halves, on: prim)
        return true
      }
    }
    posing.breakingChanged(breaks)
  }
}
