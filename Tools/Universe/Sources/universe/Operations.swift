import Foundation

// clones, checkouts, the openusd conversion and the swiftpm edits, nothing is ever pushed
struct Operations
{
  let workspace: Workspace
  var log: (String) -> Void = { print($0) }

  private var fileManager: FileManager { .default }
  private var linksFile: URL { workspace.state.appendingPathComponent("links.json") }
  private var openusdStamp: URL { workspace.state.appendingPathComponent("openusd.json") }

  // clones a missing folder and moves one make universe cloned to its ref, any other is left alone
  @discardableResult
  func sync(_ entry: Entry, convertedIsClean: Bool = false) -> Bool
  {
    let folder = workspace.absolute(entry.path)

    if !fileManager.fileExists(atPath: folder.path)
    {
      log(note("cloning", "\(entry.name) from \(entry.url)"))
      try? fileManager.createDirectory(at: folder.deletingLastPathComponent(), withIntermediateDirectories: true)

      let clone = Git.run(["clone", "--quiet", entry.url, folder.path])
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
      guard convertedIsClean
      else
      {
        log(note("kept", "\(entry.name) has local edits, left on \(Git.describe(folder))"))
        return hasManifest(folder, entry)
      }

      // only the openusd conversion edited this folder and it runs again right after
      Git.run(["reset", "--hard", "--quiet"], in: folder)
      Git.run(["clean", "-fdq"], in: folder)
    }
    return checkout(entry, in: folder)
  }

  private func checkout(_ entry: Entry, in folder: URL) -> Bool
  {
    Git.run(["remote", "set-url", "origin", entry.url], in: folder)
    let fetch = Git.run(["fetch", "--quiet", "--tags", "--force", "origin"], in: folder)
    guard fetch.ok else { return failed("could not fetch \(entry.name)", fetch.output) }

    var ref = entry.ref
    if ref.isEmpty
    {
      Git.run(["remote", "set-head", "origin", "--auto"], in: folder)
      let head = Git.run(["symbolic-ref", "--short", "refs/remotes/origin/HEAD"], in: folder).output
      ref = head.hasPrefix("origin/") ? String(head.dropFirst(7)) : "main"
    }

    func exists(_ name: String) -> Bool
    {
      Git.run(["rev-parse", "--verify", "--quiet", name + "^{commit}"], in: folder).ok
    }

    let result: (ok: Bool, output: String)
    if exists("refs/remotes/origin/" + ref)
    {
      result = Git.run(["checkout", "--quiet", "-B", ref, "origin/" + ref], in: folder)
    }
    else if exists(ref)
    {
      result = Git.run(["checkout", "--quiet", "--detach", ref], in: folder)
    }
    // a version from a manifest is often tagged with a leading v
    else if exists("v" + ref)
    {
      result = Git.run(["checkout", "--quiet", "--detach", "v" + ref], in: folder)
    }
    else
    {
      return failed("\(entry.name) has no branch, tag or commit named \(ref)", "")
    }

    guard result.ok else { return failed("could not check out \(ref) in \(entry.name)", result.output) }

    log(note("ready", "\(entry.name) on \(Git.describe(folder)) in \(entry.path)"))
    return hasManifest(folder, entry)
  }

  private func hasManifest(_ folder: URL, _ entry: Entry) -> Bool
  {
    guard fileManager.fileExists(atPath: folder.appendingPathComponent("Package.swift").path)
    else { return failed("\(entry.path) has no Package.swift", "") }

    return true
  }

  // every folder universe.json names, then swift-usd converted from the openusd it asks for
  func syncAll(_ universe: Universe) -> Bool
  {
    var ok = true
    for (key, entry) in universe.dependencies.sorted(by: { $0.key < $1.key })
    {
      if key == "swift-usd", universe.openusd != nil { continue }
      ok = sync(entry) && ok
    }
    if let openusd = universe.openusd
    {
      ok = convert(openusd, universe) && ok
    }
    return ok
  }

