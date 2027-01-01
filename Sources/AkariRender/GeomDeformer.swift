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
import LabGL
import LatticeUSD

public extension Akari.Geom
{
  /// Deforms animated meshes on the GPU. They are laid out once, so each frame only the points and matrices upload and
  /// compute rebuilds the vertices.
  final class Deformer
  {
    struct Mesh
    {
      var key: UInt64
      var topologyRevision: UInt64
      var flipWinding: Bool
      var pointCount: Int
      var pointBase: Int
      var cornerBase: Int
      var cornerCount: Int
      /// Where its vertices start, which its corners index into.
      var vertexBase: Int
      var dataRevision: UInt64 = .max
      var worldMatrix: [Float] = []
      var jointBase = 0
      var jointCount = 0
      /// Where its cage sits in the cage buffer, for a mesh refined on the GPU.
      var cageBase = 0
      var cageCount = 0
      /// How many vertices it writes, and the stencil rows that build its refined points.
      var vertexCount = 0
      var stencilBase = 0
      var stencilRows = 0
      /// The strands it holds when it is a part of some hair.
      var strands: StrandBatch?
    }

    /// The world matrix, normal matrix and prim id of each mesh, padded.
    static let xfStride = 40
    static let ring = 3

    var meshes: [Mesh] = []
    /// Every mesh the layout was built from, including empty ones, keyed by what a rebuild keys on.
    var inputs: [UInt64: Input] = [:]

    struct Input
    {
      var topologyRevision: UInt64
      var flipWinding: Bool
      var pointCount: Int
      var tris: Pixar.VtVec3iArray
      var uvs: Pixar.VtVec2fArray
      var skinRevision: UInt64
      var skinInfluences: Pixar.VtVec2fArray
      var skinInfluencesPerPoint: Int
      var jointCount: Int
      var cagePointCount: Int
      var stencilCount: Int
      var shading: Float
      var shares: Bool

      func same(as other: Input) -> Bool
      {
        topologyRevision == other.topologyRevision
          && flipWinding == other.flipWinding
          && pointCount == other.pointCount
          && skinRevision == other.skinRevision
          && skinInfluencesPerPoint == other.skinInfluencesPerPoint
          && jointCount == other.jointCount
          && cagePointCount == other.cagePointCount
          && stencilCount == other.stencilCount
          && shading == other.shading
          && shares == other.shares
      }
    }

    var topologies: [UInt64: (revision: UInt64, topology: Akari.Geom.Topology)] = [:]

    /// A mesh's part of the layout, with its indices starting from 0. It is kept until its triangles, winding or wire
    /// spacing change.
    struct Block
    {
      var topologyRevision: UInt64
      var flipWinding: Bool
      /// How wide the cells are whose edges it keeps, zero to keep every edge, or `ownEdges` to keep the mesh's own.
      var spacing: Float
      var skinRevision: UInt64
      var shading: Float
      /// Whether corners that come out the same share one vertex.
      var shares: Bool
      var pointCount: Int
      var triCount: Int
      /// The three points of each triangle, -1 when out of range, plus a slot for the mesh index.
      var faces: [Int32]
      /// The point of each vertex, and its face with the hidden edge bits.
      var corners: [Int32]
      var uvs: [Float]
      /// The vertex that each corner draws.
      var indices: [Int32] = []
      /// Each point's faces, from `starts[p]` to `starts[p + 1]`.
      var starts: [Int32]
      var list: [Int32]
      /// A polygon mesh's authored normals per vertex, and the smooth normal of each point under them. A skinned mesh
      /// without authored normals keeps the faces each vertex averages in their place, and other meshes keep nothing.
      var cornerNormals: [Float] = []
      var restNormals: [Float] = []
      /// The triangles with neighbors together, for cutting a large mesh into shadow pieces. It is empty for a small one.
      var nearbyFirst: [Int32] = []

      var vertexCount: Int
      {
        corners.count / 2
      }
    }

    var blocks: [UInt64: Block] = [:]

