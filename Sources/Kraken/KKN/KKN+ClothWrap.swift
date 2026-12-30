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

extension Kraken.GameRigs
{
  /// Keeps limbs inside the cloth that hangs around all of them, the way a robe is drawn tight across both legs in a long
  /// stride. The solver only keeps single strands off a limb, so one that swings far would slip out between two of them.
  ///
  /// Each strand has a direction it faces out in. Every joint of it is held at least as far out that way as the limbs
  /// reach at its height, which leaves it free to swing anywhere outside of them.
  struct ClothWrap
  {
    typealias Stage = Kraken.GameStage

    /// One strand of the cloth, from its root down.
    private struct Strand
    {
      var joints: [Int]
      /// Which way it faces out from the body at rest.
      var out: SIMD3<Double>
      /// How far each joint sits inside the reach of the limbs at rest. The shapes of the limbs are rounder than the body
      /// is, so cloth that was made to fit close keeps that fit instead of being pushed out.
      var fit: [Double] = []
    }

    /// A place in the skeleton and how it is turned there.
    private struct Place
    {
      var position: SIMD3<Double>
      var rotation: SIMD4<Double>
    }

    /// The part of a limb between two joints, in the pose at hand.
    private struct Limb
    {
      var from: SIMD3<Double>
      var to: SIMD3<Double>
      var radius: Double
    }

    /// A triangle of the cloth between two strands.
    private struct Panel
    {
      let a: SIMD3<Double>
      let ab: SIMD3<Double>
      let ac: SIMD3<Double>
      let normal: SIMD3<Double>

      init?(_ a: SIMD3<Double>,
            _ b: SIMD3<Double>,
            _ c: SIMD3<Double>,
            facing out: SIMD3<Double>)
      {
        let face = Akari.Math.cross(b - a, c - a)
        let size = Akari.Math.length(face)
        guard size > 1e-12 else { return nil }

        self.a = a
        ab = b - a
        ac = c - a
        normal = face * ((Akari.Math.dot(face, out) < 0 ? -1 : 1) / size)
      }

      /// Returns the point of the triangle nearest to a place.
      func nearest(to place: SIMD3<Double>) -> SIMD3<Double>
      {
        let p = place - a
        let (d00, d01, d11) = (Akari.Math.dot(ab, ab), Akari.Math.dot(ab, ac), Akari.Math.dot(ac, ac))
        let (d20, d21) = (Akari.Math.dot(p, ab), Akari.Math.dot(p, ac))
        let area = d00 * d11 - d01 * d01
        let v = (d11 * d20 - d01 * d21) / area
        let w = (d00 * d21 - d01 * d20) / area
        if v >= 0, w >= 0, v + w <= 1 { return a + ab * v + ac * w }

        let edges = [
          (a, ab),
          (a, ac),
          (a + ab, ac - ab),
        ]
        let points = edges.map
        { start, edge in
          start + edge * min(max(Akari.Math.dot(place - start, edge) / Akari.Math.dot(edge, edge), 0), 1)
        }
        return points.min { Akari.Math.length(place - $0) < Akari.Math.length(place - $1) } ?? a
      }
    }

    /// The joints of the limbs inside, which the solver leaves to this.
    let inside: Set<Int>

    /// The joint that the strands hang from.
    private let holder: Int
    /// In order around the body.
    private let strands: [Strand]
    private let limbs: [(from: Int, to: Int, radius: Double)]
    /// The way down along the cloth at rest, as the holder sees it.
    private let down: SIMD3<Double>
    /// How much further out the strands are held so that the cloth between two of them, which cuts the corner, clears the
    /// limbs too.
    private let spare: Double
    /// How far a strand may lean to the side of the ones beside it for each unit it stands out from the body.
    private let lean: Double
    private let margin: Double
    private let parents: [Int]

