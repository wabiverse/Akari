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

public extension Prim
{
  /// Puts a new node graph on this mesh and returns it. What the graph gives out takes the mesh's place, and the mesh
  /// itself comes in through the graph's "Geometry".
  func nodes() -> NodeGraph
  {
    NodeGraph(on: path, purpose: "geometry")
  }

  /// Puts a new graph of game logic on this prim and returns it.
  func logic() -> NodeGraph
  {
    NodeGraph(on: path, purpose: "game")
  }

  /// Makes a material out of nodes, puts it on this prim and returns its graph, with a surface already in it.
  func materialNodes() -> NodeGraph
  {
    NodeGraph(on: path, purpose: "material")
  }

  /// The graphs already on this prim.
  var nodeGraphs: [NodeGraph]
  {
    let paths = Connection.shared.call("nodes.list", ["path": path]) as? [String] ?? []
    return paths.map(NodeGraph.init(path:))
  }
}

/// A graph of nodes, or a node made of others, seen from the inside.
///
///     let hills = scene["/World/Ground"].nodes()
///     let noise = hills.add("Noise", ["scale": 0.3])
///     let rise = hills.add("Displace")
///     hills.wire(hills.input("geometry"), to: rise["geometry"])
///     hills.wire(noise["number"], to: rise["height"])
///     hills.wire(rise["geometry"], to: hills.output("geometry"))
public final class NodeGraph
{
  public let path: String

  init(path: String)
  {
    self.path = path
  }

  fileprivate convenience init(on owner: String,
                               purpose: String)
  {
    self.init(path: Connection.shared.call("nodes.make", [
      "path": owner,
      "purpose": purpose,
    ]) as? String ?? "")
  }

  @discardableResult
  private func call(_ op: String,
                    _ arguments: [String: Any]) -> Any?
  {
    Connection.shared.call("nodes." + op, arguments.merging(["graph": path]) { given, _ in given })
  }

  /// The node with this title, such as the surface that a new material starts with.
  public subscript(_ title: String) -> Node?
  {
    let nodes = info["nodes"] as? [[String: Any]] ?? []
    let found = nodes.first { $0["title"] as? String == title }?["path"] as? String
    return found.map { Node(graph: self, path: $0) }
  }

  // MARK: building

  /// Adds a node by the name it has in the add menu, and sets some of its values.
  @discardableResult
  public func add(_ kind: String,
                  _ values: [String: Any] = [:],
                  at place: SIMD2<Double>? = nil) -> Node
  {
    var arguments: [String: Any] = ["kind": kind]
    arguments["at"] = place.map { [$0.x, $0.y] }
    let node = Node(graph: self, path: call("add", arguments) as? String ?? "")
    for (name, value) in values.sorted(by: { $0.key < $1.key })
    {
      node.set(name, value)
    }
    return node
  }

  /// Adds a node that runs Swift for every point.
  @discardableResult
  public func swift(_ code: String) -> Node
  {
    let node = add("Swift")
    call("code", [
      "node": node.path,
      "code": code,
    ])
    return node
  }

  /// Adds a node that was shared as a file. The file stays the one place it is edited.
  @discardableResult
  public func add(file: String) -> Node
  {
    Node(graph: self, path: call("bring", ["file": file]) as? String ?? "")
  }

  /// Something the graph takes, to wire from.
  public func input(_ name: String) -> Pin
  {
    Pin(node: "", name: name)
  }

  /// Something the graph gives out, to wire to.
  public func output(_ name: String) -> Pin
  {
    Pin(node: path, name: name)
  }

  public func wire(_ from: Pin,
                   to end: Pin)
  {
    call("wire", [
      "from": from.node,
      "output": from.name,
      "node": end.node,
      "input": end.name,
    ])
  }

  public func unwire(_ end: Pin)
  {
    call("unwire", [
      "node": end.node,
      "input": end.name,
    ])
  }

  /// Takes nodes out. With `reconnect`, what was wired into them goes on to what they were wired to.
  public func remove(_ nodes: [Node],
                     reconnect: Bool = false)
  {
    call("remove", [
      "nodes": nodes.map(\.path),
      "reconnect": reconnect,
    ])
  }

  /// Lays the nodes out from left to right.
  public func tidy()
  {
    call("tidy", [:])
  }

  // MARK: nodes made of nodes

  /// Puts nodes away inside one node, whose properties are what they took from outside.
  @discardableResult
  public func group(_ nodes: [Node],
                    named name: String) -> Node
  {
    let made = call("group", [
      "nodes": nodes.map(\.path),
      "name": name,
    ])
    return Node(graph: self, path: made as? String ?? "")
  }

  /// Makes a node's value a property that shows wherever the graph is used, and returns its name.
  @discardableResult
  public func promote(_ pin: Pin) -> String
  {
    call("promote", [
      "node": pin.node,
      "input": pin.name,
    ]) as? String ?? ""
  }

  /// Sets one of the graph's own properties.
  public func set(_ property: String,
                  _ value: Any)
  {
    call("set", [
      "input": property,
      "value": value,
    ])
  }

  /// Keys one of the graph's own properties on a frame.
  public func key(_ property: String,
                  _ value: Any,
                  on frame: Double)
  {
    call("set", [
      "input": property,
      "value": value,
      "frame": frame,
    ])
  }

  // MARK: reading

  /// Everything in the graph, with how many points, faces and copies its last run gave and what went wrong in it.
  public var info: [String: Any]
  {
    call("info", [:]) as? [String: Any] ?? [:]
  }

  /// Shows the graph in the node editor.
  public func show()
  {
    call("open", [:])
  }

  /// One end of a wire.
  public struct Pin: Sendable
  {
    let node: String
    let name: String
  }

  public struct Node
  {
    let graph: NodeGraph
    public let path: String

    /// A socket of this node by its name.
    public subscript(_ name: String) -> Pin
    {
      Pin(node: path, name: name)
    }

    public func set(_ name: String,
                    _ value: Any)
    {
      graph.call("set", [
        "node": path,
        "input": name,
        "value": value,
      ])
    }

    /// Keys what a socket holds on a frame.
    public func key(_ name: String,
                    _ value: Any,
                    on frame: Double)
    {
      graph.call("set", [
        "node": path,
        "input": name,
        "value": value,
        "frame": frame,
      ])
    }

    /// What is inside a node made of nodes.
    public var inside: NodeGraph
    {
      NodeGraph(path: path)
    }

    /// Saves a node made of nodes as a file that other scenes can use, and uses that file here too.
    public func share(as file: String)
    {
      graph.call("share", [
        "node": path,
        "file": file,
      ])
    }
  }
}
