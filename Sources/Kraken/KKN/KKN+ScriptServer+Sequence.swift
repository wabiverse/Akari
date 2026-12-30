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
import OpenUSDKit

extension Kraken.ScriptServer
{
  private typealias Sequencing = Kraken.Sequencing

  /// Lays out clips on tracks for a script. The edits are the ones the sequence editor makes, so they undo the same way,
  /// and an editor that shows the timeline follows along.
  func sequence(_ op: String,
                _ args: [String: Any]) async throws -> Any
  {
    switch op
    {
      case "timelines":
        return await onStage { Sequencing.timelines($0) }
      case "make":
        let made = try await edit("Add Timeline")
        { stage in
          guard let path = Sequencing.makeTimeline(stage)
          else { throw Sequencing.Failure(description: "no timeline could be made here") }

          return path
        }
        layout.sequencing.open(made)
        return made
      case "tracks":
        let path = try string(args, "timeline")
        guard let timeline = await onStage({ Sequencing.timeline($0, path) })
        else { throw Failure("no timeline at \(path)") }

        return timeline.tracks.map(describe)
      case "track":
        let target = try string(args, "path")
        return await onStage
        {
          Sequencing.track($0,
                           moving: Sequencing.character($0, target)?.root ?? target)
        }
        .map(describe) ?? NSNull()
      case "clips":
        let target = try string(args, "path")
        return await onStage { Sequencing.sources($0, for: target) }.map
        { source in
          [
            "name": source.name,
            "path": source.path,
            "start": source.start,
            "end": source.end,
          ] as [String: Any]
        }
      case "add": return try await addStrip(args)
      case "set": return try await setStrip(args)
      case "split": return try await splitStrip(args)
      case "remove": return try await removeStrip(args)
      case "gap": return try await setGap(args)
      default: throw Failure("sequence has no \(op)")
    }
  }

  /// Runs an undoable edit on the stage, then shows what came of it.
  private func edit<T: Sendable>(_ title: String,
                                 _ work: @escaping @Sendable (UsdStage) throws -> T) async throws -> T
  {
    layout.checkpoint(title)
    let made = await onStage
    { stage in
      Result { try Kraken.Authoring.inDepartment(stage) { Result { try work(stage) } }.get() }
    }
    layout.sequencing.changed()
    await settle()
    switch made
    {
      case let .success(value): return value
      case let .failure(error): throw Failure("\(error)")
    }
  }

  // MARK: strips

  private func addStrip(_ args: [String: Any]) async throws -> [String: Any]
  {
    let target = try string(args, "path")
    let clip = args["clip"] as? String
    let timeline = args["timeline"] as? String
    let at = numbers(args, "at")?.first ?? layout.hydra.currentTimeCode.rounded()
    let layer = Int(numbers(args, "layer")?.first ?? 0)
    let pick = try await edit("Add Strip")
    { stage in
      try Sequencing.add(stage,
                         clip,
                         to: target,
                         on: timeline,
                         at: at,
                         layer: layer)
    }
    return [
      "track": pick.track,
      "strip": pick.strip,
    ]
  }

  /// The values that a script gives a strip.
  private struct Change
  {
    var values: [String: Double] = [:]
    var knots: [Akari.Time.Knot]?
    var isSmooth = true
    var isAdded: Bool?
    var carriesMotion: Bool?

    func apply(to strip: inout Kraken.Sequencing.Strip)
    {
      if let layer = values["layer"] { strip.time.track = max(Int(layer), 0) }
      if let start = values["start"] { strip.time = strip.time.moved(by: start - strip.time.span.start) }
      if let end = values["end"]
      {
        let start = strip.time.span.start
        strip.time = strip.time.stretched(to: .init(start: start,
                                                    end: max(end, start + Akari.Time.Strip.shortest)))
      }
      if values["trimStart"] != nil || values["trimEnd"] != nil
      {
        let span = strip.time.span
        strip.time = strip.time.trimmed(to: .init(start: values["trimStart"] ?? span.start,
                                                  end: values["trimEnd"] ?? span.end))
      }
      if let start = values["clipStart"] { strip.time.clipStart = start }
      if let end = values["clipEnd"] { strip.time.clipEnd = end }
      if let loops = values["loops"] { strip.time.loops = max(loops, 0.01) }
      if let offset = values["loopOffset"] { strip.time.loopOffset = offset }
      if let weight = values["weight"] { strip.weight = min(max(weight, 0), 1) }

      let span = strip.time.span
      if let fade = values["fadeIn"] { strip.time.fadeInEnd = fade > 0 ? min(span.start + fade, span.end) : nil }
      if let fade = values["fadeOut"] { strip.time.fadeOutStart = fade > 0 ? max(span.end - fade, span.start) : nil }
      if let knots { strip.time.warp = knots.count > 1 ? .init(knots: knots, isSmooth: isSmooth) : nil }
      if let isAdded { strip.time.blend = isAdded ? .add : .over }
      if let carriesMotion { strip.time.carriesMotion = carriesMotion }
    }
  }

