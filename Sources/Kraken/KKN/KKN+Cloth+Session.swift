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

extension Kraken.Cloth
{
  /// Draping a mesh as cloth, live in the viewport. The garment hangs, is pulled and pinned by hand and rests on the
  /// meshes chosen as colliders. Nothing it does reaches the scene until it is kept.
  @MainActor
  final class Session: ObservableObject
  {
    /// A handful of cloth that follows the pointer.
    private struct Grab
    {
      /// Where each held point was when the hand closed.
      var from: [Int: SIMD3<Double>]
      var anchor: SIMD3<Double>
      var by = SIMD3<Double>.zero

      var places: [Int: SIMD3<Double>]
      {
        from.mapValues { $0 + by }
      }
    }

    static let defaultHand = 0.03

    weak var layout: Kraken.Layout?

    /// The mesh that drapes, or nil while none does.
    @Published private(set) var path: String?
    @Published private(set) var pins: [Int: SIMD3<Double>] = [:]
    @Published private(set) var colliders: [String] = []
    /// What the pins go along with while a shot is recorded, or nil when they stay where they are.
    @Published var carrier: String?
    @Published var settings = Settings()
    /// The settings on the frame that shows while any are animated, left unpublished so that the panel isn't laid out
    /// again every frame.
    private(set) var live: Settings?
    /// Which settings are animated, by name.
    private(set) var keys: [String: Kraken.KeyState] = [:]
    @Published var playing = true
    {
      didSet { if playing { play() } }
    }

    /// Whether the next click in the viewport picks a collider.
    @Published var picking = false
    /// How far around the pointer a pull takes hold, in meters.
    @Published var hand = Session.defaultHand
    /// Whether what is pulled stays pinned where it is let go.
    @Published var pinsDropped = false
    /// How the next garment that is hung on a character swings.
    @Published var hanging = Hanging()

    private(set) var surface = Surface()
    /// Counts each new shape. The viewport redraws when it changes.
    private(set) var version = 0

    var garment: Garment?
    private var grab: Grab?

    let queue = DispatchQueue(label: "kraken.cloth", qos: .userInteractive)
    var loop: Task<Void, Never>?
    private var isSwinging = false
    /// How long the wind has blown on the garment, in seconds.
    private var blown = 0.0
    private var last: ContinuousClock.Instant?
    /// The time the colliders were last read at, or nil when they must be read again.
    private var bodiesAt: Double?

    var running: Bool
    {
      garment != nil
    }

    private func changed()
    {
      version += 1
    }

    // MARK: starting

    /// Turns a mesh into cloth that rests on what it did before and on `more`.
    func start(_ path: String,
               on more: [String] = []) async throws(Refusal)
    {
      guard let layout else { return }

      if running { stop() }
      if layout.mode == .edit { layout.exitEdit() }

      let time = layout.hydra.currentTimeCode
      let read = await onStage(layout)
      { stage in
        Result { () throws(Refusal) in try Start(stage, path, time: time) }
      }

      do
      {
        try begin(read.get(), on: more)
      }
      catch
      {
        layout.status = error.why
        throw error
      }
    }

    private func begin(_ start: Start,
                       on more: [String])
    {
      garment = Garment(start)
      surface = Surface(start)
      path = start.path
      settings = start.settings
      pins = Dictionary(uniqueKeysWithValues: Set(start.pins).map { ($0, start.points[$0]) })

      colliders = []
      addColliders(start.colliders + more)
      carrier = start.carrier
      blown = 0
      live = nil
      keys = [:]
      followFrame()

      layout?.inspector.open(.cloth)
      layout?.status = "drag the cloth to pull it, shift click to pin it"

      last = nil
      playing = true
      changed()
    }

