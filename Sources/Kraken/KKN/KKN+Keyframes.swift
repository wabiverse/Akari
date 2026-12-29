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
import Foundation
import HdAkari
import HydraKit
import SwiftCrossUI
import protocol SwiftCrossUI.ObservableObject
import class SwiftCrossUI.Published
#if os(macOS)
  import AppKit
  import AppKitBackend
#endif

extension Kraken
{
  /// Something that can be keyed: either a prim attribute or a prim's whole transform.
  struct KeyTarget: Hashable
  {
    static let transform = "~transform"

    var path: String
    var name: String

    var id: String
    {
      path + "." + name
    }

    var isTransform: Bool
    {
      name == Self.transform
    }
  }

  /// Whether a property is animated, and whether it has a key on the current frame.
  enum KeyState: Comparable
  {
    case none
    case animated
    case keyed
  }

  /// Keyframe editing. I inserts a key under the pointer, alt I deletes it, and shift alt I clears them all.
  @MainActor
  final class Keyframes: ObservableObject
  {
    @Published var autoKey = false

    /// Bumped after every key edit so that the views showing keys reload them.
    @Published var revision = 0

    /// The keyable field under the pointer, set on hover by the native number and color fields.
    static var hovered: KeyTarget?

    weak var layout: Layout?
    weak var timeline: Timeline?

    /// Unkeyed edits to animated properties, held in the session layer until the frame changes.
    private var held = Set<KeyTarget>()
    private var frame = Double.nan
    private var lastReload = Date.distantPast
    private var sunPlan: Task<Void, Never>?
    #if os(macOS)
      private var monitor: Any?
    #endif

    init(layout: Layout)
    {
      self.layout = layout
      #if os(macOS)
        install()
      #endif
    }

    var time: Double
    {
      layout?.hydra.currentTimeCode ?? 0
    }

    // MARK: keys

    func insert(_ target: KeyTarget)
    {
      held.remove(target)

      // The world's values only reach the stage with their first key.
      let seed = layout?.world.seed(target) ?? layout?.cloth.seed(target)
      edit("Inserted Keyframe")
      { stage, time in
        seed?(stage)
        Nodes.seed(stage, target)
        Modifiers.seed(stage, target)
        return target.isTransform ? SceneEdit.keyTransform(stage, target.path, time)
          : SceneEdit.insertKey(stage,
                                target.path,
                                target.name,
                                time)
      }
    }

    func delete(_ target: KeyTarget)
    {
      held.remove(target)
      edit("Deleted Keyframe")
      { stage, time in
        target.isTransform ? SceneEdit.deleteTransformKey(stage, target.path, time)
          : SceneEdit.deleteKey(stage,
                                target.path,
                                target.name,
                                time)
      }
    }

    func clear(_ target: KeyTarget)
    {
      held.remove(target)
      edit("Cleared Keyframes")
      { stage, time in
        target.isTransform ? SceneEdit.clearTransformKeys(stage, target.path, time)
          : SceneEdit.clearKeys(stage,
                                target.path,
                                target.name,
                                time)
      }
    }

    /// Inserts a key on the current frame, or deletes the one already there.
    func toggle(_ target: KeyTarget,
                keyed: Bool)
    {
      keyed ? delete(target) : insert(target)
    }

    /// Keys the transforms of `paths`, which the I key does in the viewport.
    func insertTransforms(_ paths: [String])
    {
      guard !paths.isEmpty else { return }

      for path in paths
      {
        held.remove(KeyTarget(path: path, name: KeyTarget.transform))
      }
      edit("Inserted Keyframe")
      { stage, time in
        paths.reduce(false) { SceneEdit.keyTransform(stage, $1, time) || $0 }
      }
    }

    /// Deletes the transform keys of `paths` on the current frame, which alt I does in the viewport.
    func deleteTransforms(_ paths: [String])
    {
      guard !paths.isEmpty else { return }
      edit("Deleted Keyframe")
      { stage, time in
        paths.reduce(false) { SceneEdit.deleteTransformKey(stage, $1, time) || $0 }
      }
    }

    /// Runs an undoable key edit on the frame queue, then refreshes everything that shows keys.
    func edit(_ status: String,
              _ work: @escaping @Sendable (UsdStage, Double) -> Bool)
    {
      guard let layout else { return }

      layout.checkpoint(status)
      let time = time
      layout.onStage
      { [weak self] stage in
        let done = work(stage, time)

        DispatchQueue.main.async
        { [weak self] in
          guard let self else { return }
          self.layout?.status = done ? status : "Nothing to key"
          self.changed(reload: true)
        }
      }
    }

    func changed(reload: Bool)
    {
      revision += 1

      // A curve shaped in the spline editor moves the posed character at once.
      if let posing = layout?.posing, posing.isActive, !posing.dragging { posing.refresh() }

      followKeys()
      if reload
      {
        layout?.inspector.reload()
        planSunBakes()
      }

      layout?.refresh()
    }

