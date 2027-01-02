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

public extension Akari
{
  /// Virtual shadow maps for the sun and point lights.
  struct ShadowPass: Akari.GPU.RenderPassNode
  {
    public let id: RenderPassID = .shadow
    public init() {}
    public func isEnabled(for s: RenderSettings) -> Bool
    {
      s.features.contains(.shadowMaps)
    }

    public func execute(_: inout Akari.GPU.FrameState,
                        _ ctx: Akari.GPU.FrameContext)
    {
      ctx.labfx.markShadowPageUsage(camera: ctx.camera,
                                    settings: ctx.settings,
                                    isFinalRender: ctx.isFinalRender)
      ctx.labfx.renderShadows(renderParam: ctx.renderParam,
                              camera: ctx.camera,
                              settings: ctx.settings,
                              frameIndex: ctx.frameIndex)

      // TODO: Punctual and area lights take their own tiles of the same atlas once they arrive as sprims.
    }
  }

  /// Volume and sphere light probes for indirect diffuse and reflections.
  struct LightProbePass: Akari.GPU.RenderPassNode
  {
    public let id: RenderPassID = .lightProbes
    public init() {}
    public func isEnabled(for s: RenderSettings) -> Bool
    {
      s.features.contains(.lightProbes)
    }

    public func execute(_: inout Akari.GPU.FrameState,
                        _ ctx: Akari.GPU.FrameContext)
    {
      ctx.labfx.updateLightProbes(renderParam: ctx.renderParam,
                                  camera: ctx.camera,
                                  settings: ctx.settings)
      ctx.labfx.updateSkyMaps(settings: ctx.settings)
    }
  }

  /// Opaque geometry, drawn into a compact gbuffer or forward shaded.
  struct GeometryPass: Akari.GPU.RenderPassNode
  {
    public let id: RenderPassID = .geometry
    public init() {}
    public func execute(_: inout Akari.GPU.FrameState,
                        _ ctx: Akari.GPU.FrameContext)
    {
      // Opens the frame, rerecords changed meshes into the captures, and sets the frame's view matrix.
      ctx.labfx.beginFrame(width: ctx.target.width,
                           height: ctx.target.height,
                           hgi: ctx.gpu.hgi)
      ctx.labfx.recordGeometry(renderParam: ctx.renderParam,
                               view: ctx.camera.view,
                               projection: ctx.camera.projection,
                               unjitteredProjection: ctx.unjitteredCamera.projection,
                               selection: ctx.selection,
                               planetCloudMarchSteps: ctx.isFinalRender
                                 ? ctx.settings.renderPlanetCloudMarchSteps
                                 : ctx.settings.planetCloudMarchSteps,
                               showsSky: ctx.settings.light.showsSky,
                               previewSky: ctx.settings.shading == .materialPreview ? ctx.settings.previewSky : nil)
      ctx.labfx.cullStaticGeometry(projection: ctx.unjitteredCamera.projection,
                                   view: ctx.camera.view,
                                   drawnProjection: ctx.settings.shading == .wireframe ? nil : ctx.camera.projection)

      ctx.labfx.setMotion(camera: ctx.unjitteredCamera)
      ctx.labfx.renderGbufferEarly(wireframe: ctx.settings.shading == .wireframe)
    }
  }

  /// Direct and image based lighting.
  struct LightingPass: Akari.GPU.RenderPassNode
  {
    public let id: RenderPassID = .lighting
    public init() {}
    public func execute(_ state: inout Akari.GPU.FrameState,
                        _ ctx: Akari.GPU.FrameContext)
    {
      state.declare(.sceneColorHDR,
                    Akari.GPU.RenderTargetDesc(width: ctx.target.width,
                                               height: ctx.target.height,
                                               format: .rgba16f))

      // The deferred resolve shades the gbuffer with split sum ibl into the scene's hdr color.
      ctx.labfx.setLighting(
        iblEnabled: ctx.settings.features.contains(.imageBasedLighting),
        projection: ctx.camera.projection,
        view: ctx.camera.view,
        light: ctx.settings.light,
        shadowsEnabled: ctx.settings.features.contains(.shadowMaps),
        shading: ctx.settings.shading,
        grid: ctx.settings.overlays && !ctx.isFinalRender,
        gridProjection: ctx.unjitteredCamera.projection
      )
    }
  }

  /// Screen space global illumination, which adds an indirect diffuse bounce.
  struct ScreenSpaceGIPass: Akari.GPU.RenderPassNode
  {
    public let id: RenderPassID = .screenSpaceGI
    public init() {}
    public func isEnabled(for s: RenderSettings) -> Bool
    {
      s.features.tracesGI
    }

    public func execute(_ state: inout Akari.GPU.FrameState,
                        _ ctx: Akari.GPU.FrameContext)
    {
      state.declare(.screenSpaceGI,
                    Akari.GPU.RenderTargetDesc(width: ctx.target.width,
                                               height: ctx.target.height,
                                               format: .rgba16f,
                                               scale: 0.5))
      ctx.labfx.setScreenSpaceGI(maxRoughness: ctx.settings.reflection.maxRoughness)
    }
  }

  /// Screen space reflections, with hardware rt as the off screen fallback.
  struct ReflectionsPass: Akari.GPU.RenderPassNode
  {
    public let id: RenderPassID = .reflections
    public init() {}
    public func isEnabled(for s: RenderSettings) -> Bool
    {
      s.features.tracesReflections
    }

    public func execute(_ state: inout Akari.GPU.FrameState,
                        _ ctx: Akari.GPU.FrameContext)
    {
      state.declare(.reflections,
                    Akari.GPU.RenderTargetDesc(width: ctx.target.width,
                                               height: ctx.target.height,
                                               format: .rgba16f,
                                               scale: 0.5))
      ctx.labfx.setScreenSpaceReflections(maxRoughness: ctx.settings.reflection.maxRoughness)
    }
  }

