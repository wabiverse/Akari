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
import Testing

struct Failure: Error, CustomStringConvertible
{
  var description: String

  init(_ description: String)
  {
    self.description = description
  }
}

/// Talks to Kraken over its script socket, a line of json each way.
final class Socket
{
  private var handle: Int32 = -1
  private var pending = Data()
  private var next = 0

  init?(path: String)
  {
    handle = socket(AF_UNIX, SOCK_STREAM, 0)
    var address = sockaddr_un()
    address.sun_family = sa_family_t(AF_UNIX)
    let bytes = Array(path.utf8CString)
    withUnsafeMutableBytes(of: &address.sun_path)
    {
      $0.copyBytes(from: bytes.prefix($0.count).map { UInt8(bitPattern: $0) })
    }
    let connected = withUnsafePointer(to: &address)
    {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1)
      {
        connect(handle, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
      }
    }
    guard connected == 0
    else
    {
      close(handle)
      return nil
    }

    // an answer that never comes fails the test instead of hanging the run
    var limit = timeval(tv_sec: 120, tv_usec: 0)
    setsockopt(handle,
               SOL_SOCKET,
               SO_RCVTIMEO,
               &limit,
               socklen_t(MemoryLayout<timeval>.size))
  }

  deinit
  {
    if handle >= 0 { close(handle) }
  }

  @discardableResult
  func call(_ op: String,
            _ args: [String: Any] = [:]) throws -> Any
  {
    next += 1
    let id = next
    var line = try JSONSerialization.data(withJSONObject: [
      "id": id,
      "op": op,
      "args": args,
    ])
    line.append(0x0A)
    _ = line.withUnsafeBytes { write(handle, $0.baseAddress, $0.count) }

    while true
    {
      if let end = pending.firstIndex(of: 0x0A)
      {
        let reply = Data(pending[pending.startIndex ..< end])
        pending.removeSubrange(pending.startIndex ... end)
        guard let object = try? JSONSerialization.jsonObject(with: reply) as? [String: Any],
              object["id"] as? Int == id else { continue }
        guard object["ok"] as? Bool == true else { throw Failure("\(op) failed: \(object["error"] ?? "no reason given")") }

        return object["result"] ?? NSNull()
      }

      var buffer = [UInt8](repeating: 0, count: 65536)
      let count = read(handle, &buffer, buffer.count)
      guard count > 0 else { throw Failure("kraken stopped answering \(op)") }

      pending.append(contentsOf: buffer[0 ..< count])
    }
  }
}

/// The built Kraken with a home of its own, worked through its window. Every click and drag goes in as mouse events, the
/// way AppKit gets them from a mouse, from a pointer of its own so that the real one stays yours.
final class KrakenApp
{
  private let process = Process()
  let home: URL
  /// The copy of the scene that this app has open, which saving writes to.
  let stage: URL
  private let socket: Socket
  /// The window that is looked at and worked in, by its title, or nil for the workspace.
  var window: String?

  /// The program inside the app that make dev built, or inside the app KRAKEN_APP names.
  static var binary: URL
  {
    app.appendingPathComponent("Contents/MacOS/Kraken")
  }

