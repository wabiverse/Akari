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
import AkariGame
import AkariRender
import CxxStdlib
import Foundation
import HdAkari
import HydraKit
import LatticeUSD
#if os(macOS)
  import AppKit
#endif

extension Kraken.GameSave
{
  /// A saved game on disk.
  struct Slot: Hashable
  {
    var name: String
    var file: URL
    var date: Date

    /// The save that a game writes by itself, over and over.
    static let autosave = "Autosave"
    /// The save a script writes when it doesn't name one.
    static let usual = "Save"
  }

  /// Writes saves one after another, behind the game.
  static let queue = DispatchQueue(label: "org.wabi.kraken.game-saves",
                                   qos: .utility)

  /// Returns the folder that holds a scene's saves, which is beside the scene. A scene that ships with Kraken can't be
  /// written beside, so its saves go with the app's own files.
  static func folder(for scene: URL) -> URL
  {
    let name = "Saves/" + scene.deletingPathExtension().lastPathComponent
    guard Kraken.Lib.StageManager.isShipped(scene.path)
    else { return scene.deletingLastPathComponent().appendingPathComponent(name, isDirectory: true) }

    let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    return support.appendingPathComponent("Kraken/" + name, isDirectory: true)
  }

  /// Returns the saved games of a scene, newest first.
  static func slots(for scene: URL) -> [Slot]
  {
    let files = (try? FileManager.default.contentsOfDirectory(at: folder(for: scene),
                                                              includingPropertiesForKeys: [.contentModificationDateKey],
                                                              options: .skipsHiddenFiles)) ?? []
    return files
      .filter { $0.pathExtension == "usda" }
      .map
      { file in
        let date = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        return Slot(name: file.deletingPathExtension().lastPathComponent,
                    file: file,
                    date: date ?? .distantPast)
      }
      .sorted { $0.date > $1.date }
  }

  /// Returns the slot that a save of this name goes into.
  static func slot(named name: String,
                   for scene: URL) -> Slot
  {
    let clean = name.map { "/:\n".contains($0) ? "-" : String($0) }.joined().trimmingCharacters(in: .whitespaces)
    let title = clean.isEmpty || clean.hasPrefix(".") ? Slot.usual : clean
    return Slot(name: title,
                file: folder(for: scene).appendingPathComponent(title + ".usda"),
                date: Date())
  }
}

// MARK: putting models on the stage

extension Kraken.GameSave
{
  /// Puts the models the game had put in back on the stage, in the session layer that is never saved.
  func place(on stage: UsdStage)
  {
    guard !spawned.isEmpty else { return }

    let known = Set(spawned.map(\.path))
    let models = Self(places: places.filter { known.contains($0.key) },
                      spawned: spawned)

    // They are written off the stage first and come onto it as one change, so that hydra takes them in once.
    let scratch = UsdStage.createInMemory("Spawned.usda")
    models.write(to: scratch,
                 inside: nil)
    let session = stage.GetSessionLayer()
    Kraken.Authoring.unrecorded
    {
      Kraken.Authoring.inSession(stage)
      {
        USDChanges.batched
        {
          USDStageSource(stage: stage).overridePrims(at: spawned.map(\.path))
          for path in spawned.map({ Sdf.Path($0.path) })
          {
            _ = Pixar.SdfCopySpec(scratch.getRootLayer(),
                                  path,
                                  session,
                                  path)
          }
        }
      }

      for spawn in spawned
      {
        Kraken.SceneEdit.adoptLegacyBindings(stage, under: stage.GetPrimAtPath(Sdf.Path(spawn.path)))
      }
    }
  }

  /// Takes models that a game put in off the stage.
  static func takeOff(_ paths: [String],
                      _ stage: UsdStage)
  {
    Kraken.Authoring.unrecorded
    {
      Kraken.Authoring.inSession(stage)
      {
        USDChanges.batched { paths.forEach { _ = stage.RemovePrim(Sdf.Path($0)) } }
      }
    }
  }
}

// MARK: the running game