  /// Sorted forward transparency over the resolved opaque hdr color.
  struct TransparencyPass: Akari.GPU.RenderPassNode
  {
    public let id: RenderPassID = .transparency
    public init() {}
    public func execute(_: inout Akari.GPU.FrameState,
                        _: Akari.GPU.FrameContext) {}

    // TODO: Forward shade transparent prims back to front.
  }

  /// Froxel volumetrics for fog and light shafts.
  struct VolumetricsPass: Akari.GPU.RenderPassNode
  {
    public let id: RenderPassID = .volumetrics
    public init() {}
    public func isEnabled(for s: RenderSettings) -> Bool
    {
      s.features.contains(.volumetrics)
    }

    public func execute(_ state: inout Akari.GPU.FrameState,
                        _ ctx: Akari.GPU.FrameContext)
    {
      let froxelAtlas = Akari.GPU.RenderTargetDesc(width: ctx.target.width,
                                                   height: ctx.target.height,
                                                   format: .rgba16f,
                                                   scale: 0.5)
      state.declare(.volumeScatter, froxelAtlas)
      state.declare(.volumeIntegrated, froxelAtlas)
      ctx.labfx.setVolumetrics(camera: ctx.camera, volume: ctx.settings.volume)
    }
  }

  /// Temporal anti aliasing and reprojection, which also steadies the screen space effects.
  struct TemporalResolvePass: Akari.GPU.RenderPassNode
  {
    public let id: RenderPassID = .temporalResolve
    public init() {}
    public func isEnabled(for s: RenderSettings) -> Bool
    {
      s.features.contains(.temporalAA)
    }

    public func execute(_ state: inout Akari.GPU.FrameState,
                        _ ctx: Akari.GPU.FrameContext)
    {
      state.declare(.history,
                    Akari.GPU.RenderTargetDesc(width: ctx.target.width,
                                               height: ctx.target.height,
                                               format: .rgba16f))
      ctx.labfx.setTemporal(camera: ctx.unjitteredCamera,
                            samples: ctx.settings.samples,
                            moving: ctx.cameraMoved)
      if ctx.settings.features.contains(.motionBlur) { ctx.labfx.setMotionBlur() }
    }
  }

  /// Physically based bloom.
  struct BloomPass: Akari.GPU.RenderPassNode
  {
    public let id: RenderPassID = .bloom
    public init() {}
    public func isEnabled(for s: RenderSettings) -> Bool
    {
      s.features.contains(.bloom)
    }

    public func execute(_ state: inout Akari.GPU.FrameState,
                        _ ctx: Akari.GPU.FrameContext)
    {
      state.declare(.bloomChain,
                    Akari.GPU.RenderTargetDesc(width: ctx.target.width / 2,
                                               height: ctx.target.height / 2,
                                               format: .rgba16f))
      ctx.labfx.setBloom(ctx.settings.bloom)
    }
  }

  /// Applies the view transform, which is agx by default.
  struct TonemapPass: Akari.GPU.RenderPassNode
  {
    public let id: RenderPassID = .tonemap
    public init() {}
    public func execute(_: inout Akari.GPU.FrameState,
                        _ ctx: Akari.GPU.FrameContext)
    {
      ctx.labfx.setVignette(ctx.settings.vignette)

      // The exposure in the settings is laid over the one that follows the light.
      let metered = ctx.labfx.autoExposure(ctx.settings.autoExposure, view: ctx.unjitteredCamera.view)

      // The tonemap stage: exposure, view transform, gamma and dither seed.
      ctx.labfx.setTonemap(exposure: ctx.settings.color.exposure + metered,
                           gamma: ctx.settings.color.gamma,
                           viewTransform: ctx.settings.color.viewTransform,
                           look: ctx.settings.color.look,
                           frameIndex: ctx.frameIndex)
    }
  }

  /// Depth of field over the resolved hdr color.
  struct DepthOfFieldPass: Akari.GPU.RenderPassNode
  {
    public let id: RenderPassID = .depthOfField
    public init() {}
    public func isEnabled(for s: RenderSettings) -> Bool
    {
      s.features.contains(.depthOfField)
    }

    public func execute(_: inout Akari.GPU.FrameState,
                        _ ctx: Akari.GPU.FrameContext)
    {
      ctx.labfx.setDepthOfField(width: ctx.target.width,
                                exact: ctx.isFinalRender,
                                settings: ctx.settings.depthOfField)
    }
  }

  /// Hands the final image to the bound color aov for hydra to present.
  struct PresentPass: Akari.GPU.RenderPassNode
  {
    public let id: RenderPassID = .present
    public init() {}
    public func execute(_: inout Akari.GPU.FrameState,
                        _ ctx: Akari.GPU.FrameContext)
    {
      // Runs the deferred graph, outlines the selection, presents, and wraps the color, id and depth into the aovs.
      ctx.labfx.present(target: ctx.target,
                        projection: ctx.unjitteredCamera.projection,
                        hgi: ctx.gpu.hgi)
    }
  }

  /// A depth only prepass that seeds the hi z and feeds the screen space effects.
  struct DepthPrepass: Akari.GPU.RenderPassNode
  {
    public let id: RenderPassID = .depthPrepass
    public init() {}
    public func execute(_ state: inout Akari.GPU.FrameState,
                        _ ctx: Akari.GPU.FrameContext)
    {
      state.declare(.depth, Akari.GPU.RenderTargetDesc(width: ctx.target.width,
                                                       height: ctx.target.height,
                                                       format: .depth32f))
    }
  }
}
