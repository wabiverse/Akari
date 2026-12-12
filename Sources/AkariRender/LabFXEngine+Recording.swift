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
import simd

extension Akari.LabFXEngine
{
  /// rerecords changed meshes into the captures and selected ones into the outline capture, and sets the frame's view matrix
  public func recordGeometry(renderParam: Pixar.HdAkariRenderParam,
                             view: Akari.Matrix4,
                             projection: Akari.Matrix4,
                             unjitteredProjection: Akari.Matrix4,
                             selection: Akari.Selection?,
                             planetCloudMarchSteps: Int,
                             showsSky: Bool = true)
  {
    guard let scene = renderParam.GetScene() else { return }

    // adopt a new scene first so a replacement whose captures failed is tried again next frame
    if scene.Id() != lastSceneId { adoptScene(scene.Id()) }
    guard geometry.staticCapture != nil else { return }

    updateOutline(selection,
                  view: view,
                  projection: unjitteredProjection,
                  sceneProjection: projection)
    loadCamera(view: view, projection: projection)
    frameView = view
    bindMaterialAtlas(renderParam)

    let eye = view.inverse().transform(.zero)
    syncEnvironment(scene,
                    view: view,
                    eye: eye,
                    cloudMarchSteps: planetCloudMarchSteps,
                    showsSky: showsSky)
    syncPointLights(scene, eye: eye)

    geometry.record.restyled = syncStyles(scene) || geometry.record.restyled
    geometry.deformer.eye = eye
    geometry.deformer.zUp = stageIsZUp
    updateReframe(view: view,
                  projection: unjitteredProjection,
                  eye: eye)

    // a viewport's first record waits for its size to settle so geometry is not chosen for a tiny view
    if loadsInBackground, geometry.record.count == 0, Date().timeIntervalSince(geometry.view.resized) < 0.15 { return }

    let (changed, removed) = drainMeshChanges(scene)
    lastGeometryRevision = scene.Revision()

    // lights, the dome, the sky, volumes and styles count their own changes, meshes are drained instead
    let revisions = [
      scene.LightRevision(),
      scene.DomeRevision(),
      scene.AtmosphereRevision(),
      scene.VolumeRevision(),
      scene.StyleRevision(),
    ]
    if !changed.isEmpty
      || !removed.isEmpty
      || geometry.record.restyled
      || revisions != lastSceneRevisions
    {
      sceneEdits &+= 1
    }
    lastSceneRevisions = revisions
    if !changed.isEmpty
      || !removed.isEmpty
      || geometry.record.count == 0
      || geometry.record.restyled
      || geometry.view.reframe
      || geometry.view.reframing != nil
      || geometry.record.finalRender != isFinalRender
    {
      recordCaptures(changed: changed,
                     removed: removed,
                     camera: RecordCamera(view: view,
                                          projection: unjitteredProjection,
                                          height: sizes.target.height,
                                          frustum: !loadsInBackground))
    }
    else
    {
      geometry.deformer.settle()
    }

    // the shadow maps cache static pages so new mesh flags have to be uploaded before they are drawn
    if geometry.flags.emitters != styles.emitters
      || geometry.flags.singleSided != styles.singleSided
      ||
      geometry.flags.transparent != styles.transparent
      ||
      geometry.flags.opacity != styles.opacity
      ||
      geometry.flags.solidShadow != styles.solidShadow
    {
      geometry.record.restyled = syncStyles(scene) || geometry.record.restyled
    }

    recordOutline(changed: changed, removed: removed)
  }

  private func loadCamera(view: Akari.Matrix4,
                          projection: Akari.Matrix4)
  {
    gl.matrixMode(GL_PROJECTION)
    gl.loadMatrix(Akari.Matrix4.reversedDepth(projection).m)
    gl.matrixMode(GL_MODELVIEW)
    gl.loadMatrix(view.m)

    runtime.setViewMatrix(view.m)
  }

