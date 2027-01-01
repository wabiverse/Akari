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

extension Kraken.Groom
{
  /// The hair on one mesh while it is groomed. Only the grooming queue works on it.
  final class Bench: @unchecked Sendable
  {
    nonisolated(unsafe) var opened: Opened
    private nonisolated(unsafe) var growth: Growth
    private nonisolated(unsafe) var strands: Strands
    private nonisolated(unsafe) var matrices: [SIMD16<Float>]
    /// Whether the strands aren't in the scene yet, or look different there.
    private nonisolated(unsafe) var isNew = true

    nonisolated init(_ opened: Opened)
    {
      self.opened = opened
      growth = Growth(opened.guides,
                      on: opened.skin,
                      along: opened.strips,
                      look: opened.look)
      strands = growth.grow(opened.guides,
                            over: opened.skin,
                            opened.rests)
      matrices = opened.matrices(of: opened.guides)
    }

    /// Works some touches of a brush over the hair. Returns whether anything changed.
    nonisolated func work(_ touches: [Touch]) -> Bool
    {
      var brushes = Brushes(skin: opened.skin,
                            bodies: opened.rests,
                            guides: opened.guides)
      var hasChanged = false
      for touch in touches
      {
        hasChanged = brushes.apply(touch.tool, touch.dab, sprout: touch.sprout) || hasChanged
      }
      guard hasChanged else { return false }

      let before = opened.guides
      opened.guides = brushes.guides
      if before.parts != opened.guides.parts { replant() } else { follow(from: before) }
      return true
    }

    /// Lays the hair over the meshes it rests on.
    nonisolated func rest()
    {
      var brushes = Brushes(skin: opened.skin,
                            bodies: opened.rests,
                            guides: opened.guides)
      brushes.rest()
      opened.guides = brushes.guides
    }

    /// Grows the strands again around the guides that moved.
    private nonisolated func follow(from before: Guides)
    {
      let guides = opened.guides
      let changed = (0 ..< guides.count).map { guides.points[guides.range($0)] != before.points[guides.range($0)] }
      growth.update(&strands,
                    guides,
                    changed: changed,
                    over: opened.skin,
                    opened.rests)
    }

    /// Works out again where strands grow, after guides came or went or the look changed.
    nonisolated func replant()
    {
      isNew = true
      growth = Growth(opened.guides,
                      on: opened.skin,
                      along: opened.strips,
                      look: opened.look)
      strands = growth.grow(opened.guides,
                            over: opened.skin,
                            opened.rests)
      matrices = opened.matrices(of: opened.guides)
    }

    nonisolated func write(isOver: Bool,
                           on stage: UsdStage)
    {
      opened.write(strands,
                   of: growth,
                   as: !isOver ? .combing : isNew ? .grown : .combed,
                   on: stage)
      if isOver { isNew = false }
    }

    /// What the viewport needs to draw the hair and find it under the pointer.
    nonisolated var view: View
    {
      if matrices.count != opened.guides.points.count { matrices = opened.matrices(of: opened.guides) }
      return View(guides: opened.guides,
                  points: zip(opened.guides.points, matrices).map { Stand.place($0, $1) },
                  matrices: matrices,
                  strands: growth.count)
    }
  }

  /// One touch of a brush, with the tool that makes it.
  nonisolated struct Touch
  {
    var tool: Tool
    var dab: Dab
    var sprout: Sprout
  }

  /// The guides as they stand in the world, in meters from the origin of the mesh's stand.
  nonisolated struct View
  {
    var guides = Guides()
    var points: [SIMD3<Float>] = []
    var matrices: [SIMD16<Float>] = []
    var strands = 0
  }

  /// A place on the skin or the hair that the pointer or a script is at, with the matrix that stands it there.
  nonisolated struct Place
  {
    var at: SIMD3<Float>
    var matrix: SIMD16<Float>

    /// The same place as the mesh was made.
    var made: SIMD3<Float>
    {
      Stand.unplaced(at, matrix)
    }
  }
}

