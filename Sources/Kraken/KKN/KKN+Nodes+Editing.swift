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

// every function here is called on the frame queue, inside an action that the layout began, so that one undo takes back
// all of it

extension Kraken.Nodes
{
  /// The end of a wire: a socket of a node, or of the graph itself.
  struct End: Hashable
  {
    /// The node's path, or the graph's own for what the graph takes and gives.
    var path: String
    var socket: String
  }

  // MARK: making graphs

  /// Makes a graph on a prim. A geometry graph starts out giving back the mesh it gets.
  @discardableResult
  static func create(_ stage: UsdStage,
                     on owner: String,
                     _ purpose: Purpose,
                     name: String? = nil) -> String?
  {
    guard purpose != .material else { return createMaterial(stage, for: owner) }

    let base = name ?? (purpose == .geometry ? "Nodes" : "Logic")

    return Kraken.Authoring.inDepartment(stage, for: Sdf.Path(owner))
    { () -> String? in
      let path = Kraken.SceneEdit.uniqueChild(stage, Sdf.Path(owner), base)
      let prim = stage.DefinePrim(path, Tf.Token(Name.graph))
      guard prim.isValid else { return nil }

      token(prim, Name.purpose, purpose.rawValue)
      placeEnds(prim, around: 0 ... 0)
      guard purpose == .geometry else { return path.string }

      declare(prim, .geometry(), isInput: true)
      let outlet = declare(prim, .geometry(), isInput: false)
      wire(outlet, from: Sdf.Path("\(path.string).\(Name.input)geometry"))
      return path.string
    }
  }

  /// Makes a material with a surface in it and puts it on something.
  private static func createMaterial(_ stage: UsdStage,
                                     for owner: String) -> String?
  {
    guard let target = Kraken.SceneEdit.prim(stage, owner), !target.IsInstanceProxy() else { return nil }

    let path = Kraken.Authoring.inDepartment(stage, for: target.path)
    { () -> String in
      let home = stage.GetDefaultPrim()
      let scope = (home.isValid ? home.path : Sdf.Path.absoluteRootPath()).AppendChild(Tf.Token("Materials"))
      if !stage.GetPrimAtPath(scope).isValid { _ = stage.DefinePrim(scope, .scope) }

      let name = (target.name.string.isEmpty ? "" : target.name.string) + "Material"
      let material = UsdShade.Material.define(stage, path: Kraken.SceneEdit.uniqueChild(stage, scope, name))
      placeEnds(material.GetPrim(), around: 0 ... 0)
      _ = UsdShade.MaterialBindingAPI.apply(target).bind(material)
      return material.GetPrim().path.string
    }

    if let design = Library.material.first,
       let surface = add(stage,
                         to: path,
                         design,
                         at: .zero)
    {
      connect(stage,
              in: path,
              .node(surface, design.outputs[0].name),
              to: End(path: path, socket: Name.surface))
    }
    return path
  }

  // MARK: adding and taking away

  /// Adds a node of a kind and returns its path.
  @discardableResult
  static func add(_ stage: UsdStage,
                  to graph: String,
                  _ design: Design,
                  at place: SIMD2<Double>) -> String?
  {
    var made: String?
    Kraken.Authoring.edit(stage, graph)
    { prim, stage in
      let path = Kraken.SceneEdit.uniqueChild(stage, prim.path, design.title.filter { $0.isLetter || $0.isNumber })
      let node = stage.DefinePrim(path, Tf.Token(Name.node))
      guard node.isValid else { return false }

      token(node, Name.implementation, design.id == Script.design ? "sourceCode" : "id")
      token(node, Name.id, design.name)
      _ = node.SetDisplayName(std.string(design.title))
      if design.id == Script.design { text(node, Name.code, Script.starter) }
      move(node, to: place)
      made = path.string
      return true
    }
    return made
  }