    /// The layout's contents, kept so more can be appended.
    struct Arrays
    {
      var faces: [Int32] = []
      var corners: [Int32] = []
      var uvs: [Float] = []
      var starts: [Int32] = [0]
      var list: [Int32] = []
      /// The authored normals per vertex and the smooth normals per point that they turn against, or zero for the rest.
      var cornerNormals: [Float] = []
      var restNormals: [Float] = []
      /// The vertex each corner draws, across the whole layout.
      var indices: [Int32] = []
      var meshOfPoint: [Int32] = []
      var rest: [Float] = []
      var ranges: [Int32] = []
      var weights: [Float] = []
      /// The three points of each triangle, for the shadow capture.
      var shadow: [Int32] = []
      /// The refined points built from cages on the GPU: each stencil's target, its weight range, and each term's cage
      /// point and weight.
      var stencilTargets: [Int32] = []
      var stencilStarts: [Int32] = [0]
      var stencilIndices: [Int32] = []
      var stencilWeights: [Float] = []
    }

    var arrays = Arrays()
    var shadowPieces = ShadowPieces()
    /// The capture that the layout draws into, and the laid out meshes it leaves undrawn while they're hidden.
    var capture: OpaquePointer?
    var undrawn: Set<UInt64> = []
    var capacities: [GLuint: Int] = [:]
    var pointCount = 0
    var faceCount = 0
    var cornerCount = 0
    var vertexCount = 0

    var jointCount = 0
    var cagePointCount = 0
    var cursor = 0
    /// One world vertex per point, drawn through the triangles' own indices, for the shadows that only need positions.
    public private(set) var shadowCapture: OpaquePointer?
    /// Whether each caster of the last update casts a shadow. A flame moves on every frame but is never drawn into the
    /// shadow maps, so its moves must not redraw them.
    public internal(set) var castsShadow: [Bool] = []
    /// The world bounds of each shown transparent mesh as of the last update, which the glass shadow map fits.
    public internal(set) var glassBounds: [(min: SIMD3<Float>, max: SIMD3<Float>)] = []
    /// The constant color and opacity of each glass mesh, in the same order as their bounds.
    public internal(set) var glassTints: [SIMD4<Float>] = []
    /// How many times each glass mesh was synced, so an edit names its maps afresh while a reload starts from the same
    /// count.
    public internal(set) var glassRevisions: [UInt64] = []
    /// The material constants rows the untextured glass reads, and whether any glass is textured.
    var glassRows: Set<Int> = []
    var hasTexturedGlass = false
    public var hasGlass: Bool
    {
      !glassBounds.isEmpty
    }

    var kernels = Akari.ComputeKernels<Kernel>()
    var buffers = Buffers()

    /// For each prim id, how assembled it is, the center of the triangle it collapses to, and that triangle's size,
    /// which is negative to center on the mesh.
    public var assembly: [Int32: SIMD4<Float>] = [:]
    public var assemblySize: [Int32: Float] = [:]
    /// Each prim's wire spacing in world units. Its mesh draws only the edges between cells that wide.
    public var wireSpacing: [Int32: Float] = [:]
    /// Whether each corner carries the edges that aren't the mesh's own, for a wireframe to leave out. They take the
    /// place of the ones that the wire spacing hides.
    public var keepsEdges = false
    /// Set when the edges or the wire spacing changed, or when a skinned mesh's skin wasn't whole yet, so the next
    /// `needsRebuild` relays out.
    public var relayout = false
    /// The relayouts left for skins that are still arriving, so one that never completes doesn't relay out every frame.
    private var skinRetries = 8
    /// Where the camera is, since the collapsed triangle faces it.
    public var eye = SIMD3<Float>(repeating: 0)
    public var zUp = false
    public var metersPerUnit: Float = 1
    /// How wide a drawn pixel is one unit away from the camera.
    public var pixelSize: Float = 0
    /// Where the camera was when the hair was last turned to it.
    var turnedTo = (eye: SIMD3<Float>(repeating: .nan), pixelSize: Float.nan)
    /// The box around each prim's hair, with the points it was read from.
    var strandBoxes: [UInt64: (revision: UInt64, box: [Float])] = [:]
    /// The vertices hold last frame's positions, which become this frame's previous ones.
    var hasHistory = false
    /// The previous positions already match the current ones.
    var settled = true