    /// Cuts a new garment around some prims and drapes it on them, returning its path.
    @discardableResult
    func make(_ pattern: Pattern,
              weave: Weave,
              around bodies: [String]) async throws(Refusal) -> String
    {
      guard let layout else { throw .nothingToWear }

      if running { stop() }

      let time = layout.hydra.currentTimeCode
      let isZUp = layout.stageMetrics.isZUp
      let stance = stance()

      layout.checkpoint("New \(pattern.rawValue)")
      let made = await onStage(layout)
      { stage -> String? in
        var reader = BodyReader(stage,
                                time: time,
                                stance: stance)
        let points = reader.read(bodies).flatMap(\.points)
        guard let first = points.first else { return nil }

        let cutter = Cutter(low: points.reduce(first) { pointwiseMin($0, $1) },
                            high: points.reduce(first) { pointwiseMax($0, $1) },
                            weave: weave,
                            isZUp: isZUp)
        return cutter.cut(pattern).write(stage, named: pattern.rawValue)
      }

      guard let made
      else
      {
        layout.status = Refusal.nothingToWear.why
        throw .nothingToWear
      }

      layout.primsChanged()
      layout.select([made])
      try await start(made, on: bodies)
      return made
    }

    // MARK: keys

    func target(_ name: String) -> Kraken.KeyTarget
    {
      Kraken.KeyTarget(path: path ?? "", name: Settings.attribute(name).string)
    }

    /// Takes the settings that are animated to the frame the playhead is on.
    func followFrame()
    {
      guard let layout, let path else { return }

      let time = layout.hydra.currentTimeCode
      let settings = settings
      layout.onStage
      { [weak self] stage in
        guard let prim = Kraken.SceneEdit.prim(stage, path) else { return }

        var now = settings
        let states = now.follow(prim, at: time)
        let shown = now

        DispatchQueue.main.async
        { [weak self] in
          guard let self, self.path == path else { return }

          keys = states
          live = states.isEmpty ? nil : shown
        }
      }
    }

    func set(_ name: String,
             _ value: Double)
    {
      guard let key = Settings.names[name] else { return }

      settings[keyPath: key] = value
      live?[keyPath: key] = value

      let isAnimated = keys[name] ?? Kraken.KeyState.none != Kraken.KeyState.none
      guard let keyframes = layout?.keyframes, isAnimated || keyframes.autoKey else { return }

      let target = target(name)
      _ = keyframes.write(target, animated: isAnimated) { Self.assign($0, target, value) }
    }

    /// What a setting's first key holds, since nothing of a garment is on the mesh until it is kept.
    func seed(_ target: Kraken.KeyTarget) -> (@Sendable (UsdStage) -> Void)?
    {
      guard target.path == path,
            let (name, key) = Settings.names.first(where: { Settings.attribute($0.key).string == target.name }),
            keys[name] == nil else { return nil }

      let value = settings[keyPath: key]
      return { stage in _ = Kraken.Authoring.edit(stage, target.path) { _, stage in Self.assign(stage, target, value) } }
    }

    private nonisolated static func assign(_ stage: UsdStage,
                                           _ target: Kraken.KeyTarget,
                                           _ value: Double) -> Bool
    {
      guard let prim = Kraken.SceneEdit.prim(stage, target.path) else { return false }

      let name = Tf.Token(target.name)
      let attribute = prim.attribute(named: name) ?? prim.createAttribute(name: name,
                                                                          typeName: Sdf.getValueType(for: .double),
                                                                          custom: false)
      return attribute?.Set(value, Pixar.UsdTimeCode.Default()) ?? false
    }

    /// Keys settings on a frame, without the playhead having to go there.
    func key(_ values: [String: Double],
             on frame: Double) async
    {
      guard let layout, let path else { return }

      layout.checkpoint("Key Cloth")
      let own = settings
      await onStage(layout)
      { stage in
        for (name, value) in values
        {
          guard let key = Settings.names[name] else { continue }

          let target = Kraken.KeyTarget(path: path, name: Settings.attribute(name).string)
          if Kraken.SceneEdit.prim(stage, path)?.attribute(named: Settings.attribute(name)) == nil
          {
            _ = Kraken.Authoring.edit(stage, path) { _, stage in Self.assign(stage, target, own[keyPath: key]) }
          }
          Kraken.SceneEdit.setKey(stage,
                                  path,
                                  target.name,
                                  frame,
                                  Pixar.VtValue(value))
        }
      }
      layout.keyframes.changed(reload: true)
    }

