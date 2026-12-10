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
import LabGL
import simd

extension Akari.LabFXEngine
{
  /// where one glass light's maps sit this frame, used by its maps, caustic trace and splat
  struct GlassFrame
  {
    /// the light's tile in the glass atlases, see `GlassAtlas`
    var tile: Int
    var matrix: Akari.Matrix4

    /// the direction toward the sun with w 0, or the local light's position with w 1
    var light: SIMD4<Float>

    /// the tangent of the sun's angular radius or the local light's radius, which blurs its caustics
    var size: Float

    /// how far a light bundle travels past the glass looking for somewhere to land
    var reach: Float

    /// a local light's color and intensity in rgb and its squared reach in w, 0 for the sun
    var strength: SIMD4<Float> = .zero

    /// a local light's emitting shape that its caustics sample a point of each frame
    var shape: (x: SIMD4<Float>, y: SIMD4<Float>) = (.zero, .zero)

    /// the usdlux shaping the caustics of a local light fall off with
    var emission = Emission()

    /// how much shadowed light a local light puts on screen, playback traces the caustics of the strongest ones
    var importance: Float = 0

    struct Emission
    {
      var axisFocus = SIMD4<Float>(0,
                                   0,
                                   -1,
                                   0)
      var tintCutoff = SIMD4<Float>(0,
                                    0,
                                    0,
                                    .pi)
      var edge = SIMD4<Float>(.pi,
                              0,
                              0,
                              0)
    }
  }

  /// the glass atlases and gbuffer textures the caustic trace reads, looked up before the graph runs
  struct GlassTextures
  {
    var near: (surface: GLuint, normal: GLuint) = (0, 0)
    var far: (surface: GLuint, normal: GLuint) = (0, 0)
    var transmit: (near: GLuint, behind: GLuint) = (0, 0)
    var behindNear: (surface: GLuint, normal: GLuint) = (0, 0)
    var behindFar: (surface: GLuint, normal: GLuint) = (0, 0)
    var gbuffer: (position: GLuint, normal: GLuint) = (0, 0)
  }

  /// most glass objects that dim the sky light under them
  static let maxGlassOccluders = 32

  /// how many frames a moving camera spreads one retrace of every local glass light over
  static let movingTraceShare = 3

  /// how far a final render softens the glass caustics in meters, its samples already average most of it
  static let finalCausticSoftening: Float = 0.012

  /// each glass as a sphere the size of its bounds with the light it lets through, a row of two texels each
  private func uploadGlassOccluders(_ glass: [(min: SIMD3<Float>, max: SIMD3<Float>)],
                                    tints: [SIMD4<Float>])
  {
    if transparency.glassOccluders == 0
    {
      gl.genTextures(count: 1, textures: &transparency.glassOccluders)
      gl.bindTexture(target: GL_TEXTURE_2D, texture: transparency.glassOccluders)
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
                    height: GLsizei(Self.maxGlassOccluders),
                    border: 0,
                    format: GL_RGBA,
                    type: GL_FLOAT,
                    pixels: nil)
    }

    let count = min(glass.count, tints.count, Self.maxGlassOccluders)
    var texels: [Float] = []
    for i in 0 ..< count
    {
      let center = (glass[i].min + glass[i].max) * 0.5
      let half = (glass[i].max - glass[i].min) * 0.5
      let radius = cbrt(max(half.x * half.y * half.z, 1e-9))

      // one side lets through the same as in the glass maps, then both sides and the light reflecting away
      let opacity = tints[i].w
      let color = SIMD3(tints[i].x, tints[i].y, tints[i].z)
      let side = (1 - opacity) * (SIMD3<Float>(repeating: 1) + (color - 1) * (1 - opacity))
      let through = side * side * 0.92
      texels += [
        center.x,
        center.y,
        center.z,
        radius,
        through.x,
        through.y,
        through.z,
        0,
      ]
    }

