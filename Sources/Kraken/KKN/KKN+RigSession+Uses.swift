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

/// Saying what bones do in a game.
extension Kraken.RigSession
{
  /// A bone's use while a slider drags it, before it is written.
  struct UseTrial
  {
    var bone: String
    var use: Kraken.Rigging.Use
  }

  func use(of bone: String) -> Kraken.Rigging.Use
  {
    if let useTrial, useTrial.bone == bone { return useTrial.use }

    return posing?.rig?.uses[bone] ?? .none
  }

  /// Shows a use without writing it.
  func tryUse(_ use: Kraken.Rigging.Use,
              of bone: String)
  {
    useTrial = UseTrial(bone: bone, use: use)
  }

  /// Writes the use that was being tried.
  func keepUse()
  {
    guard let trial = useTrial else { return }

    useTrial = nil
    setUse(trial.use, of: trial.bone)
  }

  /// Writes what a bone is for, as one undo step.
  func setUse(_ use: Kraken.Rigging.Use,
              of bone: String)
  {
    guard let posing, let layout, let rig = posing.rig, (rig.uses[bone] ?? .none) != use else { return }

    layout.checkpoint("Bone Use")
    layout.onStage
    { stage in
      let skeleton = stage.GetPrimAtPath(Sdf.Path(rig.skeleton))
      guard skeleton.isValid else { return }

      Kraken.Authoring.edit(stage, rig.skeleton)
      { prim, _ in
        Kraken.Rigging.setUse(use,
                              of: bone,
                              names: rig.names,
                              on: prim)
        return true
      }
    }
    posing.useChanged(use, of: bone)
  }
}
