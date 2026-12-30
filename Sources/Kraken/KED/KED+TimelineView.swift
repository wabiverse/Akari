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
import SwiftCrossUI
#if os(macOS)
  import AppKit
  import AppKitBackend
#else
  import UIKit
#endif

extension Kraken
{
  /// Playback controls over a ruler of frames to scrub.
  @MainActor
  struct TimelineView: View
  {
    @State private var timeline: Timeline
    @State private var job: RenderJob
    @State private var keyframes: Keyframes
    /// The sound button redraws with the preferences, which hold the one mute that everything shares.
    @State private var preferences = Preferences.shared
    let layout: Layout
    /// The height below the header, or 0 when it is collapsed to just the header.
    let bodyHeight: Double?
    /// The area it shows in, and which editor to show. Nil follows the timeline.
    let slot: AreaSlot
    let shown: Timeline.Editor?
    static let headerHeight = 26

    static let rulerHeight = 46
    static let height = headerHeight + rulerHeight

    init(timeline: Timeline,
         job: RenderJob,
         layout: Layout,
         bodyHeight: Double? = Double(TimelineView.rulerHeight),
         slot: AreaSlot = .bottom,
         shown: Timeline.Editor? = nil)
    {
      self.bodyHeight = bodyHeight
      self.slot = slot
      self.shown = shown
      _timeline = State(wrappedValue: timeline)
      _job = State(wrappedValue: job)
      _keyframes = State(wrappedValue: layout.keyframes)
      self.layout = layout
    }

    /// Auto keying keys every edit on the current frame.
    private var autoKeyButton: some View
    {
      Circle()
        .fill(keyframes.autoKey ? Color(srgbRed: 0.88, green: 0.27, blue: 0.27) : Color(srgbWhite: 0.55))
        .frame(width: 9, height: 9)
        .frame(width: 24, height: 20)
        .background(RoundedRectangle(cornerRadius: 4).fill(keyframes.autoKey ? Color(srgbWhite: 0.42) : Properties.field))
        .onTapGesture { keyframes.autoKey.toggle() }
    }

    private var showsSequence: Bool
    {
      (bodyHeight ?? 1) > 0 && (shown ?? timeline.editor) == .sequence
    }

    /// The header row of buttons and fields. A narrow area keeps them side by side at the area's leading edge,
    /// cuts them at its trailing edge, and scrolls them sideways.
    private var header: some View
    {
      let row = Strip(spacing: 6, fill: 2, 4)
      {
        AreaKindButton(layout: layout, slot: slot)
        HStack(spacing: 6)
        {
          TransportButton(preferences.values.sound.isMuted ? "speaker.slash.fill" : "headphones",
                          name: "Play Sound",
                          active: !preferences.values.sound.isMuted)
          {
            preferences.binding(\.sound.isMuted).wrappedValue.toggle()
          }
          #if os(macOS)
            if showsSequence { SequenceStripTools(layout: layout) }
          #endif
        }

        Spacer()

        HStack(spacing: 1)
        {
          TransportButton("backward.end.fill", name: "First Frame") { timeline.jump(toEnd: false) }
          TransportButton("backward.frame.fill", name: "Previous Frame") { timeline.step(by: -1) }
          TransportButton(timeline.isPlaying
            && timeline.isReversed ? "pause.fill" : "arrowtriangle.left.fill",
            name: "Play Backward",
            active: timeline.isPlaying
              && timeline.isReversed) { timeline.toggle(reverse: true) }
          TransportButton(timeline.isPlaying
            && !timeline.isReversed ? "pause.fill" : "arrowtriangle.right.fill",
            name: "Play",
            active: timeline.isPlaying && !timeline.isReversed) { timeline.toggle() }
          TransportButton("forward.frame.fill", name: "Next Frame") { timeline.step(by: 1) }
          TransportButton("forward.end.fill", name: "Last Frame") { timeline.jump(toEnd: true) }
          autoKeyButton
        }

        Spacer()

        HStack(spacing: 6)
        {
          #if os(macOS)
            if showsSequence { SequenceZoomTools() }
          #endif
          NumberField(value: Binding(get: { timeline.frame }, set: { timeline.seek(to: $0) }),
                      width: 64,
                      live: true,
                      fallback: job.frameStart)
            .environment(\.propertyLabel, "Frame")
        }
        HStack(spacing: 1)
        {
          NumberField(value: job.$frameStart,
                      label: "Start",
                      width: 92,
                      fallback: RenderJob.factory.frameStart)
          NumberField(value: job.$frameEnd,
                      label: "End",
                      width: 92,
                      fallback: RenderJob.factory.frameEnd)
        }
        .cornerRadius(4)
      }
      .padding(.horizontal, 6)

      // The background stays put behind the row, so only the buttons fade at the edges.
      return row
        .headerRow(height: Double(Self.headerHeight))
        .background(Properties.region)
    }

