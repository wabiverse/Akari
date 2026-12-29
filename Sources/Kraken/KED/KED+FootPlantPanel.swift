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

import SwiftCrossUI

extension Kraken
{
  /// Plants the feet of the selected character's clips, so they stand without sliding and the body has weight.
  @MainActor
  struct FootPlantPanel: View
  {
    @State private var layout: Layout
    @State private var session: FootPlantSession
    @State private var preview: ClipPreview
    let character: Animation.Character

    private static let everyClip = "All Clips"

    init(layout: Layout,
         character: Animation.Character)
    {
      _layout = State(wrappedValue: layout)
      _session = State(wrappedValue: layout.footPlanting)
      _preview = State(wrappedValue: layout.clipPreview)
      self.character = character
    }

    /// The clip chosen here, or else the one that is playing.
    private var chosen: Animation.Clip?
    {
      let name = session.clip ?? preview.picked(on: character)?.name
      return character.clips.first { $0.name == name }
    }

    var body: some View
    {
      PropertiesPanel("Foot Planting", expanded: false)
      {
        if character.clips.isEmpty
        {
          Properties.note("this character has no clips yet")
        }
        else
        {
          Properties.row("Clip")
          {
            Dropdown(options: [Self.everyClip] + character.clips.map(\.name),
                     selection: Binding(get: { session.isForAll ? Self.everyClip : chosen?.name ?? Self.everyClip },
                                        set:
                                        { name in
                                          session.isForAll = name == Self.everyClip
                                          session.clip = name == Self.everyClip ? nil : name
                                        }),
                     fallback: Self.everyClip)
          }
          Properties.slider("Step Over",
                            session.$options.drift,
                            in: 0.01 ... 0.3,
                            step: 0.01,
                            fallback: 0.05) { String(format: "%.2f m", $0) }
          Properties.slider("Step Height",
                            session.$options.lift,
                            in: 0 ... 2,
                            step: 0.05,
                            fallback: 1) { String(format: "%.2f", $0) }
          Properties.slider("Body Weight",
                            session.$options.weight,
                            in: 0 ... 2,
                            step: 0.05,
                            fallback: 1) { String(format: "%.2f", $0) }
          Properties.check("Keep Stance",
                           session.$options.stays,
                           fallback: false)
          Properties.row("")
          {
            PanelButton(session.working ? "Planting…" : "Plant Feet",
                        accent: true) { plant() }
          }
        }
      }
    }

    private func plant()
    {
      guard !session.working else { return }

      let clips = session.isForAll ? character.clips : chosen.map { [$0] } ?? character.clips
      session.working = true
      layout.plantFeet(clips.map { ($0.path, $0.name) },
                       of: character.root,
                       options: session.options) { _ in session.working = false }
    }
  }
}
