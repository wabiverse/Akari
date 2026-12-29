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

import AkariCore
import Foundation

extension Kraken.Nodes.Library
{
  private typealias Call = Kraken.Nodes.Call
  private typealias Fault = Kraken.Nodes.Fault
  private typealias Outline = Kraken.TextOutline
  private typealias Shape = Kraken.Nodes.Shape

  // MARK: text

  static let text: [Kraken.Nodes.Design] = [
    .init(id: "shape.text",
          title: "Text",
          category: .shape,
          summary: "solid letters in any font on this machine, for titles and signs",
          inputs: [
            .text("text", "Text", "Text"),
            .choice("font", "Font", ["Helvetica Neue"] + Outline.families.filter { $0 != "Helvetica Neue" }),
            .flag("bold", "Bold", false),
            .number("size", "Letter Height", 0.5),
            .number("depth", "Depth", 0.08),
            .number("bevel", "Bevel", 0.006),
            .number("spacing",
                    "Letter Spacing",
                    0,
                    in: -0.5 ... 2),
            .choice("side", "Align", Outline.Side.allCases.map(\.rawValue)),
          ],
          outputs: [.geometry()],
          work: { try [.shape(letters($0))] }),
  ]

  @Sendable
  private static func letters(_ call: Call) throws -> Shape
  {
    // a line can be broken in the panel too, where return ends the edit
    let words = call.text("text").replacingOccurrences(of: "\\n", with: "\n")
    let outline = Outline(words,
                          family: call.text("font"),
                          isBold: call.one("bold") > 0.5,
                          size: call.one("size"),
                          spacing: call.one("spacing"),
                          side: Outline.Side(rawValue: call.text("side")) ?? .center)
    guard !outline.contours.isEmpty else { throw Fault(why: "there are no letters to make") }

    var shape = outline.solid(depth: call.one("depth"), bevel: call.one("bevel"))
    if call.moment.isZUp { shape.mesh.points = shape.mesh.points.map { SIMD3($0.x, -$0.z, $0.y) } }
    return shape
  }
}
