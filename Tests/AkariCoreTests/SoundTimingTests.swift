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

@Suite("Sound timing")
struct SoundTimingTests
{
  private let stage = 0.0 ... 100.0

  /// Returns what plays at a time of a ten second sound in a stage that runs 10 time codes a second.
  private func cue(_ mode: Akari.SoundTiming.Mode,
                   at time: Double,
                   start: Double = 20,
                   end: Double = 50,
                   offset: Double = 0,
                   seconds: Double = 10) -> Akari.SoundTiming.Cue?
  {
    var timing = Akari.SoundTiming()
    timing.mode = mode
    timing.start = start
    timing.end = end
    timing.mediaOffset = offset
    return timing.cue(at: time,
                      in: stage,
                      timeCodesPerSecond: 10,
                      seconds: seconds)
  }

  @Test("a sound waits for its start")
  func waits() throws
  {
    let cue = try #require(cue(.onceFromStart, at: 5))
    #expect(cue.wait == 1.5)
    #expect(cue.place == 0)
    #expect(cue.length == nil)
  }

  @Test("playing from the middle lands where the sound would be by then")
  func seeks() throws
  {
    let cue = try #require(cue(.onceFromStart, at: 45, offset: 2))
    #expect(cue.wait == 0)
    #expect(cue.place == 4.5)
  }

  @Test("a sound that has ended stays quiet")
  func ends()
  {
    #expect(cue(.onceFromStart, at: 20, start: 0, seconds: 2) == nil)
    #expect(cue(.onceFromStartToEnd, at: 50) == nil)
    #expect(cue(.loopFromStartToEnd, at: 50) == nil)
  }

  @Test("an end time cuts the sound off")
  func cuts() throws
  {
    #expect(try #require(cue(.onceFromStartToEnd, at: 30)).length == 2)
    #expect(try #require(cue(.onceFromStartToEnd, at: 5)).length == 3)
  }

  @Test("times the wrong way round are swapped")
  func swaps() throws
  {
    let cue = try #require(cue(.onceFromStartToEnd,
                               at: 30,
                               start: 50,
                               end: 20))
    #expect(cue.place == 1)
    #expect(cue.length == 2)
  }

  @Test("a loop only skips its media offset the first time round")
  func loops() throws
  {
    #expect(try #require(cue(.loopFromStart, at: 20, offset: 4)).place == 4)
    #expect(try #require(cue(.loopFromStart, at: 85, offset: 4)).place == 0.5)
    #expect(try #require(cue(.loopFromStart, at: 95, offset: 4, seconds: 5)).place == 1.5)
  }

  @Test("a loop from the stage starts with the stage and not with its own start")
  func loopsFromStage() throws
  {
    let cue = try #require(cue(.loopFromStage, at: 5))
    #expect(cue.wait == 0)
    #expect(cue.place == 0.5)
  }

  @Test("loudness halves with every doubling past the reach")
  func fallsOff()
  {
    #expect(Akari.SoundFalloff.gain(at: 0, reach: 2) == 1)
    #expect(Akari.SoundFalloff.gain(at: 2, reach: 2) == 1)
    #expect(Akari.SoundFalloff.gain(at: 4, reach: 2) == 0.5)
    #expect(Akari.SoundFalloff.gain(at: 16, reach: 2) == 0.125)
  }
}
