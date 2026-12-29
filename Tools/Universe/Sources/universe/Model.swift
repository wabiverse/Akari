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

/// A package that Akari builds with, as Akari or swift-usd asks for it.
struct Dependency
{
  let name: String
  let url: String
  let requirement: String
  let via: String

  var identity: String
  {
    name.lowercased()
  }
}

/// A dependency built from a folder beside Akari. It is cloned from `url` at `ref` when it is not there yet.
struct Entry: Codable, Equatable
{
  var name: String
  var url: String
  var ref: String
  var path: String
}

/// An OpenUSD fork or build that swift-usd's sources are converted from.
struct OpenUSD: Codable, Equatable
{
  var url: String
  var ref: String

  static let pixar = "https://github.com/PixarAnimationStudios/OpenUSD.git"
}

/// The contents of universe.json, which `make universe` saves and `make bundle` builds with.
struct Universe: Codable, Equatable
{
  var openusd: OpenUSD?
  var dependencies: [String: Entry] = [:]
}

/// Akari's checkout, what it asks for, and where `make universe` keeps its own state.
struct Workspace
{
  let root: URL

  var manifest: URL
  {
    root.appendingPathComponent("Package.swift")
  }

  var file: URL
  {
    root.appendingPathComponent("universe.json")
  }

  var state: URL
  {
    root.appendingPathComponent(".build/universe")
  }

  var checkouts: URL
  {
    root.appendingPathComponent(".build/checkouts")
  }

  // Everything that `make universe` clones lives here, beside Akari.
  static let folderName = "AkariUniverse"
  var universeFolder: URL
  {
    root.deletingLastPathComponent().appendingPathComponent(Workspace.folderName)
  }

  static func defaultPath(_ name: String) -> String
  {
    "../\(folderName)/\(name)"
  }

  init?(_ folder: URL)
  {
    root = folder.standardizedFileURL
    guard let text = try? String(contentsOf: manifest,
                                 encoding: .utf8),
      text.contains("Kraken") else { return nil }
  }

  func load() -> Universe
  {
    guard let data = try? Data(contentsOf: file) else { return Universe() }

    return (try? JSONDecoder().decode(Universe.self, from: data)) ?? Universe()
  }

  /// Saves the universe. An empty universe leaves no file, so Akari builds as its manifest says.
  func save(_ universe: Universe) throws
  {
    guard universe.openusd != nil || !universe.dependencies.isEmpty
    else
    {
      try? FileManager.default.removeItem(at: file)
      return
    }

    let encoder = JSONEncoder()
    encoder.outputFormatting = [
      .prettyPrinted,
      .sortedKeys,
      .withoutEscapingSlashes,
    ]
    try (encoder.encode(universe) + Data("\n".utf8)).write(to: file)
  }

  func absolute(_ path: String) -> URL
  {
    let expanded = (path as NSString).expandingTildeInPath
    return expanded.hasPrefix("/") ? URL(fileURLWithPath: expanded) : root.appendingPathComponent(expanded).standardizedFileURL
  }

  /// Returns what Akari asks for, then whatever swift-usd asks for that Akari does not.
  func dependencies(_ universe: Universe) -> [Dependency]
  {
    var found = Workspace.parse(manifest, via: "akari")
    var swiftUsd = checkouts.appendingPathComponent("swift-usd/Package.swift")
    if let entry = universe.dependencies["swift-usd"]
    {
      let local = absolute(entry.path).appendingPathComponent("Package.swift")
      if FileManager.default.fileExists(atPath: local.path) { swiftUsd = local }
    }

    let known = Set(found.map(\.identity))
    found += Workspace.parse(swiftUsd, via: "swift-usd").filter { !known.contains($0.identity) }

    // Anything that universe.json names but neither manifest does still shows up.
    let listed = Set(found.map(\.identity))
    for (key, entry) in universe.dependencies.sorted(by: { $0.key < $1.key }) where !listed.contains(key)
    {
      found.append(Dependency(name: entry.name,
                              url: entry.url,
                              requirement: "",
                              via: "universe"))
    }
    return found
  }

