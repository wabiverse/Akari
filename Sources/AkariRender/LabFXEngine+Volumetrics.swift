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
import LabFX
import LabGL
import OpenUSDKit

public extension Akari.LabFXEngine
{
  internal struct Volumetrics
  {
    var stage: Pixar.HdAkariStageVolume?
    var world = Akari.StageWorld()
    /// The render settings a game asked for in place of the stage's own.
    var place: Akari.LabFXEngine.Place?
    /// The fog disturbers this frame, eight floats each, in the layout `HdAkariFogDisturbersAt` writes.
    var disturbers: [Float] = []
    var disturberTexture: GLuint = 0
    var emptySim: GLuint = 0
    var simRequest: (() -> Void)?
    var simPassActive = true
    var thisFrame = false
    var passesActive = true
    /// This frame's froxel grid, for the shadow pass volume usage tagging.
    var froxels: Akari.ShadowAtlas.VolumeFroxels?
    /// The volume uniforms this frame wants, and what the graph last got.
    var pending = SIMD4<Float>(repeating: 0)
    var pendingRange = SIMD4<Float>(repeating: 0)
    var uploaded = SIMD4<Float>(repeating: .nan)
    var uploadedRange = SIMD4<Float>(repeating: .nan)
    var pendingSunLevelBias: Float = 0
    var uploadedSunLevelBias: Float = .nan
    var boundFroxelDepth: GLuint = 0
    /// This is read by the `volume-integrate` callback.
    var grid = SIMD2<Int>(0, 0)
    var scatterTexture: GLuint = 0
    var integratedTexture: GLuint = 0
    /// This frame's view projection, and last frame's while its scatter is still valid history.
    var viewProjection = Akari.Matrix4.identity
    var previousViewProjection: Akari.Matrix4?
    /// The frames since the fog last started its history over.
    var sinceRestart = 0
  }

  private static let volumePassNames: [Pass] = [
    .volumeScatter,
    .volumeIntegrate,
  ]

  /// The froxel grid is 8x8 depth slices packed into the half resolution volume atlas.
  private static let volumeSliceColumns = 8
  private static let volumeAtlasScale = 2

  /// Turns on froxel volumetrics for this frame.
  func setVolumetrics(camera: Akari.Camera,
                      volume: VolumeSettings)
  {
    volumetrics.simRequest?()

    guard camera.projection[2, 3] < -0.5 else { return }
    let a = camera.projection[2, 2]
    let b = camera.projection[3, 2]

    let clipNear = abs(b / (a - 1))
    let clipFar = abs(a + 1) > 1e-7 ? abs(b / (a + 1)) : .infinity
    let reach = camera.world(meters: volume.maxDistance)
    let far = clipFar.isFinite ? min(clipFar, reach) : reach
    guard clipNear.isFinite, far.isFinite, far > clipNear else { return }

    let tileDivisor = Self.volumeAtlasScale * Self.volumeSliceColumns
    let grid = SIMD2<Float>(Float(max(sizes.half.width * 2 / tileDivisor, 1)),
                            Float(max(sizes.half.height * 2 / tileDivisor, 1)))

    let unitsPerMeter = camera.world(meters: 1)
    let density = max(volume.density, 0) / unitsPerMeter
    let haze = Float(max(usdVolume?.hazeDensity ?? 0, 0)) / unitsPerMeter
    guard density > 0 || haze > 0 else { return }
    applyFogShape(unitsPerMeter: unitsPerMeter,
                  haze: haze,
                  hazeStart: max(volume.hazeStart, 0) * unitsPerMeter)

    let gridSize = SIMD2<Int>(Int(grid.x), Int(grid.y))
    let gbufferPosition = runtime.texture(.gbuffer, named: .position)
    guard froxelVolume.reduceDepth(gbufferPosition: gbufferPosition,
                                   gridWidth: gridSize.x,
                                   gridHeight: gridSize.y,
                                   screenWidth: sizes.render.width,
                                   screenHeight: sizes.render.height)
    else { return }
    if froxelVolume.depthTexture != volumetrics.boundFroxelDepth
    {
      volumetrics.boundFroxelDepth = froxelVolume.depthTexture
      setSampler(.froxelDepth, volumetrics.boundFroxelDepth)
    }

    let sunLevelBias = max(volume.sunShadowLevelBias, 0)

    volumetrics.pending = SIMD4(density,
                                min(max(volume.anisotropy, -0.95), 0.95),
                                1,
                                volume.shadows ? 1 : 0)
    volumetrics.pendingRange = SIMD4(clipNear,
                                     far,
                                     grid.x,
                                     grid.y)
    volumetrics.pendingSunLevelBias = Float(sunLevelBias)
    volumetrics.grid = gridSize
    volumetrics.viewProjection = camera.projection * camera.view
    volumetrics.thisFrame = true
    volumetrics.froxels = Akari.ShadowAtlas.VolumeFroxels(gridWidth: gridSize.x,
                                                          gridHeight: gridSize.y,
                                                          near: clipNear,
                                                          far: far,
                                                          inverseProjection: camera.projection.inverse(),
                                                          depthTexture: froxelVolume.depthTexture,
                                                          sunLevelBias: sunLevelBias)
  }

