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
import HdAkari
import LabFX
import LabGL

/// An engine that looks at the scene another engine has loaded, for a second viewport onto the same stage.
extension Akari.LabFXEngine
{
  /// Whether this engine loads its scene itself.
  var ownsScene: Bool
  {
    source == nil
  }

  /// Takes over what the source engine knows about the stage and the timeline. Call it before anything reads them.
  func followSource()
  {
    guard let source else { return }

    // An edit there is an edit here, so a still view starts over with it.
    if source.sceneEdits != seenSourceEdits
    {
      seenSourceEdits = source.sceneEdits
      sceneEdits &+= 1
    }

    setStageUpAxis(isZUp: source.stageIsZUp)
    setStageMetersPerUnit(Double(source.stageMetersPerUnit))

    isPlaying = source.isPlaying
    playbackFrame = source.playbackFrame
    isEditing = source.isEditing

    worldTime = source.worldTime
    usdWorld = source.usdWorld
    usdVolume = source.usdVolume
    usdFogDisturbers = source.usdFogDisturbers
  }

  /// Draws the source engine's meshes from here on, as it last recorded them.
  func showSourceGeometry()
  {
    guard let source else { return }

    geometry.show(source.geometry)
    runtime.setMeshCapture(.meshStatic, buffer: geometry.staticCapture)

    sceneBounds = source.sceneBounds
    water = source.water
    pointLights.meshLights = source.pointLights.meshLights
  }

  /// Shades with the source engine's prim styles and boxes.
  func bindSourceStyles()
  {
    guard let source else { return }

    styles = source.styles
    bindStyles()
    setSampler(.primBoxes, source.primBoxes.texture)
  }
}
