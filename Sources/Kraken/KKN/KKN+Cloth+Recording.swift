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

extension Kraken.Cloth
{
  /// What a garment hangs from and rests on, on one frame of a shot. It is read on the frame queue.
  private struct Setting
  {
    var carrier: Matrix?
    var bodies: [Body]
    var settings: Settings

    nonisolated init(_ stage: UsdStage,
                     time: Double,
                     carrier path: String?,
                     colliders: [String],
                     garment: String,
                     settings: Settings)
    {
      self.settings = settings
      if let prim = Kraken.SceneEdit.prim(stage, garment) { self.settings.follow(prim, at: time) }
      if let path, let prim = Kraken.SceneEdit.prim(stage, path)
      {
        var xforms = Pixar.UsdGeomXformCache(Pixar.UsdTimeCode(time))
        carrier = scaled(xforms.GetLocalToWorldTransform(prim).simd, by: meters(stage))
      }

      var reader = BodyReader(stage,
                              time: time,
                              stance: nil,
                              garment: garment)
      bodies = reader.read(colliders)
    }
  }

  /// How a garment hangs on one frame.
  struct Moment
  {
    var frame: Int
    var points: [SIMD3<Double>]
  }
}

// MARK: recording

extension Kraken.Cloth.Session
{
  private typealias Cloth = Kraken.Cloth

  /// How long the garment hangs in the wind before the first frame, in seconds.
  private static let runUp = 3.0
  /// How many times a frame the pins move, so they glide between frames.
  private static let parts = 4

  /// Lets the pins go along with a prim that moves.
  func follow(_ path: String)
  {
    carrier = path == self.path ? nil : path
  }

  /// Records from the first frame of the scene to the last.
  func recordShot() async
  {
    guard let job = layout?.posing.job, job.frameStart < job.frameEnd else { return }

    await record(over: job.frameStart ... job.frameEnd)
  }

  /// Swings the garment through a shot and writes how it hangs on every frame, as one undo step. The pins sit on what
  /// they follow the way they do at the playhead.
  func record(over frames: ClosedRange<Int>) async
  {
    guard let layout, let garment else { return }

    playing = false
    await loop?.value

    let home = await setting(at: layout.hydra.currentTimeCode)
    let rate = await onStage(layout) { max($0.GetTimeCodesPerSecond(), 1) }
    let pins = pins
    let points = surface.points

    var moments: [Cloth.Moment] = []
    var before = pins
    for frame in frames
    {
      let setting = await setting(at: Double(frame))
      let move = Self.move(from: home?.carrier, to: setting?.carrier)
      let after = pins.mapValues { Self.place($0, move) }

      if frame == frames.lowerBound
      {
        before = after
        await swing(garment,
                    from: points.map { Self.place($0, move) },
                    pins: (after, after),
                    on: setting?.bodies ?? [],
                    in: setting?.settings ?? settings,
                    seconds: Self.runUp,
                    until: Double(frame) / rate)
      }

      let hung = await swing(garment,
                             from: nil,
                             pins: (before, after),
                             on: setting?.bodies ?? [],
                             in: setting?.settings ?? settings,
                             seconds: 1 / rate,
                             until: Double(frame) / rate)
      guard self.garment === garment else { return }

      moments.append(Cloth.Moment(frame: frame, points: hung))
      before = after
      layout.status = "recording the cloth, frame \(frame) of \(frames.upperBound)"
    }

    write(moments, of: garment.start)
  }

  private func setting(at time: Double) async -> Cloth.Setting?
  {
    guard let layout, let path else { return nil }

    let carrier = carrier
    let colliders = colliders
    let settings = settings
    return await onStage(layout)
    {
      Cloth.Setting($0,
                    time: time,
                    carrier: carrier,
                    colliders: colliders,
                    garment: path,
                    settings: settings)
    }
  }

  /// What takes a place on the carrier from where it stood to where it stands.
  private static func move(from: Cloth.Matrix?,
                           to: Cloth.Matrix?) -> Cloth.Matrix?
  {
    guard let from, let to else { return nil }

    return Cloth.Pose.multiply(Cloth.Pose.gf(from).GetInverse().simd, to)
  }

  private static func place(_ point: SIMD3<Double>,
                            _ move: Cloth.Matrix?) -> SIMD3<Double>
  {
    move.map { Kraken.Rigging.place(point, $0) } ?? point
  }

  @discardableResult
  private func swing(_ garment: Cloth.Garment,
                     from points: [SIMD3<Double>]?,
                     pins: (before: [Int: SIMD3<Double>], after: [Int: SIMD3<Double>]),
                     on bodies: [Cloth.Body],
                     in settings: Cloth.Settings,
                     seconds: Double,
                     until end: Double) async -> [SIMD3<Double>]
  {
    let isZUp = layout?.stageMetrics.isZUp ?? false
    let count = max(Int((seconds * 24).rounded()), 1) * Self.parts

    return await withCheckedContinuation
    { done in
      queue.async
      {
        if let points { garment.place(points) }
        garment.rest(on: bodies)

        for part in 1 ... count
        {
          let share = Double(part) / Double(count)
          let held = pins.after.map { ($0.key, Self.between(pins.before[$0.key] ?? $0.value, $0.value, share)) }

          garment.hold(Dictionary(uniqueKeysWithValues: held))
          garment.apply(settings,
                        at: end - seconds * (1 - share),
                        isZUp: isZUp)
          garment.swing(seconds / Double(count))
        }
        done.resume(returning: garment.points)
      }
    }
  }

  private nonisolated static func between(_ a: SIMD3<Double>,
                                          _ b: SIMD3<Double>,
                                          _ share: Double) -> SIMD3<Double>
  {
    a + (b - a) * share
  }

  // MARK: writing

  private func write(_ moments: [Cloth.Moment],
                     of start: Cloth.Start)
  {
    guard let layout, let first = moments.first else { return }

    let settings = settings
    let pins = pins.keys.sorted()
    let colliders = colliders
    let carrier = carrier
    let time = layout.hydra.currentTimeCode
    clear()

    layout.checkpoint("Record Cloth")
    layout.onStage
    { stage in
      Cloth.Start.uncover(start.path,
                          on: stage,
                          at: time)
      start.keep(first.points,
                 settings: settings,
                 pins: pins,
                 colliders: colliders,
                 carrier: carrier,
                 on: stage)
      start.write(moments, on: stage)
    }

    layout.primsChanged()
    layout.refresh()
    layout.status = "recorded the cloth over \(moments.count) frames"
  }
}

extension Kraken.Cloth.Start
{
  /// Writes how the garment hangs on every frame, and what it takes to draw that.
  nonisolated func write(_ moments: [Kraken.Cloth.Moment],
                         on stage: UsdStage)
  {
    var mesh = Pixar.UsdGeomMesh(stage.GetPrimAtPath(Sdf.Path(path)))

    Kraken.Authoring.inDepartment(stage, for: Sdf.Path(path))
    {
      for moment in moments
      {
        let time = Pixar.UsdTimeCode(Double(moment.frame))
        let own = own(moment.points)
        let places = Kraken.SceneEdit.vec3fArray(own)
        _ = mesh.GetPointsAttr().Set(places, time)
        _ = mesh.GetNormalsAttr().Set(Kraken.SceneEdit.vec3fArray(normals(own)), time)

        var extent = Pixar.VtVec3fArray()
        if Pixar.UsdGeomPointBased.ComputeExtent(places, &extent) { _ = mesh.GetExtentAttr().Set(extent, time) }
      }
      _ = mesh.SetNormalsInterpolation(.vertex)
    }
  }
}
