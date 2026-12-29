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

// The deferred graph's buffers, where each enum case is one texture in attachment order.

extension Akari.RenderGraph
{
  enum GBuffer: String, RenderBuffer
  {
    case diffuse
    case position
    case normal
    case material
    case velocity
    case specular
    case ptexA
    case ptexB

    static let name = "gbuffer"
    static var options: BufferOptions
    {
      .init(depth: true)
    }

    var format: Format
    {
      switch self
      {
        case .diffuse,
             .normal,
             .material: .f16x4
        case .position: .f32x4
        case .velocity: .f16x2
        // What the surface reflects when facing the eye while it is not a metal, at eight bits per channel.
        case .specular: .u8x4
        case .ptexA,
             .ptexB: .i32x1
      }
    }
  }

  enum EnvCubeBuffer: String, RenderBuffer
  {
    case envCube

    static let name = "envCube"
    static var options: BufferOptions
    {
      .init(depth: nil,
            mips: true,
            textureDepth: false,
            size: [256, 256],
            cube: true,
            mipLevels: 9)
    }
  }

  /// The default sky without its clouds, which the background lays the sharp clouds over pixel by pixel.
  enum SkyClearBuffer: String, RenderBuffer
  {
    case skyClear

    static let name = "skyClear"
    static var options: BufferOptions
    {
      .init(depth: nil,
            mips: false,
            textureDepth: false,
            size: [64, 64],
            cube: true,
            mipLevels: 1)
    }
  }

  enum DomeBuffer: String, RenderBuffer
  {
    case dome

    static let name = "dome"
    static var options: BufferOptions
    {
      .init(depth: nil,
            mips: false,
            textureDepth: false,
            size: [1024, 512])
    }
  }

  enum ColorBuffer: String, RenderBuffer
  {
    case final

    static let name = "color"
  }

  /// The nearest surface facing away at each pixel, which gives reflections the far side of what the camera sees.
  enum BackGBuffer: String, RenderBuffer
  {
    case backDiffuse
    case backPosition
    case backNormal
    case backMaterial

    static let name = "backGbuffer"
    static var options: BufferOptions
    {
      .init(depth: true)
    }

    var format: Format
    {
      self == .backPosition ? .f32x4 : .f16x4
    }
  }

  /// The closest depth under each texel of half resolution depth, in five levels side by side, so reflection rays can
  /// skip whole cells.
  enum HizBuffer: String, RenderBuffer
  {
    case hiz

    static let name = "hiz"

    var format: Format
    {
      .f32x1
    }

    var scale: Double?
    {
      0.5
    }
  }

  enum SsgiPrepBuffer: String, RenderBuffer
  {
    case ssgiDepth
    case ssgiNormal
    case ssgiRadiance

    static let name = "ssgiPrep"

    var format: Format
    {
      switch self
      {
        case .ssgiDepth: .f32x1
        case .ssgiNormal,
             .ssgiRadiance: .f16x4
      }
    }

    var scale: Double?
    {
      0.5
    }
  }

  enum SsgiPyramidBuffer: String, RenderBuffer
  {
    case ssgiPyramidDepth
    case ssgiPyramidNormal
    case ssgiPyramidRadiance

    static let name = "ssgiPyramid"

    var format: Format
    {
      switch self
      {
        case .ssgiPyramidDepth: .f32x1
        case .ssgiPyramidNormal,
             .ssgiPyramidRadiance: .f16x4
      }
    }

    var scale: Double?
    {
      0.5
    }
  }

  enum SsgiBuffer: String, RenderBuffer
  {
    case ssgiRaw
    case ssgiSpecRaw
    case ssgiBentRaw

    static let name = "ssgi"

    var scale: Double?
    {
      0.5
    }
  }

  enum SsgiAccumBuffer: String, RenderBuffer
  {
    case ssgiAccum
    case ssgiSpecAccum
    case ssgiBentAccum

    static let name = "ssgiAccum"

    var scale: Double?
    {
      0.5
    }
  }

  enum SsgiHistoryBuffer: String, RenderBuffer
  {
    case ssgiHistory
    case ssgiSpecHistory
    case ssgiBentHistory

    static let name = "ssgiHistory"
    static var options: BufferOptions
    {
      .init(latency: .ring(2))
    }