extension Kraken.Groom
{
  /// Grooming the hair of a mesh by hand in the viewport.
  @MainActor
  final class Session: ObservableObject
  {
    static let sizes = 0.002 ... 0.3
    static let defaultSize = 0.03
    static let defaultStrength = 0.5

    weak var layout: Kraken.Layout?

    /// The mesh whose hair is groomed, or nil while none is.
    @Published private(set) var mesh: String?
    @Published var tool = Tool.add
    /// How far around the pointer a brush works, in meters.
    @Published var size = Session.defaultSize
    {
      didSet { changed() }
    }

    @Published var strength = Session.defaultStrength
    /// Whether the brushes work on both sides of the body at once.
    @Published var isMirrored = false
    /// Whether the viewport draws every guide over the hair.
    @Published var showsGuides = false
    {
      didSet { changed() }
    }

    @Published var sprout = Sprout()
    @Published var weave = Weave()
    /// Strips shorter than this don't turn into hair, in meters.
    @Published var shortestStrip = 0.02
    @Published private(set) var look = Look()
    @Published private(set) var along = Guides().along
    @Published private(set) var bodies: [String] = []
    @Published private(set) var follows: [String] = []
    @Published private(set) var guideCount = 0
    @Published private(set) var strandCount = 0
    @Published private(set) var pickedCount = 0

    private(set) var view = View()
    /// Counts each change to what the viewport draws over the scene.
    private(set) var version = 0
    /// Where the pointer is on the hair, or nil when it is off it.
    private(set) var under: Place?
    /// The places a stroke has been, which a braid follows.
    private(set) var trail: [Place] = []
    private(set) var isPressed = false
    /// Whether the stroke does the opposite of what its brush is for.
    private var isInverted = false

    /// The hair that was groomed since the scene opened, whose strands undo has to grow again.
    private var touched: Set<String> = []
    private var bench: Bench?
    private var opened: Opened?
    private let queue = DispatchQueue(label: "kraken.groom", qos: .userInteractive)
    private var waiting: [Touch] = []
    private var isWorking = false
    private var hasStrokeEnded = false
    private var hasStroked = false
    private var lookChange: Task<Void, Never>?

    var running: Bool
    {
      mesh != nil
    }

    private func changed()
    {
      version += 1
    }

    // MARK: starting and ending

    /// Opens the hair on a mesh, or gets a mesh without any ready to grow some.
    func start(_ path: String) async throws(Refusal)
    {
      guard let layout else { return }

      await finish()
      if layout.mode == .edit { layout.exitEdit() }

      do
      {
        try await open(path)
      }
      catch
      {
        layout.status = error.why
        throw error
      }
      layout.inspector.open(.groom)
      layout.status = "drag over the skin to grow hair, or pick another brush"
    }

    private func open(_ path: String,
                      bodies: [String]? = nil,
                      follows: [String]? = nil) async throws(Refusal)
    {
      guard let layout else { return }

      let time = layout.hydra.currentTimeCode
      let stance = layout.cloth.stance()
      let read = await onStage(layout)
      { stage in
        Result
        { () throws(Refusal) in
          try Opened.read(stage,
                          path,
                          time: time,
                          stance: stance,
                          bodies: bodies,
                          follows: follows)
        }
      }
      let opened = try read.get()
      let bench = await onQueue { Bench(opened) }
      let view = await onQueue { bench.view }
      self.bench = bench
      mesh = opened.mesh
      if let hair = opened.hair { touched.insert(hair) }
      adopt(opened, view)
    }

    private func adopt(_ opened: Opened,
                       _ view: View)
    {
      self.opened = opened
      self.view = view
      if look != opened.look { look = opened.look }
      if along != opened.guides.along { along = opened.guides.along }
      if bodies != opened.bodies { bodies = opened.bodies }
      if follows != opened.follows { follows = opened.follows }
      guideCount = view.guides.count
      strandCount = view.strands
      pickedCount = view.guides.picked.count(where: \.self)
      changed()
    }

