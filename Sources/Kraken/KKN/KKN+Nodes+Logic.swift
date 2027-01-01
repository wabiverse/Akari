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

extension Kraken.Nodes
{
  /// Writes the game graphs of a scene as Swift on the game api. What plays is the compiled result, so a graph runs as
  /// fast as code written by hand, and the code can be read and carried on with.
  struct Logic
  {
    /// The whole script, or nothing when the scene has no game graph with anything in it.
    let script: String?
    /// What was wrong, by the path of the node.
    let faults: [String: String]

    init(_ graphs: [(graph: Graph, owner: String)])
    {
      var classes: [String: String] = [:]
      var bodies: [String] = []
      var uses: [String] = []
      var faults: [String: String] = [:]

      for (graph, owner) in graphs
      {
        var writer = Writer(graph)
        let body = writer.body()
        faults.merge(writer.faults) { first, _ in first }
        guard !body.isEmpty else { continue }

        // graphs that say the same thing share a class, so a crowd made from one graph compiles once
        let name = classes[body] ?? "Logic\(classes.count + 1)"
        if classes[body] == nil
        {
          classes[body] = name
          bodies.append("/// from \(graph.path)\nfinal class \(name): Logic\n{\n\(body)\n}")
        }
        uses.append("\(name)(\(Writer.quoted(owner))\(writer.arguments)),")
      }

      self.faults = faults
      script = uses.isEmpty ? nil : """
        import Foundation
        import Kraken

        \(bodies.map(Writer.indented).joined(separator: "\n\n"))

        Logic.run([
        \(uses.map { "  " + $0 }.joined(separator: "\n"))
        ])

        """
    }

    /// Writes the script where the game runs it from, which is the same place every time so that it only compiles when
    /// a graph changed.
    func save(for scene: URL?) -> URL?
    {
      guard let script else { return nil }

      let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Kraken/Graphs")
      let name = scene?.deletingPathExtension().lastPathComponent ?? "Untitled"
      let file = folder.appendingPathComponent("\(name).swift")

      do
      {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(script.utf8).write(to: file, options: .atomic)
        return file
      }
      catch
      {
        Console.error("couldn't write the graphs' script: \(error.localizedDescription)")
        return nil
      }
    }

    /// Reads every game graph of a scene with the prim each one is on.
    static func read(_ stage: UsdStage) -> [(graph: Graph, owner: String)]
    {
      Kraken.Nodes.graphs(stage).compactMap
      { path in
        guard let graph = Kraken.Nodes.read(stage,
                                            path,
                                            at: stage.GetStartTimeCode()),
          graph.purpose == .game else { return nil }

        let owner = path.split(separator: "/").dropLast().map { "/" + $0 }.joined()
        return (graph.tracked(on: stage), owner.isEmpty ? path : owner)
      }
    }

    /// The prims that the graphs of a scene work with, which a game has to hold to move them.
    static func cast(_ graphs: [(graph: Graph, owner: String)]) -> Set<String>
    {
      Set(graphs.flatMap { graph, owner in named(in: graph).map { $0.isEmpty ? owner : $0 } })
    }

    /// whether a graph asks what touches what, which prims with no collider need a shape for
    static func feels(_ graph: Graph) -> Bool
    {
      graph.nodes.contains
      { node in
        node.design == "game.touched"
          || node.design == "game.touches"
          || node.inside.map(feels) == true
      }
    }

    /// Every path a graph and the nodes inside it name, with an empty one for the prim the graph is on.
    private static func named(in graph: Graph) -> [String]
    {
      let plugs = graph.inlets + graph.nodes.flatMap(\.inputs)
      let mine = plugs.filter { $0.socket.kind == .entity && $0.source == nil }.map(\.value.text)

      return mine + graph.nodes.flatMap(given) + graph.nodes.compactMap(\.inside).flatMap(named)
    }

    /// the path a node hands to others through its wire, when it is one that stands for something in the scene
    private static func given(_ node: Node) -> [String]
    {
      switch node.design
      {
        case "game.self": [""]
        case "game.find": node.inputs.filter { $0.socket.name == "path" && $0.source == nil }.map(\.value.text)
        default: []
      }
    }
  }
}

private extension Kraken.Nodes
{
  /// Writes one graph as the inside of a class.
  struct Writer
  {
    private final class Frame
    {
      let graph: Graph
      let outer: (frame: Frame, node: Node)?

      init(_ graph: Graph,
           inside outer: (frame: Frame, node: Node)? = nil)
      {
        self.graph = graph
        self.outer = outer
      }
    }

