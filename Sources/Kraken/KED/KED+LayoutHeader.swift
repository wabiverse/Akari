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

extension Kraken
{
  /// The 3D viewport's header, with the mode, the view, select, add and object menus, and the shading buttons.
  struct LayoutHeader
  {
    let layout: Kraken.Layout
    /// The area the header is in.
    var slot = AreaSlot.center
    /// Set for an extra viewport, which only shows its editor button and shading.
    var extra: ExtraViewport?
  }

  #if os(macOS)
    final class LayoutHeaderView: NSView, DrawsWords, DrawsIcons
    {
      static let height: CGFloat = 26

      private let layout: Layout
      var slot = AreaSlot.center
      var extra: ExtraViewport?
      private var timer: Timer?
      private var targets: [(CGRect, () -> Void)] = []
      private var hovered: CGPoint?
      /// The names of the buttons that only draw an icon, for their tooltips.
      private var names: [(CGRect, PropertyHelp)] = []
      private var named: CGRect?
      private var written: [(String, CGRect)] = []
      /// How far the header is scrolled sideways when its buttons are wider than the area.
      private var scroll: CGFloat = 0
      private var tracking: NSTrackingArea?

      private static let background = NSColor(white: 0.19, alpha: 1)
      private static let button = NSColor(white: 0.27, alpha: 1)
      private static let ink = NSColor(white: 0.88, alpha: 1)
      private static let accent = NSColor(red: 0.278, green: 0.447, blue: 0.702, alpha: 1)
      private static let font = NSFont.systemFont(ofSize: 11)
      /// The width of the arrow beside a button that opens its options.
      private static let arrow: CGFloat = 16

      init(layout: Layout)
      {
        self.layout = layout
        super.init(frame: .zero)
        let timer = Timer(timeInterval: 0.1, repeats: true)
        { [weak self] _ in
          MainActor.assumeIsolated { self?.needsDisplay = true }
        }

        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
      }

      @available(*, unavailable)
      required init?(coder _: NSCoder)
      {
        fatalError("init(coder:) is not supported")
      }

      var words: [(text: String, frame: CGRect)]
      {
        written.map { ($0.0, $0.1.offsetBy(dx: -scroll, dy: 0)) }
      }

      var icons: [(name: String, frame: CGRect)]
      {
        names.map { ($0.1.name, $0.0.offsetBy(dx: -scroll, dy: 0)) }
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

      override func updateTrackingAreas()
      {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds,
                                  options: [
                                    .mouseMoved,
                                    .mouseEnteredAndExited,
                                    .activeInKeyWindow,
                                  ],
                                  owner: self,
                                  userInfo: nil)
        addTrackingArea(area)
        tracking = area
      }

      override func mouseMoved(with event: NSEvent)
      {
        hovered = convert(event.locationInWindow, from: nil)
        needsDisplay = true

        // The buttons are drawn in one view, so the tooltip starts over as the pointer goes from one to the next.
        let under = names.first { isHovered($0.0) }
        guard under?.0 != named else { return }

        named = under?.0
        if let under
        {
          PropertyTooltip.shared.schedule(under.1,
                                          over: self,
                                          part: under.0.offsetBy(dx: -scroll, dy: 0))
        }
        else { PropertyTooltip.shared.cancel(for: self) }
      }

      /// Names a button that only draws an icon.
      private func name(_ rect: CGRect,
                        _ title: String,
                        _ summary: String = "")
      {
        var help = PropertyHelp(name: title, summary: summary)
        help.isIcon = true
        names.append((rect, help))
      }

      /// The wheel and the trackpad scroll the header sideways when its buttons run past the area's right edge.
      override func scrollWheel(with event: NSEvent)
      {
        let overflow = max(naturalWidth() - bounds.width, 0)
        guard overflow > 0
        else
        {
          super.scrollWheel(with: event)
          return
        }

        let sideways = abs(event.scrollingDeltaX) >= abs(event.scrollingDeltaY) ? event.scrollingDeltaX : event.scrollingDeltaY
        let step = event.hasPreciseScrollingDeltas ? sideways : sideways * 12
        scroll = min(max(scroll - step, 0), overflow)
        needsDisplay = true
      }

      override func mouseExited(with _: NSEvent)
      {
        hovered = nil
        named = nil
        PropertyTooltip.shared.cancel(for: self)
        needsDisplay = true
      }

