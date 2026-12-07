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
import simd

extension Kraken
{
  /// where scene edits land, each department in its own shot sublayer, instance edits through their class or asset, variant prims inside their variant, the session layer never saved
  enum Authoring
  {
    /// the prim to author an edit of `path` on, the stage it's on, aimed at where it lands, and a name for there.
    struct Site
    {
      var prim: UsdPrim
      var stage: UsdStage
      var target: Pixar.UsdEditTarget
      var layer: SdfLayerHandle
      var label: String
    }

    nonisolated static func layerName(_ layer: SdfLayerHandle) -> String
    {
      let name = String(layer.pointee.GetDisplayName())
      return name.isEmpty ? identifier(layer) : name
    }

    nonisolated static func identifier(_ layer: SdfLayerHandle) -> String
    {
      layer.identifier
    }

    nonisolated static func editTarget(_ stage: UsdStage) -> Pixar.UsdEditTarget
    {
      stage.editTarget
    }



    nonisolated static func target(_ layer: SdfLayerHandle) -> Pixar.UsdEditTarget
    {
      Pixar.UsdEditTarget(layer, Pixar.SdfLayerOffset(offset: 0, scale: 1))
    }

    /// the department layer edits go to, the stage's edit target.
    nonisolated static func department(_ stage: UsdStage) -> SdfLayerHandle
    {
      #if compiler(>=6.4) && canImport(Usd)
        stage.editTarget.GetLayerConsuming()
      #else
        stage.editTarget.GetLayer()
      #endif
    }

    /// the shot's layers, strongest first, without the session layer.
    nonisolated static func layers(_ stage: UsdStage) -> [(identifier: String, name: String)]
    {
      stage.GetLayerStack(false).map { (identifier($0), layerName($0)) }
    }

    /// makes the layer `identifier` names the department layer.
    nonisolated static func work(in identifier: String, _ stage: UsdStage)
    {
      guard let layer = stage.GetLayerStack(true).first(where: { Self.identifier($0) == identifier }) else { return }
      Pixar.HdAkariJournalWatch(layer)
      stage.SetEditTarget(target(layer))
    }

    /// a shot's departments, as presto splits a shot's work into its layers.
    enum Department: String, CaseIterable, Sendable
    {
      case layout = "Layout", animation = "Animation", lookDev = "Look Dev", lighting = "Lighting", fx = "FX"
    }

    /// adds a department sublayer next to the root layer, strongest, and works in it.
    nonisolated static func newDepartment(_ department: Department, _ stage: UsdStage) -> String?
    {
      let root = stage.getRootLayer()
      let rootLayer = root.pointee
      guard !rootLayer.IsAnonymous() else { return nil }
      let rootURL = URL(fileURLWithPath: root.realPath)
      let stem = rootURL.deletingPathExtension().lastPathComponent
      let file = "\(stem)_\(department.rawValue.lowercased().replacingOccurrences(of: " ", with: "_")).usda"
      let url = rootURL.deletingLastPathComponent().appendingPathComponent(file)
      let created = FileManager.default.fileExists(atPath: url.path)
        ? Pixar.SdfLayer.FindOrOpen(std.string(url.path), Pixar.SdfLayer.FileFormatArguments())
        : Pixar.SdfLayer.CreateNew(std.string(url.path), Pixar.SdfLayer.FileFormatArguments())
      guard Pixar.HdAkariIsLayer(created) else { return nil }
      let layer = created.pointee
      _ = layer.Save(false)
      if !layers(stage).contains(where: { URL(fileURLWithPath: $0.identifier).lastPathComponent == file })
      {
        rootLayer.InsertSubLayerPath(std.string("./\(file)"), 0)
      }

      departments.append(created)
      guard let identifier = layers(stage).first(where: { URL(fileURLWithPath: $0.identifier).lastPathComponent == file })?
        .identifier else { return nil }
      work(in: identifier, stage)
      return identifier
    }

    nonisolated(unsafe) private static var departments: [Pixar.SdfLayerRefPtr] = []

    /// the variant edits go into while editing one
    nonisolated(unsafe) static var variantEdit: (prim: String, set: String, variant: String)?

    /// where edits under the variant being edited land, nil when none is or the path is outside it
    nonisolated static func editingVariant(_ department: SdfLayerHandle, for path: Sdf.Path? = nil)
      -> (target: Pixar.UsdEditTarget, label: String)?
    {
      guard let edit = variantEdit else { return nil }
      if let path, !path.HasPrefix(Sdf.Path(edit.prim)) { return nil }
      let selection = String(Pixar.HdAkariVariantSelectionPath(std.string(edit.prim), std.string(edit.set),
                                                               std.string(edit.variant)))
      guard !selection.isEmpty else { return nil }
      return (Pixar.UsdEditTarget.ForLocalDirectVariant(department, Sdf.Path(selection)), "{\(edit.set)=\(edit.variant)}")
    }

