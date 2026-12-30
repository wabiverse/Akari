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

public extension Akari.LabFXEngine
{
  /// Sets the tonemap state: the exposure, gamma, view transform and dithering frame seed.
  func setTonemap(exposure: Float,
                  gamma: Float,
                  viewTransform: Akari.Color.ViewTransform,
                  look: Akari.Color.Look,
                  frameIndex: UInt64)
  {
    setFloat(.exposure, exposure)
    setFloat(.gamma, gamma)
    setInt(.frameIndex, Int32(frameIndex & 0xFFFF))
    bindAgXLook(viewTransform == .agx ? look : nil)

    if viewTransform.uniform != lastTonemap
    {
      lastTonemap = viewTransform.uniform
      runtime.setPassTonemap(.tonemap, tonemap: viewTransform.uniform)

      // Aces runs the reference rrt and odt in its own pass, since the labgl one is only a fit of it.
      let aces = viewTransform == .aces
      runtime.setPassActive(.tonemap, active: !aces)
      runtime.setPassActive(.tonemapAces, active: aces)
    }
  }

  /// Runs the deferred graph, outlines the selection, presents, and wraps the color, prim id and depth into the aovs
  /// hydra uses.
  func present(target: Akari.GPU.HydraTarget,
               projection: Akari.Matrix4,
               hgi: Pixar.HgiMetal)
  {
    guard let windowHandle else { return }

    ensureShadowBindings()

    if ssgi.thisFrame != ssgi.passesActive
    {
      setPasses(Self.ssgiPassNames, active: ssgi.thisFrame)
      ssgi.passesActive = ssgi.thisFrame
    }

    if ssr.thisFrame != ssr.passesActive
    {
      setPasses(Self.ssrPassNames, active: ssr.thisFrame)
      ssr.passesActive = ssr.thisFrame
    }

    // The shade pass only reads the point shadows of shadowed lights, so without any they would be drawn for nothing.
    let pointShadows = !pointLights.shadowed.isEmpty
    if pointShadows != pointLights.passesActive
    {
      setPasses(Self.pointShadowPassNames, active: pointShadows)
      pointLights.passesActive = pointShadows
    }

    runtime.setPassActive(.ssgiPrep, active: ssgi.thisFrame || ssr.thisFrame)

    syncVolumetrics()
    syncMotionBlur()
    syncPost()
    setVector(.aovProjection, SIMD4(projection[2, 2],
                                    projection[3, 2],
                                    0,
                                    0))

    prepareUpscale()
    syncPtex()

    if environment.iblNeedsBake || environment.skyNeedsUpdate { setIBLPasses(active: true) }
    runtime.render()
    gbufferView = frameView
    meterLight()
    if shadows.sunPassesActive { shadows.sunBuffersFresh = false }
    finishAtmosphereFrame()

    // The ibl only needs to bake once.
    if environment.iblNeedsBake || environment.skyNeedsUpdate
    {
      setIBLPasses(active: false)
      environment.skyNeedsUpdate = false
      if environment.iblNeedsBake, isPlaying, !isFinalRender
      {
        switch environment.playbackBakePhase
        {
          case .prefilter:
            environment.playbackBakePhase = .irradiance
          case .irradiance:
            environment.playbackBakePhase = .idle
            environment.iblNeedsBake = false
            environment.bakedRevision = environment.revision
            environment.bakedSunHeight = lastSunHeight
            environment.bakedSunAzimuth = lastSunAzimuth
          case .idle:
            break
        }
      }
      else if environment.iblNeedsBake
      {
        environment.dfgNeedsBake = false
        environment.iblNeedsBake = false
        environment.playbackBakePhase = .idle
        environment.bakedRevision = environment.revision
        environment.bakedSunHeight = lastSunHeight
        environment.bakedSunAzimuth = lastSunAzimuth
      }
      if environment.dfgNeedsBake { environment.dfgNeedsBake = false }
    }

    labgl.present(windowHandle)

    // Hand the graph's final color, id and depth textures to the aovs through hgi.
    presentedTextures = PresentedTextures(color: outlinedTexture,
                                          primId: runtime.texture(.aov, named: .aovPrimId),
                                          instanceId: runtime.texture(.aov, named: .aovInstanceId),
                                          depth: runtime.texture(.aov, named: .aovDepth))
    handOutputs(to: target, generated: generateFrame(hgi: hgi))
  }

  /// The textures a drawn frame handed to the aovs, which hold its image until the next frame draws.
  struct PresentedTextures
  {
    var color: GLuint
    var primId: GLuint
    var instanceId: GLuint
    var depth: GLuint
  }

  /// Hands the last drawn frame to the aovs again without drawing. Returns false when no frame has been drawn yet.
  func representLastFrame(target: Akari.GPU.HydraTarget) -> Bool
  {
    guard windowHandle != nil, presentedTextures != nil else { return false }

    handOutputs(to: target)
    return true
  }

  /// Wraps the presented color, id and depth textures into the aovs hydra reads. The color is the native `generated`
  /// texture when there is one, since that goes on screen before the frame it was generated from.
  private func handOutputs(to target: Akari.GPU.HydraTarget,
                           generated: UInt64? = nil)
  {
    guard let textures = presentedTextures else { return }

    let outputs = [
      (target.color, generated ?? native(textures.color)),
      (target.primId, native(textures.primId)),
      (target.instanceId, native(textures.instanceId)),
      (target.depth, native(textures.depth)),
    ]

    for case let (renderBuffer?, native) in outputs
    {
      guard native != 0 else { continue }

      // The texture is wrapped with swift-usd, and copied with apple/SwiftUsd or vanilla openusd.
      Pixar.AkariRenderBufferSetExternalTexture(renderBuffer, native)
    }
  }

  private func native(_ texture: GLuint) -> UInt64
  {
    texture == 0 ? 0 : UInt64(lglGetTextureNativeHandle(texture))
  }
}
