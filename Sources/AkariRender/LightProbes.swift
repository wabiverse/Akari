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

public extension Akari
{
  /// Volume and sphere light probes. The scene is rasterized once into cube faces, then relit on the gpu when the sun
  /// or lights change.
  final class LightProbes
  {
    /// A probe authored in usd, as a world space box.
    public struct Override: Sendable
    {
      public var min: SIMD3<Float>
      public var max: SIMD3<Float>
      public var isSphere: Bool
      /// The volume probe counts per axis. Zero picks them from the settings.
      public var resolution: SIMD3<Int32>
      /// A sphere fitted around glass for the view through it, which lights no surface.
      public var lensOnly: Bool

      public init(min: SIMD3<Float>,
                  max: SIMD3<Float>,
                  isSphere: Bool,
                  resolution: SIMD3<Int32> = .zero,
                  lensOnly: Bool = false)
      {
        self.min = min
        self.max = max
        self.isSphere = isSphere
        self.resolution = resolution
        self.lensOnly = lensOnly
      }
    }

    /// What the relight shades the captured surfaces with.
    public struct Lighting: Equatable
    {
      public var sunDirection: SIMD3<Float>
      public var sunHeight: Float
      /// Turns the default sky's sun, which the sky layer bakes from, just like the height.
      public var sunAzimuth: Float
      public var zUp: Bool
      public var iblEnabled: Bool
      /// The sun's color when `w` is 2, and the procedural sky's color scaled by `w` otherwise.
      public var sunColor: SIMD4<Float>
      /// This changes with the environment cube, so the probes relight from it.
      public var environment: UInt64
      /// The local lights whose bounce the probes gather.
      public var lights: [Lamp]
      /// Scales the environment cube by the dome color, rounded the same way as `environment`.
      public var skyTint = SIMD3<Float>(repeating: 1)
    }

    /// A local light as the probes gather it.
    public struct Lamp: Equatable, Sendable
    {
      /// A lamp that gives no light, for the slots no light takes.
      static let dark = Lamp(Akari.Lux.PointLight(position: .zero,
                                                  color: .zero,
                                                  intensity: 0,
                                                  radius: 0),
                             intensity: 0)

      public var position: SIMD3<Float>
      public var intensity: Float
      public var color: SIMD3<Float>
      public var radius: Float
      /// A flat light's half extents, which are zero for a round one. It emits away from their cross product.
      public var halfWidth: SIMD3<Float>
      public var halfHeight: SIMD3<Float>
      public var twoSided: Bool
      /// The axis its focus and cone are shaped around, with the same meaning as the light's own fields.
      public var axis: SIMD3<Float>
      public var focus: Float
      public var focusTint: SIMD3<Float>
      public var coneCutoff: Float
      public var coneSmoothStart: Float

      public init(_ light: Akari.Lux.PointLight,
                  intensity: Float)
      {
        position = light.position
        self.intensity = intensity
        color = light.color
        radius = light.radius
        halfWidth = light.halfWidth
        halfHeight = light.halfHeight
        twoSided = light.twoSided
        axis = light.axis
        focus = light.axisFocus
        focusTint = light.focusTint
        coneCutoff = light.coneCutoff
        coneSmoothStart = light.coneSmoothStart
      }

      /// How close to the light its shadow starts, the same as in the shadow maps, so a fixture around it blocks
      /// nothing.
      var near: Float
      {
        max(radius * 0.25, 0.02)
      }

      var isFlat: Bool
      {
        halfWidth != .zero && halfHeight != .zero
      }

      /// The points its shadow is drawn from. A flat light has one in the middle of each quarter, so its shadows are
      /// about as soft as its size makes them.
      var shadowPoints: [SIMD3<Float>]
      {
        guard isFlat else { return [position] }
        return (0 ..< Akari.LightProbes.lampPoints).map
        { k in
          position + halfWidth * (k & 1 == 0 ? -0.5 : 0.5) + halfHeight * (k >> 1 == 0 ? -0.5 : 0.5)
        }
      }
    }

    struct Layout: Equatable
    {
      var gridMin = SIMD3<Float>(repeating: 0)
      var gridMax = SIMD3<Float>(repeating: 0)
      var dims = SIMD3<Int32>(repeating: 0)
      /// The center and radius, largest first, so smaller ones blend over them.
      var spheres: [SIMD4<Float>] = []

      /// The count of spheres that light surfaces. The lens only spheres come after them.
      var shadedSpheres = 0

