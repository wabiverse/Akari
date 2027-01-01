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

/// Grooms hair by hand in the viewport, and draws the brush and the guides over it.
extension Kraken.LayoutView
{
  private static let brush = PlatformColor(red: 1, green: 0.78, blue: 0.3, alpha: 1)
  private static let guide = PlatformColor(red: 0.45, green: 0.75, blue: 1, alpha: 0.35)

  private var groom: Kraken.Groom.Session
  {
    layout.groom
  }

  /// Where a point of the view points into the world, in meters.
  private func groomRay(_ p: CGPoint,
                        _ camera: Kraken.ViewCamera) -> (origin: SIMD3<Double>, direction: SIMD3<Double>)
  {
    let ray = camera.ray(p)
    return (ray.origin * layout.metersPerUnit, Akari.Math.normalize(ray.direction))
  }

  private func groomPlace(at p: CGPoint) -> Kraken.Groom.Place?
  {
    guard let camera else { return nil }

    let ray = groomRay(p, camera)
    return groom.find(from: ray.origin,
                      along: ray.direction,
                      on: groom.tool.surface)
  }

  // MARK: strokes

  /// Starts a stroke on the hair or skin under a press. Returns nil when the press missed both, so that everything
  /// else still answers.
  func groomPress(at p: CGPoint,
                  shift: Bool) -> Bool?
  {
    guard groom.running, let place = groomPlace(at: p) else { return nil }

    groom.press(place, inverts: shift)
    return true
  }

  /// Goes on with a stroke. Off the hair, or where something far behind it shows, it stays as deep in the view as it
  /// was, so that a comb can pull hair out into the open.
  func groomMoved(to p: CGPoint) -> Bool
  {
    guard let camera, let last = groom.trail.last else { return true }

    let ray = groomRay(p, camera)
    let facing = Akari.Math.dot(ray.direction, camera.forward)
    guard abs(facing) > 1e-9 else { return true }

    let from = groom.inWorld(last.at)
    let away = Akari.Math.dot(from - ray.origin, camera.forward) / facing
    let across = groom.local(ray.origin + ray.direction * away)
    let found = groomPlace(at: p)
    if let found, Akari.Math.distance(found.at, across) < Float(groom.size) * 2 { groom.drag(to: found) }
    else if groom.tool != .add
    {
      groom.drag(to: Kraken.Groom.Place(at: across, matrix: last.matrix))
    }
    return true
  }

  func groomHover(at p: CGPoint)
  {
    guard groom.running, !groom.isPressed else { return }

    groom.hover(groomPlace(at: p))
  }

  // MARK: keys

  /// The brackets size the brush, or set its strength with shift held. A selects all of the hair and alt a none of it.
  func groomKey(_ code: Int,
                _ char: String,
                alt: Bool,
                shift: Bool) -> Bool
  {
    guard groom.running else { return false }

    let step = 1.15
    switch (code, char)
    {
      case (53, _):
        Task { await groom.finish() }
      case (51, _),
           (117, _),
           (_, "x"):
        // The character isn't deleted out from under the brush.
        return true
      case (_, "["),
           (_, "{"):
        if shift { groom.strength = max(groom.strength - 0.05, 0.05) }
        else { groom.size = max(groom.size / step, Kraken.Groom.Session.sizes.lowerBound) }
      case (_, "]"),
           (_, "}"):
        if shift { groom.strength = min(groom.strength + 0.05, 1) }
        else { groom.size = min(groom.size * step, Kraken.Groom.Session.sizes.upperBound) }
      case (_, "a") where !shift:
        Task { await groom.pick(alt ? .none : .all) }
      default:
        return false
    }
    return true
  }

  // MARK: drawing

  func drawGroom(_ camera: Kraken.ViewCamera)
  {
    guard groom.running else { return }

    drawGuides(camera)
    drawTrail(camera)
    guard let under = groom.under else { return }

    let middle = groom.inWorld(under.at) / layout.metersPerUnit
    guard let p = camera.project(middle) else { return }

    let radius = reach(middle,
                       groom.size / layout.metersPerUnit,
                       camera)
    ring(p,
         radius + 1,
         PlatformColor(white: 0, alpha: 0.5),
         1)
    ring(p,
         radius,
         Self.brush,
         1.2)
  }

  /// Draws the selected guides, and all of them when asked to or while selecting.
  private func drawGuides(_ camera: Kraken.ViewCamera)
  {
    let view = groom.view
    let drawsAll = groom.showsGuides || groom.tool == .select
    guard drawsAll || groom.pickedCount > 0 else { return }

    var all: [CGPoint] = []
    var picked: [CGPoint] = []
    for guide in 0 ..< view.guides.count where drawsAll || view.guides.picked[guide]
    {
      let points = view.guides.range(guide).map
      {
        camera.project(groom.inWorld(view.points[$0]) / layout.metersPerUnit)
      }
      for case let (a?, b?) in zip(points, points.dropFirst())
      {
        if view.guides.picked[guide]
        {
          picked += [
            a,
            b,
          ]
        }
        else
        {
          all += [
            a,
            b,
          ]
        }
      }
    }
    stroke(all, Self.guide, 1)
    stroke(picked, Self.brush, 1.5)
  }

  /// Draws the path a braid is being laid along.
  private func drawTrail(_ camera: Kraken.ViewCamera)
  {
    guard groom.tool == .braid, groom.trail.count > 1 else { return }

    let points = groom.trail.map { camera.project(groom.inWorld($0.at) / layout.metersPerUnit) }
    var path: [CGPoint] = []
    for case let (a?, b?) in zip(points, points.dropFirst())
    {
      path += [
        a,
        b,
      ]
    }
    stroke(path, Self.brush, 2.5)
  }
}
