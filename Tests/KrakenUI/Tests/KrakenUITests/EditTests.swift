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

/// Edits the corners of a cube with the mirror on, along each axis.
@Suite(.serialized)
struct EditTests
{
  private let cube = "/World/Cube"

  private func work(_ body: (KrakenApp) throws -> Void) throws
  {
    let app = try KrakenApp(scene: "Cube")
    defer { app.quit() }

    try app.call("view", ["view": "camera"])
    try app.click(app.place(of: cube))
    #expect(try app.until { try (app.info("stage")["selection"] as? [String]) == [cube] }, "a click selects the cube")
    try app.key("\t", 48)
    #expect(try app.until { try app.label("Edit Mode") != nil }, "tab enters edit mode")
    try body(app)
  }

  private func points(_ app: KrakenApp) throws -> [SIMD3<Double>]
  {
    let numbers = try app.info("mesh.data", ["path": cube])["points"] as? [Double] ?? []
    return stride(from: 0,
                  to: numbers.count - 2,
                  by: 3).map { SIMD3(numbers[$0], numbers[$0 + 1], numbers[$0 + 2]) }
  }

  /// Moves the corner at the top right front and tells how far each corner went.
  private func nudged(_ app: KrakenApp) throws -> [SIMD3<Double>]
  {
    let before = try points(app)
    try app.call("mesh.select", ["verts": [7]])

    // keys go to the editor under the pointer
    let view = try app.area("viewport")
    try app.move(to: CGPoint(x: view.midX, y: view.midY))
    try app.key("g", 5)
    try app.key("x", 7)
    try app.key("2", 19)
    try app.key("\r", 36)
    app.pause(0.5)
    return try zip(before, points(app)).map { $1 - $0 }
  }

  @Test(arguments: [
    (axis: "X", other: 3, way: -1.0),
    (axis: "Y", other: 5, way: 1.0),
    (axis: "Z", other: 6, way: 1.0),
  ])
  func aCornerMovesTheOneAcross(_ mirror: (axis: String, other: Int, way: Double)) throws
  {
    try work
    { app in
      try app.open(tab: "Mirror \(mirror.axis)")
      let moved = try nudged(app)
      try #require(moved.count == 8)

      #expect(abs(moved[7].x - 2) < 0.001, "the corner goes where it was sent, and it went \(moved[7])")
      #expect(abs(moved[mirror.other].x - 2 * mirror.way) < 0.001, "the one across follows, and it went \(moved[mirror.other])")
      for i in moved.indices where i != 7 && i != mirror.other
      {
        #expect(moved[i] == .zero, "corner \(i) stays")
      }
    }
  }

  @Test
  func twoAxesMoveFourCorners() throws
  {
    try work
    { app in
      try app.open(tab: "Mirror X")
      try app.open(tab: "Mirror Y")
      let moved = try nudged(app)
      #expect(moved.count { $0 != .zero } == 4, "every corner across either axis moves")

      try app.key("z", 6, holding: ["command"])
      app.pause(0.5)
      #expect(try nudged(app).count { $0 != .zero } == 4, "undo leaves the mirror on")
    }
  }

  /// A mesh from a file can shade rounder than its faces are. Deleting one of them leaves the others as they were.
  @Test
  func aMeshKeepsItsOwnNormals() throws
  {
    let strip = "/World/Strip"
    let app = try KrakenApp(scene: "Shaded")
    defer { app.quit() }

    try app.call("edit", ["path": strip])
    try app.call("mesh.select", ["faces": [1]])
    try app.call("mesh.op", [
      "op": "delete",
      "what": "faces",
    ])
    #expect(try app.until { try (app.info("mesh.data", ["path": strip])["counts"] as? [Int])?.count == 2 }, "two squares are left")

    let normals = try saved(app)
    #expect(normals.contains("(-0.6, 0, 0.8)"), "the first square keeps its normals")
    #expect(normals.contains("(0.8, 0, 0.6)"), "and so does the last one")
  }

  /// Untouched faces keep their material, no matter how close a new shape with smaller faces comes to them.
  @Test
  func anotherShapeLeavesTheMaterials() throws
  {
    let patch = "/World/Patch"
    let app = try KrakenApp(scene: "Patch")
    defer { app.quit() }

    try app.call("edit", ["path": patch])
    try app.call("mesh.op", [
      "op": "add",
      "kind": "uvsphere",
    ])
    let faces = try #require(app.wait
    { () -> Int? in
      let count = try (app.info("mesh.data", ["path": patch])["counts"] as? [Int])?.count ?? 0
      return count > 2 ? count : nil
    })

    try app.call("mesh.select", ["faces": [faces - 1]])
    try app.call("mesh.op", [
      "op": "delete",
      "what": "faces",
    ])
    #expect(try app.until { try (app.info("mesh.data", ["path": patch])["counts"] as? [Int])?.count == faces - 1 }, "a face of the sphere is gone")
    #expect(try saved(app).contains("int[] indices = [0]"), "the first square is still the only red face")
  }

  /// The material panel gives the selected faces a material, and undo takes it back.
  @Test
  func selectedFacesGetAMaterial() throws
  {
    let patch = "/World/Patch"
    let app = try KrakenApp(scene: "Patch")
    defer { app.quit() }

    try app.call("edit", ["path": patch])
    try app.call("mesh.select", ["faces": [1]])
    try app.open(tab: "Material")
    try app.choose("Red", of: "Faces")
    #expect(try app.until { try saved(app).contains("int[] indices = [0, 1]") }, "both squares are red")

    try app.key("z", 6, holding: ["command"])
    #expect(try app.until { try saved(app).contains("int[] indices = [0]") }, "undo leaves only the first one red")
  }

  /// What the scene file says once it is saved.
  private func saved(_ app: KrakenApp) throws -> String
  {
    try app.key("s", 1, holding: ["command"])
    app.pause(1)
    return try String(contentsOf: app.stage, encoding: .utf8)
  }
}
