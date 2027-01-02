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

import CxxStdlib
import Foundation
import HdAkari
import HydraKit

extension Kraken.Nodes
{
  /// Where a wire comes from.
  enum Source: Hashable
  {
    /// An output of the node at a path.
    case node(String, String)
    /// One of the inputs of the graph the node is in.
    case inlet(String)
  }

  /// An input of a node with what it holds and what is wired to it.
  struct Plug: Equatable
  {
    var socket: Socket
    var value: Literal
    /// What is wired to it. Only a place in the flow of a game takes more than one wire.
    var sources: [Source] = []
    /// Whether its value is animated, and keyed on the frame it was read at.
    var key = Kraken.KeyState.none
    /// Its value on every key, which only a game asks for since it runs without the timeline.
    var track: [Beat] = []

    var isAnimated: Bool
    {
      key != .none
    }

    var source: Source?
    {
      sources.first
    }

    /// Whether it asks for a model and has none, with no wire that brings one.
    var isMissingModel: Bool
    {
      socket.kind == .model
        && value.text.isEmpty
        && sources.isEmpty
    }
  }

  /// One node as the scene has it.
  struct Node: Equatable, Identifiable
  {
    var path: String
    var title: String
    /// The kind of node, or nothing for a node made of other nodes.
    var design: String?
    var place = SIMD2<Double>.zero
    var inputs: [Plug] = []
    var outputs: [Socket] = []
    var isMuted = false
    /// The Swift it runs, for a node that is written in place.
    var code: String?
    /// The nodes inside, for a node made of other nodes.
    var inside: Graph?
    /// The file it comes from, for a node that is shared between scenes.
    var origin: String?

    var id: String
    {
      path
    }
  }

  /// A graph as the scene has it, read once so that everything after can work on any thread.
  struct Graph: Equatable
  {
    var path: String
    var purpose: Purpose
    var nodes: [Node] = []
    /// What the graph takes from outside, which are its own properties.
    var inlets: [Plug] = []
    /// What the graph gives, and where each comes from.
    var outlets: [Plug] = []
    /// Where the boxes for both were put, once they have been.
    var inletsPlace: SIMD2<Double>?
    var outletsPlace: SIMD2<Double>?
    /// Whether it is a whole material, which gives what a material gives and nothing else.
    var isMaterial = false

    func node(_ path: String) -> Node?
    {
      nodes.first { $0.path == path }
    }

    /// Finds the graph at a path in here, however deep it is.
    func graph(at path: String) -> Graph?
    {
      if path == self.path { return self }

      return nodes.lazy.compactMap { $0.inside?.graph(at: path) }.first
    }
  }

  /// The names graphs are written under.
  enum Name
  {
    static let node = "Shader"
    static let graph = "NodeGraph"
    static let material = "Material"
    static let input = "inputs:"
    static let output = "outputs:"
    static let id = Tf.Token("info:id")
    static let implementation = Tf.Token("info:implementationSource")
    /// The output of a material that MaterialX surfaces go to.
    static let surface = "mtlx:surface"
    static let code = Tf.Token("info:swift:sourceCode")
    static let place = Tf.Token("ui:nodegraph:node:pos")
    static let inletsPlace = Tf.Token("ui:nodegraph:inputs:pos")
    static let outletsPlace = Tf.Token("ui:nodegraph:outputs:pos")
    static let purpose = Tf.Token("akari:nodes:purpose")
    static let muted = Tf.Token("akari:nodes:muted")
    /// Every kind of node goes by this in the scene, so that it can't be mistaken for a shader.
    static let prefix = "akari:"
  }
}

// MARK: reading

extension Kraken.Nodes
{
  /// Reads the graph at a path with everything inside it, with the values it has on a frame. It is called on the frame
  /// queue.
  static func read(_ stage: UsdStage,
                   _ path: String,
                   at frame: Double? = nil) -> Graph?
  {
    guard let prim = Kraken.SceneEdit.prim(stage, path),
          [Name.graph, Name.material].contains(prim.typeName.string) else { return nil }

    return $readingFrame.withValue(frame) { graph(prim, purpose: purpose(of: prim)) }
  }

