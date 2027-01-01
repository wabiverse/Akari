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
import LatticeUSD

extension Kraken
{
  /// Posing in the style of a production animation system. Every joint carries animation variables that an animator
  /// keys as splines, and the rig turns them into the pose at any time. Transforms are named for the spaces they map
  /// between, so a joint to parent matrix takes a point in the joint's space into its parent's space, and time stays
  /// continuous until a pose is baked.
  enum Posing
  {
    typealias Pose = Kraken.GameStage
    typealias Matrix = Pose.Matrix

    /// The namespace where every avar lives on the animation prim.
    nonisolated static let prefix = "akari:avar:"
    /// A joint's rotations in degrees about its rest axes, x first, followed by its translation in its parent's space and
    /// how many times its rest size it is, which the joints below it share.
    nonisolated static let jointChannels = [
      "rx",
      "ry",
      "rz",
      "tx",
      "ty",
      "tz",
      "size",
    ]
    /// The least a joint shrinks to, since a joint of no size has no axes left to turn.
    nonisolated static let leastSize = 0.001

    /// Returns the value a joint channel has at rest.
    nonisolated static func rest(_ channel: String) -> Double
    {
      channel == "size" ? 1 : 0
    }

    /// The avars of a two joint ik limb, kept on its end joint: the blend toward ik, the goal in skeleton space, and
    /// the rotation of the knee or elbow about the line to the goal in degrees.
    nonisolated static let ikChannels = [
      "ik",
      "goalX",
      "goalY",
      "goalZ",
      "pole",
    ]
    /// The retime avar, a monotonic mapping from shot time to the time the other avars are shaped in, so a stretch of
    /// motion can play slower, faster or hold without moving a single key.
    nonisolated static let retime = "retime"
    /// Where the onion skin meshes stand, in the session layer only.
    nonisolated static let onionPath = "/__OnionSkins"
    /// The prim that a character's avars and posed animation live on, under its skel root.
    nonisolated static let animationName = "Posed"
    /// The library of saved poses under the animation prim.
    nonisolated static let libraryName = "Poses"

    /// A skeleton read once for posing.
    struct Rig: Equatable
    {
      var root: String
      var skeleton: String
      var animation: String
      var names: [String]
      var parents: [Int]
      var restJointToParent: [Matrix]
      var skeletonToWorld: Matrix
      var skeletonToRoot: Matrix
      /// The inverse of each joint's bind pose, which takes skeleton space into the joint, used for skinning onion
      /// skins.
      var skeletonToBind: [Matrix] = []
      /// The meshes that the skeleton skins, and how many points they hold in total.
      var meshes: [String] = []
      var points = 0
      /// Each joint by its avar prefix.
      var joints: [String: Int] = [:]
      /// The joints that the physics chains swing, where any key would be swung away.
      var swung: Set<Int> = []
      /// The joints that move no skinned point, and have no joint below them that does, like the sword stow or torch
      /// flame joints that a game attaches things to. Rotating one changes nothing on the character, so they aren't
      /// drawn or picked.
      var inert: Set<Int> = []
      /// The inert joints that only mark where the bone above them ends. They aren't picked while posing, but the bone
      /// draws out to them.
      var tips: Set<Int> = []
      /// The joint the body hangs from, the hips or pelvis, which a drag translates rather than rotates.
      var body: Int?
      /// The end joints of the legs and the arms, each with two joints above it, which can reach with ik.
      var legs: [Int] = []
      var arms: [Int] = []
      /// What bones do in a game, by their own names.
      var uses: [String: Rigging.Use] = [:]
      /// Whether a hard enough blow breaks it into what each bone carries.
      var breaksApart = false

      /// Returns the avar prefix of a joint, which is its path with the slashes turned into namespaces.
      nonisolated func key(_ joint: Int) -> String
      {
        names[joint].replacingOccurrences(of: "/",
                                          with: ":")
      }

      /// Returns the full avar name of one channel of a joint.
      nonisolated func avar(_ joint: Int,
                            _ channel: String) -> String
      {
        key(joint) + ":" + channel
      }

      /// Returns the last name of a joint, as an animator reads it.
      nonisolated func label(_ joint: Int) -> String
      {
        names[joint].split(separator: "/").last.map(String.init) ?? names[joint]
      }

      /// Returns the joints whose parent is `joint`.
      nonisolated func children(_ joint: Int) -> [Int]
      {
        parents.indices.filter { parents[$0] == joint }
      }
    }

    /// A rig's pose at one time.
    struct Solved: Equatable
    {
      var time: Double
      var jointToParent: [Matrix]
      var jointToSkeleton: [Matrix]
      /// The goal of every ik limb in skeleton space, by its end joint.
      var goals: [Int: SIMD3<Double>]
      /// How far each ik limb's knee or elbow is turned about the line to its goal, in radians, by its end joint.
      var poles: [Int: Double]
      /// How much of each ik limb's pose its goal gives, from just above 0 to 1, by its end joint.
      var blends: [Int: Double]
      /// The matrices the joints of the ik limbs have in their parents' space before ik, as their own avars turn them.
      var loose: [Int: Matrix]
    }

    /// Every avar of a rig, either a spline an animator shaped or a value held constant.
    struct Avars
    {
      var splines: [String: Spline] = [:]
      var held: [String: Double] = [:]
      /// Values that stand in for the avars, for a pose from the library or a drag that isn't keyed yet.
      var overrides: [String: Double] = [:]

      /// Returns the value of an avar at a shot time, read through the retime unless it is the retime itself.
      nonisolated func value(_ name: String,
                             at shotTime: Double) -> Double?
      {
        if let value = overrides[name] { return value }
        if let spline = splines[name], !spline.knots.isEmpty
        {
          return spline.value(at: name == Kraken.Posing.retime ? shotTime : animationTime(shotTime))
        }

        return held[name]
      }

      /// Returns the time the avars are shaped in at a shot time, which is the shot time itself when nothing is
      /// retimed.
      nonisolated func animationTime(_ shotTime: Double) -> Double
      {
        guard let spline = splines[Kraken.Posing.retime], !spline.knots.isEmpty else { return shotTime }

        return spline.value(at: shotTime)
      }

      nonisolated func names() -> Set<String>
      {
        Set(splines.keys).union(held.keys).union(overrides.keys)
      }

      /// Returns whether a joint's limb has ik.
      nonisolated func hasIK(_ rig: Rig,
                             _ joint: Int) -> Bool
      {
        let name = rig.avar(joint, "ik")
        return splines[name] != nil
          || held[name] != nil
          || overrides[name] != nil
      }

      /// Returns every animation time that the given shot times show.
      nonisolated func animationTimes(_ shotTimes: [Double]) -> [Double]
      {
        guard let spline = splines[Kraken.Posing.retime], !spline.knots.isEmpty else { return shotTimes }

        return spline.values(at: shotTimes)
      }
    }

    /// A rig's avars read at a set of times at once, kept by joint so that a pose only looks at the joints that move.
    /// Posing solves hundreds of frames for each step of a drag, so every spline is built once for all of them.
    struct Reading
    {
      let times: [Double]
      /// The joint channels of each joint that has any, with the values over the times, or none where the rest value
      /// stands.
      private(set) var joints: [Int: [[Double]?]] = [:]
      /// The ik channels of each limb, by its end joint.
      private(set) var limbs: [Int: [[Double]?]] = [:]

      /// Reads the avars of every joint, or of `only` some of them.
      nonisolated init(_ rig: Rig,
                       _ avars: Avars,
                       at times: [Double],
                       only: Set<Int>? = nil)
      {
        self.times = times
        let warped = avars.animationTimes(times)
        for name in avars.names()
        {
          guard let colon = name.lastIndex(of: ":"),
                let joint = rig.joints[String(name[..<colon])],
                only?.contains(joint) ?? true
          else { continue }

          let channel = String(name[name.index(after: colon)...])
          let turn = Kraken.Posing.jointChannels.firstIndex(of: channel)
          let limb = Kraken.Posing.ikChannels.firstIndex(of: channel)
          guard turn != nil || limb != nil else { continue }

          let values: [Double]
          if let value = avars.overrides[name]
          {
            values = [Double](repeating: value, count: times.count)
          }
          else if let spline = avars.splines[name], !spline.knots.isEmpty
          {
            values = spline.values(at: warped)
          }
          else if let value = avars.held[name]
          {
            values = [Double](repeating: value, count: times.count)
          }
          else { continue }

          if let turn
          {
            joints[joint, default: [[Double]?](repeating: nil,
                                               count: Kraken.Posing.jointChannels.count)][turn] = values
          }
          else if let limb
          {
            limbs[joint, default: [[Double]?](repeating: nil,
                                              count: Kraken.Posing.ikChannels.count)][limb] = values
          }
        }

        // A limb without a blend toward ik isn't an ik limb.
        limbs = limbs.filter { $0.value[0] != nil }
      }
    }

    // MARK: rig

    /// Reads the rig of a character's skeleton, or returns nil when it has no joints.
    nonisolated static func rig(_ stage: UsdStage,
                                character: Animation.Character) -> Rig?
    {
      let skeleton = stage.GetPrimAtPath(Sdf.Path(character.skeleton))
      let root = stage.GetPrimAtPath(Sdf.Path(character.root))
      guard skeleton.isValid, root.isValid else { return nil }

      let names = strings(skeleton, "joints")
      guard !names.isEmpty else { return nil }

      var index: [String: Int] = [:]
      for (i, name) in names.enumerated()
      {
        index[name] = i
      }
      let parents = names.map
      { name -> Int in
        guard let slash = name.lastIndex(of: "/") else { return -1 }

        return index[String(name[..<slash])] ?? -1
      }

      // The rest pose, or the bind pose taken into each parent's space when the skeleton has no rest pose.
      let rests = matrices(skeleton, "restTransforms")
      let binds = matrices(skeleton, "bindTransforms")
      let restJointToParent = names.indices.map
      { i -> Matrix in
        if rests.count == names.count { return rests[i] }
        guard binds.count == names.count else { return Pose.matrix(Pose.Joint()) }

        let p = parents[i]
        return p < 0 ? binds[i] : Pose.local(binds[i], in: binds[p])
      }

      var cache = Pixar.UsdGeomXformCache(Pixar.UsdTimeCode.Default())
      let skeletonToWorld = cache.GetLocalToWorldTransform(skeleton).simd
      let rootToWorld = cache.GetLocalToWorldTransform(root).simd
      var rig = Rig(root: character.root,
                    skeleton: character.skeleton,
                    animation: character.root + "/" + animationName,
                    names: names,
                    parents: parents,
                    restJointToParent: restJointToParent,
                    skeletonToWorld: skeletonToWorld,
                    skeletonToRoot: Pose.local(skeletonToWorld, in: rootToWorld))

      // A skeleton with no bind pose skins from its rest pose.
      let bindJointToSkeleton = binds.count == names.count ? binds : forward(rig, restJointToParent)
      rig.skeletonToBind = bindJointToSkeleton.map { Pose.gf($0).GetInverse().simd }
      rig.meshes = Pose.skinned(under: root,
                                skeleton: character.skeleton,
                                stage: stage)
      rig.points = rig.meshes.reduce(0) { $0 + Int(Pixar.HdAkariPointCount(stage.GetPrimAtPath(Sdf.Path($1)))) }
      rig.uses = Rigging.uses(skeleton, names: names)
      rig.breaksApart = Rigging.breaksApart(skeleton)
      rig.inert = inert(stage, rig: rig)
      rig.tips = rig.inert.filter
      { joint in
        let parent = parents[joint]
        return parent >= 0
          && !rig.inert.contains(parent)
          && !parents.contains(joint)
          && parents.count(where: { $0 == parent }) == 1
      }
      for i in names.indices
      {
        rig.joints[rig.key(i)] = i
      }

      // Every joint of a cape, skirt or braid chain, from its roots down.
      if let chains = Pose.chains(skeleton,
                                  names: names,
                                  parents: parents)
      {
        var swung = Set(chains.roots + chains.strands.map(\.joint))
        for i in names.indices
        {
          var p = parents[i]
          while p >= 0, !swung.contains(i)
          {
            if swung.contains(p) { swung.insert(i) }
            p = parents[p]
          }
        }
        rig.swung = swung
      }

      limbs(&rig)
      return rig
    }