      override func mouseDown(with event: NSEvent)
      {
        var p = convert(event.locationInWindow, from: nil)
        p.x += scroll
        PropertyTooltip.shared.cancel(for: self)
        targets.first { $0.0.contains(p) }?.1()
        needsDisplay = true
      }

      private func pop(_ kind: LayoutView.Menu,
                       under r: CGRect)
      {
        guard let viewport = layout.viewport else { return }
        MenuPanel.show(viewport.menu(kind),
                       at: CGPoint(x: r.minX - scroll + 12, y: r.maxY + 12),
                       in: self)
      }

      private func label(_ title: String,
                         in r: CGRect,
                         color: NSColor = ink)
      {
        written.append((title, r))
        let attributes: [NSAttributedString.Key: Any] = [
          .font: Self.font,
          .foregroundColor: color,
        ]
        let size = (title as NSString).size(withAttributes: attributes)
        (title as NSString).draw(at: CGPoint(x: r.midX - size.width / 2, y: r.midY - size.height / 2),
                                 withAttributes: attributes)
      }

      private func width(_ title: String) -> CGFloat
      {
        (title as NSString).size(withAttributes: [.font: Self.font]).width
      }

      private func fill(_ r: CGRect,
                        _ color: NSColor,
                        radius: CGFloat = 4)
      {
        color.setFill()
        NSBezierPath(roundedRect: r,
                     xRadius: radius,
                     yRadius: radius).fill()
      }

      private func isHovered(_ r: CGRect) -> Bool
      {
        hovered.map { r.contains(CGPoint(x: $0.x + scroll, y: $0.y)) } ?? false
      }

      /// The menus that follow the mode, which change with the tab and the mode.
      private var menus: [(String, LayoutView.Menu)]
      {
        layout.tab == .sculpting
          ? [
            ("View", .sculptView),
            ("Sculpt", .sculpt),
            ("Mask", .mask),
            ("Add", .sculptAdd),
          ]
          : [
            ("View", .view),
            ("Select", .select),
            ("Add", .add),
            layout.mode == .edit ? ("Mesh", .mesh) : ("Object", .object),
          ]
          + (layout.mode == .edit ? [
            ("Edge", LayoutView.Menu.edge),
            ("UV", .unwrap),
          ] : [])
      }

      /// The width every button needs side by side, with the same gaps that `draw` leaves between them.
      /// When the area is narrower than this, the buttons keep their places and run past its right edge.
      private func naturalWidth() -> CGFloat
      {
        let start: CGFloat = 6 + AreaKindButton.width + 8
        if extra != nil { return start + 8 + 26 * 4 + 8 }

        let sculpting = layout.tab == .sculpting
        var left = start + width(layout.modeName) + 48 + 10
        if layout.mode == .edit, !sculpting { left += 24 * 3 + 10 }
        left += menus.reduce(0) { $0 + width($1.0) + 16 + 2 }

        let right = sculpting
          ? 26 * CGFloat(SculptShading.allCases.count)
          : 26 * 4 + 8 + 26 + (8 + 26 + Self.arrow) * 2 + (layout.shading == .materialPreview ? Self.arrow : 0)
        return left + 12 + right + 8
      }

