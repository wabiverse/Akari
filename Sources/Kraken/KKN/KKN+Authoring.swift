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
import LatticeUSD

extension Kraken
{
  /// Decides where scene edits land. Each department has its own shot sublayer, instance edits go through their class
  /// or asset, variant prims are edited inside their variant, and the session layer is never saved.
  enum Authoring
  {
    /// The prim to author an edit of `path` on, the stage it is on aimed at where the edit lands, and a name for that
    /// place.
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

    /// Returns the department layer that edits go to, which is the stage's edit target.
    nonisolated static func department(_ stage: UsdStage) -> SdfLayerHandle
    {
      #if compiler(>=6.4) && canImport(Usd)
        stage.editTarget.GetLayerConsuming()
      #else
        stage.editTarget.GetLayer()
      #endif
    }

    /// Returns the shot's layers, strongest first, without the session layer.
    nonisolated static func layers(_ stage: UsdStage) -> [(identifier: String, name: String)]
    {
      stage.GetLayerStack(false).map { (identifier($0), layerName($0)) }
    }

    /// Makes the layer that `identifier` names the department layer.
    nonisolated static func work(in identifier: String,
                                 _ stage: UsdStage)
    {
      guard let layer = stage.GetLayerStack(true).first(where: { Self.identifier($0) == identifier }) else { return }
      Pixar.HdAkariJournalWatch(layer)
      stage.SetEditTarget(target(layer))
    }

    /// A shot's departments, the way Presto splits a shot's work into its layers.
    enum Department: String, CaseIterable
    {
      case layout = "Layout"
      case animation = "Animation"
      case lookDev = "Look Dev"
      case lighting = "Lighting"
      case fx = "FX"
    }

    /// Adds a department sublayer next to the root layer as the strongest layer, and works in it.
    nonisolated static func newDepartment(_ department: Department,
                                          _ stage: UsdStage) -> String?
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

    private nonisolated(unsafe) static var departments: [Pixar.SdfLayerRefPtr] = []

    /// The variant that edits go into while one is being edited.
    nonisolated(unsafe) static var variantEdit: (prim: String, set: String, variant: String)?

    /// Returns where edits under the variant being edited land, or nil when no variant is being edited or the path is
    /// outside it.
    nonisolated static func editingVariant(_ department: SdfLayerHandle,
                                           for path: Sdf.Path? = nil)
      -> (target: Pixar.UsdEditTarget, label: String)?
    {
      guard let edit = variantEdit else { return nil }
      if let path, !path.HasPrefix(Sdf.Path(edit.prim)) { return nil }
      let selection = String(Pixar.HdAkariVariantSelectionPath(std.string(edit.prim),
                                                               std.string(edit.set),
                                                               std.string(edit.variant)))
      guard !selection.isEmpty else { return nil }
      return (Pixar.UsdEditTarget.ForLocalDirectVariant(department, Sdf.Path(selection)), "{\(edit.set)=\(edit.variant)}")
    }

    /// Returns the department layer, inside the variant being edited when there is one.
    nonisolated static func departmentTarget(_ stage: UsdStage,
                                             for path: Sdf.Path? = nil) -> Pixar.UsdEditTarget
    {
      let department = department(stage)
      return editingVariant(department, for: path)?.target ?? target(department)
    }

    private nonisolated(unsafe) static var assetStages: [String: Pixar.UsdStage] = [:]

    /// Journals the shot's layers for undo.
    nonisolated static func watch(_ stage: UsdStage)
    {
      for layer in stage.GetLayerStack(true)
      {
        Pixar.HdAkariJournalWatch(layer)
      }
    }