  /// Gives a node that sizes and turns uvs the mesh's own to start from, which it doesn't take by itself.
  static func feedPlace(_ stage: UsdStage,
                        in graph: String,
                        _ path: String)
  {
    guard let node = read(stage, graph)?.node(path),
          node.design == Library.placing,
          let design = Library.design("ND_texcoord_vector2"),
          let uvs = add(stage,
                        to: graph,
                        design,
                        at: node.place - SIMD2(Board.Metrics.width + Board.Metrics.gap, 0)) else { return }

    connect(stage,
            in: graph,
            .node(uvs, "out"),
            to: End(path: path, socket: "texcoord"))
  }

  /// Brings a graph saved in a file in as a node. The file stays the one place it is edited, and the values set here
  /// only count for this scene.
  @discardableResult
  static func bring(_ stage: UsdStage,
                    into graph: String,
                    _ file: String,
                    at place: SIMD2<Double>) -> String?
  {
    var made: String?
    Kraken.Authoring.edit(stage, graph)
    { prim, stage in
      let name = URL(fileURLWithPath: file).deletingPathExtension().lastPathComponent
      let path = Kraken.SceneEdit.uniqueChild(stage, prim.path, name)
      let node = stage.DefinePrim(path, Tf.Token(Name.graph))
      guard node.isValid else { return false }

      var references = node.GetReferences()
      _ = references.AddReference(std.string(file),
                                  Pixar.SdfLayerOffset(offset: 0, scale: 1),
                                  Pixar.UsdListPositionBackOfPrependList)
      move(node, to: place)
      made = path.string
      return true
    }
    return made
  }

  /// Takes nodes out. With `healing`, what was wired into a node goes on to whatever it was wired to.
  static func remove(_ stage: UsdStage,
                     from graph: String,
                     _ paths: [String],
                     healing: Bool = false)
  {
    guard let before = read(stage, graph) else { return }

    let gone = Set(paths)
    for (end, plug) in wired(before) where !gone.contains(end.path)
    {
      let kept = plug.sources.compactMap
      { source -> Source? in
        guard case let .node(path, output) = source, gone.contains(path) else { return source }

        return healing ? passing(before,
                                 path,
                                 output,
                                 gone) : nil
      }
      if kept != plug.sources
      {
        connect(stage,
                before,
                end,
                kept)
      }
    }

    for path in paths
    {
      Kraken.SceneEdit.remove(stage, path)
    }
  }

  /// The source that stands in for a node's output once the node is gone.
  private static func passing(_ graph: Graph,
                              _ path: String,
                              _ output: String,
                              _ gone: Set<String>) -> Source?
  {
    guard let node = graph.node(path),
          let kind = node.outputs.first(where: { $0.name == output })?.kind,
          let source = node.inputs.first(where: { $0.socket.kind.fits(kind) && $0.source != nil })?.source
    else { return nil }

    if case let .node(next, socket) = source, gone.contains(next)
    {
      return next == path ? nil : passing(graph,
                                          next,
                                          socket,
                                          gone.subtracting([path]))
    }
    return source
  }

  /// Copies nodes, along with the wires between them and into them, and returns the copies.
  @discardableResult
  static func duplicate(_ stage: UsdStage,
                        in graph: String,
                        _ paths: [String],
                        by step: SIMD2<Double> = SIMD2(30, 30)) -> [String]
  {
    guard let before = read(stage, graph) else { return [] }

    var copies: [String: String] = [:]
    for path in paths
    {
      let copy = Kraken.SceneEdit.duplicate(stage, path)
      if !copy.isEmpty { copies[path] = copy }
    }

    for (path, copy) in copies
    {
      guard let node = before.node(path) else { continue }

      Kraken.Authoring.edit(stage, copy)
      { prim, _ in
        move(prim, to: node.place + step)
        return true
      }
      for plug in node.inputs where !plug.sources.isEmpty
      {
        let sources = plug.sources.map
        { source -> Source in
          guard case let .node(from, output) = source, let twin = copies[from] else { return source }

          return .node(twin, output)
        }
        connect(stage,
                before,
                End(path: copy, socket: plug.socket.name),
                sources)
      }
    }
    return paths.compactMap { copies[$0] }
  }