      var volumeCount: Int
      {
        Int(dims.x) * Int(dims.y) * Int(dims.z)
      }

      /// Whether the probes that light surfaces are where another layout has them.
      func lights(sameAs other: Layout) -> Bool
      {
        gridMin == other.gridMin
          && gridMax == other.gridMax
          && dims == other.dims
          && shadedSpheres == other.shadedSpheres
          && spheres.prefix(shadedSpheres) == other.spheres.prefix(shadedSpheres)
      }

      var probeCount: Int
      {
        volumeCount + spheres.count
      }

      var cell: SIMD3<Float>
      {
        (gridMax - gridMin) / SIMD3<Float>(Akari.Math.max(dims &- 1, SIMD3(repeating: 1)))
      }

      /// How far along the normal a shading point steps before picking its probes.
      var normalBias: Float
      {
        cell.min() * 0.25
      }
    }

    struct LayoutKey: Equatable
    {
      var overrideRevision: UInt64
      var resolution: Int
      var upAxis: Int
    }

    enum Kernel: Akari.ComputeKernelName
    {
      case clear
      case project
      case sphereBase
      case sphereFilter
      case combine
      case skyMerge

      static let label = "probe"

      var msl: String
      {
        switch self
        {
          case .clear: clearMSL
          case .project: projectMSL
          case .sphereBase: sphereBaseMSL
          case .sphereFilter: sphereFilterMSL
          case .combine: combineMSL
          case .skyMerge: skyMergeMSL
        }
      }

      var threadgroup: SIMD3<Int>
      {
        self == .project ? SIMD3(256, 1, 1) : SIMD3(16, 16, 1)
      }
    }

    static let atlasWidth = 2048
    static let volumeFace = 16

    /// Glass shows what a sphere probe captured nearly as it is, so it is drawn finely where there is memory for it.
    static let sphereFace = ProcessInfo.processInfo.physicalMemory >= 12 << 30 ? 256 : 128
    static let maxVolumeProbes = 1024
    static let maxSphereProbes = 16
    static let volumeRegionHeight = maxVolumeProbes * 6 / (atlasWidth / volumeFace) * volumeFace
    static let atlasHeight = volumeRegionHeight + maxSphereProbes * 6 / (atlasWidth / sphereFace) * sphereFace
    static let octResolution = sphereFace
    static let octLevels = 5
    static let octTile = SIMD2(octResolution * 3 / 2 + 4, octResolution + 2)
    static let octTilesPerRow = 4
    static let sunResolution = 2048
    /// The most local lights a bake gathers, and the most points each one's shadow is drawn from.
    static let maxLamps = 4
    static let lampPoints = 4
    /// The lamp shadow map is as big as the sun's and holds a cube face for every lamp point.
    static let lampPerRow = 10
    static let lampFace = sunResolution / lampPerRow
    /// The directions across the sky the scene is drawn from, with a tile each, used to tell how much of the dome
    /// reaches a point.
    static let skyViews = 16
    static let skyPerRow = 4
    static let skyTile = Akari.GPU.Capabilities.current.memory >= 16 << 30 ? 1024 : 512
    static let skyResolution = skyTile * skyPerRow
    static let shProbesPerRow = 256
    /// The width and height of a texture holding the volume probes' spherical harmonics.
    static let shTextureSize = SIMD2(shProbesPerRow * 4, maxVolumeProbes / shProbesPerRow)

    /// The lights a probe bake gathers.
    struct LightLayers: OptionSet
    {
      let rawValue: Int

      static let sky = LightLayers(rawValue: 1)
      static let sun = LightLayers(rawValue: 2)
      static let local = LightLayers(rawValue: 4)
      static let all: LightLayers = [.sky, .sun, .local]
    }

    /// The volume probe L1 spherical harmonics, with four texels per probe.
    public var volumeSH: GLuint
    {
      sh[shIndex]
    }

    /// The octahedral sphere probe radiance, with one tile of roughness levels per probe.
    public private(set) var sphereAtlas: GLuint = 0
    /// For each sphere probe, the center and radius, then the validity.
    public private(set) var sphereInfo: GLuint = 0
    /// This is set once every probe has been captured and lit.
    public internal(set) var isReady = false
    /// Whether authored probes are in view. It is set each frame, and stays true until the first frame says otherwise.
    public var inView = true
    /// Whether probes in view are still baking, which a final render waits out.
    public var isBaking: Bool
    {
      inView && !isReady
    }

