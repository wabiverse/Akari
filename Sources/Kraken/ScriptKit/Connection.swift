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

@_exported import Foundation

/// what a failed call says
public struct KrakenError: Error, CustomStringConvertible
{
  public var operation: String
  public var message: String

  public var description: String
  {
    "\(operation): \(message)"
  }
}

/// the running kraken
public enum Kraken
{
  /// the scripts own args
  public static var arguments: [String]
  {
    Array(CommandLine.arguments.dropFirst())
  }

  /// this script file
  public static var scriptPath: String
  {
    ProcessInfo.processInfo.environment["KRAKEN_SCRIPT"] ?? CommandLine.arguments[0]
  }

  /// kraken version
  public static var version: String
  {
    (Connection.shared.call("hello") as? [String: Any])?["version"] as? String ?? ""
  }

  /// shows text in the status bar
  public static func status(_ text: String)
  {
    Connection.shared.call("status", ["text": text])
  }

  /// ctrl z and ctrl shift z
  public static func undo()
  {
    Connection.shared.call("undo")
  }

  public static func redo()
  {
    Connection.shared.call("redo")
  }

  /// seconds to wait after each edit to watch it build
  public static var pace: Double
  {
    get { Connection.shared.pace }
    set { Connection.shared.pace = max(newValue, 0) }
  }

  /// sends a raw request
  @discardableResult
  public static func call(_ operation: String,
                          _ arguments: [String: Any] = [:]) throws -> Any
  {
    try Connection.shared.request(operation, arguments)
  }
}

/// talks to kraken over its socket
final class Connection
{
  nonisolated(unsafe) static let shared = Connection()

  private var socket: Int32 = -1
  private var pending = Data()
  private var next = 0
  var pace = Double(ProcessInfo.processInfo.environment["KRAKEN_PACE"] ?? "") ?? 0
  /// reads that never wait
  private static let reads: Set = [
    "hello",
    "prims",
    "get",
    "attr.get",
    "materials",
    "variants",
    "mesh",
    "cursor",
    "stage",
    "stats",
    "passes",
  ]
  /// tells whether this runs in the swift console, which keeps going after a failed call
  private static let interactive = ProcessInfo.processInfo.environment["KRAKEN_INTERACTIVE"] == "1"

  private init()
  {
    guard let path = ProcessInfo.processInfo.environment["KRAKEN_SOCKET"]
    else
    {
      Self.fail("not connected to Kraken, run the script with `Kraken -S script.swift` or File > Run Script…")
      return
    }

    socket = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
    var address = sockaddr_un()
    address.sun_family = sa_family_t(AF_UNIX)
    let bytes = Array(path.utf8CString)
    withUnsafeMutableBytes(of: &address.sun_path)
    { raw in
      raw.copyBytes(from: bytes.prefix(raw.count).map { UInt8(bitPattern: $0) })
    }

    let connected = withUnsafePointer(to: &address)
    {
      $0.withMemoryRebound(to: sockaddr.self,
                           capacity: 1) { connect(socket, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
    }

    if connected != 0
    {
      let reason = String(cString: strerror(errno))
      close(socket)
      socket = -1
      Self.fail("couldn't reach Kraken at \(path): \(reason)")
      return
    }

    if ProcessInfo.processInfo.environment["KRAKEN_FOLLOW"] == "1" { _ = try? request("follow", ["on": true]) }
  }

  /// ends a script. in the console it traps instead, so lldb stops the cell and the session goes on
  static func die(_ message: String) -> Never
  {
    if interactive { fatalError(message) }
    report(message)
    exit(1)
  }

  /// ends a script, while the console only reports the message and goes on
  private static func fail(_ message: String)
  {
    if interactive { report(message) } else { die(message) }
  }

  private static func report(_ message: String)
  {
    let env = ProcessInfo.processInfo.environment
    // NO_COLOR always wins, otherwise a terminal or the console asking for color gets it
    let asked = env["AKARI_COLOR"] == "1"
    let terminal = isatty(STDERR_FILENO) != 0
    let colors = env["NO_COLOR"] == nil && (asked || terminal)
    let label = colors ? "\u{1B}[1;35mkraken\u{1B}[0m \u{1B}[1;31merror:\u{1B}[0m" : "[kraken] error:"
    FileHandle.standardError.write(Data("\(label) \(message)\n".utf8))
  }

  /// sends a request that ends the script if it fails. in the console it returns null instead
  @discardableResult
  func call(_ operation: String,
            _ arguments: [String: Any] = [:]) -> Any
  {
    do
    {
      return try request(operation, arguments)
    }
    catch
    {
      Self.fail("\(error)")
      return NSNull()
    }
  }

  func request(_ operation: String,
               _ arguments: [String: Any]) throws -> Any
  {
    guard socket >= 0 else { throw KrakenError(operation: operation, message: "not connected to Kraken") }
    next += 1
    let message: [String: Any] = [
      "id": next,
      "op": operation,
      "args": arguments,
    ]
    guard JSONSerialization.isValidJSONObject(message)
    else
    {
      throw KrakenError(operation: operation, message: "arguments aren't JSON: \(arguments)")
    }

    var data = try JSONSerialization.data(withJSONObject: message)
    data.append(0x0A)
    try data.withUnsafeBytes
    { raw in
      var offset = 0
      while offset < raw.count
      {
        let n = write(socket, raw.baseAddress! + offset, raw.count - offset)
        if n <= 0 { throw KrakenError(operation: operation, message: "Kraken hung up") }
        offset += n
      }
    }

    var chunk = [UInt8](repeating: 0, count: 65536)
    while true
    {
      if let newline = pending.firstIndex(of: 0x0A)
      {
        let line = pending[pending.startIndex ..< newline]
        pending = Data(pending[pending.index(after: newline)...])
        guard let reply = try JSONSerialization.jsonObject(with: line) as? [String: Any]
        else
        {
          throw KrakenError(operation: operation, message: "unreadable reply")
        }

        if reply["ok"] as? Bool == true
        {
          if pace > 0, !Self.reads.contains(operation) { usleep(useconds_t(pace * 1_000_000)) }
          return reply["result"] ?? NSNull()
        }
        throw KrakenError(operation: operation, message: reply["error"] as? String ?? "failed")
      }

      let count = read(socket, &chunk, chunk.count)
      if count <= 0 { throw KrakenError(operation: operation, message: "Kraken hung up") }
      pending.append(chunk, count: count)
    }
  }
}

extension [String: Any]
{
  func vector(_ key: String) -> Vec3
  {
    let a = (self[key] as? [Any])?.compactMap { ($0 as? Double) ?? ($0 as? Int).map(Double.init) } ?? []
    return a.count == 3 ? Vec3(a[0], a[1], a[2]) : .zero
  }
}

func json(_ v: Vec3) -> [Double]
{
  [v.x, v.y, v.z]
}
