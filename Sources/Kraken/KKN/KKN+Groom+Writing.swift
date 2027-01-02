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
import HdAkari
import HydraKit
import LatticeUSD

// MARK: writing

extension Kraken.Groom.Opened
{
  private nonisolated static let always = Pixar.UsdTimeCode.Default()

  /// Adds the prims that hold the hair beside the mesh it grows on, unless they are there already.
  nonisolated mutating func make(on stage: UsdStage)
  {
    guard hair == nil || Kraken.SceneEdit.prim(stage, hair ?? "") == nil else { return }

    let mesh = stage.GetPrimAtPath(Sdf.Path(mesh))
    let path = Kraken.SceneEdit.uniqueChild(stage, mesh.GetParent().path, mesh.name.string + "Hair")
    Kraken.Authoring.inDepartment(stage, for: path)
    {
      let hair = UsdGeom.Xform.define(stage, path: path)
      place(hair.GetPrim(), like: mesh)
      hair.GetPrim().akari.groom.scalp = [mesh.path]

      let look = material(stage, path.AppendChild(Tf.Token("Look")))
      for name in [
        "Guides",
        "Strands",
      ]
      {
        let curves = UsdGeom.BasisCurves.define(stage, path: path.AppendChild(Tf.Token(name)))
        _ = curves.CreateTypeAttr(Pixar.VtValue(), false).Set(Tf.Token("cubic"), Self.always)
        _ = curves.CreateBasisAttr(Pixar.VtValue(), false).Set(Tf.Token("catmullRom"), Self.always)
        _ = curves.CreateWrapAttr(Pixar.VtValue(), false).Set(Tf.Token("pinned"), Self.always)
        _ = UsdShade.MaterialBindingAPI.apply(curves.GetPrim()).bind(look)
        guard name == "Guides" else { continue }

        // Only the brushes need the guides, so nothing ever draws them as hair.
        _ = curves.CreatePurposeAttr(Pixar.VtValue(), false).Set(Tf.Token("guide"), Self.always)
        _ = curves.CreateVisibilityAttr(Pixar.VtValue(), false).Set(Tf.Token("invisible"), Self.always)
      }
    }
    hair = path.string
  }

  /// Puts the hair where the mesh is, since both are made in the same space.
  private nonisolated func place(_ hair: UsdPrim,
                                 like mesh: UsdPrim)
  {
    var matrix = Pixar.GfMatrix4d(1)
    var resets = false
    _ = Pixar.UsdGeomXformable(mesh).GetLocalTransformation(&matrix, &resets, Self.always)
    guard matrix != Pixar.GfMatrix4d(1) else { return }

    _ = Pixar.UsdGeomXformable(hair).MakeMatrixXform().Set(matrix, Self.always)
  }

  /// The look of the strands, which takes the color painted on each of them.
  private nonisolated func material(_ stage: UsdStage,
                                    _ path: Pixar.SdfPath) -> Pixar.UsdShadeMaterial
  {
    let material = UsdShade.Material.define(stage, path: path)
    var hair = UsdShade.Shader.define(stage, path: path.AppendChild(Tf.Token("Hair")))
    _ = hair.SetShaderId(Tf.Token(Kraken.HairShaderLayout.identifier))

    var color = UsdShade.Shader.define(stage, path: path.AppendChild(Tf.Token("Color")))
    _ = color.createIdAttr(.pxrPrimvar)
    for (name, value) in [
      ("inputs:varname", "displayColor"),
      ("inputs:type", "color"),
    ]
    {
      color.GetPrim().createAttribute(name: Tf.Token(name),
                                      typeName: .string,
                                      custom: false)?.set(value)
    }

    _ = hair.CreateInput(Tf.Token("diffuseColor"), .color3f)
      .ConnectToSource(color.CreateOutput(Tf.Token("resultRGB"), .color3f))
    _ = material.createSurfaceOutput(renderContext: .riRenderContext)
      .ConnectToSource(hair.CreateOutput(Tf.Token("bxdf_out"), .token))
    return material
  }

  /// Writes the guides and how the strands look, which is all that undo needs to keep.
  nonisolated func writeGuides(on stage: UsdStage)
  {
    guard let prim = hair.flatMap({ Kraken.SceneEdit.prim(stage, $0) }) else { return }

    Kraken.Authoring.inDepartment(stage, for: prim.path)
    {
      look.write(on: prim, meters: Double(frame.meters))
      prim.akari.groom.bodies = bodies.map { Sdf.Path($0) }
      prim.akari.groom.follows = follows.map { Sdf.Path($0) }

      let held = stage.GetPrimAtPath(prim.path.AppendChild(Tf.Token("Guides")))
      let curves = Pixar.UsdGeomBasisCurves(held)
      USDChanges.batched
      {
        let places = write(guides.points,
                           along: guides.along,
                           to: curves)
        bound(curves, around: places)
        held.akari.groom.parts = Akari.PointNumbers(guides.parts.map(Int.init))
      }
    }
  }

  /// What happened to strands that are about to be written.
  enum Change
  {
    /// They are still being combed, so only where they are and the way they face change.
    case combing
    /// A stroke is over, which may have moved them to other joints.
    case combed
    /// They are other strands than before, or look different.
    case grown
  }

