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

/// Builds a material out of nodes by hand.
@Suite(.serialized)
struct MaterialNodeTests
{
  private let ground = "/World/Ground"
  private let material = "/World/Materials/GroundMaterial"

  /// Opens the scene, puts a new material on the ground from the node tab and runs the test on it.
  private func work(_ body: (KrakenApp) throws -> Void) throws
  {
    let app = try KrakenApp(scene: "Nodes")
    defer { app.quit() }

    try app.call("select", ["paths": [ground]])
    try app.open(tab: "Nodes")
    try app.press("New Material Nodes")
    #expect(try app.until { try app.call("nodes.list", ["path": ground]) as? [String] == [material] })

    try app.call("nodes.open", ["graph": material])
    #expect(try app.until { try app.nodes(material) == ["OpenPBR Surface"] }, "it starts with a surface")
    try body(app)
  }

  /// What is wired into an input of a node.
  private func source(_ app: KrakenApp,
                      _ node: String,
                      _ input: String) throws -> String?
  {
    let nodes = try app.graph(material)["nodes"] as? [[String: Any]] ?? []
    let inputs = nodes.first { $0["title"] as? String == node }?["inputs"] as? [[String: Any]] ?? []
    let sources = inputs.first { $0["name"] as? String == input }?["sources"] as? [[String]] ?? []
    return sources.first?.first?.split(separator: "/").last.map(String.init)
  }

  @Test
  func checksColorTheGround() throws
  {
    try work
    { app in
      let surface = try app.place(node: "OpenPBRSurface")
      try app.add("Checks",
                  to: material,
                  at: CGPoint(x: surface.x - 260, y: surface.y))
      try app.wire(("Checks", "out"), ("OpenPBRSurface", "base_color"))
      #expect(try app.until { try source(app, "OpenPBR Surface", "base_color") == "Checks" })

      try app.key("z", 6, holding: ["command"])
      #expect(try app.until { try source(app, "OpenPBR Surface", "base_color") == nil }, "undo takes the wire off")
    }
  }

  @Test
  func aNumberTurnsIntoAColorOnItsWay() throws
  {
    try work
    { app in
      let surface = try app.place(node: "OpenPBRSurface")
      try app.add("Noise",
                  to: material,
                  at: CGPoint(x: surface.x - 260, y: surface.y))
      try app.wire(("Noise", "out"), ("OpenPBRSurface", "base_color"))
      #expect(try app.until { try source(app, "OpenPBR Surface", "base_color") == "ToColor" })
      #expect(try source(app, "To Color", "in") == "Noise")
    }
  }

  @Test
  func aPatternCutsHoles() throws
  {
    try work
    { app in
      try app.call("shading", ["mode": "rendered"])
      app.pause(2)
      let whole = try app.picture()

      let surface = try app.place(node: "OpenPBRSurface")
      try app.add("Noise",
                  to: material,
                  at: CGPoint(x: surface.x - 260, y: surface.y))
      try app.wire(("Noise", "out"), ("OpenPBRSurface", "geometry_opacity"))
      #expect(try app.until { try source(app, "OpenPBR Surface", "geometry_opacity") == "Noise" })

      app.pause(3)
      let center = try app.pictured(ground)
      #expect(try app.picture().difference(from: whole,
                                           around: center,
                                           radius: 60) > 0.02, "the ground is gone where the noise is dark")
    }
  }

  @Test
  func placeStartsFromTheUVs() throws
  {
    try work
    { app in
      let surface = try app.place(node: "OpenPBRSurface")
      try app.add("Place",
                  to: material,
                  at: CGPoint(x: surface.x - 260, y: surface.y))
      #expect(try app.until { try source(app, "Place", "texcoord") == "UV" })
    }
  }

  @Test
  func namesReadLikeNamesAndMenusWork() throws
  {
    try work
    { app in
      let nodes = try app.graph(material)["nodes"] as? [[String: Any]] ?? []
      let labels = nodes.flatMap { $0["inputs"] as? [[String: Any]] ?? [] }.compactMap { $0["title"] as? String }
      #expect(labels.contains("Roughness"), "sockets have names, and they are \(labels.prefix(5))")
      #expect(labels.allSatisfy { $0.first?.isLowercase == false }, "none shows its name in code")

      try app.press("Select")
      try app.press("All")
      try app.press("Select")
      try app.press("None")
      try app.press("View")
      #expect(try app.until { try app.label("Tidy Up") != nil }, "the View menu opens")
    }
  }
}
