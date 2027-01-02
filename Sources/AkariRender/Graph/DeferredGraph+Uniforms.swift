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

extension Akari.RenderGraph
{
  /// The uniforms that the deferred graph's shaders declare, each typed once for every shader that reads it.
  enum Uniforms
  {
    static let aovProjection = Uniform<SIMD4<Float>>("u_aovProjection")
    static let atmosCamera = Uniform<SIMD4<Float>>("u_atmosCamera")
    static let atmosFrame = Uniform<SIMD4<Float>>("u_atmosFrame")
    static let atmosGround = Uniform<SIMD4<Float>>("u_atmosGround")
    static let atmosMie = Uniform<SIMD4<Float>>("u_atmosMie")
    static let atmosMieExtra = Uniform<SIMD4<Float>>("u_atmosMieExtra")
    static let atmosOzone = Uniform<SIMD4<Float>>("u_atmosOzone")
    static let atmosphere = Uniform<SIMD4<Float>>("u_atmosphere")
    static let atmosPlanetFromWorld = Uniform<Akari.Matrix4>("u_atmosPlanetFromWorld")
    static let atmosRayleigh = Uniform<SIMD4<Float>>("u_atmosRayleigh")
    static let atmosSun = Uniform<SIMD4<Float>>("u_atmosSun")
    static let bloom = Uniform<SIMD4<Float>>("u_bloom")
    static let bloomFilter = Uniform<SIMD4<Float>>("u_bloomFilter")
    static let bloomTint = Uniform<SIMD4<Float>>("u_bloomTint")
    static let currViewProj = Uniform<Akari.Matrix4>("u_currViewProj")
    static let directionalRefOffset = Uniform<SIMD4<Float>>("u_directionalRefOffset")
    static let dof = Uniform<SIMD4<Float>>("u_dof")
    static let dofSampling = Uniform<SIMD4<Float>>("u_dofSampling")
    static let domeColor = Uniform<SIMD4<Float>>("u_domeColor")
    static let domeEnabled = Uniform<Float>("u_domeEnabled")
    static let domeBackground = Uniform<Float>("u_domeBackground")
    static let domeFromSky = Uniform<Akari.Matrix4>("u_domeFromSky")
    static let domeFromWorld = Uniform<Akari.Matrix4>("u_domeFromWorld")
    /// The slope of the display's transfer curve, which sizes the dither.
    static let displaySlope = Uniform<SIMD3<Float>>("u_display_slope", auto: .displaySlope)
    /// The view transform's exposure in stops, shared with the LabGL tonemap.
    static let exposure = Uniform<Float>("exposure")
    static let eyeToLightRotation = Uniform<Akari.Matrix4>("u_eyeToLightRotation")
    static let eyeToWorld = Uniform<Akari.Matrix4>("u_eyeToWorld")
    static let fogSimMax = Uniform<SIMD4<Float>>("u_fogSimMax")
    static let fogSimMin = Uniform<SIMD4<Float>>("u_fogSimMin")
    static let frameIndex = Uniform<Int32>("frameIndex")
    /// The view transform's display gamma, shared with the LabGL tonemap.
    static let gamma = Uniform<Float>("gamma")
    /// x is 1 when the sun has glass maps and y is 1 when any local light has them. z is 1 when there is glass to see through. Each
    /// bit of w marks a glass atlas tile that holds caustics.
    static let glass = Uniform<SIMD4<Float>>("u_glass")
    /// How much of this frame's glass a still view blends in. A value of 1 keeps nothing from before.
    static let glassStill = Uniform<SIMD4<Float>>("u_glassStill")
    /// The lights hidden from what is seen through glass. x is one when a local light is hidden, and y and z are zero
    /// when the dome or the sun is hidden.
    static let throughGlass = Uniform<SIMD4<Float>>("u_throughGlass")
    static let gridInvProj = Uniform<Akari.Matrix4>("u_gridInvProj")
    /// How many gbuffer pixels one pixel covers, of the half size effects in x and y and of the reflections in z and w.
    static let halfScale = Uniform<SIMD4<Float>>("u_halfScale")
    static let horizonScan = Uniform<SIMD4<Float>>("u_horizonScan")
    static let iblEnabled = Uniform<Float>("u_iblEnabled")
    static let iblTint = Uniform<SIMD4<Float>>("u_iblTint")
    static let invProj = Uniform<Akari.Matrix4>("u_invProj")
    static let motionBlur = Uniform<SIMD4<Float>>("u_motionBlur")
    static let motionSize = Uniform<SIMD4<Float>>("u_motionSize")
    static let outline = Uniform<SIMD4<Float>>("u_outline")
    static let outlineColor = Uniform<SIMD4<Float>>("u_outlineColor")
    static let planet = Uniform<SIMD4<Float>>("u_planet")
    static let planetCity = Uniform<SIMD4<Float>>("u_planetCity")
    static let planetCloudMarchSteps = Uniform<Float>("u_planetCloudMarchSteps")
    static let planetClouds = Uniform<SIMD4<Float>>("u_planetClouds")
    static let planetCloudShape = Uniform<SIMD4<Float>>("u_planetCloudShape")
    static let planetLook = Uniform<Akari.Matrix4>("u_planetLook")
    static let planetOcean = Uniform<SIMD4<Float>>("u_planetOcean")
    static let planetPaletteA = Uniform<Akari.Matrix4>("u_planetPaletteA")
    static let planetPaletteB = Uniform<Akari.Matrix4>("u_planetPaletteB")
    static let planetStyle = Uniform<SIMD4<Float>>("u_planetStyle")
    static let planetTerrain = Uniform<SIMD4<Float>>("u_planetTerrain")
    static let pointLightColorRadius0 = Uniform<SIMD4<Float>>("u_pointLightColorRadius0")
    static let pointLightColorRadius1 = Uniform<SIMD4<Float>>("u_pointLightColorRadius1")
    static let pointLightColorRadius2 = Uniform<SIMD4<Float>>("u_pointLightColorRadius2")
    static let pointLightColorRadius3 = Uniform<SIMD4<Float>>("u_pointLightColorRadius3")
    static let pointLightCount = Uniform<Float>("u_pointLightCount")
    /// Whether the per tile light lists are ready, which is 1 once they are, and the side of a tile in pixels.
    static let lightTileInfo = Uniform<SIMD4<Float>>("u_lightTileInfo")
    static let glassOccluderCount = Uniform<Float>("u_glassOccluderCount")
    static let pointLightPosIntensity0 = Uniform<SIMD4<Float>>("u_pointLightPosIntensity0")
    static let pointLightPosIntensity1 = Uniform<SIMD4<Float>>("u_pointLightPosIntensity1")
    static let pointLightPosIntensity2 = Uniform<SIMD4<Float>>("u_pointLightPosIntensity2")
    static let pointLightPosIntensity3 = Uniform<SIMD4<Float>>("u_pointLightPosIntensity3")
    static let prevViewProj = Uniform<Akari.Matrix4>("u_prevViewProj")
    static let probeGridMax = Uniform<SIMD4<Float>>("u_probeGridMax")
    static let probeGridMin = Uniform<SIMD4<Float>>("u_probeGridMin")
    static let probeGridSize = Uniform<SIMD4<Float>>("u_probeGridSize")
    /// How much the sky maps stand in for probes that are still baking. It is one until the bake lands, and then it
    /// fades out.
    static let probeStandIn = Uniform<Float>("u_probeStandIn")
    /// How many sphere probes light surfaces. The rest are fitted around glass for the view through it.
    static let probeSpheresShaded = Uniform<Float>("u_probeSpheresShaded")
    static let proj = Uniform<Akari.Matrix4>("u_proj")
    static let ptexParams = Uniform<SIMD4<Int32>>("u_ptexParams")
    static let punctualShadowEnabled = Uniform<Float>("u_punctualShadowEnabled")
    static let renderScale = Uniform<SIMD4<Float>>("u_renderScale")
    static let shadowBias = Uniform<SIMD4<Float>>("u_shadowBias")
    static let shadowedPointLightCount = Uniform<Float>("u_shadowedPointLightCount")
    static let shadowEnabled = Uniform<Float>("u_shadowEnabled")
    static let shadowLevelCount = Uniform<Float>("u_shadowLevelCount")
    static let shadowLodRange = Uniform<SIMD4<Float>>("u_shadowLodRange")
    /// What a surface facing the strike in the sky takes from it, and 2 when its bolt reaches for the ground, 1 when it
    /// stays in the cloud and 0 when there is none.
    static let lightning = Uniform<SIMD4<Float>>("u_lightning")
    /// The way to the strike, and the number that shapes its bolt.
    static let lightningDirection = Uniform<SIMD4<Float>>("u_lightningDirection")
    /// The light a strike's clouds send down, and 1 while there is a strike.
    static let lightningSky = Uniform<SIMD4<Float>>("u_lightningSky")
    static let skyDisk = Uniform<SIMD4<Float>>("u_skyDisk")
    /// The sky's own sun or moon, even while a strike lights the scene in its place.
    static let skySunDirection = Uniform<SIMD4<Float>>("u_skySunDirection")
    static let skySunIrradiance = Uniform<SIMD4<Float>>("u_skySunIrradiance")
    /// The default sky's clouds: their coverage, altitude in km, size in km and density.
    static let skyClouds = Uniform<SIMD4<Float>>("u_skyClouds")
    /// The clouds' softness, tear, drift in km, and the share of their shadow over 1, or 0 when the sky has none.
    static let skyCloudLook = Uniform<SIMD4<Float>>("u_skyCloudLook")
    /// The kilometers in a world unit, which the clouds' shadows are measured in.
    static let skyCloudScale = Uniform<Float>("u_skyCloudScale")
    /// How bright the higher cloud above the layer is where it shows through.
    static let skyCloudGlow = Uniform<Float>("u_skyCloudGlow")
    /// How much fine billow the clouds have, from the soft layer at 0.
    static let skyCloudDetail = Uniform<Float>("u_skyCloudDetail")
    /// The sky maps' tile size, the world units per texel, the depth per world unit, and whether the maps are drawn.
    static let skyMaps = Uniform<SIMD4<Float>>("u_skyMaps")
    static let ssgi = Uniform<SIMD4<Float>>("u_ssgi")
    static let ssgiSize = Uniform<SIMD4<Float>>("u_ssgiSize")
    static let ssr = Uniform<SIMD4<Float>>("u_ssr")
    /// How much light the corners of the frame lose, and how far in from them that reaches.
    static let vignette = Uniform<SIMD4<Float>>("u_vignette")
    /// How hard the sharpening pass works, from 0 to 1.
    static let sharpening = Uniform<Float>("sharpening")
    static let sunDirection = Uniform<SIMD4<Float>>("u_sunDirection")
    static let sunAzimuth = Uniform<Float>("sunAzimuth")
    static let sunHeight = Uniform<Float>("sunHeight")
    /// How far the default sky's moon is above the horizon at midnight, in degrees.
    static let moonHighest = Uniform<Float>("moonHighest")
    /// The moon's strength and the color of its light, over a white full moon.
    static let moonTint = Uniform<SIMD4<Float>>("moonTint")
    static let sunIrradiance = Uniform<SIMD4<Float>>("u_sunIrradiance")
    static let supersampleScale = Uniform<SIMD4<Float>>("u_supersampleScale")
    static let taa = Uniform<SIMD4<Float>>("u_taa")
    static let taaJitter = Uniform<SIMD4<Float>>("u_taaJitter")
    static let transparency = Uniform<SIMD4<Float>>("u_transparency")
    static let view = Uniform<Akari.Matrix4>("u_view", auto: .viewMatrix)
    /// The output size, and the radius of the preview balls and how far they stay from the edge, in pixels.
    static let previewBalls = Uniform<SIMD4<Float>>("u_previewBalls")
    static let viewGrid = Uniform<SIMD4<Float>>("u_viewGrid")
    static let viewShading = Uniform<SIMD4<Float>>("u_viewShading")
    static let volume = Uniform<SIMD4<Float>>("u_volume")
    static let volumeAlbedo = Uniform<SIMD4<Float>>("u_volumeAlbedo")
    static let volumeFlow = Uniform<SIMD4<Float>>("u_volumeFlow")
    /// The share a new frame has in the fog's history, or 0 when it has none to blend with.
    static let volumeHistory = Uniform<Float>("u_volumeHistory")
    static let volumeLayer = Uniform<SIMD4<Float>>("u_volumeLayer")
    static let volumeLook = Uniform<SIMD4<Float>>("u_volumeLook")
    static let volumeNoise = Uniform<SIMD4<Float>>("u_volumeNoise")
    static let volumeParams = Uniform<SIMD4<Float>>("u_volumeParams")
    static let volumePrevViewProj = Uniform<Akari.Matrix4>("u_volumePrevViewProj")
    static let volumeRange = Uniform<SIMD4<Float>>("u_volumeRange")
    static let volumeSun = Uniform<SIMD4<Float>>("u_volumeSun")
    static let volumeSunLevelBias = Uniform<Float>("u_volumeSunLevelBias")
    static let volumeTextureFromWorld = Uniform<Akari.Matrix4>("u_volumeTextureFromWorld")
    static let volumeWorldFromTexture = Uniform<Akari.Matrix4>("u_volumeWorldFromTexture")
    static let water = Uniform<SIMD4<Float>>("u_water")
    static let waterBounds = Uniform<SIMD4<Float>>("u_waterBounds")
    /// The cosine and sine of the water rectangle's heading, which its bounds are measured along.
    static let waterTurn = Uniform<SIMD4<Float>>("u_waterTurn")
    static let waterColor = Uniform<SIMD4<Float>>("u_waterColor")
    static let waterInvView = Uniform<Akari.Matrix4>("u_waterInvView")
    static let waterView = Uniform<Akari.Matrix4>("u_waterView")
    static let waterWaves = Uniform<SIMD4<Float>>("u_waterWaves")
    static let waterOcean = Uniform<SIMD4<Float>>("u_waterOcean")
    static let zUp = Uniform<Float>("u_zUp")
  }

