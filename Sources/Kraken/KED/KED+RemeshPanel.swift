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
  /// The remesh panel of a mesh, with every option the remesher takes and the button that runs it.
  @MainActor
  struct RemeshPanel: View
  {
    @State private var inspector: Inspector
    @State private var faces = Self.standardFaces
    @State private var sharpAngle = Double(Self.standard.sharpAngle)
    @State private var curvature = Double(Self.standard.curvature)
    @State private var smoothing = Double(Self.standard.smoothing)
    @State private var timeLimit = Self.standard.timeLimit
    @State private var smallestPart = Double(Self.standard.smallestPart) * 100
    @State private var pureQuads = Self.standard.pureQuads
    @State private var symmetry: String? = Self.symmetries[0]

    /// What each option starts at and resets to.
    private static let standard = Remesh.Options()
    private static let standardFaces = 8000.0

    /// The mirror choices, which are none or the local axis the result mirrors across.
    private static let symmetries = [
      "None",
      "X",
      "Y",
      "Z",
    ]

    init(inspector: Inspector)
    {
      _inspector = State(wrappedValue: inspector)
    }

    var body: some View
    {
      PropertiesPanel("Remesh")
      {
        Properties.row("Faces")
        {
          NumberField(value: $faces,
                      range: 100 ... 1_000_000,
                      step: 1000,
                      fallback: Self.standardFaces) { "\(Int($0))" }
        }

        Properties.slider("Sharp Angle",
                          $sharpAngle,
                          in: 0 ... 180,
                          step: 1,
                          fallback: Double(Self.standard.sharpAngle)) { $0 == 0 ? "Off" : "\(Int($0))°" }
        Properties.slider("Curvature",
                          $curvature,
                          in: 0 ... 1,
                          step: 0.01,
                          fallback: Double(Self.standard.curvature)) { String(format: "%.2f", $0) }
        Properties.slider("Smoothing",
                          $smoothing,
                          in: 0 ... 32,
                          step: 1,
                          fallback: Double(Self.standard.smoothing)) { "\(Int($0))" }
        Properties.slider("Time Limit",
                          $timeLimit,
                          in: 5 ... 300,
                          step: 5,
                          fallback: Self.standard.timeLimit) { "\(Int($0)) s" }
        Properties.slider("Smallest Part",
                          $smallestPart,
                          in: 0 ... 50,
                          step: 0.5,
                          fallback: Double(Self.standard.smallestPart) * 100)
        {
          $0 == 0 ? "Keep All" : String(format: "%.1f%%",
                                        $0)
        }
        Properties.row("Symmetry")
        {
          Dropdown(options: Self.symmetries,
                   selection: $symmetry,
                   fallback: Self.symmetries[0])
        }
        Properties.check("Pure Quads",
                         $pureQuads,
                         fallback: Self.standard.pureQuads)
        Properties.row("") { PanelButton("Remesh", accent: true) { remesh() } }
      }
    }

    /// Rebuilds the selected meshes with the panel's settings as one undo step.
    private func remesh()
    {
      guard let layout = inspector.layout else { return }

      var options = Remesh.Options()
      options.faces = Int(faces)
      options.sharpAngle = Float(sharpAngle)
      options.curvature = Float(curvature)
      options.smoothing = Int(smoothing)
      options.timeLimit = timeLimit
      options.pureQuads = pureQuads
      options.smallestPart = Float(smallestPart / 100)

      // The first choice is none, and the rest are the x, y and z axes.
      if let choice = symmetry, let index = Self.symmetries.firstIndex(of: choice), index > 0
      {
        options.symmetry = index - 1
      }

      // Edit mode writes its mesh back first, so the remesh reads the latest shape.
      if layout.mode == .edit { layout.exitEdit() }
      layout.remesh(options: options)
    }
  }
}
