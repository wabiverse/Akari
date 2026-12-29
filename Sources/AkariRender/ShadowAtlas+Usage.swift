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

extension Akari.ShadowAtlas
{
  /// Clears tile usage and forces an update of every dirty cube face's allocated tiles, with one bit per face over the
  /// first three words.
  func dispatchBeginFrame(dirty: SIMD4<Int32>)
  {
    kernels[.beginFrame].bind(buffers[.tiles])
    kernels[.beginFrame].set(.dirty, dirty)
    kernels[.beginFrame].dispatch((Self.maxTiles + 63) / 64)
  }

  func dispatchTagUsageDirectional(gbufferPosition: GLuint,
                                   eyeToFitEye: Akari.Matrix4,
                                   screenWidth: Int,
                                   screenHeight: Int)
  {
    let kernel = kernels[.tagUsageDirectional]
    kernel.set(.eyeToFitEye, eyeToFitEye)
    kernel.set(.eyeToLightRotation, sun.eyeToLightRotation)
    kernel.set(.directionalRefOffset, SIMD4<Float>(sun.refOffset.x,
                                                   sun.refOffset.y,
                                                   sun.refOffset.z,
                                                   sun.lodBias))
    kernel.set(.params, SIMD4<Int32>(Int32(screenWidth),
                                     Int32(screenHeight),
                                     Int32(directionalHistory.slots.count),
                                     sun.isClipmap ? 1 : 0))
    kernel.set(.lodRange, SIMD4<Int32>(sun.lodMin,
                                       sun.lodMax,
                                       0,
                                       0))

    // The water's plane and the way calm water sends the sun, both in the eye space the levels were fit around.
    var plane = SIMD4<Float>.zero
    var bounce = SIMD4<Float>.zero
    if let mirror
    {
      let view = directionalHistory.view.simd.columns
      let up = mirror.zUp ? view.2 : view.1
      let toSun = view.0 * mirror.sun.x + view.1 * mirror.sun.y + view.2 * mirror.sun.z
      let height = mirror.zUp ? mirror.sun.z : mirror.sun.y
      plane = up
      plane.w = -(up * view.3).sum() - mirror.level
      bounce = up * (2 * height) - toSun
      bounce.w = height > 1e-3 ? 1 : 0
    }

    kernel.set(.glassWater, plane)
    kernel.set(.glassWaterTurn, bounce)

    kernel.sample(gbufferPosition, at: 0)
    kernel.sample(data, at: 1)
    kernel.bind(buffers[.tiles])
    kernel.dispatch((screenWidth + 7) / 8, (screenHeight + 7) / 8)

    kernels[.dilateUsageDirectional].bind(buffers[.tiles])
    kernels[.dilateUsageDirectional].dispatch(Self.maxDirectionalTilemaps)
  }

  /// The faces each light lights, and those of still lights that keep their whole level resident while the pool has
  /// room.
  func residentFaces(lights: [Akari.Lux.PointLight],
                     lightCount: Int) -> (active: SIMD4<Int32>, resident: SIMD4<Int32>)
  {
    var active = SIMD4<Int32>.zero
    var resident = SIMD4<Int32>.zero
    var budget = Self.maxPage / Self.residentPoolShare

    // The main lights claim the pool first, and then the rest in slot order.
    let order = (0 ..< lightCount).sorted { mainSlots.contains($0) && !mainSlots.contains($1) }
    for slot in 0 ..< Self.maxPunctualLights
    {
      let position = slot < lightCount ? lights[slot].position : nil
      if position != stillLights[slot].position { stillLights[slot] = (position, 0) }
      else { stillLights[slot].frames = min(stillLights[slot].frames + 1, Self.residentAfterFrames) }
    }

    for slot in order
    {
      let keeps = stillLights[slot].frames >= Self.residentAfterFrames
        && lodBias(slot: slot) == 0
        && budget >= Self.punctualCubePages
      if keeps { budget -= Self.punctualCubePages }

      for face in 0 ..< Self.facesPerLight
      {
        let tilemap = slot * Self.facesPerLight + face
        let bit = Int32(bitPattern: 1 << UInt32(tilemap % 32))
        active[tilemap / 32] |= bit
        if keeps { resident[tilemap / 32] |= bit }
      }
    }

    return (active, resident)
  }

  func dispatchTagUsagePunctual(gbufferPosition: GLuint,
                                invView: Akari.Matrix4,
                                screenWidth: Int,
                                screenHeight: Int,
                                lights: [Akari.Lux.PointLight],
                                lightCount: Int)
  {
    let kernel = kernels[.tagUsagePunctual]
    kernel.set(.invView, invView)
    setLightPositions(kernel,
                      lights: lights,
                      lightCount: lightCount)
    kernel.set(.params, SIMD4<Float>(Float(screenWidth),
                                     Float(screenHeight),
                                     Float(lightCount),
                                     0))

    kernel.sample(gbufferPosition, at: 0)
    kernel.bind(buffers[.tiles])
    kernel.dispatch((screenWidth + 15) / 16, (screenHeight + 15) / 16)

    let faces = residentFaces(lights: lights, lightCount: lightCount)
    let resident = kernels[.tagResident]
    if resident.isBuilt
    {
      resident.set(.active, faces.active)
      resident.set(.resident, faces.resident)
      resident.bind(buffers[.tiles])
      resident.dispatch(Self.maxPunctualTilemaps * Self.punctualCubePages / Self.facesPerLight / 64)
    }

    kernels[.dilateUsagePunctual].bind(buffers[.tiles])
    kernels[.dilateUsagePunctual].dispatch(lightCount * Self.facesPerLight)
  }

