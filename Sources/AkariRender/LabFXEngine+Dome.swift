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

extension Akari.LabFXEngine
{
  /// The stage sun and image based lighting, and what they were last baked from.
  struct Environment
  {
    enum PlaybackBakePhase
    {
      case idle
      case prefilter
      case irradiance
    }

    /// The brightest distant light on the stage, which is used as the sun instead of the dome or the sky sun.
    var distantSun: (direction: SIMD3<Float>, irradiance: SIMD3<Float>, angle: Float)?
    /// This is false when the light standing in as `distantSun` is hidden from what is seen through glass.
    var distantSunRefractionVisible = true
    /// How much of the stage dome and sun shows through the sun height sky. All of it shows by day and none of it after
    /// sunset.
    var domeWeight: Float = 1
    /// The stage sun the hud sun sliders were last started from.
    var authoredSun = StageSun.none
    /// The rect light used as `distantSun`, which is left out of the local lights.
    var rectSunKey: LightKey?
    /// The union of every bounds the chosen geometry has had. A rect light far outside it counts as the sun.
    var sunSceneBounds: (min: SIMD3<Float>, max: SIMD3<Float>)?
    var domeRevision: UInt64 = .max
    /// Whether the procedural sky was on at the last dome sync. The flat world stands in for it when it is off.
    var domeShowedSky = true
    /// The dome file, color space and frame the image based lighting was last baked from.
    var domeBakeKey: (file: String, acesCg: Bool, values: [Float]) = ("\u{0}", false, [])
    /// The dome color rounded to a sixteenth of a stop. The light probes relight when it changes.
    var domeColorBand: [Float] = []
    /// The dome color the image based lighting was baked with. Color changes rescale the lighting instead of rebaking
    /// it.
    var bakedDomeColor = SIMD3<Float>(repeating: 1)
    /// This is bumped when the environment changes, so the light probes relight.
    var revision: UInt64 = 0
    /// The ibl is expensive, so this flags it to bake once.
    var iblNeedsBake = true
    /// The dfg table only depends on the brdf, so it only bakes again after the buffers are rebuilt.
    var dfgNeedsBake = true
    /// The revision the env cube was last baked at.
    var bakedRevision: UInt64 = .max
    /// The sun height the env cube was last baked at.
    var bakedSunHeight: Float = 0
    /// The sun azimuth the sky cubemap was last drawn with.
    var bakedSunAzimuth: Float = 0
    /// The shape and look of the clouds the sky cubemap was last drawn with.
    var bakedClouds: [SIMD4<Float>] = []
    /// How high the moon rode when the sky cubemap was last drawn.
    var bakedHighestMoon = LightSettings.defaultHighestMoon
    /// The moon's strength and tint when the sky cubemap was last drawn.
    var bakedMoonTint = SIMD3<Float>.one
    /// The sun direction used to bake the light probe sky layer.
    var probeSunHeight: Float = 0
    var probeSunAzimuth: Float = 0
    /// Playback rebakes one filtered environment pass per frame.
    var playbackBakePhase = PlaybackBakePhase.idle
    /// The sky cube follows the animated sun, even between filtered environment updates.
    var skyNeedsUpdate = false
    /// The sky the material preview asks for, or nil in the other shading modes.
    var preview: PreviewSky?
    /// The dome's camera and glass visibility, read from the stage at this frame's time code.
    var stageDomeVisibility: (camera: Bool, glass: Bool)?
  }

  /// A dome light environment, which is uploaded when it changes.
  struct Dome
  {
    var file: String
    /// The image is tagged acescg and was converted to the rec.709 primaries when it loaded.
    var acesCg = false
    var map: GLuint
    /// The box filtered copy the environment cube bakes from, with its sun taken out so it can be shaded as the sun.
    var small: [UInt16]
    /// The same copy with the sun left in, which is baked while a distant light acts as the sun instead.
    var smallFull: [UInt16]
    var smallSize: SIMD2<Int>
    var fromWorld: Akari.Matrix4
    var fromSky: Akari.Matrix4
    var color: SIMD3<Float>
    /// The sun extracted from the dome, in dome space, with its irradiance before `color` and its spread angle.
    var sun: (direction: SIMD3<Float>, irradiance: SIMD3<Float>, angle: Float)?
    var sunDirection: SIMD3<Float>?
    /// Whether the dome is shown behind the scene. A dome kept out of the view still lights it.
    var cameraVisible = true
    /// False hides the dome itself from what is seen through glass, but it still lights what lies behind the glass.
    var refractionVisible = true
    /// The dome light's prim, used to read its keyed visibility at the frame the camera is posed at.
    var path = Sdf.Path()

