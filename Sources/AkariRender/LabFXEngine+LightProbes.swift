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

public extension Akari.LabFXEngine
{
  /// What the light probes bake from besides the scene.
  struct Probes
  {
    var overrides: [Akari.LightProbes.Override] = []
    var overrideRevision: UInt64 = .max

    /// The probe identity without the transform, used as the key for the probe layout bake.
    var structuralRevision: UInt64 = 0

    /// The material, color and emissive atlases the probe capture samples.
    var materials: (material: GLuint, color: GLuint, emissive: GLuint, constants: GLuint) = (0, 0, 0, 0)

    /// How many cube faces the probe capture draws per frame.
    var captureViews: Int = 24

    /// The automatic volume that was last baked, kept while the scene still fits inside it.
    var automaticBox: (min: SIMD3<Float>, max: SIMD3<Float>)?

    /// The probes that glass objects last got.
    var glass: [Akari.LightProbes.Override]?

    /// When the bake the sky maps stood in for landed. It is nil while it is still baking.
    var landedAt: TimeInterval?

    /// The still meshes in the scene, and the record of the static captures they were listed for.
    var standing: (keys: Set<UInt64>, record: Int) = ([], -1)

    /// How many frames were drawn since a game last ran.
    var framesSincePlay = 0
  }

  /// The seconds the sky maps take to hand the shading over to freshly baked probes.
  private static let standInFade: TimeInterval = 0.5

  /// The frames the places of a game are kept after it ends.
  private static let placesOutlivePlay = 60

  /// Whether the sky maps are still fading out after a bake landed. The view keeps drawing until they're gone.
  var isHandingOverToProbes: Bool
  {
    guard let landed = probes.landedAt else { return false }
    return ProcessInfo.processInfo.systemUptime - landed < Self.standInFade
  }

  /// Stands the sky maps in for the probes while they bake, and fades them out once the bake lands.
  private func setProbeStandIn(baking: Bool)
  {
    let now = ProcessInfo.processInfo.systemUptime
    if baking
    {
      probes.landedAt = nil
      setFloat(.probeStandIn, 1)
      return
    }

    // A final render waits the bake out and never shows the hand over.
    let landed = probes.landedAt ?? now
    probes.landedAt = landed
    let fade = isFinalRender ? 0 : max(1 - (now - landed) / Self.standInFade, 0)
    setFloat(.probeStandIn, Float(fade))
  }

