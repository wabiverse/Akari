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

  extension Kraken
  {
    /// The grays and metrics that Kraken's own windows draw their controls with, the same as the panels'.
    @MainActor
    enum Box
    {
      static let font = NSFont.systemFont(ofSize: 11)
      static let height: CGFloat = 24
      static let radius: CGFloat = 4

      static let region = NSColor(srgbRed: 0.188, green: 0.188, blue: 0.188, alpha: 1)
      static let panel = NSColor(srgbRed: 0.24, green: 0.24, blue: 0.24, alpha: 1)
      static let inset = NSColor(srgbRed: 0.173, green: 0.173, blue: 0.173, alpha: 1)
      static let field = NSColor(srgbRed: 0.11, green: 0.11, blue: 0.11, alpha: 1)
      static let button = NSColor(srgbRed: 0.329, green: 0.329, blue: 0.329, alpha: 1)
      static let buttonHover = NSColor(srgbRed: 0.41, green: 0.41, blue: 0.41, alpha: 1)
      static let accent = NSColor(srgbRed: 0.278, green: 0.447, blue: 0.702, alpha: 1)
      static let accentHover = NSColor(srgbRed: 0.33, green: 0.51, blue: 0.77, alpha: 1)
      static let text = NSColor(white: 0.9, alpha: 1)
      static let dim = NSColor(white: 0.6, alpha: 1)

      /// A system symbol in one color.
      static func symbol(_ name: String,
                         size: CGFloat,
                         color: NSColor) -> NSImage?
      {
        let look = NSImage.SymbolConfiguration(pointSize: size, weight: .regular)
          .applying(NSImage.SymbolConfiguration(paletteColors: [color]))
        return NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(look)
      }

      /// Draws a symbol in the middle of a box, standing upright in a view that counts down from its top.
      static func draw(symbol name: String,
                       size: CGFloat = 12,
                       color: NSColor = text,
                       in box: CGRect)
      {
        guard let image = symbol(name,
                                 size: size,
                                 color: color) else { return }

        image.draw(in: CGRect(x: box.midX - image.size.width / 2,
                              y: box.midY - image.size.height / 2,
                              width: image.size.width,
                              height: image.size.height),
                   from: .zero,
                   operation: .sourceOver,
                   fraction: 1,
                   respectFlipped: true,
                   hints: nil)
      }

      /// Draws one line of text in the middle of a box's height, cut short with an ellipsis when it doesn't fit.
      static func draw(_ text: String,
                       color: NSColor = text,
                       aligned: NSTextAlignment = .left,
                       cut: NSLineBreakMode = .byTruncatingMiddle,
                       in box: CGRect)
      {
        let style = NSMutableParagraphStyle()
        style.alignment = aligned
        style.lineBreakMode = cut
        let line = NSAttributedString(string: text, attributes: [
          .font: font,
          .foregroundColor: color,
          .paragraphStyle: style,
        ])
        let height = ceil(line.size().height)
        line.draw(with: CGRect(x: box.minX,
                               y: box.midY - height / 2,
                               width: box.width,
                               height: height),
                  options: [
                    .usesLineFragmentOrigin,
                    .truncatesLastVisibleLine,
                  ])
      }
    }

    /// A view that draws its words itself, which a script finds by asking it for them.
    @MainActor
    protocol DrawsWords: NSView
    {
      var words: [(text: String, frame: CGRect)] { get }
    }

    /// A view that draws buttons with only a picture, so that scripts can find them by their names.
    protocol DrawsIcons: NSView
    {
      var icons: [(name: String, frame: CGRect)] { get }
    }

    /// A button with a symbol or a title. Buttons in a row can join into one, with only the ends of the row rounded.
    final class BoxButton: NSView, DrawsWords
    {
      var symbol: String?
      {
        didSet { needsDisplay = true }
      }

      var title: String
      {
        didSet { if title != oldValue { needsDisplay = true } }
      }

      /// The color it is filled with instead of its own, or nil for its own.
      var tint: NSColor?
      {
        didSet { needsDisplay = true }
      }

      /// Whether only its symbol shows until the pointer is over it, for a button inside a box.
      var isPlain = false

      /// The corners that are rounded, which are the ones no other button joins onto.
      var corners: CACornerMask = [
        .layerMinXMinYCorner,
        .layerMinXMaxYCorner,
        .layerMaxXMinYCorner,
        .layerMaxXMaxYCorner,
      ]

      var isOn = false
      {
        didSet { needsDisplay = true }
      }

      var isEnabled = true
      {
        didSet { needsDisplay = true }
      }

      var action: (BoxButton) -> Void
      private var isHovered = false
      private var isPressed = false

      /// Makes a button that draws only `symbol`, with `name` as its tooltip.
      init(symbol: String,
           name: String,
           action: @escaping (BoxButton) -> Void)
      {
        self.symbol = symbol
        title = ""
        self.action = action
        super.init(frame: .zero)

        let anchor = PropertyHelpAnchor(frame: .zero)
        anchor.autoresizingMask = [.width, .height]
        var help = PropertyHelp(name: name)
        help.isIcon = true
        anchor.help = help
        addSubview(anchor)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(name)
      }

      init(title: String,
           symbol: String? = nil,
           action: @escaping (BoxButton) -> Void)
      {
        self.title = title
        self.symbol = symbol
        self.action = action
        super.init(frame: .zero)

        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(title)
      }

      @available(*, unavailable)
      required init?(coder _: NSCoder)
      {
        fatalError("init(coder:) is not supported")
      }

      override var isFlipped: Bool
      {
        true
      }

      var words: [(text: String, frame: CGRect)]
      {
        title.isEmpty ? [] : [(title, bounds)]
      }

      // MARK: drawing

      override func draw(_: NSRect)
      {
        let isLit = isEnabled && (isHovered || isPressed)
        let own = isOn ? (isLit ? Box.accentHover : Box.accent) : (isLit ? Box.buttonHover : Box.button)
        if isLit || !isPlain
        {
          (tint ?? own).withAlphaComponent(isEnabled ? 1 : 0.5).setFill()
          shape.fill()
        }

        let ink = isEnabled ? Box.text : Box.dim.withAlphaComponent(0.6)
        if title.isEmpty { drawSymbol(ink, in: bounds) }
        else
        {
          drawSymbol(ink, in: CGRect(x: 4,
                                     y: 0,
                                     width: 20,
                                     height: bounds.height))
          Box.draw(title,
                   color: ink,
                   aligned: .center,
                   in: bounds.insetBy(dx: 6, dy: 0))
        }
      }

      private func drawSymbol(_ ink: NSColor,
                              in box: CGRect)
      {
        guard let symbol else { return }

        if symbol == Self.funnel { drawFunnel(ink, in: box) }
        else
        {
          Box.draw(symbol: symbol,
                   color: ink,
                   in: box)
        }
      }

      /// The name of the filter's funnel, which the system has no symbol for.
      static let funnel = "funnel"

      private func drawFunnel(_ ink: NSColor,
                              in box: CGRect)
      {
        let outline: [(CGFloat, CGFloat)] = [
          (-6, -6),
          (6, -6),
          (1.6, 0),
          (1.6, 6),
          (-1.6, 3.6),
          (-1.6, 0),
        ]
        let path = NSBezierPath()
        for (i, corner) in outline.enumerated()
        {
          let point = CGPoint(x: box.midX + corner.0, y: box.midY + corner.1)
          if i == 0 { path.move(to: point) } else { path.line(to: point) }
        }
        path.close()
        path.lineJoinStyle = .round
        ink.setFill()
        path.fill()
      }

      private var shape: NSBezierPath
      {
        let box = bounds
        let path = NSBezierPath()
        let r = Box.radius
        func corner(_ mask: CACornerMask,
                    _ at: CGPoint,
                    _ before: CGPoint,
                    _ after: CGPoint)
        {
          guard corners.contains(mask) else { return path.isEmpty ? path.move(to: at) : path.line(to: at) }

          if path.isEmpty { path.move(to: before) } else { path.line(to: before) }
          path.curve(to: after,
                     controlPoint1: at,
                     controlPoint2: at)
        }

        corner(.layerMinXMinYCorner,
               CGPoint(x: box.minX, y: box.minY),
               CGPoint(x: box.minX, y: box.minY + r),
               CGPoint(x: box.minX + r, y: box.minY))
        corner(.layerMaxXMinYCorner,
               CGPoint(x: box.maxX, y: box.minY),
               CGPoint(x: box.maxX - r, y: box.minY),
               CGPoint(x: box.maxX, y: box.minY + r))
        corner(.layerMaxXMaxYCorner,
               CGPoint(x: box.maxX, y: box.maxY),
               CGPoint(x: box.maxX, y: box.maxY - r),
               CGPoint(x: box.maxX - r, y: box.maxY))
        corner(.layerMinXMaxYCorner,
               CGPoint(x: box.minX, y: box.maxY),
               CGPoint(x: box.minX + r, y: box.maxY),
               CGPoint(x: box.minX, y: box.maxY - r))
        path.close()
        return path
      }

      // MARK: the pointer

      override func updateTrackingAreas()
      {
        super.updateTrackingAreas()
        trackPointer()
      }

      override func mouseEntered(with _: NSEvent)
      {
        isHovered = true
        needsDisplay = true
      }

      override func mouseExited(with _: NSEvent)
      {
        isHovered = false
        needsDisplay = true
      }

      override func mouseDown(with _: NSEvent)
      {
        isPressed = isEnabled
        needsDisplay = true
      }

      override func mouseUp(with event: NSEvent)
      {
        guard isPressed else { return }

        isPressed = false
        needsDisplay = true
        if bounds.contains(convert(event.locationInWindow, from: nil)) { action(self) }
      }

      override func accessibilityPerformPress() -> Bool
      {
        guard isEnabled else { return false }

        action(self)
        return true
      }

      /// Joins buttons that sit side by side into one, rounding only the first one's left and the last one's right.
      static func join(_ buttons: [BoxButton])
      {
        for (i, button) in buttons.enumerated()
        {
          button.corners = []
          if i == 0
          {
            button.corners.formUnion([
              .layerMinXMinYCorner,
              .layerMinXMaxYCorner,
            ])
          }
          if i == buttons.count - 1
          {
            button.corners.formUnion([
              .layerMaxXMinYCorner,
              .layerMaxXMaxYCorner,
            ])
          }
        }
      }
    }
  }

  extension NSView
  {
    /// Follows the pointer over the whole view, in place of any tracking it already did for itself.
    func trackPointer()
    {
      for area in trackingAreas where area.owner === self
      {
        removeTrackingArea(area)
      }
      addTrackingArea(NSTrackingArea(rect: bounds,
                                     options: [
                                       .mouseMoved,
                                       .mouseEnteredAndExited,
                                       .activeInKeyWindow,
                                       .inVisibleRect,
                                     ],
                                     owner: self,
                                     userInfo: nil))
    }
  }
#endif