    private let root: Frame
    private var numbers: [String: Int] = [:]
    private var declared: [String] = []
    private var open: Set<String> = []
    /// whether the flow being written happens at one moment instead of on every frame
    private var isMoment = false
    private(set) var faults: [String: String] = [:]

    init(_ graph: Graph)
    {
      root = Frame(graph)
    }

    /// The graph's own values, for the call that makes its object.
    var arguments: String
    {
      properties.map { ", \($0.name): \(Self.literal($0.plug.value, $0.plug.socket.kind))" }.joined()
    }

    private var properties: [(name: String, plug: Plug)]
    {
      root.graph.inlets.filter { $0.socket.kind != .flow && $0.socket.kind != .geometry }.map { (Self.name($0.socket.name), $0) }
    }

    // MARK: the class

    mutating func body() -> String
    {
      let events = events(in: root)
      guard !events.isEmpty else { return "" }

      var starts: [String] = []
      var updates: [String] = []
      var methods: [String] = []
      for (node, frame) in events
      {
        guard let design = Library.design(node.design ?? ""), let phrase = design.phrase else { continue }

        isMoment = design.isMoment
        let (moment, code): (Phrase.Moment, String) = switch phrase
        {
          case let .event(moment, code): (moment, filled(code, node, in: frame))
          case let .watching(memory, code): (.frame, remembered(memory, node) + filled(code, node, in: frame))
          default: (.frame, "")
        }
        let method = "\(Self.camelCased(node.title))\(number(node))"
        if moment == .start { starts.append(method) } else { updates.append(method) }
        methods.append("private func \(method)(_ frame: Frame)\n{\n\(code)\n}")
      }

      let kept = properties.map { "private let \($0.name): \(Self.type($0.plug.socket.kind))" }
      return ([
        (kept + declared).joined(separator: "\n"),
        initializer,
        call("start", starts),
        call("update", updates),
      ] + methods)
        .filter { !$0.isEmpty }
        .joined(separator: "\n\n")
    }

    private var initializer: String
    {
      // with nothing of its own to set, it is made the way every logic is
      guard !properties.isEmpty else { return "" }

      let parameters = properties.map { ", \($0.name): \(Self.type($0.plug.socket.kind))" }.joined()
      let kept = properties.map { "self.\($0.name) = \($0.name)" }.joined(separator: "\n")
      return "init(_ path: String\(parameters))\n{\n\(kept)\nsuper.init(path)\n}"
    }

    private func call(_ moment: String,
                      _ methods: [String]) -> String
    {
      methods.isEmpty ? "" : "override func \(moment)(_ frame: Frame)\n{\n\(methods.map { "\($0)(frame)" }.joined(separator: "\n"))\n}"
    }

    /// Every node that begins a flow, inside other nodes too, from the top of the graph down.
    private func events(in frame: Frame) -> [(Node, Frame)]
    {
      frame.graph.nodes.sorted { $0.place.y < $1.place.y }.flatMap
      { node -> [(Node, Frame)] in
        if node.isMuted { return [] }
        if let inside = node.inside { return events(in: Frame(inside, inside: (frame, node))) }

        switch Library.design(node.design ?? "")?.phrase
        {
          case .event?,
               .watching?: return [(node, frame)]
          default: return []
        }
      }
    }

    // MARK: following the flow

    /// The code of everything that comes after a flow output.
    private mutating func following(_ source: Source,
                                    in frame: Frame) -> String
    {
      let next = frame.graph.nodes.filter { $0.inputs.contains { $0.socket.kind == .flow && $0.sources.contains(source) } }
        .sorted { $0.place.y < $1.place.y }

      var out = next.map
      { node in
        node.inputs.filter { $0.socket.kind == .flow && $0.sources.contains(source) }
          .map { step(node, through: $0.socket.name, in: frame) }
          .joined(separator: "\n")
      }

      if let outer = frame.outer
      {
        out += frame.graph.outlets.filter { $0.socket.kind == .flow && $0.sources.contains(source) }
          .map { following(.node(outer.node.path, $0.socket.name), in: outer.frame) }
      }
      return out.filter { !$0.isEmpty }.joined(separator: "\n")
    }

