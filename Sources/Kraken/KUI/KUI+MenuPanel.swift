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
#if os(macOS)
  import AppKit

  extension Kraken
  {
    /// A popup menu, drawn over the window from an `NSMenu`'s items. It is a view on the window's popup layer, so
    /// recordings of the window show it.
    @MainActor
    final class MenuPanel
    {
      private(set) static var open: [MenuPanel] = []
      private static var monitor: Any?

      static var isOpen: Bool
      {
        !open.isEmpty
      }

      fileprivate var items: [NSMenuItem]
      /// The item ranges of each column. Most menus have one.
      fileprivate var columns: [Range<Int>]
      /// What typing looks through, for a menu that searches.
      private var search: Search?
      fileprivate var columnWidths: [CGFloat] = []
      fileprivate var hovered: Int?
      private let content: MenuView
      /// The layer the menu sits on, over the window it opened in.
      private weak var host: PopupLayer?

      /// Where the menu sits on its layer.
      fileprivate var frame: CGRect
      {
        content.frame
      }

      /// The lines of every open menu that can be chosen, each with where it shows in its view.
      static var lines: [(title: String, frame: CGRect, view: NSView)]
      {
        open.flatMap
        { panel in
          panel.items.indices.filter { !panel.items[$0].isSeparatorItem && !panel.isHeader(panel.items[$0]) }
            .map { (panel.items[$0].title, panel.rowRect($0), panel.content) }
        }
      }

      /// Every entry of the open menu and of the menus under it, each with the titles above it and whether it has an icon.
      static var entries: [(titles: [String], hasIcon: Bool)]
      {
        func gather(_ items: [NSMenuItem],
                    under titles: [String]) -> [(titles: [String], hasIcon: Bool)]
        {
          items.flatMap
          { item -> [(titles: [String], hasIcon: Bool)] in
            guard !item.isSeparatorItem, open.first?.isHeader(item) != true else { return [] }

            let own = titles + [item.title]
            return [(own, item.image != nil)] + gather(item.submenu?.items ?? [], under: own)
          }
        }
        return gather(open.first?.items ?? [], under: [])
      }

      static let background = NSColor(white: 0.094, alpha: 0.97)
      static let outline = NSColor(white: 0.24, alpha: 1)
      static let text = NSColor(white: 0.9, alpha: 1)

      /// A system symbol drawn as it comes is black, which is unreadable on the dark panel, so it takes the text's
      /// color. A prim icon with colors of its own is drawn as it is.
      static func lit(_ image: NSImage) -> NSImage
      {
        guard image.isTemplate else { return image }

        let color = text
        let tinted = NSImage(size: image.size, flipped: false)
        { rect in
          image.draw(in: rect)
          color.set()
          rect.fill(using: .sourceAtop)
          return true
        }
        tinted.isTemplate = false
        return tinted
      }

      static let dim = NSColor(white: 0.55, alpha: 1)
      static let highlight = NSColor(red: 0.278, green: 0.447, blue: 0.702, alpha: 1)
      static let font = NSFont.systemFont(ofSize: 12)
      static let rowHeight: CGFloat = 22
      static let separatorHeight: CGFloat = 7
      static let pad: CGFloat = 4

      /// Opens `menu` with its top left at `point` in `view`. With `searches`, typing finds items in it and in every menu
      /// under it.
      static func show(_ menu: NSMenu,
                       at point: CGPoint,
                       in view: NSView,
                       searches: Bool = false)
      {
        closeAll()
        guard let window = view.window, let layer = PopupLayer.layer(for: window) else { return }
        let at = layer.convert(view.convert(point, to: nil), from: nil)
        let panel = MenuPanel(items: menu.items)
        panel.host = layer
        if searches { panel.startSearch() }
        panel.place(topLeft: CGPoint(x: at.x - 12, y: at.y + 10))
        present(panel)
      }

      /// Opens `menus` side by side as one menu, with its top left at `point` in `view`.
      static func show(columns menus: [NSMenu],
                       at point: CGPoint,
                       in view: NSView)
      {
        closeAll()
        guard let window = view.window, let layer = PopupLayer.layer(for: window) else { return }
        let at = layer.convert(view.convert(point, to: nil), from: nil)
        let panel = MenuPanel(columns: menus.map(\.items))
        panel.host = layer
        panel.place(topLeft: CGPoint(x: at.x - 12, y: at.y + 10))
        present(panel)
      }

      private static func present(_ panel: MenuPanel)
      {
        open = [panel]
        panel.orderFront()
        monitor = NSEvent.addLocalMonitorForEvents(matching: [
          .keyDown,
          .leftMouseDown,
          .rightMouseDown,
          .otherMouseDown,
        ])
        { event in
          let consumed = MainActor.assumeIsolated { handle(event) }
          return consumed ? nil : event
        }
      }

      static func closeAll()
      {
        for panel in open
        {
          panel.orderOut()
        }
        open = []
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
      }

      private static func handle(_ event: NSEvent) -> Bool
      {
        if event.type == .keyDown
        {
          guard let panel = open.last else { return false }
          if open.first?.type(event) == true { return true }

          switch Int(event.keyCode)
          {
            case 53: closeAll()
            case 126: panel.step(-1)
            case 125: panel.step(1)
            case 124 where panel.columns.count > 1: panel.stepColumn(1)
            case 123 where panel.columns.count > 1: panel.stepColumn(-1)
            case 124: if let i = panel.hovered { panel.openChild(i, highlightFirst: true) }
            case 123:
              if open.count > 1
              {
                open.removeLast().orderOut()
                open.last?.content.needsDisplay = true
              }
            case 36,
                 76: if let i = panel.hovered { panel.activate(i, highlightFirst: true) }
            default: break
          }

          return true
        }

        if open.contains(where: { $0.contains(event) }) { return false }
        closeAll()
        return true
      }

      private convenience init(items: [NSMenuItem])
      {
        self.init(columns: [items])
      }

      private init(columns: [[NSMenuItem]])
      {
        items = columns.flatMap(\.self)
        var start = 0
        self.columns = columns.map
        { column in
          defer { start += column.count }
          return start ..< start + column.count
        }
        content = MenuView()
        content.panel = self

        // The shadow a menu window would cast, drawn by the view itself.
        let shadow = NSShadow()
        shadow.shadowColor = NSColor(white: 0, alpha: 0.5)
        shadow.shadowBlurRadius = 12
        shadow.shadowOffset = CGSize(width: 0, height: -3)
        content.wantsLayer = true
        content.shadow = shadow
      }

      // MARK: searching

      private struct Search
      {
        /// Something that can be found, with the menu it is in.
        struct Candidate
        {
          let item: NSMenuItem
          let menu: String
        }

        let whole: [NSMenuItem]
        let candidates: [Candidate]
        let prompt: NSMenuItem
        var text = ""
        var found: [Candidate] = []

        /// The best matches first: titles that start with what was typed, then words that do, then the rest.
        func matches(_ text: String) -> [Candidate]
        {
          let wanted = text.lowercased()
          func rank(_ title: String) -> Int?
          {
            let title = title.lowercased()
            if title.hasPrefix(wanted) { return 0 }
            if title.contains(" " + wanted) { return 1 }
            return title.contains(wanted) ? 2 : nil
          }

          return candidates.compactMap { candidate in rank(candidate.item.title).map { ($0, candidate) } }
            .sorted { ($0.0, $0.1.item.title) < ($1.0, $1.1.item.title) }
            .prefix(14)
            .map(\.1)
        }
      }

      private func startSearch()
      {
        func leaves(_ items: [NSMenuItem],
                    _ menu: String) -> [Search.Candidate]
        {
          items.flatMap
          { item in
            if let submenu = item.submenu { return leaves(submenu.items, item.title) }

            return item.isSeparatorItem || isHeader(item) ? [] : [Search.Candidate(item: item, menu: menu)]
          }
        }

        let prompt = NSMenuItem(title: "Type to search",
                                action: nil,
                                keyEquivalent: "")
        prompt.isEnabled = false
        search = Search(whole: items,
                        candidates: leaves(items, ""),
                        prompt: prompt)
        items = [prompt] + items
        columns = [0 ..< items.count]
      }

      /// Takes a key as part of the search. Keys that move or pick are left to the menu.
      private func type(_ event: NSEvent) -> Bool
      {
        guard var search else { return false }

        let isDelete = event.keyCode == 51
        let typed = (event.characters ?? "").filter { $0.isLetter || $0.isNumber || $0 == " " }
        guard event.modifierFlags.isDisjoint(with: [.command, .control]),
              isDelete ? !search.text.isEmpty : !typed.isEmpty else { return isDelete }

        search.text = isDelete ? String(search.text.dropLast()) : search.text + typed
        search.found = search.text.isEmpty ? [] : search.matches(search.text)
        search.prompt.title = search.text.isEmpty ? "Type to search" : "Search: " + search.text
        self.search = search
        showFound(search)
        return true
      }

      private func showFound(_ search: Search)
      {
        let top = CGPoint(x: frame.minX, y: frame.maxY)
        hovered = nil
        for panel in Self.open.dropFirst()
        {
          panel.orderOut()
        }
        Self.open = [self]

        items = [search.prompt] + (search.text.isEmpty ? search.whole : search.found.map(\.item))
        columns = [0 ..< items.count]
        place(topLeft: top)
        if !search.found.isEmpty { hover(1, opensChild: false) }
        content.needsDisplay = true
      }

      /// The menu a found item is in, shown beside it.
      fileprivate func note(_ i: Int) -> String
      {
        guard let found = search?.found, found.indices.contains(i - 1) else { return "" }

        return found[i - 1].menu
      }

      /// Puts the menu up on its layer.
      private func orderFront()
      {
        host?.addSubview(content)
        content.window?.acceptsMouseMovedEvents = true
      }

      /// Takes the menu down.
      private func orderOut()
      {
        content.removeFromSuperview()
      }

      /// Whether `event` happened over this menu.
      private func contains(_ event: NSEvent) -> Bool
      {
        guard let host, event.window === host.window else { return false }

        return frame.contains(host.convert(event.locationInWindow, from: nil))
      }

      fileprivate func isHeader(_ item: NSMenuItem) -> Bool
      {
        !item.isEnabled
          && item.submenu == nil
          && !item.isSeparatorItem
      }

      /// The inset that titles start at, which grows when an item has an icon.
      fileprivate var titleInset: CGFloat
      {
        items.contains { $0.image != nil } ? 25 : 20
      }

      fileprivate func height(_ item: NSMenuItem) -> CGFloat
      {
        item.isSeparatorItem ? Self.separatorHeight : Self.rowHeight
      }

      fileprivate func shortcut(_ item: NSMenuItem) -> String
      {
        guard !item.keyEquivalent.isEmpty else { return (item as? MenuAction)?.note ?? "" }
        let flags = item.keyEquivalentModifierMask
        var words: [String] = []
        if flags.contains(.control) { words.append("Ctrl") }
        if flags.contains(.option) { words.append("Alt") }
        if flags.contains(.shift) { words.append("Shift") }
        if flags.contains(.command) { words.append("Cmd") }
        // Function keys use private characters that draw as nothing.
        let key = item.keyEquivalent.unicodeScalars.first.map { Int($0.value) } ?? 0
        if (NSF1FunctionKey ... NSF35FunctionKey).contains(key) { words.append("F\(key - NSF1FunctionKey + 1)") }
        else { words.append(item.keyEquivalent.uppercased()) }
        return words.joined(separator: " ")
      }

      private func place(topLeft: CGPoint)
      {
        let attributes: [NSAttributedString.Key: Any] = [.font: Self.font]
        columnWidths = columns.map
        { column in
          var titles: CGFloat = 0
          var keys: CGFloat = 0
          for item in items[column]
          {
            titles = max(titles, (item.title as NSString).size(withAttributes: attributes).width)
            keys = max(keys, (shortcut(item) as NSString).size(withAttributes: attributes).width)
          }
          for i in column
          {
            keys = max(keys, (note(i) as NSString).size(withAttributes: attributes).width)
          }

          return max(150 - Self.pad * 2,
                     titleInset + 6 + titles + (keys > 0 ? keys + 28 : 0) + (items[column].contains { $0.submenu != nil } ? 18 : 0))
        }

        let width = columnWidths.reduce(Self.pad * 2, +)
        let height = columns.map { items[$0].reduce(0) { $0 + height($1) } }.max().map { $0 + Self.pad * 2 } ?? Self.pad * 2
        // The menu stays inside the window, since it is drawn there.
        var origin = CGPoint(x: topLeft.x, y: topLeft.y - height)
        if let host
        {
          let room = host.bounds
          origin.x = min(max(origin.x, room.minX), room.maxX - width)
          origin.y = min(max(origin.y, room.minY), room.maxY - height)
        }

        content.frame = CGRect(origin: origin, size: CGSize(width: width, height: height))
      }

      fileprivate func rowRect(_ i: Int) -> CGRect
      {
        let c = columns.firstIndex { $0.contains(i) } ?? 0
        var y = Self.pad
        for k in columns[c].lowerBound ..< i
        {
          y += height(items[k])
        }
        return CGRect(x: Self.pad + columnWidths[..<c].reduce(0, +),
                      y: y,
                      width: columnWidths[c],
                      height: height(items[i]))
      }

      fileprivate func row(at p: CGPoint) -> Int?
      {
        items.indices.first { rowRect($0).contains(p) && !items[$0].isSeparatorItem && !isHeader(items[$0]) }
      }

      private func step(_ direction: Int)
      {
        let selectable = items.indices.filter { !items[$0].isSeparatorItem && !isHeader(items[$0]) }
        guard !selectable.isEmpty else { return }
        let at = hovered.flatMap { selectable.firstIndex(of: $0) } ?? (direction > 0 ? -1 : selectable.count)
        hover(selectable[(at + direction + selectable.count) % selectable.count], opensChild: false)
      }

      /// Moves the highlight to the same row in the next or previous column.
      private func stepColumn(_ direction: Int)
      {
        let c = hovered.flatMap { i in columns.firstIndex { $0.contains(i) } } ?? (direction > 0 ? -1 : columns.count)
        let rows = selectable(in: (c + direction + columns.count) % columns.count)
        guard !rows.isEmpty else { return }
        let row = hovered.flatMap { selectable(in: c).firstIndex(of: $0) } ?? 0
        hover(rows[min(row, rows.count - 1)], opensChild: false)
      }

      private func selectable(in column: Int) -> [Int]
      {
        columns[column].filter { !items[$0].isSeparatorItem && !isHeader(items[$0]) }
      }

      fileprivate func hover(_ i: Int?,
                             opensChild: Bool = true)
      {
        guard i != hovered else { return }
        hovered = i
        content.needsDisplay = true
        if let index = MenuPanel.open.firstIndex(where: { $0 === self }), index + 1 < MenuPanel.open.count
        {
          for panel in MenuPanel.open[(index + 1)...]
          {
            panel.orderOut()
          }
          MenuPanel.open.removeSubrange((index + 1)...)
        }

        if opensChild, let i, items[i].submenu != nil { openChild(i, highlightFirst: false) }
      }

      /// Whether a movement goes more sideways to the open submenu than up or down the rows.
      fileprivate func isTowardChild(_ movement: SIMD2<Double>) -> Bool
      {
        guard let own = MenuPanel.open.firstIndex(where: { $0 === self }), own + 1 < MenuPanel.open.count else { return false }

        let isRight = MenuPanel.open[own + 1].frame.midX > frame.midX
        return (isRight ? movement.x : -movement.x) > abs(movement.y)
      }

      private func openChild(_ i: Int,
                             highlightFirst: Bool)
      {
        guard let submenu = items[i].submenu, MenuPanel.open.last === self else { return }
        let child = MenuPanel(items: submenu.items)
        child.host = host
        let row = rowRect(i)
        child.place(topLeft: CGPoint(x: frame.maxX - 2, y: frame.maxY - row.minY + Self.pad))
        MenuPanel.open.append(child)
        child.orderFront()
        if highlightFirst { child.step(1) }
      }

      fileprivate func activate(_ i: Int,
                                highlightFirst: Bool = false)
      {
        let item = items[i]
        if item.submenu != nil
        {
          openChild(i, highlightFirst: highlightFirst)
          return
        }

        MenuPanel.closeAll()
        if let action = item.action
        {
          NSApp.sendAction(action,
                           to: item.target,
                           from: item)
        }
      }
    }

    fileprivate final class MenuView: NSView
    {
      weak var panel: MenuPanel?
      private var tracking: NSTrackingArea?
      private var pointer: CGPoint?
      /// Which way the pointer has been going lately, with older moves counting less.
      private var drift = SIMD2<Double>.zero
      private var pause: Task<Void, Never>?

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
                                    .mouseMoved,
                                    .mouseEnteredAndExited,
                                    .activeAlways,
                                  ],
                                  owner: self,
                                  userInfo: nil)
        addTrackingArea(area)
        tracking = area
      }

      override func mouseMoved(with event: NSEvent)
      {
        guard let panel else { return }
        let p = convert(event.locationInWindow, from: nil)
        if let last = pointer { drift = drift * 0.8 + SIMD2(p.x - last.x, p.y - last.y) }
        pointer = p
        pause?.cancel()
        guard let i = panel.row(at: p) else { return }

        // The way to an open submenu can cross other rows, which wait until the pointer rests on them.
        guard i != panel.hovered, panel.isTowardChild(drift)
        else
        {
          panel.hover(i)
          return
        }

        pause = Task
        { [weak panel] in
          try? await Task.sleep(for: .milliseconds(250))
          if !Task.isCancelled { panel?.hover(i) }
        }
      }

      override func mouseExited(with _: NSEvent)
      {
        pause?.cancel()
        pointer = nil
        drift = .zero
      }

      override func mouseDown(with event: NSEvent)
      {
        guard let panel, let i = panel.row(at: convert(event.locationInWindow, from: nil)) else { return }
        panel.activate(i)
      }

      override func draw(_: NSRect)
      {
        guard let panel else { return }
        let frame = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5),
                                 xRadius: 5,
                                 yRadius: 5)
        MenuPanel.background.setFill()
        frame.fill()
        MenuPanel.outline.setStroke()
        frame.lineWidth = 1
        frame.stroke()
        let text: [NSAttributedString.Key: Any] = [
          .font: MenuPanel.font,
          .foregroundColor: MenuPanel.text,
        ]
        let dim: [NSAttributedString.Key: Any] = [
          .font: MenuPanel.font,
          .foregroundColor: MenuPanel.dim,
        ]
        for (i, item) in panel.items.enumerated()
        {
          let r = panel.rowRect(i)
          if item.isSeparatorItem
          {
            MenuPanel.outline.setFill()
            CGRect(x: r.minX + 6,
                   y: r.midY,
                   width: r.width - 12,
                   height: 1).fill()
            continue
          }

          let y = r.midY - (item.title as NSString).size(withAttributes: text).height / 2
          if panel.isHeader(item)
          {
            (item.title as NSString).draw(at: CGPoint(x: r.minX + 8, y: y), withAttributes: dim)
            MenuPanel.outline.setFill()
            CGRect(x: r.minX + 6,
                   y: r.maxY - 1,
                   width: r.width - 12,
                   height: 1).fill()
            continue
          }

          let hot = panel.hovered == i
          if hot
          {
            MenuPanel.highlight.setFill()
            NSBezierPath(roundedRect: r,
                         xRadius: 3,
                         yRadius: 3).fill()
          }

          if item.state == .on
          {
            let dot = NSBezierPath(ovalIn: CGRect(x: r.minX + 7,
                                                  y: r.midY - 3,
                                                  width: 6,
                                                  height: 6))
            MenuPanel.text.setFill()
            dot.fill()
          }
          else if let image = item.image.map(MenuPanel.lit)
          {
            image.draw(in: CGRect(x: r.minX + 5,
                                  y: r.midY - 7,
                                  width: 14,
                                  height: 14),
                       from: .zero,
                       operation: .sourceOver,
                       fraction: 1,
                       respectFlipped: true,
                       hints: nil)
          }

          (item.title as NSString).draw(at: CGPoint(x: r.minX + panel.titleInset, y: y), withAttributes: text)
          let note = panel.note(i)
          let key = (note.isEmpty ? panel.shortcut(item) : note) as NSString
          let keyWidth = key.size(withAttributes: dim).width
          key.draw(at: CGPoint(x: r.maxX - keyWidth - 10, y: y), withAttributes: hot ? text : dim)
          if item.submenu != nil
          {
            let arrow = NSBezierPath()
            arrow.move(to: CGPoint(x: r.maxX - 12, y: r.midY - 4))
            arrow.line(to: CGPoint(x: r.maxX - 8, y: r.midY))
            arrow.line(to: CGPoint(x: r.maxX - 12, y: r.midY + 4))
            arrow.lineWidth = 1.3
            (hot ? MenuPanel.text : MenuPanel.dim).setStroke()
            arrow.stroke()
          }
        }
      }
    }
  }
#endif
