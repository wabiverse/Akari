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

/// The clones, checkouts, OpenUSD conversion and SwiftPM edits. Nothing is ever pushed.
struct Operations
{
  let workspace: Workspace
  var log: (String) -> Void = { print($0) }

  private var fileManager: FileManager
  {
    .default
  }

  private var linksFile: URL
  {
    workspace.state.appendingPathComponent("links.json")
  }

  private var openusdStamp: URL
  {
    workspace.state.appendingPathComponent("openusd.json")
  }

  /// Clones a missing folder and moves a folder that `make universe` cloned to its ref. Any other folder is left alone.
  @discardableResult
  func sync(_ entry: Entry) -> Bool
  {
    let folder = workspace.absolute(entry.path)

    if !fileManager.fileExists(atPath: folder.path)
    {
      log(note("cloning", "\(entry.name) from \(entry.url)"))
      try? fileManager.createDirectory(at: folder.deletingLastPathComponent(),
                                       withIntermediateDirectories: true)

      let clone = Git.run([
        "clone",
        "--quiet",
        entry.url,
        folder.path,
      ])
      guard clone.ok else { return failed("could not clone \(entry.name)", clone.output) }

      workspace.owned = workspace.owned.union([folder.standardizedFileURL.path])
      return checkout(entry, in: folder)
    }

    guard workspace.owns(folder)
    else
    {
      log(note("yours", "\(entry.name) builds from \(entry.path) as it is, on \(Git.describe(folder))"))
      return hasManifest(folder, entry)
    }

    if Git.dirty(folder)
    {
      log(note("kept", "\(entry.name) has local edits, left on \(Git.describe(folder))"))
      return hasManifest(folder, entry)
    }
    return checkout(entry, in: folder)
  }

  private func checkout(_ entry: Entry,
                        in folder: URL) -> Bool
  {
    Git.run([
      "remote",
      "set-url",
      "origin",
      entry.url,
    ], in: folder)
    let fetch = Git.run([
      "fetch",
      "--quiet",
      "--tags",
      "--force",
      "origin",
    ], in: folder)
    guard fetch.ok else { return failed("could not fetch \(entry.name)", fetch.output) }

    var ref = entry.ref
    if ref.isEmpty
    {
      Git.run([
        "remote",
        "set-head",
        "origin",
        "--auto",
      ], in: folder)
      let head = Git.run([
        "symbolic-ref",
        "--short",
        "refs/remotes/origin/HEAD",
      ], in: folder).output
      ref = head.hasPrefix("origin/") ? String(head.dropFirst(7)) : "main"
    }

    func exists(_ name: String) -> Bool
    {
      Git.run([
        "rev-parse",
        "--verify",
        "--quiet",
        name + "^{commit}",
      ], in: folder).ok
    }

    let result: (ok: Bool, output: String)
    if exists("refs/remotes/origin/" + ref)
    {
      result = Git.run([
        "checkout",
        "--quiet",
        "-B",
        ref,
        "origin/" + ref,
      ], in: folder)
    }
    else if exists(ref)
    {
      result = Git.run([
        "checkout",
        "--quiet",
        "--detach",
        ref,
      ], in: folder)
    }
    // A version from a manifest is often tagged with a leading v.
    else if exists("v" + ref)
    {
      result = Git.run([
        "checkout",
        "--quiet",
        "--detach",
        "v" + ref,
      ], in: folder)
    }
    else
    {
      return failed("\(entry.name) has no branch, tag or commit named \(ref)", "")
    }

    guard result.ok else { return failed("could not check out \(ref) in \(entry.name)", result.output) }

    log(note("ready", "\(entry.name) on \(Git.describe(folder)) in \(entry.path)"))
    return hasManifest(folder, entry)
  }

  private func hasManifest(_ folder: URL,
                           _ entry: Entry) -> Bool
  {
    guard fileManager.fileExists(atPath: folder.appendingPathComponent("Package.swift").path)
    else { return failed("\(entry.path) has no Package.swift", "") }

    return true
  }

  /// Syncs every folder that universe.json names, then swift-usd converted from the OpenUSD it asks for.
  func syncAll(_ universe: Universe,
               reconvert: Bool = false) -> Bool
  {
    var ok = true
    for (key, entry) in universe.dependencies.sorted(by: { $0.key < $1.key })
    {
      if key == "swift-usd", universe.openusd != nil { continue }
      ok = sync(entry) && ok
    }
    if let openusd = universe.openusd
    {
      ok = convert(openusd,
                   universe,
                   reconvert: reconvert) && ok
    }
    return ok
  }

