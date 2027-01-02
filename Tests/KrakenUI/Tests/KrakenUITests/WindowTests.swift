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

/// Looks at the window around the viewport: the top bar, the buttons over the view and the areas.
@Suite(.serialized)
struct WindowTests
{
  private func work(_ body: (KrakenApp) throws -> Void) throws
  {
    let app = try KrakenApp(scene: "Cube")
    defer { app.quit() }

    try body(app)
  }

  @Test
  func theTopBarHasItsMenus() throws
  {
    try work
    { app in
      let bar = try CGRect(x: 0,
                           y: 0,
                           width: 10000,
                           height: app.area("viewport").minY)
      for (menu, line) in [
        ("File", "Open…"),
        ("Edit", "Undo"),
        ("Render", "View Render"),
        ("Help", "About Akari"),
      ]
      {
        try app.press(menu, in: bar)
        #expect(try app.until { try app.label(line) != nil }, "\(menu) has \(line)")
        try app.key("\u{1b}", 53)
        #expect(try app.until { try app.label(line) == nil }, "escape closes \(menu)")
      }
    }
  }

  @Test
  func theViewButtonsMoveTheView() throws
  {
    try work
    { app in
      func distance() throws -> Double
      {
        let camera = try app.info("camera")
        let eye = try #require(camera["eye"] as? [Double])
        let focus = try #require(camera["focus"] as? [Double])
        let gap = SIMD3(eye) - SIMD3(focus)
        return (gap * gap).sum().squareRoot()
      }

      let before = try distance()
      let glass = try app.tip("Zoom")
      let zoom = try #require(glass)
      let at = CGPoint(x: zoom.midX, y: zoom.midY)
      try app.drag(from: at, to: CGPoint(x: at.x, y: at.y + 60))
      #expect(try app.until { try abs(distance() - before) > before * 0.1 }, "a drag on the glass zooms")

      let palm = try app.tip("Move View")
      let hand = try #require(palm)
      let cube = try app.place(of: "/World/Cube")
      try app.drag(from: CGPoint(x: hand.midX, y: hand.midY), to: CGPoint(x: hand.midX - 80, y: hand.midY))
      #expect(try app.place(of: "/World/Cube").x < cube.x - 40, "a drag on the hand slides the view")

      try app.open(tab: "Orthographic")
      #expect(try app.until { try app.info("camera")["orthographic"] as? Bool == true }, "the grid flattens the view")
      try app.open(tab: "Orthographic")
      #expect(try app.until { try app.info("camera")["orthographic"] as? Bool == false })
    }
  }

  @Test
  func anAreaTurnsIntoTheFileBrowser() throws
  {
    try work
    { app in
      let folder = app.stage.deletingLastPathComponent()
      try FileManager.default.copyItem(at: app.stage, to: folder.appendingPathComponent("Other.usda"))

      try app.press("Shading")
      let assets = try app.area("asset")
      try app.open(tab: "Editor", in: CGRect(x: assets.minX,
                                             y: assets.minY - 30,
                                             width: 60,
                                             height: 60))
      try app.press("File Browser")
      #expect(try app.until { try app.label("Other.usda") != nil }, "the folder of the scene shows")

      let row = try app.label("Other.usda")
      let other = try #require(row)
      try app.click(CGPoint(x: other.midX, y: other.midY), times: 2)
      #expect(try app.until(10)
      {
        try (app.info("hello")["scene"] as? String)?.hasSuffix("Other.usda") == true
      }, "a double click opens it")
    }
  }

  @Test
  func modesWithATabOpenIt() throws
  {
    try work
    { app in
      try app.call("select", ["paths": ["/World/Cube"]])
      var mode = "Object Mode"
      for next in [
        "Sculpt Mode",
        "Texture Paint",
        "Groom Mode",
        "Object Mode",
      ]
      {
        let view = try app.area("viewport")
        try app.press(mode, in: CGRect(x: view.minX,
                                       y: view.minY,
                                       width: view.width,
                                       height: 30))
        app.pause(0.3)
        try app.press(next)
        #expect(try app.until { try header(app) == next }, "the header says \(next)")
        mode = next
      }
    }
  }

  /// The mode that the viewport's header shows.
  private func header(_ app: KrakenApp) throws -> String?
  {
    let places = try app.places()
    let view = try app.area("viewport")
    let labels = places.all["labels"] as? [[String: Any]] ?? []
    return labels.first
    { line in
      guard let frame = places.frame(line["frame"]) else { return false }

      return frame.minX > view.minX
        && frame.minX < view.minX + 120
        && frame.minY >= view.minY
        && frame.midY < view.minY + 26
    }?["text"] as? String
  }
}
