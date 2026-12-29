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

/// Works the node editor by hand: adding nodes with Shift A, wiring them, dragging values and packing nodes away.
@Suite(.serialized)
struct NodeTests
{
  private let ground = "/World/Ground"
  private let graph = "/World/Ground/Nodes"

  /// Opens the scene, puts a graph on the ground from the node editor and runs the test on it.
  private func work(_ body: (KrakenApp) throws -> Void) throws
  {
    let app = try KrakenApp(scene: "Nodes")
    defer { app.quit() }

    try app.call("select", ["paths": [ground]])
    try app.open(tab: "Nodes")
    try app.press("New Mesh Nodes")
    #expect(try app.until { try graphs(app) == [graph] }, "the button puts a graph on the ground")

    // the first use of the editor opens it through the same call the modifier's button makes
    try app.call("nodes.open", ["graph": graph])
    #expect(try app.until { try app.spot("outputs", "in:geometry") != nil }, "the editor shows the graph")
    try body(app)
  }

  private func graphs(_ app: KrakenApp) throws -> [String]
  {
    try app.call("nodes.list", ["path": ground]) as? [String] ?? []
  }

  private func nodes(_ app: KrakenApp,
                     _ path: String? = nil) throws -> [String]
  {
    try app.nodes(path ?? graph)
  }

  private func count(_ app: KrakenApp,
                     _ what: String) throws -> Int
  {
    try app.graph(graph)[what] as? Int ?? -1
  }

  @Test
  func shiftAAddsANodeAndAWireTakesIt() throws
  {
    try work
    { app in
      let from = try app.place(node: "inputs", "out:geometry")
      let to = try app.place(node: "outputs", "in:geometry")
      #expect(try count(app, "faces") == 1)

      try app.add("Subdivide",
                  to: graph,
                  at: CGPoint(x: (from.x + to.x) / 2, y: (from.y + to.y) / 2))
      #expect(try app.until { try count(app, "faces") == 4 }, "a node put down on a wire goes into it")
    }
  }

  @Test
  func draggedWiresShapeTheMesh() throws
  {
    try work
    { app in
      let from = try app.place(node: "inputs", "out:geometry")
      let to = try app.place(node: "outputs", "in:geometry")
      try app.add("Box",
                  to: graph,
                  at: CGPoint(x: (from.x + to.x) / 2, y: from.y + 90))
      try app.wire(("Box", "geometry"), ("outputs", "geometry"))
      #expect(try app.until { try count(app, "faces") == 6 }, "the box takes the place of the ground")

      try app.key("z", 6, holding: ["command"])
      #expect(try app.until { try count(app, "faces") == 1 }, "undo gives the ground back")
    }
  }

  @Test
  func draggingAValueRunsTheGraph() throws
  {
    try work
    { app in
      let from = try app.place(node: "inputs", "out:geometry")
      let to = try app.place(node: "outputs", "in:geometry")
      try app.add("Subdivide",
                  to: graph,
                  at: CGPoint(x: (from.x + to.x) / 2, y: (from.y + to.y) / 2))
      _ = try app.until { try count(app, "faces") == 4 }

      let value = try app.place(node: "Subdivide", "value:levels")
      try app.drag(from: value, to: CGPoint(x: value.x + 60, y: value.y))
      #expect(try app.until { try count(app, "faces") >= 16 }, "more levels give more faces")

      try app.move(to: app.place(node: "Subdivide"))
      try app.key("m", 46)
      #expect(try app.until { try count(app, "faces") == 1 }, "a muted node lets the ground through")
    }
  }

  @Test
  func nodesPackAwayIntoOne() throws
  {
    try work
    { app in
      let from = try app.place(node: "inputs", "out:geometry")
      let to = try app.place(node: "outputs", "in:geometry")
      try app.add("Subdivide",
                  to: graph,
                  at: CGPoint(x: (from.x + to.x) / 2, y: (from.y + to.y) / 2))
      _ = try app.until { try count(app, "faces") == 4 }

      try app.key("g", 5, holding: ["command"])
      #expect(try app.until { try nodes(app) == ["Group"] }, "the node goes away inside a new one")
      #expect(try count(app, "faces") == 4, "and shapes the mesh as before")
      #expect(try nodes(app, graph + "/Group") == ["Subdivide"])

      try app.move(to: app.place(node: "Group"))
      try app.key("\t", 48)
      #expect(try app.until { try app.spot("Subdivide", "header") != nil }, "tab goes inside")
      try app.key("\t", 48)
      #expect(try app.until { try app.spot("Group", "header") != nil }, "and back out")

      try app.key("g", 5, holding: [
        "command",
        "option",
      ])
      #expect(try app.until { try nodes(app) == ["Subdivide"] }, "it can be taken apart again")
      #expect(try app.until { try count(app, "faces") == 4 })
    }
  }

  @Test
  func deletingLetsTheWireHeal() throws
  {
    try work
    { app in
      let from = try app.place(node: "inputs", "out:geometry")
      let to = try app.place(node: "outputs", "in:geometry")
      try app.add("Subdivide",
                  to: graph,
                  at: CGPoint(x: (from.x + to.x) / 2, y: (from.y + to.y) / 2))
      _ = try app.until { try count(app, "faces") == 4 }

      try app.move(to: app.place(node: "Subdivide"))
      try app.key("x", 7, holding: ["control"])
      #expect(try app.until { try nodes(app).isEmpty })
      #expect(try app.until { try count(app, "faces") == 1 }, "the ground is wired straight through again")
    }
  }
}
