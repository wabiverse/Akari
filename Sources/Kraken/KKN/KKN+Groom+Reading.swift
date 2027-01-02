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
import AkariRender
import CxxStdlib
import HydraKit

extension Kraken.Groom
{
  typealias SceneEdit = Kraken.SceneEdit
  typealias Matrix = Kraken.Posing.Matrix

  /// Takes the points of a mesh to meters around its middle and back.
  nonisolated struct Frame
  {
    var middle: SIMD3<Float>
    /// How many meters a unit of the mesh is.
    var meters: Float

    func inMeters(_ p: SIMD3<Float>) -> SIMD3<Float>
    {
      (p - middle) * meters
    }

    func own(_ p: SIMD3<Float>) -> SIMD3<Float>
    {
      p / meters + middle
    }
  }

  /// A row of bones that were made for hair to swing with.
  nonisolated struct HairBones
  {
    /// The joint the row hangs from, which moves the skin.
    var parent: Int32
    var joints: [Int32]
    /// Where each joint is, in the space of the guides.
    var places: [SIMD3<Float>]

    func distance(to p: SIMD3<Float>) -> Float
    {
      places.map { Akari.Math.distance($0, p) }.min() ?? .infinity
    }

    /// The joints that move a place beside the row. Each bone moves the hair next to it, and hands over to the next one
    /// around the joint between them. Hair above the row stays with the joint the row hangs from.
    func pull(at p: SIMD3<Float>) -> Pull
    {
      var best = (distance: Float.infinity, along: Float(0))
      for bone in 0 ..< places.count - 1
      {
        let way = places[bone + 1] - places[bone]
        let lowest: Float = bone == 0 ? -0.5 : 0
        let t = min(max(Akari.Math.dot(p - places[bone], way) / max(Akari.Math.dot(way, way), 1e-9), lowest), 1)
        let distance = Akari.Math.distance(places[bone] + way * t, p)
        if distance < best.distance { best = (distance, Float(bone) + t) }
      }

      let at = min(max(best.along - 0.5, -1), Float(joints.count - 1))
      let from = Int(at.rounded(.down))
      let part = at - Float(from)
      var pull = Pull()
      pull.add(from < 0 ? parent : joints[from], 1 - part)
      if part > 0 { pull.add(joints[min(from + 1, joints.count - 1)], part) }
      return pull
    }
  }

  /// How the joints of a character move the skin that hair grows on, from where it was made to where it stands.
  nonisolated struct Stand
  {
    /// A matrix for each joint, in meters from the middle of the mesh to meters from `origin` in the world.
    var joints: [SIMD16<Float>]
    var origin: SIMD3<Double>

    func matrix(_ pull: Kraken.Groom.Pull) -> SIMD16<Float>
    {
      var sum = SIMD16<Float>.zero
      var total: Float = 0
      for seat in 0 ..< SIMD16<Float>.scalarCount
      {
        let joint = Int(pull.joints[seat])
        let weight = pull.weights[seat]
        guard weight > 0, joints.indices.contains(joint) else { continue }

        sum += joints[joint] * weight
        total += weight
      }
      return total > 0 ? sum / total : joints[0]
    }

    static func place(_ p: SIMD3<Float>,
                      _ m: SIMD16<Float>) -> SIMD3<Float>
    {
      let at = m.lowHalf.lowHalf * p.x + m.lowHalf.highHalf * p.y + m.highHalf.lowHalf * p.z + m.highHalf.highHalf
      return SIMD3(at.x, at.y, at.z)
    }

    /// Turns a direction in the world back to how the mesh was made.
    static func unturned(_ v: SIMD3<Float>,
                         _ m: SIMD16<Float>) -> SIMD3<Float>
    {
      let x = m.lowHalf.lowHalf
      let y = m.lowHalf.highHalf
      let z = m.highHalf.lowHalf
      let to = SIMD4(v, 0)
      return SIMD3((x * to).sum() / (x * x).sum(),
                   (y * to).sum() / (y * y).sum(),
                   (z * to).sum() / (z * z).sum())
    }

    /// Takes a place in the world back to where it was made.
    static func unplaced(_ p: SIMD3<Float>,
                         _ m: SIMD16<Float>) -> SIMD3<Float>
    {
      let origin = m.highHalf.highHalf
      return unturned(p - SIMD3(origin.x, origin.y, origin.z), m)
    }
  }

