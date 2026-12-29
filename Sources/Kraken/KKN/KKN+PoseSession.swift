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
import CxxStdlib
import Foundation
import HdAkari
import HydraKit
import ImageFormats
import protocol SwiftCrossUI.ObservableObject
import class SwiftCrossUI.Published

extension Kraken
{
  /// The character that the animation tab is posing, its picked bone, that bone's avars at the playhead, and what the
  /// viewport draws over it: ghosts of the surrounding frames and the path the bone travels.
  @MainActor
  final class PoseSession: ObservableObject
  {
    typealias Matrix = Posing.Matrix

    /// A ghost of the skeleton at a frame near the playhead, `offset` frames away.
    struct Ghost
    {
      var offset: Int
      var jointToWorld: [SIMD3<Double>]
    }

    /// A point on the picked bone's path, lit where one of its avars holds a key.
    struct PathPoint
    {
      var time: Double
      var world: SIMD3<Double>
      var keyed: Bool
    }

    weak var layout: Layout?
    /// The frame range that the motion path spans and that a bake covers.
    weak var job: RenderJob?

    @Published private(set) var rig: Posing.Rig?
    {
      didSet
      {
        guard rig != oldValue else { return }

        leads = rig.map(Posing.leads) ?? []
        body = rig.flatMap { FullBody($0) }
        // Another character has bones of its own, so nothing pinned on the last one carries over.
        if rig?.root != oldValue?.root { hold.pins = [] }
      }
    }

    /// The posed character's whole body, or nil when its skeleton isn't a body's.
    private(set) var body: FullBody?
    /// Building the character: binding its meshes, changing its bones and painting its weights.
    let rigging = RigSession()

    /// Whether dragging a bone pulls the whole body along. Otherwise a drag turns just that bone.
    @Published var wholeBody = true
    /// What the body holds on to while it is pulled.
    @Published var hold = FullBody.Hold()
    {
      didSet { if hold != oldValue { version += 1 } }
    }

    /// The child that each joint's solid bone runs to. The joint's other children are drawn as thin lines.
    private(set) var leads: [Int] = []
    @Published private(set) var character: Animation.Character?
    /// The bone that the properties and the spline editor show, which is the last one picked.
    @Published var bone: Int?
    {
      didSet
      {
        if let bone, !picked.contains(bone) { picked = [bone] }
        if bone == nil, !picked.isEmpty { picked = [] }
        if bone != oldValue
        {
          refresh()
          rigging.picked()
        }
      }
    }

    /// Every bone that a drag poses, in the order they were picked.
    @Published private(set) var picked: [Int] = []

    /// The bone under the pointer, lit to show what a press would take.
    var hover: Int?
    {
      didSet { if hover != oldValue { version += 1 } }
    }

    /// The box that a drag over empty space draws to pick the bones inside it.
    var box: CGRect?
    {
      didSet { if box != oldValue { version += 1 } }
    }

    /// The picked bone's avars at the playhead, which of them hold a key there, and which are animated at all. These
    /// aren't published, because the animation tab's sliders and key marks are native views that read them about thirty
    /// times a second, the way keyframed properties do elsewhere, so a changing pose redraws no panel.
    private(set) var values: [String: Double] = [:]
    private(set) var keyed: Set<String> = []
    private(set) var animated: Set<String> = []
    private(set) var hasIK = false
    /// Whether the picked bone's limb is on ik, which shows its blend and pole. It is published because it changes what
    /// the panel holds.
    @Published private(set) var ikOn = false
    @Published private(set) var poses: [String] = []
    /// The library pose opened for editing, which Update Pose saves back over.
    @Published private(set) var editingPose: String?
    /// The library tile that a click lit, which x deletes while the pointer is over the library.
    @Published var selectedPose: String?
    var libraryHovered = false

    @Published var onion = false
    {
      didSet { refresh() }
    }

    @Published var onionSpan = PoseSession.defaultOnionSpan
    {
      didSet { refresh() }
    }

    @Published var onionStep = PoseSession.defaultOnionStep
    {
      didSet { refresh() }
    }

    @Published var showsPath = true
    {
      didSet { refresh() }
    }

    @Published var blend = 1.0

    /// How the bones draw over the character, so they can recede and let the character read clearly. The viewport's
    /// overlays toggle hides them entirely.
    @Published var boneOpacity = 1.0
    {
      didSet { if boneOpacity != oldValue { version += 1 } }
    }

    /// How thick the bones draw, relative to how long they appear on screen.
    @Published var boneWidth = 1.0
    {
      didSet { if boneWidth != oldValue { version += 1 } }
    }

    @Published var boneColor = PoseSession.defaultBoneColor
    {
      didSet { if boneColor != oldValue { version += 1 } }
    }

    @Published var pickedColor = PoseSession.defaultPickedColor
    {
      didSet { if pickedColor != oldValue { version += 1 } }
    }

    @Published var hoverColor = PoseSession.defaultHoverColor
    {
      didSet { if hoverColor != oldValue { version += 1 } }
    }

    nonisolated static let defaultOnionSpan = 3.0
    nonisolated static let defaultOnionStep = 2.0
    nonisolated static let defaultBoneColor = SIMD3<Float>(0.78, 0.8, 0.86)
    nonisolated static let defaultPickedColor = SIMD3<Float>(0.98, 0.55, 0.2)
    nonisolated static let defaultHoverColor = SIMD3<Float>(0.95, 0.96, 1)

    /// The chain settings that a slider drag is trying, by chain. They swing live while posing and are written to the
    /// scene once the slider is released.
    private(set) var chainTrials: [Int: [Double]] = [:]

    /// Swings a chain with new settings immediately. Nothing is written or read again until the slider is released.
    func tryChain(_ index: Int,
                  settings: [Double])
    {
      chainTrials[index] = settings
      let trials = chainTrials
      let swing = swing
      layout?.onStage { _ in swing.trying(trials) }
      if isActive { refresh() }
    }

    /// Drops a chain's trial once the scene holds the settings it tried, so the swing reads the chain from the scene
    /// again.
    func endTrial(_ index: Int)
    {
      guard chainTrials[index] != nil else { return }

      chainTrials[index] = nil
      let trials = chainTrials
      let swing = swing
      layout?.onStage { _ in swing.trying(trials) }
      if isActive { refresh() }
    }

    /// Whether the physics list's + button is waiting for a click on the mesh to swing, the way the focus eyedropper
    /// waits.
    @Published var pickingChain = false
    /// The chain that the physics list has highlighted, which is the only one whose settings show.
    @Published var chainSelected = 0

    /// Swings the chains from the scene again once one is added or removed. The rig is read again so the swinging bones
    /// are known, and any slider's trial is dropped, since the chains after a removed one moved up.
    func chainsChanged()
    {
      chainTrials = [:]
      let swing = swing
      let character = character
      layout?.onStage
      { [weak self] stage in
        swing.trying([:])
        guard let character, let rig = Posing.rig(stage, character: character) else { return }

        DispatchQueue.main.async
        {
          guard let self, self.rig?.root == rig.root else { return }

          self.rig = rig
          self.refresh()
        }
      }
    }

    /// Restores the bones to the way they draw by default.
    func resetBoneLook()
    {
      boneOpacity = 1
      boneWidth = 1
      boneColor = Self.defaultBoneColor
      pickedColor = Self.defaultPickedColor
      hoverColor = Self.defaultHoverColor
    }

    /// Whether the character's chains swing on top of its avars in the viewport.
    @Published var physics = true
    {
      didSet { refresh() }
    }

    /// The retime, the animation time it shows at the playhead, how fast it runs there, and whether a pin stands there.
    @Published private(set) var retime: Spline?
    /// These are read natively by the retime sliders, because they change with the playhead and would otherwise redraw
    /// the panels on every frame.
    private(set) var animationTime = 0.0
    private(set) var speed = 1.0
    private(set) var pinned = false

    private let swing = Posing.Swing()

    /// A press in the viewport on a bone, an ik goal or empty space, along with what stood where when it started. It
    /// poses nothing until it moves, so a click only picks.
    struct ViewDrag
    {
      enum Kind
      {
        case rotate
        case move
        case goal
        case body
        case box
      }

      var kind: Kind
      /// The pressed bone, and every bone that the drag poses.
      var joint: Int
      var joints: [Int]
      var start: CGPoint
      var pivot: CGPoint
      var from: Posing.Solved
      /// Each posed joint's avars when the press began, by joint and channel.
      var values: [Int: [String: Double]]
      /// Whether shift was held, which adds to the picked bones on a click.
      var extend: Bool
      /// Whether the press has moved far enough to count as a drag.
      var moved = false
      /// The frame of the motion path that was pressed, which the drag poses once the playhead is there.
      var frame: Double?
    }

    var viewDrag: ViewDrag?

    /// The last pose shown, in skeleton space.
    private(set) var current: Posing.Solved?
    /// What the viewport draws, in world space.
    private(set) var jointToWorld: [SIMD3<Double>] = []
    private(set) var goals: [Int: SIMD3<Double>] = [:]
    private(set) var ghosts: [Ghost] = []
    private(set) var path: [PathPoint] = []
    /// Counts each new pose. The viewport redraws when it changes.
    private(set) var version = 0

