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

import HydraKit
import SwiftCrossUI
#if os(macOS)
  import AppKit
  import AppKitBackend
#elseif canImport(UIKit)
  import UIKit
#endif

extension Kraken
{
  /// The properties editor, with a dark theme and widget metrics.
  enum Properties
  {
    static let region = Color(srgbWhite: 0.188)
    static let tabs = Color(srgbWhite: 0.137)
    static let tabButtonWhite = 0.169
    static let tabActiveWhite = 0.259
    static let tabButton = Color(srgbWhite: tabButtonWhite)
    static let tabActive = Color(srgbWhite: tabActiveWhite)
    static let panelWhite = 0.24
    static let subpanelWhite = 0.215
    static let panel = Color(srgbWhite: panelWhite)
    static let subpanel = Color(srgbWhite: subpanelWhite)
    static let field = Color(srgbWhite: 0.349)
    static let fieldHover = Color(srgbWhite: 0.41)
    static let menuWhite = 0.169
    static let menuHoverWhite = 0.22
    static let menu = Color(srgbWhite: menuWhite)
    static let popup = Color(srgbWhite: 0.11)
    static let menuHover = Color(srgbWhite: menuHoverWhite)
    static let accent = Color(srgbRed: 0.278, green: 0.447, blue: 0.702)
    static let text = Color(srgbWhite: 0.894)
    static let label = Color(srgbWhite: 0.79)
    /// The width a panel opens at.
    static let width = 340
    /// The panel's minimum width. In a narrower sidebar it is cut off.
    static let narrowest = 220
    static let labelWidth = 110
    /// The column at the end of every row for the key decorator that animates its control. A row without one keeps
    /// the column empty, so every control ends at the same edge.
    static let decoratorWidth = 14
    /// The panel's current width, set from the sidebar.
    @MainActor static var panelWidth = width
    /// Controls take whatever width is left after the label column, the decorator column, spacing and panel padding.
    @MainActor static var controlWidth: Int
    {
      controlWidth(in: panelWidth)
    }

    /// The label width in a panel `width` wide. Labels give up room in a narrow panel so the controls stay usable.
    static func labelWidth(in width: Int) -> Int
    {
      min(max((width - 54) * 2 / 5, 60), labelWidth)
    }

    /// The control width in a panel `width` wide.
    static func controlWidth(in width: Int) -> Int
    {
      width - labelWidth(in: width) - 54
    }

    /// Rows and text grow under a finger, and the same panels serve both.
    static let rowHeight = Lib.FormFactor.isTouch ? 28 : 20
    static let font = Font.system(size: Lib.FormFactor.isTouch ? 13 : 11)

    /// A right aligned label in the label column, beside its control.
    @MainActor
    static func row(_ label: String,
                    @ViewBuilder _ control: () -> some View) -> some View
    {
      PropertyRow<_, EmptyView>(label: label,
                                control: control(),
                                decorator: nil)
    }

    /// A right aligned label in the label column, beside its control and the decorator that animates it.
    @MainActor
    static func row(_ label: String,
                    decorated decorator: (some View)?,
                    @ViewBuilder _ control: () -> some View) -> some View
    {
      PropertyRow(label: label,
                  control: control(),
                  decorator: decorator)
    }

    /// A checkbox at the start of the control column. Its right-click menu copies and pastes its state, and resets
    /// it to `fallback` when the setting has a default.
    @MainActor
    static func check(_ label: String,
                      _ isOn: Binding<Bool>,
                      help: PropertyHelp? = nil,
                      mark: LiveKeyMark? = nil,
                      fallback: Bool? = nil) -> some View
    {
      row("", decorated: mark)
      {
        checkbox(label,
                 isOn,
                 help: help,
                 fallback: fallback)
      }
    }

    /// The key mark of a property of the prim an inspector shows.
    @MainActor
    static func mark(_ name: String,
                     _ inspector: Inspector) -> LiveKeyMark?
    {
      guard let path = inspector.path else { return nil }

      let target = KeyTarget(path: path, name: name)
      return LiveKeyMark(read: { inspector.keyState(target) })
      {
        inspector.layout?.keyframes.toggle(target, keyed: inspector.keyState(target) == .keyed)
      }
    }

    /// A checkbox with its tooltip and right-click menu, for a row that has a label of its own.
    @MainActor
    static func checkbox(_ label: String,
                         _ isOn: Binding<Bool>,
                         help: PropertyHelp? = nil,
                         fallback: Bool? = nil) -> some View
    {
      Checkbox(label: label, isOn: isOn)
        .propertyHelp(help ?? PropertyHelp(name: label))
        {
          PropertyDocs.toggle($0,
                              help: help ?? PropertyHelp(name: label),
                              isOn: isOn,
                              fallback: fallback)
        }
    }

