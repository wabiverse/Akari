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

/// plays a scene, saves it and goes on from the save, and measures that everything is where it was
@Suite(.serialized)
struct SaveTests
{
  private func play(_ scene: String = "Saves",
                    _ body: (KrakenApp) throws -> Void) throws
  {
    let app = try KrakenApp(scene: scene)
    defer { app.quit() }

    try start(app)
    try body(app)
  }

  private func start(_ app: KrakenApp,
                     _ args: [String: Any] = [:]) throws
  {
    try app.call("game.play", args)
    let isPlaying = try app.until(20) { try app.call("game.state") as? String == "playing" }
    try #require(isPlaying, "the game plays")
  }

  private func stop(_ app: KrakenApp) throws
  {
    try app.call("game.stop")
    _ = try app.until { try app.call("game.state") as? String == "stopped" }
  }

  private func command(_ app: KrakenApp,
                       _ op: String,
                       _ args: [String: Any] = [:]) throws
  {
    try app.call("game.command", args.merging(["op": op]) { $1 })
  }

  private func place(_ app: KrakenApp,
                     _ path: String) throws -> SIMD3<Double>
  {
    let numbers = try app.info("game.entity", ["path": path])["position"] as? [NSNumber] ?? []
    guard numbers.count == 3 else { throw Failure("the game gives no position for \(path)") }

    return SIMD3(numbers[0].doubleValue, numbers[1].doubleValue, numbers[2].doubleValue)
  }

  private func apart(_ a: SIMD3<Double>,
                     _ b: SIMD3<Double>) -> Double
  {
    let way = a - b
    return (way * way).sum().squareRoot()
  }

  /// the file that a save of this name goes into, beside the scene
  private func file(_ app: KrakenApp,
                    _ name: String) -> URL
  {
    app.stage.deletingLastPathComponent().appendingPathComponent("Saves/Saves/\(name).usda")
  }

  private func text(_ app: KrakenApp,
                    _ name: String) throws -> String
  {
    let file = file(app, name)
    let isThere = try app.until(8) { FileManager.default.fileExists(atPath: file.path) }
    guard isThere else { throw Failure("no save named \(name)") }

    return try String(contentsOf: file, encoding: .utf8)
  }

  /// writes a small model beside the scene, in centimeters and with a body of its own
  private func ball(_ app: KrakenApp) throws -> String
  {
    let ball = """
      #usda 1.0
      (
          defaultPrim = "Ball"
          metersPerUnit = 0.01
          upAxis = "Y"
      )

      def Sphere "Ball" (
          prepend apiSchemas = ["PhysicsRigidBodyAPI", "PhysicsCollisionAPI"]
      )
      {
          double radius = 50
          float3[] extent = [(-50, -50, -50), (50, 50, 50)]
      }
      """
    let file = app.stage.deletingLastPathComponent().appendingPathComponent("Ball.usda")
    try ball.write(to: file,
                   atomically: true,
                   encoding: .utf8)
    return file.lastPathComponent
  }

  private func spawn(_ app: KrakenApp,
                     at places: [[Double]]) throws -> [String]
  {
    try app.info("game.spawn", [
      "asset": ball(app),
      "at": places,
    ])["paths"] as? [String] ?? []
  }

  @Test
  func aSaveGoesOnWhereItWasMade() throws
  {
    try play
    { app in
      let crate = "/World/Crate"
      #expect(try app.until(8) { try abs(place(app, crate).y - 0.5) < 0.02 }, "the crate falls to the ground")
      app.pause(1)
      let before = try place(app, crate)
      try command(app, "save", [
        "name": "Landed",
        "values": ["coins": 7.0],
      ])
      let saved = try text(app, "Landed")
      #expect(saved.contains("over \"Crate\""), "the save says where the crate is")
      #expect(!saved.contains("\"Ground\""), "and nothing about what never moved")
      #expect(saved.contains("Saves.usda@"), "it lies over the scene")

      try stop(app)
      #expect(try app.call("game.saves") as? [String] == ["Landed"], "the scene lists it")

      try start(app, ["saved": "Landed"])
      let after = try place(app, crate)
      #expect(apart(before, after) < 0.02, "the crate starts at \(after) and was saved at \(before)")

      try command(app, "save", ["name": "Later"])
      let later = try text(app, "Later")
      #expect(later.contains("[\"coins\"]") && later.contains("values = [7]"), "the coins are still in hand")
    }
  }

