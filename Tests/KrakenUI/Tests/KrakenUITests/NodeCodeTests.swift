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
import Testing

/// Types into the code of a Swift node, which finishes names and shows mistakes as it is typed.
@Suite(.serialized)
struct NodeCodeTests
{
  private let ground = "/World/Ground"
  private let graph = "/World/Ground/Nodes"

  /// Puts a Swift node on the ground's wire and clicks into its code.
  private func work(_ body: (KrakenApp) throws -> Void) throws
  {
    let app = try KrakenApp(scene: "Nodes")
    defer { app.quit() }

    try app.call("select", ["paths": [ground]])
    try app.open(tab: "Nodes")
    try app.press("New Mesh Nodes")
    _ = try app.until { try (app.call("nodes.list", ["path": ground]) as? [String]) == [graph] }
    try app.call("nodes.open", ["graph": graph])

    let from = try app.place(node: "inputs", "out:geometry")
    let to = try app.place(node: "outputs", "in:geometry")
    try app.add("Swift",
                to: graph,
                at: CGPoint(x: (from.x + to.x) / 2, y: (from.y + to.y) / 2))
    try app.click(app.place(node: "Swift"))
    let middle = try box(app)
    try app.click(middle)

    // keys go wherever the caret is, so typing without it tests nothing
    var caret: CGRect?
    let isIn = try app.until
    {
      let places = try app.places()
      caret = places.frame(places.all["caret"])
      return caret?.contains(middle) == true
    }
    guard isIn
    else
    {
      let now = try box(app)
      throw Failure("the click at \(middle) left the caret in \(caret.map { "\($0)" } ?? "no text"), the code is at \(now)")
    }

    try body(app)
  }

  /// Where the middle of the code shows once it stops moving, which is above the note that says how to run it.
  private func box(_ app: KrakenApp) throws -> CGPoint
  {
    let note = "command return runs it, once for every point"
    if try app.label(note) == nil { _ = try? app.call("ui.reveal", ["label": note]) }

    var last: CGRect?
    let steady = try app.wait
    { () -> CGRect? in
      let now = try app.label(note)
      defer { last = now }
      return now == last ? now : nil
    }
    guard let steady else { throw Failure("the node shows no code") }

    return CGPoint(x: steady.midX, y: steady.minY - 100)
  }

  /// Types over all of the code.
  private func write(_ code: String,
                     _ app: KrakenApp) throws
  {
    try app.key("a", 0, holding: ["command"])
    for letter in code
    {
      try app.key(String(letter), letter == " " ? 49 : 0)
    }
  }

  /// The code of the node as the scene has it.
  private func code(_ app: KrakenApp) throws -> String?
  {
    let nodes = try app.graph(graph)["nodes"] as? [[String: Any]] ?? []
    return nodes.first?["code"] as? String
  }

  /// The mistake that shows under the code, with the number of its line.
  private func mistake(_ app: KrakenApp) throws -> String?
  {
    let labels = try app.places().all["labels"] as? [[String: Any]] ?? []
    return labels.compactMap { $0["text"] as? String }.first { $0.hasPrefix("1: ") }
  }

  @Test
  func aNameIsFinishedAndTheCodeRuns() throws
  {
    try work
    { app in
      try write("position += norma", app)

      // the language server starts with the first code that shows, which takes a while in a new home
      #expect(try app.until(60) { try app.label("normal") != nil }, "the name shows up in the list")
      try app.key("\r", 36)
      #expect(try app.until { try app.label("normal") == nil }, "return takes it and puts the list away")

      try app.key("\r", 36, holding: ["command"])
      #expect(try app.until { try code(app) == "position += normal" }, "command return gives the scene the code")
      #expect(try app.until(60) { try (app.graph(graph)["faults"] as? [String: String])?.isEmpty == true }, "and it runs")
    }
  }

  @Test
  func aMistakeShowsUntilItIsFixed() throws
  {
    try work
    { app in
      try write("position += nope", app)
      #expect(try app.until(60) { try mistake(app)?.contains("nope") == true }, "the mistake shows on its line")

      try write("position += normal", app)

      // mistakes hide while typing and come back after a pause, and the list may stay open since normalize fits too
      app.pause(2)
      #expect(try app.until(60) { try mistake(app) == nil }, "and goes once it is fixed")
    }
  }
}
