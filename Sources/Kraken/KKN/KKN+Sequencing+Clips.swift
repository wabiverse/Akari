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
import HdAkari
import HydraKit
import OpenUSDKit

/// The clips that strips play.
extension Kraken.Sequencing
{
  /// Returns the clips a track can play. A character plays its own, and an object plays any in the media groups.
  nonisolated static func sources(_ stage: UsdStage,
                                  for target: String) -> [Source]
  {
    if let character = character(stage, target)
    {
      return character.clips
        .filter { !$0.path.hasSuffix("/" + Kraken.Posing.animationName) && $0.keys > 0 }
        .filter { !isTrack(stage.GetPrimAtPath(Sdf.Path($0.path))) }
        .map { Source(path: $0.path, start: $0.start, end: $0.end) }
    }

    return media(stage)
  }

  /// Returns the clips in the media groups, which any object can play.
  nonisolated static func media(_ stage: UsdStage) -> [Source]
  {
    timelines(stage).flatMap
    { timeline -> [Source] in
      let media = stage.GetPrimAtPath(Sdf.Path(timeline).GetParentPath().AppendChild(Tf.Token(mediaName)))
      guard media.isValid else { return [] }

      return media.children.compactMap { source(of: $0) }
    }.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
  }

  /// Returns the range that a clip keys, or nil when it keys nothing.
  nonisolated static func source(_ stage: UsdStage,
                                 _ path: String) -> Source?
  {
    source(of: stage.GetPrimAtPath(Sdf.Path(path)))
  }

  private nonisolated static func source(of prim: UsdPrim) -> Source?
  {
    guard prim.isValid else { return nil }

    let keys = prim.typeName.string == "SkelAnimation"
      ? Kraken.Animation.keyTimes(prim)
      : prim.isA(.xformable) ? Kraken.SceneEdit.transformTimes(prim) : []
    guard let first = keys.first, let last = keys.last, last > first else { return nil }

    return Source(path: prim.path.string,
                  start: first,
                  end: last)
  }

  /// Moves the keys an object has of its own into a clip, so that strips can play them, and returns the clip. An object
  /// that a track already moves has none.
  nonisolated static func makeClip(_ stage: UsdStage,
                                   from target: String,
                                   beside timeline: String) throws -> Source
  {
    let prim = stage.GetPrimAtPath(Sdf.Path(target))
    guard prim.isValid,
          track(stage, moving: target)?.strips.isEmpty ?? true,
          let times = Optional(Kraken.SceneEdit.transformTimes(prim)),
          times.count > 1
    else { throw Failure(description: "\(name(of: target)) needs keys on its transform first") }

    let media = Sdf.Path(timeline).GetParentPath().AppendChild(Tf.Token(mediaName))
    if !stage.GetPrimAtPath(media).isValid { _ = stage.DefinePrim(media, Tf.Token("Scope")) }

    let taken = Set(stage.GetPrimAtPath(media).children.map(\.name.string))
    let path = media.AppendChild(Tf.Token(freshName(name(of: target) + "Clip", besides: taken)))
    let clip = stage.DefinePrim(path, Tf.Token("Xform"))
    let samples = times.map { ($0, Kraken.SceneEdit.localTransform(prim, at: $0)) }
    guard clip.isValid,
          Kraken.SceneEdit.writeTransforms(stage, path.string, samples),
          let made = source(of: clip)
    else { throw Failure(description: "No clip could be made from \(name(of: target))") }

    return made
  }
}