    /// Returns where an edit of the prim at `path` lands, or nil when nothing can take it.
    nonisolated static func site(_ stage: UsdStage,
                                 _ path: String) -> Site?
    {
      let prim = stage.GetPrimAtPath(Sdf.Path(path))
      guard prim.isValid else { return nil }
      let department = department(stage)
      let name = layerName(department)
      guard prim.IsInstanceProxy()
      else
      {
        if let variant = editingVariant(department, for: prim.GetPath())
        {
          return Site(prim: prim,
                      stage: stage,
                      target: variant.target,
                      layer: department,
                      label: "\(name) · \(variant.label)")
        }

        if let variant = variantTarget(prim, department)
        {
          return Site(prim: prim,
                      stage: stage,
                      target: variant.target,
                      layer: department,
                      label: "\(name) · \(variant.label)")
        }

        return Site(prim: prim,
                    stage: stage,
                    target: target(department),
                    layer: department,
                    label: name)
      }

      var instance = prim
      while instance.isValid, !instance.isInstance
      {
        instance = instance.parent
      }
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
        return Site(prim: target,
                    stage: stage,
                    target: edit,
                    layer: department,
                    label: "\(name) · class \(classPath.string.split(separator: "/").last.map(String.init) ?? "")")
      }

      var references = Pixar.UsdPrimCompositionQuery.GetDirectReferences(instance)
      for arc in references.GetCompositionArcs()
      {
        let layer = arc.GetTargetLayer()
        guard !layer.pointee.IsAnonymous() else { continue }
        // an arc whose file is missing or names no prim leads nowhere
        let rootPath = arc.GetTargetPrimPath()
        guard !rootPath.IsEmpty() else { continue }
        let specPath = rootPath.append(path: relative)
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
        return Site(prim: target,
                    stage: assetStage,
                    target: Self.target(layer),
                    layer: layer,
                    label: "\(layerName(layer)) (asset)")
      }

      return nil
    }

    /// Returns the variant of the department's layer that defines `prim`, if one does.
    private nonisolated static func variantTarget(_ prim: UsdPrim,
                                                  _ department: SdfLayerHandle)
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

