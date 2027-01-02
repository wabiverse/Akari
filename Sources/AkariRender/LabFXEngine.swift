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

public extension Akari
{
  /// Drives the labgl and labfx graph. It is owned by `RenderEngine`, and passes reach it through `FrameContext`.
  final class LabFXEngine
  {
    public typealias LabGLWindowHandle = OpaquePointer
    public typealias LabGLCaptureBuffer = OpaquePointer
    public typealias LabFXGraph = UnsafeMutablePointer<lab.fx.Graph>

    /// The engine whose loaded scene this one looks at with a camera of its own. It is nil for an engine that loads its
    /// scene itself.
    let source: LabFXEngine?

    var windowHandle: LabGLWindowHandle?
    /// The parsed labfx tree of the deferred graph.
    private var graph: LabFXGraph?
    /// The scene geometry's static and dynamic captures.
    var geometry = SceneGeometry()
    /// The labfx runtime driving the graph.
    var runtime = lab.fx.Runtime()
    var sizes = FrameSizes()

    /// Every pass up to the resolve renders at this fraction of the target, and taa upsamples the rest.
    public internal(set) var renderScale: Float = 1
    /// Metalfx upscales to this fraction of the target before the downsample pass. It is 1 when metalfx is off.
    public internal(set) var supersampleScale: Float = 1
    var dynamicResolution = DynamicResolution()
    /// The view, the scene and the target have held still long enough to refine at full resolution.
    public var viewStill = false
    /// The scene's sheet of water, shaded as a plane, and the meshes it came from.
    var water: WaterPlane?
    var waterKeys: Set<UInt64> = []
    var waterSheets: [UInt64: WaterSheet] = [:]
    /// The world bounds of meshes wide enough to be a sea floor, as x and the other ground axis, then up.
    var waterBeds: [UInt64: (lo: SIMD3<Float>, hi: SIMD3<Float>)] = [:]
    /// The temporal history starts over this frame.
    var temporalReset: Bool
    {
      temporal.reset
    }

    /// This frame's projection jitter, in g-buffer pixels.
    public var taaJitter = SIMD2<Float>(repeating: 0)

    /// Where on a glass light this final render sample traces from. It is nil in the viewport.
    public var causticLightSample: (point: SIMD2<Float>, spread: Float)?

    /// How many points of each glass light the viewport traces from. A value of 0 only uses the center.
    public var viewportCausticSamples = 0

    /// Counts every change to a frame besides the camera, so a still view starts over after an edit.
    public var sceneEdits: UInt64 = 0
    /// The view this frame's gbuffer is drawn with.
    var frameView: Akari.Matrix4?
    /// The view the gbuffer on hand was drawn with. The next frame reads its positions back to world space with it.
    var gbufferView: Akari.Matrix4?
    var lastSceneRevisions: [UInt64] = []
    /// The scene edits of `source` that this view has drawn.
    var seenSourceEdits: UInt64 = 0
    /// The frame of the timeline the stage was last read at.
    var worldTime = 0.0
    /// Whether everything on the gpu was let go, after which nothing draws anymore.
    private(set) var isTornDown = false

    // Buffers at the g-buffer's size, and at half of it.

    /// The back layer sits beside the gbuffer, and the reflection trace that reads it runs at the gbuffer's size.
    private static let renderBuffers: [Buffer] = [
      .gbuffer,
      .backGbuffer,
      .color,
      .transparentAccum,
      .transparentResolved,
      .upscaleInput,
      .upscaleGuides,
      .waterCaustic,
      .sunShadowRaw,
      .sunShadowAccum,
      .sunShadowHistory,
      .sunShadowBlur,
      .sunShadowSoft,
      .skyOpen,
      .glassFront,
      .glassBack,
      .glassBehindFront,
      .glassBehindBack,
      .transparentBehind,
    ]

    /// The traces whose results are read back through a blur run at half size, since finer detail would be lost in the
    /// blur anyway.
    private static let halfRenderBuffers: [Buffer] = [
      .ssgiPrep,
      .ssgiPyramid,
      .ssgi,
      .ssgiAccum,
      .ssgiHistory,
      .pointShadowRaw,
      .pointShadowBlur,
      .pointShadow,
      .fogSimHalf,
      .volumeScatter,
      .volumeIntegrated,
    ]

