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
  /// How many discrete samples a second of continuous time holds, as an exact fraction.
  struct Rate: Hashable, Sendable
  {
    public let numerator: Int
    public let denominator: Int

    public init(_ numerator: Int,
                per denominator: Int = 1)
    {
      self.numerator = max(numerator, 1)
      self.denominator = max(denominator, 1)
    }

    /// Creates the rate that a decimal stands for, so 23.976 becomes 24000 over 1001.
    public init(closestTo samplesPerSecond: Double)
    {
      let whole = samplesPerSecond.rounded()

      if abs(samplesPerSecond - whole) < 1e-6
      {
        self.init(Int(whole))
      }
      else if abs(samplesPerSecond - samplesPerSecond.rounded(.up) * 1000 / 1001) < 5e-3
      {
        self.init(Int(samplesPerSecond.rounded(.up)) * 1000,
                  per: 1001)
      }
      else
      {
        self.init(Int((samplesPerSecond * 1000).rounded()),
                  per: 1000)
      }
    }

    public var samplesPerSecond: Double
    {
      Double(numerator) / Double(denominator)
    }

    /// Returns the time in seconds where a sample starts.
    public func time(of index: Int) -> Double
    {
      Double(index * denominator) / Double(numerator)
    }

    /// Returns the sample that is showing at a time in seconds.
    public func index(at time: Double) -> Int
    {
      let place = time * samplesPerSecond
      let nearest = place.rounded()

      return Int(isSame(place, nearest) ? nearest : place.rounded(.down))
    }

    /// Returns the seconds that a sample shows for.
    public func interval(of index: Int) -> Interval
    {
      Interval(start: time(of: index),
               end: time(of: index + 1))
    }
  }
}
