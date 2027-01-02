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
import HdAkari
import HydraKit
import LabGL

extension Akari.Geom.Deformer
{
  /// A part of the strands of one hair prim, which is drawn by itself so that it can be left out from afar.
  ///
  /// The strands come in an order that spreads any first part of them over the whole head, so the parts after it can go
  /// without leaving a bald spot.
  struct StrandBatch
  {
    /// How many points each strand has along it.
    var along: Int
    /// Which strands these are.
    var strands: Range<Int>
    /// How many strands the prim has.
    var total: Int

    /// Where its first strand comes among all of them, from 0 to 1.
    var firstRank: Float
    {
      Float(strands.lowerBound) / Float(total)
    }

    /// Each part holds about this share of the strands that it and the parts before it hold together.
    private static let step: Float = 0.7071068
    private static let fewest = 64

    static func split(_ total: Int,
                      along: Int) -> [StrandBatch]
    {
      var batches: [StrandBatch] = []
      var end = total
      while end > 0
      {
        let start = end <= fewest ? 0 : Int(Float(end) * step)
        batches.append(StrandBatch(along: along,
                                   strands: start ..< end,
                                   total: total))
        end = start
      }

      return batches.reversed()
    }
  }

  /// How much of a prim's hair is drawn.
  struct StrandShare
  {
    /// The share of its strands, from 0 to 1.
    var kept: Float
    /// How much wider each of them is drawn, so that together they cover as much as all of them would.
    var widening: Float

    static let all = StrandShare(kept: 1, widening: 1)

    /// The last strands shrink away over this much more of them instead of popping out.
    static let fade: Float = 0.15

    /// Whether any strand from `rank` on is drawn.
    func reaches(_ rank: Float) -> Bool
    {
      rank < kept * (1 + Self.fade)
    }
  }

  /// How wide a strand is drawn at least, in pixels, and the fewest strands that still look like hair. A strand thinner
  /// than a pixel falls between them as it moves, which breaks hair up into grain. A wider one looks like a tube.
  private static let strandPixels: Float = 0.6
  private static let fewestStrands: Float = 300
  /// How much more the strands left from afar cover than all of them would, which closes the gaps that would show
  /// between them as specks. More strands do that, never wider ones.
  private static let cover: Float = 2.5

  /// Returns how much of a prim's hair to draw for its size on screen.
  func strandShare(_ mesh: Akari.Geom.Recorder.RawMesh) -> StrandShare
  {
    let strands = mesh.points.size() / 2 / max(mesh.strandPoints, 1)
    guard pixelSize > 0, strands > 0 else { return .all }

    let scale = Akari.LabFXEngine.maxScale(mesh.worldMatrix, 0)
    let bounds = Self.placed(strandBounds(mesh), by: mesh.worldMatrix)
    let nearest = pointwiseMin(pointwiseMax(eye, bounds.min), bounds.max)
    let pixel = pixelSize * max(Akari.Math.length(eye - nearest), 1e-4)

    // Strands that are thinner than a pixel are all drawn as wide as one, and only as many of them as it takes to cover.
    let widening = max(pixel * Self.strandPixels / max(mesh.strandWidth * scale, 1e-9), 1)
    let wanted = widening > 1 ? Self.cover / widening : 1
    return StrandShare(kept: min(max(wanted, Self.fewestStrands / Float(strands)), 1),
                       widening: widening)
  }

  /// The corners of the box around a prim's hair, in its own space.
  private func strandBounds(_ mesh: Akari.Geom.Recorder.RawMesh) -> [Float]
  {
    if mesh.skinBounds.count == 6 { return mesh.skinBounds }
    if let known = strandBoxes[mesh.key], known.revision == mesh.dataRevision { return known.box }

    var box = [Float](repeating: 0, count: 6)
    box.withUnsafeMutableBufferPointer { Pixar.HdAkariPointsBounds(mesh.points, $0.baseAddress!) }
    strandBoxes[mesh.key] = (mesh.dataRevision, box)
    return box
  }

