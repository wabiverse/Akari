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
import HydraKit
import OpenUSDKit

extension Kraken.ScriptServer
{
  private typealias Nodes = Kraken.Nodes

  /// Builds node graphs for a script. The edits are the ones the node editor makes, so they undo the same way, and an
  /// editor that shows the graph follows along.
  func nodes(_ op: String,
             _ args: [String: Any]) async throws -> Any
  {
    switch op
    {
      case "make": return try await makeGraph(args)
      case "list": return try await listGraphs(args)
      case "info": return try await graphInfo(args)
      // what the editor shows, which has to keep up with what the scene holds
      case "shown": return layout.nodes.graph.map { ["nodes": $0.nodes.map(describe)] } ?? [:]
      case "open":
        try layout.showNodeEditor(string(args, "graph"))
        await settle()
        return true
      case "designs": return try designs(args)
      default: break
    }

    let graph = try string(args, "graph")
    let done: Any = switch op
    {
      case "add": try await addNode(graph, args)
      case "bring": try await bringNode(graph, args)
      case "wire": try await wire(graph, args)
      case "unwire": try await unwire(graph, args)
      case "set": try await setValue(graph, args)
      case "code": try await setCode(graph, args)
      case "remove": try await remove(graph, args)
      case "group": try await group(graph, args)
      case "promote": try await promote(graph, args)
      case "share": try await share(graph, args)
      case "tidy": try await tidy(graph)
      default: throw Failure("nodes has no \(op)")
    }
    return done
  }

  // MARK: whole graphs

  private func makeGraph(_ args: [String: Any]) async throws -> String
  {
    let owner = try string(args, "path")
    guard let purpose = Nodes.Purpose(rawValue: args["purpose"] as? String ?? Nodes.Purpose.geometry.rawValue)
    else { throw Failure("a graph is for geometry, for the game or for a material") }

    layout.checkpoint("New Nodes")
    let time = layout.hydra.currentTimeCode
    let made = await onStage { Nodes.Session.make($0, purpose, on: owner, time) }
    guard let made else { throw Failure("\(owner) can't hold a graph") }

    layout.primsChanged()
    return made
  }

  private func listGraphs(_ args: [String: Any]) async throws -> [String]
  {
    let owner = try string(args, "path")
    return await onStage { Nodes.graphs($0, on: owner) }
  }

  /// What a graph holds, with how its last run went.
  private func graphInfo(_ args: [String: Any]) async throws -> [String: Any]
  {
    let path = try string(args, "graph")
    guard let graph = await onStage({ Nodes.read($0, path) }) else { throw Failure("no graph at \(path)") }

    var info: [String: Any] = [
      "path": graph.path,
      "purpose": graph.purpose.rawValue,
      "nodes": graph.nodes.map(describe),
      "inputs": graph.inlets.map(describe),
      "outputs": graph.outlets.map(describe),
    ]
    if let report = Nodes.Reports.shared[path]
    {
      info["ran"] = report.ran
      info["points"] = report.points
      info["faces"] = report.faces
      info["copies"] = report.copies
      info["faults"] = report.faults
    }
    return info
  }

  private func describe(_ node: Nodes.Node) -> [String: Any]
  {
    [
      "path": node.path,
      "title": node.title,
      "design": node.design ?? "",
      "code": node.code ?? "",
      "muted": node.isMuted,
      "group": node.inside != nil,
      "inputs": node.inputs.map(describe),
      "outputs": node.outputs.map(\.name),
    ]
  }

  private func describe(_ plug: Nodes.Plug) -> [String: Any]
  {
    var info: [String: Any] = [
      "name": plug.socket.name,
      "title": plug.socket.title,
      "kind": plug.socket.kind.rawValue,
      "sources": plug.sources.map
      { source -> [String] in
        switch source
        {
          case let .node(path, output): [
              path,
              output,
            ]
          case let .inlet(name): [
              "",
              name,
            ]
        }
      },
    ]
    switch plug.value
    {
      case .none: break
      case let .number(value): info["value"] = value
      case let .vector(value): info["value"] = [value.x, value.y, value.z]
      case let .flag(value): info["value"] = value
      case let .text(value): info["value"] = value
    }
    return info
  }

