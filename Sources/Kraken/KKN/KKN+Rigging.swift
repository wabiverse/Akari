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
  /// Building a character out of a mesh: binding meshes to a skeleton, changing the skeleton's bones, and the weights
  /// that say which bones move which points. Everything is written to the layer being worked in, so undo takes it back.
  enum Rigging
  {
    typealias Pose = Kraken.GameStage
    typealias Matrix = Pose.Matrix

    nonisolated static let indicesName = "skel:jointIndices"
    nonisolated static let weightsName = "skel:jointWeights"
    nonisolated static let bindName = "primvars:skel:geomBindTransform"
    nonisolated static let skeletonName = Tf.Token("skel:skeleton")
    nonisolated static let jointsName = "skel:joints"

    // MARK: reading

    /// A mesh as its skeleton sees it, with its points where they stood when it was bound.
    struct Shape
    {
      var path: String
      var points: [SIMD3<Float>]
      var counts: [Int32]
      var indices: [Int32]
    }

    /// Returns where every joint stands in the skeleton's space when the skeleton is bound.
    nonisolated static func binds(_ rig: Posing.Rig) -> [Matrix]
    {
      rig.skeletonToBind.map { Pose.gf($0).GetInverse().simd }
    }

    /// Reads a mesh's points into the skeleton's space, through the transform it was bound with, or from where it
    /// stands in the world when it isn't bound yet.
    nonisolated static func shape(_ stage: UsdStage,
                                  mesh path: String,
                                  rig: Posing.Rig,
                                  time: Double) -> Shape?
    {
      let prim = stage.GetPrimAtPath(Sdf.Path(path))
      let mesh = Kraken.Modifiers.cage(stage, path, time)
      guard prim.isValid, mesh.valid, !mesh.points.isEmpty else { return nil }

      let toSkeleton: Matrix
      if isBound(prim)
      {
        toSkeleton = Posing.matrices(prim, bindName).first ?? Pose.identity
      }
      else
      {
        var cache = Pixar.UsdGeomXformCache(Pixar.UsdTimeCode(time))
        toSkeleton = Pose.local(cache.GetLocalToWorldTransform(prim).simd, in: rig.skeletonToWorld)
      }
      let points = stride(from: 0,
                          to: mesh.points.count - 2,
                          by: 3).map
      { i -> SIMD3<Float> in
        SIMD3<Float>(place(SIMD3(Double(mesh.points[i]),
                                 Double(mesh.points[i + 1]),
                                 Double(mesh.points[i + 2])),
                           toSkeleton))
      }
      return Shape(path: path,
                   points: points,
                   counts: mesh.counts,
                   indices: mesh.indices)
    }

    /// Returns a point taken through a matrix.
    nonisolated static func place(_ p: SIMD3<Double>,
                                  _ m: Matrix) -> SIMD3<Double>
    {
      Pose.row(m, 0) * p.x + Pose.row(m, 1) * p.y + Pose.row(m, 2) * p.z + Pose.row(m, 3)
    }

    /// Returns whether joints move a mesh.
    nonisolated static func isBound(_ prim: UsdPrim) -> Bool
    {
      prim.attribute(named: "primvars:" + indicesName)?.HasValue() ?? false
    }

    /// Returns the meshes on the stage that no skeleton moves, which can still be bound to one.
    nonisolated static func unbound(_ stage: UsdStage,
                                    limit: Int = 200) -> [String]
    {
      var found: [String] = []
      func look(_ prim: UsdPrim)
      {
        for child in prim.children where child.isActive && found.count < limit
        {
          guard !child.name.string.hasPrefix("__"), !child.isInstance else { continue }

          if child.typeName.string == "Mesh", !isBound(child) { found.append(child.path.string) }
          look(child)
        }
      }
      look(stage.GetPseudoRoot())
      return found
    }

    /// Reads a mesh's weights, by the skeleton's own order of joints, or nil when they don't fit its points.
    nonisolated static func weights(_ prim: UsdPrim,
                                    names: [String]) -> SkinWeights?
    {
      guard let indices = prim.attribute(named: "primvars:" + indicesName),
            let values = prim.attribute(named: "primvars:" + weightsName),
            let points = prim.attribute(named: "points")
      else { return nil }

      let joints = Array(Pixar.HdAkariArrayNumbers(indices, .nan)).map { Int($0) }
      let weights = Array(Pixar.HdAkariArrayNumbers(values, .nan)).map { Float($0) }
      let count = Array(Pixar.HdAkariArrayNumbers(points, .nan)).count / 3
      guard count > 0, !joints.isEmpty, joints.count == weights.count else { return nil }

      // A mesh may name its own order of joints, and a rigid one gives every point the same few.
      let own = Posing.strings(prim, jointsName)
      var index: [String: Int] = [:]
      for (i, name) in names.enumerated()
      {
        index[name] = i
      }
      let map = own.isEmpty ? Array(names.indices) : own.map { index[$0] ?? -1 }
      let rigid = Pixar.UsdGeomPrimvarsAPI(prim).GetPrimvar(Tf.Token(indicesName)).GetInterpolation() == .constant
      guard rigid || joints.count % count == 0 else { return nil }

      let width = rigid ? joints.count : joints.count / count
      return SkinWeights(points: (0 ..< count).map
      { point in
        let from = rigid ? 0 : point * width
        return (from ..< from + width).compactMap
        { k in
          guard weights[k] > 0, map.indices.contains(joints[k]), map[joints[k]] >= 0 else { return nil }

          return (map[joints[k]], weights[k])
        }
      })
    }

    /// Returns where a bone that runs up through a mesh stands and how long it is, or nil for anything but a mesh.
    nonisolated static func fit(_ stage: UsdStage,
                                mesh path: String,
                                time: Double) -> (base: SIMD3<Double>, length: Float)?
    {
      let prim = stage.GetPrimAtPath(Sdf.Path(path))
      guard prim.isValid,
            prim.typeName.string == "Mesh",
            let box = SceneEdit.worldBounds(stage, path, time),
            box.count == 6 else { return nil }

      let up = UsdGeom.getUpAxis(for: stage) == .z ? 2 : 1
      let length = box[up + 3] - box[up]
      guard length > 1e-6 else { return nil }

      var base = SIMD3(box[0] + box[3],
                       box[1] + box[4],
                       box[2] + box[5]) / 2
      base[up] = box[up]
      return (base, Float(length))
    }

    // MARK: writing

    /// Writes a mesh's weights, by the skeleton's own order of joints.
    nonisolated static func write(_ weights: SkinWeights,
                                  to prim: UsdPrim,
                                  names: [String])
    {
      let time = Pixar.UsdTimeCode.Default()
      let primvars = Pixar.UsdGeomPrimvarsAPI(prim)
      _ = primvars.CreatePrimvar(Tf.Token(indicesName),
                                 .intArray,
                                 .vertex,
                                 Int32(weights.width)).Set(SceneEdit.intArray(weights.joints), time)
      _ = primvars.CreatePrimvar(Tf.Token(weightsName),
                                 .floatArray,
                                 .vertex,
                                 Int32(weights.width)).Set(SceneEdit.floatArray(weights.values), time)
      // The mesh's own order of joints no longer holds, so it names the skeleton's.
      if !Posing.strings(prim, jointsName).isEmpty
      {
        write(tokens: names,
              to: prim,
              jointsName)
      }
    }

    nonisolated static func write(tokens: [String],
                                  to prim: UsdPrim,
                                  _ name: String)
    {
      guard let attribute = prim.attribute(named: name)
        ?? prim.createAttribute(name: Tf.Token(name),
                                typeName: Sdf.getValueType(for: .tokenArray),
                                custom: false,
                                variability: .uniform) else { return }

      let values = tokens.map { Tf.Token($0) }
      let array: Pixar.VtTokenArray = values.withUnsafeBufferPointer { Overlay.vtArray($0.baseAddress, $0.count) }
      _ = attribute.Set(array, Pixar.UsdTimeCode.Default())
    }

    private nonisolated static func write(matrices: [Matrix],
                                          to prim: UsdPrim,
                                          _ name: String)
    {
      guard let attribute = prim.attribute(named: name)
        ?? prim.createAttribute(name: Tf.Token(name),
                                typeName: Sdf.getValueType(for: .matrix4dArray),
                                custom: false,
                                variability: .uniform) else { return }

      let values = matrices.map { Pose.gf($0) }
      let array: Pixar.VtMatrix4dArray = values.withUnsafeBufferPointer { Overlay.vtArray($0.baseAddress, $0.count) }
      _ = attribute.Set(array, Pixar.UsdTimeCode.Default())
    }

    // MARK: binding

    /// Returns weights for meshes, taken from the closest points of one that is bound already.
    nonisolated static func copied(_ stage: UsdStage,
                                   from source: String,
                                   to meshes: [String],
                                   rig: Posing.Rig,
                                   time: Double) -> [(path: String, weights: SkinWeights)]
    {
      guard let from = shape(stage,
                             mesh: source,
                             rig: rig,
                             time: time),
        let weights = weights(stage.GetPrimAtPath(Sdf.Path(source)), names: rig.names),
        weights.count == from.points.count
      else { return [] }

      let skin = Kraken.SculptUSD.Skin(points: from.points, weights: weights)
      return meshes.filter { $0 != source }.compactMap
      { mesh in
        guard let shape = shape(stage,
                                mesh: mesh,
                                rig: rig,
                                time: time) else { return nil }

        return (mesh, skin.taken(at: shape.points))
      }
    }

    /// Returns a bound mesh's weights with those of the bodies it lies on blended in, which take over where it lies
    /// close to them and fade out toward `reach`. With `only` given, only the parts that follow those joints count.
    nonisolated static func laid(_ stage: UsdStage,
                                 mesh: String,
                                 over bodies: [String],
                                 reach: Double,
                                 only: Set<Int>?,
                                 rig: Posing.Rig,
                                 time: Double) -> [(path: String, weights: SkinWeights)]
    {
      guard let cloth = shape(stage,
                              mesh: mesh,
                              rig: rig,
                              time: time),
        var held = weights(stage.GetPrimAtPath(Sdf.Path(mesh)), names: rig.names),
        held.count == cloth.points.count
      else { return [] }

      for body in bodies where body != mesh
      {
        guard let under = shape(stage,
                                mesh: body,
                                rig: rig,
                                time: time),
          let weights = weights(stage.GetPrimAtPath(Sdf.Path(body)), names: rig.names),
          weights.count == under.points.count
        else { continue }

        held = Kraken.SculptUSD.Skin(points: under.points, weights: weights)
          .laid(at: cloth.points,
                over: held,
                reach: Float(reach),
                only: only)
      }
      return [(mesh, held)]
    }

    /// Binds a mesh to a skeleton with the weights given, and returns the path it has from then on. A mesh outside the
    /// character moves in under it, since a skeleton only moves what its skel root holds, and stays where it stands.
    nonisolated static func bind(_ stage: UsdStage,
                                 mesh path: String,
                                 rig: Posing.Rig,
                                 weights: SkinWeights,
                                 time: Double) -> String?
    {
      let was = stage.GetPrimAtPath(Sdf.Path(path))
      guard was.isValid else { return nil }

      // A mesh bound before keeps the place it was bound in.
      let toSkeleton: Matrix
      if isBound(was)
      {
        toSkeleton = Posing.matrices(was, bindName).first ?? Pose.identity
      }
      else
      {
        var cache = Pixar.UsdGeomXformCache(Pixar.UsdTimeCode(time))
        toSkeleton = Pose.local(cache.GetLocalToWorldTransform(was).simd, in: rig.skeletonToWorld)
      }

      let inside = Pose.isAncestor(rig.root, of: path)
      let home = inside ? path : SceneEdit.reparent(stage,
                                                    path,
                                                    under: rig.root,
                                                    time)
      guard !home.isEmpty else { return nil }

      let bound = Kraken.Authoring.inDepartment(stage, for: Sdf.Path(home))
      { () -> Bool in
        let prim = stage.GetPrimAtPath(Sdf.Path(home))
        guard prim.isValid else { return false }

        return attach(prim,
                      to: Sdf.Path(rig.skeleton),
                      weights: weights,
                      names: rig.names,
                      bind: toSkeleton)
      }
      return bound ? home : nil
    }

    /// Writes everything that makes a skeleton move a mesh. `bind` takes the mesh's points into the skeleton's space.
    @discardableResult
    nonisolated static func attach(_ prim: UsdPrim,
                                   to skeleton: Pixar.SdfPath,
                                   weights: SkinWeights,
                                   names: [String],
                                   bind: Matrix) -> Bool
    {
      _ = prim.AddAppliedSchema(Tf.Token("SkelBindingAPI"))
      var relationship = prim.GetRelationship(skeletonName)
      if !relationship.IsValid() { relationship = prim.CreateRelationship(skeletonName, false) }
      relationship.targets = [skeleton]

      write(weights,
            to: prim,
            names: names)
      guard let attribute = prim.attribute(named: bindName)
        ?? prim.createAttribute(name: Tf.Token(bindName),
                                typeName: Sdf.getValueType(for: .matrix4d),
                                custom: false) else { return false }

      return attribute.Set(Pose.gf(bind), Pixar.UsdTimeCode.Default())
    }

    /// Writes a skeleton's joints, with where each one rests in its parent and where it stood when it was bound.
    nonisolated static func define(_ skeleton: UsdPrim,
                                   names: [String],
                                   rest: [Matrix],
                                   bind: [Matrix])
    {
      write(tokens: names,
            to: skeleton,
            "joints")
      write(matrices: rest,
            to: skeleton,
            "restTransforms")
      write(matrices: bind,
            to: skeleton,
            "bindTransforms")
    }

    /// Lets go of a mesh, which goes back to the shape it was modeled in and stays where it is in the outliner.
    nonisolated static func unbind(_ stage: UsdStage,
                                   mesh path: String)
    {
      Kraken.Authoring.inDepartment(stage, for: Sdf.Path(path))
      {
        var prim = stage.GetPrimAtPath(Sdf.Path(path))
        guard prim.isValid else { return }

        for name in [
          "primvars:" + indicesName,
          "primvars:" + weightsName,
          bindName,
          jointsName,
        ]
        {
          guard prim.attribute(named: name) != nil else { continue }

          _ = prim.RemoveProperty(Tf.Token(name))
          // What another layer gave it can only be covered up.
          if let left = prim.attribute(named: name) { left.Block() }
        }
        if prim.HasRelationship(skeletonName) { _ = prim.RemoveProperty(skeletonName) }
        _ = prim.RemoveAppliedSchema(Tf.Token("SkelBindingAPI"))
      }
    }

    // MARK: bones

    /// A skeleton as it should become. Every joint knows which old joint it was, and every old joint knows which joint
    /// takes over the points it moved.
    struct Bones: Equatable
    {
      var names: [String]
      var binds: [Matrix]
      /// The old joint that each joint was, or -1 for a new one.
      var source: [Int]
      /// The joint that each old joint's points go to, or -1 for none.
      var into: [Int]

      nonisolated init(_ rig: Posing.Rig)
      {
        names = rig.names
        binds = Rigging.binds(rig)
        source = Array(rig.names.indices)
        into = source
      }

      nonisolated var parents: [Int]
      {
        Rigging.parents(names)
      }

      nonisolated func label(_ joint: Int) -> String
      {
        names[joint].split(separator: "/").last.map(String.init) ?? names[joint]
      }

      /// Returns a name that no other joint has.
      nonisolated func unused(_ wanted: String,
                              except joint: Int = -1) -> String
      {
        var base = String(wanted.map { $0.isLetter || $0.isNumber || $0 == "_" ? $0 : "_" })
        if base.isEmpty { base = "Bone" }
        if base.first?.isNumber == true { base = "_" + base }
        let taken = Set(names.indices.filter { $0 != joint }.map { label($0) })
        var name = base
        var k = 1
        while taken.contains(name)
        {
          name = base + String(format: "_%03d", k)
          k += 1
        }
        return name
      }

      /// Adds a joint below another one, turned the way it is, and returns its index.
      nonisolated mutating func add(under parent: Int,
                                    at place: SIMD3<Double>,
                                    named wanted: String) -> Int
      {
        let above = binds[parent]
        names.append(names[parent] + "/" + unused(wanted))
        binds.append(Pose.matrix(x: Pose.row(above, 0),
                                 y: Pose.row(above, 1),
                                 z: Pose.row(above, 2),
                                 origin: place))
        source.append(-1)
        return names.count - 1
      }

      /// Moves joints to new places in the skeleton, leaving every other joint where it stands.
      nonisolated mutating func move(_ places: [Int: SIMD3<Double>])
      {
        for (joint, place) in places where binds.indices.contains(joint)
        {
          binds[joint] = Pose.matrix(x: Pose.row(binds[joint], 0),
                                     y: Pose.row(binds[joint], 1),
                                     z: Pose.row(binds[joint], 2),
                                     origin: place)
        }
      }

      nonisolated mutating func rename(_ joint: Int,
                                       to wanted: String)
      {
        let name = unused(wanted, except: joint)
        let was = names[joint]
        let stem = was.lastIndex(of: "/").map { String(was[...$0]) } ?? ""
        let now = stem + name
        for i in names.indices
        {
          if names[i] == was { names[i] = now }
          else if names[i].hasPrefix(was + "/") { names[i] = now + names[i].dropFirst(was.count) }
        }
      }

      /// Deletes bones the way they look on screen. A bone at the end of a chain takes its end with it, and its joint
      /// stays as the end of the bone above, which takes over its points. Returns false when nothing would be left.
      nonisolated mutating func cut(_ picked: Set<Int>) -> Bool
      {
        let above = parents
        func below(_ joint: Int) -> [Int]
        {
          above.indices.filter { above[$0] == joint }
        }

        var gone = picked
        var handed: [Int: Int] = [:]
        for joint in picked
        {
          let kids = below(joint)
          guard kids.count == 1, below(kids[0]).isEmpty else { continue }

          gone.insert(kids[0])
          if above[joint] >= 0, !picked.contains(above[joint])
          {
            gone.remove(joint)
            handed[joint] = above[joint]
            handed[kids[0]] = above[joint]
          }
        }
        guard gone.count < names.count - 1 else { return false }

        into = into.map { handed[$0] ?? $0 }
        remove(gone)
        return true
      }

      /// Takes joints out. The joints below one hang from the one above it, which also takes over its points. The last
      /// joint always stays.
      nonisolated mutating func remove(_ gone: Set<Int>)
      {
        guard gone.count < names.count else { return }

        let above = parents
        let labels = names.indices.map { label($0) }
        /// The nearest joint above one that stays.
        func keeper(_ joint: Int) -> Int
        {
          var p = above[joint]
          while p >= 0, gone.contains(p)
          {
            p = above[p]
          }
          return p
        }

        let kept = names.indices.filter { !gone.contains($0) }
        var place = [Int](repeating: -1, count: names.count)
        for (k, joint) in kept.enumerated()
        {
          place[joint] = k
        }
        // Children come after their parents, so a joint's new path is known before the ones below it need it.
        var paths = [String](repeating: "", count: names.count)
        for joint in kept
        {
          let p = keeper(joint)
          paths[joint] = p < 0 ? labels[joint] : paths[p] + "/" + labels[joint]
        }
        into = into.map
        { joint in
          guard joint >= 0 else { return -1 }
          guard gone.contains(joint) else { return place[joint] }

          let p = keeper(joint)
          // With nothing above it, the first joint below takes over.
          return p >= 0 ? place[p] : place[kept.first { above[$0] == joint } ?? kept[0]]
        }
        names = kept.map { paths[$0] }
        binds = kept.map { binds[$0] }
        source = kept.map { source[$0] }
      }
    }

    /// Takes a character's skeleton away. Its meshes let go and stay where they are, and a character that holds nothing
    /// else goes with it.
    nonisolated static func removeSkeleton(_ stage: UsdStage,
                                           rig: Posing.Rig)
    {
      for mesh in rig.meshes
      {
        unbind(stage, mesh: mesh)
      }
      let root = stage.GetPrimAtPath(Sdf.Path(rig.root))
      guard root.isValid else { return }

      let parts = Kraken.OutlinerScan.children(root).filter
      {
        [
          "Skeleton",
          "SkelAnimation",
        ].contains($0.typeName.string) || $0.path.string == rig.animation
      }.map(\.path.string)
      if Kraken.OutlinerScan.children(root).count == parts.count { _ = SceneEdit.remove(stage, [rig.root]) }
      else
      {
        for path in Set(parts + [rig.skeleton]).sorted()
        {
          SceneEdit.remove(stage, path)
        }
      }
    }

    /// Returns the joint above each joint, or -1 for one at the top.
    nonisolated static func parents(_ names: [String]) -> [Int]
    {
      var index: [String: Int] = [:]
      for (i, name) in names.enumerated()
      {
        index[name] = i
      }
      return names.map
      { name in
        name.lastIndex(of: "/").flatMap { index[String(name[..<$0])] } ?? -1
      }
    }

    /// Returns the joint on the other side of the body, going by its name, or nil for one down the middle.
    nonisolated static func partner(of joint: Int,
                                    in names: [String]) -> Int?
    {
      let labels = names.map { String($0.split(separator: "/").last ?? "") }
      guard let other = across(labels[joint]) else { return nil }

      return labels.firstIndex(of: other)
    }

    /// Returns a name for the other side of the body, or nil when it names no side.
    nonisolated static func across(_ name: String) -> String?
    {
      for (left, right) in [
        ("Left", "Right"),
        ("left", "right"),
        ("LEFT", "RIGHT"),
      ]
      {
        if name.contains(left) { return name.replacingOccurrences(of: left, with: right) }
        if name.contains(right) { return name.replacingOccurrences(of: right, with: left) }
      }
      for (left, right) in [
        ("L", "R"),
        ("l", "r"),
      ]
      {
        for (one, two) in [
          (left, right),
          (right, left),
        ]
        {
          if name.hasSuffix("_" + one) { return String(name.dropLast()) + two }
          if name.hasPrefix(one + "_") { return two + name.dropFirst() }
        }
      }

      // a capital right after a small letter is a side too, as in HandL
      let sides: [Character: String] = [
        "L": "R",
        "R": "L",
      ]
      if let side = name.last.flatMap({ sides[$0] }), name.dropLast().last?.isLowercase == true
      {
        return name.dropLast() + side
      }
      return nil
    }

    /// Changes a skeleton to new bones, and carries everything that names or follows them along: the weights of its
    /// meshes, its clips, its avars, its saved poses and its physics chains.
    nonisolated static func apply(_ bones: Bones,
                                  to rig: Posing.Rig,
                                  character: Animation.Character,
                                  _ stage: UsdStage)
    {
      let oldBinds = binds(rig)
      let parents = bones.parents
      let old = rig.names.count

      /// Takes an old joint's matrix up through the old joints that went away, to the one that now holds it.
      func local(_ joint: Int,
                 under parent: Int,
                 _ jointToParent: [Matrix]) -> Matrix
      {
        let stop = parent < 0 ? -1 : bones.source[parent]
        var m = jointToParent[joint]
        var p = rig.parents[joint]
        while p >= 0, p != stop
        {
          m = Pose.multiply(m, jointToParent[p])
          p = rig.parents[p]
        }
        return m
      }

      let bindLocals = (0 ..< old).map
      { i in
        rig.parents[i] < 0 ? oldBinds[i] : Pose.local(oldBinds[i], in: oldBinds[rig.parents[i]])
      }

      // How far each joint moved in its parent, which its rest pose and every clip move by too.
      var moved = [SIMD3<Double>](repeating: .zero, count: bones.names.count)
      var rests: [Matrix] = []
      for i in bones.names.indices
      {
        let p = parents[i]
        let now = p < 0 ? bones.binds[i] : Pose.local(bones.binds[i], in: bones.binds[p])
        guard bones.source[i] >= 0
        else
        {
          rests.append(now)
          continue
        }

        moved[i] = Pose.row(now, 3) - Pose.row(local(bones.source[i], under: p, bindLocals), 3)
        rests.append(shifted(local(bones.source[i], under: p, rig.restJointToParent), by: moved[i]))
      }

      /// A pose of the old skeleton as the new one holds it.
      func carried(_ jointToParent: [Matrix]) -> [Matrix]
      {
        bones.names.indices.map
        { i in
          bones.source[i] < 0
            ? rests[i]
            : shifted(local(bones.source[i], under: parents[i], jointToParent), by: moved[i])
        }
      }

      let renamed = bones.names.indices.contains { bones.source[$0] >= 0 && rig.names[bones.source[$0]] != bones.names[$0] }
      let removed = bones.into.enumerated().contains { $0.offset != $0.element }
      let shifts = moved.contains { Akari.Math.length($0) > 1e-9 }

      Posing.hide(stage, rig: rig)
      Kraken.Authoring.inDepartment(stage, for: Sdf.Path(rig.root))
      {
        let skeleton = stage.GetPrimAtPath(Sdf.Path(rig.skeleton))
        guard skeleton.isValid else { return }

        // The weights are read by the old names, before the skeleton changes them.
        let skins = removed || renamed ? rig.meshes.map
        { path -> (UsdPrim, SkinWeights?) in
          let prim = stage.GetPrimAtPath(Sdf.Path(path))
          let own = !Posing.strings(prim, jointsName).isEmpty
          return (prim, removed || own ? weights(prim, names: rig.names) : nil)
        } : []

        write(tokens: bones.names,
              to: skeleton,
              "joints")
        write(matrices: bones.binds,
              to: skeleton,
              "bindTransforms")
        write(matrices: rests,
              to: skeleton,
              "restTransforms")

        for (prim, weights) in skins
        {
          guard let weights else { continue }

          write(weights.moved(to: bones.into),
                to: prim,
                names: bones.names)
        }

        for clip in character.clips where clip.path != rig.animation && (renamed
          || removed
          || shifts)
        {
          carry(stage.GetPrimAtPath(Sdf.Path(clip.path)),
                rig: rig,
                bones: bones,
                carried)
        }

        let posed = stage.GetPrimAtPath(Sdf.Path(rig.animation))
        if posed.isValid
        {
          _ = Pixar.HdAkariWriteSkelPose(posed,
                                         Posing.vector(bones.names),
                                         Posing.doubles(rests.flatMap(Posing.numbers)),
                                         .nan)
          if renamed || removed
          {
            carryAvars(posed,
                       rig: rig,
                       bones: bones)
            let shelf = stage.GetPrimAtPath(Sdf.Path(rig.animation).AppendChild(Tf.Token(Posing.libraryName)))
            if shelf.isValid
            {
              for pose in Array(shelf.children)
              {
                carryAvars(pose,
                           rig: rig,
                           bones: bones)
              }
            }
          }
        }
        if renamed || removed
        {
          carryChains(stage,
                      skeleton,
                      rig: rig,
                      bones: bones)
        }
      }
    }

    private nonisolated static func shifted(_ m: Matrix,
                                            by move: SIMD3<Double>) -> Matrix
    {
      Pose.matrix(x: Pose.row(m, 0),
                  y: Pose.row(m, 1),
                  z: Pose.row(m, 2),
                  origin: Pose.row(m, 3) + move)
    }

    /// Rewrites a clip for the changed bones, on every frame it has.
    private nonisolated static func carry(_ clip: UsdPrim,
                                          rig: Posing.Rig,
                                          bones: Bones,
                                          _ carried: ([Matrix]) -> [Matrix])
    {
      guard clip.isValid else { return }

      let driven = Set(Posing.strings(clip, "joints"))
      let kept = bones.names.indices.filter { bones.source[$0] >= 0 && driven.contains(rig.names[bones.source[$0]]) }
      guard !kept.isEmpty else { return }

      let times = Animation.keyTimes(clip)
      let poses = (times.isEmpty ? [.nan] : times).map
      { time in
        (time, carried(Posing.pose(clip,
                                   rig: rig,
                                   time: time)))
      }
      for (time, pose) in poses
      {
        _ = Pixar.HdAkariWriteSkelPose(clip,
                                       Posing.vector(kept.map { bones.names[$0] }),
                                       Posing.doubles(kept.flatMap { Posing.numbers(pose[$0]) }),
                                       time)
      }
    }

    /// Moves the avars on a prim to the new names of their joints, and drops the ones of joints that are gone.
    private nonisolated static func carryAvars(_ prim: UsdPrim,
                                               rig: Posing.Rig,
                                               bones: Bones)
    {
      var now: [String: String] = [:]
      for (i, source) in bones.source.enumerated() where source >= 0
      {
        now[rig.key(source)] = bones.names[i].replacingOccurrences(of: "/", with: ":")
      }

      // Everything is read before anything is written, since two joints may trade names.
      var moves: [(name: String, spline: Spline?, held: Double?)] = []
      var target = prim
      for name in Pixar.HdAkariAvarNames(prim).map({ String($0) })
      {
        guard let colon = name.lastIndex(of: ":") else { continue }

        let key = String(name[..<colon])
        guard rig.joints[key] != nil, now[key] != key else { continue }

        let attribute = Pixar.HdAkariAvar(prim, std.string(name))
        if let next = now[key]
        {
          moves.append((next + name[colon...], Spline.read(attribute), Posing.held(attribute)))
        }
        _ = target.RemoveProperty(Tf.Token(Posing.prefix + name))
      }
      for move in moves
      {
        let attribute = Pixar.HdAkariAvar(prim, std.string(move.name))
        if let spline = move.spline, !spline.knots.isEmpty { spline.write(attribute) }
        else if let held = move.held { _ = attribute.Set(held, Pixar.UsdTimeCode.Default()) }
      }
    }

    /// Points the physics chains at the new names of their joints. A chain goes away with the joint it swings from, and a
    /// strand or a link with its own.
    private nonisolated static func carryChains(_ stage: UsdStage,
                                                _ skeleton: UsdPrim,
                                                rig: Posing.Rig,
                                                bones: Bones)
    {
      Animation.dropJoints(stage, skeleton: rig.skeleton)
      { joint in
        guard let i = rig.names.firstIndex(where: { $0 == joint || $0.hasSuffix("/" + joint) }) else { return false }

        // The joint of a deleted bone can stay as the end of the bone above, which has nothing left to swing.
        return bones.into[i] < 0 || bones.source[bones.into[i]] != i
      }

      for name in [
        "akari:kawaii:roots",
        "akari:kawaii:colliders",
        "akari:kawaii:strands",
        "akari:kawaii:links",
        "akari:kawaii:spans",
      ]
      {
        let held = Posing.strings(skeleton, name)
        guard !held.isEmpty else { continue }

        write(tokens: held.map
        { joint in
          guard let i = rig.names.firstIndex(where: { $0 == joint || $0.hasSuffix("/" + joint) }),
                bones.into[i] >= 0,
                bones.names[bones.into[i]] != rig.names[i]
          else { return joint }

          return bones.names[bones.into[i]]
        },
          to: skeleton,
          name)
      }
    }

    // MARK: showing weights

    /// Where the colors of the weights get their material, in the session layer only.
    nonisolated static let paintPath = "/__WeightPaint"

    /// Colors a mesh by its weights in the session layer, where nothing is saved, in place of its own material.
    nonisolated static func show(_ stage: UsdStage,
                                 colors: [String: [SIMD3<Float>]])
    {
      Pixar.HdAkariJournalSuspend(true)
      defer { Pixar.HdAkariJournalSuspend(false) }
      Kraken.Authoring.inSession(stage)
      {
        let time = Pixar.UsdTimeCode.Default()
        let path = Sdf.Path(paintPath)
        if !stage.GetPrimAtPath(path).isValid
        {
          _ = stage.DefinePrim(path, .scope).SetHidden(true)
          let material = UsdShade.Material.define(stage, path: path.AppendChild(Tf.Token("Material")))
          var surface = UsdShade.Shader.define(stage,
                                               path: path.AppendChild(Tf.Token("Material")).AppendChild(Tf.Token("Surface")))
          _ = surface.createIdAttr(.usdPreviewSurface)
          _ = surface.CreateInput(Tf.Token("roughness"), .float).set(Float(0.8))
          var reader = UsdShade.Shader.define(stage,
                                              path: path.AppendChild(Tf.Token("Material")).AppendChild(Tf.Token("Reader")))
          _ = reader.createIdAttr(.usdPrimvarReaderFloat3)
          let varname = Tf.Token("inputs:varname")
          let prim = reader.GetPrim()
          if let attribute = prim.attribute(named: varname) ?? prim.createAttribute(name: varname,
                                                                                    typeName: .string,
                                                                                    custom: false)
          {
            attribute.set("displayColor")
          }
          let color = surface.CreateInput(Kraken.ShaderInput.diffuseColor.token, .color3f)
          _ = color.ConnectToSource(reader.CreateOutput(Tf.Token("result"), .float3))
          _ = material.createSurfaceOutput().ConnectToSource(surface.CreateOutput(.surface, .token))
        }

        let material = UsdShade.Material(stage.GetPrimAtPath(path.AppendChild(Tf.Token("Material"))))
        for (mesh, colors) in colors
        {
          let prim = stage.GetPrimAtPath(Sdf.Path(mesh))
          guard prim.isValid else { continue }

          let primvars = Pixar.UsdGeomPrimvarsAPI(prim)
          let primvar = primvars.CreatePrimvar(Tf.Token("displayColor"),
                                               .color3fArray,
                                               .vertex,
                                               -1)
          _ = primvar.Set(SceneEdit.vec3fArray(colors), time)
          let indices = primvar.GetIndicesAttr()
          if indices.isValid { indices.Block() }

          let bound = prim.GetRelationship(Tf.Token("material:binding")).targets.first?.string
          if bound != paintPath + "/Material"
          {
            _ = UsdShade.MaterialBindingAPI.apply(prim).bind(material, strength: .strongerThanDescendants)
          }
        }
      }
    }

    /// Gives the meshes their own colors and materials back.
    nonisolated static func hideColors(_ stage: UsdStage,
                                       meshes: [String])
    {
      Pixar.HdAkariJournalSuspend(true)
      defer { Pixar.HdAkariJournalSuspend(false) }
      Kraken.Authoring.inSession(stage)
      {
        for mesh in meshes
        {
          var prim = stage.GetPrimAtPath(Sdf.Path(mesh))
          guard prim.isValid else { continue }

          for name in [
            "primvars:displayColor",
            "primvars:displayColor:indices",
            "material:binding",
          ]
          {
            _ = prim.RemoveProperty(Tf.Token(name))
          }
        }
        if stage.GetPrimAtPath(Sdf.Path(paintPath)).isValid { _ = stage.RemovePrim(Sdf.Path(paintPath)) }
      }
    }
  }
}
