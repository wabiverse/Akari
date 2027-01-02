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

extension Kraken.Groom
{
  /// One touch of a brush on the hair.
  nonisolated struct Dab
  {
    var center: SIMD3<Float>
    var radius: Float
    /// How hard it presses, from 0 to 1.
    var strength: Float
    /// How far the brush moved since the last touch.
    var by = SIMD3<Float>.zero
    /// Which way is down where it touches.
    var down = SIMD3<Float>(0, -1, 0)
    /// Whether it does the opposite, such as press hair flat or let go of it.
    var inverts = false

    /// How far along a piece of hair the brush starts.
    func entry(from a: SIMD3<Float>,
               to b: SIMD3<Float>) -> Float
    {
      let way = b - a
      let out = a - center
      let far = Akari.Math.lengthSquared(way)
      let half = Akari.Math.dot(out, way)
      let inside = half * half - far * (Akari.Math.lengthSquared(out) - radius * radius)
      guard far > 0, inside > 0 else { return 0 }

      return min(max((-half - inside.squareRoot()) / far, 0), 1) * far.squareRoot()
    }

    /// How much the brush does at a place, fading out toward its edge.
    func reach(_ p: SIMD3<Float>) -> Float
    {
      let t = Akari.Math.distance(p, center) / radius
      return t < 1 ? 1 - t * t * (3 - 2 * t) : 0
    }

    /// The same touch on another side of the middle, as `side` of a mirror flips it.
    func mirrored(to side: SIMD3<Float>,
                  around middle: SIMD3<Float>) -> Dab
    {
      var other = self
      other.center = middle + (center - middle) * side
      other.by = by * side
      other.down = down * side
      return other
    }
  }

  /// What the brush that adds hair makes.
  nonisolated struct Sprout: Equatable
  {
    /// How far apart guides grow, in meters.
    var spacing: Float = 0.006
    /// How long hair grows, in meters.
    var length: Float = 0.12
    /// How much its weight pulls it down, from 0 for hair that stands on end to 1.
    var fall: Float = 0.6
    /// Whether it grows as long as the hair around it and lies the way that was combed.
    var isMatching = true
  }

