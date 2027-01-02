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

extension Kraken
{
  /// The surface a mesh had before its faces changed. It finds what each new face lies on, so that the uvs, the
  /// normals and the face sets go along with a cut, an extrusion or a remesh.
  nonisolated struct FormerSurface
  {
    private typealias Place = (corners: SIMD3<Int>, weights: SIMD3<Float>, distance: Float)

    /// The number of points around a place whose faces are looked at.
    private static let near = 4
    private static let grain = 512

    private let points: [SIMD3<Float>]
    private let counts: [Int32]
    private let indices: [Int32]
    /// Where each face's corners start, with the end of the last one.
    private let starts: [Int]
    /// The faces around each point.
    private let around: [[Int32]]
    private let grid: SculptUSD.PointGrid

    init?(points: [SIMD3<Float>],
          counts: [Int32],
          indices: [Int32])
    {
      let starts = counts.reduce(into: [0]) { $0.append($0[$0.count - 1] + Int($1)) }
      guard !points.isEmpty,
            !counts.isEmpty,
            starts.last == indices.count,
            indices.allSatisfy({ points.indices.contains(Int($0)) }) else { return nil }

      var around = [[Int32]](repeating: [], count: points.count)
      for face in counts.indices
      {
        for corner in starts[face] ..< starts[face + 1]
        {
          around[Int(indices[corner])].append(Int32(face))
        }
      }

      self.points = points
      self.counts = counts
      self.indices = indices
      self.starts = starts
      self.around = around
      grid = SculptUSD.PointGrid(points)
    }

    /// The closest place on a face to `p`, as three of its corners and how much each of them counts.
    private func place(_ p: SIMD3<Float>,
                       on face: Int) -> Place
    {
      let first = starts[face]
      var best: Place = (SIMD3(repeating: first), SIMD3(1, 0, 0), .infinity)
      for corner in first + 1 ..< max(starts[face + 1] - 1, first + 1)
      {
        let (at, weights) = Remesh.closest(p,
                                           points[Int(indices[first])],
                                           points[Int(indices[corner])],
                                           points[Int(indices[corner + 1])])
        let distance = Akari.Math.distanceSquared(at, p)
        if distance < best.distance { best = (SIMD3(first, corner, corner + 1), weights, distance) }
      }
      return best
    }

    /// The face that the middle of a new face lies on.
    private func face(under middle: SIMD3<Float>) -> Int
    {
      let close = Set(grid.nearest(middle, count: Self.near).flatMap { around[$0.point] })
      let found = close.map { (face: Int($0), distance: place(middle, on: Int($0)).distance) }
        .min { ($0.distance, $0.face) < ($1.distance, $1.face) }
      return found?.face ?? 0
    }

    /// Runs `body` for every face of another mesh, with the face and its corners.
    private static func eachFace(_ counts: [Int32],
                                 _ body: (Int, Range<Int>) -> Void)
    {
      let starts = counts.reduce(into: [0]) { $0.append($0[$0.count - 1] + Int($1)) }
      Remesh.parallel(counts.count, grain: grain)
      { faces in
        for face in faces
        {
          body(face, starts[face] ..< starts[face + 1])
        }
      }
    }

    /// Tells faces apart by where their corners are, whichever corner comes first.
    private static func key(_ corners: Range<Int>,
                            _ points: [SIMD3<Float>],
                            _ indices: [Int32]) -> SIMD3<UInt32>
    {
      corners.reduce(.zero)
      { sum, corner in
        let p = points[Int(indices[corner])]
        return sum &+ SIMD3(p.x.bitPattern, p.y.bitPattern, p.z.bitPattern)
      }
    }

    /// Returns the face of this surface that each face of a new mesh lies on. A face that didn't change is found by its
    /// corners, since all of the points close to a big one may belong to something else.
    func faces(under points: [SIMD3<Float>],
               _ counts: [Int32],
               _ indices: [Int32]) -> [Int]
    {
      var unchanged: [SIMD3<UInt32>: Int] = [:]
      unchanged.reserveCapacity(starts.count)
      for face in 0 ..< starts.count - 1
      {
        unchanged[Self.key(starts[face] ..< starts[face + 1], self.points, self.indices)] = face
      }

      return Array(unsafeUninitializedCapacity: counts.count)
      { found, count in
        nonisolated(unsafe) let found = found
        Self.eachFace(counts)
        { face, corners in
          if let same = unchanged[Self.key(corners, points, indices)]
          {
            found[face] = same
            return
          }

          let sum = corners.reduce(SIMD3<Float>.zero) { $0 + points[Int(indices[$1])] }
          found[face] = self.face(under: sum / Float(max(corners.count, 1)))
        }
        count = counts.count
      }
    }

    /// Returns the points of the shapes that were added beside this one. No face connects them to it, and a copy of its own
    /// faces is not one of them.
    func additions(_ points: [SIMD3<Float>],
                   _ counts: [Int32],
                   _ indices: [Int32]) -> Set<Int>
    {
      let own = self.points.count
      guard points.count > own,
            counts.starts(with: self.counts),
            indices.starts(with: self.indices) else { return [] }

      let places = Set(self.points)
      let added = Groom.Strips.pieces(counts,
                                      indices,
                                      of: points.count)
        .filter { $0.allSatisfy { $0 >= own } && !$0.allSatisfy { places.contains(points[$0]) } }
      return Set(added.joined())
    }

    /// Returns for each corner of a new mesh whether its whole face lies flat on the face under it.
    func still(under faces: [Int],
               _ points: [SIMD3<Float>],
               _ counts: [Int32],
               _ indices: [Int32]) -> [Bool]
    {
      Array(unsafeUninitializedCapacity: indices.count)
      { found, count in
        nonisolated(unsafe) let found = found
        Self.eachFace(counts)
        { face, corners in
          let low = corners.reduce(points[Int(indices[corners.lowerBound])]) { pointwiseMin($0, points[Int(indices[$1])]) }
          let high = corners.reduce(low) { pointwiseMax($0, points[Int(indices[$1])]) }
          let reach = max(Akari.Math.distance(low, high) * 0.02, 1e-5)
          let isStill = corners.allSatisfy
          {
            place(points[Int(indices[$0])],
                  on: faces[face]).distance <= reach * reach
          }
          for corner in corners
          {
            found[corner] = isStill
          }
        }
        count = indices.count
      }
    }

    /// Returns what a new mesh has at its corners, each corner taking it from the face under its own, so that no face
    /// reaches from one island of uvs to another.
    func corners<Value: SIMD<Float>>(_ values: [Value],
                                     under faces: [Int],
                                     _ points: [SIMD3<Float>],
                                     _ counts: [Int32],
                                     _ indices: [Int32]) -> [Value]
    {
      guard values.count == self.indices.count else { return [] }

      return Array(unsafeUninitializedCapacity: indices.count)
      { taken, count in
        nonisolated(unsafe) let taken = taken
        Self.eachFace(counts)
        { face, corners in
          for corner in corners
          {
            let at = place(points[Int(indices[corner])], on: faces[face])
            taken[corner] = values[at.corners.x] * at.weights.x
              + values[at.corners.y] * at.weights.y
              + values[at.corners.z] * at.weights.z
          }
        }
        count = indices.count
      }
    }
  }
}

