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

import AkariRender
import Foundation
import HdAkari
import HydraKit

extension Kraken
{
  /// Keeps the node editor, the properties and the material preview showing the same material, whichever of them, a
  /// script or an undo changed it.
  @MainActor
  final class ShadingWatch
  {
    /// How much of the graphics card the scene's viewport needs for itself.
    enum Demand
    {
      /// The viewport sits still or keeps up easily.
      case light
      /// The viewport is changing and already short of time.
      case heavy
      /// The scene plays, which nothing may slow down.
      case all
    }

    private weak var layout: Layout?
    private var edits: UInt64 = 0
    private var nodesWait = false
    private var propertiesWait = false

    init(layout: Layout)
    {
      self.layout = layout
    }

    /// Picks up what changed since the last look, and paces the preview.
    func look()
    {
      guard let layout else { return }

      let demand = demand(of: layout)
      if demand != .all { followEdits(in: layout) }
      layout.inspector.preview?.pace(demand)
    }

    /// Each editor reads the material again once it isn't in the middle of an edit of its own.
    private func followEdits(in layout: Layout)
    {
      let latest = Pixar.HdAkariShadingEdits(layout.hydra.stage)
      if latest != edits
      {
        edits = latest
        nodesWait = true
        propertiesWait = true
        layout.inspector.preview?.wake()
      }

      if nodesWait { nodesWait = !layout.nodes.followEdits() }
      if propertiesWait { propertiesWait = !layout.inspector.followEdits() }
    }

    private func demand(of layout: Layout) -> Demand
    {
      if layout.game.isRunning || layout.driver?.playback?.isPlaying == true { return .all }
      if layout.engine.isConverged { return .light }

      let frame = layout.driver?.snapshot().frameMilliseconds ?? 0
      return frame > 25 ? .heavy : .light
    }
  }
}