  private func designs(_ args: [String: Any]) throws -> [[String: String]]
  {
    let purpose = Nodes.Purpose(rawValue: args["purpose"] as? String ?? "") ?? .geometry
    return purpose.designs.map
    { design in
      [
        "id": design.id,
        "title": design.title,
        "category": design.category.rawValue,
        "summary": design.summary,
      ]
    }
  }

  // MARK: edits

  /// Makes one edit to a graph, then works out what it shapes again.
  private func edit<Made: Sendable>(_ graph: String,
                                    _ name: String,
                                    _ work: @escaping @Sendable (UsdStage) -> Made) async -> Made
  {
    layout.checkpoint(name)
    let time = layout.hydra.currentTimeCode
    let made = await onStage
    { stage in
      let made = work(stage)
      Kraken.Modifiers.sync(stage, usersOf: graph, time)
      return made
    }

    layout.nodes.reload()
    return made
  }

  private func addNode(_ graph: String,
                       _ args: [String: Any]) async throws -> String
  {
    let kind = try string(args, "kind")
    guard let shown = await onStage({ Nodes.read($0, graph) }) else { throw Failure("no graph at \(graph)") }
    guard let design = shown.purpose.designs.first(where: { $0.id == kind || $0.title.lowercased() == kind.lowercased() })
    else { throw Failure("there is no \(kind) node for \(shown.purpose.rawValue)") }

    // a node with no place goes to the right of the ones that are there
    let right = shown.nodes.map(\.place).max { $0.x < $1.x }
    let place = numbers(args, "at").flatMap { $0.count == 2 ? SIMD2($0[0], $0[1]) : nil }
      ?? right.map { SIMD2($0.x + 220, $0.y) } ?? .zero

    let added = await edit(graph, "Add \(design.title)")
    { stage in
      let made = Nodes.add(stage,
                           to: graph,
                           design,
                           at: place)
      if let made { Nodes.feedPlace(stage, in: graph, made) }
      return made
    }
    guard let made = added
    else { throw Failure("the node couldn't be added") }

    layout.primsChanged()
    return made
  }

  private func bringNode(_ graph: String,
                         _ args: [String: Any]) async throws -> String
  {
    let file = try (string(args, "file") as NSString).expandingTildeInPath
    let at = numbers(args, "at") ?? [0, 0]
    let place = SIMD2(at.first ?? 0, at.last ?? 0)

    guard let made = await edit(graph, "Add Node", { Nodes.bring($0, into: graph, file, at: place) })
    else { throw Failure("no node could be read from \(file)") }

    layout.primsChanged()
    return made
  }

  private func wire(_ graph: String,
                    _ args: [String: Any]) async throws -> Bool
  {
    let end = try end(graph, args)
    let from = args["from"] as? String ?? ""
    let output = try string(args, "output")
    let source: Nodes.Source = from.isEmpty ? .inlet(output) : .node(from, output)

    guard let shown = await onStage({ Nodes.read($0, graph) }) else { throw Failure("no graph at \(graph)") }
    if let why = shown.refusal(source, to: end) { throw Failure(why) }

    await edit(graph, "Wire") { Nodes.connect($0, in: graph, source, to: end) }
    return true
  }

  private func unwire(_ graph: String,
                      _ args: [String: Any]) async throws -> Bool
  {
    let end = try end(graph, args)
    await edit(graph, "Unwire") { Nodes.disconnect($0, in: graph, end) }
    return true
  }

