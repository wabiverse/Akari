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
import AkariRender
import Foundation
import HydraKit

extension Kraken.Cloth
{
  /// The plain garments a new one starts as.
  enum Pattern: String, CaseIterable
  {
    case robe = "Robe"
    case skirt = "Skirt"
    case cape = "Cape"
    case hood = "Hood"
    case sheet = "Sheet"
  }

  /// How finely a new garment is cut.
  enum Weave: String, CaseIterable
  {
    case coarse = "Coarse"
    case medium = "Medium"
    case fine = "Fine"

    /// How many squares go around the body.
    nonisolated var columns: Int
    {
      switch self
      {
        case .coarse: 36
        case .medium: 64
        case .fine: 112
      }
    }
  }

  /// A garment as it was cut, in the world.
  struct Piece
  {
    var points: [SIMD3<Double>]
    var counts: [Int32]
    var indices: [Int32]
    /// The points it hangs from.
    var pins: [Int] = []
    /// Where every corner lies on the flat cloth it was cut from, which goes from 0 to 1 both ways.
    var uvs: [Float] = []
  }

  /// Cuts garments to fit around a box in the world, whose front faces +z, or -y where z is up.
  struct Cutter
  {
    private let isZUp: Bool
    private let columns: Int
    private let least: SIMD3<Double>
    private let most: SIMD3<Double>

    nonisolated init(low: SIMD3<Double>,
                     high: SIMD3<Double>,
                     weave: Weave,
                     isZUp: Bool)
    {
      self.isZUp = isZUp
      columns = weave.columns

      // everything is laid out with y up, and turned once it is cut
      let a = isZUp ? SIMD3(low.x, low.z, -low.y) : low
      let b = isZUp ? SIMD3(high.x, high.z, -high.y) : high
      least = pointwiseMin(a, b)
      most = pointwiseMax(a, b)
    }

    nonisolated func cut(_ pattern: Pattern) -> Piece
    {
      switch pattern
      {
        case .robe: robe()
        case .skirt: skirt()
        case .cape: cape()
        case .hood: hood()
        case .sheet: sheet()
      }
    }

    // MARK: garments

    private nonisolated func robe() -> Piece
    {
      tube(from: 0.83, long: 0.8) { 0.55 + 0.75 * $0.squareRoot() }
    }

    private nonisolated func skirt() -> Piece
    {
      tube(from: 0.6, long: 0.56) { 0.68 + 0.6 * $0 }
    }

    /// Hangs from one shoulder around the back to the other.
    private nonisolated func cape() -> Piece
    {
      let top = height(0.84)
      let length = tall * 0.76

      var piece = weave(rows: rows(for: length),
                        across: columns * 2 / 3,
                        closed: false)
      { down, along in
        let turn = .pi / 2 + (along - 0.5) * .pi * 1.05
        let radius = girth * (0.75 + 0.6 * down)
        return SIMD3(middle.x - cos(turn) * radius,
                     top - down * length,
                     middle.z - sin(turn) * radius)
      }

      piece.pins = Array(0 ... columns * 2 / 3)
      return piece
    }

    /// Goes over the head from a peak behind it, and leaves the face open.
    private nonisolated func hood() -> Piece
    {
      let across = columns * 2 / 3
      let radius = tall * 0.095
      let center = SIMD3(middle.x, height(0.92), middle.z)

      var piece = weave(rows: columns / 3,
                        across: across,
                        closed: false)
      { down, along in
        let turn = -.pi / 2 + (along - 0.5) * .pi * 1.45
        let fall = (0.04 + 0.66 * down) * .pi
        let ring = sin(fall) * radius
        let peak = (1 - down) * radius * 0.25
        return center + SIMD3(cos(turn) * ring,
                              cos(fall) * radius * 1.25,
                              sin(turn) * ring * 1.2 - peak)
      }

      // it sits on the shoulders, so it is held by its hem
      piece.pins = Array(piece.points.count - across - 1 ..< piece.points.count)
      return piece
    }

    /// Lies flat above the body, ready to fall over it.
    private nonisolated func sheet() -> Piece
    {
      let side = max(max(size.x, size.z) * 1.7, 0.05)

      return weave(rows: columns,
                   across: columns,
                   closed: false)
      { down, along in
        SIMD3(middle.x + (along - 0.5) * side,
              most.y + tall * 0.08,
              middle.z + (down - 0.5) * side)
      }
    }

    // MARK: weaving

