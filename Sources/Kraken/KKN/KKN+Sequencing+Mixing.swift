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
import OpenUSDKit

/// Mixing the strips of a sequence into one motion.
extension Kraken.Sequencing
{
  /// Mixes the strips of a track and writes the motion they make, one sample for each frame it covers. Returns how many
  /// samples were written.
  @discardableResult
  nonisolated static func mix(_ stage: UsdStage,
                              _ track: Track) -> Int
  {
    guard let mixer = Mixer(stage, track) else { return 0 }

    let times = mixer.times
    let poses = times.map(mixer.pose)
    guard track.isCharacter
    else
    {
      let samples = zip(times, poses).map { (time: $0, local: Mixer.Pose.matrix($1.joints[0])) }
      return Kraken.SceneEdit.writeTransforms(stage, track.target, samples) ? times.count : 0
    }

    let swung = mixer.swing(poses,
                            at: times,
                            on: stage)
    let prim = stage.GetPrimAtPath(Sdf.Path(track.path))
    let wrote = Pixar.HdAkariWriteSkelPoses(prim,
                                            Mixer.Posing.vector(mixer.joints.map { mixer.rig.names[$0] }),
                                            Mixer.Posing.doubles(swung.flatMap { $0.joints.flatMap(Mixer.numbers) }),
                                            Mixer.Posing.vector(mixer.shapes),
                                            Mixer.Posing.doubles(swung.flatMap(\.shapes)),
                                            Mixer.Posing.doubles(times))
    return wrote ? times.count : 0
  }

  /// Mixes a character's track again when it plays the clip at `path`, once that clip has changed.
  nonisolated static func remix(_ stage: UsdStage,
                                playing path: String)
  {
    guard let character = character(stage, path),
          character.clips.contains(where: { isTrack(stage.GetPrimAtPath(Sdf.Path($0.path))) }),
          let track = track(stage, moving: character.root),
          track.strips.contains(where: { $0.source == path })
    else { return }

    Kraken.Authoring.inDepartment(stage, for: Sdf.Path(track.path)) { _ = mix(stage, track) }
  }

  /// Poses a character or an object at any moment of its track. An object is posed as a rig with one joint.
  struct Mixer
  {
    typealias Posing = Kraken.Posing
    typealias Pose = Kraken.GameStage

    /// One moment of the motion.
    struct Moment
    {
      var joints: [Pose.Joint]
      var shapes: [Double]
    }

    /// Where a clip starts, and how far one loop of it takes the character, in the space of the skeleton.
    fileprivate struct Travel
    {
      var start = SIMD3<Double>()
      var loop = SIMD3<Double>()
      var isInPlace = true
    }

    /// How far a character is moved during a crossfade, so that its speed goes evenly from one clip's to the other's.
    /// Mixing the places of a walk and of a stand would take the character forward and then back again.
    fileprivate struct Drift
    {
      var from: Int
      var to: Int
      var interval: Akari.Time.Interval

      /// The move at even steps through the crossfade. It starts and ends at none.
      var moves: [SIMD3<Double>]

      func move(at time: Double) -> SIMD3<Double>
      {
        let step = (time - interval.start) / interval.duration * Double(moves.count - 1)
        let i = min(max(Int(step), 0), moves.count - 2)
        return moves[i] + (moves[i + 1] - moves[i]) * min(max(step - Double(i), 0), 1)
      }
    }

    let rig: Posing.Rig

    /// The joints that the motion drives, in the order of the skeleton.
    let joints: [Int]

    /// The blend shapes that the motion drives.
    let shapes: [String]

    private let sequence: Akari.Time.Sequence
    private let clips: [UsdPrim]
    private let weights: [Usd.Attribute?]
    private let clipShapes: [[String: Int]]
    private var travels: [Travel] = []

    /// How far each strip is moved so that it goes on from the one before it.
    private var places: [SIMD3<Double>] = []

    private var drifts: [Drift] = []

    /// A clip that goes less far than this in meters stays in place.
    private static let stays = 0.1

    /// How long before a cut the pose before it is still held, in time codes.
    private static let cut = 1e-3

