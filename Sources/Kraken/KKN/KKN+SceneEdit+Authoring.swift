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

extension Kraken.SceneEdit
{
  nonisolated static func vec3fArray(_ points: [SIMD3<Float>]) -> Pixar.VtVec3fArray
  {
    let vectors = points.map { Pixar.GfVec3f($0.x, $0.y, $0.z) }
    return vectors.withUnsafeBufferPointer { Overlay.vtArray($0.baseAddress, $0.count) }
  }

  /// Returns the numbers of these vectors one after another, which is how usd lists edges and triangles.
  nonisolated static func flat<Vector: SIMD>(_ vectors: [Vector]) -> [Vector.Scalar]
  {
    let size = Vector.scalarCount
    return Array(unsafeUninitializedCapacity: vectors.count * size)
    { numbers, count in
      for (i, vector) in vectors.enumerated()
      {
        for k in 0 ..< size
        {
          numbers.initializeElement(at: i * size + k, to: vector[k])
        }
      }
      count = vectors.count * size
    }
  }

  /// Returns the vectors that a flat list of numbers holds, leaving out an unfinished one at the end.
  nonisolated static func vectors<Vector: SIMD>(_ numbers: [Vector.Scalar],
                                                as _: Vector.Type) -> [Vector]
  {
    let size = Vector.scalarCount
    return (0 ..< numbers.count / size).map { Vector(numbers[$0 * size ..< ($0 + 1) * size]) }
  }

  nonisolated static func intArray(_ values: [Int32]) -> Pixar.VtIntArray
  {
    values.withUnsafeBufferPointer { Overlay.vtArray($0.baseAddress, $0.count) }
  }

  nonisolated static func floatArray(_ values: [Float]) -> Pixar.VtFloatArray
  {
    values.withUnsafeBufferPointer { Overlay.vtArray($0.baseAddress, $0.count) }
  }

  /// Returns face varying normals smoothed across edges flatter than `angle` degrees, and sharp elsewhere and along
  /// every edge in `sharp`.
  nonisolated static func smoothNormals(_ points: [SIMD3<Float>],
                                        _ counts: [Int32],
                                        _ indices: [Int32],
                                        angle: Float = 40,
                                        sharp: Set<Kraken.Edge> = []) -> [SIMD3<Float>]
  {
    var faces: [[Int]] = []
    faces.reserveCapacity(counts.count)
    var offset = 0
    for count in counts.map(Int.init)
    {
      faces.append(indices[offset ..< offset + count].map(Int.init))
      offset += count
    }

    let weighted = faces.map { Kraken.PrimitiveShape.newell(points, $0) }
    let unit = weighted.map { Akari.Math.length($0) > 0 ? Akari.Math.unit($0) : SIMD3<Float>(0, 0, 1) }

    var around = [[Int]](repeating: [], count: points.count)
    for (f, face) in faces.enumerated()
    {
      for v in face where v < points.count
      {
        around[v].append(f)
      }
    }

    let limit = cos(angle * .pi / 180)
    var normals: [SIMD3<Float>] = []
    normals.reserveCapacity(indices.count)

    for (f, face) in faces.enumerated()
    {
      for v in face
      {
        guard v < points.count
        else
        {
          normals.append(unit[f])
          continue
        }

        var sum = SIMD3<Float>.zero
        if sharp.isEmpty
        {
          for g in around[v] where Akari.Math.dot(unit[f], unit[g]) >= limit
          {
            sum += weighted[g]
          }
        }
        else
        {
          for g in fan(of: f,
                       around: v,
                       faces,
                       around[v],
                       unit,
                       limit,
                       sharp)
          {
            sum += weighted[g]
          }
        }

        normals.append(Akari.Math.length(sum) > 0 ? Akari.Math.unit(sum) : unit[f])
      }
    }

    return normals
  }

  /// Returns the faces around `v` that `f` reaches across edges that aren't sharp and whose faces meet flatter than
  /// `limit`.
  private nonisolated static func fan(of f: Int,
                                      around v: Int,
                                      _ faces: [[Int]],
                                      _ touching: [Int],
                                      _ unit: [SIMD3<Float>],
                                      _ limit: Float,
                                      _ sharp: Set<Kraken.Edge>) -> [Int]
  {
    func neighbors(_ g: Int) -> Set<Int>
    {
      let face = faces[g]
      guard let i = face.firstIndex(of: v) else { return [] }
      return [
        face[(i + face.count - 1) % face.count],
        face[(i + 1) % face.count],
      ]
    }

    var reached = [f]
    var seen: Set<Int> = [f]
    var head = 0

    while head < reached.count
    {
      let c = reached[head]
      head += 1

      let sides = neighbors(c)
      for g in touching where !seen.contains(g) && Akari.Math.dot(unit[c], unit[g]) >= limit
      {
        let shared = sides.intersection(neighbors(g))
        guard shared.contains(where: { !sharp.contains(Kraken.Edge(v, $0)) }) else { continue }
        seen.insert(g)
        reached.append(g)
      }
    }

    return reached
  }

