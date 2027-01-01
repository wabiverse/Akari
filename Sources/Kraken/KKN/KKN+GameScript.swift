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
import Foundation

extension Kraken.GameSession
{
  /// One entity the way a script sees it, in the stage's own units and axes.
  struct Report
  {
    /// The world position.
    var position: SIMD3<Double>
    /// The world rotation in degrees, turned about x, then y, then z, like xformOp:rotateXYZ.
    var rotation: SIMD3<Double>
    /// The velocity in stage units per second.
    var velocity: SIMD3<Double>
    /// The paths of the prims the entity touches.
    var touching: [String]
    /// The clip the entity's rig plays and where in it, or nil when it carries no rig.
    var animation: Kraken.GameRigs.State?
  }

  /// What a script asks the game to do to one of its prims, in the stage's own units and axes.
  enum Command
  {
    /// Puts the prim at a world position, a rotation in degrees, or both.
    case place(String,
               position: SIMD3<Double>?,
               rotation: SIMD3<Double>?)
    /// moves the prim on from where it stands
    case move(String,
              by: SIMD3<Double>)
    /// turns the prim on from how it stands, by degrees around the axes of the world
    case turn(String,
              by: SIMD3<Double>)
    /// Sets how fast a dynamic body or a character moves.
    case velocity(String,
                  SIMD3<Double>)
    /// Kicks a dynamic body through its center, or gives a player a change of speed.
    case push(String,
              impulse: SIMD3<Double>)
    /// Keeps the target prim in view of a follow camera, at a height and with some more room behind the player, both in
    /// stage units. Nil hands the camera back to the mouse.
    case lock(String,
              on: String?,
              height: Double,
              room: Double)
    /// Swings a follow camera round behind its target, or cuts there.
    case recenter(String, atOnce: Bool)
    /// Films a cutscene from a spot looking at a mark, eased there over some number of seconds. Nil for both makes the
    /// camera follow the player again.
    case film(String,
              from: SIMD3<Double>?,
              at: SIMD3<Double>?,
              over: Double)
    /// Lets a player walk and turn at a share of its speed and turn rate.
    case steer(String,
               walk: Double,
               turn: Double,
               accel: Double?,
               facesWalk: Bool?)
    /// Walks a player along a course in place of the keys, facing another prim. Nil gives each one back. Without a speed
    /// in stage units per second it walks at its own.
    case drive(String,
               course: SIMD3<Double>?,
               focus: String?,
               speed: Double?)
    /// Starts a skel animation on the rig the prim carries, faded in over some seconds from the pose it holds.
    case play(String,
              clip: String,
              fade: Double,
              speed: Double,
              loops: Bool)
    /// Changes how fast the rig's clip plays.
    case clipSpeed(String,
                   Double)
    /// Mixes looping clips by weight on one shared stride, so that a blended walk and run keep their feet in step.
    case blend(String,
               clips: [String: Double],
               cycles: Double,
               fade: Double)
    /// Plays a clip on one joint of the rig and everything under it. Nil lets go of them.
    case layer(String,
               clip: String?,
               over: String,
               fade: Double,
               loops: Bool)
    /// Holds a joint of the rig at another joint, like a sword on a back. Nil gives it back to its parent.
    case mount(String,
               joint: String,
               at: String?,
               fade: Double)
    /// Keeps the prim at a joint of another prim's rig, or lets it go.
    case ride(String,
              on: String?,
              socket: String)
    /// Lets physics carry every bone of the prim's rig, for someone who is dead, or takes them back.
    case limp(String,
              Bool,
              push: SIMD3<Double>)
    /// Sets whether others are stopped by the prim.
    case solid(String,
               Bool)
    /// Hides the prim and everything under it from drawing and lighting, or shows it again.
    case visible(String,
                 Bool)
    /// Takes a model that the game put in out of it again.
    case despawn(String)
    /// Saves the game under a name.
    case save(String)
    /// Sets whether this game saves itself at the places play can start from and as it ends.
    case autosave(Bool)
    /// Writes the moment into the scene itself.
    case keep
    /// Slows the whole game to a scale of its speed for some seconds of real time, then eases it back over some more.
    case hitStop(seconds: Double,
                 scale: Double,
                 ease: Double)
    /// Shakes the follow camera, from a tap at 0.1 to a quake at 1.
    case shake(Double)
    /// Jumps the follow camera in, from a nudge at 0.1 to a lunge at 1.
    case punch(Double)
    /// Plays a sound where it happens, in stage units, or the same everywhere.
    case sound(Kraken.GameSound.Clip)
    /// Fades to a stretch of music, or to silence over some seconds.
    case music(Kraken.GameSound.Music?,
               fade: Double)
    /// Lets lightning strike, at an azimuth in degrees or anywhere in the storm.
    case strike(Double?)
    /// Sets how hard the wind blows on every cloth, where 1 is its own breeze and 0 is still air.
    case wind(Double)
    /// Reads the sky, the fog and the rest from another render settings prim, blended some way into a second one. Nil
    /// goes back to the stage's own.
    case settings(String?,
                  toward: String?,
                  share: Double)
  }

