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

import SwiftCrossUI

extension Kraken
{
  /// The one click posing tools, sorted into the groups they work in. What acts on bones acts on the picked ones, and on
  /// the whole character when nothing is picked. The viewport's toolbar and the touch bar both show these.
  @MainActor
  struct PoseTools
  {
    struct Item
    {
      let title: String
      /// What its tooltip says it does.
      var help = ""
      let symbol: String
      var lit = false
      var enabled = true
      let action: @MainActor () -> Void
    }

    let posing: PoseSession

    var groups: [[Item]]
    {
      switch posing.rigging.work
      {
        case .bones: [bones]
        case .weights: [
            brushes,
            weights,
          ]
        case .pose: posing.body == nil ? [
            keys,
            motion,
          ] : [
            keys,
            pose,
            motion,
          ]
      }
    }

    private var bones: [Item]
    {
      let rigging = posing.rigging
      let none = posing.picked.isEmpty
      return [
        Item(title: "Add Bone",
             help: "Grows a bone out of the picked joint. E does the same and follows the pointer.",
             symbol: "plus",
             enabled: !none) { rigging.extrude() },
        Item(title: "Delete Bone",
             help: "Deletes the picked bones. The bones above take over their weights.",
             symbol: "trash",
             enabled: !none) { rigging.delete() },
        symmetry,
      ]
    }

    private var symmetry: Item
    {
      let rigging = posing.rigging
      return Item(title: "Symmetry",
                  help: "Changes the left and right sides of the body together.",
                  symbol: "arrow.left.and.right.righttriangle.left.righttriangle.right",
                  lit: rigging.symmetric) { rigging.symmetric.toggle() }
    }

    private var brushes: [Item]
    {
      let rigging = posing.rigging
      return [
        Item(title: "Add",
             help: "Paints more of the picked bone's weight.",
             symbol: "plus",
             lit: rigging.brush == .add) { rigging.brush = .add },
        Item(title: "Subtract",
             help: "Paints the picked bone's weight away. The other bones take it over.",
             symbol: "minus",
             lit: rigging.brush == .subtract) { rigging.brush = .subtract },
        Item(title: "Smooth",
             help: "Evens out the weights under the brush, so the mesh bends softly.",
             symbol: "drop",
             lit: rigging.brush == .smooth) { rigging.brush = .smooth },
      ]
    }

    private var weights: [Item]
    {
      let posing = posing
      return [
        symmetry,
        Item(title: "Automatic Weights",
             help: "Works out the weights of every bound mesh again from where the bones stand.",
             symbol: "wand.and.stars",
             enabled: !posing.rigging.isBinding) { posing.rigging.bind(posing.rig?.meshes ?? []) },
      ]
    }

    /// The picked hands and feet, which can be planted.
    private var limbs: Bool
    {
      guard let rig = posing.rig else { return false }

      return posing.picked.contains { rig.legs.contains($0) || rig.arms.contains($0) }
    }

    /// The picked bones the body can be pulled by, which can be pinned.
    private var pinnable: [Int]
    {
      guard posing.wholeBody, let body = posing.body else { return [] }

      return posing.picked.filter { body.pulls($0) }
    }

    private var keys: [Item]
    {
      let posing = posing
      let none = posing.picked.isEmpty
      return [
        Item(title: "Key",
             help: none ? "Keys the whole pose at this frame." : "Keys the picked bones at this frame.",
             symbol: "diamond.fill") { none ? posing.keyPose() : posing.keyBone() },
        Item(title: "Copy",
             help: none ? "Copies the whole pose." : "Copies the pose of the picked bones.",
             symbol: "doc.on.doc") { posing.copyPose() },
        Item(title: "Paste",
             help: "Pastes the copied pose at this frame.",
             symbol: "doc.on.clipboard",
             enabled: !posing.copied.isEmpty) { posing.pastePose() },
      ]
    }

    private var pose: [Item]
    {
      let posing = posing
      let none = posing.picked.isEmpty
      return [
        // With bones picked it copies them to the other side, and otherwise the whole pose flips.
        Item(title: none ? "Flip" : "Mirror",
             help: none ? "Swaps the left and right sides of the pose." : "Copies the picked bones to the other side.",
             symbol: "arrow.left.and.right.righttriangle.left.righttriangle.right")
        { none ? posing.mirrorPose() : posing.mirrorPicked() },
        Item(title: "Look",
             help: "Turns the head toward the camera.",
             symbol: "eye") { posing.lookAtCamera() },
        Item(title: "Pin",
             help: "Holds the picked bones in place while the rest of the body moves.",
             symbol: "pin.fill",
             lit: !pinnable.isEmpty && posing.hold.pins.isSuperset(of: pinnable),
             enabled: !pinnable.isEmpty) { posing.togglePins() },
        Item(title: "Plant",
             help: "Keeps the picked hands and feet where they are for the frames that follow.",
             symbol: "arrow.down.to.line",
             enabled: limbs) { posing.plant() },
      ]
    }

