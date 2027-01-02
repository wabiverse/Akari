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
import SwiftCrossUI

extension Kraken
{
  /// The hair properties: the brushes that groom the hair of a mesh, how its strands look, and what it rests on.
  @MainActor
  struct GroomProperties: View
  {
    @State private var inspector: Inspector
    @State private var groom: Groom.Session
    let width: Double

    init(inspector: Inspector,
         groom: Groom.Session,
         width: Double)
    {
      _inspector = State(wrappedValue: inspector)
      _groom = State(wrappedValue: groom)
      self.width = width
    }

    var body: some View
    {
      PropertiesScroll
      {
        VStack(alignment: .leading, spacing: 4)
        {
          if groom.running
          {
            if groom.tool == .add { GroomGrowing(groom: groom) }
            if groom.tool == .select || groom.tool == .braid { GroomBraid(groom: groom) }
            GroomStrands(groom: groom)
            GroomColor(groom: groom)
            GroomStrips(groom: groom)
            GroomMeshes(groom: groom,
                        width: width - 16)
          }
          else
          {
            opening
          }
        }
        .padding(6)
      }
    }

    @ViewBuilder
    private var opening: some View
    {
      if inspector.growsHair, let path = inspector.path
      {
        PropertiesPanel("Hair")
        {
          Properties.row(inspector.isMesh ? "Grows On" : "Name") { Readout(inspector.name) }
          Properties.row("")
          {
            PanelButton("Groom Hair", accent: true)
            {
              Task { try? await groom.start(path) }
            }
          }
          if inspector.isMesh, inspector.isGroom
          {
            Properties.row("")
            {
              PanelButton("Add Hair")
              {
                Task { try? await groom.start(path, adding: true) }
              }
            }
          }
        }
      }
    }
  }

  /// The bar under the header while hair is groomed, with how big and strong the brush is and what it mirrors across.
  @MainActor
  struct GroomHeader: View
  {
    @State private var groom: Groom.Session

    init(groom: Groom.Session)
    {
      _groom = State(wrappedValue: groom)
    }

    var body: some View
    {
      if groom.running
      {
        ToolHeader(mirror: groom.$mirror)
        {
          SymbolIcon(groom.tool.symbol,
                     size: 11,
                     white: 0.9)
          Text(groom.tool.rawValue)
            .font(Properties.font)
            .foregroundColor(Properties.text)
            .frame(width: 44, alignment: .leading)
          BrushBar.size(groom.$radius)
          BrushBar.strength(groom.$strength, fallback: Groom.Session.defaultStrength)
          BrushBar.cursor(groom.$showsRing)
        }
      }
    }
  }

  /// How the hair grows that the Add brush paints.
  @MainActor
  private struct GroomGrowing: View
  {
    @State private var groom: Groom.Session

    init(groom: Groom.Session)
    {
      _groom = State(wrappedValue: groom)
    }

    private var length: Binding<Double>
    {
      Binding(get: { Double(groom.sprout.length) },
              set: { groom.sprout.length = Float($0) })
    }

    private var fall: Binding<Double>
    {
      Binding(get: { Double(groom.sprout.fall) },
              set: { groom.sprout.fall = Float($0) })
    }

    private var spacing: Binding<Double>
    {
      Binding(get: { Double(groom.sprout.spacing) },
              set: { groom.sprout.spacing = Float($0) })
    }

    var body: some View
    {
      PropertiesPanel("New Hair")
      {
        LengthSlider("Length",
                     length,
                     in: 0.005 ... groom.reach,
                     step: 0.005,
                     fallback: Double(Groom.Sprout().length),
                     on: groom.layout)
        Properties.slider("Fall",
                          fall,
                          in: 0 ... 1,
                          step: 0.01,
                          fallback: Double(Groom.Sprout().fall)) { String(format: "%.2f", $0) }
        Properties.check("Match Hair Around",
                         $groom.sprout.isMatching,
                         fallback: true)
        LengthSlider("Guide Spacing",
                     spacing,
                     in: 0.002 ... 0.05 * groom.reach,
                     step: 0.0005,
                     fallback: Double(Groom.Sprout().spacing),
                     on: groom.layout)
      }
    }
  }

