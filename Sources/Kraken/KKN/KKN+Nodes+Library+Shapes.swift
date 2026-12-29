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
  private typealias Fault = Kraken.Nodes.Fault
  private typealias Shape = Kraken.Nodes.Shape
  private typealias Value = Kraken.Nodes.Value

  // MARK: shapes to start from

  static let shapes: [Kraken.Nodes.Design] = [
    .init(id: "shape.grid",
          title: "Grid",
          category: .shape,
          summary: "a flat sheet of squares",
          inputs: [
            .number("width", "Width", 2),
            .number("depth", "Depth", 2),
            .whole("columns",
                   "Columns",
                   10,
                   in: 1 ... 500),
            .whole("rows",
                   "Rows",
                   10,
                   in: 1 ... 500),
          ],
          outputs: [.geometry()],
          work: { [.shape(grid($0))] }),
    .init(id: "shape.box",
          title: "Box",
          category: .shape,
          summary: "a box",
          inputs: [.vector("size", "Size", SIMD3(1, 1, 1))],
          outputs: [.geometry()],
          work: { [.shape(primitive(.cube, .standard, $0, by: $0.oneVector("size") / 2))] }),
    .init(id: "shape.ball",
          title: "Ball",
          category: .shape,
          summary: "a round ball",
          inputs: [
            .number("radius", "Radius", 0.5),
            .whole("segments",
                   "Segments",
                   32,
                   in: 3 ... 256),
            .whole("rings",
                   "Rings",
                   16,
                   in: 2 ... 256),
          ],
          outputs: [.geometry()],
          work:
          { call in
            var options = Kraken.AddOptions()
            options.vertices = max(call.whole("segments"), 3)
            options.rings = max(call.whole("rings"), 2)
            return [.shape(primitive(.uvsphere,
                                     options,
                                     call,
                                     by: SIMD3(repeating: call.one("radius"))))]
          }),
    .init(id: "shape.cylinder",
          title: "Cylinder",
          category: .shape,
          summary: "a drum, or a cone where its top is narrower",
          inputs: [
            .number("radius", "Radius", 0.5),
            .number("top", "Top Radius", 0.5),
            .number("height", "Height", 1),
            .whole("sides",
                   "Sides",
                   24,
                   in: 3 ... 256),
            .whole("rows",
                   "Rows",
                   1,
                   in: 1 ... 256),
          ],
          outputs: [.geometry()],
          work: { [.shape(drum($0))] }),
    .init(id: "shape.line",
          title: "Line",
          category: .shape,
          summary: "a row of points from one place to another",
          inputs: [
            .vector("from", "From"),
            .vector("to", "To", SIMD3(0, 1, 0)),
            .whole("count",
                   "Points",
                   10,
                   in: 1 ... 1000),
          ],
          outputs: [.geometry()],
          work:
          { call in
            let count = max(call.whole("count"), 1)
            let from = call.oneVector("from")
            let step = (call.oneVector("to") - from) / Float(max(count - 1, 1))
            return [.shape(Shape(points: (0 ..< count).map { from + step * Float($0) }))]
          }),
    .init(id: "shape.ring",
          title: "Ring",
          category: .shape,
          summary: "points around a circle, or up a spiral",
          inputs: [
            .number("radius", "Radius", 1),
            .number("end", "End Radius", 1),
            .number("turns", "Turns", 1),
            .number("rise", "Rise", 0),
            .whole("count",
                   "Points",
                   32,
                   in: 1 ... 2000),
          ],
          outputs: [.geometry()],
          work: { [.shape(ring($0))] }),
  ]

  /// Turns a shape modeled with z up into the way the stage stands.
  private static func standing(_ point: SIMD3<Float>,
                               isZUp: Bool) -> SIMD3<Float>
  {
    isZUp ? point : SIMD3(point.x, point.z, -point.y)
  }

  @Sendable
  private static func primitive(_ kind: Kraken.AddKind,
                                _ options: Kraken.AddOptions,
                                _ call: Call,
                                by size: SIMD3<Float>) -> Shape
  {
    let made = Kraken.PrimitiveShape.named(kind, options)
    return Shape(points: made.points.map { standing($0, isZUp: call.moment.isZUp) * size },
                 counts: made.faces.map { Int32($0.count) },
                 indices: made.faces.flatMap { $0.map(Int32.init) })
  }

  @Sendable
  private static func grid(_ call: Call) -> Shape
  {
    let columns = min(max(call.whole("columns"), 1), 4000)
    let rows = min(max(call.whole("rows"), 1), 4000)
    let size = SIMD2(call.one("width"), call.one("depth"))
    let isZUp = call.moment.isZUp
    let across = columns + 1

    let points = Kraken.Nodes.fill(across * (rows + 1))
    { i in
      let share = SIMD2(Float(i % across) / Float(columns), Float(i / across) / Float(rows)) - 0.5
      return standing(SIMD3(share.x * size.x, share.y * size.y, 0), isZUp: isZUp)
    }

    var shape = Shape(points: points,
                      counts: [Int32](repeating: 4, count: columns * rows),
                      indices: squares(across: columns,
                                       up: rows,
                                       stride: across,
                                       wraps: false))
    shape.attributes.vectors["uv"] = Kraken.Nodes.fill(points.count)
    {
      SIMD3(Float($0 % across) / Float(columns), Float($0 / across) / Float(rows), 0)
    }
    return shape
  }

  /// The corners of a sheet of squares over rows of points, which may close into a tube.
  private static func squares(across: Int,
                              up: Int,
                              stride: Int,
                              wraps: Bool) -> [Int32]
  {
    var indices: [Int32] = []
    indices.reserveCapacity(across * up * 4)
    for row in 0 ..< up
    {
      for column in 0 ..< across
      {
        let next = wraps ? (column + 1) % across : column + 1
        indices += [
          Int32(row * stride + column),
          Int32(row * stride + next),
          Int32((row + 1) * stride + next),
          Int32((row + 1) * stride + column),
        ]
      }
    }
    return indices
  }

  @Sendable
  private static func drum(_ call: Call) -> Shape
  {
    let sides = min(max(call.whole("sides"), 3), 4000)
    let rows = min(max(call.whole("rows"), 1), 4000)
    let bottom = call.one("radius")
    let top = call.one("top")
    let height = call.one("height")
    let isZUp = call.moment.isZUp

    let points = (0 ..< sides * (rows + 1)).map
    { i in
      let up = Float(i / sides) / Float(rows)
      let angle = 2 * Float.pi * Float(i % sides) / Float(sides)
      let radius = bottom + (top - bottom) * up
      return standing(SIMD3(cos(angle) * radius, sin(angle) * radius, (up - 0.5) * height), isZUp: isZUp)
    }

    let shape = Shape(points: points,
                      counts: [Int32](repeating: 4, count: sides * rows) + [
                        Int32(sides),
                        Int32(sides),
                      ],
                      indices: squares(across: sides,
                                       up: rows,
                                       stride: sides,
                                       wraps: true)
                        + (0 ..< Int32(sides)).reversed()
                        + (0 ..< Int32(sides)).map { $0 + Int32(sides * rows) })
    // a cone's top closes to a single point
    return min(bottom, top) > 1e-6 ? shape : shape.through { Kraken.Modifiers.weld($0, by: 1e-6) }
  }

  @Sendable
  private static func ring(_ call: Call) -> Shape
  {
    let count = min(max(call.whole("count"), 1), 1_000_000)
    let turns = call.one("turns")
    let radius = call.one("radius")
    let end = call.one("end")
    let rise = call.one("rise")
    let isZUp = call.moment.isZUp
    // a whole circle would put its last point on its first
    let closes = rise == 0
      && radius == end
      && turns == turns.rounded()
    let steps = Float(max(closes ? count : count - 1, 1))

    return Shape(points: Kraken.Nodes.fill(count)
    { i in
      let share = Float(i) / steps
      let angle = share * turns * 2 * .pi
      let far = radius + (end - radius) * share
      return standing(SIMD3(cos(angle) * far, sin(angle) * far, rise * share), isZUp: isZUp)
    })
  }

  // MARK: changing a mesh

  static let meshes: [Kraken.Nodes.Design] = [
    .init(id: "mesh.move",
          title: "Set Position",
          category: .mesh,
          summary: "moves each point, so a noise or a formula can shape the mesh",
          inputs: [
            .geometry(),
            .flag("selection", "Selection", true),
            .vector("offset", "Offset"),
          ],
          outputs: [.geometry()],
          work:
          { call in
            let step = call.vector("offset")
            return [.shape(offset(call) { _ in step })]
          }),
    .init(id: "mesh.displace",
          title: "Displace",
          category: .mesh,
          summary: "pushes the surface out along the way it faces",
          inputs: [
            .geometry(),
            .flag("selection", "Selection", true),
            .number("height", "Height", 0.1),
          ],
          outputs: [.geometry()],
          work:
          { call in
            let height = call.number("height")
            return [.shape(offset(call)
              { points in
                Kraken.Nodes.Field { _ in .each(points.normals) }.with(height) { $0 * $1 }
              })]
          }),
    .init(id: "mesh.transform",
          title: "Transform",
          category: .mesh,
          summary: "moves, turns and scales everything together",
          inputs: [
            .geometry(),
            .vector("move", "Move"),
            .vector("turn", "Turn"),
            .vector("scale", "Scale", SIMD3(1, 1, 1)),
          ],
          outputs: [.geometry()],
          work:
          { call in
            [.shape(call.shape().moved(Kraken.Nodes.Placement(at: call.oneVector("move"),
                                                              turn: Kraken.Nodes.Turn(degrees: call.oneVector("turn")),
                                                              size: call.oneVector("scale"))))]
          }),
    .init(id: "mesh.join",
          title: "Join",
          category: .mesh,
          summary: "puts shapes together as one",
          inputs: [
            .geometry("a", "A"),
            .geometry("b", "B"),
            .geometry("c", "C"),
            .geometry("d", "D"),
          ],
          outputs: [.geometry()],
          work: { call in [.shape([
            "a",
            "b",
            "c",
            "d",
          ].reduce(Shape()) { $0.joined(call.shape($1)) })] }),
    .init(id: "mesh.delete",
          title: "Delete",
          category: .mesh,
          summary: "takes out the points that are selected, and the faces on them",
          inputs: [
            .geometry(),
            .flag("selection", "Selection"),
          ],
          outputs: [.geometry()],
          work:
          { call in
            let shape = call.shape()
            let points = shape.points
            let goes = points.column(call.number("selection"))
            return [.shape(shape.keeping((0 ..< points.count).map { goes[$0] <= 0.5 }))]
          }),
    .init(id: "mesh.subdivide",
          title: "Subdivide",
          category: .mesh,
          summary: "splits every face into smaller ones, and rounds them off when it is smooth",
          inputs: [
            .geometry(),
            .whole("levels",
                   "Levels",
                   1,
                   in: 0 ... 6),
            .flag("smooth", "Smooth", true),
          ],
          outputs: [.geometry()],
          work:
          { call in
            let smooth = call.one("smooth") > 0.5
            let levels = min(max(call.whole("levels"), 0), 8)
            return [.shape((0 ..< levels).reduce(call.shape()) { shape, _ in shape.split(smooth: smooth) })]
          }),
    .init(id: "mesh.thicken",
          title: "Thicken",
          category: .mesh,
          summary: "gives a surface a thickness",
          inputs: [
            .geometry(),
            .number("thickness", "Thickness", 0.02),
            .number("offset",
                    "Offset",
                    -1,
                    in: -1 ... 1),
          ],
          outputs: [.geometry()],
          work: {
            [.shape(modified($0, .solidify, [
              "thickness",
              "offset",
            ]))]
          }),
    .init(id: "mesh.bevel",
          title: "Bevel",
          category: .mesh,
          summary: "rounds off the sharp edges",
          inputs: [
            .geometry(),
            .number("width", "Width", 0.02),
            .whole("segments",
                   "Segments",
                   2,
                   in: 1 ... 12),
            .number("angle",
                    "Angle",
                    30,
                    in: 0 ... 180),
          ],
          outputs: [.geometry()],
          work: {
            [.shape(modified($0, .bevel, [
              "width",
              "segments",
              "angle",
            ]))]
          }),
    .init(id: "mesh.smooth",
          title: "Smooth",
          category: .mesh,
          summary: "relaxes each point toward its neighbors",
          inputs: [
            .geometry(),
            .number("factor",
                    "Factor",
                    0.5,
                    in: 0 ... 1),
            .whole("iterations",
                   "Repeats",
                   4,
                   in: 1 ... 100),
          ],
          outputs: [.geometry()],
          work: {
            [.shape(modified($0, .smooth, [
              "factor",
              "iterations",
            ]))]
          }),
    .init(id: "mesh.weld",
          title: "Weld",
          category: .mesh,
          summary: "merges points that are closer than the distance",
          inputs: [
            .geometry(),
            .number("distance", "Distance", 0.001),
          ],
          outputs: [.geometry()],
          work:
          { call in
            let distance = call.one("distance")
            return [.shape(call.shape().through { Kraken.Modifiers.weld($0, by: distance) })]
          }),
    .init(id: "mesh.tube",
          title: "Tube",
          category: .mesh,
          summary: "runs a tube through the points in order, for ropes, rails and branches",
          inputs: [
            .geometry("geometry", "Points"),
            .number("radius", "Radius", 0.05),
            .whole("sides",
                   "Sides",
                   12,
                   in: 3 ... 128),
            .flag("closed", "Closed"),
          ],
          outputs: [.geometry()],
          work: { try [.shape(tube($0))] }),
  ]

  /// Moves the points that are selected.
  @Sendable
  private static func offset(_ call: Call,
                             along: (Kraken.Nodes.Domain) -> Kraken.Nodes.Field<SIMD3<Float>>) -> Shape
  {
    var shape = call.shape()
    let points = shape.points
    let steps = points.column(along(points))
    let selected = points.column(call.number("selection"))

    shape.mesh.points = Kraken.Nodes.fill(points.count)
    {
      selected[$0] > 0.5 ? points.positions[$0] + steps[$0] : points.positions[$0]
    }
    return shape
  }

  /// Runs one of the modifiers with its settings read from the node's sockets, which go by the same names.
  @Sendable
  private static func modified(_ call: Call,
                               _ kind: Kraken.Modifiers.Kind,
                               _ settings: [String]) -> Shape
  {
    var entry = Kraken.Modifiers.Entry(name: "node", kind: kind)
    for setting in settings
    {
      entry.values[setting] = [Double(call.one(setting))]
    }
    let ready = entry
    return call.shape().through { Kraken.Modifiers.apply(ready, to: $0) }
  }

  @Sendable
  private static func tube(_ call: Call) throws -> Shape
  {
    let line = call.shape()
    let points = line.points
    guard points.count > 1 else { throw Fault(why: "a tube needs at least two points") }

    let sides = min(max(call.whole("sides"), 3), 512)
    let closed = call.one("closed") > 0.5 && points.count > 2
    let radius = points.column(call.number("radius"))
    let frames = Kraken.Nodes.Library.frames(along: points.positions, closed: closed)

    let rings = Kraken.Nodes.fill(points.count * sides)
    { i in
      let angle = 2 * Float.pi * Float(i % sides) / Float(sides)
      let frame = frames[i / sides]
      return points.positions[i / sides] + (frame.side * cos(angle) + frame.up * sin(angle)) * radius[i / sides]
    }

    let spans = points.count - 1
    var counts = [Int32](repeating: 4, count: sides * spans)
    var indices = squares(across: sides,
                          up: spans,
                          stride: sides,
                          wraps: true)
    let last = Int32(sides * spans)
    if closed
    {
      counts += [Int32](repeating: 4, count: sides)
      for k in 0 ..< Int32(sides)
      {
        let next = (k + 1) % Int32(sides)
        indices += [
          last + k,
          last + next,
          next,
          k,
        ]
      }
    }
    else
    {
      counts += [
        Int32(sides),
        Int32(sides),
      ]
      indices += (0 ..< Int32(sides)).reversed()
      indices += (0 ..< Int32(sides)).map { last + $0 }
    }

    var out = Shape(points: rings,
                    counts: counts,
                    indices: indices)
    out.attributes = line.attributes.picked((0 ..< Int32(rings.count)).map { $0 / Int32(sides) })
    return out
  }

  /// Two directions across a line at each point, carried along it so that a tube doesn't twist.
  private static func frames(along points: [SIMD3<Float>],
                             closed: Bool) -> [(side: SIMD3<Float>, up: SIMD3<Float>)]
  {
    func way(_ i: Int) -> SIMD3<Float>
    {
      let before = i > 0 ? points[i - 1] : closed ? points[points.count - 1] : points[i]
      let after = i + 1 < points.count ? points[i + 1] : closed ? points[0] : points[i]
      let along = after - before
      return Akari.Math.lengthSquared(along) > 0 ? Akari.Math.normalize(along) : SIMD3(0, 1, 0)
    }

    let first = way(0)
    let other: SIMD3<Float> = abs(first.y) < 0.9 ? SIMD3(0, 1, 0) : SIMD3(1, 0, 0)
    var side = Akari.Math.normalize(Akari.Math.cross(other, first))

    return points.indices.map
    { i in
      let along = way(i)
      let flat = side - along * Akari.Math.dot(side, along)
      if Akari.Math.lengthSquared(flat) > 1e-12 { side = Akari.Math.normalize(flat) }
      return (side, Akari.Math.cross(along, side))
    }
  }

  // MARK: points

  static let points: [Kraken.Nodes.Design] = [
    .init(id: "points.scatter",
          title: "Scatter",
          category: .points,
          summary: "strews points over the faces",
          inputs: [
            .geometry(),
            .whole("count",
                   "Count",
                   100,
                   in: 0 ... 10000),
            .number("density",
                    "Density",
                    1,
                    in: 0 ... 1),
            .number("spacing", "Spacing", 0),
            .whole("seed", "Seed"),
          ],
          outputs: [
            .geometry("geometry", "Points"),
            .vector("normal", "Normal"),
          ],
          work:
          { call in
            try [
              .shape(scatter(call)),
              .vector(.init { .each($0.attributes.vectors["normal"] ?? $0.normals) }),
            ]
          }),
    .init(id: "points.of",
          title: "Mesh Points",
          category: .points,
          summary: "just the points of a mesh, without its faces",
          inputs: [.geometry()],
          outputs: [.geometry("geometry", "Points")],
          work:
          { call in
            let mesh = call.shape()
            let from = mesh.points
            var out = Shape(points: mesh.mesh.points)
            out.attributes = mesh.attributes
            out.attributes.vectors["normal"] = from.normals
            return [.shape(out)]
          }),
  ]

  /// Strews points over the faces by their area, thinned where the density is low.
  @Sendable
  private static func scatter(_ call: Call) throws -> Shape
  {
    let shape = call.shape()
    let triangles = Kraken.Nodes.Triangles(shape.mesh)
    guard triangles.area > 0 else { throw Fault(why: "there are no faces to scatter on") }

    let count = min(max(call.whole("count"), 0), 20_000_000)
    let seed = UInt64(bitPattern: Int64(call.whole("seed")))
    let from = shape.points
    let density = from.column(call.number("density"))

    let picks = Kraken.Nodes.fill(count) { triangles.pick(UInt64($0), seed) }
    var kept = picks.indices.filter
    { i in
      let pick = picks[i]
      let here = density[Int(pick.corners.x)] * pick.weights.x
        + density[Int(pick.corners.y)] * pick.weights.y
        + density[Int(pick.corners.z)] * pick.weights.z
      return here >= 1 || Kraken.Nodes.Chance.number(UInt64(i), seed &+ 977) < here
    }.map { picks[$0] }

    let spacing = call.one("spacing")
    if spacing > 0 { kept = spaced(kept, spacing, over: shape.mesh.points) }

    let normals = from.normals
    let chosen = kept
    var out = Shape(points: Kraken.Nodes.fill(chosen.count) { chosen[$0].blend(shape.mesh.points) })
    out.attributes.numbers = shape.attributes.numbers.mapValues { values in chosen.map { $0.blend(values) } }
    out.attributes.vectors = shape.attributes.vectors.mapValues { values in chosen.map { $0.blend(values) } }
    out.attributes.vectors["normal"] = Kraken.Nodes.fill(chosen.count)
    {
      let normal = chosen[$0].blend(normals)
      return Akari.Math.lengthSquared(normal) > 0 ? Akari.Math.normalize(normal) : SIMD3(0, 1, 0)
    }
    return out
  }

  /// Leaves out every pick that is too near one before it.
  private static func spaced(_ picks: [Kraken.Nodes.Triangles.Pick],
                             _ spacing: Float,
                             over points: [SIMD3<Float>]) -> [Kraken.Nodes.Triangles.Pick]
  {
    var cells: [SIMD3<Int32>: [SIMD3<Float>]] = [:]

    return picks.filter
    { pick in
      let point = pick.blend(points)
      let home = SIMD3<Int32>(truncatingIfNeeded: SIMD3<Int64>((point / spacing).rounded(.down)))
      for z in Int32(-1) ... 1
      {
        for y in Int32(-1) ... 1
        {
          for x in Int32(-1) ... 1
          {
            let near = cells[home &+ SIMD3(x, y, z)] ?? []
            if near.contains(where: { Akari.Math.length($0 - point) < spacing }) { return false }
          }
        }
      }

      cells[home, default: []].append(point)
      return true
    }
  }

  // MARK: instances

  static let instances: [Kraken.Nodes.Design] = [
    .init(id: "copies.place",
          title: "Copy to Points",
          category: .instances,
          summary: "places a copy at every point, drawn from one original however many there are",
          inputs: [
            .geometry("points", "Points"),
            .geometry("original", "Original"),
            .flag("align", "Stand on Surface", true),
            .vector("turn", "Turn"),
            .number("scale", "Scale", 1),
          ],
          outputs: [.geometry()],
          work: { try [.shape(place($0, of: .shape($0.shape("original"))))] }),
    .init(id: "copies.prim",
          title: "Copy Prim to Points",
          category: .instances,
          summary: "places a copy of something in the scene at every point, with its materials",
          inputs: [
            .geometry("points", "Points"),
            .text("path", "Prim"),
            .flag("align", "Stand on Surface", true),
            .vector("turn", "Turn"),
            .number("scale", "Scale", 1),
          ],
          outputs: [.geometry()],
          work:
          { call in
            let path = call.text("path")
            guard !path.isEmpty else { throw Fault(why: "pick a prim to copy") }

            return try [.shape(place(call, of: .prim(path)))]
          }),
    .init(id: "copies.solid",
          title: "Make Solid",
          category: .instances,
          summary: "turns the copies into points and faces of their own, so later nodes can change each one",
          inputs: [.geometry()],
          outputs: [.geometry()],
          work:
          { call in
            var shape = call.shape()
            let copies = shape.copies
            shape.copies = []
            return [.shape(copies.reduce(shape) { $0.joined($1.solid) })]
          }),
  ]

  @Sendable
  private static func place(_ call: Call,
                            of original: Kraken.Nodes.Copies.Original) throws -> Shape
  {
    let from = call.shape("points")
    if case let .shape(shape) = original, shape.isEmpty { throw Fault(why: "there is nothing to copy") }

    let points = from.points
    let turns = points.column(call.vector("turn"))
    let scales = points.column(call.number("scale"))
    let up: SIMD3<Float> = call.moment.isZUp ? SIMD3(0, 0, 1) : SIMD3(0, 1, 0)
    let normals = call.one("align") > 0.5 ? points.attributes.vectors["normal"] ?? points.normals : nil

    let places = Kraken.Nodes.fill(points.count)
    { i in
      let own = Kraken.Nodes.Turn(degrees: turns[i])
      let standing = normals.map { Kraken.Nodes.Turn(from: up, to: $0[i]) } ?? Kraken.Nodes.Turn()
      return Kraken.Nodes.Placement(at: points.positions[i],
                                    turn: standing.after(own),
                                    size: SIMD3(repeating: scales[i]))
    }

    var out = Shape()
    out.copies = [Kraken.Nodes.Copies(original: original, places: places)]
    return out
  }
}

