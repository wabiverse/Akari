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
  private typealias Number = Kraken.Nodes.Field<Float>
  private typealias Vector = Kraken.Nodes.Field<SIMD3<Float>>

  static let math: [Kraken.Nodes.Design] = [
    .init(id: "math.math",
          title: "Math",
          category: .math,
          summary: "works two numbers into one",
          inputs: [
            .choice("operation", "", operations.map(\.name)),
            .number("a", "A"),
            .number("b", "B", 1),
          ],
          outputs: [.number("number", "Number")],
          work: Kraken.Nodes.Library.calculate,
          phrase: .choice("operation", Dictionary(uniqueKeysWithValues: operations.map { ($0.name, $0.phrase) }))),
    .init(id: "math.vector",
          title: "Vector Math",
          category: .math,
          summary: "works two vectors into one",
          inputs: [
            .choice("operation", "", [
              "add",
              "subtract",
              "multiply",
              "cross",
              "normalize",
              "dot",
              "length",
              "distance",
            ]),
            .vector("a", "A"),
            .vector("b", "B"),
          ],
          outputs: [
            .vector("vector", "Vector"),
            .number("number", "Number"),
          ],
          work: Kraken.Nodes.Library.calculateVectors,
          phrase: .values([
            "vector": vectorPhrase,
            "number": numberPhrase,
          ])),
    .init(id: "math.compare",
          title: "Compare",
          category: .math,
          summary: "one where it holds, zero where it doesn't",
          inputs: [
            .choice("operation", "", [
              "greater",
              "less",
              "equal",
            ]),
            .number("a", "A"),
            .number("b", "B", 0.5),
            .number("slack", "Slack", 0.001),
          ],
          outputs: [.flag("flag", "Result")],
          work: Kraken.Nodes.Library.compare,
          phrase: .choice("operation", [
            "greater": "($a > $b)",
            "less": "($a < $b)",
            "equal": "(abs($a - $b) <= $slack)",
          ])),
    .init(id: "math.map",
          title: "Map Range",
          category: .math,
          summary: "stretches one range of numbers onto another",
          inputs: [
            .number("value", "Value"),
            .number("fromLow", "From Low", 0),
            .number("fromHigh", "From High", 1),
            .number("toLow", "To Low", 0),
            .number("toHigh", "To High", 1),
            .choice("easing", "Easing", [
              "linear",
              "smooth",
            ]),
          ],
          outputs: [.number("number", "Number")],
          work: Kraken.Nodes.Library.mapRange),
    .init(id: "math.mix",
          title: "Mix",
          category: .math,
          summary: "blends from one value to another",
          inputs: [
            .number("factor",
                    "Factor",
                    0.5,
                    in: 0 ... 1),
            .vector("a", "A"),
            .vector("b", "B", SIMD3(1, 1, 1)),
          ],
          outputs: [
            .vector("vector", "Vector"),
            .number("number", "Number"),
          ],
          work:
          { call in
            let ends = call.vector("a").with(call.vector("b")) { ($0, $1 - $0) }
            let mixed = ends.with(call.number("factor")) { $0.0 + $0.1 * $1 }
            return [
              .vector(mixed),
              .number(mixed.map { $0.sum() / 3 }),
            ]
          }),
    .init(id: "math.combine",
          title: "Combine",
          category: .math,
          summary: "makes a vector from three numbers",
          inputs: [
            .number("x", "X"),
            .number("y", "Y"),
            .number("z", "Z"),
          ],
          outputs: [.vector("vector", "Vector")],
          work:
          { call in
            let flat = call.number("x").with(call.number("y")) { SIMD2($0, $1) }
            return [.vector(flat.with(call.number("z")) { SIMD3($0, $1) })]
          },
          phrase: .value("Vec3($x, $y, $z)")),
    .init(id: "math.separate",
          title: "Separate",
          category: .math,
          summary: "takes a vector apart into its three numbers",
          inputs: [.vector("vector", "Vector")],
          outputs: [
            .number("x", "X"),
            .number("y", "Y"),
            .number("z", "Z"),
          ],
          work:
          { call in
            let vector = call.vector("vector")
            return [
              .number(vector.map(\.x)),
              .number(vector.map(\.y)),
              .number(vector.map(\.z)),
            ]
          },
          phrase: .values([
            "x": "$vector.x",
            "y": "$vector.y",
            "z": "$vector.z",
          ])),
    .init(id: "math.switch",
          title: "Switch",
          category: .math,
          summary: "one value or the other",
          inputs: [
            .flag("on", "On"),
            .vector("no", "Off"),
            .vector("yes", "On"),
          ],
          outputs: [
            .vector("vector", "Vector"),
            .number("number", "Number"),
          ],
          work:
          { call in
            let ends = call.vector("no").with(call.vector("yes")) { ($0, $1) }
            let picked = ends.with(call.number("on")) { $1 > 0.5 ? $0.1 : $0.0 }
            return [
              .vector(picked),
              .number(picked.map { $0.sum() / 3 }),
            ]
          }),
  ]

  /// What the math node can do, with how each reads in Swift.
  private static let operations: [(name: String, phrase: String, work: @Sendable (Float, Float) -> Float)] = [
    ("add", "($a + $b)", { $0 + $1 }),
    ("subtract", "($a - $b)", { $0 - $1 }),
    ("multiply", "($a * $b)", { $0 * $1 }),
    ("divide", "($b == 0 ? 0 : $a / $b)", { $1 == 0 ? 0 : $0 / $1 }),
    ("power", "pow($a, $b)", { pow($0, $1) }),
    ("minimum", "min($a, $b)", { min($0, $1) }),
    ("maximum", "max($a, $b)", { max($0, $1) }),
    ("sine", "(sin($a) * $b)", { sin($0) * $1 }),
    ("cosine", "(cos($a) * $b)", { cos($0) * $1 }),
    ("absolute", "abs($a)", { a, _ in abs(a) }),
    ("round", "($a).rounded()", { a, _ in a.rounded() }),
    ("remainder", "($b == 0 ? 0 : $a - $b * ($a / $b).rounded(.down))", { $1 == 0 ? 0 : $0 - $1 * ($0 / $1).rounded(.down) }),
    ("snap", "($b == 0 ? $a : ($a / $b).rounded() * $b)", { $1 == 0 ? $0 : ($0 / $1).rounded() * $1 }),
  ]

  /// How the vector math reads in Swift, by the operation that is picked.
  private static let vectorPhrase = """
    {operation:add=($a + $b)|subtract=($a - $b)|multiply=($a * $b)|cross=($a).cross($b)|normalize=($a).normalized|*=Vec3(repeating: $a.dot($b))}
    """
  private static let numberPhrase = "{operation:dot=($a).dot($b)|distance=($a).distance(to: $b)|*=($a).length}"

  @Sendable
  private static func calculate(_ call: Kraken.Nodes.Call) throws -> [Kraken.Nodes.Value]
  {
    let name = call.text("operation")
    guard let operation = operations.first(where: { $0.name == name })
    else { throw Kraken.Nodes.Fault(why: "there is no operation called \(name)") }

    return [.number(call.number("a").with(call.number("b"), operation.work))]
  }

  @Sendable
  private static func calculateVectors(_ call: Kraken.Nodes.Call) -> [Kraken.Nodes.Value]
  {
    let a = call.vector("a")
    let b = call.vector("b")

    func vector(_ field: Vector) -> [Kraken.Nodes.Value]
    {
      [
        .vector(field),
        .number(field.map { Akari.Math.length($0) }),
      ]
    }

    func number(_ field: Number) -> [Kraken.Nodes.Value]
    {
      [
        .vector(field.map { SIMD3(repeating: $0) }),
        .number(field),
      ]
    }

    return switch call.text("operation")
    {
      case "subtract": vector(a.with(b) { $0 - $1 })
      case "multiply": vector(a.with(b) { $0 * $1 })
      case "cross": vector(a.with(b) { Akari.Math.cross($0, $1) })
      case "normalize": vector(a.map { Akari.Math.lengthSquared($0) > 0 ? Akari.Math.normalize($0) : .zero })
      case "dot": number(a.with(b) { Akari.Math.dot($0, $1) })
      case "length": number(a.map { Akari.Math.length($0) })
      case "distance": number(a.with(b) { Akari.Math.length($0 - $1) })
      default: vector(a.with(b) { $0 + $1 })
    }
  }

  @Sendable
  private static func compare(_ call: Kraken.Nodes.Call) -> [Kraken.Nodes.Value]
  {
    let a = call.number("a")
    let b = call.number("b")
    let slack = call.one("slack")

    return switch call.text("operation")
    {
      case "less": [.number(a.with(b) { $0 < $1 ? 1 : 0 })]
      case "equal": [.number(a.with(b) { abs($0 - $1) <= slack ? 1 : 0 })]
      default: [.number(a.with(b) { $0 > $1 ? 1 : 0 })]
    }
  }

  @Sendable
  private static func mapRange(_ call: Kraken.Nodes.Call) -> [Kraken.Nodes.Value]
  {
    let from = call.number("fromLow").with(call.number("fromHigh")) { SIMD2($0, $1 == $0 ? 1 : 1 / ($1 - $0)) }
    let to = call.number("toLow").with(call.number("toHigh")) { SIMD2($0, $1 - $0) }
    let isSmooth = call.text("easing") == "smooth"

    let along = call.number("value").with(from)
    { value, from in
      let t = min(max((value - from.x) * from.y, 0), 1)
      return isSmooth ? t * t * (3 - 2 * t) : t
    }
    return [.number(along.with(to) { $1.x + $1.y * $0 })]
  }
}

