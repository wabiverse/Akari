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

/// Lays clips out on tracks, from scripts and by hand, and checks the motion that they make.
@Suite(.serialized)
struct SequenceTests
{
  private let walker = "/World/Walker"
  private let cart = "/World/Cart"

  /// Opens a character with a step forward and a sway, and a cart that rolls from -1 to 1 in ten frames.
  private func work(_ body: (KrakenApp) throws -> Void) throws
  {
    let app = try KrakenApp(scene: "Sequence")
    defer { app.quit() }

    try app.call("timeline", [
      "start": 1,
      "end": 60,
    ])
    try body(app)
  }

  /// Adds a strip and returns its track and name.
  @discardableResult
  private func add(_ app: KrakenApp,
                   _ clip: String? = nil,
                   to prim: String,
                   at frame: Double) throws -> [String: Any]
  {
    var arguments: [String: Any] = [
      "path": prim,
      "at": frame,
    ]
    if let clip { arguments["clip"] = clip }
    return try app.call("sequence.add", arguments) as? [String: Any] ?? [:]
  }

  private func strips(_ app: KrakenApp,
                      of prim: String) throws -> [[String: Any]]
  {
    let track = try app.call("sequence.track", ["path": prim]) as? [String: Any]
    return track?["strips"] as? [[String: Any]] ?? []
  }

  private func number(_ value: Any?) -> Double
  {
    (value as? NSNumber)?.doubleValue ?? .nan
  }

  /// Where the hips are at every sample of the motion that the strips make.
  private func hips(_ app: KrakenApp) throws -> [[Double]]
  {
    let frames = try app.call("animation.trace", [
      "path": walker,
      "clip": "Sequence",
      "joints": ["Hips"],
    ]) as? [[[Double]]] ?? []
    return frames.map { $0[0] }
  }

  /// Where the cart is along x at a frame.
  private func roll(_ app: KrakenApp,
                    at frame: Double) throws -> Double
  {
    try app.call("timeline", ["frame": frame])
    let place = try app.call("get", ["path": cart]) as? [String: Any]
    return number((place?["location"] as? [Any])?.first)
  }

  private func isClose(_ a: Double,
                       _ b: Double,
                       _ apart: Double = 1e-3) -> Bool
  {
    abs(a - b) < apart
  }

  /// Where a strip is in the editor.
  private func frame(_ app: KrakenApp,
                     of strip: String) throws -> CGRect
  {
    let found = try app.wait
    { () -> CGRect? in
      let editor = try app.places().all["sequence"] as? [String: Any]
      guard let numbers = (editor?["strips"] as? [String: [Double]])?[strip] else { return nil }

      return CGRect(x: numbers[0],
                    y: numbers[1],
                    width: numbers[2],
                    height: numbers[3])
    }
    guard let found else { throw Failure("no strip \(strip) is showing") }

    return found
  }

  private func framesWide(_ app: KrakenApp) throws -> Double
  {
    let editor = try app.places().all["sequence"] as? [String: Any]
    return number(editor?["perFrame"])
  }

  // MARK: the motion

  @Test
  func stepsGoOnFromEachOther() throws
  {
    try work
    { app in
      try add(app,
              "step",
              to: walker,
              at: 1)
      try add(app,
              "step",
              to: walker,
              at: 21)

      let path = try hips(app)
      #expect(try isClose(#require(path.first)[2], 0), "it starts where the clip does")
      #expect(try isClose(#require(path.last)[2], 2), "the second step starts where the first one ended")
      #expect(zip(path, path.dropFirst()).allSatisfy { $1[2] >= $0[2] - 1e-6 }, "it never goes back")
    }
  }

  @Test
  func aWalkFadesIntoStandingWithoutSlidingBack() throws
  {
    try work
    { app in
      try add(app,
              "step",
              to: walker,
              at: 1)
      try add(app,
              "sway",
              to: walker,
              at: 11)
      #expect(try strips(app,
                         of: walker).map { number($0["layer"]) } == [0, 0], "they share a layer and crossfade")

