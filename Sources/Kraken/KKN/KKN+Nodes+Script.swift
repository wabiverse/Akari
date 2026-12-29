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

import CryptoKit
import Foundation

extension Kraken.Nodes
{
  /// Nodes written in Swift. The code runs once for every point, compiled to native code and spread over the cores, and
  /// its input and output lines become the node's sockets.
  enum Script
  {
    static let design = "geo.swift"

    /// What a new node starts with.
    static let starter = """
      @Input(0 ... 1) var height = 0.1
      @Input(0 ... 20) var ripples = 6.0

      let wave = sin(length(position) * ripples - seconds * 4)
      position += normal * wave * height
      """

    /// One socket line of the code.
    private struct Line
    {
      var isInput: Bool
      var socket: Socket
    }

    /// The code taken apart: its sockets, and what runs for every point.
    private struct Reading
    {
      var lines: [Line] = []
      /// The code with the socket lines left blank, so that the compiler counts lines the way the editor does.
      var body = ""
    }

    // MARK: sockets

    static func sockets(_ code: String) -> (inputs: [Socket], outputs: [Socket])
    {
      let lines = read(code).lines
      return ([.geometry()] + lines.filter(\.isInput).map(\.socket),
              [.geometry()] + lines.filter { !$0.isInput }.map(\.socket))
    }

    /// Whether the code reads the time, which means it has to run again on every frame.
    static func followsTime(_ code: String?) -> Bool
    {
      code?.contains(/\b(seconds|frame)\b/) ?? false
    }

    /// Whether a line of the code makes a socket.
    static func isSocket(_ line: String) -> Bool
    {
      self.line(line[...]) != nil
    }

    private static func read(_ code: String) -> Reading
    {
      var out = Reading()
      var body: [Substring] = []

      for text in code.split(separator: "\n", omittingEmptySubsequences: false)
      {
        if let line = line(text)
        {
          out.lines.append(line)
          body.append("")
        }
        else { body.append(text) }
      }
      out.body = body.joined(separator: "\n")
      return out
    }

    /// Reads a line such as `@Input(0 ... 1) var height = 0.1`.
    private static func line(_ text: Substring) -> Line?
    {
      let shape = /^\s*@(Input|Output)(?:\(\s*(-?[\d.]+)\s*\.\.\.\s*(-?[\d.]+)\s*\))?\s+var\s+(\w+)\s*=\s*(.+?)\s*$/
      guard let match = text.wholeMatch(of: shape) else { return nil }

      let name = String(match.output.4)
      let start = String(match.output.5)
      let low = match.output.2.flatMap { Double($0) }
      let high = match.output.3.flatMap { Double($0) }
      let range = low.flatMap { low in high.flatMap { low < $0 ? low ... $0 : nil } }
      let title = title(name)

      let socket: Socket = if start == "true" || start == "false"
      {
        .flag(name, title, start == "true")
      }
      else if start.hasPrefix("Vec3(")
      {
        .vector(name, title, vector(start))
      }
      else
      {
        .number(name,
                title,
                Double(start) ?? 0,
                in: range)
      }
      return Line(isInput: match.output.1 == "Input", socket: socket)
    }

    private static func vector(_ text: String) -> SIMD3<Double>
    {
      let numbers = text.matches(of: /-?\d+\.?\d*/).dropFirst().compactMap { Double($0.output) }
      return numbers.count == 3 ? SIMD3(numbers[0], numbers[1], numbers[2]) : SIMD3(repeating: numbers.first ?? 0)
    }

    /// Spells a name like `noiseScale` as `Noise Scale`.
    private static func title(_ name: String) -> String
    {
      let spaced = name.replacing(/([a-z0-9])([A-Z])/) { "\($0.output.1) \($0.output.2)" }
      return spaced.prefix(1).uppercased() + spaced.dropFirst()
    }

    // MARK: running

    /// What the compiled code looks like from here.
    fileprivate typealias Entry = @convention(c) (_ start: Int,
                                                  _ end: Int,
                                                  _ count: Int,
                                                  _ seconds: Float,
                                                  _ frame: Float,
                                                  _ columns: UnsafePointer<UnsafeMutableRawPointer>,
                                                  _ strides: UnsafePointer<Int>) -> Void

