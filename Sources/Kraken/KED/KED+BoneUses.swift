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
  /// What the rig does in a game: whether it breaks into pieces, and for the picked bone whether scripts can find it,
  /// where the body can be struck and how far swinging cloth stays off it.
  @MainActor
  struct BoneUses: View
  {
    @State private var posing: PoseSession

    init(posing: PoseSession)
    {
      _posing = State(wrappedValue: posing)
    }

    private static let widest = 0.6
    private static let firstRadius = 0.1

    var body: some View
    {
      PropertiesPanel("In Games", expanded: false)
      {
        if posing.rig != nil
        {
          Properties.check("Breaks Apart",
                           Binding(get: { posing.rigging.breaksApart },
                                   set: { posing.rigging.setBreaksApart($0) }),
                           fallback: false)
        }

        if let rig = posing.rig, let bone = posing.bone
        {
          controls(rig.label(bone), rig)
        }
        else
        {
          Properties.note("click a bone to say what it does in a game")
        }
      }
    }

    @ViewBuilder
    private func controls(_ bone: String,
                          _ rig: Posing.Rig) -> some View
    {
      let use = posing.rigging.use(of: bone)
      let ends = Rigging.ends(from: bone, names: rig.names)

      Properties.check("Scripts Can Find It",
                       Binding(get: { use.isSocket },
                               set: { on in change(bone) { $0.isSocket = on } }),
                       fallback: false)

      Properties.check("Holds Cloth Away",
                       Binding(get: { use.shield != nil },
                               set: { on in change(bone) { $0.shield = on ? Self.firstRadius : nil } }),
                       fallback: false)
      if let shield = use.shield
      {
        length("Cloth Gap", shield, bone) { $0.shield = $1 }
        if let partner = Rigging.partner(of: bone, in: rig.names),
           posing.rigging.use(of: partner).shield != nil
        {
          Properties.check("Cloth Goes Around \(partner) Too",
                           Binding(get: { use.closesGap },
                                   set: { on in change(bone) { $0.closesGap = on } }),
                           fallback: false)
        }
      }

      if !ends.isEmpty
      {
        Properties.check("Can Be Hit",
                         Binding(get: { use.hit != nil },
                                 set:
                                 { on in
                                   change(bone)
                                   {
                                     $0.hit = on ? Rigging.HitShape(end: ends[0],
                                                                    radius: Self.firstRadius) : nil
                                   }
                                 }),
                         fallback: false)
      }
      if let hit = use.hit
      {
        Properties.row("Hit To")
        {
          Dropdown(options: ends,
                   selection: Binding(get: { hit.end },
                                      set: { end in change(bone) { $0.hit?.end = end ?? hit.end } }),
                   fallback: ends.first ?? hit.end)
        }
        length("Hit Size", hit.radius, bone) { $0.hit?.radius = $1 }
        length("Hit Past End",
               hit.past,
               bone,
               from: -Self.widest) { $0.hit?.past = $1 }
      }
    }

    private func change(_ bone: String,
                        _ body: (inout Rigging.Use) -> Void)
    {
      var use = posing.rigging.use(of: bone)
      body(&use)
      posing.rigging.setUse(use, of: bone)
    }

    /// A length that is tried while its slider is dragged and written once it is released.
    private func length(_ title: String,
                        _ value: Double,
                        _ bone: String,
                        from least: Double = 0,
                        _ set: @escaping (inout Rigging.Use, Double) -> Void) -> some View
    {
      Properties.slider(title,
                        Binding(get: { value },
                                set:
                                { value in
                                  var use = posing.rigging.use(of: bone)
                                  set(&use, value)
                                  posing.rigging.tryUse(use, of: bone)
                                }),
                        in: least ... Self.widest,
                        step: 0.005,
                        ended: { posing.rigging.keepUse() },
                        fallback: Self.firstRadius) { String(format: "%.3f", $0) }
    }
  }
}
