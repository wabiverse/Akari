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
import HydraKit
#if os(macOS)
  import AppKit
#else
  import UIKit
#endif

/// Draws the bones of the posed character over the viewport, where they are picked and posed by hand, along with its
/// ghosts and the picked bone's path. Each bone is drawn as a tapered shape from its joint to its child, sized to the
/// bone, so it reads at any distance and is easy to grab. Bones are lit under the pointer and filled when picked.
extension Kraken.LayoutView
{
  private typealias Posing = Kraken.Posing
  private typealias Pose = Kraken.Posing.Pose
  private typealias ViewDrag = Kraken.PoseSession.ViewDrag

  private static let boneEdge = PlatformColor(white: 0.05, alpha: 0.75)
  private static let goal = PlatformColor(red: 0.35, green: 0.9, blue: 0.55, alpha: 1)
  private static let before = PlatformColor(red: 0.95, green: 0.4, blue: 0.35, alpha: 1)
  private static let after = PlatformColor(red: 0.35, green: 0.75, blue: 0.98, alpha: 1)
  private static let trail = PlatformColor(red: 1, green: 0.78, blue: 0.3, alpha: 0.9)
  private static let boxFill = PlatformColor(red: 0.45, green: 0.65, blue: 1, alpha: 0.12)
  private static let boxEdge = PlatformColor(red: 0.45, green: 0.65, blue: 1, alpha: 0.8)

  /// How far a press may wander before it counts as a drag and not a click.
  private static let dragSlop: CGFloat = 3

  private var posing: Kraken.PoseSession
  {
    layout.posing
  }

  /// Whether the bones are up, in any tab but sculpting, since posing is started and stopped from the properties.
  var poses: Bool
  {
    layout.tab != .sculpting
      && posing.isActive
      && layout.overlays
  }

  /// A bone as it stands on screen, from its joint to one child.
  private struct ScreenBone
  {
    var joint: Int
    var head: CGPoint
    var tail: CGPoint
    var width: CGFloat
    /// A branch to a child that the joint's own bone doesn't follow, like a shoulder or a weapon hung on the back from
    /// the chest. It is drawn as a thin line and not picked, so the chest's bone runs up its spine to the neck.
    var branch = false
  }

  /// The chains that physics swings. They aren't drawn solid or picked while it runs, since a key on them would be
  /// swung away.
  private var swung: Set<Int>
  {
    posing.physics && posing.rigging.work == .pose ? posing.rig?.swung ?? [] : []
  }

  /// The joints that aren't drawn solid or picked. These are the swinging chains, and the joints that move nothing on
  /// the character, like a sword's stow or a torch's flame, which turned nothing when dragged.
  private var hiddenJoints: Set<Int>
  {
    // Every joint shows while bones or weights are worked on, since each can be moved or painted for.
    posing.rigging.work == .pose ? swung.union(posing.rig?.inert ?? []) : []
  }

  /// The colors the bones draw in, from the display settings, each faded by the bones' opacity.
  private struct BoneLook
  {
    var fill: PlatformColor
    var hover: PlatformColor
    var picked: PlatformColor
    var active: PlatformColor
    var edge: PlatformColor
    /// The outline of the active bone.
    var lit: PlatformColor

    @MainActor
    init(_ posing: Kraken.PoseSession)
    {
      let opacity = CGFloat(min(max(posing.boneOpacity, 0), 1))
      func color(_ rgb: SIMD3<Float>,
                 _ alpha: CGFloat) -> PlatformColor
      {
        PlatformColor(red: CGFloat(rgb.x),
                      green: CGFloat(rgb.y),
                      blue: CGFloat(rgb.z),
                      alpha: alpha * opacity)
      }
      fill = color(posing.boneColor, 0.55)
      hover = color(posing.hoverColor, 0.8)
      picked = color(posing.pickedColor, 0.75)
      // The active bone uses the picked color at full strength, so it still stands out from the other picked bones.
      active = color(posing.pickedColor, 0.95)
      edge = Kraken.LayoutView.boneEdge.withAlphaComponent(0.75 * opacity)
      lit = PlatformColor(white: 1, alpha: opacity)
    }
  }

