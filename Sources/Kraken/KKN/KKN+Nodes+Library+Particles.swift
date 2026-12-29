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

extension Kraken.Nodes.Library
{
  private typealias Call = Kraken.Nodes.Call
  private typealias Chance = Kraken.Nodes.Chance
  private typealias Fault = Kraken.Nodes.Fault
  private typealias Shape = Kraken.Nodes.Shape

  // MARK: particles

  static let particles: [Kraken.Nodes.Design] = [
    .init(id: "points.particles",
          title: "Particles",
          category: .points,
          summary: "points that are born on a shape, drift and fade, for snow, rain, sparks and dust",
          inputs: [
            .geometry("geometry", "Born On"),
            .flag("fill", "Fill the Whole Box", false),
            .whole("count",
                   "Count",
                   2000,
                   in: 0 ... 1_000_000),
            .number("life",
                    "Life",
                    4,
                    in: 0.05 ... 60),
            .vector("velocity", "Velocity", SIMD3(0, 1, 0)),
            .number("burst", "Along Surface Normal", 0),
            .number("spread",
                    "Spread",
                    0.3,
                    in: 0 ... 10),
            .number("gravity",
                    "Gravity",
                    0,
                    in: -10 ... 20),
            .number("turbulence",
                    "Turbulence",
                    0.2,
                    in: 0 ... 5),
            .number("swirl",
                    "Swirl Size",
                    1.5,
                    in: 0.05 ... 50),
            .whole("seed", "Seed"),
          ],
          outputs: [
            .geometry("geometry", "Points"),
            .number("size", "Size"),
            .number("age", "Age"),
          ],
          followsTime: true,
          work:
          { call in
            try [
              .shape(particles(call)),
              .number(.init { .each($0.attributes.numbers["size"] ?? []) }),
              .number(.init { .each($0.attributes.numbers["age"] ?? []) }),
            ]
          }),
  ]

  /// Works out where every particle is at this moment from its number alone. Nothing carries over from the frame
  /// before, so the timeline can jump anywhere and a render of one frame matches the whole shot.
  @Sendable
  private static func particles(_ call: Call) throws -> Shape
  {
    let count = min(max(call.whole("count"), 0), 1_000_000)
    let emitter = try Emitter(call)
    let flow = Flow(call)

    let all = Kraken.Nodes.fill(count) { flow.particle(UInt64($0), from: emitter) }

    var out = Shape(points: Kraken.Nodes.fill(count) { all[$0].at })
    out.attributes.numbers["size"] = Kraken.Nodes.fill(count) { all[$0].size }
    out.attributes.numbers["age"] = Kraken.Nodes.fill(count) { all[$0].age }
    out.attributes.vectors["normal"] = Kraken.Nodes.fill(count) { all[$0].way }
    return out
  }

  /// Where particles are born: on the faces of a shape, or anywhere in the box around it.
  private struct Emitter
  {
    struct Birth
    {
      var at: SIMD3<Float>
      var normal: SIMD3<Float>
    }

    private let points: [SIMD3<Float>]
    private let normals: [SIMD3<Float>]
    private let triangles: Kraken.Nodes.Triangles
    private let low: SIMD3<Float>
    private let high: SIMD3<Float>
    private let fills: Bool

    init(_ call: Call) throws
    {
      let shape = call.shape()
      points = shape.mesh.points
      guard let first = points.first else { throw Fault(why: "there is no shape for them to be born on") }

      low = points.reduce(first) { pointwiseMin($0, $1) }
      high = points.reduce(first) { pointwiseMax($0, $1) }
      fills = call.one("fill") > 0.5
      triangles = Kraken.Nodes.Triangles(shape.mesh)
      normals = fills ? [] : shape.points.normals
      if !fills, triangles.area <= 0 { throw Fault(why: "there are no faces for them to be born on") }
    }

    func birth(_ i: UInt64,
               _ seed: UInt64) -> Birth
    {
      guard fills
      else
      {
        let pick = triangles.pick(i, seed)
        let normal = pick.blend(normals)
        return Birth(at: pick.blend(points),
                     normal: Akari.Math.lengthSquared(normal) > 0 ? Akari.Math.normalize(normal) : .zero)
      }

      return Birth(at: low + (high - low) * Chance.three(i, seed),
                   normal: .zero)
    }
  }

  /// How particles move from the moment they are born.
  private struct Flow
  {
    struct Particle
    {
      var at: SIMD3<Float>
      var way: SIMD3<Float>
      var size: Float
      /// From 0 at birth to 1 at the end.
      var age: Float
    }

    private let seconds: Double
    private let life: Float
    private let velocity: SIMD3<Float>
    private let burst: Float
    private let spread: Float
    private let fall: SIMD3<Float>
    private let turbulence: Float
    private let swirl: Float
    private let seed: UInt64

    init(_ call: Call)
    {
      seconds = call.moment.seconds
      life = max(call.one("life"), 0.01)
      velocity = call.oneVector("velocity")
      burst = call.one("burst")
      spread = call.one("spread")
      fall = (call.moment.isZUp ? SIMD3(0, 0, -1) : SIMD3(0, -1, 0)) * call.one("gravity")
      turbulence = call.one("turbulence")
      swirl = max(call.one("swirl"), 0.01)
      seed = UInt64(bitPattern: Int64(call.whole("seed")))
    }

    func particle(_ i: UInt64,
                  from emitter: Emitter) -> Particle
    {
      // each one starts its life at a time of its own, and is born somewhere new every time around
      let lives = seconds / Double(life) + Double(Chance.number(i, seed &+ 1))
      let round = lives.rounded(.down)
      let age = Float(lives - round)
      let time = age * life
      let luck = Chance.mixed(seed ^ UInt64(bitPattern: Int64(round)))

      let birth = emitter.birth(i, luck)
      let start = velocity + birth.normal * burst + (Chance.three(i, luck &+ 211) * 2 - 1) * spread
      let straight = birth.at + start * time + fall * (0.5 * time * time)
      let drift = turbulence > 0 ? sway(straight) * (turbulence * min(time * 2, 1)) : .zero

      let way = start + fall * time
      return Particle(at: straight + drift,
                      way: Akari.Math.lengthSquared(way) > 1e-12 ? Akari.Math.normalize(way) : SIMD3(0, 1, 0),
                      size: min(age / 0.08, 1) * min((1 - age) / 0.15, 1),
                      age: age)
    }

    /// The push of the air at a place, which particles next to each other share.
    private func sway(_ at: SIMD3<Float>) -> SIMD3<Float>
    {
      let place = at / swirl + Float(seconds * 0.35)
      let salt = UInt32(truncatingIfNeeded: seed)
      return SIMD3(Chance.hill(place, salt),
                   Chance.hill(place, salt &+ 7919),
                   Chance.hill(place, salt &+ 15485)) * 2
    }
  }
}

private extension Kraken.Nodes.Chance
{
  /// Three numbers from zero up to one.
  static func three(_ i: UInt64,
                    _ seed: UInt64) -> SIMD3<Float>
  {
    SIMD3(number(i, seed &+ 3),
          number(i, seed &+ 5),
          number(i, seed &+ 9))
  }
}
