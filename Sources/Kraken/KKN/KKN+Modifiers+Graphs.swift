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

import CxxStdlib
import Foundation
import HdAkari
import HydraKit

// what a node graph adds to a mesh's stack: the graph itself, the values it puts on the points, its copies, and keeping
// up with time

extension Kraken.Modifiers
{
  static let nodesRelationship = "graph"
  /// The values that graphs put on the points, so that the next run can take them off again.
  private static let valuesName = Tf.Token("akari:nodes:values")
  private static let copiesName = "GraphCopies"

  /// The graph a nodes entry runs.
  nonisolated static func graph(_ stage: UsdStage,
                                _ path: String,
                                _ name: String) -> String?
  {
    guard let prim = Kraken.SceneEdit.prim(stage, path) else { return nil }

    var targets = Sdf.PathVector()
    let relationship = prim.GetRelationship(attribute(name, nodesRelationship))
    guard relationship.IsValid(), relationship.GetTargets(&targets), targets.size() > 0 else { return nil }

    return targets[0].string
  }

  /// The graph of every nodes entry, read with everything in it.
  nonisolated static func graphs(_ stage: UsdStage,
                                 _ path: String,
                                 _ entries: [Entry],
                                 at frame: Double? = nil) -> [String: Kraken.Nodes.Graph]
  {
    var found: [String: Kraken.Nodes.Graph] = [:]
    for entry in entries where entry.kind == .nodes
    {
      found[entry.name] = graph(stage, path, entry.name).flatMap { Kraken.Nodes.read(stage, $0, at: frame) }
    }
    return found
  }

  /// Gives a nodes entry a graph of its own, or one that is there already.
  nonisolated static func setGraph(_ stage: UsdStage,
                                   _ path: String,
                                   _ name: String,
                                   _ graph: String?)
  {
    guard let graph = graph ?? Kraken.Nodes.create(stage, on: path, .geometry) else { return }

    Kraken.Authoring.edit(stage, path)
    { prim, _ in
      var targets = Sdf.PathVector()
      targets.push_back(Sdf.Path(graph))
      return prim.CreateRelationship(attribute(name, nodesRelationship), true).SetTargets(targets)
    }
  }

  // MARK: values on the points

  /// Writes what a graph stored on the points as primvars, which materials read by name.
  nonisolated static func authorValues(_ prim: UsdPrim,
                                       _ attributes: Kraken.Nodes.Attributes)
  {
    let time = Pixar.UsdTimeCode.Default()
    let api = Pixar.UsdGeomPrimvarsAPI(prim)
    var names: [String] = []

    for (name, values) in attributes.numbers
    {
      _ = api.CreatePrimvar(Tf.Token(name),
                            .floatArray,
                            .vertex,
                            -1).Set(Kraken.SceneEdit.floatArray(values), time)
      names.append(name)
    }
    for (name, values) in attributes.vectors
    {
      let type: Sdf.ValueTypeNameType = name == "color" ? .color3fArray : .float3Array
      let shown = name == "color" ? "displayColor" : name
      var primvar = api.CreatePrimvar(Tf.Token(shown),
                                      Sdf.getValueType(for: type),
                                      Tf.Token("vertex"),
                                      -1)
      _ = primvar.SetInterpolation(.vertex)
      if primvar.IsIndexed() { primvar.BlockIndices() }
      _ = primvar.Set(Kraken.SceneEdit.vec3fArray(values), time)
      names.append(shown)
    }

    guard !names.isEmpty else { return }

    let list = prim.attribute(named: valuesName)
      ?? prim.createAttribute(name: valuesName,
                              typeName: Sdf.getValueType(for: .tokenArray),
                              custom: true)
    let tokens = names.map { Tf.Token($0) }
    let array: Pixar.VtTokenArray = tokens.withUnsafeBufferPointer { Overlay.vtArray($0.baseAddress, $0.count) }
    _ = list?.Set(array, time)
  }

  /// Takes the values that graphs stored off the points. It is called with the session layer as the edit target.
  nonisolated static func clearValues(_ prim: UsdPrim)
  {
    guard let attribute = prim.attribute(named: valuesName) else { return }

    var owner = prim
    var names = Pixar.VtTokenArray()
    _ = attribute.Get(&names, Pixar.UsdTimeCode.Default())
    for i in 0 ..< names.size()
    {
      _ = owner.RemoveProperty(Tf.Token("primvars:" + names[i].string))
      _ = owner.RemoveProperty(Tf.Token("primvars:" + names[i].string + ":indices"))
    }
    _ = owner.RemoveProperty(valuesName)
  }

