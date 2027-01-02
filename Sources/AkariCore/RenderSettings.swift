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

/// A coarse quality tier. Presets pick feature sets and internal resolutions, and features can still be toggled
/// afterward.
public enum RenderQuality: String, Sendable, CaseIterable
{
  /// The mobile tier, with IBL, shadows and TAA.
  case low
  /// Balances quality with performance.
  case medium
  /// The full screen space stack at native resolution.
  case high
  /// Everything, including realtime ray tracing.
  case cinematic

  public init?(_ text: some StringProtocol)
  {
    self.init(rawValue: String(text))
  }
}

/// Brings the scene from its render resolution up to the target's resolution.
public enum Upscaler: String, Sendable, CaseIterable
{
  /// The TAA resolve, or a bilinear stretch when TAA is off.
  case taaResolve
  /// MetalFX temporal upscaling when TAA is on, and spatial upscaling when it is off.
  case metalFX
  /// MetalFX temporal upscaling that also denoises, for soft shadows and bounced light that still look grainy.
  case metalFXDenoised

  /// Whether MetalFX does the upscaling.
  public var isMetalFX: Bool
  {
    self != .taaResolve
  }
}

/// How the viewport draws the scene, in one of four shading modes.
public enum ViewportShading: Int, Sendable, CaseIterable
{
  case wireframe
  case solid
  case materialPreview
  case rendered

  /// The features that a mode keeps out of the ones turned on.
  public var features: RenderFeatures
  {
    switch self
    {
      case .wireframe,
           .solid: [.temporalAA, .dynamicResolution]
      case .materialPreview: [
          .imageBasedLighting,
          .temporalAA,
          .dynamicResolution,
          .hardwareRayTracing,
          .screenSpaceReflections,
        ]
      case .rendered: RenderFeatures(rawValue: ~0)
    }
  }
}

/// The complete description of how Akari should render a frame.
public struct RenderSettings: Sendable
{
  /// The quality tier that the feature set was derived from.
  public var quality: RenderQuality = .medium
  /// The lighting, shading and post features that are turned on.
  public var features: RenderFeatures = RenderSettings.features(for: .medium)
  /// The scene exposure and the display view transform, which is AgX by default.
  public var color: Akari.Color.Pipeline = .init()
  /// How the exposure follows the light in the frame.
  public var autoExposure: AutoExposureSettings = .init()
  /// The scene's light settings.
  public var light: LightSettings = .init()
  /// The scene's volume settings.
  public var volume: VolumeSettings = .init()
  /// The screen space reflection settings.
  public var reflection: ReflectionSettings = .init()
  /// The bloom settings.
  public var bloom: BloomSettings = .init()
  /// How the lens darkens the corners of the frame.
  public var vignette: VignetteSettings = .init()
  /// The depth of field settings.
  public var depthOfField: DepthOfFieldSettings = .init()
  /// The light probe settings.
  public var probes: LightProbeSettings = .init()
  /// The frame rate that the interactive pipeline budgets toward.
  public var targetFrameRate: Int = 60
  /// The number of viewport samples, which is 16 by default.
  public var samples: Int = 16
  /// Keeps drawn point light shadow pages in a file and streams them back in through the GPU's IO queue instead of
  /// redrawing them.
  public var streamsShadowPages: Bool = true
  /// The number of final render samples, which is 64 by default.
  public var renderSamples: Int = 64
  /// How far subdivision surfaces refine in the viewport.
  public var subdivision: Int = 0
  /// How far subdivision surfaces refine in final renders.
  public var renderSubdivision: Int = 0

  /// Returns the Hydra complexity that refines subdivision surfaces to a level from 0 to 8.
  public static func complexity(subdivision level: Int) -> Float
  {
    1 + Float(min(max(level, 0), 8)) / 10
  }

