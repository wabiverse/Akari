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

extension Kraken
{
  /// Reads bvh files, which hold motion captured from an actor as a skeleton and one clip. They come in as a character
  /// played by a plain mannequin, whose motion can be fitted to any other.
  enum BvhImport
  {
    typealias Pose = Kraken.GameStage
    typealias Failure = MeshImport.Failure
    typealias Scene = GltfImport.Scene
    typealias Track = GltfImport.Track

    nonisolated static let extensions: Set<String> = ["bvh"]

    /// The meters in one unit of a file, which are centimeters by custom.
    private nonisolated static let unit = 0.01

    /// One number of a frame, and what it moves.
    private struct Channel
    {
      var joint: Int
      var axis: Int
      var turns: Bool
    }

    /// Reads a file as a character with one clip that is named after it.
    nonisolated static func read(_ url: URL) throws -> Scene
    {
      let text = try String(contentsOf: url, encoding: .utf8)
      let broken = Failure(description: "\(url.lastPathComponent) isn't a bvh file Kraken can read")
      guard let split = text.range(of: "MOTION") else { throw broken }

      // MARK: skeleton

      var names: [String] = []
      var parents: [Int] = []
      var offsets: [SIMD3<Double>] = []
      var channels: [Channel] = []
      var open: [Int] = []
      var tips: [(joint: Int, offset: SIMD3<Double>)] = []
      var inTip = false
      let words = text[..<split.lowerBound].split(whereSeparator: \.isWhitespace)
      var at = 0
      func next() throws -> Substring
      {
        guard at < words.count else { throw broken }

        at += 1
        return words[at - 1]
      }
      func number() throws -> Double
      {
        guard let value = try Double(next()), value.isFinite else { throw broken }

        return value
      }
      while at < words.count
      {
        switch try next()
        {
          case "ROOT",
               "JOINT":
            try names.append(String(next()))
            parents.append(open.last ?? -1)
            offsets.append(SIMD3())
          case "End":
            _ = try next()
            inTip = true
          case "{":
            open.append(inTip ? open.last ?? -1 : names.count - 1)
          case "}":
            guard !open.isEmpty else { throw broken }

            open.removeLast()
            inTip = false
          case "OFFSET":
            let offset = try SIMD3(number(), number(), number()) * unit
            guard let joint = open.last, joint >= 0 else { throw broken }

            if inTip { tips.append((joint, offset)) } else { offsets[joint] = offset }
          case "CHANNELS":
            guard let joint = open.last, joint >= 0, let count = try Int(next()), 0 ... 6 ~= count else { throw broken }

            for _ in 0 ..< count
            {
              let name = try next()
              guard let axis = [
                "X",
                "Y",
                "Z",
              ].firstIndex(of: String(name.prefix(1))) else { throw broken }

              channels.append(Channel(joint: joint,
                                      axis: axis,
                                      turns: name.hasSuffix("rotation")))
            }
          default: break
        }
      }
      guard !names.isEmpty, !channels.isEmpty else { throw broken }

      // At rest the actor stands on the floor, which no file says outright.
      var placed: [SIMD3<Double>] = []
      for joint in names.indices
      {
        placed.append((parents[joint] < 0 ? SIMD3() : placed[parents[joint]]) + offsets[joint])
      }
      let lowest = (placed.map(\.y) + tips.map { placed[$0.joint].y + $0.offset.y }).min() ?? 0
      for joint in names.indices where parents[joint] < 0
      {
        offsets[joint].y -= lowest
      }

      // MARK: motion

      var lines = text[split.upperBound...].split(whereSeparator: \.isNewline).makeIterator()
      var step = 1.0 / 30
      while let line = lines.next()
      {
        guard line.hasPrefix("Frame Time") else { continue }

        step = line.split(separator: ":").last.flatMap { Double($0.trimmingCharacters(in: .whitespaces)) } ?? 0
        break
      }
      guard step > 0 else { throw broken }

      var turns = [[Double]](repeating: [], count: names.count)
      var places = [[Double]](repeating: [], count: names.count)
      let carried = Set(channels.filter { !$0.turns }.map(\.joint))
      var frames = 0
      while let line = lines.next()
      {
        let values = line.split(whereSeparator: \.isWhitespace).compactMap { Double($0) }
        guard values.count >= channels.count else { continue }

        var turn = [SIMD4<Double>](repeating: SIMD4(0, 0, 0, 1), count: names.count)
        var place = offsets
        for (channel, value) in zip(channels, values)
        {
          if channel.turns
          {
            var axis = SIMD3<Double>()
            axis[channel.axis] = 1
            turn[channel.joint] = Posing.multiply(turn[channel.joint], Posing.axis(axis, value * .pi / 180))
          }
          else { place[channel.joint][channel.axis] = value * unit }
        }
        for joint in names.indices
        {
          let q = Pose.normalized(turn[joint])
          turns[joint] += [
            q.x,
            q.y,
            q.z,
            q.w,
          ]
          guard carried.contains(joint) else { continue }

          places[joint] += [
            place[joint].x,
            place[joint].y,
            place[joint].z,
          ]
        }
        frames += 1
      }
      guard frames > 1 else { throw broken }

      // MARK: character

      let times = (0 ..< frames).map { Double($0) * step }
      var tracks: [Track] = []
      for joint in names.indices
      {
        tracks.append(Track(node: joint,
                            channel: .rotation,
                            times: times,
                            values: turns[joint],
                            interpolation: "LINEAR"))
        guard carried.contains(joint) else { continue }

        tracks.append(Track(node: joint,
                            channel: .translation,
                            times: times,
                            values: places[joint],
                            interpolation: "LINEAR"))
      }

      var out = Scene()
      out.nodes = offsets.map { Pose.Joint(translation: $0) }
      out.parents = parents
      var skeleton = GltfImport.Skeleton()
      let titles = named(names, parents: parents)
      for joint in names.indices
      {
        let above = parents[joint] < 0 ? "" : skeleton.names[parents[joint]] + "/"
        skeleton.nodes.append(joint)
        skeleton.names.append(above + Posing.identifier(titles[joint]))
        skeleton.bind.append(out.world(joint, out.nodes))
      }
      out.skeleton = skeleton
      let joints = skeleton.bind.map { Pose.row($0, 3) }
      let title = url.deletingPathExtension().lastPathComponent
      if let hips = names.indices.first(where: { parents[$0] < 0 })
      {
        // The mannequin acts it out, unless the file holds something other than a whole person.
        let motion = Mannequin.Motion(parents: parents,
                                      places: joints,
                                      turns: turns.map { rows($0, 4).map { SIMD4($0[0], $0[1], $0[2], $0[3]) } },
                                      hips: carried.contains(hips)
                                        ? rows(places[hips], 3).map { SIMD3($0[0], $0[1], $0[2]) }
                                        : times.map { _ in joints[hips] },
                                      times: times)
        if let acted = Mannequin.acting(motion,
                                        names: skeleton.names,
                                        clip: title)
        {
          return acted
        }
      }

      out.meshes = [figure(parents: parents,
                           places: joints,
                           tips: tips)]
      let rest = out.pose(out.nodes)
      out.skeleton?.rest = rest
      out.clips = [
        GltfImport.Clip(name: title,
                        seconds: Double(frames - 1) * step,
                        tracks: tracks),
      ]
      return out
    }

