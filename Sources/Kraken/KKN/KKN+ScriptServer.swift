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
import AkariGame
import AkariRender
import CxxStdlib
import Foundation
import HdAkari
import HydraKit
import struct SwiftCrossUI.Binding

extension Kraken
{
  /// Serves kraken scripts over a socket and runs each request through the same operations the ui uses.
  @MainActor
  final class ScriptServer
  {
    struct Failure: Error
    {
      var message: String

      init(_ message: String)
      {
        self.message = message
      }
    }

    /// A value that the frame queue fills in for the main actor.
    final class Box<T>: @unchecked Sendable
    {
      var value: T

      init(_ value: T)
      {
        self.value = value
      }
    }

    let layout: Layout
    /// Whether to frame what is built after each edit, so a script can be watched.
    private var follow = false
    /// The selection the user had when the running script started. A prim that a script adds with no parent goes into
    /// this selection when it is a group. The prims that a script adds become the selection as they are made, but they
    /// never become the parent of the script's later adds.
    private var userSelection: [String] = []
    /// The selection as the last request left it. A different selection at the next request means that the user picked
    /// something between them, as happens between two commands in the console.
    private var selectionAfterScript: [String]?
    /// Where the reads that come one after another are answered, while it is open.
    private var desk: ReadingDesk?
    /// The models games have spawned from files, so that the next one of a kind needs no look at its file.
    private var spawnable: [URL: LibraryAsset] = [:]
    /// Whether the request at hand only reads.
    @TaskLocal private static var isReading = false
    #if os(macOS)
      /// The pointer a script works the window with, while it has one.
      var scriptHand: ScriptHand?
    #endif
    /// The socket that scripts connect to.
    let socketPath: String
    private var listener: Int32 = -1
    /// Whether outside tools can connect too.
    private let everyone = Box(false)
    /// The largest request, in bytes.
    nonisolated static let longestRequest = 256 << 20

    static var shared: ScriptServer?
    /// The app's output properties, which the timeline op reads and changes.
    weak static var renderJob: RenderJob?

    /// Starts the server once. Passing shared lets outside tools connect.
    @discardableResult
    static func start(_ layout: Layout,
                      shared open: Bool = false) -> ScriptServer
    {
      let server = shared ?? ScriptServer(layout: layout)
      if open, !server.everyone.value
      {
        server.everyone.value = true
        Console.warn("script socket is open to every process of this user at \(server.socketPath)")
      }

      if shared == nil
      {
        server.listen()
        shared = server
      }

      return server
    }

    private init(layout: Layout)
    {
      self.layout = layout
      socketPath = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("kraken-\(getpid()).sock").path
    }