  /// Every bone on screen. A joint with several children owns a bone to each of them.
  private func screenBones(_ camera: Kraken.ViewCamera) -> [ScreenBone]
  {
    guard let rig = posing.rig, posing.jointToWorld.count == rig.names.count else { return [] }

    // The end of a bone draws even though it moves nothing itself.
    let skip = hiddenJoints.subtracting(rig.tips)
    let leads = posing.leads.count == rig.names.count ? posing.leads : []
    var out: [ScreenBone] = []
    for (i, p) in rig.parents.enumerated() where p >= 0
      && !skip.contains(i)
      && !skip.contains(p)
    {
      guard let a = camera.project(posing.jointToWorld[p]), let b = camera.project(posing.jointToWorld[i]) else { continue }

      let length = hypot(b.x - a.x, b.y - a.y)
      guard length > 0.5 else { continue }

      let thickness = CGFloat(min(max(posing.boneWidth, 0.1), 2))
      out.append(ScreenBone(joint: p,
                            head: a,
                            tail: b,
                            width: min(max(length * 0.16, 3.5), 16) * thickness,
                            branch: !leads.isEmpty && leads[p] != i))
    }
    return out
  }

  /// How big a joint's ball draws, based on the bones that meet at it.
  private func ballRadius(_ joint: Int,
                          _ bones: [ScreenBone]) -> CGFloat
  {
    let widest = bones.filter { $0.joint == joint && !$0.branch }.map(\.width).max()
      ?? bones.filter { posing.rig?.parents[joint] == $0.joint && !$0.branch }.map(\.width).max()
      ?? 5
    return min(max(widest * 0.55, 3 * CGFloat(min(max(posing.boneWidth, 0.1), 1))), 8)
  }

  // MARK: drawing

  func drawPosing(_ camera: Kraken.ViewCamera)
  {
    guard poses, let rig = posing.rig, posing.jointToWorld.count == rig.names.count else { return }

    let look = BoneLook(posing)

    // Draw the ghosts first, fading the further they stand from the playhead.
    let span = Double(max(posing.onionSpan, 1) * max(posing.onionStep, 1))
    for ghost in posing.ghosts
    {
      let fade = 0.55 * (1 - abs(Double(ghost.offset)) / (span + 1))
      let color = (ghost.offset < 0 ? Self.before : Self.after).withAlphaComponent(fade)
      stroke(segments(rig, ghost.jointToWorld, camera), color, 1.6)
    }

    // The picked bone's path over the frame range, with a tick on each frame and a dot where it holds a key.
    if posing.showsPath, posing.path.count > 1
    {
      var line: [CGPoint] = []
      var last: CGPoint?
      for point in posing.path
      {
        guard let q = camera.project(point.world) else { continue }

        if let last
        {
          line += [
            last,
            q,
          ]
        }
        last = q
        let lit = point.time == posing.hoverFrame
        dot(q,
            lit ? 5.5 : point.keyed ? 3.5 : 1.6,
            lit ? look.hover : point.keyed ? .white : Self.trail,
            edge: lit ? look.edge : nil)
      }
      stroke(line, Self.trail, 1.4)
    }

    // The chains that physics swings, drawn faint and thin.
    let chains = swung
    let skip = hiddenJoints
    if !chains.isEmpty
    {
      stroke(segments(rig, posing.jointToWorld, camera) { chains.contains($0) }, look.fill.withAlphaComponent(0.25 * CGFloat(posing.boneOpacity)), 1)
    }

    // The bones, with the picked ones drawn last so they sit on top.
    let bones = screenBones(camera)
    let picked = Set(posing.picked)
    let hover = posing.hover
    // Draw the branches first, as thin lines from a joint to the children its bone doesn't run to.
    let branches = bones.filter(\.branch)
    if !branches.isEmpty
    {
      stroke(branches.flatMap { [$0.head, $0.tail] },
             look.fill.withAlphaComponent(0.35 * CGFloat(posing.boneOpacity)),
             1,
             dash: [4, 3])
    }
    for bone in bones where !bone.branch && !picked.contains(bone.joint)
    {
      shape(bone,
            bone.joint == hover ? look.hover : look.fill,
            look.edge,
            1)
    }
    for bone in bones where !bone.branch && picked.contains(bone.joint)
    {
      let active = bone.joint == posing.bone
      shape(bone,
            active ? look.active : look.picked,
            active ? look.lit : look.edge,
            active ? 1.6 : 1.2)
    }

    // A ball at every joint, which picks the joint as surely as its bone does.
    for (i, world) in posing.jointToWorld.enumerated() where !skip.contains(i)
    {
      guard let q = camera.project(world) else { continue }

      let radius = ballRadius(i, bones)
      let color = i == posing.bone ? look.active
        : picked.contains(i) ? look.picked
        : i == hover ? look.hover
        : look.fill
      dot(q,
          radius,
          color,
          edge: look.edge)
    }

    // The ik goals, with a line to the end they pull when it can't reach them.
    for (end, goal) in posing.goals
    {
      guard let q = camera.project(goal) else { continue }

      if let tip = camera.project(posing.jointToWorld[end]), hypot(tip.x - q.x, tip.y - q.y) > 4
      {
        stroke([
          tip,
          q,
        ],
        Self.goal.withAlphaComponent(0.6),
        1)
      }
      diamond(q,
              picked.contains(end) ? 9 : 7,
              Self.goal,
              lit: picked.contains(end))
    }

    // A ring around every bone that holds its place while the body is pulled.
    if posing.wholeBody, posing.rigging.work == .pose, let body = posing.body
    {
      for joint in body.held(posing.hold)
      {
        guard let q = camera.project(posing.jointToWorld[joint]) else { continue }

        let pinned = posing.hold.pins.contains(joint)
        let radius: CGFloat = pinned ? 11 : 9
        let ring = PlatformBezierPath(ovalIn: CGRect(x: q.x - radius,
                                                     y: q.y - radius,
                                                     width: radius * 2,
                                                     height: radius * 2))
        ring.lineWidth = pinned ? 2 : 1
        Self.goal.withAlphaComponent((pinned ? 1 : 0.5) * CGFloat(posing.boneOpacity)).setStroke()
        ring.stroke()
      }
    }

    drawRigging(camera)

    if let box = posing.box
    {
      let path = PlatformBezierPath(rect: box)
      Self.boxFill.setFill()
      path.fill()
      Self.boxEdge.setStroke()
      path.lineWidth = 1
      path.stroke()
    }
  }

