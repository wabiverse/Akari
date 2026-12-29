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
import LabGL
import OpenUSDKit

extension Akari.LabFXEngine
{
  /// Transparent materials, weighted blended over the resolve with refraction.
  struct Transparency
  {
    var passesActive = true

    /// Every glass pass starts on in the graph, so each is turned off the first frame it has nothing to do.
    var glassPassesActive: [Akari.LabFXEngine.Pass: Bool] = [:]

    /// This frame's glass lights, in the order the glass maps draw them.
    var glass: [Akari.LabFXEngine.GlassFrame] = []
    var glassTextures = Akari.LabFXEngine.GlassTextures()
    /// Each glass as a sphere and the light it lets through, which dims the sky light under it.
    var glassOccluders: GLuint = 0

    /// Each glass light's map matrix and light, with one row per tile. See `GlassAtlas.dataWidth`.
    var glassLights: GLuint = 0

    /// What each glass light's tile of the caustic atlas holds, keyed by its tile, so a tile is only drawn again when
    /// its glass map or the shadow pages its rays land on change.
    var causticTiles: [Int: Akari.LabFXEngine.CausticTile] = [:]

    /// The caustic tiles this frame clears, fades, traces and adds to, decided before the graph runs.
    var causticWork = Akari.LabFXEngine.CausticWork()

    /// Whether a tile the view can see still owes samples, either to finish or to refresh over pages that changed.
    var causticsPending = false

    /// Whether a still tile is waiting to trace a sample. This draws the glass maps again on the next frame so the
    /// sample reads maps drawn that same frame, just as each sample traced while the glass moves does.
    var causticsWantMaps = false

    /// Counts each time the glass maps are drawn from glass that is still assembling, since each of those starts every
    /// caustic tile over.
    var causticGeneration: UInt64 = 0

    /// Counts the frames a final render traced, so each of its samples shifts the ray grid to a new place.
    var causticFrame: UInt64 = 0

    /// The view and zoom the caustic tiles were last planned under, which tells them whether the camera is moving.
    var causticCamera: (view: Akari.Matrix4, zoom: SIMD2<Float>)?

    /// A hash of what the glass views are traced from, including the camera, so a still view knows to keep averaging
    /// them.
    var glassViewKey: UInt64 = 0

    /// How many frames the view has held still with glass in it.
    var stillGlass = 0

    /// The camera the gbuffer was drawn with, which tells us which local lights reach the view.
    var view: Akari.Matrix4 = .identity
    var projection: Akari.Matrix4 = .identity

    /// What the glass maps are drawn from. This excludes the camera, so moving the view keeps the existing maps.
    var glassMapKey: UInt64 = 0
    var glassMapsDrawn = false
    /// Whether the glass maps were drawn since the caustic trace last gathered their id ranges.
    var glassRangesStale = true
    var waterTime: Double = 0
  }

  /// The clear always runs, so motion blur never reads a transparent surface's motion from a past shot.
  static let transparencyPasses: [Pass] = [
    .transparent,
    .transparentComposite,
    .transparentApply,
  ]

  /// The timeline time in seconds that the water waves move with.
  public var waterTime: Double
  {
    get { transparency.waterTime }
    set { transparency.waterTime = newValue }
  }

  /// The index of refraction every transparent material uses.
  static let transparencyIOR: Float = 1.5

  /// A large, flat, transparent sheet like an ocean or a lake, which the composite shades as a plane at `level`.
  struct WaterPlane
  {
    var level: Float
    var lo: SIMD2<Float>
    var hi: SIMD2<Float>
    var color: SIMD3<Float>
    var roughness: Float
    var ior: Float = 1.33
    var detail = 0
    /// The cosine and sine of the sheet's heading on the ground. `lo` and `hi` are measured along it.
    var turn = SIMD2<Float>(1, 0)

    var footprint: Float
    {
      (hi.x - lo.x) * (hi.y - lo.y)
    }

    /// Returns a point on the ground measured along the sheet's heading.
    func local(_ ground: SIMD2<Float>) -> SIMD2<Float>
    {
      SIMD2(ground.x * turn.x + ground.y * turn.y, ground.y * turn.x - ground.x * turn.y)
    }

    /// The box the turned rectangle covers on the ground.
    var groundBox: (lo: SIMD2<Float>, hi: SIMD2<Float>)
    {
      let corners = [
        lo,
        SIMD2(hi.x, lo.y),
        hi,
        SIMD2(lo.x, hi.y),
      ].map
      {
        SIMD2($0.x * turn.x - $0.y * turn.y, $0.x * turn.y + $0.y * turn.x)
      }

      return (corners.reduce(corners[0], pointwiseMin), corners.reduce(corners[0], pointwiseMax))
    }

    /// How far the wind runs over the sheet, which is its width and is what the swell grows with.
    var fetch: Float
    {
      max(hi.x - lo.x, hi.y - lo.y)
    }
  }

