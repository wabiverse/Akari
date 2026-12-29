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

@Suite(.serialized)
struct FootPlantTests
{
  private let walker = "/World/Walker"

  /// Selects the character whose feet slide, opens its clips, runs the test and quits, whether or not it passed.
  private func work(_ body: (KrakenApp) throws -> Void) throws
  {
    let app = try KrakenApp(scene: "Walker")
    defer { app.quit() }

    try app.click(app.place(of: "\(walker)/Body"))
    try app.press("Animation")
    try body(app)
  }

  /// How far each joint slides to the side over the clip, in meters.
  private func slides(_ app: KrakenApp) throws -> (feet: Double, hips: Double)
  {
    let joints = [
      "FootL",
      "FootR",
      "Hips",
    ]
    let frames = try app.call("animation.trace", [
      "path": walker,
      "clip": "sway",
      "joints": joints,
    ]) as? [[[Double]]] ?? []
    let ranges = joints.indices.map
    { joint -> Double in
      let sides = frames.map { $0[joint][0] }
      return (sides.max() ?? 0) - (sides.min() ?? 0)
    }
    return (max(ranges[0], ranges[1]), ranges[2])
  }

  @Test
  func plantedFeetStopSliding() throws
  {
    try work
    { app in
      let before = try slides(app)
      #expect(before.feet > 0.025, "the feet slide to begin with")

      try app.press("Foot Planting")
      try app.press("Plant Feet")
      #expect(try app.until(10) { try slides(app).feet < before.feet * 0.5 }, "the feet hold still")
      #expect(try abs(slides(app).hips - before.hips) < 0.005, "the body still sways")
    }
  }

  @Test
  func undoGivesTheClipBack() throws
  {
    try work
    { app in
      let before = try slides(app)
      try app.press("Foot Planting")
      try app.press("Plant Feet")
      #expect(try app.until(10) { try slides(app).feet < before.feet * 0.5 }, "the feet hold still")

      try app.key("z", 6, holding: ["command"])
      #expect(try app.until { try abs(slides(app).feet - before.feet) < 1e-4 }, "the clip is as it was")
    }
  }
}
