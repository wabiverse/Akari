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
import SwiftCrossUI

extension Kraken
{
  /// The controls that every brush has in the bar over its viewport.
  @MainActor
  enum BrushBar
  {
    static func size(_ radius: Binding<Double>,
                     width: Double = 132) -> BarSlider
    {
      BarSlider("Size",
                radius,
                in: Brush.radii.lowerBound ... 400,
                step: 1,
                width: width,
                fallback: Brush.radius) { "\(Int($0)) px" }
    }

    static func strength(_ strength: Binding<Double>,
                         fallback: Double,
                         width: Double = 132) -> BarSlider
    {
      BarSlider("Strength",
                strength,
                in: 0 ... 1,
                step: 0.01,
                width: width,
                fallback: fallback) { String(format: "%.3f", $0) }
    }

    /// How the brush fades toward its edge.
    static func shape(_ falloff: Binding<SculptFalloff>) -> HeaderMenu
    {
      HeaderMenu("Shape", width: 64)
      {
        SculptFalloff.allCases.map
        { shape in
          MenuEntry(title: shape.rawValue,
                    checked: falloff.wrappedValue == shape) { falloff.wrappedValue = shape }
        }
      }
    }

    static func cursor(_ shows: Binding<Bool>) -> HeaderMenu
    {
      HeaderMenu("Cursor", width: 64)
      {
        [MenuEntry(title: "Show Cursor", checked: shows.wrappedValue) { shows.wrappedValue.toggle() }]
      }
    }
  }
}