    /// Returns the joints of a rig that move no point of its meshes, either by their own weight or by any joint's
    /// weight below them.
    nonisolated static func inert(_ stage: UsdStage,
                                  rig: Rig) -> Set<Int>
    {
      guard !rig.meshes.isEmpty else { return [] }

      var index: [String: Int] = [:]
      for (i, name) in rig.names.enumerated()
      {
        index[name] = i
      }
      var moves = [Bool](repeating: false, count: rig.names.count)
      for path in rig.meshes
      {
        let mesh = stage.GetPrimAtPath(Sdf.Path(path))
        guard let indices = mesh.attribute(named: "primvars:skel:jointIndices"),
              let weights = mesh.attribute(named: "primvars:skel:jointWeights")
        else { continue }

        // A mesh may name its own joint order, which is mapped here onto the skeleton's order.
        let own = mesh.attribute(named: "skel:joints").map { Pixar.HdAkariArrayStrings($0).map { String($0) } } ?? []
        let map = own.isEmpty ? Array(rig.names.indices) : own.map { index[$0] ?? -1 }
        let joint = Array(Pixar.HdAkariArrayNumbers(indices, .nan))
        let weight = Array(Pixar.HdAkariArrayNumbers(weights, .nan))
        for k in 0 ..< min(joint.count, weight.count) where weight[k] > 1e-4
        {
          let local = Int(joint[k])
          guard local >= 0, local < map.count, map[local] >= 0 else { continue }

          moves[map[local]] = true
        }
      }
      // A joint moves something when it or any joint below it does. Children come after their parents.
      for i in rig.parents.indices.reversed() where moves[i]
      {
        let p = rig.parents[i]
        if p >= 0 { moves[p] = true }
      }
      // A skeleton read with no weights at all hides nothing.
      guard moves.contains(true) else { return [] }

      return Set(moves.indices.filter { !moves[$0] })
    }

    /// Finds the body and the ends of the legs and arms by name: the feet and hands with a knee or elbow and a hip or
    /// shoulder above them. If no joint is named as the body, it uses the joint the legs branch from.
    nonisolated static func limbs(_ rig: inout Rig)
    {
      func named(_ i: Int,
                 _ words: [String]) -> Bool
      {
        let label = rig.label(i).lowercased()
        return words.contains { label.contains($0) }
      }

      func reaches(_ i: Int) -> Bool
      {
        let p = rig.parents[i]
        return p >= 0
          && rig.parents[p] >= 0
          && !rig.swung.contains(i)
      }

      rig.arms = rig.names.indices.filter
      {
        reaches($0)
          && named($0, [
            "hand",
            "wrist",
          ])
          && !named($0, [
            "finger",
            "thumb",
            "index",
            "middle",
            "ring",
            "pinky",
          ])
      }

      /// Returns whether a joint hangs below a hand, like the foot of a cane, which is no part of a leg.
      func isHeld(_ i: Int) -> Bool
      {
        var p = rig.parents[i]
        while p >= 0
        {
          if rig.arms.contains(p) { return true }
          p = rig.parents[p]
        }
        return false
      }

      rig.legs = rig.names.indices.filter
      {
        reaches($0)
          && !isHeld($0)
          && named($0, [
            "foot",
            "ankle",
          ])
          && !named($0, [
            "toe",
            "ball",
          ])
      }

      if let hips = rig.names.indices.first(where: {
        named($0, [
          "hips",
          "pelvis",
          "cog",
        ]) && !rig.swung.contains($0)
      })
      {
        rig.body = hips
        return
      }

      /// Returns the last joint above every leg.
      func above(_ i: Int) -> [Int]
      {
        var line: [Int] = []
        var p = rig.parents[i]
        while p >= 0
        {
          line.append(p)
          p = rig.parents[p]
        }
        return line
      }
      guard let first = rig.legs.first else { return }

      let shared = rig.legs.dropFirst().reduce(Set(above(first))) { $0.intersection(above($1)) }
      rig.body = above(first).first { shared.contains($0) && rig.parents[$0] >= 0 } ?? above(first).first { shared.contains($0) }
    }

    /// Makes the animation prim that the avars live on and points the skeleton at it, written to the current edit
    /// target, so the character poses from its avars. A clip that the animation tab previews in the session would hide
    /// it, so that preview is removed.
    nonisolated static func prepare(_ stage: UsdStage,
                                    rig: Rig)
    {
      let path = Sdf.Path(rig.animation)
      if !stage.GetPrimAtPath(path).isValid
      {
        let prim = stage.DefinePrim(path, Tf.Token("SkelAnimation"))
        let rest = rig.restJointToParent.flatMap(numbers)
        _ = Pixar.HdAkariWriteSkelPose(prim,
                                       vector(rig.names),
                                       doubles(rest),
                                       .nan)
      }

      var skeleton = stage.GetPrimAtPath(Sdf.Path(rig.skeleton))
      guard skeleton.isValid else { return }

      var relationship = skeleton.GetRelationship(Animation.animationSource)
      if !relationship.IsValid() { relationship = Animation.bindMotion(skeleton) }
      relationship.targets = [path]

      Kraken.Authoring.inSession(stage)
      {
        skeleton = stage.GetPrimAtPath(Sdf.Path(rig.skeleton))
        if skeleton.isValid { _ = skeleton.RemoveProperty(Animation.animationSource) }
      }
    }

    /// Returns whether a character already poses from avars.
    nonisolated static func isPosed(_ stage: UsdStage,
                                    character: Animation.Character) -> Bool
    {
      character.bound == character.root + "/" + animationName
        && stage.GetPrimAtPath(Sdf.Path(character.root + "/" + animationName)).isValid
    }

    // MARK: avars

    /// Reads every avar on the rig's animation prim.
    nonisolated static func avars(_ stage: UsdStage,
                                  rig: Rig) -> Avars
    {
      let prim = stage.GetPrimAtPath(Sdf.Path(rig.animation))
      guard prim.isValid else { return Avars() }

      return avars(of: prim)
    }

    /// Returns the avars a prim holds, either the animation prim or a pose in the library.
    nonisolated static func avars(of prim: UsdPrim) -> Avars
    {
      var out = Avars()
      for name in Pixar.HdAkariAvarNames(prim)
      {
        let avar = String(name)
        let attribute = Pixar.HdAkariAvar(prim, name)
        if let spline = Spline.read(attribute), !spline.knots.isEmpty
        {
          out.splines[avar] = spline
        }
        else if let value = held(attribute)
        {
          out.held[avar] = value
        }
      }
      return out
    }

    /// The keys nearest a time on either side of it, over every joint of the rig, in the time the avars are shaped in.
    struct Neighbors
    {
      var before: Spline.Knot?
      var after: Spline.Knot?
    }

    /// Finds the poses keyed just before and just after a shot time.
    nonisolated static func neighbors(_ stage: UsdStage,
                                      rig: Rig,
                                      time shotTime: Double) -> Neighbors
    {
      let avars = avars(stage, rig: rig)
      let time = avars.animationTime(shotTime)
      var found = Neighbors()
      for (name, spline) in avars.splines
      {
        guard let colon = name.lastIndex(of: ":"),
              rig.joints[String(name[..<colon])] != nil,
              jointChannels.contains(String(name[name.index(after: colon)...]))
        else { continue }

        if let knot = spline.knots.last(where: { $0.time < time - 1e-6 }), knot.time > found.before?.time ?? -.infinity
        {
          found.before = knot
        }
        if let knot = spline.knots.first(where: { $0.time > time + 1e-6 }), knot.time < found.after?.time ?? .infinity
        {
          found.after = knot
        }
      }
      return found
    }

    /// Keys an avar at `time`, replacing any knot already there, and the new knot eases on its own. An avar's first key
    /// would hold over the whole shot, so with the `neighbors` given it is also keyed as it was at the poses on either
    /// side, and only the motion between them changes. The keys up to `easeOver` frames away are
    /// moved with it, less the farther they are, so a pose changed in a clip that is keyed on every frame doesn't jump.
    nonisolated static func key(_ stage: UsdStage,
                                rig: Rig,
                                avar: String,
                                value: Double,
                                time shotTime: Double,
                                between neighbors: Neighbors? = nil,
                                easeOver: Double = 0)
    {
      let prim = stage.GetPrimAtPath(Sdf.Path(rig.animation))
      guard prim.isValid else { return }

      // Keys land where the animator sees them, with the shot time mapped back through the retime.
      let time = avar == retime ? shotTime : animationTime(prim, shotTime)
      let attribute = Pixar.HdAkariAvar(prim, std.string(avar))
      var spline = Spline.read(attribute) ?? Spline()
      let start = stage.GetStartTimeCode()
      let channel = jointChannels.first { avar.hasSuffix(":" + $0) }
      if spline.knots.isEmpty,
         let neighbors,
         neighbors.before != nil || neighbors.after != nil,
         let still = held(attribute) ?? channel.map(rest)
      {
        if abs(still - value) > 1e-9
        {
          for near in [neighbors.before, neighbors.after].compactMap(\.self)
          {
            var knot = Spline.Knot(time: near.time, value: still)
            if near.interpolation != .block { knot.interpolation = near.interpolation }
            spline.knots.append(knot)
          }
        }
      }
      else if spline.knots.isEmpty, let still = held(attribute), abs(still - value) > 1e-9, time > start + 1e-9
      {
        // A held value becomes the curve's first knot, on the shot's first frame, so keying a new time keeps what was
        // there.
        spline.knots.append(Spline.Knot(time: start, value: still))
      }

      if easeOver > 0, avar != retime, spline.knots.count > 1
      {
        let moved = value - spline.value(at: time)
        for i in spline.knots.indices
        {
          let far = abs(spline.knots[i].time - time) / easeOver
          guard far > 1e-9, far < 1 else { continue }

          let share = 1 - far * far * (3 - 2 * far)
          spline.knots[i].value += moved * share
          if let before = spline.knots[i].preValue { spline.knots[i].preValue = before + moved * share }
        }
      }

      if let i = spline.knots.firstIndex(where: { abs($0.time - time) < 1e-6 })
      {
        spline.knots[i].value = value
        spline.knots[i].preValue = nil
      }
      else
      {
        // A new key runs on the way the key before it does, so a pose added to a stepped shot is stepped too.
        let before = spline.knots.last { $0.time < time } ?? spline.knots.first
        var knot = Spline.Knot(time: time, value: value)
        if let mode = before?.interpolation, mode != .block { knot.interpolation = mode }
        spline.knots.append(knot)
      }
      spline.knots.sort { $0.time < $1.time }
      spline.normalized.write(attribute)
    }

