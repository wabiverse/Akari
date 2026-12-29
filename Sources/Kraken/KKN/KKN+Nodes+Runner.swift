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
  /// A graph laid out flat: every step after the ones it needs, with the nodes inside other nodes spelled out.
  struct Program
  {
    enum Feed
    {
      case value(Literal)
      case step(Int, Int)
      /// The mesh the graph is on.
      case cage
    }

    struct Step
    {
      let path: String
      let design: Design
      let code: String?
      let isMuted: Bool
      let feeds: [(name: String, from: Feed)]
      /// How many steps have to come before it at the least. Steps of the same depth don't need each other.
      let depth: Int
    }

    var steps: [Step] = []
    var result = Feed.cage
    var faults: [String: String] = [:]

    init(_ graph: Graph)
    {
      var layout = Layout()
      let frame = Layout.Frame(graph: graph, outer: nil)
      if let outlet = graph.outlets.first(where: { $0.socket.kind == .geometry })
      {
        result = layout.feed(outlet, in: frame)
      }
      steps = layout.steps
      faults = layout.faults
    }

    /// The steps that can run at the same time, one group after the other.
    var waves: [[Int]]
    {
      let deepest = steps.map(\.depth).max() ?? -1
      var out = [[Int]](repeating: [], count: deepest + 1)
      for (i, step) in steps.enumerated()
      {
        out[step.depth].append(i)
      }
      return out
    }
  }
}

private extension Kraken.Nodes.Program
{
  /// Walks back from what the graph gives, laying out only the nodes that matter to it.
  struct Layout
  {
    /// One graph being walked, with the place its inputs are wired up from.
    final class Frame
    {
      let graph: Kraken.Nodes.Graph
      let outer: (frame: Frame, node: Kraken.Nodes.Node)?

      init(graph: Kraken.Nodes.Graph,
           outer: (frame: Frame, node: Kraken.Nodes.Node)?)
      {
        self.graph = graph
        self.outer = outer
      }
    }

    var steps: [Step] = []
    var faults: [String: String] = [:]
    private var known: [String: Int] = [:]
    private var open: Set<String> = []

    mutating func feed(_ plug: Kraken.Nodes.Plug,
                       in frame: Frame) -> Feed
    {
      switch plug.source
      {
        case nil: .value(plug.value)
        case let .inlet(name)?: inlet(name, in: frame)
        case let .node(path, output)?: self.output(output,
                                                   of: path,
                                                   in: frame) ?? .value(plug.value)
      }
    }

    /// Follows a graph's own input out to whatever is wired to it.
    private mutating func inlet(_ name: String,
                                in frame: Frame) -> Feed
    {
      if let outer = frame.outer
      {
        guard let plug = outer.node.inputs.first(where: { $0.socket.name == name }) else { return .value(.none) }

        return feed(plug, in: outer.frame)
      }

      guard let plug = frame.graph.inlets.first(where: { $0.socket.name == name }) else { return .value(.none) }

      return plug.socket.kind == .geometry ? .cage : .value(plug.value)
    }

    private mutating func output(_ name: String,
                                 of path: String,
                                 in frame: Frame) -> Feed?
    {
      guard let node = frame.graph.node(path) else { return nil }

      if let inside = node.inside
      {
        if node.isMuted
        {
          return passed(name,
                        through: node,
                        in: frame)
        }
        guard let outlet = inside.outlets.first(where: { $0.socket.name == name }), open.insert(path).inserted
        else { return nil }

        defer { open.remove(path) }
        return feed(outlet, in: Frame(graph: inside, outer: (frame, node)))
      }

      guard let place = node.outputs.firstIndex(where: { $0.name == name }), let step = step(node, in: frame)
      else { return nil }

      return .step(step, place)
    }

    /// What comes out of a node that is turned off: the first input that fits.
    private mutating func passed(_ name: String,
                                 through node: Kraken.Nodes.Node,
                                 in frame: Frame) -> Feed?
    {
      guard let wanted = node.outputs.first(where: { $0.name == name })?.kind,
            let plug = node.inputs.first(where: { $0.socket.kind.fits(wanted) }) else { return nil }

      return feed(plug, in: frame)
    }

