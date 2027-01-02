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
struct SculptTests
{
  private let ball = "/World/Ball"

  /// Selects the ball through the scene's camera, opens it for sculpting and hands the test where it shows. It quits
  /// whether or not the test passed.
  private func work(in scene: String = "Cloth",
                    _ body: (KrakenApp, CGPoint) throws -> Void) throws
  {
    let app = try KrakenApp(scene: scene)
    defer { app.quit() }

    try app.call("view", ["view": "camera"])
    try app.click(app.place(of: ball))
    #expect(try app.until { try (app.info("stage")["selection"] as? [String]) == [ball] }, "a click selects the ball")
    try app.press("Sculpting")
    #expect(try app.until(10) { try app.label("Brush Settings") != nil }, "the brushes show")
    app.pause(1)

    let at = try app.place(of: ball)
    #expect(try app.area("viewport").contains(at), "the ball is in view")
    try body(app, at)
  }

  private func points(_ app: KrakenApp) throws -> [SIMD3<Double>]
  {
    try app.open(tab: "Sculpt")
    try app.press("Write to Scene Now")
    try app.open(tab: "Tool")
    app.pause(0.5)
    let numbers = try app.info("mesh.data", ["path": ball])["points"] as? [Double] ?? []
    return stride(from: 0,
                  to: numbers.count - 2,
                  by: 3).map { SIMD3(numbers[$0], numbers[$0 + 1], numbers[$0 + 2]) }
  }

  /// How far the surface comes toward the camera.
  private func front(_ app: KrakenApp) throws -> Double
  {
    try points(app).map(\.z).max() ?? 0
  }

  /// How high the part of the ball that faces the camera is on average.
  private func faceHeight(_ app: KrakenApp) throws -> Double
  {
    let face = try points(app).filter { $0.z > 0.2 }
    return face.map(\.y).reduce(0, +) / Double(max(face.count, 1))
  }

  private func stroke(_ app: KrakenApp,
                      around at: CGPoint,
                      times: Int = 3) throws
  {
    for _ in 0 ..< times
    {
      try app.drag(from: CGPoint(x: at.x - 30, y: at.y), to: CGPoint(x: at.x + 30, y: at.y))
    }
    app.pause(0.5)
  }

  @Test
  func aStrokeRaisesTheClay() throws
  {
    try work
    { app, at in
      try app.press("Clay")
      try stroke(app, around: at)
      #expect(try front(app) > 0.303, "clay builds up where the brush went")
    }
  }

  @Test
  func subtractingDigsIn() throws
  {
    try work
    { app, at in
      try app.press("Clay")
      try app.press("Subtract")
      try stroke(app,
                 around: at,
                 times: 5)
      let middle = try points(app).filter { abs($0.x) < 0.03 && abs($0.y - 0.6) < 0.03 }
      #expect((middle.map(\.z).max() ?? 1) < 0.297, "the brush digs into the ball")
    }
  }

  @Test
  func undoTakesAStrokeBack() throws
  {
    try work
    { app, at in
      try app.press("Clay")
      try stroke(app,
                 around: at,
                 times: 1)
      let raised = try front(app)
      #expect(raised > 0.301, "clay builds up")

      try app.key("z", 6, holding: ["command"])
      app.pause(0.5)
      #expect(try front(app) < raised, "the stroke is gone")
    }
  }

  @Test
  func theGrabBrushPulls() throws
  {
    try work
    { app, at in
      try app.press("Grab")
      let before = try faceHeight(app)
      try app.drag(from: at, to: CGPoint(x: at.x, y: at.y - 60))
      app.pause(0.5)
      #expect(try faceHeight(app) > before + 0.002, "the clay follows the hand up")
    }
  }

  @Test
  func smoothingEverythingKeepsTheClay() throws
  {
    try work
    { app, _ in
      let before = try points(app).count
      try app.open(tab: "Sculpt")
      try app.press("Smooth All")
      #expect(try points(app).count > before / 2, "a write right after smoothing has the whole surface")
    }
  }

