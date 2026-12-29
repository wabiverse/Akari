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
#else
  import UIKit
#endif

extension Kraken.LayoutView
{
  private typealias HUD = Kraken.GameSession.HUD

  /// The metals and shadows the whole hud is drawn in.
  private enum Ink
  {
    static let gold = SIMD3(0.79, 0.67, 0.44)
    static let bronze = SIMD3(0.42, 0.34, 0.21)
    static let parchment = SIMD3(0.93, 0.89, 0.79)
    static let night = SIMD3(0.03, 0.028, 0.025)
    static let drained = SIMD3(0.86, 0.72, 0.38)
  }

  /// The bars, slots, lock on dot, boss bar and banner that a game script shows over the viewport.
  func drawGameHUD()
  {
    let hud = layout.game.hud
    guard let context = drawingContext else { return }

    // Everything is laid out for a view 900 points tall, and grows or shrinks with the real view.
    let scale = min(max(bounds.height / 900, 0.7), 1.6)

    // A blow that lands tints the edges of the view for a moment. This draws under the bars so they stay readable.
    if let flash = hud.flash, flash.w > 0
    {
      glow(context,
           at: CGPoint(x: bounds.midX, y: bounds.midY),
           radius: hypot(bounds.width, bounds.height) / 2,
           SIMD3(flash.x, flash.y, flash.z),
           inner: 0,
           outer: min(max(flash.w, 0), 1) * 0.55)
    }

    // A fade to black, and the bars a cutscene plays between. These draw under the words so a banner still reads over
    // them.
    if hud.dark > 0
    {
      context.setFillColor(color(.zero).withAlphaComponent(min(hud.dark, 1)).cgColor)
      context.fill(bounds)
    }
    if hud.curtain > 0
    {
      let tall = bounds.height * 0.11 * min(hud.curtain, 1)
      context.setFillColor(color(.zero).cgColor)
      context.fill(CGRect(x: 0,
                          y: 0,
                          width: bounds.width,
                          height: tall))
      context.fill(CGRect(x: 0,
                          y: bounds.maxY - tall,
                          width: bounds.width,
                          height: tall))
    }
    if let runes = hud.runes
    {
      drawRunes(context,
                runes,
                gained: hud.gained,
                scale)
    }

    // The bars over the enemies, held to the same frame as the mark.
    if !hud.bars.isEmpty, let camera
    {
      for (bar, point) in zip(hud.bars, layout.engine.overlayPoints)
      {
        guard let at = camera.project(point), bounds.contains(at) else { continue }

        drawBar(context,
                bar,
                at: at,
                scale)
      }
    }

    // The mark as it stood when the shown frame was drawn, so it sits still on the enemy in that frame.
    if hud.mark != nil, let mark = layout.engine.overlayMark, let point = camera?.project(mark)
    {
      drawMark(context,
               at: point,
               scale)
    }
    if !hud.meters.isEmpty
    {
      drawMeters(context,
                 hud.meters,
                 scale)
    }
    if !hud.slots.isEmpty
    {
      drawSlots(context,
                hud.slots,
                scale)
    }
    if !hud.caption.isEmpty
    {
      words(hud.caption,
            at: CGPoint(x: bounds.midX, y: bounds.maxY - 150 * scale),
            size: 17 * scale,
            Ink.parchment,
            anchor: 0.5)
    }
    if let boss = hud.boss
    {
      drawBoss(context,
               boss,
               posture: hud.posture,
               scale)
    }
    if let prompt = hud.prompt, prompt.shown > 0
    {
      faded(context, prompt.shown)
      {
        drawPrompt(context,
                   prompt,
                   scale)
      }
    }
    if let item = hud.item, item.shown > 0
    {
      faded(context, item.shown)
      {
        drawItem(context,
                 item,
                 scale)
      }
    }
    if let menu = hud.menu, menu.shown > 0
    {
      faded(context, menu.shown)
      {
        drawMenu(context,
                 menu,
                 scale)
      }
    }
    if let banner = hud.banner, !banner.text.isEmpty, banner.shown > 0
    {
      faded(context, banner.shown)
      {
        drawBanner(context,
                   banner,
                   scale)
      }
    }
  }

  // MARK: prompts

  /// Draws everything in `body` as one picture, faded in by `shown`.
  private func faded(_ context: CGContext,
                     _ shown: Double,
                     _ body: () -> Void)
  {
    context.saveGState()
    context.setAlpha(CGFloat(min(max(shown, 0), 1)))
    context.beginTransparencyLayer(auxiliaryInfo: nil)
    body()
    context.endTransparencyLayer()
    context.restoreGState()
  }

  /// A dark band that fades out to both sides, for a line of words to sit on.
  private func band(_ context: CGContext,
                    _ frame: CGRect,
                    _ strength: Double)
  {
    sweep(context,
          from: CGPoint(x: frame.minX, y: frame.midY),
          to: CGPoint(x: frame.maxX, y: frame.midY),
          [
            (0, Ink.night, 0),
            (0.2, Ink.night, strength),
            (0.8, Ink.night, strength),
            (1, Ink.night, 0),
          ],
          over: frame)
  }

