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

/// Opens menus and looks at what is drawn over them.
@Suite(.serialized)
struct MenuTests
{
  @Test
  func everythingInTheAddMenuHasAnIcon() throws
  {
    let app = try KrakenApp(scene: "Boxes")
    defer { app.quit() }

    let viewport = try app.area("viewport")
    try app.move(to: CGPoint(x: viewport.midX, y: viewport.midY))
    try app.key("A", 0, holding: ["shift"])

    let found = try app.wait
    {
      let entries = try app.places().all["menu"] as? [[String: Any]] ?? []
      return entries.isEmpty ? nil : entries
    }
    let entries = try #require(found, "shift a opens the menu")
    let titles = entries.compactMap { ($0["titles"] as? [String])?.joined(separator: " > ") }
    for title in [
      "Mesh > Cube",
      "Text",
      "Title > Image",
      "Light > Sun",
      "Empty > Plain Axes",
    ]
    {
      #expect(titles.contains(title), "the menu has \(title)")
    }

    let bare = zip(titles, entries).filter { $1["icon"] as? Bool != true }.map(\.0)
    #expect(bare.isEmpty, "every entry has an icon, not \(bare)")
  }

  @Test
  func aTooltipGoesAwayWithItsButton() throws
  {
    let app = try KrakenApp(scene: "GameNodes")
    defer { app.quit() }

    try app.press("Game")
    let saves = try app.wait(for: { try app.label("Saves") })
    let bar = try #require(saves)
    let button = try app.tip("Play",
                             in: CGRect(x: 0,
                                        y: bar.minY - 20,
                                        width: 10000,
                                        height: 40))
    let play = try #require(button)

    /// whether a tooltip with the name of the button shows
    func isShown(_ name: String) throws -> Bool
    {
      let words = try app.places().all["tooltip"] as? String
      return words?.components(separatedBy: "\n").first == name
    }

    let middle = CGPoint(x: play.midX, y: play.midY)
    try app.move(to: middle)
    #expect(try app.until { try isShown("Play") }, "the button says what it does")

    try app.move(to: CGPoint(x: middle.x, y: middle.y + 200))
    #expect(try app.until { try !isShown("Play") }, "it stops once the pointer is somewhere else")

    try app.move(to: middle)
    #expect(try app.until { try isShown("Play") })
    try app.click(middle)
    let isPlaying = try app.until(20) { try app.call("game.state") as? String == "playing" }
    try #require(isPlaying, "the game plays")
    app.pause(1.5)
    #expect(try !isShown("Play") && !isShown("Pause"), "no tooltip stays over the game")
  }

  @Test
  func anAreaOutlineStaysUnderAnOpenMenu() throws
  {
    let app = try KrakenApp(scene: "Boxes")
    defer { app.quit() }

    // the timeline's editor menu opens upward, across the bottom edge of the viewport
    let timeline = try app.area("Timeline")
    let viewport = try app.area("viewport")

    // a little of the viewport shows through the menu, so its first image has to be there in both pictures
    let onAxis = try app.pictured(CGPoint(x: viewport.minX + viewport.width * 0.25,
                                          y: viewport.minY + viewport.height * 0.47))
    #expect(try app.until(10)
    {
      try app.picture().contrast(around: onAxis,
                                 radius: 20) > 0.1
    }, "the viewport draws its grid")
    try app.click(CGPoint(x: timeline.minX + 20, y: timeline.minY + 15))

    // the pointer leaves the menu to the side, so the row it lights up stays the same in both pictures
    let side = timeline.minX + timeline.width * 0.9
    try app.move(to: CGPoint(x: side, y: timeline.minY + 15))
    app.pause(0.3)
    let before = try app.picture()

    try app.move(to: CGPoint(x: side, y: viewport.midY))
    app.pause(0.3)
    let after = try app.picture()

    /// returns how much the bottom edge of the viewport changed at a distance from its left side
    func change(at x: Double) throws -> Double
    {
      let edge = try app.pictured(CGPoint(x: viewport.minX + x, y: viewport.maxY - 0.5))
      return after.difference(from: before,
                              around: edge,
                              radius: 3)
    }

    #expect(try change(at: viewport.width * 0.8) > 0.01, "the viewport gets its outline beside the menu")
    for x in [150.0, 300.0, 450.0]
    {
      #expect(try change(at: x) < 0.002, "and the outline isn't drawn over the menu")
    }
  }
}
