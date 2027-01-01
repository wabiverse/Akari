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
import HydraKit
import protocol SwiftCrossUI.ObservableObject
import class SwiftCrossUI.Published

extension Kraken.Nodes
{
  /// The graph being edited: which one it is, how deep inside it the editor is, what is picked, and every edit as one
  /// step of undo.
  @MainActor
  final class Session: ObservableObject
  {
    weak var layout: Kraken.Layout?
    {
      didSet { watch() }
    }

    /// The whole graph, whatever part of it shows.
    @Published private(set) var graph: Graph?
    /// The graph on the frame that plays, left unpublished so that the panels aren't laid out again every frame. The
    /// canvas and the sliders look here for themselves.
    private var live: Graph?
    /// The nodes that were gone into, outermost first.
    @Published private(set) var entered: [String] = []
    @Published var picked: Set<String> = []
    @Published private(set) var report: Reports.Report?
    /// Every graph on the active prim.
    @Published private(set) var choices: [String] = []
    /// Counts each change, for the canvas to redraw on.
    private(set) var version = 0

    private var isWatching = false
    /// The newest value of a drag that the scene hasn't been told yet.
    private var dragged: (end: End, kind: Kind, value: Literal)?
    private var isDragging = false
    private var isSliding = false

    /// The graph that shows, which is the innermost one gone into.
    var shown: Graph?
    {
      (live ?? graph).flatMap { graph in entered.last.map { graph.graph(at: $0) } ?? graph }
    }

    /// The node the properties are about.
    var active: Node?
    {
      guard picked.count == 1, let path = picked.first else { return nil }

      return shown?.node(path)
    }

    /// The prim the graph is on.
    var owner: String?
    {
      graph.map { Self.parent(of: $0.path) }
    }

    nonisolated static func parent(of path: String) -> String
    {
      path.split(separator: "/").dropLast().map { "/" + $0 }.joined()
    }

    // MARK: choosing a graph

    /// Shows the graphs of a prim, keeping to the open one when it is among them.
    func follow(_ prim: String?)
    {
      guard let prim, let layout
      else
      {
        close()
        choices = []
        return
      }

      layout.onStage
      { [weak self] stage in
        let found = graphs(stage, on: prim)

        DispatchQueue.main.async
        { [weak self] in
          guard let self else { return }

          choices = found
          if let graph, found.contains(graph.path) { reload() }
          else if let first = found.first { open(first) }
          else { close() }
        }
      }
    }

    func open(_ path: String)
    {
      if graph?.path != path
      {
        entered = []
        picked = []
      }
      read(path)
    }

    func close()
    {
      graph = nil
      entered = []
      picked = []
      report = nil
      version += 1
    }

    /// Reads the open graph again, after something else changed the scene.
    func reload()
    {
      if let graph { read(graph.path) }
    }

    /// Reads the open graph again after something else changed it, such as the properties, a script or an undo. Returns
    /// false during a drag, which is left alone until it is done.
    func followEdits() -> Bool
    {
      guard !isDragging, !isSliding else { return false }
      guard let path = graph?.path else { return true }

      let time = frame
      layout?.onStage
      { [weak self] stage in
        let latest = Kraken.Nodes.read(stage, path, at: time)

        DispatchQueue.main.async
        { [weak self] in
          guard let self, graph?.path == path, graph != latest else { return }

          show(latest, path)
        }
      }
      return true
    }

    private var frame: Double
    {
      layout?.hydra.currentTimeCode ?? 0
    }

    /// Shows what an animated graph holds on the frame the playhead went to.
    func followFrame()
    {
      guard let graph, graph.isKeyed, !isDragging, !isSliding else { return }

      let time = frame
      let path = graph.path
      layout?.onStage
      { [weak self] stage in
        guard let latest = Kraken.Nodes.read(stage, path, at: time) else { return }

        DispatchQueue.main.async
        { [weak self] in
          guard let self, self.graph?.path == path else { return }

          // only a box, a menu or a word that changed lays the panels out again
          if self.graph?.choices != latest.choices { self.graph = latest }
          live = latest
          version += 1
        }
      }
    }

    /// A value on the frame that shows.
    func plug(at end: End) -> Plug?
    {
      (live ?? graph)?.plug(within: end)
    }