    /// The avars that a drag sets as it goes. They are shown in place of their keys and keyed once the drag is
    /// released.
    private(set) var overrides: [String: Double] = [:]
    private var pending = false
    private var again = false
    private let cache = Posing.Cache()

    /// Characters that skin more points than this are onion skinned as bones, since a mesh ghost is skinned point by
    /// point for every frame shown.
    nonisolated static let ghostPoints = 200_000

    var isActive: Bool
    {
      rig != nil
    }

    var time: Double
    {
      layout?.hydra.currentTimeCode ?? 0
    }

    // MARK: session

    /// Starts posing a character from its avars, creating them the first time. A character posed for the first time
    /// gets its legs and arms set up for ik with the feet planted, so dragging the hips bends the knees. A given clip
    /// is opened into the avars once posing starts, so it can be shaped.
    func start(_ character: Animation.Character,
               editing clip: Animation.Clip? = nil)
    {
      guard let layout else { return }

      // Posing shows the avars, so a clip picked for playback releases the character first.
      layout.clipPreview.clear()
      layout.checkpoint("Pose Character")
      let time = time
      // A previously posed character keeps no bones shown or onion skins standing once another one is posed.
      let before = rig.flatMap { $0.root == character.root ? nil : $0 }
      layout.onStage
      { [weak self] stage in
        if let before
        {
          Posing.hide(stage, rig: before)
          Posing.release(before)
        }
        Posing.clearGhosts(stage)
        guard let rig = Posing.rig(stage, character: character) else { return }

        Posing.prepare(stage, rig: rig)
        // The legs stand on ik whenever the character is posed, including when its avars came from a previously opened
        // clip or the ik was lost, so the hips drag with the feet planted. A limb with ik keeps it, and a clip gets its
        // own ik once opened.
        if clip == nil
        {
          _ = Posing.setUp(stage,
                           rig: rig,
                           time: time)
        }
        let poses = Posing.library(stage, rig: rig)
        DispatchQueue.main.async
        {
          guard let self else { return }

          self.cache.invalidate()
          self.rig = rig
          self.character = character
          self.poses = poses
          self.editingPose = nil
          self.edited = nil
          self.easeOver = 0
          self.bone = nil
          self.rigging.close()
          self.rigging.changed(self)
          // Posing is pose mode, however it started: the panel's button, Tab or a new armature.
          if let layout = self.layout, layout.mode != .pose
          {
            if layout.mode == .edit { layout.exitEdit() }
            layout.mode = .pose
          }
          if let clip
          {
            self.adopt(clip)
          }
          else
          {
            self.refresh()
            self.layout?.keyframes.changed(reload: false)
          }
          self.layout?.inspector.load(self.layout?.inspector.path)
          self.layout?.inspector.open(.animation)
          Kraken.PoseThumbnails.shared.prepare(character: character,
                                               rig: rig,
                                               layout: self.layout)
        }
      }
    }

    /// Stops posing. The character keeps playing what its avars hold.
    func stop()
    {
      guard let rig, let layout else { return }

      rigging.close()
      layout.onStage
      { stage in
        Posing.hide(stage, rig: rig)
        Posing.release(rig)
        Posing.clearGhosts(stage)
      }
      if layout.mode.poses { layout.mode = .object }
      retime = nil
      self.rig = nil
      character = nil
      edited = nil
      easeOver = 0
      bone = nil
      hover = nil
      box = nil
      viewDrag = nil
      overrides = [:]
      editingPose = nil
      jointToWorld = []
      goals = [:]
      ghosts = []
      path = []
      cache.invalidate()
      version += 1
    }

    // MARK: rigging

    /// Redraws the viewport's bones.
    func redraw()
    {
      version += 1
    }

    /// Stands the character the way it was bound, with the joints at `places` in the skeleton where a drag has them.
    func standBones(_ places: [Int: SIMD3<Double>] = [:])
    {
      guard let rig, let layout else { return }

      let binds = Rigging.binds(rig)
      jointToWorld = binds.indices.map
      { Rigging.place(places[$0] ?? Posing.Pose.row(binds[$0], 3), rig.skeletonToWorld) }
      goals = [:]
      ghosts = []
      path = []
      version += 1
      guard places.isEmpty else { return }

      layout.onStage
      { stage in
        Posing.clearGhosts(stage)
        Posing.live(rig, jointToSkeleton: binds)
      }
    }

    /// Reads the character again after its bones or meshes changed, or after an undo, and picks the bones named, or the
    /// ones that were picked.
    func reload(picking names: [String]? = nil)
    {
      guard let layout, let character, let old = rig else { return }

      let names = names ?? picked.map { old.names[$0] }
      layout.onStage
      { [weak self] stage in
        let now = Animation.character(stage, at: character.root)
        // Without the prim its avars live on, as after the file was replaced on disk, there is nothing left to pose.
        let avars = stage.GetPrimAtPath(Sdf.Path(old.animation))
        let kept = avars.isValid && avars.IsDefined()
        let rig = now.flatMap { kept && $0.root == character.root ? Posing.rig(stage, character: $0) : nil }
        // A mesh that left the character lets go of the pose it was handed.
        if let rig { Posing.release(meshes: old.meshes.filter { !rig.meshes.contains($0) }) }
        DispatchQueue.main.async
        {
          guard let self, self.character?.root == character.root else { return }
          guard let now, let rig
          else
          {
            self.stop()
            return
          }

          self.cache.invalidate()
          if rig != self.rig
          {
            self.viewDrag = nil
            self.hover = nil
            self.bone = nil
            self.rig = rig
          }
          self.character = now
          let picked = names.compactMap { rig.names.firstIndex(of: $0) }
          self.bone = picked.last
          self.picked = picked
          self.rigging.changed(self)
          self.refresh()
        }
      }
    }

    // MARK: picking

    /// Picks a bone, either alone or, with `extend`, added to the bones already picked. An already picked bone is
    /// removed again when extending, so shift click toggles it.
    func pick(_ joint: Int,
              extend: Bool)
    {
      if extend
      {
        if let k = picked.firstIndex(of: joint)
        {
          picked.remove(at: k)
          bone = picked.last
        }
        else
        {
          picked.append(joint)
          bone = joint
        }
      }
      else
      {
        picked = [joint]
        bone = joint
      }
      version += 1
    }

    /// Picks the bones inside a box, either alone or added to the ones already picked.
    func pick(_ joints: [Int],
              extend: Bool)
    {
      var next = extend ? picked : []
      for joint in joints where !next.contains(joint)
      {
        next.append(joint)
      }
      picked = next
      bone = next.last
      version += 1
    }

    /// Picks every bone the viewport draws, the way pressing a does, and the last picked bone stays the one the sliders
    /// show.
    func selectAll()
    {
      guard let rig else { return }

      let hidden = (physics ? rig.swung : []).union(rig.inert)
      let all = rig.names.indices.filter { !hidden.contains($0) }
      guard !all.isEmpty else { return }

      let active = bone.flatMap { all.contains($0) ? $0 : nil } ?? rig.body ?? all[0]
      picked = all.filter { $0 != active } + [active]
      bone = active
      version += 1
    }

    func deselectAll()
    {
      picked = []
      bone = nil
      version += 1
    }

    /// Shows what a bone is for once it is written, without reading the whole rig again.
    func useChanged(_ use: Rigging.Use,
                    of bone: String)
    {
      rig?.uses[bone] = use

      // a closed gap belongs to the bones on both sides of it
      if let names = rig?.names, let partner = Rigging.partner(of: bone, in: names), rig?.uses[partner] != nil
      {
        rig?.uses[partner]?.closesGap = use.closesGap
      }
      redraw()
    }

    /// Shows whether the rig breaks apart once it is written.
    func breakingChanged(_ breaks: Bool)
    {
      rig?.breaksApart = breaks
      redraw()
    }

    // MARK: solving