    /// The buffers of the reflections traced on screen.
    private static let reflectionBuffers: [Buffer] = [
      .ssr,
      .ssrResolve,
      .ssrAccum,
      .ssrHistory,
    ]

    /// Pins the scene buffers to `renderScale` of `width` by `height`, for the next build or resize.
    private func stageRenderSize(width: Int,
                                 height: Int)
    {
      sizes.stagedRenderScale = renderScale
      sizes.stagedSupersampleScale = supersampleScale
      sizes.stagedFinalRender = isFinalRender
      sizes.render.width = max(Int(Float(width) * renderScale), 1)
      sizes.render.height = max(Int(Float(height) * renderScale), 1)
      for buffer in Self.renderBuffers
      {
        runtime.stageBufferSize(buffer,
                                width: Int32(sizes.render.width),
                                height: Int32(sizes.render.height))
      }

      // This is half the target at most, but never coarser than the gbuffer, since coarser buffers left the reflection
      // and gi traces too coarse to find hits.
      sizes.half.width = max(min(sizes.render.width, width / 2), 1)
      sizes.half.height = max(min(sizes.render.height, height / 2), 1)
      for buffer in Self.halfRenderBuffers
      {
        runtime.stageBufferSize(buffer,
                                width: Int32(sizes.half.width),
                                height: Int32(sizes.half.height))
      }

      // A polished surface mirrors sharp detail that half the pixels only blur, and a render has the time to trace it.
      sizes.reflections = isFinalRender ? sizes.render : sizes.half
      for buffer in Self.reflectionBuffers
      {
        runtime.stageBufferSize(buffer,
                                width: Int32(sizes.reflections.width),
                                height: Int32(sizes.reflections.height))
      }

      // The fog simulation reads its half buffer at exactly every other gbuffer pixel.
      runtime.stageBufferSize(.fogSimHalf,
                              width: Int32(max(sizes.render.width / 2, 1)),
                              height: Int32(max(sizes.render.height / 2, 1)))

      stageMotionBlurSize(width: width, height: height)
      sizes.supersample.width = supersampleScale > 1 ? Int(Float(width) * supersampleScale) : 1
      sizes.supersample.height = supersampleScale > 1 ? Int(Float(height) * supersampleScale) : 1
      runtime.stageBufferSize(.supersample,
                              width: Int32(sizes.supersample.width),
                              height: Int32(sizes.supersample.height))
    }

    /// The cached scene revision, which skips the capture when the geometry is unchanged.
    var lastGeometryRevision: UInt64 = 0
    /// The scene these caches were filled from. A replaced stage brings a new scene, so everything keyed to the old one
    /// has to go.
    var lastSceneId: UInt64 = 0

    let materialAtlas: Akari.MaterialAtlas
    let shadowAtlas = Akari.ShadowAtlas()

    /// The world bounds of the last recorded geometry.
    var sceneBounds: (min: SIMD3<Float>, max: SIMD3<Float>)?
    var temporal = Temporal()
    var ssgi = ScreenSpaceGI()
    var ssr = ScreenSpaceReflections()
    var volumetrics = Volumetrics()
    public let fogSim = Akari.FogSim()
    var atmosphere = Atmosphere()
    var motionBlur = MotionBlur()
    var post = Post()
    var exposure = AutoExposure()
    var volumes = Volumes()
    var styles = Styles()
    var primBoxes = PrimBoxes()
    var transparency = Transparency()
    var outline = Outline()
    /// The froxel depth reduction and column integration.
    let froxelVolume = Akari.FroxelVolume()
    let glassMaps = GlassMaps()
    let glassCaustics = GlassCaustics()
    let glassStore = GlassStore()
    let causticStore = CausticStore()
    let waterCaustics = WaterCaustics()
    let ocean = Ocean()
    /// Whether the open sea's waves are on, how steep they are, and their slope variance, as the water shaders read it.
    var oceanState = SIMD4<Float>.zero
    /// Which resolve shader the pass runs: the full one, or one with the water or atmosphere code left out.
    var resolveVariant = Akari.RenderGraph.DeferredShadeShader.Variant.full