  /// Writes points, faces, auto smoothed normals split at sharp edges, and creases as pairs of verts.
  nonisolated static func author(_ mesh: Pixar.UsdGeomMesh,
                                 _ points: [SIMD3<Float>],
                                 _ counts: [Int32],
                                 _ indices: [Int32],
                                 creases: [Int32] = [],
                                 creaseSharpness: [Float] = [],
                                 sharp: [Int32] = [],
                                 seams: [Int32] = [],
                                 uvs: [SIMD2<Float>] = [])
  {
    var mesh = mesh
    let normals = smoothNormals(points,
                                counts,
                                indices,
                                sharp: Kraken.Edge.set(sharp))
    let p = vec3fArray(points)
    let time = Pixar.UsdTimeCode.Default()

    USDChanges.batched(on: mesh.GetPrim())
    {
      _ = mesh.GetPointsAttr().Set(p, time)
      _ = mesh.GetFaceVertexCountsAttr().Set(intArray(counts), time)
      _ = mesh.GetFaceVertexIndicesAttr().Set(intArray(indices), time)
      _ = mesh.GetNormalsAttr().Set(vec3fArray(normals), time)
      _ = mesh.SetNormalsInterpolation(.faceVarying)

      var extent = Pixar.VtVec3fArray()
      if Pixar.UsdGeomPointBased.ComputeExtent(p, &extent) { _ = mesh.GetExtentAttr().Set(extent, time) }

      // Creases are only rewritten where there are creases now or were before, so plain meshes stay plain.
      let creaseIndices = mesh.GetCreaseIndicesAttr()
      if !creaseSharpness.isEmpty || creaseIndices.HasAuthoredValue()
      {
        _ = creaseIndices.Set(intArray(creases), time)
        _ = mesh.GetCreaseLengthsAttr().Set(intArray([Int32](repeating: 2,
                                                             count: creaseSharpness.count)), time)
        _ = mesh.GetCreaseSharpnessesAttr().Set(floatArray(creaseSharpness), time)
      }

      let prim = mesh.GetPrim()
      writePairs(sharp, to: prim, sharpEdgesName)
      writePairs(seams, to: prim, seamsName)
      if !uvs.isEmpty { writeUVs(flat(uvs), to: prim) }
    }
  }

  /// Keeps edges on a mesh as pairs of verts. A mesh that never had any stays plain.
  nonisolated static func writePairs(_ pairs: [Int32],
                                     to prim: UsdPrim,
                                     _ name: Tf.Token)
  {
    if pairs.isEmpty, prim.attribute(named: name) == nil { return }
    guard let edges = prim.attribute(named: name) ?? prim.createAttribute(name: name,
                                                                          typeName: .intArray) else { return }

    _ = edges.Set(intArray(pairs), Pixar.UsdTimeCode.Default())
  }

  nonisolated static func uniqueChild(_ stage: UsdStage,
                                      _ parent: Pixar.SdfPath,
                                      _ base: String) -> Pixar.SdfPath
  {
    var name = String(base.map { $0.isLetter || $0.isNumber || $0 == "_" ? $0 : "_" })
    if name.first?.isNumber ?? true { name = "_" + name }

    var path = parent.AppendChild(Tf.Token(name))
    var i = 1

    while stage.getPrim(at: path).isValid
    {
      path = parent.AppendChild(Tf.Token(name + String(format: "_%03d", i)))
      i += 1
    }

    return path
  }

  /// Applies MaterialBindingAPI in the never saved session layer to prims that bind without it, since hydra ignores
  /// those bindings.
  nonisolated static func adoptLegacyBindings(_ stage: UsdStage,
                                              under root: UsdPrim? = nil)
  {
    let names = [
      Tf.Token("material:binding"),
      Tf.Token("material:binding:preview"),
      Tf.Token("material:binding:full"),
    ]
    var found: [UsdPrim] = []

    func visit(_ prim: UsdPrim)
    {
      let binds = !prim.IsPseudoRoot() && names.contains { prim.HasRelationship($0) }
      if binds, !prim.hasAPI(.materialBindingAPI) { found.append(prim) }

      // An instance's prims are shared, so its prototype can't take an opinion from here.
      guard !prim.isInstance else { return }
      for child in children(prim)
      {
        visit(child)
      }
    }

    visit(root ?? stage.GetPseudoRoot())
    guard !found.isEmpty else { return }

    let previous = Kraken.Authoring.editTarget(stage)
    stage.SetEditTarget(Kraken.Authoring.target(stage.GetSessionLayer()))
    defer { stage.SetEditTarget(previous) }

    USDChanges.batched { found.forEach { _ = UsdShade.MaterialBindingAPI.apply($0) } }
  }

