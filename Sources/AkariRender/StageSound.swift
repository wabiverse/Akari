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
import HydraKit

public extension Akari
{
  /// A sound on the stage, as its SpatialAudio prim holds it.
  struct StageSound: Equatable, Sendable
  {
    public let path: String
    /// The sound file on this machine, or empty for none.
    public var file = ""
    /// Whether it is heard from where the prim stands. Music and other sounds that surround the camera aren't.
    public var isSpatial = true
    public var timing = SoundTiming()

    /// How it is heard at one moment.
    struct Voice
    {
      var gain: Float = 0
      /// Where it is, in meters along the stage's own axes.
      var place = SIMD3<Float>.zero
      /// How close it is heard at its full loudness, in meters.
      var reach = Float(SoundFalloff.reach)
    }

    /// Where the camera hears from, in meters along the stage's own axes.
    struct Ears
    {
      var place = SIMD3<Float>.zero
      var forward = SIMD3<Float>(0, 0, -1)
      var up = SIMD3<Float>(0, 1, 0)
    }
  }
}

// MARK: reading

public extension Akari.StageSound
{
  /// The sound a prim holds, or nil when it holds none.
  init?(_ prim: UsdPrim)
  {
    guard prim.typeName == UsdMedia.SpatialAudio.schemaType else { return nil }

    let sound = UsdMedia.SpatialAudio(prim)
    path = prim.GetPath().string
    file = sound.filePath.file
    isSpatial = sound.auralMode != .nonSpatial
    timing.mode = Akari.SoundTiming.Mode(rawValue: sound.playbackMode.token.string) ?? .onceFromStart
    timing.start = sound.startTime.GetValue()
    timing.end = sound.endTime.GetValue()
    timing.mediaOffset = sound.mediaOffset
  }

  /// Every sound on the stage that has a file.
  static func read(_ stage: UsdStage) -> [Self]
  {
    stage.traverse().compactMap { Self($0) }.filter { !$0.file.isEmpty }
  }
}

extension Akari.StageSound
{
  /// How each of these sounds is heard at a time, in their order.
  static func voices(_ sounds: [Self],
                     on stage: UsdStage,
                     at time: Double,
                     in range: ClosedRange<Double>) -> [Voice]
  {
    let meters = UsdGeom.getMetersPerUnit(for: stage)
    var places = Pixar.UsdGeomXformCache(Pixar.UsdTimeCode(time))

    return sounds.map
    { sound in
      var voice = Voice()
      let prim = stage.GetPrimAtPath(Sdf.Path(sound.path))
      guard prim.IsValid(), prim.IsActive(), time < sound.timing.span(in: range).last else { return voice }

      voice.gain = Float(max(UsdMedia.SpatialAudio(prim).at(time).gain, 0))
      guard sound.isSpatial else { return voice }

      let place = places.GetLocalToWorldTransform(prim).ExtractTranslation()
      voice.place = SIMD3(Float(place[0] * meters),
                          Float(place[1] * meters),
                          Float(place[2] * meters))
      voice.reach = prim.at(time).akari.audio.reach ?? voice.reach
      return voice
    }
  }
}

extension Akari.StageSound.Ears
{
  /// The ears of a camera, from its world to view matrix.
  init(view: Akari.Matrix4,
       metersPerUnit: Double)
  {
    let world = view.inverse()
    let eye = world.transform(.zero)
    place = eye * Float(metersPerUnit)
    forward = Akari.Math.unit(world.transform(SIMD3(0, 0, -1)) - eye)
    up = Akari.Math.unit(world.transform(SIMD3(0, 1, 0)) - eye)
  }

  /// The ears of a camera on the stage.
  init(_ camera: Gf.Camera,
       metersPerUnit: Double)
  {
    let world = camera.transform
    let eye = world.ExtractTranslation()
    let ahead = world.TransformDir(Pixar.GfVec3d(0, 0, -1))
    let above = world.TransformDir(Pixar.GfVec3d(0, 1, 0))
    place = SIMD3(Float(eye[0] * metersPerUnit),
                  Float(eye[1] * metersPerUnit),
                  Float(eye[2] * metersPerUnit))
    forward = Akari.Math.unit(SIMD3(Float(ahead[0]), Float(ahead[1]), Float(ahead[2])))
    up = Akari.Math.unit(SIMD3(Float(above[0]), Float(above[1]), Float(above[2])))
  }
}

extension Sdf.AssetPath
{
  /// The file on this machine that an asset was found at, or the path as it was written when it wasn't found.
  var file: String
  {
    #if compiler(>=6.4)
      let found = String(GetResolvedPathConsuming())
      let authored = String(GetAssetPathConsuming())
    #else
      let found = String(GetResolvedPath())
      let authored = String(GetAssetPath())
    #endif
    return found.isEmpty ? authored : found
  }
}