  /// What a script shows over the running game.
  struct HUD: Hashable
  {
    /// A bar the script fills from 0 to 1.
    struct Meter: Hashable
    {
      var label: String
      var value: Double
      var color: SIMD3<Double>
      /// How full the bar was a moment ago, drawn pale behind it.
      var trail = 0.0
      /// How long the bar is compared with the others.
      var length = 1.0
      /// A few words at the bar's far end.
      var note = ""
    }

    /// A small bar that hangs over a point on the stage.
    struct Bar: Hashable
    {
      var at: SIMD3<Double>
      var value: Double
      var trail: Double
    }

    /// A framed slot in the bottom left, showing what a hand holds or the item at hand.
    struct Slot: Hashable
    {
      enum Place: String
      {
        case up
        case left
        case right
        case down
      }

      enum Icon: String
      {
        case none
        case sword
        case shield
        case fist
        case flask
        case rune
        case torch
      }

      var place: Place
      var icon: Icon
      var count: Int?
      var isLit = true
    }

    /// Big text across the middle, with a smaller line under it.
    struct Banner: Hashable
    {
      var text: String
      var color: SIMD3<Double>
      var subtitle = ""
      var shown = 1.0
    }

    /// Something the player can do or was just given, shown as a key or an icon beside a few words.
    struct Notice: Hashable
    {
      var text: String
      var key = ""
      var icon = Slot.Icon.none
      var shown = 1.0
    }

    /// A list to choose from down the left, with one row picked.
    struct Menu: Hashable
    {
      struct Row: Hashable
      {
        var text: String
        var value = ""
        var next = ""
        var isOpen = true
      }

      var title: String
      var subtitle = ""
      var rows: [Row]
      var picked = 0
      var note = ""
      var shown = 1.0
    }

    var menu: Menu?

    /// What the player could do here, with the item they were just given shown over it.
    var prompt: Notice?
    var item: Notice?

    /// The player's bars in the top left corner.
    var meters: [Meter] = []
    /// What the player holds and carries.
    var slots: [Slot] = []
    /// The point on the stage that the lock-on dot sits over.
    var mark: SIMD3<Double>?
    /// The health of the nearby enemies, each shown over its head.
    var bars: [Bar] = []
    /// The wide bar along the bottom, showing a boss and its name.
    var boss: Meter?
    /// The thin bar under the boss's bar, filling from its middle out.
    var posture: Meter?
    /// A tint over the whole view: its color, and how strong it is from 0 to 1.
    var flash: SIMD4<Double>?
    var banner: Banner?
    /// A line under the player's bars.
    var caption = ""
    /// The runes banked so far and what was just won. Nil hides the count.
    var runes: Int?
    var gained = 0
    /// How far the bars of a cutscene have closed in and how dark the view has gone, each from 0 to 1.
    var curtain = 0.0
    var dark = 0.0

    /// One of the game's controls: the keys that do it, and what it does.
    struct Control: Hashable
    {
      var keys: [String]
      var action: String
    }

    /// The game's controls, shown in the status bar in place of the editor's while the game plays in a window.
    var controls: [Control] = []
  }