    /// A dome that has no picture yet.
    static var empty: Dome
    {
      Dome(file: "\u{0}",
           map: 0,
           small: [],
           smallFull: [],
           smallSize: .zero,
           fromWorld: .identity,
           fromSky: .identity,
           color: .one,
           sun: nil,
           sunDirection: nil)
    }
  }

  /// Takes the dome's keyed camera and glass visibility straight from the stage at the camera's time code. Hydra hands
  /// the light over a frame later, which made the shot before a cut show lit the old way.
  func syncDomeVisibility(_ stage: UsdStage,
                          at timeCode: Double)
  {
    guard let path = dome?.path, !path.IsEmpty() else { return }

    let prim = stage.GetPrimAtPath(path)
    guard prim.IsValid() else { return }

    let rays = Akari.StageWorld.rayVisibility(prim, timeCode)
    dome?.cameraVisible = rays.camera
    dome?.refractionVisible = rays.glass
    environment.stageDomeVisibility = rays
  }

  /// The default world sun threshold.
  static let domeSunThreshold = Pixar.HdAkariDomeSunThreshold

  static let domeSmallWidth = Int(Pixar.HdAkariDomeSmallWidth)

  /// Picks up the stage dome light, which replaces the procedural sky while it exists.
  func syncDome(_ scene: Pixar.HdAkariScene,
                showsSky: Bool = true)
  {
    defer
    {
      reloadProgress = 1
      reloadPending = false
    }

    if forceDomeReload
    {
      forceDomeReload = false
      environment.domeRevision = .max
      dome?.file = "\u{0}"
    }

    let revision = scene.DomeRevision()
    guard revision != environment.domeRevision || showsSky != environment.domeShowedSky else { return }

    environment.domeRevision = revision
    environment.domeShowedSky = showsSky

    var data = Pixar.HdAkariDomeData()
    guard scene.DomeSnapshot(&data)
    else
    {
      // With the sky off and no dome on the stage, a flat grey world lights the scene and shows behind it.
      if !showsSky { return adoptWorld() }

      if let dome
      {
        var map = dome.map
        gl.deleteTextures(count: 1, textures: &map)
        self.dome = nil
        domeChanged()
      }

      // The environment now bakes from the sky, so the bake key forgets the dome. Otherwise the same dome coming back
      // would match the old key and keep the sky's lighting in the environment cube and the light probes.
      environment.domeBakeKey = ("\u{0}", false, [])
      environment.domeColorBand = []

      return
    }

    var next = dome ?? .empty
    load(String(data.textureFile),
         acesCg: data.textureAcesCg,
         into: &next)

    let m = Pixar.GfMatrix4f(data.transform)
    if let p = m.GetArray()
    {
      let rows = (0 ..< 3).map { Akari.Math.normalize(SIMD3(p[$0 * 4], p[$0 * 4 + 1], p[$0 * 4 + 2])) }
      turn(&next, by: Akari.Math.Float3x3(rows: rows))
    }

    next.color = SIMD3(data.colorR, data.colorG, data.colorB) * data.intensity * exp2(data.exposure)
    // The stage's value at the camera's time code wins over hydra's, which can be a frame behind.
    let path = data.id
    let staged = next.path == path ? environment.stageDomeVisibility : nil
    next.path = path
    next.cameraVisible = staged?.camera ?? data.cameraVisible
    next.refractionVisible = staged?.glass ?? data.refractionVisible
    adopt(next)
  }

