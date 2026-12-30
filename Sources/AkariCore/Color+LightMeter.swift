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

public extension Akari.Color
{
  /// Reads how bright a frame is from a count of its pixels by brightness, and says how to expose it.
  enum LightMeter
  {
    /// The brightness levels that pixels are counted in, spread evenly over the stops between `darkest` and `brightest`.
    public static let levels = 256
    /// The darkest light that is counted, as a power of two. Anything below it is black and says nothing about the light.
    public static let darkest: Float = -12
    public static let brightest: Float = 12
    /// The light that an evenly exposed frame averages to.
    public static let middleGray: Float = 0.18

    /// The shares of the pixels that are left out at either end, so a small lamp or a dark corner doesn't set the
    /// exposure of the whole frame.
    static let darkShare = 0.1
    static let brightShare = 0.05

    /// Returns the average brightness as a power of two, or nil for a frame that is all black.
    public static func average(_ counts: some Collection<UInt32>) -> Float?
    {
      let total = counts.reduce(0.0) { $0 + Double($1) }
      guard total > 0 else { return nil }

      let first = total * darkShare
      let last = total * (1 - brightShare)
      var passed = 0.0
      var sum = 0.0
      for (level, count) in counts.enumerated()
      {
        let kept = min(passed + Double(count), last) - max(passed, first)
        if kept > 0 { sum += kept * Double(level) }
        passed += Double(count)
      }

      let level = Float(sum / (last - first))
      return darkest + level / Float(levels - 1) * (brightest - darkest)
    }

    /// Returns the stops that bring a frame of this average brightness toward middle gray.
    public static func stops(for average: Float,
                             settings: AutoExposureSettings) -> Float
    {
      let wanted = (log2(middleGray) - average) * settings.strength
      return min(max(wanted, min(settings.minimum, settings.maximum)), settings.maximum)
    }

    /// Moves the exposure toward where it is going, by as much as the time that passed allows.
    public static func adapt(_ stops: Float,
                             toward target: Float,
                             over seconds: Float,
                             speed: Float) -> Float
    {
      stops + (target - stops) * (1 - exp(-max(speed, 0) * max(seconds, 0)))
    }
  }
}
