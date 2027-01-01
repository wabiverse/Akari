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
import OpenUSDKit
import protocol SwiftCrossUI.ObservableObject
import class SwiftCrossUI.Published
#if os(macOS)
  import AppKit
#endif

extension Kraken
{
  /// Runs a live swift session over the open scene, using the swift repl with the kraken script module imported. It
  /// talks to kraken through the same script server, module and environment that run script uses, so the scene and
  /// every script call work one cell at a time. Each cell runs as a whole, so braces on their own line and leading dots
  /// work the way they do in a file. A failed call or a trap leaves the session running.
  @MainActor
  final class SwiftConsole: ObservableObject
  {
    /// The kind of history text, which picks its color.
    enum Ink: Equatable
    {
      case input
      case output
      case result
      case error
      case warning
      case success
      case accent
      case note
      case dim
      /// A row of the wordmark, which takes its color from the sunset.
      case banner(Int)
    }

    struct Entry
    {
      var text: String
      var ink: Ink
      /// The icon of the prim the cell makes, which is drawn beside it.
      var icon: PrimIcon?
    }

    enum Phase: Equatable
    {
      case idle
      case building
      case starting
      case ready
      case running
      case failed(String)
    }

    /// Tells whether this platform can run the toolchain, since iOS cannot start processes.
    nonisolated static var isAvailable: Bool
    {
      #if os(iOS) || os(visionOS)
        false
      #else
        true
      #endif
    }

    @Published private(set) var phase = Phase.idle
    @Published private(set) var swiftVersion = ""

    /// The history as it was printed, so a view made later can show all of it.
    private(set) var entries: [Entry] = []
    /// Called with each entry added, or with nil when the whole history changed.
    var onEntry: (Entry?) -> Void = { _ in }
    /// Called with the diagnostics of the input, with lines counted from its first line.
    var onDiagnostics: ([SwiftLanguageServer.Diagnostic]) -> Void = { _ in }
    /// Runs the typed input. The view that holds the input sets it, so the run button in the header can reach it.
    var runInput: () -> Void = {}

    /// What was printed since the last cell that came from outside, and whether one of its cells failed.
    private(set) var answer = ""
    private(set) var answerFailed = false

    let language = SwiftLanguageServer()
    /// The cells that were typed, oldest first, which are kept between launches.
    private(set) var history: [String] = []
    /// The cells that ran without an error. The language server sees them as the code before the input.
    private(set) var accepted: [String] = []
    private var waiting: [String] = []
    /// How many of the waiting cells came before the session was up, and show once they run.
    private var early = 0
    private var current: (id: Int, failed: Bool, source: String)?
    private var cells = 0
    private var partial = ""
    /// The utf16 length of the history, which is used to trim it.
    private var length = 0
    private var inputLine = 0
    private var session = 0
    private var layout: Layout?
    /// Set once this launch has printed the banner, which marks where the saved transcript ends.
    private var bannerShown = false
    private var saveScheduled = false

    #if !os(iOS) && !os(visionOS)
      private var child: ScriptHost.Child?
    #endif

    private static let historyKey = "Kraken.SwiftConsole.history"
    private static let historyLimit = 500
    private static let historyBytes = 400_000
    /// The most space the saved history takes on disk. The oldest transcript lines go first, then the oldest cells.
    private static let savedBytes = 1_000_000
    /// The text the repl prints when a cell ends, followed by the cell number.
    private static let marker = "\u{1E}kraken "
    /// The marker spelled as an escape, since lldb refuses a raw control character in source.
    private static let markerSource = "\\u{1E}kraken "

    init()
    {
      let saved = Self.loadSaved()
      history = saved.cells
      entries = saved.entries
      length = entries.reduce(0) { $0 + $1.text.utf16.count }

      #if os(macOS)
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification,
                                               object: nil,
                                               queue: .main)
        { [weak self] _ in
          MainActor.assumeIsolated { self?.save(waiting: true) }
        }
      #endif
    }