  /// The key to press and what it does, shown low in the middle.
  private func drawPrompt(_ context: CGContext,
                          _ prompt: HUD.Notice,
                          _ scale: CGFloat)
  {
    let frame = CGRect(x: bounds.midX - 210 * scale,
                       y: bounds.maxY - 206 * scale,
                       width: 420 * scale,
                       height: 40 * scale)
    band(context, frame, 0.78)

    let size = 20 * scale
    let font = PlatformFont(name: "Baskerville", size: size) ?? PlatformFont.systemFont(ofSize: size)
    #if os(macOS)
      let icon = layout.game.pad.flatMap
      { pad in
        Kraken.PadIcon.image(prompt.key,
                             pad.family,
                             size: 25 * scale,
                             color: color(Ink.parchment))
      }
    #else
      let icon: UIImage? = nil
    #endif
    let keyWide = prompt.key.isEmpty
      ? 0
      : icon?.size.width ?? max((prompt.key as NSString).size(withAttributes: [.font: font]).width + 14 * scale, 27 * scale)
    let gap = keyWide > 0 ? 12 * scale : 0
    let wide = (prompt.text as NSString).size(withAttributes: [
      .font: font,
      .kern: 0.6,
    ]).width
    let start = frame.midX - (keyWide + gap + wide) / 2
    if let icon
    {
      let place = CGRect(x: start,
                         y: frame.midY - icon.size.height / 2,
                         width: icon.size.width,
                         height: icon.size.height)
      #if os(macOS)
        icon.draw(in: place,
                  from: .zero,
                  operation: .sourceOver,
                  fraction: 1,
                  respectFlipped: true,
                  hints: nil)
      #else
        icon.draw(in: place)
      #endif
    }
    else if keyWide > 0
    {
      let cap = CGRect(x: start,
                       y: frame.midY - 13.5 * scale,
                       width: keyWide,
                       height: 27 * scale)
      let path = CGPath(roundedRect: cap,
                        cornerWidth: 4 * scale,
                        cornerHeight: 4 * scale,
                        transform: nil)
      context.setFillColor(color(Ink.night).cgColor)
      context.addPath(path)
      context.fillPath()
      context.setStrokeColor(color(Ink.gold).cgColor)
      context.setLineWidth(1.2 * scale)
      context.addPath(path)
      context.strokePath()
      words(prompt.key,
            at: CGPoint(x: cap.midX, y: frame.midY - size * 0.6),
            size: size * 0.95,
            Ink.parchment,
            anchor: 0.5,
            spacing: 0)
    }
    words(prompt.text,
          at: CGPoint(x: start + keyWide + gap, y: frame.midY - size * 0.62),
          size: size,
          Ink.parchment)
  }

  /// The picture and the name of an item that was just picked up, shown where the prompt was.
  private func drawItem(_ context: CGContext,
                        _ item: HUD.Notice,
                        _ scale: CGFloat)
  {
    let frame = CGRect(x: bounds.midX - 260 * scale,
                       y: bounds.maxY - 316 * scale,
                       width: 520 * scale,
                       height: 92 * scale)
    band(context, frame, 0.82)
    for y in [
      frame.minY,
      frame.maxY - 1 * scale,
    ]
    {
      let rail = CGRect(x: frame.minX,
                        y: y,
                        width: frame.width,
                        height: 1 * scale)
      sweep(context,
            from: CGPoint(x: rail.minX, y: rail.midY),
            to: CGPoint(x: rail.maxX, y: rail.midY),
            [
              (0, Ink.gold, 0),
              (0.5, Ink.gold, 0.8),
              (1, Ink.gold, 0),
            ],
            over: rail)
    }
    drawIcon(context,
             item.icon,
             in: CGRect(x: frame.midX - 130 * scale,
                        y: frame.midY - 32 * scale,
                        width: 64 * scale,
                        height: 64 * scale))
    words(item.text,
          at: CGPoint(x: frame.midX - 42 * scale, y: frame.midY - 17 * scale),
          size: 27 * scale,
          Ink.parchment)
  }

  // MARK: runes

  /// The banked runes, at the bottom right on a dark strip that fades out to the left, with what was just won shown
  /// above them.
  private func drawRunes(_ context: CGContext,
                         _ runes: Int,
                         gained: Int,
                         _ scale: CGFloat)
  {
    let strip = CGRect(x: bounds.maxX - 230 * scale,
                       y: bounds.maxY - 74 * scale,
                       width: 200 * scale,
                       height: 34 * scale)
    sweep(context,
          from: CGPoint(x: strip.minX, y: strip.midY),
          to: CGPoint(x: strip.maxX, y: strip.midY),
          [
            (0, Ink.night, 0),
            (0.45, Ink.night, 0.6),
            (1, Ink.night, 0.75),
          ],
          over: strip)
    words(runes.formatted(),
          at: CGPoint(x: strip.maxX - 12 * scale, y: strip.minY + 5 * scale),
          size: 22 * scale,
          Ink.parchment,
          anchor: 1)
    if gained > 0
    {
      words("+" + gained.formatted(),
            at: CGPoint(x: strip.maxX - 12 * scale, y: strip.minY - 25 * scale),
            size: 17 * scale,
            Ink.gold,
            anchor: 1)
    }
  }