    static func run(_ code: String,
                    _ call: Call) throws -> [Value]
    {
      let entry = try Compiler.shared.entry(for: code, waits: call.moment.waits)
      let lines = read(code).lines
      var shape = call.shape()
      let points = shape.points

      let columns = Columns()
      let positions = columns.add(points.positions)
      columns.add(shape.attributes.vectors["normal"] ?? points.normals)
      let colors = columns.add(shape.attributes.vectors["color"] ?? [SIMD3<Float>](repeating: SIMD3(1, 1, 1),
                                                                                   count: points.count))
      let made = lines.map
      { line in
        line.isInput ? columns.add(call.inputs[line.socket.name], line.socket, points)
          : columns.addOutput(line.socket, points.count)
      }

      columns.run(entry, points.count, call.moment)

      shape.mesh.points = columns.vectors(positions)
      if shape.attributes.vectors["color"] != nil || code.contains(/\bcolor\b/)
      {
        shape.attributes.vectors["color"] = columns.vectors(colors)
      }

      let results = zip(lines, made).filter { !$0.0.isInput }.map
      { line, column -> Value in
        line.socket.kind == .vector ? .vector(columns.vectorField(column)) : .number(columns.numberField(column))
      }
      return [.shape(shape)] + results
    }

    // MARK: writing the program

    /// The whole program the node's code turns into.
    fileprivate static func program(_ code: String) -> String
    {
      let reading = read(code)

      func type(_ socket: Socket) -> String
      {
        switch socket.kind
        {
          case .vector: "Vec3"
          case .flag: "Bool"
          default: "Float"
        }
      }

      let parameters = reading.lines.map
      { line in
        ",\n  _ \(line.socket.name): \(line.isInput ? "" : "inout ")\(type(line.socket))"
      }.joined()

      var reads: [String] = []
      var writes: [String] = []
      var arguments = ""
      for (i, line) in reading.lines.enumerated()
      {
        let kind = type(line.socket)
        let isFlag = kind == "Bool"
        let column = "columns[\(i + 3)].assumingMemoryBound(to: \(isFlag ? "Float" : kind).self)"
        let place = "\(column)[index * strides[\(i + 3)]]"

        if line.isInput
        {
          reads.append("let own\(i): \(kind) = \(place)\(isFlag ? " > 0.5" : "")")
          arguments += ", own\(i)"
        }
        else
        {
          reads.append("var own\(i): \(kind) = \(start(line.socket))")
          writes.append("\(place) = own\(i)\(isFlag ? " ? 1 : 0" : "")")
          arguments += ", &own\(i)"
        }
      }

      return """
        \(helpers)

        @inline(__always)
        private func work(
          _ position: inout Vec3,
          _ normal: Vec3,
          _ color: inout Vec3,
          _ index: Int,
          _ count: Int,
          _ seconds: Float,
          _ frame: Float\(parameters)
        )
        {
          #sourceLocation(file: "node", line: 1)
          \(reading.body)
          #sourceLocation()
        }

        @_cdecl("akariNode")
        public func akariNode(
          _ start: Int,
          _ end: Int,
          _ count: Int,
          _ seconds: Float,
          _ frame: Float,
          _ columns: UnsafePointer<UnsafeMutableRawPointer>,
          _ strides: UnsafePointer<Int>
        )
        {
          let positions = columns[0].assumingMemoryBound(to: Vec3.self)
          let normals = columns[1].assumingMemoryBound(to: Vec3.self)
          let colors = columns[2].assumingMemoryBound(to: Vec3.self)

          for index in start ..< end
          {
            \(reads.joined(separator: "\n    "))
            work(&positions[index], normals[index], &colors[index], index, count, seconds, frame\(arguments))
            \(writes.joined(separator: "\n    "))
          }
        }
        """
    }