  // MARK: copies

  /// The copies that lattice moves in place, by the mesh whose graph made them.
  private final class Flocks: @unchecked Sendable
  {
    static let shared = Flocks()

    private let lock = NSLock()
    private var flocks: [String: [LatticeInstances]] = [:]

    subscript(_ path: String) -> [LatticeInstances]?
    {
      get { lock.withLock { flocks[path] } }
      set { lock.withLock { flocks[path] = newValue } }
    }

    var paths: [String]
    {
      lock.withLock { Array(flocks.keys) }
    }

    func forget()
    {
      lock.withLock { flocks = [:] }
    }
  }

  /// Hands the copies of a graph that follows time to lattice, which then moves them without the stage. Copies of a prim
  /// can hold several meshes, so they stay with the stage.
  private nonisolated static func hold(_ stage: UsdStage,
                                       _ path: String,
                                       _ copies: [Kraken.Nodes.Copies],
                                       at time: Double)
  {
    let filled = copies.filter { !$0.places.isEmpty }
    let holdsShapes = filled.allSatisfy
    {
      if case .shape = $0.original { return true }

      return false
    }
    guard !filled.isEmpty, holdsShapes
    else
    {
      Flocks.shared[path] = nil
      return
    }

    if Flocks.shared[path]?.map(\.count) != filled.map(\.places.count)
    {
      // the old ones give their prims back before the new ones claim the same names
      Flocks.shared[path] = nil
      Flocks.shared[path] = filled.enumerated().map
      { i, copy in
        LatticeInstances(prototype: "\(path)/\(copiesName)/Original\(i)",
                         count: copy.places.count)
      }
    }
    _ = fly(stage,
            path,
            filled,
            at: time)
  }

  /// Moves the copies that lattice holds, and returns false when it doesn't hold these.
  private nonisolated static func fly(_ stage: UsdStage,
                                      _ path: String,
                                      _ copies: [Kraken.Nodes.Copies],
                                      at time: Double) -> Bool
  {
    let filled = copies.filter { !$0.places.isEmpty }
    guard
      let flock = Flocks.shared[path],
      flock.map(\.count) == filled.map(\.places.count),
      let prim = Kraken.SceneEdit.prim(stage, path)
    else { return false }

    var cache = Pixar.UsdGeomXformCache(Pixar.UsdTimeCode(time))
    let world = cache.GetLocalToWorldTransform(prim).simd
    for (instances, copy) in zip(flock, filled)
    {
      instances.move(to: copy.places, under: world)
    }
    return true
  }

  /// Moves only what lattice holds to a moment between two frames, so that an open shutter blurs it.
  nonisolated static func followInstances(_ stage: UsdStage,
                                          _ time: Double)
  {
    for path in Flocks.shared.paths
    {
      guard
        var mesh = Following.shared[path],
        mesh.time != time,
        let shape = mesh.solver.run(mesh.cage,
                                    at: time,
                                    render: mesh.render),
        fly(stage,
            path,
            shape.copies,
            at: time)
      else { continue }

      mesh.time = time
      Following.shared[path] = mesh
    }
  }

