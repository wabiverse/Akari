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
import CxxStdlib
import Foundation
import HdAkari
import HydraKit

extension Kraken.Posing
{
  private typealias Spline = Kraken.Spline

  /// How long a planted limb takes to go back to its own motion, in frames.
  nonisolated static let plantRelease = 4.0

  /// Sets how the curves run between the keys of some joints, or of every joint when none are given. Stepped keys hold
  /// each pose until the next one, the way a shot is blocked out, and smooth ones ease between them. The keys
  /// themselves stay where they are. Returns how many curves changed.
  @discardableResult
  nonisolated static func interpolate(_ stage: UsdStage,
                                      rig: Rig,
                                      joints: Set<Int>,
                                      as mode: Kraken.Spline.Interpolation) -> Int
  {
    let prim = stage.GetPrimAtPath(Sdf.Path(rig.animation))
    guard prim.isValid else { return 0 }

    var changed = 0
    for name in Pixar.HdAkariAvarNames(prim)
    {
      let avar = String(name)
      guard let colon = avar.lastIndex(of: ":"),
            let joint = rig.joints[String(avar[..<colon])],
            joints.isEmpty || joints.contains(joint),
            avar[avar.index(after: colon)...] != "ik"
      else { continue }

      let attribute = Pixar.HdAkariAvar(prim, name)
      guard var spline = Spline.read(attribute),
            spline.knots.contains(where: { $0.interpolation != mode })
      else { continue }

      for k in spline.knots.indices
      {
        spline.knots[k].interpolation = mode
      }
      if spline.normalized.write(attribute) { changed += 1 }
    }
    return changed
  }

  /// Keeps the end of a limb where it stands at `start` until `end`, both in shot time, whatever the rest of the body
  /// does. Ik holds its place over those frames alone when the limb isn't on ik already, and its turn is keyed only as
  /// often as it takes to keep it still. The motion before and after stays as it was.
  nonisolated static func plant(_ stage: UsdStage,
                                rig: Rig,
                                limb: Int,
                                from start: Double,
                                to end: Double)
  {
    let prim = stage.GetPrimAtPath(Sdf.Path(rig.animation))
    guard prim.isValid, end > start else { return }

    let avars = avars(of: prim)
    let stands = solve(rig,
                       avars: avars,
                       time: start).jointToSkeleton[limb]
    let place = Pose.row(stands, 3)
    let blend = rig.avar(limb, "ik")
    let onIK = min(avars.value(blend, at: start) ?? 0, avars.value(blend, at: end) ?? 0) > 0.999
    let free = end + (onIK ? 0 : plantRelease)
    let a = avars.animationTime(start)
    let b = avars.animationTime(end)
    let c = avars.animationTime(free)
    guard b > a else { return }

    for (k, channel) in [
      "goalX",
      "goalY",
      "goalZ",
    ].enumerated()
    {
      let name = rig.avar(limb, channel)
      var spline = avars.splines[name] ?? Spline()
      spline.knots.removeAll { $0.time > a - 1e-6 && $0.time < c + 1e-6 }
      var first = Spline.Knot(time: a, value: place[k])
      first.interpolation = .held
      spline.knots.append(first)
      spline.knots.append(Spline.Knot(time: c, value: place[k]))
      write(spline, prim, name)
    }

    if !onIK
    {
      var spline = avars.splines[blend] ?? Spline()
      let before = avars.value(blend, at: start - 1) ?? 0
      let after = avars.value(blend, at: free) ?? 0
      let lead = avars.animationTime(start - 1)
      spline.knots.removeAll { $0.time > lead - 1e-6 && $0.time < c + 1e-6 }
      for (time, value, mode) in [
        (lead, before, Spline.Interpolation.held),
        (a, 1, .held),
        (b, 1, .linear),
        (c, after, .held),
      ]
      {
        var knot = Spline.Knot(time: time, value: value)
        knot.interpolation = mode
        spline.knots.append(knot)
      }
      write(spline, prim, blend)
    }

    steady(prim,
           rig: rig,
           avars: avars,
           limb: limb,
           stands: stands,
           from: start,
           to: end,
           free: free)
  }