    if !texels.isEmpty
    {
      gl.bindTexture(target: GL_TEXTURE_2D, texture: transparency.glassOccluders)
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

    setSampler(.glassOccluders, transparency.glassOccluders)
    setFloat(.glassOccluderCount, Float(count))
  }

  /// fits glass maps around transparent meshes for the sun and each shadowed light that reaches them, a tile each
  func applyGlassShadow(sun: SIMD3<Float>,
                        sunAngle: Float,
                        castsShadows: Bool)
  {
    typealias Atlas = Akari.RenderGraph.GlassAtlas

    let glass = castsShadows ? geometry.deformer.glassBounds : []
    uploadGlassOccluders(glass, tints: geometry.deformer.glassTints)
    var frames: [GlassFrame] = []
    var slots: UInt32 = 0
    if !glass.isEmpty
    {
      let reach = Self.glassReach(glass)
      if var matrix = Self.sunGlassMatrix(glass, toSun: sun)
      {
        // each final render sample shifts the map by part of a texel, so the stair steps average out
        if let sample = causticLightSample
        {
          let texel = 2 / Float(Atlas.tile)
          let shift = (sample.point - 0.5) * texel
          matrix = Akari.Matrix4.translation(SIMD3(shift.x, shift.y, 0)) * matrix
        }

        frames.append(GlassFrame(tile: Atlas.sunTile,
                                 matrix: matrix,
                                 light: SIMD4(simd_normalize(sun), 0),
                                 size: tan(sunAngle),
                                 reach: reach))
      }

      // shadowed lights come first in slot order and only they shadow the glass besides the sun
      for (slot, light) in pointLights.shadowed.prefix(Atlas.localLights).enumerated()
      {
        let lightReach = Self.shadingReach(light)
        guard
          lightReach > 0,
          Self.distanceSquared(glass, to: light.position) < lightReach,
          let matrix = Self.localGlassMatrix(glass,
                                             from: light.position,
                                             reach: lightReach,
                                             axis: light.axis)
        else { continue }

        let strength = light.color * light.intensity * Self.crossSection(light)
        frames.append(GlassFrame(tile: Atlas.localTile(slot: slot),
                                 matrix: matrix,
                                 light: SIMD4(light.position, 1),
                                 size: Self.extent(light),
                                 reach: reach,
                                 strength: SIMD4(strength, lightReach),
                                 shape: Self.shape(light),
                                 emission: Self.emission(light),
                                 importance: slot < pointLights.slots.count ? pointLights.importance[pointLights.slots[slot]] ?? 0 : 0))
        slots |= 1 << UInt32(slot)
      }
    }

    let hasSun = frames.contains { $0.tile == Atlas.sunTile }

    // the view through the glass is traced whenever there is glass, lit or not
    let lens = geometry.deformer.hasGlass && !geometry.dynamicBatch.isEmpty

    // a still shot keeps the maps, views and caustics it has while the glass, lights, view and scene stay put
    let key = causticKey(frames)
    let moving = key != transparency.causticKey

    // the viewport traces from points across each light like a final render, a still view averages them all
    let walk = causticLightSample == nil ? viewportCausticSamples : 0
    if moving { transparency.causticsWalked = 0 }

    // a local light's caustics fade to nothing at its reach, so one whose reach misses the view adds nothing to any pixel
    let local = frames.filter { $0.tile != Atlas.sunTile }
    let reaching = Set(local.filter { reachesView($0) }.map(\.tile))
    let entered = reaching.subtracting(transparency.reachingTiles)
    transparency.reachingTiles = reaching
    var seen = reaching

    // playback traces only the lights lighting the view most, picked when playback starts and again on the frame after a cut
    // in between a picked light keeps its caustics while it reaches the view and only a light just coming into view takes a free place
    let limit = isPlaying
      && !isFinalRender
      && causticLightSample == nil ? playbackCausticLights : 0
    if limit > 0
    {
      let picks = temporal.sinceReset == 0 ? nil : transparency.playbackCausticTiles
      let kept = picks.map { $0.intersection(reaching) } ?? []
      let candidates = picks == nil ? reaching : entered.subtracting(kept)
      let ranked = local.filter { candidates.contains($0.tile) }.sorted { $0.importance > $1.importance }
      seen = kept.union(ranked.prefix(max(limit - kept.count, 0)).map(\.tile))
      transparency.playbackCausticTiles = seen
    }
    else
    {
      transparency.playbackCausticTiles = nil
    }
    let limited = seen != reaching

    // only a frame drawn in full from every light is held, and a final render traces every sample
    let held = transparency.causticsTraced
      && !moving
      && transparency.causticsFull
      && causticLightSample == nil
      && transparency.causticsWalked >= walk
      && seen == transparency.splatTiles
    if !held { transparency.causticsFull = !moving && !limited }
    transparency.causticKey = key

    // the glass maps are drawn from each light, so a moving camera keeps them until the glass, a light or a material changes
    let mapKey = glassMapKey(frames)
    let refreshes = !frames.isEmpty && !held
    let assembling = geometry.deformer.drawBounded.contains(false)
    let wantsMaps = refreshes
      && (mapKey != transparency.glassMapKey
        || !transparency.glassMapsDrawn
        || assembling)

    // maps whose files are ready stream in instead of being drawn, and maps the atlases hold stay while they still match
    let streamed = streamGlassMaps(frames,
                                   drawsMaps: wantsMaps,
                                   assembling: assembling)
    let drawsMaps = streamed.draws

    let entering = seen.subtracting(transparency.splatTiles)
    transparency.splatTiles = seen

    // rays land in world space, so while only the camera moves each light retraces in turn and the rest splat their last rays
    transparency.tracedTiles = seen
    if moving, !refreshes, causticLightSample == nil, local.count > 1
    {
      let turn = Int(transparency.traceTurn % UInt64(Self.movingTraceShare))
      let share = Set(local.enumerated().filter { $0.offset % Self.movingTraceShare == turn }.map(\.element.tile))
      transparency.tracedTiles = seen.intersection(share.union(entering))
      transparency.traceTurn &+= 1
    }
    transparency.glassMapKey = mapKey
    if drawsMaps || streamed.loaded { transparency.glassRangesStale = true }
    transparency.glassMapsDrawn = transparency.glassMapsDrawn && !frames.isEmpty
      || drawsMaps
      || streamed.loaded
    transparency.causticsTraced = transparency.causticsTraced || !frames.isEmpty

    // a still view counts its points from where it stopped, a moving one keeps stepping through them
    var blend: Float = 0
    transparency.walkSample = nil
    if walk > 0, !frames.isEmpty
    {
      if held
      {
        blend = -1
      }
      else
      {
        let step = moving ? transparency.causticSteps % UInt64(walk) : UInt64(transparency.causticsWalked)
        let point = SIMD2(Akari.RenderEngine.halton(step + 1, 5), Akari.RenderEngine.halton(step + 1, 7))
        transparency.walkSample = (point, 1 / Float(walk).squareRoot())
        transparency.causticSteps &+= 1
        if !moving
        {
          // what is already blended counts as one point, so stopping never pops
          transparency.causticsWalked += 1
          blend = 1 / Float(transparency.causticsWalked + 1)
        }
      }
    }

    // a still view averages its upscaled glass, any edit starts it over and a moving view skips it
    let sweep = viewportCausticSamples
    transparency.stillGlass = moving
      || !lens
      || causticLightSample != nil
      || sweep == 0 ? 0 : transparency.stillGlass + 1
    let still = transparency.stillGlass > 1 ? max(1 / Float(transparency.stillGlass), 1 / Float(sweep)) : 1
    setVector(.glassStill, SIMD4(still,
                                 0,
                                 0,
                                 0))
    setGlassPasses([
      .glassStill,
      .glassStillApply,
      .glassStillHistory,
    ], active: transparency.stillGlass >= 1)

    // the views are drawn with this frame's jitter, holding an older one would shift the refraction
    setGlassPasses([
      .glassFrontView,
      .glassBackView,
      .glassBehindFrontView,
      .glassBehindBackView,
    ],
    active: lens)

    // the upscaler reads depth and motion every frame, so the glass joins them even while the rest is held
    setGlassPasses([.glassUpscaleDepth], active: lens)

    // what lies behind the glass changes with the frame even when the glass holds still
    setGlassPasses([.transparentBehind], active: lens)
    setGlassPasses([
      .glassNear,
      .glassFar,
      .glassBehindNear,
      .glassBehindFar,
      .glassTransmit,
    ],
    active: drawsMaps)
    setGlassPasses([.glassStore], active: !glassStore.pending.isEmpty || !glassStore.staged.isEmpty)
    setGlassPasses([.glassSunTrace, .glassSunCaustics], active: hasSun && !held)
    setGlassPasses([.glassLocalTrace, .glassLocalCaustics], active: slots != 0 && !held)

    // the blend over frames runs while there are caustics, held ones too, so a still view settles on them
    setGlassPasses([
      .glassCausticTemporal,
      .glassCausticHistory,
    ], active: hasSun || slots != 0)
    setVector(.glass, SIMD4(hasSun ? 1 : 0,
                            slots != 0 ? 1 : 0,
                            lens ? 1 : 0,
                            blend))
    setVector(.causticSoft, SIMD4(causticLightSample == nil ? 0.05 : Self.finalCausticSoftening,
                                  0,
                                  0,
                                  0))

    uploadGlassLights(frames)

    if !frames.isEmpty
    {
      transparency.glassTextures = GlassTextures(
        near: (texture(Akari.RenderGraph.GlassNearBuffer.glassNear.ref), texture(Akari.RenderGraph.GlassNearBuffer.glassNearNormal.ref)),
        far: (texture(Akari.RenderGraph.GlassFarBuffer.glassFar.ref), texture(Akari.RenderGraph.GlassFarBuffer.glassFarNormal.ref)),
        transmit: (texture(Akari.RenderGraph.GlassTransmitBuffer.glassTransmit.ref),
                   texture(Akari.RenderGraph.GlassTransmitBuffer.glassTransmitBehind.ref)),
        behindNear: (texture(Akari.RenderGraph.GlassBehindNearBuffer.glassBehindNear.ref),
                     texture(Akari.RenderGraph.GlassBehindNearBuffer.glassBehindNearNormal.ref)),
        behindFar: (texture(Akari.RenderGraph.GlassBehindFarBuffer.glassBehindFar.ref),
                    texture(Akari.RenderGraph.GlassBehindFarBuffer.glassBehindFarNormal.ref)),
        gbuffer: (texture(Akari.RenderGraph.GBuffer.position.ref), texture(Akari.RenderGraph.GBuffer.normal.ref))
      )
    }

    transparency.glass = frames
    glassMaps.upload(frames)
    glassCaustics.advance()

    // every other light shadows the glass through the shadow maps
    shadowAtlas.glassSun = hasSun
    shadowAtlas.glassSlots = slots
  }

