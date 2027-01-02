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

/// The uvs that every shape is made with.
extension Kraken.PrimitiveShape
{
  private typealias Place = SIMD2<Float>

  /// Gives every corner of every face its place, before the shape takes its size.
  mutating func layOut(as kind: Kraken.AddKind,
                       _ options: Kraken.AddOptions)
  {
    places = faces.flatMap
    { face in
      let corners = face.map { points[$0] }
      switch kind
      {
        case .plane,
             .grid: return corners.map { Self.across($0) * 0.5 + 0.5 }
        case .circle: return corners.map { Self.disk($0, in: 1) * 0.5 + 0.5 }
        case .cube: return Self.cross(corners)
        case .uvsphere,
             .icosphere: return Kraken.UVProjection.round(corners,
                                                          isBall: true,
                                                          up: 2)
        case .cylinder: return Self.can(corners)
        case .cone: return Self.hat(corners)
        default: return Self.ring(corners, options.majorRadius)
      }
    }
  }

  private static func across(_ p: SIMD3<Float>) -> Place
  {
    SIMD2(p.x, p.y)
  }

  /// A place on a disk as wide as `size`, seen from the side that `top` is on.
  private static func disk(_ p: SIMD3<Float>,
                           in size: Float,
                           top: Float = 1) -> Place
  {
    SIMD2(p.x, p.y * top) * size
  }

  /// The six sides of a cube unfolded into a cross, four squares high and three wide.
  private static func cross(_ corners: [SIMD3<Float>]) -> [Place]
  {
    let middle = corners.reduce(.zero, +) / Float(corners.count)
    let out = (middle / max(Akari.Math.largest(pointwiseMax(middle, -middle)), 1e-6)).rounded(.toNearestOrAwayFromZero)

    // where the side lies in the cross, and which ways run right and up on it
    let (square, right, up): (Place, SIMD3<Float>, SIMD3<Float>) = switch out
    {
      case SIMD3(0, 0, -1): (SIMD2(1, 0), SIMD3(1, 0, 0), SIMD3(0, -1, 0))
      case SIMD3(0, -1, 0): (SIMD2(1, 1), SIMD3(1, 0, 0), SIMD3(0, 0, 1))
      case SIMD3(0, 0, 1): (SIMD2(1, 2), SIMD3(1, 0, 0), SIMD3(0, 1, 0))
      case SIMD3(0, 1, 0): (SIMD2(1, 3), SIMD3(1, 0, 0), SIMD3(0, 0, -1))
      case SIMD3(-1, 0, 0): (SIMD2(0, 2), SIMD3(0, 0, 1), SIMD3(0, 1, 0))
      default: (SIMD2(2, 2), SIMD3(0, 0, -1), SIMD3(0, 1, 0))
    }
    return corners.map
    { p in
      let inside = SIMD2(Akari.Math.dot(p, right), Akari.Math.dot(p, up)) * 0.5 + 0.5
      return (square + inside) * 0.25 + SIMD2(0.125, 0)
    }
  }

  /// A cylinder's side across the top half of the picture, and its two ends below it.
  private static func can(_ corners: [SIMD3<Float>]) -> [Place]
  {
    let z = corners[0].z
    guard corners.allSatisfy({ $0.z == z })
    else
    {
      return Kraken.UVProjection.round(corners,
                                       isBall: false,
                                       up: 2).map { SIMD2($0.x, $0.y * 0.5 + 0.5) }
    }
    return corners.map { disk($0, in: 0.24, top: z) + SIMD2(z > 0 ? 0.25 : 0.75, 0.25) }
  }

  /// A cone seen from above beside its base.
  private static func hat(_ corners: [SIMD3<Float>]) -> [Place]
  {
    let isBase = corners.allSatisfy { $0.z < 0 }
    return corners.map { disk($0, in: 0.24, top: isBase ? -1 : 1) + SIMD2(isBase ? 0.75 : 0.25, 0.25) }
  }

  /// A torus with its length across the picture and its girth up it.
  private static func ring(_ corners: [SIMD3<Float>],
                           _ radius: Float) -> [Place]
  {
    let around = Kraken.UVProjection.turns(corners.map { atan2($0.y, $0.x) })
    let girth = Kraken.UVProjection.turns(corners.map { atan2($0.z, Akari.Math.length(across($0)) - radius) })
    return zip(around, girth).map { SIMD2($0, $1) }
  }
}