      override func draw(_: NSRect)
      {
        Self.background.setFill()
        bounds.fill()
        targets = []
        names = []
        written = []

        // Every button keeps its place at the area's leading edge. A narrow area shows the
        // header's start and hides the rest past its right edge, where scrolling reaches it.
        let natural = naturalWidth()
        scroll = min(max(scroll, 0), max(natural - bounds.width, 0))
        let maxX = max(bounds.width, natural)
        NSGraphicsContext.current?.cgContext.translateBy(x: -scroll, y: 0)
        defer
        {
          NSGraphicsContext.current?.cgContext.translateBy(x: scroll, y: 0)
          EdgeFade.draw(in: bounds,
                        color: Self.background,
                        leading: scroll > 0,
                        trailing: scroll < natural - bounds.width)
        }

        let y: CGFloat = 3
        let h: CGFloat = Self.height - 6
        var x: CGFloat = 6

        let kindRect = CGRect(x: x,
                              y: y,
                              width: AreaKindButton.width,
                              height: h)
        AreaKindButtonView.draw(layout.areaKind(in: slot),
                                in: kindRect,
                                hovered: isHovered(kindRect))
        targets.append((kindRect, { [weak self] in
          guard let self else { return }
          AreaKindMenu.show(for: slot,
                            layout: layout,
                            at: CGPoint(x: kindRect.minX - scroll + 12, y: kindRect.maxY + 12),
                            in: self)
        }))
        name(kindRect, "Editor", "Picks what this area shows")
        x = kindRect.maxX + 8

        if let extra
        {
          drawShadingButtons(right: maxX - 8,
                             y: y,
                             h: h,
                             shown: extra.shading) { extra.setShading($0) }
          return
        }

        let sculpting = layout.tab == .sculpting
        let mode = layout.modeName

        // The mode's icon comes before its name, and it is the same icon the mode's menu shows.
        let modeRect = CGRect(x: x,
                              y: y,
                              width: width(mode) + 48,
                              height: h)
        fill(modeRect, isHovered(modeRect) ? Self.button.highlight(withLevel: 0.1) ?? Self.button : Self.button)
        layout.modeIcon.draw(in: CGRect(x: modeRect.minX + 6,
                                        y: modeRect.midY - 6.5,
                                        width: 13,
                                        height: 13),
                             color: Self.ink)
        label(mode,
              in: CGRect(x: modeRect.minX + 24,
                         y: modeRect.minY,
                         width: width(mode),
                         height: modeRect.height))
        AreaKindButtonView.drawArrow(at: CGPoint(x: modeRect.maxX - 10, y: modeRect.midY), color: Self.ink)
        targets.append((modeRect, { [weak self] in self?.pop(.mode, under: modeRect) }))
        x = modeRect.maxX + 10

        if layout.mode == .edit, !sculpting
        {
          for (i, select) in [SelectMode.vertex, .edge, .face].enumerated()
          {
            let r = CGRect(x: x + CGFloat(i) * 24,
                           y: y,
                           width: 24,
                           height: h)
            fill(r,
                 layout.selectMode == select ? Self.accent : isHovered(r) ? Self.button.highlight(withLevel: 0.1)! : Self.button,
                 radius: 3)
            drawSelectIcon(select, in: r.insetBy(dx: 6, dy: 4))
            targets.append((r, { [weak self] in self?.layout.setSelectMode(select) }))
            name(r, [
              "Vertices",
              "Edges",
              "Faces",
            ][i])
          }

          x += 24 * 3 + 10
        }

        for (title, kind) in menus
        {
          let r = CGRect(x: x,
                         y: y,
                         width: width(title) + 16,
                         height: h)
          if isHovered(r) { fill(r, Self.button) }
          label(title, in: r)
          targets.append((r, { [weak self] in self?.pop(kind, under: r) }))
          x = r.maxX + 2
        }

        var right = maxX - 8

        // The sculpt viewport has looks of its own in place of the scene's shading and overlays.
        if sculpting
        {
          let sculpt = layout.sculpt
          let looks = SculptShading.allCases
          let group = CGRect(x: right - 26 * CGFloat(looks.count),
                             y: y,
                             width: 26 * CGFloat(looks.count),
                             height: h)
          fill(group, Self.button)
          for (i, look) in looks.enumerated()
          {
            let r = CGRect(x: group.minX + CGFloat(i) * 26,
                           y: y,
                           width: 26,
                           height: h)
            if sculpt.shading == look { fill(r, Self.accent, radius: 3) }
            else if isHovered(r) { fill(r, Self.button.highlight(withLevel: 0.12)!, radius: 3) }
            drawSymbol(look.symbol, in: CGRect(x: r.midX - 6.5,
                                               y: r.midY - 6.5,
                                               width: 13,
                                               height: 13))
            targets.append((r, { sculpt.shading = look }))
            name(r, look.rawValue)
          }

          return
        }

        if layout.shading == .materialPreview
        {
          let sky = arrowRect(right: right,
                              y: y,
                              h: h)
          draw(arrow: sky, isOpen: layout.showsShadingOptions)
          targets.append((sky, { [weak self] in self?.layout.showsShadingOptions.toggle() }))
          name(sky, "Shading Options", "Picks the sky that lights the material preview")
          right = sky.minX
        }

        right = drawShadingButtons(right: right,
                                   y: y,
                                   h: h,
                                   shown: layout.shading) { [weak self] in self?.layout.setShading($0) }

        let xray = CGRect(x: right - 26,
                          y: y,
                          width: 26,
                          height: h)
        fill(xray, layout.xray ? Self.accent : Self.button)
        drawXrayIcon(in: xray.insetBy(dx: 7, dy: 4))
        targets.append((xray, { [weak self] in self?.layout.xray.toggle() }))
        name(xray, "X-Ray", "Shows what lies behind the surface")
        right = xray.minX - 8

        let options = arrowRect(right: right,
                                y: y,
                                h: h)
        draw(arrow: options, isOpen: layout.showsOverlayOptions)
        targets.append((options, { [weak self] in self?.layout.showsOverlayOptions.toggle() }))
        name(options, "Overlay Options", "Picks what is drawn over the scene")

        let overlays = CGRect(x: options.minX - 26,
                              y: y,
                              width: 26,
                              height: h)
        fill(overlays, layout.overlays ? Self.accent : Self.button)
        drawOverlayIcon(in: overlays.insetBy(dx: 6, dy: 4))
        targets.append((overlays, { [weak self] in self?.layout.overlays.toggle() }))
        name(overlays, "Overlays", "Shows the grid, lights and outlines over the scene")
        right = overlays.minX - 8

        let parts = arrowRect(right: right,
                              y: y,
                              h: h)
        draw(arrow: parts, isOpen: layout.showsGizmoOptions)
        targets.append((parts, { [weak self] in self?.layout.showsGizmoOptions.toggle() }))
        name(parts, "Gizmo Options", "Picks which gizmos show")

        let gizmos = CGRect(x: parts.minX - 26,
                            y: y,
                            width: 26,
                            height: h)
        fill(gizmos, layout.gizmos.shown ? Self.accent : Self.button)
        drawSymbol("move.3d", in: gizmos.insetBy(dx: 6, dy: 4))
        targets.append((gizmos, { [weak self] in self?.layout.gizmos.shown.toggle() }))
        name(gizmos, "Gizmos", "Shows the axes, the view buttons and the handles of the tools")
      }

