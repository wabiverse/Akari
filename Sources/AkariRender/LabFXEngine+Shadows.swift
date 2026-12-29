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
import LabGL
import OpenUSDKit

public extension Akari.LabFXEngine
{
  /// The shadow atlas as the deferred pass sees it, and the casters it draws.
  struct Shadows
  {
    var boundAtlas: GLuint = 0

    /// The shadow casters of the static and instanced batches and of the deformed ones, read in place from the batches.
    var staticCasters: [Akari.ShadowAtlas.Casters] = []
    var dynamicCasters: [Akari.ShadowAtlas.Casters] = []

    /// This is set once the atlas has tiles the deferred pass can sample.
    var ready = false

    /// Whether the sun pages were drawn toward the shadow sun this frame. The viewport's sun glides toward the animated
    /// one while paused and lands on each frame's sun during playback, and final renders use the sun at their own time
    /// instead.
    var tracesShadowSun = false

    /// How many of the sun's levels the atlas drew. The glass caustics land their sun rays on these levels.
    var sunLevels = 0

    /// Whether the screen space sun shadow passes run. They are off while the sun gives no light, since the resolve
    /// multiplies their result by the sun's color and nothing else reads it.
    var sunPassesActive = true

    /// The sun shadow buffers were just built and hold nothing yet, so the passes run once to fill them, even under a
    /// dark sun.
    var sunBuffersFresh = true

    /// Where each shadowed light's pages are drawn from, in slot order.
    var heldLights: [SIMD3<Float>] = []
  }

  /// The share of its own radius a light can shiver by in a game or during playback before its shadows and its bounce
  /// follow it.
  static let shiverShare: Float = 0.5

  /// The shadowed lights as their pages are drawn. A flame that shivers in place keeps its shadows where they are, so
  /// they aren't drawn again on every frame. Still views and final renders draw them exactly.
  private func lightsForShadows(holdsShiver: Bool) -> [Akari.Lux.PointLight]
  {
    let lights = pointLights.shadowed
    let last = shadows.heldLights
    var held = lights
    if holdsShiver
    {
      for (slot, light) in lights.enumerated() where slot < last.count
      {
        let offset = light.position - last[slot]
        let slack = light.radius * Self.shiverShare
        if (offset * offset).sum() <= slack * slack { held[slot].position = last[slot] }
      }
    }

    shadows.heldLights = held.map(\.position)
    shadowAtlas.punctualDrift = zip(lights, held).map { $0.position - $1.position }
    return held
  }

  /// The full resolution passes that turn the sun's shadow pages into the soft screen space shadow the resolve reads.
  internal static let sunShadowPassNames: [Pass] = [
    .sunShadow,
    .sunShadowTemporal,
    .sunShadowHistory,
    .sunShadowBlurH,
    .sunShadowBlurV,
  ]

  /// Turns the sun shadow passes on or off, only touching the graph when that changes.
  internal func setSunShadowPasses(active: Bool)
  {
    guard active != shadows.sunPassesActive else { return }

    setPasses(Self.sunShadowPassNames, active: active)
    shadows.sunPassesActive = active
  }

