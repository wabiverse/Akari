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
#if os(macOS)
  import AppKit
#endif
import SwiftCrossUI

extension Kraken
{
  /// The row that edits what one socket holds, the same on a node, on a node made of others and on a modifier.
  @MainActor
  struct NodeValueRow: View
  {
    let plug: Nodes.Plug
    /// Every new value, over and over while a slider is dragged.
    let change: (Nodes.Literal) -> Void
    var ended: () -> Void = {}
    /// Shows this value wherever the graph is used, for a value that can be shown there.
    var promote: (() -> Void)?
    /// What its keys are called, and how one is put on or taken off.
    var key: (target: KeyTarget, toggle: @MainActor () -> Void)?
    /// The value on the frame that shows, which an animated one is read from without the panel being laid out again.
    var live: (@MainActor () -> Nodes.Plug?)?

    /// The scene's file, which a model that is picked from beside it is named from.
    var scene: URL?

    @Environment(\.controlWidth) private var ownControlWidth

    private var current: Nodes.Plug
    {
      live?() ?? plug
    }

    private var isAnimated: Bool
    {
      plug.key != .none
    }

    private var socket: Nodes.Socket
    {
      plug.socket
    }

    var body: some View
    {
      if !socket.options.isEmpty
      {
        row(socket.title)
        {
          Dropdown(options: socket.options.map(\.capitalized),
                   selection: Binding(get: { plug.value.text.capitalized },
                                      set: { name in pick(name) }),
                   fallback: socket.fallback.text.capitalized)
        }
      }
      else
      {
        switch socket.kind
        {
          case .number,
               .whole: number
          case .vector,
               .pair: vector
          case .file: file
          case .color:
            row(socket.title)
            {
              ColorField(color: Binding(get: { SIMD3<Float>(current.value.vector) },
                                        set: { change(.vector(SIMD3<Double>($0))) }),
                         live: isAnimated,
                         key: key?.target,
                         fallback: SIMD3<Float>(socket.fallback.vector))
            }
          case .flag:
            row("")
            {
              Properties.checkbox(socket.title,
                                  Binding(get: { plug.value.flag }, set: { change(.flag($0)) }),
                                  fallback: socket.fallback.flag)
            }
          case .text:
            row(socket.title) { text }
          case .model:
            row(socket.title)
            {
              HeaderMenu(ModelMenu.title(plug.value.text), width: Double(Properties.controlWidth))
              {
                ModelMenu.entries(chosen: plug.value.text, beside: scene) { change(.text($0)) }
              }
            }
          case .geometry,
               .flow,
               .surface,
               .entity:
            row(socket.title) { Readout("nothing wired in") }
        }
      }
    }

    private func row(_ title: String,
                     isFirst: Bool = true,
                     @ViewBuilder _ control: () -> some View) -> some View
    {
      Properties.row(title, decorated: isFirst ? mark : nil)
      {
        if isFirst, let promote
        {
          HStack(spacing: 4)
          {
            control()
              .environment(\.controlWidth, (ownControlWidth ?? Properties.controlWidth) - Properties.decoratorWidth - 4)
            PromoteButton(title: socket.title, action: promote)
          }
        }
        else
        {
          control()
        }
      }
    }

    /// The diamond that keys the value, which reads for itself whether it is keyed on the frame that shows.
    private var mark: LiveKeyMark?
    {
      key.map { key in LiveKeyMark(read: { current.key }, toggle: key.toggle) }
    }

    private func pick(_ name: String?)
    {
      if let option = socket.options.first(where: { $0.capitalized == name }) { change(.text(option)) }
    }

    private var isWhole: Bool
    {
      socket.kind == .whole
    }

    private var amount: Binding<Double>
    {
      Binding(get: { current.value.number }, set: { change(.number(isWhole ? $0.rounded() : $0)) })
    }

    private var number: some View
    {
      row(socket.title)
      {
        if let range = socket.range
        {
          SliderField(value: amount,
                      range: range,
                      step: isWhole ? 1 : (range.upperBound - range.lowerBound) / 1000,
                      live: isAnimated,
                      key: key?.target,
                      ended: ended,
                      fallback: socket.fallback.number,
                      format: show)
        }
        else
        {
          NumberField(value: amount,
                      step: isWhole ? 1 : 0.01,
                      live: isAnimated,
                      key: key?.target,
                      fallback: socket.fallback.number,
                      format: show)
        }
      }
    }

    private func show(_ value: Double) -> String
    {
      isWhole ? "\(Int(value))" : Nodes.text(value)
    }

    private var vector: some View
    {
      VStack(alignment: .leading, spacing: 2)
      {
        ForEach(Array(0 ..< socket.kind.parts), id: \.self)
        { i in
          row(i == 0 ? socket.title : "", isFirst: i == 0)
          {
            NumberField(value: Binding(get: { current.value.vector[i] },
                                       set:
                                       { number in
                                         var vector = current.value.vector
                                         vector[i] = number
                                         change(.vector(vector))
                                       }),
                        step: 0.01,
                        label: [
                          "X",
                          "Y",
                          "Z",
                        ][i],
                        live: isAnimated,
                        key: key?.target,
                        fallback: socket.fallback.vector[i])
            { Nodes.text($0) }
          }
        }
      }
    }

    /// The path of a file, which can be typed, with a button that looks for one.
    private var file: some View
    {
      VStack(alignment: .leading, spacing: 2)
      {
        row(socket.title) { text }
        #if os(macOS)
          Properties.row("") { PanelButton("Choose…") { Nodes.pickFile { change(.text($0)) } } }
        #endif
      }
    }

    @ViewBuilder
    private var text: some View
    {
      #if os(macOS)
        NativeTextField(text: Binding(get: { plug.value.text }, set: { _ in }),
                        width: Double(Properties.controlWidth),
                        onCommit: { change(.text($0)) })
      #else
        TextField("", text: Binding(get: { plug.value.text }, set: { change(.text($0)) }))
      #endif
    }
  }
}

#if os(macOS)
  extension Kraken.Nodes
  {
    /// Asks for a picture and hands over its path.
    @MainActor
    static func pickFile(_ done: @escaping (String) -> Void)
    {
      Kraken.Lib.Dialogs.openImage { done($0.path) }
    }
  }
#endif

extension Kraken
{
  /// The mark beside a node's value that makes it a property of its graph.
  @MainActor
  private struct PromoteButton: View
  {
    let title: String
    let action: () -> Void
    @State private var isHovered = false

    init(title: String,
         action: @escaping () -> Void)
    {
      self.title = title
      self.action = action
    }

    var body: some View
    {
      Circle()
        .fill(isHovered ? Properties.text : Color(srgbWhite: 0.45))
        .frame(width: isHovered ? 8 : 6, height: isHovered ? 8 : 6)
        .frame(width: Double(Properties.decoratorWidth), height: Double(Properties.rowHeight))
        .background(Color(srgbWhite: 0, opacity: 0.001))
        .onHover { isHovered = $0 }
        .onTapGesture(perform: action)
        .tip("Make \(title) a Property", "Shows it wherever this graph is used")
    }
  }
}