    private var motion: [Item]
    {
      let posing = posing
      return [
        Item(title: "Step",
             help: "Holds each key until the next one.",
             symbol: "stairs") { posing.interpolate(as: .held) },
        Item(title: "Even",
             help: "Moves between keys at an even speed.",
             symbol: "line.diagonal") { posing.interpolate(as: .linear) },
        Item(title: "Smooth",
             help: "Eases between keys along a curve.",
             symbol: "point.topleft.down.to.point.bottomright.curvepath") { posing.interpolate(as: .curve) },
      ]
    }
  }

  /// The posing tools over the bottom of the touch viewport, which has no header and little room down its side. They take two
  /// rows, since a phone is too narrow for one.
  @MainActor
  struct PoseBar: View
  {
    @State private var posing: PoseSession
    @State private var rigging: RigSession
    @State private var inspector: Inspector
    let layout: Layout

    init(layout: Layout)
    {
      self.layout = layout
      _posing = State(wrappedValue: layout.posing)
      _rigging = State(wrappedValue: layout.posing.rigging)
      _inspector = State(wrappedValue: layout.inspector)
    }

    var body: some View
    {
      let posing = posing
      return VStack(spacing: 4)
      {
        if posing.isActive, rigging.work != .pose
        {
          let groups = PoseTools(posing: posing).groups
          row(groups.flatMap(\.self) + [PoseTools.Item(title: "Pose",
                                                       symbol: "figure.arms.open") { posing.rigging.turn(to: .pose) }])
        }
        else if posing.isActive
        {
          SliderField(value: Binding(get: { posing.between },
                                     set: { posing.lean($0) }),
                      range: 0 ... 1,
                      step: 0.01,
                      width: 190,
                      live: true,
                      ended: { posing.endLean() },
                      name: "between",
                      fallback: 0.5)
          {
            $0 < 0.005 ? "Pose Before" : $0 > 0.995 ? "Pose After" : String(format: "Between %.0f%%",
                                                                            $0 * 100)
          }
          let groups = PoseTools(posing: posing).groups
          row(Array(groups.dropLast().joined()))
          row((groups.last ?? []) + drawn)
        }
        else if inspector.character != nil, layout.tab == .animation
        {
          row([PoseTools.Item(title: "Pose", symbol: "figure.arms.open") { layout.enterPose() }])
        }
      }
      // The mode and the last message read out under the bar.
      .padding(.bottom, 46)
    }

    /// The switches that sit in the header on a desktop.
    private var drawn: [PoseTools.Item]
    {
      let posing = posing
      return [
        PoseTools.Item(title: "Ghosts",
                       symbol: "square.3.layers.3d",
                       lit: posing.onion) { posing.onion.toggle() },
        PoseTools.Item(title: "Path",
                       symbol: "scribble.variable",
                       lit: posing.showsPath) { posing.showsPath.toggle() },
        PoseTools.Item(title: "Done", symbol: "checkmark") { posing.stop() },
      ]
    }

    private func row(_ items: [PoseTools.Item]) -> some View
    {
      HStack(spacing: 2)
      {
        ForEach(Array(items.indices), id: \.self) { PoseTool(items[$0]) }
      }
      .padding(4)
      .background
      {
        // A tap between two tools stays on the bar and doesn't pick what is behind it. It is on the background, since on
        // the bar itself it would take the tools' own taps.
        RoundedRectangle(cornerRadius: 6)
          .fill(Color(srgbWhite: 0.13, opacity: 0.92))
          .onTapGesture {}
      }
    }
  }

  /// A posing tool, an icon over its name.
  @MainActor
  struct PoseTool: View
  {
    let item: PoseTools.Item

    @State private var hovered = false

    init(_ item: PoseTools.Item)
    {
      self.item = item
    }

    private var fill: Color
    {
      if item.lit { return Properties.accent }
      return item.enabled && hovered ? Properties.fieldHover : Color.clear
    }

    var body: some View
    {
      VStack(spacing: 1)
      {
        SymbolIcon(item.symbol,
                   size: 12,
                   white: item.enabled ? 0.9 : 0.35)
          .frame(height: 16)
        Text(item.title)
          .font(.system(size: 10))
          .foregroundColor(item.enabled ? Properties.text : Color(srgbWhite: 0.4))
      }
      .frame(width: 42, height: 36)
      .background(RoundedRectangle(cornerRadius: 4).fill(fill))
      .onHover { hovered = $0 }
      .onTapGesture { if item.enabled { item.action() } }
    }
  }
}