  /// Fits the shadow views to this frame and marks the pages it uses. Final renders snap the sun instead of gliding it.
  func markShadowPageUsage(camera: Akari.Camera,
                           settings: RenderSettings,
                           isFinalRender: Bool = false)
  {
    shadows.tracesShadowSun = false
    guard settings.features.contains(.shadowMaps) else { return }

    measureLightImportance(camera: camera)

    let posTex = runtime.texture(.gbuffer, named: .position)
    guard
      posTex != 0,
      let sceneBounds
    else { return }

    // The sun and the moon stand opposite each other, so the glide between them would sweep the shadows over the whole
    // scene.
    let sunlight = sunIrradiance(settings.light, iblEnabled: settings.features.contains(.imageBasedLighting))
    shadowAtlas.sunMotion.jumps = sunlight.max() < Self.darkSunlight

    // A final frame has no later frames to finish the tiles in, so it draws every stale one now and never holds one
    // back.
    shadowAtlas.drawsEveryTile = isFinalRender
    shadowAtlas.holdsFiner = (isPlaying || storm.game.isRunning) && !isFinalRender
    shadowAtlas.pacesLevels = storm.game.isRunning && !isFinalRender
    shadowAtlas.streamsPages = settings.streamsShadowPages
    shadowAtlas.timelineFrame = isPlaying && !isFinalRender ? playbackFrame : nil

    // Glass is always drawn with the dynamic casters, but every view culls it once the glass maps shadow it. When glass
    // is all they hold, a page restored from the store is already whole and shows without waiting on a draw that would
    // add nothing.
    let deformer = geometry.deformer
    shadowAtlas.dynamicCastersCulled = glassCulledFromShadows
      && !deformer.glassDrawIndices.isEmpty
      && Set(deformer.glassDrawIndices).count * 6 >= deformer.drawBounds.count

    let lights = lightsForShadows(holdsShiver: (isPlaying || storm.game.isRunning) && !isFinalRender)
    shadowAtlas.markPageUsage(gbufferPosition: posTex,
                              camera: camera,
                              screenWidth: sizes.render.width,
                              screenHeight: sizes.render.height,
                              lightDirection: Akari.Math.normalize(worldSpaceSunDirection(settings.light)),
                              sceneBounds: sceneBounds,
                              settings: sunShadowSettings(settings.light),
                              lights: lights,
                              punctualFarDistance: Self.punctualFarDistance(sceneBounds),
                              sceneRevision: shadowCasterRevision,
                              staticCasters: shadows.staticCasters,
                              dynamicCasters: shadows.dynamicCasters,
                              volume: volumetrics.froxels,
                              snapSun: isFinalRender
                                || isPlaying
                                || storm.game.isRunning,
                              gbufferView: gbufferView)

    // A game lands on its own sun too. Every step of a glide redraws all the sun's pages, so a glide from one place's moon
    // to the next held a game at 5 fps for 25 seconds.
    // Playback lands on each frame's sun, so every loop draws the same sun pages and streams them after the first loop.
    // The caustics trace toward this same sun while paused and while playing, so a pause or a play never changes the
    // sun their tiles are keyed to.
    shadows.tracesShadowSun = !isFinalRender
  }

  /// Whether the sun and every shadowed light shadow the glass through their glass maps, so the shadow views leave it
  /// out.
  private var glassCulledFromShadows: Bool
  {
    typealias Atlas = Akari.RenderGraph.GlassAtlas

    // The glass maps are fit after the shadows are drawn, so this goes by this frame's glass, which always gets a map
    // for the sun. Going by the last frame's maps would shade the first frame with solid glass, and the light probes
    // baked from it would keep that.
    return !geometry.deformer.glassBounds.isEmpty
      && pointLights.shadowed.count <= Atlas.localLights
  }

  /// Sunlight that is too dim for its shadows to show.
  private static let darkSunlight: Float = 5e-4

  /// Wide suns use coarser shadow tiles so their soft edges fit, and the screen blur widens them the rest of the way.
  func sunShadowSettings(_ light: LightSettings) -> ShadowSettings
  {
    var shadow = light.shadow
    let halfAngle = min(effectiveSunAngle(light) * 0.5, 1.5)
    shadow.levelLodBias += min(max(log2(tan(halfAngle) / tan(2 * .pi / 180)), 0), 1).rounded()
    shadow.sunRadius = halfAngle
    return shadow
  }

  /// Whether the sun or a light still has shadow tiles waiting on the per frame budget. A still view is not done until
  /// they are drawn.
  var shadowTilesPending: Bool
  {
    shadows.ready && shadowAtlas.hasTileBacklog
  }

  /// This changes with the scene but not when a capture rerecords, since a settling reframe would make every page stale
  /// and blink the shadows.
  private var shadowCasterRevision: UInt64
  {
    lastGeometryRevision
  }

  /// Whether the shadow shader would keep every texel of a still prim, going by the same styles that it reads.
  private func castsSolid(_ prim: Int32) -> Bool
  {
    prim >= 0
      && Int(prim) < styles.capacity
      && styles.solidShadow.contains(prim)
      && styles.opacity[prim] == nil
      && !styles.transparent.contains(prim)
      && !styles.emitters.contains(prim)
  }