  // MARK: wires

  /// Wires a source to an end. A flow socket keeps the wires it has, and any other lets go of the one before.
  static func connect(_ stage: UsdStage,
                      in graph: String,
                      _ source: Source,
                      to end: End)
  {
    guard let before = read(stage, graph) else { return }

    let plug = wired(before).first { $0.end == end }?.plug
    if let between = converter(before,
                               source,
                               end,
                               plug?.socket.kind),
      let made = add(stage,
                     to: graph,
                     between.design,
                     at: between.place)
    {
      connect(stage,
              in: graph,
              source,
              to: End(path: made, socket: "in"))
      connect(stage,
              in: graph,
              .node(made, "out"),
              to: end)
      return
    }

    let isFlow = plug?.socket.kind == .flow
    let kept = isFlow ? (plug?.sources ?? []).filter { $0 != source } : []
    connect(stage,
            before,
            end,
            kept + [source])
  }

  /// The node that a material needs between two sockets of different kinds, and where it goes. Every value of a material
  /// has one kind, and other renderers don't turn one into another on their own.
  private static func converter(_ graph: Graph,
                                _ source: Source,
                                _ end: End,
                                _ kind: Kind?) -> (design: Design, place: SIMD2<Double>)?
  {
    guard graph.purpose == .material,
          let from = graph.kind(of: source),
          let to = kind,
          let design = Library.converter(from: from, to: to),
          graph.node(end.path)?.design?.hasPrefix("Usd") != true else { return nil }

    let target = graph.node(end.path)?.place ?? graph.outletsPlace ?? .zero
    var start = graph.inletsPlace ?? target
    if case let .node(path, _) = source, let node = graph.node(path) { start = node.place }
    return (design, (start + target) / 2 + SIMD2(0, Board.Metrics.header * 2))
  }

  /// Takes the wires off an end, or only the one from `source`.
  static func disconnect(_ stage: UsdStage,
                         in graph: String,
                         _ end: End,
                         from source: Source? = nil)
  {
    guard let before = read(stage, graph), let plug = wired(before).first(where: { $0.end == end })?.plug else { return }

    connect(stage,
            before,
            end,
            source.map { gone in plug.sources.filter { $0 != gone } } ?? [])
  }

  /// Every place in a graph that a wire can end at.
  static func wired(_ graph: Graph) -> [(end: End, plug: Plug)]
  {
    graph.nodes.flatMap { node in node.inputs.map { (End(path: node.path, socket: $0.socket.name), $0) } }
      + graph.outlets.map { (End(path: graph.path, socket: $0.socket.name), $0) }
  }

  /// Whether wiring a source to an end would lead back around to the source.
  static func loops(_ graph: Graph,
                    _ source: Source,
                    to end: End) -> Bool
  {
    guard case let .node(from, _) = source, end.path != graph.path else { return false }

    var waiting = [from]
    var seen: Set<String> = []
    while let path = waiting.popLast()
    {
      if path == end.path { return true }
      guard seen.insert(path).inserted, let node = graph.node(path) else { continue }

      for source in node.inputs.flatMap(\.sources)
      {
        if case let .node(next, _) = source { waiting.append(next) }
      }
    }
    return false
  }

  private static func connect(_ stage: UsdStage,
                              _ graph: Graph,
                              _ end: End,
                              _ sources: [Source])
  {
    Kraken.Authoring.edit(stage, end.path)
    { prim, _ in
      let isOutlet = end.path == graph.path
      let name = (isOutlet ? Name.output : Name.input) + end.socket
      let kind = wired(graph).first { $0.end == end }?.plug.socket.kind
      guard let attribute = prim.attribute(named: Tf.Token(name))
        ?? prim.createAttribute(name: Tf.Token(name),
                                typeName: (kind ?? kindOf(end, graph)).type,
                                custom: false) else { return false }

      wire(attribute, from: sources.map { path(of: $0, in: graph.path) })
      return true
    }
  }

