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
import SwiftCrossUI

extension Kraken
{
  /// The node properties: the picked node's values and code, and what the graph around it takes and gives.
  @MainActor
  struct NodeProperties: View
  {
    @State private var session: Nodes.Session
    let layout: Layout
    let width: Double

    init(layout: Layout,
         width: Double)
    {
      self.layout = layout
      self.width = width
      _session = State(wrappedValue: layout.nodes)
    }

    var body: some View
    {
      PropertiesScroll
      {
        VStack(alignment: .leading, spacing: 4)
        {
          if let node = session.active
          {
            NodeDetails(session: session,
                        node: node,
                        width: width)
          }
          if let shown = session.shown
          {
            GraphDetails(session: session, graph: shown)
            GraphRun(session: session)
          }
          else { NewGraph(session: session, isMesh: layout.inspector.isMesh) }
        }
        .padding(6)
      }
    }
  }

  /// The buttons that put a first graph on something.
  @MainActor
  struct NewGraph: View
  {
    let session: Nodes.Session
    let isMesh: Bool

    var body: some View
    {
      PropertiesPanel("New Nodes")
      {
        if isMesh
        {
          Properties.row("") { PanelButton("New Mesh Nodes", accent: true) { session.make(.geometry) } }
          Properties.row("") { PanelButton("New Particles") { session.makeParticles() } }
        }
        Properties.row("") { PanelButton("New Material Nodes") { session.make(.material) } }
        Properties.row("") { PanelButton("New Game Logic") { session.make(.game) } }
        Properties.note("mesh nodes shape a mesh, material nodes color it, game logic runs when the game plays")
      }
    }
  }
}

extension Kraken
{
  @MainActor
  private struct NodeDetails: View
  {
    let session: Nodes.Session
    let node: Nodes.Node
    let width: Double

    private var design: Nodes.Design?
    {
      node.design.flatMap(Nodes.Library.design)
    }

    /// Where the node is from, in words.
    private var kind: String
    {
      if let origin = node.origin { return "Shared, " + (origin.split(separator: "/").last ?? "") }

      return design?.title ?? (node.inside == nil ? "Unknown" : "Made of nodes")
    }

    var body: some View
    {
      PropertiesPanel("Node")
      {
        #if os(macOS)
          Properties.row("Name")
          {
            NativeTextField(text: Binding(get: { node.title }, set: { _ in }),
                            width: Double(Properties.controlWidth),
                            onCommit: { session.rename(node.path, $0) })
          }
        #endif
        Properties.row("Type") { Readout(kind) }
        Properties.check("Muted",
                         Binding(get: { node.isMuted }, set: { _ in session.toggleMuted() }),
                         fallback: false)
        if let summary = design?.summary { Properties.note(summary) }
        if node.inside != nil
        {
          Properties.row("") { PanelButton("Go Inside") { session.enter(node.path) } }
        }
      }

      if !node.inputs.isEmpty
      {
        PropertiesPanel("Inputs")
        {
          ForEach(Array(node.inputs.indices), id: \.self) { input(node.inputs[$0]) }
        }
      }

      if let code = node.code
      {
        NodeCode(session: session,
                 path: node.path,
                 code: code,
                 width: width)
      }
    }

    @ViewBuilder
    private func input(_ plug: Nodes.Plug) -> some View
    {
      let end = Nodes.End(path: node.path, socket: plug.socket.name)
      if let source = plug.source
      {
        Properties.row(plug.socket.title)
        {
          HStack(spacing: 4)
          {
            Label("from " + name(of: source))
              .font(Properties.font)
              .foregroundColor(Properties.label)
            Spacer()
            IconButton("xmark") { session.disconnect(end) }
              .tip("Take the Wire Off")
          }
        }
      }
      else
      {
        NodeValueRow(plug: plug,
                     change: { session.slide(end, plug.socket.kind, $0) },
                     ended: { session.endSlide() },
                     promote: canPromote(plug) ? { session.promote(end) } : nil,
                     key: (end.target, { session.toggleKey(end) }),
                     live: { session.plug(at: end) },
                     scene: session.layout?.sceneURL)
      }
    }

    private func canPromote(_ plug: Nodes.Plug) -> Bool
    {
      Nodes.Board.Metrics.hasField(plug.socket) && plug.socket.isPluggable
    }

    private func name(of source: Nodes.Source) -> String
    {
      switch source
      {
        case let .node(path, _): session.shown?.node(path)?.title ?? "a node"
        case let .inlet(name): session.shown?.inlets.first { $0.socket.name == name }?.socket.title ?? name
      }
    }
  }

  /// The Swift a node runs, with what is wrong with it.
  @MainActor
  private struct NodeCode: View
  {
    let session: Nodes.Session
    let path: String
    let code: String
    let width: Double