  /// Selecting hair and weaving it into a braid.
  @MainActor
  private struct GroomBraid: View
  {
    @State private var groom: Groom.Session

    init(groom: Groom.Session)
    {
      _groom = State(wrappedValue: groom)
    }

    var body: some View
    {
      PropertiesPanel("Selection and Braid")
      {
        Properties.row("Selected") { Readout("\(groom.pickedCount) of \(groom.guideCount)") }
        Properties.row("")
        {
          PanelButton("Select All") { Task { await groom.pick(.all) } }
        }
        Properties.row("")
        {
          PanelButton("Select None") { Task { await groom.pick(.none) } }
        }
        Properties.row("")
        {
          PanelButton("Invert") { Task { await groom.pick(.others) } }
        }
        Properties.row("")
        {
          PanelButton("Select Loose") { Task { await groom.pick(.loose) } }
        }
        LengthSlider("Braid Width",
                     $groom.weave.width,
                     in: 0.005 ... 0.1 * groom.reach,
                     step: 0.001,
                     fallback: Groom.Weave().width,
                     on: groom.layout)
        Properties.slider("Taper",
                          $groom.weave.taper,
                          in: 0.1 ... 1,
                          step: 0.01,
                          fallback: Groom.Weave().taper) { String(format: "%.2f", $0) }
        Properties.slider("Crossings",
                          $groom.weave.crossings,
                          in: 0 ... 40,
                          step: 1,
                          fallback: Groom.Weave().crossings)
        {
          $0 < 1 ? "None, a lock" : String(format: "%.0f",
                                           $0)
        }
        Properties.slider("Looseness",
                          $groom.weave.looseness,
                          in: 0 ... 1,
                          step: 0.01,
                          fallback: Groom.Weave().looseness) { String(format: "%.2f", $0) }
        Properties.slider("Loose End",
                          $groom.weave.tail,
                          in: 0 ... 0.5,
                          step: 0.01,
                          fallback: Groom.Weave().tail) { String(format: "%.2f", $0) }
        Properties.row("")
        {
          PanelButton("Unbraid Selected") { Task { await groom.unbraid() } }
        }
      }
    }
  }

  /// How the strands look that grow between the guides.
  @MainActor
  private struct GroomStrands: View
  {
    @State private var groom: Groom.Session

    init(groom: Groom.Session)
    {
      _groom = State(wrappedValue: groom)
    }

    private var along: Binding<Double>
    {
      Binding(get: { Double(groom.along) },
              set: { count in Task { await groom.setAlong(Int(count)) } })
    }

    private func setting(_ key: WritableKeyPath<Groom.Look, Double> & Sendable) -> Binding<Double>
    {
      Binding(get: { groom.look[keyPath: key] },
              set: { groom.set(key, $0) })
    }

    private func length(_ label: String,
                        _ key: WritableKeyPath<Groom.Look, Double> & Sendable,
                        in range: ClosedRange<Double>,
                        step: Double) -> some View
    {
      LengthSlider(label,
                   setting(key),
                   in: range,
                   step: step,
                   fallback: Groom.Look()[keyPath: key],
                   on: groom.layout)
    }

    private func slider(_ label: String,
                        _ key: WritableKeyPath<Groom.Look, Double> & Sendable,
                        in range: ClosedRange<Double>,
                        step: Double = 0.01,
                        _ format: @escaping (Double) -> String = { String(format: "%.2f", $0) }) -> some View
    {
      Properties.slider(label,
                        setting(key),
                        in: range,
                        step: step,
                        fallback: Groom.Look()[keyPath: key],
                        format)
    }

