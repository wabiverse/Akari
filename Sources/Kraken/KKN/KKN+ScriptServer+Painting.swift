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

import AkariCore
import Foundation
import HydraKit

/// The uv editor, the image editor and texture painting, as scripts reach them.
extension Kraken.ScriptServer
{
  // MARK: uvs

  func uvs(_ op: String,
           _ args: [String: Any]) async throws -> Any
  {
    let images = layout.images
    if op == "info", args["path"] == nil, layout.active == nil { return ["path": ""] }

    try await openChart(args["path"] as? String)
    switch op
    {
      case "info":
        return chartInfo
      case "layout":
        let name = try string(args, "how")
        guard let how = Kraken.ImageSession.Projection.allCases.first(where: { $0.script == name })
        else
        {
          throw Failure("how is one of \(Kraken.ImageSession.Projection.allCases.map(\.script).joined(separator: ", "))")
        }

        images.lay(out: how,
                   angle: Float(args["angle"] as? Double ?? 66) * .pi / 180,
                   margin: Float(args["margin"] as? Double ?? 0.005))
      case "pack":
        images.pack(margin: Float(args["margin"] as? Double ?? 0.005))
      case "average":
        images.averageScale()
      case "select":
        try selectUVs(args)
      case "transform":
        try transformUVs(args)
      case "weld":
        images.weld()
      case "merge":
        images.merge(within: Float(args["distance"] as? Double ?? 0.02))
      case "seams":
        images.seamsFromIslands()
      case "export":
        try images.exportLayout(to: URL(fileURLWithPath: string(args, "file")),
                                size: args["size"] as? Int ?? 1024)
      default:
        throw Failure("no op uv.\(op)")
    }
    await settle()
    return chartInfo
  }

  /// Selects a mesh when one is named, and waits until its uvs are read.
  private func openChart(_ path: String?) async throws
  {
    if let path, layout.active != path { layout.select([path]) }
    let images = layout.images
    guard let active = layout.active else { throw Failure("no mesh is selected") }

    for _ in 0 ..< 50
    {
      images.follow()
      _ = await onStage { _ in true }
      await settle()
      if images.chart?.path == active, !images.isReading { return }
    }
    throw Failure("\(active) has no faces to lay out")
  }

  private var chartInfo: [String: Any]
  {
    let images = layout.images
    guard let chart = images.chart else { return [:] }

    let all = Array(chart.map.faces.indices)
    let (low, high) = chart.map.bounds(of: all)
    return [
      "path": chart.path,
      "faces": all.count,
      "islands": chart.isLaidOut ? chart.map.islands().count : 0,
      "selected": images.picked.count,
      "seams": chart.seams.count,
      "low": [
        Double(low.x),
        Double(low.y),
      ],
      "high": [
        Double(high.x),
        Double(high.y),
      ],
      "hasUVs": chart.isLaidOut,
    ]
  }

  private func selectUVs(_ args: [String: Any]) throws
  {
    let images = layout.images
    if let name = args["mode"] as? String
    {
      guard let mode = Kraken.ImageSession.PickMode.allCases.first(where: { $0.rawValue.lowercased() == name })
      else { throw Failure("mode is vertex, edge, face or island") }

      images.mode = mode
    }
    if let at = numbers(args, "at"), at.count == 2
    {
      images.pick(at: SIMD2(Float(at[0]), Float(at[1])),
                  within: SIMD2(repeating: 0.02),
                  adding: args["adds"] as? Bool ?? false)
    }
    switch args["what"] as? String
    {
      case nil: break
      case "all": images.pickAll()
      case "none": images.picked = []
      case "invert": images.invertPicked()
      case "linked": images.pickLinked()
      default: throw Failure("what is all, none, invert or linked")
    }
  }

  private func transformUVs(_ args: [String: Any]) throws
  {
    let images = layout.images
    guard !images.picked.isEmpty else { throw Failure("no uvs are selected") }

    let move = numbers(args, "move") ?? [0, 0]
    let scale = numbers(args, "scale") ?? [1, 1]
    guard move.count == 2, scale.count == 2 else { throw Failure("move and scale need u v") }

    images.drag(named: "Transform UVs",
                turn: Float(args["turn"] as? Double ?? 0) * .pi / 180,
                scale: SIMD2(Float(scale[0]), Float(scale[1])),
                by: SIMD2(Float(move[0]), Float(move[1])))
    images.endDrag(keeps: true)
  }

  // MARK: pictures

