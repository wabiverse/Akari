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
  import QuartzCore
#endif

#if os(macOS)
  extension Kraken.ScriptServer
  {
    /// The workspace window, which is the one that shows areas.
    private var workspaceWindow: NSWindow?
    {
      NSApp.windows.first { $0.isVisible && !Kraken.AreaCorners.areas(in: $0).isEmpty }
    }

    /// Hands over files the way the Dock and the Finder do.
    func open(_ args: [String: Any]) throws -> Bool
    {
      let files = (args["paths"] as? [String] ?? []).map { URL(fileURLWithPath: $0) }
      guard !files.isEmpty else { throw Failure("needs paths") }

      NSApp.delegate?.application?(NSApp, open: files)
      return true
    }

    /// Whether the splash screen shows, after showing it when asked to.
    func splash(_ args: [String: Any]) -> Bool
    {
      if args["show"] as? Bool == true { Kraken.Splash.show(layout) }
      return Kraken.Splash.isShowing
    }

    /// The window a request names by its title, or the workspace when it names none.
    func window(_ args: [String: Any]) throws -> NSWindow
    {
      let title = args["window"] as? String
      let named = title.map { title in NSApp.windows.first { $0.isVisible && $0.title == title } } ?? workspaceWindow
      guard let named else { throw Failure(title.map { "no window is called \($0)" } ?? "no workspace window is showing") }

      return named
    }

    /// Every area the workspace shows, with its frame from the top left of the window in points.
    func pointerAreas() throws -> [[String: Any]]
    {
      guard let window = workspaceWindow, let height = window.contentView?.bounds.height
      else { throw Failure("no workspace window is showing") }

      return Kraken.AreaCorners.areas(in: window).map
      { area in
        [
          "slot": area.slot.rawValue,
          "kind": layout.areaKind(in: area.slot).title,
          "frame": [
            area.frame.minX,
            height - area.frame.maxY,
            area.frame.width,
            area.frame.height,
          ],
        ]
      }
    }

    /// What the right-click menu would be about for every property control in the workspace, from the top of the window
    /// down, by letting the pointer enter and leave each one.
    private func propertyFocuses() throws -> [(view: NSView, focus: Kraken.PropertyFocus)]
    {
      guard let window = workspaceWindow, let content = window.contentView
      else { throw Failure("no workspace window is showing") }
      guard let event = Kraken.ScrollHover.event(.mouseEntered, in: window)
      else { throw Failure("the pointer can't enter the window") }

      var found: [(view: NSView, focus: Kraken.PropertyFocus)] = []
      var waiting = [content]
      while let view = waiting.popLast()
      {
        guard !view.isHidden else { continue }

        waiting.append(contentsOf: view.subviews)
        // a window behind others leaves its new views without tracking areas until it shows again
        if view.trackingAreas.isEmpty { view.updateTrackingAreas() }
        guard view.trackingAreas.contains(where: { $0.owner === view }) else { continue }

        Kraken.PropertyDocs.hovered = nil
        view.mouseEntered(with: event)
        if let focus = Kraken.PropertyDocs.hovered { found.append((view, focus)) }
        view.mouseExited(with: event)
      }

      func top(_ view: NSView) -> CGPoint
      {
        let frame = view.convert(view.bounds, to: nil)
        return CGPoint(x: frame.minX, y: -frame.maxY)
      }
      return found.sorted
      {
        let a = top($0.view)
        let b = top($1.view)
        return a.y == b.y ? a.x < b.x : a.y < b.y
      }
    }

    /// Works the window by hand with the script's own pointer. `do` is show, hide, move, down, up, click, scroll, hold or
    /// key, and every one but hide puts the pointer in the window first. `hold` keeps modifier keys down for what
    /// follows.
    func hand(_ args: [String: Any]) async throws -> Any
    {
      let window = try window(args)
      let what = args["do"] as? String ?? "show"
      if what == "hide"
      {
        scriptHand?.close()
        scriptHand = nil
        return true
      }

      Kraken.Splash.close()
      if let last = scriptHand, last.window !== window
      {
        last.close()
        scriptHand = nil
      }
      let hand = scriptHand ?? Kraken.ScriptHand(window)
      scriptHand = hand
      if what != "hold", what != "key", let to = numbers(args, "to")
      {
        guard to.count == 2 else { throw Failure("needs to as two numbers") }

        await hand.move(to: to,
                        seconds: args["seconds"] as? Double ?? 0.6,
                        bend: args["bend"] as? Double ?? 0.06)
      }
      switch what
      {
        case "show",
             "move": break
        case "down": hand.press(true)
        case "up": hand.press(false)
        case "click":
          for count in 1 ... max(args["count"] as? Int ?? 1, 1)
          {
            hand.press(true, clicks: count)
            try await Task.sleep(for: .milliseconds(70))
            hand.press(false, clicks: count)
            try await Task.sleep(for: .milliseconds(50))
          }
        case "scroll": await hand.scroll(args["points"] as? Double ?? 0)
        case "hold": hand.hold(args["keys"] as? [String] ?? [])
        case "key":
          await hand.key(args["characters"] as? String ?? "", code: args["code"] as? Int ?? 0)
        default: throw Failure("do is show, hide, move, down, up, click, scroll, hold or key")
      }
      return true
    }

    /// Taps whatever answers a tap at a point from the top left of the window, without moving the pointer or bringing
    /// the window forward. The point can be past the end of a scrolled panel.
    func tap(at: [Double]) async throws
    {
      guard let window = workspaceWindow, let content = window.contentView
      else { throw Failure("no workspace window is showing") }
      guard at.count == 2 else { throw Failure("needs at as two numbers") }

      let point = NSPoint(x: at[0], y: Double(content.bounds.height) - at[1])
      var tapped: NSGestureRecognizer?
      func search(_ view: NSView)
      {
        guard !view.isHidden else { return }

        if view.bounds.contains(view.convert(point, from: nil)),
           let click = view.gestureRecognizers.first(where: { ($0 as? NSClickGestureRecognizer)?.buttonMask == 1 })
        {
          tapped = click
        }
        view.subviews.forEach(search)
      }
      search(content)

      guard let tapped, let action = tapped.action else { throw Failure("nothing answers a tap there") }

      NSApp.sendAction(action,
                       to: tapped.target,
                       from: tapped)
      await settle()
    }

    /// Drags a file in from outside and lets go of it at a point from the top left of the window, through the same calls a
    /// drop from the Finder makes on the view there. Returns whether the view took it and what it said it would do.
    func dropFile(_ path: String,
                  at: [Double]) async throws -> [String: Any]
    {
      guard let window = workspaceWindow, let content = window.contentView
      else { throw Failure("no workspace window is showing") }
      guard at.count == 2 else { throw Failure("needs at as two numbers") }

      let file = URL(fileURLWithPath: path)
      guard FileManager.default.fileExists(atPath: file.path) else { throw Failure("there is no file \(path)") }

      let point = NSPoint(x: at[0], y: Double(content.bounds.height) - at[1])
      /// A drag finds the front view there that takes files, even one that lets clicks through.
      func taker(in view: NSView) -> NSView?
      {
        guard !view.isHidden,
              Kraken.ScrollHover.shows(view,
                                       at: view.convert(point, from: nil)) else { return nil }

        for child in view.subviews.reversed()
        {
          if let found = taker(in: child) { return found }
        }
        return view.registeredDraggedTypes.contains(.fileURL) ? view : nil
      }
      guard let target = taker(in: content) else { throw Failure("nothing takes a file there") }

      let drop = Kraken.ScriptDrop(file,
                                   at: point,
                                   in: window)
      defer { drop.draggingPasteboard.releaseGlobally() }

      guard target.draggingEntered(drop) != []
      else
      {
        return [
          "taken": false,
          "caption": "",
        ]
      }

      _ = target.draggingUpdated(drop)
      let caption = layout.viewport?.assetDrop?.caption ?? ""
      try await Task.sleep(for: .milliseconds(200))
      let taken = target.prepareForDragOperation(drop) && target.performDragOperation(drop)
      target.concludeDragOperation(drop)
      await settle()
      return [
        "taken": taken,
        "caption": caption,
      ]
    }

    /// Lists every property control the workspace shows, with the value its menu copies and whether the menu can reset
    /// it. With `index` it first pastes `value` into that control, or resets it, the way the menu does.
    func properties(index: Int?,
                    value: String?,
                    reset: Bool) async throws -> [[String: Any]]
    {
      if let index
      {
        let all = try propertyFocuses()
        guard all.indices.contains(index) else { throw Failure("there are \(all.count) property controls") }

        let focus = all[index].focus
        if let value, !focus.paste(value) { throw Failure("\(focus.title) doesn't take \(value)") }
        if reset
        {
          if let back = focus.reset { back() }
          else if let key = focus.key
          {
            await withCheckedContinuation
            { done in
              layout.keyframes.reset(key) { _ in done.resume() }
            }
          }
          else { throw Failure("\(focus.title) has no default") }
        }
        await settle()
      }

      return try propertyFocuses().enumerated().map
      { index, item in
        let frame = item.view.convert(item.view.bounds, to: nil)
        return [
          "index": index,
          "name": item.focus.title,
          "value": item.focus.copy(),
          "tip": Kraken.PropertyDocs.tooltip(item.focus.help ?? item.focus.key.map(Kraken.PropertyDocs.help(for:)))?.summary ?? "",
          "key": item.focus.key?.id ?? "",
          "hasDefault": item.focus.reset != nil || item.focus.key != nil,
          "x": frame.minX,
          "width": frame.width,
          "y": Double(item.view.window?.contentView?.bounds.height ?? 0) - frame.midY,
        ]
      }
    }

    /// Presses the left button at `from`, drags to `to` over `seconds` and lets go, through the same events a mouse
    /// sends, with points from the top left of the window. Returns how smoothly the window kept drawing while it
    /// dragged, as the frames per second its display link reached and the slowest frame. With `cancel` it presses Escape
    /// before it lets go, which puts everything back.
    func pointerDrag(from: [Double],
                     to: [Double],
                     seconds: Double,
                     control: Bool,
                     cancel: Bool) async throws -> [String: Any]
    {
      guard let window = workspaceWindow, let height = window.contentView?.bounds.height
      else { throw Failure("no workspace window is showing") }
      guard from.count == 2, to.count == 2 else { throw Failure("needs from and to as two numbers each") }

      func point(_ t: Double) -> NSPoint
      {
        NSPoint(x: from[0] + (to[0] - from[0]) * t,
                y: Double(height) - (from[1] + (to[1] - from[1]) * t))
      }

      func post(_ type: NSEvent.EventType,
                _ at: NSPoint)
      {
        guard let event = NSEvent.mouseEvent(with: type,
                                             location: at,
                                             modifierFlags: control ? .control : [],
                                             timestamp: ProcessInfo.processInfo.systemUptime,
                                             windowNumber: window.windowNumber,
                                             context: nil,
                                             eventNumber: 0,
                                             clickCount: 1,
                                             pressure: type == .leftMouseUp ? 0 : 1)
        else { return }

        NSApp.postEvent(event, atStart: false)
      }

      // a window in the background takes its first click to come forward, the way it would for a person
      if !window.isKeyWindow
      {
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        try await Task.sleep(for: .milliseconds(300))
      }

      // a script driving the pointer is working in the window, the way a first click closes the splash screen
      Kraken.Splash.close()

      let clock = FrameClock(window)
      Kraken.AreaEdgeView.scriptHoldsButton = true
      defer { Kraken.AreaEdgeView.scriptHoldsButton = false }

      post(.mouseMoved, point(0))
      try await Task.sleep(for: .milliseconds(50))
      post(.leftMouseDown, point(0))
      let steps = max(Int(seconds * 120), 2)
      for k in 1 ... steps
      {
        try await Task.sleep(for: .seconds(seconds / Double(steps)))
        post(.leftMouseDragged, point(Double(k) / Double(steps)))
      }
      try await Task.sleep(for: .milliseconds(30))
      if cancel,
         let escape = NSEvent.keyEvent(with: .keyDown,
                                       location: point(1),
                                       modifierFlags: [],
                                       timestamp: ProcessInfo.processInfo.systemUptime,
                                       windowNumber: window.windowNumber,
                                       context: nil,
                                       characters: "\u{1b}",
                                       charactersIgnoringModifiers: "\u{1b}",
                                       isARepeat: false,
                                       keyCode: 53)
      {
        NSApp.postEvent(escape, atStart: false)
        try await Task.sleep(for: .milliseconds(30))
      }
      post(.leftMouseUp, point(1))
      try await Task.sleep(for: .milliseconds(30))
      Kraken.AreaEdgeView.scriptHoldsButton = false
      try await Task.sleep(for: .milliseconds(200))

      let gaps = clock.stop()
      let mean = gaps.isEmpty ? 0 : gaps.reduce(0, +) / Double(gaps.count)

      // the edge's own moves say how smoothly it followed the pointer, which the window's frames alone hide
      let moves = Kraken.AreaEdgeView.scriptMoves
      Kraken.AreaEdgeView.scriptMoves = []
      let spans = zip(moves.dropFirst(), moves).map { $0.at - $1.at }
      let span = (moves.last?.at ?? 0) - (moves.first?.at ?? 0)
      let slowestMove = (spans.max() ?? 0) > 0 ? 1 / spans.max()! : 0
      let busiest = moves.map(\.took).max() ?? 0
      let busy = moves.isEmpty ? 0 : moves.map(\.took).reduce(0, +) / Double(moves.count)
      return try [
        "fps": mean > 0 ? 1 / mean : 0,
        "slowestFps": (gaps.max() ?? 0) > 0 ? 1 / gaps.max()! : 0,
        "frames": gaps.count,
        "edgeMoves": moves.count,
        "edgeFps": span > 0 ? Double(moves.count - 1) / span : 0,
        "slowestEdgeFps": slowestMove,
        "moveMs": busy * 1000,
        "slowestMoveMs": busiest * 1000,
        "areas": pointerAreas(),
      ]
    }
  }

  fileprivate extension Kraken
  {
    /// A file held over a window by a script, which looks to a view like a drag from the Finder.
    @MainActor
    final class ScriptDrop: NSObject, NSDraggingInfo
    {
      let draggingDestinationWindow: NSWindow?
      let draggingLocation: NSPoint
      let draggingPasteboard = NSPasteboard.withUniqueName()
      let draggingSourceOperationMask: NSDragOperation = .copy
      let draggingSource: Any? = nil
      let draggedImage: NSImage? = nil
      let draggingSequenceNumber = 1
      let springLoadingHighlight = NSSpringLoadingHighlight.none
      var draggingFormation = NSDraggingFormation.default
      var animatesToDestination = false
      var numberOfValidItemsForDrop = 1

      var draggedImageLocation: NSPoint
      {
        draggingLocation
      }

      init(_ file: URL,
           at point: NSPoint,
           in window: NSWindow)
      {
        draggingDestinationWindow = window
        draggingLocation = point
        super.init()
        draggingPasteboard.clearContents()
        draggingPasteboard.writeObjects([file as NSURL])
      }

      func slideDraggedImage(to _: NSPoint) {}

      func enumerateDraggingItems(options _: NSDraggingItemEnumerationOptions,
                                  for _: NSView?,
                                  classes _: [AnyClass],
                                  searchOptions _: [NSPasteboard.ReadingOptionKey: Any],
                                  using _: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void)
      {}

      func resetSpringLoading() {}
    }
  }

  /// Records the time between the frames a window's display link delivers, which grows whenever the main thread is too
  /// busy to draw.
  @MainActor
  private final class FrameClock: NSObject
  {
    private var link: CADisplayLink?
    private var last: CFTimeInterval?
    private var gaps: [Double] = []

    init(_ window: NSWindow)
    {
      super.init()
      link = window.contentView?.displayLink(target: self, selector: #selector(tick(_:)))
      link?.add(to: .main, forMode: .common)
    }

    @objc private func tick(_ link: CADisplayLink)
    {
      if let last { gaps.append(link.timestamp - last) }
      last = link.timestamp
    }

    func stop() -> [Double]
    {
      link?.invalidate()
      link = nil
      return gaps
    }
  }
#endif