extension Kraken.GameSession
{
  /// Copies the moment out of the running game, as what is different from the scene.
  private func moment(_ reading: Kraken.GameStage.Reading) -> Kraken.GameSave
  {
    typealias Stage = Kraken.GameStage

    // What the scene has lying limp or open to walk through may stand solid again by now, which is worth saving too.
    let now = reading.bodies.mapValues { _ in Kraken.GameSave.Body() }.merging(bodies) { $1 }
    var save = Kraken.GameSave(time: time,
                               values: values,
                               bodies: now.filter { $1 != reading.bodies[$0] },
                               shown: Kraken.GameXforms.shared.shown.filter
                               { path, isShown in
                                 isShown == (reading.contents[path] != nil)
                               },
                               poses: rigs?.poses() ?? [:],
                               spawned: spawned)

    var worlds: [String: Stage.Matrix] = [:]
    for (path, placement) in reading.placements where !placement.drawn.isEmpty
    {
      worlds[path] = world(of: path, placement, reading.space)
    }

    let own = Set(spawned.map(\.path))
    for (path, world) in worlds
    {
      guard let placement = reading.placements[path] else { continue }

      let local = Stage.local(world, in: reading.parent(of: placement, in: worlds))
      let authored = Stage.local(placement.world, in: placement.parent)
      if own.contains(path) || Stage.differs(local, from: authored, reading.space)
      {
        save.places[path] = Kraken.GameSave.Place(local: local,
                                                  isLoose: placement.isLoose)
      }
      if let motion = motion(of: path,
                             reading.space),
        motion != placement.motion
      {
        save.motions[path] = motion
      }
    }
    return save
  }

  /// Returns where a prim stands now. One that rides on a joint is wherever it was last drawn.
  private func world(of path: String,
                     _ placement: Kraken.GameStage.Placement,
                     _ space: Kraken.GameStage.Space) -> Kraken.GameStage.Matrix?
  {
    if riders[path] != nil, let world = moverWorlds[path] { return world }

    return Game.Runtime.shared.pose(of: path).map
    {
      Kraken.GameStage.world($0,
                             scale: placement.scale,
                             space)
    }
  }

  private func motion(of path: String,
                      _ space: Kraken.GameStage.Space) -> Kraken.GameSave.Motion?
  {
    guard let motion = Game.Runtime.shared.motion(of: path) else { return nil }

    return Kraken.GameSave.Motion(velocity: SIMD3(space.stage(motion.velocity) / space.metersPerUnit),
                                  turning: SIMD3(space.stage(motion.turning) * 180 / .pi))
  }

  // MARK: saving

  /// Saves the running game under a name, over the save that has it already. The moment is copied out at once and
  /// written behind the game.
  func save(as name: String)
  {
    guard isRunning, let reading else { return }
    guard let scene = layout?.sceneURL else { return warn("Save the scene to a file first, since saved games go beside it") }

    let slot = Kraken.GameSave.slot(named: name, for: scene)
    let moment = moment(reading)
    let header = reading.header
    saves.removeAll { $0.name == slot.name }
    saves.insert(slot, at: 0)
    Kraken.GameSave.queue.async
    { [weak self] in
      let isSaved = moment.save(to: slot.file,
                                over: scene,
                                header: header)
      DispatchQueue.main.async { self?.finish(slot, isSaved: isSaved) }
    }
  }

  /// Saves the running game under the next name that is free.
  func saveNew()
  {
    let taken = Set(saves.map(\.name))
    let number = (1...).first { !taken.contains("Save \($0)") } ?? 1
    save(as: "Save \(number)")
  }

  private func finish(_ slot: Kraken.GameSave.Slot,
                      isSaved: Bool)
  {
    guard isSaved
    else
    {
      saves.removeAll { $0.name == slot.name }
      return warn("\(slot.name) couldn't be written to \(slot.file.deletingLastPathComponent().path)")
    }

    if isRunning { status = "Saved as \(slot.name)" }
  }

  /// Lists the games saved in the open scene.
  func findSaves()
  {
    let found = layout?.sceneURL.map(Kraken.GameSave.slots) ?? []
    if found != saves { saves = found }
  }

  /// Plays on from a saved game, in place of the one that runs. That one isn't autosaved as it stops, since it would
  /// replace the autosave that was maybe just picked.
  func goOn(from save: Kraken.GameSave.Slot)
  {
    startPoint = nil
    continued = save
    autosavesHere = false
    stop()
    autosavesHere = nil
    play()
  }

  func warn(_ text: String)
  {
    Kraken.MessageBus.shared.post(.engine,
                                  text,
                                  level: .warning)
  }