  /// The fog's noise, flow, ground layer and disturbers for the scatter pass, all in world units.
  private func applyFogShape(unitsPerMeter: Float,
                             haze: Float,
                             hazeStart: Float)
  {
    let stage = usdVolume
    let amount = Float(min(max(stage?.noiseAmount ?? 0, 0), 1))
    let scale = Float(max(stage?.noiseScale ?? 1.5, 0.01)) * unitsPerMeter
    let octaves = Float(min(max(stage?.noiseOctaves ?? 4, 1), 6))
    let swirl = Float(min(max(stage?.swirl ?? 0, 0), 1))
    let wind = SIMD3(Float(stage?.windX ?? 0), Float(stage?.windY ?? 0), Float(stage?.windZ ?? 0)) * unitsPerMeter
    let falloff = Float(max(stage?.heightFalloff ?? 0, 0)) * unitsPerMeter
    let count = min(volumetrics.disturbers.count / 8, Self.maxFogDisturbers)
    setVector(.volumeNoise, SIMD4(amount,
                                  scale,
                                  octaves,
                                  swirl))
    setVector(.volumeFlow, SIMD4(wind, Float(stage?.seconds ?? 0)))
    setVector(.volumeLayer, SIMD4(Float(stage?.floorHeight ?? 0),
                                  falloff,
                                  haze,
                                  Float(count)))
    setVector(.volumeLook, SIMD4(Float(max(stage?.ambient ?? 1, 0)),
                                 Float(max(stage?.sunScatter ?? 1, 0)),
                                 hazeStart,
                                 0))
    fogSim.computeVisibility(lights: Array(pointLights.lit.prefix(4)))

    if volumetrics.disturberTexture == 0
    {
      gl.genTextures(count: 1, textures: &volumetrics.disturberTexture)
      gl.bindTexture(target: GL_TEXTURE_2D, texture: volumetrics.disturberTexture)
      gl.texParameter(target: GL_TEXTURE_2D,
                      pname: GL_TEXTURE_MIN_FILTER,
                      param: GLint(GL_NEAREST))
      gl.texParameter(target: GL_TEXTURE_2D,
                      pname: GL_TEXTURE_MAG_FILTER,
                      param: GLint(GL_NEAREST))
      gl.texImage2D(target: GL_TEXTURE_2D,
                    level: 0,
                    internalFormat: GL_RGBA32F,
                    width: 2,
                    height: GLsizei(Self.maxFogDisturbers),
                    border: 0,
                    format: GL_RGBA,
                    type: GL_FLOAT,
                    pixels: nil)
    }

    if count > 0
    {
      var texels = Array(volumetrics.disturbers.prefix(count * 8))

      // The radii arrive in meters.
      for i in 0 ..< count
      {
        texels[i * 8 + 3] *= unitsPerMeter
      }

      gl.bindTexture(target: GL_TEXTURE_2D, texture: volumetrics.disturberTexture)
      gl.texSubImage2D(target: GL_TEXTURE_2D,
                       level: 0,
                       xOffset: 0,
                       yOffset: 0,
                       width: 2,
                       height: GLsizei(count),
                       format: GL_RGBA,
                       type: GL_FLOAT,
                       pixels: texels)
    }

    setSampler(.fogDisturbers, volumetrics.disturberTexture)

    var simTexture = fogSim.isActive ? fogSim.texture : 0
    if simTexture == 0
    {
      if volumetrics.emptySim == 0
      {
        gl.genTextures(count: 1, textures: &volumetrics.emptySim)
        gl.bindTexture(target: GLenum(GL_TEXTURE_3D), texture: volumetrics.emptySim)
        gl.texImage3D(target: GLenum(GL_TEXTURE_3D),
                      level: 0,
                      internalFormat: GLint(GL_R16F),
                      width: 1,
                      height: 1,
                      depth: 1,
                      border: 0,
                      format: GLenum(GL_RED),
                      type: GLenum(GL_HALF_FLOAT),
                      pixels: [UInt16(0)])
      }

      simTexture = volumetrics.emptySim
    }

    runtime.setUniform(.fogSim,
                       type: GLenum(GL_SAMPLER_3D),
                       data: &simTexture)
    var simVelocity = fogSim.isActive
      && fogSim.velocityTexture != 0 ? fogSim.velocityTexture : volumetrics.emptySim
    runtime.setUniform(.fogSimVelocity,
                       type: GLenum(GL_SAMPLER_3D),
                       data: &simVelocity)
    var simVisibility = fogSim.isActive
      && fogSim.visibilityTexture != 0 ? fogSim.visibilityTexture : volumetrics.emptySim
    runtime.setUniform(.fogSimVisibility,
                       type: GLenum(GL_SAMPLER_3D),
                       data: &simVisibility)
    setVector(.fogSimMin, SIMD4(fogSim.boundsMin, fogSim.isActive ? 1 : 0))
    setVector(.fogSimMax, SIMD4(fogSim.boundsMax, fogSim.densityCellSize))
    if fogSim.isActive != volumetrics.simPassActive
    {
      runtime.setPassActive(.fogSimMarch, active: fogSim.isActive)
      runtime.setPassActive(.fogSimComposite, active: fogSim.isActive)
      volumetrics.simPassActive = fogSim.isActive
    }
  }