  /// binds the shared roughness, metallic, opacity, color, normal and emissive atlases
  private func bindMaterialAtlas(_ renderParam: Pixar.HdAkariRenderParam)
  {
    guard let atlas = renderParam.GetTextureAtlas() else { return }

    let textureUploads = materialAtlas.uploads
    let (materialTex, colorTex, normalTex, emissiveTex) = materialAtlas.uploadIfNeeded(atlas)
    if materialAtlas.uploads != textureUploads { sceneEdits &+= 1 }
    setSampler(.materialAtlas, materialTex)
    setSampler(.colorAtlas, colorTex)
    setSampler(.normalAtlas, normalTex)
    setSampler(.emissiveAtlas, emissiveTex)

    let uploads = materialAtlas.uploads
    let constantsTex = materialAtlas.uploadConstants(atlas)
    setSampler(.materialConstants, constantsTex)
    if materialAtlas.uploads != uploads { sceneEdits &+= 1 }
    setSampler(.filmTable, materialAtlas.uploadFilms(atlas))

    probes.materials = (materialTex, colorTex, emissiveTex, constantsTex)
  }

  /// syncs the stage's dome, sun, atmosphere and volumes
  private func syncEnvironment(_ scene: Pixar.HdAkariScene,
                               view: Akari.Matrix4,
                               eye: SIMD3<Float>,
                               cloudMarchSteps: Int,
                               showsSky: Bool)
  {
    syncDome(scene, showsSky: showsSky)
    syncDistant(scene)

    setMatrix(.eyeToWorld, view.inverse())
    syncAtmosphere(scene,
                   eye: eye,
                   cloudMarchSteps: cloudMarchSteps)
    syncVolumes(scene)
  }

  /// ranks the lights by how much they light the view, the top ones get the shadow slots and the rest stay unshadowed
  private func syncPointLights(_ scene: Pixar.HdAkariScene,
                               eye: SIMD3<Float>)
  {
    let snapshot = scene.LightSnapshot().filter { Pixar.HdAkariPathKey($0.id) != environment.rectSunKey }
    let domeSun = dome.flatMap { dome in dome.sun.map { ($0.irradiance * dome.color).max() } }
    let sunFloor = (environment.distantSun?.irradiance.max() ?? domeSun ?? 0) * 0.05
    var keys = snapshot.map { Pixar.HdAkariPathKey($0.id) }
    var lights = snapshot.map { pointLight($0, sunFloor: sunFloor) }

    // glowing meshes shadow like any area light, the glow itself stays out of the shadow maps
    let meshLights = meshLightList(around: lights)
    materialAtlas.directRows = Set(meshLights.compactMap { pointLights.meshLights[$0.key]?.row })
    keys += meshLights.map(\.key)
    lights += meshLights.map(\.light)
    trackMovedLights(keys: keys, lights: &lights)

    // rank lights by their irradiance at the camera or at the animated geometry, whichever is higher
    let subject = geometry.dynamicBatch.bounds.map { ($0.min + $0.max) * 0.5 }
    func irradiance(_ light: Akari.Lux.PointLight,
                    at point: SIMD3<Float>) -> Float
    {
      let offset = light.position - point
      let radiusSquared = light.radius * light.radius
      return light.intensity * light.color.max() * radiusSquared / max((offset * offset).sum(), radiusSquared)
    }

    func weight(_ light: Akari.Lux.PointLight) -> Float
    {
      max(irradiance(light, at: eye), subject.map { irradiance(light, at: $0) } ?? 0)
    }

    let heroes = heroLights(snapshot,
                            keys: keys,
                            lights: lights)
    let sorted = lights.indices.sorted
    {
      heroes.contains(keys[$0]) != heroes.contains(keys[$1]) ? heroes.contains(keys[$0]) : weight(lights[$0]) > weight(lights[$1])
    }

    // practical lights sit inside their own fixtures, so only lights reaching past a meter cast shadows and they take the first slots
    let minShadowReach = 1 / stageMetersPerUnit
    let wanted = Set(sorted.filter { lights[$0].castsShadow && lights[$0].reach >= minShadowReach }
      .prefix(Akari.ShadowAtlas.maxPunctualLights).map { keys[$0] })
    let slots = assignShadowSlots(wanted, by: sorted.map { keys[$0] })
    let index = Dictionary(keys.indices.map { (keys[$0], $0) }, uniquingKeysWith: { first, _ in first })

    var weights: [LightKey: Float] = [:]
    for key in slots
    {
      guard let lightIndex = index[key] else { continue }
      weights[key] = pointLights.importance[key] ?? weight(lights[lightIndex]) * Float(Self.importanceSamples)
    }

    assignMainShadows(slots,
                      weights: weights,
                      heroes: heroes)
    pointLights.shadowed = slots.compactMap { index[$0].map { lights[$0] } }
    pointLights.lit = Array((pointLights.shadowed + sorted.filter { !wanted.contains(keys[$0]) }.map { lights[$0] })
      .prefix(Self.maxPointLights))
  }

