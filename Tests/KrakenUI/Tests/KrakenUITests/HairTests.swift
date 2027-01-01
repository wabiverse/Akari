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

/// Grooms hair on the ball by hand, with the buttons of the hair panel and the pointer in the viewport.
@Suite(.serialized)
struct HairTests
{
  private let ball = "/World/Ball"

  /// Opens the ball's hair from the panel, runs the test and quits, whether or not it passed.
  private func work(in scene: String = "Cloth",
                    _ body: (KrakenApp) throws -> Void) throws
  {
    let app = try KrakenApp(scene: scene)
    defer { app.quit() }

    try app.call("view", ["view": "camera"])
    try openHair(app)
    try body(app)
  }

  private func openHair(_ app: KrakenApp) throws
  {
    try app.click(app.place(of: ball))
    try app.open(tab: "Hair")
    try app.press("Groom Hair")
    #expect(try app.until { try hair(app)["running"] as? Bool == true }, "the brushes are ready")
  }

  private func hair(_ app: KrakenApp) throws -> [String: Any]
  {
    try app.info("groom.info")
  }

  private func count(_ name: String,
                     _ app: KrakenApp) throws -> Int
  {
    try hair(app)[name] as? Int ?? 0
  }

  private func length(_ app: KrakenApp) throws -> Double
  {
    try hair(app)["length"] as? Double ?? 0
  }

  private func corner(_ name: String,
                      _ axis: Int,
                      _ app: KrakenApp) throws -> Double
  {
    let corner = try hair(app)[name] as? [Double] ?? []
    return corner.indices.contains(axis) ? corner[axis] : .nan
  }

  /// Drags the brush across the ball, from one place beside its middle to another.
  private func stroke(_ app: KrakenApp,
                      from: CGPoint,
                      to: CGPoint,
                      holding keys: [String] = []) throws
  {
    let middle = try app.place(of: ball)
    try app.call("ui.hand", [
      "do": "hold",
      "keys": keys,
    ])
    try app.drag(from: CGPoint(x: middle.x + from.x, y: middle.y + from.y),
                 to: CGPoint(x: middle.x + to.x, y: middle.y + to.y))
    try app.call("ui.hand", [
      "do": "hold",
      "keys": [String](),
    ])
    app.pause(0.3)
  }

  private func grow(_ app: KrakenApp) throws
  {
    try app.slide("Size", by: 0.1)
    try stroke(app,
               from: CGPoint(x: -25, y: -20),
               to: CGPoint(x: 25, y: -20))
    #expect(try app.until { try count("guides", app) > 10 }, "a drag over the ball grows hair")
  }

  @Test
  func hairGrowsAndUndoes() throws
  {
    try work
    { app in
      try grow(app)
      let guides = try count("guides", app)
      #expect(try count("strands", app) > guides * 10, "strands grow between the guides")

      try app.key("z", 6, holding: ["command"])
      #expect(try app.until { try count("guides", app) == 0 }, "undo takes the hair away")
      try app.key("z", 6, holding: [
        "command",
        "shift",
      ])
      #expect(try app.until { try count("guides", app) == guides }, "redo brings it back")
    }
  }

  @Test
  func aCombMovesHairAndKeepsItsLength() throws
  {
    try work
    { app in
      try grow(app)
      let before = try (length: length(app), right: corner("high", 0, app))

      try app.press("Comb")
      try stroke(app,
                 from: CGPoint(x: 30, y: 0),
                 to: CGPoint(x: 90, y: -10))
      #expect(try app.until { try corner("high", 0, app) > before.right + 0.01 }, "the hair follows the comb")
      #expect(try abs(length(app) / before.length - 1) < 0.02, "it is as long as it was")
    }
  }

  @Test
  func hairIsCutAndGrowsLonger() throws
  {
    try work
    { app in
      try grow(app)
      let before = try length(app)

      try app.press("Grow")
      try stroke(app,
                 from: CGPoint(x: -25, y: -10),
                 to: CGPoint(x: 25, y: -10))
      #expect(try app.until { try length(app) > before * 1.02 }, "the hair grows")

      let grown = try length(app)
      try stroke(app,
                 from: CGPoint(x: -25, y: -10),
                 to: CGPoint(x: 25, y: -10),
                 holding: ["shift"])
      #expect(try app.until { try length(app) < grown * 0.98 }, "with shift held it shrinks")

      let shrunk = try length(app)
      try app.press("Cut")
      try stroke(app,
                 from: CGPoint(x: -30, y: 12),
                 to: CGPoint(x: 30, y: 12))
      #expect(try app.until { try length(app) < shrunk * 0.95 }, "a cut shortens it")
    }
  }

