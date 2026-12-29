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
import LabFX
import LabGL

extension Akari.LabFXEngine
{
  /// How the scene reaches the target size, and what the metalfx callback reads.
  struct Upscale
  {
    var mode = UpscaleMode.taa

    /// The textures the upscale callback reads, looked up before the graph runs.
    var textures = UpscaleTextures()
    var registered = false

    /// This is set when metalfx refused an upscale, and the taa pass takes over.
    var failed = false

    /// Whether metalfx also takes the grain off this frame, and whether it refused to before.
    var denoises = false
    var denoiseFailed = false
    var guides = labgl_DenoiseGuides()

    /// Whether this frame's fine detail is sharpened once it is upscaled.
    var sharpens = false

    /// The metalfx temporal scaler waits out a heavy frame or memory pressure, and the taa pass upscales until this
    /// time.
    var neuralHeldUntil = Date.distantPast

    /// Why the metalfx temporal scaler may not run this frame. It is nil when it may.
    var hold: Hold?

    enum Hold: String
    {
      case off
      case supersampled
      case tiny
      case refused
      case motionBlur
      case resizing
      case unsupported
      case finalRender
      case pressure
      case slowFrame
      case waiting
      case loading
      case memory
    }

    /// The upscaler in use, with what holds metalfx back.
    var summary: String
    {
      let name = denoises && mode != .taa ? "\(mode) denoised" : "\(mode)"
      return hold.map { "\(name), \($0.rawValue)" } ?? name
    }

    /// The capture rebuild count `prepareUpscale` last saw.
    var rebuilds = 0

    /// The most triangles the scene has had, and when it last grew well past that.
    var triangles = 0
    var grewAt = Date.distantPast

    /// Metalfx did not run last frame, so its history is from before the taa pass took over.
    var stale = true

    /// The viewport size, and when it last changed.
    var size = PixelSize(width: 0, height: 0)
    var resizedAt = Date.distantPast
  }

  /// What brings this frame's scene up to the target size.
  enum UpscaleMode
  {
    /// The `taa` pass, which also downsamples a supersampled frame.
    case taa
    case temporal
    case spatial

    /// Metalfx temporal up to `supersampleScale`, followed by the `downsample` pass.
    case supersample
  }

  struct UpscaleTextures
  {
    var color: GLuint = 0
    var depth: GLuint = 0
    var velocity: GLuint = 0
    var reactive: GLuint = 0
    var output: GLuint = 0
  }

  /// Picks this frame's upscaler and turns its pass on.
  func configureUpscale(settings: RenderSettings,
                        width: Int,
                        height: Int)
  {
    if !upscaling.registered
    {
      runtime.setPassCallback(.metalfxUpscale,
                              callback: akariUpscaleCallback,
                              userdata: Unmanaged.passUnretained(self).toOpaque())
      upscaling.registered = true
    }

    // Metalfx cannot build its scaler for a frame as small as the 1x1 hydra populate pass.
    let tiny = min(width, height) < 64

    // Metalfx builds a neural engine scaler for each size, so use taa until a resize settles.
    let size = PixelSize(width: width, height: height)
    if size != upscaling.size
    {
      upscaling.size = size
      upscaling.resizedAt = Date()
    }

    // A final frame averages its samples itself. Metalfx favors the newest one, and since each sample lights the glass
    // from another point on every light, it would keep little more than the last sample's caustics.
    let resizing = !isFinalRender
      && (Self.resizingArea || Date().timeIntervalSince(upscaling.resizedAt) < 0.5)
    let neuralHold = isFinalRender ? .finalRender : neuralUpscaleHold
    upscaling.denoises = settings.upscaler == .metalFXDenoised
      && settings.features.contains(.temporalAA)
      &&
      !upscaling.denoiseFailed
      && labgl.upscaleDenoisedSupported() != 0
    upscaling.sharpens = settings.sharpening > 0 && settings.shading == .rendered
    setFloat(.sharpening, settings.sharpening)
    upscaling.hold = if !settings.upscaler.isMetalFX { .off }
    else if renderScale > 1 { .supersampled }
    else if tiny { .tiny }
    else if upscaling.failed { .refused }
    else if motionBlur.subframes > 0 { .motionBlur }
    else if resizing { .resizing }
    else if !Akari.GPU.Capabilities.current.temporalUpscalingFits { .unsupported }
    else if settings.features.contains(.temporalAA) { neuralHold }
    else { nil }

    upscaling.mode = if upscaling.hold != nil
    {
      .taa
    }
    else if settings.features.contains(.temporalAA)
    {
      supersampleScale > 1 ? .supersample : .temporal
    }
    else
    {
      renderScale < 1 ? .spatial : .taa
    }

    setUpscalePasses()
    configureFrameGeneration(settings: settings)
  }