    /// The layout's GPU buffers.
    struct Buffers
    {
      var faces: GLuint = 0
      var corners: GLuint = 0
      var uvs: GLuint = 0
      var faceStart: GLuint = 0
      var faceList: GLuint = 0
      var pointMesh: GLuint = 0
      var faceNormals: GLuint = 0
      var pointNormals: GLuint = 0
      var cornerNormals: GLuint = 0
      var restNormals: GLuint = 0
      var points: [GLuint] = []
      var transforms: [GLuint] = []
      /// The GPU skinning buffers: the rest points, each point's influence range, the influences, and this frame's
      /// joint palette.
      var restPoints: GLuint = 0
      var skinRanges: GLuint = 0
      var skinWeights: GLuint = 0
      var palettes: [GLuint] = []
      /// The GPU subdivision buffers: the stencils, which are read only once laid out, and this frame's cage points,
      /// which are ringed.
      var stencilTargets: GLuint = 0
      var stencilStarts: GLuint = 0
      var stencilIndices: GLuint = 0
      var stencilWeights: GLuint = 0
      var cages: [GLuint] = []
      /// The vertex buffer that compute writes, which the capture owns once it is recorded.
      var vertices: GLuint = 0
      /// One world space vertex per point, for the shadows.
      var shadowVertices: GLuint = 0
      /// One uint per draw, nonzero for glass, so the glass maps encode only glass draws. These are ringed.
      var glassDraws: [GLuint] = []
      /// One value per draw, nonzero where its bounds reach into the camera, then one more per draw, nonzero only for
      /// the glass among them. These are ringed apart from the points, since the camera moves on its own.
      var cameraDraws: [GLuint] = []
    }

    /// Which revision of each mesh's points each ring slot holds, and its bounds at that time, so unchanged points
    /// aren't copied or scanned again.
    var written: [UInt64] = []
    var pointBounds: [Float] = []
    /// For each laid out mesh, a hash of everything its vertices are made from, and how many updates in a row it came
    /// out the same.
    var deformKeys: [UInt64] = []
    var unchanged: [Int] = []
    /// Whether each laid out mesh was drawn as nothing in the last update, so its vertices hold no previous positions.
    var collapsed: [Bool] = []
    /// The size of each mesh that is scaled down to almost nothing, before that scale, with the points it was read from.
    var unscaledSizes: [UInt64: (revision: UInt64, size: Float)] = [:]
    /// This frame's glass draw mask. See `Buffers.glassDraws`.
    public internal(set) var glassDraws: GLuint = 0
    /// The world bounds of each recorded draw, with hidden ones placed far outside every view so shadow culling lines
    /// up with the draws, and which draws are glass.
    public internal(set) var drawBounds: [Float] = []
    public internal(set) var glassDrawIndices: [Int] = []
    /// The prim of each recorded draw.
    var drawPrims: [Int32] = []
    /// For each recorded draw, whether its bounds hold everything it draws. It is false while assembling pulls its
    /// vertices toward a triangle outside them.
    var drawBounded: [Bool] = []
    /// The ring slot of `Buffers.cameraDraws` that was written last, and how many draws each slot holds room for.
    var cameraCursor = 0
    var cameraCapacity = 0
    /// Where a draw that shouldn't land in any view is put.
    public static let nowhere: [Float] = [1e30, 1e30, 1e30, 1e30, 1e30, 1e30]

    /// The compute kernels that deform, skin and settle the meshes, and write their vertices.
    enum Kernel: Akari.ComputeKernelName
    {
      case face
      case point
      case emit
      case shadow
      case settle
      case skin
      case subdivide