  /// A mesh with everything needed to groom it.
  nonisolated struct Opened: @unchecked Sendable
  {
    /// The mesh the hair grows on, and the prim that holds the hair once there is some.
    var mesh: String
    var hair: String?
    var bodies: [String] = []
    var follows: [String] = []

    var frame: Frame
    var skin: Skin
    /// The other meshes the hair rests on, as they were made.
    var rests: Skin?
    /// The same skins where they stand in the world.
    var posed: Skin
    var posedRests: Skin?
    var stand: Stand

    /// The joints that move the skin, by point, or nil when none do.
    var weights: Kraken.SkinWeights?
    var rig: Kraken.Posing.Rig?
    /// The points of the meshes that the lengths follow, with their joints.
    private var followed: [(grid: Kraken.SculptUSD.PointGrid, weights: Kraken.SkinWeights)] = []
    /// The bones made for hair, which move it when it follows no mesh.
    private var bones: [HairBones] = []
    /// The faces of those meshes, which tell hair that lies along them which way is out.
    var strips: Skin?

    var guides = Guides()
    var look = Look()

    init(mesh: String,
         frame: Frame,
         skin: Skin,
         posed: Skin,
         stand: Stand)
    {
      self.mesh = mesh
      self.frame = frame
      self.skin = skin
      self.posed = posed
      self.stand = stand
    }
  }
}

// MARK: reading

extension Kraken.Groom.Opened
{
  private typealias Groom = Kraken.Groom
  private typealias Rigging = Kraken.Rigging
  private typealias Pose = Kraken.Posing.Pose

  /// Opens the hair on a mesh, or gets a mesh ready to grow some. `path` is the mesh, or the prim that holds its hair.
  /// A mesh can have more than one hair, and `adding` starts another beside what it has.
  nonisolated static func read(_ stage: UsdStage,
                               _ path: String,
                               adding: Bool = false,
                               time: Double,
                               stance: Kraken.Cloth.Stance?,
                               bodies: [String]? = nil,
                               follows: [String]? = nil) throws(Kraken.Groom.Refusal) -> Kraken.Groom.Opened
  {
    let there = hair(stage, at: path)
    let mesh = there?.akari.groom.scalp.first?.string ?? path
    let hair = adding ? nil : there
    guard let prim = Kraken.SceneEdit.prim(stage, mesh), prim.isA(.mesh) else { throw .notMesh }

    let cage = Kraken.Modifiers.cage(stage, mesh, time)
    let own = Kraken.Cloth.triples(cage.points)
    let corners = Kraken.Remesh.triangulate(cage.counts, cage.indices, own.count)
    guard cage.valid, !corners.isEmpty else { throw .notMesh }

    var reader = Kraken.Cloth.BodyReader(stage,
                                         time: time,
                                         stance: stance)
    guard let body = reader.read([mesh]).first(where: { $0.path == mesh }), body.points.count == own.count
    else { throw .notMesh }

    let (matrices, rig) = reader.joints(moving: prim)
    let low = own.reduce(own[0]) { pointwiseMin($0, $1) }
    let high = own.reduce(own[0]) { pointwiseMax($0, $1) }
    let scale = Akari.Math.length(Pose.row(matrices[0], 0))
    let frame = Groom.Frame(middle: (low + high) / 2, meters: Float(scale))
    let origin = body.points[0]
    let triangles = Kraken.SceneEdit.vectors(corners, as: SIMD3<Int32>.self)
    let skin = Groom.Skin(points: own.map(frame.inMeters), triangles: triangles)

    var opened = Self(mesh: mesh,
                      frame: frame,
                      skin: skin,
                      posed: Groom.Skin(points: body.points.map { SIMD3<Float>($0 - origin) },
                                        triangles: triangles),
                      stand: Groom.Stand(joints: matrices.map { Self.local($0, frame, origin) },
                                         origin: origin))
    opened.rig = rig
    opened.weights = rig.flatMap { Rigging.weights(prim, names: $0.names) }
    opened.bodies = bodies ?? hair?.akari.groom.bodies.map(\.string) ?? []
    opened.follows = follows ?? hair?.akari.groom.follows.map(\.string) ?? []
    opened.readOthers(stage,
                      prim,
                      &reader,
                      time: time)
    if let hair { opened.readHair(stage, hair) }
    return opened
  }

