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
import AkariRender
import CxxStdlib
import Foundation
import HdAkari
import HydraKit

extension Kraken.SceneEdit
{
  nonisolated static func prim(_ stage: UsdStage,
                               _ path: String) -> UsdPrim?
  {
    guard Pixar.SdfPath.IsValidPathString(std.string(path), nil) else { return nil }
    let prim = stage.GetPrimAtPath(Sdf.Path(path))
    return prim.isValid ? prim : nil
  }

  nonisolated static func numbers(_ v: Pixar.GfVec3d) -> [Double]
  {
    Array(UnsafeBufferPointer(start: v.GetArray(), count: 3))
  }

  nonisolated static func rows(_ m: Pixar.GfMatrix4d) -> [Double]
  {
    Array(UnsafeBufferPointer(start: m.GetArray(), count: 16))
  }

  nonisolated static func matrix(_ a: [Double]) -> Pixar.GfMatrix4d
  {
    Pixar.GfMatrix4d(a[0],
                     a[1],
                     a[2],
                     a[3],
                     a[4],
                     a[5],
                     a[6],
                     a[7],
                     a[8],
                     a[9],
                     a[10],
                     a[11],
                     a[12],
                     a[13],
                     a[14],
                     a[15])
  }

  nonisolated static func invisible(_ prim: UsdPrim,
                                    _ t: Pixar.UsdTimeCode) -> Bool
  {
    Pixar.UsdGeomImageable(prim).ComputeVisibility(t) == .invisible
  }

  nonisolated static func float(_ attribute: Usd.Attribute,
                                _ t: Pixar.UsdTimeCode) -> Double?
  {
    var f: Float = 0
    return attribute.Get(&f, t) ? Double(f) : nil
  }

  nonisolated static func children(_ prim: UsdPrim) -> [UsdPrim]
  {
    var range = prim.GetChildren()
    var out: [UsdPrim] = []
    while let child = range.next()
    {
      out.append(child)
    }
    return out
  }

  nonisolated static func hasAnyChild(_ prim: UsdPrim) -> Bool
  {
    var range = prim.GetAllChildren()
    return range.next() != nil
  }

  nonisolated static func isSound(_ prim: UsdPrim) -> Bool
  {
    prim.typeName == UsdMedia.SpatialAudio.schemaType
  }

  nonisolated static func isWidget(_ prim: UsdPrim) -> Bool
  {
    prim.isA(.camera)
      || prim.hasAPI(.lightAPI)
      || isSound(prim)
      || (prim.typeName == .xform
        && !prim.isInstance
        && !hasAnyChild(prim))
  }

  /// Returns whether a prim is a bare group: an xform, a scope or a prim without a type that holds nothing and has no
  /// attributes or relationships authored on it, so it does nothing in the scene. The outliner dims these, and Purge
  /// Empty Groups removes them.
  nonisolated static func isBareGroup(_ prim: UsdPrim) -> Bool
  {
    guard prim.isValid, !prim.isInstance, !prim.IsInstanceProxy() else { return false }

    let type = prim.typeName.string
    guard type == "Xform"
      || type == "Scope"
      || type.isEmpty else { return false }

    return !hasAnyChild(prim)
      && prim.GetAuthoredAttributes().empty()
      && prim.GetAuthoredRelationships().empty()
  }

  /// Returns whether the prim at `path` is a group: an xform, a scope or a prim without a type that holds other prims.
  nonisolated static func isGroup(_ stage: UsdStage,
                                  _ path: String) -> Bool
  {
    guard let prim = prim(stage, path), !prim.isInstance else { return false }

    let type = prim.typeName.string
    return (type == "Xform"
      || type == "Scope"
      || type.isEmpty) && hasAnyChild(prim)
  }

  /// Returns the cameras, lights and empties, which are drawn as viewport widgets.
  nonisolated static func widgetPaths(_ stage: UsdStage) -> [String]
  {
    var paths: [String] = []
    func visit(_ prim: UsdPrim)
    {
      for child in children(prim)
      {
        if child.isA(.camera)
          || child.hasAPI(.lightAPI)
          || isSound(child)
        {
          paths.append(child.GetPath().string)
          continue
        }
        if child.typeName == .xform, !child.isInstance, !hasAnyChild(child) { paths.append(child.GetPath().string) }
        visit(child)
      }
    }

    visit(stage.GetPseudoRoot())
    return paths
  }