  /// Writes the strands as far as they changed.
  nonisolated func write(_ strands: Kraken.Groom.Strands,
                         of growth: Kraken.Groom.Growth,
                         as change: Change,
                         on stage: UsdStage)
  {
    guard let prim = hair.flatMap({ Kraken.SceneEdit.prim(stage, $0) }) else { return }

    let held = stage.GetPrimAtPath(prim.path.AppendChild(Tf.Token("Strands")))
    guard held.isValid else { return }

    let weights = change == .combing ? nil : skinned(growth, guides)
    Kraken.Authoring.unrecorded
    {
      Kraken.Authoring.inDepartment(stage, for: held.path)
      {
        USDChanges.batched
        {
          let curves = Pixar.UsdGeomBasisCurves(held)
          let places = write(strands.points,
                             along: change == .grown ? strands.along : nil,
                             to: curves)
          let normals = Pixar.UsdGeomPrimvarsAPI(held).CreatePrimvar(Tf.Token("normals"),
                                                                     .normal3fArray,
                                                                     .vertex,
                                                                     -1)
          if change == .grown
          {
            _ = normals.Set(Kraken.SceneEdit.vec3fArray(Kraken.Groom.Directions.all), Self.always)
          }
          _ = normals.SetIndices(Kraken.SceneEdit.intArray(Kraken.Groom.Directions.nearest(to: strands.normals)), Self.always)
          switch change
          {
            case .combing:
              break
            case .combed:
              bound(curves, around: places)
              if let weights, let rig
              {
                Kraken.Rigging.write(weights,
                                     to: held,
                                     names: rig.names)
              }
            case .grown:
              bound(curves, around: places)
              dress(curves, strands, growth)
              attach(held, weights, on: stage)
          }
        }
      }
    }
  }

  /// Writes where the points of some curves are, and how many each curve has unless `along` is left out.
  @discardableResult
  private nonisolated func write(_ points: [SIMD3<Float>],
                                 along: Int?,
                                 to curves: Pixar.UsdGeomBasisCurves) -> Pixar.VtVec3fArray
  {
    let places = Kraken.SceneEdit.vec3fArray(points.map(frame.own))
    _ = curves.CreatePointsAttr(Pixar.VtValue(), false).Set(places, Self.always)
    guard let along else { return places }

    let counts = [Int32](repeating: Int32(along), count: points.count / max(along, 1))
    _ = curves.CreateCurveVertexCountsAttr(Pixar.VtValue(), false).Set(Kraken.SceneEdit.intArray(counts), Self.always)
    return places
  }

  private nonisolated func bound(_ curves: Pixar.UsdGeomBasisCurves,
                                 around places: Pixar.VtVec3fArray)
  {
    var extent = Pixar.VtVec3fArray()
    if Pixar.UsdGeomPointBased.ComputeExtent(places, &extent)
    {
      _ = curves.CreateExtentAttr(Pixar.VtValue(), false).Set(extent, Self.always)
    }
  }

  /// Gives the strands their thickness and their colors.
  private nonisolated func dress(_ curves: Pixar.UsdGeomBasisCurves,
                                 _ strands: Kraken.Groom.Strands,
                                 _ growth: Kraken.Groom.Growth)
  {
    var curves = curves
    let along = strands.along

    let widths = (0 ..< along).map
    { k -> Float in
      let t = Float(k) / Float(along - 1)
      return Float(look.width) * (1 - (1 - Float(look.tip)) * t * t) / frame.meters
    }
    let all = growth.thicknesses.flatMap { thickness in widths.map { $0 * thickness } }
    _ = curves.CreateWidthsAttr(Pixar.VtValue(), false).Set(Kraken.SceneEdit.floatArray(all), Self.always)
    _ = curves.SetWidthsInterpolation(.vertex)

    let colors = look.colors(growth.shades, along: along)
    let painted = Pixar.UsdGeomPrimvarsAPI(curves.GetPrim()).CreatePrimvar(Tf.Token("displayColor"),
                                                                           .color3fArray,
                                                                           .vertex,
                                                                           -1)
    _ = painted.Set(Kraken.SceneEdit.vec3fArray(colors.all), Self.always)
    _ = painted.SetIndices(Kraken.SceneEdit.intArray(colors.used), Self.always)
  }

  /// Has the joints that move the skin move the strands along with it.
  private nonisolated func attach(_ strands: UsdPrim,
                                  _ weights: Kraken.SkinWeights?,
                                  on stage: UsdStage)
  {
    guard let weights, let rig else { return }

    let mesh = stage.GetPrimAtPath(Sdf.Path(mesh))
    Kraken.Rigging.attach(strands,
                          to: Sdf.Path(rig.skeleton),
                          weights: weights,
                          names: rig.names,
                          bind: Kraken.Posing.matrices(mesh, Kraken.Rigging.bindName).first ?? Kraken.Posing.Pose.identity)
  }

  /// Grows the strands of some hair again after undo changed its guides.
  nonisolated static func regrow(_ stage: UsdStage,
                                 _ path: String,
                                 time: Double)
  {
    guard let opened = try? read(stage,
                                 path,
                                 time: time,
                                 stance: nil),
      opened.hair != nil else { return }

    let growth = Kraken.Groom.Growth(opened.guides,
                                     on: opened.skin,
                                     along: opened.strips,
                                     look: opened.look)
    opened.write(growth.grow(opened.guides,
                             over: opened.skin,
                             opened.rests),
                 of: growth,
                 as: .grown,
                 on: stage)
  }
}