  /// Returns the prim that holds hair at or around a path, or the hair that grows on the mesh there.
  nonisolated static func hair(_ stage: UsdStage,
                               at path: String) -> UsdPrim?
  {
    guard let prim = Kraken.SceneEdit.prim(stage, path) else { return nil }

    for near in [
      prim,
      prim.GetParent(),
    ] where near.isValid && !near.akari.groom.scalp.isEmpty
    {
      return near
    }
    return prim.GetParent().children.first { $0.akari.groom.scalp.first?.string == path }
  }

  /// A joint's matrix for points in meters around the middle of the mesh, to meters from `origin`.
  private nonisolated static func local(_ m: Kraken.Groom.Matrix,
                                        _ frame: Kraken.Groom.Frame,
                                        _ origin: SIMD3<Double>) -> SIMD16<Float>
  {
    let unit = 1 / Double(frame.meters)
    let x = SIMD4<Float>(SIMD4(Pose.row(m, 0) * unit, 0))
    let y = SIMD4<Float>(SIMD4(Pose.row(m, 1) * unit, 0))
    let z = SIMD4<Float>(SIMD4(Pose.row(m, 2) * unit, 0))
    let at = SIMD4<Float>(SIMD4(Rigging.place(SIMD3<Double>(frame.middle), m) - origin, 1))
    return SIMD16(lowHalf: SIMD8(lowHalf: x, highHalf: y), highHalf: SIMD8(lowHalf: z, highHalf: at))
  }

  /// Reads the meshes the hair rests on and follows, both as they were made, in the space of this one.
  private nonisolated mutating func readOthers(_ stage: UsdStage,
                                               _ prim: UsdPrim,
                                               _ reader: inout Kraken.Cloth.BodyReader,
                                               time: Double)
  {
    func made(_ path: String) -> [SIMD3<Float>]?
    {
      self.made(path,
                beside: prim,
                on: stage,
                time: time)
    }

    let own = mesh
    let found = reader.read(bodies).filter { $0.path != own && bodies.contains($0.path) }
    let ready = found.compactMap { body in made(body.path).map { (body, $0) } }.filter { $0.0.points.count == $0.1.count }
    if !ready.isEmpty
    {
      let origin = stand.origin
      rests = Self.joined(ready.map { ($0.1, $0.0.corners) })
      posedRests = Self.joined(ready.map { ($0.0.points.map { SIMD3<Float>($0 - origin) }, $0.0.corners) })
    }

    let sheets = follows.compactMap { path in made(path).map { (path, $0) } }.filter { !$0.1.isEmpty }
    let faces = sheets.map { ($0.1, facingOut(Self.corners(of: $0.0, on: stage, time: time), of: $0.1)) }
      .filter { !$0.1.isEmpty }
    if !faces.isEmpty { strips = Self.joined(faces) }

    guard let rig else { return }

    followed = sheets.compactMap
    { path, points in
      guard let weights = Rigging.weights(stage.GetPrimAtPath(Sdf.Path(path)), names: rig.names),
            weights.count == points.count else { return nil }

      return (Kraken.SculptUSD.PointGrid(points), weights)
    }
    bones = hairBones(prim, rig)
  }

  /// Finds the rows of bones that hang from one that moves the skin but don't move any of it themselves.
  private nonisolated func hairBones(_ prim: UsdPrim,
                                     _ rig: Kraken.Posing.Rig) -> [Groom.HairBones]
  {
    guard let weights else { return [] }

    var moves = [Bool](repeating: false, count: rig.names.count)
    for (joint, value) in zip(weights.joints, weights.values) where value > 0
      && moves.indices.contains(Int(joint))
    {
      moves[Int(joint)] = true
    }

    let toSkeleton = Kraken.Posing.matrices(prim, Rigging.bindName).first ?? Pose.identity
    let toMesh = Pose.gf(toSkeleton).GetInverse().simd
    let binds = Rigging.binds(rig)
    guard binds.count == rig.names.count else { return [] }

    return rig.parents.indices.compactMap
    { first in
      let parent = rig.parents[first]
      guard !moves[first], moves.indices.contains(parent), moves[parent] else { return nil }

      var joints = [first]
      while let next = rig.children(joints[joints.count - 1]).first
      {
        joints.append(next)
      }
      guard joints.count > 1, !joints.contains(where: { moves[$0] }) else { return nil }

      let places = joints.map { frame.inMeters(SIMD3<Float>(Rigging.place(Pose.row(binds[$0], 3), toMesh))) }
      return Groom.HairBones(parent: Int32(parent),
                             joints: joints.map(Int32.init),
                             places: places)
    }
  }