    var body: some View
    {
      PropertiesPanel("Strands")
      {
        Properties.row("Hair") { Readout("\(groom.guideCount) guides, \(groom.strandCount) strands") }
        Group
        {
          slider("Per Guide",
                 \.strands,
                 in: 1 ... 200,
                 step: 1) { String(format: "%.0f", $0) }
          length("Width",
                 \.width,
                 in: 0.00002 ... 0.001 * groom.reach,
                 step: 0.00001)
          slider("Tip", \.tip, in: 0 ... 1)
          Properties.slider("Points",
                            along,
                            in: Double(Groom.Guides.fewestPoints) ... Double(Groom.Guides.mostPoints),
                            step: 1,
                            fallback: Double(Groom.Guides().along)) { String(format: "%.0f", $0) }
        }
        Group
        {
          slider("Clumping", \.clumping, in: 0 ... 1)
          length("Lock Size",
                 \.lockSize,
                 in: 0.002 ... 0.04 * groom.reach,
                 step: 0.0005)
          slider("Lock Parting", \.parting, in: 0 ... 1)
          length("Frizz",
                 \.frizz,
                 in: 0 ... 0.02 * groom.reach,
                 step: 0.0001)
          length("Curl",
                 \.curl,
                 in: 0 ... 0.03 * groom.reach,
                 step: 0.0005)
          slider("Curl Turns",
                 \.turns,
                 in: 0.5 ... 20,
                 step: 0.5) { String(format: "%.1f", $0) }
          slider("Unevenness", \.unevenness, in: 0 ... 1)
          slider("Flyaways", \.flyaways, in: 0 ... 0.5)
          slider("Soft Hairline", \.hairline, in: 0 ... 1)
        }
      }
    }
  }

  @MainActor
  private struct GroomColor: View
  {
    @State private var groom: Groom.Session

    init(groom: Groom.Session)
    {
      _groom = State(wrappedValue: groom)
    }

    var body: some View
    {
      PropertiesPanel("Color")
      {
        Properties.row("Roots")
        {
          ColorField(color: Binding(get: { groom.look.root },
                                    set: { groom.paint(root: $0) }),
                     fallback: Groom.Look().root)
        }
        Properties.row("Tips")
        {
          ColorField(color: Binding(get: { groom.look.end },
                                    set: { groom.paint(tip: $0) }),
                     fallback: Groom.Look().end)
        }
        Properties.slider("Variation",
                          Binding(get: { groom.look.variation },
                                  set: { groom.set(\.variation, $0) }),
                          in: 0 ... 1,
                          step: 0.01,
                          fallback: Groom.Look().variation) { String(format: "%.2f", $0) }
        Properties.slider("Brightness",
                          Binding(get: { groom.look.brightness },
                                  set: { groom.set(\.brightness, $0) }),
                          in: 0 ... 1,
                          step: 0.01,
                          fallback: Groom.Look().brightness) { String(format: "%.2f", $0) }
        Properties.slider("Shine",
                          Binding(get: { groom.look.shine },
                                  set: { groom.set(\.shine, $0) }),
                          in: 0 ... 5,
                          step: 0.01,
                          fallback: Groom.Look().shine) { String(format: "%.2f", $0) }
        Properties.slider("Roughness",
                          Binding(get: { groom.look.roughness },
                                  set: { groom.set(\.roughness, $0) }),
                          in: 2 ... 45,
                          step: 0.5,
                          fallback: Groom.Look().roughness) { String(format: "%.1f°", $0) }
      }
    }
  }

  /// Turning hair that was modeled as strips into hair that can be groomed.
  @MainActor
  private struct GroomStrips: View
  {
    @State private var groom: Groom.Session

    init(groom: Groom.Session)
    {
      _groom = State(wrappedValue: groom)
    }

    var body: some View
    {
      PropertiesPanel("From a Mesh")
      {
        LengthSlider("Shortest",
                     Binding(get: { groom.shortestStrip },
                             set: { groom.shortestStrip = $0 }),
                     in: 0 ... 0.3 * groom.reach,
                     step: 0.005,
                     fallback: 0.02,
                     on: groom.layout)
        Properties.row("")
        {
          PanelButton("Strips to Hair")
          {
            Task { try? await groom.grow(alongStrips: (groom.layout?.selection ?? []).filter { $0 != groom.mesh }) }
          }
        }
      }
    }
  }