  // MARK: lock on

  /// A small white light with a soft halo, sitting on whatever the camera is locked on to.
  private func drawMark(_ context: CGContext,
                        at point: CGPoint,
                        _ scale: CGFloat)
  {
    glow(context,
         at: point,
         radius: 15 * scale,
         SIMD3(1, 0.94, 0.8),
         inner: 0.5,
         outer: 0)
    glow(context,
         at: point,
         radius: 5 * scale,
         SIMD3(1, 1, 0.98),
         inner: 1,
         outer: 0.25)
  }

  /// A small plain bar over an enemy's head, with its loss draining away in a pale color behind it.
  private func drawBar(_ context: CGContext,
                       _ bar: HUD.Bar,
                       at point: CGPoint,
                       _ scale: CGFloat)
  {
    let frame = CGRect(x: point.x - 42 * scale,
                       y: point.y - 2.5 * scale,
                       width: 84 * scale,
                       height: 5 * scale)
    context.setFillColor(color(Ink.night).withAlphaComponent(0.78).cgColor)
    context.fill(frame.insetBy(dx: -1.2 * scale, dy: -1.2 * scale))

    for (share, ink) in [
      (bar.trail, Ink.drained),
      (bar.value, SIMD3(0.66, 0.1, 0.08)),
    ] where share > 0
    {
      context.setFillColor(color(ink).cgColor)
      context.fill(CGRect(x: frame.minX,
                          y: frame.minY,
                          width: frame.width * CGFloat(min(share, 1)),
                          height: frame.height))
    }

    context.setStrokeColor(color(Ink.bronze).withAlphaComponent(0.9).cgColor)
    context.setLineWidth(0.8 * scale)
    context.stroke(frame.insetBy(dx: -1.2 * scale, dy: -1.2 * scale))
  }

  // MARK: the player's bars

  /// A medallion with the bars running out from it, each as long as its meter asks for.
  private func drawMeters(_ context: CGContext,
                          _ meters: [HUD.Meter],
                          _ scale: CGFloat)
  {
    let hub = CGPoint(x: 58 * scale, y: 70 * scale)
    var y = hub.y - 17 * scale
    for (i, meter) in meters.enumerated()
    {
      let tall = (i == 0 ? 10 : 8) * scale
      drawMeter(context,
                meter,
                in: CGRect(x: hub.x + 22 * scale,
                           y: y,
                           width: 300 * scale * CGFloat(meter.length),
                           height: tall),
                scale)
      y += tall + 6 * scale
    }

    // The medallion sits over the near ends of the bars.
    let ring = 27 * scale
    disc(context,
         hub,
         ring + 2 * scale,
         Ink.night,
         0.85)
    for (radius, width, color) in [
      (ring, 2.4, Ink.bronze),
      (ring - 1.2 * scale, 0.9, Ink.gold),
      (ring - 7 * scale, 0.8, Ink.bronze),
    ]
    {
      context.setStrokeColor(self.color(color).cgColor)
      context.setLineWidth(width * scale)
      context.strokeEllipse(in: CGRect(x: hub.x - radius,
                                       y: hub.y - radius,
                                       width: radius * 2,
                                       height: radius * 2))
    }

    // An ember with eight ashen rays stands inside it.
    for k in 0 ..< 8
    {
      let a = CGFloat(k) / 8 * 2 * .pi
      let long = (k % 2 == 0 ? 17 : 11) * scale
      let side = CGPoint(x: -sin(a) * 2.2 * scale, y: cos(a) * 2.2 * scale)
      let root = CGPoint(x: hub.x + cos(a) * 5 * scale, y: hub.y + sin(a) * 5 * scale)
      fill(context,
           [
             CGPoint(x: root.x + side.x, y: root.y + side.y),
             CGPoint(x: hub.x + cos(a) * long, y: hub.y + sin(a) * long),
             CGPoint(x: root.x - side.x, y: root.y - side.y),
           ],
           Ink.gold,
           0.9)
    }
    glow(context,
         at: hub,
         radius: 9 * scale,
         SIMD3(1, 0.62, 0.25),
         inner: 0.95,
         outer: 0)
  }

