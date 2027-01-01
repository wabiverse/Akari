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
import HydraKit
import LabAvatar

extension Kraken.GameRigs
{
  /// A garment that swings on a character while the game runs, with the same solver, fabric and wind as the cloth panel.
  /// Its first row rides the joints that hold it, and the rest hangs, trails and rests on the body.
  final class ClothSim
  {
    typealias Matrix = Kraken.GameStage.Matrix
    typealias Stage = Kraken.GameStage

    /// A part of the body between two joints that the garment rests on, in meters.
    private struct Limb
    {
      var from: SIMD3<Double>
      var to: SIMD3<Double>
      var radius: Double

      /// Returns the limb some of the way to where it is next.
      func moved(to next: Limb,
                 _ share: Double) -> Limb
      {
        Limb(from: from + (next.from - from) * share,
             to: to + (next.to - to) * share,
             radius: next.radius)
      }
    }

    /// The way the cloth faces at a point: across its row, down its column and out of its face.
    private struct Frame
    {
      var x: SIMD3<Double>
      var y: SIMD3<Double>
      var z: SIMD3<Double>
    }

    private let sheet: Stage.Cloth
    private let space: Stage.Space
    private let cloth: KawaiiCloth
    /// The number of meters in a stage unit.
    private let meters: Double

    /// Each joint's bind matrix without its place, which is the way the joint was turned when it was bound.
    private let bindTurns: [Matrix]
    private let restFrames: [Frame]
    /// How thick each limb is, thinned where the garment was cut to lie closer than that.
    private let radii: [Double]

    private var held: [SIMD3<Double>] = []
    private var limbs: [Limb] = []
    private var solids: [Int] = []
    private var ground: Int?

    private var time = 0.0
    /// How much of the wind a script lets blow, and how much of it the garment feels so far.
    var strength = 1.0
    private var felt = 1.0

    /// The number of seconds the felt wind takes to come most of the way to a new strength.
    private static let turning = 1.5
    /// How far the cloth stays off the body, since its points lie further apart than the threads of the garment.
    private static let gap = 0.018
    /// The furthest its holders can go in one step, in meters. Past it the character was put somewhere else.
    private static let stride = 1.0

    init(_ sheet: Stage.Cloth,
         rig: Stage.Rig,
         space: Stage.Space)
    {
      self.sheet = sheet
      self.space = space
      let meters = max(space.metersPerUnit, 1e-9)
      self.meters = meters

      let binds = rig.inverseBinds.map { Stage.gf($0).GetInverse().simd }
      let rest = sheet.joints.map { Stage.row(binds[$0], 3) * meters }
      bindTurns = sheet.joints.map
      { joint in
        let m = Stage.rigid(binds[joint])
        return Stage.matrix(x: Stage.row(m, 0),
                            y: Stage.row(m, 1),
                            z: Stage.row(m, 2),
                            origin: .zero)
      }
      restFrames = rest.indices.map { Self.frame(rest, $0, sheet) }

      var fabric = sheet.settings.fabric
      fabric.thickness = max(fabric.thickness, Self.gap)
      let faces = Self.faces(sheet)
      cloth = KawaiiCloth(points: rest,
                          counts: [Int](repeating: 4, count: faces.count / 4),
                          indices: faces,
                          fabric: fabric)

      radii = sheet.colliders.map
      { collider in
        let limb = Limb(from: Stage.row(binds[collider.joint], 3) * meters,
                        to: Stage.row(binds[collider.end ?? collider.joint], 3) * meters,
                        radius: collider.radius * meters)
        let nearest = rest.dropFirst(sheet.columns).map { Self.distance($0, limb) }.min() ?? .infinity
        return min(limb.radius, max(nearest - fabric.thickness, 0.01))
      }
    }

    /// Returns the corners of the squares between the points.
    private static func faces(_ sheet: Stage.Cloth) -> [Int]
    {
      (0 ..< sheet.rows - 1).flatMap
      { row in
        (0 ..< sheet.columns - 1).flatMap
        { column in
          let first = row * sheet.columns + column
          return [
            first,
            first + 1,
            first + sheet.columns + 1,
            first + sheet.columns,
          ]
        }
      }
    }