      static let label = "deform"

      var glsl: String
      {
        switch self
        {
          case .face: faceGLSL
          case .point: pointGLSL
          case .emit: emitGLSL
          case .shadow: shadowGLSL
          case .settle: settleGLSL
          case .skin: skinGLSL
          case .subdivide: subdivideGLSL
        }
      }

      var msl: String
      {
        switch self
        {
          case .face: faceMSL
          case .point: pointMSL
          case .emit: emitMSL
          case .shadow: shadowMSL
          case .settle: settleMSL
          case .skin: skinMSL
          case .subdivide: subdivideMSL
        }
      }

      var threadgroup: SIMD3<Int>
      {
        SIMD3(64, 1, 1)
      }
    }

    public init() {}

    deinit
    {
      if let shadowCapture { labgl.captureDestroy(shadowCapture) }
      releaseBuffers()
      kernels.release()
      shadowPieces.kernels.release()
    }

    /// Whether `meshes` need laying out again, because they are other meshes or their triangles changed.
    public func needsRebuild(_ meshes: [Recorder.RawMesh]) -> Bool
    {
      if relayout { return true }
      var seen = Set<UInt64>(minimumCapacity: meshes.count)
      for i in meshes.indices where seen.insert(meshes[i].key).inserted
      {
        let key = meshes[i].key
        guard
          let old = inputs[key],
          old.flipWinding == meshes[i].flipWinding,
          old.pointCount == meshes[i].points.size(),
          old.skinRevision == meshes[i].skinRevision || isCombed(meshes[i]),
          old.skinInfluencesPerPoint == meshes[i].skinInfluencesPerPoint,
          old.jointCount == meshes[i].skinPalette.count / 12,
          old.cagePointCount == Self.cagePointCount(meshes[i]),
          old.stencilCount == Self.stencilCount(meshes[i]),
          old.shading == Self.shading(meshes[i]),
          old.shares == shares(meshes[i])
        else { return true }
        guard old.topologyRevision != meshes[i].topologyRevision else { continue }

        // A resync can bump the revision with the same triangles, so only a real change relays out.
        guard Pixar.HdAkariSameTopology(old.tris,
                                        meshes[i].tris,
                                        old.uvs,
                                        meshes[i].uvs) else { return true }
        inputs[key]?.topologyRevision = meshes[i].topologyRevision
        if let cached = topologies[key] { topologies[key] = (meshes[i].topologyRevision, cached.topology) }
      }

      return seen.count != inputs.count
    }