  /// A slim bar between two thin gold rails with a pointed far end, with its loss draining away in a pale color behind
  /// it.
  private func drawMeter(_ context: CGContext,
                         _ meter: HUD.Meter,
                         in frame: CGRect,
                         _ scale: CGFloat)
  {
    let tip = frame.height * 0.9

    func shape(_ share: CGFloat) -> CGPath
    {
      let end = frame.minX + frame.width * min(max(share, 0), 1)
      let path = CGMutablePath()
      path.move(to: CGPoint(x: frame.minX, y: frame.minY))
      path.addLine(to: CGPoint(x: max(end - tip, frame.minX), y: frame.minY))
      path.addLine(to: CGPoint(x: end, y: frame.midY))
      path.addLine(to: CGPoint(x: max(end - tip, frame.minX), y: frame.maxY))
      path.addLine(to: CGPoint(x: frame.minX, y: frame.maxY))
      path.closeSubpath()
      return path
    }

    context.setFillColor(color(Ink.night).withAlphaComponent(0.72).cgColor)
    context.addPath(shape(1))
    context.fillPath()

    if meter.trail > meter.value
    {
      context.setFillColor(color(Ink.drained).withAlphaComponent(0.85).cgColor)
      context.addPath(shape(CGFloat(meter.trail)))
      context.fillPath()
    }

    if meter.value > 0
    {
      context.saveGState()
      context.addPath(shape(CGFloat(meter.value)))
      context.clip()
      let light = meter.color + (SIMD3<Double>.one - meter.color) * 0.28
      sweep(context,
            from: CGPoint(x: frame.midX, y: frame.minY),
            to: CGPoint(x: frame.midX, y: frame.maxY),
            [
              (0, light, 1),
              (0.35, meter.color, 1),
              (1, meter.color * 0.42, 1),
            ])
      context.restoreGState()
    }

    // The rails run past the bar and close on a small diamond.
    context.setStrokeColor(color(Ink.bronze).cgColor)
    context.setLineWidth(1.6 * scale)
    context.addPath(shape(1))
    context.strokePath()
    context.setStrokeColor(color(Ink.gold).withAlphaComponent(0.9).cgColor)
    context.setLineWidth(0.7 * scale)
    context.addPath(shape(1))
    context.strokePath()
    diamond(context,
            CGPoint(x: frame.maxX + 3.5 * scale, y: frame.midY),
            3.2 * scale,
            Ink.gold)
  }

  // MARK: the slots

  /// Four framed slots in a cross, with what each hand holds at the sides and the item at hand under them.
  private func drawSlots(_ context: CGContext,
                         _ slots: [HUD.Slot],
                         _ scale: CGFloat)
  {
    let wide = 52 * scale
    let tall = 66 * scale
    let middle = CGPoint(x: 126 * scale, y: bounds.maxY - 150 * scale)
    for slot in slots
    {
      let offset = switch slot.place
      {
        case .up: CGPoint(x: 0, y: -tall * 0.82)
        case .left: CGPoint(x: -wide * 1.12, y: 0)
        case .right: CGPoint(x: wide * 1.12, y: 0)
        case .down: CGPoint(x: 0, y: tall * 0.82)
      }
      let frame = CGRect(x: middle.x + offset.x - wide / 2,
                         y: middle.y + offset.y - tall / 2,
                         width: wide,
                         height: tall)
      drawSlot(context,
               slot,
               in: frame,
               scale)
    }
  }

  private func drawSlot(_ context: CGContext,
                        _ slot: HUD.Slot,
                        in frame: CGRect,
                        _ scale: CGFloat)
  {
    /// The frame's corners are cut, and the inside darkens toward its edges.
    func cut(_ rect: CGRect,
             _ corner: CGFloat) -> CGPath
    {
      let path = CGMutablePath()
      path.addLines(between: [
        CGPoint(x: rect.minX + corner, y: rect.minY),
        CGPoint(x: rect.maxX - corner, y: rect.minY),
        CGPoint(x: rect.maxX, y: rect.minY + corner),
        CGPoint(x: rect.maxX, y: rect.maxY - corner),
        CGPoint(x: rect.maxX - corner, y: rect.maxY),
        CGPoint(x: rect.minX + corner, y: rect.maxY),
        CGPoint(x: rect.minX, y: rect.maxY - corner),
        CGPoint(x: rect.minX, y: rect.minY + corner),
      ])
      path.closeSubpath()
      return path
    }

    let corner = 7 * scale
    context.saveGState()
    context.addPath(cut(frame, corner))
    context.clip()
    context.setFillColor(color(Ink.night).withAlphaComponent(0.6).cgColor)
    context.fill(frame)
    glow(context,
         at: CGPoint(x: frame.midX, y: frame.midY),
         radius: frame.height * 0.7,
         SIMD3(0.3, 0.26, 0.19),
         inner: slot.isLit ? 0.55 : 0.2,
         outer: 0)
    context.restoreGState()

    for (inset, width, ink, alpha) in [
      (0.0, 2.0, Ink.bronze, 0.95),
      (1.0, 0.8, Ink.gold, slot.isLit ? 0.95 : 0.45),
      (4.5, 0.5, Ink.bronze, 0.8),
    ]
    {
      context.setStrokeColor(color(ink).withAlphaComponent(alpha).cgColor)
      context.setLineWidth(width * scale)
      context.addPath(cut(frame.insetBy(dx: inset * scale, dy: inset * scale), corner - inset * scale * 0.4))
      context.strokePath()
    }
    diamond(context,
            CGPoint(x: frame.midX, y: frame.minY),
            3 * scale,
            Ink.gold)
    diamond(context,
            CGPoint(x: frame.midX, y: frame.maxY),
            3 * scale,
            Ink.gold)

    context.saveGState()
    context.setAlpha(slot.isLit ? 1 : 0.35)
    drawIcon(context,
             slot.icon,
             in: frame.insetBy(dx: 9 * scale, dy: 9 * scale))
    context.restoreGState()

    if let count = slot.count
    {
      words("\(count)",
            at: CGPoint(x: frame.maxX - 7 * scale, y: frame.maxY - 22 * scale),
            size: 15 * scale,
            Ink.parchment,
            anchor: 1)
    }
  }

