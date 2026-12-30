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
import HdAkari
import HydraKit
import LabAvatar
import protocol SwiftCrossUI.ObservableObject
import class SwiftCrossUI.Published

extension Kraken.FootPlant
{
  typealias Retarget = Kraken.Retarget
  typealias Posing = Kraken.Posing

  /// Plants the feet of a character's clip and writes it back in place, with its moments and everything above the hips as
  /// they were. Returns how far one loop of it carries the body in meters, which is nothing for a clip that plays once.
  @discardableResult
  nonisolated static func plant(_ stage: UsdStage,
                                clip path: String,
                                of character: Kraken.Animation.Character,
                                _ options: Options) throws -> Double
  {
    guard let rig = Posing.rig(stage, character: character), let body = Retarget.Body(rig)
    else { throw Retarget.Failure(description: "\(character.name) has no body that Kraken can read") }

    let prim = stage.GetPrimAtPath(Sdf.Path(path))
    let keys = prim.isValid ? Kraken.Animation.keyTimes(prim) : []
    guard let first = keys.first, let last = keys.last, last - first >= 5
    else { throw Retarget.Failure(description: "\(path) is too short to stand on") }

    let rate = max(stage.GetTimeCodesPerSecond(), 1)
    let meter = max(UsdGeom.getMetersPerUnit(for: stage), 1e-9)
    let times = (0 ... Int((last - first).rounded())).map { first + Double($0) }
    let poses = times.map { Posing.pose(prim, rig: rig, time: $0) }
    var locals = poses.map { Kraken.FullBody.rigid(Posing.forward(rig, $0), rig.parents) }
    let placed = locals.map { body.solver.globals($0) }

    let legs: [(top: Humanoid, foot: Humanoid, toes: Humanoid)] = [
      (.leftUpperLeg, .leftFoot, .leftToes),
      (.rightUpperLeg, .rightFoot, .rightToes),
    ]
    guard let hips = body.joints[.hips], legs.allSatisfy({ body.joints[$0.top] != nil && body.joints[$0.foot] != nil })
    else { throw Retarget.Failure(description: "\(character.name) has no legs that Kraken can read") }

    func inward(_ place: SIMD3<Double>) -> SIMD3<Double>
    {
      body.inward(place) * meter
    }
    // A clip that comes back to its first pose without going anywhere plays around.
    var options = options
    if !(prim.akari.rootMotion ?? false), let start = locals.first, let end = locals.last
    {
      options.loops = options.loops || zip(start, end).allSatisfy
      {
        abs(($0.rotation * $1.rotation).sum()) > 0.9995
          && Akari.Math.length($0.translation - $1.translation) * meter < 0.01
      }
    }
    let feet = legs.map
    { leg -> Foot in
      let foot = body.joints[leg.foot] ?? 0
      let top = body.joints[leg.top] ?? 0
      let toes = body.joints[leg.toes]
      let rest = body.placed[foot]
      let ankle = inward(rest.translation)
      let size = body.leg * meter
      let ball = toes.map { inward(body.placed[$0].translation) } ?? ankle * SIMD3(1, 0.25, 1) + SIMD3(0, 0, size * 0.16)
      let back = Posing.conjugate(Posing.multiply(body.frame, rest.rotation))
      return Foot(ankle: placed.map { inward($0[foot].translation) },
                  turn: placed.map { Kraken.GameStage.normalized(Posing.multiply(body.frame, $0[foot].rotation)) },
                  top: placed.map { inward($0[top].translation) },
                  heel: Posing.rotate(back, SIMD3(0, -ankle.y, -size * 0.064)),
                  toe: Posing.rotate(back, ball - ankle),
                  sole: ball.y,
                  up: Posing.rotate(back, SIMD3(0, 1, 0)),
                  leg: size)
    }
    let made = plant(feet,
                     hips: placed.map { inward($0[hips].translation) },
                     travel: placed.map { at in body.carrier.map { inward(at[$0].translation) } ?? SIMD3() },
                     rate: rate,
                     options)

    let outward = Posing.conjugate(body.frame)
    for frame in locals.indices
    {
      let above = rig.parents[hips]
      let carrier = above < 0 ? AvatarRig.Transform.identity : placed[frame][above]
      let moved = body.outward(made.hips[frame] / meter)
      locals[frame][hips].translation += Posing.rotate(Posing.conjugate(carrier.rotation), moved)

      for (leg, foot) in zip(legs, made.feet)
      {
        let turn = Kraken.GameStage.normalized(Posing.multiply(outward, foot.turn[frame]))
        Retarget.reach(&locals[frame],
                       leg.foot,
                       of: body,
                       to: body.outward(foot.ankle[frame] / meter),
                       turned: turn)
        guard let toes = body.joints[leg.toes] else { continue }

        // The toes stay on the floor while the heel comes up off it.
        let up = body.outward(SIMD3(0, 1, 0))
        let rest = Posing.rotate(Posing.conjugate(body.placed[toes].rotation), up)
        let was = Posing.multiply(turn, locals[frame][toes].rotation)
        let flat = Posing.between(Posing.rotate(was, rest), up)
        let near = (-2 ... 2).map { foot.stands[min(max(frame + $0, 0), foot.stands.count - 1)] }
        let share = (near[0] + near[1] * 2 + near[2] * 4 + near[3] * 2 + near[4]) / 10
        let lies = Kraken.GameStage.mix(Kraken.GameStage.Joint(), Kraken.GameStage.Joint(rotation: flat), share).rotation
        locals[frame][toes].rotation = Kraken.GameStage.normalized(Posing.multiply(Posing.conjugate(turn), Posing.multiply(lies, was)))
      }
    }

    // Gaits that are blended have to put the same foot down together, so each loop is turned until its left foot stands a
    // quarter of the way through it.
    if options.loops, let turns = aligned(made.feet)
    {
      let loop = locals.count - 1
      let was = locals
      for frame in locals.indices
      {
        locals[frame] = was[(frame + turns) % loop]
      }
    }

    // The joints that physics swings are left to it.
    let driven = rig.names.indices.filter { !rig.swung.contains($0) }
    Kraken.Authoring.inDepartment(stage, for: Sdf.Path(path))
    {
      for (frame, pose) in locals.enumerated()
      {
        let numbers = driven.flatMap
        { joint -> [Double] in
          let t = pose[joint].translation
          let r = pose[joint].rotation
          let s = Kraken.GameStage.joint(poses[frame][joint]).scale
          return [
            t.x,
            t.y,
            t.z,
            r.x,
            r.y,
            r.z,
            r.w,
            s.x,
            s.y,
            s.z,
          ]
        }
        _ = Pixar.HdAkariWriteSkelPose(prim,
                                       Posing.vector(driven.map { rig.names[$0] }),
                                       Posing.doubles(numbers),
                                       times[frame])
      }
    }
    Kraken.Sequencing.remix(stage, playing: path)
    return Akari.Math.length(made.stride)
  }

