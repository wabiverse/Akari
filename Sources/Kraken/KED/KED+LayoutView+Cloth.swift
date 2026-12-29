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

/// Pulls and pins the garment that is draping, by hand in the viewport, and draws its pins and the hand over it.
extension Kraken.LayoutView
{
  private static let pin = PlatformColor(red: 1, green: 0.78, blue: 0.3, alpha: 1)
  private static let hold = PlatformColor(red: 0.45, green: 0.75, blue: 1, alpha: 0.9)

  private var cloth: Kraken.Cloth.Session
  {
    layout.cloth
  }

  /// Where a point of the view points into the world, in meters.
  private func clothRay(_ p: CGPoint,
                        _ camera: Kraken.ViewCamera) -> (origin: SIMD3<Double>, direction: SIMD3<Double>)
  {
    let ray = camera.ray(p)
    return (ray.origin * layout.metersPerUnit, ray.direction)
  }

  private func shown(_ place: SIMD3<Double>,
                     _ camera: Kraken.ViewCamera) -> CGPoint?
  {
    camera.project(place / layout.metersPerUnit)
  }

  /// Takes hold of the cloth under a press, or pins it with shift held. Returns nil when the press missed it, so that
  /// everything else still answers.
  func clothPress(at p: CGPoint,
                  shift: Bool) -> Bool?
  {
    guard cloth.running, let camera else { return nil }

    let ray = clothRay(p, camera)
    guard let hit = cloth.surface.hit(from: ray.origin, along: ray.direction) else { return nil }

    if shift { cloth.togglePin(hit.point) } else { cloth.take(hit.point, at: hit.at) }
    return true
  }

  /// Pulls what is held along with the pointer, across the view.
  func clothMoved(to p: CGPoint) -> Bool
  {
    guard let anchor = cloth.anchor, let camera else { return false }

    let ray = clothRay(p, camera)
    let facing = Akari.Math.dot(ray.direction, camera.forward)
    guard abs(facing) > 1e-9 else { return true }

    let at = ray.origin + ray.direction * (Akari.Math.dot(anchor - ray.origin, camera.forward) / facing)
    cloth.pull(by: at - anchor)
    return true
  }

  func drawCloth(_ camera: Kraken.ViewCamera)
  {
    guard cloth.running else { return }

    for place in cloth.pins.values
    {
      guard let p = shown(place, camera) else { continue }

      dot(p,
          3.5,
          Self.pin,
          outline: PlatformColor(white: 0, alpha: 0.6))
    }
    for place in cloth.inHand
    {
      if let p = shown(place, camera) { dot(p, 2.5, Self.hold) }
    }
  }
}