  /// The maximum number of cloud ray-march steps in the interactive viewport.
  public var planetCloudMarchSteps: Int = 32
  /// The maximum number of cloud ray-march steps in final renders.
  public var renderPlanetCloudMarchSteps: Int = 32
  /// The GPU backend, which is Metal, OpenGL or Vulkan.
  public var backend: Akari.GPU.Backend = .preferredForCurrentPlatform
  /// Upscales the resolution with the selected technique.
  public var upscaler: Upscaler = .metalFX
  /// How much fine detail is sharpened after MetalFX upscales the viewport, from 0 to 1. Zero turns it off.
  public var sharpening: Float = 0.5
  /// Whether MetalFX draws a frame between every two real ones while a game or the timeline plays slower than the target
  /// frame rate. It shows more frames, but each real one reaches the screen half a frame later.
  public var generatesFrames = true
  /// The resolution multiplier that the image is rendered at and then downsampled from. A value of 1 turns it off.
  public var supersampling: Float = 1
  /// The viewport's shading mode. A final render is always `.rendered`.
  public var shading: ViewportShading = .rendered
  /// The sky the material preview is lit by.
  public var previewSky = PreviewSky()
  /// Draws the viewport's floor grid and axes.
  public var overlays = false

  /// The supersampling factors per axis, which give 1.78x, 2.25x and 4x the pixels.
  public static let supersamplingSteps: [Float] = [1, 4 / 3, 1.5, 2]

  /// Returns `factor` snapped to the nearest of `supersamplingSteps`.
  public static func supersamplingStep(_ factor: Float) -> Float
  {
    supersamplingSteps.min { abs($0 - factor) < abs($1 - factor) } ?? 1
  }

  public init()
  {}

  public init(quality: RenderQuality = .medium,
              features: RenderFeatures? = nil,
              color: Akari.Color.Pipeline = Akari.Color.Pipeline(),
              light: LightSettings = LightSettings(),
              volume: VolumeSettings = VolumeSettings(),
              reflection: ReflectionSettings = ReflectionSettings(),
              probes: LightProbeSettings = LightProbeSettings(),
              targetFrameRate: Int = 60,
              samples: Int = 16,
              renderSamples: Int = 64,
              backend: Akari.GPU.Backend = .preferredForCurrentPlatform,
              planetCloudMarchSteps: Int = 32,
              renderPlanetCloudMarchSteps: Int = 32)
  {
    self.quality = quality
    self.features = features ?? Self.features(for: quality)
    self.color = color
    self.light = light
    self.volume = volume
    self.reflection = reflection
    self.probes = probes
    self.targetFrameRate = targetFrameRate
    self.samples = samples
    self.renderSamples = renderSamples
    self.planetCloudMarchSteps = planetCloudMarchSteps
    self.renderPlanetCloudMarchSteps = renderPlanetCloudMarchSteps
    self.backend = backend
  }

  /// Returns the default feature set for a quality tier.
  public static func features(for quality: RenderQuality) -> RenderFeatures
  {
    switch quality
    {
      case .low:
        [
          .imageBasedLighting,
          .shadowMaps,
          .temporalAA,
          .dynamicResolution,
        ]
      case .medium:
        .game60fps
      case .high:
        .fullFidelity
      case .cinematic:
        RenderFeatures.fullFidelity.union([.volumetrics, .hardwareRayTracing])
    }
  }
}

extension RenderQuality: CustomStringConvertible
{
  /// The label that pickers and the HUD show.
  public var description: String
  {
    switch self
    {
      case .low: "Low"
      case .medium: "Medium"
      case .high: "High"
      case .cinematic: "Cinematic"
    }
  }
}

extension Upscaler: CustomStringConvertible
{
  /// The label that pickers and the HUD show.
  public var description: String
  {
    switch self
    {
      case .taaResolve: "TAA Resolve"
      case .metalFX: "MetalFX"
      case .metalFXDenoised: "MetalFX Denoised"
    }
  }
}
