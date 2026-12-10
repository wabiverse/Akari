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
  /// how the scene reaches the target size and what the metalfx callback reads
  struct Upscale
  {
    var mode = UpscaleMode.taa

    /// the textures the upscale callback reads, looked up before the graph runs
    var textures = UpscaleTextures()
    var registered = false

    /// set when metalfx refused an upscale, the taa pass takes over
    var failed = false

    /// the metalfx temporal scaler waits out a heavy frame or memory pressure on the taa pass until then
    var neuralHeldUntil = Date.distantPast

    /// whether a final render found room for the metalfx scaler, judged once when it starts and kept to its end
    var finalFits: Bool?

    /// the capture rebuild count `prepareUpscale` last saw
    var rebuilds = 0

    /// metalfx did not run last frame so its history is from before the taa pass took over
    var stale = true

    /// the viewport size and when it last changed
    var size = PixelSize(width: 0, height: 0)
    var resizedAt = Date.distantPast
  }

  /// what brings this frame's scene up to the target size
  enum UpscaleMode
  {
    /// the `taa` pass, which also downsamples a supersampled frame
    case taa
    case temporal
    case spatial

    /// metalfx temporal up to `supersampleScale`, then the `downsample` pass
    case supersample
  }

  struct UpscaleTextures
  {
    var color: GLuint = 0
    var depth: GLuint = 0
    var velocity: GLuint = 0
    var output: GLuint = 0
  }

  /// picks this frame's upscaler and turns its pass on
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

    // metalfx cannot build its scaler for a frame as small as the 1x1 hydra populate pass
    let tiny = min(width, height) < 64

    // metalfx builds a neural engine scaler for each size so use taa until a resize settles
    let size = PixelSize(width: width, height: height)
    if size != upscaling.size
    {
      upscaling.size = size
      upscaling.resizedAt = Date()
    }

    // picks the final render resolve once from the settings so two renders of a frame never differ
    if !isFinalRender { upscaling.finalFits = nil }
    let resizing = !isFinalRender
      && (Self.resizingArea || Date().timeIntervalSince(upscaling.resizedAt) < 0.5)
    let neuralHeld = isFinalRender ? !finalUpscaleFits() : !neuralUpscaleSafe
    upscaling.mode = if settings.upscaler != .metalFX
      || renderScale > 1
      || tiny
      || upscaling.failed
      || motionBlur.subframes > 0
      || resizing
      || !Akari.GPU.Capabilities.current.temporalUpscalingFits
      || (settings.features.contains(.temporalAA) && neuralHeld)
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
  }

  /// whether the metalfx scaler fits in memory for a final render, judged on footprint alone once as it starts
  func finalUpscaleFits() -> Bool
  {
    if let fits = upscaling.finalFits { return fits }

    let fits = Self.footprint() + Akari.GPU.Capabilities.temporalUpscalingReserve < Akari.GPU.Capabilities.current.memoryBudget
    upscaling.finalFits = fits
    return fits
  }

  private func setUpscalePasses()
  {
    runtime.setPassActive(.taa, active: upscaling.mode == .taa)
    runtime.setPassActive(.upscale, active: upscaling.mode == .temporal || upscaling.mode == .spatial)
    runtime.setPassActive(.upscaleSupersample, active: upscaling.mode == .supersample)
    runtime.setPassActive(.downsample, active: upscaling.mode == .supersample)
    runtime.setPassActive(.upscaleSanitize, active: upscaling.mode != .taa)
  }

  /// set while a workspace edge is dragged so metalfx waits even if the drag pauses
  public nonisolated(unsafe) static var resizingArea = false

  /// whether the metalfx temporal scaler may run this frame
  var neuralUpscaleSafe: Bool
  {
    var pressure: Int32 = 0
    var size = MemoryLayout<Int32>.size
    let pressured = sysctlbyname("kern.memorystatus_vm_pressure_level",
                                 &pressure,
                                 &size,
                                 nil,
                                 0) == 0
      && pressure > 1
    if pressured || labgl.lastFrameGPUTime() > 0.25
    {
      upscaling.neuralHeldUntil = Date(timeIntervalSinceNow: 2)
    }

    // only judged once the scene geometry has settled, a load still syncing would let it in and keep it
    return Date() >= upscaling.neuralHeldUntil
      && (upscaling.mode != .taa
        || geometry.record.triangles > 0 && Date().timeIntervalSince(geometry.record.rebuiltAt) > 5
        && Self.footprint() + Akari.GPU.Capabilities.temporalUpscalingReserve < Akari.GPU.Capabilities.current.memoryBudget)
  }

  /// the process's physical footprint, which is what the system counts against it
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

  /// the callback runs inside `runtime.render()` so it cannot look the textures up itself
  func prepareUpscale()
  {
    // rebuilding the captures makes the heaviest frame there is
    if geometry.record.rebuilds != upscaling.rebuilds
    {
      upscaling.rebuilds = geometry.record.rebuilds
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
                                         output: upscaling.mode == .supersample
                                           ? runtime.writeTexture(.supersample, named: .supersample)
                                           : runtime.writeTexture(.taa, named: .final))
  }

  fileprivate func upscale()
  {
    let color = upscaling.textures.color
    let output = upscaling.textures.output

    switch upscaling.mode
    {
      case .temporal,
           .supersample:
        // labgl targets keep the bottom up rows of gl, so metalfx pixels run upward like the uv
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

/// `Runtime.setPassCallback` takes a plain c function pointer
private func akariUpscaleCallback(_ userdata: UnsafeMutableRawPointer?,
                                  _: Int32,
                                  _: Int32)
{
  guard let userdata else { return }
  Unmanaged<Akari.LabFXEngine>.fromOpaque(userdata).takeUnretainedValue().upscale()
}
