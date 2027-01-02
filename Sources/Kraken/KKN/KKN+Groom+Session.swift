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
    /// Which way the hair or skin faces there.
    var normal = SIMD3<Float>(0, 1, 0)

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
  final class Session: Kraken.BrushHolder
  {
    static let defaultSize = 0.03
    static let defaultStrength = 0.5

    weak var layout: Kraken.Layout?

    /// The mesh whose hair is groomed, or nil while none is.
    @Published private(set) var mesh: String?
    @Published var tool = Tool.add
    {
      didSet { isPutDown = false }
    }

    /// Whether the brush is put down, so that the viewport's own tools pick and move prims.
    @Published var isPutDown = false
    {
      didSet { changed() }
    }

    @Published var radius = Kraken.Brush.radius
    {
      didSet { changed() }
    }

    /// How far around its places a stroke works, in meters. In the viewport each press sets it from the radius.
    var size = Session.defaultSize

    @Published var strength = Session.defaultStrength
    @Published var showsRing = true
    {
      didSet { changed() }
    }

    /// The axes of the mesh that the brushes mirror across, through its middle.
    @Published var mirror = Kraken.MirrorAxes()
    /// Whether the brushes are laid out under the viewport.
    @Published var showsShelf = true
    /// Whether the viewport draws every guide over the hair.
    @Published var showsGuides = false
    {
      didSet { changed() }
    }

    @Published var sprout = Sprout()
    @Published var weave = Weave()
    /// Strips shorter than this don't turn into hair, in meters.
    @Published var shortestStrip = 0.02
    /// How many times further the sliders for lengths go, so that a giant can have hair its size.
    @Published private(set) var reach = 1.0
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

    /// The hair that is groomed now, which redo brings back after undo took it away.
    private var own: String?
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

    /// Whether hair is being opened right now.
    private(set) var isStarting = false

    var running: Bool
    {
      mesh != nil
    }

    /// Whether the pointer grooms hair in the viewport.
    var holdsBrush: Bool
    {
      mesh != nil && !isPutDown
    }

    private func changed()
    {
      version += 1
    }

    // MARK: starting and ending

    /// Opens the hair on a mesh, or gets a mesh without any ready to grow some. The Strands tab opens for it, since that
    /// is where hair is groomed. `adding` grows another hair beside the one a mesh has.
    func start(_ path: String,
               adding: Bool = false) async throws(Refusal)
    {
      guard let layout else { return }

      isStarting = true
      defer { isStarting = false }
      await finish()
      if layout.tab != .grooming { layout.open(.grooming) }

      do
      {
        try await open(path, adding: adding)
      }
      catch
      {
        layout.status = error.why
        throw error
      }
      layout.inspector.open(.groom)
    }

    private func open(_ path: String,
                      adding: Bool = false,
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
                          adding: adding,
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
      reach = max(Double(opened.skin.radius), 1)
      remember(opened.hair)
      adopt(opened, view)
    }

    private func remember(_ hair: String?)
    {
      guard let hair else { return }

      own = hair
      touched.insert(hair)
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
      own = nil
      mesh = nil
      view = View()
      under = nil
      trail = []
      waiting = []
      isPressed = false
      changed()
      // the mesh has hair now, which the panel learns by reading it again
      layout?.inspector.reload()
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

      let own = own
      Task
      {
        // Undo can take away the hair itself, and then the mesh is ready to grow it again.
        let isThere = await onStage(layout) { stage in own.flatMap { Kraken.SceneEdit.prim(stage, $0) } != nil }
        do { try await open(isThere ? own ?? mesh : mesh, adding: !isThere) } catch { stop() }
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
      remember(bench.opened.hair)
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
      try await open(opened?.hair ?? mesh,
                     adding: opened?.hair == nil,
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

    /// Weaves the selected hair into a braid along a path. While mirrored, the hair on every other side goes along the
    /// path as it is mirrored to there.
    func braid(along places: [Place]) async throws(Refusal)
    {
      let path = places.map(\.made)
      let weave = weave
      let mirror = mirror
      try await change("Braid")
      { bench throws(Refusal) in
        let middle = bench.opened.skin.middle
        let lean = path.reduce(SIMD3<Float>.zero) { $0 + $1 - middle }
        var guides = bench.opened.guides
        let picked = guides.picked.indices.filter { guides.picked[$0] }

        func isOn(_ side: SIMD3<Float>,
                  _ guide: Int) -> Bool
        {
          let same = (guides.root(guide) - middle) * lean
          return mirror.axes.allSatisfy { (same[$0.rawValue] > 0) == (side[$0.rawValue] > 0) }
        }

        let sides = mirror.sides.map { side in (side: side, guides: picked.filter { isOn(side, $0) }) }
          .filter { !$0.guides.isEmpty }
        guard !sides.isEmpty else { throw .noneBraided }

        for (side, members) in sides
        {
          for guide in guides.picked.indices
          {
            guides.picked[guide] = false
          }
          for guide in members
          {
            guides.picked[guide] = true
          }
          try Kraken.Groom.braid(&guides,
                                 along: path.map { middle + ($0 - middle) * side },
                                 weave,
                                 on: bench.opened.skin,
                                 bench.opened.rests)
        }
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
        place = Place(at: skin.spot.point,
                      matrix: opened.matrix(at: skin.spot),
                      normal: skin.spot.normal)
      }
      if surface == .skin { return place }

      if place == nil, let body
      {
        place = Place(at: body.spot.point,
                      matrix: matrix(near: body.spot.point),
                      normal: body.spot.normal)
      }
      if surface == .body, place != nil { return place }

      let reach = Float(min(size * 0.4, 0.01))
      var strand: Int?
      for (i, p) in view.points.enumerated()
      {
        let away = Akari.Math.dot(p - from, way)
        guard away > 0,
              away < nearest,
              Akari.Math.distanceSquared(from + way * away, p) < reach * reach else { continue }

        nearest = away
        strand = i
      }
      guard let strand else { return place }

      let at = from + way * nearest
      return Place(at: at,
                   matrix: view.matrices[strand],
                   normal: hairNormal(at: at, seenAlong: way))
    }

    /// Which way the hair around a place faces, from a plane laid through the strands that are in front there.
    private func hairNormal(at place: SIMD3<Float>,
                            seenAlong way: SIMD3<Float>) -> SIMD3<Float>
    {
      let across = Kraken.Groom.unit(Akari.Math.cross(way, abs(way.y) < 0.9 ? SIMD3(0, 1, 0) : SIMD3(1, 0, 0)),
                                     or: SIMD3(1, 0, 0))
      let up = Akari.Math.cross(across, way)
      let cells = 8
      let reach = Float(size)
      var front = [SIMD3<Float>](repeating: SIMD3(0, 0, .infinity), count: cells * cells)
      for p in view.points
      {
        let by = p - place
        guard Akari.Math.dot(by, by) < reach * reach else { continue }

        let at = SIMD3(Akari.Math.dot(by, across), Akari.Math.dot(by, up), Akari.Math.dot(by, way))
        let cell = (SIMD2(at.x, at.y) / reach * 0.5 + 0.5) * Float(cells)
        let index = min(Int(cell.y), cells - 1) * cells + min(Int(cell.x), cells - 1)
        if at.z < front[index].z { front[index] = at }
      }

      let seen = front.filter { $0.z < .infinity }
      guard seen.count > 3 else { return -way }

      let middle = seen.reduce(.zero, +) / Float(seen.count)
      var squares = SIMD3<Float>.zero
      var slopes = SIMD2<Float>.zero
      for at in seen
      {
        let by = at - middle
        squares += SIMD3(by.x, by.y, by.x) * SIMD3(by.x, by.y, by.y)
        slopes += SIMD2(by.x, by.y) * by.z
      }

      let spread = squares.x * squares.y - squares.z * squares.z
      guard spread > squares.x * squares.y * 0.01 else { return -way }

      let x = (slopes.x * squares.y - slopes.y * squares.z) / spread
      let y = (slopes.y * squares.x - slopes.x * squares.z) / spread
      return Kraken.Groom.unit(across * x + up * y - way, or: -way)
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
        return Place(at: at,
                     matrix: matrix(near: at),
                     normal: $0.posed.nearest(to: at, within: 1)?.normal ?? SIMD3(0, 1, 0))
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
      let middle = opened?.skin.middle ?? .zero
      for side in mirror.sides
      {
        var mirrored = dab.mirrored(to: side, around: middle)
        // Seen in a mirror, a twist turns the other way.
        if tool == .twist, side.x * side.y * side.z < 0 { mirrored.inverts.toggle() }
        waiting.append(Touch(tool: tool,
                             dab: mirrored,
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