  /// Every graph in the scene that isn't inside another.
  static func graphs(_ stage: UsdStage) -> [String]
  {
    var found: [String] = []
    var waiting = [stage.GetPseudoRoot()]
    while let prim = waiting.popLast()
    {
      if prim.typeName.string == Name.graph, prim.attribute(named: Name.purpose) != nil
      {
        found.append(prim.path.string)
        continue
      }
      waiting += prim.children
    }
    return found.sorted()
  }

  /// What a graph is for, which one inside another takes from the outer one.
  static func purpose(of prim: UsdPrim) -> Purpose
  {
    var at = prim
    while at.isValid
    {
      if at.typeName.string == Name.material { return .material }
      if let said = string(at.attribute(named: Name.purpose)), let purpose = Purpose(rawValue: said) { return purpose }

      at = at.parent
    }
    return .geometry
  }

  private static func graph(_ prim: UsdPrim,
                            purpose: Purpose) -> Graph
  {
    let path = prim.path.string
    var out = Graph(path: path, purpose: purpose)
    out.inlets = plugs(prim, Name.input).map { Plug(socket: $0.socket, value: $0.value, key: $0.key) }
    out.isMaterial = prim.typeName.string == Name.material
    out.outlets = out.isMaterial ? materialOutlets(prim) : plugs(prim, Name.output)
    out.inletsPlace = place(prim, Name.inletsPlace)
    out.outletsPlace = place(prim, Name.outletsPlace)

    for child in prim.children where child.isActive
    {
      switch child.typeName.string
      {
        case Name.node: out.nodes.append(node(child))
        case Name.graph: out.nodes.append(group(child, purpose: purpose))
        default: continue
      }
    }
    return placed(out, on: prim)
  }

  /// Finds a place for the nodes that have none in the scene. Materials made elsewhere often leave that out, and their
  /// nodes would all lie on top of each other.
  private static func placed(_ graph: Graph,
                             on prim: UsdPrim) -> Graph
  {
    let homeless = Set(prim.children.filter { place($0, Name.place) == nil }.map(\.path.string))
    guard graph.nodes.count > 1, graph.nodes.contains(where: { homeless.contains($0.path) }) else { return graph }

    let places = tidied(graph)
    var out = graph
    for i in out.nodes.indices where homeless.contains(out.nodes[i].path)
    {
      out.nodes[i].place = places[out.nodes[i].path] ?? .zero
    }
    return out
  }

  /// What a material gives. One with no surface yet has a place to wire one to.
  private static func materialOutlets(_ prim: UsdPrim) -> [Plug]
  {
    let titles = [
      Name.surface: "Surface",
      "surface": "Preview Surface",
      "ri:surface": "RenderMan Surface",
      "displacement": "Displacement",
      "mtlx:displacement": "Displacement",
    ]
    var outlets = plugs(prim, Name.output).filter { $0.source != nil }
    if !outlets.contains(where: { $0.socket.name.hasSuffix("surface") && !$0.socket.name.hasPrefix("ri:") })
    {
      outlets.insert(Plug(socket: Socket(name: Name.surface,
                                         title: "",
                                         kind: .surface), value: .none), at: 0)
    }

    return outlets.map
    { outlet in
      var outlet = outlet
      outlet.socket.kind = .surface
      outlet.socket.title = titles[outlet.socket.name] ?? outlet.socket.name
      return outlet
    }
  }

  /// Reads a node that does one thing.
  private static func node(_ prim: UsdPrim) -> Node
  {
    var out = common(prim)
    let said = string(prim.attribute(named: Name.id)) ?? ""
    out.design = said.hasPrefix(Name.prefix) ? String(said.dropFirst(Name.prefix.count)) : said

    guard let design = Library.design(out.design ?? "")
    else
    {
      // one from elsewhere shows what it has in the scene
      out.inputs = plugs(prim, Name.input)
      out.outputs = plugs(prim, Name.output).map(\.socket)
      return out
    }

    var sockets = (inputs: design.inputs, outputs: design.outputs)
    if design.id == Script.design
    {
      out.code = string(prim.attribute(named: Name.code)) ?? Script.starter
      sockets = Script.sockets(out.code ?? "")
    }

    out.inputs = sockets.inputs.map
    { socket in
      let attribute = prim.attribute(named: Tf.Token(Name.input + socket.name))
      return Plug(socket: socket,
                  value: attribute.flatMap { literal($0, socket.kind) } ?? socket.fallback,
                  sources: attribute.map { sources($0) } ?? [],
                  key: attribute.map { keyState($0) } ?? .none)
    }
    out.outputs = sockets.outputs

    // a shading node may have been given more than its design shows
    if design.isShading
    {
      let shown = Set(sockets.inputs.map(\.name))
      out.inputs += plugs(prim, Name.input).filter { !shown.contains($0.socket.name) }
    }
    return out
  }

