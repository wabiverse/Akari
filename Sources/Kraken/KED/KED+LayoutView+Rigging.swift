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

/// Changing the bones and painting the weights of the posed character in the viewport.
extension Kraken.LayoutView
{
  private typealias Posing = Kraken.Posing
  private typealias Pose = Kraken.Posing.Pose

  private static let sprout = PlatformColor(red: 0.98, green: 0.55, blue: 0.2, alpha: 0.9)
  private static let hitEdge = PlatformColor(red: 0.95, green: 0.3, blue: 0.3, alpha: 0.9)
  private static let shieldEdge = PlatformColor(red: 0.35, green: 0.7, blue: 0.95, alpha: 0.9)
  /// How far a press may wander before it counts as a drag and not a click.
  private static let slop: CGFloat = 3

  private var rigging: Kraken.RigSession
  {
    layout.posing.rigging
  }

  /// Whether a press is moving a bone or painting.
  var rigPressed: Bool
  {
    rigging.stroke != nil || rigging.boneDrag != nil
  }

  /// Whether a bone follows the pointer with no button held.
  var rigFloats: Bool
  {
    rigging.boneDrag?.floating == true
  }

  // MARK: pressing

  /// Handles a press while bones or weights are worked on. Returns nil while posing, which goes on as it always does,
  /// and false when the press missed everything.
  func rigPress(at p: CGPoint,
                shift: Bool) -> Bool?
  {
    guard rigging.work != .pose else { return nil }
    guard poses, let camera else { return false }

    let joint = boneHit(p, camera)
    if rigging.work == .weights
    {
      guard joint != nil || touches(p, camera) else { return false }

      rigging.stroke = Kraken.RigSession.Stroke(start: p,
                                                last: p,
                                                waiting: joint)
      if joint == nil { paint(p, camera) }
      return true
    }

    guard let joint else { return false }

    if !shift, !layout.posing.picked.contains(joint) { layout.posing.pick(joint, extend: false) }
    rigging.boneDrag = Kraken.RigSession.BoneDrag(joints: [joint],
                                                  pressed: joint,
                                                  start: p,
                                                  anchor: bound(joint),
                                                  extend: shift)
    return true
  }

  /// Whether the pointer paints the weights of a bone.
  var isWeighting: Bool
  {
    layout.posing.isActive && rigging.work == .weights
  }

  func rigMoved(to p: CGPoint) -> Bool
  {
    guard let camera else { return true }

    if var stroke = rigging.stroke
    {
      rigging.pointer = p
      if stroke.waiting != nil
      {
        guard hypot(p.x - stroke.start.x, p.y - stroke.start.y) > Self.slop else { return true }

        stroke.waiting = nil
        stroke.painted = true
        stroke.last = p
        rigging.stroke = stroke
        paint(p, camera)
        return true
      }

      // Touches land a quarter of the brush apart, so a fast stroke leaves no gaps and a slow one doesn't pile up.
      let step = max(CGFloat(rigging.radius) * 0.25, 1)
      let dx = p.x - stroke.last.x
      let dy = p.y - stroke.last.y
      let length = hypot(dx, dy)
      let count = min(Int(length / step), 64)
      guard count > 0 else { return true }

      for k in 1 ... count
      {
        let t = CGFloat(k) * step / length
        paint(CGPoint(x: stroke.last.x + dx * t, y: stroke.last.y + dy * t), camera)
      }
      let t = CGFloat(count) * step / length
      stroke.last = count == 64 ? p : CGPoint(x: stroke.last.x + dx * t, y: stroke.last.y + dy * t)
      rigging.stroke = stroke
      return true
    }

    guard var drag = rigging.boneDrag, let rig = layout.posing.rig else { return true }

    if !drag.moved
    {
      guard drag.floating || hypot(p.x - drag.start.x, p.y - drag.start.y) > Self.slop else { return true }

      drag.moved = true
      if !drag.sprouts
      {
        if drag.extend, !layout.posing.picked.contains(drag.pressed)
        {
          layout.posing.pick(drag.pressed,
                             extend: true)
        }
        if layout.posing.picked.contains(drag.pressed) { drag.joints = layout.posing.picked }
      }
    }

    guard let from = onPlane(drag.start,
                             drag.anchor,
                             rig,
                             camera),
      let to = onPlane(p,
                       drag.anchor,
                       rig,
                       camera) else { return true }

    var places: [Int: SIMD3<Double>] = [:]
    for joint in drag.joints
    {
      places[joint] = bound(joint) + to - from
    }
    // With more sides picked, the pressed side leads and the others follow it across.
    for joint in drag.joints where joint != drag.pressed
    {
      let leads = rigging.partners(joint).contains { places[$0] != nil && ($0 == drag.pressed || $0 < joint) }
      if leads { places[joint] = nil }
    }
    drag.places = rigging.mirrored(places)
    rigging.boneDrag = drag
    if drag.sprouts { layout.posing.redraw() } else { layout.posing.standBones(drag.places) }
    return true
  }