    /// Shapes the meshes again whose modifiers or nodes have keys, and shows the open graph's new values.
    private func followKeys()
    {
      let time = time
      layout?.onStage { stage in Modifiers.followKeys(stage, time) }
      _ = layout?.nodes.followEdits()
      layout?.cloth.followFrame()
    }

    /// Bakes the light probes ahead of time for the sky's keys, once they have been left alone for a moment.
    private func planSunBakes()
    {
      sunPlan?.cancel()
      sunPlan = Task
      { [weak self] in
        try? await Task.sleep(for: .milliseconds(500))
        guard !Task.isCancelled,
              let self,
              let layout = self.layout,
              let playback = self.timeline?.playback,
              layout.world.keyState(.sunHeight) != .none
              || layout.world.keyState(.sunAzimuth) != .none else { return }

        layout.onStage { playback.planSunBakes($0) }
      }
    }

    // MARK: edits

    /// Handles an inspector edit to an animated property, or to any property under auto keying. Returns false when the
    /// inspector writes it itself.
    func write(_ path: String,
               _ name: Tf.Token,
               _ numbers: [Double],
               type: Sdf.ValueTypeNameType,
               animated: Bool) -> Bool
    {
      guard animated || autoKey, let layout else { return false }

      let auto = autoKey
      let time = time
      if !auto { held.insert(KeyTarget(path: path, name: name.string)) }

      layout.onStage
      { [weak self] stage in
        if animated
        {
          SceneEdit.setSessionValue(stage,
                                    path,
                                    name,
                                    numbers)
        }
        else
        {
          SceneEdit.setValue(stage,
                             path,
                             name,
                             numbers,
                             type: Sdf.getValueType(for: type))
        }
        if auto
        {
          SceneEdit.insertKey(stage,
                              path,
                              name.string,
                              time)
        }

        DispatchQueue.main.async { [weak self] in self?.changed(reload: auto) }
      }

      return true
    }

    /// Handles the same kind of edit for an edit that writes its own value, with `assign` running in whichever layer
    /// the edit belongs in.
    func write(_ target: KeyTarget,
               animated: Bool,
               _ assign: @escaping @Sendable (UsdStage) -> Bool) -> Bool
    {
      guard animated || autoKey, let layout else { return false }

      let auto = autoKey
      let time = time
      if !auto { held.insert(target) }

      layout.onStage
      { [weak self] stage in
        if animated { Authoring.inSession(stage) { _ = assign(stage) } }
        else { _ = Authoring.edit(stage, target.path) { _, stage in assign(stage) } }
        if auto
        {
          SceneEdit.insertKey(stage,
                              target.path,
                              target.name,
                              time)
        }

        DispatchQueue.main.async { [weak self] in self?.changed(reload: auto) }
      }

      return true
    }

    /// Drops unkeyed edits when the frame changes and reloads the inspector, rereading only its animated values while
    /// playing.
    func frameChanged(playing: Bool)
    {
      let now = time
      guard now != frame
      else
      {
        // Onion skins come back once playback stops.
        if !playing, let posing = layout?.posing, posing.isActive { posing.refresh() }
        return
      }
      frame = now

      // A posed character solves its avars at every frame the timeline lands on, and a picked clip poses its character
      // at every frame.
      if let posing = layout?.posing, posing.isActive { posing.refresh() }
      if playing { layout?.clipPreview.adopt() }
      layout?.clipPreview.show()

      let releases = !held.isEmpty
      let attributes = held.filter { !$0.isTransform }
      held.removeAll()

      // While playing, only the animated values are reread, so that the keyed fields show live.
      if playing, !releases
      {
        layout?.inspector.reloadAnimated()
        layout?.nodes.followFrame()
        layout?.cloth.followFrame()
        return
      }

      lastReload = Date()
      layout?.onStage
      { [weak self] stage in
        for target in attributes
        {
          SceneEdit.clearSessionValue(stage, target.path, target.name)
        }
        if !attributes.isEmpty { Modifiers.followKeys(stage, now) }
        let moved = SceneEdit.releaseTransforms(stage)

        // A step that let go of nothing changes only animated values, and a full reload would lay out every panel again
        // on each frame the arrow keys walk through.
        DispatchQueue.main.async
        { [weak self] in
          if releases || !moved.isEmpty
          {
            self?.layout?.inspector.reload()
          }
          else
          {
            self?.layout?.inspector.reloadAnimated()
          }
          self?.layout?.nodes.followFrame()
          self?.layout?.cloth.followFrame()
          if !moved.isEmpty { self?.layout?.refresh() }
        }
      }
    }