  /// Advances the light probe bake and binds the probes for the deferred resolve.
  func updateLightProbes(renderParam: Pixar.HdAkariRenderParam,
                         camera: Akari.Camera,
                         settings: RenderSettings)
  {
    // Both views of a scene share its probes and what they were placed from.
    if let source { probes = source.probes }
    defer { source?.probes = probes }

    let captures = geometry.probeCaptures

    // With nothing still to capture, the sky lights the scene, the same as when there are no probes in view.
    guard !captures.isEmpty
    else
    {
      // A bake from still geometry that has since been deleted would light what is left, so it is dropped once.
      if lightProbes.layoutKey != nil
      {
        lightProbes.forgetScene()
        bindLightProbes()
        setProbeStandIn(baking: false)
      }

      lightProbes.inView = false
      return
    }

    guard
      let sceneBounds,
      let scene = renderParam.GetScene()
    else { return }

    // A transform in progress keeps the last bake and pauses any bake under way. Both catch up once it ends.
    if isEditing
    {
      if lightProbes.isReady { bindLightProbes() }
      setProbeStandIn(baking: !lightProbes.isReady)
      return
    }

    // The engine that loaded the scene bakes its probes, and a second view only does when that one draws without them.
    let now = ProcessInfo.processInfo.systemUptime
    if ownsScene { lightProbes.updatedAt = now }
    else if now - lightProbes.updatedAt < 1
    {
      if lightProbes.isReady { bindLightProbes() }
      setProbeStandIn(baking: !lightProbes.isReady)
      return
    }

    if probes.standing.record != geometry.record.statics
    {
      let keys = geometry.meshes.keys.filter { !geometry.animated.contains($0) }
      probes.standing = (Set(keys), geometry.record.statics)
    }

    let revision = scene.ProbeRevision()
    if revision != probes.overrideRevision
    {
      probes.overrideRevision = revision

      let (overrides, structural) = Self.lightProbeOverrides(scene)
      probes.overrides = overrides
      probes.structuralRevision = structural
    }

    var overrides = probes.overrides
    var structural = probes.structuralRevision
    var automatic: [Akari.LightProbes.Override] = []
    if overrides.isEmpty, let volume = automaticProbeVolume(camera: camera, sceneBounds: sceneBounds)
    {
      automatic.append(volume)
    }

    // Glass that rolls or flies would start the bake over on every frame, so playback keeps the probes it began with.
    let holdsGlass = (isPlaying || storm.game.isRunning) && !isFinalRender
    let glass = holdsGlass ? probes.glass : nil
    let placed = glass ?? automaticGlassProbes(besides: overrides.filter(\.isSphere).count)
    probes.glass = placed
    automatic += placed
    for probe in automatic
    {
      structural = (structural ^ (probe.isSphere ? 1 : 0)) &* 0x100_0000_01B3
      for bits in [probe.min, probe.max].flatMap({ [$0.x, $0.y, $0.z] }).map({ UInt64($0.bitPattern) })
      {
        structural = (structural ^ bits) &* 0x100_0000_01B3
      }
    }
    overrides += automatic

    let lamps = pointLights.probed.map
    {
      // The intensity is rounded to an eighth of a stop, so flicker doesn't relight every probe.
      Akari.LightProbes.Lamp($0, intensity: exp2((log2(max($0.intensity, 1e-6)) * 8).rounded() / 8))
    }
    let baked = heldProbes(.init(overrides: overrides, key: structural), lamps: lamps)
    overrides = baked.placement.overrides
    structural = baked.placement.key

    // With no probes in view, the sky lights the scene and the last bake stays for when they come back.
    lightProbes.inView = !overrides.isEmpty
    guard lightProbes.inView else { return }

    var probeSettings = settings.probes
    let frameBudget = 1 / Double(max(settings.targetFrameRate, 1))
    let gpuTime = labgl.lastFrameGPUTime()
    let hasRoom = gpuTime > 0
      && gpuTime < frameBudget * 0.6
      && renderScaleAtCeiling
    if loadsInBackground, !(playsGame && storm.game.isStreaming)
    {
      let limit = max(isPlaying ? probeSettings.captureViewsPerFrame / 4 : probeSettings.captureViewsPerFrame, 4)
      probeSettings.captureViewsPerFrame = adaptCaptureViews(overBudget: gpuTime > frameBudget * 0.9,
                                                             hasRoom: hasRoom,
                                                             limit: limit)
    }

    // The sun directions the animation needs are only baked ahead while the view is idle.
    lightProbes.bakesAhead = !loadsInBackground || (!isPlaying && hasRoom)
    lightProbes.allowsOnDemandSunBakes = !isPlaying || isFinalRender
    lightProbes.holdsShiveringLamps = (isPlaying || storm.game.isRunning) && !isFinalRender

    var lighting = Akari.LightProbes.Lighting(
      sunDirection: worldSpaceSunDirection(settings.light),
      // Only the default sky relights the probes. A stage sun that moves every frame never does.
      sunHeight: authoredSunDirection == nil
        && dome == nil
        && atmosphere.planet == nil ? environment.probeSunHeight : 0,
      sunAzimuth: authoredSunDirection == nil
        && dome == nil
        && atmosphere.planet == nil ? environment.probeSunAzimuth : 0,
      zUp: stageIsZUp,
      iblEnabled: settings.features.contains(.imageBasedLighting),
      sunColor: sunColor(settings.light, iblEnabled: settings.features.contains(.imageBasedLighting)),
      environment: (source ?? self).environment.bakedRevision,
      lights: baked.lamps
    )
    lighting.skyTint = probeSkyTint(settings.light)

    let ready = lightProbes.update(captures: captures,
                                   sceneBounds: sceneBounds,
                                   overrides: overrides,
                                   overrideRevision: structural,
                                   upAxis: stageIsZUp ? 2 : 1,
                                   materials: probes.materials,
                                   environment: runtime.texture(.envCube, named: .envCube),
                                   lighting: lighting,
                                   settings: probeSettings,
                                   standing: probes.standing.keys,
                                   keepsPlaces: playsGame)

    // Once a game ends the stage comes back over a few frames, and the probes go back to what lit it before.
    probes.framesSincePlay = playsGame ? 0 : probes.framesSincePlay + 1
    if probes.framesSincePlay == Self.placesOutlivePlay { lightProbes.forgetPlaces() }

    if !isPlaying || isFinalRender
    {
      environment.probeSunHeight = environment.bakedSunHeight
      environment.probeSunAzimuth = environment.bakedSunAzimuth
    }

    // Until the first bake finishes, the resolve lights the scene by the sky, shaded by the sky maps.
    guard ready
    else
    {
      setVector(.probeGridMin, SIMD4(lightProbes.layout.gridMin, 0))
      setVector(.probeGridMax, SIMD4(lightProbes.layout.gridMax, 0))
      setProbeStandIn(baking: true)
      return
    }

    bindLightProbes()
    setProbeStandIn(baking: false)
  }

