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

extension Akari.ShadowAtlas
{
  /// One cube face's view and projection for a point light.
  struct PunctualFace
  {
    var view: Akari.Matrix4
    var projection: Akari.Matrix4
    var viewProjection: Akari.Matrix4
    var faceIndex: Int32
    /// The face's clip planes, for the lookup's linear depth.
    var near: Float
    var far: Float
  }

  static let punctualFaceRotations: [Akari.Matrix4] = [
    Akari.Matrix4([
      1,
      0,
      0,
      0,
      0,
      1,
      0,
      0,
      0,
      0,
      1,
      0,
      0,
      0,
      0,
      1,
    ]),
    Akari.Matrix4([
      0,
      0,
      -1,
      0,
      -1,
      0,
      0,
      0,
      0,
      1,
      0,
      0,
      0,
      0,
      0,
      1,
    ]),
    Akari.Matrix4([
      0,
      0,
      1,
      0,
      1,
      0,
      0,
      0,
      0,
      1,
      0,
      0,
      0,
      0,
      0,
      1,
    ]),
    Akari.Matrix4([
      1,
      0,
      0,
      0,
      0,
      0,
      -1,
      0,
      0,
      1,
      0,
      0,
      0,
      0,
      0,
      1,
    ]),
    Akari.Matrix4([
      -1,
      0,
      0,
      0,
      0,
      0,
      1,
      0,
      0,
      1,
      0,
      0,
      0,
      0,
      0,
      1,
    ]),
    Akari.Matrix4([
      1,
      0,
      0,
      0,
      0,
      -1,
      0,
      0,
      0,
      0,
      -1,
      0,
      0,
      0,
      0,
      1,
    ]),
  ]

  static func fitPunctual(lightPosition: SIMD3<Float>,
                          near: Float,
                          far: Float) -> [PunctualFace]
  {
    guard
      near > 1e-6,
      far > near
    else { return [] }

    let objectMat = Akari.Matrix4.translation(lightPosition)
    let inverseObjectMat = objectMat.inverse()
    let projectionMatrix = Akari.Matrix4.perspective(left: -near,
                                                     right: near,
                                                     bottom: -near,
                                                     top: near,
                                                     near: near,
                                                     far: far)

    return (0 ..< 6).map
    { face in
      let view = Self.punctualFaceRotations[face] * inverseObjectMat
      let viewProjection = projectionMatrix * view
      return PunctualFace(view: view,
                          projection: projectionMatrix,
                          viewProjection: viewProjection,
                          faceIndex: Int32(face),
                          near: near,
                          far: far)
    }
  }

  /// One cascade or clipmap level's light transform.
  struct Cascade
  {
    var view: Akari.Matrix4
    var projection: Akari.Matrix4
    var viewProjection: Akari.Matrix4
    var splitFar: Float
    var key: UInt64
    var absoluteLevel: Int32 = 0
    /// This slice's absolute integer tile grid position.
    var gridOffsetX: Int32 = 0
    var gridOffsetY: Int32 = 0

    var tileOffset: SIMD2<Float> = .zero
    var depthOffset: Float = 0
    var zScale: Float = 0
    var zBias: Float = 0
  }

  struct DirectionalFit
  {
    var cascades: [Cascade]
    var rotation: Akari.Matrix4
    var eyeToLightRotation: Akari.Matrix4 = .identity
    var refOffset: SIMD3<Float> = .zero
    var isClipmap: Bool
  }

  /// Returns the coverage of a whole tilemap at `level`, in world units.
  static func coverageGet(_ level: Int) -> Float
  {
    exp2(Float(level))
  }

  static func quantize(_ direction: SIMD3<Float>) -> SIMD3<Float>
  {
    let quantStep: Float = 1.0 / 65536.0
    return SIMD3((direction.x / quantStep).rounded() * quantStep,
                 (direction.y / quantStep).rounded() * quantStep,
                 (direction.z / quantStep).rounded() * quantStep)
  }

