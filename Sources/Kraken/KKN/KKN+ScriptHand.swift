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

import Foundation
#if os(macOS)
  import AppKit
#endif

#if os(macOS)
  extension Kraken
  {
    /// Where the pointer is. A script that works the window by hand has a pointer of its own, so it doesn't take the
    /// real one away from the person at the computer.
    @MainActor
    enum Pointer
    {
      /// The script's pointer in window coordinates, or nil while the real one is in use.
      static var scripted: (window: NSWindow, at: NSPoint)?

      /// The pointer on the screen.
      static var location: NSPoint
      {
        guard let scripted else { return NSEvent.mouseLocation }

        return scripted.window.convertPoint(toScreen: scripted.at)
      }

      static func location(in window: NSWindow) -> NSPoint
      {
        guard let scripted, scripted.window === window else { return window.mouseLocationOutsideOfEventStream }

        return scripted.at
      }
    }

    /// Lets a script click in a window that is behind another app's. AppKit takes the first click there only to bring
    /// the window forward, unless the view it lands on asks for it.
    @MainActor
    private enum FirstClick
    {
      /// Runs once, the first time it is read. Windows no script works keep AppKit's own answer.
      static let isTaken: Bool =
      {
        // text and buttons answer for themselves, so the answer of a plain view never reaches them
        let kinds: [NSView.Type] = [
          NSTextView.self,
          NSTextField.self,
          NSButton.self,
          NSView.self,
        ]

        return kinds.map { take($0) }.allSatisfy(\.self)
      }()

      /// Has one kind of view take the first click from a script. Returns whether it could.
      private static func take(_ kind: NSView.Type) -> Bool
      {
        typealias Answer = @convention(c) (NSView, Selector, NSEvent?) -> Bool

        let selector = #selector(NSView.acceptsFirstMouse(for:))
        guard let method = class_getInstanceMethod(kind, selector) else { return false }

        let usual = unsafeBitCast(method_getImplementation(method), to: Answer.self)
        let answer: @convention(block) (NSView, NSEvent?) -> Bool =
        { view, event in
          MainActor.assumeIsolated { Pointer.scripted.map { $0.window === view.window } ?? false }
            || usual(view, selector, event)
        }

        method_setImplementation(method, imp_implementationWithBlock(answer))
        return true
      }
    }

    /// Works the window the way a hand does, by moving a pointer of its own, pressing its button and pressing keys. An
    /// arrow shows where it is.
    @MainActor
    final class ScriptHand
    {
      let window: NSWindow
      private var held = false
      private var flags: NSEvent.ModifierFlags = []
      private var clicks = 1
      private let arrow = ArrowWindow()
      /// The controls the arrow is over.
      private let inside = NSHashTable<NSView>.weakObjects()
      /// Drops the enters and exits AppKit sends for the real pointer, which would undo the ones the arrow sends.
      private var ignored: Any?

      init(_ window: NSWindow)
      {
        self.window = window
        _ = FirstClick.isTaken
        window.addChildWindow(arrow, ordered: .above)
        ignored = NSEvent.addLocalMonitorForEvents(matching: [
          .mouseEntered,
          .mouseExited,
        ])
        { _ in nil }
        put(NSPoint(x: window.frame.width / 2, y: window.frame.height / 2))
      }

      /// Tells the controls that the arrow comes over or leaves, which AppKit only does for the real pointer.
      private func hover()
      {
        // Popups are drawn over the content, on the frame that holds it.
        guard let content = window.contentView?.superview ?? window.contentView else { return }

        track(content)
        let now = ScrollHover.controls(in: content,
                                       at: at,
                                       of: nil)
        if let event = ScrollHover.event(.mouseExited, in: window)
        {
          for view in inside.allObjects where !now.contains(view)
          {
            inside.remove(view)
            view.mouseExited(with: event)
          }
        }
        if let event = ScrollHover.event(.mouseEntered, in: window)
        {
          for view in now where !inside.contains(view)
          {
            inside.add(view)
            view.mouseEntered(with: event)
          }
        }
        if let event = mouse(.mouseMoved)
        {
          for view in now where view.trackingAreas.contains(where: { $0.owner === view && $0.options.contains(.mouseMoved) })
          {
            view.mouseMoved(with: event)
          }
        }
      }

      /// gives the views under the arrow the tracking areas that appkit leaves out while other windows cover this one
      private func track(_ view: NSView)
      {
        guard !view.isHidden, view.bounds.contains(view.convert(at, from: nil)) else { return }

        if view.trackingAreas.isEmpty { view.updateTrackingAreas() }
        view.subviews.forEach(track)
      }

      /// Takes the arrow away and gives the window back to the real pointer.
      func close()
      {
        if held { press(false) }
        window.removeChildWindow(arrow)
        if let ignored { NSEvent.removeMonitor(ignored) }
        arrow.orderOut(nil)
        for view in inside.allObjects
        {
          if let event = ScrollHover.event(.mouseExited, in: window) { view.mouseExited(with: event) }
        }
        Pointer.scripted = nil
      }

      var height: Double
      {
        Double(window.contentView?.bounds.height ?? 0)
      }

      private var at: NSPoint
      {
        Pointer.scripted?.at ?? .zero
      }

      private func put(_ point: NSPoint)
      {
        Pointer.scripted = (window, point)
        hover()
        arrow.point(at: window.convertPoint(toScreen: point), pressed: held)
      }

      private func mouse(_ type: NSEvent.EventType) -> NSEvent?
      {
        NSEvent.mouseEvent(with: type,
                           location: at,
                           modifierFlags: flags,
                           timestamp: ProcessInfo.processInfo.systemUptime,
                           windowNumber: window.windowNumber,
                           context: nil,
                           eventNumber: 0,
                           clickCount: clicks,
                           pressure: held ? 1 : 0)
      }

      private func post(_ type: NSEvent.EventType)
      {
        if let event = mouse(type) { NSApp.postEvent(event, atStart: false) }
      }

      /// Moves along a slight curve to a point from the top left of the window, slow at both ends like a hand.
      func move(to target: [Double],
                seconds: Double,
                bend: Double) async
      {
        let from = at
        let to = NSPoint(x: target[0], y: height - target[1])
        let across = NSPoint(x: -(to.y - from.y) * bend, y: (to.x - from.x) * bend)
        let start = ContinuousClock.now
        while true
        {
          let t = min((ContinuousClock.now - start) / .seconds(max(seconds, 0.01)), 1)
          let eased = t * t * t * (t * (6 * t - 15) + 10)
          let side = sin(.pi * eased)
          put(NSPoint(x: from.x + (to.x - from.x) * eased + across.x * side,
                      y: from.y + (to.y - from.y) * eased + across.y * side))
          post(held ? .leftMouseDragged : .mouseMoved)
          guard t < 1 else { return }

          try? await Task.sleep(for: .milliseconds(8))
        }
      }

      func press(_ down: Bool,
                 clicks: Int = 1)
      {
        guard down != held else { return }

        self.clicks = clicks
        held = down
        // an area's edge asks whether the button is still down, which the real mouse can't answer for the arrow
        AreaEdgeView.scriptHoldsButton = down
        put(at)
        post(down ? .leftMouseDown : .leftMouseUp)
      }

      /// Turns the wheel, in points.
      func scroll(_ points: Double) async
      {
        let steps = 24
        for _ in 0 ..< steps
        {
          let turn = CGEvent(scrollWheelEvent2Source: nil,
                             units: .pixel,
                             wheelCount: 1,
                             wheel1: Int32((points / Double(steps)).rounded()),
                             wheel2: 0,
                             wheel3: 0)
          // The event has no window, so what it says about its place is read as a place in the window it is sent to. The
          // keys held on the real keyboard are left out of it.
          turn?.location = CGPoint(x: at.x, y: (NSScreen.screens.first?.frame.height ?? 0) - at.y)
          turn?.flags = []
          if let event = turn.flatMap({ NSEvent(cgEvent: $0) }) { window.sendEvent(event) }
          try? await Task.sleep(for: .milliseconds(16))
        }
      }

      func hold(_ names: [String])
      {
        flags = Self.flags(names)
      }

      func key(_ characters: String,
               code: Int) async
      {
        (NSApp as? QuietApplication)?.giveKeys(to: window)
        for type in [
          NSEvent.EventType.keyDown,
          .keyUp,
        ]
        {
          if let event = NSEvent.keyEvent(with: type,
                                          location: at,
                                          modifierFlags: flags,
                                          timestamp: ProcessInfo.processInfo.systemUptime,
                                          windowNumber: window.windowNumber,
                                          context: nil,
                                          characters: characters,
                                          charactersIgnoringModifiers: characters,
                                          isARepeat: false,
                                          keyCode: UInt16(code))
          {
            NSApp.postEvent(event, atStart: false)
          }
          try? await Task.sleep(for: .milliseconds(60))
        }
      }

      private static func flags(_ names: [String]) -> NSEvent.ModifierFlags
      {
        names.reduce(into: [])
        { flags, name in
          switch name
          {
            case "shift": flags.insert(.shift)
            case "control": flags.insert(.control)
            case "option": flags.insert(.option)
            case "command": flags.insert(.command)
            default: break
          }
        }
      }
    }
  }

  /// A small clear window over the workspace that shows the script's pointer.
  private final class ArrowWindow: NSPanel
  {
    private let picture = ArrowView()

    init()
    {
      super.init(contentRect: NSRect(x: 0,
                                     y: 0,
                                     width: 80,
                                     height: 80),
                 styleMask: [
                   .borderless,
                   .nonactivatingPanel,
                 ],
                 backing: .buffered,
                 defer: false)
      isOpaque = false
      backgroundColor = .clear
      hasShadow = false
      ignoresMouseEvents = true
      contentView = picture
    }

    func point(at place: NSPoint,
               pressed: Bool)
    {
      setFrameOrigin(NSPoint(x: place.x - 40, y: place.y - 40))
      if picture.pressed != pressed
      {
        picture.pressed = pressed
        picture.needsDisplay = true
      }
    }

    private final class ArrowView: NSView
    {
      var pressed = false

      override func draw(_: NSRect)
      {
        let middle = NSPoint(x: bounds.midX, y: bounds.midY)
        if pressed
        {
          let ring = NSBezierPath(ovalIn: NSRect(x: middle.x - 15,
                                                 y: middle.y - 15,
                                                 width: 30,
                                                 height: 30))
          NSColor(white: 1, alpha: 0.22).setFill()
          ring.fill()
          NSColor(white: 1, alpha: 0.75).setStroke()
          ring.lineWidth = 1.5
          ring.stroke()
        }
        let cursor = NSCursor.arrow
        let size = NSSize(width: cursor.image.size.width * 1.3, height: cursor.image.size.height * 1.3)
        cursor.image.draw(in: NSRect(x: middle.x - cursor.hotSpot.x * 1.3,
                                     y: middle.y - size.height + cursor.hotSpot.y * 1.3,
                                     width: size.width,
                                     height: size.height))
      }
    }
  }
#endif
