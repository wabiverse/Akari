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
import SwiftCrossUI

extension Kraken
{
  /// Shows the picked bone's name and where its joint stands while bones are changed, with buttons to add and delete.
  @MainActor
  struct BoneEditor: View
  {
    @State private var posing: PoseSession

    init(posing: PoseSession)
    {
      _posing = State(wrappedValue: posing)
    }

    var body: some View
    {
      let posing = posing
      PropertiesPanel("Bone")
      {
        if let rig = posing.rig, let bone = posing.bone
        {
          Properties.row("Name")
          {
            NameField(rig.label(bone)) { posing.rigging.rename(bone, to: $0) }
          }
          if posing.picked.count > 1 { Properties.note("\(posing.picked.count) bones picked") }
          axis("X", 0, rig)
          axis("Y", 1, rig)
          axis("Z", 2, rig)
          Properties.row("")
          {
            ControlWidthReader
            { room in
              let share = Double(room - 4) / 2
              HStack(spacing: 4)
              {
                PanelButton("Add Bone",
                            accent: true,
                            width: share) { posing.rigging.extrude() }
                PanelButton("Delete", width: share) { posing.rigging.delete() }
              }
            }
          }
        }
        else
        {
          Properties.note("click a joint, then drag it or press e to add a bone")
        }
      }
    }

    /// Where the joint stands along one axis of the skeleton. It moves as the slider is dragged and is written once it
    /// is released.
    private func axis(_ title: String,
                      _ k: Int,
                      _ rig: Posing.Rig) -> some View
    {
      let rigging = posing.rigging
      // The slider runs a little past the whole skeleton.
      let places = Rigging.binds(rig).map { Akari.Math.length(Posing.Pose.row($0, 3)) }
      let reach = max((places.max() ?? 1) * 1.5, 0.5)
      return Properties.row(title)
      {
        SliderField(value: Binding(get: { rigging.place(k) },
                                   set: { rigging.scrub(k, $0) }),
                    range: -reach ... reach,
                    step: 0.001,
                    live: true,
                    ended: { rigging.endDrag() },
                    name: "bone." + title) { String(format: "%.3f", $0) }
      }
    }
  }

  /// A line of text that names something, and passes the name on once editing ends.
  @MainActor
  struct NameField: View
  {
    let name: String
    let commit: (String) -> Void

    @State private var typed: String?
    @Environment(\.controlWidth) private var ownControlWidth

    init(_ name: String,
         commit: @escaping (String) -> Void)
    {
      self.name = name
      self.commit = commit
    }

    var body: some View
    {
      let text = Binding(get: { typed ?? name },
                         set: { typed = $0 })
      let done =
      {
        if let typed { commit(typed) }
        typed = nil
      }
      #if os(macOS)
        NativeTextField(text: text,
                        width: Double(ownControlWidth ?? Properties.controlWidth),
                        onCommit: { _ in done() })
      #else
        TextField("", text: text)
          .font(Properties.font)
          .onSubmit { done() }
          .frame(width: Double(ownControlWidth ?? Properties.controlWidth))
      #endif
    }
  }

  /// Shows which bone the brush paints for and how it paints.
  @MainActor
  struct WeightControls: View
  {
    @State private var posing: PoseSession
    @State private var rigging: RigSession

    init(posing: PoseSession)
    {
      _posing = State(wrappedValue: posing)
      _rigging = State(wrappedValue: posing.rigging)
    }

    var body: some View
    {
      let posing = posing
      let rigging = rigging
      PropertiesPanel("Weights")
      {
        if let rig = posing.rig
        {
          Properties.row("Bone")
          {
            ControlWidthReader
            { room in
              HeaderMenu(posing.bone.map { rig.label($0) } ?? "Pick a Bone",
                         width: Double(room))
              {
                rig.names.indices.map
                { joint in
                  MenuEntry(title: rig.label(joint),
                            checked: posing.bone == joint) { posing.pick(joint, extend: false) }
                }
              }
            }
          }
          Properties.row("Points")
          {
            Text(rigging.reach)
              .font(Properties.font)
              .foregroundColor(Properties.text)
          }
        }
        Properties.slider("Size",
                          rigging.$radius,
                          in: RigSession.radii,
                          step: 1,
                          fallback: RigSession.defaultRadius) { "\(Int($0)) px" }
        Properties.slider("Strength",
                          rigging.$strength,
                          in: 0.01 ... 1,
                          step: 0.01,
                          fallback: RigSession.defaultStrength) { String(format: "%.2f", $0) }
        Properties.check("Symmetry",
                         rigging.$symmetric,
                         fallback: RigSession.defaultSymmetric)
        Properties.note("red follows the bone fully, blue not at all")
      }
    }
  }

