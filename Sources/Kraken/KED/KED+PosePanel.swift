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
  /// The bar under the animation tab's header, with the sliders and switches of posing, the way the brush settings sit
  /// over the sculpt viewport. It shows while posing, and the mode menu above it enters and leaves pose mode.
  @MainActor
  struct PoseHeader: View
  {
    @State private var posing: PoseSession
    @State private var rigging: RigSession

    init(posing: PoseSession)
    {
      _posing = State(wrappedValue: posing)
      _rigging = State(wrappedValue: posing.rigging)
    }

    var body: some View
    {
      if posing.isActive
      {
        VStack(spacing: 0)
        {
          Rectangle()
            .fill(Color(srgbWhite: 0.09))
            .frame(height: 1)
          HStack(spacing: 6)
          {
            switch rigging.work
            {
              case .pose:
                sliders
                Spacer()
                switches
              case .bones:
                Spacer()
                symmetry
              case .weights:
                brush
                Spacer()
                symmetry
            }
          }
          .padding(.horizontal, 8)
          .headerRow(height: 28)
          .background(Properties.region)
        }
      }
    }

    private var symmetry: some View
    {
      BarToggle("arrow.left.and.right.righttriangle.left.righttriangle.right",
                on: rigging.symmetric) { rigging.symmetric.toggle() }
        .tip("Symmetry", "Changes the left and right sides of the body together")
    }

    /// The weight brush, with the same controls a sculpting brush has.
    private var brush: some View
    {
      let rigging = rigging
      return HStack(spacing: 6)
      {
        HeaderMenu(rigging.brush.rawValue, width: 76)
        {
          WeightBoard.Brush.allCases.map { brush in MenuEntry(title: brush.rawValue,
                                                              checked: rigging.brush == brush) { rigging.brush = brush } }
        }
        label("Size", 28)
        SliderField(value: rigging.$radius,
                    range: RigSession.radii,
                    step: 1,
                    width: 96,
                    name: "weightRadius",
                    fallback: RigSession.defaultRadius) { "\(Int($0)) px" }
          .environment(\.propertyLabel, "Size")
          .frame(width: 96)
        label("Strength", 50)
        SliderField(value: rigging.$strength,
                    range: 0.01 ... 1,
                    step: 0.01,
                    width: 86,
                    name: "weightStrength",
                    fallback: RigSession.defaultStrength) { String(format: "%.2f", $0) }
          .environment(\.propertyLabel, "Strength")
          .frame(width: 86)
        HeaderMenu("Falloff", width: 74)
        {
          SculptFalloff.allCases.map { falloff in MenuEntry(title: falloff.rawValue,
                                                            checked: rigging.falloff == falloff) { rigging.falloff = falloff } }
        }
      }
    }

    private func label(_ text: String,
                       _ width: Double) -> some View
    {
      Text(text)
        .font(Properties.font)
        .foregroundColor(Properties.label)
        .frame(width: width, alignment: .trailing)
    }

    /// Leans the pose between the keys around it, sets how long a planted hand or foot stays, and how hard the rest of
    /// the body holds its pose.
    private var sliders: some View
    {
      let posing = posing
      return HStack(spacing: 6)
      {
        label("Between", 46)
        SliderField(value: Binding(get: { posing.between },
                                   set: { posing.lean($0) }),
                    range: 0 ... 1,
                    step: 0.01,
                    width: 92,
                    live: true,
                    ended: { posing.endLean() },
                    name: "between",
                    fallback: 0.5)
        { $0 < 0.005 ? "Before" : $0 > 0.995 ? "After" : String(format: "%.0f%%", $0 * 100) }
          .environment(\.propertyLabel, "Between")
          .frame(width: 92)
        label("Ease Over", 54)
        SliderField(value: posing.$easeOver,
                    range: 0 ... 24,
                    step: 1,
                    width: 76,
                    name: "easeOver",
                    fallback: 0) { $0 < 0.5 ? "Off" : String(format: "%.0f frames", $0) }
          .environment(\.propertyLabel, "Ease Over")
          .frame(width: 76)
        label("Plant", 30)
        SliderField(value: posing.$plantSpan,
                    range: 2 ... 96,
                    step: 1,
                    width: 76,
                    name: "plantSpan",
                    fallback: PoseSession.defaultPlantSpan) { String(format: "%.0f frames", $0) }
          .environment(\.propertyLabel, "Plant")
          .frame(width: 76)
        if posing.body != nil, posing.wholeBody
        {
          label("Stiffness", 50)
          SliderField(value: posing.$hold.stiffness,
                      range: 0.1 ... 5,
                      step: 0.1,
                      width: 54,
                      name: "stiffness",
                      fallback: 1) { String(format: "%.1f", $0) }
            .environment(\.propertyLabel, "Stiffness")
            .frame(width: 54)
        }
      }
    }

    /// What a drag pulls along, and what the viewport draws around the pose.
    private var switches: some View
    {
      let posing = posing
      return HStack(spacing: 2)
      {
        if posing.body != nil
        {
          BarToggle("figure.arms.open",
                    on: posing.wholeBody) { posing.wholeBody.toggle() }
            .tip("Whole Body", "Lets the rest of the body follow the bone you drag")
          if posing.wholeBody
          {
            BarToggle("shoeprints.fill",
                      on: posing.hold.feet) { posing.hold.feet.toggle() }
              .tip("Plant Feet", "Keeps the feet where they stand while the body moves")
          }
        }
        BarToggle("square.3.layers.3d",
                  on: posing.onion) { posing.onion.toggle() }
          .tip("Ghosts", "Shows the poses before and after this frame")
        BarToggle("scribble.variable",
                  on: posing.showsPath) { posing.showsPath.toggle() }
          .tip("Path", "Draws where the picked bone travels over time")
      }
    }
  }

  /// A posing tool in the viewport's toolbar, as small as the layout tools above it. Its tooltip names it.
  @MainActor
  struct PoseToolCell: View
  {
    let item: PoseTools.Item

    @State private var hovered = false

    init(_ item: PoseTools.Item)
    {
      self.item = item
    }

    private var fill: Color
    {
      if item.lit { return Properties.accent }
      return item.enabled && hovered ? Properties.fieldHover : Color(srgbWhite: 0.16, opacity: 0.92)
    }

    var body: some View
    {
      SymbolIcon(item.symbol,
                 size: LayoutToolbar.cell * 0.46,
                 white: item.enabled ? 0.9 : 0.35)
        .frame(width: LayoutToolbar.cell, height: LayoutToolbar.cell)
        .background(RoundedRectangle(cornerRadius: 4).fill(fill))
        .tip(item.title, item.help)
        .onHover { hovered = $0 }
        .onTapGesture { if item.enabled { item.action() } }
    }
  }
}