  /// Reads a node that is made of other nodes, whose own inputs are its properties.
  private static func group(_ prim: UsdPrim,
                            purpose: Purpose) -> Node
  {
    var out = common(prim)
    let inside = graph(prim, purpose: purpose)
    out.inputs = plugs(prim, Name.input)
    out.outputs = inside.outlets.map(\.socket)
    out.inside = inside
    out.origin = origin(prim)
    return out
  }

  private static func common(_ prim: UsdPrim) -> Node
  {
    var out = Node(path: prim.path.string, title: title(prim))
    out.isMuted = flag(prim.attribute(named: Name.muted))
    out.place = place(prim, Name.place) ?? .zero
    return out
  }

  private static func place(_ prim: UsdPrim,
                            _ name: Tf.Token) -> SIMD2<Double>?
  {
    var place = Pixar.GfVec2f(0, 0)
    guard let attribute = prim.attribute(named: name), attribute.Get(&place, Pixar.UsdTimeCode.Default()) else { return nil }

    return SIMD2(Double(place[0]), Double(place[1]))
  }

  private static func title(_ prim: UsdPrim) -> String
  {
    let given = String(prim.GetDisplayName())
    return given.isEmpty ? prim.name.string : given
  }

  /// The file a shared node is brought in from.
  private static func origin(_ prim: UsdPrim) -> String?
  {
    var references = Pixar.UsdPrimCompositionQuery.GetDirectReferences(prim)
    for arc in references.GetCompositionArcs()
    {
      let layer = arc.GetTargetLayer()
      guard !layer.pointee.IsAnonymous() else { continue }

      return Kraken.Authoring.identifier(layer)
    }
    return nil
  }

  /// Reads the inputs or outputs that a graph declares on itself, in the order they were made.
  private static func plugs(_ prim: UsdPrim,
                            _ prefix: String) -> [Plug]
  {
    var found: [(order: Int, plug: Plug)] = []
    for attribute in prim.GetAttributes()
    {
      let name = attribute.name.string
      guard name.hasPrefix(prefix) else { continue }

      let details = Details(attribute)
      let socket = Socket(name: String(name.dropFirst(prefix.count)),
                          title: details.title ?? Kraken.Inspector.label(Tf.Token(String(name.dropFirst(prefix.count)))),
                          kind: details.kind,
                          fallback: literal(attribute, details.kind) ?? details.kind.empty,
                          range: details.range,
                          options: details.options)
      found.append((details.order, Plug(socket: socket,
                                        value: socket.fallback,
                                        sources: sources(attribute),
                                        key: keyState(attribute))))
    }

    return found.sorted { ($0.order, $0.plug.socket.name) < ($1.order, $1.plug.socket.name) }
      .map(\.plug)
  }

  /// Where the wires into an attribute come from.
  private static func sources(_ attribute: UsdAttribute) -> [Source]
  {
    var paths = Sdf.PathVector()
    guard attribute.GetConnections(&paths) else { return [] }

    return (0 ..< Int(paths.size())).compactMap { source(paths[$0]) }
  }

  private static func source(_ path: Sdf.Path) -> Source?
  {
    let name = path.name
    if name.hasPrefix(Name.output)
    {
      return .node(path.GetPrimPath().string, String(name.dropFirst(Name.output.count)))
    }

    return name.hasPrefix(Name.input) ? .inlet(String(name.dropFirst(Name.input.count))) : nil
  }

