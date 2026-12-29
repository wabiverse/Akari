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

/// Builds game logic out of nodes by hand and plays it.
@Suite(.serialized)
struct LogicTests
{
  private let crate = "/World/Crate"
  private let logic = "/World/Crate/Logic"

  /// Opens the scene, puts logic on the crate from the node tab and runs the test on it.
  private func work(_ body: (KrakenApp) throws -> Void) throws
  {
    let app = try KrakenApp(scene: "Logic")
    defer { app.quit() }

    try app.call("select", ["paths": [crate]])
    try app.open(tab: "Nodes")
    try app.press("New Game Logic")
    #expect(try app.until { try app.call("nodes.list", ["path": crate]) as? [String] == [logic] })

    try app.call("nodes.open", ["graph": logic])
    app.pause(0.5)
    try body(app)
  }

  private func spin(_ app: KrakenApp) throws -> Double
  {
    let turn = try app.info("game.entity", ["path": crate])["rotation"] as? [NSNumber] ?? []
    return turn.count > 1 ? turn[1].doubleValue : 0
  }

  private func height(_ app: KrakenApp) throws -> Double
  {
    let place = try app.info("game.entity", ["path": crate])["position"] as? [NSNumber] ?? []
    return place.count > 1 ? place[1].doubleValue : 0
  }

  /// Adds two nodes side by side and wires the first one's flow into the second.
  private func pair(_ app: KrakenApp,
                    _ event: String,
                    _ action: String,
                    y: Double) throws
  {
    let area = try app.area("Node Editor")
    try app.add(event,
                to: logic,
                at: CGPoint(x: area.minX + area.width * 0.2, y: area.minY + area.height * y))
    try app.add(action,
                to: logic,
                at: CGPoint(x: area.minX + area.width * 0.6, y: area.minY + area.height * y))
    try app.wire((event.filter { $0 != " " }, "then"), (action.filter { $0 != " " }, "run"))
  }

  @Test
  func wiredNodesMoveTheCrate() throws
  {
    try work
    { app in
      try pair(app,
               "Every Frame",
               "Turn By",
               y: 0.3)
      try app.call("nodes.set", [
        "graph": logic,
        "node": logic + "/TurnBy",
        "input": "speed",
        "value": [0, 90, 0],
      ])

      try app.call("game.play")
      let start = try spin(app)
      #expect(try app.until { try abs(spin(app) - start) > 10 }, "the crate turns while the game plays")
      #expect(try abs(height(app) - 0.5) < 0.01, "and stays where it stands")
    }
  }

  /// how far around the crate faces, from 0 up to 360 degrees
  private func heading(_ app: KrakenApp) throws -> Double
  {
    let turn = try app.info("game.entity", ["path": crate])["rotation"] as? [NSNumber] ?? []
    guard turn.count == 3 else { throw Failure("the game knows no crate") }

    // angles past 90 degrees around y read back as half turns around x and z
    let y = turn[1].doubleValue
    let around = abs(turn[0].doubleValue) > 90 ? 180 - y : y
    return around < 0 ? around + 360 : around
  }

  @Test
  func aTurnFromTheStartGoesAllTheWayAround() throws
  {
    try work
    { app in
      try pair(app,
               "On Start",
               "Turn By",
               y: 0.3)
      try app.call("game.play")

      for quarter in 0 ..< 4
      {
        let part = Double(quarter) * 90 + 20 ... Double(quarter) * 90 + 70
        #expect(try app.until { try part.contains(heading(app)) }, "the crate passes \(part) degrees")
      }
      #expect(try app.until { try heading(app) < 45 }, "and comes back around to the front")
      #expect(try abs(height(app) - 0.5) < 0.01, "without leaving its place")
    }
  }

  @Test
  func aHeldKeyLiftsTheCrate() throws
  {
    try work
    { app in
      try pair(app,
               "Key Held",
               "Move By",
               y: 0.3)
      try app.call("nodes.set", [
        "graph": logic,
        "node": logic + "/MoveBy",
        "input": "speed",
        "value": [0, 1, 0],
      ])

      try app.call("nodes.set", [
        "graph": logic,
        "node": logic + "/KeyHeld",
        "input": "key",
        "value": "W",
      ])

      try app.call("game.play")
      app.pause(0.5)
      #expect(try abs(height(app) - 0.5) < 0.01, "nothing moves until the key is down")

      try app.call("game.input", [
        "key": "W",
        "pressed": true,
      ])
      #expect(try app.until { try height(app) > 0.8 }, "it rises while the key is held")

      try app.call("game.input", [
        "key": "W",
        "pressed": false,
      ])
      app.pause(0.3)
      let top = try height(app)
      app.pause(0.5)
      #expect(try abs(height(app) - top) < 0.02, "and stops when it is let go")
    }
  }

  private func flash(_ app: KrakenApp) throws -> Double
  {
    try (app.info("game.hud")["flash"] as? NSNumber)?.doubleValue ?? 0
  }

  @Test
  func aFlashClearsByItself() throws
  {
    try work
    { app in
      try pair(app,
               "Key Pressed",
               "Flash Screen",
               y: 0.3)
      try app.call("nodes.set", [
        "graph": logic,
        "node": logic + "/KeyPressed",
        "input": "key",
        "value": "F",
      ])

      try app.call("game.play")
      app.pause(0.5)
      #expect(try flash(app) == 0, "nothing flashes until the key is down")

      try app.call("game.input", [
        "key": "F",
        "pressed": true,
      ])
      #expect(try app.until { try flash(app) > 0 }, "the key flashes the screen")
      #expect(try app.until { try flash(app) == 0 }, "and the flash clears while the key is still down")
    }
  }
}