    private mutating func step(_ node: Kraken.Nodes.Node,
                               in frame: Frame) -> Int?
    {
      if let made = known[node.path] { return made }

      guard let design = Kraken.Nodes.Library.design(node.design ?? "")
      else
      {
        faults[node.path] = "this Kraken has no node called \(node.design ?? "")"
        return nil
      }
      guard open.insert(node.path).inserted
      else
      {
        faults[node.path] = "its wires go around in a circle"
        return nil
      }
      defer { open.remove(node.path) }

      let feeds = node.inputs.map { (name: $0.socket.name, from: feed($0, in: frame)) }
      let depth = feeds.map
      { feed in
        if case let .step(i, _) = feed.from { return steps[i].depth + 1 }

        return 0
      }.max() ?? 0

      steps.append(Step(path: node.path,
                        design: design,
                        code: node.code,
                        isMuted: node.isMuted,
                        feeds: feeds,
                        depth: depth))
      known[node.path] = steps.count - 1
      return steps.count - 1
    }
  }
}

extension Kraken.Nodes
{
  /// Works graphs out and remembers every node's result, so that a change only runs the nodes after it.
  final class Runner: @unchecked Sendable
  {
    static let shared = Runner()

    /// What came of a run.
    struct Outcome
    {
      var shape = Shape()
      /// What went wrong, by the path of the node it went wrong in.
      var faults: [String: String] = [:]
      /// How many nodes had to run, and how many there are.
      var ran = 0
      var total = 0
    }

    private struct Kept
    {
      var key: Int
      var values: [Value]
      var fault: String?
    }

    private let lock = NSLock()
    private var kept: [String: [String: Kept]] = [:]

    func forget(_ graph: String? = nil)
    {
      lock.withLock
      {
        if let graph { kept[graph] = nil } else { kept = [:] }
      }
    }

    func run(_ graph: Graph,
             on cage: Shape,
             at moment: Moment) -> Outcome
    {
      let program = Program(graph)
      let before = lock.withLock { kept[graph.path] ?? [:] }
      let bench = Bench(program: program,
                        cage: cage,
                        moment: moment,
                        before: before)

      for wave in program.waves
      {
        bench.run(wave)
      }

      let after = bench.finished
      lock.withLock { kept[graph.path] = after }

      return Outcome(shape: bench.value(program.result).shape,
                     faults: program.faults.merging(after.compactMapValues(\.fault)) { first, _ in first },
                     ran: bench.ran,
                     total: program.steps.count)
    }

    /// One run of a program, with the results so far.
    private final class Bench: @unchecked Sendable
    {
      private let program: Program
      private let cage: Shape
      private let cageKey: Int
      private let moment: Moment
      private let before: [String: Kept]
      private var results: [Kept?]
      private(set) var ran = 0

      init(program: Program,
           cage: Shape,
           moment: Moment,
           before: [String: Kept])
      {
        self.program = program
        self.cage = cage
        self.moment = moment
        self.before = before
        cageKey = cage.key
        results = [Kept?](repeating: nil, count: program.steps.count)
      }

      var finished: [String: Kept]
      {
        Dictionary(uniqueKeysWithValues: zip(program.steps, results).compactMap { step, result in result.map { (step.path, $0) } })
      }

      func value(_ feed: Program.Feed) -> Value
      {
        switch feed
        {
          case let .value(literal): return Value(literal)
          case .cage: return .shape(cage)
          case let .step(i, output):
            let values = results[i]?.values ?? []
            return values.indices.contains(output) ? values[output] : Value(.none)
        }
      }