    var body: some View
    {
      // Everything sits at the area's leading edge, so nothing slides sideways while the area narrows.
      Strip(.vertical,
            alignment: .leading,
            fill: 1)
      {
        header

        let editor = shown ?? timeline.editor

        if (bodyHeight ?? 1) > 0, editor == .dopeSheet
        {
          #if os(macOS)
            NativeDopeSheet(layout: layout,
                            timeline: timeline,
                            start: { job.frameStart },
                            end: { job.frameEnd })
              .frame(height: bodyHeight)
          #endif
        }
        else if (bodyHeight ?? 1) > 0, editor == .splines
        {
          #if os(macOS)
            NativeSplineEditor(layout: layout,
                               timeline: timeline,
                               start: { job.frameStart },
                               end: { job.frameEnd })
              .frame(height: bodyHeight)
          #endif
        }
        else if (bodyHeight ?? 1) > 0, editor == .sequence
        {
          #if os(macOS)
            NativeSequenceTracks(layout: layout,
                                 timeline: timeline,
                                 start: { job.frameStart },
                                 end: { job.frameEnd })
              .frame(height: bodyHeight)
          #endif
        }
        else if (bodyHeight ?? 1) > 0
        {
          TimelineRuler(frame: timeline.frame,
                        start: job.frameStart,
                        end: job.frameEnd)
          { timeline.seek(to: $0) }
            .frame(height: bodyHeight)
        }
      }
    }
  }

  @MainActor
  struct TransportButton: View
  {
    let symbol: () -> String
    let name: String
    let active: Bool
    let action: () -> Void

    @State private var hovered = false

    init(_ symbol: @autoclosure @escaping () -> String,
         name: String,
         active: Bool = false,
         action: @escaping () -> Void)
    {
      self.symbol = symbol
      self.name = name
      self.active = active
      self.action = action
    }

    var body: some View
    {
      SymbolIcon(symbol(),
                 size: 9,
                 white: 0.85)
        .frame(width: 24, height: 20)
        .background(RoundedRectangle(cornerRadius: 4)
          .fill(active ? Properties.accent : hovered ? Properties.fieldHover : Properties.field))
        .tip(name)
        .onHover { hovered = $0 }
        .onTapGesture { action() }
    }
  }

  /// Frame numbers along the top with the playhead over them. A click or drag moves the playhead.
  @MainActor
  struct TimelineRuler: View
  {
    let frame: () -> Int
    let start: () -> Int
    let end: () -> Int
    let scrub: (Int) -> Void

    init(frame: @autoclosure @escaping () -> Int,
         start: @autoclosure @escaping () -> Int,
         end: @autoclosure @escaping () -> Int,
         scrub: @escaping (Int) -> Void)
    {
      self.frame = frame
      self.start = start
      self.end = end
      self.scrub = scrub
    }

    var body: some View
    {
      NativeView(make: { RulerView() },
                 update: { [frame, start, end, scrub] view in
                   view.read = { (frame(), start(), max(end(), start())) }
                   view.onScrub = scrub
                   view.poll()
                 },
                 size: { ViewSize($0.width ?? 400, $0.height ?? Double(TimelineView.rulerHeight)) })
    }
  }

  /// Draws the ruler and turns a press or drag along it into a frame.
  final class RulerView: CanvasView
  {
    var current = 0
    var start = 1
    var end = 250
    var read: () -> (frame: Int, start: Int, end: Int) = { (0, 1, 250) }
    var onScrub: (Int) -> Void = { _ in }

    private let ticker = Ticker()

    #if os(macOS)
      override func viewDidMoveToWindow()
      {
        super.viewDidMoveToWindow()
        ticker.run(window != nil) { [weak self] in self?.poll() }
      }
    #else
      override func didMoveToWindow()
      {
        super.didMoveToWindow()
        ticker.run(window != nil) { [weak self] in self?.poll() }
      }
    #endif

