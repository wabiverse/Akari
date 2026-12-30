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
import Testing
@testable import AkariCore

@Suite("Light meter")
struct LightMeterTests
{
  private typealias Meter = Akari.Color.LightMeter

  /// A frame with this many pixels at each brightness, given as powers of two.
  private func frame(_ pixels: [Float: UInt32]) -> [UInt32]
  {
    var counts = [UInt32](repeating: 0, count: Meter.levels)
    for (light, count) in pixels
    {
      let place = (light - Meter.darkest) / (Meter.brightest - Meter.darkest) * Float(Meter.levels - 1)
      counts[Int(place.rounded())] += count
    }
    return counts
  }

  @Test("an even frame averages to its own brightness")
  func evenFrame() throws
  {
    for light: Float in [-6, 0, 3]
    {
      let average = try #require(Meter.average(frame([light: 1000])))
      #expect(abs(average - light) < 0.05)
    }
  }

  @Test("a black frame has no brightness to go by")
  func blackFrame()
  {
    #expect(Meter.average(frame([:])) == nil)
  }

  @Test("a small lamp leaves the exposure alone")
  func smallLamp() throws
  {
    let average = try #require(Meter.average(frame([
      -3: 970,
      10: 30,
    ])))
    #expect(abs(average + 3) < 0.05)
  }

  @Test("the stops bring a frame to middle gray, by its strength and within its limits")
  func stops()
  {
    var settings = AutoExposureSettings()
    let gray = log2(Meter.middleGray)
    #expect(Meter.stops(for: gray, settings: settings) == 0)
    #expect(abs(Meter.stops(for: gray - 2, settings: settings) - 2) < 1e-4)

    settings.strength = 0.5
    #expect(abs(Meter.stops(for: gray - 2, settings: settings) - 1) < 1e-4)

    settings.strength = 1
    #expect(Meter.stops(for: gray - 9, settings: settings) == settings.maximum)
    #expect(Meter.stops(for: gray + 9, settings: settings) == settings.minimum)
  }

  @Test("the exposure takes the same time whatever the frame rate")
  func adaptation()
  {
    let once = Meter.adapt(0, toward: 4, over: 0.5, speed: 2)
    var often: Float = 0
    for _ in 0 ..< 50
    {
      often = Meter.adapt(often,
                          toward: 4,
                          over: 0.01,
                          speed: 2)
    }
    #expect(abs(once - often) < 1e-3)
    #expect(once > 0 && once < 4)
    #expect(Meter.adapt(1, toward: 4, over: 1, speed: 0) == 1)
  }
}