    /// Solves the pose at the playhead and shows it, along with the ghosts and the path around it. Requests made while
    /// one runs are folded into one more. While a drag poses bones, only the pose itself is solved, from the avars read
    /// when the drag started plus what the drag set, so following the pointer costs one solve and nothing is keyed
    /// until the drag is released.
    func refresh()
    {
      guard let rig, let layout else { return }
      // The bones are changed where they stood when the character was bound, whatever the playhead shows.
      guard rigging.work != .bones
      else
      {
        standBones()
        return
      }
      guard !pending
      else
      {
        again = true
        return
      }

      pending = true
      let time = time
      let bone = bone
      let revision = layout.keyframes.revision
      let cache = cache
      let overrides = overrides
      let dragging = dragging
      // A chain slider being dragged also shows through the live path, so the scene isn't written on every move.
      let shownLive = dragging || !chainTrials.isEmpty
      // The onion skins wait during playback, since the motion itself shows the surrounding frames, and while a drag
      // poses.
      let playing = layout.keyframes.timeline?.isPlaying == true
      // They also wait anywhere outside the animation tab, where nothing would show how to turn them off.
      let onion = onion
        && !playing
        && !dragging
        && layout.tab == .animation
      // Physics stays on while a drag poses, swinging the chains one step for each update so they follow the bones.
      let physics = physics
      let swing = swing
      let span = max(Int(onionSpan), 1)
      let step = max(Int(onionStep), 1)
      let showsPath = showsPath && !dragging
      let range = (job?.frameStart ?? Int(time), job?.frameEnd ?? Int(time))
      let ghostLimit = Self.ghostPoints
      layout.onStage
      { [weak self] stage in
        var avars = cache.avars(stage,
                                rig: rig,
                                revision: revision)
        avars.overrides = overrides
        let solved = Posing.solve(rig,
                                  avars: avars,
                                  time: time)
        let retime = avars.splines[Posing.retime]
        let warped = avars.animationTime(time)

        // Ghosts stand on whole frames away from the playhead, matching how the timeline steps.
        let offsets = onion ? (1 ... span).flatMap
        {
          [
            -$0 * step,
            $0 * step,
          ]
        } : []
        let times = [time] + offsets.map { time + Double($0) }
        let poses = physics
          ? swing.poses(stage,
                        rig: rig,
                        avars: avars,
                        at: times,
                        playing: playing,
                        live: dragging)
          : times.map { $0 == time ? solved : Posing.solve(rig, avars: avars, time: $0) }
        let shownPose = poses.first ?? solved
        if shownLive
        {
          // A drag poses the character the way a game does, straight to the renderer, and the pose is written to the
          // stage once the drag is released.
          Posing.live(rig,
                      solved: shownPose)
        }
        else
        {
          Posing.show(stage,
                      rig: rig,
                      solved: shownPose)
          Posing.release(rig)
        }

        // A heavy character's mesh would be skinned point by point for every ghost, so it ghosts as bones instead. A
        // drag leaves the ghosts where they stood until it is released.
        let meshGhosts = !rig.meshes.isEmpty && rig.points <= ghostLimit
        if !dragging
        {
          let reach = Double(span * step + 1)
          Posing.ghosts(stage,
                        rig: rig,
                        poses: meshGhosts ? zip(offsets, poses.dropFirst()).map
                        {
                          (offset: $0,
                           fade: 0.4 * (1 - abs(Double($0)) / reach),
                           solved: $1)
                        } : [])
        }

        func world(_ solved: Posing.Solved) -> [SIMD3<Double>]
        {
          solved.jointToSkeleton.map { Posing.Pose.row(Posing.Pose.multiply($0, rig.skeletonToWorld), 3) }
        }

        let ghosts: [Ghost]? = dragging
          ? nil
          : meshGhosts ? [] : zip(offsets, poses.dropFirst()).map
          {
            Ghost(offset: $0,
                  jointToWorld: world($1))
          }

        var path: [PathPoint]?
        var values: [String: Double] = [:]
        var keyed = Set<String>()
        var animated = Set<String>()
        var hasIK = false
        if let bone
        {
          let names = (Posing.jointChannels + Posing.ikChannels).map { rig.avar(bone, $0) }
          let now = Posing.channels(rig,
                                    joint: bone,
                                    jointToParent: solved.jointToParent[bone])
          for (k, channel) in Posing.jointChannels.enumerated()
          {
            values[channel] = avars.value(rig.avar(bone, channel), at: time) ?? now[k]
          }
          hasIK = avars.hasIK(rig, bone)
          for channel in Posing.ikChannels
          {
            if let value = avars.value(rig.avar(bone, channel), at: time) { values[channel] = value }
          }
          for (channel, name) in zip(Posing.jointChannels + Posing.ikChannels, names)
          {
            guard let knots = avars.splines[name]?.knots, !knots.isEmpty else { continue }

            animated.insert(channel)
            if knots.contains(where: { abs($0.time - warped) < 1e-6 }) { keyed.insert(channel) }
          }

          // The path doesn't move with the playhead, so it's only walked again when the bone, the range or the keys
          // change.
          if showsPath
          {
            let key = "\(bone) \(range.0) \(range.1)"
            path = cache.path(key)
            {
              let keyTimes = Set(names.compactMap { avars.splines[$0] }.flatMap { $0.knots.map(\.time) })
              let frames = (min(range.0, range.1) ... max(range.0, range.1)).map(Double.init)
              let places = Posing.places(rig,
                                         avars: avars,
                                         joint: bone,
                                         times: frames)

              // A frame covers a stretch of animation time, and any key within it lights the frame.
              let edges = avars.animationTimes(frames.map { $0 - 0.5 } + [frames[frames.count - 1] + 0.5])
              return frames.indices.map
              { i in
                let place = Posing.Pose.matrix(x: SIMD3(1, 0, 0),
                                               y: SIMD3(0, 1, 0),
                                               z: SIMD3(0, 0, 1),
                                               origin: places[i])
                return (world: Posing.Pose.row(Posing.Pose.multiply(place, rig.skeletonToWorld), 3),
                        keyed: keyTimes.contains { $0 >= edges[i] && $0 < edges[i + 1] })
              }
            }.enumerated().map
            {
              PathPoint(time: Double(min(range.0, range.1) + $0.offset),
                        world: $0.element.world,
                        keyed: $0.element.keyed)
            }
          }
          else if !dragging
          {
            path = []
          }
        }
        else
        {
          path = []
        }

        let speed = (avars.animationTime(time + 1e-3) - warped) / 1e-3
        let pinned = retime?.knots.contains { abs($0.time - time) < 1e-6 } ?? false
        let shown = world(shownPose)
        let goals = shownPose.goals.mapValues
        { goal in
          Posing.Pose.row(Posing.Pose.multiply(Posing.Pose.matrix(x: SIMD3(1, 0, 0),
                                                                  y: SIMD3(0, 1, 0),
                                                                  z: SIMD3(0, 0, 1),
                                                                  origin: goal),
                                               rig.skeletonToWorld),
                          3)
        }
        // The main queue reads constants, because the vars above are still being filled on this queue.
        let shownPath = path
        let shownValues = values
        let shownKeyed = keyed
        let shownAnimated = animated
        let shownIK = hasIK
        DispatchQueue.main.async
        {
          guard let self else { return }

          self.pending = false
          // A session that stopped while this was solving takes nothing from it.
          guard let rig = self.rig else { return }
          // The bones changed while this was solving, so it solves again for the ones there are now.
          guard self.rigging.work != .bones, shown.count == rig.names.count
          else
          {
            self.again = false
            self.refresh()
            return
          }

          // Each published value redraws every panel that shows the pose, so only the values that changed are set. The
          // values the sliders show aren't published, because their native views read them as they change.
          if self.retime != retime { self.retime = retime }
          self.animationTime = warped
          self.speed = speed
          self.pinned = pinned
          // A drag starts from what the viewport shows, including the chains as they swing.
          self.current = shownPose
          self.jointToWorld = shown
          self.goals = goals
          if let ghosts { self.ghosts = ghosts }
          if let shownPath { self.path = shownPath }
          // The sliders follow the values as a drag moves them and when it is released. The only published value is
          // whether the limb is on ik, and it waits for the drag to end, so dragging the ik blend to zero doesn't
          // remove the row from under the pointer.
          self.values = shownValues
          self.keyed = shownKeyed
          self.animated = shownAnimated
          self.hasIK = shownIK
          let ikOn = shownIK && (shownValues["ik"] ?? 0) > 0
          if !self.dragging, self.ikOn != ikOn { self.ikOn = ikOn }
          self.version += 1
          if self.again
          {
            self.again = false
            self.refresh()
          }
          else if self.dragging, self.physics, self.rig?.swung.isEmpty == false
          {
            // The chains keep swinging while the pointer holds still, so they come to rest under the drag.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0 / 60)
            { [weak self] in
              if self?.dragging == true { self?.refresh() }
            }
          }
        }
      }
    }

    // MARK: editing

    /// Whether a drag in the viewport is posing bones.
    private(set) var dragging = false

    /// Starts a drag as one undo step for the whole drag, once the press has moved far enough to count as one.
    func beginDrag(_ name: String)
    {
      layout?.checkpoint(name)
      dragging = true
      overrides = [:]
    }

    /// Shows the avars that a drag sets without keying them yet, by joint and channel, solved once for all of them.
    func preview(_ joints: [Int: [String: Double]])
    {
      guard let rig, !joints.isEmpty else { return }

      for (joint, channels) in joints
      {
        for (channel, value) in channels
        {
          overrides[rig.avar(joint, channel)] = value
        }
      }
      refresh()
    }

    /// Ends a drag, keying everything it set at the playhead as the single undo step it started.
    func endDrag()
    {
      guard dragging else { return }

      dragging = false
      let keys = overrides
      overrides = [:]
      if let rig, let layout, !keys.isEmpty
      {
        let time = time
        let cache = cache
        let easeOver = easeOver
        layout.onStage
        { stage in
          let neighbors = Posing.neighbors(stage,
                                           rig: rig,
                                           time: time)
          for (avar, value) in keys
          {
            // The blend toward ik reads the same over the whole shot unless it's animated. The other avars are keyed at
            // the playhead.
            if avar.hasSuffix(":ik")
            {
              Posing.holdIK(stage,
                            rig: rig,
                            avar: avar,
                            value: value,
                            time: time)
            }
            else
            {
              Posing.key(stage,
                         rig: rig,
                         avar: avar,
                         value: value,
                         time: time,
                         between: neighbors,
                         easeOver: easeOver)
            }
          }
          cache.invalidate()
        }
      }
      // A drag keys only the rig's avars, which the properties don't show, so releasing it doesn't read the inspected
      // prim and the world again. That reload used to redraw the properties tabs on every release.
      layout?.keyframes.changed(reload: false)
    }

