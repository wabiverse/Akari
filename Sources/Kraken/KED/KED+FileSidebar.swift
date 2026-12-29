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
    /// The folders down the side of the file browser, in panels that fold away.
    final class FileSidebar: NSView
    {
      private var panels: [FilePlacesPanel] = []

      init(_ session: FileSession)
      {
        super.init(frame: .zero)

        let places = FilePlaces.shared
        let bookmarks = FilePlacesPanel("Bookmarks", session) { places.bookmarks }
        let recent = FilePlacesPanel("Recent", session) { places.recent }
        bookmarks.addBookmarking()
        recent.addClearing()
        panels = [
          bookmarks,
          FilePlacesPanel("System", session) { places.system },
          FilePlacesPanel("Volumes", session) { places.volumes },
          recent,
        ]
        for panel in panels
        {
          panel.onResize = { [weak self] in self?.arrange() }
          addSubview(panel)
        }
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

      /// Reads the places again and stacks the panels.
      func refresh()
      {
        panels.forEach { $0.refresh() }
        arrange()
      }

      func arrange()
      {
        let sight = enclosingScrollView?.contentSize ?? bounds.size
        var y: CGFloat = 0
        for panel in panels
        {
          panel.frame = CGRect(x: 0,
                               y: y,
                               width: sight.width,
                               height: panel.height)
          panel.arrange()
          y += panel.height + 3
        }
        setFrameSize(CGSize(width: sight.width, height: max(y, sight.height)))
      }
    }

    /// One panel of folders, with a search that stays folded away until its triangle is clicked.
    final class FilePlacesPanel: NSView, DrawsWords
    {
      private let title: String
      private let session: FileSession
      private let source: () -> [FilePlace]
      private var places: [FilePlace] = []

      private var isFolded = false
      private var isSearching = false
      private var isInverted = false
      private var isSorted = false
      private var isReversed = false
      private var hovered: Int?

      private let search = TextBoxView()
      private var tools: [BoxButton] = []
      private var bookmark: BoxButton?
      private var more: BoxButton?

      var onResize: () -> Void = {}

      private static let header: CGFloat = 24
      private static let row: CGFloat = 20
      private static let foot: CGFloat = 14
      private static let inset: CGFloat = 8

      init(_ title: String,
           _ session: FileSession,
           _ source: @escaping () -> [FilePlace])
      {
        self.title = title
        self.session = session
        self.source = source
        super.init(frame: .zero)

        search.searching = true
        search.onChange = { [weak self] _ in self?.changed() }
        addSubview(search)
        addTools()
        refresh()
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

      // MARK: its buttons

      private func addTools()
      {
        let invert = BoxButton(symbol: "arrow.left.arrow.right", name: "Invert the Search")
        { [weak self] button in
          button.isOn.toggle()
          self?.isInverted = button.isOn
          self?.changed()
        }
        let sort = BoxButton(symbol: "textformat", name: "Sort by Name")
        { [weak self] button in
          button.isOn.toggle()
          self?.isSorted = button.isOn
          self?.changed()
        }
        let reverse = BoxButton(symbol: "arrow.down", name: "Reverse the Order")
        { [weak self] button in
          self?.isReversed.toggle()
          button.symbol = self?.isReversed == true ? "arrow.up" : "arrow.down"
          self?.changed()
        }

        BoxButton.join([
          sort,
          reverse,
        ])
        tools = [
          invert,
          sort,
          reverse,
        ]
        tools.forEach(addSubview)
      }

      /// Gives the panel a button that bookmarks the folder being shown.
      func addBookmarking()
      {
        let button = BoxButton(title: "Add Bookmark", symbol: "plus")
        { [weak self, session] _ in
          FilePlaces.shared.bookmark(session.folder)
          self?.changed()
        }
        bookmark = button
        addSubview(button)
      }

      /// Gives the panel a menu that empties it.
      func addClearing()
      {
        let button = BoxButton(symbol: "chevron.down", name: "Recent Folders")
        { [weak self] button in
          let clear = MenuEntry(title: "Clear Recent Folders")
          {
            FilePlaces.shared.clearRecent()
            self?.changed()
          }
          MenuPanel.show(MenuEntry.menu([clear]),
                         at: CGPoint(x: 0, y: button.bounds.maxY),
                         in: button)
        }
        more = button
        addSubview(button)
      }

      // MARK: what it lists

      private func changed()
      {
        refresh()
        onResize()
      }

      func refresh()
      {
        let text = isSearching ? search.field.stringValue : ""
        places = source().filter { text.isEmpty || $0.name.localizedCaseInsensitiveContains(text) != isInverted }
        if isSorted { places.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending } }
        if isReversed { places.reverse() }
        needsDisplay = true
      }

      // MARK: where everything goes

      /// Bookmarks only show a list once there are some.
      private var showsList: Bool
      {
        !isFolded && (bookmark == nil
          || !places.isEmpty
          || isSearching)
      }

      var height: CGFloat
      {
        guard !isFolded else { return Self.header }

        let button: CGFloat = bookmark == nil ? 0 : 28
        return Self.header + button + (showsList ? list.height + Self.inset : 0)
      }

      private var list: CGRect
      {
        let rows = CGFloat(max(places.count, 1)) * Self.row
        return CGRect(x: Self.inset,
                      y: Self.header,
                      width: bounds.width - Self.inset * 2 - (more == nil ? 0 : 28),
                      height: 4 + rows + Self.foot + (isSearching ? 28 : 0))
      }

      private func frame(of index: Int) -> CGRect
      {
        CGRect(x: list.minX,
               y: list.minY + 4 + CGFloat(index) * Self.row,
               width: list.width,
               height: Self.row)
      }

      /// The strip under the folders, with the triangle that opens the search.
      private var foot: CGRect
      {
        CGRect(x: list.minX,
               y: frame(of: max(places.count, 1)).minY,
               width: list.width,
               height: Self.foot)
      }

      func arrange()
      {
        bookmark?.isHidden = isFolded
        more?.isHidden = isFolded
        ([search] + tools).forEach { $0.isHidden = !showsList || !isSearching }

        bookmark?.frame = CGRect(x: Self.inset,
                                 y: height - 26,
                                 width: bounds.width - Self.inset * 2,
                                 height: 18)
        more?.frame = CGRect(x: bounds.width - Self.inset - 20,
                             y: Self.header,
                             width: 20,
                             height: 20)
        arrangeSearch(in: CGRect(x: list.minX + 4,
                                 y: foot.maxY + 4,
                                 width: list.width - 8,
                                 height: 20))
        needsDisplay = true
      }

      private func arrangeSearch(in row: CGRect)
      {
        let ends: [CGFloat] = [
          68,
          40,
          20,
        ]
        for (tool, end) in zip(tools, ends)
        {
          tool.frame = CGRect(x: row.maxX - end,
                              y: row.minY,
                              width: 20,
                              height: row.height)
        }
        search.frame = CGRect(x: row.minX,
                              y: row.minY,
                              width: row.width - 70,
                              height: row.height)
      }

      // MARK: drawing

      override func draw(_: NSRect)
      {
        Box.panel.setFill()
        NSBezierPath(roundedRect: bounds,
                     xRadius: Box.radius,
                     yRadius: Box.radius).fill()

        Box.draw(symbol: isFolded ? "chevron.right" : "chevron.down",
                 size: 8,
                 in: CGRect(x: 4,
                            y: 0,
                            width: 16,
                            height: Self.header))
        Box.draw(title, in: CGRect(x: 22,
                                   y: 0,
                                   width: bounds.width - 30,
                                   height: Self.header))
        if showsList { drawList() }
      }

      private func drawList()
      {
        Box.inset.setFill()
        NSBezierPath(roundedRect: list,
                     xRadius: Box.radius,
                     yRadius: Box.radius).fill()

        for index in places.indices
        {
          draw(places[index], at: index)
        }
        Box.draw(symbol: isSearching ? "arrowtriangle.down.fill" : "arrowtriangle.right.fill",
                 size: 7,
                 in: CGRect(x: foot.minX + 4,
                            y: foot.minY,
                            width: 14,
                            height: foot.height))
      }

      private func draw(_ place: FilePlace,
                        at index: Int)
      {
        let box = frame(of: index)
        let isHere = place.url == session.folder.standardizedFileURL
        if isHere || hovered == index
        {
          (isHere ? Box.accent : NSColor(white: 1, alpha: 0.07)).setFill()
          NSBezierPath(roundedRect: box.insetBy(dx: 3, dy: 0),
                       xRadius: 3,
                       yRadius: 3).fill()
        }

        Box.draw(symbol: place.symbol,
                 color: NSColor(white: 0.8, alpha: 1),
                 in: CGRect(x: box.minX + 6,
                            y: box.minY,
                            width: 20,
                            height: box.height))
        Box.draw(place.name,
                 in: CGRect(x: box.minX + 32,
                            y: box.minY,
                            width: box.width - 40,
                            height: box.height))
      }

      var words: [(text: String, frame: CGRect)]
      {
        let heading = (title, CGRect(x: 0,
                                     y: 0,
                                     width: bounds.width,
                                     height: Self.header))
        guard showsList else { return [heading] }

        let triangle = ("\(title) Search", CGRect(x: foot.minX + 2,
                                                  y: foot.minY,
                                                  width: 18,
                                                  height: foot.height))
        return [
          heading,
          triangle,
        ] + places.indices.map { (places[$0].name, frame(of: $0)) }
      }

      // MARK: the pointer

      override func updateTrackingAreas()
      {
        super.updateTrackingAreas()
        trackPointer()
      }

      private func index(at event: NSEvent) -> Int?
      {
        let point = convert(event.locationInWindow, from: nil)
        return showsList ? places.indices.first { frame(of: $0).contains(point) } : nil
      }

      override func mouseMoved(with event: NSEvent)
      {
        hovered = index(at: event)
        needsDisplay = true
      }

      override func mouseExited(with _: NSEvent)
      {
        hovered = nil
        needsDisplay = true
      }

      override func mouseDown(with event: NSEvent)
      {
        let point = convert(event.locationInWindow, from: nil)
        if let index = index(at: event) { return session.go(to: places[index].url) }

        if point.y < Self.header { isFolded.toggle() }
        else if showsList, foot.contains(point) { isSearching.toggle() }
        else { return }

        changed()
      }

      override func rightMouseDown(with event: NSEvent)
      {
        guard let index = index(at: event) else { return }

        let folder = places[index].url
        let show = MenuEntry(title: "Show in Finder") { NSWorkspace.shared.open(folder) }
        MenuPanel.show(MenuEntry.menu(entries(for: folder) + [show]),
                       at: convert(event.locationInWindow, from: nil),
                       in: self)
      }

      private func entries(for folder: URL) -> [MenuEntry]
      {
        let places = FilePlaces.shared
        func entry(_ title: String,
                   _ change: @escaping () -> Void) -> MenuEntry
        {
          MenuEntry(title: title)
          { [session] in
            change()
            session.onChange()
          }
        }

        guard bookmark != nil else { return [entry("Add Bookmark") { places.bookmark(folder) }] }

        return [
          entry("Move Up") { places.moveBookmark(folder, by: -1) },
          entry("Move Down") { places.moveBookmark(folder, by: 1) },
          entry("Remove Bookmark") { places.removeBookmark(folder) },
        ]
      }
    }
  }
#endif