    /// This is nil when what the track moves is gone.
    init?(_ stage: UsdStage,
          _ track: Track)
    {
      guard let rig = Self.rig(stage, track) else { return nil }

      let sequence = track.sequence
      let clips = sequence.strips.map
      { strip in
        stage.GetPrimAtPath(Sdf.Path(track[strip.name]?.source ?? ""))
      }
      let prim = stage.GetPrimAtPath(Sdf.Path(track.path))

      // The roots are always driven, since moving a strip along moves them.
      // a clip can name another one that moves the joints it leaves out
      let played = clips.filter(\.isValid)
      let moving = played + played.compactMap(Kraken.GameStage.under)
      let driven = Set(moving.flatMap { Posing.strings($0, "joints") })
      let swinging = track.isCharacter ? Self.swinging(stage, rig) : []
      joints = rig.names.indices.filter
      { joint in
        driven.contains(rig.names[joint])
          || rig.parents[joint] < 0
          || swinging.contains(joint)
      }

      let named = clips.map { $0.isValid ? Posing.strings($0, "blendShapes") : [] }
      shapes = Set(named.flatMap(\.self)).sorted()
      clipShapes = named.map { names in Dictionary(zip(names, names.indices)) { first, _ in first } }

      weights = sequence.strips.map
      { strip in
        prim.attribute(named: "sequence:child:\(strip.name):weight")
      }
      self.sequence = sequence
      self.clips = clips
      self.rig = rig

      let meter = max(UsdGeom.getMetersPerUnit(for: stage), 1e-9) * Akari.Math.length(Pose.row(rig.skeletonToWorld, 0))
      travels = sequence.strips.indices.map { travel($0, meter: meter) }
      place(meter: meter,
            up: up(of: stage))
    }

    private static func rig(_ stage: UsdStage,
                            _ track: Track) -> Posing.Rig?
    {
      if track.isCharacter
      {
        return Kraken.Sequencing.character(stage, track.target).flatMap { Posing.rig(stage, character: $0) }
      }

      let prim = stage.GetPrimAtPath(Sdf.Path(track.target))
      guard prim.isValid, prim.isA(.xformable) else { return nil }

      var cache = Pixar.UsdGeomXformCache(Pixar.UsdTimeCode.Default())
      return Posing.Rig(root: track.target,
                        skeleton: track.target,
                        animation: track.path,
                        names: ["motion"],
                        parents: [-1],
                        restJointToParent: [Kraken.SceneEdit.localTransform(prim, at: nil)],
                        skeletonToWorld: cache.GetParentToWorldTransform(prim).simd,
                        skeletonToRoot: Pose.identity)
    }

    /// Returns where a clip has every joint at a time.
    private func locals(_ strip: Int,
                        at time: Double) -> [Posing.Matrix]
    {
      guard clips[strip].isValid else { return rig.restJointToParent }
      guard clips[strip].typeName.string == "SkelAnimation"
      else { return [Kraken.SceneEdit.localTransform(clips[strip], at: time)] }

      return Posing.pose(clips[strip],
                         rig: rig,
                         time: time)
    }

    /// The times to write a pose at: every frame, every moment where the motion can turn, and the last moment before a
    /// cut, so that no pose is spread over the cut.
    var times: [Double]
    {
      guard let span = sequence.span else { return [] }

      let frames = stride(from: span.start.rounded(.up),
                          through: span.end,
                          by: 1)
      let cuts = sequence.cuts.map { $0 - Self.cut }.filter { $0 > span.start }
      let all = (Array(frames) + sequence.edges + cuts).sorted()
      return all.reduce(into: [])
      { times, time in
        if times.last.map({ time - $0 > Self.cut * 0.5 }) ?? true { times.append(time) }
      }
    }

