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

extension Kraken.Nodes
{
  /// Every node there is, by what it is for.
  enum Library
  {
    static let geometry: [Design] = inputs + shapes + text + meshes + points + particles + instances + attributes + math + textures + code
    static let game: [Design] = events + logic + actions + state + math.filter { $0.phrase != nil }

    private static let known = Dictionary((geometry + game + material + converters).map { ($0.id, $0) }) { first, _ in first }

    static func design(_ id: String) -> Design?
    {
      known[id]
    }
  }
}

// MARK: inputs

private extension Kraken.Nodes.Library
{
  static let inputs: [Kraken.Nodes.Design] = [
    .init(id: "geo.position",
          title: "Position",
          category: .input,
          summary: "where each point is",
          outputs: [.vector("vector", "Position")],
          work: { _ in [.vector(.init { .each($0.positions) })] }),
    .init(id: "geo.normal",
          title: "Normal",
          category: .input,
          summary: "the way the surface faces at each point",
          outputs: [.vector("vector", "Normal")],
          work: { _ in [.vector(.init { .each($0.attributes.vectors["normal"] ?? $0.normals) })] }),
    .init(id: "geo.index",
          title: "Index",
          category: .input,
          summary: "each point's place in the list, from zero",
          outputs: [.number("number", "Index")],
          work: { _ in [.number(.init { domain in .each(Kraken.Nodes.fill(domain.count) { Float($0) }) })] }),
    .init(id: "geo.random",
          title: "Random",
          category: .input,
          summary: "a number for each point that looks picked by chance, and stays the same every time",
          inputs: [
            .number("low", "Low", 0),
            .number("high", "High", 1),
            .whole("seed", "Seed", 0),
          ],
          outputs: [
            .number("number", "Number"),
            .vector("vector", "Vector"),
          ],
          work: Kraken.Nodes.Library.random),
    .init(id: "geo.time",
          title: "Time",
          category: .input,
          summary: "the time on the timeline, for shapes that move",
          outputs: [
            .number("seconds", "Seconds"),
            .number("frame", "Frame"),
          ],
          followsTime: true,
          work: {
            [
              .number(.init(Float($0.moment.seconds))),
              .number(.init(Float($0.moment.frame))),
            ]
          }),
    .init(id: "geo.number",
          title: "Number",
          category: .input,
          summary: "one number to use in several places",
          inputs: [.number("value", "Value", 1)],
          outputs: [.number("number", "Number")],
          work: { [.number($0.number("value"))] },
          phrase: .value("$value")),
    .init(id: "geo.vector",
          title: "Vector",
          category: .input,
          summary: "one vector to use in several places",
          inputs: [.vector("value", "Value")],
          outputs: [.vector("vector", "Vector")],
          work: { [.vector($0.vector("value"))] },
          phrase: .value("$value")),
    .init(id: "geo.color",
          title: "Color",
          category: .input,
          summary: "one color to use in several places",
          inputs: [.color("value", "Color")],
          outputs: [.color("color", "Color")],
          work: { [.vector($0.vector("value"))] }),
    .init(id: "geo.scene",
          title: "Scene Mesh",
          category: .input,
          summary: "another mesh of the scene, where it stands",
          inputs: [.text("path", "Mesh")],
          outputs: [.geometry()],
          readsScene: true,
          work: Kraken.Nodes.Library.sceneMesh),
  ]

  @Sendable
  static func random(_ call: Kraken.Nodes.Call) -> [Kraken.Nodes.Value]
  {
    let seed = UInt64(bitPattern: Int64(call.whole("seed")))
    let span = call.number("low").with(call.number("high")) { SIMD2($0, $1 - $0) }

    let number = Kraken.Nodes.Field<Float>
    { domain in
      let span = domain.column(span)
      return .each(Kraken.Nodes.fill(domain.count) { span[$0].x + span[$0].y * Kraken.Nodes.Chance.number(UInt64($0), seed) })
    }
    let vector = Kraken.Nodes.Field<SIMD3<Float>>
    { domain in
      let span = domain.column(span)
      return .each(Kraken.Nodes.fill(domain.count)
      { i in
        let picked = SIMD3(Kraken.Nodes.Chance.number(UInt64(i), seed &+ 101),
                           Kraken.Nodes.Chance.number(UInt64(i), seed &+ 211),
                           Kraken.Nodes.Chance.number(UInt64(i), seed &+ 307))
        return span[i].x + span[i].y * picked
      })
    }
    return [
      .number(number),
      .vector(vector),
    ]
  }

