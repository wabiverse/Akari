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

/// Adds a title over the camera's frame and fades it with keys.
@Suite(.serialized)
struct TitleTests
{
  @Test
  func aTitleFadesInTheCameraFrame() throws
  {
    let app = try KrakenApp(scene: "Nodes")
    defer { app.quit() }

    let path = try #require(app.call("title.add", [
      "kind": "text",
      "name": "Opening",
      "text": "v0.1.0",
    ]) as? String)
    #expect(path == "/Render/Titles/Opening")

    try app.call("select", ["paths": [path]])
    try app.open(tab: "Object Data")
    #expect(try app.wait(for: { try app.label("Tracking") }) != nil, "text can be spread out")

    // its number is dragged to the left, in the box beside its name
    guard let name = try app.wait(for: { try app.label("Opacity") }) else { throw Failure("no opacity is showing") }

    let box = CGPoint(x: name.maxX + 90, y: name.midY)
    try app.drag(from: box, to: CGPoint(x: box.x - 60, y: box.y))

    func opacity() throws -> Double?
    {
      let numbers = try app.call("attr.get", [
        "path": path,
        "name": "akari:title:opacity",
      ])
      return (numbers as? [NSNumber])?.first?.doubleValue
    }
    #expect(try app.until { try (opacity() ?? 1) < 0.95 }, "it fades")
    #expect(try (opacity() ?? 0) > 0.5, "and still shows")
  }
}
