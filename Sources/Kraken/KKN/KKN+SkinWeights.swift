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

extension Kraken
{
  /// How the points of a mesh follow the joints of a skeleton, with up to `width` joints for each point.
  struct SkinWeights: Equatable
  {
    /// The most joints a point can follow.
    nonisolated static let limit = 8

    var width: Int
    /// The joints of every point, `width` of them each, in the skeleton's own order.
    var joints: [Int32]
    /// How much each of those joints moves the point. A point's weights add up to one.
    var values: [Float]

    nonisolated var count: Int
    {
      width > 0 ? joints.count / width : 0
    }

    nonisolated init(width: Int,
                     joints: [Int32],
                     values: [Float])
    {
      self.width = width
      self.joints = joints
      self.values = values
    }

    /// Returns the weights of only some of the points, in the order given.
    nonisolated func taking(_ points: [Int]) -> SkinWeights
    {
      SkinWeights(width: width,
                  joints: points.flatMap { joints[$0 * width ..< ($0 + 1) * width] },
                  values: points.flatMap { values[$0 * width ..< ($0 + 1) * width] })
    }

    /// Packs a list of joints and weights for each point, scaled so that every point's weights add up to one.
    nonisolated init(points: [[(joint: Int, weight: Float)]])
    {
      let kept = points.map
      { shares -> [(joint: Int, weight: Float)] in
        let strong = shares.filter { $0.weight > 1e-4 }.sorted { $0.weight > $1.weight }.prefix(Self.limit)
        let total = strong.reduce(Float(0)) { $0 + $1.weight }
        return total > 0 ? strong.map { ($0.joint, $0.weight / total) } : []
      }
      let width = max(kept.map(\.count).max() ?? 1, 1)
      var joints = [Int32](repeating: 0, count: points.count * width)
      var values = [Float](repeating: 0, count: points.count * width)
      for (i, shares) in kept.enumerated()
      {
        for (k, share) in shares.enumerated()
        {
          joints[i * width + k] = Int32(share.joint)
          values[i * width + k] = share.weight
        }
      }
      self.init(width: width,
                joints: joints,
                values: values)
    }

    /// The joints that move a point, with their weights.
    nonisolated func shares(_ point: Int) -> [(joint: Int, weight: Float)]
    {
      (point * width ..< (point + 1) * width).compactMap
      {
        values[$0] > 0 ? (Int(joints[$0]), values[$0]) : nil
      }
    }

    /// Returns the weights with every joint swapped for the one that takes its place.
    nonisolated func moved(to into: [Int]) -> SkinWeights
    {
      SkinWeights(points: (0 ..< count).map
      { point in
        var merged: [(joint: Int, weight: Float)] = []
        for share in shares(point) where into.indices.contains(share.joint) && into[share.joint] >= 0
        {
          let joint = into[share.joint]
          if let same = merged.firstIndex(where: { $0.joint == joint }) { merged[same].weight += share.weight }
          else { merged.append((joint, share.weight)) }
        }
        return merged
      })
    }
  }

  /// Works out how a mesh follows a skeleton. Every point takes heat from the bone nearest to it, and the heat spreads
  /// over the surface until it settles, so the weights blend smoothly where the bones meet.
  enum HeatWeights
  {
    /// A bone as a line from its joint to a joint below it.
    struct Segment
    {
      var joint: Int
      var a: SIMD3<Double>
      var b: SIMD3<Double>
    }

    /// Returns the bones that move points, for joints standing at `places`. A joint with nothing below it only marks
    /// where the bone above it ends, unless it is named for a part of the body that is flesh of its own.
    nonisolated static func segments(names: [String],
                                     parents: [Int],
                                     places: [SIMD3<Double>],
                                     only: Set<Int>? = nil) -> [Segment]
    {
      let flesh = [
        "hand",
        "foot",
        "head",
        "toe",
        "finger",
        "thumb",
        "index",
        "middle",
        "ring",
        "pinky",
        "jaw",
        "eye",
        "ear",
        "paw",
      ]
      var out: [Segment] = []
      for joint in names.indices
      {
        let kids = parents.indices.filter { parents[$0] == joint }
        guard kids.isEmpty
        else
        {
          out += kids.map
          {
            Segment(joint: joint,
                    a: places[joint],
                    b: places[$0])
          }
          continue
        }

        let label = (names[joint].split(separator: "/").last ?? "").lowercased()
        let parent = parents[joint]
        guard parent >= 0,
              !label.hasSuffix("end"),
              !label.hasSuffix("tip"),
              flesh.contains(where: { label.contains($0) })
        else { continue }

        out.append(Segment(joint: joint,
                           a: places[joint],
                           b: places[joint] + (places[joint] - places[parent]) * 0.5))
      }
      if let only
      {
        out = out.filter { only.contains($0.joint) }

        // A picked joint with nothing below it still moves what is around it.
        let held = Set(out.map(\.joint))
        out += only.subtracting(held).sorted().map
        {
          Segment(joint: $0,
                  a: places[$0],
                  b: places[$0])
        }
      }
      if out.isEmpty
      {
        out = names.indices.map
        {
          Segment(joint: $0,
                  a: places[$0],
                  b: places[$0])
        }
      }
      return out
    }

