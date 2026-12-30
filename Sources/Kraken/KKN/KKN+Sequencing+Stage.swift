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
import HdAkari
import HydraKit
import OpenUSDKit

/// Reading tracks and their strips from the stage, and writing them back.
extension Kraken.Sequencing
{
  private nonisolated static let schema = "SequenceChildAPI"

  /// The binding of a track, which names the prim it moves.
  private nonisolated static let binding = "SequenceBindingAPI:motion"
  private nonisolated static let targets = Tf.Token("sequence:binding:motion:targetPrims")

  /// The values that a child of a sequence has of its own.
  private nonisolated static let values = [
    "source",
    "startTime",
    "endTime",
    "childStartTime",
    "childEndTime",
    "loops",
    "loopOffset",
    "carriesMotion",
    "warp",
    "warpInterpolation",
    "track",
    "blendMode",
    "weight",
    "fadeInEndTime",
    "fadeOutStartTime",
  ]

  /// Returns the full name of a value of one strip.
  private nonisolated static func key(_ strip: String,
                                      _ value: String) -> String
  {
    "sequence:child:\(strip):\(value)"
  }

  /// Returns whether a prim is a track.
  nonisolated static func isTrack(_ prim: UsdPrim) -> Bool
  {
    prim.isValid
      && prim.hasAPI("SequenceAPI")
      && prim.GetRelationship(targets).targets.first != nil
  }

  /// Returns whether a prim is a timeline, which is a sequence that moves nothing of its own.
  nonisolated static func isTimeline(_ prim: UsdPrim) -> Bool
  {
    prim.isValid
      && prim.typeName.string != "SkelAnimation"
      && prim.hasAPI("SequenceAPI")
      && !isTrack(prim)
  }

  /// The names of a sequence's children, which are the strips of a track and the tracks of a timeline.
  nonisolated static func names(_ prim: UsdPrim) -> [String]
  {
    let prefix = schema + ":"
    return Array(prim.__GetAppliedSchemasUnsafe().pointee).compactMap
    { applied in
      let name = applied.string
      return name.hasPrefix(prefix) ? String(name.dropFirst(prefix.count)) : nil
    }
  }

  /// Returns the path of what a strip plays.
  nonisolated static func source(_ prim: UsdPrim,
                                 _ strip: String) -> String?
  {
    prim.GetRelationship(Tf.Token(key(strip, "source"))).targets.first?.string
  }

  // MARK: reading

  /// Returns the path of every timeline of a scene. They sit near the top of it, so nothing deep is searched.
  nonisolated static func timelines(_ stage: UsdStage) -> [String]
  {
    var found: [String] = []
    func look(_ prim: UsdPrim,
              depth: Int)
    {
      for child in prim.children where child.isActive
      {
        if isTimeline(child)
        {
          found.append(child.path.string)
        }
        else if depth > 1
        {
          look(child, depth: depth - 1)
        }
      }
    }
    look(stage.GetPseudoRoot(), depth: 3)
    return found
  }

  nonisolated static func timeline(_ stage: UsdStage,
                                   _ path: String) -> Timeline?
  {
    let prim = stage.GetPrimAtPath(Sdf.Path(path))
    guard isTimeline(prim) else { return nil }

    let rows = names(prim).compactMap
    { name -> (row: Int32, track: Track)? in
      guard let track = source(prim, name).flatMap({ track(stage, $0) }) else { return nil }

      return (prim.attribute(named: key(name, "track"))?.get(Int32.self) ?? 0, track)
    }
    return Timeline(path: path,
                    tracks: rows.sorted { ($0.row, $0.track.name) < ($1.row, $1.track.name) }.map(\.track))
  }

  nonisolated static func track(_ stage: UsdStage,
                                _ path: String) -> Track?
  {
    let prim = stage.GetPrimAtPath(Sdf.Path(path))
    guard isTrack(prim), let target = prim.GetRelationship(targets).targets.first else { return nil }

    let isCharacter = prim.typeName.string == "SkelAnimation"
    return Track(path: path,
                 target: isCharacter ? root(over: stage.GetPrimAtPath(target)) ?? target.string : target.string,
                 isCharacter: isCharacter,
                 strips: names(prim).compactMap { strip(prim, $0) },
                 gap: token(prim, "sequence:gapMode").flatMap(Akari.Time.Sequence.Gap.init) ?? .hold)
  }