  /// A bone drawn as a long diamond, widest a fifth of the way along it.
  private func shape(_ bone: ScreenBone,
                     _ fill: PlatformColor,
                     _ edge: PlatformColor,
                     _ line: CGFloat)
  {
    let dx = bone.tail.x - bone.head.x
    let dy = bone.tail.y - bone.head.y
    let length = max(hypot(dx, dy), 1e-6)
    let ux = dx / length
    let uy = dy / length
    let shoulder = CGPoint(x: bone.head.x + dx * 0.2, y: bone.head.y + dy * 0.2)
    let path = PlatformBezierPath()
    path.move(to: bone.head)
    path.line(to: CGPoint(x: shoulder.x - uy * bone.width, y: shoulder.y + ux * bone.width))
    path.line(to: bone.tail)
    path.line(to: CGPoint(x: shoulder.x + uy * bone.width, y: shoulder.y - ux * bone.width))
    path.close()
    fill.setFill()
    path.fill()
    edge.setStroke()
    path.lineWidth = line
    path.stroke()
  }

  private func segments(_ rig: Posing.Rig,
                        _ points: [SIMD3<Double>],
                        _ camera: Kraken.ViewCamera,
                        where keeps: (Int) -> Bool = { _ in true }) -> [CGPoint]
  {
    var out: [CGPoint] = []
    for (i, p) in rig.parents.enumerated() where p >= 0
      && i < points.count
      && keeps(i)
    {
      if let a = camera.project(points[p]), let b = camera.project(points[i])
      {
        out += [
          a,
          b,
        ]
      }
    }
    return out
  }

  private func dot(_ p: CGPoint,
                   _ radius: CGFloat,
                   _ color: PlatformColor,
                   edge: PlatformColor?)
  {
    let path = PlatformBezierPath(ovalIn: CGRect(x: p.x - radius,
                                                 y: p.y - radius,
                                                 width: radius * 2,
                                                 height: radius * 2))
    color.setFill()
    path.fill()
    if let edge
    {
      edge.setStroke()
      path.lineWidth = 1
      path.stroke()
    }
  }

  private func diamond(_ p: CGPoint,
                       _ radius: CGFloat,
                       _ color: PlatformColor,
                       lit: Bool)
  {
    let path = PlatformBezierPath()
    path.move(to: CGPoint(x: p.x, y: p.y - radius))
    path.line(to: CGPoint(x: p.x + radius, y: p.y))
    path.line(to: CGPoint(x: p.x, y: p.y + radius))
    path.line(to: CGPoint(x: p.x - radius, y: p.y))
    path.close()
    color.setFill()
    path.fill()
    (lit ? PlatformColor.white : PlatformColor(white: 0, alpha: 0.8)).setStroke()
    path.lineWidth = lit ? 1.6 : 1
    path.stroke()
  }

