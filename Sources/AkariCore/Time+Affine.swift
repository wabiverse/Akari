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
  /// A change of basis between two spaces of time, which scales and then moves.
  struct Affine: Equatable, Sendable
  {
    public var offset: Double
    public var scale: Double

    public init(offset: Double = 0,
                scale: Double = 1)
    {
      self.offset = offset
      self.scale = scale
    }

    /// Creates the transform that takes the start and end of one interval to two times.
    public init(from input: Interval,
                toStart start: Double,
                end: Double)
    {
      scale = input.duration == 0 ? 0 : (end - start) / input.duration
      offset = start - input.start * scale
    }

    public static let identity = Affine()

    /// The transform that goes the other way. a transform that holds one time has none.
    public var inverse: Affine?
    {
      guard scale != 0
      else { return nil }

      return Affine(offset: -offset / scale,
                    scale: 1 / scale)
    }

    public func applied(to time: Double) -> Double
    {
      scale == 0 ? offset : time * scale + offset
    }

    /// Returns the bounds of a transformed interval, with the earlier time first.
    public func applied(to interval: Interval) -> Interval
    {
      Interval(between: applied(to: interval.start),
               and: applied(to: interval.end))
    }

    /// Returns the transform that does `first` and then this one.
    public func applied(to first: Affine) -> Affine
    {
      Affine(offset: applied(to: first.offset),
             scale: scale * first.scale)
    }
  }
}