  /// The corners of a mesh's triangles, whose fronts are all on the same side.
  private nonisolated static func corners(of path: String,
                                          on stage: UsdStage,
                                          time: Double) -> [Int32]
  {
    guard let prim = Kraken.SceneEdit.prim(stage, path) else { return [] }

    let mesh = Kraken.SceneEdit.mesh(prim, time)
    guard mesh.valid else { return [] }

    let corners = Kraken.Remesh.triangulate(mesh.counts, mesh.indices, mesh.points.count / 3)
    var orientation = Tf.Token()
    let isMirrored = Pixar.UsdGeomMesh(prim).GetOrientationAttr().Get(&orientation, Pixar.UsdTimeCode(time))
      && orientation == Tf.Token("leftHanded")
    return isMirrored ? corners.reversed() : corners
  }

  /// Turns the triangles of a mesh of strips around when most of them face the skin. Strips are seen from both sides, so
  /// a model often has them inside out without anyone noticing.
  private nonisolated func facingOut(_ corners: [Int32],
                                     of points: [SIMD3<Float>]) -> [Int32]
  {
    let triangles = Kraken.SceneEdit.vectors(corners, as: SIMD3<Int32>.self)
    let step = max(triangles.count / 4000, 1)
    let sum = stride(from: 0,
                     to: triangles.count,
                     by: step).reduce(Float(0))
    { sum, i in
      let a = points[Int(triangles[i].x)]
      let b = points[Int(triangles[i].y)]
      let c = points[Int(triangles[i].z)]
      return sum + Akari.Math.dot(Akari.Math.cross(b - a, c - a), skin.outward(at: (a + b + c) / 3,
                                                                               isRoot: false))
    }
    return sum < 0 ? corners.reversed() : corners
  }

  /// Returns the points of another mesh in the space that this one, which is `prim`, was made in.
  nonisolated func made(_ path: String,
                        beside prim: UsdPrim,
                        on stage: UsdStage,
                        time: Double) -> [SIMD3<Float>]?
  {
    if let rig, Rigging.isBound(stage.GetPrimAtPath(Sdf.Path(path)))
    {
      let bind = Kraken.Posing.matrices(prim, Rigging.bindName).first ?? Pose.identity
      let back = Pose.gf(bind).GetInverse().simd
      return Rigging.shape(stage,
                           mesh: path,
                           rig: rig,
                           time: time)?.points.map { frame.inMeters(SIMD3<Float>(Rigging.place(SIMD3<Double>($0), back))) }
    }

    guard let other = Kraken.SceneEdit.prim(stage, path) else { return nil }

    var xforms = Pixar.UsdGeomXformCache(Pixar.UsdTimeCode(time))
    let toWorld = xforms.GetLocalToWorldTransform(prim)
    let way = Pose.multiply(xforms.GetLocalToWorldTransform(other).simd, toWorld.GetInverse().simd)
    return Kraken.Cloth.triples(Kraken.SceneEdit.mesh(other, time).points)
      .map { frame.inMeters(SIMD3<Float>(Rigging.place(SIMD3<Double>($0), way))) }
  }

  private nonisolated static func joined(_ meshes: [(points: [SIMD3<Float>], corners: [Int32])]) -> Kraken.Groom.Skin
  {
    var points: [SIMD3<Float>] = []
    var corners: [Int32] = []
    for mesh in meshes
    {
      let first = Int32(points.count)
      corners += mesh.corners.map { $0 + first }
      points += mesh.points
    }
    return Kraken.Groom.Skin(points: points,
                             triangles: Kraken.SceneEdit.vectors(corners, as: SIMD3<Int32>.self))
  }