  /// Redraws whichever tiles `markShadowPageUsage` found stale, then binds them for the deferred resolve.
  func renderShadows(renderParam: Pixar.HdAkariRenderParam,
                     camera: Akari.Camera,
                     settings: RenderSettings,
                     frameIndex _: UInt64)
  {
    shadows.ready = false

    var staticCaptures: [OpaquePointer] = []
    if !geometry.staticBatch.isEmpty, let capture = geometry.staticShadow
    {
      staticCaptures.append(capture)
    }

    if !geometry.instancedBatch.isEmpty, let capture = geometry.staticInstancedCapture
    {
      staticCaptures.append(capture)
    }

    // The deformed capture's draws move without a rerecord, so their bounds are passed along.
    var dynamicCaptures: [OpaquePointer] = []
    var dynamicDrawBounds: [Akari.ShadowAtlas.DrawBounds?] = []
    if !geometry.dynamicBatch.isEmpty, let capture = geometry.deformer.shadowCapture ?? geometry.dynamicCapture
    {
      dynamicCaptures.append(capture)

      // Glass that every shadowed light already sees through its glass map is culled here rather than drawn into each
      // view.
      dynamicDrawBounds.append(geometry.deformer.drawBounds.isEmpty
        ? .values(geometry.dynamicBatch.casterBounds)
        : geometry.deformer.shadowBounds(leavingOutGlass: glassCulledFromShadows))
    }

    // Instanced draws give no prims, so they always run the full shader.
    let solidDraws = staticCaptures.map
    { capture in
      capture == geometry.staticShadow
        ? geometry.staticBatch.shadowPrims.map { $0.allSatisfy(castsSolid) }
        : []
    }
    + dynamicCaptures.map
    { _ in
      geometry.deformer.shadowDrawPrims.map { !styles.transparent.contains($0) && !styles.emitters.contains($0) }
    }

    guard
      !staticCaptures.isEmpty || !dynamicCaptures.isEmpty,
      sceneBounds != nil,
      renderParam.GetScene() != nil
    else { return }

    let shadow = sunShadowSettings(settings.light)
    shadowAtlas.materialAtlas = probes.materials.material
    shadowAtlas.materialConstants = probes.materials.constants

    let views = shadowAtlas.render(staticCaptures: staticCaptures,
                                   dynamicCaptures: dynamicCaptures,
                                   dynamicDrawBounds: dynamicDrawBounds,
                                   solidDraws: solidDraws,
                                   staticTriangles: geometry.staticBatch.triangles + geometry.instancedBatch.triangles,
                                   dynamicTriangles: geometry.deformer.cornerCount / 3,
                                   casters: shadows.staticCasters + shadows.dynamicCasters)
    bindShadowViews(views, settings: shadow)
    shadows.ready = true

    // The atlas draws left the light matrices on the stack, so put the camera back before the captured replay.
    gl.matrixMode(GL_PROJECTION)
    gl.loadMatrix(Akari.Matrix4.reversedDepth(camera.projection).m)
    gl.matrixMode(GL_MODELVIEW)
    gl.loadMatrix(camera.view.m)
  }

  /// This is rounded up to a power of two, so animated bounds do not move the cube far planes and mark them stale.
  private static func punctualFarDistance(_ bounds: (min: SIMD3<Float>, max: SIMD3<Float>)) -> Float
  {
    let diagonal = bounds.max - bounds.min
    return exp2(ceil(log2(max((diagonal * diagonal).sum().squareRoot(), 1))))
  }

  internal func ensureShadowBindings()
  {
    guard
      shadowAtlas.prepare(),
      shadowAtlas.atlas != shadows.boundAtlas
    else { return }

    shadows.boundAtlas = shadowAtlas.atlas
    setSampler(.shadowAtlas, shadowAtlas.atlas)
    setSampler(.shadowData, shadowAtlas.data)
    setSampler(.shadowPagetable, shadowAtlas.pageTable)
  }

  private func bindShadowViews(_ views: [Akari.ShadowAtlas.View],
                               settings: ShadowSettings)
  {
    ensureShadowBindings()
    setSampler(.shadowData, shadowAtlas.data)

    setFloat(.shadowLevelCount, Float(views.count))
    shadows.sunLevels = views.count
    setVector(.shadowBias, SIMD4(0,
                                 settings.normalBias,
                                 0,
                                 0))

    let sun = shadowAtlas.sun
    setMatrix(.eyeToLightRotation, sun.eyeToLightRotation)
    setVector(.directionalRefOffset, SIMD4(sun.refOffset.x,
                                           sun.refOffset.y,
                                           sun.refOffset.z,
                                           0))
    setVector(.shadowLodRange, SIMD4(Float(sun.lodMin),
                                     Float(sun.lodMax),
                                     sun.isClipmap ? 1 : 0,
                                     sun.lodBias))
  }

  static let importanceGrid = (width: 64, height: 36)
  static let importanceMaxBoxes = 64
  static var importanceSamples: Int
  {
    importanceGrid.width * importanceGrid.height
  }

