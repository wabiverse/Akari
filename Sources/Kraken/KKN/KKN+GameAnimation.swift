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
import CxxStdlib
import Foundation
import HdAkari
import HydraKit
import LabAvatar

extension Kraken
{
  /// Poses the usd skel rigs of a running game. It plays and blends their clips, swings their cloth, and hands each
  /// skinned mesh its joints, so that a rig animates without anything being written to the stage.
  @MainActor
  final class GameRigs
  {
    typealias Matrix = GameStage.Matrix
    typealias Joint = GameStage.Joint

    /// A clip playing on a rig.
    struct Track
    {
      var clip: String
      var time = 0.0
      var speed = 1.0
      var loops = true
    }

    /// What a script reads about a rig each frame.
    struct State
    {
      var clip: String?
      var time: Double
      var length: Double
      /// The clip's events that hold at its current time.
      var events: [String]
      /// Where each socket joint is in the world, in stage units.
      var sockets: [String: SIMD3<Double>]
    }

    private var players: [Player] = []
    /// Each player, keyed by its skeleton's path and by the path of the entity that carries it.
    private var byPath: [String: Player] = [:]
    private let space: GameStage.Space

    init(_ rigs: [GameStage.Rig],
         space: GameStage.Space)
    {
      self.space = space
      for rig in rigs
      {
        let player = Player(rig,
                            space: space)
        players.append(player)
        byPath[rig.skeleton] = player
        if let mover = rig.mover { byPath[mover] = player }
      }
    }

    /// Starts `clip` on the rig of `path`, fading over `fade` seconds from the pose it holds now.
    func play(_ path: String,
              clip: String,
              fade: Double,
              speed: Double,
              loops: Bool)
    {
      byPath[path]?.play(clip,
                         fade: fade,
                         speed: speed,
                         loops: loops)
    }

    /// Plays a clip on one joint of a rig and everything under it, or lets go of them when the clip is nil.
    func layer(_ path: String,
               clip: String?,
               over joint: String,
               fade: Double,
               loops: Bool)
    {
      byPath[path]?.layer(clip,
                          over: joint,
                          fade: fade,
                          loops: loops)
    }

    /// Holds one joint of the rig of `path` at another joint, or gives it back to its parent when that is nil.
    func mount(_ path: String,
               joint: String,
               at place: String?,
               fade: Double)
    {
      byPath[path]?.mount(joint,
                          at: place,
                          fade: fade)
    }

    /// Mixes looping clips by weight on the rig of `path`, with every clip at the same share of its stride.
    func blend(_ path: String,
               clips: [String: Double],
               cycles: Double,
               fade: Double)
    {
      byPath[path]?.blend(clips,
                          cycles: cycles,
                          fade: fade)
    }

    /// Lets physics carry the bones of the rig of `path`, for someone who is dead or something that breaks, or takes
    /// them back. They set off with `push` in stage units per second.
    func goLimp(_ path: String,
                _ isLimp: Bool,
                push: SIMD3<Double>)
    {
      byPath[path]?.goLimp(isLimp,
                           push: push)
    }

    /// Changes how fast the clip on the rig of `path` plays, without starting it again.
    func setSpeed(_ path: String,
                  _ speed: Double)
    {
      byPath[path]?.setSpeed(speed)
    }

    /// Sets how hard the wind blows on every cloth, where 1 is its own breeze and 0 is still air. The cloth eases
    /// toward the new strength.
    func setWind(_ strength: Double)
    {
      for player in players
      {
        player.setWind(strength)
      }
    }

    /// Returns what the rig of `path` is playing, or nil when the path carries no rig. It includes the events the rig
    /// passed through since they were last taken. A script frame takes them once, and a lone question leaves them for
    /// the next frame.
    func state(_ path: String,
               taking: Bool) -> State?
    {
      byPath[path]?.state(taking: taking)
    }

    /// whether the rig a prim carries knows a clip by that name
    func has(_ clip: String,
             on path: String) -> Bool
    {
      byPath[path]?.rig.clips[clip] != nil
    }

    /// Returns where a socket of the rig of `path` is on the stage, as it was posed last.
    func socket(_ name: String,
                of path: String) -> SIMD3<Double>?
    {
      byPath[path]?.socket(name)
    }

    /// Moves every rig on by `delta` game seconds, carried by the world matrices its movers have now, and returns how
    /// fast the clips carry each mover, in meters per second in the game's space. A rig that `camera` could not see
    /// keeps its clip running but is not posed, and `isDrawn` tells whether a frame was drawn since the last step.
    func step(_ delta: Double,
              movers: [String: Matrix],
              camera: Matrix?,
              isDrawn: Bool) -> [String: SIMD3<Double>]
    {
      guard delta > 0 else { return [:] }

      var carried: [String: SIMD3<Double>] = [:]
      for player in players
      {
        let carrier = player.rig.mover.flatMap { movers[$0] }
        player.step(delta,
                    mover: carrier,
                    camera: camera,
                    isDrawn: isDrawn)
        if let mover = player.rig.mover { carried[mover] = player.carry(delta) }
      }
      return carried
    }

    /// Lets every mesh the game posed go back to the joints the stage gives it.
    func release()
    {
      Pixar.HdAkariClearLiveSkins()
      players = []
      byPath = [:]
    }

    // MARK: player

    /// One rig, the clip it plays, and the cloth it swings.
    @MainActor
    final class Player
    {
      let rig: GameStage.Rig
      private let space: GameStage.Space

      var track: Track?
      /// Looping clips mixed by weight in place of the track, all at one phase of their stride from 0 to 1.
      private var weights: [String: Double] = [:]
      /// The weights the mix is on its way to, and how many seconds it takes to go from one clip over to another.
      private var wanted: [String: Double] = [:]
      private var crossing = 0.0
      private var phase = 0.0
      private var cycles = 0.0
      /// The events the clip passed through since a script last read them, so that a short one like a landing is never
      /// stepped over between two of its frames.
      private var passed: Set<String> = []
      /// What is left of the last clip, dying away under the new one.
      private var inertia: Inertia?
      /// How long the clip that just started takes to come in, or nil once its first pose has been taken.
      private var fade: Double?
      /// How far the clip carried the rig in this step, in the skeleton's space.
      private var travel = SIMD3<Double>.zero

      /// A clip that moves one part of the body while the rest keeps its own motion.
      private struct Layer
      {
        var track: Track
        /// Whether each joint of the rig follows the clip.
        var mask: [Bool]
        var fade: Double
        var age = 0.0
        /// How long the layer has been letting go, or nil while it holds.
        var leaving: Double?
        /// The pose that the layer before it left behind.
        var from: [Joint]?
      }

      /// The layers, keyed by the joint each one starts at, so that one arm can move on its own while the other does
      /// too.
      private var layers: [String: Layer] = [:]

      /// A joint held at another joint in place of its parent, like a sword on her back.
      private struct Mount
      {
        var from: Int?
        var to: Int?
        var fade: Double
        var age = 0.0
      }