    /// A labeled slider row, with `format` writing its value.
    @MainActor
    static func slider(_ label: String,
                       _ binding: Binding<Double>,
                       in range: ClosedRange<Double>,
                       step: Double,
                       ended: (() -> Void)? = nil,
                       fallback: Double? = nil,
                       _ format: @escaping (Double) -> String) -> some View
    {
      row(label)
      {
        SliderField(value: binding,
                    range: range,
                    step: step,
                    ended: ended,
                    fallback: fallback,
                    format: format)
      }
    }

    /// A slider row for a value of the world, with the key decorator that animates it.
    @MainActor
    static func slider(_ world: WorldState,
                       _ property: WorldState.Property,
                       in range: ClosedRange<Double>,
                       step: Double,
                       _ format: @escaping (Double) -> String) -> some View
    {
      let target = world.target(property)
      let state = world.keyState(property)

      return row(property.title,
                 decorated: KeyDecorator(state: state)
                 {
                   world.layout?.keyframes.toggle(target,
                                                  keyed: state == .keyed)
                 })
      {
        SliderField(value: world.binding(property),
                    range: range,
                    step: step,
                    live: state != .none,
                    key: target,
                    fallback: world.fallback(property),
                    format: format)
      }
    }

    /// A slider row for a render setting the stage keeps under `key`, with the key decorator that animates it.
    @MainActor
    static func slider(_ label: String,
                       _ binding: Binding<Double>,
                       in range: ClosedRange<Double>,
                       step: Double,
                       keyed key: String,
                       world: WorldState?,
                       fallback: Double? = nil,
                       _ format: @escaping (Double) -> String) -> some View
    {
      let target = world?.target(key)
      let state = world?.keyState(key) ?? .none
      let decorator = world.flatMap
      { world in
        target.map
        { target in KeyDecorator(state: state)
        {
          world.layout?.keyframes.toggle(target,
                                         keyed: state == .keyed)
        }
        }
      }

      return row(label, decorated: decorator)
      {
        SliderField(value: binding,
                    range: range,
                    step: step,
                    live: state != .none,
                    key: target,
                    fallback: fallback,
                    format: format)
      }
    }

    /// A dim note under the controls, lined up with the control column.
    @MainActor
    static func note(_ text: String) -> some View
    {
      row("")
      {
        Label(text)
          .font(.system(size: 10))
          .foregroundColor(Color(srgbWhite: 0.55))
      }
    }
  }

  /// One row of a properties panel: a right aligned label, its control, and a column for the key decorator.
  ///
  /// The label column narrows by each panel's inset, so the controls of every panel, nested or not, start at the
  /// same edge. Each control fills the control column, which ends before the decorator column, so they also end at
  /// the same edge whether or not the row can be keyed.
  @MainActor
  struct PropertyRow<Control: View, Decorator: View>: View
  {
    let label: String
    let control: Control
    let decorator: Decorator?

    @Environment(\.labelWidth) private var ownLabelWidth

    var body: some View
    {
      Strip(spacing: 8, fill: 1)
      {
        Label(label)
          .font(Properties.font)
          .foregroundColor(Properties.label)
          .frame(width: Double(ownLabelWidth ?? Properties.labelWidth), alignment: .trailing)
        control.environment(\.propertyLabel, label)
        if let decorator
        {
          decorator.frame(width: Double(Properties.decoratorWidth))
        }
        else
        {
          Spacer().frame(width: Double(Properties.decoratorWidth))
        }
      }
    }
  }

  /// Builds a control from the width of the control column it is in, which follows the sidebar's own width.
  @MainActor
  struct ControlWidthReader<Content: View>: View
  {
    let content: @MainActor (Int) -> Content
    @Environment(\.controlWidth) private var ownControlWidth

    init(@ViewBuilder content: @escaping @MainActor (Int) -> Content)
    {
      self.content = content
    }

    var body: some View
    {
      content(ownControlWidth ?? Properties.controlWidth)
    }
  }

  /// A collapsible panel. Its header can carry the toggle that enables it.
  @MainActor
  struct PropertiesPanel<Content: View>: View
  {
    let title: String
    let toggle: Binding<Bool>?
    /// What the header's toggle resets to.
    let fallback: Bool?
    let nested: Bool
    let content: Content

