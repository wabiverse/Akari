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

public extension Kraken
{
  /// A tab along the top of the window.
  enum Tab: String, CaseIterable, Sendable
  {
    case layout = "Layout"
    case assets = "Assets"
    case modeling = "Modeling"
    case shading = "Shading"
    case sculpting = "Sculpting"
    case uvs = "UV Editing"
    case painting = "Texture Paint"
    case grooming = "Strands"
    case animation = "Animation"
    case game = "Game"
  }

  /// An editor that the area under the viewport can show. The console and the script editor need the swift toolchain.
  enum Editor: String, CaseIterable, Sendable
  {
    case ruler
    case dopeSheet
    case splines
    case sequence
    case console
    case script
  }

  /// Opens a tab, as clicking it does.
  static func open(_ tab: Tab)
  {
    Connection.shared.call("tab", ["tab": tab.rawValue])
  }

  /// Shows an editor under the viewport with room for it, as its toggle does.
  static func show(_ editor: Editor)
  {
    Connection.shared.call("editor", ["editor": editor.rawValue])
  }

  /// The names of the actions in the undo history, newest first.
  struct History: Sendable
  {
    /// What undo steps back through.
    public var done: [String]
    /// What redo steps forward through.
    public var undone: [String]
  }

  /// The undo history, once every edit waiting to land has landed.
  static var history: History
  {
    let chains = Connection.shared.call("history") as? [String: Any] ?? [:]
    return History(done: chains["done"] as? [String] ?? [],
                   undone: chains["undone"] as? [String] ?? [])
  }

  /// How serious a report in the log is.
  enum Level: String, Comparable, Sendable
  {
    case info
    case warning
    case error

    public static func < (a: Level,
                          b: Level) -> Bool
    {
      let order: [Level] = [.info, .warning, .error]
      return order.firstIndex(of: a)! < order.firstIndex(of: b)!
    }
  }

  /// A report in the log, which counts repeats of the same text instead of listing them again.
  struct Report: Sendable
  {
    public var topic: String
    public var level: Level
    public var text: String
    public var count: Int
  }

  /// The newest reports in the log, oldest first, keeping only those at a given level or worse.
  static func log(_ level: Level = .info,
                  last count: Int = 50) -> [Report]
  {
    let reports = Connection.shared.call("log", [
      "level": level.rawValue,
      "count": count,
    ]) as? [[String: Any]] ?? []
    return reports.map
    {
      Report(topic: $0["topic"] as? String ?? "",
             level: Level(rawValue: $0["level"] as? String ?? "") ?? .info,
             text: $0["text"] as? String ?? "",
             count: Int(number($0["count"])))
    }
  }

  /// Runs the steps in order, such as opening the tab and the editor a script wants.
  static func workspace(@StepBuilder _ steps: () -> [Step])
  {
    for step in steps()
    {
      step.run()
    }
  }
}

/// Opens a tab.
public func Tab(_ tab: Kraken.Tab) -> Step
{
  Step { Kraken.open(tab) }
}

/// Shows an editor under the viewport.
public func Editor(_ editor: Kraken.Editor) -> Step
{
  Step { Kraken.show(editor) }
}

/// Sets the timeline's frame range, and its rate when one is given.
public func Frames(_ frames: ClosedRange<Int>,
                   fps: Double? = nil) -> Step
{
  Step
  {
    timeline.frames = frames
    if let fps { timeline.fps = fps }
  }
}

/// Moves the playhead to a frame, and plays from there with play.
public func Playhead(_ frame: Double,
                     play: Bool = false) -> Step
{
  Step
  {
    if play { timeline.play(from: frame) }
    else
    {
      timeline.pause()
      timeline.frame = frame
    }
  }
}
