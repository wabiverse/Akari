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
import HydraKit

extension Kraken.Groom
{
  /// Hair that was modeled as strips, each with uvs that run along it.
  nonisolated struct Strips
  {
    /// The middle of each strip from one end to the other.
    private(set) var lines: [[SIMD3<Float>]] = []

    /// Finds the strips of a mesh, without those shorter than `shortest`. `uvs` has a place for every point.
    init(points: [SIMD3<Float>],
         counts: [Int32],
         corners: [Int32],
         uvs: [SIMD2<Float>],
         shortest: Float)
    {
      let pieces = Self.pieces(counts, corners, of: points.count)
      var found = [[SIMD3<Float>]](repeating: [], count: pieces.count)
      found.withUnsafeMutableBufferPointer
      { found in
        Kraken.concurrently(pieces.count)
        { piece in
          // The uvs of a strip run along it one way and across it the other, and it is longer than it is wide.
          let ways = (0 ..< 2).map { Self.middle(of: pieces[piece], points, uvs, along: $0) }
          let line = ways.max { Kraken.Groom.length($0[...]) < Kraken.Groom.length($1[...]) } ?? []
          if line.count > 1, Kraken.Groom.length(line[...]) >= shortest { found[piece] = line }
        }
      }
      lines = found.filter { !$0.isEmpty }
    }

    /// The points of each part of a mesh that no face connects to the others.
    private static func pieces(_ counts: [Int32],
                               _ corners: [Int32],
                               of count: Int) -> [[Int]]
    {
      var parents = Array(0 ..< count)
      func top(_ point: Int) -> Int
      {
        var point = point
        while parents[point] != point
        {
          parents[point] = parents[parents[point]]
          point = parents[point]
        }
        return point
      }

      var first = 0
      for count in counts
      {
        let a = top(Int(corners[first]))
        for corner in corners[first + 1 ..< first + Int(count)]
        {
          parents[top(Int(corner))] = a
        }
        first += Int(count)
      }

      // The number of each piece is kept at the point that stands for it.
      var numbers = [Int](repeating: -1, count: count)
      var isTaken = [Bool](repeating: false, count: count)
      var pieces: [[Int]] = []
      for corner in corners where !isTaken[Int(corner)]
      {
        let point = Int(corner)
        let whole = top(point)
        isTaken[point] = true
        if numbers[whole] < 0
        {
          numbers[whole] = pieces.count
          pieces.append([])
        }
        pieces[numbers[whole]].append(point)
      }
      return pieces
    }

    /// Averages the points of a strip across it, step by step along one of its uvs.
    private static func middle(of piece: [Int],
                               _ points: [SIMD3<Float>],
                               _ uvs: [SIMD2<Float>],
                               along axis: Int) -> [SIMD3<Float>]
    {
      let places = piece.map { uvs[$0][axis] }
      guard let low = places.min(), let high = places.max(), high - low > 1e-6 else { return [] }

      let steps = min(max(piece.count / 3, 2), 256)
      var sums = [SIMD4<Float>](repeating: .zero, count: steps)
      for (point, place) in zip(piece, places)
      {
        let step = Int((high - place) / (high - low) * Float(steps - 1) + 0.5)
        sums[step] += SIMD4(points[point], 1)
      }
      return sums.filter { $0.w > 0 }.map { SIMD3($0.x, $0.y, $0.z) / $0.w }
    }

    /// Returns a guide along each strip, which starts at the end that is nearer to the skin.
    func guides(on skin: Skin) -> Guides
    {
      var starts = [Bool](repeating: true, count: lines.count)
      starts.withUnsafeMutableBufferPointer
      { starts in
        Kraken.concurrently(lines.count)
        { i in
          starts[i] = gap(lines[i][0], skin) <= gap(lines[i][lines[i].count - 1], skin) + 0.002
        }
      }

      let along = pointsNeeded
      var guides = Guides()
      guides.along = along
      for (line, starts) in zip(lines, starts)
      {
        guides.append(Kraken.Groom.resample(starts ? line : line.reversed(), to: along))
      }
      return guides
    }

    /// How far a guide may be from its strip on average before eyes can tell, in meters.
    private static let closeEnough: Float = 0.0003

    private func gap(_ p: SIMD3<Float>,
                     _ skin: Skin) -> Float
    {
      skin.nearest(to: p, within: .infinity).map { Akari.Math.distance($0.point, p) } ?? .infinity
    }

    /// The fewest points for which nearly all guides stay close enough to their strips.
    private var pointsNeeded: Int
    {
      let choices = [
        16,
        24,
        32,
        40,
        48,
      ]
      return choices.first
      { count in
        let close = lines.count { Self.miss(of: $0, with: count) < Self.closeEnough }
        return close * 20 >= lines.count * 19
      } ?? Guides.mostPoints
    }

    /// How far a guide with `count` points is from its strip on average.
    private static func miss(of line: [SIMD3<Float>],
                             with count: Int) -> Float
    {
      let fine = 192
      let exact = Kraken.Groom.resample(line, to: fine)
      let rough = Kraken.Groom.resample(Kraken.Groom.resample(line, to: count), to: fine)
      return zip(exact, rough).reduce(0) { $0 + Akari.Math.distance($1.0, $1.1) } / Float(fine)
    }
  }
}

// MARK: reading

extension Kraken.Groom.Opened
{
  /// Returns a guide along every strip of hair that other meshes hold, and which of the meshes have any.
  nonisolated func strips(in paths: [String],
                          on stage: UsdStage,
                          shortest: Double,
                          time: Double) throws(Kraken.Groom.Refusal) -> (guides: Kraken.Groom.Guides, meshes: [String])
  {
    guard let prim = Kraken.SceneEdit.prim(stage, mesh) else { throw .notMesh }

    var found = Kraken.Groom.Guides()
    var used: [String] = []
    for path in paths where path != mesh
    {
      let cage = Kraken.Modifiers.cage(stage, path, time)
      let uvs = Kraken.SceneEdit.pointUVs(stage,
                                          path,
                                          corners: cage.indices,
                                          count: cage.points.count / 3)
      guard cage.valid,
            let points = made(path,
                              beside: prim,
                              on: stage,
                              time: time),
            uvs.count == points.count else { continue }

      let strips = Kraken.Groom.Strips(points: points,
                                       counts: cage.counts,
                                       corners: cage.indices,
                                       uvs: uvs,
                                       shortest: Float(shortest))
      let new = strips.guides(on: skin)
      guard new.count > 0 else { continue }

      used.append(path)
      found = found.joined(with: new)
    }
    guard found.count > 0 else { throw .noStrips }

    return (found, used)
  }
}
