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
  /// The strands that are drawn, each with as many points as a guide.
  nonisolated struct Strands
  {
    var along: Int
    var points: [SIMD3<Float>]
    /// Which way each point faces out of the hair.
    var normals: [SIMD3<Float>]
    /// Which way each point of the guides does, and how much room the strands have around it.
    var facing: [SIMD4<Float>]

    var count: Int
    {
      points.count / max(along, 1)
    }
  }

  /// Grows the strands between the guides. Where each one grows is worked out once, and then they follow the guides as
  /// those are combed.
  nonisolated struct Growth
  {
    /// One strand, with the guides it grows between.
    private struct Seed
    {
      var root: SIMD3<Float>
      var guides: SIMD3<Int32>
      var weights: SIMD3<Float>
      /// How much of its guide's length it has.
      var length: Float
      var isFlyaway: Bool
      /// Whether it starts above the skin, among other hair.
      var isAfloat: Bool
      /// Where it lies among the strands of its guide, across them and out of the hair, in a circle one wide.
      var place: SIMD2<Float>
      /// Random turns and ways that make it stray and curl by itself.
      var turns: SIMD4<Float>
      var ways: (SIMD3<Float>, SIMD3<Float>)
      /// How bright it is next to the others.
      var shade: Float
    }

    /// A place on the skin where a strand grows, for the weights of the joints there.
    struct Root
    {
      var corners: SIMD3<Int32>
      var weights: SIMD3<Float>
      /// The guide it grows nearest to.
      var guide: Int
    }

    let look: Look
    let roots: [Root]
    private let seeds: [Seed]
    /// How far apart the guides grow around each of them.
    private let spacing: [Float]
    /// The modeled strips that some of the hair lies along.
    private let strips: Skin?

    var count: Int
    {
      seeds.count
    }

    /// How bright each strand is next to the others.
    var shades: [Float]
    {
      seeds.map(\.shade)
    }

    init(_ guides: Guides,
         on skin: Skin,
         along strips: Skin?,
         look: Look)
    {
      let around = Neighbors(guides)
      let spacing = (0 ..< guides.count).map
      { guide -> Float in
        let near = around.nearest(to: guides.root(guide), count: 5).dropFirst()
        return near.isEmpty ? 0.004 : min(near.reduce(0) { $0 + $1.distance } / Float(near.count), 0.02)
      }

      let each = max(Int(look.strands.rounded()), 1)
      var found = [(Seed, Root)?](repeating: nil, count: guides.count * each)
      found.withUnsafeMutableBufferPointer
      { found in
        Kraken.concurrently(guides.count)
        { guide in
          for strand in 0 ..< each
          {
            found[guide * each + strand] = Self.seed(guide,
                                                     strand,
                                                     spacing[guide],
                                                     guides,
                                                     around,
                                                     skin,
                                                     look)
          }
        }
      }

      let grown = found.compactMap(\.self)
      self.look = look
      self.spacing = spacing
      self.strips = strips
      seeds = grown.map(\.0)
      roots = grown.map(\.1)
    }

    private static func seed(_ guide: Int,
                             _ strand: Int,
                             _ spacing: Float,
                             _ guides: Guides,
                             _ around: Neighbors,
                             _ skin: Skin,
                             _ look: Look) -> (Seed, Root)?
    {
      var dice = Dice(guide, strand)
      let start = guides.root(guide)
      guard let under = skin.nearest(to: start, within: .infinity) else { return nil }

      let side = unit(Akari.Math.cross(under.normal, SIMD3(0.31, 0.95, 0.02)), or: SIMD3(1, 0, 0))
      let front = Akari.Math.cross(under.normal, side)
      let turn = dice.roll() * 2 * .pi
      let away = spacing * 0.8 * dice.roll().squareRoot()
      // Hair that starts well above the skin, such as a braid laid over other hair, isn't pulled down to it.
      let isAfloat = Akari.Math.distance(under.point, start) > 0.008
      let center = isAfloat ? start : under.point
      let place = center + side * (cos(turn) * away) + front * (sin(turn) * away)
      guard let spot = skin.nearest(to: place, within: .infinity) else { return nil }

      // A strand follows its own guide first, since many can start at one spot and go their own ways. Hair woven into a
      // braid only follows the hair it is woven with.
      let part = guides.parts[guide]
      let root = isAfloat ? place : spot.point
      let near = around.nearest(to: start + place - center,
                                count: part == 0 ? 6 : 12).filter { $0.guide != guide && guides.parts[$0.guide] == part }
      var three = SIMD3<Int32>(repeating: Int32(guide))
      var weights = SIMD3<Float>(1 / max(Akari.Math.distance(place, center), spacing * 0.1), 0, 0)
      for (i, other) in zip(1..., near.prefix(2))
      {
        three[i] = Int32(other.guide)
        weights[i] = 1 / max(other.distance, spacing * 0.1)
      }
      weights /= weights.sum()

      let uneven = dice.roll()
      let isFlyaway = dice.roll() < Float(look.flyaways)
      let shade = 1 + Float(look.variation) * (dice.roll() * 2 - 1)
      let among = dice.roll() * 2 * .pi
      let seed = Seed(root: root,
                      guides: three,
                      weights: weights,
                      length: 1 - Float(look.unevenness) * uneven * uneven,
                      isFlyaway: isFlyaway,
                      isAfloat: isAfloat,
                      place: SIMD2(cos(among), sin(among)) * dice.roll().squareRoot(),
                      turns: SIMD4(dice.roll(),
                                   dice.roll(),
                                   dice.roll(),
                                   dice.roll()) * 2 * .pi,
                      ways: (dice.way(), dice.way()),
                      shade: shade)
      let corners = skin.triangles[spot.triangle]
      return (seed, Root(corners: corners,
                         weights: SIMD3(1 - spot.u - spot.v, spot.u, spot.v),
                         guide: Int(three[0])))
    }

    // MARK: growing

    /// Returns the strands for how the guides lie now. Those that end up under the skin or inside of another mesh are
    /// lifted off it.
    func grow(_ guides: Guides,
              over skin: Skin,
              _ rests: Skin?) -> Strands
    {
      var strands = Strands(along: guides.along,
                            points: [SIMD3<Float>](repeating: .zero, count: seeds.count * guides.along),
                            normals: [SIMD3<Float>](repeating: .zero, count: seeds.count * guides.along),
                            facing: [SIMD4<Float>](repeating: SIMD4(0, 1, 0, 0), count: guides.points.count))
      update(&strands,
             guides,
             changed: [Bool](repeating: true, count: guides.count),
             over: skin,
             rests)
      return strands
    }

    /// Grows only the strands again whose guides changed, so that a brush stays quick in a head full of hair.
    func update(_ strands: inout Strands,
                _ guides: Guides,
                changed: [Bool],
                over skin: Skin,
                _ rests: Skin?)
    {
      face(guides,
           changed: changed,
           skin,
           &strands.facing)
      let along = guides.along
      let outward = strands.facing
      let skins = [
        skin,
        rests,
      ].compactMap(\.self)

      strands.points.withUnsafeMutableBufferPointer
      { points in
        strands.normals.withUnsafeMutableBufferPointer
        { normals in
          let block = 256
          Kraken.concurrently((seeds.count + block - 1) / block)
          { b in
            for s in b * block ..< min((b + 1) * block, seeds.count)
            {
              let between = seeds[s].guides
              guard changed[Int(between.x)]
                || changed[Int(between.y)]
                || changed[Int(between.z)] else { continue }

              grow(seeds[s],
                   guides,
                   outward,
                   skins,
                   points.extracting(s * along ..< (s + 1) * along),
                   normals.extracting(s * along ..< (s + 1) * along))
            }
          }
        }
      }
    }

    private func grow(_ seed: Seed,
                      _ guides: Guides,
                      _ outward: [SIMD4<Float>],
                      _ skins: [Skin],
                      _ points: UnsafeMutableBufferPointer<SIMD3<Float>>,
                      _ normals: UnsafeMutableBufferPointer<SIMD3<Float>>)
    {
      let along = guides.along
      let lead = Int(seed.guides.x) * along
      let weights = parted(seed, guides)
      let isWoven = guides.parts[Int(seed.guides.x)] != 0
      let stray = seed.isFlyaway ? 3 : 1
      // Hair shorter than this is too short to stray or curl all the way.
      let wavy: Float = 0.05
      let length = Kraken.Groom.length(guides.points[lead ..< lead + along])
      let short = min(length / wavy, 1)
      let frizz = Float(look.frizz) * Float(stray) * short
      let pull = isWoven ? 0 : Float(look.clumping) * (seed.isFlyaway ? 0.2 : 1)

      func blend<V: SIMD<Float>>(_ values: [V],
                                 _ k: Int) -> V
      {
        values[lead + k] * weights.x
          + values[Int(seed.guides.y) * along + k] * weights.y
          + values[Int(seed.guides.z) * along + k] * weights.z
      }

      let offset = seed.root - blend(guides.points, 0)
      for k in 0 ..< along
      {
        // A shorter strand reads the guides over less of their length.
        let at = Float(k) * seed.length
        let from = min(Int(at), along - 1)
        let to = min(from + 1, along - 1)
        let part = at - Float(from)
        let t = at / Float(along - 1)

        let facing = Akari.Math.mix(blend(outward, from), blend(outward, to), part)
        let out = SIMD3(facing.x, facing.y, facing.z)
        let room = max(facing.w, 1e-5)
        let way = unit(guides.points[lead + to] - guides.points[lead + max(from - 1, 0)],
                       or: SIMD3(0, -1, 0))

        // Strands start where they grow and soon fill the room their guide has, which is next to none in a tight braid.
        let side = unit(Akari.Math.cross(way, out), or: seed.ways.0)
        let among = (side * seed.place.x + out * (seed.place.y * 0.5 + 0.3)) * (room * 1.5)
        let settled = seed.isAfloat ? 1 : min(t * 6, 1)
        var p = Akari.Math.mix(blend(guides.points, from), blend(guides.points, to), part)
        p += Akari.Math.mix(offset, among, settled)
        let center = Akari.Math.mix(guides.points[lead + from], guides.points[lead + to], part)
        p = Akari.Math.mix(p, center, pull * t)

        let sway = SIMD2(sin(t * 7 + seed.turns.x), sin(t * 17 + seed.turns.y))
        p += (seed.ways.0 * sway.x + seed.ways.1 * sway.y * 0.4) * (frizz * t)
        if look.curl > 0
        {
          p += curled(seed, t, along: way) * short
        }
        if k == 0, !seed.isAfloat { p = seed.root }
        else
        {
          for skin in skins
          {
            p = skin.clear(p,
                           by: min(0.0004, length * t * 0.5),
                           within: 0.015)
          }
        }

        points[k] = p
        let round = (p - center) / max(room, Akari.Math.distance(p, center))
        normals[k] = unit(out + round * 0.35 * min(t * 3, 1), or: SIMD3(0, 1, 0))
      }
    }

    /// The weights of a strand's guides, without those that were combed another way than the one it is nearest to or
    /// that part from it further along, so that a parting stays open and locks stay apart.
    private func parted(_ seed: Seed,
                        _ guides: Guides) -> SIMD3<Float>
    {
      let middle = guides.along / 2
      let own = unit(guides.way(Int(seed.guides.x), middle), or: .zero)
      let lead = Int(seed.guides.x)
      var weights = seed.weights
      for i in 1 ..< 3
      {
        let guide = Int(seed.guides[i])
        // The parts of a braid can start side by side and still go their own ways.
        let near = min(Akari.Math.distance(guides.root(guide), guides.root(lead)), spacing[lead]) + spacing[lead]
        let parted = stride(from: 1, through: 8, by: 1).reduce(Float(0))
        { most, step in
          let k = (guides.along - 1) * step / 8
          return max(most, Akari.Math.distance(guides.points[guide * guides.along + k], guides.points[lead * guides.along + k]))
        }
        weights[i] *= 1 - Akari.Math.smoothstep(1.5, 3, parted / near)
        let other = unit(guides.way(Int(seed.guides[i]), middle), or: .zero)
        weights[i] *= Akari.Math.smoothstep(0.3, 0.85, Akari.Math.dot(own, other))
      }
      return weights / weights.sum()
    }

    private func curled(_ seed: Seed,
                        _ t: Float,
                        along way: SIMD3<Float>) -> SIMD3<Float>
    {
      let side = unit(Akari.Math.cross(way, SIMD3(0.31, 0.95, 0.02)), or: SIMD3(1, 0, 0))
      let front = Akari.Math.cross(way, side)
      // The strands of one guide curl together, each a little by itself.
      let own = Float(seed.guides.x) * 2.4 + seed.turns.z * 0.12
      let angle = t * Float(look.turns) * 2 * .pi + own
      return (side * cos(angle) + front * sin(angle)) * (Float(look.curl) * min(t * 4, 1))
    }

    // MARK: facing

    /// How far hair may be combed away from a strip and still face the way it does, in meters.
    private static let besideStrip: Float = 0.005

    /// Works out which way each point of the changed guides faces: away from the skin and out of the lock it is in, or
    /// out of the braid it is woven into. Hair along a modeled strip faces the way the strip does. The strands there get
    /// the room that the guides leave each other.
    private func face(_ guides: Guides,
                      changed: [Bool],
                      _ skin: Skin,
                      _ facing: inout [SIMD4<Float>])
    {
      let along = guides.along
      let centers = Braided(guides)
      let crowd = Crowd(guides)
      let moved = (0 ..< guides.count).filter { changed[$0] }
      facing.withUnsafeMutableBufferPointer
      { out in
        Kraken.concurrently(moved.count)
        { number in
          let guide = moved[number]
          for k in 0 ..< along
          {
            let i = guide * along + k
            let p = guides.points[i]
            let (room, edge) = crowd.room(at: p,
                                          k,
                                          within: max(spacing[guide] * 2, 0.003))
            let away = skin.outward(at: p, isRoot: k == 0)
            if guides.parts[guide] == 0, let front = strips?.nearest(to: p, within: Self.besideStrip)?.normal
            {
              out[i] = SIMD4(front, room)
              continue
            }

            let way = centers.outward(p,
                                      part: guides.parts[guide],
                                      k: k,
                                      or: k == 0 ? away : unit(away * 0.6 + edge, or: away))
            out[i] = SIMD4(way, room)
          }
        }
      }
    }
  }

  /// The middle of each braid, and of the three strands it is woven from, at every point along them.
  private nonisolated struct Braided
  {
    private var strands: [Int32: [SIMD3<Float>]] = [:]

    init(_ guides: Guides)
    {
      var counts: [Int32: Float] = [:]
      for guide in 0 ..< guides.count where guides.parts[guide] != 0
      {
        let part = guides.parts[guide]
        var sum = strands[part] ?? [SIMD3<Float>](repeating: .zero, count: guides.along)
        for k in 0 ..< guides.along
        {
          sum[k] += guides.points[guide * guides.along + k]
        }
        strands[part] = sum
        counts[part, default: 0] += 1
      }
      for (part, count) in counts
      {
        strands[part] = strands[part]?.map { $0 / count }
      }
    }

    func outward(_ p: SIMD3<Float>,
                 part: Int32,
                 k: Int,
                 or normal: SIMD3<Float>) -> SIMD3<Float>
    {
      guard part != 0, let own = strands[part]?[k] else { return normal }

      let first = (part - 1) / 3 * 3 + 1
      let all = (first ..< first + 3).compactMap { strands[$0]?[k] }
      let middle = all.reduce(.zero, +) / Float(max(all.count, 1))
      let out = unit(p - own, or: .zero) + unit(own - middle, or: .zero) * 0.6 + normal * 0.5
      return unit(out, or: normal)
    }
  }
}

private extension Kraken.Groom.Dice
{
  /// A random direction.
  nonisolated mutating func way() -> SIMD3<Float>
  {
    Kraken.Groom.unit(SIMD3(roll(), roll(), roll()) - 0.5, or: SIMD3(1, 0, 0))
  }
}
