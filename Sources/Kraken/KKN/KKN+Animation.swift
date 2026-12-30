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

extension Kraken
{
  /// The usd skel characters of a stage, the clips each one carries, and the clip each one plays.
  enum Animation
  {
    /// A named stretch of a clip, like the frames in which an attack can hit.
    struct Moment: Equatable, Hashable
    {
      var name: String
      /// The start, in seconds from the clip's first key.
      var start: Double
      var end: Double
    }

    /// One skel animation of a character.
    struct Clip: Equatable, Hashable
    {
      var path: String
      var name: String
      /// The first and last time codes that the clip keys.
      var start: Double
      var end: Double
      var keys: Int
      /// The number of joints the clip drives.
      var joints: Int
      var moments: [Moment]

      /// Returns how long the clip plays at the stage rate.
      func seconds(_ timeCodesPerSecond: Double) -> Double
      {
        (end - start) / max(timeCodesPerSecond, 1)
      }
    }

    /// A chain of joints that kawaii physics swings, named by its first root. It records how many strands the chain has
    /// and how it swings: damping, stiffness, radius, limit angle in degrees, how much of the rig's own movement
    /// through the world it ignores, both in position and in rotation, and how much of a deep lean it leaves out.
    struct Chain: Equatable, Hashable
    {
      var root: String
      var strands: Int
      var settings: [Double]
      /// The name the list shows: the mesh the chain was added for, or its root joint when it names none.
      var label: String = ""
      /// Whether the strands hold on to the ones beside them, the way a cape or a skirt is one piece of cloth.
      var isLinked = false

      var title: String
      {
        label.isEmpty ? root : label
      }

      static let names = [
        "Damping",
        "Stiffness",
        "Radius",
        "Limit Angle",
        "World Damping",
        "World Turn Damping",
        "Hang When Leaning",
      ]

      /// How a chain swings until its settings are changed, in the order of `names`.
      static let standard = [
        0.1,
        0.05,
        0.03,
        0,
        0.8,
        0.8,
        0,
      ]
    }

    /// A skel root, its skeleton, and every clip under it.
    struct Character: Equatable
    {
      var root: String
      var skeleton: String
      var joints: [String]
      var clips: [Clip]
      /// The clip the skeleton plays now, or nil when it holds its rest pose.
      var bound: String?
      var timeCodesPerSecond: Double
      /// The chains that kawaii physics swings on the character while a game runs.
      var chains: [Chain] = []

      var name: String
      {
        String(root.split(separator: "/").last ?? "")
      }
    }

    /// Returns what to call a character. A rig inside a prim of its own goes by the name of that prim, and one that
    /// shares its name with others has the prim above in front.
    nonisolated static func title(of path: String,
                                  besides others: [String] = []) -> String
    {
      func own(_ path: String) -> [String]
      {
        let names = path.split(separator: "/").map(String.init)
        return names.count > 1 && names.last == "Rig" ? names.dropLast() : names
      }

      let names = own(path)
      let rivals = others.filter { $0 != path }.map(own)
      let count = (1 ... max(names.count, 1)).first
      { count in
        !rivals.contains { $0.suffix(count) == names.suffix(count) }
      }
      return names.suffix(count ?? names.count).joined(separator: "/")
    }

    nonisolated static let animationSource = Tf.Token("skel:animationSource")

    /// Gives a skeleton the relationship to the motion it plays. Usd ignores it on a prim without the skel schema.
    nonisolated static func bindMotion(_ prim: UsdPrim) -> UsdRelationship
    {
      _ = prim.AddAppliedSchema(Tf.Token("SkelBindingAPI"))
      return prim.CreateRelationship(animationSource, false)
    }

    /// Returns the path of every character on the stage, meaning every skel root with a skeleton in it.
    nonisolated static func roots(_ stage: UsdStage) -> [String]
    {
      var found: [String] = []
      func look(_ prim: UsdPrim)
      {
        for child in prim.children where child.isActive
        {
          if child.typeName.string == "SkelRoot", first(under: child, typed: "Skeleton") != nil
          {
            found.append(child.path.string)
          }
          else
          {
            look(child)
          }
        }
      }
      look(stage.GetPseudoRoot())
      return found
    }