  static func parse(_ manifest: URL,
                    via: String) -> [Dependency]
  {
    guard let text = try? String(contentsOf: manifest, encoding: .utf8) else { return [] }

    let package = try! NSRegularExpression(pattern: #"\.package\(\s*url:\s*"([^"]+)"\s*,\s*(.*?)\)\s*,?\s*$"#)
    let helper = try! NSRegularExpression(pattern: #"func (\w+)\(_ name: String\)"#)
    let call = try! NSRegularExpression(pattern: #"^\s*(\w+)\("([^"]+)"\)\s*,?\s*$"#)
    let lines = text.split(separator: "\n").map(String.init).filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }

    // A helper like usd("usd_tf") fills a package name into one URL.
    var helpers = [String: (url: String, rule: String)]()
    var function = ""
    for line in lines
    {
      if let found = groups(helper, line) { function = found[0] }
      if let found = groups(package, line), found[0].contains(placeholder) { helpers[function] = (found[0], found[1]) }
    }

    var seen = Set<String>()
    var found = [Dependency]()
    for line in lines
    {
      var url = ""
      var rule = ""
      if let direct = groups(package, line), !direct[0].contains(placeholder)
      {
        url = direct[0]
        rule = direct[1]
      }
      else if let named = groups(call, line), let template = helpers[named[0]]
      {
        url = template.url.replacingOccurrences(of: placeholder, with: named[1])
        rule = template.rule
      }

      let name = repositoryName(url)
      guard !url.isEmpty, seen.insert(name.lowercased()).inserted else { continue }

      found.append(Dependency(name: name,
                              url: url,
                              requirement: requirement(rule),
                              via: via))
    }
    return found
  }

  /// What a helper in a manifest writes where the package name goes.
  private static let placeholder = #"\(name)"#

  private static func groups(_ pattern: NSRegularExpression,
                             _ line: String) -> [String]?
  {
    guard let match = pattern.firstMatch(in: line,
                                         range: NSRange(line.startIndex..., in: line)) else { return nil }

    return (1 ..< match.numberOfRanges).map
    {
      Range(match.range(at: $0),
            in: line).map { String(line[$0]) } ?? ""
    }
  }

  static func repositoryName(_ url: String) -> String
  {
    let last = url.split(separator: "/").last.map(String.init) ?? url
    return last.hasSuffix(".git") ? String(last.dropLast(4)) : last
  }

  /// Returns the version that a manifest asks for. A rule from 1.0.0 and up reads as from 1.0.0, and up to the next
  /// minor reads as minor 1.2.0.
  static func requirement(_ rule: String) -> String
  {
    let values = rule.split(separator: "\"",
                            omittingEmptySubsequences: false).enumerated().filter { $0.offset % 2 == 1 }.map { String($0.element) }
    let first = values.first ?? ""
    if rule.contains("..<") || rule.contains("...") { return values.joined(separator: " to ") }
    if rule.contains("upToNextMinor") { return "minor " + first }
    for word in [
      "from",
      "exact",
      "branch",
      "revision",
    ] where rule.contains(word + ":")
    {
      return word + " " + (word == "revision" ? String(first.prefix(10)) : first)
    }
    return first
  }

  /// Returns the version, branch or commit that Package.resolved settled on, by identity.
  func resolved() -> [String: String]
  {
    guard
      let data = try? Data(contentsOf: root.appendingPathComponent("Package.resolved")),
      let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
      let pins = json["pins"] as? [[String: Any]]
    else { return [:] }

    var result = [String: String]()
    for pin in pins
    {
      guard let identity = pin["identity"] as? String, let state = pin["state"] as? [String: Any] else { continue }

      if let version = state["version"] as? String { result[identity] = version }
      else if let branch = state["branch"] as? String { result[identity] = branch }
      else if let revision = state["revision"] as? String { result[identity] = String(revision.prefix(10)) }
    }
    return result
  }

  /// The folders that `make universe` cloned itself, which are the only ones it runs git in.
  var owned: Set<String>
  {
    get
    {
      guard let data = try? Data(contentsOf: state.appendingPathComponent("owned.json")) else { return [] }
      return Set((try? JSONDecoder().decode([String].self, from: data)) ?? [])
    }
    nonmutating set
    {
      try? FileManager.default.createDirectory(at: state, withIntermediateDirectories: true)
      try? JSONEncoder().encode(newValue.sorted()).write(to: state.appendingPathComponent("owned.json"))
    }
  }

  func owns(_ folder: URL) -> Bool
  {
    owned.contains(folder.standardizedFileURL.path)
  }
}

/// A branch or tag that a remote offers.
struct Ref: Equatable
{
  enum Kind { case tag, branch }

  let name: String
  let kind: Kind
}

/// Runs git without asking for credentials, so a private URL fails instead of hanging.
enum Git
{
  @discardableResult
  static func run(_ arguments: [String],
                  in folder: URL? = nil) -> (ok: Bool, output: String)
  {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    process.arguments = ["git"] + arguments
    if let folder { process.currentDirectoryURL = folder }

    var environment = ProcessInfo.processInfo.environment
    environment["GIT_TERMINAL_PROMPT"] = "0"
    process.environment = environment

    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = pipe
    do { try process.run() } catch { return (false, "\(error)") }

    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    let output = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    return (process.terminationStatus == 0, output)
  }

  /// Returns the tags with the newest version first, then the branches with main and dev on top.
  static func refs(_ url: String) -> (refs: [Ref], error: String?)
  {
    let result = run([
      "ls-remote",
      "--tags",
      "--heads",
      "--refs",
      url,
    ])
    guard result.ok else { return ([], result.output.split(separator: "\n").last.map(String.init) ?? "ls-remote failed") }

    var tags = [Ref]()
    var branches = [Ref]()
    for line in result.output.split(separator: "\n")
    {
      guard let reference = line.split(separator: "\t").last else { continue }

      if reference.hasPrefix("refs/tags/")
      {
        tags.append(Ref(name: String(reference.dropFirst(10)),
                        kind: .tag))
      }
      if reference.hasPrefix("refs/heads/")
      {
        branches.append(Ref(name: String(reference.dropFirst(11)),
                            kind: .branch))
      }
    }

    tags.sort { newer($0.name, than: $1.name) }
    let favorite = [
      "main",
      "master",
      "dev",
      "release",
    ]
    branches.sort
    {
      let left = favorite.firstIndex(of: $0.name) ?? favorite.count
      let right = favorite.firstIndex(of: $1.name) ?? favorite.count
      return left != right ? left < right : $0.name < $1.name
    }
    return (tags + branches, nil)
  }

  /// Returns the commit that a branch or tag points at now. A ref that no remote name matches is taken as a commit. It
  /// returns nil when the remote is unreachable.
  static func remoteCommit(_ url: String,
                           _ ref: String) -> String?
  {
    let name = ref.isEmpty ? "HEAD" : ref
    let result = run([
      "ls-remote",
      url,
      name,
      "refs/tags/\(name)^{}",
    ])
    guard result.ok else { return nil }

    // A peeled annotated tag names the commit itself, so it wins over the tag object.
    let lines = result.output.split(separator: "\n")
    let line = lines.first { $0.hasSuffix("^{}") } ?? lines.first
    return line.flatMap { $0.split(separator: "\t").first.map(String.init) } ?? ref
  }

  static func newer(_ left: String,
                    than right: String) -> Bool
  {
    func numbers(_ name: String) -> [Int]
    {
      name.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
    }
    let a = numbers(left)
    let b = numbers(right)
    if a.isEmpty != b.isEmpty { return !a.isEmpty }
    if a != b { return a.lexicographicallyPrecedes(b) == false }
    return left > right
  }

  /// Returns the branch that a folder is on, or else its tag, or else its commit.
  static func describe(_ folder: URL) -> String
  {
    let branch = run([
      "symbolic-ref",
      "--short",
      "-q",
      "HEAD",
    ], in: folder)
    if branch.ok, !branch.output.isEmpty { return branch.output }

    let tag = run([
      "describe",
      "--tags",
      "--exact-match",
    ], in: folder)
    if tag.ok, !tag.output.isEmpty { return tag.output }

    return run([
      "rev-parse",
      "--short",
      "HEAD",
    ], in: folder).output
  }

  static func dirty(_ folder: URL) -> Bool
  {
    !run([
      "status",
      "--porcelain",
      "--untracked-files=no",
    ], in: folder).output.isEmpty
  }
}