    /// Returns the program the way the language server reads it, and the line where the node's own code starts in it. The
    /// server drops what it finds in lines that claim to come from another file, so it gets them without that claim.
    static func listing(_ code: String) -> (text: String, start: Int)
    {
      var lines = program(code).components(separatedBy: "\n")
      guard let start = lines.firstIndex(of: "  #sourceLocation(file: \"node\", line: 1)"),
            let end = lines.lastIndex(of: "  #sourceLocation()")
      else { return (lines.joined(separator: "\n"), 0) }

      lines.remove(at: end)
      lines.remove(at: start)
      return (lines.joined(separator: "\n"), start)
    }

    private static func start(_ socket: Socket) -> String
    {
      switch socket.fallback
      {
        case let .vector(value): "Vec3(\(value.x), \(value.y), \(value.z))"
        case let .flag(value): "\(value)"
        default: "\(socket.fallback.number)"
      }
    }

    /// What the code can call beside everything in Swift itself.
    private static let helpers = """
      import Foundation

      typealias Vec3 = SIMD3<Float>

      @inline(__always) func dot(_ a: Vec3, _ b: Vec3) -> Float { (a * b).sum() }
      @inline(__always) func length(_ v: Vec3) -> Float { dot(v, v).squareRoot() }
      @inline(__always) func normalize(_ v: Vec3) -> Vec3 { let l = length(v); return l > 0 ? v / l : v }
      @inline(__always) func cross(_ a: Vec3, _ b: Vec3) -> Vec3 { Vec3(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x) }
      @inline(__always) func mix(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b - a) * t }
      @inline(__always) func mix(_ a: Vec3, _ b: Vec3, _ t: Float) -> Vec3 { a + (b - a) * t }
      @inline(__always) func clamp(_ x: Float, _ low: Float, _ high: Float) -> Float { min(max(x, low), high) }
      @inline(__always) func smoothstep(_ a: Float, _ b: Float, _ x: Float) -> Float { let t = clamp((x - a) / (b - a), 0, 1); return t * t * (3 - 2 * t) }

      @inline(__always) func random(_ i: Int, _ seed: Int = 0) -> Float
      {
        var x = UInt64(bitPattern: Int64(i)) &* 0x9E37_79B9_7F4A_7C15 &+ UInt64(bitPattern: Int64(seed)) &* 0xD1B5_4A32_D192_ED03
        x = (x ^ (x >> 30)) &* 0xBF58_476D_1CE4_E5B9
        x = (x ^ (x >> 27)) &* 0x94D0_49BB_1331_11EB
        return Float((x ^ (x >> 31)) >> 40) / 16_777_216
      }

      @inline(__always) private func slope(_ c: SIMD3<Int32>, _ d: Vec3) -> Float
      {
        var h = UInt32(bitPattern: c.x) &* 0x8DA6_B343 ^ UInt32(bitPattern: c.y) &* 0xD816_3841 ^ UInt32(bitPattern: c.z) &* 0xCB1A_B31F
        h = (h ^ (h >> 13)) &* 0x5BD1_E995
        h = (h ^ (h >> 15)) & 15
        let u = h < 8 ? d.x : d.y
        let v = h < 4 ? d.y : (h == 12 || h == 14 ? d.x : d.z)
        return (h & 1 == 0 ? u : -u) + (h & 2 == 0 ? v : -v)
      }

      func noise(_ p: Vec3) -> Float
      {
        let base = p.rounded(.down)
        let c = SIMD3<Int32>(truncatingIfNeeded: SIMD3<Int64>(base))
        let f = p - base
        let u = f * f * f * (f * (f * 6 - 15) + 10)
        @inline(__always) func at(_ x: Int32, _ y: Int32, _ z: Int32) -> Float { slope(c &+ SIMD3(x, y, z), f - Vec3(Float(x), Float(y), Float(z))) }
        let near = mix(mix(at(0, 0, 0), at(1, 0, 0), u.x), mix(at(0, 1, 0), at(1, 1, 0), u.x), u.y)
        let far = mix(mix(at(0, 0, 1), at(1, 0, 1), u.x), mix(at(0, 1, 1), at(1, 1, 1), u.x), u.y)
        return mix(near, far, u.z)
      }

      """
  }
}

private extension Kraken.Nodes.Script
{
  /// The memory the compiled code reads and writes, one column for each value.
  final class Columns: @unchecked Sendable
  {
    private var pointers: [UnsafeMutableRawPointer] = []
    private var strides: [Int] = []
    private var counts: [Int] = []

