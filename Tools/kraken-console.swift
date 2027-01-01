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

import AppKit
import Foundation

// runs swift in the console of a kraken that is already open, so that nothing has to start again between two steps.
//
//   swift Tools/kraken-console.swift [--pid 123] [--picture shot.png] [--after "a line it prints"] [script.swift | -]
//
// the script, or what comes in on standard input, runs as one cell and its names stay for the next one. a picture of
// the window is taken once the cell is done, or as soon as it prints the line given with --after. a picture with a star
// in its name is taken every time the cell prints that word and another, which goes in the place of the star, so
// --picture "shots/*.png" --after leg takes shots/walk.png when the cell prints leg walk. kraken lets a program outside
// in when it was opened with --script-socket.

struct Failure: Error, CustomStringConvertible
{
  var description: String
}

/// The line of requests to one kraken.
final class Line
{
  private let file: Int32
  private var heard = Data()

  init(path: String) throws
  {
    file = socket(AF_UNIX, SOCK_STREAM, 0)
    var address = sockaddr_un()
    address.sun_family = sa_family_t(AF_UNIX)
    let bytes = Array(path.utf8CString)
    guard bytes.count <= MemoryLayout.size(ofValue: address.sun_path) else { throw Failure(description: "\(path) is too long") }

    withUnsafeMutableBytes(of: &address.sun_path) { place in bytes.withUnsafeBytes { place.copyMemory(from: $0) } }
    let opened = withUnsafePointer(to: &address)
    {
      $0.withMemoryRebound(to: sockaddr.self,
                           capacity: 1) { connect(file, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
    }
    guard opened == 0 else { throw Failure(description: "kraken doesn't answer at \(path)") }
  }

  @discardableResult
  func call(_ op: String,
            _ args: [String: Any] = [:]) throws -> Any?
  {
    let request = try JSONSerialization.data(withJSONObject: [
      "id": 1,
      "op": op,
      "args": args,
    ]) + Data([10])
    let sent = request.withUnsafeBytes { write(file, $0.baseAddress, $0.count) }
    guard sent == request.count else { throw Failure(description: "kraken went away") }

    var buffer = [UInt8](repeating: 0, count: 65536)
    while !heard.contains(10)
    {
      let count = read(file, &buffer, buffer.count)
      guard count > 0 else { throw Failure(description: "kraken went away") }

      heard.append(contentsOf: buffer[..<count])
    }

    let end = heard.firstIndex(of: 10)!
    let reply = try JSONSerialization.jsonObject(with: heard[..<end]) as? [String: Any] ?? [:]
    heard = Data(heard[(end + 1)...])
    guard reply["ok"] as? Bool == true else { throw Failure(description: "\(op): \(reply["error"] ?? "no reason given")") }

    return reply["result"]
  }
}

/// Takes a picture of the biggest window of a program.
func picture(of process: Int32,
             to file: String) throws
{
  let all = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? []
  func size(_ window: [String: Any]) -> Double
  {
    let bounds = window[kCGWindowBounds as String] as? [String: Double] ?? [:]
    return (bounds["Width"] ?? 0) * (bounds["Height"] ?? 0)
  }

  let windows = all.filter { $0[kCGWindowOwnerPID as String] as? Int32 == process }
  guard let id = windows.max(by: { size($0) < size($1) })?[kCGWindowNumber as String] as? Int
  else
  {
    throw Failure(description: "kraken \(process) has no window")
  }

  let camera = Process()
  camera.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
  camera.arguments = [
    "-x",
    "-o",
    "-l",
    String(id),
    file,
  ]
  try camera.run()
  camera.waitUntilExit()
}

/// The krakens that are open, by the sockets they listen on.
func open() -> [Int32]
{
  let names = (try? FileManager.default.contentsOfDirectory(atPath: NSTemporaryDirectory())) ?? []
  return names.compactMap { $0.firstMatch(of: #/^kraken-(\d+)\.sock$/#).flatMap { Int32($0.1) } }.filter { kill($0, 0) == 0 }
}

var given = Array(CommandLine.arguments.dropFirst())
func take(_ name: String) -> String?
{
  guard let at = given.firstIndex(of: name), at + 1 < given.count else { return nil }

  let value = given[at + 1]
  given.removeSubrange(at ... at + 1)
  return value
}

do
{
  let process = take("--pid").flatMap { Int32($0) }
  let shot = take("--picture")
  let moment = take("--after")
  let running = open()
  guard let kraken = process ?? (running.count == 1 ? running[0] : nil)
  else
  {
    throw Failure(description: running.isEmpty ? "no kraken is open" : "several are open, pick one with --pid: \(running)")
  }

  // Takes the pictures that a star stands for, one for each name the cell has printed since the last look.
  var named: Set<String> = []
  func shootNamed(_ text: String) throws
  {
    guard let shot, let moment, shot.contains("*") else { return }

    for line in text.split(separator: "\n").dropLast(text.hasSuffix("\n") ? 0 : 1)
    {
      let words = line.split(separator: " ")
      guard words.count == 2, words[0] == moment, named.insert(String(words[1])).inserted else { continue }

      try picture(of: kraken, to: shot.replacingOccurrences(of: "*", with: words[1]))
    }
  }

  var pictured = false
  func shoot() throws
  {
    guard let shot, !pictured, !shot.contains("*") else { return }

    pictured = true
    try picture(of: kraken, to: shot)
  }

  if let script = given.first
  {
    let data = script == "-" ? FileHandle.standardInput.readDataToEndOfFile() : try Data(contentsOf: URL(fileURLWithPath: script))
    let line = try Line(path: NSTemporaryDirectory() + "kraken-\(kraken).sock")
    try line.call("console.run", ["code": String(decoding: data, as: UTF8.self)])

    var shown = 0
    while true
    {
      usleep(100_000)
      let answer = try line.call("console.read") as? [String: Any] ?? [:]
      let text = Array((answer["text"] as? String ?? "").utf8)
      if text.count > shown
      {
        FileHandle.standardOutput.write(Data(text[shown...]))
        shown = text.count
      }
      let said = String(decoding: text, as: UTF8.self)
      try shootNamed(said)
      if let moment, said.contains(moment) { try shoot() }
      if answer["done"] as? Bool == true
      {
        try shoot()
        exit(answer["failed"] as? Bool == true ? 1 : 0)
      }
    }
  }
  try shoot()
}
catch
{
  FileHandle.standardError.write(Data("\(error)\n".utf8))
  exit(1)
}
