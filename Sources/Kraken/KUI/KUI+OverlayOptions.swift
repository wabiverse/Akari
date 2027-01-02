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
import HydraKit
import SwiftCrossUI

extension Kraken
{
  /// What the overlays draw over the scene, under the arrow beside their button in the viewport's header.
  @MainActor
  struct OverlayOptions: View
  {
    @State private var layout: Layout
    let engine: Akari.RenderEngine
    let hydra: Hydra.RenderEngine
    let close: @MainActor () -> Void

    @Environment(\.self) private var environment

    @State private var showsOutline: Bool
    @State private var thickness: Double
    @State private var color: Color

    private static let fieldWidth = 96.0

    init(layout: Layout,
         engine: Akari.RenderEngine,
         hydra: Hydra.RenderEngine,
         close: @escaping @MainActor () -> Void)
    {
      _layout = State(wrappedValue: layout)
      self.engine = engine
      self.hydra = hydra
      self.close = close
      let c: Pixar.GfVec4f = hydra.selectionOutlineColor

      _showsOutline = State(wrappedValue: engine.showsSelectionOutline)
      _thickness = State(wrappedValue: Double(hydra.selectionOutlineWidth))
      _color = State(wrappedValue: Color(srgbRed: Double(c[0]),
                                         green: Double(c[1]),
                                         blue: Double(c[2]),
                                         opacity: Double(c[3])))
    }

    var body: some View
    {
      HeaderPopup(title: "Viewport Overlays", close: close)
      {
        Properties.checkbox("Grid", layout.$overlayParts.grid, fallback: true)
        Properties.checkbox("3D Cursor", layout.$overlayParts.cursor, fallback: true)
        Properties.checkbox("Lights and Cameras", layout.$overlayParts.extras, fallback: true)
        Properties.checkbox("Origins", layout.$overlayParts.origins, fallback: true)
        Properties.checkbox("Selection Outline",
                            $showsOutline.onChange { engine.showsSelectionOutline = $0 },
                            fallback: true)
        HStack(spacing: 6)
        {
          label("Thickness")
          SliderField(value: $thickness.onChange { hydra.selectionOutlineWidth = Int32($0.rounded()) },
                      range: 1 ... 10,
                      step: 1,
                      width: Self.fieldWidth) { "\(Int($0)) px" }
            .environment(\.propertyLabel, "Thickness")
            .frame(width: Self.fieldWidth)
        }
        HStack(spacing: 6)
        {
          label("Color")
          ColorPicker("", selection: $color.onChange(paint))
        }
      }
    }

    private func label(_ text: String) -> some View
    {
      Text(text)
        .font(Properties.font)
        .foregroundColor(Properties.label)
        .frame(width: 60, alignment: .leading)
    }

    private func paint(_ color: Color)
    {
      let c = color.resolve(in: environment)
      hydra.selectionOutlineColor = Pixar.GfVec4f(c.red,
                                                  c.green,
                                                  c.blue,
                                                  c.opacity)
    }
  }
}