    static let mainShadowLights = 4
    /// The local lights a frame shades, as many as the threads of a light tile.
    static let maxPointLights = 256

    var pointLights = PointLights()

    var upscaling = Upscale()

    #if canImport(MetalFX)
      let frameGenerator = Akari.FrameGenerator()
    #endif

    /// Whether the settings ask for generated frames, and whether the game is slow enough to need them.
    var frameGeneration = FrameGeneration()

    var environment = Environment()
    /// The lightning in the sky.
    var storm: Storm

    var probes = Probes()

    var shadows = Shadows()

    /// The volume and sphere light probes baked from the scene capture.
    let lightProbes: Akari.LightProbes
    let ptex = Akari.PtexStream()

    /// True when the opened stage is z up.
    public internal(set) var stageIsZUp = false
    /// The opened usd stage's metersPerUnit.
    public internal(set) var stageMetersPerUnit: Float = 1

    /// The agx look tables, uploaded the first time each is used.
    var agxLooks: [Akari.Color.Look: GLuint] = [:]

    /// The textures the last drawn frame handed to the aovs. A frame that reuses it hands them over again.
    var presentedTextures: PresentedTextures?

    /// The last tonemap operator given to the tonemap pass.
    var lastTonemap = GLenum(0)

    /// The viewport reads big files, like a volume's density, off the render thread instead of waiting.
    public var loadsInBackground = false
    /// The viewport is playing, so a probe bake goes a little each frame instead of all at once.
    public var isPlaying = false
    /// The timeline frame that playback shows next.
    public var playbackFrame = 0
    /// A final render uses the full environment bake path even if viewport playback is active.
    var isFinalRender = false
    /// The view draws the meshes' edges alone.
    var isWireframe = false
    /// Whether the last gbuffer was a wireframe, so the next one knows to stop looking up edges.
    var drewWireframe = false
    /// When another viewport last drew this engine's meshes as a wireframe.
    var wireframeAsked = Date.distantPast
    /// A prim is being transformed, so the light probes hold their last bake until the edit ends.
    public var isEditing = false
    /// The stage's dome light, used in place of the procedural sky.
    var dome: Dome?
    /// Called once per stage sun with the sun height and sun angle that put the sun where the stage authored it.
    public var onAuthoredSun: ((Float, Float) -> Void)?
    /// This is set by `reloadTextures()` from the main actor, and taken by the next sync.
    var forceDomeReload: Bool
    {
      get { reloadState.pointee.force }
      set { reloadState.pointee.force = newValue }
    }

    /// This is set by `reloadTextures()` until the next sync rereads them.
    public internal(set) var reloadPending: Bool
    {
      get { reloadState.pointee.pending }
      set { reloadState.pointee.pending = newValue }
    }

    /// How far a reload has come, from 0 to 1, written as the dome decodes.
    public var reloadProgress: Float
    {
      get { reloadState.pointee.progress }
      set { reloadState.pointee.progress = newValue }
    }

    /// The heap storage the image loader writes into while the main actor reads it.
    let reloadState: UnsafeMutablePointer<(pending: Bool, force: Bool, progress: Float)> =
    {
      let state = UnsafeMutablePointer<(pending: Bool, force: Bool, progress: Float)>.allocate(capacity: 1)
      state.initialize(to: (false, false, 0))
      return state
    }()

    /// The last sunHeight value, used to determine whether the ibl needs rebaking.
    var lastSunHeight: Float = 0
    {
      didSet
      {
        // Prevent redundant state changes.
        guard oldValue != lastSunHeight else { return }

        environment.skyNeedsUpdate = true
        if !isPlaying
          || isFinalRender
          || sunBakeDistance(height: lastSunHeight,
                             azimuth: lastSunAzimuth) >= Self.interactiveSunBakeThreshold
        {
          environment.iblNeedsBake = true
        }
      }
    }

