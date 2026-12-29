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

import Foundation
import protocol SwiftCrossUI.ObservableObject
import class SwiftCrossUI.Published

extension Kraken
{
  /// One area's change counter. Each area of the workspace watches only its own counter, so dragging an edge rebuilds
  /// the areas that the edge sizes and leaves every other area alone.
  @MainActor
  final class AreaWatch: ObservableObject
  {
    @Published var revision = 0
  }

  /// The sizes of the workspace's areas as their edges are dragged. The sizes live outside the workspace, and the
  /// workspace itself never watches them. Each size tells only the areas that it sizes that it changed, so a drag
  /// rebuilds those areas and the window lays itself out.
  @MainActor
  final class AreaSizes
  {
    let sidebar = AreaWatch()
    let assets = AreaWatch()
    let timeline = AreaWatch()
    let objects = AreaWatch()

    var sidebarWidth = Workspace.sidebarDefault
    {
      didSet { if sidebarWidth != oldValue { changed(sidebar) } }
    }

    var outlinerHeight = PrimOutliner.height
    {
      didSet { if outlinerHeight != oldValue { changed(sidebar) } }
    }

    var timelineBody = Double(TimelineView.rulerHeight)
    {
      didSet { if timelineBody != oldValue { changed(timeline) } }
    }

    var assetsHeight = Workspace.assetsDefault
    {
      didSet { if assetsHeight != oldValue { changed(assets) } }
    }

    var objectsWidth = Workspace.objectsDefault
    {
      didSet { if objectsWidth != oldValue { changed(objects) } }
    }

    /// Holds back size changes during a drag. The edge rebuilds them as it moves, and once more when it ends.
    var holding = false
    {
      didSet { if oldValue, !holding { flushHeld() } }
    }

    private var held: [AreaWatch] = []

    private func changed(_ watches: AreaWatch...)
    {
      for watch in watches
      {
        if holding
        {
          if !held.contains(where: { $0 === watch }) { held.append(watch) }
        }
        else
        {
          watch.revision += 1
        }
      }
    }

    /// The sizes as they are now, to put back with `restore`.
    func snapshot() -> [Double]
    {
      [
        sidebarWidth,
        outlinerHeight,
        timelineBody,
        assetsHeight,
        objectsWidth,
      ]
    }

    /// Puts back sizes from `snapshot`.
    func restore(_ sizes: [Double])
    {
      guard sizes.count == 5 else { return }

      sidebarWidth = sizes[0]
      outlinerHeight = sizes[1]
      timelineBody = sizes[2]
      assetsHeight = sizes[3]
      objectsWidth = sizes[4]
    }

    /// Rebuilds the areas whose sizes changed while held.
    func flushHeld()
    {
      let waiting = held
      held = []
      for watch in waiting
      {
        watch.revision += 1
      }
    }
  }
}