    /// The cube faces the current layout needs captured. It is zero before the first layout.
    public var captureTotal: Int
    {
      layoutKey == nil ? 0 : layout.probeCount * 6
    }

    var layout = Layout()
    var layoutKey: LayoutKey?

    /// What the probes were baked from, kept until the scene is edited.
    var hold: Hold?
    /// The lights the bake gathers, by the key of each, and all the lights it picked them from.
    var pickedLamps: (keys: [Akari.LabFXEngine.LightKey], pool: Set<Akari.LabFXEngine.LightKey>)?
    /// When the engine that loaded the scene last looked after the bake.
    var updatedAt: TimeInterval = 0

    var kernels = Akari.ComputeKernels<Kernel>()
    var captureShader: GLuint = 0
    var captureTarget: GLuint = 0
    var captureDepth: GLuint = 0
    /// The albedo and facing, the normal and depth, and the emission and metallic.
    var captureTextures: [GLuint] = []
    var sunTarget: GLuint = 0
    var sunDepth: GLuint = 0
    var sunMap: GLuint = 0
    var sunMatrix = Akari.Matrix4.identity
    var sunTexelWorld: Float = 0
    var sunDepthPerWorld: Float = 0
    /// How far the scene lies from each local light, which is made the first time the scene has one. It draws with the
    /// sun map's depth.
    var lampTarget: GLuint = 0
    var lampMap: GLuint = 0
    /// The lights as they were when `lampMap` was drawn.
    var mappedLamps: [Lamp] = []
    var skyTarget: GLuint = 0
    var skyDepth: GLuint = 0
    var skyMap: GLuint = 0
    /// The sky maps of the still scene alone, which the moving meshes are drawn over each time they move.
    var skyStill: GLuint = 0
    /// A row per sky view, holding its matrix columns and then its direction.
    var skyViewTable: GLuint = 0
    var skyTexelWorld: Float = 0
    var skyDepthPerWorld: Float = 0
    /// The scene the sky maps were drawn from. It is nil until they are drawn.
    var skyMapKey: UInt64?
    /// The still scene `skyStill` was drawn from. It is nil until it is drawn.
    var skyStillKey: UInt64?
    var sh: [GLuint] = [0, 0]
    var shIndex = 0
    var amplification = Akari.ShadowAtlas.Amplification()
    /// One projection per amplified view of the last run, for the combined instanced entry point. Every run gets its own.
    var captureViewXf: GLuint = 0
    var near: Float = 1e-3

    private var resourcesReady = false
    private var failed = false
    /// The cube faces captured so far, out of `captureTotal`.
    public private(set) var captured = 0
    /// The still meshes in the scene as of the last cube face captured.
    var standing: Set<UInt64> = []
    /// The other places a running game has been to, oldest first.
    var places: [Place] = []
    /// Captures that no place uses now.
    var spare: [(target: GLuint, textures: [GLuint])] = []
    /// The relight dispatches left before the current bake settles.
    public private(set) var relightFrames = 0
    private var sunKey: SIMD3<Float>?
    private var lastLighting: Lighting?

    /// The bounce light from the sky and from the point lights, baked apart from the sun.
    var skyLayer: GLuint = 0
    var localLayer: GLuint = 0
    /// The sphere probes' base level lit by the sky alone, and by the point lights alone.
    var skySpheres: GLuint = 0
    var localSpheres: GLuint = 0
    /// The ping pong textures for the bounces of a bake.
    var bounceScratch: [GLuint] = [0, 0]
    /// The sun bounce light for each baked sun direction.
    var sunBakes: [SunBake] = []
    /// The sun directions from the stage that are still waiting to be baked ahead of playback.
    public var plannedSunDirections: [SIMD3<Float>] = []
    /// Whether planned sun directions may bake now.
    public var bakesAhead = true
    /// Viewport playback reuses cached sun directions instead of baking a missing direction on demand.
    var allowsOnDemandSunBakes = true
    /// Whether a lamp that shivers in place keeps the bounce it has. Still views and final renders bake it exactly.
    var holdsShiveringLamps = false
    var skyKey: SkyKey?
    var localKey: [Lamp]?
    var combineKey: CombineKey?
    /// This is bumped each time the sky or local layer bakes.
    var layerBakes = 0
    var layerFrame: UInt64 = 0

    public init()
    {}

    deinit
    {
      release()
    }