  /// How many frames a loop starts too early, or nil when its feet don't take turns.
  private nonisolated static func aligned(_ feet: [Foot]) -> Int?
  {
    guard feet.count == 2, let loop = feet.first.map({ $0.stands.count - 1 }), loop > 2 else { return nil }

    // Each foot's stand points at its place around the loop, and the two of a stride point opposite ways.
    var way = SIMD2<Double>()
    for (foot, side) in zip(feet, [
      1.0,
      -1.0,
    ])
    {
      let share = foot.stands.dropLast().reduce(0, +) / Double(loop)
      guard share > 0.02, share < 0.95 else { return nil }

      var sum = SIMD2<Double>()
      for frame in 0 ..< loop
      {
        let angle = Double(frame) / Double(loop) * 2 * .pi
        sum += SIMD2(cos(angle), sin(angle)) * foot.stands[frame]
      }
      let length = (sum * sum).sum().squareRoot()
      guard length > 1e-6 else { return nil }

      way += sum / length * side
    }
    guard (way * way).sum() > 0.25 else { return nil }

    let off = atan2(way.y, way.x) / (2 * .pi) - 0.25
    let turns = Int((off * Double(loop)).rounded())
    return (turns % loop + loop) % loop
  }
}

extension Kraken
{
  /// What the foot planting panel is set to.
  @MainActor
  final class FootPlantSession: ObservableObject
  {
    /// The clip to plant, or nil for the one that is playing.
    @Published var clip: String?
    @Published var isForAll = false
    @Published var options = FootPlant.Options()
    @Published var working = false
  }
}

extension Kraken.Layout
{
  /// Plants the feet of some clips of the character at `target` as one undo step, and hands back how far each one goes in
  /// a loop.
  func plantFeet(_ clips: [(path: String, name: String)],
                 of target: String,
                 options: Kraken.FootPlant.Options,
                 then done: (@MainActor @Sendable (Result<[Double], Error>) -> Void)? = nil)
  {
    let names = clips.count == 1 ? clips[0].name : "\(clips.count) clips"
    checkpoint("Plant Feet")
    status = "Planting the feet of \(names)"
    onStage
    { [weak self] stage in
      let made = Result
      { () throws -> [Double] in
        guard let whose = Kraken.Animation.character(stage, at: target)
        else { throw Kraken.Retarget.Failure(description: "\(target) isn't part of a usd skel character") }

        return try clips.map
        {
          try Kraken.FootPlant.plant(stage,
                                     clip: $0.path,
                                     of: whose,
                                     options)
        }
      }
      DispatchQueue.main.async
      {
        guard let self else { return }

        switch made
        {
          case let .success(strides):
            let far = strides.count == 1
              && strides[0] > 0.01 ? String(format: ", one loop goes %.2f m", strides[0]) : ""
            self.status = "Planted the feet of \(names)\(far)"
          case let .failure(error): self.status = "Couldn't plant the feet, \(error)"
        }
        self.inspector.load(self.inspector.path)
        done?(made)
      }
    }
  }
}