    var body: some View
    {
      PropertiesPanel("Swift")
      {
        #if os(macOS)
          CodeBox(code: code, width: max(width - 28, 120)) { session.setCode(path, $0) }
        #endif
        if !Nodes.Script.Permission.isGiven(code)
        {
          Properties.note("this code came with the scene, so look it over first")
          Properties.row("") { PanelButton("Allow", accent: true) { session.allow(code) } }
        }
        else if let fault = session.report?.faults[path]
        {
          Properties.note(fault)
        }
        else
        {
          Properties.note("command return runs it, once for every point")
        }
      }
    }
  }

  /// What a graph takes and gives, which are the properties it shows wherever it is used.
  @MainActor
  private struct GraphDetails: View
  {
    let session: Nodes.Session
    let graph: Nodes.Graph
    @State private var kind: String? = "Number"

    private static let kinds: [(title: String, kind: Nodes.Kind)] = [
      ("Number", .number),
      ("Whole Number", .whole),
      ("Vector", .vector),
      ("Color", .color),
      ("Switch", .flag),
      ("Text", .text),
      ("Geometry", .geometry),
      ("UV", .pair),
      ("Entity", .entity),
      ("Flow", .flow),
    ]

    init(session: Nodes.Session,
         graph: Nodes.Graph)
    {
      self.session = session
      self.graph = graph
    }

    var body: some View
    {
      PropertiesPanel("Properties")
      {
        ForEach(Array(graph.inlets.indices), id: \.self)
        { i in
          let plug = graph.inlets[i]
          if Nodes.Board.Metrics.hasField(plug.socket)
          {
            let end = Nodes.End(path: graph.path, socket: plug.socket.name)
            NodeValueRow(plug: plug,
                         change: { session.slide(end, plug.socket.kind, $0) },
                         ended: { session.endSlide() },
                         key: (end.target, { session.toggleKey(end) }),
                         live: { session.plug(at: end) },
                         scene: session.layout?.sceneURL)
          }
          InletDetails(session: session, plug: plug)
        }

        Properties.row("Kind")
        {
          Dropdown(options: Self.kinds.map(\.title), selection: $kind)
        }
        Properties.row("") { PanelButton("Add Input") { declare(isInput: true) } }
        Properties.row("") { PanelButton("Add Output") { declare(isInput: false) } }
        Properties.note("these show wherever the graph is used")
      }
    }

    private func declare(isInput: Bool)
    {
      guard let (title, kind) = Self.kinds.first(where: { $0.title == kind }) else { return }

      let name = title.lowercased().replacingOccurrences(of: " ", with: "")
      session.declare(Nodes.Socket(name: name,
                                   title: title,
                                   kind: kind,
                                   fallback: kind.empty),
                      isInput: isInput)
    }
  }

  /// How one property is named and how far it goes.
  @MainActor
  private struct InletDetails: View
  {
    let session: Nodes.Session
    let plug: Nodes.Plug

    private var isNumber: Bool
    {
      plug.socket.kind == .number || plug.socket.kind == .whole
    }

    var body: some View
    {
      #if os(macOS)
        Properties.row("Called")
        {
          HStack(spacing: 4)
          {
            NativeTextField(text: Binding(get: { plug.socket.title }, set: { _ in }),
                            width: Double(Properties.controlWidth) - 24,
                            onCommit: { title in describe { $0.title = title } })
            IconButton("trash") { session.withdraw(plug.socket.name, isInput: true) }
              .tip("Remove \(plug.socket.title)")
          }
        }
        if isNumber
        {
          Properties.row("From, To")
          {
            HStack(spacing: 2)
            {
              bound(plug.socket.range?.lowerBound ?? 0) { value in describe { $0.range = value ... max($0.range?.upperBound ?? 1, value) } }
              bound(plug.socket.range?.upperBound ?? 0) { value in describe { $0.range = min($0.range?.lowerBound ?? 0, value) ... value } }
            }
          }
        }
      #endif
    }

    private func bound(_ value: Double,
                       _ change: @escaping (Double) -> Void) -> some View
    {
      NumberField(value: Binding(get: { value }, set: change),
                  step: 0.1,
                  width: Properties.controlWidth / 2 - 1)
      { Nodes.text($0) }
    }

    private func describe(_ change: (inout Nodes.Socket) -> Void)
    {
      var socket = plug.socket
      change(&socket)
      if socket != plug.socket { session.describe(socket, isInput: true) }
    }
  }

  /// How the last run went.
  @MainActor
  private struct GraphRun: View
  {
    @State private var session: Nodes.Session

    init(session: Nodes.Session)
    {
      _session = State(wrappedValue: session)
    }

    var body: some View
    {
      if let report = session.report, session.graph?.purpose == .geometry
      {
        PropertiesPanel("Last Run", expanded: false)
        {
          Properties.row("Nodes Run") { Readout("\(report.ran) of \(report.total)") }
          Properties.row("Points") { Readout("\(report.points)") }
          Properties.row("Faces") { Readout("\(report.faces)") }
          Properties.row("Copies") { Readout("\(report.copies)") }
        }
      }
    }
  }
}