  /// The kind of a socket on a node the graph was read without, such as a fresh copy.
  private static func kindOf(_ end: End,
                             _ graph: Graph) -> Kind
  {
    graph.nodes.lazy.flatMap(\.inputs).first { $0.socket.name == end.socket }?.socket.kind ?? .number
  }

  private static func path(of source: Source,
                           in graph: String) -> Sdf.Path
  {
    switch source
    {
      case let .node(path, output): Sdf.Path("\(path).\(Name.output)\(output)")
      case let .inlet(name): Sdf.Path("\(graph).\(Name.input)\(name)")
    }
  }

  private static func wire(_ attribute: UsdAttribute,
                           from sources: [Sdf.Path])
  {
    var paths = Sdf.PathVector()
    for source in sources
    {
      declareSource(attribute.GetStage(), source, attribute.typeName)
      paths.push_back(source)
    }
    _ = attribute.SetConnections(paths)
  }

  private static func wire(_ attribute: UsdAttribute?,
                           from source: Sdf.Path)
  {
    if let attribute { wire(attribute, from: [source]) }
  }

  /// Declares the output a wire starts at, since other tools only follow wires between attributes that are there.
  private static func declareSource(_ stage: Pixar.UsdStageWeakPtr,
                                    _ path: Sdf.Path,
                                    _ type: Pixar.SdfValueTypeName)
  {
    let prim = stage.pointee.GetPrimAtPath(path.GetPrimPath())
    let name = Tf.Token(path.name)
    guard prim.isValid, prim.attribute(named: name) == nil else { return }

    _ = prim.createAttribute(name: name,
                             typeName: type,
                             custom: false)
  }

  // MARK: values

  /// Sets what a socket holds while nothing is wired to it.
  static func set(_ stage: UsdStage,
                  _ end: End,
                  _ kind: Kind,
                  _ value: Literal)
  {
    Kraken.Authoring.edit(stage, end.path) { _, stage in assign(stage, end, kind, value) }
  }

  /// Sets what a socket holds in whichever layer is being edited.
  static func assign(_ stage: UsdStage,
                     _ end: End,
                     _ kind: Kind,
                     _ value: Literal) -> Bool
  {
    guard let prim = Kraken.SceneEdit.prim(stage, end.path) else { return false }

    let name = Tf.Token(Name.input + end.socket)
    guard let attribute = prim.attribute(named: name)
      ?? prim.createAttribute(name: name,
                              typeName: kind.type,
                              custom: false) else { return false }

    return write(attribute, kind, value)
  }

  @discardableResult
  private static func write(_ attribute: UsdAttribute,
                            _ kind: Kind,
                            _ value: Literal) -> Bool
  {
    switch kind
    {
      case .geometry,
           .flow,
           .surface:
        return false
      case .pair: return attribute.Set(Pixar.GfVec2f(Float(value.vector.x), Float(value.vector.y)),
                                       Pixar.UsdTimeCode.Default())
      case .file: return write(attribute, file: value.text)
      case .number: return attribute.set(Float(value.number))
      case .whole: return attribute.set(Int32(value.number.rounded()))
      case .vector,
           .color:
        let v = SIMD3<Float>(value.vector)
        return attribute.set(Pixar.GfVec3f(v.x, v.y, v.z))
      case .flag: return attribute.set(value.flag)
      case .text,
           .entity,
           .model: return attribute.Set(Pixar.VtValue(std.string(value.text)), Pixar.UsdTimeCode.Default())
    }
  }

  /// Sets a file. The colors of an everyday picture are marked as what they are, so that they aren't read as light.
  private static func write(_ attribute: UsdAttribute,
                            file: String) -> Bool
  {
    let isColor = string(attribute.GetPrim().attribute(named: Name.id)) == "ND_image_color3"
    let isLinear = [
      "exr",
      "hdr",
    ].contains(URL(fileURLWithPath: file).pathExtension.lowercased())
    if isColor { attribute.SetColorSpace(Tf.Token(isLinear ? "lin_rec709" : "srgb_texture")) }

    return attribute.set(Pixar.SdfAssetPath(std.string(file)))
  }

