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

/// looks at what the viewport draws over and around the meshes
@Suite(.serialized)
struct ViewportTests
{
  private func work(in scene: String = "Edges",
                    _ body: (KrakenApp) throws -> Void) throws
  {
    let app = try KrakenApp(scene: scene)
    defer { app.quit() }

    try body(app)
  }

  private func look(_ app: KrakenApp,
                    height: Double,
                    distance: Double) throws
  {
    try app.call("camera", [
      "pitch": 0,
      "yaw": 0,
      "distance": distance,
      "focus": [
        0,
        height,
        0,
      ],
    ])
  }

  @Test
  func aWireframeLeavesOutTheSplitsOfAFace() throws
  {
    try work
    { app in
      try app.call("shading", ["mode": "wireframe"])
      try look(app,
               height: 2,
               distance: 5)

      let still = try app.pictured("/World/Still")
      let bending = try app.pictured("/World/Bending")
      app.pause(2)
      let picture = try app.picture()

      // the squares are a unit wide and their middles are two apart
      let unit = (bending.x - still.x) / 2
      #expect(unit > 40, "the squares are large enough to look at, \(unit) points")

      for place in [
        still,
        bending,
      ]
      {
        // either split of a square passes through one of these spots above its middle
        for side in [-1.0, 1.0]
        {
          let spot = CGPoint(x: place.x + side * unit * 0.25, y: place.y - unit * 0.25)
          let split = picture.contrast(around: spot, radius: unit * 0.1)
          #expect(split < 0.03, "nothing crosses the face, but the picture varies by \(split)")
        }

        let top = CGPoint(x: place.x, y: place.y - unit * 0.5)
        let edge = picture.contrast(around: top, radius: unit * 0.1)
        #expect(edge > 0.06, "the edge shows, the picture varies by \(edge)")
      }
    }
  }

  @Test
  func aDoubleSidedMeshShowsFromBehind() throws
  {
    try work(in: "Panels")
    { app in
      try look(app,
               height: 2,
               distance: 5)

      let facing = try app.pictured("/World/Facing")
      let away = try app.pictured("/World/Away")
      let unit = (away.x - facing.x) / 2
      for shading in [
        "solid",
        "rendered",
      ]
      {
        try app.call("shading", ["mode": shading])
        app.pause(2)
        let picture = try app.picture()
        for place in [
          facing,
          away,
        ]
        {
          // the top of the panel stands out against the empty space behind it
          let top = CGPoint(x: place.x, y: place.y - unit * 0.5)
          let edge = picture.contrast(around: top, radius: unit * 0.1)
          #expect(edge > 0.06, "the panel shows when \(shading), the picture varies by \(edge)")
        }
      }
    }
  }

  @Test
  func theAxisLinesStayLinesFromFloorLevel() throws
  {
    try work
    { app in
      try look(app,
               height: 0,
               distance: 0.5)
      app.pause(2)

      let view = try app.area("viewport")
      let picture = try app.picture()
      for x in [0.25, 0.4, 0.6, 0.75]
      {
        for y in [0.3, 0.4, 0.6, 0.7]
        {
          let spot = try app.pictured(CGPoint(x: view.minX + view.width * x, y: view.minY + view.height * y))
          let varies = picture.contrast(around: spot, radius: 30)
          #expect(varies < 0.03, "nothing is drawn at \(x), \(y), but the picture varies by \(varies)")
        }
      }
    }
  }
}