    /// Builds the module and starts the session. Later calls leave a running session alone.
    func start(layout: Layout)
    {
      guard phase == .idle || phase.failure != nil else { return }

      self.layout = layout
      layout.console = self
      session += 1
      let token = session
      phase = .building
      language.onDiagnostics = { [weak self] in self?.inputDiagnostics($0) }
      Task
      {
        do
        {
          let (tools, module) = try await Task.detached(priority: .userInitiated)
          { () throws -> (ScriptHost.Toolchain, URL) in
            try (ScriptHost.toolchain(), ScriptHost.prepareModule())
          }.value
          guard session == token else { return }

          swiftVersion = tools.swift
          if entries.isEmpty || !bannerShown
          {
            bannerShown = true
            banner()
          }
          launch(module: module,
                 layout: layout,
                 token: token)
          language.start(module: module, toolchain: tools)
        }
        catch
        {
          guard session == token else { return }
          show("\(error)", .error)
          phase = .failed("\(error)")
        }
      }
    }

    func restart()
    {
      guard let layout else { return }

      stop()
      accepted.removeAll()
      show("\nrestarted, earlier names are gone\n", .note)
      start(layout: layout)
    }

    func stop()
    {
      session += 1
      #if !os(iOS) && !os(visionOS)
        child?.process.terminate()
        child = nil
      #endif
      language.stop()
      waiting.removeAll()
      early = 0
      current = nil
      phase = .idle
    }

    func clear()
    {
      entries.removeAll()
      length = 0
      onEntry(nil)
      scheduleSave()
    }

    /// Runs a cell, or queues it until the running cell finishes. A cell that starts with a colon goes to lldb as a
    /// command, and :help lists them.
    func submit(_ cell: String)
    {
      let source = cell.trimmingCharacters(in: .newlines)
      guard !source.trimmingCharacters(in: .whitespaces).isEmpty else { return }

      if history.last != source
      {
        history.append(source)
        if history.count > Self.historyLimit { history.removeFirst(history.count - Self.historyLimit) }
        scheduleSave()
      }

      guard isRunning
      else
      {
        echo(source)
        show("the swift session isn't running, Restart starts a new one", .error)
        return
      }

      waiting.append(source)

      // A cell that comes before the session is up shows once it runs, under the banner instead of over it.
      if phase == .running || phase == .ready { echo(source) } else { early += 1 }
      if phase == .ready { runNext() }
    }

    /// Shows a cell as it was typed.
    private func echo(_ source: String)
    {
      for (k, line) in source.components(separatedBy: "\n").enumerated()
      {
        add(Entry(text: line + "\n",
                  ink: .input,
                  icon: k == 0 ? SwiftHighlight.prims(source).first : nil))
      }
    }

    /// Whether the session is up or on its way.
    var isRunning: Bool
    {
      phase != .idle && phase.failure == nil
    }

    /// Whether a cell runs or waits for its turn.
    var isBusy: Bool
    {
      isRunning && (phase != .ready || !waiting.isEmpty)
    }

    /// Runs a cell that comes from outside, and gathers what is printed from here on as its answer.
    func ask(_ cell: String)
    {
      submit(cell)
      answer = ""
      answerFailed = false
    }

    /// Stops the running cell the way ctrl c does. The session and its names stay.
    func interrupt()
    {
      #if os(macOS) || os(Linux)
        // The lldb debugger ignores the signal, so it goes to the program that runs the cells, and lldb stops there.
        guard let child,
              phase == .running,
              let target = Self.descendant(of: child.process.processIdentifier,
                                           named: "repl_swift")
        else { return }
        kill(target, SIGINT)
      #endif
    }

    /// The session so far as a script, with every cell that ran, in order.
    var script: String
    {
      "import Kraken\n\n" + accepted.joined(separator: "\n\n") + "\n"
    }