  // MARK: autosaves

  private var autosaves: Bool
  {
    autosavesHere ?? Kraken.Preferences.shared.values.autosavesGames
  }

  /// Saves the game in the slot it keeps for itself, for a game that wants that.
  func autosave()
  {
    guard isRunning, autosaves else { return }

    save(as: Kraken.GameSave.Slot.autosave)
  }

  /// Saves the game when the player gets to a place that play can start from.
  func autosaveAtRest()
  {
    guard state == .playing, autosaves else { return }

    let place = startNearby()
    defer { rest = place }
    if place != nil, place != rest { autosave() }
  }

  /// Returns the name of the start place within reach of the player.
  func startNearby() -> String?
  {
    guard let reading,
          !reading.starts.isEmpty,
          let player = reading.player,
          let pose = Game.Runtime.shared.pose(of: player)
    else { return nil }

    let space = reading.space
    return reading.starts.first
    {
      Akari.Math.length(space.game($0.position) * space.metersPerUnit - pose.origin) < Self.restReach
    }?.name
  }

  /// How near a start place counts as being there, in meters.
  private static let restReach = 3.0

  /// Has the app save a game that wants it before it quits, and finish every save it began.
  func saveOnQuit()
  {
    #if os(macOS)
      NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification,
                                             object: nil,
                                             queue: .main)
      { [weak self] _ in
        MainActor.assumeIsolated { self?.autosave() }
        Kraken.GameSave.queue.sync {}
      }
    #endif
  }

  // MARK: keeping

  /// Writes the moment into the scene itself, in the layer being edited and as one undo step, so that it stays once the
  /// game stops.
  func keep()
  {
    guard isRunning, let reading, let layout else { return }

    let moment = moment(reading)
    layout.checkpoint("Keep Game in Scene")
    layout.onStage
    { [weak self] stage in
      let animated = moment.keep(on: stage)
      DispatchQueue.main.async
      {
        layout.primsChanged()
        self?.status = "Kept in the scene"
        if animated > 0 { self?.warn("\(animated) animated objects keep the motion the scene gives them") }
      }
    }
  }

  // MARK: spawning

  /// A model that a script asks for, in the stage's own units and axes.
  struct Order
  {
    var asset: Kraken.LibraryAsset
    var name: String?
    var position: SIMD3<Double>
    /// The rotation in degrees, turned about x, then y, then z.
    var rotation: SIMD3<Double>
  }

  /// Puts models into the running game and returns their paths once it moves them. They all reach the stage as one
  /// change, and they are gone again when the game stops.
  func spawn(_ orders: [Order]) async -> [String]
  {
    guard isRunning, !orders.isEmpty, let layout else { return [] }

    let run = runs
    let movers = (reading?.placements.keys.map(\.self) ?? []).sorted { $0.utf8.count < $1.utf8.count }
    let time = layout.hydra.currentTimeCode
    let (placed, part) = await withCheckedContinuation
    { done in
      layout.onStage
      { stage in
        let placed = Kraken.GameSave(orders, on: stage)
        placed.place(on: stage)
        done.resume(returning: (placed, Kraken.GameStage.read(stage,
                                                              at: time,
                                                              spawned: placed.spawned.map(\.path),
                                                              among: movers)))
      }
    }

    let paths = placed.spawned.map(\.path)
    guard isRunning, runs == run
    else
    {
      layout.onStage { Kraken.GameSave.takeOff(paths, $0) }
      return []
    }

    spawned += placed.spawned
    join(part)
    return paths
  }

  /// Takes what was read of new prims into the running game.
  private func join(_ part: Kraken.GameStage.Reading)
  {
    reading?.scene.entities += part.scene.entities
    reading?.placements.merge(part.placements) { $1 }
    reading?.contents.merge(part.contents) { $1 }
    reading?.rigs += part.rigs
    reading?.bodies.merge(part.bodies) { $1 }
    bodies.merge(part.bodies) { $1 }
    Kraken.GameXforms.shared.adopt(contents: part.contents)
    rigs?.add(part.rigs)
    Game.Runtime.shared.add(part.scene.entities)
    settle(part.bodies)
  }

  /// Takes a model the game put in out of it, and returns false for anything else.
  func despawn(_ path: String) -> Bool
  {
    guard spawned.contains(where: { $0.path == path }) else { return false }

    func isInside(_ other: String) -> Bool
    {
      other == path || Kraken.GameStage.isAncestor(path, of: other)
    }

    let entities = reading?.scene.entities.map(\.id).filter(isInside) ?? []
    let drawn = entities.flatMap { reading?.placements[$0]?.drawn.map(\.path) ?? [] }
    Game.Runtime.shared.remove(entities)
    rigs?.remove(in: path)
    Kraken.GameXforms.shared.release(drawn)
    for entity in entities
    {
      reading?.placements[entity] = nil
      forget(entity)
    }
    reading?.scene.entities.removeAll { isInside($0.id) }
    reading?.rigs.removeAll { isInside($0.skeleton) }
    spawned.removeAll { $0.path == path }
    layout?.onStage { Kraken.GameSave.takeOff([path], $0) }
    return true
  }

  /// Takes every model the game put in off the stage, once the game is over.
  func takeOffSpawned()
  {
    let paths = spawned.map(\.path)
    spawned = []
    guard !paths.isEmpty else { return }

    layout?.onStage { Kraken.GameSave.takeOff(paths, $0) }
  }
}