  /// Reads the guides of hair that was groomed before, and how its strands look.
  private nonisolated mutating func readHair(_ stage: UsdStage,
                                             _ prim: UsdPrim)
  {
    hair = prim.path.string
    look = Kraken.Groom.Look(of: prim, meters: Double(frame.meters))

    let held = stage.GetPrimAtPath(prim.path.AppendChild(Tf.Token("Guides")))
    guard held.isValid,
          let places = held.attribute(named: "points"),
          let counts = held.attribute(named: "curveVertexCounts") else { return }

    let numbers = Array(Pixar.HdAkariArrayNumbers(places, .nan)).map { Float($0) }
    let along = Int(Array(Pixar.HdAkariArrayNumbers(counts, .nan)).first ?? 0)
    let points = Kraken.SceneEdit.vectors(numbers, as: SIMD3<Float>.self)
    guard along >= Kraken.Groom.Guides.fewestPoints, points.count % along == 0 else { return }

    let count = points.count / along
    let parts: Akari.PointNumbers? = held.akari.groom.parts
    guides.along = along
    guides.points = points.map(frame.inMeters)
    guides.parts = parts.flatMap { $0.numbers.count == count ? $0.numbers.map(Int32.init) : nil } ?? [Int32](repeating: 0,
                                                                                                             count: count)
    guides.picked = [Bool](repeating: false, count: count)
  }
}

// MARK: joints

extension Kraken.Groom.Opened
{
  /// The joints that move a place on the skin.
  nonisolated func pull(_ corners: SIMD3<Int32>,
                        _ weights: SIMD3<Float>) -> Kraken.Groom.Pull
  {
    var pull = Kraken.Groom.Pull()
    guard let skin = self.weights else { return pull }

    for i in 0 ..< 3
    {
      pull.add(skin,
               at: Int(corners[i]),
               times: weights[i])
    }
    return pull
  }

  /// How much each point of some guides moves with the meshes that the hair follows, and not with the skin. Hair lets go
  /// of the skin over its first fifth, and hair that starts on one of those meshes was never on the skin.
  private nonisolated func follow(of guides: Kraken.Groom.Guides) -> [Float]
  {
    guard !followed.isEmpty
      || !bones.isEmpty
    else
    {
      return [Float](repeating: 0,
                     count: guides.points.count)
    }

    var out = [Float](repeating: 0, count: guides.points.count)
    out.withUnsafeMutableBufferPointer
    { out in
      Kraken.concurrently(guides.count)
      { guide in
        let gap = followed.compactMap
        {
          $0.grid.nearest(guides.root(guide),
                          count: 1).first?.distance
        }.min() ?? .infinity
        let start = 1 - Akari.Math.smoothstep(0.002, 0.01, gap)
        for k in 0 ..< guides.along
        {
          out[guide * guides.along + k] = max(start, min(Float(k) / Float(guides.along - 1) * 5, 1))
        }
      }
    }
    return out
  }

  /// The joints that move each point of some guides: those at the root, and further along those of the meshes that the
  /// hair follows.
  private nonisolated func pulls(of guides: Kraken.Groom.Guides,
                                 following follow: [Float]) -> [Kraken.Groom.Pull]
  {
    var out = [Kraken.Groom.Pull](repeating: Kraken.Groom.Pull(), count: guides.points.count)
    guard weights != nil else { return out }

    let braids = braidPulls(of: guides)
    out.withUnsafeMutableBufferPointer
    { out in
      Kraken.concurrently(guides.count)
      { guide in
        let braid = braids[Self.braid(guides.parts[guide])]
        let length = braid == nil ? 0 : Kraken.Groom.length(guides.points[guides.range(guide)])
        let spot = skin.nearest(to: guides.root(guide), within: 0.05)
        let root = spot.map { pull(skin.triangles[$0.triangle], SIMD3(1 - $0.u - $0.v, $0.u, $0.v)) } ?? Kraken.Groom.Pull()
        let hung = braid == nil && followed.isEmpty
          ? hairBones(under: root, at: guides.points[guides.range(guide).upperBound - 1])
          : nil
        for k in 0 ..< guides.along
        {
          let i = guide * guides.along + k
          out[i] = root
          let part = follow[i]
          guard part > 0 else { continue }

          let fromTip = length * (1 - Float(k) / Float(guides.along - 1))
          let near = braid?.pull(fromTip) ?? hung?.pull(at: guides.points[i]) ?? followedPull(at: guides.points[i],
                                                                                              among: 1)
          guard near.count > 0 else { continue }

          var pull = Kraken.Groom.Pull()
          pull.add(root, times: 1 - part)
          pull.add(near, times: part)
          out[i] = pull
        }
      }
    }
    return out
  }

