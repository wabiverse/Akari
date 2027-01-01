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
import AkariGame
import AkariRender
import CxxStdlib
import Foundation
import HdAkari
import HydraKit

extension Kraken.GameStage
{
  /// A joint's place inside its parent, as a translation, a rotation and a scale.
  struct Joint
  {
    var translation = SIMD3<Double>.zero
    /// A unit quaternion, with its imaginary part in x, y and z and its real part in w.
    var rotation = SIMD4<Double>(0, 0, 0, 1)
    var scale = SIMD3<Double>.one
  }

  /// One usd skel animation, read once as the game starts so that the game never reads the stage while it plays.
  struct Clip
  {
    /// The time of each key in seconds, counted from the clip's first key.
    var times: [Double] = []
    /// The skeleton joint that each of the clip's joints drives.
    var joints: [Int] = []
    /// The pose at each key, with one joint per entry of `joints`.
    var keys: [[Joint]] = []
    /// The moments the clip names in akari:clip:<name>, each as a start and an end in seconds.
    var events: [String: ClosedRange<Double>] = [:]
    /// Whether the clip's root joint carries the entity through the world, as akari:rootMotion says.
    var travels = false
    /// Whether its last key is its first one again, so that it plays around without a seam.
    var meets = false
    /// The clip that moves the joints this one leaves out, or nothing when they rest.
    var under: [Clip] = []

    var length: Double
    {
      times.last ?? 0
    }
  }

  /// A garment of the cloth panel that swings on a character's bones, with the first row riding the joints above it.
  struct Cloth
  {
    var columns: Int
    var rows: Int
    /// The skeleton joint at each point of the garment, a row at a time from where it is held.
    var joints: [Int]
    /// The joints it rests on, each one a capsule from the joint to its first child.
    var colliders: [(joint: Int, end: Int?, radius: Double)]
    /// The fabric it is made of, and what pulls it down and blows it about.
    var settings: Kraken.Cloth.Settings
  }

  /// Chains of joints that swing on their own behind the clip, like tails, robes and braids. Each one hangs from its
  /// root joint down through every child and is kept out of the body's capsules.
  struct Chains
  {
    var roots: [Int]
    /// How each chain swings: damping, stiffness, radius, limit angle in degrees, and how much of the rig's own
    /// movement through the world it ignores, both in position and in rotation.
    var settings: [Settings]
    /// The joints the chains slide off, each one a capsule from the joint to its first child.
    var colliders: [(joint: Int, end: Int?, radius: Double)]
    /// More roots swung in a chain, such as the other strands of a cape or a skirt.
    var strands: [(chain: Int, joint: Int)] = []
    /// Pairs of joints of a chain that are held at the distance apart they stand at rest.
    var links: [(chain: Int, first: Int, second: Int)] = []
    /// Spheres that only one chain feels, each riding a joint at an offset. A wide one inside the chest keeps a cape
    /// behind the back, however fast the body moves through it.
    var guards: [(chain: Int, joint: Int, offset: SIMD3<Double>, radius: Double)] = []
    /// Pairs of the capsules that a cloth hanging around them never lets out, such as the legs under a robe.
    var spans: [Span] = []
    /// The chains that only their own guards hold off the body, such as hair beside a neck, where a capsule as wide as
    /// the armor would push it away.
    var free: Set<Int> = []
    /// The chains that lie on the outside of a cloth hung around the body, such as the loose end of a belt on a skirt.
    var overlays: Set<Int> = []

    /// Two limbs side by side, each running from a joint to its first child.
    struct Span
    {
      var first: Int
      var firstEnd: Int
      var second: Int
      var secondEnd: Int
      var radius: Double
    }

    struct Settings
    {
      var damping = 0.1
      var stiffness = 0.05
      var radius = 0.03
      var limitAngle = 0.0
      var worldDampingLocation = 0.8
      var worldDampingRotation = 0.8
      /// How much of a deep lean the chain leaves out, from 0 to 1. A cape at 0 sticks out behind a body that crouches,
      /// the way its clip holds it, and one at 1 hangs straight down from the shoulders.
      var hang = 0.0
    }
  }