extension Kraken.Nodes
{
  /// A mesh's faces as triangles, to pick places on them by their area.
  struct Triangles
  {
    struct Pick
    {
      var corners: SIMD3<Int32>
      var weights: SIMD3<Float>

      func blend(_ values: [SIMD3<Float>]) -> SIMD3<Float>
      {
        let a = values[Int(corners.x)] * weights.x
        let b = values[Int(corners.y)] * weights.y
        let c = values[Int(corners.z)] * weights.z
        return a + b + c
      }

      func blend(_ values: [Float]) -> Float
      {
        values[Int(corners.x)] * weights.x + values[Int(corners.y)] * weights.y + values[Int(corners.z)] * weights.z
      }
    }

    private var corners: [SIMD3<Int32>] = []
    /// How much area there is up to and with each triangle.
    private var reach: [Float] = []

    init(_ mesh: Kraken.Modifiers.Geometry)
    {
      var start = 0
      var total = 0.0
      for count in mesh.counts
      {
        let size = Int(count)
        for k in 1 ..< max(size - 1, 1)
        {
          let triangle = SIMD3(mesh.indices[start], mesh.indices[start + k], mesh.indices[start + k + 1])
          let a = mesh.points[Int(triangle.x)]
          let b = mesh.points[Int(triangle.y)]
          let c = mesh.points[Int(triangle.z)]
          total += Double(Akari.Math.length(Akari.Math.cross(b - a, c - a))) / 2
          corners.append(triangle)
          reach.append(Float(total))
        }
        start += size
      }
    }

    var area: Float
    {
      reach.last ?? 0
    }

    func pick(_ i: UInt64,
              _ seed: UInt64) -> Pick
    {
      let wanted = Kraken.Nodes.Chance.number(i, seed) * area
      var low = 0
      var high = reach.count - 1
      while low < high
      {
        let middle = (low + high) / 2
        if reach[middle] <= wanted { low = middle + 1 } else { high = middle }
      }

      let root = Kraken.Nodes.Chance.number(i, seed &+ 31).squareRoot()
      let along = Kraken.Nodes.Chance.number(i, seed &+ 61)
      return Pick(corners: corners[low],
                  weights: SIMD3(1 - root, root * (1 - along), root * along))
    }
  }
}