  /// The bones for hair that hang from what moves its root, or the row that its tip is nearest to when there are more.
  private nonisolated func hairBones(under root: Kraken.Groom.Pull,
                                     at tip: SIMD3<Float>) -> Kraken.Groom.HairBones?
  {
    bones.filter { root.holds($0.parent) }.min { $0.distance(to: tip) < $1.distance(to: tip) }
  }

  /// The joints of the meshes that the hair follows, averaged over the points that are nearest to a place.
  private nonisolated func followedPull(at p: SIMD3<Float>,
                                        among count: Int) -> Kraken.Groom.Pull
  {
    let near = followed.map { mesh in (mesh, mesh.grid.nearest(p, count: count)) }
      .min { $0.1.first?.distance ?? .infinity < $1.1.first?.distance ?? .infinity }
    var pull = Kraken.Groom.Pull()
    guard let near, !near.1.isEmpty else { return pull }

    for spot in near.1
    {
      pull.add(near.0.weights,
               at: spot.point,
               times: 1 / Float(near.1.count))
    }
    return pull
  }

  /// The joints that move a braid, step by step from its tip up to where its hair grows.
  private nonisolated struct BraidPulls
  {
    var steps: [Kraken.Groom.Pull]
    var length: Float

    func pull(_ fromTip: Float) -> Kraken.Groom.Pull
    {
      let at = min(max(fromTip / max(length, 1e-5), 0), 1) * Float(steps.count - 1)
      let from = min(Int(at), steps.count - 2)
      let part = at - Float(from)
      var pull = Kraken.Groom.Pull()
      pull.add(steps[from], times: 1 - part)
      pull.add(steps[from + 1], times: part)
      return pull
    }
  }

  /// Which braid a guide is woven into, from 1 on, or 0 when it hangs loose.
  private nonisolated static func braid(_ part: Int32) -> Int32
  {
    (part + 2) / 3
  }

  /// Finds the joints along the middle of each braid, so that all of the hair across it moves as one and stays woven.
  private nonisolated func braidPulls(of guides: Kraken.Groom.Guides) -> [Int32: BraidPulls]
  {
    guard !followed.isEmpty || !bones.isEmpty else { return [:] }

    let count = 64
    let woven = Dictionary(grouping: (0 ..< guides.count).filter { guides.parts[$0] != 0 }) { Self.braid(guides.parts[$0]) }
    return woven.mapValues
    { members in
      let lengths = members.map { Kraken.Groom.length(guides.points[guides.range($0)]) }
      let longest = lengths.max() ?? 0

      // All of its hair ends together, so the same way up from the tip is the same place along the braid.
      var middle = [SIMD4<Float>](repeating: .zero, count: count)
      for (guide, length) in zip(members, lengths)
      {
        for step in 0 ..< count
        {
          let fromTip = longest * Float(step) / Float(count - 1)
          guard fromTip <= length, length > 0 else { break }

          let at = (1 - fromTip / length) * Float(guides.along - 1)
          let from = min(Int(at), guides.along - 2)
          let points = guide * guides.along + from
          middle[step] += SIMD4(Akari.Math.mix(guides.points[points], guides.points[points + 1], at - Float(from)), 1)
        }
      }

      var roots = Kraken.Groom.Pull()
      for guide in members
      {
        guard let spot = skin.nearest(to: guides.root(guide), within: 0.05) else { continue }
        roots.add(pull(skin.triangles[spot.triangle], SIMD3(1 - spot.u - spot.v, spot.u, spot.v)),
                  times: 1 / Float(members.count))
      }

      let places = middle.map { SIMD3($0.x, $0.y, $0.z) / max($0.w, 1) }
      let hung = followed.isEmpty ? hairBones(under: roots, at: places[0]) : nil
      var steps = [Kraken.Groom.Pull](repeating: Kraken.Groom.Pull(), count: count)
      steps.withUnsafeMutableBufferPointer
      { steps in
        Kraken.concurrently(count)
        { step in
          steps[step] = hung?.pull(at: places[step]) ?? followedPull(at: places[step], among: 32)
        }
      }
      return BraidPulls(steps: steps, length: longest)
    }
  }