    /// How far the between slider leans the pose at the playhead, from the pose keyed before it at zero to the one
    /// keyed after it at one. It isn't published, since the slider is a native view that reads it.
    private(set) var between = 0.5
    /// The avars that the between slider leans, read once when its drag starts.
    private var ends: [String: Posing.Between]?

    /// Follows the between slider, leaning the picked bones, or every keyed bone, from the pose before the playhead
    /// toward the pose after it. The result shows at once and is keyed as one undo step when the slider is released.
    func lean(_ amount: Double)
    {
      guard let rig, let layout else { return }

      between = amount
      guard !dragging
      else
      {
        leanAvars()
        return
      }

      beginDrag("Between")
      ends = nil
      let joints = Set(picked)
      let time = time
      let cache = cache
      let revision = layout.keyframes.revision
      layout.onStage
      { [weak self] stage in
        let found = Posing.ends(rig,
                                avars: cache.avars(stage,
                                                   rig: rig,
                                                   revision: revision),
                                joints: joints,
                                time: time)
        DispatchQueue.main.async
        {
          guard let self, self.dragging else { return }

          if found.isEmpty
          {
            self.layout?.status = joints.isEmpty
              ? "Between needs a pose keyed before and after the playhead"
              : "The picked bones have no keys on both sides, so let go of them to lean the whole pose"
          }
          self.ends = found
          self.leanAvars()
        }
      }
    }

    /// Shows the leaned avars in place of their keys until the slider is released.
    private func leanAvars()
    {
      guard let ends, !ends.isEmpty else { return }

      for (name, end) in ends
      {
        overrides[name] = end.value(between)
      }
      refresh()
    }

    /// Ends the between slider drag, keying the leaned pose, and puts the slider back in the middle.
    func endLean()
    {
      endDrag()
      ends = nil
      between = 0.5
    }

    /// Drops a lean without keying it, and the pose goes back to what the surrounding keys make.
    func cancelLean()
    {
      guard dragging else { return }

      dragging = false
      overrides = [:]
      ends = nil
      between = 0.5
      refresh()
    }

    /// Whether a drag from a bone pulls the whole body.
    func pullsBody(_ joint: Int) -> Bool
    {
      wholeBody && body?.pulls(joint) == true
    }

    /// Pins the picked bones where they stand while the rest of the body is pulled, or lets them go when they are all
    /// pinned already.
    func togglePins()
    {
      guard let body else { return }

      let pinnable = Set(picked.filter { body.pulls($0) })
      guard !pinnable.isEmpty
      else
      {
        layout?.status = "Pick a bone of the body to pin"
        return
      }

      let off = pinnable.isSubset(of: hold.pins)
      if off { hold.pins.subtract(pinnable) } else { hold.pins.formUnion(pinnable) }
      layout?.status = (off ? "Unpinned " : "Pinned ") + (pinnable.count == 1 ? "1 bone" : "\(pinnable.count) bones")
    }

    /// Flips the pose at the playhead left to right, keyed as one undo step.
    func mirrorPose()
    {
      rewrite("Mirror Pose") { $0.mirrored() }
    }

    /// Copies the picked bones' pose to the other side of the body, keyed as one undo step.
    func mirrorPicked()
    {
      let only = Set(picked)
      guard !only.isEmpty
      else
      {
        layout?.status = "Pick the bones to copy across"
        return
      }

      rewrite("Copy Across") { $0.mirrored(only: only) }
    }

    /// Turns the character's head to face the viewport's camera, keyed as one undo step.
    func lookAtCamera()
    {
      guard let rig,
            let layout,
            let camera = ViewCamera(layout.engine,
                                    size: CGSize(width: 2, height: 2)) else { return }

      let eye = Posing.Pose.matrix(x: SIMD3(1, 0, 0),
                                   y: SIMD3(0, 1, 0),
                                   z: SIMD3(0, 0, 1),
                                   origin: camera.eye)
      let place = Posing.Pose.row(Posing.Pose.multiply(eye, Posing.Pose.gf(rig.skeletonToWorld).GetInverse().simd), 3)
      let hold = hold
      rewrite("Look at Camera") { $0.look(at: place, holding: hold) }
    }

    /// Keys what the body makes of the pose at the playhead, as one undo step.
    private func rewrite(_ name: String,
                         _ make: (FullBody) -> [Int: [String: Double]])
    {
      guard let body, let current, !dragging else { return }

      body.begin(current,
                 active: bone,
                 values: values)
      let posed = make(body)
      guard !posed.isEmpty
      else
      {
        layout?.status = name + " found nothing to change"
        return
      }

      layout?.checkpoint(name)
      set(posed)
      layout?.keyframes.changed(reload: true)
      layout?.status = "\(name) at frame \(Int(time.rounded()))"
    }

    /// Keys every bone at the playhead as it stands, the whole pose in one step regardless of what is picked.
    func keyPose()
    {
      guard let rig, let current else { return }

      let hidden = (physics ? rig.swung : []).union(rig.inert)
      var joints: [Int: [String: Double]] = [:]
      for joint in rig.names.indices where !hidden.contains(joint)
      {
        joints[joint] = own(rig, joint, current)
      }
      guard !joints.isEmpty else { return }

      layout?.checkpoint("Key Pose")
      set(joints)
      layout?.keyframes.changed(reload: true)
      layout?.status = "Keyed the pose at frame \(Int(time.rounded()))"
    }

    // MARK: timing

    /// How many frames Plant holds a hand or foot for.
    @Published var plantSpan = PoseSession.defaultPlantSpan
    nonisolated static let defaultPlantSpan = 12.0

    /// How many frames on either side a changed pose eases into, for clips that are keyed on every frame. Zero changes
    /// only the frame at the playhead.
    @Published var easeOver = 0.0
    /// What it is set to when such a clip is opened.
    nonisolated static let clipEase = 5.0
    /// The clip that was opened into the avars, which Save Clip writes back over.
    @Published private(set) var edited: Animation.Clip?

    /// The pose that Copy took, by each joint's avar prefix, so it pastes onto any character whose joints are named the
    /// same.
    @Published private(set) var copied: [String: [String: Double]] = [:]
    /// What the limbs that were on ik had before their goals bent them, with the goals, and the animation it all came
    /// from.
    private var copiedLimbs: [String: [String: Double]] = [:]
    private var copiedFrom: String?

    /// Steps or smooths the keys of the picked bones, or of the whole character when nothing is picked.
    func interpolate(as mode: Spline.Interpolation)
    {
      guard let rig, let layout else { return }

      let name = mode == .held ? "Step Keys" : mode == .linear ? "Even Keys" : "Smooth Keys"
      let joints = Set(picked)
      let cache = cache
      layout.checkpoint(name)
      layout.onStage
      { [weak self] stage in
        let changed = Posing.interpolate(stage,
                                         rig: rig,
                                         joints: joints,
                                         as: mode)
        cache.invalidate()
        DispatchQueue.main.async { self?.layout?.status = changed == 0 ? "\(name) found no keys to change" : name }
      }
      refresh()
      layout.keyframes.changed(reload: true)
    }

    /// Keeps the picked hands and feet where they stand from the playhead on, for the span the panel sets, while the
    /// rest of the body moves.
    func plant()
    {
      guard let rig, let layout, !dragging else { return }

      let limbs = picked.filter { rig.legs.contains($0) || rig.arms.contains($0) }
      guard !limbs.isEmpty
      else
      {
        layout.status = "Pick a hand or a foot to plant"
        return
      }

      let start = time.rounded()
      let end = start + max(plantSpan.rounded(), 1)
      let cache = cache
      layout.checkpoint("Plant")
      layout.onStage
      { stage in
        for limb in limbs
        {
          Posing.plant(stage,
                       rig: rig,
                       limb: limb,
                       from: start,
                       to: end)
        }
        cache.invalidate()
      }
      refresh()
      layout.keyframes.changed(reload: true)
      layout.status = "Planted \(limbs.map { rig.label($0) }.joined(separator: " and ")) until frame \(Int(end))"
    }

    /// Copies the pose at the playhead, of the picked bones or of the whole character when nothing is picked.
    func copyPose()
    {
      guard let rig, let current else { return }

      let hidden = (physics ? rig.swung : []).union(rig.inert)
      let joints = picked.isEmpty ? Array(rig.names.indices) : picked
      var pose: [String: [String: Double]] = [:]
      var limbs: [String: [String: Double]] = [:]
      for joint in joints where !hidden.contains(joint)
      {
        pose[rig.key(joint)] = turns(rig, joint, current.jointToParent[joint])
        if current.loose[joint] != nil { limbs[rig.key(joint)] = own(rig, joint, current) }
      }
      copied = pose
      copiedLimbs = limbs
      copiedFrom = rig.animation
      layout?.status = "Copied " + (pose.count == 1 ? "1 bone" : "\(pose.count) bones")
    }