  /// Whether a game is running in this view.
  private var playsGame: Bool
  {
    storm.game.isRunning && !isFinalRender
  }

  /// Returns what the probes bake from. In the viewport that is what the last bake was made from until the scene is
  /// edited, while a final render bakes for its own frame and a game for wherever it is.
  private func heldProbes(_ placement: Akari.LightProbes.Placement,
                          lamps: [Akari.LightProbes.Lamp]) -> (placement: Akari.LightProbes.Placement, lamps: [Akari.LightProbes.Lamp])
  {
    guard !isFinalRender, !storm.game.isRunning
    else
    {
      lightProbes.hold = nil
      return (placement, lamps)
    }

    var hold = lightProbes.hold ?? .init(placement: placement,
                                         lamps: lamps,
                                         time: worldTime)
    hold.update(placement: placement,
                lamps: lamps,
                time: worldTime,
                isPlaying: isPlaying)
    lightProbes.hold = hold
    return (hold.placement, hold.lamps)
  }

  /// The box around the still scene, which is all that the sky maps draw. Moving meshes leave it alone, so they never have
  /// the maps drawn again, and a point outside of it finds nothing between it and the sky.
  private func skyBounds() -> (min: SIMD3<Float>, max: SIMD3<Float>)?
  {
    guard let still = geometry.staticBatch.bounds else { return geometry.instancedBatch.bounds }
    guard let instanced = geometry.instancedBatch.bounds else { return still }

    return (pointwiseMin(still.min, instanced.min), pointwiseMax(still.max, instanced.max))
  }

  /// Draws the scene from across the sky once per change to it, so the resolve can shut the dome out of gaps the screen
  /// never shows.
  func updateSkyMaps(settings: RenderSettings)
  {
    guard settings.features.tracesGI else { return }

    let still = [
      geometry.staticBatch.isEmpty ? nil : geometry.staticShadow,
      geometry.instancedBatch.isEmpty ? nil : geometry.staticInstancedCapture,
    ].compactMap(\.self)

    // With nothing still in the scene, the sky maps are off and the resolve lets the dome through.
    guard !still.isEmpty, let sceneBounds = skyBounds()
    else
    {
      lightProbes.skyMapKey = nil
      setVector(.skyMaps, .zero)
      return
    }

    var key: UInt64 = stageIsZUp ? 1 : 2
    func mix(_ bits: UInt64)
    {
      key = (key ^ bits) &* 0x100_0000_01B3
    }

    // Only the still scene goes into the sky maps, like the probes, since drawing a deforming character into all
    // sixteen views whenever it moved cost hundreds of milliseconds per frame. The maps change when the static captures
    // are rebuilt or when what their materials cover changes, and an animated color is not part of them.
    mix(UInt64(geometry.record.statics))
    mix(geometry.record.staticKey)
    mix(geometry.record.instancedKey)
    mix(materialAtlas.coverageEdits)

    // A glow that lights the scene is left out of the maps, which only shows where a still mesh has that glow.
    for row in materialAtlas.uploadedDirectRows.intersection(geometry.record.materialRows).sorted()
    {
      mix(UInt64(row))
    }

    [sceneBounds.min, sceneBounds.max].flatMap { [$0.x, $0.y, $0.z] }.forEach { mix(UInt64($0.bitPattern)) }

    let up: SIMD3<Float> = stageIsZUp ? SIMD3(0, 0, 1) : SIMD3(0, 1, 0)
    guard lightProbes.updateSkyMaps(still: still,
                                    moving: [],
                                    sceneBounds: sceneBounds,
                                    up: up,
                                    stillKey: key,
                                    key: key,
                                    materials: probes.materials)
    else { return }

    setSampler(.skyMap, lightProbes.skyMap)
    setSampler(.skyViews, lightProbes.skyViewTable)
    setVector(.skyMaps, SIMD4(Float(Akari.LightProbes.skyTile),
                              lightProbes.skyTexelWorld,
                              lightProbes.skyDepthPerWorld,
                              1))
  }