      private var mounts: [Int: Mount] = [:]
      /// The events the layers passed through since a script last read them.
      private var layersPassed: Set<String> = []
      /// The pose under the layers, and the pose one step before it, which the next clip carries on from.
      private var under: [Joint]
      private var before: [Joint]
      private var lastStep = 0.0

      /// This tick's joints inside their parents, and in skeleton space.
      private var locals: [Joint]
      private var skel: [Matrix]
      /// The skeleton's current world matrix.
      private var world: Matrix
      private var cloth: ClothSim?
      private var chains: ChainSim?
      /// What keeps the feet of someone who walks on two legs where they stand.
      private var footing: Footing?
      /// The bones that physics carries once the character has gone limp.
      private var limp: Limp?
      /// The joints in skeleton space one step before, which tell how fast a body was falling as it goes limp.
      private var was: [Matrix] = []
      private var skinning: [Float]

      /// Whether the rig has been posed at all, and whether its last pose is the one it will hold until something plays
      /// on it.
      private var isPosed = false
      private var isSettled = false
      /// The time that went by since the rig was last posed.
      private var unposed = 0.0

      /// The distance in meters from the camera past which nothing is posed, and how far behind the camera.
      private static let sight = 45.0
      /// The same distance for a rig with no cloth, like the husks and flames of a cave, which bend out of sight
      /// sooner.
      private static let nearSight = 28.0
      private static let behind = 8.0

      init(_ rig: GameStage.Rig,
           space: GameStage.Space)
      {
        self.rig = rig
        self.space = space
        locals = rig.rest
        under = rig.rest
        before = rig.rest
        skel = [Matrix](repeating: GameStage.identity,
                        count: rig.rest.count)
        world = rig.world
        skinning = [Float](repeating: 0,
                           count: rig.rest.count * 16)
        if let sheet = rig.cloth
        {
          cloth = ClothSim(sheet,
                           rig: rig,
                           space: space)
        }
        if let swinging = rig.chains
        {
          chains = ChainSim(swinging,
                            rig: rig,
                            space: space)
        }

        if rig.plantsFeet, rig.mover != nil { footing = Footing(rig) }
        if let bound = rig.bound, rig.clips[bound] != nil
        {
          track = Track(clip: bound)
        }
      }

      func play(_ clip: String,
                fade: Double,
                speed: Double,
                loops: Bool)
      {
        guard rig.clips[clip] != nil else { return }

        // A new clip poses the rig once even out of sight, so it never comes into view in a pose it has left.
        isPosed = false
        isSettled = false
        self.fade = fade
        passed = []
        weights = [:]
        track = Track(clip: clip,
                      time: 0,
                      speed: speed,
                      loops: loops)
      }

      /// Hands the body over to physics from the pose it holds, moving the way it moved, or takes it back.
      func goLimp(_ isLimp: Bool,
                  push: SIMD3<Double>)
      {
        guard let path = rig.mover, isLimp != (limp != nil) else { return }

        isSettled = false
        let shove = space.game(push) * space.metersPerUnit
        guard isLimp,
              isPosed,
              let begun = rig.pieces.isEmpty
              ? Limp.start(rig,
                           skel: skel,
                           was: was.count == skel.count ? was : skel,
                           push: shove,
                           step: lastStep,
                           world: world,
                           space: space)
              : Limp.shatter(rig,
                             skel: skel,
                             push: shove,
                             world: world,
                             space: space)
        else
        {
          limp = nil
          Game.Runtime.shared.goLimp(path, [])
          return
        }

        limp = begun.limp
        layers = [:]
        weights = [:]
        inertia = nil
        fade = nil
        Game.Runtime.shared.goLimp(path, begun.bones)
      }

      func setSpeed(_ speed: Double)
      {
        isSettled = false
        track?.speed = speed
      }

      /// Sets how hard the wind blows on the rig's cloth.
      func setWind(_ strength: Double)
      {
        cloth?.strength = max(strength, 0)
      }

      /// Mixes `clips` by weight from now on, fading in from the pose held when the blend starts. While a blend already
      /// runs, only the weights and the stride rate change, so that locomotion moves between speeds without a seam.
      func blend(_ clips: [String: Double],
                 cycles: Double,
                 fade: Double)
      {
        let known = clips.filter { rig.clips[$0.key] != nil && $0.value > 0 }
        guard !known.isEmpty else { return }

        isSettled = false
        if weights.isEmpty
        {
          self.fade = fade
          passed = []
          track = nil

          // A blend taken up again picks up the stride where the feet are most likely to be, with the left foot
          // planted.
          phase = 0
          weights = known
        }

        wanted = known
        crossing = fade
        self.cycles = cycles
      }

      /// Moves the mix toward the weights that were asked for. A small change, like a walk that speeds up, arrives at
      /// once, and a whole new set of clips, like a crouch, crosses over while every clip stays in step.
      private func cross(_ delta: Double)
      {
        guard weights != wanted else { return }

        let most = crossing > 0 ? delta / crossing : 1
        var next: [String: Double] = [:]
        for name in Set(weights.keys).union(wanted.keys)
        {
          let now = weights[name] ?? 0
          let weight = now + min(max((wanted[name] ?? 0) - now, -most), most)
          if weight > 1e-4 { next[name] = weight }
        }
        weights = next.isEmpty ? wanted : next
      }

      /// Plays a clip on a joint and everything under it, or lets go of them when the clip is nil.
      func layer(_ clip: String?,
                 over joint: String,
                 fade: Double,
                 loops: Bool)
      {
        guard let clip
        else
        {
          guard var last = layers[joint], last.leaving == nil else { return }

          last.leaving = 0
          last.fade = fade
          layers[joint] = last
          return
        }

        guard rig.clips[clip] != nil, let root = index(joint) else { return }

        isSettled = false

        // A joint always comes after its parent.
        var mask = [Bool](repeating: false, count: rig.parents.count)
        for (j, parent) in rig.parents.enumerated()
        {
          mask[j] = j == root || (parent >= 0 && mask[parent])
        }
        layers[joint] = Layer(track: Track(clip: clip,
                                           loops: loops),
                              mask: mask,
                              fade: fade,
                              from: layers[joint] == nil ? nil : locals)
      }

      /// Holds a joint and everything under it at another joint, or gives it back to its parent when that is nil.
      func mount(_ joint: String,
                 at place: String?,
                 fade: Double)
      {
        guard let j = index(joint) else { return }

        let to = place == Self.away ? Self.nowhere : place.flatMap { index($0) }
        guard mounts[j]?.to != to else { return }

        isSettled = false
        mounts[j] = Mount(from: mounts[j]?.to,
                          to: to,
                          fade: fade)
      }

      private func index(_ joint: String) -> Int?
      {
        rig.names.firstIndex { $0 == joint || $0.hasSuffix("/" + joint) }
      }

      /// The place a script names to put something out of sight, and the joint number it goes by.
      private static let away = "Away"
      private static let nowhere = -1

