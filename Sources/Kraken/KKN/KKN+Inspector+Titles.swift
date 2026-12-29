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
  /// The numbers of a title that can be keyed.
  nonisolated static let titleNames: [Tf.Token] = [
    UsdPrim.names.akari.title.size,
    UsdPrim.names.akari.title.tracking,
    UsdPrim.names.akari.title.x,
    UsdPrim.names.akari.title.y,
    UsdPrim.names.akari.title.color,
    UsdPrim.names.akari.title.opacity,
  ]

  /// A part of the shown title that isn't a number, written as one undo step when it is set.
  func titled<Value: Sendable>(_ part: WritableKeyPath<Akari.Title, Value> & Sendable,
                               _ name: String,
                               fallback: Value,
                               write: @escaping @Sendable (UsdPrim, Value) -> Void) -> Binding<Value>
  {
    Binding(get: { self.title?[keyPath: part] ?? fallback },
            set:
            { value in
              guard let path = self.path else { return }

              self.title?[keyPath: part] = value
              self.checkpoint("Set \(name)")
              let hydra = self.hydra
              hydra.performOnFrameQueue
              {
                Kraken.Authoring.edit(hydra.stage, path)
                { prim, _ in
                  write(prim, value)
                  return true
                }
              }
            })
  }

  func setTitleImage(_ file: URL?)
  {
    guard let path else { return }

    title?.image = file?.path ?? ""
    checkpoint(file == nil ? "Remove Picture" : "Set Picture")
    let hydra = hydra
    hydra.performOnFrameQueue { Kraken.SceneEdit.setTitleImage(hydra.stage, path, file) }
  }
}