  static func setCode(_ stage: UsdStage,
                      _ node: String,
                      _ code: String)
  {
    Script.Permission.give(code)
    Kraken.Authoring.edit(stage, node)
    { prim, _ in
      text(prim, Name.code, code)
      return true
    }
  }

  static func setMuted(_ stage: UsdStage,
                       _ node: String,
                       _ isMuted: Bool)
  {
    Kraken.Authoring.edit(stage, node)
    { prim, _ in
      let attribute = prim.attribute(named: Name.muted)
        ?? prim.createAttribute(name: Name.muted,
                                typeName: Sdf.getValueType(for: .bool),
                                custom: true,
                                variability: .uniform)
      return attribute?.set(isMuted) ?? false
    }
  }

  static func rename(_ stage: UsdStage,
                     _ node: String,
                     _ title: String)
  {
    Kraken.Authoring.edit(stage, node) { prim, _ in prim.SetDisplayName(std.string(title)) }
  }

  static func move(_ stage: UsdStage,
                   _ places: [String: SIMD2<Double>])
  {
    for (path, place) in places
    {
      let (owner, name) = moved(at: path)
      Kraken.Authoring.edit(stage, owner)
      { prim, _ in
        move(prim, name, to: place)
        return true
      }
    }
  }

  /// What is moved by a path: a node, or one of the boxes at the ends of a graph.
  private static func moved(at path: String) -> (owner: String, name: Tf.Token)
  {
    for (end, name) in [
      (Ends.inlets, Name.inletsPlace),
      (Ends.outlets, Name.outletsPlace),
    ] where path.hasSuffix(end)
    {
      return (String(path.dropLast(end.count)), name)
    }
    return (path, Name.place)
  }

  /// What comes after a graph's path for the boxes that show what it takes and gives.
  enum Ends
  {
    static let inlets = ".inputs"
    static let outlets = ".outputs"
  }

  /// Puts the boxes at both ends of a graph, with room between them for what goes there next.
  private static func placeEnds(_ prim: UsdPrim,
                                around x: ClosedRange<Double>,
                                y: Double = 0)
  {
    move(prim, Name.inletsPlace, to: SIMD2(x.lowerBound - 380, y))
    move(prim, Name.outletsPlace, to: SIMD2(x.upperBound + 380, y))
  }

  private static func move(_ prim: UsdPrim,
                           _ name: Tf.Token = Name.place,
                           to place: SIMD2<Double>)
  {
    let attribute = prim.attribute(named: name)
      ?? prim.createAttribute(name: name,
                              typeName: Sdf.getValueType(for: .float2),
                              custom: false,
                              variability: .uniform)
    _ = attribute?.Set(Pixar.GfVec2f(Float(place.x), Float(place.y)), Pixar.UsdTimeCode.Default())
  }

  private static func token(_ prim: UsdPrim,
                            _ name: Tf.Token,
                            _ value: String)
  {
    let attribute = prim.attribute(named: name)
      ?? prim.createAttribute(name: name,
                              typeName: Sdf.getValueType(for: .token),
                              custom: false,
                              variability: .uniform)
    _ = attribute?.Set(Tf.Token(value), Pixar.UsdTimeCode.Default())
  }

  private static func text(_ prim: UsdPrim,
                           _ name: Tf.Token,
                           _ value: String)
  {
    let attribute = prim.attribute(named: name)
      ?? prim.createAttribute(name: name,
                              typeName: Sdf.getValueType(for: .string),
                              custom: false,
                              variability: .uniform)
    _ = attribute?.Set(Pixar.VtValue(std.string(value)), Pixar.UsdTimeCode.Default())
  }
}

// MARK: a graph's own properties