  private func setUpscalePasses()
  {
    runtime.setPassActive(.taa, active: upscaling.mode == .taa)
    runtime.setPassActive(.upscale, active: upscaling.mode == .temporal || upscaling.mode == .spatial)
    runtime.setPassActive(.upscaleSupersample, active: upscaling.mode == .supersample)
    runtime.setPassActive(.downsample, active: upscaling.mode == .supersample)
    runtime.setPassActive(.upscaleSanitize, active: upscaling.mode != .taa)

    let isTemporal = upscaling.mode == .temporal || upscaling.mode == .supersample
    runtime.setPassActive(.upscaleGuides, active: isTemporal && upscaling.denoises)
    runtime.setPassActive(.sharpen, active: upscaling.mode != .taa && upscaling.sharpens)
    runtime.setPassActive(.sharpenApply, active: upscaling.mode != .taa && upscaling.sharpens)
  }

  /// This is set while a workspace edge is dragged, so metalfx waits even if the drag pauses.
  public nonisolated(unsafe) static var resizingArea = false

  /// Returns what keeps the metalfx temporal scaler from running this frame. It is nil when it may run.
  private var neuralUpscaleHold: Upscale.Hold?
  {
    var pressure: Int32 = 0
    var size = MemoryLayout<Int32>.size
    let pressured = sysctlbyname("kern.memorystatus_vm_pressure_level",
                                 &pressure,
                                 &size,
                                 nil,
                                 0) == 0
      && pressure >= Akari.GPU.Capabilities.temporalUpscalingPressure
    let stepsAside = Akari.GPU.Capabilities.temporalUpscalingStepsAside
    let slow = stepsAside && labgl.lastFrameGPUTime() > 0.25
    if pressured || slow
    {
      upscaling.neuralHeldUntil = Date(timeIntervalSinceNow: 2)
      return pressured ? .pressure : .slowFrame
    }

    guard Date() >= upscaling.neuralHeldUntil else { return .waiting }
    guard stepsAside, upscaling.mode == .taa else { return nil }

    // This is only judged once the scene geometry has settled, since a load that is still syncing would let it in and
    // keep it.
    guard
      geometry.record.triangles > 0,
      Date().timeIntervalSince(upscaling.grewAt) > 5
    else { return .loading }

    let needed = Self.footprint() + Akari.GPU.Capabilities.temporalUpscalingReserve
    return needed < Akari.GPU.Capabilities.current.memoryBudget ? nil : .memory
  }

  /// Returns the process's physical footprint, which is what the system counts against it.
  static func footprint() -> UInt64
  {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
    let result = withUnsafeMutablePointer(to: &info)
    {
      $0.withMemoryRebound(to: integer_t.self, capacity: Int(count))
      {
        task_info(mach_task_self_,
                  task_flavor_t(TASK_VM_INFO),
                  $0,
                  &count)
      }
    }

    return result == KERN_SUCCESS ? info.phys_footprint : 0
  }