  /// Returns the track that moves a character or an object, looked for in every timeline.
  nonisolated static func track(_ stage: UsdStage,
                                moving target: String) -> Track?
  {
    if let character = character(stage, target),
       let own = character.clips.first(where: { isTrack(stage.GetPrimAtPath(Sdf.Path($0.path))) })
    {
      return track(stage, own.path)
    }

    return timelines(stage).lazy
      .compactMap { timeline(stage, $0) }
      .flatMap(\.tracks)
      .first { $0.target == target }
  }

  /// Returns the character a prim is a part of. A group that only holds one is an object of its own.
  nonisolated static func character(_ stage: UsdStage,
                                    _ path: String) -> Kraken.Animation.Character?
  {
    guard root(over: stage.GetPrimAtPath(Sdf.Path(path))) != nil else { return nil }

    return Kraken.Animation.character(stage, at: path)
  }

  private nonisolated static func root(over prim: UsdPrim) -> String?
  {
    var prim = prim
    while prim.isValid, !prim.IsPseudoRoot()
    {
      if prim.typeName.string == "SkelRoot" { return prim.path.string }

      prim = prim.GetParent()
    }
    return nil
  }

  private nonisolated static func strip(_ prim: UsdPrim,
                                        _ name: String) -> Strip?
  {
    func code(_ value: String) -> Double?
    {
      prim.attribute(named: key(name, value))?.get(Gf.TimeCode.self)?.GetValue()
    }
    func number(_ value: String) -> Double?
    {
      prim.attribute(named: key(name, value))?.get(Double.self)
    }

    guard let source = source(prim, name),
          let start = code("startTime"),
          let end = code("endTime"),
          let clipStart = code("childStartTime"),
          let clipEnd = code("childEndTime")
    else { return nil }

    var strip = Akari.Time.Strip(name: name,
                                 span: Akari.Time.Interval(start: start, end: end),
                                 clipStart: clipStart,
                                 clipEnd: clipEnd)
    strip.track = Int(prim.attribute(named: key(name, "track"))?.get(Int32.self) ?? 0)
    strip.loops = number("loops") ?? 1
    strip.loopOffset = number("loopOffset") ?? 0
    strip.carriesMotion = prim.attribute(named: key(name, "carriesMotion"))?.get(Bool.self) ?? false
    strip.blend = token(prim, key(name, "blendMode")).flatMap(Akari.Time.Strip.Blend.init) ?? .over
    strip.fadeInEnd = code("fadeInEndTime")
    strip.fadeOutStart = code("fadeOutStartTime")
    strip.warp = warp(prim, name)

    let weight = prim.attribute(named: key(name, "weight"))
    return Strip(time: strip,
                 source: source,
                 weight: weight?.get(Double.self) ?? 1,
                 isWeightKeyed: weight?.timeSamples.isEmpty == false)
  }

  private nonisolated static func warp(_ prim: UsdPrim,
                                       _ name: String) -> Akari.Time.Strip.Warp?
  {
    guard let attribute = prim.attribute(named: key(name, "warp")) else { return nil }

    let numbers = Array(Pixar.HdAkariArrayNumbers(attribute, .nan))
    guard numbers.count >= 4 else { return nil }

    let knots = stride(from: 0,
                       to: numbers.count - 1,
                       by: 2).map { Akari.Time.Knot(input: numbers[$0], output: numbers[$0 + 1]) }
    return Akari.Time.Strip.Warp(knots: knots,
                                 isSmooth: token(prim, key(name, "warpInterpolation")) != "linear")
  }

  private nonisolated static func token(_ prim: UsdPrim,
                                        _ name: String) -> String?
  {
    prim.attribute(named: name)?.get(Tf.Token.self)?.string
  }

  // MARK: writing

  /// Makes a timeline beside the scene's other prims, and returns its path.
  nonisolated static func makeTimeline(_ stage: UsdStage) -> String?
  {
    let home = Kraken.SceneEdit.home(stage, under: nil).prim
    // A timeline inside of a character would be taken for a part of it.
    let parent = home.isValid && root(over: home) == nil ? home : stage.GetPseudoRoot()
    let taken = Set(parent.children.map(\.name.string))
    let path = parent.path.AppendChild(Tf.Token(freshName(timelineName, besides: taken)))
    let prim = stage.DefinePrim(path, Tf.Token("Scope"))
    guard prim.isValid else { return nil }

    Kraken.Posing.markSequence(prim,
                               start: 0,
                               end: 0)
    return path.string
  }

