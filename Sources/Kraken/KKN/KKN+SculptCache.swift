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
  /// A sculpt's surface as usd keeps it, which is everything the volume can be rebuilt from.
  struct SculptSurface
  {
    var points: [SIMD3<Float>] = []
    var normals: [SIMD3<Float>] = []
    var triangles: [Int32] = []
    /// Display paint in rgb with gloss in alpha, one per point.
    var colors: [SIMD4<UInt8>] = []
    /// The mask, one per point, or empty when nothing is masked.
    var mask: [UInt8] = []
  }

  /// The volumes behind sculpts, cached by surface hash. They are rebuilt from the usd surface when missing, and
  /// expired by age, count and size.
  enum SculptCache
  {
    /// How many volumes, bytes and days the folder keeps, set from the preferences.
    nonisolated(unsafe) static var limits = Akari.CacheLimits.sculpts

    /// The last entry each sculpt wrote that no save or open has claimed, which is the one its next write replaces.
    private nonisolated(unsafe) static var pending: [String: String] = [:]

    /// The entries that a save or an open claimed this run, which are never taken as some sculpt's stale write.
    private nonisolated(unsafe) static var claimed: Set<String> = []
    private static let lock = NSLock()

    static var folder: URL
    {
      Akari.CacheFolder.named("Sculpts")
    }

    /// Returns a stable hash of the arrays a surface is written as, the same on every run and machine.
    static func key(points: [Float],
                    indices: [Int32],
                    colors: [Float],
                    gloss: [Float],
                    mask: [Float]) -> String
    {
      var a: UInt64 = 0xCBF2_9CE4_8422_2325
      var b: UInt64 = 0x8422_2325_CBF2_9CE4
      func mix(_ word: UInt64)
      {
        a = (a ^ word) &* 0x0000_0100_0000_01B3
        b = (b ^ (word &* 0x9E37_79B9_7F4A_7C15)) &* 0x0000_0100_0000_01B3
        b = (b << 31) | (b >> 33)
      }

      func feed(_ bytes: UnsafeRawBufferPointer)
      {
        mix(UInt64(bytes.count))
        var at = 0
        while at + 8 <= bytes.count
        {
          mix(bytes.loadUnaligned(fromByteOffset: at, as: UInt64.self))
          at += 8
        }

        var tail: UInt64 = 0
        var shift: UInt64 = 0
        while at < bytes.count
        {
          tail |= UInt64(bytes[at]) << shift
          shift += 8
          at += 1
        }
        mix(tail)
      }

      points.withUnsafeBytes(feed)
      indices.withUnsafeBytes(feed)
      colors.withUnsafeBytes(feed)
      gloss.withUnsafeBytes(feed)
      mask.withUnsafeBytes(feed)
      return String(format: "%016llx%016llx", a, b)
    }

    static func url(_ key: String) -> URL
    {
      folder.appendingPathComponent("\(key).akvol")
    }

    /// Keeps a volume under its key. Writes from a save or an open are claimed and stay, while others replace the
    /// sculpt's previous write.
    static func store(_ data: Data,
                      key: String,
                      owner: String,
                      claim: Bool)
    {
      try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      try? data.write(to: url(key), options: .atomic)

      lock.lock()
      let previous = pending[owner]
      if claim
      {
        claimed.insert(key)
        pending[owner] = nil
      }
      else
      {
        pending[owner] = key
      }
      let stale = previous.flatMap { $0 != key && !claimed.contains($0) ? $0 : nil }
      lock.unlock()

      if let stale { try? FileManager.default.removeItem(at: url(stale)) }
      prune()
    }

    /// Claims every sculpt's latest write, for a save that now points at them.
    static func claimPending()
    {
      lock.lock()
      claimed.formUnion(pending.values)
      pending.removeAll()
      lock.unlock()
    }

    /// Returns the volume kept under a key, or nil when it was never kept or has been cleared.
    static func load(_ key: String) -> Kraken.SculptVolume?
    {
      let file = url(key)
      guard let data = try? Data(contentsOf: file) else { return nil }

      // An opened volume counts as used, so it is claimed for this run and its month starts over.
      lock.lock()
      claimed.insert(key)
      lock.unlock()
      Akari.CacheFolder.touch(file)
      return Kraken.SculptVolume.decode(data)
    }

    /// Drops what hasn't been used within the age limit, then the least recently used entries past the count or the
    /// size.
    static func prune()
    {
      Akari.CacheFolder.prune(folder, limits: limits) { $0.pathExtension == "akvol" }
    }
  }
}