    /// Nil for a chain that doesn't hang all the way around, such as a cape.
    init?(_ chains: Stage.Chains,
          chain: Int,
          parents: [Int],
          rest: [Stage.Joint])
    {
      let roots = [chains.roots[chain]] + chains.strands.filter { $0.chain == chain }.map(\.joint)
      let holder = parents[roots[0]]
      guard !chains.spans.isEmpty,
            holder >= 0,
            roots.count > 3,
            roots.allSatisfy({ parents[$0] == holder })
      else { return nil }

      let places = Self.places(rest, parents)
      let middle = places[holder].position
      let lines = roots.map { Self.line(from: $0, parents) }
      let falls = lines.map { places[$0[$0.count - 1]].position - places[$0[0]].position }
      let fall = Akari.Math.normalize(falls.reduce(.zero, +))

      // Find which way each strand faces, and put them in order around the body.
      let side = Self.across(fall)
      let front = Akari.Math.cross(fall, side)
      var around: [(angle: Double, joints: [Int], out: SIMD3<Double>)] = []
      for joints in lines
      {
        let halfway = places[joints[joints.count / 2]].position - middle
        let level = halfway - fall * Akari.Math.dot(halfway, fall)
        guard Akari.Math.length(level) > 1e-6 else { return nil }

        around.append((atan2(Akari.Math.dot(level, front), Akari.Math.dot(level, side)),
                       joints,
                       Akari.Math.normalize(level)))
      }
      around.sort { $0.angle < $1.angle }

      let widest = 2 * Double.pi / 3
      let gaps = around.indices.map
      { i -> Double in
        let next = i + 1 < around.count ? around[i + 1].angle : around[0].angle + 2 * .pi
        return next - around[i].angle
      }
      guard gaps.allSatisfy({ $0 < widest }) else { return nil }

      let unturned = Self.inverse(places[holder].rotation)
      self.holder = holder
      self.parents = parents
      down = Stage.turned(fall, by: unturned)
      let half = Double.pi / Double(around.count)
      spare = 1 / (cos(half) * cos(half))
      lean = tan(half)
      margin = chains.settings[chain].radius
      limbs = chains.spans.flatMap
      { span in
        [
          (span.first, span.firstEnd, span.radius),
          (span.second, span.secondEnd, span.radius),
        ]
      }
      inside = Set(chains.spans.flatMap { [$0.first, $0.second] })

      let resting = Self.posed(limbs, places, 0)
      let spare = spare
      strands = around.map
      { strand in
        let fit = strand.joints.map
        { joint -> Double in
          let place = places[joint].position - middle
          let reach = Self.reach(of: resting,
                                 along: strand.out,
                                 around: middle,
                                 fall,
                                 deep: Akari.Math.dot(place, fall))
          return reach > 0 ? max(reach * spare - Akari.Math.dot(place, strand.out), 0) : 0
        }
        return Strand(joints: strand.joints,
                      out: Stage.turned(strand.out, by: unturned),
                      fit: fit)
      }
    }

    /// Moves the strands of a swung pose out of the limbs. `up` is the way up in the skeleton's space.
    func hold(_ locals: inout [Stage.Joint],
              up: SIMD3<Double>)
    {
      let swung = Self.places(locals, parents)
      let held = swung[holder]
      let hanging = Stage.turned(down, by: held.rotation)
      let sum = hanging - up
      let fall = Akari.Math.length(sum) > 0.2 ? Akari.Math.normalize(sum) : hanging
      let limbs = Self.posed(limbs, swung, margin)

      // Each strand gets an axis out and one to the side, both level.
      let axes = strands.map
      { strand -> (out: SIMD3<Double>, side: SIMD3<Double>) in
        let way = Stage.turned(strand.out, by: held.rotation)
        let level = way - fall * Akari.Math.dot(way, fall)
        let out = Akari.Math.length(level) > 1e-3 ? Akari.Math.normalize(level) : Self.across(fall)
        return (out, Akari.Math.cross(fall, out))
      }

      var positions = strands.map { swung[$0.joints[0]].position }
      var turns = strands.map { _ in [SIMD4<Double>]() }
      for level in 1 ..< (strands.map(\.joints.count).max() ?? 1)
      {
        let steps = strands.map
        { strand -> SIMD3<Double> in
          guard level < strand.joints.count else { return .zero }

          return swung[strand.joints[level]].position - swung[strand.joints[level - 1]].position
        }
        let fits = strands.map { level < $0.fit.count ? $0.fit[level] : 0 }
        let goals = goals(from: positions,
                          steps,
                          axes,
                          fits,
                          limbs,
                          around: held.position,
                          fall)

        for i in strands.indices where level < strands[i].joints.count
        {
          let length = Akari.Math.length(steps[i])
          let way = goals[i] - positions[i]
          guard length > 1e-9, Akari.Math.length(way) > 1e-9
          else
          {
            turns[i].append(SIMD4(0, 0, 0, 1))
            continue
          }

          turns[i].append(Self.aim(steps[i] / length, Akari.Math.normalize(way)))
          positions[i] += Akari.Math.normalize(way) * length
        }
      }

      for (strand, turns) in zip(strands, turns)
      {
        turn(strand.joints,
             by: turns,
             swung,
             &locals)
      }
    }