  /// The brushes, working on the guides over the skin they grow on.
  nonisolated struct Brushes
  {
    var skin: Skin
    /// Other meshes the hair rests on, such as the body under a head.
    var bodies: Skin?
    var guides: Guides

    /// Works one tool over the hair. Returns whether anything changed.
    mutating func apply(_ tool: Tool,
                        _ dab: Dab,
                        sprout: Sprout = Sprout()) -> Bool
    {
      guard dab.radius > 0 else { return false }

      let before = guides
      switch tool
      {
        case .add: add(dab, sprout)
        case .comb: comb(dab)
        case .grow: dab.inverts ? scale(dab, by: 0.975) : scale(dab, by: 1.025)
        case .cut: cut(dab)
        case .smooth: smooth(dab)
        case .puff: puff(dab)
        case .clump: clump(dab)
        case .twist: twist(dab)
        case .select: pick(dab)
        case .delete: guides.filter { guide in !before.range(guide).contains { dab.reach(before.points[$0]) > 0 } }
        case .braid: break
      }
      return guides != before
    }

    // MARK: growing and cutting

    private mutating func add(_ dab: Dab,
                              _ sprout: Sprout)
    {
      let spacing = max(sprout.spacing, 0.0005)
      let around = Neighbors(guides)
      var fresh: [SIMD3<Float>] = []
      var dice = Dice(guides.count, Int((dab.center.x * 1e5).rounded()), Int((dab.center.y * 1e5).rounded()))

      for spot in spots(dab, spacing: spacing, &dice)
      {
        guard guides.count * guides.along < Growth.mostPoints else { return }

        let isTaken = around.isTaken(spot.point, within: spacing)
          || fresh.contains { Akari.Math.distance($0, spot.point) < spacing }
        guard !isTaken else { continue }

        fresh.append(spot.point)
        guides.append(sprouted(at: spot,
                               sprout,
                               around,
                               down: dab.down))
      }
    }

    /// Places to try under the brush, spread over the triangles by how much skin each has.
    private func spots(_ dab: Dab,
                       spacing: Float,
                       _ dice: inout Dice) -> [Skin.Spot]
    {
      guard let under = skin.nearest(to: dab.center, within: dab.radius * 2) else { return [] }

      let side = unit(Akari.Math.cross(under.normal, SIMD3(0.31, 0.95, 0.02)), or: SIMD3(1, 0, 0))
      let front = Akari.Math.cross(under.normal, side)
      let tries = min(Int(dab.strength * 6 * dab.radius * dab.radius / (spacing * spacing)) + 1, 4000)
      return (0 ..< tries).compactMap
      { _ in
        let turn = dice.roll() * 2 * .pi
        let away = dab.radius * dice.roll().squareRoot()
        let place = under.point + side * (cos(turn) * away) + front * (sin(turn) * away)
        guard let spot = skin.nearest(to: place,
                                      within: dab.radius),
          dab.reach(spot.point) > 0 else { return nil }

        return spot
      }
    }

    /// A new guide, which falls by its own weight and then lies as far from that as the hair around it was combed.
    private func sprouted(at spot: Skin.Spot,
                          _ sprout: Sprout,
                          _ around: Neighbors,
                          down: SIMD3<Float>) -> [SIMD3<Float>]
    {
      let guide = guides.count
      let near = sprout.isMatching ? around.nearest(to: spot.point,
                                                    count: 3).filter { $0.distance < max(sprout.spacing * 5, 0.01) } : []
      guard !near.isEmpty
      else
      {
        return fallen(from: spot,
                      length: sprout.length,
                      sprout.fall,
                      down: down,
                      guide)
      }

      let weights = near.map { 1 / max($0.distance, 1e-5) }
      let total = weights.reduce(0, +)
      let lengths = near.map { Kraken.Groom.length(guides.points[guides.range($0.guide)]) }
      let length = zip(lengths, weights).reduce(0) { $0 + $1.0 * $1.1 } / total
      var curve = fallen(from: spot,
                         length: length,
                         sprout.fall,
                         down: down,
                         guide)

      for (i, other) in near.enumerated()
      {
        guard let home = skin.nearest(to: guides.root(other.guide), within: 0.02) else { continue }

        let plain = fallen(from: home,
                           length: lengths[i],
                           sprout.fall,
                           down: down,
                           other.guide)
        for k in 1 ..< curve.count
        {
          curve[k] += (guides.way(other.guide, k) - (plain[k] - plain[0])) * (weights[i] / total)
        }
      }

      settle(&curve,
             step: length / Float(curve.count - 1),
             guide: guide,
             skin,
             bodies)
      return curve
    }

    /// Hair that grows straight out of the skin and bends down under its own weight.
    private func fallen(from spot: Skin.Spot,
                        length: Float,
                        _ fall: Float,
                        down: SIMD3<Float>,
                        _ guide: Int) -> [SIMD3<Float>]
    {
      // Hair this long has bent all the way over when it falls freely.
      let limp: Float = 0.03
      let step = length / Float(guides.along - 1)
      var way = spot.normal
      var curve = [spot.point]
      for _ in 1 ..< guides.along
      {
        curve.append(curve[curve.count - 1] + way * step)
        way = unit(way + down * (fall * step / limp), or: way)
      }

      settle(&curve,
             step: step,
             guide: guide,
             skin,
             bodies)
      return curve
    }

    /// Makes the hair under the brush longer or shorter all along.
    private mutating func scale(_ dab: Dab,
                                by factor: Float)
    {
      change(dab) { $0.length *= 1 + (factor - 1) * $0.most * dab.strength }
    }

    /// Cuts every hair where it runs into the brush.
    private mutating func cut(_ dab: Dab)
    {
      let shortest: Float = 0.003
      change(dab)
      { hair in
        guard let first = hair.reach.firstIndex(where: { $0 > 0 }) else { return }

        var kept = Kraken.Groom.length(hair.points[..<first])
        if first > 0
        {
          kept += dab.entry(from: hair.points[first - 1], to: hair.points[first])
        }
        hair.length = max(kept, shortest)
        hair.points = resample(hair.points,
                               to: hair.points.count,
                               length: hair.length)
      }
    }

    /// How far along a piece of hair the brush starts.
    private func entry(from a: SIMD3<Float>,
                       to b: SIMD3<Float>,
                       _ dab: Dab) -> Float
    {
      let way = b - a
      let out = a - dab.center
      let far = Akari.Math.lengthSquared(way)
      let half = Akari.Math.dot(out, way)
      let inside = half * half - far * (Akari.Math.lengthSquared(out) - dab.radius * dab.radius)
      guard far > 0, inside > 0 else { return 0 }

      return min(max((-half - inside.squareRoot()) / far, 0), 1) * far.squareRoot()
    }

    // MARK: shaping

    private mutating func comb(_ dab: Dab)
    {
      // At half strength a comb already takes most of the hair along, and at full strength none of it slips out.
      let slip = 1 - dab.strength
      let hold = 1 - slip * slip * slip
      let parts = guides.parts
      change(dab)
      { hair in
        for k in 1 ..< hair.points.count
        {
          // The roots are stiff, so hair bends out of the skin and not at it.
          hair.points[k] += dab.by * (min(hair.reach[k] * 1.5, 1) * hold * min(hair.along(k) * 5, 1))
        }
        hair.unkink(woven: parts[hair.guide] != 0)
      }
    }

    /// Lifts hair at its roots and lets the rest hang on from there, or presses it flat.
    private mutating func puff(_ dab: Dab)
    {
      let skin = skin
      change(dab)
      { hair in
        guard let under = skin.nearest(to: hair.points[0], within: 0.02) else { return }

        // The hair rises over its first few centimeters. Past a while of brushing it stands as high as it goes.
        let rise = min(hair.length / 2, 0.04)
        let top = hair.points[min(Int((rise / hair.length * Float(hair.points.count - 1)).rounded(.up)), hair.points.count - 1)]
        let height = Akari.Math.dot(top - hair.points[0], under.normal)
        let room = dab.inverts ? -1 : max(1 - height / (rise * 0.8), 0)
        let lift = hair.most * dab.strength * rise * 0.08 * room
        for k in 1 ..< hair.points.count
        {
          let t = min(hair.along(k) * hair.length / rise, 1)
          hair.points[k] += under.normal * (lift * t * (2 - t))
        }
      }
    }

    /// Evens out hair with the hair growing around it, and takes the kinks out of it.
    private mutating func smooth(_ dab: Dab)
    {
      let before = guides
      let around = Neighbors(before)
      change(dab)
      { hair in
        let old = hair.points
        let others = around.nearest(to: old[0], count: 7).map(\.guide).filter
        {
          $0 != hair.guide && before.parts[$0] == before.parts[hair.guide]
        }
        let scales = others.map { hair.length / max(Kraken.Groom.length(before.points[before.range($0)]), 1e-6) }

        for k in 1 ..< old.count where hair.reach[k] > 0
        {
          let amount = hair.reach[k] * dab.strength
          if !others.isEmpty
          {
            let sum = zip(others, scales).reduce(SIMD3<Float>.zero) { $0 + before.way($1.0, k) * $1.1 }
            hair.points[k] = Akari.Math.mix(old[k],
                                            old[0] + sum / Float(others.count),
                                            amount * 0.5)
          }
          if k + 1 < old.count
          {
            hair.points[k] = Akari.Math.mix(hair.points[k],
                                            (old[k - 1] + old[k + 1]) / 2,
                                            amount * 0.4)
          }
        }
      }
    }

    /// Draws hair toward the hair in the middle of the brush, more so at the tips.
    private mutating func clump(_ dab: Dab)
    {
      let before = guides
      let middle = before.points.indices.min
      {
        Akari.Math.distanceSquared(before.points[$0], dab.center) < Akari.Math.distanceSquared(before.points[$1], dab.center)
      }
      guard let middle else { return }

      let lead = before.range(middle / before.along)
      change(dab)
      { hair in
        let offset = hair.points[0] - before.points[lead.lowerBound]
        for k in 1 ..< hair.points.count
        {
          let t = hair.along(k)
          hair.points[k] = Akari.Math.mix(hair.points[k],
                                          before.points[lead.lowerBound + k] + offset * (1 - t) * 0.6,
                                          hair.most * dab.strength * 0.5 * t)
        }
      }
    }

    /// Turns hair around the middle of the hair under the brush.
    private mutating func twist(_ dab: Dab)
    {
      let before = guides
      let touched = (0 ..< before.count).filter { guide in before.range(guide).contains { dab.reach(before.points[$0]) > 0 } }
      guard !touched.isEmpty else { return }

      let axis = (0 ..< before.along).map
      { k in
        touched.reduce(SIMD3<Float>.zero) { $0 + before.points[$1 * before.along + k] } / Float(touched.count)
      }
      let turn = dab.strength * (dab.inverts ? -0.35 : 0.35)
      change(dab)
      { hair in
        for k in 1 ..< hair.points.count where hair.reach[k] > 0
        {
          let along = unit(axis[min(k + 1, axis.count - 1)] - axis[k - 1], or: SIMD3(0, -1, 0))
          hair.points[k] = axis[k] + turned(hair.points[k] - axis[k],
                                            around: along,
                                            by: turn * hair.reach[k] * hair.along(k))
        }
      }
    }

    private mutating func pick(_ dab: Dab)
    {
      for guide in 0 ..< guides.count where guides.range(guide).contains(where: { dab.reach(guides.points[$0]) > 0 })
      {
        guides.picked[guide] = !dab.inverts
      }
    }

    // MARK: every guide

    /// Lays hair that runs into the meshes it rests on over them. All other hair stays as it is.
    mutating func rest()
    {
      guard let bodies else { return }

      let along = guides.along
      let skin = skin
      guides.points.withUnsafeMutableBufferPointer
      { points in
        Kraken.concurrently(points.count / max(along, 1))
        { guide in
          let range = guide * along ..< (guide + 1) * along
          var curve = Array(points[range])
          let isClear = curve.indices.dropFirst().allSatisfy
          { k in
            bodies.clear(curve[k], by: Kraken.Groom.gap(guide, k)) == curve[k]
          }
          guard !isClear else { return }

          Kraken.Groom.settle(&curve,
                              step: Kraken.Groom.length(curve[...]) / Float(along - 1),
                              guide: guide,
                              skin,
                              bodies)
          for (k, i) in range.enumerated()
          {
            points[i] = curve[k]
          }
        }
      }
    }

    /// A guide that the brush touches.
    private struct Hair
    {
      var guide: Int
      var points: [SIMD3<Float>]
      /// How much the brush does at each point, and the most it does at any.
      var reach: [Float]
      var most: Float
      /// How long it will be once the brush is done with it.
      var length: Float
      /// How far each point stuck out from between its neighbors before the brush touched it.
      let bends: [SIMD3<Float>]

      /// How far along the hair a point is, from 0 at the root to 1 at the tip.
      func along(_ k: Int) -> Float
      {
        Float(k) / Float(points.count - 1)
      }

      /// Opens sharp bends, since hair springs back from them. Woven hair keeps the bends it was woven with.
      mutating func unkink(woven: Bool)
      {
        let sharpest = length / Float(points.count - 1) * 0.12
        for _ in 0 ..< 3
        {
          for k in 1 ..< points.count - 1
          {
            let straight = (points[k - 1] + points[k + 1]) / 2
            let bend = points[k] - straight
            let size = Akari.Math.length(bend)
            let most = woven ? max(sharpest, Akari.Math.length(bends[k])) : sharpest
            if size > most { points[k] = straight + bend * (most / size) }
          }
        }
      }
    }

    /// Changes each guide that the brush touches, then lays it back to its length above the skin.
    private mutating func change(_ dab: Dab,
                                 _ body: (inout Hair) -> Void)
    {
      let along = guides.along
      let skin = skin
      let bodies = bodies
      guides.points.withUnsafeMutableBufferPointer
      { points in
        Kraken.concurrently(points.count / max(along, 1))
        { guide in
          let range = guide * along ..< (guide + 1) * along
          let reach = range.map { dab.reach(points[$0]) }
          guard let most = reach.max(), most > 0 else { return }

          let own = Array(points[range])
          var hair = Hair(guide: guide,
                          points: own,
                          reach: reach,
                          most: most,
                          length: Kraken.Groom.length(own[...]),
                          bends: own.indices.map
                          {
                            own[$0] - (own[max($0 - 1, 0)] + own[min($0 + 1, along - 1)]) / 2
                          })
          body(&hair)
          settle(&hair.points,
                 step: hair.length / Float(along - 1),
                 guide: guide,
                 skin,
                 bodies)
          for (k, i) in range.enumerated()
          {
            points[i] = hair.points[k]
          }
        }
      }
    }
  }

