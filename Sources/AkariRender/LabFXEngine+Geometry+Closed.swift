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
import OpenUSDKit

extension Akari.LabFXEngine
{
  /// Returns whether a mesh encloses a solid, which is when every edge joins two faces that run along it in opposite
  /// directions. The answer is kept until the topology changes, so a mesh that only moves is never counted again, and by
  /// content, so neither is one that a game puts away and brings back.
  func isClosed(_ mesh: Akari.Geom.Recorder.RawMesh) -> Bool
  {
    if let known = geometry.meshes[mesh.key], known.topologyRevision == mesh.topologyRevision { return known.closed }
    guard mesh.contentKey != 0 else { return enclosesSolid(mesh) }
    if let known = geometry.closed[mesh.contentKey] { return known }

    let closed = enclosesSolid(mesh)
    geometry.closed[mesh.contentKey] = closed
    return closed
  }

  private func enclosesSolid(_ mesh: Akari.Geom.Recorder.RawMesh) -> Bool
  {
    let count = Int(mesh.points.size())
    let points: UnsafePointer<Pixar.GfVec3f>? = Overlay.cdata(mesh.points)
    let triangles: UnsafePointer<Pixar.GfVec3i>? = Overlay.cdata(mesh.tris)
    guard let points, let triangles else { return false }

    // A vertex is told by its place, since a seam or a hard edge splits it into several points.
    let places = points.withMemoryRebound(to: Float.self, capacity: count * 3)
    { xyz in
      (0 ..< count).map { Self.placeHash(xyz[$0 * 3], xyz[$0 * 3 + 1], xyz[$0 * 3 + 2]) }
    }

    // An edge adds its hash one way and takes it back the other way, so only a closed surface comes out at zero.
    var open: UInt64 = 0
    let corners = Int(mesh.tris.size()) * 3
    return triangles.withMemoryRebound(to: Int32.self, capacity: corners)
    { indices in
      for corner in stride(from: 0,
                           to: corners,
                           by: 3)
      {
        let (a, b, c) = (Int(indices[corner]), Int(indices[corner + 1]), Int(indices[corner + 2]))
        guard a >= 0, b >= 0, c >= 0, a < count, b < count, c < count else { return false }

        open &+= Self.edgeHash(places[a], places[b])
        open &+= Self.edgeHash(places[b], places[c])
        open &+= Self.edgeHash(places[c], places[a])
      }

      return open == 0
    }
  }

  /// Returns a number for a place in space, the same for both zeros.
  private static func placeHash(_ x: Float,
                                _ y: Float,
                                _ z: Float) -> UInt64
  {
    var hash = mixBits(UInt64((x + 0).bitPattern))
    hash = mixBits(hash ^ UInt64((y + 0).bitPattern))
    return mixBits(hash ^ UInt64((z + 0).bitPattern))
  }

  /// Returns a number for an edge that cancels against the same edge run the other way.
  private static func edgeHash(_ from: UInt64,
                               _ to: UInt64) -> UInt64
  {
    mixBits(from &+ (to << 1 | to >> 63)) &- mixBits(to &+ (from << 1 | from >> 63))
  }

  /// Spreads every bit of a number over all the others.
  private static func mixBits(_ value: UInt64) -> UInt64
  {
    var bits = value &+ 0x9E37_79B9_7F4A_7C15
    bits = (bits ^ (bits >> 30)) &* 0xBF58_476D_1CE4_E5B9
    bits = (bits ^ (bits >> 27)) &* 0x94D0_49BB_1331_11EB
    return bits ^ (bits >> 31)
  }
}