    /// The last sun azimuth the sky cubemap was drawn with. Turning the sun bakes it again too.
    var lastSunAzimuth: Float = 0
    {
      didSet
      {
        guard oldValue != lastSunAzimuth else { return }

        environment.skyNeedsUpdate = true
        if !isPlaying
          || isFinalRender
          || sunBakeDistance(height: lastSunHeight,
                             azimuth: lastSunAzimuth) >= Self.interactiveSunBakeThreshold
        {
          environment.iblNeedsBake = true
        }
      }
    }

    struct Temporal
    {
      /// The unjittered view projection the last temporal resolve ran with.
      var prevViewProjection: Matrix4?
      var thisFrame = false
      /// The frames of history behind the current pixel.
      var samples = 0
      /// This frame starts the history over.
      var reset = true
      /// The next frame starts the accumulation over, keeping the last camera for motion.
      var restart = false
      var cuts = CutDetector()
      /// The unjittered view the last temporal resolve ran with, used to tell a cut in an animation from a move.
      var prevView: Matrix4?
      /// The unjittered projection this frame is drawn with.
      var projection = Matrix4.identity
      var lastFrame = 0.0
      /// The frames since the history last started over. The first of them average evenly, so a cut settles instead of
      /// holding its first noisy frame.
      var sinceReset = 0
      /// The scene edit count the last temporal resolve saw, so animation shortens the history like a moving camera
      /// does.
      var sceneEdits: UInt64 = 0
    }

    /// The seconds of history a moving view keeps, so a slow frame doesn't trail further behind.
    static let movingHistorySeconds = 0.15
    /// The frames after a restart that blend as an even average. By then the usual share of a tenth takes over.
    static let settleFrames = 10

    struct ScreenSpaceGI
    {
      var thisFrame = false
      var passesActive = true
      var needsReset = true
    }

    struct ScreenSpaceReflections
    {
      var thisFrame = false
      var passesActive = true
      var needsReset = true
    }

    static let ssgiPassNames: [Pass] = [
      .ssgiPrep,
      .ssgiPyramid,
      .ssgi,
      .ssgiTemporal,
      .ssgiHistory,
    ]

    static let ssrPassNames: [Pass] = [
      .hiz,
      .ssr,
      .ssrResolve,
      .ssrTemporal,
      .ssrHistory,
    ]

    /// The faces turned away from the eye that screen space reflections trace behind, drawn right after the gbuffer.
    static let backLayerPassNames: [Pass] = [
      .geometryBack,
      .geometryInstancedBack,
      .geometryDynamicBack,
    ]

    static let gbufferPassNames: [Pass] = [
      .clearGbuffer,
      .geometry,
      .geometryInstanced,
      .geometryDynamic,
    ]

    /// Makes an engine that loads the scene hydra hands it, or one that looks at the scene `source` has loaded. The
    /// second one shares the meshes, the materials and the light probes, and only keeps its own picture.
    init(viewing source: LabFXEngine? = nil)
    {
      self.source = source
      materialAtlas = source?.materialAtlas ?? Akari.MaterialAtlas()
      lightProbes = source?.lightProbes ?? Akari.LightProbes()
      storm = Storm(game: source?.storm.game ?? Storm.Game())
      _ = Self.cleansOnce
    }

    /// Clears what Metal left behind in earlier runs, once for the app and away from the render thread.
    private static let cleansOnce: Void =
    {
      #if os(macOS)
        DispatchQueue.global(qos: .utility).async { Akari.CacheFolder.pruneMetalScratch() }
      #endif
    }()

    deinit
    {
      teardown()
    }