    /// Lays `meshes` out and records their draws into `capture`, keeping the place of meshes that are already laid out.
    public func rebuild(_ meshes: [Recorder.RawMesh],
                        into capture: OpaquePointer)
    {
      relayout = false
      guard ensureKernels() else { return }
      self.capture = capture
      undrawn = []
      let order = Dictionary(self.meshes.indices.map { (self.meshes[$0].key, $0) },
                             uniquingKeysWith: { a, _ in a })
      let meshes = Self.unique(meshes).sorted { (order[$0.key] ?? .max) < (order[$1.key] ?? .max) }
      let next = Dictionary(meshes.map { ($0.key, input($0)) }, uniquingKeysWith: { a, _ in a })
      let byKey = Dictionary(meshes.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
      let appending = !self.meshes.isEmpty && inputs.allSatisfy
      { key, old in
        guard let new = next[key], let mesh = byKey[key] else { return false }
        return old.same(as: new) && (blocks[key].map { $0.spacing == spacing(of: mesh) } ?? true)
      }

      if !appending
      {
        releaseBuffers()
        arrays = Arrays()
        self.meshes = []
        let live = Set(meshes.map(\.key))
        topologies = topologies.filter { live.contains($0.key) }
        blocks = blocks.filter { live.contains($0.key) }
      }

      labgl.captureClear(capture)
      if shadowCapture == nil { shadowCapture = labgl.captureCreate() }
      if let shadowCapture { labgl.captureClear(shadowCapture) }
      let start = (faces: arrays.faces.count, corners: arrays.corners.count, uvs: arrays.uvs.count, starts: arrays.starts.count,
                   cornerNormals: arrays.cornerNormals.count, restNormals: arrays.restNormals.count,
                   list: arrays.list.count, points: arrays.meshOfPoint.count, rest: arrays.rest.count, ranges: arrays.ranges.count,
                   weights: arrays.weights.count, stencilTargets: arrays.stencilTargets.count,
                   stencilStarts: arrays.stencilStarts.count, stencilTerms: arrays.stencilIndices.count)
      let laidOut = appending ? Set(inputs.keys) : []
      inputs = next

      var incomplete = false
      for mesh in meshes where !laidOut.contains(mesh.key)
      {
        let count = mesh.points.size()
        let spacing = spacing(of: mesh)
        let shares = self.shares(mesh)
        let block: Block
        if let cached = blocks[mesh.key],
           cached.topologyRevision == mesh.topologyRevision,
           cached.flipWinding == mesh.flipWinding,
           cached.spacing == spacing,
           cached.skinRevision == mesh.skinRevision,
           cached.shading == Self.shading(mesh),
           cached.shares == shares,
           cached.pointCount == count
        {
          block = cached
        }
        else
        {
          let layOut = mesh.strandPoints > 1 ? layOutStrands : layOut
          block = layOut(mesh, spacing, shares)
          blocks[mesh.key] = block
        }

        guard count > 0, block.triCount > 0 else { continue }
        let skinned = Self.isSkinned(mesh)

        // A skin whose palette or weights lag behind its points is laid out unskinned and tried again next frame.
        if mesh.skinInfluencesPerPoint > 0, !skinned, skinRetries > 0 { incomplete = true }
        append(block, mesh, skinned: skinned)
      }

      if incomplete
      {
        relayout = true
        skinRetries -= 1
      }
      else { skinRetries = 8 }
      guard cornerCount > 0 else { return }

      let read = LGL_BUFFER_COMPUTE_READ | LGL_BUFFER_MAP_WRITE
      store(&buffers.faces,
            arrays.faces,
            from: start.faces,
            usage: read)
      store(&buffers.corners,
            arrays.corners,
            from: start.corners,
            usage: read)
      store(&buffers.uvs,
            arrays.uvs,
            from: start.uvs,
            usage: read)
      store(&buffers.cornerNormals,
            arrays.cornerNormals,
            from: start.cornerNormals,
            usage: read)
      store(&buffers.restNormals,
            arrays.restNormals,
            from: start.restNormals,
            usage: read)
      store(&buffers.faceStart,
            arrays.starts,
            from: start.starts,
            usage: read)
      store(&buffers.faceList,
            arrays.list.isEmpty ? [0] : arrays.list,
            from: start.list,
            usage: read)
      store(&buffers.pointMesh,
            arrays.meshOfPoint,
            from: start.points,
            usage: read)
      if jointCount > 0
      {
        store(&buffers.restPoints,
              arrays.rest,
              from: start.rest,
              usage: read)
        store(&buffers.skinRanges,
              arrays.ranges,
              from: start.ranges,
              usage: read)
        store(&buffers.skinWeights,
              arrays.weights.isEmpty ? [0, 0] : arrays.weights,
              from: start.weights,
              usage: read)
        if buffers.palettes.isEmpty { buffers.palettes = [GLuint](repeating: 0, count: Self.ring) }
        for i in buffers.palettes.indices
        {
          reserve(&buffers.palettes[i],
                  bytes: jointCount * 48,
                  usage: read)
        }
      }

      if !arrays.stencilTargets.isEmpty
      {
        store(&buffers.stencilTargets,
              arrays.stencilTargets,
              from: start.stencilTargets,
              usage: read)
        store(&buffers.stencilStarts,
              arrays.stencilStarts,
              from: start.stencilStarts,
              usage: read)
        store(&buffers.stencilIndices,
              arrays.stencilIndices,
              from: start.stencilTerms,
              usage: read)
        store(&buffers.stencilWeights,
              arrays.stencilWeights,
              from: start.stencilTerms,
              usage: read)
        if buffers.cages.isEmpty { buffers.cages = [GLuint](repeating: 0, count: Self.ring) }
        for i in buffers.cages.indices
        {
          reserve(&buffers.cages[i],
                  bytes: cagePointCount * 12,
                  usage: read)
        }
      }

      let scratch = LGL_BUFFER_COMPUTE_READ | LGL_BUFFER_COMPUTE_WRITE
      reserve(&buffers.faceNormals,
              bytes: faceCount * 16,
              usage: scratch)
      reserve(&buffers.pointNormals,
              bytes: pointCount * 16,
              usage: scratch)
      if buffers.points.isEmpty { buffers.points = [GLuint](repeating: 0, count: Self.ring) }
      if buffers.transforms.isEmpty { buffers.transforms = [GLuint](repeating: 0, count: Self.ring) }
      if buffers.glassDraws.isEmpty { buffers.glassDraws = [GLuint](repeating: 0, count: Self.ring) }

      // A relaid out ring holds no mesh's points yet.
      written = []
      deformKeys = []
      turnedTo.pixelSize = .nan
      for i in 0 ..< Self.ring
      {
        reserve(&buffers.glassDraws[i],
                bytes: max(self.meshes.count, 1) * 4,
                usage: read)
        reserve(&buffers.points[i],
                bytes: pointCount * 12,
                usage: read)
        reserve(&buffers.transforms[i],
                bytes: self.meshes.count * Self.xfStride * 4,
                usage: read)
      }

      buffers.vertices = record(into: capture,
                                vertexCount: vertexCount,
                                indices: arrays.indices)
      hasHistory = false
      settled = true
      if let shadowCapture { recordShadow(into: shadowCapture) }
    }

    /// Adds `block` for `mesh` to the end of the layout.
    func append(_ block: Block,
                _ mesh: Recorder.RawMesh,
                skinned: Bool)
    {
      let count = block.pointCount
      let pointBase = Int32(pointCount)
      let faceBase = Int32(faceCount)
      let cornerBase = cornerCount
      let meshIndex = Int32(meshes.count)
      let batches = mesh.strandPoints > 1
        ? StrandBatch.split(count / 2 / mesh.strandPoints, along: mesh.strandPoints)
        : []
      if batches.isEmpty { appendShadow(block, pointBase: pointBase) }
      else
      {
        appendStrandShadows(block,
                            batches: batches,
                            pointBase: pointBase)
      }
      arrays.faces.append(faces: block.faces,
                          raisedBy: pointBase,
                          of: meshIndex)
      arrays.corners.append(corners: block.corners,
                            raisedBy: pointBase,
                            faceBase)
      arrays.uvs.append(contentsOf: block.uvs)

      let vertexBase = vertexCount
      arrays.indices.append(block.indices, raisedBy: Int32(vertexBase))

      if block.cornerNormals.count == block.vertexCount * 4, block.restNormals.count == count * 4
      {
        arrays.cornerNormals += block.cornerNormals
        arrays.restNormals += block.restNormals
      }
      else
      {
        arrays.cornerNormals.append(contentsOf: repeatElement(0, count: block.vertexCount * 4))
        arrays.restNormals.append(contentsOf: repeatElement(0, count: count * 4))
      }

      let listBase = Int32(arrays.list.count)
      arrays.list.append(block.list, raisedBy: faceBase)
      arrays.starts.append(block.starts[1 ... count], raisedBy: listBase)

      if batches.isEmpty { arrays.meshOfPoint.append(contentsOf: repeatElement(meshIndex, count: count)) }
      for (place, batch) in batches.enumerated()
      {
        arrays.meshOfPoint.append(contentsOf: repeatElement(meshIndex + Int32(place),
                                                            count: batch.strands.count * batch.along * 2))
      }

      let joints = mesh.skinPalette.count / 12
      let k = skinned ? mesh.skinInfluencesPerPoint : 0
      if skinned
      {
        arrays.rest += Akari.Geom.flatten(points: mesh.points)
        arrays.ranges.appendPairs(from: SIMD2(Int32(arrays.weights.count / 2), Int32(k)),
                                  by: SIMD2(Int32(k), 0),
                                  count: count)
        arrays.weights.append(influences: mesh.skinInfluences, raisedBy: jointCount)
      }
      else
      {
        arrays.rest.append(contentsOf: repeatElement(0, count: count * 3))
        arrays.ranges.append(contentsOf: repeatElement(0, count: count * 2))
      }

      let cageBase = cagePointCount
      let stencilBase = arrays.stencilTargets.count
      let cageCount = mesh.refinesOnGPU ? appendStencils(mesh, pointBase: pointBase) : 0

      let laidOut = Mesh(key: mesh.key,
                         topologyRevision: mesh.topologyRevision,
                         flipWinding: mesh.flipWinding,
                         pointCount: count,
                         pointBase: Int(pointBase),
                         cornerBase: cornerBase,
                         cornerCount: block.triCount * 3,
                         vertexBase: vertexBase,
                         jointBase: k > 0 ? jointCount : 0,
                         jointCount: k > 0 ? joints : 0,
                         cageBase: cageCount > 0 ? cageBase : 0,
                         cageCount: cageCount,
                         vertexCount: block.vertexCount,
                         stencilBase: stencilBase,
                         stencilRows: arrays.stencilTargets.count - stencilBase)
      meshes += batches.isEmpty ? [laidOut] : batches.map { Self.part(of: laidOut, holding: $0) }
      if k > 0 { jointCount += joints }
      pointCount += count
      faceCount += block.triCount
      cornerCount += block.triCount * 3
      vertexCount += block.vertexCount
    }

    /// Adds a refined mesh's stencils, whose rows write its points from `pointBase` on. Returns its cage point count.
    private func appendStencils(_ mesh: Recorder.RawMesh,
                                pointBase: Int32) -> Int
    {
      let offsets: UnsafePointer<Int32>? = Overlay.cdata(mesh.stencilOffsets)
      let indices: UnsafePointer<Int32>? = Overlay.cdata(mesh.stencilIndices)
      let weights: UnsafePointer<Float>? = Overlay.cdata(mesh.stencilWeights)
      guard let offsets, let indices, let weights else { return 0 }

      let rows = mesh.stencilOffsets.size() - 1
      let terms = mesh.stencilIndices.size()
      let cageBase = Int32(cagePointCount)
      let termBase = Int32(arrays.stencilIndices.count)
      arrays.stencilTargets += (0 ..< Int32(rows)).map { pointBase + $0 }
      arrays.stencilStarts += UnsafeBufferPointer(start: offsets + 1, count: rows).map { termBase + $0 }
      arrays.stencilIndices += UnsafeBufferPointer(start: indices, count: terms).map { cageBase + $0 }
      arrays.stencilWeights += UnsafeBufferPointer(start: weights, count: terms)

      let cageCount = mesh.cagePoints.size()
      cagePointCount += cageCount
      return cageCount
    }

    private static func cagePointCount(_ mesh: Recorder.RawMesh) -> Int
    {
      mesh.refinesOnGPU ? mesh.cagePoints.size() : 0
    }

    private static func stencilCount(_ mesh: Recorder.RawMesh) -> Int
    {
      mesh.refinesOnGPU ? mesh.stencilIndices.size() : 0
    }

    /// Whether corners at one point can share a vertex. A mesh that finds its creases every frame or shades flat needs
    /// a normal per corner, and a styled prim or a wireframe tells its edges apart from each corner.
    private func shares(_ mesh: Recorder.RawMesh) -> Bool
    {
      [
        1,
        3,
        4,
        5,
      ].contains(Self.shading(mesh))
        && assembly[mesh.primId] == nil
        && !keepsEdges
    }

    /// The spacing of a block that keeps the mesh's own edges.
    static let ownEdges: Float = -1

    private func spacing(of mesh: Recorder.RawMesh) -> Float
    {
      keepsEdges ? Self.ownEdges : wireSpacing[mesh.primId] ?? 0
    }

    /// Whether the mesh came with a whole skin, so its points are its rest pose and the GPU bends them.
    static func isSkinned(_ mesh: Recorder.RawMesh) -> Bool
    {
      mesh.skinInfluencesPerPoint > 0
        && mesh.skinPalette.count >= 12
        && mesh.skinInfluences.size() == mesh.points.size() * mesh.skinInfluencesPerPoint
    }

    private func input(_ mesh: Recorder.RawMesh) -> Input
    {
      Input(topologyRevision: mesh.topologyRevision,
            flipWinding: mesh.flipWinding,
            pointCount: mesh.points.size(),
            tris: mesh.tris,
            uvs: mesh.uvs,
            skinRevision: mesh.skinRevision,
            skinInfluences: mesh.skinInfluences,
            skinInfluencesPerPoint: mesh.skinInfluencesPerPoint,
            jointCount: mesh.skinPalette.count / 12,
            cagePointCount: Self.cagePointCount(mesh),
            stencilCount: Self.stencilCount(mesh),
            shading: Self.shading(mesh),
            shares: shares(mesh))
    }

    /// Whether the mesh shades with its own normals, one per triangle corner.
    static func authoredNormals(_ mesh: Recorder.RawMesh) -> Bool
    {
      !mesh.smooth
        && !mesh.normals.empty()
        && mesh.normals.size() == mesh.tris.size() * 3
    }

    /// How the emit kernel shades a mesh, which is kept in its transform slot 38.
    static func shading(_ mesh: Recorder.RawMesh) -> Float
    {
      if mesh.strandPoints > 1 { return 5 }
      if mesh.smooth { return 1 }
      if authoredNormals(mesh) { return 3 }
      if mesh.faceted { return 2 }

      // A skinned mesh creases where its rest pose does, so its creases are found once instead of every frame.
      return isSkinned(mesh) ? 4 : 0
    }

    /// Writes `values` into `buffer` from `start` on. The buffer grows by half again once they no longer fit.
    func store<T>(_ buffer: inout GLuint,
                  _ values: [T],
                  from start: Int,
                  usage: GLuint)
    {
      let size = MemoryLayout<T>.stride
      var from = start
      if buffer == 0 || capacities[buffer, default: 0] < values.count * size
      {
        reserve(&buffer,
                bytes: values.count * size,
                usage: usage)
        from = 0
      }

      guard from < values.count, let p = gl.mapBuffer(buffer) else { return }
      values.withUnsafeBytes
      {
        (p + from * size).copyMemory(from: $0.baseAddress! + from * size,
                                     byteCount: (values.count - from) * size)
      }
      gl.unmapBuffer(buffer)
    }

    /// Makes `buffer` hold at least `bytes`, growing by half again when it has to grow. Its contents are lost.
    private func reserve(_ buffer: inout GLuint,
                         bytes: Int,
                         usage: GLuint)
    {
      if buffer != 0, capacities[buffer, default: 0] >= bytes { return }
      if buffer != 0
      {
        gl.deleteBuffer(buffer)
        capacities[buffer] = nil
      }
      // A buffer's size is a 32 bit number, so past that the meshes go undrawn instead of taking the app down.
      let limit = Int(GLsizei.max)
      guard bytes <= limit
      else
      {
        Akari.Log.error("geometry", "the moving meshes need a \(bytes >> 20) mb buffer, more than one can hold")
        buffer = 0
        return
      }

      let capacity = min(max(bytes + bytes / 2, 16), limit)
      buffer = gl.createBuffer(usage: usage, sizeBytes: GLsizei(capacity))
      capacities[buffer] = capacity
    }
  }
}