// MARK: textures

extension Kraken.Nodes.Library
{
  static let textures: [Kraken.Nodes.Design] = [
    .init(id: "tex.noise",
          title: "Noise",
          category: .texture,
          summary: "soft random hills, layered finer and finer",
          inputs: [
            .vector("position", "Position"),
            .number("scale", "Scale", 1),
            .whole("detail",
                   "Detail",
                   3,
                   in: 1 ... 10),
            .number("roughness",
                    "Roughness",
                    0.5,
                    in: 0 ... 1),
            .whole("seed", "Seed"),
          ],
          outputs: [
            .number("number", "Number"),
            .vector("vector", "Vector"),
          ],
          work: Kraken.Nodes.Library.noise),
    .init(id: "tex.cells",
          title: "Cells",
          category: .texture,
          summary: "a pattern of cells, as in cracked mud or cobbles",
          inputs: [
            .vector("position", "Position"),
            .number("scale", "Scale", 1),
            .number("jitter",
                    "Jitter",
                    1,
                    in: 0 ... 1),
            .whole("seed", "Seed"),
          ],
          outputs: [
            .number("distance", "Distance"),
            .number("edge", "Edge"),
            .number("cell", "Cell"),
          ],
          work: Kraken.Nodes.Library.cells),
  ]

  /// Where a texture is read: what is plugged in, or each point's own place when nothing is.
  private static func places(_ call: Kraken.Nodes.Call) -> Vector
  {
    let scale = call.number("scale")
    let given = call.vector("position")
    let places = given.single == .zero ? Vector { .each($0.positions) } : given
    return places.with(scale) { $0 * $1 }
  }