  nonisolated static func widgets(_ stage: UsdStage,
                                  _ paths: [String],
                                  _ time: Double) -> [Object]
  {
    let t = Pixar.UsdTimeCode(time)
    var cache = Pixar.UsdGeomXformCache(t)
    return paths.compactMap
    { path -> Object? in
      guard let prim = prim(stage, path), prim.IsActive(), !invisible(prim, t) else { return nil }
      var o = Object(path: path, world: rows(cache.GetLocalToWorldTransform(prim)))
      if prim.isA(.camera)
      {
        let camera = Pixar.UsdGeomCamera(prim)
        o.kind = .camera
        o.focalLength = float(camera.GetFocalLengthAttr(), t) ?? 0
        o.horizontalAperture = float(camera.GetHorizontalApertureAttr(), t) ?? 0
        o.verticalAperture = float(camera.GetVerticalApertureAttr(), t) ?? 0

        var projection = Tf.Token.perspective
        _ = camera.GetProjectionAttr().Get(&projection, t)
        o.orthographic = projection == .orthographic
      }
      else if isSound(prim)
      {
        o.kind = .sound

        // the reach is in meters, and one that is heard the same everywhere has none to show
        if let sound = Akari.StageSound(prim), sound.isSpatial
        {
          o.size = Double(prim.at(time).akari.audio.reach ?? Float(Akari.SoundFalloff.reach)) / UsdGeom.getMetersPerUnit(for: stage)
        }
      }
      else if prim.isA(.distantLight)
      {
        o.kind = .distantLight
        o.angle = float(Pixar.UsdLuxDistantLight(prim).GetAngleAttr(), t) ?? 0
      }
      else if prim.isA(.sphereLight)
      {
        o.kind = .sphereLight
        o.size = float(Pixar.UsdLuxSphereLight(prim).GetRadiusAttr(), t) ?? 0
        if prim.hasAPI(.shapingAPI),
           let cone = float(Pixar.UsdLuxShapingAPI(prim).GetShapingConeAngleAttr(), t),
           cone < 179
        {
          o.kind = .spotLight
          o.angle = cone
        }
      }
      else if prim.isA(.rectLight)
      {
        let light = Pixar.UsdLuxRectLight(prim)
        o.kind = .rectLight
        o.size = float(light.GetWidthAttr(), t) ?? 0
        o.size2 = float(light.GetHeightAttr(), t) ?? 0
      }
      else if prim.isA(.diskLight)
      {
        o.kind = .diskLight
        o.size = float(Pixar.UsdLuxDiskLight(prim).GetRadiusAttr(), t) ?? 0
      }
      else if prim.isA(.domeLight)
      {
        o.kind = .domeLight
      }
      else if prim.isA(.cylinderLight)
      {
        let light = Pixar.UsdLuxCylinderLight(prim)
        o.kind = .cylinderLight
        o.size = float(light.GetLengthAttr(), t) ?? 0
        o.size2 = float(light.GetRadiusAttr(), t) ?? 0
      }
      else
      {
        o.kind = prim.hasAPI(.lightAPI) ? .sphereLight : .other
      }

      return o
    }
  }

  nonisolated static func bboxCache(_ t: Pixar.UsdTimeCode) -> Pixar.UsdGeomBBoxCache
  {
    var purposes = Pixar.TfTokenVector()
    purposes.push_back(.default_)
    purposes.push_back(.render)
    return Pixar.UsdGeomBBoxCache(t,
                                  purposes,
                                  false,
                                  false)
  }

