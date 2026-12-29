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

import CoreGraphics
import Foundation

extension Kraken.Nodes
{
  /// Where everything in a graph is on the canvas: the boxes, their rows and sockets, and the wires between them.
  /// Nothing here draws, so finding what is under the pointer and drawing always agree.
  struct Board
  {
    enum Item: Hashable
    {
      case node(String)
      /// What the graph takes, drawn as a box on the left.
      case inlets
      /// What the graph gives, drawn as a box on the right.
      case outlets
    }

    /// One line of a box.
    struct Row
    {
      var socket: Socket
      var plug: Plug?
      var isInput: Bool
      /// From the top of the box to the middle of the row's first line.
      var y: Double

      /// Whether a value is edited right here, which it is while nothing is wired in.
      var showsValue: Bool
      {
        guard isInput, let plug, plug.sources.isEmpty else { return false }

        return Metrics.hasField(socket)
      }
    }

    struct Box
    {
      var item: Item
      var title: String
      var tint: Tint
      var frame: CGRect
      var rows: [Row]
      var node: Node?

      var header: CGRect
      {
        CGRect(x: frame.minX,
               y: frame.minY,
               width: frame.width,
               height: Metrics.header)
      }

      /// The spot a row's socket sits on.
      func spot(_ row: Row) -> CGPoint
      {
        CGPoint(x: row.isInput ? frame.minX : frame.maxX, y: frame.minY + row.y)
      }

      /// The field that a row's value is edited in.
      func field(_ row: Row) -> CGRect
      {
        let top = frame.minY + row.y - Metrics.row / 2 + 1.5 + (Metrics.isTall(row.socket) ? Metrics.row : 0)
        return CGRect(x: frame.minX + 9,
                      y: top,
                      width: frame.width - 18,
                      height: Metrics.row - 3)
      }
    }

    enum Metrics
    {
      /// How far apart the dots behind the nodes are, which everything on the board is measured in.
      static let step = 24.0
      static let width = step * 7
      static let header = step
      static let row = 22.0
      static let foot = 8.0
      static let gap = step * 5 / 2

      /// Whether a socket's value is edited on the node.
      static func hasField(_ socket: Socket) -> Bool
      {
        switch socket.kind
        {
          case .geometry,
               .flow,
               .surface,
               .entity: false
          default: socket.fallback != .none
        }
      }

      /// Whether the name takes a line of its own, over the numbers of a vector.
      static func isTall(_ socket: Socket) -> Bool
      {
        socket.kind.parts > 1
      }
    }

    /// The color of a box's header, by what its node is for.
    enum Tint
    {
      case category(Design.Category)
      case group
      case shared
      case end
      case unknown
    }

    private(set) var boxes: [Box] = []
    private(set) var wires: [Wire] = []
    private var index: [Item: Int] = [:]
    private var used: Set<Source> = []
    private let path: String

    init(_ graph: Graph)
    {
      path = graph.path
      wires = graph.wires
      used = Set(wires.map(\.source))
      boxes = graph.nodes.map(Self.box)
      addEnds(graph)
      for (i, box) in boxes.enumerated()
      {
        index[box.item] = i
      }
    }

    subscript(_ item: Item) -> Box?
    {
      index[item].map { boxes[$0] }
    }

    /// Whether anything is wired to a source.
    func isUsed(_ source: Source) -> Bool
    {
      used.contains(source)
    }

    /// The whole of what is on the board, or of some of it.
    func bounds(of paths: Set<String>? = nil) -> CGRect
    {
      boxes.filter
      { box in
        guard let paths else { return true }
        if case let .node(path) = box.item { return paths.contains(path) }

        return false
      }
      .reduce(CGRect.null) { $0.union($1.frame) }
    }

    // MARK: laying out