  /// Returns the track that moves `target`, made and put on the timeline when there is none.
  nonisolated static func makeTrack(_ stage: UsdStage,
                                    moving target: String,
                                    on timeline: String) throws -> Track
  {
    let made: Track
    if let held = track(stage, moving: target)
    {
      made = held
    }
    else if let character = character(stage, target)
    {
      made = try makeTrack(stage,
                           at: Sdf.Path(character.root).AppendChild(Tf.Token(motionName)),
                           typed: "SkelAnimation",
                           moving: character.skeleton)
    }
    else
    {
      let prim = stage.GetPrimAtPath(Sdf.Path(target))
      guard prim.isValid, prim.isA(.xformable) else { throw Failure(description: "\(target) can't be moved") }

      let holder = stage.GetPrimAtPath(Sdf.Path(timeline))
      let taken = Set(holder.children.map(\.name.string))
      let name = freshName(name(of: target), besides: taken)
      made = try makeTrack(stage,
                           at: Sdf.Path(timeline).AppendChild(Tf.Token(name)),
                           typed: "Scope",
                           moving: target)
    }

    put(stage, made, on: timeline)
    return made
  }

  private nonisolated static func makeTrack(_ stage: UsdStage,
                                            at path: Sdf.Path,
                                            typed type: String,
                                            moving target: String) throws -> Track
  {
    let prim = stage.DefinePrim(path, Tf.Token(type))
    guard prim.isValid else { throw Failure(description: "No track could be made at \(path.string)") }

    Kraken.Posing.markSequence(prim,
                               start: 0,
                               end: 0)
    _ = prim.AddAppliedSchema(Tf.Token(binding))
    let relationship = prim.CreateRelationship(targets, false)
    relationship.targets = [Sdf.Path(target)]

    guard let made = track(stage, path.string)
    else { throw Failure(description: "No track could be made at \(path.string)") }

    return made
  }

  /// Adds a track to the bottom of a timeline that doesn't have it yet.
  private nonisolated static func put(_ stage: UsdStage,
                                      _ track: Track,
                                      on timeline: String)
  {
    let prim = stage.GetPrimAtPath(Sdf.Path(timeline))
    let held = names(prim)
    guard prim.isValid, !held.contains(where: { source(prim, $0) == track.path }) else { return }

    let name = freshName(track.name, besides: Set(held))
    _ = prim.AddAppliedSchema(Tf.Token(schema + ":" + name))
    let relationship = prim.CreateRelationship(Tf.Token(key(name, "source")), false)
    relationship.targets = [Sdf.Path(track.path)]
    set(prim,
        key(name, "track"),
        .int,
        Int32(held.count))
  }

  /// Takes a track off every timeline and removes it. A character goes back to the first clip it played.
  nonisolated static func removeTrack(_ stage: UsdStage,
                                      _ track: Track)
  {
    for path in timelines(stage)
    {
      let prim = stage.GetPrimAtPath(Sdf.Path(path))
      for name in names(prim) where source(prim, name) == track.path
      {
        remove(prim, name)
      }
    }

    if track.isCharacter, let character = character(stage, track.target), let first = track.sequence.strips.first
    {
      Kraken.Animation.keep(stage,
                            skeleton: character.skeleton,
                            clip: track[first.name]?.source ?? first.name)
    }
    _ = stage.RemovePrim(Sdf.Path(track.path))
  }

  /// Writes the strips of a track, taking away the ones it no longer has, and settles how long its timelines are.
  nonisolated static func write(_ stage: UsdStage,
                                _ track: Track)
  {
    let prim = stage.GetPrimAtPath(Sdf.Path(track.path))
    guard prim.isValid else { return }

    let kept = Set(track.strips.map(\.id))
    for name in names(prim) where !kept.contains(name)
    {
      remove(prim, name)
    }
    for strip in track.strips
    {
      write(prim, strip)
    }
    set(prim,
        "sequence:gapMode",
        .token,
        Tf.Token(track.gap.rawValue))

    let span = track.sequence.span ?? Akari.Time.Interval(start: 0, end: 0)
    Kraken.Posing.markSequence(prim,
                               start: span.start,
                               end: span.end)

    for path in timelines(stage)
    {
      settle(stage,
             path,
             track,
             span)
    }
  }

