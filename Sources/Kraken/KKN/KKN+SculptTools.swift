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

extension Kraken
{
  /// What a press on the sculpt does: strokes of the brush in hand, or one of the tools that work on all of it.
  enum SculptTool: String, CaseIterable
  {
    case brush = "Brush"
    case shape = "Add Shape"
    case boxMask = "Box Mask"
    case boxTrim = "Box Trim"
    case move = "Move"
    case rotate = "Rotate"
    case scale = "Scale"

    /// Whether the tool works in a box that is dragged across the view.
    var dragsBox: Bool
    {
      self == .boxMask || self == .boxTrim
    }

    /// Whether the tool moves the clay that isn't masked.
    var transforms: Bool
    {
      self == .move
        || self == .rotate
        || self == .scale
    }

    var symbol: String
    {
      switch self
      {
        case .brush: "paintbrush.pointed.fill"
        case .shape: "cube"
        case .boxMask: "rectangle.dashed.badge.record"
        case .boxTrim: "crop"
        case .move: "arrow.up.and.down.and.arrow.left.and.right"
        case .rotate: "arrow.triangle.2.circlepath"
        case .scale: "arrow.up.left.and.arrow.down.right"
      }
    }

    var help: String
    {
      switch self
      {
        case .brush: "Sculpts with the brush picked under the viewport."
        case .shape: "Adds the shape where you click."
        case .boxMask: "Masks everything in a box you drag. Hold Option to clear it."
        case .boxTrim: "Cuts away everything in a box you drag."
        case .move: "Drags the clay that isn't masked."
        case .rotate: "Turns the clay that isn't masked around its middle."
        case .scale: "Sizes the clay that isn't masked around its middle."
      }
    }
  }

  /// A box dragged across the view, as the four planes it cuts through the clay. It reaches as far as the view does.
  struct SculptBox
  {
    /// Each plane as its normal, which points into the box, and its distance along it.
    private var planes: [SIMD4<Float>] = []

    /// Takes the rays through the box's corners, in order around it.
    init?(corners: [SculptPointer])
    {
      guard corners.count == 4 else { return nil }

      let middle = corners.reduce(SIMD3<Float>.zero) { $0 + $1.origin + $1.direction } / 4
      for i in 0 ..< 4
      {
        let a = corners[i]
        let b = corners[(i + 1) % 4]
        let n = Akari.Math.cross(a.direction, b.origin + b.direction - a.origin)
        let length = Akari.Math.length(n)
        guard length > 1e-9 else { return nil }

        let plane = SIMD4(n / length, -Akari.Math.dot(n / length, a.origin))
        planes.append(Akari.Math.dot(plane, SIMD4(middle, 1)) < 0 ? -plane : plane)
      }
    }

    /// The distance from the box's sides, which is below zero in the box.
    func distance(_ p: SIMD3<Float>) -> Float
    {
      let q = SIMD4(p, 1)
      return -planes.reduce(Float.infinity) { min($0, Akari.Math.dot($1, q)) }
    }

    /// The same box on the other side of an axis.
    func mirrored(_ axis: Int) -> SculptBox
    {
      var box = self
      for i in box.planes.indices
      {
        box.planes[i][axis] *= -1
      }
      return box
    }
  }

  /// A drag of one of the tools that move the clay, from the clay as the drag found it.
  struct SculptDrag
  {
    var tool: SculptTool
    var start: SIMD3<Float>
    var pivot: SIMD3<Float>
    /// The shortest arm that sizing works with, so a drag from the middle of the clay doesn't blow it up.
    var arm: Float
    var forward: SIMD3<Float>
    /// The clay and where it sat in the scene before the drag.
    var volume: SculptVolume
    var frame: Akari.Math.Float4x4
    var masked: Bool
    var matrix = Akari.Math.Float4x4.identity
    /// Whether the clay still has to follow the last move.
    var waits = false

    /// The matrix that takes the clay along to `point`, on the plane through the pivot that faces the view.
    func matrix(to point: SIMD3<Float>) -> Akari.Math.Float4x4
    {
      let from = start - pivot
      let to = point - pivot
      switch tool
      {
        case .rotate:
          let angle = atan2(Akari.Math.dot(Akari.Math.cross(from, to), forward), Akari.Math.dot(from, to))
          return Self.around(pivot, .init(Akari.Math.QuaternionFloat(angle: angle, axis: forward)))
        case .scale:
          let reach = Akari.Math.length(from)
          let size = 1 + (Akari.Math.length(to) - reach) / max(reach, arm)
          return Self.around(pivot, scale: min(max(size, 0.05), 20))
        default:
          var matrix = Akari.Math.Float4x4.identity
          matrix.columns.3 = SIMD4(to - from, 1)
          return matrix
      }
    }

