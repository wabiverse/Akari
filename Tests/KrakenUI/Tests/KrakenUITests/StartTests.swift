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

@Suite(.serialized)
struct StartTests
{
  private let beginning = "From the Beginning"
  private let gate = SIMD2(6.0, -8.0)

  /// Opens the scene's game, runs the test on it and quits, whether or not it passed.
  private func work(_ body: (KrakenApp) throws -> Void) throws
  {
    let app = try KrakenApp(scene: "Starts")
    defer { app.quit() }

    try app.press("Game")
    try body(app)
  }

  private func hero(_ app: KrakenApp) throws -> SIMD2<Double>
  {
    let place = try app.info("game.entity", ["path": "/World/Hero"])["position"] as? [Double] ?? []
    guard place.count == 3 else { throw Failure("the game doesn't say where the hero is") }

    return SIMD2(place[0], place[2])
  }

  private func isNear(_ place: SIMD2<Double>,
                      _ other: SIMD2<Double>) -> Bool
  {
    let way = place - other
    return (way * way).sum().squareRoot() < 0.5
  }

  private func isPlaying(_ app: KrakenApp) throws -> Bool
  {
    try app.call("game.state") as? String == "playing"
  }

  @Test
  func playStartsWhereTheMenuSays() throws
  {
    try work
    { app in
      try app.press(beginning)
      try app.press("Far Gate")
      #expect(try app.until { try app.label("Far Gate") != nil }, "the button shows the choice")

      try app.open(tab: "Play", in: app.area("viewport"))
      #expect(try app.until(15) { try isPlaying(app) }, "the game plays")
      #expect(try app.until { try isNear(hero(app), gate) }, "the hero starts at the gate")
    }
  }

  @Test
  func aPausedGameStartsOverAtTheChoice() throws
  {
    try work
    { app in
      try app.open(tab: "Play", in: app.area("viewport"))
      #expect(try app.until(15) { try isPlaying(app) }, "the game plays")
      #expect(try app.until { try isNear(hero(app), SIMD2(0, 0)) }, "the hero starts where the scene has it")

      try app.call("game.pause")
      try app.press(beginning)
      try app.press("Far Gate")
      #expect(try app.until(15) { try isPlaying(app) && isNear(hero(app), gate) }, "the game starts over at the gate")
    }
  }
}