  // MARK: picking

  /// The ik goal under a point, found by the end joint it pulls.
  private func goalHit(_ p: CGPoint,
                       _ camera: Kraken.ViewCamera) -> Int?
  {
    var best: (end: Int, distance: CGFloat)?
    for (end, goal) in posing.goals
    {
      guard let q = camera.project(goal) else { continue }

      let d = hypot(q.x - p.x, q.y - p.y)
      if d < 10, d < best?.distance ?? .infinity { best = (end, d) }
    }
    return best?.end
  }

  /// The joint under a point, found by its ball or by a bone it owns, picking the nearest when several are close.
  func boneHit(_ p: CGPoint,
               _ camera: Kraken.ViewCamera) -> Int?
  {
    guard let rig = posing.rig, posing.jointToWorld.count == rig.names.count else { return nil }

    let bones = screenBones(camera)
    let skip = hiddenJoints
    let picked = Set(posing.picked)
    var best: (joint: Int, distance: CGFloat)?
    var pickedHit: (joint: Int, distance: CGFloat)?

    // A ball wins over a bone that runs through it.
    for (i, world) in posing.jointToWorld.enumerated() where !skip.contains(i)
    {
      guard let q = camera.project(world) else { continue }

      let d = hypot(q.x - p.x, q.y - p.y) - ballRadius(i, bones) - 3
      if d < 0, d < best?.distance ?? .infinity { best = (i, d) }
      if d < 0, picked.contains(i), d < pickedHit?.distance ?? .infinity { pickedHit = (i, d) }
    }

    let ball = best
    for bone in bones where !bone.branch
    {
      let d = distance(p, bone.head, bone.tail) - bone.width - 2
      if ball == nil, d < 0, d < best?.distance ?? .infinity { best = (bone.joint, d) }
      if d < 0, picked.contains(bone.joint), d < pickedHit?.distance ?? .infinity { pickedHit = (bone.joint, d) }
    }

    // Where bones cross, the one already picked wins, so a bone hidden behind another can be picked with [ and ] and
    // then dragged where it lies.
    return pickedHit?.joint ?? best?.joint
  }

  /// Lights the bone or goal under the pointer.
  func poseHover(at p: CGPoint)
  {
    guard poses, let camera, posing.viewDrag == nil, !rigPressed
    else
    {
      if posing.hover != nil { posing.hover = nil }
      return
    }

    guard posing.rigging.work == .pose
    else
    {
      posing.hoverFrame = nil
      posing.hover = boneHit(p, camera)
      posing.rigging.pointer = p
      return
    }

    posing.hoverFrame = pathHit(p, camera)
    posing.hover = posing.hoverFrame == nil ? goalHit(p, camera) ?? boneHit(p, camera) : nil
  }

  /// How far a point is from the nearest joint whose ball it is on.
  private func ballDistance(_ p: CGPoint,
                            _ camera: Kraken.ViewCamera) -> CGFloat?
  {
    let bones = screenBones(camera)
    let skip = hiddenJoints
    var nearest: CGFloat?
    for (i, world) in posing.jointToWorld.enumerated() where !skip.contains(i)
    {
      guard let q = camera.project(world) else { continue }

      let d = hypot(q.x - p.x, q.y - p.y)
      if d < ballRadius(i, bones) + 3, d < nearest ?? .infinity { nearest = d }
    }
    return nearest
  }

  /// The frame of the picked bone's motion path under a point. Keyed frames win over the ones between them. Where the
  /// path runs through the bone itself the bone keeps the press, and so does any other joint the path crosses when the
  /// pointer is on its ball and about as near to it as to the path.
  private func pathHit(_ p: CGPoint,
                       _ camera: Kraken.ViewCamera) -> Double?
  {
    guard posing.showsPath,
          posing.path.count > 1,
          let bone = posing.bone,
          bone < posing.jointToWorld.count,
          let here = camera.project(posing.jointToWorld[bone]),
          hypot(here.x - p.x, here.y - p.y) > 12
    else { return nil }

    var best: (frame: Double, distance: CGFloat, away: CGFloat)?
    for point in posing.path
    {
      guard let q = camera.project(point.world) else { continue }

      let away = hypot(q.x - p.x, q.y - p.y)
      let d = away - (point.keyed ? 4 : 0)
      if d < 5, d < best?.distance ?? .infinity { best = (point.time, d, away) }
    }
    guard let best else { return nil }
    if let ball = ballDistance(p, camera), ball <= best.away + 2 { return nil }

    return best.frame
  }