      let path = try hips(app)
      let end = try #require(path.last)[2]
      #expect(end > 0.55 && end < 0.95, "it comes to a stop during the crossfade")
      #expect(zip(path, path.dropFirst()).allSatisfy { $1[2] >= $0[2] - 1e-5 }, "it never goes back")
    }
  }

  /// The robe of this character swings from bones that its clips never move, so a track has to move them.
  @Test
  func aRobeGoesAroundTheLegs() throws
  {
    try work
    { app in
      let path = try app.call("asset.place", ["name": "Edrath"]) as? String ?? ""
      try add(app,
              "sweep",
              to: path,
              at: 1)

      func hems(_ clip: String) throws -> [[[Double]]]
      {
        try app.call("animation.trace", [
          "path": path,
          "clip": clip,
          "joints": [
            "SkirtA5",
            "SkirtD5",
            "SkirtG5",
            "SkirtJ5",
          ],
        ]) as? [[[Double]]] ?? []
      }

      let clip = try hems("sweep")
      let track = try hems("Sequence")
      #expect(!clip.isEmpty && !track.isEmpty)

      let apart = zip(clip, track).flatMap
      { still, swung in
        zip(still, swung).map { a, b in zip(a, b).map { abs($0 - $1) }.max() ?? 0 }
      }
      #expect((apart.max() ?? 0) > 0.1, "the hem swings instead of staying where the clip has it")
    }
  }

  @Test
  func anObjectPlaysItsKeysAgain() throws
  {
    try work
    { app in
      try add(app,
              to: cart,
              at: 5)
      let clips = try app.call("sequence.clips", ["path": cart]) as? [[String: Any]] ?? []
      #expect(clips.compactMap { $0["name"] as? String } == ["CartClip"], "its keys moved into a clip")
      #expect(try isClose(roll(app, at: 5), -1))
      #expect(try isClose(roll(app, at: 10), 0))
      #expect(try isClose(roll(app, at: 15), 1))
      #expect(try isClose(roll(app, at: 30), 1), "it holds its last place")

      let back = try add(app,
                         "CartClip",
                         to: cart,
                         at: 25)
      var change = back
      change["clipStart"] = 11
      change["clipEnd"] = 1
      try app.call("sequence.set", change)
      #expect(try isClose(roll(app, at: 30), 0), "a clip that ends before it starts plays backward")
      #expect(try isClose(roll(app, at: 35), -1))
    }
  }

  @Test
  func aStretchedStripPlaysSlower() throws
  {
    try work
    { app in
      var strip = try add(app,
                          to: cart,
                          at: 1)
      strip["end"] = 21
      try app.call("sequence.set", strip)
      #expect(try isClose(roll(app, at: 11), 0), "a strip twice as long plays at half speed")

      strip["end"] = nil
      strip["warp"] = [
        [0, 0],
        [0.5, 0.25],
        [1, 1],
      ]
      try app.call("sequence.set", strip)
      #expect(try isClose(roll(app,
                               at: 11), -0.5), "a retime that starts slowly is a quarter through by the middle")
      #expect(try isClose(roll(app, at: 21), 1))
    }
  }

  @Test
  func changesSurviveUndo() throws
  {
    try work
    { app in
      var strip = try add(app,
                          to: cart,
                          at: 1)
      strip["start"] = 20
      try app.call("sequence.set", strip)
      #expect(try isClose(roll(app, at: 20), -1))

      try app.call("undo")
      #expect(try app.until { try isClose(roll(app, at: 11), 1) }, "the strip is back at the start")
      try app.call("undo")
      #expect(try app.until { try strips(app, of: cart).isEmpty }, "and then it is gone")
      #expect(try isClose(roll(app, at: 6), 0), "the cart has its own keys again")
    }
  }

  @Test
  func wrongRequestsAreRefused() throws
  {
    try work
    { app in
      #expect(throws: (any Error).self) { try add(app, "nothing", to: walker, at: 1) }
      #expect(throws: (any Error).self) { try add(app, to: "/World/Ball", at: 1) }
      #expect(throws: (any Error).self)
      {
        try app.call("sequence.set", [
          "track": "/World/Nowhere",
          "strip": "step",
          "start": 2,
        ])
      }
    }
  }

  // MARK: the editor

  /// Puts the cart on a track and shows the editor.
  private func edit(_ body: (KrakenApp) throws -> Void) throws
  {
    try work
    { app in
      try add(app,
              to: cart,
              at: 11)
      try app.call("editor", ["editor": "sequence"])
      _ = try frame(app, of: "Cart/CartClip")
      try body(app)
    }
  }

  private func span(_ app: KrakenApp) throws -> [Double]
  {
    let strip = try strips(app, of: cart).first
    return [
      number(strip?["start"]),
      number(strip?["end"]),
    ]
  }

  @Test
  func aStripIsDraggedAlong() throws
  {
    try edit
    { app in
      let strip = try frame(app, of: "Cart/CartClip")
      let middle = CGPoint(x: strip.midX, y: strip.midY)
      try app.drag(from: middle, to: CGPoint(x: middle.x + framesWide(app) * 5, y: middle.y))
      #expect(try app.until { try span(app) == [16, 26] }, "it moves by whole frames")
    }
  }

  @Test
  func anEndIsDraggedToStretch() throws
  {
    try edit
    { app in
      let strip = try frame(app, of: "Cart/CartClip")
      let end = CGPoint(x: strip.maxX - 3, y: strip.midY)
      try app.drag(from: end, to: CGPoint(x: end.x + framesWide(app) * 10, y: end.y))
      #expect(try app.until { try span(app) == [11, 31] }, "only the end moves")
      #expect(try isClose(roll(app, at: 21), 0), "and the clip plays slower to fill it")
    }
  }

  @Test
  func kSplitsAtThePlayhead() throws
  {
    try edit
    { app in
      try app.call("timeline", ["frame": 16])
      let strip = try frame(app, of: "Cart/CartClip")
      try app.move(to: CGPoint(x: strip.midX, y: strip.midY))
      try app.key("k", 40)
      #expect(try app.until { try strips(app, of: cart).count == 2 }, "one strip becomes two")
      #expect(try isClose(roll(app, at: 18), 0.4), "and the motion stays the same")
    }
  }

  // MARK: which editor shows

  @Test
  func theAnimationTabOnlyTakesThePlaceOfTheTimeline() throws
  {
    try work
    { app in
      #expect(throws: Never.self) { try app.area("Timeline") }
      try app.call("tab", ["tab": "Animation"])
      #expect(try app.until { (try? app.area("Dope Sheet")) != nil }, "the keys show in place of the timeline")
      try app.call("tab", ["tab": "Modeling"])
      #expect(try app.until { (try? app.area("Timeline")) != nil }, "and the timeline is back in the other tabs")

      try add(app,
              to: cart,
              at: 1)
      try app.call("tab", ["tab": "Animation"])
      #expect(try app.until { (try? app.area("Sequence Editor")) != nil }, "a scene with tracks shows them")
    }
  }

  @Test
  func aPickedEditorStaysInEveryTab() throws
  {
    let app = try KrakenApp(scene: "Logic")
    defer { app.quit() }

    try app.call("select", ["paths": ["/World/Crate"]])
    try app.open(tab: "Nodes")
    try app.press("New Game Logic")
    try app.call("nodes.open", ["graph": "/World/Crate/Logic"])
    #expect(try app.until { (try? app.area("Node Editor")) != nil }, "the node editor takes the timeline's place")
    for tab in [
      "Animation",
      "Modeling",
      "Game",
    ]
    {
      try app.call("tab", ["tab": tab])
      app.pause(0.5)
      #expect(throws: Never.self) { try app.area("Node Editor") }
    }
  }
}