  /// Adds an item of `kind` from the shift a menu at `xyz` in the department layer.
  nonisolated static func add(_ stage: UsdStage,
                              _ kind: Kraken.AddKind,
                              at xyz: SIMD3<Double>,
                              options: Kraken.AddOptions = .standard,
                              under parentPath: String? = nil) -> String
  {
    let destination = home(stage, under: parentPath)
    let path = uniqueChild(stage, destination.path, kind.name)

    return Kraken.Authoring.inDepartment(stage, for: path)
    { () -> String in
      let unit = units(stage)
      let up = yUp(stage)
      let any = Pixar.VtValue()
      var oriented = false
      let prim: UsdPrim

      switch kind
      {
        case .point,
             .spot:
          let light = UsdLux.SphereLight.define(stage, path: path)
          light.CreateRadiusAttr(any, false).set(0.1 * unit)
          light.CreateIntensityAttr(any, false).set(kind == .spot ? Float(400) : Float(100))
          light.CreateTreatAsPointAttr(any, false).set(false)
          if kind == .spot
          {
            let shaping = Pixar.UsdLuxShapingAPI.Apply(light.GetPrim())
            shaping.CreateShapingConeAngleAttr(any, false).set(Float(45))
            shaping.CreateShapingConeSoftnessAttr(any, false).set(Float(0.15))
            oriented = true
          }

          prim = light.GetPrim()
        case .sun:
          let light = UsdLux.DistantLight.define(stage, path: path)
          light.CreateIntensityAttr(any, false).set(Float(50000))
          light.CreateAngleAttr(any, false).set(Float(0.526))
          prim = light.GetPrim()
          oriented = true
        case .area:
          let light = UsdLux.RectLight.define(stage, path: path)
          light.CreateWidthAttr(any, false).set(unit)
          light.CreateHeightAttr(any, false).set(unit)
          light.CreateIntensityAttr(any, false).set(Float(50))
          prim = light.GetPrim()
          oriented = true
        case .tube:
          // A tube of light along its local x axis.
          let light = UsdLux.CylinderLight.define(stage, path: path)
          light.CreateRadiusAttr(any, false).set(Float(0.05 * unit))
          light.CreateLengthAttr(any, false).set(Float(unit))
          light.CreateIntensityAttr(any, false).set(Float(100))
          prim = light.GetPrim()
        case .dome:
          // An even white world until a texture is picked for it.
          let light = UsdLux.DomeLight.define(stage, path: path)
          light.CreateIntensityAttr(any, false).set(Float(1))
          prim = light.GetPrim()
        case .camera:
          let camera = UsdGeom.Camera.define(stage, path: path)
          camera.CreateFocalLengthAttr(any, false).set(Float(50))
          camera.CreateHorizontalApertureAttr(any, false).set(Float(36))
          camera.CreateVerticalApertureAttr(any, false).set(Float(24))
          _ = camera.CreateClippingRangeAttr(any, false).Set(Pixar.GfVec2f(0.1 * unit, 1000 * unit), Pixar.UsdTimeCode.Default())
          prim = camera.GetPrim()
          oriented = true
        case .sound:
          prim = UsdMedia.SpatialAudio.define(stage, path: path).GetPrim()
        case .empty:
          prim = UsdGeom.Xform.define(stage, path: path).GetPrim()
        case .armature,
             .human:
          prim = armature(stage,
                          at: path,
                          human: kind == .human,
                          length: options.bone,
                          unit: unit,
                          yUp: up)
        default:
          let shape = Kraken.PrimitiveShape.named(kind, options)
          let mesh = UsdGeom.Mesh.define(stage, path: path)
          _ = mesh.CreateSubdivisionSchemeAttr(any, false).Set(Tf.Token.none_, Pixar.UsdTimeCode.Default())
          author(mesh,
                 shape.points.map { toStage($0, unit: unit, yUp: up) },
                 shape.faces.map { Int32($0.count) },
                 shape.faces.flatMap { $0.map(Int32.init) },
                 uvs: shape.places)

          // A sheet has no inside, so it shows from both sides, as it does while modeling.
          if [.plane, .grid, .circle].contains(kind) { _ = mesh.CreateDoubleSidedAttr(any, false).Set(true, Pixar.UsdTimeCode.Default()) }
          prim = mesh.GetPrim()
      }

      place(prim,
            at: xyz,
            in: destination,
            facingDown: oriented && up)
      return path.string
    }
  }

  /// Returns where new prims go: under the requested parent, otherwise under the default prim when it can hold
  /// children, and otherwise at the root.
  nonisolated static func home(_ stage: UsdStage,
                               under parentPath: String?) -> (prim: UsdPrim, path: Pixar.SdfPath)
  {
    let home = parentPath.map { $0 == "/" ? UsdPrim() : stage.GetPrimAtPath(Sdf.Path($0)) } ?? stage.GetDefaultPrim()
    let nested = home.isValid
      && home.isA(.xformable)
      && !home.isInstance
    return (nested ? home : UsdPrim(), home.isValid ? home.GetPath() : Sdf.Path.absoluteRootPath())
  }

  /// Returns whether a new prim goes inside `path` while it is the one selected prim. Only an xform, a scope or a prim
  /// without a type takes new prims this way. Otherwise the new prim goes where it would with nothing selected.
  nonisolated static func takesNewPrims(_ stage: UsdStage,
                                        _ path: String) -> Bool
  {
    let prim = stage.GetPrimAtPath(Sdf.Path(path))
    guard prim.isValid, !prim.isInstance, !prim.IsInstanceProxy() else { return false }

    let type = prim.typeName.string
    return type == "Xform"
      || type == "Scope"
      || type.isEmpty
  }