    private static func box(_ node: Node) -> Box
    {
      let outputs = node.outputs.map { (socket: $0, plug: Plug?.none, isInput: false) }
      let inputs = node.inputs.map { (socket: $0.socket, plug: Plug?.some($0), isInput: true) }
      let (rows, height) = stack(outputs + inputs)
      let design = node.design.flatMap(Library.design)

      return Box(item: .node(node.path),
                 title: node.title,
                 tint: node.origin != nil ? .shared : node.inside != nil ? .group : design.map { .category($0.category) } ?? .unknown,
                 frame: CGRect(x: node.place.x,
                               y: node.place.y,
                               width: Metrics.width,
                               height: height),
                 rows: rows,
                 node: node)
    }

    private static func stack(_ sockets: [(socket: Socket, plug: Plug?, isInput: Bool)]) -> (rows: [Row], height: Double)
    {
      var rows: [Row] = []
      var y = Metrics.header + 4
      for (socket, plug, isInput) in sockets
      {
        let row = Row(socket: socket,
                      plug: plug,
                      isInput: isInput,
                      y: y + Metrics.row / 2)
        rows.append(row)
        y += Metrics.row * (row.showsValue && Metrics.isTall(socket) ? 2 : 1)
      }
      return (rows, y + Metrics.foot)
    }

    /// Puts what the graph takes and gives beside its nodes. Every one ends with an empty row that a wire can be pulled
    /// to for a new one.
    private mutating func addEnds(_ graph: Graph)
    {
      let isGame = graph.purpose == .game
        && graph.inlets.isEmpty
        && graph.outlets.isEmpty
      guard !isGame else { return }

      let middle = boxes.reduce(CGRect.null) { $0.union($1.frame) }
      let around = middle.isNull ? CGRect(x: 0, y: 0, width: 0, height: 0) : middle

      let new = Socket(name: "",
                       title: "New",
                       kind: .number)
      let inlets = Self.stack(graph.inlets.map { ($0.socket, nil, false) } + [(new, nil, false)])
      let outlets = Self.stack(graph.outlets.map { ($0.socket, $0, true) } + (graph.isMaterial ? [] : [(new, nil, true)]))

      // a material mostly takes nothing from outside
      if !graph.isMaterial || !graph.inlets.isEmpty
      {
        boxes.append(Box(item: .inlets,
                         title: "Input",
                         tint: .end,
                         frame: CGRect(x: graph.inletsPlace?.x ?? around.minX - Metrics.gap - Metrics.width,
                                       y: graph.inletsPlace?.y ?? around.minY,
                                       width: Metrics.width,
                                       height: inlets.height),
                         rows: inlets.rows))
      }
      boxes.append(Box(item: .outlets,
                       title: "Output",
                       tint: .end,
                       frame: CGRect(x: graph.outletsPlace?.x ?? around.maxX + Metrics.gap,
                                     y: graph.outletsPlace?.y ?? around.minY,
                                     width: Metrics.width,
                                     height: outlets.height),
                       rows: outlets.rows.map
                       { row in
                         // what the graph gives has no value of its own
                         var row = row
                         row.plug = nil
                         return row
                       }))
    }

    // MARK: finding

    /// The path a box is moved by.
    func path(of box: Box) -> String
    {
      switch box.item
      {
        case let .node(path): path
        case .inlets: path + Kraken.Nodes.Ends.inlets
        case .outlets: path + Kraken.Nodes.Ends.outlets
      }
    }

    private func item(at path: String) -> Item
    {
      switch path
      {
        case self.path + Kraken.Nodes.Ends.inlets: .inlets
        case self.path + Kraken.Nodes.Ends.outlets: .outlets
        default: .node(path)
      }
    }

    /// Moves boxes while they are dragged, before the scene is told.
    mutating func place(_ places: [String: SIMD2<Double>])
    {
      for (path, place) in places
      {
        guard let i = index[item(at: path)] else { continue }

        boxes[i].frame.origin = CGPoint(x: place.x, y: place.y)
      }
    }

    /// The topmost box under a point.
    func box(at p: CGPoint) -> Box?
    {
      boxes.last { $0.frame.contains(p) }
    }

