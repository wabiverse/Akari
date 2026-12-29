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
import SwiftCrossUI
#if os(macOS)
  import AppKit
  import AppKitBackend
#endif

extension Kraken
{
  #if os(macOS)
    struct NativePassepartout: NSViewRepresentable
    {
      let aspect: () -> Double
      let cameraView: Akari.CameraView?

      func makeNSView(context _: Context) -> PassepartoutView
      {
        PassepartoutView()
      }

      func updateNSView(_ view: PassepartoutView,
                        context _: Context)
      {
        view.aspect = aspect()
        view.cameraView = cameraView
        cameraView?.onTitles = { [weak view] in view?.needsDisplay = true }
        view.needsDisplay = true
      }

      func sizeThatFits(_ proposal: ProposedViewSize,
                        nsView _: PassepartoutView,
                        context _: Context) -> ViewSize
      {
        ViewSize(proposal.width ?? 0, proposal.height ?? 0)
      }
    }

    /// The camera's frame with its titles, drawn over the viewport. Clicks pass through to the viewport.
    final class PassepartoutView: NSView
    {
      var aspect = 16.0 / 9.0
      weak var cameraView: Akari.CameraView?

      override func hitTest(_: NSPoint) -> NSView?
      {
        nil
      }

      override func draw(_: NSRect)
      {
        guard bounds.width > 0, bounds.height > 0 else { return }
        let height = bounds.height * Akari.CameraView.frameHeight(viewAspect: bounds.width / bounds.height,
                                                                  aspect: aspect)
        let width = height * aspect
        let frame = NSRect(x: (bounds.width - width) / 2,
                           y: (bounds.height - height) / 2,
                           width: width,
                           height: height)

        let outside = NSBezierPath(rect: bounds)
        outside.append(NSBezierPath(rect: frame))
        outside.windingRule = .evenOdd
        NSColor(white: 0, alpha: 0.5).setFill()
        outside.fill()

        let border = NSBezierPath(rect: frame.insetBy(dx: -0.5, dy: -0.5))
        border.lineWidth = 1
        NSColor(white: 0, alpha: 1).setStroke()
        border.stroke()

        // drawn last, so a card covers the dimmed surroundings along with the frame
        if let titles = cameraView?.titles, let context = NSGraphicsContext.current?.cgContext
        {
          Akari.Title.draw(titles,
                           in: context,
                           frame: frame,
                           surroundings: bounds)
        }
      }
    }

    struct NativeNumberField: View
    {
      let value: Binding<Double>
      let range: ClosedRange<Double>
      let step: Double
      let format: (Double) -> String
      let label: String
      let width: Int
      let live: Bool
      var key: KeyTarget?
      var help: PropertyHelp?
      var fallback: Double?

      var body: some View
      {
        NativeView(make: { NumberView() },
                   update: { view in
                     view.read = live ? { value.wrappedValue } : nil
                     view.value = value.wrappedValue
                     view.range = range
                     view.step = step
                     view.format = format
                     view.label = label
                     view.onChange = { value.wrappedValue = $0 }
                     view.keyTarget = key
                     view.help = help
                     view.fallback = fallback
                     view.needsDisplay = true
                   },
                   size: { _ in ViewSize(Double(width), Double(Properties.rowHeight)) })
      }
    }

    /// Drags scrub a step every few points, shift drags finely, and a click swaps in a text field.
    final class NumberView: NSView, NSTextFieldDelegate
    {
      var value = 0.0
      var range = -1e9 ... 1e9
      var step = 1.0
      var format: (Double) -> String = { "\($0)" }
      var label = ""
      var onChange: (Double) -> Void = { _ in }
      /// The property to key when i is pressed over this field.
      var keyTarget: KeyTarget?
      /// For a setting that isn't on the stage, these are what its tooltip says and the value that its menu's reset
      /// goes back to.
      var help: PropertyHelp?
      var fallback: Double?
      var read: (() -> Double)?
      {
        didSet { ticker.run(read != nil && window != nil) { [weak self] in self?.poll() } }
      }

