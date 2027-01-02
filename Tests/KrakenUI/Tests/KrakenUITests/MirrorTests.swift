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

/// Remeshes and grooms a ball with the mirror on over more than one axis.
@Suite(.serialized)
struct MirrorTests
{
  private let ball = "/World/Ball"
  private let middle = SIMD3<Double>(0, 0.6, 0)

  private func work(_ body: (KrakenApp) throws -> Void) throws
  {
    let app = try KrakenApp(scene: "Cloth")
    defer { app.quit() }

    try app.call("view", ["view": "camera"])
    try body(app)
  }

  private func points(_ app: KrakenApp) throws -> [SIMD3<Double>]
  {
    let numbers = try app.info("mesh.data", ["path": ball])["points"] as? [Double] ?? []
    return stride(from: 0,
                  to: numbers.count - 2,
                  by: 3).map { SIMD3(numbers[$0], numbers[$0 + 1], numbers[$0 + 2]) }
  }

  /// The share of points that have another one across an axis.
  private func evenness(_ points: [SIMD3<Double>],
                        _ axis: Int) -> Double
  {
    /// a place on a grid of half a millimeter, and the grid's other places beside it
    func cell(_ p: SIMD3<Double>) -> SIMD3<Int>
    {
      SIMD3<Int>((p * 2000).rounded(.down))
    }

    let taken = Set(points.map(cell))
    let across = points.count
    { point in
      var other = point - middle
      other[axis] *= -1
      let near = cell(other + middle)
      return (0 ..< 27).contains { taken.contains(near &+ SIMD3($0 % 3 - 1, $0 / 3 % 3 - 1, $0 / 9 - 1)) }
    }
    return Double(across) / Double(max(points.count, 1))
  }

  @Test
  func aRemeshIsEvenOverEveryAxisThatIsOn() throws
  {
    try work
    { app in
      try app.call("mesh.remesh", [
        "path": ball,
        "faces": 400,
        "mirror": [
          true,
          false,
          true,
        ],
      ])
      let made = try points(app)
      #expect(made.count > 100, "the ball has a new surface")
      #expect(evenness(made, 0) == 1, "every point has one across X")
      #expect(evenness(made, 2) == 1, "every point has one across Z")
    }
  }

  @Test
  func hairGrowsOverEveryAxisThatIsOn() throws
  {
    try work
    { app in
      try app.click(app.place(of: ball))
      try app.press("Strands")
      #expect(try app.until { try app.info("groom.info")["running"] as? Bool == true })

      try app.open(tab: "Mirror X")
      try app.open(tab: "Mirror Z")
      try app.call("groom.set", [
        "length": 0.02,
        "fall": 0,
      ])
      let hair = try app.info("groom.stroke", [
        "tool": "add",
        "through": [0.15, 0.82, 0.15],
        "size": 0.04,
      ])
      let low = try #require(hair["low"] as? [Double])
      let high = try #require(hair["high"] as? [Double])
      for axis in [
        0,
        2,
      ]
      {
        #expect(high[axis] > 0.1 && low[axis] < -0.1, "hair grows on both sides, from \(low) to \(high)")
      }
      #expect(low[1] > 0.6, "and not under the ball")
    }
  }
}