// MARK: on the stage

extension Kraken.GameSave
{
  /// Finds a free path and a place for each model a script asked for, under the scene's root where dropped models go.
  init(_ orders: [Kraken.GameSession.Order],
       on stage: UsdStage)
  {
    typealias Stage = Kraken.GameStage

    let home = stage.GetDefaultPrim()
    let isNested = home.isValid
      && home.isA(.xformable)
      && !home.isInstance
    let parent: Sdf.Path = isNested ? home.path : .absoluteRootPath()
    var cache = Pixar.UsdGeomXformCache(Pixar.UsdTimeCode.Default())
    let world = isNested ? cache.GetLocalToWorldTransform(home).simd : Stage.identity
    let space = Stage.space(of: stage)
    var taken: Set<String> = []
    var known: [Kraken.LibraryAsset: (fit: Stage.Matrix?, isBody: Bool)] = [:]

    for order in orders
    {
      let model = known[order.asset] ?? (Spawn.fit(order.asset, in: space), Spawn.isBody(order.asset))
      known[order.asset] = model
      let path = Self.free(order.name ?? order.asset.primName,
                           in: parent,
                           of: stage,
                           besides: &taken)
      let axes = Stage.axes(degrees: order.rotation)
      let place = Stage.matrix(x: axes.x,
                               y: axes.y,
                               z: axes.z,
                               origin: order.position)

      // A body falls and turns by itself, so what makes it fit goes into its own transform. Anything else is held by the
      // prim the game moves, which keeps that one's axes straight.
      let fit = model.isBody ? model.fit : nil
      spawned.append(Spawn(path: path,
                           file: order.asset.file,
                           prim: order.asset.prim,
                           fit: model.isBody ? nil : model.fit))
      places[path] = Place(local: Stage.local(fit.map { Stage.multiply($0, place) } ?? place, in: world))
    }
  }

  /// Returns a path for a new prim that neither the stage nor another new one has.
  private static func free(_ name: String,
                           in parent: Sdf.Path,
                           of stage: UsdStage,
                           besides taken: inout Set<String>) -> String
  {
    let base = Kraken.Posing.identifier(name)
    var path = Kraken.SceneEdit.uniqueChild(stage, parent, base).string
    var number = 1
    while !taken.insert(path).inserted
    {
      path = Kraken.SceneEdit.uniqueChild(stage, parent, base + "_\(number)").string
      number += 1
    }
    return path
  }

  /// Writes the moment into the layer being edited, and returns how many animated prims it left alone.
  func keep(on stage: UsdStage) -> Int
  {
    var kept = self
    kept.places = places.filter
    { path, _ in
      let prim = stage.GetPrimAtPath(Sdf.Path(path))
      return !Pixar.UsdGeomXformable(prim).TransformMightBeTimeVarying()
    }

    let department = Kraken.Authoring.department(stage)
    let folder = department.pointee.IsAnonymous()
      ? nil
      : URL(fileURLWithPath: Kraken.Authoring.identifier(department)).deletingLastPathComponent()
    Kraken.Authoring.inDepartment(stage)
    {
      kept.write(to: stage,
                 inside: folder)
    }
    return places.count - kept.places.count
  }
}