    /// Keys a value on the frame that shows, or takes its key off.
    func toggleKey(_ end: End)
    {
      layout?.keyframes.toggle(end.target, keyed: plug(at: end)?.key == .keyed)
    }

    /// Writes a value that is animated, or that auto keying animates. Returns false for any other, which is just set.
    private func writeKeyed(_ end: End,
                            _ kind: Kind,
                            _ value: Literal) -> Bool
    {
      guard let keyframes = layout?.keyframes else { return false }

      return keyframes.write(end.target, animated: plug(at: end)?.isAnimated == true)
      {
        Kraken.Nodes.assign($0,
                            end,
                            kind,
                            value)
      }
    }

    private func read(_ path: String)
    {
      let time = frame
      layout?.onStage
      { [weak self] stage in
        let graph = Kraken.Nodes.read(stage, path, at: time)
        // Game logic says what it is missing right away, rather than once the game has been played.
        if let graph, graph.purpose == .game
        {
          Reports.shared.keep(faults: Logic([(graph, path)]).faults, of: path)
        }
        DispatchQueue.main.async { [weak self] in self?.show(graph, path) }
      }
    }

    private func show(_ graph: Graph?,
                      _ path: String)
    {
      guard let graph
      else
      {
        close()
        return
      }

      self.graph = graph
      live = nil
      while let last = entered.last, graph.graph(at: last) == nil
      {
        entered.removeLast()
      }
      let there = Set(shown?.nodes.map(\.path) ?? [])
      picked.formIntersection(there)
      report = Reports.shared[path]
      version += 1
    }

    /// Runs graphs again when their Swift nodes finish compiling, whether or not an editor shows them.
    private func watch()
    {
      guard !isWatching else { return }

      isWatching = true
      Script.Compiler.shared.whenDone
      { [weak self] in
        DispatchQueue.main.async { [weak self] in self?.refresh() }
      }
    }

    /// Works every graph out again and shows how that went.
    func refresh()
    {
      guard let layout else { return }

      let time = layout.hydra.currentTimeCode
      layout.onStage { stage in Kraken.Modifiers.resyncGraphs(stage, time) }
      reload()
    }

    // MARK: going in and out

    func enter(_ node: String)
    {
      guard shown?.node(node)?.inside != nil else { return }

      entered.append(node)
      picked = []
      version += 1
    }

    func leave()
    {
      guard let last = entered.popLast() else { return }

      picked = [last]
      version += 1
    }

    /// Goes back out to a level of the trail, where 0 is the whole graph.
    func leave(to level: Int)
    {
      while entered.count > level
      {
        leave()
      }
    }

    /// The names from the whole graph to the part that shows.
    var trail: [String]
    {
      guard let graph else { return [] }

      var names = [String(graph.path.split(separator: "/").last ?? "")]
      var at = graph
      for path in entered
      {
        guard let node = at.node(path), let inside = node.inside else { break }

        names.append(node.title)
        at = inside
      }
      return names
    }

    // MARK: editing

    /// Runs an edit as one step of undo, works the meshes out again that the graph shapes, and reads the graph back.
    /// One that `continues` belongs to the step before it, such as putting down the node that was just added.
    func edit<Made: Sendable>(_ name: String,
                              changesPrims: Bool = false,
                              continues: Bool = false,
                              _ work: @escaping @Sendable (UsdStage, String) -> Made,
                              then done: @escaping @MainActor (Session, Made) -> Void = { _, _ in })
    {
      guard let layout, let graph, let inside = shown?.path else { return }

      if !continues { layout.checkpoint(name) }
      let root = graph.path
      let isGeometry = graph.purpose == .geometry
      let time = layout.hydra.currentTimeCode
      layout.onStage
      { [weak self] stage in
        let made = work(stage, inside)
        if isGeometry { Kraken.Modifiers.sync(stage, usersOf: root, time) }
        let fresh = Kraken.Nodes.read(stage, root, at: time)

        DispatchQueue.main.async
        { [weak self] in
          guard let self else { return }

          show(fresh, root)
          done(self, made)
          if changesPrims { self.layout?.primsChanged() }
        }
      }
    }