  /// Keys the turn of a limb's end so it keeps facing the way it stands. Ik leaves the end's turn to the joints above
  /// it, so a foot would roll as the hips move over it.
  private nonisolated static func steady(_ prim: UsdPrim,
                                         rig: Rig,
                                         avars: Avars,
                                         limb: Int,
                                         stands: Matrix,
                                         from start: Double,
                                         to end: Double,
                                         free: Double)
  {
    // The end follows the joints above it as they stand before its own ik.
    var loose = avars
    let blend = rig.avar(limb, "ik")
    loose.splines[blend] = nil
    loose.held[blend] = nil

    let count = max(Int((end - start).rounded()), 1)
    let frames = (0 ... count).map { start + (end - start) * Double($0) / Double(count) }
    let reading = Reading(rig, loose, at: frames)
    let parent = rig.parents[limb]
    var turns: [SIMD3<Double>] = []
    for frame in frames.indices
    {
      let above = solve(rig, reading, frame: frame).jointToSkeleton[parent]
      let turn = channels(rig,
                          joint: limb,
                          jointToParent: Pose.local(stands, in: above))
      var angles = SIMD3(turn[0], turn[1], turn[2])
      let last = turns.last ?? SIMD3(repeating: 0)
      if frame == 0
      {
        // The first frame counts turns the way the avars already do.
        for k in 0 ..< 3
        {
          let was = avars.value(rig.avar(limb, jointChannels[k]), at: start) ?? 0
          angles[k] += ((was - angles[k]) / 360).rounded() * 360
        }
      }
      else
      {
        for k in 0 ..< 3
        {
          angles[k] += ((last[k] - angles[k]) / 360).rounded() * 360
        }
      }
      turns.append(angles)
    }

    let times = avars.animationTimes(frames)
    let a = times[0]
    let c = avars.animationTime(free)
    var outer: [Spline] = []
    for k in 0 ..< 3
    {
      let name = rig.avar(limb, jointChannels[k])
      var spline = avars.splines[name] ?? Spline()
      if spline.knots.isEmpty
      {
        var before = Spline.Knot(time: a, value: avars.held[name] ?? 0)
        before.interpolation = .held
        spline.knots = [before]
      }
      // A key on each side keeps the shape of the curve outside the planted frames.
      let after = spline.value(at: c)
      if c > times[count] + 1e-6, let last = spline.knots.last, last.time > c + 1e-6 { spline = spline.breakdown(at: c) }
      spline.knots.removeAll { $0.time > a - 1e-6 && $0.time < c - 1e-6 }
      if c > times[count] + 1e-6, !spline.knots.contains(where: { abs($0.time - c) < 1e-6 })
      {
        spline.knots.append(Spline.Knot(time: c, value: after))
      }
      outer.append(spline)
    }

    // Start from the two ends and key the worst frame until none is off by more than half a degree.
    var keyed: Set<Int> = [
      0,
      count,
    ]
    var made = outer
    while true
    {
      made = (0 ..< 3).map
      { k in
        var spline = outer[k]
        spline.knots.removeAll { $0.time > a - 1e-6 && $0.time < times[count] + 1e-6 }
        for frame in keyed
        {
          var knot = Spline.Knot(time: times[frame], value: turns[frame][k])
          knot.interpolation = frame == count ? .curve : .linear
          spline.knots.append(knot)
        }
        spline.knots.sort { $0.time < $1.time }
        return spline.normalized
      }
      let shown = made.map { $0.values(at: times) }
      var worst: (frame: Int, off: Double)?
      for frame in turns.indices where !keyed.contains(frame)
      {
        let off = (0 ..< 3).map { abs(shown[$0][frame] - turns[frame][$0]) }.max() ?? 0
        if off > max(worst?.off ?? 0, 0.5) { worst = (frame, off) }
      }
      guard let worst else { break }

      keyed.insert(worst.frame)
    }

    for k in 0 ..< 3
    {
      write(made[k], prim, rig.avar(limb, jointChannels[k]))
    }
  }

  private nonisolated static func write(_ spline: Kraken.Spline,
                                        _ prim: UsdPrim,
                                        _ avar: String)
  {
    var sorted = spline
    sorted.knots.sort { $0.time < $1.time }
    sorted.normalized.write(Pixar.HdAkariAvar(prim, std.string(avar)))
  }
}
