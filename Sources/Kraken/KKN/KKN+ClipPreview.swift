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
import protocol SwiftCrossUI.ObservableObject
import class SwiftCrossUI.Published

extension Kraken
{
  /// The clip picked in the animation tab, played on its character straight to the renderer, the way a running game
  /// poses its rigs. Nothing is written to the stage, so picking another clip costs one pose and not a rebuild of the
  /// character. Writing the clip into the scene on every pick made hydra work out the skeleton again from the stage and
  /// skin the whole mesh afresh, which caused the long wait between clips.
  @MainActor
  final class ClipPreview: ObservableObject
  {
    weak var layout: Layout?

    /// The picked clip, lit blue in the clips panel. Tab opens it into the avars to be shaped.
    @Published private(set) var clip: Animation.Clip?
    /// The character the clip plays on.
    @Published private(set) var character: Animation.Character?

    /// Whether the character's hair and cloth swing as the clip plays, the way they do in a game.
    @Published var swings = true
    {
      didSet { show() }
    }

    private let swing = Posing.ClipSwing()
    private var rig: Posing.Rig?
    private var pending = false
    private var again = false

    /// Returns whether `clip` is the one picked.
    func isPicked(_ clip: Animation.Clip) -> Bool
    {
      self.clip?.path == clip.path
    }

    /// Returns the clip picked on a character, or nil when it has none picked.
    func picked(on character: Animation.Character) -> Animation.Clip?
    {
      self.character?.root == character.root ? clip : nil
    }

    /// Picks a clip to play on its character, reading its rig once for every frame after.
    func pick(_ clip: Animation.Clip,
              of character: Animation.Character)
    {
      guard let layout else { return }

      let before = rig.flatMap { $0.root == character.root ? nil : $0 }
      let same = rig?.root == character.root
      self.clip = clip
      self.character = character
      guard !same
      else
      {
        show()
        return
      }

      rig = nil
      layout.onStage
      { [weak self] stage in
        if let before { Posing.release(before) }
        let rig = Posing.rig(stage, character: character)
        DispatchQueue.main.async
        {
          guard let self, self.character?.root == character.root else { return }

          self.rig = rig
          self.show()
        }
      }
    }

    /// Lets go of the clip, so the character shows what the stage holds for it again.
    func clear()
    {
      let rig = rig
      clip = nil
      character = nil
      self.rig = nil
      guard let rig, let layout else { return }

      layout.onStage { _ in Posing.release(rig) }
    }

    /// Picks the clip that the selected character already plays, so that its hair and cloth swing with it too.
    func adopt()
    {
      guard clip == nil,
            swings,
            let layout,
            !layout.posing.isActive,
            let character = layout.inspector.character,
            !character.chains.isEmpty,
            let bound = character.clips.first(where: { $0.path == character.bound })
      else { return }

      pick(bound, of: character)
    }

    /// Poses the character as the picked clip holds it at the playhead, a frame at a time while it plays.
    func show()
    {
      guard let clip, let rig, let layout else { return }
      guard !pending
      else
      {
        again = true
        return
      }

      pending = true
      let time = layout.hydra.currentTimeCode
      let playing = layout.keyframes.timeline?.isPlaying == true
      let swing = swings ? swing : nil
      layout.onStage
      { [weak self] stage in
        let prim = stage.GetPrimAtPath(Sdf.Path(clip.path))
        if prim.isValid
        {
          let jointToParent = swing?.pose(stage,
                                          prim,
                                          rig: rig,
                                          at: time,
                                          playing: playing)
            ?? Posing.pose(prim,
                           rig: rig,
                           time: time)
          Posing.live(rig,
                      jointToSkeleton: Posing.forward(rig, jointToParent))
        }
        DispatchQueue.main.async
        {
          guard let self else { return }

          self.pending = false
          if self.again
          {
            self.again = false
            self.show()
          }
        }
      }
    }
  }
}