  @Test
  func bothSidesGrowAtOnce() throws
  {
    try work
    { app in
      try app.press("Both Sides")
      try stroke(app,
                 from: CGPoint(x: 30, y: -20),
                 to: CGPoint(x: 30, y: 0))
      #expect(try app.until { try count("guides", app) > 4 }, "hair grows")
      #expect(try corner("low", 0, app) < -0.02, "some of it grows on the other side")
      #expect(try corner("high", 0, app) > 0.02)

      let before = try (left: corner("low", 0, app), right: corner("high", 0, app))
      try app.press("Comb")
      try stroke(app,
                 from: CGPoint(x: 30, y: 0),
                 to: CGPoint(x: 90, y: -10))
      #expect(try app.until { try corner("high", 0, app) > before.right + 0.01 }, "the hair follows the comb")
      #expect(try corner("low", 0, app) < before.left - 0.01, "the other side is combed the other way")
    }
  }

  @Test
  func selectedHairIsBraided() throws
  {
    try work
    { app in
      try grow(app)
      try app.press("Select")
      try app.press("Select All")
      let guides = try count("guides", app)
      #expect(try app.until { try count("picked", app) == guides }, "all of the hair is selected")

      try app.press("Braid")
      try stroke(app,
                 from: CGPoint(x: 0, y: -15),
                 to: CGPoint(x: 10, y: 50))
      #expect(try app.until { try count("braided", app) == guides }, "the hair is woven along the drag")

      try app.press("Unbraid Selected")
      #expect(try app.until { try count("braided", app) == 0 }, "it comes out of the braid")
    }
  }

  @Test
  func looseHairIsWhatNoBraidHolds() throws
  {
    try work
    { app in
      try grow(app)
      let guides = try count("guides", app)
      try app.press("Select")
      try stroke(app,
                 from: CGPoint(x: -25, y: -20),
                 to: CGPoint(x: -15, y: -20))
      #expect(try app.until { try (1 ..< guides).contains(count("picked", app)) }, "the brush selects some of the hair")

      try app.press("Braid")
      try stroke(app,
                 from: CGPoint(x: -20, y: -15),
                 to: CGPoint(x: -20, y: 50))
      #expect(try app.until { try count("braided", app) > 0 }, "that hair is woven")

      try app.press("Select")
      try app.press("Select Loose")
      #expect(try app.until { try count("picked", app) == guides - count("braided", app) }, "the rest is loose")
    }
  }

  @Test
  func hairIsDeleted() throws
  {
    try work
    { app in
      try grow(app)
      let before = try count("guides", app)

      try app.press("Delete")
      try stroke(app,
                 from: CGPoint(x: -25, y: -20),
                 to: CGPoint(x: 0, y: -20))
      #expect(try app.until { try count("guides", app) < before }, "the brush takes hair out")
    }
  }

  @Test
  func puffLiftsHairOffTheSkin() throws
  {
    try work
    { app in
      try grow(app)
      let before = try (length: length(app), front: corner("high", 2, app))

      try app.press("Puff")
      for _ in 0 ..< 3
      {
        try stroke(app,
                   from: CGPoint(x: -25, y: -5),
                   to: CGPoint(x: 25, y: -5),
                   holding: ["shift"])
      }
      #expect(try app.until { try corner("high", 2, app) < before.front - 0.002 }, "with shift the hair lies flatter")

      let flat = try corner("high", 2, app)
      for _ in 0 ..< 3
      {
        try stroke(app,
                   from: CGPoint(x: -25, y: -5),
                   to: CGPoint(x: 25, y: -5))
      }
      #expect(try app.until { try corner("high", 2, app) > flat + 0.002 }, "without it the hair stands out again")
      #expect(try abs(length(app) / before.length - 1) < 0.05, "it is about as long as it was")
    }
  }