  /// A mesh that passes as water and the plane it makes, kept so it can go back to being drawn.
  struct WaterSheet
  {
    var mesh: Akari.Geom.Recorder.RawMesh
    var plane: WaterPlane
    /// A sheet without a material is only water once something lies under it, so a floor stays a floor.
    var needsBed: Bool
  }

  /// The look of a sea without a material of its own, which is clear water that refracts and reflects.
  static let ocean: Pixar.HdAkariPxrSurface =
  {
    var surface = Pixar.HdAkariPxrSurface()
    surface.diffuseGain = 0
    surface.specularFresnelMode = 1
    surface.specularIor = Pixar.GfVec3f(1.33, 1.33, 1.33)
    surface.specularRoughness = 0.02
    surface.reflectionGain = 1
    surface.refractionGain = 1
    surface.refractionColor = Pixar.GfVec3f(0.62, 0.86, 0.9)
    surface.glassIor = 1.33
    surface.glassRoughness = 0.02
    return surface
  }()

  /// Returns the water plane `mesh` makes, resting at the median height. It is nil unless the mesh is at least 20 m
  /// across with small waves.
  func waterSheet(_ mesh: Akari.Geom.Recorder.RawMesh) -> WaterSheet?
  {
    guard mesh.transparent
      || mesh.unbound,
      mesh.instances.isEmpty,
      var plane = waterPlane(mesh) else { return nil }

    if !mesh.transparent
    {
      let look = Pixar.HdAkariApproximatePxrSurface(Self.ocean)
      plane.color = SIMD3(look.color[0], look.color[1], look.color[2])
      plane.roughness = look.roughness
      plane.ior = Self.ocean.glassIor
    }

    return WaterSheet(mesh: mesh,
                      plane: plane,
                      needsBed: !mesh.transparent)
  }

  /// Returns a mesh's corners in world space, along the ground and then up.
  func worldBounds(_ mesh: Akari.Geom.Recorder.RawMesh) -> (lo: SIMD3<Float>, hi: SIMD3<Float>)
  {
    var b = [Float](repeating: 0, count: 6)
    b.withUnsafeMutableBufferPointer { Pixar.HdAkariPointsBounds(mesh.points, $0.baseAddress!) }

    let m = mesh.worldMatrix
    let up = stageIsZUp ? 2 : 1
    let across1 = stageIsZUp ? 1 : 2
    var lo = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
    var hi = -lo
    for corner in 0 ..< 8
    {
      let x = b[corner & 1 == 0 ? 0 : 3]
      let y = b[corner & 2 == 0 ? 1 : 4]
      let z = b[corner & 4 == 0 ? 2 : 5]
      let world = SIMD3(m[0] * x + m[4] * y + m[8] * z + m[12],
                        m[1] * x + m[5] * y + m[9] * z + m[13],
                        m[2] * x + m[6] * y + m[10] * z + m[14])
      let flat = SIMD3(world[0], world[across1], world[up])
      lo = pointwiseMin(lo, flat)
      hi = pointwiseMax(hi, flat)
    }

    return (lo, hi)
  }

  /// Returns whether the ground dips at least half a meter under `plane` across half its width, which marks a sea floor
  /// rather than a floor.
  func hasBed(_ plane: WaterPlane,
              except key: UInt64) -> Bool
  {
    let across = max(plane.hi.x - plane.lo.x, plane.hi.y - plane.lo.y)
    let depth = 0.5 / max(stageMetersPerUnit, 1e-6)
    let box = plane.groundBox
    var lo = SIMD2<Float>(repeating: .greatestFiniteMagnitude)
    var hi = -lo

    // A dome or a backdrop wrapping the scene sinks as far as it is wide, while sea floors are shallow next to their
    // sea.
    for (other, bed) in waterBeds where other != key
    {
      let inside = bed.lo.x <= box.hi.x
        && box.lo.x <= bed.hi.x
        && bed.lo.y <= box.hi.y
        && box.lo.y <= bed.hi.y
      let sinks = bed.lo.z <= plane.level - depth && plane.level - bed.lo.z <= across * 0.25
      guard inside, sinks else { continue }

      // A wall that reaches through a floor is wide but thin, and only ground lies under a sea.
      let from = SIMD2(max(bed.lo.x, box.lo.x), max(bed.lo.y, box.lo.y))
      let to = SIMD2(min(bed.hi.x, box.hi.x), min(bed.hi.y, box.hi.y))
      guard (to - from).min() >= across * 0.05 else { continue }

      lo = pointwiseMin(lo, from)
      hi = pointwiseMax(hi, to)
    }

    return max(hi.x - lo.x, hi.y - lo.y) >= across * 0.5
  }

