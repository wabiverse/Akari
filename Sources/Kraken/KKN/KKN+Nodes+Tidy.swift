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

extension Kraken.Nodes
{
  /// Lays a graph out so that everything runs from left to right, each node one column before what it feeds, and returns
  /// where every box goes.
  static func tidied(_ graph: Graph) -> [String: SIMD2<Double>]
  {
    let board = Board(graph)
    let columns = columns(board)
    let widest = columns.values.max() ?? 0
    let step = Board.Metrics.width + Board.Metrics.gap / 2
    var places = [
      graph.path + Ends.inlets: SIMD2(0.0, 0),
      graph.path + Ends.outlets: SIMD2(Double(widest + 1) * step, 0),
    ]
    var middles: [Board.Item: Double] = [.outlets: 0]

    for column in 1 ... max(widest, 1)
    {
      let boxes = board.boxes.filter { columns[$0.item] == column }
        .map { (box: $0, wish: wish($0, board, middles)) }
        .sorted { ($0.wish, $0.box.title) < ($1.wish, $1.box.title) }

      let height = boxes.reduce(0) { $0 + $1.box.frame.height + rowGap } - rowGap
      let wished = boxes.reduce(0) { $0 + $1.wish } / Double(max(boxes.count, 1))
      var y = wished - height / 2
      for (box, _) in boxes
      {
        places[board.path(of: box)] = SIMD2(Double(widest + 1 - column) * step, y)
        middles[box.item] = y + box.frame.height / 2
        y += box.frame.height + rowGap
      }
    }
    return places
  }

  private static let rowGap = 28.0

  /// How many steps each node is from the end of the graph, along its longest way there.
  private static func columns(_ board: Board) -> [Board.Item: Int]
  {
    var feeds: [String: Set<String>] = [:]
    for wire in board.wires
    {
      if let from = wire.source.node { feeds[from, default: []].insert(wire.end.path) }
    }

    var columns: [String: Int] = [:]
    /// logic can lead back to where it came from, which counts as going no further
    func column(_ path: String,
                _ passed: Set<String>) -> Int
    {
      if let known = columns[path] { return known }

      let further = (feeds[path] ?? []).filter { !passed.contains($0) && board[.node($0)] != nil }
      let found = 1 + (further.map { column($0, passed.union([path])) }.max() ?? 0)
      columns[path] = found
      return found
    }

    var out: [Board.Item: Int] = [:]
    for box in board.boxes
    {
      if case let .node(path) = box.item { out[box.item] = column(path, []) }
    }
    return out
  }

  /// The height a node would like to be at, which is beside what it feeds.
  private static func wish(_ box: Board.Box,
                           _ board: Board,
                           _ middles: [Board.Item: Double]) -> Double
  {
    guard case let .node(path) = box.item else { return 0 }

    let fed = board.wires.filter { $0.source.node == path }.compactMap
    { wire in
      middles[board[.node(wire.end.path)] == nil ? .outlets : .node(wire.end.path)]
    }
    return fed.isEmpty ? 0 : fed.reduce(0, +) / Double(fed.count)
  }
}
