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

/// Changes a surface's lobes from its material panel and watches the picture follow.
@Suite(.serialized)
struct FuzzTests
{
  /// A slide has to show at once, on a plain ball and on one whose color is a texture, and not only once something else
  /// makes the ball draw afresh.
  @Test(arguments: [
    ("Ball", "Wool"),
    ("Dyed", "Dyed"),
  ])
  func theSliderChangesTheFuzz(_ ball: String,
                               _ material: String) throws
  {
    let app = try KrakenApp(scene: "Fuzz")
    defer { app.quit() }

    let prim = "/World/\(ball)"
    try app.call("shading", ["mode": "rendered"])
    try app.call("view", ["view": "camera"])
    try app.call("select", ["paths": [prim]])
    try app.open(tab: "Material")

    let center = try app.pictured(prim)
    let before = try settled(app)
    try app.slide("Cone Angle", by: 0.4)
    #expect(try app.slider("Cone Angle")?.range == 0 ... 20, "a cone goes from none to twenty degrees")
    #expect(try app.until { try number(app, material, "fuzzConeAngle") > 14 }, "a wider cone reaches further in")

    let after = try settled(app)
    let change = after.difference(from: before,
                                  around: center,
                                  radius: 50)
    #expect(change > 0.01, "the ball shows its wider fuzz")

    try app.call("token.set", [
      "path": prim,
      "name": "visibility",
      "value": "invisible",
    ])
    app.pause(1)
    try app.call("token.set", [
      "path": prim,
      "name": "visibility",
      "value": "inherited",
    ])
    let afresh = try settled(app)
    #expect(afresh.difference(from: after,
                              around: center,
                              radius: 50) < change / 4, "and nothing was left behind")
  }

  /// A brushed surface reads its uvs, which one of a single color goes without, so the first touch of the slider has to lay
  /// them out.
  @Test
  func theSliderDrawsOutTheHighlight() throws
  {
    let app = try KrakenApp(scene: "Fuzz")
    defer { app.quit() }

    try app.call("shading", ["mode": "rendered"])
    try app.call("view", ["view": "camera"])
    try app.call("select", ["paths": ["/World/Ball"]])
    try app.open(tab: "Material")
    try light(app)

    let center = try app.pictured("/World/Ball")
    let before = try settled(app)
    try app.slide("Anisotropy", by: 0.4)
    #expect(try app.slider("Anisotropy")?.range == -1 ... 1)
    #expect(try app.until { try number(app, "Wool", "specularAnisotropy") > 0.3 })

    let after = try settled(app)
    #expect(after.difference(from: before,
                             around: center,
                             radius: 50) > 0.01, "the ball shows its highlight drawn out")
  }

  /// Gives the ball a shine and a strong sun to reflect. An even sky looks the same however a highlight is drawn out.
  private func light(_ app: KrakenApp) throws
  {
    let wool = "/World/Materials/Wool/Surface"
    let gray = [0.5, 0.5, 0.5]
    let settings: [(path: String, name: String, value: Any)] = [
      (wool, "specularFaceColor", gray),
      (wool, "specularEdgeColor", gray),
      (wool, "specularRoughness", 0.4),
      ("/World/Sun", "intensity", 20000),
      ("/World/Sky", "intensity", 0.1),
    ]
    for setting in settings
    {
      try app.call("attr.set", [
        "path": setting.path,
        "name": "inputs:\(setting.name)",
        "value": setting.value,
      ])
    }
  }

  /// What the window shows once its picture has stopped changing.
  private func settled(_ app: KrakenApp) throws -> Picture
  {
    app.pause(2)
    return try app.picture()
  }

  private func number(_ app: KrakenApp,
                      _ material: String,
                      _ input: String) throws -> Double
  {
    let numbers = try app.call("attr.get", [
      "path": "/World/Materials/\(material)/Surface",
      "name": "inputs:\(input)",
    ]) as? [Double]
    return numbers?.first ?? -1
  }
}