    private mutating func step(_ node: Node,
                               through socket: String,
                               in frame: Frame) -> String
    {
      guard open.insert(node.path).inserted
      else
      {
        faults[node.path] = "the flow comes back around to it, which would never end"
        return ""
      }
      defer { open.remove(node.path) }

      if node.isMuted
      {
        return node.outputs.first { $0.kind == .flow }.map
        {
          following(.node(node.path, $0.name),
                    in: frame)
        } ?? ""
      }
      if let inside = node.inside
      {
        return following(.inlet(socket),
                         in: Frame(inside, inside: (frame, node)))
      }

      let design = Library.design(node.design ?? "")
      let before = isMoment
      isMoment = before || design?.isMoment == true
      defer { isMoment = before }

      switch design?.phrase
      {
        case let .step(code)?: return filled(code, node, in: frame)
        case let .motion(each, once)?: return filled(isMoment ? once : each, node, in: frame)
        case let .remembering(memory, code)?: return remembered(memory, node) + filled(code, node, in: frame)
        default:
          faults[node.path] = "this node can't be part of the flow"
          return ""
      }
    }

    /// Declares what a node keeps between frames.
    private mutating func remembered(_ memory: [String],
                                     _ node: Node) -> String
    {
      let mine = memory.map { $0.replacingOccurrences(of: "#", with: "\(number(node))") }
      declared += mine.filter { !declared.contains($0) }
      return ""
    }

    private mutating func number(_ node: Node) -> Int
    {
      if let known = numbers[node.path] { return known }

      numbers[node.path] = numbers.count + 1
      return numbers.count
    }

    // MARK: values

    private mutating func value(_ plug: Plug,
                                in frame: Frame) -> String
    {
      let wanted = plug.socket.kind
      switch plug.source
      {
        case nil: return Self.held(plug, wanted)
        case let .inlet(name)?:
          if let outer = frame.outer
          {
            guard let given = outer.node.inputs.first(where: { $0.socket.name == name }) else { break }

            return Self.converted(value(given, in: outer.frame), given.socket.kind, to: wanted)
          }
          guard let own = properties.first(where: { $0.plug.socket.name == name }) else { break }
          if !own.plug.track.isEmpty
          {
            return Self.converted(Self.held(own.plug, own.plug.socket.kind), own.plug.socket.kind, to: wanted)
          }

          return Self.converted(own.name, own.plug.socket.kind, to: wanted)
        case let .node(path, output)?:
          guard let node = frame.graph.node(path), let kind = node.outputs.first(where: { $0.name == output })?.kind
          else { break }

          return Self.converted(value(node, output, in: frame), kind, to: wanted)
      }
      return Self.literal(plug.value, wanted)
    }

    private mutating func value(_ node: Node,
                                _ output: String,
                                in frame: Frame) -> String
    {
      let empty = Self.literal(.none, node.outputs.first { $0.name == output }?.kind ?? .number)
      guard open.insert(node.path).inserted
      else
      {
        faults[node.path] = "its wires go around in a circle"
        return empty
      }
      defer { open.remove(node.path) }

      if let inside = node.inside
      {
        guard let outlet = inside.outlets.first(where: { $0.socket.name == output }) else { return empty }

        return value(outlet, in: Frame(inside, inside: (frame, node)))
      }

      let code: String? = switch Library.design(node.design ?? "")?.phrase
      {
        case let .value(code)?: code
        case let .values(codes)?: codes[output]
        case let .choice(name, codes)?: codes[node.inputs.first { $0.socket.name == name }?.value.text ?? ""]
        default: nil
      }
      guard let code
      else
      {
        faults[node.path] = "this node doesn't work in a game graph"
        return empty
      }
      return filled(code, node, in: frame)
    }

    // MARK: filling phrases in

    /// Puts a node's values and what follows it into its phrase. What goes in is never looked through again, so text
    /// that someone typed can't turn into code.
    private mutating func filled(_ phrase: String,
                                 _ node: Node,
                                 in frame: Frame) -> String
    {
      var out = ""
      var rest = Substring(Self.picked(phrase, node))

      while let mark = rest.firstIndex(where: { "$@#".contains($0) })
      {
        out += rest[..<mark]
        let kind = rest[mark]
        rest = rest[rest.index(after: mark)...]
        if kind == "#"
        {
          out += "\(number(node))"
          continue
        }

        let name = String(rest.prefix { $0.isLetter || $0.isNumber })
        rest = rest.dropFirst(name.count)
        if kind == "@" { out += following(.node(node.path, name), in: frame) }
        else if let plug = node.inputs.first(where: { $0.socket.name == name })
        {
          if plug.isMissingModel { faults[node.path] = "pick a model for it" }
          out += value(plug,
                       in: frame)
        }
      }
      return out + rest
    }

