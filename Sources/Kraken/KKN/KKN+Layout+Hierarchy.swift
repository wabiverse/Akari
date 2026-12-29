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

extension Kraken.Layout
{
  /// Moves paths from under one prim to under another.
  private func repoint(_ paths: [String],
                       _ from: String,
                       _ to: String) -> [String]
  {
    paths.map
    { path in
      guard path != from else { return to }
      return path.hasPrefix(from + "/") ? to + path.dropFirst(from.count) : path
    }
  }

  /// Renames a prim, which is the active one by default.
  func rename(_ path: String? = nil,
              to name: String,
              then done: (@MainActor (String) -> Void)? = nil)
  {
    guard let path = path ?? active, !name.isEmpty else { return }

    if mode == .edit { exitEdit() }
    checkpoint("Rename")
    onStage
    { [self] stage in
      let renamed = Kraken.SceneEdit.rename(stage, path, name)

      DispatchQueue.main.async
      { [weak self] in
        guard let self else { return }
        guard !renamed.isEmpty
        else
        {
          status = "Couldn't rename \(path.split(separator: "/").last ?? "")"
          return
        }

        placements = placements.reduce(into: [:]) { $0[self.repoint([$1.key], path, renamed)[0]] = $1.value }
        hidden = repoint(hidden, path, renamed)

        status = "Renamed to \(renamed.split(separator: "/").last ?? "")"
        primsChanged()
        select(repoint(selection, path, renamed))
        inspector.load(active)
        done?(renamed)
      }
    }
  }

  /// Parents the selected objects to a prim, which is the active one by default.
  func parentSelected(to parent: String? = nil,
                      then done: (@MainActor ([String]) -> Void)? = nil)
  {
    let target = parent ?? active
    let children = selection.filter { $0 != target }
    guard let target, !children.isEmpty
    else
    {
      status = "Select the children, then the parent last"
      return
    }

    // Meshes given to an armature follow its bones, the way they do when a character is built.
    if parent == nil, let character = inspector.character, [character.root, character.skeleton].contains(target)
    {
      bindSelected()
      return
    }

    if mode == .edit { exitEdit() }
    checkpoint(parent == nil ? "Clear Parent" : "Parent")
    let time = hydra.currentTimeCode
    onStage
    { [self] stage in
      var moved: [(String, String)] = []

      // Go deepest first, so that a moved child never strands a grandchild.
      for path in children.sorted(by: { $0.count > $1.count })
      {
        let next = Kraken.SceneEdit.reparent(stage,
                                             path,
                                             under: target,
                                             time)
        if !next.isEmpty { moved.append((path, next)) }
      }

      DispatchQueue.main.async
      { [weak self] in
        guard let self else { return }
        var selection = selection
        for (from, to) in moved
        {
          selection = repoint(selection, from, to)
        }

        status = moved.isEmpty ? "Couldn't parent" : "Parented \(moved.count) to \(target.split(separator: "/").last ?? "/")"
        placements = [:]
        primsChanged()
        select(selection)
        done?(moved.map(\.1))
      }
    }
  }

  /// Adds a variant to the active prim and selects it.
  func addVariant(set: String,
                  variant: String)
  {
    guard let path = active, !set.isEmpty, !variant.isEmpty else { return }

    checkpoint("Add Variant \(variant)")
    onStage
    { [self] stage in
      let added = Kraken.SceneEdit.addVariant(stage,
                                              path,
                                              set: set,
                                              variant: variant,
                                              select: true)

      DispatchQueue.main.async
      { [weak self] in
        guard let self else { return }
        status = added ? "Added \(set)=\(variant)" : "Couldn't add \(set)=\(variant)"
        primsChanged()
        inspector.load(path)
      }
    }
  }

  func selectVariant(set: String,
                     variant: String,
                     on path: String? = nil)
  {
    guard let path = path ?? active else { return }

    checkpoint("Select Variant \(variant)")
    onStage
    { [self] stage in
      Kraken.SceneEdit.selectVariant(stage,
                                     path,
                                     set: set,
                                     variant: variant)

      DispatchQueue.main.async
      { [weak self] in
        guard let self else { return }

        // A variant switch can change everything under the prim.
        placements = [:]
        primsChanged()
        inspector.load(path)
      }
    }
  }

  /// Sends edits into a variant of the active prim, or back to the layer itself when `variant` is nil.
  func editVariant(set: String,
                   variant: String?,
                   on path: String? = nil)
  {
    guard let variant
    else
    {
      onStage { _ in Kraken.Authoring.variantEdit = nil }
      editingVariant = nil
      status = "Editing \(departmentName)"
      inspector.reload()
      return
    }

    guard let path = path ?? active else { return }

    selectVariant(set: set,
                  variant: variant,
                  on: path)
    onStage { _ in Kraken.Authoring.variantEdit = (path, set, variant) }
    editingVariant = "\(path.split(separator: "/").last ?? ""){\(set)=\(variant)}"
    status = "Editing inside \(editingVariant ?? "")"
    inspector.reload()
  }

