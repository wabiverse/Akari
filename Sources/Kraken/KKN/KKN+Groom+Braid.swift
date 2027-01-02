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
  /// The line a braid follows, with which way is out and which is sideways at every place along it.
  private nonisolated struct Rail
  {
    private let places: [SIMD3<Float>]
    private let outs: [SIMD3<Float>]
    let length: Float

    /// Lays a line along `path`, high enough that hair which reaches `height` to both sides of it lies on the skin and
    /// not in it. The line faces one way over a stretch as long as the hair is wide.
    init(_ path: [SIMD3<Float>],
         height: Float,
         width: Float,
         _ skin: Skin,
         _ bodies: Skin?)
    {
      let count = 64
      var line = Kraken.Groom.resample(path, to: count)
      var outs = line.map { Self.out($0, skin, bodies) }
      let wide = width * Float(count) / max(Kraken.Groom.length(line[...]), 1e-5)
      for _ in 0 ..< min(max(Int(wide * wide), 24), 400)
      {
        outs = Self.evened(outs).map { unit($0, or: SIMD3(0, 0, 1)) }
      }

      for i in line.indices
      {
        let lifted = line[i] + outs[i] * (height * 0.9)
        line[i] = bodies?.clear(skin.clear(lifted, by: height * 0.8),
                                by: height * 0.8) ?? skin.clear(lifted,
                                                                by: height * 0.8)
      }
      // Hair bridges the folds of cloth under it, so the line is evened out a good way past each of them.
      for _ in 0 ..< 24
      {
        line = Self.evened(line)
      }

      places = line
      self.outs = outs
      length = Kraken.Groom.length(line[...])
    }

    private static func out(_ p: SIMD3<Float>,
                            _ skin: Skin,
                            _ bodies: Skin?) -> SIMD3<Float>
    {
      let near = [
        skin.nearest(to: p, within: 0.3),
        bodies?.nearest(to: p, within: 0.3),
      ].compactMap(\.self)
      let best = near.min { Akari.Math.distance($0.point, p) < Akari.Math.distance($1.point, p) }
      return best?.normal ?? unit(p - skin.middle, or: SIMD3(0, 0, 1))
    }

    private static func evened(_ line: [SIMD3<Float>]) -> [SIMD3<Float>]
    {
      line.indices.map
      { i in
        i == 0 || i == line.count - 1 ? line[i] : line[i] * 0.5 + (line[i - 1] + line[i + 1]) * 0.25
      }
    }

    /// The place `t` of the way along, from 0 to 1, with its ways along, out and sideways.
    func at(_ t: Float) -> (place: SIMD3<Float>, along: SIMD3<Float>, out: SIMD3<Float>, side: SIMD3<Float>)
    {
      let at = min(max(t, 0), 1) * Float(places.count - 1)
      let from = min(Int(at), places.count - 2)
      let part = at - Float(from)
      let along = unit(places[min(from + 2, places.count - 1)] - places[max(from - 1, 0)],
                       or: SIMD3(0, -1, 0))
      let out = Akari.Math.mix(outs[from], outs[from + 1], part)
      let side = unit(Akari.Math.cross(along, out), or: SIMD3(1, 0, 0))
      return (Akari.Math.mix(places[from], places[from + 1], part),
              along,
              Akari.Math.cross(side, along),
              side)
    }
  }

  /// How high a lock is for how wide it is, since a comb leaves it flat.
  private nonisolated static let lockHeight: Float = 0.4

  /// Weaves the selected guides into a braid along a path over the skin, in the space of the guides.
  nonisolated static func braid(_ guides: inout Guides,
                                along path: [SIMD3<Float>],
                                _ weave: Weave,
                                on skin: Skin,
                                _ bodies: Skin?) throws(Refusal)
  {
    guard path.count > 1, length(path[...]) > 0.01 else { throw .noPath }

    let chosen = (0 ..< guides.count).filter { guides.picked[$0] }
    guard chosen.count >= 3 else { throw .noneBraided }

    let rail = Rail(path,
                    height: Float(weave.width) / 2 * (weave.isLock ? Self.lockHeight : 1),
                    width: Float(weave.width),
                    skin,
                    bodies)
    let start = rail.at(0)
    let gathered = chosen.reduce(0) { $0 + Akari.Math.distance(guides.root($1), start.place) } / Float(chosen.count)
    let share = gathered / (rail.length + gathered)
    guides = guides.resampled(pointsNeeded(by: weave,
                                           gathering: share,
                                           atLeast: guides.along,
                                           among: guides.count))
    // All of the hair enters the braid at the same point of its guides, so that hairs side by side stay side by side.
    let gather = min(max(Int(Float(guides.along) * share), 3), guides.along / 2)
    // Hair from the left goes into the left strand, so that none of it crosses on its way there.
    let across = chosen.sorted
    {
      Akari.Math.dot(guides.root($0) - start.place, start.side) < Akari.Math.dot(guides.root($1) - start.place, start.side)
    }

    let first = ((guides.parts.max() ?? 0) + 2) / 3 * 3 + 1
    let third = (across.count + 2) / 3
    let woven = across.enumerated().map
    { place, guide in
      // A lock is one strand that holds all of the hair.
      let strand = weave.isLock ? 0 : min(place / third, 2)
      let size = weave.isLock ? across.count : min(third, across.count - strand * third)
      let curve = Self.woven(guide,
                             root: guides.root(guide),
                             strand: strand,
                             place: Float(place - strand * third) / Float(max(size, 1)),
                             number: place,
                             gather: gather,
                             along: guides.along,
                             rail,
                             weave,
                             skin,
                             bodies)
      return (guide, strand, curve)
    }

    for (guide, strand, curve) in woven
    {
      guides.points.replaceSubrange(guides.range(guide), with: curve)
      guides.parts[guide] = first + Int32(strand)
      guides.picked[guide] = false
    }
  }

  /// How many points each of `count` guides needs to bend smoothly through every crossing, when `share` of its length is
  /// on the way to the braid.
  private nonisolated static func pointsNeeded(by weave: Weave,
                                               gathering share: Float,
                                               atLeast fewest: Int,
                                               among count: Int) -> Int
  {
    let forBraid = Float(weave.crossings) / 3 * 12
    let all = forBraid / max((1 - share) * (1 - Float(weave.tail)), 1e-4)
    // All of the hair gets as many points, so there has to be room left to draw ten strands for each.
    let room = max(Growth.mostPoints / (max(count, 1) * 10), 64)
    return max(fewest, min(Int(all.rounded(.up)), room, Guides.mostPoints))
  }

  /// How far a strand has turned around the middle of its braid, `t` of the way along. A loose braid is woven unevenly.
  private nonisolated static func phase(of strand: Int,
                                        _ t: Float,
                                        _ weave: Weave) -> Float
  {
    let woven = min(max(t / (1 - Float(weave.tail)), 0), 1)
    let turns = woven * Float(weave.crossings) / 3
    let uneven = sin(turns * 4.1) * 0.05 * Float(weave.looseness)
    return (turns + uneven + Float(strand) / 3) * 2 * .pi + .pi
  }

  /// The middle of a strand where it swings from side to side and over and under the others.
  private nonisolated static func middle(of strand: Int,
                                         _ t: Float,
                                         _ line: (place: SIMD3<Float>, along: SIMD3<Float>, out: SIMD3<Float>, side: SIMD3<Float>),
                                         _ swing: Float,
                                         _ weave: Weave) -> SIMD3<Float>
  {
    let turn = phase(of: strand, t, weave)
    return line.place + line.side * (swing * cos(turn)) + line.out * (swing * 0.75 * sin(2 * turn))
  }

  /// The way one guide takes from its root over the skin and down the braid. Its first `gather` points are on the way to
  /// the braid, and the rest are in it.
  private nonisolated static func woven(_ guide: Int,
                                        root: SIMD3<Float>,
                                        strand: Int,
                                        place: Float,
                                        number: Int,
                                        gather: Int,
                                        along: Int,
                                        _ rail: Rail,
                                        _ weave: Weave,
                                        _ skin: Skin,
                                        _ bodies: Skin?) -> [SIMD3<Float>]
  {
    // Each guide keeps one place across its strand, spread the way seeds lie in a sunflower. In a lock it stays in line
    // with where it grows instead, as if a comb had just gone through.
    let spread = SIMD2(place.squareRoot(), Float(number) * 2.399_963)
    var dice = Dice(guide, number)
    let sideways = place * 2 - 1
    let raised = (dice.roll() * 2 - 1) * (1 - sideways * sideways).squareRoot() * Self.lockHeight
    // Hair that hangs loose at the end is never all the same length.
    let shorter = dice.roll()
    let reach = 1 - Float(weave.tail) * 0.45 * shorter * shorter
    let astray = SIMD3(dice.roll() * 2 * .pi, dice.roll() * 2 * .pi, dice.roll())
    func inBraid(_ t: Float) -> SIMD3<Float>
    {
      let line = rail.at(t)
      let braided = 1 - Float(weave.tail)
      let radius = Float(weave.width) / 2 * (1 - (1 - Float(weave.taper)) * min(t / braided, 1))

      // Below the braid the strands come together, and the hair thins out to its tips.
      let below = max((t - braided) / max(1 - braided, 1e-4), 0)
      if weave.isLock
      {
        return line.place + (line.side * sideways + line.out * raised) * (radius * (1 - below * below * 0.7))
      }

      let loose = Float(weave.looseness)
      let apart = 1 - min(below * 3, 1)
      let middle = Self.middle(of: strand,
                               t,
                               line,
                               radius * 0.52 * apart,
                               weave)
      let ahead = Self.middle(of: strand,
                              t + 0.004,
                              rail.at(t + 0.004),
                              radius * 0.52 * apart,
                              weave)

      // A strand is broad and flat where it lies on top, and squeezed thin where it goes under the others.
      let turn = Self.phase(of: strand, t, weave)
      let uneven = sin(turn * 0.7 + Float(strand) * 2.1) * 0.25 * loose
      let size = (1 + (sin(2 * turn) * 0.18 + uneven) * apart) * (1 + (1 - apart) * 0.3) * (1 - below * below * 0.7)
      let thick = radius * 0.5 * size
      let way = unit(ahead - middle, or: line.along)
      let broad = unit(Akari.Math.cross(way, line.out), or: line.side)
      let high = Akari.Math.cross(broad, way)

      // Loose hair doesn't keep its place, and some of it slides out at the sides.
      let drift = SIMD2(sin(t * 23 + astray.x), sin(t * 17 + astray.y)) * (0.45 * loose)
      let slip = 1 + loose * astray.z * astray.z * 0.6
      let place = SIMD2(cos(spread.y), sin(spread.y)) * (spread.x * slip) + drift
      return middle + (broad * (place.x * 1.15) + high * (place.y * 0.8)) * thick
    }

    let into = inBraid(0)
    let apart = Akari.Math.distance(root, into)
    let from = into - root
    let onward = unit(inBraid(0.02) - into, or: rail.at(0).along) * apart
    let depth = Float(weave.width) * (weave.isLock ? (raised / Self.lockHeight + 1) * 0.05 : spread.x * 0.3)
    var curve = (0 ..< gather).map
    { k -> SIMD3<Float> in
      let t = Float(k) / Float(gather)
      guard k > 0 else { return root }

      // It bends into the way the braid goes and doesn't turn a corner there.
      let bend = t * t * (t - 1)
      let p = root + from * (t * t * (3 - 2 * t) + t * (1 - t) * (1 - t)) + onward * bend

      let height = gap(guide, 4) + depth * t
      return bodies?.clear(skin.clear(p,
                                      by: height,
                                      within: 0.15),
                           by: height) ?? skin.clear(p,
                                                     by: height,
                                                     within: 0.15)
    }

    let steps = along - gather
    curve += (0 ..< steps).map { inBraid(Float($0) / Float(steps - 1) * reach) }
    return curve
  }

  /// Lets the selected guides, or all when none is, out of the braids they are woven into.
  nonisolated static func unbraid(_ guides: inout Guides)
  {
    let isAll = !guides.picked.contains(true)
    for guide in 0 ..< guides.count where isAll || guides.picked[guide]
    {
      guides.parts[guide] = 0
    }
  }
}