    static func around(_ pivot: SIMD3<Float>,
                       _ turn: Akari.Math.Float4x4 = .identity,
                       scale: Float = 1) -> Akari.Math.Float4x4
    {
      var matrix = turn
      matrix.columns.0 *= scale
      matrix.columns.1 *= scale
      matrix.columns.2 *= scale
      let q = matrix * SIMD4(pivot, 0)
      matrix.columns.3 = SIMD4(pivot - SIMD3(q.x, q.y, q.z), 1)
      return matrix
    }
  }
}

// MARK: tools

extension Kraken.Sculpt
{
  /// The box and its copies across the mirror's axes.
  private func mirrored(_ box: Kraken.SculptBox) -> [Kraken.SculptBox]
  {
    mirror.ordered.map(\.rawValue).reduce([box]) { boxes, axis in boxes + boxes.map { $0.mirrored(axis) } }
  }

  /// Masks everything in a box, or clears the mask there.
  func mask(in box: Kraken.SculptBox,
            clears: Bool = false)
  {
    guard primPath != nil else { return }

    let boxes = mirrored(box)
    wholeEdit
    {
      volume.mask(in: boxes, clears: clears)
      remeshAll()
    }
  }

  /// Cuts away the clay in a box, except where it is masked.
  func trim(_ box: Kraken.SculptBox)
  {
    guard primPath != nil else { return }

    let boxes = mirrored(box)
    wholeEdit
    {
      volume.cut(boxes)
      remeshAll()
    }
  }

  /// Starts moving the clay with the tool in hand.
  func beginDrag(_ pointer: Kraken.SculptPointer) -> Bool
  {
    guard primPath != nil,
          !isRemeshing,
          tool.transforms else { return false }

    settle()
    guard let pivot = volume.middle,
          let bounds = volume.bounds else { return false }

    drag = Kraken.SculptDrag(tool: tool,
                             start: pointer.onPlane(through: pivot),
                             pivot: pivot,
                             arm: max(Akari.Math.distance(bounds.lo, bounds.hi) * 0.25, 1e-6),
                             forward: pointer.forward,
                             volume: volume,
                             frame: frame,
                             masked: volume.hasMask)
    return true
  }

  func drag(to pointer: Kraken.SculptPointer)
  {
    guard var moved = drag else { return }

    // the pointer's ray is in the clay's own space, which moves along with a drag of all of it
    let own = moved.masked ? .identity : moved.matrix
    let q = own * SIMD4(pointer.onPlane(through: (own.inverse * SIMD4(moved.pivot, 1)).xyz), 1)
    moved.matrix = moved.matrix(to: q.xyz)
    moved.waits = true
    drag = moved
  }

  /// Shows the clay where the drag has it. All of it moves as one piece, and only a mask has to be worked through.
  func followDrag()
  {
    guard var moved = drag, moved.waits else { return }

    moved.waits = false
    drag = moved
    if moved.masked
    {
      volume = moved.volume.transformed(by: moved.matrix)
      remeshAll()
    }
    else
    {
      frame = moved.frame * moved.matrix
      revision += 1
    }
  }

  /// Keeps the clay where the drag left it, as one undo step.
  func endDrag()
  {
    guard let finished = drag else { return }

    drag = nil
    frame = finished.frame
    volume = finished.volume
    guard finished.matrix != .identity
    else
    {
      if finished.masked { remeshAll() }
      return
    }

    transform(by: finished.matrix)
  }

  /// Puts the clay back where the drag found it.
  func cancelDrag()
  {
    guard let dropped = drag else { return }

    drag = nil
    frame = dropped.frame
    volume = dropped.volume
    remeshAll()
  }

