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

// keys on what the nodes hold, which any value can have

extension Kraken.Nodes
{
  /// The frame that values are read on, or nil for what they hold without keys.
  @TaskLocal static var readingFrame: Double?

  static var readingTime: Pixar.UsdTimeCode
  {
    readingFrame.map { Pixar.UsdTimeCode($0) } ?? Pixar.UsdTimeCode.Default()
  }

  /// Whether an attribute is animated, and whether it has a key on the frame being read.
  static func keyState(_ attribute: UsdAttribute) -> Kraken.KeyState
  {
    let times = Kraken.SceneEdit.keyTimes(attribute)
    guard !times.isEmpty || Kraken.Spline.has(attribute) else { return .none }

    let frame = readingFrame ?? .nan
    return times.contains { abs($0 - frame) < 1e-6 } ? .keyed : .animated
  }

  /// Keys a value on a frame.
  static func key(_ stage: UsdStage,
                  _ end: End,
                  _ kind: Kind,
                  _ value: Literal,
                  on frame: Double)
  {
    seed(stage, end.target)

    // the key takes what the session holds, which stands over any keys there are
    Kraken.Authoring.inSession(stage) { _ = assign(stage, end, kind, value) }
    Kraken.SceneEdit.insertKey(stage,
                               end.target.path,
                               end.target.name,
                               frame)
  }

  /// Gives a value its first key something to hold, since a node only writes the values that were changed on it.
  static func seed(_ stage: UsdStage,
                   _ target: Kraken.KeyTarget)
  {
    guard
      target.name.hasPrefix(Name.input),
      let prim = Kraken.SceneEdit.prim(stage, target.path),
      prim.attribute(named: Tf.Token(target.name))?.HasAuthoredValue() != true,
      let id = string(prim.attribute(named: Name.id)),
      id.hasPrefix(Name.prefix)
    else { return }

    let name = String(target.name.dropFirst(Name.input.count))
    guard let socket = Library.design(String(id.dropFirst(Name.prefix.count)))?.inputs.first(where: { $0.name == name })
    else { return }

    set(stage,
        End(path: target.path, socket: name),
        socket.kind,
        socket.fallback)
  }
}

extension Kraken.Nodes.End
{
  /// What the keyframes call the value of this socket.
  var target: Kraken.KeyTarget
  {
    Kraken.KeyTarget(path: path, name: Kraken.Nodes.Name.input + socket)
  }
}

extension Kraken.Nodes.Graph
{
  /// Every value in the graph and in the nodes inside it that is animated.
  var keyed: [Kraken.KeyTarget]
  {
    let own = inlets.filter { $0.key != .none }.map
    {
      Kraken.Nodes.End(path: path,
                       socket: $0.socket.name).target
    }
    return nodes.reduce(own)
    { found, node in
      let values = node.inputs.filter { $0.key != .none && $0.source == nil }
        .map { Kraken.Nodes.End(path: node.path, socket: $0.socket.name).target }

      return found + values + (node.inside?.keyed ?? [])
    }
  }

  var isKeyed: Bool
  {
    inlets.contains { $0.key != .none } || nodes.contains
    { node in
      node.inputs.contains { $0.key != .none && $0.source == nil } || node.inside?.isKeyed == true
    }
  }

  /// What shows as a box, a menu or a word, which can't follow a frame by itself.
  var choices: [Kraken.Nodes.Literal]
  {
    let numbers: Set<Kraken.Nodes.Kind> = [.number, .whole, .vector, .pair]
    let plugs = inlets + nodes.flatMap(\.inputs)
    return plugs.filter { !numbers.contains($0.socket.kind) }.map(\.value) + nodes.compactMap(\.inside).flatMap(\.choices)
  }

  /// Finds the plug a socket belongs to, however deep it is.
  func plug(within end: Kraken.Nodes.End) -> Kraken.Nodes.Plug?
  {
    if end.path == path { return inlets.first { $0.socket.name == end.socket } }

    for node in nodes
    {
      if node.path == end.path { return node.inputs.first { $0.socket.name == end.socket } }
      if let found = node.inside?.plug(within: end) { return found }
    }
    return nil
  }
}

// MARK: games

extension Kraken.Nodes
{
  /// What a value is on one frame.
  struct Beat: Equatable
  {
    var frame: Double
    var value: Literal
  }
}

extension Kraken.Nodes.Graph
{
  /// The graph with every animated value written out key by key, for a game to follow.
  func tracked(on stage: UsdStage) -> Self
  {
    var out = self
    out.inlets = out.inlets.map { $0.tracked(on: stage, at: path) }
    out.nodes = out.nodes.map
    { node in
      var node = node
      node.inputs = node.inputs.map { $0.tracked(on: stage, at: node.path) }
      node.inside = node.inside?.tracked(on: stage)
      return node
    }
    return out
  }
}

private extension Kraken.Nodes.Plug
{
  func tracked(on stage: UsdStage,
               at path: String) -> Self
  {
    let name = Tf.Token(Kraken.Nodes.Name.input + socket.name)
    guard isAnimated, let attribute = Kraken.SceneEdit.prim(stage, path)?.attribute(named: name) else { return self }

    // a curve is followed frame by frame, and plain keys only need themselves
    var frames = Kraken.SceneEdit.keyTimes(attribute)
    if Kraken.Spline.has(attribute), let first = frames.first, let last = frames.last
    {
      frames = Array(stride(from: first,
                            through: last,
                            by: 1))
    }

    var out = self
    out.track = frames.compactMap
    { frame in
      Kraken.Nodes.$readingFrame.withValue(frame) { Kraken.Nodes.literal(attribute, socket.kind) }
        .map { Kraken.Nodes.Beat(frame: frame, value: $0) }
    }
    return out
  }
}