      private let ticker = Ticker()
      private var hovered = false
      private var drag: (x: CGFloat, value: Double, moved: Bool)?
      private var editor: NSTextField?
      private var cancelled = false
      private var trackingArea: NSTrackingArea?

      private static let field = NSColor(white: 0.33, alpha: 1)
      private static let fieldHover = NSColor(white: 0.4, alpha: 1)
      private static let editing = NSColor(white: 0.157, alpha: 1)
      private static let text: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 11),
        .foregroundColor: NSColor(white: 0.9, alpha: 1),
      ]
      private static let arrow: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 13),
        .foregroundColor: NSColor(white: 0.9, alpha: 1),
      ]

      override var isFlipped: Bool
      {
        true
      }

      override func acceptsFirstMouse(for _: NSEvent?) -> Bool
      {
        true
      }

      override func viewDidMoveToWindow()
      {
        super.viewDidMoveToWindow()
        ticker.run(read != nil && window != nil) { [weak self] in self?.poll() }
      }

      private func poll()
      {
        guard let read, editor == nil, drag == nil else { return }
        let now = read()
        guard now != value else { return }
        value = now
        needsDisplay = true
      }

      override func updateTrackingAreas()
      {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: bounds,
                                  options: [
                                    .mouseEnteredAndExited,
                                    .activeInKeyWindow,
                                  ],
                                  owner: self,
                                  userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
      }

      override func mouseEntered(with _: NSEvent)
      {
        hovered = true
        if let keyTarget { Keyframes.hovered = keyTarget }
        PropertyDocs.entered(self, PropertyDocs.number(self,
                                                       key: keyTarget,
                                                       help: help,
                                                       range: range,
                                                       fallback: fallback,
                                                       read: { [weak self] in self?.value ?? 0 },
                                                       write: { [weak self] in self?.set($0) }))
        needsDisplay = true
      }

      override func mouseExited(with _: NSEvent)
      {
        hovered = false
        if keyTarget != nil, Keyframes.hovered == keyTarget { Keyframes.hovered = nil }
        PropertyDocs.exited(self)
        needsDisplay = true
      }

      override func mouseDown(with event: NSEvent)
      {
        PropertyTooltip.shared.cancel(for: self)
        guard editor == nil else { return }
        let x = convert(event.locationInWindow, from: nil).x
        let arrow = CGFloat(SliderMetrics.arrow)
        if x < arrow || x > bounds.width - arrow
        {
          drag = nil
          set(value + (x < arrow ? -step : step))
          return
        }

        drag = (x, value, false)
      }

      override func mouseDragged(with event: NSEvent)
      {
        guard var drag else { return }
        let dx = convert(event.locationInWindow, from: nil).x - drag.x
        guard drag.moved || abs(dx) > 3 else { return }
        drag.moved = true
        self.drag = drag
        // A number field that is being dragged shows that its value slides sideways.
        Kraken.Cursors.slide.set()
        let fine = event.modifierFlags.contains(.shift) ? 0.1 : 1
        set(drag.value + (Double(dx) / 4).rounded(.towardZero) * step * fine)
      }

      override func mouseUp(with _: NSEvent)
      {
        if let drag, !drag.moved { beginEditing() }
        if drag?.moved == true { NSCursor.arrow.set() }
        drag = nil
        needsDisplay = true
      }

      private func beginEditing()
      {
        let field = NSTextField(frame: NSRect(x: 6,
                                              y: (bounds.height - 15) / 2,
                                              width: bounds.width - 12,
                                              height: 15))
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = NSFont.systemFont(ofSize: 11)
        field.textColor = NSColor(white: 0.9, alpha: 1)
        field.stringValue = step >= 1
          && value == value.rounded() ? "\(Int(value))" : String(format: "%g", value)
        field.delegate = self
        addSubview(field)
        editor = field
        cancelled = false
        needsDisplay = true
        window?.makeFirstResponder(field)
        field.currentEditor()?.selectAll(nil)
      }

      func controlTextDidEndEditing(_: Notification)
      {
        guard let editor else { return }
        self.editor = nil
        editor.delegate = nil
        editor.removeFromSuperview()
        if !cancelled, let typed = NumberField.parse(editor.stringValue, in: range) { set(typed) }
        needsDisplay = true
      }

      func control(_: NSControl,
                   textView _: NSTextView,
                   doCommandBy selector: Selector) -> Bool
      {
        guard selector == #selector(NSResponder.cancelOperation(_:)) else { return false }
        cancelled = true
        window?.makeFirstResponder(nil)
        return true
      }

      private func set(_ v: Double)
      {
        let clamped = min(max(v, range.lowerBound), range.upperBound)
        guard clamped != value else { return }
        value = clamped
        needsDisplay = true
        onChange(clamped)
      }

      override func draw(_: NSRect)
      {
        let shape = NSBezierPath(roundedRect: bounds,
                                 xRadius: 4,
                                 yRadius: 4)
        (editor != nil ? Self.editing : hovered ? Self.fieldHover : Self.field).setFill()
        shape.fill()
        guard editor == nil else { return }

        let text = format(value) as NSString
        let size = text.size(withAttributes: Self.text)
        if label.isEmpty
        {
          text.draw(at: NSPoint(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2),
                    withAttributes: Self.text)
        }
        else
        {
          let inset = CGFloat(SliderMetrics.arrow)
          (label as NSString).draw(at: NSPoint(x: inset, y: (bounds.height - size.height) / 2),
                                   withAttributes: Self.text)
          text.draw(at: NSPoint(x: bounds.width - inset - size.width, y: (bounds.height - size.height) / 2),
                    withAttributes: Self.text)
        }

        guard hovered, drag?.moved != true else { return }
        let arrow = CGFloat(SliderMetrics.arrow)
        for (glyph, x) in [
          ("‹", CGFloat(0)),
          ("›", bounds.width - arrow),
        ]
        {
          let g = glyph as NSString
          let s = g.size(withAttributes: Self.arrow)
          g.draw(at: NSPoint(x: x + (arrow - s.width) / 2, y: (bounds.height - s.height) / 2),
                 withAttributes: Self.arrow)
        }
      }
    }

    struct NativeTextField: View
    {
      let text: Binding<String>
      let width: Double
      /// Called with the text when editing ends.
      var onCommit: ((String) -> Void)?
      /// Whether it is a search box, which shows the magnifier and the Search placeholder.
      var searching = false
      /// The text its right-click menu resets to, for a setting that has a default.
      var fallback: String?
      @Environment(\.propertyLabel) private var rowLabel

      init(text: Binding<String>,
           width: Double,
           onCommit: ((String) -> Void)? = nil,
           searching: Bool = false,
           fallback: String? = nil)
      {
        self.text = text
        self.width = width
        self.onCommit = onCommit
        self.searching = searching
        self.fallback = fallback
      }

      var body: some View
      {
        NativeView(make: { TextBoxView() },
                   update: { view in
                     view.searching = searching
                     view.onChange = { text.wrappedValue = $0 }
                     view.onCommit = onCommit
                     view.fallback = fallback
                     view.help = PropertyHelp(row: rowLabel)
                     if view.field.currentEditor() == nil, view.field.stringValue != text.wrappedValue
                     {
                       view.field.stringValue = text.wrappedValue
                     }
                   },
                   size: { _ in ViewSize(width, Double(Properties.rowHeight)) })
      }
    }

    /// A dark, borderless text field in a rounded box. As a search box, it shows a magnifier at its left and the word
    /// Search while it is empty.
    final class TextBoxView: NSView, NSTextFieldDelegate
    {
      let field = NSTextField()
      var onChange: (String) -> Void = { _ in }
      var onCommit: ((String) -> Void)?
      /// Take return and esc for themselves when they are set, instead of ending the editing.
      var onReturn: (() -> Void)?
      var onCancel: (() -> Void)?
      /// Whether the text was typed in since this was last cleared.
      var isEdited = false
      /// The room kept free at the right, for buttons that sit in the box.
      var trailing: CGFloat = 0
      {
        didSet { if trailing != oldValue { needsLayout = true } }
      }

      var searching = false
      {
        didSet
        {
          guard searching != oldValue else { return }

          field.placeholderAttributedString = searching ? SearchField.placeholder(field.font) : nil
          needsLayout = true
          needsDisplay = true
        }
      }

      /// The name and default its menu shows, for a setting that has a default.
      var help: PropertyHelp?
      var fallback: String?

      override func updateTrackingAreas()
      {
        super.updateTrackingAreas()
        for area in trackingAreas where area.owner === self
        {
          removeTrackingArea(area)
        }
        addTrackingArea(NSTrackingArea(rect: bounds,
                                       options: [
                                         .mouseEnteredAndExited,
                                         .activeInKeyWindow,
                                       ],
                                       owner: self,
                                       userInfo: nil))
      }

      override func mouseEntered(with _: NSEvent)
      {
        guard let fallback else { return }

        PropertyDocs.entered(self, PropertyFocus(owner: ObjectIdentifier(self),
                                                 key: nil,
                                                 help: help,
                                                 copy: { [weak self] in self?.field.stringValue ?? "" },
                                                 paste:
                                                 { [weak self] text in
                                                   self?.set(text)
                                                   return true
                                                 },
                                                 reset: { [weak self] in self?.set(fallback) }))
      }

      override func mouseExited(with _: NSEvent)
      {
        PropertyDocs.exited(self)
      }

      /// Sets the text the way typing it and pressing return does.
      private func set(_ text: String)
      {
        field.stringValue = text
        onChange(text)
        onCommit?(text)
      }

      override var isFlipped: Bool
      {
        true
      }

      init()
      {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 4
        layer?.backgroundColor = NSColor(white: 0.157, alpha: 1).cgColor
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = NSFont.systemFont(ofSize: 11)
        field.textColor = NSColor(white: 0.9, alpha: 1)
        field.lineBreakMode = .byTruncatingHead
        field.cell?.usesSingleLineMode = true
        field.delegate = self
        addSubview(field)
      }

      @available(*, unavailable)
      required init?(coder _: NSCoder)
      {
        fatalError()
      }

      override func layout()
      {
        super.layout()
        let inset = searching ? SearchField.inset : 6
        field.frame = NSRect(x: inset,
                             y: (bounds.height - 15) / 2,
                             width: bounds.width - inset - 6 - trailing,
                             height: 15)
      }

      override func draw(_ dirty: NSRect)
      {
        super.draw(dirty)
        if searching { SearchField.drawMagnifier(in: bounds) }
      }

      func controlTextDidChange(_: Notification)
      {
        isEdited = true
        onChange(field.stringValue)
      }

      func controlTextDidEndEditing(_: Notification)
      {
        onCommit?(field.stringValue)
      }

      func control(_: NSControl,
                   textView _: NSTextView,
                   doCommandBy command: Selector) -> Bool
      {
        switch command
        {
          case #selector(NSResponder.insertNewline) where onReturn != nil: onReturn?()
          case #selector(NSResponder.cancelOperation) where onCancel != nil: onCancel?()
          default: return false
        }
        return true
      }
    }

    struct NativeColorWell: View
    {
      let color: Binding<SIMD3<Float>>
      let width: Double
      var live = false
      var key: KeyTarget?
      var help: PropertyHelp?
      var fallback: SIMD3<Float>?

      var body: some View
      {
        NativeView(make: { SwatchView() },
                   update: { view in
                     view.onChange = { color.wrappedValue = $0 }
                     view.keyTarget = key
                     view.help = help
                     view.fallback = fallback
                     view.show(color.wrappedValue)
                     view.read = live ? { color.wrappedValue } : nil
                   },
                   size: { _ in ViewSize(width, Double(Properties.rowHeight)) })
      }
    }

    final class SwatchView: NSView
    {
      let well = NSColorWell(style: .minimal)
      var onChange: (SIMD3<Float>) -> Void = { _ in }
      /// The property to key when i is pressed over this field.
      var keyTarget: KeyTarget?
      /// What its tooltip says, and the color its menu's reset goes back to.
      var help: PropertyHelp?
      var fallback: SIMD3<Float>?
      /// Reads the color of the frame that shows, for one that is animated.
      var read: (() -> SIMD3<Float>)?
      {
        didSet { follow() }
      }

      private let ticker = Ticker()

      override func viewDidMoveToWindow()
      {
        super.viewDidMoveToWindow()
        follow()
      }

      private func follow()
      {
        ticker.run(read != nil && window != nil)
        { [weak self] in
          guard let self, !well.isActive, let read else { return }

          show(read())
        }
      }

      func show(_ color: SIMD3<Float>)
      {
        let shown = NSColor(srgbRed: CGFloat(color.x),
                            green: CGFloat(color.y),
                            blue: CGFloat(color.z),
                            alpha: 1)
        if well.color != shown { well.color = shown }
      }

      override func updateTrackingAreas()
      {
        super.updateTrackingAreas()
        for area in trackingAreas where area.owner === self
        {
          removeTrackingArea(area)
        }
        addTrackingArea(NSTrackingArea(rect: bounds,
                                       options: [
                                         .mouseEnteredAndExited,
                                         .activeInKeyWindow,
                                       ],
                                       owner: self,
                                       userInfo: nil))
      }

      override func mouseEntered(with _: NSEvent)
      {
        if let keyTarget { Keyframes.hovered = keyTarget }

        var reset: (@MainActor () -> Void)?
        if let fallback { reset = { [weak self] in self?.set(fallback) } }

        PropertyDocs.entered(self, PropertyFocus(owner: ObjectIdentifier(self),
                                                 key: keyTarget,
                                                 help: help,
                                                 copy: { [weak self] in self?.copied() ?? "" },
                                                 paste: { [weak self] in self?.paste($0) ?? false },
                                                 reset: reset))
      }

      override func mouseExited(with _: NSEvent)
      {
        if keyTarget != nil, Keyframes.hovered == keyTarget { Keyframes.hovered = nil }
        PropertyDocs.exited(self)
      }

      /// Returns the color as its red, green and blue components, from 0 to 1.
      private func copied() -> String
      {
        let c = well.color.usingColorSpace(.sRGB) ?? well.color
        return [
          c.redComponent,
          c.greenComponent,
          c.blueComponent,
        ].map { String(format: "%.4f", Double($0)) }
          .joined(separator: ", ")
      }

      /// Sets the color from three numbers, the same way picking a color in the well does.
      private func paste(_ text: String) -> Bool
      {
        let numbers = text.split { !"0123456789.-+eE".contains($0) }.compactMap { Float($0) }
        guard numbers.count >= 3 else { return false }

        set(SIMD3(numbers[0], numbers[1], numbers[2]))
        return true
      }

      private func set(_ rgb: SIMD3<Float>)
      {
        well.color = NSColor(srgbRed: CGFloat(rgb.x),
                             green: CGFloat(rgb.y),
                             blue: CGFloat(rgb.z),
                             alpha: 1)
        onChange(rgb)
      }

      override var isFlipped: Bool
      {
        true
      }

      init()
      {
        super.init(frame: .zero)
        well.target = self
        well.action = #selector(changed)
        addSubview(well)
      }

      @available(*, unavailable)
      required init?(coder _: NSCoder)
      {
        fatalError()
      }

      override func layout()
      {
        super.layout()
        well.frame = bounds
      }

      @objc private func changed()
      {
        guard let c = well.color.usingColorSpace(.sRGB) else { return }
        onChange(SIMD3(Float(c.redComponent), Float(c.greenComponent), Float(c.blueComponent)))
      }
    }
  #endif
}