  /// A usd skel rig the game poses each frame, along with the meshes it skins.
  struct Rig
  {
    var skeleton: String
    /// The skel root it belongs to, which is the character as others name it.
    var character: String
    /// The entity that carries the rig around, or nil for a rig that stays where the stage has it.
    var mover: String?
    /// The skeleton's world matrix inside its mover's matrix, or in the world when nothing carries it.
    var offset: Matrix
    /// The skeleton's world matrix as the game started, where it stays until its mover first moves.
    var world: Matrix
    var names: [String]
    var parents: [Int]
    var rest: [Joint]
    /// The inverse of each joint's bind matrix, which takes skeleton space into the joint's space.
    var inverseBinds: [Matrix]
    var meshes: [String]
    var clips: [String: Clip]
    /// The joints whose world positions a script reads, keyed by their last name.
    var sockets: [String: Int]
    /// Half the size of the piece that each joint carries, for something that breaks. Empty for any other rig.
    var pieces: [SIMD3<Double>] = []
    var cloth: Cloth?
    var chains: Chains?
    /// Whether its feet are held to the ground they stand on.
    var plantsFeet = true
    /// The clip the stage binds to the skeleton, which the game starts in.
    var bound: String?
    /// The number of meters in a stage unit, for the cloth's gravity and wind.
    var metersPerUnit: Double
  }

  /// Reads the rig of a skeleton prim, or returns nil when it skins nothing.
  nonisolated static func rig(_ skeleton: UsdPrim,
                              stage: UsdStage,
                              movers: [String],
                              cache: inout Pixar.UsdGeomXformCache,
                              time: Usd.TimeCode) -> Rig?
  {
    let path = skeleton.path.string
    let names = strings(skeleton, "joints")
    guard !names.isEmpty else { return nil }

    // A joint's parent is the joint whose path its own path extends by one name.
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

    let binds = matrices(skeleton, "bindTransforms", time)
    let rests = matrices(skeleton, "restTransforms", time)
    guard binds.count == names.count else { return nil }

    // The rig skins the meshes under its skel root that bind to it, or every skinned mesh there when it is the only
    // skeleton.
    var root = skeleton.GetParent()
    while root.isValid, root.typeName.string != "SkelRoot"
    {
      root = root.GetParent()
    }
    guard root.isValid
    else
    {
      // A type written over a referenced skel root, like def Xform, hides it, and the rig would sit still and unseen.
      Console.warn("the game can't pose \(path), it isn't under a SkelRoot")
      return nil
    }

    let meshes = skinned(under: root,
                         skeleton: path,
                         stage: stage)
    guard !meshes.isEmpty else { return nil }

    var clips: [String: Clip] = [:]
    var unders: [String: String] = [:]
    var seconds = stage.GetTimeCodesPerSecond()
    if seconds <= 0 { seconds = 24 }
    func gather(_ prim: UsdPrim)
    {
      for child in prim.children where child.isActive
      {
        if child.typeName.string == "SkelAnimation",
           child.name.string != Kraken.Animation.previewName,
           let found = clip(child,
                            joints: index,
                            secondsPerCode: 1 / seconds)
        {
          clips[child.name.string] = found
          unders[child.name.string] = under(child)?.name.string
        }
        gather(child)
      }
    }
    gather(root)
    let alone = clips
    for (name, under) in unders
    {
      clips[name]?.under = alone[under].map { [$0] } ?? []
    }

    // A previewed clip plays as the clip that the preview copies.
    let bound = Kraken.Animation.bound(stage, skeleton: skeleton)
      .flatMap { stage.GetPrimAtPath(Sdf.Path($0)).isValid ? stage.GetPrimAtPath(Sdf.Path($0)).name.string : nil }

    var sockets: [String: Int] = [:]
    for socket in strings(skeleton, "akari:game:sockets")
    {
      if let i = names.firstIndex(where: { $0 == socket || $0.hasSuffix("/" + socket) }) { sockets[socket] = i }
    }

    let world = cache.GetLocalToWorldTransform(skeleton).simd
    let mover = movers.last { isAncestor($0, of: path) }
    var offset = world
    if let mover
    {
      let carrier = stage.GetPrimAtPath(Sdf.Path(mover))
      if carrier.isValid
      {
        offset = local(world,
                       in: cache.GetLocalToWorldTransform(carrier).simd)
      }
    }

    return Rig(skeleton: path,
               character: root.path.string,
               mover: mover,
               offset: offset,
               world: world,
               names: names,
               parents: parents,
               rest: rests.count == names.count ? rests.map(joint) : binds.enumerated().map
               { i, bind in
                 // With no rest pose, the bind pose stands in, taken back into each parent's space.
                 joint(parents[i] < 0 ? bind : local(bind, in: binds[parents[i]]))
               },
               inverseBinds: binds.map { gf($0).GetInverse().simd },
               meshes: meshes,
               clips: clips,
               sockets: sockets,
               pieces: pieces(skeleton,
                              count: names.count),
               cloth: cloth(skeleton,
                            stage: stage,
                            names: names,
                            parents: parents),
               chains: chains(skeleton,
                              names: names,
                              parents: parents),
               plantsFeet: skeleton.akari.plantsFeet ?? true,
               bound: bound,
               metersPerUnit: UsdGeom.getMetersPerUnit(for: stage))
  }

