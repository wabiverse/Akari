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

public extension Akari.Time
{
  /// Strips on tracks, worked out into which clip poses to mix at any moment.
  struct Sequence: Sendable
  {
    /// What shows where no strip plays.
    public enum Gap: String, CaseIterable, Sendable
    {
      /// The last pose stays.
      case hold

      /// The character goes back to its rest pose.
      case rest
    }

    /// One pose to mix over the poses before it.
    public struct Layer: Equatable, Sendable
    {
      /// The place of the strip in the sequence, or nil for the rest pose.
      public var strip: Int?

      /// The clip time to read the pose at.
      public var time = 0.0

      /// The loop that the time is in, counted from 0.
      public var loop = 0

      public var weight = 1.0
      public var blend = Strip.Blend.over

      public init(strip: Int? = nil,
                  time: Double = 0,
                  loop: Int = 0,
                  blend: Strip.Blend = .over)
      {
        self.strip = strip
        self.time = time
        self.loop = loop
        self.blend = blend
      }
    }

    /// The time where one strip of a track fades into the next.
    public struct Transition: Equatable, Sendable
    {
      public let from: String
      public let to: String
      public let track: Int
      public let interval: Interval
    }

    /// The strips from the lowest track to the highest, and by start on each track.
    public let strips: [Strip]

    /// The crossfades that overlapping strips make.
    public let transitions: [Transition]

    public let gap: Gap

    private let toLoops: [Topology]
    private let toClip: [Topology]

    public init(strips: [Strip],
                gap: Gap = .hold)
    {
      let ordered = strips.sorted
      { a, b in
        (a.track, a.span.start, a.name) < (b.track, b.span.start, b.name)
      }

      self.strips = ordered
      self.gap = gap
      transitions = Self.transitions(between: ordered)
      toLoops = ordered.map(\.sequenceToLoops)
      toClip = ordered.map(\.loopsToClip)
    }

    /// The time from the first strip to the last.
    public var span: Interval?
    {
      strips.dropFirst().reduce(strips.first?.span) { $0?.union($1.span) }
    }

    /// Returns the poses to mix at a time, from the lowest to the highest.
    public func layers(at time: Double,
                       weight: (Strip) -> Double = { _ in 1 }) -> [Layer]
    {
      var layers = [base(at: time)]

      for i in strips.indices where isPlaying(i, at: time)
      {
        let share = min(max(weight(strips[i]), 0), 1) * fade(of: strips[i], at: time)

        guard share > 0, var layer = layer(i, at: time)
        else { continue }

        layer.weight = share

        // a strip at full weight hides everything below it
        if strips[i].blend == .over, share >= 1
        {
          layers = [layer]
        }
        else
        {
          layers.append(layer)
        }
      }

      return layers
    }

    /// Returns a fraction that leaves 0 and arrives at 1 without a kink, which is how every fade runs.
    public static func ease(_ t: Double) -> Double
    {
      let t = min(max(t, 0), 1)
      return t * t * (3 - 2 * t)
    }

    /// The times where the motion can jump or change speed.
    public var edges: [Double]
    {
      let times = strips.indices.flatMap
      { i in
        toLoops[i].joined(to: toClip[i]).edges
          + [
            strips[i].span.start,
            strips[i].span.end,
          ]
          + [
            strips[i].fadeInEnd,
            strips[i].fadeOutStart,
          ].compactMap(\.self)
      }

      return Set(times).sorted()
    }

    /// The times where one pose cuts straight to another.
    public var cuts: [Double]
    {
      edges.filter
      { time in
        let before = Self.visible(layers(at: time - 1e-6))
        let after = Self.visible(layers(at: time))

        return before.count != after.count || !zip(before, after).allSatisfy(Self.isContinuous)
      }
    }

    /// Returns the layers that show, with the share of the pose that each one makes up.
    private static func visible(_ layers: [Layer]) -> [Layer]
    {
      var uncovered = 1.0
      var shown: [Layer] = []

      for var layer in layers.reversed()
      {
        let share = layer.weight * uncovered

        if layer.blend == .over
        {
          uncovered -= share
        }

        if share > 1e-3
        {
          layer.weight = share
          shown.append(layer)
        }
      }

      return shown
    }

    private static func isContinuous(_ a: Layer,
                                     _ b: Layer) -> Bool
    {
      a.strip == b.strip
        && abs(a.time - b.time) < 1e-3
        && abs(a.weight - b.weight) < 1e-3
    }
  }
}

// MARK: - Working out layers

private extension Akari.Time.Sequence
{
  /// Returns whether a strip plays. a strip that ends the sequence still plays on its last moment.
  func isPlaying(_ index: Int,
                 at time: Double) -> Bool
  {
    let own = strips[index].span
    return own.contains(time) || (time == own.end && time == span?.end)
  }

  func layer(_ index: Int,
             at time: Double) -> Layer?
  {
    guard let loops = toLoops[index].project(time).time,
          let bounds = toClip[index].input,
          let clipTime = toClip[index].project(bounds.clamped(loops)).time
    else { return nil }

    return Layer(strip: index,
                 time: clipTime,
                 loop: strips[index].loop(at: loops),
                 blend: strips[index].blend)
  }

  /// Returns the pose that shows where nothing plays.
  func base(at time: Double) -> Layer
  {
    guard gap == .hold
    else { return Layer() }

    let solid = strips.indices.filter { strips[$0].blend == .over }

    let ended = solid.filter { strips[$0].span.end <= time }
      .max { strips[$0].span.end < strips[$1].span.end }

    if let ended
    {
      return layer(ended, at: strips[ended].span.end) ?? Layer()
    }

    let first = solid.min { strips[$0].span.start < strips[$1].span.start }

    return first.flatMap { layer($0, at: strips[$0].span.start) } ?? Layer()
  }

  func fade(of strip: Akari.Time.Strip,
            at time: Double) -> Double
  {
    let crossfade = transitions.first { $0.to == strip.name }?.interval.end
    var share = 1.0

    if let end = strip.fadeInEnd ?? crossfade, end > strip.span.start
    {
      share *= Self.ease((time - strip.span.start) / (end - strip.span.start))
    }

    if let start = strip.fadeOutStart, start < strip.span.end
    {
      share *= Self.ease((strip.span.end - time) / (strip.span.end - start))
    }

    return share
  }

  static func transitions(between strips: [Akari.Time.Strip]) -> [Transition]
  {
    zip(strips, strips.dropFirst()).compactMap
    { from, to in
      guard from.track == to.track,
            from.blend == .over,
            to.blend == .over,
            to.fadeInEnd == nil,
            from.span.start < to.span.start,
            to.span.start < from.span.end,
            from.span.end <= to.span.end
      else { return nil }

      return Transition(from: from.name,
                        to: to.name,
                        track: from.track,
                        interval: Akari.Time.Interval(start: to.span.start,
                                                      end: from.span.end))
    }
  }
}
