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
  /// One straight piece of a topology.
  struct Mapping: Equatable, Sendable
  {
    /// The input time that the piece covers.
    public var input: Interval

    /// The transform from the input space to the output space.
    public var transform: Affine

    public init(input: Interval,
                transform: Affine)
    {
      self.input = input
      self.transform = transform
    }

    public var output: Interval
    {
      transform.applied(to: input)
    }
  }

  /// What a time of the input space lands on.
  enum Projection: Equatable, Sendable
  {
    case time(Double)

    /// The time is inside the topology where nothing is mapped.
    case gap

    /// The time is before or after everything.
    case outside

    public var time: Double?
    {
      if case let .time(time) = self
      {
        return time
      }

      return nil
    }
  }

  /// A map between two spaces of time, made of straight pieces that never overlap.
  struct Topology: Equatable, Sendable
  {
    /// The pieces in input order. input time between them is a gap.
    public let mappings: [Mapping]

    /// Creates a topology from pieces that do not overlap, in any order.
    public init(_ mappings: [Mapping] = [])
    {
      var met: [Mapping] = []

      for var mapping in mappings.sorted(by: { $0.input.start < $1.input.start })
      {
        // rounding in a join leaves hairline gaps between pieces that meet
        if let last = met.last, isSame(last.input.end, mapping.input.start)
        {
          mapping.input.start = last.input.end
        }

        met.append(mapping)
      }

      self.mappings = met
    }

    /// Creates a topology that leaves the time inside `interval` as it is.
    public static func identity(over interval: Interval = .always) -> Topology
    {
      affine(.identity,
             over: interval)
    }

    public static func affine(_ transform: Affine,
                              over interval: Interval) -> Topology
    {
      Topology([Mapping(input: interval,
                        transform: transform)])
    }
  }
}

// MARK: - Curves

public extension Akari.Time
{
  /// A point of a retime, which puts an input time on an output time.
  struct Knot: Equatable, Sendable
  {
    public var input: Double
    public var output: Double

    public init(input: Double,
                output: Double)
    {
      self.input = input
      self.output = output
    }
  }
}

public extension Akari.Time.Topology
{
  /// Creates a topology that runs straight from knot to knot. knots out of order are dropped.
  static func linear(_ knots: [Akari.Time.Knot]) -> Self
  {
    let rising = ordered(knots)

    return Self(zip(rising, rising.dropFirst()).map(piece))
  }

  /// Creates a topology that runs smoothly through the knots and never overshoots them.
  static func smooth(_ knots: [Akari.Time.Knot],
                     error: Double = 1e-4) -> Self
  {
    let rising = ordered(knots)
    let slopes = slopes(through: rising)
    var pieces: [Akari.Time.Mapping] = []

    for i in rising.indices.dropLast()
    {
      let span = Span(from: rising[i],
                      to: rising[i + 1],
                      leaving: slopes[i],
                      arriving: slopes[i + 1])

      subdivide(span,
                from: 0,
                to: 1,
                error: error,
                depth: 0,
                into: &pieces)
    }

    return Self(pieces)
  }

  private static func ordered(_ knots: [Akari.Time.Knot]) -> [Akari.Time.Knot]
  {
    knots.reduce(into: [])
    { kept, knot in
      guard knot.input.isFinite, knot.output.isFinite
      else { return }

      if kept.last.map({ knot.input > $0.input }) ?? true
      {
        kept.append(knot)
      }
    }
  }

  private static func piece(from a: Akari.Time.Knot,
                            to b: Akari.Time.Knot) -> Akari.Time.Mapping
  {
    let input = Akari.Time.Interval(start: a.input,
                                    end: b.input)

    return Akari.Time.Mapping(input: input,
                              transform: Akari.Time.Affine(from: input,
                                                           toStart: a.output,
                                                           end: b.output))
  }

  /// Returns a slope for each knot that keeps the curve inside its knots.
  private static func slopes(through knots: [Akari.Time.Knot]) -> [Double]
  {
    let chords = zip(knots, knots.dropFirst()).map
    { a, b in
      (b.output - a.output) / (b.input - a.input)
    }

    guard let first = chords.first, let last = chords.last
    else { return knots.map { _ in 0 } }

    let inner = zip(chords, chords.dropFirst()).map
    { before, after in
      before * after <= 0 ? 0 : 2 * before * after / (before + after)
    }

    return [first] + inner + [last]
  }

  /// One curved stretch between two knots.
  private struct Span
  {
    let from: Akari.Time.Knot
    let to: Akari.Time.Knot
    let leaving: Double
    let arriving: Double

    /// Returns the point a fraction of the way through the input.
    func point(at t: Double) -> Akari.Time.Knot
    {
      let width = to.input - from.input
      let s = 1 - t
      let start = (1 + 2 * t) * s * s * from.output + t * s * s * width * leaving
      let end = t * t * (3 - 2 * t) * to.output - t * t * s * width * arriving

      return Akari.Time.Knot(input: from.input + t * width,
                             output: start + end)
    }
  }