  /// forgets the glass views and caustics so the next frame draws them again after the buffers are rebuilt
  func forgetGlassViews()
  {
    transparency.causticKey = 0
    transparency.causticsFull = false
    transparency.glassMapsDrawn = false
  }

  /// whether a local light's reach, past which its caustics fade to zero, touches the frustum the gbuffer was drawn with
  private func reachesView(_ frame: GlassFrame) -> Bool
  {
    guard frame.strength.w > 0 else { return true }

    let m = (transparency.projection * transparency.view).simd
    func row(_ i: Int) -> SIMD4<Float>
    {
      SIMD4(m.columns.0[i],
            m.columns.1[i],
            m.columns.2[i],
            m.columns.3[i])
    }

    let center = SIMD3(frame.light.x, frame.light.y, frame.light.z)
    let radius = frame.strength.w.squareRoot() * 1.02 + 1e-3
    let planes = [
      row(3) + row(0),
      row(3) - row(0),
      row(3) + row(1),
      row(3) - row(1),
      row(3),
    ]
    for plane in planes
    {
      let normal = SIMD3(plane.x, plane.y, plane.z)
      let length = Akari.Math.length(normal)
      guard length > 1e-12 else { continue }

      if (Akari.Math.dot(normal, center) + plane.w) / length < -radius { return false }
    }

    return true
  }