    var scale: Double?
    {
      0.5
    }
  }

  enum PointShadowRawBuffer: String, RenderBuffer
  {
    case pointShadowRaw0
    case pointShadowRaw1
    case pointShadowRaw2
    case pointShadowRaw3
    case pointShadowGuide

    static let name = "pointShadowRaw"

    var scale: Double?
    {
      0.5
    }
  }

  enum PointShadowBlurBuffer: String, RenderBuffer
  {
    case pointShadowBlur0
    case pointShadowBlur1
    case pointShadowBlur2
    case pointShadowBlur3

    static let name = "pointShadowBlur"

    var scale: Double?
    {
      0.5
    }
  }

  enum PointShadowBuffer: String, RenderBuffer
  {
    case pointShadow0
    case pointShadow1
    case pointShadow2
    case pointShadow3

    static let name = "pointShadow"

    var scale: Double?
    {
      0.5
    }
  }

  enum VolumeScatterBuffer: String, RenderBuffer
  {
    case volumeScatter

    static let name = "volumeScatter"

    var scale: Double?
    {
      0.5
    }
  }

  enum VolumeIntegratedBuffer: String, RenderBuffer
  {
    case volumeIntegrated

    static let name = "volumeIntegrated"

    var scale: Double?
    {
      0.5
    }
  }

  enum SsrBuffer: String, RenderBuffer
  {
    case ssrRadiance
    case ssrGuide
    case ssrMotion
    case ssrRay

    static let name = "ssr"

    var scale: Double?
    {
      0.5
    }

    /// The motion buffer holds where the reflected image was last frame and how far the reflected surface moved on its
    /// own. The ray buffer holds each ray's direction and odds.
    var format: Format
    {
      .f16x4
    }
  }

  /// Each pixel's reflection, rebuilt from its own rays and its neighbours' rays.
  enum SsrResolveBuffer: String, RenderBuffer
  {
    case ssrResolved

    static let name = "ssrResolve"

    var scale: Double?
    {
      0.5
    }
  }

  enum SsrAccumBuffer: String, RenderBuffer
  {
    case ssrAccum
    case ssrMotionMemory

    static let name = "ssrAccum"

    var scale: Double?
    {
      0.5
    }

    /// The memory fades how much the reflection moved here lately, so a trail left behind clears as fast as it formed.
    var format: Format
    {
      self == .ssrMotionMemory ? .f16x1 : .f16x4
    }
  }

  enum SsrHistoryBuffer: String, RenderBuffer
  {
    case ssrHistory
    case ssrGuideHistory
    case ssrMotionHistory

    static let name = "ssrHistory"
    static var options: BufferOptions
    {
      .init(latency: .ring(2))
    }

    var format: Format
    {
      self == .ssrMotionHistory ? .f16x1 : .f16x4
    }

    var scale: Double?
    {
      0.5
    }
  }

  enum SunShadowRawBuffer: String, RenderBuffer
  {
    case sunShadowRaw

    static let name = "sunShadowRaw"

    var format: Format
    {
      .f16x2
    }
  }

  enum SunShadowAccumBuffer: String, RenderBuffer
  {
    case sunShadowAccum

    static let name = "sunShadowAccum"
  }

  enum SunShadowHistoryBuffer: String, RenderBuffer
  {
    case sunShadowHistory

    static let name = "sunShadowHistory"
    static var options: BufferOptions
    {
      .init(latency: .ring(2))
    }
  }

  enum SunShadowBlurBuffer: String, RenderBuffer
  {
    case sunShadowBlurH

    static let name = "sunShadowBlur"

    var format: Format
    {
      .f16x2
    }
  }

  enum SunShadowSoftBuffer: String, RenderBuffer
  {
    case sunShadowSoft

    static let name = "sunShadowSoft"

    var format: Format
    {
      .f16x1
    }
  }

  /// How much of the dome reaches each gbuffer pixel. It is full float so the lighting pass reads back exactly what it
  /// would compute.
  enum SkyOpenBuffer: String, RenderBuffer
  {
    case skyOpen

    static let name = "skyOpen"

    var format: Format
    {
      .f32x1
    }
  }

