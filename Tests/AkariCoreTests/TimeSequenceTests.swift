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

@Suite("Clip sequences")
struct TimeSequenceTests
{
  private func strip(_ name: String,
                     _ start: Double,
                     _ end: Double,
                     track: Int = 0,
                     clip: (Double, Double) = (0, 10)) -> Time.Strip
  {
    Time.Strip(name: name,
               track: track,
               span: Time.Interval(start: start, end: end),
               clipStart: clip.0,
               clipEnd: clip.1)
  }

  private func isNear(_ a: Double?,
                      _ b: Double) -> Bool
  {
    a.map { abs($0 - b) < 1e-9 } ?? false
  }

  @Test("a strip plays its clip from where it was put")
  func plays()
  {
    let sequence = Time.Sequence(strips: [strip("walk",
                                                20,
                                                40,
                                                clip: (100, 110))])

    #expect(sequence.layers(at: 30) == [Time.Sequence.Layer(strip: 0, time: 105)])
    #expect(sequence.layers(at: 40) == [Time.Sequence.Layer(strip: 0, time: 110)])
  }

  @Test("a backward strip starts at the end of its clip")
  func reverses()
  {
    let topology = strip("walk",
                         0,
                         10,
                         clip: (10, 0)).sequenceToClip

    #expect(isNear(topology.project(2).time, 8))
    #expect(topology.speed(at: 2) == -1)
  }

  @Test("loops start over and count up")
  func loops()
  {
    var walk = strip("walk", 0, 25)
    walk.loops = 2.5
    let sequence = Time.Sequence(strips: [walk])

    #expect(isNear(sequence.layers(at: 9.5)[0].time, 9.5))
    #expect(isNear(sequence.layers(at: 10)[0].time, 0))
    #expect(sequence.layers(at: 10)[0].loop == 1)
    #expect(isNear(sequence.layers(at: 25)[0].time, 5))
    #expect(sequence.layers(at: 25)[0].loop == 2)
    #expect(sequence.cuts == [10, 20])
  }

  @Test("an overlap on a track becomes a crossfade")
  func crossfades() throws
  {
    let sequence = Time.Sequence(strips: [
      strip("run", 8, 18),
      strip("walk", 0, 10),
    ])

    let transition = try #require(sequence.transitions.first)
    #expect(transition.from == "walk")
    #expect(transition.to == "run")
    #expect(transition.interval == Time.Interval(start: 8, end: 10))

    let middle = sequence.layers(at: 9)
    #expect(middle.map(\.strip) == [0, 1])
    #expect(isNear(middle.first?.time, 9))
    #expect(isNear(middle.last?.time, 1))
    #expect(middle.map(\.weight) == [1, 0.5])

    #expect(sequence.layers(at: 10).map(\.strip) == [1])
    #expect(!sequence.cuts.contains(8))
    #expect(!sequence.cuts.contains(10))
  }

  @Test("strips that meet cut from one to the next")
  func cuts()
  {
    let sequence = Time.Sequence(strips: [
      strip("walk", 0, 10),
      strip("run",
            10,
            20,
            clip: (50, 60)),
    ])

    #expect(sequence.transitions.isEmpty)
    #expect(sequence.layers(at: 10).map(\.strip) == [1])
    #expect(sequence.cuts.contains(10))
  }

  @Test("a gap holds the last pose or goes back to rest")
  func gaps()
  {
    let strips = [
      strip("walk", 5, 10),
      strip("run", 20, 30),
    ]

    let held = Time.Sequence(strips: strips)
    #expect(held.layers(at: 15) == [Time.Sequence.Layer(strip: 0, time: 10)])
    #expect(held.layers(at: 0) == [Time.Sequence.Layer(strip: 0, time: 0)])

    let rested = Time.Sequence(strips: strips,
                               gap: .rest)
    #expect(rested.layers(at: 15) == [Time.Sequence.Layer()])
  }

  @Test("a higher track lies over a lower one")
  func tracks()
  {
    var wave = strip("wave",
                     2,
                     8,
                     track: 1)
    let covered = Time.Sequence(strips: [
      wave,
      strip("walk", 0, 10),
    ])
    #expect(covered.layers(at: 5).map(\.strip) == [1])
    #expect(covered.layers(at: 5) { $0.name == "wave" ? 0.25 : 1 }.map(\.weight) == [1, 0.25])

    wave.blend = .add
    let added = Time.Sequence(strips: [
      wave,
      strip("walk", 0, 10),
    ])
    #expect(added.layers(at: 5).map(\.strip) == [0, 1])
  }