// MARK: rebuilding

extension Kraken.SculptVolume
{
  /// Returns the nearest point of a triangle to p, with the weights of b and c there.
  @inline(__always)
  static func closest(_ p: SIMD3<Float>,
                      _ a: SIMD3<Float>,
                      _ b: SIMD3<Float>,
                      _ c: SIMD3<Float>) -> (point: SIMD3<Float>, v: Float, w: Float)
  {
    let ab = b - a
    let ac = c - a
    let ap = p - a
    let d1 = Akari.Math.dot(ab, ap)
    let d2 = Akari.Math.dot(ac, ap)
    if d1 <= 0, d2 <= 0 { return (a, 0, 0) }

    let bp = p - b
    let d3 = Akari.Math.dot(ab, bp)
    let d4 = Akari.Math.dot(ac, bp)
    if d3 >= 0, d4 <= d3 { return (b, 1, 0) }

    let vc = d1 * d4 - d3 * d2
    if vc <= 0, d1 >= 0, d3 <= 0
    {
      let v = d1 / (d1 - d3)
      return (a + ab * v, v, 0)
    }

    let cp = p - c
    let d5 = Akari.Math.dot(ab, cp)
    let d6 = Akari.Math.dot(ac, cp)
    if d6 >= 0, d5 <= d6 { return (c, 0, 1) }

    let vb = d5 * d2 - d1 * d6
    if vb <= 0, d2 >= 0, d6 <= 0
    {
      let w = d2 / (d2 - d6)
      return (a + ac * w, 0, w)
    }

    let va = d3 * d6 - d5 * d4
    if va <= 0, d4 - d3 >= 0, d5 - d6 >= 0
    {
      let w = (d4 - d3) / ((d4 - d3) + (d5 - d6))
      return (b + (c - b) * w, 1 - w, w)
    }

    let sum = va + vb + vc
    guard sum > 1e-20 else { return (a, 0, 0) }
    let v = vb / sum
    let w = vc / sum
    return (a + ab * v + ac * w, v, w)
  }

  /// What a run of triangles found for the grid points of one brick.
  private struct Found
  {
    var distance = [Float](repeating: .infinity, count: Kraken.SculptBrick.count)
    var signed = [Float](repeating: 0, count: Kraken.SculptBrick.count)
    var color = [SIMD4<UInt8>](repeating: .zero, count: Kraken.SculptBrick.count)
    var mask = [UInt8](repeating: 0, count: Kraken.SculptBrick.count)

    /// Writes one grid point in place, because a copy taken out of the dictionary would copy all four arrays on every
    /// write.
    mutating func set(_ i: Int,
                      distance d: Float,
                      signed: Float,
                      color c: SIMD4<UInt8>,
                      mask m: UInt8)
    {
      distance[i] = d
      self.signed[i] = signed
      color[i] = c
      mask[i] = m
    }

    /// Keeps whichever of the two found each point nearer.
    mutating func take(_ other: Found)
    {
      for i in 0 ..< Kraken.SculptBrick.count where other.distance[i] < distance[i]
      {
        distance[i] = other.distance[i]
        signed[i] = other.signed[i]
        color[i] = other.color[i]
        mask[i] = other.mask[i]
      }
    }
  }

