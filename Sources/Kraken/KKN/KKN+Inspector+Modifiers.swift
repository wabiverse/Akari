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
import SwiftCrossUI

extension Kraken.Inspector
{
  /// Whether the active prim is a mesh, which is the only thing a stack sits on.
  var isMesh: Bool
  {
    typeName.string == "Mesh"
  }

  /// The modifier the panel offers to apply, which is the bottom one still waiting on the stack.
  var appliable: String?
  {
    modifiers.first { !appliedModifiers.contains($0.name) && !$0.kind.isRefinement }?.name
  }

  /// Runs a named edit of the modifier stack on the frame queue, then evaluates the stack and reads the prim back.
  private func edit(_ name: String,
                    _ work: @escaping @Sendable (UsdStage, String) -> Void)
  {
    guard let path else { return }

    layout?.checkpoint(name)
    let engine = hydra
    let time = engine.currentTimeCode
    engine.performOnFrameQueue
    { [weak self] in
      work(engine.stage, path)
      Kraken.Modifiers.sync(engine.stage, path, time)

      DispatchQueue.main.async { self?.load(path) }
    }
  }

  func addModifier(_ kind: Kraken.Modifiers.Kind)
  {
    edit("Add Modifier") { stage, path in _ = Kraken.Modifiers.add(stage, path, kind) }
  }

  func removeModifier(_ name: String)
  {
    edit("Remove \(name)") { stage, path in Kraken.Modifiers.remove(stage, path, name) }
  }

  func moveModifier(_ name: String,
                    up: Bool)
  {
    edit("Move \(name) \(up ? "Up" : "Down")") { stage, path in Kraken.Modifiers.move(stage,
                                                                                      path,
                                                                                      name,
                                                                                      up: up) }
  }

  /// Bakes the bottom modifier into the mesh. The change only reaches the shot when the scene is saved.
  func applyModifier(_ name: String)
  {
    edit("Apply \(name)") { stage, path in Kraken.Modifiers.apply(stage, path, name) }
    layout?.status = "\(name) applies when the scene is saved"
  }

  /// Sets something a modifier's node graph takes.
  func setInlet(_ plug: Kraken.Nodes.Plug,
                of graph: String,
                _ value: Kraken.Nodes.Literal)
  {
    let end = Kraken.Nodes.End(path: graph, socket: plug.socket.name)
    let kind = plug.socket.kind
    let name = "Set \(plug.socket.title)"
    if writeKeyed(name,
                  end.target,
                  state: plug.key,
                  { Kraken.Nodes.assign($0, end, kind, value) })
    {
      return
    }

    edit(name) { stage, _ in Kraken.Nodes.set(stage, end, kind, value) }
    layout?.nodes.reload()
  }

  /// The stack on the frame that shows.
  private var shownModifiers: [Kraken.Modifiers.Entry]
  {
    liveStack?.modifiers ?? modifiers
  }

  /// A value that a modifier's node graph takes, on the frame that shows.
  func inlet(_ name: String,
             of modifier: String) -> Kraken.Nodes.Plug?
  {
    (liveStack?.graphs ?? modifierGraphs)[modifier]?.inlets.first { $0.socket.name == name }
  }

  func target(_ name: String,
              _ key: String) -> Kraken.KeyTarget
  {
    Kraken.KeyTarget(path: path ?? "", name: Kraken.Modifiers.attribute(name, key).string)
  }

  func target(_ name: String,
              _ parameter: Kraken.Modifiers.Parameter) -> Kraken.KeyTarget
  {
    Kraken.KeyTarget(path: path ?? "", name: Kraken.Modifiers.attribute(name, parameter).string)
  }

  /// Writes a value that is animated, or that auto keying animates. Returns false for any other, which is just set.
  private func writeKeyed(_ name: String,
                          _ target: Kraken.KeyTarget,
                          state: Kraken.KeyState,
                          _ assign: @escaping @Sendable (UsdStage) -> Bool) -> Bool
  {
    guard let keyframes, state != .none || keyframes.autoKey else { return false }

    layout?.checkpoint(name)
    return keyframes.write(target,
                           animated: state != .none,
                           assign)
  }