  /// Regenerates swift-usd from an OpenUSD fork or branch with its own ousd tool.
  func convert(_ openusd: OpenUSD,
               _ universe: Universe,
               reconvert: Bool = false) -> Bool
  {
    guard let entry = universe.dependencies["swift-usd"]
    else { return failed("a custom openusd needs swift-usd taken from a folder, mark swift-usd local first", "") }

    let folder = workspace.absolute(entry.path)
    if fileManager.fileExists(atPath: folder.path), !workspace.owns(folder)
    {
      return failed("\(entry.path) is your own checkout, openusd is only converted into a swift-usd make universe cloned",
                    "point swift-usd at \(Workspace.defaultPath("swift-usd")) instead")
    }

    // A branch moves under the same name, so a conversion is only reused for the exact commits and converter it came
    // from.
    let converted = fileManager.fileExists(atPath: folder.path)
      && fileManager.fileExists(atPath: packagesFile.path)
    let openusdCommit = Git.remoteCommit(openusd.url, openusd.ref)
    let swiftUsdCommit = Git.remoteCommit(entry.url, entry.ref)
    let converter = Git.run([
      "log",
      "-1",
      "--format=%H",
      "--",
      "Tools/Universe",
    ], in: workspace.root).output

    guard let openusdCommit, let swiftUsdCommit
    else
    {
      guard converted, !reconvert
      else { return failed("could not reach \(openusd.url) or \(entry.url)", "a custom openusd is converted from them") }

      log(note("kept", "could not check openusd \(openusd.ref) for changes, the last conversion stays"))
      return true
    }

    let stamp = [
      openusd.url,
      openusdCommit,
      entry.url,
      swiftUsdCommit,
      converter,
    ]
    .joined(separator: " ")

    if !reconvert, converted, (try? String(contentsOf: openusdStamp, encoding: .utf8)) == stamp
    {
      log(note("ready", "swift-usd already converted from openusd \(openusd.ref)"))
      return true
    }

    try? fileManager.removeItem(at: openusdStamp)
    try? fileManager.removeItem(at: packagesFile)

    // Anything left from an earlier conversion is removed, including ignored files like ousd's OpenUSD clone.
    log(note("openusd", "clearing the last conversion out of \(Workspace.folderName)"))
    try? fileManager.removeItem(at: openusdPackages)

    guard fileManager.clear(folder)
    else { return failed("could not clear \(entry.path), close anything that has it open and run sync again", "") }

    guard sync(entry) else { return false }

    // OpenUSD lives in the usd_* packages, so their sources go back into swift-usd for ousd and out again afterward.
    guard let packages = fetchOpenUSDPackages(for: folder) else { return false }

    let released = Self.includes(of: packages)
    guard unsplit(packages,
                  into: folder) else { return false }

    log(note("openusd", "converting swift-usd from \(openusd.url) at \(openusd.ref), this takes a while"))

    let update = stream([
      "swift",
      "run",
      "-c",
      "release",
      "ousd",
      "update",
      openusd.ref,
      "--url",
      openusd.url,
      "-d",
      ".",
    ],
    in: folder)
    guard update else { return failed("ousd update failed", "") }

    let headers = folder.appendingPathComponent("Tools/vanilla-headers.py")
    if fileManager.fileExists(atPath: headers.path)
    {
      // ousd moves the headers out of its OpenUSD clone, so the vanilla paths are read from the whole tree.
      let vanilla = folder.appendingPathComponent(".build/OpenUSD")
      let restore = Git.run([
        "checkout",
        "--quiet",
        "--",
        ".",
      ], in: vanilla)
      guard restore.ok else { return failed("could not restore the openusd clone ousd converted", restore.output) }

      guard stream([
        "python3",
        headers.path,
        "--vanilla",
        vanilla.path,
      ],
      in: folder)
      else { return failed("vanilla header paths failed", "") }
    }

    guard split(packages, from: folder),
          addIncludedPackages(packages,
                              released: released) else { return false }

    // swift-usd's Swift API follows the schemas that the custom OpenUSD has, not the released ones.
    log(note("openusd", "generating the swift api of the converted schemas"))
    guard stream([
      "swift",
      "run",
      "-c",
      "release",
      "ousd",
      "schemas",
      "--packages",
      openusdPackages.path,
      "-d",
      ".",
    ],
    in: folder)
    else { return failed("ousd schemas failed", "") }

    try? fileManager.createDirectory(at: workspace.state, withIntermediateDirectories: true)
    try? stamp.write(to: openusdStamp,
                     atomically: true,
                     encoding: .utf8)
    try? openusdPackages.path.write(to: packagesFile,
                                    atomically: true,
                                    encoding: .utf8)
    log(note("ready", "swift-usd and \(packages.count) usd packages converted from openusd \(openusd.ref)"))
    return true
  }

  /// Returns the dependencies that universe.json no longer names to SwiftPM, and clones folders that are missing.
  func prepare(_ universe: Universe) -> Bool
  {
    let wanted = Dictionary(uniqueKeysWithValues: universe.dependencies.values.map { ($0.name, workspace.absolute($0.path).path) })
    var ok = unlink(except: wanted)

    // Without a custom OpenUSD, swift-usd asks GitHub for the usd_* packages again.
    if let openusd = universe.openusd
    {
      if !fileManager.fileExists(atPath: packagesFile.path)
      {
        log(note("openusd", "\(openusd.ref) is not converted yet, universe sync converts it"))
      }
    }
    else
    {
      try? fileManager.removeItem(at: packagesFile)
    }

    for entry in universe.dependencies.values where !fileManager.fileExists(atPath: workspace.absolute(entry.path).path)
    {
      ok = sync(entry) && ok
    }

    // Released swift-usd may not ask for the local usd_* packages, so SwiftPM edits it before the update and from
    // GitHub.
    ok = link(universe,
              fromGitHub: true) && ok
    if !universe.dependencies.isEmpty
    {
      log(note("universe", "\(universe.dependencies.count) dependencies from local folders, make universe to change them"))
    }
    return ok
  }

