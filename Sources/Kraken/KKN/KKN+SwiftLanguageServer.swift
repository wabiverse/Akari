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

extension Kraken
{
  /// Talks to sourcekit-lsp for the swift console, which gives completions, signatures and diagnostics as you type. The
  /// server sees one main.swift made of every cell that has run so far, followed by the input. It compiles against the
  /// same kraken module that the console imports, so names from earlier cells resolve.
  @MainActor
  final class SwiftLanguageServer
  {
    struct Completion
    {
      var label: String
      /// The type of the value, or what a call returns.
      var detail: String
      /// The first line of its documentation.
      var summary: String
      var insertText: String
      /// The utf16 columns that the completion replaces on the line that was asked about.
      var replaces: Range<Int>?
      /// The lsp completion kind, where 3 is a function, 6 is a variable and 22 is a struct.
      var kind: Int
    }

    struct Diagnostic
    {
      var line: Int
      var range: Range<Int>
      var message: String
      var isError: Bool
    }

    /// Called with the diagnostics of each version of the document.
    var onDiagnostics: ([Diagnostic]) -> Void = { _ in }

    #if !os(iOS) && !os(visionOS)
      private var child: ScriptHost.Child?
    #endif
    private var next = 0
    private var replies: [Int: (Any?) -> Void] = [:]
    private var version = 0
    private var initialized = false
    private var opened = false
    private var waiting: (() -> Void)?
    private var file: URL?
    /// The document as the server last saw it.
    private(set) var text = ""
    /// What the server started with, kept to start it again when it dies.
    private var flags: [String]?
    private var toolchain: ScriptHost.Toolchain?
    /// The folder under the caches that the server works in.
    private var name = "Console"
    /// Whether it completes the first argument of a call, which brings the server down in code that imports the module.
    private var completesFirstArguments = false
    /// How many times it has been restarted since it last stayed up, so a server that dies immediately gives up.
    private var restarts = 0

    var isRunning: Bool
    {
      #if os(iOS) || os(visionOS)
        false
      #else
        child?.process.isRunning == true
      #endif
    }

    /// Starts the server in a folder of its own, with a compile command that imports the module the way scripts get it.
    /// Every editor that keeps a server names its own folder, so their documents never meet.
    func start(module: URL,
               toolchain: ScriptHost.Toolchain,
               folder name: String = "Console")
    {
      start(flags: ScriptHost.implicitImport + [
        "-I",
        module.path,
      ],
      toolchain: toolchain,
      folder: name)
    }

    /// Starts the server for code that is whole on its own and compiles without the module.
    func startAlone(toolchain: ScriptHost.Toolchain,
                    folder name: String)
    {
      completesFirstArguments = true
      start(flags: ["-parse-as-library"],
            toolchain: toolchain,
            folder: name)
    }

    private func start(flags: [String],
                       toolchain: ScriptHost.Toolchain,
                       folder name: String)
    {
      #if !os(iOS) && !os(visionOS)
        guard child == nil, let command = ScriptHost.command("sourcekit-lsp") else { return }

        self.flags = flags
        self.toolchain = toolchain
        self.name = name

        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let folder = caches.appendingPathComponent("Kraken/\(name)", isDirectory: true)
        let main = folder.appendingPathComponent("main.swift")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? Data().write(to: main)

        let sdk = toolchain.sdkPath.isEmpty ? [] : [
          "-sdk",
          toolchain.sdkPath,
        ]
        let arguments = ["swiftc"] + sdk + flags + [main.path]
        let commands: [[String: Any]] = [[
          "directory": folder.path,
          "file": main.path,
          "arguments": arguments,
        ]]
        guard let data = try? JSONSerialization.data(withJSONObject: commands,
                                                     options: [.prettyPrinted]) else { return }
        try? data.write(to: folder.appendingPathComponent("compile_commands.json"))
        file = main

        let frames = Frames()
        do
        {
          child = try ScriptHost.launch(command.path,
                                        command.arguments,
                                        directory: folder,
                                        output: { [weak self] chunk in
                                          // The main queue keeps the messages in the order they came.
                                          for message in frames.add(chunk)
                                          {
                                            DispatchQueue.main.async { MainActor.assumeIsolated { self?.receive(message) } }
                                          }
                                        },
                                        errors: { _ in },
                                        exited: { [weak self] _ in
                                          DispatchQueue.main.async { MainActor.assumeIsolated { self?.died() } }
                                        })
        }
        catch
        {
          Console.warn("Swift is edited without completions, sourcekit-lsp didn't start: \(error)")
          return
        }

        let capabilities: [String: Any] = [
          "textDocument": [
            "completion": ["completionItem": [
              "snippetSupport": true,
              "documentationFormat": ["plaintext"],
            ]],
            "signatureHelp": ["signatureInformation": ["documentationFormat": ["plaintext"]]],
            "publishDiagnostics": [:],
            "synchronization": ["didSave": false],
          ],
        ]
        request("initialize", [
          "processId": Int(getpid()),
          "rootUri": folder.absoluteString,
          "capabilities": capabilities,
        ])
        { [weak self] _ in
          guard let self else { return }

          initialized = true
          notify("initialized", [:])
          waiting?()
          waiting = nil
        }
      #endif
    }

