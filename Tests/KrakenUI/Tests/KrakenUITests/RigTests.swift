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
struct RigTests
{
  private let ball = "/World/Ball"
  private let bound = "/World/Armature/Ball"

  /// Gives the ball its first bone by hand, runs the test and quits, whether or not it passed.
  private func work(_ body: (KrakenApp) throws -> Void) throws
  {
    let app = try KrakenApp(scene: "Cloth")
    defer { app.quit() }

    try app.call("view", ["view": "camera"])
    try app.click(app.place(of: ball))
    try app.press("Animation")
    try app.press("Add Bone")
    #expect(try app.until { try joints(app).count == 2 }, "the first bone shows with its tip")

    try body(app)
  }

  private func joints(_ app: KrakenApp) throws -> [String: CGPoint]
  {
    let places = try app.places()
    let shown = places.all["joints"] as? [String: [String: Any]] ?? [:]
    return shown.compactMapValues { places.point($0["joint"]) }
  }

  /// How far the middle of the bone shows from its start.
  private func reach(_ app: KrakenApp) throws -> CGFloat
  {
    let places = try app.places()
    let bone = (places.all["joints"] as? [String: [String: Any]])?["Bone"]
    guard let start = places.point(bone?["joint"]), let middle = places.point(bone?["bone"]) else { return 0 }

    return hypot(middle.x - start.x, middle.y - start.y)
  }

  private func isBound(_ app: KrakenApp) throws -> Bool
  {
    try isPrim(bound, app)
  }

  private func isPrim(_ path: String,
                      _ app: KrakenApp) throws -> Bool
  {
    let prims = try app.call("prims") as? [[String: Any]] ?? []
    return prims.contains { $0["path"] as? String == path }
  }

  /// Saves the scene and reads the weights that went into its file.
  private func savedWeights(_ app: KrakenApp) throws -> [Double]
  {
    try app.key("s", 1, holding: ["command"])
    let list = #/jointWeights = \[([^\]]*)\]/#
    let text = try app.wait(6) { try String(contentsOf: app.stage, encoding: .utf8).firstMatch(of: list)?.1 }
    return (text ?? "").split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
  }

  private func pick(_ joint: String,
                    _ app: KrakenApp) throws
  {
    guard let at = try joints(app)[joint] else { throw Failure("no joint \(joint) is showing") }

    try app.click(at)
  }

  @Test
  func bonesGrowFromTheTip() throws
  {
    try work
    { app in
      try pick("Tip", app)
      try app.key("\t", 48)
      try pick("Tip", app)
      try app.press("Add Bone")
      #expect(try app.until { try joints(app).count == 3 }, "a bone grows out of the tip")

      try app.key("z", 6, holding: ["command"])
      #expect(try app.until { try joints(app).count == 2 }, "undo takes it away")
    }
  }

  @Test
  func aBoundMeshIsWeighted() throws
  {
    try work
    { app in
      try app.press("Bind Ball")
      #expect(try app.until(10) { try isBound(app) }, "the ball joins the bones")

      let sum = try savedWeights(app).reduce(0, +)
      #expect(sum > 0, "the weights are saved")
      let points = try (app.info("mesh.data", ["path": bound])["points"] as? [Double] ?? []).count / 3
      #expect(abs(sum - Double(points)) < Double(points) * 0.01, "every point's weights add up to one")
    }
  }

  @Test
  func weightsAreCopied() throws
  {
    try work
    { app in
      try app.press("Bind Ball")
      #expect(try app.until(10) { try isBound(app) }, "the ball joins the bones")

      // the panel folds once something is bound
      try app.press("Skin")
      try app.press("Copy Weights to Block")
      try app.press("From Ball")

      #expect(try app.until(10) { try isPrim("/World/Armature/Block", app) }, "the block joins the bones with the ball's weights")
    }
  }

  /// How much of the window looks different around a place.
  private func change(since before: Picture,
                      around middle: CGPoint,
                      _ app: KrakenApp) throws -> Double
  {
    try app.picture().difference(from: before,
                                 around: middle,
                                 radius: 20)
  }

  /// The joints stay where they are, so only the points can tell the picture that the mesh changed.
  @Test
  func anEditShowsOnABoundMesh() throws
  {
    try work
    { app in
      try app.press("Bind Ball")
      #expect(try app.until(10) { try isBound(app) }, "the ball joins the bones")

      let middle = try app.pictured(bound)
      app.pause(1)
      let before = try app.picture()

      let count = try (app.info("mesh.data", ["path": bound])["points"] as? [Double] ?? []).count / 3
      try app.call("edit", ["path": bound])
      try app.call("mesh.select", ["verts": Array(0 ..< count)])
      try app.call("mesh.op", [
        "op": "move",
        "by": [0, 50, 0],
      ])
      try app.call("object")

      #expect(try app.until { try change(since: before, around: middle, app) > 0.02 }, "the ball leaves the place its points left")
    }
  }

