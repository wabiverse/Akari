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
import AkariRender
import CxxStdlib
import Foundation
import HdAkari
import HydraKit

extension Kraken.ScriptServer
{
  /// The settings the object and object data tabs show that are not plain numbers, read the way those tabs read them.
  func panelValues(_ path: String) async -> [String: Any]
  {
    let time = layout.hydra.currentTimeCode
    let read = await onStage
    { stage -> [String: String] in
      let info = Kraken.SceneEdit.inspect(stage, path, time)
      let prim = stage.GetPrimAtPath(Sdf.Path(path))
      let toggles = Kraken.Inspector.lightToggles(prim, time)
      let texture = Kraken.Inspector.lightTexture(prim, time)
      let role = Kraken.GameRole(prim)
      let sound = Akari.StageSound(prim)
      return [
        "visible": info.visible ? "1" : "0",
        "active": info.active ? "1" : "0",
        "instanceable": info.instanceable ? "1" : "0",
        "purpose": info.purpose.string,
        "kind": info.kind,
        "projection": info.projection.string,
        "cameraVisible": toggles.camera ? "1" : "0",
        "throughGlass": toggles.glass ? "1" : "0",
        "lightProbes": toggles.probes ? "1" : "0",
        "heroShadows": toggles.hero ? "1" : "0",
        "gameSolid": role.isSolid ? "1" : "0",
        "gameMotion": role.motion.rawValue,
        "gameBehavior": role.behavior,
        "gameStart": role.start,
        "textureFile": texture.file,
        "textureColorSpace": texture.colorSpace,
        "soundFile": sound?.file ?? "",
        "soundSpatial": sound?.isSpatial ?? true ? "1" : "0",
        "soundPlays": (sound?.timing.mode ?? .onceFromStart).rawValue,
      ]
    }

    var out: [String: Any] = [:]
    for (key, value) in read
    {
      let flag = [
        "visible",
        "active",
        "instanceable",
        "cameraVisible",
        "throughGlass",
        "lightProbes",
        "heroShadows",
        "gameSolid",
        "soundSpatial",
      ].contains(key)
      out[key] = flag ? value == "1" : value
    }
    return out
  }

  /// Sets one of those settings through the same call its checkbox or dropdown makes.
  func setPanelValue(_ path: String,
                     _ name: String,
                     _ value: Any) async throws
  {
    let inspector = layout.inspector
    switch (name, value)
    {
      case let ("visible", on as Bool): inspector.setFlag(.visible, on, on: path)
      case let ("active", on as Bool): inspector.setFlag(.active, on, on: path)
      case let ("instanceable", on as Bool): inspector.setFlag(.instanceable, on, on: path)
      case let ("cameraVisible", on as Bool): inspector.setRayVisibility(on,
                                                                         camera: true,
                                                                         on: path)
      case let ("throughGlass", on as Bool): inspector.setRayVisibility(on,
                                                                        camera: false,
                                                                        on: path)
      case let ("lightProbes", on as Bool): inspector.setAkariLight(.probes, on, on: path)
      case let ("heroShadows", on as Bool): inspector.setAkariLight(.hero, on, on: path)
      case let ("gameSolid", on as Bool): await setRole(path) { $0.isSolid = on }
      case let ("gameBehavior", name as String): await setRole(path) { $0.behavior = name }
      case let ("gameStart", name as String): await setRole(path) { $0.start = name }
      case let ("gameMotion", name as String):
        guard let motion = Kraken.GameRole.Motion(rawValue: name)
        else { throw Failure("motion is \(Kraken.GameRole.Motion.allCases.map(\.rawValue).joined(separator: ", "))") }

        await setRole(path) { $0.motion = motion }
      case let ("purpose", token as String):
        guard Kraken.Inspector.purposes.contains(where: { $0.string == token })
        else { throw Failure("purpose is \(Kraken.Inspector.purposes.map(\.string).joined(separator: ", "))") }

        inspector.token(.purpose, Tf.Token(token), on: path)
      case let ("projection", token as String):
        guard Kraken.Inspector.projections.contains(where: { $0.token.string == token })
        else { throw Failure("projection is perspective or orthographic") }

        inspector.token(.projection, Tf.Token(token), on: path)
      case ("soundFile", _),
           ("soundSpatial", _),
           ("soundPlays", _),
           ("soundStart", _),
           ("soundEnd", _),
           ("soundSkip", _):
        try await setSoundValue(path, name, value)
      default:
        throw Failure("\(name) isn't a setting the object tabs show, or the value has the wrong type")
    }
    await settle()
    inspector.reload()
  }

  /// Sets a part of a sound that can't be keyed, the way the Sound panel does.
  private func setSoundValue(_ path: String,
                             _ name: String,
                             _ value: Any) async throws
  {
    guard await onStage({ Akari.StageSound($0.GetPrimAtPath(Sdf.Path(path))) != nil })
    else { throw Failure("\(path) isn't a sound") }

    let inspector = layout.inspector
    let number = (value as? Double) ?? (value as? Int).map(Double.init)
    switch (name, value)
    {
      case let ("soundFile", link as String):
        try inspector.setSoundFile(link.isEmpty ? nil : file(["file": link], "file"), on: path)
      case let ("soundSpatial", on as Bool):
        inspector.setSound("In the Scene", on: path) { $0.auralMode = on ? .spatial : .nonSpatial }
      case let ("soundPlays", word as String):
        guard let mode = Akari.SoundTiming.Mode(rawValue: word)
        else { throw Failure("a sound plays \(Akari.SoundTiming.Mode.allCases.map(\.rawValue).joined(separator: ", "))") }

        inspector.setSound("Playback Mode", on: path)
        { $0.playbackMode = UsdMedia.SpatialAudio.PlaybackMode(Tf.Token(mode.rawValue)) }
      default:
        guard let number else { throw Failure("\(name) has the wrong type of value") }

        inspector.setSound(name, on: path)
        {
          switch name
          {
            case "soundStart": $0.startTime = Gf.TimeCode(number)
            case "soundEnd": $0.endTime = Gf.TimeCode(number)
            default: $0.mediaOffset = number
          }
        }
    }
  }

  /// The text of any attribute's value, such as a token, a string or an asset path.
  func attributeText(_ path: String,
                     _ name: String) async -> String
  {
    let time = layout.hydra.currentTimeCode
    return await onStage
    { stage -> String in
      guard let attribute = Kraken.SceneEdit.prim(stage, path)?.attribute(named: Tf.Token(name)) else { return "" }

      var value = Pixar.VtValue()
      guard attribute.Get(&value, Pixar.UsdTimeCode(time)) else { return "" }

      return String(Pixar.HdAkariDescribeValue(value))
    }
  }

  private func setRole(_ path: String,
                       _ change: (inout Kraken.GameRole) -> Void) async
  {
    var role = await onStage { stage in Kraken.GameRole(stage.GetPrimAtPath(Sdf.Path(path))) }
    change(&role)
    layout.inspector.setGameRole(role, on: path)
  }
}
