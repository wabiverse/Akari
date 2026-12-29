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

import AkariRender
import CryptoKit
import Foundation
#if os(macOS)
  import AppKit
#endif

extension Kraken
{
  /// Compiles kraken scripts with the toolchain on this mac and runs them.
  enum ScriptHost
  {
    struct Failure: Error, CustomStringConvertible
    {
      var description: String
    }

    /// Returns the kraken module sources shipped with the app.
    nonisolated static func moduleSources() -> [URL]
    {
      guard let folder = Bundle.akariResource("ScriptKit", in: "Akari_Kraken") else { return [] }

      let files = (try? FileManager.default.contentsOfDirectory(at: folder,
                                                                includingPropertiesForKeys: nil)) ?? []
      return files.filter { $0.pathExtension == "swift" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    /// Runs a tool and returns its output and exit status.
    nonisolated static func shell(_ tool: String,
                                  _ arguments: [String],
                                  environment: [String: String]? = nil)
      -> (output: String, status: Int32)
    {
      // iOS and visionOS can't start processes, but every other platform that scripts run on can.
      #if !os(iOS) && !os(visionOS)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        if let environment { process.environment = environment }
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        do { try process.run() } catch { return ("couldn't run \(tool): \(error)", -1) }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (String(decoding: data, as: UTF8.self), process.terminationStatus)
      #else
        return ("", 0)
      #endif
    }

    /// Runs a tool of the swift toolchain, such as swiftc, swift or sourcekit-lsp, and returns its output and exit
    /// status.
    nonisolated static func tool(_ name: String,
                                 _ arguments: [String]) -> (output: String, status: Int32)
    {
      guard let command = command(name) else { return (missingToolchain, -1) }
      return shell(command.path, command.arguments + arguments)
    }

    nonisolated static let missingToolchain =
      "no Swift toolchain found, install one from swift.org or with xcode-select --install, or point KRAKEN_SWIFT_TOOLCHAIN at its usr/bin"

    /// Returns how to start a tool of the swift toolchain on this machine, or nil when there is none. A mac asks xcrun,
    /// which follows xcode-select, DEVELOPER_DIR and TOOLCHAINS. Other platforms look in KRAKEN_SWIFT_TOOLCHAIN, then
    /// swiftly, then PATH, then the folders the swift.org installers use.
    nonisolated static func command(_ name: String) -> (path: String, arguments: [String])?
    {
      let env = ProcessInfo.processInfo.environment
      if let folder = env["KRAKEN_SWIFT_TOOLCHAIN"],
         let found = executable(name,
                                in: URL(fileURLWithPath: folder))
      {
        return (found, [])
      }

      #if os(macOS)
        return FileManager.default.isExecutableFile(atPath: "/usr/bin/xcrun") ? ("/usr/bin/xcrun", [name]) : nil
      #else
        return toolchainFolders().lazy.compactMap { executable(name, in: $0) }.first.map { ($0, []) }
      #endif
    }

    /// Returns the path of a tool in a folder when it exists and can run, adding exe on windows.
    private nonisolated static func executable(_ name: String,
                                               in folder: URL) -> String?
    {
      #if os(Windows)
        let file = folder.appendingPathComponent(name + ".exe").path
      #else
        let file = folder.appendingPathComponent(name).path
      #endif
      return FileManager.default.isExecutableFile(atPath: file) ? file : nil
    }

    /// Returns the folders a toolchain may live in, with the ones the user chose first.
    private nonisolated static func toolchainFolders() -> [URL]
    {
      let env = ProcessInfo.processInfo.environment

      #if os(macOS) || os(Linux) || os(Windows) || os(Android)
        let home = FileManager.default.homeDirectoryForCurrentUser
      #else
        let home = URL.documentsDirectory
      #endif

      var folders: [URL] = []

      if let swiftly = env["SWIFTLY_BIN_DIR"] { folders.append(URL(fileURLWithPath: swiftly)) }
      folders.append(home.appendingPathComponent(".local/share/swiftly/bin"))
      folders.append(home.appendingPathComponent(".swiftly/bin"))

      #if os(Windows)
        let separator: Character = ";"
      #else
        let separator: Character = ":"
      #endif
      let path = env["PATH"] ?? env["Path"] ?? ""
      folders += path.split(separator: separator).map { URL(fileURLWithPath: String($0)) }

      #if os(Windows)
        // The installers keep one folder per version, and the newest one wins.
        let roots = [
          env["LOCALAPPDATA"].map { "\($0)\\Programs\\Swift\\Toolchains" },
          env["ProgramFiles"].map { "\($0)\\Swift\\Toolchains" },
          "C:\\Library\\Developer\\Toolchains",
        ].compactMap(\.self)
        for root in roots
        {
          let versions = (try? FileManager.default.contentsOfDirectory(atPath: root)) ?? []
          for version in versions.sorted(by: { $0.compare($1, options: .numeric) == .orderedDescending })
          {
            folders.append(URL(fileURLWithPath: root).appendingPathComponent(version).appendingPathComponent("usr\\bin"))
          }
        }
      #else
        folders += [
          "/usr/bin",
          "/usr/local/bin",
          "/opt/swift/usr/bin",
          "/usr/share/swift/usr/bin",
        ].map { URL(fileURLWithPath: $0) }
      #endif

      return folders
    }

    #if !os(iOS) && !os(visionOS)
      /// A tool that keeps running, which takes text through its input and reports its output as it arrives.
      struct Child: @unchecked Sendable
      {
        let process: Process
        let input: FileHandle
      }

      /// Starts a tool that keeps running after the call, like the swift repl, sourcekit-lsp or a compiled script.
      /// Output and errors arrive in chunks on a background queue. Errors go to the output handler unless an errors
      /// handler is given, and the exit handler runs once with the status when the tool ends.
      nonisolated static func launch(_ tool: String,
                                     _ arguments: [String],
                                     environment: [String: String]? = nil,
                                     directory: URL? = nil,
                                     output: @escaping @Sendable (Data) -> Void,
                                     errors: (@Sendable (Data) -> Void)? = nil,
                                     exited: @escaping @Sendable (Int32) -> Void = { _ in }) throws -> Child
      {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        if let environment { process.environment = environment }
        if let directory { process.currentDirectoryURL = directory }

        func listen(_ pipe: Pipe,
                    _ hear: @escaping @Sendable (Data) -> Void)
        {
          pipe.fileHandleForReading.readabilityHandler =
          { handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil } else { hear(data) }
          }
        }

        let input = Pipe()
        let out = Pipe()
        process.standardInput = input
        process.standardOutput = out
        listen(out, output)
        if let errors
        {
          let err = Pipe()
          process.standardError = err
          listen(err, errors)
        }
        else
        {
          process.standardError = out
        }

        process.terminationHandler = { exited($0.terminationStatus) }
        try process.run()
        return Child(process: process, input: input.fileHandleForWriting)
      }
    #endif

    /// The compiler and sdk that scripts build against.
    struct Toolchain
    {
      /// Everything that swiftc --version prints.
      var banner: String
      var sdkPath: String
      var sdkVersion: String

      /// The swift version number read from the banner.
      var swift: String
      {
        let words = banner.split(whereSeparator: \.isWhitespace)
        guard let index = words.firstIndex(of: "version"), words.indices.contains(index + 1) else { return "" }
        return String(words[index + 1])
      }
    }

    /// Reads which compiler and sdk the toolchain has, since a module built with a different one won't import.
    nonisolated static func toolchain() throws -> Toolchain
    {
      let version = tool("swiftc", ["--version"])
      guard version.status == 0 else { throw Failure(description: version.status == -1 ? version.output : "\(missingToolchain)\n\(version.output)") }

      // Only a mac has an sdk to name. Linux needs none, and windows finds its own through SDKROOT.
      #if os(macOS)
        let path = shell("/usr/bin/xcrun", ["--show-sdk-path"]).output
        let sdk = shell("/usr/bin/xcrun", ["--show-sdk-version"]).output
      #else
        let path = ProcessInfo.processInfo.environment["SDKROOT"] ?? ""
        let sdk = ""
      #endif
      return Toolchain(banner: version.output,
                       sdkPath: path.trimmingCharacters(in: .whitespacesAndNewlines),
                       sdkVersion: sdk.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private nonisolated static func hash(_ parts: [Data]) -> String
    {
      var hasher = SHA256()
      for part in parts
      {
        hasher.update(data: part)
      }
      return hasher.finalize().prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    /// Builds the kraken module once per source and compiler version.
    nonisolated static func prepareModule() throws -> URL
    {
      let sources = moduleSources()
      guard !sources.isEmpty else { throw Failure(description: "the Kraken script module's sources are missing from the app") }
      let tools = try toolchain()
      let key = hash(sources.compactMap { try? Data(contentsOf: $0) } + [Data((tools.banner + tools.sdkVersion).utf8)])
      let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
      let folder = caches.appendingPathComponent("Kraken/Scripts/\(key)", isDirectory: true)
      let library = folder.appendingPathComponent(libraryName)
      if FileManager.default.fileExists(atPath: library.path) { return folder }
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      #if os(macOS)
        let naming = [
          "-Xlinker",
          "-install_name",
          "-Xlinker",
          "@rpath/\(libraryName)",
        ]
      #else
        let naming: [String] = []
      #endif
      let built = tool("swiftc", [
        "-parse-as-library",
        "-emit-library",
        "-emit-module",
        "-module-name",
        "Kraken",
        "-O",
        "-o",
        library.path,
        "-emit-module-path",
        folder.appendingPathComponent("Kraken.swiftmodule").path,
      ]
        + naming + sources.map(\.path))
      guard built.status == 0
      else
      {
        try? FileManager.default.removeItem(at: folder)
        throw Failure(description: "couldn't build the Kraken module:\n\(built.output)")
      }

      return folder
    }

    /// The file name that this platform gives the kraken module library.
    nonisolated static var libraryName: String
    {
      #if os(macOS)
        "libKraken.dylib"
      #elseif os(Windows)
        "Kraken.dll"
      #else
        "libKraken.so"
      #endif
    }

    /// Returns the flags an editor or swiftc needs to import kraken.
    nonisolated static func sdkFlags(_ module: URL) -> [String]
    {
      // Windows has no rpath, so it finds the dll beside the script or on PATH.
      #if os(Windows)
        [
          "-I",
          module.path,
          "-L",
          module.path,
          "-lKraken",
        ]
      #else
        [
          "-I",
          module.path,
          "-L",
          module.path,
          "-lKraken",
          "-Xlinker",
          "-rpath",
          "-Xlinker",
          module.path,
        ]
      #endif
    }

    /// Returns the environment a script starts with, which holds the socket back to kraken and how the script runs.
    nonisolated static func environment(socket: String,
                                        script: URL? = nil,
                                        follow: Bool = false,
                                        pace: Double? = nil)
      -> [String: String]
    {
      var environment = ProcessInfo.processInfo.environment
      environment["KRAKEN_SOCKET"] = socket
      if let script { environment["KRAKEN_SCRIPT"] = script.path }
      if Console.colors { environment["AKARI_COLOR"] = "1" }
      if follow { environment["KRAKEN_FOLLOW"] = "1" }
      if let pace { environment["KRAKEN_PACE"] = String(pace) }
      return environment
    }

    /// Imports the kraken module into every script, so a script needs no import line of its own, and one that has it
    /// still builds.
    nonisolated static let implicitImport = [
      "-Xfrontend",
      "-import-module",
      "-Xfrontend",
      "Kraken",
    ]

    /// The swift files that make up a script. A script named main.swift brings the files beside it along, as a swift
    /// package would, and any other is whole on its own.
    nonisolated static func sources(of script: URL) -> [URL]
    {
      guard script.lastPathComponent == "main.swift" else { return [script] }

      let folder = script.deletingLastPathComponent()
      let files = try? FileManager.default.contentsOfDirectory(at: folder,
                                                               includingPropertiesForKeys: nil)
      let others = (files ?? []).filter { $0.pathExtension == "swift" && $0.lastPathComponent != "main.swift" }
      return [script] + others.sorted { $0.path < $1.path }
    }

    /// What a script is called, which for a main.swift is the name of its folder.
    nonisolated static func title(of script: URL) -> String
    {
      let named = script.lastPathComponent == "main.swift" ? script.deletingLastPathComponent() : script
      return named.deletingPathExtension().lastPathComponent
    }

    /// Compiles a script against the module, cached by its sources.
    nonisolated static func compile(_ script: URL,
                                    module: URL) throws -> URL
    {
      let files = sources(of: script)
      let texts = try files.map
      { file in
        guard let text = try? Data(contentsOf: file) else { throw Failure(description: "couldn't read \(file.path)") }
        return text
      }
      let folder = module.appendingPathComponent("built", isDirectory: true)
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

      let name = title(of: script).filter { $0.isLetter || $0.isNumber }
      let key = hash(texts + files.map { Data($0.path.utf8) })
      let binary = folder.appendingPathComponent("\(name.isEmpty ? "script" : name)-\(key)")
      if FileManager.default.isExecutableFile(atPath: binary.path) { return binary }

      // a script of several files makes enough to be worth the longer build of fast code
      let isWhole = files.count > 1
      let speed = isWhole ? [
        "-O",
        "-whole-module-optimization",
      ] : []
      let isLibrary = !isWhole && String(decoding: texts[0], as: UTF8.self).contains("@main")
      let library = isLibrary ? ["-parse-as-library"] : []

      let built = tool("swiftc", library + speed + files.map(\.path) + [
        "-o",
        binary.path,
      ] + implicitImport + sdkFlags(module))
      guard built.status == 0 else { throw Failure(description: built.output) }
      return binary
    }

    /// The scripts running now, so playing a stage doesn't start its own script a second time.
    @MainActor
    private(set) static var running: Set<URL> = []

    /// Returns whether `script` is running now, however its path was written, whether relative to the working folder or
    /// through a link.
    @MainActor
    static func isRunning(_ script: URL) -> Bool
    {
      running.contains(runningKey(script))
    }

    /// What to do once a running script has ended.
    @MainActor
    private static var ends: [URL: [@MainActor () -> Void]] = [:]

    /// Calls `then` once, when the run of `script` that is going on now has ended.
    @MainActor
    static func whenEnded(_ script: URL,
                          then: @escaping @MainActor () -> Void)
    {
      ends[runningKey(script), default: []].append(then)
    }

    /// Returns one url for a script file however its path was written, so the same file is never mistaken for two.
    nonisolated static func runningKey(_ script: URL) -> URL
    {
      script.absoluteURL.standardizedFileURL.resolvingSymlinksInPath()
    }

    #if !os(iOS) && !os(visionOS)
      /// The compiled scripts running now, so that stop can end them.
      private nonisolated(unsafe) static var children: [Process] = []
      /// The scripts that stop ended, so their exit doesn't read as a failure.
      private nonisolated(unsafe) static var stopped: Set<Int32> = []
      private static let childrenLock = NSLock()
    #endif

    /// Ends every script running now, along with the rest of its batch, even one that loops forever.
    nonisolated static func stopScripts()
    {
      #if !os(iOS) && !os(visionOS)
        let running = childrenLock.withLock
        {
          let running = children.filter(\.isRunning)
          stopped.formUnion(running.map(\.processIdentifier))
          return running
        }
        for process in running
        {
          process.terminate()
        }
      #endif
    }

    /// Runs the scripts in order, then calls done with the first failing exit status.
    @MainActor
    static func run(_ scripts: [URL],
                    layout: Layout,
                    arguments: [String] = [],
                    follow: Bool = false,
                    pace: Double? = nil,
                    done: @escaping @MainActor (Int32) -> Void = { _ in })
    {
      let started = Set(scripts.map(runningKey))
      running.formUnion(started)
      let done: @MainActor (Int32) -> Void =
      { code in
        running.subtract(started)
        done(code)
        for script in started
        {
          ends.removeValue(forKey: script)?.forEach { $0() }
        }
      }

      let server = ScriptServer.start(layout)
      let socket = server.socketPath
      let status: @Sendable (String) -> Void = { text in DispatchQueue.main.async { layout.status = text } }
      Thread.detachNewThread
      {
        var code: Int32 = 0
        do
        {
          status("Building the Kraken script module…")
          let module = try prepareModule()
          for script in scripts
          {
            status("Compiling \(script.lastPathComponent)…")
            let binary = try compile(script, module: module)
            status("Running \(script.lastPathComponent)…")
            Console.info("running \(Console.paint(script.lastPathComponent, .bold)) \(Console.paint(script.deletingLastPathComponent().path, .dim))")
            #if !os(iOS) && !os(visionOS)
              let child = try launch(binary.path,
                                     arguments,
                                     environment: environment(socket: socket,
                                                              script: script,
                                                              follow: follow,
                                                              pace: pace),
                                     directory: script.deletingLastPathComponent())
              { data in
                try? FileHandle.standardOutput.write(contentsOf: data)
                if let last = String(decoding: data,
                                     as: UTF8.self).split(separator: "\n").last
                {
                  status(String(last))
                }
              }

              childrenLock.withLock { children.append(child.process) }
              child.process.waitUntilExit()
              let ended = childrenLock.withLock
              {
                children.removeAll { $0 === child.process }
                return stopped.remove(child.process.processIdentifier) != nil
              }

              if ended
              {
                status("Stopped \(script.lastPathComponent)")
                break
              }

              if child.process.terminationStatus != 0
              {
                code = child.process.terminationStatus
                status("\(script.lastPathComponent) failed with exit code \(code)")
                break
              }
            #endif

            status("Ran \(script.lastPathComponent)")
          }
        }
        catch
        {
          Console.error("\(error)")
          status("Script failed, see the console")
          code = 1
        }

        let result = code
        DispatchQueue.main.async { done(result) }
      }
    }

    /// Runs the launch scripts and quits afterward when asked.
    @MainActor
    static func runLaunchScripts(_ options: KrakenArgs.Scripts,
                                 layout: Layout)
    {
      guard !options.files.isEmpty else { return }
      run(options.files,
          layout: layout,
          arguments: options.passthrough,
          follow: options.follow,
          pace: options.pace)
      { code in
        guard options.quit else { return }

        quit(code == 0 ? 0 : options.failureCode ?? code)
      }
    }

    /// Ends kraken with a code, first telling everything that stops on quit, so no frame or game step runs into the
    /// teardown.
    @MainActor
    static func quit(_ code: Int32) -> Never
    {
      #if os(macOS)
        NotificationCenter.default.post(name: NSApplication.willTerminateNotification,
                                        object: NSApplication.shared)
      #endif

      exit(code)
    }

    #if os(macOS)
      /// Runs a script chosen with File > Run Script.
      @MainActor
      static func choose(layout: Layout)
      {
        let request = FileRequest("Run Script",
                                  action: "Run",
                                  filter: .scripts)
        FileBrowser.askOne(request)
        { url in
          openStage(of: url, layout: layout) { run([url], layout: layout) }
        }
      }
    #endif

    /// Returns the stage that a script sits beside under its own name, which is the stage it plays, the way the script
    /// editor pairs them.
    nonisolated static func stage(of script: URL) -> URL?
    {
      [
        "usda",
        "usd",
        "usdc",
        "usdz",
      ]
      .map { script.deletingPathExtension().appendingPathExtension($0) }
      .first { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// Returns the script beside a stage under its own name, which is the script that plays it.
    nonisolated static func script(of stage: URL) -> URL?
    {
      let script = stage.deletingPathExtension().appendingPathExtension("swift")
      return FileManager.default.fileExists(atPath: script.path) ? script : nil
    }

    /// Opens the script's own stage in place of another one, then carries on. It never carries on when the swap is
    /// cancelled.
    @MainActor
    static func openStage(of script: URL,
                          layout: Layout,
                          then done: @escaping @MainActor () -> Void)
    {
      guard
        let stage = stage(of: script),
        stage.standardizedFileURL != layout.sceneURL?.standardizedFileURL
      else
      {
        done()
        return
      }

      layout.replaceStage(with: stage,
                          asking: true,
                          then: done)
    }
  }
}