  @Sendable
  private static func noise(_ call: Kraken.Nodes.Call) -> [Kraken.Nodes.Value]
  {
    let layers = min(max(call.whole("detail"), 1), 10)
    let roughness = call.one("roughness")
    let seed = UInt32(truncatingIfNeeded: call.whole("seed"))
    let places = places(call)

    return [
      .number(places.map { Kraken.Nodes.Chance.hills($0, layers, roughness, seed) }),
      .vector(places.map
      {
        SIMD3(Kraken.Nodes.Chance.hills($0,
                                        layers,
                                        roughness,
                                        seed),
              Kraken.Nodes.Chance.hills($0,
                                        layers,
                                        roughness,
                                        seed &+ 7919),
              Kraken.Nodes.Chance.hills($0,
                                        layers,
                                        roughness,
                                        seed &+ 15485))
      }),
    ]
  }

  @Sendable
  private static func cells(_ call: Kraken.Nodes.Call) -> [Kraken.Nodes.Value]
  {
    let jitter = call.one("jitter")
    let seed = UInt32(truncatingIfNeeded: call.whole("seed"))
    let found = places(call).map { Kraken.Nodes.Chance.cell($0, jitter, seed) }

    return [
      .number(found.map(\.x)),
      .number(found.map { $0.y - $0.x }),
      .number(found.map(\.z)),
    ]
  }
}

extension Kraken.Nodes
{
  /// Numbers that look random and are the same every time.
  enum Chance
  {
    @inline(__always)
    static func mixed(_ value: UInt64) -> UInt64
    {
      var x = value &+ 0x9E37_79B9_7F4A_7C15
      x = (x ^ (x >> 30)) &* 0xBF58_476D_1CE4_E5B9
      x = (x ^ (x >> 27)) &* 0x94D0_49BB_1331_11EB
      return x ^ (x >> 31)
    }