  @Test
  func stripsOfAMeshBecomeHair() throws
  {
    try work(in: "Hair")
    { app in
      let strips = "/World/Strips"
      try app.call("select", ["paths": [strips]])
      try app.slide("Shortest", by: 0.25)
      try app.press("Strips to Hair")
      #expect(try app.until { try count("guides", app) == 6 }, "every strip but the short one has a guide")
      #expect(try count("strands", app) > 60, "strands grow around the guides")

      // the strips hang from 0.82 m down to 0.44 m and are 42 cm long
      #expect(try abs(length(app) - 0.415) < 0.02, "the hair is as long as the strips")
      #expect(try abs(corner("low", 1, app) - 0.436) < 0.02, "it hangs as low")
      #expect(try isShown(strips, app) == false, "the mesh makes way for it")

      try app.key("z", 6, holding: ["command"])
      #expect(try app.until { try count("guides", app) == 0 }, "one undo takes the hair away")
      #expect(try isShown(strips, app) == true, "and brings the mesh back")
    }
  }

  @Test
  func stripsThatAreInsideOutStillFaceOut() throws
  {
    try work(in: "Hair")
    { app in
      try app.call("select", ["paths": ["/World/Strips"]])
      try app.press("Strips to Hair")
      #expect(try app.until { try count("guides", app) > 0 }, "the strips become hair")
      try app.key("s", 1, holding: ["command"])
      let saved = try app.wait(6)
      { () -> String? in
        let text = try String(contentsOf: app.stage, encoding: .utf8)
        return text.contains("primvars:normals:indices = [") ? text : nil
      }

      // the strips hang over the front of the ball, and the order of their corners says that they face into it
      let text = try #require(saved)
      let directions = numbers(after: "primvars:normals = [", in: text)
      let used = numbers(after: "primvars:normals:indices = [", in: text)
      let forward = used.map { directions[Int($0) * 3 + 2] }.reduce(0, +) / Double(max(used.count, 1))
      #expect(forward > 0.1, "the strands lean \(forward) to the front, away from the ball")
    }
  }

  /// The numbers of an array in a saved scene.
  private func numbers(after name: String,
                       in text: String) -> [Double]
  {
    guard let start = text.range(of: name)?.upperBound else { return [] }

    return text[start...].prefix { $0 != "]" }.split { "(), ".contains($0) }.compactMap { Double($0) }
  }

  @Test
  func hairRestsOnOtherMeshes() throws
  {
    try work
    { app in
      let block = "/World/Block"

      // the block's top is 50 cm up and the hair hangs into it, down to 40 cm
      try app.call("transform", [
        "path": block,
        "location": [-0.7, 0, 0.1],
      ])
      try app.call("groom.set", [
        "length": 0.3,
        "fall": 1,
      ])
      try app.call("groom.stroke", [
        "tool": "Add",
        "size": 0.03,
        "through": [
          0.17,
          0.7,
          0.225,
          0.2,
          0.68,
          0.209,
        ],
      ])
      let before = try (low: corner("low", 1, app), length: length(app), guides: count("guides", app))
      #expect(before.low < 0.42, "the hair hangs into the block")

      try app.call("select", ["paths": [block]])
      try addSelected(to: "Rests On",
                      above: "hair is kept out of these meshes as well as the one it grows on",
                      app)
      #expect(try app.until { try hair(app)["on"] as? [String] == [block] }, "the hair rests on the block")
      // the ball reaches a little into the block, and hair between the two can't leave both
      #expect(try app.until { try corner("low", 1, app) > 0.48 }, "it lies on top of it")
      #expect(try abs(length(app) - before.length) < 0.001, "it is as long as before")
      #expect(try count("guides", app) == before.guides, "none of it is lost")

      try addSelected(to: "Moves With",
                      above: "long hair swings with the bones of these meshes instead of staying with the scalp",
                      app)
      #expect(try app.until { try hair(app)["follow"] as? [String] == [block] }, "its lengths follow the block's joints")

      try app.key("z", 6, holding: ["command"])
      #expect(try app.until { try hair(app)["follow"] as? [String] == [] }, "one undo lets go of the joints")
      #expect(try hair(app)["on"] as? [String] == [block], "and of nothing else")
      try app.key("z", 6, holding: ["command"])
      #expect(try app.until { try corner("low", 1, app) < 0.42 }, "another hangs the hair where it was")
      #expect(try hair(app)["on"] as? [String] == [], "with no block under it")
    }
  }

