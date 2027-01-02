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
    /// The files of a folder, as a list, as names in columns or as pictures.
    final class FileListView: NSView, DrawsWords
    {
      private let session: FileSession
      /// Opens a folder or accepts a file, on a double click or return.
      var onOpen: (FileItem) -> Void = { _ in }
      var onFail: (String) -> Void = { _ in }

      private var hovered: Int?
      /// The file a range of files is picked from.
      private var anchor: Int?
      private var naming: (item: FileItem, box: TextBoxView)?

      static let rowHeight: CGFloat = 20
      private static let columnWidth: CGFloat = 240
      private static let margin: CGFloat = 8

      private static let dates: DateFormatter =
      {
        let formatter = DateFormatter()
        formatter.dateFormat = "dd MMM yyyy HH:mm"
        return formatter
      }()

      private static let evenRow = NSColor(srgbRed: 0.157, green: 0.157, blue: 0.157, alpha: 1)
      private static let oddRow = NSColor(srgbRed: 0.169, green: 0.169, blue: 0.169, alpha: 1)

      init(_ session: FileSession)
      {
        self.session = session
        super.init(frame: .zero)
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

      override var acceptsFirstResponder: Bool
      {
        true
      }

      private var layout: FilePlaces.Look.Layout
      {
        session.look.layout
      }

      // MARK: where everything goes

      private var sight: CGSize
      {
        enclosingScrollView?.contentSize ?? bounds.size
      }

      private var tile: CGSize
      {
        CGSize(width: session.look.pictureSize + 20, height: session.look.pictureSize + 34)
      }

      /// How many names fit in a column, or how many pictures fit in a row.
      private var run: Int
      {
        switch layout
        {
          case .list: 1
          case .columns: max(Int(sight.height / Self.rowHeight), 1)
          case .pictures: max(Int((sight.width - Self.margin) / tile.width), 1)
        }
      }

      /// Fits the view to its files, no smaller than what shows of it.
      func fit()
      {
        let count = session.items.count
        let lines = CGFloat((count + run - 1) / run)
        let size = switch layout
        {
          case .list: CGSize(width: sight.width, height: CGFloat(count) * Self.rowHeight)
          case .columns: CGSize(width: lines * Self.columnWidth, height: sight.height)
          case .pictures: CGSize(width: sight.width, height: lines * tile.height + Self.margin * 2)
        }

        setFrameSize(CGSize(width: max(size.width, sight.width), height: max(size.height, sight.height)))
        needsDisplay = true
      }

      private func frame(of index: Int) -> CGRect
      {
        let line = CGFloat(index / run)
        let place = CGFloat(index % run)
        return switch layout
        {
          case .list:
            CGRect(x: 0,
                   y: line * Self.rowHeight,
                   width: bounds.width,
                   height: Self.rowHeight)
          case .columns:
            CGRect(x: line * Self.columnWidth,
                   y: place * Self.rowHeight,
                   width: Self.columnWidth,
                   height: Self.rowHeight)
          case .pictures:
            CGRect(x: Self.margin + place * tile.width,
                   y: Self.margin + line * tile.height,
                   width: tile.width,
                   height: tile.height)
        }
      }

      /// The files whose places touch an area, so a folder of thousands only draws the ones in sight.
      private func indices(in area: CGRect) -> Range<Int>
      {
        let (first, last): (CGFloat, CGFloat) = switch layout
        {
          case .list: (area.minY / Self.rowHeight, area.maxY / Self.rowHeight)
          case .columns: (area.minX / Self.columnWidth, area.maxX / Self.columnWidth)
          case .pictures: ((area.minY - Self.margin) / tile.height, (area.maxY - Self.margin) / tile.height)
        }

        let count = session.items.count
        let low = min(max(Int(first.rounded(.down)) * run, 0), count)
        let high = min(max((Int(last.rounded(.down)) + 1) * run, low), count)
        return low ..< high
      }

      private func index(at point: CGPoint) -> Int?
      {
        indices(in: CGRect(origin: point, size: .zero)).first { frame(of: $0).contains(point) }
      }

      /// The left edges of the date and the size, which the headings share.
      static func columns(in width: CGFloat) -> (date: CGFloat, size: CGFloat)
      {
        let size = width - 80
        return (max(size - 150, 60), size)
      }

      private func nameBox(in box: CGRect) -> CGRect
      {
        switch layout
        {
          case .list:
            CGRect(x: box.minX + 30,
                   y: box.minY,
                   width: Self.columns(in: box.width).date - 36,
                   height: box.height)
          case .columns:
            CGRect(x: box.minX + 30,
                   y: box.minY,
                   width: box.width - 38,
                   height: box.height)
          case .pictures:
            CGRect(x: box.minX + 6,
                   y: box.maxY - 24,
                   width: box.width - 12,
                   height: 18)
        }
      }

      // MARK: drawing

      override func draw(_ dirty: NSRect)
      {
        drawStripes(dirty)
        if session.items.isEmpty { drawEmpty() }

        for index in indices(in: dirty)
        {
          let item = session.items[index]
          let box = frame(of: index)
          drawBack(of: item,
                   at: index,
                   in: box)
          if layout == .pictures { drawTile(item, in: box) } else { drawRow(item, in: box) }
        }
      }

      private func drawStripes(_ dirty: NSRect)
      {
        Self.evenRow.setFill()
        dirty.fill()
        guard layout != .pictures else { return }

        Self.oddRow.setFill()
        var row = Int(dirty.minY / Self.rowHeight) | 1
        while CGFloat(row) * Self.rowHeight < dirty.maxY
        {
          CGRect(x: dirty.minX,
                 y: CGFloat(row) * Self.rowHeight,
                 width: dirty.width,
                 height: Self.rowHeight).fill()
          row += 2
        }
      }

      /// Says why there is nothing to see.
      private func drawEmpty()
      {
        let said = session.problem ?? (session.search.isEmpty ? "" : "No Matches")
        Box.draw(said,
                 color: Box.dim,
                 aligned: .center,
                 in: CGRect(x: visibleRect.minX,
                            y: visibleRect.minY,
                            width: sight.width,
                            height: 80))
      }

      private func drawBack(of item: FileItem,
                            at index: Int,
                            in box: CGRect)
      {
        let isPicked = session.isPicked(item)
        guard isPicked || hovered == index else { return }

        (isPicked ? Box.accent : NSColor(white: 1, alpha: 0.06)).setFill()
        NSBezierPath(roundedRect: box.insetBy(dx: 2, dy: layout == .pictures ? 2 : 0),
                     xRadius: Box.radius,
                     yRadius: Box.radius).fill()
      }

      private func drawRow(_ item: FileItem,
                           in box: CGRect)
      {
        Box.draw(symbol: item.kind.symbol,
                 color: item.kind.tint,
                 in: CGRect(x: box.minX + 6,
                            y: box.minY,
                            width: 20,
                            height: box.height))
        Box.draw(item.name, in: nameBox(in: box))
        if layout == .list { drawFacts(item, in: box) }
      }

      private func drawFacts(_ item: FileItem,
                             in box: CGRect)
      {
        let ends = Self.columns(in: box.width)
        Box.draw(Self.dates.string(from: item.date),
                 in: CGRect(x: ends.date + 8,
                            y: box.minY,
                            width: 130,
                            height: box.height))
        guard !item.isFolder else { return }

        Box.draw(ByteCountFormatter.string(fromByteCount: Int64(item.bytes), countStyle: .file),
                 aligned: .right,
                 in: CGRect(x: ends.size,
                            y: box.minY,
                            width: 68,
                            height: box.height))
      }

      private func drawTile(_ item: FileItem,
                            in box: CGRect)
      {
        let room = CGRect(x: box.minX + 10,
                          y: box.minY + 8,
                          width: session.look.pictureSize,
                          height: session.look.pictureSize)
        if let picture = FileThumbnails.shared.picture(of: item,
                                                       then: { [weak self] in self?.setNeedsDisplay(box) })
        {
          picture.draw(in: Self.fit(picture.size, in: room),
                       from: .zero,
                       operation: .sourceOver,
                       fraction: 1,
                       respectFlipped: true,
                       hints: nil)
        }
        else
        {
          Box.draw(symbol: item.kind.symbol,
                   size: room.width * 0.45,
                   color: item.kind.tint,
                   in: room)
        }
        Box.draw(item.name,
                 aligned: .center,
                 in: nameBox(in: box))
      }

      private static func fit(_ size: CGSize,
                              in room: CGRect) -> CGRect
      {
        let scale = min(room.width / max(size.width, 1), room.height / max(size.height, 1))
        let width = size.width * scale
        let height = size.height * scale
        return CGRect(x: room.midX - width / 2,
                      y: room.midY - height / 2,
                      width: width,
                      height: height)
      }

      var words: [(text: String, frame: CGRect)]
      {
        indices(in: visibleRect).map { (session.items[$0].name, nameBox(in: frame(of: $0))) }
      }

      // MARK: the pointer

      override func updateTrackingAreas()
      {
        super.updateTrackingAreas()
        trackPointer()
      }

      override func mouseMoved(with event: NSEvent)
      {
        hover(index(at: convert(event.locationInWindow, from: nil)))
      }

      override func mouseExited(with _: NSEvent)
      {
        hover(nil)
      }

      private func hover(_ index: Int?)
      {
        guard index != hovered else { return }

        hovered = index
        needsDisplay = true
      }

      override func mouseDown(with event: NSEvent)
      {
        window?.makeFirstResponder(self)
        guard let index = index(at: convert(event.locationInWindow,
                                            from: nil)) else { return session.pick([]) }

        let item = session.items[index]
        if event.clickCount == 2 { return onOpen(item) }

        let keys = event.modifierFlags
        if keys.contains(.shift), session.request.goal == .openMany { return pickRange(to: index) }

        anchor = index
        if keys.contains(.command) { session.toggle(item) } else { session.pick([item.url]) }
      }

      /// Carries the picked files out, such as into the viewport.
      override func mouseDragged(with event: NSEvent)
      {
        let picked = session.pickedItems.filter { !$0.isFolder }
        guard !picked.isEmpty else { return }

        let p = convert(event.locationInWindow, from: nil)
        let carried = picked.map
        { item in
          let dragging = NSDraggingItem(pasteboardWriter: item.url as NSURL)
          dragging.setDraggingFrame(CGRect(x: p.x - 24,
                                           y: p.y - 24,
                                           width: 48,
                                           height: 48),
                                    contents: NSWorkspace.shared.icon(forFile: item.url.path))
          return dragging
        }
        beginDraggingSession(with: carried,
                             event: event,
                             source: self)
      }

      private func pickRange(to index: Int)
      {
        let start = min(anchor ?? index, session.items.count - 1)
        session.pick(session.items[min(start, index) ... max(start, index)].map(\.url))
      }

      // MARK: the menu

      override func rightMouseDown(with event: NSEvent)
      {
        window?.makeFirstResponder(self)
        let point = convert(event.locationInWindow, from: nil)
        let item = index(at: point).map { session.items[$0] }
        if let item, !session.isPicked(item) { session.pick([item.url]) }
        if item == nil { session.pick([]) }

        MenuPanel.show(MenuEntry.menu(entries),
                       at: point,
                       in: self)
      }

      private var entries: [MenuEntry]
      {
        let picked = session.pickedItems
        var entries = picked.count == 1 ? entries(for: picked[0]) : []
        if !picked.isEmpty
        {
          entries += [
            MenuEntry(title: "Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting(picked.map(\.url)) },
            MenuEntry(title: "Move to Trash") { [session] in session.trash(picked) },
            .separator,
          ]
        }
        return entries + [
          MenuEntry(title: "New Folder") { [weak self] in self?.makeFolder() },
          MenuEntry(title: "Refresh") { [session] in session.read() },
        ]
      }

      private func entries(for item: FileItem) -> [MenuEntry]
      {
        let open = MenuEntry(title: item.isFolder ? "Open Folder" : session.request.action) { [weak self] in self?.onOpen(item) }
        let rename = MenuEntry(title: "Rename…") { [weak self] in self?.rename(item) }
        let bookmark = MenuEntry(title: "Add Bookmark")
        { [session] in
          FilePlaces.shared.bookmark(item.url)
          session.onChange()
        }
        return item.isFolder ? [
          open,
          rename,
          bookmark,
        ] : [
          open,
          rename,
        ]
      }

      // MARK: names

      func makeFolder()
      {
        do
        {
          if let made = try session.makeFolder() { rename(made) }
        }
        catch { onFail(error.localizedDescription) }
      }

      /// Puts a text box over a file's name to type a new one in.
      private func rename(_ item: FileItem)
      {
        stopNaming()
        guard let index = session.items.firstIndex(where: { $0.url == item.url }) else { return }

        scrollToVisible(frame(of: index))
        let place = nameBox(in: frame(of: index))
        let box = TextBoxView()
        box.frame = CGRect(x: place.minX - 6,
                           y: place.minY,
                           width: place.width + 6,
                           height: place.height)
        box.field.stringValue = item.url.lastPathComponent
        box.onCommit = { [weak self] in self?.finishNaming($0) }
        box.onCancel = { [weak self] in self?.stopNaming() }
        addSubview(box)
        naming = (item, box)

        window?.makeFirstResponder(box.field)
        let stem = (item.url.lastPathComponent as NSString).deletingPathExtension as NSString
        box.field.currentEditor()?.selectedRange = NSRange(location: 0, length: stem.length)
      }

      private func finishNaming(_ name: String)
      {
        guard let item = naming?.item else { return }

        stopNaming()
        do { try session.rename(item, to: name) }
        catch { onFail(error.localizedDescription) }
      }

      private func stopNaming()
      {
        guard let box = naming?.box else { return }

        // Cleared first, since taking the box away ends its editing.
        naming = nil
        box.removeFromSuperview()
        window?.makeFirstResponder(self)
      }

      // MARK: keys

      override func keyDown(with event: NSEvent)
      {
        if event.modifierFlags.contains(.command) { return commandKey(event) }

        let item = session.pickedItems.first
        switch Int(event.keyCode)
        {
          case 36 where item != nil,
               76 where item != nil: item.map(onOpen)
          case 120 where item != nil: item.map(rename)
          case 51: session.goUp()
          case 126: step(layout == .pictures ? -run : -1)
          case 125: step(layout == .pictures ? run : 1)
          case 123 where layout != .list: step(layout == .pictures ? -1 : -run)
          case 124 where layout != .list: step(layout == .pictures ? 1 : run)
          default: super.keyDown(with: event)
        }
      }

      private func commandKey(_ event: NSEvent)
      {
        switch Int(event.keyCode)
        {
          case 126: session.goUp()
          case 125: session.pickedItems.first.map(onOpen)
          case 0 where session.request.goal == .openMany: session.pick(session.items.filter { !$0.isFolder }.map(\.url))
          default: super.keyDown(with: event)
        }
      }

      private func step(_ by: Int)
      {
        guard !session.items.isEmpty else { return }

        let start = session.items.firstIndex(where: session.isPicked)
        let next = start.map { min(max($0 + by, 0), session.items.count - 1) } ?? 0
        anchor = next
        session.pick([session.items[next].url])
        scrollToVisible(frame(of: next))
      }

      /// Brings the picked file into view, such as the folder just come out of.
      func revealPick()
      {
        if let index = session.items.firstIndex(where: session.isPicked) { scrollToVisible(frame(of: index)) }
      }
    }

    /// The headings over a list of files, which sort it.
    final class FileHeadings: NSView, DrawsWords
    {
      private let session: FileSession

      init(_ session: FileSession)
      {
        self.session = session
        super.init(frame: .zero)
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

      private var places: [(key: FileOrder.Key, frame: CGRect)]
      {
        let ends = FileListView.columns(in: bounds.width)
        func place(from left: CGFloat,
                   to right: CGFloat) -> CGRect
        {
          CGRect(x: left,
                 y: 0,
                 width: right - left,
                 height: bounds.height)
        }

        return [
          (.name, place(from: 0, to: ends.date)),
          (.date, place(from: ends.date, to: ends.size)),
          (.size, place(from: ends.size, to: bounds.width)),
        ]
      }

      var words: [(text: String, frame: CGRect)]
      {
        places.map { ($0.key.rawValue, $0.frame) }
      }

      override func draw(_: NSRect)
      {
        NSColor(srgbRed: 0.2, green: 0.2, blue: 0.2, alpha: 1).setFill()
        bounds.fill()

        for (key, frame) in places
        {
          Box.draw(key.rawValue, in: frame.insetBy(dx: 8, dy: 0))
          if key != .name { drawDivider(at: frame.minX) }
          if key == session.look.order.key { drawArrow(in: frame) }
        }
      }

      private func drawDivider(at x: CGFloat)
      {
        NSColor(white: 0.13, alpha: 1).setFill()
        CGRect(x: x,
               y: 4,
               width: 1,
               height: bounds.height - 8).fill()
      }

      private func drawArrow(in frame: CGRect)
      {
        Box.draw(symbol: session.look.order.isReversed ? "arrowtriangle.up.fill" : "arrowtriangle.down.fill",
                 size: 7,
                 in: CGRect(x: frame.maxX - 18,
                            y: 0,
                            width: 14,
                            height: frame.height))
      }

      /// Sorts by a heading, or turns its order around when it already is the one sorted by.
      override func mouseDown(with event: NSEvent)
      {
        let point = convert(event.locationInWindow, from: nil)
        guard let key = places.first(where: { $0.frame.contains(point) })?.key else { return }

        let order = session.look.order
        session.look.order = FileOrder(key: key, isReversed: order.key == key && !order.isReversed)
      }
    }
  }

  private extension Kraken.FileItem.Kind
  {
    var symbol: String
    {
      switch self
      {
        case .folder: "folder.fill"
        case .scene: "cube.transparent"
        case .picture: "photo"
        case .mesh: "cube"
        case .script: "swift"
        case .sound: "waveform"
        case .other: "doc"
      }
    }

    var tint: NSColor
    {
      switch self
      {
        case .folder: NSColor(white: 0.78, alpha: 1)
        case .scene: NSColor(srgbRed: 0.93, green: 0.62, blue: 0.33, alpha: 1)
        case .picture: NSColor(srgbRed: 0.62, green: 0.78, blue: 0.55, alpha: 1)
        case .mesh: NSColor(srgbRed: 0.45, green: 0.76, blue: 0.68, alpha: 1)
        case .script: NSColor(srgbRed: 0.95, green: 0.45, blue: 0.3, alpha: 1)
        case .sound,
             .other: NSColor(white: 0.62, alpha: 1)
      }
    }
  }

  extension Kraken.FileListView: NSDraggingSource
  {
    func draggingSession(_: NSDraggingSession,
                         sourceOperationMaskFor _: NSDraggingContext) -> NSDragOperation
    {
      .copy
    }
  }
#endif
