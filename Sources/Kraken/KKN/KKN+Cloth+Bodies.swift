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
import CxxStdlib
import HdAkari
import HydraKit

extension Kraken.Cloth
{
  /// A mesh in the world that cloth rests on, as triangles.
  struct Body
  {
    var path: String
    var points: [SIMD3<Double>]
    var corners: [Int32]
  }

  /// Reads the meshes at and under some prims, each posed the way its character stands. It runs on the frame queue.
  struct BodyReader
  {
    private struct Rigged
    {
      var rig: Kraken.Posing.Rig
      /// What takes each joint from the bind pose to where it stands.
      var moves: [Matrix]
    }

    private let stage: UsdStage
    private let time: Double
    private let stance: Stance?
    private let garment: String?
    private let meters: Double

    private var xforms: Pixar.UsdGeomXformCache
    private var rigs: [String: Rigged] = [:]
    private var seen: Set<String> = []
    private var bodies: [Body] = []

    /// `garment` is the mesh that drapes, which never rests on itself.
    nonisolated init(_ stage: UsdStage,
                     time: Double,
                     stance: Stance?,
                     garment: String? = nil)
    {
      self.stage = stage
      self.time = time
      self.stance = stance
      self.garment = garment

      meters = Kraken.Cloth.meters(stage)
      xforms = Pixar.UsdGeomXformCache(Pixar.UsdTimeCode(time))
    }

    nonisolated mutating func read(_ paths: [String]) -> [Body]
    {
      for path in paths
      {
        if let prim = Kraken.SceneEdit.prim(stage, path) { look(at: prim) }
      }

      return bodies
    }

    private nonisolated mutating func look(at prim: UsdPrim)
    {
      guard prim.isActive, prim.path.string != garment, !isHidden(prim) else { return }

      if prim.isA(.mesh) { add(prim) }

      for child in prim.children
      {
        look(at: child)
      }
    }

    private nonisolated func isHidden(_ prim: UsdPrim) -> Bool
    {
      guard prim.isA(.imageable) else { return false }

      return Pixar.UsdGeomImageable(prim).ComputeVisibility(Pixar.UsdTimeCode(time)) == Tf.Token("invisible")
    }

    private nonisolated mutating func add(_ prim: UsdPrim)
    {
      let path = prim.path.string
      guard seen.insert(path).inserted else { return }

      let mesh = Kraken.SceneEdit.mesh(prim, time)
      guard mesh.valid else { return }

      let corners = Kraken.Remesh.triangulate(mesh.counts, mesh.indices, mesh.points.count / 3)
      guard !corners.isEmpty else { return }

      let points = posed(prim) ?? placed(prim, triples(mesh.points))
      bodies.append(Body(path: path,
                         points: points,
                         corners: corners))
    }

    // MARK: places

    private nonisolated mutating func placed(_ prim: UsdPrim,
                                             _ points: [SIMD3<Float>]) -> [SIMD3<Double>]
    {
      let toWorld = scaled(xforms.GetLocalToWorldTransform(prim).simd, by: meters)
      return points.map { Kraken.Rigging.place(SIMD3<Double>($0), toWorld) }
    }

    /// Where a mesh that follows a skeleton stands with it, or nil for one that doesn't.
    private nonisolated mutating func posed(_ prim: UsdPrim) -> [SIMD3<Double>]?
    {
      let path = prim.path.string
      guard Kraken.Rigging.isBound(prim),
            let rigged = rigged(path),
            let shape = Kraken.Rigging.shape(stage,
                                             mesh: path,
                                             rig: rigged.rig,
                                             time: time),
            let weights = Kraken.Rigging.weights(prim, names: rigged.rig.names),
            weights.count == shape.points.count
      else { return nil }

      let toWorld = scaled(rigged.rig.skeletonToWorld, by: meters)
      return shape.points.indices.map
      { i in
        let bound = SIMD3<Double>(shape.points[i])
        let stands = skinned(bound, weights.shares(i), rigged.moves)
        return Kraken.Rigging.place(stands, toWorld)
      }
    }

    private nonisolated func skinned(_ point: SIMD3<Double>,
                                     _ shares: [(joint: Int, weight: Float)],
                                     _ moves: [Matrix]) -> SIMD3<Double>
    {
      var sum = SIMD3<Double>.zero
      var total = 0.0

      for share in shares where moves.indices.contains(share.joint)
      {
        let weight = Double(share.weight)
        sum += Kraken.Rigging.place(point, moves[share.joint]) * weight
        total += weight
      }

      return total > 0 ? sum / total : point
    }

    // MARK: characters

    /// What takes the points of a mesh to where they stand in the world, one matrix for each joint that can move them,
    /// or a single one for a mesh that follows no skeleton.
    nonisolated mutating func joints(moving prim: UsdPrim) -> (matrices: [Matrix], rig: Kraken.Posing.Rig?)
    {
      guard Kraken.Rigging.isBound(prim), let rigged = rigged(prim.path.string)
      else
      {
        return ([scaled(xforms.GetLocalToWorldTransform(prim).simd, by: meters)], nil)
      }

      let bind = Kraken.Posing.matrices(prim, Kraken.Rigging.bindName).first ?? Pose.identity
      let toWorld = scaled(rigged.rig.skeletonToWorld, by: meters)
      return (rigged.moves.map { Pose.multiply(Pose.multiply(bind, $0), toWorld) }, rigged.rig)
    }

    private nonisolated mutating func rigged(_ path: String) -> Rigged?
    {
      guard let character = Kraken.Animation.character(stage, at: path) else { return nil }
      if let known = rigs[character.skeleton] { return known }

      guard let rig = Kraken.Posing.rig(stage, character: character) else { return nil }

      let pose = pose(of: rig)
      guard pose.count == rig.skeletonToBind.count else { return nil }

      let moves = zip(rig.skeletonToBind, pose).map { Pose.multiply($0, $1) }
      let rigged = Rigged(rig: rig, moves: moves)
      rigs[character.skeleton] = rigged
      return rigged
    }

    /// The pose set by hand while there is one, else the one its clip has at this time.
    private nonisolated func pose(of rig: Kraken.Posing.Rig) -> [Matrix]
    {
      if let stance, stance.skeleton == rig.skeleton { return stance.jointToSkeleton }

      let clip = Kraken.SceneEdit.prim(stage, rig.animation)
      let jointToParent = clip.map { Kraken.Posing.pose($0, rig: rig, time: time) } ?? rig.restJointToParent
      return Kraken.Posing.forward(rig, jointToParent)
    }
  }
}