  /// The behavior each prim names, keyed by prim path, for the scripts that run them.
  var behaviors: [String: String]
  {
    guard let reading else { return [:] }

    var named: [String: String] = [:]
    for entity in reading.scene.entities
    {
      if let behavior = entity.behavior { named[entity.id] = behavior }
    }

    return named
  }

  /// Returns where a prim stands and how it moves in the game now, or nil when the game does not move it. When a script
  /// frame asks, it also takes the clip events the prim's rig passed through.
  func report(_ path: String,
              taking: Bool = false) -> Report?
  {
    guard let reading, let sample = Game.Runtime.shared.sample(path) else { return nil }

    let space = reading.space
    let pose = sample.pose
    return Report(position: space.stage(pose.origin) / space.metersPerUnit,
                  rotation: Kraken.GameStage.degrees(x: space.stage(pose.x),
                                                     y: space.stage(pose.y),
                                                     z: space.stage(pose.z)),
                  velocity: space.stage(sample.velocity) / space.metersPerUnit,
                  touching: sample.touching,
                  animation: rigs?.state(path,
                                         taking: taking))
  }

  /// Returns where the scene has a prim, whatever has moved it since.
  func home(of path: String) -> (position: SIMD3<Double>, rotation: SIMD3<Double>)?
  {
    guard let world = reading?.placements[path]?.world else { return nil }

    return (Kraken.GameStage.row(world, 3),
            Kraken.GameStage.degrees(x: Kraken.GameStage.row(world, 0),
                                     y: Kraken.GameStage.row(world, 1),
                                     z: Kraken.GameStage.row(world, 2)))
  }

  /// says why something a graph asks for would do nothing, which is nil when it works
  private func obstacle(to command: Command) -> String?
  {
    guard let cast = reading?.cast, !cast.isEmpty else { return mistake(in: command) }

    let runtime = Game.Runtime.shared
    switch command
    {
      case let .velocity(path, _) where cast.contains(path) && !runtime.hasMomentum(path):
        return "Set Velocity needs \(name(path)) to be a rigid body, and Move By works without one"

      case let .push(path, _) where cast.contains(path) && !runtime.hasMomentum(path):
        return "Push needs \(name(path)) to be a rigid body, and Move By works without one"

      case let .play(path,
                     _,
                     _,
                     _,
                     _) where cast.contains(path) && rigs?.state(path, taking: false) == nil:
        return "Play Clip needs \(name(path)) to be a character with clips"

      case let .play(path,
                     clip,
                     _,
                     _,
                     _) where cast.contains(path) && rigs?.has(clip, on: path) == false:
        return "\(name(path)) has no clip named \"\(clip)\" for Play Clip"

      case let .sound(clip) where clip.file.isEmpty:
        return "Play Sound has no file to play"

      case let .music(music?, _) where music.file.isEmpty:
        return "Play Music has no file to play"

      case .shake where !runtime.hasCamera:
        return "Shake Camera needs a camera that follows the player"

      default:
        return nil
    }
  }

  /// says why something a script asks for would do nothing, which is nil when it works
  private func mistake(in command: Command) -> String?
  {
    let runtime = Game.Runtime.shared

    func missing(_ clips: some Sequence<String>,
                 on path: String) -> String?
    {
      guard let clip = clips.first(where: { rigs?.has($0, on: path) != true }) else { return nil }

      return "\(name(path)) has no clip named \"\(clip)\" to play"
    }

    switch command
    {
      case let .velocity(path, _) where !runtime.hasMomentum(path):
        return "\(name(path)) can't be sent off at a speed, since physics doesn't carry it"

      case let .push(path, _) where !runtime.hasMomentum(path):
        return "\(name(path)) can't be pushed, since physics doesn't carry it"

      case let .play(path,
                     clip,
                     _,
                     _,
                     _):
        return missing([clip], on: path)

      case let .layer(path,
                      clip?,
                      _,
                      _,
                      _):
        return missing([clip], on: path)

      case let .blend(path,
                      clips,
                      _,
                      _):
        return missing(clips.keys, on: path)

      default:
        return nil
    }
  }