extension Kraken.Nodes
{
  /// Declares something the graph takes or gives. What it takes shows up as a property wherever the graph is used.
  @discardableResult
  private static func declare(_ prim: UsdPrim,
                              _ socket: Socket,
                              isInput: Bool,
                              order: Int = 0) -> UsdAttribute?
  {
    let name = Tf.Token((isInput ? Name.input : Name.output) + socket.name)
    guard let attribute = prim.attribute(named: name)
      ?? prim.createAttribute(name: name,
                              typeName: socket.kind.type,
                              custom: false) else { return nil }

    Details(socket, order: order).write(to: attribute)
    if isInput { write(attribute, socket.kind, socket.fallback) }
    return attribute
  }

  /// Adds a property to a graph and returns the name it took.
  @discardableResult
  static func declare(_ stage: UsdStage,
                      _ graph: String,
                      _ socket: Socket,
                      isInput: Bool) -> String?
  {
    guard let before = read(stage, graph) else { return nil }

    let there = (isInput ? before.inlets : before.outlets).map(\.socket.name)
    var fresh = socket
    var i = 2
    while there.contains(fresh.name)
    {
      fresh.name = socket.name + "\(i)"
      i += 1
    }

    let made = fresh
    return Kraken.Authoring.edit(stage, graph) { prim, _ in declare(prim,
                                                                    made,
                                                                    isInput: isInput,
                                                                    order: there.count) != nil }
      ? made.name : nil
  }

  /// Changes what a property is called and how far it goes, without touching its value or its wires.
  static func describe(_ stage: UsdStage,
                       _ graph: String,
                       _ socket: Socket,
                       isInput: Bool)
  {
    Kraken.Authoring.edit(stage, graph)
    { prim, _ in
      guard let attribute = prim.attribute(named: Tf.Token((isInput ? Name.input : Name.output) + socket.name))
      else { return false }

      Details(socket, order: Details(attribute).order).write(to: attribute)
      return true
    }
  }

  /// Takes a property off a graph, along with the wires that ran to it.
  static func withdraw(_ stage: UsdStage,
                       _ graph: String,
                       _ name: String,
                       isInput: Bool)
  {
    guard let before = read(stage, graph) else { return }

    if isInput
    {
      for (end, plug) in wired(before) where plug.sources.contains(.inlet(name))
      {
        connect(stage,
                before,
                end,
                plug.sources.filter { $0 != .inlet(name) })
      }
    }
    Kraken.Authoring.edit(stage, graph)
    { prim, _ in
      var owner = prim
      return owner.RemoveProperty(Tf.Token((isInput ? Name.input : Name.output) + name))
    }
  }

  /// Makes a node's socket a property of the graph it is in, keeping the value it has.
  @discardableResult
  static func promote(_ stage: UsdStage,
                      in graph: String,
                      _ end: End) -> String?
  {
    guard let plug = read(stage, graph)?.node(end.path)?.inputs.first(where: { $0.socket.name == end.socket })
    else { return nil }

    var socket = plug.socket
    socket.fallback = plug.value
    guard let name = declare(stage,
                             graph,
                             socket,
                             isInput: true) else { return nil }

    connect(stage,
            in: graph,
            .inlet(name),
            to: end)
    return name
  }
}

// MARK: nodes made of nodes