  /// The small pictures the slots show, drawn on a square 100 units wide.
  private func drawIcon(_ context: CGContext,
                        _ icon: HUD.Slot.Icon,
                        in frame: CGRect)
  {
    let side = min(frame.width, frame.height)
    context.saveGState()
    defer { context.restoreGState() }
    context.translateBy(x: frame.midX - side / 2,
                        y: frame.midY - side / 2)
    context.scaleBy(x: side / 100,
                    y: side / 100)

    func poly(_ points: [(Double, Double)],
              _ ink: SIMD3<Double>)
    {
      fill(context,
           points.map { CGPoint(x: $0.0, y: $0.1) },
           ink,
           1)
    }

    let steel = SIMD3(0.78, 0.79, 0.8)
    let shade = SIMD3(0.45, 0.46, 0.48)
    switch icon
    {
      case .none:
        break

      case .sword:
        // A long curved blade from the top right down to its guard, then a wrapped grip.
        let blade = CGMutablePath()
        blade.move(to: CGPoint(x: 30, y: 68))
        blade.addQuadCurve(to: CGPoint(x: 100, y: -8), control: CGPoint(x: 74, y: 34))
        blade.addQuadCurve(to: CGPoint(x: 37, y: 75), control: CGPoint(x: 84, y: 40))
        blade.closeSubpath()
        context.setFillColor(color(steel).cgColor)
        context.addPath(blade)
        context.fillPath()
        poly([
          (18, 62),
          (24, 57),
          (44, 77),
          (38, 82),
        ], Ink.gold)
        poly([
          (24, 70),
          (31, 77),
          (6, 106),
          (-2, 99),
        ], SIMD3(0.35, 0.2, 0.15))

      case .shield:
        let face = CGMutablePath()
        face.move(to: CGPoint(x: 50, y: -4))
        face.addQuadCurve(to: CGPoint(x: 92, y: 10), control: CGPoint(x: 72, y: 8))
        face.addQuadCurve(to: CGPoint(x: 50, y: 106), control: CGPoint(x: 94, y: 74))
        face.addQuadCurve(to: CGPoint(x: 8, y: 10), control: CGPoint(x: 6, y: 74))
        face.addQuadCurve(to: CGPoint(x: 50, y: -4), control: CGPoint(x: 28, y: 8))
        face.closeSubpath()
        context.saveGState()
        context.addPath(face)
        context.clip()
        sweep(context,
              from: CGPoint(x: 10, y: 0),
              to: CGPoint(x: 90, y: 100),
              [
                (0, SIMD3(0.92, 0.92, 0.93), 1),
                (0.5, shade, 1),
                (1, SIMD3(0.7, 0.71, 0.73), 1),
              ])
        context.restoreGState()

        // The grooves that fan out from its foot.
        context.setStrokeColor(color(SIMD3(0.2, 0.2, 0.22)).cgColor)
        context.setLineWidth(3)
        for x in [22.0, 50, 78]
        {
          context.move(to: CGPoint(x: 50, y: 92))
          context.addQuadCurve(to: CGPoint(x: x, y: 12), control: CGPoint(x: x, y: 55))
          context.strokePath()
        }
        context.addPath(face)
        context.setStrokeColor(color(steel).cgColor)
        context.setLineWidth(4)
        context.strokePath()

      case .fist:
        let skin = SIMD3(0.74, 0.58, 0.46)
        poly([
          (18, 34),
          (80, 28),
          (86, 66),
          (62, 84),
          (24, 80),
          (14, 58),
        ], skin)
        context.setStrokeColor(color(SIMD3(0.3, 0.2, 0.15)).cgColor)
        context.setLineWidth(3)
        for x in [34.0, 49, 64]
        {
          context.move(to: CGPoint(x: x, y: 32))
          context.addLine(to: CGPoint(x: x + 2, y: 56))
          context.strokePath()
        }
        poly([
          (26, 82),
          (62, 85),
          (60, 104),
          (28, 102),
        ], Ink.bronze)

      case .flask:
        // A round bottle with a red draught glowing in it.
        let glass = CGMutablePath()
        glass.move(to: CGPoint(x: 40, y: 10))
        glass.addLine(to: CGPoint(x: 60, y: 10))
        glass.addLine(to: CGPoint(x: 60, y: 34))
        glass.addCurve(to: CGPoint(x: 50, y: 100),
                       control1: CGPoint(x: 98, y: 50),
                       control2: CGPoint(x: 88, y: 100))
        glass.addCurve(to: CGPoint(x: 40, y: 34),
                       control1: CGPoint(x: 12, y: 100),
                       control2: CGPoint(x: 2, y: 50))
        glass.closeSubpath()
        context.setFillColor(color(SIMD3(0.36, 0.05, 0.04)).cgColor)
        context.addPath(glass)
        context.fillPath()
        glow(context,
             at: CGPoint(x: 50, y: 70),
             radius: 28,
             SIMD3(1, 0.42, 0.16),
             inner: 1,
             outer: 0)
        context.setStrokeColor(color(Ink.gold).cgColor)
        context.setLineWidth(4)
        context.addPath(glass)
        context.strokePath()
        poly([
          (36, 0),
          (64, 0),
          (62, 12),
          (38, 12),
        ], Ink.gold)

      case .torch:
        // A wrapped head burning on a wooden shaft.
        poly([
          (44, 50),
          (56, 50),
          (54, 100),
          (46, 100),
        ], SIMD3(0.34, 0.21, 0.12))
        glow(context,
             at: CGPoint(x: 50, y: 34),
             radius: 40,
             SIMD3(1, 0.5, 0.14),
             inner: 0.8,
             outer: 0)
        let fire = CGMutablePath()
        fire.move(to: CGPoint(x: 50, y: 2))
        fire.addCurve(to: CGPoint(x: 50, y: 58),
                      control1: CGPoint(x: 66, y: 22),
                      control2: CGPoint(x: 82, y: 52))
        fire.addCurve(to: CGPoint(x: 50, y: 2),
                      control1: CGPoint(x: 18, y: 52),
                      control2: CGPoint(x: 40, y: 28))
        context.setFillColor(color(SIMD3(1, 0.66, 0.24)).cgColor)
        context.addPath(fire)
        context.fillPath()

      case .rune:
        glow(context,
             at: CGPoint(x: 50, y: 50),
             radius: 42,
             SIMD3(1, 0.68, 0.3),
             inner: 0.7,
             outer: 0)
        poly([
          (50, 4),
          (60, 40),
          (96, 50),
          (60, 60),
          (50, 96),
          (40, 60),
          (4, 50),
          (40, 40),
        ], Ink.parchment)
    }
  }

