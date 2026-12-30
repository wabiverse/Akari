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
  /// A stretch of time that includes its start and leaves out its end.
  struct Interval: Equatable, Sendable
  {
    public var start: Double
    public var end: Double

    public init(start: Double,
                end: Double)
    {
      self.start = start
      self.end = end
    }

    /// Creates the interval between two times given in any order.
    public init(between a: Double,
                and b: Double)
    {
      start = min(a, b)
      end = max(a, b)
    }

    /// All of time.
    public static let always = Interval(start: -.infinity,
                                        end: .infinity)

    public var duration: Double
    {
      end - start
    }

    public var isInstant: Bool
    {
      start == end
    }

    public var isFinite: Bool
    {
      start.isFinite && end.isFinite
    }

    /// Returns whether a time is inside. an instant contains its own time.
    public func contains(_ time: Double) -> Bool
    {
      if isInstant
      {
        return time == start
      }

      return time >= start && time < end
    }

    /// Returns the time that both intervals share.
    public func intersection(_ other: Interval) -> Interval?
    {
      let shared = Interval(start: max(start, other.start),
                            end: min(end, other.end))

      if shared.start < shared.end
      {
        return shared
      }

      if isInstant, other.contains(start)
      {
        return self
      }

      return other.isInstant && contains(other.start) ? other : nil
    }

    /// Returns the shortest interval that covers both.
    public func union(_ other: Interval) -> Interval
    {
      Interval(start: min(start, other.start),
               end: max(end, other.end))
    }

    /// Returns the closest time to this one inside the interval or on its end.
    public func clamped(_ time: Double) -> Double
    {
      min(max(time, start), end)
    }
  }
}
