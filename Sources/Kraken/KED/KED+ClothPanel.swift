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

extension Kraken
{
  /// The cloth properties: making the active mesh a garment or cutting a new one around it, its fabric, its pins and
  /// the meshes it rests on.
  @MainActor
  struct ClothProperties: View
  {
    @State private var inspector: Inspector
    @State private var cloth: Cloth.Session
    @State private var pattern = Cloth.Pattern.robe
    @State private var weave = Cloth.Weave.medium
    let width: Double

    init(inspector: Inspector,
         cloth: Cloth.Session,
         width: Double)
    {
      _inspector = State(wrappedValue: inspector)
      _cloth = State(wrappedValue: cloth)
      self.width = width
    }

    var body: some View
    {
      PropertiesScroll
      {
        VStack(alignment: .leading, spacing: 4)
        {
          if cloth.running
          {
            Group
            {
              ClothControls(cloth: cloth)
              ClothFabric(cloth: cloth)
            }
            Group
            {
              ClothPins(cloth: cloth)
              ClothColliders(cloth: cloth,
                             width: width - 16)
              ClothShot(cloth: cloth)
            }
          }
          else
          {
            opening
          }
        }
        .padding(6)
      }
    }

    private var columns: Binding<Double>
    {
      Binding(get: { Double(cloth.hanging.columns) },
              set: { cloth.hanging.columns = Int($0) })
    }

    private var rows: Binding<Double>
    {
      Binding(get: { Double(cloth.hanging.rows) },
              set: { cloth.hanging.rows = Int($0) })
    }

    /// A garment that can't be cut says why in the status bar.
    private func cutGarment()
    {
      let selection = inspector.layout?.selection ?? []
      Task { try? await cloth.make(pattern, weave: weave, around: selection) }
    }

    @ViewBuilder
    private var opening: some View
    {
      PropertiesPanel("New Garment")
      {
        Properties.row("Shape")
        {
          Dropdown(options: Cloth.Pattern.allCases.map(\.rawValue),
                   selection: Binding(get: { pattern.rawValue },
                                      set: { name in pattern = Cloth.Pattern(rawValue: name ?? "") ?? pattern }),
                   fallback: Cloth.Pattern.robe.rawValue)
        }
        Properties.row("Weave")
        {
          Dropdown(options: Cloth.Weave.allCases.map(\.rawValue),
                   selection: Binding(get: { weave.rawValue },
                                      set: { name in weave = Cloth.Weave(rawValue: name ?? "") ?? weave }),
                   fallback: Cloth.Weave.medium.rawValue)
        }
        Properties.row("")
        {
          PanelButton("Cut and Drape", accent: true)
          {
            cutGarment()
          }
        }
        Properties.note("it is cut around what is selected")
      }
      if inspector.isMesh, let path = inspector.path
      {
        PropertiesPanel("This Mesh")
        {
          Properties.row("Name") { Readout(inspector.name) }
          Properties.row("")
          {
            PanelButton("Drape This Mesh") { Task { try? await cloth.start(path) } }
          }
        }
        PropertiesPanel("On a Character")
        {
          Properties.slider("Bone Columns",
                            columns,
                            in: 2 ... 24,
                            step: 1,
                            fallback: Double(Cloth.Hanging().columns)) { String(format: "%.0f", $0) }
          Properties.slider("Bone Rows",
                            rows,
                            in: 2 ... 32,
                            step: 1,
                            fallback: Double(Cloth.Hanging().rows)) { String(format: "%.0f", $0) }
          Properties.slider("Ease In",
                            $cloth.hanging.ease,
                            in: 0.01 ... 0.5,
                            step: 0.01,
                            fallback: Cloth.Hanging().ease) { String(format: "%.0f cm", $0 * 100) }
          Properties.row("")
          {
            PanelButton("Hang on Character") { Task { try? await cloth.hang(path) } }
          }
          Properties.note("it swings while the game runs")
        }
      }
    }
  }
}