  func rigEnded() -> Bool
  {
    if let stroke = rigging.stroke
    {
      if let joint = stroke.waiting { layout.posing.pick(joint, extend: false) }
      rigging.endStroke()
      return true
    }

    guard let drag = rigging.boneDrag else { return true }

    if drag.moved
    {
      rigging.endDrag()
    }
    else
    {
      rigging.cancel()
      if !drag.sprouts { layout.posing.pick(drag.pressed, extend: drag.extend) }
    }
    return true
  }

  // MARK: keys

  /// The keys that change bones and weights. Returns nil for a key that means the same as it does while posing.
  func rigKey(_ code: Int,
              _ char: String,
              alt: Bool,
              shift: Bool) -> Bool?
  {
    if rigging.work == .weights, rigging.brushKey(char, shift: shift) { return true }

    switch (rigging.work, char)
    {
      case (.bones, "e") where !shift && !alt:
        grab(sprouts: true)
      case (.bones, "g") where !shift && !alt:
        grab(sprouts: false)
      case (.bones, "x") where !shift && !alt,
           (.bones, _) where code == 51 || code == 117:
        rigging.delete()
      case (.weights, _) where code == 51 || code == 117 || char == "x":
        // The character isn't deleted out from under the brush.
        return true
      case (.bones, "a") where !shift,
           (.bones, "["),
           (.bones, "]"),
           (.bones, _) where code == 53:
        return nil
      case (.bones, "k"),
           (.bones, "p"),
           (.bones, "e"),
           (.weights, "k"),
           (.weights, "p"),
           (.weights, "e"),
           (.weights, "a") where !shift:
        // These pose and key, which waits until the bones or weights are done.
        return true
      case (.bones, "r") where alt,
           (.bones, "g") where alt,
           (.weights, "r") where alt,
           (.weights, "g") where alt:
        return true
      case (.weights, _) where code == 53:
        rigging.turn(to: .pose)
      default:
        return rigging.work == .pose ? nil : false
    }
    return true
  }

  /// The keys a bone takes while it follows the pointer. Return leaves it there and escape drops it.
  func rigFloatKey(_ code: Int) -> Bool
  {
    switch code
    {
      case 36,
           76: _ = rigEnded()
      case 53: rigging.cancel()
      default: break
    }
    return true
  }

  /// Has the picked joints, or a new joint from each of them, follow the pointer until a click.
  private func grab(sprouts: Bool)
  {
    guard let bone = layout.posing.bone
    else
    {
      layout.status = sprouts ? "Pick a joint to grow a bone from" : "Pick a joint to move"
      return
    }

    rigging.boneDrag = Kraken.RigSession.BoneDrag(joints: layout.posing.picked,
                                                  pressed: bone,
                                                  start: mouse,
                                                  anchor: bound(bone),
                                                  sprouts: sprouts,
                                                  floating: true)
  }

