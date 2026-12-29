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
#if os(macOS)
  import AppKit
  import AppKitBackend
#endif

#if os(macOS)
  extension Kraken
  {
    /// The spline editor, which draws the animated values of the selection as curves over time. Their knots and
    /// tangents are shaped by hand, the way an animator works a shot.
    struct NativeSplineEditor: NSViewRepresentable
    {
      let layout: Layout
      let timeline: Timeline
      let start: () -> Int
      let end: () -> Int

      func makeNSView(context _: Context) -> SplineEditorView
      {
        SplineEditorView(layout: layout, timeline: timeline)
      }

      func updateNSView(_ view: SplineEditorView,
                        context _: Context)
      {
        view.range = (start(), max(end(), start()))
      }

      func sizeThatFits(_ proposal: ProposedViewSize,
                        nsView _: SplineEditorView,
                        context _: Context) -> ViewSize
      {
        ViewSize(proposal.width ?? 600, proposal.height ?? Double(SplineEditorView.height))
      }
    }

    final class SplineEditorView: NSView
    {
      static let height: CGFloat = 300
      static let channelWidth: CGFloat = 210
      static let rulerHeight: CGFloat = 20
      static let rowHeight: CGFloat = 20

      /// One animated value of the selection, either a spline the editor shapes or the time samples it was baked to.
      private struct Curve
      {
        var path: String
        var name: String
        /// The part of a vector it shows, or nil for a single number.
        var component: Int?
        var spline: Spline?
        var samples: [SIMD2<Double>] = []
        var color: NSColor

        var id: String
        {
          path + "." + name + (component.map { "[\($0)]" } ?? "")
        }

        var title: String
        {
          let parts = name.split(separator: ":").last.map(String.init) ?? name
          guard let component else { return parts }

          return parts + "." + [
            "x",
            "y",
            "z",
            "w",
          ][min(component, 3)]
        }
      }

      /// A knot of a curve, or one of its tangent handles.
      private struct Pick: Hashable
      {
        var curve: String
        var knot: Int
      }

      private enum Handle
      {
        case pre
        case post
      }

      private enum Modal
      {
        case move(from: NSPoint, last: NSPoint)
        case tangent(curve: String, knot: Int, side: Handle, broken: Bool)
        case box(from: NSPoint, to: NSPoint, extend: Bool)
        case scrub
        case pan(last: NSPoint)
      }

      private weak var layout: Layout?
      private weak var timeline: Timeline?
      var range = (1, 250)
      {
        didSet { if view == nil { frameAll() } }
      }

      private var curves: [Curve] = []
      private var hiddenCurves = Set<String>()
      private var picked = Set<Pick>()
      /// The frames and values in view, or nil to frame every curve.
      private var view: (t: (lo: Double, hi: Double), v: (lo: Double, hi: Double))?
      private var modal: Modal?
      {
        didSet { Cursors.show(cursor, over: self) }
      }

      /// The pointer shape for the drag under way: moving keys or a tangent, drawing a box, or panning the view.
      private var cursor: NSCursor
      {
        switch modal
        {
          case .move,
               .tangent: Cursors.move
          case .box: Cursors.edit
          case .pan: Cursors.move
          case .scrub,
               nil: .arrow
        }
      }

      private var mouse = NSPoint.zero
      private var shown = (selection: [String](), revision: -1, frame: -1.0)
      private var loading = false
      private var monitor: Any?
      private let ticker = Ticker()

      init(layout: Layout,
           timeline: Timeline)
      {
        self.layout = layout
        self.timeline = timeline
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

      override func viewDidMoveToWindow()
      {
        super.viewDidMoveToWindow()
        ticker.run(window != nil) { [weak self] in self?.poll() }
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

      /// The playhead. While the bone curves show, it is in the retimed character's animation time, since that is where
      /// they are shaped.
      private var time: Double
      {
        let now = layout?.hydra.currentTimeCode ?? 0
        return warp?.value(at: now) ?? now
      }

      private var warp: Spline?
      {
        guard let posing = layout?.posing,
              posing.isActive,
              posing.bone != nil,
              let retime = posing.retime,
              !retime.knots.isEmpty else { return nil }

        return retime
      }

      private func poll()
      {
        guard let layout else { return }

        let now = (focus.paths + [focus.prefix ?? ""], layout.keyframes.revision, time)
        if now.0 != shown.selection || now.1 != shown.revision
        {
          shown = now
          reload()
        }
        else if now.2 != shown.frame
        {
          shown.frame = now.2
          needsDisplay = true
        }
      }

      /// What the editor shows. While posing that is the picked bone's avars, and otherwise it is every animated value
      /// of the selection.
      private var focus: (paths: [String], prefix: String?)
      {
        guard let layout else { return ([], nil) }

        let posing = layout.posing
        if posing.isActive, let rig = posing.rig
        {
          if let bone = posing.bone { return ([rig.animation], Kraken.Posing.prefix + rig.key(bone) + ":") }

          // With no bone picked, the character's retime shows.
          if posing.retime != nil { return ([rig.animation], Kraken.Posing.prefix + Kraken.Posing.retime) }
        }
        return (layout.keyframes.paths, nil)
      }

      /// Reads every animated value of the selection, using its spline when it has one and its samples otherwise.
      private func reload()
      {
        guard let layout, !loading, modal == nil else { return }

        loading = true
        let (paths, prefix) = focus
        layout.onStage
        { [weak self] stage in
          // A bone's prefix also starts the avars of every bone under it, so only a bare channel after it belongs to
          // the bone itself.
          let found = Self.read(stage, paths).filter
          { curve in
            guard let prefix else { return true }
            guard curve.name.hasPrefix(prefix) else { return false }

            return prefix.hasSuffix(":") ? !curve.name.dropFirst(prefix.count).contains(":") : true
          }
          DispatchQueue.main.async
          { [weak self] in
            guard let self else { return }

            loading = false
            let first = curves.isEmpty
            curves = found
            let ids = Set(found.map(\.id))
            picked = picked.filter { ids.contains($0.curve) }
            if first { frameAll() }
            needsDisplay = true
          }
        }
      }

      private nonisolated static func read(_ stage: UsdStage,
                                           _ paths: [String]) -> [Curve]
      {
        let palette = [
          NSColor(srgbRed: 0.93, green: 0.36, blue: 0.36, alpha: 1),
          NSColor(srgbRed: 0.45, green: 0.82, blue: 0.4, alpha: 1),
          NSColor(srgbRed: 0.38, green: 0.6, blue: 0.98, alpha: 1),
          NSColor(srgbRed: 0.9, green: 0.78, blue: 0.35, alpha: 1),
        ]
        var out: [Curve] = []
        for channel in SceneEdit.channels(stage, paths)
        {
          guard let prim = SceneEdit.prim(stage, channel.path), let attribute = prim.attribute(named: channel.name)
          else { continue }

          if let spline = Spline.read(attribute)
          {
            out.append(Curve(path: channel.path,
                             name: channel.name,
                             spline: spline,
                             color: palette[out.count % palette.count]))
            continue
          }

          // Baked samples, with one curve for each part of a vector.
          var parts: [[SIMD2<Double>]] = []
          for t in channel.times
          {
            var value = Pixar.VtValue()
            var numbers = [Double](repeating: .nan, count: 16)
            guard attribute.Get(&value, Pixar.UsdTimeCode(t)) else { continue }

            let count = min(Int(Pixar.HdAkariValueNumbers(value, &numbers)), 4)
            while parts.count < count
            {
              parts.append([])
            }
            for k in 0 ..< count where numbers[k].isFinite
            {
              parts[k].append(SIMD2(t, numbers[k]))
            }
          }
          for (k, samples) in parts.enumerated() where !samples.isEmpty
          {
            out.append(Curve(path: channel.path,
                             name: channel.name,
                             component: parts.count > 1 ? k : nil,
                             samples: samples,
                             color: parts.count > 1 ? palette[k] : palette[out.count % palette.count]))
          }
        }
        return out
      }

      private var visible: [Curve]
      {
        curves.filter { !hiddenCurves.contains($0.id) }
      }

      private func curve(_ id: String) -> Int?
      {
        curves.firstIndex { $0.id == id }
      }

      // MARK: geometry

      private var graph: NSRect
      {
        NSRect(x: Self.channelWidth,
               y: Self.rulerHeight,
               width: max(bounds.width - Self.channelWidth, 1),
               height: max(bounds.height - Self.rulerHeight, 1))
      }

      private var frameView: (t: (lo: Double, hi: Double), v: (lo: Double, hi: Double))
      {
        view ?? ((Double(range.0), Double(range.1)), (-1, 1))
      }

      private func point(_ t: Double,
                         _ v: Double) -> NSPoint
      {
        let f = frameView
        let g = graph
        return NSPoint(x: g.minX + CGFloat((t - f.t.lo) / max(f.t.hi - f.t.lo, 1e-9)) * g.width,
                       y: g.maxY - CGFloat((v - f.v.lo) / max(f.v.hi - f.v.lo, 1e-9)) * g.height)
      }

      private func value(at p: NSPoint) -> SIMD2<Double>
      {
        let f = frameView
        let g = graph
        return SIMD2(f.t.lo + Double((p.x - g.minX) / g.width) * (f.t.hi - f.t.lo),
                     f.v.lo + Double((g.maxY - p.y) / g.height) * (f.v.hi - f.v.lo))
      }

      /// Pixels per frame and per unit of value.
      private var scale: SIMD2<Double>
      {
        let f = frameView
        return SIMD2(Double(graph.width) / max(f.t.hi - f.t.lo, 1e-9),
                     Double(graph.height) / max(f.v.hi - f.v.lo, 1e-9))
      }

      /// Frames every shown curve, or the picked knots when some are picked.
      private func frameAll()
      {
        var t: [Double] = []
        var v: [Double] = []
        for c in visible
        {
          if let spline = c.spline
          {
            let knots = spline.knots.enumerated().filter
            {
              picked.isEmpty || picked.contains(Pick(curve: c.id,
                                                     knot: $0.offset))
            }
            t += knots.map(\.element.time)
            if picked.isEmpty,
               let lo = spline.knots.first?.time,
               let hi = spline.knots.last?.time,
               let r = spline.range(from: lo, to: max(hi, lo + 1))
            {
              v += [r.lo, r.hi]
            }
            else
            {
              v += knots.map(\.element.value)
            }
          }
          else
          {
            t += c.samples.map(\.x)
            v += c.samples.map(\.y)
          }
        }
        let tlo = t.min() ?? Double(range.0)
        let thi = max(t.max() ?? Double(range.1), tlo + 1)
        let vlo = v.min() ?? -1
        let vhi = max(v.max() ?? 1, vlo + 1e-3)
        let tp = max((thi - tlo) * 0.05, 1)
        let vp = max((vhi - vlo) * 0.1, 0.05)
        view = ((tlo - tp, thi + tp), (vlo - vp, vhi + vp))
        needsDisplay = true
      }

      /// Where a knot's tangent handle sits. It is a third of the way to its neighbor when ts has left its width at
      /// zero.
      private func handle(_ spline: Spline,
                          _ k: Int,
                          _ side: Handle) -> SIMD2<Double>
      {
        let knot = spline.knots[k]
        switch side
        {
          case .pre:
            let gap = k > 0 ? knot.time - spline.knots[k - 1].time : 3
            let width = knot.preWidth > 0 ? knot.preWidth : gap / 3
            return SIMD2(knot.time - width, (knot.preValue ?? knot.value) - knot.preSlope * width)
          case .post:
            let gap = k + 1 < spline.knots.count ? spline.knots[k + 1].time - knot.time : 3
            let width = knot.postWidth > 0 ? knot.postWidth : gap / 3
            return SIMD2(knot.time + width, knot.value + knot.postSlope * width)
        }
      }

      /// The knot or tangent handle under a point.
      private func hit(_ p: NSPoint) -> (pick: Pick, side: Handle?)?
      {
        var best: (pick: Pick, side: Handle?, gap: CGFloat)?
        func consider(_ pick: Pick,
                      _ side: Handle?,
                      _ at: SIMD2<Double>)
        {
          let q = point(at.x, at.y)
          let gap = hypot(q.x - p.x, q.y - p.y)
          if gap < 7, gap < best?.gap ?? .infinity { best = (pick, side, gap) }
        }

        for c in visible
        {
          guard let spline = c.spline else { continue }

          for k in spline.knots.indices
          {
            let pick = Pick(curve: c.id, knot: k)
            consider(pick, nil, SIMD2(spline.knots[k].time, spline.knots[k].value))
            if picked.contains(pick), spline.knots[k].interpolation == .curve || k > 0
            {
              consider(pick, .pre, handle(spline, k, .pre))
              consider(pick, .post, handle(spline, k, .post))
            }
          }
        }
        return best.map { ($0.pick, $0.side) }
      }

      private var inside: Bool
      {
        guard let window, !isHiddenOrHasHiddenAncestor else { return false }

        return bounds.contains(convert(window.convertPoint(fromScreen: Kraken.Pointer.location), from: nil))
      }

      // MARK: mouse

      override func mouseDown(with event: NSEvent)
      {
        let p = convert(event.locationInWindow, from: nil)
        mouse = p
        let shift = event.modifierFlags.contains(.shift)
        let alt = event.modifierFlags.contains(.option)

        // The channel list shows and hides curves, and alt shows one curve alone.
        if p.x < Self.channelWidth
        {
          let row = Int((p.y - Self.rulerHeight) / Self.rowHeight)
          guard p.y >= Self.rulerHeight, row >= 0, row < curves.count else { return }

          let id = curves[row].id
          if alt
          {
            hiddenCurves = Set(curves.map(\.id)).subtracting([id])
          }
          else if hiddenCurves.contains(id)
          {
            hiddenCurves.remove(id)
          }
          else
          {
            hiddenCurves.insert(id)
          }
          needsDisplay = true
          return
        }

        if p.y < Self.rulerHeight
        {
          modal = .scrub
          scrub(p)
          return
        }

        if alt
        {
          modal = .pan(last: p)
          return
        }

        if let found = hit(p)
        {
          if let side = found.side
          {
            modal = .tangent(curve: found.pick.curve,
                             knot: found.pick.knot,
                             side: side,
                             broken: event.modifierFlags.contains(.command))
            return
          }
          if shift
          {
            if picked.contains(found.pick) { picked.remove(found.pick) }
            else { picked.insert(found.pick) }
          }
          else if !picked.contains(found.pick)
          {
            picked = [found.pick]
          }
          modal = .move(from: p, last: p)
          needsDisplay = true
          return
        }

        modal = .box(from: p,
                     to: p,
                     extend: shift)
        if !shift { picked.removeAll() }
        needsDisplay = true
      }

      override func mouseDragged(with event: NSEvent)
      {
        let p = convert(event.locationInWindow, from: nil)
        mouse = p
        switch modal
        {
          case let .move(from, last):
            // Shift holds the knots to the axis they first moved along.
            var to = p
            if event.modifierFlags.contains(.shift)
            {
              if abs(p.x - from.x) > abs(p.y - from.y) { to.y = from.y }
              else { to.x = from.x }
            }
            let a = value(at: last)
            let b = value(at: to)
            moveKnots(by: b - a)
            modal = .move(from: from, last: to)
          case let .tangent(curve,
                            knot,
                            side,
                            broken):
            shape(curve,
                  knot,
                  side,
                  toward: value(at: p),
                  broken: broken || event.modifierFlags.contains(.command))
          case let .box(from, _, extend):
            modal = .box(from: from,
                         to: p,
                         extend: extend)
          case .scrub:
            scrub(p)
          case let .pan(last):
            let a = value(at: last)
            let b = value(at: p)
            let f = frameView
            let d = a - b
            view = ((f.t.lo + d.x, f.t.hi + d.x), (f.v.lo + d.y, f.v.hi + d.y))
            modal = .pan(last: p)
          case nil:
            break
        }
        needsDisplay = true
      }

      override func mouseUp(with _: NSEvent)
      {
        switch modal
        {
          case .move:
            commit("Moved Knots")
          case .tangent:
            commit("Shaped Tangent")
          case let .box(from, to, _):
            let rect = NSRect(x: min(from.x, to.x),
                              y: min(from.y, to.y),
                              width: abs(to.x - from.x),
                              height: abs(to.y - from.y))
            for c in visible
            {
              guard let spline = c.spline else { continue }

              for (k, knot) in spline.knots.enumerated() where rect.contains(point(knot.time, knot.value))
              {
                picked.insert(Pick(curve: c.id, knot: k))
              }
            }
          default:
            break
        }
        modal = nil
        needsDisplay = true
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
        modal = nil
      }

      private func scrub(_ p: NSPoint)
      {
        timeline?.seek(to: Int(Kraken.Posing.shotTime(warp, value(at: p).x).rounded()))
      }

      // MARK: editing

      /// Moves the picked knots by a time and a value, keeping them in time order and off each other's frames.
      private func moveKnots(by delta: SIMD2<Double>)
      {
        for i in curves.indices
        {
          guard var spline = curves[i].spline else { continue }

          let id = curves[i].id
          var moved = false
          for k in spline.knots.indices where picked.contains(Pick(curve: id, knot: k))
          {
            spline.knots[k].time += delta.x
            spline.knots[k].value += delta.y
            if let pre = spline.knots[k].preValue { spline.knots[k].preValue = pre + delta.y }
            moved = true
          }
          if moved { curves[i].spline = spline }
        }
      }

      /// Turns a tangent toward a point. The other side turns with it unless the tangent is broken.
      private func shape(_ id: String,
                         _ k: Int,
                         _ side: Handle,
                         toward p: SIMD2<Double>,
                         broken: Bool)
      {
        guard let i = curve(id), var spline = curves[i].spline, k < spline.knots.count else { return }

        var knot = spline.knots[k]
        switch side
        {
          case .pre:
            let width = max(knot.time - p.x, 1e-3)
            knot.preWidth = width
            knot.preSlope = ((knot.preValue ?? knot.value) - p.y) / width
            knot.preAuto = false
            if !broken
            {
              knot.postSlope = knot.preSlope
              knot.postAuto = false
            }
          case .post:
            let width = max(p.x - knot.time, 1e-3)
            knot.postWidth = width
            knot.postSlope = (p.y - knot.value) / width
            knot.postAuto = false
            if !broken
            {
              knot.preSlope = knot.postSlope
              knot.preAuto = false
            }
        }
        spline.knots[k] = knot
        curves[i].spline = spline
      }

      /// Writes every changed spline back to its attribute as one undo step, and reads the stage again afterward.
      private func commit(_ name: String)
      {
        guard let layout else { return }

        // A retime never runs time backward, so each of its knots stands at or above the one before it.
        let retime = Kraken.Posing.prefix + Kraken.Posing.retime
        let writes = curves.compactMap
        { c -> (path: String, name: String, spline: Spline)? in
          guard var spline = c.spline?.normalized else { return nil }

          if c.name == retime
          {
            for k in spline.knots.indices.dropFirst()
            {
              spline.knots[k].value = max(spline.knots[k].value, spline.knots[k - 1].value)
            }
          }
          return (c.path, c.name, spline)
        }
        guard !writes.isEmpty else { return }

        layout.checkpoint(name)
        layout.onStage
        { [weak self] stage in
          for write in writes
          {
            guard let prim = SceneEdit.prim(stage, write.path), let attribute = prim.attribute(named: write.name)
            else { continue }

            write.spline.write(attribute)
          }
          DispatchQueue.main.async
          { [weak self] in
            guard let self else { return }

            self.layout?.status = name
            self.layout?.keyframes.changed(reload: true)
          }
        }
      }

      /// Applies an edit to the splines of the shown curves that the picked knots belong to, or to all of them.
      private func edit(_ name: String,
                        everyCurve: Bool = false,
                        _ change: (inout Spline, _ curve: String) -> Void)
      {
        let curvesPicked = Set(picked.map(\.curve))
        for i in curves.indices where !hiddenCurves.contains(curves[i].id)
        {
          guard var spline = curves[i].spline,
                everyCurve
                || curvesPicked.contains(curves[i].id) else { continue }

          change(&spline, curves[i].id)
          curves[i].spline = spline
        }
        commit(name)
        needsDisplay = true
      }

      /// Adds a knot at the playhead to every shown spline, keeping each curve's shape.
      private func insertKnots()
      {
        let at = warp == nil ? time.rounded() : time
        picked.removeAll()
        edit("Inserted Knots", everyCurve: true)
        { spline, id in
          guard !spline.knots.contains(where: { abs($0.time - at) < 1e-6 }) else { return }

          spline = spline.breakdown(at: at)
          if let k = spline.knots.firstIndex(where: { abs($0.time - at) < 1e-6 })
          {
            picked.insert(Pick(curve: id,
                               knot: k))
          }
        }
      }

      private func deleteKnots()
      {
        let gone = picked
        picked.removeAll()
        edit("Deleted Knots", everyCurve: true)
        { spline, id in
          spline.knots = spline.knots.enumerated().filter
          {
            !gone.contains(Pick(curve: id,
                                knot: $0.offset))
          }.map(\.element)
        }
      }

      private func interpolate(_ mode: Spline.Interpolation)
      {
        let picks = picked
        edit("Set Interpolation")
        { spline, id in
          for k in spline.knots.indices where picks.contains(Pick(curve: id, knot: k))
          {
            spline.knots[k].interpolation = mode
          }
        }
      }

      /// Hands the picked tangents back to ts to ease on their own, or flattens them.
      private func tangents(flat: Bool)
      {
        let picks = picked
        edit(flat ? "Flattened Tangents" : "Eased Tangents")
        { spline, id in
          for k in spline.knots.indices where picks.contains(Pick(curve: id, knot: k))
          {
            spline.knots[k].preAuto = !flat
            spline.knots[k].postAuto = !flat
            if flat
            {
              spline.knots[k].preSlope = 0
              spline.knots[k].postSlope = 0
            }
          }
        }
      }

      /// Turns the shown baked curves of single numbers into splines through their samples.
      private func makeSplines()
      {
        guard let layout else { return }

        let baked = visible.filter { $0.spline == nil && $0.component == nil && !$0.samples.isEmpty }
        guard !baked.isEmpty
        else
        {
          layout.status = "Only single numbers become splines"
          return
        }

        let writes = baked.map { (path: $0.path, name: $0.name, spline: Spline.from(samples: $0.samples.map { ($0.x, $0.y) })) }
        layout.checkpoint("Made Splines")
        layout.onStage
        { [weak self] stage in
          for write in writes
          {
            guard let prim = SceneEdit.prim(stage, write.path), let attribute = prim.attribute(named: write.name)
            else { continue }

            // the spline goes in first so the attribute is never left empty and removed, then the samples come off since
            // usd reads them before a spline
            let times = SceneEdit.keyTimes(attribute)
            write.spline.write(attribute)
            for t in times
            {
              _ = attribute.ClearAtTime(Pixar.UsdTimeCode(t))
            }
          }
          DispatchQueue.main.async
          { [weak self] in
            self?.layout?.status = "Made Splines"
            self?.layout?.keyframes.changed(reload: true)
          }
        }
      }

      // MARK: keys

      private func handle(_ event: NSEvent) -> Bool
      {
        switch event.type
        {
          case .mouseMoved:
            guard inside else { return false }

            mouse = convert(event.locationInWindow, from: nil)
            return false
          case .scrollWheel:
            guard inside else { return false }

            scroll(event)
            return true
          case .keyDown:
            guard !Kraken.GameSession.takesInput,
                  inside,
                  !(window?.firstResponder is NSText) else { return false }

            return key(event)
          default:
            return false
        }
      }

      /// Scrolling zooms about the pointer, shift zooms only the values, and control or a sideways swipe pans.
      private func scroll(_ event: NSEvent)
      {
        let flags = event.modifierFlags
        let dx = Double(event.scrollingDeltaX)
        let dy = Double(event.scrollingDeltaY)
        let precise = event.hasPreciseScrollingDeltas
        let f = frameView
        let at = value(at: mouse)
        if flags.contains(.control) || abs(dx) > abs(dy)
        {
          let s = scale
          let pt = -(abs(dx) > abs(dy) ? dx : 0) / s.x
          let pv = (flags.contains(.control) ? dy : 0) / s.y
          view = ((f.t.lo + pt, f.t.hi + pt), (f.v.lo + pv, f.v.hi + pv))
        }
        else
        {
          let factor = pow(0.995, precise ? dy : dy * 10)
          let t = flags.contains(.shift) ? f.t : (at.x - (at.x - f.t.lo) * factor, at.x + (f.t.hi - at.x) * factor)
          let v = (at.y - (at.y - f.v.lo) * factor, at.y + (f.v.hi - at.y) * factor)
          view = (t, v)
        }
        needsDisplay = true
      }

      private func key(_ event: NSEvent) -> Bool
      {
        let char = (event.charactersIgnoringModifiers ?? "").lowercased()
        let code = Int(event.keyCode)
        let shift = event.modifierFlags.contains(.shift)
        switch char
        {
          case "f":
            frameAll()
          case "i":
            insertKnots()
          case "x":
            deleteKnots()
          case "1":
            interpolate(.held)
          case "2":
            interpolate(.linear)
          case "3":
            interpolate(.curve)
          case "e":
            tangents(flat: shift)
          case "c":
            makeSplines()
          case "a":
            picked = Set(visible.flatMap
            { c in (c.spline?.knots.indices).map
            {
              $0.map
              {
                Pick(curve: c.id,
                     knot: $0)
              }
            } ?? []
            })
            needsDisplay = true
          default:
            // Delete and backspace also remove knots.
            guard code == 51 || code == 117 else { return false }

            deleteKnots()
        }
        return true
      }

      // MARK: script places

      /// A curve as seen by a script that drives the pointer: its row in the channel list and where each of its knots
      /// and tangent handles stands, all in this view's points from its top left.
      struct Place
      {
        struct Knot
        {
          /// The shot frame the knot is keyed on, and its value.
          var frame: Double
          var value: Double
          var at: NSPoint
          var pre: NSPoint
          var post: NSPoint
        }

        var owner: String
        var title: String
        var row: NSPoint
        var shown: Bool
        var knots: [Knot]
      }

      /// The graph the curves are drawn in, in this view's points.
      var graphRect: NSRect
      {
        graph
      }

      /// Every curve the channel list holds, with the knots of each curve shaped by a spline. A baked curve has none.
      var places: [Place]
      {
        let retime = warp
        return curves.enumerated().map
        { r, c -> Place in
          let knots = c.spline.map
          { spline in
            spline.knots.indices.map
            { k -> Place.Knot in
              let knot = spline.knots[k]
              let pre = handle(spline, k, .pre)
              let post = handle(spline, k, .post)
              return Place.Knot(frame: Kraken.Posing.shotTime(retime, knot.time),
                                value: knot.value,
                                at: point(knot.time, knot.value),
                                pre: point(pre.x, pre.y),
                                post: point(post.x, post.y))
            }
          } ?? []
          return Place(owner: owner(c),
                       title: c.title,
                       row: NSPoint(x: Self.channelWidth / 2,
                                    y: Self.rulerHeight + (CGFloat(r) + 0.5) * Self.rowHeight),
                       shown: !hiddenCurves.contains(c.id),
                       knots: knots)
        }
      }

      /// An avar reads as its joint, and anything else reads as its prim.
      private func owner(_ c: Curve) -> String
      {
        let joint = c.name.hasPrefix(Kraken.Posing.prefix) ? c.name.split(separator: ":").dropLast().last.map(String.init) : nil
        return joint ?? c.path.split(separator: "/").last.map(String.init) ?? c.path
      }

      // MARK: drawing

      private static let background = NSColor(white: 0.157, alpha: 1)
      private static let channelBackground = NSColor(white: 0.19, alpha: 1)
      private static let grid = NSColor(white: 0.22, alpha: 1)
      private static let zero = NSColor(white: 0.32, alpha: 1)
      private static let outside = NSColor(white: 0, alpha: 0.18)
      private static let accent = NSColor(srgbRed: 0.278, green: 0.447, blue: 0.702, alpha: 1)
      private static let knotFill = NSColor(white: 0.9, alpha: 1)
      private static let knotPicked = NSColor(red: 1.0, green: 0.62, blue: 0.2, alpha: 1)
      private static let tangent = NSColor(white: 0.7, alpha: 0.8)
      private static let label: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 10),
        .foregroundColor: NSColor(white: 0.78, alpha: 1),
      ]
      private static let dim: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 10),
        .foregroundColor: NSColor(white: 0.45, alpha: 1),
      ]
      private static let numbers: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 10),
        .foregroundColor: NSColor(white: 0.7, alpha: 1),
      ]
      private static let playhead: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 10, weight: .medium),
        .foregroundColor: NSColor.white,
      ]

      /// A round step for grid lines about `pixels` apart, at `perUnit` pixels per unit.
      private static func step(_ perUnit: Double,
                               _ pixels: Double) -> Double
      {
        let raw = pixels / max(perUnit, 1e-9)
        let power = pow(10, floor(log10(raw)))
        for m in [
          1.0,
          2.0,
          5.0,
          10.0,
        ] where m * power >= raw
        {
          return m * power
        }
        return 10 * power
      }

      override func draw(_: NSRect)
      {
        Self.background.setFill()
        bounds.fill()
        let g = graph
        let f = frameView
        let s = scale

        // The frames outside the scene's range are dimmed.
        Self.outside.setFill()
        let a = point(Double(range.0), 0).x
        let b = point(Double(range.1), 0).x
        if a > g.minX
        {
          NSRect(x: g.minX,
                 y: g.minY,
                 width: a - g.minX,
                 height: g.height).fill()
        }
        if b < g.maxX
        {
          NSRect(x: b,
                 y: g.minY,
                 width: g.maxX - b,
                 height: g.height).fill()
        }

        // Frame lines with their numbers on the ruler, and value lines with their numbers at the left.
        let tStep = max(Self.step(s.x, 60), 1)
        var t = (f.t.lo / tStep).rounded(.up) * tStep
        while t <= f.t.hi
        {
          let x = point(t, 0).x.rounded() + 0.5
          Self.grid.setFill()
          NSRect(x: x - 0.5,
                 y: g.minY,
                 width: 1,
                 height: g.height).fill()
          let text = String(format: tStep < 1 ? "%.1f" : "%.0f", t) as NSString
          let size = text.size(withAttributes: Self.numbers)
          text.draw(at: NSPoint(x: x - size.width / 2, y: (Self.rulerHeight - size.height) / 2),
                    withAttributes: Self.numbers)
          t += tStep
        }
        let vStep = Self.step(s.y, 40)
        var v = (f.v.lo / vStep).rounded(.up) * vStep
        while v <= f.v.hi
        {
          let y = point(0, v).y.rounded() + 0.5
          (abs(v) < vStep * 1e-6 ? Self.zero : Self.grid).setFill()
          NSRect(x: g.minX,
                 y: y - 0.5,
                 width: g.width,
                 height: 1).fill()
          let text = String(format: vStep < 0.01 ? "%.3f" : vStep < 1 ? "%.2f" : "%.0f", v) as NSString
          text.draw(at: NSPoint(x: g.minX + 4, y: y - 13), withAttributes: Self.numbers)
          v += vStep
        }

        // Every shown curve. Splines go through ts's own sampling, and baked values are joined with straight lines.
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: g).addClip()
        for c in visible
        {
          let path = NSBezierPath()
          path.lineWidth = 1.5
          if let spline = c.spline
          {
            for line in spline.polylines(from: f.t.lo,
                                         to: f.t.hi,
                                         timeScale: s.x,
                                         valueScale: s.y)
            {
              for (n, q) in line.enumerated()
              {
                let p = point(q.x, q.y)
                if n == 0 { path.move(to: p) }
                else { path.line(to: p) }
              }
            }
          }
          else
          {
            for (n, q) in c.samples.enumerated()
            {
              let p = point(q.x, q.y)
              if n == 0 { path.move(to: p) }
              else { path.line(to: p) }
            }
          }
          c.color.setStroke()
          path.stroke()

          // The knots, with the tangents of the picked ones.
          if let spline = c.spline
          {
            for (k, knot) in spline.knots.enumerated()
            {
              let pick = Pick(curve: c.id, knot: k)
              let at = point(knot.time, knot.value)
              if picked.contains(pick)
              {
                for side in [
                  Handle.pre,
                  Handle.post,
                ]
                {
                  let h = handle(spline, k, side)
                  let q = point(h.x, h.y)
                  let line = NSBezierPath()
                  line.move(to: at)
                  line.line(to: q)
                  Self.tangent.setStroke()
                  line.stroke()
                  let auto = side == .pre ? knot.preAuto : knot.postAuto
                  (auto ? Self.tangent : Self.knotPicked).setFill()
                  NSBezierPath(ovalIn: NSRect(x: q.x - 3,
                                              y: q.y - 3,
                                              width: 6,
                                              height: 6)).fill()
                }
              }
              (picked.contains(pick) ? Self.knotPicked : Self.knotFill).setFill()
              let size: CGFloat = knot.interpolation == .held ? 7 : 8
              let square = NSRect(x: at.x - size / 2,
                                  y: at.y - size / 2,
                                  width: size,
                                  height: size)
              if knot.interpolation == .curve { NSBezierPath(ovalIn: square).fill() }
              else { NSBezierPath(rect: square).fill() }
            }
          }
          else
          {
            c.color.withAlphaComponent(0.8).setFill()
            for q in c.samples
            {
              let p = point(q.x, q.y)
              NSRect(x: p.x - 2,
                     y: p.y - 2,
                     width: 4,
                     height: 4).fill()
            }
          }
        }

        if case let .box(from, to, _) = modal
        {
          let rect = NSRect(x: min(from.x, to.x),
                            y: min(from.y, to.y),
                            width: abs(to.x - from.x),
                            height: abs(to.y - from.y))
          Self.accent.withAlphaComponent(0.15).setFill()
          rect.fill()
          Self.accent.setStroke()
          NSBezierPath(rect: rect).stroke()
        }
        NSGraphicsContext.restoreGraphicsState()

        // The playhead.
        let px = point(time, 0).x.rounded()
        if px >= g.minX
        {
          Self.accent.setFill()
          NSRect(x: px - 1,
                 y: g.minY,
                 width: 2,
                 height: g.height).fill()
          let label = "\(Int(time.rounded(.down)))" as NSString
          let size = label.size(withAttributes: Self.playhead)
          let tag = NSRect(x: px - size.width / 2 - 6,
                           y: 1,
                           width: size.width + 12,
                           height: Self.rulerHeight - 2)
          NSBezierPath(roundedRect: tag,
                       xRadius: 4,
                       yRadius: 4).fill()
          label.draw(at: NSPoint(x: tag.midX - size.width / 2, y: tag.midY - size.height / 2),
                     withAttributes: Self.playhead)
        }

        // The channel list, with each curve's swatch and name, dimmed while it is in hiddenCurves and marked when it is
        // baked.
        Self.channelBackground.setFill()
        NSRect(x: 0,
               y: 0,
               width: Self.channelWidth,
               height: bounds.height).fill()
        for (r, c) in curves.enumerated()
        {
          let top = Self.rulerHeight + CGFloat(r) * Self.rowHeight
          guard top < bounds.height else { break }

          let off = hiddenCurves.contains(c.id)
          c.color.withAlphaComponent(off ? 0.25 : 1).setFill()
          NSRect(x: 8,
                 y: top + 6,
                 width: 8,
                 height: 8).fill()
          // An avar reads as its joint and channel, and anything else reads as its prim and attribute.
          let text = "\(owner(c))  \(c.title)\(c.spline == nil ? "  baked" : "")" as NSString
          text.draw(at: NSPoint(x: 22, y: top + 4), withAttributes: off ? Self.dim : Self.label)
        }
        if curves.isEmpty
        {
          ("select something animated" as NSString).draw(at: NSPoint(x: 10, y: Self.rulerHeight + 6),
                                                         withAttributes: Self.dim)
        }
      }
    }
  }
#endif
