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

public extension Akari
{
  /// How much a cache folder keeps. Entries expire by age first, and then the least recently used entries are dropped
  /// once the folder goes past the count or the size.
  struct CacheLimits: Sendable, Equatable, Codable
  {
    /// The most entries the folder keeps.
    public var count: Int
    /// The most bytes the folder keeps, counted as what the entries take on disk. A gigabyte here is a billion bytes,
    /// as the system reports sizes.
    public var bytes: Int
    /// How long an entry that nobody uses is kept.
    public var age: TimeInterval

    public init(count: Int,
                bytes: Int,
                age: TimeInterval)
    {
      self.count = count
      self.bytes = bytes
      self.age = age
    }

    /// Returns a number of whole days as a time interval, since the preferences show the age in days.
    public static func days(_ days: Double) -> TimeInterval
    {
      days * 24 * 60 * 60
    }

    /// The limits for sculpt volumes, which hold a few dozen sculpts.
    public static let sculpts = CacheLimits(count: 64,
                                            bytes: 2_000_000_000,
                                            age: days(30))

    /// The limits for the asset browser's thumbnails, which hold a few thousand small pictures.
    public static let thumbnails = CacheLimits(count: 4096,
                                               bytes: 500_000_000,
                                               age: days(60))

    /// The limits for the static shadow pages, which keep a folder per scene.
    public static let shadowPages = CacheLimits(count: 16,
                                                bytes: 8_000_000_000,
                                                age: days(30))
  }

  /// The caches that every Akari app shares. Each kind of entry is kept in its own subfolder and expired by
  /// `CacheLimits`.
  enum CacheFolder
  {
    /// The user's cache folder for Akari, or the temporary folder where there is no cache folder.
    public static var root: URL
    {
      let caches = FileManager.default.urls(for: .cachesDirectory,
                                            in: .userDomainMask).first ?? FileManager.default.temporaryDirectory
      return caches.appendingPathComponent("foundation.wabi.usd", isDirectory: true)
    }

    public static func named(_ name: String) -> URL
    {
      root.appendingPathComponent(name, isDirectory: true)
    }

    /// An entry, when it was last used, and the bytes it takes on disk.
    public struct Entry: Sendable
    {
      public var url: URL
      public var used: Date
      public var bytes: Int
    }

    /// Returns the entries of a folder that `matching` accepts, with the most recently used first.
    public static func entries(in folder: URL,
                               matching: (URL) -> Bool = { _ in true }) -> [Entry]
    {
      let keys: [URLResourceKey] = [
        .contentModificationDateKey,
        .totalFileAllocatedSizeKey,
        .isDirectoryKey,
      ]
      guard let urls = try? FileManager.default.contentsOfDirectory(at: folder,
                                                                    includingPropertiesForKeys: keys) else { return [] }

      return urls.filter(matching).map
      { url in
        let values = try? url.resourceValues(forKeys: Set(keys))
        let bytes = values?.isDirectory == true ? allocatedBytes(of: url) : values?.totalFileAllocatedSize ?? 0
        return Entry(url: url,
                     used: values?.contentModificationDate ?? .distantPast,
                     bytes: bytes)
      }
      .sorted { $0.used > $1.used }
    }

    /// Returns what a folder's files take on disk. A sparse file counts only what was written.
    public static func allocatedBytes(of folder: URL) -> Int
    {
      guard
        let files = FileManager.default.enumerator(at: folder,
                                                   includingPropertiesForKeys: [.totalFileAllocatedSizeKey])
      else { return 0 }

      var total = 0
      for case let file as URL in files
      {
        total += (try? file.resourceValues(forKeys: [.totalFileAllocatedSizeKey]))?.totalFileAllocatedSize ?? 0
      }

      return total
    }

    /// Drops the entries that have not been used within the age, and then the least recently used entries past the
    /// count or the size. It never drops the entries in `keeping`.
    public static func prune(_ folder: URL,
                             limits: CacheLimits,
                             keeping: Set<URL> = [],
                             matching: (URL) -> Bool = { _ in true })
    {
      let now = Date()
      var kept = 0
      var total = 0
      for entry in entries(in: folder, matching: matching)
      {
        let held = keeping.contains(entry.url.standardizedFileURL)
        let expired = now.timeIntervalSince(entry.used) > limits.age
        if !held,
           expired
           || kept >= limits.count
           || total + entry.bytes > limits.bytes
        {
          try? FileManager.default.removeItem(at: entry.url)
          continue
        }

        kept += 1
        total += entry.bytes
      }
    }

    /// Keeps the files one store writes into a folder it shares with others. Its files are the ones named with
    /// `prefix`, and the ones an older version wrote don't start with `current`, so they are removed. Past them, only
    /// the `count` used most recently are kept. A file that a write is still filling has an extension and is left
    /// alone.
    public static func prune(_ folder: URL,
                             prefix: String,
                             current: String,
                             count: Int)
    {
      var kept = 0
      for entry in entries(in: folder,
                           matching: { $0.pathExtension.isEmpty && $0.lastPathComponent.hasPrefix(prefix) })
      {
        if entry.url.lastPathComponent.hasPrefix(current), kept < count
        {
          kept += 1
          continue
        }

        try? FileManager.default.removeItem(at: entry.url)
      }
    }

    /// Marks an entry as used now, so its age starts over.
    public static func touch(_ url: URL)
    {
      try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: url.path)
    }

    #if os(macOS)
      /// Metal unpacks a pipeline archive into a new folder of its own each time the app saves one, and never removes
      /// it. This removes the ones that no running app can still be writing.
      public static func pruneMetalScratch(olderThan age: TimeInterval = 10 * 60)
      {
        guard let folder = metalScratch,
              let urls = try? FileManager.default.contentsOfDirectory(at: folder,
                                                                      includingPropertiesForKeys: [.contentModificationDateKey])
        else { return }

        let now = Date()
        for url in urls where url.lastPathComponent.hasPrefix("gpuarchiver-")
        {
          guard let used = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                now.timeIntervalSince(used) > age else { continue }

          try? FileManager.default.removeItem(at: url)
        }
      }

      /// Where Metal keeps those folders, in the cache folder that macOS gives each app. A tool with no bundle, such as
      /// a test run, gets no folder of its own and leaves them at the top.
      private static var metalScratch: URL?
      {
        var path = [CChar](repeating: 0, count: Int(PATH_MAX))
        guard confstr(_CS_DARWIN_USER_CACHE_DIR, &path, path.count) > 0 else { return nil }

        let bytes = path.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
        var folder = URL(fileURLWithPath: String(decoding: bytes, as: UTF8.self), isDirectory: true)
        if let app = Bundle.main.bundleIdentifier
        {
          folder.appendPathComponent(app, isDirectory: true)
        }

        return folder.appendingPathComponent("com.apple.gpuarchiver", isDirectory: true)
      }
    #endif

    /// Removes every entry of a folder, which is what a clear in the preferences does.
    public static func clear(_ folder: URL,
                             keeping: Set<URL> = [])
    {
      for entry in entries(in: folder) where !keeping.contains(entry.url.standardizedFileURL)
      {
        try? FileManager.default.removeItem(at: entry.url)
      }
    }
  }
}
