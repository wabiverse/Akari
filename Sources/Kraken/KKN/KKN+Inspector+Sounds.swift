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
import AkariRender
import Foundation
import HydraKit
import SwiftCrossUI

extension Kraken.Inspector
{
  /// The numbers of a sound that can be keyed.
  nonisolated static let soundNames: [Tf.Token] = [
    UsdMedia.SpatialAudio.names.gain,
    UsdPrim.names.akari.audio.reach,
  ]

  /// A part of the shown sound that can't be keyed, written as one undo step when it is set. A sound that is playing
  /// picks the change up at once.
  func sounded<Value: Sendable>(_ part: WritableKeyPath<Akari.StageSound, Value> & Sendable,
                                _ name: String,
                                fallback: Value,
                                write: @escaping @Sendable (UsdMedia.SpatialAudio, Value) -> Void) -> Binding<Value>
  {
    Binding(get: { self.sound?[keyPath: part] ?? fallback },
            set:
            { value in
              self.sound?[keyPath: part] = value
              self.setSound(name) { write($0, value) }
            })
  }

  /// Changes a sound as one undo step, which is the shown one unless another prim is named.
  func setSound(_ name: String,
                on target: String? = nil,
                _ write: @escaping @Sendable (UsdMedia.SpatialAudio) -> Void)
  {
    editSound("Set \(name)", on: target)
    { stage, path in
      Kraken.Authoring.edit(stage, path)
      { prim, _ in
        write(UsdMedia.SpatialAudio(prim))
        return true
      }
    }
  }

  func setSoundFile(_ file: URL?,
                    on target: String? = nil)
  {
    if target == nil || target == path { sound?.file = file?.path ?? "" }
    editSound(file == nil ? "Remove Sound" : "Set Sound", on: target)
    { stage, path in
      Kraken.Authoring.edit(stage, path)
      { prim, _ in
        UsdMedia.SpatialAudio(prim).filePath = Sdf.AssetPath(file.map
        {
          Kraken.SceneEdit.link(to: $0,
                                stage)
        } ?? "")
        return true
      }
    }
  }

  private func editSound(_ name: String,
                         on target: String?,
                         _ edit: @escaping @Sendable (UsdStage, String) -> Void)
  {
    guard let path = target ?? path else { return }

    checkpoint(name)
    let hydra = hydra
    let playback = layout?.driver?.playback
    hydra.performOnFrameQueue
    {
      edit(hydra.stage, path)
      playback?.soundsChanged()
    }
  }
}
