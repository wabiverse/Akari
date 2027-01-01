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
import OpenUSDKit

extension Kraken.Decimate
{
  /// Why a mesh can't be thinned.
  enum Refusal: String, Error
  {
    case notAMesh = "isn't a mesh"
    case instanced = "is part of an instance"
    case animated = "has points that are keyed"
    case shaped = "has blend shapes, which name points by number"
    case broken = "has faces that point past its points"
  }

  /// An edge kept sharp when the mesh subdivides.
  struct Crease
  {
    var edge: SIMD2<Int32>
    var sharpness: Float
  }

  /// A mesh read off the stage, with what is needed to write the thinned one back.
  struct Source
  {
    var input = Input()
    var creases: [Crease] = []
    var sharp: [SIMD2<Int32>] = []
    var cornerPoints: [Int32] = []

    /// Whether to write normals on a mesh that had none, so it keeps the shading of its dense surface.
    var writesNormals = false

    /// Every point that has to stay.
    var pinned: Set<Int32>
    {
      Set(Kraken.SceneEdit.flat(creases.map(\.edge) + sharp) + cornerPoints)
    }
  }

  /// Reads the mesh at `path`, or throws the reason it can't be thinned.
  nonisolated static func read(_ stage: UsdStage,
                               _ path: String) throws(Refusal) -> Source
  {
    guard let prim = Kraken.SceneEdit.prim(stage, path), prim.isA(.mesh) else { throw .notAMesh }
    guard !prim.IsInstanceProxy() else { throw .instanced }
    guard prim.attribute(named: Tf.Token("skel:blendShapes"))?.hasAuthoredValue != true else { throw .shaped }

    let mesh = Pixar.UsdGeomMesh(prim)
    guard mesh.GetPointsAttr().timeSamples.count < 2 else { throw .animated }

    var source = Source()
    source.input.points = mesh.GetPointsAttr().get(Vt.Vec3fArray.self)?.map(\.simd) ?? []
    source.input.counts = numbers(mesh.GetFaceVertexCountsAttr())
    source.input.indices = numbers(mesh.GetFaceVertexIndicesAttr())
    guard isWhole(source.input) else { throw .broken }

    let creases = Kraken.SceneEdit.creases(mesh, .Default())
    source.creases = zip(creases.edges, creases.sharpness).map { Crease(edge: $0, sharpness: $1) }
    source.sharp = edges(numbers(prim.attribute(named: Kraken.SceneEdit.sharpEdgesName)))
    source.cornerPoints = numbers(mesh.GetCornerIndicesAttr())
    guard source.pinned.allSatisfy({ source.input.points.indices.contains(Int($0)) }) else { throw .broken }

    source.input.holes = Set(numbers(mesh.GetHoleIndicesAttr()).map(Int.init))
    source.input.pinned = source.pinned
    source.input.groups = groups(prim, faces: source.input.counts.count)
    source.input.uvs = primvar(prim,
                               Tf.Token.primaryUVSet.string,
                               as: Vt.Vec2fArray.self,
                               source.input)?.map(\.simd) ?? []

    let normals = normals(prim, mesh, source.input)
    source.writesNormals = normals == nil && !isSubdivided(mesh)
    source.input.normals = normals ?? Kraken.SceneEdit.smoothNormals(source.input.points,
                                                                     source.input.counts,
                                                                     source.input.indices)
    return source
  }

  /// Writes the thinned mesh over the one it was read from, in whichever layer is being edited.
  @discardableResult
  nonisolated static func write(_ stage: UsdStage,
                                _ path: String,
                                _ source: Source,
                                _ result: Result) -> Bool
  {
    Kraken.Authoring.edit(stage, path)
    { prim, _ in
      let mesh = Pixar.UsdGeomMesh(prim)

      for primvar in Pixar.UsdGeomPrimvarsAPI(prim).GetPrimvars()
      {
        carry(prim, primvar, result)
      }
      writeNormals(mesh, source, result)
      writeFaceSets(prim, result)
      writeSurface(mesh, source, result)
      writeEdges(prim,
                 mesh,
                 source,
                 result)

      // triangles subdivide with loop
      if isSubdivided(mesh)
      {
        mesh.CreateSubdivisionSchemeAttr(Pixar.VtValue(), false).set(Tf.Token("loop"), at: .Default())
      }
      return true
    }
  }
}

