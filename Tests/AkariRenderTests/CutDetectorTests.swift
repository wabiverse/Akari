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
import Testing
@testable import AkariCore
@testable import AkariRender

@Suite("Camera cuts")
struct CutDetectorTests
{
  /// A camera that looks at the middle of a small scene from a few steps away, turned around it.
  private func camera(_ degrees: Float) -> Akari.Matrix4
  {
    let angle = degrees * .pi / 180
    return Akari.Matrix4.lookAt(eye: SIMD3(sin(angle), 0.5, cos(angle)) * 2.6,
                                target: SIMD3(0, 1, 0),
                                up: SIMD3(0, 1, 0))
  }

  /// Returns which frames of an orbit count as a cut.
  private func cuts(_ degrees: [Float]) -> [Int]
  {
    var detector = Akari.LabFXEngine.CutDetector()
    return zip(degrees, degrees.dropFirst()).enumerated().compactMap
    { frame, step in
      detector.isCut(from: camera(step.0),
                     to: camera(step.1),
                     sceneExtent: 2) ? frame : nil
    }
  }

  @Test("a quick orbit around a small scene is no cut")
  func quickOrbit()
  {
    #expect(cuts([0, 3, 12, 35, 60, 85, 110, 135]).isEmpty)
  }

  @Test("an orbit that pauses for a frame goes on without a cut")
  func unevenOrbit()
  {
    #expect(cuts([0, 3, 12, 35, 35, 60, 62, 85]).isEmpty)
  }

  @Test("a jump to another side is a cut, from a camera at rest or a slow one")
  func jump()
  {
    #expect(cuts([0, 0, 0, 90, 90]) == [2])
    #expect(cuts([0, 1, 2, 92, 93]) == [2])
  }

  @Test("two jumps in a row are two cuts")
  func twoJumps()
  {
    #expect(cuts([0, 0, 90, 200]) == [1, 2])
  }
}