  private func pointLight(_ light: Pixar.HdAkariLightData,
                          sunFloor: Float) -> Akari.Lux.PointLight
  {
    let matrix = Pixar.GfMatrix4f(light.transform)
    let (position, xAxis, yAxis): (SIMD3<Float>, SIMD3<Float>, SIMD3<Float>) = if let elements = matrix.GetArray()
    {
      (SIMD3(elements[12], elements[13], elements[14]), SIMD3(elements[0], elements[1], elements[2]),
       SIMD3(elements[4], elements[5], elements[6]))
    }
    else
    {
      (.zero, .zero, .zero)
    }

    var point = Akari.Lux.PointLight(position: position,
                                     color: SIMD3(light.colorR, light.colorG, light.colorB),
                                     intensity: light.intensity * exp2(light.exposure),
                                     radius: light.radius,
                                     diffuse: light.diffuse,
                                     specular: light.specular,
                                     halfAxis: xAxis * light.length * 0.5,
                                     tubeRadius: light.tubeRadius)

    point.halfWidth = xAxis * light.width * 0.5
    point.halfHeight = yAxis * light.height * 0.5
    point.cameraVisible = light.cameraVisible
    point.refractionVisible = light.refractionVisible
    point.probes = light.probes && light.tubeRadius <= 0

    // usdlux lights emit down their local -z, the cone and focus shape around that axis
    if let elements = matrix.GetArray()
    {
      let zAxis = SIMD3(elements[8], elements[9], elements[10])
      let length = (zAxis * zAxis).sum().squareRoot()
      if length > 1e-8
      {
        point.axis = -zAxis / length
      }
    }

    let cutoff = light.coneAngle * .pi / 180
    point.coneCutoff = cutoff
    point.coneSmoothStart = cutoff * (1 - light.coneSoftness)
    point.focus = light.focus
    point.focusTint = SIMD3(light.focusTintR, light.focusTintG, light.focusTintB)
    point.castsShadow = light.shadowEnable
    point.shadowColor = SIMD3(light.shadowColorR, light.shadowColorG, light.shadowColorB)

    // under a sun a lamp's shadow fades out where it gives a twentieth of the sun's light
    point.shadowFloor = max(1e-3, sunFloor)
    return point
  }

  /// remembers which lights have moved and how far since the last sync
  private func trackMovedLights(keys: [LightKey],
                                lights: inout [Akari.Lux.PointLight])
  {
    for (index, key) in keys.enumerated()
    {
      if let last = pointLights.positions[key], ((last - lights[index].position) * (last - lights[index].position)).sum() > 1e-8
      {
        pointLights.following.insert(key)
        lights[index].moved = ((lights[index].position - last) * (lights[index].position - last)).sum().squareRoot()
      }

      pointLights.positions[key] = lights[index].position
    }
  }

