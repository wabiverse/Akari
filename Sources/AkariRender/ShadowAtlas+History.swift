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

extension Akari.ShadowAtlas
{
  /// Holds the sun's levels coarse while it moves, then forces a few fine redraws once it settles.
  struct SunMotion
  {
    static let movingLodBias: Float = 2
    /// This is long enough to bridge the gaps between steps of a slow slider drag.
    static let holdDuration = 45
    /// The frames the fine levels stay forced after the bias drops.
    static let settleDuration = 5

    /// This starts pointing up so the shadows fly in on a scene's first load, which is kept on purpose for now.
    private(set) var smoothDirection: SIMD3<Float> = .init(0, 1, 0)

    /// Jumps to the sun instead of gliding, for when the sky trades its sun for the moon and neither shines.
    var jumps = false

    private var movingFrames = 0
    private var settleFrames = 0

    var lodBias: Float
    {
      movingFrames > 0 ? Self.movingLodBias : 0
    }

    /// The fraction of the way to the sun the glide moves each viewport frame.
    static let blendFactor: Float = 0.08
    /// How near the glide gets before it lands on the sun, about 0.03 degrees, which saves redraws.
    static let arrivalDistance: Float = 5e-4

    /// Returns true when the directional pages redraw this frame. `snap` lands right on the sun for final renders.
    mutating func advance(to direction: SIMD3<Float>,
                          snap: Bool = false) -> Bool
    {
      let target = Akari.ShadowAtlas.quantize(Akari.Math.normalize(direction))
      if snap
      {
        let changed = target != smoothDirection
          || movingFrames > 0
          || settleFrames > 0
        smoothDirection = target
        movingFrames = 0
        settleFrames = 0
        return changed
      }

      let continuousGlide = smoothDirection + (direction - smoothDirection) * (jumps ? 1 : Self.blendFactor)
      var nextSmooth = Akari.ShadowAtlas.quantize(Akari.Math.normalize(continuousGlide))
      if Akari.Math.lengthSquared(nextSmooth - target) < Self.arrivalDistance * Self.arrivalDistance
      {
        nextSmooth = target
      }

      let stepped = nextSmooth != smoothDirection

      let biasDropping = !stepped && movingFrames == 1
      if stepped
      {
        movingFrames = Self.holdDuration
        settleFrames = 0
      }
      else if movingFrames > 0 { movingFrames -= 1 }
      else if settleFrames > 0 { settleFrames -= 1 }

      let changed = stepped
        || biasDropping
        || settleFrames > 0
      if biasDropping { settleFrames = Self.settleDuration }

      smoothDirection = nextSmooth

      return changed
    }
  }

  struct DirectionalHistory
  {
    private var slotForLevel: [Int32: Int] = [:]
    private var freeSlotOffsets: [Int] = Array(0 ..< maxDirectionalTilemaps)
    private var lastGridOffset: [SIMD2<Int32>?] = Array(repeating: nil, count: maxDirectionalTilemaps)
    private var lastRotationFingerprint: [UInt64?] = Array(repeating: nil, count: maxDirectionalTilemaps)
    private var lastLevel: [Int32?] = Array(repeating: nil, count: maxDirectionalTilemaps)
    private var lastDepth: [SIMD3<Float>?] = Array(repeating: nil, count: maxDirectionalTilemaps)
    private var lastGlass: Bool?
    /// The offset per directional slot.
    private(set) var pendingShift: [SIMD2<Int32>] = Array(repeating: .zero, count: maxDirectionalTilemaps)

    /// The directional tilemaps active as of the last `render`, in loop position order.
    var slots: [Int] = []
    var view: Akari.Matrix4 = .identity

    /// Returns a stable per tilemap slot for each active directional entry, in fit order.
    mutating func assignSlots(_ directional: [Cascade],
                              technique: ShadowSettings.Technique) -> [Int]
    {
      switch technique
      {
        case .cascaded:
          return Array(0 ..< directional.count)

        case .clipmap:
          let activeLevels = Set(directional.map(\.absoluteLevel))
          return directional.map
          { cascade in
            if let existing = slotForLevel[cascade.absoluteLevel] { return existing }
            if
              freeSlotOffsets.isEmpty,
              let staleLevel = slotForLevel.keys.first(where: { !activeLevels.contains($0) })
            {
              freeSlotOffsets.append(slotForLevel.removeValue(forKey: staleLevel)!)
            }

            let offset = freeSlotOffsets.popLast() ?? 0
            slotForLevel[cascade.absoluteLevel] = offset
            return offset
          }
      }
    }