    /// Takes back the edit that was just made, for something that was cancelled before it was put down.
    func cancelEdit()
    {
      guard let layout, let graph else { return }

      layout.cancelAction()
      let root = graph.path
      let time = layout.hydra.currentTimeCode
      layout.onStage
      { [weak self] stage in
        Kraken.Modifiers.resyncGraphs(stage, time)
        let fresh = Kraken.Nodes.read(stage, root, at: time)

        DispatchQueue.main.async
        { [weak self] in
          self?.show(fresh, root)
          self?.layout?.primsChanged()
        }
      }
    }

    /// Puts a graph on the active prim. A mesh graph comes with the modifier that runs it.
    func make(_ purpose: Purpose)
    {
      make(purpose.title)
      { stage, prim, time in
        Self.make(stage,
                  purpose,
                  on: prim,
                  time)
      }
    }

    /// Puts a particle system on the active mesh.
    func makeParticles()
    {
      make("Particles")
      { stage, prim, time in
        Kraken.Nodes.makeParticles(stage,
                                   on: prim,
                                   time)
      }
    }

    private func make(_ title: String,
                      _ build: @escaping @Sendable (UsdStage, String, Double) -> String?)
    {
      guard let layout, let prim = layout.active else { return }

      layout.checkpoint("Add \(title)")
      let time = layout.hydra.currentTimeCode
      layout.onStage
      { [weak self] stage in
        let made = build(stage, prim, time)

        DispatchQueue.main.async
        { [weak self] in
          guard let self, let layout = self.layout else { return }
          guard let made
          else
          {
            layout.status = "\(title) can't go on this"
            return
          }

          if !choices.contains(made) { choices.append(made) }
          open(made)
          layout.primsChanged()
          layout.inspector.reload()
        }
      }
    }

    /// Puts a new graph on a prim. Mesh nodes come as a modifier.
    nonisolated static func make(_ stage: UsdStage,
                                 _ purpose: Purpose,
                                 on prim: String,
                                 _ time: Double) -> String?
    {
      guard purpose == .geometry else { return create(stage, on: prim, purpose) }
      guard Kraken.SceneEdit.prim(stage, prim)?.typeName.string == "Mesh",
            let entry = Kraken.Modifiers.add(stage, prim, .nodes) else { return nil }

      Kraken.Modifiers.sync(stage, prim, time)
      return Kraken.Modifiers.graph(stage, prim, entry)
    }

    /// Adds a node, wired to `end` or `source` when it came out of a wire that was let go over nothing.
    func add(_ design: Design,
             at place: SIMD2<Double>,
             from loose: Loose? = nil,
             then done: @escaping @MainActor (Session, String) -> Void = { _, _ in })
    {
      edit("Add \(design.title)", changesPrims: true)
      { stage, inside in
        let made = Kraken.Nodes.add(stage,
                                    to: inside,
                                    design,
                                    at: place)
        if let made, let loose
        {
          join(stage,
               inside,
               loose,
               to: made)
        }
        if let made, !(loose?.isSource ?? false) { Kraken.Nodes.feedPlace(stage, in: inside, made) }
        return made
      }
      then:
      { session, made in
        guard let made else { return }

        session.picked = [made]
        session.version += 1
        done(session, made)
      }
    }

    /// Brings a node in from the file it was shared to.
    func bring(_ file: URL,
               at place: SIMD2<Double>)
    {
      edit("Add \(file.deletingPathExtension().lastPathComponent)", changesPrims: true)
      { stage, inside in
        Kraken.Nodes.bring(stage,
                           into: inside,
                           file.path,
                           at: place)
      }
      then: { session, made in session.picked = made.map { [$0] } ?? [] }
    }

    func remove(healing: Bool = false)
    {
      let paths = picked.sorted()
      guard !paths.isEmpty else { return }

      edit(paths.count == 1 ? "Delete Node" : "Delete Nodes", changesPrims: true)
      { stage, inside in
        Kraken.Nodes.remove(stage,
                            from: inside,
                            paths,
                            healing: healing)
      }
    }

    func duplicate(then done: @escaping @MainActor (Session, [String]) -> Void)
    {
      let paths = picked.sorted()
      guard !paths.isEmpty else { return }

      edit("Duplicate", changesPrims: true)
      { stage, inside in
        Kraken.Nodes.duplicate(stage,
                               in: inside,
                               paths,
                               by: .zero)
      }
      then:
      { session, made in
        session.picked = Set(made)
        done(session, made)
      }
    }

