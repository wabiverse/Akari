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
import protocol SwiftCrossUI.ObservableObject
import class SwiftCrossUI.Published

extension Kraken
{
  /// The timeline that the sequence editor shows, the strips picked on it, and every edit of them.
  ///
  /// An edit writes the strips it changed and mixes their tracks again, as one undo step.
  @MainActor
  final class SequenceSession: ObservableObject
  {
    /// A strip on the timeline, by its track and its name.
    struct Pick: Hashable
    {
      var track: String
      var strip: String
    }

    weak var layout: Layout?

    /// The path of every timeline of the scene.
    @Published private(set) var timelines: [String] = []

    @Published private(set) var timeline: Sequencing.Timeline?

    /// The clips each track can play, by the path of what it moves.
    private(set) var sources: [String: [Sequencing.Source]] = [:]

    /// The clips that any object can play.
    private(set) var media: [Sequencing.Source] = []

    @Published var picked: Set<Pick> = []
    {
      didSet { if picked != oldValue { serial += 1 } }
    }

    /// The strip picked last, which the properties show.
    @Published var active: Pick?

    /// Counts every change, so that the editor knows when to draw again.
    private(set) var serial = 0

    private var wanted: String?
    private var loading = false
    private var again = false

    var tracks: [Sequencing.Track]
    {
      timeline?.tracks ?? []
    }

    func track(_ path: String) -> Sequencing.Track?
    {
      tracks.first { $0.path == path }
    }

    func strip(_ pick: Pick?) -> Sequencing.Strip?
    {
      pick.flatMap { track($0.track)?[$0.strip] }
    }

    // MARK: reading

    /// Reads the timeline again from the scene.
    func reload()
    {
      guard let layout else { return }
      guard !loading
      else
      {
        again = true
        return
      }

      loading = true
      let wanted = wanted
      layout.onStage
      { [weak self] stage in
        let paths = Sequencing.timelines(stage)
        let shown = paths.first { $0 == wanted } ?? paths.first
        let timeline = shown.flatMap { Sequencing.timeline(stage, $0) }
        let targets = timeline?.tracks.map(\.target) ?? []
        let sources = Dictionary(uniqueKeysWithValues: Set(targets).map
        {
          ($0, Sequencing.sources(stage,
                                  for: $0))
        })
        let media = Sequencing.media(stage)
        DispatchQueue.main.async
        {
          self?.sources = sources
          self?.media = media
          self?.show(paths, timeline)
        }
      }
    }

    private func show(_ paths: [String],
                      _ timeline: Sequencing.Timeline?)
    {
      loading = false
      if timelines != paths { timelines = paths }
      if self.timeline != timeline
      {
        self.timeline = timeline
        serial += 1
      }

      let kept = picked.filter { strip($0) != nil }
      if kept != picked { picked = kept }
      if strip(active) == nil, active != nil { active = nil }

      if again
      {
        again = false
        reload()
      }
    }

    /// Shows another timeline of the scene.
    func open(_ path: String)
    {
      wanted = path
      reload()
    }

    // MARK: picking

    func pick(_ pick: Pick?,
              extend: Bool = false)
    {
      guard let pick
      else
      {
        if !extend
        {
          picked = []
          active = nil
        }
        return
      }

      if extend, picked.contains(pick)
      {
        picked.remove(pick)
        if active == pick { active = picked.first }
        return
      }

      picked = extend ? picked.union([pick]) : [pick]
      active = pick
    }

    // MARK: editing

    /// Runs an undoable edit of tracks on the stage, then shows what came of it.
    private func edit<T: Sendable>(_ title: String,
                                   _ work: @escaping @Sendable (UsdStage) throws -> T,
                                   then done: @escaping @MainActor @Sendable (Result<T, Error>) -> Void = { _ in })
    {
      guard let layout else { return }

      layout.checkpoint(title)
      layout.onStage
      { [weak self] stage in
        let made = Result { try Authoring.inDepartment(stage) { Result { try work(stage) } }.get() }
        DispatchQueue.main.async
        {
          if case let .failure(error) = made { self?.layout?.status = "\(error)" } else { self?.layout?.status = title }
          self?.changed()
          done(made)
        }
      }
    }

    /// Shows what an edit of the stage has changed.
    func changed()
    {
      guard let layout else { return }

      reload()
      layout.primsChanged()
      layout.inspector.load(layout.inspector.path)
      layout.keyframes.changed(reload: false)
      // A character that shows a picked clip is posed again from what the clip holds now.
      layout.clipPreview.show()
    }

    /// Writes tracks whose strips were changed, and mixes them again.
    func write(_ title: String,
               _ tracks: [Sequencing.Track],
               then done: @escaping @MainActor @Sendable () -> Void = {})
    {
      guard !tracks.isEmpty else { return }

      // The editor shows the change at once, before it is written.
      for track in tracks
      {
        if let i = timeline?.tracks.firstIndex(where: { $0.path == track.path }) { timeline?.tracks[i] = track }
      }
      serial += 1

      edit(title)
      {
        stage in tracks.forEach { Sequencing.apply(stage, $0) }
      } then: {
        _ in done()
      }
    }

    /// Changes the picked strips and writes the tracks they are on.
    func change(_ title: String,
                _ picks: Set<Pick>? = nil,
                _ body: (inout Sequencing.Strip) -> Void)
    {
      var changed: [Sequencing.Track] = []
      for (path, group) in Dictionary(grouping: picks ?? picked, by: \.track)
      {
        guard var track = track(path) else { continue }

        let before = track
        for pick in group
        {
          guard var strip = track[pick.strip] else { continue }

          body(&strip)
          track[pick.strip] = strip
        }
        if track != before { changed.append(track) }
      }
      write(title, changed)
    }