  /// Returns the plane a flat sheet makes, before what it is made of is looked at.
  private func waterPlane(_ mesh: Akari.Geom.Recorder.RawMesh) -> WaterPlane?
  {
    var sample = [Float](repeating: 0, count: 65536 * 3)
    let count = sample.withUnsafeMutableBufferPointer { Pixar.HdAkariPointsSample(mesh.points, $0.baseAddress!, 65536) }
    guard count > 2 else { return nil }

    let matrix = mesh.worldMatrix
    let up = stageIsZUp ? 2 : 1
    let across0 = 0
    let across1 = stageIsZUp ? 1 : 2

    // The sheet is measured along its own heading, so a turned sea is still a rectangle.
    var sheet = WaterPlane(level: 0, lo: .zero, hi: .zero, color: .zero, roughness: 0)
    let heading = SIMD2(matrix[across0], matrix[across1])
    let length = (heading * heading).sum().squareRoot()
    if length > 1e-6 { sheet.turn = heading / length }

    var lo = SIMD2<Float>(repeating: .greatestFiniteMagnitude)
    var hi = -lo
    var heights = [Float](repeating: 0, count: count)
    for index in 0 ..< count
    {
      let local = SIMD3(sample[index * 3], sample[index * 3 + 1], sample[index * 3 + 2])
      let world = SIMD3(matrix[0] * local.x + matrix[4] * local.y + matrix[8] * local.z + matrix[12],
                        matrix[1] * local.x + matrix[5] * local.y + matrix[9] * local.z + matrix[13],
                        matrix[2] * local.x + matrix[6] * local.y + matrix[10] * local.z + matrix[14])
      let along = sheet.local(SIMD2(world[across0], world[across1]))
      lo = pointwiseMin(lo, along)
      hi = pointwiseMax(hi, along)
      heights[index] = world[up]
    }

    heights.sort()
    let across = max(hi.x - lo.x, hi.y - lo.y)
    let swell = heights[count * 19 / 20] - heights[count / 20]
    guard across * stageMetersPerUnit >= 20, swell <= across * 0.02 else { return nil }

    // The composite shades the whole rectangle, so a winding river or a pond in a big box is not a plane.
    let footprint = (hi.x - lo.x) * (hi.y - lo.y)
    guard footprint > 0,
          waterCoverage(mesh,
                        across: (across0, across1)) >= footprint * 0.9 else { return nil }

    return WaterPlane(level: heights[count / 2],
                      lo: lo,
                      hi: hi,
                      color: mesh.color,
                      roughness: mesh.roughness,
                      detail: mesh.points.size(),
                      turn: sheet.turn)
  }

  /// Returns the area `mesh` covers seen from above, using up to 65536 of its triangles.
  private func waterCoverage(_ mesh: Akari.Geom.Recorder.RawMesh,
                             across: (Int, Int)) -> Float
  {
    let count = mesh.points.size()
    let triangles = mesh.tris.size()
    guard triangles > 0 else { return 0 }

    let m = mesh.worldMatrix
    let stride = max(1, triangles / 65536)
    var area: Float = 0
    for index in Swift.stride(from: 0,
                              to: triangles,
                              by: stride)
    {
      let tri = mesh.tris[index]
      let corners = [
        Int(tri[0]),
        Int(tri[1]),
        Int(tri[2]),
      ]
      guard corners.allSatisfy({ $0 >= 0 && $0 < count }) else { continue }

      let flat = corners.map
      { corner -> SIMD2<Float> in
        let p = mesh.points[corner]
        let world = SIMD3(m[0] * p[0] + m[4] * p[1] + m[8] * p[2] + m[12],
                          m[1] * p[0] + m[5] * p[1] + m[9] * p[2] + m[13],
                          m[2] * p[0] + m[6] * p[1] + m[10] * p[2] + m[14])
        return SIMD2(world[across.0], world[across.1])
      }

      let a = flat[1] - flat[0]
      let b = flat[2] - flat[0]
      area += abs(a.x * b.y - a.y * b.x) * 0.5
    }

    return area * Float(stride)
  }

  func applyTransparency(projection: Akari.Matrix4,
                         view: Akari.Matrix4)
  {
    transparency.view = view
    transparency.projection = projection

    let active = !geometry.flags.transparent.isEmpty || water != nil
    if active != transparency.passesActive
    {
      setPasses(Self.transparencyPasses, active: active)
      transparency.passesActive = active
    }

    setVector(.transparency, SIMD4(stageMetersPerUnit,
                                   Self.transparencyIOR,
                                   0.6,
                                   Float(projection[1, 1])))

    let plane = water ?? WaterPlane(level: 0, lo: .zero, hi: .zero, color: .zero, roughness: 0)
    setVector(.water, SIMD4(plane.level,
                            water == nil ? 0 : 1,
                            plane.ior,
                            plane.roughness))
    setVector(.waterColor, SIMD4(plane.color, stageMetersPerUnit))
    setVector(.waterBounds, SIMD4(plane.lo.x,
                                  plane.lo.y,
                                  plane.hi.x,
                                  plane.hi.y))
    setVector(.waterTurn, SIMD4(plane.turn.x,
                                plane.turn.y,
                                0,
                                0))
    setVector(.waterWaves, SIMD4(Float(transparency.waterTime.truncatingRemainder(dividingBy: 3600)),
                                 0,
                                 causticLightSample == nil ? 0 : 1,
                                 plane.fetch * stageMetersPerUnit))
    setMatrix(.waterView, view)
    setMatrix(.waterInvView, view.inverse())
  }
}