    func toggleMuted()
    {
      let nodes = shown?.nodes.filter { picked.contains($0.path) } ?? []
      guard !nodes.isEmpty else { return }

      let isMuted = !nodes.allSatisfy(\.isMuted)
      let paths = nodes.map(\.path)
      edit(isMuted ? "Mute" : "Unmute")
      { stage, _ in
        for path in paths
        {
          setMuted(stage, path, isMuted)
        }
      }
    }

    func group()
    {
      let paths = picked.sorted()
      guard !paths.isEmpty else { return }

      edit("Group", changesPrims: true)
      { stage, inside in Kraken.Nodes.group(stage, in: inside, paths) }
      then: { session, made in session.picked = made.map { [$0] } ?? [] }
    }

    func ungroup()
    {
      let paths = shown?.nodes.filter { picked.contains($0.path) && $0.inside != nil && $0.origin == nil }.map(\.path) ?? []
      guard !paths.isEmpty else { return }

      edit("Ungroup", changesPrims: true)
      { stage, inside in paths.flatMap { Kraken.Nodes.ungroup(stage, in: inside, $0) } }
      then: { session, made in session.picked = Set(made) }
    }

    /// Saves a node with everything inside it to a file, and uses it from there.
    func share(_ node: String,
               to file: URL)
    {
      edit("Share Node", changesPrims: true)
      { stage, _ in Kraken.Nodes.share(stage, node, to: file) }
      then:
      { session, isDone in
        session.layout?.status = isDone ? "Saved \(file.lastPathComponent)" : "Couldn't save \(file.lastPathComponent)"
      }
    }

    func rename(_ node: String,
                _ title: String)
    {
      let title = title.trimmingCharacters(in: .whitespaces)
      guard !title.isEmpty, shown?.node(node)?.title != title else { return }

      edit("Rename Node") { stage, _ in Kraken.Nodes.rename(stage, node, title) }
    }

    func move(_ places: [String: SIMD2<Double>],
              continues: Bool = false)
    {
      edit("Move Nodes", continues: continues) { stage, _ in Kraken.Nodes.move(stage, places) }
    }

    // MARK: wires

    /// Lays the graph out from left to right.
    func tidy()
    {
      guard let shown else { return }

      let places = tidied(shown)
      edit("Tidy Up Nodes") { stage, _ in Kraken.Nodes.move(stage, places) }
    }

    /// Why a wire can't be made, or nil when it can.
    func refusal(_ source: Source,
                 to end: End) -> String?
    {
      shown.map { $0.refusal(source, to: end) } ?? "No graph is open"
    }

    /// Wires a source to an end, and takes `old` out when the wire was pulled off another end.
    func connect(_ source: Source,
                 to end: End,
                 movedFrom old: End? = nil)
    {
      if let why = refusal(source, to: end)
      {
        layout?.status = why
        if let old { disconnect(old, from: source) }
        return
      }

      edit("Connect")
      { stage, inside in
        if let old, old != end
        {
          Kraken.Nodes.disconnect(stage,
                                  in: inside,
                                  old,
                                  from: source)
        }
        Kraken.Nodes.connect(stage,
                             in: inside,
                             source,
                             to: end)
      }
    }

    func disconnect(_ end: End,
                    from source: Source? = nil)
    {
      edit("Disconnect") { stage, inside in Kraken.Nodes.disconnect(stage, in: inside, end, from: source) }
    }

    /// Cuts every wire given, as one step.
    func cut(_ wires: [Wire])
    {
      guard !wires.isEmpty else { return }

      edit("Cut Wires")
      { stage, inside in
        for wire in wires
        {
          Kraken.Nodes.disconnect(stage,
                                  in: inside,
                                  wire.end,
                                  from: wire.source)
        }
      }
    }

    /// Puts a node into the middle of a wire.
    func insert(_ node: String,
                into wire: Wire)
    {
      guard let shown,
            let kind = shown.kind(of: wire.source),
            let to = shown.plug(at: wire.end)?.socket.kind,
            let node = shown.node(node),
            let input = node.inputs.first(where: { kind.fits($0.socket.kind) && $0.socket.isPluggable }),
            let output = node.outputs.first(where: { $0.kind.fits(to) }) else { return }

      let through = End(path: node.path, socket: input.socket.name)
      let out = Source.node(node.path, output.name)
      edit("Insert Node")
      { stage, inside in
        Kraken.Nodes.disconnect(stage,
                                in: inside,
                                wire.end,
                                from: wire.source)
        Kraken.Nodes.connect(stage,
                             in: inside,
                             wire.source,
                             to: through)
        Kraken.Nodes.connect(stage,
                             in: inside,
                             out,
                             to: wire.end)
      }
    }