    deinit
    {
      pointers.forEach { $0.deallocate() }
    }

    @discardableResult
    func add<Element>(_ values: [Element],
                      isShared: Bool = false) -> Int
    {
      let memory = UnsafeMutablePointer<Element>.allocate(capacity: max(values.count, 1))
      _ = UnsafeMutableBufferPointer(start: memory, count: values.count).initialize(from: values)
      pointers.append(UnsafeMutableRawPointer(memory))
      strides.append(isShared ? 0 : 1)
      counts.append(values.count)
      return pointers.count - 1
    }

    /// Adds what is plugged into an input. A value that is the same everywhere takes up a single place.
    func add(_ value: Kraken.Nodes.Value?,
             _ socket: Kraken.Nodes.Socket,
             _ points: Kraken.Nodes.Domain) -> Int
    {
      let value = value ?? Kraken.Nodes.Value(socket.fallback)
      return socket.kind == .vector ? add(points.column(value.vector)) : add(points.column(value.number))
    }

    private func add(_ column: Kraken.Nodes.Column<some Any>) -> Int
    {
      switch column
      {
        case let .same(value): add([value], isShared: true)
        case let .each(values): add(values)
      }
    }

    func addOutput(_ socket: Kraken.Nodes.Socket,
                   _ count: Int) -> Int
    {
      socket.kind == .vector ? add([SIMD3<Float>](repeating: .zero, count: count))
        : add([Float](repeating: 0, count: count))
    }

    func run(_ entry: Entry,
             _ count: Int,
             _ moment: Kraken.Nodes.Moment)
    {
      let share = 4096
      pointers.withUnsafeBufferPointer
      { columns in
        strides.withUnsafeBufferPointer
        { strides in
          Kraken.concurrently((count + share - 1) / share)
          { part in
            entry(part * share,
                  min((part + 1) * share, count),
                  count,
                  Float(moment.seconds),
                  Float(moment.frame),
                  columns.baseAddress!,
                  strides.baseAddress!)
          }
        }
      }
    }

    private func values<Element>(_ column: Int) -> [Element]
    {
      Array(UnsafeBufferPointer(start: pointers[column].assumingMemoryBound(to: Element.self),
                                count: counts[column]))
    }

    func vectors(_ column: Int) -> [SIMD3<Float>]
    {
      values(column)
    }

    func numberField(_ column: Int) -> Kraken.Nodes.Field<Float>
    {
      let values: [Float] = values(column)
      return .init { $0.count == values.count ? .each(values) : .same(values.first ?? 0) }
    }

    func vectorField(_ column: Int) -> Kraken.Nodes.Field<SIMD3<Float>>
    {
      let values: [SIMD3<Float>] = values(column)
      return .init { $0.count == values.count ? .each(values) : .same(values.first ?? .zero) }
    }
  }
}

extension Kraken.Nodes.Script
{
  /// Turns the code of nodes into libraries and keeps them, on disk too, so that each piece of code compiles once.
  final class Compiler: @unchecked Sendable
  {
    static let shared = Compiler()

    private enum State
    {
      case working
      case ready(Entry)
      case broken(String)
    }

    private let lock = NSLock()
    private var states: [String: State] = [:]
    private let queue = DispatchQueue(label: "kraken.nodes.compiler", qos: .userInitiated)
    private var listener: (@Sendable () -> Void)?

    /// Runs after code that was being waited on has compiled or failed to.
    func whenDone(_ work: @escaping @Sendable () -> Void)
    {
      lock.withLock { listener = work }
    }

    /// Returns the compiled code. Without waiting, it starts compiling and says so.
    fileprivate func entry(for code: String,
                           waits: Bool) throws -> Entry
    {
      guard Permission.isGiven(code)
      else { throw Kraken.Nodes.Fault(why: "this code came with the scene, press Allow to let it run") }

      let key = Self.key(code)
      let state = lock.withLock
      { () -> State? in
        defer { if states[key] == nil { states[key] = .working } }
        return states[key]
      }

      switch state
      {
        case let .ready(entry)?: return entry
        case let .broken(why)?: throw Kraken.Nodes.Fault(why: why)
        case .working? where !waits: throw Kraken.Nodes.Fault(why: "compiling")
        default: break
      }

      if waits { return try settle(key, code) }

      // a library from an earlier session loads at once
      if FileManager.default.fileExists(atPath: Self.library(key).path) { return try settle(key, code) }

      queue.async
      { [self] in
        _ = try? settle(key, code)
        lock.withLock { listener }?()
      }
      throw Kraken.Nodes.Fault(why: "compiling")
    }

