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

extension Kraken.Nodes
{
  /// What a geometry wire carries: a mesh with named values on its points, and copies of other shapes that are placed
  /// without being made into points.
  struct Shape
  {
    var mesh = Kraken.Modifiers.Geometry()
    var attributes = Attributes()
    var copies: [Copies] = []

    /// Loose points or a mesh made by a node, which nothing on the cage stands behind.
    init(points: [SIMD3<Float>] = [],
         counts: [Int32] = [],
         indices: [Int32] = [])
    {
      mesh = .cage(points: points,
                   counts: counts,
                   indices: indices,
                   creases: [],
                   creaseSharpness: [],
                   sharp: [])
      mesh.pointSource = [Int32](repeating: -1, count: points.count)
      mesh.faceSource = [Int32](repeating: -1, count: counts.count)
      mesh.cornerSource = [Int32](repeating: -1, count: indices.count)
    }

    init(_ mesh: Kraken.Modifiers.Geometry)
    {
      self.mesh = mesh
    }

    var isEmpty: Bool
    {
      mesh.points.isEmpty && copies.isEmpty
    }

    /// The mesh's points, for fields to be worked out over.
    var points: Domain
    {
      let mesh = mesh
      return Domain(positions: mesh.points,
                    attributes: attributes)
      {
        mesh.counts.isEmpty ? [SIMD3<Float>](repeating: SIMD3(0, 1, 0), count: mesh.points.count)
          : Kraken.Modifiers.vertexNormals(mesh)
      }
    }

    /// Runs an operation of the modifiers on the mesh, with the points' values following along.
    func through(_ change: (Kraken.Modifiers.Geometry) -> Kraken.Modifiers.Geometry) -> Shape
    {
      var input = mesh
      input.pointSource = (0 ..< Int32(mesh.points.count)).map(\.self)

      var out = self
      out.mesh = change(input)

      let kept = out.mesh.pointSource
      out.attributes = attributes.picked(kept)
      out.mesh.pointSource = kept.map { $0 < 0 ? -1 : mesh.pointSource[Int($0)] }
      return out
    }

    /// This shape and another as one.
    func joined(_ other: Shape) -> Shape
    {
      if isEmpty { return other }
      if other.isEmpty { return self }

      var out = self
      let base = Int32(mesh.points.count)
      out.mesh.points += other.mesh.points
      out.mesh.counts += other.mesh.counts
      out.mesh.indices += other.mesh.indices.map { $0 + base }
      out.mesh.pointSource += other.mesh.pointSource
      out.mesh.faceSource += other.mesh.faceSource
      out.mesh.cornerSource += other.mesh.cornerSource
      out.mesh.creases += other.mesh.creases.map { $0 + base }
      out.mesh.creaseSharpness += other.mesh.creaseSharpness
      out.mesh.sharp += other.mesh.sharp.map { $0 + base }

      out.attributes = attributes.joined(other.attributes,
                                         counts: (mesh.points.count, other.mesh.points.count))
      out.copies += other.copies
      return out
    }

    /// The shape with every point and copy moved by a placement.
    func moved(_ place: Placement) -> Shape
    {
      var out = self
      out.mesh.points = fill(mesh.points.count) { place.moving(mesh.points[$0]) }
      out.copies = copies.map { $0.moved(place) }
      return out
    }

    /// The points that are kept, and the faces that keep every one of theirs.
    func keeping(_ keeps: [Bool]) -> Shape
    {
      guard keeps.contains(false) else { return self }

      return through
      { input in
        var out = input
        out.counts = []
        out.indices = []
        out.faceSource = []
        out.cornerSource = []

        var start = 0
        for (face, count) in input.counts.enumerated()
        {
          let corners = start ..< start + Int(count)
          start += Int(count)
          guard corners.allSatisfy({ keeps[Int(input.indices[$0])] }) else { continue }

          out.counts.append(count)
          out.faceSource.append(input.faceSource[face])
          out.indices += input.indices[corners]
          out.cornerSource += input.cornerSource[corners]
        }

        return Self.dropping(out, keeps)
      }
    }