  // MARK: places

  /// Where a joint stood when the character was bound, in the skeleton.
  private func bound(_ joint: Int) -> SIMD3<Double>
  {
    guard let rig = layout.posing.rig, rig.skeletonToBind.indices.contains(joint) else { return .zero }

    return Pose.row(Pose.gf(rig.skeletonToBind[joint]).GetInverse().simd, 3)
  }

  /// The ray under a point of the view, in the skeleton.
  private func ray(_ p: CGPoint,
                   _ rig: Kraken.Posing.Rig,
                   _ camera: Kraken.ViewCamera) -> (origin: SIMD3<Double>, direction: SIMD3<Double>)
  {
    let ray = camera.ray(p)
    let toSkeleton = Pose.gf(rig.skeletonToWorld).GetInverse().simd
    let origin = Kraken.Rigging.place(ray.origin, toSkeleton)
    let ahead = Kraken.Rigging.place(ray.origin + ray.direction, toSkeleton)
    return (origin, Akari.Math.normalize(ahead - origin))
  }

  /// Where a point of the view lies on the plane through `anchor` that faces it, in the skeleton.
  private func onPlane(_ p: CGPoint,
                       _ anchor: SIMD3<Double>,
                       _ rig: Kraken.Posing.Rig,
                       _ camera: Kraken.ViewCamera) -> SIMD3<Double>?
  {
    let world = Kraken.Rigging.place(anchor, rig.skeletonToWorld)
    let ray = camera.ray(p)
    let facing = Akari.Math.dot(ray.direction, camera.forward)
    guard abs(facing) > 1e-9 else { return nil }

    let hit = ray.origin + ray.direction * (Akari.Math.dot(world - ray.origin, camera.forward) / facing)
    return Kraken.Rigging.place(hit, Pose.gf(rig.skeletonToWorld).GetInverse().simd)
  }

  private func touches(_ p: CGPoint,
                       _ camera: Kraken.ViewCamera) -> Bool
  {
    guard let rig = layout.posing.rig else { return false }

    let ray = ray(p, rig, camera)
    return rigging.hit(ray.origin, ray.direction) != nil
  }

  /// Shift smooths and control takes weight away, whichever brush is picked.
  private var heldBrush: Kraken.WeightBoard.Brush?
  {
    #if os(macOS)
      let flags = NSEvent.modifierFlags
      if flags.contains(.shift) { return .smooth }
      if flags.contains(.control) { return rigging.brush == .subtract ? .add : .subtract }
    #endif
    return nil
  }

  private func paint(_ p: CGPoint,
                     _ camera: Kraken.ViewCamera)
  {
    guard let rig = layout.posing.rig else { return }

    let ray = ray(p, rig, camera)
    // The skeleton may be scaled in the scene, so a pixel is measured the way the skeleton sees it.
    let scale = Akari.Math.length(Pose.row(rig.skeletonToWorld, 0))
    rigging.paint(origin: ray.origin,
                  direction: ray.direction,
                  brush: heldBrush)
    { place in
      camera.pixelSize(at: Kraken.Rigging.place(place, rig.skeletonToWorld)) / max(scale, 1e-12)
    }
  }

  // MARK: drawing

  /// Draws the bones about to be added.
  func drawRigging(_ camera: Kraken.ViewCamera)
  {
    guard let rig = layout.posing.rig else { return }

    if let drag = rigging.boneDrag, drag.sprouts
    {
      for (joint, place) in drag.places
      {
        guard let a = camera.project(Kraken.Rigging.place(bound(joint), rig.skeletonToWorld)),
              let b = camera.project(Kraken.Rigging.place(place, rig.skeletonToWorld)) else { continue }

        stroke([
          a,
          b,
        ], Self.sprout, 3)
        ring(b,
             5,
             Self.sprout,
             2)
      }
    }

    drawUse(rig, camera)
  }