  /// Turns a press on the motion path into a drag of the bone, once the playhead shows the pressed frame. The bone then
  /// follows the pointer the way a press on the bone itself would have it. Returns false until the frame is up.
  private func arrived(_ drag: inout ViewDrag) -> Bool
  {
    guard let frame = drag.frame else { return true }
    guard let rig = posing.rig,
          let camera,
          let current = posing.current,
          abs(current.time - frame) < 1e-6,
          posing.jointToWorld.count == rig.names.count
    else { return false }

    drag.from = current
    drag.kind = kind(drag.joint, shift: false)
    // A bone that only turns gets to a place by turning the one above it.
    if drag.kind == .rotate, rig.parents[drag.joint] >= 0 { drag.joint = rig.parents[drag.joint] }
    drag.pivot = camera.project(posing.jointToWorld[drag.joint]) ?? drag.start
    drag.frame = nil
    return true
  }

  /// What a drag from a joint does, plain or with shift. With full body on, a bone of the body pulls the rest of it
  /// along, and shift turns that bone alone. Otherwise the body and the root move, an end that reaches for an ik goal
  /// moves its goal, every other bone turns, and shift does the other one.
  private func kind(_ joint: Int,
                    shift: Bool) -> ViewDrag.Kind
  {
    guard let rig = posing.rig else { return .rotate }

    if posing.pullsBody(joint) { return shift ? .rotate : .body }
    if posing.goals[joint] != nil { return shift ? .rotate : .goal }
    if joint == rig.body || rig.parents[joint] < 0 { return shift ? .rotate : .move }

    return shift ? .move : .rotate
  }

  /// Handles a press on an ik goal or a bone, to pick it on release or pose it once the press moves. Returns false when
  /// the press missed them all, so it can go on to the viewport's own handles and then to a box over the bones.
  func posePress(at p: CGPoint,
                 shift: Bool) -> Bool
  {
    if poses, !shift, let camera, let frame = pathHit(p, camera), let bone = posing.bone, let current = posing.current
    {
      posing.hoverFrame = nil
      posing.viewDrag = ViewDrag(kind: .rotate,
                                 joint: bone,
                                 joints: [],
                                 start: p,
                                 pivot: p,
                                 from: current,
                                 values: [:],
                                 extend: false,
                                 frame: frame)
      posing.visit(frame)
      return true
    }

    guard poses,
          let camera,
          let current = posing.current,
          let joint = goalHit(p, camera) ?? boneHit(p, camera),
          let pivot = camera.project(posing.jointToWorld[joint])
    else { return false }

    // A plain press on a bone that isn't picked yet picks it alone, so the drag that follows poses it. With shift, the
    // pick waits for the release: a click toggles the bone and a drag adds it.
    if !shift, !posing.picked.contains(joint) { posing.pick(joint, extend: false) }

    posing.viewDrag = ViewDrag(kind: kind(joint, shift: shift),
                               joint: joint,
                               joints: [],
                               start: p,
                               pivot: pivot,
                               from: current,
                               values: [:],
                               extend: shift)
    return true
  }

  /// Starts a box over the bones on a press that missed everything. Returns false when nothing is being posed.
  func poseBoxBegan(at p: CGPoint,
                    extend: Bool) -> Bool
  {
    guard poses, let current = posing.current else { return false }
    // A press beside the mesh paints nothing, and it doesn't let go of the bone being painted for.
    guard posing.rigging.work != .weights else { return true }

    posing.viewDrag = ViewDrag(kind: .box,
                               joint: -1,
                               joints: [],
                               start: p,
                               pivot: p,
                               from: current,
                               values: [:],
                               extend: extend)
    return true
  }

  /// The joint at the far end of a bone, when a press on the bone landed nearer to that end and it can be pulled.
  private func farEnd(of joint: Int,
                      at p: CGPoint) -> Int?
  {
    guard let camera,
          joint < posing.leads.count,
          posing.jointToWorld.count == posing.leads.count,
          posing.leads[joint] >= 0,
          posing.pullsBody(posing.leads[joint]),
          let near = camera.project(posing.jointToWorld[joint]),
          let far = camera.project(posing.jointToWorld[posing.leads[joint]])
    else { return nil }

    return hypot(far.x - p.x, far.y - p.y) < hypot(near.x - p.x, near.y - p.y) ? posing.leads[joint] : nil
  }