  /// a hash of everything the glass maps are drawn from, the glass, its materials and each light's tile and matrix
  private func glassMapKey(_ frames: [GlassFrame]) -> UInt64
  {
    var hash: UInt64 = 0xCBF2_9CE4_8422_2325
    func mix(_ value: UInt64)
    {
      hash = (hash ^ value) &* 0x100_0000_01B3
    }

    func mix(_ value: Float)
    {
      mix(UInt64(value.bitPattern))
    }

    mix(lastGeometryRevision)
    mix(sceneEdits)
    if water != nil { mix(Float(transparency.waterTime)) }
    mix(UInt64(frames.count))
    for frame in frames
    {
      mix(UInt64(frame.tile))
      frame.matrix.withUnsafeFloats
      {
        for float in $0
        {
          mix(float)
        }
      }
      for lane in 0 ..< 4
      {
        mix(frame.light[lane])
      }
    }

    return hash
  }

  private func causticKey(_ frames: [GlassFrame]) -> UInt64
  {
    var hash: UInt64 = 0xCBF2_9CE4_8422_2325
    func mix(_ value: UInt64)
    {
      hash = (hash ^ value) &* 0x100_0000_01B3
    }

    func mix(_ value: Float)
    {
      mix(UInt64(value.bitPattern))
    }
    func mix(_ value: SIMD4<Float>)
    {
      for lane in 0 ..< 4
      {
        mix(value[lane])
      }
    }
    func mix(_ value: Akari.Matrix4)
    {
      value.withUnsafeFloats
      {
        for float in $0
        {
          mix(float)
        }
      }
    }

    mix(lastGeometryRevision)
    mix(sceneEdits)
    if water != nil { mix(Float(transparency.waterTime)) }
    mix(UInt64(frames.count))
    for frame in frames
    {
      mix(UInt64(frame.tile))
      mix(frame.matrix)
      mix(frame.light)
      mix(frame.size)
      mix(frame.reach)
      mix(frame.strength)
      mix(frame.shape.x)
      mix(frame.shape.y)
      mix(frame.emission.axisFocus)
      mix(frame.emission.tintCutoff)
      mix(frame.emission.edge)
    }

    mix(transparency.view)
    mix(transparency.projection.simd[0][0])
    mix(transparency.projection.simd[1][1])
    mix(UInt64(sizes.half.width))
    mix(UInt64(sizes.half.height))

    return hash
  }