  /// Gives a new prim a transform that puts it at the world point xyz, inside its home prim.
  nonisolated static func place(_ prim: UsdPrim,
                                at xyz: SIMD3<Double>,
                                in home: (prim: UsdPrim, path: Pixar.SdfPath),
                                facingDown: Bool = false)
  {
    // m transforms column vectors, and the layout array writes its columns as the gf rows.
    var m = Akari.Math.Double4x4.identity
    if facingDown
    {
      m = Akari.Math.Double4x4(rows: [
        SIMD4(1, 0, 0, 0),
        SIMD4(0, 0, -1, 0),
        SIMD4(0, 1, 0, 0),
        SIMD4(0, 0, 0, 1),
      ]).transpose
    }
    m.columns.3 = SIMD4(xyz, 1)

    // The parent's whole world transform is undone, so the prim lands on xyz even under a scope, which has no
    // transform of its own but sits inside prims that do.
    var local = Kraken.Layout.array(m)
    let parent = prim.GetParent()
    if home.prim.isValid || (parent.isValid && !parent.IsPseudoRoot())
    {
      var cache = Pixar.UsdGeomXformCache(Pixar.UsdTimeCode.Default())
      let world = Kraken.Layout.matrix(rows(cache.GetLocalToWorldTransform(home.prim.isValid ? home.prim : parent)))
      local = Kraken.Layout.array(world.inverse * Kraken.Layout.matrix(local))
    }

    let op = UsdGeom.Xformable(prim).addXformOp(type: .transform, precision: .double)
    _ = op.Set(matrix(local), Pixar.UsdTimeCode.Default())
  }

  @discardableResult
  nonisolated static func setTransform(_ stage: UsdStage,
                                       _ path: String,
                                       _ local: [Double]) -> Bool
  {
    // Writing a static matrix would wipe out an animated transform, so the move is held in the session layer instead.
    if local.count == 16, let held = overrideTransform(stage, path, local) { return held }

    return Kraken.Authoring.edit(stage, path)
    { prim, _ in
      guard prim.isA(.xformable), local.count == 16 else { return false }

      let xformable = Pixar.UsdGeomXformable(prim)
      var resets = false
      let ops = xformable.GetOrderedXformOps(&resets)
      var op: Pixar.UsdGeomXformOp
      let single = ops.size() == 1 && ops[0].GetOpType() == .transform

      if single
      {
        op = ops[0]
      }
      else
      {
        _ = xformable.ClearXformOpOrder()
        op = xformable.addXformOp(type: .transform, precision: .double)
        if resets { _ = xformable.SetResetXformStack(true) }
      }

      return op.Set(matrix(local), Pixar.UsdTimeCode.Default())
    }
  }

  @discardableResult
  nonisolated static func setMesh(_ stage: UsdStage,
                                  _ path: String,
                                  _ points: [Float],
                                  _ counts: [Int32],
                                  _ indices: [Int32],
                                  creases: [Int32] = [],
                                  creaseSharpness: [Float] = [],
                                  sharp: [Int32] = [],
                                  seams: [Int32] = []) -> Bool
  {
    Kraken.Authoring.edit(stage, path)
    { prim, _ in
      guard prim.isA(.mesh) else { return false }

      let mesh = Pixar.UsdGeomMesh(prim)
      let old: Mesh = Self.mesh(stage, path, Pixar.UsdTimeCode.Default().GetValue())

      var p: [SIMD3<Float>] = []
      p.reserveCapacity(points.count / 3)
      for i in stride(from: 0,
                      to: points.count - 2,
                      by: 3)
      {
        p.append(SIMD3(points[i], points[i + 1], points[i + 2]))
      }

      let primvars = Pixar.UsdGeomPrimvarsAPI(prim)
      let sameTopology = old.counts == counts && old.indices == indices
      // A mesh bound to bones keeps following them, with its weights spread over the points it has now,
      // and a painted one keeps its paint, its uvs and its face sets.
      var skin: Kraken.SculptUSD.Skin?
      var paint: Kraken.SculptUSD.Paint?
      var kept: Kept?
      let normals = KeptNormals(prim, old)
      if !sameTopology || old.points.count != points.count
      {
        skin = Kraken.SculptUSD.Skin.read(prim, Pixar.UsdTimeCode.Default())
        paint = Kraken.SculptUSD.Paint.read(prim, Pixar.UsdTimeCode.Default())
        kept = Kept(stage,
                    prim,
                    path,
                    old)
        for primvar in primvars.GetPrimvars() where primvar.GetInterpolation() != .constant
        {
          #if compiler(>=6.4) && canImport(Usd)
            primvar.GetAttrConsuming().Block()
          #else
            primvar.GetAttr().Block()
          #endif

          let indicesAttr = primvar.GetIndicesAttr()
          if indicesAttr.isValid { indicesAttr.Block() }
        }
      }

      #if compiler(>=6.4) && canImport(Usd)
        let blocked = primvars.GetPrimvar(.normals).GetAttrConsuming()
      #else
        let blocked = primvars.GetPrimvar(.normals).GetAttr()
      #endif
      if blocked.isValid { blocked.Block() }

      author(mesh,
             p,
             counts,
             indices,
             creases: creases,
             creaseSharpness: creaseSharpness,
             sharp: sharp,
             seams: seams)
      skin?.spread(over: p,
                   on: prim,
                   Pixar.UsdTimeCode.Default())
      paint?.spread(over: p,
                    on: prim,
                    Pixar.UsdTimeCode.Default())
      kept?.put(on: stage,
                path,
                p,
                counts,
                indices)
      normals?.put(on: prim,
                   p,
                   counts,
                   indices)
      return true
    }
  }