  /// Splits a span into straight pieces until they lie within `error` of the curve.
  private static func subdivide(_ span: Span,
                                from a: Double,
                                to b: Double,
                                error: Double,
                                depth: Int,
                                into pieces: inout [Akari.Time.Mapping])
  {
    let start = span.point(at: a)
    let end = span.point(at: b)

    let strays = [0.25, 0.5, 0.75].contains
    { t in
      let straight = start.output + (end.output - start.output) * t
      return abs(span.point(at: a + (b - a) * t).output - straight) > error
    }

    guard strays, depth < 10
    else
    {
      pieces.append(piece(from: start,
                          to: end))
      return
    }

    let middle = (a + b) / 2

    subdivide(span,
              from: a,
              to: middle,
              error: error,
              depth: depth + 1,
              into: &pieces)

    subdivide(span,
              from: middle,
              to: b,
              error: error,
              depth: depth + 1,
              into: &pieces)
  }
}

// MARK: - Projection

public extension Akari.Time.Topology
{
  /// The input time from the first piece to the last.
  var input: Akari.Time.Interval?
  {
    guard let first = mappings.first, let last = mappings.last
    else { return nil }

    return Akari.Time.Interval(start: first.input.start,
                               end: last.input.end)
  }

  /// The output time that the pieces reach.
  var output: Akari.Time.Interval?
  {
    guard let first = mappings.first
    else { return nil }

    return mappings.dropFirst().reduce(first.output) { $0.union($1.output) }
  }

  /// The input times where one piece ends or another starts.
  var edges: [Double]
  {
    mappings.reduce(into: [])
    { edges, mapping in
      if edges.last != mapping.input.start
      {
        edges.append(mapping.input.start)
      }

      edges.append(mapping.input.end)
    }
  }

  /// Returns what an input time lands on. the very end counts as part of the last piece.
  func project(_ time: Double) -> Akari.Time.Projection
  {
    guard let bounds = input, time >= bounds.start, time <= bounds.end
    else { return .outside }

    guard let mapping = mapping(at: time)
    else { return .gap }

    return .time(mapping.transform.applied(to: time))
  }

  /// Returns how fast the output runs at an input time, where 1 is the natural speed.
  func speed(at time: Double) -> Double?
  {
    mapping(at: time)?.transform.scale
  }

  /// Returns every input time that lands on an output time. a hold gives a whole interval.
  func inputs(for time: Double) -> [Akari.Time.Interval]
  {
    mappings.reduce(into: [])
    { found, mapping in
      guard let input = Self.input(for: time, in: mapping)
      else { return }

      if let last = found.last, input.start <= last.end || Akari.Time.isSame(input.start, last.end)
      {
        found[found.count - 1] = last.union(input)
      }
      else
      {
        found.append(input)
      }
    }
  }

  /// Returns this map from a to b followed by a map from b to c, wherever they meet.
  func joined(to next: Akari.Time.Topology) -> Akari.Time.Topology
  {
    Akari.Time.Topology(mappings.flatMap
    { first in
      first.transform.scale == 0
        ? Self.hold(first, through: next)
        : next.mappings.compactMap { Self.join(first, $0) }
    })
  }

  private func mapping(at time: Double) -> Akari.Time.Mapping?
  {
    var low = 0
    var high = mappings.count

    while low < high
    {
      let middle = (low + high) / 2

      if mappings[middle].input.start <= time
      {
        low = middle + 1
      }
      else
      {
        high = middle
      }
    }

    guard low > 0
    else { return nil }

    let found = mappings[low - 1]
    let isLast = low == mappings.count

    return found.input.contains(time) || (isLast && time == found.input.end) ? found : nil
  }

  private static func input(for time: Double,
                            in mapping: Akari.Time.Mapping) -> Akari.Time.Interval?
  {
    guard let inverse = mapping.transform.inverse
    else { return Akari.Time.isSame(mapping.transform.offset, time) ? mapping.input : nil }

    let input = inverse.applied(to: time)
    let nearest = mapping.input.clamped(input)

    guard Akari.Time.isSame(input, nearest)
    else { return nil }

    return Akari.Time.Interval(start: nearest,
                               end: nearest)
  }

  private static func hold(_ first: Akari.Time.Mapping,
                           through next: Akari.Time.Topology) -> [Akari.Time.Mapping]
  {
    guard let time = next.project(first.transform.offset).time
    else { return [] }

    return [Akari.Time.Mapping(input: first.input,
                               transform: Akari.Time.Affine(offset: time,
                                                            scale: 0))]
  }

  private static func join(_ first: Akari.Time.Mapping,
                           _ second: Akari.Time.Mapping) -> Akari.Time.Mapping?
  {
    guard let inverse = first.transform.inverse,
          let input = first.input.intersection(inverse.applied(to: second.input)),
          !Akari.Time.isSame(input.start, input.end)
    else { return nil }

    return Akari.Time.Mapping(input: input,
                              transform: second.transform.applied(to: first.transform))
  }
}