  /// Returns the box around another box, given as its two corners, once `matrix` has placed it in the world.
  static func placed(_ box: [Float],
                     by matrix: [Float]) -> (min: SIMD3<Float>, max: SIMD3<Float>)
  {
    let columns = [
      SIMD3(matrix[0], matrix[1], matrix[2]),
      SIMD3(matrix[4], matrix[5], matrix[6]),
      SIMD3(matrix[8], matrix[9], matrix[10]),
    ]
    var low = SIMD3(matrix[12], matrix[13], matrix[14])
    var high = low
    for axis in 0 ..< 3
    {
      let a = columns[axis] * box[axis]
      let b = columns[axis] * box[axis + 3]
      low += pointwiseMin(a, b)
      high += pointwiseMax(a, b)
    }

    return (low, high)
  }

  /// Whether some hair was last turned to another place than where the camera is now.
  var hasTurned: Bool
  {
    meshes.contains { $0.strands != nil } && (eye != turnedTo.eye || pixelSize != turnedTo.pixelSize)
  }

  /// Whether a mesh is skinned hair that is laid out, which combing leaves as it is but for where its points rest.
  func isCombed(_ mesh: Akari.Geom.Recorder.RawMesh) -> Bool
  {
    mesh.strandPoints > 1
      && Self.isSkinned(mesh)
      && meshes.contains { $0.key == mesh.key && $0.jointCount > 0 }
  }

  /// Takes over where skinned hair rests now and the joints it follows, without laying anything out again.
  func followComb(_ meshes: [Akari.Geom.Recorder.RawMesh])
  {
    var hasMoved = false
    var hasNewJoints = false
    for mesh in meshes
    {
      guard let old = inputs[mesh.key],
            old.skinRevision != mesh.skinRevision,
            let laidOut = self.meshes.first(where: { $0.key == mesh.key })
      else { continue }

      let points = Akari.Geom.flatten(points: mesh.points)
      let start = laidOut.pointBase * 3
      arrays.rest.replaceSubrange(start ..< start + points.count, with: points)
      hasMoved = true

      let before: UnsafePointer<Pixar.GfVec2f>? = Overlay.cdata(old.skinInfluences)
      let now: UnsafePointer<Pixar.GfVec2f>? = Overlay.cdata(mesh.skinInfluences)
      if before != now
      {
        var weights: [Float] = []
        weights.append(influences: mesh.skinInfluences, raisedBy: laidOut.jointBase)
        let first = Int(arrays.ranges[laidOut.pointBase * 2]) * 2
        arrays.weights.replaceSubrange(first ..< first + weights.count, with: weights)
        hasNewJoints = true
      }

      inputs[mesh.key]?.skinRevision = mesh.skinRevision
      inputs[mesh.key]?.skinInfluences = mesh.skinInfluences
      blocks[mesh.key]?.skinRevision = mesh.skinRevision
    }

    // The frames still being drawn read the old buffers, so the new numbers go into buffers of their own.
    if hasMoved { replace(&buffers.restPoints, with: arrays.rest) }
    if hasNewJoints { replace(&buffers.skinWeights, with: arrays.weights) }
  }

  private func replace(_ buffer: inout GLuint,
                       with values: [Float])
  {
    capacities[buffer] = nil
    gl.deleteBuffer(buffer)
    buffer = 0
    store(&buffer,
          values,
          from: 0,
          usage: LGL_BUFFER_COMPUTE_READ | LGL_BUFFER_MAP_WRITE)
  }

  /// Lays hair out with one vertex for each of its points.
  func layOutStrands(_ mesh: Akari.Geom.Recorder.RawMesh,
                     spacing: Float,
                     shares: Bool) -> Block
  {
    let count = mesh.points.size()
    let triangles = Akari.Geom.flatten(points: Pixar.VtVec3fArray(),
                                       tris: mesh.tris,
                                       uvs: Pixar.VtVec2fArray()).tris
    let triangleCount = triangles.count / 3
    let faces = [Int32](unsafeUninitializedCapacity: triangleCount * 4)
    { faces, used in
      triangles.withUnsafeBufferPointer
      { corners in
        for triangle in 0 ..< triangleCount
        {
          for corner in 0 ..< 3
          {
            faces[triangle * 4 + corner] = corners[triangle * 3 + corner]
          }
          faces[triangle * 4 + 3] = 0
        }
      }
      used = triangleCount * 4
    }

    var pointsByThemselves: [Int32] = []
    pointsByThemselves.appendPairs(from: .zero,
                                   by: SIMD2(1, 0),
                                   count: count)
    return Block(topologyRevision: mesh.topologyRevision,
                 flipWinding: mesh.flipWinding,
                 spacing: spacing,
                 skinRevision: mesh.skinRevision,
                 shading: Self.shading(mesh),
                 shares: shares,
                 pointCount: count,
                 triCount: triangles.count / 3,
                 faces: faces,
                 corners: pointsByThemselves,
                 uvs: strandUvs(mesh),
                 indices: triangles,
                 starts: [Int32](repeating: 0, count: count + 1),
                 list: [])
  }

