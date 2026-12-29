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

extension Kraken
{
  /// Cuts edges or points off a polygon mesh. Each beveled edge becomes a strip of faces between the two faces it
  /// joined, and the corners where strips meet, or a point beveled alone, close into a cap.
  enum Bevel
  {
    /// How the width is measured: square to the beveled edge, or as a share of the edges it slides along.
    enum WidthType: Int,
      CaseIterable
    {
      case offset
      case percent

      var label: String
      {
        switch self
        {
          case .offset: "Offset"
          case .percent: "Percent"
        }
      }
    }

    struct Settings: Equatable
    {
      var width: Float = 0.1
      var widthType: WidthType = .offset
      var segments = 1
      /// 0 is hollow, 0.25 is flat, 0.5 is round, and 1 is square.
      var profile: Float = 0.5
      var vertices = false
      /// Keeps a width from running past the middle of the edges it slides along.
      var clamp = true
    }

    struct Result
    {
      /// Every point, with the input's points first and the new ones after them.
      var points: [SIMD3<Float>]
      /// The input point each point came from.
      var pointSource: [Int]
      /// The indices of the input faces that changed.
      var replaced: [Int] = []
      /// What each replaced face became, in the same order.
      var rebuilt: [[Int]] = []
      /// For each rebuilt corner, the input corner of its face that it came from.
      var rebuiltCorners: [[Int]] = []
      /// The strips and caps the bevel made.
      var made: [[Int]] = []
    }

    /// A point and a pair it belongs to: a face, a neighbor, or the two ends of a profile.
    private struct Key: Hashable
    {
      let v: Int
      let a: Int
      let b: Int
    }

    private static func length(_ v: SIMD3<Float>) -> Float
    {
      (v * v).sum().squareRoot()
    }

    private static func unit(_ v: SIMD3<Float>) -> SIMD3<Float>
    {
      let l = length(v)
      return l > 1e-12 ? v / l : .zero
    }

    private static func cross(_ a: SIMD3<Float>,
                              _ b: SIMD3<Float>) -> SIMD3<Float>
    {
      SIMD3(a.y * b.z - a.z * b.y,
            a.z * b.x - a.x * b.z,
            a.x * b.y - a.y * b.x)
    }

    static func normal(_ face: [Int],
                       _ points: [SIMD3<Float>]) -> SIMD3<Float>
    {
      var n = SIMD3<Float>.zero
      for i in face.indices
      {
        let a = points[face[i]]
        let b = points[face[(i + 1) % face.count]]
        n += SIMD3((a.y - b.y) * (a.z + b.z),
                   (a.z - b.z) * (a.x + b.x),
                   (a.x - b.x) * (a.y + b.y))
      }
      return unit(n)
    }

    /// Returns a ring without any point repeated next to itself.
    private static func dedupe(_ ring: [Int]) -> [Int]
    {
      var out: [Int] = []
      for i in ring where out.last != i
      {
        out.append(i)
      }
      while out.count > 1, out.first == out.last
      {
        out.removeLast()
      }
      return out
    }