      /// Returns where a mounted joint is held. When it is put away, it is shrunk to nothing where it stands.
      private func held(at place: Int?,
                        _ own: Matrix) -> Matrix
      {
        guard let place else { return own }
        guard place == Self.nowhere else { return skel[place] }

        var gone = GameStage.joint(own)
        gone.scale *= 1e-4
        return GameStage.matrix(gone)
      }

      /// Moves the mounted joints to where they are held, along with everything under them.
      private func carryMounts(_ delta: Double)
      {
        guard !mounts.isEmpty else { return }

        var moved = [Bool](repeating: false, count: skel.count)
        for j in skel.indices
        {
          let parent = rig.parents[j]
          let own = parent < 0 ? skel[j] : GameStage.multiply(GameStage.matrix(locals[j]), skel[parent])
          guard var mount = mounts[j]
          else
          {
            if parent >= 0, moved[parent]
            {
              skel[j] = own
              moved[j] = true
            }
            continue
          }

          mount.age += delta
          let to = held(at: mount.to, own)
          if mount.age < mount.fade
          {
            let from = held(at: mount.from, own)
            let t = mount.age / mount.fade
            skel[j] = GameStage.matrix(GameStage.mix(GameStage.joint(from),
                                                     GameStage.joint(to),
                                                     t * t * (3 - 2 * t)))
          }
          else
          {
            skel[j] = to
          }
          moved[j] = true

          // A mount that is back with its parent needs no more holding.
          mounts[j] = mount.to == nil && mount.age >= mount.fade ? nil : mount
        }
      }

      /// Moves the clips of the layers on, and drops each one once it has let go.
      private func advanceLayers(_ delta: Double)
      {
        for (joint, layer) in layers
        {
          guard let clip = rig.clips[layer.track.clip] else { continue }

          var next = layer
          let start = next.track.time
          next.age += delta
          next.track.time += delta
          for (name, span) in clip.events where span.upperBound >= start && span.lowerBound <= next.track.time
          {
            layersPassed.insert(name)
          }

          if next.track.loops
          {
            if clip.length > 0 { next.track.time = next.track.time.truncatingRemainder(dividingBy: clip.length) }
          }
          else if next.track.time >= clip.length - next.fade, next.leaving == nil
          {
            // A clip that plays once lets go over its last moments.
            next.leaving = 0
          }
          if let leaving = next.leaving { next.leaving = leaving + delta }
          let isGone = next.leaving.map { $0 >= next.fade } ?? false
          layers[joint] = isGone ? nil : next
        }
      }

      /// Lays the pose of a layer over the joints it moves.
      private func lay(_ layer: Layer,
                       over pose: inout [Joint])
      {
        guard let clip = rig.clips[layer.track.clip] else { return }

        var held = rig.rest
        Self.sample(clip,
                    at: min(layer.track.time, clip.length),
                    smooth: footing != nil,
                    into: &held)
        let fade = max(layer.fade, 1e-6)
        let arrived = min(layer.age / fade, 1)
        let left = min((layer.leaving ?? 0) / fade, 1)
        let grip = arrived * arrived * (3 - 2 * arrived)
        let hold = 1 - left * left * (3 - 2 * left)
        for j in pose.indices where layer.mask[j]
        {
          let start = layer.from?[j] ?? pose[j]
          let over = GameStage.mix(start,
                                   held[j],
                                   grip)
          pose[j] = GameStage.mix(pose[j],
                                  over,
                                  hold)
        }
      }

      func socket(_ name: String) -> SIMD3<Double>?
      {
        rig.sockets[name].map { GameStage.row(GameStage.multiply(skel[$0], world), 3) }
      }

      /// Returns what the rig plays now, with every event it passed through since they were last taken.
      func state(taking: Bool) -> State
      {
        let clip = track.flatMap { rig.clips[$0.clip] }
        let time = track?.time ?? 0
        var sockets: [String: SIMD3<Double>] = [:]
        for (name, joint) in rig.sockets
        {
          sockets[name] = GameStage.row(GameStage.multiply(skel[joint], world), 3)
        }

        var events = passed.union(layersPassed)
        for (name, span) in clip?.events ?? [:] where span.contains(time)
        {
          events.insert(name)
        }
        if taking
        {
          passed = []
          layersPassed = []
        }

        return State(clip: track?.clip,
                     time: time,
                     length: clip?.length ?? 0,
                     events: events.sorted(),
                     sockets: sockets)
      }

      func step(_ delta: Double,
                mover: Matrix?,
                camera: Matrix?,
                isDrawn: Bool)
      {
        if let mover { world = GameStage.multiply(rig.offset, mover) }

        travel = .zero
        advance(delta)
        advanceLayers(delta)
        if var held = limp
        {
          // A body that lies still is not posed again until something shoves it.
          travel = .zero
          let isMoving = rig.mover.flatMap { Game.Runtime.shared.limpBones($0) }?.isMoving == true
          held.rested = isMoving ? 0 : held.rested + delta
          limp = held
          if isMoving { isSettled = false }
        }

        unposed += delta
        guard !isSettled else { return }

        if isPosed
        {
          guard isSeen(from: camera) else { return }

          // A rig whose joints no script reads, like a flame, only moves for the frames that are drawn.
          guard isDrawn || !rig.sockets.isEmpty else { return }
        }

        // The time the rig went unseen is not a step to ease or swing over.
        let step = min(unposed, max(delta, 0.05))
        if unposed > step { footing?.reset() }
        unposed = 0
        pose(step)
        carryMounts(step)
        cloth?.step(step,
                    skel: &skel,
                    world: world)
        send()
        isPosed = true
        isSettled = canSettle
      }

      /// Returns whether the rig stands near enough and not too far behind the camera, so that it or its shadow could
      /// be in the picture. Cloth keeps swinging behind the camera, since it would be seen catching up.
      private func isSeen(from camera: Matrix?) -> Bool
      {
        guard let camera, rig.mover != nil else { return true }

        let meter = 1 / max(space.metersPerUnit, 1e-9)
        let away = GameStage.row(world, 3) - GameStage.row(camera, 3)
        let swings = cloth != nil || chains != nil
        let sight = (swings ? Self.sight : Self.nearSight) * meter
        guard (away * away).sum() < sight * sight else { return false }
        guard !swings else { return true }

        // A camera looks down its own minus z axis.
        let back = GameStage.row(camera, 2)
        return (away * back).sum() < Self.behind * meter * (back * back).sum().squareRoot()
      }

      /// Whether nothing is left that would move the pose from here on.
      private var canSettle: Bool
      {
        // Its rags get a moment to come to rest too.
        if let limp { return limp.rested > 1.5 }

        guard cloth == nil,
              chains == nil,
              weights.isEmpty,
              layers.isEmpty,
              fade == nil,
              inertia == nil,
              mounts.values.allSatisfy({ $0.age >= $0.fade })
        else { return false }

        // Something without a clip, like a barrel, only ever stands there.
        guard let track else { return rig.clips.isEmpty }
        guard let clip = rig.clips[track.clip] else { return false }

        return clip.length <= 0 || (!track.loops
          && track.speed > 0
          && track.time >= clip.length)
      }