    func stop()
    {
      flags = nil
      #if !os(iOS) && !os(visionOS)
        child?.process.terminate()
        child = nil
      #endif
      settle()
    }

    /// Answers every question still waiting with nothing, so no completion or signature waits on a server that is gone.
    private func settle()
    {
      let waiting = replies.values
      replies.removeAll()
      initialized = false
      opened = false
      self.waiting = nil
      for reply in waiting
      {
        reply(nil)
      }
    }

    /// Starts the server again with the document it had, unless it was stopped or keeps dying.
    private func died()
    {
      #if !os(iOS) && !os(visionOS)
        guard child?.process.isRunning == false else { return }

        child = nil
      #endif
      settle()
      guard let flags, let toolchain, restarts < 3
      else
      {
        if flags != nil { Console.warn("sourcekit-lsp keeps stopping, Swift is edited without completions from here") }
        return
      }

      restarts += 1
      let document = text
      start(flags: flags,
            toolchain: toolchain,
            folder: name)
      update(document)
      // A server that stays up for a while has earned its restarts back.
      Task
      { [weak self] in
        try? await Task.sleep(for: .seconds(30))
        if self?.isRunning == true { self?.restarts = 0 }
      }
    }

    /// Hands the server the whole document, and it answers with diagnostics a moment later.
    func update(_ text: String)
    {
      self.text = text
      guard let file, isRunning else { return }
      guard initialized
      else
      {
        waiting = { [weak self] in self?.update(text) }
        return
      }

      version += 1
      let document: [String: Any] = [
        "uri": file.absoluteString,
        "version": version,
      ]
      if opened
      {
        notify("textDocument/didChange", [
          "textDocument": document,
          "contentChanges": [["text": text]],
        ])
      }
      else
      {
        opened = true
        notify("textDocument/didOpen", ["textDocument": document.merging([
          "languageId": "swift",
          "text": text,
        ]) { a, _ in a }])
      }
    }

    /// Asks what could be typed at a place in the document.
    func completions(line: Int,
                     column: Int) async -> [Completion]
    {
      guard let file,
            opened,
            completesFirstArguments
            || !Self.inFirstArgument(text,
                                     line: line,
                                     column: column) else { return [] }

      return await withCheckedContinuation
      { done in
        request("textDocument/completion", [
          "textDocument": ["uri": file.absoluteString],
          "position": [
            "line": line,
            "character": column,
          ],
        ])
        { result in
          let list = (result as? [String: Any])?["items"] ?? result
          let items = (list as? [[String: Any]]) ?? []

          // The server ranks by sortText rather than by order, which puts what fits the expected type first.
          let rank: ([String: Any]) -> String = { $0["sortText"] as? String ?? $0["label"] as? String ?? "" }
          let ranked = items.enumerated().sorted
          { a, b in
            let order = rank(a.element).compare(rank(b.element))
            return order == .orderedSame ? a.offset < b.offset : order == .orderedAscending
          }
          done.resume(returning: ranked.prefix(80).map { Self.completion($0.element) })
        }
      }
    }

    /// Asks for the signature of the call around a place and the argument being typed, or returns nil outside a call.
    func signature(line: Int,
                   column: Int) async -> (label: String, active: Range<Int>?)?
    {
      guard let file, opened else { return nil }

      return await withCheckedContinuation
      { done in
        request("textDocument/signatureHelp", [
          "textDocument": ["uri": file.absoluteString],
          "position": [
            "line": line,
            "character": column,
          ],
        ])
        { result in
          guard let help = result as? [String: Any],
                let signatures = help["signatures"] as? [[String: Any]],
                !signatures.isEmpty
          else { return done.resume(returning: nil) }

          let index = min(help["activeSignature"] as? Int ?? 0, signatures.count - 1)
          let signature = signatures[index]
          let label = signature["label"] as? String ?? ""
          let parameters = signature["parameters"] as? [[String: Any]] ?? []
          let current = signature["activeParameter"] as? Int ?? help["activeParameter"] as? Int ?? 0
          var active: Range<Int>?
          if parameters.indices.contains(current), let bounds = parameters[current]["label"] as? [Int], bounds.count == 2
          {
            active = bounds[0] ..< bounds[1]
          }

          done.resume(returning: (label, active))
        }
      }
    }