  private func setValue(_ graph: String,
                        _ args: [String: Any]) async throws -> Bool
  {
    let end = try end(graph, args)
    guard let shown = await onStage({ Nodes.read($0, graph) }), let plug = shown.plug(at: end)
    else { throw Failure("there is no \(end.socket) at \(end.path)") }

    let kind = plug.socket.kind
    let value = try literal(args["value"], plug.socket)
    let title = plug.socket.title
    if let frame = number(args, "frame")
    {
      await edit(graph, "Key \(title)") { Nodes.key($0, end, kind, value, on: frame) }
      layout.keyframes.changed(reload: true)
      return true
    }

    await edit(graph, "Set \(title)") { Nodes.set($0, end, kind, value) }
    return true
  }

  private func setCode(_ graph: String,
                       _ args: [String: Any]) async throws -> Bool
  {
    let node = try string(args, "node")
    let code = try string(args, "code")
    await edit(graph, "Edit Swift") { Nodes.setCode($0, node, code) }
    return true
  }

  private func remove(_ graph: String,
                      _ args: [String: Any]) async throws -> Bool
  {
    let paths = args["nodes"] as? [String] ?? []
    let heals = args["reconnect"] as? Bool ?? false
    await edit(graph, "Delete") { Nodes.remove($0, from: graph, paths, healing: heals) }
    layout.primsChanged()
    return true
  }

  private func group(_ graph: String,
                     _ args: [String: Any]) async throws -> String
  {
    let paths = args["nodes"] as? [String] ?? []
    let title = args["name"] as? String ?? "Group"
    guard let made = await edit(graph, "Make Into One Node", {
      Nodes.group($0,
                  in: graph,
                  paths,
                  named: title) })
    else { throw Failure("there was nothing to put together") }

    layout.primsChanged()
    return made
  }

  private func promote(_ graph: String,
                       _ args: [String: Any]) async throws -> String
  {
    let end = try end(graph, args)
    guard let name = await edit(graph, "Make Property", { Nodes.promote($0, in: graph, end) })
    else { throw Failure("there is no \(end.socket) at \(end.path)") }

    return name
  }

  private func share(_ graph: String,
                     _ args: [String: Any]) async throws -> Bool
  {
    let node = try string(args, "node")
    let file = try URL(fileURLWithPath: (string(args, "file") as NSString).expandingTildeInPath)
    guard await edit(graph, "Share", { Nodes.share($0, node, to: file) })
    else { throw Failure("the node couldn't be saved to \(file.path)") }

    return true
  }

  private func tidy(_ graph: String) async throws -> Bool
  {
    guard let shown = await onStage({ Nodes.read($0, graph) }) else { throw Failure("no graph at \(graph)") }

    let places = Nodes.tidied(shown)
    await edit(graph, "Tidy Up Nodes") { Nodes.move($0, places) }
    return true
  }

  // MARK: reading what was asked

  /// The socket that is meant, by its name or by the title it shows. One with no node belongs to the graph itself.
  private func end(_ graph: String,
                   _ args: [String: Any]) throws -> Nodes.End
  {
    try Nodes.End(path: args["node"] as? String ?? graph, socket: string(args, "input"))
  }

  private func literal(_ value: Any?,
                       _ socket: Nodes.Socket) throws -> Nodes.Literal
  {
    switch value
    {
      case let text as String where socket.options.isEmpty || socket.options.contains(text): return .text(text)
      case let text as String: throw Failure("\(text) isn't one of \(socket.options.joined(separator: ", "))")
      case let list as [Any]:
        let numbers = list.compactMap { ($0 as? NSNumber)?.doubleValue }
        let wanted = socket.kind.parts == 2 ? 2 : 3
        guard numbers.count == wanted else { throw Failure("\(socket.title) needs \(wanted) numbers") }
        if wanted == 2 { return .vector(SIMD3(numbers[0], numbers[1], 0)) }

        return .vector(SIMD3(numbers[0], numbers[1], numbers[2]))
      case let number as NSNumber: return socket.kind == .flag ? .flag(number.boolValue) : .number(number.doubleValue)
      default: throw Failure("\(socket.title) needs a value")
    }
  }
}