    /// Advances the bake by one frame, and relights when the lights changed. Returns true when the probes can be
    /// sampled.
    func update(captures: [OpaquePointer],
                sceneBounds: (min: SIMD3<Float>, max: SIMD3<Float>),
                overrides: [Override],
                overrideRevision: UInt64,
                upAxis: Int,
                materials: (material: GLuint, color: GLuint, emissive: GLuint, constants: GLuint),
                environment: GLuint,
                lighting: Lighting,
                settings: LightProbeSettings,
                standing now: Set<UInt64> = [],
                keepsPlaces: Bool = false) -> Bool
    {
      guard
        materials.material != 0,
        materials.color != 0,
        materials.emissive != 0,
        environment != 0,
        ensureResources()
      else { return false }

      let key = LayoutKey(overrideRevision: overrideRevision,
                          resolution: settings.volumeResolution,
                          upAxis: upAxis)
      if key != layoutKey, returnToPlace(key)
      {
        layoutKey = key
      }
      else if key != layoutKey
      {
        if keepsPlaces { keepPlace() }
        layoutKey = key
        let next = Self.place(overrides: overrides,
                              resolution: settings.volumeResolution,
                              upAxis: upAxis)
        // Glass only moves its own probes, which come last, so what the others captured still holds.
        let isSameScene = captured == layout.probeCount * 6
          && captured > 0
          && next.lights(sameAs: layout)
        if isSameScene
        {
          layout = next
          uploadSphereInfo()
          captured = (next.volumeCount + next.shadedSpheres) * 6
          sunKey = nil
          resetLayers()
        }
        else if next != layout
        {
          layout = next
          isReady = false
          uploadSphereInfo()
          for tex in sh
          {
            clear(tex,
                  width: Self.shTextureSize.x,
                  height: Self.shTextureSize.y)
          }

          clear(sphereAtlas,
                width: Self.octTile.x * Self.octTilesPerRow,
                height: Self.octTile.y * Self.maxSphereProbes / Self.octTilesPerRow)
        }

        if !isSameScene
        {
          let extent = sceneBounds.max - sceneBounds.min
          near = max((extent * extent).sum().squareRoot() * 1e-4, 1e-4)
          for tex in captureTextures
          {
            clear(tex,
                  width: Self.atlasWidth,
                  height: Self.atlasHeight)
          }

          captured = 0
          sunKey = nil
          resetLayers()
        }
      }

      let total = layout.probeCount * 6
      if captured < total
      {
        let count = min(total - captured, max(settings.captureViewsPerFrame, 1))
        drawCapture(captures,
                    views: captured ..< captured + count,
                    materials: materials)
        captured += count
        standing = now
        guard captured == total else { return isReady }
      }

      return updateLayers(captures,
                          sceneBounds: sceneBounds,
                          materials: materials,
                          environment: environment,
                          lighting: lighting,
                          bounces: settings.bounces)
    }

    /// Takes up a layout whose probes were all captured before.
    func settle(on next: Layout)
    {
      layout = next
      captured = next.probeCount * 6
      uploadSphereInfo()
      sunKey = nil
      resetLayers()
    }

    /// Starts over with nothing captured.
    func abandonCapture()
    {
      layout = Layout()
      captured = 0
    }

    /// Returns where a capture view lands in the capture atlas.
    func faceRect(_ view: Int) -> SIMD4<Int32>
    {
      let probe = view / 6
      if probe < layout.volumeCount
      {
        let perRow = Self.atlasWidth / Self.volumeFace
        return SIMD4(Int32((view % perRow) * Self.volumeFace),
                     Int32((view / perRow) * Self.volumeFace),
                     Int32(Self.volumeFace),
                     Int32(Self.volumeFace))
      }

      let tile = view - layout.volumeCount * 6
      let perRow = Self.atlasWidth / Self.sphereFace
      return SIMD4(Int32((tile % perRow) * Self.sphereFace),
                   Int32(Self.volumeRegionHeight + (tile / perRow) * Self.sphereFace),
                   Int32(Self.sphereFace),
                   Int32(Self.sphereFace))
    }

    func probePosition(_ probe: Int) -> SIMD3<Float>
    {
      guard probe < layout.volumeCount
      else
      {
        let s = layout.spheres[probe - layout.volumeCount]
        return SIMD3(s.x, s.y, s.z)
      }

      let dx = Int(layout.dims.x)
      let dy = Int(layout.dims.y)

      let c = SIMD3<Float>(
        Float(probe % dx),
        Float((probe / dx) % dy),
        Float(probe / (dx * dy))
      )
      return layout.gridMin + c * layout.cell
    }