extension Kraken.Nodes
{
  /// Puts nodes away inside one node. The wires that crossed over become the new node's own inputs and outputs.
  @discardableResult
  static func group(_ stage: UsdStage,
                    in graph: String,
                    _ paths: [String],
                    named title: String = "Group") -> String?
  {
    guard let before = read(stage, graph) else { return nil }

    let chosen = Set(paths)
    let nodes = before.nodes.filter { chosen.contains($0.path) }
    guard !nodes.isEmpty,
          let path = shell(stage,
                           graph,
                           title,
                           around: nodes) else { return nil }

    // a wire from outside comes in through one socket, however many nodes in here it runs to
    var entries: [Source: String] = [:]
    var inner: [(End, [Source])] = []
    for node in nodes
    {
      for plug in node.inputs where !plug.sources.isEmpty
      {
        let sources = plug.sources.compactMap
        { source -> Source? in
          if case let .node(from, output) = source, chosen.contains(from)
          {
            return .node(moved(from,
                               into: path), output)
          }
          if let known = entries[source] { return .inlet(known) }

          var socket = plug.socket
          socket.fallback = plug.value
          guard let name = declare(stage,
                                   path,
                                   socket,
                                   isInput: true) else { return nil }

          entries[source] = name
          return .inlet(name)
        }
        inner.append((End(path: moved(node.path, into: path), socket: plug.socket.name), sources))
      }
    }

    // what ran out of here to a node that stays now runs from the new node
    var exits: [Source: String] = [:]
    var outer: [(End, [Source])] = []
    for (end, plug) in wired(before) where !chosen.contains(end.path) && !plug.sources.isEmpty
    {
      let sources = plug.sources.map
      { source -> Source in
        guard case let .node(from, output) = source, chosen.contains(from) else { return source }

        if exits[source] == nil, let node = before.node(from), let socket = node.outputs.first(where: { $0.name == output })
        {
          exits[source] = declare(stage,
                                  path,
                                  socket,
                                  isInput: false)
        }
        return exits[source].map { .node(path, $0) } ?? source
      }
      if sources != plug.sources { outer.append((end, sources)) }
    }

    for node in nodes
    {
      _ = carry(stage, node.path, to: moved(node.path, into: path))
    }

    guard let after = read(stage, path) else { return path }

    for (end, sources) in inner
    {
      connect(stage,
              after,
              end,
              sources)
    }
    for (source, name) in exits
    {
      guard case let .node(from, output) = source else { continue }

      connect(stage,
              after,
              End(path: path, socket: name),
              [.node(moved(from, into: path), output)])
    }
    for (source, name) in entries
    {
      connect(stage,
              in: graph,
              source,
              to: End(path: path, socket: name))
    }
    for (end, sources) in outer
    {
      connect(stage,
              before,
              end,
              sources)
    }
    return path
  }

  /// Takes a node made of nodes apart again, wiring what was inside straight to what was outside.
  @discardableResult
  static func ungroup(_ stage: UsdStage,
                      in graph: String,
                      _ path: String) -> [String]
  {
    guard let before = read(stage, graph), let node = before.node(path), let inside = node.inside else { return [] }

    let middle = inside.nodes.reduce(SIMD2<Double>.zero) { $0 + $1.place } / Double(max(inside.nodes.count, 1))
    var places: [String: SIMD2<Double>] = [:]
    var names: [String: String] = [:]
    for child in inside.nodes
    {
      let target = Kraken.SceneEdit.uniqueChild(stage, Sdf.Path(graph), String(child.path.split(separator: "/").last ?? "Node"))
      guard carry(stage, child.path, to: target.string) else { continue }

      names[child.path] = target.string
      places[target.string] = node.place + child.place - middle
    }

    /// Finds what a wire inside runs to once the walls are gone.
    func outside(_ source: Source) -> [Source]
    {
      switch source
      {
        case let .node(from, output): names[from].map { [.node($0, output)] } ?? []
        case let .inlet(name): node.inputs.first { $0.socket.name == name }?.sources ?? []
      }
    }

    guard let after = read(stage, graph) else { return [] }

    for child in inside.nodes
    {
      guard let name = names[child.path] else { continue }

      for plug in child.inputs where !plug.sources.isEmpty
      {
        let end = End(path: name, socket: plug.socket.name)
        connect(stage,
                after,
                end,
                plug.sources.flatMap(outside))
        if case let .inlet(property)? = plug.source,
           let held = node.inputs.first(where: { $0.socket.name == property }),
           held.sources.isEmpty
        {
          set(stage,
              end,
              plug.socket.kind,
              held.value)
        }
      }
    }
    for (end, plug) in wired(before) where end.path != path
    {
      let sources = plug.sources.flatMap
      { source -> [Source] in
        guard case let .node(from, output) = source, from == path else { return [source] }

        return inside.outlets.first { $0.socket.name == output }?.sources.flatMap(outside) ?? []
      }
      if sources != plug.sources
      {
        connect(stage,
                after,
                end,
                sources)
      }
    }

    move(stage, places)
    Kraken.SceneEdit.remove(stage, path)
    return inside.nodes.compactMap { names[$0.path] }
  }

