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
import HydraKit
import LabGL
#if canImport(MetalFX)
  import Metal
#endif

extension Akari.LabFXEngine
{
  /// When metalfx generates a frame between every two real ones.
  struct FrameGeneration
  {
    var isOn = false

    /// The real frames alone fall short of the target. It takes a clearly slower frame to start than to stop, so it
    /// never flickers on and off.
    var isNeeded = false

    /// How long the last frames took from one to the next, in seconds, and when the last one began.
    private var interval = 0.0
    private var lastFrame = 0.0

    /// A longer gap than this is a pause, not a frame.
    private static let longestFrame = 1.0

    /// Follows the pace that frames really come at, since a frame can wait on the cpu as well as the gpu.
    mutating func measure(isMoving: Bool) -> Double
    {
      let now = ProcessInfo.processInfo.systemUptime
      let elapsed = now - lastFrame
      lastFrame = now
      guard isMoving
      else
      {
        interval = 0
        return 0
      }

      if elapsed < Self.longestFrame { interval = interval == 0 ? elapsed : interval + (elapsed - interval) * 0.1 }
      return interval
    }

    static let startsOver = 1.4
    static let stopsUnder = 1.15
  }

  /// Decides whether this frame may be followed by a generated one.
  func configureFrameGeneration(settings: RenderSettings)
  {
    #if canImport(MetalFX)
      guard !isFinalRender else { return }

      let wasOn = frameGeneration.isOn
      frameGeneration.isOn = settings.generatesFrames && Akari.FrameGenerator.isSupported
      if wasOn, !frameGeneration.isOn { frameGenerator.release() }

      let pace = max(dynamicResolution.gpuTime, frameGeneration.measure(isMoving: isPlaying
          || storm.game.isRunning))
      let share = pace * Double(max(settings.targetFrameRate, 1))
      frameGeneration.isNeeded = share > (frameGeneration.isNeeded ? FrameGeneration.stopsUnder : FrameGeneration.startsOver)
    #endif
  }

  /// Generates the frame that is shown before the one just drawn, and returns its native texture. It is nil when the
  /// drawn frame is shown right away.
  func generateFrame(hgi: Pixar.HgiMetal) -> UInt64?
  {
    #if canImport(MetalFX)
      guard
        !isFinalRender,
        frameGeneration.isOn,
        frameGeneration.isNeeded,
        frameGenerator.layer != nil,
        isPlaying || storm.game.isRunning,

        // The depth and motion are only kept in the shape metalfx reads while it upscales too.
        upscaling.mode == .temporal,
        !upscaling.failed,
        temporal.projection[2, 3] < -0.5,
        let view = temporal.prevView,
        let presented = presentedTextures,
        let color = Self.metalTexture(presented.color),
        let depth = Self.metalTexture(upscaling.textures.depth),
        let motion = Self.metalTexture(upscaling.textures.velocity),
        let queue = hgi.GetQueue()
      else
      {
        if !isFinalRender { frameGenerator.rest() }
        return nil
      }

      let projection = temporal.projection
      let a = projection[2, 2]
      let b = projection[3, 2]
      var clip = Akari.Matrix4.reversedDepth(projection)
      for column in 0 ..< 4
      {
        clip.simd[column].y = -clip.simd[column].y
      }

      let far = abs(a + 1) > 1e-7 ? abs(b / (a + 1)) : .greatestFiniteMagnitude
      let frame = Akari.FrameGenerator.Frame(color: color,
                                             depth: depth,
                                             motion: motion,
                                             jitter: taaJitter,
                                             near: abs(b / (a - 1)),
                                             far: min(far, 1e7),
                                             fieldOfView: 2 * atan(1 / projection[1, 1]) * 180 / .pi,
                                             worldToView: view,
                                             viewToClip: clip,
                                             restarts: temporalReset)
      return frameGenerator.generate(before: frame, queue: queue)
        .map { UInt64(UInt(bitPattern: Unmanaged.passUnretained($0 as AnyObject).toOpaque())) }
    #else
      return nil
    #endif
  }

  #if canImport(MetalFX)
    static func metalTexture(_ texture: GLuint) -> (any MTLTexture)?
    {
      let native = texture == 0 ? 0 : lglGetTextureNativeHandle(texture)
      guard native != 0, let pointer = UnsafeRawPointer(bitPattern: UInt(native)) else { return nil }

      return Unmanaged<AnyObject>.fromOpaque(pointer).takeUnretainedValue() as? any MTLTexture
    }
  #endif
}
