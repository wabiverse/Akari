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
import SwiftCrossUI

extension Kraken
{
  /// Says what the shown object is in a game, without a line of code.
  @MainActor
  struct GameRolePanel: View
  {
    @State private var inspector: Inspector

    init(inspector: Inspector)
    {
      _inspector = State(wrappedValue: inspector)
    }

    var body: some View
    {
      PropertiesPanel("In a Game", expanded: inspector.gameRole != GameRole())
      {
        Properties.check("Solid",
                         bind(\.isSolid),
                         help: PropertyDocs.member(inspector.path,
                                                   "physics:collisionEnabled",
                                                   name: "Solid",
                                                   summary: "Whether things run into it in a game"),
                         fallback: false)
        Properties.row("Motion")
        {
          Dropdown(options: GameRole.Motion.allCases.map(\.rawValue),
                   selection: Binding(get: { inspector.gameRole.motion.rawValue },
                                      set:
                                      { name in
                                        guard let motion = name.flatMap(GameRole.Motion.init(rawValue:)) else { return }

                                        change { $0.motion = motion }
                                      }),
                   fallback: GameRole.Motion.still.rawValue)
        }
        Properties.row("Behavior") { name(\.behavior) }
        Properties.row("Start Point") { name(\.start) }
      }
    }

    private func bind(_ part: WritableKeyPath<GameRole, Bool>) -> Binding<Bool>
    {
      Binding(get: { inspector.gameRole[keyPath: part] },
              set: { on in change { $0[keyPath: part] = on } })
    }

    @ViewBuilder
    private func name(_ part: WritableKeyPath<GameRole, String>) -> some View
    {
      #if os(macOS)
        NativeTextField(text: Binding(get: { inspector.gameRole[keyPath: part] }, set: { _ in }),
                        width: Double(Properties.controlWidth),
                        onCommit:
                        { typed in
                          change { $0[keyPath: part] = typed.trimmingCharacters(in: .whitespaces) }
                        })
      #else
        Readout(inspector.gameRole[keyPath: part])
      #endif
    }

    private func change(_ body: (inout GameRole) -> Void)
    {
      var role = inspector.gameRole
      body(&role)
      guard role != inspector.gameRole else { return }

      inspector.setGameRole(role)
    }
  }
}
