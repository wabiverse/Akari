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
import Foundation
import HdAkari
import HydraKit
import protocol SwiftCrossUI.ObservableObject
#if os(macOS)
  import AppKit
  import UniformTypeIdentifiers
#endif
import class SwiftCrossUI.Published

extension Kraken.Layout
{
  func setShading(_ next: ViewportShading)
  {
    shading = next
    tabShading[tab] = next
    var settings = engine.settings
    settings.shading = next
    engine.settings = settings
  }

  func applyOverlays()
  {
    var settings = engine.settings
    settings.overlays = overlays
      && overlayParts.grid
      && !playsGame
    engine.settings = settings
    applyPreviewSky()
  }

  func toggleShading(_ next: ViewportShading)
  {
    setShading(shading == next && next != .solid ? .solid : next)
  }

  func open(_ next: Tab)
  {
    // The view moves with you between the tabs, as one viewport would.
    if tab == .sculpting, next != .sculpting
    {
      sculpt.flush()
      sculpt.viewport?.resumeScene()
      if let camera = sculpt.viewCamera { adoptSculptCamera(camera, upright: sculpt.upright) }
    }

    // The game only runs while its tab shows.
    if next != .game { game.stop() }
    if tab == .grooming, next != .grooming { Task { await groom.finish() } }

    let grooming = next == .grooming && tab != .grooming
    let arriving = next == .sculpting && tab != .sculpting
    let animating = next == .animation && tab != .animation
    tab = next
    setShading(tabShading[next] ?? .solid)
    if next == .modeling || next == .uvs { takeMesh { $0.enterEdit() } } else if mode == .edit { exitEdit() }
    if grooming, mode.poses { exitPose() }
    if next == .sculpting { enterSculpt() }
    if next == .animation
    {
      inspector.open(.animation)
      findCharacters()
      if animating { showKeys() }
    }
    else
    {
      keyframes.timeline?.lend(nil)
    }
    // Onion skins show only in the animation tab, where their switch is.
    if posing.isActive { posing.refresh() }
    if arriving { refreshSculptScene(takesCamera: true) }
    if grooming { openHair() }
    if next == .painting { openPainting() }
  }

  private func openPainting()
  {
    inspector.open(.painting)
    takeMesh
    { layout in
      layout.images.follow(laysOut: true)
      layout.painting.follow()
    }
  }

  /// Opens the hair of the selected mesh, or the first hair in the scene when what is selected can't grow any.
  private func openHair()
  {
    inspector.open(.groom)
    guard !groom.running, !groom.isStarting else { return }

    if let active, inspector.path == active, inspector.growsHair
    {
      Task { try? await groom.start(active) }
      return
    }

    onStage
    { [weak self] stage in
      let hair = stage.traverse().first { !$0.akari.groom.scalp.isEmpty }?.path.string
      DispatchQueue.main.async
      {
        guard let self, let hair, self.tab == .grooming, !self.groom.running, !self.groom.isStarting else { return }

        Task { try? await self.groom.start(hair) }
      }
    }
  }

  /// Shows the tracks of a scene that has a sequence, or else its keys, where the plain timeline is. A hidden timeline
  /// stays hidden, and any other editor there stays too.
  private func showKeys()
  {
    onStage
    { [weak self] stage in
      let hasTracks = Kraken.Sequencing.timelines(stage).contains
      {
        Kraken.Sequencing.timeline(stage, $0)?.tracks.isEmpty == false
      }
      DispatchQueue.main.async
      {
        guard let self, self.tab == .animation else { return }

        self.keyframes.timeline?.lend(hasTracks ? .sequence : .dopeSheet)
      }
    }
  }

  /// Lists the scene's characters and selects the first one when none is selected, so that the tab opens with clips
  /// ready to play. A change to the scene only updates the list and leaves the selection alone.
  func findCharacters(selecting: Bool = true)
  {
    onStage
    { [weak self] stage in
      let found = Kraken.Animation.roots(stage)
      let cast = Kraken.Animation.cast(stage, of: found)
      DispatchQueue.main.async
      {
        guard let self, self.tab == .animation else { return }

        self.characters = cast
        // A deleted character takes its clips with it.
        if let root = self.inspector.character?.root, !found.contains(root) { self.inspector.character = nil }
        guard selecting else { return }

        let path = self.active ?? ""
        if let first = cast.first, !found.contains(where: { path == $0 || path.hasPrefix($0 + "/") })
        {
          self.select([first])
        }
      }
    }
  }

