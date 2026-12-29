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

extension Kraken
{
  /// stores which prims and mesh elements were selected, so undo and redo can select them again
  struct Selection
  {
    var prims: [String] = []
    var verts: Set<Int> = []
    var edges: Set<Edge> = []
    var faces: Set<Int> = []
  }

  /// an action is one named, undoable step. it covers a run of changes in the layer journal and links to the action before it.
  /// an action never changes after it is made. undo and redo link a copy of it into the other chain instead
  final class Action: Sendable
  {
    let id: Int
    let name: String

    /// the journal position before the action ran
    let begin: Int

    /// the journal position after the action ran
    let end: Int

    /// the selection before the action ran, which undo selects again
    let before: Selection

    /// the selection at the moment the action was undone, which redo selects again
    let after: Selection?

    let previous: Action?
    let depth: Int

    init(id: Int,
         name: String,
         begin: Int,
         end: Int,
         before: Selection,
         after: Selection?,
         previous: Action?)
    {
      self.id = id
      self.name = name
      self.begin = begin
      self.end = end
      self.before = before
      self.after = after
      self.previous = previous
      depth = (previous?.depth ?? 0) + 1
    }

    /// returns a copy of this action that links onto another chain
    func linked(onto chain: Action?,
                after selection: Selection? = nil) -> Action
    {
      Action(id: id,
             name: name,
             begin: begin,
             end: end,
             before: before,
             after: selection ?? after,
             previous: chain)
    }

    /// lists this action and every action before it, with the newest first
    var chain: [Action]
    {
      var actions: [Action] = []
      var next: Action? = self

      while let action = next
      {
        actions.append(action)
        next = action.previous
      }

      return actions
    }
  }

  /// the undo history keeps two immutable chains of actions on top of the layer journal, one done and one undone.
  /// only the frame queue touches it. every stage edit runs on that queue too, so edits, undos and redos
  /// always happen in the order they were asked for
  final class History: @unchecked Sendable
  {
    /// the chain of done actions. its head is the action undo takes back next
    private(set) var done: Action?

    /// the chain of undone actions. its head is the action redo applies next
    private(set) var undone: Action?

    /// the action an interaction is still adding changes to. the next action, undo, redo or save closes it
    private var open: (id: Int, name: String, begin: Int, before: Selection)?

    /// the journal position where the history starts. nothing before it can be undone
    private var base = 0
    private var ids = 0

    /// the most actions undo can go back through
    static let limit = 256

    /// called on the main thread whenever the history changes, with a name for what happened
    var onChange: (@MainActor @Sendable (_ event: String, _ snapshot: Snapshot) -> Void)?

    /// the action names in both chains, newest first, for menus and the info log
    struct Snapshot
    {
      var done: [String] = []
      var undone: [String] = []
    }

    private var position: Int
    {
      Int(Pixar.HdAkariJournalPosition())
    }

    /// starts a new named action. every edit from now on belongs to it until the next action starts
    func begin(_ name: String,
               selection: Selection)
    {
      settle()

      ids += 1
      open = (ids, name, position, selection)
    }

    /// closes the open action. edits that happened outside of any action are gathered into their own action,
    /// so undo never skips over them
    func settle()
    {
      let now = position

      if let current = open
      {
        open = nil
        guard now > current.begin else { return }

        push(Action(id: current.id,
                    name: current.name,
                    begin: current.begin,
                    end: now,
                    before: current.before,
                    after: nil,
                    previous: done))
        return
      }

      let last = done?.end ?? base
      guard now > last else { return }

      ids += 1
      push(Action(id: ids,
                  name: "Edit",
                  begin: last,
                  end: now,
                  before: Selection(),
                  after: nil,
                  previous: done))
    }

    /// takes back the newest action. the selection passed in is what redo will select again
    func undo(selection: Selection) -> Action?
    {
      settle()
      guard let action = done else { return nil }

      Pixar.HdAkariJournalSeek(action.begin)
      done = action.previous
      undone = action.linked(onto: undone, after: selection)

      changed("Undo \(action.name)")
      return action
    }

    /// applies the most recently undone action again
    func redo() -> Action?
    {
      settle()
      guard let action = undone else { return nil }

      Pixar.HdAkariJournalSeek(action.end)
      undone = action.previous
      done = action.linked(onto: done)

      changed("Redo \(action.name)")
      return action
    }

    /// throws away the open action and reverts its changes, for an interaction that was cancelled
    func cancel()
    {
      guard let current = open else { return }

      open = nil
      Pixar.HdAkariJournalSeek(current.begin)
    }

    /// forgets every action. a newly opened scene starts with an empty journal
    func clear()
    {
      open = nil
      done = nil
      undone = nil
      base = position

      changed(nil)
    }

    private func push(_ action: Action)
    {
      // a new action after an undo drops everything that could have been redone, and the journal drops those changes too
      undone = nil
      done = action

      if action.depth > Self.limit, let kept = Self.trimmed(action)
      {
        // the actions that fell off the end can't be undone anymore, so the history now starts where the oldest kept one begins
        done = kept
        base = kept.chain.last?.begin ?? base
      }

      changed(action.name)
    }

    /// keeps only the newest actions up to the limit. the kept actions are relinked because actions never change
    private static func trimmed(_ chain: Action) -> Action?
    {
      chain.chain.prefix(limit).reversed().reduce(nil as Action?) { $1.linked(onto: $0) }
    }

    private func changed(_ event: String?)
    {
      guard let onChange else { return }

      let snapshot = Snapshot(done: done?.chain.map(\.name) ?? [], undone: undone?.chain.map(\.name) ?? [])

      DispatchQueue.main.async { onChange(event ?? "", snapshot) }
    }
  }
}
