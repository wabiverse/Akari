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
import protocol SwiftCrossUI.ObservableObject
import class SwiftCrossUI.Published

extension Kraken
{
  /// The material properties for the surface the active geometry is bound to.
  @MainActor
  struct MaterialProperties: View
  {
    @State private var inspector: Inspector
    @Environment(\.controlWidth) private var ownControlWidth

    init(inspector: Inspector)
    {
      _inspector = State(wrappedValue: inspector)
    }

    var body: some View
    {
      PropertiesScroll
      {
        VStack(alignment: .leading, spacing: 4)
        {
          // When a material is picked on its own, the tab edits that material, so there is nothing to bind it to.
          if inspector.isMaterial
          {
            Properties.row("Material") { Readout(Choice(path: inspector.material).description) }
          }
          else
          {
            Properties.row("Material") { Dropdown(options: choices, selection: chosen) }
            Properties.row("")
            {
              Text("+ New")
                .font(Properties.font)
                .foregroundColor(Properties.text)
                .frame(width: Double(ownControlWidth ?? Properties.controlWidth),
                       height: Double(Properties.rowHeight))
                .background(RoundedRectangle(cornerRadius: 4).fill(Properties.field))
                .onTapGesture { inspector.newMaterial() }
            }
            if let layout = inspector.layout
            {
              FaceMaterial(inspector: inspector,
                           layout: layout,
                           choices: choices)
            }
          }

          if !inspector.material.isEmpty
          {
            Properties.row("Surface") { Readout(inspector.shader.split(separator: "/").last.map(String.init) ?? "—") }
            if inspector.isPxrSurface || inspector.isHair
            {
              Properties.row("Shades As") { Dropdown(options: Shading.allCases, selection: shading) }
            }
            Properties.row("Edits To") { Readout(inspector.materialRoute) }
            Properties.row("") { PanelButton("Edit Nodes") { inspector.showMaterialNodes() } }
            PropertiesPanel("Preview")
            {
              MaterialPreviewView(preview: inspector.materialPreview())
            }

            let pages = inspector.pages
            if pages.isEmpty
            {
              PropertiesPanel("Surface")
              {
                ForEach(Array(inspector.inputs.indices), id: \.self)
                { i in
                  input(i)
                }
              }
            }
            else
            {
              ForEach(Array(pages.indices), id: \.self)
              { p in
                page(pages[p], expanded: pages[p].expanded)
              }
            }
          }
        }
        .padding(6)
      }
    }

    /// A stage material as the browse dropdown lists it, by its name.
    struct Choice: Equatable, CustomStringConvertible
    {
      var path: String
      var description: String
      {
        path.split(separator: "/").last.map(String.init) ?? path
      }
    }

    /// The material of the faces that are selected in edit mode. Picking another one gives it to them.
    private struct FaceMaterial: View
    {
      let inspector: Inspector
      @State private var layout: Layout
      let choices: [Choice]

      init(inspector: Inspector,
           layout: Layout,
           choices: [Choice])
      {
        self.inspector = inspector
        _layout = State(wrappedValue: layout)
        self.choices = choices
      }

      var body: some View
      {
        if layout.mode == .edit, let face = layout.mesh?.selectedFaceList.first
        {
          Properties.row("Faces")
          {
            Dropdown(options: choices,
                     selection: Binding(get: { Choice(path: inspector.material(ofFace: face)) },
                                        set: { if let choice = $0 { inspector.assign(material: choice.path) } }))
          }
        }
      }
    }

    private var choices: [Choice]
    {
      inspector.materials.map(Choice.init)
    }

    private var chosen: Binding<Choice?>
    {
      Binding(get: { inspector.material.isEmpty ? nil : Choice(path: inspector.material) },
              set: { if let choice = $0 { inspector.bind(material: choice.path) } })
    }

    /// What a material scatters light as.
    enum Shading: String, CaseIterable, CustomStringConvertible
    {
      case surface = "Surface"
      case hair = "Hair"

      var description: String
      {
        rawValue
      }
    }

    private var shading: Binding<Shading?>
    {
      Binding(get: { inspector.isHair ? .hair : .surface },
              set: { if let picked = $0 { inspector.shadeAsHair(picked == .hair) } })
    }