    func pose(at time: Double) -> Moment
    {
      var pose = rig.restJointToParent.map(Pose.joint)
      var values = [Double](repeating: 0, count: shapes.count)
      let layers = sequence.layers(at: time)
      { strip in
        guard let i = sequence.strips.firstIndex(where: { $0.name == strip.name }) else { return 1 }

        return weights[i]?.get(Double.self, at: Pixar.UsdTimeCode(time)) ?? 1
      }

      for layer in layers
      {
        guard let strip = layer.strip else { continue }

        switch layer.blend
        {
          case .over:
            let over = read(strip,
                            at: layer.time,
                            moved: moved(strip,
                                         loop: layer.loop,
                                         at: time))
            for j in joints
            {
              pose[j] = Pose.mix(pose[j], over[j], layer.weight)
            }
            for (i, value) in shapeValues(strip, at: layer.time).enumerated()
            {
              values[i] += (value - values[i]) * layer.weight
            }
          case .add:
            add(layer,
                strip,
                to: &pose,
                &values)
        }
      }

      return Moment(joints: joints.map { pose[$0] },
                    shapes: values)
    }

    /// Adds what a strip changes since its first pose.
    private func add(_ layer: Akari.Time.Sequence.Layer,
                     _ strip: Int,
                     to pose: inout [Pose.Joint],
                     _ values: inout [Double])
    {
      let start = sequence.strips[strip].clipStart
      let from = read(strip, at: start)
      let to = read(strip, at: layer.time)
      for j in joints
      {
        let turn = Pose.product(Posing.conjugate(from[j].rotation), to[j].rotation)
        let partly = Pose.mix(Pose.Joint(),
                              Pose.Joint(rotation: turn),
                              layer.weight).rotation

        pose[j].rotation = Pose.normalized(Pose.product(pose[j].rotation, partly))
        pose[j].translation += (to[j].translation - from[j].translation) * layer.weight
        pose[j].scale *= SIMD3(repeating: 1) + (to[j].scale / from[j].scale - 1) * layer.weight
      }

      let first = shapeValues(strip, at: start)
      for (i, value) in shapeValues(strip, at: layer.time).enumerated()
      {
        values[i] += (value - first[i]) * layer.weight
      }
    }

    /// Returns the pose of a strip's clip with the character moved along.
    private func read(_ strip: Int,
                      at time: Double,
                      moved: SIMD3<Double> = SIMD3()) -> [Pose.Joint]
    {
      var pose = locals(strip, at: time).map(Pose.joint)
      for j in rig.names.indices where rig.parents[j] < 0
      {
        pose[j].translation += moved
      }
      return pose
    }

    private func shapeValues(_ strip: Int,
                             at time: Double) -> [Double]
    {
      guard !clipShapes[strip].isEmpty, let attribute = clips[strip].attribute(named: "blendShapeWeights")
      else { return [Double](repeating: 0, count: shapes.count) }

      let numbers = Array(Pixar.HdAkariArrayNumbers(attribute, time))
      return shapes.map
      { name in
        guard let i = clipShapes[strip][name], i < numbers.count else { return 0 }

        return numbers[i]
      }
    }

    /// Returns a joint as the numbers that the skel writer takes.
    static func numbers(_ joint: Pose.Joint) -> [Double]
    {
      [
        joint.translation.x,
        joint.translation.y,
        joint.translation.z,
        joint.rotation.x,
        joint.rotation.y,
        joint.rotation.z,
        joint.rotation.w,
        joint.scale.x,
        joint.scale.y,
        joint.scale.z,
      ]
    }
  }
}

// MARK: - Going on from one strip to the next

extension Kraken.Sequencing.Mixer
{
  /// Returns where a clip has the body, in the space of the skeleton.
  private func body(_ strip: Int,
                    at time: Double) -> SIMD3<Double>
  {
    let pose = Posing.forward(rig, locals(strip, at: time))
    return Pose.row(pose[rig.body ?? 0], 3)
  }

  private func travel(_ strip: Int,
                      meter: Double) -> Travel
  {
    let time = sequence.strips[strip]
    let start = body(strip, at: time.clipStart)
    let loop = body(strip, at: time.clipEnd) - start
    return Travel(start: start,
                  loop: loop,
                  isInPlace: Akari.Math.length(loop) * meter < Self.stays)
  }