  /// How much of a mesh shows through while modeling works on the cage under its stack.
  nonisolated static let ghostOpacity: Float = 0.14

  nonisolated static let displayOpacityName = Tf.Token("primvars:displayOpacity")

  /// Dims the mesh at `path` so the cage reads against it, or restores it, in the never saved session layer.
  nonisolated static func ghost(_ stage: UsdStage,
                                _ path: String,
                                on: Bool)
  {
    guard let prim = prim(stage, path), prim.isA(.mesh), !prim.IsInstanceProxy() else { return }

    Kraken.Authoring.inSession(stage)
    {
      var owner = prim
      guard on
      else
      {
        _ = owner.RemoveProperty(displayOpacityName)
        return
      }

      let primvar = Pixar.UsdGeomPrimvarsAPI(prim)
        .CreatePrimvar(Tf.Token("displayOpacity"),
                       .floatArray,
                       .constant,
                       -1)
      _ = primvar.Set(floatArray([ghostOpacity]), Pixar.UsdTimeCode.Default())
    }
  }

  nonisolated static func isMesh(_ stage: UsdStage,
                                 _ path: String) -> Bool
  {
    guard let prim = prim(stage, path) else { return false }

    return prim.isA(.mesh) && !prim.IsInstanceProxy()
  }

  /// Shades the mesh smoothly across its faces or flat on each one, by writing the normals it shades with.
  @discardableResult
  nonisolated static func shade(_ stage: UsdStage,
                                _ path: String,
                                smooth: Bool,
                                time: Double) -> Bool
  {
    let data = mesh(stage, path, time)
    guard data.valid else { return false }

    let points = stride(from: 0,
                        to: data.points.count - 2,
                        by: 3)
      .map { SIMD3<Float>(data.points[$0], data.points[$0 + 1], data.points[$0 + 2]) }
    let shared = smooth ? pointNormals(smoothNormals(points,
                                                     data.counts,
                                                     data.indices,
                                                     angle: 180),
                                       data.indices,
                                       count: points.count) : []

    return Kraken.Authoring.edit(stage, path)
    { prim, _ in
      guard prim.isA(.mesh) else { return false }

      // A smooth mesh has one normal at a point whichever face asks for it, and one without any is flat, so neither has
      // to keep one for every corner.
      var mesh = Pixar.UsdGeomMesh(prim)
      let normals = mesh.GetNormalsAttr()
      if smooth
      {
        _ = normals.Set(vec3fArray(shared), Pixar.UsdTimeCode.Default())
        _ = mesh.SetNormalsInterpolation(.vertex)
      }
      else
      {
        normals.Block()
      }

      // Shading everything smooth means no edge is held hard anymore.
      if smooth, let edges = prim.attribute(named: sharpEdgesName), edges.HasAuthoredValue()
      {
        _ = edges.Set(intArray([]), Pixar.UsdTimeCode.Default())
      }

      return true
    }
  }

  /// One normal for every point, taken from the first corner that names it.
  private nonisolated static func pointNormals(_ corners: [SIMD3<Float>],
                                               _ indices: [Int32],
                                               count: Int) -> [SIMD3<Float>]
  {
    var normals = [SIMD3<Float>](repeating: SIMD3(0, 1, 0), count: count)
    for (corner, index) in zip(corners, indices).reversed()
    {
      normals[Int(index)] = corner
    }
    return normals
  }

  /// Returns whether the department layer alone made the prim, with its spec and every arc on it authored there, so
  /// that deleting it removes it. The session layer doesn't count, since it only holds what the viewport shows for a
  /// while, like a pose or a modifier's result, and `erase` clears it too.
  nonisolated static func ownsAlone(_ stage: UsdStage,
                                    _ prim: UsdPrim) -> Bool
  {
    let department = Kraken.Authoring.identifier(Kraken.Authoring.department(stage))
    let session = Kraken.Authoring.identifier(stage.GetSessionLayer())
    for layer in stage.GetLayerStack(false) where Kraken.Authoring.identifier(layer) != department
    {
      if layer.pointee.HasSpec(prim.GetPath()) { return false }
    }

    // Arcs that the asset itself composes are its own business, so only the ones the stage's layers author count.
    var filter = Pixar.UsdPrimCompositionQuery.Filter()
    filter.arcIntroducedFilter = .IntroducedInRootLayerStack
    var query = Pixar.UsdPrimCompositionQuery(prim, filter)
    let path = prim.GetPath().string
    for arc in query.GetCompositionArcs() where arc.GetArcType() != Pixar.PcpArcTypeRoot
    {
      let layer = Kraken.Authoring.identifier(arc.GetIntroducingLayer())
      if layer == session { continue }
      guard layer == department, arc.GetIntroducingPrimPath().string == path
      else { return false }
    }

    return true
  }