  /// Where the weight brush lies on the character as it is posed, and how far it reaches there.
  func weightSpot(_ camera: Kraken.ViewCamera) -> Kraken.BrushRing.Spot?
  {
    guard let rig = layout.posing.rig, let p = rigging.pointer else { return nil }

    let ray = ray(p, rig, camera)
    guard let hit = rigging.hit(ray.origin, ray.direction) else { return nil }

    let center = Kraken.Rigging.place(hit.place, rig.skeletonToWorld)
    let end = Kraken.Rigging.place(hit.place + hit.facing, rig.skeletonToWorld)
    return Kraken.BrushRing.Spot(center: center,
                                 normal: end - center,
                                 radius: rigging.radius * camera.pixelSize(at: center))
  }

  /// Draws where the picked bone can be struck, and how far it holds cloth away.
  private func drawUse(_ rig: Posing.Rig,
                       _ camera: Kraken.ViewCamera)
  {
    guard let bone = layout.posing.bone, layout.posing.jointToWorld.count == rig.names.count else { return }

    let use = rigging.use(of: rig.label(bone))
    let places = layout.posing.jointToWorld
    let scale = Akari.Math.length(Pose.row(rig.skeletonToWorld, 0))
    let from = places[bone]

    if let hit = use.hit, let end = rig.names.indices.first(where: { rig.label($0) == hit.end })
    {
      let way = places[end] - from
      let past = way * (hit.past * scale / max(Akari.Math.length(way), 1e-9))
      capsule(from,
              places[end] + past,
              hit.radius * scale,
              Self.hitEdge,
              camera)
    }
    if let shield = use.shield
    {
      let child = rig.parents.firstIndex(of: bone)
      capsule(from,
              child.map { places[$0] } ?? from,
              shield * scale,
              Self.shieldEdge,
              camera)
    }
  }

  /// Draws a capsule in the world as the outline it has on screen.
  private func capsule(_ a: SIMD3<Double>,
                       _ b: SIMD3<Double>,
                       _ radius: Double,
                       _ color: PlatformColor,
                       _ camera: Kraken.ViewCamera)
  {
    guard let from = camera.project(a), let to = camera.project(b) else { return }

    let first = reach(a, radius, camera)
    let last = reach(b, radius, camera)
    ring(from,
         first,
         color,
         1.5)
    ring(to,
         last,
         color,
         1.5)

    let length = hypot(to.x - from.x, to.y - from.y)
    guard length > 1 else { return }

    let side = CGPoint(x: -(to.y - from.y) / length, y: (to.x - from.x) / length)
    for sign in [
      CGFloat(1),
      -1,
    ]
    {
      stroke([
        CGPoint(x: from.x + side.x * first * sign, y: from.y + side.y * first * sign),
        CGPoint(x: to.x + side.x * last * sign, y: to.y + side.y * last * sign),
      ], color, 1.5)
    }
  }

  /// How many points across the screen a length covers at a place.
  func reach(_ place: SIMD3<Double>,
             _ radius: Double,
             _ camera: Kraken.ViewCamera) -> CGFloat
  {
    guard let middle = camera.project(place) else { return 0 }

    // the widest of three directions is close to the one across the view
    return [
      SIMD3<Double>(radius, 0, 0),
      SIMD3<Double>(0, radius, 0),
      SIMD3<Double>(0, 0, radius),
    ].compactMap { camera.project(place + $0) }.map { hypot($0.x - middle.x, $0.y - middle.y) }.max() ?? 0
  }

  func ring(_ p: CGPoint,
            _ radius: CGFloat,
            _ color: PlatformColor,
            _ width: CGFloat)
  {
    let path = PlatformBezierPath(ovalIn: CGRect(x: p.x - radius,
                                                 y: p.y - radius,
                                                 width: radius * 2,
                                                 height: radius * 2))
    path.lineWidth = width
    color.setStroke()
    path.stroke()
  }
}