    /// Bevels `edges`, or the points `verts` when the settings bevel points alone.
    static func apply(points input: [SIMD3<Float>],
                      faces: [[Int]],
                      edges chosen: Set<Edge>,
                      verts: Set<Int>,
                      _ settings: Settings) -> Result
    {
      var points = input
      var source = Array(input.indices)
      func add(_ p: SIMD3<Float>,
               from v: Int) -> Int
      {
        points.append(p)
        source.append(v)
        return points.count - 1
      }

      // An edge bevels only when it lies between two faces.
      var around: [Edge: [Int]] = [:]
      for (f, face) in faces.enumerated()
      {
        for e in EditMesh.edges(of: face)
        {
          around[e, default: []].append(f)
        }
      }
      let beveled = settings.vertices ? Set<Edge>() : chosen.filter { around[$0]?.count == 2 }
      let touched = settings.vertices ? verts : Set(beveled.flatMap { [$0.a, $0.b] })
      guard !touched.isEmpty, settings.width > 0
      else
      {
        return Result(points: input,
                      pointSource: source)
      }

      func reach(_ along: Float,
                 _ sine: Float) -> Float
      {
        let d = settings.widthType == .percent ? settings.width * along : settings.width / max(sine, 0.2)
        return settings.clamp ? min(d, along * 0.45) : d
      }

      func corner(_ face: [Int],
                  _ i: Int) -> (prev: Int, next: Int)
      {
        (face[(i + face.count - 1) % face.count], face[(i + 1) % face.count])
      }

      // A face beside one beveled edge slides its corner along its other edge, as far as keeps the width.
      var slideReach: [Key: Float] = [:]
      for face in faces
      {
        for i in face.indices where touched.contains(face[i])
        {
          let v = face[i]
          let (p, n) = corner(face, i)
          let inside = beveled.contains(Edge(p, v))
          let outside = beveled.contains(Edge(v, n))
          guard inside != outside else { continue }

          let a = input[p] - input[v]
          let b = input[n] - input[v]
          let sine = length(cross(unit(a), unit(b)))
          let toward = outside ? p : n
          let key = Key(v: v,
                        a: toward,
                        b: toward)
          slideReach[key] = max(slideReach[key] ?? 0, reach(length(outside ? a : b), sine))
        }
      }

      var slides: [Key: Int] = [:]
      func slide(_ v: Int,
                 _ u: Int) -> Int
      {
        let key = Key(v: v,
                      a: u,
                      b: u)
        if let found = slides[key] { return found }

        let d = input[u] - input[v]
        let made = add(input[v] + unit(d) * (slideReach[key] ?? reach(length(d), 1)),
                       from: v)
        slides[key] = made
        return made
      }

      var result = Result(points: [],
                          pointSource: [])
      // The points each face put at each touched corner, in order from its previous edge to its next.
      var cornerPoints: [Key: [Int]] = [:]
      for (f, face) in faces.enumerated() where face.contains(where: touched.contains)
      {
        var ring: [Int] = []
        var from: [Int] = []
        for i in face.indices
        {
          let v = face[i]
          guard touched.contains(v)
          else
          {
            ring.append(v)
            from.append(i)
            continue
          }

          let (p, n) = corner(face, i)
          let inside = beveled.contains(Edge(p, v))
          let outside = beveled.contains(Edge(v, n))
          var here: [Int]
          if inside, outside
          {
            // Between two beveled edges, the corner moves into the face, with the width taken from both edges.
            let a = input[p] - input[v]
            let b = input[n] - input[v]
            let shorter = min(length(a), length(b))
            let sine = length(cross(unit(a), unit(b)))
            var t = settings.widthType == .percent ? settings.width * shorter : settings.width / max(sine, 0.2)
            if settings.clamp { t = min(t, shorter * 0.45) }
            here = [add(input[v] + (unit(a) + unit(b)) * t,
                        from: v)]
          }
          else if outside
          {
            here = [slide(v, p)]
          }
          else if inside
          {
            here = [slide(v, n)]
          }
          else
          {
            here = [
              slide(v, p),
              slide(v, n),
            ]
          }

          cornerPoints[Key(v: v,
                           a: f,
                           b: f)] = here
          ring += here
          from += Array(repeating: i,
                        count: here.count)
        }

        result.replaced.append(f)
        result.rebuilt.append(ring)
        result.rebuiltCorners.append(from)
      }

      // Make the points across a strip's end, with its profile bending from hollow through flat and round to square.
      let segments = max(settings.segments, 1)
      var chains: [Key: [Int]] = [:]
      func chain(_ v: Int,
                 _ l: Int,
                 _ r: Int) -> [Int]
      {
        guard l != r else { return [l] }
        guard segments > 1
        else
        {
          return [
            l,
            r,
          ]
        }

        let key = Key(v: v,
                      a: min(l, r),
                      b: max(l, r))
        var ordered = chains[key] ?? []
        if ordered.isEmpty
        {
          let lo = points[key.a]
          let hi = points[key.b]
          let middle = (lo + hi) * 0.5
          let control = middle + (input[v] - middle) * (4 * settings.profile - 1)
          ordered = [key.a]
          for k in 1 ..< segments
          {
            let t = Float(k) / Float(segments)
            let s = 1 - t
            ordered.append(add(lo * (s * s) + control * (2 * s * t) + hi * (t * t),
                               from: v))
          }
          ordered.append(key.b)
          chains[key] = ordered
        }
        return l == key.a ? ordered : ordered.reversed()
      }

      for e in beveled.sorted(by: { ($0.a, $0.b) < ($1.a, $1.b) })
      {
        guard let pair = around[e] else { continue }

        // The first face runs from a to b, and the strip runs back along it.
        let face = faces[pair[0]]
        let i = face.firstIndex(of: e.a) ?? 0
        let first = face[(i + 1) % face.count] == e.b ? pair[0] : pair[1]
        let second = first == pair[0] ? pair[1] : pair[0]
        guard let la = cornerPoints[Key(v: e.a,
                                        a: first,
                                        b: first)]?.last,
          let lb = cornerPoints[Key(v: e.b,
                                    a: first,
                                    b: first)]?.first,
          let ra = cornerPoints[Key(v: e.a,
                                    a: second,
                                    b: second)]?.first,
          let rb = cornerPoints[Key(v: e.b,
                                    a: second,
                                    b: second)]?.last else { continue }

        let start = chain(e.a, la, ra)
        let end = chain(e.b, lb, rb)
        guard start.count == end.count, start.count > 1 else { continue }

        for k in 0 ..< start.count - 1
        {
          let quad = dedupe([
            end[k],
            start[k],
            start[k + 1],
            end[k + 1],
          ])
          if quad.count >= 3 { result.made.append(quad) }
        }
      }

      // Walking the faces around each touched point gathers the points that ring it, which close into a cap.
      var cornersAt: [Int: [(f: Int, prev: Int, next: Int)]] = [:]
      for (f, face) in faces.enumerated()
      {
        for i in face.indices where touched.contains(face[i])
        {
          let (p, n) = corner(face, i)
          cornersAt[face[i], default: []].append((f, p, n))
        }
      }
      for v in touched.sorted()
      {
        guard let corners = cornersAt[v], corners.count >= 2 else { continue }

        var byPrev: [Int: Int] = [:]
        for (k, c) in corners.enumerated()
        {
          byPrev[c.prev] = k
        }
        // A point on the open edge of the mesh has no way around it.
        guard corners.allSatisfy({ byPrev[$0.next] != nil }) else { continue }

        var ring: [Int] = []
        var k = 0
        for _ in corners.indices
        {
          let c = corners[k]
          let here = cornerPoints[Key(v: v,
                                      a: c.f,
                                      b: c.f)] ?? []
          ring += here
          guard let next = byPrev[c.next] else { break }

          let there = cornerPoints[Key(v: v,
                                       a: corners[next].f,
                                       b: corners[next].f)] ?? []
          if beveled.contains(Edge(v, c.next)), let l = here.last, let r = there.first
          {
            ring += chain(v, l, r).dropFirst().dropLast()
          }
          k = next
          if k == 0 { break }
        }

        let cap = dedupe(ring)
        guard cap.count >= 3, Set(cap).count == cap.count else { continue }

        let outward = corners.reduce(SIMD3<Float>.zero) { $0 + normal(faces[$1.f], input) }
        let facing = (normal(cap, points) * outward).sum()
        result.made.append(facing < 0 ? cap.reversed() : cap)
      }

      result.points = points
      result.pointSource = source
      return result
    }
  }
}

