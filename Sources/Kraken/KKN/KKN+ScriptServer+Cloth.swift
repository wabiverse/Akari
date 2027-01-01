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
  private typealias Cloth = Kraken.Cloth

  /// Drapes meshes as cloth for a script, through the same session the cloth panel works. Every command but the ones
  /// that make something returns how the garment hangs.
  func cloth(_ op: String,
             _ args: [String: Any]) async throws -> Any
  {
    switch op
    {
      case "make": return try await makeGarment(args)
      case "start": try await startCloth(args)
      case "stop": await stopCloth()
      case "hang": return try await hangCloth(args)
      case "info": break
      default:
        guard layout.cloth.running else { throw Failure("no cloth is draping") }

        if op == "key"
        {
          await keyCloth(args)
          return true
        }
        if op == "keep" { return await keepCloth() }
        if op == "record" { return try await recordCloth(args) }
        try await workCloth(op, args)
    }

    return clothInfo()
  }

  /// The commands that need a garment to be draping.
  private func workCloth(_ op: String,
                         _ args: [String: Any]) async throws
  {
    let cloth = layout.cloth
    switch op
    {
      case "set": try setCloth(args)
      case "pin": pinCloth(args)
      case "unpin": cloth.clearPins()
      case "collide": changeColliders(args)
      case "follow": try cloth.follow(string(args, "path"))
      case "run": await cloth.run(number(args, "seconds") ?? 1)
      case "play": cloth.playing = args["on"] as? Bool ?? true
      case "pull": try await pullCloth(args)
      case "reset": cloth.reset()
      default: throw Failure("cloth has no \(op)")
    }
  }

  // MARK: starting and ending

  private func startCloth(_ args: [String: Any]) async throws
  {
    let path = try string(args, "path")

    do
    {
      try await layout.cloth.start(path, on: args["colliders"] as? [String] ?? [])
    }
    catch
    {
      throw Failure(error.why)
    }
  }

  private func makeGarment(_ args: [String: Any]) async throws -> String
  {
    let pattern = try choice(Cloth.Pattern.self, "shape", string(args, "shape"))
    let weave = try choice(Cloth.Weave.self, "weave", args["weave"] as? String ?? Cloth.Weave.medium.rawValue)

    do
    {
      return try await layout.cloth.make(pattern,
                                         weave: weave,
                                         around: args["around"] as? [String] ?? [])
    }
    catch
    {
      throw Failure(error.why)
    }
  }

  private func keepCloth() async -> String
  {
    let path = layout.cloth.path ?? ""
    layout.cloth.keep()
    await settle()
    return path
  }

  private func recordCloth(_ args: [String: Any]) async throws -> String
  {
    guard let frames = numbers(args, "frames"), frames.count == 2, frames[0] < frames[1]
    else { throw Failure("frames needs a first and a last one") }

    let path = layout.cloth.path ?? ""
    await layout.cloth.record(over: Int(frames[0]) ... Int(frames[1]))
    await settle()
    return path
  }

  /// Hangs a garment on the bones of the character it is bound to, and returns how it was laid out.
  private func hangCloth(_ args: [String: Any]) async throws -> [String: Any]
  {
    let cloth = layout.cloth
    if let columns = number(args, "columns") { cloth.hanging.columns = min(max(Int(columns), 2), 64) }
    if let rows = number(args, "rows") { cloth.hanging.rows = min(max(Int(rows), 2), 64) }
    if let ease = number(args, "ease") { cloth.hanging.ease = ease }

    do
    {
      try await cloth.hang(string(args, "path"))
    }
    catch let refusal as Cloth.HangRefusal
    {
      throw Failure(refusal.why)
    }
    await settle()
    return [
      "columns": cloth.hanging.columns,
      "rows": cloth.hanging.rows,
    ]
  }

  private func stopCloth() async
  {
    layout.cloth.stop()
    await settle()
  }

  // MARK: working it

  private func setCloth(_ args: [String: Any]) throws
  {
    let cloth = layout.cloth

    if let name = args["preset"] as? String
    {
      try cloth.settings.wear(choice(Cloth.Preset.self, "preset", name))
    }

    for name in Cloth.Settings.names.keys
    {
      if let value = number(args, name) { cloth.set(name, value) }
    }

    if let hand = number(args, "hand") { cloth.hand = hand }
  }

  private func keyCloth(_ args: [String: Any]) async
  {
    let values = Cloth.Settings.names.keys.reduce(into: [String: Double]()) { $0[$1] = number(args, $1) }
    await layout.cloth.key(values, on: number(args, "frame") ?? layout.hydra.currentTimeCode)
  }

  private func pinCloth(_ args: [String: Any])
  {
    if args["top"] as? Bool == true { layout.cloth.pinTop() }
    layout.cloth.pin((numbers(args, "points") ?? []).map { Int($0) })
  }

  private func changeColliders(_ args: [String: Any])
  {
    for path in args["remove"] as? [String] ?? []
    {
      layout.cloth.removeCollider(path)
    }
    layout.cloth.addColliders(args["add"] as? [String] ?? [])
  }

  /// Pulls the cloth nearest a place by some way, over some time, then lets go of it.
  private func pullCloth(_ args: [String: Any]) async throws
  {
    let cloth = layout.cloth
    let at = try place(args, "at")
    let by = try place(args, "by")

    await cloth.run(0)
    guard let point = cloth.surface.nearest(to: at) else { throw Failure("the cloth has no points") }

    cloth.take(point, at: cloth.surface.points[point])

    let seconds = number(args, "seconds") ?? 0.5
    let steps = max(Int(seconds * 20), 1)
    for step in 1 ... steps
    {
      cloth.pull(by: by * Double(step) / Double(steps))
      await cloth.run(seconds / Double(steps))
    }

    cloth.drop()
  }

  // MARK: answers and arguments

  private func clothInfo() -> [String: Any]
  {
    let cloth = layout.cloth
    let bounds = cloth.surface.bounds

    return [
      "path": cloth.path ?? "",
      "running": cloth.running,
      "playing": cloth.playing,
      "points": cloth.surface.points.count,
      "pins": cloth.pins.keys.sorted(),
      "colliders": cloth.colliders,
      "carrier": cloth.carrier ?? "",
      "gusts": (cloth.live ?? cloth.settings).gusts,
      "low": bounds.map
      {
        [
          $0.low.x,
          $0.low.y,
          $0.low.z,
        ]
      } ?? [],
      "high": bounds.map
      {
        [
          $0.high.x,
          $0.high.y,
          $0.high.z,
        ]
      } ?? [],
      "size": cloth.settings.fabric.size,
      "wind": (cloth.live ?? cloth.settings).wind,
    ]
  }

  func number(_ args: [String: Any],
              _ name: String) -> Double?
  {
    numbers(args, name)?.first
  }

  private func place(_ args: [String: Any],
                     _ name: String) throws -> SIMD3<Double>
  {
    guard let values = numbers(args, name), values.count == 3
    else { throw Failure("\(name) needs three numbers in meters") }

    return SIMD3(values[0], values[1], values[2])
  }

  private func choice<Choice: RawRepresentable & CaseIterable>(_: Choice.Type,
                                                               _ name: String,
                                                               _ text: String) throws -> Choice
    where Choice.RawValue == String
  {
    guard let found = Choice(rawValue: text.capitalized)
    else { throw Failure("\(name) is one of \(Choice.allCases.map { $0.rawValue.lowercased() }.joined(separator: ", "))") }

    return found
  }
}
