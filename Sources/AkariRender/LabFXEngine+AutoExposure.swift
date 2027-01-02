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
  /// Meters the light the view transform reads and moves the exposure after it.
  ///
  /// The light is counted on the gpu and read back a few frames later, so nothing waits for it. The image itself is left
  /// alone, and only the exposure that the view transform applies changes, so an OpenEXR render keeps the scene's light.
  struct AutoExposure
  {
    fileprivate enum Kernel: Akari.ComputeKernelName
    {
      case clear
      case count

      static let label = "auto-exposure"
    }

    fileprivate var kernels = Akari.ComputeKernels<Kernel>()
    fileprivate var readback: GLuint = 0
    /// The kernels or the readback couldn't be made, so the exposure stays where the user set it.
    fileprivate var failed = false

    /// Whether this frame's light is counted once it is drawn.
    fileprivate var meters = false
    /// Counts the metered frames. Each count carries its number, which tells how old it is.
    fileprivate var frame: UInt32 = 0
    /// The number of the last count that was read.
    fileprivate var read: UInt32 = 0
    /// The first frame whose light is taken over at once, for a view that just opened or cut to another shot.
    fileprivate var jump: UInt32?

    fileprivate var stops: Float = 0
    fileprivate var target: Float = 0
    fileprivate var updatedAt = 0.0
    fileprivate var view: Akari.Matrix4?
    fileprivate var cuts = Akari.LabFXEngine.CutDetector()

    /// The exposure that the last frame of a render ended on, and the time since. It is nil for a still, which is exposed
    /// for its own light alone.
    fileprivate var renderedFrom: (stops: Float, seconds: Float)?
    fileprivate var isRender = false

    /// Whether the exposure is still on its way, so a view that holds still keeps drawing until it gets there.
    var isSettling: Bool
    {
      meters && (jump != nil || abs(target - stops) > 0.01)
    }
  }

  /// Returns the stops that auto exposure adds to this frame, which is zero while it is off.
  func autoExposure(_ settings: AutoExposureSettings,
                    view: Akari.Matrix4) -> Float
  {
    guard settings.enabled, prepareAutoExposure()
    else
    {
      exposure.meters = false
      exposure.stops = 0
      return 0
    }

    let opened = !exposure.meters || exposure.isRender != isFinalRender
    let cut = exposure.view.map
    {
      exposure.cuts.isCut(from: $0,
                          to: view,
                          sceneExtent: sceneExtent)
    } ?? false
    exposure.meters = true
    exposure.isRender = isFinalRender
    exposure.view = view
    exposure.frame &+= 1
    if opened || cut && (isPlaying || isFinalRender) { exposure.jump = exposure.frame }

    if isFinalRender { exposeRender(settings) }
    else { exposeViewport(settings) }

    return exposure.stops
  }

  /// Starts the exposure of a rendered frame. An animation says how long after its last frame this one is, and a still or a
  /// first frame leaves it nil.
  func beginExposure(after seconds: Double?)
  {
    exposure.renderedFrom = seconds.map { (exposure.stops, Float($0)) }
    exposure.jump = nil
  }

  private func exposeViewport(_ settings: AutoExposureSettings)
  {
    let now = ProcessInfo.processInfo.systemUptime
    // A view that rested picks up where it was instead of jumping over the time it wasn't drawn.
    let elapsed = min(now - exposure.updatedAt, 0.25)
    exposure.updatedAt = now

    if let light = latestLight(), light.frame != exposure.read
    {
      exposure.read = light.frame
      if let average = light.average
      {
        exposure.target = Akari.Color.LightMeter.stops(for: average,
                                                       settings: settings)
      }
      if let jump = exposure.jump, light.frame >= jump
      {
        exposure.jump = nil
        exposure.stops = exposure.target
      }
    }

    guard exposure.jump == nil else { return }

    exposure.stops = Akari.Color.LightMeter.adapt(exposure.stops,
                                                  toward: exposure.target,
                                                  over: Float(elapsed),
                                                  speed: settings.speed)
  }

  /// Exposes a sample of a render for the light of the sample before it. Every sample waits for the gpu, so the same frame
  /// always comes out with the same exposure.
  private func exposeRender(_ settings: AutoExposureSettings)
  {
    guard let light = lightOfLastFrame(), let average = light.average else { return }

    // The first sample only has the light of the frame before it to go by.
    if let jump = exposure.jump, light.frame < jump { return }

    exposure.target = Akari.Color.LightMeter.stops(for: average, settings: settings)
    guard exposure.jump == nil, let from = exposure.renderedFrom
    else
    {
      exposure.stops = exposure.target
      return
    }

    exposure.stops = Akari.Color.LightMeter.adapt(from.stops,
                                                  toward: exposure.target,
                                                  over: from.seconds,
                                                  speed: settings.speed)
  }

  /// Counts the finished frame's light, before the exposure and the view transform touch it.
  func meterLight()
  {
    guard exposure.meters else { return }

    let texture = runtime.texture(.taa, named: .final)
    let size = sizes.target
    guard texture != 0, size.width > 0, size.height > 0 else { return }

    // About a thousand pixels across are plenty to tell how bright a frame is.
    let step = max(size.width / 1024, 1)
    let params = SIMD4<Int32>(Int32(size.width),
                              Int32(size.height),
                              Int32(step),
                              Int32(bitPattern: exposure.frame))

    let clear = exposure.kernels[.clear]
    clear.set(.params, params)
    clear.bind(gl.computeReadbackCurrentBuffer(exposure.readback))
    clear.dispatch(Akari.Color.LightMeter.levels / 64 + 1)

    let count = exposure.kernels[.count]
    count.set(.params, params)
    count.sample(texture, at: 0)
    count.readback(exposure.readback, at: 0)
    count.dispatch((size.width / step + 7) / 8, (size.height / step + 7) / 8)
  }

  func releaseAutoExposure()
  {
    exposure.kernels.release()
    if exposure.readback != 0 { gl.deleteComputeReadback(exposure.readback) }
    exposure = AutoExposure()
  }

  /// Makes the kernels the first time auto exposure is turned on.
  private func prepareAutoExposure() -> Bool
  {
    if exposure.failed { return false }
    if exposure.readback != 0 { return true }

    exposure.kernels = .precompile()
    let bytes = (Akari.Color.LightMeter.levels + 1) * MemoryLayout<UInt32>.size
    exposure.readback = gl.createComputeReadback(sizeBytes: GLsizei(bytes), ringSize: 3)
    guard exposure.kernels.wait().isEmpty, exposure.readback != 0
    else
    {
      Akari.Log.error("exposure", "the light meter could not be made, so auto exposure stays off")
      releaseAutoExposure()
      exposure.failed = true
      return false
    }

    return true
  }

  /// The newest count that the gpu is done with, which is a few frames old in the viewport.
  private func latestLight() -> (frame: UInt32, average: Float?)?
  {
    let levels = Akari.Color.LightMeter.levels
    var size: GLsizei = 0
    guard
      let raw = gl.computeReadbackLatest(exposure.readback, size: &size),
      size == GLsizei((levels + 1) * MemoryLayout<UInt32>.size)
    else { return nil }

    let counts = UnsafeBufferPointer(start: raw.assumingMemoryBound(to: UInt32.self), count: levels + 1)
    return (counts[levels], Akari.Color.LightMeter.average(counts.prefix(levels)))
  }

  /// The count of the frame just before this one. The gpu is done with it by now, but word of it can come in a moment late.
  private func lightOfLastFrame() -> (frame: UInt32, average: Float?)?
  {
    for _ in 0 ..< 100
    {
      let light = latestLight()
      if light?.frame == exposure.frame &- 1 { return light }
      if light == nil, exposure.frame <= 1 { return nil }

      Thread.sleep(forTimeInterval: 0.001)
    }

    return latestLight()
  }
}