    /// Lays a chain that hangs from the same joint on the outside of the cloth, such as the end of a belt or a sword.
    func lay(_ strap: [Int],
             over clearance: Double,
             _ locals: inout [Stage.Joint])
    {
      guard strap.count > 1, parents[strap[0]] == holder else { return }

      let posed = Self.places(locals, parents)
      let sheet = sheet(posed)
      var position = posed[strap[0]].position
      var turns: [SIMD4<Double>] = []
      for (above, joint) in zip(strap, strap.dropFirst())
      {
        let step = posed[joint].position - posed[above].position
        let length = Akari.Math.length(step)
        // A long one, such as a sword in its hanger, is checked along its length and not only at its end.
        let checks = 8
        let way = (1 ... checks).reduce(step)
        { way, k in
          let share = Double(k) / Double(checks)
          let place = position + way * share
          return way + (Self.outside(place,
                                     of: sheet,
                                     by: clearance) - place) / share
        }
        guard length > 1e-9, Akari.Math.length(way) > 1e-9
        else
        {
          turns.append(SIMD4(0, 0, 0, 1))
          continue
        }

        let along = Akari.Math.normalize(way)
        turns.append(Self.aim(step / length, along))
        position += along * length
      }
      turn(strap,
           by: turns,
           posed,
           &locals)
    }

    /// Returns the triangles between the strands, each with the way it faces out.
    private func sheet(_ posed: [Place]) -> [Panel]
    {
      let held = posed[holder]
      return strands.indices.flatMap
      { i -> [Panel] in
        let next = strands[(i + 1) % strands.count]
        let strand = strands[i]
        let out = Stage.turned(strand.out + next.out, by: held.rotation)
        return (1 ..< min(strand.joints.count, next.joints.count)).flatMap
        { level -> [Panel] in
          let a = posed[strand.joints[level - 1]].position
          let b = posed[next.joints[level - 1]].position
          let c = posed[next.joints[level]].position
          let d = posed[strand.joints[level]].position
          return [
            Panel(a,
                  b,
                  c,
                  facing: out),
            Panel(a,
                  c,
                  d,
                  facing: out),
          ].compactMap(\.self)
        }
      }
    }

    /// Returns a place moved out through the nearest panel until it is `clearance` in front of it.
    private static func outside(_ place: SIMD3<Double>,
                                of sheet: [Panel],
                                by clearance: Double) -> SIMD3<Double>
    {
      var nearest: (distance: Double, point: SIMD3<Double>, panel: Panel)?
      for panel in sheet
      {
        let point = panel.nearest(to: place)
        let distance = Akari.Math.length(place - point)
        if distance < nearest?.distance ?? .infinity { nearest = (distance, point, panel) }
      }
      // Past the hem there is no cloth to lie on.
      guard let nearest, nearest.distance < clearance * 4 else { return place }

      let front = Akari.Math.dot(place - nearest.point, nearest.panel.normal)
      return front < clearance ? place + nearest.panel.normal * (clearance - front) : place
    }