  /// Points the deferred resolve at the baked probes.
  private func bindLightProbes()
  {
    let layout = lightProbes.layout
    setSampler(.probeVolume, lightProbes.volumeSH)
    setSampler(.probeSphere, lightProbes.sphereAtlas)
    setSampler(.probeInfo, lightProbes.sphereInfo)
    setVector(.probeGridMin, SIMD4(layout.gridMin, layout.volumeCount > 0 ? 1 : 0))
    setVector(.probeGridMax, SIMD4(layout.gridMax, Float(layout.spheres.count)))
    setFloat(.probeSpheresShaded, Float(layout.shadedSpheres))
    setVector(.probeGridSize, SIMD4(SIMD3<Float>(layout.dims), layout.normalBias))
  }

  /// Halves the probe faces drawn per frame when a frame runs long, and grows them back while there is room.
  private func adaptCaptureViews(overBudget: Bool,
                                 hasRoom: Bool,
                                 limit: Int) -> Int
  {
    if overBudget
    {
      probes.captureViews = max(probes.captureViews / 2, 4)
    }
    else if hasRoom
    {
      probes.captureViews += max(probes.captureViews / 4, 1)
    }

    probes.captureViews = min(probes.captureViews, limit)
    return probes.captureViews
  }

  /// A sphere probe at the middle of each glass object, for what the view through the glass can't see. The glass itself
  /// is left out of it.
  func automaticGlassProbes(besides authored: Int) -> [Akari.LightProbes.Override]
  {
    let room = Akari.LightProbes.maxSphereProbes - authored
    guard room > 0 else { return [] }

    let spheres = geometry.deformer.glassBounds.map
    { bounds -> SIMD4<Float> in
      // The probe is snapped to a sixteenth of the glass's size, so glass that drifts a little keeps its probe instead
      // of rebaking.
      let extent = bounds.max - bounds.min
      let snap = max(extent.max() / 16, 1e-3)
      let center = ((bounds.min + bounds.max) * 0.5 / snap).rounded(.toNearestOrAwayFromZero) * snap
      let radius = (extent.max() * 0.5 / snap).rounded(.up) * snap
      return SIMD4(center, radius)
    }

    // The largest glass gets the probes when there is more glass than room, picked the same way whatever order hydra
    // synced it in.
    return spheres.sorted(by: Akari.LightProbes.largerSphere).prefix(room).map
    { sphere in
      let center = SIMD3(sphere.x, sphere.y, sphere.z)
      return Akari.LightProbes.Override(min: center - sphere.w,
                                        max: center + sphere.w,
                                        isSphere: true,
                                        lensOnly: true)
    }
  }

  /// A probe volume for scenes without their own, which covers the scene or follows the view on large landscapes.
  func automaticProbeVolume(camera: Akari.Camera,
                            sceneBounds: (min: SIMD3<Float>, max: SIMD3<Float>)) -> Akari.LightProbes.Override?
  {
    guard ProcessInfo.processInfo.environment["AKARI_LANDSCAPE_PROBES"] != "0" else { return nil }

    // Only still geometry places the volume, so animation and edits do not relayout and rebake every probe.
    let still = probeBounds()
    if still == nil, let held = probes.automaticBox
    {
      return Akari.LightProbes.Override(min: held.min,
                                        max: held.max,
                                        isSphere: false)
    }

    let sceneBounds = still ?? sceneBounds
    let extent = sceneBounds.max - sceneBounds.min
    guard (extent * extent).sum().squareRoot() >= camera.world(meters: 1000)
    else
    {
      let pad = Akari.Math.max(extent * 0.02, SIMD3(repeating: camera.world(meters: 0.05)))
      let lo = sceneBounds.min - pad
      let hi = sceneBounds.max + pad

      let box = probeBox(around: (lo, hi), eye: camera.view.inverse().transform(.zero))
      probes.automaticBox = box
      return Akari.LightProbes.Override(min: box.min,
                                        max: box.max,
                                        isSphere: false)
    }

    guard !loadsInBackground else { return nil }

    let up = stageIsZUp ? 2 : 1
    let half = camera.world(meters: 80)
    let snap = half / 2

    let inverseView = camera.view.inverse()
    let eye = inverseView.transform(.zero)
    var ahead = inverseView.transform(SIMD3(0, 0, -1)) - eye
    ahead[up] = 0

    let length = (ahead * ahead).sum().squareRoot()
    var center = length > 1e-4 ? eye + ahead / length * half * 0.8 : eye
    center = (center / snap).rounded(.toNearestOrAwayFromZero) * snap

    var lo = center - half
    var hi = center + half
    lo[up] = ((eye[up] - camera.world(meters: 20)) / snap).rounded(.down) * snap
    hi[up] = ((eye[up] + camera.world(meters: 60)) / snap).rounded(.up) * snap
    lo = pointwiseMax(lo, sceneBounds.min)
    hi = pointwiseMin(hi, sceneBounds.max)
    guard all(hi - lo .> camera.world(meters: 1)) else { return nil }

    var resolution = SIMD3<Int32>(repeating: 13)
    resolution[up] = 6
    return Akari.LightProbes.Override(min: lo,
                                      max: hi,
                                      isSphere: false,
                                      resolution: resolution)
  }