    /// Keys many poses at once, each at its own time, which writes every avar's curve a single time however many poses
    /// there are. An avar that rests all the way through and was never keyed gets no curve.
    nonisolated static func key(_ stage: UsdStage,
                                rig: Rig,
                                poses: [(time: Double, joints: [Int: [String: Double]])])
    {
      let prim = stage.GetPrimAtPath(Sdf.Path(rig.animation))
      guard prim.isValid else { return }

      var curves: [String: [(time: Double, value: Double)]] = [:]
      var resting: Set<String> = []
      for pose in poses
      {
        let time = animationTime(prim, pose.time)
        for (joint, channels) in pose.joints
        {
          for (channel, value) in channels
          {
            let name = rig.avar(joint, channel)
            if curves[name] == nil { resting.insert(name) }
            if abs(value - rest(channel)) > 1e-9 { resting.remove(name) }
            curves[name, default: []].append((time, value))
          }
        }
      }

      for (name, keys) in curves
      {
        let attribute = Pixar.HdAkariAvar(prim, std.string(name))
        var spline = Spline.read(attribute) ?? Spline()
        if resting.contains(name), spline.knots.isEmpty, held(attribute) == nil { continue }

        let times = Set(keys.map { ($0.time * 1e4).rounded() })
        spline.knots.removeAll { times.contains(($0.time * 1e4).rounded()) }
        spline.knots += keys.map { Spline.Knot(time: $0.time, value: $0.value) }
        spline.normalized.write(attribute)
      }
    }

    /// Removes every key of the avars at `time`.
    nonisolated static func unkey(_ stage: UsdStage,
                                  rig: Rig,
                                  avars names: [String],
                                  time shotTime: Double)
    {
      let prim = stage.GetPrimAtPath(Sdf.Path(rig.animation))
      guard prim.isValid else { return }

      let warped = animationTime(prim, shotTime)
      for name in names
      {
        let attribute = Pixar.HdAkariAvar(prim, std.string(name))
        guard var spline = Spline.read(attribute) else { continue }

        let time = name == retime ? shotTime : warped
        spline.knots.removeAll { abs($0.time - time) < 1e-6 }
        spline.normalized.write(attribute)
      }
    }

    /// Sets an avar for the whole shot when it holds one key or none, so a switch like ik reads the same on every
    /// frame. An avar already keyed over time is keyed at `time` instead, since flattening it would lose the animator's
    /// keys.
    nonisolated static func hold(_ stage: UsdStage,
                                 rig: Rig,
                                 avar: String,
                                 value: Double,
                                 time shotTime: Double)
    {
      let prim = stage.GetPrimAtPath(Sdf.Path(rig.animation))
      guard prim.isValid else { return }

      let attribute = Pixar.HdAkariAvar(prim, std.string(avar))
      var spline = Spline.read(attribute) ?? Spline()
      if spline.knots.count > 1
      {
        key(stage,
            rig: rig,
            avar: avar,
            value: value,
            time: shotTime)
        return
      }

      if spline.knots.isEmpty
      {
        _ = attribute.Set(value, Pixar.UsdTimeCode.Default())
        return
      }

      spline.knots[0].value = value
      spline.knots[0].preValue = nil
      spline.normalized.write(attribute)
    }

    /// Returns whether an avar changes over time, meaning it is a spline with more than one key.
    nonisolated static func animated(_ avars: Avars,
                                     _ name: String) -> Bool
    {
      (avars.splines[name]?.knots.count ?? 0) > 1
    }

    /// Returns the values of the keyed avars at the poses keyed just before and just after a shot time, on the given
    /// joints, or on every joint when none are given. Both poses use the nearest key times across all of those avars
    /// together, so every bone leans between the same two poses. The blend toward ik stays as the animator set it.
    nonisolated static func ends(_ rig: Rig,
                                 avars: Avars,
                                 joints: Set<Int>,
                                 time shotTime: Double) -> [String: Between]
    {
      let time = avars.animationTime(shotTime)
      var splines: [String: Spline] = [:]
      for (name, spline) in avars.splines where !spline.knots.isEmpty
      {
        guard let colon = name.lastIndex(of: ":"),
              let joint = rig.joints[String(name[..<colon])],
              joints.isEmpty || joints.contains(joint),
              name[name.index(after: colon)...] != "ik"
        else { continue }

        splines[name] = spline
      }

      let times = splines.values.flatMap { $0.knots.map(\.time) }
      guard let before = times.filter({ $0 < time - 1e-6 }).max(),
            let after = times.filter({ $0 > time + 1e-6 }).min() else { return [:] }

      return splines.mapValues
      {
        Between(before: $0.value(at: before),
                after: $0.value(at: after))
      }
    }

    /// An avar at the pose keyed before the playhead and at the pose keyed after it.
    struct Between
    {
      var before: Double
      var after: Double

      /// Returns the value leaning `amount` of the way from the pose before to the pose after.
      nonisolated func value(_ amount: Double) -> Double
      {
        before + (after - before) * amount
      }
    }

    /// The ik avars of the limbs that the animator switched off ik, kept beside the avars so that setting up the rig
    /// leaves them off. An older setup held a leg off ik the same way, and only this list tells the two cases apart.
    nonisolated static let ikOff = "akari:posing:ikOff"

    /// Returns the ik avars that the animator switched off.
    nonisolated static func switchedOff(_ stage: UsdStage,
                                        rig: Rig) -> Set<String>
    {
      let prim = stage.GetPrimAtPath(Sdf.Path(rig.animation))
      guard prim.isValid, let attribute = prim.attribute(named: ikOff) else { return [] }

      return Set(Pixar.HdAkariArrayStrings(attribute).map { String($0) })
    }

    /// Sets a limb's blend toward ik, by its ik avar, as the animator chose it, as a hold, and records whether they
    /// chose to switch it off.
    nonisolated static func holdIK(_ stage: UsdStage,
                                   rig: Rig,
                                   avar: String,
                                   value: Double,
                                   time: Double)
    {
      hold(stage,
           rig: rig,
           avar: avar,
           value: value,
           time: time)
      let prim = stage.GetPrimAtPath(Sdf.Path(rig.animation))
      guard prim.isValid else { return }

      let was = switchedOff(stage, rig: rig)
      var off = was
      if value <= 0 { off.insert(avar) } else { off.remove(avar) }
      guard off != was,
            let attribute = prim.attribute(named: ikOff)
            ?? prim.createAttribute(name: Tf.Token(ikOff),
                                    typeName: Sdf.getValueType(for: .tokenArray),
                                    custom: true,
                                    variability: .uniform) else { return }

      let tokens = off.sorted().map { Tf.Token($0) }
      let array: Pixar.VtTokenArray = tokens.withUnsafeBufferPointer { Overlay.vtArray($0.baseAddress, $0.count) }
      _ = attribute.Set(array, Pixar.UsdTimeCode.Default())
    }

    /// Sets up the limbs of a rig for posing. Every leg stands on an ik goal, so dragging the body bends the knees and
    /// the feet stay planted. A leg that nothing animates holds its goal where the foot stands at `time`, and a leg
    /// that moves by its own keys, as in a clip opened for shaping, has its goal keyed where the foot stands at each of
    /// those keys, so the clip plays as it did and the feet still hold when the hips are dragged. Arms get their ik
    /// avars with ik off, so nothing they do changes.
    nonisolated static func setUp(_ stage: UsdStage,
                                  rig: Rig,
                                  time: Double) -> (planted: Int, ready: Int)
    {
      let avars = avars(stage, rig: rig)
      let solved = solve(rig,
                         avars: avars,
                         time: time)
      var planted = 0
      var ready = 0
      // A leg with its ik held off, not because something animates it and not by the animator's choice, was set up by
      // the version that left a moving leg off ik, and that is what kept the feet from staying planted once a clip had
      // been shaped. Such a leg is set up again, and a leg the animator switched off stays off.
      let chosen = switchedOff(stage, rig: rig)
      func offLeg(_ end: Int) -> Bool
      {
        let ik = rig.avar(end, "ik")
        return rig.legs.contains(end)
          && !chosen.contains(ik)
          && !animated(avars, ik)
          && (avars.value(ik, at: time) ?? 0) <= 0
      }
      for end in rig.legs + rig.arms where !avars.hasIK(rig, end) || offLeg(end)
      {
        let mid = rig.parents[end]
        let top = rig.parents[mid]
        let moves = [
          top,
          mid,
          end,
        ].contains
        { joint in
          jointChannels.contains { animated(avars, rig.avar(joint, $0)) }
        }
        let on = rig.legs.contains(end)
        if on, moves
        {
          let times = Set([
            top,
            mid,
            end,
          ].flatMap
          { joint in
            jointChannels.flatMap { avars.splines[rig.avar(joint, $0)]?.knots.map(\.time) ?? [] }
          } + [0]).sorted()
          // The goal is keyed at the start too, so a goal held by an earlier setup doesn't become a stale first knot.
          // Every frame is solved from one reading and each channel is written whole, which keeps a long clip quick.
          let reading = Reading(rig, avars, at: times)
          let tips = times.indices.map { Pose.row(solve(rig, reading, frame: $0).jointToSkeleton[end], 3) }

          let animation = stage.GetPrimAtPath(Sdf.Path(rig.animation))
          for (channel, axis) in [
            ("goalX", 0),
            ("goalY", 1),
            ("goalZ", 2),
          ]
          {
            let samples = zip(times, tips).map { (time: $0, value: $1[axis]) }
            Spline.from(samples: samples).write(Pixar.HdAkariAvar(animation, std.string(rig.avar(end, channel))))
          }

          hold(stage,
               rig: rig,
               avar: rig.avar(end, "ik"),
               value: 1,
               time: time)
          planted += 1
          continue
        }
        let tip = Pose.row(solved.jointToSkeleton[end], 3)
        for (channel, value) in [
          ("ik", on ? 1.0 : 0.0),
          ("goalX", tip.x),
          ("goalY", tip.y),
          ("goalZ", tip.z),
          ("pole", 0.0),
        ]
        {
          hold(stage,
               rig: rig,
               avar: rig.avar(end, channel),
               value: value,
               time: time)
        }
        if on { planted += 1 } else { ready += 1 }
      }
      return (planted, ready)
    }

