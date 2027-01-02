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

import SwiftCrossUI

extension Kraken
{
  /// A slider in the bar over a viewport, with its name written in it.
  @MainActor
  struct BarSlider: View
  {
    let title: String
    let value: Binding<Double>
    let range: ClosedRange<Double>
    let step: Double
    let width: Double
    let live: Bool
    let ended: (() -> Void)?
    let name: String?
    let fallback: Double?
    let format: (Double) -> String

    init(_ title: String,
         _ value: Binding<Double>,
         in range: ClosedRange<Double>,
         step: Double,
         width: Double = 132,
         live: Bool = false,
         ended: (() -> Void)? = nil,
         name: String? = nil,
         fallback: Double? = nil,
         format: @escaping (Double) -> String)
    {
      self.title = title
      self.value = value
      self.range = range
      self.step = step
      self.width = width
      self.live = live
      self.ended = ended
      self.name = name
      self.fallback = fallback
      self.format = format
    }

    var body: some View
    {
      SliderField(value: value,
                  range: range,
                  step: step,
                  width: width,
                  live: live,
                  ended: ended,
                  name: name,
                  fallback: fallback,
                  title: title,
                  format: format)
        .environment(\.propertyLabel, title)
        .frame(width: width)
    }
  }
}