  /// Where each point of some guides stands in the world, as the matrix that takes it there.
  nonisolated func matrices(of guides: Kraken.Groom.Guides) -> [SIMD16<Float>]
  {
    guard weights != nil
    else
    {
      return [SIMD16<Float>](repeating: stand.joints[0],
                             count: guides.points.count)
    }

    return pulls(of: guides, following: follow(of: guides)).map(stand.matrix)
  }

  /// The joints of every point of the strands, four for each.
  nonisolated func skinned(_ growth: Kraken.Groom.Growth,
                           _ guides: Kraken.Groom.Guides) -> Kraken.SkinWeights?
  {
    guard weights != nil else { return nil }

    let along = guides.along
    let follow = follow(of: guides)
    let held = pulls(of: guides, following: follow)
    let width = 4
    var joints = [Int32](repeating: 0, count: growth.count * along * width)
    var values = [Float](repeating: 0, count: growth.count * along * width)
    joints.withUnsafeMutableBytes
    { joints in
      values.withUnsafeMutableBytes
      { values in
        Kraken.concurrently(growth.count)
        { strand in
          let root = growth.roots[strand]
          let own = pull(root.corners, root.weights)
          let alone = own.strongest()
          for k in 0 ..< along
          {
            // A shorter strand ends partway down its guide, so it moves with the joints that are there.
            let at = Float(k) * root.length
            let from = min(Int(at), along - 1)
            let to = min(from + 1, along - 1)
            let further = at - Float(from)
            let above = root.guide * along + from
            let below = root.guide * along + to

            var kept = alone
            let part = Akari.Math.mix(follow[above], follow[below], further)
            if part > 0
            {
              var both = Kraken.Groom.Pull()
              both.add(own, times: 1 - part)
              both.add(held[above], times: part * (1 - further))
              both.add(held[below], times: part * further)
              kept = both.strongest()
            }

            let place = (strand * along + k) * MemoryLayout<SIMD4<Float>>.stride
            joints.storeBytes(of: kept.joints,
                              toByteOffset: place,
                              as: SIMD4<Int32>.self)
            values.storeBytes(of: kept.weights,
                              toByteOffset: place,
                              as: SIMD4<Float>.self)
          }
        }
      }
    }
    return Kraken.SkinWeights(width: width,
                              joints: joints,
                              values: values)
  }
}

// MARK: the look

extension Kraken.Groom.Look
{
  /// Every setting that is a number, by the name of its attribute.
  nonisolated static var names: [String: WritableKeyPath<Self, Double> & Sendable]
  {
    [
      "strands": \.strands,
      "width": \.width,
      "tip": \.tip,
      "clumping": \.clumping,
      "lockSize": \.lockSize,
      "parting": \.parting,
      "frizz": \.frizz,
      "curl": \.curl,
      "turns": \.turns,
      "unevenness": \.unevenness,
      "flyaways": \.flyaways,
      "hairline": \.hairline,
      "variation": \.variation,
      "brightness": \.brightness,
      "shine": \.shine,
      "roughness": \.roughness,
    ]
  }

  /// Reads the look kept on a prim, whose lengths are in units that are `meters` long.
  nonisolated init(of prim: UsdPrim,
                   meters: Double)
  {
    self.init()
    let kept = prim.akari.groom
    strands = kept.strands ?? strands
    width = kept.width.map { $0 * meters } ?? width
    tip = kept.tip ?? tip
    clumping = kept.clumping ?? clumping
    lockSize = kept.lockSize.map { $0 * meters } ?? lockSize
    parting = kept.parting ?? parting
    frizz = kept.frizz.map { $0 * meters } ?? frizz
    curl = kept.curl.map { $0 * meters } ?? curl
    turns = kept.turns ?? turns
    unevenness = kept.unevenness ?? unevenness
    flyaways = kept.flyaways ?? flyaways
    hairline = kept.hairline ?? hairline
    variation = kept.variation ?? variation
    root = (kept.rootColor as Gf.Vec3f?)?.simd ?? root
    end = (kept.tipColor as Gf.Vec3f?)?.simd ?? end
    let material = Self.shader(of: prim)
    brightness = Self.number(material, "diffuseGain") ?? brightness
    shine = Self.number(material, "specularGainR") ?? shine
    roughness = Self.number(material, "specularConeAngleR") ?? roughness
  }