    /// Redraws only when what it shows has changed.
    func poll()
    {
      let now = read()
      guard now.frame != current
        || now.start != start
        || now.end != end else { return }
      (current, start, end) = now
      invalidate()
    }

    private static let numbers = 20.0
    private static let background = PlatformColor(white: 0.157, alpha: 1)
    private static let band = PlatformColor(white: 0.19, alpha: 1)
    private static let outside = PlatformColor(white: 0, alpha: 0.18)
    private static let tick = PlatformColor(white: 0.24, alpha: 1)
    private static let accent = PlatformColor(srgbRed: 0.278, green: 0.447, blue: 0.702, alpha: 1)
    private static let label: [NSAttributedString.Key: Any] = [
      .font: PlatformFont.systemFont(ofSize: 10),
      .foregroundColor: PlatformColor(white: 0.7, alpha: 1),
    ]
    private static let playhead: [NSAttributedString.Key: Any] = [
      .font: PlatformFont.systemFont(ofSize: 10, weight: .medium),
      .foregroundColor: PlatformColor.white,
    ]

    /// The frames shown, which are the scene's range with a little room on either side.
    private var shown: (lo: Double, hi: Double)
    {
      let pad = max(Double(end - start) * 0.02, 2)
      return (Double(start) - pad, Double(end) + pad)
    }

    private func x(_ frame: Double) -> CGFloat
    {
      let shown = shown
      return CGFloat((frame - shown.lo) / (shown.hi - shown.lo)) * bounds.width
    }

    override func pointerDown(at point: CGPoint)
    {
      scrub(at: point)
    }

    override func pointerDragged(to point: CGPoint)
    {
      scrub(at: point)
    }

    private func scrub(at point: CGPoint)
    {
      let shown = shown
      let fraction = Double(point.x / max(bounds.width, 1))
      let frame = Int((shown.lo + fraction * (shown.hi - shown.lo)).rounded())
      guard frame != current else { return }
      current = frame
      invalidate()
      onScrub(frame)
    }

    override func draw(_: CGRect)
    {
      Self.background.setFill()
      bounds.fill()
      Self.band.setFill()
      CGRect(x: 0,
             y: 0,
             width: bounds.width,
             height: Self.numbers).fill()

      let pixelsPerFrame = Double(bounds.width) / (shown.hi - shown.lo)
      let steps = [
        1,
        2,
        5,
        10,
        20,
        25,
        50,
        100,
        200,
        250,
        500,
        1000,
        2000,
        5000,
        10000,
      ]
      let step = steps.first { Double($0) * pixelsPerFrame >= 56 } ?? 10000
      var frame = (Int(shown.lo.rounded(.up)) / step) * step
      while Double(frame) <= shown.hi
      {
        let px = x(Double(frame)).rounded() + 0.5
        Self.tick.setFill()
        CGRect(x: px - 0.5,
               y: Self.numbers,
               width: 1,
               height: bounds.height - Self.numbers).fill()
        let text = "\(frame)" as NSString
        let size = text.size(withAttributes: Self.label)

        // Labels at the ends stay inside the ruler instead of being cut off by its edge.
        let left = min(max(px - size.width / 2, 2), bounds.width - size.width - 2)
        text.draw(at: CGPoint(x: left, y: (Self.numbers - size.height) / 2), withAttributes: Self.label)
        frame += step
      }

      Self.outside.setFill()
      CGRect(x: 0,
             y: Self.numbers,
             width: x(Double(start)),
             height: bounds.height - Self.numbers).fill()
      let endX = x(Double(end) + 1)
      CGRect(x: endX,
             y: Self.numbers,
             width: bounds.width - endX,
             height: bounds.height - Self.numbers).fill()

      let px = x(Double(current)).rounded()
      Self.accent.setFill()
      CGRect(x: px - 1,
             y: Self.numbers,
             width: 2,
             height: bounds.height - Self.numbers).fill()
      let text = "\(current)" as NSString
      let size = text.size(withAttributes: Self.playhead)
      let tagWidth = size.width + 12
      let tag = CGRect(x: min(max(px - tagWidth / 2, 0), bounds.width - tagWidth),
                       y: 1,
                       width: tagWidth,
                       height: Self.numbers - 2)
      PlatformBezierPath(roundedRect: tag,
                         xRadius: 4,
                         yRadius: 4).fill()
      text.draw(at: CGPoint(x: tag.midX - size.width / 2, y: tag.midY - size.height / 2),
                withAttributes: Self.playhead)
    }
  }
}