  @Test
  func aPosedBoneMoves() throws
  {
    try work
    { app in
      try app.press("Bind Ball")
      #expect(try app.until(10) { try isBound(app) }, "the ball joins the bones")

      try pick("Bone", app)
      let before = try joints(app)["Bone"]
      try app.slide("avar.tx", by: 0.2)
      #expect(try app.until { try joints(app)["Bone"] != before }, "the bone goes where the slider takes it")
    }
  }

  @Test
  func aPosedBoneGrows() throws
  {
    try work
    { app in
      try app.press("Bind Ball")
      #expect(try app.until(10) { try isBound(app) }, "the ball joins the bones")

      try pick("Bone", app)
      let before = try reach(app)
      #expect(before > 0, "the bone shows")

      try app.slide("avar.size", by: 0.2)
      app.pause(0.5)
      let after = try reach(app)
      #expect(after > before * 1.2, "the bone gets longer as it grows")
    }
  }

  @Test
  func aBoneCanBeHit() throws
  {
    try work
    { app in
      try pick("Bone", app)
      try app.press("In Games")
      try app.press("Scripts Can Find It")
      try app.press("Can Be Hit")
      app.pause(0.5)
      try app.key("s", 1, holding: ["command"])

      let saved = try app.wait(6)
      {
        let text = try String(contentsOf: app.stage, encoding: .utf8)
        return text.contains("akari:game:hitbox:Bone:") ? text : nil
      }
      #expect(saved != nil, "the hit shape is saved with the bones")
      #expect(saved?.contains("akari:game:sockets") == true, "so is the bone's name for scripts")
    }
  }

  @Test
  func aRigBreaksApart() throws
  {
    try work
    { app in
      try app.press("Bind Ball")
      #expect(try app.until(10) { try isBound(app) }, "the ball joins the bones")

      try app.press("In Games")
      try app.press("Breaks Apart")
      app.pause(0.5)
      try app.key("s", 1, holding: ["command"])

      let saved = try app.wait(6)
      {
        let text = try String(contentsOf: app.stage, encoding: .utf8)
        return text.contains("akari:game:pieces = [(") ? text : nil
      }
      #expect(saved != nil, "the size of every piece is saved with the bones")
    }
  }

  /// Adds more bones by name, each where its joint stands in the world.
  private func add(_ bones: [(name: String, under: String, at: [Double])],
                   _ app: KrakenApp) throws
  {
    let before = try joints(app).count
    _ = try app.call("rig", [
      "do": "add",
      "bones": bones.map
      {
        [
          "name": $0.name,
          "under": $0.under,
          "at": $0.at,
        ] as [String: Any]
      },
      "mirror": [
        false,
        false,
        false,
      ],
    ])
    #expect(try app.until { try joints(app).count == before + bones.count }, "the added bones show")
  }

  /// Saves the scene and waits until its file has what it should.
  private func saves(_ app: KrakenApp,
                     _ isThere: (String) -> Bool) throws -> Bool
  {
    try app.key("s", 1, holding: ["command"])
    return try app.until(6) { try isThere(String(contentsOf: app.stage, encoding: .utf8)) }
  }

  @Test
  func aClothGoesAroundBothLegs() throws
  {
    try work
    { app in
      try add([
        ("LegL", "Bone", [0.4, 0.5, 0]),
        ("FootL", "LegL", [0.4, 0, 0]),
        ("LegR", "Bone", [-0.4, 0.5, 0]),
        ("FootR", "LegR", [-0.4, 0, 0]),
      ], app)

      try pick("LegL", app)
      try app.press("In Games")
      try app.press("Holds Cloth Away")
      try pick("LegR", app)
      try app.press("Holds Cloth Away")
      try app.press("Cloth Goes Around LegL Too")
      #expect(try saves(app) { $0.contains("akari:kawaii:spans = [\"LegR\", \"LegL\"]") }, "the two legs are saved as a pair")

      try pick("LegL", app)
      try app.press("Cloth Goes Around LegR Too")
      #expect(try saves(app) { $0.contains("akari:kawaii:spans = []") }, "the other leg shows the pair and takes it apart")
    }
  }

