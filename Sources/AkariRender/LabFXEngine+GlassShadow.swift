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

extension Akari.LabFXEngine
{
  /// Where one glass light's maps sit this frame, used by its maps, its caustic trace and its splat.
  struct GlassFrame
  {
    /// The light's tile in the glass atlases. See `GlassAtlas`.
    var tile: Int
    var matrix: Akari.Matrix4

    /// The direction toward the sun with w set to 0, or the local light's position with w set to 1.
    var light: SIMD4<Float>

    /// The tangent of the sun's angular radius, or the local light's radius, which blurs its caustics.
    var size: Float

    /// How near the glass comes to a local light, and the radius of the disc with that light's area. Both are 0 for the
    /// sun.
    var near: Float = 0
    var disc: Float = 0

    /// How far a light bundle travels past the glass looking for somewhere to land.
    var reach: Float

    /// A local light's color and intensity in rgb, and its squared reach in w. It is 0 for the sun.
    var strength: SIMD4<Float> = .zero

    /// A local light's emitting shape, of which its caustics sample one point each frame.
    var shape: (x: SIMD4<Float>, y: SIMD4<Float>) = (.zero, .zero)

    /// The usdlux shaping that a local light's caustics fall off with.
    var emission = Emission()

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

  /// The glass atlases the caustic trace reads, looked up before the graph runs.
  struct GlassTextures
  {
    var near: (surface: GLuint, normal: GLuint) = (0, 0)
    var far: (surface: GLuint, normal: GLuint) = (0, 0)
    var transmit: (near: GLuint, behind: GLuint) = (0, 0)
    var behindNear: (surface: GLuint, normal: GLuint) = (0, 0)
    var behindFar: (surface: GLuint, normal: GLuint) = (0, 0)
  }

  /// The most glass objects that dim the sky light under them.
  static let maxGlassOccluders = 32

  /// How far the shading spreads the caustics in the viewport and in a final render, in meters, which takes the edge
  /// off where the rays gather tightest.
  static let viewportCausticSofteningMeters: Float = 0.05
  static let finalCausticSofteningMeters: Float = 0.012

  /// Each glass as a sphere the size of its bounds, with the light it lets through, in a row of two texels each.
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

      // One side lets through the same light as in the glass maps, followed by both sides and the light reflecting
      // away.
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

  /// Fits glass maps around transparent meshes for the sun and for each shadowed light that reaches them, with a tile
  /// each.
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
        // Each final render sample shifts the map by part of a texel, so the stair steps average out.
        if let sample = causticLightSample
        {
          let texel = 2 / Float(Atlas.tile)
          let shift = (sample.point - 0.5) * texel
          matrix = Akari.Matrix4.translation(SIMD3(shift.x, shift.y, 0)) * matrix
        }

        frames.append(GlassFrame(tile: Atlas.sunTile,
                                 matrix: matrix,
                                 light: SIMD4(Akari.Math.unit(sun), 0),
                                 size: tan(sunAngle),
                                 reach: reach))
      }