      /// Runs the steps that don't need each other, side by side when there are several.
      func run(_ wave: [Int])
      {
        var made = [Kept?](repeating: nil, count: wave.count)
        let fresh = wave.map { step in reused(step) }

        made.withUnsafeMutableBufferPointer
        { buffer in
          let out = buffer.baseAddress!
          let work: (Int) -> Void = { out[$0] = fresh[$0] ?? self.work(wave[$0]) }
          if fresh.count(where: { $0 == nil }) > 1 { Kraken.concurrently(wave.count, work) }
          else { wave.indices.forEach(work) }
        }

        for (i, step) in wave.enumerated()
        {
          results[step] = made[i]
          if fresh[i] == nil { ran += 1 }
        }
      }

      /// The result of the run before, when nothing that goes into the step has changed.
      private func reused(_ i: Int) -> Kept?
      {
        let step = program.steps[i]
        guard !step.design.readsScene, let last = before[step.path], last.key == key(step), last.fault == nil
        else { return nil }

        return last
      }

      private func key(_ step: Program.Step) -> Int
      {
        var hasher = Hasher()
        hasher.combine(step.design.id)
        hasher.combine(step.code)
        hasher.combine(step.isMuted)
        hasher.combine(moment.isZUp)
        if step.design.followsTime || Script.followsTime(step.code)
        {
          hasher.combine(moment.frame)
        }
        for feed in step.feeds
        {
          hasher.combine(feed.name)
          switch feed.from
          {
            case let .value(literal): hasher.combine(literal)
            case .cage: hasher.combine(cageKey)
            case let .step(i, output):
              hasher.combine(results[i]?.key)
              hasher.combine(output)
          }
        }
        return hasher.finalize()
      }

      private func work(_ i: Int) -> Kept
      {
        let step = program.steps[i]
        let call = Call(inputs: Dictionary(uniqueKeysWithValues: step.feeds.map { ($0.name, value($0.from)) }),
                        moment: moment)
        do
        {
          let values = try step.isMuted ? passed(step, call) : outputs(step, call)
          // what the scene holds can change without the step changing, so its result is told apart by what it is
          let key = step.design.readsScene ? values.first?.shape.key ?? 0 : key(step)
          return Kept(key: key, values: values)
        }
        catch
        {
          let why = (error as? Fault)?.why ?? "\(error)"
          // the nodes after it have to run again once it works
          return Kept(key: key(step) ^ why.hashValue,
                      values: (try? passed(step, call)) ?? [],
                      fault: why)
        }
      }

      private func outputs(_ step: Program.Step,
                           _ call: Call) throws -> [Value]
      {
        if let code = step.code { return try Script.run(code, call) }
        guard let work = step.design.work else { throw Fault(why: "this node only works in a game graph") }

        return try work(call)
      }

      /// What a node gives when it is off or broken: its first input that fits each output.
      private func passed(_ step: Program.Step,
                          _ call: Call) throws -> [Value]
      {
        let sockets = step.code.map { Script.sockets($0) } ?? (inputs: step.design.inputs, outputs: step.design.outputs)
        return sockets.outputs.map
        { output in
          sockets.inputs.first { $0.kind.fits(output.kind) }.flatMap { call.inputs[$0.name] } ?? Value(output.kind.empty)
        }
      }
    }
  }
}

extension Kraken.Nodes.Shape
{
  /// A number that tells this shape apart from others.
  var key: Int
  {
    var hasher = Hasher()

    func add(_ values: [some Any])
    {
      hasher.combine(values.count)
      values.withUnsafeBytes { hasher.combine(bytes: $0) }
    }

    add(mesh.points)
    add(mesh.counts)
    add(mesh.indices)
    add(mesh.creases)
    add(mesh.creaseSharpness)
    add(mesh.sharp)
    for name in attributes.numbers.keys.sorted()
    {
      hasher.combine(name)
      add(attributes.numbers[name] ?? [])
    }
    for name in attributes.vectors.keys.sorted()
    {
      hasher.combine(name)
      add(attributes.vectors[name] ?? [])
    }
    for copies in copies
    {
      add(copies.places)
    }
    return hasher.finalize()
  }
}