  /// The nearest glass that each glass light sees, with its position, distance and normal in the light's atlas tile.
  enum GlassNearBuffer: String, RenderBuffer
  {
    case glassNear
    case glassNearNormal

    static let name = "glassNear"
    static var options: BufferOptions
    {
      .init(depth: true, size: [GlassAtlas.width, GlassAtlas.height])
    }

    var format: Format
    {
      self == .glassNear ? .f32x4 : .f16x4
    }

    var scale: Double?
    {
      nil
    }
  }

  /// The farthest glass that each glass light sees, with its distance from the light and its normal, where light leaves
  /// the glass.
  enum GlassFarBuffer: String, RenderBuffer
  {
    case glassFar
    case glassFarNormal

    static let name = "glassFar"
    static var options: BufferOptions
    {
      .init(depth: true, size: [GlassAtlas.width, GlassAtlas.height])
    }

    var format: Format
    {
      self == .glassFar ? .f32x1 : .f16x4
    }

    var scale: Double?
    {
      nil
    }
  }

  /// The next glass behind the one nearest each glass light, laid out like the nearest.
  enum GlassBehindNearBuffer: String, RenderBuffer
  {
    case glassBehindNear
    case glassBehindNearNormal

    static let name = "glassBehindNear"
    static var options: BufferOptions
    {
      .init(depth: true, size: [GlassAtlas.width, GlassAtlas.height])
    }

    var format: Format
    {
      self == .glassBehindNear ? .f32x4 : .f16x4
    }

    var scale: Double?
    {
      nil
    }
  }

  /// The far side of that next glass.
  enum GlassBehindFarBuffer: String, RenderBuffer
  {
    case glassBehindFar
    case glassBehindFarNormal

    static let name = "glassBehindFar"
    static var options: BufferOptions
    {
      .init(depth: true, size: [GlassAtlas.width, GlassAtlas.height])
    }

    var format: Format
    {
      self == .glassBehindFar ? .f32x1 : .f16x4
    }

    var scale: Double?
    {
      nil
    }
  }

  /// The optical depth of the glass nearest each glass light and of the glass behind it, each in color.
  enum GlassTransmitBuffer: String, RenderBuffer
  {
    case glassTransmit
    case glassTransmitBehind

    static let name = "glassTransmit"
    static var options: BufferOptions
    {
      .init(depth: true, size: [GlassAtlas.width, GlassAtlas.height])
    }

    var format: Format
    {
      .f16x4
    }

    var scale: Double?
    {
      nil
    }
  }

  /// Holds each glass light's caustics in that light's tile of the glass atlas layout. A caustic is the light the glass refracts
  /// onto the first surface it meets, summed over every sample traced so far. The sun's caustics are stored as a fraction of the
  /// sun's light, because the shading colors them afterwards. The rgb channels hold the light and alpha holds how much of the texel
  /// the grid cells covered. The depth plane holds that coverage multiplied by the distance from the light.
  ///
  /// Both planes are full floats. A finished tile sums every sample on top of what it held, so a half float's sum soon grows too
  /// large for one more sample to change it. The coverage would then stop growing while the distance kept growing, and the
  /// shading would no longer find the caustic at the distance it landed.
  enum GlassCausticBuffer: String, RenderBuffer
  {
    case glassCaustic
    case glassCausticDepth

    static let name = "glassCaustic"
    static var options: BufferOptions
    {
      .init(size: [GlassAtlas.width, GlassAtlas.height])
    }

    var format: Format
    {
      self == .glassCaustic ? .f32x4 : .f32x1
    }

    var scale: Double?
    {
      nil
    }
  }

  /// The sunlight that the waves gather onto the sea floor relative to what calm water gathers, how much of each pixel
  /// the water's cells covered, and that coverage multiplied by log2 depth.
  enum WaterCausticBuffer: String, RenderBuffer
  {
    case waterCaustic

    static let name = "waterCaustic"
  }

  enum TaaBuffer: String, RenderBuffer
  {
    case final

    static let name = "taa"
  }

  enum UpscaleInputBuffer: String, RenderBuffer
  {
    case upscaleColor
    case upscaleVelocity
    /// How little each pixel leans on the frames before it, since glass shows things that move apart from its surface.
    case upscaleReactive

    static let name = "upscaleInput"

