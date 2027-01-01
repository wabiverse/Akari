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

/// Works in the swift console from outside, the way Tools/kraken-console.swift does.
@Suite(.serialized)
struct ConsoleTests
{
  /// Runs a cell and returns what it printed once it is done. The first one builds the module, which takes a while.
  private func run(_ code: String,
                   _ app: KrakenApp) throws -> (text: String, failed: Bool)
  {
    try app.call("console.run", ["code": code])
    let done = try app.wait(110)
    { () -> [String: Any]? in
      let answer = try app.info("console.read")
      return answer["done"] as? Bool == true ? answer : nil
    }
    let answer = try #require(done, "the cell comes to an end")
    return (answer["text"] as? String ?? "", answer["failed"] as? Bool ?? false)
  }

  @Test
  func aCellFromOutsideWorksOnTheOpenScene() throws
  {
    let app = try KrakenApp(scene: "Boxes")
    defer { app.quit() }

    let first = try run("let count = scene.prims.count\nprint(\"there are \\(count)\")", app)
    #expect(!first.failed)
    #expect(first.text.contains("there are "), "what it prints comes back")
    #expect(!first.text.contains("there are 0"), "and it sees the open scene")

    let second = try run("print(\"still \\(count)\")", app)
    #expect(second.text.contains("still "), "names stay for the next cell")
    #expect(!second.text.contains("there are "), "and each answer is its own")

    let wrong = try run("let broken: Int = \"no\"", app)
    #expect(wrong.failed, "a cell that doesn't compile says so")
    #expect(try !run("print(count)", app).failed, "and the session goes on")
  }

  @Test
  func aPlaceIsPrintedTheWayAScriptWritesIt() throws
  {
    let app = try KrakenApp(scene: "Boxes")
    defer { app.quit() }

    let one = try run("print(Vec3(-10.199999809265137, 2.5, 100))", app)
    #expect(one.text.contains("Vec3(-10.2, 2.5, 100.0)"), "it printed \(one.text)")

    let several = try run("print([Vec3(1, 2, 3), Vec3(0, 0.12345678, 0)])", app)
    #expect(several.text.contains("[Vec3(1.0, 2.0, 3.0), Vec3(0.0, 0.1235, 0.0)]"), "it printed \(several.text)")
  }

  @Test
  func aCellGoesOnWhenAProgramItStartedEnds() throws
  {
    let app = try KrakenApp(scene: "Boxes")
    defer { app.quit() }

    let cell = """
      let sleeper = Process()
      sleeper.executableURL = URL(fileURLWithPath: "/bin/sleep")
      sleeper.arguments = ["0.5"]
      try sleeper.run()
      let end = Date().addingTimeInterval(2)
      while Date() < end { _ = scene.prims.count }
      print("went on")
      """
    let answer = try run(cell, app)
    #expect(!answer.failed)
    #expect(answer.text.contains("went on"), "the line to the app holds: \(answer.text)")
  }

  @Test
  func aStoppedCellLeavesNoReplyBehind() throws
  {
    let app = try KrakenApp(scene: "Boxes")
    defer { app.quit() }

    _ = try run("let count = scene.prims.count", app)
    try app.call("console.run", ["code": "while true { _ = scene.prims.count }"])
    Thread.sleep(forTimeInterval: 2)
    try app.call("console.stop")

    let after = try run("for _ in 0 ..< 3 { print(game.state, scene.prims.count == count) }", app)
    #expect(after.text.components(separatedBy: "stopped true").count == 4, "every call gets its own answer: \(after.text)")
  }
}
