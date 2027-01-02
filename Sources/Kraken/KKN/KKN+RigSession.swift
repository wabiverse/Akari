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
import protocol SwiftCrossUI.ObservableObject
import class SwiftCrossUI.Published
#if os(macOS)
  import AppKit
#endif

extension Kraken
{
  /// Building the character that is being posed: binding meshes to its skeleton, changing its bones and painting its
  /// weights. It works on the pose session's character, and the viewport, the header and the panels all go through it.
  @MainActor
  final class RigSession: BrushHolder
  {
    /// What dragging in the viewport works on.
    enum Work: String, CaseIterable
    {
      case pose = "Pose"
      case bones = "Bones"
      case weights = "Weights"

      var mode: Layout.Mode
      {
        switch self
        {
          case .pose: .pose
          case .bones: .bones
          case .weights: .weights
        }
      }
    }

    /// A press or a new bone that follows the pointer.
    struct BoneDrag
    {
      /// The joints that move, or that new joints hang from.
      var joints: [Int]
      var pressed: Int
      var start: CGPoint
      /// Where the drag holds on, in the skeleton.
      var anchor: SIMD3<Double>
      var sprouts = false
      /// Whether it follows the pointer with no button held, until a click.
      var floating = false
      var extend = false
      var moved = false
      /// Where each joint, or the new joint under it, goes in the skeleton.
      var places: [Int: SIMD3<Double>] = [:]
    }

    /// A stroke of the weight brush.
    struct Stroke
    {
      var start: CGPoint
      var last: CGPoint
      /// The bone the press landed on, which a click picks. Nothing is painted until the press moves off it.
      var waiting: Int?
      var painted = false
    }

    weak var posing: PoseSession?
    /// Whether leaving the bones goes back to posing instead of to the whole object.
    var cameFromPose = false

    @Published private(set) var work = Work.pose
    /// The meshes that no skeleton moves, which can be bound.
    @Published private(set) var loose: [String] = []
    /// The mesh that was selected when the character was made.
    var meant: String?
    @Published private(set) var isBinding = false
    /// The use of a bone that a slider is trying.
    @Published var useTrial: UseTrial?
    {
      didSet { posing?.redraw() }
    }

    /// The axes of the skeleton that changes to bones and weights mirror across.
    @Published var mirror = RigSession.defaultMirror
    @Published var brush = WeightBoard.Brush.add
    @Published var radius = Brush.radius
    {
      didSet { posing?.redraw() }
    }

    @Published var strength = RigSession.defaultStrength
    @Published var showsRing = true
    {
      didSet { posing?.redraw() }
    }

    @Published var falloff = SculptFalloff.smooth
    /// How close a cloth has to lie to the body under it to go along with it, in the skeleton's units.
    @Published var layReach = RigSession.defaultLayReach
    /// How many points the picked bone moves, and the most it moves any of them.
    @Published private(set) var reach: String = ""

    static let defaultMirror = MirrorAxes([.x])
    static let defaultStrength = 0.3
    static let defaultLayReach = 0.1

    var boneDrag: BoneDrag?
    var stroke: Stroke?
    /// Where the brush is over the viewport, or nil when it is elsewhere.
    var pointer: CGPoint?
    {
      didSet { if pointer != oldValue { posing?.redraw() } }
    }

    private(set) var board: WeightBoard?
    private var painted: [String] = []
    private var coloring = false
    private var recolor = false
    /// Counts the boards asked for, so an older one that arrives late is left out.
    private var asked = 0

    var layout: Layout?
    {
      posing?.layout
    }

    // MARK: session

    /// Looks at the character again after it started posing or its meshes or bones changed.
    func changed(_ session: PoseSession)
    {
      posing = session
      let meant = meant
      layout?.onStage
      { [weak self] stage in
        var loose = Rigging.unbound(stage)
        if let meant, let at = loose.firstIndex(of: meant) { loose.insert(loose.remove(at: at), at: 0) }
        DispatchQueue.main.async
        {
          if let self, self.loose != loose { self.loose = loose }
        }
      }
      if work == .weights { openBoard() }
    }

