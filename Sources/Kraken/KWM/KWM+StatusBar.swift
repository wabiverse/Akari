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
import Metal
import SwiftCrossUI
#if os(macOS)
  import AppKit
  import AppKitBackend
  import MetalKit
#endif

extension Kraken
{
  /// The strip along the window's bottom, with hotkeys on the left and memory and version on the right.
  struct StatusBar
  {
    var layout: Layout?
  }

  #if os(macOS)
    final class StatusView: NSView
    {
      enum Glyph
      {
        case click
        case drag
        case scroll
        case key(String)
      }

      typealias Hint = (glyphs: [Glyph], label: String)

      static let height: CGFloat = 22
      private static let background = NSColor(white: 0.094, alpha: 1)
      private static let ink = NSColor(white: 0.52, alpha: 1)
      private static let text: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 10),
        .foregroundColor: ink,
      ]
      private static let keyText: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 8, weight: .medium),
        .foregroundColor: ink,
      ]
      private static let digits: [NSAttributedString.Key: Any] = [
        .font: NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .regular),
        .foregroundColor: ink,
      ]
      private static let accent = NSColor(srgbRed: 0.278, green: 0.447, blue: 0.702, alpha: 1)
      private static let track = NSColor(white: 1, alpha: 0.12)

      private let device = MTLCreateSystemDefaultDevice()
      weak var layout: Layout?
      private var timer: Timer?
      private var hints: [Hint] = []
      private var memory = ""
      private var bake: Akari.RenderEngine.ProbeBake?
      private var tick = 0

      /// The newest report from the message bus. Errors stay up longer than other reports.
      private var report: MessageBus.Report?
      private var reportRect = NSRect.zero
      /// How far the hints are scrolled sideways when they need more room than the bar leaves them.
      private var scroll: CGFloat = 0
      private var subscription: MessageBus.Subscription?

      override init(frame: NSRect)
      {
        super.init(frame: frame)
        refresh()
        let timer = Timer(timeInterval: 0.1,
                          target: self,
                          selector: #selector(refresh),
                          userInfo: nil,
                          repeats: true)
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer

        subscription = MessageBus.shared.subscribe
        { [weak self] report in
          self?.report = report
          self?.needsDisplay = true
        }
      }

      /// How long the newest report stays in the status bar.
      private var reportShown: Bool
      {
        guard let report else { return false }

        return Date().timeIntervalSince(report.time) < (report.level == .error ? 12 : 5)
      }

      /// A click on the report opens the info log, the way a click on a report does in other apps.
      override func mouseDown(with event: NSEvent)
      {
        let point = convert(event.locationInWindow, from: nil)
        guard reportShown, reportRect.contains(point) else { return super.mouseDown(with: event) }

        InfoLog.show()
      }

      @available(*, unavailable)
      required init?(coder _: NSCoder)
      {
        fatalError("init(coder:) is not supported")
      }

      override var isFlipped: Bool
      {
        true
      }

      func stop()
      {
        timer?.invalidate()
        timer = nil
      }

      private static func gibibytes(_ bytes: UInt64) -> String
      {
        String(format: "%.1f GiB", Double(bytes) / Double(1 << 30))
      }

      private static var footprint: UInt64
      {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info)
        {
          $0.withMemoryRebound(to: integer_t.self,
                               capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }

        return result == KERN_SUCCESS ? info.phys_footprint : 0
      }

      private weak var viewport: NSView?
      private weak var ruler: NSView?
      private weak var dopeSheet: NSView?
      private weak var splineEditor: NSView?
      private weak var sequenceTracks: NSView?
      private weak var nodeCanvas: NSView?
      private weak var layoutView: Kraken.LayoutView?

      private static func find(_ view: NSView,
                               _ match: (NSView) -> Bool) -> NSView?
      {
        if match(view) { return view }
        for child in view.subviews
        {
          if let found = find(child, match) { return found }
        }

        return nil
      }

      private static func contains(_ view: NSView?,
                                   _ screen: NSPoint) -> Bool
      {
        guard let view, let window = view.window, !view.isHiddenOrHasHiddenAncestor else { return false }
        return view.bounds.contains(view.convert(window.convertPoint(fromScreen: screen), from: nil))
      }

      /// The running game's controls as the script names them, then the keys the editor keeps for every game.
      private static func gameHints(_ game: GameSession) -> [Hint]
      {
        let controls: [Hint] = game.hud.controls.map
        { control in
          let glyphs: [Glyph] = control.keys.map
          { key in
            switch key
            {
              case "LMB":
                .click
              case "Mouse":
                .drag
              case "Wheel":
                .scroll
              default:
                .key(key)
            }
          }
          return (glyphs, control.action)
        }

        // With a controller connected its sticks do the walking and the looking, even in a game that names no controls.
        let sticks: [Hint] = game.pad == nil || !controls.isEmpty ? [] : [
          ([.key("PadLS")], "Move"),
          ([.key("PadRS")], "Look"),
        ]
        let look: [Hint] = game.holdsMouse ? [([.key("Esc")], "Free Mouse")] :
          (game.pad == nil ? [([.click], "Look Around")] : []) + [([.key("Esc")], "Stop")]
        return sticks + controls + look + [
          ([
            .key("⌃"),
            .key("⌘"),
            .key("F"),
          ], game.fullscreen ? "Window" : "Fullscreen"),
          ([
            .key("⌃"),
            .key("⌘"),
            .key("M"),
          ], "Mute"),
          ([
            .key("⌘"),
            .key("."),
          ], "Stop"),
        ]
      }

      /// Whether `view` has the keyboard focus.
      private func types(into view: NSView) -> Bool
      {
        (window?.firstResponder as? NSView)?.isDescendant(of: view) == true
      }

      /// Whether the pointer is over any area of the workspace.
      private func overArea(_ content: NSView,
                            _ mouse: NSPoint) -> Bool
      {
        guard let window = content.window else { return false }

        let point = window.convertPoint(fromScreen: mouse)
        return Kraken.AreaSlot.allCases.contains
        { slot in
          slot.names.contains { Kraken.AreaChromeView.frame(named: $0)?.frame.contains(point) == true }
        }
      }

      /// Console or script editor keys, when the pointer is over it or it has focus outside the areas.
      private func editorHints(in content: NSView,
                               at mouse: NSPoint) -> [Hint]?
      {
        let consoles = Kraken.SwiftConsoleSurface.open.allObjects
        let focused = !overArea(content, mouse)
        let console = consoles.first { Self.contains($0, mouse) } ?? consoles.first { focused && types(into: $0) }
        if let console
        {
          if console.running
          {
            return [
              ([.key("Esc")], "Stop"),
              ([
                .key("⌃"),
                .key("C"),
              ], "Stop"),
            ]
          }
          return [
            ([.key("⏎")], "Run"),
            ([
              .key("⇧"),
              .key("⏎"),
            ], "New Line"),
            ([.key("⇥")], "Complete"),
            ([
              .key("↑"),
              .key("↓"),
            ], "History"),
            ([
              .key("⌘"),
              .key("K"),
            ], "Clear"),
          ]
        }

        let editors = Kraken.ScriptEditorSurface.open.allObjects
        let scriptEditor = editors.first { Self.contains($0, mouse) } ?? editors.first { focused && types(into: $0) }
        if let scriptEditor
        {
          if scriptEditor.running
          {
            return [([
              .key("⌘"),
              .key("."),
            ], "Stop Game")]
          }
          guard scriptEditor.isFile
          else
          {
            return [
              ([
                .key("⌘"),
                .key("⏎"),
              ], "Run"),
              ([.key("⇥")], "Complete"),
              ([
                .key("⌘"),
                .key("/"),
              ], "Comment"),
            ]
          }
          return [
            ([
              .key("⌘"),
              .key("R"),
            ], "Run"),
            ([
              .key("⌘"),
              .key("S"),
            ], "Save"),
            ([.key("⇥")], "Complete"),
            ([
              .key("⌘"),
              .key("F"),
            ], "Find"),
            ([
              .key("⌥"),
              .key("⌘"),
              .key("F"),
            ], "Replace"),
            ([
              .key("⌥"),
              .click,
            ], "Add Cursor"),
            ([
              .key("⌥"),
              .key("⌘"),
              .key("E"),
            ], "Add Next Match"),
            ([
              .key("⌘"),
              .key("/"),
            ], "Comment"),
          ]
        }
        return nil
      }

      /// What the pointer is over decides the hints, and the viewport's hints change while a modifier is held.
      private func currentHints() -> [Hint]
      {
        guard let content = window?.contentView else { return [] }
        if viewport == nil { viewport = Self.find(content) { $0 is MTKView } }
        if ruler == nil { ruler = Self.find(content) { $0 is Kraken.RulerView } }
        let mouse = Kraken.Pointer.location

        // While a game plays, the bar shows the game's own controls, since every key belongs to it.
        if let layout, layout.playsGame { return Self.gameHints(layout.game) }

        if let hints = Kraken.AreaCorners.hints { return hints }

        if Kraken.AreaEdgeView.dragging
        {
          return [
            ([.click], "Confirm"),
            ([.key("Esc")], "Cancel"),
            ([.key("⌃")], "Snap"),
          ]
        }

        if let job = Kraken.ScriptServer.renderJob, job.showsResult
        {
          return [([.key("Esc")], job.isRendering ? "Cancel Render" : "Close Render")]
        }

        if layoutView == nil { layoutView = Self.find(content) { $0 is Kraken.LayoutView } as? Kraken.LayoutView }
        if layoutView?.leanFrom != nil
        {
          return [
            ([.drag], "Lean Between"),
            ([.click], "Key"),
            ([.key("⏎")], "Key"),
            ([.key("Esc")], "Cancel"),
          ]
        }
        if (dopeSheet as? Kraken.DopeSheetView)?.transforming == true
          || (sequenceTracks as? Kraken.SequenceTracksView)?.transforming == true
        {
          return [
            ([.click], "Confirm"),
            ([.key("⏎")], "Confirm"),
            ([.key("Esc")], "Cancel"),
            ([.key("RMB")], "Cancel"),
          ]
        }
        if let modal = layoutView?.modal, modal.kind == .bevel
        {
          return [
            ([.drag], modal.profiling ? "Profile" : "Width"),
            ([.scroll], "Segments"),
            ([
              .key("+"),
              .key("-"),
            ], "Segments"),
            ([.key("⇧")], "Precision"),
            ([.key("P")], modal.profiling ? "Width" : "Profile"),
            ([.key("V")], modal.bevel.vertices ? "Edges" : "Vertices"),
            ([.key("C")], modal.bevel.clamp ? "Unclamp Overlap" : "Clamp Overlap"),
            ([.click], "Confirm"),
            ([.key("Esc")], "Cancel"),
          ]
        }

        if let keys = editorHints(in: content, at: mouse) { return keys }

        if let layout, layout.posing.libraryHovered, layout.tab == .animation
        {
          return [
            ([.click], "Select Pose"),
            ([
              .click,
              .click,
            ], "Key Pose"),
            ([.key("X")], "Delete Pose"),
          ]
        }

        if Self.contains(ruler, mouse)
        {
          return [
            ([.click], "Set Frame"),
            ([.drag], "Scrub"),
          ]
        }
        if Kraken.Keyframes.hovered != nil
        {
          return [
            ([.key("I")], "Insert Keyframe"),
            ([
              .key("⌥"),
              .key("I"),
            ], "Delete Keyframe"),
            ([
              .key("⇧"),
              .key("⌥"),
              .key("I"),
            ], "Clear Keyframes"),
            ([.key("RMB")], "Keyframe Menu"),
          ]
        }
        if sequenceTracks == nil { sequenceTracks = Self.find(content) { $0 is Kraken.SequenceTracksView } }
        if Self.contains(sequenceTracks, mouse)
        {
          return [
            ([.drag], "Move or Stretch"),
            ([
              .key("⌥"),
              .drag,
            ], "Copy or Trim"),
            ([
              .key("⇧"),
              .key("A"),
            ], "Add Strip"),
            ([.key("K")], "Split"),
            ([.key("R")], "Reverse"),
            ([.key("X")], "Delete"),
            ([.scroll], "Zoom"),
          ]
        }
        if dopeSheet == nil { dopeSheet = Self.find(content) { $0 is Kraken.DopeSheetView } }
        if Self.contains(dopeSheet, mouse)
        {
          return [
            ([.click], "Select"),
            ([.drag], "Box Select"),
            ([
              .key("⌥"),
              .drag,
            ], "Copy Keys"),
            ([.key("G")], "Move"),
            ([.key("S")], "Scale"),
            ([
              .key("⇧"),
              .key("D"),
            ], "Duplicate"),
            ([.key("X")], "Delete"),
            ([.key("I")], "Insert Keyframe"),
            ([.key("A")], "Select All"),
            ([
              .key("⌥"),
              .key("A"),
            ], "Deselect All"),
            ([
              .key("⌃"),
              .key("C"),
            ], "Copy"),
            ([
              .key("⌃"),
              .key("V"),
            ], "Paste"),
            ([
              .key("↑"),
              .key("↓"),
            ], "Jump to Keyframe"),
            ([.key("Home")], "Frame All"),
            ([.scroll], "Zoom"),
            ([
              .key("⇧"),
              .scroll,
            ], "Scroll Channels"),
          ]
        }
        if nodeCanvas == nil { nodeCanvas = Self.find(content) { $0 is Kraken.NodeCanvas } }
        if Self.contains(nodeCanvas, mouse)
        {
          return [
            ([
              .key("⇧"),
              .key("A"),
            ], "Add Node"),
            ([.drag], "Move, Wire or Box Select"),
            ([
              .key("⌃"),
              .drag,
            ], "Cut Wires"),
            ([
              .key("⇧"),
              .key("D"),
            ], "Duplicate"),
            ([.key("X")], "Delete"),
            ([.key("M")], "Mute"),
            ([
              .key("⌘"),
              .key("G"),
            ], "Make Into One Node"),
            ([.key("⇥")], "Go Inside or Back Out"),
            ([.key("F")], "Frame"),
            ([.scroll], "Zoom"),
          ]
        }
        if splineEditor == nil { splineEditor = Self.find(content) { $0 is Kraken.SplineEditorView } }
        if Self.contains(splineEditor, mouse)
        {
          return [
            ([.click], "Pick Knot"),
            ([.drag], "Move Knots"),
            ([
              .key("⇧"),
              .drag,
            ], "Move Along Axis"),
            ([
              .key("⌘"),
              .drag,
            ], "Break Tangent"),
            ([
              .key("⌥"),
              .drag,
            ], "Pan"),
            ([.key("I")], "Insert Knot"),
            ([.key("X")], "Delete"),
            ([
              .key("1"),
              .key("2"),
              .key("3"),
            ], "Held, Linear, Curve"),
            ([.key("E")], "Ease Tangents"),
            ([
              .key("⇧"),
              .key("E"),
            ], "Flat Tangents"),
            ([.key("C")], "Make Splines"),
            ([.key("A")], "Select All"),
            ([.key("F")], "Frame"),
            ([.scroll], "Zoom"),
          ]
        }
        if Self.contains(viewport, mouse)
        {
          let flags = NSEvent.modifierFlags
          if flags.contains(.shift)
          {
            return [
              ([.click], "Extend"),
              ([.scroll], "Pan View"),
              ([.key("A")], "Add"),
            ]
          }
          if flags.contains(.control) { return [([.scroll], "Zoom View")] }
          if flags.contains(.option) { return [([.drag], "Rotate View")] }
          let navigation: [Hint] = [
            ([.click], "Select"),
            ([.drag], "Box Select"),
            ([.scroll], "Rotate View"),
          ]
          guard let layout else { return navigation }
          if layout.tab == .sculpting { return sculptHints(layout.sculpt) }
          if layout.posing.pickingChain
          {
            return [([.click], "Pick Mesh To Swing")]
          }
          if layout.cloth.picking
          {
            return [([.click], "Pick Collider")]
          }
          if layout.painting.holdsBrush
          {
            return [
              ([.drag], layout.painting.tool.rawValue),
              ([
                .key("⇧"),
                .drag,
              ], "Other Color"),
              ([.key("X")], "Swap Colors"),
              ([
                .key("["),
                .key("]"),
              ], "Brush Size"),
              ([.scroll], "Rotate View"),
            ]
          }
          if layout.groom.holdsBrush
          {
            let tool = layout.groom.tool
            let opposite: [Hint] = tool.hasOpposite ? [
              ([
                .key("⇧"),
                .drag,
              ], "The Opposite"),
            ] : []
            return [([.drag], "\(tool.rawValue) Hair")] + opposite + [
              ([
                .key("["),
                .key("]"),
              ], "Brush Size"),
              ([.key("esc")], "Done"),
            ]
          }
          if layout.cloth.running
          {
            return [
              ([.drag], "Pull Cloth"),
              ([
                .key("⇧"),
                .click,
              ], "Pin Cloth"),
            ]
          }
          if layout.posing.isActive, layout.posing.rigging.work == .bones
          {
            if layout.posing.rigging.boneDrag?.floating == true
            {
              return [
                ([.click], "Place Bone"),
                ([.key("⎋")], "Cancel"),
              ]
            }
            return [
              ([.click], "Pick Joint"),
              ([.drag], "Move Joint"),
              ([.key("E")], "Add Bone"),
              ([.key("G")], "Move"),
              ([.key("X")], "Delete"),
              ([.key("⇥")], layout.posing.rigging.cameFromPose ? "Pose Mode" : "Object Mode"),
            ]
          }
          if layout.posing.isActive, layout.posing.rigging.work == .weights
          {
            return [
              ([.drag], "Paint"),
              ([
                .key("⇧"),
                .drag,
              ], "Smooth"),
              ([
                .key("⌃"),
                .drag,
              ], layout.posing.rigging.brush == .subtract ? "Add" : "Subtract"),
              ([.click], "Pick Bone"),
              ([
                .key("["),
                .key("]"),
              ], "Size"),
              ([.key("⎋")], "Done"),
            ]
          }
          if layout.posing.isActive
          {
            return [
              ([.click], "Pick Bone"),
              ([.drag], "Pose"),
              ([.key("K")], layout.posing.bone == nil ? "Key Pose" : "Key Picked"),
            ] + (layout.posing.wholeBody
              && layout.posing.body != nil
              && layout.posing.bone != nil ? [([.key("P")], "Pin")] : []) + [
              ([
                .key("⇧"),
                .key("E"),
              ], "Between"),
              ([.key("A")], "Pick All"),
              ([
                .key("⌥"),
                .key("A"),
              ], "Let Go"),
              ([.key("⇥")], "Edit Bones"),
              ([
                .key("⌃"),
                .key("⇥"),
              ], "Object Mode"),
            ]
          }
          if layout.tab == .animation, layout.worksOnBones
          {
            return navigation + [
              ([.key("A")], "Select All"),
              ([.key("⇥")], "Edit Bones"),
              ([
                .key("⌃"),
                .key("⇥"),
              ], "Pose Mode"),
            ]
          }
          if layout.mode == .edit
          {
            let any = !(layout.mesh?.verts.isEmpty ?? true)
            let loop: [Hint] = [([
              .key("⌥"),
              .click,
            ], "Select Loop")]
            guard any
            else
            {
              return navigation + loop + [
                ([.key("A")], "Select All"),
                ([.key("⇥")], "Object Mode"),
              ]
            }
            return navigation + loop + [
              ([.key("G")], "Move"),
              ([.key("E")], "Extrude"),
              ([.key("I")], "Inset"),
              ([
                .key("⌃"),
                .key("B"),
              ], "Bevel"),
              ([
                .key("⌃"),
                .key("R"),
              ], "Loop Cut"),
              ([.key("X")], "Delete"),
              ([
                .key("⌥"),
                .key("A"),
              ], "Deselect All"),
              ([.key("⇥")], "Object Mode"),
            ]
          }

          guard !layout.selection.isEmpty
          else
          {
            return navigation + [
              ([
                .key("⇧"),
                .key("A"),
              ], "Add"),
              ([.key("A")], "Select All"),
            ]
          }

          return navigation + [
            ([.key("G")], "Move"),
            ([.key("R")], "Rotate"),
            ([.key("S")], "Scale"),
            ([.key("I")], "Insert Keyframe"),
            ([.key("X")], "Delete"),
            ([
              .key("⇧"),
              .key("D"),
            ], "Duplicate"),
            ([
              .key("⌥"),
              .key("A"),
            ], "Deselect All"),
            ([.key("⇥")], "Edit Mode"),
          ]
        }

        return [
          ([.key("F12")], "Render Image"),
          ([.key("⌃F12")], "Render Animation"),
          ([.key("F11")], "View Render"),
        ]
      }

      @objc private func refresh()
      {
        var changed = false
        let next = currentHints()
        if next.map(\.label) != hints.map(\.label) || next.count != hints.count
        {
          hints = next
          changed = true
        }

        if tick % 10 == 0
        {
          let text = "Memory: \(Self.gibibytes(Self.footprint)) | VRAM: \(Self.gibibytes(UInt64(device?.currentAllocatedSize ?? 0))) | Akari \(Akari.version)"
          if text != memory
          {
            memory = text
            changed = true
          }
        }

        let baking = layout?.probeBake
        if baking != bake
        {
          bake = baking
          changed = true
        }

        // The report fades out of the bar on a timer, so the bar redraws once more when the timer expires.
        if report != nil, !reportShown, reportRect != .zero { changed = true }

        tick += 1
        if changed { needsDisplay = true }
      }

      private func drawMouse(at x: CGFloat,
                             _ glyph: Glyph) -> CGFloat
      {
        let body = NSRect(x: x,
                          y: 5,
                          width: 8,
                          height: 12)
        let outline = NSBezierPath(roundedRect: body,
                                   xRadius: 4,
                                   yRadius: 4)
        Self.ink.setStroke()
        outline.lineWidth = 1
        outline.stroke()
        switch glyph
        {
          case .click,
               .drag:
            NSGraphicsContext.saveGraphicsState()
            outline.addClip()
            Self.ink.setFill()
            NSRect(x: x,
                   y: 5,
                   width: 4,
                   height: 5).fill()
            NSGraphicsContext.restoreGraphicsState()
          case .scroll:
            Self.ink.setFill()
            NSBezierPath(roundedRect: NSRect(x: x + 3,
                                             y: 7,
                                             width: 2,
                                             height: 4),
                         xRadius: 1,
                         yRadius: 1).fill()
          case .key:
            break
        }

        guard case .drag = glyph else { return x + 10 }
        let arrows = NSBezierPath()
        arrows.move(to: NSPoint(x: x + 10, y: 8))
        arrows.line(to: NSPoint(x: x + 14, y: 8))
        arrows.move(to: NSPoint(x: x + 10, y: 14))
        arrows.line(to: NSPoint(x: x + 14, y: 14))
        arrows.move(to: NSPoint(x: x + 12, y: 6))
        arrows.line(to: NSPoint(x: x + 14, y: 8))
        arrows.line(to: NSPoint(x: x + 12, y: 10))
        arrows.move(to: NSPoint(x: x + 12, y: 12))
        arrows.line(to: NSPoint(x: x + 10, y: 14))
        arrows.line(to: NSPoint(x: x + 12, y: 16))
        arrows.lineWidth = 1
        arrows.stroke()
        return x + 16
      }

      private func drawKey(at x: CGFloat,
                           _ name: String) -> CGFloat
      {
        if let icon = padIcon(name)
        {
          icon.draw(in: NSRect(x: x,
                               y: (Self.height - icon.size.height) / 2,
                               width: icon.size.width,
                               height: icon.size.height),
                    from: .zero,
                    operation: .sourceOver,
                    fraction: 1,
                    respectFlipped: true,
                    hints: nil)
          return x + icon.size.width + 3
        }

        let size = (name as NSString).size(withAttributes: Self.keyText)
        let cap = NSRect(x: x,
                         y: 4,
                         width: max(size.width + 6, 14),
                         height: 14)
        Self.ink.setStroke()
        let path = NSBezierPath(roundedRect: cap.insetBy(dx: 0.5, dy: 0.5),
                                xRadius: 3,
                                yRadius: 3)
        path.lineWidth = 1
        path.stroke()
        (name as NSString).draw(at: NSPoint(x: cap.midX - size.width / 2, y: cap.midY - size.height / 2),
                                withAttributes: Self.keyText)
        return cap.maxX + 2
      }

      /// The icon of a controller's button or stick, or nil for a key.
      private func padIcon(_ name: String) -> NSImage?
      {
        guard name.hasPrefix("Pad"), let family = layout?.game.pad?.family else { return nil }

        return Kraken.PadIcon.image(name,
                                    family,
                                    size: 13,
                                    color: NSColor(white: 0.78, alpha: 1))
      }

      /// How wide a hint draws, with the gap after it.
      private func width(of hint: Hint) -> CGFloat
      {
        var width: CGFloat = 0
        for glyph in hint.glyphs
        {
          switch glyph
          {
            case let .key(name):
              width += padIcon(name).map { $0.size.width + 3 } ?? max((name as NSString).size(withAttributes: Self.keyText).width + 6, 14) + 2
            case .drag:
              width += 16
            default:
              width += 10
          }
        }
        return width + 2 + (hint.label as NSString).size(withAttributes: Self.text).width + 16
      }

      /// The width the hints need side by side, with the gaps `draw` leaves between them.
      /// What the mouse and the keys do over the clay with the tool in hand.
      private func sculptHints(_ sculpt: Kraken.Sculpt) -> [Hint]
      {
        let view: [Hint] = [
          ([.scroll], "Rotate View"),
          ([
            .key("⇧"),
            .scroll,
          ], "Pan View"),
        ]
        guard sculpt.tool == .brush else { return [([.drag], sculpt.tool.rawValue)] + view }

        return [
          ([.drag], sculpt.brush.rawValue),
          ([
            .key("⌃"),
            .drag,
          ], "Invert"),
          ([
            .key("⇧"),
            .drag,
          ], "Smooth"),
          ([
            .key("["),
            .key("]"),
          ], "Brush Size"),
          ([.key("A")], "Add"),
        ] + view
      }

      private var hintsWidth: CGFloat
      {
        8 + hints.reduce(0) { $0 + width(of: $1) }
      }

      /// How far the hints run past the room they have, as of the last draw.
      private var hintsOverflow: CGFloat = 0

      /// The wheel and the trackpad scroll the hints sideways when they run past the readouts on the right.
      override func scrollWheel(with event: NSEvent)
      {
        guard hintsOverflow > 0
        else
        {
          super.scrollWheel(with: event)
          return
        }

        let sideways = abs(event.scrollingDeltaX) >= abs(event.scrollingDeltaY) ? event.scrollingDeltaX : event.scrollingDeltaY
        let step = event.hasPreciseScrollingDeltas ? sideways : sideways * 12
        scroll = min(max(scroll - step, 0), hintsOverflow)
        needsDisplay = true
      }

      /// The least room the hints keep when a report shares the bar with them.
      private static let hintsRoom: CGFloat = 160

      override func draw(_: NSRect)
      {
        Self.background.setFill()
        bounds.fill()

        // The readouts and the newest report stay at the right edge.
        let size = (memory as NSString).size(withAttributes: Self.digits)
        let memoryX = bounds.width - size.width - 10
        (memory as NSString).draw(at: NSPoint(x: memoryX, y: (Self.height - size.height) / 2),
                                  withAttributes: Self.digits)

        var right = memoryX - 18
        if let bake { right = drawBake(bake, endingAt: right) - 18 }

        reportRect = .zero
        if reportShown, let report
        {
          drawReport(report,
                     endingAt: right,
                     after: 8 + Self.hintsRoom)
          if reportRect != .zero { right = reportRect.minX - 4 }
        }

        // The hints fill the room to their left. When they need more, they scroll sideways and fade out at the
        // edges they run past.
        let room = NSRect(x: 0,
                          y: 0,
                          width: max(right, 0),
                          height: bounds.height)
        hintsOverflow = max(hintsWidth - room.width, 0)
        scroll = min(max(scroll, 0), hintsOverflow)

        NSGraphicsContext.saveGraphicsState()
        room.clip()
        NSGraphicsContext.current?.cgContext.translateBy(x: -scroll, y: 0)

        var x: CGFloat = 8
        for hint in hints
        {
          for glyph in hint.glyphs
          {
            if case let .key(name) = glyph { x = drawKey(at: x, name) } else { x = drawMouse(at: x, glyph) }
          }

          let label = hint.label as NSString
          let size = label.size(withAttributes: Self.text)
          label.draw(at: NSPoint(x: x + 2, y: (Self.height - size.height) / 2), withAttributes: Self.text)
          x += size.width + 16
        }

        NSGraphicsContext.restoreGraphicsState()
        EdgeFade.draw(in: room,
                      color: Self.background,
                      leading: scroll > 0,
                      trailing: scroll < hintsOverflow)
      }

      /// Draws the newest report with a colored dot, right aligned before the bake progress and memory readout.
      private func drawReport(_ report: MessageBus.Report,
                              endingAt right: CGFloat,
                              after left: CGFloat)
      {
        let color = InfoLog.color(of: report)
        let repeats = report.count > 1 ? "  ×\(report.count)" : ""
        let label = (report.text + repeats) as NSString
        let attributes: [NSAttributedString.Key: Any] = [
          .font: NSFont.systemFont(ofSize: 10),
          .foregroundColor: color,
        ]

        let size = label.size(withAttributes: attributes)
        let width = min(size.width, max(right - left - 24, 0))
        guard width > 40 else { return }

        let textX = right - width
        let dot = NSRect(x: textX - 12,
                         y: (Self.height - 6) / 2,
                         width: 6,
                         height: 6)
        color.setFill()
        NSBezierPath(ovalIn: dot).fill()

        let box = NSRect(x: textX,
                         y: (Self.height - size.height) / 2,
                         width: width,
                         height: size.height)
        label.draw(with: box,
                   options: [
                     .usesLineFragmentOrigin,
                     .truncatesLastVisibleLine,
                   ],
                   attributes: attributes)
        reportRect = NSRect(x: dot.minX - 4,
                            y: 0,
                            width: right - dot.minX + 4,
                            height: Self.height)
      }

      private func bakeLabel(_ bake: Akari.RenderEngine.ProbeBake) -> NSString
      {
        "Baking light probes \(bake.done)/\(bake.total)" as NSString
      }

      /// Draws the light probe bake progress as a label and a bar to the left of the memory readout, and returns where
      /// it starts.
      @discardableResult
      private func drawBake(_ bake: Akari.RenderEngine.ProbeBake,
                            endingAt right: CGFloat) -> CGFloat
      {
        let bar = NSRect(x: right - 80,
                         y: (Self.height - 4) / 2,
                         width: 80,
                         height: 4)
        Self.track.setFill()
        NSBezierPath(roundedRect: bar,
                     xRadius: 2,
                     yRadius: 2).fill()
        Self.accent.setFill()
        NSBezierPath(roundedRect: NSRect(x: bar.minX,
                                         y: bar.minY,
                                         width: bar.width * bake.fraction,
                                         height: bar.height),
                     xRadius: 2,
                     yRadius: 2).fill()

        let label = bakeLabel(bake)
        let size = label.size(withAttributes: Self.digits)
        label.draw(at: NSPoint(x: bar.minX - size.width - 8, y: (Self.height - size.height) / 2),
                   withAttributes: Self.digits)

        return bar.minX - size.width - 8
      }
    }
  #endif
}

#if os(macOS)
  extension Kraken.StatusBar: NSViewRepresentable
  {
    func makeNSView(context _: Context) -> Kraken.StatusView
    {
      let view = Kraken.StatusView(frame: .zero)
      view.layout = layout
      return view
    }

    func updateNSView(_: Kraken.StatusView,
                      context _: Context)
    {}

    func sizeThatFits(_ proposal: ProposedViewSize,
                      nsView _: Kraken.StatusView,
                      context _: Context) -> ViewSize
    {
      ViewSize(proposal.width ?? 800, Double(Kraken.StatusView.height))
    }

    static func dismantleNSView(_ nsView: Kraken.StatusView,
                                coordinator _: Void)
    {
      MainActor.assumeIsolated { nsView.stop() }
    }
  }
#else
  extension Kraken.StatusBar: View
  {
    var body: some View
    {
      EmptyView()
    }
  }
#endif
