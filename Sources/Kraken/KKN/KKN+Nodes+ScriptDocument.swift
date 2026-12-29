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

extension Kraken.Nodes.Script
{
  /// The code of one node while it is edited. The language server reads it inside the program that the node compiles as,
  /// so the points, the inputs and every helper have their names there.
  @MainActor
  final class Document: Kraken.CodeDocument
  {
    private(set) var text = ""
    var onText: (String) -> Void = { _ in }
    var onDiagnostics: ([Kraken.SwiftLanguageServer.Diagnostic]) -> Void = { _ in }

    /// gives the scene what was typed
    var commit: (String) -> Void = { _ in }

    /// the code as the scene has it
    private var kept = ""

    /// the line of the program that the code starts on
    private var start = 0

    /// the program puts this many spaces before the first line of the code
    private static let indent = 2

    var isFile: Bool
    {
      false
    }

    var isRunning: Bool
    {
      false
    }

    /// Shows code that came from the scene, unless something is being typed.
    func show(_ code: String,
              isEditing: Bool)
    {
      guard code != kept else { return }

      kept = code
      guard !isEditing || text.isEmpty else { return }

      text = code
      onText(code)
      send()
    }

    func changed(_ text: String)
    {
      guard text != self.text else { return }

      self.text = text
      send()
    }

    func left()
    {
      run()
    }

    /// Gives the scene the code, which runs it.
    func run()
    {
      guard text != kept else { return }

      kept = text
      commit(text)
    }

    func save() {}

    func halt() {}

    // MARK: the language server

    private func send()
    {
      let listing = Kraken.Nodes.Script.listing(text)
      start = listing.start
      Server.shared.show(listing.text, for: self)
    }

    func completions(line: Int,
                     column: Int) async -> [Kraken.SwiftLanguageServer.Completion]
    {
      let lines = text.components(separatedBy: "\n")
      guard lines.indices.contains(line), !Kraken.Nodes.Script.isSocket(lines[line]) else { return [] }

      if !Server.shared.isShowing(self) { send() }

      let shift = line == 0 ? Self.indent : 0
      let found = await Server.shared.language.completions(line: start + line,
                                                           column: column + shift)

      // foundation has thousands of names, and only the ones that start with what was typed help here
      let before = String(lines[line].utf16.prefix(column)) ?? ""
      let word = String(before.reversed().prefix { $0.isLetter || $0.isNumber || $0 == "_" }.reversed()).lowercased()
      return found.filter { $0.label.lowercased().hasPrefix(word) }.map
      { completion in
        var moved = completion
        moved.replaces = completion.replaces.map { max($0.lowerBound - shift, 0) ..< max($0.upperBound - shift, 0) }
        return moved
      }
    }

    /// Takes what the server found in the program and places it in the code.
    fileprivate func take(_ found: [Kraken.SwiftLanguageServer.Diagnostic])
    {
      let lines = text.components(separatedBy: "\n")
      onDiagnostics(found.compactMap
      { diagnostic in
        guard diagnostic.line >= start else { return nil }

        var placed = diagnostic
        placed.line -= start
        if placed.line == 0
        {
          let first = max(placed.range.lowerBound - Self.indent, 0)
          placed.range = first ..< max(placed.range.upperBound - Self.indent, first + 1)
        }

        // a bracket left open is only noticed after the code, so it shows on the last line
        if placed.line >= lines.count
        {
          placed.line = lines.count - 1
          placed.range = 0 ..< max(lines[placed.line].utf16.count, 1)
        }
        return placed
      })
    }
  }

  /// The language server that every node's code shares, which reads the code that was typed in last.
  @MainActor
  private final class Server
  {
    static let shared = Server()

    let language = Kraken.SwiftLanguageServer()
    private weak var shown: Document?
    private var isStarted = false

    private init()
    {
      language.onDiagnostics = { [weak self] in self?.shown?.take($0) }
    }

    func isShowing(_ document: Document) -> Bool
    {
      shown === document
    }

    func show(_ program: String,
              for document: Document)
    {
      shown = document
      language.update(program)
      start()
    }

    /// Starts the server the first time some code is shown.
    private func start()
    {
      guard !isStarted else { return }

      isStarted = true
      Task
      {
        let tools = await Task.detached(priority: .userInitiated) { try? Kraken.ScriptHost.toolchain() }.value
        guard let tools else { return }

        language.startAlone(toolchain: tools, folder: "NodeCode")
        language.update(language.text)
      }
    }
  }
}