    /// Switches between posing, changing bones and painting weights.
    func turn(to next: Work)
    {
      guard next != work, let posing, let rig = posing.rig else { return }

      if next == .weights, rig.meshes.isEmpty
      {
        layout?.status = "Bind a mesh before painting its weights"
        return
      }

      let last = work
      cancel()
      work = next
      layout?.mode = next.mode
      if last == .weights { closeBoard() }
      if next == .weights
      {
        // Painting needs a bone to paint for.
        if posing.bone == nil, let first = rig.names.indices.first(where: { !rig.inert.contains($0) })
        {
          posing.pick(first, extend: false)
        }
        openBoard()
      }
      // Leaving the bones or the weights shows the pose again with what they changed.
      posing.reload()
      posing.redraw()
    }

    /// Goes back to posing as the session ends.
    func close()
    {
      cancel()
      if work == .weights { closeBoard() }
      work = .pose
      pointer = nil
    }

    /// Another bone was picked, so the mesh shows its weights.
    func picked()
    {
      if work == .weights { showColors() }
    }

    /// Drops whatever follows the pointer.
    func cancel()
    {
      guard boneDrag != nil || stroke != nil else { return }

      boneDrag = nil
      stroke = nil
      if work == .bones { posing?.standBones() }
    }

    // MARK: binding

    /// Binds meshes to the character with automatic weights, as one undo step. Bound meshes are weighed again. With
    /// joints given, only those move them.
    func bind(_ meshes: [String],
              to joints: Set<Int>? = nil,
              then done: (@MainActor ([String]) -> Void)? = nil)
    {
      guard let posing, let layout, let rig = posing.rig, !meshes.isEmpty, !isBinding
      else
      {
        done?([])
        return
      }

      isBinding = true
      layout.status = "Binding..."
      let time = layout.hydra.currentTimeCode
      layout.onStage
      { [weak self] stage in
        let shapes = meshes.compactMap
        {
          Rigging.shape(stage,
                        mesh: $0,
                        rig: rig,
                        time: time)
        }
        // The weights are worked out away from the frame queue, so the viewport keeps drawing.
        DispatchQueue.global(qos: .userInitiated).async
        {
          let segments = HeatWeights.segments(names: rig.names,
                                              parents: rig.parents,
                                              places: Rigging.binds(rig).map { Posing.Pose.row($0, 3) },
                                              only: joints)
          let solved = shapes.map
          {
            (path: $0.path,
             weights: HeatWeights.solve(points: $0.points,
                                        counts: $0.counts,
                                        indices: $0.indices,
                                        segments: segments,
                                        joints: rig.names.count))
          }
          DispatchQueue.main.async
          {
            self?.write(solved,
                        rig: rig,
                        bones: segments.count,
                        fewest: shapes.map(\.points.count).min() ?? 0,
                        time: time,
                        then: done)
          }
        }
      }
    }

    private func write(_ solved: [(path: String, weights: SkinWeights)],
                       rig: Posing.Rig,
                       bones: Int,
                       fewest: Int,
                       time: Double,
                       then done: (@MainActor ([String]) -> Void)?)
    {
      isBinding = false
      guard let posing, let layout, posing.rig?.names == rig.names, !solved.isEmpty
      else
      {
        layout?.status = "Couldn't bind"
        done?([])
        return
      }

      layout.checkpoint(solved.count == 1 ? "Bind Mesh" : "Bind Meshes")
      layout.onStage
      { [weak self] stage in
        let bound = solved.compactMap
        { mesh in
          Rigging.bind(stage,
                       mesh: mesh.path,
                       rig: rig,
                       weights: mesh.weights,
                       time: time)
        }
        DispatchQueue.main.async
        {
          guard let self, let layout = self.layout else { return }

          let name = bound.first?.split(separator: "/").last.map(String.init) ?? ""
          layout.status = bound.isEmpty ? "Couldn't bind"
            : bones > 1 && fewest < 32 ? "Bound \(name). Subdivide it in edit mode so it has points to bend"
            : bound.count == 1 ? "Bound \(name)" : "Bound \(bound.count) meshes"
          layout.placements = [:]
          layout.primsChanged()
          self.meant = nil
          self.posing?.reload()
          layout.inspector.reload()
          done?(bound)
        }
      }
    }