    /// The forward and up vectors of each cube face, matching the kernels' `faceBasis`.
    static let faces: [(forward: SIMD3<Float>, up: SIMD3<Float>)] = [
      (SIMD3(1, 0, 0), SIMD3(0, 1, 0)),
      (SIMD3(-1, 0, 0), SIMD3(0, 1, 0)),
      (SIMD3(0, 1, 0), SIMD3(0, 0, -1)),
      (SIMD3(0, -1, 0), SIMD3(0, 0, 1)),
      (SIMD3(0, 0, 1), SIMD3(0, 1, 0)),
      (SIMD3(0, 0, -1), SIMD3(0, 1, 0)),
    ]

    /// The authored volume's grid, and the authored sphere probes.
    static func place(overrides: [Override],
                      resolution: Int,
                      upAxis _: Int) -> Layout
    {
      var layout = Layout()

      let volumes = overrides.filter { !$0.isSphere }
      if let first = volumes.first
      {
        let lo = volumes.reduce(first.min) { Akari.Math.min($0, $1.min) }
        let hi = volumes.reduce(first.max) { Akari.Math.max($0, $1.max) }
        let requested = first.resolution
        let extent = Akari.Math.max(hi - lo, SIMD3(repeating: 1e-3))
        var dims: [Int]
        if requested.x > 0, requested.y > 0, requested.z > 0
        {
          dims = [
            Int(requested.x),
            Int(requested.y),
            Int(requested.z),
          ].map { min(max($0, 2), 32) }
        }
        else
        {
          var spacing = extent.max() / Float(max(resolution - 1, 1))
          repeat
          {
            dims = (0 ..< 3).map { min(max(Int((extent[$0] / spacing).rounded(.up)) + 1, 2), 32) }
            spacing *= 1.1
          }
          while dims.reduce(1, *) > maxVolumeProbes
        }
        while dims.reduce(1, *) > maxVolumeProbes, let k = dims.indices.max(by: { dims[$0] < dims[$1] })
        {
          dims[k] -= 1
        }

        layout.gridMin = lo
        layout.gridMax = hi
        layout.dims = SIMD3(Int32(dims[0]), Int32(dims[1]), Int32(dims[2]))
      }

      func spheres(lensOnly: Bool) -> [SIMD4<Float>]
      {
        let picked = overrides.filter { $0.isSphere && $0.lensOnly == lensOnly }.map
        { probe -> SIMD4<Float> in
          let center = (probe.min + probe.max) * 0.5
          return SIMD4(center, ((probe.max - probe.min) * 0.5).max())
        }

        // Hydra hands meshes over in a different order on each run, so equal sizes fall back to position and the order
        // never changes.
        return picked.sorted(by: Self.largerSphere)
      }

      let shaded = spheres(lensOnly: false)
      layout.spheres = Array((shaded + spheres(lensOnly: true)).prefix(maxSphereProbes))
      layout.shadedSpheres = min(shaded.count, maxSphereProbes)

      return layout
    }

    /// Orders sphere probes largest first, then by position, so the same spheres always come out in the same order.
    static func largerSphere(_ a: SIMD4<Float>,
                             _ b: SIMD4<Float>) -> Bool
    {
      for i in [
        3,
        0,
        1,
        2,
      ] where a[i] != b[i]
      {
        return i == 3 ? a[i] > b[i] : a[i] < b[i]
      }
      return false
    }

    /// Forgets the scene the probes were captured in, so the next update places, captures and lights them again.
    public func forgetScene()
    {
      layoutKey = nil
      layout = Layout()
      isReady = false
      captured = 0
      sunKey = nil
      skyMapKey = nil
      skyStillKey = nil
      lastLighting = nil
      hold = nil
      pickedLamps = nil
      resetLayers()
      forgetPlaces()
    }

