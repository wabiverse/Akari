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
  /// Picks the sky that lights the material preview, and how it is turned and shown.
  func pickSky(_ args: [String: Any]) throws
  {
    var sky = layout.previewSky
    if let name = args["sky"] as? String
    {
      guard let picked = Kraken.Skydome.all.first(where: { $0.name.lowercased() == name.lowercased() })
      else
      {
        throw Failure("no sky \(name), there are \(Kraken.Skydome.all.map(\.name).joined(separator: ", "))")
      }

      sky.file = picked.file
      sky.usesSceneWorld = false
    }
    if let strength = args["strength"] as? Double { sky.strength = Float(max(strength, 0)) }
    if let degrees = args["rotation"] as? Double { sky.rotation = Float(degrees * .pi / 180) }
    if let opacity = args["opacity"] as? Double { sky.opacity = Float(min(max(opacity, 0), 1)) }
    if let blur = args["blur"] as? Double { sky.blur = Float(min(max(blur, 0), 1)) }
    if let lights = args["sceneLights"] as? Bool { sky.usesSceneLights = lights }
    if let world = args["sceneWorld"] as? Bool { sky.usesSceneWorld = world }
    if let spheres = args["spheres"] as? Bool { sky.showsBalls = spheres }
    layout.previewSky = sky
  }

  /// Shows or hides the gizmos and the overlays of the viewport.
  func showParts(_ args: [String: Any]) throws
  {
    let gizmos: [String: WritableKeyPath<Kraken.Layout.Gizmos, Bool>] = [
      "gizmos": \.shown,
      "navigation": \.navigation,
      "tools": \.tools,
      "lights": \.lights,
    ]
    let overlays: [String: WritableKeyPath<Kraken.Layout.OverlayParts, Bool>] = [
      "grid": \.grid,
      "cursor": \.cursor,
      "extras": \.extras,
      "origins": \.origins,
    ]
    for (name, value) in args where name != "op" && name != "id"
    {
      guard let shows = value as? Bool else { continue }

      if name == "overlays" { layout.overlays = shows }
      else if let part = gizmos[name] { layout.gizmos[keyPath: part] = shows }
      else if let part = overlays[name] { layout.overlayParts[keyPath: part] = shows }
      else { throw Failure("no part of the viewport is called \(name)") }
    }
  }
}