    /// Returns where each strand's next joint should go, given the joints it hangs from and the steps down it has swung to.
    private func goals(from positions: [SIMD3<Double>],
                       _ steps: [SIMD3<Double>],
                       _ axes: [(out: SIMD3<Double>, side: SIMD3<Double>)],
                       _ fits: [Double],
                       _ limbs: [Limb],
                       around middle: SIMD3<Double>,
                       _ fall: SIMD3<Double>) -> [SIMD3<Double>]
    {
      let rounds = 4
      var goals = zip(positions, steps).map { $0 + $1 }
      let count = goals.count
      for _ in 0 ..< rounds
      {
        let places = goals.indices.map
        { i -> SIMD3<Double> in
          let p = goals[i] - middle
          let deep = Akari.Math.dot(p, fall)
          let reach = Self.reach(of: limbs,
                                 along: axes[i].out,
                                 around: middle,
                                 fall,
                                 deep: deep)
          let least = reach > 0 ? reach * spare - fits[i] : reach
          return SIMD3(max(Akari.Math.dot(p, axes[i].out), least), Akari.Math.dot(p, axes[i].side), deep)
        }

        for i in goals.indices
        {
          // Keep a strand between its neighbors, so that none of them cross and turn the cloth inside out.
          let beside = (places[(i + 1) % count].y + places[(i + count - 1) % count].y) / 2
          let room = lean * max(places[i].x, Akari.Math.length(steps[i]) / 2)
          let aside = min(max(places[i].y, beside - room), beside + room)

          let level = middle + axes[i].out * places[i].x + axes[i].side * aside + fall * places[i].z
          let goal = limbs.reduce(level) { Self.lifted($0, over: $1, fall) }
          let way = goal - positions[i]
          let far = Akari.Math.length(way)
          if far > 1e-9 { goals[i] = positions[i] + way * (Akari.Math.length(steps[i]) / far) }
        }
      }
      return goals
    }

    /// Returns where cloth lies on a limb that is raised toward level, such as a thigh in a crouch. It goes over the top
    /// and hangs down again past the side. One that hangs down is left alone, since the cloth goes around it.
    private static func lifted(_ place: SIMD3<Double>,
                               over limb: Limb,
                               _ fall: SIMD3<Double>) -> SIMD3<Double>
    {
      let line = limb.to - limb.from
      let length = Akari.Math.length(line)
      guard length > 1e-9 else { return place }

      let along = line / length
      let rise = along * Akari.Math.dot(along, fall) - fall
      let slope = Akari.Math.length(rise)
      let raised = eased(slope,
                         from: 0.5,
                         to: 0.85)
      guard raised > 0 else { return place }

      let top = rise / slope
      let p = place - limb.from
      let depth = Akari.Math.dot(p, along)
      let aside = abs(Akari.Math.dot(p, Akari.Math.cross(along, top))) / limb.radius
      guard depth > 0, depth < length + limb.radius, aside < 2.2 else { return place }

      // The top is held a little higher than the limb, so that the cloth between two strands clears it as well.
      let height = limb.radius * (1.2 - 0.9 * eased(aside,
                                                    from: 0.4,
                                                    to: 1.7))
      let lift = height - Akari.Math.dot(p, top)
      guard lift > 0 else { return place }

      let share = raised * eased(depth / limb.radius,
                                 from: 0,
                                 to: 0.5) * (1 - eased(aside,
                                                       from: 1.4,
                                                       to: 2.2))
      return place + top * (lift * share)
    }

    /// Returns a smooth ramp from 0 to 1.
    private static func eased(_ x: Double,
                              from: Double,
                              to: Double) -> Double
    {
      let t = min(max((x - from) / (to - from), 0), 1)
      return t * t * (3 - 2 * t)
    }

