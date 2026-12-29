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
import SwiftCrossUI
#if os(macOS)
  import AppKit
  import AppKitBackend
#endif

extension Kraken
{
  /// The outliner lists the stage's prims with their hierarchy, types and composition, and lets you select, hide and
  /// deactivate them.
  struct PrimOutliner
  {
    let layout: Kraken.Layout
    /// The area it shows in, for its editor button.
    var slot: AreaSlot?
    static let height: Double = 260
  }

  /// What a row's icon shows a prim as.
  enum OutlinerKind
  {
    case geometry
    case camera
    case light
    case shading
    case group
    case bone
    case clip
    case other
  }

  /// A composition arc on a row, shown as a badge.
  enum OutlinerArc: CaseIterable
  {
    case references
    case payloads
    case variants
    case inherits
    case specializes

    var letter: String
    {
      switch self
      {
        case .references: "R"
        case .payloads: "P"
        case .variants: "V"
        case .inherits: "I"
        case .specializes: "S"
      }
    }
  }

  struct OutlinerRow
  {
    var path = ""
    var name = ""
    var kind = OutlinerKind.other
    /// The prim's schema type, which decides its icon.
    var type = ""
    var depth = 0
    var hasChildren = false
    var active = true
    var defined = true
    var hidden = false
    var instance = false
    var proxy = false
    /// A group that holds nothing and has nothing authored on it, which the outliner dims.
    var bare = false
    var arcs: [OutlinerArc] = []
    /// A bone of a skeleton, which isn't a prim. It holds the skeleton's path and the joint's path inside it. Its row's
    /// path is the two joined, so it opens and closes under the skeleton as a prim would.
    var skeleton: String?
    var joint: String?
    /// For a material row listed under the geometry it is bound to, this is the path of that geometry. The row's own
    /// path is the material's path, so picking the row selects the material and the properties panel edits it.
    var holder: String?
  }

  enum OutlinerScan
  {
    nonisolated static func children(_ prim: UsdPrim) -> [UsdPrim]
    {
      var range = prim.isInstance || prim.IsInstanceProxy()
        ? prim.GetFilteredChildren(Pixar.UsdTraverseInstanceProxies())
        : prim.GetAllChildren()
      var out: [UsdPrim] = []
      while let child = range.next()
      {
        out.append(child)
      }
      return out
    }

    /// Returns whether a prim is part of a material network, which means it is a material, a shader or a node graph.
    nonisolated static func shading(_ prim: UsdPrim) -> Bool
    {
      prim.isA(.material)
        || prim.isA(.shader)
        || prim.isA(.nodeGraph)
    }

    /// returns whether a prim sets up the render, which means it is render settings, a product, a var or a pass
    nonisolated static func rendering(_ prim: UsdPrim) -> Bool
    {
      prim.isA(.renderSettingsBase)
        || prim.isA(.renderVar)
        || prim.isA(.renderPass)
    }

    /// returns whether a scope holds nothing but prims the scene view hides, the way a looks scope holds materials
    nonisolated static func holdsOnlyHidden(_ prim: UsdPrim) -> Bool
    {
      guard prim.isA(.scope) || prim.typeName.IsEmpty() else { return false }

      let inside = children(prim)
      return !inside.isEmpty && inside.allSatisfy(hides)
    }

    /// returns whether the scene view leaves a prim out, like material networks, render setup and the scopes holding them
    nonisolated static func hides(_ prim: UsdPrim) -> Bool
    {
      shading(prim)
        || rendering(prim)
        || holdsOnlyHidden(prim)
    }

    /// returns the prims a row lists under it, which leaves out the hidden ones and the deleted parts of a referenced
    /// asset, unless every prim on the stage is shown. A prim that was only unchecked keeps its row
    nonisolated static func listed(_ prim: UsdPrim,
                                   everything: Bool) -> [UsdPrim]
    {
      let all = children(prim)
      return everything ? all : all.filter { !hides($0) && !SceneEdit.deleted($0) }
    }

    /// Returns the material the scene view lists under a piece of geometry. For a mesh or another gprim, it is the
    /// bound material. For a geom subset, it is the subset's material when that differs from its mesh's material.
    nonisolated static func material(_ prim: UsdPrim) -> String?
    {
      func bound(_ p: UsdPrim) -> String?
      {
        let material = Pixar.UsdShadeMaterialBindingAPI(p).ComputeBoundMaterial(.allPurpose, nil, true)
        return material.GetPrim().isValid ? material.GetPath().string : nil
      }

      if prim.isA(.gprim) { return bound(prim) }
      guard prim.typeName.string == "GeomSubset", let own = bound(prim) else { return nil }

      return own == bound(prim.GetParent()) ? nil : own
    }