  /// Sets the stage's up axis, default prim and documentation, leaving empty ones alone.
  func setStageMetadata(upAxis: String = "",
                        defaultPrim: String = "",
                        documentation: String = "")
  {
    checkpoint("Stage Metadata")
    let was = stageMetrics
    nonisolated(unsafe) let engine = engine
    onStage
    { [self] stage in
      let ok = Kraken.SceneEdit.setStageMetadata(stage,
                                                 upAxis: upAxis,
                                                 defaultPrim: defaultPrim,
                                                 documentation: documentation)
      let metrics = Self.adoptStageMetrics(stage,
                                           engine: engine,
                                           hydra: hydra,
                                           was: was)

      DispatchQueue.main.async
      { [weak self] in
        guard let self else { return }

        stageMetricsAdopted(metrics)
        if !ok { status = "Couldn't set the stage's metadata" }
        primsChanged()
      }
    }
  }

  /// Sets how many meters and kilograms one unit of the stage is, and how many time codes go by in a second, leaving
  /// the ones passed as nil alone. Like the other stage settings, it can be undone and is saved with the scene.
  func setStageUnits(metersPerUnit: Double? = nil,
                     kilogramsPerUnit: Double? = nil,
                     timeCodesPerSecond: Double? = nil)
  {
    checkpoint("Stage Units")
    let was = stageMetrics
    nonisolated(unsafe) let engine = engine
    onStage
    { [self] stage in
      let ok = Kraken.SceneEdit.setStageUnits(stage,
                                              metersPerUnit: metersPerUnit,
                                              kilogramsPerUnit: kilogramsPerUnit,
                                              timeCodesPerSecond: timeCodesPerSecond)
      let metrics = Self.adoptStageMetrics(stage,
                                           engine: engine,
                                           hydra: hydra,
                                           was: was)

      DispatchQueue.main.async
      { [weak self] in
        guard let self else { return }

        stageMetricsAdopted(metrics)
        if !ok { status = "Couldn't set the stage's units" }
        primsChanged()
      }
    }
  }

  /// Reads the stage's up axis and units, and brings the renderer and the view up to them. An edit, an undo or a
  /// redo can change them, and each of those calls this on the stage's queue with the metrics from before it.
  nonisolated static func adoptStageMetrics(_ stage: UsdStage,
                                            engine: Akari.RenderEngine,
                                            hydra: Hydra.RenderEngine,
                                            was: StageMetrics) -> StageMetrics
  {
    let metrics = StageMetrics(isZUp: UsdGeom.getUpAxis(for: stage) == .z,
                               metersPerUnit: UsdGeom.getMetersPerUnit(for: stage),
                               kilogramsPerUnit: Pixar.HdAkariStageKilogramsPerUnit(stage),
                               timeCodesPerSecond: stage.GetTimeCodesPerSecond())
    guard metrics != was else { return metrics }

    // The renderer drops what it worked out along the old up axis or in the old units, like its shadows, light probes
    // and fog, and works them out again.
    engine.labfx.setStageUpAxis(isZUp: metrics.isZUp)
    engine.labfx.setStageMetersPerUnit(metrics.metersPerUnit)

    // The view camera only orbits around the up axis it was made for, so a new one is made and framed. The view
    // looks at the scene from the same side, so the axis gizmo and the grid turn with the stage.
    if metrics.isZUp != was.isZUp
    {
      hydra.viewCamera = Hydra.Camera(isZUp: metrics.isZUp)
      Kraken.Lib.StageManager.frameStartView(hydra)
    }

    return metrics
  }

  /// Takes up metrics that `adoptStageMetrics` read, for the panels, the gizmos and the other viewports.
  func stageMetricsAdopted(_ metrics: StageMetrics)
  {
    guard metrics != stageMetrics else { return }

    if metrics.timeCodesPerSecond != stageMetrics.timeCodesPerSecond { adoptTimeCodes?(metrics.timeCodesPerSecond) }
    stageMetrics = metrics
    NotificationCenter.default.post(name: Kraken.stageMetricsChanged, object: self)
    viewport?.invalidate()
  }
}

extension Kraken
{
  /// Posted when the stage's up axis or units change, so the other viewports can follow them.
  static let stageMetricsChanged = Notification.Name("KrakenStageMetricsChanged")
}