    /// Adds a strip that plays a clip on what `target` names. Without a clip an object plays the keys it has, which move
    /// into a clip of their own.
    func add(_ clip: String?,
             to target: String,
             at time: Double,
             layer: Int = 0,
             then done: @escaping @MainActor @Sendable (Result<Pick, Error>) -> Void = { _ in })
    {
      let shown = timeline?.path
      edit("Add Strip")
      { stage in
        try Sequencing.add(stage,
                           clip,
                           to: target,
                           on: shown,
                           at: time,
                           layer: layer)
      } then:
      { [weak self] made in
        if case let .success(pick) = made
        {
          self?.active = pick
          self?.picked = [pick]
        }
        done(made)
      }
    }

    func addTimeline()
    {
      edit("Add Timeline")
      {
        stage in Sequencing.makeTimeline(stage)
      } then:
      { [weak self] made in
        if case let .success(path?) = made { self?.open(path) }
      }
    }

    func remove()
    {
      let groups = Dictionary(grouping: picked, by: \.track)
      let changed = groups.compactMap
      { path, picks -> Sequencing.Track? in
        var track = track(path)
        for pick in picks
        {
          track?[pick.strip] = nil
        }
        return track
      }
      pick(nil)
      write("Delete Strips", changed)
    }

    func removeTrack(_ path: String)
    {
      guard let track = track(path) else { return }

      edit("Delete Track") { stage in Sequencing.removeTrack(stage, track) }
    }

    /// Cuts the picked strips in two at a time, or every strip under it when none is picked.
    func split(at time: Double)
    {
      var made: Set<Pick> = []
      let changed = tracks.compactMap
      { track -> Sequencing.Track? in
        var cut = track
        for strip in track.strips where picked.isEmpty
          || picked.contains(Pick(track: track.path, strip: strip.id))
        {
          guard let (first, second) = strip.time.split(at: time,
                                                       naming: cut.freshName(strip.clipName)) else { continue }

          var other = strip
          other.time = second
          cut[strip.id]?.time = first
          cut.strips.append(other)
          made.insert(Pick(track: track.path, strip: other.id))
        }
        return cut == track ? nil : cut
      }
      guard !changed.isEmpty
      else
      {
        layout?.status = "No strip to split here"
        return
      }

      write("Split Strips", changed)
      picked = made
      active = made.first
    }

    func setGap(_ gap: Akari.Time.Sequence.Gap,
                of path: String)
    {
      guard var track = track(path), track.gap != gap else { return }

      track.gap = gap
      write("Gaps Between Strips", [track])
    }
  }
}

// MARK: - Edits on the stage

extension Kraken.Sequencing
{
  /// Writes a track's strips and mixes them. The character is bound to the motion that this makes, once.
  nonisolated static func apply(_ stage: UsdStage,
                                _ track: Track)
  {
    write(stage, track)
    mix(stage, track)
    guard track.isCharacter,
          !track.strips.isEmpty,
          let character = character(stage, track.target),
          character.bound != track.path
    else { return }

    Kraken.Animation.keep(stage,
                          skeleton: character.skeleton,
                          clip: track.path)
  }

  /// Adds a strip as long as its clip, on the first layer that has room for it, or crossing over with the strip before it
  /// on the layer that is asked for.
  nonisolated static func add(_ stage: UsdStage,
                              _ clip: String?,
                              to target: String,
                              on shown: String?,
                              at time: Double,
                              layer: Int = 0) throws -> Kraken.SequenceSession.Pick
  {
    guard let timeline = shown ?? timelines(stage).first ?? makeTimeline(stage)
    else { throw Failure(description: "No timeline could be made here") }

    let target = character(stage, target)?.root ?? target
    let source: Source
    if let clip
    {
      let known = sources(stage, for: target).first { $0.path == clip || $0.name == clip }
      guard let found = known ?? Kraken.Sequencing.source(stage, clip)
      else { throw Failure(description: "\(name(of: target)) has no clip \(clip)") }

      source = found
    }
    else
    {
      source = try makeClip(stage,
                            from: target,
                            beside: timeline)
    }

    var track = try makeTrack(stage,
                              moving: target,
                              on: timeline)
    var strip = Akari.Time.Strip(name: track.freshName(source.name),
                                 span: Akari.Time.Interval(start: time,
                                                           end: time + source.end - source.start),
                                 clipStart: source.start,
                                 clipEnd: source.end)
    strip.track = track.crosses(strip.span, on: layer) ? layer : track.freeLayer(for: strip.span, from: layer)
    // A character goes on from where the strip before left it. An object's clip says where it is.
    strip.carriesMotion = track.isCharacter
    track.strips.append(Strip(time: strip, source: source.path))
    apply(stage, track)
    return Kraken.SequenceSession.Pick(track: track.path, strip: strip.name)
  }
}

extension Kraken.Sequencing.Track
{
  /// Returns whether a span only overlaps the end of one strip or the start of one on a layer, so that they crossfade.
  func crosses(_ span: Akari.Time.Interval,
               on layer: Int) -> Bool
  {
    let met = strips.filter { $0.time.track == layer && $0.time.span.intersection(span) != nil }.map(\.time.span)
    let before = met.filter { $0.start < span.start && $0.end < span.end }
    let after = met.filter { $0.start > span.start && $0.end > span.end }
    return before.count <= 1
      && after.count <= 1
      && before.count + after.count == met.count
  }
}