    /// The joint avars that give a joint a matrix in its parent's space, by channel.
    private func turns(_ rig: Posing.Rig,
                       _ joint: Int,
                       _ jointToParent: Matrix) -> [String: Double]
    {
      Dictionary(uniqueKeysWithValues: zip(Posing.jointChannels,
                                           Posing.channels(rig,
                                                           joint: joint,
                                                           jointToParent: jointToParent)))
    }

    /// The avars a joint has of its own in a pose, before ik bends the limb it is in, with the goal and pole of the limb
    /// it ends.
    private func own(_ rig: Posing.Rig,
                     _ joint: Int,
                     _ pose: Posing.Solved) -> [String: Double]
    {
      var channels = turns(rig, joint, pose.loose[joint] ?? pose.jointToParent[joint])
      if let goal = pose.goals[joint]
      {
        channels["goalX"] = goal.x
        channels["goalY"] = goal.y
        channels["goalZ"] = goal.z
        channels["pole"] = (pose.poles[joint] ?? 0) * 180 / .pi
      }
      return channels
    }

    /// Keys the copied pose at the playhead as one undo step, on the bones it was copied from.
    func pastePose()
    {
      guard let rig, let current, !dragging else { return }

      var joints: [Int: [String: Double]] = [:]
      for (key, channels) in copied
      {
        if let joint = rig.joints[key] { joints[joint] = channels }
      }
      guard !joints.isEmpty
      else
      {
        layout?.status = copied.isEmpty ? "Copy a pose first" : "The copied pose has no bones of this character"
        return
      }

      // Where the pasted turns alone bring the ends of the limbs, which is where the goals of the ones on ik go.
      var jointToParent = current.jointToParent
      for (joint, channels) in joints
      {
        jointToParent[joint] = Posing.matrix(rig,
                                             joint: joint,
                                             turn: SIMD3(channels["rx"] ?? 0,
                                                         channels["ry"] ?? 0,
                                                         channels["rz"] ?? 0),
                                             move: SIMD3(channels["tx"] ?? 0,
                                                         channels["ty"] ?? 0,
                                                         channels["tz"] ?? 0),
                                             size: channels["size"] ?? 1)
      }
      let stands = Posing.forward(rig, jointToParent)
      for (end, blend) in current.blends where joints[end] != nil
      {
        let mid = rig.parents[end]
        let limb = [
          end,
          mid,
          rig.parents[mid],
        ]
        let own = limb.map { copiedLimbs[rig.key($0)] }

        // On the character it came from, a limb that is on ik in both places gets back exactly what it had.
        if blend > 0.9999, copiedFrom == rig.animation, own[0]?["goalX"] != nil
        {
          for (joint, channels) in zip(limb, own) where joints[joint] != nil
          {
            joints[joint] = channels
          }
          continue
        }

        let place = Posing.Pose.row(stands[end], 3)
        for joint in limb where joints[joint] == nil && blend <= 0.9999
        {
          joints[joint] = turns(rig, joint, current.jointToParent[joint])
        }
        joints[end]?["goalX"] = place.x
        joints[end]?["goalY"] = place.y
        joints[end]?["goalZ"] = place.z
        joints[end]?["pole"] = 0
      }

      layout?.checkpoint("Paste Pose")
      set(joints)
      layout?.keyframes.changed(reload: true)
      layout?.status = "Pasted the pose at frame \(Int(time.rounded()))"
    }

    /// The point of the motion path under the pointer, by its frame.
    var hoverFrame: Double?
    {
      didSet { if hoverFrame != oldValue { version += 1 } }
    }

    /// Moves the playhead to a frame of the motion path, stopping playback first.
    func visit(_ frame: Double)
    {
      guard let timeline = layout?.keyframes.timeline else { return }

      if timeline.isPlaying { timeline.toggle() }
      timeline.seek(to: Int(frame.rounded()))
    }

    /// Keys avars of a joint at the playhead, by channel.
    func set(_ joint: Int,
             _ channels: [String: Double])
    {
      set([joint: channels])
    }

    /// Keys avars of many joints at the playhead at once, so the renderer takes the whole pose in one sync.
    func set(_ joints: [Int: [String: Double]])
    {
      guard let rig, let layout, !joints.isEmpty else { return }

      let time = time
      let cache = cache
      let easeOver = easeOver
      layout.onStage
      { stage in
        let neighbors = Posing.neighbors(stage,
                                         rig: rig,
                                         time: time)
        for (joint, channels) in joints
        {
          for (channel, value) in channels
          {
            Posing.key(stage,
                       rig: rig,
                       avar: rig.avar(joint, channel),
                       value: value,
                       time: time,
                       between: neighbors,
                       easeOver: easeOver)
          }
        }
        cache.invalidate()
      }
      refresh()
    }

    /// Keys many poses at once, each on its own frame.
    func set(_ poses: [(time: Double, joints: [Int: [String: Double]])])
    {
      guard let rig, let layout, !poses.isEmpty else { return }

      let cache = cache
      layout.onStage
      { stage in
        Posing.key(stage,
                   rig: rig,
                   poses: poses)
        cache.invalidate()
      }
      refresh()
    }

    /// Follows a slider that drags one avar of the picked bone. The value shows at once and is keyed as one undo step
    /// when the slider is released.
    func scrub(_ channel: String,
               _ value: Double)
    {
      guard let bone else { return }

      if !dragging { beginDrag("Set Avar") }
      // The slider shows the value it drags at once, and the rest of the bone's values wait until it is released.
      if values[channel] != value { values[channel] = value }
      preview([bone: [channel: value]])
    }

    /// Keys one avar of the picked bone from the properties, as one undo step.
    func edit(_ channel: String,
              _ value: Double)
    {
      guard let bone else { return }

      layout?.checkpoint("Set Avar")
      if channel == "ik", let rig
      {
        // The blend toward ik reads the same over the whole shot unless it's animated.
        let time = time
        let cache = cache
        layout?.onStage
        { stage in
          Posing.holdIK(stage,
                        rig: rig,
                        avar: rig.avar(bone, "ik"),
                        value: value,
                        time: time)
          cache.invalidate()
        }
        refresh()
      }
      else
      {
        set(bone, [channel: value])
      }
      layout?.keyframes.changed(reload: true)
    }

    /// What the key mark beside one avar of the picked bone shows.
    func keyState(_ channel: String) -> KeyState
    {
      keyed.contains(channel) ? .keyed : animated.contains(channel) ? .animated : .none
    }

    /// The key mark beside an avar. It keys the picked bone's value at the playhead, or removes the picked bones' key
    /// there.
    func toggleKey(_ channel: String)
    {
      guard let rig, let layout, bone != nil else { return }

      guard keyed.contains(channel) else { return edit(channel, values[channel] ?? Posing.rest(channel)) }

      layout.checkpoint("Remove Key")
      let time = time
      let names = picked.map { rig.avar($0, channel) }
      let cache = cache
      layout.onStage
      { stage in
        Posing.unkey(stage,
                     rig: rig,
                     avars: names,
                     time: time)
        cache.invalidate()
      }
      refresh()
      layout.keyframes.changed(reload: true)
    }

    /// Keys every joint avar of the picked bones at the playhead as they stand.
    func keyBone()
    {
      guard let rig, let current, !picked.isEmpty else { return }

      layout?.checkpoint("Key Bone")
      var joints: [Int: [String: Double]] = [:]
      for joint in picked
      {
        let now = Posing.channels(rig,
                                  joint: joint,
                                  jointToParent: current.jointToParent[joint])
        var channels: [String: Double] = [:]
        for (k, channel) in Posing.jointChannels.enumerated()
        {
          channels[channel] = joint == bone ? values[channel] ?? now[k] : now[k]
        }
        joints[joint] = channels
      }
      set(joints)
      layout?.keyframes.changed(reload: true)
    }

    /// Removes the picked bones' keys at the playhead.
    func unkeyBone()
    {
      guard let rig, let layout, !picked.isEmpty else { return }

      layout.checkpoint("Remove Keys")
      let time = time
      let names = picked.flatMap { joint in (Posing.jointChannels + Posing.ikChannels).map { rig.avar(joint, $0) } }
      let cache = cache
      layout.onStage
      { stage in
        Posing.unkey(stage,
                     rig: rig,
                     avars: names,
                     time: time)
        cache.invalidate()
      }
      refresh()
      layout.keyframes.changed(reload: true)
    }

    /// Keys the picked bones back to their rest rotation, their rest translation and size, or all of them.
    func resetBone(rotation: Bool,
                   translation: Bool)
    {
      guard !picked.isEmpty else { return }

      layout?.checkpoint("Reset Bone")
      var zeroed: [String: Double] = [:]
      for (k, channel) in Posing.jointChannels.enumerated() where k < 3 ? rotation : translation
      {
        zeroed[channel] = Posing.rest(channel)
      }
      set(Dictionary(picked.map { ($0, zeroed) }) { first, _ in first })
      layout?.keyframes.changed(reload: true)
    }

