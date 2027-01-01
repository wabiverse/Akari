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
import protocol SwiftCrossUI.ObservableObject
#if os(macOS)
  import AppKit
  import UniformTypeIdentifiers
#endif
import class SwiftCrossUI.Published

extension Kraken.Layout
{
  /// Adds a prim from the add menu at the 3D cursor. While one group is selected and no parent is given, the new prim
  /// goes inside that group and still lands on the cursor. A script passes the selection that its user had when it
  /// started as `context`, so the prims that the script adds never become the parent of its later adds.
  func add(_ kind: Kraken.AddKind,
           options: Kraken.AddOptions = .standard,
           under parent: String? = nil,
           context: [String]? = nil)
  {
    if mode == .edit { exitEdit() }
    checkpoint("Add \(kind.label)")
    let at = [cursor.x, cursor.y, cursor.z]
    let time = hydra.currentTimeCode
    let chosen = context ?? selection
    let meant = chosen.count == 1 ? chosen.first : nil
    let selected = parent == nil && chosen.count == 1 ? chosen.first : nil
    onStage
    { [self] stage in
      let parent = selected.flatMap { Kraken.SceneEdit.takesNewPrims(stage, $0) ? $0 : nil } ?? parent
      var place = SIMD3(at[0], at[1], at[2])
      var options = options
      // A bone added with a mesh selected runs up through the mesh, ready to be bound to it.
      if kind == .armature,
         options == .standard,
         let selected,
         let fit = Kraken.Rigging.fit(stage,
                                      mesh: selected,
                                      time: time)
      {
        place = fit.base
        options.bone = fit.length
      }
      let path = Kraken.SceneEdit.add(stage,
                                      kind,
                                      at: place,
                                      options: options,
                                      under: parent)
      // An armature shows its bones only while posing, so a new armature lands in pose mode and its bones show at once.
      let armature = Kraken.AddKind.armatures.contains(kind) && !path.isEmpty
        ? Kraken.Animation.character(stage, at: path)
        : nil

      DispatchQueue.main.async
      { [weak self] in
        guard let self, !path.isEmpty else { return }
        self.primsChanged()
        self.select([path])
        if let armature
        {
          self.findCharacters()
          // The mesh that was selected is the one the panel offers to bind.
          self.posing.rigging.meant = meant
          self.posing.start(armature)
        }
      }
    }
  }

  /// Adds solid letters at the cursor, whose words and font are set in the node editor.
  func addText()
  {
    if mode == .edit { exitEdit() }
    checkpoint("Add Text")
    let place = SIMD3(cursor.x, cursor.y, cursor.z)
    let time = hydra.currentTimeCode
    onStage
    { [self] stage in
      let path = Kraken.Nodes.addText(stage, at: place, time)

      DispatchQueue.main.async
      { [weak self] in
        guard let self, let path else { return }

        primsChanged()
        select([path])
      }
    }
  }

  /// Deletes the picked bones while posing, and otherwise the selected objects, for the delete keys and menus.
  func deletePicked()
  {
    if posing.isActive, !posing.picked.isEmpty { posing.rigging.delete() } else { deleteSelected() }
  }

  func deleteSelected()
  {
    guard !selection.isEmpty else { return }

    // A character that goes away lets go of its bones first, or they would keep drawing.
    if let root = posing.character?.root,
       let skeleton = posing.character?.skeleton,
       selection.contains(where: {
         [
           root,
           skeleton,
         ].contains($0) || (root + "/").hasPrefix($0 + "/")
       })
    {
      posing.stop()
    }
    checkpoint("Delete")
    let paths = selection
    let deleted = "Deleted \(paths.count) object\(paths.count == 1 ? "" : "s")"
    onStage
    { [self] stage in
      // The groups that the delete leaves empty go in the same undo step.
      let groups = Kraken.SceneEdit.remove(stage, paths)
      guard !groups.isEmpty else { return }

      DispatchQueue.main.async
      { [weak self] in
        guard let self else { return }
        self.status = deleted + " and \(groups.count) empty group\(groups.count == 1 ? "" : "s")"
        self.primsChanged()
      }
    }

    status = deleted
    select([])
    primsChanged()
  }

  /// Removes the groups that hold nothing and do nothing, as one undoable step, along with each parent that this leaves
  /// empty. A group that something points at, or that another layer has opinions on, stays.
  func purgeEmptyGroups()
  {
    checkpoint("Purge Empty Groups")
    onStage
    { [self] stage in
      let removed = Kraken.SceneEdit.purgeEmptyGroups(stage)

      DispatchQueue.main.async
      { [weak self] in
        guard let self else { return }
        let count = removed.count
        self.status = count == 0 ? "No empty groups to purge" : "Purged \(count) empty group\(count == 1 ? "" : "s")"
        guard count > 0 else { return }

        self.select(self.selection.filter { path in !removed.contains { path == $0 || path.hasPrefix($0 + "/") } })
        self.primsChanged()
      }
    }
  }

  /// Removes the materials that nothing on the stage binds anymore, as one undoable step. This only runs when the user
  /// asks for it, because deleting geometry always leaves its materials alone.
  func purgeUnusedMaterials()
  {
    checkpoint("Purge Unused Materials")
    onStage
    { [self] stage in
      let (removed, kept) = Kraken.SceneEdit.purgeUnusedMaterials(stage)

      DispatchQueue.main.async
      { [weak self] in
        guard let self else { return }
        let count = removed.count
        var message = count == 0 ? "No unused materials to purge"
          : "Purged \(count) unused material\(count == 1 ? "" : "s")"
        if kept > 0 { message += ", kept \(kept) that another layer or file brings in" }
        self.status = message
        guard count > 0 else { return }

        // A purged material that was selected is removed from the selection too.
        self.select(self.selection.filter { path in !removed.contains { path == $0 || path.hasPrefix($0 + "/") } })
        self.primsChanged()
      }
    }
  }