    /// Writes what is still on its way to the scene, then stops grooming.
    func finish() async
    {
      if lookChange != nil { await wear(look) }
      await settle()
      stop()
    }

    /// Forgets the hair of a scene that is going away.
    func close()
    {
      stop()
      touched = []
    }

    /// Stops grooming at once.
    func stop()
    {
      guard running else { return }

      lookChange?.cancel()
      lookChange = nil
      bench = nil
      opened = nil
      mesh = nil
      view = View()
      under = nil
      trail = []
      waiting = []
      isPressed = false
      changed()
    }

    /// Reads the hair again after undo or redo changed it.
    func reload()
    {
      guard let layout else { return }

      let time = layout.hydra.currentTimeCode
      let hair = touched
      layout.onStage
      { stage in
        for path in hair
        {
          Opened.regrow(stage, path, time: time)
        }
      }
      guard let mesh else { return }

      Task
      {
        do { try await open(mesh) } catch { stop() }
      }
    }

    // MARK: work

    private func onStage<T: Sendable>(_ layout: Kraken.Layout,
                                      _ work: @escaping @Sendable (UsdStage) -> T) async -> T
    {
      await withCheckedContinuation
      { done in
        layout.onStage { done.resume(returning: work($0)) }
      }
    }

    private func onQueue<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T
    {
      await withCheckedContinuation
      { done in
        queue.async { done.resume(returning: work()) }
      }
    }

    /// Works through the touches that wait, a screen's worth at a time, and writes the hair down once a stroke is over.
    private func pump()
    {
      guard !isWorking, !waiting.isEmpty || hasStrokeEnded else { return }

      isWorking = true
      Task
      {
        await turn()
        isWorking = false
        pump()
      }
    }

    private func turn() async
    {
      guard let layout, let bench else { return }

      let touches = waiting
      waiting = []
      let isOver = hasStrokeEnded
      hasStrokeEnded = false

      let hasChanged = touches.isEmpty ? false : await onQueue { bench.work(touches) }
      hasStroked = hasStroked || hasChanged
      guard hasStroked else { return }

      let isPick = touches.contains { $0.tool == .select } && !touches.contains { $0.tool != .select }
      if isOver
      {
        hasStroked = false
        await keep(touches.last?.tool.rawValue ?? tool.rawValue)
        return
      }

      if !isPick, bench.hasHair { await onStage(layout) { bench.write(isOver: false, on: $0) } }
      await show(bench)
    }

    private func show(_ bench: Bench) async
    {
      let (opened, view) = await onQueue { (bench.opened, bench.view) }
      guard self.bench === bench else { return }

      adopt(opened, view)
    }

    /// Writes the hair to the scene as one undo step, and hides the meshes it takes the place of.
    private func keep(_ name: String,
                      hiding meshes: [String] = []) async
    {
      guard let layout, let bench else { return }

      let isNew = !bench.hasHair
      layout.checkpoint("\(name) Hair")
      await onStage(layout)
      { stage in
        bench.opened.make(on: stage)
        bench.opened.writeGuides(on: stage)
        bench.write(isOver: true, on: stage)
        for mesh in meshes
        {
          Kraken.SceneEdit.setVisible(stage, mesh, false)
        }
      }
      if let hair = bench.opened.hair { touched.insert(hair) }
      await show(bench)
      if isNew
      {
        layout.primsChanged()
        layout.refresh()
      }
    }

    /// Changes the hair in one go, such as weaving a braid, and writes it down.
    private func change(_ name: String,
                        hiding meshes: [String] = [],
                        _ body: @escaping @Sendable (Bench) throws(Refusal) -> Void) async throws(Refusal)
    {
      while isWorking
      {
        try? await Task.sleep(for: .milliseconds(5))
      }
      guard let bench else { throw .noHair }

      isWorking = true
      defer
      {
        isWorking = false
        pump()
      }
      let result = await onQueue
      {
        Result
        { () throws(Refusal) in
          try body(bench)
          bench.replant()
        }
      }
      do { try result.get() }
      catch
      {
        layout?.status = error.why
        throw error
      }
      await keep(name, hiding: meshes)
    }