  /// Reads the stack on a frame, or nothing when none of it is animated.
  nonisolated static func keyedStack(_ stage: UsdStage,
                                     _ path: String,
                                     _ time: Double) -> (modifiers: [Kraken.Modifiers.Entry], graphs: [String: Kraken.Nodes.Graph])?
  {
    let entries = Kraken.Modifiers.read(stage, path, at: time)
    let graphs = Kraken.Modifiers.graphs(stage,
                                         path,
                                         entries,
                                         at: time)
    guard entries.contains(where: \.isKeyed) || graphs.values.contains(where: \.isKeyed) else { return nil }

    return (entries, graphs)
  }

  /// Shows a frame of the stack. The sliders read it for themselves, and only a box or a menu that changed lays the
  /// panel out again.
  func adopt(_ stack: (modifiers: [Kraken.Modifiers.Entry], graphs: [String: Kraken.Nodes.Graph])?)
  {
    liveStack = stack
    guard let stack else { return }

    if stack.modifiers.map(\.choices) != modifiers.map(\.choices) { modifiers = stack.modifiers }
    if stack.graphs.mapValues(\.choices) != modifierGraphs.mapValues(\.choices) { modifierGraphs = stack.graphs }
  }

  func modifierShown(_ name: String,
                     render: Bool) -> Binding<Bool>
  {
    Binding(get: { self.shownModifiers.first { $0.name == name }.map { render ? $0.render : $0.viewport } ?? true },
            set:
            { on in
              let target = self.target(name, render ? "render" : "viewport")
              if self.writeKeyed("\(on ? "Show" : "Hide") \(name)",
                                 target,
                                 state: self.keyState(target),
                                 { Kraken.SceneEdit.setFlag($0, target, on) })
              {
                return
              }

              self.edit("\(on ? "Show" : "Hide") \(name)") { stage, path in Kraken.Modifiers.show(stage,
                                                                                                  path,
                                                                                                  name,
                                                                                                  render: render,
                                                                                                  on: on) }
            })
  }

  /// Returns one number of one parameter, as the row the panel draws it in.
  func modifierNumber(_ name: String,
                      _ parameter: Kraken.Modifiers.Parameter,
                      _ i: Int = 0) -> Binding<Double>
  {
    Binding(get:
      {
        guard let entry = self.shownModifiers.first(where: { $0.name == name }) else { return parameter.fallback }

        return entry.number(parameter.key, parameter.defaults[min(i, parameter.defaults.count - 1)], i)
      },
      set:
      { value in
        guard let at = self.modifiers.firstIndex(where: { $0.name == name }) else { return }

        let shown = self.shownModifiers.first { $0.name == name }
        var written = shown?.values[parameter.key] ?? parameter.defaults
        while written.count < parameter.components
        {
          written.append(0)
        }
        written[i] = value

        let values = written
        let target = self.target(name, parameter)
        self.modifiers[at].values[parameter.key] = values
        self.liveStack = nil
        if self.writeKeyed("Set \(name) \(parameter.key)",
                           target,
                           state: self.keyState(target),
                           { Kraken.Modifiers.assign($0, target, parameter, values) })
        {
          return
        }

        self.edit("Set \(name) \(parameter.key)") { stage, path in Kraken.Modifiers.set(stage, path, name, parameter, values) }
      })
  }

  func modifierFlag(_ name: String,
                    _ parameter: Kraken.Modifiers.Parameter) -> Binding<Bool>
  {
    let number = modifierNumber(name, parameter)
    return Binding(get: { number.wrappedValue != 0 }, set: { number.wrappedValue = $0 ? 1 : 0 })
  }

  func modifierChoice(_ name: String,
                      _ parameter: Kraken.Modifiers.Parameter,
                      _ labels: [String]) -> Binding<String?>
  {
    let number = modifierNumber(name, parameter)
    return Binding(get:
      {
        let i = Int(number.wrappedValue.rounded())
        return labels.indices.contains(i) ? labels[i] : labels.first
      },
      set:
      { label in
        guard let label, let i = labels.firstIndex(of: label) else { return }

        number.wrappedValue = Double(i)
      })
  }
}

private extension Kraken.Modifiers.Entry
{
  /// What shows as a box or a menu, which can't follow a frame by itself.
  var choices: [String: [Double]]
  {
    var found = ["shown": [
      viewport ? 1.0 : 0,
      render ? 1.0 : 0,
    ]]
    for parameter in kind.parameters
    {
      switch parameter.control
      {
        case .toggle,
             .choice: found[parameter.key] = values[parameter.key]
        default: continue
      }
    }
    return found
  }
}