    #if os(macOS)
      /// Saves the session as a script that run script can run again.
      func saveScript()
      {
        let request = FileRequest("Save Script",
                                  action: "Save As",
                                  goal: .save("Console.swift"),
                                  filter: .scripts,
                                  ending: "swift")
        FileBrowser.askOne(request)
        { [weak self] url in
          guard let self else { return }

          do { try Data(script.utf8).write(to: url) }
          catch { show("couldn't save \(url.lastPathComponent): \(error)", .error) }
        }
      }
    #endif

    // MARK: the language server

    /// Hands the language server the session followed by the input, and remembers the line the input starts on.
    func edited(_ input: String)
    {
      let before = (["import Kraken"] + accepted).joined(separator: "\n") + "\n"
      inputLine = before.reduce(0) { $1 == "\n" ? $0 + 1 : $0 }
      language.update(before + input)
    }

    /// Asks for completions at a place in the input, with lines counted from its first line.
    func completions(line: Int,
                     column: Int) async -> [SwiftLanguageServer.Completion]
    {
      await language.completions(line: inputLine + line, column: column)
    }

    func signature(line: Int,
                   column: Int) async -> (label: String, active: Range<Int>?)?
    {
      await language.signature(line: inputLine + line, column: column)
    }

    /// Keeps the diagnostics the repl cares about. The repl allows a name to be declared again, and prints a bare value
    /// instead of warning.
    private func inputDiagnostics(_ all: [SwiftLanguageServer.Diagnostic])
    {
      let ignored = [
        "invalid redeclaration",
        "is unused",
        "never used",
        "never mutated",
        "was never",
      ]
      onDiagnostics(all.compactMap
      { diagnostic in
        guard diagnostic.line >= inputLine, !ignored.contains(where: diagnostic.message.contains) else { return nil }
        guard diagnostic.isError || diagnostic.message.contains("deprecated") else { return nil }

        var shifted = diagnostic
        shifted.line -= inputLine
        return shifted
      })
    }

    // MARK: the repl

    /// The console wordmark, one row per line. Heavy lines outline the letters, and the light crosses are the grid
    /// behind them.
    private static let wordmark = [
      "┼┏━┓┼┼┼┏━┓┼┏━━━━━┓┼┼┼┼┼┏━━━┓┼┼┼┏━┓┼┼┼┏━┓┼┏━━━━━━━┓┼┏━┓┼┼┼┏━┓┼",
      "┼┃ ┃┼┏━╋━┛┼┃ ┏━━━╋━┓┼┏━╋━━━╋━┓┼┃ ┃┼┏━╋━┛┼┃ ┏━━━━━┛┼┃ ┗━┓┼┃ ┃┼",
      "┼┃ ┗━╋━┛┼┼┼┃ ┗━━━╋━┛┼┃ ┗━━━┛ ┃┼┃ ┗━╋━┛┼┼┼┃ ┗━━━┓┼┼┼┃ ┏━╋━┛ ┃┼",
      "┼┃ ┏━╋━┓┼┼┼┃ ┏━┓ ┃┼┼┼┃ ┏━━━┓ ┃┼┃ ┏━╋━┓┼┼┼┃ ┏━━━┛┼┼┼┃ ┃┼┗━┓ ┃┼",
      "┼┃ ┃┼┗━╋━┓┼┃ ┃┼┗━╋━┓┼┃ ┃┼┼┼┃ ┃┼┃ ┃┼┗━╋━┓┼┃ ┗━━━━━┓┼┃ ┃┼┼┼┃ ┃┼",
      "┼┗━┛┼┼┼┗━┛┼┗━┛┼┼┼┗━┛┼┗━┛┼┼┼┗━┛┼┗━┛┼┼┼┗━┛┼┗━━━━━━━┛┼┗━┛┼┼┼┗━┛┼",
    ]

    /// The openusd release as major.minor, without the swift-usd evolution on the end.
    private static var openUSD: String
    {
      Pixar.version.split(separator: ".").prefix(2).joined(separator: ".")
    }

