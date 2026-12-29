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

import AkariCore
import CxxStdlib
import Foundation
import HdAkari
import HydraKit
#if os(macOS)
  import AppKit
#endif

extension Kraken.Layout
{
  /// Arms the physics list's + button. The next click in the viewport picks the mesh to swing, the way the focus
  /// eyedropper picks the object to focus on, and a second press puts it away.
  func pickChain(for character: Kraken.Animation.Character)
  {
    guard !posing.pickingChain
    else
    {
      endPick()
      return
    }

    pickMesh(\.posing.pickingChain)
    { [weak self] path in
      self?.addChain(on: character,
                     mesh: path)
    }
  }

  /// Arms the cloth panel's eyedropper. The next click in the viewport picks a mesh for the garment to rest on, and a
  /// second press puts it away.
  func pickCollider()
  {
    guard !cloth.picking
    else
    {
      endPick()
      return
    }

    pickMesh(\.cloth.picking)
    { [weak self] path in
      guard let self else { return }

      if path == cloth.path
      {
        status = "that is the garment itself, pick what is under it"
      }
      else
      {
        cloth.addColliders([path])
      }
    }
  }

  /// Gives the mesh under the next click to `then`, with the flag lit while it waits.
  private func pickMesh(_ flag: ReferenceWritableKeyPath<Kraken.Layout, Bool>,
                        then: @escaping @MainActor (String) -> Void)
  {
    endPick()
    self[keyPath: flag] = true
    #if os(macOS)
      NSCursor.crosshair.push()
    #endif
    hydra.onPick =
    { [weak self] result in
      MainActor.assumeIsolated
      {
        guard let self else { return }

        self.endPick()
        if let result { then(String(result.primPath.GetAsString())) } else
        {
          self.waitForPick(tries: 20,
                           then: then)
        }
      }
    }
  }

  /// Akari answers a click from its prim id buffer a frame later.
  private func waitForPick(tries: Int,
                           then: @escaping @MainActor (String) -> Void)
  {
    guard let path = hydra.lastPickedPath.map({ String($0.GetAsString()) })
    else
    {
      guard tries > 0 else { return }

      DispatchQueue.main.asyncAfter(deadline: .now() + 0.05)
      { [weak self] in
        self?.waitForPick(tries: tries - 1,
                          then: then)
      }
      return
    }

    then(path)
  }

  func endPick()
  {
    guard posing.pickingChain || cloth.picking else { return }

    posing.pickingChain = false
    cloth.picking = false
    hydra.onPick = nil
    #if os(macOS)
      NSCursor.pop()
    #endif
  }

  /// Works out the bones the picked mesh hangs from and adds a chain that swings them, as one undo step.
  private func addChain(on character: Kraken.Animation.Character,
                        mesh: String)
  {
    checkpoint("Add Physics")
    onStage
    { [weak self] stage in
      let pick = Kraken.Animation.chainPick(stage,
                                            character: character,
                                            mesh: mesh)
      if case let .roots(roots, label) = pick
      {
        Kraken.Animation.addChain(stage,
                                  skeleton: character.skeleton,
                                  roots: roots,
                                  label: label)
      }
      let added = Kraken.Animation.chainCount(stage, skeleton: character.skeleton) - 1
      DispatchQueue.main.async
      {
        guard let self else { return }

        switch pick
        {
          case let .roots(roots, label):
            self.status = roots.count > 1 ? "\(label) swings on \(roots.count) strands" : "\(label) swings"
            self.chainsChanged(select: max(added, 0))
          case let .refused(why):
            self.status = why
        }
      }
    }
  }

  /// Takes a chain off the character, as one undo step.
  func removeChain(_ index: Int,
                   of character: Kraken.Animation.Character)
  {
    checkpoint("Remove Physics")
    onStage
    { stage in
      Kraken.Animation.removeChain(stage,
                                   skeleton: character.skeleton,
                                   index: index)
    }
    chainsChanged(select: max(index - 1, 0))
  }

  /// Holds a chain's strands to the ones beside them or lets them swing apart, as one undo step.
  func linkChain(_ index: Int,
                 of character: Kraken.Animation.Character,
                 _ isLinked: Bool)
  {
    checkpoint("Hold Strands Together")
    onStage
    { stage in
      Kraken.Animation.setLinks(stage,
                                skeleton: character.skeleton,
                                chain: index,
                                isLinked)
    }
    chainsChanged(select: index)
  }

  /// Reads the character's chains again once the scene holds the new list, and swings them from it.
  private func chainsChanged(select: Int)
  {
    posing.chainSelected = select
    posing.chainsChanged()
    onStage
    { [weak self] _ in
      DispatchQueue.main.async
      {
        guard let self else { return }

        self.inspector.load(self.inspector.path)
      }
    }
  }
}