    // MARK: swinging

    /// Swings the garment on by `delta` seconds and writes its joints into `skel`, the rig's skeleton space matrices.
    func step(_ delta: Double,
              skel: inout [Matrix],
              world: Matrix)
    {
      let hung = sheet.joints.map { place($0, skel, world) }
      let top = Array(hung.prefix(sheet.columns))
      let body = zip(sheet.colliders, radii).map
      { collider, radius in
        Limb(from: place(collider.joint, skel, world),
             to: place(collider.end ?? collider.joint, skel, world),
             radius: radius)
      }

      let floor = Stage.row(world, 3) * meters
      if held.isEmpty
      {
        cloth.points = hung
        add(body, floor)
      }
      else if Akari.Math.distance(top[0], held[0]) > Self.stride
      {
        // a character put somewhere new takes the garment along the way it hung
        let jump = top[0] - held[0]
        cloth.points = cloth.points.map { $0 + jump }
        held = held.map { $0 + jump }
        limbs = body
      }

      if delta > 0
      {
        swing(delta,
              top,
              body,
              floor)
      }
      held = top
      limbs = body
      write(&skel, world)
    }

    private func swing(_ delta: Double,
                       _ top: [SIMD3<Double>],
                       _ body: [Limb],
                       _ floor: SIMD3<Double>)
    {
      cloth.setGravity(space.stage(SIMD3(0, -9.81 * sheet.settings.gravity, 0)))
      if let ground { cloth.moveMesh(ground, points: square(around: floor)) }
      if held.isEmpty { held = top }

      // short steps keep a quick roll from throwing the cloth through the body
      let steps = max(1, Int((delta * 120).rounded(.up)))
      let part = delta / Double(steps)
      for s in 1 ... steps
      {
        time += part
        felt += (strength - felt) * min(part / Self.turning, 1)
        cloth.setWind(space.stage(sheet.settings.push(at: time)) * felt)

        let share = Double(s) / Double(steps)
        for (point, (was, now)) in zip(held, top).enumerated()
        {
          cloth.hold(point, at: was + (now - was) * share)
        }
        for (solid, (was, now)) in zip(solids, zip(limbs, body))
        {
          cloth.moveMesh(solid, points: Self.capsule(was.moved(to: now, share)))
        }
        cloth.step(part, steps: 2)
      }
    }

    /// Returns where a joint is in the world, in meters.
    private func place(_ joint: Int,
                       _ skel: [Matrix],
                       _ world: Matrix) -> SIMD3<Double>
    {
      Stage.row(Stage.multiply(skel[joint], world), 3) * meters
    }

    // MARK: what it rests on

    private func add(_ body: [Limb],
                     _ floor: SIMD3<Double>)
    {
      solids = body.map { cloth.addMesh(points: Self.capsule($0), corners: Self.capsuleCorners) }
      ground = cloth.addMesh(points: square(around: floor),
                             corners: [
                               0,
                               1,
                               2,
                               0,
                               2,
                               3,
                             ])
      limbs = body
    }

    /// Returns a square of the ground under the character.
    private func square(around floor: SIMD3<Double>) -> [SIMD3<Double>]
    {
      let sides = [
        SIMD3<Double>(-3, 0, -3),
        SIMD3<Double>(-3, 0, 3),
        SIMD3<Double>(3, 0, 3),
        SIMD3<Double>(3, 0, -3),
      ]
      return sides.map { floor + space.stage($0) }
    }

    private static func distance(_ point: SIMD3<Double>,
                                 _ limb: Limb) -> Double
    {
      let along = limb.to - limb.from
      let share = Akari.Math.dot(point - limb.from, along) / max(Akari.Math.lengthSquared(along), 1e-12)
      return Akari.Math.distance(point, limb.from + along * min(max(share, 0), 1))
    }