    // MARK: ending

    /// Lets the cloth go back to how it was, and leaves the scene as it is.
    func stop()
    {
      guard let path else { return }

      clear()
      uncover(path)
    }

    /// Writes the garment the way it hangs now, as one undo step.
    func keep()
    {
      guard let layout, let start = garment?.start else { return }

      let points = surface.points
      let settings = settings
      let pins = pins.keys.sorted()
      let colliders = colliders
      let carrier = carrier
      let time = layout.hydra.currentTimeCode
      clear()

      layout.checkpoint("Drape Cloth")
      layout.onStage
      { stage in
        Start.uncover(start.path,
                      on: stage,
                      at: time)
        start.keep(points,
                   settings: settings,
                   pins: pins,
                   colliders: colliders,
                   carrier: carrier,
                   on: stage)
        Kraken.Modifiers.sync(stage, start.path, time)
      }

      layout.primsChanged()
      layout.refresh()
      layout.status = "kept the cloth as it hangs"
    }

    /// Puts the garment back where it started, pins and all.
    func reset()
    {
      guard let garment else { return }

      grab = nil
      surface.points = garment.start.points
      pins = Dictionary(uniqueKeysWithValues: pins.keys.map { ($0, surface.points[$0]) })
      queue.async { garment.reset() }
      changed()

      if !playing { Task { await swing(0) } }
    }

    func clear()
    {
      garment = nil
      grab = nil
      path = nil
      pins = [:]
      colliders = []
      carrier = nil
      picking = false
      surface = Surface()
      changed()
    }

    /// Takes the preview off a mesh, unless it is draping again by now.
    private func uncover(_ path: String)
    {
      guard let layout, self.path != path else { return }

      let time = layout.hydra.currentTimeCode
      layout.onStage { Start.uncover(path, on: $0, at: time) }
      layout.refresh()
    }

    // MARK: running

    /// Swings the garment on in step with the clock for as long as it plays.
    private func play()
    {
      let before = loop
      before?.cancel()

      loop = Task
      {
        await before?.value
        while playing, running, !Task.isCancelled
        {
          await playFrame()
        }
      }
    }

    private func playFrame() async
    {
      let frame = Duration.seconds(1.0 / 60.0)
      let now = ContinuousClock.now
      let passed = last.map { now - $0 } ?? frame
      last = now

      // a slow frame slows the cloth down instead of throwing it about
      await swing(Self.seconds(min(passed, frame * 2)))

      let left = frame - (ContinuousClock.now - now)
      try? await Task.sleep(for: max(left, .milliseconds(1)))
    }

    /// Drapes for a while without waiting for the clock, for scripts.
    func run(_ seconds: Double) async
    {
      playing = false
      await loop?.value

      var left = seconds
      repeat
      {
        let part = min(left, 0.25)
        await swing(part)
        left -= part
      }
      while left > 1e-6 && running
    }

    /// Runs the solver over some time, then shows where the garment ends up.
    private func swing(_ seconds: Double) async
    {
      guard let layout, let garment, !isSwinging else { return }

      isSwinging = true
      defer { isSwinging = false }

      let bodies = await movedBodies(layout, garment.start.path)
      let points = await solve(garment,
                               seconds,
                               bodies,
                               isZUp: layout.stageMetrics.isZUp)
      await onStage(layout) { garment.start.show(points, on: $0) }

      guard self.garment === garment
      else
      {
        // it was let go meanwhile, so what was just shown comes off again
        uncover(garment.start.path)
        return
      }

      surface.points = points
      changed()
    }

    /// The colliders where they stand now, or nil when none can have moved.
    private func movedBodies(_ layout: Kraken.Layout,
                             _ garment: String) async -> [Body]?
    {
      let time = layout.hydra.currentTimeCode
      let stance = stance()
      guard bodiesAt != time || stance != nil else { return nil }

      bodiesAt = time
      let colliders = colliders
      return await onStage(layout)
      { stage in
        var reader = BodyReader(stage,
                                time: time,
                                stance: stance,
                                garment: garment)
        return reader.read(colliders)
      }
    }