  @Test
  func deletingAChainLeavesTheOthersWhole() throws
  {
    let app = try KrakenApp(scene: "Chains")
    defer { app.quit() }

    try app.call("pose.start", ["path": "/World/Doll"])
    #expect(try app.until { try joints(app)["Root"] != nil }, "the doll can be posed")
    try app.call("rig", [
      "do": "delete",
      "joints": [
        "Cape",
        "Hem",
      ],
    ])

    #expect(try saves(app) { $0.contains("akari:kawaii:roots = [\"Braid\"]") }, "the cape is gone from the physics")
    let saved = try String(contentsOf: app.stage, encoding: .utf8)
    #expect(saved.contains("akari:kawaii:guardChains = [0]"), "the braid's guard goes along to its new place")
    #expect(saved.contains("akari:kawaii:guardSpheres = [0, 0, 0, 0.22]"), "and it is the braid's own")
    #expect(saved.contains("akari:kawaii:overlays = [0]"))
    #expect(saved.contains("akari:kawaii:freeChains = [0]"))
  }

  @Test
  func aGarmentHangsOnTheBones() throws
  {
    let app = try KrakenApp(scene: "Cloth")
    defer { app.quit() }

    // a sheet cut over the ball and held at its top
    try app.call("view", ["view": "camera"])
    try app.click(app.place(of: ball))
    try app.open(tab: "Cloth")
    try app.press("Robe")
    try app.press("Sheet")
    try app.press("Cut and Drape")
    #expect(try app.until { try app.info("cloth.info")["running"] as? Bool == true }, "the new sheet drapes")
    let sheet = try #require(try app.info("cloth.info")["path"] as? String)
    app.pause(1)
    try app.press("Pin Top Edge")
    try app.press("Keep Cloth")
    #expect(try app.until { try app.info("cloth.info")["running"] as? Bool == false })

    try app.call("select", ["paths": [ball]])
    try app.press("Animation")
    try app.press("Add Bone")
    #expect(try app.until { try joints(app).count == 2 }, "the ball gets its bone")
    try hangs(sheet, app)
  }

  private func hangs(_ sheet: String,
                     _ app: KrakenApp) throws
  {
    // a loose garment says what it needs
    #expect(throws: Failure.self) { try app.call("cloth.hang", ["path": sheet]) }

    try app.call("rig", [
      "do": "bind",
      "paths": [sheet],
    ])
    let hung = "/World/Armature/" + (sheet.split(separator: "/").last ?? "")
    #expect(try app.until(10) { try isPrim(hung, app) }, "the sheet joins the bones")

    let before = try joints(app).count
    try app.call("select", ["paths": [hung]])
    try app.open(tab: "Cloth")
    try app.press("Hang on Character")
    #expect(try app.until(10) { try joints(app).count == before + 9 * 12 }, "it hangs on bones of its own")

    #expect(try saves(app) { $0.contains("akari:cloth:columns = 9") }, "how it hangs is saved")
    let saved = try String(contentsOf: app.stage, encoding: .utf8)
    #expect(saved.contains("rel akari:cloth:garment = <\(hung)>"), "with the garment it belongs to")

    // hanging it again lays the bones out anew
    try app.call("cloth.hang", [
      "path": hung,
      "columns": 4,
      "rows": 5,
    ])
    #expect(try app.until(10) { try joints(app).count == before + 4 * 5 }, "the old bones make way")
  }

  @Test
  func aClothFollowsTheBodyItLiesOn() throws
  {
    try work
    { app in
      try add([("Arm", "Bone", [0.5, 1, 0])], app)
      _ = try app.call("rig", [
        "do": "bind",
        "paths": [ball],
        "joints": ["Arm"],
      ])
      _ = try app.call("rig", [
        "do": "bind",
        "paths": ["/World/Block"],
        "joints": ["Bone"],
      ])
      let block = "/World/Armature/Block"
      #expect(try app.until(10) { try isPrim(block, app) && isBound(app) }, "both join the bones")

      func followed() throws -> Double
      {
        let weights = try app.info("rig", ["do": "info"])["meshes"] as? [String: [String: Double]] ?? [:]
        return weights[block]?["Arm"] ?? 0
      }
      #expect(try followed() == 0, "the block starts on its own bone")

      // only the picked bones are followed
      try pick("Arm", app)
      try app.press("Skin")
      try app.choose("Block", of: "Cloth")
      try app.choose("Ball", of: "Lies On")
      try app.slide("Reach", by: 0.45)
      try app.press("Follow the Body")
      #expect(try app.until(10) { try followed() > 0 }, "the part of the block by the ball goes along with it")
    }
  }
}