extension Akari.LabFXEngine.AutoExposure.Kernel
{
  var glsl: String
  {
    switch self
    {
      case .clear: Self.clearGLSL
      case .count: Self.countGLSL
    }
  }

  var msl: String
  {
    switch self
    {
      case .clear: Self.clearMSL
      case .count: Self.countMSL
    }
  }

  var threadgroup: SIMD3<Int>
  {
    self == .clear ? SIMD3(64, 1, 1) : SIMD3(8, 8, 1)
  }

  private static let levels = Akari.Color.LightMeter.levels
  private static let darkest = Akari.Color.LightMeter.darkest
  private static let brightest = Akari.Color.LightMeter.brightest

  /// Empties the counts, and puts the frame's number behind them.
  private static let clearBody = """
      if (GID < \(levels)u) counts[GID] = 0u;
      if (GID == \(levels)u) counts[GID] = uint(PARAMS.w);
    """

  /// Adds a pixel to the two levels its brightness falls between, so that light which changes slowly never jumps from one
  /// level to the next. Black pixels and broken ones are left out.
  private static let countBody = """
      IVEC2 pixel = IVEC2(GID) * PARAMS.z + PARAMS.z / 2;
      if (pixel.x >= PARAMS.x || pixel.y >= PARAMS.y) return;

      float light = dot(FETCH(pixel).rgb, VEC3(0.2126, 0.7152, 0.0722));
      if (!(light > exp2(float(\(darkest))) && light < 1e9)) return;

      float place = clamp((log2(light) - float(\(darkest))) / float(\(brightest - darkest)), 0.0, 1.0) * float(\(levels - 1));
      uint level = uint(place);
      uint share = uint((place - float(level)) * 16.0 + 0.5);
      ADD(level, 16u - share);
      ADD(min(level + 1u, \(levels - 1)u), share);
    """