  /// Lights the scene with the material preview's own sky, in place of the stage's dome, sun and planet.
  func syncPreviewSky(_ sky: PreviewSky)
  {
    var next = dome ?? .empty
    load(sky.file,
         acesCg: false,
         into: &next)

    // The pictures stand y up, and turn around the stage's up axis.
    let c = cos(sky.rotation)
    let s = sin(sky.rotation)
    let turned = Akari.Math.Float3x3(rows: [
      SIMD3(c, 0, -s),
      SIMD3(0, 1, 0),
      SIMD3(s, 0, c),
    ])
    let upright = stageIsZUp ? Akari.Math.Float3x3(rows: [
      SIMD3(1, 0, 0),
      SIMD3(0, 0, 1),
      SIMD3(0, -1, 0),
    ])
      : .identity
    turn(&next, by: turned * upright)

    next.color = SIMD3(repeating: sky.strength)
    next.path = Sdf.Path()
    next.cameraVisible = true
    next.refractionVisible = true
    adopt(next)

    // the stage's own sky and planet are read again once the preview lets go of theirs
    environment.domeRevision = .max
    atmosphere.planet = nil
    atmosphere.revision = .max
  }

  /// Reads the dome's picture when it isn't the one in hand.
  private func load(_ file: String,
                    acesCg: Bool,
                    into next: inout Dome)
  {
    guard file != next.file || acesCg != next.acesCg else { return }

    next.file = file
    next.acesCg = acesCg
    if next.map != 0
    {
      gl.deleteTextures(count: 1, textures: &next.map)
      next.map = 0
    }

    var width = 2
    var height = 1
    var pixels = [UInt16](repeating: Self.halfOne, count: 8)
    next.small = [UInt16](repeating: Self.halfOne, count: Self.domeSmallWidth * Self.domeSmallWidth / 2 * 4)
    next.smallFull = next.small
    next.smallSize = SIMD2(Self.domeSmallWidth, Self.domeSmallWidth / 2)
    next.sun = nil

    if !file.isEmpty,
       let image = Pixar.HdAkariLoadDomeImage(std.string(file),
                                              Int32(Self.domeSmallWidth),
                                              Self.domeSunThreshold,
                                              &reloadState.pointee.progress,
                                              next.acesCg)
    {
      defer { Pixar.HdAkariFreeDomeImage(image) }
      width = Int(Pixar.HdAkariDomeImageWidth(image))
      height = Int(Pixar.HdAkariDomeImageHeight(image))
      pixels = Array(UnsafeBufferPointer(start: Pixar.HdAkariDomeImagePixels(image),
                                         count: width * height * 4))

      let sw = Int(Pixar.HdAkariDomeImageSmallWidth(image))
      let sh = Int(Pixar.HdAkariDomeImageSmallHeight(image))
      next.small = Array(UnsafeBufferPointer(start: Pixar.HdAkariDomeImageSmall(image), count: sw * sh * 4))
      next.smallFull = Array(UnsafeBufferPointer(start: Pixar.HdAkariDomeImageSmallFull(image),
                                                 count: sw * sh * 4))
      next.smallSize = SIMD2(sw, sh)

      if Pixar.HdAkariDomeImageHasSun(image)
      {
        let v = (0 ..< 7).map { Pixar.HdAkariDomeImageSun(image, Int32($0)) }
        next.sun = (SIMD3(v[0], v[1], v[2]), SIMD3(v[3], v[4], v[5]), v[6])
      }
    }

    // The full size image is freed, since the allocator would otherwise hold on to it.
    Self.relieveMemoryPressure()

    gl.genTextures(count: 1, textures: &next.map)
    gl.bindTexture(target: GL_TEXTURE_2D, texture: next.map)
    gl.texParameter(target: GL_TEXTURE_2D,
                    pname: GL_TEXTURE_MIN_FILTER,
                    param: GLint(GL_LINEAR))
    gl.texParameter(target: GL_TEXTURE_2D,
                    pname: GL_TEXTURE_MAG_FILTER,
                    param: GLint(GL_LINEAR))
    gl.texImage2D(target: GL_TEXTURE_2D,
                  level: 0,
                  internalFormat: GL_RGBA16F,
                  width: GLsizei(width),
                  height: GLsizei(height),
                  border: 0,
                  format: GL_RGBA,
                  type: GLenum(GL_HALF_FLOAT),
                  pixels: pixels)
  }

