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
  /// The decimate panel of a mesh, which thins it into fewer triangles and keeps its uvs, skin and materials.
  @MainActor
  struct DecimatePanel: View
  {
    @State private var inspector: Inspector
    @State private var ratio = Self.standard.ratio * 100
    @State private var triangles = Double(Self.standard.triangles)
    @State private var deviation = Self.standard.deviation * 100

    /// What each option starts at and resets to.
    private static let standard = Decimate.Options()

    init(inspector: Inspector)
    {
      _inspector = State(wrappedValue: inspector)
    }

    var body: some View
    {
      PropertiesPanel("Decimate")
      {
        Properties.slider("Ratio",
                          $ratio,
                          in: 0 ... 100,
                          step: 0.5,
                          fallback: Self.standard.ratio * 100) { String(format: "%.1f%%", $0) }
        Properties.row("Triangles")
        {
          NumberField(value: $triangles,
                      range: 0 ... 10_000_000,
                      step: 1000,
                      fallback: Double(Self.standard.triangles)) { $0 == 0 ? "By Ratio" : "\(Int($0))" }
        }
        Properties.slider("Max Deviation",
                          $deviation,
                          in: 0 ... 5,
                          step: 0.05,
                          fallback: Self.standard.deviation * 100) { String(format: "%.2f%%", $0) }
        Properties.row("") { PanelButton("Decimate", accent: true) { decimate() } }
      }
    }

    /// Thins the selected meshes with the panel's settings as one undo step.
    private func decimate()
    {
      guard let layout = inspector.layout else { return }

      var options = Decimate.Options()
      options.ratio = ratio / 100
      options.triangles = Int(triangles)
      options.deviation = deviation / 100

      // Edit mode writes its mesh back first, so the latest shape is thinned.
      if layout.mode == .edit { layout.exitEdit() }
      layout.decimate(options: options)
    }
  }
}