  @Test
  func aSaveCanBeEdited() throws
  {
    try play
    { app in
      let crate = "/World/Crate"
      #expect(try app.until(8) { try abs(place(app, crate).y - 0.5) < 0.02 }, "the crate falls to the ground")
      app.pause(1)
      try command(app, "save", ["name": "Edited"])
      let saved = try text(app, "Edited")
      try stop(app)

      // moved four meters over by hand, as in any other usd file
      let row = #/over "Crate"[^@]*?xformOp:transform = \(.*\((-?[\d.e-]+), [^()]*\) \)/#
      let match = try #require(saved.firstMatch(of: row), "the save holds the crate's transform")
      let across = try #require(Double(match.1))
      let edited = saved.replacingCharacters(in: match.1.startIndex ..< match.1.endIndex,
                                             with: "\(across - 4)")
      try edited.write(to: file(app, "Edited"),
                       atomically: true,
                       encoding: .utf8)

      try start(app, ["saved": "Edited"])
      #expect(try abs(place(app, crate).x - (across - 4)) < 0.1, "the game goes on from the edit")
    }
  }

  /// other tools move things with their own ops, over the ones the scene has
  @Test
  func aMoveFromAnotherToolCounts() throws
  {
    try play
    { app in
      try stop(app)

      let moved = """
        #usda 1.0
        (
            subLayers = [@../../Saves.usda@]
        )

        def Scope "GameSave"
        {
        }

        over "World"
        {
            over "Crate"
            {
                double3 xformOp:translate = (-2, 0.5, -3)
            }

            over "Hero"
            {
                double3 xformOp:translate = (1, 1, 4)
                float xformOp:rotateY = 90
                uniform token[] xformOpOrder = ["xformOp:translate", "xformOp:rotateY"]
            }
        }
        """
      let file = file(app, "Moved")
      try FileManager.default.createDirectory(at: file.deletingLastPathComponent(),
                                              withIntermediateDirectories: true)
      try moved.write(to: file,
                      atomically: true,
                      encoding: .utf8)

      try start(app, ["saved": "Moved"])
      let crate = try place(app, "/World/Crate")
      let hero = try place(app, "/World/Hero")
      #expect(apart(crate, SIMD3(-2, 0.5, -3)) < 0.1, "the crate is at \(crate)")
      #expect(apart(hero, SIMD3(1, 1, 4)) < 0.3, "the hero is at \(hero)")
    }
  }

  /// a model that a game put in is whatever its reference says, whoever wrote it
  @Test
  func aSwappedModelComesBackAsTheNewOne() throws
  {
    try play
    { app in
      let path = try #require(try spawn(app, at: [[-3, 3, -3]]).first)
      _ = try app.until(8) { try abs(place(app, path).y - 0.5) < 0.05 }
      try command(app, "save", ["name": "Swapped"])
      let saved = try text(app, "Swapped")
      try stop(app)

      let folder = app.stage.deletingLastPathComponent()
      let small = try String(contentsOf: folder.appendingPathComponent("Ball.usda"), encoding: .utf8)
        .replacing("50", with: "20")
      try small.write(to: folder.appendingPathComponent("Small.usda"),
                      atomically: true,
                      encoding: .utf8)
      try saved.replacing("Ball.usda", with: "Small.usda").write(to: file(app, "Swapped"),
                                                                 atomically: true,
                                                                 encoding: .utf8)

      try start(app, ["saved": "Swapped"])
      #expect(try app.until(8) { try abs(place(app, path).y - 0.2) < 0.05 }, "the smaller ball lies lower")
      try command(app, "save", ["name": "Kept"])
      #expect(try text(app, "Kept").contains("Small.usda"), "and the next save has it too")
    }
  }

  @Test
  func whatIsWalkedThroughStaysThatWay() throws
  {
    try play
    { app in
      try command(app, "solid", [
        "path": "/World/Crate",
        "value": false,
      ])
      try command(app, "visible", [
        "path": "/World/Crate",
        "value": false,
      ])
      try command(app, "save", ["name": "Open"])
      _ = try text(app, "Open")
      try stop(app)

      try start(app, ["saved": "Open"])
      try command(app, "save", ["name": "Still"])
      let still = try text(app, "Still")
      #expect(still.contains("akari:game:solid = 0"), "nothing is stopped by the crate")
      #expect(still.contains("visibility = \"invisible\""), "and it is out of sight")
    }
  }

  @Test
  func savingLeavesTheSceneAlone() throws
  {
    try play
    { app in
      let scene = try String(contentsOf: app.stage, encoding: .utf8)
      let history = try app.info("history")["done"] as? [String]
      app.pause(1)
      try command(app, "save")
      _ = try text(app, "Save")
      #expect(try String(contentsOf: app.stage, encoding: .utf8) == scene, "the scene's file is as it was")
      #expect(try app.info("history")["done"] as? [String] == history, "and there is nothing to undo")
    }
  }