      /// Moves the clip's time on, wrapping a looping clip and holding a finished one on its last key.
      private func advance(_ delta: Double)
      {
        if !weights.isEmpty
        {
          cross(delta)
          phase = (phase + cycles * delta).truncatingRemainder(dividingBy: 1)
          if phase < 0 { phase += 1 }
          return
        }

        guard var track, let clip = rig.clips[track.clip] else { return }

        let start = track.time
        track.time += delta * track.speed
        var wrapped = false
        if clip.length <= 0
        {
          track.time = 0
        }
        else if track.loops
        {
          wrapped = track.time >= clip.length || track.time < 0
          track.time = track.time.truncatingRemainder(dividingBy: clip.length)
          if track.time < 0 { track.time += clip.length }
        }
        else
        {
          track.time = min(max(track.time, 0), clip.length)
        }

        // Every event this step swept through counts, from where it started to where it ended, including around the end
        // of a loop.
        let low = min(start, track.time)
        let high = max(start, track.time)
        for (name, span) in clip.events
        {
          let swept = wrapped
            ? span.upperBound >= high || span.lowerBound <= low
            : span.upperBound >= low && span.lowerBound <= high
          if swept { passed.insert(name) }
        }

        self.track = track
        if clip.travels, !wrapped { travel = root(of: clip, at: track.time) - root(of: clip, at: start) }
      }

      /// Returns where a clip places its root joint at a given time.
      private func root(of clip: GameStage.Clip,
                        at time: Double) -> SIMD3<Double>
      {
        guard let joint = rig.parents.firstIndex(where: { $0 < 0 }) else { return .zero }

        var pose = rig.rest
        Self.sample(clip,
                    at: time,
                    smooth: footing != nil,
                    into: &pose)
        return pose[joint].translation
      }

      /// Returns how fast the clip carries the rig over this step, in meters per second in the game's space.
      func carry(_ delta: Double) -> SIMD3<Double>
      {
        let along = GameStage.row(world, 0) * travel.x
          + GameStage.row(world, 1) * travel.y
          + GameStage.row(world, 2) * travel.z
        return space.game(along) * space.metersPerUnit / delta
      }

      /// Returns the pose the clips alone give, the given number of seconds before where they are now.
      private func sampled(_ ago: Double) -> [Joint]
      {
        var next = rig.rest
        if !weights.isEmpty
        {
          // Sample each clip at the same share of its stride, folded in by its weight against the weight mixed so far.
          var share = (phase - cycles * ago).truncatingRemainder(dividingBy: 1)
          if share < 0 { share += 1 }
          let stride = share
          var total = 0.0
          for (name, weight) in weights.sorted(by: { $0.key < $1.key })
          {
            guard let clip = rig.clips[name] else { continue }

            var pose = rig.rest
            Self.sample(clip,
                        at: stride * clip.length,
                        smooth: footing != nil,
                        into: &pose)
            total += weight
            let share = weight / total
            for j in next.indices
            {
              next[j] = total == weight ? pose[j] : GameStage.mix(next[j],
                                                                  pose[j],
                                                                  share)
            }
          }
        }
        else if let track, let clip = rig.clips[track.clip]
        {
          Self.sample(clip,
                      at: max(track.time - ago * track.speed, 0),
                      smooth: footing != nil,
                      into: &next)

          // The entity is carried by what the clip travels, so the rig stays over it.
          if clip.travels, let joint = rig.parents.firstIndex(where: { $0 < 0 })
          {
            next[joint].translation = rig.rest[joint].translation
          }
        }
        return next
      }

      /// Builds the clip's pose with what is left of the last clip over it and the layers on top, then puts every joint
      /// in skeleton space.
      private func pose(_ delta: Double)
      {
        var next = sampled(0)
        if let fade
        {
          self.fade = nil
          inertia = fade > 0 && lastStep > 0
            ? Inertia(from: under,
                      before: before,
                      to: next,
                      nextBefore: sampled(lastStep),
                      step: lastStep,
                      fade: fade)
            : nil
        }

        inertia?.advance(delta)
        inertia?.apply(to: &next)
        if inertia?.isSpent == true { inertia = nil }

        before = under
        under = next
        lastStep = delta
        for joint in layers.keys.sorted()
        {
          if let layer = layers[joint] { lay(layer, over: &next) }
        }
        if let limp, let path = rig.mover, let lying = Game.Runtime.shared.limpBones(path)
        {
          next = locals
          limp.lay(lying.poses,
                   over: &next,
                   parents: rig.parents,
                   world: world,
                   space: space)
          footing?.reset()
        }
        else
        {
          was = skel
          footing?.step(delta,
                        locals: &next,
                        world: world,
                        unit: space.metersPerUnit)
        }
        locals = next
        chains?.step(delta,
                     locals: &locals,
                     world: world)
        for j in locals.indices
        {
          let local = GameStage.matrix(locals[j])
          let parent = rig.parents[j]
          skel[j] = parent < 0 ? local : GameStage.multiply(local, skel[parent])
        }
      }

      /// Returns a clip's joints at `time`, interpolated between the keys around it.
      private static func sample(_ clip: GameStage.Clip,
                                 at time: Double,
                                 smooth: Bool,
                                 into pose: inout [Joint])
      {
        guard !clip.keys.isEmpty else { return }

        for under in clip.under
        {
          sample(under,
                 at: under.length > 0 ? max(time, 0).truncatingRemainder(dividingBy: under.length) : 0,
                 smooth: smooth,
                 into: &pose)
        }

        var upper = clip.times.firstIndex { $0 > time } ?? clip.times.count
        upper = min(max(upper, 1), clip.times.count - 1)
        let lower = max(upper - 1, 0)
        let span = clip.times[upper] - clip.times[lower]
        let t = span > 1e-9 ? min(max((time - clip.times[lower]) / span, 0), 1) : 0

        // A body goes through its keys on a curve, since straight lines between them jerk at every key once the picture
        // runs faster than the clip was made.
        let isCurved = smooth
          && span > 1e-9
          && clip.times.count > 3
        let last = clip.times.count - 1
        let wraps = isCurved
          && !clip.travels
          && clip.meets
        let before = lower > 0 ? lower - 1 : wraps ? last - 1 : lower
        let after = upper < last ? upper + 1 : wraps ? 1 : upper
        for (k, joint) in clip.joints.enumerated() where joint >= 0 && joint < pose.count
        {
          let a = clip.keys[lower][k]
          let b = clip.keys[upper][k]
          pose[joint] = isCurved
            ? GameStage.curve(clip.keys[before][k],
                              a,
                              b,
                              clip.keys[after][k],
                              t)
            : GameStage.mix(a, b, t)
        }
      }

      /// Hands each skinned mesh its joints as usd skel's skinning transforms, which are each bind matrix's inverse
      /// times the joint.
      private func send()
      {
        for j in skel.indices
        {
          let m = GameStage.multiply(rig.inverseBinds[j], skel[j])
          for k in 0 ..< 16
          {
            skinning[j * 16 + k] = Float(m[k])
          }
        }

        skinning.withUnsafeBufferPointer
        { matrices in
          for mesh in rig.meshes
          {
            Pixar.HdAkariSetLiveSkin(std.string(mesh),
                                     matrices.baseAddress,
                                     skel.count)
          }
        }
      }
    }
  }
}

