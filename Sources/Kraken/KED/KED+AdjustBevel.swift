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
  /// The last bevel's settings, shown at the foot of the viewport. They can be retuned in place until something else
  /// edits the mesh.
  @MainActor
  struct AdjustBevel: View
  {
    let layout: Layout

    init(layout: Layout)
    {
      self.layout = layout
    }

    var body: some View
    {
      if layout.mode == .edit, let last = layout.lastBevel
      {
        let s = last.settings
        let standard = Bevel.Settings()
        VStack(alignment: .leading, spacing: 0)
        {
          PropertiesPanel(s.vertices ? "Bevel Vertices" : "Bevel Edges")
          {
            Properties.row("Width Type")
            {
              Dropdown(options: Bevel.WidthType.allCases,
                       selection: Binding(get: { s.widthType },
                                          set: { v in change { $0.widthType = v ?? .offset } }),
                       fallback: standard.widthType)
            }
            if s.widthType == .percent
            {
              Properties.slider("Width",
                                Binding(get: { Double(s.width) * 100 },
                                        set: { v in change { $0.width = Float(v / 100) } }),
                                in: 0 ... 100,
                                step: 0.5,
                                fallback: Double(standard.width) * 100) { String(format: "%.1f%%", $0) }
            }
            else
            {
              Properties.slider("Width",
                                Binding(get: { Double(s.width) },
                                        set: { v in change { $0.width = Float(v) } }),
                                in: 0 ... Double(max(s.width * 4, 1)),
                                step: 0.001,
                                fallback: Double(standard.width)) { String(format: "%.4g", $0) }
            }
            Properties.slider("Segments",
                              Binding(get: { Double(s.segments) },
                                      set: { v in change { $0.segments = Int(v.rounded()) } }),
                              in: 1 ... 32,
                              step: 1,
                              fallback: Double(standard.segments)) { String(format: "%.0f", $0) }
            Properties.slider("Profile",
                              Binding(get: { Double(s.profile) },
                                      set: { v in change { $0.profile = Float(v) } }),
                              in: 0 ... 1,
                              step: 0.01,
                              fallback: Double(standard.profile)) { String(format: "%.2f", $0) }
            Properties.check("Vertices Only",
                             Binding(get: { s.vertices },
                                     set: { v in change { $0.vertices = v } }),
                             fallback: standard.vertices)
            Properties.check("Clamp Overlap",
                             Binding(get: { s.clamp },
                                     set: { v in change { $0.clamp = v } }),
                             fallback: standard.clamp)
          }
        }
        .frame(width: 240)
        .background(Properties.region)
        .padding(12)
      }
    }

    /// Changes the last bevel's settings and makes the bevel again.
    private func change(_ edit: (inout Bevel.Settings) -> Void)
    {
      guard var settings = layout.lastBevel?.settings else { return }

      edit(&settings)
      layout.adjustBevel(settings)
    }
  }
}