  /// Sets whether the volume froxels should sample a page.
  func dispatchTagUsageVolume(_ volume: VolumeFroxels,
                              invView: Akari.Matrix4,
                              lights: [Akari.Lux.PointLight],
                              lightCount: Int)
  {
    let kernel = kernels[.tagUsageVolume]
    guard
      kernel.isBuilt,
      volume.depthTexture != 0,
      volume.gridWidth > 0,
      volume.gridHeight > 0,
      volume.far > volume.near
    else { return }

    kernel.set(.invView, invView)
    kernel.set(.eyeToFitEye, directionalHistory.view * invView)
    kernel.set(.eyeToLightRotation, sun.eyeToLightRotation)
    kernel.set(.invProj, volume.inverseProjection)
    kernel.set(.directionalRefOffset, SIMD4<Float>(sun.refOffset.x,
                                                   sun.refOffset.y,
                                                   sun.refOffset.z,
                                                   sun.lodBias))
    setLightPositions(kernel,
                      lights: lights,
                      lightCount: lightCount)
    kernel.set(.volume, SIMD4<Float>(volume.near,
                                     volume.far,
                                     Float(volume.gridWidth),
                                     Float(volume.gridHeight)))
    kernel.set(.params, SIMD4<Float>(Float(lightCount),
                                     Float(directionalHistory.slots.count),
                                     sun.isClipmap ? 1 : 0,
                                     0))
    kernel.set(.lodRange, SIMD4<Float>(Float(sun.lodMin),
                                       Float(sun.lodMax),
                                       Float(max(volume.sunLevelBias, 0)),
                                       0))

    kernel.sample(volume.depthTexture, at: 0)
    kernel.sample(data, at: 1)
    kernel.bind(buffers[.tiles])
    kernel.dispatch(volume.gridWidth, volume.gridHeight)
  }

  /// Marks the point light tiles the moved casters' boxes cover, so only those redraw. The dynamic boxes redraw the
  /// dynamic casters over the static pages, and the static boxes redraw the static pages under them too.
  func dispatchTagUpdatePunctual(_ name: Kernel,
                                 boxes: FrameBuffer,
                                 boxCount: Int,
                                 lights: [Akari.Lux.PointLight],
                                 lightCount: Int,
                                 into targets: [Buffer] = [.tiles])
  {
    let kernel = kernels[name]
    guard kernel.isBuilt, boxCount > 0, lightCount > 0 else { return }

    kernel.set(.boxCount, Int32(boxCount))
    kernel.set(.lightCount, Int32(lightCount))
    for slot in 0 ..< Self.maxPunctualLights
    {
      let position = slot < lightCount ? SIMD4(lights[slot].position, 0) : SIMD4<Float>(repeating: 0)
      kernel.set(.lightPos, index: slot, position)
    }

    kernel.bind([frame[boxes]] + targets.map { buffers[$0] })
    kernel.dispatch((boxCount * lightCount * 6 + 63) / 64)
  }

  /// Masks lods covered by finer ones, then frees, defrags and allocates pages.
  func dispatchPageAllocation()
  {
    kernels[.maskLod].bind(buffers[.tiles])
    kernels[.maskLod].set(.maxViewPerTilemap, Int32(Self.lodCount))
    kernels[.maskLod].dispatch(Self.maxPunctualTilemaps)

    for (kernel, groups) in [
      (kernels[.free], Self.maxTilemaps),
      (kernels[.defrag], 1),
      (kernels[.allocate], Self.maxTilemaps),
    ]
    {
      kernel.bind(buffers[.tiles],
                  buffers[.pagesFree],
                  buffers[.pagesInfo],
                  buffers[.pagesCached])
      kernel.dispatch(groups)
    }
  }

  private func setLightPositions(_ kernel: Akari.ComputeKernel,
                                 lights: [Akari.Lux.PointLight],
                                 lightCount: Int)
  {
    for slot in 0 ..< Self.maxPunctualLights
    {
      let posRadius = slot < lightCount
        ? SIMD4(lights[slot].position.x,
                lights[slot].position.y,
                lights[slot].position.z,
                lights[slot].reach)
        : SIMD4<Float>(repeating: 0)
      kernel.set(.lightPosRadius, index: slot, posRadius)
    }

    // Labgl lays uniforms out in the order they are first set, with every position before any bias, as in `U`.
    for slot in 0 ..< Self.maxPunctualLights
    {
      kernel.set(.lightLodBias, index: slot, SIMD4<Float>(lodBias(slot: slot),
                                                          0,
                                                          0,
                                                          0))
    }
  }
}
