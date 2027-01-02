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
  /// Where the corners of a mesh's faces lie on its picture. The picture goes from 0 to 1 both ways, with v up.
  struct UVMap: Equatable
  {
    /// The points around each face.
    let faces: [[Int]]
    /// Where the corners of each face start in `places`.
    let starts: [Int]
    /// One place for each corner of each face.
    var places: [SIMD2<Float>]

    init(faces: [[Int]],
         places: [SIMD2<Float>] = [])
    {
      self.faces = faces
      var starts: [Int] = []
      starts.reserveCapacity(faces.count)
      var count = 0
      for face in faces
      {
        starts.append(count)
        count += face.count
      }
      self.starts = starts
      self.places = places.count == count ? places : [SIMD2<Float>](repeating: .zero, count: count)
    }

    func corners(of face: Int) -> Range<Int>
    {
      starts[face] ..< starts[face] + faces[face].count
    }

    /// The face that each corner belongs to.
    var owners: [Int]
    {
      faces.indices.flatMap { [Int](repeating: $0, count: faces[$0].count) }
    }

    /// The point of the mesh that each corner is at.
    var points: [Int]
    {
      faces.flatMap(\.self)
    }

    // MARK: what hangs together

    /// Corners closer than this on the picture count as one.
    static let reach: Float = 1e-5

    /// Every corner's number, which is the same for corners at one point of the mesh that also share their place.
    func welds() -> [Int]
    {
      struct Spot: Hashable
      {
        var point: Int
        var place: SIMD2<Int32>
      }
      var known: [Spot: Int] = [:]
      known.reserveCapacity(places.count)
      return zip(points, places).map
      { point, place in
        let rounded = (place / Self.reach / 8).rounded(.toNearestOrAwayFromZero)
        let held = rounded.clamped(lowerBound: SIMD2(repeating: -2e9), upperBound: SIMD2(repeating: 2e9))
        let spot = Spot(point: point, place: SIMD2(Int32(held.x), Int32(held.y)))
        if let weld = known[spot] { return weld }

        let weld = known.count
        known[spot] = weld
        return weld
      }
    }

    /// The faces that hang together on the picture, as groups of face numbers.
    func islands() -> [[Int]]
    {
      let welds = welds()
      struct Side: Hashable
      {
        var a: Int
        var b: Int
      }
      var sides: [Side: Int] = [:]
      var groups = Groups(faces.count)
      for f in faces.indices
      {
        let corners = corners(of: f)
        for c in corners
        {
          let next = c + 1 == corners.upperBound ? corners.lowerBound : c + 1
          let side = Side(a: min(welds[c], welds[next]), b: max(welds[c], welds[next]))
          if let other = sides[side] { groups.join(f, other) } else { sides[side] = f }
        }
      }
      return groups.lists
    }

    /// The smallest box around some faces.
    func bounds(of list: [Int]) -> (low: SIMD2<Float>, high: SIMD2<Float>)
    {
      var low = SIMD2<Float>(repeating: .infinity)
      var high = SIMD2<Float>(repeating: -.infinity)
      for f in list
      {
        for c in corners(of: f)
        {
          low = Akari.Math.min(low, places[c])
          high = Akari.Math.max(high, places[c])
        }
      }
      return (low, high)
    }

    /// The area of a face on the picture, which is below zero where it lies upside down.
    func area(_ face: Int) -> Float
    {
      Self.area(places[corners(of: face)])
    }

    static func area(_ places: ArraySlice<SIMD2<Float>>) -> Float
    {
      guard var last = places.last else { return 0 }

      var sum: Float = 0
      for place in places
      {
        sum += last.x * place.y - place.x * last.y
        last = place
      }
      return sum * 0.5
    }

    // MARK: moving parts of it

    /// Moves some corners by a turn and a scale around `pivot`, and then by `step`.
    mutating func move(_ corners: some Sequence<Int>,
                       around pivot: SIMD2<Float> = .zero,
                       turn: Float = 0,
                       scale: SIMD2<Float> = .one,
                       by step: SIMD2<Float> = .zero)
    {
      let c = cos(turn)
      let s = sin(turn)
      for i in corners
      {
        let d = (places[i] - pivot) * scale
        places[i] = pivot + SIMD2(d.x * c - d.y * s, d.x * s + d.y * c) + step
      }
    }

    /// Gives every island the size on the picture that it has on the mesh.
    mutating func average(_ islands: [[Int]],
                          over points: [SIMD3<Float>])
    {
      for island in islands
      {
        let wide = island.reduce(Float.zero) { $0 + abs(area($1)) }
        let real = island.reduce(Float.zero) { $0 + Self.area(faces[$1], points) }
        guard wide > 1e-12, real > 0 else { continue }

        let (low, high) = bounds(of: island)
        move(island.flatMap { Array(corners(of: $0)) },
             around: (low + high) * 0.5,
             scale: SIMD2(repeating: (real / wide).squareRoot()))
      }
    }

    /// Lays the islands side by side so that they fill the picture, with `margin` of its width between them.
    mutating func pack(_ islands: [[Int]],
                       margin: Float = 0.005,
                       turns: Bool = true)
    {
      guard !islands.isEmpty else { return }

      var boxes: [UVPacker.Box] = []
      for (i, island) in islands.enumerated()
      {
        let corners = island.flatMap { Array(self.corners(of: $0)) }
        if turns { move(corners, turn: -UVPacker.turn(of: corners.map { places[$0] })) }

        let (low, high) = bounds(of: island)
        move(corners, by: -low)
        boxes.append(UVPacker.Box(id: i, size: high - low))
      }

      let packed = UVPacker.pack(boxes, margin: margin)
      let end = packed.spots.reduce(SIMD2<Float>.zero)
      { end, spot in
        let size = boxes[spot.id].size * packed.scale
        return Akari.Math.max(end, spot.place + (spot.isTurned ? SIMD2(size.y, size.x) : size))
      }
      // what is left over goes evenly around
      let inset = (1 - margin * 0.5 - end) * 0.5
      for spot in packed.spots
      {
        let corners = islands[spot.id].flatMap { Array(self.corners(of: $0)) }
        if spot.isTurned
        {
          // a quarter turn keeps the picture the right way round
          let height = boxes[spot.id].size.y
          for c in corners
          {
            places[c] = SIMD2(height - places[c].y, places[c].x)
          }
        }
        move(corners,
             scale: SIMD2(repeating: packed.scale),
             by: spot.place + inset)
      }
    }

    static func area(_ face: [Int],
                     _ points: [SIMD3<Float>]) -> Float
    {
      guard face.count > 2 else { return 0 }

      var sum = SIMD3<Float>.zero
      let a = points[face[0]]
      for i in 1 ..< face.count - 1
      {
        sum += Akari.Math.cross(points[face[i]] - a, points[face[i + 1]] - a)
      }
      return Akari.Math.length(sum) * 0.5
    }
  }

  /// Numbers that are joined into groups.
  struct Groups
  {
    private var parents: [Int]

    init(_ count: Int)
    {
      parents = Array(0 ..< count)
    }

    mutating func root(_ i: Int) -> Int
    {
      var i = i
      while parents[i] != i
      {
        parents[i] = parents[parents[i]]
        i = parents[i]
      }
      return i
    }

    mutating func join(_ a: Int,
                       _ b: Int)
    {
      let (a, b) = (root(a), root(b))
      if a != b { parents[max(a, b)] = min(a, b) }
    }

    /// The members of every group, in order.
    var lists: [[Int]]
    {
      var groups = self
      var numbers: [Int: Int] = [:]
      var lists: [[Int]] = []
      for i in parents.indices
      {
        let root = groups.root(i)
        if let number = numbers[root] { lists[number].append(i) }
        else
        {
          numbers[root] = lists.count
          lists.append([i])
        }
      }
      return lists
    }
  }

  /// Fits boxes into a square.
  enum UVPacker
  {
    struct Box
    {
      var id: Int
      var size: SIMD2<Float>
    }

    struct Spot
    {
      var id: Int
      var place: SIMD2<Float>
      var isTurned: Bool
    }

    /// Returns where each box goes in a square from 0 to 1, and the scale that makes them fit.
    static func pack(_ boxes: [Box],
                     margin: Float) -> (spots: [Spot], scale: Float)
    {
      let total = boxes.reduce(Float.zero) { $0 + $1.size.x * $1.size.y }
      let widest = boxes.reduce(Float.zero) { max($0, min($1.size.x, $1.size.y)) }
      let longest = boxes.reduce(Float.zero) { max($0, $1.size.max()) }
      guard longest > 0 else { return (boxes.map { Spot(id: $0.id, place: .zero, isTurned: false) }, 1) }

      // tall boxes first, so each row wastes little above it
      let standing = boxes.map
      { box in
        (id: box.id,
         size: SIMD2(box.size.min(), box.size.max()),
         isTurned: box.size.x > box.size.y)
      }
      .sorted { $0.size.y > $1.size.y }

      var side = max(total.squareRoot(), widest, longest)
      while true
      {
        let gap = side * margin
        if let spots = fit(standing,
                           side: side,
                           gap: gap)
        {
          return (spots.map { Spot(id: $0.id, place: $0.place / side, isTurned: $0.isTurned) }, 1 / side)
        }
        side *= 1.03
      }
    }

    /// Places every box as low as it goes along the tops of the ones before it, or returns nil when they pile up too
    /// high.
    private static func fit(_ boxes: [(id: Int, size: SIMD2<Float>, isTurned: Bool)],
                            side: Float,
                            gap: Float) -> [Spot]?
    {
      var tops: [(x: Float, width: Float, y: Float)] = [(0, side, 0)]
      var spots: [Spot] = []
      for box in boxes
      {
        let size = box.size + gap
        var best: (at: Int, x: Float, y: Float)?
        for i in tops.indices
        {
          let x = tops[i].x
          guard x + size.x <= side + gap else { break }

          var y: Float = 0
          var k = i
          while k < tops.count, tops[k].x < x + size.x
          {
            y = max(y, tops[k].y)
            k += 1
          }
          if y + size.y <= side + gap, y < best?.y ?? .infinity { best = (i, x, y) }
        }
        guard let best else { return nil }

        spots.append(Spot(id: box.id,
                          place: SIMD2(best.x, best.y) + gap * 0.5,
                          isTurned: box.isTurned))

        // the box becomes the new top over the ones it covers
        let end = best.x + size.x
        var rest: [(x: Float, width: Float, y: Float)] = Array(tops[..<best.at])
        rest.append((best.x, size.x, best.y + size.y))
        for top in tops[best.at...] where top.x + top.width > end
        {
          let x = max(top.x, end)
          rest.append((x, top.x + top.width - x, top.y))
        }
        tops = rest
      }
      return spots
    }

    /// The angle of the smallest box around some places.
    static func turn(of places: [SIMD2<Float>]) -> Float
    {
      let hull = hull(of: places)
      guard hull.count > 2 else { return 0 }

      var best = (area: Float.infinity, turn: Float.zero)
      for i in hull.indices
      {
        let along = hull[(i + 1) % hull.count] - hull[i]
        let length = Akari.Math.length(along)
        guard length > 1e-9 else { continue }

        let x = along / length
        let y = SIMD2(-x.y, x.x)
        var low = SIMD2<Float>(repeating: .infinity)
        var high = SIMD2<Float>(repeating: -.infinity)
        for p in hull
        {
          let q = SIMD2(Akari.Math.dot(p, x), Akari.Math.dot(p, y))
          low = Akari.Math.min(low, q)
          high = Akari.Math.max(high, q)
        }
        let size = high - low
        let area = size.x * size.y
        // a tie keeps the first angle, so a square stays as it is
        if area < best.area * 0.9999 { best = (area, atan2(x.y, x.x)) }
      }
      // whole quarter turns would only lay it on another side
      let quarter = Float.pi / 2
      return best.turn - (best.turn / quarter).rounded() * quarter
    }

    private static func hull(of places: [SIMD2<Float>]) -> [SIMD2<Float>]
    {
      let sorted = Set(places).sorted { ($0.x, $0.y) < ($1.x, $1.y) }
      guard sorted.count > 2 else { return sorted }

      func half(_ places: some Sequence<SIMD2<Float>>) -> [SIMD2<Float>]
      {
        var out: [SIMD2<Float>] = []
        for p in places
        {
          while out.count > 1
          {
            let a = out[out.count - 1] - out[out.count - 2]
            let b = p - out[out.count - 2]
            guard a.x * b.y - a.y * b.x <= 0 else { break }

            out.removeLast()
          }
          out.append(p)
        }
        return Array(out.dropLast())
      }
      return half(sorted) + half(sorted.reversed())
    }
  }
}
