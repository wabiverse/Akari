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

/// OpenUSD itself lives in swift-usd's usd_* packages, and a custom OpenUSD is converted into local copies of them.
/// swift-usd's usd() helper builds every one of them from SWIFTUSD_PACKAGES, which make sets from `packagesFile`.
extension Operations
{
  /// The folder of converted usd_* packages, each one named like its repository as usd() expects.
  var openusdPackages: URL
  {
    workspace.universeFolder.appendingPathComponent("openusd")
  }

  /// Holds the folder that make passes as SWIFTUSD_PACKAGES. It only exists once a custom OpenUSD is converted.
  var packagesFile: URL
  {
    workspace.state.appendingPathComponent("packages")
  }

  /// Fetches every usd_* package that swift-usd asks for, and every one that those ask for, at the version swift-usd
  /// names.
  func fetchOpenUSDPackages(for swiftUsd: URL) -> [URL]?
  {
    guard let manifest = try? String(contentsOf: swiftUsd.appendingPathComponent("Package.swift"),
                                     encoding: .utf8)
    else
    {
      failed("swift-usd has no Package.swift", "")
      return nil
    }

    guard let version = Self.matches(#"\\\(name\)\.git", exact: "([0-9][0-9.]*)""#, in: manifest).first
    else
    {
      failed("swift-usd names no version for its usd packages", "this swift-usd still builds openusd itself")
      return nil
    }

    log(note("openusd", "fetching the usd packages at \(version) into \(Workspace.defaultPath("openusd"))"))
    try? FileManager.default.createDirectory(at: openusdPackages, withIntermediateDirectories: true)

    var seen: Set<String> = []
    // Akari asks for the Storm and Embree packages itself.
    let akari = (try? String(contentsOf: workspace.manifest, encoding: .utf8)) ?? ""
    var wave = Self.packageNames(in: manifest) + Self.packageNames(in: akari)
    var folders: [URL] = []

    while !wave.isEmpty
    {
      let names = Set(wave).subtracting(seen).sorted()
      seen.formUnion(names)

      let errors = Errors()
      DispatchQueue.concurrentPerform(iterations: names.count)
      { index in
        if let error = fetchPackage(names[index], version) { errors.add(error) }
      }

      guard errors.all.isEmpty
      else
      {
        failed("could not fetch every usd package", errors.all.sorted().joined(separator: "\n           "))
        return nil
      }

      wave = []
      for name in names
      {
        let folder = openusdPackages.appendingPathComponent(name)
        folders.append(folder)

        let text = (try? String(contentsOf: folder.appendingPathComponent("Package.swift"),
                                encoding: .utf8)) ?? ""
        wave += Self.packageNames(in: text)
      }
    }

    guard !folders.isEmpty
    else
    {
      failed("swift-usd asks for no usd packages", "")
      return nil
    }

    return folders
  }

  /// Copies each package's sources into swift-usd, laid out the way ousd converts them.
  func unsplit(_ packages: [URL],
               into swiftUsd: URL) -> Bool
  {
    let sources = swiftUsd.appendingPathComponent("Sources")

    for package in packages
    {
      for name in Self.sourceFolders(of: package)
      {
        let staged = sources.appendingPathComponent(name)
        try? FileManager.default.removeItem(at: staged)

        do
        {
          try FileManager.default.copyItem(at: package.appendingPathComponent("Sources/\(name)"),
                                           to: staged)
        }
        catch { return failed("could not stage \(name) from \(package.lastPathComponent)", "\(error)") }
      }
    }
    return true
  }

  /// Moves the converted sources back into the package each one came from.
  func split(_ packages: [URL],
             from swiftUsd: URL) -> Bool
  {
    let sources = swiftUsd.appendingPathComponent("Sources")

    for package in packages
    {
      for name in Self.sourceFolders(of: package)
      {
        let converted = sources.appendingPathComponent(name)
        let original = package.appendingPathComponent("Sources/\(name)")
        guard FileManager.default.fileExists(atPath: converted.path) else { continue }

        do
        {
          try FileManager.default.removeItem(at: original)
          try FileManager.default.moveItem(at: converted, to: original)
        }
        catch { return failed("could not move \(name) back into \(package.lastPathComponent)", "\(error)") }
      }
    }
    return true
  }

  /// Returns the header folders that each package's targets include, by package and target.
  static func includes(of packages: [URL]) -> [String: Set<String>]
  {
    var includes: [String: Set<String>] = [:]
    for package in packages
    {
      for target in sourceFolders(of: package)
      {
        includes["\(package.lastPathComponent)/\(target)"] = includedFolders(in: package.appendingPathComponent("Sources/\(target)"))
      }
    }
    return includes
  }

  /// A custom OpenUSD can include a library that the released package never asked for, and each one found goes into its
  /// manifest. Only includes that the released sources did not have count, since a released manifest leaves some out on
  /// purpose.
  func addIncludedPackages(_ packages: [URL],
                           released: [String: Set<String>]) -> Bool
  {
    // pxr is the namespace folder that every package reaches already.
    var owners: [String: String] = [:]
    for package in packages
    {
      for target in Self.sourceFolders(of: package) where target != "pxr"
      {
        owners[target] = package.lastPathComponent
      }
    }

    for package in packages
    {
      let name = package.lastPathComponent
      let file = package.appendingPathComponent("Package.swift")
      guard var manifest = try? String(contentsOf: file, encoding: .utf8) else { continue }

      let asked = Set(Self.packageNames(in: manifest))
      var added: Set<String> = []

      for target in Self.sourceFolders(of: package)
      {
        let included = Self.includedFolders(in: package.appendingPathComponent("Sources/\(target)"))
          .subtracting(released["\(name)/\(target)"] ?? [])
        let products = Set(Self.matches(#"\.product\(name: "(usd_[A-Za-z0-9_]+)""#,
                                        in: Self.targetBlock(target, in: manifest)))
        let missing = Set(included.compactMap { owners[$0] })
          .subtracting(products)
          .subtracting([name])
          .sorted()
        guard !missing.isEmpty else { continue }

        let opening = "name: \"\(target)\",\n      dependencies: [\n"
        guard let range = manifest.range(of: opening)
        else { return failed("\(name) needs \(missing.joined(separator: ", ")) but its manifest has no dependencies for \(target)", "") }

        let lines = missing.map { "        .product(name: \"\($0)\", package: \"\($0)\"),\n" }.joined()
        manifest.insert(contentsOf: lines, at: range.upperBound)
        added.formUnion(missing)
      }

      let newPackages = added.subtracting(asked).sorted()
      if !newPackages.isEmpty
      {
        guard let range = manifest.range(of: "\n  dependencies: [\n")
        else { return failed("\(name) has no package dependencies to add \(newPackages.joined(separator: ", ")) to", "") }

        manifest.insert(contentsOf: newPackages.map { "    usd(\"\($0)\"),\n" }.joined(),
                        at: range.upperBound)
      }
      guard !added.isEmpty else { continue }

      do
      {
        try manifest.write(to: file,
                           atomically: true,
                           encoding: .utf8)
      }
      catch { return failed("could not add \(added.sorted().joined(separator: ", ")) to \(name)", "\(error)") }

      log(note("openusd", "\(name) now includes \(added.sorted().joined(separator: ", "))"))
    }
    return true
  }

  /// Returns the first folder of every header that a target's sources include.
  private static func includedFolders(in folder: URL) -> Set<String>
  {
    let kinds: Set = [
      "h",
      "hpp",
      "inl",
      "c",
      "cpp",
      "mm",
    ]
    var folders: Set<String> = []

    let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)
    while let file = files?.nextObject() as? URL
    {
      guard kinds.contains(file.pathExtension),
            let text = try? String(contentsOf: file, encoding: .utf8) else { continue }

      folders.formUnion(matches(#"#\s*include\s*[<"]([A-Za-z0-9_]+)/"#, in: text))
    }
    return folders
  }

  /// Returns a target's part of a manifest, from its name to the next target.
  private static func targetBlock(_ target: String,
                                  in manifest: String) -> String
  {
    guard let start = manifest.range(of: "name: \"\(target)\",\n      dependencies: [") else { return "" }

    let rest = manifest[start.upperBound...]
    let end = rest.range(of: "\n      ]")?.lowerBound ?? rest.endIndex
    return String(rest[..<end])
  }

  /// Clones a package at its tag, or puts a clone made earlier back on that tag without the last conversion.
  private func fetchPackage(_ name: String,
                            _ version: String) -> String?
  {
    let folder = openusdPackages.appendingPathComponent(name)
    let url = "https://github.com/wabiverse/\(name).git"

    if !FileManager.default.fileExists(atPath: folder.path)
    {
      for tag in [
        "v" + version,
        version,
      ]
      {
        if Git.run([
          "clone",
          "--quiet",
          "--depth",
          "1",
          "--branch",
          tag,
          url,
          folder.path,
        ]).ok
        {
          return nil
        }
        try? FileManager.default.removeItem(at: folder)
      }
      return "\(name) has no tag \(version) at \(url)"
    }

    for tag in [
      "v" + version,
      version,
    ]
    {
      let fetch = Git.run([
        "fetch",
        "--quiet",
        "--depth",
        "1",
        "--force",
        "origin",
        "tag",
        tag,
      ], in: folder)
      guard fetch.ok else { continue }

      guard Git.run([
        "checkout",
        "--quiet",
        "--force",
        "--detach",
        tag,
      ], in: folder).ok
      else { return "could not check out \(tag) in \(name)" }

      Git.run([
        "clean",
        "-fdq",
      ], in: folder)
      return nil
    }
    return "\(name) has no tag \(version) at \(url)"
  }

  /// Returns the usd_* packages that a manifest asks for through usd().
  private static func packageNames(in manifest: String) -> [String]
  {
    matches(#"usd\("(usd_[A-Za-z0-9_]+)"\)"#, in: manifest)
  }

  private static func sourceFolders(of package: URL) -> [String]
  {
    let sources = package.appendingPathComponent("Sources")
    let names = (try? FileManager.default.contentsOfDirectory(atPath: sources.path)) ?? []

    return names.filter
    { name in
      var folder: ObjCBool = false
      return FileManager.default.fileExists(atPath: sources.appendingPathComponent(name).path,
                                            isDirectory: &folder)
        && folder.boolValue
    }
    .sorted()
  }

  private static func matches(_ pattern: String,
                              in text: String) -> [String]
  {
    guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }

    let range = NSRange(text.startIndex..., in: text)
    return regex.matches(in: text, range: range).compactMap
    { match in
      Range(match.range(at: 1), in: text).map { String(text[$0]) }
    }
  }
}

/// Errors gathered from packages fetched at the same time.
private final class Errors: @unchecked Sendable
{
  private let lock = NSLock()
  private var errors: [String] = []

  var all: [String]
  {
    lock.lock()
    defer { lock.unlock() }
    return errors
  }

  func add(_ error: String)
  {
    lock.lock()
    errors.append(error)
    lock.unlock()
  }
}
