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

extension Kraken.Properties
{
  /// Switches side by side across the control column, each on or off by itself.
  @MainActor
  static func toggles(_ label: String,
                      _ items: [(title: String, isOn: Binding<Bool>, fallback: Bool)]) -> some View
  {
    row(label)
    {
      Kraken.ControlWidthReader
      { room in
        let width = Double(room - (items.count - 1)) / Double(max(items.count, 1))
        HStack(spacing: 1)
        {
          ForEach(Array(items.indices), id: \.self)
          { i in
            let item = items[i]
            let help = Kraken.PropertyHelp(name: "\(label) \(item.title)")
            Kraken.Segment(title: item.title,
                           selected: item.isOn.wrappedValue,
                           width: width)
              .onTapGesture { item.isOn.wrappedValue.toggle() }
              .propertyHelp(help)
              {
                Kraken.PropertyDocs.toggle($0,
                                           help: help,
                                           isOn: item.isOn,
                                           fallback: item.fallback)
              }
          }
        }
        .cornerRadius(4)
      }
    }
  }

  /// The axes a tool mirrors across.
  @MainActor
  static func mirror(_ mirror: Binding<Kraken.MirrorAxes>,
                     fallback: Kraken.MirrorAxes = Kraken.MirrorAxes()) -> some View
  {
    toggles("Mirror", Kraken.MirrorAxes.Axis.allCases.map
    { axis in
      (axis.name,
       Binding(get: { mirror.wrappedValue[axis] },
               set: { mirror.wrappedValue[axis] = $0 }),
       fallback[axis])
    })
  }
}

extension Kraken
{
  /// The bar under the viewport's header in Edit Mode: the tool in hand, and what it mirrors across.
  @MainActor
  struct EditHeader: View
  {
    @State private var layout: Layout

    init(layout: Layout)
    {
      _layout = State(wrappedValue: layout)
    }

    var body: some View
    {
      ToolHeader(mirror: $layout.mirror)
      {
        Text(layout.tool.title)
          .font(Properties.font)
          .foregroundColor(Properties.text)
      }
    }
  }

  /// The bar under a viewport's header, with the settings of the tool in hand. They scroll where there is no room for all
  /// of them, and the mirror switches stay at the end.
  @MainActor
  struct ToolHeader<Settings: View>: View
  {
    private let mirror: Binding<MirrorAxes>
    private let settings: () -> Settings

    init(mirror: Binding<MirrorAxes>,
         @ViewBuilder settings: @escaping () -> Settings)
    {
      self.mirror = mirror
      self.settings = settings
    }

    var body: some View
    {
      VStack(spacing: 0)
      {
        Rectangle()
          .fill(Color(srgbWhite: 0.09))
          .frame(height: 1)
        HStack(spacing: 8)
        {
          HStack(spacing: 6)
          {
            settings()
            Spacer()
          }
          .padding(.leading, 8)
          .headerRow(height: 28)
          MirrorBar(mirror)
            .padding(.trailing, 8)
        }
        .frame(height: 28)
        .background(Properties.region)
      }
    }
  }

  /// The mirror switches at the end of a viewport's tool bar, one for each axis.
  @MainActor
  struct MirrorBar: View
  {
    private let mirror: Binding<MirrorAxes>

    init(_ mirror: Binding<MirrorAxes>)
    {
      self.mirror = mirror
    }

    var body: some View
    {
      HStack(spacing: 6)
      {
        SymbolIcon("arrow.left.and.right.righttriangle.left.righttriangle.right",
                   size: 11,
                   white: 0.8)
        HStack(spacing: 1)
        {
          ForEach(MirrorAxes.Axis.allCases, id: \.self)
          { axis in
            BarToggle("",
                      label: axis.name,
                      on: mirror.wrappedValue[axis]) { mirror.wrappedValue[axis].toggle() }
              .tip("Mirror \(axis.name)")
          }
        }
      }
    }
  }
}