  @Test("fades reach full weight where they were told to")
  func fades()
  {
    var wave = strip("wave",
                     0,
                     10,
                     track: 1)
    wave.fadeInEnd = 4
    wave.fadeOutStart = 6
    let sequence = Time.Sequence(strips: [
      wave,
      strip("walk", 0, 10),
    ])

    #expect(sequence.layers(at: 2).map(\.weight) == [1, 0.5])
    #expect(sequence.layers(at: 5).map(\.strip) == [1])
    #expect(sequence.layers(at: 8).map(\.weight) == [1, 0.5])
  }

  @Test("a warp bends time without moving the ends of a strip")
  func warps()
  {
    var walk = strip("walk", 0, 100)
    walk.loops = 2
    walk.warp = Time.Strip.Warp(knots: [
      Time.Knot(input: 0, output: 0),
      Time.Knot(input: 0.5, output: 0.75),
      Time.Knot(input: 0.6, output: 0.75),
      Time.Knot(input: 1, output: 1),
    ],
    isSmooth: false)
    let topology = walk.sequenceToClip

    #expect(isNear(topology.project(0).time, 0))
    #expect(isNear(topology.project(55).time, 5))
    #expect(topology.speed(at: 55) == 0)
    #expect(isNear(topology.project(100).time, 10))
    #expect(topology.inputs(for: 5).count == 2)
  }

  @Test("a warp that ends on a hold keeps the last pose")
  func holds()
  {
    var walk = strip("walk", 0, 10)
    walk.warp = Time.Strip.Warp(knots: [
      Time.Knot(input: 0, output: 0),
      Time.Knot(input: 0.5, output: 1),
      Time.Knot(input: 1, output: 1),
    ],
    isSmooth: false)
    let sequence = Time.Sequence(strips: [walk])

    #expect(isNear(sequence.layers(at: 7)[0].time, 10))
    #expect(sequence.layers(at: 7)[0].loop == 0)
  }

  /// Checks that two strips show the same clip time all through a span.
  private func expectSame(_ a: Time.Strip,
                          _ b: Time.Strip,
                          from start: Double,
                          to end: Double)
  {
    for time in stride(from: start,
                       to: end,
                       by: 0.37)
    {
      let first = a.sequenceToClip.project(time).time ?? .nan
      let second = b.sequenceToClip.project(time).time ?? .infinity
      #expect(abs(first - second) < 1e-3)
    }
  }

  @Test("trimming keeps the poses where they were")
  func trims()
  {
    var walk = strip("walk",
                     10,
                     30,
                     clip: (0, 10))
    walk.loops = 2
    let shorter = walk.trimmed(to: Time.Interval(start: 13, end: 27))

    #expect(shorter.span == Time.Interval(start: 13, end: 27))
    expectSame(walk,
               shorter,
               from: 13,
               to: 27)

    let longer = walk.trimmed(to: Time.Interval(start: 5, end: 40))
    #expect(isNear(longer.loops, 3.5))
    #expect(isNear(longer.sequenceToClip.project(5).time, 5))
    expectSame(longer,
               walk,
               from: 10,
               to: 30)
  }

  @Test("a split plays on as if nothing was cut")
  func splits() throws
  {
    var walk = strip("walk", 0, 30)
    walk.loops = 1.5
    walk.warp = Time.Strip.Warp(knots: [
      Time.Knot(input: 0, output: 0),
      Time.Knot(input: 0.3, output: 0.6),
      Time.Knot(input: 1, output: 1),
    ],
    isSmooth: false)

    let (first, second) = try #require(walk.split(at: 12, naming: "walk_2"))
    #expect(first.span.end == second.span.start)
    expectSame(walk,
               first,
               from: 0,
               to: 12)
    expectSame(walk,
               second,
               from: 12,
               to: 30)
    #expect(walk.split(at: 0.5, naming: "x") == nil)
  }

  @Test("stretching changes the speed and nothing else")
  func stretches()
  {
    var walk = strip("walk", 10, 20)
    walk.fadeInEnd = 12
    let slow = walk.stretched(to: Time.Interval(start: 0, end: 40))

    #expect(isNear(slow.speed, 0.25))
    #expect(isNear(slow.fadeInEnd, 8))
    #expect(isNear(slow.sequenceToClip.project(20).time, 5))
    #expect(isNear(walk.moved(by: 5).fadeInEnd, 17))
  }

  @Test("turning a strip around plays the same poses in the other order")
  func turnsAround()
  {
    var walk = strip("walk", 0, 25)
    walk.loops = 2.5
    let back = walk.reversed()

    for time in stride(from: 0.2, to: 25, by: 0.7)
    {
      let forward = walk.sequenceToClip.project(25 - time).time
      #expect(isNear(back.sequenceToClip.project(time).time, forward ?? .nan))
    }
  }
}