      /// Where the arrow beside a button goes that opens its options.
      private func arrowRect(right: CGFloat,
                             y: CGFloat,
                             h: CGFloat) -> CGRect
      {
        CGRect(x: right - Self.arrow,
               y: y,
               width: Self.arrow,
               height: h)
      }

      private func draw(arrow r: CGRect,
                        isOpen: Bool)
      {
        fill(r, isOpen || isHovered(r) ? Self.button.highlight(withLevel: 0.12) ?? Self.button : Self.button)
        AreaKindButtonView.drawArrow(at: CGPoint(x: r.midX, y: r.midY), color: Self.ink)
      }

      private func drawSymbol(_ name: String,
                              in r: CGRect)
      {
        let configuration = NSImage.SymbolConfiguration(pointSize: 11, weight: .regular)
          .applying(NSImage.SymbolConfiguration(paletteColors: [Self.ink]))
        guard let image = NSImage(systemSymbolName: name,
                                  accessibilityDescription: nil)?.withSymbolConfiguration(configuration)
        else { return }

        let size = image.size
        let scale = min(r.width / size.width, r.height / size.height, 1)
        let drawn = CGSize(width: size.width * scale, height: size.height * scale)
        image.draw(in: CGRect(x: r.midX - drawn.width / 2,
                              y: r.midY - drawn.height / 2,
                              width: drawn.width,
                              height: drawn.height),
                   from: .zero,
                   operation: .sourceOver,
                   fraction: 1,
                   respectFlipped: true,
                   hints: nil)
      }

      private func drawSelectIcon(_ mode: SelectMode,
                                  in r: CGRect)
      {
        let square = NSBezierPath(rect: r)
        Self.ink.withAlphaComponent(0.5).setStroke()
        square.lineWidth = 1
        square.stroke()
        Self.ink.setFill()
        Self.ink.setStroke()
        switch mode
        {
          case .vertex:
            NSBezierPath(ovalIn: CGRect(x: r.minX - 2.5,
                                        y: r.maxY - 2.5,
                                        width: 5,
                                        height: 5)).fill()
          case .edge:
            let edge = NSBezierPath()
            edge.move(to: CGPoint(x: r.minX, y: r.maxY))
            edge.line(to: CGPoint(x: r.maxX, y: r.maxY))
            edge.lineWidth = 2.5
            edge.stroke()
          case .face:
            NSBezierPath(rect: r.insetBy(dx: 2, dy: 2)).fill()
        }
      }