  // MARK: the boss

  /// The boss's name over a long thin bar low in the middle of the view, with how near the boss is to breaking shown
  /// under it.
  private func drawBoss(_ context: CGContext,
                        _ boss: HUD.Meter,
                        posture: HUD.Meter?,
                        _ scale: CGFloat)
  {
    let width = min(bounds.width * 0.5, 760 * scale)
    let bar = CGRect(x: bounds.midX - width / 2,
                     y: bounds.maxY - 92 * scale,
                     width: width,
                     height: 9 * scale)

    words(boss.label,
          at: CGPoint(x: bar.minX + 2 * scale, y: bar.minY - 30 * scale),
          size: 20 * scale,
          Ink.parchment)
    if !boss.note.isEmpty
    {
      words(boss.note,
            at: CGPoint(x: bar.maxX - 2 * scale, y: bar.minY - 28 * scale),
            size: 18 * scale,
            Ink.parchment,
            anchor: 1)
    }

    func band(_ share: Double,
              _ ink: SIMD3<Double>,
              _ alpha: Double)
    {
      let filled = CGRect(x: bar.minX,
                          y: bar.minY,
                          width: bar.width * CGFloat(min(max(share, 0), 1)),
                          height: bar.height)
      context.setFillColor(color(ink).withAlphaComponent(alpha).cgColor)
      context.fill(filled)
    }

    band(1, Ink.night, 0.8)
    if boss.trail > boss.value { band(boss.trail, Ink.drained, 0.9) }
    sweep(context,
          from: CGPoint(x: bar.midX, y: bar.minY),
          to: CGPoint(x: bar.midX, y: bar.maxY),
          [
            (0, boss.color + (SIMD3<Double>.one - boss.color) * 0.2, 1),
            (0.4, boss.color, 1),
            (1, boss.color * 0.4, 1),
          ],
          over: CGRect(x: bar.minX,
                       y: bar.minY,
                       width: bar.width * CGFloat(min(max(boss.value, 0), 1)),
                       height: bar.height))

    for (grown, width, ink) in [
      (1.2, 1.6, Ink.bronze),
      (1.2, 0.6, Ink.gold),
    ]
    {
      context.setStrokeColor(color(ink).cgColor)
      context.setLineWidth(width * scale)
      context.stroke(bar.insetBy(dx: -grown * scale, dy: -grown * scale))
    }
    for x in [
      bar.minX - 7 * scale,
      bar.maxX + 7 * scale,
    ]
    {
      diamond(context,
              CGPoint(x: x, y: bar.midY),
              5.5 * scale,
              Ink.bronze)
      diamond(context,
              CGPoint(x: x, y: bar.midY),
              3.6 * scale,
              Ink.gold)
    }

    // It fills from the middle out toward both ends.
    if let posture
    {
      let share = CGFloat(min(max(posture.value, 0), 1))
      let y = bar.maxY + 9 * scale
      let half = bar.width * 0.3 * share
      context.setFillColor(color(Ink.night).withAlphaComponent(0.6).cgColor)
      context.fill(CGRect(x: bar.midX - bar.width * 0.3,
                          y: y,
                          width: bar.width * 0.6,
                          height: 3 * scale))
      sweep(context,
            from: CGPoint(x: bar.midX - half, y: y),
            to: CGPoint(x: bar.midX + half, y: y),
            [
              (0, posture.color, 1),
              (0.5, SIMD3(1, 0.96, 0.85), 1),
              (1, posture.color, 1),
            ],
            over: CGRect(x: bar.midX - half,
                         y: y,
                         width: half * 2,
                         height: 3 * scale))
    }
  }