  /// Moves, turns or sizes the clay that isn't masked, as one undo step.
  func transform(by matrix: Akari.Math.Float4x4)
  {
    guard primPath != nil, !isRemeshing else { return }

    settle()
    let isWhole = !volume.hasMask
    pushStep(.whole(volume, pencil))
    volume = volume.transformed(by: matrix)
    if isWhole
    {
      pencil = pencil.map
      { line in
        var line = line
        line.points = line.points.map { (matrix * SIMD4($0, 1)).xyz }
        return line
      }
      pencilRevision += 1
    }
    remeshAll()
    scheduleWrite()
  }
}

// MARK: volume

extension Kraken.SculptVolume
{
  /// The middle of the clay that isn't masked, or of all of it when a mask covers everything.
  var middle: SIMD3<Float>?
  {
    let size = Float(Kraken.SculptBrick.side) * voxel
    let free = bricks.filter { !$0.value.mask.contains { $0 > 127 } }.map(\.key)
    guard !free.isEmpty else { return bounds.map { ($0.lo + $0.hi) * 0.5 } }

    var lo = free[0]
    var hi = free[0]
    for k in free
    {
      lo = Akari.Math.min(lo, k)
      hi = Akari.Math.max(hi, k)
    }
    return SIMD3<Float>(lo &+ hi &+ 1) * 0.5 * size
  }

  var hasMask: Bool
  {
    bricks.values.contains { $0.mask.contains { $0 > 127 } }
  }

  /// Masks the clay in the boxes, or clears the mask there.
  func mask(in boxes: [Kraken.SculptBox],
            clears: Bool)
  {
    edit(Array(bricks.keys))
    { v in
      if boxes.contains(where: { $0.distance(v.p) <= 0 }) { v.mask = clears ? 0 : 255 }
    }
  }

  /// Cuts away the clay in the boxes, except where it is masked.
  func cut(_ boxes: [Kraken.SculptBox])
  {
    func shape(_ p: SIMD3<Float>) -> Float
    {
      boxes.reduce(Float.infinity) { min($0, $1.distance(p)) }
    }

    let size = Float(Kraken.SculptBrick.side) * voxel
    let reach = size * 0.87 + band

    // solid bricks near the cut get a surface, and the ones well within it go
    for k in Array(inside)
    {
      let d = shape((SIMD3<Float>(k) + 0.5) * size)
      if d < reach { densify(k) }
    }

    let keys = Array(bricks.keys)
    edit(keys)
    { v in
      let cut = max(v.d, -shape(v.p))
      v.d += (cut - v.d) * (1 - Float(v.mask) / 255)
    }
    compact(keys)
  }

  /// The solid bricks that masked clay surrounds. They keep no mask of their own, so it spreads to them from the
  /// surface.
  private var maskedInside: Set<SIMD3<Int32>>
  {
    let steps: [SIMD3<Int32>] = [
      SIMD3(-1, 0, 0),
      SIMD3(1, 0, 0),
      SIMD3(0, -1, 0),
      SIMD3(0, 1, 0),
      SIMD3(0, 0, -1),
      SIMD3(0, 0, 1),
    ]
    var reached: [SIMD3<Int32>: Bool] = [:]
    var front: [(key: SIMD3<Int32>, masked: Bool)] = bricks.map
    { k, brick in
      (k, brick.mask.count { $0 > 127 } > Kraken.SculptBrick.count / 2)
    }

    while !front.isEmpty
    {
      var next: [(key: SIMD3<Int32>, masked: Bool)] = []
      for (k, masked) in front
      {
        for step in steps where inside.contains(k &+ step) && reached[k &+ step] == nil
        {
          reached[k &+ step] = masked
          next.append((k &+ step, masked))
        }
      }
      front = next
    }
    return Set(reached.filter(\.value).keys)
  }

