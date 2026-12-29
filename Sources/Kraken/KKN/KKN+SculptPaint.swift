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

import CxxStdlib
import Foundation
import HydraKit

extension Kraken.SculptUSD
{
  /// The paint on a mesh, kept from before its points were rebuilt and spread over the new ones, so that remeshing a
  /// painted sculpt doesn't wash it clean.
  struct Paint
  {
    /// One painted value for every point, such as its color or its gloss.
    private struct Layer
    {
      let name: String
      let type: Pixar.SdfValueTypeName
      /// How many numbers each point has.
      let width: Int
      let values: [Float]
    }

    /// The number of old points that each new point takes its paint from.
    private static let near = 4

    private let points: [SIMD3<Float>]
    private let layers: [Layer]

    /// Returns the paint of a mesh, or nil when it has none on its points.
    static func read(_ prim: UsdPrim,
                     _ time: Pixar.UsdTimeCode) -> Paint?
    {
      guard let places = prim.attribute(named: Tf.Token("points")) else { return nil }

      let flat = Array(Pixar.HdAkariArrayNumbers(places, time.GetValue()))
      let points = stride(from: 0,
                          to: flat.count - 2,
                          by: 3).map { SIMD3(Float(flat[$0]), Float(flat[$0 + 1]), Float(flat[$0 + 2])) }
      let layers = [
        layer("displayColor", .color3fArray, 3),
        layer("akari:gloss", .floatArray, 1),
      ].compactMap(\.self)
      return layers.isEmpty ? nil : Paint(points: points, layers: layers)

      func layer(_ name: String,
                 _ type: Pixar.SdfValueTypeName,
                 _ width: Int) -> Layer?
      {
        let primvar = Pixar.UsdGeomPrimvarsAPI(prim).GetPrimvar(Tf.Token(name))
        guard primvar.HasValue(),
              primvar.GetInterpolation() == .vertex,
              let attribute = prim.attribute(named: Tf.Token("primvars:" + name))
        else { return nil }

        let values = Array(Pixar.HdAkariArrayNumbers(attribute, time.GetValue())).map { Float($0) }
        guard !values.isEmpty, values.count == points.count * width else { return nil }

        return Layer(name: name,
                     type: type,
                     width: width,
                     values: values)
      }
    }

    /// Writes the paint to a mesh for its new points.
    func spread(over places: [SIMD3<Float>],
                on prim: UsdPrim,
                _ time: Pixar.UsdTimeCode)
    {
      let shares = shares(at: places)
      let primvars = Pixar.UsdGeomPrimvarsAPI(prim)
      for layer in layers
      {
        let values = blend(layer, shares)
        let primvar = primvars.CreatePrimvar(Tf.Token(layer.name),
                                             layer.type,
                                             .vertex,
                                             -1)
        if layer.width == 3
        {
          let colors = stride(from: 0,
                              to: values.count,
                              by: 3).map { SIMD3(values[$0], values[$0 + 1], values[$0 + 2]) }
          _ = primvar.Set(Kraken.SceneEdit.vec3fArray(colors), time)
        }
        else
        {
          _ = primvar.Set(Kraken.SceneEdit.floatArray(values), time)
        }
      }
    }

    /// Returns the old points closest to each place and how much each of them counts, which adds up to one.
    private func shares(at places: [SIMD3<Float>]) -> [[(point: Int, weight: Float)]]
    {
      let grid = PointGrid(points)
      var out = [[(point: Int, weight: Float)]](repeating: [], count: places.count)
      out.withUnsafeMutableBufferPointer
      { out in
        nonisolated(unsafe) let out = out
        let block = 1024
        DispatchQueue.concurrentPerform(iterations: (places.count + block - 1) / block)
        { b in
          for i in b * block ..< min((b + 1) * block, places.count)
          {
            let found = grid.nearest(places[i],
                                     count: Self.near).map { (point: $0.0, weight: 1 / ($0.1 + 1e-12)) }
            let total = found.reduce(0) { $0 + $1.weight }
            out[i] = found.map { ($0.point, $0.weight / total) }
          }
        }
      }
      return out
    }

    private func blend(_ layer: Layer,
                       _ shares: [[(point: Int, weight: Float)]]) -> [Float]
    {
      var out = [Float](repeating: 0, count: shares.count * layer.width)
      for (i, near) in shares.enumerated()
      {
        for (point, weight) in near
        {
          for k in 0 ..< layer.width
          {
            out[i * layer.width + k] += layer.values[point * layer.width + k] * weight
          }
        }
      }
      return out
    }
  }
}