  /// The press has moved past a click, so the drag takes the bones it poses and what they held as it began.
  private func began(_ drag: inout ViewDrag)
  {
    guard let rig = posing.rig else { return }

    drag.moved = true
    if drag.kind == .box { return }

    if drag.extend, !posing.picked.contains(drag.joint) { posing.pick(drag.joint, extend: true) }

    // A bone grabbed nearer its far end is pulled by that end, so a forearm caught by the wrist brings the hand.
    if drag.kind == .body, posing.picked.count <= 1, let far = farEnd(of: drag.joint, at: drag.start)
    {
      drag.joint = far
      posing.pick(far, extend: false)
    }

    let skip = swung
    var joints = posing.picked.contains(drag.joint) ? posing.picked.filter { !skip.contains($0) } : [drag.joint]
    if drag.kind == .body
    {
      joints = joints.filter { posing.pullsBody($0) }
      if !joints.contains(drag.joint) { joints.append(drag.joint) }
      drag.joints = joints
      posing.body?.begin(drag.from,
                         active: posing.bone,
                         values: posing.values)
      posing.beginDrag("Pull Body")
      return
    }
    if drag.kind == .goal { joints = joints.filter { drag.from.goals[$0] != nil } }
    if !joints.contains(drag.joint) { joints.append(drag.joint) }
    drag.joints = joints

    for joint in joints
    {
      let now = Posing.channels(rig,
                                joint: joint,
                                jointToParent: drag.from.jointToParent[joint])
      var values: [String: Double] = [:]
      for (k, channel) in Posing.jointChannels.enumerated()
      {
        // The picked bone's own avars, so a turn past a full circle keeps counting from where it was.
        values[channel] = joint == posing.bone ? posing.values[channel] ?? now[k] : now[k]
      }
      if let goal = drag.from.goals[joint]
      {
        values["goalX"] = goal.x
        values["goalY"] = goal.y
        values["goalZ"] = goal.z
      }
      drag.values[joint] = values
    }

    // The root carries the ik goals with it, so moving the whole character takes its planted feet along.
    if drag.kind == .move, joints.contains(where: { rig.parents[$0] < 0 })
    {
      for (end, goal) in drag.from.goals where drag.values[end] == nil
      {
        drag.values[end] = [
          "goalX": goal.x,
          "goalY": goal.y,
          "goalZ": goal.z,
        ]
      }
    }

    posing.beginDrag(drag.kind == .rotate ? "Rotate Bone" : drag.kind == .move ? "Move Bone" : "Move Goal")
  }

