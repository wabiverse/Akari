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
  /// The bar under the viewport's header in the Texture Paint tab, with the settings of the brush in hand.
  @MainActor
  struct PaintHeader: View
  {
    @State private var painting: TexturePainting

    init(painting: TexturePainting)
    {
      _painting = State(wrappedValue: painting)
    }

    var body: some View
    {
      ToolHeader(mirror: painting.$mirror)
      {
        SymbolIcon(painting.tool.symbol,
                   size: 11,
                   white: 0.9)
        colors
        HeaderMenu(painting.blend.rawValue, width: 76) { blends }
          .tip("Blend", "How the color goes over what is there")
        BrushBar.size(painting.$radius, width: 112)
        BrushBar.strength(painting.$strength,
                          fallback: 1,
                          width: 112)
        BrushBar.shape(painting.$falloff)
        BrushBar.cursor(painting.$showsRing)
      }
    }

    private var colors: some View
    {
      HStack(spacing: 2)
      {
        ColorField(color: painting.$color)
          .environment(\.controlWidth, 34)
        ColorField(color: painting.$otherColor)
          .environment(\.controlWidth, 34)
        IconButton("arrow.left.arrow.right") { painting.swapColors() }
          .tip("Swap Colors", "X does the same")
      }
    }

    private var blends: [MenuEntry]
    {
      PaintBlend.allCases.map
      { blend in
        MenuEntry(title: blend.rawValue, checked: painting.blend == blend) { painting.blend = blend }
      }
    }
  }

  /// The pictures of the active mesh's material.
  @MainActor
  struct PaintProperties: View
  {
    @State private var painting: TexturePainting
    @State private var images: ImageSession
    @State private var size = 1024

    init(painting: TexturePainting,
         images: ImageSession)
    {
      _painting = State(wrappedValue: painting)
      _images = State(wrappedValue: images)
    }

    /// The inputs that a picture can be added to, in the order they are picked from.
    private static let inputs: [ShaderInput] = [
      .diffuseColor,
      .specularRoughness,
      .specularFaceColor,
      .bumpNormal,
      .presence,
      .glowColor,
    ]

    private static let sizes = [
      512,
      1024,
      2048,
      4096,
    ]

    private var painted: [TexturePainting.Slot]
    {
      painting.slots.filter { $0.file != nil }
    }

    var body: some View
    {
      PropertiesScroll
      {
        VStack(alignment: .leading, spacing: 4)
        {
          PropertiesPanel("Texture Slots")
          {
            ForEach(painted) { row($0) }
            Properties.row("Add")
            {
              HeaderMenu("Picture", width: 110) { additions }
            }
            Properties.row("Size")
            {
              Dropdown(options: Self.sizes,
                       selection: Binding(get: { size }, set: { size = $0 ?? size }),
                       fallback: 1024)
            }
            Properties.row("")
            {
              PanelButton("Save All Images") { images.savePictures() }
            }
          }
        }
        .padding(6)
      }
    }

    private func row(_ slot: TexturePainting.Slot) -> some View
    {
      Properties.row(slot.input.label)
      {
        PanelButton(slot.file?.lastPathComponent ?? "",
                    accent: painting.active == slot.input) { painting.paint(on: slot) }
      }
    }

    private var additions: [MenuEntry]
    {
      let taken = Set(painted.map(\.input))
      let inputs = painting.slots.isEmpty ? Self.inputs : painting.slots.map(\.input)
      return inputs.filter { !taken.contains($0) }.map
      { input in
        MenuEntry(input.label) { painting.addPicture(to: input, size: size) }
      }
    }
  }
}

extension Kraken.TexturePainting
{
  /// The brushes in the viewport's toolbar.
  var tools: [[Kraken.PoseTools.Item]]
  {
    [
      Kraken.PaintTool.allCases.map
      { tool in
        Kraken.PoseTools.Item(title: tool.rawValue,
                              help: tool.help,
                              symbol: tool.symbol,
                              lit: self.holdsBrush && self.tool == tool)
        {
          self.tool = tool
          self.isPutDown = false
        }
      },
    ]
  }
}