extension Kraken.GameRigs
{
  /// A rig's swinging chains, such as tails, robes and braids. Kawaii physics runs them behind the clip each tick, so
  /// that they trail and settle on their own and slide off the body's capsules.
  final class ChainSim
  {
    typealias Stage = Kraken.GameStage

    private let rig: KawaiiRig
    /// The number of skeleton units in a meter as the rig was placed, which its gravity is measured in.
    private let unit: Double
    private let parents: [Int]
    /// The way up in the world.
    private let up: SIMD3<Double>
    /// The roots of the chains that hang from a leaning body, with how much of the lean each leaves out and how the
    /// joint above it is turned at rest.
    private var hanging: [(joint: Int, share: Double, rest: SIMD4<Double>)] = []
    /// The cloths that hang around limbs, such as a robe around both legs.
    private let wraps: [ClothWrap]
    /// The straps that lie on those cloths, with how far in front of the cloth each is held.
    private let straps: [(joints: [Int], clearance: Double)]

    convenience init(_ chains: Stage.Chains,
                     rig: Stage.Rig,
                     space: Stage.Space)
    {
      self.init(chains,
                names: rig.names,
                parents: rig.parents,
                rest: rig.rest,
                world: rig.world,
                space: space)
    }

    /// Swings the chains of any skeleton, whether a game's rig or a character that the animation tab poses.
    init(_ chains: Stage.Chains,
         names: [String],
         parents: [Int],
         rest: [Stage.Joint],
         world: Stage.Matrix,
         space: Stage.Space)
    {
      let wrapped = chains.roots.indices.map
      {
        ClothWrap(chains,
                  chain: $0,
                  parents: parents,
                  rest: rest)
      }
      wraps = wrapped.compactMap(\.self)
      straps = chains.overlays.filter { chains.roots.indices.contains($0) }.sorted().map
      {
        (ClothWrap.line(from: chains.roots[$0], parents), chains.settings[$0].radius)
      }
      let bones = names.indices.map
      { i in
        KawaiiRig.Bone(name: names[i],
                       parent: parents[i],
                       rest: KawaiiRig.Transform(translation: rest[i].translation,
                                                 rotation: rest[i].rotation))
      }

      // A stage unit is metersPerUnit meters, and the skeleton is drawn scaled again by its own matrix.
      let place = Self.split(world)
      unit = 1 / max(space.metersPerUnit * place.scale, 1e-9)
      self.parents = parents
      up = Akari.Math.normalize(space.stage(SIMD3(0, 1, 0)))

      // The solver takes gravity as the world has it and turns it into the skeleton's space itself.
      rig = KawaiiRig(bones: bones,
                      gravity: space.stage(SIMD3(0, -9.81, 0)) * unit)

      for (k, (root, settings)) in zip(chains.roots, chains.settings).enumerated()
      {
        guard let chain = rig.addChain(root: names[root],
                                       KawaiiRig.Settings(damping: settings.damping,
                                                          stiffness: settings.stiffness,
                                                          radius: settings.radius,
                                                          limitAngle: settings.limitAngle,
                                                          worldDampingLocation: settings.worldDampingLocation,
                                                          worldDampingRotation: settings.worldDampingRotation))
        else { continue }

        for strand in chains.strands where strand.chain == k
        {
          self.rig.addRoot(chain: chain,
                           root: names[strand.joint])
        }
        for link in chains.links where link.chain == k
        {
          self.rig.addConstraint(chain: chain,
                                 names[link.first],
                                 names[link.second])
        }

        if settings.hang > 0
        {
          for joint in [root] + chains.strands.filter({ $0.chain == k }).map(\.joint) where parents[joint] >= 0
          {
            hanging.append((joint,
                            settings.hang,
                            Self.turn(of: parents[joint],
                                      in: rest,
                                      parents)))
          }

          // Cloth that hangs from a crouch reaches the ground, which a sphere this wide under the rig stands in for.
          let far = 50 * unit
          let ground = Stage.turned(up, by: Self.inverse(place.rotation)) * -far
          rig.addSphere(chain: chain,
                        bone: names[0],
                        offset: Stage.turned(ground, by: Self.inverse(rest[0].rotation)),
                        radius: far)
        }

        for shield in chains.guards where shield.chain == k
        {
          self.rig.addSphere(chain: chain,
                             bone: names[shield.joint],
                             offset: shield.offset,
                             radius: shield.radius)
        }

        let inside = wrapped[k]?.inside ?? []
        for collider in chains.colliders where !chains.free.contains(k) && !inside.contains(collider.joint)
        {
          let bone = names[collider.joint]
          guard let end = collider.end
          else
          {
            rig.addSphere(chain: chain,
                          bone: bone,
                          radius: collider.radius)
            continue
          }

          // A capsule lies along the z axis of its offset rotation, centered halfway to the child.
          let along = rest[end].translation
          let length = (along * along).sum().squareRoot()
          guard length > 1e-6 else { continue }

          rig.addCapsule(chain: chain,
                         bone: bone,
                         offset: KawaiiRig.Transform(translation: along * 0.5,
                                                     rotation: Self.aim(SIMD3(0, 0, 1), along / length)),
                         radius: collider.radius,
                         length: length)
        }
      }
      rig.initialize()
    }

    /// Swings the chains behind a pose whose root joints carry the character through the world, as a clip's do before a
    /// game takes its travel out. The first root's travel counts as the character's own, so a run or a lunge pulls on
    /// the chains as much here as it does in a game.
    func step(_ delta: Double,
              traveling locals: inout [Stage.Joint],
              root: Int,
              world: Stage.Matrix)
    {
      let carried = locals[root]
      locals[root] = Stage.Joint(translation: .zero,
                                 rotation: SIMD4(0, 0, 0, 1),
                                 scale: carried.scale)
      var rigid = carried
      rigid.scale = SIMD3(1, 1, 1)
      step(delta,
           locals: &locals,
           world: Stage.multiply(Stage.matrix(rigid), world))
      locals[root] = carried
    }

    /// Swings the chains behind this tick's clip pose, rewriting their joints inside their parents.
    func step(_ delta: Double,
              locals: inout [Stage.Joint],
              world: Stage.Matrix)
    {
      guard delta > 0 else { return }

      let place = Self.split(world)
      var pose = locals.map { KawaiiRig.Transform(translation: $0.translation, rotation: $0.rotation) }
      let above = Stage.turned(up, by: Self.inverse(place.rotation))
      for (joint, share, rest) in hanging
      {
        let parent = Self.turn(of: parents[joint],
                               in: locals,
                               parents)
        let leaned = Stage.turned(Stage.turned(above, by: Self.inverse(rest)), by: parent)
        guard let upright = Self.upright(leaned,
                                         to: above,
                                         share: share)
        else { continue }

        let turned = Stage.product(upright, Stage.product(parent, locals[joint].rotation))
        pose[joint].rotation = Stage.normalized(Stage.product(Self.inverse(parent), turned))
      }
      let swung = rig.step(delta,
                           pose: pose,
                           world: KawaiiRig.Transform(translation: place.translation / place.scale,
                                                      rotation: place.rotation))
      for j in locals.indices
      {
        locals[j].translation = swung[j].translation
        locals[j].rotation = swung[j].rotation
      }
      for wrap in wraps
      {
        wrap.hold(&locals, up: above)
        for strap in straps
        {
          wrap.lay(strap.joints,
                   over: strap.clearance,
                   &locals)
        }
      }
    }