  /// How much of the scene the sun's finest level covers, in meters, which leaves its texels 4 millimeters wide.
  static let finestCoverage: Float = 32

  /// How high above the ground, in meters, something can hang and still throw as soft a shadow as the sun is wide. A
  /// shadow's edge reaches no more than `penumbraTiles` tiles out, so a very wide sun gets larger ones.
  static let softenedHeight: Float = 60

  /// One level over the whole scene, centered on its bounds as the light sees them, with finer ones inside it around
  /// the camera. A single level stretched over a castle and its valley has texels wider than an arm.
  static func fitScene(camera: Akari.Camera,
                       lightDirection: SIMD3<Float>,
                       sceneCorners: [SIMD3<Float>],
                       sunRadius: Float,
                       levelBias: Int) -> DirectionalFit
  {
    let travel = Akari.Matrix.normalize(-quantize(lightDirection))
    let up = abs(travel.y) > 0.99 ? SIMD3<Float>(0, 0, 1) : SIMD3<Float>(0, 1, 0)
    let rotation = Akari.Matrix4.lookAt(eye: .zero,
                                        target: travel,
                                        up: up)
    guard
      !sceneCorners.isEmpty,
      let (sceneNear, sceneFar) = lightDepthRange(sceneCorners, rotation: rotation)
    else
    {
      return DirectionalFit(cascades: [],
                            rotation: rotation,
                            isClipmap: true)
    }

    var lightMin = SIMD2<Float>(repeating: .greatestFiniteMagnitude)
    var lightMax = SIMD2<Float>(repeating: -.greatestFiniteMagnitude)
    for corner in sceneCorners
    {
      let p = rotation.transform(corner)
      lightMin = pointwiseMin(lightMin, SIMD2(p.x, p.y))
      lightMax = pointwiseMax(lightMax, SIMD2(p.x, p.y))
    }

    // The center snaps to a tile, so the level is a tile wider than the scene on each side.
    let extent = max(lightMax.x - lightMin.x, lightMax.y - lightMin.y, 1e-3)
    var level = Int(ceil(log2(extent)))
    if extent + 2 * coverageGet(level) / Float(tilemapRes) > coverageGet(level) { level += 1 }
    level += max(levelBias, 0)

    let margin = max((sceneFar - sceneNear) * 0.01, 1)
    let eyeDepth = sceneFar + margin
    let depthFar = sceneFar - sceneNear + 2 * margin
    let inverseView = camera.view.inverse()
    let cameraLight = rotation.transform(inverseView.transform(.zero))

    // a softer sun reaches farther out, so it starts at a level whose tiles are wide enough to hold its edges
    let softness = tan(min(sunRadius, 0.5)) * softenedHeight * Float(tilemapRes) / Float(penumbraTiles)
    let sharpest = Int(floor(log2(camera.world(meters: finestCoverage)))) + max(levelBias, 0)
    let softest = Int(ceil(log2(camera.world(meters: max(softness, 1e-3)))))
    let finest = max(sharpest, softest)
    let first = max(min(finest, level), level - Int(ShadowSettings.maxLevels) + 1)
    let cascades = (first ... level).map
    { next in
      clipmapLevel(next,
                   around: next == level ? (lightMin + lightMax) / 2 : SIMD2(cameraLight.x, cameraLight.y),
                   cameraLight: cameraLight,
                   rotation: rotation,
                   eyeDepth: eyeDepth,
                   margin: margin,
                   depthFar: depthFar)
    }

    return DirectionalFit(cascades: cascades,
                          rotation: rotation,
                          eyeToLightRotation: rotation * inverseView,
                          refOffset: .zero,
                          isClipmap: true)
  }