    /// The rings of a capsule from one end to the other: which end each is at, how far past it and how wide.
    private static let rings: [SIMD3<Double>] = [
      SIMD3(0, -0.98, 0.2),
      SIMD3(0, -0.71, 0.71),
      SIMD3(0, 0, 1),
      SIMD3(1, 0, 1),
      SIMD3(1, 0.71, 0.71),
      SIMD3(1, 0.98, 0.2),
    ]
    private static let around = 10

    /// The points of any capsule, a ring at a time: how far along it each one is, how far past that end, and how far to
    /// its side and its front.
    private static let shell = rings.flatMap
    { ring in
      (0 ..< around).map
      { k -> SIMD4<Double> in
        let turn = Double(k) / Double(around) * 2 * .pi
        return SIMD4(ring.x,
                     ring.y,
                     ring.z * cos(turn),
                     ring.z * sin(turn))
      }
    }

    /// Returns the points of a capsule, a ring at a time and then the two ends.
    private static func capsule(_ limb: Limb) -> [SIMD3<Double>]
    {
      let long = limb.to - limb.from
      let length = Akari.Math.length(long)
      let up = length > 1e-6 ? long / length : SIMD3(0, 1, 0)
      let side = Akari.Math.normalize(Akari.Math.cross(up, abs(up.x) < 0.8 ? SIMD3(1, 0, 0) : SIMD3(0, 0, 1)))
      let front = Akari.Math.cross(side, up)

      return shell.map { limb.from + long * $0.x + (up * $0.y + side * $0.z + front * $0.w) * limb.radius } + [
        limb.from - up * limb.radius,
        limb.to + up * limb.radius,
      ]
    }

    private static let capsuleCorners: [Int32] =
    {
      let count = Int32(around)
      let ends = Int32(rings.count) * count
      return (0 ..< count).flatMap
      { k -> [Int32] in
        let next = (k + 1) % count
        let sides = (0 ..< Int32(rings.count) - 1).flatMap
        { ring -> [Int32] in
          let low = ring * count
          let high = low + count
          return [
            low + k,
            high + k,
            high + next,
            low + k,
            high + next,
            low + next,
          ]
        }
        let last = ends - count
        return sides + [
          ends,
          k,
          next,
          ends + 1,
          last + next,
          last + k,
        ]
      }
    }()

    // MARK: writing

    /// Puts each joint at its point, turned the way the cloth turned around it since it was bound.
    private func write(_ skel: inout [Matrix],
                       _ world: Matrix)
    {
      let inverse = Stage.gf(world).GetInverse().simd
      let points = cloth.points.map { Kraken.Rigging.place($0 / meters, inverse) }
      for p in points.indices
      {
        let now = Self.frame(points, p, sheet)
        let was = restFrames[p]

        // the turn that takes the rest frame onto this one, a row at a time for usd's row vectors
        let turn = Stage.matrix(x: now.x * was.x.x + now.y * was.y.x + now.z * was.z.x,
                                y: now.x * was.x.y + now.y * was.y.y + now.z * was.z.y,
                                z: now.x * was.x.z + now.y * was.y.z + now.z * was.z.z,
                                origin: .zero)
        let m = Stage.multiply(bindTurns[p], turn)
        skel[sheet.joints[p]] = Stage.matrix(x: Stage.row(m, 0),
                                             y: Stage.row(m, 1),
                                             z: Stage.row(m, 2),
                                             origin: points[p])
      }
    }

    private static func frame(_ at: [SIMD3<Double>],
                              _ p: Int,
                              _ sheet: Stage.Cloth) -> Frame
    {
      let columns = sheet.columns
      let column = p % columns
      let row = p / columns
      let across = at[row * columns + min(column + 1, columns - 1)] - at[row * columns + max(column - 1, 0)]
      let down = Akari.Math.normalize(at[min(row + 1, sheet.rows - 1) * columns + column] - at[max(row - 1, 0) * columns + column])
      let out = Akari.Math.normalize(Akari.Math.cross(across, down))
      return Frame(x: Akari.Math.cross(down, out),
                   y: down,
                   z: out)
    }
  }
}
