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

#if os(macOS)
  import AppKit
#endif
import Foundation
import SwiftCrossUI

extension Kraken.SculptFalloff: CustomStringConvertible
{
  var description: String
  {
    rawValue
  }
}

extension Kraken.SculptShape: CustomStringConvertible
{
  var description: String
  {
    rawValue
  }
}

extension Kraken.SculptCombine: CustomStringConvertible
{
  var description: String
  {
    rawValue
  }
}

extension Kraken.SculptDetail: CustomStringConvertible
{
  var description: String
  {
    rawValue
  }
}

extension Kraken.SculptShading: CustomStringConvertible
{
  var description: String
  {
    rawValue
  }
}

extension Kraken.SculptFill: CustomStringConvertible
{
  var description: String
  {
    rawValue
  }
}

extension Kraken.SculptPlacement: CustomStringConvertible
{
  var description: String
  {
    rawValue
  }
}

extension Kraken
{
  /// A text button as wide as the other controls in the column, so the panel's right edge lines up.
  @MainActor
  struct PanelButton: View
  {
    let title: String
    var accent = false
    /// How wide it draws, which is the control column unless told otherwise.
    var width: Double?
    let action: () -> Void

    @State private var hovered = false
    @Environment(\.controlWidth) private var ownControlWidth

    init(_ title: String,
         accent: Bool = false,
         width: Double? = nil,
         action: @escaping () -> Void)
    {
      self.title = title
      self.accent = accent
      self.width = width
      self.action = action
    }

    var body: some View
    {
      Text(title)
        .font(Properties.font)
        .foregroundColor(Properties.text)
        .frame(width: width ?? Double(ownControlWidth ?? Properties.controlWidth),
               height: Double(Properties.rowHeight))
        .background(RoundedRectangle(cornerRadius: 4)
          .fill(accent ? Properties.accent : hovered ? Properties.fieldHover : Properties.field))
        .onHover { hovered = $0 }
        .onTapGesture { action() }
    }
  }

  /// A small icon toggle for the bars over the viewport.
  @MainActor
  struct BarToggle: View
  {
    let symbol: String
    let label: String
    let on: Bool
    let action: () -> Void

    init(_ symbol: String,
         label: String = "",
         on: Bool,
         action: @escaping () -> Void)
    {
      self.symbol = symbol
      self.label = label
      self.on = on
      self.action = action
    }

    var body: some View
    {
      HStack(spacing: 3)
      {
        if !symbol.isEmpty
        {
          SymbolIcon(symbol,
                     size: Lib.FormFactor.isTouch ? 14 : 10,
                     white: on ? 1 : 0.8)
        }
        if !label.isEmpty
        {
          Text(label)
            .font(Properties.font)
            // A tight bar scrolls instead of cutting the name short.
            .fixedSize()
            .foregroundColor(on ? Properties.text : Properties.label)
        }
      }
      .padding(.horizontal, 6)
      .frame(height: Lib.FormFactor.isTouch ? 36 : 22)
      .background(RoundedRectangle(cornerRadius: Lib.FormFactor.isTouch ? 9 : 4).fill(on ? Properties.accent : Properties.menu))
      .onTapGesture { action() }
    }
  }

  #if os(macOS)
    /// A header button that opens a menu under itself, drawn like the header's own buttons.
    final class HeaderMenuView: NSView
    {
      var title = ""
      var symbol: String?
      var entries: () -> [MenuEntry] = { [] }
      private var hovered = false
      private var tracking: NSTrackingArea?

      private static let button = NSColor(white: 0.27, alpha: 1)
      private static let ink = NSColor(white: 0.88, alpha: 1)
      private static let font = NSFont.systemFont(ofSize: 11)

      override var isFlipped: Bool
      {
        true
      }

      override func updateTrackingAreas()
      {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds,
                                  options: [
                                    .mouseEnteredAndExited,
                                    .activeInKeyWindow,
                                  ],
                                  owner: self,
                                  userInfo: nil)
        addTrackingArea(area)
        tracking = area
      }

      override func mouseEntered(with _: NSEvent)
      {
        hovered = true
        needsDisplay = true
      }

      override func mouseExited(with _: NSEvent)
      {
        hovered = false
        needsDisplay = true
      }

      override func mouseDown(with _: NSEvent)
      {
        MenuPanel.show(MenuEntry.menu(entries()),
                       at: CGPoint(x: bounds.minX + 12, y: bounds.maxY + 12),
                       in: self)
      }