  /// Returns the meshes under `root` that the skeleton at `skeleton` skins.
  nonisolated static func skinned(under root: UsdPrim,
                                  skeleton: String,
                                  stage: UsdStage) -> [String]
  {
    let binding = Tf.Token("skel:skeleton")
    let indices = Tf.Token("primvars:skel:jointIndices")
    var meshes: [String] = []
    var others = false

    func visit(_ prim: UsdPrim,
               bound: String?)
    {
      let target = prim.GetRelationship(binding).targets.first?.string ?? bound
      if prim.typeName.string == "Skeleton", prim.path.string != skeleton { others = true }
      if prim.typeName.string == "Mesh" || prim.isA(.basisCurves),
         prim.hasAttribute(named: indices),
         target == skeleton
         || target == nil
      {
        meshes.append(prim.path.string)
      }

      for child in prim.children where child.isActive
      {
        visit(child,
              bound: target)
      }
    }

    visit(root,
          bound: nil)

    // A mesh that names no skeleton belongs to this one only when the skel root holds no other skeleton.
    if others
    {
      return meshes.filter
      { path in
        var prim = stage.GetPrimAtPath(Sdf.Path(path))
        while prim.isValid
        {
          if let target = prim.GetRelationship(binding).targets.first { return target.string == skeleton }
          prim = prim.GetParent()
        }
        return false
      }
    }

    return meshes
  }

  /// Returns the clip that moves the joints a clip leaves out, which akari:under names beside it.
  nonisolated static func under(_ clip: UsdPrim) -> UsdPrim?
  {
    guard let name = clip.akari.under, !name.isEmpty else { return nil }

    let under = clip.GetParent().GetChild(Tf.Token(name))
    return under.isValid && under.path != clip.path ? under : nil
  }

