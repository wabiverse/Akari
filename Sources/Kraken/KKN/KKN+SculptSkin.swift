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
import HydraKit

extension Kraken.SculptUSD
{
  /// How a mesh follows its skeleton, kept from before it was sculpted and spread over the sculpted surface, so that a
  /// character still moves after its mesh got new points.
  struct Skin
  {
    private static let indicesName = "skel:jointIndices"
    private static let weightsName = "skel:jointWeights"
    /// The number of old points that each new point takes its weights from.
    private static let near = 4

    private let points: [SIMD3<Float>]
    private let joints: [Int32]
    private let weights: [Float]
    /// The number of joints each point follows.
    private let width: Int

    private init(points: [SIMD3<Float>],
                 joints: [Int32],
                 weights: [Float],
                 width: Int)
    {
      self.points = points
      self.joints = joints
      self.weights = weights
      self.width = width
    }

    nonisolated init(points: [SIMD3<Float>],
                     weights: Kraken.SkinWeights)
    {
      self.init(points: points,
                joints: weights.joints,
                weights: weights.values,
                width: weights.width)
    }

    /// Returns the skin of a mesh, or nil when no skeleton moves it. A mesh that follows its joints as one rigid piece
    /// keeps that as it is, so it returns nil too.
    static func read(_ prim: UsdPrim,
                     _ time: Pixar.UsdTimeCode) -> Skin?
    {
      let primvars = Pixar.UsdGeomPrimvarsAPI(prim)
      let indices = primvars.GetPrimvar(Tf.Token(indicesName))
      guard indices.HasValue(),
            indices.GetInterpolation() == .vertex,
            let jointAttribute = prim.attribute(named: Tf.Token("primvars:" + indicesName)),
            let weightAttribute = prim.attribute(named: Tf.Token("primvars:" + weightsName)),
            let pointAttribute = prim.attribute(named: Tf.Token("points"))
      else { return nil }

      let width = Int(indices.GetElementSize())
      let flat = Array(Pixar.HdAkariArrayNumbers(pointAttribute, time.GetValue()))
      let joints = Array(Pixar.HdAkariArrayNumbers(jointAttribute, time.GetValue())).map { Int32($0) }
      let weights = Array(Pixar.HdAkariArrayNumbers(weightAttribute, time.GetValue())).map { Float($0) }
      let count = flat.count / 3
      guard count > 0,
            width > 0,
            joints.count == count * width,
            weights.count == joints.count
      else { return nil }

      let points = (0 ..< count).map { SIMD3(Float(flat[$0 * 3]), Float(flat[$0 * 3 + 1]), Float(flat[$0 * 3 + 2])) }
      return Skin(points: points,
                  joints: joints,
                  weights: weights,
                  width: width)
    }

    /// Writes the skin to a mesh for its new points.
    func spread(over places: [SIMD3<Float>],
                on prim: UsdPrim,
                _ time: Pixar.UsdTimeCode)
    {
      guard !places.isEmpty else { return }

      let skin = taken(at: places)
      let primvars = Pixar.UsdGeomPrimvarsAPI(prim)
      _ = primvars.CreatePrimvar(Tf.Token(Self.indicesName),
                                 .intArray,
                                 .vertex,
                                 Int32(width)).Set(Kraken.SceneEdit.intArray(skin.joints), time)
      _ = primvars.CreatePrimvar(Tf.Token(Self.weightsName),
                                 .floatArray,
                                 .vertex,
                                 Int32(width)).Set(Kraken.SceneEdit.floatArray(skin.values), time)
    }

    /// Returns the skin at other places, each taken from the points of this one that are closest to it.
    func taken(at places: [SIMD3<Float>]) -> Kraken.SkinWeights
    {
      let grid = PointGrid(points)
      var outJoints = [Int32](repeating: 0, count: places.count * width)
      var outWeights = [Float](repeating: 0, count: places.count * width)

      outJoints.withUnsafeMutableBufferPointer
      { jointsOut in
        outWeights.withUnsafeMutableBufferPointer
        { weightsOut in
          nonisolated(unsafe) let jointsOut = jointsOut
          nonisolated(unsafe) let weightsOut = weightsOut
          let block = 1024
          DispatchQueue.concurrentPerform(iterations: (places.count + block - 1) / block)
          { b in
            for i in b * block ..< min((b + 1) * block, places.count)
            {
              for (k, share) in blend(at: places[i], grid).enumerated()
              {
                jointsOut[i * width + k] = share.joint
                weightsOut[i * width + k] = share.weight
              }
            }
          }
        }
      }

      return Kraken.SkinWeights(width: width,
                                joints: outJoints,
                                values: outWeights)
    }

