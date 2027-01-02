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

extension Akari.LabFXEngine
{
  /// Sets the deferred lighting state: the split sum ibl toggle, the inverse projection and the sky parameters.
  public func setLighting(iblEnabled: Bool,
                          projection: Akari.Matrix4,
                          view: Akari.Matrix4,
                          light: LightSettings,
                          shadowsEnabled: Bool,
                          shading: ViewportShading = .rendered,
                          grid: Bool = false,
                          gridProjection: Akari.Matrix4? = nil)
  {
    // the passes that draw the sky look for zero here, so a sky that lights nothing is still seen
    let skyLight = max(surroundingLight(light), 1e-4)

    // a strike's light from the clouds is added where the sky is open, so it never lights the fog under a roof
    setFloat(.iblEnabled, iblEnabled ? skyLight : 0)
    setMatrix(.proj, projection)
    setMatrix(.invProj, projection.inverse())

    if environment.preview?.isLit != true { adoptAuthoredSun() }

    // The stage dome and sun hand over to the procedural sunset, and then to the moon, as the sun height goes down.
    let sunHeight = effectiveSunHeight(light)
    environment.domeWeight = authoredSunDirection == nil
      || !light.overridesStageSun ? 1 : Akari.Math.smoothstep(0.05, 0.3, sunHeight)
    setFloat(.sunHeight, sunHeight)
    setFloat(.sunAzimuth, light.sunAzimuth)

    // Only the procedural sky, or a dome the sliders rotate, bakes from the sun height and azimuth.
    if atmosphere.planet == nil, dome == nil || light.overridesStageSun
    {
      lastSunHeight = sunHeight
      lastSunAzimuth = light.sunAzimuth
    }

    let sun = worldSpaceSunDirection(light)
    let sunRadius = effectiveSunAngle(light) * 0.5
    setVector(.sunDirection, SIMD4(sun, sunRadius))
    let sunLight = sunIrradiance(light, iblEnabled: iblEnabled)
    setVector(.sunIrradiance, SIMD4(sunLight, 0))
    setVector(.skySunDirection, SIMD4(sun, sunRadius))
    setVector(.skySunIrradiance, SIMD4(sunLight, 0))
    applyLightning()

    // A dark sun lights nothing, so its five full resolution shadow passes are skipped. A planet's sun takes its color
    // from the atmosphere instead, and the material preview lights with a sun of its own, so both keep them. Freshly
    // built buffers are filled once first, since the resolve still reads them before it multiplies by the dark sun.
    setSunShadowPasses(active: sunLight != .zero
      || atmosphere.planet != nil
      || shading == .materialPreview
      || shadows.sunBuffersFresh)
    setVector(.skyDisk, skyDisk(light, iblEnabled: iblEnabled))
    applyClouds(light.clouds)
    applyMoon(light)

    applyAtmosphere(sun: sun)
    applyVolumes(sun: sun)
    applyTransparency(projection: projection, view: view)

    // A scene with no water resolves through a shader that leaves the water code out, and the same goes for the
    // atmosphere's code when there is no planet. The pixels come out the same.
    let variant: Akari.RenderGraph.DeferredShadeShader.Variant = water != nil ? .full : atmosphere.planet == nil ? .lean : .dry
    if variant != resolveVariant
    {
      let shader = Akari.RenderGraph.DeferredShadeShader(variant: variant)
      runtime.setPassShader(Pass.resolve.rawValue, variant == .full ? nil : shader.name)
      resolveVariant = variant
    }

    applyWaterCaustics(sun: sun,
                       sunAngle: effectiveSunAngle(light) * 0.5,
                       view: view,
                       projection: projection,
                       rendered: shading == .rendered)

    // The viewport traces caustics toward the shadow sun so they move with the shadows, while final renders use the sun
    // at their own time. The shadow sun is rounded, so tracing toward the animated sun during playback would key the
    // caustic tiles differently from a paused view, and every pause and play would start them over.
    let causticSun = shadows.tracesShadowSun ? shadowAtlas.sunMotion.smoothDirection : sun
    applyGlassShadow(sun: causticSun,
                     sunAngle: sunRadius,
                     castsShadows: shadowsEnabled && shadows.ready)

    setFloat(.shadowEnabled, shadowsEnabled && shadows.ready ? 1 : 0)
    setFloat(.zUp, stageIsZUp ? 1 : 0)
    applyDome(light)

    setFloat(.punctualShadowEnabled, shadowsEnabled && shadows.ready ? 1 : 0)
    setFloat(.pointLightCount, Float(pointLights.lit.count))
    setFloat(.shadowedPointLightCount, Float(pointLights.shadowed.count))

    for slot in 0 ..< 4
    {
      let light = slot < pointLights.lit.count ? pointLights.lit[slot] : nil
      setVector(Uniform.pointLightPosIntensity[slot],
                SIMD4(light?.position.x ?? 0,
                      light?.position.y ?? 0,
                      light?.position.z ?? 0,
                      light?.intensity ?? 0))
      setVector(Uniform.pointLightColorRadius[slot],
                SIMD4(light?.color.x ?? 0,
                      light?.color.y ?? 0,
                      light?.color.z ?? 0,
                      light?.radius ?? 1))
    }

    uploadPointLights()
    buildLightTiles(view: view)

    // A light hidden from refraction is gone from the mirrors seen through glass, and the dome's own sun goes with the
    // dome.
    let domeThroughGlass: Float = dome?.refractionVisible == false ? 0 : 1
    let sunThroughGlass: Float = environment.distantSun == nil ? domeThroughGlass : environment.distantSunRefractionVisible ? 1 : 0
    setVector(.throughGlass, SIMD4(pointLights.lit.contains { !$0.refractionVisible } ? 1 : 0,
                                   domeThroughGlass,
                                   sunThroughGlass,
                                   0))

    setVector(.viewShading, SIMD4(Float(3 - shading.rawValue),
                                  0.05,
                                  0,
                                  0))
    setVector(.viewGrid, SIMD4(grid ? 1 : 0,
                               1 / max(stageMetersPerUnit, 1e-6),
                               0,
                               0))

    // The grid draws over the final image with the unjittered camera, so its lines hold still.
    setMatrix(.gridInvProj, (gridProjection ?? projection).inverse())
    runtime.setPassActive(.gridOverlay, active: grid)
    applyPreview()
    guard shading != .rendered else { return }

    runtime.setPassActive(.atmosphereBackground, active: false)
    if shading == .materialPreview, environment.preview?.isLit != true, environment.preview?.usesSceneLights != true
    {
      let key = view.simd.inverse * SIMD4(Akari.Math.unit(SIMD3<Float>(-0.45, 0.65, 0.6)), 0)
      setVector(.sunDirection, SIMD4(key.x,
                                     key.y,
                                     key.z,
                                     light.sunAngle * 0.5))
      setVector(.sunIrradiance, SIMD4(2.5, 2.5, 2.5, 0))
    }
  }

