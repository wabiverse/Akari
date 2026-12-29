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
    /// The history, input and hint line of the swift console. It is native, since SwiftCrossUI has no text view with
    /// keys or a caret.
    final class SwiftConsoleSurface: NSView, Dismantling
    {
      private let console: SwiftConsole
      /// Every console that is open, so each area showing the console gets its output.
      static let open = NSHashTable<SwiftConsoleSurface>.weakObjects()
      private let history = NSTextView()
      private let historyScroll = NSScrollView()
      private let input = SwiftConsoleInput()
      private let inputScroll = NSScrollView()
      private let hint = NSTextField(labelWithString: "")
      private let list = SwiftCompletionList()

      /// The diagnostics on screen, which wait until typing pauses.
      private var diagnostics: [SwiftLanguageServer.Diagnostic] = []
      /// What the language server last reported, shown once typing has paused.
      private var reported: [SwiftLanguageServer.Diagnostic] = []
      private var settling: Task<Void, Never>?
      private var lastEdit = ContinuousClock.now
      /// How long typing has to pause before errors show, so half typed code isn't flagged.
      private static let settle = Duration.seconds(2)
      /// Where up and down are in the history, or nil while editing a fresh cell.
      private var browsing: Int?
      /// The cell that was being typed before walking into the history.
      private var draft = ""
      private var asking: Task<Void, Never>?
      private var signature: (label: String, active: Range<Int>?)?

      /// How far the history text sits in from the edges.
      private static let inset = 6.0
      /// Where the input and the hint start, at the same left edge as the history text.
      private static let prompt = inset + margin
      private static let hintHeight = 18.0
      private static let lineHeight = 15.0
      private static let maximumLines = 8.0
      private static let gutter = NSSize(width: 12, height: 12)

      override var isFlipped: Bool
      {
        true
      }

      init(console: SwiftConsole)
      {
        self.console = console
        super.init(frame: .zero)

        historyScroll.drawsBackground = false
        historyScroll.hasVerticalScroller = true
        historyScroll.autohidesScrollers = true
        historyScroll.scrollerStyle = .overlay
        configure(history)
        history.isEditable = false
        history.textContainerInset = NSSize(width: Self.inset, height: Self.inset)
        historyScroll.documentView = history
        // The area sizes this view through auto layout, which moves these along with it. The history stretches, and the
        // input and hint stay pinned to the bottom, since the flipped low y margin is the top.
        historyScroll.autoresizingMask = [
          .width,
          .height,
        ]
        inputScroll.autoresizingMask = [
          .width,
          .minYMargin,
        ]
        hint.autoresizingMask = [
          .width,
          .minYMargin,
        ]
        addSubview(historyScroll)

        inputScroll.drawsBackground = false
        inputScroll.hasVerticalScroller = true
        inputScroll.autohidesScrollers = true
        inputScroll.scrollerStyle = .overlay
        configure(input)
        input.isEditable = true
        input.allowsUndo = true
        input.surface = self
        input.textContainerInset = NSSize(width: 0, height: 4)
        input.typingAttributes = Self.base
        inputScroll.documentView = input
        addSubview(inputScroll)

        hint.font = Synthwave.font
        hint.textColor = Synthwave.dim
        hint.lineBreakMode = .byTruncatingTail
        addSubview(hint)

        list.isHidden = true
        list.picked = { [weak self] in self?.accept($0) }
        addSubview(list)

        Self.open.add(self)
        console.onEntry =
        { [weak console] entry in
          for surface in Self.open.allObjects where surface.console === console
          {
            if let entry { surface.append(entry) } else { surface.rebuild() }
          }
        }
        console.onDiagnostics =
        { [weak console] diagnostics in
          for surface in Self.open.allObjects where surface.console === console
          {
            surface.reported = diagnostics
            surface.reveal()
          }
        }
        console.runInput = { [weak self] in self?.submit() }
        rebuild()
        showHint()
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
        Self.open.remove(self)
        if let other = Self.open.allObjects.first(where: { $0.console === console })
        {
          console.runInput = { [weak other] in other?.submit() }
          return
        }

        console.onEntry = { _ in }
        console.onDiagnostics = { _ in }
        console.runInput = {}
      }

      override func viewDidMoveToWindow()
      {
        super.viewDidMoveToWindow()
        window?.makeFirstResponder(input)
      }

      private func configure(_ text: NSTextView)
      {
        text.drawsBackground = false
        text.isRichText = false
        text.isSelectable = true
        text.font = Synthwave.font
        text.textColor = Synthwave.text
        text.insertionPointColor = Synthwave.pink
        text.selectedTextAttributes = [
          .backgroundColor: Synthwave.violet.withAlphaComponent(0.35),
        ]
        text.isAutomaticQuoteSubstitutionEnabled = false
        text.isAutomaticDashSubstitutionEnabled = false
        text.isAutomaticTextReplacementEnabled = false
        text.isAutomaticSpellingCorrectionEnabled = false
        text.isContinuousSpellCheckingEnabled = false
        text.isVerticallyResizable = true
        text.isHorizontallyResizable = false
        text.autoresizingMask = .width
        text.textContainer?.widthTracksTextView = true
        text.textContainer?.lineFragmentPadding = 0
      }

      // MARK: layout and drawing

      /// The area resizes this view by its frame alone, which never asks for a layout on its own.
      override func setFrameSize(_ size: NSSize)
      {
        let following = isAtBottom
        super.setFrameSize(size)
        needsLayout = true
        needsDisplay = true
        if following { history.scrollToEndOfDocument(nil) }
      }

      override func layout()
      {
        super.layout()

        let width = bounds.width
        let lines = min(max(input.lineCount, 1), Self.maximumLines)
        let inputHeight = lines * Self.lineHeight + 8
        let inputTop = bounds.height - Self.hintHeight - inputHeight

        // The field behind the input and its divider are drawn here, so they follow the input as it grows or shrinks,
        // and the history keeps its last line in sight above it.
        let moved = inputScroll.frame.minY != inputTop
        let following = moved && isAtBottom
        if moved { needsDisplay = true }
        defer
        {
          if following { history.scrollToEndOfDocument(nil) }
        }

        historyScroll.frame = NSRect(x: 0,
                                     y: 0,
                                     width: width,
                                     height: max(inputTop - 1, 0))
        inputScroll.frame = NSRect(x: Self.prompt,
                                   y: inputTop,
                                   width: max(width - Self.prompt - 8, 0),
                                   height: inputHeight)
        hint.frame = NSRect(x: Self.prompt,
                            y: bounds.height - Self.hintHeight + 1,
                            width: max(width - Self.prompt - 8, 0),
                            height: Self.hintHeight - 3)
        placeList()
      }

      override func draw(_: NSRect)
      {
        Synthwave.background.setFill()
        bounds.fill()

        let inputTop = inputScroll.frame.minY
        Synthwave.field.setFill()
        NSRect(x: 0,
               y: inputTop - 1,
               width: bounds.width,
               height: bounds.height - inputTop + 1).fill()
        Synthwave.violet.withAlphaComponent(0.35).setFill()
        NSRect(x: 0,
               y: inputTop - 1,
               width: bounds.width,
               height: 1).fill()

        let color = console.phase == .running ? Synthwave.cyan : Synthwave.pink
        NSAttributedString(string: "›", attributes: [
          .font: Synthwave.bold,
          .foregroundColor: color,
        ]).draw(at: NSPoint(x: Self.inset + 2, y: inputTop + 3))
      }

      // MARK: the history

      private static let base: [NSAttributedString.Key: Any] = [
        .font: Synthwave.font,
        .foregroundColor: Synthwave.text,
      ]

      /// Every line of the history starts here, and the prim icons hang in the margin before it.
      private static let margin = gutter.width + (" " as NSString).size(withAttributes: base).width

      /// Every line and its wrapped lines start at the margin.
      private static let paragraph: NSParagraphStyle =
      {
        let style = NSMutableParagraphStyle()
        style.firstLineHeadIndent = margin
        style.headIndent = margin
        style.lineHeightMultiple = 1.05
        return style
      }()

      /// A line that starts with its prim icon, which fills the margin so the code lines up with the rest.
      private static let iconLine: NSParagraphStyle =
      {
        let style = paragraph.mutableCopy() as! NSMutableParagraphStyle
        style.firstLineHeadIndent = 0
        return style
      }()

      /// The wordmark rows sit flush so the block letters read solid, and the wordmark never wraps.
      private static let wordmark: NSParagraphStyle =
      {
        let style = NSMutableParagraphStyle()
        style.firstLineHeadIndent = margin
        style.headIndent = margin
        style.lineHeightMultiple = 0.92
        style.lineBreakMode = .byClipping
        return style
      }()

      private func rebuild()
      {
        history.textStorage?.setAttributedString(NSAttributedString())
        for entry in console.entries
        {
          append(entry, scrolls: false)
        }
        history.scrollToEndOfDocument(nil)
      }

      private func append(_ entry: SwiftConsole.Entry,
                          scrolls: Bool = true)
      {
        guard let storage = history.textStorage else { return }

        let following = scrolls && isAtBottom
        storage.append(text(of: entry))
        if following { history.scrollToEndOfDocument(nil) }
      }

      private var isAtBottom: Bool
      {
        let visible = historyScroll.contentView.bounds
        return visible.maxY >= history.frame.height - 24
      }

      /// The attributed text of one entry, with the icon of the prim that an input line makes in the margin.
      private func text(of entry: SwiftConsole.Entry) -> NSAttributedString
      {
        let line = NSMutableAttributedString()
        var attributes = Self.base
        attributes[.paragraphStyle] = Self.paragraph

        switch entry.ink
        {
          case .input:
            if let icon = entry.icon
            {
              attributes[.paragraphStyle] = Self.iconLine
              line.append(gutter(icon, attributes))
            }
            let code = NSMutableAttributedString(string: entry.text, attributes: attributes)
            SwiftHighlight.color(code,
                                 source: entry.text)
            line.append(code)
          case .result:
            line.append(result(entry.text, attributes))
          case .banner:
            attributes[.foregroundColor] = color(of: entry.ink)
            attributes[.paragraphStyle] = Self.wordmark
            line.append(wordmark(entry.text, attributes))
          default:
            attributes[.foregroundColor] = color(of: entry.ink)
            if entry.ink == .accent { attributes[.font] = Synthwave.bold }
            line.append(NSAttributedString(string: entry.text, attributes: attributes))
        }
        return line
      }

      /// A row of the wordmark, with its letters lit and the grid behind them dim.
      private func wordmark(_ row: String,
                            _ attributes: [NSAttributedString.Key: Any]) -> NSAttributedString
      {
        let text = NSMutableAttributedString(string: row, attributes: attributes)
        let source = row as NSString
        for k in 0 ..< source.length where source.character(at: k) == Self.grid
        {
          text.addAttribute(.foregroundColor,
                            value: Synthwave.violet.withAlphaComponent(0.22),
                            range: NSRange(location: k, length: 1))
        }
        return text
      }

      /// The light cross the wordmark draws its grid with.
      private static let grid = ("┼" as NSString).character(at: 0)

      private func color(of ink: SwiftConsole.Ink) -> PlatformColor
      {
        switch ink
        {
          case .input,
               .output,
               .result:
            Synthwave.text
          case .error:
            Synthwave.red
          case .warning:
            Synthwave.gold
          case .success:
            Synthwave.green
          case .accent:
            Synthwave.pink
          case .note:
            Synthwave.cyan
          case .dim:
            Synthwave.dim
          case let .banner(row):
            Synthwave.horizon[min(row, Synthwave.horizon.count - 1)]
        }
      }

      /// The icon of the prim a cell makes, followed by a space, exactly as wide as the margin.
      private func gutter(_ icon: PrimIcon,
                          _ attributes: [NSAttributedString.Key: Any]) -> NSAttributedString
      {
        let attachment = NSTextAttachment()
        attachment.image = icon.image(size: Self.gutter.width, color: icon.tint)
        attachment.bounds = NSRect(x: 0,
                                   y: -2,
                                   width: Self.gutter.width,
                                   height: Self.gutter.height)
        let text = NSMutableAttributedString(attachment: attachment)
        text.addAttributes(attributes, range: NSRange(location: 0, length: text.length))
        text.append(NSAttributedString(string: " ", attributes: attributes))
        return text
      }

      /// Colors a printed value like $R0: Int = 5, with the name dim, the type cyan and the value plain.
      private func result(_ text: String,
                          _ attributes: [NSAttributedString.Key: Any]) -> NSAttributedString
      {
        let line = NSMutableAttributedString(string: text, attributes: attributes)
        let source = text as NSString
        let colon = source.range(of: ": ")
        let equals = source.range(of: " = ")
        guard colon.location != NSNotFound,
              equals.location != NSNotFound,
              colon.location < equals.location else { return line }

        line.addAttribute(.foregroundColor,
                          value: Synthwave.dim,
                          range: NSRange(location: 0, length: colon.location + 1))
        line.addAttribute(.foregroundColor,
                          value: Synthwave.cyan,
                          range: NSRange(location: colon.upperBound,
                                         length: equals.location - colon.upperBound))
        line.addAttribute(.foregroundColor,
                          value: Synthwave.comment,
                          range: equals)
        return line
      }

      // MARK: the input

      /// Runs the input as a cell.
      func submit()
      {
        let source = input.string
        guard !source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }

        hideList()
        browsing = nil
        draft = ""
        console.submit(source)
        input.string = ""
        changed()
        history.scrollToEndOfDocument(nil)
      }

      /// Handles the editing commands the console gives a meaning to, and leaves the rest to the text view.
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
            if NSApp.currentEvent?.modifierFlags.contains(.shift) == true || !isBalanced(input.string)
            {
              newline()
              return true
            }
            submit()
            return true
          case #selector(NSResponder.insertTab(_:)):
            if !list.isHidden
            {
              accept(list.selected)
              return true
            }
            if currentWord.isEmpty, !lineBeforeCaret.hasSuffix(".")
            {
              input.insertText("  ", replacementRange: input.selectedRange())
              return true
            }
            complete()
            return true
          case #selector(NSResponder.moveUp(_:)):
            if !list.isHidden
            {
              list.move(-1)
              return true
            }
            return walk(-1)
          case #selector(NSResponder.moveDown(_:)):
            if !list.isHidden
            {
              list.move(1)
              return true
            }
            return walk(1)
          case #selector(NSResponder.cancelOperation(_:)):
            if !list.isHidden
            {
              hideList()
              return true
            }
            if console.phase == .running
            {
              console.interrupt()
              return true
            }
            return false
          default:
            return false
        }
      }

      /// Whether code is running, for the status bar.
      var running: Bool
      {
        console.phase == .running
      }

      /// Handles the keys that are not editing commands, and returns false for the rest.
      func key(_ event: NSEvent) -> Bool
      {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let key = event.charactersIgnoringModifiers ?? ""

        if flags == .control, key == " "
        {
          complete()
          return true
        }
        if flags == .control, key == "c", input.selectedRange().length == 0
        {
          console.interrupt()
          return true
        }
        if flags == .command, key == "k"
        {
          console.clear()
          return true
        }
        return false
      }

      /// Moves a closing bracket typed on an empty indented line one step back out, to line up with what it closes.
      func outdent()
      {
        let caret = input.selectedRange()
        let line = lineBeforeCaret
        guard caret.length == 0, line.count >= 2, line.allSatisfy({ $0 == " " }) else { return }

        input.insertText("", replacementRange: NSRange(location: caret.location - 2, length: 2))
      }

      /// Breaks the line and keeps its indent, going one step deeper after an opening bracket.
      private func newline()
      {
        let line = lineBeforeCaret
        var indent = String(line.prefix { $0 == " " })
        let opens = line.trimmingCharacters(in: .whitespaces).last.map { "{([".contains($0) } ?? false
        if opens { indent += "  " }

        let caret = input.selectedRange()
        let after = (input.string as NSString).length > caret.location
          ? (input.string as NSString).substring(with: NSRange(location: caret.location, length: 1))
          : ""
        if opens, "})]".contains(after), !after.isEmpty
        {
          let outer = String(indent.dropLast(2))
          input.insertText("\n" + indent + "\n" + outer, replacementRange: caret)
          input.setSelectedRange(NSRange(location: caret.location + 1 + indent.utf16.count, length: 0))
          return
        }
        input.insertText("\n" + indent, replacementRange: caret)
      }

      /// Walks the history with up and down while the caret is on the first or last line.
      private func walk(_ step: Int) -> Bool
      {
        let text = input.string as NSString
        let caret = input.selectedRange().location
        let onFirst = text.range(of: "\n", range: NSRange(location: 0, length: caret)).location == NSNotFound
        let onLast = text.range(of: "\n",
                                range: NSRange(location: caret,
                                               length: text.length - caret)).location == NSNotFound
        guard step < 0 ? onFirst : onLast else { return false }

        let cells = console.history
        if step < 0
        {
          guard !cells.isEmpty else { return true }

          if browsing == nil { draft = input.string }
          browsing = max((browsing ?? cells.count) - 1, 0)
        }
        else
        {
          guard let index = browsing else { return true }

          browsing = index + 1 < cells.count ? index + 1 : nil
        }

        input.string = browsing.map { cells[$0] } ?? draft
        input.setSelectedRange(NSRange(location: (input.string as NSString).length, length: 0))
        changed()
        return true
      }

      /// Tells whether every bracket outside strings and comments is closed, so return can run the cell.
      private func isBalanced(_ source: String) -> Bool
      {
        let text = source as NSString
        var skipped = IndexSet()
        for token in SwiftHighlight.tokens(source)
        {
          if token.role == .string || token.role == .comment
          {
            skipped.insert(integersIn: token.range.location ..< token.range.location + token.range.length)
          }
        }

        var depth = 0
        for k in 0 ..< text.length where !skipped.contains(k)
        {
          switch text.character(at: k)
          {
            case 0x28,
                 0x5B,
                 0x7B:
              depth += 1
            case 0x29,
                 0x5D,
                 0x7D:
              depth -= 1
            default:
              break
          }
        }
        return depth <= 0
      }

      /// Called by the input after every edit.
      func changed()
      {
        // Errors step aside while typing and come back once it pauses.
        lastEdit = .now
        diagnostics.removeAll()
        reveal()
        highlight()
        needsLayout = true
        console.edited(input.string)
        refreshList()
        askForSignature()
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
          showHint()
        }
      }

      /// Colors the input and underlines what the language server reported.
      private func highlight()
      {
        guard let storage = input.textStorage, !input.hasMarkedText() else { return }

        let whole = NSRange(location: 0, length: storage.length)
        storage.beginEditing()
        storage.setAttributes(Self.base, range: whole)
        SwiftHighlight.color(storage,
                             source: input.string)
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

      /// The text range of utf16 columns on a line of the input.
      private func range(line: Int,
                         columns: Range<Int>) -> NSRange?
      {
        let text = input.string as NSString
        var start = 0
        for _ in 0 ..< line
        {
          let next = text.range(of: "\n", range: NSRange(location: start, length: text.length - start))
          guard next.location != NSNotFound else { return nil }

          start = next.location + 1
        }

        let end = text.range(of: "\n", range: NSRange(location: start, length: text.length - start))
        let lineEnd = end.location == NSNotFound ? text.length : end.location
        let lower = min(start + columns.lowerBound, lineEnd)
        let upper = min(max(start + columns.upperBound, lower + 1), max(lineEnd, lower))
        return upper > lower ? NSRange(location: lower, length: upper - lower) : nil
      }

      /// The line and utf16 column of the caret in the input.
      private var caret: (line: Int, column: Int)
      {
        let before = lineStartAndCount
        return (before.line, input.selectedRange().location - before.start)
      }

      private var lineStartAndCount: (start: Int, line: Int)
      {
        let text = input.string as NSString
        let location = input.selectedRange().location
        var start = 0
        var line = 0
        while true
        {
          let next = text.range(of: "\n", range: NSRange(location: start, length: max(location - start, 0)))
          guard next.location != NSNotFound else { break }

          start = next.location + 1
          line += 1
        }
        return (start, line)
      }

      private var lineBeforeCaret: String
      {
        let start = lineStartAndCount.start
        return (input.string as NSString).substring(with: NSRange(location: start,
                                                                  length: input.selectedRange().location - start))
      }

      /// The identifier that ends at the caret.
      private var currentWord: String
      {
        String(lineBeforeCaret.reversed().prefix { $0.isLetter || $0.isNumber || $0 == "_" }.reversed())
      }

      // MARK: the hint line

      /// Shows the diagnostic on the caret line, or the signature being typed.
      private func showHint()
      {
        if let diagnostic = diagnostics.first(where: { $0.line == caret.line }) ?? diagnostics.first
        {
          hint.attributedStringValue = NSAttributedString(string: diagnostic.message, attributes: [
            .font: Synthwave.font,
            .foregroundColor: diagnostic.isError ? Synthwave.red : Synthwave.gold,
          ])
          return
        }

        if let signature
        {
          let text = NSMutableAttributedString(string: signature.label, attributes: [
            .font: Synthwave.font,
            .foregroundColor: Synthwave.dim,
          ])
          if let active = signature.active, active.upperBound <= (signature.label as NSString).length
          {
            text.addAttributes([
              .font: Synthwave.bold,
              .foregroundColor: Synthwave.cyan,
            ], range: NSRange(location: active.lowerBound, length: active.count))
          }
          hint.attributedStringValue = text
          return
        }

        hint.stringValue = ""
      }

      private func askForSignature()
      {
        let place = caret
        Task
        { [weak self] in
          guard let self else { return }

          let found = await console.signature(line: place.line,
                                              column: place.column)
          guard caret == place else { return }

          signature = found
          showHint()
        }
      }

      // MARK: completions

      /// Asks the language server what fits at the caret and opens the list.
      private func complete()
      {
        let place = caret
        asking?.cancel()
        asking = Task
        { [weak self] in
          guard let self else { return }

          let found = await console.completions(line: place.line,
                                                column: place.column)
          guard !Task.isCancelled, caret == place else { return }

          show(found)
        }
      }

      /// Keeps an open list up to date while typing, and opens one after a dot or a few letters.
      private func refreshList()
      {
        let before = lineBeforeCaret
        let word = currentWord
        guard before.hasSuffix(".") || word.count >= 2
        else
        {
          asking?.cancel()
          hideList()
          return
        }

        asking?.cancel()
        let place = caret
        asking = Task
        { [weak self] in
          try? await Task.sleep(for: .milliseconds(120))
          guard let self, !Task.isCancelled else { return }

          let found = await console.completions(line: place.line,
                                                column: place.column)
          guard !Task.isCancelled, caret == place else { return }

          show(found)
        }
      }

      private func show(_ completions: [SwiftLanguageServer.Completion])
      {
        let word = currentWord.lowercased()
        let fitting = word.isEmpty ? completions : completions.filter { $0.label.lowercased().hasPrefix(word) }
        let sorted = fitting.isEmpty ? completions : fitting
        guard !sorted.isEmpty, !(sorted.count == 1 && sorted[0].label == currentWord)
        else
        {
          hideList()
          return
        }

        list.show(Array(sorted.prefix(60)))
        list.isHidden = false
        placeList()
      }

      private func hideList()
      {
        list.isHidden = true
      }

      /// Places the list just above the caret.
      private func placeList()
      {
        guard !list.isHidden,
              let manager = input.layoutManager,
              let container = input.textContainer else { return }

        let glyph = manager.glyphIndexForCharacter(at: max(input.selectedRange().location - currentWord.utf16.count, 0))
        let spot = manager.boundingRect(forGlyphRange: NSRange(location: glyph, length: 0), in: container)
        let point = convert(NSPoint(x: spot.minX, y: spot.minY), from: input)
        let size = list.fittingSize
        let x = min(max(point.x - 22, 4), max(bounds.width - size.width - 4, 4))
        let y = max(point.y - size.height - 4, 4)
        list.frame = NSRect(x: x,
                            y: y,
                            width: size.width,
                            height: min(size.height, point.y - 8))
      }

      /// Puts a completion in place of the word at the caret and selects its first placeholder.
      private func accept(_ completion: SwiftLanguageServer.Completion?)
      {
        guard let completion else { return }

        hideList()
        let place = lineStartAndCount
        let caret = input.selectedRange().location
        let replaced = if let columns = completion.replaces
        {
          NSRange(location: place.start + columns.lowerBound,
                  length: max(caret - place.start - columns.lowerBound, 0))
        }
        else
        {
          NSRange(location: caret - currentWord.utf16.count, length: currentWord.utf16.count)
        }

        let (text, placeholder) = Self.expand(completion.insertText)
        input.insertText(text, replacementRange: replaced)
        if let placeholder
        {
          input.setSelectedRange(NSRange(location: replaced.location + placeholder.location,
                                         length: placeholder.length))
        }
      }

      /// Turns a snippet like f(${1:Int}) into plain text and the range of its first placeholder.
      static func expand(_ snippet: String) -> (String, NSRange?)
      {
        let pattern = try? NSRegularExpression(pattern: #"\$\{(\d+):([^}]*)\}|\$(\d+)"#)
        let source = snippet as NSString
        var text = ""
        var first: NSRange?
        var last = 0
        for match in pattern?.matches(in: snippet, range: NSRange(location: 0, length: source.length)) ?? []
        {
          text += source.substring(with: NSRange(location: last, length: match.range.location - last))
          let name = match.range(at: 2).location == NSNotFound ? "" : source.substring(with: match.range(at: 2))
          if first == nil
          {
            first = NSRange(location: (text as NSString).length, length: (name as NSString).length)
          }
          text += name
          last = match.range.upperBound
        }
        text += source.substring(from: last)
        return (text, first)
      }
    }

    /// The text view the console types into, which hands the keys the console uses to its surface.
    final class SwiftConsoleInput: NSTextView
    {
      weak var surface: SwiftConsoleSurface?

      /// The number of lines the text lays out to, including wrapped lines.
      var lineCount: Double
      {
        guard let manager = layoutManager,
              let container = textContainer else { return 1 }

        manager.ensureLayout(for: container)
        let used = manager.usedRect(for: container).height
        return max((used / 15).rounded(), 1)
      }

      override func keyDown(with event: NSEvent)
      {
        if surface?.key(event) == true { return }
        super.keyDown(with: event)
      }

      override func doCommand(by selector: Selector)
      {
        if surface?.perform(selector) == true { return }
        super.doCommand(by: selector)
      }

      override func insertText(_ string: Any,
                               replacementRange: NSRange)
      {
        let typed = string as? String ?? ""
        let closes = typed.count == 1 && "})]".contains(typed)
        if closes, replacementRange.location == NSNotFound { surface?.outdent() }
        super.insertText(string, replacementRange: replacementRange)
      }

      override func didChangeText()
      {
        super.didChangeText()
        surface?.changed()
      }
    }

    /// The completion list over the input, with a badge for each kind and the icon of a prim word.
    final class SwiftCompletionList: NSView, DrawsWords
    {
      private var items: [SwiftLanguageServer.Completion] = []
      private var index = 0
      private var top = 0
      var picked: (SwiftLanguageServer.Completion) -> Void = { _ in }

      /// How many rows show at once, and how wide they are.
      private var rows = 8
      private var width = 460.0

      private static let rowHeight = 20.0

      /// The completions in sight, which is how a script finds them.
      var words: [(text: String, frame: CGRect)]
      {
        items.dropFirst(top).prefix(rows).enumerated().map
        { row, item in
          (item.label, CGRect(x: 3,
                              y: 3 + Double(row) * Self.rowHeight,
                              width: bounds.width - 6,
                              height: Self.rowHeight))
        }
      }

      /// Keeps the list within the room there is, down to a single row.
      func fit(width: Double,
               height: Double)
      {
        // the summary of the selected row takes a row of its own
        let fitting = Int((height - 6) / Self.rowHeight) - 1
        self.width = min(max(width, 120), 460)
        rows = min(max(fitting, 1), 8)
        scrollToIndex()
      }

      override var isFlipped: Bool
      {
        true
      }

      var selected: SwiftLanguageServer.Completion?
      {
        items.indices.contains(index) ? items[index] : nil
      }

      override var fittingSize: NSSize
      {
        let shown = min(items.count, rows)
        let summary = selected.map { $0.summary.isEmpty ? 0 : Self.rowHeight } ?? 0
        return NSSize(width: width,
                      height: Double(shown) * Self.rowHeight + summary + 6)
      }

      func show(_ completions: [SwiftLanguageServer.Completion])
      {
        let label = selected?.label
        items = completions
        index = completions.firstIndex { $0.label == label } ?? 0
        top = 0
        scrollToIndex()
        needsDisplay = true
      }

      func move(_ step: Int)
      {
        guard !items.isEmpty else { return }

        index = (index + step + items.count) % items.count
        scrollToIndex()
        needsDisplay = true
      }

      private func scrollToIndex()
      {
        if index < top { top = index }
        if index >= top + rows { top = index - rows + 1 }
      }

      override func mouseDown(with event: NSEvent)
      {
        let point = convert(event.locationInWindow, from: nil)
        let row = top + Int((point.y - 3) / Self.rowHeight)
        guard items.indices.contains(row) else { return }

        index = row
        picked(items[row])
      }

      override func draw(_: NSRect)
      {
        let shape = NSBezierPath(roundedRect: bounds,
                                 xRadius: 6,
                                 yRadius: 6)
        Synthwave.field.setFill()
        shape.fill()
        Synthwave.violet.withAlphaComponent(0.45).setStroke()
        shape.lineWidth = 1
        shape.stroke()

        let shown = min(items.count - top, rows)
        for row in 0 ..< max(shown, 0)
        {
          let item = items[top + row]
          let rect = NSRect(x: 3,
                            y: 3 + Double(row) * Self.rowHeight,
                            width: bounds.width - 6,
                            height: Self.rowHeight)
          if top + row == index
          {
            Synthwave.violet.withAlphaComponent(0.3).setFill()
            NSBezierPath(roundedRect: rect,
                         xRadius: 4,
                         yRadius: 4).fill()
          }
          drawBadge(item, in: NSRect(x: rect.minX + 4,
                                     y: rect.minY + 3,
                                     width: 14,
                                     height: 14))
          NSAttributedString(string: item.label, attributes: [
            .font: Synthwave.font,
            .foregroundColor: Synthwave.text,
          ]).draw(at: NSPoint(x: rect.minX + 24, y: rect.minY + 3))

          let detail = NSAttributedString(string: item.detail, attributes: [
            .font: Synthwave.font,
            .foregroundColor: Synthwave.dim,
          ])
          let width = min(detail.size().width, bounds.width * 0.45)
          detail.draw(in: NSRect(x: rect.maxX - width - 6,
                                 y: rect.minY + 3,
                                 width: width,
                                 height: Self.rowHeight - 4))
        }

        if let summary = selected?.summary, !summary.isEmpty
        {
          let y = 3 + Double(max(shown, 0)) * Self.rowHeight
          Synthwave.violet.withAlphaComponent(0.25).setFill()
          NSRect(x: 6,
                 y: y,
                 width: bounds.width - 12,
                 height: 1).fill()
          NSAttributedString(string: summary, attributes: [
            .font: Synthwave.font,
            .foregroundColor: Synthwave.lavender,
          ]).draw(in: NSRect(x: 10,
                             y: y + 3,
                             width: bounds.width - 20,
                             height: Self.rowHeight - 4))
        }
      }

      /// A prim icon for words that make prims, or else a letter for the kind of completion.
      private func drawBadge(_ item: SwiftLanguageServer.Completion,
                             in rect: NSRect)
      {
        let word = String(item.label.prefix { $0.isLetter || $0.isNumber })
        if let icon = PrimIcon(script: word)
        {
          icon.draw(in: rect.insetBy(dx: 1, dy: 1),
                    color: icon.tint,
                    width: 1.1)
          return
        }

        let (letter, color) = Self.badge(item.kind)
        color.withAlphaComponent(0.2).setFill()
        NSBezierPath(roundedRect: rect,
                     xRadius: 3,
                     yRadius: 3).fill()
        let text = NSAttributedString(string: letter, attributes: [
          .font: Synthwave.bold,
          .foregroundColor: color,
        ])
        let size = text.size()
        text.draw(at: NSPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2))
      }

      /// The letter and color for an lsp completion kind.
      private static func badge(_ kind: Int) -> (String, PlatformColor)
      {
        switch kind
        {
          case 2,
               3,
               4:
            ("f", Synthwave.mint)
          case 5,
               6,
               10:
            ("v", Synthwave.magenta)
          case 7,
               8,
               22,
               25:
            ("T", Synthwave.cyan)
          case 13,
               20:
            ("e", Synthwave.violet)
          case 14:
            ("k", Synthwave.pink)
          case 21:
            ("c", Synthwave.gold)
          case 9:
            ("m", Synthwave.lavender)
          default:
            ("·", Synthwave.dim)
        }
      }
    }
  }
#endif