    /// Waits until every stroke so far is in the scene, for scripts.
    func settle() async
    {
      while isWorking
        || !waiting.isEmpty
        || hasStrokeEnded
      {
        try? await Task.sleep(for: .milliseconds(5))
      }
    }

    // MARK: settings

    func set(_ key: WritableKeyPath<Look, Double> & Sendable,
             _ value: Double)
    {
      look[keyPath: key] = value
      lookChanged()
    }

    func paint(root: SIMD3<Float>? = nil,
               tip: SIMD3<Float>? = nil)
    {
      look.root = root ?? look.root
      look.end = tip ?? look.end
      lookChanged()
    }

    /// Gives the hair a whole look at once.
    func wear(_ look: Look) async
    {
      lookChange?.cancel()
      lookChange = nil
      self.look = look
      guard guideCount > 0
      else
      {
        bench?.opened.look = look
        return
      }

      try? await change("Look of") { bench in bench.opened.look = look }
    }

    /// Writes the look once the slider rests, so that a drag is one undo step.
    private func lookChanged()
    {
      lookChange?.cancel()
      lookChange = Task
      {
        try? await Task.sleep(for: .milliseconds(150))
        guard !Task.isCancelled else { return }

        commitLook()
      }
    }

    private func commitLook()
    {
      guard running else { return }

      let look = look
      Task { await wear(look) }
    }

    private func unusedLook()
    {
      let look = look
      guard running, guideCount > 0
      else
      {
        bench?.opened.look = look
        return
      }

      Task { try? await change("Look of") { bench in bench.opened.look = look } }
    }

    /// Changes how many points each guide and strand has, for hair that bends more sharply.
    func setAlong(_ count: Int) async
    {
      let count = min(max(count, Guides.fewestPoints), Guides.mostPoints)
      along = count
      guard guideCount > 0
      else
      {
        bench?.opened.guides.along = count
        return
      }

      try? await change("Points of") { bench in bench.opened.guides = bench.opened.guides.resampled(count) }
    }

    /// Changes the meshes the hair rests on and those whose joints it follows.
    func rest(on bodies: [String]? = nil,
              follow follows: [String]? = nil) async
    {
      do { try await reopen(bodies: bodies, follows: follows) } catch { return }

      guard guideCount > 0 else { return }

      if bodies == nil { try? await change("Joints of") { _ in } }
      else { try? await change("Rest") { $0.rest() } }
    }

    /// Opens the hair again with other meshes around it. Hair that hasn't grown yet keeps the look it was given.
    private func reopen(bodies: [String]? = nil,
                        follows: [String]? = nil) async throws(Refusal)
    {
      guard let mesh else { return }

      let look = look
      let along = along
      try await open(mesh,
                     bodies: bodies ?? self.bodies,
                     follows: follows ?? self.follows)
      guard guideCount == 0 else { return }

      bench?.opened.look = look
      bench?.opened.guides.along = along
      self.look = look
      self.along = along
    }

    /// Grows hair along the strips that other meshes are made of, and hides those. The hair moves with their joints.
    func grow(alongStrips meshes: [String]) async throws(Refusal)
    {
      guard let layout, let bench else { return }

      await settle()
      let time = layout.hydra.currentTimeCode
      let shortest = shortestStrip
      let read = await onStage(layout)
      { stage in
        Result
        { () throws(Refusal) in
          try bench.opened.strips(in: meshes,
                                  on: stage,
                                  shortest: shortest,
                                  time: time)
        }
      }

      do
      {
        let (guides, used) = try read.get()
        try await reopen(follows: follows + used.filter { !follows.contains($0) })
        try await change("Strips to",
                         hiding: used) { bench in bench.opened.guides = bench.opened.guides.joined(with: guides) }
      }
      catch
      {
        layout.status = error.why
        throw error
      }
    }

    // MARK: selection and braids

    enum Picks: String, CaseIterable
    {
      case all = "All"
      case none = "None"
      case others = "Others"
      case loose = "Loose"
    }

