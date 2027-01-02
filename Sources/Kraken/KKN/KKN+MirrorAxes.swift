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

extension Kraken
{
  /// Which axes a tool mirrors its work across. Each can be on without the others.
  nonisolated struct MirrorAxes: Equatable
  {
    enum Axis: Int, CaseIterable
    {
      case x
      case y
      case z

      var name: String
      {
        switch self
        {
          case .x: "X"
          case .y: "Y"
          case .z: "Z"
        }
      }
    }

    var axes: Set<Axis> = []

    init(_ axes: Set<Axis> = [])
    {
      self.axes = axes
    }

    /// The axes from x to z.
    var ordered: [Axis]
    {
      Axis.allCases.filter(axes.contains)
    }

    /// Whether it mirrors across x, y and z, in that order.
    init(_ isOn: [Bool])
    {
      axes = Set(zip(Axis.allCases, isOn).filter(\.1).map(\.0))
    }

    subscript(axis: Axis) -> Bool
    {
      get { axes.contains(axis) }
      set
      {
        if newValue { axes.insert(axis) }
        else { axes.remove(axis) }
      }
    }

    /// What to multiply an offset from the middle by to get it to each side, starting with the side it is on.
    var sides: [SIMD3<Float>]
    {
      ordered.reduce([.one])
      { sides, axis in
        var flip = SIMD3<Float>.one
        flip[axis.rawValue] = -1
        return sides + sides.map { $0 * flip }
      }
    }
  }
}
