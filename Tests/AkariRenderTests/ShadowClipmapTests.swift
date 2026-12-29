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
@testable import AkariCore
@testable import AkariRender

@Suite("ShadowAtlas clipmap")
struct ShadowClipmapTests
{
  private typealias Atlas = Akari.ShadowAtlas
  private typealias Bounds = (min: SIMD3<Float>, max: SIMD3<Float>)

  private static let straightDown = SIMD3<Float>(0, -1, 0)
  private static let slanted = SIMD3<Float>(0.3, -0.8, 0.2)
  private static let tiles = Float(Atlas.tilemapRes)

  private static func cube(_ half: Float) -> Bounds
  {
    (min: SIMD3(repeating: -half), max: SIMD3(repeating: half))
  }

  private static func camera(at position: SIMD3<Float>,
                             metersPerUnit: Float = 1) -> Akari.Camera
  {
    Akari.Camera(view: Akari.Matrix4.translation(-position),
                 projection: Akari.Matrix4.identity,
                 metersPerUnit: metersPerUnit)
  }

  private static func camera(eye: SIMD3<Float>,
                             target: SIMD3<Float>) -> Akari.Camera
  {
    Akari.Camera(view: Akari.Matrix4.lookAt(eye: eye,
                                            target: target,
                                            up: SIMD3(0, 1, 0)),
                 projection: Akari.Matrix4.identity)
  }

  /// Fits the sun's levels to a scene, finest first.
  private static func levels(_ camera: Akari.Camera,
                             light: SIMD3<Float> = straightDown,
                             scene: Bounds = cube(500),
                             sunRadius: Float = 0,
                             levelBias: Int = 0) -> [Atlas.Cascade]
  {
    Atlas.fitScene(camera: camera,
                   lightDirection: light,
                   sceneCorners: Atlas.sceneCorners(scene),
                   sunRadius: sunRadius,
                   levelBias: levelBias).cascades
  }

  private static func tileSize(_ level: Atlas.Cascade) -> Float
  {
    2 * level.splitFar / tiles
  }

  private static func holds(_ level: Atlas.Cascade,
                            _ point: SIMD3<Float>) -> Bool
  {
    let p = level.viewProjection.transform(point)
    return abs(p.x) <= 1.0001
      && abs(p.y) <= 1.0001
      && abs(p.z) <= 1.0001
  }

  private static func rotationPart(_ m: Akari.Matrix4) -> [Float]
  {
    (0 ..< 3).flatMap { c in (0 ..< 3).map { r in m[c, r] } }
  }

  /// The level the shaders pick for a point this far from the camera.
  private static func pick(_ distance: Float,
                           _ levels: [Atlas.Cascade]) -> Int
  {
    let narrowing = tiles / (tiles - 1.0001)
    let lod = Int32(ceil(log2(distance * narrowing * 2)))
    let first = levels[0].absoluteLevel
    let last = levels[levels.count - 1].absoluteLevel
    return Int(min(max(lod, first), last) - first)
  }

  @Test("each level covers a power of two, twice as much as the one before it")
  func coverageIsAbsolutePowerOfTwo()
  {
    let levels = Self.levels(Self.camera(at: SIMD3(0, 0, 2000)))
    #expect(levels.count > 1)

    for level in levels
    {
      #expect(2 * level.splitFar == Atlas.coverageGet(Int(level.absoluteLevel)))
    }
    for (fine, coarse) in zip(levels, levels.dropFirst())
    {
      #expect(coarse.absoluteLevel == fine.absoluteLevel + 1)
    }
  }

  @Test("the coarsest level holds the whole scene, wherever the scene and the camera are")
  func coarsestLevelHoldsTheWholeScene() throws
  {
    let scenes: [Bounds] = [
      Self.cube(1),
      Self.cube(50),
      Self.cube(512),
      (min: SIMD3(2000, -10, 300), max: SIMD3(2600, 80, 900)),
    ]
    for scene in scenes
    {
      for light in [Self.straightDown, Self.slanted]
      {
        for position in [
          SIMD3<Float>(0, 2, 0),
          SIMD3<Float>(0, 0, 50000),
        ]
        {
          let levels = Self.levels(Self.camera(at: position),
                                   light: light,
                                   scene: scene)
          let coarsest = try #require(levels.last)
          for corner in Atlas.sceneCorners(scene)
          {
            #expect(Self.holds(coarsest, corner))
          }
        }
      }
    }
  }