  private func setGlassPasses(_ passes: [Pass],
                              active: Bool)
  {
    for pass in passes where transparency.glassPassesActive[pass] != active
    {
      runtime.setPassActive(pass, active: active)
      transparency.glassPassesActive[pass] = active
    }
  }

  /// each glass light's map matrix, whether it ran, its size and its light, one row per tile for the lighting pass
  private func uploadGlassLights(_ frames: [GlassFrame])
  {
    typealias Atlas = Akari.RenderGraph.GlassAtlas

    if transparency.glassLights == 0
    {
      gl.genTextures(count: 1, textures: &transparency.glassLights)
      gl.bindTexture(target: GL_TEXTURE_2D, texture: transparency.glassLights)
      gl.texParameter(target: GL_TEXTURE_2D,
                      pname: GL_TEXTURE_MIN_FILTER,
                      param: GLint(GL_NEAREST))
      gl.texParameter(target: GL_TEXTURE_2D,
                      pname: GL_TEXTURE_MAG_FILTER,
                      param: GLint(GL_NEAREST))
      gl.texImage2D(target: GL_TEXTURE_2D,
                    level: 0,
                    internalFormat: GL_RGBA32F,
                    width: GLsizei(Atlas.dataWidth),
                    height: GLsizei(Atlas.tiles),
                    border: 0,
                    format: GL_RGBA,
                    type: GL_FLOAT,
                    pixels: nil)
    }

    guard transparency.glassLights != 0 else { return }

    let stride = Atlas.dataWidth * 4
    var texels = [Float](repeating: 0, count: Atlas.tiles * stride)
    for frame in frames
    {
      let row = frame.tile * stride
      frame.matrix.withUnsafeFloats
      { floats in for i in 0 ..< 16
        {
          texels[row + i] = floats[i]
        }
      }
      texels[row + 16] = 1
      texels[row + 17] = frame.size
      for i in 0 ..< 4
      {
        texels[row + 20 + i] = frame.light[i]
      }
    }

    gl.bindTexture(target: GL_TEXTURE_2D, texture: transparency.glassLights)
    gl.texSubImage2D(target: GL_TEXTURE_2D,
                     level: 0,
                     xOffset: 0,
                     yOffset: 0,
                     width: GLsizei(Atlas.dataWidth),
                     height: GLsizei(Atlas.tiles),
                     format: GL_RGBA,
                     type: GL_FLOAT,
                     pixels: texels)
    setSampler(.glassLights, transparency.glassLights)
  }