  private func name(_ path: String) -> String
  {
    path.split(separator: "/").last.map(String.init) ?? path
  }

  /// tells the user something once while the game runs
  func tell(_ text: String)
  {
    guard told.insert(text).inserted else { return }

    warning = text
    DispatchQueue.main.asyncAfter(deadline: .now() + 8)
    { [weak self] in
      if self?.warning == text { self?.warning = nil }
    }
    Kraken.MessageBus.shared.post(.engine,
                                  text,
                                  level: .warning)
  }

  /// where a prim that is about to be moved stands now, or nil when the game doesn't move it, which the user is told
  private func pose(_ path: String) -> Game.Pose?
  {
    let pose = Game.Runtime.shared.pose(of: path)
    if pose == nil { tell("\(name(path)) can't be moved, since the game doesn't move it") }
    return pose
  }

  /// Carries out what a script asked for, in the order it asked.
  func apply(_ commands: [Command])
  {
    guard let reading, isRunning else { return }

    let runtime = Game.Runtime.shared
    let space = reading.space

    for command in commands
    {
      if let why = obstacle(to: command) { tell(why) }

      switch command
      {
        case let .place(path, position, rotation):
          // the part that isn't given comes from where it really stands, since the eased pose would hold a walker back
          guard var pose = pose(path) else { continue }

          if let position { pose.origin = space.game(position) * space.metersPerUnit }
          // A new rotation keeps the scale the prim had along each of its axes, so that a stretched spark stays
          // stretched.
          if let rotation
          {
            let axes = Kraken.GameStage.axes(degrees: rotation)
            let scale = SIMD3((pose.x * pose.x).sum(), (pose.y * pose.y).sum(), (pose.z * pose.z).sum()).squareRoot()
            pose.x = space.game(axes.x) * scale.x
            pose.y = space.game(axes.y) * scale.y
            pose.z = space.game(axes.z) * scale.z
          }

          runtime.place(path,
                        at: pose)

        case let .move(path, offset):
          guard var pose = pose(path) else { continue }

          pose.origin += space.game(offset) * space.metersPerUnit
          runtime.place(path,
                        at: pose)

        case let .turn(path, degrees):
          guard var pose = pose(path) else { continue }

          // the axes themselves are turned, since angles read back from a prim can't tell past 90 degrees from before it
          let turn = Kraken.GameStage.axes(degrees: degrees)
          func turned(_ axis: SIMD3<Double>) -> SIMD3<Double>
          {
            let v = space.stage(axis)
            return space.game(turn.x * v.x + turn.y * v.y + turn.z * v.z)
          }

          pose.x = turned(pose.x)
          pose.y = turned(pose.y)
          pose.z = turned(pose.z)
          runtime.place(path,
                        at: pose)

        case let .velocity(path, velocity):
          runtime.setVelocity(space.game(velocity) * space.metersPerUnit,
                              of: path)

        case let .push(path, impulse):
          runtime.push(path,
                       impulse: space.game(impulse) * space.metersPerUnit)

        case let .lock(path,
                       target,
                       height,
                       room):
          runtime.lock(path,
                       on: target,
                       height: height * space.metersPerUnit,
                       room: room * space.metersPerUnit)

        case let .recenter(path, atOnce):
          runtime.recenter(path, atOnce: atOnce)

        case let .film(path,
                       spot,
                       mark,
                       seconds):
          runtime.film(path,
                       from: spot.map { space.game($0) * space.metersPerUnit },
                       at: mark.map { space.game($0) * space.metersPerUnit },
                       over: seconds)

        case let .steer(path,
                        walk,
                        turn,
                        accel,
                        facesWalk):
          runtime.steer(path,
                        walk: walk,
                        turn: turn,
                        accel: accel,
                        facesWalk: facesWalk)

        case let .drive(path,
                        course,
                        focus,
                        speed):
          runtime.drive(path,
                        course: course.map { space.game($0) },
                        focus: focus,
                        speed: speed.map { $0 * space.metersPerUnit })

        case let .play(path,
                       clip,
                       fade,
                       speed,
                       loops):
          rigs?.play(path,
                     clip: clip,
                     fade: fade,
                     speed: speed,
                     loops: loops)

        case let .clipSpeed(path, speed):
          rigs?.setSpeed(path,
                         speed)

        case let .blend(path,
                        clips,
                        cycles,
                        fade):
          rigs?.blend(path,
                      clips: clips,
                      cycles: cycles,
                      fade: fade)

        case let .layer(path,
                        clip,
                        joint,
                        fade,
                        loops):
          rigs?.layer(path,
                      clip: clip,
                      over: joint,
                      fade: fade,
                      loops: loops)

        case let .mount(path,
                        joint,
                        place,
                        fade):
          rigs?.mount(path,
                      joint: joint,
                      at: place,
                      fade: fade)

        case let .ride(path, carrier, socket):
          riders[path] = carrier.map { ($0, socket) }

        case let .limp(path, isLimp, push):
          rigs?.goLimp(path,
                       isLimp,
                       push: push)
          bodies[path] = isLimp ? Kraken.GameSave.Body(isSolid: false, isLimp: true) : nil

        case let .solid(path, isSolid):
          runtime.setSolid(path, isSolid)
          let isLimp = bodies[path]?.isLimp ?? false
          bodies[path] = isSolid && !isLimp ? nil : Kraken.GameSave.Body(isSolid: isSolid, isLimp: isLimp)

        case let .visible(path, visible):
          Kraken.GameXforms.shared.hide(path,
                                        !visible)

        case let .despawn(path):
          if !despawn(path) { tell("\(name(path)) can't be taken out, since the game didn't put it in") }

        case let .save(name):
          save(as: name)

        case let .autosave(saves):
          autosavesHere = saves

        case .keep:
          keep()

        case let .hitStop(seconds, scale, ease):
          hitStop(seconds,
                  scale: scale,
                  ease: ease)

        case let .shake(amount):
          runtime.shake(amount)

        case let .punch(amount):
          runtime.punch(amount)

        case let .strike(azimuth):
          layout?.engine.labfx.strike(at: azimuth.map { Float($0 * .pi / 180) })
          thunder(after: 0.5)

        case let .sound(clip) where clip.file.isEmpty:
          continue

        case let .music(music?, _) where music.file.isEmpty:
          continue

        case var .sound(clip):
          clip.place = clip.place.map { space.game($0) * space.metersPerUnit }
          sound.play(clip)

        case let .music(music, fade):
          sound.play(music,
                     fade: fade)

        case let .wind(strength):
          rigs?.setWind(strength)

        case let .settings(path, next, share):
          layout?.engine.labfx.place = path.map
          {
            Akari.LabFXEngine.Place(settings: $0,
                                    next: next,
                                    share: Float(share))
          }
      }
    }
  }
}

