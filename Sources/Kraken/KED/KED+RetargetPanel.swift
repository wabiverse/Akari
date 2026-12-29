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
  /// Fits the clips of another character in the scene, such as one from an imported gltf file, to the selected one.
  @MainActor
  struct RetargetPanel: View
  {
    @State private var layout: Layout
    @State private var session: RetargetSession
    let character: Animation.Character

    private static let everyClip = "All Clips"
    private static let nothing = "Nothing"

    init(layout: Layout,
         character: Animation.Character)
    {
      _layout = State(wrappedValue: layout)
      _session = State(wrappedValue: layout.retargeting)
      self.character = character
    }

    var body: some View
    {
      PropertiesPanel("Retarget", expanded: false)
      {
        let others = layout.characters.filter { $0 != character.root }
        if others.isEmpty
        {
          Properties.note("import a character with clips to fit them here")
          Properties.row("") { PanelButton("Import glTF…") { layout.askImport(.gltf) } }
          Properties.row("") { PanelButton("Import Motion Capture…") { layout.askImport(.bvh) } }
        }
        else
        {
          Properties.row("") { PanelButton("Import Motion Capture…") { layout.askImport(.bvh) } }
          Properties.row("From")
          {
            Dropdown(options: others.map(Self.name),
                     selection: Binding(get: { session.source.map { Self.name($0.root) } ?? "Choose" },
                                        set:
                                        { chosen in
                                          guard let root = others.first(where: { Self.name($0) == chosen }) else { return }

                                          session.choose(root, layout: layout)
                                        }))
          }
          if let source = session.source, others.contains(source.root) { settings(source) }
        }
      }
    }

    private func settings(_ source: Animation.Character) -> some View
    {
      Group
      {
        Properties.row("Clip")
        {
          Dropdown(options: [Self.everyClip] + source.clips.map(\.name),
                   selection: Binding(get: { session.clip ?? Self.everyClip },
                                      set: { session.clip = $0 == Self.everyClip ? nil : $0 }),
                   fallback: Self.everyClip)
        }
        if let clip = source.clips.first(where: { $0.name == session.clip })
        {
          let length = max(clip.seconds(source.timeCodesPerSecond), 0.01)
          // A captured take runs for minutes, so its stretch is typed rather than aimed at on a slider.
          Properties.row("Start")
          {
            NumberField(value: Binding(get: { session.options.start ?? 0 },
                                       set: { session.options.start = $0 > 0 ? $0 : nil }),
                        range: 0 ... length,
                        step: 0.01,
                        fallback: 0) { String(format: "%.3f s", $0) }
          }
          Properties.row("End")
          {
            NumberField(value: Binding(get: { session.options.end ?? length },
                                       set: { session.options.end = $0 < length ? $0 : nil }),
                        range: 0 ... length,
                        step: 0.01,
                        fallback: length) { String(format: "%.3f s", $0) }
          }
          Properties.row("Name")
          {
            TextLine(text: session.$name,
                     fallback: "")
          }
          Properties.row("Goes On From")
          {
            Dropdown(options: [Self.nothing] + character.clips.map(\.name),
                     selection: Binding(get: { session.after ?? Self.nothing },
                                        set: { session.after = $0 == Self.nothing ? nil : $0 }),
                     help: PropertyHelp(name: "Goes On From",
                                        summary: "A clip that this one is added to the end of, from where it left the body."),
                     fallback: Self.nothing)
          }
          if session.after != nil
          {
            Properties.slider("Blend",
                              session.$options.blend,
                              in: 0 ... 1,
                              step: 0.01,
                              fallback: 0) { String(format: "%.2f s", $0) }
          }
        }
        Properties.row("Hold")
        {
          Dropdown(options: [Self.nothing] + character.clips.map(\.name),
                   selection: Binding(get: { session.hold ?? Self.nothing },
                                      set: { session.hold = $0 == Self.nothing ? nil : $0 }),
                   help: PropertyHelp(name: "Hold",
                                      summary: "A clip that poses what the other character doesn't have, such as a sword in the hand."),
                   fallback: Self.nothing)
        }
        if session.hold != nil
        {
          Properties.row("Endings")
          {
            TextLine(text: session.$endings,
                     fallback: "")
          }
          Properties.row("Held Arms")
          {
            Dropdown(options: Retarget.Arms.allCases,
                     selection: Binding(get: { session.options.arms },
                                        set: { session.options.arms = $0 ?? .none }),
                     fallback: Retarget.Arms.none)
          }
          Properties.check("Held Wrists",
                           session.$options.wrists,
                           fallback: false)
          Properties.check("Both Hands on the Grip",
                           session.$options.grips,
                           fallback: false)
        }
        Properties.slider("Speed",
                          session.$options.speed,
                          in: 0.25 ... 4,
                          step: 0.05,
                          fallback: 1) { String(format: "%.2f", $0) }
        Properties.slider("Distance",
                          session.$options.distance,
                          in: 0 ... 2,
                          step: 0.05,
                          fallback: 1) { String(format: "%.2f", $0) }
        Group
        {
          Properties.slider("Bob",
                            session.$options.bob,
                            in: 0 ... 2,
                            step: 0.05,
                            fallback: 1) { String(format: "%.2f", $0) }
          Properties.slider("Step Length",
                            session.$options.step,
                            in: 0.25 ... 2,
                            step: 0.01,
                            fallback: 1) { String(format: "%.2f", $0) }
          Properties.slider("Lean",
                            session.$options.lean,
                            in: -45 ... 45,
                            step: 1,
                            fallback: 0) { String(format: "%.0f°", $0) }
          Properties.slider("Stamp Cane",
                            session.$options.stamps,
                            in: 0 ... 1,
                            step: 0.05,
                            fallback: 0) { String(format: "%.2f", $0) }
          Properties.slider("Left Arm Swing",
                            session.$options.swingLeft,
                            in: 0 ... 1,
                            step: 0.05,
                            fallback: 1) { String(format: "%.2f", $0) }
          Properties.slider("Right Arm Swing",
                            session.$options.swingRight,
                            in: 0 ... 1,
                            step: 0.05,
                            fallback: 1) { String(format: "%.2f", $0) }
          Properties.slider("Weapon Droop",
                            session.$options.droop,
                            in: -80 ... 80,
                            step: 1,
                            fallback: 0) { String(format: "%.0f°", $0) }
        }
        Properties.slider("Push",
                          session.$options.push,
                          in: -3 ... 3,
                          step: 0.05,
                          fallback: 0) { String(format: "%.2f m", $0) }
        Properties.slider("Heading",
                          session.$options.heading,
                          in: -180 ... 180,
                          step: 1,
                          fallback: 0) { String(format: "%.0f°", $0) }
        Properties.slider("Balance",
                          session.$options.balance,
                          in: 0 ... 5,
                          step: 0.1,
                          fallback: 1) { String(format: "%.1f", $0) }
        Properties.slider("Stiffness",
                          session.$options.stiffness,
                          in: 0.1 ... 5,
                          step: 0.1,
                          fallback: 1) { String(format: "%.1f", $0) }
        Group
        {
          Properties.check("Travel",
                           session.$options.travels,
                           fallback: true)
          Properties.check("Backward",
                           session.$options.reversed,
                           fallback: false)
          Properties.check("Mirror",
                           session.$options.mirrored,
                           fallback: false)
          Properties.check("Slide Staff",
                           session.$options.slides,
                           fallback: false)
          Properties.check("Plant Cane",
                           session.$options.plants,
                           fallback: false)
          Properties.check("Face Ahead",
                           session.$options.steadies,
                           fallback: false)
          Properties.check("Close Loop",
                           session.$options.closes,
                           fallback: false)
        }
        Properties.row("")
        {
          PanelButton(session.working ? "Retargeting…" : "Retarget",
                      accent: true) { retarget(source) }
        }
      }
    }

    private func retarget(_ source: Animation.Character)
    {
      guard !session.working else { return }

      var options = session.options
      options.hold = character.clips.first { $0.name == session.hold }?.path
      let clips = source.clips.filter { session.clip == nil || $0.name == session.clip }
      let after = clips.count == 1 ? character.clips.first { $0.name == session.after }?.name : nil
      options.continues = after != nil
      let held = character.clips.map(\.name)
      let paths = Dictionary(character.clips.map { ($0.name, $0.path) },
                             uniquingKeysWith: { first, _ in first })

      // One clip may take a name of its own and be made for every ending. Several keep the names they have.
      let wanted: [(path: String, name: String, hold: String?)] = if clips.count == 1, let clip = clips.first, after == nil
      {
        session.fits(clip.name, among: held).map { (clip.path, $0.name, $0.hold.flatMap { paths[$0] }) }
      }
      else
      {
        clips.map { ($0.path, after ?? $0.name, options.hold) }
      }
      session.working = true
      layout.retarget(wanted,
                      of: source.root,
                      to: character.root,
                      options: options) { _ in session.working = false }
    }

    private static func name(_ root: String) -> String
    {
      String(root.split(separator: "/").last ?? "")
    }
  }
}
