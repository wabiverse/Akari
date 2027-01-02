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

/// Paints on a cube's picture in the Texture Paint tab, in the viewport and on the picture itself.
@Suite(.serialized)
struct PaintTests
{
  private let cube = "/World/Cube"

  /// Lays the cube out, gives it a picture and hands the test the middle of its front.
  private func work(_ body: (KrakenApp, CGPoint) throws -> Void) throws
  {
    let app = try KrakenApp(scene: "Cube")
    defer { app.quit() }

    try app.call("view", ["view": "camera"])
    try app.click(app.place(of: cube))
    #expect(try app.until { try (app.info("stage")["selection"] as? [String]) == [cube] }, "a click selects the cube")
    try app.call("uv.layout", ["how": "smart"])
    try app.press("Texture Paint")
    try app.press("Picture")
    try app.press("Base Color")
    #expect(try app.until { try app.info("paint.info")["slot"] as? String == "diffuseColor" }, "the cube gets a picture")
    app.pause(1)
    try body(app, app.place(of: cube))
  }

  /// How much of the picture has red on it, out of a grid of places.
  private func painted(_ app: KrakenApp) throws -> Int
  {
    let steps = stride(from: 0.02,
                       to: 1,
                       by: 0.04)
    var count = 0
    for u in steps
    {
      for v in steps
      {
        let color = try app.call("image.sample", ["at": [
          u,
          v,
        ]]) as? [Double] ?? []
        if color.count == 4, color[0] - color[1] > 0.2 { count += 1 }
      }
    }
    return count
  }

  private func holdRed(_ app: KrakenApp) throws
  {
    try app.call("paint.brush", [
      "color": [1, 0, 0],
      "radius": 40,
    ] as [String: Any])
  }

  @Test
  func aFreshCubeTakesPaint() throws
  {
    let app = try KrakenApp(scene: "Cube")
    defer { app.quit() }

    try app.call("view", ["view": "camera"])
    try app.press("Texture Paint")
    #expect(try app.until { try app.info("uv.info")["hasUVs"] as? Bool == true }, "the cube is taken and unwrapped")
    try holdRed(app)

    let at = try app.place(of: cube)
    try app.drag(from: CGPoint(x: at.x - 40, y: at.y), to: CGPoint(x: at.x + 40, y: at.y))
    #expect(try app.until { try app.info("paint.info")["slot"] as? String == "diffuseColor" }, "the first stroke gives it a picture")
    try app.move(to: CGPoint(x: at.x, y: at.y + 200))
    app.pause(1)

    let color = try #require(app.picture().color(app.pictured(at)))
    #expect(color.x > color.y + 0.2, "the paint is on the cube")
  }

  @Test
  func theKeysSizeTheBrush() throws
  {
    try work
    { app, at in
      func brush(_ name: String) throws -> Double
      {
        try app.info("paint.info")[name] as? Double ?? 0
      }

      try app.move(to: at)
      let radius = try brush("radius")
      try app.key("]", 30)
      #expect(try app.until { try brush("radius") > radius * 1.1 }, "a bracket makes it larger")
      try app.key("[", 33)
      #expect(try app.until { try abs(brush("radius") - radius) < 0.01 }, "the other one makes it smaller")

      try app.key("{", 33, holding: ["shift"])
      #expect(try app.until { try brush("strength") < 0.96 }, "with shift they set the strength")
    }
  }

  @Test
  func aStrokeShowsOnTheMesh() throws
  {
    try work
    { app, at in
      try holdRed(app)
      try app.move(to: CGPoint(x: at.x, y: at.y + 200))
      app.pause(1)
      let before = try app.picture()

      try app.drag(from: CGPoint(x: at.x - 40, y: at.y), to: CGPoint(x: at.x + 40, y: at.y))
      try app.move(to: CGPoint(x: at.x, y: at.y + 200))
      app.pause(1)
      let after = try app.picture()
      let spot = try app.pictured(at)
      #expect(after.difference(from: before,
                               around: spot,
                               radius: 12) > 0.1, "the paint is on the cube")
      #expect(try painted(app) > 2, "and in its picture")

      try app.key("z", 6, holding: ["command"])
      #expect(try app.until { try painted(app) == 0 }, "undo takes it off")
    }
  }

  @Test
  func thePictureIsPaintedToo() throws
  {
    try work
    { app, _ in
      try holdRed(app)
      let editor = try app.area("image editor")
      let middle = CGPoint(x: editor.midX, y: editor.midY)
      try app.drag(from: middle, to: CGPoint(x: middle.x + 40, y: middle.y))
      #expect(try app.until { try painted(app) > 0 }, "a stroke goes on the picture")

      try app.open(tab: "Fill")
      try app.click(CGPoint(x: middle.x - 60, y: middle.y - 60))
      #expect(try app.until { try painted(app) > 300 }, "a fill covers the rest")
    }
  }

  @Test
  func theMirrorPaintsBothSides() throws
  {
    try work
    { app, at in
      try holdRed(app)
      try app.drag(from: CGPoint(x: at.x + 60, y: at.y - 20), to: CGPoint(x: at.x + 60, y: at.y + 20))
      let one = try painted(app)
      try app.key("z", 6, holding: ["command"])

      try app.open(tab: "Mirror X")
      try app.drag(from: CGPoint(x: at.x + 60, y: at.y - 20), to: CGPoint(x: at.x + 60, y: at.y + 20))
      #expect(try app.until { try painted(app) >= one * 2 - 1 }, "the other side gets as much")
    }
  }

  @Test
  func paintIsSaved() throws
  {
    try work
    { app, at in
      try holdRed(app)
      try app.drag(from: CGPoint(x: at.x - 40, y: at.y), to: CGPoint(x: at.x + 40, y: at.y))
      let file = try #require(app.info("image.info")["file"] as? String)
      #expect(try app.info("image.info")["edited"] as? Bool == true)

      try app.press("Save All Images")
      #expect(try app.until { try app.info("image.info")["edited"] as? Bool == false }, "nothing is left to save")
      #expect(FileManager.default.fileExists(atPath: file), "the picture is beside the scene")
    }
  }
}