    // MARK: retiming

    /// Returns the animation time at a shot time on an animation prim, read from its retime alone.
    nonisolated static func animationTime(_ prim: UsdPrim,
                                          _ shotTime: Double) -> Double
    {
      guard let attribute = prim.attribute(named: Tf.Token(prefix + retime)),
            let spline = Spline.read(attribute),
            !spline.knots.isEmpty
      else { return shotTime }

      return spline.value(at: shotTime)
    }

    /// Pins the animation time at a shot time, clamped between its neighbors so time never runs backward. Time runs
    /// straight between pins and at normal speed before the first pin and after the last.
    nonisolated static func pin(_ stage: UsdStage,
                                rig: Rig,
                                shotTime: Double,
                                animationTime: Double)
    {
      let prim = stage.GetPrimAtPath(Sdf.Path(rig.animation))
      guard prim.isValid else { return }

      let attribute = Pixar.HdAkariAvar(prim, std.string(retime))
      var spline = Spline.read(attribute) ?? Spline()
      spline.knots.removeAll { abs($0.time - shotTime) < 1e-6 }

      let before = spline.knots.filter { $0.time < shotTime }.map(\.value).max() ?? -.infinity
      let after = spline.knots.filter { $0.time > shotTime }.map(\.value).min() ?? .infinity
      var knot = Spline.Knot(time: shotTime,
                             value: min(max(animationTime, before), after))
      knot.interpolation = .linear
      spline.knots.append(knot)
      spline.knots.sort { $0.time < $1.time }
      if spline.knots.count == 1 { runsOn(&spline) }
      _ = spline.write(attribute)
    }

    /// Plays the stretch from a shot time to the next pin at `speed`, where zero holds, and moves the later pins along
    /// so the rest keeps its own speed. Past the last pin, it plays at that speed from there on.
    nonisolated static func pace(_ stage: UsdStage,
                                 rig: Rig,
                                 shotTime: Double,
                                 speed: Double)
    {
      let prim = stage.GetPrimAtPath(Sdf.Path(rig.animation))
      guard prim.isValid else { return }

      pin(stage,
          rig: rig,
          shotTime: shotTime,
          animationTime: animationTime(prim, shotTime))
      let attribute = Pixar.HdAkariAvar(prim, std.string(retime))
      guard var spline = Spline.read(attribute),
            let k = spline.knots.firstIndex(where: { abs($0.time - shotTime) < 1e-6 })
      else { return }

      let speed = max(speed, 0)
      spline.knots[k].interpolation = .linear
      if k + 1 < spline.knots.count
      {
        let target = spline.knots[k].value + speed * (spline.knots[k + 1].time - shotTime)
        let shift = target - spline.knots[k + 1].value
        for j in (k + 1) ..< spline.knots.count
        {
          spline.knots[j].value += shift
        }
      }
      else
      {
        spline.postExtrapolation = .sloped
        spline.postSlope = speed
      }
      _ = spline.write(attribute)
    }

    /// A retime runs at normal speed before its first pin and after its last pin until told otherwise.
    private nonisolated static func runsOn(_ spline: inout Spline)
    {
      spline.preExtrapolation = .sloped
      spline.preSlope = 1
      spline.postExtrapolation = .sloped
      spline.postSlope = 1
    }

    /// Returns the first shot time at which a retime reaches an animation time.
    nonisolated static func shotTime(_ retime: Spline?,
                                     _ animationTime: Double) -> Double
    {
      guard let retime, let first = retime.knots.first, let last = retime.knots.last else { return animationTime }

      // Time never runs backward through a retime, so a bisection search finds it.
      var lo = first.time - max(first.value - animationTime, 0) / max(retime.preSlope, 1e-3) - 1
      var hi = last.time + max(animationTime - last.value, 0) / max(retime.postSlope, 1e-3) + 1
      for _ in 0 ..< 60
      {
        let mid = (lo + hi) / 2
        if retime.value(at: mid) < animationTime { lo = mid } else { hi = mid }
      }
      return hi
    }

    /// Removes the retime, so the avars play in shot time again.
    nonisolated static func unpin(_ stage: UsdStage,
                                  rig: Rig)
    {
      var prim = stage.GetPrimAtPath(Sdf.Path(rig.animation))
      guard prim.isValid else { return }

      _ = prim.RemoveProperty(Tf.Token(prefix + retime))
    }

    // MARK: caching

    /// What a posing session last read from the stage, kept on the frame queue so that scrubbing and dragging don't
    /// read every avar again or walk the whole motion path when nothing they depend on has changed.
    final class Cache: @unchecked Sendable
    {
      private var revision = -1
      private var avars = Avars()
      private var pathKey: String?
      private var path: [(world: SIMD3<Double>, keyed: Bool)] = []

      nonisolated init() {}

      /// Returns the rig's avars, read again when the keys have changed since the last read.
      nonisolated func avars(_ stage: UsdStage,
                             rig: Rig,
                             revision: Int) -> Avars
      {
        if revision != self.revision
        {
          avars = Kraken.Posing.avars(stage, rig: rig)
          self.revision = revision
          pathKey = nil
        }
        return avars
      }

      /// Returns the motion path for a key, made by `make` when the bone, the range or the keys have changed.
      nonisolated func path(_ key: String,
                            _ make: () -> [(world: SIMD3<Double>, keyed: Bool)]) -> [(world: SIMD3<Double>, keyed: Bool)]
      {
        if key != pathKey
        {
          path = make()
          pathKey = key
        }
        return path
      }

      /// Forgets what it read, after the session has keyed something itself.
      nonisolated func invalidate()
      {
        revision = -1
        pathKey = nil
      }
    }

    // MARK: physics

    /// The swinging chains of the posed character, run on top of its avars on the shot's clock. It lives on the frame
    /// queue.
    final class Swing: @unchecked Sendable
    {
      private var sim: Kraken.GameRigs.ChainSim?
      private var last = Double.nan
      /// When the last live step ran, so a drag swings the chains in real time no matter how often the pointer moves.
      private var wall = 0.0
      /// The chain settings a slider is trying before they're written to the scene, by chain, with six numbers each.
      private var trials: [Int: [Double]] = [:]

      nonisolated init() {}

      /// Swings the chains with settings a slider is trying, starting from the next update, without changing the scene.
      /// The sim is rebuilt with them, so a slider drag shows immediately.
      nonisolated func trying(_ trials: [Int: [Double]])
      {
        self.trials = trials
        sim = nil
      }

      /// Returns the poses at `times` with the chains swung. Playing on from the last frame takes one step, and
      /// anywhere else the chains settle over the preceding second, so a frame looks the same however the playhead got
      /// there. `live` means a drag is posing bones on one frame: the chains keep swinging from where they hang, one
      /// step for each update, so they follow the pointer as the bones are posed and settle again once it is released.
      nonisolated func poses(_ stage: UsdStage,
                             rig: Rig,
                             avars: Avars,
                             at times: [Double],
                             playing: Bool,
                             live: Bool = false) -> [Solved]
      {
        func still() -> [Solved]
        {
          let reading = Reading(rig, avars, at: times)
          return times.indices.map { solve(rig, reading, frame: $0) }
        }
        guard let first = times.min(), let end = times.max() else { return [] }

        var rate = stage.GetTimeCodesPerSecond()
        if rate <= 0 { rate = 24 }

        if live, let sim, times.count == 1, abs(first - last) < 1e-6
        {
          let reading = Reading(rig, avars, at: times)
          var solved = solve(rig,
                             reading,
                             frame: 0)
          var locals = solved.jointToParent.map(Pose.joint)
          let now = ProcessInfo.processInfo.systemUptime
          // This is spelled out as doubles, since usd's time codes also support division and would make a bare literal
          // ambiguous.
          let elapsed: Double = now - wall
          let longest = 1.0 / Double(rate)
          let delta: Double = min(max(elapsed, 1.0 / 240.0), longest)
          wall = now
          sim.step(delta,
                   traveling: &locals,
                   root: rig.parents.firstIndex { $0 < 0 } ?? 0,
                   world: rig.skeletonToWorld)
          solved.jointToParent = locals.map(Pose.matrix)
          solved.jointToSkeleton = forward(rig, solved.jointToParent)
          return [solved]
        }

        let carries = playing
          && sim != nil
          && first > last
          && first - last <= 4
        if !carries
        {
          let skeleton = stage.GetPrimAtPath(Sdf.Path(rig.skeleton))
          guard skeleton.isValid,
                var chains = Pose.chains(skeleton,
                                         names: rig.names,
                                         parents: rig.parents)
          else
          {
            sim = nil
            return still()
          }
          for (k, s) in trials where k < chains.settings.count && s.count == 7
          {
            chains.settings[k] = .init(damping: s[0],
                                       stiffness: s[1],
                                       radius: s[2],
                                       limitAngle: s[3],
                                       worldDampingLocation: s[4],
                                       worldDampingRotation: s[5],
                                       hang: s[6])
          }

          sim = Kraken.GameRigs.ChainSim(chains,
                                         names: rig.names,
                                         parents: rig.parents,
                                         rest: rig.restJointToParent.map(Pose.joint),
                                         world: rig.skeletonToWorld,
                                         space: Pose.Space(metersPerUnit: UsdGeom.getMetersPerUnit(for: stage),
                                                           zUp: UsdGeom.getUpAxis(for: stage) == .z))
          last = first - rate.rounded(.up) - 1
        }
        guard let sim else { return still() }

        // Takes a step for each frame along the way, landing exactly on every requested time.
        var stops = Set(times)
        var t = first
        while t > last + 1e-6
        {
          stops.insert(t)
          t -= 1
        }
        t = first
        while t < end
        {
          stops.insert(t)
          t += 1
        }

        var swung: [Double: Solved] = [:]
        let way = stops.sorted()
        let reading = Reading(rig, avars, at: way)
        for (frame, stop) in way.enumerated()
        {
          var solved = solve(rig,
                             reading,
                             frame: frame)
          var locals = solved.jointToParent.map(Pose.joint)
          sim.step((stop - last) / rate,
                   traveling: &locals,
                   root: rig.parents.firstIndex { $0 < 0 } ?? 0,
                   world: rig.skeletonToWorld)
          last = stop
          solved.jointToParent = locals.map(Pose.matrix)
          solved.jointToSkeleton = forward(rig, solved.jointToParent)
          swung[stop] = solved
        }
        return times.compactMap { swung[$0] }
      }
    }

    // MARK: onion skins