    @State private var expanded: Bool
    @Environment(\.controlWidth) private var ownControlWidth
    @Environment(\.labelWidth) private var ownLabelWidth

    /// How far a panel insets its rows on each side.
    static var inset: Int
    {
      6
    }

    init(_ title: String,
         expanded: Bool = true,
         toggle: Binding<Bool>? = nil,
         fallback: Bool? = nil,
         nested: Bool = false,
         @ViewBuilder content: () -> Content)
    {
      self.title = title
      self.toggle = toggle
      self.fallback = fallback
      self.nested = nested
      self.content = content()
      _expanded = State(wrappedValue: expanded)
    }

    var body: some View
    {
      VStack(alignment: .leading, spacing: 0)
      {
        Strip(spacing: 6, fill: 2)
        {
          DisclosureChevron(expanded: expanded)
            .stroke(Properties.label, style: StrokeStyle(width: 1.3))
            .frame(width: 8, height: 8)
            .frame(width: 12, height: 22)
            .onTapGesture { expanded.toggle() }
          if let toggle
          {
            CheckboxBox(isOn: toggle)
              .propertyHelp(PropertyHelp(name: title))
              {
                PropertyDocs.toggle($0,
                                    help: PropertyHelp(name: title),
                                    isOn: toggle,
                                    fallback: fallback)
              }
          }

          Label(title)
            .font(.system(size: 11, weight: nested ? .regular : .medium))
            .foregroundColor(Properties.text)
            .frame(minWidth: 0.0, maxWidth: .infinity, alignment: .leading)
            .frame(height: 22)
            .onTapGesture { expanded.toggle() }
        }
        .padding(.horizontal, 6)

        if expanded
        {
          // The rows inside lose the panel's inset from their label and control columns, so the controls of every
          // panel line up at the same edge however deeply it is nested.
          VStack(alignment: .leading, spacing: 4)
          {
            content
          }
          .environment(\.labelWidth, (ownLabelWidth ?? Properties.labelWidth) - Self.inset)
          .environment(\.controlWidth, (ownControlWidth ?? Properties.controlWidth) - Self.inset)
          .padding(.horizontal, Self.inset)
          .padding(.bottom, 8)
        }
      }
      .background(RoundedFill(white: nested ? Properties.subpanelWhite : Properties.panelWhite))
    }
  }

  /// A rounded fill drawn at its current size, so it keeps up while a border is dragged.
  struct RoundedFill: View
  {
    let white: Double
    var radius = 4.0

    var body: some View
    {
      NativeView(make: { RoundedFillView() },
                 update: { [white, radius] view in
                   view.white = white
                   view.radius = radius
                   #if os(macOS)
                     view.needsDisplay = true
                   #else
                     view.setNeedsDisplay()
                   #endif
                 },
                 size: { ViewSize($0.width ?? 0, $0.height ?? 0) })
    }
  }

  final class RoundedFillView: PlatformView
  {
    var white = 0.0
    var radius = 4.0

    init()
    {
      super.init(frame: .zero)
      #if os(macOS)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
      #else
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
        isUserInteractionEnabled = false
      #endif
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder)
    {
      fatalError("init(coder:) is not supported")
    }

    #if os(macOS)
      override func hitTest(_: NSPoint) -> NSView?
      {
        nil
      }

      /// the layer rounds and fills itself, so a new size never draws anything again
      override var wantsUpdateLayer: Bool
      {
        true
      }

      override func updateLayer()
      {
        layer?.backgroundColor = NSColor(white: white, alpha: 1).cgColor
        layer?.cornerRadius = radius
      }
    #else
      override func draw(_: CGRect)
      {
        UIColor(white: white, alpha: 1).setFill()
        UIBezierPath(roundedRect: bounds, cornerRadius: radius).fill()
      }
    #endif
  }
}

extension EnvironmentValues
{
  /// The control width for a panel that sizes itself, like the animation tab. Unset in the sidebar.
  @Entry var controlWidth: Int? = nil
  /// The label column's width for the rows of a nested panel, which narrows by each panel's inset. Unset at the top.
  @Entry var labelWidth: Int? = nil
  /// The label of the row a control is in, which names the control in its right-click menu.
  @Entry var propertyLabel: String = ""
}

extension View
{
  /// Sizes the label and control columns of every row inside for a panel `width` wide.
  @MainActor
  func propertyColumns(in width: Int) -> some View
  {
    environment(\.labelWidth, Kraken.Properties.labelWidth(in: width))
      .environment(\.controlWidth, Kraken.Properties.controlWidth(in: width))
  }
}