  /// Removes a prim that the department layer made, along with what the session layer holds for it. A spec left in the
  /// session layer would keep an empty prim in its place.
  nonisolated static func erase(_ stage: UsdStage,
                                _ path: Sdf.Path)
  {
    if stage.GetSessionLayer().pointee.HasSpec(path) { Kraken.Authoring.inSession(stage) { _ = stage.RemovePrim(path) } }
    Kraken.Authoring.inDepartment(stage, for: path) { _ = stage.RemovePrim(path) }
  }

  /// Deletes what the department layer made and deactivates what it didn't, the way a shot prunes. Returns false for a
  /// prim that another file brings in, which can only be turned off.
  @discardableResult
  nonisolated static func remove(_ stage: UsdStage,
                                 _ path: String) -> Bool
  {
    guard let prim = prim(stage, path), !prim.IsInstanceProxy() else { return false }

    if ownsAlone(stage, prim)
    {
      erase(stage, prim.GetPath())
      return true
    }

    Kraken.Authoring.inDepartment(stage)
    {
      prim.SetCustomDataByKey(deletedKey, Pixar.VtValue(true))
      _ = prim.SetActive(false)
    }
    return false
  }

  /// Deletes the prims at `paths`, then removes each group that the delete leaves without children, walking up while
  /// each parent is left empty. It returns the groups it removed. A group that was already empty before the delete is
  /// never removed, because only the parents of the deleted prims are looked at.
  @discardableResult
  nonisolated static func remove(_ stage: UsdStage,
                                 _ paths: [String]) -> [String]
  {
    let parents = paths.map { Sdf.Path($0).GetParentPath().string }
    for path in paths
    {
      remove(stage, path)
    }

    let groups = removeEmptyGroups(stage, startingAt: parents)
    clearMissingDefaultPrim(stage)
    return groups
  }

  /// Clears the default prim when the prim it names is gone, in the same undo step as the delete, so that it never
  /// points at nothing. Saving picks a new one when the scene is left with a single root.
  nonisolated static func clearMissingDefaultPrim(_ stage: UsdStage)
  {
    guard stage.getRootLayer().pointee.HasDefaultPrim(), !stage.GetDefaultPrim().isValid else { return }

    _ = setStageMetadata(stage, defaultPrim: "/")
  }

  /// Removes the groups at `paths` that are empty and that nothing needs, and then their parents in turn while each one
  /// is left empty. It returns the groups it removed.
  nonisolated static func removeEmptyGroups(_ stage: UsdStage,
                                            startingAt paths: [String]) -> [String]
  {
    let targeted = Set(Pixar.HdAkariTargetedPrims(stage).map { String($0) })
    var removed: [String] = []

    // The deepest groups go first, so that a parent is only looked at once the groups inside it are gone.
    var pending = Array(Set(paths))
    func depth(_ path: String) -> Int
    {
      path.split(separator: "/").count
    }
    while !pending.isEmpty
    {
      pending.sort { depth($0) < depth($1) }
      let path = pending.removeLast()
      guard path != "/", let group = prim(stage, path), isUnneededEmptyGroup(stage, group, targeted: targeted)
      else { continue }

      remove(stage, path)
      removed.append(path)

      let parent = Sdf.Path(path).GetParentPath().string
      if !pending.contains(parent) { pending.append(parent) }
    }

    return removed
  }

  /// Removes every bare group on the stage that nothing needs, and then each parent that this leaves empty. It returns
  /// the groups it removed.
  nonisolated static func purgeEmptyGroups(_ stage: UsdStage) -> [String]
  {
    var bare: [String] = []
    for prim in stage.traverse() where isBareGroup(prim)
    {
      bare.append(prim.GetPath().string)
    }

    let groups = removeEmptyGroups(stage, startingAt: bare)
    clearMissingDefaultPrim(stage)
    return groups
  }

  /// Returns whether a group has no children and nothing needs it, so that it can go. A group stays when something
  /// points at it, when it has a kind, variants or composition arcs, when another layer has opinions on it, or when its
  /// transform is animated, since it then works as a locator. The default prim is an ordinary prim here, and the
  /// default prim is cleared when it goes.
  nonisolated static func isUnneededEmptyGroup(_ stage: UsdStage,
                                               _ prim: UsdPrim,
                                               targeted: Set<String>) -> Bool
  {
    guard prim.isValid, !prim.IsPseudoRoot(), !prim.IsInstanceProxy(), !prim.isInstance else { return false }

    let type = prim.typeName.string
    guard type == "Xform"
      || type == "Scope"
      || type.isEmpty else { return false }
    guard !hasAnyChild(prim) else { return false }

    let path = prim.GetPath().string
    if targeted.contains(path) { return false }
    if prim.HasAuthoredMetadata(Tf.Token("kind")) || prim.HasVariantSets() { return false }
    if prim.isA(.xformable), Pixar.UsdGeomXformable(prim).TransformMightBeTimeVarying() { return false }

    return ownsAlone(stage, prim)
  }