  /// lights marked hero plus moving lights that reach an animated mesh, since those follow a character
  private func heroLights(_ snapshot: [Pixar.HdAkariLightData],
                          keys: [LightKey],
                          lights: [Akari.Lux.PointLight]) -> Set<LightKey>
  {
    let animated = geometry.dynamicBatch.bounds
    return Set(snapshot.filter(\.hero).map { Pixar.HdAkariPathKey($0.id) }).union(zip(keys, lights).compactMap
    { key, light in
      guard pointLights.following.contains(key), let animated else { return nil }

      let gap = light.position - pointwiseMin(pointwiseMax(light.position, animated.min), animated.max)
      return (gap * gap).sum() < light.reach * light.reach ? key : nil
    })
  }

  /// a light keeps its slot while it stays shadowed so reranking never hands its maps to another light
  private func assignShadowSlots(_ wanted: Set<LightKey>,
                                 by rank: [LightKey]) -> [LightKey]
  {
    let kept = pointLights.slots.filter { wanted.contains($0) }
    var arriving = rank.filter { wanted.contains($0) && !kept.contains($0) }[...]

    // a light that joins takes the slot of one that left, so a camera trading one light for another moves no other light
    // and the shadow pages and caustic tiles of every light that stays keep their slot.
    var slots: [LightKey?] = pointLights.slots.map { wanted.contains($0) ? $0 : nil }
    for slot in slots.indices where slots[slot] == nil
    {
      guard let next = arriving.popFirst() else { break }
      slots[slot] = next
    }
    slots += arriving.map { Optional($0) }

    // only when fewer lights are wanted do the last ones move down to close the gaps.
    var gap = 0
    while gap < slots.count
    {
      if slots[gap] != nil
      {
        gap += 1
      }
      else
      {
        slots[gap] = slots[slots.count - 1]
        slots.removeLast()
      }
    }

    let assigned = slots.compactMap { $0 }
    pointLights.slots = assigned
    return assigned
  }

  /// hero lights win outright and the rest go by score, a main light keeps a settling bonus so assignments never flicker
  private func assignMainShadows(_ slots: [LightKey],
                                 weights: [LightKey: Float],
                                 heroes: Set<LightKey>)
  {
    pointLights.syncs &+= 1
    for key in Array(pointLights.mainSince.keys) where !pointLights.mains.contains(key) || weights[key] == nil
    {
      pointLights.mainSince[key] = nil
    }

    func held(_ key: LightKey) -> Float
    {
      guard let since = pointLights.mainSince[key] else { return 1 }
      return 2 + 2 * exp(-Float(pointLights.syncs &- since) / 120)
    }

    let ranked = slots.sorted
    {
      heroes.contains($0) != heroes.contains($1)
        ? heroes.contains($0)
        : weights[$0, default: 0] * held($0) > weights[$1, default: 0] * held($1)
    }

    // playback holds the mains it started with, a camera reranking them mid shot would jump their shadows between resolutions
    let kept = pointLights.mains.filter { slots.contains($0) }
    let holds = isPlaying
      && !isFinalRender
      && kept.count == min(slots.count, Self.mainShadowLights)
    let mains = holds ? kept : Set(ranked.prefix(Self.mainShadowLights))
    for key in mains where pointLights.mainSince[key] == nil
    {
      pointLights.mainSince[key] = pointLights.syncs
    }

    pointLights.mains = mains
    shadowAtlas.mainSlots = Set(slots.indices.filter { mains.contains(slots[$0]) })
  }

  /// the meshes hydra changed since the last frame and the path keys of the ones it removed or emptied
  private func drainMeshChanges(_ scene: Pixar.HdAkariScene) -> (changed: [Akari.Geom.Recorder.RawMesh], removed: [UInt64])
  {
    let drained = scene.DrainMeshChanges()
    var changed: [Akari.Geom.Recorder.RawMesh] = []
    var removed = Array(drained.removed)
    changed.reserveCapacity(drained.updated.size())

    for mesh in drained.updated
    {
      if let raw = rawMesh(mesh)
      {
        changed.append(raw)
        updateMeshLight(raw)
      }
      else
      {
        removed.append(Pixar.HdAkariPathKey(mesh.id))
      }
    }

    for key in removed
    {
      pointLights.meshLights[key] = nil
    }

    return (changed, removed)
  }

