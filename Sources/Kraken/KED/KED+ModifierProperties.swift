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
import CxxStdlib
import Foundation
import HdAkari
import HydraKit
import SwiftCrossUI

extension Kraken
{
  /// The modifiers properties for the stack the active mesh carries.
  @MainActor
  struct ModifierProperties: View
  {
    @State private var inspector: Inspector
    @State private var adding: String?

    init(inspector: Inspector)
    {
      _inspector = State(wrappedValue: inspector)
    }

    private var kinds: [String]
    {
      Modifiers.Kind.allCases.map(\.title)
    }

    var body: some View
    {
      PropertiesScroll
      {
        VStack(alignment: .leading, spacing: 4)
        {
          Properties.row("Name") { Readout(inspector.name) }
          Properties.row("Add Modifier")
          {
            Dropdown(options: kinds, selection: $adding.onChange
            { title in
              guard let kind = Modifiers.Kind.allCases.first(where: { $0.title == title }) else { return }

              inspector.addModifier(kind)
              adding = nil
            })
          }

          if inspector.modifiers.isEmpty
          {
            note("the stack is empty, add one above")
          }

          ForEach(Array(inspector.modifiers.indices), id: \.self)
          { i in
            panel(inspector.modifiers[i], at: i)
          }
        }
        .padding(6)
      }
    }

    @ViewBuilder
    private func panel(_ entry: Modifiers.Entry,
                       at i: Int) -> some View
    {
      let baked = inspector.appliedModifiers.contains(entry.name)
      let title = baked ? "\(entry.name) (applied)" : entry.name

      PropertiesPanel(title,
                      toggle: inspector.modifierShown(entry.name, render: false),
                      fallback: true)
      {
        Properties.row("Type") { Readout(entry.kind.title) }
        Properties.row("")
        {
          Properties.checkbox("Show in Viewport",
                              inspector.modifierShown(entry.name, render: false),
                              fallback: true)
        }
        Properties.row("")
        {
          Properties.checkbox("Show in Renders",
                              inspector.modifierShown(entry.name, render: true),
                              fallback: true)
        }

        ForEach(Array(entry.kind.parameters.indices), id: \.self)
        { p in
          row(entry, entry.kind.parameters[p])
        }
        if entry.kind == .nodes { graph(entry) }

        buttons(entry,
                at: i,
                baked: baked)
        note(baked ? "baked into the mesh, written out when the scene is saved" : entry.kind.note)
      }
    }

    /// What a node graph takes, as the modifier's own properties.
    @ViewBuilder
    private func graph(_ entry: Modifiers.Entry) -> some View
    {
      if let graph = inspector.modifierGraphs[entry.name]
      {
        ForEach(Array(graph.inlets.indices), id: \.self)
        { i in
          let plug = graph.inlets[i]
          if plug.socket.kind != .geometry
          {
            NodeValueRow(plug: plug,
                         change: { inspector.setInlet(plug, of: graph.path, $0) },
                         key: key(Nodes.End(path: graph.path, socket: plug.socket.name).target),
                         live: { inspector.inlet(plug.socket.name, of: entry.name) },
                         scene: inspector.layout?.sceneURL)
          }
        }
        Properties.row("") { PanelButton("Edit Nodes") { inspector.layout?.showNodeEditor(graph.path) } }
      }
    }

    private func key(_ target: KeyTarget) -> (target: KeyTarget, toggle: @MainActor () -> Void)
    {
      (target, { inspector.keyframes?.toggle(target, keyed: inspector.keyState(target) == .keyed) })
    }

    /// The diamond that keys a value, which reads its own state so that a key passing by lays nothing out again.
    private func mark(_ target: KeyTarget) -> LiveKeyMark
    {
      LiveKeyMark(read: { inspector.keyState(target) }, toggle: key(target).toggle)
    }

    @ViewBuilder
    private func row(_ entry: Modifiers.Entry,
                     _ parameter: Modifiers.Parameter) -> some View
    {
      let target = inspector.target(entry.name, parameter)
      let isAnimated = inspector.keyState(target) != .none
      switch parameter.control
      {
        case let .whole(range):
          Properties.row(parameter.label, decorated: mark(target))
          {
            SliderField(value: inspector.modifierNumber(entry.name, parameter),
                        range: range,
                        step: 1,
                        live: isAnimated,
                        key: target,
                        fallback: parameter.fallback)
            { "\(Int($0))" }
          }
        case let .factor(range):
          Properties.row(parameter.label, decorated: mark(target))
          {
            SliderField(value: inspector.modifierNumber(entry.name, parameter),
                        range: range,
                        step: 0.01,
                        live: isAnimated,
                        key: target,
                        fallback: parameter.fallback)
            { String(format: "%.2f", $0) }
          }
        case let .distance(range):
          Properties.row(parameter.label, decorated: mark(target))
          {
            NumberField(value: inspector.modifierNumber(entry.name, parameter),
                        range: range,
                        step: 0.001,
                        live: true,
                        key: target,
                        fallback: parameter.fallback)
            { String(format: "%.4g", $0) }
          }
        case let .vector(range):
          VStack(alignment: .leading, spacing: 2)
          {
            ForEach([0, 1, 2], id: \.self)
            { k in
              Properties.row(k == 0 ? parameter.label : "", decorated: k == 0 ? mark(target) : nil)
              {
                NumberField(value: inspector.modifierNumber(entry.name, parameter, k),
                            range: range,
                            step: 0.01,
                            label: [
                              "X",
                              "Y",
                              "Z",
                            ][k],
                            live: true,
                            key: target,
                            fallback: parameter.defaults[k])
                { String(format: "%.4g", $0) }
              }
            }
          }
        case .toggle:
          Properties.row("")
          {
            Properties.checkbox(parameter.label,
                                inspector.modifierFlag(entry.name, parameter),
                                fallback: parameter.fallback != 0)
          }
        case let .choice(labels):
          Properties.row(parameter.label)
          {
            let standard = Int(parameter.fallback)
            Dropdown(options: labels,
                     selection: inspector.modifierChoice(entry.name, parameter, labels),
                     fallback: labels.indices.contains(standard) ? labels[standard] : labels.first)
          }
      }
    }

    private func buttons(_ entry: Modifiers.Entry,
                         at i: Int,
                         baked: Bool) -> some View
    {
      Properties.row("")
      {
        HStack(spacing: 4)
        {
          IconButton("chevron.up", enabled: i > 0) { inspector.moveModifier(entry.name, up: false) }
            .tip("Move Up")
          IconButton("chevron.down",
                     enabled: i < inspector.modifiers.count - 1)
          {
            inspector.moveModifier(entry.name,
                                   up: true)
          }
          .tip("Move Down")
          IconButton("checkmark.circle", enabled: !baked && inspector.appliable == entry.name)
          {
            inspector.applyModifier(entry.name)
          }
          .tip("Apply", "Writes what the modifier makes into the mesh")

          IconButton("trash", enabled: !baked) { inspector.removeModifier(entry.name) }
            .tip("Remove")
          Spacer()
        }
      }
    }

    private func note(_ text: String) -> some View
    {
      Properties.note(text)
    }
  }
}
