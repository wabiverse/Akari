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
  /// The unique triangles this machine can hold at about 150 bytes each, based on free memory, on disk space when
  /// buffers map files, or on gpu memory.
  func uniqueTriangleBudget() -> (regular: Int, prototypes: Int)
  {
    var gpuBudget: UInt64 = 0
    var gpuAllocated: UInt64 = 0
    gl.gpuMemory(budget: &gpuBudget, allocated: &gpuAllocated)

    let mapsFiles = gl.buffersMapFiles() != 0
    if !mapsFiles, gpuBudget > 0
    {
      return split((Int(gpuBudget) * 9 / 10 - Int(gpuAllocated)) / 150 + geometry.record.triangles)
    }

    // A disk that is short on room keeps its copies in memory, so it never holds fewer than memory would.
    let disk = mapsFiles ? Akari.Geom.GeometryCache.shared.freeDisk.map { Int($0) / 256 } ?? 0 : 0

    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
    let result = withUnsafeMutablePointer(to: &info)
    {
      $0.withMemoryRebound(to: integer_t.self, capacity: Int(count))
      {
        task_info(mach_task_self_,
                  task_flavor_t(TASK_VM_INFO),
                  $0,
                  &count)
      }
    }

    // The ptex cache is a fixed size on top of the scene, so the triangles do not make room for it.
    let footprint = (result == KERN_SUCCESS ? Int(info.phys_footprint) : 0) - ptex.allocated
    let target = Int(Akari.GPU.Capabilities.current.memoryBudget) - 1536 << 20

    // Shapes come before headroom, so a machine that is short of both still gives them an eighth of its memory.
    let least = Int(Akari.GPU.Capabilities.current.memoryBudget) / 8 / 150

    return split(max(max((target - footprint) / 150, disk) + geometry.record.triangles, least))
  }

  /// Gives the regular meshes whatever the prototypes have no use for. A budget set by the environment is left alone.
  static func shared(_ budget: (regular: Int, prototypes: Int),
                     prototypes needed: Int) -> (regular: Int, prototypes: Int)
  {
    let environment = ProcessInfo.processInfo.environment
    guard environment["AKARI_REGULAR_TRIANGLE_BUDGET"] == nil,
          environment["AKARI_PROTOTYPE_TRIANGLE_BUDGET"] == nil,
          needed < budget.prototypes else { return budget }

    return (budget.regular + budget.prototypes - needed, needed)
  }

  /// This is order independent, since a reframe can rank the same meshes differently.
  static func recordKey(_ meshes: [Akari.Geom.Recorder.RawMesh]) -> UInt64
  {
    meshes.reduce(UInt64(meshes.count))
    { sum, mesh in
      var key: UInt64 = 14_695_981_039_346_656_037
      let values = [
        mesh.key,
        mesh.dataRevision,
        UInt64(mesh.tris.size()),
        mesh.instancesKey,
      ]
        + mesh.instanceDraws.flatMap
        {
          [
            $0.key,
            UInt64($0.count),
            UInt64($0.lod.x.bitPattern) << 32 | UInt64($0.lod.y.bitPattern),
          ]
        }

      for value in values
      {
        key = (key ^ value) &* 1_099_511_628_211
      }

      return sum &+ key
    }
  }

  private func split(_ triangles: Int) -> (regular: Int, prototypes: Int)
  {
    let triangles = max(1_000_000, triangles)

    return (Self.environmentBudget("AKARI_REGULAR_TRIANGLE_BUDGET", triangles / 3),
            Self.environmentBudget("AKARI_PROTOTYPE_TRIANGLE_BUDGET", triangles - triangles / 3))
  }

  /// Returns whether room freed up well past what the last record was held to, when that record had to simplify meshes
  /// to fit.
  func triangleBudgetGrew() -> Bool
  {
    guard geometry.record.isShort else { return false }

    var gpuBudget: UInt64 = 0
    var gpuAllocated: UInt64 = 0
    gl.gpuMemory(budget: &gpuBudget, allocated: &gpuAllocated)

    if gl.buffersMapFiles() == 0, gpuBudget > 0 { return false }

    let budget = uniqueTriangleBudget()
    return Double(budget.regular + budget.prototypes) > Double(geometry.record.budget) * 1.25
  }

  /// The recorded triangle count past which the shadows stop drawing an unwelded copy of the static meshes.
  static var unweldedShadowTriangles: Int
  {
    environmentBudget("AKARI_UNWELDED_SHADOW_TRIANGLES", 1_000_000)
  }

  /// Whether refined meshes cast shadows from their cages. This is turned off with `AKARI_COARSE_SHADOWS=0`.
  static var castsCoarseShadows: Bool
  {
    ProcessInfo.processInfo.environment["AKARI_COARSE_SHADOWS"] != "0"
  }

  /// The most triangles one transparent mesh brings to the transparency pass.
  static let maxTransparentTriangles = 524_288

  /// The triangles a set of identical static meshes would duplicate before they draw as instances.
  static var duplicateTriangles: Int
  {
    environmentBudget("AKARI_DUPLICATE_TRIANGLES", 262_144)
  }

  /// One triangle per this many covered pixels is as fine as the screen can show.
  private static let pixelsPerTriangle = 2.0

  /// A refined mesh that is too fine to draw whole keeps its smooth shape at one triangle per this many covered pixels,
  /// which still gives a round outline.
  private static let refinedPixelsPerTriangle = 8.0

  /// An instance level is measured against its bounding disk, which its triangles only partly cover, so it needs more
  /// pixels per triangle.
  static let instancePixelsPerTriangle = 12.0

  /// The coarse level a large shape keeps first for its silhouette, and how much screen makes a shape large.
  private static let silhouettePixelsPerTriangle = 16.0
  private static let silhouetteMinimumPixels = 16384.0

  /// Every large shape in view keeps its outline level, and the rest of the budget goes to the meshes covering the most
  /// screen per triangle.
  static func budgetGeometry(_ meshes: [Akari.Geom.Recorder.RawMesh],
                             budget: Int,
                             area: [(total: Double, largest: Double?)])
    -> [(mesh: Akari.Geom.Recorder.RawMesh, triangles: Int)]
  {
    func level(_ mesh: Akari.Geom.Recorder.RawMesh,
               _ area: (total: Double, largest: Double?),
               _ pixels: Double) -> Int
    {
      let full = mesh.tris.size()
      let uvCount = mesh.uvs.size()
      guard let largest = area.largest,
            uvCount <= 1
            || uvCount == full * 3
            || uvCount == mesh.points.size() else { return full }

      let wanted = max(64, Int(min(largest / pixels, Double(Int32.max))))
      let picked = min(full, 1 << (Int.bitWidth - (wanted - 1).leadingZeroBitCount))

      // A refined mesh draws in full only when the screen can show at least half of its triangles.
      guard mesh.hasCoarse else { return picked }

      guard wanted * 2 < full else { return full }

      // Past that point it keeps its smooth shape more sparsely, and the apply detail step swaps in the cage once that
      // is no finer.
      let smooth = max(64, Int(min(largest / max(pixels, refinedPixelsPerTriangle), Double(Int32.max))))
      return min(full, 1 << (Int.bitWidth - (smooth - 1).leadingZeroBitCount))
    }

    // A shape with a significant silhouette on screen draws in full, and only the rest take levels.
    let triangles = zip(meshes, area).map
    { mesh, area in
      (area.largest ?? 0) >= silhouetteMinimumPixels ? mesh.tris.size() : level(mesh, area, pixelsPerTriangle)
    }

    let silhouettes = zip(meshes, area).map
    { mesh, area in
      (area.largest ?? 0) >= silhouetteMinimumPixels ? level(mesh, area, silhouettePixelsPerTriangle) : 0
    }

    let ranked = meshes.indices.sorted
    { lhs, rhs in
      let left = area[lhs].total / Double(max(triangles[lhs], 1))
      let right = area[rhs].total / Double(max(triangles[rhs], 1))
      return left != right ? left > right : meshes[lhs].key < meshes[rhs].key
    }

    var chosen = silhouettes
    var keptTriangles = silhouettes.reduce(0, +)

    for index in ranked where keptTriangles + triangles[index] - chosen[index] <= budget
    {
      keptTriangles += triangles[index] - chosen[index]
      chosen[index] = triangles[index]
    }

    return ranked.filter { chosen[$0] > 0 }.map { (meshes[$0], chosen[$0]) }
  }

  /// Whether every mesh draws whole, which it does when that fits and is at most a quarter more than the view asks for.
  /// A scene this close to whole gains little from simplified meshes, and each level that changes later on builds all of
  /// it again.
  static func drawsWhole(_ meshes: [Akari.Geom.Recorder.RawMesh],
                         wanted: Int,
                         budget: Int) -> Bool
  {
    let whole = meshes.reduce(0) { $0 + $1.tris.size() }
    return whole <= budget && whole <= wanted + wanted / 4
  }

  /// Whether meshes only ever get finer for now. While a game runs or the timeline plays the camera never rests, and a
  /// single mesh that gives up a level would build the whole still scene again.
  var keepsLevels: Bool
  {
    (storm.game.isRunning || isPlaying) && !isFinalRender
  }

  /// Keeps every mesh at the level it already draws with while levels are kept, as long as that is fine enough for the view.
  /// The camera of a game never rests, and every level that changes builds the whole capture and its shadows again. When
  /// a mesh does need more, all of them are chosen twice as fine as the view asks for, so the next change is a long way
  /// off.
  static func holdLevels(_ wanted: [(mesh: Akari.Geom.Recorder.RawMesh, triangles: Int)],
                         of meshes: [Akari.Geom.Recorder.RawMesh],
                         area: [(total: Double, largest: Double?)],
                         inputs: ChooseInputs)
    -> [(mesh: Akari.Geom.Recorder.RawMesh, triangles: Int)]
  {
    guard let held = inputs.held else { return wanted }

    let isEnough = wanted.allSatisfy { min($0.triangles, $0.mesh.tris.size()) <= held[$0.mesh.key] ?? 0 }
    let chosen = isEnough ? wanted : budgetGeometry(meshes,
                                                    budget: inputs.budget.regular,
                                                    area: area.map { ($0.total * 4, $0.largest.map { $0 * 4 }) })
    let levels = Dictionary(chosen.map { ($0.mesh.key, $0.triangles) }, uniquingKeysWith: max)
    let kept = meshes.compactMap
    { mesh -> (mesh: Akari.Geom.Recorder.RawMesh, triangles: Int)? in
      let triangles = min(max(levels[mesh.key] ?? 0, held[mesh.key] ?? 0), mesh.tris.size())
      return triangles > 0 ? (mesh, triangles) : nil
    }

    // Levels that no longer fit are given up, since the memory they need is gone.
    return isEnough || kept.reduce(0) { $0 + $1.triangles } <= inputs.budget.regular ? kept : chosen
  }

  /// Simplifies each mesh to its triangle count in parallel, reusing the cache, and gathers every drawn level into
  /// `details`.
  static func applyDetail(_ meshes: [(mesh: Akari.Geom.Recorder.RawMesh, triangles: Int)],
                          cache: [UInt64: Detail],
                          into details: inout [UInt64: Detail])
    -> [Akari.Geom.Recorder.RawMesh]
  {
    func detailKey(_ mesh: Akari.Geom.Recorder.RawMesh,
                   _ triangles: Int) -> UInt64
    {
      ((mesh.contentKey == 0 ? mesh.key : mesh.contentKey) ^ UInt64(triangles)) &* 1_099_511_628_211
    }

    // A refined mesh limited to the triangle count of its cage or fewer draws the cage instead.
    let meshes = meshes.map
    { entry in
      guard entry.triangles < entry.mesh.tris.size(),
            entry.triangles <= entry.mesh.coarseTris.size(),
            let coarse = entry.mesh.coarse
      else { return entry }

      return (mesh: coarse, triangles: min(entry.triangles, coarse.tris.size()))
    }

    var pending: [(index: Int, key: UInt64)] = []
    for (index, entry) in meshes.enumerated() where entry.triangles < entry.mesh.tris.size()
    {
      let key = detailKey(entry.mesh, entry.triangles)
      if let found = cache[key] ?? details[key]
      {
        details[key] = found
      }
      else
      {
        pending.append((index, key))
      }
    }

    var built = [Detail?](repeating: nil, count: pending.count)
    built.withUnsafeMutableBufferPointer
    { buffer in
      let box = DetailBox(buffer: buffer,
                          meshes: meshes,
                          pending: pending)
      DispatchQueue.concurrentPerform(iterations: pending.count)
      { i in
        let entry = box.meshes[box.pending[i].index]
        var points = Pixar.VtVec3fArray()
        var tris = Pixar.VtVec3iArray()
        var uvs = Pixar.VtVec2fArray()
        var sources = Pixar.VtIntArray()

        if Pixar.HdAkariDecimate(entry.mesh.points,
                                 entry.mesh.tris,
                                 entry.mesh.uvs,
                                 entry.triangles,
                                 &points,
                                 &tris,
                                 &uvs,
                                 &sources)
        {
          box.buffer[i] = Detail(points: points,
                                 tris: tris,
                                 uvs: uvs,
                                 sources: sources)
        }
      }
    }

    for (i, item) in pending.enumerated()
    {
      if let detail = built[i] { details[item.key] = detail }
    }

    return meshes.map
    { entry in
      var mesh = entry.mesh
      guard entry.triangles < mesh.tris.size(), let detail = details[detailKey(mesh, entry.triangles)] else { return mesh }

      let level = UInt64(entry.triangles) &* 0x9E37_79B9_7F4A_7C15
      mesh.points = detail.points
      mesh.tris = detail.tris
      mesh.uvs = detail.uvs

      // A pruned mesh keeps some of its own triangles and its face mapping, while a clustered one draws in its map's
      // average color.
      if !detail.sources.empty(), mesh.triangleFaces.size() == entry.mesh.tris.size()
      {
        mesh.triangleFaces = Pixar.HdAkariSubsetInts(mesh.triangleFaces, detail.sources)
      }
      else
      {
        mesh.triangleFaces = Pixar.VtIntArray()
        mesh.faceRes = Pixar.VtIntArray()
      }

      mesh.innerEdges = detail.sources.empty() || mesh.innerEdges.empty()
        ? Pixar.VtUCharArray()
        : Pixar.HdAkariSubsetEdges(mesh.innerEdges, detail.sources)

      if mesh.contentKey != 0 { mesh.contentKey = (mesh.contentKey ^ level) &* 1_099_511_628_211 }
      mesh.dataRevision ^= level
      mesh.topologyRevision ^= level

      return mesh
    }
  }

  /// Carries the meshes and results into the `concurrentPerform` closure.
  private struct DetailBox: @unchecked Sendable
  {
    let buffer: UnsafeMutableBufferPointer<Detail?>
    let meshes: [(mesh: Akari.Geom.Recorder.RawMesh, triangles: Int)]
    let pending: [(index: Int, key: UInt64)]
  }
}