    private func listen()
    {
      unlink(socketPath)
      let fd = socket(AF_UNIX, SOCK_STREAM, 0)
      guard fd >= 0 else { return Console.error("script socket: \(String(cString: strerror(errno)))") }
      var address = sockaddr_un()
      address.sun_family = sa_family_t(AF_UNIX)
      let bytes = Array(socketPath.utf8CString)
      guard bytes.count <= MemoryLayout.size(ofValue: address.sun_path) else { return Console.error("script socket path is too long") }
      withUnsafeMutableBytes(of: &address.sun_path) { raw in raw.copyBytes(from: bytes.map { UInt8(bitPattern: $0) }) }
      let bound = withUnsafePointer(to: &address)
      {
        $0.withMemoryRebound(to: sockaddr.self,
                             capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
      }

      // Only this user can reach the socket.
      guard bound == 0, chmod(socketPath, 0o600) == 0, Darwin.listen(fd, 8) == 0
      else
      {
        Console.error("script socket: \(String(cString: strerror(errno)))")
        close(fd)
        return
      }

      listener = fd
      let everyone = everyone
      let thread = Thread
      { [weak self] in
        while true
        {
          let client = accept(fd, nil, nil)
          if client < 0
          {
            if errno == EINTR { continue }
            return
          }
          guard Self.trusted(client, anyone: everyone.value)
          else
          {
            Console.warn("script socket turned away a process kraken didn't start, launch with --script-socket to allow it")
            close(client)
            continue
          }

          // A constant crosses into the client thread, but the weak var itself can't.
          let server = self
          let serve = Thread { server?.serve(client) }
          serve.start()
        }
      }

      thread.name = "Kraken script socket"
      thread.start()
    }

    /// Returns whether the client is the same user and is kraken or one of its children, unless the server is shared.
    nonisolated static func trusted(_ client: Int32,
                                    anyone: Bool) -> Bool
    {
      var uid = uid_t()
      var gid = gid_t()
      guard getpeereid(client, &uid, &gid) == 0, uid == getuid() else { return false }
      if anyone { return true }

      #if os(macOS)
        var pid = pid_t(0)
        var size = socklen_t(MemoryLayout<pid_t>.size)
        guard getsockopt(client,
                         SOL_LOCAL,
                         LOCAL_PEERPID,
                         &pid,
                         &size) == 0 else { return false }

        // Walks up the parent pids looking for kraken.
        let kraken = getpid()
        for _ in 0 ..< 64
        {
          if pid == kraken { return true }
          if pid <= 1 { return false }
          var info = proc_bsdinfo()
          let length = Int32(MemoryLayout<proc_bsdinfo>.size)
          guard proc_pidinfo(pid,
                             PROC_PIDTBSDINFO,
                             0,
                             &info,
                             length) == length else { return false }
          pid = pid_t(info.pbi_ppid)
        }

        return false
      #else
        return true
      #endif
    }

    /// Answers one script's requests in order until it hangs up.
    private nonisolated func serve(_ client: Int32)
    {
      var pending = Data()
      var chunk = [UInt8](repeating: 0, count: 65536)
      // Each script connects once, so its first request is where it starts.
      var first = true
      defer { close(client) }
      while true
      {
        let count = read(client, &chunk, chunk.count)
        if count <= 0 { return }
        // a mesh can be a hundred megabytes on one line, so only what just came in is searched for its end
        let ends = chunk[..<count].contains(0x0A)
        pending.append(chunk, count: count)
        while ends, let newline = pending.firstIndex(of: 0x0A)
        {
          let line = pending[pending.startIndex ..< newline]
          pending = Data(pending[pending.index(after: newline)...])
          let reply = Box(Data())
          let done = DispatchSemaphore(value: 0)
          let request = Data(line)
          let starts = first
          first = false
          Task
          { @MainActor [weak self] in
            reply.value = await self?.answer(request,
                                             starts: starts) ?? Data("{\"ok\":false,\"error\":\"Kraken is closing\"}".utf8)
            done.signal()
          }

          done.wait()
          var out = reply.value
          out.append(0x0A)
          let sent = out.withUnsafeBytes
          { raw -> Bool in
            var offset = 0
            while offset < raw.count
            {
              let n = write(client, raw.baseAddress! + offset, raw.count - offset)
              if n <= 0 { return false }
              offset += n
            }

            return true
          }

          if !sent { return }
        }

        // Caps the request size.
        if pending.count > Self.longestRequest { return }
      }
    }

    private func answer(_ line: Data,
                        starts: Bool) async -> Data
    {
      if starts || layout.selection != selectionAfterScript { userSelection = layout.selection }
      defer { selectionAfterScript = layout.selection }

      var id: Any = NSNull()
      var reply: [String: Any]
      do
      {
        guard let request = try JSONSerialization.jsonObject(with: line) as? [String: Any],
              let op = request["op"] as? String else { throw Failure("a request needs an op") }
        id = request["id"] ?? NSNull()
        #if os(macOS)
          // A script that has something to run doesn't wait for a click on the splash screen. A hello only asks who is
          // there.
          if op != "hello" { Splash.dismiss() }
        #endif
        // A read after an edit has to see it, so an edit closes the desk that would answer the read first.
        let reads = Self.readings.contains(op)
        if !reads { closeDesk() }
        defer { if !reads { closeDesk() } }
        let result = try await Self.$isReading.withValue(reads)
        {
          try await handle(op, request["args"] as? [String: Any] ?? [:])
        }
        if follow,
           [
             "add",
             "parent",
             "transform",
             "mesh.op",
             "object",
             "remove",
           ].contains(op)
        {
          layout.hydra.frameAll()
        }
        reply = [
          "id": id,
          "ok": true,
          "result": result,
        ]
      }
      catch let failure as Failure
      {
        reply = [
          "id": id,
          "ok": false,
          "error": failure.message,
        ]
      }
      catch
      {
        reply = [
          "id": id,
          "ok": false,
          "error": "\(error)",
        ]
      }

      // JSON has no nan or infinity, and foundation aborts on them rather than throwing, so they go out as null.
      return (try? JSONSerialization.data(withJSONObject: Self.finite(reply))) ?? Data("{\"ok\":false,\"error\":\"unencodable reply\"}".utf8)
    }

    /// Returns the reply with every number that isn't finite turned into null.
    nonisolated static func finite(_ value: Any) -> Any
    {
      switch value
      {
        case let number as Double: number.isFinite ? number : NSNull()
        case let number as Float: number.isFinite ? number : NSNull()
        case let list as [Any]: list.map(finite)
        case let table as [String: Any]: table.mapValues(finite)
        default: value
      }
    }

    /// Waits a few round trips through the frame queue so queued edits land.
    func settle(_ rounds: Int = 3) async
    {
      for _ in 0 ..< rounds
      {
        await withCheckedContinuation
        { (done: CheckedContinuation<Void, Never>) in
          layout.hydra.performOnFrameQueue { DispatchQueue.main.async { done.resume() } }
        }
      }
    }

    /// Runs body on the frame queue with the stage.
    func onStage<T: Sendable>(_ body: @escaping @Sendable (UsdStage) -> T) async -> T
    {
      let hydra = layout.hydra
      return await withCheckedContinuation
      { (done: CheckedContinuation<T, Never>) in
        let read: @Sendable () -> Void = { done.resume(returning: body(hydra.stage)) }
        guard Self.isReading
        else
        {
          hydra.performOnFrameQueue(read)
          return
        }

        if desk?.take(read) == true { return }

        let desk = ReadingDesk(read)
        self.desk = desk
        hydra.performOnFrameQueue { desk.serve() }
      }
    }

    private func closeDesk()
    {
      desk?.close()
      desk = nil
    }

    /// The operations that only read, which leave the desk open for the read after them.
    private static let readings: Set = [
      "hello",
      "status",
      "prims",
      "get",
      "attr.get",
      "materials",
      "variants",
      "animation",
      "sequence.timelines",
      "sequence.tracks",
      "sequence.track",
      "sequence.clips",
      "stats",
      "game.state",
      "game.frame",
      "game.entity",
      "game.home",
      "game.saves",
    ]

    /// Answers the reads that a script asks for one after another between two frames. Each would wait for a frame of its
    /// own otherwise, and a game that looks up a few hundred things as it starts would stand still for many seconds.
    private final class ReadingDesk: @unchecked Sendable
    {
      private let condition = NSCondition()
      private var waiting: [@Sendable () -> Void]
      private var isOpen = true

      /// How long it waits for the next read, and the longest it holds up a frame, in seconds.
      private static let patience = 0.004
      private static let longest = 0.1

      init(_ read: @escaping @Sendable () -> Void)
      {
        waiting = [read]
      }

      /// Takes one more read, or returns false once it has closed.
      func take(_ read: @escaping @Sendable () -> Void) -> Bool
      {
        condition.lock()
        defer { condition.unlock() }
        guard isOpen else { return false }

        waiting.append(read)
        condition.signal()
        return true
      }

      /// Takes no more reads, so that the next one waits its turn behind an edit.
      func close()
      {
        condition.lock()
        isOpen = false
        condition.signal()
        condition.unlock()
      }

      func serve()
      {
        let ends = Date().addingTimeInterval(Self.longest)
        condition.lock()
        while true
        {
          while !waiting.isEmpty
          {
            let read = waiting.removeFirst()
            condition.unlock()
            read()
            condition.lock()
          }
          guard isOpen, Date() < ends else { break }

          _ = condition.wait(until: Date().addingTimeInterval(Self.patience))
          if waiting.isEmpty { break }
        }
        isOpen = false
        condition.unlock()
      }
    }

    func string(_ args: [String: Any],
                _ key: String) throws -> String
    {
      guard let value = args[key] as? String, !value.isEmpty else { throw Failure("needs \(key)") }
      return value
    }

    /// The file a request names. A relative path starts from the open scene's folder, or from the Documents folder while
    /// the scene is untitled, and never from the folder Kraken happened to start in.
    func file(_ args: [String: Any],
              _ key: String) throws -> URL
    {
      let path = try (string(args, key) as NSString).expandingTildeInPath
      if path.hasPrefix("/") { return URL(fileURLWithPath: path).standardizedFileURL }

      let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
      let folder = layout.sceneURL?.deletingLastPathComponent() ?? documents ?? URL.homeDirectory
      return folder.appendingPathComponent(path).standardizedFileURL
    }

    /// Changes the preferences a script names, the same way the Preferences window does, and returns all of them.
    private func preferences(_ args: [String: Any]) -> [String: Any]
    {
      let preferences = Kraken.Preferences.shared
      if args["factory"] as? Bool == true { preferences.loadFactory() }
      if args["revert"] as? Bool == true { preferences.revert() }

      let toggles: [(String, WritableKeyPath<Kraken.PreferenceValues, Bool>)] = [
        ("splashScreen", \.splashScreen),
        ("userTooltips", \.userTooltips),
        ("swiftTooltips", \.swiftTooltips),
        ("keepsShadowPages", \.keepsShadowPages),
        ("autoSave", \.autoSave),
        ("isMuted", \.sound.isMuted),
        ("vibrates", \.sound.vibrates),
        ("autosavesGames", \.autosavesGames),
      ]
      for (name, keyPath) in toggles
      {
        if let on = args[name] as? Bool { preferences.binding(keyPath).wrappedValue = on }
      }

      if let listening = (args["listening"] as? String).flatMap({ Akari.Listening(rawValue: $0.capitalized) })
      {
        preferences.binding(\.sound.listening).wrappedValue = listening
      }

      let numbers: [(String, Binding<Double>)] = [
        ("shadowCacheSize", preferences.gigabytes(\.shadowCache)),
        ("shadowCacheScenes", preferences.count(\.shadowCache)),
        ("shadowCacheDays", preferences.days(\.shadowCache)),
        ("sculptCacheSize", preferences.gigabytes(\.sculptCache)),
        ("sculptCacheVolumes", preferences.count(\.sculptCache)),
        ("sculptCacheDays", preferences.days(\.sculptCache)),
        ("recoveryInterval", preferences.binding(\.recoveryInterval)),
        ("recoveryLongest", preferences.binding(\.recoveryLongest)),
        ("volume", preferences.binding(\.sound.volume)),
        ("effectsVolume", preferences.binding(\.sound.effects)),
        ("musicVolume", preferences.binding(\.sound.music)),
      ]
      for (name, binding) in numbers
      {
        if let value = self.numbers(args, name)?.first { binding.wrappedValue = value }
      }

      // Saving comes after every change in the same call, so that a script can change several preferences and save
      // them together.
      if args["save"] as? Bool == true { preferences.save() }

      let values = preferences.values
      var out: [String: Any] = [
        "splashScreen": values.splashScreen,
        "userTooltips": values.userTooltips,
        "swiftTooltips": values.swiftTooltips,
        "keepsShadowPages": values.keepsShadowPages,
        "autoSave": values.autoSave,
        "isMuted": values.sound.isMuted,
        "vibrates": values.sound.vibrates,
        "autosavesGames": values.autosavesGames,
        "listening": values.sound.listening.rawValue.lowercased(),
        "unsaved": preferences.hasUnsavedChanges,
      ]
      for (name, binding) in numbers
      {
        out[name] = binding.wrappedValue
      }
      return out
    }

    func numbers(_ args: [String: Any],
                 _ key: String) -> [Double]?
    {
      if let n = args[key] as? Double { return [n] }
      if let n = args[key] as? Int { return [Double(n)] }
      return (args[key] as? [Any])?.compactMap { ($0 as? Double) ?? ($0 as? Int).map(Double.init) }
    }

    private func vector(_ args: [String: Any],
                        _ key: String) throws -> SIMD3<Double>
    {
      guard let v = numbers(args, key), v.count == 3 else { throw Failure("needs \(key) as [x, y, z]") }
      return SIMD3(v[0], v[1], v[2])
    }

    private func optionalVector(_ args: [String: Any],
                                _ key: String) throws -> SIMD3<Double>?
    {
      args[key] == nil ? nil : try vector(args, key)
    }

    private func json(_ v: SIMD3<Double>) -> [Double]
    {
      [v.x, v.y, v.z]
    }

    private func exists(_ path: String) async -> Bool
    {
      await onStage { $0.GetPrimAtPath(Sdf.Path(path)).isValid }
    }

    private func needsPrim(_ args: [String: Any],
                           _ key: String = "path") async throws -> String
    {
      let path = try string(args, key)
      guard await exists(path) else { throw Failure("\(path) isn't on the stage") }
      return path
    }

    // MARK: assets and posing

    /// Finds a model of the asset library, whose name matches ignoring spaces and case.
    private func model(named name: String) async throws -> LibraryAsset
    {
      // The library is still scanning for a moment after launch.
      let library = AssetLibrary.shared
      for _ in 0 ..< 100 where library.assets.isEmpty
      {
        try? await Task.sleep(for: .milliseconds(100))
      }

      let wanted = name.replacingOccurrences(of: " ", with: "").lowercased()
      guard let asset = library.assets.first(where: {
        $0.kind == .model && $0.name.replacingOccurrences(of: " ",
                                                          with: "").lowercased() == wanted
      })
      else { throw Failure("no model named \(name) in the asset library") }

      return asset
    }

    /// Places a model from the asset library at the origin, standing on the ground and facing the front the way a drop
    /// from the library does, and selects it.
    private func placeAsset(_ name: String) async throws -> String
    {
      let asset = try await model(named: name)
      if layout.mode == .edit { layout.exitEdit() }
      layout.checkpoint("Place \(asset.name)")
      let zUp = layout.isZUp
      let units = layout.metersPerUnit
      let time = layout.hydra.currentTimeCode
      let up: SIMD3<Double> = zUp ? SIMD3(0, 0, 1) : SIMD3(0, 1, 0)
      let eye = (zUp ? SIMD3<Double>(0, -5, 1.6) : SIMD3<Double>(0, 1.6, 5)) / units
      let path = await onStage
      { stage -> String in
        var sized = asset
        var placed: String?

        // An asset without authored extents is measured once it stands in the scene.
        if sized.bounds.count != 6
        {
          let path = SceneEdit.placeAsset(stage, asset, world: AssetPlace.translation(.zero))
          placed = path
          sized.bounds = SceneEdit.localBounds(stage, path, time) ?? [-0.5, 0, -0.5, 0.5, 1, 0.5]
        }

        let ground = SceneRaycast.Hit(point: .zero,
                                      normal: up,
                                      path: "",
                                      lo: .zero,
                                      hi: .zero)
        let world = AssetPlace.matrix(sized,
                                      hit: ground,
                                      eye: eye,
                                      zUp: zUp,
                                      metersPerUnit: units) { _ in nil }
        guard let placed else { return SceneEdit.placeAsset(stage, asset, world: world) }

        SceneEdit.movePlaced(stage,
                             placed,
                             world: world,
                             time)
        return placed
      }

      layout.primsChanged()
      layout.select([path])
      await settle()
      return path
    }

    /// Poses the character at `path`, or the selected one, the same as pressing tab in the viewport, once its rig is
    /// read.
    private func startPosing(_ args: [String: Any]) async throws -> Any
    {
      if let path = args["path"] as? String, !path.isEmpty
      {
        layout.select([path])
        await settle()
      }

      layout.enterPose()
      for _ in 0 ..< 200 where !layout.posing.isActive
      {
        try? await Task.sleep(for: .milliseconds(50))
      }

      let rig = try posingRig()
      await settle()
      return [
        "root": rig.root,
        "joints": rig.names.indices.map { rig.label($0) },
      ] as [String: Any]
    }

    private func posingRig() throws -> Posing.Rig
    {
      guard layout.posing.isActive, let rig = layout.posing.rig else { throw Failure("no character is posing, call pose.start first") }

      return rig
    }

    /// Returns a joint of the posing rig by its full name or its last name.
    private func joint(_ name: String,
                       _ rig: Posing.Rig) throws -> Int
    {
      guard let joint = rig.names.firstIndex(of: name) ?? rig.names.indices.first(where: { rig.label($0) == name })
      else { throw Failure("the rig has no joint \(name)") }

      return joint
    }

    /// Reads named bones, each with the joint it hangs under and its place, and makes sure that joint is there.
    private func sprouts(_ bones: [[String: Any]],
                         on rig: Posing.Rig) throws -> [(name: String, under: String, at: SIMD3<Double>)]
    {
      var known = Set(rig.names.indices.map { rig.label($0) })
      return try bones.map
      { bone in
        let name = try string(bone, "name")
        let under = try string(bone, "under")
        guard known.contains(under) else { throw Failure("the rig has no joint \(under)") }
        guard !known.contains(name) else { throw Failure("the rig already has a joint \(name)") }
        guard let at = numbers(bone, "at"), at.count == 3 else { throw Failure("\(name) needs three numbers") }

        known.insert(name)
        return (name, under, SIMD3(at[0], at[1], at[2]))
      }
    }

    /// Builds the posing character the way the rigging tools do, and returns its joints and where each mesh's points
    /// follow them. `do` is work, bind, unbind, add, move, rename, delete, paint or info. Places are in the skeleton.
    private func rigging(_ args: [String: Any]) async throws -> Any
    {
      let rig = try posingRig()
      let posing = layout.posing
      let rigging = posing.rigging
      func place(_ name: String) throws -> SIMD3<Double>
      {
        guard let v = numbers(args, name), v.count == 3 else { throw Failure("\(name) needs three numbers") }

        return SIMD3(v[0], v[1], v[2])
      }
      if let mirror = args["mirror"] as? [Bool] { rigging.mirror = .init(mirror) }

      switch args["do"] as? String ?? "info"
      {
        case "work":
          guard let work = try RigSession.Work(rawValue: string(args, "work")) else { throw Failure("work is Pose, Bones or Weights") }

          rigging.turn(to: work)
        case "bind":
          var finished = false
          let only = try (args["joints"] as? [String]).map { try Set($0.map { try joint($0, rig) }) }
          let paths = args["paths"] as? [String] ?? []
          if let source = args["like"] as? String
          {
            rigging.copyWeights(from: source, to: paths) { _ in finished = true }
          }
          else if let bodies = args["over"] as? [String], let mesh = paths.first
          {
            if let reach = args["reach"] as? Double { rigging.layReach = reach }
            rigging.lay(mesh,
                        over: bodies,
                        following: only) { _ in finished = true }
          }
          else if let followed = args["points"] as? [String], let mesh = paths.first
          {
            let known = try Dictionary(uniqueKeysWithValues: Set(followed).map { try ($0, joint($0, rig)) })
            var isBound = false
            rigging.bind(mesh, pointsTo: followed.compactMap { known[$0] })
            { bound in
              isBound = !bound.isEmpty
              finished = true
            }
            for _ in 0 ..< 1200 where !finished
            {
              try? await Task.sleep(for: .milliseconds(50))
            }
            guard isBound else { throw Failure("needs one bone for each point of \(mesh)") }
          }
          else
          {
            rigging.bind(paths, to: only) { _ in finished = true }
          }
          for _ in 0 ..< 1200 where !finished
          {
            try? await Task.sleep(for: .milliseconds(50))
          }
        case "unbind":
          for path in args["paths"] as? [String] ?? []
          {
            rigging.unbind(path)
          }
        case "add":
          // one joint, or many named ones at once
          if let bones = args["bones"] as? [[String: Any]]
          {
            try rigging.grow(sprouts(bones, on: rig))
          }
          else
          {
            try rigging.sprout([joint(string(args, "joint"), rig): place("at")])
          }
        case "move":
          // One joint, or many at once as names with their places.
          if let places = args["places"] as? [String: Any]
          {
            var many: [Int: SIMD3<Double>] = [:]
            for name in places.keys
            {
              guard let v = numbers(places, name), v.count == 3 else { throw Failure("\(name) needs three numbers") }

              try many[joint(name, rig)] = SIMD3(v[0], v[1], v[2])
            }
            rigging.move(many)
          }
          else
          {
            try rigging.move([joint(string(args, "joint"), rig): place("at")])
          }
        case "rename":
          try rigging.rename(joint(string(args, "joint"), rig), to: string(args, "name"))
        case "delete":
          try posing.pick((args["joints"] as? [String] ?? []).map { try joint($0, rig) }, extend: false)
          rigging.delete()
        case "paint":
          // One touch of the brush along a ray, with a radius in the skeleton's units.
          guard rigging.board != nil else { throw Failure("turn to Weights first") }

          try posing.pick(joint(string(args, "joint"), rig), extend: false)
          if let strength = args["strength"] as? Double { rigging.strength = strength }
          let radius = args["radius"] as? Double ?? 0.1
          let brush = try (args["brush"] as? String).map
          { name -> WeightBoard.Brush in
            guard let brush = WeightBoard.Brush(rawValue: name) else { throw Failure("brush is Add, Subtract or Smooth") }

            return brush
          }
          guard try rigging.paint(origin: place("from"),
                                  direction: Akari.Math.normalize(place("toward")),
                                  brush: brush,
                                  pixel: { _ in radius / rigging.radius }) else { throw Failure("the ray meets no mesh") }

          rigging.endStroke()
        case "use":
          try rigging.setUse(use(args), of: rig.label(joint(string(args, "joint"), rig)))
        case "break":
          rigging.setBreaksApart(args["breaks"] as? Bool ?? true)
        case "swing":
          try await swing(args)
        case "info":
          break
        default:
          throw Failure("do is work, bind, unbind, add, move, rename, delete, paint, use, break, swing or info")
      }

      await settle(6)
      guard posing.isActive, let now = posing.rig else { return ["joints": [String]()] as [String: Any] }

      let weights = await withCheckedContinuation
      { (done: CheckedContinuation<[String: [String: Double]], Never>) in
        layout.onStage
        { stage in
          var out: [String: [String: Double]] = [:]
          for mesh in now.meshes
          {
            guard let skin = Rigging.weights(stage.GetPrimAtPath(Sdf.Path(mesh)),
                                             names: now.names) else { continue }

            // How many points' worth of weight each joint holds.
            var held: [String: Double] = [:]
            for point in 0 ..< skin.count
            {
              for share in skin.shares(point)
              {
                held[now.label(share.joint), default: 0] += Double(share.weight)
              }
            }
            held["points"] = Double(skin.count)
            out[mesh] = held
          }
          done.resume(returning: out)
        }
      }
      let binds = Rigging.binds(now).map { Posing.Pose.row($0, 3) }
      return [
        "work": rigging.work.rawValue,
        "joints": now.names,
        "places": binds.map { [$0.x, $0.y, $0.z] },
        "meshes": weights,
        "loose": rigging.loose,
        "inert": now.inert.map { now.label($0) }.sorted(),
      ] as [String: Any]
    }

    /// Reads what a bone is for from a script's numbers.
    private func use(_ args: [String: Any]) throws -> Rigging.Use
    {
      var use = Rigging.Use()
      use.isSocket = args["socket"] as? Bool ?? false
      use.shield = number(args, "shield")
      use.closesGap = args["closesGap"] as? Bool ?? false
      if let end = args["hitTo"] as? String
      {
        guard let radius = number(args, "hitRadius") else { throw Failure("a hit shape needs hitRadius") }

        use.hit = Rigging.HitShape(end: end,
                                   radius: radius,
                                   past: number(args, "hitPast") ?? 0)
      }
      return use
    }

    /// Swings bones as one chain, with six numbers that say how, and how much of a deep lean it leaves out.
    private func swing(_ args: [String: Any]) async throws
    {
      guard let skeleton = layout.posing.rig?.skeleton,
            let roots = args["roots"] as? [String],
            !roots.isEmpty else { throw Failure("needs the roots that swing") }

      let label = args["label"] as? String ?? roots[0]
      let given = numbers(args, "settings") ?? Kraken.Animation.newChainSettings
      guard given.count == Kraken.Animation.newChainSettings.count else { throw Failure("settings need six numbers") }

      let hang = number(args, "hang") ?? 0
      let isLinked = args["together"] as? Bool ?? true

      layout.checkpoint("Add Physics")
      _ = await onStage
      { stage in
        Kraken.Animation.addChain(stage,
                                  skeleton: skeleton,
                                  roots: roots,
                                  label: label,
                                  settings: given,
                                  hang: hang,
                                  isLinked: isLinked)
        return true
      }
      layout.primsChanged()
    }

    /// Keys joint avars at the playhead as one undo step, by joint and then by channel, in degrees or scene units.
    private func keyPose(_ args: [String: Any]) async throws -> Any
    {
      let rig = try posingRig()
      guard let joints = args["joints"] as? [String: Any], !joints.isEmpty else { throw Failure("needs joints") }

      layout.checkpoint("Key Pose")
      try layout.posing.set(channels(of: joints, rig))
      layout.keyframes.changed(reload: false)
      await settle()
      return joints.count
    }

    /// Keys a run of poses as one undo step, each with its `frame` and its `joints`.
    private func keyPoses(_ args: [String: Any]) async throws -> Any
    {
      let rig = try posingRig()
      guard let frames = args["frames"] as? [[String: Any]], !frames.isEmpty else { throw Failure("needs frames") }

      let poses = try frames.map
      { pose in
        guard let time = number(pose, "frame") else { throw Failure("a pose needs its frame") }

        return try (time: time, joints: channels(of: pose["joints"] as? [String: Any] ?? [:], rig))
      }
      layout.checkpoint("Key Poses")
      layout.posing.set(poses)
      layout.keyframes.changed(reload: true)
      await settle()
      return poses.count
    }

    /// Reads the avars of joints that are named, each as its channels.
    private func channels(of joints: [String: Any],
                          _ rig: Posing.Rig) throws -> [Int: [String: Double]]
    {
      var out: [Int: [String: Double]] = [:]
      for (name, value) in joints
      {
        try out[joint(name, rig)] = (value as? [String: Any] ?? [:]).compactMapValues { ($0 as? Double) ?? ($0 as? Int).map(Double.init) }
      }
      return out
    }

    /// Works the posing character's whole body and returns where its joints stood before and after, in the skeleton's
    /// space. `do` is pull, mirror, copy or look. A pull takes `by`, how far each named joint moves, and follows it in
    /// `steps` the way a drag does. `hold` sets feet, balance, limits, head, stiffness and pins.
    private func poseBody(_ args: [String: Any]) async throws -> Any
    {
      let rig = try posingRig()
      let posing = layout.posing
      guard let body = posing.body else { throw Failure("this skeleton isn't a body's") }

      if let hold = args["hold"] as? [String: Any]
      {
        posing.hold.feet = hold["feet"] as? Bool ?? posing.hold.feet
        posing.hold.balance = hold["balance"] as? Bool ?? posing.hold.balance
        posing.hold.limits = hold["limits"] as? Bool ?? posing.hold.limits
        posing.hold.head = hold["head"] as? Bool ?? posing.hold.head
        posing.hold.stiffness = hold["stiffness"] as? Double ?? posing.hold.stiffness
        if let pins = hold["pins"] as? [String] { posing.hold.pins = try Set(pins.map { try joint($0, rig) }) }
      }

      func places() -> [String: [Double]]
      {
        guard let current = posing.current else { return [:] }

        return Dictionary(uniqueKeysWithValues: body.joints.map
        {
          let place = Posing.Pose.row(current.jointToSkeleton[$0], 3)
          return (rig.label($0), [
            place.x,
            place.y,
            place.z,
          ])
        })
      }

      let before = places()
      var spent = Duration.zero
      switch args["do"] as? String ?? "pull"
      {
        case "mirror":
          posing.mirrorPose()
        case "copy":
          posing.mirrorPicked()
        case "look":
          posing.lookAtCamera()
        default:
          guard let from = posing.current else { throw Failure("nothing is posed yet") }

          var by: [Int: SIMD3<Double>] = [:]
          for (name, value) in args["by"] as? [String: Any] ?? [:]
          {
            guard let v = numbers([name: value], name), v.count == 3 else { throw Failure("\(name) needs three numbers") }

            try by[joint(name, rig)] = SIMD3(v[0], v[1], v[2])
          }
          let steps = max(args["steps"] as? Int ?? 20, 1)
          body.begin(from,
                     active: nil,
                     values: [:])
          posing.beginDrag("Pull Body")
          for step in 1 ... steps
          {
            let share = Double(step) / Double(steps)
            let targets = Dictionary(uniqueKeysWithValues: by.map
            { joint, move in
              (joint, Posing.Pose.row(from.jointToSkeleton[joint], 3) + move * share)
            })
            var posed: [Int: [String: Double]] = [:]
            spent += ContinuousClock().measure { posed = body.pull(targets, holding: posing.hold) }
            posing.preview(posed)
            await settle(1)
          }
          posing.endDrag()
          spent = spent / steps
      }
      await settle(6)
      posing.refresh()
      await settle(6)
      return [
        "before": before,
        "after": places(),
        "solveSeconds": Double(spent.components.attoseconds) * 1e-18 + Double(spent.components.seconds),
      ] as [String: Any]
    }

    /// Moves the between slider through `amounts` with the pose following it live, then releases it so the leaned pose
    /// is keyed.
    private func between(_ args: [String: Any]) async throws -> Any
    {
      _ = try posingRig()
      let amounts = numbers(args, "amounts") ?? numbers(args, "amount") ?? []
      guard let first = amounts.first else { throw Failure("needs amount") }

      let posing = layout.posing
      posing.lean(first)

      // The poses on either side are read on the frame queue before the slider leans anything.
      for _ in 0 ..< 40 where posing.overrides.isEmpty
      {
        await settle(1)
      }

      let step = (args["seconds"] as? Double ?? 1.5) / Double(max(amounts.count, 1))
      for amount in amounts.dropFirst()
      {
        try? await Task.sleep(for: .seconds(step))
        posing.lean(amount)
      }

      let leaned = posing.overrides.count
      posing.endLean()
      await settle()
      return leaned
    }

    /// Moves every avar key of the posing character from one frame to another, as dragging its pose key in the dope
    /// sheet does.
    private func movePose(_ args: [String: Any]) async throws -> Any
    {
      let rig = try posingRig()
      guard let from = numbers(args, "from")?.first, let to = numbers(args, "to")?.first else { throw Failure("needs from and to") }

      layout.checkpoint("Moved Pose Keys")
      let moved = await onStage
      { stage -> Int in
        let prim = stage.GetPrimAtPath(Sdf.Path(rig.animation))
        guard prim.isValid else { return 0 }

        let start = Posing.animationTime(prim, from)
        let end = Posing.animationTime(prim, to)
        return Posing.avars(of: prim).splines.keys.filter { $0 != Posing.retime }.reduce(0)
        { count, avar in
          SceneEdit.moveKnots(stage,
                              rig.animation,
                              Posing.prefix + avar,
                              from: [start],
                              to: [end]) ? count + 1 : count
        }
      }
      layout.keyframes.changed(reload: false)
      await settle()
      return moved
    }

    private func needsMesh() throws -> EditMesh
    {
      guard layout.mode == .edit, let mesh = layout.mesh else { throw Failure("needs a mesh in edit mode, call edit first") }
      return mesh
    }

    private func handle(_ op: String,
                        _ args: [String: Any]) async throws -> Any
    {
      switch op
      {
        case "hello":
          return [
            "version": Akari.version,
            "socket": socketPath,
            "scene": layout.sceneURL?.path ?? "",
            "executable": Bundle.main.executablePath ?? "",
            "library": Lib.StageManager.libraryHome?.appendingPathComponent("AssetLibrary").path ?? "",
          ]
        case "console.run":
          return try await runInConsole(args)
        case "console.read":
          return try readConsole()
        case "console.stop":
          layout.console?.interrupt()
          return true
        case "status":
          layout.status = args["text"] as? String ?? ""
          return true
        #if os(macOS)
          case "ui.areas":
            return try pointerAreas()
          case "ui.tap":
            try await tap(at: numbers(args, "at") ?? [])
            return true
          case "ui.properties":
            return try await properties(index: args["index"] as? Int,
                                        value: args["value"] as? String,
                                        reset: args["reset"] as? Bool ?? false)
          case "ui.hand":
            return try await hand(args)
          case "ui.drop":
            return try await dropFile(string(args, "file"), at: numbers(args, "at") ?? [])
          case "ui.drag":
            return try await pointerDrag(from: numbers(args, "from") ?? [],
                                         to: numbers(args, "to") ?? [],
                                         seconds: args["seconds"] as? Double ?? 0.6,
                                         control: args["control"] as? Bool ?? false,
                                         cancel: args["cancel"] as? Bool ?? false)
        #endif
        case "stats":
          // What the fps counter shows, averaged over the last second.
          guard let stats = layout.driver?.snapshot() else { throw Failure("no viewport is drawing") }
          return [
            "fps": stats.framesPerSecond,
            "generatedFps": stats.generatedFramesPerSecond,
            "generation": stats.generation,
            "ms": stats.frameMilliseconds,
            "scale": stats.renderScale,
            "gpu": stats.gpuMilliseconds,
            "detail": stats.instanceDetail,
            "staticBuilds": stats.staticBuilds,
            "upscaling": stats.upscaling,
            "probesBaking": stats.probesBaking,
          ]
        case "passes":
          // The gpu time of each pass over the last second. Asking turns the timing on, and enabled false turns it off.
          guard let driver = layout.driver else { throw Failure("no viewport is drawing") }
          if args["enabled"] as? Bool == false
          {
            driver.stopPassTiming()
            return [[String: Any]]()
          }
          return driver.passTimes().map
          {
            [
              "name": $0.name,
              "ms": $0.milliseconds,
            ]
          }
        case "camera":
          // The script aims the view itself from here on.
          follow = false
          return try await viewCamera(args)
        case "preferences":
          return preferences(args)
        case "timeline":
          // Sets the frame range and rate the same way the timeline and the output properties do.
          guard let job = Self.renderJob else { throw Failure("no output properties to change") }

          if let start = numbers(args, "start")?.first { job.frameStart = Int(start.rounded()) }
          if let end = numbers(args, "end")?.first { job.frameEnd = Int(end.rounded()) }

          if let rate = numbers(args, "fps")?.first, rate > 0
          {
            let rounded = max(Int(rate.rounded()), 1)
            let base = abs(Double(rounded) / rate - 1) < 1e-6 ? 1 : Double(rounded) / rate
            job.customFrameRate = FrameRate.preset(fps: rounded, base: base) == nil
            job.fps = rounded
            job.fpsBase = base
          }

          // Slows down or speeds up the viewport's playback, where 1 is the stage's own rate.
          if let speed = numbers(args, "speed")?.first, speed > 0 { job.playbackSpeed = min(max(speed, 0.01), 16) }

          // Moves to a frame, and plays or stops.
          let playback = layout.keyframes.timeline?.playback
          if let frame = numbers(args, "frame")?.first
          {
            playback?.seek(to: frame)

            // without a window no frame is drawn to land the seek on, so the stage moves to its time here
            if playback == nil
            {
              let hydra = layout.hydra
              await onStage
              { stage in
                hydra.currentTimeCode = frame.rounded()
                Kraken.Modifiers.follow(stage, hydra.currentTimeCode)
              }
            }

            // The seek lands on a later frame of the renderer, and a key set right after it belongs on the new frame.
            for _ in 0 ..< 60 where abs(layout.hydra.currentTimeCode - frame.rounded()) > 1e-6
            {
              try? await Task.sleep(for: .milliseconds(16))
            }
            await settle()
          }
          if let play = args["play"] as? Bool { if play { playback?.play() } else { playback?.pause() } }

          return [
            "start": job.frameStart,
            "end": job.frameEnd,
            "fps": job.output.frameRate,
            "speed": job.playbackSpeed,
            "frame": playback?.frame ?? layout.hydra.currentTimeCode,
            "playing": layout.keyframes.timeline?.isPlaying ?? false,
          ]
        case "sun":
          // Sets the world tab's sun height, or its sun angle or azimuth in degrees.
          if let angle = numbers(args, "angle")?.first
          {
            layout.world.binding(.sunAngle).wrappedValue = min(max(angle, 0), 20)
          }

          if let azimuth = numbers(args, "azimuth")?.first
          {
            layout.world.binding(.sunAzimuth).wrappedValue = min(max(azimuth, -180), 180)
          }

          if (args["angle"] == nil && args["azimuth"] == nil) || args["height"] != nil
          {
            layout.world.binding(.sunHeight).wrappedValue = min(max(numbers(args, "height")?.first ?? 0.6, -1), 1)
          }

          return true
        case "world":
          // Returns the world tab's values and key states, first keying, unkeying or setting the one that `name`
          // labels.
          if let name = args["name"] as? String
          {
            guard let property = Kraken.WorldState.Property.all.first(where: { $0.label == name })
            else
            {
              let labels = Kraken.WorldState.Property.all.map(\.label)
              throw Failure("name is one of \(labels.joined(separator: ", "))")
            }

            if let value = numbers(args, "value")?.first { layout.world.binding(property).wrappedValue = value }
            if let key = args["key"] as? Bool
            {
              layout.keyframes.toggle(layout.world.target(property),
                                      keyed: !key)
            }
            await settle()
          }
          if let clouds = args["clouds"] as? Bool
          {
            layout.world.cloudsBinding.wrappedValue = clouds
            await settle()
          }

          var world: [String: Any] = Dictionary(uniqueKeysWithValues: Kraken.WorldState.Property.all.map
          {
            ($0.label, [
              "value": layout.world.binding($0).wrappedValue,
              "keys": "\(layout.world.keyState($0))",
            ] as [String: Any])
          })
          world["Clouds"] = layout.world.cloudsBinding.wrappedValue
          return world
        case "feature":
          guard let settings = layout.settings else { throw Failure("no render settings to change") }
          let features: [String: RenderFeatures] = [
            "ibl": .imageBasedLighting,
            "probes": .lightProbes,
            "shadows": .shadowMaps,
            "ssr": .screenSpaceReflections,
            "ssgi": .screenSpaceGI,
            "taa": .temporalAA,
            "bloom": .bloom,
            "dof": .depthOfField,
            "volumes": .volumetrics,
            "raytracing": .hardwareRayTracing,
            "dynamic": .dynamicResolution,
            "motionblur": .motionBlur,
          ]
          guard let feature = try features[string(args, "name")] else { throw Failure("feature is one of \(features.keys.sorted())") }
          let on = args["on"] as? Bool ?? true
          settings.edit { if on { $0.features.insert(feature) } else { $0.features.remove(feature) } }
          return on
        case "shadowpages":
          // Turns the shadow page store on or off, and answers with what it holds and how much it has restored so far.
          guard let settings = layout.settings else { throw Failure("no render settings to change") }
          if let on = args["on"] as? Bool { settings.edit { $0.streamsShadowPages = on } }
          let pages = layout.driver?.snapshot().shadowPages ?? .init()
          return [
            "on": settings.current.streamsShadowPages,
            "streams": pages.streams,
            "persists": pages.persists,
            "adopted": pages.adoptedPages,
            "stored": pages.storedPages,
            "captured": pages.capturedPages,
            "loaded": pages.loadedPages,
            "restored": pages.restoredPages,
            "waiting": pages.waitingPages,
            "drawn": pages.drawnPages,
            "shows": pages.restoresShow,
            "checked": pages.checkedTexels,
            "mismatched": pages.mismatchedTexels,
            "glassLoaded": pages.glassLoaded,
            "glassWritten": pages.glassWritten,
          ]
        case "sky":
          guard let settings = layout.settings else { throw Failure("no render settings to change") }
          let on = args["on"] as? Bool ?? true
          settings.edit { $0.light.showsSky = on }
          return on
        case "framegeneration":
          // Turns generated frames on or off, and answers with whether they are on.
          guard let settings = layout.settings else { throw Failure("no render settings to change") }
          if let on = args["on"] as? Bool { settings.edit { $0.generatesFrames = on } }
          return settings.current.generatesFrames
        case "upscaler":
          // Sets which upscaler the viewport uses, and answers with the one in use.
          guard let settings = layout.settings else { throw Failure("no render settings to change") }
          if let name = args["name"] as? String
          {
            guard let upscaler = Upscaler(rawValue: name)
            else
            {
              throw Failure("upscaler is one of \(Upscaler.allCases.map(\.rawValue).joined(separator: ", "))")
            }

            settings.edit { $0.upscaler = upscaler }
          }

          return settings.current.upscaler.rawValue
        case "renderer":
          // Names a hydra renderer to draw the viewport with. Either way, it answers with the one in use and the
          // choices.
          guard let settings = layout.settings else { throw Failure("no render settings to change") }
          if let id = args["id"] as? String
          {
            guard let picked = settings.renderers.first(where: { $0.id == id || $0.name == id })
            else
            {
              throw Failure("no renderer \(id), there's \(settings.renderers.map(\.id).joined(separator: ", "))")
            }

            settings.rendererSelection.wrappedValue = picked
          }

          return [
            "id": settings.renderer.id,
            "name": settings.renderer.name,
            "renderers": settings.renderers.map
            {
              [
                "id": $0.id,
                "name": $0.name,
              ]
            },
          ]
        case "session":
          // Edits go to the session layer, which is never saved.
          let on = args["on"] as? Bool ?? true
          let department = layout.department
          await onStage
          { stage in
            if on { stage.SetEditTarget(Kraken.Authoring.target(stage.GetSessionLayer())) }
            else { Kraken.Authoring.work(in: department, stage) }
          }

          return on
        case "dof":
          return try await depthOfField(args)
        case "follow":
          follow = args["on"] as? Bool ?? true
          if follow { layout.hydra.frameAll() }
          return follow
        case "new":
          return try await newScene(args)
        case "open":
          let url = try file(args, "path")
          await withCheckedContinuation
          { (done: CheckedContinuation<Void, Never>) in
            layout.replaceStage(with: url, asking: false) { done.resume() }
          }

          await settle()
          return try await stageInfo()
        case "reload":
          // Reads every file that changed on disk again, as the refresh button in the top bar does. Returns how many
          // files were left alone because they hold unsaved edits.
          guard let job = Self.renderJob else { throw Failure("no scene to reload") }

          let kept = await withCheckedContinuation
          { (done: CheckedContinuation<Int, Never>) in
            job.reloadStage { done.resume(returning: $0) }
          }
          for _ in 0 ..< 600 where job.reloadStatus.pending
          {
            await settle(1)
          }
          layout.posing.reload()
          await settle(6)
          return ["kept": kept]
        case "save":
          let path = try args["path"] == nil ? nil : file(args, "path").path
          if path == nil, layout.isUntitled { throw Failure("an untitled scene needs a path to save to") }
          if path == nil, layout.isShowcase { throw Failure("a showcase needs a path to save a copy to") }

          // Waits until the saved file is the open scene before answering.
          let saved = await withCheckedContinuation
          { (done: CheckedContinuation<Bool, Never>) in
            var answered = false
            layout.save(as: path)
            {
              // A save that takes longer than the wait still calls back later, and by then the wait has already
              // answered.
              guard !answered else { return }
              answered = true
              done.resume(returning: true)
            }

            // A failed save never calls back.
            Task
            { @MainActor in
              try? await Task.sleep(for: .seconds(30))
              if !answered
              {
                answered = true
                done.resume(returning: false)
              }
            }
          }

          if !saved { throw Failure("couldn't save, \(layout.status)") }
          await settle()
          return layout.sceneURL?.path ?? ""
        case "stage":
          if args.isEmpty { return try await stageInfo() }
          if args["upAxis"] != nil
            || args["defaultPrim"] != nil
            || args["doc"] != nil
          {
            layout.setStageMetadata(upAxis: args["upAxis"] as? String ?? "",
                                    defaultPrim: args["defaultPrim"] as? String ?? "",
                                    documentation: args["doc"] as? String ?? "")
          }
          if args["metersPerUnit"] != nil
            || args["kilogramsPerUnit"] != nil
            || args["timeCodesPerSecond"] != nil
          {
            layout.setStageUnits(metersPerUnit: args["metersPerUnit"] as? Double,
                                 kilogramsPerUnit: args["kilogramsPerUnit"] as? Double,
                                 timeCodesPerSecond: numbers(args, "timeCodesPerSecond")?.first)
          }
          await settle()
          return try await stageInfo()
        case "prims":
          let root = args["root"] as? String ?? "/"
          return await onStage
          { stage in
            stage.traverse().filter { root == "/" || $0.GetPath().string.hasPrefix(root + "/") }
              .map
              {
                [
                  "path": $0.GetPath().string,
                  "type": $0.typeName.string,
                ]
              }
          }
        case "get":
          return try await describe(needsPrim(args))
        case "add":
          return try await add(args)
        case "title.add":
          return try await addTitle(args)
        case "addtarget":
          // The group that a prim added with no parent goes into, or an empty path when nothing selected takes prims.
          guard userSelection.count == 1, let selected = userSelection.first else { return "" }

          return await onStage { Kraken.SceneEdit.takesNewPrims($0, selected) ? selected : "" }
        case "select":
          let paths = args["paths"] as? [String] ?? []
          if layout.mode == .edit { layout.exitEdit() }
          layout.select(paths)
          await settle()
          return layout.selection
        case "rename":
          let path = try await needsPrim(args)
          return try await rename(path, string(args, "name"))
        case "parent":
          let paths = args["paths"] as? [String] ?? []
          let parent = try string(args, "parent")
          guard !paths.isEmpty else { throw Failure("needs paths") }
          return try await reparent(paths, parent)
        case "remove":
          let paths = args["paths"] as? [String] ?? []
          if layout.mode == .edit { layout.exitEdit() }
          layout.select(paths)
          layout.deleteSelected()
          await settle()
          return true
        case "join":
          // The last path is the active one that everything joins into.
          if let paths = args["paths"] as? [String] { layout.select(paths) }
          layout.joinSelected()
          await settle()
          return [
            "selection": layout.selection,
            "status": layout.status,
          ]
        case "select.hierarchy":
          if let paths = args["paths"] as? [String] { layout.select(paths) }
          layout.selectHierarchy()
          await settle()
          return layout.selection
        case "transform":
          return try await transform(needsPrim(args), args)
        case "cursor":
          if let v = try optionalVector(args, "location") { layout.cursor = v * layout.unit }
          return json(layout.cursor / layout.unit)
        case "attr.set":
          return try await setAttribute(needsPrim(args), args)
        case "attr.get":
          let path = try await needsPrim(args)
          let name = try Tf.Token(string(args, "name"))
          let time = layout.hydra.currentTimeCode
          return await onStage
          { stage -> [Double] in
            let read = Kraken.SceneEdit.numbers(stage,
                                                path,
                                                name,
                                                time)
            guard read.isEmpty else { return read }

            // a shader input that isn't authored reads its node's default, the way the material tab shows it
            return Kraken.SceneEdit.definedDefault(stage, path, name) ?? read
          }
        case "material.shader":
          let material = try await needsPrim(args, "material")
          return await onStage
          { stage -> String in
            let prim = stage.GetPrimAtPath(Sdf.Path(material))
            guard prim.isA(.material) else { return "" }

            return Kraken.SceneEdit.surfaceShader(Pixar.UsdShadeMaterial(prim)).shader.GetPath().string
          }
        case "attr.menu":
          // runs what the right-click menu of a property does at the playhead, then says whether a reset found a
          // default, or for the key actions whether the property is still there
          let target = try await Kraken.KeyTarget(path: needsPrim(args), name: string(args, "name"))
          switch try string(args, "action")
          {
            case "key": layout.keyframes.insert(target)
            case "unkey": layout.keyframes.delete(target)
            case "clearKeys": layout.keyframes.clear(target)
            case "reset":
              let done = await withCheckedContinuation
              { (resumed: CheckedContinuation<Bool, Never>) in
                layout.keyframes.reset(target) { resumed.resume(returning: $0) }
              }
              await settle()
              return done
            default: throw Failure("action is one of key, unkey, clearKeys, reset")
          }
          await settle()
          let name = Tf.Token(target.name)
          return await onStage { $0.GetPrimAtPath(Sdf.Path(target.path)).GetAttribute(name).IsValid() }
        case "attr.text":
          return try await attributeText(needsPrim(args), string(args, "name"))
        case "prim.values":
          return try await panelValues(needsPrim(args))
        case "prim.set":
          let path = try await needsPrim(args)
          guard let value = args["value"] else { throw Failure("needs a value") }

          try await setPanelValue(path, string(args, "name"), value)
          return true
        case "token.set":
          let path = try await needsPrim(args)
          let name = try Tf.Token(string(args, "name"))
          let value = try Tf.Token(string(args, "value"))
          layout.checkpoint("Set \(name.string)")
          let wrote = await onStage { Kraken.SceneEdit.setToken($0, path, name, value) }
          if !wrote { throw Failure("couldn't set \(name.string)") }
          return true
        case "retype":
          let path = try await needsPrim(args)
          let type = try Tf.Token(string(args, "type"))
          layout.checkpoint("Change Type to \(type.string)")
          let done = await onStage
          { stage in
            Kraken.Authoring.edit(stage, path)
            { found, _ in
              var prim = found
              guard prim.SetTypeName(type) else { return false }

              // A prim that isn't xformable keeps no transform.
              if !prim.isA(.xformable)
              {
                _ = prim.RemoveProperty(Tf.Token("xformOp:transform"))
                _ = prim.RemoveProperty(Tf.Token("xformOpOrder"))
              }

              return true
            }
          }

          if !done { throw Failure("couldn't make \(path) a \(type.string)") }
          layout.primsChanged()
          return true
        case "material.new":
          return try await newMaterial(args)
        case "material.bind":
          let path = try await needsPrim(args)
          let material = try await needsPrim(args, "material")
          layout.checkpoint("Bind Material")
          let bound = await onStage { Kraken.SceneEdit.bindMaterial($0, path, material) }
          if !bound { throw Failure("couldn't bind \(material) to \(path)") }
          layout.inspector.reload()
          return true
        case "material.assign":
          _ = try needsMesh()
          let material = try await needsPrim(args, "material")
          layout.inspector.assign(material: material)
          await settle()
          return true
        case "material.hair":
          let shader = try await needsPrim(args, "shader")
          let on = args["on"] as? Bool ?? true
          let done = await onStage { Kraken.SceneEdit.setHair($0, shader, on) }
          await settle()
          return done
        case "material.set":
          return try await setMaterialInput(args)
        case "materials":
          return await onStage { Kraken.SceneEdit.materials($0) }
        case "variant.add":
          let path = try await needsPrim(args)
          layout.select([path])
          try layout.addVariant(set: string(args, "set"), variant: string(args, "variant"))
          await settle()
          return try await variants(path)
        case "variant.select":
          let path = try await needsPrim(args)
          try layout.selectVariant(set: string(args, "set"),
                                   variant: string(args, "variant"),
                                   on: path)
          await settle()
          return try await variants(path)
        case "variant.edit":
          let path = try await needsPrim(args)
          try layout.editVariant(set: string(args, "set"),
                                 variant: string(args, "variant"),
                                 on: path)
          await settle()
          return true
        case "variant.done":
          layout.editVariant(set: "", variant: nil)
          await settle()
          return true
        case "variants":
          return try await variants(needsPrim(args))
        case "animation":
          return try await animation(needsPrim(args))
        case "animation.play":
          return try await playClip(needsPrim(args),
                                    clip: string(args, "clip"))
        case "animation.retarget":
          return try await retarget(args)
        case "animation.plant":
          return try await plantFeet(args)
        case "animation.trace":
          return try await trace(args)
        case "animation.moments":
          return try await setMoments(args)
        case "editor":
          // Shows the ruler, the dope sheet, the spline editor, the console or the script editor under the viewport.
          let name = try string(args, "editor").lowercased()
          guard let timeline = layout.keyframes.timeline,
                let editor = Timeline.Editor.available.first(where: { $0.rawValue.lowercased() == name })
          else { throw Failure("editor is \(Timeline.Editor.available.map(\.rawValue).joined(separator: ", "))") }

          timeline.reveal(editor)
          await settle()
          return editor.rawValue
        #if os(macOS)
          case "ui.open": return try open(args)
          case "ui.splash": return splash(args)
        #endif
        case "ui.where":
          // The characters are measured on the stage, which takes a moment, so they come only when asked for.
          #if os(macOS)
            var places = try screenPlaces(in: window(args))
          #else
            var places = try screenPlaces(in: nil)
          #endif
          if args["characters"] as? Bool == true { places["characters"] = try await characterPlaces() }
          return places
        case "ui.project":
          // Where the middle of a prim's bounds shows on the screen, which is where to click it.
          return try await projected(string(args, "path"))
        case "ui.reveal":
          // Scrolls a named slider or a line of text fully into view so that ui.where gives its place.
          let revealed = try (args["label"] as? String).map(revealLabel) ?? revealSlider(string(args, "slider"))
          await settle()
          return revealed
        case "asset.place":
          return try await placeAsset(string(args, "name"))
        case "asset.import":
          let file = try file(args, "file")
          guard await AssetLibrary.shared.bringIn([file]) == 1 else { throw Failure("couldn't import \(file.lastPathComponent)") }

          return file.deletingPathExtension().lastPathComponent
        case "pose.start":
          return try await startPosing(args)
        case "rig":
          return try await rigging(args)
        case "pose.pick":
          let rig = try posingRig()
          let joints = try (args["joints"] as? [String] ?? []).map { try joint($0, rig) }
          if joints.isEmpty { layout.posing.deselectAll() }
          else
          {
            layout.posing.pick(joints,
                               extend: false)
          }
          await settle()
          return joints.count
        case "pose.key":
          return try await args["frames"] == nil ? keyPose(args) : keyPoses(args)
        case "pose.clip":
          // Saves the pose that a clip holds at the share `at` of its length into the library, and keys it at the
          // playhead when key is set.
          _ = try posingRig()
          let name = args["clip"] as? String ?? ""
          guard let clip = layout.posing.character?.clips.first(where: { $0.name == name })
          else { throw Failure("no clip \(name)") }

          let at = args["at"] as? Double ?? 0.5
          let pose = args["name"] as? String ?? name
          layout.posing.savePose(pose,
                                 clip: clip,
                                 time: clip.start + (clip.end - clip.start) * at)
          await settle(4)
          if args["key"] as? Bool == true
          {
            layout.posing.applyPose(Posing.identifier(pose))
            await settle(4)
          }
          return [
            "start": clip.start,
            "end": clip.end,
          ]
        case "pose.open":
          // Opens a clip into the avars to be shaped. `ease` sets how many frames a change eases over.
          _ = try posingRig()
          let name = try string(args, "clip")
          guard let clip = layout.posing.character?.clips.first(where: { $0.name == name })
          else { throw Failure("no clip \(name)") }

          layout.posing.adopt(clip)
          if let frames = numbers(args, "ease")?.first { layout.posing.easeOver = frames }
          await settle(6)
          return [
            "start": clip.start,
            "end": clip.end,
            "ease": layout.posing.easeOver,
          ]
        case "pose.save":
          // Saves the avars back over the clip that pose.open opened.
          _ = try posingRig()
          guard let edited = layout.posing.edited else { throw Failure("no clip is open, call pose.open first") }

          layout.posing.saveClip()
          await settle(6)
          return edited.name
        case "pose.bake":
          // Bakes the avars over a range of frames into a clip of its own, with or without what physics swings.
          _ = try posingRig()
          let name = try string(args, "name")
          guard let start = numbers(args, "start")?.first, let end = numbers(args, "end")?.first
          else { throw Failure("a bake needs a start and an end") }

          var baked: String?
          layout.posing.bake(name,
                             over: Int(start.rounded()) ... max(Int(end.rounded()), Int(start.rounded())),
                             physics: args["physics"] as? Bool ?? true) { baked = $0 }
          for _ in 0 ..< 1200 where baked == nil
          {
            try? await Task.sleep(for: .milliseconds(50))
          }
          guard let baked else { throw Failure("\(name) couldn't be baked") }

          return baked
        case "pose.between":
          return try await between(args)
        case "pose.body":
          return try await poseBody(args)
        case "pose.move":
          return try await movePose(args)
        case "pose.timing":
          // Steps, evens or smooths the keys, plants the picked hands and feet, or copies and pastes a pose, the way the
          // posing panel does.
          _ = try posingRig()
          let posing = layout.posing
          if let frames = numbers(args, "frames")?.first { posing.plantSpan = frames }
          switch try string(args, "do")
          {
            case "step": posing.interpolate(as: .held)
            case "even": posing.interpolate(as: .linear)
            case "smooth": posing.interpolate(as: .curve)
            case "key": posing.keyPose()
            case "plant": posing.plant()
            case "copy": posing.copyPose()
            case "paste": posing.pastePose()
            default: throw Failure("do is step, even, smooth, key, plant, copy or paste")
          }
          await settle(6)
          return layout.status
        case "joint":
          // Returns where a joint of the character stands in the world on this frame, as its clip poses it, in meters.
          let path = try await needsPrim(args)
          let name = (args["name"] as? String).flatMap { $0.isEmpty ? nil : $0 }
          let time = layout.hydra.currentTimeCode
          let u = layout.unit
          guard let found = await onStage({ Kraken.Animation.joint($0, at: path, named: name, time: time) })
          else { throw Failure(name.map { "\(path) has no joint \($0)" } ?? "\(path) isn't part of a usd skel character") }

          return [
            "name": found.name,
            "world": [
              found.world.x / u,
              found.world.y / u,
              found.world.z / u,
            ],
          ] as [String: Any]
        case "edit":
          return try await beginEdit(needsPrim(args))
        case "object":
          if layout.mode == .edit { layout.exitEdit() }
          await settle()
          return true
        case "mesh":
          return try snapshot(needsMesh())
        case "mesh.select":
          return try selectElements(args)
        case "mesh.shade":
          return try await shadeMesh(args)
        case "mesh.apply":
          return try await applyModifiers(args)
        case "mesh.op":
          return try await meshOp(string(args, "op"), args)
        case "mesh.import":
          return try await importMesh(args)
        case "mesh.remesh":
          return try await remesh(args)
        case "mesh.decimate":
          return try await decimate(args)
        case "mesh.data":
          return try await meshData(needsPrim(args))
        case "mesh.write":
          return try await writeMesh(args)
        case "view":
          try view(string(args, "view"))
          return true
        case "tab":
          let name = try string(args, "tab")
          guard let tab = Kraken.Layout.Tab.allCases.first(where: { $0.rawValue.lowercased() == name.lowercased() })
          else { throw Failure("no tab \(name)") }
          layout.open(tab)
          return tab.rawValue
        case "material.info":
          return materialInfo()
        case let op where op.hasPrefix("cloth."):
          return try await cloth(String(op.dropFirst("cloth.".count)), args)
        case let op where op.hasPrefix("groom."):
          return try await groom(String(op.dropFirst("groom.".count)), args)
        case let op where op.hasPrefix("uv."):
          return try await uvs(String(op.dropFirst("uv.".count)), args)
        case let op where op.hasPrefix("image."):
          return try images(String(op.dropFirst("image.".count)), args)
        case let op where op.hasPrefix("paint."):
          return try await paint(String(op.dropFirst("paint.".count)), args)
        case let op where op.hasPrefix("sequence."):
          return try await sequence(String(op.dropFirst("sequence.".count)), args)
        case let op where op.hasPrefix("nodes."):
          return try await nodes(String(op.dropFirst("nodes.".count)), args)
        case "sculpt.load":
          return try await loadSculpt(args)
        case "sculpt.stroke":
          return try sculptStroke(args)
        case "sculpt.fill":
          return try sculptFill(args)
        case "sculpt.tool":
          return try sculptTool(args)
        case "sculpt.box":
          return try sculptBox(args)
        case "sculpt.transform":
          return try sculptTransform(args)
        case "sculpt.smooth":
          guard layout.sculpt.primPath != nil else { throw Failure("no sculpt is open, use sculpt.load first") }

          for _ in 0 ..< max(Int(args["times"] as? Double ?? Double(args["times"] as? Int ?? 1)), 1)
          {
            layout.sculpt.smoothAll()
          }
          return true
        case "sculpt.save":
          // The clay is built here and authored on the stage's queue, which the following wait drains, so a script
          // reads the sculpted mesh straight back.
          let sculpt = layout.sculpt
          guard let path = sculpt.primPath else { throw Failure("no sculpt is open") }

          sculpt.writeNow(now: true)
          _ = await onStage { _ in true }
          await settle()
          return sculpt.primPath ?? path
        case "shading":
          let modes: [String: ViewportShading] = [
            "solid": .solid,
            "material": .materialPreview,
            "rendered": .rendered,
            "wireframe": .wireframe,
          ]
          guard let mode = try modes[string(args, "mode")] else { throw Failure("shading is solid, material, rendered or wireframe") }
          layout.setShading(mode)
          return true
        case "shading.sky":
          try pickSky(args)
          return true
        case "viewport.show":
          try showParts(args)
          return true
        case "undo":
          layout.undo()
          await settle()
          return true
        case "redo":
          layout.redo()
          await settle()
          return true
        case "history":
          // Returns the action names in both chains, newest first, once every queued edit has landed.
          let history = layout.history
          let snapshot = await onStage
          { _ in
            history.settle()
            return History.Snapshot(done: history.done?.chain.map(\.name) ?? [],
                                    undone: history.undone?.chain.map(\.name) ?? [])
          }

          return [
            "done": snapshot.done,
            "undone": snapshot.undone,
          ]
        case "log":
          // Returns the newest reports on the message bus, optionally only those at a given level or worse.
          let levels: [String: MessageBus.Level] = [
            "info": .info,
            "warning": .warning,
            "error": .error,
          ]
          let level = levels[args["level"] as? String ?? "info"] ?? .info
          let count = numbers(args, "count")?.first.map { Int($0) } ?? 50

          MessageBus.shared.collectUSD()

          return MessageBus.shared.reports.filter { $0.level >= level }.suffix(count).map
          {
            [
              "topic": $0.topic.rawValue,
              "level": "\($0.level)",
              "text": $0.text,
              "count": $0.count,
            ]
          }
        case "game.state":
          return "\(layout.game.state)"
        case "game.play":
          if let start = args["from"] as? String { try await startGame(from: start) }
          if let name = args["saved"] as? String { try continueGame(from: name) }
          return try await playGame(caller: args["script"] as? String)
        case "game.starts":
          return await gameStarts()
        case "game.startPoint":
          if let name = args["name"] as? String { try await startGame(from: name) }
          return layout.game.startPoint ?? ""
        case "game.saves":
          layout.game.findSaves()
          return layout.game.saves.map(\.name)
        case "game.spawn":
          return try await spawn(args)
        case "game.command":
          guard layout.game.isRunning else { throw Failure("no game is running") }
          if let values = args["values"] as? [String: Double] { layout.game.values = values }
          try layout.game.apply([gameCommand(args)])
          return true
        case "game.pause":
          layout.game.pause()
          return "\(layout.game.state)"
        case "game.stop":
          layout.game.stop()
          return "\(layout.game.state)"
        case "game.fullscreen":
          // On fills the screen with the running game, off puts it back in its window, and none toggles it.
          if let on = args["on"] as? Bool { layout.game.setFullscreen(on) } else { layout.game.toggleFullscreen() }
          return layout.game.fullscreen
        case "game.frame":
          return try await gameFrame(args)
        case "game.entity":
          let path = try string(args, "path")
          guard let report = layout.game.report(path) else { throw Failure("the game doesn't move \(path)") }
          return json(report)
        case "game.home":
          let path = try string(args, "path")
          guard let home = layout.game.home(of: path) else { throw Failure("the game doesn't move \(path)") }
          return [
            "position": json(home.position),
            "rotation": json(home.rotation),
          ]
        case "game.input":
          return try gameInput(args)
        case "game.hud":
          return shown(layout.game.hud)
        default:
          throw Failure("unknown op \(op)")
      }
    }

    /// Reads the places the open scene lets play start from.
    private func gameStarts() async -> [String]
    {
      let layout = layout
      return await withCheckedContinuation
      { answer in
        layout.onStage { stage in answer.resume(returning: GameStage.starts(stage)) }
      }
    }

    /// Picks the place that play starts from, and an empty name goes back to where the scene has the player.
    private func startGame(from name: String) async throws
    {
      let starts = await gameStarts()
      guard name.isEmpty || starts.contains(name)
      else
      {
        throw Failure("no start is named \(name), the scene has \(starts.isEmpty ? "none" : starts.joined(separator: ", "))")
      }

      layout.game.startPoint = name.isEmpty ? nil : name
    }

    /// Picks the saved game that play goes on from, and an empty name goes back to starting over.
    private func continueGame(from name: String) throws
    {
      let game = layout.game
      game.findSaves()
      let save = game.saves.first { $0.name == name }
      guard name.isEmpty || save != nil
      else
      {
        let names = game.saves.map(\.name).joined(separator: ", ")
        throw Failure("no saved game is named \(name), the scene has \(names.isEmpty ? "none" : names)")
      }

      if save != nil { game.startPoint = nil }
      game.continued = save
    }

    /// Puts models into the running game and answers with their paths, and with the behaviors that prims in them name.
    private func spawn(_ args: [String: Any]) async throws -> Any
    {
      let game = layout.game
      guard game.isRunning else { throw Failure("no game is running") }

      let asset: LibraryAsset
      do
      {
        asset = try await modelToSpawn(args["asset"] as? String ?? "")
      }
      catch let failure as Failure
      {
        // A wrong name is worth a warning, and not the end of the game.
        game.tell("Nothing was spawned: \(failure.message)")
        return Self.nothingSpawned
      }
      let places = (args["at"] as? [[Double]] ?? []).filter { $0.count == 3 }.map { SIMD3($0[0], $0[1], $0[2]) }
      let turn = try optionalVector(args, "rotation") ?? .zero
      let paths = await game.spawn(places.map
      { place in
        GameSession.Order(asset: asset,
                          name: args["name"] as? String,
                          position: place,
                          rotation: turn)
      })
      guard paths.count == places.count else { return Self.nothingSpawned }

      return [
        "paths": paths,
        "behaviors": game.behaviors.filter
        { path, _ in
          paths.contains { path == $0 || GameStage.isAncestor($0, of: path) }
        },
      ]
    }

    /// What a script hears when no model got into the game.
    private static let nothingSpawned: [String: Any] = [
      "paths": [String](),
      "behaviors": [String: String](),
    ]

    /// Finds a model by its name in the asset library, or by its file beside the scene or anywhere else.
    private func modelToSpawn(_ name: String) async throws -> LibraryAsset
    {
      guard !name.isEmpty else { throw Failure("no model was picked") }
      guard (name as NSString).pathExtension.hasPrefix("usd") else { return try await model(named: name) }

      let file = GameSave.Spawn.locate((name as NSString).expandingTildeInPath,
                                       from: layout.sceneURL?.deletingLastPathComponent())
      if let known = spawnable[file] { return known }

      let found = await Task.detached { AssetScan.describe(file) }.value
      guard let asset = found.first(where: { $0.kind == .model }) else { throw Failure("no model in \(file.path)") }

      spawnable[file] = asset
      return asset
    }

    /// Opens the game tab and plays the stage, answering once the game runs.
    private func playGame(caller: String?) async throws -> Any
    {
      let game = layout.game
      guard game.isAvailable else { throw Failure("games need Godot, which runs on the Mac for now") }

      if layout.tab != .game { layout.open(.game) }
      game.play(caller: caller.map { URL(fileURLWithPath: $0) })
      while game.state == .starting || game.awaitsScript
      {
        await game.nextFrame()
      }

      guard game.isRunning else { throw Failure(game.status.isEmpty ? "the game didn't start" : game.status) }
      return "\(game.state)"
    }

    /// Carries out what a script asked of the last frame, waits for the next one, then tells the script about it.
    private func gameFrame(_ args: [String: Any]) async throws -> Any
    {
      let game = layout.game
      if let values = args["values"] as? [String: Double] { game.values = values }
      try game.apply((args["commands"] as? [[String: Any]] ?? []).map(gameCommand))
      let hud = (args["hud"] as? [String: Any]).map(gameHUD)
      game.show(hud, hasSeenFrame: args["first"] as? Bool != true)
      if hud != nil
      {
        layout.engine.overlayMark = game.hud.mark
        layout.engine.overlayPoints = game.hud.bars.map(\.at)
      }
      await game.nextFrame()

      guard game.isRunning else { return ["state": "\(game.state)"] }

      let controls = Game.Runtime.shared.takeControls()
      let watched = args["watch"] as? [String] ?? []
      let feeling = Set(args["feel"] as? [String] ?? [])
      var entities: [String: Any] = [:]
      for path in watched
      {
        guard var report = game.report(path, taking: true) else { continue }

        // only looked for when a script asks, since it searches the whole scene around the prim
        if feeling.contains(path)
        {
          report.touching = Array(Set(report.touching).union(Game.Runtime.shared.overlapping(path)))
        }
        entities[path] = json(report)
      }

      var reply: [String: Any] = [
        "state": "\(game.state)",
        "frame": game.frame,
        "time": game.time,
        "streaming": layout.engine.labfx.isStreaming,
        "held": Array(controls.held),
        "pressed": Array(controls.pressed),
        "mouse": [
          controls.mouse.x,
          controls.mouse.y,
        ],
        "entities": entities,
      ]

      // Who each looker sees now, for the ones a script asked about.
      if let lookers = args["sight"] as? [String: [String]]
      {
        reply["sight"] = Dictionary(uniqueKeysWithValues: lookers.map
        { path, others in
          (path, Game.Runtime.shared.sees(path, others))
        })
      }

      if let pad = controls.pad
      {
        reply["pad"] = [
          "family": pad.family.rawValue,
          "left": [
            pad.left.x,
            pad.left.y,
          ],
          "right": [
            pad.right.x,
            pad.right.y,
          ],
        ] as [String: Any]
      }

      // The script learns which prims run which behaviors once, on its first frame.
      // It also takes over the numbers of the saved game it goes on from, and how long that had been played.
      if args["first"] as? Bool == true
      {
        reply["behaviors"] = game.behaviors
        reply["values"] = game.values
        reply["before"] = game.timePlayedBefore
      }
      return reply
    }

    private func json(_ report: GameSession.Report) -> [String: Any]
    {
      var out: [String: Any] = [
        "position": json(report.position),
        "rotation": json(report.rotation),
        "velocity": json(report.velocity),
        "touching": report.touching,
      ]

      // What its rig plays, for a script that times hits and dodges by its clips.
      if let animation = report.animation
      {
        out["clip"] = animation.clip ?? ""
        out["clipTime"] = animation.time
        out["clipLength"] = animation.length
        out["events"] = animation.events
        out["sockets"] = animation.sockets.mapValues { json($0) }
      }

      return out
    }

    private func gameCommand(_ args: [String: Any]) throws -> GameSession.Command
    {
      // The game wide commands name no prim.
      switch try string(args, "op")
      {
        case "hitstop":
          return .hitStop(seconds: args["seconds"] as? Double ?? 0,
                          scale: args["scale"] as? Double ?? 0.05,
                          ease: args["ease"] as? Double ?? 0)
        case "shake":
          return .shake(args["amount"] as? Double ?? 0)
        case "punch":
          return .punch(args["amount"] as? Double ?? 0)
        case "sound":
          // a node with no file yet stays quiet, since failing here would end the whole game's script
          return .sound(GameSound.Clip(file: args["file"] as? String ?? "",
                                       place: numbers(args, "at").flatMap
                                       {
                                         $0.count == 3 ? SIMD3($0[0], $0[1], $0[2]) : nil
                                       },
                                       volume: args["volume"] as? Double ?? 1,
                                       pitch: args["pitch"] as? Double ?? 1,
                                       delay: args["delay"] as? Double ?? 0))
        case "music":
          let fade = args["fade"] as? Double ?? 1
          guard let file = args["file"] as? String else { return .music(nil, fade: fade) }

          let loop = numbers(args, "loop") ?? []
          return .music(GameSound.Music(file: file,
                                        volume: args["volume"] as? Double ?? 1,
                                        start: args["from"] as? Double ?? 0,
                                        loop: loop.count == 2
                                          && loop[1] > loop[0] ? loop[0] ... loop[1] : nil,
                                        fade: fade),
                        fade: fade)
        case "strike":
          return .strike(args["azimuth"] as? Double)
        case "wind":
          return .wind(args["strength"] as? Double ?? 1)
        case "save":
          return .save(args["name"] as? String ?? GameSave.Slot.usual)
        case "autosave":
          return .autosave(args["value"] as? Bool ?? true)
        case "keep":
          return .keep
        case "settings":
          return .settings(args["prim"] as? String,
                           toward: args["toward"] as? String,
                           share: args["share"] as? Double ?? 0)
        default:
          break
      }

      let path = try string(args, "path")
      switch try string(args, "op")
      {
        case "place":
          return try .place(path,
                            position: optionalVector(args, "position"),
                            rotation: optionalVector(args, "rotation"))
        case "move":
          return try .move(path,
                           by: vector(args, "by"))
        case "turn":
          return try .turn(path,
                           by: vector(args, "by"))
        case "velocity":
          return try .velocity(path,
                               vector(args, "value"))
        case "push":
          return try .push(path,
                           impulse: vector(args, "impulse"))
        case "lock":
          return .lock(path,
                       on: args["target"] as? String,
                       height: args["height"] as? Double ?? 1.5,
                       room: args["room"] as? Double ?? 0)
        case "recenter":
          return .recenter(path, atOnce: args["atOnce"] as? Bool ?? false)
        case "film":
          return try .film(path,
                           from: args["from"] == nil ? nil : vector(args, "from"),
                           at: args["at"] == nil ? nil : vector(args, "at"),
                           over: args["seconds"] as? Double ?? 0)
        case "steer":
          return .steer(path,
                        walk: args["walk"] as? Double ?? 1,
                        turn: args["turn"] as? Double ?? 1,
                        accel: args["accel"] as? Double,
                        facesWalk: args["facesWalk"] as? Bool)
        case "drive":
          return try .drive(path,
                            course: args["course"] == nil ? nil : vector(args, "course"),
                            focus: args["focus"] as? String,
                            speed: args["speed"] as? Double)
        case "play":
          return .play(path,
                       clip: args["clip"] as? String ?? "",
                       fade: args["fade"] as? Double ?? 0.15,
                       speed: args["speed"] as? Double ?? 1,
                       loops: args["loops"] as? Bool ?? false)
        case "clipSpeed":
          return .clipSpeed(path,
                            args["speed"] as? Double ?? 1)
        case "blend":
          return .blend(path,
                        clips: args["clips"] as? [String: Double] ?? [:],
                        cycles: args["cycles"] as? Double ?? 1,
                        fade: args["fade"] as? Double ?? 0.25)
        case "layer":
          return .layer(path,
                        clip: args["clip"] as? String,
                        over: args["over"] as? String ?? "Spine",
                        fade: args["fade"] as? Double ?? 0.15,
                        loops: args["loops"] as? Bool ?? false)
        case "mount":
          return try .mount(path,
                            joint: string(args, "joint"),
                            at: args["at"] as? String,
                            fade: args["fade"] as? Double ?? 0.1)
        case "ride":
          return .ride(path,
                       on: args["on"] as? String,
                       socket: args["socket"] as? String ?? "")
        case "limp":
          let push = args["push"] as? [Double] ?? []
          return .limp(path,
                       args["value"] as? Bool ?? true,
                       push: push.count == 3 ? SIMD3(push[0], push[1], push[2]) : .zero)
        case "solid":
          return .solid(path,
                        args["value"] as? Bool ?? true)
        case "despawn":
          return .despawn(path)
        case "visible":
          return .visible(path,
                          args["value"] as? Bool ?? true)
        case let other:
          throw Failure("unknown game command \(other)")
      }
    }

    /// Presses or releases a key or mouse button in the running game, the way the viewport hands the player's own input
    /// to it, so a scripted run plays exactly as a person would.
    private func gameInput(_ args: [String: Any]) throws -> String
    {
      guard layout.game.state == .playing else { throw Failure("the game isn't playing") }

      let pressed = args["pressed"] as? Bool ?? true
      if let button = args["button"] as? Int
      {
        Game.Runtime.shared.send(.mouseButton(button,
                                              pressed: pressed))
      }
      else
      {
        // letters go by their capitals
        let key = try string(args, "key")
        Game.Runtime.shared.send(.key(key.count == 1 ? key.uppercased() : key,
                                      pressed: pressed))
      }

      return "ok"
    }

    /// Returns what the game shows over the viewport now, for a check that reads it back.
    private func shown(_ hud: GameSession.HUD) -> [String: Any]
    {
      func meter(_ meter: GameSession.HUD.Meter?) -> Any
      {
        guard let meter else { return NSNull() }

        return [
          "label": meter.label,
          "value": meter.value,
        ]
      }

      return [
        "meters": hud.meters.map(meter),
        "boss": meter(hud.boss),
        "posture": meter(hud.posture),
        "banner": hud.banner?.text ?? "",
        "caption": hud.caption,
        "flash": hud.flash?.w ?? 0,
      ]
    }

    /// Returns what a script shows over the game. A missing color is white.
    private func gameHUD(_ args: [String: Any]) -> GameSession.HUD
    {
      func color(_ value: Any?) -> SIMD3<Double>
      {
        let rgb = value as? [Double] ?? []
        return rgb.count == 3 ? SIMD3(rgb[0], rgb[1], rgb[2]) : .one
      }

      func meter(_ value: Any?) -> GameSession.HUD.Meter?
      {
        guard let meter = value as? [String: Any] else { return nil }

        return GameSession.HUD.Meter(label: meter["label"] as? String ?? "",
                                     value: meter["value"] as? Double ?? 0,
                                     color: color(meter["color"]),
                                     trail: meter["trail"] as? Double ?? 0,
                                     length: meter["length"] as? Double ?? 1,
                                     note: meter["note"] as? String ?? "")
      }

      var hud = GameSession.HUD()
      hud.slots = (args["slots"] as? [[String: Any]] ?? []).compactMap
      { slot in
        guard let place = (slot["place"] as? String).flatMap(GameSession.HUD.Slot.Place.init) else { return nil }

        return GameSession.HUD.Slot(place: place,
                                    icon: (slot["icon"] as? String).flatMap(GameSession.HUD.Slot.Icon.init) ?? .none,
                                    count: slot["count"] as? Int,
                                    isLit: slot["lit"] as? Bool ?? true)
      }
      if let mark = args["mark"] as? [Double], mark.count == 3
      {
        hud.mark = SIMD3(mark[0],
                         mark[1],
                         mark[2])
      }
      hud.bars = (args["bars"] as? [[Double]] ?? []).filter { $0.count == 5 }.map
      { bar in
        GameSession.HUD.Bar(at: SIMD3(bar[0], bar[1], bar[2]),
                            value: bar[3],
                            trail: bar[4])
      }
      hud.meters = (args["meters"] as? [Any] ?? []).compactMap(meter)
      hud.boss = meter(args["boss"])
      hud.posture = meter(args["posture"])
      if let flash = args["flash"] as? [Double], flash.count == 4
      {
        hud.flash = SIMD4(flash[0],
                          flash[1],
                          flash[2],
                          flash[3])
      }
      hud.caption = args["caption"] as? String ?? ""
      hud.runes = args["runes"] as? Int
      hud.gained = args["gained"] as? Int ?? 0
      hud.curtain = args["curtain"] as? Double ?? 0
      hud.dark = args["dark"] as? Double ?? 0
      hud.controls = (args["controls"] as? [[String: Any]] ?? []).map
      { control in
        GameSession.HUD.Control(keys: control["keys"] as? [String] ?? [],
                                action: control["action"] as? String ?? "")
      }
      if let banner = args["banner"] as? [String: Any]
      {
        hud.banner = GameSession.HUD.Banner(text: banner["text"] as? String ?? "",
                                            color: color(banner["color"]),
                                            subtitle: banner["subtitle"] as? String ?? "",
                                            shown: banner["shown"] as? Double ?? 1)
      }

      func notice(_ value: Any?) -> GameSession.HUD.Notice?
      {
        guard let notice = value as? [String: Any] else { return nil }

        return GameSession.HUD.Notice(text: notice["text"] as? String ?? "",
                                      key: notice["key"] as? String ?? "",
                                      icon: (notice["icon"] as? String).flatMap(GameSession.HUD.Slot.Icon.init) ?? .none,
                                      shown: notice["shown"] as? Double ?? 1)
      }

      if let menu = args["menu"] as? [String: Any]
      {
        hud.menu = GameSession.HUD.Menu(title: menu["title"] as? String ?? "",
                                        subtitle: menu["subtitle"] as? String ?? "",
                                        rows: (menu["rows"] as? [[String: Any]] ?? []).map
                                        { row in
                                          GameSession.HUD.Menu.Row(text: row["text"] as? String ?? "",
                                                                   value: row["value"] as? String ?? "",
                                                                   next: row["next"] as? String ?? "",
                                                                   isOpen: row["open"] as? Bool ?? true)
                                        },
                                        picked: menu["picked"] as? Int ?? 0,
                                        note: menu["note"] as? String ?? "",
                                        shown: menu["shown"] as? Double ?? 1)
      }

      hud.prompt = notice(args["prompt"])
      hud.item = notice(args["item"])

      return hud
    }

    private func stageInfo() async throws -> [String: Any]
    {
      let info = await onStage
      { stage -> [String] in
        let home = stage.GetDefaultPrim()
        return [
          UsdGeom.getUpAxis(for: stage) == .z ? "Z" : "Y",
          home.isValid ? home.GetPath().string : "",
          String(UsdGeom.getMetersPerUnit(for: stage)),
          String(Pixar.HdAkariStageKilogramsPerUnit(stage)),
          String(stage.GetTimeCodesPerSecond()),
        ]
      }

      return [
        "upAxis": info[0],
        "defaultPrim": info[1],
        "metersPerUnit": Double(info[2]) ?? 1,
        "kilogramsPerUnit": Double(info[3]) ?? 1,
        "timeCodesPerSecond": Double(info[4]) ?? 24,
        "selection": layout.selection,
        "path": layout.sceneURL?.path ?? "",
      ]
    }

    /// Does File > New with the starter prims removed.
    private func newScene(_ args: [String: Any]) async throws -> Any
    {
      await withCheckedContinuation
      { (done: CheckedContinuation<Void, Never>) in
        layout.replaceStage(with: nil, asking: false) { done.resume() }
      }

      await settle()
      if !(args["keep"] as? Bool ?? false)
      {
        let roots = await onStage { stage in Kraken.SceneEdit.children(stage.GetPseudoRoot()).map { $0.GetPath().string } }
        layout.select(roots)
        layout.deleteSelected()
        await settle()
      }

      if let up = args["upAxis"] as? String
      {
        layout.setStageMetadata(upAxis: up)
        await settle()
      }

      layout.cursor = .zero
      return try await stageInfo()
    }

    private func describe(_ path: String) async throws -> [String: Any]
    {
      let time = layout.hydra.currentTimeCode
      let read = await onStage
      { stage -> (String, [Double]?, String, [String]) in
        let prim = stage.GetPrimAtPath(Sdf.Path(path))
        let placed = Layout.placement(stage, path, time)
        let parts = placed.map
        { p -> [Double] in
          let (t, r, s) = Inspector.euler(p.local)
          return [
            t.x,
            t.y,
            t.z,
            r.x,
            r.y,
            r.z,
            s.x,
            s.y,
            s.z,
          ]
        }

        let material = Kraken.SceneEdit.boundMaterial(prim).map { $0.GetPrim().GetPath().string } ?? ""
        let children = Kraken.SceneEdit.children(prim).map { $0.GetPath().string }
        return (prim.typeName.string, parts, material, children)
      }

      var info: [String: Any] = [
        "path": path,
        "type": read.0,
        "material": read.2,
        "children": read.3,
      ]
      if let p = read.1
      {
        let u = layout.unit
        info["location"] = [
          p[0] / u,
          p[1] / u,
          p[2] / u,
        ]
        info["rotation"] = [
          p[3],
          p[4],
          p[5],
        ]
        info["scale"] = [
          p[6],
          p[7],
          p[8],
        ]
      }

      return info
    }

    /// Adds a primitive, then renames and parents it with the ui's own operations.
    private func addTitle(_ args: [String: Any]) async throws -> Any
    {
      let word = try string(args, "kind")
      guard let kind = Akari.Title.Kind(rawValue: word.capitalized)
      else
      {
        throw Failure("unknown title \(word), one of \(Akari.Title.Kind.allCases.map(\.rawValue).joined(separator: ", "))")
      }

      let name = args["name"] as? String
      let text = args["text"] as? String
      let image = try args["image"] == nil ? nil : file(args, "image")
      layout.checkpoint("Add \(kind.rawValue) Title")

      let path = await onStage
      { stage in
        let path = Kraken.SceneEdit.addTitle(stage, kind, named: name)
        if let text
        {
          Kraken.Authoring.edit(stage, path)
          { prim, _ in
            prim.akari.title.text = text
            return true
          }
        }
        if let image { Kraken.SceneEdit.setTitleImage(stage, path, image) }
        return path
      }
      layout.primsChanged()
      return path
    }

    private func add(_ args: [String: Any]) async throws -> Any
    {
      let word = try string(args, "kind").lowercased()
      guard let kind = AddKind.allCases.first(where: { $0.rawValue == word || $0.name.lowercased() == word })
      else
      {
        throw Failure("unknown kind \(word), one of \(AddKind.allCases.map(\.rawValue).joined(separator: ", "))")
      }

      var options = AddOptions()
      if let o = args["options"] as? [String: Any]
      {
        func f(_ key: String) -> Float?
        {
          (o[key] as? Double).map(Float.init) ?? (o[key] as? Int).map(Float.init)
        }
        func i(_ key: String) -> Int?
        {
          (o[key] as? Int) ?? (o[key] as? Double).flatMap { Int(exactly: $0.rounded()) }
        }
        options.radius = f("radius") ?? options.radius
        options.depth = f("depth") ?? options.depth
        options.size = f("size") ?? options.size
        options.vertices = i("vertices") ?? options.vertices
        options.rings = i("rings") ?? options.rings
        options.subdivisions = i("subdivisions") ?? options.subdivisions
        options.cuts = i("cuts") ?? options.cuts
        options.majorRadius = f("majorRadius") ?? options.majorRadius
        options.minorRadius = f("minorRadius") ?? options.minorRadius
        options.majorSegments = i("majorSegments") ?? options.majorSegments
        options.minorSegments = i("minorSegments") ?? options.minorSegments
      }

      // Sizes are in meters, but the stage units may not be.
      let u = Float(layout.unit)
      options.radius *= u
      options.depth *= u
      options.size *= u
      options.majorRadius *= u
      options.minorRadius *= u
      let parent = args["parent"] as? String
      if let parent, parent != "/", await !exists(parent) { throw Failure("\(parent) isn't on the stage") }
      let saved = layout.cursor
      if let at = try optionalVector(args, "location") { layout.cursor = at * layout.unit }
      defer { layout.cursor = saved }
      let before = layout.active
      // Like shift+a, a prim with no parent goes inside the group that the user had selected when the script started,
      // unless the script asks for it not to.
      let follows = args["followsSelection"] as? Bool ?? true
      layout.add(kind,
                 options: options,
                 under: parent,
                 context: follows ? userSelection : [])
      await settle()
      guard var path = layout.active, path != before else { throw Failure("couldn't add \(word)") }
      if let name = args["name"] as? String, !name.isEmpty, !path.hasSuffix("/" + name)
      {
        path = try await rename(path, name)
      }

      layout.select([path])
      await settle()
      let made = path
      let type = await onStage { $0.GetPrimAtPath(Sdf.Path(made)).typeName.string }
      return [
        "path": made,
        "type": type,
      ]
    }

    private func rename(_ path: String,
                        _ name: String) async throws -> String
    {
      let renamed = await withCheckedContinuation
      { (done: CheckedContinuation<String?, Never>) in
        var answered = false
        layout.rename(path, to: name)
        { new in
          answered = true
          done.resume(returning: new)
        }

        // A failed rename never calls back, so give up once it would have landed.
        Task
        { @MainActor in
          await self.settle(6)
          if !answered
          {
            answered = true
            done.resume(returning: nil)
          }
        }
      }

      guard let renamed else { throw Failure("couldn't rename \(path) to \(name)") }
      await settle()
      return renamed
    }

    private func reparent(_ paths: [String],
                          _ parent: String) async throws -> [String]
    {
      if parent != "/", await !exists(parent) { throw Failure("\(parent) isn't on the stage") }
      if layout.mode == .edit { layout.exitEdit() }
      layout.select(paths)
      await settle()
      let moved = await withCheckedContinuation
      { (done: CheckedContinuation<[String], Never>) in
        layout.parentSelected(to: parent) { done.resume(returning: $0) }
      }

      guard moved.count == paths.count else { throw Failure("couldn't parent \(paths.joined(separator: ", ")) to \(parent)") }
      await settle()
      return moved
    }

    /// Sets the location in meters, the rotation in degrees and the scale, keeping any that are left out.
    private func transform(_ path: String,
                           _ args: [String: Any]) async throws -> Any
    {
      if layout.mode == .edit { layout.exitEdit() }
      let time = layout.hydra.currentTimeCode
      guard let placement = await onStage({ Layout.placement($0, path, time) }) else { throw Failure("\(path) has no transform") }
      var (t, r, s) = Inspector.euler(placement.local)
      if let v = try optionalVector(args, "location") { t = v * layout.unit }
      if let v = try optionalVector(args, "rotation") { r = v }
      if let v = try optionalVector(args, "scale") { s = v }
      layout.checkpoint("Transform")
      layout.setLocals([path: Inspector.compose(t, r, s)])
      await settle()
      layout.inspector.reload()
      return try await describe(path)
    }

    /// Returns a value that was sent as true or false. The numbers 0 and 1 turn into those as well when they are cast, so
    /// what the number was made from has to tell.
    private func truth(_ value: Any?) -> Bool?
    {
      guard let number = value as? NSNumber, String(cString: number.objCType) == "c" else { return nil }

      return number.boolValue
    }

    private func setAttribute(_ path: String,
                              _ args: [String: Any]) async throws -> Any
    {
      let name = try Tf.Token(string(args, "name"))
      let triple: Bool
      let values: [Double]
      let flag = truth(args["value"])
      if let flag
      {
        values = [flag ? 1 : 0]
        triple = false
      }
      else
      {
        guard let v = numbers(args, "value"), !v.isEmpty else { throw Failure("needs a value") }
        values = v
        triple = v.count == 3
      }

      let type: Sdf.ValueTypeNameType = flag != nil ? .bool : triple ? .float3 : .float
      try await writeProperty(path,
                              name,
                              values,
                              type: type)
      return true
    }

    /// Writes a property through the same path its control in the panels takes, so a script keys, holds and undoes
    /// an edit exactly the way the ui does, then checks that the value landed.
    private func writeProperty(_ path: String,
                               _ name: Tf.Token,
                               _ values: [Double],
                               type: Sdf.ValueTypeNameType) async throws
    {
      let animated = await onStage
      { stage -> Bool in
        guard let attribute = Kraken.SceneEdit.prim(stage, path)?.attribute(named: name) else { return false }

        return attribute.GetNumTimeSamples() > 0 || Kraken.Spline.has(attribute)
      }
      layout.inspector.write(name,
                             values,
                             type: type,
                             on: path,
                             animated: animated)
      await settle()
      let landed = await onStage { Kraken.SceneEdit.prim($0, path)?.attribute(named: name) != nil }
      if !landed { throw Failure("couldn't set \(name.string) on \(path)") }
      layout.inspector.reload()
    }

    private func newMaterial(_ args: [String: Any]) async throws -> Any
    {
      let name = args["name"] as? String ?? "Material"
      let scope = args["scope"] as? String ?? ""
      let bind = args["bind"] as? String
      if let bind, await !exists(bind) { throw Failure("\(bind) isn't on the stage") }
      layout.checkpoint("New Material")
      let made = await onStage
      { stage -> String in
        let target = bind.map { stage.GetPrimAtPath(Sdf.Path($0)) }
        return Kraken.SceneEdit.newMaterial(stage,
                                            binding: target,
                                            named: name,
                                            in: scope)
      }

      guard !made.isEmpty else { throw Failure("couldn't make the material \(name)") }
      layout.primsChanged()
      layout.inspector.reload()
      return made
    }

    /// Sets a pxrsurface input, and its preview surface follows.
    private func setMaterialInput(_ args: [String: Any]) async throws -> Any
    {
      let material = try await needsPrim(args, "material")
      let input = try string(args, "input")
      let name = Tf.Token(input.hasPrefix("inputs:") ? input : "inputs:" + input)
      guard let values = numbers(args, "value"), !values.isEmpty else { throw Failure("needs a value") }

      // the input goes on the shader the material tab edits, wherever the material keeps it
      let shader = await onStage
      { stage -> String in
        let prim = stage.GetPrimAtPath(Sdf.Path(material))
        guard prim.isA(.material) else { return "" }

        return Kraken.SceneEdit.surfaceShader(Pixar.UsdShadeMaterial(prim)).shader.GetPath().string
      }
      guard !shader.isEmpty, shader != "/" else { throw Failure("\(material) has no surface shader") }

      try await writeProperty(shader,
                              name,
                              values,
                              type: values.count == 3 ? .color3f : .float)
      return true
    }

    private func variants(_ path: String) async throws -> [[String: Any]]
    {
      await onStage { Kraken.SceneEdit.variantSets($0, path) }.map
      {
        [
          "name": $0.name,
          "selection": $0.selection,
          "variants": $0.variants,
        ]
      }
    }

    /// Returns the character a prim belongs to, with its skeleton, its clips and the clip it plays.
    private func animation(_ path: String) async throws -> [String: Any]
    {
      guard let character = await onStage({ Kraken.Animation.character($0, at: path) })
      else { throw Failure("\(path) isn't part of a usd skel character") }

      return [
        "root": character.root,
        "skeleton": character.skeleton,
        "joints": character.joints.count,
        "bound": character.bound ?? NSNull(),
        "clips": character.clips.map
        { clip in
          [
            "name": clip.name,
            "path": clip.path,
            "start": clip.start,
            "end": clip.end,
            "keys": clip.keys,
            "seconds": clip.seconds(character.timeCodesPerSecond),
            "moments": clip.moments.map
            {
              [
                "name": $0.name,
                "start": $0.start,
                "end": $0.end,
              ]
            },
          ] as [String: Any]
        },
      ]
    }

    /// Previews a clip on a character by name, the way a click in the animation tab does.
    private func playClip(_ path: String,
                          clip name: String) async throws -> [String: Any]
    {
      guard let character = await onStage({ Kraken.Animation.character($0, at: path) })
      else { throw Failure("\(path) isn't part of a usd skel character") }
      guard let clip = character.clips.first(where: { $0.name == name || $0.path == name })
      else { throw Failure("\(character.name) has no clip \(name)") }

      await onStage
      {
        Kraken.Animation.preview($0,
                                 skeleton: character.skeleton,
                                 clip: clip.path)
      }
      layout.clipPreview.pick(clip, of: character)
      return try await animation(path)
    }

    /// Fits a clip of the character at `source` to the one at `path`, the way the animation tab's retarget panel does.
    private func retarget(_ args: [String: Any]) async throws -> Any
    {
      let target = try await needsPrim(args)
      let from = try string(args, "source")
      func character(_ path: String) async throws -> Kraken.Animation.Character
      {
        guard let found = await onStage({ Kraken.Animation.character($0, at: path) })
        else { throw Failure("\(path) isn't part of a usd skel character") }

        return found
      }
      func clip(_ name: String,
                of character: Kraken.Animation.Character) throws -> Kraken.Animation.Clip
      {
        guard let clip = character.clips.first(where: { $0.name == name || $0.path == name })
        else { throw Failure("\(character.name) has no clip \(name)") }

        return clip
      }
      let source = try await character(from)
      let whose = try await character(target)
      let taken = try clip(string(args, "clip"), of: source)

      var options = Kraken.Retarget.Options()
      options.start = numbers(args, "start")?.first
      options.end = numbers(args, "end")?.first
      if let speed = numbers(args, "speed")?.first { options.speed = speed }
      if let heading = numbers(args, "heading")?.first { options.heading = heading }
      if let balance = numbers(args, "balance")?.first { options.balance = balance }
      if let stiffness = numbers(args, "stiffness")?.first { options.stiffness = stiffness }
      if let seconds = numbers(args, "easeIn")?.first { options.easeIn = seconds }
      if let seconds = numbers(args, "easeOut")?.first { options.easeOut = seconds }
      if let seconds = numbers(args, "blend")?.first { options.blend = seconds }
      if let distance = numbers(args, "distance")?.first { options.distance = distance }
      if let push = numbers(args, "push")?.first { options.push = push }
      if let bob = numbers(args, "bob")?.first { options.bob = bob }
      if let step = numbers(args, "step")?.first { options.step = step }
      if let lean = numbers(args, "lean")?.first { options.lean = lean }
      if let slides = args["slides"] as? Bool { options.slides = slides }
      if let plants = args["plants"] as? Bool { options.plants = plants }
      if let stamps = numbers(args, "stamps")?.first { options.stamps = stamps }
      if let share = numbers(args, "swingLeft")?.first { options.swingLeft = share }
      if let share = numbers(args, "swingRight")?.first { options.swingRight = share }
      if let droop = numbers(args, "droop")?.first { options.droop = droop }
      if let steadies = args["steadies"] as? Bool { options.steadies = steadies }
      if let closes = args["closes"] as? Bool { options.closes = closes }
      if let travels = args["travels"] as? Bool { options.travels = travels }
      if let continues = args["continues"] as? Bool { options.continues = continues }
      if let reversed = args["reversed"] as? Bool { options.reversed = reversed }
      if let mirrored = args["mirrored"] as? Bool { options.mirrored = mirrored }
      if let grips = args["grips"] as? Bool { options.grips = grips }
      if let wrists = args["wrists"] as? Bool { options.wrists = wrists }
      if let hold = args["hold"] as? String { options.hold = try clip(hold, of: whose).path }
      if let arms = args["arms"] as? String
      {
        guard let which = Kraken.Retarget.Arms(rawValue: arms) else { throw Failure("arms is none, left, right or both") }

        options.arms = which
      }
      for (name, span) in args["moments"] as? [String: [Double]] ?? [:] where span.count == 2
        && span[0] <= span[1]
      {
        options.moments[name] = span[0] ... span[1]
      }

      let name = args["name"] as? String ?? taken.name
      let made = await withCheckedContinuation
      { (done: CheckedContinuation<Result<[String], Error>, Never>) in
        layout.retarget([(taken.path, name, options.hold)],
                        of: source.root,
                        to: whose.root,
                        options: options) { done.resume(returning: $0) }
      }
      switch made
      {
        case let .success(paths): return paths.first ?? ""
        case let .failure(error): throw Failure("\(error)")
      }
    }

    /// Plants the feet of a clip and returns how far one loop of it goes in meters.
    private func plantFeet(_ args: [String: Any]) async throws -> Any
    {
      let (whose, clip) = try await clip(args)
      var options = Kraken.FootPlant.Options()
      if let drift = numbers(args, "drift")?.first { options.drift = drift }
      if let lift = numbers(args, "lift")?.first { options.lift = lift }
      if let weight = numbers(args, "weight")?.first { options.weight = weight }
      if let stays = args["stays"] as? Bool { options.stays = stays }
      if let loops = args["loops"] as? Bool { options.loops = loops }
      let made = await withCheckedContinuation
      { (done: CheckedContinuation<Result<[Double], Error>, Never>) in
        layout.plantFeet([(clip.path, clip.name)],
                         of: whose.root,
                         options: options) { done.resume(returning: $0) }
      }
      switch made
      {
        case let .success(strides): return strides.first ?? 0
        case let .failure(error): throw Failure("\(error)")
      }
    }

    /// Returns the character a prim belongs to and one of its clips by name.
    private func clip(_ args: [String: Any]) async throws -> (whose: Kraken.Animation.Character, clip: Kraken.Animation.Clip)
    {
      let path = try await needsPrim(args)
      let name = try string(args, "clip")
      guard let whose = await onStage({ Kraken.Animation.character($0, at: path) })
      else { throw Failure("\(path) isn't part of a usd skel character") }
      guard let clip = whose.clips.first(where: { $0.name == name || $0.path == name })
      else { throw Failure("\(whose.name) has no clip \(name)") }

      return (whose, clip)
    }

    /// Returns where joints go through a clip in the skeleton's space, one place for each key.
    private func trace(_ args: [String: Any]) async throws -> Any
    {
      let (whose, clip) = try await clip(args)
      let joints = args["joints"] as? [String] ?? []
      let places = await onStage
      { stage -> [[[Double]]]? in
        guard let rig = Kraken.Posing.rig(stage, character: whose) else { return nil }

        let found = joints.map { joint in rig.names.firstIndex { $0 == joint || $0.hasSuffix("/" + joint) } }
        guard !found.contains(nil) else { return nil }

        let prim = stage.GetPrimAtPath(Sdf.Path(clip.path))
        return Kraken.Animation.keyTimes(prim).map
        { time in
          let placed = Kraken.Posing.forward(rig, Kraken.Posing.pose(prim,
                                                                     rig: rig,
                                                                     time: time))
          return found.compactMap(\.self).map
          { joint in
            let at = Kraken.GameStage.row(placed[joint], 3)
            return [
              at.x,
              at.y,
              at.z,
            ]
          }
        }
      }
      guard let places else { throw Failure("\(whose.name) doesn't have all of the joints \(joints.joined(separator: ", "))") }

      return places
    }

    /// Names stretches of a clip in seconds, in place of the ones with the same names.
    private func setMoments(_ args: [String: Any]) async throws -> Any
    {
      let (_, clip) = try await clip(args)
      let moments = args["moments"] as? [String: [Double]] ?? [:]
      guard moments.values.allSatisfy({ $0.count == 2 && $0[0] <= $0[1] }) else { throw Failure("a moment is a start and an end") }

      layout.checkpoint("Mark Clip")
      await onStage
      { stage in
        Kraken.Authoring.inDepartment(stage, for: Sdf.Path(clip.path))
        {
          let prim = stage.GetPrimAtPath(Sdf.Path(clip.path))
          for (name, span) in moments
          {
            Kraken.Animation.mark(prim, name, span[0] ... span[1])
          }
        }
      }
      layout.primsChanged()
      return true
    }

    private func beginEdit(_ path: String) async throws -> Any
    {
      if layout.mode == .edit, layout.mesh?.path == path { return try snapshot(needsMesh()) }
      if layout.mode == .edit { layout.exitEdit() }
      layout.select([path])
      await settle()
      layout.enterEdit()
      await settle()
      guard layout.mode == .edit, layout.mesh?.path == path else { throw Failure("\(path) isn't a mesh") }
      return try snapshot(needsMesh())
    }

    /// Returns the edit mesh in world space and meters.
    private func snapshot(_ mesh: EditMesh) -> [String: Any]
    {
      let world = layout.meshWorld
      let normals = world.inverse.transpose
      let u = layout.unit
      func place(_ p: SIMD3<Float>) -> [Double]
      {
        let w = world * SIMD4(SIMD3<Double>(p), 1)
        return [
          w.x / u,
          w.y / u,
          w.z / u,
        ]
      }

      let faces = mesh.faces.map
      { face -> [String: Any] in
        let n4 = normals * SIMD4(SIMD3<Double>(mesh.normal(face)), 0)
        let n = Akari.Math.unit(SIMD3(n4.x, n4.y, n4.z))
        return [
          "verts": face,
          "center": place(mesh.center(face)),
          "normal": [n.x, n.y, n.z],
        ]
      }

      return [
        "path": mesh.path,
        "points": mesh.points.map(place),
        "faces": faces,
        "edges": mesh.allEdges.map { [$0.a, $0.b] },
        "selectedFaces": mesh.selectedFaceList,
        "selectedVerts": mesh.verts.sorted(),
      ]
    }

    private func selectElements(_ args: [String: Any]) throws -> Any
    {
      let extend = args["extend"] as? Bool ?? false

      // Picking faces switches to face mode, and picking verts switches to vertex mode.
      if args["faces"] != nil, layout.selectMode != .face { layout.setSelectMode(.face) }
      if args["verts"] != nil, layout.selectMode != .vertex { layout.setSelectMode(.vertex) }
      var mesh = try needsMesh()
      if let faces = args["faces"] as? [Int]
      {
        let chosen = Set(faces.filter { $0 >= 0 && $0 < mesh.faces.count }).union(extend ? Set(mesh.selectedFaceList) : [])
        mesh.select(faces: Array(chosen))
        mesh.flush()
      }
      else if let verts = args["verts"] as? [Int]
      {
        let chosen = Set(verts.filter { $0 >= 0 && $0 < mesh.points.count })
        mesh.select(verts: chosen.union(extend ? mesh.verts : []))
      }
      else if args["all"] as? Bool == true
      {
        mesh.selectAll(true)
      }
      else
      {
        mesh.clearSelection()
      }

      layout.mesh = mesh
      return snapshot(mesh)
    }

    private static func translation(_ t: SIMD3<Double>) -> Akari.Math.Double4x4
    {
      var m = Akari.Math.Double4x4.identity
      m.columns.3 = SIMD4(t, 1)
      return m
    }

    /// Applies a world space change to the selected verts about a pivot.
    private func change(_ d: Akari.Math.Double4x4,
                        about pivot: SIMD3<Double>?,
                        mirror: MirrorAxes = MirrorAxes()) throws
    {
      guard let pivot = pivot ?? layout.pivot else { throw Failure("nothing selected") }
      let m = Self.translation(pivot) * d * Self.translation(-pivot)
      layout.editMesh
      { mesh, world in
        mesh.move(by: world.inverse * m * world, mesh.mirroring(across: mirror))
      }
    }

    /// Imports a mesh file into the scene the way file import does, with scale and location in meters.
    private func importMesh(_ args: [String: Any]) async throws -> Any
    {
      let file = try file(args, "file")

      var options = Kraken.MeshImport.Options()
      if let scale = numbers(args, "scale")?.first { options.scale = Float(scale) }
      func axis(_ name: String) throws -> Kraken.MeshImport.Axis?
      {
        guard let value = args[name] as? String else { return nil }
        guard let axis = Kraken.MeshImport.Axis(rawValue: value.lowercased())
        else { throw Failure("\(name) is x, y, z, -x, -y or -z") }

        return axis
      }
      options.up = try axis("up")
      options.forward = try axis("forward")
      if let clamp = numbers(args, "clamp")?.first { options.clamp = Float(clamp) }
      if let splits = args["splitObjects"] as? Bool { options.splitsObjects = splits }
      if let splits = args["splitGroups"] as? Bool { options.splitsGroups = splits }
      if let merges = args["mergeVertices"] as? Bool { options.mergesVertices = merges }
      if let takes = args["meshes"] as? Bool { options.takesMeshes = takes }
      if let takes = args["materials"] as? Bool { options.takesMaterials = takes }
      if let takes = args["animations"] as? Bool { options.takesAnimations = takes }
      if let shading = args["shading"] as? String
      {
        guard let how = Kraken.MeshImport.Shading(rawValue: shading) else { throw Failure("shading is normals, flat or smooth") }

        options.shading = how
      }

      let parent = args["parent"] as? String
      if let parent, parent != "/", await !exists(parent) { throw Failure("\(parent) isn't on the stage") }
      let location = try optionalVector(args, "location").map { $0 * layout.unit } ?? .zero

      let imported = await withCheckedContinuation
      { (done: CheckedContinuation<Result<String, Error>, Never>) in
        layout.importMesh(file,
                          options: options,
                          at: location,
                          under: parent)
        { done.resume(returning: $0) }
      }

      var path: String
      do
      {
        path = try imported.get()
      }
      catch
      {
        throw Failure("\(error)")
      }

      if let name = args["name"] as? String, !name.isEmpty, !path.hasSuffix("/" + name)
      {
        path = try await rename(path, name)
      }

      await settle()
      let made = path
      let type = await onStage { $0.GetPrimAtPath(Sdf.Path(made)).typeName.string }
      return [
        "path": made,
        "type": type,
      ]
    }

    /// Reads every remesh option a script can set, with edge and guides in the mesh units.
    private func remeshOptions(_ args: [String: Any]) throws -> Kraken.Remesh.Options
    {
      var options = Kraken.Remesh.Options()

      if let faces = numbers(args, "faces")?.first { options.faces = max(Int(faces), 4) }
      if let edge = numbers(args, "edge")?.first { options.edge = Float(edge) }
      if let angle = numbers(args, "sharpAngle")?.first { options.sharpAngle = Float(angle) }
      if let curvature = numbers(args, "curvature")?.first { options.curvature = Float(curvature) }
      if let smoothing = numbers(args, "smoothing")?.first { options.smoothing = max(Int(smoothing), 0) }
      if let seconds = numbers(args, "timeLimit")?.first { options.timeLimit = seconds }
      if let quads = args["pureQuads"] as? Bool { options.pureQuads = quads }
      if let share = args["smallestPart"] as? Double { options.smallestPart = Float(share) }

      if let mirror = args["mirror"] as? [Bool] { options.mirror = .init(mirror) }

      // Each guide is a list of points that the loops should run along.
      if let guides = args["guides"] as? [[Any]]
      {
        options.guides = guides.map
        { guide in
          guide.compactMap
          { point in
            guard let v = numbers(["point": point], "point"), v.count == 3 else { return nil }

            return SIMD3<Float>(SIMD3(v[0], v[1], v[2]))
          }
        }
      }

      return options
    }

    /// Remeshes the meshes at path or paths, or the selection, and returns what each became.
    private func remesh(_ args: [String: Any]) async throws -> Any
    {
      let paths = args["paths"] as? [String] ?? (args["path"] as? String).map { [$0] } ?? layout.selection
      guard !paths.isEmpty else { throw Failure("needs path, paths or a selection") }

      for path in paths
      {
        guard await exists(path) else { throw Failure("\(path) isn't on the stage") }
      }

      let options = try remeshOptions(args)
      if layout.mode == .edit { layout.exitEdit() }

      let built = await withCheckedContinuation
      { (done: CheckedContinuation<[(path: String, stats: Kraken.Remesh.Stats)], Never>) in
        layout.remesh(options: options,
                      paths: paths)
        { done.resume(returning: $0) }
      }

      guard !built.isEmpty else { throw Failure(layout.status) }

      await settle()
      return built.map
      { path, stats in
        [
          "path": path,
          "inputTriangles": stats.inputTriangles,
          "quads": stats.quads,
          "others": stats.others,
          "irregular": stats.irregular,
          "openEdges": stats.boundaryEdges,
          "seconds": stats.seconds,
          "hurried": stats.hurried,
        ] as [String: Any]
      }
    }

    /// Thins the meshes at path or paths, or the selection, and returns what became of each.
    private func decimate(_ args: [String: Any]) async throws -> Any
    {
      let paths = args["paths"] as? [String] ?? (args["path"] as? String).map { [$0] } ?? layout.selection
      guard !paths.isEmpty else { throw Failure("needs path, paths or a selection") }

      for path in paths
      {
        guard await exists(path) else { throw Failure("\(path) isn't on the stage") }
      }

      var options = Kraken.Decimate.Options()
      options.ratio = args["ratio"] as? Double ?? options.ratio
      options.triangles = args["triangles"] as? Int ?? options.triangles
      options.deviation = args["deviation"] as? Double ?? options.deviation
      if layout.mode == .edit { layout.exitEdit() }

      let thinned = await withCheckedContinuation
      { (done: CheckedContinuation<[Kraken.Layout.Decimated], Never>) in
        layout.decimate(options: options,
                        paths: paths)
        { done.resume(returning: $0) }
      }

      await settle()
      return thinned.map
      { mesh in
        var reply: [String: Any] = [
          "path": mesh.path,
          "inputTriangles": mesh.stats.inputTriangles,
          "triangles": mesh.stats.triangles,
          "seconds": mesh.stats.seconds,
        ]
        if let refusal = mesh.refusal { reply["refusal"] = refusal }
        return reply
      }
    }

    /// Returns the mesh at path as flat points, face counts, face indices and sharp edge pairs, in its own space.
    private func meshData(_ path: String) async throws -> Any
    {
      let time = layout.hydra.currentTimeCode
      let (mesh, uvs, colors) = await onStage
      { stage in
        (Kraken.SceneEdit.mesh(stage, path, time), Kraken.SceneEdit.uvs(stage, path), Self.paint(stage, path))
      }
      guard mesh.valid else { throw Failure("\(path) isn't a mesh") }

      return [
        "points": mesh.points.map(Double.init),
        "counts": mesh.counts.map(Int.init),
        "indices": mesh.indices.map(Int.init),
        "sharp": mesh.sharp.map(Int.init),
        "uvs": uvs.map(Double.init),
        "colors": colors.count == mesh.points.count ? colors : [],
      ]
    }

    /// The color painted on every point of a mesh, one number after another.
    private nonisolated static func paint(_ stage: UsdStage,
                                          _ path: String) -> [Double]
    {
      let color = stage.GetPrimAtPath(Sdf.Path(path)).GetAttribute(Tf.Token("primvars:displayColor"))
      return Array(Pixar.HdAkariArrayNumbers(color, .nan))
    }

    /// Opens the mesh at path in the sculpting tab at a detail level, waiting until its clay is ready for strokes.
    private func loadSculpt(_ args: [String: Any]) async throws -> Any
    {
      let path = try string(args, "path")
      let sculpt = layout.sculpt
      if let name = args["detail"] as? String
      {
        guard let detail = Kraken.SculptDetail.allCases.first(where: { $0.rawValue.lowercased() == name.lowercased() })
        else { throw Failure("no detail \(name), use low, medium, high or ultra") }

        sculpt.detail = detail
      }

      if layout.mode == .edit { layout.exitEdit() }
      layout.select([path])
      layout.open(.sculpting)

      // The clay is made off the main thread, so this waits for the sculpt to take the mesh.
      for _ in 0 ..< 600
      {
        if sculpt.primPath != nil,
           sculpt.opening == nil
           || sculpt.opening == sculpt.primPath,
           !sculpt.isRemeshing
        {
          return sculpt.primPath ?? path
        }
        try await Task.sleep(nanoseconds: 50_000_000)
      }
      throw Failure("\(path) didn't open as a sculpt")
    }

    /// Sets the paint a script asks for, with its color in linear light the way the stage keeps it, and returns what
    /// puts the panel's own paint back.
    private func paint(_ args: [String: Any]) throws -> () -> Void
    {
      let sculpt = layout.sculpt
      let kept = (sculpt.paint, sculpt.gloss)
      if let color = numbers(args, "color")
      {
        guard color.count == 3 else { throw Failure("color needs three numbers") }

        sculpt.paint = SIMD3<Double>(Kraken.SculptUSD.display(SIMD3<Float>(SIMD3(color[0], color[1], color[2]))))
      }
      if let gloss = args["gloss"] as? Double { sculpt.gloss = gloss }
      return { (sculpt.paint, sculpt.gloss) = kept }
    }

    /// Paints the open sculpt all over, or only its hollows or edges.
    private func sculptFill(_ args: [String: Any]) throws -> Any
    {
      let sculpt = layout.sculpt
      guard sculpt.primPath != nil else { throw Failure("no sculpt is open, use sculpt.load first") }

      let name = (args["where"] as? String ?? "everywhere").lowercased()
      guard let fill = Kraken.SculptFill.allCases.first(where: { $0.rawValue.lowercased() == name })
      else { throw Failure("where is everywhere, hollows or edges") }

      let back = try paint(args)
      let kept = sculpt.fill
      sculpt.fill = fill
      sculpt.fillPaint(Float(args["amount"] as? Double ?? 1))
      sculpt.fill = kept
      back()
      return true
    }

    /// Runs one brush stroke through the open sculpt along points on the stage. The brush presses in along direction
    /// like a pen held square to it, radius is in stage units, and pressures scale it point by point. With space set the
    /// stroke goes through the points themselves instead of landing on the surface under them.
    private func sculptStroke(_ args: [String: Any]) throws -> Any
    {
      let sculpt = layout.sculpt
      guard sculpt.primPath != nil else { throw Failure("no sculpt is open, use sculpt.load first") }

      let name = try string(args, "brush").lowercased()
      guard let brush = Kraken.SculptBrush.allCases.first(where: { $0.rawValue.lowercased() == name }), brush != .pencil
      else { throw Failure("no brush \(name)") }

      let flat = (numbers(args, "points") ?? []).map(Float.init)
      guard flat.count >= 3, flat.count % 3 == 0 else { throw Failure("needs points as x y z triples") }

      let points = stride(from: 0,
                          to: flat.count,
                          by: 3).map { SIMD3<Float>(flat[$0], flat[$0 + 1], flat[$0 + 2]) }
      let pressures = (numbers(args, "pressures") ?? []).map(Float.init)
      let way = (numbers(args, "direction") ?? [0, 0, -1]).map(Float.init)
      guard way.count == 3, Akari.Math.length(SIMD3(way[0], way[1], way[2])) > 0 else { throw Failure("direction needs x y z") }

      let direction = Akari.Math.unit(SIMD3(way[0], way[1], way[2]))
      let radius = Float(args["radius"] as? Double ?? 0.01)
      guard radius > 0 else { throw Failure("radius must be above 0") }

      // The panel's settings come back once the stroke is in, so a script never leaves the brush changed.
      let tool = sculpt.tool
      let kept = (sculpt.brush, sculpt.radius, sculpt.strength, sculpt.invert, sculpt.mirror, sculpt.lazy, sculpt.pressureSize,
                  sculpt.pressureStrength, sculpt.falloff)
      defer
      {
        sculpt.brush = kept.0
        sculpt.radius = kept.1
        sculpt.strength = kept.2
        sculpt.invert = kept.3
        sculpt.mirror = kept.4
        sculpt.lazy = kept.5
        sculpt.pressureSize = kept.6
        sculpt.pressureStrength = kept.7
        sculpt.falloff = kept.8
        sculpt.tool = tool
      }

      let back = try paint(args)
      defer { back() }
      let paints = sculpt.paintsWhileSculpting
      defer { sculpt.paintsWhileSculpting = paints }
      if args["color"] != nil { sculpt.paintsWhileSculpting = true }

      let inSpace = args["space"] as? Bool ?? false
      sculpt.brush = brush
      sculpt.strength = args["strength"] as? Double ?? brush.defaultStrength
      sculpt.invert = args["invert"] as? Bool ?? false
      sculpt.mirror = .init(args["mirror"] as? [Bool] ?? [])
      sculpt.lazy = 0
      sculpt.pressureSize = !pressures.isEmpty
      sculpt.pressureStrength = false

      // The stage's points and lengths are stood upright like the clay is, then go into the clay's own space.
      let toClay = sculpt.frame.inverse * sculpt.upright
      func place(_ p: SIMD3<Float>) -> SIMD3<Float>
      {
        let q = toClay * SIMD4(p, 1)
        return SIMD3(q.x, q.y, q.z)
      }

      let reach = toClay * SIMD4(direction, 0)
      let scale = Akari.Math.length(SIMD3(reach.x, reach.y, reach.z))
      let inward = Akari.Math.unit(SIMD3(reach.x, reach.y, reach.z))

      // An orthographic pen whose screen radius covers the requested radius.
      let screen = 50.0
      sculpt.radius = screen
      let pixel = radius * scale / Float(screen)
      let standoff = radius * scale * 40 + 2
      let pointers = points.enumerated().map
      { i, p in
        let at = place(p)
        return Kraken.SculptPointer(origin: at - inward * standoff,
                                    direction: inward,
                                    eye: at - inward * standoff,
                                    forward: inward,
                                    pixelScale: pixel,
                                    perspective: false,
                                    pressure: i < pressures.count ? max(pressures[i], 0.05) : 1,
                                    place: inSpace ? at : nil)
      }

      guard let first = pointers.first, sculpt.begin(first) else { throw Failure("the stroke's first point missed the sculpt") }

      for pointer in pointers.dropFirst()
      {
        sculpt.move(pointer)
      }
      sculpt.end()
      sculpt.settle()
      return points.count
    }

    /// Writes points and faces into the mesh at path, making the mesh first when its parent exists and the mesh
    /// doesn't.
    /// Numbers that a script sent as they lie in memory, or nil when it wrote them out in digits.
    private func packed<Number>(_ args: [String: Any],
                                _ key: String) -> [Number]?
    {
      guard let text = args[key] as? String, let data = Data(base64Encoded: text) else { return nil }

      let count = data.count / MemoryLayout<Number>.stride
      return [Number](unsafeUninitializedCapacity: count)
      { room, filled in
        filled = data.copyBytes(to: room) / MemoryLayout<Number>.stride
      }
    }

    private func wholes(_ args: [String: Any],
                        _ key: String) -> [Int32]
    {
      packed(args, key) ?? (numbers(args, key) ?? []).map { Int32(clamping: Int($0)) }
    }

    private func shadeMesh(_ args: [String: Any]) async throws -> Any
    {
      let path = try string(args, "path")
      let smooth = truth(args["smooth"]) ?? true
      let time = layout.hydra.currentTimeCode
      layout.checkpoint(smooth ? "Shade Smooth" : "Shade Flat")

      let shaded = await onStage
      { stage in
        Kraken.Modifiers.clearSession(stage, path)
        let done = Kraken.SceneEdit.shade(stage,
                                          path,
                                          smooth: smooth,
                                          time: time)
        Kraken.Modifiers.sync(stage, path, time)
        return done
      }
      guard shaded else { throw Failure("\(path) isn't a mesh") }

      layout.inspector.reload()
      return path
    }

    private func applyModifiers(_ args: [String: Any]) async throws -> Any
    {
      let path = try string(args, "path")
      let time = layout.hydra.currentTimeCode
      layout.checkpoint("Apply Modifiers")

      let names = await onStage
      { stage in
        let names = Kraken.Modifiers.read(stage, path).map(\.name)
        for name in names
        {
          Kraken.Modifiers.apply(stage, path, name)
        }
        Kraken.Modifiers.sync(stage, path, time)
        return names
      }
      guard !names.isEmpty else { throw Failure("\(path) has no modifiers") }

      layout.inspector.reload()
      return names
    }

    private func writeMesh(_ args: [String: Any]) async throws -> Any
    {
      let path = try string(args, "path")
      let points: [Float] = packed(args, "points") ?? (numbers(args, "points") ?? []).map(Float.init)
      let counts = wholes(args, "counts")
      let indices = wholes(args, "indices")
      let sharp = wholes(args, "sharp")

      // Every face corner has to name a point that exists.
      let corners = counts.reduce(0) { $0 + Int($1) }
      guard points.count % 3 == 0, corners == indices.count, !counts.isEmpty
      else
      {
        throw Failure("needs points as x y z triples and counts that add up to the indices")
      }
      guard indices.allSatisfy({ $0 >= 0 && Int($0) < points.count / 3 }) else { throw Failure("an index is past the last point") }

      let uvs: [Float] = packed(args, "uvs") ?? (numbers(args, "uvs") ?? []).map(Float.init)
      guard uvs.isEmpty
        || uvs.count == corners * 2 else { throw Failure("uvs need two numbers for every corner of every face") }

      let target = Sdf.Path(path)
      let parent = target.GetParentPath().string
      if parent != "/", await !exists(parent) { throw Failure("\(parent) isn't on the stage") }
      if layout.mode == .edit { layout.exitEdit() }
      layout.sculpt.flush(now: true)

      let time = layout.hydra.currentTimeCode
      layout.checkpoint("Write Mesh")

      let written = await onStage
      { stage -> Bool in
        if !stage.GetPrimAtPath(target).isValid
        {
          Kraken.Authoring.inDepartment(stage, for: target)
          {
            let mesh = UsdGeom.Mesh.define(stage, path: target)
            _ = mesh.CreateSubdivisionSchemeAttr(Pixar.VtValue(), false).Set(Tf.Token.none_, Pixar.UsdTimeCode.Default())
          }
        }

        Kraken.Modifiers.clearSession(stage, path)
        let done = Kraken.SceneEdit.setMesh(stage,
                                            path,
                                            points,
                                            counts,
                                            indices,
                                            sharp: sharp)
        if !uvs.isEmpty { Kraken.SceneEdit.setUVs(stage, path, uvs) }
        Kraken.Modifiers.sync(stage, path, time)
        return done
      }

      guard written else { throw Failure("\(path) isn't a mesh") }

      layout.reopenSculpt(changed: [path])
      layout.primsChanged()
      await settle()
      return path
    }

    private func meshOp(_ op: String,
                        _ args: [String: Any]) async throws -> Any
    {
      let mesh = try needsMesh()
      let u = layout.unit
      let pivot = try optionalVector(args, "pivot").map { $0 * u }
      let mirror = MirrorAxes(args["mirror"] as? [Bool] ?? [])
      switch op
      {
        case "move":
          try change(Self.translation(vector(args, "by") * u),
                     about: .zero,
                     mirror: mirror)
        case "resize":
          try change(Akari.Math.Double4x4(diagonal: SIMD4(vector(args, "by"), 1)),
                     about: pivot,
                     mirror: mirror)
        case "rotate":
          let degrees = numbers(args, "degrees")?.first ?? 0
          try change(Akari.Math.Double4x4(Akari.Math.QuaternionDouble(angle: degrees * .pi / 180,
                                                                      axis: Akari.Math.unit(vector(args, "axis")))),
                     about: pivot,
                     mirror: mirror)
        case "extrude":
          guard !mesh.verts.isEmpty else { throw Failure("nothing selected to extrude") }
          var direction: SIMD3<Float>?
          layout.editMesh { mesh, _ in direction = mesh.extrude() }
          if let distance = numbers(args, "distance")?.first
          {
            guard let direction else { throw Failure("the extrusion faces every way, extrude without a distance and move it") }
            let w = layout.meshWorld * SIMD4(SIMD3<Double>(direction), 0)
            try change(Self.translation(Akari.Math.unit(SIMD3(w.x, w.y, w.z)) * distance * u), about: .zero)
          }
        case "inset":
          guard !mesh.selectedFaceList.isEmpty else { throw Failure("no faces selected to inset") }
          let t = Float(numbers(args, "amount")?.first ?? 0.1)
          layout.editMesh { mesh, _ in mesh.inset(t) }
        case "loopcut":
          // Through cuts where the loop passes a point, and near cuts the nearest edge at a fraction.
          let through = args["through"] != nil
          let p = try vector(args, through ? "through" : "near") * u
          let local4 = layout.meshWorld.inverse * SIMD4(p, 1)
          let local = SIMD3<Float>(SIMD3(local4.x, local4.y, local4.z))
          func along(_ e: Kraken.Edge) -> Float
          {
            let a = mesh.points[e.a]
            let b = mesh.points[e.b]
            let d = b - a
            let length = Akari.Math.lengthSquared(d)
            return length > 0 ? min(max(Akari.Math.dot(local - a, d) / length, 0), 1) : 0.5
          }

          func distance(_ e: Kraken.Edge) -> Float
          {
            through ? Akari.Math.distance(Akari.Math.mix(mesh.points[e.a], mesh.points[e.b], along(e)), local)
              : Akari.Math.distance((mesh.points[e.a] + mesh.points[e.b]) / 2, local)
          }

          guard let edge = mesh.allEdges.min(by: { distance($0) < distance($1) }) else { throw Failure("the mesh has no edges") }
          let t = through ? along(edge) : Float(numbers(args, "at")?.first ?? 0.5)
          guard t > 1e-4, t < 1 - 1e-4 else { throw Failure("the loop would cut through an existing vert") }
          layout.editMesh { mesh, _ in mesh.loopCut(edge, at: t) }
        case "set":
          // Moves verts to world positions in meters.
          let verts = args["verts"] as? [Int] ?? []
          let points = (args["points"] as? [[Any]] ?? []).map { $0.compactMap { ($0 as? Double) ?? ($0 as? Int).map(Double.init) } }
          guard verts.count == points.count, points.allSatisfy({ $0.count == 3 }) else { throw Failure("set needs a point for each vert") }
          guard verts.allSatisfy({ $0 >= 0 && $0 < mesh.points.count }) else { throw Failure("set got a vert the mesh doesn't have") }
          layout.editMesh
          { mesh, world in
            let local = world.inverse
            for (v, p) in zip(verts, points)
            {
              let q = local * SIMD4(p[0] * u,
                                    p[1] * u,
                                    p[2] * u,
                                    1)
              mesh.points[v] = SIMD3<Float>(SIMD3(q.x, q.y, q.z))
            }
          }
        case "subdivide":
          layout.editMesh { mesh, _ in mesh.subdivide() }
        case "crease":
          guard !mesh.selectedEdgeList.isEmpty else { throw Failure("no edges selected to crease") }
          let value = Float(numbers(args, "value")?.first ?? 1)
          layout.editMesh { mesh, _ in mesh.setCrease(value) }
        case "sharp":
          guard !mesh.selectedEdgeList.isEmpty else { throw Failure("no edges selected to mark") }
          let on = args["on"] as? Bool ?? true
          layout.editMesh { mesh, _ in mesh.markSharp(on) }
        case "selectsharp":
          let angle = Float(numbers(args, "angle")?.first ?? 30)
          layout.editMesh { mesh, _ in mesh.selectSharp(angle: angle) }
        case "fill":
          var filled = false
          layout.editMesh { mesh, _ in filled = mesh.fill() }
          if !filled { throw Failure("couldn't fill, select three or more verts") }
        case "fillholes":
          let count = layout.fillHoles(sides: Int(numbers(args, "sides")?.first ?? 8))
          if count == 0 { throw Failure("found no holes between the selected verts") }
        case "checker":
          layout.mesh?.checkerDeselect()
        case "linked":
          layout.mesh?.selectLinked()
        case "invert":
          layout.mesh?.invert()
        case "duplicate":
          var made = false
          layout.editMesh { mesh, _ in made = mesh.duplicate() }
          if !made { throw Failure("no faces selected to duplicate") }
        case "delete":
          let kinds: [String: EditMesh.Removal] = [
            "verts": .vertices,
            "edges": .edges,
            "faces": .faces,
          ]
          guard let kind = kinds[args["what"] as? String ?? "faces"] else { throw Failure("delete verts, edges or faces") }
          layout.editMesh { mesh, _ in mesh.delete(kind) }
        case "merge":
          switch args["at"] as? String ?? "center"
          {
            case "center":
              layout.editMesh { mesh, _ in mesh.merge(at: nil) }
            case "cursor":
              let cursor = layout.cursor
              layout.editMesh
              { mesh, world in
                let p = world.inverse * SIMD4(cursor, 1)
                mesh.merge(at: SIMD3<Float>(SIMD3(p.x, p.y, p.z)))
              }
            case "distance":
              let d = Float((numbers(args, "distance")?.first ?? 0.0001) * u)
              layout.editMesh { mesh, _ in mesh.mergeByDistance(d) }
            default:
              throw Failure("merge at center, cursor or distance")
          }
        case "mode":
          let modes: [String: SelectMode] = [
            "vertex": .vertex,
            "edge": .edge,
            "face": .face,
          ]
          guard let mode = modes[args["mode"] as? String ?? ""] else { throw Failure("mode is vertex, edge or face") }
          layout.setSelectMode(mode)
        case "add":
          #if os(macOS)
            let word = try string(args, "kind")
            guard let kind = AddKind.meshes.first(where: { $0.rawValue == word }) else { throw Failure("unknown mesh \(word)") }
            guard let viewport = layout.viewport else { throw Failure("no viewport") }
            viewport.add(kind)
            await settle()
          #endif
        default:
          throw Failure("unknown mesh op \(op)")
      }

      await settle(1)
      return try snapshot(needsMesh())
    }

    /// Aims the view camera and answers where it ends up.
    private func viewCamera(_ args: [String: Any]) async throws -> Any
    {
      let u = layout.unit
      let focus = try optionalVector(args, "focus").map { $0 * u }
      let distance = numbers(args, "distance")?.first.map { $0 * u }
      let pitch = numbers(args, "pitch")?.first
      let yaw = numbers(args, "yaw")?.first
      let hydra = layout.hydra

      // When looking through a camera, a new focus moves that camera by the same amount and the view stays in it. Its
      // focus is where the camera stands. A distance, pitch or yaw still aims the viewport's own view, which leaves the
      // camera.
      if let cameraView = Self.renderJob?.cameraView,
         let through = cameraView.lookedThrough,
         distance == nil,
         pitch == nil,
         yaw == nil
      {
        let placed = await onStage
        { _ -> [Double]? in
          guard var eye = cameraView.eye(of: through) else { return nil }

          if let focus
          {
            cameraView.shift(through, by: focus - eye)
            eye = focus
          }

          let ahead = hydra.viewCamera.getTransform().TransformDir(Pixar.GfVec3d(0, 0, -1))
          return [
            eye.x,
            eye.y,
            eye.z,
            ahead[0],
            ahead[1],
            ahead[2],
          ]
        }

        if let placed
        {
          let at = [
            placed[0] / u,
            placed[1] / u,
            placed[2] / u,
          ]
          let ahead = Akari.Math.unit(SIMD3(placed[3], placed[4], placed[5]))
          return [
            "eye": at,
            "forward": [ahead.x, ahead.y, ahead.z],
            "focus": at,
            "through": through,
          ]
        }
      }

      let placed = await onStage
      { _ -> [Double] in
        hydra.stopFlick()
        if let focus { hydra.viewCamera.focus = Pixar.GfVec3d(focus.x, focus.y, focus.z) }
        if let distance { hydra.viewCamera.distance = max(distance, 0.01) }
        if pitch != nil || yaw != nil
        {
          let now = hydra.viewCamera.rotation
          hydra.viewCamera.rotation = Pixar.GfVec3d(pitch ?? now[0], yaw ?? now[1], now[2])
        }

        let m = hydra.viewCamera.getTransform()
        let eye = m.Transform(Pixar.GfVec3d(0, 0, 0))
        let ahead = m.TransformDir(Pixar.GfVec3d(0, 0, -1))
        let at = hydra.viewCamera.focus
        return [
          eye[0],
          eye[1],
          eye[2],
          ahead[0],
          ahead[1],
          ahead[2],
          at[0],
          at[1],
          at[2],
        ]
      }

      let p = placed.map { $0 / u }
      let ahead = Akari.Math.unit(SIMD3(placed[3], placed[4], placed[5]))
      return [
        "eye": [
          p[0],
          p[1],
          p[2],
        ],
        "forward": [ahead.x, ahead.y, ahead.z],
        "focus": [
          p[6],
          p[7],
          p[8],
        ],
        "through": "",
        "orthographic": layout.orthographic,
      ]
    }

    /// Sets the view's depth of field on a prim or at a distance.
    private func depthOfField(_ args: [String: Any]) async throws -> Any
    {
      guard let settings = layout.settings else { throw Failure("no render settings to change") }
      let on = args["on"] as? Bool ?? true
      var point = SIMD3<Double>.zero
      let focus = args["focus"] as? String ?? ""
      if !focus.isEmpty
      {
        guard await exists(focus) else { throw Failure("\(focus) isn't on the stage") }
        let time = layout.hydra.currentTimeCode
        point = await onStage
        { stage -> SIMD3<Double> in
          var p = [0.0, 0.0, 0.0]
          _ = Pixar.HdAkariPrimLocalCenter(stage,
                                           std.string(focus),
                                           time,
                                           &p)
          return SIMD3(p[0], p[1], p[2])
        }
      }

      let maxSize = numbers(args, "maxSize")?.first
      settings.edit
      {
        if on { $0.features.insert(.depthOfField) } else { $0.features.remove(.depthOfField) }
        guard on else { return }

        $0.depthOfField.focusObject = focus
        $0.depthOfField.focusPoint = point
        if let maxSize { $0.depthOfField.maxSize = Float(maxSize) }
      }

      // the camera the view looks through keeps the f stop and the focus distance
      guard on, let camera = Self.renderJob?.cameraView.lookedThrough else { return on }

      let lens: [(Tf.Token, Double)] = [
        numbers(args, "fStop")?.first.map { (.fStop, $0) },
        numbers(args, "distance")?.first.map { (.focusDistance, $0 * layout.unit) },
      ]
      .compactMap(\.self)

      await onStage
      { stage in
        for (name, value) in lens
        {
          _ = SceneEdit.setValue(stage,
                                 camera,
                                 name,
                                 [value],
                                 type: Sdf.getValueType(for: .float))
        }
      }

      return on
    }

    private func view(_ name: String) throws
    {
      switch name
      {
        case "front": layout.view(along: .front)
        case "back": layout.view(along: .back)
        case "top": layout.view(along: .top)
        case "bottom": layout.view(along: .bottom)
        case "right": layout.view(along: .right)
        case "left": layout.view(along: .left)
        case "all": layout.frameAll()
        case "selected": layout.frameSelected()
        case "camera": layout.toggleCamera?()
        case "orthographic": layout.toggleOrthographic()
        default: throw Failure("view is front, back, top, bottom, right, left, all, selected, camera or orthographic")
      }
    }
  }
}