    /// Returns weights that places hold already with this skin blended in, fully up to half of `reach` away from it and
    /// not at all past it. With `only` given, the skin counts by how much of it follows those joints.
    func laid(at places: [SIMD3<Float>],
              over held: Kraken.SkinWeights,
              reach: Float,
              only: Set<Int>?) -> Kraken.SkinWeights
    {
      let grid = PointGrid(points)
      return Kraken.SkinWeights(points: places.enumerated().map
      { i, place in
        let own = held.shares(i)
        let distance = grid.nearest(place, count: 1).first.map { $0.distance.squareRoot() } ?? .infinity
        let near = min(max((reach - distance) / (reach * 0.5), 0), 1)
        guard near > 0 else { return own }

        let under = blend(at: place, grid).map { (joint: Int($0.joint), weight: $0.weight) }
          .filter { only?.contains($0.joint) ?? true }
        let followed = under.reduce(Float(0)) { $0 + $1.weight }
        guard followed > 0 else { return own }

        // the skin's own weights add up to one, so what is left of them says how much of it counts here
        let share = near * near * (3 - 2 * near)
        var sums: [Int: Float] = [:]
        own.forEach { sums[$0.joint, default: 0] += $0.weight * (1 - share * followed) }
        under.forEach { sums[$0.joint, default: 0] += $0.weight * share }
        return sums.map { (joint: $0.key, weight: $0.value) }
      })
    }

    /// Returns the joints that a place follows, taken from the old points closest to it. The closest ones count most,
    /// and the weights add up to one.
    private func blend(at place: SIMD3<Float>,
                       _ grid: PointGrid) -> [(joint: Int32, weight: Float)]
    {
      var shares: [(joint: Int32, weight: Float)] = []
      for (point, distance) in grid.nearest(place, count: Self.near)
      {
        let pull = 1 / (distance + 1e-12)
        for k in point * width ..< (point + 1) * width where weights[k] > 0
        {
          if let same = shares.firstIndex(where: { $0.joint == joints[k] })
          {
            shares[same].weight += weights[k] * pull
          }
          else
          {
            shares.append((joints[k], weights[k] * pull))
          }
        }
      }

      shares.sort { $0.weight > $1.weight }
      shares = Array(shares.prefix(width))
      let total = shares.reduce(0) { $0 + $1.weight }
      guard total > 0 else { return [] }

      return shares.map { ($0.joint, $0.weight / total) }
    }
  }

  /// Points sorted into the cells of a grid, to find the ones closest to a place.
  nonisolated struct PointGrid
  {
    private let points: [SIMD3<Float>]
    private let low: SIMD3<Float>
    private let cell: Float
    private let size: SIMD3<Int>
    /// Where each cell's points start in `order`.
    private var starts: [Int32]
    private var order: [Int32]

    init(_ points: [SIMD3<Float>])
    {
      var lo = points[0]
      var hi = points[0]
      for p in points
      {
        lo = pointwiseMin(lo, p)
        hi = pointwiseMax(hi, p)
      }

      // The points lie on a surface, so a side of the grid takes about the square root of their number.
      let sides = Float(min(max(Int(Float(points.count).squareRoot() / 2), 1), 96))
      let cell = max((hi - lo).max() / sides, 1e-9)
      let size = SIMD3<Int>(((hi - lo) / cell).rounded(.down)) &+ 1

      func index(_ p: SIMD3<Float>) -> Int
      {
        let c = pointwiseMin(SIMD3<Int>((p - lo) / cell), size &- 1)
        return (c.z * size.y + c.y) * size.x + c.x
      }

      var starts = [Int32](repeating: 0, count: size.x * size.y * size.z + 1)
      for p in points
      {
        starts[index(p) + 1] += 1
      }
      for i in 1 ..< starts.count
      {
        starts[i] += starts[i - 1]
      }

      var next = starts
      var order = [Int32](repeating: 0, count: points.count)
      for (i, p) in points.enumerated()
      {
        let at = index(p)
        order[Int(next[at])] = Int32(i)
        next[at] += 1
      }

      self.points = points
      low = lo
      self.cell = cell
      self.size = size
      self.starts = starts
      self.order = order
    }

    /// Returns the closest points with their squared distances, closest first.
    func nearest(_ place: SIMD3<Float>,
                 count: Int) -> [(point: Int, distance: Float)]
    {
      var best: [(point: Int, distance: Float)] = []
      let scaled = ((place - low) / cell).rounded(.down)
      let home = SIMD3<Int>(scaled.clamped(lowerBound: .zero, upperBound: SIMD3<Float>(size &- 1)))

      // The distance from the place to the grid counts too, for a place outside it.
      let inside = place.clamped(lowerBound: low, upperBound: low + SIMD3<Float>(size) * cell)
      let away = ((place - inside) * (place - inside)).sum()

      for ring in 0 ..< size.max() + 1
      {
        for z in max(home.z - ring, 0) ... min(home.z + ring, size.z - 1)
        {
          for y in max(home.y - ring, 0) ... min(home.y + ring, size.y - 1)
          {
            let shell = abs(z - home.z) == ring || abs(y - home.y) == ring
            for x in max(home.x - ring, 0) ... min(home.x + ring, size.x - 1) where shell
              || abs(x - home.x) == ring
            {
              let at = (z * size.y + y) * size.x + x
              for i in Int(starts[at]) ..< Int(starts[at + 1])
              {
                let point = Int(order[i])
                let gap = points[point] - place
                let distance = (gap * gap).sum()
                if best.count == count, distance >= best[count - 1].distance { continue }

                let slot = best.firstIndex { distance < $0.distance } ?? best.count
                best.insert((point, distance), at: slot)
                if best.count > count { best.removeLast() }
              }
            }
          }
        }

        // Every point in the next ring is at least this far away.
        let reach = Float(ring) * cell
        if best.count == min(count, points.count), best[best.count - 1].distance <= reach * reach + away { break }
      }
      return best
    }
  }
}
