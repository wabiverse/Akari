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

#if canImport(Darwin)
  @preconcurrency import Darwin
#endif

public extension Akari
{
  /// Reports from the engine. They are printed to the terminal and handed to the app when it listens.
  enum Log
  {
    public enum Level: Sendable
    {
      case info
      case warning
      case error
    }

    public typealias Listener = @Sendable (Level, String) -> Void

    /// The number of seconds before a listener hears the same report again, since some problems come back every frame.
    private static let quiet: TimeInterval = 5

    private static let lock = NSLock()
    private nonisolated(unsafe) static var listener: Listener?
    private nonisolated(unsafe) static var heard: [String: Date] = [:]

    /// Hands every report from now on to `listener`, along with what LabGL prints to the terminal.
    public static func listen(_ listener: @escaping Listener)
    {
      lock.withLock { self.listener = listener }

      #if canImport(Darwin)
        StandardError.shared.install()
      #endif
    }

    public static func info(_ area: String,
                            _ text: String)
    {
      report(.info, area, text)
    }

    public static func warning(_ area: String,
                               _ text: String)
    {
      report(.warning, area, text)
    }

    public static func error(_ area: String,
                             _ text: String)
    {
      report(.error, area, text)
    }

    private static func report(_ level: Level,
                               _ area: String,
                               _ text: String)
    {
      print("[akari/\(area)] \(text)")
      tell(level, "\(area): \(text)")
    }

    fileprivate static func tell(_ level: Level,
                                 _ text: String)
    {
      let now = Date()

      let listener: Listener? = lock.withLock
      {
        if let last = heard[text], now.timeIntervalSince(last) < quiet { return nil }

        if heard.count > 500 { heard.removeAll() }
        heard[text] = now

        return self.listener
      }

      listener?(level, text)
    }
  }
}

#if canImport(Darwin)
  /// Reads along with what C code prints to stderr, which is the only place where LabGL reports a shader that failed to
  /// compile. Every byte still goes straight to the terminal, so nothing is lost in a crash.
  private final class StandardError: @unchecked Sendable
  {
    static let shared = StandardError()

    /// The prefixes that start the lines worth reporting.
    private static let sources = [
      "LabGL",
      "labgl",
      "[labgl]",
      "lgl",
      "labfx",
      "HdAkari",
    ]

    /// The words that tell an error apart from a warning.
    private static let failures = [
      "error",
      "failed",
      "missing",
      "unavailable",
      "unknown",
      "invalid",
      "could not",
      "can't",
    ]

    private let lock = NSLock()
    private var installed = false

    /// The bytes of a line that hasn't ended yet.
    private var line: [UInt8] = []

    /// The report being read and the thread that prints it, since a compile error spans many lines.
    private var open: (text: String, thread: pthread_t)?

    func install()
    {
      let first = lock.withLock
      {
        defer { installed = true }
        return !installed
      }

      guard first,
            let stream = funopen(nil,
                                 nil,
                                 { _, bytes, count in StandardError.shared.write(bytes, count) },
                                 nil,
                                 nil)
      else { return }

      // An unbuffered stream that names the real file prints each call in one write, like stderr itself does.
      setvbuf(stream,
              nil,
              _IONBF,
              0)
      stream.pointee._file = Int16(STDERR_FILENO)

      stderr = stream
    }

    private func write(_ bytes: UnsafePointer<CChar>?,
                       _ count: Int32) -> Int32
    {
      guard let bytes, count > 0 else { return 0 }

      var written = 0
      while written < Int(count)
      {
        let wrote = Darwin.write(STDERR_FILENO, bytes + written, Int(count) - written)
        if wrote < 0, errno == EINTR { continue }
        if wrote <= 0 { break }

        written += wrote
      }

      let finished = lock.withLock { read(UnsafeRawBufferPointer(start: bytes, count: Int(count))) }
      for text in finished
      {
        send(text)
      }

      return count
    }

    /// Splits the bytes into lines and returns the reports that they finish.
    private func read(_ bytes: UnsafeRawBufferPointer) -> [String]
    {
      var finished: [String] = []

      for byte in bytes
      {
        guard byte == UInt8(ascii: "\n")
        else
        {
          line.append(byte)
          continue
        }

        if let text = end(String(decoding: line, as: UTF8.self)) { finished.append(text) }
        line.removeAll(keepingCapacity: true)
      }

      return finished
    }

    /// Adds a whole line to the open report or starts a new one, and returns the report that closed.
    private func end(_ line: String) -> String?
    {
      let text = Self.report(in: line)

      if text == nil, let open, pthread_equal(open.thread, pthread_self()) != 0, open.text.contains(" error: ")
      {
        self.open?.text += "\n" + line
        return nil
      }

      let closed = open?.text
      open = text.map { ($0, pthread_self()) }

      // Nothing says when a report ends, so it closes once its thread has had time to print the rest.
      if let text
      {
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.05) { self.close(text) }
      }

      return closed
    }

    private func close(_ start: String)
    {
      let text: String? = lock.withLock
      {
        guard let open, open.text.hasPrefix(start) else { return nil }

        self.open = nil
        return open.text
      }

      if let text { send(text) }
    }

    /// Returns the part of a line worth reporting, or nil for other output and for the note that shaders are being
    /// precompiled.
    private static func report(in line: String) -> String?
    {
      guard let note = line.range(of: "shader cache out of date")
      else { return sources.contains(where: line.hasPrefix) ? line : nil }

      // The note stays open while shaders compile, so an error can land on the same line.
      let rest = line[note.upperBound...]
      return rest.range(of: "LabGL: ").map { String(rest[$0.lowerBound...]) }
    }

    private func send(_ text: String)
    {
      let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
      let first = text.prefix { $0 != "\n" }.lowercased()

      Akari.Log.tell(Self.failures.contains(where: first.contains) ? .error : .warning, text)
    }
  }
#endif
