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

import Foundation
import SwiftCrossUI

extension Kraken
{
  /// Every brush in a row under the viewport, larger than in the toolbar and named, sorted into the groups they work in.
  @MainActor
  struct BrushShelf: View
  {
    /// Brushes that work in the same way, under the name of their tab.
    struct Group
    {
      var name: String
      var brushes: [Brush]
    }

    struct Brush
    {
      var name: String
      var symbol: String
      /// A picture of what the brush does, which shows in place of its symbol and name.
      var picture: URL?
      /// What a stroke of it does, which its tooltip says.
      var hint = ""
      var isPicked: Bool
      var pick: @MainActor () -> Void
    }

    let groups: [Group]
    @State private var shown: String?
    @State private var search = ""

    init(_ groups: [Group])
    {
      self.groups = groups
    }

    private var brushes: [Brush]
    {
      groups.filter { shown == nil || $0.name == shown }
        .flatMap(\.brushes)
        .filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }
    }

    /// The height of the row of brushes, which is lower where pictures say enough without their names.
    private static let height = 62.0

    var body: some View
    {
      VStack(alignment: .leading, spacing: 0)
      {
        HStack(spacing: 2)
        {
          tab("All", nil)
          ForEach(groups, id: \.name) { tab($0.name, $0.name) }
          Spacer()
          SearchField(text: $search, width: 140)
        }
        .padding(.horizontal, 8)
        .frame(height: 26)
        .background(Color(srgbWhite: 0.11))

        ScrollView(.horizontal)
        {
          HStack(spacing: 4)
          {
            ForEach(brushes, id: \.name) { cell($0) }
          }
          .padding(.horizontal, 8)
          .padding(.vertical, 5)
        }
        .frame(height: Self.height + 10)
      }
      .background(Properties.region)
    }

    private func cell(_ brush: Brush) -> some View
    {
      picture(of: brush)
        .frame(width: 66, height: Self.height)
        .background(RoundedRectangle(cornerRadius: 5)
          .fill(brush.isPicked ? Properties.accent : Color(srgbWhite: 0.16)))
        .onTapGesture { brush.pick() }
        .tip(brush.name, brush.hint)
    }

    @ViewBuilder
    private func picture(of brush: Brush) -> some View
    {
      if let picture = brush.picture
      {
        Image(picture)
          .resizable()
          .frame(width: 60, height: 56)
          .cornerRadius(4)
      }
      else
      {
        VStack(spacing: 3)
        {
          SymbolIcon(brush.symbol,
                     size: 22,
                     white: brush.isPicked ? 1 : 0.85)
            .frame(width: 58, height: 38)
          Text(brush.name)
            .font(.system(size: 10))
            .foregroundColor(brush.isPicked ? Properties.text : Properties.label)
        }
      }
    }

    private func tab(_ title: String,
                     _ group: String?) -> some View
    {
      Text(title)
        .font(Properties.font)
        .foregroundColor(shown == group ? Properties.text : Properties.label)
        .padding(.horizontal, 8)
        .frame(height: 20)
        .background(RoundedRectangle(cornerRadius: 4)
          .fill(shown == group ? Properties.field : Color(srgbWhite: 0, opacity: 0)))
        .onTapGesture { shown = group }
    }
  }

  /// The brushes that sculpt, under the sculpt viewport.
  @MainActor
  struct SculptShelf: View
  {
    @State private var sculpt: Sculpt

    init(sculpt: Sculpt)
    {
      _sculpt = State(wrappedValue: sculpt)
    }

    private static let names = [
      "Build",
      "Shape",
      "Move",
    ]

    var body: some View
    {
      if sculpt.showsShelf
      {
        let sculpt = sculpt
        BrushShelf(zip(Self.names, SculptBrush.groups).map
        { name, brushes in
          BrushShelf.Group(name: name,
                           brushes: brushes.map
                           { brush in
                             BrushShelf.Brush(name: brush.rawValue,
                                              symbol: brush.symbol,
                                              picture: brush.picture,
                                              isPicked: sculpt.tool == .brush
                                                && sculpt.brush == brush) { sculpt.brush = brush }
                           })
        })
      }
    }
  }

  /// The brushes that shape and style hair, under the viewport of the Strands tab. The toolbar has the ones that add,
  /// delete and select it.
  @MainActor
  struct GroomShelf: View
  {
    @State private var groom: Groom.Session

    init(groom: Groom.Session)
    {
      _groom = State(wrappedValue: groom)
    }

    private static let names = [
      "Shape",
      "Style",
    ]

    var body: some View
    {
      if groom.running, groom.showsShelf
      {
        let groom = groom
        BrushShelf(zip(Self.names, Groom.Tool.groups.dropFirst()).map
        { name, tools in
          BrushShelf.Group(name: name,
                           brushes: tools.map
                           { tool in
                             BrushShelf.Brush(name: tool.rawValue,
                                              symbol: tool.symbol,
                                              hint: tool.help,
                                              isPicked: groom.holdsBrush
                                                && groom.tool == tool) { groom.tool = tool }
                           })
        })
      }
    }
  }
}
