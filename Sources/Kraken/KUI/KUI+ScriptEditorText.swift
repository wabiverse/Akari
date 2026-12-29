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
  import Foundation

  extension Kraken
  {
    /// The text of a script or of a node's code, with its line numbers and hint line. It is native for the caret and the
    /// keys.
    ///
    /// It colors swift like the console, asks the language server for completions after a dot or a few letters,
    /// and underlines what the server reports once typing pauses.
    final class ScriptEditorSurface: NSView, Dismantling
    {
      private let script: any CodeDocument
      private let text = ScriptEditorText()
      /// Every editor that is open, so each area showing the same script shares its text.
      static let open = NSHashTable<ScriptEditorSurface>.weakObjects()
      private let scroll = NSScrollView()
      private let hint = NSTextField(labelWithString: "")
      private let list = SwiftCompletionList()

      /// The diagnostics on screen, which wait until typing pauses.
      private var diagnostics: [SwiftLanguageServer.Diagnostic] = []
      /// What the language server last reported.
      private var reported: [SwiftLanguageServer.Diagnostic] = []
      private var settling: Task<Void, Never>?
      private var asking: Task<Void, Never>?
      private var lastEdit = ContinuousClock.now

      /// How long typing has to pause before errors show, so half typed code isn't flagged.
      private static let settle = Duration.seconds(1.5)
      private static let gutter = 40.0
      private static let hintHeight = 18.0

      private static let base: [NSAttributedString.Key: Any] = [
        .font: Synthwave.font,
        .foregroundColor: Synthwave.text,
      ]

      override var isFlipped: Bool
      {
        true
      }

      init(script: any CodeDocument)
      {
        self.script = script
        super.init(frame: .zero)
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(left),
                                               name: NSText.didEndEditingNotification,
                                               object: text)

        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(scrolled),
                                               name: NSView.boundsDidChangeNotification,
                                               object: scroll.contentView)

        text.surface = self
        text.drawsBackground = false
        text.isRichText = false
        text.isEditable = true
        text.isSelectable = true
        text.allowsUndo = true
        text.font = Synthwave.font
        text.textColor = Synthwave.text
        text.insertionPointColor = Synthwave.pink
        text.typingAttributes = Self.base
        text.selectedTextAttributes = [
          .backgroundColor: Synthwave.violet.withAlphaComponent(0.35),
        ]
        text.isAutomaticQuoteSubstitutionEnabled = false
        text.isAutomaticDashSubstitutionEnabled = false
        text.isAutomaticTextReplacementEnabled = false
        text.isAutomaticSpellingCorrectionEnabled = false
        text.isContinuousSpellCheckingEnabled = false
        text.usesFindBar = true
        text.isIncrementalSearchingEnabled = true
        text.isVerticallyResizable = true
        text.isHorizontallyResizable = false
        text.autoresizingMask = .width
        text.textContainer?.widthTracksTextView = true
        text.textContainer?.lineFragmentPadding = 0
        text.textContainerInset = NSSize(width: 0, height: 6)
        scroll.documentView = text
        addSubview(scroll)

        hint.font = Synthwave.font
        hint.textColor = Synthwave.dim
        hint.lineBreakMode = .byTruncatingTail
        addSubview(hint)

        list.isHidden = true
        list.picked = { [weak self] in self?.accept($0) }
        addSubview(list)

        // A second editor on the same script shows the same text, and an edit in one shows in both.
        let shown = Self.open.allObjects.first { $0.script === script }
        Self.open.add(self)
        if let storage = shown?.text.textStorage { text.layoutManager?.replaceTextStorage(storage) }
        else { load(script.text) }

        script.onText =
        { [weak script] source in
          for surface in Self.open.allObjects where surface.script === script
          {
            surface.load(source)
          }
        }
        script.onDiagnostics =
        { [weak script] diagnostics in
          for surface in Self.open.allObjects where surface.script === script
          {
            surface.reported = diagnostics
            surface.reveal()
          }
        }
      }

      @available(*, unavailable)
      required init?(coder _: NSCoder)
      {
        fatalError("init(coder:) has not been implemented")
      }

      func dismantle()
      {
        asking?.cancel()
        settling?.cancel()
        NotificationCenter.default.removeObserver(self)
        Self.open.remove(self)
        guard !Self.open.allObjects.contains(where: { $0.script === script }) else { return }

        script.onText = { _ in }
        script.onDiagnostics = { _ in }
      }

      override func viewDidMoveToWindow()
      {
        super.viewDidMoveToWindow()

        // the code of a node shows up when the node is picked, and the keys still belong to the canvas then
        if script.isFile { window?.makeFirstResponder(text) }
      }

      /// Whether the caret is in this text.
      var isEditing: Bool
      {
        window != nil && window?.firstResponder === text
      }

      @objc private func left()
      {
        list.isHidden = true
        script.left()
      }

      // MARK: layout and drawing

      /// The area resizes this view by its frame alone, which never asks for a layout on its own.
      override func setFrameSize(_ size: NSSize)
      {
        super.setFrameSize(size)
        needsLayout = true
        needsDisplay = true
      }

      override func layout()
      {
        super.layout()

        let width = bounds.width
        scroll.frame = NSRect(x: Self.gutter,
                              y: 0,
                              width: max(width - Self.gutter, 0),
                              height: max(bounds.height - Self.hintHeight, 0))
        // short code still fills the box, so that a click under its last line lands in it
        text.minSize = scroll.contentSize
        text.sizeToFit()
        hint.frame = NSRect(x: Self.gutter,
                            y: bounds.height - Self.hintHeight + 1,
                            width: max(width - Self.gutter - 8, 0),
                            height: Self.hintHeight - 3)
        placeList()
      }

      @objc private func scrolled()
      {
        needsDisplay = true
        placeList()
      }

      /// The background, the hint strip and the line numbers beside the visible lines.
      override func draw(_: NSRect)
      {
        Synthwave.background.setFill()
        bounds.fill()

        let strip = bounds.height - Self.hintHeight
        Synthwave.field.setFill()
        NSRect(x: 0,
               y: strip,
               width: bounds.width,
               height: Self.hintHeight).fill()

        guard let manager = text.layoutManager,
              let container = text.textContainer else { return }

        let visible = scroll.contentView.bounds
        let glyphs = manager.glyphRange(forBoundingRect: visible, in: container)
        let source = text.string as NSString
        let errors = Set(diagnostics.filter(\.isError).map(\.line))
        let warnings = Set(diagnostics.filter { !$0.isError }.map(\.line))
        var line = source.substring(to: manager.characterIndexForGlyph(at: glyphs.location))
          .reduce(0) { $1 == "\n" ? $0 + 1 : $0 }
        var glyph = glyphs.location

        NSGraphicsContext.saveGraphicsState()
        NSRect(x: 0,
               y: 0,
               width: Self.gutter,
               height: strip).clip()
        while glyph < NSMaxRange(glyphs)
        {
          let character = manager.characterIndexForGlyph(at: glyph)
          let lineRange = source.lineRange(for: NSRange(location: character, length: 0))
          let spot = manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
          let y = spot.minY + text.textContainerInset.height - visible.minY

          let color = errors.contains(line) ? Synthwave.red : warnings.contains(line) ? Synthwave.gold : Synthwave.comment
          let number = NSAttributedString(string: "\(line + 1)", attributes: [
            .font: Synthwave.font,
            .foregroundColor: color,
          ])
          number.draw(at: NSPoint(x: Self.gutter - 10 - number.size().width, y: y))

          line += 1
          let next = manager.glyphIndexForCharacter(at: NSMaxRange(lineRange))
          guard next > glyph else { break }

          glyph = next
        }
        NSGraphicsContext.restoreGraphicsState()
      }

      // MARK: the text

      /// Puts a whole new text in place, such as a script that was opened or followed from the stage.
      private func load(_ source: String)
      {
        text.string = source
        text.setSelectedRange(NSRange(location: 0, length: 0))
        text.scrollToBeginningOfDocument(nil)
        diagnostics.removeAll()
        reported.removeAll()
        highlight()
        needsDisplay = true
      }

      func changed()
      {
        // Errors step aside while typing and come back once it pauses.
        lastEdit = .now
        diagnostics.removeAll()
        reveal()
        highlight()
        needsDisplay = true
        script.changed(text.string)
        refreshList()
      }

      /// Shows the reported diagnostics once typing has paused long enough.
      private func reveal()
      {
        settling?.cancel()
        let deadline = lastEdit + Self.settle
        settling = Task
        { [weak self] in
          try? await Task.sleep(until: deadline)
          guard let self, !Task.isCancelled else { return }

          diagnostics = reported
          highlight()
          needsDisplay = true
        }
      }

      /// Colors the text and underlines what the language server reported.
      private func highlight()
      {
        guard let storage = text.textStorage, !text.hasMarkedText() else { return }

        storage.beginEditing()
        storage.setAttributes(Self.base, range: NSRange(location: 0, length: storage.length))
        SwiftHighlight.color(storage,
                             source: text.string)
        for diagnostic in diagnostics
        {
          guard let range = range(line: diagnostic.line,
                                  columns: diagnostic.range) else { continue }

          storage.addAttributes([
            .underlineStyle: NSUnderlineStyle.single.rawValue | NSUnderlineStyle.patternDot.rawValue,
            .underlineColor: diagnostic.isError ? Synthwave.red : Synthwave.gold,
          ], range: range)
        }
        storage.endEditing()
        showHint()
      }

      /// The diagnostic on the caret line, or the first one.
      private func showHint()
      {
        if let diagnostic = diagnostics.first(where: { $0.line == caret.line }) ?? diagnostics.first
        {
          hint.attributedStringValue = NSAttributedString(string: "\(diagnostic.line + 1): \(diagnostic.message)", attributes: [
            .font: Synthwave.font,
            .foregroundColor: diagnostic.isError ? Synthwave.red : Synthwave.gold,
          ])
          return
        }

        hint.stringValue = ""
      }

      /// The text range of utf16 columns on a line.
      private func range(line: Int,
                         columns: Range<Int>) -> NSRange?
      {
        let source = text.string as NSString
        var start = 0
        for _ in 0 ..< line
        {
          let next = source.range(of: "\n", range: NSRange(location: start, length: source.length - start))
          guard next.location != NSNotFound else { return nil }

          start = next.location + 1
        }

        let end = source.range(of: "\n", range: NSRange(location: start, length: source.length - start))
        let lineEnd = end.location == NSNotFound ? source.length : end.location
        let lower = min(start + columns.lowerBound, lineEnd)
        let upper = min(max(start + columns.upperBound, lower + 1), max(lineEnd, lower))
        return upper > lower ? NSRange(location: lower, length: upper - lower) : nil
      }

      /// Where the caret's line starts, and its number.
      private var lineStart: (start: Int, line: Int)
      {
        let source = text.string as NSString
        let location = text.selectedRange().location
        let before = source.substring(to: location)
        let start = (before as NSString).range(of: "\n", options: .backwards)
        return (start.location == NSNotFound ? 0 : start.location + 1, before.reduce(0) { $1 == "\n" ? $0 + 1 : $0 })
      }

      /// The line and utf16 column of the caret.
      private var caret: (line: Int, column: Int)
      {
        let place = lineStart
        return (place.line, text.selectedRange().location - place.start)
      }

      private var lineBeforeCaret: String
      {
        let start = lineStart.start
        return (text.string as NSString).substring(with: NSRange(location: start,
                                                                 length: text.selectedRange().location - start))
      }

      /// The identifier that ends at the caret.
      private var currentWord: String
      {
        String(lineBeforeCaret.reversed().prefix { $0.isLetter || $0.isNumber || $0 == "_" }.reversed())
      }

      // MARK: keys

      /// Whether the script is running, for the status bar.
      var running: Bool
      {
        script.isRunning
      }

      /// Whether this edits a script on disk rather than the code of a node.
      var isFile: Bool
      {
        script.isFile
      }

      /// The shortcuts the editor answers before the text view does.
      func key(_ event: NSEvent) -> Bool
      {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let key = (event.charactersIgnoringModifiers ?? "").lowercased()
        let commandOption: NSEvent.ModifierFlags = [.command, .option]
        let commandShift: NSEvent.ModifierFlags = [.command, .shift]

        switch (flags, key)
        {
          case (.command, "s") where script.isFile:
            script.save()
          case (.command, "r") where script.isFile:
            script.run()
          case (.command, ".") where script.isFile:
            script.halt()
          case (.command, "\r") where !script.isFile:
            list.isHidden = true
            script.run()
          case (.control, " "):
            complete()
          case (.command, "f"):
            find(.showFindInterface)
          case (commandOption, "f"):
            find(.showReplaceInterface)
          case (.command, "g"):
            find(.nextMatch)
          case (commandShift, "g"):
            find(.previousMatch)
          case (.command, "e"):
            find(.setSearchString)
          case (.command, "/"):
            editLines(Self.toggledComment)
          case (.command, "]"):
            indent(by: 1)
          case (.command, "["):
            indent(by: -1)
          case (.command, "d"):
            duplicateLines()
          case (commandShift, "k"):
            deleteLines()
          case (commandOption, "["):
            moveLines(down: false)
          case (commandOption, "]"):
            moveLines(down: true)
          default:
            return false
        }
        return true
      }

      /// The right-click menu commands and their keys.
      func menuEntries() -> [MenuEntry]
      {
        let text = text
        let entries: [MenuEntry] = [
          MenuEntry("Cut", "x", .command) { text.cut(nil) },
          MenuEntry("Copy", "c", .command) { text.copy(nil) },
          MenuEntry("Paste", "v", .command) { text.paste(nil) },
          MenuEntry("Select All", "a", .command) { text.selectAll(nil) },
          .separator,
          MenuEntry("Find…", "f", .command) { [weak self] in self?.find(.showFindInterface) },
          MenuEntry("Find and Replace…", "f", [.command, .option])
          { [weak self] in
            self?.find(.showReplaceInterface)
          },
          MenuEntry("Find Selection", "e", .command) { [weak self] in self?.find(.setSearchString) },
          MenuEntry("Add Next Match", "e", [.command, .option]) { text.selectNextMatch() },
          .separator,
          MenuEntry("Toggle Comment", "/", .command) { [weak self] in self?.editLines(Self.toggledComment) },
          MenuEntry("Indent", "]", .command) { [weak self] in self?.indent(by: 1) },
          MenuEntry("Outdent", "[", .command) { [weak self] in self?.indent(by: -1) },
          MenuEntry("Duplicate Line", "d", .command) { [weak self] in self?.duplicateLines() },
          MenuEntry("Delete Line", "k", [.command, .shift]) { [weak self] in self?.deleteLines() },
          MenuEntry("Move Line Up", "[", [.command, .option]) { [weak self] in self?.moveLines(down: false) },
          MenuEntry("Move Line Down", "]", [.command, .option]) { [weak self] in self?.moveLines(down: true) },
          .separator,
          MenuEntry(title: "Complete", shortcut: "⌃Space") { [weak self] in self?.complete() },
        ]
        guard script.isFile
        else
        {
          return entries + [MenuEntry(title: "Run",
                                      shortcut: "⌘⏎") { [weak self] in self?.script.run() }]
        }

        return entries + [
          MenuEntry("Save", "s", .command) { [weak self] in self?.script.save() },
          MenuEntry("Run", "r", .command) { [weak self] in self?.script.run() },
        ]
      }

      // MARK: find and lines

      private func find(_ action: NSTextFinder.Action)
      {
        let item = NSMenuItem()
        item.tag = action.rawValue
        text.performTextFinderAction(item)
      }

      /// The full lines the selection covers, without the last newline.
      private var selectedLines: NSRange
      {
        let source = text.string as NSString
        let range = source.lineRange(for: text.selectedRange())
        let ends = range.length > 0 && source.character(at: NSMaxRange(range) - 1) == 10
        return NSRange(location: range.location, length: range.length - (ends ? 1 : 0))
      }

      /// Replaces the selected lines in one undo step and selects them.
      private func replaceLines(_ range: NSRange,
                                with lines: String,
                                selecting selection: NSRange? = nil)
      {
        text.insertText(lines, replacementRange: range)
        text.setSelectedRange(selection ?? NSRange(location: range.location,
                                                   length: (lines as NSString).length))
        asking?.cancel()
        list.isHidden = true
      }

      private func editLines(_ change: ([String]) -> [String])
      {
        let range = selectedLines
        let lines = change((text.string as NSString).substring(with: range).components(separatedBy: "\n"))
        replaceLines(range, with: lines.joined(separator: "\n"))
      }

      /// Deletes the selected lines.
      private func deleteLines()
      {
        let source = text.string as NSString
        var range = selectedLines
        if NSMaxRange(range) < source.length
        {
          range.length += 1
        }
        else if range.location > 0
        {
          range = NSRange(location: range.location - 1, length: range.length + 1)
        }
        replaceLines(range,
                     with: "",
                     selecting: NSRange(location: range.location, length: 0))
      }

      /// Indents or outdents the selected lines.
      private func indent(by steps: Int)
      {
        if steps > 0
        {
          editLines { lines in lines.map { line in line.isEmpty ? line : "  " + line } }
        }
        else
        {
          editLines { lines in lines.map { line in String(line.dropFirst(min(2, line.prefix { $0 == " " }.count))) } }
        }
      }

      /// Comments the lines out, or back in when they all are.
      private static func toggledComment(_ lines: [String]) -> [String]
      {
        let filled = lines.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard !filled.isEmpty else { return lines }

        if filled.allSatisfy({ $0.trimmingCharacters(in: .whitespaces).hasPrefix("//") })
        {
          return lines.map
          { line in
            guard let slashes = line.range(of: "//") else { return line }

            let after = line[slashes.upperBound...]
            return String(line[..<slashes.lowerBound]) + String(after.hasPrefix(" ") ? after.dropFirst() : after)
          }
        }

        let indent = filled.map { $0.prefix { $0 == " " }.count }.min() ?? 0
        return lines.map
        { line in
          guard !line.trimmingCharacters(in: .whitespaces).isEmpty else { return line }

          return String(line.prefix(indent)) + "// " + line.dropFirst(indent)
        }
      }

      private func duplicateLines()
      {
        let range = selectedLines
        let lines = (text.string as NSString).substring(with: range)
        let length = (lines as NSString).length
        replaceLines(NSRange(location: NSMaxRange(range), length: 0),
                     with: "\n" + lines,
                     selecting: NSRange(location: NSMaxRange(range) + 1, length: length))
      }

      /// Moves the selected lines up or down one line.
      private func moveLines(down: Bool)
      {
        let source = text.string as NSString
        let range = selectedLines
        let lines = source.substring(with: range)
        let length = (lines as NSString).length

        if down
        {
          guard NSMaxRange(range) < source.length else { return }

          let next = source.lineRange(for: NSRange(location: NSMaxRange(range) + 1, length: 0))
          let below = source.substring(with: next).trimmingCharacters(in: .newlines)
          let swapped = NSRange(location: range.location,
                                length: range.length + 1 + (below as NSString).length)
          replaceLines(swapped,
                       with: below + "\n" + lines,
                       selecting: NSRange(location: range.location + (below as NSString).length + 1,
                                          length: length))
        }
        else
        {
          guard range.location > 0 else { return }

          let previous = source.lineRange(for: NSRange(location: range.location - 1, length: 0))
          let above = source.substring(with: previous).trimmingCharacters(in: .newlines)
          let swapped = NSRange(location: previous.location, length: NSMaxRange(range) - previous.location)
          replaceLines(swapped,
                       with: lines + "\n" + above,
                       selecting: NSRange(location: previous.location, length: length))
        }
      }

      /// Handles the editing commands the editor gives a meaning to, and leaves the rest to the text view.
      func perform(_ command: Selector) -> Bool
      {
        switch command
        {
          case #selector(NSResponder.insertNewline(_:)):
            if !list.isHidden
            {
              accept(list.selected)
              return true
            }
            newline()
            return true
          case #selector(NSResponder.insertTab(_:)):
            if !list.isHidden
            {
              accept(list.selected)
              return true
            }
            if currentWord.isEmpty, !lineBeforeCaret.hasSuffix(".")
            {
              text.insertText("  ", replacementRange: text.selectedRange())
              return true
            }
            complete()
            return true
          case #selector(NSResponder.moveUp(_:)):
            guard !list.isHidden else { return false }

            list.move(-1)
            return true
          case #selector(NSResponder.moveDown(_:)):
            guard !list.isHidden else { return false }

            list.move(1)
            return true
          case #selector(NSResponder.cancelOperation(_:)):
            guard !list.isHidden else { return false }

            list.isHidden = true
            return true
          default:
            return false
        }
      }

      /// Takes a step of indent back when a closing bracket is typed on a line of only spaces.
      func outdent()
      {
        let caret = text.selectedRange()
        let line = lineBeforeCaret
        guard caret.length == 0, line.count >= 2, line.allSatisfy({ $0 == " " }) else { return }

        text.insertText("", replacementRange: NSRange(location: caret.location - 2, length: 2))
      }

      /// Breaks the line and keeps its indent, going one step deeper after an opening bracket.
      private func newline()
      {
        let line = lineBeforeCaret
        var indent = String(line.prefix { $0 == " " })
        if line.trimmingCharacters(in: .whitespaces).last.map({ "{([".contains($0) }) == true { indent += "  " }

        text.insertText("\n" + indent, replacementRange: text.selectedRange())
      }

      // MARK: completions

      /// Asks the language server what fits at the caret and opens the list.
      private func complete()
      {
        ask(after: .zero)
      }

      /// Keeps an open list up to date while typing, and opens one after a dot or a few letters.
      private func refreshList()
      {
        guard lineBeforeCaret.hasSuffix(".") || currentWord.count >= 2
        else
        {
          asking?.cancel()
          list.isHidden = true
          return
        }

        ask(after: .milliseconds(120))
      }

      private func ask(after pause: Duration)
      {
        asking?.cancel()
        let place = caret
        asking = Task
        { [weak self] in
          if pause > .zero { try? await Task.sleep(for: pause) }
          guard let self, !Task.isCancelled else { return }

          let found = await script.completions(line: place.line,
                                               column: place.column)
          guard !Task.isCancelled, caret == place else { return }

          show(found)
        }
      }

      private func show(_ completions: [SwiftLanguageServer.Completion])
      {
        let word = currentWord
        let typed = word.lowercased()
        let fitting = typed.isEmpty ? completions : completions.filter { $0.label.lowercased().hasPrefix(typed) }
        let sorted = fitting.isEmpty ? completions : fitting
        guard !sorted.isEmpty, !(sorted.count == 1 && sorted[0].label == word)
        else
        {
          list.isHidden = true
          return
        }

        list.show(Array(sorted.prefix(60)))
        list.isHidden = false
        placeList()
      }

      /// Places the list just below the caret, or above it near the bottom.
      private func placeList()
      {
        guard !list.isHidden,
              let manager = text.layoutManager,
              let container = text.textContainer else { return }

        let glyph = manager.glyphIndexForCharacter(at: max(text.selectedRange().location - currentWord.utf16.count, 0))
        let spot = manager.boundingRect(forGlyphRange: NSRange(location: glyph, length: 0), in: container)
        let top = convert(NSPoint(x: spot.minX, y: spot.minY + text.textContainerInset.height), from: text)
        let below = top.y + spot.height + 4
        let under = bounds.height - Self.hintHeight - below
        let over = top.y - 8

        // in a small editor the list takes the roomier side of the caret's line and never covers the line
        list.fit(width: bounds.width - 8, height: max(under, over))
        let size = list.fittingSize
        let y = size.height <= under ? below : max(top.y - size.height - 4, 4)
        list.frame = NSRect(x: min(max(top.x - 22, 4), max(bounds.width - size.width - 4, 4)),
                            y: y,
                            width: size.width,
                            height: size.height)
      }

      /// Puts a completion in place of the word at the caret and selects its first placeholder.
      private func accept(_ completion: SwiftLanguageServer.Completion?)
      {
        guard let completion else { return }

        list.isHidden = true
        let start = lineStart.start
        let caret = text.selectedRange().location
        let replaced = if let columns = completion.replaces
        {
          NSRange(location: start + columns.lowerBound,
                  length: max(caret - start - columns.lowerBound, 0))
        }
        else
        {
          NSRange(location: caret - currentWord.utf16.count, length: currentWord.utf16.count)
        }

        let (inserted, placeholder) = SwiftConsoleSurface.expand(completion.insertText)
        text.insertText(inserted, replacementRange: replaced)
        if let placeholder
        {
          text.setSelectedRange(NSRange(location: replaced.location + placeholder.location,
                                        length: placeholder.length))
        }
      }
    }

    /// The script editor text view. It passes editor keys to its surface and supports
    /// multiple cursors.
    final class ScriptEditorText: NSTextView
    {
      weak var surface: ScriptEditorSurface?

      /// Extra cursors, added with an option click or a cursor above or below.
      private var carets: [Int] = []
      {
        didSet { needsDisplay = true }
      }

      /// Whether there is more than one cursor.
      var hasCursors: Bool
      {
        !carets.isEmpty || selectedRanges.count > 1
      }

      /// Every selection and extra cursor, in order.
      private var targets: [NSRange]
      {
        let ranges = selectedRanges.map(\.rangeValue) + carets.map { NSRange(location: $0, length: 0) }
        var sorted: [NSRange] = []
        for range in ranges.sorted(by: { $0.location < $1.location })
        {
          // Merge ranges that overlap or touch so an edit never lands twice.
          if let last = sorted.last, range.location <= NSMaxRange(last)
          {
            sorted[sorted.count - 1] = NSUnionRange(last, range)
          }
          else
          {
            sorted.append(range)
          }
        }
        return sorted
      }

      override func keyDown(with event: NSEvent)
      {
        if surface?.key(event) == true || cursorKey(event) { return }
        super.keyDown(with: event)
      }

      /// Opens the editor menu, moving the cursor to the click unless it is inside the selection.
      override func rightMouseDown(with event: NSEvent)
      {
        let point = convert(event.locationInWindow, from: nil)
        let index = characterIndexForInsertion(at: point)
        if !targets.contains(where: { NSLocationInRange(index, $0) || NSMaxRange($0) == index })
        {
          carets = []
          setSelectedRange(NSRange(location: index, length: 0))
        }
        window?.makeFirstResponder(self)
        guard let entries = surface?.menuEntries() else { return }

        MenuPanel.show(MenuEntry.menu(entries),
                       at: CGPoint(x: point.x, y: point.y + 4),
                       in: self)
      }

      override func menu(for _: NSEvent) -> NSMenu?
      {
        nil
      }

      override func mouseDown(with event: NSEvent)
      {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard flags == .option, event.clickCount == 1
        else
        {
          carets = []
          super.mouseDown(with: event)
          return
        }

        // Option drag selects a column, which the text view handles. Option click adds a cursor.
        let before = targets.map { NSMaxRange($0) }
        super.mouseDown(with: event)
        let after = selectedRange()
        guard selectedRanges.count == 1, after.length == 0 else { return }

        place(before + [after.location])
      }

      override func doCommand(by selector: Selector)
      {
        if hasCursors, cursorCommand(selector) { return }
        if hasCursors { collapse() }
        if surface?.perform(selector) == true { return }
        super.doCommand(by: selector)
      }

      override func insertText(_ string: Any,
                               replacementRange: NSRange)
      {
        let typed = string as? String ?? (string as? NSAttributedString)?.string ?? ""
        if hasCursors, replacementRange.location == NSNotFound
        {
          edit { ($0, typed) }
          return
        }
        if typed.count == 1, "})]".contains(typed), replacementRange.location == NSNotFound { surface?.outdent() }
        super.insertText(string, replacementRange: replacementRange)
      }

      override func didChangeText()
      {
        super.didChangeText()
        surface?.changed()
      }

      /// Draws the extra cursors.
      override func draw(_ dirtyRect: NSRect)
      {
        super.draw(dirtyRect)
        guard !carets.isEmpty, let window else { return }

        insertionPointColor.setFill()
        for caret in carets
        {
          let screen = firstRect(forCharacterRange: NSRange(location: caret, length: 0), actualRange: nil)
          let rect = convert(window.convertFromScreen(screen), from: nil)
          NSRect(x: rect.minX,
                 y: rect.minY,
                 width: 1.5,
                 height: rect.height).fill()
        }
      }

      // MARK: cursors

      /// Makes the first range the selection and the rest extra cursors.
      private func place(_ locations: [Int])
      {
        let unique = Array(Set(locations)).sorted()
        guard let first = unique.first else { return }

        setSelectedRange(NSRange(location: first, length: 0))
        carets = Array(unique.dropFirst())
      }

      /// Drops the extra cursors.
      private func collapse()
      {
        carets = []
        if selectedRanges.count > 1 { setSelectedRange(selectedRange()) }
      }

      /// Edits at every cursor in one undo step.
      private func edit(_ change: (NSRange) -> (range: NSRange, text: String))
      {
        let edits = targets.map(change)
        guard let storage = textStorage,
              shouldChangeText(inRanges: edits.map { NSValue(range: $0.range) },
                               replacementStrings: edits.map(\.text))
        else { return }

        storage.beginEditing()
        for edit in edits.reversed()
        {
          storage.replaceCharacters(in: edit.range,
                                    with: NSAttributedString(string: edit.text, attributes: typingAttributes))
        }
        storage.endEditing()

        var shift = 0
        var places: [Int] = []
        for edit in edits
        {
          let length = (edit.text as NSString).length
          places.append(edit.range.location + shift + length)
          shift += length - edit.range.length
        }
        didChangeText()
        place(places)
      }

      /// Moves every cursor and clears their selections.
      private func move(_ step: (NSRange) -> Int)
      {
        place(targets.map(step))
      }

      private func cursorCommand(_ selector: Selector) -> Bool
      {
        let source = string as NSString
        switch selector
        {
          case #selector(NSResponder.deleteBackward(_:)):
            edit
            { range in
              guard range.length == 0, range.location > 0 else { return (range, "") }

              return (source.rangeOfComposedCharacterSequence(at: range.location - 1), "")
            }
          case #selector(NSResponder.deleteForward(_:)):
            edit
            { range in
              guard range.length == 0, range.location < source.length else { return (range, "") }

              return (source.rangeOfComposedCharacterSequence(at: range.location), "")
            }
          case #selector(NSResponder.insertNewline(_:)):
            edit
            { range in
              let line = source.lineRange(for: NSRange(location: range.location, length: 0))
              let indent = source.substring(with: line).prefix { $0 == " " }
              return (range, "\n" + indent)
            }
          case #selector(NSResponder.insertTab(_:)):
            edit { ($0, "  ") }
          case #selector(NSResponder.moveLeft(_:)):
            move { $0.length > 0 ? $0.location : max($0.location - 1, 0) }
          case #selector(NSResponder.moveRight(_:)):
            move { $0.length > 0 ? NSMaxRange($0) : min($0.location + 1, source.length) }
          case #selector(NSResponder.moveUp(_:)):
            move { Self.location($0.location, lines: -1, in: source) }
          case #selector(NSResponder.moveDown(_:)):
            move { Self.location(NSMaxRange($0), lines: 1, in: source) }
          case #selector(NSResponder.moveToLeftEndOfLine(_:)),
               #selector(NSResponder.moveToBeginningOfLine(_:)):
            move { source.lineRange(for: NSRange(location: $0.location, length: 0)).location }
          case #selector(NSResponder.moveToRightEndOfLine(_:)),
               #selector(NSResponder.moveToEndOfLine(_:)):
            move
            {
              Self.lineEnd(source.lineRange(for: NSRange(location: NSMaxRange($0), length: 0)),
                           in: source)
            }
          case #selector(NSResponder.cancelOperation(_:)):
            collapse()
          default:
            return false
        }
        return true
      }

      /// Adds the next match, or a cursor above or below.
      private func cursorKey(_ event: NSEvent) -> Bool
      {
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if flags == [.command, .option], event.charactersIgnoringModifiers?.lowercased() == "e"
        {
          selectNextMatch()
          return true
        }
        guard flags == [.control, .shift], event.specialKey == .upArrow || event.specialKey == .downArrow
        else { return false }

        let source = string as NSString
        let up = event.specialKey == .upArrow
        let edge = up ? targets.first.map(\.location) : targets.last.map { NSMaxRange($0) }
        guard let edge else { return false }

        let added = Self.location(edge,
                                  lines: up ? -1 : 1,
                                  in: source)
        place(targets.map(\.location) + [added])
        return true
      }

      /// Selects the next match of the selection too. With nothing selected it selects the word first.
      func selectNextMatch()
      {
        let source = string as NSString
        var ranges = selectedRanges.map(\.rangeValue)
        guard let last = ranges.last else { return }

        if last.length == 0, ranges.count == 1
        {
          let word = selectionRange(forProposedRange: last, granularity: .selectByWord)
          if word.length > 0 { setSelectedRange(word) }
          return
        }

        let needle = source.substring(with: last)
        let rest = NSRange(location: NSMaxRange(last), length: source.length - NSMaxRange(last))
        var found = source.range(of: needle, range: rest)
        if found.location == NSNotFound { found = source.range(of: needle) }
        guard found.location != NSNotFound, !ranges.contains(found) else { return }

        carets = []
        ranges.append(found)
        setSelectedRanges(ranges.map { NSValue(range: $0) },
                          affinity: .downstream,
                          stillSelecting: false)
        scrollRangeToVisible(found)
      }

      /// The location `lines` lines up or down, at the same column or the end of a shorter line.
      private static func location(_ location: Int,
                                   lines: Int,
                                   in source: NSString) -> Int
      {
        let line = source.lineRange(for: NSRange(location: location, length: 0))
        let column = location - line.location
        if lines < 0
        {
          guard line.location > 0 else { return 0 }

          let above = source.lineRange(for: NSRange(location: line.location - 1, length: 0))
          return min(above.location + column, lineEnd(above, in: source))
        }

        let end = lineEnd(line, in: source)
        guard end < source.length else { return source.length }

        let below = source.lineRange(for: NSRange(location: end + 1, length: 0))
        return min(below.location + column, lineEnd(below, in: source))
      }

      /// The end of a line, before its newline.
      private static func lineEnd(_ line: NSRange,
                                  in source: NSString) -> Int
      {
        let end = NSMaxRange(line)
        return end > line.location && source.character(at: end - 1) == 10 ? end - 1 : end
      }
    }
  }
#endif