  func images(_ op: String,
              _ args: [String: Any]) throws -> Any
  {
    let images = layout.images
    switch op
    {
      case "info": break
      case "open":
        try images.show(URL(fileURLWithPath: string(args, "file")))
      case "new":
        let width = args["width"] as? Int ?? 1024
        let height = args["height"] as? Int ?? width
        guard (1 ... 16384).contains(width), (1 ... 16384).contains(height) else { throw Failure("a picture is 1 to 16384 wide and high") }

        images.makePicture(named: args["name"] as? String ?? "Untitled",
                           width: width,
                           height: height)
      case "save":
        images.savePictures()
      case "sample":
        guard let at = numbers(args, "at"), at.count == 2 else { throw Failure("needs at as u v") }
        guard let picture = images.picture else { throw Failure("no picture is open") }
        guard let color = picture.sample(SIMD2(Float(at[0]), Float(at[1])),
                                         size: args["size"] as? Int ?? 1) else { throw Failure("at is outside the picture") }

        return [
          Double(color.x),
          Double(color.y),
          Double(color.z),
          Double(color.w),
        ]
      default:
        throw Failure("no op image.\(op)")
    }
    guard let picture = images.picture else { return ["pictures": images.choices.map(\.path)] }

    return [
      "file": picture.file.path,
      "width": picture.width,
      "height": picture.height,
      "edited": picture.isEdited,
      "pictures": images.choices.map(\.path),
    ]
  }

  // MARK: painting

  func paint(_ op: String,
             _ args: [String: Any]) async throws -> Any
  {
    try await openChart(args["path"] as? String)
    let painting = layout.painting
    painting.follow()
    await settle()
    switch op
    {
      case "info": break
      case "slot":
        try await pickSlot(args)
      case "brush":
        try setBrush(args)
      case "stroke":
        try stroke(args)
      default:
        throw Failure("no op paint.\(op)")
    }
    await settle()
    return paintInfo
  }

  private var paintInfo: [String: Any]
  {
    let painting = layout.painting
    return [
      "tool": painting.tool.rawValue.lowercased(),
      "blend": painting.blend.rawValue.lowercased(),
      "radius": painting.radius,
      "strength": painting.strength,
      "color": [
        painting.color.x,
        painting.color.y,
        painting.color.z,
      ].map(Double.init),
      "slot": painting.active?.rawValue ?? "",
      "slots": painting.slots.filter { $0.file != nil }.map
      {
        [
          "input": $0.input.rawValue,
          "file": $0.file?.path ?? "",
        ]
      },
    ]
  }

  /// Paints on an input's picture, which is made first when there is none.
  private func pickSlot(_ args: [String: Any]) async throws
  {
    let painting = layout.painting
    let name = try string(args, "input")
    if let slot = painting.slots.first(where: { $0.input.rawValue == name && $0.file != nil })
    {
      painting.paint(on: slot)
      return
    }
    guard let input = Kraken.ShaderInput(rawValue: name) else { throw Failure("no input \(name)") }

    painting.addPicture(to: input, size: args["size"] as? Int ?? 1024)
    _ = await onStage { _ in true }
    await settle()
    guard painting.active == input else { throw Failure("\(name) can't read a picture") }
  }

  private func setBrush(_ args: [String: Any]) throws
  {
    let painting = layout.painting
    if let name = args["tool"] as? String
    {
      guard let tool = Kraken.PaintTool.allCases.first(where: { $0.rawValue.lowercased() == name })
      else
      {
        throw Failure("tool is one of \(Kraken.PaintTool.allCases.map { $0.rawValue.lowercased() }.joined(separator: ", "))")
      }

      painting.tool = tool
    }
    if let name = args["blend"] as? String
    {
      guard let blend = Kraken.PaintBlend.allCases.first(where: { $0.rawValue.lowercased() == name })
      else
      {
        throw Failure("blend is one of \(Kraken.PaintBlend.allCases.map { $0.rawValue.lowercased() }.joined(separator: ", "))")
      }

      painting.blend = blend
    }
    if let radius = args["radius"] as? Double
    {
      painting.radius = radius.clamped(to: Kraken.Brush.radii)
    }
    if let strength = args["strength"] as? Double { painting.strength = min(max(strength, 0), 1) }
    if let color = numbers(args, "color"), color.count == 3
    {
      painting.color = SIMD3(Float(color[0]), Float(color[1]), Float(color[2]))
    }
    if let axes = args["mirror"] as? [Bool] { painting.mirror = Kraken.MirrorAxes(axes) }
  }

  /// Draws a stroke through points of the picture, each as u v, with a brush `radius` of the picture wide.
  private func stroke(_ args: [String: Any]) throws
  {
    guard let points = args["points"] as? [[Double]], points.allSatisfy({ $0.count == 2 }), let first = points.first
    else { throw Failure("needs points as u v pairs") }
    guard let picture = layout.images.picture else { throw Failure("there is no picture to paint on") }

    let painting = layout.painting
    let across = Float(args["radius"] as? Double ?? 0.05)
    let wide = Float(picture.width) / Float(picture.height)
    let reach = SIMD2(across, across * wide)
    func place(_ point: [Double]) -> SIMD2<Float>
    {
      SIMD2(Float(point[0]), Float(point[1]))
    }

    guard painting.begin(on: place(first),
                         reach: reach,
                         inverts: false) else { return }

    for point in points.dropFirst()
    {
      painting.move(to: place(point), reach: reach)
    }
    painting.end()
  }
}

private extension Kraken.ImageSession.Projection
{
  /// Its name in scripts.
  var script: String
  {
    switch self
    {
      case .unwrap: "unwrap"
      case .smart: "smart"
      case .cube: "cube"
      case .cylinder: "cylinder"
      case .sphere: "sphere"
      case .view: "view"
      case .reset: "reset"
    }
  }
}