  private static var app: URL
  {
    if let given = ProcessInfo.processInfo.environment["KRAKEN_APP"] { return URL(fileURLWithPath: given) }

    var root = URL(fileURLWithPath: #filePath)
    for _ in 0 ..< 5
    {
      root.deleteLastPathComponent()
    }
    return root.appendingPathComponent(".build/bundler/apps/Kraken/Kraken.app")
  }

  /// Opens a scene in a home of its own, or in one that an app before it left.
  init(scene: String,
       in left: URL? = nil) throws
  {
    guard FileManager.default.isExecutableFile(atPath: Self.binary.path)
    else { throw Failure("no Kraken at \(Self.binary.path), build it with make dev") }
    guard let source = Bundle.module.url(forResource: scene,
                                         withExtension: "usda",
                                         subdirectory: "Scenes")
    else { throw Failure("no scene \(scene)") }

    home = left ?? FileManager.default.temporaryDirectory.appendingPathComponent("kraken-ui-\(UUID().uuidString.prefix(8))")
    try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    stage = home.appendingPathComponent(source.lastPathComponent)
    try? FileManager.default.removeItem(at: stage)
    try FileManager.default.copyItem(at: source, to: stage)

    // the files that the scene refers to go along with it
    let text = try String(contentsOf: source, encoding: .utf8)
    for file in try FileManager.default.contentsOfDirectory(at: source.deletingLastPathComponent(),
                                                            includingPropertiesForKeys: nil)
      where text.contains("@\(file.lastPathComponent)@")
    {
      try FileManager.default.copyItem(at: file, to: home.appendingPathComponent(file.lastPathComponent))
    }

    // a script with the scene's name beside it is the scene's game
    if let script = Bundle.module.url(forResource: scene,
                                      withExtension: "swift",
                                      subdirectory: "Scenes")
    {
      try FileManager.default.copyItem(at: script, to: home.appendingPathComponent(script.lastPathComponent))
    }

    process.executableURL = Self.binary
    process.arguments = [
      "--no-focus",
      "--script-socket",
      "--usd",
      stage.path,
    ]
    var environment = ProcessInfo.processInfo.environment
    environment["CFFIXED_USER_HOME"] = home.path
    process.environment = environment
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    try process.run()

    let path = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("kraken-\(process.processIdentifier).sock").path
    let end = Date().addingTimeInterval(60)
    var found: Socket?
    while found == nil, Date() < end, process.isRunning
    {
      if let open = Socket(path: path), (try? open.call("ui.where")) != nil { found = open } else { Thread.sleep(forTimeInterval: 0.25) }
    }
    guard let found
    else
    {
      Self.stop(process)
      throw Failure("kraken never opened its window")
    }

    socket = found
  }

  /// Quits the app this started, and takes its home away unless another app goes on in it.
  func quit(leavingHome: Bool = false)
  {
    Self.stop(process)
    if !leavingHome { try? FileManager.default.removeItem(at: home) }
  }

  /// Asks an app to quit, and ends it when it is stuck, since a stuck app never gets to the request.
  private static func stop(_ process: Process)
  {
    process.terminate()
    let end = Date().addingTimeInterval(15)
    while process.isRunning, Date() < end
    {
      Thread.sleep(forTimeInterval: 0.05)
    }
    guard process.isRunning else { return }

    keepStack(of: process)
    kill(process.processIdentifier, SIGKILL)
    process.waitUntilExit()
    Issue.record("kraken was stuck and never quit")
  }

  /// Writes what a stuck app is doing to the folder that KRAKEN_PICTURES names.
  private static func keepStack(of process: Process)
  {
    guard let folder = ProcessInfo.processInfo.environment["KRAKEN_PICTURES"] else { return }

    let file = URL(fileURLWithPath: folder).appendingPathComponent("stuck-\(process.processIdentifier).txt")
    let sample = Process()
    sample.executableURL = URL(fileURLWithPath: "/usr/bin/sample")
    sample.arguments = [
      "\(process.processIdentifier)",
      "2",
      "-file",
      file.path,
    ]
    sample.standardOutput = FileHandle.nullDevice
    sample.standardError = FileHandle.nullDevice
    guard (try? sample.run()) != nil else { return }

    let end = Date().addingTimeInterval(60)
    while sample.isRunning, Date() < end
    {
      Thread.sleep(forTimeInterval: 0.1)
    }
    if sample.isRunning { kill(sample.processIdentifier, SIGKILL) }
  }

  @discardableResult
  func call(_ op: String,
            _ args: [String: Any] = [:]) throws -> Any
  {
    try socket.call(op, args)
  }

  func info(_ op: String,
            _ args: [String: Any] = [:]) throws -> [String: Any]
  {
    try call(op, args) as? [String: Any] ?? [:]
  }

  // MARK: finding things

  struct Places
  {
    var all: [String: Any]
    var corner: CGPoint

    /// Turns a frame on the screen into one from the top left of the window.
    func frame(_ numbers: Any?) -> CGRect?
    {
      guard let n = numbers as? [Double], n.count >= 4 else { return nil }

      return CGRect(x: n[0] - corner.x,
                    y: n[1] - corner.y,
                    width: n[2],
                    height: n[3])
    }

    func point(_ numbers: Any?) -> CGPoint?
    {
      guard let n = numbers as? [Double], n.count >= 2 else { return nil }

      return CGPoint(x: n[0] - corner.x, y: n[1] - corner.y)
    }
  }

  func places() throws -> Places
  {
    let all = try info("ui.where", window.map { ["window": $0] } ?? [:])
    let corner = all["content"] as? [Double] ?? [0, 0]
    return Places(all: all, corner: CGPoint(x: corner[0], y: corner[1]))
  }

  /// Where a line of text shows, which is how a button or a menu's option is found.
  func label(_ text: String,
             in area: CGRect? = nil) throws -> CGRect?
  {
    let places = try places()
    let labels = places.all["labels"] as? [[String: Any]] ?? []
    return labels.filter { $0["text"] as? String == text }
      .compactMap { places.frame($0["frame"]) }
      .last { area?.contains(CGPoint(x: $0.midX, y: $0.midY)) ?? true }
  }

  /// Where a button that is only a picture shows, by the name its tooltip gives, in an area when one is given.
  func tip(_ name: String,
           in area: CGRect? = nil) throws -> CGRect?
  {
    let places = try places()
    let tips = places.all["tips"] as? [[String: Any]] ?? []
    return tips.lazy.filter { $0["name"] as? String == name }
      .compactMap { places.frame($0["frame"]) }
      .first { area?.contains(CGPoint(x: $0.midX, y: $0.midY)) ?? true }
  }

  func slider(_ name: String) throws -> (frame: CGRect, range: ClosedRange<Double>)?
  {
    let places = try places()
    guard let numbers = (places.all["sliders"] as? [String: Any])?[name] as? [Double],
          numbers.count >= 6,
          let frame = places.frame(numbers) else { return nil }

    return (frame, numbers[4] ... numbers[5])
  }

  /// the diamond that keys the value in `frame`, which is the nearest one to its right on the same line
  func mark(beside frame: CGRect) throws -> CGRect?
  {
    let places = try places()
    let marks = places.all["marks"] as? [[Double]] ?? []
    return marks.compactMap { places.frame($0) }
      .filter { $0.midX > frame.maxX && $0.minY < frame.midY && $0.maxY > frame.midY }
      .min { $0.minX < $1.minX }
  }

  /// The frame of an area of the window by what it shows, such as the viewport.
  func area(_ kind: String) throws -> CGRect
  {
    let areas = try call("ui.areas") as? [[String: Any]] ?? []
    guard let numbers = areas.first(where: { ($0["kind"] as? String)?.localizedCaseInsensitiveContains(kind) == true })?["frame"] as? [Double]
    else { throw Failure("no \(kind) among \(areas.map { $0["kind"] ?? "" })") }

    return CGRect(x: numbers[0],
                  y: numbers[1],
                  width: numbers[2],
                  height: numbers[3])
  }

  /// Where the middle of a prim shows once the view has stopped moving, which is where to click it.
  func place(of prim: String) throws -> CGPoint
  {
    var last = try projected(prim)
    let steady = try wait(6)
    {
      self.pause(0.2)
      let now = try self.projected(prim)
      defer { last = now }
      return hypot(now.x - last.x, now.y - last.y) < 0.5 ? now : nil
    }

    guard let steady else { throw Failure("the view never stopped moving") }

    return steady
  }

  private func projected(_ prim: String) throws -> CGPoint
  {
    let shown = try info("ui.project", ["path": prim])["at"]
    guard let point = try places().point(shown) else { throw Failure("\(prim) isn't in view") }

    return point
  }

  /// Whether a window with this title is open.
  func isOpen(_ title: String) -> Bool
  {
    (try? call("ui.where", ["window": title])) != nil
  }

  /// What the window shows now, with its points counted from the window's top left corner.
  func picture() throws -> Picture
  {
    try Picture(of: process.processIdentifier, titled: window)
  }

  /// Where a prim shows in a picture of the window.
  func pictured(_ prim: String) throws -> CGPoint
  {
    try pictured(place(of: prim))
  }

  /// Where a point of the window shows in a picture of it.
  func pictured(_ point: CGPoint) throws -> CGPoint
  {
    let places = try places()
    guard let window = places.all["window"] as? [Double], window.count >= 2 else { throw Failure("no window") }

    return CGPoint(x: point.x + places.corner.x - window[0], y: point.y + places.corner.y - window[1])
  }

  // MARK: the hand

  /// Moves or presses the pointer in the window that is worked in.
  private func hand(_ what: [String: Any]) throws
  {
    var what = what
    what["window"] = window
    try call("ui.hand", what)
  }

  func move(to point: CGPoint,
            seconds: Double = 0.15) throws
  {
    try hand([
      "do": "move",
      "to": [
        point.x,
        point.y,
      ],
      "seconds": seconds,
    ])
  }

  func click(_ point: CGPoint,
             times: Int = 1,
             holding keys: [String] = []) throws
  {
    try move(to: point)
    try hand([
      "do": "hold",
      "keys": keys,
    ])
    try hand([
      "do": "click",
      "count": times,
    ])
    // a click that closed the window leaves nothing to let go of
    if !keys.isEmpty
    {
      try hand([
        "do": "hold",
        "keys": [String](),
      ])
    }
    pause(0.15)
  }

  /// Presses a key by what it types and its number on the keyboard, with others held.
  func key(_ characters: String,
           _ code: Int,
           holding keys: [String] = []) throws
  {
    try hand([
      "do": "hold",
      "keys": keys,
    ])
    try hand([
      "do": "key",
      "characters": characters,
      "code": code,
    ])
    try hand([
      "do": "hold",
      "keys": [String](),
    ])
  }

  /// Presses at one point, drags to another and lets go, or keeps holding.
  func drag(from: CGPoint,
            to: CGPoint,
            seconds: Double = 0.4,
            letGo: Bool = true) throws
  {
    try move(to: from)
    try hand(["do": "down"])
    pause(0.05)
    try move(to: to, seconds: seconds)
    if letGo { try release() }
  }

  func release() throws
  {
    try hand(["do": "up"])
    pause(0.1)
  }

  /// Rests on a line of text, which opens the menu inside a menu.
  func hover(_ text: String) throws
  {
    guard let frame = try wait(for: { try self.label(text) }) else { throw missing("\"\(text)\"") }

    try move(to: CGPoint(x: frame.midX, y: frame.midY))
    pause(0.4)
  }

  /// Clicks a button or a menu's option by its words, scrolling its panel until it shows.
  func press(_ text: String,
             in area: CGRect? = nil) throws
  {
    if try label(text, in: area) == nil { _ = try? call("ui.reveal", ["label": text]) }
    guard let frame = try wait(for: { try self.label(text, in: area) }) else { throw missing("\"\(text)\"") }

    try click(CGPoint(x: frame.midX, y: frame.midY))
  }

  /// Opens a properties tab, or presses another button that is only a picture, by its name.
  func open(tab name: String,
            in area: CGRect? = nil) throws
  {
    guard let frame = try wait(for: {
      try self.tip(name,
                   in: area)
    }) else { throw missing("\(name) button") }

    try click(CGPoint(x: frame.midX, y: frame.midY))
  }

  /// Picks an option from the menu in a row of a panel.
  func choose(_ option: String,
              of row: String) throws
  {
    _ = try? call("ui.reveal", ["label": row])
    guard let title = try wait(for: { try self.label(row) }) else { throw missing("\"\(row)\"") }

    try click(CGPoint(x: title.maxX + 60, y: title.midY))
    try press(option)
  }

  /// Drags a slider's handle by a part of its width.
  func slide(_ name: String,
             by part: Double) throws
  {
    if try slider(name) == nil { _ = try? call("ui.reveal", ["slider": name]) }
    guard let (frame, _) = try wait(for: { try self.slider(name) }) else { throw missing("slider \(name)") }

    let middle = CGPoint(x: frame.midX, y: frame.midY)
    try drag(from: middle, to: CGPoint(x: middle.x + frame.width * part, y: middle.y))
  }

  /// Says what isn't showing and how large the window is, since a small screen cuts panels off, and keeps a picture of
  /// the window in the folder that KRAKEN_PICTURES names.
  func missing(_ what: String) -> Failure
  {
    let frame = (try? places())?.all["window"] as? [Double] ?? []
    let size = frame.count >= 4 ? "\(Int(frame[2])) by \(Int(frame[3]))" : "unknown size"

    if let folder = ProcessInfo.processInfo.environment["KRAKEN_PICTURES"]
    {
      let name = what.filter { $0.isLetter || $0.isNumber }
      let file = URL(fileURLWithPath: folder).appendingPathComponent("\(name)-\(process.processIdentifier).png")
      try? picture().write(to: file)
    }
    return Failure("no \(what) is showing in a window of \(size)")
  }

  // MARK: waiting

  func pause(_ seconds: Double)
  {
    Thread.sleep(forTimeInterval: seconds)
  }

  /// Asks until something is found or the time is up. An app that is slow to answer is still asked a few times, because
  /// one answer can take longer than the whole wait while other apps start beside it.
  func wait<T>(_ seconds: Double = 4,
               for test: () throws -> T?) throws -> T?
  {
    let end = Date().addingTimeInterval(seconds)
    var asked = 0
    while true
    {
      if let found = try test() { return found }

      asked += 1
      guard Date() < end || asked < 5 else { return nil }

      pause(0.1)
    }
  }

  func until(_ seconds: Double = 4,
             _ test: () throws -> Bool) throws -> Bool
  {
    try wait(seconds) { try test() ? true : nil } ?? false
  }
}