    /// Returns how a joint is turned inside its skeleton.
    private static func turn(of joint: Int,
                             in locals: [Stage.Joint],
                             _ parents: [Int]) -> SIMD4<Double>
    {
      var q = locals[joint].rotation
      var above = parents[joint]
      while above >= 0
      {
        q = Stage.product(locals[above].rotation, q)
        above = parents[above]
      }
      return Stage.normalized(q)
    }

    private static func inverse(_ q: SIMD4<Double>) -> SIMD4<Double>
    {
      SIMD4(-q.x,
            -q.y,
            -q.z,
            q.w)
    }

    /// Returns the rotation that takes `share` of a deep lean back out, or nil for one that a chain should follow. A
    /// body that walks or runs only leans a little, and one that rolls or lies down has no up to hang from.
    private static func upright(_ leaned: SIMD3<Double>,
                                to up: SIMD3<Double>,
                                share: Double) -> SIMD4<Double>?
    {
      func eased(_ x: Double,
                 _ from: Double,
                 _ to: Double) -> Double
      {
        let t = min(max((x - from) / (to - from), 0), 1)
        return t * t * (3 - 2 * t)
      }

      let axis = Akari.Math.cross(leaned, up)
      let sine = Akari.Math.length(axis)
      let lean = atan2(sine, Akari.Math.dot(leaned, up))
      let degrees = lean * 180 / .pi
      let amount = share * eased(degrees, 20, 45) * (1 - eased(degrees, 110, 160))
      guard amount > 0, sine > 1e-6 else { return nil }

      let half = lean * amount / 2
      return SIMD4(axis / sine * sin(half), cos(half))
    }

    /// Forgets how the chains were moving, for a rig placed somewhere new.
    func reset()
    {
      rig.reset()
    }

    /// Splits a row-major matrix into its translation, its rotation and the uniform scale of its axes.
    private static func split(_ m: Stage.Matrix) -> (translation: SIMD3<Double>, rotation: SIMD4<Double>, scale: Double)
    {
      let x = Stage.row(m, 0)
      let y = Stage.row(m, 1)
      let z = Stage.row(m, 2)
      let scale = max((x * x).sum().squareRoot(), 1e-9)
      return (Stage.row(m, 3), quaternion(x / scale, y / scale, z / scale), scale)
    }

    /// Returns the unit quaternion whose matrix has these rows, which are the axes it turns x, y and z onto.
    private static func quaternion(_ x: SIMD3<Double>,
                                   _ y: SIMD3<Double>,
                                   _ z: SIMD3<Double>) -> SIMD4<Double>
    {
      // The column-major entries are the rows read across.
      let (m00, m01, m02) = (x.x, y.x, z.x)
      let (m10, m11, m12) = (x.y, y.y, z.y)
      let (m20, m21, m22) = (x.z, y.z, z.z)
      let trace = m00 + m11 + m22
      var q: SIMD4<Double>
      if trace > 0
      {
        let s = (trace + 1).squareRoot() * 2
        q = SIMD4((m21 - m12) / s,
                  (m02 - m20) / s,
                  (m10 - m01) / s,
                  s / 4)
      }
      else if m00 > m11, m00 > m22
      {
        let s = (1 + m00 - m11 - m22).squareRoot() * 2
        q = SIMD4(s / 4,
                  (m01 + m10) / s,
                  (m02 + m20) / s,
                  (m21 - m12) / s)
      }
      else if m11 > m22
      {
        let s = (1 + m11 - m00 - m22).squareRoot() * 2
        q = SIMD4((m01 + m10) / s,
                  s / 4,
                  (m12 + m21) / s,
                  (m02 - m20) / s)
      }
      else
      {
        let s = (1 + m22 - m00 - m11).squareRoot() * 2
        q = SIMD4((m02 + m20) / s,
                  (m12 + m21) / s,
                  s / 4,
                  (m10 - m01) / s)
      }
      return q / max((q * q).sum().squareRoot(), 1e-12)
    }

    /// Returns the shortest rotation taking one unit direction onto another.
    private static func aim(_ from: SIMD3<Double>,
                            _ to: SIMD3<Double>) -> SIMD4<Double>
    {
      let d = (from * to).sum()
      if d < -0.999999 { return SIMD4(1, 0, 0, 0) }

      let c = SIMD3(from.y * to.z - from.z * to.y,
                    from.z * to.x - from.x * to.z,
                    from.x * to.y - from.y * to.x)
      let q = SIMD4(c.x,
                    c.y,
                    c.z,
                    1 + d)
      return q / (q * q).sum().squareRoot()
    }
  }

  /// A sheet of joints swung as cloth, like a cape. Its verlet points are kept at their rest distances apart, with the
  /// top row riding the joints it hangs from and the rest sliding off the body's capsules, so that it trails on a run
  /// and whips on a roll.
  ///
  /// A cloth joint is bound at its rest point, and the sim gives it the rotation of the sheet around it, so that the
  /// cloth's thickness and shading turn with it.
  final class ClothSim
  {
    typealias Matrix = Kraken.GameStage.Matrix
    typealias Stage = Kraken.GameStage

    private let sheet: Stage.Cloth
    /// Each joint's bind matrix with its position left out, which is the rotation the joint was bound with.
    private let bindTurns: [Matrix]
    /// Where each point rests in skeleton space, and the sheet's rotation there.
    private let rest: [SIMD3<Double>]
    private var restFrames: [(x: SIMD3<Double>, y: SIMD3<Double>, z: SIMD3<Double>)] = []

    /// Every point in the world, now and one step ago, in stage units.
    private var points: [SIMD3<Double>] = []
    private var previous: [SIMD3<Double>] = []
    private var pins: [SIMD3<Double>] = []
    /// The pairs of points the sheet keeps at their rest distance.
    private var links: [(a: Int, b: Int, length: Double)] = []
    /// The pairs across a square, which only stop it from shearing out longer.
    private var shears: [(a: Int, b: Int, length: Double)] = []
    /// The pairs two apart, which gently push back when the sheet folds between them.
    private var bends: [(a: Int, b: Int, length: Double)] = []
    /// Where the body's capsules were at the end of the last step.
    private var bodies: [Capsule] = []
    /// The length of the last short step, since a point's speed is read from how far it moved in that step.
    private var lastStep = 0.0
    /// How far each point may hang from the top of its column, so that a fast turn can't stretch the sheet out of
    /// shape.
    private var reach: [Double] = []
    /// Where the clip alone would hang each point at the end of the last step.
    private var hangs: [SIMD3<Double>] = []
    /// How far a point may swing from where the clip hangs it, as a share of its reach.
    private static let swing = 1.0