    /// A tube around the body, from a part of its height down, as wide as `flare` says all the way down.
    private nonisolated func tube(from top: Double,
                                  long: Double,
                                  flare: (Double) -> Double) -> Piece
    {
      let top = height(top)
      let length = tall * long

      var piece = weave(rows: rows(for: length),
                        across: columns,
                        closed: true)
      { down, along in
        let turn = along * 2 * .pi
        let radius = girth * flare(down)
        return SIMD3(middle.x - sin(turn) * radius,
                     top - down * length,
                     middle.z + cos(turn) * radius)
      }

      piece.pins = Array(0 ..< columns)
      return piece
    }

    /// Weaves squares in rows from the top down. `place` says where a point goes by how far down and along it is.
    private nonisolated func weave(rows: Int,
                                   across: Int,
                                   closed: Bool,
                                   _ place: (_ down: Double, _ along: Double) -> SIMD3<Double>) -> Piece
    {
      let wide = closed ? across : across + 1

      let points = (0 ... rows).flatMap
      { row in
        (0 ..< wide).map
        { column in
          turned(place(Double(row) / Double(rows), Double(column) / Double(across)))
        }
      }

      let indices = (0 ..< rows).flatMap
      { row in
        (0 ..< across).flatMap
        { column -> [Int32] in
          let next = (column + 1) % wide
          let above = row * wide
          let below = above + wide
          return [
            Int32(above + column),
            Int32(above + next),
            Int32(below + next),
            Int32(below + column),
          ]
        }
      }

      // a tube's last square ends at 1 and not back at 0, so the pattern doesn't run backward through it
      let uvs = (0 ..< rows).flatMap
      { row in
        (0 ..< across).flatMap
        { column -> [Float] in
          let left = Float(column) / Float(across)
          let right = Float(column + 1) / Float(across)
          let top = 1 - Float(row) / Float(rows)
          let bottom = 1 - Float(row + 1) / Float(rows)
          return [
            left,
            top,
            right,
            top,
            right,
            bottom,
            left,
            bottom,
          ]
        }
      }

      return Piece(points: points,
                   counts: [Int32](repeating: 4, count: rows * across),
                   indices: indices,
                   uvs: uvs)
    }

    // MARK: measures

    private nonisolated var size: SIMD3<Double>
    {
      most - least
    }

    private nonisolated var middle: SIMD3<Double>
    {
      (least + most) / 2
    }

    private nonisolated var tall: Double
    {
      max(size.y, 0.01)
    }

    /// How far a garment stands off the middle. Arms held out make a body wide, so it goes by the height too.
    private nonisolated var girth: Double
    {
      min(max(size.x, size.z) / 2 * 1.12, tall * 0.2)
    }

    private nonisolated func height(_ part: Double) -> Double
    {
      least.y + tall * part
    }

    /// How many rows keep the squares square.
    private nonisolated func rows(for length: Double) -> Int
    {
      let square = 2 * .pi * girth / Double(columns)
      return max(Int((length / max(square, 1e-6)).rounded()), 4)
    }

    private nonisolated func turned(_ point: SIMD3<Double>) -> SIMD3<Double>
    {
      isZUp ? SIMD3(point.x, -point.z, point.y) : point
    }
  }
}

extension Kraken.Cloth.Piece
{
  /// Adds the garment to the scene where it was cut, returning its path.
  nonisolated func write(_ stage: UsdStage,
                         named name: String) -> String
  {
    typealias Cloth = Kraken.Cloth
    typealias SceneEdit = Kraken.SceneEdit

    let home = SceneEdit.home(stage, under: nil)
    let path = SceneEdit.uniqueChild(stage, home.path, name)
    let always = Pixar.UsdTimeCode.Default()

    Kraken.Authoring.inDepartment(stage, for: path)
    {
      let mesh = UsdGeom.Mesh.define(stage, path: path)
      _ = mesh.CreateSubdivisionSchemeAttr(Pixar.VtValue(), false).Set(Tf.Token("catmullClark"), always)
      _ = mesh.CreateDoubleSidedAttr(Pixar.VtValue(), false).Set(true, always)

      var xforms = Pixar.UsdGeomXformCache(always)
      let toWorld = Cloth.scaled(xforms.GetLocalToWorldTransform(mesh.GetPrim()).simd,
                                 by: Cloth.meters(stage))
      let toMesh = Cloth.Pose.gf(toWorld).GetInverse().simd
      let own = points.map { SIMD3<Float>(Kraken.Rigging.place($0, toMesh)) }

      _ = SceneEdit.setMesh(stage,
                            path.string,
                            Cloth.flat(own),
                            counts,
                            indices)
      SceneEdit.setUVs(stage, path.string, uvs)
      mesh.GetPrim().akari.cloth.pins = Akari.PointNumbers(pins)
    }

    return path.string
  }
}