    /// the department layer, inside the variant being edited when there is one
    nonisolated static func departmentTarget(_ stage: UsdStage, for path: Sdf.Path? = nil) -> Pixar.UsdEditTarget
    {
      let department = department(stage)
      return editingVariant(department, for: path)?.target ?? target(department)
    }
    nonisolated(unsafe) private static var assetStages: [String: Pixar.UsdStage] = [:]

    /// journals the shot's layers for undo.
    nonisolated static func watch(_ stage: UsdStage)
    {
      for layer in stage.GetLayerStack(true) { Pixar.HdAkariJournalWatch(layer) }
    }

    /// where an edit of the prim at `path` lands, nil when nothing can take it.
    nonisolated static func site(_ stage: UsdStage, _ path: String) -> Site?
    {
      let prim = stage.GetPrimAtPath(Sdf.Path(path))
      guard prim.isValid else { return nil }
      let department = department(stage)
      let name = layerName(department)
      guard prim.IsInstanceProxy() else
      {
        if let variant = editingVariant(department, for: prim.GetPath())
        {
          return Site(prim: prim, stage: stage, target: variant.target, layer: department, label: "\(name) · \(variant.label)")
        }

        if let variant = variantTarget(prim, department)
        {
          return Site(prim: prim, stage: stage, target: variant.target, layer: department, label: "\(name) · \(variant.label)")
        }

        return Site(prim: prim, stage: stage, target: target(department), layer: department, label: name)
      }

      var instance = prim
      while instance.isValid, !instance.isInstance { instance = instance.parent }
      guard instance.isValid else { return nil }
      let relative = prim.path.makeRelativePath(to: instance.path)

      var inherits = Pixar.UsdPrimCompositionQuery.GetDirectInherits(instance)
      for arc in inherits.GetCompositionArcs()
      {
        let classPath = arc.GetTargetPrimPath()
        guard classPath.IsRootPrimPath() else { continue }
        let edit = Pixar.UsdEditTarget(department, Pixar.SdfLayerOffset(offset: 0, scale: 1))
        let previous = editTarget(stage)
        stage.SetEditTarget(edit)
        defer { stage.SetEditTarget(previous) }
        let fresh = !department.pointee.HasSpec(classPath)
        let root = stage.OverridePrim(classPath)
        if fresh { _ = root.SetSpecifier(Pixar.SdfSpecifierClass) }
        let target = stage.OverridePrim(classPath.append(path: relative))
        guard target.isValid else { continue }
        return Site(prim: target, stage: stage, target: edit, layer: department, label: "\(name) · class \(classPath.string.split(separator: "/").last.map(String.init) ?? "")")
      }

      var references = Pixar.UsdPrimCompositionQuery.GetDirectReferences(instance)
      for arc in references.GetCompositionArcs()
      {
        let layer = arc.GetTargetLayer()
        guard !layer.pointee.IsAnonymous() else { continue }
        let specPath = arc.GetTargetPrimPath().append(path: relative)
        guard !specPath.IsEmpty() else { continue }
        Pixar.HdAkariJournalWatch(layer)
        let key = identifier(layer)
        if assetStages[key] == nil
        {
          assetStages[key] = UsdStage.open(layer, load: .none)
        }

        guard let assetRef = assetStages[key] else { continue }
        let assetStage = assetRef
        let target = assetStage.overridePrim(path: specPath)
        guard target.isValid else { continue }
        return Site(prim: target, stage: assetStage, target: Self.target(layer), layer: layer, label: "\(layerName(layer)) (asset)")
      }

      return nil
    }

    /// the variant of the department's layer defining `prim`, if one does.
    nonisolated private static func variantTarget(_ prim: UsdPrim, _ department: SdfLayerHandle)
      -> (target: Pixar.UsdEditTarget, label: String)?
    {
      var filter = Pixar.UsdPrimCompositionQuery.Filter()
      filter.arcTypeFilter = .Variant
      let id = identifier(department)
      var query = Pixar.UsdPrimCompositionQuery(prim, filter)
      for arc in query.GetCompositionArcs()
      {
        let layer = arc.GetTargetLayer()
        guard identifier(layer) == id else { continue }

        // the arc targets the prims spec inside the variant, its edit target is the variant selection path above it
        let target = arc.GetTargetPrimPath()
        guard layer.pointee.HasSpec(target) else { continue }
        var selectionPath = target
        while !selectionPath.IsEmpty(), !selectionPath.IsPrimVariantSelectionPath() { selectionPath = selectionPath.GetParentPath() }
        guard !selectionPath.IsEmpty() else { continue }
        let selection = selectionPath.GetVariantSelection()
        return (Pixar.UsdEditTarget.ForLocalDirectVariant(layer, selectionPath),
                "{\(String(selection.first))=\(String(selection.second))}")
      }

      return nil
    }