    /// Draws the character's meshes as see through ghosts at each pose, red before the playhead and blue after it,
    /// fainter the further away they are. Passing none hides them.
    nonisolated static func ghosts(_ stage: UsdStage,
                                   rig: Rig,
                                   poses: [(offset: Int, fade: Double, solved: Solved)])
    {
      let root = Sdf.Path(onionPath)
      guard !poses.isEmpty || stage.GetPrimAtPath(root).isValid else { return }

      Pixar.HdAkariJournalSuspend(true)
      defer { Pixar.HdAkariJournalSuspend(false) }
      Kraken.Authoring.inSession(stage)
      {
        guard !poses.isEmpty
        else
        {
          _ = stage.RemovePrim(root)
          return
        }

        // Ghosts are kept by their offset, so moving the playhead only moves their points.
        let names = Set(poses.map { name($0.offset) })
        let shelf = stage.GetPrimAtPath(root)
        if shelf.isValid
        {
          for child in Array(shelf.children) where !names.contains(child.name.string)
          {
            _ = stage.RemovePrim(child.path)
          }
        }
        else
        {
          _ = stage.DefinePrim(root, .scope).SetHidden(true)
        }

        let joints = vector(rig.names)
        let place = doubles(flat(rig.skeletonToWorld))
        let meshNames = Set(rig.meshes.indices.map { "Mesh_\($0)" })
        for pose in poses
        {
          let folder = root.AppendChild(Tf.Token(name(pose.offset)))
          let held = stage.GetPrimAtPath(folder)
          if held.isValid
          {
            // A ghost of a mesh that this rig doesn't have, left by a previously posed character, would otherwise stay
            // there for good.
            for child in Array(held.children) where !meshNames.contains(child.name.string)
            {
              _ = stage.RemovePrim(child.path)
            }
          }
          else
          {
            _ = stage.DefinePrim(folder, .scope)
          }

          let skinning = doubles(zip(rig.skeletonToBind, pose.solved.jointToSkeleton).flatMap
          { flat(Pose.multiply($0, $1)) })
          let tint = doubles(pose.offset < 0 ? [0.95, 0.4, 0.35, pose.fade] : [0.35, 0.75, 0.98, pose.fade])
          for (k, path) in rig.meshes.enumerated()
          {
            let mesh = stage.GetPrimAtPath(Sdf.Path(path))
            guard mesh.isValid else { continue }

            let ghost = stage.DefinePrim(folder.AppendChild(Tf.Token("Mesh_\(k)")), Tf.Token("Mesh"))
            _ = Pixar.HdAkariWriteGhostMesh(ghost,
                                            mesh,
                                            joints,
                                            skinning,
                                            place,
                                            tint)
          }
        }
      }
    }

    /// Removes every onion skin, whichever character they were made for.
    nonisolated static func clearGhosts(_ stage: UsdStage)
    {
      let root = Sdf.Path(onionPath)
      guard stage.GetPrimAtPath(root).isValid else { return }

      Pixar.HdAkariJournalSuspend(true)
      defer { Pixar.HdAkariJournalSuspend(false) }
      Kraken.Authoring.inSession(stage) { _ = stage.RemovePrim(root) }
    }

    private nonisolated static func name(_ offset: Int) -> String
    {
      (offset < 0 ? "Before_" : "After_") + String(abs(offset))
    }

    private nonisolated static func flat(_ m: Matrix) -> [Double]
    {
      (0 ..< 16).map { m[$0] }
    }

    // MARK: solving

    /// Returns the pose of the rig at `time`, solved forward from the joint avars and then moving each ik limb toward
    /// its goal.
    nonisolated static func solve(_ rig: Rig,
                                  avars: Avars,
                                  time: Double) -> Solved
    {
      solve(rig,
            Reading(rig, avars, at: [time]),
            frame: 0)
    }

    /// Returns the pose at one of the times the avars were read at.
    nonisolated static func solve(_ rig: Rig,
                                  _ reading: Reading,
                                  frame: Int) -> Solved
    {
      var jointToParent = rig.restJointToParent
      for i in reading.joints.keys
      {
        jointToParent[i] = local(rig,
                                 joint: i,
                                 reading,
                                 frame: frame)
      }
      var jointToSkeleton = forward(rig, jointToParent)
      var goals: [Int: SIMD3<Double>] = [:]
      var poles: [Int: Double] = [:]
      var blends: [Int: Double] = [:]
      var loose: [Int: Matrix] = [:]

      // Limbs nearer the root solve first, so an arm follows the spine that ik placed it on.
      for end in reading.limbs.keys.sorted()
      {
        let mid = rig.parents[end]
        guard mid >= 0, rig.parents[mid] >= 0, let limb = reading.limbs[end] else { continue }

        // The channels are in the order of ikChannels: the blend, the goal and the pole.
        let fallback = Pose.row(jointToSkeleton[end], 3)
        let goal = SIMD3(limb[1]?[frame] ?? fallback.x,
                         limb[2]?[frame] ?? fallback.y,
                         limb[3]?[frame] ?? fallback.z)

        // A limb whose ik is blended away has no goal to show or drag, so its diamond goes away too.
        let weight = Akari.Math.clamp(limb[0]?[frame] ?? 1, 0, 1)
        guard weight > 1e-6 else { continue }

        goals[end] = goal

        let pole = (limb[4]?[frame] ?? 0) * .pi / 180
        poles[end] = pole
        blends[end] = weight
        for joint in [
          end,
          mid,
          rig.parents[mid],
        ]
        {
          loose[joint] = jointToParent[joint]
        }
        reach(rig,
              end: end,
              goal: goal,
              pole: pole,
              weight: weight,
              jointToParent: &jointToParent,
              jointToSkeleton: &jointToSkeleton)
      }

      return Solved(time: reading.times[frame],
                    jointToParent: jointToParent,
                    jointToSkeleton: jointToSkeleton,
                    goals: goals,
                    poles: poles,
                    blends: blends,
                    loose: loose)
    }

    /// Returns a joint's matrix in its parent's space from its rest pose and its avars.
    nonisolated static func local(_ rig: Rig,
                                  joint i: Int,
                                  _ reading: Reading,
                                  frame: Int) -> Matrix
    {
      guard let values = reading.joints[i] else { return rig.restJointToParent[i] }

      return matrix(rig,
                    joint: i,
                    turn: SIMD3(values[0]?[frame] ?? 0,
                                values[1]?[frame] ?? 0,
                                values[2]?[frame] ?? 0),
                    move: SIMD3(values[3]?[frame] ?? 0,
                                values[4]?[frame] ?? 0,
                                values[5]?[frame] ?? 0),
                    size: values[6]?[frame] ?? 1)
    }

    /// Returns a joint's matrix in its parent's space from its rest pose, the degrees it turns, the distance it moves
    /// and how many times its rest size it is.
    nonisolated static func matrix(_ rig: Rig,
                                   joint i: Int,
                                   turn: SIMD3<Double>,
                                   move: SIMD3<Double>,
                                   size: Double = 1) -> Matrix
    {
      var joint = Pose.joint(rig.restJointToParent[i])
      joint.rotation = Pose.normalized(multiply(joint.rotation,
                                                euler(degrees: turn)))
      joint.translation += move
      joint.scale *= max(size, leastSize)
      return Pose.matrix(joint)
    }

    /// Returns where a joint stands in skeleton space at each of `times`. Only the joints above it can move it unless a
    /// limb has ik, so only those joints are posed.
    nonisolated static func places(_ rig: Rig,
                                   avars: Avars,
                                   joint: Int,
                                   times: [Double]) -> [SIMD3<Double>]
    {
      var line = [joint]
      while let last = line.last, rig.parents[last] >= 0
      {
        line.append(rig.parents[last])
      }

      let hasIK = avars.names().contains { $0.hasSuffix(":ik") }
      let reading = Reading(rig,
                            avars,
                            at: times,
                            only: hasIK ? nil : Set(line))
      return times.indices.map
      { frame in
        guard !hasIK
        else
        {
          return Pose.row(solve(rig, reading, frame: frame).jointToSkeleton[joint], 3)
        }

        var jointToSkeleton = local(rig,
                                    joint: line[0],
                                    reading,
                                    frame: frame)
        for above in line.dropFirst()
        {
          jointToSkeleton = Pose.multiply(jointToSkeleton,
                                          local(rig,
                                                joint: above,
                                                reading,
                                                frame: frame))
        }
        return Pose.row(jointToSkeleton, 3)
      }
    }

    /// Returns the joint avars that give a joint's matrix in its parent's space: its rotation from rest as angles, and
    /// its translation.
    nonisolated static func channels(_ rig: Rig,
                                     joint i: Int,
                                     jointToParent: Matrix) -> [Double]
    {
      let rest = Pose.joint(rig.restJointToParent[i])
      let posed = Pose.joint(jointToParent)
      let turn = degrees(multiply(conjugate(rest.rotation),
                                  posed.rotation))
      let move = posed.translation - rest.translation
      return [
        turn.x,
        turn.y,
        turn.z,
        move.x,
        move.y,
        move.z,
        posed.scale.max() / max(rest.scale.max(), 1e-12),
      ]
    }

    /// Returns the child each joint's bone runs to, or -1 for a joint with none. A joint with several children draws
    /// its one bone along the child that continues the direction the joint runs from its parent, such as the neck from
    /// the chest rather than a shoulder or the sword hung on her back, and draws the others as thin lines, the way
    /// animation tools commonly draw a branching rig. This is worked out at rest so a bend never swaps which child the
    /// bone follows.
    nonisolated static func leads(_ rig: Rig) -> [Int]
    {
      let count = rig.names.count
      guard rig.restJointToParent.count == count, rig.parents.count == count
      else
      {
        return Array(repeating: -1,
                     count: count)
      }

      let at = forward(rig, rig.restJointToParent).map { Pose.row($0, 3) }
      var children = [[Int]](repeating: [], count: count)
      // Counts how many joints hang below each joint, counting from the ends up since children come after their
      // parents.
      var below = [Int](repeating: 0, count: count)
      for i in (0 ..< count).reversed()
      {
        let p = rig.parents[i]
        // A joint that moves nothing isn't drawn, so no bone leads to it.
        guard p >= 0, !rig.inert.contains(i) || rig.tips.contains(i) else { continue }

        children[p].insert(i, at: 0)
        below[p] += below[i] + 1
      }

      return (0 ..< count).map
      { j in
        let kids = children[j].filter { Akari.Math.length(at[$0] - at[j]) > 1e-6 }
        guard let first = kids.first else { return children[j].first ?? -1 }
        guard kids.count > 1 else { return first }

        let p = rig.parents[j]
        if p >= 0, Akari.Math.length(at[j] - at[p]) > 1e-6
        {
          let way = Akari.Math.normalize(at[j] - at[p])
          func along(_ k: Int) -> Double
          {
            Akari.Math.dot(Akari.Math.normalize(at[k] - at[j]), way)
          }
          return kids.max { along($0) < along($1) } ?? first
        }
        // The root has no direction it runs in, so its bone follows the child that most of the rig hangs from.
        return kids.max { below[$0] < below[$1] } ?? first
      }
    }