    /// Returns the prims whose names contain `query`, along with every prim above them. It also returns the matching
    /// materials that the scene view shows under geometry, so a search finds a material by name under the meshes it is
    /// bound to.
    nonisolated static func matches(_ stage: UsdStage,
                                    _ query: String,
                                    everything: Bool) -> (prims: Set<String>, materials: Set<String>)
    {
      var prims = Set<String>()
      var materials = Set<String>()
      func keep(_ prim: UsdPrim)
      {
        var p = prim
        while p.isValid, !p.GetPath().IsAbsoluteRootPath(), prims.insert(p.GetPath().string).inserted
        {
          p = p.GetParent()
        }
      }

      func search(_ prim: UsdPrim)
      {
        for child in listed(prim, everything: everything)
        {
          if child.name.string.localizedCaseInsensitiveContains(query) { keep(child) }
          if !everything,
             let material = material(child),
             (material.split(separator: "/").last.map(String.init) ?? material).localizedCaseInsensitiveContains(query)
          {
            materials.insert(material)
            keep(child)
          }

          search(child)
        }
      }

      search(stage.GetPseudoRoot())
      return (prims, materials)
    }

    /// The joints a skeleton names, each as a path from its root joint.
    nonisolated static func joints(_ skeleton: UsdPrim) -> [String]
    {
      guard let attribute = skeleton.attribute(named: "joints") else { return [] }

      return Pixar.HdAkariArrayStrings(attribute).map { String($0) }
    }

    /// Returns the rows under the expanded prims, in order, with the pseudo root's children at depth 0. The scene view
    /// leaves out the material networks, and `everything` lists every prim on the stage as it is.
    nonisolated static func rows(_ stage: UsdStage,
                                 expanded: Set<String>,
                                 everything: Bool,
                                 query: String = "") -> [OutlinerRow]
    {
      let time = Pixar.UsdTimeCode.Default()
      var rows: [OutlinerRow] = []
      let found = query.isEmpty ? nil : matches(stage, query, everything: everything)

      /// The bones of a skeleton as a tree, each placed under the joint its path names as its parent.
      func bones(_ joints: [String],
                 of skeleton: String,
                 _ depth: Int)
      {
        guard !joints.isEmpty else { return }

        var below: [String: [String]] = [:]
        for joint in joints
        {
          let parent = joint.split(separator: "/").dropLast().joined(separator: "/")
          below[parent, default: []].append(joint)
        }
        func walk(_ parent: String,
                  _ depth: Int)
        {
          for joint in below[parent] ?? []
          {
            let path = skeleton + "/" + joint
            let open = below[joint]?.isEmpty == false
            rows.append(OutlinerRow(path: path,
                                    name: joint.split(separator: "/").last.map(String.init) ?? joint,
                                    kind: .bone,
                                    depth: depth,
                                    hasChildren: open,
                                    skeleton: skeleton,
                                    joint: joint))
            if open, expanded.contains(path) { walk(joint, depth + 1) }
          }
        }
        walk("", depth)
      }

      func visit(_ prim: UsdPrim,
                 _ depth: Int)
      {
        for child in listed(prim, everything: everything)
        {
          let path = child.GetPath().string
          // A search lists only the prims it found and the prims that hold them.
          if let found, !found.prims.contains(path) { continue }

          var arcs: [OutlinerArc] = []
          if child.HasAuthoredReferences() { arcs.append(.references) }
          if child.HasAuthoredPayloads() { arcs.append(.payloads) }
          if child.HasVariantSets() { arcs.append(.variants) }
          if child.HasAuthoredInherits() { arcs.append(.inherits) }
          if child.HasAuthoredSpecializes() { arcs.append(.specializes) }
          let type = child.typeName.string
          let kind: OutlinerKind = child.isA(.camera) ? .camera : child.hasAPI(.lightAPI) ? .light
            : shading(child) ? .shading
            : type == "SkelAnimation" ? .clip
            : child.isA(.gprim)
            || child.isA(.pointInstancer) ? .geometry
            : child.isA(.scope)
            || child.typeName.IsEmpty() ? .group : .other
          // A skeleton's bones aren't prims, so they are listed under it from its joints.
          let joints = type == "Skeleton" ? Self.joints(child) : []
          // The scene view leaves out the material scopes, so it nests the bound material under its geometry instead.
          let material = everything ? nil : Self.material(child)
          let row = OutlinerRow(path: path,
                                name: child.name.string,
                                kind: kind,
                                type: type,
                                depth: depth,
                                hasChildren: !listed(child, everything: everything).isEmpty
                                  || !joints.isEmpty
                                  || material != nil,
                                active: child.IsActive(),
                                defined: child.IsDefined(),
                                hidden: child.isA(.imageable) && SceneEdit.invisible(child, time),
                                instance: child.isInstance,
                                proxy: child.IsInstanceProxy(),
                                bare: arcs.isEmpty && SceneEdit.isBareGroup(child),
                                arcs: arcs)
          rows.append(row)
          // A search opens every prim it lists, so that what it found inside them shows.
          if row.hasChildren, found != nil || expanded.contains(path)
          {
            if let material, found?.materials.contains(material) ?? true
            {
              rows.append(OutlinerRow(path: material,
                                      name: material.split(separator: "/").last.map(String.init) ?? material,
                                      kind: .shading,
                                      type: "Material",
                                      depth: depth + 1,
                                      holder: path))
            }

            visit(child, depth + 1)
            if found == nil { bones(joints, of: path, depth + 1) }
          }
        }
      }

      visit(stage.GetPseudoRoot(), 0)
      return rows
    }
  }
}

extension Kraken.OutlinerRow
{
  func expandedTitle(_ open: Bool) -> String
  {
    open ? "Collapse Hierarchy" : "Expand Hierarchy"
  }
}