      /// Draws the shading buttons up to `right` and returns where they start.
      @discardableResult
      private func drawShadingButtons(right: CGFloat,
                                      y: CGFloat,
                                      h: CGFloat,
                                      shown: ViewportShading,
                                      set: @escaping (ViewportShading) -> Void) -> CGFloat
      {
        let modes: [ViewportShading] = [
          .wireframe,
          .solid,
          .materialPreview,
          .rendered,
        ]
        let group = CGRect(x: right - 26 * 4,
                           y: y,
                           width: 26 * 4,
                           height: h)
        fill(group, Self.button)
        for (i, shading) in modes.enumerated()
        {
          let r = CGRect(x: group.minX + CGFloat(i) * 26,
                         y: y,
                         width: 26,
                         height: h)
          if shown == shading { fill(r, Self.accent, radius: 3) }
          else if isHovered(r) { fill(r, Self.button.highlight(withLevel: 0.12)!, radius: 3) }
          drawShadingIcon(shading, in: CGRect(x: r.midX - 6.5,
                                              y: r.midY - 6.5,
                                              width: 13,
                                              height: 13))
          targets.append((r, { set(shading) }))
          name(r, [
            "Wireframe",
            "Solid",
            "Material Preview",
            "Rendered",
          ][i])
        }

        return group.minX - 8
      }

      private func drawShadingIcon(_ shading: ViewportShading,
                                   in r: CGRect)
      {
        let circle = NSBezierPath(ovalIn: r)
        circle.lineWidth = 1.2
        Self.ink.setStroke()
        switch shading
        {
          case .wireframe:
            circle.stroke()
            let lines = NSBezierPath(ovalIn: r.insetBy(dx: r.width * 0.3, dy: 0))
            lines.move(to: CGPoint(x: r.minX, y: r.midY))
            lines.line(to: CGPoint(x: r.maxX, y: r.midY))
            lines.lineWidth = 1
            lines.stroke()
          case .solid:
            Self.ink.setFill()
            circle.fill()
          case .materialPreview:
            circle.stroke()
            NSGraphicsContext.saveGraphicsState()
            circle.addClip()
            Self.ink.setFill()
            CGRect(x: r.minX,
                   y: r.minY,
                   width: r.width / 2,
                   height: r.height / 2).fill()
            CGRect(x: r.midX,
                   y: r.midY,
                   width: r.width / 2,
                   height: r.height / 2).fill()
            NSGraphicsContext.restoreGraphicsState()
          case .rendered:
            NSGradient(starting: NSColor.white, ending: NSColor(white: 0.35, alpha: 1))?
              .draw(in: circle, relativeCenterPosition: NSPoint(x: -0.4, y: 0.4))
        }
      }

      private func drawXrayIcon(in r: CGRect)
      {
        let back = NSBezierPath(rect: CGRect(x: r.minX + 4,
                                             y: r.minY,
                                             width: r.width - 4,
                                             height: r.height - 4))
        let front = NSBezierPath(rect: CGRect(x: r.minX,
                                              y: r.minY + 4,
                                              width: r.width - 4,
                                              height: r.height - 4))
        Self.ink.setStroke()
        back.lineWidth = 1
        back.stroke()
        Self.ink.withAlphaComponent(0.4).setFill()
        front.fill()
        front.stroke()
      }

      private func drawOverlayIcon(in r: CGRect)
      {
        Self.ink.setStroke()
        for dx in [
          0.0,
          r.width * 0.4,
        ]
        {
          let circle = NSBezierPath(ovalIn: CGRect(x: r.minX + dx,
                                                   y: r.minY + 1,
                                                   width: r.width * 0.6,
                                                   height: r.width * 0.6))
          circle.lineWidth = 1.2
          circle.stroke()
        }
      }
    }
  #endif
}

#if os(macOS)
  extension Kraken.LayoutHeader: NSViewRepresentable
  {
    func makeNSView(context _: Context) -> Kraken.LayoutHeaderView
    {
      let view = Kraken.LayoutHeaderView(layout: layout)
      view.slot = slot
      view.extra = extra
      return view
    }

    func updateNSView(_ view: Kraken.LayoutHeaderView,
                      context _: Context)
    {
      view.slot = slot
      view.extra = extra
      view.needsDisplay = true
    }

    func sizeThatFits(_ proposal: ProposedViewSize,
                      nsView _: Kraken.LayoutHeaderView,
                      context _: Context) -> ViewSize
    {
      ViewSize(proposal.width ?? 800, Double(Kraken.LayoutHeaderView.height))
    }

    static func dismantleNSView(_ nsView: Kraken.LayoutHeaderView,
                                coordinator _: Void)
    {
      MainActor.assumeIsolated { nsView.stop() }
    }
  }
#else
  extension Kraken.LayoutHeader: View
  {
    var body: some View
    {
      EmptyView()
    }
  }
#endif