  /// the squared distance a point light reaches before the lighting pass stops shading it
  private static func shadingReach(_ light: Akari.Lux.PointLight) -> Float
  {
    guard light.intensity > 0, light.color.max() > 0 else { return 0 }
    return light.radius * light.radius * light.intensity * light.color.max() * 1000
  }

  /// the light area facing the glass, the same area the lighting pass uses
  private static func crossSection(_ light: Akari.Lux.PointLight) -> Float
  {
    if light.halfWidth != .zero { return 4 * simd_length(light.halfWidth) * simd_length(light.halfHeight) }
    if light.halfAxis != .zero { return 4 * light.tubeRadius * simd_length(light.halfAxis) + .pi * light.tubeRadius * light.tubeRadius }
    return .pi * light.radius * light.radius
  }

  /// how far a light reaches from its center, it softens glass shadows and caustics like light size softens opaque shadows
  private static func extent(_ light: Akari.Lux.PointLight) -> Float
  {
    let tube = simd_length(light.halfAxis) + light.tubeRadius
    let rect = simd_length(light.halfWidth + light.halfHeight)
    return max(light.radius, tube, rect)
  }

  /// a light's emitting shape for its caustics, see `GlassFrame.shape`
  private static func shape(_ light: Akari.Lux.PointLight) -> (x: SIMD4<Float>, y: SIMD4<Float>)
  {
    if light.halfWidth != .zero { return (SIMD4(light.halfWidth, 0), SIMD4(light.halfHeight, 0)) }
    if light.halfAxis != .zero { return (SIMD4(light.halfAxis, light.tubeRadius), .zero) }
    return (SIMD4(0,
                  0,
                  0,
                  light.radius), .zero)
  }

  /// a light's shaping for its caustics, the values the lighting pass reads from its row of the light texture
  private static func emission(_ light: Akari.Lux.PointLight) -> GlassFrame.Emission
  {
    let flat = light.halfWidth != .zero && !light.twoSided
    return GlassFrame.Emission(axisFocus: SIMD4(light.axis, light.axisFocus),
                               tintCutoff: SIMD4(light.focusTint, light.coneCutoff),
                               edge: SIMD4(light.coneSmoothStart,
                                           flat ? 1 : 0,
                                           0,
                                           0))
  }