    private func settle(_ key: String,
                        _ code: String) throws -> Entry
    {
      do
      {
        let entry = try Self.build(key, code)
        lock.withLock { states[key] = .ready(entry) }
        return entry
      }
      catch
      {
        let why = (error as? Kraken.Nodes.Fault)?.why ?? "\(error)"
        lock.withLock { states[key] = .broken(why) }
        throw error
      }
    }

    static func key(_ code: String) -> String
    {
      SHA256.hash(data: Data(Kraken.Nodes.Script.program(code).utf8)).prefix(12).map
      {
        String(format: "%02x",
               $0)
      }.joined()
    }

    private static func library(_ key: String) -> URL
    {
      FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Kraken/Nodes/\(key).dylib")
    }

    private static func build(_ key: String,
                              _ code: String) throws -> Entry
    {
      #if os(macOS)
        let library = library(key)
        if !FileManager.default.fileExists(atPath: library.path) { try compile(code, to: library) }

        guard let handle = dlopen(library.path, RTLD_NOW | RTLD_LOCAL), let symbol = dlsym(handle, "akariNode")
        else { throw Kraken.Nodes.Fault(why: "couldn't load the compiled code: \(dlerror().map { String(cString: $0) } ?? "")") }

        return unsafeBitCast(symbol, to: Entry.self)
      #else
        throw Kraken.Nodes.Fault(why: "Swift nodes only compile on a mac")
      #endif
    }

    private static func compile(_ code: String,
                                to library: URL) throws
    {
      let folder = library.deletingLastPathComponent()
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

      let source = library.deletingPathExtension().appendingPathExtension("swift")
      let made = library.appendingPathExtension("new")
      try Data(Kraken.Nodes.Script.program(code).utf8).write(to: source)
      defer { try? FileManager.default.removeItem(at: source) }

      let built = Kraken.ScriptHost.tool("swiftc", [
        "-Ounchecked",
        "-parse-as-library",
        "-emit-library",
        "-module-name",
        "AkariNode_\(library.deletingPathExtension().lastPathComponent)",
        "-o",
        made.path,
        source.path,
      ])
      guard built.status == 0 else { throw Kraken.Nodes.Fault(why: explain(built.output)) }

      // two windows may compile the same code, and the one that ends last just finds it there
      if !FileManager.default.fileExists(atPath: library.path)
      {
        try FileManager.default.moveItem(at: made,
                                         to: library)
      }
      try? FileManager.default.removeItem(at: made)
    }

    /// The first thing the compiler complained about, with the line it is on.
    private static func explain(_ output: String) -> String
    {
      guard let match = output.firstMatch(of: /node:(\d+):\d+: error: (.+)/)
      else
      {
        return output.split(separator: "\n").first { $0.contains("error:") }.map(String.init) ?? "the code didn't compile"
      }

      return "line \(match.output.1): \(match.output.2)"
    }
  }

  /// Which code may run. Code written in this Kraken may, and code that comes with a scene waits until someone lets it.
  enum Permission
  {
    private static let key = "nodes.allowedCode"
    private static let lock = NSLock()

    static func isGiven(_ code: String) -> Bool
    {
      code == Kraken.Nodes.Script.starter
        || lock.withLock { UserDefaults.standard.stringArray(forKey: key) ?? [] }.contains(Compiler.key(code))
    }

    static func give(_ code: String)
    {
      lock.withLock
      {
        let known = UserDefaults.standard.stringArray(forKey: key) ?? []
        let new = Compiler.key(code)
        guard !known.contains(new) else { return }

        UserDefaults.standard.set((known + [new]).suffix(4000).map(\.self), forKey: key)
      }
    }
  }
}
