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
      /// How thick it is next to the others.
      var thickness: Float
      var isFlyaway: Bool
      /// Whether it starts above the skin, among other hair.
      var isAfloat: Bool
      /// Where it lies among the strands of its guide, across them and out of the hair, in a circle one wide.
      var place: SIMD2<Float>
      /// The same for the wisp it is in.
      var wisp: SIMD2<Float>
      /// The guide in the middle of the lock it falls into.
      var lock: Int32
      /// Random turns that the whole lock sways by, and how high it lies among the others.
      var lockTurns: SIMD3<Float>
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
      /// How much of that guide's length the strand has.
      var length: Float
    }

    let look: Look
    let roots: [Root]
    private let seeds: [Seed]
    /// As many points as the strands of one mesh can have and still be drawn at once.
    static let mostPoints = 6_000_000

    /// How far apart the guides grow around each of them.
    private let spacing: [Float]
    /// The modeled strips that some of the hair lies along.
    private let strips: Skin?

    var count: Int
    {
      seeds.count
    }

    /// How thick each strand is next to the others.
    var thicknesses: [Float]
    {
      seeds.map(\.thickness)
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

      let locks = Self.locks(guides, Float(look.lockSize))
      let edges = (0 ..< guides.count).map { Edge(of: $0, spacing[$0], guides, around) }

      let room = Self.mostPoints / max(guides.count * guides.along, 1)
      let each = max(min(Int(look.strands.rounded()), room), 1)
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
                                                     edges[guide],
                                                     locks[guide],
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
                             _ edge: Edge,
                             _ lock: Int32,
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
      var place = center + side * (cos(turn) * away) + front * (sin(turn) * away)

      // Past the last guides the hair thins out instead of ending in a line.
      let fine = isAfloat ? 0 : edge.fineness(at: &place,
                                              from: center,
                                              spacing,
                                              Float(look.hairline),
                                              &dice)
      guard dice.roll() >= fine * 0.6 else { return nil }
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

      let isFlyaway = dice.roll() < Float(look.flyaways)
      let among = Self.among(guide,
                             from: root - start,
                             spacing,
                             guides,
                             out: under.normal)
      let wisp = Self.wisp(around: among, of: guide)

      // Hair in one lock is about as long and as bright, and the hair in one wisp bends the same way.
      var ofLock = Dice(Int(lock), -1)
      var ofWisp = Dice(guide, -2, wisp.number)
      let uneven = dice.roll()
      let shorter = Float(look.unevenness) * (ofLock.roll() * 0.5 + uneven * uneven * 0.5)
      let shade = 1 + Float(look.variation) * ((ofLock.roll() * 2 - 1) * 0.6 + (dice.roll() * 2 - 1) * 0.4)
      let turns = SIMD4(ofWisp.roll(),
                        ofWisp.roll(),
                        ofWisp.roll(),
                        ofWisp.roll())
      let ownTurns = SIMD4(dice.roll(),
                           dice.roll(),
                           dice.roll(),
                           dice.roll())
      let own: Float = isFlyaway ? 1 : 0.4
      let ways = (unit(ofWisp.way() * (1 - own) + dice.way() * own, or: SIMD3(1, 0, 0)),
                  unit(ofWisp.way() * (1 - own) + dice.way() * own, or: SIMD3(0, 0, 1)))
      let seed = Seed(root: root,
                      guides: three,
                      weights: weights,
                      length: max((1 - shorter) * (1 - fine * (0.35 + dice.roll() * 0.6)), 0.03),
                      thickness: (1 - fine * 0.55) * (isFlyaway ? 0.7 : 0.85 + dice.roll() * 0.3),
                      isFlyaway: isFlyaway,
                      isAfloat: isAfloat,
                      place: among,
                      wisp: wisp.place,
                      lock: lock,
                      lockTurns: SIMD3(ofLock.roll(), ofLock.roll(), ofLock.roll()) * 2 * .pi,
                      turns: (turns + ownTurns * own) * 2 * .pi,
                      ways: ways,
                      shade: shade)
      let corners = skin.triangles[spot.triangle]
      return (seed, Root(corners: corners,
                         weights: SIMD3(1 - spot.u - spot.v, spot.u, spot.v),
                         guide: Int(three[0]),
                         length: seed.length))
    }

    /// Where a strand lies among those of its guide. Strands stay beside the ones they grow beside, and hair that grows
    /// further back along the way it falls lies under the hair in front of it.
    private static func among(_ guide: Int,
                              from offset: SIMD3<Float>,
                              _ spacing: Float,
                              _ guides: Guides,
                              out: SIMD3<Float>) -> SIMD2<Float>
    {
      let way = guides.way(guide, max(guides.along / 4, 1))
      let flat = unit(way - out * Akari.Math.dot(way, out),
                      or: unit(Akari.Math.cross(out, SIMD3(1, 0, 0.1)), or: SIMD3(0, 0, 1)))
      let side = Akari.Math.cross(flat, out)
      let place = SIMD2(Akari.Math.dot(offset, side), -Akari.Math.dot(offset, flat)) / max(spacing * 0.8, 1e-6)
      return place / max(Akari.Math.length(place), 1)
    }

    /// The wisp of a guide's strands that is nearest to one of them.
    private static func wisp(around place: SIMD2<Float>,
                             of guide: Int) -> (number: Int, place: SIMD2<Float>)
    {
      let count = 7
      var dice = Dice(guide, -3)
      let start = dice.roll() * 2 * .pi
      let middles = (0 ..< count).map
      { number in
        let turn = start + Float(number) * 2.399_963
        return SIMD2(cos(turn), sin(turn)) * ((Float(number) + 0.5) / Float(count)).squareRoot()
      }
      let number = middles.indices.min { Akari.Math.distance(middles[$0], place) < Akari.Math.distance(middles[$1], place) } ?? 0
      return (number, middles[number])
    }

    // MARK: locks

    /// Divides the guides into locks about `size` wide, and returns the guide in the middle of the one each belongs to.
    /// Hair only falls into one lock with hair that goes the same way, and in a braid only with hair of its own strand.
    private static func locks(_ guides: Guides,
                              _ size: Float) -> [Int32]
    {
      let order = (0 ..< guides.count).sorted
      { a, b in
        var (first, second) = (Dice(a, -4), Dice(b, -4))
        return first.roll() < second.roll()
      }
      let ways = (0 ..< guides.count).map { unit(guides.way($0, guides.along / 2), or: .zero) }
      var middles: [Int32: [Int]] = [:]
      var locks = [Int32](repeating: 0, count: guides.count)
      for guide in order
      {
        let part = guides.parts[guide]
        let others = middles[part, default: []].filter { Akari.Math.dot(ways[$0], ways[guide]) > 0.8 }
        let nearest = others.map { (middle: $0, away: Akari.Math.distance(guides.root($0), guides.root(guide))) }
          .min { $0.away < $1.away }
        if let nearest, nearest.away < size * 0.7 { locks[guide] = Int32(nearest.middle) }
        else
        {
          middles[part, default: []].append(guide)
          locks[guide] = Int32(guide)
        }
      }
      return locks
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
                || changed[Int(between.z)]
                || changed[Int(seeds[s].lock)] else { continue }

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
      let clumping = Float(look.clumping) * (seed.isFlyaway ? 0.2 : 1)
      let parting = Float(look.parting) * (seed.isFlyaway ? 0.3 : 1)

      let lockSize = Float(look.lockSize)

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
        let place = among(seed, t, parting)
        let among = (side * place.x + out * (place.y * 0.6 + 0.3)) * (room * 1.5)
        let settled = seed.isAfloat ? 1 : min(t * 6, 1)
        var p = Akari.Math.mix(blend(guides.points, from), blend(guides.points, to), part)
        p += Akari.Math.mix(offset, among, settled)

        let lock = lockPlace(of: seed,
                             at: t,
                             from,
                             to,
                             part,
                             guides)
        // Hair parts into locks a little way out of the skin.
        let hold = parting * Akari.Math.smoothstep(0, min(length * 0.5, 0.08), t * length)
        p = Akari.Math.mix(p, lock.middle, hold * 0.6)
        p += (side * lock.drift.x + out * lock.drift.y) * (hold * min(lockSize, room * 6) * 0.25)

        let center = Akari.Math.mix(guides.points[lead + from], guides.points[lead + to], part)
        // Woven hair only draws together where it hangs loose, at the end.
        p = Akari.Math.mix(p, center, clumping * (isWoven ? Akari.Math.smoothstep(0.7, 1, t) : t))

        let sway = SIMD2(sin(t * 7 + seed.turns.x), sin(t * 17 + seed.turns.y))
        p += (seed.ways.0 * sway.x + seed.ways.1 * sway.y * 0.4) * (frizz * t)
        if seed.isFlyaway { p += out * (frizz * t * (1 + sin(seed.turns.z))) }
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
        let rounder = (p - lock.middle) / max(lockSize * 0.5, Akari.Math.distance(p, lock.middle))
        normals[k] = unit(out + round * 0.35 * min(t * 3, 1) + rounder * hold * 0.7, or: SIMD3(0, 1, 0))
      }
    }

    /// Where a strand lies among those of its guide `t` of the way along, as its wisp draws together.
    private func among(_ seed: Seed,
                       _ t: Float,
                       _ parting: Float) -> SIMD2<Float>
    {
      Akari.Math.mix(seed.place, seed.wisp, parting * Akari.Math.smoothstep(0, 0.6, t) * 0.8)
    }

    /// The middle of the lock a strand falls into, and how far it drifts to the side and out of the hair. Each lock does
    /// so by itself and lies at its own height.
    private func lockPlace(of seed: Seed,
                           at t: Float,
                           _ from: Int,
                           _ to: Int,
                           _ part: Float,
                           _ guides: Guides) -> (middle: SIMD3<Float>, drift: SIMD2<Float>)
    {
      let first = Int(seed.lock) * guides.along
      let high = (sin(t * 7 + seed.lockTurns.y) + sin(seed.lockTurns.z)) * 0.5 + 0.5
      return (Akari.Math.mix(guides.points[first + from], guides.points[first + to], part),
              SIMD2(sin(t * 9 + seed.lockTurns.x), high))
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
    /// How far off the skin hair hangs freely, in meters.
    private static let free: Float = 0.06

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

            // Hair that lies on the skin faces the way the skin does. Further away from it, its own shape counts more.
            let gap = skin.nearest(to: p,
                                   within: Self.free).map { Akari.Math.distance($0.point, p) } ?? Self.free
            let loose = k == 0 ? 0 : Akari.Math.smoothstep(0.01, Self.free, gap)
            let ahead = guides.points[guide * along + min(k + 1, along - 1)]
            let behind = guides.points[guide * along + max(k - 1, 0)]
            let way = centers.outward(p,
                                      along: unit(ahead - behind, or: .zero),
                                      part: guides.parts[guide],
                                      k: k,
                                      or: unit(away + edge * (0.15 + loose * 0.85), or: away),
                                      loose: loose)
            out[i] = SIMD4(way, room)
          }
        }
      }
    }
  }

  /// How close to the edge of the hair a guide grows, and which way leads out of it.
  private nonisolated struct Edge
  {
    private var way = SIMD3<Float>.zero
    /// From 0 for a guide with others all around it to 1 for one at the very edge.
    private var amount: Float = 0

    init(of guide: Int,
         _ spacing: Float,
         _ guides: Guides,
         _ around: Neighbors)
    {
      let root = guides.root(guide)
      let near = around.nearest(to: root, count: 13).filter { $0.guide != guide && $0.distance < spacing * 4 }
      guard near.count > 3 else { return }

      // The others all lie to one side of a guide at the edge.
      let lean = near.reduce(SIMD3<Float>.zero)
      {
        $0 + unit(root - guides.root($1.guide),
                  or: .zero)
      } / Float(near.count)
      way = unit(lean, or: .zero)
      amount = Akari.Math.smoothstep(0.25, 0.6, Akari.Math.length(lean))
    }

    /// Moves some of the strands further out, and returns how fine the one at `place` is, from 0 to 1.
    func fineness(at place: inout SIMD3<Float>,
                  from center: SIMD3<Float>,
                  _ spacing: Float,
                  _ hairline: Float,
                  _ dice: inout Dice) -> Float
    {
      let soft = amount * hairline
      guard soft > 0 else { return 0 }

      if dice.roll() < 0.5
      {
        let far = dice.roll()
        place += way * (spacing * soft * far * far * 1.6)
      }
      let out = Akari.Math.dot(place - center, way) / spacing
      return soft * Akari.Math.smoothstep(-0.6, 1.4, out)
    }
  }

  /// The middle of each braid, and of the three strands it is woven from, at every point along them.
  private nonisolated struct Braided
  {
    /// How many points further along a place in the hair is compared with, to tell whether it still narrows.
    private static let ahead = 4

    private var strands: [Int32: [SIMD3<Float>]] = [:]
    /// How far the hair of each strand has come together along it, from 0 where it still lies on the head to 1.
    private var gathered: [Int32: [Float]] = [:]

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
      gather(guides, counts)
    }

    private mutating func gather(_ guides: Guides,
                                 _ counts: [Int32: Float])
    {
      var widths = strands.mapValues { [Float](repeating: 0, count: $0.count) }
      for guide in 0 ..< guides.count
      {
        let part = guides.parts[guide]
        guard let middle = strands[part], let count = counts[part] else { continue }

        for k in middle.indices
        {
          widths[part]?[k] += Akari.Math.distance(guides.points[guide * guides.along + k], middle[k]) / count
        }
      }

      gathered = widths.mapValues
      { widths in
        // Hair that still narrows is on its way into the braid, and the braid itself stays about as wide as it is.
        widths.indices.map
        { k in
          let next = widths[min(k + Self.ahead, widths.count - 1)]
          return 1 - Akari.Math.smoothstep(1.15, 1.5, widths[k] / max(next, 1e-5))
        }
      }
    }

    /// Which way hair at `p` faces that runs `along` a strand of a braid.
    func outward(_ p: SIMD3<Float>,
                 along: SIMD3<Float>,
                 part: Int32,
                 k: Int,
                 or normal: SIMD3<Float>,
                 loose: Float) -> SIMD3<Float>
    {
      guard part != 0,
            let own = strands[part]?[k],
            let gathered = gathered[part]?[k],
            gathered > 0 else { return normal }

      let first = (part - 1) / 3 * 3 + 1
      let all = (first ..< first + 3).compactMap { strands[$0]?[k] }
      let middle = all.reduce(.zero, +) / Float(max(all.count, 1))
      // A strand that crosses the middle is as near to it as it gets, so how far out the others are is what counts.
      let wide = all.reduce(0) { $0 + Akari.Math.distance($1, middle) } / Float(max(all.count, 1))
      let isLock = all.count < 2
      let across = p - own - along * Akari.Math.dot(p - own, along)
      let round = across / max(Akari.Math.length(across), 0.004)
      let out = isLock
        ? normal + round * (0.2 + loose * 0.8)
        : round + (own - middle) / max(wide, 1e-5) * 0.6 + normal * (1 - loose * 0.5)
      return unit(Akari.Math.mix(normal, unit(out, or: normal), gathered), or: normal)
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