  /// The callback runs inside `runtime.render()`, so it cannot look the textures up itself.
  func prepareUpscale()
  {
    // Loading a scene makes the heaviest frames there are, so metalfx waits them out. Choosing the same scenery again as
    // the camera moves, or a character that comes into view, is no load and keeps it running.
    let triangles = geometry.record.triangles + geometry.deformer.cornerCount / 3
    let grew = geometry.record.rebuilds != upscaling.rebuilds
      && triangles > upscaling.triangles + max(upscaling.triangles / 4, 500_000)
    upscaling.rebuilds = geometry.record.rebuilds
    if grew
    {
      upscaling.triangles = triangles
      upscaling.grewAt = Date()
      upscaling.neuralHeldUntil = Date(timeIntervalSinceNow: 2)
      if upscaling.mode == .temporal || upscaling.mode == .supersample
      {
        upscaling.mode = .taa
        setUpscalePasses()
      }
    }

    guard upscaling.mode != .taa
    else
    {
      upscaling.stale = true
      return
    }

    upscaling.textures = UpscaleTextures(color: runtime.texture(.upscaleInput, named: .upscaleColor),
                                         depth: runtime.bufferDepth(.gbuffer),
                                         velocity: runtime.texture(.upscaleInput, named: .upscaleVelocity),
                                         reactive: runtime.texture(.upscaleInput, named: .upscaleReactive),
                                         output: upscaling.mode == .supersample
                                           ? runtime.writeTexture(.supersample, named: .supersample)
                                           : runtime.writeTexture(.taa, named: .final))
    guard upscaling.denoises, upscaling.mode != .spatial, let view = temporal.prevView else { return }

    upscaling.guides.diffuse = runtime.texture(.upscaleGuides, named: .guideDiffuse)
    upscaling.guides.specular = runtime.texture(.upscaleGuides, named: .guideSpecular)
    upscaling.guides.normal = runtime.texture(.upscaleGuides, named: .guideNormal)
    upscaling.guides.roughness = runtime.texture(.upscaleGuides, named: .guideRoughness)

    // The matrix has to agree with the depth texture, which is reversed. The rows of a target run upward, so to metalfx
    // the image is upside down and so is its clip space.
    var clip = Akari.Matrix4.reversedDepth(temporal.projection)
    for column in 0 ..< 4
    {
      clip.simd[column].y = -clip.simd[column].y
    }
    view.withUnsafeFloats
    { floats in
      withUnsafeMutableBytes(of: &upscaling.guides.worldToView) { $0.copyMemory(from: UnsafeRawBufferPointer(floats)) }
    }
    clip.withUnsafeFloats
    { floats in
      withUnsafeMutableBytes(of: &upscaling.guides.viewToClip) { $0.copyMemory(from: UnsafeRawBufferPointer(floats)) }
    }
  }

  fileprivate func upscale()
  {
    let color = upscaling.textures.color
    let output = upscaling.textures.output

    switch upscaling.mode
    {
      case .temporal,
           .supersample:
        labgl.upscaleReactive(mask: upscaling.textures.reactive)
        if upscaling.denoises
        {
          upscaling.denoiseFailed = labgl.upscaleDenoised(color: color,
                                                          depth: upscaling.textures.depth,
                                                          motion: upscaling.textures.velocity,
                                                          output: output,
                                                          guides: &upscaling.guides,
                                                          jitterX: taaJitter.x,
                                                          jitterY: taaJitter.y,
                                                          motionScaleX: Float(sizes.render.width),
                                                          motionScaleY: Float(sizes.render.height),
                                                          reversedDepth: 1,
                                                          reset: temporalReset
                                                            || upscaling.stale ? 1 : 0) == 0
          upscaling.stale = upscaling.denoiseFailed
          if !upscaling.denoiseFailed { return }
        }

        // Labgl targets keep the bottom up rows of gl, so metalfx pixels run upward like the uv.
        upscaling.failed = labgl.upscaleTemporal(color: color,
                                                 depth: upscaling.textures.depth,
                                                 motion: upscaling.textures.velocity,
                                                 output: output,
                                                 jitterX: taaJitter.x,
                                                 jitterY: taaJitter.y,
                                                 motionScaleX: Float(sizes.render.width),
                                                 motionScaleY: Float(sizes.render.height),
                                                 reversedDepth: 1,
                                                 reset: temporalReset || upscaling.stale ? 1 : 0) == 0
        upscaling.stale = false
      case .spatial:
        upscaling.failed = labgl.upscaleSpatial(color: color, output: output) == 0
      case .taa:
        break
    }
  }
}

/// `Runtime.setPassCallback` takes a plain c function pointer.
private func akariUpscaleCallback(_ userdata: UnsafeMutableRawPointer?,
                                  _: Int32,
                                  _: Int32)
{
  guard let userdata else { return }
  Unmanaged<Akari.LabFXEngine>.fromOpaque(userdata).takeUnretainedValue().upscale()
}
