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
import Foundation
import LabGL

extension Akari.LightProbes
{
  /// The finished capture of one place in a game, kept while she is elsewhere so that coming back only relights it.
  struct Place
  {
    var key: LayoutKey
    var layout: Layout
    var near: Float
    var target: GLuint
    var textures: [GLuint]
    /// The still meshes that were in the scene when it was captured.
    var standing: Set<UInt64>

    var box: (min: SIMD3<Float>, max: SIMD3<Float>)
    {
      (layout.gridMin, layout.gridMax)
    }

    func holds(_ point: SIMD3<Float>) -> Bool
    {
      all(layout.gridMin .<= point) && all(layout.gridMax .>= point)
    }

    /// Whether the scene has only gained or only lost still meshes since then, so what was captured is still there.
    func matches(_ now: Set<UInt64>) -> Bool
    {
      standing.isSubset(of: now) || standing.isSuperset(of: now)
    }
  }

  /// The most places kept besides the one in use. Each one is three textures of the whole atlas.
  static let maxPlaces = 2

  /// Whether every probe in the layout has been captured.
  var isCaptured: Bool
  {
    captured > 0 && captured == layout.probeCount * 6
  }

  /// Whether probes in view are still being captured.
  var isCapturing: Bool
  {
    inView
      && layoutKey != nil
      && captured < layout.probeCount * 6
  }

  /// The place whose probes light the scene now, once it is whole.
  var current: Place?
  {
    guard isCaptured, let layoutKey else { return nil }
    return Place(key: layoutKey,
                 layout: layout,
                 near: near,
                 target: captureTarget,
                 textures: captureTextures,
                 standing: standing)
  }

  /// Goes back to a kept place, which still has to be lit. Returns false when that place was never captured.
  func returnToPlace(_ key: LayoutKey) -> Bool
  {
    guard let index = places.firstIndex(where: { $0.key == key }) else { return false }

    let place = places.remove(at: index)
    if let current { places.append(current) }
    else { spare.append((captureTarget, captureTextures)) }

    captureTarget = place.target
    captureTextures = place.textures
    near = place.near
    standing = place.standing
    settle(on: place.layout)
    return true
  }

  /// Keeps the capture in use and hands over an empty one to draw the next place in. Without memory for another, the
  /// next place takes this one's.
  func keepPlace()
  {
    guard let place = current else { return }

    if places.count >= Self.maxPlaces
    {
      let oldest = places.removeFirst()
      spare.append((oldest.target, oldest.textures))
    }

    guard let next = spare.popLast() ?? makeCapture() else { return }

    places.append(place)
    captureTarget = next.target
    captureTextures = next.textures
    abandonCapture()
  }

  /// Lets go of every kept place, since an edit can change what they captured.
  func forgetPlaces()
  {
    let kept = places.map { (target: $0.target, textures: $0.textures) } + spare
    places = []
    spare = []
    for capture in kept
    {
      gl.deleteRenderTarget(capture.target)
      for var texture in capture.textures
      {
        gl.deleteTextures(count: 1, textures: &texture)
      }
    }
  }
}