    /// Binds meshes with the weights of one that is bound already, each point taking those of the closest points on it.
    /// Trims, linings and cords move with the cloth they sit on this way.
    func copyWeights(from source: String,
                     to meshes: [String],
                     then done: (@MainActor ([String]) -> Void)? = nil)
    {
      guard let posing, let layout, let rig = posing.rig, !isBinding
      else
      {
        done?([])
        return
      }

      isBinding = true
      let time = layout.hydra.currentTimeCode
      layout.onStage
      { [weak self] stage in
        let solved = Rigging.copied(stage,
                                    from: source,
                                    to: meshes,
                                    rig: rig,
                                    time: time)
        DispatchQueue.main.async
        {
          self?.write(solved,
                      rig: rig,
                      bones: 1,
                      fewest: 0,
                      time: time,
                      then: done)
        }
      }
    }

    /// Lets a mesh follow the ones it lies on wherever it is close to them, so a cloak goes along with the arm under it.
    /// With joints given, only the parts under it that follow those count.
    func lay(_ mesh: String,
             over bodies: [String],
             following joints: Set<Int>? = nil,
             then done: (@MainActor ([String]) -> Void)? = nil)
    {
      guard let posing, let layout, let rig = posing.rig, !isBinding
      else
      {
        done?([])
        return
      }

      isBinding = true
      let reach = layReach
      let time = layout.hydra.currentTimeCode
      layout.onStage
      { [weak self] stage in
        let solved = Rigging.laid(stage,
                                  mesh: mesh,
                                  over: bodies,
                                  reach: reach,
                                  only: joints,
                                  rig: rig,
                                  time: time)
        DispatchQueue.main.async
        {
          self?.write(solved,
                      rig: rig,
                      bones: 1,
                      fewest: 0,
                      time: time,
                      then: done)
        }
      }
    }

    /// Binds a mesh with each of its points following one joint alone, given in the order of its points.
    func bind(_ mesh: String,
              pointsTo joints: [Int],
              then done: (@MainActor ([String]) -> Void)? = nil)
    {
      guard let posing, let layout, let rig = posing.rig, !isBinding
      else
      {
        done?([])
        return
      }

      isBinding = true
      let weights = SkinWeights(width: 1,
                                joints: joints.map(Int32.init),
                                values: [Float](repeating: 1, count: joints.count))
      let time = layout.hydra.currentTimeCode
      layout.onStage
      { [weak self] stage in
        let shape = Rigging.shape(stage,
                                  mesh: mesh,
                                  rig: rig,
                                  time: time)
        let fits = shape?.points.count == joints.count
        DispatchQueue.main.async
        {
          self?.write(fits ? [(mesh, weights)] : [],
                      rig: rig,
                      bones: 1,
                      fewest: 0,
                      time: time,
                      then: done)
        }
      }
    }

    /// Lets go of a mesh, as one undo step.
    func unbind(_ mesh: String)
    {
      guard let posing, let layout else { return }

      if work == .weights, posing.rig?.meshes == [mesh] { turn(to: .pose) }
      layout.checkpoint("Unbind Mesh")
      layout.onStage
      { [weak self] stage in
        Rigging.unbind(stage, mesh: mesh)
        DispatchQueue.main.async
        {
          self?.layout?.primsChanged()
          self?.posing?.reload()
        }
      }
    }

    // MARK: bones

    /// Changes the skeleton as one undo step, and picks the joints named afterward.
    func change(_ name: String,
                _ body: (inout Rigging.Bones) -> [String]?)
    {
      guard let posing, let layout, let rig = posing.rig, let character = posing.character else { return }

      let was = Rigging.Bones(rig)
      var bones = was
      let picking = body(&bones)
      guard bones != was
      else
      {
        if work == .bones { posing.standBones() }
        return
      }

      layout.checkpoint(name)
      let next = bones
      layout.onStage
      { stage in
        Rigging.apply(next,
                      to: rig,
                      character: character,
                      stage)
      }
      layout.primsChanged()
      layout.keyframes.changed(reload: false)
      posing.reload(picking: picking ?? posing.picked.compactMap
      { joint in
        next.into.indices.contains(joint) && next.into[joint] >= 0 ? next.names[next.into[joint]] : nil
      })
    }