    var format: Format
    {
      switch self
      {
        case .upscaleColor: .f16x4
        case .upscaleVelocity: .f16x2
        case .upscaleReactive: .f16x1
      }
    }
  }

  /// What the denoising upscaler reads about each surface: its diffuse color, what it reflects toward the eye, the way it
  /// faces in the world, and how rough it is.
  enum UpscaleGuideBuffer: String, RenderBuffer
  {
    case guideDiffuse
    case guideSpecular
    case guideNormal
    case guideRoughness

    static let name = "upscaleGuides"

    var format: Format
    {
      switch self
      {
        case .guideDiffuse,
             .guideSpecular: .u8x4
        case .guideNormal: .f16x4
        case .guideRoughness: .f16x1
      }
    }
  }

  /// The upscaled frame with its fine detail sharpened.
  enum SharpenBuffer: String, RenderBuffer
  {
    case sharpened

    static let name = "sharpen"
  }

  enum SupersampleBuffer: String, RenderBuffer
  {
    case supersample

    static let name = "supersample"
  }

  enum HistoryBuffer: String, RenderBuffer
  {
    case history

    static let name = "history"
    static var options: BufferOptions
    {
      .init(latency: .ring(2))
    }
  }

  enum TonemapBuffer: String, RenderBuffer
  {
    case tonemap

    static let name = "tonemap"
  }

  enum OutlineMaskBuffer: String, RenderBuffer
  {
    case outlineMask

    static let name = "outlineMask"
    static var options: BufferOptions
    {
      .init(depth: true)
    }

    var format: Format
    {
      .f32x2
    }
  }

  enum OutlineEdgeBuffer: String, RenderBuffer
  {
    case outlineEdge

    static let name = "outlineEdge"

    var format: Format
    {
      .f32x2
    }
  }

  enum OutlineSpanBuffer: String, RenderBuffer
  {
    case outlineSpan

    static let name = "outlineSpan"

    var format: Format
    {
      .f32x2
    }
  }

  enum OutlineBuffer: String, RenderBuffer
  {
    case outline

    static let name = "outline"
  }

  enum AovBuffer: String, RenderBuffer
  {
    case aovPrimId
    case aovInstanceId
    case aovDepth

    static let name = "aov"

    var format: Format
    {
      switch self
      {
        case .aovPrimId,
             .aovInstanceId: .i32x1
        case .aovDepth: .f32x1
      }
    }
  }

  enum VolumeShadowBuffer: String, RenderBuffer
  {
    case volumeShadow

    static let name = "volumeShadow"
    static var options: BufferOptions
    {
      .init(size: [2048, 1024])
    }

    var scale: Double?
    {
      nil
    }
  }

  enum MotionTiles8Buffer: String, RenderBuffer
  {
    case motionTile8

    static let name = "motionTiles8"
  }

  enum MotionTilesBuffer: String, RenderBuffer
  {
    case motionTileMax

    static let name = "motionTiles"
  }

  enum MotionNeighborsBuffer: String, RenderBuffer
  {
    case motionNeighborMax

    static let name = "motionNeighbors"
  }

  enum MotionBlurBuffer: String, RenderBuffer
  {
    case motionBlurred

    static let name = "motionBlur"
  }

  enum BloomDown0Buffer: String, RenderBuffer
  {
    case bloomDown0

    static let name = "bloomDown0"

    var scale: Double?
    {
      0.5
    }
  }

  enum BloomDown1Buffer: String, RenderBuffer
  {
    case bloomDown1

    static let name = "bloomDown1"

    var scale: Double?
    {
      0.25
    }
  }

  enum BloomDown2Buffer: String, RenderBuffer
  {
    case bloomDown2

    static let name = "bloomDown2"

    var scale: Double?
    {
      0.125
    }
  }

  enum BloomDown3Buffer: String, RenderBuffer
  {
    case bloomDown3

    static let name = "bloomDown3"

    var scale: Double?
    {
      0.0625
    }
  }

  enum BloomDown4Buffer: String, RenderBuffer
  {
    case bloomDown4

    static let name = "bloomDown4"

    var scale: Double?
    {
      0.03125
    }
  }

  enum BloomDown5Buffer: String, RenderBuffer
  {
    case bloomDown5