    public func release()
    {
      forgetPlaces()
      for target in [
        captureTarget,
        sunTarget,
        lampTarget,
        skyTarget,
      ] where target != 0
      {
        gl.deleteRenderTarget(target)
      }

      resetLayers()
      let skyTextures = [
        skyMap,
        skyStill,
        skyDepth,
        skyViewTable,
      ]
      for var tex in captureTextures + sh + bounceScratch + skyTextures + [
        skyLayer,
        localLayer,
        skySpheres,
        localSpheres,
        captureDepth,
        sunMap,
        sunDepth,
        lampMap,
        sphereAtlas,
        sphereInfo,
      ]
        where tex != 0
      {
        gl.deleteTextures(count: 1, textures: &tex)
      }

      kernels.release()
      if captureViewXf != 0 { gl.deleteBuffer(captureViewXf) }
      if captureShader != 0 { gl.deleteShader(captureShader) }
      if amplification.views != 0
      {
        var handle = amplification.views
        gl.deleteInstanceTransforms(count: 1, handles: &handle)
      }

      if amplification.viewports != 0
      {
        var handle = amplification.viewports
        gl.deleteInstanceViewports(count: 1, handles: &handle)
      }

      captureTarget = 0
      captureDepth = 0
      captureTextures = []
      sunTarget = 0
      sunDepth = 0
      sunMap = 0
      lampTarget = 0
      lampMap = 0
      skyTarget = 0
      skyDepth = 0
      skyMap = 0
      skyStill = 0
      skyViewTable = 0
      skyMapKey = nil
      skyStillKey = nil
      sh = [0, 0]
      shIndex = 0
      skyLayer = 0
      localLayer = 0
      skySpheres = 0
      localSpheres = 0
      bounceScratch = [0, 0]
      sphereAtlas = 0
      sphereInfo = 0
      captureShader = 0
      captureViewXf = 0
      amplification = Akari.ShadowAtlas.Amplification()
      resourcesReady = false
      isReady = false
      layout = Layout()
      layoutKey = nil
      captured = 0
      relightFrames = 0
      sunKey = nil
      lastLighting = nil
    }

    /// Starts the capture and relight shaders compiling in the background.
    func precompileShaders()
    {
      guard captureShader == 0, !failed else { return }

      kernels = .precompile()
      captureShader = Akari.ShaderSource.shader("akari-probe-capture",
                                                msl: Self.captureMSL,
                                                owner: self)
      { owner, fresh in
        defer { owner.captureShader = fresh }
        return owner.captureShader
      }
    }

    private func ensureResources() -> Bool
    {
      if resourcesReady { return true }
      if failed { return false }

      precompileShaders()
      guard
        kernels.wait().isEmpty,
        gl.waitShader(captureShader) != 0
      else { return fail("probe shaders failed to compile") }

      amplification.views = gl.genInstanceTransforms(count: GLsizei(Akari.ShadowAtlas.maxAmplificationViews))
      amplification.viewports = gl.genInstanceViewports(count: GLsizei(Akari.ShadowAtlas.maxAmplificationViews))
      guard
        amplification.views != 0,
        amplification.viewports != 0
      else { return fail("amplification handle allocation failed") }

      // Both passes draw the whole scene into many views, so their depth stays in memory for the gpu to spill tiles.
      captureDepth = makeTexture(width: Self.atlasWidth,
                                 height: Self.atlasHeight,
                                 internalFormat: GLint(GL_DEPTH_COMPONENT32F))
      sunMap = makeTexture(width: Self.sunResolution,
                           height: Self.sunResolution,
                           internalFormat: GLint(GL_R32F))
      sunDepth = makeTexture(width: Self.sunResolution,
                             height: Self.sunResolution,
                             internalFormat: GLint(GL_DEPTH_COMPONENT32F))
      skyMap = makeTexture(width: Self.skyResolution,
                           height: Self.skyResolution,
                           internalFormat: GLint(GL_R32F))
      skyStill = makeTexture(width: Self.skyResolution,
                             height: Self.skyResolution,
                             internalFormat: GLint(GL_R32F))
      skyDepth = makeTexture(width: Self.skyResolution,
                             height: Self.skyResolution,
                             internalFormat: GLint(GL_DEPTH_COMPONENT32F))
      skyViewTable = makeTexture(width: 5,
                                 height: Self.skyViews,
                                 internalFormat: GL_RGBA32F)
      sh = (0 ..< 2).map { _ in makeSHTexture() }

      bounceScratch = (0 ..< 2).map { _ in makeSHTexture() }
      skyLayer = makeSHTexture()
      localLayer = makeSHTexture()

      sphereAtlas = makeSphereAtlas()
      skySpheres = makeSphereAtlas()
      localSpheres = makeSphereAtlas()
      sphereInfo = makeTexture(width: Self.maxSphereProbes,
                               height: 2,
                               internalFormat: GL_RGBA32F)
      guard
        !sh.contains(0),
        !bounceScratch.contains(0),
        skyLayer != 0,
        localLayer != 0,
        captureDepth != 0,
        sunMap != 0,
        sunDepth != 0,
        skyMap != 0,
        skyStill != 0,
        skyDepth != 0,
        skyViewTable != 0,
        sphereAtlas != 0,
        sphereInfo != 0,
        skySpheres != 0,
        localSpheres != 0
      else { return fail("probe texture allocation failed") }

      guard let capture = makeCapture() else { return fail("probe capture allocation failed") }
      captureTarget = capture.target
      captureTextures = capture.textures

      var rt: GLuint = 0
      gl.genRenderTarget(hasDepth: GLboolean(1), target: &rt)
      guard rt != 0 else { return fail("glGenRenderTarget failed") }
      gl.renderTargetTexture(target: rt,
                             attachment: GLenum(GL_COLOR_ATTACHMENT0),
                             texture: sunMap)
      gl.renderTargetTexture(target: rt,
                             attachment: GLenum(GL_DEPTH_ATTACHMENT),
                             texture: sunDepth)
      sunTarget = rt

      rt = 0
      gl.genRenderTarget(hasDepth: GLboolean(1), target: &rt)
      guard rt != 0 else { return fail("glGenRenderTarget failed") }
      gl.renderTargetTexture(target: rt,
                             attachment: GLenum(GL_COLOR_ATTACHMENT0),
                             texture: skyMap)
      gl.renderTargetTexture(target: rt,
                             attachment: GLenum(GL_DEPTH_ATTACHMENT),
                             texture: skyDepth)
      skyTarget = rt

      precompileCaptureVariants()
      resourcesReady = true
      return true
    }