    private func banner()
    {
      for (row, line) in Self.wordmark.enumerated()
      {
        show(line + "\n", .banner(row))
      }

      let year = Calendar.current.component(.year, from: Date())
      show("\nAkari \(Akari.version) · Swift \(swiftVersion) · OpenUSD \(Self.openUSD)\n", .note)
      show("Copyright © \(year) Wabi Foundation. All rights reserved.\n\n", .dim)
      show("scene, Prim, Xform { … } and the rest of the script module are imported.\n", .dim)
      show("⏎ runs, ⇧⏎ adds a line, ⇥ completes, ↑ ↓ walk the history, :help lists lldb commands\n\n", .dim)
    }

    private func launch(module: URL,
                        layout: Layout,
                        token: Int)
    {
      #if !os(iOS) && !os(visionOS)
        guard let command = ScriptHost.command("swift")
        else
        {
          show(ScriptHost.missingToolchain + "\n", .error)
          phase = .failed(ScriptHost.missingToolchain)
          return
        }

        let server = ScriptServer.start(layout)
        var environment = ScriptHost.environment(socket: server.socketPath)
        environment["KRAKEN_INTERACTIVE"] = "1"
        environment["AKARI_COLOR"] = "1"

        let hear: @Sendable (Data, Bool) -> Void =
        { [weak self] data, errors in
          let text = String(decoding: data, as: UTF8.self)
          DispatchQueue.main.async
          {
            MainActor.assumeIsolated
            {
              guard let self, self.session == token else { return }
              errors ? self.heardErrors(text) : self.heard(text)
            }
          }
        }

        do
        {
          child = try ScriptHost.launch(command.path,
                                        command.arguments + ["repl"] + ScriptHost.sdkFlags(module),
                                        environment: environment,
                                        directory: layout.sceneURL?.deletingLastPathComponent(),
                                        output: { hear($0, false) },
                                        errors: { hear($0, true) })
          { [weak self] status in
            DispatchQueue.main.async
            {
              MainActor.assumeIsolated
              {
                guard let self, self.session == token else { return }
                self.child = nil
                self.current = nil
                self.show("the swift session ended with status \(status), Restart starts a new one\n", .error)
                self.phase = .failed("ended")
              }
            }
          }
        }
        catch
        {
          show("couldn't start the swift repl: \(error)\n", .error)
          phase = .failed("\(error)")
          return
        }

        phase = .starting
        // This makes script types print as what they are instead of the closures inside them.
        write(":type summary add --summary-string \"${var.type} ${var.path}\" -x \"^Kraken\\.(Prim|Mesh|Light|Material)$\"\n")
        write(":type summary add --summary-string \"${var.label}\" Kraken.Node\n")
        write("import Kraken\nSwift.print(\"\(Self.markerSource)0\")\n")
      #endif
    }

    private func runNext()
    {
      guard current == nil, !waiting.isEmpty else { return }

      let source = waiting.removeFirst()
      if early > 0
      {
        early -= 1
        echo(source)
      }
      cells += 1
      current = (cells, false, source)
      phase = .running

      // A top level if block keeps the cell together without hiding its names, and the print after it tells us the cell
      // finished.
      let body = source.hasPrefix(":") ? source : "#if true\n\(source)\n#endif"
      write("\(body)\nSwift.print(\"\(Self.markerSource)\(cells)\")\n")
    }

    private func write(_ text: String)
    {
      #if !os(iOS) && !os(visionOS)
        try? child?.input.write(contentsOf: Data(text.utf8))
      #endif
    }

    /// Reads the program output, takes the markers out and turns its colors into inks.
    private func heard(_ text: String)
    {
      partial += text.replacingOccurrences(of: "\r", with: "")
      while let newline = partial.firstIndex(of: "\n")
      {
        let line = String(partial[..<newline])
        partial = String(partial[partial.index(after: newline)...])
        if let range = line.range(of: Self.marker)
        {
          let before = String(line[..<range.lowerBound])
          if !before.isEmpty { output(before + "\n") }
          finished(Int(line[range.upperBound...]) ?? -1)
        }
        else
        {
          output(line + "\n")
        }
      }
    }

