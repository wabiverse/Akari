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

extension Akari.LabFXEngine
{
  /// A buffer size in pixels.
  struct PixelSize: Equatable
  {
    var width: Int
    var height: Int
  }

  /// The sizes a frame renders at, from the target down.
  struct FrameSizes
  {
    var target = PixelSize(width: 0, height: 0)

    /// The gbuffer size, which is the target size times `renderScale`.
    var render = PixelSize(width: 0, height: 0)

    /// The half res effect buffer size, which is half of the smaller of the gbuffer and the target.
    var half = PixelSize(width: 1, height: 1)

    /// The size reflections are traced at, which is the half size while someone watches and the gbuffer's for a render.
    var reflections = PixelSize(width: 1, height: 1)
    var supersample = PixelSize(width: 1, height: 1)

    /// The scales the scene buffers were last staged at.
    var stagedRenderScale: Float = 1
    var stagedFinalRender = false
    var stagedSupersampleScale: Float = 1
  }

  /// Steps the render scale down when the gpu can't keep up, and back up once the next step fits, going into
  /// supersampling as far as allowed.
  struct DynamicResolution
  {
    /// The scales from `ceiling` down to `floor`, largest first.
    static func scales(upTo ceiling: Float,
                       downTo floor: Float) -> [Float]
    {
      (RenderSettings.supersamplingSteps.filter { $0 > 1 && $0 <= ceiling }.reversed() + [
        1,
        0.85,
        0.75,
        0.67,
        0.6,
        0.5,
        0.42,
        0.34,
      ])
      .filter { $0 >= floor - 1e-3 && $0 <= ceiling + 1e-3 }
    }

    var scales: [Float] = []
    var step = 0

    /// The seconds a frame is meant to take. The glass also fits its caustics to this.
    var budget: Double = 1.0 / 60.0

    /// The smoothed gpu seconds per frame.
    var gpuTime: Double = 0
    var overBudget: Double = 0
    var underBudget: Double = 0
    var sinceChange: Double = 0
    var lastUpdate: Double?

    /// The gpu time measured at each scale, and when it was measured.
    var measured: [Float: (gpuTime: Double, at: Double)] = [:]

    /// When each scale was last given up for running over budget, so it isn't tried again right away.
    var leftForLoad: [Float: Double] = [:]

    /// The share of a full size frame that costs the same at any scale, fit from times measured at scales far apart.
    var fixedShare: Double?

    /// When a frame last took long enough to be a load or compile stall rather than drawing.
    var lastStall: Double = -.infinity

    /// When the render scale last changed. The frames after it rebuild buffers and restart the temporal effects.
    var scaleChangedAt: Double = -.infinity

    /// The seconds the gpu has run late in a row. Instance detail only gives way to lateness that lasts.
    var geometryLate: Double = 0

    /// Whether the last frame refined a still view at the ceiling instead of drawing at the moving scale.
    var refining = false

    /// How much finer or coarser than recorded the instances pick their levels, following the shown frames toward the
    /// budget.
    var geometryScale: Float = 1

    /// The scale `geometryScale` heads for in eighth octave steps, so a settled frame culls the same way.
    var geometryTarget: Float = 1

    /// The smoothed seconds between shown frames.
    var frameTime: Double = 0
  }

  /// Whether dynamic resolution renders at its ceiling. Background work only takes spare gpu time once the pixels are
  /// back.
  var renderScaleAtCeiling: Bool
  {
    dynamicResolution.scales.isEmpty || dynamicResolution.step == 0
  }

  /// The finest render scale the settings allow, and the metalfx supersampling that goes with it.
  func scaleCeiling(settings: RenderSettings) -> Float
  {
    // Metalfx only counts where its scaler fits in memory beside the scene. Elsewhere, the taa pass upscales.
    let capabilities = Akari.GPU.Capabilities.current
    let step = RenderSettings.supersamplingStep(settings.supersampling)
    let chained = step > 1
      &&
      settings.upscaler.isMetalFX
      &&
      settings.features.contains(.temporalAA)
      &&
      !upscaling.failed
      && capabilities.temporalUpscalingFits

    supersampleScale = chained ? step : 1
    return min(chained ? 1 : step, capabilities.renderScaleCeiling)
  }