  /// The meshes the hair rests on, and those whose joints its lengths follow.
  @MainActor
  private struct GroomMeshes: View
  {
    @State private var groom: Groom.Session
    let width: Double

    init(groom: Groom.Session,
         width: Double)
    {
      _groom = State(wrappedValue: groom)
      self.width = width
    }

    private var selected: [String]
    {
      (groom.layout?.selection ?? []).filter { $0 != groom.mesh }
    }

    private func list(_ paths: [String],
                      without remove: @escaping ([String]) -> Void) -> some View
    {
      ForEach(paths, id: \.self)
      { path in
        HStack(spacing: 4)
        {
          ChainItem(title: path.split(separator: "/").last.map(String.init) ?? path,
                    detail: "",
                    lit: false,
                    width: max(width - 30, 80)) { groom.layout?.select([path]) }
          ListSignButton(minus: true,
                         lit: false) { remove(paths.filter { $0 != path }) }
        }
      }
    }

    var body: some View
    {
      PropertiesPanel("Rests On")
      {
        list(groom.bodies) { kept in Task { await groom.rest(on: kept) } }
        Properties.row("")
        {
          PanelButton("Add Selected") { Task { await groom.rest(on: groom.bodies + selected) } }
        }
      }
      PropertiesPanel("Moves With")
      {
        list(groom.follows) { kept in Task { await groom.rest(follow: kept) } }
        Properties.row("")
        {
          PanelButton("Add Selected") { Task { await groom.rest(follow: groom.follows + selected) } }
        }
      }
    }
  }
}

extension Kraken.Groom.Session
{
  /// What the viewport's toolbar has for hair: the brushes that place it, and how every brush works. The other brushes
  /// join them where no shelf holds them under the viewport.
  var tools: [[Kraken.PoseTools.Item]]
  {
    let hasShelf = showsShelf && !Kraken.Lib.FormFactor.isTouch
    return brushes(hasShelf ? Array(Kraken.Groom.Tool.groups.prefix(1)) : Kraken.Groom.Tool.groups) + [[showsGuidesTool]]
  }

  private var showsGuidesTool: Kraken.PoseTools.Item
  {
    Kraken.PoseTools.Item(title: "Show Guides",
                          help: "Draws the guides that the strands grow between.",
                          symbol: "point.topleft.down.to.point.bottomright.curvepath",
                          lit: showsGuides) { self.showsGuides.toggle() }
  }

  private func brushes(_ groups: [[Kraken.Groom.Tool]]) -> [[Kraken.PoseTools.Item]]
  {
    groups.map
    { group in
      group.map
      { tool in
        Kraken.PoseTools.Item(title: "\(tool.rawValue) Hair",
                              help: tool.help,
                              symbol: tool.symbol,
                              lit: self.holdsBrush && self.tool == tool) { self.tool = tool }
      }
    }
  }
}

extension Kraken.Groom.Tool
{
  /// Its hint as a sentence, for its tooltip.
  var help: String
  {
    hint.prefix(1).uppercased() + hint.dropFirst() + "."
  }

  /// What a stroke of it does, and what it does with shift held.
  var hint: String
  {
    switch self
    {
      case .add: "drag over the skin to grow hair"
      case .comb: "drag the hair the way it should lie, its roots stay put"
      case .grow: "drag over hair to grow it, or with shift to shorten it"
      case .cut: "drag across hair to cut it there"
      case .smooth: "drag over hair to even it out"
      case .puff: "drag over hair to lift it, or with shift to press it flat"
      case .clump: "drag over hair to draw it together"
      case .twist: "drag over hair to twist it, or with shift the other way"
      case .select: "drag over hair to select it, or with shift to let go of it"
      case .braid: "drag from the head along the way the selected hair should be braided, or gathered with no crossings"
      case .delete: "drag over hair to take it out, roots and all"
    }
  }
}

extension Kraken.Inspector
{
  /// Whether the active prim is a mesh that hair can grow on, or hair that was groomed before.
  var growsHair: Bool
  {
    isMesh || isGroom
  }
}