  /// Lists the meshes that the character's bones move, and binds more.
  @MainActor
  struct SkinControls: View
  {
    @State private var posing: PoseSession
    @State private var rigging: RigSession
    /// The cloth that is laid over a body, and that body.
    @State private var cloth: String?
    @State private var under: String?
    let expanded: Bool

    init(posing: PoseSession,
         expanded: Bool)
    {
      self.expanded = expanded
      _posing = State(wrappedValue: posing)
      _rigging = State(wrappedValue: posing.rigging)
    }

    private func title(_ path: String) -> String
    {
      path.split(separator: "/").last.map(String.init) ?? path
    }

    /// Binds the next loose mesh with the weights of one that moves already, for trims that sit on cloth.
    @ViewBuilder
    private func copyWeights(_ meshes: [String]) -> some View
    {
      if let first = rigging.loose.first, !meshes.isEmpty
      {
        Properties.row("")
        {
          ControlWidthReader
          { room in
            HeaderMenu("Copy Weights to \(title(first))", width: Double(room))
            {
              meshes.map
              { source in
                MenuEntry(title: "From \(title(source))") { rigging.copyWeights(from: source, to: [first]) }
              }
            }
          }
        }
      }
    }

    /// Picks a cloth and the body it lies on, and lets the cloth go along with the body wherever it is close to it.
    @ViewBuilder
    private func layOver(_ meshes: [String]) -> some View
    {
      let cloth = cloth.flatMap { meshes.contains($0) ? $0 : nil }
      let under = under.flatMap { meshes.contains($0) ? $0 : nil }
      Properties.row("Cloth") { meshMenu(cloth, meshes) { self.cloth = $0 } }
      Properties.row("Lies On") { meshMenu(under, meshes.filter { $0 != cloth }) { self.under = $0 } }
      Properties.slider("Reach",
                        rigging.$layReach,
                        in: 0.01 ... 1,
                        step: 0.01,
                        fallback: RigSession.defaultLayReach) { String(format: "%.2f", $0) }
      if let cloth, let under, cloth != under
      {
        Properties.row("")
        {
          PanelButton("Follow the Body")
          {
            rigging.lay(cloth,
                        over: [under],
                        following: posing.picked.isEmpty ? nil : Set(posing.picked))
          }
        }
        if !posing.picked.isEmpty { Properties.note("only follows the picked bones") }
      }
    }

    private func meshMenu(_ picked: String?,
                          _ meshes: [String],
                          _ pick: @escaping (String) -> Void) -> some View
    {
      ControlWidthReader
      { room in
        HeaderMenu(picked.map(title) ?? "Pick a Mesh", width: Double(room))
        {
          meshes.map { mesh in MenuEntry(title: title(mesh)) { pick(mesh) } }
        }
      }
    }

    var body: some View
    {
      let rigging = rigging
      let meshes = posing.rig?.meshes ?? []
      PropertiesPanel("Skin", expanded: expanded)
      {
        if rigging.isBinding { Properties.note("binding") }
        if meshes.isEmpty, rigging.loose.isEmpty { Properties.note("add a mesh to bind to these bones") }
        // A character made of a great many pieces only lists the first of them.
        ForEach(Array(meshes.prefix(24)), id: \.self)
        { mesh in
          HStack(spacing: 4)
          {
            Text(title(mesh))
              .font(Properties.font)
              .foregroundColor(Properties.text)
              .frame(minWidth: 0.0, maxWidth: .infinity, alignment: .leading)
            ListSignButton(minus: true, lit: false) { rigging.unbind(mesh) }
              .propertyHelp(PropertyHelp(name: "Unbind",
                                         summary: "Lets go of the mesh, which stays where it is."))
          }
          .padding(.horizontal, 6)
        }
        if meshes.count > 24 { Properties.note("and \(meshes.count - 24) more") }
        if let first = rigging.loose.first
        {
          Properties.row("")
          {
            PanelButton("Bind \(title(first))", accent: meshes.isEmpty) { rigging.bind([first]) }
          }
        }
        if rigging.loose.count > 1
        {
          Properties.row("")
          {
            ControlWidthReader
            { room in
              HeaderMenu("Bind Another Mesh", width: Double(room))
              {
                rigging.loose.dropFirst().map { mesh in MenuEntry(title: title(mesh)) { rigging.bind([mesh]) } }
              }
            }
          }
        }
        copyWeights(meshes)
        if meshes.count > 1 { layOver(meshes) }
        if !meshes.isEmpty
        {
          Properties.row("")
          {
            PanelButton("Automatic Weights") { rigging.bind(meshes) }
          }
          if !posing.picked.isEmpty
          {
            Properties.row("")
            {
              PanelButton("Weights From Picked Bones") { rigging.bind(meshes, to: Set(posing.picked)) }
            }
          }
        }
      }
    }
  }
}