  /// Returns the world's up in the space of the skeleton.
  private func up(of stage: UsdStage) -> SIMD3<Double>
  {
    let up = UsdGeom.getUpAxis(for: stage) == .z ? SIMD3<Double>(0, 0, 1) : SIMD3<Double>(0, 1, 0)
    let axes = (0 ..< 3).map { Akari.Math.normalize(Pose.row(rig.skeletonToWorld, $0)) }
    return SIMD3(Akari.Math.dot(axes[0], up),
                 Akari.Math.dot(axes[1], up),
                 Akari.Math.dot(axes[2], up))
  }

  /// Works out where each strip starts, from where the strip before it on its track has taken the character.
  private mutating func place(meter: Double,
                              up: SIMD3<Double>)
  {
    places = []
    let strips = sequence.strips
    for i in strips.indices
    {
      let before = strips.indices.last
      { j in
        j < i
          && strips[j].track == strips[i].track
          && strips[j].blend == .over
      }
      guard strips[i].carriesMotion, strips[i].blend == .over, let before
      else
      {
        places.append(SIMD3())
        continue
      }

      let time = min(strips[i].span.start, strips[before].span.end)
      var gone = travelled(before, at: time) - travelled(i, at: strips[i].span.start)

      // Clips that were made somewhere else are brought over too.
      let apart = travels[before].start - travels[i].start
      if Akari.Math.length(apart) * meter >= Self.stays { gone += apart }

      // The height is left to the clips, so a jump that is cut short doesn't leave the character in the air.
      gone -= up * Akari.Math.dot(gone, up)
      gone += drift(from: before,
                    to: i,
                    up: up)
      places.append(places[before] + gone)
    }
  }

  /// Works out how far a crossfade moves the character along, and returns how far it has gone in the end.
  private mutating func drift(from: Int,
                              to: Int,
                              up: SIMD3<Double>) -> SIMD3<Double>
  {
    let strips = sequence.strips
    guard !travels[from].isInPlace || !travels[to].isInPlace,
          let transition = sequence.transitions.first(where: { $0.from == strips[from].name && $0.to == strips[to].name })
    else { return SIMD3() }

    let interval = transition.interval
    let steps = max(Int(interval.duration.rounded(.up)) * 4, 8)
    let start = travelled(from, at: interval.start) - travelled(to, at: interval.start)
    var sum = SIMD3<Double>()
    var last = SIMD3<Double>()
    var lastShare = 0.0
    var sums = [sum]
    for step in 1 ... steps
    {
      let t = Double(step) / Double(steps)
      let time = min(interval.start + interval.duration * t, interval.end - 1e-6)
      let share = Akari.Time.Sequence.ease(t)
      let apart = travelled(from, at: time) - travelled(to, at: time) - start
      sum += (apart + last) * 0.5 * (share - lastShare)
      last = apart
      lastShare = share
      sums.append(sum - up * Akari.Math.dot(sum, up))
    }

    let whole = sums[steps]
    drifts.append(Drift(from: from,
                        to: to,
                        interval: interval,
                        moves: sums.enumerated().map
                        { step, sum in
                          sum - whole * Akari.Time.Sequence.ease(Double(step) / Double(steps))
                        }))
    return whole
  }

  /// Returns how far a strip has gone from the start of its clip at a time.
  private func travelled(_ strip: Int,
                         at time: Double) -> SIMD3<Double>
  {
    let own = sequence.strips[strip]
    guard !travels[strip].isInPlace, let place = own.place(at: time) else { return SIMD3() }

    let within = body(strip, at: place.time) - travels[strip].start
    return within + loops(strip, place.loop)
  }

  private func loops(_ strip: Int,
                     _ loop: Int) -> SIMD3<Double>
  {
    guard sequence.strips[strip].carriesMotion, !travels[strip].isInPlace else { return SIMD3() }

    return travels[strip].loop * Double(loop)
  }

  /// Returns how far the character is moved in one loop of a strip.
  private func moved(_ strip: Int,
                     loop: Int,
                     at time: Double) -> SIMD3<Double>
  {
    let drift = drifts.first { ($0.from == strip || $0.to == strip) && $0.interval.contains(time) }
    return places[strip] + loops(strip, loop) + (drift?.move(at: time) ?? SIMD3())
  }
}
