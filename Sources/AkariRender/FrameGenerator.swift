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

#if canImport(MetalFX)

  import AkariCore
  import Foundation
  import Metal
  import MetalFX
  import QuartzCore

  extension Akari
  {
    /// Draws the frame that falls halfway between the last two, and shows the newer one half a frame after it.
    ///
    /// The viewport shows whatever texture it is handed as soon as it is drawn. While frames are generated it is handed
    /// the generated one, and the real frame waits here until the viewport has presented. Everything but the layer and
    /// the counts belongs to the frame queue.
    final class FrameGenerator: @unchecked Sendable
    {
      /// One real frame, with what metalfx needs to know about it.
      struct Frame
      {
        var color: MTLTexture
        var depth: MTLTexture
        var motion: MTLTexture
        var jitter: SIMD2<Float>
        var near: Float
        var far: Float

        /// The vertical field of view, in degrees.
        var fieldOfView: Float
        var worldToView: Akari.Matrix4

        /// The projection as the depth texture was drawn with, so it is reversed and upside down.
        var viewToClip: Akari.Matrix4

        /// Nothing of the frame before this one carries over, as after a cut.
        var restarts: Bool
      }

      private struct Key: Equatable
      {
        var input: SIMD2<Int>
        var output: SIMD2<Int>
        var color: MTLPixelFormat
        var depth: MTLPixelFormat
        var motion: MTLPixelFormat
      }

      /// The interpolators of the last few sizes, newest last, since dynamic resolution steps between them. They are
      /// plain objects because the protocol only exists from macOS 26 on.
      private var interpolators: [(key: Key, interpolator: AnyObject)] = []
      private static let keptInterpolators = 4

      /// The last two real frames, which are drawn over in turn.
      private var colors: [MTLTexture] = []
      private var newest = 0
      private var generated: MTLTexture?

      /// Whether the older of `colors` is the frame right before this one.
      private var follows = false

      /// The real frame that is shown after the generated one, and how long after.
      private var held: (texture: MTLTexture, queue: MTLCommandQueue, delay: CFTimeInterval)?

      /// Half the time a 60 hz display takes to refresh.
      private static let halfRefresh: CFTimeInterval = 1.0 / 120

      private var lastFrameAt: CFTimeInterval = 0
      private var interval: CFTimeInterval = 0

      /// Metalfx refused to make an interpolator, so this stays off.
      private(set) var failed = false

      private var pipeline: (format: MTLPixelFormat, state: MTLRenderPipelineState)?

      /// What became of the real frames since the counts were last taken.
      struct Counts
      {
        var shown = 0
        var restarted = 0
        var stalled = 0
        var withoutDrawable = 0
        var dropped = 0

        var summary: String
        {
          "shown \(shown), restarted \(restarted), stalled \(stalled), no drawable \(withoutDrawable), dropped \(dropped)"
        }
      }

      /// A frame this many times slower than the ones before it is a stall.
      private static let stallFactor = 3.0

      /// No frame quicker than this is a stall, and every frame slower than the longest is one.
      private static let shortestStall: CFTimeInterval = 0.25
      private static let longestFrame: CFTimeInterval = 1

      private let lock = NSLock()
      private var _layer: CAMetalLayer?
      private var counts = Counts()

      /// The layer the viewport draws to. Without one, nothing is generated.
      var layer: CAMetalLayer?
      {
        get { lock.withLock { _layer } }
        set { lock.withLock { _layer = newValue } }
      }

      static let isSupported: Bool =
      {
        guard #available(macOS 26.0, iOS 26.0, *), let device = MTLCreateSystemDefaultDevice() else { return false }

        return MTLFXFrameInterpolatorDescriptor.supportsDevice(device)
      }()

      /// Returns what became of the frames since the last call. The display drops every frame of a window that is covered.
      func takeCounts() -> Counts
      {
        lock.withLock
        {
          defer { counts = Counts() }
          return counts
        }
      }

      private func count(_ outcome: WritableKeyPath<Counts, Int>)
      {
        lock.withLock { counts[keyPath: outcome] += 1 }
      }

      /// Skips a frame. The next one has nothing before it to generate from.
      func rest()
      {
        held = nil
        follows = false
      }

      /// Lets go of the textures and interpolators.
      func release()
      {
        rest()
        colors = []
        generated = nil
        interpolators = []
      }

      /// Generates the frame between the one before and `frame`, and holds `frame` until `showHeld`. Returns nil when
      /// there is nothing to show before `frame`, which is then shown as usual.
      func generate(before frame: Frame,
                    queue: MTLCommandQueue) -> MTLTexture?
      {
        held = nil
        guard #available(macOS 26.0, iOS 26.0, *), !failed else { return nil }

        let now = CACurrentMediaTime()
        let elapsed = now - lastFrameAt
        lastFrameAt = now

        // A stall is not the pace the frames come at, and what moved during it is too far apart to meet halfway. A heavy
        // scene is slow on every frame, so a stall is told by the pace around it.
        let stalled = elapsed > min(max(interval * Self.stallFactor, Self.shortestStall), Self.longestFrame)
        if !stalled { interval = interval == 0 ? elapsed : interval + (elapsed - interval) * 0.2 }

        guard
          let interpolator = interpolator(for: frame, device: queue.device),
          prepareTextures(for: frame,
                          interpolator: interpolator,
                          device: queue.device),
          let generated,
          let commands = queue.makeCommandBuffer(),
          let copy = commands.makeBlitCommandEncoder()
        else
        {
          rest()
          return nil
        }

        commands.label = "akari frame generation"

        let previous = newest
        newest = 1 - newest
        copy.copy(from: frame.color, to: colors[newest])
        copy.endEncoding()

        let restarts = !follows
          || frame.restarts
          || stalled
        follows = true

        interpolator.colorTexture = colors[newest]
        interpolator.prevColorTexture = colors[restarts ? newest : previous]
        interpolator.depthTexture = frame.depth
        interpolator.motionTexture = frame.motion
        interpolator.outputTexture = generated
        interpolator.motionVectorScaleX = Float(frame.motion.width)
        interpolator.motionVectorScaleY = Float(frame.motion.height)
        interpolator.jitterOffsetX = frame.jitter.x
        interpolator.jitterOffsetY = frame.jitter.y
        interpolator.deltaTime = Float(interval)
        interpolator.nearPlane = frame.near
        interpolator.farPlane = frame.far
        interpolator.fieldOfView = frame.fieldOfView
        interpolator.aspectRatio = Float(frame.color.width) / Float(max(frame.color.height, 1))
        interpolator.isDepthReversed = true
        interpolator.shouldResetHistory = restarts
        if #available(macOS 27.0, iOS 27.0, *)
        {
          interpolator.worldToViewMatrix = .init(columns: frame.worldToView.simd.columns)
          interpolator.viewToClipMatrix = .init(columns: frame.viewToClip.simd.columns)
        }

        interpolator.encode(commandBuffer: commands)
        commands.commit()

        guard !restarts
        else
        {
          count(stalled ? \.stalled : \.restarted)
          return nil
        }

        // The display shows a frame at the first refresh after its wait, so the wait ends half a refresh early to land on
        // the one nearest to halfway.
        held = (colors[newest], queue, max(interval / 2 - Self.halfRefresh, 0))
        return generated
      }

      /// Shows the real frame that `generate` held, half a frame after the generated one.
      func showHeld()
      {
        guard let held else { return }

        self.held = nil
        guard
          let layer,
          let drawable = layer.nextDrawable(),
          let state = pipelineState(for: drawable.texture.pixelFormat, device: held.queue.device),
          let commands = held.queue.makeCommandBuffer()
        else
        {
          count(\.withoutDrawable)
          return
        }

        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return }

        encoder.setRenderPipelineState(state)
        encoder.setFragmentTexture(held.texture, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()

        drawable.addPresentedHandler
        { [weak self] shown in
          self?.count(shown.presentedTime > 0 ? \.shown : \.dropped)
        }

        #if targetEnvironment(simulator)
          commands.present(drawable)
        #else
          commands.present(drawable, afterMinimumDuration: held.delay)
        #endif
        commands.commit()
      }

      @available(macOS 26.0, iOS 26.0, *)
      private func interpolator(for frame: Frame,
                                device: MTLDevice) -> (any MTLFXFrameInterpolator)?
      {
        let key = Key(input: SIMD2(frame.motion.width, frame.motion.height),
                      output: SIMD2(frame.color.width, frame.color.height),
                      color: frame.color.pixelFormat,
                      depth: frame.depth.pixelFormat,
                      motion: frame.motion.pixelFormat)
        if let index = interpolators.firstIndex(where: { $0.key == key })
        {
          // One that sat out a few frames remembers a frame long gone.
          if index != interpolators.count - 1
          {
            interpolators.append(interpolators.remove(at: index))
            follows = false
          }
          return interpolators.last?.interpolator as? any MTLFXFrameInterpolator
        }

        let descriptor = MTLFXFrameInterpolatorDescriptor()
        descriptor.colorTextureFormat = key.color
        descriptor.outputTextureFormat = key.color
        descriptor.depthTextureFormat = key.depth
        descriptor.motionTextureFormat = key.motion
        descriptor.inputWidth = key.input.x
        descriptor.inputHeight = key.input.y
        descriptor.outputWidth = key.output.x
        descriptor.outputHeight = key.output.y

        guard let made = descriptor.makeFrameInterpolator(device: device)
        else
        {
          failed = true
          Log.error("frame generation", "metalfx could not make a frame interpolator")
          return nil
        }

        guard
          frame.depth.usage.isSuperset(of: made.depthTextureUsage),
          frame.motion.usage.isSuperset(of: made.motionTextureUsage)
        else
        {
          failed = true
          Log.error("frame generation", "the depth or motion texture can't be read by the frame interpolator")
          return nil
        }

        follows = false
        if interpolators.count >= Self.keptInterpolators { interpolators.removeFirst() }
        interpolators.append((key, made))
        return made
      }

      /// Makes the textures again when the frame's size or format changed.
      @available(macOS 26.0, iOS 26.0, *)
      private func prepareTextures(for frame: Frame,
                                   interpolator: any MTLFXFrameInterpolator,
                                   device: MTLDevice) -> Bool
      {
        if let kept = generated,
           colors.count == 2,
           kept.width == frame.color.width,
           kept.height == frame.color.height,
           kept.pixelFormat == frame.color.pixelFormat
        {
          return true
        }

        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: frame.color.pixelFormat,
                                                                  width: frame.color.width,
                                                                  height: frame.color.height,
                                                                  mipmapped: false)
        descriptor.storageMode = .private
        descriptor.usage = interpolator.colorTextureUsage.union(.shaderRead)
        colors = (0 ..< 2).compactMap { _ in device.makeTexture(descriptor: descriptor) }

        // Hydra draws its own passes over whatever texture it is handed.
        descriptor.usage = interpolator.outputTextureUsage.union([.shaderRead, .renderTarget])
        generated = device.makeTexture(descriptor: descriptor)
        follows = false
        return colors.count == 2 && generated != nil
      }

      private func pipelineState(for format: MTLPixelFormat,
                                 device: MTLDevice) -> MTLRenderPipelineState?
      {
        if let pipeline, pipeline.format == format { return pipeline.state }

        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.colorAttachments[0].pixelFormat = format
        do
        {
          let library = try device.makeLibrary(source: Self.shader, options: nil)
          descriptor.vertexFunction = library.makeFunction(name: "showVertex")
          descriptor.fragmentFunction = library.makeFunction(name: "showFragment")
          let state = try device.makeRenderPipelineState(descriptor: descriptor)
          pipeline = (format, state)
          return state
        }
        catch
        {
          failed = true
          Log.error("frame generation", "\(error)")
          return nil
        }
      }

      /// Encodes to srgb exactly as hydra's color correction does, since every other frame on screen goes through that.
      /// The rows run upward, so the first one is shown at the bottom.
      private static let shader = """
        #include <metal_stdlib>
        using namespace metal;

        struct Corner
        {
          float4 position [[position]];
          float2 uv;
        };

        vertex Corner showVertex(uint id [[vertex_id]])
        {
          float2 uv = float2((id << 1) & 2, id & 2);
          return { float4(uv * 2.0 - 1.0, 0.0, 1.0), uv };
        }

        fragment half4 showFragment(Corner in [[stage_in]], texture2d<float> image [[texture(0)]])
        {
          constexpr sampler nearestTexel(address::clamp_to_edge);
          float4 color = image.sample(nearestTexel, in.uv);
          float3 encoded = mix(color.rgb * 12.92,
                               1.055 * pow(color.rgb, float3(1.0 / 2.4)) - 0.055,
                               step(0.0031308, color.rgb));
          return half4(half3(encoded), half(color.a));
        }
        """
    }
  }

#endif