  @Test
  func aSpawnedModelFallsAndIsGoneAfterwards() throws
  {
    try play
    { app in
      let paths = try spawn(app, at: [
        [-3, 3, -3],
        [-5, 3, -3],
      ])
      try #require(paths.count == 2 && paths[0] != paths[1], "both are in the game, as \(paths)")
      #expect(try app.until(8) { try abs(place(app, paths[0]).y - 0.5) < 0.05 },
              "a ball of 50 centimeters comes to rest at half a meter")
      #expect(try abs(place(app, paths[1]).x + 5) < 0.3, "the other one falls where it was put")

      try command(app, "despawn", ["path": paths[1]])
      #expect(try app.until { try !prims(app).contains(paths[1]) }, "it is taken out again")

      try stop(app)
      #expect(try app.until { try !prims(app).contains(paths[0]) }, "nothing the game put in stays")
    }
  }

  private func prims(_ app: KrakenApp) throws -> [String]
  {
    try (app.call("prims") as? [[String: Any]] ?? []).compactMap { $0["path"] as? String }
  }

  @Test
  func aSaveBringsBackWhatWasSpawned() throws
  {
    try play
    { app in
      let path = try #require(try spawn(app, at: [[-3, 3, -3]]).first)
      _ = try app.until(8) { try abs(place(app, path).y - 0.5) < 0.05 }
      app.pause(1)
      let before = try place(app, path)
      try command(app, "save", ["name": "Ball"])
      _ = try text(app, "Ball")
      try stop(app)

      try start(app, ["saved": "Ball"])
      let after = try place(app, path)
      #expect(apart(before, after) < 0.05, "the ball is at \(after) and was saved at \(before)")
    }
  }

  @Test
  func aSaveHoldsHowACharacterStands() throws
  {
    try play("Walker")
    { app in
      try command(app, "play", [
        "path": "/World/Walker",
        "clip": "sway",
      ])
      app.pause(1)
      try command(app, "save", ["name": "Pose"])
      let file = app.stage.deletingLastPathComponent().appendingPathComponent("Saves/Walker/Pose.usda")
      #expect(try app.until { FileManager.default.fileExists(atPath: file.path) }, "the game is saved")

      let saved = try String(contentsOf: file, encoding: .utf8)
      #expect(saved.contains("def SkelAnimation \"GamePose_Skeleton\""), "the pose is a clip of its own")
      #expect(saved.contains("GamePose_Skeleton>"), "that the skeleton is bound to")

      // how far the hips lean is what the clip moves
      let hips = saved.components(separatedBy: "translations = [(").dropFirst().first?.prefix { $0 != "," }
      let lean = hips.flatMap { Double($0) } ?? 1
      #expect(lean != 0
        && abs(lean) < 0.031, "the hips lean by \(lean) and the clip leans them by 0.03 at most")
    }
  }

  @Test
  func keepingIsOneUndoStep() throws
  {
    try play
    { app in
      let crate = "/World/Crate"
      _ = try app.until(8) { try abs(place(app, crate).y - 0.5) < 0.02 }
      try command(app, "keep")
      app.pause(1)
      try stop(app)

      try start(app)
      #expect(try place(app, crate).y < 0.6, "the crate starts on the ground")
      try stop(app)

      try app.call("undo")
      app.pause(0.5)
      try start(app)
      #expect(try place(app, crate).y > 2, "and in the air again once that is undone")
    }
  }

  @Test
  func aGameThatWantsToSavesItselfAsItStops() throws
  {
    try play
    { app in
      try command(app, "autosave", ["value": true])
      app.pause(0.5)
      try stop(app)
      _ = try text(app, "Autosave")
    }
  }

  @Test
  func reachingAStartPlaceSavesOnce() throws
  {
    try play
    { app in
      try command(app, "autosave", ["value": true])
      app.pause(1)
      #expect(!FileManager.default.fileExists(atPath: file(app, "Autosave").path), "nothing is saved on the way there")

      try command(app, "place", [
        "path": "/World/Hero",
        "position": [
          6.0,
          1.0,
          -8.0,
        ],
      ])
      _ = try text(app, "Autosave")
      #expect(try app.call("game.state") as? String == "playing", "and the game plays on")
    }
  }

  @Test
  func aGameSavesItselfAsKrakenQuits() throws
  {
    let app = try KrakenApp(scene: "Saves")
    defer { app.quit() }

    try start(app)
    try command(app, "autosave", ["value": true])
    app.pause(0.5)

    // kraken is gone before it can answer the click that quits it
    try app.press("File")
    try? app.press("Quit Akari")
    _ = try text(app, "Autosave")
  }

  @Test
  func theGameBarSaves() throws
  {
    try play
    { app in
      try app.press("Game")
      try app.press("Saves")
      try app.press("Save Game")
      _ = try text(app, "Save 1")

      // the menu goes back to a save while the game still runs
      let crate = "/World/Crate"
      let saved = try place(app, crate)
      try command(app, "place", [
        "path": crate,
        "position": [
          -8.0,
          0.5,
          -8.0,
        ],
      ])
      #expect(try app.until { try place(app, crate).x < -7 }, "the crate goes elsewhere")
      try app.press("Saves")
      try app.press("Save 1")
      let isBack = try app.until(20)
      {
        // there is no crate to ask about while the game starts again
        guard let now = try? place(app, crate) else { return false }

        return abs(now.x - saved.x) < 0.1
      }
      #expect(isBack, "and is back where it was saved")
    }
  }
}