    /// Takes out the points that go, along with the creases that ran to them.
    private static func dropping(_ input: Kraken.Modifiers.Geometry,
                                 _ keeps: [Bool]) -> Kraken.Modifiers.Geometry
    {
      var places = [Int32](repeating: -1, count: input.points.count)
      var out = input
      out.points = []
      out.pointSource = []

      for (i, keep) in keeps.enumerated() where keep
      {
        places[i] = Int32(out.points.count)
        out.points.append(input.points[i])
        out.pointSource.append(input.pointSource[i])
      }

      out.indices = input.indices.map { places[Int($0)] }
      out.creases = []
      out.creaseSharpness = []
      for (edge, sharpness) in input.creaseSharpness.enumerated()
      {
        let ends = [
          places[Int(input.creases[edge * 2])],
          places[Int(input.creases[edge * 2 + 1])],
        ]
        guard !ends.contains(-1) else { continue }

        out.creases += ends
        out.creaseSharpness.append(sharpness)
      }

      out.sharp = stride(from: 0,
                         to: input.sharp.count - 1,
                         by: 2)
        .map
        {
          [
            places[Int(input.sharp[$0])],
            places[Int(input.sharp[$0 + 1])],
          ]
        }
        .filter { !$0.contains(-1) }
        .flatMap(\.self)
      return out
    }
  }

  /// Where something stands, how it is turned and how large it is.
  struct Placement
  {
    var at = SIMD3<Float>.zero
    var turn = Turn()
    var size = SIMD3<Float>(repeating: 1)

    func moving(_ point: SIMD3<Float>) -> SIMD3<Float>
    {
      turn.turning(point * size) + at
    }

    /// This placement seen from inside another.
    func inside(_ outer: Placement) -> Placement
    {
      Placement(at: outer.moving(at),
                turn: outer.turn.after(turn),
                size: size * outer.size)
    }
  }

  /// A turn as a unit quaternion, with its real part last.
  struct Turn
  {
    var parts = SIMD4<Float>(0, 0, 0, 1)

    init(parts: SIMD4<Float> = SIMD4(0, 0, 0, 1))
    {
      self.parts = parts
    }

    /// Turns about x, then y, then z, in degrees.
    init(degrees: SIMD3<Float>)
    {
      let half = degrees * (Float.pi / 360)
      let x = Turn(parts: SIMD4(sin(half.x),
                                0,
                                0,
                                cos(half.x)))
      let y = Turn(parts: SIMD4(0,
                                sin(half.y),
                                0,
                                cos(half.y)))
      let z = Turn(parts: SIMD4(0,
                                0,
                                sin(half.z),
                                cos(half.z)))
      self = z.after(y.after(x))
    }

    /// The shortest turn that points `axis` along `way`.
    init(from axis: SIMD3<Float>,
         to way: SIMD3<Float>)
    {
      let along = Akari.Math.normalize(way)
      let cosine = Akari.Math.dot(axis, along)
      if cosine < -0.9999
      {
        let side: SIMD3<Float> = abs(axis.x) < 0.9 ? SIMD3(1, 0, 0) : SIMD3(0, 1, 0)
        parts = SIMD4(Akari.Math.normalize(Akari.Math.cross(axis, side)), 0)
        return
      }

      let whole = SIMD4(Akari.Math.cross(axis, along), 1 + cosine)
      parts = whole / (whole * whole).sum().squareRoot()
    }

    var axis: SIMD3<Float>
    {
      SIMD3(parts.x, parts.y, parts.z)
    }

    func turning(_ point: SIMD3<Float>) -> SIMD3<Float>
    {
      let twice = Akari.Math.cross(axis, point) * 2
      return point + twice * parts.w + Akari.Math.cross(axis, twice)
    }

    /// The turn that does `first` and then this one.
    func after(_ first: Turn) -> Turn
    {
      let a = parts
      let b = first.parts
      let real = a.w * b.w - Akari.Math.dot(axis, first.axis)
      let rest = first.axis * a.w + axis * b.w + Akari.Math.cross(axis, first.axis)
      return Turn(parts: SIMD4(rest, real))
    }
  }

  /// One shape shown in many places. The renderer draws it from a single copy, however many there are.
  struct Copies
  {
    enum Original
    {
      indirect case shape(Shape)
      /// A prim of the scene, with everything under it.
      case prim(String)
    }

    var original: Original
    var places: [Placement]

    func moved(_ by: Placement) -> Copies
    {
      Copies(original: original,
             places: fill(places.count) { places[$0].inside(by) })
    }