  /// Saves a node made of nodes to a file of its own, and has the scene use it from there. Its values stay with the
  /// scene, so every use can be set differently.
  static func share(_ stage: UsdStage,
                    _ path: String,
                    to file: URL) -> Bool
  {
    guard let prim = Kraken.SceneEdit.prim(stage, path), let graph = read(stage, path) else { return false }

    let name = prim.name.string
    let department = Kraken.Authoring.department(stage)
    guard department.pointee.HasSpec(prim.path) else { return false }

    let made = Pixar.SdfLayer.CreateNew(std.string(file.path), Pixar.SdfLayer.FileFormatArguments())
    guard Pixar.HdAkariIsLayer(made) else { return false }

    let layer = made.pointee
    let handle = Pixar.SdfLayer.Find(std.string(file.path), Pixar.SdfLayer.FileFormatArguments())
    guard Pixar.SdfCopySpec(department,
                            prim.path,
                            handle,
                            Sdf.Path("/" + name)) else { return false }

    layer.SetDefaultPrim(Tf.Token(name))
    guard layer.Save(false) else { return false }

    let node = Kraken.Authoring.inDepartment(stage, for: prim.path)
    { () -> UsdPrim in
      for child in prim.children
      {
        _ = stage.RemovePrim(child.path)
      }
      let made = stage.DefinePrim(prim.path, Tf.Token(Name.graph))
      for outlet in graph.outlets
      {
        var owner = made
        _ = owner.RemoveProperty(Tf.Token(Name.output + outlet.socket.name))
      }
      var references = made.GetReferences()
      _ = references.AddReference(std.string(file.path),
                                  Pixar.SdfLayerOffset(offset: 0, scale: 1),
                                  Pixar.UsdListPositionBackOfPrependList)
      return made
    }
    return node.isValid
  }

  private static func moved(_ path: String,
                            into group: String) -> String
  {
    group + "/" + (path.split(separator: "/").last ?? "")
  }

  /// Makes the empty node that others go into, in the middle of where they were.
  private static func shell(_ stage: UsdStage,
                            _ graph: String,
                            _ title: String,
                            around nodes: [Node]) -> String?
  {
    var made: String?
    Kraken.Authoring.edit(stage, graph)
    { prim, stage in
      let path = Kraken.SceneEdit.uniqueChild(stage, prim.path, title)
      let node = stage.DefinePrim(path, Tf.Token(Name.graph))
      guard node.isValid else { return false }

      _ = node.SetDisplayName(std.string(title))
      let places = nodes.map(\.place)
      move(node, to: places.reduce(.zero, +) / Double(nodes.count))
      let across = places.map(\.x)
      placeEnds(node,
                around: (across.min() ?? 0) ... (across.max() ?? 0),
                y: places.map(\.y).min() ?? 0)
      made = path.string
      return true
    }
    return made
  }

  /// Moves a node to another path with everything on it. A node that another file brings in has to stay where it is.
  private static func carry(_ stage: UsdStage,
                            _ path: String,
                            to target: String) -> Bool
  {
    let department = Kraken.Authoring.department(stage)
    let from = Sdf.Path(path)
    guard department.pointee.HasSpec(from) else { return false }

    Pixar.HdAkariJournalWatch(department)
    guard Pixar.SdfCopySpec(department,
                            from,
                            department,
                            Sdf.Path(target)) else { return false }

    return Kraken.Authoring.inDepartment(stage, for: from) { stage.RemovePrim(from) }
  }
}