    /// Returns every joint's matrix in skeleton space, with parents before children as usd skel orders them.
    nonisolated static func forward(_ rig: Rig,
                                    _ jointToParent: [Matrix]) -> [Matrix]
    {
      var jointToSkeleton = jointToParent
      for i in rig.names.indices
      {
        let p = rig.parents[i]
        if p >= 0 { jointToSkeleton[i] = Pose.multiply(jointToParent[i], jointToSkeleton[p]) }
      }
      return jointToSkeleton
    }

    /// Rotates the two joints above `end` so it reaches `goal`. The bend stays in the plane the limb already bends in,
    /// rotated by `pole` about the line to the goal, and the end joint keeps its orientation in skeleton space.
    nonisolated static func reach(_ rig: Rig,
                                  end: Int,
                                  goal: SIMD3<Double>,
                                  pole: Double,
                                  weight: Double,
                                  jointToParent: inout [Matrix],
                                  jointToSkeleton: inout [Matrix])
    {
      let mid = rig.parents[end]
      let top = rig.parents[mid]
      let a = Pose.row(jointToSkeleton[top], 3)
      let b = Pose.row(jointToSkeleton[mid], 3)
      let c = Pose.row(jointToSkeleton[end], 3)
      let upper = Akari.Math.length(b - a)
      let lower = Akari.Math.length(c - b)
      let toGoal = goal - a
      let span = Akari.Math.length(toGoal)
      guard upper > 1e-9, lower > 1e-9, span > 1e-9 else { return }

      let reach = Akari.Math.clamp(span, abs(upper - lower) + 1e-6, (upper + lower) * 0.9999)
      let direction = toGoal / span

      // The direction the limb bends now, away from the line to the goal, rotated by the pole.
      var bend = (b - a) - direction * Akari.Math.dot(b - a, direction)

      // A leg standing straight bends in no direction of its own, so its knee leans toward the toes. The lean is a
      // small fraction of the thigh's length, so a knee the animator bent still goes the way they bent it.
      if rig.legs.contains(end), let toe = rig.children(end).first
      {
        let ahead = Pose.row(jointToSkeleton[toe], 3) - c
        let across = ahead - direction * Akari.Math.dot(ahead, direction)
        if Akari.Math.length(across) > 1e-9 { bend += Akari.Math.normalize(across) * (0.15 * upper) }
      }
      if Akari.Math.length(bend) < 1e-6 * upper
      {
        bend = Akari.Math.cross(direction, Pose.row(jointToSkeleton[top], 0))
      }
      bend = rotate(axis(direction, pole), Akari.Math.normalize(bend))

      let cosine = Akari.Math.clamp((upper * upper + reach * reach - lower * lower) / (2 * upper * reach), -1, 1)
      let sine = (1 - cosine * cosine).squareRoot()
      let knee = a + (direction * cosine + bend * sine) * upper
      let tip = a + direction * reach

      let topTurn = between(b - a, knee - a)
      let topToSkeleton = turned(jointToSkeleton[top], topTurn, about: a)
      let swung = knee + rotate(topTurn, c - b)
      let midTurn = between(swung - knee, tip - knee)
      let midToSkeleton = turned(turned(jointToSkeleton[mid], topTurn, about: a), midTurn, about: knee)
      let endToSkeleton = Pose.matrix(x: Pose.row(jointToSkeleton[end], 0),
                                      y: Pose.row(jointToSkeleton[end], 1),
                                      z: Pose.row(jointToSkeleton[end], 2),
                                      origin: tip)

      let above = rig.parents[top]
      let solved = [
        (top, above < 0 ? topToSkeleton : Pose.local(topToSkeleton, in: jointToSkeleton[above])),
        (mid, Pose.local(midToSkeleton, in: topToSkeleton)),
        (end, Pose.local(endToSkeleton, in: midToSkeleton)),
      ]
      for (joint, ik) in solved
      {
        jointToParent[joint] = weight >= 1 ? ik : Pose.matrix(Pose.mix(Pose.joint(jointToParent[joint]),
                                                                       Pose.joint(ik),
                                                                       weight))
      }
      jointToSkeleton = forward(rig, jointToParent)
    }

    // MARK: writing

    /// Writes the pose to the animation prim in the session layer, where the viewport shows it and nothing is saved.
    nonisolated static func show(_ stage: UsdStage,
                                 rig: Rig,
                                 solved: Solved)
    {
      let prim = stage.GetPrimAtPath(Sdf.Path(rig.animation))
      guard prim.isValid else { return }

      Pixar.HdAkariJournalSuspend(true)
      defer { Pixar.HdAkariJournalSuspend(false) }
      Kraken.Authoring.inSession(stage)
      {
        _ = Pixar.HdAkariWriteSkelPose(prim,
                                       vector(rig.names),
                                       doubles(solved.jointToParent.flatMap(numbers)),
                                       .nan)
      }
    }

    /// Hands the pose straight to the renderer, the way a running game poses its rigs, so a drag moves the character
    /// with nothing written to the stage. Writing the pose on every move made hydra recompute the skeleton from the
    /// stage each time, which is what made a drag slow when the same character plays smoothly in a game.
    nonisolated static func live(_ rig: Rig,
                                 solved: Solved)
    {
      live(rig,
           jointToSkeleton: solved.jointToSkeleton)
    }

    /// Hands joints that are already in skeleton space straight to the renderer, the way a clip previews with nothing
    /// written.
    nonisolated static func live(_ rig: Rig,
                                 jointToSkeleton: [Matrix])
    {
      let count = jointToSkeleton.count
      guard !rig.meshes.isEmpty, count > 0, rig.skeletonToBind.count == count else { return }

      // These are usd skel's skinning transforms, each bind matrix's inverse times the joint, in skeleton order.
      var skinning = [Float](repeating: 0, count: count * 16)
      for j in 0 ..< count
      {
        let m = Pose.multiply(rig.skeletonToBind[j], jointToSkeleton[j])
        for k in 0 ..< 16
        {
          skinning[j * 16 + k] = Float(m[k])
        }
      }
      skinning.withUnsafeBufferPointer
      { matrices in
        for mesh in rig.meshes
        {
          Pixar.HdAkariSetLiveSkin(std.string(mesh),
                                   matrices.baseAddress,
                                   count)
        }
      }
      Pixar.HdAkariSendLiveSkins()
    }

    /// Lets the rig's meshes take their joints from the stage again, once the pose they show has been written there.
    nonisolated static func release(_ rig: Rig)
    {
      release(meshes: rig.meshes)
    }

    nonisolated static func release(meshes: [String])
    {
      guard !meshes.isEmpty else { return }

      for mesh in meshes
      {
        Pixar.HdAkariClearLiveSkin(std.string(mesh))
      }
      Pixar.HdAkariSendLiveSkins()
    }

    /// Removes the session pose, so the animation prim shows what it holds on disk.
    nonisolated static func hide(_ stage: UsdStage,
                                 rig: Rig)
    {
      Pixar.HdAkariJournalSuspend(true)
      defer { Pixar.HdAkariJournalSuspend(false) }
      Kraken.Authoring.inSession(stage)
      {
        var prim = stage.GetPrimAtPath(Sdf.Path(rig.animation))
        guard prim.isValid else { return }

        for name in [
          "translations",
          "rotations",
          "scales",
        ]
        {
          _ = prim.RemoveProperty(Tf.Token(name))
        }
      }
    }

    /// Bakes the avars into a clip of its own under the skel root, with a pose on every frame from `start` to `end`,
    /// for the game and for any tool that reads plain skel animation.
    @discardableResult
    nonisolated static func bake(_ stage: UsdStage,
                                 rig: Rig,
                                 name: String,
                                 start: Int,
                                 end: Int,
                                 physics: Bool) -> String
    {
      let avars = avars(stage, rig: rig)
      let times = (min(start, end) ... max(start, end)).map(Double.init)

      // The chains swing frame by frame after the avars pose each frame, in the same order the viewport plays them, and
      // settle over the second before the first frame. They're solved before the clip exists so the clip can't steer
      // them.
      let poses: [Solved]
      if physics
      {
        poses = Swing().poses(stage,
                              rig: rig,
                              avars: avars,
                              at: times,
                              playing: true)
      }
      else
      {
        let reading = Reading(rig, avars, at: times)
        poses = times.indices.map
        { frame in
          solve(rig,
                reading,
                frame: frame)
        }
      }

      let path = Sdf.Path(rig.root).AppendChild(Tf.Token(identifier(name)))
      if stage.GetPrimAtPath(path).isValid { _ = stage.RemovePrim(path) }
      let prim = stage.DefinePrim(path, Tf.Token("SkelAnimation"))
      for (time, solved) in zip(times, poses)
      {
        _ = Pixar.HdAkariWriteSkelPose(prim,
                                       vector(rig.names),
                                       doubles(solved.jointToParent.flatMap(numbers)),
                                       time)
      }
      markSequence(prim,
                   start: times[0],
                   end: times[times.count - 1])
      Sequencing.remix(stage, playing: path.string)
      return path.string
    }

    /// Saves the avars back over a clip, on the same frames and for the same joints it already keys, so its events and
    /// everything that plays it by name stay as they are. The joints that physics swings are left to it. Returns how
    /// many poses were saved.
    @discardableResult
    nonisolated static func save(_ stage: UsdStage,
                                 rig: Rig,
                                 over path: String) -> Int
    {
      let clip = stage.GetPrimAtPath(Sdf.Path(path))
      guard clip.isValid else { return 0 }

      var index: [String: Int] = [:]
      for (i, name) in rig.names.enumerated()
      {
        index[name] = i
      }
      let joints = strings(clip, "joints")
      let order = joints.compactMap { index[$0] }
      let times = Animation.keyTimes(clip)
      guard !times.isEmpty, order.count == joints.count else { return 0 }

      let reading = Reading(rig, avars(stage, rig: rig), at: times)
      let poses = times.indices.map
      { frame in
        solve(rig,
              reading,
              frame: frame).jointToParent
      }
      for (time, pose) in zip(times, poses)
      {
        _ = Pixar.HdAkariWriteSkelPose(clip,
                                       vector(joints),
                                       doubles(order.flatMap { numbers(pose[$0]) }),
                                       time)
      }
      Sequencing.remix(stage, playing: path)
      return times.count
    }

    /// Marks a clip as a sequence with its range. It names no clock, so its times are the stage's own time codes.
    nonisolated static func markSequence(_ prim: UsdPrim,
                                         start: Double,
                                         end: Double)
    {
      _ = prim.AddAppliedSchema(Tf.Token("SequenceAPI"))
      for (name, time) in [
        ("sequence:startTime", start),
        ("sequence:endTime", end),
      ]
      {
        // A clip from before the schema held these as plain numbers, which don't move with a layer offset.
        if let held = prim.attribute(named: name), held.typeName.GetAsToken().string != "timecode"
        {
          var prim = prim
          _ = prim.RemoveProperty(Tf.Token(name))
        }
        prim.createAttribute(name: name,
                             typeName: .timeCode,
                             custom: false,
                             variability: .uniform)?.set(Gf.TimeCode(time), at: .Default())
      }
    }