    /// The copies made into points of their own. A prim of the scene can't be, so it stays a copy.
    var solid: Shape
    {
      guard case let .shape(shape) = original
      else
      {
        var out = Shape()
        out.copies = [self]
        return out
      }

      let count = shape.mesh.points.count
      var out = Shape(points: fill(count * places.count) { places[$0 / max(count, 1)].moving(shape.mesh.points[$0 % count]) },
                      counts: Array(repeatElement(shape.mesh.counts, count: places.count).joined()),
                      indices: places.indices.flatMap { copy in shape.mesh.indices.map { $0 + Int32(copy * count) } })
      out.attributes.numbers = shape.attributes.numbers.mapValues
      {
        Array(repeatElement($0,
                            count: places.count).joined())
      }
      out.attributes.vectors = shape.attributes.vectors.mapValues
      {
        Array(repeatElement($0,
                            count: places.count).joined())
      }

      return shape.copies.reduce(out)
      { whole, nested in
        places.reduce(whole) { $0.joined(nested.moved($1).solid) }
      }
    }
  }
}

extension Kraken.Nodes
{
  /// What comes out of a socket.
  enum Value
  {
    case shape(Shape)
    case number(Field<Float>)
    case vector(Field<SIMD3<Float>>)
    case text(String)

    init(_ literal: Literal)
    {
      switch literal
      {
        case .none: self = .shape(Shape())
        case let .number(value): self = .number(Field(Float(value)))
        case let .vector(value): self = .vector(Field(SIMD3<Float>(value)))
        case let .flag(value): self = .number(Field(value ? 1 : 0))
        case let .text(value): self = .text(value)
      }
    }

    var number: Field<Float>
    {
      switch self
      {
        case let .number(field): field
        case let .vector(field): field.map { $0.sum() / 3 }
        case .shape,
             .text: Field(0)
      }
    }

    var vector: Field<SIMD3<Float>>
    {
      switch self
      {
        case let .vector(field): field
        case let .number(field): field.map { SIMD3(repeating: $0) }
        case .shape,
             .text: Field(.zero)
      }
    }

    var shape: Shape
    {
      if case let .shape(shape) = self { return shape }

      return Shape()
    }

    var text: String
    {
      if case let .text(text) = self { return text }

      return ""
    }
  }

  /// The moment a graph is worked out for, and what it can reach in the scene.
  struct Moment
  {
    var frame = 0.0
    var seconds = 0.0
    /// The way up, which decides how new shapes lie.
    var isZUp = false
    /// Whether to wait for Swift nodes to compile, as a final render does, instead of showing the mesh without them.
    var waits = false
    /// Reads a mesh of the scene in the space of the mesh the graph is on.
    var mesh: @Sendable (String) -> Shape? = { _ in nil }
  }

  /// One node being worked out: what came in through each socket, and when.
  struct Call
  {
    let inputs: [String: Value]
    let moment: Moment

    func shape(_ name: String = "geometry") -> Shape
    {
      inputs[name]?.shape ?? Shape()
    }

    func number(_ name: String) -> Field<Float>
    {
      inputs[name]?.number ?? Field(0)
    }

    func vector(_ name: String) -> Field<SIMD3<Float>>
    {
      inputs[name]?.vector ?? Field(.zero)
    }

    func text(_ name: String) -> String
    {
      inputs[name]?.text ?? ""
    }

    /// A number that has to be the same everywhere, such as how many copies to make.
    func one(_ name: String) -> Float
    {
      let field = number(name)
      return field.single ?? Domain(positions: [.zero], attributes: Attributes()) { [.zero] }.column(field)[0]
    }

    func whole(_ name: String) -> Int
    {
      Int(max(min(one(name), 1e8), -1e8).rounded())
    }

    func oneVector(_ name: String) -> SIMD3<Float>
    {
      let field = vector(name)
      return field.single ?? Domain(positions: [.zero], attributes: Attributes()) { [.zero] }.column(field)[0]
    }
  }
}

// MARK: splitting