  // MARK: the menu

  /// A title over rows to choose from, on a dark sheet that fades out toward the middle of the view.
  private func drawMenu(_ context: CGContext,
                        _ menu: HUD.Menu,
                        _ scale: CGFloat)
  {
    let left = 96 * scale
    let wide = 400 * scale
    let step = 46 * scale
    let head = 108 * scale
    let tall = head + step * CGFloat(menu.rows.count) + 70 * scale
    let top = bounds.midY - tall / 2
    let sheet = CGRect(x: 0,
                       y: 0,
                       width: left + wide + 260 * scale,
                       height: bounds.height)
    sweep(context,
          from: CGPoint(x: sheet.minX, y: sheet.midY),
          to: CGPoint(x: sheet.maxX, y: sheet.midY),
          [
            (0, Ink.night, 0.82),
            (0.55, Ink.night, 0.66),
            (1, Ink.night, 0),
          ],
          over: sheet)

    func rail(_ y: CGFloat)
    {
      let line = CGRect(x: left,
                        y: y,
                        width: wide,
                        height: 1 * scale)
      sweep(context,
            from: CGPoint(x: line.minX, y: line.midY),
            to: CGPoint(x: line.maxX, y: line.midY),
            [
              (0, Ink.gold, 0.85),
              (0.7, Ink.gold, 0.5),
              (1, Ink.gold, 0),
            ],
            over: line)
    }

    words(menu.title,
          at: CGPoint(x: left, y: top),
          size: 34 * scale,
          Ink.parchment,
          spacing: 1.2 * scale)
    words(menu.subtitle,
          at: CGPoint(x: left, y: top + 48 * scale),
          size: 17 * scale,
          Ink.gold)
    rail(top + 84 * scale)

    for (i, row) in menu.rows.enumerated()
    {
      let y = top + head + step * CGFloat(i)
      let isPicked = i == menu.picked
      let ink = row.isOpen ? Ink.parchment : Ink.parchment * 0.45
      if isPicked
      {
        let light = CGRect(x: left - 22 * scale,
                           y: y - 7 * scale,
                           width: wide + 44 * scale,
                           height: 38 * scale)
        sweep(context,
              from: CGPoint(x: light.minX, y: light.midY),
              to: CGPoint(x: light.maxX, y: light.midY),
              [
                (0, Ink.gold, 0),
                (0.12, Ink.gold, 0.3),
                (0.6, Ink.gold, 0.16),
                (1, Ink.gold, 0),
              ],
              over: light)
        diamond(context,
                CGPoint(x: left - 12 * scale, y: light.midY),
                4 * scale,
                Ink.gold)
      }
      words(row.text,
            at: CGPoint(x: left + 4 * scale, y: y),
            size: 21 * scale,
            ink)
      words(row.value,
            at: CGPoint(x: left + wide - 92 * scale, y: y),
            size: 21 * scale,
            ink,
            anchor: 1)
      if isPicked, row.isOpen, !row.next.isEmpty
      {
        words("›",
              at: CGPoint(x: left + wide - 62 * scale, y: y - 1 * scale),
              size: 21 * scale,
              Ink.gold,
              anchor: 0.5)
        words(row.next,
              at: CGPoint(x: left + wide - 8 * scale, y: y),
              size: 21 * scale,
              Ink.drained,
              anchor: 1)
      }
    }
    let foot = top + head + step * CGFloat(menu.rows.count) + 8 * scale
    rail(foot)
    words(menu.note,
          at: CGPoint(x: left, y: foot + 18 * scale),
          size: 16 * scale,
          Ink.parchment * 0.8)
  }

  // MARK: the banner

