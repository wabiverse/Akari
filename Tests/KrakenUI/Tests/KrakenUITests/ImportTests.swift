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

/// Copies models into the user's own assets, and checks that they outlive the files they came from and the app.
@Suite(.serialized)
struct ImportTests
{
  /// Makes a folder with a chair that is spread over two layers and a picture.
  private func chair() throws -> URL
  {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("chair-\(UUID().uuidString.prefix(8))")
    try FileManager.default.createDirectory(at: folder.appendingPathComponent("parts"),
                                            withIntermediateDirectories: true)

    let picture = try #require(Bundle.module.url(forResource: "Checks",
                                                 withExtension: "png",
                                                 subdirectory: "Scenes"))
    try FileManager.default.copyItem(at: picture, to: folder.appendingPathComponent("parts/Paint.png"))
    try """
      #usda 1.0
      (
          defaultPrim = "Seat"
      )

      def Mesh "Seat" (
          prepend apiSchemas = ["MaterialBindingAPI"]
      )
      {
          int[] faceVertexCounts = [4]
          int[] faceVertexIndices = [0, 1, 2, 3]
          point3f[] points = [(-1, 0, -1), (1, 0, -1), (1, 0, 1), (-1, 0, 1)]
          rel material:binding = </Seat/Painted>

          def Material "Painted"
          {
              token outputs:surface.connect = </Seat/Painted/Surface.outputs:surface>

              def Shader "Surface"
              {
                  uniform token info:id = "UsdPreviewSurface"
                  color3f inputs:diffuseColor.connect = </Seat/Painted/Picture.outputs:rgb>
                  token outputs:surface
              }

              def Shader "Picture"
              {
                  uniform token info:id = "UsdUVTexture"
                  asset inputs:file = @./Paint.png@
                  float2 inputs:st.connect = </Seat/Painted/Coordinates.outputs:result>
                  float3 outputs:rgb
              }

              def Shader "Coordinates"
              {
                  uniform token info:id = "UsdPrimvarReader_float2"
                  string inputs:varname = "st"
                  float2 outputs:result
              }
          }
      }
      """.write(to: folder.appendingPathComponent("parts/Seat.usda"),
              atomically: true,
              encoding: .utf8)
    try """
      #usda 1.0
      (
          defaultPrim = "GardenChair"
          metersPerUnit = 1
          upAxis = "Y"
      )

      def Xform "GardenChair"
      {
          def "Seat" (
              prepend references = @./parts/Seat.usda@
          )
          {
          }
      }
      """.write(to: folder.appendingPathComponent("GardenChair.usda"),
              atomically: true,
              encoding: .utf8)
    return folder
  }

  /// The endings of every file that an import put into the assets.
  private func imported(_ app: KrakenApp) -> [String]
  {
    let assets = app.home.appendingPathComponent("Library/Application Support/Kraken/Assets")
    let files = FileManager.default.enumerator(at: assets, includingPropertiesForKeys: nil)
    return (files?.allObjects as? [URL] ?? []).map(\.pathExtension).filter { !$0.isEmpty }.sorted()
  }

  @Test
  func anImportedModelStays() throws
  {
    let folder = try chair()
    let first = try KrakenApp(scene: "GameNodes")
    do
    {
      defer { first.quit(leavingHome: true) }

      try first.call("asset.import", ["file": folder.appendingPathComponent("GardenChair.usda").path])
      #expect(imported(first) == [
        "png",
        "usda",
        "usda",
      ], "the layer it refers to and the picture come along")
    }

    // neither the files it came from nor the app that took it in are there anymore
    try FileManager.default.removeItem(at: folder)
    let app = try KrakenApp(scene: "GameNodes", in: first.home)
    defer { app.quit() }

    let placed = try #require(try app.call("asset.place", ["name": "Garden Chair"]) as? String)
    let info = try app.info("get", ["path": placed + "/Seat"])
    #expect(info["type"] as? String == "Mesh", "the part in the other layer is there")

    // the material says nothing about where its nodes go, so they are laid out from left to right
    try app.call("select", ["paths": [placed + "/Seat"]])
    try app.call("nodes.open", ["graph": placed + "/Seat/Painted"])
    let left = try app.place(node: "Coordinates").x
    let middle = try app.place(node: "Picture").x
    let right = try app.place(node: "Surface").x
    #expect(left < middle && middle < right)
  }

  @Test
  func aSpawnNodeOffersWhatWasImported() throws
  {
    let folder = try chair()
    defer { try? FileManager.default.removeItem(at: folder) }

    let app = try KrakenApp(scene: "GameNodes")
    defer { app.quit() }

    try app.call("asset.import", ["file": folder.appendingPathComponent("GardenChair.usda").path])
    let graph = try app.logic(on: "/World/Crate")
    let spawn = try app.node(graph, "Spawn")
    try app.call("select", ["paths": ["/World/Crate"]])
    try app.call("nodes.open", ["graph": graph])

    let field = try app.place(node: "Spawn", "value:model")
    try app.click(field)
    try app.hover("My Assets")
    try app.press("Garden Chair")
    let held = try app.until
    {
      let nodes = try app.graph(graph)["nodes"] as? [[String: Any]] ?? []
      let inputs = nodes.first { $0["path"] as? String == spawn }?["inputs"] as? [[String: Any]] ?? []
      return inputs.contains { $0["value"] as? String == "Garden Chair" }
    }
    #expect(held, "the node takes the model that was picked")
  }

  @Test
  func anObjBecomesAModelOfItsOwn() throws
  {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("Tile-\(UUID().uuidString.prefix(4)).obj")
    try "o Tile\nv 0 0 0\nv 1 0 0\nv 1 0 1\nv 0 0 1\nf 1 2 3 4\n".write(to: file,
                                                                        atomically: true,
                                                                        encoding: .utf8)
    let app = try KrakenApp(scene: "GameNodes")
    defer { app.quit() }

    try app.call("asset.import", ["file": file.path])
    try FileManager.default.removeItem(at: file)
    #expect(imported(app) == ["usdc"])

    #expect(throws: Failure.self, "a file that isn't a model is turned down")
    {
      try app.call("asset.import", ["file": app.home.appendingPathComponent("Notes.txt").path])
    }
    #expect(imported(app) == ["usdc"], "and leaves nothing behind")
  }
}