    /// What to multiply a place in the skeleton by to get it to each side that changes mirror to.
    private var sides: [SIMD3<Double>]
    {
      mirror.sides.dropFirst().map { SIMD3<Double>($0) }
    }

    /// The joint that mirrors another one on a side. Left and right go by the names of the joints, and every other side
    /// goes by where they stand.
    private func partner(_ joint: Int,
                         on side: SIMD3<Double>) -> Int?
    {
      guard let rig = posing?.rig else { return nil }
      guard side != SIMD3(-1, 1, 1) else { return Rigging.partner(of: joint, in: rig.names) }

      let places = Rigging.binds(rig).map { Posing.Pose.row($0, 3) }
      let wanted = places[joint] * side
      let low = places.reduce(places[joint]) { Akari.Math.min($0, $1) }
      let high = places.reduce(places[joint]) { Akari.Math.max($0, $1) }
      let reach = Akari.Math.length(high - low) * 0.01
      return places.indices
        .filter { $0 != joint && Akari.Math.length(places[$0] - wanted) <= reach }
        .min { Akari.Math.length(places[$0] - wanted) < Akari.Math.length(places[$1] - wanted) }
    }

    /// The joints on the other sides that change along with one.
    func partners(_ joint: Int) -> [Int]
    {
      sides.compactMap { partner(joint, on: $0) }
    }

    /// Returns places with the ones on the other sides added.
    func mirrored(_ places: [Int: SIMD3<Double>]) -> [Int: SIMD3<Double>]
    {
      var out = places
      for (joint, place) in places
      {
        for side in sides
        {
          guard let other = partner(joint, on: side), places[other] == nil else { continue }

          out[other] = place * side
        }
      }
      return out
    }

    func move(_ places: [Int: SIMD3<Double>])
    {
      let places = mirrored(places)
      change(places.count == 1 ? "Move Bone" : "Move Bones")
      { bones in
        bones.move(places)
        return nil
      }
    }

    /// Adds a joint under each joint named in `places`, standing where it says, and picks the new ones.
    func sprout(_ places: [Int: SIMD3<Double>])
    {
      let places = mirrored(places)
      let drawn = Set(places.keys)
      change("Add Bone")
      { bones in
        var made: [String] = []
        var named: [Int: String] = [:]
        for joint in places.keys.sorted()
        {
          var name = Self.sproutName(bones.label(joint))
          if let other = partner(joint, on: SIMD3(-1, 1, 1)), drawn.contains(other), let twin = named[other]
          {
            name = Rigging.across(twin) ?? name
          }
          let new = bones.add(under: joint,
                              at: places[joint] ?? .zero,
                              named: name)
          named[joint] = bones.label(new)
          made.append(bones.names[new])
        }
        return made
      }
    }

    /// Adds many named bones as one undo step, each under a joint that is there or that came before it in the list.
    func grow(_ sprouts: [(name: String, under: String, at: SIMD3<Double>)])
    {
      change(sprouts.count == 1 ? "Add Bone" : "Add Bones")
      { bones in
        var made: [String] = []
        for sprout in sprouts
        {
          guard let parent = bones.names.indices.first(where: { bones.label($0) == sprout.under }) else { continue }

          let new = bones.add(under: parent,
                              at: sprout.at,
                              named: sprout.name)
          made.append(bones.names[new])
        }
        return made
      }
    }

    /// A name for a joint under another one, without the number that sets that one apart.
    static func sproutName(_ label: String) -> String
    {
      var base = label
      if let line = base.lastIndex(of: "_"), base[base.index(after: line)...].allSatisfy(\.isNumber) { base = String(base[..<line]) }
      let small = base.lowercased()
      return small.isEmpty
        || small.hasSuffix("tip")
        || small.hasSuffix("end") ? "Bone" : base
    }

    /// Adds a bone to the end of the picked ones, as long as the bone above and in the same direction.
    func extrude()
    {
      guard let posing, let rig = posing.rig, !posing.picked.isEmpty
      else
      {
        layout?.status = "Pick a joint to grow a bone from"
        return
      }

      var places: [Int: SIMD3<Double>] = [:]
      for joint in posing.picked where partners(joint).allSatisfy({ places[$0] == nil })
      {
        places[joint] = beyond(joint, rig)
      }
      sprout(places)
    }