  /// The shader that the strands are drawn with.
  private nonisolated static func shader(of prim: UsdPrim) -> Pixar.UsdShadeShader
  {
    Pixar.UsdShadeShader(prim.GetStage().pointee.GetPrimAtPath(prim.path.AppendPath(Sdf.Path("Look/Hair"))))
  }

  private nonisolated static func number(_ shader: Pixar.UsdShadeShader,
                                         _ name: String) -> Double?
  {
    guard shader.GetPrim().isValid else { return nil }

    let input = shader.GetInput(Tf.Token(name))
    var value: Float = 0
    return input.IsDefined() && input.Get(&value, .Default()) ? Double(value) : nil
  }

  /// Sets how the hair takes light on the material itself, so that what its own panel sets stays until it changes here.
  private nonisolated func shine(on prim: UsdPrim)
  {
    var material = Self.shader(of: prim)
    guard material.GetPrim().isValid else { return }

    for (value, kept, names) in [
      (brightness, "diffuseGain", ["diffuseGain"]),
      (shine, "specularGainR", [
        "specularGainR",
        "specularGainTRT",
        "specularGainGLINTS",
      ]),
      (roughness, "specularConeAngleR", [
        "specularConeAngleR",
        "specularConeAngleTRT",
      ]),
    ] where abs((Self.number(material, kept) ?? -1) - value) > 1e-4
    {
      for name in names
      {
        _ = material.CreateInput(Tf.Token(name), .float).set(Float(value))
      }
    }
  }

  /// Keeps the look on a prim, with its lengths in units that are `meters` long.
  nonisolated func write(on prim: UsdPrim,
                         meters: Double)
  {
    /// Six digits hold any length, without the noise that the matrix of the mesh brings.
    func units(_ length: Double) -> Double
    {
      Double(String(format: "%.6g", length / meters)) ?? length / meters
    }

    prim.akari.groom.strands = strands
    prim.akari.groom.width = units(width)
    prim.akari.groom.tip = tip
    prim.akari.groom.clumping = clumping
    prim.akari.groom.lockSize = units(lockSize)
    prim.akari.groom.parting = parting
    prim.akari.groom.frizz = units(frizz)
    prim.akari.groom.curl = units(curl)
    prim.akari.groom.turns = turns
    prim.akari.groom.unevenness = unevenness
    prim.akari.groom.flyaways = flyaways
    prim.akari.groom.hairline = hairline
    prim.akari.groom.variation = variation
    prim.akari.groom.rootColor = Gf.Vec3f(root.x, root.y, root.z)
    prim.akari.groom.tipColor = Gf.Vec3f(end.x, end.y, end.z)
    shine(on: prim)
  }

  /// The colors that strands of these shades have from root to tip, and which of them each point takes. Close shades
  /// share theirs, which takes far less room than a color for every point.
  nonisolated func colors(_ shades: [Float],
                          along: Int) -> (all: [SIMD3<Float>], used: [Int32])
  {
    let steps = 64
    let low = shades.min() ?? 1
    let step = max(((shades.max() ?? 1) - low) / Float(steps - 1), 1e-6)
    let ramp = (0 ..< along).map { Akari.Math.mix(root, end, Float($0) / Float(along - 1)) }
    let all = (0 ..< steps).flatMap
    { level in
      ramp.map { ($0 * (low + Float(level) * step)).clamped(lowerBound: .zero, upperBound: .one) }
    }
    let rows = [Int32](0 ..< Int32(all.count))
    var used: [Int32] = []
    used.reserveCapacity(shades.count * along)
    for shade in shades
    {
      let first = Int((shade - low) / step + 0.5) * along
      used += rows[first ..< first + along]
    }
    return (all, used)
  }
}
