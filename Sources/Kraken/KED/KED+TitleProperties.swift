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
  /// The words, picture or color of a title that lies over the camera's frame.
  @MainActor
  struct TitleProperties: View
  {
    @State private var inspector: Inspector
    @Environment(\.controlWidth) private var ownControlWidth

    private static let systemFont = "System"

    init(inspector: Inspector)
    {
      _inspector = State(wrappedValue: inspector)
    }

    var body: some View
    {
      switch inspector.title?.kind ?? .text
      {
        case .text: words
        case .image: picture
        case .color: PropertiesPanel("Color") { look }
      }
    }

    // MARK: panels

    @ViewBuilder
    private var words: some View
    {
      PropertiesPanel("Text")
      {
        Properties.row("Text") { textBox }
        Properties.row("Font")
        {
          Dropdown(options: [Self.systemFont] + TextOutline.families,
                   selection: font,
                   fallback: Self.systemFont)
        }
        Properties.row("Weight")
        {
          Dropdown(options: Akari.Title.Weight.allCases,
                   selection: weight,
                   fallback: .regular)
        }
        number("Size",
               UsdPrim.names.akari.title.size,
               fallback: 0.08,
               range: 0.001 ... 2)
        number("Tracking",
               UsdPrim.names.akari.title.tracking,
               fallback: 0,
               range: -1 ... 5)
        look
      }
      placement
    }

    @ViewBuilder
    private var picture: some View
    {
      PropertiesPanel("Image")
      {
        Properties.row("File") { file }
        number("Size",
               UsdPrim.names.akari.title.size,
               fallback: 0.08,
               range: 0.001 ... 4)
        number("Opacity",
               UsdPrim.names.akari.title.opacity,
               fallback: 1,
               range: 0 ... 1)
      }
      placement
    }

    private var placement: some View
    {
      PropertiesPanel("Placement")
      {
        number("X",
               UsdPrim.names.akari.title.x,
               fallback: 0.5,
               range: -1 ... 2)
        number("Y",
               UsdPrim.names.akari.title.y,
               fallback: 0.5,
               range: -1 ... 2)
      }
    }

    @ViewBuilder
    private var look: some View
    {
      KeyedRow("Color", key(UsdPrim.names.akari.title.color), inspector: inspector)
      {
        ColorField(color: inspector.color(UsdPrim.names.akari.title.color, fallback: SIMD3(1, 1, 1)),
                   key: key(UsdPrim.names.akari.title.color))
      }
      number("Opacity",
             UsdPrim.names.akari.title.opacity,
             fallback: 1,
             range: 0 ... 1)
    }

    // MARK: rows

    private func key(_ name: Tf.Token) -> KeyTarget?
    {
      inspector.path.map { KeyTarget(path: $0, name: name.string) }
    }

    private func number(_ label: String,
                        _ name: Tf.Token,
                        fallback: Double,
                        range: ClosedRange<Double>) -> some View
    {
      KeyedRow(label, key(name), inspector: inspector)
      {
        NumberField(value: inspector.number(name, fallback: fallback),
                    range: range,
                    step: 0.01,
                    live: true,
                    key: key(name),
                    fallback: fallback,
                    format: { String(format: "%.3f", $0) })
      }
    }

    private var textBox: some View
    {
      let text = inspector.titled(\.text, "Text", fallback: "") { $0.akari.title.text = $1 }
      #if os(macOS)
        return NativeTextField(text: text, width: Double(ownControlWidth ?? Properties.controlWidth))
      #else
        return TextField("Text", text: text)
      #endif
    }

    private var file: some View
    {
      let name = ((inspector.title?.image ?? "") as NSString).lastPathComponent
      let shown = Readout(name.isEmpty ? "None" : name)
      #if os(macOS)
        return TextureRow(file: name,
                          name: "Picture",
                          pick: { [inspector] in inspector.setTitleImage($0) }) { shown }
      #else
        return shown
      #endif
    }

    private var font: Binding<String?>
    {
      let family = inspector.titled(\.font, "Font", fallback: "") { $0.akari.title.font = $1 }
      return Binding(get: { family.wrappedValue.isEmpty ? Self.systemFont : family.wrappedValue },
                     set: { family.wrappedValue = $0 == Self.systemFont ? "" : $0 ?? "" })
    }

    private var weight: Binding<Akari.Title.Weight?>
    {
      let weight = inspector.titled(\.weight, "Weight", fallback: .regular)
      {
        $0.akari.title.weight = Tf.Token($1.rawValue)
      }
      return Binding(get: { weight.wrappedValue }, set: { weight.wrappedValue = $0 ?? .regular })
    }
  }
}