  /// Returns every point's normal from the faces around it, each weighted by the angle at which it meets the point.
  static func cornerNormals(_ points: [SIMD3<Float>],
                            _ tris: [Int32]) -> [SIMD3<Float>]
  {
    var normals = [SIMD3<Float>](repeating: .zero, count: points.count)
    for t in stride(from: 0,
                    to: tris.count - 2,
                    by: 3)
    {
      let ia = Int(tris[t])
      let ib = Int(tris[t + 1])
      let ic = Int(tris[t + 2])
      let a = points[ia]
      let b = points[ib]
      let c = points[ic]
      let cross = Akari.Math.cross(b - a, c - a)
      let size = Akari.Math.length(cross)
      guard size > 1e-12 else { continue }

      let n = cross / size
      normals[ia] += n * angle(b - a, c - a)
      normals[ib] += n * angle(c - b, a - b)
      normals[ic] += n * angle(a - c, b - c)
    }
    for i in normals.indices where Akari.Math.lengthSquared(normals[i]) > 1e-20
    {
      normals[i] = Akari.Math.unit(normals[i])
    }
    return normals
  }

  @inline(__always)
  private static func angle(_ one: SIMD3<Float>,
                            _ two: SIMD3<Float>) -> Float
  {
    let lengths = Akari.Math.length(one) * Akari.Math.length(two)
    return lengths > 0 ? acos(Akari.Math.clamp(Akari.Math.dot(one, two) / lengths, -1, 1)) : 0
  }

