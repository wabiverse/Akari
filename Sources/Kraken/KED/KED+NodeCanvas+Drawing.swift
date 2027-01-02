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

  extension Kraken.NodeCanvas
  {
    enum Paint
    {
      static let ground = NSColor(white: 0.102, alpha: 1)
      static let dots = NSColor(white: 0.23, alpha: 1)
      static let body = NSColor(white: 0.19, alpha: 0.98)
      static let outline = NSColor(white: 0.06, alpha: 1)
      static let picked = NSColor(white: 0.96, alpha: 1)
      static let fault = NSColor(srgbRed: 0.9, green: 0.25, blue: 0.22, alpha: 1)
      static let field = NSColor(white: 0.32, alpha: 1)
      /// A value on one of its keys, and one between its keys.
      static let keyed = NSColor(srgbRed: 0.5, green: 0.44, blue: 0.16, alpha: 1)
      static let animated = NSColor(srgbRed: 0.27, green: 0.42, blue: 0.2, alpha: 1)
      static let fill = NSColor(srgbRed: 0.28, green: 0.45, blue: 0.7, alpha: 1)
      static let text = NSColor(white: 0.9, alpha: 1)
      static let dim = NSColor(white: 0.6, alpha: 1)

      /// What a value's field is filled with.
      static func field(_ key: Kraken.KeyState) -> NSColor
      {
        switch key
        {
          case .none: field
          case .keyed: keyed
          case .animated: animated
        }
      }

      static func color(_ kind: Kraken.Nodes.Kind) -> NSColor
      {
        switch kind
        {
          case .geometry: rgb(0.0, 0.84, 0.64)
          case .number: rgb(0.63, 0.63, 0.63)
          case .whole: rgb(0.35, 0.65, 0.4)
          case .vector: rgb(0.42, 0.42, 0.85)
          case .color: rgb(0.8, 0.78, 0.2)
          case .flag: rgb(0.82, 0.62, 0.85)
          case .text: rgb(0.42, 0.7, 1.0)
          case .flow: rgb(0.95, 0.95, 0.95)
          case .entity: rgb(0.95, 0.58, 0.28)
          case .pair: rgb(0.55, 0.45, 0.88)
          case .file: rgb(0.65, 0.4, 0.25)
          case .model: rgb(0.86, 0.5, 0.42)
          case .surface: rgb(0.35, 0.8, 0.4)
        }
      }

      static func color(_ tint: Board.Tint) -> NSColor
      {
        switch tint
        {
          case .group: rgb(0.22, 0.42, 0.26)
          case .shared: rgb(0.2, 0.42, 0.47)
          case .end: rgb(0.17, 0.17, 0.17)
          case .unknown: rgb(0.5, 0.15, 0.15)
          case let .category(category):
            switch category
            {
              case .input: rgb(0.48, 0.2, 0.28)
              case .mesh,
                   .shape: rgb(0.1, 0.43, 0.35)
              case .points,
                   .instances: rgb(0.16, 0.38, 0.45)
              case .attribute: rgb(0.24, 0.3, 0.52)
              case .math: rgb(0.17, 0.34, 0.47)
              case .surface: rgb(0.17, 0.4, 0.2)
              case .color: rgb(0.43, 0.42, 0.14)
              case .preview: rgb(0.25, 0.36, 0.4)
              case .texture: rgb(0.47, 0.3, 0.14)
              case .code: rgb(0.62, 0.3, 0.12)
              case .events: rgb(0.52, 0.13, 0.15)
              case .logic: rgb(0.3, 0.3, 0.34)
              case .actions: rgb(0.14, 0.32, 0.52)
              case .state: rgb(0.24, 0.42, 0.22)
            }
        }
      }

      private static func rgb(_ r: Double,
                              _ g: Double,
                              _ b: Double) -> NSColor
      {
        NSColor(srgbRed: r,
                green: g,
                blue: b,
                alpha: 1)
      }
    }

    override func draw(_ dirty: NSRect)
    {
      Paint.ground.setFill()
      dirty.fill()
      drawDots()

      guard session.graph != nil else { return }

      for wire in board.wires
      {
        draw(wire)
      }
      let seen = visible.insetBy(dx: -20, dy: -20)
      for box in board.boxes where box.frame.intersects(seen)
      {
        draw(box)
      }
      drawModal()
      drawTrail()
    }

    /// The dots behind everything, with every fifth one part of a wider grid. The dots of a grid fade out as they come
    /// close together, which leaves the wider one.
    private func drawDots()
    {
      let part = visible
      for level in 0 ..< 3
      {
        let step = Board.Metrics.step * pow(5, Double(level))
        let shown = ((step * zoom - Dots.closest) / Dots.fade).clamped(to: 0 ... 1)
        guard shown > 0 else { continue }

        Paint.dots.withAlphaComponent(shown * Dots.strength).setFill()
        dots(every: step, in: part).fill()
      }
    }

    private enum Dots
    {
      static let size = 1.7
      /// How far apart the dots of a grid are when they can no longer be seen, and how much further they show in full.
      static let closest = 7.0
      static let fade = 24.0
      /// How much of a dot one grid draws, so that a dot in two grids comes out brighter.
      static let strength = 0.8
    }

    private func dots(every step: Double,
                      in part: CGRect) -> NSBezierPath
    {
      let path = NSBezierPath()
      for x in stride(from: (part.minX / step).rounded(.down) * step,
                      through: part.maxX,
                      by: step)
      {
        for y in stride(from: (part.minY / step).rounded(.down) * step,
                        through: part.maxY,
                        by: step)
        {
          let p = onScreen(CGPoint(x: x, y: y))
          path.appendOval(in: CGRect(x: p.x - Dots.size / 2,
                                     y: p.y - Dots.size / 2,
                                     width: Dots.size,
                                     height: Dots.size))
        }
      }
      return path
    }

    // MARK: wires

    private func draw(_ wire: Kraken.Nodes.Wire)
    {
      guard let a = board.spot(of: wire.source), let b = board.spot(of: wire.end) else { return }

      // the wire that is being pulled off is drawn by the pointer instead
      if case let .wire(.source(source, _), old, _) = modal, old == wire.end, source == wire.source { return }

      let isNear = wire.source.node.map { session.picked.contains($0) } == true
        || session.picked.contains(wire.end.path)
      draw(from: a,
           to: b,
           session.shown?.kind(of: wire.source) ?? .number,
           isBright: isNear)
    }

    private func draw(from a: CGPoint,
                      to b: CGPoint,
                      _ kind: Kraken.Nodes.Kind,
                      isBright: Bool)
    {
      let c = Board.curve(a, b).map(onScreen(_:))
      let path = NSBezierPath()
      path.move(to: c[0])
      path.curve(to: c[3],
                 controlPoint1: c[1],
                 controlPoint2: c[2])
      guard path.bounds.insetBy(dx: -4, dy: -4).intersects(bounds) else { return }

      path.lineCapStyle = .round
      path.lineWidth = max(4 * zoom, 1.5)
      Paint.outline.setStroke()
      path.stroke()
      path.lineWidth = max((kind == .flow ? 2.6 : 2) * zoom, 1)
      let color = Paint.color(kind)
      (isBright ? color.highlight(withLevel: 0.35) ?? color : color).setStroke()
      path.stroke()
    }

    // MARK: boxes

    private func draw(_ box: Board.Box)
    {
      let r = onScreen(box.frame)
      let path: String? = if case let .node(path) = box.item { path } else { nil }
      let isPicked = path.map { session.picked.contains($0) } ?? false
      let fault = path.flatMap { session.report?.faults[$0] }
      let isMuted = box.node?.isMuted == true
      let round = 5 * zoom

      let context = NSGraphicsContext.current?.cgContext
      context?.saveGState()
      if isMuted { context?.setAlpha(0.5) }

      let body = NSBezierPath(roundedRect: r,
                              xRadius: round,
                              yRadius: round)
      Paint.body.setFill()
      body.fill()

      context?.saveGState()
      body.addClip()
      Paint.color(box.tint).setFill()
      onScreen(box.header).fill()
      context?.restoreGState()

      // far away only the boxes and their colors can be made out
      if zoom > 0.35 { drawWriting(box) }

      (fault != nil ? Paint.fault : isPicked ? Paint.picked : Paint.outline).setStroke()
      body.lineWidth = fault != nil || isPicked ? max(1.6 * zoom, 1.2) : 1
      body.stroke()
      for row in box.rows
      {
        drawSocket(row, of: box)
      }
      context?.restoreGState()

      if let fault, zoom > 0.35 { draw(fault: fault, under: r) }
    }

    private func drawWriting(_ box: Board.Box)
    {
      let mark = box.node?.inside != nil ? " ▸" : ""
      write(box.title + mark,
            in: onScreen(box.header).insetBy(dx: 8 * zoom, dy: 0),
            Paint.text,
            isBold: true)

      for row in box.rows
      {
        if row.showsValue { drawField(row, of: box) }
        else { drawLabel(row, of: box) }
      }
    }

    private func drawLabel(_ row: Board.Row,
                           of box: Board.Box)
    {
      let line = CGRect(x: box.frame.minX + 10,
                        y: box.frame.minY + row.y - Board.Metrics.row / 2,
                        width: box.frame.width - 20,
                        height: Board.Metrics.row)
      write(row.socket.title,
            in: onScreen(line),
            row.socket.name.isEmpty ? Paint.dim : Paint.text,
            isRight: !row.isInput)
    }

    private func drawField(_ row: Board.Row,
                           of box: Board.Box)
    {
      guard let plug = row.plug else { return }

      let field = onScreen(box.field(row))
      if Board.Metrics.isTall(row.socket) { drawLabel(row, of: box) }
      if row.socket.kind == .flag, row.socket.options.isEmpty { return drawCheck(plug, in: field) }

      let round = 3 * zoom
      let shape = NSBezierPath(roundedRect: field,
                               xRadius: round,
                               yRadius: round)
      Paint.field(plug.key).setFill()
      shape.fill()

      let inner = field.insetBy(dx: 6 * zoom, dy: 0)
      switch row.socket.kind
      {
        case _ where !row.socket.options.isEmpty:
          write(row.socket.options.contains(plug.value.text) ? plug.value.text.capitalized : row.socket.title,
                in: inner,
                Paint.text)
          write("▾",
                in: inner,
                Paint.dim,
                isRight: true)
        case .vector,
             .pair: drawVector(plug.value.vector, plug.socket.kind.parts, in: field)
        case .file:
          let name = URL(fileURLWithPath: plug.value.text).lastPathComponent
          write(plug.socket.title,
                Paint.dim,
                beside: plug.value.text.isEmpty ? "Choose…" : name,
                in: inner)
        case .model:
          write(plug.socket.title,
                Paint.dim,
                beside: Kraken.ModelMenu.title(plug.value.text) + " ▾",
                in: inner,
                plug.isMissingModel ? Paint.fault : Paint.text)
        case .color:
          write(plug.socket.title,
                in: CGRect(x: inner.minX,
                           y: inner.minY,
                           width: field.midX - inner.minX,
                           height: inner.height),
                Paint.text)
          let color = plug.value.vector
          NSColor(srgbRed: Self.display(color.x),
                  green: Self.display(color.y),
                  blue: Self.display(color.z),
                  alpha: 1).setFill()
          let swatch = CGRect(x: field.midX,
                              y: field.minY,
                              width: field.width / 2,
                              height: field.height)
          NSBezierPath(roundedRect: swatch,
                       xRadius: round,
                       yRadius: round).fill()
        case .text:
          write(plug.socket.title,
                Paint.dim,
                beside: plug.value.text,
                in: inner)
        default:
          drawShare(plug, in: field, shape)
          write(plug.socket.title,
                Paint.text,
                beside: Kraken.Nodes.text(plug.value.number),
                in: inner)
      }
    }

    /// How far along its range a number is, filled in behind it.
    private func drawShare(_ plug: Kraken.Nodes.Plug,
                           in field: CGRect,
                           _ shape: NSBezierPath)
    {
      // a keyed field keeps its color whole, since the share would hide it
      guard !plug.isAnimated,
            let range = plug.socket.range,
            range.upperBound > range.lowerBound else { return }

      let share = ((plug.value.number - range.lowerBound) / (range.upperBound - range.lowerBound)).clamped(to: 0 ... 1)
      let context = NSGraphicsContext.current?.cgContext
      context?.saveGState()
      shape.addClip()
      Paint.fill.setFill()
      CGRect(x: field.minX,
             y: field.minY,
             width: field.width * share,
             height: field.height).fill()
      context?.restoreGState()
    }

    private func drawVector(_ value: SIMD3<Double>,
                            _ parts: Int,
                            in field: CGRect)
    {
      let width = field.width / Double(parts)
      for i in 0 ..< parts
      {
        let cell = CGRect(x: field.minX + width * Double(i),
                          y: field.minY,
                          width: width,
                          height: field.height)
        write(Kraken.Nodes.text(value[i]),
              in: cell,
              Paint.text,
              isCentered: true)
        guard i > 0 else { continue }

        Paint.body.setFill()
        CGRect(x: cell.minX - 0.5,
               y: cell.minY,
               width: 1,
               height: cell.height).fill()
      }
    }

    private func drawCheck(_ plug: Kraken.Nodes.Plug,
                           in field: CGRect)
    {
      let side = field.height * 0.72
      let square = CGRect(x: field.minX,
                          y: field.midY - side / 2,
                          width: side,
                          height: side)
      (plug.value.flag && !plug.isAnimated ? Paint.fill : Paint.field(plug.key)).setFill()
      NSBezierPath(roundedRect: square,
                   xRadius: 3 * zoom,
                   yRadius: 3 * zoom).fill()
      if plug.value.flag
      {
        let tick = NSBezierPath()
        tick.move(to: CGPoint(x: square.minX + side * 0.24, y: square.midY))
        tick.line(to: CGPoint(x: square.minX + side * 0.43, y: square.minY + side * 0.7))
        tick.line(to: CGPoint(x: square.minX + side * 0.78, y: square.minY + side * 0.28))
        tick.lineWidth = max(1.5 * zoom, 1)
        Paint.text.setStroke()
        tick.stroke()
      }

      let room = CGRect(x: square.maxX + 6 * zoom,
                        y: field.minY,
                        width: field.maxX - square.maxX - 6 * zoom,
                        height: field.height)
      write(plug.socket.title, in: room, Paint.text)
    }

    /// Scene colors are linear, and the canvas shows them the way the viewport would.
    private static func display(_ value: Double) -> Double
    {
      let v = value.clamped(to: 0 ... 1)
      return v <= 0.0031308 ? v * 12.92 : 1.055 * pow(v, 1 / 2.4) - 0.055
    }

    // MARK: sockets

    private func drawSocket(_ row: Board.Row,
                            of box: Board.Box)
    {
      guard !row.isInput || row.socket.isPluggable else { return }

      let p = onScreen(box.spot(row))
      let isHot = hot.map { $0.item == box.item && $0.socket == row.socket.name && $0.isInput == row.isInput } ?? false
      let radius = max((isHot ? 6 : 4.5) * zoom, 1.5)
      let shape = Self.shape(row.socket.kind, at: p, radius)

      (row.socket.name.isEmpty ? Paint.body : Paint.color(row.socket.kind)).setFill()
      shape.fill()
      (isHot ? Paint.picked : row.socket.name.isEmpty ? Paint.dim : Paint.outline).setStroke()
      shape.lineWidth = max(zoom, 0.7)
      shape.stroke()
    }

    /// A flow socket points the way things go, and the rest are round.
    private static func shape(_ kind: Kraken.Nodes.Kind,
                              at p: CGPoint,
                              _ r: Double) -> NSBezierPath
    {
      guard kind == .flow
      else
      {
        return NSBezierPath(ovalIn: CGRect(x: p.x - r,
                                           y: p.y - r,
                                           width: r * 2,
                                           height: r * 2))
      }

      let arrow = NSBezierPath()
      arrow.move(to: CGPoint(x: p.x - r, y: p.y - r))
      arrow.line(to: CGPoint(x: p.x + r * 0.2, y: p.y - r))
      arrow.line(to: CGPoint(x: p.x + r * 1.2, y: p.y))
      arrow.line(to: CGPoint(x: p.x + r * 0.2, y: p.y + r))
      arrow.line(to: CGPoint(x: p.x - r, y: p.y + r))
      arrow.close()
      return arrow
    }

    // MARK: over the nodes

    private func drawModal()
    {
      switch modal
      {
        case let .box(from, to, _):
          let a = onScreen(from)
          let b = onScreen(to)
          let r = CGRect(x: min(a.x, b.x),
                         y: min(a.y, b.y),
                         width: abs(a.x - b.x),
                         height: abs(a.y - b.y))
          Paint.picked.withAlphaComponent(0.07).setFill()
          r.fill()
          Paint.picked.withAlphaComponent(0.7).setStroke()
          NSBezierPath(rect: r).stroke()
        case let .wire(loose, _, to): drawLoose(loose, to)
        case let .cut(from, to):
          let line = NSBezierPath()
          line.move(to: from)
          line.line(to: to)
          line.setLineDash([5, 4],
                           count: 2,
                           phase: 0)
          line.lineWidth = 1.5
          Paint.fault.setStroke()
          line.stroke()
        default: break
      }
    }

    private func drawLoose(_ loose: Kraken.Nodes.Loose,
                           _ to: CGPoint)
    {
      let there = target(for: loose, at: to).map { $0.box.spot($0.row) } ?? to
      switch loose
      {
        case let .source(source, kind):
          if let from = board.spot(of: source)
          {
            draw(from: from,
                 to: there,
                 kind,
                 isBright: true)
          }
        case let .end(end, kind):
          if let from = board.spot(of: end)
          {
            draw(from: there,
                 to: from,
                 kind,
                 isBright: true)
          }
      }
    }

    private func draw(fault: String,
                      under r: CGRect)
    {
      let text = fault as NSString
      let look = attributes(10.5, Paint.text)
      let room = CGSize(width: max(r.width, 180), height: 90)
      let size = text.boundingRect(with: room,
                                   options: [.usesLineFragmentOrigin],
                                   attributes: look).size
      let plate = CGRect(x: r.minX,
                         y: r.maxY + 4,
                         width: size.width + 12,
                         height: size.height + 8)
      Paint.fault.withAlphaComponent(0.85).setFill()
      NSBezierPath(roundedRect: plate,
                   xRadius: 4,
                   yRadius: 4).fill()
      text.draw(with: plate.insetBy(dx: 6, dy: 4),
                options: [.usesLineFragmentOrigin],
                attributes: look)
    }

    /// The way in, from the prim that has the graph to the part that shows. A click on a graph goes back out to it.
    private func drawTrail()
    {
      let crumbs = trail()
      if let owner = session.owner, let first = crumbs.first
      {
        let name = String(owner.split(separator: "/").last ?? "")
        drawCrumb(name, "cube", at: CGPoint(x: Self.trailStart, y: first.frame.minY))
      }
      for (i, crumb) in crumbs.enumerated()
      {
        draw("chevron.right",
             at: CGPoint(x: crumb.frame.minX - 13, y: crumb.frame.midY),
             size: 8)
        drawCrumb(crumb.name,
                  i == 0 ? symbol : "point.3.connected.trianglepath.dotted",
                  at: crumb.frame.origin)
      }
    }

    private static let trailStart = 12.0

    /// The picture that stands for what the graph makes.
    private var symbol: String
    {
      switch session.graph?.purpose
      {
        case .material: "circle.lefthalf.filled"
        case .game: "gamecontroller"
        default: "point.3.connected.trianglepath.dotted"
      }
    }

    private func drawCrumb(_ name: String,
                           _ symbol: String,
                           at p: CGPoint)
    {
      draw(symbol,
           at: CGPoint(x: p.x + 7, y: p.y + 10),
           size: 11)
      (name as NSString).draw(at: CGPoint(x: p.x + 20, y: p.y + 3),
                              withAttributes: attributes(11, Paint.text))
    }

    private func draw(_ symbol: String,
                      at middle: CGPoint,
                      size: CGFloat)
    {
      guard let picture = Kraken.Box.symbol(symbol,
                                            size: size,
                                            color: Paint.text) else { return }

      picture.draw(in: CGRect(x: middle.x - picture.size.width / 2,
                              y: middle.y - picture.size.height / 2,
                              width: picture.size.width,
                              height: picture.size.height),
                   from: .zero,
                   operation: .sourceOver,
                   fraction: 1,
                   respectFlipped: true,
                   hints: nil)
    }

    private func crumbWidth(_ name: String) -> Double
    {
      (name as NSString).size(withAttributes: attributes(11, Paint.text)).width + 20
    }

    func trail() -> [(name: String, frame: CGRect)]
    {
      guard let owner = session.owner else { return [] }

      var x = Self.trailStart + crumbWidth(String(owner.split(separator: "/").last ?? "")) + 20
      return session.trail.map
      { name in
        let width = crumbWidth(name)
        defer { x += width + 20 }
        return (name, CGRect(x: x,
                             y: 8,
                             width: width,
                             height: 20))
      }
    }

    // MARK: writing

    private func attributes(_ size: Double,
                            _ color: NSColor,
                            isBold: Bool = false) -> [NSAttributedString.Key: Any]
    {
      [
        .font: NSFont.systemFont(ofSize: size, weight: isBold ? .medium : .regular),
        .foregroundColor: color,
      ]
    }

    /// Writes a name on the left and its value on the right, and cuts the name short where the value starts.
    private func write(_ name: String,
                       _ color: NSColor,
                       beside value: String,
                       in r: CGRect,
                       _ valueColor: NSColor = Paint.text)
    {
      let taken = (value as NSString).size(withAttributes: attributes(11 * zoom, valueColor)).width
      var left = r
      left.size.width = max(r.width - taken - 6 * zoom, 0)

      write(name, in: left, color)
      write(value,
            in: r,
            valueColor,
            isRight: true)
    }

    private func write(_ text: String,
                       in r: CGRect,
                       _ color: NSColor,
                       isBold: Bool = false,
                       isRight: Bool = false,
                       isCentered: Bool = false)
    {
      let style = NSMutableParagraphStyle()
      style.lineBreakMode = .byTruncatingTail
      style.alignment = isRight ? .right : isCentered ? .center : .left

      var look = attributes(11 * zoom, color, isBold: isBold)
      look[.paragraphStyle] = style
      let height = 14 * zoom
      (text as NSString).draw(with: CGRect(x: r.minX,
                                           y: r.midY - height / 2,
                                           width: r.width,
                                           height: height),
                              options: [.usesLineFragmentOrigin],
                              attributes: look)
    }
  }
#endif