  /// Turns a direction around an axis of length one.
  nonisolated static func turned(_ v: SIMD3<Float>,
                                 around axis: SIMD3<Float>,
                                 by angle: Float) -> SIMD3<Float>
  {
    v * cos(angle)
      + Akari.Math.cross(axis, v) * sin(angle)
      + axis * (Akari.Math.dot(axis, v) * (1 - cos(angle)))
  }

  /// Lays a hair back to its length from the root out, above the skin.
  nonisolated static func settle(_ curve: inout [SIMD3<Float>],
                                 step: Float,
                                 guide: Int,
                                 _ skin: Skin,
                                 _ bodies: Skin?)
  {
    for _ in 0 ..< 2
    {
      for k in 1 ..< curve.count
      {
        // Stubble is too short to lie as high as long hair does.
        let high = min(gap(guide, k), step * Float(k) * 0.6)
        var p = curve[k - 1] + unit(curve[k] - curve[k - 1], or: SIMD3(0, -1, 0)) * step
        p = skin.clear(p, by: high)
        if let bodies { p = bodies.clear(p, by: high) }
        curve[k] = curve[k - 1] + unit(p - curve[k - 1], or: SIMD3(0, -1, 0)) * step
      }
    }
  }

  /// How high above the skin a hair lies when something presses it down, which differs so that hair lies in layers.
  nonisolated static func gap(_ guide: Int,
                              _ point: Int) -> Float
  {
    var dice = Dice(guide)
    return 0.0008 + dice.roll() * 0.004 * min(Float(point) / 4, 1)
  }

  /// The guides sorted by where they grow.
  nonisolated struct Neighbors
  {
    private let grid: Kraken.SculptUSD.PointGrid?

    init(_ guides: Guides)
    {
      grid = guides.count > 0 ? Kraken.SculptUSD.PointGrid(guides.roots) : nil
    }

    /// Returns the guides that grow nearest to a place, nearest first.
    func nearest(to p: SIMD3<Float>,
                 count: Int) -> [(guide: Int, distance: Float)]
    {
      grid?.nearest(p, count: count).map { ($0.point, $0.distance.squareRoot()) } ?? []
    }

    func isTaken(_ p: SIMD3<Float>,
                 within spacing: Float) -> Bool
    {
      nearest(to: p, count: 1).first.map { $0.distance < spacing } ?? false
    }
  }
}
