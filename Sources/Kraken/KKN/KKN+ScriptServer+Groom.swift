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

extension Kraken.ScriptServer
{
  private typealias Groom = Kraken.Groom

  /// Grooms hair for a script, through the same session the hair panel works. Every command returns what the hair is
  /// like afterwards.
  func groom(_ op: String,
             _ args: [String: Any]) async throws -> Any
  {
    let groom = layout.groom
    do
    {
      switch op
      {
        case "start": try await groom.start(string(args, "path"), adding: args["adding"] as? Bool ?? false)
        case "stop": await groom.finish()
        case "info": break
        default:
          guard groom.running else { throw Failure("no hair is being groomed") }

          try await work(op, args)
      }
    }
    catch let refusal as Groom.Refusal
    {
      throw Failure(refusal.why)
    }

    await groom.settle()
    await settle()
    return info()
  }

  private func work(_ op: String,
                    _ args: [String: Any]) async throws
  {
    let groom = layout.groom
    switch op
    {
      case "set": try await set(args)
      case "stroke": try stroke(args)
      case "braid":
        setWeave(args)
        try await groom.braid(along: places(args))
      case "unbraid": await groom.unbraid()
      case "strips":
        if let shortest = number(args, "shortest") { groom.shortestStrip = shortest }
        try await groom.grow(alongStrips: args["meshes"] as? [String] ?? [])
      case "pick":
        let picks = try choice(Groom.Session.Picks.self, "which", string(args, "which"))
        await groom.pick(picks)
      case "rest":
        await groom.rest(on: args["on"] as? [String], follow: args["follow"] as? [String])
      default: throw Failure("groom has no \(op)")
    }
  }

  // MARK: settings

  private func set(_ args: [String: Any]) async throws
  {
    let groom = layout.groom
    var look = groom.look
    for (name, key) in Groom.Look.names
    {
      if let value = number(args, name) { look[keyPath: key] = value }
    }
    look.root = try color(args, "root") ?? look.root
    look.end = try color(args, "end") ?? look.end
    if look != groom.look { await groom.wear(look) }

    if let radius = number(args, "radius") { groom.radius = radius.clamped(to: Kraken.Brush.radii) }
    if let strength = number(args, "strength") { groom.strength = strength }
    if let mirror = args["mirror"] as? [Bool] { groom.mirror = .init(mirror) }
    if let spacing = number(args, "spacing") { groom.sprout.spacing = Float(spacing) }
    if let length = number(args, "length") { groom.sprout.length = Float(length) }
    if let fall = number(args, "fall") { groom.sprout.fall = Float(fall) }
    if let isMatching = args["matching"] as? Bool { groom.sprout.isMatching = isMatching }
    if let along = number(args, "along") { await groom.setAlong(Int(along)) }
  }

  private func setWeave(_ args: [String: Any])
  {
    let groom = layout.groom
    groom.weave.width = number(args, "width") ?? groom.weave.width
    groom.weave.taper = number(args, "taper") ?? groom.weave.taper
    groom.weave.crossings = number(args, "crossings") ?? groom.weave.crossings
    groom.weave.looseness = number(args, "looseness") ?? groom.weave.looseness
    groom.weave.tail = number(args, "tail") ?? groom.weave.tail
  }

  private func color(_ args: [String: Any],
                     _ name: String) throws -> SIMD3<Float>?
  {
    guard let values = numbers(args, name) else { return nil }
    guard values.count == 3 else { throw Failure("\(name) needs red, green and blue") }

    return SIMD3(Float(values[0]), Float(values[1]), Float(values[2]))
  }

  // MARK: strokes

  /// The places a stroke goes through, in meters in the world.
  private func places(_ args: [String: Any]) throws -> [Groom.Place]
  {
    let numbers = numbers(args, "through") ?? []
    guard !numbers.isEmpty, numbers.count % 3 == 0 else { throw Failure("through needs three numbers for each place, in meters") }

    return stride(from: 0,
                  to: numbers.count,
                  by: 3).compactMap
    {
      layout.groom.place(at: SIMD3(numbers[$0], numbers[$0 + 1], numbers[$0 + 2]))
    }
  }

  private func stroke(_ args: [String: Any]) throws
  {
    let groom = layout.groom
    groom.tool = try choice(Groom.Tool.self, "tool", string(args, "tool"))
    if let size = number(args, "size") { groom.size = size }
    if let strength = number(args, "strength") { groom.strength = strength }

    let places = try places(args)
    groom.press(places[0], inverts: args["inverts"] as? Bool ?? false)
    for place in places.dropFirst()
    {
      groom.drag(to: place)
    }
    groom.release()
  }

  // MARK: reading

  private func info() -> [String: Any]
  {
    let groom = layout.groom
    let points = groom.view.points
    let low = points.dropFirst().reduce(points.first ?? .zero) { pointwiseMin($0, $1) }
    let high = points.dropFirst().reduce(points.first ?? .zero) { pointwiseMax($0, $1) }

    return [
      "running": groom.running,
      "tool": groom.tool.rawValue.lowercased(),
      "radius": groom.radius,
      "strength": groom.strength,
      "mesh": groom.mesh ?? "",
      "hair": groom.hair ?? "",
      "guides": groom.guideCount,
      "strands": groom.strandCount,
      "along": groom.along,
      "picked": groom.pickedCount,
      "braided": groom.view.guides.parts.count { $0 > 0 },
      "length": groom.averageLength,
      "low": numbers(groom.inWorld(low)),
      "high": numbers(groom.inWorld(high)),
      "on": groom.bodies,
      "follow": groom.follows,
    ]
  }

  private func numbers(_ p: SIMD3<Double>) -> [Double]
  {
    [
      p.x,
      p.y,
      p.z,
    ]
  }
}