  /// Presses the button that adds the selected meshes to one of the hair's two lists.
  private func addSelected(to list: String,
                           above note: String,
                           _ app: KrakenApp) throws
  {
    let button = try app.wait
    { () -> CGRect? in
      try app.call("ui.reveal", ["label": note])
      let places = try app.places()
      let labels = places.all["labels"] as? [[String: Any]] ?? []
      func frames(_ text: String) -> [CGRect]
      {
        labels.filter { $0["text"] as? String == text }.compactMap { places.frame($0["frame"]) }
      }
      guard let title = frames(list).last else { return nil }

      return frames("Add Selected").filter { $0.minY > title.minY }.min { $0.minY < $1.minY }
    }
    guard let button else { throw Failure("no button adds to \(list)") }

    try app.click(CGPoint(x: button.midX, y: button.midY))
  }

  private func isShown(_ prim: String,
                       _ app: KrakenApp) throws -> Bool?
  {
    try app.info("prim.values", ["path": prim])["visible"] as? Bool
  }

  @Test
  func howHairTakesLightReachesTheMaterial() throws
  {
    try work
    { app in
      try grow(app)
      let hair = try #require(hair(app)["hair"] as? String)
      func look(_ name: String) throws -> Double?
      {
        try (app.call("attr.get", [
          "path": "\(hair)/Look/Hair",
          "name": "inputs:\(name)",
        ]) as? [Double])?.first
      }

      let before = try (brightness: look("diffuseGain"), shine: look("specularGainR"), roughness: look("specularConeAngleR"))
      try app.slide("Brightness", by: 0.2)
      #expect(try app.until { try look("diffuseGain") != before.brightness }, "the brightness slider changes the material")
      try app.slide("Shine", by: 0.2)
      #expect(try app.until { try look("specularGainR") != before.shine }, "the shine slider changes the material")
      try app.slide("Roughness", by: 0.2)
      #expect(try app.until { try look("specularConeAngleR") != before.roughness }, "so does roughness")
    }
  }

  @Test
  func hairMovesWithACharacterInAGame() throws
  {
    let app = try KrakenApp(scene: "Walker")
    defer { app.quit() }

    let body = "/World/Walker/Body"
    try app.call("groom.start", ["path": body])
    try app.call("groom.set", [
      "length": 0.3,
      "spacing": 0.02,
    ])
    try app.call("groom.stroke", [
      "tool": "add",
      "through": [-0.1, 1.5, 0, 0.1, 1.5, 0],
      "size": 0.08,
    ])
    #expect(try app.until { try count("guides", app) > 4 }, "hair grows on the character")
    let hair = try #require(hair(app)["hair"] as? String)
    try app.call("groom.stop")

    try app.call("game.play")
    let isPlaying = try app.until(20) { try app.call("game.state") as? String == "playing" }
    try #require(isPlaying, "the game plays")

    // only the hair is left to see, so whatever changes is the hair
    try app.call("game.command", [
      "op": "visible",
      "path": body,
      "value": false,
    ])
    app.pause(1)
    let place = try app.pictured(hair)
    let moving = try (0 ..< 3).map { _ in try change(at: place, app) }.max() ?? 0
    try app.call("game.command", [
      "op": "clipSpeed",
      "path": "/World/Walker",
      "speed": 0,
    ])
    app.pause(1)
    let still = try change(at: place, app)
    #expect(moving > still * 3 + 0.002, "the hair changes by \(moving) as the body sways and by \(still) once it stops")
  }

  /// How much the picture changes around a place within a third of a second.
  private func change(at place: CGPoint,
                      _ app: KrakenApp) throws -> Double
  {
    let before = try app.picture()
    app.pause(0.33)
    return try app.picture().difference(from: before,
                                        around: place,
                                        radius: 60)
  }

  @Test
  func hairIsSavedAndOpensAgain() throws
  {
    try work
    { app in
      try grow(app)
      let guides = try count("guides", app)
      try app.press("Done")
      #expect(try app.until { try hair(app)["running"] as? Bool == false }, "grooming ends")

      try app.key("s", 1, holding: ["command"])
      let text = try app.wait(6)
      {
        try String(contentsOf: app.stage,
                   encoding: .utf8).contains("akari:groom:scalp") ? true : nil
      }
      #expect(text == true, "the hair is in the saved scene")

      try app.call("open", ["path": app.stage.path])
      app.pause(1)
      try app.call("view", ["view": "camera"])
      try openHair(app)
      #expect(try app.until { try count("guides", app) == guides }, "the same hair opens again")
    }
  }
}