    /// Returns the limbs in a pose, each grown by the margin.
    private static func posed(_ limbs: [(from: Int, to: Int, radius: Double)],
                              _ places: [Place],
                              _ margin: Double) -> [Limb]
    {
      limbs.map
      {
        Limb(from: places[$0.from].position,
             to: places[$0.to].position,
             radius: $0.radius + margin)
      }
    }

    /// Returns how far out the limbs reach at a depth, or far behind the middle where there are none.
    private static func reach(of limbs: [Limb],
                              along out: SIMD3<Double>,
                              around middle: SIMD3<Double>,
                              _ fall: SIMD3<Double>,
                              deep: Double) -> Double
    {
      var reach = -Double.infinity
      for limb in limbs
      {
        let from = limb.from - middle
        let to = limb.to - middle
        let (near, far) = (Akari.Math.dot(from, out), Akari.Math.dot(to, out))
        let (top, bottom) = (Akari.Math.dot(from, fall), Akari.Math.dot(to, fall))

        let drop = bottom - top
        let t = abs(drop) > 1e-9 ? min(max((deep - top) / drop, 0), 1) : 0.5
        let off = deep - (top + drop * t)
        guard abs(off) < limb.radius else { continue }

        // A limb that leans is cut through at a slant, which reaches further than its radius but never past its ends.
        let slant = abs(drop) > 1e-9 ? (far - near) / drop : 0
        let round = (limb.radius * limb.radius - off * off).squareRoot()
        let cut = near + (far - near) * t + round * (1 + slant * slant).squareRoot()
        reach = max(reach, min(cut, max(near, far) + round))
      }
      return reach
    }

    /// Turns the joints of a strand in the skeleton's space and writes them back inside their parents.
    private func turn(_ joints: [Int],
                      by turns: [SIMD4<Double>],
                      _ swung: [Place],
                      _ locals: inout [Stage.Joint])
    {
      guard let last = turns.last else { return }

      var above = swung[holder].rotation
      for (k, joint) in joints.enumerated()
      {
        let turned = Stage.product(k < turns.count ? turns[k] : last, swung[joint].rotation)
        locals[joint].rotation = Stage.normalized(Stage.product(Self.inverse(above), turned))
        above = turned
      }
    }

    // MARK: poses

    /// Returns a joint and the ones below it, following the first child each time.
    static func line(from root: Int,
                     _ parents: [Int]) -> [Int]
    {
      var joints = [root]
      while let child = parents.firstIndex(of: joints[joints.count - 1])
      {
        joints.append(child)
      }
      return joints
    }

    /// Returns every joint in the skeleton's space, for joints that come after their parents.
    private static func places(_ locals: [Stage.Joint],
                               _ parents: [Int]) -> [Place]
    {
      var places: [Place] = []
      places.reserveCapacity(locals.count)
      for (i, local) in locals.enumerated()
      {
        guard parents[i] >= 0
        else
        {
          places.append(Place(position: local.translation, rotation: local.rotation))
          continue
        }

        let above = places[parents[i]]
        places.append(Place(position: above.position + Stage.turned(local.translation, by: above.rotation),
                            rotation: Stage.normalized(Stage.product(above.rotation, local.rotation))))
      }
      return places
    }

    /// Returns a unit direction square to another one.
    private static func across(_ way: SIMD3<Double>) -> SIMD3<Double>
    {
      let other = abs(way.x) < 0.7 ? SIMD3<Double>(1, 0, 0) : SIMD3<Double>(0, 0, 1)
      return Akari.Math.normalize(Akari.Math.cross(way, other))
    }

    private static func inverse(_ q: SIMD4<Double>) -> SIMD4<Double>
    {
      SIMD4(-q.x,
            -q.y,
            -q.z,
            q.w)
    }

    /// Returns the shortest rotation taking one unit direction onto another.
    private static func aim(_ from: SIMD3<Double>,
                            _ to: SIMD3<Double>) -> SIMD4<Double>
    {
      let d = Akari.Math.dot(from, to)
      if d < -0.999999 { return SIMD4(across(from), 0) }

      return Stage.normalized(SIMD4(Akari.Math.cross(from, to), 1 + d))
    }
  }
}