extension Kraken.Nodes.Shape
{
  /// Splits every face into one square for each of its corners. When it is smooth the points move the Catmull-Clark
  /// way, else the surface keeps its shape.
  func split(smooth: Bool) -> Self
  {
    let old = mesh
    guard !old.counts.isEmpty else { return self }

    var sources: [[Int32]] = old.points.indices.map { [Int32($0)] }
    var points = old.points
    let starts = old.faceStarts

    // the middle of every face
    let firstMiddle = points.count
    for (face, count) in old.counts.enumerated()
    {
      let corners = Array(old.indices[starts[face] ..< starts[face] + Int(count)])
      sources.append(corners)
      points.append(corners.reduce(SIMD3<Float>.zero) { $0 + old.points[Int($1)] } / Float(count))
    }

    // the middle of every edge, made the first time a face walks along it
    var edges: [SIMD2<Int32>: (point: Int32, faces: [Int32])] = [:]
    edges.reserveCapacity(old.indices.count / 2)
    var counts: [Int32] = []
    var indices: [Int32] = []
    counts.reserveCapacity(old.indices.count)
    indices.reserveCapacity(old.indices.count * 4)
    var faceSource: [Int32] = []
    var cornerSource: [Int32] = []

    func middle(_ a: Int32,
                _ b: Int32,
                _ face: Int) -> Int32
    {
      let key = SIMD2(min(a, b), max(a, b))
      if let known = edges[key]
      {
        if !known.faces.contains(Int32(face)) { edges[key]?.faces.append(Int32(face)) }
        return known.point
      }

      let made = Int32(points.count)
      points.append((old.points[Int(a)] + old.points[Int(b)]) / 2)
      sources.append([
        a,
        b,
      ])
      edges[key] = (made, [Int32(face)])
      return made
    }

    for (face, count) in old.counts.enumerated()
    {
      let size = Int(count)
      let start = starts[face]
      for k in 0 ..< size
      {
        let corner = old.indices[start + k]
        let next = middle(corner, old.indices[start + (k + 1) % size], face)
        let before = middle(old.indices[start + (k + size - 1) % size], corner, face)
        counts.append(4)
        indices += [
          corner,
          next,
          Int32(firstMiddle + face),
          before,
        ]
        faceSource.append(old.faceSource[face])
        let source = old.cornerSource[start + k]
        cornerSource += [
          source,
          source,
          source,
          source,
        ]
      }
    }

    if smooth
    {
      Self.round(&points,
                 old: old,
                 firstMiddle: firstMiddle,
                 edges: edges)
    }

    var out = self
    out.mesh = Kraken.Modifiers.Geometry(points: points,
                                         counts: counts,
                                         indices: indices,
                                         pointSource: sources.map { $0.count == 1 ? old.pointSource[Int($0[0])] : -1 },
                                         faceSource: faceSource,
                                         cornerSource: cornerSource)
    out.attributes.numbers = attributes.numbers.mapValues
    { values in
      sources.map { $0.reduce(0) { $0 + values[Int($1)] } / Float($0.count) }
    }
    out.attributes.vectors = attributes.vectors.mapValues
    { values in
      sources.map { $0.reduce(SIMD3<Float>.zero) { $0 + values[Int($1)] } / Float($0.count) }
    }
    return out
  }

  /// Moves the points of a split mesh to where Catmull-Clark puts them. Open rims follow their own curve.
  private static func round(_ points: inout [SIMD3<Float>],
                            old: Kraken.Modifiers.Geometry,
                            firstMiddle: Int,
                            edges: [SIMD2<Int32>: (point: Int32, faces: [Int32])])
  {
    let count = old.points.count
    var faceSum = [SIMD3<Float>](repeating: .zero, count: count)
    var edgeSum = faceSum
    var rimSum = faceSum
    var faces = [Float](repeating: 0, count: count)
    var spokes = faces
    var rims = faces

    var start = 0
    for (face, size) in old.counts.enumerated()
    {
      for k in start ..< start + Int(size)
      {
        faceSum[Int(old.indices[k])] += points[firstMiddle + face]
        faces[Int(old.indices[k])] += 1
      }
      start += Int(size)
    }

    for (ends, edge) in edges
    {
      let halfway = points[Int(edge.point)]
      for end in [
        Int(ends.x),
        Int(ends.y),
      ]
      {
        edgeSum[end] += halfway
        spokes[end] += 1
        if edge.faces.count == 1
        {
          rimSum[end] += halfway
          rims[end] += 1
        }
      }

      if edge.faces.count == 2
      {
        points[Int(edge.point)] = (halfway * 2 + points[firstMiddle + Int(edge.faces[0])]
          + points[firstMiddle + Int(edge.faces[1])]) / 4
      }
    }

    for i in 0 ..< count where faces[i] > 0
    {
      let here = old.points[i]
      if rims[i] > 0
      {
        // a corner that only one face holds stays where it is
        if faces[i] > 1 || rims[i] != 2 { points[i] = (rimSum[i] / rims[i] + here) / 2 }
        continue
      }

      let n = faces[i]
      points[i] = (faceSum[i] / n + edgeSum[i] / spokes[i] * 2 + here * (n - 3)) / n
    }
  }
}