  /// Returns a volume rebuilt from a sculpt's surface, with true distances and the paint, gloss and mask within the
  /// band.
  static func fromMesh(_ surface: Kraken.SculptSurface,
                       voxel: Float,
                       base: SIMD4<UInt8>) -> Kraken.SculptVolume
  {
    let volume = Kraken.SculptVolume(voxel: voxel)
    volume.base = base
    let points = surface.points
    let tris = surface.triangles
    let count = tris.count / 3
    guard count > 0, voxel > 0 else { return volume }

    let reach = volume.band
    // A mesh brought in without normals gets each point's faces averaged by the angle at which they meet it, since one
    // face's normal gets inside and outside wrong off a hard edge and leaves loose specks of clay beside it.
    let normals = surface.normals.count == points.count ? surface.normals : Self.cornerNormals(points, tris)
    let hasNormals = normals.count == points.count
    let hasColors = surface.colors.count == points.count
    let hasMask = surface.mask.count == points.count

    // An open sheet has no inside, so it becomes clay two voxels thick that ends at its rim.
    let rims = Kraken.SculptRims(surface)

    // Runs of neighboring triangles. The mesher writes them brick by brick, so a run stays in one place.
    var runs: [Range<Int>] = []
    var start = 0
    var lo = SIMD3<Float>(repeating: .infinity)
    var hi = SIMD3<Float>(repeating: -.infinity)
    for t in 0 ..< count
    {
      let a = points[Int(tris[t * 3])]
      let b = points[Int(tris[t * 3 + 1])]
      let c = points[Int(tris[t * 3 + 2])]
      let nlo = Akari.Math.min(lo, Akari.Math.min(a, Akari.Math.min(b, c)))
      let nhi = Akari.Math.max(hi, Akari.Math.max(a, Akari.Math.max(b, c)))
      if t > start, Akari.Math.largest(nhi - nlo) > voxel * 16 || t - start >= 2048
      {
        runs.append(start ..< t)
        start = t
        lo = Akari.Math.min(a, Akari.Math.min(b, c))
        hi = Akari.Math.max(a, Akari.Math.max(b, c))
      }
      else
      {
        lo = nlo
        hi = nhi
      }
    }
    runs.append(start ..< count)

    var merged: [SIMD3<Int32>: Found] = [:]
    let lock = NSLock()

    Kraken.concurrently(runs.count)
    { r in
      let run = runs[r]
      var rlo = SIMD3<Float>(repeating: .infinity)
      var rhi = SIMD3<Float>(repeating: -.infinity)
      for t in run
      {
        for k in 0 ..< 3
        {
          let p = points[Int(tris[t * 3 + k])]
          rlo = Akari.Math.min(rlo, p)
          rhi = Akari.Math.max(rhi, p)
        }
      }

      let glo = SIMD3<Int32>(((rlo - reach) / voxel).rounded(.down))
      let ghi = SIMD3<Int32>(((rhi + reach) / voxel).rounded(.up))
      let size = ghi &- glo &+ 1
      let cells = Int(size.x) * Int(size.y) * Int(size.z)
      var best = [Float](repeating: .infinity, count: cells)
      var which = [Int32](repeating: -1, count: cells)
      var weights = [SIMD2<Float>](repeating: .zero, count: cells)
      let reach2 = reach * reach

      for t in run
      {
        let a = points[Int(tris[t * 3])]
        let b = points[Int(tris[t * 3 + 1])]
        let c = points[Int(tris[t * 3 + 2])]
        let tlo = Akari.Math.max(Kraken.SculptVolume.whole(((Akari.Math.min(a, Akari.Math.min(b, c)) - reach) / voxel).rounded(.down)), glo)
        let thi = Akari.Math.min(Kraken.SculptVolume.whole(((Akari.Math.max(a, Akari.Math.max(b, c)) + reach) / voxel).rounded(.up)), ghi)
        guard tlo.x <= thi.x, tlo.y <= thi.y, tlo.z <= thi.z else { continue }

        for z in tlo.z ... thi.z
        {
          for y in tlo.y ... thi.y
          {
            for x in tlo.x ... thi.x
            {
              let g = SIMD3<Int32>(x, y, z)
              let p = SIMD3<Float>(g) * voxel
              let found = closest(p,
                                  a,
                                  b,
                                  c)
              let d2 = Akari.Math.lengthSquared(p - found.point)
              guard d2 <= reach2 else { continue }

              let l = g &- glo
              let i = Int(l.x) + Int(size.x) * (Int(l.y) + Int(size.y) * Int(l.z))
              guard d2 < best[i] else { continue }
              best[i] = d2
              which[i] = Int32(t)
              weights[i] = SIMD2(found.v, found.w)
            }
          }
        }
      }

      // What the run found, sorted into the bricks it falls in.
      var runFound: [SIMD3<Int32>: Found] = [:]
      for i in 0 ..< cells where which[i] >= 0
      {
        let lz = Int32(i / (Int(size.x) * Int(size.y)))
        let ly = Int32((i / Int(size.x)) % Int(size.y))
        let lx = Int32(i % Int(size.x))
        let g = glo &+ SIMD3(lx, ly, lz)
        let p = SIMD3<Float>(g) * voxel

        let t = Int(which[i])
        let ia = Int(tris[t * 3])
        let ib = Int(tris[t * 3 + 1])
        let ic = Int(tris[t * 3 + 2])
        let v = weights[i].x
        let w = weights[i].y
        let u = 1 - v - w
        let q = points[ia] * u + points[ib] * v + points[ic] * w

        // The side a point is on follows the surface's own normal where it lands, which holds at edges and corners.
        var n = hasNormals ? normals[ia] * u + normals[ib] * v + normals[ic] * w : .zero
        if Akari.Math.lengthSquared(n) < 1e-12 { n = Akari.Math.cross(points[ib] - points[ia], points[ic] - points[ia]) }
        let distance = best[i].squareRoot()
        let sheet = rims?.distance(t,
                                   weights: SIMD3(u, v, w),
                                   away: p - q,
                                   normal: Akari.Math.normalize(n),
                                   half: voxel)
        let signed = sheet ?? (Akari.Math.dot(p - q, n) < 0 ? -distance : distance)

        let k = key(g)
        let at = local(g)
        let index = Kraken.SculptBrick.index(at.x, at.y, at.z)
        var color = base
        if hasColors
        {
          let blend = SIMD4<Float>(surface.colors[ia]) * u + SIMD4<Float>(surface.colors[ib]) * v + SIMD4<Float>(surface.colors[ic]) * w
          color = SIMD4<UInt8>(Akari.Math.clamp(blend, SIMD4(repeating: 0), SIMD4(repeating: 255)).rounded(.toNearestOrAwayFromZero))
        }

        var mask: UInt8 = 0
        if hasMask
        {
          let nearest = u >= v && u >= w ? ia : v >= w ? ib : ic
          mask = surface.mask[nearest]
        }

        runFound[k, default: Found()].set(index,
                                          distance: distance,
                                          signed: signed,
                                          color: color,
                                          mask: mask)
      }

      lock.lock()
      for (k, found) in runFound
      {
        if merged[k] == nil { merged[k] = found } else { merged[k]!.take(found) }
      }
      lock.unlock()
    }

    sides(surface, voxel: voxel, &merged)

    let band = volume.band
    var known: [SIMD3<Int32>: [Bool]] = [:]
    known.reserveCapacity(merged.count)
    for (k, found) in merged
    {
      let brick = volume.densify(k)
      var flags = [Bool](repeating: false, count: Kraken.SculptBrick.count)
      for i in 0 ..< Kraken.SculptBrick.count where found.distance[i].isFinite
      {
        brick.distance[i] = max(min(found.signed[i], band), -band)
        brick.color[i] = found.color[i]
        brick.mask[i] = found.mask[i]
        flags[i] = true
      }
      known[k] = flags
    }

    settle(volume,
           known: known,
           seeded: true)
    return volume
  }