// MARK: reading

private extension Kraken.Decimate
{
  nonisolated static func isSubdivided(_ mesh: Pixar.UsdGeomMesh) -> Bool
  {
    mesh.GetSubdivisionSchemeAttr().get(Tf.Token.self) != Tf.Token.none_
  }

  /// Returns whether every corner belongs to a face and names a point that is there.
  nonisolated static func isWhole(_ input: Input) -> Bool
  {
    input.counts.reduce(0) { $0 + Int($1) } == input.indices.count
      && input.indices.allSatisfy { input.points.indices.contains(Int($0)) }
  }

  nonisolated static func numbers(_ attribute: Usd.Attribute?) -> [Int32]
  {
    attribute?.get(Vt.IntArray.self).map { Array($0) } ?? []
  }

  /// Returns the edges in a list that names their points one after another.
  nonisolated static func edges(_ points: [Int32]) -> [SIMD2<Int32>]
  {
    let size = MemoryLayout<SIMD2<Int32>>.size
    return points.withUnsafeBytes
    { bytes in
      (0 ..< bytes.count / size).map { bytes.loadUnaligned(fromByteOffset: $0 * size, as: SIMD2<Int32>.self) }
    }
  }

  /// Returns the face sets under a mesh.
  nonisolated static func faceSets(_ prim: UsdPrim) -> [UsdPrim]
  {
    var sets: [UsdPrim] = []
    var children = prim.GetAllChildren()
    while let child = children.next()
    {
      if child.isA(.geomSubset) { sets.append(child) }
    }
    return sets
  }

  /// Returns what each number in a face set stands for, which is a face unless the set says otherwise.
  nonisolated static func kind(_ set: UsdPrim) -> String
  {
    set.attribute(named: Tf.Token("elementType"))?.get(Tf.Token.self)?.string ?? "face"
  }

  /// Numbers the faces so that two of them only match when they are in all the same face sets.
  nonisolated static func groups(_ prim: UsdPrim,
                                 faces: Int) -> [Int32]
  {
    let sets = faceSets(prim).filter { kind($0) == "face" }
    guard !sets.isEmpty else { return [] }

    var names: [SIMD2<Int32>: Int32] = [:]
    var groups = [Int32](repeating: 0, count: faces)
    for (s, set) in sets.enumerated()
    {
      let members = numbers(set.attribute(named: Tf.Token("indices")))
      for face in members.map(Int.init) where groups.indices.contains(face)
      {
        let key = SIMD2(groups[face], Int32(s))
        let name = names[key] ?? Int32(names.count + 1)
        names[key] = name
        groups[face] = name
      }
    }
    return groups
  }

  /// Returns the elements at `places`, each of them `size` values long, or nil when one of them isn't there.
  nonisolated static func pick<Values: Vt.ArrayValue>(_ values: Values,
                                                      _ places: [Int32],
                                                      size: Int = 1) -> [Values.Element]?
  {
    guard let first = places.min(),
          let last = places.max(),
          first >= 0,
          (Int(last) + 1) * size <= values.size() else { return nil }

    return values.withContiguousStorageIfAvailable
    { values in
      size == 1
        ? places.map { values[Int($0)] }
        : places.flatMap { values[Int($0) * size ..< (Int($0) + 1) * size] }
    }
  }

  /// Returns the value of every corner, for values that are spread over the points or the corners.
  nonisolated static func corners<Values: Vt.ArrayValue>(_ values: Values,
                                                         _ interpolation: Tf.Token,
                                                         lookup: [Int32] = [],
                                                         _ input: Input) -> [Values.Element]?
  {
    let places: [Int32]
    switch interpolation.string
    {
      case "vertex",
           "varying": places = input.indices
      case "faceVarying": places = Array(0 ..< Int32(input.indices.count))
      default: return nil
    }

    guard !lookup.isEmpty else { return pick(values, places) }
    guard places.allSatisfy({ lookup.indices.contains(Int($0)) }) else { return nil }

    return pick(values, places.map { lookup[Int($0)] })
  }