  // regenerates swift-usd from an openusd fork or branch with its own ousd tool
  func convert(_ openusd: OpenUSD, _ universe: Universe) -> Bool
  {
    guard let entry = universe.dependencies["swift-usd"]
    else { return failed("a custom openusd needs swift-usd taken from a folder, mark swift-usd local first", "") }

    let folder = workspace.absolute(entry.path)
    if fileManager.fileExists(atPath: folder.path), !workspace.owns(folder)
    {
      return failed("\(entry.path) is your own checkout, openusd is only converted into a swift-usd make universe cloned",
                    "point swift-usd at \(Workspace.defaultPath("swift-usd")) instead")
    }

    let stamp = "\(openusd.url) \(openusd.ref) \(entry.url) \(entry.ref)"
    if fileManager.fileExists(atPath: folder.path),
       (try? String(contentsOf: openusdStamp, encoding: .utf8)) == stamp
    {
      log(note("ready", "swift-usd already converted from openusd \(openusd.ref)"))
      return true
    }

    guard sync(entry, convertedIsClean: true) else { return false }

    log(note("openusd", "converting swift-usd from \(openusd.url) at \(openusd.ref), this takes a while"))
    try? fileManager.removeItem(at: openusdStamp)

    let update = stream(["swift", "run", "-c", "release", "ousd", "update", openusd.ref, "--url", openusd.url, "-d", "."], in: folder)
    guard update else { return failed("ousd update failed", "") }

    let headers = folder.appendingPathComponent("Tools/vanilla-headers.py")
    if fileManager.fileExists(atPath: headers.path)
    {
      guard stream(["python3", headers.path, "--vanilla", folder.appendingPathComponent(".build/OpenUSD").path], in: folder)
      else { return failed("vanilla header paths failed", "") }
    }

    try? fileManager.createDirectory(at: workspace.state, withIntermediateDirectories: true)
    try? stamp.write(to: openusdStamp, atomically: true, encoding: .utf8)
    log(note("ready", "swift-usd converted from openusd \(openusd.ref)"))
    return true
  }

  // returns dependencies universe.json no longer names to swiftpm and clones folders that are missing
  func prepare(_ universe: Universe) -> Bool
  {
    let wanted = Dictionary(uniqueKeysWithValues: universe.dependencies.values.map { ($0.name, workspace.absolute($0.path).path) })
    var ok = unlink(except: wanted)

    for entry in universe.dependencies.values where !fileManager.fileExists(atPath: workspace.absolute(entry.path).path)
    {
      ok = sync(entry) && ok
    }
    if !universe.dependencies.isEmpty
    {
      log(note("universe", "\(universe.dependencies.count) dependencies from local folders, make universe to change them"))
    }
    return ok
  }

  // swiftpm edits each dependency to build from its folder, a path in the manifest would conflict with its url
  func link(_ universe: Universe) -> Bool
  {
    var links = self.links
    var ok = true

    for (key, entry) in universe.dependencies.sorted(by: { $0.key < $1.key })
    {
      let folder = workspace.absolute(entry.path)
      guard fileManager.fileExists(atPath: folder.path) else { continue }

      if links[entry.name] != folder.path
      {
        let edit = package(["edit", key, "--path", folder.path])
        guard edit.ok
        else
        {
          ok = failed("swiftpm could not build \(entry.name) from \(entry.path)", edit.output)
          continue
        }
        links[entry.name] = folder.path
        self.links = links
      }

      // swift-bundler looks for an edited package under .build/checkouts by its repository name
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

  // returns edited dependencies to swiftpm, the folders stay
  @discardableResult
  func unlink(except wanted: [String: String] = [:]) -> Bool
  {
    var links = self.links
    var ok = true

    for (name, folder) in links.sorted(by: { $0.key < $1.key }) where wanted[name] != folder
    {
      let checkout = workspace.checkouts.appendingPathComponent(name)
      if isLink(checkout) { try? fileManager.removeItem(at: checkout) }

      // without force swiftpm refuses while the folder has edits, the folder stays either way
      let unedit = package(["unedit", "--force", name.lowercased()])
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

  // the folder each edited dependency builds from, by repository name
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

  // a swift package command in akari's folder, with the environment make resolved it with
  private func package(_ arguments: [String]) -> (ok: Bool, output: String)
  {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    process.arguments = ["swift", "package"] + arguments
    process.currentDirectoryURL = workspace.root

    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = pipe
    do { try process.run() } catch { return (false, "\(error)") }

    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return (process.terminationStatus == 0, String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
  }

  private func isLink(_ url: URL) -> Bool
  {
    (try? fileManager.destinationOfSymbolicLink(atPath: url.path)) != nil
  }

  // a command whose output goes straight to the terminal
  func stream(_ arguments: [String], in folder: URL) -> Bool
  {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    process.arguments = arguments
    process.currentDirectoryURL = folder
    do { try process.run() } catch { return false }

    process.waitUntilExit()
    return process.terminationStatus == 0
  }

  private func note(_ label: String, _ text: String) -> String
  {
    let color = label == "yours" ? Style.sky : label == "kept" ? Style.gold : label == "ready" ? Style.mint : Style.violet
    return "  " + color + Style.bold + label.padding(toLength: 9, withPad: " ", startingAt: 0) + Style.reset + Style.text + text + Style.reset
  }

  private func failed(_ text: String, _ detail: String) -> Bool
  {
    log("  " + Style.red + Style.bold + "error    " + Style.reset + Style.text + text + Style.reset)
    if !detail.isEmpty { log("           " + Style.muted + detail + Style.reset) }
    return false
  }
}
