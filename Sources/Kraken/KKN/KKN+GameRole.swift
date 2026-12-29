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
import AkariRender
import CxxStdlib
import Foundation
import HdAkari
import HydraKit

extension Kraken
{
  /// What an object is in a game: whether things run into it, how it moves, the behavior that runs it and whether play
  /// can start from it.
  struct GameRole: Equatable
  {
    enum Motion: String, CaseIterable
    {
      case still = "Stays Put"
      case falls = "Falls and Rolls"
      case guided = "Moved by the Game"
    }

    var isSolid = false
    var motion = Motion.still
    /// The name of the swift behavior that runs it, or nothing.
    var behavior = ""
    /// The name that the start menu lists it by, or nothing.
    var start = ""
  }
}

extension Kraken.GameRole
{
  // MARK: reading

  nonisolated init(_ prim: UsdPrim)
  {
    self.init()
    let behavior: Tf.Token? = prim.akari.game.behavior
    let start: String? = prim.akari.game.start
    self.behavior = behavior?.string ?? ""
    self.start = start ?? ""
    isSolid = Kraken.GameStage.isCollider(prim)

    if Kraken.GameStage.isRigidBody(prim)
    {
      motion = UsdPhysics.RigidBodyAPI(prim).physics.kinematicEnabled ? .guided : .falls
    }
  }

  // MARK: writing

  /// Writes what differs from what the prim is now.
  nonisolated func write(to prim: UsdPrim)
  {
    let was = Self(prim)
    if isSolid != was.isSolid
    {
      UsdPhysics.CollisionAPI.apply(prim).physics.collisionEnabled = isSolid
    }

    if motion != was.motion
    {
      let body = UsdPhysics.RigidBodyAPI.apply(prim)
      body.physics.rigidBodyEnabled = motion != .still
      body.physics.kinematicEnabled = motion == .guided
    }

    if behavior != was.behavior
    {
      if behavior.isEmpty
      {
        clear("akari:game:behavior",
              on: prim)
      }
      else { prim.akari.game.behavior = Tf.Token(behavior) }
    }
    if start != was.start
    {
      if start.isEmpty { clear("akari:game:start", on: prim) } else { prim.akari.game.start = start }
    }
  }

  /// Takes a value away, and holds off one that a weaker layer still has.
  private nonisolated func clear(_ name: String,
                                 on prim: UsdPrim)
  {
    guard let attribute = prim.attribute(named: name) else { return }

    _ = attribute.Clear()
    if attribute.HasAuthoredValue() { attribute.Block() }
  }
}

extension Kraken.Inspector
{
  /// Changes what the shown prim, or `target`, is in a game, as one undo step.
  func setGameRole(_ role: Kraken.GameRole,
                   on target: String? = nil)
  {
    guard let path = target ?? path else { return }

    if path == self.path { gameRole = role }
    checkpoint("Set Game Role")
    let hydra = hydra
    hydra.performOnFrameQueue
    {
      Kraken.Authoring.edit(hydra.stage, path)
      { prim, _ in
        role.write(to: prim)
        return true
      }
    }
  }
}