  /// Picks the box the probes fill, given the one that just fits the still scene. A baked box stays while it still holds
  /// the scene and has not become far too big for it.
  ///
  /// A running game shows and hides whole areas, so it goes back to the box it had in a place, and only a place that it
  /// has nothing for gets a box of its own. The game is told to wait for that one before it shows the place.
  private func probeBox(around scene: (min: SIMD3<Float>, max: SIMD3<Float>),
                        eye: SIMD3<Float>) -> (min: SIMD3<Float>, max: SIMD3<Float>)
  {
    let held = probes.automaticBox

    // The areas asked for are still being built, so what stands now is only on its way to what will.
    let isBuilding = geometry.view.reframing != nil || geometry.view.reframesAgain
    if playsGame, isBuilding, let held { return held }

    let kept = lightProbes.places.map(\.box)
    for box in [held].compactMap(\.self) + kept
      where all(box.min .<= scene.min)
      && all(box.max .>= scene.max)
      && all((scene.max - scene.min) .>= (box.max - box.min) * 0.75)
    {
      return box
    }

    guard playsGame else { return scene }

    guard !storm.game.isOpening else { return scene }

    return ([lightProbes.current].compactMap(\.self) + lightProbes.places)
      .first { $0.holds(eye) && $0.matches(probes.standing.keys) }?
      .box ?? scene
  }

  /// Returns the bounds of the static and instanced geometry, which is the part of the scene that holds still.
  private func probeBounds() -> (min: SIMD3<Float>, max: SIMD3<Float>)?
  {
    [
      geometry.staticBatch,
      geometry.instancedBatch,
    ].compactMap(\.bounds).reduce(nil)
    { bounds, next in
      bounds.map { (min: pointwiseMin($0.min, next.min), max: pointwiseMax($0.max, next.max)) } ?? next
    }
  }

  /// Returns the authored probes as world boxes, and a revision over their ids and local bounds that ignores the
  /// transform.
  private static func lightProbeOverrides(_ scene: Pixar.HdAkariScene) -> (overrides: [Akari.LightProbes.Override], structural: UInt64)
  {
    let probes = scene.ProbeSnapshot()
    var structural = UInt64(probes.count)

    let overrides: [Akari.LightProbes.Override] = probes.compactMap
    { probe in
      structural = (structural ^ (probe.isSphere ? 1 : 0)) &* 0x100_0000_01B3
      for bits in [
        UInt64(probe.minX.bitPattern),
        UInt64(probe.minY.bitPattern),
        UInt64(probe.minZ.bitPattern),
        UInt64(probe.maxX.bitPattern),
        UInt64(probe.maxY.bitPattern),
        UInt64(probe.maxZ.bitPattern),
        UInt64(probe.resolutionX),
        UInt64(probe.resolutionY),
        UInt64(probe.resolutionZ),
      ]
      {
        structural = (structural ^ bits) &* 0x100_0000_01B3
      }

      let matrix = Pixar.GfMatrix4f(probe.transform)
      guard let elements = matrix.GetArray() else { return nil }
      let world = Akari.Matrix4(Array(UnsafeBufferPointer(start: elements, count: 16)))

      let lo = SIMD3(probe.minX, probe.minY, probe.minZ)
      let hi = SIMD3(probe.maxX, probe.maxY, probe.maxZ)
      var boxMin = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
      var boxMax = SIMD3<Float>(repeating: -.greatestFiniteMagnitude)
      for corner in 0 ..< 8
      {
        let local = SIMD3(corner & 1 == 0 ? lo.x : hi.x,
                          corner & 2 == 0 ? lo.y : hi.y,
                          corner & 4 == 0 ? lo.z : hi.z)
        let point = world.transform(local)
        boxMin = Akari.Math.min(boxMin, point)
        boxMax = Akari.Math.max(boxMax, point)
      }

      return Akari.LightProbes.Override(min: boxMin,
                                        max: boxMax,
                                        isSphere: probe.isSphere,
                                        resolution: SIMD3(probe.resolutionX, probe.resolutionY, probe.resolutionZ))
    }

    return (overrides, structural)
  }
}