  private static let clearGLSL = """
    #version 430
    layout(local_size_x = 64, local_size_y = 1, local_size_z = 1) in;
    layout(std430, binding = 0) buffer Counts { uint counts[]; };
    uniform ivec4 u_params;
    #define PARAMS u_params
    #define GID gl_GlobalInvocationID.x
    void main()
    {
      \(clearBody)
    }
    """

  private static let clearMSL = """
    #include <metal_stdlib>
    using namespace metal;
    struct U { int4 params; };
    #define PARAMS u.params
    #define GID gid
    kernel void compute_main(constant U& u [[buffer(0)]],
                             device uint* counts [[buffer(1)]],
                             uint gid [[thread_position_in_grid]])
    {
      \(clearBody)
    }
    """

  private static let countGLSL = """
    #version 430
    layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
    layout(std430, binding = 0) buffer Counts { uint counts[]; };
    layout(binding = 0) uniform sampler2D u_final;
    uniform ivec4 u_params;
    #define PARAMS u_params
    #define GID gl_GlobalInvocationID.xy
    #define IVEC2 ivec2
    #define VEC3 vec3
    #define FETCH(p) texelFetch(u_final, p, 0)
    #define ADD(i, n) atomicAdd(counts[i], n)
    void main()
    {
      \(countBody)
    }
    """

  private static let countMSL = """
    #include <metal_stdlib>
    using namespace metal;
    struct U { int4 params; };
    #define PARAMS u.params
    #define GID gid
    #define IVEC2 int2
    #define VEC3 float3
    #define FETCH(p) image.read(uint2(p))
    #define ADD(i, n) atomic_fetch_add_explicit(&counts[i], n, memory_order_relaxed)
    kernel void compute_main(constant U& u [[buffer(0)]],
                             device atomic_uint* counts [[buffer(1)]],
                             texture2d<float> image [[texture(0)]],
                             uint2 gid [[thread_position_in_grid]])
    {
      \(countBody)
    }
    """
}