  /// Turns the dome, with `fromWorld` taking a direction in the stage to one in its picture.
  private func turn(_ next: inout Dome,
                    by fromWorld: Akari.Math.Float3x3)
  {
    let skyToWorld = stageIsZUp ? Akari.Math.Float3x3(rows: [
      SIMD3(1, 0, 0),
      SIMD3(0, 0, -1),
      SIMD3(0, 1, 0),
    ])
      : .identity
    next.fromWorld = Akari.Matrix4(Self.expand(fromWorld))
    next.fromSky = Akari.Matrix4(Self.expand(fromWorld * skyToWorld))
    next.sunDirection = next.sun.map { Akari.Math.normalize(fromWorld.transpose * $0.direction) }
  }

  /// Takes the dome into use. The baked lighting scales with the dome color, so a color change only updates the tint,
  /// while a new image or frame rebakes.
  private func adopt(_ next: Dome)
  {
    dome = next

    var values: [Float] = []
    next.fromWorld.withUnsafeFloats { values = $0.map { ($0 * 1000).rounded() } }
    let key = (file: next.file, acesCg: next.acesCg, values: values)
    let colorBand = (0 ..< 3).map { Self.band(next.color[$0]) }

    if key.file != environment.domeBakeKey.file
      || key.acesCg != environment.domeBakeKey.acesCg
      || key.values != environment.domeBakeKey.values
      || environment.bakedDomeColor.min() < 1e-4
    {
      environment.domeBakeKey = key
      environment.domeColorBand = colorBand
      domeChanged()
    }
    else if colorBand != environment.domeColorBand
    {
      environment.domeColorBand = colorBand
    }
  }

  /// Returns `value` in bands of a sixteenth of a stop.
  static func band(_ value: Float) -> Float
  {
    value <= 0 ? -1e9 : (log2(value) * 16).rounded()
  }

  /// The flat world that stands in for the sky when it is turned off, which is a dome with no sun in it.
  private func adoptWorld()
  {
    guard dome?.file != Self.worldFile else { return }
    if var map = dome?.map, map != 0 { gl.deleteTextures(count: 1, textures: &map) }

    let size = SIMD2(Self.domeSmallWidth, Self.domeSmallWidth / 2)
    let texel: [UInt16] = [
      Self.worldGrey,
      Self.worldGrey,
      Self.worldGrey,
      Self.halfOne,
    ]
    let small = Array([[UInt16]](repeating: texel, count: size.x * size.y).joined())
    var next = Dome(file: Self.worldFile,
                    map: 0,
                    small: small,
                    smallFull: small,
                    smallSize: size,
                    fromWorld: .identity,
                    fromSky: .identity,
                    color: .one,
                    sun: nil,
                    sunDirection: nil)

    gl.genTextures(count: 1, textures: &next.map)
    gl.bindTexture(target: GL_TEXTURE_2D, texture: next.map)
    gl.texParameter(target: GL_TEXTURE_2D,
                    pname: GL_TEXTURE_MIN_FILTER,
                    param: GLint(GL_LINEAR))
    gl.texParameter(target: GL_TEXTURE_2D,
                    pname: GL_TEXTURE_MAG_FILTER,
                    param: GLint(GL_LINEAR))
    gl.texImage2D(target: GL_TEXTURE_2D,
                  level: 0,
                  internalFormat: GL_RGBA16F,
                  width: 2,
                  height: 1,
                  border: 0,
                  format: GL_RGBA,
                  type: GLenum(GL_HALF_FLOAT),
                  pixels: texel + texel)

    dome = next
    environment.domeBakeKey = (Self.worldFile, false, [])
    environment.domeColorBand = [0, 0, 0]
    domeChanged()
  }

  /// The name the flat world goes by in place of a dome file. No file on disk is called this.
  static let worldFile = "\u{1}world"
  /// The flat world's grey as a half float, which is 0.05 linear like an empty world elsewhere.
  private static let worldGrey: UInt16 = 0x2A66

  /// The sun the light probes bounce. Its w is 2, so they bake it white and color it afterwards.
  func sunColor(_ light: LightSettings,
                iblEnabled: Bool) -> SIMD4<Float>
  {
    guard atmosphere.planet != nil else { return SIMD4(sunIrradiance(light, iblEnabled: iblEnabled), 2) }
    return SIMD4((environment.distantSun?.irradiance ?? Self.atmosphereDefaultSun) * atmosphere.sunTransmittance, 2)
  }

