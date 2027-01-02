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
import protocol SwiftCrossUI.ObservableObject

extension Kraken
{
  /// Anything that works with a round brush lying on a surface. Sculpting, hair and painting share how the brush is
  /// sized, what its keys do and how it looks.
  @MainActor
  protocol BrushHolder: ObservableObject
  {
    /// How far the brush reaches around the pointer, in points of the screen.
    var radius: Double { get set }
    var strength: Double { get set }
    /// Whether the circle around the pointer shows.
    var showsRing: Bool { get set }
  }

  enum Brush
  {
    static let radii = 2.0 ... 600
    static let radius = 48.0
  }
}

extension Kraken.BrushHolder
{
  /// The brackets size the brush, or set its strength with shift held.
  func brushKey(_ key: String,
                shift: Bool) -> Bool
  {
    switch key
    {
      case "{": strength = max(strength - 0.05, 0)
      case "}": strength = min(strength + 0.05, 1)
      case "[" where shift: strength = max(strength - 0.05, 0)
      case "]" where shift: strength = min(strength + 0.05, 1)
      case "[": radius = max(radius / 1.15, Kraken.Brush.radii.lowerBound)
      case "]": radius = min(radius * 1.15, Kraken.Brush.radii.upperBound)
      default: return false
    }
    return true
  }
}
