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

/// selects prims that share one mesh, some of which are hidden
@Suite(.serialized)
struct InstanceTests
{
  private let statues = [
    "/World/Left",
    "/World/Middle",
    "/World/Right",
  ]

  private func work(_ body: (KrakenApp) throws -> Void) throws
  {
    let app = try KrakenApp(scene: "Instances")
    defer { app.quit() }

    try app.call("view", ["view": "camera"])
    try body(app)
  }

  private func errors(_ app: KrakenApp) throws -> [String]
  {
    let log = try app.call("log", ["level": "error"]) as? [[String: Any]] ?? []
    return log.compactMap { $0["text"] as? String }
  }

  @Test
  func onlyTheSelectedInstanceIsOutlined() throws
  {
    try work
    { app in
      let places = try statues.map { try app.place(of: $0) }
      app.pause(2)
      let before = try app.picture()

      for chosen in statues.indices
      {
        try app.call("select", ["paths": [statues[chosen]]])
        app.pause(1)
        let now = try app.picture()

        // the circle takes in the edges of one statue and stays off the ones beside it
        let radius = (places[1].x - places[0].x) * 0.42
        let changes = places.map
        {
          now.difference(from: before,
                         around: $0,
                         radius: radius)
        }
        for other in statues.indices
        {
          if other == chosen { #expect(changes[other] > 0.01, "\(statues[other]) is outlined, by \(changes[other])") }
          else { #expect(changes[other] < 0.004, "\(statues[other]) isn't outlined, by \(changes[other])") }
        }
      }
    }
  }

  @Test
  func hiddenInstancesRaiseNoError() throws
  {
    try work
    { app in
      for path in [
        "/World/Box",
        "/World/HiddenTwo",
        "/World/Left",
      ]
      {
        try app.call("select", ["paths": [path]])
        app.pause(1.5)
      }

      try app.click(app.place(of: "/World/Box"))
      app.pause(1.5)
      #expect(try app.info("stage")["selection"] as? [String] == ["/World/Box"], "a click still selects")
      #expect(try errors(app) == [])
    }
  }
}