  /// Returns what a click can select, with their centers.
  nonisolated static func selectable(_ stage: UsdStage,
                                     _ time: Double) -> [Object]
  {
    let t = Pixar.UsdTimeCode(time)
    var xforms = Pixar.UsdGeomXformCache(t)
    var boxes = bboxCache(t)
    var objects: [Object] = []
    func visit(_ prim: UsdPrim)
    {
      for child in children(prim)
      {
        let widget = isWidget(child)
        let object = (child.IsModel() && !child.IsGroup())
          || child.isA(.gprim)
          || child.isA(.pointInstancer)
          || child.isInstance
        guard widget || object
        else
        {
          visit(child)
          continue
        }

        if invisible(child, t) { continue }
        let world = xforms.GetLocalToWorldTransform(child)
        var c = world.ExtractTranslation()
        if object
        {
          let range = boxes.ComputeWorldBound(child).ComputeAlignedRange()
          if !range.IsEmpty() { c = range.GetMidpoint() }
        }

        objects.append(Object(path: child.GetPath().string,
                              world: rows(world),
                              center: numbers(c)))
      }
    }

    visit(stage.GetPseudoRoot())
    return objects
  }

  /// Returns the object that a click on `path` selects, which is its model, outside any instance.
  nonisolated static func object(for path: String,
                                 _ stage: UsdStage) -> String
  {
    guard var p = prim(stage, path) else { return path }
    while p.isValid, p.IsInstanceProxy()
    {
      p = p.GetParent()
    }
    guard p.isValid else { return path }
    var model: UsdPrim?
    var walk = p
    while walk.isValid, !walk.IsPseudoRoot()
    {
      if walk.IsModel(), !walk.IsGroup(), !walk.IsInstanceProxy() { model = walk }
      walk = walk.GetParent()
    }

    return (model ?? p).GetPath().string
  }

  /// Returns the prim that a click on `path` hit, outside any instance.
  nonisolated static func hit(for path: String,
                              _ stage: UsdStage) -> String
  {
    guard var p = prim(stage, path) else { return path }
    while p.isValid, p.IsInstanceProxy()
    {
      p = p.GetParent()
    }
    return p.isValid ? p.GetPath().string : path
  }

  /// Returns whether `path` is `ancestor` or a descendant of it.
  nonisolated static func within(_ path: String,
                                 _ ancestor: String) -> Bool
  {
    path == ancestor
      || ancestor == "/"
      || path.hasPrefix(ancestor + "/")
  }

  nonisolated static func transform(_ stage: UsdStage,
                                    _ path: String,
                                    _ time: Double) -> (local: [Double], parent: [Double])?
  {
    guard let prim = prim(stage, path), prim.isA(.xformable) else { return nil }
    let t = Pixar.UsdTimeCode(time)
    var m = Pixar.GfMatrix4d(1.0)
    var resets = false
    _ = Pixar.UsdGeomXformable(prim).GetLocalTransformation(&m, &resets, t)
    var cache = Pixar.UsdGeomXformCache(t)
    return (rows(m), resets ? rows(Pixar.GfMatrix4d(1.0)) : rows(cache.GetParentToWorldTransform(prim)))
  }

  nonisolated static func worldBounds(_ stage: UsdStage,
                                      _ path: String,
                                      _ time: Double) -> [Double]?
  {
    guard let prim = prim(stage, path) else { return nil }
    var cache = bboxCache(Pixar.UsdTimeCode(time))
    let range = cache.ComputeWorldBound(prim).ComputeAlignedRange()
    guard !range.IsEmpty() else { return nil }

    #if compiler(>=6.4) && canImport(Usd)
      return numbers(range.GetMinConsuming()) + numbers(range.GetMaxConsuming())
    #else
      return numbers(range.GetMin()) + numbers(range.GetMax())
    #endif
  }

  /// Returns the bounds of what a prim draws in its own space, min followed by max, or nil when it draws nothing. The
  /// box of a character's skeleton hangs below its feet, so a prim with a character in it is measured by its geometry.
  nonisolated static func drawnBounds(_ prim: UsdPrim,
                                      _ boxes: inout Pixar.UsdGeomBBoxCache,
                                      _ t: Pixar.UsdTimeCode) -> [Double]?
  {
    guard let whole = numbers(boxes.ComputeUntransformedBound(prim).ComputeAlignedRange()) else { return nil }
    guard hasCharacter(prim) else { return whole }

    var drawn: [Double]?
    addBounds(of: prim,
              from: prim,
              &boxes,
              t,
              to: &drawn)
    guard let drawn else { return whole }

    // a rig that scales its meshes keeps them at another size than they show at, and then only the skeleton knows it
    let ratio = longestSide(drawn) / max(longestSide(whole), 1e-9)
    return (0.5 ... 1.5).contains(ratio) ? drawn : whole
  }