    private func page(_ page: Inspector.Page,
                      expanded: Bool) -> some View
    {
      PropertiesPanel(page.title, expanded: expanded)
      {
        ForEach(page.inputs, id: \.self)
        { i in
          input(i)
        }

        ForEach(Array(page.pages.indices), id: \.self)
        { p in
          PropertiesPanel(page.pages[p].title,
                          expanded: false,
                          nested: true)
          {
            ForEach(page.pages[p].inputs, id: \.self)
            { i in
              input(i)
            }
          }
        }
      }
    }

    /// The attribute an input is on the surface's shader.
    private func target(_ field: Inspector.Field) -> KeyTarget?
    {
      inspector.shader.isEmpty ? nil : KeyTarget(path: inspector.shader, name: field.name.string)
    }

    /// Sets an input back to the default its shader's definition gives it.
    private func reset(_ field: Inspector.Field) -> (@MainActor () -> Void)?
    {
      guard let target = target(field) else { return nil }

      return { [inspector] in inspector.keyframes?.reset(target) }
    }

    @ViewBuilder
    private func input(_ i: Int) -> some View
    {
      let field = inspector.inputs[i]
      let label = field.label.isEmpty ? Inspector.label(field.name) : field.label
      if field.checkbox, field.texture.isEmpty
      {
        let isOn = inspector.inputFlag(i)
        let help = target(field).map(PropertyDocs.help(for:)) ?? PropertyHelp(name: label)
        Properties.row("")
        {
          Checkbox(label: label, isOn: isOn)
            .propertyHelp(help)
            { owner in
              var focus = PropertyDocs.toggle(owner,
                                              help: help,
                                              isOn: isOn,
                                              fallback: nil)
              focus.reset = reset(field)
              return focus
            }
        }
      }
      else
      {
        KeyedRow(label, field.texture.isEmpty
          && field.options.isEmpty
          && !inspector.shader.isEmpty
          ? KeyTarget(path: inspector.shader, name: field.name.string) : nil, inspector: inspector)
        {
          #if os(macOS)
            if takesTexture(field)
            {
              TextureRow(file: field.texture,
                         name: label,
                         pick: { [inspector] in inspector.setTexture(field, $0) }) { value(field, i) }
            }
            else { value(field, i) }
          #else
            value(field, i)
          #endif
        }
      }
    }

    /// Whether a picture can stand in for an input's value, which it can for a color, a number or a normal.
    private func takesTexture(_ field: Inspector.Field) -> Bool
    {
      guard field.options.isEmpty, !inspector.shader.isEmpty else { return false }

      return !field.texture.isEmpty
        || field.isColor
        || field.components == 1
        || field.name.string.hasSuffix("ormal")
    }

    @ViewBuilder
    private func value(_ field: Inspector.Field,
                       _ i: Int) -> some View
    {
      if !field.texture.isEmpty
      {
        Readout(field.texture)
      }
      else if !field.options.isEmpty
      {
        Dropdown(options: field.options,
                 selection: inspector.inputOption(i),
                 help: target(field).map(PropertyDocs.help(for:)),
                 reset: reset(field))
      }
      else if field.components == 3, field.isColor
      {
        ColorField(color: inspector.inputColor(i),
                   key: inspector.shader.isEmpty ? nil : KeyTarget(path: inspector.shader,
                                                                   name: field.name.string))
      }
      else if field.components == 1, let range = PxrSurfaceLayout.range(of: field.name) ?? HairShaderLayout.range(of: field.name)
      {
        SliderField(value: inspector.input(i),
                    range: range,
                    step: (range.upperBound - range.lowerBound) / 200,
                    live: true,
                    key: target(field)) { String(format: "%.1f", $0) }
      }
      else if field.components == 1
      {
        NumberField(value: inspector.input(i),
                    step: 0.01,
                    key: inspector.shader.isEmpty ? nil : KeyTarget(path: inspector.shader,
                                                                    name: field.name.string))
        { String(format: "%.3f", $0) }
      }
      else
      {
        Readout(field.value)
      }
    }
  }
}