  /// Sums each shadowed light's irradiance over last frame's gbuffer, so blocked lights never count as main. Animated
  /// meshes count most.
  func measureLightImportance(camera: Akari.Camera)
  {
    if pointLights.onScreen.readback == 0
    {
      pointLights.onScreen.kernel = Akari.ComputeKernel(label: "akari-light-importance",
                                                        glsl: Self.importanceGLSL,
                                                        msl: Self.importanceMSL,
                                                        threadgroup: SIMD3(256, 1, 1))
      _ = pointLights.onScreen.kernel.wait()
      pointLights.onScreen.readback = gl.createComputeReadback(sizeBytes: GLsizei(16 * MemoryLayout<Float>.size),
                                                               ringSize: 3)
    }

    guard
      pointLights.onScreen.kernel.isBuilt,
      pointLights.onScreen.readback != 0,
      pointLights.texture != 0
    else { return }

    var size: GLsizei = 0
    if let raw = gl.computeReadbackLatest(pointLights.onScreen.readback,
                                          size: &size),
      size == GLsizei(16 * MemoryLayout<Float>.size)
    {
      let sums = raw.assumingMemoryBound(to: Float.self)
      for (slot, key) in pointLights.slots.enumerated() where slot < 16
      {
        let value = sums[slot]
        guard value.isFinite else { continue }
        pointLights.importance[key] = pointLights.importance[key].map { $0 * 0.92 + value * 0.08 } ?? value
      }
    }

    let textures = [
      runtime.texture(.gbuffer, named: .position),
      runtime.texture(.gbuffer, named: .normal),
      pointLights.texture,
    ] + ([
      .pointShadow0,
      .pointShadow1,
      .pointShadow2,
      .pointShadow3,
    ] as [Attachment]).map
    {
      runtime.texture(.pointShadow,
                      named: $0)
    }
    guard textures.allSatisfy({ $0 != 0 }) else { return }

    let kernel = pointLights.onScreen.kernel
    kernel.set(.invView, (gbufferView ?? camera.view).inverse())

    if pointLights.onScreen.boxes.isEmpty
    {
      pointLights.onScreen.boxes = (0 ..< 3).map
      { _ in
        gl.createBuffer(usage: LGL_BUFFER_COMPUTE_READ | LGL_BUFFER_MAP_WRITE,
                        sizeBytes: GLsizei(Self.importanceMaxBoxes * 8 * MemoryLayout<Float>.size))
      }
    }

    pointLights.onScreen.cursor = (pointLights.onScreen.cursor + 1) % pointLights.onScreen.boxes.count
    let boxes = pointLights.onScreen.boxes[pointLights.onScreen.cursor]
    let bounds = geometry.dynamicBatch.casterBounds
    let boxCount = min(bounds.count / 6, Self.importanceMaxBoxes)
    if boxes != 0, let mapped = gl.mapBuffer(boxes)
    {
      let out = mapped.assumingMemoryBound(to: Float.self)
      for box in 0 ..< boxCount
      {
        for axis in 0 ..< 3
        {
          out[box * 8 + axis] = bounds[box * 6 + axis]
          out[box * 8 + 4 + axis] = bounds[box * 6 + 3 + axis]
        }
      }

      gl.unmapBuffer(boxes)
    }

    kernel.set(.params, SIMD4<Float>(Float(min(pointLights.shadowed.count, 16)),
                                     Float(Self.importanceGrid.width),
                                     Float(Self.importanceGrid.height),
                                     Float(boxCount)))

    for (index, texture) in textures.enumerated()
    {
      kernel.sample(texture,
                    at: index,
                    sampler: index)
    }

    kernel.bind(gl.computeReadbackCurrentBuffer(pointLights.onScreen.readback), boxes)
    kernel.readback(pointLights.onScreen.readback, at: 0)
    kernel.dispatch(1)
  }