    /// Turns a clip into avar splines, with a knot for each of its keys, so an animator can shape what was baked. The
    /// character's previous avars are replaced.
    nonisolated static func adopt(_ stage: UsdStage,
                                  rig: Rig,
                                  clip path: String)
    {
      let clip = stage.GetPrimAtPath(Sdf.Path(path))
      let prim = stage.GetPrimAtPath(Sdf.Path(rig.animation))
      guard clip.isValid, prim.isValid else { return }

      var target = prim
      for name in Pixar.HdAkariAvarNames(prim)
      {
        _ = target.RemoveProperty(Tf.Token(prefix + String(name)))
      }

      var samples: [String: [(time: Double, value: Double)]] = [:]
      for time in Animation.keyTimes(clip)
      {
        let jointToParent = pose(clip,
                                 rig: rig,
                                 time: time)
        for i in rig.names.indices
        {
          let values = channels(rig,
                                joint: i,
                                jointToParent: jointToParent[i])
          for (k, channel) in jointChannels.enumerated()
          {
            let name = rig.avar(i, channel)
            var value = values[k]

            // Angles continue on from the last key instead of jumping a whole turn.
            if k < 3, let last = samples[name]?.last?.value
            {
              value += ((last - value) / 360).rounded() * 360
            }
            samples[name, default: []].append((time, value))
          }
        }
      }

      for (name, keys) in samples
      {
        let still = name.hasSuffix(":size") ? 1.0 : 0
        guard keys.contains(where: { abs($0.value - still) > 1e-4 }) else { continue }

        Spline.from(samples: keys).write(Pixar.HdAkariAvar(prim, std.string(name)))
      }

      // The limbs stand on their ik again, with the legs' goals keyed where the clip puts the feet, so the hips still
      // drag with the feet planted.
      _ = setUp(stage,
                rig: rig,
                time: Animation.keyTimes(clip).min() ?? 0)
    }

    /// Returns a clip's pose at `time` in the rig's joint order, using the rest pose where the clip drives nothing.
    nonisolated static func pose(_ clip: UsdPrim,
                                 rig: Rig,
                                 time: Double) -> [Matrix]
    {
      var pose = rig.restJointToParent
      if let under = Kraken.GameStage.under(clip)
      {
        // The clip under it goes around at its own pace, however long this one is.
        let keys = Kraken.Animation.keyTimes(under)
        let start = keys.first ?? 0
        let length = (keys.last ?? 0) - start
        let along = (time - start).truncatingRemainder(dividingBy: max(length, 1e-9))
        lay(under,
            rig: rig,
            time: length > 0 ? start + (along < 0 ? along + length : along) : start,
            on: &pose)
      }
      lay(clip,
          rig: rig,
          time: time,
          on: &pose)
      return pose
    }

    /// Puts the joints that a clip drives into a pose.
    private nonisolated static func lay(_ clip: UsdPrim,
                                        rig: Rig,
                                        time: Double,
                                        on jointToParent: inout [Matrix])
    {
      var index: [String: Int] = [:]
      for (i, name) in rig.names.enumerated()
      {
        index[name] = i
      }

      let t = clip.attribute(named: "translations").map { Array(Pixar.HdAkariArrayNumbers($0, time)) } ?? []
      let r = clip.attribute(named: "rotations").map { Array(Pixar.HdAkariArrayNumbers($0, time)) } ?? []
      let s = clip.attribute(named: "scales").map { Array(Pixar.HdAkariArrayNumbers($0, time)) } ?? []
      for (k, name) in strings(clip, "joints").enumerated()
      {
        guard let i = index[name] else { continue }

        var joint = Pose.joint(rig.restJointToParent[i])
        if t.count >= (k + 1) * 3 { joint.translation = SIMD3(t[k * 3], t[k * 3 + 1], t[k * 3 + 2]) }
        if r.count >= (k + 1) * 4
        {
          joint.rotation = Pose.normalized(SIMD4(r[k * 4],
                                                 r[k * 4 + 1],
                                                 r[k * 4 + 2],
                                                 r[k * 4 + 3]))
        }
        if s.count >= (k + 1) * 3 { joint.scale = SIMD3(s[k * 3], s[k * 3 + 1], s[k * 3 + 2]) }
        jointToParent[i] = Pose.matrix(joint)
      }
    }

    /// Returns a clip's pose at `time` with the character's chains swung by the motion that leads up to it, the way
    /// they hang when the clip plays. A clip that loops plays through once first, and any other starts from hanging
    /// still. A character with no chains gives the pose as it is keyed.
    nonisolated static func swung(_ stage: UsdStage,
                                  _ clip: UsdPrim,
                                  rig: Rig,
                                  from start: Double,
                                  to end: Double,
                                  at time: Double) -> [Matrix]
    {
      swinging(stage,
               clip,
               rig: rig,
               from: start,
               to: end,
               at: time).jointToParent
    }

    /// The same pose along with the chains as they hang in it, which can go on swinging from there. There are none for a
    /// character without chains.
    nonisolated static func swinging(_ stage: UsdStage,
                                     _ clip: UsdPrim,
                                     rig: Rig,
                                     from start: Double,
                                     to end: Double,
                                     at time: Double) -> (jointToParent: [Matrix], chains: Kraken.GameRigs.ChainSim?)
    {
      let skeleton = stage.GetPrimAtPath(Sdf.Path(rig.skeleton))
      guard skeleton.isValid,
            let chains = Pose.chains(skeleton,
                                     names: rig.names,
                                     parents: rig.parents)
      else
      {
        return (pose(clip,
                     rig: rig,
                     time: time), nil)
      }

      let sim = Kraken.GameRigs.ChainSim(chains,
                                         names: rig.names,
                                         parents: rig.parents,
                                         rest: rig.restJointToParent.map(Pose.joint),
                                         world: rig.skeletonToWorld,
                                         space: Pose.Space(metersPerUnit: UsdGeom.getMetersPerUnit(for: stage),
                                                           zUp: UsdGeom.getUpAxis(for: stage) == .z))
      var rate = stage.GetTimeCodesPerSecond()
      if rate <= 0 { rate = 24 }

      let first = pose(clip,
                       rig: rig,
                       time: start)
      let last = pose(clip,
                      rig: rig,
                      time: end)
      var swings = Set(chains.roots + chains.strands.map(\.joint))
      for (i, parent) in rig.parents.enumerated() where swings.contains(parent)
      {
        swings.insert(i)
      }
      let loops = end > start && zip(first, last).enumerated().allSatisfy
      { i, both in
        swings.contains(i) || zip(numbers(both.0), numbers(both.1)).allSatisfy { abs($0 - $1) < 0.05 }
      }

      // A long clip only needs its last few seconds before the picture.
      var times: [Double] = []
      if loops, end - start < rate * 3
      {
        times += stride(from: start,
                        to: end,
                        by: 1)
      }
      else
      {
        times += [Double](repeating: start, count: Int(rate))
      }
      times += stride(from: max(start, time - rate * 3),
                      to: time,
                      by: 1)
      times.append(time)

      var locals = first.map(Pose.joint)
      for time in times
      {
        locals = pose(clip,
                      rig: rig,
                      time: time).map(Pose.joint)
        sim.step(1 / rate,
                 traveling: &locals,
                 root: rig.parents.firstIndex { $0 < 0 } ?? 0,
                 world: rig.skeletonToWorld)
      }
      return (locals.map(Pose.matrix), sim)
    }

    /// The chains of a character that plays a clip, kept swinging from one frame to the next. It lives on the frame queue.
    final class ClipSwing: @unchecked Sendable
    {
      private var chains: Kraken.GameRigs.ChainSim?
      private var clip = ""
      private var span = 0.0 ... 0.0
      private var last = Double.nan
      private var shown: [Matrix] = []
      /// Where the clip's root was on the last frame, and how far the laps before this one carried it.
      private var root = SIMD3<Double>()
      private var gone = SIMD3<Double>()

      nonisolated init() {}

      /// Returns the clip's pose at `time` with the chains swung. While it plays, each frame goes on from the one before
      /// it, and the start of a new lap goes on from the end of the last. Anywhere else the chains settle over the
      /// motion that leads up to it, so a frame looks the same however the playhead got there.
      nonisolated func pose(_ stage: UsdStage,
                            _ prim: UsdPrim,
                            rig: Rig,
                            at time: Double,
                            playing: Bool) -> [Matrix]
      {
        let path = prim.path.string
        let same = path == clip && shown.count == rig.names.count
        if same, !playing, abs(time - last) < 1e-6 { return shown }

        let first = rig.parents.firstIndex { $0 < 0 } ?? 0
        let laps = time < last
        let ahead = laps ? 1 : time - last
        guard same, playing, let chains, ahead <= 8
        else
        {
          if !same
          {
            let keys = Kraken.Animation.keyTimes(prim)
            span = (keys.first ?? 0) ... max(keys.last ?? 0, keys.first ?? 0)
          }
          clip = path
          last = time
          gone = SIMD3()
          let swung = swinging(stage,
                               prim,
                               rig: rig,
                               from: span.lowerBound,
                               to: span.upperBound,
                               at: min(max(time, span.lowerBound), span.upperBound))
          chains = swung.chains
          shown = swung.jointToParent
          root = Posing.pose(prim,
                             rig: rig,
                             time: time).map(Pose.joint)[first].translation
          return shown
        }
        guard ahead > 1e-6 else { return shown }

        var rate = stage.GetTimeCodesPerSecond()
        if rate <= 0 { rate = 24 }
        // A frame that took long to draw is caught up on in steps no longer than a frame.
        let steps = max(Int(ahead.rounded(.up)), 1)
        var locals: [Pose.Joint] = []
        for step in 1 ... steps
        {
          let at = laps ? time : last + ahead * Double(step) / Double(steps)
          locals = Posing.pose(prim,
                               rig: rig,
                               time: at).map(Pose.joint)
          let place = locals[first].translation
          if laps { gone += root - place }
          root = place
          locals[first].translation = place + gone
          chains.step(ahead / Double(steps) / rate,
                      traveling: &locals,
                      root: first,
                      world: rig.skeletonToWorld)
          locals[first].translation = place
        }
        last = time
        shown = locals.map(Pose.matrix)
        return shown
      }
    }

    // MARK: pose library

    /// Returns the names of the poses in the library, oldest first.
    nonisolated static func library(_ stage: UsdStage,
                                    rig: Rig) -> [String]
    {
      let shelf = stage.GetPrimAtPath(Sdf.Path(rig.animation).AppendChild(Tf.Token(libraryName)))
      guard shelf.isValid else { return [] }

      return shelf.children.map(\.name.string)
    }

