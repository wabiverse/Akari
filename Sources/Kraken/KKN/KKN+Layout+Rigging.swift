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

extension Kraken.Layout
{
  /// Binds the selected meshes to the character that is posing, or to a character in the selection, and starts posing
  /// it. The only character in the scene is used when none is picked.
  func bindSelected()
  {
    let chosen = selection
    let posed = posing.character
    if mode == .edit { exitEdit() }
    onStage
    { [weak self] stage in
      var found = posed
      if found == nil
      {
        let roots = Kraken.Animation.roots(stage)
        let root = roots.first { root in chosen.contains { $0 == root || $0.hasPrefix(root + "/") } }
          ?? (roots.count == 1 ? roots.first : nil)
        found = root.flatMap { Kraken.Animation.character(stage, at: $0) }
      }
      let meshes = chosen.filter { stage.GetPrimAtPath(Sdf.Path($0)).typeName.string == "Mesh" }
      let character = found
      DispatchQueue.main.async
      {
        guard let self else { return }
        guard let character
        else
        {
          self.status = "Add an armature, then select the mesh and the armature to bind them"
          return
        }
        guard !meshes.isEmpty
        else
        {
          self.status = "Select a mesh to bind"
          return
        }

        self.whenPosing(character) { self.posing.rigging.bind(meshes) }
      }
    }
  }

  /// Lets go of the selected meshes that bones move.
  func unbindSelected()
  {
    let meshes = selection
    checkpoint("Unbind")
    onStage
    { [weak self] stage in
      let bound = meshes.filter
      {
        let prim = stage.GetPrimAtPath(Sdf.Path($0))
        return prim.isValid && Kraken.Rigging.isBound(prim)
      }
      for mesh in bound
      {
        Kraken.Rigging.unbind(stage, mesh: mesh)
      }
      DispatchQueue.main.async
      {
        guard let self else { return }

        self.status = bound.isEmpty ? "Select a mesh that bones move" : "Unbound \(bound.count) mesh\(bound.count == 1 ? "" : "es")"
        self.primsChanged()
        self.posing.reload()
      }
    }
  }

  /// Runs `body` once a character is posing, starting it when it isn't yet.
  func whenPosing(_ character: Kraken.Animation.Character,
                  _ body: @escaping @MainActor () -> Void)
  {
    guard posing.character?.root != character.root
    else
    {
      body()
      return
    }

    posing.start(character)
    Task
    { @MainActor in
      for _ in 0 ..< 200 where posing.character?.root != character.root
      {
        try? await Task.sleep(for: .milliseconds(25))
      }
      if posing.character?.root == character.root { body() }
    }
  }
}