  /// Reads a skel animation's keys, or returns nil when it drives none of the skeleton's joints.
  private nonisolated static func clip(_ prim: UsdPrim,
                                       joints index: [String: Int],
                                       secondsPerCode: Double) -> Clip?
  {
    let names = strings(prim, "joints")
    let driven = names.map { index[$0] ?? -1 }
    guard driven.contains(where: { $0 >= 0 }) else { return nil }

    let translations = prim.attribute(named: "translations")
    let rotations = prim.attribute(named: "rotations")
    let scales = prim.attribute(named: "scales")

    // Every key of any channel is a key of the clip. The channels without a key there are read between their own keys.
    var codes = Set<Double>()
    for attribute in [
      translations,
      rotations,
      scales,
    ]
    {
      if let attribute { codes.formUnion(Array(Pixar.HdAkariTimeSamples(attribute))) }
    }
    var sorted = codes.sorted()
    if sorted.isEmpty { sorted = [.nan] }

    let first = sorted[0].isNaN ? 0 : sorted[0]
    var clip = Clip()
    clip.joints = driven
    for code in sorted
    {
      let t = translations.map { Array(Pixar.HdAkariArrayNumbers($0, code)) } ?? []
      let r = rotations.map { Array(Pixar.HdAkariArrayNumbers($0, code)) } ?? []
      let s = scales.map { Array(Pixar.HdAkariArrayNumbers($0, code)) } ?? []

      var pose = [Joint](repeating: Joint(),
                         count: names.count)
      for j in 0 ..< names.count
      {
        if t.count >= (j + 1) * 3 { pose[j].translation = SIMD3(t[j * 3], t[j * 3 + 1], t[j * 3 + 2]) }
        if r.count >= (j + 1) * 4
        {
          pose[j].rotation = normalized(SIMD4(r[j * 4],
                                              r[j * 4 + 1],
                                              r[j * 4 + 2],
                                              r[j * 4 + 3]))
        }
        if s.count >= (j + 1) * 3 { pose[j].scale = SIMD3(s[j * 3], s[j * 3 + 1], s[j * 3 + 2]) }
      }

      clip.times.append(code.isNaN ? 0 : (code - first) * secondsPerCode)
      clip.keys.append(pose)
    }

    clip.travels = prim.akari.rootMotion ?? false
    if let first = clip.keys.first, let last = clip.keys.last
    {
      clip.meets = zip(first, last).allSatisfy
      {
        abs(($0.rotation * $1.rotation).sum()) > 0.9995
          && Akari.Math.length($0.translation - $1.translation) < 0.01 * max(Akari.Math.length($0.translation), 1e-3)
      }
    }

    // Events are authored as a start and an end in seconds from the clip's first key.
    let prefix = "akari:clip:"
    for attribute in prim.GetAuthoredAttributes()
    {
      let name = attribute.name.string
      guard name.hasPrefix(prefix) else { continue }

      var value = Pixar.VtValue()
      var numbers = [Double](repeating: .nan,
                             count: 3)
      guard attribute.Get(&value, Pixar.UsdTimeCode.Default()),
            Pixar.HdAkariValueNumbers(value, &numbers) >= 2,
            numbers[0] <= numbers[1]
      else { continue }

      clip.events[String(name.dropFirst(prefix.count))] = numbers[0] ... numbers[1]
    }

    return clip
  }

  /// Reads the garment that hangs on a skeleton's bones, as the cloth panel put it there.
  private nonisolated static func cloth(_ skeleton: UsdPrim,
                                        stage: UsdStage,
                                        names: [String],
                                        parents: [Int]) -> Cloth?
  {
    let kept = skeleton.akari.cloth
    guard let bones: Vt.TokenArray = kept.bones,
          let columns = (kept.columns as Int32?).map(Int.init),
          let garment = kept.garment.first
    else { return nil }

    let joints = bones.compactMap { bone in names.firstIndex { $0.hasSuffix("/" + bone.string) } }
    let rows = joints.count / max(columns, 1)
    guard columns >= 2, rows >= 2, joints.count == bones.count, joints.count == columns * rows else { return nil }

    let prim = stage.GetPrimAtPath(garment)
    guard prim.isValid else { return nil }

    return Cloth(columns: columns,
                 rows: rows,
                 joints: joints,
                 colliders: colliders(skeleton,
                                      names: names,
                                      parents: parents),
                 settings: Kraken.Cloth.Settings(of: prim))
  }