    /// `glass` is whether the sun has a glass map, which leaves the glass out of its pages, so a change redraws every
    /// level. A level that was off last frame redraws too, since nothing told its pages about what moved while it was off.
    mutating func updateShifts(_ directional: [Cascade],
                               slots: [Int],
                               glass: Bool)
    {
      let shownBefore = Set(self.slots)
      pendingShift = Array(repeating: .zero, count: maxDirectionalTilemaps)
      let glassChanged = lastGlass.map { $0 != glass } ?? false
      lastGlass = glass
      for (i, offset) in slots.enumerated()
      {
        let cascade = directional[i]
        let gridOffset = SIMD2<Int32>(cascade.gridOffsetX, cascade.gridOffsetY)
        let rotationFingerprint = rotationOnlyFingerprint(cascade.view)

        var isDirty = lastGridOffset[offset] == nil
          || glassChanged
          || !shownBefore.contains(offset)

        if let lastRotation = lastRotationFingerprint[offset], lastRotation != rotationFingerprint
        {
          isDirty = true
        }

        if let previousLevel = lastLevel[offset], previousLevel != cascade.absoluteLevel
        {
          isDirty = true
        }

        let depth = SIMD3<Float>(cascade.view.transform(.zero).z, cascade.zScale, cascade.zBias)
        if let previousDepth = lastDepth[offset], previousDepth != depth
        {
          isDirty = true
        }

        lastDepth[offset] = depth
        if let last = lastGridOffset[offset]
        {
          let delta = gridOffset &- last
          if abs(delta.x) > Int32(tilemapRes) || abs(delta.y) > Int32(tilemapRes)
          {
            isDirty = true
          }
        }

        lastRotationFingerprint[offset] = rotationFingerprint
        lastLevel[offset] = cascade.absoluteLevel

        pendingShift[offset] = isDirty
          ? SIMD2<Int32>(Int32(tilemapRes), Int32(tilemapRes))
          : gridOffset &- lastGridOffset[offset]!
        lastGridOffset[offset] = gridOffset
      }
    }
  }

  struct PunctualHistory
  {
    private var lastFingerprint: [UInt64?] = Array(repeating: nil, count: maxPunctualTilemaps)
    /// The dirty bits for punctual lights only. Slots 32 and up spill into the next words.
    var pendingDirty: SIMD4<Int32> = .zero
    /// The frames since each face last moved.
    private(set) var stillFrames = Array(repeating: 0, count: maxPunctualTilemaps)

    /// Marks a face dirty when its view moved, or when its light gained or lost a glass map. A light with a glass map
    /// leaves the glass out of its pages, so pages drawn before the change hold the wrong glass until they redraw.
    mutating func update(_ punctualFaces: [[PunctualFace]],
                         glassSlots: UInt32)
    {
      for lightIdx in 0 ..< maxPunctualLights where punctualFaces[lightIdx].count == 6
      {
        let glass = UInt64((glassSlots >> UInt32(lightIdx)) & 1)
        for face in 0 ..< facesPerLight
        {
          let slot = lightIdx * facesPerLight + face
          let key = fingerprint(punctualFaces[lightIdx][face].viewProjection) ^ glass
          stillFrames[slot] = lastFingerprint[slot] == key ? stillFrames[slot] + 1 : 0
          if
            let last = lastFingerprint[slot],
            last != key
          {
            pendingDirty[slot / 32] |= Int32(bitPattern: 1 << UInt32(slot % 32))
          }

          lastFingerprint[slot] = key
        }
      }
    }
  }

  /// What `markPageUsage` fit for `render` to draw this frame.
  struct FrameFit
  {
    var directional: [Cascade] = []
    var slots: [Int] = []
    var punctualFaces: [[PunctualFace]] = []
    var lightDirection = SIMD3<Float>(0, 0, 1)
    var cameraWorld = SIMD3<Float>.zero
    var sunChanged = false
    var isCurrent = false
    var castersMoved = false
    var redraw = CasterRedraw.none
    /// The moved static caster boxes, uploaded to `Frame.movedStaticBoxes`, whose tiles redraw.
    var staticRedraw = 0
    /// Every moved caster box of this frame, six floats each.
    var movedBoxes: [Float] = []
    /// The point light faces whose pages this frame makes stale.
    var staleFaces: Set<Int> = []
  }

  /// What a scene change left stale in the shadow pages.
  enum CasterRedraw: Equatable
  {
    case none
    /// Only around this many moved boxes, uploaded to `Frame.movedBoxes`.
    case boxes(Int)
    case all

    var isNeeded: Bool
    {
      self != .none && self != .boxes(0)
    }
  }

  /// A batch's caster boxes and keys, read in place, for finding the casters that moved between revisions.
  public typealias Casters = (bounds: [Float], keys: [UInt64])