extension Kraken
{
  /// The buttons that run a garment and end it.
  @MainActor
  private struct ClothControls: View
  {
    @State private var cloth: Cloth.Session

    init(cloth: Cloth.Session)
    {
      _cloth = State(wrappedValue: cloth)
    }

    var body: some View
    {
      Properties.row("Garment") { Readout(cloth.path?.split(separator: "/").last.map(String.init) ?? "") }
      Properties.row("")
      {
        PanelButton(cloth.playing ? "Pause Cloth" : "Play Cloth") { cloth.playing.toggle() }
      }
      Properties.row("")
      {
        PanelButton("Reset Cloth") { cloth.reset() }
      }
      Properties.row("")
      {
        PanelButton("Keep Cloth", accent: true) { cloth.keep() }
      }
      Properties.row("")
      {
        PanelButton("Cancel Cloth") { cloth.stop() }
      }
    }
  }

  /// What the garment is made of, and what pulls it down and blows it about.
  @MainActor
  private struct ClothFabric: View
  {
    private static let standard = Cloth.Settings()
    private static let custom = "Custom"

    @State private var cloth: Cloth.Session

    init(cloth: Cloth.Session)
    {
      _cloth = State(wrappedValue: cloth)
    }

    private var preset: Binding<String?>
    {
      Binding(get: { cloth.settings.preset?.rawValue ?? Self.custom },
              set: { name in name.flatMap(Cloth.Preset.init).map { cloth.settings.wear($0) } })
    }

    /// Every preset, and a name for a fabric that is none of them.
    private var presets: [String]
    {
      Cloth.Preset.allCases.map(\.rawValue) + (cloth.settings.preset == nil ? [Self.custom] : [])
    }

    /// A slider for one of the cloth's values. What the fabric is made of only shows a key mark once it has a key.
    private func slider(_ name: String,
                        _ key: String,
                        in range: ClosedRange<Double>,
                        step: Double = 0.01,
                        isFabric: Bool = false,
                        _ format: @escaping (Double) -> String = { String(format: "%.2f", $0) }) -> some View
    {
      let setting = Cloth.Settings.names[key] ?? \.gravity
      let target = cloth.target(key)

      return Properties.row(name,
                            decorated: LiveKeyMark(isQuiet: isFabric, read: { cloth.keys[key] ?? .none })
                            {
                              cloth.layout?.keyframes.toggle(target, keyed: cloth.keys[key] == .keyed)
                            })
      {
        SliderField(value: Binding(get: { (cloth.live ?? cloth.settings)[keyPath: setting] },
                                   set: { cloth.set(key, $0) }),
                    range: range,
                    step: step,
                    live: true,
                    key: target,
                    fallback: Self.standard[keyPath: setting],
                    format: format)
      }
    }

    var body: some View
    {
      PropertiesPanel("Fabric")
      {
        Properties.row("Preset")
        {
          Dropdown(options: presets,
                   selection: preset,
                   fallback: Cloth.Preset.cotton.rawValue)
        }
        Group
        {
          slider("Size", "size", in: 0.5 ... 1.5) { String(format: "%.0f %%", $0 * 100) }
          slider("Stretch",
                 "stretch",
                 in: 0 ... 1,
                 isFabric: true)
          slider("Softness",
                 "fold",
                 in: 0 ... 1,
                 isFabric: true)
          slider("Settling",
                 "damping",
                 in: 0 ... 0.5,
                 isFabric: true)
          slider("Grip",
                 "friction",
                 in: 0 ... 1,
                 isFabric: true)
          slider("Hold Shape",
                 "shape",
                 in: 0 ... 1,
                 isFabric: true)
          slider("Gap",
                 "thickness",
                 in: 0.001 ... 0.05,
                 step: 0.001,
                 isFabric: true) { String(format: "%.1f cm", $0 * 100) }
        }
        Group
        {
          slider("Gravity",
                 "gravity",
                 in: -1 ... 3,
                 step: 0.05)
          slider("Wind",
                 "wind",
                 in: 0 ... 30,
                 step: 0.1) { String(format: "%.1f", $0) }
          slider("Wind Turn",
                 "windTurn",
                 in: -180 ... 180,
                 step: 1) { String(format: "%.0f°", $0) }
          slider("Gusts", "gusts", in: 0 ... 1)
        }
      }
    }
  }

