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

/// Every test in the suite opens a window of its own, so they take turns.
@Suite(.serialized)
struct ClothTests
{
  private let ball = "/World/Ball"

  /// Opens the scene, runs the test on it and quits, whether or not it passed.
  private func work(_ body: (KrakenApp) throws -> Void) throws
  {
    let app = try KrakenApp(scene: "Cloth")
    defer { app.quit() }

    try app.call("view", ["view": "camera"])
    try body(app)
  }

  private func cloth(_ app: KrakenApp) throws -> [String: Any]
  {
    try app.info("cloth.info")
  }

  private func high(_ app: KrakenApp) throws -> Double
  {
    try (cloth(app)["high"] as? [Double])?[1] ?? -.infinity
  }

  private func low(_ app: KrakenApp) throws -> Double
  {
    try (cloth(app)["low"] as? [Double])?[1] ?? .infinity
  }

  /// The points of the garment the viewport shows, each with where it is in the window.
  private func shown(_ app: KrakenApp) throws -> [(point: Int, pinned: Bool, at: CGPoint)]
  {
    let places = try app.places()
    return (places.all["cloth"] as? [[String: Any]] ?? []).compactMap
    {
      guard let point = $0["point"] as? Int, let at = places.point($0["at"]) else { return nil }

      return (point, $0["pinned"] as? Bool ?? false, at)
    }
  }

  /// Where the button is that takes a name off its list.
  private func minus(_ app: KrakenApp,
                     beside name: String) throws -> CGRect?
  {
    let places = try app.places()
    let labels = places.all["labels"] as? [[String: Any]] ?? []
    let rows = labels.filter { $0["text"] as? String == name }.compactMap { places.frame($0["frame"]) }

    let tips = places.all["tips"] as? [[String: Any]] ?? []
    return tips.filter { $0["name"] as? String == "Remove" }
      .compactMap { places.frame($0["frame"]) }
      .first { button in rows.contains { abs($0.midY - button.midY) < 12 } }
  }

  /// Cuts a sheet over the ball from the panel, by hand.
  private func drapeSheet(_ app: KrakenApp) throws
  {
    try app.click(app.place(of: ball))
    #expect(try app.until { try (app.info("stage")["selection"] as? [String]) == [ball] }, "a click selects the ball")

    try app.open(tab: "Cloth")
    try app.press("Robe")
    try app.press("Sheet")
    try app.press("Cut and Drape")
    #expect(try app.until { try cloth(app)["running"] as? Bool == true }, "the new sheet drapes")
  }

  @Test
  func aSheetDrapesOverTheSelectedMesh() throws
  {
    try work
    { app in
      try drapeSheet(app)
      #expect(try cloth(app)["colliders"] as? [String] == [ball])

      // it falls, comes to rest on top of the ball and hangs down its sides
      #expect(try app.until(8) { try low(app) < 0.55 }, "the sheet hangs down")
      app.pause(1)
      let top = try high(app)
      #expect(top > 0.895 && top < 0.96, "the sheet rests on the ball, its top is at \(top)")
    }
  }

  @Test
  func theHandPullsAndLetsGo() throws
  {
    try work
    { app in
      try drapeSheet(app)
      _ = try app.until(8) { try low(app) < 0.55 }
      app.pause(0.5)

      let before = try high(app)
      let top = try #require(try shown(app).min { $0.at.y < $1.at.y })
      let from = CGPoint(x: top.at.x, y: top.at.y + 6)
      try app.drag(from: from,
                   to: CGPoint(x: from.x + 30, y: from.y - 110),
                   letGo: false)
      app.pause(0.4)
      let pulled = try high(app)
      #expect(pulled > before + 0.08, "the cloth follows the hand, from \(before) to \(pulled)")

      try app.release()
      #expect(try app.until(6) { try high(app) < pulled - 0.05 }, "the cloth falls again once it is let go")
    }
  }

  @Test
  func shiftClickPinsAndUnpins() throws
  {
    try work
    { app in
      try drapeSheet(app)
      _ = try app.until(8) { try low(app) < 0.55 }
      app.pause(0.5)

      let top = try #require(try shown(app).min { $0.at.y < $1.at.y })
      let spot = CGPoint(x: top.at.x, y: top.at.y + 6)
      try app.click(spot, holding: ["shift"])
      #expect(try app.until { try (cloth(app)["pins"] as? [Int])?.count == 1 }, "a shift click pins the cloth")

      let pin = try #require(try shown(app).first { $0.pinned })
      try app.click(CGPoint(x: pin.at.x, y: pin.at.y + 1), holding: ["shift"])
      #expect(try app.until { try (cloth(app)["pins"] as? [Int])?.isEmpty == true }, "another lets it go")

      try app.press("Pin Top Edge")
      #expect(try app.until { try (cloth(app)["pins"] as? [Int])?.isEmpty == false })
      try app.press("Clear Pins")
      #expect(try app.until { try (cloth(app)["pins"] as? [Int])?.isEmpty == true })
    }
  }

  @Test
  func anyMeshBecomesACollider() throws
  {
    try work
    { app in
      try drapeSheet(app)
      try app.press("Pick Collider")
      try app.click(app.place(of: "/World/Block"))
      #expect(try app.until
      {
        try (cloth(app)["colliders"] as? [String]) == [
          ball,
          "/World/Block",
        ]
      }, "the clicked mesh is a collider")

      // the list is just above this button, and the outliner names the ball too
      _ = try? app.call("ui.reveal", ["label": "Pick Collider"])
      guard let button = try app.wait(for: {
        try minus(app,
                  beside: "Ball")
      }) else { throw app.missing("minus beside the ball") }

      try app.click(CGPoint(x: button.midX, y: button.midY))
      #expect(try app.until { try (cloth(app)["colliders"] as? [String]) == ["/World/Block"] }, "it comes off the list")

      // with nothing under it the sheet falls past the ball
      #expect(try app.until(8) { try high(app) < 0.6 }, "the cloth falls once the ball is out of the way")
    }
  }

  @Test
  func theSlidersChangeTheFabric() throws
  {
    try work
    { app in
      try drapeSheet(app)
      try app.slide("Size", by: -0.2)
      #expect(try app.until { try (cloth(app)["size"] as? Double ?? 1) < 0.9 }, "the size slider takes it in")
      try app.slide("Wind", by: 0.3)
      #expect(try app.until { try (cloth(app)["wind"] as? Double ?? 0) > 1 }, "the wind slider blows on it")
    }
  }

  @Test
  func keepingWritesTheSceneAndCancelDoesNot() throws
  {
    try work
    { app in
      func points(_ path: String) throws -> [Double]
      {
        try app.info("mesh.data", ["path": path])["points"] as? [Double] ?? []
      }

      try drapeSheet(app)
      let path = try #require(try cloth(app)["path"] as? String)
      _ = try app.until(8) { try low(app) < 0.55 }
      try app.press("Keep Cloth")
      #expect(try app.until { try cloth(app)["running"] as? Bool == false })
      app.pause(0.3)
      let kept = try points(path)
      #expect(kept.max() ?? 0 < 1.5 && !kept.isEmpty)

      // draping it again and cancelling leaves what was kept
      try app.press("Drape This Mesh")
      #expect(try app.until { try cloth(app)["running"] as? Bool == true })
      app.pause(0.6)
      try app.press("Cancel Cloth")
      #expect(try app.until { try cloth(app)["running"] as? Bool == false })
      app.pause(0.3)
      #expect(try points(path) == kept, "cancelling puts the mesh back")

      try app.call("undo")
      app.pause(0.3)
      #expect(try points(path) != kept, "undo takes the drape back")
    }
  }
}