      override func draw(_: NSRect)
      {
        let r = bounds.insetBy(dx: 0, dy: 1)
        (hovered ? Self.button.highlight(withLevel: 0.1) ?? Self.button : Self.button).setFill()
        NSBezierPath(roundedRect: r,
                     xRadius: 4,
                     yRadius: 4).fill()

        var x = r.minX + 7
        if let symbol,
           let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
           .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 11, weight: .regular)
             .applying(NSImage.SymbolConfiguration(paletteColors: [Self.ink])))
        {
          let side: CGFloat = 13
          let scale = min(side / image.size.width, side / image.size.height, 1)
          let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
          image.draw(in: CGRect(x: x + (side - size.width) / 2,
                                y: r.midY - size.height / 2,
                                width: size.width,
                                height: size.height),
                     from: .zero,
                     operation: .sourceOver,
                     fraction: 1,
                     respectFlipped: true,
                     hints: nil)
          x += side + 6
        }

        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingMiddle
        let attributes: [NSAttributedString.Key: Any] = [
          .font: Self.font,
          .foregroundColor: Self.ink,
          .paragraphStyle: paragraph,
        ]
        let text = title as NSString
        let height = text.size(withAttributes: attributes).height
        text.draw(in: CGRect(x: x,
                             y: r.midY - height / 2,
                             width: max(r.maxX - 18 - x, 0),
                             height: height),
                  withAttributes: attributes)
        AreaKindButtonView.drawArrow(at: CGPoint(x: r.maxX - 10, y: r.midY), color: Self.ink)
      }
    }
  #endif

  /// A header button that opens a menu, used to pick the brush or the falloff.
  @MainActor
  struct HeaderMenu: View
  {
    let title: String
    var symbol: String?
    let width: Double
    let entries: () -> [MenuEntry]

    init(_ title: String,
         symbol: String? = nil,
         width: Double,
         entries: @escaping () -> [MenuEntry])
    {
      self.title = title
      self.symbol = symbol
      self.width = width
      self.entries = entries
    }

    var body: some View
    {
      #if os(macOS)
        NativeView(make: { HeaderMenuView() },
                   update: { [title, symbol, entries] view in
                     view.title = title
                     view.symbol = symbol
                     view.entries = entries
                     view.needsDisplay = true
                   },
                   size: { [width] _ in ViewSize(width, 22) })
      #else
        Text(title)
          .font(Properties.font)
          .foregroundColor(Properties.text)
          .frame(width: width, height: 22)
      #endif
    }
  }

  /// The tools down the side of the sculpt viewport. The brushes that shape clay are in the row under it, and the first
  /// button goes back to the last one picked.
  @MainActor
  struct SculptToolShelf: View
  {
    @State private var sculpt: Sculpt
    let layout: Layout

    init(layout: Layout)
    {
      self.layout = layout
      _sculpt = State(wrappedValue: layout.sculpt)
    }

    /// A button of the toolbar: one of the tools, or a brush that has its own button.
    private enum Item: Hashable
    {
      case tool(SculptTool)
      case brush(SculptBrush)

      var title: String
      {
        switch self
        {
          case let .tool(tool): tool.rawValue
          case let .brush(brush): brush.rawValue
        }
      }

      var help: String
      {
        switch self
        {
          case let .tool(tool): tool.help
          case .brush(.paint): "Paints the clay."
          case .brush(.mask): "Paints a mask that holds the clay in place."
          case .brush: "Draws lines over the clay."
        }
      }
    }

    private static let groups: [[Item]] = [
      [
        .tool(.brush),
        .brush(.paint),
        .brush(.mask),
        .brush(.pencil),
      ],
      [.tool(.shape)],
      [
        .tool(.boxMask),
        .tool(.boxTrim),
      ],
      [
        .tool(.move),
        .tool(.rotate),
        .tool(.scale),
      ],
    ]

    static let cell = Lib.FormFactor.isTouch ? 42.0 : 28.0
    static let width = cell + 16

    private func isPicked(_ item: Item) -> Bool
    {
      switch item
      {
        case .tool(.brush): sculpt.tool == .brush && !sculpt.brush.isTool
        case let .tool(tool): sculpt.tool == tool
        case let .brush(brush): sculpt.tool == .brush && sculpt.brush == brush
      }
    }

    private func pick(_ item: Item)
    {
      switch item
      {
        case .tool(.brush): sculpt.brush = sculpt.sculptingBrush
        case let .tool(tool): sculpt.tool = tool
        case let .brush(brush): sculpt.brush = brush
      }
    }

    var body: some View
    {
      if layout.showsToolbar
      {
        PropertiesScroll
        {
          VStack(spacing: 2)
          {
            ForEach(Array(Self.groups.indices), id: \.self)
            { g in
              ForEach(Self.groups[g], id: \.self)
              { item in
                icon(item)
                  .frame(width: Self.cell, height: Self.cell)
                  .background(RoundedRectangle(cornerRadius: Lib.FormFactor.isTouch ? 10 : 4)
                    .fill(isPicked(item) ? Properties.accent : Color(srgbWhite: 0.16, opacity: 0.92)))
                  .tip(item.title, item.help)
                  .onTapGesture { pick(item) }
              }

              Spacer().frame(height: 6)
            }
          }
          .padding(8)
        }
        .frame(width: Self.width)
      }
    }

    @ViewBuilder
    private func icon(_ item: Item) -> some View
    {
      switch item
      {
        // these look the same as they do in every other viewport
        case .tool(.move): ToolIcon(tool: .move)
        case .tool(.rotate): ToolIcon(tool: .rotate)
        case .tool(.scale): ToolIcon(tool: .scale)
        case let .tool(tool): symbol(tool.symbol, isPicked(item))
        case let .brush(brush): symbol(brush.symbol, isPicked(item))
      }
    }

    private func symbol(_ name: String,
                        _ isPicked: Bool) -> some View
    {
      SymbolIcon(name,
                 size: Self.cell * 0.46,
                 white: isPicked ? 1 : 0.86)
    }
  }

  /// What the sculpt viewport is looking at, written over its top left corner.
  @MainActor
  struct SculptInfo: View
  {
    @State private var sculpt: Sculpt
    let layout: Layout

    init(layout: Layout)
    {
      self.layout = layout
      _sculpt = State(wrappedValue: layout.sculpt)
    }

    private func line(_ text: String) -> some View
    {
      Text(text)
        .font(.system(size: 11))
        .foregroundColor(Color(srgbWhite: 0.92))
    }

    private func count(_ title: String,
                       _ value: String) -> some View
    {
      HStack(spacing: 0)
      {
        line(title).frame(width: 74, alignment: .leading)
        line(value)
      }
    }

    var body: some View
    {
      VStack(alignment: .leading, spacing: 3)
      {
        line("User Perspective")
        if let path = sculpt.primPath
        {
          line(String(path.split(separator: "/").last ?? ""))
          Spacer().frame(height: 8)
          count("Vertices", sculpt.counts.vertices.formatted())
          count("Faces", sculpt.counts.faces.formatted())
          count("Clay Faces", sculpt.surfaceFaces.formatted())
          count("Voxel Size", Sculpt.format(voxel: Double(sculpt.volume.voxel)))
        }
      }
      .padding(.leading, layout.showsToolbar ? Int(SculptToolShelf.cell) + 22 : 12)
      .padding(.top, 10)
    }
  }

  /// The bar under the header with the settings of the tool in hand.
  @MainActor
  struct SculptHeader: View
  {
    @State private var sculpt: Sculpt

    init(sculpt: Sculpt)
    {
      _sculpt = State(wrappedValue: sculpt)
    }

    var body: some View
    {
      let sculpt = sculpt
      HStack(spacing: 6)
      {
        switch sculpt.tool
        {
          case .brush:
            HeaderMenu(sculpt.brush.rawValue,
                       symbol: sculpt.brush.symbol,
                       width: 132) { brushes }
            size
            strength
            direction
            menus
          case .shape:
            title
            size
            HeaderMenu(sculpt.shape.rawValue, width: 84)
            {
              SculptShape.allCases.map { shape in MenuEntry(title: shape.rawValue,
                                                            checked: sculpt.shape == shape) { sculpt.shape = shape } }
            }
            HeaderMenu(sculpt.combine.rawValue, width: 84)
            {
              SculptCombine.allCases.map { combine in MenuEntry(title: combine.rawValue,
                                                                checked: sculpt.combine == combine) { sculpt.combine = combine } }
            }
          default:
            title
        }

        Spacer()

        if !sculpt.tool.transforms { MirrorBar(sculpt.$mirror) }

        HeaderMenu(sculpt.isRemeshing ? "Remeshing…" : "Remesh", width: 76) { sculpt.remeshEntries }
        HeaderMenu("Options", width: 70) { options }
      }
      .padding(.horizontal, 8)
      .headerRow(height: 28)
      .background(Properties.region)
    }

    private var title: some View
    {
      HStack(spacing: 6)
      {
        SymbolIcon(sculpt.tool.symbol,
                   size: 11,
                   white: 0.9)
        Text(sculpt.tool.rawValue)
          .font(Properties.font)
          .foregroundColor(Properties.text)
      }
      .padding(.horizontal, 4)
    }

    private var brushes: [MenuEntry]
    {
      let sculpt = sculpt
      return SculptBrush.groups.enumerated().flatMap
      { i, group in
        (i > 0 ? [MenuEntry.separator] : [])
          + group.map { brush in MenuEntry(title: brush.rawValue,
                                           checked: sculpt.brush == brush) { sculpt.brush = brush } }
      }
    }

    private var size: some View
    {
      let sculpt = sculpt
      return HStack(spacing: 1)
      {
        BrushBar.size(sculpt.$radius)
        BarToggle("hand.draw", on: sculpt.pressureSize) { sculpt.pressureSize.toggle() }
          .tip("Pressure Size", "Lets the pen's pressure set the size of the brush")
      }
    }

    private var strength: some View
    {
      let sculpt = sculpt
      return HStack(spacing: 1)
      {
        BrushBar.strength(sculpt.$strength, fallback: sculpt.brush.defaultStrength)
        BarToggle("hand.draw", on: sculpt.pressureStrength) { sculpt.pressureStrength.toggle() }
          .tip("Pressure Strength", "Lets the pen's pressure set the strength of the brush")
      }
    }

    private var direction: some View
    {
      let sculpt = sculpt
      return HStack(spacing: 1)
      {
        BarToggle("plus", on: !sculpt.invert) { sculpt.invert = false }
          .tip("Add")
        BarToggle("minus", on: sculpt.invert) { sculpt.invert = true }
          .tip("Subtract")
      }
    }

    private var menus: some View
    {
      let sculpt = sculpt
      return HStack(spacing: 6)
      {
        HeaderMenu("Brush", width: 62)
        {
          [
            MenuEntry(title: "Paint While Sculpting",
                      checked: sculpt.paintsWhileSculpting) { sculpt.paintsWhileSculpting.toggle() },
            MenuEntry.separator,
            MenuEntry(title: "Reset Brush") { sculpt.resetBrush() },
          ]
        }
        HeaderMenu("Stroke", width: 64)
        {
          [
            ("Off", 0.0),
            ("Light", 0.3),
            ("Medium", 0.5),
            ("Strong", 0.8),
          ].map
          { name, amount in
            MenuEntry(title: "Stabilizer \(name)",
                      checked: abs(sculpt.lazy - amount) < 0.05) { sculpt.lazy = amount }
          }
        }
        BrushBar.shape(sculpt.$falloff)
        BrushBar.cursor(sculpt.$showsRing)
      }
    }

    private var options: [MenuEntry]
    {
      let sculpt = sculpt
      return [
        MenuEntry(title: "Show Mask", checked: sculpt.showsMask) { sculpt.showsMask.toggle() },
        MenuEntry(title: "Show Reference", checked: sculpt.showsReference) { sculpt.showsReference.toggle() },
      ]
    }
  }

  /// Remesh sits beside the other sculpt buttons on touch, and shows an hourglass while it runs.
  @MainActor
  struct SculptRemeshButton: View
  {
    @State private var sculpt: Sculpt

    init(sculpt: Sculpt)
    {
      _sculpt = State(wrappedValue: sculpt)
    }

    var body: some View
    {
      let sculpt = sculpt
      MenuButton(symbol: sculpt.isRemeshing ? "hourglass" : "point.3.connected.trianglepath.dotted")
      {
        sculpt.remeshEntries
      }
    }
  }

  /// Size and strength run along the bottom of the viewport on touch, going to two rows when one row would be too short
  /// to drag.
  @MainActor
  struct SculptBrushBar: View
  {
    @State private var sculpt: Sculpt
    let width: Double

    init(sculpt: Sculpt,
         width: Double)
    {
      _sculpt = State(wrappedValue: sculpt)
      self.width = width
    }

    static let spacing = 8.0
    static let inset = 10.0
    static let icon = 14.0
    static let toggle = icon + 12
    static let widest = 220.0
    static let shortest = 110.0

    /// The width one slider gets when a row holds the given number of icon, slider and toggle sets.
    private func slider(sets: Double) -> Double
    {
      let fixed = sets * (Self.icon + Self.toggle + Self.spacing * 2) + Self.spacing * (sets - 1) + Self.inset * 4
      return min(max((width - fixed) / sets, 0), Self.widest)
    }

    private func radius(_ width: Double) -> some View
    {
      HStack(spacing: Int(Self.spacing))
      {
        SymbolIcon("circle.dashed",
                   size: Self.icon,
                   white: 0.9)
        SliderField(value: sculpt.$radius,
                    range: 4 ... 400,
                    step: 1,
                    width: width) { "\(Int($0))" }
          .frame(width: width)
        BarToggle("minus.circle", on: sculpt.invert) { sculpt.invert.toggle() }
      }
    }

    private func strength(_ width: Double) -> some View
    {
      HStack(spacing: Int(Self.spacing))
      {
        SymbolIcon("bolt.fill",
                   size: Self.icon,
                   white: 0.9)
        SliderField(value: sculpt.$strength,
                    range: 0 ... 1,
                    step: 0.01,
                    width: width) { String(format: "%.2f", $0) }
          .frame(width: width)
        MirrorBar(sculpt.$mirror)
      }
    }

    var body: some View
    {
      let one = slider(sets: 2)
      let rows = Group
      {
        if one >= Self.shortest
        {
          HStack(spacing: Int(Self.spacing))
          {
            radius(one)
            strength(one)
          }
        }
        else
        {
          let two = slider(sets: 1)
          VStack(spacing: 6)
          {
            radius(two)
            strength(two)
          }
        }
      }

      return rows
        .padding(.horizontal, Int(Self.inset))
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 14).fill(Touch.chrome))
        .padding(Int(Self.inset))
    }
  }

  /// The brush in hand, as a picture of a stroke of it or as its symbol.
  @MainActor
  private struct BrushPicture: View
  {
    let brush: SculptBrush
    let width: Double

    private static let height = 112.0

    var body: some View
    {
      if let picture = brush.picture
      {
        Image(picture)
          .resizable()
          .frame(width: Self.height * 1.1, height: Self.height)
          .frame(width: width, height: Self.height)
      }
      else
      {
        SymbolIcon(brush.symbol,
                   size: 44,
                   white: 0.92)
          .frame(width: width, height: Self.height)
      }
    }
  }

  /// The sculpting tab's properties, in the same frame as every other editor, with tabs, a header and scrolling panels.
  @MainActor
  struct SculptProperties: View
  {
    @State private var sculpt: Sculpt
    @State private var tab = Tab.tool
    let layout: Layout
    private let panelWidth: Int

    /// The editor's tabs, from top to bottom, split the way the render editor splits its own.
    enum Tab: CaseIterable, Hashable
    {
      case tool
      case paint
      case sculpt
      case look

      var title: String
      {
        switch self
        {
          case .tool: "Tool"
          case .paint: "Paint"
          case .sculpt: "Sculpt"
          case .look: "Look"
        }
      }

      var icon: TabIcon.Kind
      {
        switch self
        {
          case .tool: .properties
          case .paint: .material
          case .sculpt: .object
          case .look: .render
        }
      }
    }

    /// `width` is what the sidebar gives the panels after the tab column. Controls stretch to fill it.
    init(layout: Layout,
         width: Int = Properties.width)
    {
      panelWidth = max(width, Properties.narrowest)
      Properties.panelWidth = panelWidth
      self.layout = layout
      _sculpt = State(wrappedValue: layout.sculpt)
    }

    /// Colors kept as rgb numbers, shown through the same swatch every other panel uses.
    private func color(_ get: @escaping () -> SIMD3<Double>,
                       _ set: @escaping (SIMD3<Double>) -> Void) -> Binding<SIMD3<Float>>
    {
      Binding(get: { SIMD3<Float>(get()) }, set: { set(SIMD3<Double>($0)) })
    }

    private func swatch(_ label: String,
                        _ binding: Binding<SIMD3<Float>>,
                        fallback: SIMD3<Double>) -> some View
    {
      Properties.row(label) { ColorField(color: binding, fallback: SIMD3<Float>(fallback)) }
    }

    private func slider(_ label: String,
                        _ value: Binding<Double>,
                        _ range: ClosedRange<Double>,
                        _ step: Double,
                        fallback: Double,
                        format: @escaping (Double) -> String = { String(format: "%.2f", $0) }) -> some View
    {
      Properties.slider(label,
                        value,
                        in: range,
                        step: step,
                        fallback: fallback,
                        format)
    }

    private func choice<Value: Equatable & CustomStringConvertible>(_ label: String,
                                                                    _ options: [Value],
                                                                    fallback: Value,
                                                                    _ get: @escaping () -> Value,
                                                                    _ set: @escaping (Value) -> Void) -> some View
    {
      Properties.row(label)
      {
        Dropdown(options: options,
                 selection: Binding(get: { get() }, set: { if let v = $0 { set(v) } }),
                 fallback: fallback)
      }
    }

    private func button(_ title: String,
                        accent: Bool = false,
                        _ action: @escaping () -> Void) -> some View
    {
      Properties.row("") { PanelButton(title, accent: accent, action: action) }
    }

    /// A checkbox under a label that names what it belongs to, laid out the way the output panel lays them out.
    private func check(_ label: String,
                       _ title: String,
                       _ isOn: Binding<Bool>,
                       fallback: Bool) -> some View
    {
      Properties.row(label) { Properties.checkbox(title, isOn, fallback: fallback) }
    }

    /// The paints that reach the painting's palette: bone, rose, ink, crimson, gunmetal and umber.
    static let swatches: [SIMD3<Double>] = [
      SIMD3(0.93, 0.89, 0.86),
      SIMD3(0.78, 0.62, 0.58),
      SIMD3(0.55, 0.22, 0.27),
      SIMD3(0.62, 0.04, 0.09),
      SIMD3(0.06, 0.06, 0.07),
      SIMD3(0.22, 0.23, 0.25),
      SIMD3(0.42, 0.33, 0.24),
      SIMD3(0.72, 0.66, 0.55),
    ]

    var body: some View
    {
      HStack(spacing: 0)
      {
        VStack(spacing: 2)
        {
          ForEach(Tab.allCases, id: \.self)
          { t in
            TabIcon(kind: t.icon,
                    background: tab == t ? Properties.tabActiveWhite : Properties.tabButtonWhite)
              .frame(width: 24, height: 24)
              .background(RoundedRectangle(cornerRadius: 4).fill(tab == t ? Properties.tabActive : Properties.tabButton))
              .onTapGesture { tab = t }
              .tip(t.title)
          }

          Spacer()
        }
        .padding(.vertical, 6)
        .frame(width: 30)
        .background(Properties.tabs)

        VStack(alignment: .leading, spacing: 0)
        {
          HStack(spacing: 6)
          {
            TabIcon(kind: tab.icon, background: Properties.tabActiveWhite)
            Text(tab.title)
              .font(.system(size: 11))
              .foregroundColor(Properties.text)
            Spacer()
            Text("AKARI 灯り")
              .font(.system(size: 10, weight: .semibold))
              .foregroundColor(Properties.label)
          }
          .padding(.horizontal, 12)
          .padding(.vertical, 7)

          PropertiesScroll
          {
            VStack(alignment: .leading, spacing: 4)
            {
              if tab == .tool
              {
                tool
              }
              else if tab == .paint
              {
                paint
              }
              else if tab == .sculpt
              {
                sculptTab(sculpt)
              }
              else
              {
                look
              }
            }
            .padding(6)
          }
        }
        .propertyColumns(in: panelWidth)
        .frame(width: Double(panelWidth))
        .background(Properties.region)
      }
    }

    /// The brush and what it draws with.
    @ViewBuilder
    private var tool: some View
    {
      let sculpt = sculpt
      PropertiesPanel("Brush Asset")
      {
        Properties.row("")
        {
          ControlWidthReader
          { room in
            VStack(alignment: .leading, spacing: 0)
            {
              BrushPicture(brush: sculpt.brush, width: Double(room))
              Text(sculpt.brush.rawValue)
                .font(Properties.font)
                .foregroundColor(Properties.text)
                .padding(.horizontal, 8)
                .frame(width: Double(room),
                       height: 22,
                       alignment: .leading)
                .background(Color(srgbWhite: 0.12))
            }
            .background(RoundedRectangle(cornerRadius: 5).fill(Color(srgbWhite: 0.2)))
            .cornerRadius(5)
          }
        }
      }

      PropertiesPanel("Brush Settings")
      {
        slider("Size",
               sculpt.$radius,
               2 ... 400,
               1,
               fallback: Sculpt.Defaults.radius) { "\(Int($0)) px" }
        slider("Strength",
               sculpt.$strength,
               0 ... 1,
               0.001,
               fallback: sculpt.brush.defaultStrength) { String(format: "%.3f", $0) }
        Properties.row("Direction")
        {
          Segmented(options: [
            "Add",
            "Subtract",
          ],
          selection: Binding(get: { sculpt.invert ? "Subtract" : "Add" },
                             set: { sculpt.invert = $0 == "Subtract" }),
          fallback: Sculpt.Defaults.invert ? "Subtract" : "Add")
        }
        Properties.toggles("Pressure", [
          ("Size", sculpt.$pressureSize, Sculpt.Defaults.pressureSize),
          ("Strength", sculpt.$pressureStrength, Sculpt.Defaults.pressureStrength),
        ])
        check("Paint",
              "While Sculpting",
              sculpt.$paintsWhileSculpting,
              fallback: Sculpt.Defaults.paintsWhileSculpting)
        #if !os(macOS)
          check("Fingers",
                "Sculpt",
                sculpt.$fingersSculpt,
                fallback: Sculpt.Defaults.fingersSculpt)
        #endif

        PropertiesPanel("Stroke",
                        expanded: false,
                        nested: true)
        {
          slider("Stabilizer",
                 sculpt.$lazy,
                 0 ... 1,
                 0.01,
                 fallback: Sculpt.Defaults.lazy)
        }
        PropertiesPanel("Shape",
                        expanded: false,
                        nested: true)
        {
          choice("Falloff",
                 SculptFalloff.allCases,
                 fallback: Sculpt.Defaults.falloff,
                 { sculpt.falloff }) { sculpt.falloff = $0 }
        }
        PropertiesPanel("Cursor",
                        expanded: false,
                        toggle: sculpt.$showsRing,
                        fallback: true,
                        nested: true) {}
      }

      remesh

      if sculpt.brush == .pencil
      {
        PropertiesPanel("Pencil")
        {
          swatch("Color",
                 color({ sculpt.pencilColor }) { sculpt.pencilColor = $0 },
                 fallback: Sculpt.Defaults.pencilColor)
          slider("Width",
                 sculpt.$pencilWidth,
                 1 ... 60,
                 0.5,
                 fallback: Sculpt.Defaults.pencilWidth) { "\(Int($0)) pt" }
          slider("Opacity",
                 sculpt.$pencilOpacity,
                 0.05 ... 1,
                 0.01,
                 fallback: Sculpt.Defaults.pencilOpacity)
          choice("Placement",
                 SculptPlacement.allCases,
                 fallback: Sculpt.Defaults.placement,
                 { sculpt.placement }) { sculpt.placement = $0 }
          button("Clear Strokes") { sculpt.clearPencil() }
        }
      }

      if sculpt.tool == .shape
      {
        PropertiesPanel("Shapes")
        {
          choice("Shape",
                 SculptShape.allCases,
                 fallback: Sculpt.Defaults.shape,
                 { sculpt.shape }) { sculpt.shape = $0 }
          choice("Combine",
                 SculptCombine.allCases,
                 fallback: Sculpt.Defaults.combine,
                 { sculpt.combine }) { sculpt.combine = $0 }
          button("Add at Brush", accent: true) { sculpt.insertShape() }
        }
      }

      PropertiesPanel("Mask", expanded: false)
      {
        check("Overlay",
              "Show Mask",
              sculpt.$showsMask,
              fallback: Sculpt.Defaults.showsMask)
        button("Invert Mask") { sculpt.invertMask() }
        button("Clear Mask") { sculpt.clearMask() }
      }
    }

    /// The paint laid on the surface, and the reference it can be projected from.
    @ViewBuilder
    private var paint: some View
    {
      let sculpt = sculpt
      PropertiesPanel("Paint")
      {
        swatch("Color",
               color({ sculpt.paint }) { sculpt.paint = $0 },
               fallback: Sculpt.Defaults.paint)
        slider("Gloss",
               sculpt.$gloss,
               0 ... 1,
               0.01,
               fallback: Sculpt.Defaults.gloss)
        Properties.row("Swatches")
        {
          ControlWidthReader
          { room in
            let side = Double(room - 3 * (Self.swatches.count - 1)) / Double(Self.swatches.count)
            HStack(spacing: 3)
            {
              ForEach(Array(Self.swatches.indices), id: \.self)
              { i in
                let c = Self.swatches[i]
                RoundedRectangle(cornerRadius: 3)
                  .fill(Color(srgbRed: c.x,
                              green: c.y,
                              blue: c.z))
                  .frame(width: side, height: Double(Properties.rowHeight))
                  .onTapGesture { sculpt.paint = c }
              }
            }
          }
        }

        choice("Fill",
               SculptFill.allCases,
               fallback: Sculpt.Defaults.fill,
               { sculpt.fill }) { sculpt.fill = $0 }
        button("Fill Surface") { sculpt.fillPaint() }
      }

      PropertiesPanel("Reference")
      {
        Properties.row("Image") { Readout(sculpt.reference?.url.lastPathComponent ?? "None") }
        button("Load Image…") { sculpt.chooseReference() }
        check("Overlay",
              "Show Over Sculpt",
              sculpt.$showsReference,
              fallback: Sculpt.Defaults.showsReference)
        slider("Opacity",
               sculpt.$referenceOpacity,
               0 ... 1,
               0.01,
               fallback: Sculpt.Defaults.referenceOpacity)
        button("Project Paint From View", accent: true) { sculpt.projectReferenceFromView() }
        button("Remove Image") { sculpt.clearReference() }
      }
    }

    /// How fine the clay is.
    private var remesh: some View
    {
      let sculpt = sculpt
      return PropertiesPanel("Remesh", expanded: false)
      {
        let range = sculpt.voxelRange
        slider("Voxel Size",
               sculpt.$remeshVoxel,
               range,
               (range.upperBound - range.lowerBound) / 1000,
               fallback: Double(Sculpt.Defaults.detail.voxel * sculpt.unit))
        { Sculpt.format(voxel: $0) }
        button(sculpt.isRemeshing ? "Remeshing..." : "Remesh", accent: true) { sculpt.remeshAtPanelSize() }
        button("Add Detail") { sculpt.addDetail() }
        button("Reduce Detail") { sculpt.reduceDetail() }
        choice("Detail Level",
               SculptDetail.allCases,
               fallback: Sculpt.Defaults.detail,
               { sculpt.detail }) { sculpt.setDetail($0) }
      }
    }

    /// The sculpt itself, and where it lives in the scene.
    @ViewBuilder
    private func sculptTab(_ sculpt: Sculpt) -> some View
    {
      PropertiesPanel("Surface")
      {
        Properties.row("Clay") { Readout("\(sculpt.surfaceFaces.formatted()) faces") }
        button("Smooth All") { sculpt.smoothAll() }
      }

      PropertiesPanel("Scene")
      {
        Properties.row("Prim") { Readout(sculpt.primPath ?? "None") }
        button("Write to Scene Now", accent: true) { sculpt.writeNow() }
      }
    }

    /// How the viewport draws it.
    @ViewBuilder
    private var look: some View
    {
      let sculpt = sculpt
      PropertiesPanel("Look")
      {
        choice("Shading",
               SculptShading.allCases,
               fallback: Sculpt.Defaults.shading,
               { sculpt.shading }) { sculpt.shading = $0 }
        slider("Lighting",
               sculpt.$lighting,
               0 ... 1,
               0.01,
               fallback: Sculpt.Defaults.lighting)
        slider("Light Angle",
               sculpt.$lightAngle,
               -180 ... 180,
               1,
               fallback: Sculpt.Defaults.lightAngle) { "\(Int($0))°" }
        slider("Light Height",
               sculpt.$lightHeight,
               -10 ... 90,
               1,
               fallback: Sculpt.Defaults.lightHeight) { "\(Int($0))°" }
        slider("Warmth",
               sculpt.$warmth,
               0 ... 1,
               0.01,
               fallback: Sculpt.Defaults.warmth)
        slider("Ambient",
               sculpt.$ambient,
               0 ... 1,
               0.01,
               fallback: Sculpt.Defaults.ambient)
        slider("Rim",
               sculpt.$rim,
               0 ... 2,
               0.01,
               fallback: Sculpt.Defaults.rim)
        slider("Cavity",
               sculpt.$cavity,
               0 ... 1,
               0.01,
               fallback: Sculpt.Defaults.cavity)
        swatch("Clay",
               color({ sculpt.clayColor }) { sculpt.clayColor = $0 },
               fallback: Sculpt.Defaults.clayColor)
      }

      PropertiesPanel("Background")
      {
        check("Backdrop",
              "Painted Backdrop",
              sculpt.$showsBackdrop,
              fallback: Sculpt.Defaults.showsBackdrop)
        if sculpt.showsBackdrop
        {
          swatch("Top",
                 color({ sculpt.backgroundTop }) { sculpt.backgroundTop = $0 },
                 fallback: Sculpt.Defaults.backgroundTop)
          swatch("Bottom",
                 color({ sculpt.backgroundBottom }) { sculpt.backgroundBottom = $0 },
                 fallback: Sculpt.Defaults.backgroundBottom)
          slider("Brushwork",
                 sculpt.$backdropBrushwork,
                 0 ... 1,
                 0.01,
                 fallback: Sculpt.Defaults.backdropBrushwork)
          slider("Stroke Scale",
                 sculpt.$backdropScale,
                 0.25 ... 4,
                 0.05,
                 fallback: Sculpt.Defaults.backdropScale)
        }
        else
        {
          swatch("Color",
                 color({ sculpt.backgroundColor }) { sculpt.backgroundColor = $0 },
                 fallback: Sculpt.Defaults.backgroundColor)
        }
      }

      PropertiesPanel("Painterly")
      {
        slider("Stroke Size",
               sculpt.$strokeSize,
               2 ... 40,
               0.5,
               fallback: Sculpt.Defaults.strokeSize) { "\(Int($0)) pt" }
        slider("Stroke Length",
               sculpt.$strokeLength,
               1 ... 6,
               0.1,
               fallback: Sculpt.Defaults.strokeLength)
        slider("Density",
               sculpt.$strokeDensity,
               0 ... 1,
               0.01,
               fallback: Sculpt.Defaults.strokeDensity)
        slider("Abstraction",
               sculpt.$abstraction,
               1 ... 12,
               0.5,
               fallback: Sculpt.Defaults.abstraction)
        slider("Value Bands",
               sculpt.$bands,
               1 ... 10,
               1,
               fallback: Sculpt.Defaults.bands) { "\(Int($0))" }
        slider("Canvas",
               sculpt.$canvasGrain,
               0 ... 1,
               0.01,
               fallback: Sculpt.Defaults.canvasGrain)
        slider("Lost Edges",
               sculpt.$lostEdges,
               0 ... 1,
               0.01,
               fallback: Sculpt.Defaults.lostEdges)
        check("Splats",
              "Write to USD",
              sculpt.$writesSplats,
              fallback: Sculpt.Defaults.writesSplats)
      }
    }
  }
}

extension Kraken.Sculpt
{
  /// How much surface the sculpt has and the ways to change it, the same in the header, the menus and on touch.
  var remeshEntries: [Kraken.MenuEntry]
  {
    typealias Entry = Kraken.MenuEntry
    let voxel = Self.format(voxel: Double(volume.voxel))
    var entries = [
      Entry.header("\(detailName) Detail, voxel \(voxel), \(surfaceFaces.formatted()) faces"),
      Entry("Add Detail", "r", [.control]) { self.addDetail() },
      Entry("Reduce Detail", "r", [.control, .shift]) { self.reduceDetail() },
      Entry.separator,
    ]

    for level in Kraken.SculptDetail.allCases
    {
      var item = Entry("Remesh at \(level.rawValue)") { self.setDetail(level) }
      item.checked = detailName == level.rawValue
      entries.append(item)
    }

    return entries
  }
}