    // MARK: values and properties

    func set(_ end: End,
             _ kind: Kind,
             _ value: Literal)
    {
      guard let title = shown?.plug(at: end)?.socket.title ?? graph?.plug(at: end)?.socket.title else { return }

      if animates(end)
      {
        layout?.checkpoint("Set \(title)")
        _ = writeKeyed(end, kind, value)
        return
      }

      edit("Set \(title)") { stage, _ in Kraken.Nodes.set(stage, end, kind, value) }
    }

    /// Whether a change to a value belongs to its keys.
    private func animates(_ end: End) -> Bool
    {
      layout?.keyframes.autoKey == true || plug(at: end)?.isAnimated == true
    }

    /// Sets a value from a slider, as one step of undo until the slider is let go.
    func slide(_ end: End,
               _ kind: Kind,
               _ value: Literal)
    {
      drag(end,
           kind,
           value,
           starts: !isSliding)
      isSliding = kind == .number || kind == .whole
    }

    func endSlide()
    {
      isSliding = false
    }

    /// Sets a value while it is dragged. The whole drag is one step of undo, and when the mesh takes longer than a
    /// frame only the newest value is worked out.
    func drag(_ end: End,
              _ kind: Kind,
              _ value: Literal,
              starts: Bool)
    {
      if starts { layout?.checkpoint("Set \(shown?.plug(at: end)?.socket.title ?? "Value")") }
      if animates(end)
      {
        _ = writeKeyed(end, kind, value)
        return
      }

      dragged = (end, kind, value)
      if !isDragging { sendDragged() }
    }

    private func sendDragged()
    {
      guard let (end, kind, value) = dragged
      else
      {
        isDragging = false
        return
      }

      dragged = nil
      isDragging = true
      edit("Set Value", continues: true) { stage, _ in Kraken.Nodes.set(stage, end, kind, value) }
        then: { session, _ in session.sendDragged() }
    }

    func setCode(_ node: String,
                 _ code: String)
    {
      edit("Edit Code") { stage, _ in Kraken.Nodes.setCode(stage, node, code) }
    }

    /// Lets the Swift that came with a file run.
    func allow(_ code: String)
    {
      Script.Permission.give(code)
      refresh()
    }

    /// Makes an input of a node a property of the graph around it.
    func promote(_ end: End)
    {
      edit("Make Property") { stage, inside in Kraken.Nodes.promote(stage, in: inside, end) }
    }

    /// Adds something the graph takes or gives, wired to what asked for it.
    func declare(_ socket: Socket,
                 isInput: Bool,
                 wiredTo loose: Loose? = nil)
    {
      edit(isInput ? "Add Input" : "Add Output")
      { stage, inside in
        guard let name = Kraken.Nodes.declare(stage,
                                              inside,
                                              socket,
                                              isInput: isInput) else { return }

        switch loose
        {
          case let .end(end, _): Kraken.Nodes.connect(stage,
                                                      in: inside,
                                                      .inlet(name),
                                                      to: end)
          case let .source(source, _): Kraken.Nodes.connect(stage,
                                                            in: inside,
                                                            source,
                                                            to: End(path: inside, socket: name))
          case nil: break
        }
      }
    }

    func describe(_ socket: Socket,
                  isInput: Bool)
    {
      edit("Edit Property") { stage, inside in Kraken.Nodes.describe(stage,
                                                                     inside,
                                                                     socket,
                                                                     isInput: isInput) }
    }

    func withdraw(_ name: String,
                  isInput: Bool)
    {
      edit("Remove Property") { stage, inside in Kraken.Nodes.withdraw(stage,
                                                                       inside,
                                                                       name,
                                                                       isInput: isInput) }
    }
  }
}

// MARK: wires as the editor sees them

extension Kraken.Nodes
{
  struct Wire: Hashable
  {
    var source: Source
    var end: End
  }

  /// One end of a wire that isn't plugged in at the other.
  enum Loose: Hashable
  {
    case source(Source, Kind)
    case end(End, Kind)

