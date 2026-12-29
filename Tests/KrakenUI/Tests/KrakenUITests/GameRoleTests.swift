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

/// Makes an object solid and gives it a start point from the In a Game panel, then finds both in the saved file.
@Suite(.serialized)
struct GameRoleTests
{
  @Test
  func anObjectGetsAPlaceInTheGame() throws
  {
    let app = try KrakenApp(scene: "Fuzz")
    defer { app.quit() }

    try app.call("select", ["paths": ["/World/Ball"]])
    try app.open(tab: "Object")
    try app.press("In a Game")
    try app.press("Solid")
    try app.press("Stays Put")
    try app.press("Falls and Rolls")
    app.pause(0.5)
    try app.key("s", 1, holding: ["command"])

    let saved = try app.wait(6)
    {
      let text = try String(contentsOf: app.stage, encoding: .utf8)
      return text.contains("physics:rigidBodyEnabled = 1") ? text : nil
    }
    #expect(saved != nil, "the ball falls in a game")
    #expect(saved?.contains("physics:collisionEnabled = 1") == true, "things run into it")

    try app.press("Solid")
    #expect(try app.until { try isSolid(app) == false }, "the switch turns it off again")
    try app.key("z", 6, holding: ["command"])
    #expect(try app.until { try isSolid(app) == true }, "undo makes it solid once more")
  }

  private func isSolid(_ app: KrakenApp) throws -> Bool?
  {
    try app.info("prim.values", ["path": "/World/Ball"])["gameSolid"] as? Bool
  }
}