  /// The uv of each point, which an untextured material keeps its color in.
  private func strandUvs(_ mesh: Akari.Geom.Recorder.RawMesh) -> [Float]
  {
    let count = mesh.points.size()
    let given: UnsafePointer<Pixar.GfVec2f>? = Overlay.cdata(mesh.uvs)
    guard let given, mesh.uvs.size() > 0 else { return [Float](repeating: 0, count: count * 2) }
    guard mesh.uvs.size() == count
    else
    {
      let uv = given.pointee
      return [SIMD2<Float>](repeating: SIMD2(uv[0], uv[1]), count: count).withUnsafeBytes
      {
        Array($0.bindMemory(to: Float.self))
      }
    }

    return given.withMemoryRebound(to: Float.self, capacity: count * 2)
    {
      Array(UnsafeBufferPointer(start: $0, count: count * 2))
    }
  }

  /// Adds the shadow triangles of each batch of hair, whose points start at `pointBase`.
  func appendStrandShadows(_ block: Block,
                           batches: [StrandBatch],
                           pointBase: Int32)
  {
    let firstCorner = arrays.shadow.count
    let firstPoint = shadowPieces.points.count
    arrays.shadow.append(block.indices, raisedBy: pointBase)
    shadowPieces.points += pointBase ..< pointBase + Int32(block.pointCount)

    for batch in batches
    {
      let corners = (batch.along - 1) * 6
      let points = batch.along * 2
      let from = batch.strands.lowerBound
      let to = batch.strands.upperBound
      shadowPieces.ofMesh.append([
        ShadowPieces.Piece(corners: firstCorner + from * corners ..< firstCorner + to * corners,
                           points: firstPoint + from * points ..< firstPoint + to * points),
      ])
    }
  }

  /// Returns the part of a laid out prim's hair that one batch draws.
  static func part(of hair: Mesh,
                   holding batch: StrandBatch) -> Mesh
  {
    let points = batch.along * 2
    let corners = (batch.along - 1) * 6
    var part = hair
    part.strands = batch
    part.pointBase += batch.strands.lowerBound * points
    part.pointCount = batch.strands.count * points
    part.vertexBase += batch.strands.lowerBound * points
    part.vertexCount = part.pointCount
    part.cornerBase += batch.strands.lowerBound * corners
    part.cornerCount = batch.strands.count * corners
    return part
  }

  /// Fills in the slots of a transform row that only hair reads.
  func writeStrands(_ batch: StrandBatch,
                    of part: Mesh,
                    share: StrandShare,
                    into xf: UnsafeMutablePointer<Float>)
  {
    xf[27] = Float(batch.along)
    xf[28] = Float(part.pointBase)
    xf[29] = batch.firstRank
    xf[30] = 1 / Float(batch.total)
    xf[35] = share.kept
    xf[36] = share.widening
  }

