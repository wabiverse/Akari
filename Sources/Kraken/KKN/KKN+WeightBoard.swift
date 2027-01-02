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
  /// The weights of a character's meshes while they are painted, with where every point stands in the pose on screen.
  final class WeightBoard: @unchecked Sendable
  {
    typealias Pose = Kraken.GameStage
    typealias Matrix = Pose.Matrix

    /// What a stroke does to the picked bone's weight.
    enum Brush: String, CaseIterable
    {
      case add = "Add"
      case subtract = "Subtract"
      case smooth = "Smooth"
    }

    /// One touch of the brush, in the space the skeleton was bound in, so a bent limb paints the way a straight one does.
    struct Dab
    {
      var center: SIMD3<Float>
      var normal: SIMD3<Float>
      var radius: Float
      var joint: Int
      var strength: Float
      var brush: Brush
      var falloff: SculptFalloff
    }

    /// Where a ray met a mesh, in the skeleton's space as posed and as bound.
    struct Hit
    {
      var distance: Double
      var place: SIMD3<Double>
      var bound: SIMD3<Float>
      var normal: SIMD3<Float>
      /// Which way the mesh faces there as it is posed.
      var facing: SIMD3<Double>
    }

    /// One mesh of the character.
    final class Sheet: @unchecked Sendable
    {
      let path: String
      let surface: SkinSurface
      fileprivate var points: [[(joint: Int, weight: Float)]]
      fileprivate var posed: [SIMD3<Float>]
      /// Whether a stroke changed the weights since they were last written.
      fileprivate var changed = false
      /// Whether the colors on the mesh are older than its weights.
      fileprivate var stale = true

      nonisolated init(shape: Rigging.Shape,
                       weights: SkinWeights)
      {
        path = shape.path
        surface = SkinSurface(points: shape.points,
                              counts: shape.counts,
                              indices: shape.indices)
        // The weights are kept by place, so the points of a seam can never drift apart.
        var points = [[(joint: Int, weight: Float)]](repeating: [], count: surface.places.count)
        for (i, place) in surface.place.enumerated() where i < weights.count && points[place].isEmpty
        {
          points[place] = weights.shares(i)
        }
        self.points = points
        posed = surface.places
      }

      /// The weights of the mesh's own points.
      fileprivate nonisolated var weights: SkinWeights
      {
        SkinWeights(points: surface.place.map { points[$0] })
      }

      /// The colors that show how much a joint moves each point, or plain gray without one.
      fileprivate nonisolated func colors(_ joint: Int?) -> [SIMD3<Float>]
      {
        guard let joint
        else
        {
          return [SIMD3<Float>](repeating: SIMD3(repeating: 0.2),
                                count: surface.place.count)
        }

        let places = points.map
        { shares in
          WeightBoard.color(shares.first { $0.joint == joint }?.weight ?? 0)
        }
        return surface.place.map { places[$0] }
      }
    }

    let sheets: [Sheet]
    private let parents: [Int]
    private var pose: [Matrix] = []
    private var shown: Int? = -1
    /// The brush works on the main thread while the frame queue reads colors and weights, so each takes its turn.
    private let turn = NSLock()

    nonisolated init(sheets: [Sheet],
                     parents: [Int])
    {
      self.sheets = sheets
      self.parents = parents
    }

    /// The colors for a joint on every mesh whose colors changed since the last time.
    nonisolated func freshColors(_ joint: Int?) -> [String: [SIMD3<Float>]]
    {
      turn.withLock
      {
        let all = joint != shown
        shown = joint
        var out: [String: [SIMD3<Float>]] = [:]
        for sheet in sheets where all || sheet.stale
        {
          sheet.stale = false
          out[sheet.path] = sheet.colors(joint)
        }
        return out
      }
    }

    /// The weights of every mesh that strokes changed since the last time.
    nonisolated func takeChanged() -> [(path: String, weights: SkinWeights)]
    {
      turn.withLock
      {
        // The points follow their new weights, so they are placed again for the next stroke.
        pose = []
        return sheets.filter(\.changed).map
        { sheet in
          sheet.changed = false
          return (sheet.path, sheet.weights)
        }
      }
    }

    /// Blue where a bone has no say through green to red where it moves a point alone, in linear light.
    nonisolated static func color(_ weight: Float) -> SIMD3<Float>
    {
      let stops: [SIMD3<Float>] = [
        SIMD3(0.01, 0.02, 0.22),
        SIMD3(0.0, 0.32, 0.6),
        SIMD3(0.02, 0.5, 0.08),
        SIMD3(0.8, 0.55, 0.01),
        SIMD3(0.8, 0.03, 0.01),
      ]
      let at = min(max(weight, 0), 1) * Float(stops.count - 1)
      let k = min(Int(at), stops.count - 2)
      return stops[k] + (stops[k + 1] - stops[k]) * (at - Float(k))
    }

    /// Stands every point where a pose puts it. Nothing is worked out again for the pose that already stands.
    nonisolated func stand(_ rig: Posing.Rig,
                           _ jointToSkeleton: [Matrix])
    {
      turn.withLock
      {
        guard jointToSkeleton.count == rig.skeletonToBind.count, jointToSkeleton != pose else { return }

        pose = jointToSkeleton
        let moves = zip(rig.skeletonToBind, jointToSkeleton).map { Pose.multiply($0, $1) }
        for sheet in sheets
        {
          settle(sheet, moves)
        }
      }
    }

    private nonisolated func settle(_ sheet: Sheet,
                                    _ moves: [Matrix])
    {
      let count = sheet.surface.places.count
      sheet.posed.withUnsafeMutableBufferPointer
      { posed in
        nonisolated(unsafe) let posed = posed
        DispatchQueue.concurrentPerform(iterations: (count + 4095) / 4096)
        { block in
          for i in block * 4096 ..< min((block + 1) * 4096, count)
          {
            let p = SIMD3<Double>(sheet.surface.places[i])
            var sum = SIMD3<Double>.zero
            var total = 0.0
            for share in sheet.points[i] where moves.indices.contains(share.joint)
            {
              sum += Rigging.place(p, moves[share.joint]) * Double(share.weight)
              total += Double(share.weight)
            }
            posed[i] = SIMD3<Float>(total > 0 ? sum / total : p)
          }
        }
      }
    }

    /// Returns where a ray in the skeleton's space first meets a mesh as it is posed.
    nonisolated func hit(origin: SIMD3<Double>,
                         direction: SIMD3<Double>) -> Hit?
    {
      var best: Hit?
      for sheet in sheets
      {
        guard let found = first(sheet, origin, direction), found.t < best?.distance ?? .infinity else { continue }

        let corners = sheet.surface.triangles[found.triangle]
        let at = [
          sheet.surface.place[Int(corners.x)],
          sheet.surface.place[Int(corners.y)],
          sheet.surface.place[Int(corners.z)],
        ]
        let u = Float(found.u)
        let v = Float(found.v)
        let p = at.map { sheet.surface.places[$0] }
        let normal = Akari.Math.cross(p[1] - p[0], p[2] - p[0])
        let posed = at.map { SIMD3<Double>(sheet.posed[$0]) }
        best = Hit(distance: found.t,
                   place: origin + direction * found.t,
                   bound: p[0] * (1 - u - v) + p[1] * u + p[2] * v,
                   normal: normal == .zero ? sheet.surface.normals[at[0]] : Akari.Math.normalize(normal),
                   facing: Akari.Math.unit(Akari.Math.cross(posed[1] - posed[0], posed[2] - posed[0])))
      }
      return best
    }

    private nonisolated func first(_ sheet: Sheet,
                                   _ origin: SIMD3<Double>,
                                   _ direction: SIMD3<Double>) -> (t: Double, triangle: Int, u: Double, v: Double)?
    {
      let triangles = sheet.surface.triangles
      let place = sheet.surface.place
      let posed = sheet.posed
      let block = 8192
      let blocks = (triangles.count + block - 1) / block
      guard blocks > 0 else { return nil }

      var found = [(t: Double, triangle: Int, u: Double, v: Double)](repeating: (.infinity, -1, 0, 0),
                                                                     count: blocks)
      found.withUnsafeMutableBufferPointer
      { found in
        nonisolated(unsafe) let found = found
        DispatchQueue.concurrentPerform(iterations: blocks)
        { b in
          var best = (t: Double.infinity, triangle: -1, u: 0.0, v: 0.0)
          for k in b * block ..< min((b + 1) * block, triangles.count)
          {
            let corners = triangles[k]
            let a = SIMD3<Double>(posed[place[Int(corners.x)]])
            let ab = SIMD3<Double>(posed[place[Int(corners.y)]]) - a
            let ac = SIMD3<Double>(posed[place[Int(corners.z)]]) - a
            let p = Akari.Math.cross(direction, ac)
            let det = Akari.Math.dot(ab, p)
            guard abs(det) > 1e-18 else { continue }

            let from = origin - a
            let u = Akari.Math.dot(from, p) / det
            guard u >= 0, u <= 1 else { continue }

            let q = Akari.Math.cross(from, ab)
            let v = Akari.Math.dot(direction, q) / det
            guard v >= 0, u + v <= 1 else { continue }

            let t = Akari.Math.dot(ac, q) / det
            if t > 1e-9, t < best.t { best = (t, k, u, v) }
          }
          found[b] = best
        }
      }
      return found.filter { $0.triangle >= 0 }.min { $0.t < $1.t }
    }

    /// Paints with one touch of the brush, or with a touch on each side of the body at once. Returns how many points it
    /// reached.
    @discardableResult
    nonisolated func paint(_ dabs: [Dab]) -> Int
    {
      turn.lock()
      defer { turn.unlock() }

      var reached = 0
      for sheet in sheets
      {
        // Two touches that paint the same bone count once where they overlap.
        var strokes: [Int: [(place: Int, amount: Float)]] = [:]
        for dab in dabs
        {
          let wide = dab.radius * dab.radius
          var touched = strokes[dab.joint] ?? []
          var held: [Int: Int] = [:]
          for (k, touch) in touched.enumerated()
          {
            held[touch.place] = k
          }
          for (i, p) in sheet.surface.places.enumerated()
          {
            let away = Akari.Math.lengthSquared(p - dab.center)
            // The far side of a thin part faces away from the brush and stays as it is.
            guard away < wide, Akari.Math.dot(sheet.surface.normals[i], dab.normal) > -0.1 else { continue }

            let amount = dab.falloff(away.squareRoot() / dab.radius) * dab.strength
            guard amount > 0 else { continue }

            if let k = held[i] { touched[k].amount = max(touched[k].amount, amount) }
            else { touched.append((i, amount)) }
          }
          strokes[dab.joint] = touched
        }

        for (joint, touched) in strokes where !touched.isEmpty
        {
          let brush = dabs[0].brush
          // Smoothing reads its neighbors as they were before this touch.
          let targets = touched.map
          { touch -> Float in
            let now = weight(sheet, touch.place, joint)
            switch brush
            {
              case .add: return min(now + touch.amount, 1)
              case .subtract: return max(now - touch.amount, 0)
              case .smooth:
                let around = sheet.surface.neighbors[sheet.surface.starts[touch.place] ..< sheet.surface.starts[touch.place + 1]]
                guard !around.isEmpty else { return now }

                let mean = around.reduce(Float(0)) { $0 + weight(sheet, $1, joint) } / Float(around.count)
                return now + (mean - now) * min(touch.amount * 2, 1)
            }
          }
          for (touch, target) in zip(touched, targets)
          {
            set(sheet,
                touch.place,
                joint,
                to: target)
          }
          reached += touched.count
          sheet.changed = true
          sheet.stale = true
        }
      }
      return reached
    }

    private nonisolated func weight(_ sheet: Sheet,
                                    _ place: Int,
                                    _ joint: Int) -> Float
    {
      sheet.points[place].first { $0.joint == joint }?.weight ?? 0
    }

    /// Gives a joint a new weight at a place, and the other joints there share what is left the way they did before.
    private nonisolated func set(_ sheet: Sheet,
                                 _ place: Int,
                                 _ joint: Int,
                                 to target: Float)
    {
      var others = sheet.points[place].filter { $0.joint != joint && $0.weight > 0 }
      let rest = others.reduce(Float(0)) { $0 + $1.weight }
      if rest > 1e-6
      {
        let scale = (1 - target) / rest
        for k in others.indices
        {
          others[k].weight *= scale
        }
      }
      else if target < 1
      {
        // Nothing else moves this point yet, so the bone above takes what this one gives up, or the one below at the
        // top of the skeleton.
        let above = parents[joint]
        let other = above >= 0 ? above : parents.firstIndex(of: joint) ?? -1
        guard other >= 0
        else
        {
          sheet.points[place] = [(joint, 1)]
          return
        }

        others = [(other, 1 - target)]
      }

      if target > 0 { others.append((joint, target)) }
      others.sort { $0.weight > $1.weight }
      if others.count > SkinWeights.limit
      {
        others = Array(others.prefix(SkinWeights.limit))
        let total = others.reduce(Float(0)) { $0 + $1.weight }
        for k in others.indices
        {
          others[k].weight /= max(total, 1e-9)
        }
      }
      sheet.points[place] = others
    }

    /// Returns how many points a joint moves, and the most it moves any of them.
    nonisolated func reach(of joint: Int) -> (points: Int, most: Float)
    {
      turn.lock()
      defer { turn.unlock() }

      var points = 0
      var most: Float = 0
      for sheet in sheets
      {
        for place in sheet.points.indices
        {
          let w = weight(sheet, place, joint)
          if w > 0 { points += 1 }
          most = max(most, w)
        }
      }
      return (points, most)
    }
  }
}