  @Test("an empty scene gets no levels")
  func emptySceneHasNoLevels()
  {
    let fit = Atlas.fitScene(camera: Self.camera(at: .zero),
                             lightDirection: Self.straightDown,
                             sceneCorners: [],
                             sunRadius: 0,
                             levelBias: 0)
    #expect(fit.cascades.isEmpty)
  }

  @Test("the finest level stays sharp in meters, whatever units the scene is in")
  func finestLevelIsSharpInMeters()
  {
    for metersPerUnit: Float in [1, 0.01]
    {
      let camera = Self.camera(at: .zero, metersPerUnit: metersPerUnit)
      let levels = Self.levels(camera, scene: Self.cube(500 / metersPerUnit))
      let coverage = 2 * levels[0].splitFar * metersPerUnit
      #expect(coverage <= Atlas.finestCoverage)
      #expect(coverage > Atlas.finestCoverage / 2)
    }
  }

  @Test("a huge scene drops its finest levels and keeps the one that holds it all")
  func levelsNeverPassTheMost()
  {
    let scene = Self.cube(1_000_000)
    let levels = Self.levels(Self.camera(at: .zero, metersPerUnit: 1000), scene: scene)
    #expect(levels.count == Int(ShadowSettings.maxLevels))

    let coarsest = levels[levels.count - 1]
    #expect(Atlas.sceneCorners(scene).allSatisfy { Self.holds(coarsest, $0) })
  }

  @Test("the levels don't depend on how far the camera is from the scene")
  func reachIsIndependentOfCameraToSceneDistance()
  {
    let near = Self.levels(Self.camera(at: SIMD3(0, 0, 200)), scene: Self.cube(50))
    let far = Self.levels(Self.camera(at: SIMD3(0, 0, 50000)), scene: Self.cube(50))
    #expect(!near.isEmpty)
    #expect(near.map(\.absoluteLevel) == far.map(\.absoluteLevel))
  }

  @Test("turning the camera in place doesn't move the levels")
  func centeringFollowsPositionOnlyNotViewDirection()
  {
    // no level's tiles have an edge near this spot, so rounding can't tip it into the next one
    let position = SIMD3<Float>(1400.3, 300, 1397.3)
    let targets: [SIMD3<Float>] = [
      SIMD3(0, 0, 0),
      SIMD3(500, 500, 500),
      SIMD3(-2000, 1000, 300),
      SIMD3(1400, 300, 0),
    ]
    let all = targets.map { Self.levels(Self.camera(eye: position, target: $0)) }
    #expect(!all[0].isEmpty)

    for levels in all
    {
      #expect(levels.map(\.view.m) == all[0].map(\.view.m))
    }
  }

  @Test("a level bias makes every level that much coarser")
  func lodBiasShiftsTheActiveRange()
  {
    let camera = Self.camera(at: SIMD3(0, 0, 2000))
    let base = Self.levels(camera)
    let biased = Self.levels(camera, levelBias: 2)
    #expect(!base.isEmpty)
    #expect(biased.map(\.absoluteLevel) == base.map { $0.absoluteLevel + 2 })
  }

  @Test("a wide sun starts at a level whose tiles can hold its soft edges")
  func wideSunStartsCoarser()
  {
    let camera = Self.camera(at: .zero)
    let sharp = Self.levels(camera)
    let sunRadius: Float = 0.1
    let soft = Self.levels(camera, sunRadius: sunRadius)

    let edge = tan(sunRadius) * Atlas.softenedHeight
    #expect(soft[0].absoluteLevel > sharp[0].absoluteLevel)
    #expect(Self.tileSize(soft[0]) * Float(Atlas.penumbraTiles) >= edge)
    #expect(soft.last?.absoluteLevel == sharp.last?.absoluteLevel)
  }