  /// Poses the picked bones or goals from where the drag started. The pose is shown at once and keyed when the drag
  /// ends.
  func poseMoved(to p: CGPoint) -> Bool
  {
    guard var drag = posing.viewDrag, let rig = posing.rig, let camera else { return true }

    if !drag.moved
    {
      guard hypot(p.x - drag.start.x, p.y - drag.start.y) > Self.dragSlop, arrived(&drag) else { return true }

      began(&drag)
      posing.viewDrag = drag
    }

    let worldToSkeleton = Pose.gf(rig.skeletonToWorld).GetInverse().simd

    switch drag.kind
    {
      case .box:
        posing.box = CGRect(x: min(p.x, drag.start.x),
                            y: min(p.y, drag.start.y),
                            width: abs(p.x - drag.start.x),
                            height: abs(p.y - drag.start.y))

      case .rotate:
        // The turn on screen about the pressed joint, taken about the view direction in the world, with each bone
        // turning by it about its own joint.
        let before = atan2(drag.start.y - drag.pivot.y, drag.start.x - drag.pivot.x)
        let after = atan2(p.y - drag.pivot.y, p.x - drag.pivot.x)
        let axis = Akari.Math.normalize(direction(camera.forward, worldToSkeleton))
        let turn = Posing.axis(axis, Double(after - before))
        var posed: [Int: [String: Double]] = [:]
        for joint in drag.joints
        {
          let jointToSkeleton = drag.from.jointToSkeleton[joint]
          let turned = Posing.turned(jointToSkeleton,
                                     turn,
                                     about: Pose.row(jointToSkeleton, 3))
          let parent = rig.parents[joint]
          let jointToParent = parent < 0 ? turned : Pose.local(turned, in: drag.from.jointToSkeleton[parent])
          let values = Posing.channels(rig,
                                       joint: joint,
                                       jointToParent: jointToParent)
          var keyed: [String: Double] = [:]
          for k in 0 ..< 3
          {
            let channel = Posing.jointChannels[k]
            let was = drag.values[joint]?[channel] ?? 0
            keyed[channel] = values[k] + ((was - values[k]) / 360).rounded() * 360
          }
          posed[joint] = keyed
        }
        posing.preview(posed)

      case .move:
        guard let moved = slide(drag, to: p, camera) else { return true }

        // The move in the world, taken into each parent's space, where a joint's translation avars live.
        var posed: [Int: [String: Double]] = [:]
        for joint in drag.joints
        {
          let parent = rig.parents[joint]
          let parentToWorld = parent < 0 ? rig.skeletonToWorld : Pose.multiply(drag.from.jointToSkeleton[parent], rig.skeletonToWorld)
          let local = direction(moved, Pose.gf(parentToWorld).GetInverse().simd)
          let was = drag.values[joint] ?? [:]
          posed[joint] = [
            "tx": (was["tx"] ?? 0) + local.x,
            "ty": (was["ty"] ?? 0) + local.y,
            "tz": (was["tz"] ?? 0) + local.z,
          ]
        }

        // Goals that the root carries move in skeleton space by the same amount.
        if drag.joints.contains(where: { rig.parents[$0] < 0 })
        {
          let local = direction(moved, worldToSkeleton)
          for (end, was) in drag.values where !drag.joints.contains(end)
          {
            guard let x = was["goalX"], let y = was["goalY"], let z = was["goalZ"] else { continue }

            posed[end] = [
              "goalX": x + local.x,
              "goalY": y + local.y,
              "goalZ": z + local.z,
            ]
          }
        }
        posing.preview(posed)

      case .body:
        guard let body = posing.body, let moved = slide(drag, to: p, camera) else { return true }

        let local = direction(moved, worldToSkeleton)
        var places: [Int: SIMD3<Double>] = [:]
        for joint in drag.joints
        {
          places[joint] = Pose.row(drag.from.jointToSkeleton[joint], 3) + local
        }
        posing.preview(body.pull(places, holding: posing.hold))

      case .goal:
        guard let moved = slide(drag, to: p, camera) else { return true }

        let local = direction(moved, worldToSkeleton)
        var posed: [Int: [String: Double]] = [:]
        for joint in drag.joints
        {
          guard let was = drag.values[joint], let x = was["goalX"], let y = was["goalY"], let z = was["goalZ"] else { continue }

          posed[joint] = [
            "goalX": x + local.x,
            "goalY": y + local.y,
            "goalZ": z + local.z,
          ]
        }
        posing.preview(posed)
    }
    return true
  }

  /// A release keys what the drag posed, or picks what a click landed on, or picks the bones in the box.
  func poseEnded() -> Bool
  {
    guard let drag = posing.viewDrag else { return true }

    posing.viewDrag = nil
    if drag.kind == .box
    {
      if let box = posing.box, drag.moved, let camera
      {
        let skip = hiddenJoints
        let inside = posing.jointToWorld.indices.filter
        { i in
          guard !skip.contains(i), let q = camera.project(posing.jointToWorld[i]) else { return false }

          return box.contains(q)
        }
        posing.pick(inside, extend: drag.extend)
      }
      else if !drag.extend
      {
        // A click on empty space lets go of every bone.
        posing.deselectAll()
      }
      posing.box = nil
      return true
    }

    if drag.moved
    {
      posing.endDrag()
    }
    else if drag.frame == nil
    {
      posing.pick(drag.joint, extend: drag.extend)
    }
    return true
  }

  /// How far the drag moved in the world, on the plane through its starting point that faces the view.
  private func slide(_ drag: ViewDrag,
                     to p: CGPoint,
                     _ camera: Kraken.ViewCamera) -> SIMD3<Double>?
  {
    guard let rig = posing.rig else { return nil }

    let anchor = drag.kind == .goal
      ? drag.from.goals[drag.joint].map
      {
        Pose.row(Pose.multiply(Pose.matrix(x: SIMD3(1, 0, 0),
                                           y: SIMD3(0, 1, 0),
                                           z: SIMD3(0, 0, 1),
                                           origin: $0),
                               rig.skeletonToWorld),
                 3)
      }
      : Pose.row(Pose.multiply(drag.from.jointToSkeleton[drag.joint], rig.skeletonToWorld), 3)
    guard let anchor else { return nil }

    func hit(_ q: CGPoint) -> SIMD3<Double>?
    {
      let ray = camera.ray(q)
      let facing = Akari.Math.dot(ray.direction, camera.forward)
      guard abs(facing) > 1e-9 else { return nil }

      let t = Akari.Math.dot(anchor - ray.origin, camera.forward) / facing
      return ray.origin + ray.direction * t
    }

    guard let a = hit(drag.start), let b = hit(p) else { return nil }

    return b - a
  }

