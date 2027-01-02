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
import HdAkari
import HydraKit
import LabFX
import LabGL

public extension Akari.LabFXEngine
{
  /// Sets the matrices the gbuffer writes its motion from. This has to come before the gbuffer is drawn, or its motion is
  /// that of the frame before, and everything that follows the motion smears while the camera turns.
  func setMotion(camera: Akari.Camera)
  {
    let viewProjection = camera.projection * camera.view
    setMatrix(.prevViewProj, temporal.prevViewProjection ?? viewProjection)
    setMatrix(.currViewProj, viewProjection)
  }

  /// Turns the temporal resolve on for this frame.
  func setTemporal(camera: Akari.Camera,
                   samples: Int,
                   moving: Bool)
  {
    let viewProjection = camera.projection * camera.view
    let limit = max(samples, 1)
    let previous = temporal.prevViewProjection

    // A cut starts every history over, since reprojecting the shot before it ghosts that shot over this one until it
    // fades.
    let cut = temporal.prevView.map
    {
      temporal.cuts.isCut(from: $0,
                          to: camera.view,
                          sceneExtent: sceneExtent)
    } ?? false
    if cut
    {
      ssgi.needsReset = true
      ssr.needsReset = true
    }

    let restart = previous == nil
      || temporal.restart
      || cut

    let now = ProcessInfo.processInfo.systemUptime
    let elapsed = max(now - temporal.lastFrame, 1e-3)
    temporal.lastFrame = now

    // Animated meshes trail through a long history just like a moving camera does, so they shorten it too.
    let animating = sceneEdits != temporal.sceneEdits
    temporal.sceneEdits = sceneEdits
    let moving = moving || animating

    // A moving view grows into its short history one frame at a time after a restart, so the first frame never
    // outweighs the rest.
    let moved = min(10, limit, max(2, Int(Self.movingHistorySeconds / elapsed)))
    temporal.samples = restart ? 1
      : moving && !isFinalRender ? min(temporal.samples + 1, moved)
      : min(temporal.samples + 1, limit)

    // The blends that keep a fixed share of each frame average evenly for their first frames instead, which is passed
    // in the jitter's spare lane. A final render keeps its own accumulation untouched.
    temporal.sinceReset = restart ? 0 : temporal.sinceReset + 1
    let settle: Float = !isFinalRender
      && temporal.sinceReset < Self.settleFrames ? 1 / Float(temporal.sinceReset + 1) : 0

    // A final frame is the average of all its samples. Each one lights the glass from its own point on every light, so
    // holding the history to the colors of the newest sample would leave little more than that one sample's caustics.
    setVector(.taa, SIMD4(1,
                          restart ? 1 : 0,
                          1 / Float(temporal.samples),
                          isFinalRender || motionBlur.subframes > 0 ? 1 : 0))
    setVector(.taaJitter, SIMD4(taaJitter.x,
                                taaJitter.y,
                                settle,
                                0))

    temporal.reset = restart
    temporal.restart = false
    temporal.prevViewProjection = viewProjection
    temporal.prevView = camera.view
    temporal.projection = camera.projection
    temporal.thisFrame = true
  }

  /// How large the scene is from corner to corner.
  var sceneExtent: Float
  {
    sceneBounds.map { Akari.Math.length($0.max - $0.min) } ?? 1
  }

  /// Tells a camera that jumps to another shot from one that only moves quickly.
  struct CutDetector
  {
    /// How far the camera lately went from one frame to the next, and how far it turned in radians.
    private var pace = SIMD2<Float>.zero

    /// How many times quicker than it lately was a camera can get while it still only moves.
    private static let quickening: Float = 4

    /// Returns whether the camera jumped, meaning a tenth of the scene or 15 degrees in one frame. A quick orbit covers
    /// that much too, but it builds up to it, and a cut doesn't.
    mutating func isCut(from before: Akari.Matrix4,
                        to now: Akari.Matrix4,
                        sceneExtent: Float) -> Bool
    {
      let step = Self.step(from: before, to: now)
      let most = pointwiseMax(SIMD2(sceneExtent * 0.1, .pi / 12), pace * Self.quickening)
      let isCut = any(step .> most)
      pace = isCut ? .zero : pointwiseMax(step, pace * 0.5)
      return isCut
    }

    private static func step(from before: Akari.Matrix4,
                             to now: Akari.Matrix4) -> SIMD2<Float>
    {
      let a = before.inverse()
      let b = now.inverse()
      let eyeA = a.transform(.zero)
      let eyeB = b.transform(.zero)
      let aheadA = Akari.Math.unit(a.transform(SIMD3(0, 0, -1)) - eyeA)
      let aheadB = Akari.Math.unit(b.transform(SIMD3(0, 0, -1)) - eyeB)
      let turned = min(max(Akari.Math.dot(aheadA, aheadB), -1), 1)
      return SIMD2(Akari.Math.distance(eyeA, eyeB), acos(turned))
    }
  }

  /// Starts every temporal accumulation over next frame, so a final render frame never blends the one before it.
  func resetHistory()
  {
    temporal.prevViewProjection = nil
    temporal.prevView = nil
    volumetrics.previousViewProjection = nil
    ssgi.needsReset = true
    ssr.needsReset = true
  }

  /// Restarts temporal accumulation next frame, but keeps this frame's camera and geometry as the previous ones for
  /// motion.
  func restartAccumulation()
  {
    temporal.restart = true
    ssgi.needsReset = true
    ssr.needsReset = true
  }

  /// Turns on screen space gi for this frame.
  func setScreenSpaceGI(maxRoughness: Float = 0.5)
  {
    let diagonal = sceneBounds.map { $0.max - $0.min } ?? SIMD3(repeating: 1)
    let radius = max((diagonal * diagonal).sum().squareRoot() * 0.15, 1e-3)
    setVector(.ssgi, SIMD4(radius,
                           radius * 0.2,
                           1,
                           ssgi.needsReset || !ssgi.passesActive ? 1 : 0))

    let size = SIMD2<Float>(Float(sizes.half.width * 2), Float(sizes.half.height * 2))
    setVector(.ssgiSize, SIMD4(size.x,
                               size.y,
                               1 / size.x,
                               1 / size.y))
    setVector(.horizonScan, SIMD4(maxRoughness,
                                  1,
                                  0,
                                  0))

    ssgi.needsReset = false
    ssgi.thisFrame = true
  }

  /// Turns on screen space reflections for this frame.
  func setScreenSpaceReflections(maxRoughness: Float = 0.5)
  {
    let diagonal = sceneBounds.map { $0.max - $0.min } ?? SIMD3(repeating: 1)
    let distance = max((diagonal * diagonal).sum().squareRoot(), 1e-3)
    setVector(.ssr, SIMD4(maxRoughness,
                          distance,
                          1,
                          ssr.needsReset || !ssr.passesActive ? 1 : 0))

    ssr.needsReset = false
    ssr.thisFrame = true
  }
}