  static let importanceBody = """
      int count = int(PARAMS.x);
      int gw = int(PARAMS.y), gh = int(PARAMS.z);
      float sums[16];
      for (int i = 0; i < 16; ++i) sums[i] = 0.0;
      for (int k = int(TID); k < gw * gh; k += 256)
      {
        IVEC2 p = IVEC2((VEC2(float(k % gw), float(k / gw)) + 0.5) / VEC2(float(gw), float(gh)) * VEC2(FULL_SIZE));
        VEC4 n = FETCH(NORMAL, p);
        if (n.w < 0.5) continue;
        VEC3 wp = (INV_VIEW * VEC4(FETCH(POSITION, p).xyz, 1.0)).xyz;
        VEC3 N = normalize((INV_VIEW * VEC4(n.xyz, 0.0)).xyz);
        IVEC2 hp = min(IVEC2(VEC2(p) * VEC2(HALF_SIZE) / VEC2(FULL_SIZE)), HALF_SIZE - 1);
        float focus = 1.0;
        for (int b = 0; b < int(PARAMS.w); ++b)
        {
          if (all(wp >= BOXES[b * 2].xyz) && all(wp <= BOXES[b * 2 + 1].xyz)) { focus = 16.0; break; }
        }
        VEC4 s0 = FETCH(SHADOW0, hp), s1 = FETCH(SHADOW1, hp), s2 = FETCH(SHADOW2, hp), s3 = FETCH(SHADOW3, hp);
        for (int i = 0; i < count; ++i)
        {
          VEC4 pi = FETCH(LIGHTS, IVEC2(0, i));
          VEC4 cr = FETCH(LIGHTS, IVEC2(1, i));
          VEC3 tl = pi.xyz - wp;
          float dd = max(dot(tl, tl), cr.w * cr.w);
          VEC4 s = i < 4 ? s0 : i < 8 ? s1 : i < 12 ? s2 : s3;
          sums[i] += pi.w * max(cr.x, max(cr.y, cr.z)) * cr.w * cr.w / dd
                   * max(dot(N, tl * inversesqrt(dd)), 0.0) * s[i & 3] * focus;
        }
      }
      for (int i = 0; i < 16; ++i) partial[int(TID) * 16 + i] = sums[i];
      BARRIER;
      if (TID < 16u)
      {
        float total = 0.0;
        for (int j = 0; j < 256; ++j) total += partial[j * 16 + int(TID)];
        out_buf[TID] = total;
      }
    """

  static let importanceGLSL = """
    #version 430
    layout(local_size_x = 256, local_size_y = 1, local_size_z = 1) in;
    layout(std430, binding = 0) buffer Out { float out_buf[]; };
    layout(binding = 0) uniform sampler2D u_position;
    layout(binding = 1) uniform sampler2D u_normal;
    layout(binding = 2) uniform sampler2D u_lights;
    layout(binding = 3) uniform sampler2D u_shadow0;
    layout(binding = 4) uniform sampler2D u_shadow1;
    layout(binding = 5) uniform sampler2D u_shadow2;
    layout(binding = 6) uniform sampler2D u_shadow3;
    uniform mat4 u_invView;
    uniform vec4 u_params;
    layout(std430, binding = 1) buffer Boxes { vec4 boxes[]; };
    shared float partial[256 * 16];
    #define BOXES boxes
    #define PARAMS u_params
    #define INV_VIEW u_invView
    #define VEC2 vec2
    #define VEC3 vec3
    #define VEC4 vec4
    #define IVEC2 ivec2
    #define FETCH(t, p) texelFetch(t, p, 0)
    #define POSITION u_position
    #define NORMAL u_normal
    #define LIGHTS u_lights
    #define SHADOW0 u_shadow0
    #define SHADOW1 u_shadow1
    #define SHADOW2 u_shadow2
    #define SHADOW3 u_shadow3
    #define BARRIER barrier()
    void main()
    {
      uint TID = gl_LocalInvocationIndex;
      ivec2 FULL_SIZE = textureSize(u_position, 0);
      ivec2 HALF_SIZE = textureSize(u_shadow0, 0);
      \(importanceBody)
    }
    """

  static let importanceMSL = """
    #include <metal_stdlib>
    using namespace metal;
    struct U { float4x4 invView; float4 params; };
    #define BOXES boxes
    #define PARAMS u.params
    #define INV_VIEW u.invView
    #define VEC2 float2
    #define VEC3 float3
    #define VEC4 float4
    #define IVEC2 int2
    #define FETCH(t, p) t.read(uint2(p))
    #define POSITION positionTex
    #define NORMAL normalTex
    #define LIGHTS lightTex
    #define SHADOW0 shadow0
    #define SHADOW1 shadow1
    #define SHADOW2 shadow2
    #define SHADOW3 shadow3
    #define BARRIER threadgroup_barrier(mem_flags::mem_threadgroup)
    #define inversesqrt rsqrt
    kernel void compute_main(constant U& u [[buffer(0)]],
                             device float* out_buf [[buffer(1)]],
                             device const float4* boxes [[buffer(2)]],
                             texture2d<float> positionTex [[texture(0)]],
                             texture2d<float> normalTex [[texture(1)]],
                             texture2d<float> lightTex [[texture(2)]],
                             texture2d<float> shadow0 [[texture(3)]],
                             texture2d<float> shadow1 [[texture(4)]],
                             texture2d<float> shadow2 [[texture(5)]],
                             texture2d<float> shadow3 [[texture(6)]],
                             uint TID [[thread_index_in_threadgroup]])
    {
      threadgroup float partial[256 * 16];
      int2 FULL_SIZE = int2(positionTex.get_width(), positionTex.get_height());
      int2 HALF_SIZE = int2(shadow0.get_width(), shadow0.get_height());
      \(importanceBody)
    }
    """
}
