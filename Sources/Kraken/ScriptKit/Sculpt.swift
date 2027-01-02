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

/// A sculpting brush.
public enum Brush: String, CaseIterable, Sendable
{
  case draw
  case clay
  case blob
  case inflate
  case smooth
  case crease
  case pinch
  case flatten
  case scrape
  case grab
  case snakeHook = "snake hook"
  case tube
  case paint
  case mask
}

/// What is done to the clay in a box of the view.
public enum SculptBoxAction: String, CaseIterable, Sendable
{
  case mask
  case clear
  case trim
}

/// How finely a mesh's clay is made when it opens as a sculpt.
public enum SculptDetail: String, CaseIterable, Sendable
{
  case low
  case medium
  case high
  case ultra
}

/// The part of a sculpt that a fill paints.
public enum SculptFill: String, CaseIterable, Sendable
{
  case everywhere
  case hollows
  case edges
}

public extension Scene
{
  /// Opens a mesh as a sculpt in the sculpting tab once its clay is made.
  @discardableResult
  func sculpt(_ prim: Prim,
              detail: SculptDetail? = nil) -> Sculpt
  {
    var arguments: [String: Any] = ["path": prim.path]
    if let detail { arguments["detail"] = detail.rawValue }
    Connection.shared.call("sculpt.load", arguments)
    return Sculpt(prim: prim)
  }

  /// Opens a mesh as a sculpt, runs the strokes in order, and writes the sculpted mesh back to the stage.
  @discardableResult
  func sculpt(_ prim: Prim,
              detail: SculptDetail? = nil,
              @StepBuilder _ strokes: () -> [Step]) -> Prim
  {
    let clay = sculpt(prim, detail: detail)
    for stroke in strokes()
    {
      stroke.run()
    }
    return clay.save()
  }
}

/// The mesh open in the sculpting tab.
public final class Sculpt
{
  public let prim: Prim

  init(prim: Prim)
  {
    self.prim = prim
  }

  /// Runs one stroke along points in meters, with the brush pressing in along direction like a pen held square to it.
  /// Radius is in meters, pressures scale it point by point, a nil strength keeps the brush's own, and mirror repeats
  /// the stroke across the given axes. With inSpace the stroke goes through the points themselves instead of landing on
  /// the surface under them. A color, in linear light, is painted as the stroke goes. The brush panel's settings are put
  /// back afterward.
  @discardableResult
  public func stroke(_ brush: Brush,
                     along points: [Vec3],
                     direction: Vec3 = [0, 0, -1],
                     radius: Double = 0.01,
                     pressures: [Double] = [],
                     strength: Double? = nil,
                     invert: Bool = false,
                     mirror: [Axis] = [],
                     inSpace: Bool = false,
                     color: Vec3? = nil,
                     gloss: Double? = nil) -> Self
  {
    Sculpt.run(brush,
               points,
               direction,
               radius,
               pressures,
               strength,
               invert,
               mirror,
               inSpace,
               color,
               gloss)
    return self
  }

  /// Paints the surface one color, or only its hollows or edges.
  @discardableResult
  public func fill(_ color: Vec3,
                   gloss: Double? = nil,
                   in part: SculptFill = .everywhere,
                   amount: Double = 1) -> Self
  {
    var arguments: [String: Any] = [
      "color": json(color),
      "where": part.rawValue,
      "amount": amount,
    ]
    if let gloss { arguments["gloss"] = gloss }
    Connection.shared.call("sculpt.fill", arguments)
    return self
  }

  /// Masks, clears or trims the clay in a box of the view, whose corners go from 0 at its top left to 1 at its bottom
  /// right.
  @discardableResult
  public func box(_ action: SculptBoxAction,
                  from: (x: Double, y: Double),
                  to: (x: Double, y: Double)) -> Self
  {
    Connection.shared.call("sculpt.box", [
      "action": action.rawValue,
      "from": [from.x, from.y],
      "to": [to.x, to.y],
    ])
    return self
  }

  /// Moves, turns and sizes the clay that isn't masked, around its middle. The move is in meters and the turn in degrees.
  @discardableResult
  public func transform(move: Vec3 = Vec3(0, 0, 0),
                        degrees: Double = 0,
                        around axis: Vec3 = Vec3(0, 1, 0),
                        scale: Double = 1) -> Self
  {
    let perUnit = max(scene.metersPerUnit, 1e-9)
    Connection.shared.call("sculpt.transform", [
      "move": json(move / perUnit),
      "angle": degrees,
      "axis": json(axis),
      "scale": scale,
    ])
    return self
  }

  /// Smooths the whole surface a little, as many times as asked.
  @discardableResult
  public func smooth(_ times: Int = 1) -> Self
  {
    Connection.shared.call("sculpt.smooth", ["times": times])
    return self
  }

  static func run(_ brush: Brush,
                  _ points: [Vec3],
                  _ direction: Vec3,
                  _ radius: Double,
                  _ pressures: [Double],
                  _ strength: Double?,
                  _ invert: Bool,
                  _ mirror: [Axis],
                  _ inSpace: Bool,
                  _ color: Vec3?,
                  _ gloss: Double?)
  {
    // The op works in stage units, so meters go through the stage's own scale.
    let perUnit = max(scene.metersPerUnit, 1e-9)
    var arguments: [String: Any] = [
      "brush": brush.rawValue,
      "points": points.flatMap { json($0 / perUnit) },
      "direction": json(direction),
      "radius": radius / perUnit,
      "invert": invert,
      "mirror": switches(mirror),
    ]
    if !pressures.isEmpty { arguments["pressures"] = pressures }
    if let strength { arguments["strength"] = strength }
    if inSpace { arguments["space"] = true }
    if let color { arguments["color"] = json(color) }
    if let gloss { arguments["gloss"] = gloss }
    Connection.shared.call("sculpt.stroke", arguments)
  }

  /// Writes the sculpted mesh back to the stage, where a script can read it straight away.
  @discardableResult
  public func save() -> Prim
  {
    let path = Connection.shared.call("sculpt.save") as? String ?? prim.path
    return scene[path] ?? prim
  }
}

/// One sculpt stroke, with the same arguments as Sculpt.stroke.
public func Stroke(_ brush: Brush,
                   along points: [Vec3],
                   direction: Vec3 = [0, 0, -1],
                   radius: Double = 0.01,
                   pressures: [Double] = [],
                   strength: Double? = nil,
                   invert: Bool = false,
                   mirror: [Axis] = [],
                   inSpace: Bool = false,
                   color: Vec3? = nil,
                   gloss: Double? = nil) -> Step
{
  Step
  {
    Sculpt.run(brush,
               points,
               direction,
               radius,
               pressures,
               strength,
               invert,
               mirror,
               inSpace,
               color,
               gloss)
  }
}