extension Kraken.GameStage
{
  /// Returns the axes of a rotation in degrees, turned about x, then y, then z, like xformOp:rotateXYZ.
  nonisolated static func axes(degrees: SIMD3<Double>) -> (x: SIMD3<Double>, y: SIMD3<Double>, z: SIMD3<Double>)
  {
    let r = degrees * .pi / 180
    let c = SIMD3(cos(r.x), cos(r.y), cos(r.z))
    let s = SIMD3(sin(r.x), sin(r.y), sin(r.z))

    let x = SIMD3(c.z * c.y,
                  s.z * c.y,
                  -s.y)
    let y = SIMD3(c.z * s.y * s.x - s.z * c.x,
                  s.z * s.y * s.x + c.z * c.x,
                  c.y * s.x)
    let z = SIMD3(c.z * s.y * c.x + s.z * s.x,
                  s.z * s.y * c.x - c.z * s.x,
                  c.y * c.x)
    return (x, y, z)
  }

  /// Returns the rotation in degrees that turns the world axes onto these ones, the way the inspector shows it.
  nonisolated static func degrees(x: SIMD3<Double>,
                                  y: SIMD3<Double>,
                                  z: SIMD3<Double>) -> SIMD3<Double>
  {
    let turn = SIMD3(atan2(y.z, z.z),
                     asin(Akari.Math.clamp(-x.z, -1, 1)),
                     atan2(x.y, x.x))
    return turn * 180 / .pi
  }
}
