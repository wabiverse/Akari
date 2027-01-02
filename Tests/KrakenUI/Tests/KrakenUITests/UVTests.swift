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

/// Lays out the uvs of a cube in the UV Editing tab, with the menus and the pointer.
@Suite(.serialized)
struct UVTests
{
  private let cube = "/World/Cube"

  private func work(_ body: (KrakenApp) throws -> Void) throws
  {
    let app = try KrakenApp(scene: "Cube")
    defer { app.quit() }

    try app.call("view", ["view": "camera"])
    try app.click(app.place(of: cube))
    #expect(try app.until { try (app.info("stage")["selection"] as? [String]) == [cube] }, "a click selects the cube")
    try app.press("UV Editing")
    #expect(try app.until { try app.info("uv.info")["path"] as? String == cube }, "the tab opens the selected mesh")
    try body(app)
  }

  private func unwrap(_ app: KrakenApp,
                      as way: String) throws
  {
    try app.press("UV", in: app.area("uv editor"))
    try app.hover("Unwrap")
    try app.press(way)
    #expect(try app.until { try app.info("uv.info")["hasUVs"] as? Bool == true }, "the cube has uvs")
  }

  private func corner(_ name: String,
                      _ app: KrakenApp) throws -> SIMD2<Double>
  {
    let corner = try app.info("uv.info")[name] as? [Double] ?? []
    return corner.count == 2 ? SIMD2(corner[0], corner[1]) : SIMD2(repeating: .nan)
  }

  @Test
  func aMeshWithoutUVsIsUnwrapped() throws
  {
    try work
    { app in
      #expect(try app.until { try app.info("uv.info")["hasUVs"] as? Bool == true }, "its map is there without a press")
      #expect(try app.info("uv.info")["islands"] as? Int == 1, "the cube unfolds in one piece")

      let low = try corner("low", app)
      let high = try corner("high", app)
      #expect(low.min() > -0.001 && high.max() < 1.001, "it fits in the picture")
    }
  }

  @Test
  func aNewSceneShowsItsCube() throws
  {
    try work
    { app in
      try app.call("new", ["keep": true])
      try app.press("UV Editing")
      #expect(try app.until { try app.info("uv.info")["path"] as? String == "/Cube" }, "the cube comes selected")
      #expect(try app.info("uv.info")["islands"] as? Int == 1, "its map shows")
    }
  }

  @Test
  func shapesComeWithUVs() throws
  {
    try work
    { app in
      for (shape, islands) in [
        ("cube", 1),
        ("uvsphere", 1),
        ("cylinder", 3),
        ("plane", 1),
      ]
      {
        try app.call("add", ["kind": shape])
        #expect(try app.until { try app.info("uv.info")["path"] as? String != cube }, "the new shape is selected")
        #expect(try app.until { try app.info("uv.info")["islands"] as? Int == islands }, "a \(shape) is laid out")
      }
    }
  }

  @Test
  func aCubeIsProjected() throws
  {
    try work
    { app in
      try unwrap(app, as: "Smart UV Project")
      #expect(try app.until { try app.info("uv.info")["islands"] as? Int == 6 }, "each side is an island of its own")

      let low = try corner("low", app)
      let high = try corner("high", app)
      #expect(low.min() > -0.001 && high.max() < 1.001, "they fit in the picture")

      try app.key("z", 6, holding: ["command"])
      #expect(try app.until { try app.info("uv.info")["islands"] as? Int == 1 }, "undo brings the first map back")
    }
  }

  @Test
  func seamsPartTheIslands() throws
  {
    try work
    { app in
      try app.call("mesh.select", ["all": true])
      try unwrap(app, as: "Smart UV Project")
      try app.press("UV", in: app.area("uv editor"))
      try app.press("Seams from Islands")
      #expect(try app.until { try app.info("uv.info")["seams"] as? Int == 12 }, "every edge parts two islands")

      try unwrap(app, as: "Unwrap")
      #expect(try app.until { try app.info("uv.info")["islands"] as? Int == 6 }, "an unwrap cuts along the seams")

      try app.key("s", 1, holding: ["command"])
      #expect(try app.until(8)
      {
        try String(contentsOf: app.stage,
                   encoding: .utf8).contains("akari:seams")
      }, "they are saved")
    }
  }

  @Test
  func uvsAreMovedByHand() throws
  {
    try work
    { app in
      try unwrap(app, as: "Smart UV Project")
      let editor = try app.area("uv editor")
      let middle = CGPoint(x: editor.midX, y: editor.midY)
      try app.move(to: middle)
      try app.key("a", 0)
      let before = try corner("low", app)

      try app.key("g", 5)
      try app.key("x", 7)
      try app.key(".", 47)
      try app.key("5", 23)
      try app.key("\r", 36)
      #expect(try app.until { try abs(corner("low", app).x - before.x - 0.5) < 0.001 }, "they move by what is typed")
      #expect(try abs(corner("low", app).y - before.y) < 0.001, "only along the axis")

      try app.key("z", 6, holding: ["command"])
      #expect(try app.until { try abs(corner("low", app).x - before.x) < 0.001 }, "undo brings them back")

      try app.key("s", 1)
      try app.move(to: CGPoint(x: middle.x + 60, y: middle.y))
      try app.key("\u{1b}", 53)
      #expect(try abs(corner("low", app).x - before.x) < 0.001, "escape leaves them as they were")
    }
  }

  @Test
  func islandsArePacked() throws
  {
    try work
    { app in
      try unwrap(app, as: "Reset")
      try unwrap(app, as: "Smart UV Project")
      try app.call("uv.transform", [
        "scale": [3, 3],
      ] as [String: Any])
      try app.press("UV", in: app.area("uv editor"))
      try app.press("Pack Islands")
      #expect(try app.until { try corner("high", app).max() <= 1.001 && corner("low", app).min() >= -0.001 }, "they fit again")
    }
  }

  @Test
  func uvsStayThroughAnEdit() throws
  {
    try work
    { app in
      try unwrap(app, as: "Smart UV Project")
      let size = try corner("high", app) - corner("low", app)

      try app.call("mesh.select", ["all": true])
      try app.call("mesh.op", ["op": "subdivide"])
      #expect(try app.until { try app.info("uv.info")["faces"] as? Int == 24 }, "every side is four faces")
      #expect(try app.info("uv.info")["islands"] as? Int == 6, "and still one island")
      let now = try corner("high", app) - corner("low", app)
      #expect(abs(now.x - size.x) < 0.001 && abs(now.y - size.y) < 0.001, "the map has the same size")
    }
  }

  @Test
  func aHoleFills() throws
  {
    try work
    { app in
      try app.call("mesh.select", ["faces": [0]])
      try app.call("mesh.op", [
        "op": "delete",
        "what": "faces",
      ])
      try app.call("mesh.select", ["all": true])
      try app.call("mesh.op", ["op": "fillholes"])
      #expect(try (app.info("mesh.data", ["path": cube])["counts"] as? [Int])?.count == 6, "the cube is whole again")
    }
  }
}