  /// Shows a graph's copies through one instancer under the mesh, so that each original is only held once.
  nonisolated static func authorCopies(_ stage: UsdStage,
                                       _ path: String,
                                       _ copies: [Kraken.Nodes.Copies],
                                       named name: String? = nil,
                                       movingAt time: Double? = nil)
  {
    if name == nil
    {
      if let time
      {
        hold(stage,
             path,
             copies,
             at: time)
      }
      else { Flocks.shared[path] = nil }
    }

    let place = Sdf.Path("\(path)/\(name ?? copiesName)")
    let filled = copies.filter { !$0.places.isEmpty }
    guard !filled.isEmpty
    else
    {
      if stage.GetPrimAtPath(place).isValid { _ = stage.RemovePrim(place) }
      return
    }

    let prim = stage.DefinePrim(place, Tf.Token("PointInstancer"))
    let instancer = Pixar.UsdGeomPointInstancer(prim)
    var originals = Sdf.PathVector()
    for (i, copy) in filled.enumerated()
    {
      let original = Sdf.Path("\(place.string)/Original\(i)")
      author(stage, original, copy.original)
      originals.push_back(original)
    }
    for child in prim.children where Int(child.name.string.dropFirst("Original".count)) ?? 0 >= filled.count
    {
      _ = stage.RemovePrim(child.path)
    }

    let places = filled.flatMap(\.places)
    let kinds = filled.enumerated().flatMap { i, copy in [Int32](repeating: Int32(i),
                                                                 count: copy.places.count) }
    let turns = places.map { Pixar.GfQuatf($0.turn.parts.w, $0.turn.parts.x, $0.turn.parts.y, $0.turn.parts.z) }
    let quaternions: Pixar.VtQuatfArray = turns.withUnsafeBufferPointer { Overlay.vtArray($0.baseAddress, $0.count) }
    let time = Pixar.UsdTimeCode.Default()

    let any = Pixar.VtValue()
    _ = instancer.CreatePrototypesRel().SetTargets(originals)
    _ = instancer.CreateProtoIndicesAttr(any, false).Set(Kraken.SceneEdit.intArray(kinds), time)
    _ = instancer.CreatePositionsAttr(any, false).Set(Kraken.SceneEdit.vec3fArray(places.map(\.at)), time)
    _ = instancer.CreateScalesAttr(any, false).Set(Kraken.SceneEdit.vec3fArray(places.map(\.size)), time)
    _ = instancer.CreateOrientationsfAttr(any, false).Set(quaternions, time)
  }

  private nonisolated static func author(_ stage: UsdStage,
                                         _ path: Sdf.Path,
                                         _ original: Kraken.Nodes.Copies.Original)
  {
    switch original
    {
      case let .shape(shape):
        let whole = shape.solidified
        let prim = stage.DefinePrim(path, Tf.Token("Mesh"))
        let mesh = Pixar.UsdGeomMesh(prim)
        _ = mesh.CreateSubdivisionSchemeAttr(Pixar.VtValue(), false).Set(Tf.Token.none_, Pixar.UsdTimeCode.Default())
        author(prim, whole.mesh, whole.mesh)
        authorValues(prim, whole.attributes)
      case let .prim(name):
        let prim = stage.DefinePrim(path, Tf.Token("Xform"))
        var references = prim.GetReferences()
        _ = references.ClearReferences()
        _ = references.AddInternalReference(Sdf.Path(name),
                                            Pixar.SdfLayerOffset(offset: 0, scale: 1),
                                            Pixar.UsdListPositionBackOfPrependList)
        // a copy stands where it is placed, wherever the original is
        _ = Pixar.UsdGeomXformable(prim).ClearXformOpOrder()
    }
  }
}

// MARK: keeping up with time

extension Kraken.Modifiers
{
  /// The meshes whose graphs change as time passes, kept ready so that a new frame only runs the nodes that follow it.
  private final class Following: @unchecked Sendable
  {
    static let shared = Following()

    struct Mesh
    {
      var solver: Solver
      let cage: Geometry
      /// Whether the cage is animated itself, so that it has to be read again.
      let cageMoves: Bool
      let render: Bool
      var time: Double
      var shown: Kraken.Nodes.Shape
    }

    private let lock = NSLock()
    private var meshes: [String: Mesh] = [:]

    subscript(_ path: String) -> Mesh?
    {
      get { lock.withLock { meshes[path] } }
      set { lock.withLock { meshes[path] = newValue } }
    }

    var paths: [String]
    {
      lock.withLock { Array(meshes.keys) }
    }

    func forget()
    {
      lock.withLock { meshes = [:] }
    }
  }

  nonisolated static func keepFollowing(_ solver: Solver?,
                                        _ cage: Geometry,
                                        cageMoves: Bool,
                                        _ shown: Kraken.Nodes.Shape,
                                        at time: Double,
                                        render: Bool,
                                        _ path: String)
  {
    guard let solver,
          solver.followsTime
          || solver.isKeyed
          || cageMoves
    else
    {
      Following.shared[path] = nil
      return
    }

    Following.shared[path] = Following.Mesh(solver: solver,
                                            cage: cage,
                                            cageMoves: cageMoves,
                                            render: render,
                                            time: time,
                                            shown: shown)
  }