    /// The square of the distance from a point to a line between two others.
    nonisolated static func distance(_ p: SIMD3<Double>,
                                     _ segment: Segment) -> Double
    {
      let along = segment.b - segment.a
      let length = Akari.Math.lengthSquared(along)
      let t = length > 1e-18 ? min(max(Akari.Math.dot(p - segment.a, along) / length, 0), 1) : 0
      return Akari.Math.lengthSquared(p - segment.a - along * t)
    }

    /// Returns the weights of a mesh whose points stand in the skeleton's space the way it was bound.
    nonisolated static func solve(points: [SIMD3<Float>],
                                  counts: [Int32],
                                  indices: [Int32],
                                  segments: [Segment],
                                  joints _: Int) -> SkinWeights
    {
      let surface = SkinSurface(points: points,
                                counts: counts,
                                indices: indices)
      let n = surface.places.count
      guard n > 0, !segments.isEmpty else { return SkinWeights(points: points.map { _ in [] }) }

      // The bones nearest each point heat it, harder the closer they are.
      var nearest = [[Int]](repeating: [], count: n)
      var pull = [Double](repeating: 0, count: n)
      nearest.withUnsafeMutableBufferPointer
      { nearest in
        pull.withUnsafeMutableBufferPointer
        { pull in
          nonisolated(unsafe) let nearest = nearest
          nonisolated(unsafe) let pull = pull
          DispatchQueue.concurrentPerform(iterations: (n + 1023) / 1024)
          { block in
            for i in block * 1024 ..< min((block + 1) * 1024, n)
            {
              let p = SIMD3<Double>(surface.places[i])
              var best = Double.infinity
              var held: [Int] = []
              for segment in segments
              {
                let d = distance(p, segment)
                if d < best * (1 - 1e-6)
                {
                  if d < best * (1 - 1e-3) { held = [] }
                  best = d
                  if !held.contains(segment.joint) { held.append(segment.joint) }
                }
                else if d <= best * (1 + 1e-3) + 1e-18, !held.contains(segment.joint)
                {
                  held.append(segment.joint)
                }
              }
              nearest[i] = held
              pull[i] = surface.areas[i] / max(best, 1e-12)
            }
          }
        }
      }

      let owners = nearest
      let pulls = pull
      let used = Set(owners.flatMap(\.self)).sorted()
      var heat = [[Float]](repeating: [], count: used.count)
      heat.withUnsafeMutableBufferPointer
      { heat in
        nonisolated(unsafe) let heat = heat
        DispatchQueue.concurrentPerform(iterations: used.count)
        { k in
          heat[k] = settle(surface,
                           pull: pulls,
                           source: (0 ..< n).map { i in owners[i].contains(used[k]) ? 1 / Double(owners[i].count) : 0 })
        }
      }

      let shares = (0 ..< n).map
      { i in
        // The faintest traces are dropped, so a point only follows the bones that are meant to move it.
        used.indices.compactMap { heat[$0][i] > 0.01 ? (joint: used[$0], weight: heat[$0][i]) : nil }
          .sorted { $0.weight > $1.weight }
          .prefix(4)
          .map(\.self)
      }
      return SkinWeights(points: surface.place.map { shares[$0] })
    }

    /// Solves for the heat one bone leaves on every point, by conjugate gradients.
    private nonisolated static func settle(_ surface: SkinSurface,
                                           pull: [Double],
                                           source: [Double]) -> [Float]
    {
      let n = source.count
      var x = source
      let diagonal = (0 ..< n).map
      { i in
        max((surface.starts[i] ..< surface.starts[i + 1]).reduce(pull[i]) { $0 + surface.stiffness[$1] }, 1e-12)
      }

      func apply(_ v: [Double],
                 _ out: inout [Double])
      {
        for i in 0 ..< n
        {
          var sum = diagonal[i] * v[i]
          for k in surface.starts[i] ..< surface.starts[i + 1]
          {
            sum -= surface.stiffness[k] * v[surface.neighbors[k]]
          }
          out[i] = sum
        }
      }

      var product = [Double](repeating: 0, count: n)
      apply(x, &product)
      var residual = (0 ..< n).map { pull[$0] * source[$0] - product[$0] }
      var scaled = (0 ..< n).map { residual[$0] / diagonal[$0] }
      var step = scaled
      var energy = zip(residual, scaled).reduce(0) { $0 + $1.0 * $1.1 }
      let goal = max((0 ..< n).reduce(0) { $0 + pull[$1] * source[$1] * source[$1] }, 1e-30) * 1e-10
      var rounds = 0
      while energy > goal, rounds < 400
      {
        apply(step, &product)
        var bend = 0.0
        for i in 0 ..< n
        {
          bend += step[i] * product[i]
        }
        guard bend > 0 else { break }

        let alpha = energy / bend
        var next = 0.0
        for i in 0 ..< n
        {
          x[i] += alpha * step[i]
          residual[i] -= alpha * product[i]
          scaled[i] = residual[i] / diagonal[i]
          next += residual[i] * scaled[i]
        }
        let beta = next / energy
        for i in 0 ..< n
        {
          step[i] = scaled[i] + beta * step[i]
        }
        energy = next
        rounds += 1
      }
      return x.map { Float(min(max($0, 0), 1)) }
    }
  }