    /// Turns ik on or off for the limb that the picked bone ends, for the whole shot unless its blend is animated. The
    /// limb keeps the pose it shows as it switches, so nothing jumps: turning ik on puts the goal where the end bone
    /// stands, and turning it off keys the forward rotations to where ik had them.
    func toggleIK()
    {
      guard let bone, let rig, let current, rig.parents[bone] >= 0, rig.parents[rig.parents[bone]] >= 0 else { return }

      let on = hasIK && (values["ik"] ?? 0) > 0
      layout?.checkpoint(on ? "Ik Off" : "Ik On")
      let mid = rig.parents[bone]
      let top = rig.parents[mid]
      let tip = Posing.Pose.row(current.jointToSkeleton[bone], 3)
      var matched: [Int: [Double]] = [:]
      if on
      {
        for joint in [
          top,
          mid,
          bone,
        ]
        {
          matched[joint] = Posing.channels(rig,
                                           joint: joint,
                                           jointToParent: current.jointToParent[joint])
        }
      }
      let time = time
      let cache = cache
      let turns = matched
      layout?.onStage
      { stage in
        for (joint, values) in turns
        {
          for k in 0 ..< 3
          {
            Posing.key(stage,
                       rig: rig,
                       avar: rig.avar(joint, Posing.jointChannels[k]),
                       value: values[k],
                       time: time)
          }
        }
        var switched = [("ik", on ? 0.0 : 1.0)]
        if !on
        {
          switched += [
            ("goalX", tip.x),
            ("goalY", tip.y),
            ("goalZ", tip.z),
          ]
        }
        for (channel, value) in switched
        {
          if channel == "ik"
          {
            Posing.holdIK(stage,
                          rig: rig,
                          avar: rig.avar(bone, channel),
                          value: value,
                          time: time)
          }
          else
          {
            Posing.hold(stage,
                        rig: rig,
                        avar: rig.avar(bone, channel),
                        value: value,
                        time: time)
          }
        }
        cache.invalidate()
      }
      refresh()
      layout?.keyframes.changed(reload: true)
    }

    /// Sets up ik on the legs and arms that don't have it yet, planting the feet that nothing animates.
    func setUpRig()
    {
      guard let rig, let layout else { return }

      layout.checkpoint("Set Up Rig")
      let time = time
      let cache = cache
      layout.onStage
      { [weak self] stage in
        let made = Posing.setUp(stage,
                                rig: rig,
                                time: time)
        cache.invalidate()
        DispatchQueue.main.async
        {
          self?.layout?.status = made.planted + made.ready == 0
            ? "Every leg and arm already has ik"
            : "Planted \(made.planted) feet, \(made.ready) limbs ready for ik"
          self?.refresh()
          self?.layout?.keyframes.changed(reload: true)
        }
      }
    }

    // MARK: retiming

    /// Runs a retime edit as one undo step.
    private func retiming(_ name: String,
                          _ edit: @escaping @Sendable (UsdStage, Posing.Rig, Double) -> Void)
    {
      guard let rig, let layout else { return }

      layout.checkpoint(name)
      let time = time
      layout.onStage { stage in edit(stage, rig, time) }
      refresh()
      layout.keyframes.changed(reload: true)
    }

    /// Shows an animation time at the playhead, or the time it shows now when none is given.
    func pin(_ animationTime: Double? = nil)
    {
      let shown = animationTime ?? self.animationTime
      retiming("Pin Time")
      { stage, rig, time in
        Posing.pin(stage,
                   rig: rig,
                   shotTime: time,
                   animationTime: shown)
      }
    }

    /// Removes the pin at the playhead.
    func unpin()
    {
      retiming("Unpin Time")
      { stage, rig, time in
        Posing.unkey(stage,
                     rig: rig,
                     avars: [Posing.retime],
                     time: time)
      }
    }

    /// Plays from the playhead to the next pin at the given speed.
    func pace(_ speed: Double)
    {
      retiming("Set Speed")
      { stage, rig, time in
        Posing.pace(stage,
                    rig: rig,
                    shotTime: time,
                    speed: speed)
      }
    }

    func clearRetime()
    {
      retiming("Clear Retime") { stage, rig, _ in Posing.unpin(stage, rig: rig) }
    }

    // MARK: library

    /// Returns the picked bones and every joint below them, or none when nothing is picked.
    private func below(_ picked: [Int],
                       _ rig: Posing.Rig) -> [Int]
    {
      var joints: [Int] = []
      for joint in picked
      {
        for one in below(joint, rig) where !joints.contains(one)
        {
          joints.append(one)
        }
      }
      return joints
    }

    /// Returns a joint and every joint below it, or none when no joint is given.
    private func below(_ joint: Int?,
                       _ rig: Posing.Rig) -> [Int]
    {
      guard let joint else { return [] }

      var joints = [joint]
      var k = 0
      while k < joints.count
      {
        joints += rig.children(joints[k])
        k += 1
      }
      return joints
    }

    /// Saves the pose at the playhead in the library, limited to the picked bone and everything below it when `branch`
    /// is set.
    func savePose(_ name: String,
                  branch: Bool)
    {
      guard let rig, let layout, let character else { return }

      let joints = branch ? below(picked, rig) : []
      layout.checkpoint("Save Pose")
      let time = time
      layout.onStage
      { [weak self] stage in
        _ = Posing.save(stage,
                        rig: rig,
                        name: name,
                        joints: joints,
                        time: time)
        let poses = Posing.library(stage, rig: rig)
        DispatchQueue.main.async
        {
          self?.poses = poses
          Kraken.PoseThumbnails.shared.prepare(character: character,
                                               rig: rig,
                                               layout: self?.layout)
        }
      }
    }

    /// Saves the pose that one of the character's clips holds at `time` into the library.
    func savePose(_ name: String,
                  clip: Animation.Clip,
                  time: Double)
    {
      guard let rig, let layout, let character else { return }

      layout.checkpoint("Save Pose")
      layout.onStage
      { [weak self] stage in
        _ = Posing.save(stage,
                        rig: rig,
                        name: name,
                        clip: clip.path,
                        time: time)
        let poses = Posing.library(stage, rig: rig)
        DispatchQueue.main.async
        {
          self?.poses = poses
          Kraken.PoseThumbnails.shared.prepare(character: character,
                                               rig: rig,
                                               layout: self?.layout)
        }
      }
    }

    /// Keys a library pose at the playhead, with the blend of the transition into it, on the picked branch when a bone
    /// is picked. The pose remains the one that Update Pose saves back over, so changing a pose means clicking it and
    /// then posing the bones.
    func applyPose(_ name: String)
    {
      guard let rig, let layout else { return }

      let joints = below(picked, rig)
      layout.checkpoint("Apply Pose")
      let time = time
      let blend = blend
      let easeOver = easeOver
      let cache = cache
      layout.onStage
      { stage in
        Posing.apply(stage,
                     rig: rig,
                     pose: name,
                     blend: blend,
                     joints: joints,
                     time: time,
                     easeOver: easeOver)
        cache.invalidate()
      }
      if editingPose != name { editingPose = name }
      refresh()
      layout.keyframes.changed(reload: true)
    }

    /// Saves the pose at the playhead back over the library pose being edited, on the joints it held.
    func updatePose()
    {
      guard let rig, let layout, let character, let name = editingPose else { return }

      layout.checkpoint("Update Pose")
      let time = time
      layout.onStage
      { [weak self] stage in
        let held = Posing.pose(stage,
                               rig: rig,
                               named: name)
        var joints = Set<Int>()
        for avar in held.keys
        {
          guard let colon = avar.lastIndex(of: ":"), let joint = rig.joints[String(avar[..<colon])] else { continue }

          joints.insert(joint)
        }
        _ = Posing.save(stage,
                        rig: rig,
                        name: name,
                        joints: joints.sorted(),
                        time: time)
        let poses = Posing.library(stage, rig: rig)
        DispatchQueue.main.async
        {
          self?.poses = poses
          self?.editingPose = nil
          Kraken.PoseThumbnails.shared.prepare(character: character,
                                               rig: rig,
                                               layout: self?.layout)
        }
      }
    }

    /// Stops editing the current pose without saving it back, leaving its keys at the playhead.
    func stopEditingPose()
    {
      editingPose = nil
    }

    func removePose(_ name: String)
    {
      if editingPose == name { editingPose = nil }
      if selectedPose == name { selectedPose = nil }
      guard let rig, let layout else { return }

      layout.checkpoint("Remove Pose")
      layout.onStage
      { [weak self] stage in
        Posing.remove(stage,
                      rig: rig,
                      pose: name)
        let poses = Posing.library(stage, rig: rig)
        DispatchQueue.main.async { self?.poses = poses }
      }
    }

    // MARK: clips

    /// Takes a clip's keys into the avars so it can be shaped, replacing what they held.
    func adopt(_ clip: Animation.Clip)
    {
      guard let rig, let layout else { return }

      layout.checkpoint("Edit Clip as Avars")
      let cache = cache
      layout.onStage
      { stage in
        Posing.adopt(stage,
                     rig: rig,
                     clip: clip.path)
        cache.invalidate()
      }
      job?.frameStart = Int(clip.start.rounded(.down))
      job?.frameEnd = Int(clip.end.rounded(.up))
      edited = clip
      // A clip with a key on nearly every frame needs its changes eased in.
      easeOver = Double(clip.keys) > (clip.end - clip.start) * 0.5 ? Self.clipEase : 0
      refresh()
      layout.keyframes.changed(reload: true)
    }