    /// Returns one of each different character among `roots`. Flames and sparks are rigged too, but their bones all
    /// hang side by side, and a crowd made of one character counts once.
    nonisolated static func cast(_ stage: UsdStage,
                                 of roots: [String]) -> [String]
    {
      var seen = Set<[String]>()
      return roots.filter
      { root in
        guard let skeleton = first(under: stage.GetPrimAtPath(Sdf.Path(root)),
                                   typed: "Skeleton") else { return false }

        let joints = Posing.strings(skeleton, "joints")
        let isBody = joints.contains { $0.split(separator: "/").count > 3 }
        return isBody && seen.insert(joints).inserted
      }
    }

    /// Returns the character a prim belongs to, whether the prim is inside it or is a group holding one.
    nonisolated static func character(_ stage: UsdStage,
                                      at path: String) -> Character?
    {
      let prim = stage.GetPrimAtPath(Sdf.Path(path))
      guard prim.isValid else { return nil }

      // A part of the character climbs up to its skel root, while a group above one looks down for the first skel root.
      var root = prim
      while root.isValid, root.typeName.string != "SkelRoot"
      {
        root = root.GetParent()
      }
      if !root.isValid { root = first(under: prim, typed: "SkelRoot") ?? root }
      guard root.isValid, let skeleton = first(under: root, typed: "Skeleton") else { return nil }

      var rate = stage.GetTimeCodesPerSecond()
      if rate <= 0 { rate = 24 }

      var clips: [Clip] = []
      gather(root, into: &clips)

      let bound = bound(stage, skeleton: skeleton)
      return Character(root: root.path.string,
                       skeleton: skeleton.path.string,
                       joints: strings(skeleton, "joints"),
                       clips: clips.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending },
                       bound: bound,
                       timeCodesPerSecond: rate,
                       chains: chains(skeleton))
    }

    /// Returns the kawaii chains a skeleton carries, read from what the animation tab or the asset itself wrote on it.
    private nonisolated static func chains(_ skeleton: UsdPrim) -> [Chain]
    {
      let roots = strings(skeleton, "akari:kawaii:roots")
      let settings = skeleton.attribute(named: "akari:kawaii:settings").map { Array(Pixar.HdAkariArrayNumbers($0, .nan)) } ?? []
      let owners = skeleton.attribute(named: "akari:kawaii:strandChains").map { Array(Pixar.HdAkariArrayNumbers($0, .nan)) } ?? []
      let hangs = skeleton.attribute(named: "akari:kawaii:hang").map { Array(Pixar.HdAkariArrayNumbers($0, .nan)) } ?? []
      let labels = strings(skeleton, "akari:kawaii:labels")
      let linked = skeleton.attribute(named: "akari:kawaii:linkChains").map { Array(Pixar.HdAkariArrayNumbers($0, .nan)) } ?? []
      return roots.enumerated().map
      { i, root in
        let given = settings.count >= (i + 1) * 6 ? Array(settings[(i * 6) ..< (i * 6 + 6)]) : Array(Chain.standard.prefix(6))
        return Chain(root: root.split(separator: "/").last.map(String.init) ?? root,
                     strands: 1 + owners.count(where: { Int($0) == i }),
                     settings: given + [i < hangs.count ? hangs[i] : 0],
                     label: i < labels.count ? labels[i] : "",
                     isLinked: linked.contains { Int($0) == i })
      }
    }