  /// Returns which side of the surface each grid point is on, read exactly off a surface the mesher made, so thin wires
  /// come back the same.
  private static func sides(_ surface: Kraken.SculptSurface,
                            voxel: Float,
                            _ merged: inout [SIMD3<Int32>: Found])
  {
    let points = surface.points
    let tris = surface.triangles
    let count = tris.count / 3
    let hasNormals = surface.normals.count == points.count
    var crossed = Set<SIMD4<Int32>>()
    var votes: [SIMD3<Int32>: Int32] = [:]
    crossed.reserveCapacity(count / 2)
    votes.reserveCapacity(count)

    var matched = 0
    for t in 0 ..< count
    {
      let ia = Int(tris[t * 3])
      let ib = Int(tris[t * 3 + 1])
      let ic = Int(tris[t * 3 + 2])
      let ca = Kraken.SculptVolume.whole((points[ia] / voxel).rounded(.down))
      let cb = Kraken.SculptVolume.whole((points[ib] / voxel).rounded(.down))
      let cc = Kraken.SculptVolume.whole((points[ic] / voxel).rounded(.down))

      // The axis that all three cells share is the edge's axis, and across the other two axes they sit just below its
      // corner.
      var axis = -1
      for k in 0 ..< 3 where ca[k] == cb[k] && cb[k] == cc[k]
      {
        axis = k
        break
      }
      guard axis >= 0 else { continue }

      var g = ca
      var fits = true
      for k in 0 ..< 3 where k != axis
      {
        let top = max(ca[k], max(cb[k], cc[k]))
        let bottom = min(ca[k], min(cb[k], cc[k]))
        if top - bottom != 1 { fits = false }
        g[k] = top
      }
      guard fits else { continue }

      var n = hasNormals ? surface.normals[ia] + surface.normals[ib] + surface.normals[ic] : .zero
      if Akari.Math.lengthSquared(n) < 1e-12 { n = Akari.Math.cross(points[ib] - points[ia], points[ic] - points[ia]) }
      guard abs(n[axis]) > 1e-9 else { continue }

      var step = SIMD3<Int32>.zero
      step[axis] = 1
      let outward: Int32 = n[axis] > 0 ? 1 : -1
      votes[g &+ step, default: 0] += outward
      votes[g, default: 0] -= outward
      crossed.insert(SIMD4(g.x,
                           g.y,
                           g.z,
                           Int32(axis)))
      matched += 1
    }

    // A surface that didn't come from this grid only matches by chance.
    guard matched * 10 >= count * 9 else { return }

    func reached(_ g: SIMD3<Int32>) -> Bool
    {
      let l = local(g)
      return merged[key(g)]?.distance[Kraken.SculptBrick.index(l.x, l.y, l.z)].isFinite ?? false
    }

    var inside: [SIMD3<Int32>: Bool] = [:]
    inside.reserveCapacity(votes.count * 4)
    var queue: [SIMD3<Int32>] = []
    for (g, vote) in votes where vote != 0 && reached(g)
    {
      inside[g] = vote < 0
      queue.append(g)
    }

    var head = 0
    while head < queue.count
    {
      let g = queue[head]
      head += 1
      let here = inside[g]!
      for axis in 0 ..< 3
      {
        for direction: Int32 in [1, -1]
        {
          var step = SIMD3<Int32>.zero
          step[axis] = direction
          let q = g &+ step
          guard inside[q] == nil, reached(q) else { continue }

          let low = direction > 0 ? g : q
          let flips = crossed.contains(SIMD4(low.x,
                                             low.y,
                                             low.z,
                                             Int32(axis)))
          inside[q] = flips ? !here : here
          queue.append(q)
        }
      }
    }

    for (g, flag) in inside
    {
      let k = key(g)
      let l = local(g)
      let i = Kraken.SculptBrick.index(l.x, l.y, l.z)
      guard let d = merged[k]?.distance[i] else { continue }
      merged[k]!.signed[i] = flag ? -d : d
    }
  }