    /// Saves the avars back over the clip they were opened from, keeping its frames, its events and its name.
    func saveClip()
    {
      guard let rig, let layout, let character, let edited else { return }

      layout.checkpoint("Save Clip")
      layout.onStage
      { [weak self] stage in
        let count = Posing.save(stage,
                                rig: rig,
                                over: edited.path)
        DispatchQueue.main.async
        {
          self?.layout?.status = count > 0 ? "Saved \(edited.name)" : "\(edited.name) could not be saved"
          self?.layout?.inspector.load(self?.layout?.inspector.path)
          Kraken.PoseThumbnails.shared.prepare(character: character,
                                               rig: rig,
                                               layout: self?.layout)
        }
      }
    }

    /// Bakes the avars into a clip that the game can play, over the frame range unless `frames` gives another one.
    func bake(_ name: String,
              over frames: ClosedRange<Int>? = nil,
              physics swings: Bool? = nil,
              then done: (@MainActor @Sendable (String) -> Void)? = nil)
    {
      guard let rig, let layout, let character else { return }

      layout.checkpoint("Bake Clip")
      let start = frames?.lowerBound ?? job?.frameStart ?? Int(time)
      let end = frames?.upperBound ?? job?.frameEnd ?? Int(time)
      let physics = swings ?? physics
      layout.onStage
      { [weak self] stage in
        let baked = Posing.bake(stage,
                                rig: rig,
                                name: name,
                                start: start,
                                end: end,
                                physics: physics)
        // The bake leaves the character posing from its avars.
        Posing.prepare(stage, rig: rig)
        DispatchQueue.main.async
        {
          done?(baked)
          self?.layout?.inspector.load(self?.layout?.inspector.path)
          Kraken.PoseThumbnails.shared.prepare(character: character,
                                               rig: rig,
                                               layout: self?.layout)
        }
      }
    }
  }

  // MARK: thumbnails

  /// Rendered pictures of a character's clips and library poses, showing the character alone in a studio, cached until
  /// what they show changes.
  @MainActor
  final class PoseThumbnails: ObservableObject
  {
    static let shared = PoseThumbnails()

    typealias Picture = ImageFormats.Image<ImageFormats.RGBA>

    /// The cached picture of each clip by its path, and of each pose by its name.
    @Published private(set) var urls: [String: URL] = [:]
    /// Each picture is read off disk once and kept, so a tile that scrolls back or a panel that opens again shows it at
    /// once, and nothing is read or rendered again until what it shows changes.
    @Published private(set) var pictures: [String: Picture] = [:]
    /// The clips and poses whose pictures are being made right now, which are the only tiles that say so.
    @Published private(set) var pending: Set<String> = []
    private(set) var rendering = false
    /// Whether there is a window to show pictures in. A background run has none, so it makes none.
    var isShown = true
    /// The pictures that didn't render this launch. They are left without a picture rather than retried on every visit
    /// to the tab, which used to keep every tile saying it was rendering.
    private var failed: Set<URL> = []
    /// The file that each kept picture was read from, so a picture remade for a changed pose is read again.
    private var read: [String: URL] = [:]

    private var queued: (character: Animation.Character, rig: Posing.Rig?)?
    private weak var layout: Layout?

    nonisolated static var cache: URL
    {
      Akari.CacheFolder.named("PoseThumbnails")
    }

    /// Raised when the studio draws differently, so pictures cached before the change are made again.
    nonisolated static var look: Int
    {
      4
    }

    /// What a picture shows: the clip or pose it depicts and its pose in the rig's joint order.
    struct Shot
    {
      var key: String
      var file: URL
      var jointToParent: [Posing.Matrix]
      /// The first and last frame of the clip, or nil for a pose.
      var frames: ClosedRange<Double>?
    }

    /// Swings the hair and cloth of each clip's pose the way they hang when the clip plays. It is done right before the
    /// batch renders, so the scene is only held for a few clips at a time.
    private nonisolated static func swing(_ shots: [Shot],
                                          rig: Posing.Rig,
                                          on hydra: Hydra.RenderEngine) -> [Shot]
    {
      nonisolated(unsafe) var out = shots
      let done = DispatchSemaphore(value: 0)
      hydra.performOnFrameQueue
      {
        for (i, shot) in shots.enumerated()
        {
          guard let frames = shot.frames else { continue }

          let prim = hydra.stage.GetPrimAtPath(Sdf.Path(shot.key))
          guard prim.isValid else { continue }

          out[i].jointToParent = Posing.swung(hydra.stage,
                                              prim,
                                              rig: rig,
                                              from: frames.lowerBound,
                                              to: frames.upperBound,
                                              at: (frames.lowerBound + frames.upperBound) / 2)
        }
        done.signal()
      }
      done.wait()
      return out
    }

    /// Loads the pictures on disk for every clip and pose of a character and renders the missing ones.
    func prepare(character: Animation.Character,
                 rig given: Posing.Rig? = nil,
                 layout: Layout?)
    {
      guard let layout, isShown else { return }

      self.layout = layout
      guard !rendering
      else
      {
        queued = (character, given)
        return
      }

      rendering = true
      let hydra = layout.hydra
      let failed = failed
      layout.onStage
      { [weak self] stage in
        guard let rig = given ?? Posing.rig(stage, character: character)
        else
        {
          DispatchQueue.main.async { self?.finished() }
          return
        }

        /// A picture shows the character and not the scene it stands in, so it's keyed by the skeleton and meshes,
        /// using paths taken relative to the character. An untitled scene gets a new name on each launch and never
        /// matched.
        func inside(_ path: String) -> String
        {
          path.hasPrefix(rig.root) ? String(path.dropFirst(rig.root.count)) : path
        }
        let identity = rig.names.joined(separator: ",") + " " + rig.meshes.map(inside).sorted().joined(separator: ",")
        var shots: [Shot] = []
        var found: [String: URL] = [:]

        func file(_ what: String) -> URL
        {
          var hash: UInt64 = 0xCBF2_9CE4_8422_2325
          for byte in "\(Self.look) \(identity) \(what)".utf8
          {
            hash = (hash ^ UInt64(byte)) &* 0x100_0000_01B3
          }
          return Self.cache.appendingPathComponent(String(hash, radix: 16) + ".png")
        }

        // A clip shows the middle of its keys.
        for clip in character.clips where clip.path != rig.animation
        {
          let prim = stage.GetPrimAtPath(Sdf.Path(clip.path))
          guard prim.isValid else { continue }

          let url = file("\(inside(clip.path)) \(clip.start) \(clip.end) \(clip.keys)")
          found[clip.path] = url
          if !FileManager.default.fileExists(atPath: url.path), !failed.contains(url)
          {
            shots.append(Shot(key: clip.path,
                              file: url,
                              jointToParent: Posing.pose(prim,
                                                         rig: rig,
                                                         time: (clip.start + clip.end) / 2),
                              frames: min(clip.start, clip.end) ... max(clip.start, clip.end)))
          }
        }

        for name in Posing.library(stage, rig: rig)
        {
          let held = Posing.pose(stage,
                                 rig: rig,
                                 named: name)
          let url = file("pose \(name) " + held.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: ","))
          found["pose:" + name] = url
          if !FileManager.default.fileExists(atPath: url.path), !failed.contains(url)
          {
            var library = Posing.Avars()
            library.overrides = held
            shots.append(Shot(key: "pose:" + name,
                              file: url,
                              jointToParent: Posing.solve(rig,
                                                          avars: library,
                                                          time: 0).jointToParent))
          }
        }

        // The studio references a copy of the scene as it is open now, since the file on disk misses anything that came
        // in after the last save. The copy is removed once the pictures are made.
        let source = Self.cache.appendingPathComponent("scene_\(UUID().uuidString).usdc").path
        if !shots.isEmpty
        {
          try? FileManager.default.createDirectory(at: Self.cache, withIntermediateDirectories: true)
          if !Pixar.HdAkariExportScene(stage, std.string(source))
          {
            Console.warn("couldn't copy the scene for its thumbnails")
          }
        }

        let up = Kraken.SceneEdit.yUp(stage)
        let units = Double(Kraken.SceneEdit.units(stage))
        let reference = source
        let missing = shots
        let named = found
        DispatchQueue.main.async
        {
          guard let self else { return }

          self.found(named.filter { FileManager.default.fileExists(atPath: $0.value.path) })
          guard !missing.isEmpty
          else
          {
            self.finished()
            return
          }

          self.pending = Set(missing.map(\.key))
          // Pictures render a few at a time, and each batch shows as soon as it's made, so the first tiles fill while
          // the rest render and one failed picture doesn't take the others down with it.
          let batches = stride(from: 0,
                               to: missing.count,
                               by: 4).map { Array(missing[$0 ..< min($0 + 4, missing.count)]) }
          DispatchQueue.global(qos: .utility).async
          {
            for batch in batches
            {
              // A running game gets the whole gpu, so the rest wait until it stops.
              while DispatchQueue.main.sync(execute: { MainActor.assumeIsolated { GameSession.takesInput } })
              {
                Thread.sleep(forTimeInterval: 1)
              }

              Self.render(Self.swing(batch,
                                     rig: rig,
                                     on: hydra),
                          scene: reference,
                          rig: rig,
                          yUp: up,
                          metersPerUnit: units,
                          host: hydra)
              let made = named.filter { FileManager.default.fileExists(atPath: $0.value.path) }
              let missed = batch.filter { !FileManager.default.fileExists(atPath: $0.file.path) }
              DispatchQueue.main.async
              {
                self.found(made)
                self.pending.subtract(batch.map(\.key))
                self.failed.formUnion(missed.map(\.file))
              }
            }
            try? FileManager.default.removeItem(atPath: reference)
            DispatchQueue.main.async
            {
              self.pending = []
              self.finished()
            }
          }
        }
      }
    }

