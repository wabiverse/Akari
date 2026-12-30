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

import Foundation
import HdAkari
import OpenUSDKit

/// Cloth and hair on a track.
extension Kraken.Sequencing.Mixer
{
  /// Swings the character's cloth and hair behind a mixed motion. The clips hold no swing of their own, so without this
  /// a robe hangs straight down and the legs step through it. The chains settle in the first pose for a second.
  func swing(_ moments: [Moment],
             at times: [Double],
             on stage: UsdStage) -> [Moment]
  {
    guard let first = moments.first, let chains = chains(on: stage) else { return moments }

    let sim = Kraken.GameRigs.ChainSim(chains,
                                       names: rig.names,
                                       parents: rig.parents,
                                       rest: rig.restJointToParent.map(Pose.joint),
                                       world: rig.skeletonToWorld,
                                       space: Pose.Space(metersPerUnit: UsdGeom.getMetersPerUnit(for: stage),
                                                         zUp: UsdGeom.getUpAxis(for: stage) == .z))
    let rate = stage.GetTimeCodesPerSecond() > 0 ? stage.GetTimeCodesPerSecond() : 24
    let root = rig.parents.firstIndex { $0 < 0 } ?? 0

    func step(_ moment: Moment,
              _ seconds: Double) -> Moment
    {
      var locals = rig.restJointToParent.map(Pose.joint)
      for (joint, pose) in zip(joints, moment.joints)
      {
        locals[joint] = pose
      }
      sim.step(seconds,
               traveling: &locals,
               root: root,
               world: rig.skeletonToWorld)
      return Moment(joints: joints.map { locals[$0] },
                    shapes: moment.shapes)
    }

    for _ in 0 ..< Int(rate.rounded(.up))
    {
      _ = step(first, 1 / rate)
    }

    var last = times[0] - 1
    return zip(moments, times).map
    { moment, time in
      defer { last = time }

      return step(moment, (time - last) / rate)
    }
  }

  private func chains(on stage: UsdStage) -> Pose.Chains?
  {
    let skeleton = stage.GetPrimAtPath(Sdf.Path(rig.skeleton))
    guard skeleton.isValid else { return nil }

    return Pose.chains(skeleton,
                       names: rig.names,
                       parents: rig.parents)
  }

  /// Returns the joints that swing on a character, which are the chains with everything below them.
  static func swinging(_ stage: UsdStage,
                       _ rig: Posing.Rig) -> Set<Int>
  {
    let skeleton = stage.GetPrimAtPath(Sdf.Path(rig.skeleton))
    guard skeleton.isValid,
          let chains = Pose.chains(skeleton,
                                   names: rig.names,
                                   parents: rig.parents)
    else { return [] }

    var joints = Set(chains.roots + chains.strands.map(\.joint))
    for (joint, parent) in rig.parents.enumerated() where joints.contains(parent)
    {
      joints.insert(joint)
    }
    return joints
  }
}