  /// Removes the materials that nothing on the stage binds anymore, along with the scopes that held only them. It
  /// returns the materials it removed and how many unused materials it kept. A material is kept when the department
  /// layer didn't make it on its own, because a material that another layer, a variant or a referenced file brings in
  /// can't be removed here. Deleting geometry never removes its material, so this is the only place where materials are
  /// cleared.
  nonisolated static func purgeUnusedMaterials(_ stage: UsdStage) -> (removed: [String], kept: Int)
  {
    let used = Set(Pixar.HdAkariMaterialsInUse(stage).map { String($0) })
    var removed: [String] = []
    var kept = 0

    // The traversal visits parents first, so a material inside a removed material has already been removed with it.
    for prim in stage.traverse() where prim.isA(.material) && !prim.IsInstanceProxy()
    {
      let path = prim.GetPath().string
      if used.contains(path) || removed.contains(where: { path.hasPrefix($0 + "/") }) { continue }

      guard ownsAlone(stage, prim)
      else
      {
        kept += 1
        continue
      }

      removed.append(path)
    }

    for path in removed
    {
      erase(stage, Sdf.Path(path))
    }

    // Remove the scopes that the purge left empty too, deepest first, since an empty looks scope is only clutter.
    var emptied = Set(removed.map { Sdf.Path($0).GetParentPath().string })
    while let path = emptied.max(by: { $0.count < $1.count })
    {
      emptied.remove(path)
      let parent = stage.GetPrimAtPath(Sdf.Path(path))
      guard parent.isValid,
            !parent.GetPath().IsAbsoluteRootPath(),
            parent.isA(.scope) || parent.typeName.IsEmpty(),
            Kraken.OutlinerScan.children(parent).isEmpty,
            ownsAlone(stage, parent)
      else { continue }

      erase(stage, parent.GetPath())
      emptied.insert(parent.GetPath().GetParentPath().string)
    }

    return (removed, kept)
  }

  nonisolated static func duplicate(_ stage: UsdStage,
                                    _ path: String) -> String
  {
    guard let prim = prim(stage, path), !prim.IsInstanceProxy() else { return "" }

    return Kraken.Authoring.inDepartment(stage)
    { () -> String in
      let department = Kraken.Authoring.department(stage)
      var base = prim.name.string
      if let cut = base.lastIndex(of: "_"),
         base.distance(from: cut, to: base.endIndex) == 4,
         base[base.index(after: cut)].isNumber
      {
        base = String(base[..<cut])
      }

      let target = uniqueChild(stage, prim.GetPath().GetParentPath(), base)
      let own = ownsAlone(stage, prim)

      if department.pointee.HasSpec(prim.GetPath())
      {
        if !target.GetParentPath().IsAbsoluteRootPath() { _ = Pixar.SdfCreatePrimInLayer(department, target.GetParentPath()) }
        _ = Pixar.SdfCopySpec(department,
                              prim.GetPath(),
                              department,
                              target)
      }

      if !own
      {
        let copy = stage.DefinePrim(target, prim.typeName)
        var references = copy.GetReferences()
        _ = references.AddInternalReference(prim.GetPath(),
                                            Pixar.SdfLayerOffset(offset: 0, scale: 1),
                                            Pixar.UsdListPositionBackOfPrependList)
      }

      return target.string
    }
  }

  /// Sets the visibility that the scene keeps, in the department layer.
  nonisolated static func setVisible(_ stage: UsdStage,
                                     _ path: String,
                                     _ visible: Bool)
  {
    Kraken.Authoring.edit(stage, path)
    { prim, _ in
      let imageable = Pixar.UsdGeomImageable(prim)
      if visible { imageable.MakeVisible(Pixar.UsdTimeCode.Default()) }
      else { imageable.MakeInvisible(Pixar.UsdTimeCode.Default()) }
      return true
    }
  }

  /// Hides or shows `path` in the viewport only, in the session layer.
  nonisolated static func setHidden(_ stage: UsdStage,
                                    _ path: String,
                                    _ hidden: Bool)
  {
    guard let prim = prim(stage, path) else { return }

    Kraken.Authoring.inSession(stage)
    {
      let imageable = Pixar.UsdGeomImageable(prim)
      if hidden { imageable.MakeInvisible(Pixar.UsdTimeCode.Default()) }
      else { imageable.MakeVisible(Pixar.UsdTimeCode.Default()) }
    }
  }

  @discardableResult
  nonisolated static func setLight(_ stage: UsdStage,
                                   _ path: String,
                                   size: Double,
                                   size2: Double,
                                   angle: Double) -> Bool
  {
    Kraken.Authoring.edit(stage, path)
    { prim, _ in
      let any = Pixar.VtValue()
      if prim.isA(.rectLight)
      {
        let light = Pixar.UsdLuxRectLight(prim)
        light.CreateWidthAttr(any, false).set(Float(size))
        light.CreateHeightAttr(any, false).set(Float(size2))
      }
      else if prim.isA(.diskLight)
      {
        Pixar.UsdLuxDiskLight(prim).CreateRadiusAttr(any, false).set(Float(size))
      }
      else if prim.isA(.sphereLight)
      {
        if prim.hasAPI(.shapingAPI), angle > 0
        {
          Pixar.UsdLuxShapingAPI(prim).CreateShapingConeAngleAttr(any, false).set(Float(angle))
        }
        else
        {
          Pixar.UsdLuxSphereLight(prim).CreateRadiusAttr(any, false).set(Float(size))
        }
      }
      else if prim.isA(.distantLight)
      {
        if angle > 0 { Pixar.UsdLuxDistantLight(prim).CreateAngleAttr(any, false).set(Float(angle)) }
      }
      else
      {
        return false
      }

      return true
    }
  }