    static let name = "bloomDown5"

    var scale: Double?
    {
      0.015625
    }
  }

  enum BloomUp0Buffer: String, RenderBuffer
  {
    case bloomUp0

    static let name = "bloomUp0"

    var scale: Double?
    {
      0.5
    }
  }

  enum BloomUp1Buffer: String, RenderBuffer
  {
    case bloomUp1

    static let name = "bloomUp1"

    var scale: Double?
    {
      0.25
    }
  }

  enum BloomUp2Buffer: String, RenderBuffer
  {
    case bloomUp2

    static let name = "bloomUp2"

    var scale: Double?
    {
      0.125
    }
  }

  enum BloomUp3Buffer: String, RenderBuffer
  {
    case bloomUp3

    static let name = "bloomUp3"

    var scale: Double?
    {
      0.0625
    }
  }

  enum BloomUp4Buffer: String, RenderBuffer
  {
    case bloomUp4

    static let name = "bloomUp4"

    var scale: Double?
    {
      0.03125
    }
  }

  enum LensStreakBuffer: String, RenderBuffer
  {
    case lensStreakA
    case lensStreakB

    static let name = "lensStreak"

    var scale: Double?
    {
      0.25
    }
  }

  enum LensStreakWideBuffer: String, RenderBuffer
  {
    case lensStreakWide

    static let name = "lensStreakWide"

    var scale: Double?
    {
      0.25
    }
  }

  enum LensGhostsBuffer: String, RenderBuffer
  {
    case lensGhosts

    static let name = "lensGhosts"

    var scale: Double?
    {
      0.25
    }
  }

  enum FogSimHalfBuffer: String, RenderBuffer
  {
    case fogSimHalf

    static let name = "fogSimHalf"

    var scale: Double?
    {
      0.5
    }
  }

  enum DofBuffer: String, RenderBuffer
  {
    case dofColor

    static let name = "dof"
  }

  enum DofDepthBuffer: String, RenderBuffer
  {
    case dofDepth

    static let name = "dofDepth"

    var format: Format
    {
      .f32x1
    }
  }

  enum DofTiles8Buffer: String, RenderBuffer
  {
    case dofTile8

    static let name = "dofTiles8"
  }

  enum DofTilesBuffer: String, RenderBuffer
  {
    case dofTileMax

    static let name = "dofTiles"
  }

  enum DofNeighborsBuffer: String, RenderBuffer
  {
    case dofNeighborMax

    static let name = "dofNeighbors"
  }

  enum DofHalfSourceBuffer: String, RenderBuffer
  {
    case dofHalfSource

    static let name = "dofHalfSource"

    var scale: Double?
    {
      0.5
    }
  }

  enum DofHalfBuffer: String, RenderBuffer
  {
    case dofHalfColor

    static let name = "dofHalf"

    var scale: Double?
    {
      0.5
    }
  }

  enum TransparentAccumBuffer: String, RenderBuffer
  {
    case tColor
    case tReflect
    case tTransmit
    case tOffset
    case tDepth
    case tVelocity

    static let name = "transparentAccum"
    static var options: BufferOptions
    {
      .init(depth: true)
    }
  }

  /// The glass nearest the camera at each pixel, with its eye position, where w is one past its prim id when there is
  /// glass, and its normal.
  enum GlassFrontBuffer: String, RenderBuffer
  {
    case glassFront
    case glassFrontNormal

    static let name = "glassFront"
    static var options: BufferOptions
    {
      .init(depth: true)
    }

    var format: Format
    {
      self == .glassFront ? .f32x4 : .f16x4
    }
  }

  /// The glass farthest from the camera at each pixel, where a view ray leaves it.
  enum GlassBackBuffer: String, RenderBuffer
  {
    case glassBack
    case glassBackNormal

    static let name = "glassBack"
    static var options: BufferOptions
    {
      .init(depth: true)
    }

    var format: Format
    {
      self == .glassBack ? .f32x4 : .f16x4
    }
  }

  /// The next glass behind the nearest at each pixel, laid out like the nearest.
  enum GlassBehindFrontBuffer: String, RenderBuffer
  {
    case glassBehindFront
    case glassBehindFrontNormal

