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

/// Keys values by hand with the diamonds beside them, and checks that they move with the playhead.
@Suite(.serialized)
struct KeyTests
{
  private let ground = "/World/Ground"
  private let graph = "/World/Ground/Nodes"

  private func work(_ scene: String,
                    _ body: (KrakenApp) throws -> Void) throws
  {
    let app = try KrakenApp(scene: scene)
    defer { app.quit() }

    try app.call("timeline", [
      "start": 1,
      "end": 40,
    ])
    try go(app, to: 1)
    try body(app)
  }

  private func go(_ app: KrakenApp,
                  to frame: Int) throws
  {
    try app.call("timeline", ["frame": frame])
    app.pause(0.4)
  }

  /// Clicks the diamond at the end of a slider's row.
  private func key(_ app: KrakenApp,
                   _ slider: String) throws
  {
    if try app.slider(slider) == nil { _ = try? app.call("ui.reveal", ["slider": slider]) }
    guard let frame = try app.wait(for: { try app.slider(slider) })?.frame else { throw Failure("no slider \(slider) is showing") }

    guard let mark = try app.mark(beside: frame) else { throw Failure("no diamond is showing beside \(slider)") }

    try app.click(CGPoint(x: mark.midX, y: mark.midY))
    app.pause(0.3)
  }

  private func faces(_ app: KrakenApp) throws -> Int
  {
    try app.graph(graph)["faces"] as? Int ?? -1
  }

  @Test
  func aNodeValueFollowsItsKeys() throws
  {
    try work("Nodes")
    { app in
      try app.call("select", ["paths": [ground]])
      try app.open(tab: "Nodes")
      try app.press("New Mesh Nodes")
      try app.call("nodes.open", ["graph": graph])
      let from = try app.place(node: "inputs", "out:geometry")
      let to = try app.place(node: "outputs", "in:geometry")
      try app.add("Subdivide",
                  to: graph,
                  at: CGPoint(x: (from.x + to.x) / 2, y: (from.y + to.y) / 2))
      #expect(try app.until { try faces(app) == 4 }, "one level gives four faces")

      try app.click(app.place(node: "Subdivide"))
      try key(app, "Levels")
      try go(app, to: 20)
      try app.slide("Levels", by: 0.3)
      #expect(try app.until { try faces(app) > 4 }, "dragging the value changes the mesh on this frame")
      let many = try faces(app)
      try key(app, "Levels")

      try go(app, to: 1)
      #expect(try app.until { try faces(app) == 4 }, "the first key still holds on its own frame")
      try go(app, to: 20)
      #expect(try app.until { try faces(app) == many }, "and the second one on its own")
    }
  }

  @Test
  func theWindFollowsItsKeys() throws
  {
    try work("Cloth")
    { app in
      try app.call("view", ["view": "camera"])
      try app.click(app.place(of: "/World/Ball"))
      try app.open(tab: "Cloth")
      try app.press("Robe")
      try app.press("Sheet")
      try app.press("Cut and Drape")
      #expect(try app.until { try app.info("cloth.info")["running"] as? Bool == true }, "the sheet drapes")

      func wind() throws -> Double
      {
        try app.info("cloth.info")["wind"] as? Double ?? -1
      }

      try key(app, "Wind")
      try go(app, to: 20)
      try app.slide("Wind", by: 0.4)
      let strong = try wind()
      #expect(strong > 1, "the drag turns the wind up")
      try key(app, "Wind")

      try go(app, to: 1)
      #expect(try app.until { try wind() < 0.01 }, "it is still on the first key")
      try go(app, to: 20)
      #expect(try app.until { try abs(wind() - strong) < 0.01 }, "and blows again on the second")
    }
  }
}