  /// Brings every graph that follows time to a new one. It is called before each frame is drawn, on the frame queue.
  nonisolated static func follow(_ stage: UsdStage,
                                 _ time: Double)
  {
    for path in Following.shared.paths
    {
      guard var mesh = Following.shared[path], mesh.time != time else { continue }
      if mesh.solver.isKeyed
      {
        mesh.solver = Solver(stage,
                             path,
                             read(stage, path, at: time),
                             at: time)
      }
      guard
        let prim = Kraken.SceneEdit.prim(stage, path),
        !mesh.cageMoves,
        !mesh.solver.stack.contains(where: { $0.kind.isRefinement && $0.isKeyed }),
        let shape = mesh.solver.run(mesh.cage,
                                    at: time,
                                    render: mesh.render)
      else
      {
        Kraken.Authoring.unrecorded { sync(stage, path, time, render: mesh.render) }
        continue
      }

      let isSameMesh = shape.mesh.counts == mesh.shown.mesh.counts
        && shape.mesh.indices == mesh.shown.mesh.indices
      Kraken.Authoring.unrecorded
      {
        Kraken.Authoring.inSession(stage)
        {
          if isSameMesh { move(prim, shape.mesh) } else { author(prim, shape.mesh, mesh.cage) }
          authorValues(prim, shape.attributes)
          if !(shape.copies.isEmpty && mesh.shown.copies.isEmpty),
             !fly(stage,
                  path,
                  shape.copies,
                  at: time)
          {
            authorCopies(stage,
                         path,
                         shape.copies,
                         movingAt: time)
          }
        }
      }

      mesh.time = time
      mesh.shown = shape
      Following.shared[path] = mesh
    }
  }

  /// Works out again what keys were put on or taken off.
  nonisolated static func followKeys(_ stage: UsdStage,
                                     _ time: Double)
  {
    for path in stacked(stage)
    {
      let entries = read(stage, path, at: time)
      let isKeyed = entries.contains(where: \.isKeyed)
        || graphs(stage,
                  path,
                  entries,
                  at: time).values.contains(where: \.isKeyed)
      guard isKeyed || Following.shared[path]?.solver.isKeyed == true else { continue }

      Kraken.Authoring.unrecorded { sync(stage, path, time) }
    }
  }

  /// Gives a modifier's value its first key something to hold, for one that isn't written on the mesh yet.
  nonisolated static func seed(_ stage: UsdStage,
                               _ target: Kraken.KeyTarget)
  {
    guard let prim = Kraken.SceneEdit.prim(stage, target.path) else { return }

    let name = Tf.Token(target.name)
    guard prim.attribute(named: name)?.HasAuthoredValue() != true else { return }

    for entry in read(stage, target.path)
    {
      guard let parameter = entry.kind.parameters.first(where: { attribute(entry.name, $0) == name }) else { continue }

      set(stage,
          target.path,
          entry.name,
          parameter,
          entry.values[parameter.key] ?? parameter.defaults)
    }
  }

  /// Works every graph out again, after an undo put the scene back without them.
  nonisolated static func resyncGraphs(_ stage: UsdStage,
                                       _ time: Double)
  {
    Following.shared.forget()
    Flocks.shared.forget()
    for path in stacked(stage) where read(stage, path).contains(where: { $0.kind == .nodes })
    {
      Kraken.Authoring.unrecorded { sync(stage, path, time) }
    }
  }

  /// Only moves the points of a mesh that kept its faces.
  private nonisolated static func move(_ prim: UsdPrim,
                                       _ out: Geometry)
  {
    let mesh = Pixar.UsdGeomMesh(prim)
    let time = Pixar.UsdTimeCode.Default()
    let points = Kraken.SceneEdit.vec3fArray(out.points)
    _ = mesh.GetPointsAttr().Set(points, time)

    var extent = Pixar.VtVec3fArray()
    if Pixar.UsdGeomPointBased.ComputeExtent(points, &extent) { _ = mesh.GetExtentAttr().Set(extent, time) }
    if mesh.GetNormalsAttr().HasAuthoredValue() { authorNormals(mesh, out) }
  }
}

extension Kraken.Nodes.Shape
{
  /// The shape with every copy that can be made into points of its own.
  var solidified: Self
  {
    var bare = self
    bare.copies = []
    return copies.reduce(bare) { $0.joined($1.solid) }
  }
}
