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
#if os(macOS)
  import AppKit

  extension Kraken.ImageCanvas
  {
    private enum Paint
    {
      static let ground = NSColor(white: 0.19, alpha: 1)
      static let sheet = NSColor(white: 0.24, alpha: 1)
      static let grid = NSColor(white: 0.32, alpha: 1)
      static let wideGrid = NSColor(white: 0.38, alpha: 1)
      static let border = NSColor(white: 0.5, alpha: 1)
      static let line = NSColor(white: 0, alpha: 1)
      static let quietLine = NSColor(white: 0.58, alpha: 0.9)
      static let picked = NSColor(srgbRed: 1, green: 0.63, blue: 0.16, alpha: 1)
      static let seam = NSColor(srgbRed: 0.86, green: 0.18, blue: 0.1, alpha: 1)
      static let button = NSColor(white: 0.14, alpha: 0.75)
      static let litButton = NSColor(white: 0.42, alpha: 0.75)
    }

    override func draw(_ dirty: NSRect)
    {
      Paint.ground.setFill()
      dirty.fill()
      guard let context = NSGraphicsContext.current?.cgContext else { return }

      let corner = onScreen(Place(0, 1))
      let other = onScreen(Place(1, 0))
      let sheet = CGRect(x: corner.x,
                         y: corner.y,
                         width: other.x - corner.x,
                         height: other.y - corner.y)
      if let picture = session.picture { draw(picture, in: sheet, context) }
      else { drawGrid(in: sheet) }

      if showsLines { drawUVs(context) }
      drawModal()
      showBrush()
      drawButtons()
    }

    private func draw(_ picture: Kraken.Picture,
                      in sheet: CGRect,
                      _ context: CGContext)
    {
      guard let image = picture.image else { return }

      context.saveGState()
      // texels stay square once they are large enough to be told apart
      context.interpolationQuality = zoom > 2 ? .none : .medium
      context.translateBy(x: sheet.minX, y: sheet.maxY)
      context.scaleBy(x: 1, y: -1)
      context.draw(image, in: CGRect(origin: .zero, size: sheet.size))
      context.restoreGState()

      Paint.border.setStroke()
      NSBezierPath(rect: sheet.insetBy(dx: -0.5, dy: -0.5)).stroke()
    }

    /// The square the uvs lie in when there is no picture, split into eighths.
    private func drawGrid(in sheet: CGRect)
    {
      Paint.sheet.setFill()
      sheet.fill()

      for i in 1 ..< 8
      {
        let share = CGFloat(i) / 8
        let path = NSBezierPath()
        path.move(to: CGPoint(x: sheet.minX + sheet.width * share, y: sheet.minY))
        path.line(to: CGPoint(x: sheet.minX + sheet.width * share, y: sheet.maxY))
        path.move(to: CGPoint(x: sheet.minX, y: sheet.minY + sheet.height * share))
        path.line(to: CGPoint(x: sheet.maxX, y: sheet.minY + sheet.height * share))
        (i % 4 == 0 ? Paint.wideGrid : Paint.grid).setStroke()
        path.stroke()
      }

      Paint.border.setStroke()
      NSBezierPath(rect: sheet).stroke()
    }

    // MARK: uvs

    private func drawUVs(_ context: CGContext)
    {
      guard let chart = session.chart else { return }

      let map = chart.map
      let spots = map.places.map(onScreen(_:))
      let faces = session.shownFaces
      let isEditing = layout?.mode == .edit
      let picked = isEditing ? session.picked : []

      fill(picked,
           map,
           faces,
           spots,
           context)

      var plain: [CGPoint] = []
      var chosen: [CGPoint] = []
      var seams: [CGPoint] = []
      let points = map.points
      for (a, b) in lines
      {
        let ends = [
          spots[a],
          spots[b],
        ]
        if picked.contains(a), picked.contains(b) { chosen += ends }
        else if isEditing, chart.seams.contains(Kraken.Edge(points[a], points[b])) { seams += ends }
        else { plain += ends }
      }
      stroke(plain,
             isEditing ? Paint.line : Paint.quietLine,
             1,
             context)
      stroke(seams,
             Paint.seam,
             1.5,
             context)
      stroke(chosen,
             Paint.picked,
             1.5,
             context)

      if isEditing, session.mode == .vertex
      {
        drawCorners(map,
                    faces,
                    spots,
                    context)
      }
    }

    private func fill(_ picked: Set<Int>,
                      _ map: Kraken.UVMap,
                      _ faces: [Int],
                      _ spots: [CGPoint],
                      _ context: CGContext)
    {
      guard !picked.isEmpty else { return }

      for f in faces
      {
        let corners = map.corners(of: f)
        guard corners.allSatisfy(picked.contains) else { continue }

        context.addLines(between: corners.map { spots[$0] })
        context.closePath()
      }
      context.setFillColor(Paint.picked.withAlphaComponent(0.2).cgColor)
      context.fillPath()
    }

    private func drawCorners(_ map: Kraken.UVMap,
                             _ faces: [Int],
                             _ spots: [CGPoint],
                             _ context: CGContext)
    {
      let seen = bounds.insetBy(dx: -4, dy: -4)
      var plain: [CGRect] = []
      var chosen: [CGRect] = []
      for f in faces
      {
        for c in map.corners(of: f) where seen.contains(spots[c])
        {
          let isPicked = session.picked.contains(c)
          let r: CGFloat = isPicked ? 2.5 : 1.5
          let dot = CGRect(x: spots[c].x - r,
                           y: spots[c].y - r,
                           width: r * 2,
                           height: r * 2)
          if isPicked { chosen.append(dot) } else { plain.append(dot) }
        }
      }

      context.setFillColor(Paint.line.cgColor)
      context.fill(plain)
      context.setFillColor(Paint.picked.cgColor)
      context.fill(chosen)
    }

    private func stroke(_ ends: [CGPoint],
                        _ color: NSColor,
                        _ width: CGFloat,
                        _ context: CGContext)
    {
      guard !ends.isEmpty else { return }

      context.setStrokeColor(color.cgColor)
      context.setLineWidth(width)
      context.strokeLineSegments(between: ends)
    }

    // MARK: what the pointer does

    private func drawModal()
    {
      switch modal
      {
        case let .box(from, to, _):
          let a = onScreen(from)
          let b = onScreen(to)
          let path = NSBezierPath(rect: CGRect(corner: a, b))
          NSColor.white.withAlphaComponent(0.08).setFill()
          path.fill()
          path.setLineDash([4, 3],
                           count: 2,
                           phase: 0)
          NSColor.white.withAlphaComponent(0.8).setStroke()
          path.stroke()
        case let .change(change,
                         _,
                         axis,
                         typed,
                         _):
          if let axis { drawGuide(along: axis) }
          write(readout(change, axis, typed), at: CGPoint(x: 10, y: bounds.maxY - 22))
        default: break
      }
    }

    private func drawGuide(along axis: Axis)
    {
      guard let pivot = session.pivot else { return }

      let p = onScreen(pivot)
      let path = NSBezierPath()
      switch axis
      {
        case .x:
          path.move(to: CGPoint(x: 0, y: p.y))
          path.line(to: CGPoint(x: bounds.maxX, y: p.y))
          Kraken.LayoutView.axisColors[0].setStroke()
        case .y:
          path.move(to: CGPoint(x: p.x, y: 0))
          path.line(to: CGPoint(x: p.x, y: bounds.maxY))
          Kraken.LayoutView.axisColors[1].setStroke()
      }
      path.stroke()
    }

    private func readout(_ change: Change,
                         _ axis: Axis?,
                         _ typed: String) -> String
    {
      let amount = amount(of: change, axis, typed)
      let along = axis.map { $0 == .x ? " along X" : " along Y" } ?? ""
      return switch change
      {
        case .move: String(format: "Move  X %.4f  Y %.4f", amount.step.x, amount.step.y) + along
        case .turn: String(format: "Rotate  %.2f°", amount.turn * 180 / .pi)
        case .scale: String(format: "Scale  X %.4f  Y %.4f", amount.scale.x, amount.scale.y) + along
      }
    }

    private func write(_ text: String,
                       at p: CGPoint)
    {
      let look: [NSAttributedString.Key: Any] = [
        .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular),
        .foregroundColor: NSColor(white: 0.95, alpha: 1),
      ]
      (text as NSString).draw(at: p, withAttributes: look)
    }

    /// Shows the circle that the brush paints in.
    private func showBrush()
    {
      var spot: Kraken.BrushRing.Spot?
      if isPainting, !session.isSampling, isInside, let painting = layout?.painting, painting.showsRing
      {
        spot = Kraken.BrushRing.Spot(center: SIMD3(mouse.x, mouse.y, 0),
                                     normal: SIMD3(0, 0, 1),
                                     radius: painting.radius)
      }
      ring.show(spot, over: self) { CGPoint(x: $0.x, y: $0.y) }
    }

    private func drawButtons()
    {
      for button in ViewButton.allCases
      {
        let r = rect(of: button)
        (hovered == button ? Paint.litButton : Paint.button).setFill()
        NSBezierPath(ovalIn: r).fill()

        let look = NSImage.SymbolConfiguration(pointSize: 12, weight: .regular)
          .applying(NSImage.SymbolConfiguration(paletteColors: [NSColor(white: 0.95, alpha: 1)]))
        guard let image = NSImage(systemSymbolName: button.symbol, accessibilityDescription: nil)?
          .withSymbolConfiguration(look) else { continue }

        image.draw(in: CGRect(x: r.midX - image.size.width / 2,
                              y: r.midY - image.size.height / 2,
                              width: image.size.width,
                              height: image.size.height),
                   from: .zero,
                   operation: .sourceOver,
                   fraction: 1,
                   respectFlipped: true,
                   hints: nil)
      }
    }
  }
#endif
