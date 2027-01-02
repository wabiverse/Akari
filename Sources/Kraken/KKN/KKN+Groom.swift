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
  /// Hair that is grown, cut and combed by hand.
  ///
  /// The tools work on guides, a few thousand hairs at most. The strands that are drawn grow between them. Everything
  /// in here is measured in meters, in the space the mesh was made in, around the middle of the mesh.
  enum Groom
  {
    /// Why a mesh can't be groomed.
    enum Refusal: Error
    {
      case notMesh
      case noHair
      case noneBraided
      case noPath
      case noStrips

      nonisolated var why: String
      {
        switch self
        {
          case .notMesh: "pick a mesh to grow hair on"
          case .noHair: "this mesh has no hair to groom yet"
          case .noneBraided: "pick some hair with the Select brush before braiding it"
          case .noPath: "a braid needs a path of two places or more"
          case .noStrips: "select a mesh whose hair is made of strips with uvs along them"
        }
      }
    }

    /// What a brush can land on. The body is the skin and whatever else the hair rests on.
    enum Surface
    {
      case skin
      case body
      case hair
    }

    /// What a stroke does to the hair.
    enum Tool: String, CaseIterable
    {
      case add = "Add"
      case comb = "Comb"
      case grow = "Grow"
      case cut = "Cut"
      case smooth = "Smooth"
      case puff = "Puff"
      case clump = "Clump"
      case twist = "Twist"
      case select = "Select"
      case braid = "Braid"
      case delete = "Delete"

      /// The brushes by the way they work, as the viewport's toolbar sets them apart.
      static let groups: [[Tool]] = [
        [
          .add,
          .delete,
          .select,
        ],
        [
          .comb,
          .smooth,
          .grow,
          .cut,
        ],
        [
          .puff,
          .clump,
          .twist,
          .braid,
        ],
      ]

      /// The symbol it shows in the toolbar.
      var symbol: String
      {
        switch self
        {
          case .add: "plus"
          case .comb: "comb"
          case .grow: "arrow.up.and.down"
          case .cut: "scissors"
          case .smooth: Kraken.DrawnSymbol.smoothHair.rawValue
          case .puff: "cloud"
          case .clump: "arrow.triangle.merge"
          case .twist: "tornado"
          case .select: "lasso"
          case .braid: "infinity"
          case .delete: "trash"
        }
      }

      /// What the brush lands on under the pointer.
      var surface: Surface
      {
        switch self
        {
          case .add: .skin
          case .braid: .body
          default: .hair
        }
      }

      /// Whether it does the opposite with shift held.
      var hasOpposite: Bool
      {
        switch self
        {
          case .grow,
               .puff,
               .twist,
               .select: true
          case .add,
               .comb,
               .cut,
               .smooth,
               .clump,
               .braid,
               .delete: false
        }
      }
    }

    /// How the strands look that grow between the guides. Lengths are in meters.
    nonisolated struct Look: Equatable
    {
      /// How many strands grow around each guide.
      var strands = 48.0
      /// How thick a strand is at its root, and how much of that is left at its tip.
      var width = 0.00009
      var tip = 0.25
      /// How much the strands around a guide draw together toward their tips, from 0 to 1.
      var clumping = 0.35
      /// How wide the locks are that the hair falls into, and how tightly those hold together, from 0 to 1.
      var lockSize = 0.01
      var parting = 0.5
      /// How far strands stray sideways at their tips.
      var frizz = 0.002
      /// The radius of the curls, and how many turns each strand takes.
      var curl = 0.0
      var turns = 4.0
      /// How much shorter some strands are than their guide, from 0 to 1.
      var unevenness = 0.15
      /// How many strands go their own way, from 0 to 1.
      var flyaways = 0.03
      /// How far the hair thins out into short fine ones where it starts and ends on the skin, from 0 to 1.
      var hairline = 0.5
      /// How much light the hair scatters every way, which is what makes pale hair pale.
      var brightness = 0.6
      /// How bright the highlights are, and how far they spread along the strands in degrees.
      var shine = 0.6
      var roughness = 14.0
      var root = SIMD3<Float>(0.09, 0.045, 0.02)
      var end = SIMD3<Float>(0.22, 0.12, 0.055)
      /// How much the strands differ in brightness, from 0 to 1.
      var variation = 0.25
    }

    /// How a braid is woven. Lengths are in meters.
    nonisolated struct Weave: Equatable
    {
      /// How wide the braid is where it starts.
      var width = 0.035
      /// How much of that width is left at its end.
      var taper = 0.55
      /// How many times the strands cross each other. Without any, the hair is gathered into a lock or a ponytail.
      var crossings = 10.0
      /// How uneven the weave is and how far its hair strays, from 0 for a tight one to 1.
      var looseness = 0.3
      /// How much of the hair hangs loose below the braid, from 0 to 1.
      var tail = 0.12

      var isLock: Bool
      {
        crossings < 1
      }
    }

    /// The hairs that the tools work on, each with the same number of points from its root to its tip.
    nonisolated struct Guides: Equatable
    {
      static let fewestPoints = 4
      static let mostPoints = 192

      var along = 16
      var points: [SIMD3<Float>] = []
      /// Which strand of a braid each guide is woven into, or zero when it hangs loose. Each braid takes three.
      var parts: [Int32] = []
      /// Which guides are selected.
      var picked: [Bool] = []

      var count: Int
      {
        parts.count
      }

      func root(_ guide: Int) -> SIMD3<Float>
      {
        points[guide * along]
      }

      var roots: [SIMD3<Float>]
      {
        (0 ..< count).map(root)
      }

      func range(_ guide: Int) -> Range<Int>
      {
        guide * along ..< (guide + 1) * along
      }

      /// How far a point of a guide is from its root.
      func way(_ guide: Int,
               _ k: Int) -> SIMD3<Float>
      {
        points[guide * along + k] - points[guide * along]
      }

      mutating func append(_ points: [SIMD3<Float>],
                           part: Int32 = 0)
      {
        self.points += points
        parts.append(part)
        picked.append(false)
      }

      /// Keeps only the guides that `keeps` says yes to.
      mutating func filter(_ keeps: (Int) -> Bool)
      {
        let kept = (0 ..< count).filter(keeps)
        guard kept.count < count else { return }

        points = kept.flatMap { points[range($0)] }
        parts = kept.map { parts[$0] }
        picked = kept.map { picked[$0] }
      }

      /// Returns these guides and then the others, all with as many points as the finer ones have.
      func joined(with others: Guides) -> Guides
      {
        guard count > 0 else { return others }

        let along = max(along, others.along)
        let others = others.resampled(along)
        var all = resampled(along)
        all.points += others.points
        all.parts += others.parts
        all.picked += others.picked
        return all
      }

      /// Returns the same guides with another number of points along each.
      func resampled(_ count: Int) -> Guides
      {
        guard count != along else { return self }

        var out = self
        out.along = count
        out.points = (0 ..< self.count).flatMap { Groom.resample(Array(points[range($0)]), to: count) }
        return out
      }
    }

    // MARK: curves

    /// Returns points evenly spaced along a curve, over its first `length` or the whole of it.
    nonisolated static func resample(_ curve: [SIMD3<Float>],
                                     to count: Int,
                                     length: Float? = nil) -> [SIMD3<Float>]
    {
      guard let first = curve.first else { return [] }

      var reached: [Float] = [0]
      for (a, b) in zip(curve, curve.dropFirst())
      {
        reached.append(reached[reached.count - 1] + Akari.Math.distance(a, b))
      }

      let whole = min(length ?? .infinity, reached[reached.count - 1])
      guard whole > 0, count > 1 else { return [SIMD3<Float>](repeating: first, count: count) }

      var piece = 0
      return (0 ..< count).map
      { k in
        let at = whole * Float(k) / Float(count - 1)
        while piece < curve.count - 2, reached[piece + 1] < at
        {
          piece += 1
        }
        let span = reached[piece + 1] - reached[piece]
        return Akari.Math.mix(curve[piece],
                              curve[piece + 1],
                              span > 0 ? min((at - reached[piece]) / span, 1) : 0)
      }
    }

    nonisolated static func length(_ curve: ArraySlice<SIMD3<Float>>) -> Float
    {
      zip(curve, curve.dropFirst()).reduce(0) { $0 + Akari.Math.distance($1.0, $1.1) }
    }

    /// Returns `v` at length one, or `other` when it has no length.
    nonisolated static func unit(_ v: SIMD3<Float>,
                                 or other: SIMD3<Float>) -> SIMD3<Float>
    {
      let length = Akari.Math.length(v)
      return length > 1e-9 ? v / length : other
    }
  }
}

extension Kraken.Groom
{
  /// Random numbers that come out the same for the same seed, so that hair never changes by itself.
  nonisolated struct Dice
  {
    private var state: UInt64

    init(_ seeds: Int...)
    {
      state = seeds.reduce(0x9E37_79B9_7F4A_7C15) { ($0 ^ UInt64(bitPattern: Int64($1))) &* 0xBF58_476D_1CE4_E5B9 }
    }

    /// The next number from 0 up to 1.
    mutating func roll() -> Float
    {
      state &+= 0x9E37_79B9_7F4A_7C15
      var mixed = state
      mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
      mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
      return Float((mixed ^ (mixed >> 31)) >> 40) / Float(1 << 24)
    }

    mutating func roll(_ range: ClosedRange<Float>) -> Float
    {
      range.lowerBound + roll() * (range.upperBound - range.lowerBound)
    }
  }
}