    /// Where a new bone from a joint ends.
    private func beyond(_ joint: Int,
                        _ rig: Posing.Rig) -> SIMD3<Double>
    {
      let binds = Rigging.binds(rig).map { Posing.Pose.row($0, 3) }
      let parent = rig.parents[joint]
      if parent >= 0, Akari.Math.length(binds[joint] - binds[parent]) > 1e-9 { return binds[joint] * 2 - binds[parent] }

      let child = rig.children(joint).first.map { Akari.Math.length(binds[$0] - binds[joint]) } ?? 1
      return binds[joint] + SIMD3(child, 0, 0)
    }

    /// Takes out the picked joints. What hangs below them goes to the joint above, and so do their weights.
    func delete()
    {
      guard let posing, let rig = posing.rig, !posing.picked.isEmpty else { return }

      let gone = Set(posing.picked + posing.picked.flatMap { partners($0) })
      var left = Rigging.Bones(rig)
      guard left.cut(gone)
      else
      {
        deleteSkeleton()
        return
      }

      change(gone.count == 1 ? "Delete Bone" : "Delete Bones")
      { bones in
        bones = left
        return []
      }
      layout?.status = gone.count == 1 ? "Deleted \(rig.label(gone.first ?? 0))" : "Deleted \(gone.count) bones"
    }

    /// Takes the whole skeleton away once its last bone is deleted. The meshes it moved stay.
    private func deleteSkeleton()
    {
      guard let layout, let posing, let rig = posing.rig else { return }

      posing.stop()
      layout.checkpoint("Delete Skeleton")
      layout.onStage
      { [weak layout] stage in
        Rigging.removeSkeleton(stage, rig: rig)
        DispatchQueue.main.async
        {
          guard let layout else { return }

          layout.status = "Deleted the skeleton"
          layout.select([])
          layout.primsChanged()
        }
      }
    }

    func rename(_ joint: Int,
                to name: String)
    {
      guard let rig = posing?.rig, rig.names.indices.contains(joint) else { return }

      let name = name.trimmingCharacters(in: .whitespaces)
      guard !name.isEmpty, name != rig.label(joint) else { return }

      change("Rename Bone")
      { bones in
        bones.rename(joint, to: name)
        return [bones.names[joint]]
      }
    }

    /// Where the picked joint stands along one axis of the skeleton, with what a drag has done to it so far.
    func place(_ axis: Int) -> Double
    {
      guard let posing, let rig = posing.rig, let bone = posing.bone else { return 0 }

      return place(bone, rig)[axis]
    }

    private func place(_ joint: Int,
                       _ rig: Posing.Rig) -> SIMD3<Double>
    {
      boneDrag?.sprouts == false ? boneDrag?.places[joint] ?? stood(joint, rig) : stood(joint, rig)
    }

    private func stood(_ joint: Int,
                       _ rig: Posing.Rig) -> SIMD3<Double>
    {
      rig.skeletonToBind.indices.contains(joint)
        ? Posing.Pose.row(Posing.Pose.gf(rig.skeletonToBind[joint]).GetInverse().simd, 3)
        : .zero
    }

    /// Tries a place for the picked joint along one axis while a slider is dragged.
    func scrub(_ axis: Int,
               _ value: Double)
    {
      guard let posing, let rig = posing.rig, let bone = posing.bone else { return }

      var to = place(bone, rig)
      to[axis] = value
      let places = mirrored([bone: to])
      boneDrag = BoneDrag(joints: [bone],
                          pressed: bone,
                          start: .zero,
                          anchor: to,
                          moved: true,
                          places: places)
      posing.standBones(places)
    }

    /// Writes what the pointer or a slider dragged.
    func endDrag()
    {
      guard let drag = boneDrag else { return }

      boneDrag = nil
      guard !drag.places.isEmpty
      else
      {
        posing?.standBones()
        return
      }

      if drag.sprouts { sprout(drag.places) } else { move(drag.places) }
    }

    // MARK: weights