  /// Picks up the brightest distant light on the stage, which is the sun every surface sees from one direction.
  func syncDistant(_ scene: Pixar.HdAkariScene)
  {
    var data = Pixar.HdAkariDistantData()
    var next: (direction: SIMD3<Float>, irradiance: SIMD3<Float>, angle: Float)?
    environment.rectSunKey = nil
    environment.distantSunRefractionVisible = true

    if scene.DistantSnapshot(&data), let p = Pixar.GfMatrix4f(data.transform).GetArray()
    {
      environment.distantSunRefractionVisible = data.refractionVisible
      next = (Akari.Math.normalize(SIMD3(p[8], p[9], p[10])),
              SIMD3(data.colorR, data.colorG, data.colorB) * data.intensity * exp2(data.exposure),
              data.angle * .pi / 180)
    }
    else if let chosen = sceneBounds
    {
      let bounds = environment.sunSceneBounds.map { (min: pointwiseMin($0.min, chosen.min), max: pointwiseMax($0.max, chosen.max)) } ?? chosen
      environment.sunSceneBounds = bounds

      // A rect light aimed in from far outside the scene is a sun shining down its own axis.
      let center = (bounds.min + bounds.max) * 0.5
      let radius = Akari.Math.length(bounds.max - bounds.min) * 0.5
      var best: Float = 0

      for light in scene.LightSnapshot() where light.visible
        && light.width > 0
        && light.height > 0
      {
        guard let p = Pixar.GfMatrix4f(light.transform).GetArray() else { continue }
        let offset = SIMD3(p[12], p[13], p[14]) - center
        let d = Akari.Math.length(offset)
        guard d > radius * 2 else { continue }

        let toward = offset / d
        let area = light.width * light.height * Akari.Math.length(SIMD3(p[0], p[1], p[2])) * Akari.Math.length(SIMD3(p[4], p[5], p[6]))
        let axis = Akari.Math.normalize(SIMD3(p[8], p[9], p[10]))
        let facing = Akari.Math.dot(axis, toward)
        guard facing > 0.5 else { continue }

        let irradiance = SIMD3(light.colorR, light.colorG, light.colorB) * light.intensity * exp2(light.exposure)
          * area * facing / (d * d)
        guard irradiance.max() > best else { continue }

        best = irradiance.max()
        next = (axis, irradiance, 2 * atan((area / .pi).squareRoot() / d))
        environment.rectSunKey = Pixar.HdAkariPathKey(light.id)
        environment.distantSunRefractionVisible = light.refractionVisible
      }
    }

    // The dome bakes with its own sun left in while a distant light takes over as the sun.
    if (next == nil) != (environment.distantSun == nil), dome?.sun != nil
    {
      environment.iblNeedsBake = true
      environment.revision += 1
    }

    environment.distantSun = next
  }

  /// Rereads the dome image on the next sync after it changed on disk.
  public func reloadTextures()
  {
    reloadProgress = 0
    reloadPending = true
    forceDomeReload = true
  }

  /// Binds the dome for the frame, or turns it off.
  func applyDome(_ light: LightSettings)
  {
    setFloat(.domeEnabled, dome == nil ? 0 : environment.domeWeight)
    setFloat(.domeBackground, dome?.cameraVisible == false ? 0 : 1)
    setVector(.iblTint, SIMD4(iblTint(light), 1))
    guard let dome else { return }

    // The dome is turned so the sun it was shot with sits where the sun height puts it.
    var fromWorld = dome.fromWorld
    if let authored = authoredSunDirection, let swung = swungSun(light)
    {
      let turn = Akari.Matrix4(Akari.Math.Float4x4(Akari.Math.QuaternionFloat(from: authored, to: swung.sun)))
      fromWorld = dome.fromWorld * turn.inverse()
    }

    setSampler(.domeMap, dome.map)
    setMatrix(.domeFromWorld, fromWorld)
    setMatrix(.domeFromSky, fromWorld * (dome.fromWorld.inverse() * dome.fromSky))
    setVector(.domeColor, SIMD4(dome.color, 1))
  }

