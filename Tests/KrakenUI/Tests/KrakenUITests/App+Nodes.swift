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

/// Works the node editor the way a hand would.
extension KrakenApp
{
  /// What a graph holds, as the scene has it.
  func graph(_ path: String) throws -> [String: Any]
  {
    try info("nodes.info", ["graph": path])
  }

  /// The titles of a graph's nodes.
  func nodes(_ path: String) throws -> [String]
  {
    let nodes = try graph(path)["nodes"] as? [[String: Any]] ?? []
    return nodes.compactMap { $0["title"] as? String }.sorted()
  }

  /// Where part of a node shows, such as its header or one of its sockets.
  func spot(_ node: String,
            _ part: String) throws -> CGPoint?
  {
    let places = try places()
    let nodes = places.all["nodes"] as? [String: [String: Any]]
    return places.point(nodes?[node]?[part])
  }

  func place(node: String,
             _ part: String = "header") throws -> CGPoint
  {
    guard let point = try wait(for: { try spot(node, part) }) else { throw Failure("no \(part) on \(node)") }

    return point
  }

  /// Presses Shift A, types a node's name and presses return, then clicks to put the node down.
  func add(_ name: String,
           to graph: String,
           at point: CGPoint) throws
  {
    try move(to: point)
    try key("A", 0, holding: ["shift"])
    for letter in name.lowercased()
    {
      try key(String(letter), letter == " " ? 49 : 0)
    }
    try key("\r", 36)
    #expect(try until { try nodes(graph).contains(name) }, "return adds the \(name) node")
    try click(point)
  }

  // MARK: whole graphs at once, for tests of what they do and not of the editor

  /// puts a graph of game logic on a prim, and gives its path
  func logic(on path: String) throws -> String
  {
    let made = try call("nodes.make", [
      "path": path,
      "purpose": "game",
    ])
    guard let graph = made as? String else { throw Failure("no logic was made on \(path)") }

    return graph
  }

  /// adds a node by its title, and gives its path
  func node(_ graph: String,
            _ title: String) throws -> String
  {
    let made = try call("nodes.add", [
      "graph": graph,
      "kind": title,
    ])
    guard let node = made as? String else { throw Failure("no \(title) node was added") }

    return node
  }

  /// adds nodes that follow each other, and gives their paths
  func flow(_ graph: String,
            _ titles: [String]) throws -> [String]
  {
    let nodes = try titles.map { try node(graph, $0) }
    for (from, to) in zip(nodes, nodes.dropFirst())
    {
      try wire(graph, (from, "then"), (to, "run"))
    }
    return nodes
  }

  func set(_ graph: String,
           _ node: String,
           _ input: String,
           _ value: Any) throws
  {
    try call("nodes.set", [
      "graph": graph,
      "node": node,
      "input": input,
      "value": value,
    ])
  }

  func wire(_ graph: String,
            _ from: (node: String, output: String),
            _ to: (node: String, input: String)) throws
  {
    try call("nodes.wire", [
      "graph": graph,
      "from": from.node,
      "output": from.output,
      "node": to.node,
      "input": to.input,
    ])
  }

  func wire(_ from: (node: String, socket: String),
            _ to: (node: String, socket: String)) throws
  {
    try drag(from: place(node: from.node, "out:" + from.socket),
             to: place(node: to.node, "in:" + to.socket))
    pause(0.3)
  }
}