    /// The prims the dope sheet shows: the selection, and the world once it is keyed.
    var paths: [String]
    {
      guard let layout else { return [] }

      let world = layout.world
      let nodes = Set(layout.nodes.graph?.keyed.map(\.path) ?? [])
      let others = nodes.union(world.keyStates.isEmpty ? [] : [world.path])
      return layout.selection + others.subtracting(layout.selection).sorted()
    }

    /// Moves to the next or previous keyed frame of the selection and the world.
    func jumpToKey(forward: Bool)
    {
      guard let layout else { return }

      let paths = paths
      let now = time
      layout.onStage
      { [weak self] stage in
        let times = Set(SceneEdit.channels(stage, paths).flatMap(\.times)).sorted()
        let next = forward ? times.first { $0 > now + 1e-6 } : times.last { $0 < now - 1e-6 }

        DispatchQueue.main.async
        { [weak self] in
          guard let next
          else
          {
            self?.layout?.status = "No more keyframes"
            return
          }

          self?.timeline?.seek(to: Int(next.rounded()))
        }
      }
    }

    #if os(macOS)

      // MARK: hotkeys

      private func install()
      {
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .rightMouseDown])
        { [weak self] event in
          let consumed = MainActor.assumeIsolated { self?.handle(event) ?? false }
          return consumed ? nil : event
        }
      }

      private func handle(_ event: NSEvent) -> Bool
      {
        // A running game takes the arrows, I and the right click for itself.
        guard !Kraken.GameSession.takesInput, !(event.window?.firstResponder is NSText) else { return false }

        // Left and right step one frame, and up and down jump between keys.
        if event.type == .keyDown,
           event.modifierFlags.intersection([.shift, .option, .command, .control]).isEmpty,
           (123 ... 126).contains(event.keyCode)
        {
          switch event.keyCode
          {
            case 123,
                 124: timeline?.step(by: event.keyCode == 124 ? 1 : -1)
            default: jumpToKey(forward: event.keyCode == 126)
          }
          return true
        }

        // Every property control tells the menu what it edits while the pointer is over it.
        if event.type == .rightMouseDown, let focus = PropertyDocs.hovered
        {
          PropertyTooltip.shared.cancel()
          menu(for: focus, event)
          return true
        }

        guard let target = Self.hovered else { return false }
        switch event.type
        {
          case .keyDown:
            guard event.keyCode == 34 else { return false }
            let flags = event.modifierFlags.intersection([.option, .shift, .command, .control])
            if flags.isEmpty { insert(target) }
            else if flags == .option { delete(target) }
            else if flags == [.option, .shift] { clear(target) }
            else { return false }
            return true
          case .rightMouseDown:
            menu(for: target, event)
            return true
          default:
            return false
        }
      }

      private func menu(for target: KeyTarget,
                        _ event: NSEvent)
      {
        menu(for: PropertyFocus(owner: ObjectIdentifier(self),
                                key: target,
                                help: nil,
                                copy: { "" },
                                paste: { _ in false }),
             event)
      }

      /// The right-click menu of a property. It keys the property when it's on the stage, sets it back to its default,
      /// copies and pastes its value, and copies the paths a script or the stage finds it by.
      private func menu(for focus: PropertyFocus,
                        _ event: NSEvent)
      {
        let menu = NSMenu()
        menu.autoenablesItems = false

        /// Kraken's popup draws a disabled row as a heading, so a step that can't run here is left out.
        func item(_ title: String,
                  _ key: String = "",
                  _ modifiers: NSEvent.ModifierFlags = [],
                  enabled: Bool = true,
                  _ run: @escaping @MainActor () -> Void)
        {
          guard enabled else { return }
          menu.addItem(MenuAction(title, key, modifiers) { MainActor.assumeIsolated { run() } })
        }

        let heading = NSMenuItem(title: focus.title,
                                 action: nil,
                                 keyEquivalent: "")
        heading.isEnabled = false
        menu.addItem(heading)
        menu.addItem(.separator())

        if let target = focus.key
        {
          item("Insert Keyframe", "i") { [weak self] in self?.insert(target) }
          item("Delete Keyframe", "i", .option) { [weak self] in self?.delete(target) }
          item("Clear Keyframes", "i", [.option, .shift]) { [weak self] in self?.clear(target) }
          menu.addItem(.separator())
        }

        if let reset = focus.reset
        {
          // A setting that keeps its own default, like a render setting, resets through its control.
          item("Reset to Default Value") { reset() }
        }

        if let target = focus.key, target.isTransform
        {
          item("Reset Location") { [weak self] in self?.resetTransform(target.path, .location) }
          item("Reset Rotation") { [weak self] in self?.resetTransform(target.path, .rotation) }
          item("Reset Scale") { [weak self] in self?.resetTransform(target.path, .scale) }
        }
        else if let target = focus.key, focus.reset == nil
        {
          item("Reset to Default Value") { [weak self] in self?.reset(target) }
        }

        menu.addItem(.separator())
        let pasted = NSPasteboard.general.string(forType: .string) ?? ""
        item("Copy Value") { Self.copy(focus.copy()) }
        item("Paste Value", enabled: !pasted.isEmpty)
        { [weak self] in
          if !focus.paste(pasted) { self?.layout?.status = "The clipboard doesn't hold a value for \(focus.title)" }
        }

        let help = focus.help ?? focus.key.map(PropertyDocs.help(for:))
        if let help, !help.dataPath.isEmpty || !help.swift.isEmpty
        {
          menu.addItem(.separator())
          item("Copy Data Path", enabled: !help.dataPath.isEmpty) { Self.copy(help.dataPath) }
          item("Copy Swift Path", enabled: !help.swift.isEmpty) { Self.copy(help.swift) }
        }

        guard let view = event.window?.contentView else { return }
        MenuPanel.show(menu,
                       at: view.convert(event.locationInWindow, from: nil),
                       in: view)
      }

      private static func copy(_ text: String)
      {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
      }
    #endif

    // MARK: defaults

    /// Sets a stage attribute back to its default value as one undo step. A schema's fallback is the default, and an
    /// attribute no schema defines goes back to the value the layers under the department hold.
    func reset(_ target: KeyTarget,
               finished: (@MainActor @Sendable (Bool) -> Void)? = nil)
    {
      guard let layout
      else
      {
        finished?(false)
        return
      }

      let name = PropertyDocs.help(for: target).name
      // no schema holds the world's values, so their defaults come from the render settings
      if layout.world.reset(target)
      {
        layout.status = "Reset \(name) to its default"
        finished?(true)
        return
      }

      layout.checkpoint("Reset \(name)")
      let time = time
      layout.onStage
      { [weak self] stage in
        let done = SceneEdit.resetToDefault(stage,
                                            target.path,
                                            target.name,
                                            time)

        DispatchQueue.main.async
        { [weak self] in
          guard let self else { return }
          self.layout?.status = done ? "Reset \(name) to its default" : "\(name) has no default value to go back to"
          self.changed(reload: true)
          finished?(done)
        }
      }
    }

    /// Clears the location, rotation or scale of the prim at `path`, the way the clear hotkeys do for a selection.
    private func resetTransform(_ path: String,
                                _ part: Layout.Clear)
    {
      guard let layout else { return }

      if layout.selection.last != path { layout.select([path]) }
      layout.clear(part)
    }
  }

  /// The key decorator shape: a diamond, or a dot for properties that aren't animated.
  struct KeyDiamond: Shape
  {
    var dot = false

    nonisolated func path(in bounds: Path.Rect) -> Path
    {
      let c = bounds.center
      let r = (dot ? 0.18 : 0.42) * min(bounds.width, bounds.height)
      return Path()
        .move(to: SIMD2(c.x, c.y - r))
        .addLine(to: SIMD2(c.x + r, c.y))
        .addLine(to: SIMD2(c.x, c.y + r))
        .addLine(to: SIMD2(c.x - r, c.y))
        .addLine(to: SIMD2(c.x, c.y - r))
    }
  }

  /// A property row with a key decorator, which is yellow on a key, green between keys, and a dot when not animated.
  /// Clicking it toggles the key.
  @MainActor
  struct KeyedRow<Control: View>: View
  {
    let label: String
    let target: KeyTarget?
    @State private var inspector: Inspector
    let control: Control

    init(_ label: String,
         _ target: KeyTarget?,
         inspector: Inspector,
         @ViewBuilder control: () -> Control)
    {
      self.label = label
      self.target = target
      _inspector = State(wrappedValue: inspector)
      self.control = control()
    }

    var body: some View
    {
      let state = target.map { inspector.keyState($0) } ?? .none

      Properties.row(label,
                     decorated: target.map
                     { target in
                       KeyDecorator(state: state)
                       {
                         inspector.keyframes?.toggle(target,
                                                     keyed: state == .keyed)
                       }
                     })
      {
        control
      }
    }
  }

  /// The key decorator beside a property. Clicking it toggles the key.
  @MainActor
  struct KeyDecorator: View
  {
    static var keyed: Color
    {
      Color(srgbRed: 0.87, green: 0.76, blue: 0.24)
    }

    static var animated: Color
    {
      Color(srgbRed: 0.42, green: 0.74, blue: 0.40)
    }

    let state: KeyState
    let toggle: @MainActor () -> Void

    var body: some View
    {
      Group
      {
        switch state
        {
          case .keyed: KeyDiamond().fill(Self.keyed)
          case .animated: KeyDiamond().fill(Self.animated)
          case .none: KeyDiamond(dot: true).fill(Properties.label)
        }
      }
      .frame(width: 14, height: 14)
      .onTapGesture { toggle() }
    }
  }
}