    /// Writes how one chain swings. The game reads it the next time it builds the rig.
    nonisolated static func setChain(_ stage: UsdStage,
                                     skeleton: String,
                                     index: Int,
                                     settings: [Double])
    {
      let prim = stage.GetPrimAtPath(Sdf.Path(skeleton))
      guard prim.isValid, let attribute = prim.attribute(named: "akari:kawaii:settings") else { return }

      var all = Array(Pixar.HdAkariArrayNumbers(attribute, .nan))
      guard all.count >= (index + 1) * 6, settings.count == 7 else { return }

      all.replaceSubrange((index * 6) ..< (index * 6 + 6), with: settings.prefix(6))
      let array: Pixar.VtDoubleArray = all.withUnsafeBufferPointer { Overlay.vtArray($0.baseAddress, $0.count) }
      _ = attribute.Set(array, Pixar.UsdTimeCode.Default())

      Kraken.Animation.setHang(prim, chain: index, settings[6])
    }

    /// The session-only clip a character plays while clips are previewed. It is a copy of the picked clip.
    nonisolated static let previewName = "ClipPreview"
    /// Records which clip the preview holds a copy of.
    nonisolated static let previewOf = Tf.Token("akari:previewOf")

    /// Plays a clip on the character in the session layer, so that the scene on disk only changes when the clip is
    /// kept. The skeleton stays bound to one preview clip in the session layer, and the picked clip is copied into it.
    /// Pointing the skeleton at another clip would resync the character and rebuild every skinned mesh, which is a long
    /// stall on each switch for a heavy character.
    nonisolated static func preview(_ stage: UsdStage,
                                    skeleton: String,
                                    clip: String)
    {
      let source = stage.GetPrimAtPath(Sdf.Path(clip))
      let skeletonPrim = stage.GetPrimAtPath(Sdf.Path(skeleton))
      guard source.isValid, skeletonPrim.isValid else { return }

      let path = Sdf.Path(preview(of: skeleton))
      Kraken.Authoring.inSession(stage)
      {
        var prim = stage.GetPrimAtPath(path)
        if !prim.isValid
          || prim.typeName.string != "SkelAnimation"
        {
          prim = stage.DefinePrim(path, Tf.Token("SkelAnimation"))
        }
        _ = Pixar.HdAkariCopySkelAnimation(source, prim)
        if let attribute = prim.attribute(named: previewOf) ?? prim.createAttribute(name: previewOf,
                                                                                    typeName: .string,
                                                                                    custom: true)
        {
          attribute.set(clip)
        }

        // The binding changes only the first time. After that, only the copied joints change.
        if skeletonPrim.GetRelationship(animationSource).targets.first != path
        {
          bind(stage,
               skeleton: skeleton,
               clip: path.string)
        }
      }
    }

    /// Returns where a skeleton's preview clip lives, which is beside the skeleton under the skel root.
    nonisolated static func preview(of skeleton: String) -> String
    {
      let parent = skeleton.lastIndex(of: "/").map { String(skeleton[..<$0]) } ?? ""
      return parent + "/" + previewName
    }

    /// Returns the clip a skeleton plays. When it plays the preview, this is the clip the preview copies.
    nonisolated static func bound(_ stage: UsdStage,
                                  skeleton: UsdPrim) -> String?
    {
      guard let path = skeleton.GetRelationship(animationSource).targets.first else { return nil }

      let prim = stage.GetPrimAtPath(path)
      if prim.isValid, prim.name.string == previewName, let of = strings(prim, previewOf.string).first, !of.isEmpty
      {
        return of
      }
      return path.string
    }

    /// Makes a clip the one the character starts in, written to the layer where edits currently go.
    nonisolated static func keep(_ stage: UsdStage,
                                 skeleton: String,
                                 clip: String)
    {
      bind(stage,
           skeleton: skeleton,
           clip: clip)

      // The session preview would hide the kept choice, so it is removed.
      Kraken.Authoring.inSession(stage)
      {
        var prim = stage.GetPrimAtPath(Sdf.Path(skeleton))
        if prim.isValid { _ = prim.RemoveProperty(animationSource) }
      }
    }