  /// Returns a copy with its clay moved by `matrix`, which may move, turn and size it evenly. Masked clay stays where it
  /// is, and the clay between the two stretches.
  func transformed(by matrix: Akari.Math.Float4x4) -> Kraken.SculptVolume
  {
    let out = Kraken.SculptVolume(voxel: voxel)
    out.base = base
    out.bandVoxels = bandVoxels
    guard !isEmpty else { return out }

    let inverse = matrix.inverse
    let scale = Akari.Math.length(matrix.columns.0.xyz)
    let holds = hasMask
    let fixed = holds ? maskedInside : []
    let side = Kraken.SculptBrick.side
    let size = Float(side) * voxel
    let pad = SIMD3<Float>(repeating: band + voxel * 2)

    /// whether the clay at a point stays where it is
    func stays(_ p: SIMD3<Float>) -> Bool
    {
      let g = Self.whole((p / voxel).rounded(.toNearestOrAwayFromZero))
      let k = Self.key(g)
      guard let brick = bricks[k] else { return fixed.contains(k) }

      let l = Self.local(g)
      return brick.mask[Kraken.SculptBrick.index(l.x, l.y, l.z)] > 127
    }

    func box(_ k: SIMD3<Int32>) -> (lo: SIMD3<Float>, hi: SIMD3<Float>)
    {
      let lo = SIMD3<Float>(k) * size
      var a = SIMD3<Float>(repeating: .infinity)
      var b = SIMD3<Float>(repeating: -.infinity)
      for corner in 0 ..< 8
      {
        let p = lo + SIMD3(Float(corner & 1), Float(corner >> 1 & 1), Float(corner >> 2 & 1)) * size
        let q = (matrix * SIMD4(p, 1)).xyz
        a = Akari.Math.min(a, q)
        b = Akari.Math.max(b, q)
      }
      return (a, b)
    }

    // the surface can only be near where it was, where it goes, or between the two beside the mask
    var near = Set<SIMD3<Int32>>()
    for (k, brick) in bricks
    {
      let masked = holds ? brick.mask.count { $0 > 127 } : 0
      let lo = SIMD3<Float>(k) * size
      var (a, b) = box(k)
      if masked == Kraken.SculptBrick.count { (a, b) = (lo, lo + size) }
      else if masked > 0 { (a, b) = (Akari.Math.min(a, lo), Akari.Math.max(b, lo + size)) }
      near.formUnion(out.keys(from: a - pad, to: b + pad))
    }

    /// where the clay that ends up at a point comes from, and how much its distances grow
    func source(_ p: SIMD3<Float>) -> (point: SIMD3<Float>, scale: Float)
    {
      let q = (inverse * SIMD4(p, 1)).xyz
      guard holds else { return (q, scale) }

      switch (stays(q), stays(p))
      {
        case (false, false): return (q, scale)
        case (true, true): return (p, 1)
        case (false, true): return sample(q) * scale < sample(p) ? (q, scale) : (p, 1)
        case (true, false):
          // the place between holds the clay from the mask's rim, stretched along the move
          var free: Float = 0
          var held: Float = 1
          for _ in 0 ..< 8
          {
            let middle = (free + held) * 0.5
            if stays(p + (q - p) * middle) { held = middle } else { free = middle }
          }
          return (p + (q - p) * held, 1)
      }
    }

    let full = band * 0.999
    let wide = out.band
    func distance(_ from: (point: SIMD3<Float>, scale: Float)) -> Float
    {
      let d = sample(from.point)
      if abs(d) >= full { return d < 0 ? -wide : wide }
      return max(min(d * from.scale, wide), -wide)
    }

    let keys = Array(near)
    var made = [Kraken.SculptBrick?](repeating: nil, count: keys.count)
    made.withUnsafeMutableBufferPointer
    { made in
      Kraken.concurrently(keys.count)
      { i in
        let brick = Kraken.SculptBrick(fill: wide, color: base)
        for z in 0 ..< side
        {
          for y in 0 ..< side
          {
            for x in 0 ..< side
            {
              let p = SIMD3<Float>(keys[i] &* side &+ SIMD3(x, y, z)) * voxel
              let from = source(p)
              let index = Kraken.SculptBrick.index(x, y, z)
              brick.distance[index] = distance(from)
              brick.color[index] = paint(from.point)
              if holds, stays(p), stays(from.point) { brick.mask[index] = 255 }
            }
          }
        }
        made[i] = brick
      }
    }

    for (k, brick) in zip(keys, made)
    {
      out.bricks[k] = brick
    }

    // the bricks that are solid all through lie where solid clay was or went
    var solid = Set<SIMD3<Int32>>()
    for k in inside
    {
      let (a, b) = box(k)
      solid.formUnion(out.keys(from: a, to: b))
      if fixed.contains(k) { solid.insert(k) }
    }
    for k in solid where !near.contains(k) && distance(source((SIMD3<Float>(k) + 0.5) * size)) < 0
    {
      out.inside.insert(k)
    }

    out.compact(keys)
    return out
  }
}

private extension SIMD4<Float>
{
  var xyz: SIMD3<Float>
  {
    SIMD3(x, y, z)
  }
}