  private static let stripValues = [
    "layer",
    "start",
    "end",
    "trimStart",
    "trimEnd",
    "clipStart",
    "clipEnd",
    "loops",
    "loopOffset",
    "weight",
    "fadeIn",
    "fadeOut",
  ]

  private func setStrip(_ args: [String: Any]) async throws -> [String: Any]
  {
    var change = Change()
    for name in Self.stripValues
    {
      if let value = numbers(args, name)?.first { change.values[name] = value }
    }
    if let pairs = args["warp"] as? [[Any]]
    {
      let points = pairs.map { $0.compactMap { ($0 as? NSNumber)?.doubleValue } }
      guard points.allSatisfy({ $0.count == 2 }) else { throw Failure("warp is a list of [strip, clip] pairs") }

      change.knots = points.map { Akari.Time.Knot(input: $0[0], output: $0[1]) }
    }
    change.isSmooth = args["smooth"] as? Bool ?? true
    change.isAdded = args["add"] as? Bool
    change.carriesMotion = args["carriesMotion"] as? Bool

    let edit = change
    return try await editTrack("Change Strip", args)
    { track, name in
      guard var strip = track[name] else { return }

      edit.apply(to: &strip)
      track[name] = strip
    }
  }

  private func splitStrip(_ args: [String: Any]) async throws -> [String: Any]
  {
    guard let at = numbers(args, "at")?.first else { throw Failure("needs at") }

    return try await editTrack("Split Strip", args)
    { track, name in
      guard let strip = track[name],
            let (first, second) = strip.time.split(at: at, naming: track.freshName(strip.clipName))
      else { throw Sequencing.Failure(description: "\(name) isn't playing at \(at)") }

      var other = strip
      other.time = second
      track[name]?.time = first
      track.strips.append(other)
    }
  }

  private func removeStrip(_ args: [String: Any]) async throws -> Any
  {
    guard args["strip"] == nil
    else { return try await editTrack("Delete Strip", args) { track, name in track[name] = nil } }

    let path = try string(args, "track")
    try await edit("Delete Track")
    { stage in
      guard let track = Sequencing.track(stage, path)
      else { throw Sequencing.Failure(description: "no track at \(path)") }

      Sequencing.removeTrack(stage, track)
    }
    return true
  }

  private func setGap(_ args: [String: Any]) async throws -> [String: Any]
  {
    guard let gap = try Akari.Time.Sequence.Gap(rawValue: string(args, "gap")) else { throw Failure("gap is hold or rest") }

    return try await editTrack("Gaps Between Strips", args, needsStrip: false) { track, _ in track.gap = gap }
  }

  /// Changes a track, writes it and mixes it again, then returns it as it is now.
  private func editTrack(_ title: String,
                         _ args: [String: Any],
                         needsStrip: Bool = true,
                         _ body: @escaping @Sendable (inout Kraken.Sequencing.Track, String) throws -> Void)
    async throws -> [String: Any]
  {
    let path = try string(args, "track")
    let name = needsStrip ? try string(args, "strip") : ""
    let track = try await edit(title)
    { stage in
      guard var track = Sequencing.track(stage, path)
      else { throw Sequencing.Failure(description: "no track at \(path)") }
      guard !needsStrip || track[name] != nil
      else { throw Sequencing.Failure(description: "\(path) has no strip \(name)") }

      try body(&track, name)
      Sequencing.apply(stage, track)
      return track
    }
    return describe(track)
  }

  // MARK: replies

  private func describe(_ track: Kraken.Sequencing.Track) -> [String: Any]
  {
    [
      "path": track.path,
      "target": track.target,
      "gap": track.gap.rawValue,
      "strips": track.strips.sorted { $0.time.span.start < $1.time.span.start }.map(describe),
    ]
  }

  private func describe(_ strip: Kraken.Sequencing.Strip) -> [String: Any]
  {
    let time = strip.time
    return [
      "name": strip.id,
      "clip": strip.source,
      "layer": time.track,
      "start": time.span.start,
      "end": time.span.end,
      "clipStart": time.clipStart,
      "clipEnd": time.clipEnd,
      "loops": time.loops,
      "loopOffset": time.loopOffset,
      "speed": time.speed,
      "weight": strip.weight,
      "fadeIn": (time.fadeInEnd ?? time.span.start) - time.span.start,
      "fadeOut": time.span.end - (time.fadeOutStart ?? time.span.end),
      "add": time.blend == .add,
      "carriesMotion": time.carriesMotion,
      "warp": time.warp?.knots.map { [$0.input, $0.output] } ?? [],
      "smooth": time.warp?.isSmooth ?? true,
    ]
  }
}
