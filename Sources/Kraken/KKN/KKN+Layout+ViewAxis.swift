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
import HydraKit

extension Kraken.Layout
{
  /// Looks down an axis, switching to orthographic unless the view already is.
  func view(along axis: Hydra.RenderEngine.StandardView)
  {
    hydra.setStandardView(axis)
    guard !orthographic else { return }

    axisOrthographic = true
    setOrthographic(true)
  }

  /// Switches between perspective and orthographic. The choice stays while the view orbits.
  func toggleOrthographic()
  {
    axisOrthographic = false
    setOrthographic(!orthographic)
  }

  /// Orbits the view by a drag along the screen. An orthographic view from an axis snap turns back to perspective
  /// first. The drag turns the scene as if the pointer grabs it: dragging right turns the scene to the right, and
  /// dragging down tips its top toward the viewer. The engine's own yaw and pitch move the camera with the pointer
  /// instead, so both are negated here.
  func orbit(yaw: Double,
             pitch: Double)
  {
    if axisOrthographic
    {
      axisOrthographic = false
      setOrthographic(false)
    }

    hydra.orbit(deltaYaw: -yaw, deltaPitch: -pitch)
  }

  /// Moves the view toward what it looks at, or away from it when `amount` is positive. The view stays within fifty
  /// kilometers, so a fast wheel can't throw it so far off that the scene is lost.
  func dolly(by amount: Double)
  {
    let farthest = 50000 * unit
    hydra.performOnFrameQueue
    { [hydra] in
      let distance = hydra.viewCamera.distance
      let next = distance * exp(min(max(amount, -1), 1))
      hydra.viewCamera.distance = min(max(next, 0.01), farthest)
    }
  }

  /// Keeps the view turning after a drag is let go, in the same direction as `orbit(yaw:pitch:)`.
  func flick(yaw: Double,
             pitch: Double)
  {
    hydra.flick(deltaYaw: -yaw, deltaPitch: -pitch)
  }

  private func setOrthographic(_ on: Bool)
  {
    orthographic = on
    hydra.performOnFrameQueue { [hydra] in hydra.viewCamera.setOrthographic(on) }
  }
}
