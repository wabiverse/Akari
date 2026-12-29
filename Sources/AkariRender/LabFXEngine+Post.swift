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
import LabGL
import OpenUSDKit

extension Akari.LabFXEngine
{
  /// Bloom with lens streaks and ghosts, plus depth of field, over the resolved hdr color.
  struct Post
  {
    var lens: Pixar.HdAkariCameraLens?
    var focusObjectDistance: Double?
    var bloomThisFrame = false
    var lensThisFrame = false
    var dofThisFrame = false
    var vignetteThisFrame = false
    var vignetteActive = true
    var bloomActive = true
    var lensActive = true
    var dofActive = true
  }

  static let bloomPasses: [Pass] = [
    .bloomDown0,
    .bloomDown1,
    .bloomDown2,
    .bloomDown3,
    .bloomDown4,
    .bloomDown5,
    .bloomUp0,
    .bloomUp1,
    .bloomUp2,
    .bloomUp3,
    .bloomUp4,
    .bloomComposite,
  ]
  static let lensPasses: [Pass] = [
    .lensStreak,
    .lensStreakWide,
    .lensStreakLong,
    .lensGhosts,
  ]
  static let dofPasses: [Pass] = [
    .depthOfFieldDepth,
    .depthOfFieldTiles8,
    .depthOfFieldTiles,
    .depthOfFieldNeighbors,
    .depthOfFieldDownsample,
    .depthOfFieldHalf,
    .depthOfField,
    .depthOfFieldApply,
  ]

  /// The lens of the usd camera a render or the viewport looks through. It is nil for a free camera.
  public var usdCameraLens: Pixar.HdAkariCameraLens?
  {
    get { post.lens }
    set { post.lens = newValue }
  }

  /// The view's distance to its focus object this frame, in scene units. It is nil without one.
  public var focusObjectDistance: Double?
  {
    get { post.focusObjectDistance }
    set { post.focusObjectDistance = newValue }
  }

  /// Turns bloom on for this frame from the camera's `akari:bloom`, `akari:streak` and `akari:flare`, scaled by
  /// `settings`.
  public func setBloom(_ settings: BloomSettings)
  {
    let lens = post.lens ?? Pixar.HdAkariCameraLens()
    let strength = Float(lens.bloom) * settings.strength
    let streaks = Float(lens.streak) + settings.streaks
    let ghosts = Float(lens.flare) + settings.ghosts

    setVector(.bloom, SIMD4(strength,
                            streaks,
                            ghosts,
                            0))
    setVector(.bloomFilter, SIMD4(settings.threshold,
                                  settings.smoothness,
                                  settings.maximum > 0 ? settings.maximum : 60000,
                                  0))
    setVector(.bloomTint, SIMD4(settings.tint, settings.saturation))

    post.bloomThisFrame = strength > 0
      || streaks > 0
      || ghosts > 0
    post.lensThisFrame = streaks > 0 || ghosts > 0
  }

  /// Darkens the corners of this frame, or leaves them alone at a strength of zero.
  public func setVignette(_ settings: VignetteSettings)
  {
    setVector(.vignette, SIMD4(settings.strength,
                               settings.softness,
                               0,
                               0))
    post.vignetteThisFrame = settings.strength > 0
  }

  /// turns depth of field on with the f stop and focus distance of the usd camera, and the free view never blurs
  public func setDepthOfField(width: Int,
                              exact: Bool,
                              settings: DepthOfFieldSettings)
  {
    guard var lens = post.lens else { return }

    // a focus object keeps the camera f stop and only moves where it focuses
    if let distance = post.focusObjectDistance { lens.focusDistance = distance }

    guard lens.fStop > 0, lens.focusDistance > 0, lens.horizontalAperture > 0 else { return }

    let focal = lens.focalLength
    let focus = lens.focusDistance * Double(stageMetersPerUnit) * 1000
    guard focus > focal else { return }

    // The blur radius in pixels for a point at infinity.
    let coc = 0.5 * focal * focal / (lens.fStop * (focus - focal)) / lens.horizontalAperture * Double(width)
    let maxRadius = min(Double(settings.maxSize) * Double(width) / 1920, 48)

    setVector(.dof, SIMD4(Float(coc),
                          Float(lens.focusDistance),
                          Float(max(maxRadius, 4)),
                          geometry.flags.transparent.isEmpty ? 0 : 1))
    setVector(.dofSampling, SIMD4(exact ? 0.375 : 1.5,
                                  0,
                                  0,
                                  0))
    post.dofThisFrame = true
  }

  func syncPost()
  {
    if post.bloomThisFrame != post.bloomActive
    {
      setPasses(Self.bloomPasses, active: post.bloomThisFrame)
      post.bloomActive = post.bloomThisFrame
    }

    if post.lensThisFrame != post.lensActive
    {
      setPasses(Self.lensPasses, active: post.lensThisFrame)
      post.lensActive = post.lensThisFrame
    }

    if post.dofThisFrame != post.dofActive
    {
      setPasses(Self.dofPasses, active: post.dofThisFrame)
      post.dofActive = post.dofThisFrame
    }

    if post.vignetteThisFrame != post.vignetteActive
    {
      setPasses([.vignette], active: post.vignetteThisFrame)
      post.vignetteActive = post.vignetteThisFrame
    }

    post.bloomThisFrame = false
    post.lensThisFrame = false
    post.dofThisFrame = false
    post.vignetteThisFrame = false
  }
}
