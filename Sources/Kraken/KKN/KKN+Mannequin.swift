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
import LabAvatar

extension Kraken
{
  /// The body that captured motion comes in with. Capture files hold only a skeleton, so the bundled mannequin acts the
  /// motion out instead. It keeps its own shape and bones, and turns each of them the way the actor turned theirs.
  enum Mannequin
  {
    typealias Pose = Kraken.GameStage
    typealias Scene = GltfImport.Scene
    typealias Track = GltfImport.Track

    /// The turns and places of an actor's joints, with every frame of a joint in a row.
    struct Motion
    {
      var parents: [Int]
      /// Where each joint stands at rest.
      var places: [SIMD3<Double>]
      /// The turn of each joint from its parent, from a rest pose where nothing is turned.
      var turns: [[SIMD4<Double>]]
      /// Where the hips are.
      var hips: [SIMD3<Double>]
      var times: [Double]
    }

    /// The mannequin's own joints and the part of the body that each one stands for.
    private nonisolated static let joints: [(name: String, part: Humanoid)] = [
      ("DEF_hips", .hips),
      ("DEF_spine_001", .spine),
      ("DEF_spine_002", .chest),
      ("DEF_spine_003", .upperChest),
      ("DEF_neck", .neck),
      ("DEF_head", .head),
      ("DEF_shoulder_L", .leftShoulder),
      ("DEF_upper_arm_L", .leftUpperArm),
      ("DEF_forearm_L", .leftLowerArm),
      ("DEF_hand_L", .leftHand),
      ("DEF_shoulder_R", .rightShoulder),
      ("DEF_upper_arm_R", .rightUpperArm),
      ("DEF_forearm_R", .rightLowerArm),
      ("DEF_hand_R", .rightHand),
      ("DEF_thigh_L", .leftUpperLeg),
      ("DEF_shin_L", .leftLowerLeg),
      ("DEF_foot_L", .leftFoot),
      ("DEF_toe_L", .leftToes),
      ("DEF_thigh_R", .rightUpperLeg),
      ("DEF_shin_R", .rightLowerLeg),
      ("DEF_foot_R", .rightFoot),
      ("DEF_toe_R", .rightToes),
    ]

    /// The limbs that can hang differently at rest in a file, and the part each one points to.
    private nonisolated static let limbs: [(part: Humanoid, end: Humanoid)] = [
      (.leftUpperArm, .leftLowerArm),
      (.leftLowerArm, .leftHand),
      (.rightUpperArm, .rightLowerArm),
      (.rightLowerArm, .rightHand),
      (.leftUpperLeg, .leftLowerLeg),
      (.leftLowerLeg, .leftFoot),
      (.rightUpperLeg, .rightLowerLeg),
      (.rightLowerLeg, .rightFoot),
    ]

    private nonisolated static let needed: [Humanoid] = [
      .hips,
      .head,
    ] + limbs.flatMap
    {
      [
        $0.part,
        $0.end,
      ]
    }