    /// Makes an atlas to capture probes in. They all share one depth, since only one is ever drawn at a time.
    func makeCapture() -> (target: GLuint, textures: [GLuint])?
    {
      let textures = (0 ..< 3).map
      { _ in
        makeTexture(width: Self.atlasWidth,
                    height: Self.atlasHeight,
                    internalFormat: GLint(GL_RGBA16F))
      }

      var target: GLuint = 0
      gl.genRenderTarget(hasDepth: GLboolean(1), target: &target)
      guard target != 0, !textures.contains(0)
      else
      {
        if target != 0 { gl.deleteRenderTarget(target) }
        for var texture in textures where texture != 0
        {
          gl.deleteTextures(count: 1, textures: &texture)
        }
        return nil
      }

      for (slot, texture) in textures.enumerated()
      {
        gl.renderTargetTexture(target: target,
                               attachment: GLenum(GL_COLOR_ATTACHMENT0) + GLenum(slot),
                               texture: texture)
      }

      gl.renderTargetTexture(target: target,
                             attachment: GLenum(GL_DEPTH_ATTACHMENT),
                             texture: captureDepth)
      return (target, textures)
    }

    /// Makes the lamp shadow map the first time a light needs it. Returns false when there is no memory for it.
    func ensureLampMap() -> Bool
    {
      if lampTarget != 0 { return true }
      if lampMap == 0
      {
        lampMap = makeTexture(width: Self.sunResolution,
                              height: Self.sunResolution,
                              internalFormat: GLint(GL_R32F))
      }

      var target: GLuint = 0
      gl.genRenderTarget(hasDepth: GLboolean(1), target: &target)
      guard lampMap != 0, target != 0 else { return false }
      gl.renderTargetTexture(target: target,
                             attachment: GLenum(GL_COLOR_ATTACHMENT0),
                             texture: lampMap)
      gl.renderTargetTexture(target: target,
                             attachment: GLenum(GL_DEPTH_ATTACHMENT),
                             texture: sunDepth)
      lampTarget = target
      return true
    }

    /// Draws the sky maps again when the scene they were drawn from changed. Returns true once they hold the scene.
    func updateSkyMaps(still: [OpaquePointer],
                       moving: [OpaquePointer],
                       sceneBounds: (min: SIMD3<Float>, max: SIMD3<Float>),
                       up: SIMD3<Float>,
                       stillKey: UInt64,
                       key: UInt64,
                       materials: (material: GLuint, color: GLuint, emissive: GLuint, constants: GLuint)) -> Bool
    {
      if skyMapKey == key { return true }
      guard
        !still.isEmpty || !moving.isEmpty,
        materials.material != 0,
        materials.color != 0,
        materials.emissive != 0,
        ensureResources()
      else { return false }

      drawSkyMaps(still: still,
                  moving: moving,
                  stillKey: stillKey,
                  sceneBounds: sceneBounds,
                  up: up,
                  materials: materials)
      skyMapKey = key
      return true
    }