  /// Sets what shows behind the scene in the material preview, and the balls that show its light.
  private func applyPreview()
  {
    let showsBalls = environment.preview?.showsBalls == true
    runtime.setPassActive(.previewBalls, active: showsBalls)
    guard let preview = environment.preview else { return }

    if !preview.usesSceneLights { setFloat(.pointLightCount, 0) }

    // the rougher copies of the sky lose their colors fast, so most of the slider stays with the smoother ones
    setVector(.viewShading, SIMD4(1,
                                  0.05,
                                  pow(preview.blur, 2.5) * 5,
                                  preview.opacity))

    // the balls grow with the view, up to a size
    let size = SIMD2(Float(sizes.target.width), Float(sizes.target.height))
    let radius = min(max(size.min() * 0.075, 24), 180)
    setVector(.previewBalls, SIMD4(size.x,
                                   size.y,
                                   radius,
                                   radius * 0.35))
  }

  /// The texels per light: six for every light, then a glowing mesh's outline points, then three for usdlux shaping.
  static let pointLightTexels = shapingTexel + 3

  /// Where a light's shaping starts. The shaping holds its axis and focus, its focus tint and cutoff, and then where
  /// its soft edge starts.
  static let shapingTexel = 6 + Akari.Lux.PointLight.maxOutlinePoints