    /// Recompiles a graph shader's passes whenever a signed edit of its source reloads, swapping it into the parsed
    /// graph.
    private func watchGraphShaders()
    {
      guard Akari.ShaderSource.isWatching, let graph else { return }
      for index in 0 ..< graph.pointee.shaders.size()
      {
        let name = String(graph.pointee.shaders[index].name)
        for stage in [
          Akari.RenderGraph.Stage.Kind.vertex,
          .fragment,
        ]
        {
          Akari.ShaderSource.watch("\(name).\(stage.rawValue)")
          { [weak self] source in
            guard let self, let graph = self.graph else { return .gone }
            if stage == .vertex { graph.pointee.shaders[index].vsh_msl = std.string(source) }
            else { graph.pointee.shaders[index].fsh_msl = std.string(source) }

            // Overriding a pass's shader with its own and back again drops its compiled program, which the next render
            // rebuilds.
            for pass in 0 ..< graph.pointee.passes.size() where String(graph.pointee.passes[pass].shader) == name
            {
              let passName = String(graph.pointee.passes[pass].name)
              self.runtime.setPassShader(passName, name)
              self.runtime.setPassShader(passName, nil)
            }

            // The resolve pass swaps back to its leaner variant next frame, built from whichever source just changed.
            runtime.setPassShader(Pass.resolve.rawValue, nil)
            resolveVariant = .full
            return .swapped
          }
        }
      }
    }

    public func beginFrame(width: Int,
                           height: Int,
                           hgi: Pixar.HgiMetal)
    {
      guard width > 0, height > 0 else { return }
      ensureEngine(width: width,
                   height: height,
                   hgi: hgi)
      guard let windowHandle else { return }

      // The deformed draws replay unculled until this frame's camera culls them.
      geometry.dynamicCulled = false
      geometry.dynamicGlassCulled = false
      Akari.ShaderSource.poll()

      if width != sizes.target.width || height != sizes.target.height
      {
        labgl.resize(windowHandle,
                     width: Int32(width),
                     height: Int32(height))
        stageRenderSize(width: width, height: height)
        runtime.resize(rootWidth: Int32(width), rootHeight: Int32(height))

        // A buffer rebuild wipes the baked ibl, so the ibl passes run again next frame to rebake it.
        environment.iblNeedsBake = true
        environment.dfgNeedsBake = true

        // Playback splits a bake over two frames, and a rebuild between them wipes the filtered environment the first
        // one drew, so the split bake starts over instead of finishing with only the irradiance.
        environment.playbackBakePhase = .idle
        volumes.bakedShadow = []
        temporal.prevViewProjection = nil
        volumetrics.previousViewProjection = nil
        ssgi.needsReset = true
        ssr.needsReset = true
        shadows.sunBuffersFresh = true
        forgetGlassViews()
        sizes.target.width = width
        sizes.target.height = height
      }
      else if renderScale != sizes.stagedRenderScale
        || supersampleScale != sizes.stagedSupersampleScale
        || isFinalRender != sizes.stagedFinalRender
      {
        // Only the scene buffers change size, while the baked ibl and the rest stay.
        stageRenderSize(width: width, height: height)
        for buffer in Self.renderBuffers + Self.halfRenderBuffers + Self.reflectionBuffers + [.supersample]
        {
          runtime.rebuildBuffer(buffer)
        }

        temporal.prevViewProjection = nil
        volumetrics.previousViewProjection = nil
        ssgi.needsReset = true
        ssr.needsReset = true
        shadows.sunBuffersFresh = true

        // The glass maps and caustic tiles live in the light space atlases, which keep their size, so only the screen
        // sized glass views are traced again.
        transparency.glassViewKey = 0
      }

      if environment.iblNeedsBake || environment.skyNeedsUpdate { setIBLPasses(active: true) }

      if !temporal.thisFrame { temporal.prevViewProjection = nil }
      temporal.thisFrame = false
      setVector(.taa, SIMD4(0, 1, 1, 0))
      setVector(.renderScale, SIMD4(Float(sizes.render.width) / Float(width),
                                    Float(sizes.render.height) / Float(height),
                                    0,
                                    0))
      setVector(.supersampleScale, SIMD4(Float(sizes.supersample.width) / Float(width),
                                         Float(sizes.supersample.height) / Float(height),
                                         0,
                                         0))
      setVector(.halfScale, SIMD4(Float(sizes.render.width) / Float(sizes.half.width),
                                  Float(sizes.render.height) / Float(sizes.half.height),
                                  Float(sizes.render.width) / Float(sizes.reflections.width),
                                  Float(sizes.render.height) / Float(sizes.reflections.height)))

      ssgi.thisFrame = false
      setVector(.ssgi, SIMD4(0, 0, 0, 0))
      setVector(.skyMaps, SIMD4(0, 0, 0, 0))
      setFloat(.probeStandIn, 0)
      setVector(.horizonScan, SIMD4(0, 0, 0, 0))

      ssr.thisFrame = false
      setVector(.ssr, SIMD4(0, 0, 0, 0))

      setVector(.probeGridMin, SIMD4(0, 0, 0, 0))
      setVector(.probeGridMax, SIMD4(0, 0, 0, 0))

      volumetrics.thisFrame = false
      volumetrics.froxels = nil

      gl.clearDepth(0)
      labgl.beginFrame(windowHandle)
    }

