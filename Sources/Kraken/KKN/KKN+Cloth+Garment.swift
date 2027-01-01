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
import Foundation
import HdAkari
import HydraKit
import LabAvatar
import LatticeUSD

extension Kraken.Cloth
{
  /// A mesh as it was before it drapes, with what was kept on it the last time.
  struct Start
  {
    var path: String
    var counts: [Int32]
    var indices: [Int32]
    /// Where its points are now, and where they were when it was cut.
    var points: [SIMD3<Double>]
    var cut: [SIMD3<Double>]
    /// The cut in the mesh's own space, for writing down with the garment.
    var ownCut: [SIMD3<Float>]
    /// Takes the world in meters into the mesh.
    var toMesh: Matrix
    var pins: [Int]
    var colliders: [String]
    var carrier: String?
    var settings: Settings
  }

  /// The solver of the garment that drapes, which only the cloth queue touches.
  final class Garment: @unchecked Sendable
  {
    let start: Start
    private let cloth: KawaiiCloth
    /// The solver's numbers for the bodies it rests on, by path.
    private var bodies: [String: Int] = [:]
    private var held: Set<Int> = []

    nonisolated init(_ start: Start)
    {
      self.start = start
      cloth = KawaiiCloth(points: start.cut,
                          counts: start.counts.map(Int.init),
                          indices: start.indices.map(Int.init),
                          fabric: start.settings.fabric)
      cloth.points = start.points
    }

    nonisolated var points: [SIMD3<Double>]
    {
      cloth.points
    }

    nonisolated func reset()
    {
      cloth.points = start.points
    }

    /// Moves the bodies it rests on, or swaps them when they are others than before.
    nonisolated func rest(on found: [Body])
    {
      guard Set(found.map(\.path)) == Set(bodies.keys)
      else
      {
        swap(for: found)
        return
      }

      for body in found
      {
        if let mesh = bodies[body.path] { cloth.moveMesh(mesh, points: body.points) }
      }
    }

    private nonisolated func swap(for found: [Body])
    {
      cloth.clearMeshes()
      bodies = [:]

      for body in found
      {
        bodies[body.path] = cloth.addMesh(points: body.points, corners: body.corners)
      }
    }

    /// Holds these points at these places, and lets go of every other.
    nonisolated func hold(_ places: [Int: SIMD3<Double>])
    {
      for point in held.subtracting(places.keys)
      {
        cloth.letGo(point)
      }

      for (point, place) in places
      {
        cloth.hold(point, at: place)
      }

      held = Set(places.keys)
    }

    /// Puts every point somewhere and leaves it still there.
    nonisolated func place(_ points: [SIMD3<Double>])
    {
      cloth.points = points
    }

    nonisolated func apply(_ settings: Settings,
                           at seconds: Double,
                           isZUp: Bool)
    {
      cloth.fabric = settings.fabric

      let fall = -9.81 * settings.gravity
      cloth.setGravity(isZUp ? SIMD3(0, 0, fall) : SIMD3(0, fall, 0))

      let push = settings.push(at: seconds)
      cloth.setWind(isZUp ? SIMD3(push.x, -push.z, push.y) : push)
    }

    /// Swings it over some time, a sixtieth of a second or less at once.
    nonisolated func swing(_ seconds: Double)
    {
      guard seconds > 0 else { return }

      let frames = max(Int((seconds * 60).rounded(.up)), 1)
      for _ in 0 ..< frames
      {
        cloth.step(seconds / Double(frames), steps: 3)
      }
    }
  }
}

// MARK: the stage

extension Kraken.Cloth.Start
{
  private typealias Cloth = Kraken.Cloth

  /// Reads a mesh to be draped.
  nonisolated init(_ stage: UsdStage,
                   _ path: String,
                   time: Double) throws(Kraken.Cloth.Refusal)
  {
    guard let prim = Kraken.SceneEdit.prim(stage, path), prim.isA(.mesh), !prim.IsInstanceProxy() else { throw .notMesh }
    guard !Kraken.Rigging.isBound(prim) else { throw .bound }

    let mesh = Kraken.Modifiers.cage(stage, path, time)
    guard mesh.valid, mesh.points.count >= 9, !mesh.counts.isEmpty else { throw .notMesh }

    var xforms = Pixar.UsdGeomXformCache(Pixar.UsdTimeCode(time))
    let toWorld = Cloth.scaled(xforms.GetLocalToWorldTransform(prim).simd, by: Cloth.meters(stage))
    func inWorld(_ point: SIMD3<Float>) -> SIMD3<Double>
    {
      Kraken.Rigging.place(SIMD3<Double>(point), toWorld)
    }

    let own = Cloth.triples(mesh.points)
    let kept: Akari.PointPlaces? = prim.akari.cloth.cut
    let ownCut = kept.flatMap { $0.places.count == own.count ? $0.places : nil } ?? own
    let pins: Akari.PointNumbers? = prim.akari.cloth.pins

    self.init(path: path,
              counts: mesh.counts,
              indices: mesh.indices,
              points: own.map(inWorld),
              cut: ownCut.map(inWorld),
              ownCut: ownCut,
              toMesh: Cloth.Pose.gf(toWorld).GetInverse().simd,
              pins: pins?.numbers.filter(own.indices.contains) ?? [],
              colliders: prim.akari.cloth.colliders.map(\.string),
              carrier: prim.akari.cloth.carrier.first?.string,
              settings: Cloth.Settings(of: prim))
  }