  /// Plain words over a dark band that fades out above and below.
  private func drawBanner(_ context: CGContext,
                          _ banner: HUD.Banner,
                          _ scale: CGFloat)
  {
    let tall = 150 * scale
    let band = CGRect(x: 0,
                      y: bounds.midY - tall / 2,
                      width: bounds.width,
                      height: tall)
    sweep(context,
          from: CGPoint(x: bounds.midX, y: band.minY),
          to: CGPoint(x: bounds.midX, y: band.maxY),
          [
            (0, Ink.night, 0),
            (0.3, Ink.night, 0.6),
            (0.7, Ink.night, 0.6),
            (1, Ink.night, 0),
          ],
          over: band)

    let lift = banner.subtitle.isEmpty ? 0 : 12 * scale
    let size = 54 * scale
    let top = bounds.midY - size * 0.62 - lift
    words(banner.text,
          at: CGPoint(x: bounds.midX, y: top),
          size: size,
          banner.color,
          anchor: 0.5,
          spacing: 3 * scale)

    if !banner.subtitle.isEmpty
    {
      words(banner.subtitle,
            at: CGPoint(x: bounds.midX, y: top + size * 1.28),
            size: 18 * scale,
            Ink.parchment * 0.85,
            anchor: 0.5,
            spacing: 2 * scale)
    }
  }

  // MARK: drawing

  private func color(_ rgb: SIMD3<Double>) -> PlatformColor
  {
    PlatformColor(red: rgb.x,
                  green: rgb.y,
                  blue: rgb.z,
                  alpha: 1)
  }

  /// Words in an old book face. `anchor` is 0 to start at the point, 0.5 to center on it, and 1 to end there.
  private func words(_ string: String,
                     at point: CGPoint,
                     size: CGFloat,
                     _ ink: SIMD3<Double>,
                     anchor: CGFloat = 0,
                     spacing: CGFloat = 0.6)
  {
    let font = PlatformFont(name: "Baskerville", size: size) ?? PlatformFont.systemFont(ofSize: size)
    var attributes: [NSAttributedString.Key: Any] = [
      .font: font,
      .foregroundColor: color(ink),
      .kern: spacing,
    ]
    let text = string as NSString
    let start = CGPoint(x: point.x - text.size(withAttributes: attributes).width * anchor, y: point.y)

    // A dark copy just under the words keeps them readable over a bright view.
    attributes[.foregroundColor] = PlatformColor(white: 0, alpha: 0.8)
    text.draw(at: CGPoint(x: start.x + 1, y: start.y + 1.5), withAttributes: attributes)
    attributes[.foregroundColor] = color(ink)
    text.draw(at: start,
              withAttributes: attributes)
  }

  private func fill(_ context: CGContext,
                    _ points: [CGPoint],
                    _ ink: SIMD3<Double>,
                    _ alpha: Double)
  {
    context.setFillColor(color(ink).withAlphaComponent(alpha).cgColor)
    context.addLines(between: points)
    context.closePath()
    context.fillPath()
  }

  private func disc(_ context: CGContext,
                    _ center: CGPoint,
                    _ radius: CGFloat,
                    _ ink: SIMD3<Double>,
                    _ alpha: Double)
  {
    context.setFillColor(color(ink).withAlphaComponent(alpha).cgColor)
    context.fillEllipse(in: CGRect(x: center.x - radius,
                                   y: center.y - radius,
                                   width: radius * 2,
                                   height: radius * 2))
  }

  private func diamond(_ context: CGContext,
                       _ center: CGPoint,
                       _ radius: CGFloat,
                       _ ink: SIMD3<Double>)
  {
    fill(context,
         [
           CGPoint(x: center.x - radius, y: center.y),
           CGPoint(x: center.x, y: center.y - radius),
           CGPoint(x: center.x + radius, y: center.y),
           CGPoint(x: center.x, y: center.y + radius),
         ],
         ink,
         1)
  }

  /// Colors blended along a line, over `area` when it is given, and over whatever is clipped when it isn't.
  private func sweep(_ context: CGContext,
                     from start: CGPoint,
                     to end: CGPoint,
                     _ stops: [(at: CGFloat, ink: SIMD3<Double>, alpha: Double)],
                     over area: CGRect? = nil)
  {
    guard let gradient = gradient(stops) else { return }

    context.saveGState()
    if let area { context.clip(to: area) }
    context.drawLinearGradient(gradient,
                               start: start,
                               end: end,
                               options: [
                                 .drawsBeforeStartLocation,
                                 .drawsAfterEndLocation,
                               ])
    context.restoreGState()
  }

  /// A round light, or a vignette when it is stronger at its edge.
  private func glow(_ context: CGContext,
                    at center: CGPoint,
                    radius: CGFloat,
                    _ ink: SIMD3<Double>,
                    inner: Double,
                    outer: Double)
  {
    let isVignette = outer > inner
    let between = isVignette ? inner : outer + (inner - outer) * 0.5
    let stops: [(at: CGFloat, ink: SIMD3<Double>, alpha: Double)] = [
      (0, ink, inner),
      (isVignette ? 0.45 : 0.35, ink, between),
      (1, ink, outer),
    ]
    guard let gradient = gradient(stops) else { return }

    context.drawRadialGradient(gradient,
                               startCenter: center,
                               startRadius: 0,
                               endCenter: center,
                               endRadius: radius,
                               options: [])
  }

  private func gradient(_ stops: [(at: CGFloat, ink: SIMD3<Double>, alpha: Double)]) -> CGGradient?
  {
    CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
               colors: stops.map { color($0.ink).withAlphaComponent($0.alpha).cgColor } as CFArray,
               locations: stops.map(\.at))
  }
}
