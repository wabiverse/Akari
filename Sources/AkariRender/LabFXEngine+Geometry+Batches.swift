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
  /// What `choose` reads, snapshotted on the render thread.
  struct ChooseInputs: @unchecked Sendable
  {
    var meshes: [Akari.Geom.Recorder.RawMesh]
    var camera: RecordCamera?
    var budget: (regular: Int, prototypes: Int)
    var details: [UInt64: Detail]
    /// The triangles each static mesh already draws with while a game runs, or nil outside of one.
    var held: [UInt64: Int]?
    var staticKey: UInt64
    /// This is nil when there is no instanced capture yet.
    var instancedKey: UInt64?
    var faces: Int
    var expands: Bool
    var staticRecorder: Akari.Geom.Recorder
    var instancedRecorder: Akari.Geom.Recorder
    var shadowRecorder: Akari.Geom.Recorder
    var ptexFaces: Akari.Geom.PtexFaces
  }

  /// What the static captures are chosen to draw, built ready to record. It is nil for a capture that keeps what it
  /// has.
  struct Chosen: @unchecked Sendable
  {
    var details: [UInt64: Detail]
    var levels: [UInt64: Int]
    var recordBudget: Int
    var recordedTriangles: Int
    /// Whether meshes were simplified past what the view asks for, since there was no room for them.
    var isShort: Bool
    /// Whether every mesh draws whole, so no other view would choose anything else.
    var isWhole: Bool
    var staticKey: UInt64
    var instancedKey: UInt64
    var resetsFaces: Bool
    var staticShadowShared: Bool
    var instanceDetail: Float
    var regular: BuiltBatch?
    var instanced: BuiltBatch?
    /// The static meshes with cages in place of refined faces, which the shadows and probes draw.
    var shadow: BuiltBatch?
  }

  /// A reframe that chooses and builds off the render thread.
  final class Reframing: @unchecked Sendable
  {
    let done = DispatchGroup()
    var chosen: Chosen?
  }

  /// The chunks of a batch, sealed ready to record, each between its own capture start and stop.
  struct BuiltBatch: @unchecked Sendable
  {
    var chunks: [[Akari.Geom.Batch.Flush]] = []
    var expanded: [[Akari.Geom.Batch.Flush]] = []
    var summary = BatchSummary()
  }

  /// Picks the static meshes and prototypes the budget keeps for the camera, and builds the captures that changed off
  /// the gl thread.
  static func choose(_ inputs: ChooseInputs) -> Chosen
  {
    let (unique, duplicates) = instanceDuplicates(inputs.meshes.filter(\.instances.isEmpty))
    let instancedPrototypes = inputs.meshes.filter { !$0.instances.isEmpty } + duplicates
    var inputs = inputs
    inputs.budget = shared(inputs.budget, prototypes: instancedPrototypes.reduce(0) { $0 + $1.tris.size() })
    let budget = inputs.budget
    let screen = unique.map { screenPixels($0, camera: inputs.camera) }

    // What the view would draw if there were room for all of it.
    let wanted = budgetGeometry(unique,
                                budget: Int.max / 4,
                                area: screen).reduce(0) { $0 + $1.triangles }
    let isWhole = drawsWhole(unique,
                             wanted: wanted,
                             budget: budget.regular)
    let regular = isWhole
      ? unique.map { (mesh: $0, triangles: $0.tris.size()) }.filter { $0.triangles > 0 }
      : holdLevels(budgetGeometry(unique,
                                  budget: budget.regular,
                                  area: screen),
                   of: unique,
                   area: screen,
                   inputs: inputs)
    let isShort = regular.reduce(0) { $0 + $1.triangles } < wanted

    // A game or a playing shot moves through the world, so it keeps their simplified meshes for when they come back.
    var details = inputs.held == nil ? [:] : inputs.details
    let regularMeshes = applyDetail(regular,
                                    cache: inputs.details,
                                    into: &details)

    let (binned, instanceDetail) = binInstances(instancedPrototypes,
                                                budget: budget.prototypes,
                                                camera: inputs.camera)
    let instancedMeshes = applyDetail(binned,
                                      cache: inputs.details,
                                      into: &details)
    let recordedTriangles = (regularMeshes + instancedMeshes).reduce(0) { $0 + $1.tris.size() }

    // Camera moves rarely change what is chosen, so a capture that chooses the same meshes is not rebuilt.
    let staticKey = recordKey(regularMeshes)
    let instancedKey = recordKey(instancedMeshes)
    var recordsStatic = staticKey != inputs.staticKey
    var recordsInstanced = inputs.instancedKey.map { instancedKey != $0 } ?? true

    // The face table only grows while one capture rebuilds alone. Rebuilding both captures starts it over.
    if recordsStatic != recordsInstanced, inputs.faces > 4 * (recordedTriangles + 1)
    {
      recordsStatic = true
      recordsInstanced = true
    }

    if recordsStatic || recordsInstanced { Akari.Geom.GeometryCache.shared.beginRecord() }

    // Only a heavy scene gets coarser shadows, since otherwise this can cause strange shadowing.
    let castsCoarse = castsCoarseShadows
      && inputs.expands
      && recordedTriangles > unweldedShadowTriangles
      && regularMeshes.contains(where: \.hasCoarse)
    let staticShadowShared = !castsCoarse && recordedTriangles > unweldedShadowTriangles
    let shadow = recordsStatic && castsCoarse
      ? buildBatch(regularMeshes.map { $0.coarse ?? $0 },
                   recorder: inputs.shadowRecorder,
                   ptexFaces: nil)
      : nil

    return Chosen(details: details,
                  levels: Dictionary(regular.map { ($0.mesh.key, $0.triangles) }, uniquingKeysWith: max),
                  recordBudget: budget.regular + budget.prototypes,
                  recordedTriangles: recordedTriangles,
                  isShort: isShort,
                  isWhole: isWhole && instancedPrototypes.isEmpty,
                  staticKey: staticKey,
                  instancedKey: instancedKey,
                  resetsFaces: recordsStatic && recordsInstanced,
                  staticShadowShared: staticShadowShared,
                  instanceDetail: instanceDetail,
                  regular: !recordsStatic ? nil : buildBatch(regularMeshes,
                                                             recorder: inputs.staticRecorder,
                                                             expands: inputs.expands
                                                               && !staticShadowShared
                                                               && !castsCoarse,
                                                             ptexFaces: inputs.ptexFaces),
                  instanced: !recordsInstanced ? nil : buildBatch(instancedMeshes,
                                                                  recorder: inputs.instancedRecorder,
                                                                  instanced: true,
                                                                  ptexFaces: inputs.ptexFaces),
                  shadow: shadow)
  }

  /// Records what `choose` built into the static captures.
  func apply(_ chosen: Chosen)
  {
    guard let staticCapture = geometry.staticCapture else { return }

    // A choice that keeps every mesh as it was records nothing, so nothing drawn from the captures is out of date.
    if chosen.regular != nil || chosen.instanced != nil
    {
      geometry.record.rebuilds += 1
      geometry.record.statics += 1
    }

    geometry.details = chosen.details
    geometry.record.levels = keepsLevels
      ? geometry.record.levels.merging(chosen.levels) { _, new in new }
      : chosen.levels
    geometry.record.budget = chosen.recordBudget
    geometry.record.triangles = chosen.recordedTriangles
    if chosen.isShort, !geometry.record.isShort
    {
      print("[akari/triangles] short of memory and disk space, so meshes are simplified until some is free")
    }
    geometry.record.isShort = chosen.isShort
    geometry.record.isWhole = chosen.isWhole
    if chosen.resetsFaces { ptex.faces.reset() }

    if let regular = chosen.regular
    {
      geometry.record.staticKey = chosen.staticKey
      geometry.record.materialRows = stillRows()
      geometry.staticShadowShared = chosen.staticShadowShared
      if geometry.staticShadowShared, let shadow = geometry.staticShadowCapture { labgl.captureClear(shadow) }

      if let shadow = chosen.shadow, let shadowCapture = geometry.staticShadowCapture
      {
        geometry.staticBatch = emitBatch(regular,
                                         into: staticCapture,
                                         listsVisible: true)
        geometry.staticBatch.shadowPrims = emitBatch(shadow,
                                                     into: shadowCapture,
                                                     streamsPtex: false).shadowPrims
      }
      else
      {
        geometry.staticBatch = emitBatch(regular,
                                         into: staticCapture,
                                         expandedInto: geometry.staticShadowShared ? nil : geometry.staticShadowCapture,
                                         listsVisible: true)
      }
    }

    if let instanced = chosen.instanced, let capture = geometry.staticInstancedCapture
    {
      geometry.record.instancedKey = chosen.instancedKey

      // A record fit only moves the base the frame budget scale works from, and the drawn detail stays put.
      let previous = geometry.instanceLOD.detail
      geometry.instanceLOD.detail = chosen.instanceDetail

      if geometry.instanceLOD.fitted, previous > 0, chosen.instanceDetail > 0
      {
        dynamicResolution.geometryTarget *= previous / chosen.instanceDetail
        dynamicResolution.geometryScale *= previous / chosen.instanceDetail
      }

      geometry.instanceLOD.fitted = true
      geometry.instancedBatch = emitBatch(instanced,
                                          into: capture,
                                          instanced: true)
    }
  }

  func recordBatch(_ meshes: [Akari.Geom.Recorder.RawMesh],
                   into capture: LabGLCaptureBuffer,
                   expandedInto expanded: LabGLCaptureBuffer? = nil,
                   recorder: Akari.Geom.Recorder,
                   reusing others: [Akari.Geom.Recorder] = [],
                   instanced: Bool = false) -> BatchSummary
  {
    let built = Self.buildBatch(meshes,
                                recorder: recorder,
                                reusing: others,
                                expands: expanded != nil,
                                instanced: instanced,
                                ptexFaces: ptex.faces)

    return emitBatch(built,
                     into: capture,
                     expandedInto: expanded,
                     instanced: instanced)
  }

  /// Builds and seals the chunks of a batch without touching gl.
  private static func buildBatch(_ meshes: [Akari.Geom.Recorder.RawMesh],
                                 recorder: Akari.Geom.Recorder,
                                 reusing others: [Akari.Geom.Recorder] = [],
                                 expands: Bool = false,
                                 instanced: Bool = false,
                                 ptexFaces: Akari.Geom.PtexFaces?) -> BuiltBatch
  {
    // Instanced prototypes in the same set sit next to each other, so their draws merge into one per run.
    let keyed: [(mesh: Akari.Geom.Recorder.RawMesh, set: UInt64, level: Float, cluster: UInt64, morton: UInt64)] = meshes.map
    { mesh in
      let draw = mesh.instanceDraws.first
      return (mesh, instanced ? draw?.key ?? 0 : 0, draw?.lod.y ?? 0, hashFloats(draw?.bounds ?? []), mortonKey(mesh))
    }

    let sorted = keyed.sorted
    {
      $0.set != $1.set ? $0.set < $1.set : $0.level != $1.level ? $0.level > $1.level
        : $0.cluster != $1.cluster ? $0.cluster < $1.cluster : $0.morton < $1.morton
    }.map(\.mesh)

    var built = BuiltBatch()
    recorder.record(sorted, reusing: others)
    { items in
      // Instanced captures keep their vertices in object space for their matrices, so they can't be unwelded like the
      // static ones.
      if expands
      {
        built.expanded.append(build(items,
                                    expands: !instanced,
                                    instanced: instanced).flushes)
      }

      let chunk = build(items,
                        expands: false,
                        instanced: instanced,
                        ptexFaces: ptexFaces)
      built.chunks.append(chunk.flushes)

      if let next = chunk.summary.bounds
      {
        built.summary.bounds = built.summary.bounds.map { (min: pointwiseMin($0.min, next.min), max: pointwiseMax($0.max, next.max)) } ?? next
      }

      built.summary.casterBounds += chunk.summary.casterBounds
      built.summary.casterKeys += chunk.summary.casterKeys
      built.summary.triangles += chunk.summary.triangles
    }

    return built
  }

  /// Records a built batch into `capture`, and its unwelded copy into `expanded`.
  private func emitBatch(_ built: BuiltBatch,
                         into capture: LabGLCaptureBuffer,
                         expandedInto expanded: LabGLCaptureBuffer? = nil,
                         instanced: Bool = false,
                         streamsPtex: Bool = true,
                         listsVisible: Bool = false) -> BatchSummary
  {
    labgl.captureClear(capture)
    if let expanded { labgl.captureClear(expanded) }
    var recorded: [Akari.Geom.Batch.Recorded] = []

    for (index, flushes) in built.chunks.enumerated()
    {
      if let expanded, index < built.expanded.count
      {
        emit(built.expanded[index],
             into: expanded,
             instanced: instanced,
             preamble: index == 0,
             ptexFaces: nil)
      }

      recorded += emit(flushes,
                       into: capture,
                       instanced: instanced,
                       preamble: index == 0,
                       ptexFaces: streamsPtex ? ptex.faces : nil)
    }

    if listsVisible { layOutVisibleTriangles(recorded) }

    var summary = built.summary
    summary.shadowPrims = (expanded == nil ? built.chunks : built.expanded).joined().flatMap(\.drawPrims)
    return summary
  }

  /// Builds one chunk of a batch into sealed flushes.
  private static func build(_ items: [Akari.Geom.Recorder.Item],
                            expands: Bool,
                            instanced: Bool = false,
                            ptexFaces: Akari.Geom.PtexFaces? = nil) -> (flushes: [Akari.Geom.Batch.Flush], summary: BatchSummary)
  {
    let largestVerts = items.reduce(0) { max($0, expands ? $1.indices.count : $1.verts.count / 8) }
    let largestIndices = items.reduce(0) { max($0, $1.indices.count) }
    let batch = Akari.Geom.Batch(vertexCount: items.reduce(0) { $0 + $1.verts.count / 8 },
                                 indexCount: items.reduce(0) { $0 + $1.indices.count },
                                 largestVertexCount: largestVerts,
                                 largestIndexCount: largestIndices,
                                 expands: expands,
                                 instanced: instanced,
                                 ptexFaces: ptexFaces)
    batch.deferDraws()

    for item in items
    {
      if instanced
      {
        batch.appendInstanced(localVerts: item.verts,
                              localIndices: item.indices,
                              worldMatrix: item.worldMatrix,
                              normalMatrix: item.normalMatrix,
                              draws: item.instanceDraws,
                              primId: item.primId,
                              key: casterKey(item),
                              ptexFaces: item.ptexFaces)
      }
      else
      {
        item.worldMatrix.withUnsafeBufferPointer
        { buf in
          batch.append(localVerts: item.verts,
                       localIndices: item.indices,
                       worldMatrix: buf.baseAddress!,
                       normalMatrix: item.normalMatrix,
                       primId: item.primId,
                       key: casterKey(item),
                       ptexFaces: item.ptexFaces)
        }
      }
    }

    batch.draw()

    let triangles = items.reduce(0)
    { total, item in
      let copies = instanced ? item.instanceDraws.reduce(0) { $0 + $1.count } : 1
      return total + item.indices.count / 3 * copies
    }

    return (batch.flushes, BatchSummary(bounds: batch.worldBounds,
                                        casterBounds: batch.casterBounds,
                                        casterKeys: batch.casterKeys,
                                        triangles: triangles))
  }

  /// Records one chunk of a batch, with draw state only before the first draw, so the capture stays a run of draws to
  /// replay.
  @discardableResult
  private func emit(_ flushes: [Akari.Geom.Batch.Flush],
                    into capture: LabGLCaptureBuffer,
                    instanced: Bool,
                    preamble: Bool,
                    ptexFaces: Akari.Geom.PtexFaces?) -> [Akari.Geom.Batch.Recorded]
  {
    gl.bindTexture(target: GL_TEXTURE_2D, texture: 0)
    labgl.captureStart(capture)

    if preamble
    {
      gl.enable(GL_DEPTH_TEST)
      gl.depthFunc(GLenum(GL_GREATER))

      gl.disable(GL_CULL_FACE)
      gl.frontFace(GL_CCW)
    }

    defer { labgl.captureStop() }

    return flushes.map
    {
      Akari.Geom.Batch.record($0,
                              instanced: instanced,
                              ptexFaces: ptexFaces)
    }
  }
}
