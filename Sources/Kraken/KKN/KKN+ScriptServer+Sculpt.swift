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

extension Kraken.ScriptServer
{
  private typealias Tool = Kraken.SculptTool

  /// Picks a tool of the sculpting tab, or one of the brushes that has a button of its own there.
  func sculptTool(_ args: [String: Any]) throws -> Any
  {
    let sculpt = layout.sculpt
    guard let name = args["tool"] as? String else { return shownTool }

    if let tool = Tool.allCases.first(where: { $0.rawValue.lowercased() == name.lowercased() })
    {
      if tool == .brush, sculpt.brush.isTool { sculpt.brush = sculpt.sculptingBrush }
      sculpt.tool = tool
    }
    else if let brush = Kraken.SculptBrush.allCases.first(where: { $0.rawValue.lowercased() == name.lowercased() })
    {
      sculpt.brush = brush
    }
    else { throw Failure("no sculpting tool \(name)") }
    return shownTool
  }

  private var shownTool: [String: Any]
  {
    let sculpt = layout.sculpt
    return [
      "tool": sculpt.tool.rawValue.lowercased(),
      "brush": sculpt.brush.rawValue.lowercased(),
    ]
  }

  /// Masks, clears or trims the clay in a box of the view. Its corners go from 0 at the view's top left to 1 at its
  /// bottom right.
  func sculptBox(_ args: [String: Any]) throws -> Any
  {
    let sculpt = try openSculpt()
    guard let view = sculpt.viewport else { throw Failure("the sculpting tab isn't open") }
    guard let from = numbers(args, "from"),
          from.count == 2,
          let to = numbers(args, "to"),
          to.count == 2 else { throw Failure("needs from and to as x y pairs") }

    let action = args["action"] as? String ?? "mask"
    guard [
      "mask",
      "clear",
      "trim",
    ].contains(action) else { throw Failure("action is mask, clear or trim") }

    let size = view.bounds.size
    view.use(action == "trim" ? .boxTrim : .boxMask,
             from: CGPoint(x: from[0] * size.width, y: from[1] * size.height),
             to: CGPoint(x: to[0] * size.width, y: to[1] * size.height),
             inverts: action == "clear")
    sculpt.settle()
    return true
  }

  /// Moves, turns and sizes the clay that isn't masked, around its middle. The move is in stage units and the turn in
  /// degrees around an axis.
  func sculptTransform(_ args: [String: Any]) throws -> Any
  {
    let sculpt = try openSculpt()
    sculpt.settle()
    guard let pivot = sculpt.volume.middle else { throw Failure("the sculpt is empty") }

    let axis = (numbers(args, "axis") ?? [0, 1, 0]).map(Float.init)
    guard axis.count == 3, Akari.Math.length(SIMD3(axis[0], axis[1], axis[2])) > 0 else { throw Failure("axis needs x y z") }

    let size = Float(args["scale"] as? Double ?? 1)
    guard size > 0 else { throw Failure("scale must be above 0") }

    let toClay = sculpt.frame.inverse * sculpt.upright
    func turned(_ v: SIMD3<Float>) -> SIMD3<Float>
    {
      let q = toClay * SIMD4(v, 0)
      return SIMD3(q.x, q.y, q.z)
    }

    let angle = Float(args["angle"] as? Double ?? 0) * .pi / 180
    let turn = Akari.Math.QuaternionFloat(angle: angle,
                                          axis: Akari.Math.unit(turned(SIMD3(axis[0], axis[1], axis[2]))))
    var matrix = Kraken.SculptDrag.around(pivot,
                                          .init(turn),
                                          scale: size)
    if let move = numbers(args, "move")
    {
      guard move.count == 3 else { throw Failure("move needs x y z") }

      matrix.columns.3 += SIMD4(turned(SIMD3<Float>(SIMD3(move[0], move[1], move[2]))), 0)
    }
    sculpt.transform(by: matrix)
    sculpt.settle()
    return true
  }

  private func openSculpt() throws -> Kraken.Sculpt
  {
    guard layout.sculpt.primPath != nil else { throw Failure("no sculpt is open, use sculpt.load first") }

    return layout.sculpt
  }
}