  func duplicateSelected(_ then: @escaping @MainActor @Sendable () -> Void)
  {
    guard !selection.isEmpty else { return }

    checkpoint("Duplicate")
    let paths = selection
    let time = hydra.currentTimeCode
    onStage
    { [self] stage in
      let copies = paths.map { Kraken.SceneEdit.duplicate(stage, $0) }.filter { !$0.isEmpty }
      var placements: [String: Placement] = [:]
      for copy in copies
      {
        placements[copy] = Self.placement(stage, copy, time)
      }

      DispatchQueue.main.async
      { [weak self] in
        guard let self else { return }
        self.placements.merge(placements) { $1 }
        self.primsChanged()
        self.select(copies)
        then()
      }
    }
  }

  func hideSelected()
  {
    guard !selection.isEmpty else { return }

    checkpoint("Hide")
    let paths = selection
    hidden += paths
    onStage
    { stage in
      Kraken.Authoring.batched(stage, paths) { paths.forEach { Kraken.SceneEdit.setHidden(stage, $0, true) } }
    }

    select([])
    primsChanged()
  }

  func unhideAll()
  {
    guard !hidden.isEmpty else { return }

    checkpoint("Unhide All")
    let paths = hidden
    hidden = []
    onStage
    { stage in
      Kraken.Authoring.batched(stage, paths) { paths.forEach { Kraken.SceneEdit.setHidden(stage, $0, false) } }
    }

    select(paths)
    primsChanged()
  }

  /// Writes new local transforms. Only the latest of a drag's writes reaches the stage.
  func setLocals(_ locals: [String: Akari.Math.Double4x4])
  {
    for (path, local) in locals
    {
      placements[path]?.local = local
    }

    let arrays = locals.mapValues(Self.array)
    transformWriter.submit(hydra)
    { stage in
      // hydra hears once about everything a drag moved
      Kraken.Authoring.batched(stage, Array(arrays.keys))
      {
        for (path, local) in arrays
        {
          Kraken.SceneEdit.setTransform(stage, path, local)
        }
      }
    }
  }

  /// Sets a light's size, rect height and cone angle in degrees as its handles drag them.
  func setLight(_ path: String,
                size: Double,
                size2: Double,
                angle: Double)
  {
    if let i = widgets.firstIndex(where: { $0.path == path })
    {
      widgets[i].size = size
      widgets[i].size2 = size2
      if angle > 0 { widgets[i].angle = angle }
    }

    lightWriter.submit(hydra) { stage in Kraken.SceneEdit.setLight(stage,
                                                                   path,
                                                                   size: size,
                                                                   size2: size2,
                                                                   angle: angle) }
  }

  enum Clear
  {
    case location
    case rotation
    case scale
  }

  func clear(_ what: Clear)
  {
    guard !selection.isEmpty else { return }

    checkpoint("Clear \(what == .location ? "Location" : what == .rotation ? "Rotation" : "Scale")")
    var locals: [String: Akari.Math.Double4x4] = [:]
    for path in selection
    {
      guard let p = placements[path] else { continue }
      var (t, r, s) = Self.decompose(p.local)
      switch what
      {
        case .location: t = .zero
        case .rotation: r = .identity
        case .scale: s = SIMD3(repeating: 1)
      }

      locals[path] = Self.compose(t, r, s)
    }

    setLocals(locals)
  }

  nonisolated static func decompose(_ m: Akari.Math.Double4x4) -> (SIMD3<Double>, Akari.Math.QuaternionDouble, SIMD3<Double>)
  {
    let t = SIMD3(m.columns.3.x, m.columns.3.y, m.columns.3.z)
    var x = SIMD3(m.columns.0.x, m.columns.0.y, m.columns.0.z)
    var y = SIMD3(m.columns.1.x, m.columns.1.y, m.columns.1.z)
    var z = SIMD3(m.columns.2.x, m.columns.2.y, m.columns.2.z)

    var s = SIMD3(Akari.Math.length(x), Akari.Math.length(y), Akari.Math.length(z))
    if Akari.Math.dot(Akari.Math.cross(x, y), z) < 0 { s.x = -s.x }

    x /= s.x == 0 ? 1 : s.x
    y /= s.y == 0 ? 1 : s.y
    z /= s.z == 0 ? 1 : s.z

    let r = Akari.Math.QuaternionDouble(Akari.Math.Double3x3(columns: (x, y, z)))
    return (t, r, s)
  }

  nonisolated static func compose(_ t: SIMD3<Double>,
                                  _ r: Akari.Math.QuaternionDouble,
                                  _ s: SIMD3<Double>) -> Akari.Math.Double4x4
  {
    let m = Akari.Math.Double3x3(r) * Akari.Math.Double3x3(diagonal: s)
    return Akari.Math.Double4x4(columns: (SIMD4(m.columns.0, 0), SIMD4(m.columns.1, 0), SIMD4(m.columns.2, 0), SIMD4(t, 1)))
  }

  /// The selection's middle in the world, taken from its origins in object mode or its verts in edit mode.
  var pivot: SIMD3<Double>?
  {
    if mode == .edit
    {
      guard let mesh, let m = mesh.median else { return nil }
      let p = meshWorld * SIMD4(SIMD3<Double>(m), 1)
      return SIMD3(p.x, p.y, p.z)
    }

    let origins = selection.compactMap { placements[$0].map { SIMD3($0.world.columns.3.x, $0.world.columns.3.y, $0.world.columns.3.z) } }
    guard !origins.isEmpty else { return nil }
    return origins.reduce(.zero, +) / Double(origins.count)
  }
}
