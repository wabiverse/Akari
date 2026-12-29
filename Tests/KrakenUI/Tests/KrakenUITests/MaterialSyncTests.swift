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

/// Edits one material from its panel, its node graph and a script, and checks that everything else follows.
@Suite(.serialized)
struct MaterialSyncTests
{
  private let material = "/World/Materials/Wool"
  private let cone = "inputs:fuzzConeAngle"

  /// Opens the two balls with the first one picked and its material showing.
  private func work(_ body: (KrakenApp) throws -> Void) throws
  {
    let app = try KrakenApp(scene: "Fuzz")
    defer { app.quit() }

    try app.call("shading", ["mode": "rendered"])
    try app.call("view", ["view": "camera"])
    try app.call("select", ["paths": ["/World/Ball"]])
    try app.open(tab: "Material")
    try body(app)
  }

  /// A value the file holds.
  private func value(_ app: KrakenApp,
                     _ name: String) throws -> Double
  {
    let numbers = try app.call("attr.get", [
      "path": "\(material)/Surface",
      "name": name,
    ]) as? [Double]
    return numbers?.first ?? -1
  }

  /// A value the node editor shows.
  private func shown(_ app: KrakenApp,
                     _ input: String) throws -> Double?
  {
    let nodes = try app.info("nodes.shown")["nodes"] as? [[String: Any]] ?? []
    let inputs = nodes.compactMap { $0["inputs"] as? [[String: Any]] }.joined()
    return inputs.first { $0["name"] as? String == input }?["value"] as? Double
  }

  /// A value the panel shows.
  private func panel(_ app: KrakenApp,
                     _ name: String) throws -> Double?
  {
    try (app.info("material.info")["values"] as? [String: [Double]])?[name]?.first
  }

  /// Where the preview is, which sits on top of the panel.
  private func preview(_ app: KrakenApp) throws -> CGRect
  {
    // the panel opens a moment before its preview is there
    let found = try app.wait(10)
    { () -> CGRect? in
      let places = try app.places()
      return places.frame(places.all["preview"])
    }
    guard let found else { throw app.missing("material preview") }

    return found
  }

  private func isResting(_ app: KrakenApp) throws -> Bool
  {
    try app.info("material.info")["resting"] as? Bool == true
  }

  @Test
  func aSlideShowsInTheNodeGraph() throws
  {
    try work
    { app in
      try app.call("nodes.open", ["graph": material])
      let before = try value(app, cone)
      try app.slide("Cone Angle", by: 0.3)
      #expect(try app.until { try value(app, cone) != before }, "the slide edits the material")

      let after = try value(app, cone)
      #expect(try app.until { try abs((shown(app, "fuzzConeAngle") ?? -1) - after) < 0.001 }, "and the graph follows it")
    }
  }

  @Test
  func anEditInTheGraphShowsInThePanel() throws
  {
    try work
    { app in
      try app.call("nodes.open", ["graph": material])
      try app.call("nodes.set", [
        "graph": material,
        "node": "\(material)/Surface",
        "input": "fuzzConeAngle",
        "value": 11,
      ])
      #expect(try app.until { try abs((panel(app, cone) ?? -1) - 11) < 0.01 })
    }
  }

  @Test
  func anEditElsewhereShowsInThePanel() throws
  {
    try work
    { app in
      try app.call("attr.set", [
        "path": "\(material)/Surface",
        "name": cone,
        "value": [15],
      ])
      #expect(try app.until { try abs((panel(app, cone) ?? -1) - 15) < 0.01 })
    }
  }

  @Test
  func thePreviewIsOfThePickedMaterial() throws
  {
    try work
    { app in
      for (ball, name) in [
        ("Dyed", "Dyed"),
        ("Ball", "Wool"),
        ("Dyed", "Dyed"),
      ]
      {
        try app.call("select", ["paths": ["/World/\(ball)"]])
        #expect(try app.until { try app.info("material.info")["preview"] as? String == "/World/Materials/\(name)" })
      }

      // the dyed ball has checks, and the wool is one color
      app.pause(2)
      let frame = try preview(app)
      let dyed = try app.picture()
      try app.call("select", ["paths": ["/World/Ball"]])
      app.pause(2)
      let wool = try app.picture()
      #expect(wool.difference(from: dyed,
                              around: CGPoint(x: frame.midX, y: frame.midY),
                              radius: frame.height / 4) > 0.02, "the picture changes with it")
    }
  }

  @Test
  func thePreviewGrowsWithThePanel() throws
  {
    try work
    { app in
      let narrow = try preview(app)
      let edge = try app.area("Properties").minX
      try app.drag(from: CGPoint(x: edge - 2, y: narrow.minY),
                   to: CGPoint(x: edge - 200, y: narrow.minY))
      #expect(try app.until { try preview(app).width > narrow.width + 100 })
    }
  }

  @Test
  func thePreviewRestsOnceItHasSettled() throws
  {
    try work
    { app in
      #expect(try app.until(12) { try isResting(app) }, "it leaves the viewport the machine")

      try app.slide("Cone Angle", by: 0.2)
      // while the viewport is busy the preview only gets a turn now and then
      #expect(try app.until { try !isResting(app) }, "an edit wakes it")
    }
  }
}
