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
  import UniformTypeIdentifiers
#endif

extension Kraken
{
  /// compiles kraken scripts with the toolchain on this mac and runs them
  enum ScriptHost
  {
    struct Failure: Error, CustomStringConvertible
    {
      var description: String
    }

    /// the kraken module sources shipped with the app
    nonisolated static func moduleSources() -> [URL]
    {
      guard let folder = Bundle.akariResource("ScriptKit", in: "Akari_Kraken") else { return [] }

      let files = (try? FileManager.default.contentsOfDirectory(at: folder,
                                                                includingPropertiesForKeys: nil)) ?? []
      return files.filter { $0.pathExtension == "swift" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    /// runs a tool and gives back its output and exit status
    nonisolated static func shell(_ tool: String,
                                  _ arguments: [String],
                                  environment: [String: String]? = nil)
      -> (output: String, status: Int32)
    {
      // ios can't start processes, but every other platform scripts run on can
      #if !os(iOS)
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

    /// runs a tool of the swift toolchain, swiftc, swift or sourcekit-lsp, and gives back its output and exit status
    nonisolated static func tool(_ name: String,
                                 _ arguments: [String]) -> (output: String, status: Int32)
    {
      guard let command = command(name) else { return (missingToolchain, -1) }
      return shell(command.path, command.arguments + arguments)
    }

    nonisolated static let missingToolchain =
      "no Swift toolchain found, install one from swift.org or with xcode-select --install, or point KRAKEN_SWIFT_TOOLCHAIN at its usr/bin"

    /// returns how to start a tool of the swift toolchain on this machine, or nil when there is none
    ///
    /// a mac asks xcrun, which follows xcode-select, DEVELOPER_DIR and TOOLCHAINS. other platforms look in
    /// KRAKEN_SWIFT_TOOLCHAIN, then swiftly, then PATH, then the folders the swift.org installers use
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

    /// returns the path of a tool in a folder when it exists and can run, adding exe on windows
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

    /// returns the folders a toolchain may live in, with the ones the user chose first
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
        // the installers keep one folder per version, and the newest one wins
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

    #if !os(iOS)
      /// a tool that keeps running, which takes text through its input and reports its output as it comes
      struct Child: @unchecked Sendable
      {
        let process: Process
        let input: FileHandle
      }

      /// starts a tool that keeps running after the call, like the swift repl, sourcekit-lsp or a compiled script
      ///
      /// output and errors arrive in chunks on a background queue. errors go to the output handler unless an
      /// errors handler is given, and the exit handler runs once with the status when the tool ends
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

    /// the compiler and sdk scripts build against
    struct Toolchain
    {
      /// everything swiftc --version prints
      var banner: String
      var sdkPath: String
      var sdkVersion: String

      /// the swift version number read from the banner
      var swift: String
      {
        let words = banner.split(whereSeparator: \.isWhitespace)
        guard let index = words.firstIndex(of: "version"), words.indices.contains(index + 1) else { return "" }
        return String(words[index + 1])
      }
    }

    /// reads which compiler and sdk the toolchain has, since a module built with another one won't import
    nonisolated static func toolchain() throws -> Toolchain
    {
      let version = tool("swiftc", ["--version"])
      guard version.status == 0 else { throw Failure(description: version.status == -1 ? version.output : "\(missingToolchain)\n\(version.output)") }

      // only a mac has an sdk to name, linux needs none and windows finds its own through SDKROOT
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

    /// builds the kraken module once per source and compiler version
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

    /// the file name this platform gives the kraken module library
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

    /// the flags an editor or swiftc needs to import kraken
    nonisolated static func sdkFlags(_ module: URL) -> [String]
    {
      // windows has no rpath, so it finds the dll beside the script or on PATH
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

    /// returns the environment a script starts with, which holds the socket back to kraken and how the script runs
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

    /// compiles a script against the module, cached by its source
    nonisolated static func compile(_ script: URL,
                                    module: URL) throws -> URL
    {
      guard let source = try? Data(contentsOf: script) else { throw Failure(description: "couldn't read \(script.path)") }
      let folder = module.appendingPathComponent("built", isDirectory: true)
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      let name = script.deletingPathExtension().lastPathComponent.filter { $0.isLetter || $0.isNumber }
      let key = hash([
        source,
        Data(script.path.utf8),
      ])
      let binary = folder.appendingPathComponent("\(name.isEmpty ? "script" : name)-\(key)")
      if FileManager.default.isExecutableFile(atPath: binary.path) { return binary }
      let text = String(decoding: source, as: UTF8.self)
      let library = text.contains("@main") ? ["-parse-as-library"] : []
      let built = tool("swiftc", library + [
        script.path,
        "-o",
        binary.path,
      ] + sdkFlags(module))
      guard built.status == 0 else { throw Failure(description: built.output) }
      return binary
    }

    /// runs the scripts in order then calls done with the first failing exit status
    @MainActor
    static func run(_ scripts: [URL],
                    layout: Layout,
                    arguments: [String] = [],
                    follow: Bool = false,
                    pace: Double? = nil,
                    done: @escaping @MainActor (Int32) -> Void = { _ in })
    {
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
            #if !os(iOS)
              let child = try launch(binary.path,
                                     arguments,
                                     environment: environment(socket: socket,
                                                              script: script,
                                                              follow: follow,
                                                              pace: pace),
                                     directory: script.deletingLastPathComponent())
              { data in
                FileHandle.standardOutput.write(data)
                if let last = String(decoding: data,
                                     as: UTF8.self).split(separator: "\n").last
                {
                  status(String(last))
                }
              }

              child.process.waitUntilExit()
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

    /// runs the launch scripts and quits after when asked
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
        exit(code == 0 ? 0 : options.failureCode ?? code)
      }
    }

    #if os(macOS)
      /// file run script
      @MainActor
      static func choose(layout: Layout)
      {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "swift")].compactMap(\.self)
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        run([url], layout: layout)
      }
    #endif
  }
}