  internal static let maxFogDisturbers = 8

  /// Brings the fog simulation to this frame. It runs inside the next render once the gpu is up.
  var fogSimRequest: (() -> Void)?
  {
    get { volumetrics.simRequest }
    set { volumetrics.simRequest = newValue }
  }

  /// The fog disturbers the stage authors this frame, eight floats each.
  var usdFogDisturbers: [Float]
  {
    get { volumetrics.disturbers }
    set { volumetrics.disturbers = newValue }
  }

  /// The shape of the fog that the stage's render settings prim authors this frame, which takes precedence over the
  /// render settings' own.
  var usdVolume: Pixar.HdAkariStageVolume?
  {
    get { volumetrics.stage }
    set { volumetrics.stage = newValue }
  }

  /// The sky and fog the stage authors this frame, which take precedence over the render settings' own.
  var usdWorld: Akari.StageWorld
  {
    get { volumetrics.world }
    set { volumetrics.world = newValue }
  }

  /// The render settings prim of the place a game has gone to, and how far it is on its way to the next one.
  struct Place: Equatable, Sendable
  {
    public var settings: String
    public var next: String?
    /// How far the settings have blended into the next place's, from 0 to 1.
    public var share: Float

    public init(settings: String,
                next: String? = nil,
                share: Float = 0)
    {
      self.settings = settings
      self.next = next
      self.share = share
    }
  }

  /// The place the sky, the fog and the rest are read for, or nil for the render settings the stage names.
  var place: Place?
  {
    get { volumetrics.place }
    set { volumetrics.place = newValue }
  }

  /// Takes the sky and fog the stage authors at `timeCode`.
  func syncWorld(_ stage: UsdStage,
                 at timeCode: Double)
  {
    func prim(_ path: String?) -> Sdf.Path?
    {
      path.map { Sdf.Path($0) }.flatMap { stage.GetPrimAtPath($0).IsValid() ? $0 : nil }
    }
    let settings = prim(place?.settings) ?? Akari.StageWorld.settingsPath(stage)
    var world = Akari.StageWorld(stage, settings, at: timeCode)
    var volume = Pixar.HdAkariStageVolumeAt(stage, settings ?? Sdf.Path(), timeCode)
    if let place, place.share > 0, let next = prim(place.next)
    {
      world = world.mixed(toward: Akari.StageWorld(stage, next, at: timeCode),
                          by: place.share)
      volume = Self.mixed(volume,
                          toward: Pixar.HdAkariStageVolumeAt(stage, next, timeCode),
                          by: Double(place.share))
    }
    worldTime = timeCode
    usdWorld = world
    usdVolume = volume
    syncDomeVisibility(stage, at: timeCode)
  }