  /// A direction taken through a matrix, leaving out the matrix's translation.
  private func direction(_ v: SIMD3<Double>,
                         _ m: Pose.Matrix) -> SIMD3<Double>
  {
    Pose.row(m, 0) * v.x + Pose.row(m, 1) * v.y + Pose.row(m, 2) * v.z
  }

  private func distance(_ p: CGPoint,
                        _ a: CGPoint,
                        _ b: CGPoint) -> CGFloat
  {
    let dx = b.x - a.x
    let dy = b.y - a.y
    let length = dx * dx + dy * dy
    guard length > 1e-6 else { return hypot(p.x - a.x, p.y - a.y) }

    let t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / length))
    return hypot(p.x - (a.x + t * dx), p.y - (a.y + t * dy))
  }

  // MARK: between

  /// How far the pointer travels across the whole lean, from the key before to the key after.
  private static let leanReach: CGFloat = 400

  /// Starts leaning from the middle, with the pointer's current place standing for halfway between the two keys.
  private func beginLean()
  {
    leanFrom = mouse.x
    posing.lean(0.5)
    showLean()
  }

  /// Leans as the pointer moves, left toward the key before and right toward the key after.
  func leanMoved(to p: CGPoint)
  {
    guard let from = leanFrom else { return }

    posing.lean(min(max(0.5 + Double((p.x - from) / Self.leanReach), 0), 1))
    showLean()
  }

  /// Keys the leaned pose, or drops it and leaves the keys as they were.
  func endLean(keep: Bool)
  {
    guard leanFrom != nil else { return }

    leanFrom = nil
    if keep
    {
      posing.endLean()
      layout.status = "Keyed the in between"
    }
    else
    {
      posing.cancelLean()
      layout.status = ""
    }
  }

  private func showLean()
  {
    let percent = Int((posing.between * 100).rounded())
    layout.status = "Between \(percent)%"
  }

  /// The keys a lean takes while it runs. Return keys it and escape drops it.
  func leanKey(_ code: Int) -> Bool
  {
    switch code
    {
      case 36,
           76:
        endLean(keep: true)
      case 53:
        endLean(keep: false)
      default:
        break
    }
    return true
  }

  // MARK: keys

  /// The posing keys. A picks every bone, and alt a lets go of them all, as escape does. K keys the picked bones and
  /// alt k removes their keys, alt r and alt g reset their turn and their move, p pins them in place for full body
  /// posing, and the brackets walk up and down the hierarchy.
  func poseKey(_ code: Int,
               _ char: String,
               alt: Bool,
               shift: Bool = false) -> Bool
  {
    guard poses, let rig = posing.rig else { return false }
    if let taken = rigKey(code,
                          char,
                          alt: alt,
                          shift: shift)
    {
      return taken
    }

    // Shift a still adds.
    if !shift, code == 0 || char == "a"
    {
      // A picks bones in pose mode, never the prims of the scene behind them.
      if alt { posing.deselectAll() } else { posing.selectAll() }
      return true
    }

    // Shift e leans the pose at the playhead toward the key before or after it as the pointer moves.
    if shift, !alt, char == "e"
    {
      beginLean()
      return true
    }

    // K with nothing picked keys the whole pose.
    if posing.bone == nil, !alt, char == "k"
    {
      posing.keyPose()
      return true
    }

    guard let bone = posing.bone else { return false }

    switch (code, char, alt)
    {
      case (_, "k", false):
        posing.keyBone()
      case (_, "k", true):
        posing.unkeyBone()
      case (_, "p", false) where posing.wholeBody && posing.body != nil:
        posing.togglePins()
      case (_, "r", true):
        posing.resetBone(rotation: true,
                         translation: false)
      case (_, "g", true):
        posing.resetBone(rotation: false,
                         translation: true)
      case (_, "[", _):
        if rig.parents[bone] >= 0 { posing.pick(rig.parents[bone], extend: false) }
      case (_, "]", _):
        if let child = rig.children(bone).first { posing.pick(child, extend: false) }
      case (53, _, _):
        posing.deselectAll()
      default:
        return false
    }
    return true
  }
}