  private nonisolated static func hasCharacter(_ prim: UsdPrim) -> Bool
  {
    prim.isA(.skelRoot) || Kraken.OutlinerScan.children(prim).contains(where: hasCharacter)
  }

  /// Grows a box by all the geometry that shows under a prim, measured from the prim `top`.
  private nonisolated static func addBounds(of prim: UsdPrim,
                                            from top: UsdPrim,
                                            _ boxes: inout Pixar.UsdGeomBBoxCache,
                                            _ t: Pixar.UsdTimeCode,
                                            to box: inout [Double]?)
  {
    if prim.isA(.imageable), invisible(prim, t) { return }

    guard prim.isA(.gprim) || prim.isA(.pointInstancer)
    else
    {
      for child in Kraken.OutlinerScan.children(prim)
      {
        addBounds(of: child,
                  from: top,
                  &boxes,
                  t,
                  to: &box)
      }
      return
    }

    guard let own = numbers(boxes.ComputeRelativeBound(prim, top).ComputeAlignedRange()) else { return }

    box = box.map { old in (0 ..< 6).map { $0 < 3 ? min(old[$0], own[$0]) : max(old[$0], own[$0]) } } ?? own
  }

  private nonisolated static func longestSide(_ box: [Double]) -> Double
  {
    max(box[3] - box[0], box[4] - box[1], box[5] - box[2])
  }

  /// Returns a range as its min followed by its max, or nil when it is empty.
  nonisolated static func numbers(_ range: Pixar.GfRange3d) -> [Double]?
  {
    guard !range.IsEmpty() else { return nil }

    #if compiler(>=6.4) && canImport(Usd)
      return numbers(range.GetMinConsuming()) + numbers(range.GetMaxConsuming())
    #else
      return numbers(range.GetMin()) + numbers(range.GetMax())
    #endif
  }

  nonisolated static func mesh(_ stage: UsdStage,
                               _ path: String,
                               _ time: Double) -> Mesh
  {
    guard let prim = prim(stage, path) else { return Mesh() }
    return mesh(prim, time)
  }

  nonisolated static func mesh(_ prim: UsdPrim,
                               _ time: Double) -> Mesh
  {
    guard prim.isA(.mesh), !prim.IsInstanceProxy() else { return Mesh() }
    let mesh = Pixar.UsdGeomMesh(prim)
    let t = Pixar.UsdTimeCode(time)
    var points = Pixar.VtVec3fArray()
    var counts = Pixar.VtIntArray()
    var indices = Pixar.VtIntArray()
    guard mesh.GetPointsAttr().Get(&points, t),
          mesh.GetFaceVertexCountsAttr().Get(&counts, t),
          mesh.GetFaceVertexIndicesAttr().Get(&indices, t) else { return Mesh() }
    var out = Mesh(valid: true)
    let xyz: UnsafePointer<Pixar.GfVec3f>? = Overlay.cdata(points)
    let faceCounts: UnsafePointer<Int32>? = Overlay.cdata(counts)
    let faceIndices: UnsafePointer<Int32>? = Overlay.cdata(indices)
    if let xyz
    {
      out.points = Array(UnsafeBufferPointer(start: UnsafeRawPointer(xyz).assumingMemoryBound(to: Float.self),
                                             count: points.size() * 3))
    }

    out.counts = Array(UnsafeBufferPointer(start: faceCounts, count: counts.size()))
    out.indices = Array(UnsafeBufferPointer(start: faceIndices, count: indices.size()))
    let creased = creases(mesh, t)
    out.creases = flat(creased.edges)
    out.creaseSharpness = creased.sharpness
    out.sharp = edgePairs(prim, sharpEdgesName, t)
    out.seams = edgePairs(prim, seamsName, t)

    return out
  }

  /// Where akari keeps the edges marked sharp, each as its two verts, since usd has no schema for them.
  nonisolated static let sharpEdgesName = Tf.Token("akari:sharpEdges")