  /// Turns an implicit primitive into the mesh it draws as, in place.
  @discardableResult
  nonisolated static func makeMesh(_ stage: UsdStage,
                                   _ path: String,
                                   _ time: Double) -> Bool
  {
    guard let prim = prim(stage, path), !prim.IsInstanceProxy() else { return false }
    if prim.isA(.mesh) { return true }
    guard let shape = implicitMesh(prim, time) else { return false }

    return Kraken.Authoring.edit(stage, path)
    { target, _ in
      _ = target.SetTypeName(.mesh)
      let mesh = Pixar.UsdGeomMesh(target)
      _ = mesh.CreateSubdivisionSchemeAttr(Pixar.VtValue(), false).Set(Tf.Token.none_, Pixar.UsdTimeCode.Default())
      author(mesh,
             shape.points,
             shape.counts,
             shape.indices,
             uvs: shape.uvs)
      return true
    }
  }

  /// Returns the mesh an implicit primitive draws as, in its own space, or nil for anything that isn't one.
  nonisolated static func implicitMesh(_ prim: UsdPrim,
                                       _ time: Double)
    -> (points: [SIMD3<Float>], counts: [Int32], indices: [Int32], uvs: [SIMD2<Float>])?
  {
    guard prim.isValid, !prim.isA(.mesh) else { return nil }

    let t = Pixar.UsdTimeCode(time)

    func double(_ attribute: Usd.Attribute) -> Double
    {
      var d = 1.0
      _ = attribute.Get(&d, t)
      return d
    }

    func axis(_ attribute: Usd.Attribute) -> Tf.Token
    {
      var token = Tf.Token.z
      _ = attribute.Get(&token, t)
      return token
    }

    var shape: Kraken.PrimitiveShape
    var scale = SIMD3<Float>(repeating: 1)
    var up = Tf.Token.z

    if prim.isA(.cube)
    {
      shape = Kraken.PrimitiveShape.named(.cube)
      scale = SIMD3(repeating: Float(double(Pixar.UsdGeomCube(prim).GetSizeAttr()) / 2))
    }
    else if prim.isA(.sphere)
    {
      shape = Kraken.PrimitiveShape.named(.uvsphere)
      scale = SIMD3(repeating: Float(double(Pixar.UsdGeomSphere(prim).GetRadiusAttr())))
    }
    else if prim.isA(.cylinder)
    {
      let cylinder = Pixar.UsdGeomCylinder(prim)
      shape = Kraken.PrimitiveShape.named(.cylinder)
      let r = Float(double(cylinder.GetRadiusAttr()))
      let h = Float(double(cylinder.GetHeightAttr()))
      scale = SIMD3(r, r, h / 2)
      up = axis(cylinder.GetAxisAttr())
    }
    else if prim.isA(.cone)
    {
      let cone = Pixar.UsdGeomCone(prim)
      shape = Kraken.PrimitiveShape.named(.cone)
      let r = Float(double(cone.GetRadiusAttr()))
      let h = Float(double(cone.GetHeightAttr()))
      scale = SIMD3(r, r, h / 2)
      up = axis(cone.GetAxisAttr())
    }
    else if prim.isA(.capsule)
    {
      let capsule = Pixar.UsdGeomCapsule(prim)
      shape = Kraken.PrimitiveShape.named(.uvsphere)
      let r = double(capsule.GetRadiusAttr())
      let h = double(capsule.GetHeightAttr())
      shape.points = shape.points.map { SIMD3($0.x, $0.y, $0.z + ($0.z >= 0 ? 1 : -1) * Float(h / 2 / r)) }
      scale = SIMD3(repeating: Float(r))
      up = axis(capsule.GetAxisAttr())
    }
    else if prim.isA(.plane)
    {
      let plane = Pixar.UsdGeomPlane(prim)
      shape = Kraken.PrimitiveShape.named(.plane)
      scale = SIMD3(Float(double(plane.GetWidthAttr()) / 2), Float(double(plane.GetLengthAttr()) / 2), 1)
      up = axis(plane.GetAxisAttr())
    }
    else
    {
      return nil
    }

    let points = shape.points.map
    { p -> SIMD3<Float> in
      let q = p * scale
      return up == .x ? SIMD3(q.z, q.x, q.y) : up == .y ? SIMD3(q.y, q.z, q.x) : q
    }

    return (points, shape.faces.map { Int32($0.count) }, shape.faces.flatMap { $0.map(Int32.init) }, shape.places)
  }
}