    static let name = "glassBehindFront"
    static var options: BufferOptions
    {
      .init(depth: true)
    }

    var format: Format
    {
      self == .glassBehindFront ? .f32x4 : .f16x4
    }
  }

  /// The far side of the next glass behind the nearest.
  enum GlassBehindBackBuffer: String, RenderBuffer
  {
    case glassBehindBack
    case glassBehindBackNormal

    static let name = "glassBehindBack"
    static var options: BufferOptions
    {
      .init(depth: true)
    }

    var format: Format
    {
      self == .glassBehindBack ? .f32x4 : .f16x4
    }
  }

  /// The transparent surfaces behind the nearest glass, summed the same way as the whole accumulation.
  enum TransparentBehindBuffer: String, RenderBuffer
  {
    case bColor
    case bReflect
    case bTransmit

    static let name = "transparentBehind"
    static var options: BufferOptions
    {
      .init(depth: true)
    }
  }

  enum TransparentResolvedBuffer: String, RenderBuffer
  {
    case tResolved
    case tSurface

    static let name = "transparentResolved"
  }

  /// The upscaled frame, with a still view's glass averaged over frames.
  enum GlassStillBuffer: String, RenderBuffer
  {
    case glassStill

    static let name = "glassStill"
  }

  /// The averaged frame from the last frame.
  enum GlassStillHistoryBuffer: String, RenderBuffer
  {
    case glassStillHistory

    static let name = "glassStillHistory"
    static var options: BufferOptions
    {
      .init(latency: .ring(2))
    }
  }

  enum AtmosTransmittanceBuffer: String, RenderBuffer
  {
    case atmosTransmittance

    static let name = "atmosTransmittance"
    static var options: BufferOptions
    {
      .init(size: [256, 64])
    }

    var scale: Double?
    {
      nil
    }
  }

  enum AtmosMultiScatterBuffer: String, RenderBuffer
  {
    case atmosMultiScatter
    case atmosIrradiance

    static let name = "atmosMultiScatter"
    static var options: BufferOptions
    {
      .init(size: [32, 32])
    }

    var scale: Double?
    {
      nil
    }
  }

  enum AtmosSkyViewBuffer: String, RenderBuffer
  {
    case atmosSkyView

    static let name = "atmosSkyView"
    static var options: BufferOptions
    {
      .init(size: [192, 108])
    }

    var scale: Double?
    {
      nil
    }
  }

  enum PlanetCloudMapBuffer: String, RenderBuffer
  {
    case planetCloudMap

    static let name = "planetCloudMap"
    static var options: BufferOptions
    {
      .init(size: [4096, 2048])
    }

    var format: Format
    {
      .f16x1
    }

    var scale: Double?
    {
      nil
    }
  }

  enum AtmosAerialBuffer: String, RenderBuffer
  {
    case atmosAerial

    static let name = "atmosAerial"
    static var options: BufferOptions
    {
      .init(size: [256, 128])
    }

    var scale: Double?
    {
      nil
    }
  }

  // Image based lighting textures that LabFX adds on its own. They are declared for pass inputs but never written out.

  enum DfgBuffer: String, RenderBuffer
  {
    case dfg

    static let name = "dfg"
  }

  enum IrradianceBuffer: String, RenderBuffer
  {
    case irradiance

    static let name = "irradiance"
  }

  enum PrefilteredBuffer: String, RenderBuffer
  {
    case prefiltered

    static let name = "prefiltered"
  }

  /// The bloom chain's levels, finest first.
  static let bloomDown: [TextureRef] = [
    BloomDown0Buffer.bloomDown0.ref,
    BloomDown1Buffer.bloomDown1.ref,
    BloomDown2Buffer.bloomDown2.ref,
    BloomDown3Buffer.bloomDown3.ref,
    BloomDown4Buffer.bloomDown4.ref,
    BloomDown5Buffer.bloomDown5.ref,
  ]

  static let bloomUp: [TextureRef] = [
    BloomUp0Buffer.bloomUp0.ref,
    BloomUp1Buffer.bloomUp1.ref,
    BloomUp2Buffer.bloomUp2.ref,
    BloomUp3Buffer.bloomUp3.ref,
    BloomUp4Buffer.bloomUp4.ref,
  ]
}
