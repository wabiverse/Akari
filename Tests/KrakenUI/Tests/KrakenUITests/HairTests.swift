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

  private func grow(_ app: KrakenApp,
                    size: Double = 0.1) throws
  {
    try app.slide("Size", by: size)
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

      try app.open(tab: "Comb")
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

      try app.open(tab: "Grow")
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
      try app.open(tab: "Cut")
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
      try app.open(tab: "Mirror X")
      try stroke(app,
                 from: CGPoint(x: 30, y: -20),
                 to: CGPoint(x: 30, y: 0))
      #expect(try app.until { try count("guides", app) > 4 }, "hair grows")
      #expect(try corner("low", 0, app) < -0.02, "some of it grows on the other side")
      #expect(try corner("high", 0, app) > 0.02)

      let before = try (left: corner("low", 0, app), right: corner("high", 0, app))
      try app.open(tab: "Comb")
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
      try app.open(tab: "Select Hair")
      try app.press("Select All")
      let guides = try count("guides", app)
      #expect(try app.until { try count("picked", app) == guides }, "all of the hair is selected")

      try app.open(tab: "Braid")
      try stroke(app,
                 from: CGPoint(x: 0, y: -15),
                 to: CGPoint(x: 10, y: 50))
      #expect(try app.until { try count("braided", app) == guides }, "the hair is woven along the drag")

      try app.press("Unbraid Selected")
      #expect(try app.until { try count("braided", app) == 0 }, "it comes out of the braid")
    }
  }

  @Test
  func braidedHairBendsSmoothly() throws
  {
    try work
    { app in
      try grow(app)
      try app.open(tab: "Braid")
      try app.press("Select All")
      try stroke(app,
                 from: CGPoint(x: 0, y: -15),
                 to: CGPoint(x: 10, y: 80))
      #expect(try app.until { try count("braided", app) > 0 }, "the hair is woven along the drag")
      try app.press("Layout")
      #expect(try app.until { try hair(app)["running"] as? Bool == false }, "grooming ends")

      try app.key("s", 1, holding: ["command"])
      let strands = try #require(app.wait(6) { try self.strands(savedBy: app) })
      let turns = strands.flatMap(turns)
      let sharp = turns.count { $0 > 60 }
      #expect(Double(sharp) < Double(turns.count) * 0.01,
              "\(sharp) of \(turns.count) places along the strands turn a sharp corner")
    }
  }

  /// A mesh can have more than one hair, and each keeps its own points along a strand.
  @Test
  func aMeshHasMoreThanOneHair() throws
  {
    try work
    { app in
      try grow(app)
      let first = try hair(app)["hair"] as? String ?? ""
      #expect(!first.isEmpty)

      try app.call("groom.stop")
      try app.press("Add Hair")
      #expect(try app.until { try hair(app)["running"] as? Bool == true }, "the brushes are ready again")
      #expect(try count("guides", app) == 0, "the new hair starts out empty")

      try app.call("groom.set", ["along": 150])
      try stroke(app,
                 from: CGPoint(x: -25, y: 10),
                 to: CGPoint(x: 25, y: 10))
      #expect(try app.until { try count("guides", app) > 10 }, "a drag grows hair in the new one")

      let second = try hair(app)["hair"] as? String ?? ""
      #expect(!second.isEmpty && second != first, "it is another hair")
      #expect(try count("along", app) == 150)

      try app.call("groom.stop")
      try app.call("groom.start", ["path": first])
      #expect(try count("along", app) < 150, "the first hair keeps its own points")
    }
  }

  @Test
  func strandsFallIntoLocks() throws
  {
    /// How far the tip of a strand is from the nearest other tip, on average.
    func apart(_ strands: [[SIMD3<Double>]]) -> Double
    {
      let tips = strands.compactMap(\.last).sorted { $0.x < $1.x }
      let picked = Array(stride(from: 0,
                                to: tips.count,
                                by: max(tips.count / 500, 1)))
      let nearest = picked.map
      { i in
        // the tips go from left to right, so the search ends where they are farther to the side than the nearest one
        var near = Double.infinity
        for step in [-1, 1]
        {
          var j = i + step
          while tips.indices.contains(j), (tips[j].x - tips[i].x) * (tips[j].x - tips[i].x) < near
          {
            let way = tips[j] - tips[i]
            near = min(near, (way * way).sum())
            j += step
          }
        }
        return near.squareRoot()
      }
      return nearest.reduce(0, +) / Double(max(picked.count, 1))
    }

    let loose = try grown { app in try app.slide("Lock Parting", by: -1) }
    let parted = try grown { app in try app.slide("Lock Parting", by: 1) }
    #expect(apart(parted) < apart(loose) * 0.9, "the tips of a lock lie close together")
  }

  @Test
  func biggerLocksDrawInMoreHair() throws
  {
    try work
    { app in
      try grow(app)
      try app.slide("Lock Size", by: -1)
      let small = try saved(app)
      try app.slide("Lock Size", by: 1)
      let big = try saved(app)
      try #require(small.count == big.count)

      #expect(moved(small, big) > 0.5, "most strands go to another lock")
    }
  }

  @Test
  func hairIsShortAndFineAtItsEdge() throws
  {
    /// How long the shortest strands are next to the average.
    func shortest(_ strands: [[SIMD3<Double>]]) -> Double
    {
      let lengths = strands.map
      { strand in
        zip(strand, strand.dropFirst()).reduce(0) { $0 + (($1.1 - $1.0) * ($1.1 - $1.0)).sum().squareRoot() }
      }.sorted()
      return lengths[lengths.count / 200] / (lengths.reduce(0, +) / Double(lengths.count))
    }

    let hard = try grown(size: -0.35) { app in try app.slide("Soft Hairline", by: -1) }
    let soft = try grown(size: -0.35) { app in try app.slide("Soft Hairline", by: 1) }
    #expect(shortest(soft) < shortest(hard) * 0.8, "the hair at the edge is shorter than the rest")
  }

  /// Hair on a skeleton shades by the normals it was saved with, so strands that turn aside from the sun are darker.
  @Test
  func boundHairKeepsItsNormals() throws
  {
    let app = try KrakenApp(scene: "Bangs")
    defer { app.quit() }

    /// The silver of the hair through the camera, once it shows in front of the brown sky.
    func silver() throws -> Double
    {
      try app.call("view", ["view": "camera"])
      app.pause(3)
      return try #require(app.wait(10)
      {
        let color = try app.picture().color(app.pictured("/World/Head/Bangs"))
        return color.flatMap { $0.x - $0.z < 0.05 ? $0.y : nil }
      }, "the hair shows")
    }

    try app.press("Shading")
    try app.call("shading", ["mode": "rendered"])
    let facing = try silver()

    let other = app.home.appendingPathComponent("Aside.usda")
    try String(contentsOf: app.stage, encoding: .utf8)
      .replacingOccurrences(of: "[(0, 0, 1)]", with: "[(1, 0, 0)]")
      .write(to: other,
             atomically: true,
             encoding: .utf8)
    try app.call("open", ["path": other.path])
    let aside = try silver()
    #expect(facing > aside + 0.05, "hair that faces the sun is \(facing), and hair that turns aside is \(aside)")
  }

  @Test
  func aLooseBraidIsUneven() throws
  {
    try work
    { app in
      /// Weaves all of the hair along a drag and returns its strands as they are saved.
      func woven(looseness: Double) throws -> [[SIMD3<Double>]]
      {
        try app.slide("Looseness", by: looseness)
        try stroke(app,
                   from: CGPoint(x: 0, y: -15),
                   to: CGPoint(x: 10, y: 80))
        #expect(try app.until { try count("braided", app) > 0 }, "the hair is woven along the drag")
        // all of the strands are drawn anew
        app.pause(4)
        return try saved(app)
      }

      try grow(app)
      try app.open(tab: "Braid")
      try app.press("Select All")
      let tight = try woven(looseness: -1)

      try app.key("z", 6, holding: ["command"])
      #expect(try app.until { try count("braided", app) == 0 }, "undo takes the hair out of the braid")
      try app.press("Select All")
      let loose = try woven(looseness: 1)
      try #require(tight.count == loose.count)

      #expect(moved(tight, loose) > 0.5, "a loose braid lets its strands wander")
    }
  }

  /// The share of strands whose tips are in other places than before.
  private func moved(_ before: [[SIMD3<Double>]],
                     _ after: [[SIMD3<Double>]]) -> Double
  {
    let moved = zip(before, after).count
    { old, new in
      let way = new.last! - old.last!
      return (way * way).sum() > 1e-8
    }
    return Double(moved) / Double(max(before.count, 1))
  }

  /// The strands that are saved after some hair grew and a control changed how it looks.
  private func grown(size: Double = 0.1,
                     _ change: (KrakenApp) throws -> Void) throws -> [[SIMD3<Double>]]
  {
    var strands: [[SIMD3<Double>]] = []
    try work
    { app in
      try grow(app, size: size)
      try change(app)
      strands = try saved(app)
    }
    return strands
  }

  /// Saves the scene and returns the strands in it.
  private func saved(_ app: KrakenApp) throws -> [[SIMD3<Double>]]
  {
    func changed() throws -> Date?
    {
      try FileManager.default.attributesOfItem(atPath: app.stage.path)[.modificationDate] as? Date
    }

    app.pause(0.5)
    let before = try changed()
    try app.key("s", 1, holding: ["command"])
    return try #require(app.wait(10)
    {
      guard try changed() != before else { return nil }

      return try strands(savedBy: app)
    } as [[SIMD3<Double>]]?)
  }

  /// The points of each strand in the saved scene, or nil until there are any.
  private func strands(savedBy app: KrakenApp) throws -> [[SIMD3<Double>]]?
  {
    let text = try String(contentsOf: app.stage, encoding: .utf8)
    guard let start = text.range(of: "def BasisCurves \"Strands\"") else { return nil }

    let hair = String(text[start.upperBound...])
    let values = numbers(after: "point3f[] points = [", in: hair)
    let along = Int(numbers(after: "int[] curveVertexCounts = [", in: hair).first ?? 0)
    guard along > 2, values.count >= along * 3 else { return nil }

    let points = stride(from: 0,
                        to: values.count - 2,
                        by: 3).map { SIMD3(values[$0], values[$0 + 1], values[$0 + 2]) }
    return stride(from: 0,
                  to: points.count,
                  by: along).map { Array(points[$0 ..< min($0 + along, points.count)]) }
  }

  /// How far a strand turns at each of its points, in degrees.
  private func turns(_ strand: [SIMD3<Double>]) -> [Double]
  {
    let ways = zip(strand, strand.dropFirst()).map { $1 - $0 }
    return zip(ways, ways.dropFirst()).compactMap
    { before, after in
      let size = ((before * before).sum() * (after * after).sum()).squareRoot()
      guard size > 0 else { return nil }

      return acos(min(max((before * after).sum() / size, -1), 1)) * 180 / .pi
    }
  }

  @Test
  func brushesAreUnderTheViewportToo() throws
  {
    try work
    { app in
      try app.press("Comb")
      #expect(try app.until { try hair(app)["tool"] as? String == "comb" }, "the shelf picks the brush")

      try app.press("Style")
      #expect(try app.until { try app.label("Cut") == nil }, "a tab shows only its own brushes")
      try app.press("Braid")
      #expect(try app.until { try hair(app)["tool"] as? String == "braid" })

      try app.open(tab: "Delete Hair")
      #expect(try app.until { try hair(app)["tool"] as? String == "delete" }, "the toolbar picks the ones that place hair")
      #expect(try app.tip("Comb Hair") == nil, "the shelf alone has the others")

      try app.press("All")
      #expect(try app.until { try app.label("Comb") != nil })
    }
  }

  @Test
  func theKeysSizeTheBrush() throws
  {
    try work
    { app in
      func radius() throws -> Double
      {
        try hair(app)["radius"] as? Double ?? 0
      }

      let before = try radius()
      try app.move(to: app.place(of: ball))
      try app.key("]", 30)
      #expect(try app.until { try radius() > before * 1.1 }, "a bracket makes it larger")
      try app.key("[", 33)
      #expect(try app.until { try abs(radius() - before) < 0.01 }, "the other one makes it smaller")
    }
  }

  @Test
  func theStrandsTabOpensHair() throws
  {
    let app = try KrakenApp(scene: "Cloth")
    defer { app.quit() }

    try app.call("view", ["view": "camera"])
    try app.click(app.place(of: ball))
    try app.press("Strands")
    #expect(try app.until { try hair(app)["running"] as? Bool == true }, "the tab gets the selected mesh ready")
    #expect(try hair(app)["mesh"] as? String == ball)

    try grow(app)
    try app.press("Layout")
    #expect(try app.until { try hair(app)["running"] as? Bool == false }, "another tab ends the grooming")

    try app.click(app.place(of: ball))
    try app.key("a", 0, holding: ["option"])
    try app.press("Strands")
    #expect(try app.until { try count("guides", app) > 10 }, "with nothing selected it opens the hair of the scene")
  }

  @Test
  func groomModeIsInTheModeMenu() throws
  {
    let app = try KrakenApp(scene: "Cloth")
    defer { app.quit() }

    try app.call("view", ["view": "camera"])
    try app.click(app.place(of: ball))
    try app.press("Object Mode")
    try app.press("Groom Mode")
    #expect(try app.until { try hair(app)["running"] as? Bool == true }, "the mode starts grooming the selected mesh")

    try app.press("Groom Mode")
    try app.press("Object Mode")
    #expect(try app.until { try hair(app)["running"] as? Bool == false }, "another mode ends it")
  }

  @Test
  func hairHangsFromTheBonesThatMoveOnlyHair() throws
  {
    let app = try KrakenApp(scene: "Tail")
    defer { app.quit() }

    try app.call("groom.start", ["path": "/World/Head/Ball"])
    try app.call("groom.set", [
      "length": 0.5,
      "spacing": 0.03,
      "fall": 0,
    ])
    try app.call("groom.stroke", [
      "tool": "add",
      "through": [0, 0.95, 0],
      "size": 0.08,
    ])
    #expect(try app.until { try count("guides", app) > 2 }, "hair grows on top")
    try app.call("groom.stop")
    try app.key("s", 1, holding: ["command"])
    let joints = try #require(app.wait(6)
    {
      let text = try String(contentsOf: app.stage, encoding: .utf8)
      guard let start = text.range(of: "def BasisCurves \"Strands\"") else { return nil }

      let found = numbers(after: "int[] primvars:skel:jointIndices = [",
                          in: String(text[start.upperBound...]))
      return found.isEmpty ? nil : Set(found.map { Int($0) })
    } as Set<Int>?)
    #expect(joints.contains(0), "its roots stay with the head")
    #expect(joints.contains(3), "its tips swing with the last bone, and it holds \(joints.sorted())")
  }

  @Test
  func looseHairIsWhatNoBraidHolds() throws
  {
    try work
    { app in
      try grow(app)
      let guides = try count("guides", app)
      try app.open(tab: "Select Hair")
      try app.slide("Size", by: -0.35)
      try stroke(app,
                 from: CGPoint(x: -25, y: -20),
                 to: CGPoint(x: -15, y: -20))
      #expect(try app.until { try (1 ..< guides).contains(count("picked", app)) }, "the brush selects some of the hair")

      try app.open(tab: "Braid")
      try stroke(app,
                 from: CGPoint(x: -20, y: -15),
                 to: CGPoint(x: -20, y: 50))
      #expect(try app.until { try count("braided", app) > 0 }, "that hair is woven")

      try app.open(tab: "Select Hair")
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

      try app.open(tab: "Delete Hair")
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

      try app.open(tab: "Puff")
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
      try addSelected(to: "Rests On", app)
      #expect(try app.until { try hair(app)["on"] as? [String] == [block] }, "the hair rests on the block")
      // the ball reaches a little into the block, and hair between the two can't leave both
      #expect(try app.until { try corner("low", 1, app) > 0.48 }, "it lies on top of it")
      #expect(try abs(length(app) - before.length) < 0.001, "it is as long as before")
      #expect(try count("guides", app) == before.guides, "none of it is lost")

      try addSelected(to: "Moves With", app)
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
                           _ app: KrakenApp) throws
  {
    let button = try app.wait
    { () -> CGRect? in
      try app.call("ui.reveal", ["label": list])
      let places = try app.places()
      let labels = places.all["labels"] as? [[String: Any]] ?? []
      func frames(_ text: String) -> [CGRect]
      {
        labels.filter { $0["text"] as? String == text }.compactMap { places.frame($0["frame"]) }
      }
      guard let title = frames(list).last else { return nil }

      let button = frames("Add Selected").filter { $0.minY > title.minY }.min { $0.minY < $1.minY }
      if button == nil
      {
        try app.call("ui.hand", [
          "do": "scroll",
          "to": [title.midX, title.midY],
          "points": -90,
        ])
      }
      return button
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
  func hairLengthsFollowTheUnitsOfTheStage() throws
  {
    let app = try KrakenApp(scene: "Cloth")
    defer { app.quit() }

    try app.call("groom.start", ["path": ball])
    let meters = try #require(app.wait { try app.slider("Width") }).range
    try app.call("groom.stop")

    try app.call("stage", ["metersPerUnit": 0.01])
    try app.call("groom.start", ["path": ball])
    let centimeters = try #require(app.wait { try app.slider("Width") }).range
    #expect(abs(centimeters.lowerBound / meters.lowerBound - 100) < 0.01, "the width slider counts in centimeters")

    // the ball is a few millimeters wide now, and scripts still take meters
    try app.call("groom.set", [
      "width": 0.00012,
      "length": 0.003,
      "spacing": 0.0005,
    ])
    try app.call("groom.stroke", [
      "tool": "add",
      "through": [0, 0.0095, 0],
      "size": 0.001,
    ])
    #expect(try app.until { try count("guides", app) > 2 }, "hair grows on top")
    try app.call("save")

    let text = try String(contentsOf: app.stage, encoding: .utf8)
    #expect(text.contains("akari:groom:width = 0.012\n"), "the scene keeps the width in centimeters")
    let hair = try #require(hair(app)["hair"] as? String)
    try app.call("open", ["path": app.stage.path])
    app.pause(1)
    try app.call("groom.start", ["path": hair])
    #expect(try app.until { try count("strands", app) > 0 }, "the hair opens again")
  }

  @Test
  func savingAgainLeavesNoOldHairInTheFile() throws
  {
    let app = try KrakenApp(scene: "Cloth")
    defer { app.quit() }

    let file = app.stage.deletingPathExtension().appendingPathExtension("usdc")
    func size() throws -> Int
    {
      try FileManager.default.attributesOfItem(atPath: file.path)[.size] as? Int ?? 0
    }

    try app.call("save", ["path": file.path])
    try app.call("open", ["path": file.path])
    app.pause(1)
    try app.call("groom.start", ["path": ball])
    try app.call("groom.stroke", [
      "tool": "add",
      "through": [0, 0.95, 0],
      "size": 0.1,
    ])
    #expect(try app.until { try count("guides", app) > 10 }, "hair grows")
    try app.call("save")
    let once = try size()

    for side in [
      0.1,
      -0.1,
      0.1,
      -0.1,
    ]
    {
      try app.call("groom.stroke", [
        "tool": "comb",
        "through": [
          0,
          0.95,
          0,
          side,
          0.95,
          0,
        ],
        "size": 0.15,
      ])
      app.pause(0.5)
      try app.call("save")
    }
    let often = try size()
    #expect(Double(often) < Double(once) * 1.2, "the file went from \(once) to \(often) bytes")

    let guides = try count("guides", app)
    try app.call("open", ["path": file.path])
    app.pause(1)
    try app.call("groom.start", ["path": ball])
    #expect(try app.until { try count("guides", app) == guides }, "the hair in it opens again")
  }

  @Test
  func hairIsSavedAndOpensAgain() throws
  {
    try work
    { app in
      try grow(app)
      let guides = try count("guides", app)
      try app.press("Layout")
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
