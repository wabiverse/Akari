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
#if os(macOS)
  import AppKit
#endif

#if os(macOS)
  extension Kraken
  {
    /// the splash screen that kraken shows inside its window at launch, with new scenes and recent files
    @MainActor
    enum Splash
    {
      /// the artwork across the top, which falls back to a gradient when there is no Splash.png
      static let artwork: URL? = Bundle.akari.url(forResource: "Splash", withExtension: "png")

      private weak static var shown: SplashCover?
      private static var monitor: Any?
      private static var launched = false

      static var isShowing: Bool
      {
        shown != nil
      }

      /// shows the splash screen once at launch when the preference has it on
      static func showAtLaunch(_ layout: Layout)
      {
        guard !launched else { return }

        launched = true
        guard Preferences.shared.values.splashScreen else { return }

        show(layout)
      }

      /// shows the splash screen inside the main window
      static func show(_ layout: Layout)
      {
        guard shown == nil, let layer = PopupLayer.main else { return }

        let cover = SplashCover(frame: layer.bounds)
        cover.autoresizingMask = [.width, .height]
        let view = SplashView(layout: layout)
        view.place(in: cover.bounds)
        cover.addSubview(view)
        layer.addSubview(cover)
        shown = cover

        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown)
        { event in
          MainActor.assumeIsolated { handle(event) } ? nil : event
        }
      }

      /// closes the splash screen because a scene opened or a script took over, and keeps it from showing if it hasn't
      /// yet
      static func dismiss()
      {
        launched = true
        if shown != nil { close() }
      }

      /// closes the splash screen
      static func close()
      {
        shown?.removeFromSuperview()
        shown = nil
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
      }

      /// whether the splash screen wants a key press, which is only ever esc while it shows, so an editor that watches
      /// every key leaves it alone
      static func wants(_ event: NSEvent) -> Bool
      {
        shown != nil
          && event.type == .keyDown
          && event.keyCode == 53
      }

      /// closes the splash screen on esc, and returns whether it took the key
      private static func handle(_ event: NSEvent) -> Bool
      {
        guard wants(event) else { return false }

        close()
        return true
      }
    }

    /// the clear layer around the splash screen, which covers the window so a click outside the panel lands on it and
    /// only closes the splash screen, just like a click outside a menu. event monitors run in no fixed order, so one
    /// that watched for the click could lose it to the viewport's
    final class SplashCover: NSView
    {
      override func acceptsFirstMouse(for _: NSEvent?) -> Bool
      {
        true
      }

      override func mouseDown(with _: NSEvent)
      {
        Splash.close()
      }

      override func rightMouseDown(with _: NSEvent)
      {
        Splash.close()
      }

      override func otherMouseDown(with _: NSEvent)
      {
        Splash.close()
      }
    }

    /// the panel that draws the splash screen
    final class SplashView: NSView
    {
      private struct Item
      {
        var title: String
        var symbol: String
        var enabled = true
        var action: @MainActor () -> Void
      }

      private static let width: CGFloat = 500
      private static let artHeight: CGFloat = 250
      private static let row: CGFloat = 22
      private static let inset: CGFloat = 34
      private static let radius: CGFloat = 6

      private static let background = NSColor(white: 0.11, alpha: 0.98)
      private static let ink = NSColor(white: 0.88, alpha: 1)
      private static let dim = NSColor(white: 0.55, alpha: 1)
      private static let hover = NSColor(white: 1, alpha: 0.08)
      private static let line = NSColor(white: 1, alpha: 0.1)
      private static let font = NSFont.systemFont(ofSize: 12)

      private let layout: Layout
      private var newScene: [Item] = []
      private var recent: [Item] = []
      private var footerLeft: [Item] = []
      private var footerRight: [Item] = []
      private var targets: [(rect: NSRect, item: Item)] = []
      private var hovered: NSRect?
      private var tracking: NSTrackingArea?
      private lazy var art: NSImage? = Splash.artwork.flatMap(NSImage.init(contentsOf:))
      private lazy var logo: NSImage? = Workspace.logo.flatMap(NSImage.init(contentsOf:))

      init(layout: Layout)
      {
        self.layout = layout
        super.init(frame: .zero)
        wantsLayer = true
        shadow =
        {
          let shadow = NSShadow()
          shadow.shadowColor = NSColor(white: 0, alpha: 0.6)
          shadow.shadowBlurRadius = 24
          shadow.shadowOffset = NSSize(width: 0, height: -6)
          return shadow
        }()
        buildItems()
      }

      @available(*, unavailable)
      required init?(coder _: NSCoder)
      {
        fatalError("init(coder:) has not been implemented")
      }

      override var isFlipped: Bool
      {
        true
      }

      override func acceptsFirstMouse(for _: NSEvent?) -> Bool
      {
        true
      }

      /// centers the panel in the room it is given and keeps it centered as the window resizes
      func place(in room: NSRect)
      {
        let height = Self.artHeight + 12 + Self.row * CGFloat(max(newScene.count, recent.count) + 1) + 24
          + Self.row * CGFloat(max(footerLeft.count, footerRight.count)) + 18
        frame = NSRect(x: room.midX - Self.width / 2,
                       y: room.midY - height / 2,
                       width: Self.width,
                       height: height)
          .integral
        autoresizingMask = [
          .minXMargin,
          .maxXMargin,
          .minYMargin,
          .maxYMargin,
        ]
      }

      private func buildItems()
      {
        let layout = layout
        // a new scene opens in the tab that matches its kind of work after unsaved changes are handled
        let start =
        { (tab: Layout.Tab) in
          Splash.close()
          layout.replaceStage(with: nil, asking: true) { layout.tab = tab }
        }
        newScene = [
          Item(title: "General", symbol: "doc.badge.plus") { start(.layout) },
          Item(title: "Modeling", symbol: "cube") { start(.modeling) },
          Item(title: "Sculpting", symbol: "paintbrush.pointed") { start(.sculpting) },
          Item(title: "Animation", symbol: "figure.walk") { start(.animation) },
          Item(title: "Set Dressing", symbol: "shippingbox") { start(.assets) },
          Item(title: "Game", symbol: "gamecontroller") { start(.game) },
        ]

        recent = RecentScenes.urls.prefix(5).map
        { url in
          Item(title: url.lastPathComponent, symbol: "doc")
          {
            Splash.close()
            layout.replaceStage(with: url, asking: true)
          }
        }
        recent.append(Item(title: "More…", symbol: "magnifyingglass")
        {
          Splash.close()
          layout.openScene()
        })

        footerLeft = [
          Item(title: "Open…", symbol: "folder")
          {
            Splash.close()
            layout.openScene()
          },
          Item(title: "Recover Last Session",
               symbol: "clock.arrow.circlepath",
               enabled: Recovery.hasLastSession)
          {
            Splash.close()
            Recovery.restoreLastSession(layout)
          },
        ]
        // the links open in the browser and leave the splash screen up
        footerRight = [
          Item(title: "Documentation", symbol: "book") { Self.open("https://wabifoundation.com/docs/") },
          Item(title: "Wabi Foundation", symbol: "globe") { Self.open("https://wabifoundation.com") },
        ]
      }

      /// opens a web page in the browser
      private static func open(_ address: String)
      {
        guard let url = URL(string: address) else { return }

        NSWorkspace.shared.open(url)
      }

      override func updateTrackingAreas()
      {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero,
                                  options: [
                                    .mouseMoved,
                                    .mouseEnteredAndExited,
                                    .activeInKeyWindow,
                                    .inVisibleRect,
                                  ],
                                  owner: self,
                                  userInfo: nil)
        addTrackingArea(area)
        tracking = area
      }

      override func mouseMoved(with event: NSEvent)
      {
        let point = convert(event.locationInWindow, from: nil)
        let over = targets.first { $0.item.enabled && $0.rect.contains(point) }?.rect
        if over != hovered
        {
          hovered = over
          needsDisplay = true
        }
        (over == nil ? NSCursor.arrow : NSCursor.pointingHand).set()
      }

      override func mouseExited(with _: NSEvent)
      {
        hovered = nil
        needsDisplay = true
        NSCursor.arrow.set()
      }

      override func mouseDown(with event: NSEvent)
      {
        let point = convert(event.locationInWindow, from: nil)
        guard let hit = targets.first(where: { $0.item.enabled && $0.rect.contains(point) }) else { return }

        NSCursor.arrow.set()
        hit.item.action()
      }

      override func draw(_: NSRect)
      {
        NSBezierPath(roundedRect: bounds,
                     xRadius: Self.radius,
                     yRadius: Self.radius).addClip()
        Self.background.setFill()
        bounds.fill()

        let artRect = NSRect(x: 0,
                             y: 0,
                             width: bounds.width,
                             height: Self.artHeight)
        drawArtwork(in: artRect)
        drawTitle(in: artRect)

        targets = []
        let columns = (left: Self.inset, right: bounds.width / 2 + 8)
        let columnWidth = bounds.width / 2 - Self.inset - 8
        var y = artRect.maxY + 12
        label("New File", at: NSPoint(x: columns.left, y: y))
        label("Recent Files", at: NSPoint(x: columns.right, y: y))
        y += Self.row
        let top = y
        for (index, item) in newScene.enumerated()
        {
          draw(item,
               in: NSRect(x: columns.left - 6,
                          y: top + Self.row * CGFloat(index),
                          width: columnWidth,
                          height: Self.row))
        }
        for (index, item) in recent.enumerated()
        {
          draw(item,
               in: NSRect(x: columns.right - 6,
                          y: top + Self.row * CGFloat(index),
                          width: columnWidth,
                          height: Self.row))
        }

        y = top + Self.row * CGFloat(max(newScene.count, recent.count)) + 12
        Self.line.setFill()
        NSRect(x: Self.inset,
               y: y,
               width: bounds.width - Self.inset * 2,
               height: 1).fill()
        y += 12

        for (index, item) in footerLeft.enumerated()
        {
          draw(item,
               in: NSRect(x: columns.left - 6,
                          y: y + Self.row * CGFloat(index),
                          width: columnWidth,
                          height: Self.row))
        }
        for (index, item) in footerRight.enumerated()
        {
          draw(item,
               in: NSRect(x: columns.right - 6,
                          y: y + Self.row * CGFloat(index),
                          width: columnWidth,
                          height: Self.row))
        }
      }

      /// draws the artwork cropped to fill its rectangle, or a gradient when there is no artwork
      private func drawArtwork(in rect: NSRect)
      {
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: rect).addClip()

        if let art, art.size.width > 0, art.size.height > 0
        {
          let scale = max(rect.width / art.size.width, rect.height / art.size.height)
          let size = NSSize(width: art.size.width * scale, height: art.size.height * scale)
          art.draw(in: NSRect(x: rect.midX - size.width / 2,
                              y: rect.midY - size.height / 2,
                              width: size.width,
                              height: size.height),
                   from: .zero,
                   operation: .sourceOver,
                   fraction: 1,
                   respectFlipped: true,
                   hints: nil)
        }
        else
        {
          NSColor(srgbRed: 0.07, green: 0.06, blue: 0.10, alpha: 1).setFill()
          rect.fill()
          let pink = NSGradient(starting: NSColor(srgbRed: 0.72, green: 0.16, blue: 0.48, alpha: 0.85),
                                ending: NSColor(srgbRed: 0.72, green: 0.16, blue: 0.48, alpha: 0))
          let blue = NSGradient(starting: NSColor(srgbRed: 0.14, green: 0.32, blue: 0.74, alpha: 0.85),
                                ending: NSColor(srgbRed: 0.14, green: 0.32, blue: 0.74, alpha: 0))
          pink?.draw(fromCenter: NSPoint(x: rect.maxX, y: rect.minY),
                     radius: 0,
                     toCenter: NSPoint(x: rect.maxX, y: rect.minY),
                     radius: rect.width * 0.6,
                     options: [])
          blue?.draw(fromCenter: NSPoint(x: rect.minX, y: rect.maxY),
                     radius: 0,
                     toCenter: NSPoint(x: rect.minX, y: rect.maxY),
                     radius: rect.width * 0.6,
                     options: [])
        }

        // a dark shade along the top keeps the orca and the version readable
        NSGradient(starting: NSColor(white: 0, alpha: 0.35), ending: NSColor(white: 0, alpha: 0))?
          .draw(in: NSRect(x: rect.minX,
                           y: rect.minY,
                           width: rect.width,
                           height: 70), angle: 90)
        NSGraphicsContext.restoreGraphicsState()
      }

      /// draws the orca in the top left corner and the version in the top right corner
      private func drawTitle(in rect: NSRect)
      {
        if let logo, logo.size.height > 0
        {
          let height: CGFloat = 30
          let width = logo.size.width * height / logo.size.height
          logo.draw(in: NSRect(x: rect.minX + 20,
                               y: rect.minY + 16,
                               width: width,
                               height: height),
                    from: .zero,
                    operation: .sourceOver,
                    fraction: 0.95,
                    respectFlipped: true,
                    hints: nil)
        }

        let version = NSAttributedString(string: Akari.version,
                                         attributes: [
                                           .font: NSFont.systemFont(ofSize: 11),
                                           .foregroundColor: NSColor(white: 0.92, alpha: 0.9),
                                         ])
        version.draw(at: NSPoint(x: rect.maxX - 14 - version.size().width, y: rect.minY + 12))
      }

      private func label(_ text: String,
                         at point: NSPoint)
      {
        NSAttributedString(string: text,
                           attributes: [
                             .font: NSFont.systemFont(ofSize: 11),
                             .foregroundColor: Self.dim,
                           ])
                           .draw(at: point)
      }

      /// draws a row with its icon and title, highlighted while the pointer is over it
      private func draw(_ item: Item,
                        in rect: NSRect)
      {
        targets.append((rect, item))
        if item.enabled, hovered == rect
        {
          Self.hover.setFill()
          NSBezierPath(roundedRect: rect,
                       xRadius: 4,
                       yRadius: 4).fill()
        }

        let color = item.enabled ? Self.ink : Self.dim.withAlphaComponent(0.6)
        if let symbol = NSImage(systemSymbolName: item.symbol, accessibilityDescription: nil)?
          .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 12, weight: .regular)
            .applying(NSImage.SymbolConfiguration(paletteColors: [color])))
        {
          let size = symbol.size
          symbol.draw(in: NSRect(x: rect.minX + 6 + (16 - size.width) / 2,
                                 y: rect.midY - size.height / 2,
                                 width: size.width,
                                 height: size.height),
                      from: .zero,
                      operation: .sourceOver,
                      fraction: 1,
                      respectFlipped: true,
                      hints: nil)
        }

        let title = NSAttributedString(string: item.title,
                                       attributes: [
                                         .font: Self.font,
                                         .foregroundColor: color,
                                         .paragraphStyle: {
                                           let style = NSMutableParagraphStyle()
                                           style.lineBreakMode = .byTruncatingMiddle
                                           return style
                                         }(),
                                       ])
        let height = title.size().height
        title.draw(in: NSRect(x: rect.minX + 30,
                              y: rect.midY - height / 2,
                              width: rect.width - 34,
                              height: height))
      }
    }
  }
#endif