  @Test
  func shapesThatOverlapMelt() throws
  {
    try work(in: "Boxes")
    { app, _ in
      let inside = try points(app).filter { abs($0.x) < 0.08 && abs($0.y - 0.6) < 0.07 && abs($0.z) < 0.07 }
      #expect(inside.isEmpty, "no wall of either box is left inside the clay")
    }
  }

  @Test
  func paintStaysThroughARemesh() throws
  {
    try work
    { app, _ in
      try app.open(tab: "Paint")
      try app.press("Fill Surface")
      let painted = try points(app).count
      #expect(try colors(app) == painted, "every point has its paint")

      try app.press("Layout")
      try app.open(tab: "Object Data")
      try app.press("Remesh")
      #expect(try app.until(60) { try count(app) != painted }, "the ball has a new surface")
      #expect(try app.until { try colors(app) == count(app) }, "and its paint is spread over it")
    }
  }

  @Test
  func decimateThinsTheMeshAndKeepsItsPaint() throws
  {
    try work
    { app, _ in
      try app.open(tab: "Paint")
      try app.press("Fill Surface")
      let painted = try points(app).count
      #expect(try colors(app) == painted, "every point has its paint")

      try app.press("Layout")
      try app.open(tab: "Object Data")
      try app.press("Decimate")
      #expect(try app.until(20) { try count(app) < painted }, "the ball has fewer points")
      #expect(try app.until { try colors(app) == count(app) }, "and each one kept its paint")

      try app.call("undo")
      #expect(try app.until { try count(app) == painted }, "undo brings the ball back")
    }
  }

  @Test
  func decimateDropsTheCornersOfHiddenFaces() throws
  {
    let squares = "/World/Squares"
    let app = try KrakenApp(scene: "Corners")
    defer { app.quit() }

    try app.call("mesh.decimate", [
      "path": squares,
      "ratio": 1.0,
    ])
    let points = try app.info("mesh.data", ["path": squares])["points"] as? [Double] ?? []
    #expect(points.count == 4 * 3, "only the square that is drawn is left")

    try app.call("save")
    let saved = try String(contentsOf: app.stage, encoding: .utf8)
    let list = try #require(saved.firstMatch(of: #/cornerIndices = \[(\d+)\]/#), "one sharp corner is left")
    let corner = try #require(Int(list.1)) * 3
    #expect(Array(points[corner ..< corner + 3]) == [-1, 1, 0], "which sits where it did")
    #expect(saved.contains("cornerSharpnesses = [8]"), "and is as sharp as it was")
  }

  @Test
  func aStrokeNeverComesBackOverARemesh() throws
  {
    try work
    { app, _ in
      try app.open(tab: "Sculpt")
      try app.press("Smooth All")

      // the smoothed clay is still waiting to be written when the remesh starts
      try app.call("mesh.remesh", [
        "path": ball,
        "faces": 600,
      ])
      let remeshed = try count(app)
      app.pause(2)
      #expect(try count(app) == remeshed, "the remeshed surface stays")
    }
  }

  @Test
  func aScriptedStrokeLandsWhereItAimsWithZUp() throws
  {
    let app = try KrakenApp(scene: "Nodes")
    defer { app.quit() }

    try app.call("new", ["upAxis": "Z"])
    let made = try app.info("add", [
      "kind": "uvSphere",
      "name": "Ball",
      "location": [0, 0, 0],
      "options": [
        "radius": 1,
        "vertices": 64,
        "rings": 32,
      ],
    ])
    guard let path = made["path"] as? String else { throw Failure("no ball was added") }

    // a line across the front of the ball, which faces -y
    let line = (0 ... 20).flatMap
    { i -> [Double] in
      [
        Double(i) * 0.04 - 0.4,
        -1.2,
        0,
      ]
    }
    try app.call("sculpt.load", ["path": path])
    try app.call("sculpt.stroke", [
      "brush": "clay",
      "points": line,
      "direction": [0, 1, 0],
      "radius": 0.15,
      "strength": 0.8,
    ])
    try app.call("sculpt.save")

    let numbers = try app.info("mesh.data", ["path": path])["points"] as? [Double] ?? []
    let points = stride(from: 0,
                        to: numbers.count - 2,
                        by: 3).map { SIMD3(numbers[$0], numbers[$0 + 1], numbers[$0 + 2]) }
    let front = points.map { -$0.y }.max() ?? 0
    let top = points.map(\.z).max() ?? 0
    #expect(front > 1.005, "clay builds up on the front, which reaches \(front)")
    #expect(top < 1.005, "and nowhere else, with the top at \(top)")
  }

