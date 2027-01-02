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
#if os(macOS)
  import AppKit
  import AppKitBackend
#endif

extension Kraken
{
  /// The node editor: a header that picks and makes graphs, over the canvas.
  @MainActor
  struct NodeEditor: View
  {
    @State private var session: Nodes.Session
    let layout: Layout
    let slot: AreaSlot
    /// The height of the canvas, or nil to fill the area.
    let height: Double?

    init(layout: Layout,
         slot: AreaSlot,
         height: Double?)
    {
      self.layout = layout
      self.slot = slot
      self.height = height
      _session = State(wrappedValue: layout.nodes)
    }

    var body: some View
    {
      Strip(.vertical,
            alignment: .leading,
            fill: 1)
      {
        header
        #if os(macOS)
          if (height ?? 1) > 0
          {
            NativeView(make: { [layout] in NodeCanvas(layout: layout) })
              .frame(height: height)
          }
        #endif
      }
    }

    private var header: some View
    {
      Strip(spacing: 6, fill: 6)
      {
        AreaKindButton(layout: layout, slot: slot)
        #if os(macOS)
          menus
        #endif
        Spacer()
        HeaderMenu(title, width: 150) { choices }
          .tip("Graph", "Picks one of the graphs on what is selected")
        HeaderMenu("New", width: 62) { news }
          .tip("New Graph")
        Spacer()
        IconButton("slider.horizontal.3", enabled: session.graph != nil) { layout.showNodeProperties() }
          .tip("Node Properties")
        if session.graph?.purpose == .game
        {
          IconButton("swift") { showCode() }
            .tip("Show Swift", "Opens the code this logic plays as")
        }
      }
      .padding(.horizontal, 6)
      .headerRow(height: AreaHeader.height)
      .background(Properties.region)
    }

    #if os(macOS)
      private var menus: some View
      {
        HStack(spacing: 2)
        {
          HeaderMenu("View", width: 50) { NodeCanvas.shown?.headerViewEntries ?? [] }
          HeaderMenu("Select", width: 58) { NodeCanvas.shown?.headerSelectEntries ?? [] }
          HeaderMenu("Add", width: 46) { NodeCanvas.shown?.headerAddEntries ?? [] }
          HeaderMenu("Node", width: 58) { NodeCanvas.shown?.headerNodeEntries ?? [] }
        }
      }
    #endif

    private var title: String
    {
      session.trail.first ?? "No Nodes"
    }

    private var choices: [MenuEntry]
    {
      guard !session.choices.isEmpty else { return [MenuEntry(title: "None")] }

      return session.choices.map
      { path in
        var entry = MenuEntry(String(path.split(separator: "/").last ?? "")) { session.open(path) }
        entry.checked = path == session.graph?.path
        return entry
      }
    }

    private var news: [MenuEntry]
    {
      [
        MenuEntry("Mesh Nodes") { session.make(.geometry) },
        MenuEntry("Material Nodes") { session.make(.material) },
        MenuEntry("Game Logic") { session.make(.game) },
      ]
    }

    /// Writes the scene's game graphs as Swift and opens that in the script editor.
    private func showCode()
    {
      let scene = layout.sceneURL
      layout.onStage
      { [weak layout] stage in
        let logic = Nodes.Logic(Nodes.Logic.read(stage))
        let file = logic.save(for: scene)

        DispatchQueue.main.async
        { [weak layout] in
          guard let layout else { return }
          guard let file
          else
          {
            layout.status = "The graphs have nothing to play yet"
            return
          }

          layout.openScript(file)
        }
      }
    }
  }
}

extension Kraken.Layout
{
  /// Opens the properties on the node tab.
  func showNodeProperties()
  {
    inspector.open(.nodes)
  }

  /// Opens the node editor under the viewport.
  func showNodeEditor(_ graph: String? = nil)
  {
    pickArea(.nodes, .bottom)
    if let graph { nodes.open(graph) }
  }
}
