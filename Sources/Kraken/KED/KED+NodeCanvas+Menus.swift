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

  extension Kraken.NodeCanvas
  {
    private typealias Entry = Kraken.MenuEntry
    private typealias Design = Kraken.Nodes.Design

    /// Opens the add menu at the pointer. Typing searches it right away, and what is picked follows the pointer until it
    /// is put down. A wire that was let go over nothing only offers the nodes it fits.
    func showAdd(from loose: Kraken.Nodes.Loose? = nil)
    {
      guard let shown = session.shown else { return }

      Kraken.MenuPanel.show(Entry.menu(addEntries(to: shown, from: loose)),
                            at: CGPoint(x: mouse.x + 12, y: mouse.y + 10),
                            in: self,
                            searches: true)
    }

    private func addEntries(to graph: Kraken.Nodes.Graph,
                            from loose: Kraken.Nodes.Loose?) -> [Entry]
    {
      let designs = graph.purpose.designs.filter { loose?.fits($0) ?? true }
      let entries = Design.Category.allCases.compactMap
      { category -> Entry? in
        let kinds = designs.filter { $0.category == category }
        return kinds.isEmpty ? nil : .submenu(category.rawValue, kinds.map { entry($0, loose) })
      }
      guard loose == nil else { return entries }

      return entries + [
        .separator,
        Entry("Node From File…") { [weak self] in self?.bringFile() },
      ]
    }

    // MARK: the header's menus

    /// Adds nodes in the middle of the view, where the pointer isn't yet.
    var headerAddEntries: [Kraken.MenuEntry]
    {
      guard let shown = session.shown else { return [] }

      mouse = CGPoint(x: bounds.midX, y: bounds.midY)
      return addEntries(to: shown, from: nil)
    }

    var headerViewEntries: [Kraken.MenuEntry]
    {
      [
        Entry("Frame All", "Home") { [weak self] in self.map { $0.frame($0.board.bounds()) } },
        Entry("Frame Selected", "f") { [weak self] in self.map { $0.frame($0.board.bounds(of: $0.session.picked)) } },
        .separator,
        Entry("Tidy Up", "t") { [session] in session.tidy() },
      ]
    }

    var headerSelectEntries: [Kraken.MenuEntry]
    {
      let all = Set(session.shown?.nodes.map(\.path) ?? [])
      return [
        Entry("All", "a") { [session] in session.picked = all },
        Entry("None", "a", .option) { [session] in session.picked = [] },
        Entry("Invert") { [session] in session.picked = all.subtracting(session.picked) },
      ]
    }

    var headerNodeEntries: [Kraken.MenuEntry]
    {
      nodeEntries() + [.separator] + groupEntries()
    }

    private func entry(_ design: Design,
                       _ loose: Kraken.Nodes.Loose?) -> Entry
    {
      Entry(design.title)
      { [weak self] in
        guard let self else { return }

        let p = onBoard(mouse)
        session.add(design,
                    at: SIMD2(p.x - 20, p.y - 11),
                    from: loose) { [weak self] _, made in self?.carry([made]) }
      }
    }

    private func bringFile()
    {
      let p = onBoard(mouse)
      let request = Kraken.FileRequest("Bring In a Node",
                                       action: "Bring In",
                                       filter: .writableScenes)
      Kraken.FileBrowser.askOne(request) { [session] in session.bring($0, at: SIMD2(p.x, p.y)) }
    }

    private func shareFile(_ node: Kraken.Nodes.Node)
    {
      let name = node.title.replacingOccurrences(of: " ", with: "") + ".usda"
      let request = Kraken.FileRequest("Share Node",
                                       action: "Save As",
                                       goal: .save(name),
                                       filter: .writableScenes,
                                       ending: "usda")
      Kraken.FileBrowser.askOne(request) { [session] in session.share(node.path, to: $0) }
    }

    /// The menu on a right click.
    func showMenu()
    {
      guard session.graph != nil else { return }

      var entries = [Entry("Add…", "a", .shift) { [weak self] in self?.showAdd() }]
      entries += keyEntries()
      if !session.picked.isEmpty { entries += [.separator] + nodeEntries() + [.separator] + groupEntries() }
      if !session.entered.isEmpty { entries.append(Entry("Go Back Out") { [session] in session.leave() }) }
      entries += [
        .separator,
        Entry("Tidy Up", "t") { [session] in session.tidy() },
        Entry("Frame All", "f") { [weak self] in self.map { $0.frame($0.board.bounds()) } },
      ]

      Kraken.MenuPanel.show(Entry.menu(entries),
                            at: CGPoint(x: mouse.x + 12, y: mouse.y + 10),
                            in: self)
    }

    /// What can be done with the keys of the value under the pointer.
    private func keyEntries() -> [Entry]
    {
      guard let (end, plug) = keyable else { return [] }

      let keyframes = layout?.keyframes
      var entries: [Entry] = [
        .separator,
        Entry("Insert Keyframe", "i") { keyframes?.insert(end.target) },
      ]
      if plug.key == .keyed
      {
        entries.append(Entry("Delete Keyframe", "i", .option) { keyframes?.delete(end.target) })
      }
      if plug.isAnimated
      {
        entries.append(Entry("Clear Keyframes", "i", [.option, .shift]) { keyframes?.clear(end.target) })
      }
      return entries
    }

    private func nodeEntries() -> [Entry]
    {
      [
        Entry("Duplicate", "d", .shift) { [weak self] in self?.duplicate() },
        Entry("Mute", "m") { [session] in session.toggleMuted() },
        Entry("Rename…") { [weak self] in self?.renamePicked() },
        Entry("Delete", "x") { [session] in session.remove() },
        Entry("Delete and Reconnect", "x", .control) { [session] in session.remove(healing: true) },
      ]
    }

    private func groupEntries() -> [Entry]
    {
      var entries = [Entry("Make Into One Node", "g", .command) { [session] in session.group() }]
      guard let node = session.active, node.inside != nil else { return entries }

      entries.append(Entry("Go Inside") { [session] in session.enter(node.path) })
      if node.origin == nil
      {
        entries.append(Entry("Take Apart", "g", [.command, .option]) { [session] in session.ungroup() })
        entries.append(Entry("Share as File…") { [weak self] in self?.shareFile(node) })
      }
      return entries
    }
  }
#endif