    /// Tells whether a place is in the first argument of a call, before its first comma. Version 6.4 of sourcekit-lsp
    /// traps on a completion there, right after f( or partway into its first label, and that takes the server down. The
    /// signature hint still shows the labels there.
    static func inFirstArgument(_ text: String,
                                line: Int,
                                column: Int) -> Bool
    {
      let units = Array(text.utf16)
      var offset = 0
      var row = 0
      while row < line, offset < units.count
      {
        if units[offset] == 10 { row += 1 }
        offset += 1
      }
      offset = min(offset + column, units.count)

      // Walks back to the bracket that the place sits in, skipping whole bracketed pairs on the way.
      var depth = 0
      var k = offset - 1
      while k >= 0, offset - k < 4000
      {
        switch units[k]
        {
          case 41,
               93,
               125:
            depth += 1
          case 40,
               91,
               123:
            if depth == 0 { return units[k] == 40 }
            depth -= 1
          case 44 where depth == 0:
            return false
          default:
            break
        }
        k -= 1
      }
      return false
    }

    // MARK: messages

    private static func completion(_ item: [String: Any]) -> Completion
    {
      let documentation = (item["documentation"] as? [String: Any])?["value"] as? String ?? item["documentation"] as? String ?? ""
      var replaces: Range<Int>?
      var insert = item["insertText"] as? String ?? item["label"] as? String ?? ""
      if let edit = item["textEdit"] as? [String: Any],
         let range = edit["range"] as? [String: Any],
         let start = (range["start"] as? [String: Any])?["character"] as? Int,
         let end = (range["end"] as? [String: Any])?["character"] as? Int
      {
        replaces = start ..< max(start, end)
        insert = edit["newText"] as? String ?? insert
      }

      return Completion(label: item["label"] as? String ?? "",
                        detail: item["detail"] as? String ?? "",
                        summary: documentation.split(separator: "\n").first.map(String.init) ?? "",
                        insertText: insert,
                        replaces: replaces,
                        kind: item["kind"] as? Int ?? 1)
    }

    private func receive(_ data: Data)
    {
      guard let message = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }

      if let method = message["method"] as? String
      {
        // The server asks its client questions too, and an empty answer keeps it from waiting.
        if let id = message["id"]
        {
          send([
            "jsonrpc": "2.0",
            "id": id,
            "result": NSNull(),
          ])
        }
        if method == "textDocument/publishDiagnostics", let params = message["params"] as? [String: Any]
        {
          onDiagnostics((params["diagnostics"] as? [[String: Any]] ?? []).compactMap(Self.diagnostic))
        }

        return
      }

      guard let id = message["id"] as? Int, let reply = replies.removeValue(forKey: id) else { return }
      reply(message["result"])
    }

    private static func diagnostic(_ item: [String: Any]) -> Diagnostic?
    {
      guard let range = item["range"] as? [String: Any],
            let start = range["start"] as? [String: Any],
            let end = range["end"] as? [String: Any],
            let line = start["line"] as? Int,
            let from = start["character"] as? Int,
            let to = end["character"] as? Int
      else { return nil }

      let sameLine = end["line"] as? Int == line
      return Diagnostic(line: line,
                        range: from ..< (sameLine ? max(from + 1, to) : from + 1),
                        message: item["message"] as? String ?? "",
                        isError: item["severity"] as? Int ?? 1 == 1)
    }

    private func request(_ method: String,
                         _ params: [String: Any],
                         reply: @escaping (Any?) -> Void)
    {
      next += 1
      replies[next] = reply
      send([
        "jsonrpc": "2.0",
        "id": next,
        "method": method,
        "params": params,
      ])
    }

    private func notify(_ method: String,
                        _ params: [String: Any])
    {
      send([
        "jsonrpc": "2.0",
        "method": method,
        "params": params,
      ])
    }

    private func send(_ message: [String: Any])
    {
      #if !os(iOS) && !os(visionOS)
        guard let child, let body = try? JSONSerialization.data(withJSONObject: message) else { return }

        var frame = Data("Content-Length: \(body.count)\r\n\r\n".utf8)
        frame.append(body)
        try? child.input.write(contentsOf: frame)
      #endif
    }

    /// Cuts the server output into messages, each a content length header followed by a json body.
    private final class Frames: @unchecked Sendable
    {
      private var buffer = Data()
      private let separator = Data("\r\n\r\n".utf8)

      func add(_ chunk: Data) -> [Data]
      {
        buffer.append(chunk)
        var messages: [Data] = []
        while let split = buffer.range(of: separator)
        {
          let header = String(decoding: buffer[buffer.startIndex ..< split.lowerBound], as: UTF8.self)
          let length = header.split(separator: "\r\n")
            .first { $0.lowercased().hasPrefix("content-length:") }
            .flatMap { Int($0.split(separator: ":")[1].trimmingCharacters(in: .whitespaces)) } ?? 0
          guard buffer.distance(from: split.upperBound, to: buffer.endIndex) >= length else { break }

          let end = buffer.index(split.upperBound, offsetBy: length)
          messages.append(Data(buffer[split.upperBound ..< end]))
          buffer = Data(buffer[end...])
        }

        return messages
      }
    }
  }
}
