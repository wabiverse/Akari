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

import CxxStdlib
import Foundation
import HdAkari
import HydraKit

extension Kraken.SceneEdit
{
  /// One joint of an armature that the add menu makes, with its full path and where it stands in meters. The armature
  /// is z up and faces -y with its left side toward +x, the way a character faces the front view.
  private struct ArmatureJoint
  {
    let path: String
    let at: SIMD3<Float>
  }

  /// A bone a meter long standing up from the origin, with a joint at its head and one at its tail.
  private static let singleBone: [ArmatureJoint] = [
    ArmatureJoint(path: "Bone", at: SIMD3(0, 0, 0)),
    ArmatureJoint(path: "Bone/Tip", at: SIMD3(0, 0, 1)),
  ]

  /// A person 1.8 meters tall in a t pose, with joints named the way most rigs and retargeting tools name them. The
  /// knees lean slightly forward and the elbows slightly back, so a leg or an arm that the ik pulls bends the way a
  /// body bends.
  private static let humanBones: [ArmatureJoint] =
  {
    let spine = "Hips/Spine/Spine1/Spine2"
    var joints: [ArmatureJoint] = [
      ArmatureJoint(path: "Hips", at: SIMD3(0, 0, 1.0)),
      ArmatureJoint(path: "Hips/Spine", at: SIMD3(0, 0.01, 1.1)),
      ArmatureJoint(path: "Hips/Spine/Spine1", at: SIMD3(0, 0.01, 1.22)),
      ArmatureJoint(path: spine, at: SIMD3(0, 0, 1.34)),
      ArmatureJoint(path: spine + "/Neck", at: SIMD3(0, 0.01, 1.5)),
      ArmatureJoint(path: spine + "/Neck/Head", at: SIMD3(0, 0, 1.6)),
      ArmatureJoint(path: spine + "/Neck/Head/HeadTop_End", at: SIMD3(0, 0, 1.8)),
    ]

    for (side, x) in [
      ("Left", Float(1)),
      ("Right", Float(-1)),
    ]
    {
      let shoulder = spine + "/\(side)Shoulder"
      let arm = shoulder + "/\(side)Arm"
      let forearm = arm + "/\(side)ForeArm"
      let hand = forearm + "/\(side)Hand"
      let upLeg = "Hips/\(side)UpLeg"
      let leg = upLeg + "/\(side)Leg"
      let foot = leg + "/\(side)Foot"
      let toe = foot + "/\(side)ToeBase"
      joints += [
        ArmatureJoint(path: shoulder, at: SIMD3(0.05 * x, 0, 1.44)),
        ArmatureJoint(path: arm, at: SIMD3(0.18 * x, 0.01, 1.44)),
        ArmatureJoint(path: forearm, at: SIMD3(0.46 * x, 0.03, 1.44)),
        ArmatureJoint(path: hand, at: SIMD3(0.72 * x, 0, 1.44)),
        ArmatureJoint(path: hand + "/\(side)HandFingers_End", at: SIMD3(0.88 * x, 0, 1.44)),
        ArmatureJoint(path: upLeg, at: SIMD3(0.1 * x, 0, 0.96)),
        ArmatureJoint(path: leg, at: SIMD3(0.1 * x, -0.03, 0.52)),
        ArmatureJoint(path: foot, at: SIMD3(0.1 * x, 0.02, 0.09)),
        ArmatureJoint(path: toe, at: SIMD3(0.1 * x, -0.11, 0.02)),
        ArmatureJoint(path: toe + "/\(side)Toe_End", at: SIMD3(0.1 * x, -0.2, 0.02)),
      ]
    }
    return joints
  }()

  /// Defines a skel root at `path` holding a skeleton, either one bone or a whole person, in the stage's units and up
  /// axis. It skins nothing yet, so it poses as soon as it lands, and meshes can be bound to it later.
  nonisolated static func armature(_ stage: UsdStage,
                                   at path: Pixar.SdfPath,
                                   human: Bool,
                                   length: Float? = nil,
                                   unit: Float,
                                   yUp: Bool) -> UsdPrim
  {
    let root = stage.DefinePrim(path, Tf.Token("SkelRoot"))
    let skeleton = stage.DefinePrim(path.AppendChild(Tf.Token("Skeleton")), Tf.Token("Skeleton"))

    let joints = human ? humanBones : singleBone
    var index: [String: Int] = [:]
    for (i, joint) in joints.enumerated()
    {
      index[joint.path] = i
    }

    // Where each joint stands in the skeleton and in its parent, which gives the line its bone draws along.
    let scale = human ? unit : length ?? unit
    let placed = joints.map { toStage($0.at, unit: scale, yUp: yUp) }
    var rest: [Double] = []
    var bind: [Double] = []
    for (i, joint) in joints.enumerated()
    {
      let parent = joint.path.lastIndex(of: "/").flatMap { index[String(joint.path[..<$0])] }
      let local = parent.map { placed[i] - placed[$0] } ?? placed[i]
      rest += [
        Double(local.x),
        Double(local.y),
        Double(local.z),
      ]
      bind += [
        Double(placed[i].x),
        Double(placed[i].y),
        Double(placed[i].z),
      ]
    }

    _ = Pixar.HdAkariDefineSkeleton(skeleton,
                                    Kraken.Posing.vector(joints.map(\.path)),
                                    Kraken.Posing.doubles(rest),
                                    Kraken.Posing.doubles(bind))
    return root
  }
}