  /// returns how wide a box looks from a point as its half diagonal over its distance
  private static func angularSize(_ box: (min: SIMD3<Float>, max: SIMD3<Float>),
                                  from point: SIMD3<Float>) -> Float
  {
    simd_length(box.max - box.min) * 0.5 / max(simd_distance(point, (box.min + box.max) * 0.5), 1e-6)
  }

  /// the squared distance from `point` to the nearest of `bounds`
  private static func distanceSquared(_ bounds: [(min: SIMD3<Float>, max: SIMD3<Float>)],
                                      to point: SIMD3<Float>) -> Float
  {
    bounds.map { simd_distance_squared(point, simd_clamp(point, $0.min, $0.max)) }.min() ?? .greatestFiniteMagnitude
  }

  /// how far past the glass light bundles look for a surface, a few times the size of the glass
  private static func glassReach(_ glass: [(min: SIMD3<Float>, max: SIMD3<Float>)]) -> Float
  {
    let lo = glass.reduce(SIMD3<Float>(repeating: .greatestFiniteMagnitude)) { pointwiseMin($0, $1.min) }
    let hi = glass.reduce(-SIMD3<Float>(repeating: .greatestFiniteMagnitude)) { pointwiseMax($0, $1.max) }
    return simd_length(hi - lo) * 4
  }

  /// every corner of `bounds`
  private static func corners(_ bounds: [(min: SIMD3<Float>, max: SIMD3<Float>)]) -> [SIMD3<Float>]
  {
    bounds.flatMap
    { box in
      (0 ..< 8).map
      { corner in
        SIMD3(corner & 1 == 0 ? box.min.x : box.max.x,
              corner & 2 == 0 ? box.min.y : box.max.y,
              corner & 4 == 0 ? box.min.z : box.max.z)
      }
    }
  }

  /// a basis whose z is `forward` with x and y across it
  private static func basis(facing forward: SIMD3<Float>) -> (right: SIMD3<Float>, up: SIMD3<Float>)
  {
    let helper: SIMD3<Float> = abs(forward.y) < 0.99 ? [0, 1, 0] : [1, 0, 0]
    let right = simd_normalize(simd_cross(helper, forward))
    return (right, simd_cross(forward, right))
  }

  /// an orthographic box around the glass facing the sun, nearest glass at depth 1 for the reversed depth test
  static func sunGlassMatrix(_ glass: [(min: SIMD3<Float>, max: SIMD3<Float>)],
                             toSun sun: SIMD3<Float>) -> Akari.Matrix4?
  {
    guard simd_length_squared(sun) > 0 else { return nil }

    let toSun = simd_normalize(sun)
    let (right, up) = basis(facing: toSun)

    // x and y across the light, z is the distance along it away from the sun
    var lo = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
    var hi = -lo
    for corner in corners(glass)
    {
      let local = SIMD3(simd_dot(corner, right), simd_dot(corner, up), -simd_dot(corner, toSun))
      lo = pointwiseMin(lo, local)
      hi = pointwiseMax(hi, local)
    }

    let pad = (hi - lo) * 0.02 + 1e-3
    lo -= pad
    hi += pad
    let extent = hi - lo
    guard extent.x.isFinite, extent.y.isFinite, extent.z.isFinite else { return nil }

    let scale = SIMD3(2 / extent.x, 2 / extent.y, 1 / extent.z)
    return Akari.Matrix4(simd_float4x4(rows: [
      SIMD4(right * scale.x, -lo.x * scale.x - 1),
      SIMD4(up * scale.y, -lo.y * scale.y - 1),
      SIMD4(toSun * scale.z, 1 + lo.z * scale.z),
      SIMD4<Float>(0, 0, 0, 1),
    ]))
  }