  /// Picks this frame's render scale. It uses the supersampling ceiling while dynamic resolution is off and metalfx
  /// temporal is on.
  func updateRenderScale(settings: RenderSettings)
  {
    var res = dynamicResolution
    defer { dynamicResolution = res }

    let now = ProcessInfo.processInfo.systemUptime

    // A still view refines at the ceiling, while the moving scale and everything it learned wait untouched until the
    // view moves.
    if viewStill, settings.features.contains(.dynamicResolution)
    {
      res.lastUpdate = nil
      res.refining = true
      renderScale = scaleCeiling(settings: settings)
      return
    }

    // The first frame back from refining reports the full resolution frame before it, so it teaches nothing.
    let resumed = res.refining
    if resumed
    {
      res.refining = false
      res.sinceChange = 0
      res.scaleChangedAt = now
    }

    let dt = res.lastUpdate.map { min(now - $0, 0.25) } ?? 0

    let sample = resumed ? 0 : labgl.lastFrameGPUTime()

    // A long frame that the gpu spent little of is loading, uploading or compiling rather than drawing.
    if let last = res.lastUpdate, now - last > 0.25, sample < (now - last) * 0.5 { res.lastStall = now }
    if sample > 0
    {
      res.gpuTime = res.gpuTime == 0 ? sample : res.gpuTime + (sample - res.gpuTime) * 0.1
    }
    res.lastUpdate = now
    let loading = now - res.lastStall < 2

    // Instance detail follows the shown frames. It goes coarser while they come late, finer only while they are well
    // early, and holds in between.
    let frameBudget = 1 / Double(max(settings.targetFrameRate, 1))
    res.budget = frameBudget

    if dt > 0, dt < 0.25, !loading
    {
      res.frameTime = res.frameTime == 0 ? dt : res.frameTime + (dt - res.frameTime) * 0.1
    }

    if res.frameTime > 0, !loading
    {
      let frame = Float(min(dt, 0.033))

      // A display synced frame is never early, so being on time with the gpu well under budget counts as room too.
      // Pixels come back before extra instance detail does, or the detail would eat the room the render scale needs to
      // climb.
      let atCeiling = !settings.features.contains(.dynamicResolution)
        || res.scales.isEmpty
        || res.step == 0
      let room = atCeiling && (res.frameTime < frameBudget * 0.8
        || (res.frameTime < frameBudget * 1.1
          && res.gpuTime > 0
          && res.gpuTime < frameBudget * 0.6))

      // Instance detail only costs gpu time, so frames that are late from a hitch or from the cpu leave it alone.
      let gpuLate = res.gpuTime == 0 || res.gpuTime > frameBudget * 0.9
      let late = res.frameTime > frameBudget * 1.1
        && gpuLate
        && now - res.scaleChangedAt > 1
      res.geometryLate = late ? res.geometryLate + dt : 0
      // Late frames never thin the instances below what the record fit, and only spare room adds detail past it.
      let clampedStepFactor: Float = res.geometryLate > 0.5
        ? max(Float(frameBudget / res.frameTime), 1 - 3 * frame)
        : room ? 1 + 0.5 * frame : 1
      res.geometryTarget = res.geometryTarget * clampedStepFactor

      let minFloor: Float = 1
      let maxHeadroom: Float = 2.0
      res.geometryTarget = min(max(res.geometryTarget, minFloor), maxHeadroom / max(geometry.instanceLOD.detail, 1e-4))

      let octave = log2(res.geometryTarget / res.geometryScale)
      if abs(octave) > 0.125
      {
        res.geometryScale = exp2((log2(res.geometryTarget) * 8).rounded() / 8)
      }
    }

    let capabilities = Akari.GPU.Capabilities.current
    let ceiling = scaleCeiling(settings: settings)
    guard settings.features.contains(.dynamicResolution)
    else
    {
      res = DynamicResolution(gpuTime: res.gpuTime,
                              lastUpdate: now,
                              fixedShare: res.fixedShare,
                              lastStall: res.lastStall,
                              scaleChangedAt: res.scaleChangedAt,
                              geometryLate: res.geometryLate,
                              geometryScale: res.geometryScale,
                              geometryTarget: res.geometryTarget,
                              frameTime: res.frameTime)
      res.measured = [:]
      renderScale = ceiling
      return
    }

    // Metalfx upscales up to 3x and the rest up to 2x. This follows only the chosen upscaler, so pauses don't rebuild
    // its scaler.
    let temporal = settings.upscaler.isMetalFX
      && settings.features.contains(.temporalAA)
      &&
      !upscaling.failed
      && capabilities.temporalUpscalingFits
    let scales = DynamicResolution.scales(upTo: ceiling,
                                          downTo: temporal ? supersampleScale / 3 : max(supersampleScale / 3, 0.5))
    if scales != res.scales
    {
      res.step = scales.indices.min { abs(scales[$0] - renderScale) < abs(scales[$1] - renderScale) } ?? 0
      res.scales = scales
    }

    res.sinceChange += dt

    let budget = 1 / Double(max(settings.targetFrameRate, 1))

    // Frames right after a stall or a scale change, or while the view is still loading, would teach the wrong cost.
    if res.sinceChange > 1.5, !loading, !isSettling
    {
      let scale = scales[res.step]
      let time = res.gpuTime
      res.measured[scale] = (time, now)

      // More pixels never cost less, so a time that says they do was measured in another place and no longer holds.
      res.measured = res.measured.filter { $0.key > scale ? $0.value.gpuTime > time * 0.9 : $0.value.gpuTime < time * 1.1 }

      // Scales measured far enough apart split the frame into a fixed part and a part that follows the pixel count.
      let points = res.measured.filter { now - $0.value.at < 30 }.map { (x: Double($0.key * $0.key), y: $0.value.gpuTime) }
      if let low = points.map(\.x).min(), let high = points.map(\.x).max(), high - low >= 0.2
      {
        let n = Double(points.count)
        let meanX = points.reduce(0) { $0 + $1.x } / n
        let meanY = points.reduce(0) { $0 + $1.y } / n
        let spread = points.reduce(0) { $0 + ($1.x - meanX) * ($1.x - meanX) }
        let perPixel = max(points.reduce(0) { $0 + ($1.x - meanX) * ($1.y - meanY) } / spread, 0)
        let fixed = max(meanY - perPixel * meanX, 0)
        if fixed + perPixel > 0 { res.fixedShare = min(fixed / (fixed + perPixel), 0.95) }
      }
    }

    // Shadows, probes and the metalfx output cost the same at any scale, so half the frame is assumed fixed until
    // scales far enough apart are measured.
    let share = res.fixedShare ?? 0.5
    func cost(_ scale: Float) -> Double
    {
      share + (1 - share) * Double(scale * scale)
    }
    func predicted(_ step: Int) -> Double
    {
      if let known = res.measured[scales[step]], now - known.at < 30 { return known.gpuTime }
      return res.gpuTime * cost(scales[step]) / cost(scales[res.step])
    }

    // Every change rebuilds buffers and restarts the temporal effects, so the scale only moves after sustained misses,
    // with a wide band and a cooldown. The first second after a change spends gpu time rebuilding and isn't held
    // against the new scale.
    res.overBudget = res.sinceChange > 1 && res.gpuTime > budget * 0.98 ? res.overBudget + dt : 0

    /// The finest scale predicted to fit with room to spare, moving one step at a time until the split is learned.
    func fits(_ step: Int) -> Bool
    {
      predicted(step) < budget * 0.9 && !(res.leftForLoad[scales[step]].map { now - $0 < 15 } ?? false)
    }
    let reach = res.fixedShare == nil ? max(res.step - 1, 0) : 0
    let finer = (reach ..< res.step).first { fits($0) }
    res.underBudget = finer != nil ? res.underBudget + dt : 0

    var next = res.step
    if res.overBudget > 1, res.step < scales.count - 1
    {
      next = (res.step + 1 ..< scales.count).first { predicted($0) < budget * 0.85 } ?? scales.count - 1
      res.leftForLoad[scales[res.step]] = now
    }
    else if res.underBudget > 3, res.sinceChange > 4, let finer
    {
      next = finer
    }

    if next != res.step
    {
      res.gpuTime = predicted(next)
      res.step = next
      res.scaleChangedAt = now
      res.overBudget = 0
      res.underBudget = 0
      res.sinceChange = 0
    }

    renderScale = scales[res.step]
  }
}