    /// runs `body` on where an edit of `path` lands, aimed there, journaled for undo.
    @discardableResult
    nonisolated static func edit(_ stage: UsdStage, _ path: String, _ body: (UsdPrim, UsdStage) -> Bool) -> Bool
    {
      guard let site = site(stage, path) else { return false }
      Pixar.HdAkariJournalWatch(site.layer)
      let previous = editTarget(site.stage)
      site.stage.SetEditTarget(site.target)
      defer { site.stage.SetEditTarget(previous) }
      return body(site.prim, site.stage)
    }

    /// runs `body` aimed at the department layer.
    @discardableResult
    nonisolated static func inDepartment<T>(_ stage: UsdStage, for path: Sdf.Path? = nil, _ body: () -> T) -> T
    {
      let department = department(stage)
      Pixar.HdAkariJournalWatch(department)
      let previous = editTarget(stage)
      stage.SetEditTarget(departmentTarget(stage, for: path))
      defer { stage.SetEditTarget(previous) }
      return body()
    }

    /// runs `body` aimed at the session layer, for what only the viewport shows.
    nonisolated static func inSession(_ stage: UsdStage, _ body: () -> Void)
    {
      let session = stage.GetSessionLayer()
      Pixar.HdAkariJournalWatch(session)
      let previous = editTarget(stage)
      stage.SetEditTarget(target(session))
      defer { stage.SetEditTarget(previous) }
      body()
    }

    /// the frame range and frame rate that a scene file stores in its root layer metadata
    struct Timeline: Sendable, Equatable
    {
      var start: Double
      var end: Double
      var rate: Double
    }

    /// saves every changed layer and returns the names of any that failed. with a path, the root layer is exported to that file instead.
    /// a timeline gets written into the root layer first. the undo history is kept, so a saved edit can still be undone
    nonisolated static func save(_ stage: UsdStage, as path: String?, timeline: Timeline? = nil) -> (saved: Bool, failed: [String])
    {
      var failed: [String] = []
      let root = identifier(stage.getRootLayer())
      let session = identifier(stage.GetSessionLayer())

      if let timeline { write(timeline, into: stage.getRootLayer().pointee) }

      for handle in stage.GetUsedLayers(true)
      {
        let layer = handle.pointee
        let id = identifier(handle)
        let exporting = id == root && path != nil

        guard exporting || (!layer.IsAnonymous() && layer.IsDirty()) else { continue }
        if id == session { continue }

        let wrote = if id == root, let path
        {
          layer.Export(std.string(path), std.string(), Pixar.SdfLayer.FileFormatArguments())
        }
        else
        {
          layer.Save(false)
        }

        if !wrote { failed.append(layerName(handle)) }
      }

      return (failed.isEmpty, failed)
    }

    /// writes the range and playback rate into the live root layer, so the next save carries them like any other edit.
    /// the file is never touched from outside, because a crate save rewrites the file in place and expects its old bytes.
    /// the rate goes into framesPerSecond only. a new timeCodesPerSecond would make usd recompose every prim,
    /// which stalls big scenes for half a minute, so it keeps the rate the scene already composes with
    nonisolated static func write(_ timeline: Timeline, into layer: Pixar.SdfLayer)
    {
      // the timeline belongs to the output properties, so undo never takes back what a save wrote
      Pixar.HdAkariJournalSuspend(true)
      defer { Pixar.HdAkariJournalSuspend(false) }

      // the time code rate falls back to the frame rate when it isn't authored, so it is pinned to what it is now
      // before the frame rate changes. pinning it to the same value doesn't recompose anything
      if !layer.HasTimeCodesPerSecond() { layer.SetTimeCodesPerSecond(layer.GetTimeCodesPerSecond()) }

      if !layer.HasStartTimeCode() || layer.GetStartTimeCode() != timeline.start { layer.SetStartTimeCode(timeline.start) }
      if !layer.HasEndTimeCode() || layer.GetEndTimeCode() != timeline.end { layer.SetEndTimeCode(timeline.end) }
      if !layer.HasFramesPerSecond() || layer.GetFramesPerSecond() != timeline.rate { layer.SetFramesPerSecond(timeline.rate) }
    }
  }
}