    /// Takes the pictures on disk, reading each one that hasn't been read yet or was made again since, off the main
    /// thread.
    private func found(_ named: [String: URL])
    {
      urls.merge(named) { $1 }
      let fresh = named.filter { read[$0.key] != $0.value }
      guard !fresh.isEmpty else { return }

      for (key, url) in fresh
      {
        read[key] = url
      }
      DispatchQueue.global(qos: .userInitiated).async
      { [weak self] in
        var loaded: [String: Picture] = [:]
        for (key, url) in fresh
        {
          guard let data = try? Data(contentsOf: url),
                let picture = try? Picture.load(from: Array(data), usingFileExtension: "png")
          else { continue }

          loaded[key] = picture
        }
        let pictures = loaded
        DispatchQueue.main.async { self?.pictures.merge(pictures) { $1 } }
      }
    }

    private func finished()
    {
      rendering = false
      if let next = queued, let layout
      {
        queued = nil
        prepare(character: next.character,
                rig: next.rig,
                layout: layout)
      }
    }

    /// Renders each shot as a frame of a studio stage that references the character from the saved scene, posed by its
    /// own skel animation and framed by a camera that follows it.
    private nonisolated static func render(_ shots: [Shot],
                                           scene: String,
                                           rig: Posing.Rig,
                                           yUp: Bool,
                                           metersPerUnit: Double,
                                           host: Hydra.RenderEngine)
    {
      let folder = cache
      try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      let stamp = String(Int(Date().timeIntervalSince1970 * 1000), radix: 36)
      let stagePath = folder.appendingPathComponent("poses_\(stamp).usda").path
      let output = folder.appendingPathComponent("poses_\(stamp)_####").path

      let stage = UsdStage.createNew(stagePath)
      _ = UsdGeom.setUpAxis(for: stage, to: yUp ? .y : .z)
      _ = UsdGeom.setMetersPerUnit(for: stage, to: metersPerUnit)
      stage.SetStartTimeCode(1)
      stage.SetEndTimeCode(Double(shots.count))
      let studio = Sdf.Path("/Thumbs")
      _ = UsdGeom.Xform.define(stage, path: studio)
      let any = Pixar.VtValue()
      let still = Pixar.UsdTimeCode.Default()

      // The character sits at the studio origin with its placement in the scene removed. It is typeless so that it
      // stays the skel root the reference brings in, since meshes under any other type keep their bind pose.
      let character = studio.AppendChild(Tf.Token("Character"))
      let holder = stage.DefinePrim(character, Tf.Token())
      var references = holder.getReferences()
      references.addReference(assetPath: scene, primPath: Sdf.Path(rig.root))
      _ = Pixar.UsdGeomXformable(holder).ClearXformOpOrder()

      let animation = stage.DefinePrim(studio.AppendChild(Tf.Token("Pose")), Tf.Token("SkelAnimation"))
      let inside = String(rig.skeleton.dropFirst(rig.root.count))
      let skeleton = stage.OverridePrim(Sdf.Path(character.string + inside))
      let relationship = Animation.bindMotion(skeleton)
      relationship.targets = [animation.path]

      // A three quarter view from the front and slightly above, framed on each pose.
      let camera = UsdGeom.Camera.define(stage, path: studio.AppendChild(Tf.Token("Camera")))
      camera.CreateFocalLengthAttr(any, false).set(Float(50))
      camera.CreateHorizontalApertureAttr(any, false).set(Float(24))
      camera.CreateVerticalApertureAttr(any, false).set(Float(24))
      let view = UsdGeom.Xformable(camera.GetPrim()).addXformOp(type: .transform, precision: .double)
      var far = 100.0

      for (i, shot) in shots.enumerated()
      {
        let time = Pixar.UsdTimeCode(Double(i + 1))
        _ = Pixar.HdAkariWriteSkelPose(animation,
                                       Posing.vector(rig.names),
                                       Posing.doubles(shot.jointToParent.flatMap(Posing.numbers)),
                                       Double(i + 1))

        // A root joint can stay behind at the origin while the body travels, so it doesn't count toward the framing.
        let joints = Posing.forward(rig, shot.jointToParent)
        let body = joints.indices.filter { rig.parents[$0] >= 0 }
        let points = (body.isEmpty ? Array(joints.indices) : body).map
        { Posing.Pose.row(Posing.Pose.multiply(joints[$0], rig.skeletonToRoot), 3) }
        let toward = yUp ? Akari.Math.normalize(SIMD3<Double>(0.55, 0.2, 1)) : Akari.Math.normalize(SIMD3<Double>(0.55, -1, 0.2))
        let side = Akari.Math.normalize(Akari.Math.cross(yUp ? SIMD3<Double>(0, 1, 0) : SIMD3<Double>(0, 0, 1), toward))
        let up = Akari.Math.cross(toward, side)

        // The pose as the camera sees it, so it fills the picture whichever direction it reaches.
        let seen = points.map
        { SIMD3<Double>(Akari.Math.dot($0, side), Akari.Math.dot($0, up), Akari.Math.dot($0, toward)) }
        var lo = seen.first ?? .zero
        var hi = lo
        for p in seen
        {
          lo = Akari.Math.min(lo, p)
          hi = Akari.Math.max(hi, p)
        }

        // Joints sit inside the body, so the framing leaves room for the skin and the head beyond them.
        let middle = (lo + hi) / 2
        let reach = max(max(hi.x - lo.x, hi.y - lo.y) / 2 * 1.15, 1e-3)
        let center = side * middle.x + up * middle.y + toward * middle.z
        let eye = center + toward * (reach * 50.0 / 12.0 + (hi.z - lo.z) / 2)
        far = max(far, reach * 40)
        _ = view.Set(Kraken.SceneEdit.matrix(Kraken.Layout.array(Kraken.AssetThumbnails.look(from: eye,
                                                                                             at: center))), time)
      }
      _ = camera.CreateClippingRangeAttr(any, false).Set(Pixar.GfVec2f(0.01, Float(far)), still)

      let sun = UsdLux.DistantLight.define(stage, path: studio.AppendChild(Tf.Token("Key")))
      sun.CreateIntensityAttr(any, false).set(Float(4000))
      sun.CreateAngleAttr(any, false).set(Float(4))
      _ = UsdGeom.Xformable(sun.GetPrim()).addXformOp(type: .rotateXYZ, precision: .float)
        .Set(Pixar.GfVec3f(-45, 35, 0), still)
      let dome = UsdLux.DomeLight.define(stage, path: studio.AppendChild(Tf.Token("Fill")))
      dome.CreateIntensityAttr(any, false).set(Float(0.9))
      dome.CreateColorAttr(any, false).Set(Pixar.GfVec3f(0.32, 0.33, 0.36), still)
      _ = stage.GetRootLayer().pointee.Save(false)

      #if os(macOS)
        if let executable = Bundle.main.executableURL
        {
          // The worker's output is kept beside the pictures while it runs, and left there when a picture is missing.
          let log = folder.appendingPathComponent("poses_\(stamp).log")
          let status = Kraken.AssetThumbnails.renderInWorker(executable,
                                                             stagePath,
                                                             output: output,
                                                             frames: shots.count,
                                                             log: log,
                                                             timeout: 60 + 30 * Double(shots.count))
          let missing = (1 ... shots.count).contains
          { i in
            !FileManager.default.fileExists(atPath: output.replacingOccurrences(of: "####",
                                                                                with: String(format: "%04d",
                                                                                             i)) + ".png")
          }
          if missing
          {
            let said = (try? String(contentsOf: log, encoding: .utf8))?
              .split(separator: "\n").suffix(3).joined(separator: " | ") ?? ""
            Console.warn(status == nil
              ? "pose thumbnails stopped after running too long, its log is \(log.path)"
              : "pose thumbnails didn't all render, exit \(status ?? 0): \(said), its log is \(log.path)")
          }
          else
          {
            try? FileManager.default.removeItem(at: log)
          }
        }
      #else
        Kraken.AssetThumbnails.renderHere(stagePath,
                                          output: output,
                                          frames: shots.count,
                                          sharing: host,
                                          written: { _ in })
      #endif

      for (i, shot) in shots.enumerated()
      {
        let frame = output.replacingOccurrences(of: "####",
                                                with: String(format: "%04d",
                                                             i + 1)) + ".png"
        guard FileManager.default.fileExists(atPath: frame) else { continue }

        try? FileManager.default.removeItem(at: shot.file)
        try? FileManager.default.moveItem(at: URL(fileURLWithPath: frame), to: shot.file)
      }
      try? FileManager.default.removeItem(atPath: stagePath)
    }
  }
}
