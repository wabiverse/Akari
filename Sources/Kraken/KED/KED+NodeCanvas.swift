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

  extension Kraken
  {
    /// The canvas nodes are laid out and wired on.
    final class NodeCanvas: NSView
    {
      typealias Board = Nodes.Board

      /// What the pointer is in the middle of.
      enum Modal
      {
        case pan(last: CGPoint)
        case box(from: CGPoint, to: CGPoint, adding: Set<String>)
        case move(from: CGPoint, places: [String: SIMD2<Double>], moved: Bool)
        /// Fresh nodes that follow the pointer until it clicks.
        case carry(from: CGPoint, places: [String: SIMD2<Double>])
        /// A wire on its way somewhere. One pulled off an end remembers which.
        case wire(Nodes.Loose, old: Nodes.End?, to: CGPoint)
        case cut(from: CGPoint, to: CGPoint)
        case scrub(Scrub)
      }

      /// A number that is dragged sideways to change it.
      struct Scrub
      {
        var end: Nodes.End
        var socket: Nodes.Socket
        var value: Nodes.Literal
        /// Which number of a vector it is.
        var component: Int
        var from: CGPoint
        var moved = false
      }

      weak var layout: Layout?
      let session: Nodes.Session

      var board = Board(Nodes.Graph(path: "", purpose: .geometry))
      /// The board's point in the top left corner, and how large it shows.
      var origin = CGPoint(x: -60, y: -60)
      var zoom = 1.0
      var modal: Modal?
      {
        didSet
        {
          Cursors.show(cursor, over: self)
          needsDisplay = true
        }
      }

      var mouse = CGPoint.zero
      /// The socket under the pointer.
      var hot: (item: Board.Item, socket: String, isInput: Bool)?
      let entry = NodeEntryField()

      /// Where to press each node and its sockets, by the names in the scene, for scripts that click.
      var places: [String: [String: CGPoint]]
      {
        var places = ["": ["empty": CGPoint(x: bounds.maxX - 30, y: bounds.maxY - 30)]]
        for box in board.boxes
        {
          let name = switch box.item
          {
            case let .node(path): String(path.split(separator: "/").last ?? "")
            case .inlets: "inputs"
            case .outlets: "outputs"
          }

          var at = ["header": onScreen(CGPoint(x: box.header.midX, y: box.header.midY))]
          for row in box.rows
          {
            at[(row.isInput ? "in:" : "out:") + row.socket.name] = onScreen(box.spot(row))
            if row.showsValue
            {
              let field = box.field(row)
              at["value:" + row.socket.name] = onScreen(CGPoint(x: field.midX, y: field.midY))
            }
          }
          places[name] = at
        }
        return places
      }

      /// The canvas the header's buttons act on.
      private(set) weak static var shown: NodeCanvas?

      /// The value that the I key acts on because the pointer is over it.
      private var offered: KeyTarget?
      private var shownVersion = -1
      private var shownPath: String?
      private var shownPicked: Set<String> = []
      private var followed: String?
      private var followedRevision = -1
      private var monitor: Any?
      private let ticker = Ticker()

      init(layout: Layout)
      {
        self.layout = layout
        session = layout.nodes
        super.init(frame: .zero)
        clipsToBounds = true
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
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

      override func acceptsFirstMouse(for _: NSEvent?) -> Bool
      {
        true
      }

      private var cursor: NSCursor
      {
        switch modal
        {
          case .pan,
               .move,
               .carry: Cursors.move
          case .box,
               .cut: Cursors.edit
          case .scrub: .resizeLeftRight
          case .wire,
               nil: .arrow
        }
      }

      override func viewDidMoveToWindow()
      {
        super.viewDidMoveToWindow()
        window?.acceptsMouseMovedEvents = true
        if window != nil
        {
          Self.shown = self
          // The library is scanned the first time it is asked for, so that its models are there to pick by now.
          _ = AssetLibrary.shared
        }
        ticker.run(window != nil) { [weak self] in self?.poll() }

        if window != nil, monitor == nil
        {
          monitor = NSEvent.addLocalMonitorForEvents(matching: [
            .keyDown,
            .scrollWheel,
            .magnify,
            .mouseMoved,
          ])
          { [weak self] event in
            let consumed = MainActor.assumeIsolated { self?.handle(event) ?? false }
            return consumed ? nil : event
          }
        }
        else if window == nil, let monitor
        {
          NSEvent.removeMonitor(monitor)
          self.monitor = nil
          if offered != nil, Keyframes.hovered == offered { Keyframes.hovered = nil }
          offered = nil
        }
      }

      /// Follows the selection, undo and the session's changes.
      private func poll()
      {
        guard let layout else { return }

        let now = (layout.active, layout.keyframes.revision)
        if now.0 != followed || now.1 != followedRevision
        {
          followed = now.0
          followedRevision = now.1
          session.follow(now.0)
        }

        if session.version != shownVersion { adopt() }
        if session.picked != shownPicked
        {
          shownPicked = session.picked
          needsDisplay = true
        }
      }

      private func adopt()
      {
        shownVersion = session.version
        shownPicked = session.picked
        let shown = session.shown
        board = Board(shown ?? Nodes.Graph(path: "", purpose: .geometry))
        if case let .carry(_, places) = modal { board.place(places.mapValues { $0 + travel }) }

        if shown?.path != shownPath
        {
          shownPath = shown?.path
          frame(board.bounds())
        }
        needsDisplay = true
      }

      // MARK: the view

      func onBoard(_ p: CGPoint) -> CGPoint
      {
        CGPoint(x: origin.x + p.x / zoom, y: origin.y + p.y / zoom)
      }

      func onScreen(_ p: CGPoint) -> CGPoint
      {
        CGPoint(x: (p.x - origin.x) * zoom, y: (p.y - origin.y) * zoom)
      }

      func onScreen(_ r: CGRect) -> CGRect
      {
        CGRect(origin: onScreen(r.origin), size: CGSize(width: r.width * zoom, height: r.height * zoom))
      }

      /// The part of the board that shows.
      var visible: CGRect
      {
        CGRect(origin: origin, size: CGSize(width: bounds.width / zoom, height: bounds.height / zoom))
      }

      /// Fits a part of the board into the view, never larger than life.
      func frame(_ part: CGRect)
      {
        guard bounds.width > 1, bounds.height > 1 else { return }

        let empty = CGRect(x: -200,
                           y: -100,
                           width: 400,
                           height: 200)
        let part = part.isNull ? empty : part.insetBy(dx: -40, dy: -40)
        zoom = min(bounds.width / part.width, bounds.height / part.height, 1).clamped(to: 0.1 ... 1)
        origin = CGPoint(x: part.midX - bounds.width / zoom / 2, y: part.midY - bounds.height / zoom / 2)
        needsDisplay = true
      }

      func zoom(by factor: Double,
                around p: CGPoint)
      {
        let held = onBoard(p)
        zoom = (zoom * factor).clamped(to: 0.1 ... 2.5)
        origin = CGPoint(x: held.x - p.x / zoom, y: held.y - p.y / zoom)
        entry.close()
        needsDisplay = true
      }

      private func pan(by step: CGPoint)
      {
        origin.x -= step.x / zoom
        origin.y -= step.y / zoom
        entry.close()
        needsDisplay = true
      }

      override func setFrameSize(_ size: NSSize)
      {
        let wasEmpty = bounds.width < 2 || bounds.height < 2
        super.setFrameSize(size)
        if wasEmpty { frame(board.bounds()) }
        needsDisplay = true
      }

      var isInside: Bool
      {
        guard let window, !isHiddenOrHasHiddenAncestor else { return false }

        return bounds.contains(convert(window.convertPoint(fromScreen: Pointer.location), from: nil))
      }

      // MARK: mouse

      /// How far the pointer has gone from where a drag began, on the board.
      var travel: SIMD2<Double>
      {
        let from: CGPoint
        switch modal
        {
          case let .move(start, _, _): from = start
          case let .carry(start, _): from = start
          default: return .zero
        }

        let now = onBoard(mouse)
        return SIMD2(now.x - from.x, now.y - from.y)
      }

      override func mouseDown(with event: NSEvent)
      {
        mouse = convert(event.locationInWindow, from: nil)
        window?.makeFirstResponder(nil)
        entry.close()

        if case let .carry(_, places) = modal { return putDown(places) }
        guard session.graph != nil else { return }

        if let level = trail().firstIndex(where: { $0.frame.contains(mouse) })
        {
          session.leave(to: level)
          return
        }

        let flags = event.modifierFlags
        if flags.contains(.control)
        {
          modal = .cut(from: mouse, to: mouse)
          return
        }
        if flags.contains(.option)
        {
          modal = .pan(last: mouse)
          return
        }

        let p = onBoard(mouse)
        if let (box, row) = board.socket(at: p, within: 9) { return pull(box, row, p) }
        guard let box = board.box(at: p)
        else
        {
          let kept = flags.contains(.shift) ? session.picked : []
          session.picked = kept
          modal = .box(from: p,
                       to: p,
                       adding: kept)
          return
        }

        press(box, at: p, event)
      }

      /// Starts a wire from a socket. A wired input lets go of its wire, which then follows the pointer.
      private func pull(_ box: Board.Box,
                        _ row: Board.Row,
                        _ p: CGPoint)
      {
        if let source = board.source(box, row)
        {
          modal = .wire(.source(source, row.socket.kind),
                        old: nil,
                        to: p)
        }
        else if let end = board.end(box, row)
        {
          if let source = board.wires.last(where: { $0.end == end })?.source
          {
            modal = .wire(.source(source, session.shown?.kind(of: source) ?? row.socket.kind),
                          old: end,
                          to: p)
          }
          else
          {
            modal = .wire(.end(end, row.socket.kind),
                          old: nil,
                          to: p)
          }
        }
      }

      private func press(_ box: Board.Box,
                         at p: CGPoint,
                         _ event: NSEvent)
      {
        guard case let .node(path) = box.item
        else
        {
          session.picked = []
          modal = .move(from: p,
                        places: [board.path(of: box): SIMD2(Double(box.frame.minX), Double(box.frame.minY))],
                        moved: false)
          return
        }

        if let row = box.rows.first(where: { $0.showsValue && box.field($0).contains(p) })
        {
          session.picked = [path]
          return use(row,
                     of: box,
                     at: p)
        }

        if event.clickCount == 2
        {
          if box.node?.inside != nil { session.enter(path) } else { startRenaming(box) }
          return
        }

        if event.modifierFlags.contains(.shift)
        {
          if session.picked.remove(path) != nil { return }

          session.picked.insert(path)
        }
        else if !session.picked.contains(path) { session.picked = [path] }

        let places = session.shown?.nodes.filter { session.picked.contains($0.path) } ?? []
        modal = .move(from: p,
                      places: Dictionary(uniqueKeysWithValues: places.map { ($0.path, $0.place) }),
                      moved: false)
      }

      /// Edits a value on a node: a flag flips, a choice opens its list and a number is dragged or typed.
      private func use(_ row: Board.Row,
                       of box: Board.Box,
                       at p: CGPoint)
      {
        guard let end = board.end(box, row), let plug = row.plug else { return }

        let field = box.field(row)
        if !row.socket.options.isEmpty
        {
          return choose(row.socket,
                        end,
                        plug,
                        field)
        }

        switch row.socket.kind
        {
          case .flag:
            session.set(end, .flag, .flag(!plug.value.flag))
          case .text:
            startTyping(plug.value.text, in: field) { [session] in session.set(end, .text, .text($0)) }
          case .color:
            layout?.showNodeProperties()
          case .file:
            Nodes.pickFile { [session] in session.set(end, .file, .text($0)) }
          case .model:
            let entries = ModelMenu.entries(chosen: plug.value.text, beside: layout?.sceneURL)
            { [session] in session.set(end, .model, .text($0)) }
            open(entries, under: field)
          case .number,
               .whole,
               .vector,
               .pair:
            let parts = row.socket.kind.parts
            let component = Int((p.x - field.minX) / field.width * Double(parts)).clamped(to: 0 ... parts - 1)
            modal = .scrub(Scrub(end: end,
                                 socket: row.socket,
                                 value: plug.value,
                                 component: component,
                                 from: mouse))
          default: break
        }
      }

      private func choose(_ socket: Nodes.Socket,
                          _ end: Nodes.End,
                          _ plug: Nodes.Plug,
                          _ field: CGRect)
      {
        let entries = socket.options.map
        { option in
          var entry = MenuEntry(option.capitalized) { [session] in session.set(end, .text, .text(option)) }
          entry.checked = option == plug.value.text
          return entry
        }
        open(entries, under: field)
      }

      private func open(_ entries: [MenuEntry],
                        under field: CGRect)
      {
        let r = onScreen(field)
        MenuPanel.show(MenuEntry.menu(entries),
                       at: CGPoint(x: r.minX + 12, y: r.maxY + 12),
                       in: self)
      }

      override func mouseDragged(with event: NSEvent)
      {
        mouse = convert(event.locationInWindow, from: nil)
        follow(isFine: event.modifierFlags.contains(.shift))
      }

      private func follow(isFine: Bool = false)
      {
        let p = onBoard(mouse)
        switch modal
        {
          case let .pan(last):
            pan(by: CGPoint(x: mouse.x - last.x, y: mouse.y - last.y))
            modal = .pan(last: mouse)
          case let .box(from, _, adding):
            modal = .box(from: from,
                         to: p,
                         adding: adding)
            session.picked = adding.union(nodes(in: CGRect(corner: from, p)))
          case let .move(from, places, moved):
            let step = travel
            guard moved || hypot(step.x, step.y) * zoom > 3 else { return }

            modal = .move(from: from,
                          places: places,
                          moved: true)
            board.place(places.mapValues { $0 + step })
          case let .carry(_, places):
            board.place(places.mapValues { $0 + travel })
            needsDisplay = true
          case let .wire(loose, old, _):
            modal = .wire(loose,
                          old: old,
                          to: p)
            hot = target(for: loose, at: p).map { ($0.box.item, $0.row.socket.name, $0.row.isInput) }
          case let .cut(from, _):
            modal = .cut(from: from, to: mouse)
          case let .scrub(scrub):
            drag(scrub, isFine: isFine)
          case nil: break
        }
      }

      private func nodes(in r: CGRect) -> [String]
      {
        board.boxes.compactMap
        { box in
          guard case let .node(path) = box.item, box.frame.intersects(r) else { return nil }

          return path
        }
      }

      /// The socket a loose wire would plug into at a point.
      func target(for loose: Nodes.Loose,
                  at p: CGPoint) -> (box: Board.Box, row: Board.Row)?
      {
        guard let found = board.socket(at: p, within: 18) else { return nil }

        let takes = if case .source = loose { found.row.isInput } else { !found.row.isInput }
        return takes ? found : nil
      }

      override func mouseUp(with event: NSEvent)
      {
        mouse = convert(event.locationInWindow, from: nil)
        let done = modal
        hot = nil
        modal = nil

        switch done
        {
          case let .move(from, places, true):
            let now = onBoard(mouse)
            drop(places.mapValues { $0 + SIMD2(now.x - from.x, now.y - from.y) }, continues: false)
          case let .move(_, places, false):
            if !event.modifierFlags.contains(.shift),
               places.count > 1,
               let box = board.box(at: onBoard(mouse)),
               case let .node(path) = box.item
            {
              session.picked = [path]
            }
          case let .wire(loose, old, _): plug(loose, old, at: onBoard(mouse))
          case let .cut(from, to): session.cut(board.wires(crossing: onBoard(from), onBoard(to)))
          case let .scrub(scrub) where !scrub.moved: startTyping(scrub)
          default: break
        }
      }

      private func putDown(_ places: [String: SIMD2<Double>])
      {
        let moved = places.mapValues { $0 + travel }
        modal = nil
        drop(moved, continues: true)
      }

      /// Tells the scene where nodes were put. A single one let go over a wire goes into the wire.
      private func drop(_ places: [String: SIMD2<Double>],
                        continues: Bool)
      {
        board.place(places)
        session.move(places, continues: continues)

        guard places.count == 1,
              let path = places.keys.first,
              let box = board[.node(path)],
              !board.wires.contains(where: { $0.end.path == path || $0.source.node == path }),
              let wire = board.wire(under: box) else { return }

        session.insert(path, into: wire)
      }

      /// Plugs a wire in where it was let go. Over nothing, a new wire asks which node to add and an old one comes off.
      private func plug(_ loose: Nodes.Loose,
                        _ old: Nodes.End?,
                        at p: CGPoint)
      {
        guard let (box, row) = target(for: loose, at: p)
        else
        {
          if let old
          {
            if case let .source(source, _) = loose { session.disconnect(old, from: source) }
          }
          else if board.box(at: p) == nil { showAdd(from: loose) }
          return
        }

        switch loose
        {
          case let .source(source, kind):
            if let end = board.end(box, row)
            {
              if end != old
              {
                session.connect(source,
                                to: end,
                                movedFrom: old)
              }
            }
            else
            {
              session.declare(property(for: kind, loose),
                              isInput: false,
                              wiredTo: loose)
            }
          case let .end(end, kind):
            if let source = board.source(box, row) { session.connect(source, to: end) }
            else
            {
              session.declare(property(for: kind, loose),
                              isInput: true,
                              wiredTo: loose)
            }
        }
      }

      /// A property named after the socket that asked for it.
      private func property(for kind: Nodes.Kind,
                            _ loose: Nodes.Loose) -> Nodes.Socket
      {
        let from: Nodes.Socket? = switch loose
        {
          case let .source(.node(path, name), _): session.shown?.node(path)?.outputs.first { $0.name == name }
          case let .source(.inlet(name), _): session.shown?.inlets.first { $0.socket.name == name }?.socket
          case let .end(end, _): session.shown?.plug(at: end)?.socket
        }
        return from ?? Nodes.Socket(name: kind.rawValue,
                                    title: kind.rawValue.capitalized,
                                    kind: kind)
      }

      override func otherMouseDown(with event: NSEvent)
      {
        mouse = convert(event.locationInWindow, from: nil)
        if case .carry = modal { return }

        modal = .pan(last: mouse)
      }

      override func otherMouseDragged(with event: NSEvent)
      {
        mouse = convert(event.locationInWindow, from: nil)
        follow()
      }

      override func otherMouseUp(with _: NSEvent)
      {
        if case .pan = modal { modal = nil }
      }

      override func rightMouseDown(with event: NSEvent)
      {
        mouse = convert(event.locationInWindow, from: nil)
        if modal != nil { return cancel() }

        if let box = board.box(at: onBoard(mouse)), case let .node(path) = box.item, !session.picked.contains(path)
        {
          session.picked = [path]
        }
        showMenu()
      }

      // MARK: numbers

      private func drag(_ scrub: Scrub,
                        isFine: Bool)
      {
        var scrub = scrub
        let gone = mouse.x - scrub.from.x
        guard scrub.moved || abs(gone) > 3 else { return }

        let starts = !scrub.moved
        scrub.moved = true
        modal = .scrub(scrub)

        let before = scrub.socket.kind.parts > 1 ? scrub.value.vector[scrub.component] : scrub.value.number
        let span = scrub.socket.range.map { $0.upperBound - $0.lowerBound } ?? max(abs(before), 1) * 2
        let whole = scrub.socket.kind == .whole
        var value = before + gone * (whole ? max(span / 300, 0.05) : span / 300) * (isFine ? 0.1 : 1)
        if whole { value = value.rounded() }
        if let range = scrub.socket.range { value = value.clamped(to: range) }

        session.drag(scrub.end,
                     scrub.socket.kind,
                     literal(scrub, value),
                     starts: starts)
      }

      private func literal(_ scrub: Scrub,
                           _ value: Double) -> Nodes.Literal
      {
        guard scrub.socket.kind.parts > 1 else { return .number(value) }

        var vector = scrub.value.vector
        vector[scrub.component] = value
        return .vector(vector)
      }

      private func startTyping(_ scrub: Scrub)
      {
        guard let box = board[.node(scrub.end.path)],
              let row = box.rows.first(where: { $0.isInput && $0.socket.name == scrub.socket.name }) else { return }

        var field = box.field(row)
        var text = Nodes.text(scrub.value.number)
        let parts = scrub.socket.kind.parts
        if parts > 1
        {
          let width = field.width / Double(parts)
          field = CGRect(x: field.minX + width * Double(scrub.component),
                         y: field.minY,
                         width: width,
                         height: field.height)
          text = Nodes.text(scrub.value.vector[scrub.component])
        }

        startTyping(text, in: field)
        { [weak self] typed in
          guard let self,
                let value = NumberField.parse(typed,
                                              in: scrub.socket.range ?? -1e9 ... 1e9) else { return }

          session.set(scrub.end, scrub.socket.kind, literal(scrub, scrub.socket.kind == .whole ? value.rounded() : value))
        }
      }

      private func startTyping(_ text: String,
                               in field: CGRect,
                               _ done: @escaping (String) -> Void)
      {
        entry.open(text,
                   in: self,
                   at: onScreen(field),
                   size: 11 * zoom,
                   done)
      }

      func startRenaming(_ box: Board.Box)
      {
        guard case let .node(path) = box.item else { return }

        startTyping(box.title, in: box.header) { [session] in session.rename(path, $0) }
      }

      // MARK: keys

      private func handle(_ event: NSEvent) -> Bool
      {
        switch event.type
        {
          case .mouseMoved:
            guard event.window === window else { return false }

            moved(event)
            return false
          case .scrollWheel:
            guard isInside, !MenuPanel.isOpen else { return false }

            scroll(event)
            return true
          case .magnify:
            guard isInside else { return false }

            zoom(by: 1 + event.magnification, around: mouse)
            return true
          case .keyDown:
            guard !GameSession.takesInput,
                  !MenuPanel.isOpen,
                  isInside,
                  !(window?.firstResponder is NSText) else { return false }

            return key(event)
          default: return false
        }
      }

      private func moved(_ event: NSEvent)
      {
        mouse = convert(event.locationInWindow, from: nil)
        if case .carry = modal { return follow() }
        offerKey()
        guard modal == nil, bounds.contains(mouse) else { return }

        let found = board.socket(at: onBoard(mouse),
                                 within: 9).map { ($0.box.item, $0.row.socket.name, $0.row.isInput) }
        guard found?.0 != hot?.item
          || found?.1 != hot?.socket
          || found?.2 != hot?.isInput else { return }

        hot = found.map { (item: $0.0, socket: $0.1, isInput: $0.2) }
        toolTip = hot.flatMap { tip($0) }
        needsDisplay = true
      }

      private func tip(_ hot: (item: Board.Item, socket: String, isInput: Bool)) -> String?
      {
        guard let box = board[hot.item],
              let row = box.rows.first(where: { $0.socket.name == hot.socket && $0.isInput == hot.isInput }) else { return nil }

        return row.socket.name.isEmpty ? "Drop a wire here for a new one" : "\(row.socket.title), a \(row.socket.kind.rawValue)"
      }

      /// A wheel zooms about the pointer, and two fingers move the view unless command is held.
      private func scroll(_ event: NSEvent)
      {
        mouse = convert(event.locationInWindow, from: nil)
        let dx = Double(event.scrollingDeltaX)
        let dy = Double(event.scrollingDeltaY)
        let zooms = event.modifierFlags.contains(.command) || event.modifierFlags.contains(.control)

        if event.hasPreciseScrollingDeltas, !zooms { pan(by: CGPoint(x: dx, y: dy)) }
        else { zoom(by: pow(1.005, event.hasPreciseScrollingDeltas ? dy : dy * 10), around: mouse) }
      }

      private func key(_ event: NSEvent) -> Bool
      {
        let flags = event.modifierFlags.intersection([.shift, .command, .option, .control])
        switch Int(event.keyCode)
        {
          case 53:
            guard modal != nil else { return false }

            cancel()
            return true
          case 48:
            turnTab()
            return true
          case 51,
               117:
            session.remove(healing: flags.contains(.command))
            return true
          case 115:
            frame(board.bounds())
            return true
          case 120:
            renamePicked()
            return true
          default:
            return command((event.charactersIgnoringModifiers ?? "").lowercased(), flags)
        }
      }

      private func command(_ char: String,
                           _ flags: NSEvent.ModifierFlags) -> Bool
      {
        switch (char, flags)
        {
          case ("a", .shift): showAdd()
          case ("a", []): session.picked = Set(session.shown?.nodes.map(\.path) ?? [])
          case ("a", .option): session.picked = []
          case ("t", []): session.tidy()
          case ("x", []): session.remove()
          case ("x", .control): session.remove(healing: true)
          case ("d", .shift): duplicate()
          case ("m", []): session.toggleMuted()
          case ("g", []): carryPicked()
          case ("g", .command),
               ("g", .control): session.group()
          case ("g", [.command, .option]),
               ("g", [.control, .option]): session.ungroup()
          case ("f", []),
               (".", []): frame(board.bounds(of: session.picked.isEmpty ? nil : session.picked))
          default: return false
        }
        return true
      }

      /// The value under the pointer, when it is one that can be keyed.
      var keyable: (end: Nodes.End, plug: Nodes.Plug)?
      {
        let p = onBoard(mouse)
        guard bounds.contains(mouse),
              let box = board.box(at: p),
              let row = box.rows.first(where: { $0.showsValue && box.field($0).contains(p) }),
              let end = board.end(box, row),
              let plug = row.plug else { return nil }

        return (end, plug)
      }

      /// Offers the value under the pointer to the I key, the way the number fields offer theirs.
      private func offerKey()
      {
        let now = modal == nil && isInside ? keyable?.end.target : nil
        guard now != offered else { return }

        if now != nil || Keyframes.hovered == offered { Keyframes.hovered = now }
        offered = now
      }

      /// Goes into the picked node, or back out when none can be gone into.
      func turnTab()
      {
        if let node = session.active, node.inside != nil { session.enter(node.path) }
        else { session.leave() }
      }

      func renamePicked()
      {
        if let path = session.active?.path, let box = board[.node(path)] { startRenaming(box) }
      }

      func duplicate()
      {
        session.duplicate { [weak self] _, made in self?.carry(made) }
      }

      /// Moves the picked nodes with the pointer until it clicks.
      private func carryPicked()
      {
        guard !session.picked.isEmpty else { return }

        layout?.checkpoint("Move Nodes")
        carry(Array(session.picked))
      }

      func carry(_ paths: [String])
      {
        let places = session.shown?.nodes.filter { paths.contains($0.path) } ?? []
        guard !places.isEmpty else { return }

        modal = .carry(from: onBoard(mouse),
                       places: Dictionary(uniqueKeysWithValues: places.map { ($0.path, $0.place) }))
      }

      /// Gives up on what the pointer is in the middle of and puts things back.
      private func cancel()
      {
        let given = modal
        modal = nil
        hot = nil
        switch given
        {
          case .carry: session.cancelEdit()
          case let .scrub(scrub) where scrub.moved: session.cancelEdit()
          default: adopt()
        }
      }
    }

    /// The field a name or a number is typed into, laid over the canvas.
    final class NodeEntryField: NSTextField, NSTextFieldDelegate
    {
      private var done: ((String) -> Void)?

      init()
      {
        super.init(frame: .zero)
        isBordered = false
        focusRingType = .none
        drawsBackground = true
        backgroundColor = NSColor(white: 0.1, alpha: 1)
        textColor = NSColor(white: 0.95, alpha: 1)
        cell?.usesSingleLineMode = true
        cell?.isScrollable = true
        delegate = self
      }

      @available(*, unavailable)
      required init?(coder _: NSCoder)
      {
        fatalError("init(coder:) is not supported")
      }

      func open(_ text: String,
                in view: NSView,
                at frame: CGRect,
                size: Double,
                _ done: @escaping (String) -> Void)
      {
        close()
        self.done = done
        stringValue = text
        font = .systemFont(ofSize: max(size, 9))
        self.frame = frame
        view.addSubview(self)
        view.window?.makeFirstResponder(self)
        currentEditor()?.selectAll(nil)
      }

      /// Takes the field away without using what was typed.
      func close()
      {
        done = nil
        if superview != nil { removeFromSuperview() }
      }

      func control(_: NSControl,
                   textView _: NSTextView,
                   doCommandBy selector: Selector) -> Bool
      {
        guard selector == #selector(cancelOperation(_:)) else { return false }

        close()
        return true
      }

      func controlTextDidEndEditing(_: Notification)
      {
        let finish = done
        let text = stringValue
        close()
        finish?(text)
      }
    }
  }

  extension CGRect
  {
    /// The rectangle between two corners.
    init(corner a: CGPoint,
         _ b: CGPoint)
    {
      self.init(x: min(a.x, b.x),
                y: min(a.y, b.y),
                width: abs(a.x - b.x),
                height: abs(a.y - b.y))
    }
  }
#endif