extension Kraken.SceneEdit
{
  /// What a mesh keeps when its faces change.
  struct Kept
  {
    private static let members = Tf.Token("indices")

    private let surface: Kraken.FormerSurface
    private let uvs: [SIMD2<Float>]
    private let sets: [(set: UsdPrim, faces: Set<Int>)]

    /// Reads the uvs and the face sets of a mesh, or returns nil when it has neither.
    nonisolated init?(_ stage: UsdStage,
                      _ prim: UsdPrim,
                      _ path: String,
                      _ mesh: Mesh)
    {
      let uvs = vectors(Kraken.SceneEdit.uvs(stage, path), as: SIMD2<Float>.self)
      let sets = Kraken.Decimate.faceSets(prim)
        .filter { Kraken.Decimate.kind($0) == "face" }
        .map { ($0, Set(Kraken.Decimate.numbers($0.attribute(named: Self.members)).map(Int.init))) }
      guard !uvs.isEmpty || !sets.isEmpty,
            let surface = Kraken.FormerSurface(points: vectors(mesh.points, as: SIMD3<Float>.self),
                                               counts: mesh.counts,
                                               indices: mesh.indices) else { return nil }

      self.surface = surface
      self.uvs = uvs
      self.sets = sets
    }

    /// Puts them on the faces that the mesh has now.
    nonisolated func put(on stage: UsdStage,
                         _ path: String,
                         _ points: [SIMD3<Float>],
                         _ counts: [Int32],
                         _ indices: [Int32])
    {
      let under = surface.faces(under: points, counts, indices)
      if !uvs.isEmpty
      {
        let corners = surface.corners(uvs,
                                      under: under,
                                      points,
                                      counts,
                                      indices)
        setUVs(stage, path, flat(corners))
      }

      guard !sets.isEmpty else { return }

      let additions = surface.additions(points, counts, indices)
      let starts = counts.reduce(into: [0]) { $0.append($0[$0.count - 1] + Int($1)) }
      for (set, faces) in sets
      {
        let now = under.indices
          .filter { faces.contains(under[$0]) && !additions.contains(Int(indices[starts[$0]])) }
          .map(Int32.init)
        set.attribute(named: Self.members)?.set(Vt.IntArray(now), at: .Default())
      }
    }
  }
}