    /// Draws to this engine's labgl targets from here on, since a process can hold another engine's targets too.
    public func makeCurrent()
    {
      if let windowHandle { labgl.makeCurrent(windowHandle) }
    }

    private func ensureEngine(width: Int,
                              height: Int,
                              hgi: Pixar.HgiMetal)
    {
      guard windowHandle == nil else { return }

      // A headless attach, on hydra's queue so the aov handoff stays ordered.
      let queue = Unmanaged.passUnretained(hgi.GetQueue() as AnyObject).toOpaque()
      guard let handle = labgl.attachOffscreen(width: Int32(width),
                                               height: Int32(height),
                                               commandQueue: queue)
      else
      {
        Log.error("labgl", "labgl_attachOffscreen failed")
        return
      }

      windowHandle = handle

      // Build the deferred graph once from its swift declaration.
      let graphSource = Akari.RenderGraph.deferred.labfx
      guard let parsed = lab.fx.parse(graphSource, length: graphSource.utf8.count)
      else
      {
        Log.error("labgl", "labfx parse failed")
        return
      }

      graph = parsed

      stageRenderSize(width: width, height: height)
      // The Tony McMapface table is looked up in here the first time that view is used.
      runtime.setAssetRoot(Bundle.akari.resourcePath ?? Bundle.akari.bundlePath)

      guard runtime.build(parsed,
                          rootWidth: Int32(width),
                          rootHeight: Int32(height))
      else
      {
        Log.error("labgl", "labfx runtime build failed")
        return
      }

      watchGraphShaders()

      // The roughness reached at the prefilter's last mip.
      setFloat(.roughnessScale, 1.0)

      attachVolumetrics()
      attachGlassMaps()
      attachGlassCaustics()
      attachGlassStore()
      attachWaterCaustics()

      // Compiles in the background, and each pass waits only on what it uses.
      lightProbes.precompileShaders()
      froxelVolume.precompileShaders()
      shadowAtlas.precompileShaders()
      glassMaps.precompileShaders()
      glassCaustics.precompileShaders()
      glassStore.precompileShaders()
      causticStore.precompileShaders()
      waterCaustics.precompileShaders()
      ocean.precompileShaders()

      // The capture buffers the geometry passes replay each frame.
      attachGeometryPasses()
      guard ownsScene ? createCaptures() : true, createOutlineCapture()
      else
      {
        Log.error("labgl", "labgl_captureCreate failed")
        return
      }

      sizes.target.width = width
      sizes.target.height = height
    }

    func teardown()
    {
      guard !isTornDown else { return }

      isTornDown = true
      makeCurrent()
      shadowAtlas.release()
      froxelVolume.release()
      glassMaps.release()
      glassCaustics.release()
      glassStore.release()
      causticStore.release()
      waterCaustics.release()
      ocean.release()
      if transparency.glassLights != 0 { gl.deleteTextures(count: 1, textures: &transparency.glassLights) }
      transparency.glassLights = 0
      transparency.glassPassesActive = [:]
      if ownsScene { lightProbes.release() }
      releaseOutline()
      releaseAutoExposure()
      #if canImport(MetalFX)
        frameGenerator.release()
      #endif

      gl.shaderCacheFlush()

      runtime.destroy()
      if ownsScene { destroyCaptures() }
      else { releaseVisibleTriangles() }
      if let graph
      {
        lab.fx.free(graph)
        self.graph = nil
      }

      if let windowHandle
      {
        labgl.destroyWindow(windowHandle)
        self.windowHandle = nil
      }
    }
  }
}