  /// A mesh's surface with the points that share a place counted once, so a seam between two pieces stays closed as the
  /// mesh bends.
  struct SkinSurface
  {
    /// Every place that points stand at.
    let places: [SIMD3<Float>]
    /// The place that each of the mesh's points stands at.
    let place: [Int]
    let triangles: [SIMD3<Int32>]
    /// The places next to each place, from `starts` on, with how firmly each edge holds its ends together.
    let starts: [Int]
    let neighbors: [Int]
    let stiffness: [Double]
    /// The share of the surface around each place.
    let areas: [Double]
    let normals: [SIMD3<Float>]

    nonisolated init(points: [SIMD3<Float>],
                     counts: [Int32],
                     indices: [Int32])
    {
      var found: [SIMD3<Float>: Int] = [:]
      found.reserveCapacity(points.count)
      var places: [SIMD3<Float>] = []
      let place = points.map
      { p -> Int in
        // Negative zero is the same place as zero.
        let p = p + 0
        if let at = found[p] { return at }

        found[p] = places.count
        places.append(p)
        return places.count - 1
      }

      var triangles: [SIMD3<Int32>] = []
      var offset = 0
      for count in counts.map(Int.init)
      {
        defer { offset += count }
        guard count > 2, offset + count <= indices.count else { continue }

        for k in 1 ..< count - 1
        {
          let corners = SIMD3(indices[offset],
                              indices[offset + k],
                              indices[offset + k + 1])
          guard corners.min() >= 0, Int(corners.max()) < points.count else { continue }

          triangles.append(corners)
        }
      }

      // The usual cotangent weights, which make the heat spread the same however the surface is cut into triangles.
      var edges: [SIMD2<Int32>: Double] = [:]
      edges.reserveCapacity(triangles.count * 2)
      var areas = [Double](repeating: 0, count: places.count)
      var normals = [SIMD3<Float>](repeating: .zero, count: places.count)
      for triangle in triangles
      {
        let at = [
          place[Int(triangle.x)],
          place[Int(triangle.y)],
          place[Int(triangle.z)],
        ]
        let p = at.map { SIMD3<Double>(places[$0]) }
        let normal = Akari.Math.cross(p[1] - p[0], p[2] - p[0])
        let twice = Akari.Math.length(normal)
        for k in 0 ..< 3
        {
          let i = at[(k + 1) % 3]
          let j = at[(k + 2) % 3]
          areas[at[k]] += twice / 6
          normals[at[k]] += SIMD3<Float>(normal)
          guard i != j else { continue }

          let across = Akari.Math.dot(p[(k + 1) % 3] - p[k], p[(k + 2) % 3] - p[k])
          let hold = min(max(across / max(twice, 1e-18), 0.02), 50) * 0.5
          edges[SIMD2(Int32(min(i, j)), Int32(max(i, j))), default: 0] += hold
        }
      }

      var starts = [Int](repeating: 0, count: places.count + 1)
      for edge in edges.keys
      {
        starts[Int(edge.x) + 1] += 1
        starts[Int(edge.y) + 1] += 1
      }
      for i in 0 ..< places.count
      {
        starts[i + 1] += starts[i]
      }
      var next = starts
      var neighbors = [Int](repeating: 0, count: edges.count * 2)
      var stiffness = [Double](repeating: 0, count: edges.count * 2)
      for (edge, hold) in edges
      {
        for (i, j) in [
          (Int(edge.x), Int(edge.y)),
          (Int(edge.y), Int(edge.x)),
        ]
        {
          neighbors[next[i]] = j
          stiffness[next[i]] = hold
          next[i] += 1
        }
      }

      let smallest = max((areas.max() ?? 0) * 1e-6, 1e-12)
      self.places = places
      self.place = place
      self.triangles = triangles
      self.starts = starts
      self.neighbors = neighbors
      self.stiffness = stiffness
      self.areas = areas.map { max($0, smallest) }
      self.normals = normals.map { $0 == .zero ? $0 : Akari.Math.normalize($0) }
    }
  }
}