      // Shadowed lights come first in slot order, and only they shadow the glass besides the sun.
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
                                 near: Self.distanceSquared(glass, to: light.position).squareRoot(),
                                 disc: (Self.crossSection(light) / .pi).squareRoot(),
                                 reach: reach,
                                 strength: SIMD4(strength, lightReach),
                                 shape: Self.shape(light),
                                 emission: Self.emission(light)))
        slots |= 1 << UInt32(slot)
      }
    }

    let hasSun = frames.contains { $0.tile == Atlas.sunTile }

    // The view through the glass is traced whenever there is glass, whether it is lit or not.
    let lens = geometry.deformer.hasGlass && !geometry.dynamicBatch.isEmpty

    // A still view keeps averaging its glass views as long as the glass, the lights, the view and the scene stay put.
    let key = glassViewKey(frames)
    let moving = key != transparency.glassViewKey
    transparency.glassViewKey = key

    // A local light's caustics fade to nothing at its reach, so a light whose reach misses the view adds nothing to any
    // pixel.
    let local = frames.filter { $0.tile != Atlas.sunTile }
    var seen = Set(local.filter { reachesView($0) }.map(\.tile))
    if hasSun { seen.insert(Atlas.sunTile) }

    // The glass maps are drawn from each light, so a moving camera keeps them until the glass, a light or a material
    // changes.
    let mapKey = glassMapKey(frames)
    let assembling = geometry.deformer.drawBounded.contains(false)
    let wantsMaps = !frames.isEmpty
      && (mapKey != transparency.glassMapKey
        || !transparency.glassMapsDrawn
        || assembling)

    // A still tile that is about to trace a sample has the maps drawn again for it rather than streamed in, so its
    // sample reads maps drawn that same frame, the way every sample traced while the glass moves does. Once its tiles
    // are finished, nothing asks for them.
    let redrawsMaps = !frames.isEmpty && transparency.causticsWantMaps

    // Maps whose files are ready stream in instead of being drawn, and maps the atlases hold stay while they still
    // match.
    let streamed = streamGlassMaps(frames,
                                   drawsMaps: wantsMaps || redrawsMaps,
                                   redraws: redrawsMaps,
                                   assembling: assembling)
    let drawsMaps = streamed.draws
    transparency.glassMapKey = mapKey
    if drawsMaps || streamed.loaded { transparency.glassRangesStale = true }
    transparency.glassMapsDrawn = transparency.glassMapsDrawn && !frames.isEmpty
      || drawsMaps
      || streamed.loaded

    // The jitter only shifts the projection's offsets, so the view and the zoom alone tell whether the camera is
    // moving.
    let causticCamera = (view: transparency.view,
                         zoom: SIMD2(transparency.projection[0, 0], transparency.projection[1, 1]))
    let cameraMoving = transparency.causticCamera.map
    {
      $0.view.simd != causticCamera.view.simd || $0.zoom != causticCamera.zoom
    } ?? true
    transparency.causticCamera = causticCamera

    // A caustic tile only starts over when its own light, the glass or the glass's materials change. Maps drawn again
    // from the same ones, such as after an edit somewhere else in the scene or while the animation plays, hold the same
    // glass, so the tiles keep what they traced and never stream their files in again. Glass that is still assembling
    // changes on every frame it is drawn.
    let mapsChanged = (drawsMaps || streamed.loaded) && assembling

    // Each light's caustic tile is only drawn again when its glass maps or the shadow pages its rays land on change.
    let causticTiles = planGlassCaustics(frames,
                                         seen: seen,
                                         mapsChanged: mapsChanged,
                                         mapsDrawn: drawsMaps,
                                         cameraMoving: cameraMoving)
    let work = transparency.causticWork

    // A still view averages its upscaled glass. Any edit starts it over, and a moving view skips it.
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

    // The views are drawn with this frame's jitter, since holding an older one would shift the refraction.
    setGlassPasses([
      .glassFrontView,
      .glassBackView,
      .glassBehindFrontView,
      .glassBehindBackView,
    ],
    active: lens)

    // The upscaler reads depth and motion every frame, so the glass joins them even while the rest is held.
    setGlassPasses([.glassUpscaleDepth], active: lens)

    // What lies behind the glass changes with the frame, even when the glass holds still.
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

    // The caustic passes only run on frames that clear, stream in, write out or add a sample to a tile. A settled view
    // runs none of them.
    setGlassPasses([.glassCausticStore],
                   active: !work.fades.isEmpty
                     || !work.reads.isEmpty
                     || !causticStore.staged.isEmpty
                     || !causticStore.pending.isEmpty)
    setGlassPasses([.glassSunTrace, .glassSunCaustics],
                   active: work.traces.contains { $0.tile == Atlas.sunTile })
    setGlassPasses([.glassLocalTrace, .glassLocalCaustics],
                   active: work.traces.contains { $0.tile != Atlas.sunTile })
    let sunBit = UInt32(1) << UInt32(Atlas.sunTile)
    setVector(.glass, SIMD4(causticTiles & sunBit != 0 ? 1 : 0,
                            causticTiles & ~sunBit != 0 ? 1 : 0,
                            lens ? 1 : 0,
                            Float(causticTiles)))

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
                    texture(Akari.RenderGraph.GlassBehindFarBuffer.glassBehindFarNormal.ref))
      )
    }

    transparency.glass = frames
    glassMaps.upload(frames)

    // Every other light shadows the glass through the shadow maps.
    shadowAtlas.glassSun = hasSun
    shadowAtlas.glassSlots = slots
  }

  /// Forgets the glass views and caustics, so the next frame draws them again after the buffers are rebuilt.
  func forgetGlassViews()
  {
    transparency.glassViewKey = 0
    transparency.glassMapsDrawn = false
    forgetGlassCaustics()
  }

  /// Returns whether a local light's reach, past which its caustics fade to zero, touches the frustum the gbuffer was
  /// drawn with.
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

  /// Returns a hash of everything the glass maps are drawn from: the glass, its materials, and each light's tile and
  /// matrix.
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

  /// Returns a hash of what the glass views are traced from: the glass, its lights and the camera.
  private func glassViewKey(_ frames: [GlassFrame]) -> UInt64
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

  /// Uploads each glass light's map matrix, whether its map ran, its size, how near its glass comes, its disc and
  /// its light, followed by its caustic matrix and fill. Each tile gets one row.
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
      texels[row + 18] = frame.near
      texels[row + 19] = frame.disc
      for i in 0 ..< 4
      {
        texels[row + 20 + i] = frame.light[i]
      }

      // The caustic tile's wider matrix, the share of its samples it holds (which is 0 while it holds none), and how
      // far the shading softens it.
      let caustic = row + Atlas.causticColumn * 4
      GlassCaustics.causticMatrix(frame.matrix).withUnsafeFloats
      { floats in for i in 0 ..< 16
        {
          texels[caustic + i] = floats[i]
        }
      }
      if let tile = transparency.causticTiles[frame.tile], tile.target > 0
      {
        texels[row + Atlas.causticFillColumn * 4] = min(tile.count / tile.target, 1)
      }

      // The softening is authored in meters, so the stage's own units decide how wide it is in the world.
      let softening = causticLightSample == nil ? Self.viewportCausticSofteningMeters : Self.finalCausticSofteningMeters
      texels[row + Atlas.causticFillColumn * 4 + 1] = softening / max(stageMetersPerUnit, 1e-6)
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

  /// Returns the squared distance a point light reaches before the lighting pass stops shading it.
  private static func shadingReach(_ light: Akari.Lux.PointLight) -> Float
  {
    guard light.intensity > 0, light.color.max() > 0 else { return 0 }
    return light.radius * light.radius * light.intensity * light.color.max() * 1000
  }

  /// Returns the light area facing the glass, which is the same area the lighting pass uses.
  private static func crossSection(_ light: Akari.Lux.PointLight) -> Float
  {
    if light.halfWidth != .zero { return 4 * Akari.Math.length(light.halfWidth) * Akari.Math.length(light.halfHeight) }
    if light.halfAxis != .zero { return 4 * light.tubeRadius * Akari.Math.length(light.halfAxis) + .pi * light.tubeRadius * light.tubeRadius }
    return .pi * light.radius * light.radius
  }

  /// Returns how far a light reaches from its center. It softens glass shadows and caustics, just like light size
  /// softens opaque shadows.
  private static func extent(_ light: Akari.Lux.PointLight) -> Float
  {
    let tube = Akari.Math.length(light.halfAxis) + light.tubeRadius
    let rect = Akari.Math.length(light.halfWidth + light.halfHeight)
    return max(light.radius, tube, rect)
  }

  /// Returns a light's emitting shape for its caustics. See `GlassFrame.shape`.
  private static func shape(_ light: Akari.Lux.PointLight) -> (x: SIMD4<Float>, y: SIMD4<Float>)
  {
    if light.halfWidth != .zero { return (SIMD4(light.halfWidth, 0), SIMD4(light.halfHeight, 0)) }
    if light.halfAxis != .zero { return (SIMD4(light.halfAxis, light.tubeRadius), .zero) }
    return (SIMD4(0,
                  0,
                  0,
                  light.radius), .zero)
  }

  /// Returns a light's shaping for its caustics, using the values the lighting pass reads from its row of the light
  /// texture.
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

  /// Returns how wide a box looks from a point, as its half diagonal over its distance.
  private static func angularSize(_ box: (min: SIMD3<Float>, max: SIMD3<Float>),
                                  from point: SIMD3<Float>) -> Float
  {
    Akari.Math.length(box.max - box.min) * 0.5 / max(Akari.Math.distance(point, (box.min + box.max) * 0.5), 1e-6)
  }

  /// Returns the squared distance from `point` to the nearest point of `bounds`.
  private static func distanceSquared(_ bounds: [(min: SIMD3<Float>, max: SIMD3<Float>)],
                                      to point: SIMD3<Float>) -> Float
  {
    bounds.map { Akari.Math.distanceSquared(point, Akari.Math.clamp(point, $0.min, $0.max)) }.min() ?? .greatestFiniteMagnitude
  }

  /// Returns how far past the glass light bundles look for a surface, which is a few times the size of the glass.
  private static func glassReach(_ glass: [(min: SIMD3<Float>, max: SIMD3<Float>)]) -> Float
  {
    let lo = glass.reduce(SIMD3<Float>(repeating: .greatestFiniteMagnitude)) { pointwiseMin($0, $1.min) }
    let hi = glass.reduce(-SIMD3<Float>(repeating: .greatestFiniteMagnitude)) { pointwiseMax($0, $1.max) }
    return Akari.Math.length(hi - lo) * 4
  }

  /// Returns every corner of `bounds`.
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

  /// Returns a basis whose z is `forward`, with x and y across it.
  private static func basis(facing forward: SIMD3<Float>) -> (right: SIMD3<Float>, up: SIMD3<Float>)
  {
    let helper: SIMD3<Float> = abs(forward.y) < 0.99 ? [0, 1, 0] : [1, 0, 0]
    let right = Akari.Math.unit(Akari.Math.cross(helper, forward))
    return (right, Akari.Math.cross(forward, right))
  }

  /// Returns an orthographic box around the glass facing the sun, with the nearest glass at depth 1 for the reversed
  /// depth test.
  static func sunGlassMatrix(_ glass: [(min: SIMD3<Float>, max: SIMD3<Float>)],
                             toSun sun: SIMD3<Float>) -> Akari.Matrix4?
  {
    guard Akari.Math.lengthSquared(sun) > 0 else { return nil }

    let toSun = Akari.Math.unit(sun)
    let (right, up) = basis(facing: toSun)

    // The x and y axes run across the light, and z is the distance along it away from the sun.
    var lo = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
    var hi = -lo
    for corner in corners(glass)
    {
      let local = SIMD3(Akari.Math.dot(corner, right), Akari.Math.dot(corner, up), -Akari.Math.dot(corner, toSun))
      lo = pointwiseMin(lo, local)
      hi = pointwiseMax(hi, local)
    }

    let pad = (hi - lo) * 0.02 + 1e-3
    lo -= pad
    hi += pad
    let extent = hi - lo
    guard extent.x.isFinite, extent.y.isFinite, extent.z.isFinite else { return nil }

    let scale = SIMD3(2 / extent.x, 2 / extent.y, 1 / extent.z)
    return Akari.Matrix4(Akari.Math.Float4x4(rows: [
      SIMD4(right * scale.x, -lo.x * scale.x - 1),
      SIMD4(up * scale.y, -lo.y * scale.y - 1),
      SIMD4(toSun * scale.z, 1 + lo.z * scale.z),
      SIMD4<Float>(0, 0, 0, 1),
    ]))
  }

  /// Past about 75 degrees off axis, the map would stretch the glass too thin to be worth drawing.
  private static let maxGlassSpread: Float = 4

  /// Returns the near distance and spread a frustum needs to hold the points, or nil when one of them lies behind the
  /// light.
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
      let depth = Akari.Math.dot(offset, forward)
      guard depth > 1e-4 else { return nil }
      near = min(near, depth)
      spread = max(spread, max(abs(Akari.Math.dot(offset, right)), abs(Akari.Math.dot(offset, up))) / depth)
    }
    return spread < maxGlassSpread ? (near, spread) : nil
  }

  /// Returns a reversed depth frustum from the light around the glass it reaches, or nil when it reaches none.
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
    let fits = Akari.Math.distanceSquared(firstCenter, position) > 1e-8
      ? glassFrustum(corners(chosen),
                     from: position,
                     forward: Akari.Math.unit(firstCenter - position))
      : nil
    if let fits
    {
      forward = Akari.Math.unit(firstCenter - position)
      (near, spread) = fits

      // A lamp behind its own lens spends the whole map on that lens, since the cut of the lens is what bends its
      // light.
      let enclosing = angularSize(first, from: position) > 1
      for box in ranked.dropFirst() where !enclosing
      {
        let points = corners(chosen + [box])
        let center = points.reduce(SIMD3<Float>.zero, +) / Float(points.count)
        guard Akari.Math.distanceSquared(center, position) > 1e-8 else { continue }

        let widened = Akari.Math.unit(center - position)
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
      // A lamp inside its own lens sees the glass all around it, so the map looks where the lamp shines, or across the
      // lens, as wide as it can.
      let across = Akari.Math.distanceSquared(firstCenter, position) > 1e-8 ? Akari.Math.unit(firstCenter - position) : SIMD3<Float>(0, 0, 1)
      forward = Akari.Math.lengthSquared(axis) > 1e-8 ? Akari.Math.unit(axis) : across
      spread = maxGlassSpread
      near = max(Akari.Math.length(first.max - first.min), 1e-3) * 1e-3
    }

    let (right, up) = basis(facing: forward)
    let tanHalf = spread * 1.05 + 1e-3
    near *= 0.9

    let view = Akari.Math.Float4x4(rows: [
      SIMD4(right, -Akari.Math.dot(right, position)),
      SIMD4(up, -Akari.Math.dot(up, position)),
      SIMD4(-forward, Akari.Math.dot(forward, position)),
      SIMD4<Float>(0, 0, 0, 1),
    ])
    let projection = Akari.Math.Float4x4(rows: [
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