  @Test("the directional LOD0 flat-index block is exactly tilemapRes x tilemapRes and matches the shaders' tile.y * tilemapRes + tile.x")
  func directionalLod0FlatIndexBlockCoverage()
  {
    let res = Atlas.tilemapRes
    #expect(res == 32)

    var seen = Set<Int>()
    for y in 0 ..< res
    {
      for x in 0 ..< res
      {
        let flat = Atlas.flatIndex(tileX: x,
                                   tileY: y,
                                   lod: 0)
        #expect(flat == y * res + x)
        seen.insert(flat)
      }
    }
    #expect(seen == Set(0 ..< (res * res)))
    #expect(Atlas.tilesPerTilemap >= res * res)

    for flat in 0 ..< Atlas.tilesPerTilemap
    {
      let (lod, x, y) = Atlas.decodeFlatIndex(flat)
      #expect(Atlas.flatIndex(tileX: x,
                              tileY: y,
                              lod: lod) == flat)
      #expect(lod == 0 ? flat < res * res : flat >= res * res)
    }
  }

  @Test("the same inputs always give the same levels, bit for bit")
  func deterministic()
  {
    let camera = Self.camera(at: SIMD3(120, 30, -70))
    let a = Self.levels(camera,
                        light: Self.slanted,
                        scene: Self.cube(50))
    let b = Self.levels(camera,
                        light: Self.slanted,
                        scene: Self.cube(50))

    #expect(!a.isEmpty)
    #expect(a.map(\.key) == b.map(\.key))
    #expect(a.map(\.view.m) == b.map(\.view.m))
    #expect(a.map(\.viewProjection.m) == b.map(\.viewProjection.m))
  }

  @Test("a level holds still under a small camera move, and follows a large one")
  func pageSnapStability()
  {
    let base = SIMD3<Float>(10000, 5, 10000)
    let start = Self.levels(Self.camera(at: base))[0]
    let step = Self.tileSize(start)

    let nudged = Self.levels(Self.camera(at: base + SIMD3(step * 0.01, 0, 0)))[0]
    #expect(nudged.view.m == start.view.m)

    let moved = Self.levels(Self.camera(at: base + SIMD3(step * 3, 0, 0)))[0]
    #expect(moved.view.m != start.view.m)
  }

  @Test("moving the camera keeps a level's rotation, and turning the light changes it")
  func recenterShiftsTranslationOnlyRelightChangesRotation()
  {
    let base = SIMD3<Float>(10000, 5, 10000)
    let start = Self.levels(Self.camera(at: base))[0]
    let step = Self.tileSize(start)

    let moved = Self.levels(Self.camera(at: base + SIMD3(step, 0, 0)))[0]
    #expect(moved.key != start.key)
    #expect(Self.rotationPart(moved.view) == Self.rotationPart(start.view))

    let relit = Self.levels(Self.camera(at: base), light: SIMD3(0.3, -0.9, 0.1))[0]
    #expect(Self.rotationPart(relit.view) != Self.rotationPart(start.view))
  }

  @Test("every point of the scene is inside the level the shaders pick for it")
  func pickedLevelHoldsItsPoint()
  {
    let eye = SIMD3<Float>(100.3, 20, -70.7)
    let levels = Self.levels(Self.camera(at: eye))
    let directions: [SIMD3<Float>] = [
      SIMD3(1, 0, 0),
      SIMD3(-1, 0, 0),
      SIMD3(0, 0, 1),
      SIMD3(0, 0, -1),
      SIMD3(0.6, 0, 0.8),
    ]
    var picked = Set<Int>()
    for direction in directions
    {
      var distance: Float = 0.25
      while true
      {
        let point = eye + direction * distance
        guard abs(point.x) <= 500, abs(point.z) <= 500 else { break }

        let index = Self.pick(distance, levels)
        #expect(Self.holds(levels[index], point), "\(distance) away in level \(index)")
        picked.insert(index)
        distance *= 1.1
      }
    }
    #expect(picked.count > 1)
  }

  @Test("every level is snapped to whole tiles of the finer one inside it")
  func adjacentLevelGridsDifferByWholeFineTiles()
  {
    let levels = Self.levels(Self.camera(at: SIMD3(1400, 300, 1400)))
    #expect(levels.count > 1)

    for (fine, coarse) in zip(levels, levels.dropFirst())
    {
      let tile = Self.tileSize(fine)
      for axis in 12 ... 13
      {
        let apart = (coarse.view.m[axis] - fine.view.m[axis]) / tile
        #expect(abs(apart.rounded() - apart) < 1e-3, "level \(coarse.absoluteLevel) is \(apart) tiles off")
      }
    }
  }

  /// The grid offset decides which pages move where when the camera does.
  @Test("a level's grid offset matches the snap in its view")
  func gridOffsetMatchesViewTranslation()
  {
    let levels = Self.levels(Self.camera(at: SIMD3(1400, 300, 1400)))
    #expect(!levels.isEmpty)

    for level in levels
    {
      let tile = Self.tileSize(level)
      let x = Float(level.gridOffsetX) * tile + level.view.m[12]
      let y = Float(level.gridOffsetY) * tile + level.view.m[13]
      #expect(abs(x) < tile * 1e-4)
      #expect(abs(y) < tile * 1e-4)
    }
  }
}