  /// Uploads every lit point light for the lighting pass, with a row of texels per light.
  private func uploadPointLights()
  {
    if pointLights.texture == 0
    {
      gl.genTextures(count: 1, textures: &pointLights.texture)
      gl.bindTexture(target: GL_TEXTURE_2D, texture: pointLights.texture)
      gl.texParameter(target: GL_TEXTURE_2D,
                      pname: GL_TEXTURE_MIN_FILTER,
                      param: GLint(GL_NEAREST))
      gl.texParameter(target: GL_TEXTURE_2D,
                      pname: GL_TEXTURE_MAG_FILTER,
                      param: GLint(GL_NEAREST))
      gl.texImage2D(target: GL_TEXTURE_2D,
                    level: 0,
                    internalFormat: GL_RGBA32F,
                    width: GLsizei(Self.pointLightTexels),
                    height: GLsizei(Self.maxPointLights),
                    border: 0,
                    format: GL_RGBA,
                    type: GL_FLOAT,
                    pixels: nil)
    }

    guard pointLights.texture != 0 else { return }

    let texels: [Float] = pointLights.lit.enumerated().flatMap
    { slot, light in
      let shadowed = slot < pointLights.shadowed.count

      // A tube's half axis and radius, or a rect's half width followed by -1, or -2 when an outline shades in its
      // place. A rect's half height comes after.
      let outline = light.outline.prefix(Akari.Lux.PointLight.maxOutlinePoints)
      let shape = light.halfWidth != .zero ? SIMD4(light.halfWidth, outline.isEmpty ? -1 : -2) : SIMD4(light.halfAxis, light.tubeRadius)
      let points: [Float] = outline.flatMap { [$0.x, $0.y, $0.z, 0] }
      let padding = [Float](repeating: 0, count: (Akari.Lux.PointLight.maxOutlinePoints - outline.count) * 4)
      let shapeTexels: [Float] = [
        shape.x,
        shape.y,
        shape.z,
        shape.w,
        light.halfHeight.x,
        light.halfHeight.y,
        light.halfHeight.z,
        light.moved,
        light.cameraVisible ? 1 : 0,
        Float(outline.count),
        light.twoSided ? 1 : 0,
        light.refractionVisible ? 0 : 1,
      ]

      let head: [Float] = [
        light.position.x,
        light.position.y,
        light.position.z,
        light.intensity,
        light.color.x,
        light.color.y,
        light.color.z,
        light.radius,
        light.diffuse,
        light.specular,
        shadowed ? shadowAtlas.lodBias(slot: slot) : 0,
        shadowed && shadowAtlas.mainSlots.contains(slot) ? 1 : 0,
      ]
      let shaping: [Float] = [
        light.axis.x,
        light.axis.y,
        light.axis.z,
        light.axisFocus,
        light.focusTint.x,
        light.focusTint.y,
        light.focusTint.z,
        light.coneCutoff,
        light.coneSmoothStart,
        light.shadowColor.x,
        light.shadowColor.y,
        light.shadowColor.z,
      ]
      return head + shapeTexels + points + padding + shaping
    }

    if !texels.isEmpty
    {
      gl.bindTexture(target: GL_TEXTURE_2D, texture: pointLights.texture)
      gl.texSubImage2D(target: GL_TEXTURE_2D,
                       level: 0,
                       xOffset: 0,
                       yOffset: 0,
                       width: GLsizei(Self.pointLightTexels),
                       height: GLsizei(pointLights.lit.count),
                       format: GL_RGBA,
                       type: GL_FLOAT,
                       pixels: texels)
    }

    setSampler(.pointLightData, pointLights.texture)
    bindLTC()
  }

