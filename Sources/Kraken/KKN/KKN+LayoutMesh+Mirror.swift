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

extension Kraken.EditMesh
{
  /// How the points follow each other while the mesh is changed the same on both sides of an axis.
  struct Mirroring
  {
    /// The points on the far side, which point each one follows, and what flips that one over to it.
    fileprivate(set) var followers: [(point: Int, leader: Int, flip: SIMD3<Float>)] = []
    /// The selected points that lie in the middle, with zeros for the axes they stay in the middle of.
    fileprivate(set) var centered: [(point: Int, hold: SIMD3<Float>)] = []
    /// The selected points that move on their own.
    fileprivate(set) var leaders: [Int] = []
  }

  /// Pairs the selected points with the points across from them. Where both of a pair are selected, the side that most
  /// of the selection is on leads.
  func mirroring(across mirror: Kraken.MirrorAxes) -> Mirroring
  {
    guard !mirror.axes.isEmpty, !verts.isEmpty else { return Mirroring(leaders: Array(verts)) }

    let places = Places(points)
    let middle = verts.reduce(into: .zero) { $0 += points[$1] }
    let flips = Array(mirror.sides.dropFirst())
    var mirroring = Mirroring()

    func isLed(_ v: Int) -> Bool
    {
      let p = points[v]
      var flip = SIMD3<Float>.one
      for axis in mirror.ordered.map(\.rawValue) where abs(p[axis]) > places.reach
        && (p[axis] < 0) != (middle[axis] < 0)
      {
        flip[axis] = -1
      }
      guard flip != .one, let leader = places.point(at: p * flip) else { return false }

      return leader != v && verts.contains(leader)
    }

    for v in verts.sorted() where !isLed(v)
    {
      let p = points[v]
      mirroring.leaders.append(v)

      var hold = SIMD3<Float>.one
      for axis in mirror.ordered.map(\.rawValue) where abs(p[axis]) <= places.reach
      {
        hold[axis] = 0
      }
      if hold != .one { mirroring.centered.append((v, hold)) }

      for flip in flips
      {
        guard let other = places.point(at: p * flip), other != v else { continue }

        mirroring.followers.append((other, v, flip))
      }
    }

    let leaders = Set(mirroring.leaders)
    mirroring.followers.removeAll { leaders.contains($0.point) }
    return mirroring
  }

  /// Moves the selected points by `change`, and the ones that follow them to match.
  mutating func move(by change: Akari.Math.Double4x4,
                     _ mirroring: Mirroring)
  {
    for v in mirroring.leaders
    {
      let p = change * SIMD4(SIMD3<Double>(points[v]), 1)
      points[v] = SIMD3<Float>(SIMD3(p.x, p.y, p.z))
    }
    for (v, hold) in mirroring.centered
    {
      points[v] *= hold
    }
    for (v, leader, flip) in mirroring.followers
    {
      points[v] = points[leader] * flip
    }
  }

  /// The points of a mesh by where they are, for finding the one at a place.
  private struct Places
  {
    private let points: [SIMD3<Float>]
    private var cells: [SIMD3<Int32>: [Int]] = [:]

    /// How far from a place a point still counts as being there.
    let reach: Float

    init(_ points: [SIMD3<Float>])
    {
      self.points = points
      let low = points.reduce(SIMD3(repeating: Float.infinity)) { Akari.Math.min($0, $1) }
      let high = points.reduce(SIMD3(repeating: -Float.infinity)) { Akari.Math.max($0, $1) }
      reach = max((high - low).max() * 1e-4, 1e-7)
      cells.reserveCapacity(points.count)
      for (i, p) in points.enumerated()
      {
        cells[cell(p), default: []].append(i)
      }
    }

    private func cell(_ p: SIMD3<Float>) -> SIMD3<Int32>
    {
      SIMD3<Int32>((p / (reach * 4)).rounded(.down))
    }

    func point(at place: SIMD3<Float>) -> Int?
    {
      let low = cell(place - reach)
      let high = cell(place + reach)
      var best: (point: Int, distance: Float)?
      for x in low.x ... high.x
      {
        for y in low.y ... high.y
        {
          for z in low.z ... high.z
          {
            for i in cells[SIMD3(x, y, z)] ?? []
            {
              let distance = Akari.Math.length(points[i] - place)
              if distance <= reach, distance < best?.distance ?? .infinity { best = (i, distance) }
            }
          }
        }
      }
      return best?.point
    }
  }
}