    private func openBoard()
    {
      guard let posing, let layout, let rig = posing.rig else { return }

      asked += 1
      let ask = asked
      let time = layout.hydra.currentTimeCode
      layout.onStage
      { [weak self] stage in
        let sheets = rig.meshes.compactMap
        { path -> WeightBoard.Sheet? in
          guard let shape = Rigging.shape(stage,
                                          mesh: path,
                                          rig: rig,
                                          time: time),
            let weights = Rigging.weights(stage.GetPrimAtPath(Sdf.Path(path)), names: rig.names)
          else { return nil }

          return WeightBoard.Sheet(shape: shape,
                                   weights: weights)
        }
        let board = WeightBoard(sheets: sheets,
                                parents: rig.parents)
        DispatchQueue.main.async
        {
          guard let self, self.work == .weights, self.asked == ask else { return }

          self.board = board
          self.showColors()
        }
      }
    }

    private func closeBoard()
    {
      asked += 1
      board = nil
      recolor = false
      let meshes = painted
      painted = []
      reach = ""
      layout?.onStage { Rigging.hideColors($0, meshes: meshes) }
    }

    /// Colors the meshes by the picked bone's weights. Only one set of colors is on its way at a time, and strokes made
    /// meanwhile share the next one.
    private func showColors()
    {
      guard work == .weights, let board, let posing, let layout else { return }
      guard !coloring
      else
      {
        recolor = true
        return
      }

      coloring = true
      let joint = posing.bone
      painted = board.sheets.map(\.path)
      layout.onStage
      { [weak self] stage in
        let colors = board.freshColors(joint)
        if !colors.isEmpty { Rigging.show(stage, colors: colors) }
        let reach = joint.map { board.reach(of: $0) }
        DispatchQueue.main.async
        {
          guard let self else { return }

          self.coloring = false
          let words = reach.map
          {
            $0.points == 0 ? "none" : String(format: "%d, up to %.2f",
                                             $0.points,
                                             $0.most)
          } ?? ""
          if self.reach != words { self.reach = words }
          if self.recolor
          {
            self.recolor = false
            self.showColors()
          }
        }
      }
    }

    /// Paints where a ray in the skeleton's space meets the mesh. `pixel` is how wide a pixel is at a place there.
    @discardableResult
    func paint(origin: SIMD3<Double>,
               direction: SIMD3<Double>,
               brush: WeightBoard.Brush? = nil,
               pixel: (SIMD3<Double>) -> Double) -> Bool
    {
      guard let board, let posing, let bone = posing.bone, let hit = hit(origin, direction) else { return false }

      let radius = Float(self.radius * pixel(hit.place))
      let dab = WeightBoard.Dab(center: hit.bound,
                                normal: hit.normal,
                                radius: radius,
                                joint: bone,
                                strength: Float(strength),
                                brush: brush ?? self.brush,
                                falloff: falloff)
      // Every other side gets the same touch for the bone there. A bone down the middle paints both sides itself.
      board.paint([dab] + sides.map
      { side in
        var other = dab
        other.center *= SIMD3<Float>(side)
        other.normal *= SIMD3<Float>(side)
        other.joint = partner(bone, on: side) ?? bone
        return other
      })
      showColors()
      return true
    }

    /// Where a ray in the skeleton's space meets the character as it is posed.
    func hit(_ origin: SIMD3<Double>,
             _ direction: SIMD3<Double>) -> WeightBoard.Hit?
    {
      guard let board, let posing, let rig = posing.rig, let current = posing.current else { return nil }

      board.stand(rig, current.jointToSkeleton)
      return board.hit(origin: origin, direction: direction)
    }

    /// Writes what a stroke painted, as one undo step.
    func endStroke()
    {
      stroke = nil
      guard let board, let layout, let rig = posing?.rig else { return }

      let changed = board.takeChanged()
      guard !changed.isEmpty else { return }

      layout.checkpoint("Paint Weights")
      layout.onStage
      { stage in
        for (path, weights) in changed
        {
          Authoring.inDepartment(stage, for: Sdf.Path(path))
          {
            Rigging.write(weights,
                          to: stage.GetPrimAtPath(Sdf.Path(path)),
                          names: rig.names)
          }
        }
      }
      layout.refresh()
    }
  }
}
