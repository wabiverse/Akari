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

extension Kraken
{
  /// the message bus carries reports from across the app, grouped by topic: commands, scene edits, undo, files, status and errors.
  /// any thread can post to it. subscribers are called on the main thread, and the info log keeps every report
  final class MessageBus: @unchecked Sendable
  {
    static let shared = MessageBus()

    enum Topic: String, CaseIterable
    {
      /// a command the user picked from a menu or ran with a key
      case command

      /// an undoable change to the scene
      case edit

      /// an undo or a redo
      case history

      /// a scene was opened or saved
      case file

      /// the viewport showed a status message
      case status

      /// the frame range or frame rate changed
      case timeline

      /// a request came in over the script socket
      case script

      /// usd itself raised an error or a warning
      case usd

      /// akari or labgl ran into a problem, like a shader that failed to compile
      case engine

      /// a final render started, progressed or finished
      case render
    }

    enum Level: Int, Comparable
    {
      case info
      case warning
      case error

      static func < (a: Level,
                     b: Level) -> Bool
      {
        a.rawValue < b.rawValue
      }
    }

    struct Report: Identifiable
    {
      let id: Int
      let time: Date
      let topic: Topic
      let level: Level
      let text: String
      /// the number of times this same report was posted in a row
      var count = 1
    }

    final class Subscription: @unchecked Sendable
    {
      fileprivate let id: Int
      fileprivate weak var bus: MessageBus?

      fileprivate init(id: Int,
                       bus: MessageBus)
      {
        self.id = id
        self.bus = bus
      }

      deinit
      {
        bus?.unsubscribe(id)
      }
    }

    private struct Subscriber
    {
      var topics: Set<Topic>?
      var handler: @MainActor (Report) -> Void
    }

    /// the most reports the log keeps before it drops the oldest
    static let capacity = 4000

    private let lock = NSLock()
    private var kept: [Report] = []
    private var subscribers: [Int: Subscriber] = [:]
    private var nextID = 0

    /// returns every report the log kept, oldest first
    var reports: [Report]
    {
      lock.withLock { kept }
    }

    /// returns the newest report at this level or a worse one
    func latest(atLeast level: Level = .info) -> Report?
    {
      lock.withLock { kept.last { $0.level >= level } }
    }

    /// posts a report on a topic. when it repeats the last report, the last one just counts up instead
    func post(_ topic: Topic,
              _ text: String,
              level: Level = .info)
    {
      guard !text.isEmpty else { return }

      let report: Report = lock.withLock
      {
        if var last = kept.last, last.topic == topic, last.level == level, last.text == text
        {
          last.count += 1
          kept[kept.count - 1] = last
          return last
        }

        nextID += 1
        let report = Report(id: nextID,
                            time: Date(),
                            topic: topic,
                            level: level,
                            text: text)
        kept.append(report)

        if kept.count > Self.capacity { kept.removeFirst(kept.count - Self.capacity) }
        return report
      }

      // usd and the engine print their own reports, so only the other topics get printed to the terminal here
      if topic != .usd, topic != .engine, report.count == 1
      {
        let mark = level == .error ? "error: " : level == .warning ? "warning: " : ""
        print("[kraken/\(topic.rawValue)] \(mark)\(text)")
      }

      DispatchQueue.main.async { [self] in deliver(report) }
    }

    /// calls the handler for every report on the given topics, or on all topics when there are none.
    /// it stops when the returned subscription is released
    func subscribe(_ topics: Set<Topic>? = nil,
                   _ handler: @escaping @MainActor (Report) -> Void) -> Subscription
    {
      let id = lock.withLock
      {
        nextID += 1
        subscribers[nextID] = Subscriber(topics: topics, handler: handler)
        return nextID
      }

      return Subscription(id: id, bus: self)
    }

    /// removes every report from the log
    func clear()
    {
      lock.withLock { kept.removeAll() }
    }

    fileprivate func unsubscribe(_ id: Int)
    {
      _ = lock.withLock { subscribers.removeValue(forKey: id) }
    }

    @MainActor
    private func deliver(_ report: Report)
    {
      let listening = lock.withLock { subscribers.values.filter { $0.topics?.contains(report.topic) ?? true } }

      for subscriber in listening
      {
        subscriber.handler(report)
      }
    }

    /// guesses how serious a status message is, so failures show up as errors in the log and the status bar
    static func level(of status: String) -> Level
    {
      let text = status.lowercased()
      let errors = [
        "couldn't",
        "could not",
        "can't",
        "cannot",
        "failed",
        "error",
        "unable",
      ]

      if errors.contains(where: text.hasPrefix) || text.contains(" failed") { return .error }
      if text.hasPrefix("nothing to") || text.hasPrefix("no ") { return .warning }

      return .info
    }

    // MARK: engine reports

    /// sends what akari and labgl report to the bus as well as to the terminal
    func listenToEngine()
    {
      Akari.Log.listen
      { level, text in
        let level: Level = switch level
        {
          case .info: .info
          case .warning: .warning
          case .error: .error
        }

        MessageBus.shared.post(.engine, text, level: level)
      }
    }

    // MARK: usd diagnostics

    /// sends usd errors and warnings to the bus as well as to the terminal
    func listenToUSD()
    {
      Pixar.HdAkariDiagnosticsInstall()
    }

    /// posts every usd error and warning raised since the last call
    func collectUSD()
    {
      var level: Int32 = 0

      while true
      {
        let text = String(Pixar.HdAkariDiagnosticsNext(&level))
        if text.isEmpty { break }

        post(.usd, text, level: level >= 2 ? .error : .warning)
      }
    }
  }
}
