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
import SwiftCrossUI

extension Kraken
{
  /// The timeline's view of playback. Only the play state is published, so playing doesn't rebuild the view tree.
  @MainActor
  final class Timeline: ObservableObject
  {
    @Published var isPlaying = false
    @Published var isReversed = false
    /// The editor that the area under the viewport shows.
    enum Editor: String, CaseIterable
    {
      case ruler
      case dopeSheet
      case splines
      case sequence
      case console
      case script

      /// The editors this platform can show, since the console and scripts need the swift toolchain.
      static var available: [Editor]
      {
        allCases.filter { ($0 != .console && $0 != .script) || SwiftConsole.isAvailable }
      }
    }

    @Published var editor = Editor.ruler

    /// Shows an editor under the viewport with room for it, the way its toggle does. The workspace sets it.
    var reveal: (Editor) -> Void = { _ in }

    /// Shows an editor in place of the plain timeline while the animation tab is open, and nil gives the timeline back.
    /// Nothing else that the area shows is touched. The workspace sets it.
    var lend: (Editor?) -> Void = { _ in }

    /// The editor that stands in for the timeline, with the area's height before it and with it.
    var lent: (editor: Editor, before: Double, after: Double)?

    var showsDopeSheet: Bool
    {
      editor == .dopeSheet
    }

    var showsSplineEditor: Bool
    {
      editor == .splines
    }

    /// Called on every frame change, with whether playback is running.
    var onFrame: ((Bool) -> Void)?
    private var lastFrame = Double.nan

    let playback: Akari.Playback

    private var poll: Task<Void, Never>?

    init(playback: Akari.Playback)
    {
      self.playback = playback
      refresh()
      poll = Task
      { [weak self] in
        while !Task.isCancelled
        {
          try? await Task.sleep(for: .milliseconds(50))
          self?.refresh()
        }
      }
    }

    var frame: Int
    {
      Int(playback.frame.rounded(.down))
    }

    func refresh()
    {
      let playing = playback.isPlaying
      if playing != isPlaying
      {
        isPlaying = playing
        lastFrame = .nan
      }
      let reversed = playback.isReversed
      if reversed != isReversed { isReversed = reversed }
      // A seek is only announced once the viewport shows it, since whatever follows the frame reads it from there.
      let now = playback.shownFrame
      if now != lastFrame
      {
        lastFrame = now
        onFrame?(playing)
      }
    }

    private var landing: Task<Void, Never>?

    /// Watches closely for a seek to land, so a pose follows the pointer while it scrubs.
    private func land()
    {
      refresh()
      guard landing == nil else { return }

      landing = Task
      { [weak self] in
        for _ in 0 ..< 60
        {
          try? await Task.sleep(for: .milliseconds(8))
          guard let self else { return }

          let seeking = playback.isSeeking
          refresh()
          if !seeking { break }
        }
        self?.landing = nil
      }
    }

    func toggle(reverse: Bool = false)
    {
      playback.toggle(reverse: reverse)
      refresh()
    }

    func seek(to frame: Int)
    {
      playback.seek(to: Double(frame))
      land()
    }

    func step(by frames: Int)
    {
      playback.step(by: frames)
      land()
    }

    func jump(toEnd: Bool)
    {
      playback.jump(toEnd: toEnd)
      land()
    }
  }
}