    private typealias Capsule = (a: SIMD3<Double>, b: SIMD3<Double>, radius: Double)

    /// How hard moving air pushes on the sheet's face, per meter. It is lower for a heavier cloth.
    private static let pressure = 0.75
    /// How fast air sliding along the sheet drags it along, per second.
    private static let friction = 0.5
    /// How hard a fold pushes back, per second squared.
    private static let stiffness = 70.0
    /// How fast the wind blows in meters per second, before its gusts.
    private let breeze: Double
    /// How much of the breeze a script lets blow where the cloth is now, and how much of it the cloth feels so far as
    /// it eases there.
    var strength = 1.0
    private var felt = 1.0
    /// The number of seconds the felt wind takes to come most of the way to a new strength.
    private static let turning = 1.5

    private let gravity: SIMD3<Double>
    private let up: SIMD3<Double>
    /// The direction the wind blows, and the direction across it.
    private let wind: SIMD3<Double>
    private let crosswind: SIMD3<Double>
    /// The number of stage units in a meter.
    private let meter: Double
    private var time = 0.0

    init(_ sheet: Stage.Cloth,
         rig: Stage.Rig,
         space: Stage.Space)
    {
      self.sheet = sheet
      meter = 1 / max(space.metersPerUnit, 1e-9)

      let binds = rig.inverseBinds.map { Stage.gf($0).GetInverse().simd }
      rest = sheet.joints.map { Stage.row(binds[$0], 3) }
      bindTurns = sheet.joints.map
      { joint in
        let m = Stage.rigid(binds[joint])
        return Stage.matrix(x: Stage.row(m, 0),
                            y: Stage.row(m, 1),
                            z: Stage.row(m, 2),
                            origin: .zero)
      }

      // The game runs y up in meters, while the stage uses its own axes and units.
      gravity = space.stage(SIMD3(0, -9.81, 0)) * meter
      up = Akari.Math.normalize(space.stage(SIMD3(0, 1, 0)))
      wind = Akari.Math.normalize(sheet.wind ?? space.stage(SIMD3(0.8, 0, -0.6)))
      breeze = sheet.wind.map(Akari.Math.length) ?? 2.3
      crosswind = Akari.Math.cross(up, wind)

      for r in 0 ..< sheet.rows
      {
        for c in 0 ..< sheet.columns
        {
          let p = r * sheet.columns + c
          if c + 1 < sheet.columns { links.append(pair(p, p + 1)) }
          if r + 1 < sheet.rows { links.append(pair(p, p + sheet.columns)) }

          if c + 1 < sheet.columns, r + 1 < sheet.rows
          {
            shears.append(pair(p, p + sheet.columns + 1))
            shears.append(pair(p + 1, p + sheet.columns))
          }
          if c + 2 < sheet.columns { bends.append(pair(p, p + 2)) }
          if r + 2 < sheet.rows { bends.append(pair(p, p + 2 * sheet.columns)) }
        }
      }

      reach = rest.indices.map
      { p in
        let c = p % sheet.columns
        var length = 0.0
        var r = p / sheet.columns
        while r > 0
        {
          length += Akari.Math.length(rest[r * sheet.columns + c] - rest[(r - 1) * sheet.columns + c])
          r -= 1
        }
        return length
      }

      restFrames = rest.indices.map { frame(rest, $0) }
    }

    /// Returns two points and how far apart they rest.
    private func pair(_ a: Int,
                      _ b: Int) -> (a: Int, b: Int, length: Double)
    {
      (a, b, Akari.Math.length(rest[a] - rest[b]))
    }

    /// Swings the sheet on by `delta` seconds and writes its joints into `skel`, the rig's skeleton space matrices.
    func step(_ delta: Double,
              skel: inout [Matrix],
              world: Matrix)
    {
      let columns = sheet.columns

      // The top row hangs where the clip puts its joints.
      let hung = sheet.joints.map { Stage.row(Stage.multiply(skel[$0], world), 3) }
      let top = Array(hung.prefix(columns))
      if points.isEmpty
      {
        points = hung
        previous = hung
        hangs = hung
        pins = top
      }

      // A rig placed somewhere new takes its cloth along, rather than dragging it across the arena.
      var jump = SIMD3<Double>.zero
      for c in 0 ..< columns
      {
        jump += top[c] - pins[c]
      }
      jump /= Double(columns)
      if Akari.Math.length(jump) > meter
      {
        for p in points.indices
        {
          points[p] += jump
          previous[p] += jump
        }
        pins = pins.map { $0 + jump }
        hangs = hangs.map { $0 + jump }
        bodies = bodies.map { ($0.a + jump, $0.b + jump, $0.radius) }
      }

      let colliders = sheet.colliders.map
      { collider -> Capsule in
        let a = Stage.row(Stage.multiply(skel[collider.joint], world), 3)
        let b = collider.end.map { Stage.row(Stage.multiply(skel[$0], world), 3) } ?? a
        return (a, b, collider.radius)
      }
      if bodies.isEmpty { bodies = colliders }

      // A paused game leaves the sheet where it hangs.
      if delta > 0
      {
        // Short steps keep a fast roll from throwing the sheet through the body.
        let steps = max(1, Int((delta * 240).rounded(.up)))
        let dt = delta / Double(steps)
        let floor = Akari.Math.dot(Stage.row(world, 3), up)
        for s in 1 ... steps
        {
          time += dt
          felt += (strength - felt) * min(dt / Self.turning, 1)
          let along = Double(s) / Double(steps)
          let moved = zip(bodies, colliders).map
          { was, now -> Capsule in
            (was.a + (now.a - was.a) * along, was.b + (now.b - was.b) * along, now.radius)
          }
          integrate(dt,
                    top: top,
                    along: along)
          let leash = zip(hangs, hung).map { $0 + ($1 - $0) * along }
          for _ in 0 ..< 6
          {
            relax()
            tether(to: leash)
            collide(moved)
          }
          hold()
          land(on: floor)
        }
      }
      pins = top
      hangs = hung
      bodies = colliders

      write(&skel,
            world: world)
    }

    /// Returns how fast the air moves at a point, in meters per second. It is a breeze that swells and drops away, with
    /// eddies that drift along on it and ripple the sheet as they pass.
    private func air(_ point: SIMD3<Double>) -> SIMD3<Double>
    {
      let at = point / meter
      let along = Akari.Math.dot(at, wind) - time * breeze
      let across = Akari.Math.dot(at, crosswind)
      let high = Akari.Math.dot(at, up)

      let swell = 1 + 0.4 * sin(time * 0.61) + 0.25 * sin(time * 1.37 + 1.1)
      let gust = 0.45 * sin(along * 2.1 + across * 0.8) + 0.25 * sin(along * 5.3 + high * 2.6)
      let side = 0.5 * sin(along * 1.7 + high * 1.9 + 0.7) + 0.3 * sin(along * 4.4 - across * 3.1)
      let lift = 0.25 * sin(along * 2.9 + across * 2.3 + 2.1)
      return (wind * (swell + gust) + crosswind * side + up * lift) * breeze * felt
    }