  /// Binds the default sky's clouds and bakes the sky again when they change. A planet or a dome brings its own sky,
  /// so it draws none.
  private func applyClouds(_ clouds: SkyClouds)
  {
    let shows = clouds.enabled
      && atmosphere.planet == nil
      && !bakesDome
    let shape = clouds.shape
    let look = shows ? clouds.look : .zero
    setVector(.skyClouds, shape)

    setVector(.skyCloudLook, look)
    setFloat(.skyCloudScale, 0.001 * stageMetersPerUnit)
    setFloat(.skyCloudGlow, clouds.glow)
    setFloat(.skyCloudDetail, clouds.detail)

    let key = [
      shows ? shape : .zero,
      look,
      SIMD4(shows ? clouds.glow : 0,
            shows ? clouds.detail : 0,
            0,
            0),
    ]
    guard key != environment.bakedClouds else { return }

    // the background draws drifting clouds live, so playback only bakes them again for the lighting once they have
    // moved a good part of a cloud
    let baked = environment.bakedClouds
    let onlyDrifted = baked.count == key.count
      && baked[0] == key[0]
      && baked[2] == key[2]
      && SIMD3(baked[1].x, baked[1].y, baked[1].w) == SIMD3(look.x, look.y, look.w)
    if isPlaying, !isFinalRender, onlyDrifted, abs(baked[1].z - look.z) < shape.z * 0.25 { return }

    environment.bakedClouds = key
    environment.skyNeedsUpdate = true
    environment.iblNeedsBake = true
  }

  /// Binds how high the default sky's moon rides and what light it gives, and bakes the sky again when either changes,
  /// since the bake lights the sky round the moon.
  private func applyMoon(_ light: LightSettings)
  {
    let tint = Self.moonTint(light)
    setFloat(.moonHighest, light.highestMoon)
    setVector(.moonTint, SIMD4(tint, 0))
    guard light.highestMoon != environment.bakedHighestMoon
      || tint != environment.bakedMoonTint else { return }
    environment.bakedHighestMoon = light.highestMoon
    environment.bakedMoonTint = tint
    environment.skyNeedsUpdate = true
    environment.iblNeedsBake = true
  }

  /// The side of the ltc tables, with a cell per roughness and view angle.
  static let ltcSize = 64

  /// Loads the tables from Tools/LTCFit once and binds them. Area lights fall back to the closest point highlight
  /// without them.
  private func bindLTC()
  {
    if pointLights.ltc.matrix == 0
    {
      let n = Self.ltcSize
      guard
        let url = Bundle.akari.url(forResource: "LTC_GGX", withExtension: "bin"),
        let data = try? Data(contentsOf: url),
        data.count == n * n * 8 * MemoryLayout<Float>.size
      else { return }

      var names = [GLuint](repeating: 0, count: 2)
      gl.genTextures(count: 2, textures: &names)
      data.withUnsafeBytes
      { bytes in
        for (index, name) in names.enumerated()
        {
          gl.bindTexture(target: GL_TEXTURE_2D, texture: name)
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
                        internalFormat: GL_RGBA32F,
                        width: GLsizei(n),
                        height: GLsizei(n),
                        border: 0,
                        format: GL_RGBA,
                        type: GL_FLOAT,
                        pixels: bytes.baseAddress! + index * n * n * 4 * MemoryLayout<Float>.size)
        }
      }

      pointLights.ltc = (names[0], names[1])
    }

    setSampler(.ltcMatrix, pointLights.ltc.matrix)
    setSampler(.ltcAmplitude, pointLights.ltc.amplitude)
  }
}