  /// Writes when a track plays into the timeline that has it. A track runs on the time of its timeline.
  private nonisolated static func settle(_ stage: UsdStage,
                                         _ path: String,
                                         _ track: Track,
                                         _ span: Akari.Time.Interval)
  {
    let prim = stage.GetPrimAtPath(Sdf.Path(path))
    guard let name = names(prim).first(where: { source(prim, $0) == track.path }) else { return }

    for (value, time) in [
      ("startTime", span.start),
      ("endTime", span.end),
      ("childStartTime", span.start),
      ("childEndTime", span.end),
    ]
    {
      set(prim,
          key(name, value),
          .timeCode,
          Gf.TimeCode(time))
    }

    let whole = timeline(stage, path)?.span ?? span
    Kraken.Posing.markSequence(prim,
                               start: whole.start,
                               end: whole.end)
  }

  private nonisolated static func write(_ prim: UsdPrim,
                                        _ strip: Strip)
  {
    let name = strip.id
    let time = strip.time
    _ = prim.AddAppliedSchema(Tf.Token(schema + ":" + name))
    let source = prim.CreateRelationship(Tf.Token(key(name, "source")), false)
    source.targets = [Sdf.Path(strip.source)]

    for (value, code) in [
      ("startTime", time.span.start),
      ("endTime", time.span.end),
      ("childStartTime", time.clipStart),
      ("childEndTime", time.clipEnd),
    ]
    {
      set(prim,
          key(name, value),
          .timeCode,
          Gf.TimeCode(code))
    }
    set(prim,
        key(name, "fadeInEndTime"),
        .timeCode,
        time.fadeInEnd.map { Gf.TimeCode($0) })
    set(prim,
        key(name, "fadeOutStartTime"),
        .timeCode,
        time.fadeOutStart.map { Gf.TimeCode($0) })

    set(prim,
        key(name, "track"),
        .int,
        Int32(time.track))
    set(prim,
        key(name, "loops"),
        .double,
        time.loops)
    set(prim,
        key(name, "loopOffset"),
        .double,
        time.loopOffset)
    set(prim,
        key(name, "carriesMotion"),
        .bool,
        time.carriesMotion)
    set(prim,
        key(name, "blendMode"),
        .token,
        Tf.Token(time.blend.rawValue))

    let knots = time.warp?.knots.map { Pixar.GfVec2d($0.input, $0.output) }
    set(prim,
        key(name, "warp"),
        .double2Array,
        knots.map
        { knots -> Vt.Vec2dArray in
          knots.withUnsafeBufferPointer { Overlay.vtArray($0.baseAddress, $0.count) }
        })
    if let warp = time.warp
    {
      set(prim,
          key(name, "warpInterpolation"),
          .token,
          Tf.Token(warp.isSmooth ? "smooth" : "linear"))
    }

    // Keys on the weight are left as they are.
    if !strip.isWeightKeyed
    {
      set(prim,
          key(name, "weight"),
          .double,
          strip.weight,
          variability: .varying)
    }
  }

  /// Writes a value that differs from the one that is there. Nil takes the value away.
  private nonisolated static func set<V: Usd.Value & Equatable>(_ prim: UsdPrim,
                                                                _ name: String,
                                                                _ type: Sdf.ValueTypeNameType,
                                                                _ value: V?,
                                                                variability: Sdf.Variability = .uniform)
  {
    let held = prim.attribute(named: name)
    guard let value
    else
    {
      guard let held, held.hasAuthoredValue else { return }

      _ = held.clear()
      // A weaker layer can still hold one.
      if held.hasAuthoredValue { held.Block() }
      return
    }

    guard held?.get(V.self) != value else { return }

    prim.createAttribute(name: name,
                         typeName: type,
                         custom: false,
                         variability: variability)?.set(value, at: .Default())
  }

  private nonisolated static func remove(_ prim: UsdPrim,
                                         _ name: String)
  {
    var prim = prim
    for value in values
    {
      _ = prim.RemoveProperty(Tf.Token(key(name, value)))
    }
    _ = prim.RemoveAppliedSchema(Tf.Token(schema + ":" + name))
  }
}