  /// a synced mesh in the form the recorder takes, nil when it has nothing to draw
  private func rawMesh(_ mesh: Pixar.HdAkariMeshData) -> Akari.Geom.Recorder.RawMesh?
  {
    let key = Pixar.HdAkariPathKey(mesh.id)
    let matrix = Pixar.GfMatrix4f(mesh.transform)
    guard
      !mesh.points.empty(),
      !mesh.triangleIndices.empty(),
      let elements = matrix.GetArray()
    else
    {
      return nil
    }

    let worldMatrix = Array(UnsafeBufferPointer(start: elements, count: 16))
    let normalMatrix = Akari.Matrix.normalMatrix3x3(elements)
    let flipWinding = Akari.Matrix.determinant3x3(elements) < 0

    var raw = Akari.Geom.Recorder.RawMesh(id: mesh.id.string,
                                          key: key,
                                          primId: mesh.primId,
                                          dataRevision: mesh.dataRevision,
                                          topologyRevision: mesh.topologyRevision,
                                          flipWinding: flipWinding,
                                          points: mesh.points,
                                          tris: mesh.triangleIndices,
                                          uvs: mesh.uvs,
                                          worldMatrix: worldMatrix,
                                          normalMatrix: normalMatrix,
                                          contentKey: mesh.contentKey)

    raw.transparent = mesh.transparent
    raw.unbound = mesh.unbound
    raw.emitter = mesh.emitter
    raw.emission = SIMD3(mesh.emission[0], mesh.emission[1], mesh.emission[2])
    raw.lightLobes = SIMD2(mesh.lightDiffuse, mesh.lightSpecular)
    raw.singleSided = !mesh.doubleSided
    raw.shadowCutout = mesh.shadowCutout
    raw.opacity = mesh.opacity
    raw.smooth = mesh.smooth
    raw.faceted = mesh.faceted
    raw.normals = mesh.normals
    raw.color = SIMD3(mesh.displayColor[0], mesh.displayColor[1], mesh.displayColor[2])
    raw.roughness = mesh.roughness

    raw.triangleFaces = mesh.triangleFaces
    raw.faceRes = mesh.faceRes
    raw.ptexMap = Int32(mesh.ptexMap)
    raw.coarsePoints = mesh.coarsePoints
    raw.coarseTris = mesh.coarseTriangles
    raw.coarseUvs = mesh.coarseUvs
    raw.coarseTriangleFaces = mesh.coarseTriangleFaces

    raw.cagePoints = mesh.cagePoints
    raw.stencilOffsets = mesh.stencils.offsets
    raw.stencilIndices = mesh.stencils.indices
    raw.stencilWeights = mesh.stencils.weights

    let instanceCount = Int(mesh.instances.size())
    if instanceCount > 0
    {
      // every mesh under one prototype shares the same instance set, copied only once
      raw.instancesKey = mesh.instancesKey
      if let shared = geometry.instanceSets[mesh.instancesKey], shared.count == instanceCount * 16
      {
        raw.instances = shared
      }
      else
      {
        raw.instances = Akari.Geom.Matrices(usd: mesh.instances)
        geometry.instanceSets[mesh.instancesKey] = raw.instances
      }

      if let live = Akari.LiveInstances.prototype(of: raw.id), live.slot.count == instanceCount { raw.livePrototype = live.path }
    }

    let joints = Int(Pixar.HdAkariSkinJointCount(mesh))
    if joints > 0
    {
      raw.skinInfluencesPerPoint = Int(mesh.skinInfluencesPerPoint)
      raw.skinInfluences = mesh.skinInfluences
      raw.skinRevision = mesh.skinRevision
      raw.skinPalette = [Float](repeating: 0, count: joints * 12)
      raw.skinBounds = [Float](repeating: 0, count: 6)
      raw.skinPalette.withUnsafeMutableBufferPointer
      { palette in
        raw.skinBounds.withUnsafeMutableBufferPointer { Pixar.HdAkariCopySkin(mesh, palette.baseAddress!, $0.baseAddress!) }
      }
    }

    return raw
  }

