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
#if os(macOS)
  import AppKit
#else
  import UIKit
#endif

/// Paints on the active mesh in the viewport.
extension Kraken.LayoutView
{
  private var painting: Kraken.TexturePainting
  {
    layout.painting
  }

  private func paintRay(_ p: CGPoint,
                        _ camera: Kraken.ViewCamera) -> (origin: SIMD3<Float>, direction: SIMD3<Float>)
  {
    let ray = camera.ray(p)
    return (SIMD3<Float>(ray.origin), SIMD3<Float>(ray.direction))
  }

  /// How far the brush reaches around a point of the world.
  private func paintReach(_ camera: Kraken.ViewCamera) -> (SIMD3<Float>) -> Float
  {
    let radius = painting.radius
    return { Float(radius * camera.pixelSize(at: SIMD3<Double>($0))) }
  }

  /// Starts a stroke on the mesh under a press. Returns nil when the press missed it, so that everything else still
  /// answers.
  func paintPress(at p: CGPoint,
                  inverts: Bool) -> Bool?
  {
    guard painting.holdsBrush, let camera else { return nil }

    let ray = paintRay(p, camera)
    let isOnMesh = painting.begin(from: ray.origin,
                                  along: ray.direction,
                                  at: p,
                                  reach: paintReach(camera),
                                  inverts: inverts)
    return isOnMesh ? true : nil
  }

  func paintMoved(to p: CGPoint) -> Bool
  {
    guard let camera else { return true }

    painting.move(to: p,
                  ray: { self.paintRay($0, camera) },
                  reach: paintReach(camera))
    invalidate()
    return true
  }

  func paintHover(at p: CGPoint)
  {
    guard painting.holdsBrush, painting.stroke == nil, let camera else { return }

    layout.images.follow(laysOut: true)

    let ray = paintRay(p, camera)
    painting.hover(ray.origin, ray.direction)
    invalidate()
  }

  /// Where the brush lies on the mesh, and how far it reaches there.
  func paintSpot(_ camera: Kraken.ViewCamera) -> Kraken.BrushRing.Spot?
  {
    painting.under.map
    { spot in
      let center = SIMD3<Double>(spot.point)
      return Kraken.BrushRing.Spot(center: center,
                                   normal: SIMD3<Double>(spot.normal),
                                   radius: painting.radius * camera.pixelSize(at: center))
    }
  }
}