extension Kraken.Bevel
{
  /// The settings the last bevel used, which the next bevel starts from.
  @MainActor static var recent = Settings()

  /// The bevel just made and the mesh before it, so that it can be made again with other settings.
  struct Last
  {
    var before: Kraken.EditMesh
    var settings: Settings
  }
}

extension Kraken.Bevel.WidthType: CustomStringConvertible
{
  var description: String
  {
    label
  }
}

extension Kraken.Layout
{
  /// Makes the last bevel again from the mesh before it, with new settings.
  func adjustBevel(_ settings: Kraken.Bevel.Settings)
  {
    guard var last = lastBevel else { return }

    var made = last.before
    made.bevel(settings)
    mesh = made
    writeMesh()
    last.settings = settings
    lastBevel = last
    Kraken.Bevel.recent = settings
  }
}

extension Kraken.EditMesh
{
  /// The length a bevel drag measures against, which is the selected edges' average length.
  var bevelReference: Float
  {
    var chosen = Array(bevelEdges)
    if chosen.isEmpty { chosen = allEdges.filter { verts.contains($0.a) || verts.contains($0.b) } }
    guard !chosen.isEmpty else { return 1 }

    let total = chosen.reduce(Float(0))
    { sum, e in
      let d = points[e.a] - points[e.b]
      return sum + (d * d).sum().squareRoot()
    }
    return max(total / Float(chosen.count), 1e-4)
  }

  /// The edges a bevel takes from the selection: the picked edges, or every edge between picked points.
  var bevelEdges: Set<Kraken.Edge>
  {
    mode == .edge ? edges.intersection(allEdges) : Set(allEdges.filter { verts.contains($0.a) && verts.contains($0.b) })
  }

  /// Bevels the selected edges, or the selected points alone, and selects what it made.
  mutating func bevel(_ settings: Kraken.Bevel.Settings)
  {
    let result = Kraken.Bevel.apply(points: points,
                                    faces: faces,
                                    edges: bevelEdges,
                                    verts: verts,
                                    settings)
    guard !result.replaced.isEmpty else { return }

    for p in result.points.dropFirst(points.count)
    {
      _ = addPoint(p)
    }
    for f in result.replaced
    {
      topology.killFace(f)
    }
    for face in result.rebuilt
    {
      topology.addFace(face)
    }
    let made = result.made.map { topology.addFace($0) }
    finish(selecting: made)
  }
}