  /// Reads the parts of the body that cloth and chains slide off, from akari:kawaii:colliders and akari:kawaii:radii.
  private nonisolated static func colliders(_ skeleton: UsdPrim,
                                            names: [String],
                                            parents: [Int]) -> [(joint: Int, end: Int?, radius: Double)]
  {
    let radii = skeleton.attribute(named: "akari:kawaii:radii")
      .map { Array(Pixar.HdAkariArrayNumbers($0, .nan)) } ?? []
    return zip(strings(skeleton, "akari:kawaii:colliders"), radii).compactMap
    { name, radius in
      guard let joint = names.firstIndex(where: { $0 == name || $0.hasSuffix("/" + name) }) else { return nil }

      return (joint, parents.firstIndex(of: joint), radius)
    }
  }

  /// Reads the swinging chains a skeleton names in akari:kawaii:roots, with six numbers of akari:kawaii:settings each,
  /// sliding off the capsules of akari:kawaii:colliders sized by akari:kawaii:radii.
  nonisolated static func chains(_ skeleton: UsdPrim,
                                 names: [String],
                                 parents: [Int]) -> Chains?
  {
    func find(_ name: String) -> Int?
    {
      names.firstIndex { $0 == name || $0.hasSuffix("/" + name) }
    }

    let roots = strings(skeleton, "akari:kawaii:roots").compactMap(find)
    guard !roots.isEmpty else { return nil }

    func numbers(_ name: String) -> [Double]
    {
      skeleton.attribute(named: name).map { Array(Pixar.HdAkariArrayNumbers($0, .nan)) } ?? []
    }

    let given = numbers("akari:kawaii:settings")
    let hangs = numbers("akari:kawaii:hang")
    let settings = roots.indices.map
    { i -> Chains.Settings in
      let hang = i < hangs.count ? hangs[i] : 0
      guard given.count >= (i + 1) * 6 else { return Chains.Settings(hang: hang) }

      let s = given[(i * 6) ..< (i * 6 + 6)].map(\.self)
      return Chains.Settings(damping: s[0],
                             stiffness: s[1],
                             radius: s[2],
                             limitAngle: s[3],
                             worldDampingLocation: s[4],
                             worldDampingRotation: s[5],
                             hang: hang)
    }

    let colliders = colliders(skeleton,
                              names: names,
                              parents: parents)

    // Both limbs of a pair are as thick as their two capsules on average.
    let spanned = strings(skeleton, "akari:kawaii:spans").map(find)
    let spans = stride(from: 0,
                       to: spanned.count - 1,
                       by: 2).compactMap
    { i -> Chains.Span? in
      guard let first = colliders.first(where: { $0.joint == spanned[i] }),
            let second = colliders.first(where: { $0.joint == spanned[i + 1] }),
            let firstEnd = first.end,
            let secondEnd = second.end
      else { return nil }

      return Chains.Span(first: first.joint,
                         firstEnd: firstEnd,
                         second: second.joint,
                         secondEnd: secondEnd,
                         radius: (first.radius + second.radius) / 2)
    }

    // Read the other strands and the joints held apart, each naming its chain by index.
    let strandChains = numbers("akari:kawaii:strandChains")
    var strands: [(chain: Int, joint: Int)] = []
    for (i, name) in strings(skeleton, "akari:kawaii:strands").enumerated()
    {
      guard let joint = find(name), i < strandChains.count else { continue }

      strands.append((Int(strandChains[i]), joint))
    }
    let linked = strings(skeleton, "akari:kawaii:links").map(find)
    let linkChains = numbers("akari:kawaii:linkChains")
    var links: [(chain: Int, first: Int, second: Int)] = []
    for (i, chain) in linkChains.enumerated() where i * 2 + 1 < linked.count
    {
      guard let first = linked[i * 2], let second = linked[i * 2 + 1] else { continue }

      links.append((Int(chain), first, second))
    }

    // Each guard is a place in its joint's space and a radius.
    let guardChains = numbers("akari:kawaii:guardChains")
    let spheres = Kraken.SceneEdit.vectors(numbers("akari:kawaii:guardSpheres"),
                                           as: SIMD4<Double>.self)
    var guards: [(chain: Int, joint: Int, offset: SIMD3<Double>, radius: Double)] = []
    for (i, name) in strings(skeleton, "akari:kawaii:guards").enumerated()
    {
      guard let joint = find(name),
            i < guardChains.count,
            i < spheres.count
      else { continue }

      let sphere = spheres[i]
      guards.append((Int(guardChains[i]),
                     joint,
                     SIMD3(sphere.x, sphere.y, sphere.z),
                     sphere.w))
    }

    return Chains(roots: roots,
                  settings: settings,
                  colliders: colliders,
                  strands: strands,
                  links: links,
                  guards: guards,
                  spans: spans,
                  free: Set(numbers("akari:kawaii:freeChains").map { Int($0) }),
                  overlays: Set(numbers("akari:kawaii:overlays").map { Int($0) }))
  }

