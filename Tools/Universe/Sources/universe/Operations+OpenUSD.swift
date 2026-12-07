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

/// openusd itself lives in swift-usd's usd_* packages, a custom openusd is converted into local copies of them
/// swift-usd's usd() helper builds every one of them from SWIFTUSD_PACKAGES, which make sets from packagesFile
extension Operations
{
  /// the folder of converted usd_* packages, each one named like its repository as usd() expects
  var openusdPackages: URL
  {
    workspace.universeFolder.appendingPathComponent("openusd")
  }

  /// holds the folder make passes as SWIFTUSD_PACKAGES, only there once a custom openusd is converted
  var packagesFile: URL
  {
    workspace.state.appendingPathComponent("packages")
  }

  /// every usd_* package swift-usd asks for, and every one those ask for, fetched at the version swift-usd names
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
    // akari asks for the storm and embree packages itself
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

  /// copies each package's sources into swift-usd, laid out the way ousd converts them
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

  /// moves the converted sources back into the package each came from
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

  /// clones a package at its tag, or puts a clone made earlier back on it without the last conversion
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

  /// the usd_* packages a manifest asks for through usd()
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

/// errors gathered from packages fetched at the same time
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