    /// Picks the part of a phrase that goes with a node's choice, written as `{name:a=x|b=y|*=z}`.
    private static func picked(_ phrase: String,
                               _ node: Node) -> String
    {
      guard phrase.hasPrefix("{"), phrase.hasSuffix("}"), let colon = phrase.firstIndex(of: ":") else { return phrase }

      let name = phrase[phrase.index(after: phrase.startIndex) ..< colon]
      let choice = node.inputs.first { $0.socket.name == name }?.value.text ?? ""
      let parts = phrase[phrase.index(after: colon)...].dropLast().split(separator: "|")
      let part = parts.first { $0.hasPrefix(choice + "=") } ?? parts.first { $0.hasPrefix("*=") } ?? ""
      return String(part.drop { $0 != "=" }.dropFirst())
    }

    // MARK: spelling

    static func quoted(_ text: String) -> String
    {
      String(reflecting: text)
    }

    static func literal(_ value: Literal,
                        _ kind: Kind,
                        options _: [String] = []) -> String
    {
      switch kind
      {
        case .number: "\(value.number)"
        case .whole: "\(Int(value.number.rounded()))"
        case .vector,
             .pair,
             .color: "Vec3(\(value.vector.x), \(value.vector.y), \(value.vector.z))"
        case .flag: "\(value.flag)"
        case .text,
             .file,
             .model: quoted(value.text)
        case .entity: value.text.isEmpty ? "entity" : "found(\(quoted(value.text)))"
        case .geometry,
             .surface,
             .flow: ""
      }
    }

    /// What a plug holds by itself, which follows its keys when it has any.
    private static func held(_ plug: Plug,
                             _ kind: Kind) -> String
    {
      guard !plug.track.isEmpty else { return literal(plug.value, kind, options: plug.socket.options) }

      let keys = plug.track.map { "(\($0.frame), \(literal($0.value, kind)))" }.joined(separator: ", ")
      return "game.along([\(keys)])"
    }

    private static func type(_ kind: Kind) -> String
    {
      switch kind
      {
        case .whole: "Int"
        case .vector,
             .pair,
             .color: "Vec3"
        case .flag: "Bool"
        case .text,
             .file,
             .model: "String"
        case .entity: "Entity"
        default: "Double"
      }
    }

    private static func converted(_ code: String,
                                  _ from: Kind,
                                  to wanted: Kind) -> String
    {
      let vectors: Set<Kind> = [
        .vector,
        .color,
        .pair,
      ]
      let isVector = vectors.contains(from)
      let wantsVector = vectors.contains(wanted)
      if from == wanted || isVector && wantsVector { return code }

      let number = isVector ? "(\(code)).length" : from == .flag ? "(\(code) ? 1.0 : 0.0)" : from == .whole ? "Double(\(code))" : code
      return switch wanted
      {
        case .number: number
        case .whole: "Int(\(number))"
        case .flag: "(\(number) > 0.5)"
        case .vector,
             .pair,
             .color: "Vec3(repeating: \(number))"
        default: code
      }
    }

    /// Turns a title into a name for a property, one that nothing a logic already has goes by.
    static func name(_ title: String) -> String
    {
      camelCased(title) + "Value"
    }

    private static func camelCased(_ title: String) -> String
    {
      let words = title.split { !$0.isLetter && !$0.isNumber }
      let joined = words.enumerated().map
      {
        $0.offset == 0 ? $0.element.prefix(1).lowercased() + $0.element.dropFirst()
          : $0.element.prefix(1).uppercased() + $0.element.dropFirst()
      }.joined()
      return joined.first?.isLetter ?? false ? joined : "value" + joined
    }

    /// Lines the code up by its braces, with no empty lines right inside them.
    static func indented(_ code: String) -> String
    {
      let lines = code.split(separator: "\n",
                             omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
      let kept = lines.enumerated().filter
      { i, line in
        guard line.isEmpty else { return true }

        let before = lines[..<i].last { !$0.isEmpty } ?? "{"
        let after = lines[i...].first { !$0.isEmpty } ?? "}"
        return !before.hasPrefix("{") && !after.hasPrefix("}")
      }.map(\.element)

      var depth = 0
      return kept.map
      { line in
        if line.hasPrefix("}") { depth -= 1 }
        defer { if line.hasPrefix("{") { depth += 1 } }

        return line.isEmpty ? "" : String(repeating: "  ", count: max(depth, 0)) + line
      }.joined(separator: "\n")
    }
  }
}