  /// whether geometry, volumes or textures for the current view are still on their way
  var isSettling: Bool
  {
    guard geometry.staticCapture != nil else { return false }

    // a reframe starts half a second after the camera last moved
    let choosing = geometry.record.count == 0
      || geometry.view.reframe
      || geometry.view.reframing != nil
      || Date().timeIntervalSince(geometry.view.eyeMoved) < 0.6

    return choosing
      || !volumes.loading.isEmpty
      || ptex.isStreaming
      || isHandingOverToProbes
  }

  /// chooses the geometry again once the camera settles past its margin, the view size changes or a background load grows the budget
  private func updateReframe(view: Akari.Matrix4,
                             projection: Akari.Matrix4,
                             eye: SIMD3<Float>)
  {
    let forward = simd_normalize(view.inverse().transform(SIMD3(0, 0, -1)) - eye)
    let pixelSize = Akari.Camera(view: view, projection: projection).pixelSize(at: 1,
                                                                               viewportHeight: sizes.target.height)
    if eye != geometry.view.lastEye
      || forward != geometry.view.lastForward
      || pixelSize != geometry.view.lastPixelSize
    {
      geometry.view.lastEye = eye
      geometry.view.lastForward = forward
      if pixelSize != geometry.view.lastPixelSize { geometry.view.resized = Date() }
      geometry.view.lastPixelSize = pixelSize
      geometry.view.eyeMoved = Date()
    }

    // reframes once the camera settles after moving a thirtieth of the scene, turning past its margin or changing pixel scale
    // a camera that never settles, like a playing shot, still reframes twice a second so its meshes keep up with it
    let settled = Date().timeIntervalSince(geometry.view.eyeMoved) > 0.5
    let keepsUp = geometry.view.reframing == nil && Date().timeIntervalSince(geometry.view.reframedAt) > 0.5
    if loadsInBackground,
       let recorded = geometry.view.camera,
       let bounds = sceneBounds,
       simd_distance(eye, recorded.eye) > simd_length(bounds.max - bounds.min) * 0.03
       || simd_dot(forward, recorded.forward) < cos(RecordCamera.margin)
       || abs(log2(pixelSize / max(recorded.pixelSize, 1e-9))) > 0.25,
       settled || keepsUp
    {
      geometry.view.reframe = true
      geometry.view.reframedAt = Date()
    }

    // a record made during a load's peak held less than the scene can have once it settles
    if loadsInBackground,
       geometry.record.count > 0,
       Date().timeIntervalSince(geometry.record.at) > 5,
       triangleBudgetGrew()
    {
      geometry.view.reframe = true
    }
  }

  /// rasterizes the gbuffer now instead of waiting for the final `runtime.render()` in `present()`
  public func renderGbufferEarly(wireframe: Bool = false)
  {
    guard windowHandle != nil else { return }

    ensureShadowBindings()

    // one encoder for the gbuffer, only split by the late cull compute
    runtime.beginPasses()
    defer { runtime.endPasses() }

    geometry.lateCulled = false
    for pass in Self.gbufferPassNames
    {
      if wireframe
      {
        gl.polygonMode(face: GLenum(GL_FRONT_AND_BACK),
                       mode: GLenum(pass == .clearGbuffer ? GL_FILL : GL_LINE))
      }
      runtime.renderPass(pass)
      if pass == .geometry, encodeLateCull()
      {
        geometry.lateCulled = true
        runtime.setMeshCaptureCulledSlot(.meshStatic, slot: Self.cameraLateCullSlot)
        runtime.renderPass(pass)
      }

      runtime.setPassActive(pass, active: false)
    }

    // the back layer replays the same draws while the camera's cull lists still hold this frame
    for pass in Self.backLayerPassNames
    {
      if ssr.passesActive, !wireframe { runtime.renderPass(pass) }
      runtime.setPassActive(pass, active: false)
    }

    if wireframe { gl.polygonMode(face: GLenum(GL_FRONT_AND_BACK), mode: GLenum(GL_FILL)) }
  }
}