  nonisolated static func primvar<Values: Usd.Value & Vt.ArrayValue>(_ prim: UsdPrim,
                                                                     _ name: String,
                                                                     as _: Values.Type,
                                                                     _ input: Input) -> [Values.Element]?
  {
    guard let values = prim.attribute(named: Tf.Token("primvars:" + name))?.get(Values.self) else { return nil }

    return corners(values,
                   Pixar.UsdGeomPrimvarsAPI(prim).GetPrimvar(Tf.Token(name)).GetInterpolation(),
                   lookup: numbers(prim.attribute(named: Tf.Token("primvars:\(name):indices"))),
                   input)
  }

  /// Returns the normals the mesh is shaded with, one for each corner, or nil when it has none of its own.
  nonisolated static func normals(_ prim: UsdPrim,
                                  _ mesh: Pixar.UsdGeomMesh,
                                  _ input: Input) -> [SIMD3<Float>]?
  {
    let own = primvar(prim,
                      "normals",
                      as: Vt.Vec3fArray.self,
                      input)
      ?? mesh.GetNormalsAttr().get(Vt.Vec3fArray.self).flatMap
      {
        corners($0, mesh.GetNormalsInterpolation(), input)
      }
    return own?.map(\.simd)
  }
}

// MARK: writing

private extension Kraken.Decimate
{
  /// Returns where each value of the thinned mesh was before, for the way a primvar is spread.
  nonisolated static func places(_ interpolation: Tf.Token,
                                 _ result: Result) -> [Int32]?
  {
    switch interpolation.string
    {
      case "vertex",
           "varying": result.points
      case "faceVarying": result.corners
      case "uniform": result.faces
      default: nil
    }
  }

  /// Keeps only the values of a primvar that the thinned mesh still uses.
  nonisolated static func carry(_ prim: UsdPrim,
                                _ primvar: Pixar.UsdGeomPrimvar,
                                _ result: Result)
  {
    let name = primvar.GetPrimvarName().string
    guard let places = places(primvar.GetInterpolation(), result),
          let attribute = prim.attribute(named: Tf.Token("primvars:" + name)),
          attribute.hasAuthoredValue else { return }

    let lookup = prim.attribute(named: Tf.Token("primvars:\(name):indices"))
    let indices = numbers(lookup)
    let isLookedUp = !indices.isEmpty
    guard !isLookedUp || places.allSatisfy({ indices.indices.contains(Int($0)) }) else { return }

    let elements = isLookedUp ? places.map { indices[Int($0)] } : places
    let size = max(Int(primvar.GetElementSize()), 1)

    func keep<Values: Usd.Value & Vt.ArrayValue>(_: Values.Type) -> Bool
    {
      guard let old = attribute.get(Values.self),
            let kept = pick(old,
                            elements,
                            size: size) else { return false }
      return attribute.set(Values(kept), at: .Default())
    }

    let isKept: Bool = switch primvar.__GetTypeNameUnsafe().GetAsToken().string
    {
      case "float[]": keep(Vt.FloatArray.self)
      case "int[]": keep(Vt.IntArray.self)
      case "float2[]",
           "texCoord2f[]": keep(Vt.Vec2fArray.self)
      case "float3[]",
           "color3f[]",
           "normal3f[]",
           "point3f[]",
           "vector3f[]",
           "texCoord3f[]": keep(Vt.Vec3fArray.self)
      case "float4[]",
           "color4f[]": keep(Vt.Vec4fArray.self)
      default: false
    }

    if !isKept
    {
      // other kinds of values stay whole and are looked up by number
      _ = primvar.SetIndices(Vt.IntArray(elements), .Default())
    }
    else if isLookedUp
    {
      lookup?.Block()
    }
  }

  /// Keeps the normals of the corners that stay. The shading then still shows the detail of the dense mesh.
  nonisolated static func writeNormals(_ mesh: Pixar.UsdGeomMesh,
                                       _ source: Source,
                                       _ result: Result)
  {
    var mesh = mesh
    guard source.writesNormals || mesh.GetNormalsAttr().hasAuthoredValue else { return }

    let normals = result.corners.map { Gf.Vec3f(source.input.normals[Int($0)]) }
    mesh.GetNormalsAttr().set(Vt.Vec3fArray(normals), at: .Default())
    _ = mesh.SetNormalsInterpolation(.faceVarying)
  }