  /// Returns the fog `share` of the way from one shape to another, with whatever isn't a number from the nearer one.
  private static func mixed(_ a: Pixar.HdAkariStageVolume,
                            toward b: Pixar.HdAkariStageVolume,
                            by share: Double) -> Pixar.HdAkariStageVolume
  {
    let numbers: [WritableKeyPath<Pixar.HdAkariStageVolume, Double>] = [
      \.density,
      \.anisotropy,
      \.maxDistance,
      \.noiseAmount,
      \.noiseScale,
      \.noiseOctaves,
      \.windX,
      \.windY,
      \.windZ,
      \.swirl,
      \.heightFalloff,
      \.floorHeight,
      \.hazeDensity,
      \.ambient,
      \.sunScatter,
      \.seconds,
    ]
    var out = share < 0.5 ? a : b
    for number in numbers
    {
      out[keyPath: number] = a[keyPath: number] + (b[keyPath: number] - a[keyPath: number]) * share
    }
    return out
  }

  internal func attachVolumetrics()
  {
    runtime.setPassCallback(.volumeIntegrate,
                            callback: akariVolumeIntegrateCallback,
                            userdata: Unmanaged.passUnretained(self).toOpaque())
  }

  /// Pushes this frame's volume state into the graph before it renders.
  internal func syncVolumetrics()
  {
    let thisFrame = volumetrics.thisFrame
    if thisFrame != volumetrics.passesActive
    {
      setPasses(Self.volumePassNames, active: thisFrame)
      volumetrics.passesActive = thisFrame
      volumetrics.previousViewProjection = nil
    }

    let volume = thisFrame ? volumetrics.pending : .zero
    if volume != volumetrics.uploaded
    {
      setVector(.volume, volume)
      volumetrics.uploaded = volume
    }

    if thisFrame
    {
      if volumetrics.pendingRange != volumetrics.uploadedRange
      {
        setVector(.volumeRange, volumetrics.pendingRange)
        volumetrics.uploadedRange = volumetrics.pendingRange
      }

      if volumetrics.pendingSunLevelBias != volumetrics.uploadedSunLevelBias
      {
        setFloat(.volumeSunLevelBias, volumetrics.pendingSunLevelBias)
        volumetrics.uploadedSunLevelBias = volumetrics.pendingSunLevelBias
      }

      let previous = froxelVolume.hasHistory ? volumetrics.previousViewProjection : nil
      setSampler(.froxelHistory, froxelVolume.historyTexture)
      setMatrix(.volumePrevViewProj, previous ?? volumetrics.viewProjection)

      // the first frames after a restart average evenly, so the noise of the first one is gone within a few
      volumetrics.sinceRestart = previous == nil ? 0 : volumetrics.sinceRestart + 1
      setFloat(.volumeHistory, previous == nil ? 0 : max(0.1, 1 / Float(volumetrics.sinceRestart + 1)))
      volumetrics.previousViewProjection = volumetrics.viewProjection
      volumetrics.scatterTexture = runtime.texture(.volumeScatter, named: .volumeScatter)
      volumetrics.integratedTexture = runtime.texture(.volumeIntegrated, named: .volumeIntegrated)
    }
  }

  fileprivate func integrateVolume()
  {
    froxelVolume.integrate(scatter: volumetrics.scatterTexture,
                           integrated: volumetrics.integratedTexture,
                           gridWidth: volumetrics.grid.x,
                           gridHeight: volumetrics.grid.y)
  }
}

private func akariVolumeIntegrateCallback(_ userdata: UnsafeMutableRawPointer?,
                                          _: Int32,
                                          _: Int32)
{
  guard let userdata else { return }
  Unmanaged<Akari.LabFXEngine>.fromOpaque(userdata).takeUnretainedValue().integrateVolume()
}