  /// Marks bricks that no surface reached as inside or outside by flooding from outside, and fills unreached points
  /// from their neighbors.
  static func settle(_ volume: Kraken.SculptVolume,
                     known given: [SIMD3<Int32>: [Bool]],
                     seeded: Bool = false)
  {
    let keys = Array(given.keys)
    guard var lo = keys.first, var hi = keys.first else { return }

    // Unsided points in each brick take a side from their neighbors first, with every brick handled independently so
    // they run at once.
    let side = Kraken.SculptBrick.side
    let fill = volume.band
    let around: [SIMD3<Int32>] = [
      SIMD3(1, 0, 0),
      SIMD3(-1, 0, 0),
      SIMD3(0, 1, 0),
      SIMD3(0, -1, 0),
      SIMD3(0, 0, 1),
      SIMD3(0, 0, -1),
    ]
    let owners = keys.map { volume.bricks[$0] }
    var knowns = keys.map { given[$0] }
    knowns.withUnsafeMutableBufferPointer
    { knowns in
      Kraken.concurrently(keys.count)
      { n in
        guard let brick = owners[n], var known = knowns[n] else { return }

        brick.distance.withUnsafeMutableBufferPointer
        { distance in
          known.withUnsafeMutableBufferPointer
          { known in
            for _ in 0 ..< Int(side)
            {
              var changed = false
              for z in 0 ..< side
              {
                for y in 0 ..< side
                {
                  for x in 0 ..< side
                  {
                    let i = Kraken.SculptBrick.index(x, y, z)
                    guard !known[i] else { continue }

                    for s in around
                    {
                      let q = SIMD3(x, y, z) &+ s
                      guard q.x >= 0, q.y >= 0, q.z >= 0, q.x < side, q.y < side, q.z < side else { continue }
                      let j = Kraken.SculptBrick.index(q.x, q.y, q.z)
                      guard known[j] else { continue }
                      distance[i] = distance[j] < 0 ? -fill : fill
                      known[i] = true
                      changed = true
                      break
                    }
                  }
                }
              }

              if !changed { break }
            }
          }
        }

        knowns[n] = known
      }
    }

    var start = given
    for (n, k) in keys.enumerated() where owners[n] != nil
    {
      if let known = knowns[n] { start[k] = known }
    }

    let band = volume.band
    let dense = Set(keys)
    for k in keys
    {
      lo = Akari.Math.min(lo, k)
      hi = Akari.Math.max(hi, k)
    }

    lo &-= 1
    hi &+= 1
    let steps: [SIMD3<Int32>] = [
      SIMD3(1, 0, 0),
      SIMD3(-1, 0, 0),
      SIMD3(0, 1, 0),
      SIMD3(0, -1, 0),
      SIMD3(0, 0, 1),
      SIMD3(0, 0, -1),
    ]
    func within(_ n: SIMD3<Int32>) -> Bool
    {
      n.x >= lo.x
        && n.y >= lo.y
        && n.z >= lo.z
        && n.x <= hi.x
        && n.y <= hi.y
        && n.z <= hi.z
    }

    if seeded
    {
      // Each empty brick takes the side of the nearest surface, spreading from dense bricks' faces so an open edge
      // can't turn a form inside out.
      var votes: [SIMD3<Int32>: Int] = [:]
      for k in keys
      {
        guard let brick = volume.bricks[k], let known = start[k] else { continue }
        for s in steps
        {
          let n = k &+ s
          guard within(n), !dense.contains(n) else { continue }
          var vote = 0
          for a in 0 ..< side
          {
            for b in 0 ..< side
            {
              let face: Int32 = s.x + s.y + s.z > 0 ? side - 1 : 0
              let l = s.x != 0 ? SIMD3(face, a, b) : s.y != 0 ? SIMD3(a, face, b) : SIMD3(a, b, face)
              let i = Kraken.SculptBrick.index(l.x, l.y, l.z)
              guard known[i] else { continue }
              vote += brick.distance[i] < 0 ? 1 : -1
            }
          }
          votes[n, default: 0] += vote
        }
      }

      var inner: [SIMD3<Int32>: Bool] = [:]
      var queue: [SIMD3<Int32>] = []
      for (n, vote) in votes where vote != 0
      {
        inner[n] = vote > 0
        queue.append(n)
      }

      var head = 0
      while head < queue.count
      {
        let k = queue[head]
        head += 1
        let flag = inner[k] ?? false
        for s in steps
        {
          let n = k &+ s
          guard within(n), !dense.contains(n), inner[n] == nil else { continue }
          inner[n] = flag
          queue.append(n)
        }
      }

      for (k, flag) in inner where flag
      {
        volume.inside.insert(k)
      }
    }
    else
    {
      var outside: Set<SIMD3<Int32>> = [lo]
      var queue = [lo]
      while let k = queue.popLast()
      {
        for s in steps
        {
          let n = k &+ s
          guard within(n), !dense.contains(n), !outside.contains(n) else { continue }
          outside.insert(n)
          queue.append(n)
        }
      }

      for z in lo.z ... hi.z
      {
        for y in lo.y ... hi.y
        {
          for x in lo.x ... hi.x
          {
            let k = SIMD3(x, y, z)
            if !dense.contains(k), !outside.contains(k) { volume.inside.insert(k) }
          }
        }
      }
    }

    // Anything still unknown follows the neighboring bricks, again with each brick on its own core.
    let insides = volume.inside
    let settled = start
    Kraken.concurrently(keys.count)
    { n in
      let k = keys[n]
      guard let brick = owners[n], let known = settled[k] else { return }

      brick.distance.withUnsafeMutableBufferPointer
      { distance in
        for z in 0 ..< side
        {
          for y in 0 ..< side
          {
            for x in 0 ..< side where !known[Kraken.SculptBrick.index(x, y, z)]
            {
              let g = k &* side &+ SIMD3(x, y, z)
              let nearby = steps.contains { insides.contains(key(g &+ $0 &* side)) }
              distance[Kraken.SculptBrick.index(x, y, z)] = nearby ? -band : band
            }
          }
        }
      }
    }

    volume.compact(keys)
  }
}