    /// Every amplified run the capture and sun passes replay, both direct and indirect.
    private func precompileCaptureVariants()
    {
      let runs = [
        (captureTarget, Akari.ShadowAtlas.maxAmplificationViews),
        (sunTarget, 1),
        (skyTarget, Akari.ShadowAtlas.maxAmplificationViews),
      ]
      for (target, maxCount) in runs
      {
        for count in 1 ... maxCount
        {
          for flags in [
            0,
            LGL_SHADER_VARIANT_INDIRECT,
            LGL_SHADER_VARIANT_INSTANCED,
          ]
          {
            gl.precompileShaderVariant(captureShader,
                                       renderTarget: target,
                                       blend: GLboolean(0),
                                       blendSource: 0,
                                       blendDestination: 0,
                                       amplification: GLsizei(count),
                                       flags: GLbitfield(flags))
          }
        }
      }
    }

    /// Row 0 of the sphere info. Row 1 is the validity that `project` writes.
    private func uploadSphereInfo()
    {
      var texels = [Float](repeating: 0, count: Self.maxSphereProbes * 2 * 4)
      for (i, sphere) in layout.spheres.enumerated()
      {
        texels[i * 4 + 0] = sphere.x
        texels[i * 4 + 1] = sphere.y
        texels[i * 4 + 2] = sphere.z
        texels[i * 4 + 3] = sphere.w
      }

      gl.bindTexture(target: GL_TEXTURE_2D, texture: sphereInfo)
      texels.withUnsafeBytes
      { buf in
        gl.texImage2D(target: GL_TEXTURE_2D,
                      level: 0,
                      internalFormat: GL_RGBA32F,
                      width: GLsizei(Self.maxSphereProbes),
                      height: 2,
                      border: 0,
                      format: GL_RGBA,
                      type: GL_FLOAT,
                      pixels: buf.baseAddress)
      }

      gl.bindTexture(target: GL_TEXTURE_2D, texture: 0)
    }

    /// A texture laid out like `sphereAtlas`, with every sphere probe's levels side by side.
    func makeSphereAtlas() -> GLuint
    {
      makeTexture(width: Self.octTile.x * Self.octTilesPerRow,
                  height: Self.octTile.y * Self.maxSphereProbes / Self.octTilesPerRow,
                  internalFormat: GLint(GL_RGBA16F))
    }

    func makeSHTexture() -> GLuint
    {
      makeTexture(width: Self.shTextureSize.x,
                  height: Self.shTextureSize.y,
                  internalFormat: GLint(GL_RGBA16F))
    }

    private func makeTexture(width: Int,
                             height: Int,
                             internalFormat: GLint) -> GLuint
    {
      var tex: GLuint = 0
      gl.genTextures(count: 1, textures: &tex)
      guard tex != 0 else { return 0 }

      gl.bindTexture(target: GL_TEXTURE_2D, texture: tex)
      gl.texParameter(target: GL_TEXTURE_2D,
                      pname: GL_TEXTURE_MIN_FILTER,
                      param: GLint(GL_LINEAR))
      gl.texParameter(target: GL_TEXTURE_2D,
                      pname: GL_TEXTURE_MAG_FILTER,
                      param: GLint(GL_LINEAR))
      gl.texParameter(target: GL_TEXTURE_2D,
                      pname: GL_TEXTURE_WRAP_S,
                      param: GLint(GL_CLAMP_TO_EDGE))
      gl.texParameter(target: GL_TEXTURE_2D,
                      pname: GL_TEXTURE_WRAP_T,
                      param: GLint(GL_CLAMP_TO_EDGE))
      gl.texImage2D(target: GL_TEXTURE_2D,
                    level: 0,
                    internalFormat: internalFormat,
                    width: GLsizei(width),
                    height: GLsizei(height),
                    border: 0,
                    format: GL_RGBA,
                    type: GL_FLOAT,
                    pixels: nil)
      gl.bindTexture(target: GL_TEXTURE_2D, texture: 0)

      return tex
    }

    private func fail(_ message: String) -> Bool
    {
      Akari.Log.error("probes", "\(message), light probes disabled")
      release()
      failed = true
      return false
    }
  }
}