    /// From zero up to one.
    @inline(__always)
    static func number(_ i: UInt64,
                       _ seed: UInt64) -> Float
    {
      Float(mixed(i &+ mixed(seed)) >> 40) / Float(1 << 24)
    }

    @inline(__always)
    private static func corner(_ cell: SIMD3<Int32>,
                               _ seed: UInt32) -> UInt32
    {
      var h = seed
      h ^= UInt32(bitPattern: cell.x) &* 0x8DA6_B343
      h ^= UInt32(bitPattern: cell.y) &* 0xD816_3841
      h ^= UInt32(bitPattern: cell.z) &* 0xCB1A_B31F
      h = (h ^ (h >> 13)) &* 0x5BD1_E995
      return h ^ (h >> 15)
    }

    /// How far the slope at a grid corner has risen at an offset from it.
    @inline(__always)
    private static func slope(_ hash: UInt32,
                              _ d: SIMD3<Float>) -> Float
    {
      let h = hash & 15
      let u = h < 8 ? d.x : d.y
      let v = h < 4 ? d.y : (h == 12 || h == 14 ? d.x : d.z)
      return (h & 1 == 0 ? u : -u) + (h & 2 == 0 ? v : -v)
    }

    /// One layer of smooth hills, from about minus one to one.
    @inline(__always)
    static func hill(_ p: SIMD3<Float>,
                     _ seed: UInt32) -> Float
    {
      let base = p.rounded(.down)
      let cell = SIMD3<Int32>(truncatingIfNeeded: SIMD3<Int64>(base))
      let f = p - base
      let u = f * f * f * (f * (f * 6 - 15) + 10)

      @inline(__always)
      func at(_ x: Int32,
              _ y: Int32,
              _ z: Int32) -> Float
      {
        slope(corner(cell &+ SIMD3(x, y, z), seed), f - SIMD3(Float(x), Float(y), Float(z)))
      }

      @inline(__always)
      func mix(_ a: Float,
               _ b: Float,
               _ t: Float) -> Float
      {
        a + (b - a) * t
      }

      let near = mix(mix(at(0, 0, 0), at(1, 0, 0), u.x), mix(at(0, 1, 0), at(1, 1, 0), u.x), u.y)
      let far = mix(mix(at(0, 0, 1), at(1, 0, 1), u.x), mix(at(0, 1, 1), at(1, 1, 1), u.x), u.y)
      return mix(near, far, u.z)
    }

    /// Hills with finer and finer ones on top.
    static func hills(_ p: SIMD3<Float>,
                      _ layers: Int,
                      _ roughness: Float,
                      _ seed: UInt32) -> Float
    {
      var sum: Float = 0
      var weight: Float = 1
      var total: Float = 0
      var place = p
      for layer in 0 ..< layers
      {
        sum += hill(place, seed &+ UInt32(layer)) * weight
        total += weight
        weight *= roughness
        place = place * 2 + 17.3
      }
      return total > 0 ? sum / total : 0
    }

    /// How far the nearest cell's middle is, then the next nearest, then a number all of the cell shares.
    static func cell(_ p: SIMD3<Float>,
                     _ jitter: Float,
                     _ seed: UInt32) -> SIMD3<Float>
    {
      let base = p.rounded(.down)
      let home = SIMD3<Int32>(truncatingIfNeeded: SIMD3<Int64>(base))
      var nearest = Float.infinity
      var next = Float.infinity
      var owner: UInt32 = 0

      for z in Int32(-1) ... 1
      {
        for y in Int32(-1) ... 1
        {
          for x in Int32(-1) ... 1
          {
            let step = SIMD3(x, y, z)
            let hash = corner(home &+ step, seed)
            let spread = SIMD3(Float(hash & 1023), Float((hash >> 10) & 1023), Float((hash >> 20) & 1023)) / 1023
            let middle = base + SIMD3<Float>(step) + 0.5 + (spread - 0.5) * jitter
            let distance = Akari.Math.length(middle - p)
            if distance < nearest
            {
              next = nearest
              nearest = distance
              owner = hash
            }
            else if distance < next { next = distance }
          }
        }
      }
      return SIMD3(nearest, next, Float(owner >> 8) / Float(1 << 24))
    }
  }
}