  /// Takes points in the world back into the mesh.
  nonisolated func own(_ points: [SIMD3<Double>]) -> [SIMD3<Float>]
  {
    points.map { SIMD3<Float>(Kraken.Rigging.place($0, toMesh)) }
  }

  /// Shows the garment as it hangs, without touching the scene that gets saved.
  nonisolated func show(_ points: [SIMD3<Double>],
                        on stage: UsdStage)
  {
    let prim = stage.GetPrimAtPath(Sdf.Path(path))
    guard prim.isValid else { return }

    let own = own(points)
    let places = Kraken.SceneEdit.vec3fArray(own)
    let normals = Kraken.SceneEdit.vec3fArray(normals(own))
    let always = Pixar.UsdTimeCode.Default()
    var mesh = Pixar.UsdGeomMesh(prim)

    var extent = Pixar.VtVec3fArray()
    let hasExtent = Pixar.UsdGeomPointBased.ComputeExtent(places, &extent)

    Kraken.Authoring.unrecorded
    {
      Kraken.Authoring.inSession(stage)
      {
        // hydra hears once about each step of the cloth and not once for every value of it
        USDChanges.batched
        {
          _ = mesh.GetPointsAttr().Set(places, always)
          _ = mesh.GetNormalsAttr().Set(normals, always)
          if hasExtent { _ = mesh.GetExtentAttr().Set(extent, always) }
          if mesh.GetNormalsInterpolation() != .vertex { _ = mesh.SetNormalsInterpolation(.vertex) }
        }
      }
    }
  }

  /// Takes the preview off again, leaving what the mesh's modifiers make of it.
  nonisolated static func uncover(_ path: String,
                                  on stage: UsdStage,
                                  at time: Double)
  {
    Kraken.Authoring.unrecorded
    {
      Kraken.Modifiers.clearSession(stage, path)
      Kraken.Modifiers.sync(stage, path, time)
    }
  }

  /// Writes the garment the way it hangs, with everything that drapes it again.
  nonisolated func keep(_ points: [SIMD3<Double>],
                        settings: Kraken.Cloth.Settings,
                        pins: [Int],
                        colliders: [String],
                        carrier: String?,
                        on stage: UsdStage)
  {
    _ = Kraken.SceneEdit.setMesh(stage,
                                 path,
                                 Cloth.flat(own(points)),
                                 counts,
                                 indices)

    let prim = stage.GetPrimAtPath(Sdf.Path(path))
    Kraken.Authoring.inDepartment(stage, for: Sdf.Path(path))
    {
      settings.write(on: prim)
      prim.akari.cloth.pins = Akari.PointNumbers(pins)
      prim.akari.cloth.cut = Akari.PointPlaces(ownCut)
      prim.akari.cloth.colliders = colliders.map { Sdf.Path($0) }
      prim.akari.cloth.carrier = carrier.map { [Sdf.Path($0)] } ?? []
    }
  }

  // MARK: shape

  /// One soft normal a point, quick enough for every frame.
  nonisolated func normals(_ points: [SIMD3<Float>]) -> [SIMD3<Float>]
  {
    var sums = [SIMD3<Float>](repeating: .zero, count: points.count)

    for face in faces where face.count >= 3
    {
      let first = points[Int(face[face.startIndex])]
      let fan = zip(face.dropFirst(), face.dropFirst(2)).reduce(SIMD3<Float>.zero)
      { sum, side in
        sum + Akari.Math.cross(points[Int(side.0)] - first, points[Int(side.1)] - first)
      }

      for point in face
      {
        sums[Int(point)] += fan
      }
    }

    return sums.map
    { sum in
      let length = Akari.Math.length(sum)
      return length > 0 ? sum / length : SIMD3(0, 1, 0)
    }
  }

  /// The points around each face.
  private nonisolated var faces: [ArraySlice<Int32>]
  {
    var at = 0
    return counts.map
    { count in
      defer { at += Int(count) }
      return indices[at ..< at + Int(count)]
    }
  }

  /// The open edges, each as the points along it.
  nonisolated var rims: [[Int]]
  {
    var uses: [SIMD2<Int32>: Int] = [:]
    for face in faces
    {
      for (a, b) in zip(face, Array(face.dropFirst()) + [face[face.startIndex]])
      {
        uses[SIMD2(min(a, b), max(a, b)), default: 0] += 1
      }
    }

    var beside: [Int32: [Int32]] = [:]
    for (side, count) in uses where count == 1
    {
      beside[side.x, default: []].append(side.y)
      beside[side.y, default: []].append(side.x)
    }

    var seen: Set<Int32> = []
    return beside.keys.sorted().compactMap
    { first in
      guard !seen.contains(first) else { return nil }

      var rim: [Int] = []
      var waiting = [first]
      while let point = waiting.popLast()
      {
        guard seen.insert(point).inserted else { continue }

        rim.append(Int(point))
        waiting += beside[point] ?? []
      }
      return rim
    }
  }
}