  /// past about 75 degrees off axis the map would stretch the glass too thin to be worth drawing
  private static let maxGlassSpread: Float = 4

  /// returns the near distance and spread a frustum needs to hold the points, or nil when one lies behind the light
  private static func glassFrustum(_ points: [SIMD3<Float>],
                                   from position: SIMD3<Float>,
                                   forward: SIMD3<Float>) -> (near: Float, spread: Float)?
  {
    let (right, up) = basis(facing: forward)
    var near = Float.greatestFiniteMagnitude
    var spread: Float = 0
    for point in points
    {
      let offset = point - position
      let depth = simd_dot(offset, forward)
      guard depth > 1e-4 else { return nil }
      near = min(near, depth)
      spread = max(spread, max(abs(simd_dot(offset, right)), abs(simd_dot(offset, up))) / depth)
    }
    return spread < maxGlassSpread ? (near, spread) : nil
  }

  /// returns a reversed depth frustum from the light around the glass it reaches, or nil when it reaches none
  static func localGlassMatrix(_ glass: [(min: SIMD3<Float>, max: SIMD3<Float>)],
                               from position: SIMD3<Float>,
                               reach: Float = .greatestFiniteMagnitude,
                               axis: SIMD3<Float> = .zero) -> Akari.Matrix4?
  {
    let ranked = glass.filter { distanceSquared([$0], to: position) < reach }.sorted
    {
      angularSize($0, from: position) > angularSize($1, from: position)
    }
    guard let first = ranked.first else { return nil }

    var chosen = [first]
    var forward: SIMD3<Float>
    var near: Float
    var spread: Float
    let firstCenter = (first.min + first.max) * 0.5
    let fits = simd_distance_squared(firstCenter, position) > 1e-8
      ? glassFrustum(corners(chosen),
                     from: position,
                     forward: simd_normalize(firstCenter - position))
      : nil
    if let fits
    {
      forward = simd_normalize(firstCenter - position)
      (near, spread) = fits

      // a lamp behind its own lens spends the whole map on that lens, the cut of it is what bends its light
      let enclosing = angularSize(first, from: position) > 1
      for box in ranked.dropFirst() where !enclosing
      {
        let points = corners(chosen + [box])
        let center = points.reduce(SIMD3<Float>.zero, +) / Float(points.count)
        guard simd_distance_squared(center, position) > 1e-8 else { continue }

        let widened = simd_normalize(center - position)
        guard let wider = glassFrustum(points,
                                       from: position,
                                       forward: widened) else { continue }

        chosen.append(box)
        forward = widened
        (near, spread) = wider
      }
    }
    else
    {
      // a lamp inside its own lens sees the glass all around, so the map looks where it shines, or across the lens, as wide as it can
      let across = simd_distance_squared(firstCenter, position) > 1e-8 ? simd_normalize(firstCenter - position) : SIMD3<Float>(0, 0, 1)
      forward = simd_length_squared(axis) > 1e-8 ? simd_normalize(axis) : across
      spread = maxGlassSpread
      near = max(simd_length(first.max - first.min), 1e-3) * 1e-3
    }

    let (right, up) = basis(facing: forward)
    let tanHalf = spread * 1.05 + 1e-3
    near *= 0.9

    let view = simd_float4x4(rows: [
      SIMD4(right, -simd_dot(right, position)),
      SIMD4(up, -simd_dot(up, position)),
      SIMD4(-forward, simd_dot(forward, position)),
      SIMD4<Float>(0, 0, 0, 1),
    ])
    let projection = simd_float4x4(rows: [
      SIMD4<Float>(1 / tanHalf,
                   0,
                   0,
                   0),
      SIMD4<Float>(0,
                   1 / tanHalf,
                   0,
                   0),
      SIMD4<Float>(0,
                   0,
                   0,
                   near),
      SIMD4<Float>(0, 0, -1, 0),
    ])

    return Akari.Matrix4(projection * view)
  }
}