  /// Points every face set at the faces of it that stay.
  nonisolated static func writeFaceSets(_ prim: UsdPrim,
                                        _ result: Result)
  {
    for set in faceSets(prim)
    {
      let places: [Int32]
      switch kind(set)
      {
        case "face": places = result.faces
        case "point": places = result.points
        default: continue
      }

      guard let members = set.attribute(named: Tf.Token("indices")) else { continue }

      let old = Set(numbers(members))
      let new = places.indices.filter { old.contains(places[$0]) }.map { Int32($0) }
      members.set(Vt.IntArray(new), at: .Default())
    }
  }

  /// Writes the points and the triangles between them.
  nonisolated static func writeSurface(_ mesh: Pixar.UsdGeomMesh,
                                       _ source: Source,
                                       _ result: Result)
  {
    let points = Vt.Vec3fArray(result.points.map { Gf.Vec3f(source.input.points[Int($0)]) })
    mesh.GetPointsAttr().set(points, at: .Default())
    mesh.GetFaceVertexCountsAttr().set(Vt.IntArray(result.triangles.map { _ in Int32(3) }), at: .Default())
    mesh.GetFaceVertexIndicesAttr().set(Vt.IntArray(Kraken.SceneEdit.flat(result.triangles)),
                                        at: .Default())
    mesh.GetHoleIndicesAttr().Clear()

    var extent = Vt.Vec3fArray()
    if Pixar.UsdGeomPointBased.ComputeExtent(points, &extent)
    {
      mesh.GetExtentAttr().set(extent, at: .Default())
    }
  }

  /// Renumbers the creases, the sharp edges and the corners, whose points all stayed.
  nonisolated static func writeEdges(_ prim: UsdPrim,
                                     _ mesh: Pixar.UsdGeomMesh,
                                     _ source: Source,
                                     _ result: Result)
  {
    var numbers = [Int32](repeating: -1, count: source.input.points.count)
    for (new, old) in result.points.enumerated()
    {
      numbers[Int(old)] = Int32(new)
    }

    /// an edge whose faces were all hidden is gone with them
    func renumbered(_ edge: SIMD2<Int32>) -> SIMD2<Int32>?
    {
      let new = SIMD2(numbers[Int(edge.x)], numbers[Int(edge.y)])
      return any(new .< 0) ? nil : new
    }

    func list(_ edges: [SIMD2<Int32>]) -> Vt.IntArray
    {
      Vt.IntArray(Kraken.SceneEdit.flat(edges))
    }

    if !source.creases.isEmpty
    {
      let kept = source.creases.compactMap
      { crease in
        renumbered(crease.edge).map { Crease(edge: $0, sharpness: crease.sharpness) }
      }
      mesh.GetCreaseIndicesAttr().set(list(kept.map(\.edge)), at: .Default())
      mesh.GetCreaseLengthsAttr().set(Vt.IntArray(kept.map { _ in Int32(2) }), at: .Default())
      mesh.GetCreaseSharpnessesAttr().set(Vt.FloatArray(kept.map(\.sharpness)), at: .Default())
    }

    if !source.sharp.isEmpty
    {
      prim.attribute(named: Kraken.SceneEdit.sharpEdgesName)?.set(list(source.sharp.compactMap(renumbered)),
                                                                  at: .Default())
    }

    if !source.cornerPoints.isEmpty
    {
      let kept = source.cornerPoints.indices.filter { numbers[Int(source.cornerPoints[$0])] >= 0 }
      let corners = kept.map { numbers[Int(source.cornerPoints[$0])] }
      mesh.GetCornerIndicesAttr().set(Vt.IntArray(corners), at: .Default())

      let sharpness = mesh.GetCornerSharpnessesAttr()
      if let old = sharpness.get(Vt.FloatArray.self), let left = pick(old, kept.map { Int32($0) })
      {
        sharpness.set(Vt.FloatArray(left), at: .Default())
      }
    }
  }
}
