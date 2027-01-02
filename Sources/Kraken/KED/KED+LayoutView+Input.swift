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
import SwiftCrossUI
#if os(macOS)
  import AppKit
  import MetalKit
#endif

#if os(macOS)
  extension Kraken.LayoutView
  {
    // MARK: events

    private var textEditing: Bool
    {
      window?.firstResponder is NSText
    }

    private func pointerInside() -> Bool
    {
      guard let window, !isHiddenOrHasHiddenAncestor else { return false }
      return bounds.contains(convert(window.convertPoint(fromScreen: Kraken.Pointer.location), from: nil))
    }

    private func focusViewport()
    {
      if metal == nil, let content = window?.contentView { metal = Self.find(content) { $0 is MTKView } }

      if let metal, window?.firstResponder !== metal { window?.makeFirstResponder(metal) }
    }

    /// Makes the viewport's window the key window and the viewport its focus. A game does this as it starts and as it
    /// ends, so that a script editor or text field that had the keys before can't keep the editor's shortcuts from the
    /// viewport afterward.
    func takeKeys()
    {
      guard let window else { return }

      if !window.isKeyWindow { window.makeKey() }
      focusViewport()
    }

    static func find(_ view: NSView,
                     _ match: (NSView) -> Bool) -> NSView?
    {
      if match(view) { return view }
      for child in view.subviews
      {
        if let found = find(child, match) { return found }
      }

      return nil
    }

    /// The swiftcrossui controls over the viewport, the toolbar and the outline button, take their own clicks.
    private func passesThrough(_ p: CGPoint) -> Bool
    {
      // A running game hides them, so the game takes every click.
      guard !layout.playsGame else { return false }

      typealias Toolbar = Kraken.LayoutToolbar
      let tall = Toolbar.height(Toolbar.groups(layout, layout.posing)) - Toolbar.inset * 2
      let toolbar = CGRect(x: Toolbar.inset,
                           y: Toolbar.inset,
                           width: Toolbar.cell,
                           height: tall)
      let outline = CGRect(x: bounds.maxX - 72,
                           y: 10,
                           width: 64,
                           height: 32)
      return (layout.showsToolbar && toolbar.contains(p)) || outline.contains(p)
    }

    /// Whether a mouse event hits the viewport itself, and not a control or area on top of it.
    private func owns(_ event: NSEvent) -> Bool
    {
      // a popup over the window like the info log keeps its own clicks
      guard !Kraken.PopupLayer.holds(event), let content = window?.contentView else { return false }

      let point = content.superview?.convert(event.locationInWindow, from: nil) ?? event.locationInWindow

      guard let hit = content.hitTest(point) else { return true }
      return hit is MTKView || isDescendant(of: hit)
    }

    /// Whether an event lands on the viewport itself and not on something over it. A key always does.
    private func lands(_ event: NSEvent) -> Bool
    {
      bounds.contains(convert(event.locationInWindow, from: nil))
        && !isHiddenOrHasHiddenAncestor
        && (event.type == .keyDown || owns(event))
    }

    func handle(_ event: NSEvent) -> Bool
    {
      // a press on an area's corner splits or joins areas, so the viewport leaves it and the drag that follows alone
      #if os(macOS)
        if Kraken.AreaCorners.wants(event) || Kraken.Splash.wants(event) { return false }
      #endif

      // A running game takes the keyboard and mouse before any editor shortcut, undo included, and before an open menu,
      // so a menu left open never keeps the game from hearing its keys.
      if layout.tab != .sculpting,
         window != nil,
         event.window === window
         || event.type == .keyDown
         || event.type == .keyUp,
         layout.game.handle(event,
                            inside: lands(event))
      {
        return true
      }

      if isMenuOpen(), event.type == .keyDown, event.keyCode == 53
      {
        closeMenu()
        return true
      }

      guard !Kraken.MenuPanel.isOpen, !isMenuOpen() else { return false }

      // Undo and redo work wherever the pointer is. Only a focused text field keeps them for its own text.
      if event.type == .keyDown,
         event.window === window,
         !textEditing,
         modal == nil,
         pie == nil,
         let redo = Self.undoKey(event)
      {
        redo ? layout.redo() : layout.undo()
        return true
      }

      // So do saving, opening and the preferences, which also leave a text field alone.
      if event.type == .keyDown,
         event.window === window,
         event.modifierFlags.contains(.command),
         modal == nil,
         pie == nil,
         documentKey(event)
      {
        return true
      }

      // The sculpt viewport lies over this one and takes its own input.
      guard layout.tab != .sculpting else { return false }
      guard let window,
            event.window === window
            || event.type == .keyDown
            || event.type == .keyUp else { return false }

      let p = convert(event.locationInWindow, from: nil)
      let inside = lands(event)

      switch event.type
      {
        case .mouseMoved:
          return handleMouseMoved(to: p, inside: inside)
        case .flagsChanged:
          if modal != nil { update() }
          return false
        case .leftMouseDown:
          return handleLeftDown(event,
                                at: p,
                                inside: inside)
        case .leftMouseDragged:
          return handleLeftDrag(event, to: p)
        case .leftMouseUp:
          return handleLeftUp(event)
        case .rightMouseDown:
          return handleRightDown(event,
                                 at: p,
                                 inside: inside)
        case .rightMouseUp:
          return inside
        case .otherMouseDown:
          guard inside else { return false }
          focusViewport()
          orbiting = true
          layout.hydra.stopFlick()
          return true
        case .otherMouseDragged:
          guard orbiting else { return false }
          navigate(dx: Double(event.deltaX),
                   dy: Double(event.deltaY),
                   flags: event.modifierFlags,
                   drag: true)
          return true
        case .otherMouseUp:
          defer { orbiting = false }
          return orbiting
        case .scrollWheel:
          return handleScroll(event, inside: inside)
        case .keyDown:
          // X or delete over the pose library takes out the lit pose, like deleting anything else.
          if !textEditing,
             modal == nil,
             layout.posing.libraryHovered,
             layout.tab == .animation,
             !pointerInside(),
             let pose = layout.posing.selectedPose,
             [7, 51, 117].contains(Int(event.keyCode))
          {
            layout.posing.removePose(pose)
            return true
          }
          guard !textEditing,
                modal != nil
                || pie != nil
                || leanFrom != nil
                || rigFloats
                || pointerInside() else { return false }
          return key(event)
        case .keyUp:
          return pieKeyUp(event)
        default:
          return false
      }
    }

    private func handleMouseMoved(to p: CGPoint,
                                  inside: Bool) -> Bool
    {
      mouse = p
      if pie != nil
      {
        needsDisplay = true
        return true
      }
      viewButtonHover(at: inside ? p : CGPoint(x: -1, y: -1))

      if leanFrom != nil
      {
        leanMoved(to: p)
        return true
      }

      if rigFloats
      {
        _ = rigMoved(to: p)
        return true
      }

      if modal != nil
      {
        update()
      }
      else if inside
      {
        lightHover = lightHandle(at: p)
        hover = lightHover == nil ? handle(at: p) : nil
        poseHover(at: p)
        groomHover(at: p)
        paintHover(at: p)
      }
      else
      {
        layout.posing.rigging.pointer = nil
        layout.groom.hover(nil)
        layout.painting.leave()
      }

      if loopCutArmed { updateLoopCut() }

      return false
    }

    /// Option picks an edge loop. Otherwise a click confirms a modal, cuts an armed loop, grabs a handle or starts a
    /// select.
    private func handleLeftDown(_ event: NSEvent,
                                at p: CGPoint,
                                inside: Bool) -> Bool
    {
      guard inside, !passesThrough(p) else { return false }

      mouse = p
      if pie != nil
      {
        choosePie()
        return true
      }

      if leanFrom != nil
      {
        endLean(keep: true)
        return true
      }

      if rigFloats { return rigEnded() }

      if isPicking() { return false }

      focusViewport()
      if event.modifierFlags.contains(.option)
      {
        guard layout.mode == .edit else { return false }
        loopPress = p
        return true
      }

      return pressBegan(at: p, extend: event.modifierFlags.contains(.shift))
    }

    private func handleLeftDrag(_ event: NSEvent,
                                to p: CGPoint) -> Bool
    {
      mouse = p

      if let start = loopPress
      {
        if hypot(p.x - start.x, p.y - start.y) > 4 || loopOrbiting
        {
          loopOrbiting = true
          navigate(dx: Double(event.deltaX),
                   dy: Double(event.deltaY),
                   flags: [],
                   drag: true)
        }

        return true
      }

      return pressMoved(to: p)
    }

    private func handleLeftUp(_ event: NSEvent) -> Bool
    {
      if let start = loopPress
      {
        loopPress = nil
        if !loopOrbiting { selectLoop(at: start, extend: event.modifierFlags.contains(.shift)) }
        loopOrbiting = false
        return true
      }

      return pressEnded()
    }

    /// Cancels a modal or an armed loop cut. Shift places the 3D cursor, and otherwise this opens the context menu.
    private func handleRightDown(_ event: NSEvent,
                                 at p: CGPoint,
                                 inside: Bool) -> Bool
    {
      guard inside else { return false }

      focusViewport()
      if pie != nil
      {
        closePie()
        return true
      }

      if modal != nil
      {
        cancel()
        return true
      }

      if leanFrom != nil
      {
        endLean(keep: false)
        return true
      }

      if rigFloats
      {
        layout.posing.rigging.cancel()
        return true
      }

      if loopCutArmed
      {
        loopCutArmed = false
        loopCut = nil
        return true
      }

      if event.modifierFlags.contains(.shift)
      {
        placeCursor(p)
        return true
      }

      popUp(.context, at: p)
      return true
    }

    private func handleScroll(_ event: NSEvent,
                              inside: Bool) -> Bool
    {
      guard inside else { return false }

      // The wheel adds and removes segments while a bevel drags. A trackpad needs a full notch's worth of scrolling.
      if var modal, modal.kind == .bevel
      {
        bevelScroll += Double(event.scrollingDeltaY) / (event.hasPreciseScrollingDeltas ? 12 : 1)
        guard abs(bevelScroll) >= 1 else { return true }

        let steps = Int(bevelScroll)
        bevelScroll -= Double(steps)
        modal.bevel.segments = min(max(modal.bevel.segments + steps, 1), 100)
        self.modal = modal
        update()
        return true
      }

      if event.hasPreciseScrollingDeltas
      {
        let sign: CGFloat = event.isDirectionInvertedFromDevice ? 1 : -1
        navigate(dx: Double(event.scrollingDeltaX * sign),
                 dy: Double(event.scrollingDeltaY * sign),
                 flags: event.modifierFlags,
                 drag: false)
      }
      else
      {
        layout.dolly(by: -Double(event.scrollingDeltaY) * 0.1)
      }

      return true
    }

    /// A middle drag or a two finger swipe orbits the view, shift pans and ctrl zooms.
    private func navigate(dx: Double,
                          dy: Double,
                          flags: NSEvent.ModifierFlags,
                          drag: Bool)
    {
      let hydra = layout.hydra
      hydra.stopFlick()

      if flags.contains(.shift)
      {
        hydra.pan(deltaX: drag ? dx : -dx,
                  deltaY: drag ? dy : -dy,
                  viewHeight: Double(bounds.height))
      }
      else if flags.contains(.control) || flags.contains(.command)
      {
        layout.dolly(by: dy * 0.01)
      }
      else
      {
        layout.orbit(yaw: dx * 0.4, pitch: dy * 0.4)
      }
    }

    // MARK: keys

    /// Reads ctrl z or command z as undo, and the same keys with shift as redo. Returns true for redo and nil for any
    /// other key.
    static func undoKey(_ event: NSEvent) -> Bool?
    {
      let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
      let held = flags.subtracting(.capsLock)
      let char = (event.charactersIgnoringModifiers ?? "").lowercased()
      guard char == "z",
            held.contains(.control) || held.contains(.command),
            !held.contains(.option) else { return nil }

      return held.contains(.shift)
    }

    func key(_ event: NSEvent) -> Bool
    {
      let flags = event.modifierFlags
      let shift = flags.contains(.shift)
      let alt = flags.contains(.option)
      let ctrl = flags.contains(.control) || flags.contains(.command)
      let code = Int(event.keyCode)
      let char = (event.charactersIgnoringModifiers ?? "").lowercased()

      if modal != nil { return modalKey(code, char, shift: shift) }
      if leanFrom != nil { return leanKey(code) }
      if rigFloats { return rigFloatKey(code) }

      if pie != nil
      {
        // The pie holds the keys while it is open, and escape closes it.
        if code == 53 { closePie() }
        return true
      }

      if code == 53, loopCutArmed || boxArmed
      {
        loopCutArmed = false
        loopCut = nil
        boxArmed = false
        return true
      }

      if flags.contains(.command) { return poseClipboardKey(char) }
      if layout.painting.holdsBrush, layout.painting.key(char, flags) { return true }
      if !ctrl,
         groomKey(code,
                  char,
                  alt: alt,
                  shift: shift) || poseKey(code,
                                           char,
                                           alt: alt,
                                           shift: shift)
      {
        return true
      }

      let edit = layout.mode == .edit

      switch (code, char)
      {
        case (48, _) where flags.contains(.control):
          // Bones go straight between object and pose mode. A mesh has more modes than two, so they open around the
          // pointer.
          if layout.worksOnBones, layout.mode != .weights { layout.togglePose() } else { openModePie(key: event.keyCode) }
        case (48, _):
          layout.toggleEdit()
        case (51, _),
             (117, _):
          if edit { popUp(.delete, at: mouse) } else { layout.deletePicked() }
        case (115, _):
          layout.frameAll()
        case (65, _),
             (_, "."):
          guard !shift else { fallthrough }
          layout.frameSelected()
        case (83, _):
          layout.view(along: ctrl ? .back : .front)
        case (85, _):
          layout.view(along: ctrl ? .left : .right)
        case (89, _):
          layout.view(along: ctrl ? .bottom : .top)
        case (87, _):
          layout.toggleOrthographic()
        case (82, _),
             (29, _):
          guard !edit || ctrl else { fallthrough }
          if ctrl, alt
          {
            layout.alignCameraToView()
          }
          else
          {
            toggleCamera()
          }
        case (_, "a") where shift:
          popUp(.add, at: mouse)
        case (_, "a") where alt:
          layout.deselectAll()
        case (_, "a"):
          layout.selectAll()
        case (_, "i") where ctrl:
          layout.invertSelection()
        case (_, "p") where ctrl && !edit:
          layout.parentSelected()
        case (_, "j") where ctrl && !edit:
          layout.joinSelected()
        case (_, "]") where !edit:
          layout.selectHierarchy()
        case (_, "i") where alt && !edit:
          layout.keyframes.deleteTransforms(layout.selection)
        case (_, "i") where !edit:
          layout.keyframes.insertTransforms(layout.selection)
        case (_, "b") where edit && ctrl:
          beginBevel(vertices: shift)
        case (_, "b"):
          boxArmed = true
        case (_, "x"):
          popUp(.delete, at: mouse)
        case (_, "u") where edit:
          popUp(.unwrap, at: mouse)
        case (_, "g") where alt && !edit:
          layout.clear(.location)
        case (_, "r") where alt && !edit:
          layout.clear(.rotation)
        case (_, "s") where alt && !edit:
          layout.clear(.scale)
        case (_, "s") where shift:
          popUp(.snap, at: mouse)
        case (_, "g"):
          begin(.translate)
        case (_, "r") where ctrl && edit:
          loopCutArmed = true
          updateLoopCut()
        case (_, "r"):
          begin(.rotate)
        case (_, "s"):
          begin(.scale)
        case (_, "d") where shift:
          duplicate()
        case (_, "h") where alt && !edit:
          layout.unhideAll()
        case (_, "h") where !edit:
          layout.hideSelected()
        case (_, "c") where shift:
          layout.cursorToOrigin()
          layout.frameAll()
        case (_, "z") where shift && alt:
          layout.overlays.toggle()
        case (_, "z") where alt:
          layout.xray.toggle()
        case (_, "z") where shift:
          layout.toggleShading(.wireframe)
        case (_, "z"):
          openShadingPie(key: event.keyCode)
        case (_, "t"):
          layout.showsToolbar.toggle()
        case (_, "f") where !edit:
          // F does nothing in object mode. This is carried over from the hydra view's own frame selected.
          break
        case (_, "e") where edit && ctrl:
          popUp(.edge, at: mouse)
        case (_, "e") where edit && shift:
          begin(.crease)
        case (_, "e") where edit:
          extrude()
        case (_, "i") where edit:
          begin(.inset)
        case (_, "f") where edit:
          layout.editMesh { mesh, _ in _ = mesh.fill() }
        case (_, "m") where edit:
          popUp(.merge, at: mouse)
        case (_, "l") where edit && ctrl:
          layout.editMesh { mesh, _ in mesh.selectLinked() }
        case (_, "l") where edit:
          linkedUnderMouse()
        case let (_, c) where !edit && ctrl && c.count == 1 && "0123456".contains(c):
          layout.setSubdivision(level: Int(c) ?? 0)
        case (_, "1") where edit:
          layout.setSelectMode(.vertex)
        case (_, "2") where edit:
          layout.setSelectMode(.edge)
        case (_, "3") where edit:
          layout.setSelectMode(.face)
        case (_, "w") where edit:
          popUp(.context, at: mouse)
        default:
          return false
      }

      return true
    }

    /// Command s saves, and with shift it saves as a new file. Command n starts a scene, command o opens one, and
    /// command comma opens the preferences.
    private func documentKey(_ event: NSEvent) -> Bool
    {
      switch (event.charactersIgnoringModifiers ?? "").lowercased()
      {
        case "s": event.modifierFlags.contains(.shift) ? saveAs() : layout.save()
        case "n": layout.newScene()
        case "o": layout.openScene()
        case ",": layout.showPreferences?()
        default: return false
      }

      return true
    }

    /// Command c copies the pose and command v pastes it.
    private func poseClipboardKey(_ char: String) -> Bool
    {
      guard layout.posing.isActive, layout.tab == .animation, !textEditing else { return false }

      switch char
      {
        case "c": layout.posing.copyPose()
        case "v": layout.posing.pastePose()
        default: return false
      }

      return true
    }

    private func modalKey(_ code: Int,
                          _ char: String,
                          shift: Bool) -> Bool
    {
      guard var modal else { return false }

      switch (code, char)
      {
        case (53, _):
          cancel()
          return true
        case (36, _),
             (76, _):
          confirm()
          return true
        case (51, _):
          if !modal.numeric.isEmpty { modal.numeric.removeLast() }
        case (_, "=") where modal.kind == .bevel,
             (_, "+") where modal.kind == .bevel,
             (69, _) where modal.kind == .bevel:
          modal.bevel.segments = min(modal.bevel.segments + 1, 100)
        case (_, "-") where modal.kind == .bevel,
             (78, _) where modal.kind == .bevel:
          modal.bevel.segments = max(modal.bevel.segments - 1, 1)
        case (_, "v") where modal.kind == .bevel:
          modal.bevel.vertices.toggle()
        case (_, "p") where modal.kind == .bevel:
          toggleBevelProfile(&modal)
        case (_, "c") where modal.kind == .bevel:
          modal.bevel.clamp.toggle()
        case (_, "x"),
             (_, "y"),
             (_, "z"):
          guard modal.kind != .inset, modal.kind != .crease, modal.kind != .bevel, modal.along == nil else { return true }

          let axis = char == "x" ? 0 : char == "y" ? 1 : 2
          if modal.axis == axis, modal.plane == shift
          {
            if modal.local { modal.axis = nil }
            modal.local.toggle()
          }
          else
          {
            modal.axis = axis
            modal.plane = shift
            modal.local = false
          }
        case (_, "-"):
          modal.numeric = modal.numeric.hasPrefix("-") ? String(modal.numeric.dropFirst()) : "-" + modal.numeric
        case let (_, c) where c.count == 1 && "0123456789.".contains(c):
          modal.numeric += c
        default:
          return true
      }

      self.modal = modal
      update()

      return true
    }
  }
#endif