    func pick(_ picks: Picks) async
    {
      guard let bench else { return }

      await settle()
      await onQueue
      {
        for guide in bench.opened.guides.picked.indices
        {
          switch picks
          {
            case .all: bench.opened.guides.picked[guide] = true
            case .none: bench.opened.guides.picked[guide] = false
            case .others: bench.opened.guides.picked[guide].toggle()
            case .loose: bench.opened.guides.picked[guide] = bench.opened.guides.parts[guide] == 0
          }
        }
      }
      await show(bench)
    }

    /// Weaves the selected hair into a braid along a path, and its other side along the mirrored path when both sides
    /// are worked on.
    func braid(along places: [Place]) async throws(Refusal)
    {
      let path = places.map(\.made)
      let weave = weave
      let isMirrored = isMirrored
      try await change("Braid")
      { bench throws(Refusal) in
        let middle = bench.opened.skin.middle.x
        let side = path.reduce(Float(0)) { $0 + $1.x - middle }
        var guides = bench.opened.guides
        let picked = guides.picked

        func weaveSide(_ path: [SIMD3<Float>],
                       _ isThisSide: (Float) -> Bool) throws(Refusal)
        {
          for guide in 0 ..< guides.count
          {
            guides.picked[guide] = picked[guide] && isThisSide(guides.root(guide).x - middle)
          }
          try Kraken.Groom.braid(&guides,
                                 along: path,
                                 weave,
                                 on: bench.opened.skin,
                                 bench.opened.rests)
        }

        if isMirrored
        {
          try weaveSide(path) { $0 * side > 0 }
          try weaveSide(path.map { SIMD3(2 * middle - $0.x, $0.y, $0.z) }) { $0 * side <= 0 }
        }
        else { try weaveSide(path) { _ in true } }
        bench.opened.guides = guides
      }
    }

    func unbraid() async
    {
      try? await change("Unbraid") { bench in Kraken.Groom.unbraid(&bench.opened.guides) }
    }

    // MARK: finding hair

    /// Returns where a ray in the world, in meters, meets the hair or the skin.
    func find(from origin: SIMD3<Double>,
              along direction: SIMD3<Double>,
              on surface: Surface) -> Place?
    {
      guard let opened else { return nil }

      let from = SIMD3<Float>(origin - opened.stand.origin)
      let way = SIMD3<Float>(direction)
      let skin = opened.posed.hit(from: from, along: way)
      let body = opened.posedRests?.hit(from: from, along: way)
      var nearest = min(skin?.distance ?? .infinity, body?.distance ?? .infinity)
      var place: Place?
      if let skin, skin.distance <= nearest
      {
        place = Place(at: skin.spot.point, matrix: opened.matrix(at: skin.spot))
      }
      if surface == .skin { return place }

      if place == nil, let body
      {
        place = Place(at: body.spot.point, matrix: matrix(near: body.spot.point))
      }
      if surface == .body, place != nil { return place }

      let reach = Float(min(size * 0.4, 0.01))
      for (i, p) in view.points.enumerated()
      {
        let away = Akari.Math.dot(p - from, way)
        guard away > 0,
              away < nearest,
              Akari.Math.distanceSquared(from + way * away, p) < reach * reach else { continue }

        nearest = away
        place = Place(at: from + way * away, matrix: view.matrices[i])
      }
      return place
    }

    /// The matrix of the hair or skin nearest to a place.
    private func matrix(near p: SIMD3<Float>) -> SIMD16<Float>
    {
      guard let opened else { return .zero }

      let hair = view.points.indices.min
      {
        Akari.Math.distanceSquared(view.points[$0], p) < Akari.Math.distanceSquared(view.points[$1], p)
      }
      let away = hair.map { Akari.Math.distance(view.points[$0], p) } ?? .infinity
      if let spot = opened.posed.nearest(to: p, within: min(away, 1)) { return opened.matrix(at: spot) }
      return hair.map { view.matrices[$0] } ?? opened.stand.joints[0]
    }