    var isSource: Bool
    {
      if case .source = self { true } else { false }
    }

    /// Whether a node of this kind has a socket the wire can go to.
    func fits(_ design: Design) -> Bool
    {
      switch self
      {
        case let .source(_, kind): design.inputs.contains { $0.isPluggable && kind.fits($0.kind) }
        case let .end(_, kind): design.outputs.contains { $0.kind.fits(kind) }
      }
    }
  }

  /// Plugs a loose wire into the first socket of a node that takes it.
  static func join(_ stage: UsdStage,
                   _ graph: String,
                   _ loose: Loose,
                   to path: String)
  {
    guard let node = read(stage, graph)?.node(path) else { return }

    switch loose
    {
      case let .source(source, kind):
        guard let input = node.inputs.first(where: { $0.socket.isPluggable && kind.fits($0.socket.kind) }) else { return }

        connect(stage,
                in: graph,
                source,
                to: End(path: path, socket: input.socket.name))
      case let .end(end, kind):
        guard let output = node.outputs.first(where: { $0.kind.fits(kind) }) else { return }

        connect(stage,
                in: graph,
                .node(path, output.name),
                to: end)
    }
  }

  /// The graphs that sit on a prim, and the ones its modifiers bring from elsewhere.
  static func graphs(_ stage: UsdStage,
                     on path: String) -> [String]
  {
    guard let prim = Kraken.SceneEdit.prim(stage, path) else { return [] }

    let own = prim.children.filter { $0.typeName.string == Name.graph && $0.attribute(named: Name.purpose) != nil }
    let run = Kraken.Modifiers.read(stage, path).filter { $0.kind == .nodes }
      .compactMap { Kraken.Modifiers.graph(stage, path, $0.name) }
    let worn = Kraken.SceneEdit.boundMaterial(prim)?.GetPrim().path.string
    let material = prim.isA(.material) ? path : worn
    return Set(own.map(\.path.string) + run).sorted() + (material.map { [$0] } ?? [])
  }
}

extension Kraken.Nodes.Graph
{
  /// What a source gives.
  func kind(of source: Kraken.Nodes.Source) -> Kraken.Nodes.Kind?
  {
    switch source
    {
      case let .node(path, output): node(path)?.outputs.first { $0.name == output }?.kind
      case let .inlet(name): inlets.first { $0.socket.name == name }?.socket.kind
    }
  }

  /// Why a wire can't go there, or nil when it can.
  func refusal(_ source: Kraken.Nodes.Source,
               to end: Kraken.Nodes.End) -> String?
  {
    guard let from = kind(of: source) else { return "There is nothing to wire from" }
    guard let to = plug(at: end)?.socket else { return "There is nothing to wire to" }

    if !to.isPluggable { return "\(to.title) is picked from a list" }
    if !from.fits(to.kind) { return "A \(from.rawValue) doesn't fit \(to.title)" }
    return from != .flow
      && Kraken.Nodes.loops(self, source, to: end) ? "That would go around in a circle" : nil
  }

  /// The plug at an end, which is on a node or is one of the graph's own.
  func plug(at end: Kraken.Nodes.End) -> Kraken.Nodes.Plug?
  {
    if end.path == path
    {
      return outlets.first { $0.socket.name == end.socket } ?? inlets.first { $0.socket.name == end.socket }
    }
    return node(end.path)?.inputs.first { $0.socket.name == end.socket }
  }

  var wires: [Kraken.Nodes.Wire]
  {
    Kraken.Nodes.wired(self).flatMap
    { end, plug in plug.sources.map
    {
      Kraken.Nodes.Wire(source: $0,
                        end: end)
    }
    }
  }
}

extension Kraken.Modifiers
{
  /// Works out every mesh that a graph shapes. A graph is usually on the one mesh it shapes, which is found without
  /// looking through the scene.
  nonisolated static func sync(_ stage: UsdStage,
                               usersOf graph: String,
                               _ time: Double)
  {
    func runs(_ path: String) -> Bool
    {
      read(stage, path).contains { $0.kind == .nodes && Self.graph(stage, path, $0.name) == graph }
    }

    let owner = Kraken.Nodes.Session.parent(of: graph)
    let users = runs(owner) ? [owner] : stacked(stage).filter(runs)
    users.forEach { sync(stage, $0, time) }
  }
}
