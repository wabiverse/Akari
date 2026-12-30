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
import Testing

private typealias Time = Akari.Time

@Suite("Time topologies")
struct TimeTopologyTests
{
  private func knots(_ pairs: [(Double, Double)]) -> [Time.Knot]
  {
    pairs.map { Time.Knot(input: $0.0, output: $0.1) }
  }

  private func instant(_ time: Double) -> Time.Interval
  {
    Time.Interval(start: time,
                  end: time)
  }

  @Test("an interval includes its start and leaves out its end")
  func rightOpen()
  {
    let first = Time.Interval(start: 0, end: 5)
    let second = Time.Interval(start: 5, end: 10)

    #expect(first.contains(0))
    #expect(!first.contains(5))
    #expect(second.contains(5))
    #expect(first.intersection(second) == nil)
    #expect(instant(5).contains(5))
  }

  @Test("transforms combine and undo")
  func affines()
  {
    let a2b = Time.Affine(offset: 10, scale: 2)
    let b2c = Time.Affine(offset: -3, scale: 0.5)
    let a2c = b2c.applied(to: a2b)

    #expect(a2c.applied(to: 4) == b2c.applied(to: a2b.applied(to: 4)))
    #expect(a2b.inverse?.applied(to: 18) == 4)
    #expect(Time.Affine(offset: 2, scale: 0).inverse == nil)
  }

  @Test("an empty topology maps nothing")
  func empty()
  {
    #expect(Time.Topology().project(0) == .outside)
    #expect(Time.Topology().input == nil)
    #expect(Time.Topology().inputs(for: 0).isEmpty)
  }

  @Test("an identity keeps its bounds")
  func identity()
  {
    let id = Time.Topology.identity(over: Time.Interval(start: -5, end: 10))

    #expect(id.input == id.output)
    #expect(id.project(3) == .time(3))
    #expect(id.project(10) == .time(10))
    #expect(id.project(-6) == .outside)
    #expect(id.inputs(for: 3) == [instant(3)])
    #expect(id.inputs(for: 11).isEmpty)
  }

  @Test("a rewind gives two times for one output")
  func fold()
  {
    let fold = Time.Topology.linear(knots([
      (0, 0),
      (2, 4),
      (4, 0),
    ]))

    #expect(fold.project(1) == .time(2))
    #expect(fold.project(3) == .time(2))
    #expect(fold.project(5) == .outside)
    #expect(fold.inputs(for: 2) == [
      instant(1),
      instant(3),
    ])
    #expect(fold.inputs(for: 4) == [instant(2)])
    #expect(fold.inputs(for: 0) == [
      instant(0),
      instant(4),
    ])
    #expect(fold.inputs(for: 5).isEmpty)
  }

  @Test("a hold gives an interval for one output")
  func plateau()
  {
    let hold = Time.Topology.linear(knots([
      (0, 0),
      (2, 4),
      (4, 4),
      (6, 0),
    ]))

    #expect(hold.project(3) == .time(4))
    #expect(hold.speed(at: 3) == 0)
    #expect(hold.inputs(for: 4) == [Time.Interval(start: 2, end: 4)])
    #expect(hold.inputs(for: 2) == [
      instant(1),
      instant(5),
    ])
  }

  @Test("time between pieces is a gap")
  func gap()
  {
    let topology = Time.Topology([
      Time.Mapping(input: Time.Interval(start: 8, end: 10),
                   transform: .identity),
      Time.Mapping(input: Time.Interval(start: 0, end: 5),
                   transform: .identity),
    ])

    #expect(topology.project(6) == .gap)
    #expect(topology.project(5) == .gap)
    #expect(topology.project(11) == .outside)
    #expect(topology.joined(to: .identity()).project(6) == .gap)
  }

  @Test("joining keeps only the time that both maps cover")
  func joins()
  {
    let slow = Time.Topology.affine(Time.Affine(scale: 0.8),
                                    over: Time.Interval(start: 0, end: 10))
    let slower = Time.Topology.affine(Time.Affine(offset: 100, scale: 0.6),
                                      over: Time.Interval(start: 2, end: 4))
    let joined = slow.joined(to: slower)

    #expect(joined.input == Time.Interval(start: 2.5, end: 5))
    #expect(abs((joined.project(5).time ?? 0) - 102.4) < 1e-9)
    #expect(slow.joined(to: .identity(over: Time.Interval(start: 50, end: 60))).mappings.isEmpty)
  }

  @Test("joining a rewind and a hold matches doing one after the other")
  func joinsFolds() throws
  {
    let first = Time.Topology.linear(knots([
      (0, 0),
      (3, 6),
      (5, 6),
      (9, 1),
    ]))
    let second = Time.Topology.linear(knots([
      (0, 10),
      (2, 14),
      (5, 11),
      (7, 11.5),
    ]))
    let joined = first.joined(to: second)

    for time in stride(from: 0.0, through: 9, by: 0.05)
    {
      let middle = try #require(first.project(time).time)
      let expected = try #require(second.project(middle).time)
      let found = try #require(joined.project(time).time)

      #expect(abs(found - expected) < 1e-9)
    }
  }

  @Test("a smooth retime meets its knots and never overshoots")
  func smooth() throws
  {
    let points = knots([
      (0, 0),
      (0.4, 0.1),
      (0.6, 0.9),
      (1, 1),
    ])
    let curve = Time.Topology.smooth(points)

    for point in points
    {
      #expect(abs((curve.project(point.input).time ?? -1) - point.output) < 1e-9)
    }

    let times = try stride(from: 0.0, through: 1, by: 0.001).map
    { time in
      try #require(curve.project(time).time)
    }

    #expect(zip(times, times.dropFirst()).allSatisfy { $0 <= $1 })
    #expect(curve.mappings.count > 3)
  }

  @Test("film rates stay exact")
  func rates()
  {
    #expect(Time.Rate(closestTo: 23.976) == Time.Rate(24000, per: 1001))
    #expect(Time.Rate(closestTo: 29.97) == Time.Rate(30000, per: 1001))
    #expect(Time.Rate(closestTo: 24) == Time.Rate(24))
    #expect(Time.Rate(closestTo: 12.5).samplesPerSecond == 12.5)

    let film = Time.Rate(24000, per: 1001)

    for index in [-7, 0, 1, 863, 1_000_003]
    {
      #expect(film.index(at: film.time(of: index)) == index)
    }

    #expect(Time.Rate(24).index(at: 0.99) == 23)
  }
}