  /// Reads the point that a vertex belongs to and the ones before and after it on its strand, all in world space, and
  /// how wide the strand is there.
  private static let strandPlaceBody = """
      #define PLACED(i) VEC3(dot(VEC4(xf[base], xf[base + 4], xf[base + 8], xf[base + 12]), POINT(i)), \\
                             dot(VEC4(xf[base + 1], xf[base + 5], xf[base + 9], xf[base + 13]), POINT(i)), \\
                             dot(VEC4(xf[base + 2], xf[base + 6], xf[base + 10], xf[base + 14]), POINT(i)))
      #define POINT(i) VEC4(points[(i) * 3], points[(i) * 3 + 1], points[(i) * 3 + 2], 1.0)
      int along = int(xf[base + 27]);
      int own = p - int(xf[base + 28]);
      int at = (own / 2) % along;
      int strand = own / 2 / along;
      int middle = p - (own & 1);
      VEC3 here = PLACED(middle);
      VEC3 before = at > 0 ? PLACED(middle - 2) : here;
      VEC3 after = at < along - 1 ? PLACED(middle + 2) : here;
      VEC3 grows = after - before;
      float grown = length(grows);
      grows = grown > 1e-9 ? grows / grown : VEC3(0.0, 1.0, 0.0);

      VEC3 outward = PLACED(middle + 1) - here;
      float thick = length(outward);
      outward -= grows * dot(outward, grows);
      float stands = length(outward);
      outward = stands > 1e-9 ? outward / stands : VEC3(0.0, 1.0, 0.0);

      float kept = xf[base + 35];
      float rank = xf[base + 29] + xf[base + 30] * float(strand);
      thick *= xf[base + 36] * clamp((kept * \(1 + StrandShare.fade) - rank) / (kept * \(StrandShare.fade)), 0.0, 1.0);
    """

  /// Turns a strand's pair of points to the camera.
  static let strandBody = """
      if (xf[base + 38] > 4.5)
      {
        \(strandPlaceBody)
        VEC3 toEye = VEC3(xf[base + 32], xf[base + 33], xf[base + 34]) - here;
        VEC3 across = cross(grows, toEye);
        float turned = length(across);
        across = turned > 1e-9 ? across / turned : outward;
        VEC3 wp = here + across * ((own & 1) == 0 ? -thick : thick);

        // Toward the silhouette the hair's own side turns away from the camera, so it leans back toward it.
        VEC3 facing = normalize(cross(across, grows));
        facing = dot(facing, toEye) < 0.0 ? -facing : facing;
        VEC3 n = normalize(outward + facing * 0.5);

        bool hides = xf[base + 37] > 0.75;
        if (hides) wp = VEC3(0.0);
        int o = int(gid) * 18;
        VEC3 prev = PARAMS.y != 0 && xf[base + 37] < 0.25 ? VEC3(out_verts[o], out_verts[o + 1], out_verts[o + 2]) : wp;
        out_verts[o] = wp.x;
        out_verts[o + 1] = wp.y;
        out_verts[o + 2] = wp.z;
        out_verts[o + 3] = 1.0;
        out_verts[o + 4] = xf[base + 25];
        out_verts[o + 5] = prev.x;
        out_verts[o + 6] = prev.y;
        out_verts[o + 7] = prev.z;
        out_verts[o + 8] = uvs[gid].x;
        out_verts[o + 9] = uvs[gid].y;
        out_verts[o + 10] = n.x;
        out_verts[o + 11] = n.y;
        out_verts[o + 12] = n.z;
        out_verts[o + 13] = 0.0;
        out_verts[o + 14] = 0.0;
        out_verts[o + 15] = grows.x;
        out_verts[o + 16] = grows.y;
        out_verts[o + 17] = grows.z;
        return;
      }
    """

  /// Widens a strand for the shadows, every other one along the head and the rest away from it, so light from any side
  /// meets them.
  static let strandShadowBody = """
      if (xf[base + 38] > 4.5)
      {
        \(strandPlaceBody)
        VEC3 across = (strand & 1) == 0 ? outward : cross(grows, outward);
        VEC3 wp = here + across * ((own & 1) == 0 ? -thick : thick);
        if (xf[base + 37] > 0.75) wp = VEC3(0.0);
        int o = p * 18;
        out_verts[o] = wp.x;
        out_verts[o + 1] = wp.y;
        out_verts[o + 2] = wp.z;
        out_verts[o + 3] = 1.0;
        out_verts[o + 4] = xf[base + 25];
        for (int k = 5; k < 18; ++k) out_verts[o + k] = 0.0;
        out_verts[o + 7] = 1.0;
        return;
      }
    """
}