  /// Where akari keeps the edges that unwrapping cuts along, each as its two verts.
  nonisolated static let seamsName = Tf.Token("akari:seams")

  /// Reads the edges kept on a mesh as pairs of verts.
  private nonisolated static func edgePairs(_ prim: UsdPrim,
                                            _ name: Tf.Token,
                                            _ time: Pixar.UsdTimeCode) -> [Int32]
  {
    var values = Pixar.VtIntArray()
    guard let attribute = prim.attribute(named: name), attribute.Get(&values, time) else { return [] }

    let pairs: UnsafePointer<Int32>? = Overlay.cdata(values)
    return Array(UnsafeBufferPointer(start: pairs, count: values.size() - values.size() % 2))
  }

  /// Returns each creased edge's two verts and sharpness, read off the mesh's crease chains.
  nonisolated static func creases(_ mesh: Pixar.UsdGeomMesh,
                                  _ t: Pixar.UsdTimeCode) -> (edges: [SIMD2<Int32>], sharpness: [Float])
  {
    var chainArray = Pixar.VtIntArray()
    var lengthArray = Pixar.VtIntArray()
    var sharpnessArray = Pixar.VtFloatArray()
    guard
      mesh.GetCreaseIndicesAttr().Get(&chainArray, t),
      mesh.GetCreaseLengthsAttr().Get(&lengthArray, t),
      mesh.GetCreaseSharpnessesAttr().Get(&sharpnessArray, t)
    else { return ([], []) }
    let chainData: UnsafePointer<Int32>? = Overlay.cdata(chainArray)
    let lengthData: UnsafePointer<Int32>? = Overlay.cdata(lengthArray)
    let sharpnessData: UnsafePointer<Float>? = Overlay.cdata(sharpnessArray)
    let chain = Array(UnsafeBufferPointer(start: chainData, count: chainArray.size()))
    let lengths = Array(UnsafeBufferPointer(start: lengthData, count: lengthArray.size())).map(Int.init)
    let sharpness = Array(UnsafeBufferPointer(start: sharpnessData, count: sharpnessArray.size()))
    let perEdge = sharpness.count == lengths.reduce(0) { $0 + max($1 - 1, 0) }
    var edges: [SIMD2<Int32>] = []
    var values: [Float] = []
    var at = 0
    var edge = 0
    for (k, length) in lengths.enumerated()
    {
      guard at + length <= chain.count else { break }
      for i in 0 ..< max(length - 1, 0)
      {
        let s = perEdge ? sharpness[edge] : k < sharpness.count ? sharpness[k] : 0
        edges.append(SIMD2(chain[at + i], chain[at + i + 1]))
        values.append(s)
        edge += 1
      }

      at += length
    }

    return (edges, values)
  }

  nonisolated static func units(_ stage: UsdStage) -> Float
  {
    let metersPerUnit = UsdGeom.getMetersPerUnit(for: stage)
    return Float(1 / (metersPerUnit > 0 ? metersPerUnit : 1))
  }

  nonisolated static func yUp(_ stage: UsdStage) -> Bool
  {
    UsdGeom.getUpAxis(for: stage) == .y
  }

  nonisolated static func toStage(_ p: SIMD3<Float>,
                                  unit: Float,
                                  yUp: Bool) -> SIMD3<Float>
  {
    let q = p * unit
    return yUp ? SIMD3(q.x, q.z, -q.y) : q
  }

  /// Returns a primitive's mesh as add would author it, for the edit mode preview.
  nonisolated static func primitive(_ stage: UsdStage,
                                    _ kind: Kraken.AddKind,
                                    _ options: Kraken.AddOptions = .standard) -> Mesh
  {
    let shape = Kraken.PrimitiveShape.named(kind, options)
    let unit = units(stage)
    let up = yUp(stage)
    return Mesh(valid: !shape.faces.isEmpty,
                points: shape.points.flatMap
                { p -> [Float] in let q = toStage(p,
                                                  unit: unit,
                                                  yUp: up)
                  return [q.x, q.y, q.z]
                },
                counts: shape.faces.map { Int32($0.count) },
                indices: shape.faces.flatMap { $0.map(Int32.init) })
  }
}