    /// Points the skeleton at the clip.
    private nonisolated static func bind(_ stage: UsdStage,
                                         skeleton: String,
                                         clip: String)
    {
      let prim = stage.GetPrimAtPath(Sdf.Path(skeleton))
      guard prim.isValid else { return }

      var relationship = prim.GetRelationship(animationSource)
      if !relationship.IsValid() { relationship = bindMotion(prim) }
      relationship.targets = [Sdf.Path(clip)]
    }

    /// Returns where a joint of the character that a prim belongs to stands in the world at `time`, in stage units,
    /// posed by the clip its skeleton plays. `name` is a joint's full path or its last name, and nil takes the first
    /// joint, which is the root.
    nonisolated static func joint(_ stage: UsdStage,
                                  at path: String,
                                  named name: String?,
                                  time: Double) -> (name: String, world: SIMD3<Double>)?
    {
      typealias Pose = Kraken.GameStage
      let prim = stage.GetPrimAtPath(Sdf.Path(path))
      guard prim.isValid else { return nil }

      var root = prim
      while root.isValid, root.typeName.string != "SkelRoot"
      {
        root = root.GetParent()
      }
      if !root.isValid { root = first(under: prim, typed: "SkelRoot") ?? root }
      guard root.isValid, let skeleton = first(under: root, typed: "Skeleton") else { return nil }

      let names = strings(skeleton, "joints")
      let found: Int? = if let name { names.firstIndex { $0 == name || $0.hasSuffix("/" + name) } }
      else { names.isEmpty ? nil : 0 }
      guard let picked = found else { return nil }

      // A joint's parent is the joint whose path its own path extends by one name.
      var index: [String: Int] = [:]
      for (i, joint) in names.enumerated()
      {
        index[joint] = i
      }
      func parent(_ i: Int) -> Int
      {
        guard let slash = names[i].lastIndex(of: "/") else { return -1 }

        return index[String(names[i][..<slash])] ?? -1
      }

      // The rest pose applies where the clip drives nothing. When there is no rest pose, the bind pose is taken into
      // each parent's space instead.
      let rests = matrices(skeleton, "restTransforms", .nan)
      let binds = rests.count == names.count ? [] : matrices(skeleton, "bindTransforms", .nan)
      func rest(_ i: Int) -> Pose.Matrix
      {
        if rests.count == names.count { return rests[i] }
        guard binds.count == names.count else { return Pose.matrix(Pose.Joint()) }

        let p = parent(i)
        return p < 0 ? binds[i] : Pose.local(binds[i], in: binds[p])
      }

      // Read the clip's joints in its own order, each with its translation, rotation and scale at `time`.
      var driven: [Int: Int] = [:]
      var t: [Double] = []
      var r: [Double] = []
      var s: [Double] = []
      if let source = skeleton.GetRelationship(animationSource).targets.first
      {
        let clip = stage.GetPrimAtPath(source)
        if clip.isValid
        {
          for (k, joint) in strings(clip, "joints").enumerated()
          {
            if let i = index[joint] { driven[i] = k }
          }
          t = clip.attribute(named: "translations").map { Array(Pixar.HdAkariArrayNumbers($0, time)) } ?? []
          r = clip.attribute(named: "rotations").map { Array(Pixar.HdAkariArrayNumbers($0, time)) } ?? []
          s = clip.attribute(named: "scales").map { Array(Pixar.HdAkariArrayNumbers($0, time)) } ?? []
        }
      }
      func local(_ i: Int) -> Pose.Matrix
      {
        guard let k = driven[i] else { return rest(i) }

        var joint = Pose.joint(rest(i))
        if t.count >= (k + 1) * 3 { joint.translation = SIMD3(t[k * 3], t[k * 3 + 1], t[k * 3 + 2]) }
        if r.count >= (k + 1) * 4
        {
          joint.rotation = Pose.normalized(SIMD4(r[k * 4],
                                                 r[k * 4 + 1],
                                                 r[k * 4 + 2],
                                                 r[k * 4 + 3]))
        }
        if s.count >= (k + 1) * 3 { joint.scale = SIMD3(s[k * 3], s[k * 3 + 1], s[k * 3 + 2]) }
        return Pose.matrix(joint)
      }

      // Walk up the chain to the root, then into the world space the skeleton stands in.
      var m = local(picked)
      var p = parent(picked)
      while p >= 0
      {
        m = Pose.multiply(m, local(p))
        p = parent(p)
      }
      var cache = Pixar.UsdGeomXformCache(Pixar.UsdTimeCode(time))
      m = Pose.multiply(m, cache.GetLocalToWorldTransform(skeleton).simd)
      return (names[picked], Pose.row(m, 3))
    }