        // The arc targets the prim's spec inside the variant, so its edit target is the variant selection path above
        // it.
        let target = arc.GetTargetPrimPath()
        guard layer.pointee.HasSpec(target) else { continue }
        var selectionPath = target
        while !selectionPath.IsEmpty(), !selectionPath.IsPrimVariantSelectionPath()
        {
          selectionPath = selectionPath.GetParentPath()
        }
        guard !selectionPath.IsEmpty() else { continue }
        let selection = selectionPath.GetVariantSelection()
        return (Pixar.UsdEditTarget.ForLocalDirectVariant(layer, selectionPath),
                "{\(String(selection.first))=\(String(selection.second))}")
      }

      return nil
    }

    /// Runs `body` aimed at where an edit of `path` lands, journaled for undo.
    @discardableResult
    nonisolated static func edit(_ stage: UsdStage,
                                 _ path: String,
                                 _ body: (UsdPrim, UsdStage) -> Bool) -> Bool
    {
      guard let site = site(stage, path) else { return false }
      Pixar.HdAkariJournalWatch(site.layer)
      let previous = editTarget(site.stage)
      site.stage.SetEditTarget(site.target)
      defer { site.stage.SetEditTarget(previous) }
      return body(site.prim, site.stage)
    }

    /// Runs `body` aimed at the department layer.
    @discardableResult
    nonisolated static func inDepartment<T>(_ stage: UsdStage,
                                            for path: Sdf.Path? = nil,
                                            _ body: () -> T) -> T
    {
      let department = department(stage)
      Pixar.HdAkariJournalWatch(department)
      let previous = editTarget(stage)
      stage.SetEditTarget(departmentTarget(stage, for: path))
      defer { stage.SetEditTarget(previous) }
      return body()
    }

    /// Runs `body` aimed at the session layer, for what only the viewport shows.
    nonisolated static func inSession(_ stage: UsdStage,
                                      _ body: () -> Void)
    {
      let session = stage.GetSessionLayer()
      Pixar.HdAkariJournalWatch(session)
      let previous = editTarget(stage)
      stage.SetEditTarget(target(session))
      defer { stage.SetEditTarget(previous) }
      body()
    }

    /// Runs edits of these prims and has the stage take them all in at once, so that hydra hears about them once.
    ///
    /// A prim that the department layer says nothing about yet is only composed there after the batch, so its first
    /// edit goes through by itself.
    nonisolated static func batched(_ stage: UsdStage,
                                    _ paths: [String],
                                    _ body: () -> Void)
    {
      let department = department(stage)
      let isKnown = paths.allSatisfy { department.pointee.HasSpec(Sdf.Path($0)) }
      isKnown ? USDChanges.batched(body) : body()
    }

    /// Runs `body` without the undo history seeing what it changes, for a preview that is taken off again.
    nonisolated static func unrecorded(_ body: () -> Void)
    {
      Pixar.HdAkariJournalSuspend(true)
      defer { Pixar.HdAkariJournalSuspend(false) }

      body()
    }

    /// The frame range and frame rate that a scene file stores in its root layer metadata.
    struct Timeline: Equatable
    {
      var start: Double
      var end: Double
      var rate: Double
    }

    /// Saves every changed layer and returns the names of any that failed. With a path, the root layer is exported to
    /// that file instead. A timeline gets written into the root layer first. The undo history is kept, so a saved edit
    /// can still be undone.
    nonisolated static func save(_ stage: UsdStage,
                                 as path: String?,
                                 timeline: Timeline? = nil) -> (saved: Bool, failed: [String])
    {
      var failed: [String] = []
      let root = identifier(stage.getRootLayer())
      let session = identifier(stage.GetSessionLayer())

      if let timeline { write(timeline, into: stage.getRootLayer().pointee) }
      settleDefaultPrim(stage)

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
          saveWhole(handle)
        }

        if !wrote { failed.append(layerName(handle)) }
      }

      if let path, failed.isEmpty { failed += settleCopy(stage, at: URL(fileURLWithPath: path)) }
      return (failed.isEmpty, failed)
    }

    /// Saves a layer without the old versions of what changed in it.
    ///
    /// A binary layer only adds to the file it was opened from, so every stroke over a large mesh would stay in there.
    /// Writing it to another spelling of the same path makes usd write all of it again into a new file, put that in the
    /// place of the old one and read from there. The layer's later saves are then whole by themselves.
    private nonisolated static func saveWhole(_ handle: Pixar.SdfLayerHandle) -> Bool
    {
      let layer = handle.pointee
      let file = URL(fileURLWithPath: handle.realPath)
      let before = size(of: file)
      guard layer.Save(false) else { return false }
      guard file.pathExtension != "usda" else { return true }

      // A very large scene is only written again once it has enough old data in it to be worth the wait.
      let after = size(of: file)
      let large = 1 << 30
      guard before > 0, after > before, after < large || after > before / 4 * 5 else { return true }

      let respelled = file.deletingLastPathComponent().path + "/./" + file.lastPathComponent
      let format = Pixar.SdfFileFormat.FindByExtension(std.string(file.pathExtension), std.string())
      return format.pointee.SaveToFile(layer,
                                       std.string(respelled),
                                       std.string(),
                                       Pixar.SdfLayer.FileFormatArguments())
    }

    private nonisolated static func size(of file: URL) -> Int
    {
      (try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? Int) ?? 0
    }

    /// Makes a scene that was just saved under another name whole. It gets its own copies of the layers that belong to
    /// the scene, such as its sculpts and departments, and its other links find their files from where it is now.
    /// Returns the names of the layers that couldn't be written.
    private nonisolated static func settleCopy(_ stage: UsdStage,
                                               at copy: URL) -> [String]
    {
      let root = stage.getRootLayer()
      let original = URL(fileURLWithPath: root.realPath).standardizedFileURL
      guard !root.pointee.IsAnonymous(), original != copy.standardizedFileURL else { return [] }

      let opened = Pixar.SdfLayer.FindOrOpen(std.string(copy.path), Pixar.SdfLayer.FileFormatArguments())
      guard Pixar.HdAkariIsLayer(opened) else { return [copy.lastPathComponent] }

      let stem = original.deletingPathExtension().lastPathComponent
      let newStem = copy.deletingPathExtension().lastPathComponent
      let from = original.deletingLastPathComponent()
      let to = copy.deletingLastPathComponent()
      var failed: [String] = []

      for handle in stage.GetLayerStack(false)
      {
        let file = URL(fileURLWithPath: handle.realPath).standardizedFileURL
        let name = file.lastPathComponent
        guard file.deletingLastPathComponent() == from,
              file != original,
              name.hasPrefix(stem + ".") || name.hasPrefix(stem + "_") else { continue }

        let newName = newStem + name.dropFirst(stem.count)
        let target = to.appendingPathComponent(newName).path
        guard handle.pointee.Export(std.string(target), std.string(), Pixar.SdfLayer.FileFormatArguments())
        else
        {
          failed.append(newName)
          continue
        }

        for link in [
          name,
          "./" + name,
        ]
        {
          _ = opened.pointee.UpdateCompositionAssetDependency(std.string(link), std.string("./" + newName))
        }
        if !moveLinks(in: Pixar.SdfLayer.FindOrOpen(std.string(target), Pixar.SdfLayer.FileFormatArguments()),
                      from,
                      to)
        {
          failed.append(newName)
        }
      }

      if !moveLinks(in: opened, from, to) { failed.append(copy.lastPathComponent) }
      return failed
    }

    /// Points a copied layer's links at the files they meant in the folder it came from, and saves it.
    private nonisolated static func moveLinks(in layer: Pixar.SdfLayerRefPtr,
                                              _ from: URL,
                                              _ to: URL) -> Bool
    {
      guard Pixar.HdAkariIsLayer(layer) else { return false }

      if from != to { Pixar.HdAkariMoveAssetPaths(layer, std.string(from.path), std.string(to.path)) }
      return !layer.pointee.IsDirty() || layer.pointee.Save(false)
    }

    /// Makes a single root prim the default prim, so a file that references this one gets it.
    /// With several roots or none there is no default prim, and one that points at a removed prim
    /// is cleared. A default prim the animator set is kept.
    nonisolated static func settleDefaultPrim(_ stage: UsdStage)
    {
      guard !stage.GetDefaultPrim().isValid else { return }

      // Session layer prims like the onion skins are never saved.
      let layers = stage.GetLayerStack(false)
      let roots = SceneEdit.children(stage.getPseudoRoot()).filter
      { prim in
        layers.contains { $0.pointee.HasSpec(prim.GetPath()) }
      }

      // The default prim is part of the save, so undo leaves it alone.
      Pixar.HdAkariJournalSuspend(true)
      defer { Pixar.HdAkariJournalSuspend(false) }
      if roots.count == 1, let root = roots.first
      {
        _ = SceneEdit.setStageMetadata(stage, defaultPrim: root.GetPath().string)
      }
      else if stage.getRootLayer().pointee.HasDefaultPrim()
      {
        _ = SceneEdit.setStageMetadata(stage, defaultPrim: "/")
      }
    }

    /// Writes the range and playback rate into the live root layer, so that the next save carries them like any other
    /// edit. The file is never touched from outside, because a crate save rewrites the file in place and expects its
    /// old bytes. The rate goes into framesPerSecond only. A new timeCodesPerSecond would make usd recompose every
    /// prim, which stalls big scenes for half a minute, so the layer keeps the rate the scene already composes with.
    nonisolated static func write(_ timeline: Timeline,
                                  into layer: Pixar.SdfLayer)
    {
      // The timeline belongs to the output properties, so undo never takes back what a save wrote.
      Pixar.HdAkariJournalSuspend(true)
      defer { Pixar.HdAkariJournalSuspend(false) }

      // The time code rate falls back to the frame rate when it isn't authored, so it is pinned to its current value
      // before the frame rate changes. Pinning it to the same value doesn't recompose anything.
      if !layer.HasTimeCodesPerSecond() { layer.SetTimeCodesPerSecond(layer.GetTimeCodesPerSecond()) }

      if !layer.HasStartTimeCode()
        || layer.GetStartTimeCode() != timeline.start
      {
        layer.SetStartTimeCode(timeline.start)
      }
      if !layer.HasEndTimeCode()
        || layer.GetEndTimeCode() != timeline.end
      {
        layer.SetEndTimeCode(timeline.end)
      }
      if !layer.HasFramesPerSecond()
        || layer.GetFramesPerSecond() != timeline.rate
      {
        layer.SetFramesPerSecond(timeline.rate)
      }
    }
  }
}