  /// Finds the casters that moved or changed between scene revisions.
  struct CasterMotion
  {
    /// Each caster's hash of its box and key, sorted, with where it sits across `parts`.
    private var previous: (hashes: [UInt64], order: [Int32], parts: [Casters])?

    private static func sorted(_ parts: [Casters]) -> (hashes: [UInt64], order: [Int32])
    {
      var hashes: [UInt64] = []
      hashes.reserveCapacity(parts.reduce(0) { $0 + min($1.keys.count, $1.bounds.count / 6) })
      for part in parts
      {
        part.bounds.withUnsafeBufferPointer
        { b in
          for i in 0 ..< min(part.keys.count, b.count / 6)
          {
            var h: UInt64 = 14_695_981_039_346_656_037 ^ part.keys[i]
            for k in 0 ..< 6
            {
              h = (h ^ UInt64(b[i * 6 + k].bitPattern)) &* 1_099_511_628_211
            }
            hashes.append(h ^ (h >> 29))
          }
        }
      }

      let order = (0 ..< Int32(hashes.count)).sorted { hashes[Int($0)] < hashes[Int($1)] }
      return (order.map { hashes[Int($0)] }, order)
    }

    private static func box(_ parts: [Casters],
                            _ index: Int32) -> ArraySlice<Float>
    {
      var i = Int(index)
      for part in parts
      {
        let count = min(part.keys.count, part.bounds.count / 6)
        if i < count { return part.bounds[i * 6 ..< i * 6 + 6] }
        i -= count
      }

      return []
    }

    /// Returns the old and new boxes of every changed caster, merged down to `limit`. Returns nil on the first frame,
    /// when every shadow redraws.
    mutating func movedBoxes(_ parts: [Casters],
                             limit: Int) -> [Float]?
    {
      let next = Self.sorted(parts)
      defer { previous = (next.hashes, next.order, parts) }
      guard let previous else { return nil }

      var moved: [Float] = []
      var i = 0
      var j = 0
      let a = next.hashes
      let b = previous.hashes
      while i < a.count || j < b.count
      {
        let h = i < a.count && (j >= b.count || a[i] <= b[j]) ? a[i] : b[j]
        let firstNew = i
        let firstOld = j
        while i < a.count, a[i] == h
        {
          i += 1
        }
        while j < b.count, b[j] == h
        {
          j += 1
        }
        guard i - firstNew != j - firstOld else { continue }
        moved += i > firstNew ? Self.box(parts, next.order[firstNew]) : Self.box(previous.parts, previous.order[firstOld])
      }

      return moved.count / 6 > limit ? Self.merge(moved, into: limit) : moved
    }

    /// Unions neighboring boxes in morton order into `limit` boxes.
    private static func merge(_ boxes: [Float],
                              into limit: Int) -> [Float]
    {
      let count = boxes.count / 6
      func box(_ i: Int) -> (min: SIMD3<Float>, max: SIMD3<Float>)
      {
        let o = i * 6
        return (SIMD3(boxes[o], boxes[o + 1], boxes[o + 2]), SIMD3(boxes[o + 3], boxes[o + 4], boxes[o + 5]))
      }

      var lo = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
      var hi = -lo
      for i in 0 ..< count
      {
        lo = pointwiseMin(lo, box(i).min)
        hi = pointwiseMax(hi, box(i).max)
      }

      let scale = 1023 / pointwiseMax(hi - lo, SIMD3(repeating: 1e-6))

      func spread(_ v: UInt32) -> UInt32
      {
        var x = v & 0x3FF
        x = (x | (x << 16)) & 0x0300_00FF
        x = (x | (x << 8)) & 0x0300_F00F
        x = (x | (x << 4)) & 0x030C_30C3
        x = (x | (x << 2)) & 0x0924_9249
        return x
      }

      let keys = (0 ..< count).map
      { i in
        let q = (((box(i).min + box(i).max) * 0.5 - lo) * scale).rounded(.down)
        return spread(UInt32(q.x)) | (spread(UInt32(q.y)) << 1) | (spread(UInt32(q.z)) << 2)
      }

      let order = (0 ..< count).sorted { keys[$0] < keys[$1] }

      var merged: [Float] = []
      merged.reserveCapacity(limit * 6)
      for group in 0 ..< limit
      {
        let members = order[group * count / limit ..< (group + 1) * count / limit]
        guard let first = members.first else { continue }
        var groupMin = box(first).min
        var groupMax = box(first).max
        for i in members
        {
          groupMin = pointwiseMin(groupMin, box(i).min)
          groupMax = pointwiseMax(groupMax, box(i).max)
        }

        merged += [
          groupMin.x,
          groupMin.y,
          groupMin.z,
          groupMax.x,
          groupMax.y,
          groupMax.z,
        ]
      }

      return merged
    }
  }
}