  /// Sculpts the selected mesh in place, or the biggest mesh inside a selected character or group. With nothing
  /// selected, it opens the default prim or the biggest piece of geometry.
  func enterSculpt()
  {
    guard let path = active else { return pickSculptTarget() }
    guard path != sculpt.primPath, path != sculpt.opening else { return }
    // the character or group around the open sculpt was selected, so the sculpt stays open
    if let open = sculpt.primPath, open.hasPrefix(path + "/") { return }
    sculpt.flush()
    loadSculpt(path)
  }

  /// Selects what sculpting opens when nothing is selected and no sculpt is open, so that the tab shows a mesh ready to
  /// sculpt.
  private func pickSculptTarget()
  {
    guard sculpt.primPath == nil, sculpt.opening == nil else { return }

    takeMesh { _ in }
  }

  /// Selects the biggest mesh when nothing is selected, so that a tab that works on one opens with it, then goes on.
  /// Without any mesh, or once another tab is open, it does nothing.
  private func takeMesh(then proceed: @escaping @MainActor (Kraken.Layout) -> Void)
  {
    guard active == nil else { return proceed(self) }

    let time = hydra.currentTimeCode
    let tab = tab
    onStage
    { [weak self] stage in
      let target = Kraken.SculptUSD.defaultTarget(stage, time)
      DispatchQueue.main.async
      {
        guard let self, let target, self.tab == tab, self.active == nil, self.sculpt.opening == nil else { return }

        self.select([target])
        proceed(self)
      }
    }
  }

  /// Whether the modes work on a character's bones, which they do while one is posing or with its skeleton selected
  /// rather than one of its meshes.
  var worksOnBones: Bool
  {
    posing.isActive
      || mode.poses
      || (inspector.character != nil && !inspector.isMesh)
  }

  /// Handles Tab, which goes in and out of edit mode. With a character's bones that builds the skeleton, and Tab again
  /// goes back to the mode it came from. While weights are painted it edits the selected mesh.
  func toggleEdit()
  {
    if mode == .bones
    {
      posing.rigging.cameFromPose ? turn(to: .pose) : exitPose()
    }
    else if mode == .weights, inspector.isMesh
    {
      enterEdit()
    }
    else if worksOnBones
    {
      turn(to: .bones)
    }
    else
    {
      mode == .edit ? exitEdit() : enterEdit()
    }
  }

  /// Handles control Tab with a character's bones, which goes between object and pose mode.
  func togglePose()
  {
    mode == .pose ? exitPose() : enterPose()
  }

  /// Turns a character's bones to posing, building or weight painting, and starts posing it first when it isn't yet.
  func turn(to work: Kraken.RigSession.Work)
  {
    if work == .bones { posing.rigging.cameFromPose = mode == .pose || mode == .weights }
    guard !posing.isActive else { return posing.rigging.turn(to: work) }
    guard let character = inspector.character
    else
    {
      status = "Select a character first"
      return
    }

    if mode == .edit { exitEdit() }
    whenPosing(character) { self.posing.rigging.turn(to: work) }
  }

  /// Poses the selected character's bones. A clip picked in the animation tab opens into its avars to be shaped and is
  /// then let go of, so Tab after that poses the character from its avars. With no clip picked, it poses from the
  /// avars, and a character that is already posing carries on.
  func enterPose()
  {
    guard let character = inspector.character
    else
    {
      status = "Select a character to pose"
      return
    }

    if mode == .edit { exitEdit() }
    if posing.isActive, posing.character?.root == character.root
    {
      posing.rigging.turn(to: .pose)
      mode = .pose
      return
    }
    mode = .pose

    let picked = clipPreview.picked(on: character)
    clipPreview.clear()
    if let picked
    {
      posing.start(character, editing: picked)
    }
    else
    {
      posing.start(character)
    }
  }