    private func output(_ line: String)
    {
      // A trap prints twice, once plain and once through the system log with a time in front.
      if line.range(of: #"^\d{4}-\d\d-\d\d .*repl_swift\["#, options: .regularExpression) != nil { return }
      if let fatal = line.range(of: "Fatal error: ")
      {
        current?.failed = true
        show(String(line[fatal.upperBound...]), .error)
        return
      }

      let line = Self.plain(Self.unquoted(line))
      for (text, ink) in Self.colored(line)
      {
        show(text, ink == .output && Self.isResult(line) ? .result : ink)
      }
    }

    /// Removes the quotes that lldb puts around the label of a script type.
    private static func unquoted(_ line: String) -> String
    {
      let body = line.hasSuffix("\n") ? String(line.dropLast()) : line
      guard body.range(of: #"^\S+: \[?Kraken\.\S+ = ".*"$"#, options: .regularExpression) != nil,
            let equals = body.range(of: " = \"")
      else { return line }

      let inner = body[equals.upperBound ..< body.index(before: body.endIndex)]
        .replacingOccurrences(of: "\\\"", with: "\"")
        .replacingOccurrences(of: "\\\\", with: "\\")
      return body[..<equals.lowerBound] + " = " + inner + "\n"
    }

    /// Writes places and directions the way a script does, as a Vec3 without the digits that only come from rounding.
    private static func plain(_ line: String) -> String
    {
      let number = #/-?\d+\.\d{4,}(?:e-?\d+)?/#
      return line
        .replacing(#/SIMD3<Double>\(([^()]*)\)/#)
        { place in
          let numbers = place.output.1.replacing(number)
          {
            Double($0.output).map { String(($0 * 10000).rounded() / 10000) } ?? String($0.output)
          }
          return "Vec3(\(numbers))"
        }
        .replacing("SIMD3<Double>", with: "Vec3")
    }

    /// Reads the messages that lldb prints itself, like compile errors and the notes around a trap.
    private func heardErrors(_ text: String)
    {
      for line in text.components(separatedBy: "\n")
      {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        // The lldb debugger underlines the error with carets and tildes, while the console shows the input itself
        // instead.
        let underline = trimmed.allSatisfy { "^~ ".contains($0) }
        let greeting = trimmed.hasPrefix("Enter LLDB commands")
        if trimmed.isEmpty
          || underline
          || greeting
        {
          continue
        }
        if trimmed.hasPrefix("Execution interrupted")
        {
          show("stopped, the session's names are still here\n", .note)
          continue
        }

        if trimmed.hasPrefix("error:") { current?.failed = true }
        let ink: Ink = trimmed.hasPrefix("warning:") ? .warning : trimmed.hasPrefix("note:") ? .dim : .error
        show(trimmed + "\n", ink)
      }
    }

    private func finished(_ id: Int)
    {
      if !partial.isEmpty
      {
        output(partial + "\n")
        partial = ""
      }

      if id == 0
      {
        phase = .ready
        runNext()
        return
      }

      // Errors come on their own pipe, so this waits a moment for the last of them before it calls the cell clean.
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.08)
      { [weak self] in
        guard let self, let cell = current, cell.id == id else { return }

        if !cell.failed, !cell.source.hasPrefix(":") { accepted.append(cell.source) }
        answerFailed = answerFailed || cell.failed
        current = nil
        phase = .ready
        runNext()
      }
    }

    // MARK: history text

    private func show(_ text: String,
                      _ ink: Ink)
    {
      // Printed output keeps its own line breaks, so a print without a newline joins the next one.
      let printed = ink == .output || ink == .result
      let ended = text.hasSuffix("\n") || printed
      add(Entry(text: ended ? text : text + "\n",
                ink: ink))
    }

    private func add(_ entry: Entry)
    {
      entries.append(entry)
      if entry.ink != .input, answer.utf16.count < Self.historyBytes { answer += entry.text }
      length += entry.text.utf16.count

      // A runaway loop of prints drops the oldest third instead of growing without end.
      if length > Self.historyBytes
      {
        entries.removeFirst(entries.count / 3)
        length = entries.reduce(0) { $0 + $1.text.utf16.count }
        onEntry(nil)
      }
      else
      {
        onEntry(entry)
      }
      scheduleSave()
    }

    // MARK: saved history

    /// The cells and the transcript as they are written to the caches folder.
    private struct Saved: Codable
    {
      var cells: [String]
      var lines: [Line]
    }

    /// One transcript entry on disk, with its ink and icon stored by name and index.
    private struct Line: Codable
    {
      var text: String
      var ink: String
      var icon: Int?
    }

    private static var savedFile: URL
    {
      let caches = FileManager.default.urls(for: .cachesDirectory,
                                            in: .userDomainMask).first ?? FileManager.default.temporaryDirectory
      return caches.appendingPathComponent("foundation.wabi.usd", isDirectory: true)
        .appendingPathComponent("SwiftConsole", isDirectory: true)
        .appendingPathComponent("history.json")
    }

    /// Writes the history a second after the last change, so a burst of prints saves once.
    private func scheduleSave()
    {
      guard !saveScheduled else { return }

      saveScheduled = true
      DispatchQueue.main.asyncAfter(deadline: .now() + 1)
      { [weak self] in
        MainActor.assumeIsolated { self?.save(waiting: false) }
      }
    }

    /// Writes the history on a background queue, or right here when the app is quitting.
    private func save(waiting: Bool)
    {
      saveScheduled = false
      guard let data = savedData() else { return }

      let file = Self.savedFile
      let write: @Sendable () -> Void =
      {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        try? data.write(to: file,
                        options: .atomic)
      }

      if waiting { Self.writer.sync(execute: write) }
      else { Self.writer.async(execute: write) }

      // The cells used to live in the user defaults.
      UserDefaults.standard.removeObject(forKey: Self.historyKey)
    }

    private static let writer = DispatchQueue(label: "foundation.wabi.usd.swift-console-history")

    /// Encodes the history, dropping the oldest lines until it fits in the disk budget.
    private func savedData() -> Data?
    {
      var lines: [Line] = entries.compactMap
      { entry in
        guard let ink = Self.inkName(entry.ink) else { return nil }
        return Line(text: entry.text,
                    ink: ink,
                    icon: entry.icon.flatMap { PrimIcon.allCases.firstIndex(of: $0) })
      }
      var cells = history

      let encoder = JSONEncoder()
      while true
      {
        guard let data = try? encoder.encode(Saved(cells: cells, lines: lines)) else { return nil }
        if data.count <= Self.savedBytes { return data }

        if !lines.isEmpty { lines.removeFirst(max(lines.count / 4, 1)) }
        else if !cells.isEmpty { cells.removeFirst(max(cells.count / 4, 1)) }
        else { return data }
      }
    }

    /// Reads the saved history, or the cells that the user defaults held before it moved.
    private static func loadSaved() -> (cells: [String], entries: [Entry])
    {
      guard
        let data = try? Data(contentsOf: savedFile),
        let saved = try? JSONDecoder().decode(Saved.self, from: data)
      else
      {
        return (UserDefaults.standard.stringArray(forKey: historyKey) ?? [], [])
      }

      let icons = PrimIcon.allCases
      let entries = saved.lines.compactMap
      { line -> Entry? in
        guard let ink = ink(named: line.ink) else { return nil }
        let icon = line.icon.flatMap { $0 >= 0 && $0 < icons.count ? icons[$0] : nil }
        return Entry(text: line.text,
                     ink: ink,
                     icon: icon)
      }
      return (saved.cells, entries)
    }

    /// Returns the name an ink is saved under. The banner is left out, since every launch prints its own.
    private static func inkName(_ ink: Ink) -> String?
    {
      switch ink
      {
        case .input: "input"
        case .output: "output"
        case .result: "result"
        case .error: "error"
        case .warning: "warning"
        case .success: "success"
        case .accent: "accent"
        case .note: "note"
        case .dim: "dim"
        case .banner: nil
      }
    }

    private static func ink(named name: String) -> Ink?
    {
      switch name
      {
        case "input": .input
        case "output": .output
        case "result": .result
        case "error": .error
        case "warning": .warning
        case "success": .success
        case "accent": .accent
        case "note": .note
        case "dim": .dim
        default: nil
      }
    }

    /// Tells whether a line is a value that the repl printed for a name or a result.
    private static func isResult(_ line: String) -> Bool
    {
      line.range(of: #"^(\$R\d+|[A-Za-z_][A-Za-z_0-9]*): [^=]+ = "#, options: .regularExpression) != nil
    }

    /// Cuts the line where its terminal colors change and turns each color into an ink.
    private static func colored(_ line: String) -> [(String, Ink)]
    {
      var runs: [(String, Ink)] = []
      var ink = Ink.output
      var rest = Substring(line)
      while let escape = rest.range(of: "\u{1B}[")
      {
        if escape.lowerBound > rest.startIndex { runs.append((String(rest[..<escape.lowerBound]), ink)) }
        guard let end = rest[escape.upperBound...].firstIndex(of: "m") else { break }

        for code in rest[escape.upperBound ..< end].split(separator: ";")
        {
          switch code
          {
            case "0": ink = .output
            case "31",
                 "91": ink = .error
            case "32",
                 "92": ink = .success
            case "33",
                 "93": ink = .warning
            case "35",
                 "95": ink = .accent
            case "34",
                 "36",
                 "94",
                 "96": ink = .note
            case "2",
                 "90": ink = .dim
            default: break
          }
        }

        rest = rest[rest.index(after: end)...]
      }

      if !rest.isEmpty { runs.append((String(rest), ink)) }
      return runs
    }

    #if os(macOS) || os(Linux)
      /// Finds the first process under pid with the given name, which is the program that lldb runs the cells in.
      private static func descendant(of pid: pid_t,
                                     named name: String) -> pid_t?
      {
        #if os(macOS)
          var children = [pid_t](repeating: 0, count: 32)
          let count = Int(proc_listchildpids(pid, &children, Int32(children.count * MemoryLayout<pid_t>.size)))
          for child in children.prefix(max(count, 0)) where child > 0
          {
            var buffer = [CChar](repeating: 0, count: 256)
            proc_name(child, &buffer, UInt32(buffer.count))
            let bytes = buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
            if String(decoding: bytes, as: UTF8.self) == name { return child }
            if let found = descendant(of: child, named: name) { return found }
          }
        #else
          // Linux lists children under each task of /proc.
          let tasks = (try? FileManager.default.contentsOfDirectory(atPath: "/proc/\(pid)/task")) ?? []
          for task in tasks
          {
            let list = (try? String(contentsOfFile: "/proc/\(pid)/task/\(task)/children",
                                    encoding: .utf8)) ?? ""
            for child in list.split(separator: " ").compactMap({ pid_t($0) })
            {
              let comm = (try? String(contentsOfFile: "/proc/\(child)/comm", encoding: .utf8)) ?? ""
              if comm.trimmingCharacters(in: .whitespacesAndNewlines) == name { return child }
              if let found = descendant(of: child, named: name) { return found }
            }
          }
        #endif
        return nil
      }
    #endif
  }
}

extension Kraken.SwiftConsole.Phase
{
  /// The reason the session stopped, or nil while it runs.
  var failure: String?
  {
    if case let .failed(reason) = self { reason } else { nil }
  }
}