    /// Moves every free point on by its own speed, then by gravity, the air it moves through, and the folds around it.
    private func integrate(_ dt: Double,
                           top: [SIMD3<Double>],
                           along: Double)
    {
      let columns = sheet.columns
      let was = lastStep > 0 ? lastStep : dt
      lastStep = dt

      // The air pushes on the sheet's face by how fast the two meet, so the sheet fills, spills and streams out behind
      // her.
      var push = points.indices.map
      { p -> SIMD3<Double> in
        guard p >= columns else { return .zero }

        let out = frame(points, p).z
        let met = air(points[p]) - (points[p] - previous[p]) / (was * meter)
        let facing = Akari.Math.dot(met, out)
        let rate = Self.pressure * abs(facing)
        let blown = out * (facing * rate / (1 + rate * dt))
        return gravity + (blown + (met - out * facing) * Self.friction) * meter
      }
      for bend in bends
      {
        let d = points[bend.b] - points[bend.a]
        let length = Akari.Math.length(d)
        guard length > 1e-9, length < bend.length else { continue }

        let apart = d * ((bend.length - length) / length * Self.stiffness)
        push[bend.a] -= apart
        push[bend.b] += apart
      }

      for p in points.indices
      {
        if p < columns
        {
          previous[p] = points[p]
          points[p] = pins[p] + (top[p] - pins[p]) * along
          continue
        }

        let speed = (points[p] - previous[p]) * (dt / was)
        previous[p] = points[p]
        points[p] += speed + push[p] * dt * dt
      }
    }

    /// Pulls every linked pair back toward its rest distance.
    private func relax()
    {
      for link in links
      {
        relax(link, by: 1)
      }
      for shear in shears where Akari.Math.length(points[shear.b] - points[shear.a]) > shear.length
      {
        relax(shear, by: 0.3)
      }
    }

    /// Pulls a pair part of the way back to its rest distance. A pinned point never moves.
    private func relax(_ link: (a: Int, b: Int, length: Double),
                       by part: Double)
    {
      let wa: Double = link.a < sheet.columns ? 0 : 1
      let wb: Double = link.b < sheet.columns ? 0 : 1
      let total = wa + wb
      guard total > 0 else { return }

      let d = points[link.b] - points[link.a]
      let length = Akari.Math.length(d)
      guard length > 1e-9 else { return }

      let fix = d * ((length - link.length) / (length * total) * part)
      points[link.a] += fix * wa
      points[link.b] -= fix * wb
    }

    /// Pulls in every point that swung too far from where the clip hangs it, so that the sheet streams out behind her
    /// but never flips over her head.
    private func tether(to leash: [SIMD3<Double>])
    {
      for p in sheet.columns ..< points.count
      {
        let d = points[p] - leash[p]
        let length = Akari.Math.length(d)
        let most = reach[p] * Self.swing
        guard length > most else { continue }

        points[p] = leash[p] + d * (most / length)
      }
    }

    /// Keeps the sheet on top of the ground she stands on, where it drags.
    private func land(on floor: Double)
    {
      let lowest = floor + 0.02 * meter
      for p in sheet.columns ..< points.count
      {
        let under = lowest - Akari.Math.dot(points[p], up)
        guard under > 0 else { continue }

        points[p] += up * under
        previous[p] += (points[p] - previous[p]) * 0.2
      }
    }

    /// Slides every free point out of the body's capsules, with a little room for the cloth's own thickness.
    private func collide(_ colliders: [Capsule])
    {
      let thickness = 0.025 * meter
      for p in sheet.columns ..< points.count
      {
        for (a, b, radius) in colliders
        {
          let ab = b - a
          let span = Akari.Math.dot(ab, ab)
          let t = span > 1e-12 ? min(max(Akari.Math.dot(points[p] - a, ab) / span, 0), 1) : 0
          let closest = a + ab * t
          let away = points[p] - closest
          let distance = Akari.Math.length(away)
          let room = radius + thickness
          guard distance < room else { continue }

          // A point dead on the bone goes out the way it came in.
          let out = distance > 1e-9 ? away / distance : Akari.Math.normalize(previous[p] - closest)
          points[p] = closest + out * room
        }
      }
    }

    /// Keeps each point within reach of the top of its column.
    private func hold()
    {
      let columns = sheet.columns
      for p in columns ..< points.count
      {
        let anchor = points[p % columns]
        let d = points[p] - anchor
        let length = Akari.Math.length(d)
        let most = reach[p] * 1.06
        if length > most { points[p] = anchor + d * (most / length) }
      }
    }

    /// Puts each cloth joint at its point, turned the way the sheet turned around it since its rest pose.
    private func write(_ skel: inout [Matrix],
                       world: Matrix)
    {
      let inverse = Stage.gf(world).GetInverse().simd
      let local = points.map { Self.transform($0, inverse) }
      for p in local.indices
      {
        let now = frame(local, p)
        let was = restFrames[p]

        // The rotation that takes the rest frame onto this one, built a row at a time for usd's row vectors.
        let turn = Stage.matrix(x: now.x * was.x.x + now.y * was.y.x + now.z * was.z.x,
                                y: now.x * was.x.y + now.y * was.y.y + now.z * was.z.y,
                                z: now.x * was.x.z + now.y * was.y.z + now.z * was.z.z,
                                origin: .zero)
        var m = Stage.multiply(bindTurns[p], turn)
        m[12] = local[p].x
        m[13] = local[p].y
        m[14] = local[p].z
        skel[sheet.joints[p]] = m
      }
    }

    /// Returns the sheet's axes at a point: across its row, down its column, and out of its face.
    private func frame(_ at: [SIMD3<Double>],
                       _ p: Int) -> (x: SIMD3<Double>, y: SIMD3<Double>, z: SIMD3<Double>)
    {
      let columns = sheet.columns
      let c = p % columns
      let r = p / columns
      let left = r * columns + max(c - 1, 0)
      let right = r * columns + min(c + 1, columns - 1)
      let upper = max(r - 1, 0) * columns + c
      let lower = min(r + 1, sheet.rows - 1) * columns + c

      let across = at[right] - at[left]
      let down = Akari.Math.normalize(at[lower] - at[upper])
      let out = Akari.Math.normalize(Akari.Math.cross(across, down))
      return (Akari.Math.cross(down, out), down, out)
    }

    /// Returns a point carried by a row-major matrix.
    private static func transform(_ p: SIMD3<Double>,
                                  _ m: Matrix) -> SIMD3<Double>
    {
      SIMD3(p.x * m[0] + p.y * m[4] + p.z * m[8] + m[12],
            p.x * m[1] + p.y * m[5] + p.z * m[9] + m[13],
            p.x * m[2] + p.y * m[6] + p.z * m[10] + m[14])
    }
  }
}