    private func solve(_ garment: Garment,
                       _ seconds: Double,
                       _ bodies: [Body]?,
                       isZUp: Bool) async -> [SIMD3<Double>]
    {
      let settings = live ?? settings
      let held = pins.merging(grab?.places ?? [:]) { $1 }
      let moment = blown
      blown += seconds

      return await withCheckedContinuation
      { done in
        queue.async
        {
          if let bodies { garment.rest(on: bodies) }
          garment.apply(settings,
                        at: moment,
                        isZUp: isZUp)
          garment.hold(held)
          garment.swing(seconds)
          done.resume(returning: garment.points)
        }
      }
    }

    func onStage<T: Sendable>(_ layout: Kraken.Layout,
                              _ work: @escaping @Sendable (UsdStage) -> T) async -> T
    {
      await withCheckedContinuation
      { done in
        layout.onStage { done.resume(returning: work($0)) }
      }
    }

    private func stance() -> Stance?
    {
      guard let posing = layout?.posing,
            posing.isActive,
            let rig = posing.rig,
            let current = posing.current else { return nil }

      return Stance(skeleton: rig.skeleton, jointToSkeleton: current.jointToSkeleton)
    }

    private static func seconds(_ span: Duration) -> Double
    {
      Double(span.components.seconds) + Double(span.components.attoseconds) * 1e-18
    }

    // MARK: pins

    /// Pins the top edge of the garment, which is what it hangs from.
    func pinTop()
    {
      guard let garment, let layout else { return }

      pin(surface.top(of: garment.start.rims, up: layout.stageMetrics.isZUp ? 2 : 1))
    }

    func pin(_ points: [Int])
    {
      for point in points where surface.points.indices.contains(point)
      {
        pins[point] = surface.points[point]
      }
      changed()
    }

    /// Pins the cloth at a point, or lets go of the pins there.
    func togglePin(_ point: Int)
    {
      let at = surface.points[point]
      let reach = max(hand * 0.5, 1e-4)
      let others = pins.filter { Akari.Math.length($0.value - at) > reach }

      if others.count < pins.count { pins = others } else { pins[point] = at }
      changed()
    }

    func clearPins()
    {
      pins = [:]
      changed()
    }

    // MARK: colliders

    func addColliders(_ paths: [String])
    {
      for path in paths where path != self.path && !colliders.contains(path)
      {
        colliders.append(path)
      }
      bodiesAt = nil
    }

    func removeCollider(_ path: String)
    {
      colliders.removeAll { $0 == path }
      bodiesAt = nil
    }

    // MARK: the hand

    var pulling: Bool
    {
      grab != nil
    }

    /// Where the hand first closed.
    var anchor: SIMD3<Double>?
    {
      grab?.anchor
    }

    /// The points in the hand, where they are pulled to.
    var inHand: [SIMD3<Double>]
    {
      grab.map { Array($0.places.values) } ?? []
    }

    /// Closes the hand on the cloth around a point.
    func take(_ point: Int,
              at place: SIMD3<Double>)
    {
      let near = surface.points.indices.filter { Akari.Math.length(surface.points[$0] - place) <= hand }
      let from = Set(near + [point]).map { ($0, surface.points[$0]) }
      grab = Grab(from: Dictionary(uniqueKeysWithValues: from), anchor: place)

      if !playing { playing = true }
      changed()
    }

    func pull(by offset: SIMD3<Double>)
    {
      grab?.by = offset
      changed()
    }

    /// Opens the hand. A pin that was pulled stays where it was pulled to.
    func drop()
    {
      guard let grab else { return }

      for (point, place) in grab.places where pinsDropped || pins[point] != nil
      {
        pins[point] = place
      }
      self.grab = nil
      changed()
    }
  }
}