  /// Samplers that read textures the engine binds itself, rather than graph buffers.
  enum Samplers
  {
    static let atmosGroundMap = Sampler("u_atmosGroundMap", .sampler2D)
    static let atmosNightMap = Sampler("u_atmosNightMap", .sampler2D)
    static let colorAtlas = Sampler("u_color_atlas", .sampler2D)
    static let domeMap = Sampler("u_domeMap", .sampler2D)
    static let emissiveAtlas = Sampler("u_emissive_atlas", .sampler2D)
    /// Each thin film's thickness in nanometers and its index. The gbuffer normal's alpha past one picks the row.
    static let filmTable = Sampler("u_filmTable", .sampler2D)
    static let fogDisturbers = Sampler("u_fogDisturbers", .sampler2D)
    static let fogSim = Sampler("u_fogSim", .sampler3D)
    static let ocean0 = Sampler("u_ocean0", .sampler2D)
    static let ocean1 = Sampler("u_ocean1", .sampler2D)
    static let ocean2 = Sampler("u_ocean2", .sampler2D)
    static let fogSimVelocity = Sampler("u_fogSimVelocity", .sampler3D)
    static let fogSimVisibility = Sampler("u_fogSimVisibility", .sampler3D)
    static let froxelDepth = Sampler("u_froxelDepth", .sampler2D)
    static let froxelHistory = Sampler("u_froxelHistory", .sampler2D)
    static let glassLights = Sampler("u_glassLights", .sampler2D)
    static let materialAtlas = Sampler("u_material_atlas", .sampler2D)
    static let materialConstants = Sampler("u_materialConstants", .sampler2D)
    static let normalAtlas = Sampler("u_normal_atlas", .sampler2D)
    static let outlineLabels = Sampler("u_outlineLabels", .sampler2D)
    static let pointLightData = Sampler("u_pointLightData", .sampler2D)
    /// Which lights can reach each tile of the gbuffer, with sixteen lights per channel.
    static let lightTiles = Sampler("u_lightTiles", .sampler2D)
    static let glassOccluders = Sampler("u_glassOccluders", .sampler2D)
    static let skyMap = Sampler("u_skyMap", .sampler2D)
    static let skyViews = Sampler("u_skyViews", .sampler2D)
    static let ltcMatrix = Sampler("u_ltcMatrix", .sampler2D)
    static let ltcAmplitude = Sampler("u_ltcAmplitude", .sampler2D)
    static let primBoxes = Sampler("u_primBoxes", .sampler2D)
    static let primStyle = Sampler("u_primStyle", .sampler2D)
    static let probeInfo = Sampler("u_probe_info", .sampler2D)
    static let probeSphere = Sampler("u_probe_sphere", .sampler2D)
    static let probeVolume = Sampler("u_probe_volume", .sampler2D)
    static let ptexAtlas = Sampler("u_ptexAtlas", .usampler2DArray)
    static let ptexHash = Sampler("u_ptexHash", .usampler2DArray)
    static let ptexTable = Sampler("u_ptexTable", .usampler2DArray)
    static let shadowAtlas = Sampler("u_shadow_atlas", .usampler2DArray)
    static let shadowData = Sampler("u_shadow_data", .sampler2D)
    static let shadowPagetable = Sampler("u_shadow_pagetable", .sampler2D)
    static let volumeDensity = Sampler("u_volumeDensity", .sampler3D)
  }
}