  /// The points that hold still, and how the hand takes hold.
  @MainActor
  private struct ClothPins: View
  {
    @State private var cloth: Cloth.Session

    init(cloth: Cloth.Session)
    {
      _cloth = State(wrappedValue: cloth)
    }

    var body: some View
    {
      PropertiesPanel("Hand and Pins")
      {
        Properties.slider("Hand Size",
                          $cloth.hand,
                          in: 0.005 ... 0.3,
                          step: 0.005,
                          fallback: Cloth.Session.defaultHand) { String(format: "%.1f cm", $0 * 100) }
        Properties.check("Pin Where Dropped",
                         $cloth.pinsDropped,
                         fallback: false)
        Properties.row("Pins") { Readout("\(cloth.pins.count)") }
        Properties.row("")
        {
          PanelButton("Pin Top Edge") { cloth.pinTop() }
        }
        Properties.row("")
        {
          PanelButton("Clear Pins") { cloth.clearPins() }
        }
        Properties.note("drag to pull, shift click to pin")
      }
    }
  }

  /// What the pins go along with, and swinging the garment through the whole shot.
  @MainActor
  private struct ClothShot: View
  {
    @State private var cloth: Cloth.Session

    init(cloth: Cloth.Session)
    {
      _cloth = State(wrappedValue: cloth)
    }

    private func followSelected()
    {
      guard let path = cloth.layout?.selection.first(where: { $0 != cloth.path }) else { return }

      cloth.follow(path)
    }

    var body: some View
    {
      PropertiesPanel("Shot")
      {
        Properties.row("Pins Follow")
        {
          Readout(cloth.carrier?.split(separator: "/").last.map(String.init) ?? "Nothing")
        }
        Properties.row("")
        {
          PanelButton("Follow Selected") { followSelected() }
        }
        if cloth.carrier != nil
        {
          Properties.row("")
          {
            PanelButton("Stay in Place") { cloth.carrier = nil }
          }
        }
        Properties.row("")
        {
          PanelButton("Record Shot", accent: true) { Task { await cloth.recordShot() } }
        }
        Properties.note("it swings from the first frame to the last")
      }
    }
  }

  /// The meshes and characters the garment rests on. Any mesh in the scene can be one.
  @MainActor
  private struct ClothColliders: View
  {
    @State private var cloth: Cloth.Session
    let width: Double

    init(cloth: Cloth.Session,
         width: Double)
    {
      _cloth = State(wrappedValue: cloth)
      self.width = width
    }

    var body: some View
    {
      PropertiesPanel("Colliders")
      {
        ForEach(cloth.colliders, id: \.self)
        { path in
          HStack(spacing: 4)
          {
            ChainItem(title: path.split(separator: "/").last.map(String.init) ?? path,
                      detail: "",
                      lit: false,
                      width: max(width - 30, 80)) { cloth.layout?.select([path]) }
            ListSignButton(minus: true,
                           lit: false) { cloth.removeCollider(path) }
          }
        }
        if cloth.colliders.isEmpty
        {
          Properties.note("nothing to rest on yet")
        }
        Properties.row("")
        {
          PanelButton(cloth.picking ? "Click a Mesh…" : "Pick Collider", accent: cloth.picking)
          {
            cloth.layout?.pickCollider()
          }
        }
        Properties.row("")
        {
          PanelButton("Add Selected")
          {
            cloth.addColliders(cloth.layout?.selection ?? [])
          }
        }
      }
    }
  }
}