    /// Returns the mannequin with one clip of the actor's motion, or nil when the actor isn't a whole person.
    nonisolated static func acting(_ motion: Motion,
                                   names: [String],
                                   clip: String) -> Scene?
    {
      guard let file = Lib.StageManager.libraryHome?
        .appendingPathComponent("AssetLibrary/Characters/Mannequin.glb"),
        var body = try? GltfImport.read(file),
        let skeleton = body.skeleton
      else { return nil }

      var actor: [Humanoid: Int] = [:]
      for (joint, part) in Humanoid.named(names, parents: motion.parents)
      {
        actor[part] = min(actor[part] ?? joint, joint)
      }

      var own: [Humanoid: Int] = [:]
      let ends = skeleton.names.map { $0.split(separator: "/").last.map(String.init) ?? $0 }
      for (name, part) in joints
      {
        own[part] = ends.firstIndex(of: name)
      }
      guard needed.allSatisfy({ actor[$0] != nil && own[$0] != nil }) else { return nil }

      // MARK: rest

      // Every node's turn and place in the world, from the top of the tree down.
      let order = body.nodes.indices.sorted { depth($0, body.parents) < depth($1, body.parents) }
      var rest = [SIMD4<Double>](repeating: SIMD4(0, 0, 0, 1), count: body.nodes.count)
      for node in order
      {
        let above = body.parents[node]
        let turn = body.nodes[node].rotation
        rest[node] = Pose.normalized(above < 0 ? turn : Posing.multiply(rest[above], turn))
      }
      let stood = skeleton.bind.map { Pose.row($0, 3) }

      // An actor whose arms or legs hang another way at rest has that difference taken out.
      var hang: [Humanoid: SIMD4<Double>] = [:]
      for (part, end) in limbs
      {
        hang[part] = Posing.between(stood[own[end]!] - stood[own[part]!],
                                    motion.places[actor[end]!] - motion.places[actor[part]!])
      }
      hang[.leftHand] = hang[.leftLowerArm]
      hang[.rightHand] = hang[.rightLowerArm]

      // MARK: motion

      var parts: [Int: (joint: Int, turn: SIMD4<Double>)] = [:]
      for (part, joint) in own
      {
        guard let from = actor[part] else { continue }

        let node = skeleton.nodes[joint]
        parts[node] = (from, Posing.multiply(hang[part] ?? SIMD4(0, 0, 0, 1), rest[node]))
      }

      // Steps are as long for the mannequin's legs as they were for the actor's.
      let hips = skeleton.nodes[own[.hips]!]
      let start = motion.places[actor[.hips]!]
      let home = stood[own[.hips]!]
      guard start.y > 1e-3 else { return nil }

      let size = home.y / start.y
      let above = body.parents[hips]
      let frame = above < 0 ? nil : body.world(above, body.nodes)
      let actors = motion.parents.indices.sorted { depth($0, motion.parents) < depth($1, motion.parents) }

      var turns: [Int: [Double]] = [:]
      var places: [Double] = []
      var world = rest
      var acted = [SIMD4<Double>](repeating: SIMD4(0, 0, 0, 1), count: motion.parents.count)
      for i in motion.times.indices
      {
        for joint in actors
        {
          let up = motion.parents[joint]
          let turn = motion.turns[joint][i]
          acted[joint] = up < 0 ? turn : Posing.multiply(acted[up], turn)
        }

        for node in order
        {
          let up = body.parents[node]
          let parent = up < 0 ? SIMD4(0, 0, 0, 1) : world[up]
          guard let part = parts[node]
          else
          {
            world[node] = Posing.multiply(parent, body.nodes[node].rotation)
            continue
          }

          world[node] = Pose.normalized(Posing.multiply(acted[part.joint], part.turn))
          let local = Pose.normalized(Posing.multiply(Posing.conjugate(parent), world[node]))
          turns[node, default: []] += [
            local.x,
            local.y,
            local.z,
            local.w,
          ]
        }

        var place = home + (motion.hips[i] - start) * size
        if let frame
        {
          // Into the space of the node the hips hang from.
          let away = place - Pose.row(frame, 3)
          place = SIMD3()
          for axis in 0 ..< 3
          {
            let row = Pose.row(frame, axis)
            place[axis] = Akari.Math.dot(away, row) / max(Akari.Math.dot(row, row), 1e-12)
          }
        }
        places += [
          place.x,
          place.y,
          place.z,
        ]
      }

      var tracks = turns.sorted { $0.key < $1.key }.map
      { node, values in
        Track(node: node,
              channel: .rotation,
              times: motion.times,
              values: values,
              interpolation: "LINEAR")
      }
      tracks.append(Track(node: hips,
                          channel: .translation,
                          times: motion.times,
                          values: places,
                          interpolation: "LINEAR"))
      body.clips = [
        GltfImport.Clip(name: clip,
                        seconds: motion.times.last ?? 0,
                        tracks: tracks),
      ]
      return body
    }

    private nonisolated static func depth(_ node: Int,
                                          _ parents: [Int]) -> Int
    {
      var at = parents[node]
      var out = 0
      while at >= 0
      {
        out += 1
        at = parents[at]
      }
      return out
    }
  }
}