    /// Returns an array of matrices at `time`. A nan time reads the default value.
    private nonisolated static func matrices(_ prim: UsdPrim,
                                             _ name: String,
                                             _ time: Double) -> [Kraken.GameStage.Matrix]
    {
      guard let attribute = prim.attribute(named: name) else { return [] }

      let numbers = Array(Pixar.HdAkariArrayNumbers(attribute, time))
      return stride(from: 0,
                    to: numbers.count - 15,
                    by: 16).map
      { i in
        var m = Kraken.GameStage.Matrix()
        for k in 0 ..< 16
        {
          m[k] = numbers[i + k]
        }
        return m
      }
    }

    /// Returns the first prim of a type at or below a prim, searching depth first.
    private nonisolated static func first(under prim: UsdPrim,
                                          typed type: String) -> UsdPrim?
    {
      if prim.typeName.string == type { return prim }

      for child in prim.children where child.isActive
      {
        if let found = first(under: child, typed: type) { return found }
      }

      return nil
    }

    /// Adds every skel animation below a prim. A character inside of another one keeps its clips to itself.
    private nonisolated static func gather(_ prim: UsdPrim,
                                           into clips: inout [Clip])
    {
      for child in prim.children where child.isActive && child.typeName.string != "SkelRoot"
      {
        // The preview is a copy of a clip, not a clip of its own.
        if child.typeName.string == "SkelAnimation", child.name.string != previewName { clips.append(clip(child)) }
        gather(child, into: &clips)
      }
    }

    /// Names a stretch of a clip, in seconds.
    nonisolated static func mark(_ clip: UsdPrim,
                                 _ name: String,
                                 _ span: ClosedRange<Double>)
    {
      _ = clip.createAttribute(name: Tf.Token("akari:clip:" + name),
                               typeName: Sdf.getValueType(for: .double2),
                               custom: true)?.Set(Pixar.GfVec2d(span.lowerBound, span.upperBound), Pixar.UsdTimeCode.Default())
    }

    /// Returns every time at which a clip holds a key, in order.
    nonisolated static func keyTimes(_ prim: UsdPrim) -> [Double]
    {
      var codes = Set<Double>()
      for name in [
        "translations",
        "rotations",
        "scales",
      ]
      {
        if let attribute = prim.attribute(named: name) { codes.formUnion(Array(Pixar.HdAkariTimeSamples(attribute))) }
      }
      return codes.sorted()
    }

    /// Reads a clip's key range and moments without reading its poses.
    private nonisolated static func clip(_ prim: UsdPrim) -> Clip
    {
      let sorted = keyTimes(prim)

      // Moments are authored as a start and an end in seconds from the first key.
      let prefix = "akari:clip:"
      var moments: [Moment] = []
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

        moments.append(Moment(name: String(name.dropFirst(prefix.count)),
                              start: numbers[0],
                              end: numbers[1]))
      }

      return Clip(path: prim.path.string,
                  name: prim.name.string,
                  start: sorted.first ?? 0,
                  end: sorted.last ?? 0,
                  keys: sorted.count,
                  joints: strings(prim, "joints").count,
                  moments: moments.sorted { $0.start < $1.start })
    }

    private nonisolated static func strings(_ prim: UsdPrim,
                                            _ name: String) -> [String]
    {
      guard let attribute = prim.attribute(named: name) else { return [] }

      return Pixar.HdAkariArrayStrings(attribute).map { String($0) }
    }
  }
}