    /// Saves the values of the avars of `joints` at `time` as a pose in the library, or of every joint when none are
    /// given.
    nonisolated static func save(_ stage: UsdStage,
                                 rig: Rig,
                                 name: String,
                                 joints: [Int],
                                 time: Double) -> String
    {
      let avars = avars(stage, rig: rig)
      let solved = solve(rig,
                         avars: avars,
                         time: time)
      let shelf = Sdf.Path(rig.animation).AppendChild(Tf.Token(libraryName))
      if !stage.GetPrimAtPath(shelf).isValid { _ = stage.DefinePrim(shelf, .scope) }

      let path = shelf.AppendChild(Tf.Token(identifier(name)))
      if stage.GetPrimAtPath(path).isValid { _ = stage.RemovePrim(path) }
      let pose = stage.DefinePrim(path, .scope)

      // The joints are kept as they stand, including ik, so the pose reads the same wherever it is used.
      write(rig,
            joints: joints.isEmpty ? Array(rig.names.indices) : joints,
            jointToParent: solved.jointToParent,
            to: pose)
      return identifier(name)
    }

    /// Saves the pose that a clip holds at `time` into the library as a pose of its own, covering every joint.
    nonisolated static func save(_ stage: UsdStage,
                                 rig: Rig,
                                 name: String,
                                 clip path: String,
                                 time: Double) -> String
    {
      let clip = stage.GetPrimAtPath(Sdf.Path(path))
      guard clip.isValid else { return "" }

      let jointToParent = pose(clip,
                               rig: rig,
                               time: time)
      let shelf = Sdf.Path(rig.animation).AppendChild(Tf.Token(libraryName))
      if !stage.GetPrimAtPath(shelf).isValid { _ = stage.DefinePrim(shelf, .scope) }

      let path = shelf.AppendChild(Tf.Token(identifier(name)))
      if stage.GetPrimAtPath(path).isValid { _ = stage.RemovePrim(path) }
      let pose = stage.DefinePrim(path, .scope)

      // The top joint carries the clip's travel, which isn't part of the pose.
      write(rig,
            joints: rig.names.indices.filter { rig.parents[$0] >= 0 },
            jointToParent: jointToParent,
            to: pose)
      return identifier(name)
    }

    /// Writes how these joints stand to a pose of the library, leaving out every channel that is at rest.
    private nonisolated static func write(_ rig: Rig,
                                          joints: [Int],
                                          jointToParent: [Matrix],
                                          to pose: UsdPrim)
    {
      USDChanges.batched
      {
        for i in joints
        {
          let values = channels(rig,
                                joint: i,
                                jointToParent: jointToParent[i])
          for (k, channel) in jointChannels.enumerated() where abs(values[k] - rest(channel)) > 1e-5
          {
            _ = Pixar.HdAkariAvar(pose, std.string(rig.avar(i, channel))).Set(values[k], Pixar.UsdTimeCode.Default())
          }
        }
      }
    }

    nonisolated static func pose(_ stage: UsdStage,
                                 rig: Rig,
                                 named name: String) -> [String: Double]
    {
      let prim = stage.GetPrimAtPath(Sdf.Path(rig.animation).AppendChild(Tf.Token(libraryName)).AppendChild(Tf.Token(name)))
      guard prim.isValid else { return [:] }

      return avars(of: prim).held
    }

    /// Keys a library pose at `time`, blending `blend` of the way from the current pose there, only on `joints` when
    /// any are given. The joints that the pose holds still go back to their rest, and ik on them is set aside.
    nonisolated static func apply(_ stage: UsdStage,
                                  rig: Rig,
                                  pose name: String,
                                  blend: Double,
                                  joints: [Int],
                                  time: Double,
                                  easeOver: Double = 0)
    {
      let held = pose(stage,
                      rig: rig,
                      named: name)
      guard !held.isEmpty else { return }

      let avars = avars(stage, rig: rig)
      let solved = solve(rig,
                         avars: avars,
                         time: time)
      let chosen = Set(joints)
      for i in rig.names.indices where chosen.isEmpty || chosen.contains(i)
      {
        let names = jointChannels.map { rig.avar(i, $0) }
        guard names.contains(where: { held[$0] != nil }) else { continue }

        let now = channels(rig,
                           joint: i,
                           jointToParent: solved.jointToParent[i])
        for (k, avar) in names.enumerated()
        {
          let target = held[avar] ?? rest(jointChannels[k])
          key(stage,
              rig: rig,
              avar: avar,
              value: now[k] + (target - now[k]) * blend,
              time: time,
              easeOver: easeOver)
        }
        if avars.hasIK(rig, i)
        {
          key(stage,
              rig: rig,
              avar: rig.avar(i, "ik"),
              value: 0,
              time: time)
        }
      }
    }

    /// Removes a pose from the library.
    nonisolated static func remove(_ stage: UsdStage,
                                   rig: Rig,
                                   pose name: String)
    {
      let path = Sdf.Path(rig.animation).AppendChild(Tf.Token(libraryName)).AppendChild(Tf.Token(name))
      if stage.GetPrimAtPath(path).isValid { _ = stage.RemovePrim(path) }
    }

    // MARK: rotations

    /// Returns the quaternion that rotates by `x`, then `y`, then `z` degrees about a joint's own axes.
    nonisolated static func euler(degrees: SIMD3<Double>) -> SIMD4<Double>
    {
      let r = degrees * .pi / 180
      return multiply(axis(SIMD3(0, 0, 1), r.z),
                      multiply(axis(SIMD3(0, 1, 0), r.y),
                               axis(SIMD3(1, 0, 0), r.x)))
    }

    /// Returns the angles in degrees that `euler(degrees:)` turns into `q`.
    nonisolated static func degrees(_ q: SIMD4<Double>) -> SIMD3<Double>
    {
      let rows = Pose.rows(q)
      let y = asin(Akari.Math.clamp(-rows.x.z, -1, 1))
      let x = atan2(rows.y.z, rows.z.z)
      let z = atan2(rows.x.y, rows.x.x)
      return SIMD3(x, y, z) * 180 / .pi
    }

    nonisolated static func axis(_ axis: SIMD3<Double>,
                                 _ angle: Double) -> SIMD4<Double>
    {
      let s = sin(angle / 2)
      return SIMD4(axis * s, cos(angle / 2))
    }

    /// Returns `a` after `b`, so rotating by the product rotates by `b` first.
    nonisolated static func multiply(_ a: SIMD4<Double>,
                                     _ b: SIMD4<Double>) -> SIMD4<Double>
    {
      SIMD4(a.w * b.x + a.x * b.w + a.y * b.z - a.z * b.y,
            a.w * b.y - a.x * b.z + a.y * b.w + a.z * b.x,
            a.w * b.z + a.x * b.y - a.y * b.x + a.z * b.w,
            a.w * b.w - a.x * b.x - a.y * b.y - a.z * b.z)
    }

    nonisolated static func conjugate(_ q: SIMD4<Double>) -> SIMD4<Double>
    {
      SIMD4(-q.x,
            -q.y,
            -q.z,
            q.w)
    }

    nonisolated static func rotate(_ q: SIMD4<Double>,
                                   _ v: SIMD3<Double>) -> SIMD3<Double>
    {
      let u = SIMD3(q.x, q.y, q.z)
      let t = Akari.Math.cross(u, v) * 2
      return v + t * q.w + Akari.Math.cross(u, t)
    }

    /// Returns the shortest rotation that takes the direction of `from` onto the direction of `to`.
    nonisolated static func between(_ from: SIMD3<Double>,
                                    _ to: SIMD3<Double>) -> SIMD4<Double>
    {
      let u = Akari.Math.normalize(from)
      let v = Akari.Math.normalize(to)
      let d = Akari.Math.dot(u, v)
      if d < -0.999999
      {
        var side = Akari.Math.cross(SIMD3(1, 0, 0), u)
        if Akari.Math.length(side) < 1e-6 { side = Akari.Math.cross(SIMD3(0, 1, 0), u) }
        return axis(Akari.Math.normalize(side), .pi)
      }

      return Pose.normalized(SIMD4(Akari.Math.cross(u, v), 1 + d))
    }

    /// Returns a matrix rotated by `q` about `pivot`, both its axes and its origin.
    nonisolated static func turned(_ m: Matrix,
                                   _ q: SIMD4<Double>,
                                   about pivot: SIMD3<Double>) -> Matrix
    {
      Pose.matrix(x: rotate(q, Pose.row(m, 0)),
                  y: rotate(q, Pose.row(m, 1)),
                  z: rotate(q, Pose.row(m, 2)),
                  origin: pivot + rotate(q, Pose.row(m, 3) - pivot))
    }

    // MARK: helpers

    /// Returns a pose matrix as the ten numbers the skel writer takes: translation, rotation and scale.
    nonisolated static func numbers(_ m: Matrix) -> [Double]
    {
      let joint = Pose.joint(m)
      return [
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

    /// Returns a name that usd accepts as a prim name.
    nonisolated static func identifier(_ name: String) -> String
    {
      var out = String(name.map { $0.isLetter || $0.isNumber ? $0 : "_" })
      if out.isEmpty { out = "Pose" }
      if out.first?.isNumber == true { out = "_" + out }
      return out
    }

    nonisolated static func held(_ attribute: Usd.Attribute) -> Double?
    {
      var value = Pixar.VtValue()
      var numbers = [Double](repeating: .nan,
                             count: 3)
      guard attribute.Get(&value, Pixar.UsdTimeCode.Default()),
            Pixar.HdAkariValueNumbers(value, &numbers) >= 1
      else { return nil }

      return numbers[0]
    }

    nonisolated static func strings(_ prim: UsdPrim,
                                    _ name: String) -> [String]
    {
      guard let attribute = prim.attribute(named: name) else { return [] }

      return Pixar.HdAkariArrayStrings(attribute).map { String($0) }
    }

    nonisolated static func matrices(_ prim: UsdPrim,
                                     _ name: String) -> [Matrix]
    {
      guard let attribute = prim.attribute(named: name) else { return [] }

      let numbers = Array(Pixar.HdAkariArrayNumbers(attribute, .nan))
      return stride(from: 0,
                    to: numbers.count - 15,
                    by: 16).map
      { i in
        var m = Matrix()
        for k in 0 ..< 16
        {
          m[k] = numbers[i + k]
        }
        return m
      }
    }

    nonisolated static func vector(_ strings: [String]) -> Overlay.String_Vector
    {
      var out = Overlay.String_Vector()
      for string in strings
      {
        out.push_back(std.string(string))
      }
      return out
    }

    nonisolated static func doubles(_ numbers: [Double]) -> Overlay.Double_Vector
    {
      var out = Overlay.Double_Vector()
      for number in numbers
      {
        out.push_back(number)
      }
      return out
    }
  }
}
