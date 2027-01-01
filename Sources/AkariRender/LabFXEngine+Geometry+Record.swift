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
  /// Deforms the dynamic meshes on the gpu, and rerecords the static ones only when the set of static meshes changes.
  func recordCaptures(changed: [Akari.Geom.Recorder.RawMesh],
                      removed: [UInt64],
                      camera: RecordCamera)
  {
    guard
      geometry.staticCapture != nil,
      let dynamicCapture = geometry.dynamicCapture
    else { return }

    let cameraMoved = geometry.view.reframe
    let restyled = geometry.record.restyled

    // Only looking in on a reframe that is building in the background isn't a record.
    if geometry.view.reframing == nil
      || geometry.view.reframe
      || !changed.isEmpty
      || !removed.isEmpty
      || geometry.record.restyled
    {
      geometry.record.count += 1
      geometry.record.at = Date()
    }

    // Starting or ending a final render chooses the static meshes again, since a final render keeps every mesh whole.
    let modeChanged = geometry.record.finalRender != isFinalRender
    let edgesAdded = keepEdges()
    var dirty = Dirty(statics: geometry.record.count == 1
      || modeChanged
      || edgesAdded,
      dynamics: geometry.deformer.relayout)
    geometry.view.reframe = false
    geometry.record.finalRender = isFinalRender

    let releasedRemovals = releaseExpansions(changed: changed, removed: removed)
    var changed = expandFallbackInstances(changed, dirty: &dirty)
    let taken = takeWater(changed, removed: releasedRemovals)
    let removed = taken.1
    changed = taken.0
    changed = decimateTransparent(changed)

    applyRemovals(removed, dirty: &dirty)
    applyRestyle(dirty: &dirty)
    applyChanges(changed, dirty: &dirty)

    // A camera that only moved builds its new static choice in the background, even while animated meshes change every
    // frame, so orbiting a playing character never waits on the whole scene being chosen again.
    // A game that shows or hides an area does the same, and the still world it draws changes over in one frame once the
    // new one is built. Anything that waits for another choice to finish would hold the frame too, so it is chosen
    // right after that one instead.
    let inBackground = !dirty.statics
      && !restyled
      && !isFinalRender
      && geometry.record.count > 1
    let streams = dirty.streams
      && storm.game.isRunning
      && inBackground
    let reframes = cameraMoved && inBackground
    dirty.statics = dirty.statics
      || (cameraMoved && !reframes)
      || (dirty.streams && !streams)

    let rebuilds = geometry.record.rebuilds
    let reframing = geometry.view.reframing != nil
    chooseStatic(statics: dirty.statics,
                 camera: camera,
                 inBackground: reframes || streams)
    if streams { storm.game.stream(true) }
    else if geometry.view.reframing == nil, !geometry.view.reframesAgain { storm.game.stream(false) }
    deformDynamic(dynamics: dirty.dynamics, into: dynamicCapture)

    // Only choosing the static meshes, taking a finished reframe, or rebuilding the deformer leaves scratch memory
    // behind. A frame that only moves meshes builds nothing and must not walk the whole heap.
    let built = dirty.statics
      || reframes
      || geometry.record.rebuilds != rebuilds
      || (reframing && geometry.view.reframing == nil)
    updateSceneBounds(releasesScratch: built)
  }

  /// Whether a wireframe of these meshes is on screen, here or in a viewport that looks at them from this engine.
  private var showsEdges: Bool
  {
    isWireframe || Date().timeIntervalSince(wireframeAsked) < 1
  }

  /// Whether the captures have to start or stop carrying the edges that a wireframe leaves out.
  var edgesChanged: Bool
  {
    (showsEdges && !geometry.record.keepsEdges) || geometry.deformer.keepsEdges != showsEdges
  }

  /// Has the captures carry the edges that a wireframe leaves out, and tells whether the static ones are missing them.
  /// The deformer lets them go afterwards, since it can't share vertices while it has them.
  private func keepEdges() -> Bool
  {
    if geometry.deformer.keepsEdges != showsEdges
    {
      geometry.deformer.keepsEdges = showsEdges
      geometry.deformer.relayout = true
    }

    guard showsEdges, !geometry.record.keepsEdges else { return false }
    geometry.record.keepsEdges = true
    return true
  }

  /// What a record has to rebuild: the static captures and the deformer.
  struct Dirty
  {
    var statics: Bool
    var dynamics: Bool
    /// Whether still meshes only came or went, which a running game builds in the background.
    var streams = false
  }

  /// The removed keys, plus the per instance fallbacks of every mesh that changed or left.
  private func releaseExpansions(changed: [Akari.Geom.Recorder.RawMesh],
                                 removed: [UInt64]) -> [UInt64]
  {
    // A mesh's old per instance copies go when it changes or leaves, and fresh ones are added below if they are still
    // needed.
    var removed = removed
    for key in Array(removed)
    {
      if let copies = geometry.expansions.removeValue(forKey: key) { removed += copies }
    }

    for mesh in changed
    {
      if let copies = geometry.expansions.removeValue(forKey: mesh.key) { removed += copies }
    }

    return removed
  }

  private func expandFallbackInstances(_ changed: [Akari.Geom.Recorder.RawMesh],
                                       dirty: inout Dirty) -> [Akari.Geom.Recorder.RawMesh]
  {
    // An instanced mesh the deformer has to draw falls back to one raw mesh per instance, while the rest draw as one
    // prototype.
    changed.flatMap
    { mesh -> [Akari.Geom.Recorder.RawMesh] in
      guard !mesh.instances.isEmpty else { return [mesh] }
      let seen = geometry.changes[mesh.key]
      let animates = geometry.animated.contains(mesh.key)
        || (seen != nil && seen != Self.changeKey(mesh))
      let instancedFallback = mesh.transparent
        || mesh.skinInfluencesPerPoint > 0
        || geometry.flags.styled.contains(mesh.primId)
        || animates
      guard instancedFallback else { return [mesh] }

      // The prototype itself must not also draw at its root transform.
      if geometry.meshes.removeValue(forKey: mesh.key) != nil
      {
        geometry.primIds[mesh.key] = nil
        geometry.changes[mesh.key] = nil
        if geometry.animated.contains(mesh.key) { dirty.dynamics = true }
        else { dirty.statics = true }
      }

      let copies = Self.expandInstances(mesh)
      geometry.expansions[mesh.key] = copies.map(\.key)

      // An animating prototype and its copies stay deformed, so it doesn't flip back to gpu instancing every other
      // frame.
      if animates
      {
        geometry.animated.insert(mesh.key)
        geometry.animated.formUnion(copies.lazy.map(\.key))
      }
      else
      {
        geometry.animated.remove(mesh.key)
      }

      return copies
    }
  }

  private func takeWater(_ changed: [Akari.Geom.Recorder.RawMesh],
                         removed: [UInt64])
    -> ([Akari.Geom.Recorder.RawMesh], [UInt64])
  {
    // A large, flat, transparent sheet is water, which the composite shades as a plane.
    for key in removed
    {
      waterSheets[key] = nil
      waterBeds[key] = nil
    }

    let bedWidth = 10 / max(stageMetersPerUnit, 1e-6)
    for mesh in changed
    {
      waterSheets[mesh.key] = waterSheet(mesh)

      // A skinned mesh holds its rest points, which say nothing about where it stands, and scanning them on every frame
      // it moves costs a pass over all of its points.
      let ground = mesh.instances.isEmpty
        && !mesh.transparent
        && !mesh.emitter
        && mesh.skinInfluencesPerPoint == 0
      let bounds = ground ? worldBounds(mesh) : nil
      let wide = bounds.map { max($0.hi.x - $0.lo.x, $0.hi.y - $0.lo.y) >= bedWidth } ?? false
      waterBeds[mesh.key] = wide ? bounds : nil
    }

    // The plane is one level, so only sheets meeting the biggest one at its height join it.
    let sheets = waterSheets.filter { !$0.value.needsBed || hasBed($0.value.plane, except: $0.key) }
    var chosen = Set<UInt64>()
    var merged: WaterPlane?
    if let (key, biggest) = sheets.max(by: { $0.value.plane.footprint < $1.value.plane.footprint })
    {
      var plane = biggest.plane
      chosen.insert(key)

      let tolerance = 0.1 / max(stageMetersPerUnit, 1e-6)
      var grew = true
      while grew
      {
        grew = false
        for (other, sheet) in sheets where !chosen.contains(other)
        {
          // Only sheets turned the same way share the rectangle.
          let level = abs(sheet.plane.level - plane.level) <= tolerance
          let aligned = (sheet.plane.turn * plane.turn).sum() > 0.9999
          let touches = all(sheet.plane.lo .<= plane.hi + tolerance)
            && all(plane.lo .<= sheet.plane.hi + tolerance)
          guard level, aligned, touches else { continue }

          chosen.insert(other)
          plane.lo = pointwiseMin(plane.lo, sheet.plane.lo)
          plane.hi = pointwiseMax(plane.hi, sheet.plane.hi)
          grew = true
        }
      }

      merged = plane
    }

    // Sheets leaving the plane are drawn again, and sheets joining it stop being drawn.
    let changedKeys = Set(changed.map(\.key))
    var meshes = changed.filter { !chosen.contains($0.key) }
    for key in waterKeys.subtracting(chosen) where !changedKeys.contains(key)
    {
      if let sheet = waterSheets[key] { meshes.append(sheet.mesh) }
    }

    let removals = removed + chosen.subtracting(waterKeys).subtracting(changedKeys)
    water = merged
    waterKeys = chosen

    return (meshes, removals)
  }

  private func decimateTransparent(_ changed: [Akari.Geom.Recorder.RawMesh]) -> [Akari.Geom.Recorder.RawMesh]
  {
    // The transparency pass draws every triangle it is given, which we can cheat for water.
    changed.map
    { mesh in
      guard mesh.transparent, mesh.tris.size() > Self.maxTransparentTriangles else { return mesh }
      var points = Pixar.VtVec3fArray()
      var tris = Pixar.VtVec3iArray()
      var uvs = Pixar.VtVec2fArray()
      var sources = Pixar.VtIntArray()
      guard Pixar.HdAkariDecimate(mesh.points,
                                  mesh.tris,
                                  mesh.uvs,
                                  Self.maxTransparentTriangles,
                                  &points,
                                  &tris,
                                  &uvs,
                                  &sources) else { return mesh }
      var simplified = mesh
      simplified.points = points
      simplified.tris = tris
      simplified.uvs = uvs
      return simplified
    }
  }

  private func applyRemovals(_ removed: [UInt64],
                             dirty: inout Dirty)
  {
    for key in removed
    {
      if geometry.animated.contains(key), geometry.meshes[key] != nil
      {
        geometry.primIds[key] = nil
        if geometry.hidden.insert(key).inserted { dirty.dynamics = true }
        continue
      }

      guard geometry.meshes.removeValue(forKey: key) != nil else { continue }
      geometry.primIds[key] = nil
      geometry.changes[key] = nil
      dirty.streams = true
    }
  }

  /// Styled meshes only ever exist deformed.
  private func applyRestyle(dirty: inout Dirty)
  {
    if geometry.record.restyled
    {
      geometry.record.restyled = false
      dirty.dynamics = true
      for (key, mesh) in geometry.meshes where geometry.flags.styled.contains(mesh.primId)
        && !geometry.animated.contains(key)
      {
        geometry.animated.insert(key)
        dirty.statics = true
      }
    }
  }

  private func applyChanges(_ changed: [Akari.Geom.Recorder.RawMesh],
                            dirty: inout Dirty)
  {
    for mesh in changed
    {
      if mesh.transparent { geometry.flags.transparent.insert(mesh.primId) } else { geometry.flags.transparent.remove(mesh.primId) }
      if mesh.emitter { geometry.flags.emitters.insert(mesh.primId) } else { geometry.flags.emitters.remove(mesh.primId) }
      if mesh.singleSided { geometry.flags.singleSided.insert(mesh.primId) } else { geometry.flags.singleSided.remove(mesh.primId) }
      if mesh.closed { geometry.flags.closed.insert(mesh.primId) } else { geometry.flags.closed.remove(mesh.primId) }
      placeBox(mesh)
      geometry.flags.opacity[mesh.primId] = mesh.transparent ? mesh.opacity : nil
      if !mesh.transparent && !mesh.shadowCutout { geometry.flags.solidShadow.insert(mesh.primId) }
      else { geometry.flags.solidShadow.remove(mesh.primId) }
      let key = Self.changeKey(mesh)
      let isNew = geometry.meshes.updateValue(mesh, forKey: mesh.key) == nil
      if geometry.hidden.remove(mesh.key) != nil { dirty.dynamics = true }
      geometry.primIds[mesh.key] = mesh.primId
      let last = geometry.changes.updateValue(key, forKey: mesh.key)
      if geometry.animated.contains(mesh.key)
      {
        dirty.dynamics = true
      }
      else if mesh.skinInfluencesPerPoint > 0
        || mesh.strandPoints > 0
        || geometry.flags.styled.contains(mesh.primId)
        || mesh.transparent
        || (isNew
          && mesh.instances.isEmpty
          && Pixar.HdAkariIsMover(std.string(mesh.id)))
      {
        // Gpu skinned meshes only ever exist deformed, and what the stage moves later on is kept apart from the start,
        // since taking it out of the still scene would build all of that again.
        geometry.animated.insert(mesh.key)
        dirty.dynamics = true
        if !isNew { dirty.statics = true }
      }
      else if isNew
      {
        // New meshes start static, so loading a scene isn't one long animation.
        dirty.streams = true
      }
      else if last != key
      {
        geometry.animated.insert(mesh.key)
        dirty.statics = true
        dirty.dynamics = true
      }
    }
  }

  /// Picks up a finished background reframe, and chooses the static geometry again when it changed.
  private func chooseStatic(statics: Bool,
                            camera: RecordCamera,
                            inBackground: Bool)
  {
    if statics
    {
      // The meshes changed in a way that can't wait for the choice still in the background, so it is made again here.
      if let job = geometry.view.reframing
      {
        job.done.wait()
        geometry.view.reframing = nil
      }

      geometry.view.reframesAgain = false
      apply(Self.choose(staticInputs(camera)))
      return
    }

    geometry.view.reframesAgain = geometry.view.reframesAgain || inBackground
    if let job = geometry.view.reframing
    {
      guard job.done.wait(timeout: .now()) == .success else { return }

      geometry.view.reframing = nil
      if let chosen = job.chosen { apply(chosen) }
    }
    guard geometry.view.reframesAgain else { return }

    // The captures keep drawing what they were chosen for while this one is chosen and built.
    geometry.view.reframesAgain = false
    let inputs = staticInputs(camera)
    let job = Reframing()
    geometry.view.reframing = job
    job.done.enter()
    DispatchQueue.global(qos: .userInitiated).async
    {
      job.chosen = Self.choose(inputs)
      job.done.leave()
    }
  }

  /// Gathers the still meshes and what they are chosen for.
  private func staticInputs(_ camera: RecordCamera) -> ChooseInputs
  {
    geometry.view.camera = camera
    var staticMeshes = geometry.meshes.values.filter { !geometry.animated.contains($0.key) }
    if geometry.record.keepsEdges { staticMeshes = staticMeshes.map(\.withEdges) }
    let inUse = Set(geometry.meshes.values.map(\.instancesKey))
    geometry.instanceSets = geometry.instanceSets.filter { inUse.contains($0.key) }

    // A final render chooses with no camera and no budget, so no mesh is culled, simplified or swapped for its cage.
    let whole = Int.max / 4
    return ChooseInputs(meshes: staticMeshes,
                        camera: isFinalRender ? nil : camera,
                        budget: isFinalRender ? (regular: whole, prototypes: whole) : uniqueTriangleBudget(),
                        details: geometry.details,
                        held: keepsLevels ? geometry.record.levels : nil,
                        staticKey: geometry.record.staticKey,
                        instancedKey: geometry.staticInstancedCapture == nil ? nil : geometry.record.instancedKey,
                        faces: ptex.faces.count,
                        expands: geometry.staticShadowCapture != nil,
                        staticRecorder: geometry.staticRecorder,
                        instancedRecorder: geometry.instancedRecorder,
                        shadowRecorder: geometry.shadowRecorder,
                        ptexFaces: ptex.faces)
  }

  func deformDynamic(dynamics: Bool,
                     into dynamicCapture: LabGLCaptureBuffer)
  {
    if !dynamics
    {
      geometry.deformer.settle()
    }
    else
    {
      let dynamicMeshes = geometry.animated.compactMap { geometry.meshes[$0] }
      let shownMeshes = geometry.hidden.isEmpty ? dynamicMeshes : dynamicMeshes.filter { !geometry.hidden.contains($0.key) }
      if geometry.deformer.needsRebuild(dynamicMeshes)
      {
        geometry.deformer.rebuild(dynamicMeshes, into: dynamicCapture)
        geometry.record.rebuilds += 1
      }
      else { geometry.deformer.followComb(dynamicMeshes) }

      let deformed = geometry.deformer.update(shownMeshes)
      geometry.dynamicBatch = BatchSummary(bounds: deformed.bounds,
                                           casterBounds: deformed.casterBounds,
                                           casterKeys: deformed.casterKeys)

      // The glass maps draw only the glass, rather than every animated mesh with its fragments thrown away.
      if geometry.deformer.hasGlass, geometry.deformer.glassDraws != 0
      {
        _ = labgl.captureEncodeCulled(dynamicCapture,
                                      visibility: geometry.deformer.glassDraws,
                                      offset: 0,
                                      slot: Self.glassDrawSlot,
                                      instanceStride: 0)
      }
    }
  }

  private func updateSceneBounds(releasesScratch: Bool)
  {
    let batches = [
      geometry.staticBatch,
      geometry.instancedBatch,
      geometry.dynamicBatch,
    ]
    var bounds: (min: SIMD3<Float>, max: SIMD3<Float>)?
    for next in batches.compactMap(\.bounds)
    {
      bounds = bounds.map { (min: pointwiseMin($0.min, next.min), max: pointwiseMax($0.max, next.max)) } ?? next
    }

    // Building and simplifying leave gigabytes of freed scratch memory that the allocator would otherwise keep.
    if releasesScratch { Self.relieveMemoryPressure() }
    sceneBounds = bounds
    shadows.staticCasters = [
      (geometry.staticBatch.casterBounds, geometry.staticBatch.casterKeys),
      (geometry.instancedBatch.casterBounds, geometry.instancedBatch.casterKeys),
    ]
    shadows.dynamicCasters = [movingCasters()]
  }

  /// The moving meshes the shadow maps draw, which leaves out the flames and everything else that only glows.
  private func movingCasters() -> Akari.ShadowAtlas.Casters
  {
    let batch = geometry.dynamicBatch
    let casts = geometry.deformer.castsShadow
    guard casts.count == batch.casterKeys.count, casts.contains(false) else { return (batch.casterBounds, batch.casterKeys) }

    let kept = casts.indices.filter { casts[$0] }
    return (kept.flatMap { batch.casterBounds[$0 * 6 ..< $0 * 6 + 6] }, kept.map { batch.casterKeys[$0] })
  }

  /// Gives the allocator's freed scratch memory back on a background queue, since walking the whole heap on the render
  /// thread held the frame for as long as the walk took. A walk that is still waiting to run covers every request made
  /// before it starts.
  static func relieveMemoryPressure()
  {
    PressureRelief.shared.ask()
  }

  /// Only one heap walk runs at a time, off the render thread.
  final class PressureRelief: @unchecked Sendable
  {
    static let shared = PressureRelief()

    private let lock = NSLock()
    private var waiting = false
    private let queue = DispatchQueue(label: "akari.pressure-relief", qos: .utility)

    func ask()
    {
      let starts = lock.withLock
      {
        defer { waiting = true }
        return !waiting
      }
      guard starts else { return }

      queue.async
      {
        self.lock.withLock { self.waiting = false }
        malloc_zone_pressure_relief(nil, 0)
      }
    }
  }
}