  /// Returns whether the environment is baked from the dome instead of the procedural sky.
  var bakesDome: Bool
  {
    dome != nil
      && environment.domeWeight >= 1
      && atmosphere.planet == nil
  }

  /// Returns the current dome color relative to the baked color, or the default sky's own color without a dome.
  func iblTint(_ light: LightSettings) -> SIMD3<Float>
  {
    guard bakesDome, let dome else { return defaultSkyColor(light) }
    return dome.color / pointwiseMax(environment.bakedDomeColor, SIMD3(repeating: 1e-6))
  }

  /// Returns the color laid over the default sky, which a dome or a planet has none of.
  private func defaultSkyColor(_ light: LightSettings) -> SIMD3<Float>
  {
    dome == nil && atmosphere.planet == nil ? light.skyColor : SIMD3(repeating: 1)
  }

  /// How strong the light around the scene is. A dome or a planet sets its own, while the default sky and the plain world
  /// that stands in when it's switched off go by the setting.
  func surroundingLight(_ light: LightSettings) -> Float
  {
    guard atmosphere.planet == nil, dome == nil || dome?.file == Self.worldFile else { return 1 }
    return light.skyLight
  }

  /// Returns the ibl tint rounded to a sixteenth of a stop, for the light probes.
  func probeSkyTint(_ light: LightSettings) -> SIMD3<Float>
  {
    guard bakesDome, environment.domeColorBand.count == 3
    else
    {
      return defaultSkyColor(light) * surroundingLight(light)
    }

    let banded = SIMD3(exp2(environment.domeColorBand[0] / 16),
                       exp2(environment.domeColorBand[1] / 16),
                       exp2(environment.domeColorBand[2] / 16))
    return banded / pointwiseMax(environment.bakedDomeColor, SIMD3(repeating: 1e-6)) * surroundingLight(light)
  }

  /// Returns the passes an ibl bake runs, using the dome instead of the procedural sky when there is one.
  func setIBLPasses(active: Bool)
  {
    let playback = isPlaying && !isFinalRender
    if active, playback, environment.iblNeedsBake, environment.playbackBakePhase == .idle
    {
      environment.playbackBakePhase = .prefilter
    }
    let fullBake = active && !playback
    setPasses([.prefilter], active: active && (fullBake || environment.playbackBakePhase == .prefilter))
    setPasses([.irradiance], active: active && (fullBake || environment.playbackBakePhase == .irradiance))
    runtime.setPassActive(.dfg, active: active && environment.dfgNeedsBake)

    // The environment bakes from the procedural sky while the dome is handing over to it.
    let bakesDome = dome != nil && environment.domeWeight >= 1
    runtime.setPassActive(.sky, active: active
      && !bakesDome
      && atmosphere.planet == nil)
    runtime.setPassActive(.skyClear, active: active
      && !bakesDome
      && atmosphere.planet == nil)
    runtime.setPassActive(.dome, active: active
      && bakesDome
      && atmosphere.planet == nil)
    runtime.setPassActive(.atmosphereEnv, active: active && atmosphere.planet != nil)

    guard active, bakesDome, let dome else { return }

    // The bake draws the dome with this frame's color.
    environment.bakedDomeColor = dome.color
    setVector(.iblTint, SIMD4(1, 1, 1, 1))

    gl.bindTexture(target: GL_TEXTURE_2D, texture: runtime.texture(.dome, named: .dome))
    gl.texSubImage2D(target: GL_TEXTURE_2D,
                     level: 0,
                     xOffset: 0,
                     yOffset: 0,
                     width: GLsizei(dome.smallSize.x),
                     height: GLsizei(dome.smallSize.y),
                     format: GL_RGBA,
                     type: GLenum(GL_HALF_FLOAT),
                     pixels: environment.distantSun == nil ? dome.small : dome.smallFull)
  }

  private func domeChanged()
  {
    environment.iblNeedsBake = true
    environment.revision += 1
  }

  private static let halfOne: UInt16 = 0x3C00

  private static func expand(_ m: Akari.Math.Float3x3) -> Akari.Math.Float4x4
  {
    Akari.Math.Float4x4(columns: (SIMD4(m.columns.0, 0), SIMD4(m.columns.1, 0), SIMD4(m.columns.2, 0), SIMD4(0, 0, 0, 1)))
  }
}