    /// The socket nearest to a point, within reach of it.
    func socket(at p: CGPoint,
                within reach: Double) -> (box: Box, row: Row)?
    {
      var best: (box: Box, row: Row, gap: Double)?
      for box in boxes where box.frame.insetBy(dx: -reach, dy: -reach).contains(p)
      {
        for row in box.rows where !row.isInput || row.socket.isPluggable
        {
          let spot = box.spot(row)
          let gap = hypot(spot.x - p.x, spot.y - p.y)
          if gap <= reach, gap < best?.gap ?? .infinity { best = (box, row, gap) }
        }
      }
      return best.map { ($0.box, $0.row) }
    }

    /// The source a row on the giving side stands for.
    func source(_ box: Box,
                _ row: Row) -> Source?
    {
      guard !row.isInput, !row.socket.name.isEmpty else { return nil }

      if case let .node(path) = box.item { return .node(path, row.socket.name) }
      return .inlet(row.socket.name)
    }

    /// The end a row on the taking side stands for.
    func end(_ box: Box,
             _ row: Row) -> End?
    {
      guard row.isInput, !row.socket.name.isEmpty else { return nil }

      if case let .node(path) = box.item { return End(path: path, socket: row.socket.name) }
      return End(path: path, socket: row.socket.name)
    }

    func spot(of source: Source) -> CGPoint?
    {
      let (item, name): (Item, String) = switch source
      {
        case let .node(path, output): (.node(path), output)
        case let .inlet(name): (.inlets, name)
      }
      guard let box = self[item], let row = box.rows.first(where: { !$0.isInput && $0.socket.name == name }) else { return nil }

      return box.spot(row)
    }

    func spot(of end: End) -> CGPoint?
    {
      guard let box = self[end.path == path ? .outlets : .node(end.path)],
            let row = box.rows.first(where: { $0.isInput && $0.socket.name == end.socket }) else { return nil }

      return box.spot(row)
    }

    /// The curve a wire follows, as its two ends and the two points that shape it.
    static func curve(_ a: CGPoint,
                      _ b: CGPoint) -> [CGPoint]
    {
      let pull = max(min(abs(b.x - a.x) * 0.5, 120), 24)
      return [
        a,
        CGPoint(x: a.x + pull, y: a.y),
        CGPoint(x: b.x - pull, y: b.y),
        b,
      ]
    }

    /// Points along a wire, close enough together to test against.
    func path(of wire: Wire) -> [CGPoint]
    {
      guard let a = spot(of: wire.source), let b = spot(of: wire.end) else { return [] }

      let c = Self.curve(a, b)
      return (0 ... 16).map
      { i in
        let t = Double(i) / 16
        let u = 1 - t
        let w = [
          u * u * u,
          3 * u * u * t,
          3 * u * t * t,
          t * t * t,
        ]
        return CGPoint(x: zip(w, c).reduce(0) { $0 + $1.0 * $1.1.x },
                       y: zip(w, c).reduce(0) { $0 + $1.0 * $1.1.y })
      }
    }

    /// The wires that a line drawn from `a` to `b` crosses.
    func wires(crossing a: CGPoint,
               _ b: CGPoint) -> [Wire]
    {
      wires.filter
      { wire in
        let points = path(of: wire)
        return zip(points, points.dropFirst()).contains { Self.cross(a, b, $0, $1) }
      }
    }

    /// The wire that runs through a box and isn't its own.
    func wire(under box: Box) -> Wire?
    {
      guard case let .node(path) = box.item else { return nil }

      return wires.first
      { wire in
        if wire.end.path == path { return false }
        if wire.source.node == path { return false }

        return self.path(of: wire).contains { box.frame.contains($0) }
      }
    }

    private static func cross(_ a: CGPoint,
                              _ b: CGPoint,
                              _ c: CGPoint,
                              _ d: CGPoint) -> Bool
    {
      func side(_ p: CGPoint,
                _ q: CGPoint,
                _ r: CGPoint) -> Bool
      {
        (q.x - p.x) * (r.y - p.y) - (q.y - p.y) * (r.x - p.x) > 0
      }

      return side(a, b, c) != side(a, b, d) && side(c, d, a) != side(c, d, b)
    }
  }
}

extension Kraken.Nodes.Source
{
  /// The node it comes out of, or nil for what the graph takes.
  var node: String?
  {
    if case let .node(path, _) = self { return path }

    return nil
  }
}