  /// Handles a bone row in the outliner. It picks the bone while its character poses, or otherwise selects its
  /// skeleton, whose character Tab then poses.
  func pickBone(_ joint: String,
                of skeleton: String,
                extend: Bool)
  {
    guard let rig = posing.rig, rig.skeleton == skeleton
    else
    {
      select([skeleton])
      return
    }

    if let i = rig.names.firstIndex(of: joint) { posing.pick(i, extend: extend) }
  }

  /// Plays a usd skel clip on its character, the same way a click on its tile in the animation tab does. The character
  /// is selected so its animation tab shows the clip highlighted. The clip goes straight to the renderer without
  /// writing anything to the stage, and the timeline loops over just that clip from its first key.
  func playClip(_ path: String)
  {
    onStage
    { [self] stage in
      let owns = { (character: Kraken.Animation.Character) in character.clips.contains { $0.path == path } }
      // A clip usually sits under its skel root, but a clip in a scope beside the skel root still plays on the
      // character it drives.
      let character = Kraken.Animation.character(stage, at: path).flatMap { owns($0) ? $0 : nil }
        ?? Kraken.Animation.roots(stage).lazy.compactMap
        {
          Kraken.Animation.character(stage,
                                     at: $0)
        }.first(where: owns)

      DispatchQueue.main.async
      { [weak self] in
        guard let self else { return }
        guard let character, let clip = character.clips.first(where: { $0.path == path })
        else
        {
          self.status = "No character plays this clip"
          return
        }

        // Pose mode shows the avars, so playing a clip leaves pose mode first.
        if self.posing.isActive, self.posing.character?.root == character.root { self.posing.stop() }
        self.select([character.root])
        self.clipPreview.pick(clip, of: character)

        // The loop is the output frame range. Posing only gets it once the animation tab has opened,
        // so set it from the render job until then.
        if let job = self.posing.job ?? Kraken.ScriptServer.renderJob
        {
          job.frameStart = Int(clip.start.rounded(.down))
          job.frameEnd = Int(clip.end.rounded(.up))
        }
        guard let timeline = self.keyframes.timeline else { return }

        timeline.seek(to: Int(clip.start.rounded(.down)))
        if !timeline.isPlaying { timeline.toggle() }
      }
    }
  }

  /// Lets go of the bones. The character keeps what its avars hold.
  func exitPose()
  {
    if posing.isActive { posing.stop() }
    if mode.poses { mode = .object }
  }

  func enterEdit()
  {
    if mode.poses { exitPose() }
    guard mode != .edit else { return }
    guard let path = active
    else
    {
      status = "Select a mesh to edit"
      return
    }

    let time = hydra.currentTimeCode
    let selectMode = selectMode
    let converts = !widgets.contains { $0.path == path }
    if converts { checkpoint("Convert to Mesh") }

    onStage
    { [self] stage in
      if converts { Kraken.SceneEdit.makeMesh(stage, path, time) }
      let loaded = Self.readMesh(stage, path, time)
      let placement = Self.placement(stage, path, time)

      // A stack makes the surface something other than the cage, so the surface is dimmed while the cage is edited.
      Kraken.SceneEdit.ghost(stage, path, on: !Kraken.Modifiers.read(stage, path).isEmpty)

      DispatchQueue.main.async
      { [weak self] in
        guard let self else { return }
        guard var loaded
        else
        {
          self.status = "\(path.split(separator: "/").last ?? "") is not a mesh"
          return
        }

        loaded.mode = selectMode
        loaded.selectAll(true)
        self.mesh = loaded
        self.primsChanged()
        self.meshWorld = placement?.world ?? .identity
        self.mode = .edit
      }
    }
  }

  func exitEdit()
  {
    let path = mesh?.path
    mode = .object
    mesh = nil

    guard let path else { return }

    onStage { stage in Kraken.SceneEdit.ghost(stage, path, on: false) }
  }

  func setSelectMode(_ next: Kraken.SelectMode)
  {
    selectMode = next
    mesh?.setMode(next)
  }
}
