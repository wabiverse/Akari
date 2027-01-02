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
    /// Kraken's own window for picking files, which every open, import and save goes through.
    @MainActor
    enum FileBrowser
    {
      private static var window: ToolWindow?

      /// Opens the browser. `done` gets the files that were picked, and never runs when it is closed without a pick.
      ///
      /// Asking for something else while it is open puts the new request in its place.
      static func ask(_ request: FileRequest,
                      then done: @escaping @MainActor ([URL]) -> Void)
      {
        window?.close()

        let view = FileBrowserView(request)
        let shown = ToolWindow(request.title,
                               name: "Kraken.FileBrowser",
                               content: view,
                               size: NSSize(width: 960, height: 560),
                               smallest: NSSize(width: 680, height: 320))
        view.onCancel = { [weak shown] in shown?.close() }
        view.onAccept =
        { [weak shown] files in
          shown?.close()
          // Leaves the click first, since what comes next can ask a question of its own.
          DispatchQueue.main.async { done(files) }
        }
        shown.onClose = { [weak shown] in if window === shown { window = nil } }

        window = shown
        shown.show(over: NSApp.mainWindow)
        view.start()
      }

      /// The same, for a request that only ever picks one file.
      static func askOne(_ request: FileRequest,
                         then done: @escaping @MainActor (URL) -> Void)
      {
        ask(request) { files in files.first.map(done) }
      }
    }

    /// What is in the file browser's window: the places at the side, the files, and the name with its buttons below.
    final class FileBrowserView: NSView
    {
      private let session: FileSession
      private let bar: FileToolbar
      private let list: FileListView
      private let headings: FileHeadings
      private let sidebar: FileSidebar
      private let files = NSScrollView()
      private let places = NSScrollView()

      private let name = TextBoxView()
      private var steppers: [BoxButton] = []
      private var cancel: BoxButton!
      private var accept: BoxButton!

      private var showsOptions = true
      /// Whether the next press writes over the file that already has the name.
      private var overwrites = false

      var onAccept: ([URL]) -> Void = { _ in }
      var onCancel: () -> Void = {}

      private static let sidebarWidth: CGFloat = 212
      private static let optionsWidth: CGFloat = 300
      private static let gap: CGFloat = 8
      private static let warning = NSColor(srgbRed: 0.6, green: 0.2, blue: 0.18, alpha: 1)

      init(_ request: FileRequest)
      {
        session = FileSession(request)
        bar = FileToolbar(session)
        list = FileListView(session)
        headings = FileHeadings(session)
        sidebar = FileSidebar(session)
        super.init(frame: .zero)

        addScrolling(files, list)
        addScrolling(places, sidebar)
        addSubview(headings)
        addSubview(bar)
        addBottom()
        if let options = request.options { addSubview(options) }
        listen()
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

      /// Puts the keyboard where it is wanted first, on the name when saving and on the files otherwise.
      func start()
      {
        refresh()
        guard session.request.isSaving
        else
        {
          window?.makeFirstResponder(list)
          return
        }

        window?.makeFirstResponder(name.field)
        let stem = (name.field.stringValue as NSString).deletingPathExtension as NSString
        name.field.currentEditor()?.selectedRange = NSRange(location: 0, length: stem.length)
      }

      // MARK: building it

      private func addScrolling(_ scroll: NSScrollView,
                                _ view: NSView)
      {
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = view === list
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.documentView = view
        addSubview(scroll)
      }

      private func addBottom()
      {
        if case let .save(suggested) = session.request.goal { name.field.stringValue = suggested }
        name.layer?.backgroundColor = Box.field.cgColor
        name.onChange = { [weak self] _ in self?.nameChanged() }
        name.onReturn = { [weak self] in self?.finish() }
        name.onCancel = { [weak self] in self?.onCancel() }
        addSubview(name)

        steppers = [
          ("minus", "Previous Number", -1),
          ("plus", "Next Number", 1),
        ].map
        { symbol, tip, count in
          let button = BoxButton(symbol: symbol, name: tip) { [weak self] _ in self?.stepName(by: count) }
          button.isPlain = true
          button.isHidden = !session.request.isSaving
          addSubview(button)
          return button
        }

        cancel = BoxButton(title: "Cancel") { [weak self] _ in self?.onCancel() }
        accept = BoxButton(title: session.request.action) { [weak self] _ in self?.finish() }
        accept.isOn = true
        addSubview(cancel)
        addSubview(accept)
      }

      private func listen()
      {
        session.onChange = { [weak self] in self?.refresh() }
        session.onPick = { [weak self] in self?.pickChanged() }
        list.onOpen = { [weak self] in self?.open($0) }
        list.onFail = { [weak self] in self?.say($0) }
        bar.onNewFolder = { [weak self] in self?.list.makeFolder() }
        bar.onOptions =
        { [weak self] shows in
          self?.showsOptions = shows
          self?.needsLayout = true
        }
      }

      private func say(_ problem: String)
      {
        MessageBus.shared.post(.file, problem, level: .warning)
        NSSound.beep()
      }

      // MARK: keeping up

      private func refresh()
      {
        bar.refresh()
        sidebar.refresh()
        needsLayout = true
        layoutSubtreeIfNeeded()
        list.fit()
        list.revealPick()
        headings.needsDisplay = true
        updateAccept()
      }

      /// Shows a picked file's name below. A picked folder leaves the name alone, so a save keeps its own.
      private func pickChanged()
      {
        let picked = session.pickedItems
        let named = picked.filter { $0.isFolder == (session.request.goal == .folder) }
        if named.count == 1 { name.field.stringValue = named[0].url.lastPathComponent }
        else if !session.request.isSaving { name.field.stringValue = named.count > 1 ? "\(named.count) files" : "" }

        nameChanged()
        list.needsDisplay = true
      }

      private func nameChanged()
      {
        overwrites = false
        updateAccept()
      }

      private func stepName(by count: Int)
      {
        name.field.stringValue = FileSession.step(name.field.stringValue, by: count)
        nameChanged()
      }

      /// The file the name stands for, when saving would write over it.
      private var taken: URL?
      {
        guard session.request.isSaving, !typed.isEmpty else { return nil }

        let file = session.file(named: typed)
        return FileManager.default.fileExists(atPath: file.path) ? file : nil
      }

      private var typed: String
      {
        name.field.stringValue.trimmingCharacters(in: .whitespaces)
      }

      private func updateAccept()
      {
        name.layer?.backgroundColor = (taken == nil ? Box.field : Self.warning).cgColor
        accept.title = overwrites ? "Overwrite" : session.request.action
        accept.tint = overwrites ? Self.warning : nil
        accept.isEnabled = session.request.goal == .folder || !typed.isEmpty
      }

      // MARK: finishing

      private func open(_ item: FileItem)
      {
        if item.isFolder { return session.go(to: item.url) }

        // A double click on a file only takes its name when saving, so it can't write over anything by itself.
        guard !session.request.isSaving else { return session.pick([item.url]) }

        accept(session.request.goal == .openMany ? session.pickedItems.map(\.url) : [item.url])
      }

      private func finish()
      {
        switch session.request.goal
        {
          case .save: save()
          case .folder: accept([session.pickedItems.first?.url ?? session.folder])
          case .open,
               .openMany: openPicked()
        }
      }

      private func openPicked()
      {
        let files = session.pickedItems.filter { !$0.isFolder }.map(\.url)
        if files.count > 1 { return accept(files) }
        guard !typed.isEmpty else { return }

        // The name can be typed too, and it can be a folder's.
        guard let item = FileItem(session.file(named: typed)) else { return say("There is no \(typed) here") }

        if item.isFolder { session.go(to: item.url) } else { accept([item.url]) }
      }

      private func save()
      {
        guard !typed.isEmpty else { return }

        let file = session.file(named: typed)
        if let item = FileItem(file), item.isFolder { return session.go(to: file) }

        if taken != nil, !overwrites
        {
          overwrites = true
          return updateAccept()
        }
        accept([file])
      }

      private func accept(_ files: [URL])
      {
        guard let first = files.first else { return }

        let folder = session.request.goal == .folder ? first : first.deletingLastPathComponent()
        FilePlaces.shared.note(folder)
        session.look.folder = folder.path
        onAccept(files)
      }

      // MARK: layout

      override func resizeSubviews(withOldSize _: NSSize)
      {
        needsLayout = true
      }

      override func layout()
      {
        super.layout()

        let gap = Self.gap
        let left = gap + Self.sidebarWidth + gap
        places.frame = CGRect(x: gap,
                              y: 4,
                              width: Self.sidebarWidth,
                              height: bounds.height - 4 - gap)

        let options = showsOptions ? session.request.options : nil
        session.request.options?.isHidden = options == nil
        let right = bounds.width - (options == nil ? 0 : Self.optionsWidth)
        options?.frame = CGRect(x: right,
                                y: 44,
                                width: Self.optionsWidth,
                                height: bounds.height - 88)

        bar.frame = CGRect(x: left,
                           y: 6,
                           width: bounds.width - left - gap,
                           height: Box.height)
        layoutFiles(from: left, to: right)
        layoutBottom(from: left + gap)
      }

      private func layoutFiles(from left: CGFloat,
                               to right: CGFloat)
      {
        let top: CGFloat = 38
        let head: CGFloat = session.look.layout == .list ? 24 : 0
        headings.isHidden = head == 0
        headings.frame = CGRect(x: left,
                                y: top,
                                width: right - left,
                                height: head)
        files.frame = CGRect(x: left,
                             y: top + head,
                             width: right - left,
                             height: max(bounds.height - 40 - top - head, 0))
        list.fit()
        sidebar.arrange()
      }

      private func layoutBottom(from left: CGFloat)
      {
        let y = bounds.height - 32
        let end = bounds.width - Self.gap
        accept.frame = CGRect(x: end - 120,
                              y: y,
                              width: 120,
                              height: Box.height)
        cancel.frame = CGRect(x: end - 248,
                              y: y,
                              width: 120,
                              height: Box.height)
        name.frame = CGRect(x: left,
                            y: y,
                            width: cancel.frame.minX - Self.gap - left,
                            height: Box.height)
        name.trailing = session.request.isSaving ? 44 : 0
        for (i, button) in steppers.enumerated()
        {
          button.frame = CGRect(x: name.frame.maxX - 44 + CGFloat(i) * 21,
                                y: y,
                                width: 21,
                                height: Box.height)
        }
      }

      override func draw(_: NSRect)
      {
        Box.region.setFill()
        bounds.fill()
      }

      // MARK: keys

      override func performKeyEquivalent(with event: NSEvent) -> Bool
      {
        guard event.modifierFlags.contains(.command) else { return super.performKeyEquivalent(with: event) }

        switch event.charactersIgnoringModifiers
        {
          case "[": session.goBack()
          case "]": session.goAhead()
          case "f": window?.makeFirstResponder(bar.search.field)
          case "r": session.read()
          case "w": onCancel()
          default: return super.performKeyEquivalent(with: event)
        }
        return true
      }

      override func cancelOperation(_: Any?)
      {
        onCancel()
      }
    }

    /// The row over the files: the way back, the folder's path, the search and how the files show.
    final class FileToolbar: NSView
    {
      private let session: FileSession
      let search = TextBoxView()
      private let path = TextBoxView()

      private var moves: [BoxButton] = []
      private var newFolder: BoxButton!
      private var layouts: [BoxButton] = []
      private var filters: [BoxButton] = []
      private var options: BoxButton?

      var onNewFolder: () -> Void = {}
      var onOptions: (Bool) -> Void = { _ in }

      private static let button: CGFloat = 26
      private static let gap: CGFloat = 6
      /// The bar takes two rows when it is narrower than this.
      private static let narrow: CGFloat = 520

      static func height(in width: CGFloat) -> CGFloat
      {
        width < narrow ? Box.height * 2 + gap : Box.height
      }

      init(_ session: FileSession)
      {
        self.session = session
        super.init(frame: .zero)

        addMoves()
        addFields()
        addLayouts()
        if session.request.filter != nil { addFilter() }
        if session.request.options != nil { addOptions() }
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

      // MARK: building it

      private func addMoves()
      {
        moves = [
          BoxButton(symbol: "arrow.left", name: "Back") { [session] _ in session.goBack() },
          BoxButton(symbol: "arrow.right", name: "Forward") { [session] _ in session.goAhead() },
          BoxButton(symbol: "arrow.turn.left.up", name: "Parent Folder") { [session] _ in session.goUp() },
          BoxButton(symbol: "arrow.triangle.2.circlepath", name: "Refresh") { [session] _ in session.read() },
        ]
        BoxButton.join(moves)
        newFolder = BoxButton(symbol: "folder.badge.plus",
                              name: "New Folder") { [weak self] _ in self?.onNewFolder() }
        (moves + [newFolder]).forEach(addSubview)
      }

      private func addFields()
      {
        path.onReturn = { [weak self] in self?.goToTyped() }
        search.searching = true
        search.onChange = { [session] in session.search = $0 }
        for box in [
          path,
          search,
        ]
        {
          box.layer?.backgroundColor = Box.field.cgColor
          addSubview(box)
        }
      }

      /// Goes to the folder that was typed, or picks the file when it is one.
      private func goToTyped()
      {
        let typed = (path.field.stringValue as NSString).expandingTildeInPath
        guard let item = FileItem(URL(fileURLWithPath: typed)) else { return showPath() }

        session.go(to: item.isFolder ? item.url : item.url.deletingLastPathComponent())
        if !item.isFolder { session.pick([item.url]) }
      }

      private func addLayouts()
      {
        let symbols: [FilePlaces.Look.Layout: String] = [
          .list: "list.bullet",
          .columns: "rectangle.grid.2x2.fill",
          .pictures: "square.grid.2x2",
        ]
        layouts = FilePlaces.Look.Layout.allCases.map
        { layout in
          BoxButton(symbol: symbols[layout] ?? "",
                    name: layout.rawValue) { [session] _ in session.look.layout = layout }
        }
        layouts.append(BoxButton(symbol: "chevron.down", name: "Display Settings")
        { [weak self] in self?.showMenu(self?.displayEntries ?? [], under: $0) })
        BoxButton.join(layouts)
        layouts.forEach(addSubview)
      }

      private func addFilter()
      {
        filters = [
          BoxButton(symbol: BoxButton.funnel,
                    name: "Filter Files") { [session] _ in session.look.isFiltered.toggle() },
          BoxButton(symbol: "chevron.down", name: "Filter Settings")
          { [weak self] in self?.showMenu(self?.filterEntries ?? [], under: $0) },
        ]
        BoxButton.join(filters)
        filters.forEach(addSubview)
      }

      private func addOptions()
      {
        let button = BoxButton(symbol: "gearshape.fill", name: "Options")
        { [weak self] button in
          button.isOn.toggle()
          self?.onOptions(button.isOn)
        }
        button.isOn = true
        options = button
        addSubview(button)
      }

      // MARK: menus

      private func showMenu(_ entries: [MenuEntry],
                            under button: BoxButton)
      {
        MenuPanel.show(MenuEntry.menu(entries),
                       at: CGPoint(x: 0, y: button.bounds.maxY),
                       in: button)
      }

      private var displayEntries: [MenuEntry]
      {
        let look = session.look
        let sizes = [
          ("Small", 64.0),
          ("Medium", 96),
          ("Large", 160),
          ("Huge", 256),
        ]
        let sorts = FileOrder.Key.allCases.map
        { key in
          MenuEntry(title: key.rawValue, checked: look.order.key == key)
          { [session] in session.look.order.key = key }
        }
        let pictures = sizes.map
        { title, size in
          MenuEntry(title: title, checked: look.pictureSize == size)
          { [session] in session.look.pictureSize = size }
        }
        let reverse = MenuEntry(title: "Reverse", checked: look.order.isReversed)
        { [session] in session.look.order.isReversed.toggle() }

        return [.header("Sort By")] + sorts + [
          reverse,
          .separator,
          .header("Thumbnail Size"),
        ] + pictures
      }

      private var filterEntries: [MenuEntry]
      {
        let look = session.look
        return [
          MenuEntry(title: "Only \(session.request.filter?.title ?? "")", checked: look.isFiltered)
          { [session] in session.look.isFiltered.toggle() },
          MenuEntry(title: "Hidden Files", checked: look.showsHidden)
          { [session] in session.look.showsHidden.toggle() },
        ]
      }

      // MARK: keeping up

      func refresh()
      {
        moves[0].isEnabled = session.canGoBack
        moves[1].isEnabled = session.canGoAhead
        moves[2].isEnabled = session.folder.path != "/"
        for (button, layout) in zip(layouts, FilePlaces.Look.Layout.allCases)
        {
          button.isOn = session.look.layout == layout
        }
        filters.first?.isOn = session.look.isFiltered

        if search.field.stringValue != session.search { search.field.stringValue = session.search }
        if path.field.currentEditor() == nil || !path.isEdited { showPath() }
      }

      private func showPath()
      {
        let folder = session.folder.path
        path.field.stringValue = folder == "/" ? folder : folder + "/"
        path.isEdited = false
      }

      // MARK: layout

      override func resizeSubviews(withOldSize _: NSSize)
      {
        needsLayout = true
      }

      override func layout()
      {
        super.layout()

        let left = place(moves, from: 0)
        newFolder.frame = CGRect(x: left + 8,
                                 y: 0,
                                 width: Self.button,
                                 height: Box.height)

        let start = newFolder.frame.maxX + 8
        if bounds.width < Self.narrow { return layoutNarrow(from: start) }

        let right = placeFromRight()
        let room = right - start - 8
        let searching = min(max(room * 0.28, 90), 180)
        path.frame = CGRect(x: start,
                            y: 0,
                            width: room - searching,
                            height: Box.height)
        search.frame = CGRect(x: right - searching,
                              y: 0,
                              width: searching,
                              height: Box.height)
      }

      /// Gives the path the rest of the first row, and puts the search and the looks under it.
      private func layoutNarrow(from start: CGFloat)
      {
        path.frame = CGRect(x: start,
                            y: 0,
                            width: max(bounds.width - start, 0),
                            height: Box.height)

        let y = Box.height + Self.gap
        let right = placeFromRight(y: y)
        search.frame = CGRect(x: 0,
                              y: y,
                              width: max(right, 0),
                              height: Box.height)
      }

      /// Lines the looks, the filter and the options up from the right, and returns where they start.
      private func placeFromRight(y: CGFloat = 0) -> CGFloat
      {
        var right = bounds.width
        for group in [
          [options].compactMap(\.self),
          filters,
          layouts,
        ] where !group.isEmpty
        {
          right -= CGFloat(group.count) * Self.button
          place(group,
                from: right,
                y: y)
          right -= 8
        }
        return right
      }

      /// Lines buttons up side by side, and returns where they end.
      @discardableResult
      private func place(_ buttons: [BoxButton],
                         from left: CGFloat,
                         y: CGFloat = 0) -> CGFloat
      {
        for (i, button) in buttons.enumerated()
        {
          button.frame = CGRect(x: left + CGFloat(i) * Self.button,
                                y: y,
                                width: Self.button - (i == buttons.count - 1 ? 0 : 1),
                                height: Box.height)
        }
        return left + CGFloat(buttons.count) * Self.button
      }
    }
  }
#endif