  @Test
  func aRemeshDropsCrumbs() throws
  {
    try work
    { app, _ in
      try app.press("Layout")
      try addCrumb(app)
      #expect(try crumbs(app) > 0, "the crumb hangs beside the ball")

      try app.open(tab: "Object Data")
      try app.slide("Smallest Part", by: 0.2)
      try app.press("Remesh")
      #expect(try app.until(60) { try crumbs(app) == 0 }, "the crumb is gone")
      #expect(try count(app) > 100, "and the ball is not")
    }
  }

  @Test
  func aRemeshedBallIsClayAgain() throws
  {
    try work
    { app, _ in
      let sculpted = try points(app).count

      try app.press("Layout")
      try app.open(tab: "Object Data")
      try app.press("Remesh")
      #expect(try app.until(60) { try isAllTriangles(app) == false }, "the clay's triangles became quads")

      try app.press("Sculpting")
      #expect(try app.until(10) { try app.label("Brush Settings") != nil }, "the brushes show again")
      app.pause(1)
      let again = try points(app).count
      #expect(again > sculpted / 2
        && again < sculpted * 2, "and the clay is as fine as it was, not finer every time")
      #expect(try openEdges(app) == 0, "with no holes torn in it")
    }
  }

  private func isAllTriangles(_ app: KrakenApp) throws -> Bool
  {
    try (app.info("mesh.data", ["path": ball])["counts"] as? [Int] ?? []).allSatisfy { $0 == 3 }
  }

  /// How many edges of the ball have a face on one side only.
  private func openEdges(_ app: KrakenApp) throws -> Int
  {
    let mesh = try app.info("mesh.data", ["path": ball])
    let indices = mesh["indices"] as? [Int] ?? []
    let points = (mesh["points"] as? [Double] ?? []).count / 3

    // An edge is named by its two points, the lower one first, whichever way round a face runs along it.
    var edges: [Int] = []
    var start = 0
    for count in mesh["counts"] as? [Int] ?? []
    {
      for corner in 0 ..< count
      {
        let a = indices[start + corner]
        let b = indices[start + (corner + 1) % count]
        edges.append(min(a, b) * points + max(a, b))
      }
      start += count
    }
    edges.sort()

    return edges.indices.count
    { i in
      (i == 0 || edges[i - 1] != edges[i]) && (i + 1 == edges.count || edges[i + 1] != edges[i])
    }
  }

  /// Gives the ball's mesh a loose box a fifth of a unit wide, two units to its side.
  private func addCrumb(_ app: KrakenApp) throws
  {
    let mesh = try app.info("mesh.data", ["path": ball])
    var points = mesh["points"] as? [Double] ?? []
    var counts = mesh["counts"] as? [Int] ?? []
    var indices = mesh["indices"] as? [Int] ?? []

    let first = points.count / 3
    for corner in 0 ..< 8
    {
      points += [
        2 + 0.2 * Double(corner & 1),
        0.2 * Double((corner >> 1) & 1),
        0.2 * Double(corner >> 2),
      ]
    }

    let sides = [
      [0, 2, 3, 1],
      [4, 5, 7, 6],
      [0, 1, 5, 4],
      [2, 6, 7, 3],
      [0, 4, 6, 2],
      [1, 3, 7, 5],
    ]
    counts += sides.map(\.count)
    indices += sides.joined().map { first + $0 }

    try app.call("mesh.write", [
      "path": ball,
      "points": points,
      "counts": counts,
      "indices": indices,
    ])
  }

  private func crumbs(_ app: KrakenApp) throws -> Int
  {
    let points = try app.info("mesh.data", ["path": ball])["points"] as? [Double] ?? []
    return stride(from: 0,
                  to: points.count,
                  by: 3).count { points[$0] > 1.5 }
  }

  private func count(_ app: KrakenApp) throws -> Int
  {
    try (app.info("mesh.data", ["path": ball])["points"] as? [Double] ?? []).count / 3
  }

  /// How many points have a color of their own.
  private func colors(_ app: KrakenApp) throws -> Int
  {
    try (app.info("mesh.data", ["path": ball])["colors"] as? [Double] ?? []).count / 3
  }

  @Test
  func aCopyInAnotherFolderKeepsItsSculpt() throws
  {
    try work
    { app, _ in
      let sculpted = try points(app).count
      let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Copy-\(UUID().uuidString)")
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      defer { try? FileManager.default.removeItem(at: folder) }

      try app.call("save", ["path": folder.appendingPathComponent("Copy.usda").path])
      #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("Copy.Ball.usd").path),
              "the copy has the sculpt in a layer of its own")
      #expect(try app.until { try count(app) == sculpted }, "and the ball is whole when it opens")
    }
  }

  /// A drag over the front of the ball with one of the tools on the left.
  @Test(arguments: [
    "Move",
    "Scale",
  ])
  func theToolMovesTheClay(_ tool: String) throws
  {
    try work
    { app, at in
      let before = try points(app)
      try app.open(tab: tool)
      try app.drag(from: at, to: CGPoint(x: at.x + 60, y: at.y))
      app.pause(0.5)
      let after = try points(app)
      let low = after.map(\.x).min() ?? 0
      let high = after.map(\.x).max() ?? 0
      #expect(high > (before.map(\.x).max() ?? 0) + 0.01, "the clay goes along with the drag")
      if tool == "Scale" { #expect(low < (before.map(\.x).min() ?? 0) - 0.01, "and grows on the other side too") }

      try app.key("z", 6, holding: ["command"])
      app.pause(0.5)
      #expect(try abs((points(app).map(\.x).max() ?? 0) - (before.map(\.x).max() ?? 0)) < 0.005, "undo puts it back")
    }
  }

  @Test
  func aBoxCutsTheClayOff() throws
  {
    try work
    { app, at in
      let top = try points(app).map(\.y).max() ?? 0
      try app.open(tab: "Box Trim")
      try app.drag(from: CGPoint(x: at.x - 200, y: at.y - 200), to: CGPoint(x: at.x + 200, y: at.y))
      app.pause(0.5)
      #expect(try (points(app).map(\.y).max() ?? 0) < top - 0.1, "the part in the box is gone")
    }
  }

  @Test
  func theMirrorSculptsBothSides() throws
  {
    try work
    { app, at in
      // sculpting mirrors across x from the start
      try app.press("Clay")
      let side = CGPoint(x: at.x + 40, y: at.y)
      for _ in 0 ..< 4
      {
        try app.drag(from: CGPoint(x: side.x, y: side.y - 15), to: CGPoint(x: side.x, y: side.y + 15))
      }
      app.pause(0.5)

      // how far the ball's surface is from its middle on one side
      let surface = try points(app)
      func reach(_ way: Double) -> Double
      {
        surface.filter { $0.x * way > 0.04 && abs($0.y - 0.6) < 0.08 && $0.z > 0 }
          .map { ($0.x * $0.x + ($0.y - 0.6) * ($0.y - 0.6) + $0.z * $0.z).squareRoot() }
          .max() ?? 0
      }
      #expect(reach(1) > 0.302, "clay builds up under the brush")
      #expect(abs(reach(1) - reach(-1)) < 0.002, "and as much across from it")
    }
  }
}
