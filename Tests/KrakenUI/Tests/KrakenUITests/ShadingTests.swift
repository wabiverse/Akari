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

/// Opens the Shading tab and works the options at the end of the viewport's header.
@Suite(.serialized)
struct ShadingTests
{
  private func work(_ body: (KrakenApp, CGRect) throws -> Void) throws
  {
    let app = try KrakenApp(scene: "Cube")
    defer { app.quit() }

    try app.press("Shading")
    try app.call("camera", [
      "pitch": 5,
      "yaw": 30,
      "distance": 5,
      "focus": [0, 0.5, 0],
    ] as [String: Any])
    app.pause(3)
    try body(app, app.area("viewport"))
  }

  /// How much a part of the viewport changes when something is done.
  private func change(_ app: KrakenApp,
                      at point: CGPoint,
                      radius: CGFloat = 15,
                      by what: () throws -> Void) throws -> Double
  {
    let spot = try app.pictured(point)
    let before = try app.picture()
    try what()
    app.pause(2)
    return try app.picture().difference(from: before,
                                        around: spot,
                                        radius: radius)
  }

  @Test
  func anotherSkyLightsThePreview() throws
  {
    try work
    { app, view in
      let sky = CGPoint(x: view.minX + view.width * 0.25, y: view.minY + view.height * 0.3)
      let picked = try change(app, at: sky) { try app.call("shading.sky", ["sky": "Sunset"]) }
      #expect(picked > 0.03, "the sky shows behind the scene")

      let turned = try change(app, at: sky) { try app.call("shading.sky", ["rotation": 180]) }
      #expect(turned > 0.004, "it turns")

      let faded = try change(app, at: sky) { try app.call("shading.sky", ["opacity": 0]) }
      #expect(faded > 0.03, "it fades to gray")
    }
  }

  @Test
  func theSkyIsPickedInThePopup() throws
  {
    try work
    { app, view in
      let sky = CGPoint(x: view.minX + view.width * 0.25, y: view.minY + view.height * 0.3)
      let changed = try change(app, at: sky)
      {
        try app.open(tab: "Shading Options")
        #expect(try app.until { try app.label("Viewport Shading") != nil }, "the options open")
        try app.open(tab: "Night")
      }
      #expect(changed > 0.03, "a click on a ball changes the sky")
      #expect(try app.label("Reference Spheres") != nil, "the popup stays open")
    }
  }

  @Test
  func theBallsShowTheLight() throws
  {
    try work
    { app, view in
      let radius = view.height * 0.075
      let mirror = CGPoint(x: view.maxX - radius * 1.35, y: view.maxY - radius * 1.35)
      let gone = try change(app,
                            at: mirror,
                            radius: radius * 0.6) { try app.call("shading.sky", ["spheres": false]) }
      #expect(gone > 0.05, "the mirror ball goes")
    }
  }

  /// The sky and its balls belong to the material preview, so the tabs that open in another view have neither.
  @Test
  func theSkyStaysInThePreview() throws
  {
    try work
    { app, _ in
      for tab in [
        "Layout",
        "UV Editing",
        "Strands",
        "Animation",
        "Nodes",
      ]
      {
        try app.press(tab)
        app.pause(3)

        let view = try app.area("viewport")
        let radius = view.height * 0.075
        let mirror = CGPoint(x: view.maxX - radius * 1.35, y: view.maxY - radius * 1.35)
        let gone = try change(app,
                              at: mirror,
                              radius: radius * 0.6) { try app.call("shading.sky", ["spheres": false]) }
        #expect(gone < 0.05, "\(tab) has no mirror ball")
        try app.call("shading.sky", ["spheres": true])
      }
    }
  }

  @Test
  func partsOfTheViewportHide() throws
  {
    try work
    { app, view in
      // the picture editor has a zoom button too
      #expect(try app.tip("Zoom", in: view) != nil, "the view's buttons show")
      try app.open(tab: "Gizmo Options")
      #expect(try app.until { try app.label("Viewport Gizmos") != nil }, "the gizmo options open")
      try app.press("Navigate")
      #expect(try app.until { try app.tip("Zoom", in: view) == nil }, "they hide")
      try app.press("Navigate")
      #expect(try app.until { try app.tip("Zoom", in: view) != nil }, "they come back")

      try app.key("\u{1b}", 53)
      try app.open(tab: "Overlay Options")
      #expect(try app.until { try app.label("Viewport Overlays") != nil }, "the overlay options open")
    }
  }

  @Test
  func theTabsAreInOrder() throws
  {
    try work
    { app, _ in
      let tabs = [
        "Layout",
        "Modeling",
        "Sculpting",
        "UV Editing",
        "Texture Paint",
        "Shading",
        "Strands",
        "Animation",
        "Nodes",
        "Scripting",
      ]
      let places = try tabs.compactMap { try app.label($0)?.minX }
      #expect(places.count == tabs.count, "they are all in the top bar")
      #expect(places == places.sorted(), "they go from left to right")
    }
  }

  /// The strongest color from the middle of a ball to its left, since fuzz only shows at the rim.
  private func rim(_ app: KrakenApp,
                   _ ball: String) throws -> SIMD3<Double>
  {
    let picture = try app.picture()
    let middle = try app.pictured(ball)
    let colors = stride(from: 30.0,
                        to: 300,
                        by: 1).compactMap
    {
      picture.color(CGPoint(x: middle.x - $0,
                            y: middle.y))
    }
    return try #require(colors.max { Swift.abs($0.x - $0.z) < Swift.abs($1.x - $1.z) })
  }

  /// Each scene counts its own materials from the start, so a new one must not draw with what the last one left behind.
  @Test
  func anotherSceneShowsItsOwnMaterials() throws
  {
    let app = try KrakenApp(scene: "Velvet")
    defer { app.quit() }

    let ball = "/World/Ball"
    try app.press("Shading")
    try app.call("shading", ["mode": "rendered"])
    try app.call("view", ["view": "camera"])
    app.pause(3)
    let red = try rim(app, ball)
    #expect(red.x > red.z + 0.05, "the ball is red, and it is \(red)")

    let other = app.home.appendingPathComponent("Blue.usda")
    try String(contentsOf: app.stage, encoding: .utf8)
      .replacingOccurrences(of: "(1, 0, 0)", with: "(0, 0, 1)")
      .write(to: other,
             atomically: true,
             encoding: .utf8)
    try app.call("open", ["path": other.path])
    try app.call("view", ["view": "camera"])
    app.pause(3)
    let blue = try rim(app, ball)
    #expect(blue.z > blue.x + 0.05, "the ball of the next scene is blue, and it is \(blue)")
  }
}