  /// SwiftPM edits each dependency to build from its folder, since a path in the manifest would conflict with its URL.
  func link(_ universe: Universe,
            fromGitHub: Bool = false) -> Bool
  {
    var links = links
    var ok = true

    for (key, entry) in universe.dependencies.sorted(by: { $0.key < $1.key })
    {
      let folder = workspace.absolute(entry.path)
      guard fileManager.fileExists(atPath: folder.path) else { continue }

      if links[entry.name] != folder.path
      {
        let edit = package([
          "edit",
          key,
          "--path",
          folder.path,
        ],
        fromGitHub: fromGitHub)
        guard edit.ok
        else
        {
          ok = failed("swiftpm could not build \(entry.name) from \(entry.path)", edit.output)
          continue
        }
        links[entry.name] = folder.path
        self.links = links
      }

      // swift-bundler looks for an edited package under .build/checkouts by its repository name.
      let checkout = workspace.checkouts.appendingPathComponent(entry.name)
      if isLink(checkout) || fileManager.fileExists(atPath: checkout.path)
      {
        try? fileManager.removeItem(at: checkout)
      }
      try? fileManager.createDirectory(at: workspace.checkouts, withIntermediateDirectories: true)
      try? fileManager.createSymbolicLink(at: checkout, withDestinationURL: folder)
    }
    return ok
  }

  /// Returns edited dependencies to SwiftPM. The folders stay.
  @discardableResult
  func unlink(except wanted: [String: String] = [:]) -> Bool
  {
    var links = links
    var ok = true

    for (name, folder) in links.sorted(by: { $0.key < $1.key }) where wanted[name] != folder
    {
      let checkout = workspace.checkouts.appendingPathComponent(name)
      if isLink(checkout) { try? fileManager.removeItem(at: checkout) }

      // Without force, SwiftPM refuses while the folder has edits. The folder stays either way.
      let unedit = package([
        "unedit",
        "--force",
        name.lowercased(),
      ])
      if !unedit.ok, !unedit.output.contains("not in edit mode")
      {
        ok = failed("swiftpm could not take \(name) back", unedit.output)
        continue
      }
      links[name] = nil
      self.links = links
    }
    return ok
  }

  /// The folder that each edited dependency builds from, by repository name.
  private var links: [String: String]
  {
    get
    {
      guard let data = try? Data(contentsOf: linksFile) else { return [:] }
      return (try? JSONDecoder().decode([String: String].self, from: data)) ?? [:]
    }
    nonmutating set
    {
      guard !newValue.isEmpty
      else
      {
        try? fileManager.removeItem(at: linksFile)
        return
      }
      try? fileManager.createDirectory(at: workspace.state, withIntermediateDirectories: true)
      try? JSONEncoder().encode(newValue).write(to: linksFile)
    }
  }

  /// Runs a swift package command in Akari's folder, with the environment that make resolved it with. From GitHub,
  /// every usd_* package resolves as released, before SwiftPM can know that swift-usd builds from a folder.
  private func package(_ arguments: [String],
                       fromGitHub: Bool = false) -> (ok: Bool, output: String)
  {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    process.arguments = [
      "swift",
      "package",
    ] + arguments
    process.currentDirectoryURL = workspace.root

    if fromGitHub
    {
      var environment = ProcessInfo.processInfo.environment
      environment["SWIFTUSD_PACKAGES"] = nil
      process.environment = environment
    }

    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = pipe
    do { try process.run() } catch { return (false, "\(error)") }

    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return (process.terminationStatus == 0, String(decoding: data,
                                                   as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
  }

  private func isLink(_ url: URL) -> Bool
  {
    (try? fileManager.destinationOfSymbolicLink(atPath: url.path)) != nil
  }

  /// Runs a command whose output goes straight to the terminal.
  func stream(_ arguments: [String],
              in folder: URL) -> Bool
  {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    process.arguments = arguments
    process.currentDirectoryURL = folder
    do { try process.run() } catch { return false }

    process.waitUntilExit()
    return process.terminationStatus == 0
  }

  func note(_ label: String,
            _ text: String) -> String
  {
    let color = label == "yours" ? Style.sky : label == "kept" ? Style.gold : label == "ready" ? Style.mint : Style.violet
    return "  " + color + Style.bold + label.padding(toLength: 9,
                                                     withPad: " ",
                                                     startingAt: 0) + Style.reset + Style.text + text + Style.reset
  }

  @discardableResult
  func failed(_ text: String,
              _ detail: String) -> Bool
  {
    log("  " + Style.red + Style.bold + "error    " + Style.reset + Style.text + text + Style.reset)
    if !detail.isEmpty { log("           " + Style.muted + detail + Style.reset) }
    return false
  }
}