    /// The place on or near the hair that a script names, in meters in the world.
    func place(at world: SIMD3<Double>) -> Place?
    {
      opened.map
      {
        let at = SIMD3<Float>(world - $0.stand.origin)
        return Place(at: at, matrix: matrix(near: at))
      }
    }

    /// A place in the world, from the origin of the mesh's stand.
    func local(_ world: SIMD3<Double>) -> SIMD3<Float>
    {
      SIMD3<Float>(world - (opened?.stand.origin ?? .zero))
    }

    /// The prim that holds the hair, once some has grown.
    var hair: String?
    {
      opened?.hair
    }

    /// How long the guides are on average, in meters.
    var averageLength: Double
    {
      let guides = view.guides
      guard guides.count > 0 else { return 0 }

      return (0 ..< guides.count).reduce(0) { $0 + Double(Kraken.Groom.length(guides.points[guides.range($1)])) }
        / Double(guides.count)
    }

    /// Where a place is in the world, in meters.
    func inWorld(_ p: SIMD3<Float>) -> SIMD3<Double>
    {
      SIMD3<Double>(p) + (opened?.stand.origin ?? .zero)
    }

    // MARK: strokes

    func hover(_ place: Place?)
    {
      guard place?.at != under?.at else { return }

      under = place
      changed()
    }

    func press(_ place: Place,
               inverts: Bool = false)
    {
      isInverted = inverts
      isPressed = true
      under = place
      trail = [place]
      if tool != .comb, tool != .braid
      {
        touch(place, by: .zero)
      }
      changed()
    }

    /// Goes on with a stroke, with touches close enough that a fast one leaves no gaps.
    func drag(to place: Place)
    {
      guard let last = trail.last else { return }

      let way = place.at - last.at
      let step = Float(size) * 0.25
      let count = min(Int((Akari.Math.length(way) / step).rounded(.up)), 24)
      guard count > 0 else { return }

      if tool == .braid { trail.append(place) }
      else
      {
        let by = way / Float(count)
        for k in 1 ... count
        {
          touch(Place(at: last.at + by * Float(k - 1), matrix: place.matrix),
                by: by)
        }
        trail = [place]
      }
      under = place
      changed()
    }

    func release()
    {
      guard isPressed else { return }

      isPressed = false
      let places = trail
      trail = []
      if tool == .braid { Task { try? await braid(along: places) } }
      else
      {
        hasStrokeEnded = true
        pump()
      }
      changed()
    }

    /// Which way hair falls at a place, as the mesh was made.
    private func down(at place: Place) -> SIMD3<Float>
    {
      let down: SIMD3<Float> = layout?.isZUp == true ? SIMD3(0, 0, -1) : SIMD3(0, -1, 0)
      return Kraken.Groom.unit(Stand.unturned(down, place.matrix), or: down)
    }

    private func touch(_ place: Place,
                       by: SIMD3<Float>)
    {
      let dab = Dab(center: place.made,
                    radius: Float(size),
                    strength: Float(strength),
                    by: Stand.unturned(by, place.matrix),
                    down: down(at: place),
                    inverts: isInverted)
      waiting.append(Touch(tool: tool,
                           dab: dab,
                           sprout: sprout))
      if isMirrored, let middle = opened?.skin.middle.x
      {
        // Seen in a mirror, a twist turns the other way.
        var other = dab.mirrored(across: middle)
        if tool == .twist { other.inverts.toggle() }
        waiting.append(Touch(tool: tool,
                             dab: other,
                             sprout: sprout))
      }
      pump()
    }
  }
}

extension Kraken.Groom.Bench
{
  nonisolated var hasHair: Bool
  {
    opened.hair != nil
  }
}

extension Kraken.Groom.Opened
{
  /// The matrix that stands a place on the skin where it is.
  nonisolated func matrix(at spot: Kraken.Groom.Skin.Spot) -> SIMD16<Float>
  {
    guard weights != nil else { return stand.joints[0] }

    return stand.matrix(pull(skin.triangles[spot.triangle], SIMD3(1 - spot.u - spot.v, spot.u, spot.v)))
  }
}