  /// The scene's depth along the light, snapped to an eighth of its power of two extent so it holds still.
  private static func lightDepthRange(_ sceneCorners: [SIMD3<Float>],
                                      rotation: Akari.Matrix4) -> (Float, Float)?
  {
    var sceneNear = Float.greatestFiniteMagnitude
    var sceneFar = -Float.greatestFiniteMagnitude
    for p in sceneCorners
    {
      let lp = rotation.transform(p)
      sceneNear = min(sceneNear, lp.z)
      sceneFar = max(sceneFar, lp.z)
    }

    guard sceneFar > sceneNear else { return nil }

    let depthStep = exp2(ceil(log2(max(sceneFar - sceneNear, 1)))) / 8
    sceneNear = (sceneNear / depthStep).rounded(.down) * depthStep
    sceneFar = (sceneFar / depthStep).rounded(.up) * depthStep

    return (sceneNear, sceneFar)
  }

  /// One clipmap level, which is a light view 2^level across, snapped to its own tiles around a light space center. The
  /// lookup rotates eye positions into light space without moving them, so its offsets are taken from the camera.
  private static func clipmapLevel(_ level: Int,
                                   around sceneCenter: SIMD2<Float>,
                                   cameraLight: SIMD3<Float>,
                                   rotation: Akari.Matrix4,
                                   eyeDepth: Float,
                                   margin: Float,
                                   depthFar: Float) -> Cascade
  {
    let radius = exp2(Float(level)) / 2

    let tileSize = 2 * radius / Float(Self.tilemapRes)
    let gridX = (sceneCenter.x / tileSize).rounded()
    let gridY = (sceneCenter.y / tileSize).rounded()
    let center = SIMD2<Float>(gridX * tileSize, gridY * tileSize)

    let tileOffset = SIMD2<Float>(cameraLight.x - center.x,
                                  cameraLight.y - center.y)
    let depthOffset = cameraLight.z - eyeDepth
    let zScale = -2 / (depthFar - margin)
    let zBias = -(depthFar + margin) / (depthFar - margin)

    let view = Akari.Matrix4.translation(SIMD3(-center.x, -center.y, -eyeDepth)) * rotation
    let projectionMatrix = Akari.Matrix4.ortho(left: -radius,
                                               right: radius,
                                               bottom: -radius,
                                               top: radius,
                                               near: margin,
                                               far: depthFar)
    let viewProjection = projectionMatrix * view

    return Cascade(view: view,
                   projection: projectionMatrix,
                   viewProjection: viewProjection,
                   splitFar: radius,
                   key: Self.fingerprint(viewProjection),
                   absoluteLevel: Int32(level),
                   gridOffsetX: Self.gridCoordinate(gridX),
                   gridOffsetY: Self.gridCoordinate(gridY),
                   tileOffset: tileOffset,
                   depthOffset: depthOffset,
                   zScale: zScale,
                   zBias: zBias)
  }

  static func sceneCorners(_ bounds: (min: SIMD3<Float>, max: SIMD3<Float>)) -> [SIMD3<Float>]
  {
    (0 ..< 8).map
    { i in
      SIMD3(i & 1 == 0 ? bounds.min.x : bounds.max.x,
            i & 2 == 0 ? bounds.min.y : bounds.max.y,
            i & 4 == 0 ? bounds.min.z : bounds.max.z)
    }
  }

  /// Returns a tile grid coordinate as Int32, clamped inside what float can represent.
  static func gridCoordinate(_ value: Float) -> Int32
  {
    guard value.isFinite else { return 0 }
    let bound = Float(1 << 30)
    return Int32(min(max(value, -bound), bound))
  }

  static func fingerprint(_ matrix: Akari.Matrix4) -> UInt64
  {
    var hasher = Hasher()
    withUnsafeBytes(of: matrix.simd) { hasher.combine(bytes: $0) }
    return UInt64(bitPattern: Int64(hasher.finalize()))
  }

  /// Fingerprints only the rotation part of a view matrix.
  static func rotationOnlyFingerprint(_ matrix: Akari.Matrix4) -> UInt64
  {
    var rotationOnly = matrix.simd
    rotationOnly.columns.3 = SIMD4(0,
                                   0,
                                   0,
                                   rotationOnly.columns.3.w)
    return fingerprint(Akari.Matrix4(rotationOnly))
  }
}