  /// Returns half the size of the piece that each joint carries, or nothing for a rig that doesn't break.
  private nonisolated static func pieces(_ skeleton: UsdPrim,
                                         count: Int) -> [SIMD3<Double>]
  {
    guard let attribute = skeleton.attribute(named: "akari:game:pieces") else { return [] }

    let numbers = Array(Pixar.HdAkariArrayNumbers(attribute, 0))
    guard numbers.count == count * 3 else { return [] }

    return (0 ..< count).map { SIMD3(numbers[$0 * 3], numbers[$0 * 3 + 1], numbers[$0 * 3 + 2]) }
  }

  private nonisolated static func strings(_ prim: UsdPrim,
                                          _ name: String) -> [String]
  {
    guard let attribute = prim.attribute(named: name) else { return [] }

    return Pixar.HdAkariArrayStrings(attribute).map { String($0) }
  }

  private nonisolated static func matrices(_ prim: UsdPrim,
                                           _ name: String,
                                           _ time: Usd.TimeCode) -> [Matrix]
  {
    guard let attribute = prim.attribute(named: name) else { return [] }

    let numbers = Array(Pixar.HdAkariArrayNumbers(attribute, time.GetValue()))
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

  // MARK: joints

  /// Returns a joint's translation, rotation and scale from its local matrix.
  nonisolated static func joint(_ m: Matrix) -> Joint
  {
    let s = scale(m)
    let x = row(m, 0) / max(s.x, 1e-12)
    let y = row(m, 1) / max(s.y, 1e-12)
    let z = row(m, 2) / max(s.z, 1e-12)
    return Joint(translation: row(m, 3),
                 rotation: quaternion(x: x,
                                      y: y,
                                      z: z),
                 scale: s)
  }

  /// Returns a joint's local matrix, row major with its axes in the first three rows like usd's.
  nonisolated static func matrix(_ joint: Joint) -> Matrix
  {
    let axes = rows(joint.rotation)
    return matrix(x: axes.x * joint.scale.x,
                  y: axes.y * joint.scale.y,
                  z: axes.z * joint.scale.z,
                  origin: joint.translation)
  }

  /// Returns the axes a quaternion turns x, y and z onto, which are the rows of its matrix.
  nonisolated static func rows(_ q: SIMD4<Double>) -> (x: SIMD3<Double>, y: SIMD3<Double>, z: SIMD3<Double>)
  {
    let (x, y, z, w) = (q.x, q.y, q.z, q.w)
    return (SIMD3(1 - 2 * (y * y + z * z), 2 * (x * y + z * w), 2 * (x * z - y * w)),
            SIMD3(2 * (x * y - z * w), 1 - 2 * (x * x + z * z), 2 * (y * z + x * w)),
            SIMD3(2 * (x * z + y * w), 2 * (y * z - x * w), 1 - 2 * (x * x + y * y)))
  }

  /// Returns the quaternion that turns x, y and z onto three orthonormal axes.
  nonisolated static func quaternion(x: SIMD3<Double>,
                                     y: SIMD3<Double>,
                                     z: SIMD3<Double>) -> SIMD4<Double>
  {
    // The rows hold where each axis goes, which is the transpose of the column matrix the usual formulas expect.
    let trace = x.x + y.y + z.z
    var q: SIMD4<Double>
    if trace > 0
    {
      let s = 0.5 / (trace + 1).squareRoot()
      q = SIMD4((y.z - z.y) * s,
                (z.x - x.z) * s,
                (x.y - y.x) * s,
                0.25 / s)
    }
    else if x.x > y.y, x.x > z.z
    {
      let s = 2 * (1 + x.x - y.y - z.z).squareRoot()
      q = SIMD4(0.25 * s,
                (y.x + x.y) / s,
                (z.x + x.z) / s,
                (y.z - z.y) / s)
    }
    else if y.y > z.z
    {
      let s = 2 * (1 + y.y - x.x - z.z).squareRoot()
      q = SIMD4((y.x + x.y) / s,
                0.25 * s,
                (z.y + y.z) / s,
                (z.x - x.z) / s)
    }
    else
    {
      let s = 2 * (1 + z.z - x.x - y.y).squareRoot()
      q = SIMD4((z.x + x.z) / s,
                (z.y + y.z) / s,
                0.25 * s,
                (x.y - y.x) / s)
    }

    return normalized(q)
  }

  /// Returns the rotation that turns by `b` and then by `a`.
  nonisolated static func product(_ a: SIMD4<Double>,
                                  _ b: SIMD4<Double>) -> SIMD4<Double>
  {
    let u = SIMD3(a.x, a.y, a.z)
    let v = SIMD3(b.x, b.y, b.z)
    return SIMD4(v * a.w + u * b.w + Akari.Math.cross(u, v),
                 a.w * b.w - Akari.Math.dot(u, v))
  }

  /// Returns a direction turned by a unit quaternion.
  nonisolated static func turned(_ v: SIMD3<Double>,
                                 by q: SIMD4<Double>) -> SIMD3<Double>
  {
    let u = SIMD3(q.x, q.y, q.z)
    let t = Akari.Math.cross(u, v) * 2
    return v + t * q.w + Akari.Math.cross(u, t)
  }

  nonisolated static func normalized(_ q: SIMD4<Double>) -> SIMD4<Double>
  {
    let length = (q * q).sum().squareRoot()
    return length > 1e-12 ? q / length : SIMD4(0, 0, 0, 1)
  }

  /// Returns the joint part way from `a` to `b` on a curve that comes from `before` and goes on to `after`.
  nonisolated static func curve(_ before: Joint,
                                _ a: Joint,
                                _ b: Joint,
                                _ after: Joint,
                                _ t: Double) -> Joint
  {
    func near(_ q: SIMD4<Double>) -> SIMD4<Double>
    {
      (a.rotation * q).sum() < 0 ? -q : q
    }
    let t2 = t * t
    let t3 = t2 * t
    let shares = SIMD4(-0.5 * t3 + t2 - 0.5 * t,
                       1.5 * t3 - 2.5 * t2 + 1,
                       -1.5 * t3 + 2 * t2 + 0.5 * t,
                       0.5 * t3 - 0.5 * t2)
    let place = before.translation * shares.x + a.translation * shares.y + b.translation * shares.z + after.translation * shares.w
    let turn = near(before.rotation) * shares.x + a.rotation * shares.y + near(b.rotation) * shares.z + near(after.rotation) * shares.w
    return Joint(translation: place,
                 rotation: normalized(turn),
                 scale: a.scale + (b.scale - a.scale) * t)
  }

  /// Returns the joint part way from `a` to `b`, with the rotation taking the shorter way round.
  nonisolated static func mix(_ a: Joint,
                              _ b: Joint,
                              _ t: Double) -> Joint
  {
    let other = (a.rotation * b.rotation).sum() < 0 ? -b.rotation : b.rotation
    return Joint(translation: a.translation + (b.translation - a.translation) * t,
                 rotation: normalized(a.rotation + (other - a.rotation) * t),
                 scale: a.scale + (b.scale - a.scale) * t)
  }
}