  static func literal(_ attribute: UsdAttribute,
                      _ kind: Kind) -> Literal?
  {
    let time = readingTime
    switch kind
    {
      case .geometry,
           .flow,
           .surface:
        return nil
      case .pair:
        var value = Pixar.GfVec2f(0, 0)
        return attribute.Get(&value, time) ? .vector(SIMD3(Double(value[0]), Double(value[1]), 0)) : nil
      case .file:
        var value = Pixar.SdfAssetPath()
        guard attribute.Get(&value, time) else { return nil }

        #if compiler(>=6.4)
          return .text(String(value.GetAssetPathConsuming()))
        #else
          return .text(String(value.GetAssetPath()))
        #endif
      case .number:
        var value = Float(0)
        return attribute.Get(&value, time) ? .number(Double(value)) : nil
      case .whole:
        var value = Int32(0)
        return attribute.Get(&value, time) ? .number(Double(value)) : nil
      case .vector,
           .color:
        var value = Pixar.GfVec3f(0, 0, 0)
        guard attribute.Get(&value, time) else { return nil }

        return .vector(SIMD3(Double(value[0]), Double(value[1]), Double(value[2])))
      case .flag:
        var value = false
        return attribute.Get(&value, time) ? .flag(value) : nil
      case .text,
           .entity,
           .model:
        return string(attribute).map { .text($0) }
    }
  }

  static func string(_ attribute: UsdAttribute?) -> String?
  {
    guard let attribute else { return nil }

    let time = readingTime
    var token = Tf.Token()
    if attribute.Get(&token, time) { return token.string }

    var text = std.string()
    return attribute.Get(&text, time) ? String(text) : nil
  }

  private static func flag(_ attribute: UsdAttribute?) -> Bool
  {
    var value = false
    guard let attribute, attribute.Get(&value, Pixar.UsdTimeCode.Default()) else { return false }

    return value
  }
}

extension Kraken.Nodes
{
  /// What a graph's own input or output says about itself beside its value.
  struct Details
  {
    var kind: Kind
    var title: String?
    var range: ClosedRange<Double>?
    var options: [String] = []
    var order = 0

    private static let key = Tf.Token("akariSocket")

    init(_ socket: Socket,
         order: Int)
    {
      kind = socket.kind
      title = socket.title
      range = socket.range
      options = socket.options
      self.order = order
    }

    /// Reads what was written, or goes by the attribute's type where nothing was.
    init(_ attribute: UsdAttribute)
    {
      kind = Self.kind(of: attribute)
      let shown = String(attribute.GetDisplayName())
      title = shown.isEmpty ? nil : shown

      let held = attribute.GetCustomDataByKey(Self.key)
      let words = held.IsEmpty() ? [] : String(Pixar.TfStringify(held)).split(separator: ";",
                                                                              omittingEmptySubsequences: false)
      guard words.count >= 5 else { return }

      if let said = Kind(rawValue: String(words[0])) { kind = said }
      order = Int(words[1]) ?? 0
      if let low = Double(words[2]), let high = Double(words[3]), low < high { range = low ... high }
      options = words[4].split(separator: ",").map(String.init)
    }

    func write(to attribute: UsdAttribute)
    {
      if let title { _ = attribute.SetDisplayName(std.string(title)) }

      let words = [
        kind.rawValue,
        "\(order)",
        range.map { "\($0.lowerBound)" } ?? "",
        range.map { "\($0.upperBound)" } ?? "",
        options.joined(separator: ","),
      ]
      attribute.SetCustomDataByKey(Self.key, Pixar.VtValue(std.string(words.joined(separator: ";"))))
    }

    private static func kind(of attribute: UsdAttribute) -> Kind
    {
      let type = attribute.typeName
      if type == Kind.surface.type { return attribute.name.string.hasPrefix(Name.output) ? .surface : .text }

      let kinds: [Kind] = [
        .number,
        .whole,
        .color,
        .vector,
        .flag,
        .text,
        .geometry,
        .pair,
        .file,
      ]
      return kinds.first { $0.type == type } ?? .number
    }
  }
}

extension Kraken.Nodes.Kind
{
  /// What a socket of this kind holds before anyone sets it.
  var empty: Kraken.Nodes.Literal
  {
    switch self
    {
      case .geometry,
           .flow,
           .surface: .none
      case .number,
           .whole: .number(0)
      case .vector,
           .pair,
           .color: .vector(.zero)
      case .flag: .flag(false)
      case .text,
           .file,
           .entity,
           .model: .text("")
    }
  }
}