  @Sendable
  static func sceneMesh(_ call: Kraken.Nodes.Call) throws -> [Kraken.Nodes.Value]
  {
    let path = call.text("path")
    guard !path.isEmpty else { throw Kraken.Nodes.Fault(why: "pick a mesh of the scene") }
    guard let shape = call.moment.mesh(path) else { throw Kraken.Nodes.Fault(why: "there is no mesh at \(path)") }

    return [.shape(shape)]
  }
}

// MARK: attributes

private extension Kraken.Nodes.Library
{
  static let attributes: [Kraken.Nodes.Design] = [
    .init(id: "geo.store",
          title: "Store Value",
          category: .attribute,
          summary: "gives every point a named value that later nodes can read",
          inputs: [
            .geometry(),
            .text("name", "Name", "value"),
            .number("value", "Value"),
          ],
          outputs: [.geometry()],
          work: { store($0, asVector: false) }),
    .init(id: "geo.storeVector",
          title: "Store Vector",
          category: .attribute,
          summary: "gives every point a named vector that later nodes can read",
          inputs: [
            .geometry(),
            .text("name", "Name", "vector"),
            .vector("value", "Value"),
          ],
          outputs: [.geometry()],
          work: { store($0, asVector: true) }),
    .init(id: "geo.stored",
          title: "Stored Value",
          category: .attribute,
          summary: "a value that was stored on the points",
          inputs: [.text("name", "Name", "value")],
          outputs: [
            .number("number", "Number"),
            .vector("vector", "Vector"),
          ],
          work: Kraken.Nodes.Library.stored),
    .init(id: "geo.paint",
          title: "Set Color",
          category: .attribute,
          summary: "colors the points",
          inputs: [
            .geometry(),
            .color("color", "Color"),
          ],
          outputs: [.geometry()],
          work:
          { call in
            var shape = call.shape()
            let points = shape.points
            shape.attributes.vectors["color"] = points.column(call.vector("color")).values(points.count)
            return [.shape(shape)]
          }),
  ]

  @Sendable
  static func store(_ call: Kraken.Nodes.Call,
                    asVector: Bool) -> [Kraken.Nodes.Value]
  {
    var shape = call.shape()
    let name = call.text("name")
    let points = shape.points
    if asVector
    {
      shape.attributes.vectors[name] = points.column(call.vector("value")).values(points.count)
    }
    else
    {
      shape.attributes.numbers[name] = points.column(call.number("value")).values(points.count)
    }
    return [.shape(shape)]
  }

  @Sendable
  static func stored(_ call: Kraken.Nodes.Call) -> [Kraken.Nodes.Value]
  {
    let name = call.text("name")
    return [
      .number(.init
      { domain in
        if let numbers = domain.attributes.numbers[name] { return .each(numbers) }

        return domain.attributes.vectors[name].map { .each($0.map { $0.sum() / 3 }) } ?? .same(0)
      }),
      .vector(.init
      { domain in
        if let vectors = domain.attributes.vectors[name] { return .each(vectors) }

        return domain.attributes.numbers[name].map { .each($0.map { SIMD3(repeating: $0) }) } ?? .same(.zero)
      }),
    ]
  }
}

// MARK: code

private extension Kraken.Nodes.Library
{
  static let code: [Kraken.Nodes.Design] = [
    // its sockets come from its own code, and the runner calls what that compiled to
    .init(id: "geo.swift",
          title: "Swift",
          category: .code,
          summary: "runs your own Swift for every point, compiled to native code",
          inputs: [.geometry()],
          outputs: [.geometry()]),
  ]
}
