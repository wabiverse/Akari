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
#if os(macOS)
  import AppKit
  import AppKitBackend
#endif

#if os(macOS)
  extension Kraken
  {
    /// The tools of the sequence editor that change its strips, which go in the header beside the playback controls.
    @MainActor
    struct SequenceStripTools: View
    {
      let layout: Layout

      @State private var session: SequenceSession

      init(layout: Layout)
      {
        self.layout = layout
        _session = State(wrappedValue: layout.sequencing)
      }

      var body: some View
      {
        HStack(spacing: 1)
        {
          TransportButton("plus", name: "Add Strip") { SequenceTracksView.shown?.showAddMenu() }
          TransportButton("scissors",
                          name: "Split Strips") { session.split(at: layout.hydra.currentTimeCode.rounded()) }
        }
        .cornerRadius(4)

        if session.timelines.count > 1
        {
          Dropdown(options: session.timelines.map(title),
                   selection: Binding(get: { session.timeline.map { title($0.path) } },
                                      set: { shown in
                                        guard let path = session.timelines.first(where: { title($0) == shown })
                                        else { return }

                                        session.open(path)
                                      }))
                                      .environment(\.controlWidth, 130)
        }
      }

      private func title(_ path: String) -> String
      {
        Kraken.Animation.title(of: path, besides: session.timelines)
      }
    }

    /// The tools of the sequence editor that frame its strips.
    @MainActor
    struct SequenceZoomTools: View
    {
      var body: some View
      {
        HStack(spacing: 1)
        {
          TransportButton("minus.magnifyingglass",
                          name: "Zoom Out") { SequenceTracksView.shown?.zoom(by: 1.25) }
          TransportButton("arrow.left.and.right", name: "Fit") { SequenceTracksView.shown?.fit() }
          TransportButton("plus.magnifyingglass", name: "Zoom In") { SequenceTracksView.shown?.zoom(by: 0.8) }
        }
        .cornerRadius(4)
      }
    }

    struct NativeSequenceTracks: NSViewRepresentable
    {
      let layout: Layout
      let timeline: Timeline
      let start: () -> Int
      let end: () -> Int

      func makeNSView(context _: Context) -> SequenceTracksView
      {
        SequenceTracksView(layout: layout, timeline: timeline)
      }

      func updateNSView(_ view: SequenceTracksView,
                        context _: Context)
      {
        view.range = (start(), max(end(), start()))
      }

      func sizeThatFits(_ proposal: ProposedViewSize,
                        nsView _: SequenceTracksView,
                        context _: Context) -> ViewSize
      {
        ViewSize(proposal.width ?? 600, proposal.height ?? Double(SequenceTracksView.height))
      }
    }

    /// The tracks of a timeline down the side, with their strips along the frames. Strips are dragged to move them and by
    /// their ends to stretch them, and the shortcuts work under the cursor.
    final class SequenceTracksView: NSView
    {
      static let height: CGFloat = 240
      static let nameWidth: CGFloat = 210
      static let rulerHeight: CGFloat = 20
      static let rowHeight: CGFloat = 32

      /// The view the bar's buttons act on.
      private(set) weak static var shown: SequenceTracksView?

      /// One layer of a track.
      struct Row: Equatable
      {
        var track: Int
        var layer: Int
      }

      /// The part of a strip that is under the pointer.
      enum Part
      {
        case body
        case start
        case end
        case fadeIn
        case fadeOut
      }

      private enum Modal
      {
        /// Moving strips with g or by dragging them, onto other layers of their track too. `copies` is set for shift d.
        case move(from: NSPoint, copies: Bool, drags: Bool)
        /// Changing where strips start or end. `trims` keeps their speed.
        case resize(part: Part, from: NSPoint, trims: Bool)
        /// Stretching strips around the playhead with s.
        case scale(from: NSPoint)
        case scrub
        case pan(last: NSPoint)
      }

      private weak var layout: Layout?
      private weak var timeline: Timeline?

      var range = (1, 250)
      {
        didSet { if visible == nil { fit() } }
      }

      /// The frames in view, or nil to show the scene's range.
      private var visible: (lo: Double, hi: Double)?
      private var scroll: CGFloat = 0
      private var modal: Modal?
      {
        didSet { Cursors.show(cursor(at: mouse), over: self) }
      }

      private var mouse = NSPoint.zero
      private var hoveredPart: Part?
      private var drawn = (serial: -1, revision: -1, frame: -1.0)
      private var monitor: Any?
      private let ticker = Ticker()
      private let playhead = DopeSheetView.PlayheadView()

      init(layout: Layout,
           timeline: Timeline)
      {
        self.layout = layout
        self.timeline = timeline
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        addSubview(playhead)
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

      override func viewDidMoveToWindow()
      {
        super.viewDidMoveToWindow()
        ticker.run(window != nil) { [weak self] in self?.poll() }
        if window != nil { Self.shown = self }
        if window != nil, monitor == nil
        {
          monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .scrollWheel, .mouseMoved])
          { [weak self] event in
            let consumed = MainActor.assumeIsolated { self?.handle(event) ?? false }
            return consumed ? nil : event
          }
        }
        else if window == nil, let monitor
        {
          NSEvent.removeMonitor(monitor)
          self.monitor = nil
        }
      }

      // MARK: data

      private var session: SequenceSession?
      {
        layout?.sequencing
      }

      private var tracks: [Sequencing.Track]
      {
        session?.tracks ?? []
      }

      private var time: Double
      {
        layout?.hydra.currentTimeCode ?? 0
      }

      /// The layers of every track from the top, the highest layer of a track first since it lies over the others. While
      /// strips move, each track shows one more layer to put them on.
      private var rows: [Row]
      {
        var spare = 0
        if case .move = modal { spare = 1 }
        return tracks.indices.flatMap
        { track in
          (0 ..< tracks[track].layers + spare).reversed().map { Row(track: track, layer: $0) }
        }
      }

      /// Whether strips are being moved or stretched, so the status bar shows how to confirm or cancel.
      var transforming: Bool
      {
        switch modal
        {
          case .move,
               .resize,
               .scale: true
          default: false
        }
      }

      /// Reads the timeline again when the scene changes, and draws when what it shows has changed.
      private func poll()
      {
        guard let layout, let session else { return }

        let revision = layout.keyframes.revision &+ layout.sceneRevision
        if revision != drawn.revision
        {
          drawn.revision = revision
          session.reload()
        }
        if session.serial != drawn.serial
        {
          let first = drawn.serial <= 0
          drawn.serial = session.serial
          if first { fit() }
          needsDisplay = true
        }
        if time != drawn.frame
        {
          drawn.frame = time
          placePlayhead()
        }
      }

      // MARK: geometry

      private var frames: (lo: Double, hi: Double)
      {
        visible ?? (Double(range.0), Double(range.1))
      }

      private var pixelsPerFrame: CGFloat
      {
        (bounds.width - Self.nameWidth) / CGFloat(max(frames.hi - frames.lo, 1e-3))
      }

      private func x(_ frame: Double) -> CGFloat
      {
        Self.nameWidth + CGFloat(frame - frames.lo) * pixelsPerFrame
      }

      private func frame(at x: CGFloat) -> Double
      {
        frames.lo + Double((x - Self.nameWidth) / max(pixelsPerFrame, 1e-6))
      }

      private func y(_ row: Int) -> CGFloat
      {
        Self.rulerHeight + CGFloat(row) * Self.rowHeight - scroll
      }

      private func row(at point: NSPoint) -> Row?
      {
        guard point.y >= Self.rulerHeight else { return nil }

        let row = Int(floor((point.y - Self.rulerHeight + scroll) / Self.rowHeight))
        return rows.indices.contains(row) ? rows[row] : nil
      }

      private func rect(of strip: Sequencing.Strip,
                        on track: Int) -> NSRect?
      {
        guard let row = rows.firstIndex(of: Row(track: track, layer: strip.time.track)) else { return nil }

        let left = x(strip.time.span.start)
        return NSRect(x: left,
                      y: y(row) + 3,
                      width: max(x(strip.time.span.end) - left, 3),
                      height: Self.rowHeight - 6)
      }

      /// Returns the strip under a point, the one that starts last where two cross over.
      private func strip(at point: NSPoint) -> (pick: SequenceSession.Pick, part: Part)?
      {
        guard point.x > Self.nameWidth, let row = row(at: point) else { return nil }

        let track = tracks[row.track]
        let here = track.strips.filter { $0.time.track == row.layer }.sorted { $0.time.span.start > $1.time.span.start }
        for strip in here
        {
          guard let rect = rect(of: strip,
                                on: row.track),
            rect.insetBy(dx: -4,
                         dy: 0).contains(point) else { continue }

          return (SequenceSession.Pick(track: track.path, strip: strip.id),
                  part(of: strip,
                       in: rect,
                       at: point))
        }
        return nil
      }

      private func part(of strip: Sequencing.Strip,
                        in rect: NSRect,
                        at point: NSPoint) -> Part
      {
        let grip = min(rect.width / 4, 7)
        // The fades have their handles along the top edge of a picked strip.
        if point.y < rect.minY + 8, session?.active?.strip == strip.id
        {
          if abs(point.x - x(strip.time.fadeInEnd ?? strip.time.span.start) - 10) <= 6 { return .fadeIn }
          if abs(point.x - x(strip.time.fadeOutStart ?? strip.time.span.end) + 10) <= 6 { return .fadeOut }
        }
        if point.x < rect.minX + grip { return .start }
        if point.x > rect.maxX - grip { return .end }
        return .body
      }

      /// Where frames and strips sit in the view, for scripts that point at them.
      var geometry: (zero: CGFloat, perFrame: CGFloat, strips: [(name: String, rect: NSRect)])
      {
        let strips = tracks.indices.flatMap
        { track in
          tracks[track].strips.compactMap
          { strip in
            rect(of: strip, on: track).map { (name: tracks[track].name + "/" + strip.id, rect: $0) }
          }
        }
        return (x(0), pixelsPerFrame, strips)
      }

      func fit()
      {
        let span = session?.timeline?.span ?? Akari.Time.Interval(start: Double(range.0),
                                                                  end: Double(range.1))
        let pad = max(span.duration * 0.04, 2)
        visible = (span.start - pad, span.end + pad)
        scroll = 0
        needsDisplay = true
      }

      func zoom(by factor: Double)
      {
        zoom(by: factor, about: (frames.lo + frames.hi) / 2)
      }

      private func zoom(by factor: Double,
                        about pivot: Double)
      {
        let lo = pivot - (pivot - frames.lo) * factor
        let hi = pivot + (frames.hi - pivot) * factor
        guard hi - lo > 4, hi - lo < 1e6 else { return }

        visible = (lo, hi)
        needsDisplay = true
      }

      private func pan(by distance: NSPoint)
      {
        let gone = Double(distance.x / max(pixelsPerFrame, 1e-6))
        visible = (frames.lo - gone, frames.hi - gone)
        scroll(by: -distance.y)
      }

      private func scroll(by distance: CGFloat)
      {
        let most = CGFloat(rows.count) * Self.rowHeight + Self.rulerHeight - bounds.height
        scroll = min(max(scroll + distance, 0), max(most, 0))
        needsDisplay = true
      }

      private var inside: Bool
      {
        guard let window, !isHiddenOrHasHiddenAncestor else { return false }

        return bounds.contains(convert(window.convertPoint(fromScreen: Kraken.Pointer.location), from: nil))
      }

      // MARK: mouse

      override func mouseDown(with event: NSEvent)
      {
        let point = convert(event.locationInWindow, from: nil)
        mouse = point
        Self.shown = self
        if commit() { return }

        let flags = event.modifierFlags
        if point.x <= Self.nameWidth
        {
          if let row = row(at: point) { layout?.select([tracks[row.track].target]) }
          return
        }
        guard point.y >= Self.rulerHeight, let hit = strip(at: point)
        else
        {
          if flags.contains(.option), point.y >= Self.rulerHeight
          {
            modal = .pan(last: point)
            return
          }

          // A click beside the strips moves the playhead, and lets go of them.
          if point.y >= Self.rulerHeight { session?.pick(nil, extend: flags.contains(.shift)) }
          modal = .scrub
          scrub(point)
          return
        }

        press(hit, at: point, flags)
        needsDisplay = true
      }

      private func press(_ hit: (pick: SequenceSession.Pick, part: Part),
                         at point: NSPoint,
                         _ flags: NSEvent.ModifierFlags)
      {
        let isPicked = session?.picked.contains(hit.pick) == true
        if flags.contains(.shift) || !isPicked { session?.pick(hit.pick, extend: flags.contains(.shift)) }
        session?.active = hit.pick
        guard session?.picked.contains(hit.pick) == true else { return }

        modal = hit.part == .body
          ? .move(from: point,
                  copies: flags.contains(.option),
                  drags: true)
          : .resize(part: hit.part,
                    from: point,
                    trims: flags.contains(.option))
      }

      override func mouseDragged(with event: NSEvent)
      {
        let point = convert(event.locationInWindow, from: nil)
        switch modal
        {
          case .scrub: scrub(point)
          case let .pan(last):
            pan(by: NSPoint(x: point.x - last.x, y: point.y - last.y))
            modal = .pan(last: point)
          default: break
        }
        mouse = point
        needsDisplay = true
      }

      override func mouseUp(with event: NSEvent)
      {
        mouse = convert(event.locationInWindow, from: nil)
        switch modal
        {
          case .move(_, _, drags: true),
               .resize: _ = commit()
          case .scrub,
               .pan: modal = nil
          default: break
        }
        needsDisplay = true
      }

      override func rightMouseDown(with event: NSEvent)
      {
        if modal != nil
        {
          cancel()
          return
        }

        let point = convert(event.locationInWindow, from: nil)
        mouse = point
        if let hit = strip(at: point)
        {
          if session?.picked.contains(hit.pick) != true { session?.pick(hit.pick) }
          MenuPanel.show(MenuEntry.menu(stripEntries()),
                         at: point,
                         in: self)
        }
        else
        {
          let track = row(at: point).map { tracks[$0.track] }
          MenuPanel.show(MenuEntry.menu(track.map(trackEntries) ?? addEntries()),
                         at: point,
                         in: self)
        }
      }

      override func otherMouseDown(with event: NSEvent)
      {
        modal = .pan(last: convert(event.locationInWindow, from: nil))
      }

      override func otherMouseDragged(with event: NSEvent)
      {
        mouseDragged(with: event)
      }

      override func otherMouseUp(with _: NSEvent)
      {
        if case .pan = modal { modal = nil }
      }

      private func scrub(_ point: NSPoint)
      {
        timeline?.seek(to: Int(frame(at: point.x).rounded()))
      }

      private func cursor(at point: NSPoint) -> NSCursor
      {
        switch modal
        {
          case .move: return Cursors.move
          case .resize,
               .scale: return Cursors.slide
          case .pan: return Cursors.move
          case .scrub: return .arrow
          case nil: break
        }
        guard let part = strip(at: point)?.part, part != .body else { return .arrow }

        return Cursors.slide
      }

      // MARK: moving and stretching

      private func framesMoved(from point: NSPoint) -> Double
      {
        Double(((mouse.x - point.x) / max(pixelsPerFrame, 1e-6)).rounded())
      }

      /// Returns the tracks as they are once the move or stretch under way is confirmed.
      private func edited(_ modal: Modal) -> [Sequencing.Track]
      {
        guard let session else { return [] }

        return tracks.map
        { track in
          var track = track
          for strip in track.strips where session.picked.contains(.init(track: track.path, strip: strip.id))
          {
            switch modal
            {
              case let .move(from, copies, _):
                var moved = strip
                moved.time = strip.time.moved(by: framesMoved(from: from))
                moved.time.track = max(strip.time.track + layersMoved(from: from), 0)
                if copies { moved.time.name = track.freshName(strip.clipName) }
                track[moved.id] = moved
              case let .resize(part, from, trims):
                track[strip.id]?.time = resized(strip.time,
                                                part,
                                                by: framesMoved(from: from),
                                                trims: trims)
              case let .scale(from):
                let pivot = time
                let factor = scaleFactor(from: from)
                let span = strip.time.span
                track[strip.id]?.time = strip.time.stretched(to: Akari.Time.Interval(
                  start: (pivot + (span.start - pivot) * factor).rounded(),
                  end: (pivot + (span.end - pivot) * factor).rounded()
                ))
              case .scrub,
                   .pan: break
            }
          }
          return track
        }
      }

      private func resized(_ strip: Akari.Time.Strip,
                           _ part: Part,
                           by frames: Double,
                           trims: Bool) -> Akari.Time.Strip
      {
        var strip = strip
        var span = strip.span
        switch part
        {
          case .body: return strip
          case .fadeIn:
            let end = span.clamped((strip.fadeInEnd ?? span.start) + frames)
            strip.fadeInEnd = end > span.start ? end : nil
            return strip
          case .fadeOut:
            let start = span.clamped((strip.fadeOutStart ?? span.end) + frames)
            strip.fadeOutStart = start < span.end ? start : nil
            return strip
          case .start: span.start = min(span.start + frames, span.end - Akari.Time.Strip.shortest)
          case .end: span.end = max(span.end + frames, span.start + Akari.Time.Strip.shortest)
        }
        return trims ? strip.trimmed(to: span) : strip.stretched(to: span)
      }

      /// Returns how many layers up the pointer has gone.
      private func layersMoved(from point: NSPoint) -> Int
      {
        Int(((point.y - mouse.y) / Self.rowHeight).rounded())
      }

      private func scaleFactor(from point: NSPoint) -> Double
      {
        let pivot = x(time)
        guard abs(point.x - pivot) > 1 else { return 1 }

        return max(Double((mouse.x - pivot) / (point.x - pivot)), 0.01)
      }

      /// Confirms the move or stretch under way. Returns false when there is none.
      private func commit() -> Bool
      {
        guard let modal, transforming else { return false }

        let before = tracks
        let after = edited(modal)
        self.modal = nil
        needsDisplay = true
        let changed = zip(before, after).filter { $0 != $1 }.map(\.1)
        guard !changed.isEmpty else { return true }

        var title = "Stretch Strips"
        switch modal
        {
          case .move(_, copies: true, _): title = "Duplicate Strips"
          case .move: title = "Move Strips"
          case .resize(.fadeIn, _, _),
               .resize(.fadeOut, _, _): title = "Fade Strips"
          case .resize(_, _, trims: true): title = "Trim Strips"
          default: break
        }
        let made = zip(before, changed.isEmpty ? [] : after).flatMap
        { old, new in
          let held = Set(old.strips.map(\.id))
          return new.strips.filter { !held.contains($0.id) }.map
          {
            SequenceSession.Pick(track: new.path,
                                 strip: $0.id)
          }
        }
        session?.write(title, changed)
        if !made.isEmpty
        {
          session?.picked = Set(made)
          session?.active = made.first
        }
        return true
      }

      private func cancel()
      {
        modal = nil
        needsDisplay = true
      }

      // MARK: keys

      private func handle(_ event: NSEvent) -> Bool
      {
        switch event.type
        {
          case .mouseMoved:
            guard event.window == window, inside || modal != nil else { return false }

            mouse = convert(event.locationInWindow, from: nil)
            if modal != nil
            {
              needsDisplay = true
            }
            else
            {
              Cursors.show(cursor(at: mouse), over: self)
            }
            return false
          case .scrollWheel:
            guard event.window == window, inside else { return false }

            wheel(event)
            return true
          case .keyDown:
            // A running game takes every key, even with the pointer over the tracks.
            guard event.window == window,
                  !Kraken.GameSession.takesInput,
                  inside || transforming,
                  !(window?.firstResponder is NSText) else { return false }

            return handleKey(event)
          default:
            return false
        }
      }

      private func wheel(_ event: NSEvent)
      {
        let flags = event.modifierFlags
        let scale: CGFloat = event.hasPreciseScrollingDeltas ? 1 : 10
        let dx = event.scrollingDeltaX * scale
        let dy = event.scrollingDeltaY * scale
        if flags.contains(.shift)
        {
          scroll(by: -(dy == 0 ? dx : dy))
        }
        else if flags.contains(.control)
          || flags.contains(.command)
          || abs(dx) > abs(dy)
        {
          pan(by: NSPoint(x: abs(dx) > abs(dy) ? dx : dy, y: 0))
        }
        else
        {
          zoom(by: pow(0.995, Double(dy)), about: frame(at: mouse.x))
        }
      }

      private func handleKey(_ event: NSEvent) -> Bool
      {
        guard let session else { return false }

        let flags = event.modifierFlags
        let code = Int(event.keyCode)
        if transforming
        {
          if code == 53 { cancel() } else if code == 36 || code == 76 { _ = commit() }
          return true
        }

        let picks = !session.picked.isEmpty
        switch (code, (event.charactersIgnoringModifiers ?? "").lowercased())
        {
          case (_, "a") where flags.contains(.shift):
            MenuPanel.show(MenuEntry.menu(addEntries()),
                           at: mouse,
                           in: self)
          case (_, "a") where flags.contains(.option): session.pick(nil)
          case (_, "a"):
            session.picked = Set(tracks.flatMap
            { track in
              track.strips.map { SequenceSession.Pick(track: track.path, strip: $0.id) }
            })
          case (_, "g") where picks:
            modal = .move(from: mouse,
                          copies: false,
                          drags: false)
          case (_, "d") where flags.contains(.shift) && picks:
            modal = .move(from: mouse,
                          copies: true,
                          drags: false)
          case (_, "s") where picks: modal = .scale(from: mouse)
          case (_, "k"): session.split(at: time.rounded())
          case (_, "r") where picks: session.change("Reverse Strips") { $0.time = $0.time.reversed() }
          case (_, "x") where picks,
               (51, _) where picks,
               (117, _) where picks: session.remove()
          case (115, _): fit()
          default: return false
        }
        needsDisplay = true
        return true
      }

      // MARK: menus

      private func stripEntries() -> [MenuEntry]
      {
        guard let session else { return [] }

        let frame = time.rounded()
        return [
          MenuEntry("Split at Playhead", "k") { session.split(at: frame) },
          MenuEntry("Duplicate", "d", .shift)
          { [weak self] in
            guard let self else { return }

            modal = .move(from: mouse,
                          copies: true,
                          drags: false)
          },
          MenuEntry("Reverse", "r") { session.change("Reverse Strips") { $0.time = $0.time.reversed() } },
          .separator,
          MenuEntry("Reset Speed")
          {
            session.change("Reset Speed")
            { strip in
              let time = strip.time
              let length = abs(time.clipEnd - time.clipStart) * time.loops
              strip.time = time.stretched(to: Akari.Time.Interval(start: time.span.start,
                                                                  end: time.span.start + length))
              strip.time.warp = nil
            }
          },
          MenuEntry("Clear Fades")
          {
            session.change("Clear Fades")
            {
              $0.time.fadeInEnd = nil
              $0.time.fadeOutStart = nil
            }
          },
          .separator,
          MenuEntry("Delete", "x") { session.remove() },
        ]
      }

      private func trackEntries(_ track: Sequencing.Track) -> [MenuEntry]
      {
        guard let session else { return [] }

        var hold = MenuEntry("Hold Last Pose in Gaps") { session.setGap(.hold, of: track.path) }
        hold.checked = track.gap == .hold
        var rest = MenuEntry("Rest in Gaps") { session.setGap(.rest, of: track.path) }
        rest.checked = track.gap == .rest
        return [
          .submenu("Add Strip", addEntries(to: track.target)),
          .separator,
          hold,
          rest,
          .separator,
          MenuEntry("Delete Track") { session.removeTrack(track.path) },
        ]
      }

      /// The clips that can go on the timeline, for the selection first and then for every track.
      /// Opens the menu of what can go on the timeline under the button that asks for it.
      func showAddMenu()
      {
        guard let window else { return }

        MenuPanel.show(MenuEntry.menu(addEntries()),
                       at: convert(Kraken.Pointer.location(in: window), from: nil),
                       in: self)
      }

      func addEntries() -> [MenuEntry]
      {
        let timeline = MenuEntry("New Timeline") { [weak self] in self?.session?.addTimeline() }
        return clipEntries() + [
          .separator,
          timeline,
        ]
      }

      private func clipEntries() -> [MenuEntry]
      {
        guard let layout else { return [] }

        let selected = (layout.active ?? layout.selection.first).map { layout.inspector.character?.root ?? $0 }
        let targets = (selected.map { [$0] } ?? []) + tracks.map(\.target).filter { $0 != selected }
        guard !targets.isEmpty else { return [.header("Select a character or an object")] }
        guard targets.count > 1 else { return addEntries(to: targets[0]) }

        return targets.map { .submenu(Kraken.Animation.title(of: $0, besides: targets), addEntries(to: $0)) }
      }

      private func addEntries(to target: String) -> [MenuEntry]
      {
        guard let layout, let session else { return [] }

        let at = time.rounded()
        let clips = clips(for: target)
        var entries = clips.map
        { clip in
          MenuEntry(clip.name) { session.add(clip.path, to: target, at: at) }
        }
        if layout.inspector.character?.root != target, !tracks.contains(where: { $0.target == target && $0.isCharacter })
        {
          if !entries.isEmpty { entries.append(.separator) }
          entries.append(MenuEntry("Its Own Keys") { session.add(nil, to: target, at: at) })
        }
        return entries.isEmpty ? [.header("No clips yet")] : entries
      }

      /// The clips read for each target when the timeline last changed.
      private func clips(for target: String) -> [Sequencing.Source]
      {
        guard let layout else { return [] }
        if let character = layout.inspector.character, character.root == target
        {
          let motions = Set(tracks.map(\.path))
          return character.clips
            .filter { $0.keys > 0 && !motions.contains($0.path) && !$0.path.hasSuffix("/" + Posing.animationName) }
            .map { Sequencing.Source(path: $0.path, start: $0.start, end: $0.end) }
        }
        return session?.sources[target] ?? session?.media ?? []
      }

      // MARK: drawing

      private static let background = NSColor(white: 0.157, alpha: 1)
      private static let nameBackground = NSColor(white: 0.19, alpha: 1)
      private static let trackRow = NSColor(white: 0.23, alpha: 1)
      private static let line = NSColor(white: 0.12, alpha: 1)
      private static let grid = NSColor(white: 0.22, alpha: 1)
      private static let outside = NSColor(white: 0, alpha: 0.18)
      private static let over = NSColor(srgbRed: 0.278, green: 0.447, blue: 0.702, alpha: 1)
      private static let add = NSColor(srgbRed: 0.31, green: 0.55, blue: 0.42, alpha: 1)
      private static let picked = NSColor(srgbRed: 1, green: 0.62, blue: 0.2, alpha: 1)

      private static let title: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 10, weight: .semibold),
        .foregroundColor: NSColor(white: 0.9, alpha: 1),
      ]
      private static let small: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 9),
        .foregroundColor: NSColor(white: 0.6, alpha: 1),
      ]
      private static let numbers: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 10),
        .foregroundColor: NSColor(white: 0.7, alpha: 1),
      ]

      override func draw(_: NSRect)
      {
        Self.background.setFill()
        bounds.fill()

        let shown = modal.map { transforming ? edited($0) : tracks } ?? tracks
        drawRows()
        drawFrames()
        for (i, track) in shown.enumerated()
        {
          for strip in track.strips.sorted(by: { $0.time.span.start < $1.time.span.start })
          {
            draw(strip,
                 of: track,
                 at: i)
          }
          for transition in track.sequence.transitions
          {
            draw(transition, at: i)
          }
        }
        drawNames()
        if tracks.isEmpty { drawHint() }
        placePlayhead()
        drawStatus()
      }

      private func drawRows()
      {
        for (i, row) in rows.enumerated()
        {
          let band = NSRect(x: 0,
                            y: y(i),
                            width: bounds.width,
                            height: Self.rowHeight)
          (row.track % 2 == 0 ? NSColor(white: 1, alpha: 0.03) : .clear).setFill()
          band.fill(using: .sourceOver)
          Self.line.setFill()
          NSRect(x: 0,
                 y: band.maxY - 1,
                 width: bounds.width,
                 height: row.layer == 0 ? 1 : 0.5).fill()
        }
      }

      private func drawFrames()
      {
        Self.outside.setFill()
        let start = x(Double(range.0))
        let end = x(Double(range.1) + 1)
        NSRect(x: Self.nameWidth,
               y: Self.rulerHeight,
               width: max(start - Self.nameWidth, 0),
               height: bounds.height).fill(using: .sourceOver)
        NSRect(x: max(end, Self.nameWidth),
               y: Self.rulerHeight,
               width: max(bounds.width - max(end, Self.nameWidth), 0),
               height: bounds.height).fill(using: .sourceOver)

        Self.background.setFill()
        NSRect(x: 0,
               y: 0,
               width: bounds.width,
               height: Self.rulerHeight).fill()
        let steps = [
          1,
          2,
          5,
          10,
          20,
          50,
          100,
          200,
          500,
          1000,
          2000,
          5000,
          10000,
        ]
        let step = steps.first { CGFloat($0) * pixelsPerFrame >= 50 } ?? 10000
        var number = Int((frame(at: Self.nameWidth) / Double(step)).rounded(.up)) * step
        while x(Double(number)) <= bounds.width
        {
          let px = x(Double(number)).rounded()
          Self.grid.setFill()
          NSRect(x: px,
                 y: Self.rulerHeight,
                 width: 1,
                 height: bounds.height).fill()
          let text = "\(number)" as NSString
          let size = text.size(withAttributes: Self.numbers)
          text.draw(at: NSPoint(x: px - size.width / 2, y: (Self.rulerHeight - size.height) / 2),
                    withAttributes: Self.numbers)
          number += step
        }
      }

      private func draw(_ strip: Sequencing.Strip,
                        of track: Sequencing.Track,
                        at index: Int)
      {
        guard let rect = rect(of: strip,
                              on: index),
          rect.maxX > Self.nameWidth,
          rect.minX < bounds.width else { return }

        let pick = SequenceSession.Pick(track: track.path, strip: strip.id)
        let isPicked = session?.picked.contains(pick) == true || tracks[index][strip.id] == nil
        let shape = NSBezierPath(roundedRect: rect,
                                 xRadius: 4,
                                 yRadius: 4)
        let fill = strip.time.blend == .add ? Self.add : Self.over
        fill.withAlphaComponent(0.35 + 0.55 * min(max(strip.weight, 0), 1)).setFill()
        shape.fill()

        NSGraphicsContext.saveGraphicsState()
        shape.addClip()
        drawLoops(strip.time, in: rect)
        drawFades(strip.time, in: rect)
        drawWarp(strip.time, in: rect)
        drawLabel(strip, in: clear(strip,
                                   of: track,
                                   in: rect))
        NSGraphicsContext.restoreGraphicsState()

        (isPicked ? Self.picked : NSColor(white: 0.05, alpha: 1)).setStroke()
        let isActive = session?.active == pick
        shape.lineWidth = isActive ? 2 : 1
        shape.stroke()

        // The grips at both ends.
        NSColor(white: 1, alpha: 0.55).setFill()
        guard isPicked, rect.width > 20 else { return }

        for px in [
          rect.minX + 3,
          rect.maxX - 5,
        ]
        {
          NSBezierPath(roundedRect: NSRect(x: px,
                                           y: rect.minY + 7,
                                           width: 2,
                                           height: rect.height - 14),
                       xRadius: 1,
                       yRadius: 1).fill()
        }
      }

      /// Notches the edges of a strip where its clip starts over.
      private func drawLoops(_ strip: Akari.Time.Strip,
                             in rect: NSRect)
      {
        guard rect.width / CGFloat(max(strip.loops, 0.01)) > 4 else { return }

        let first = Int(strip.played.start.rounded(.down)) + 1
        let last = Int(strip.played.end.rounded(.up))
        guard last > first else { return }

        NSColor(white: 0.08, alpha: 0.9).setFill()
        let map = strip.sequenceToLoops
        for loop in first ..< last
        {
          for time in map.inputs(for: Double(loop)) where time.start > strip.span.start
            && time.start < strip.span.end
          {
            let middle = x(time.start)
            for (edge, inward) in [
              (rect.minY, CGFloat(4)),
              (rect.maxY, CGFloat(-4)),
            ]
            {
              triangle(NSPoint(x: middle - 4, y: edge),
                       NSPoint(x: middle + 4, y: edge),
                       NSPoint(x: middle, y: edge + inward))
            }
          }
        }
      }

      private func drawFades(_ strip: Akari.Time.Strip,
                             in rect: NSRect)
      {
        NSColor(white: 0, alpha: 0.4).setFill()
        if let end = strip.fadeInEnd
        {
          triangle(NSPoint(x: rect.minX, y: rect.maxY),
                   NSPoint(x: rect.minX, y: rect.minY),
                   NSPoint(x: x(end), y: rect.minY))
        }
        if let start = strip.fadeOutStart
        {
          triangle(NSPoint(x: rect.maxX, y: rect.maxY),
                   NSPoint(x: rect.maxX, y: rect.minY),
                   NSPoint(x: x(start), y: rect.minY))
        }
        guard session?.active?.strip == strip.name else { return }

        NSColor(white: 1, alpha: 0.9).setFill()
        for px in [
          x(strip.fadeInEnd ?? strip.span.start) + 10,
          x(strip.fadeOutStart ?? strip.span.end) - 10,
        ]
        {
          NSBezierPath(ovalIn: NSRect(x: px - 2.5,
                                      y: rect.minY + 2,
                                      width: 5,
                                      height: 5)).fill()
        }
      }

      private func triangle(_ a: NSPoint,
                            _ b: NSPoint,
                            _ c: NSPoint)
      {
        let path = NSBezierPath()
        path.move(to: a)
        path.line(to: b)
        path.line(to: c)
        path.close()
        path.fill()
      }

      /// Draws how a retimed strip runs through its loops, from the bottom left to the top right when it runs evenly.
      private func drawWarp(_ strip: Akari.Time.Strip,
                            in rect: NSRect)
      {
        guard strip.warp != nil else { return }

        let map = strip.sequenceToLoops
        let path = NSBezierPath()
        for step in 0 ... 40
        {
          let time = strip.span.start + strip.span.duration * Double(step) / 40
          guard let loops = map.project(min(time, strip.span.end - 1e-6)).time else { continue }

          let share = (loops - strip.played.start) / max(strip.played.duration, 1e-9)
          let point = NSPoint(x: x(time), y: rect.maxY - 2 - CGFloat(share) * (rect.height - 4))
          if path.isEmpty { path.move(to: point) } else { path.line(to: point) }
        }
        NSColor(white: 1, alpha: 0.5).setStroke()
        path.lineWidth = 1
        path.stroke()
      }

      /// Returns the part of a strip where no other strip fades in or out, which is where its name goes.
      private func clear(_ strip: Sequencing.Strip,
                         of track: Sequencing.Track,
                         in rect: NSRect) -> NSRect
      {
        var (left, right) = (rect.minX, rect.maxX)
        for transition in track.sequence.transitions
        {
          if transition.to == strip.id { left = max(left, x(transition.interval.end) - 5) }
          if transition.from == strip.id { right = min(right, x(transition.interval.start) + 5) }
        }
        return NSRect(x: left,
                      y: rect.minY,
                      width: max(right - left, 0),
                      height: rect.height)
      }

      private func drawLabel(_ strip: Sequencing.Strip,
                             in rect: NSRect)
      {
        var text = strip.id
        if abs(strip.time.speed - 1) > 0.005 { text += String(format: "  %.2f×", strip.time.speed) }
        if strip.time.clipEnd < strip.time.clipStart { text += "  ◀" }
        let left = max(rect.minX, Self.nameWidth) + 9
        let width = rect.maxX - left - 8
        guard width > 14 else { return }

        let ending = NSMutableParagraphStyle()
        ending.lineBreakMode = .byTruncatingTail
        let attributes = Self.title.merging([.paragraphStyle: ending]) { $1 }
        let size = (text as NSString).size(withAttributes: attributes)
        (text as NSString).draw(in: NSRect(x: left,
                                           y: rect.midY - size.height / 2,
                                           width: width,
                                           height: size.height),
                                withAttributes: attributes)
      }

      /// Marks where one strip fades into the next.
      private func draw(_ transition: Akari.Time.Sequence.Transition,
                        at track: Int)
      {
        guard let row = rows.firstIndex(of: Row(track: track, layer: transition.track)) else { return }

        let rect = NSRect(x: x(transition.interval.start),
                          y: y(row) + 4,
                          width: x(transition.interval.end) - x(transition.interval.start),
                          height: Self.rowHeight - 8)
        let curve = NSBezierPath()
        curve.move(to: NSPoint(x: rect.minX, y: rect.maxY))
        curve.curve(to: NSPoint(x: rect.maxX, y: rect.minY),
                    controlPoint1: NSPoint(x: rect.midX, y: rect.maxY),
                    controlPoint2: NSPoint(x: rect.midX, y: rect.minY))

        // The strip that is on its way out is the darker part over the curve.
        guard let leaving = curve.copy() as? NSBezierPath else { return }

        leaving.line(to: NSPoint(x: rect.minX, y: rect.minY))
        leaving.close()
        NSColor(white: 0, alpha: 0.22).setFill()
        leaving.fill()
        NSColor(white: 1, alpha: 0.35).setStroke()
        curve.lineWidth = 1
        curve.stroke()
      }

      /// Draws the track names over the side of the strips, with the prim that each one moves.
      private func drawNames()
      {
        Self.nameBackground.setFill()
        NSRect(x: 0,
               y: Self.rulerHeight,
               width: Self.nameWidth,
               height: bounds.height).fill()
        for (i, row) in rows.enumerated() where y(i) + Self.rowHeight > Self.rulerHeight
          && y(i) < bounds.height
        {
          let track = tracks[row.track]
          let isTop = i == 0 || rows[i - 1].track != row.track
          let isBottom = i == rows.count - 1 || rows[i + 1].track != row.track
          let band = NSRect(x: 0,
                            y: y(i),
                            width: Self.nameWidth,
                            height: Self.rowHeight - (isBottom ? 1 : 0))
          Self.trackRow.setFill()
          band.fill()
          if layout?.selection.contains(track.target) == true
          {
            Self.over.withAlphaComponent(0.35).setFill()
            band.fill(using: .sourceOver)
          }

          if isTop
          {
            (Kraken.Animation.title(of: track.target) as NSString).draw(in: NSRect(x: 8,
                                                                                   y: band.minY + 4,
                                                                                   width: Self.nameWidth - 16,
                                                                                   height: 13),
                                                                        withAttributes: Self.title)
            (track.target as NSString).draw(in: NSRect(x: 8,
                                                       y: band.minY + 17,
                                                       width: Self.nameWidth - 16,
                                                       height: 12),
                                            withAttributes: Self.small)
          }
        }

        // The rows that are scrolled away stay under the ruler.
        Self.nameBackground.setFill()
        NSRect(x: 0,
               y: 0,
               width: Self.nameWidth,
               height: Self.rulerHeight).fill()
      }

      private func drawHint()
      {
        let hint = "Select a character or an object, then press ⇧A to add a strip" as NSString
        hint.draw(at: NSPoint(x: Self.nameWidth + 12, y: Self.rulerHeight + 12),
                  withAttributes: Self.numbers)
      }

      private func drawStatus()
      {
        let text: String
        switch modal
        {
          case let .move(from, _, _): text = "Move: \(Int(framesMoved(from: from))) frames"
          case let .resize(_, from, trims): text = "\(trims ? "Trim" : "Stretch"): \(Int(framesMoved(from: from))) frames"
          case let .scale(from): text = String(format: "Stretch: %.3f",
                                               scaleFactor(from: from))
          default: return
        }
        let size = (text as NSString).size(withAttributes: Self.title)
        (text as NSString).draw(at: NSPoint(x: bounds.width - size.width - 10,
                                            y: bounds.height - size.height - 6),
                                withAttributes: Self.title)
      }

      private func placePlayhead()
      {
        let px = x(time).rounded()
        playhead.isHidden = px < Self.nameWidth
        playhead.frame = NSRect(x: px - DopeSheetView.PlayheadView.width / 2,
                                y: 0,
                                width: DopeSheetView.PlayheadView.width,
                                height: bounds.height)
        playhead.frameNumber = Int(time.rounded(.down))
      }
    }
  }
#endif