    /// Splits a flat list of numbers into groups.
    private nonisolated static func rows(_ values: [Double],
                                         _ width: Int) -> [[Double]]
    {
      stride(from: 0,
             to: values.count,
             by: width).map { Array(values[$0 ..< $0 + width]) }
    }

    /// An actor that isn't a whole person can't wear the mannequin, and would come in with nothing to see or click. Gives
    /// it a figure with one pointed bone from each joint to the next, which moves with the joint it starts at.
    private nonisolated static func figure(parents: [Int],
                                           places: [SIMD3<Double>],
                                           tips: [(joint: Int, offset: SIMD3<Double>)]) -> GltfImport.Mesh
    {
      var part = MeshImport.Part()
      part.name = "Bones"
      var shares: [[(joint: Int, weight: Float)]] = []

      func bone(_ joint: Int,
                to end: SIMD3<Double>)
      {
        let start = places[joint]
        let length = Akari.Math.length(end - start)
        guard length > 1e-4 else { return }

        let along = (end - start) / length
        let side = Akari.Math.normalize(Akari.Math.cross(along, abs(along.z) < 0.9 ? SIMD3(0, 0, 1) : SIMD3(1, 0, 0)))
        let front = Akari.Math.cross(along, side)
        let width = min(max(length * 0.12, 0.008), 0.04)
        let wide = start + along * min(length * 0.2, 0.06)
        let first = Int32(part.points.count)
        let corners = [
          start,
          wide + side * width,
          wide + front * width,
          wide - side * width,
          wide - front * width,
          end,
        ]
        for corner in corners
        {
          part.points.append(SIMD3<Float>(corner))
          shares.append([(joint, 1)])
        }

        for k in 0 ..< 4
        {
          let this = k + 1
          let next = (k + 1) % 4 + 1
          for face in [
            [
              0,
              next,
              this,
            ],
            [
              5,
              this,
              next,
            ],
          ]
          {
            let normal = Akari.Math.normalize(Akari.Math.cross(corners[face[1]] - corners[face[0]],
                                                               corners[face[2]] - corners[face[0]]))
            part.counts.append(3)
            for corner in face
            {
              part.indices.append(first + Int32(corner))
              part.normals.append(SIMD3<Float>(normal))
            }
          }
        }
      }

      for joint in places.indices where parents[joint] >= 0
      {
        bone(parents[joint], to: places[joint])
      }
      for tip in tips
      {
        bone(tip.joint, to: places[tip.joint] + tip.offset)
      }
      return GltfImport.Mesh(part: part,
                             weights: SkinWeights(points: shares))
    }

    /// Many files name each bone after the joint it starts at, so the upper arm is the shoulder and the thigh is the hip.
    /// Gives those bones the names that the rest of Kraken knows them by.
    private nonisolated static func named(_ names: [String],
                                          parents: [Int]) -> [String]
    {
      guard names.contains(where: { $0.hasSuffix("Collar") }) else { return names }

      var out = names
      for side in [
        "Left",
        "Right",
      ]
      {
        for (was, now) in [
          ("Shoulder", "UpperArm"),
          ("Hip", "UpperLeg"),
        ]
        {
          if let joint = names.firstIndex(of: side + was) { out[joint] = side + now }
        }
      }

      // The back runs from the hips to the neck, whatever its bones are called.
      guard !names.contains("Spine"), let neck = names.firstIndex(of: "Neck") else { return out }

      var back: [Int] = []
      var joint = parents[neck]
      while joint >= 0, parents[joint] >= 0
      {
        back.insert(joint, at: 0)
        joint = parents[joint]
      }
      guard back.count > 1 else { return out }

      for (i, joint) in back.enumerated()
      {
        out[joint] = i == 0
          ? "Spine"
          : i == back.count - 1
          ? back.count > 2 ? "UpperChest" : "Chest"
          : i == back.count - 2 ? "Chest" : "Back\(i)"
      }
      return out
    }
  }
}
