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

extension Kraken
{
  /// A folder in the file browser's sidebar.
  struct FilePlace: Equatable
  {
    var name: String
    var symbol: String
    var url: URL

    init(_ url: URL,
         name: String? = nil,
         symbol: String = "folder.fill")
    {
      self.url = url.standardizedFileURL
      self.name = name ?? FileManager.default.displayName(atPath: url.path)
      self.symbol = symbol
    }
  }

  /// The folders the file browser offers, and how it was left. Both are kept from one launch to the next.
  @MainActor
  final class FilePlaces
  {
    static let shared = FilePlaces()

    /// How the browser shows files, which each use of it remembers for itself, so textures can stay as pictures while
    /// scenes stay as a list.
    struct Look: Codable, Equatable
    {
      enum Layout: String, Codable, CaseIterable
      {
        case list = "Vertical List"
        case columns = "Horizontal List"
        case pictures = "Thumbnails"
      }

      var layout = Layout.list
      var order = FileOrder()
      var pictureSize = 96.0
      var isFiltered = true
      var showsHidden = false
      var folder: String?
    }

    private struct Saved: Codable
    {
      var bookmarks: [String] = []
      var recent: [String] = []
      var looks: [String: Look] = [:]
    }

    /// The most recent folders the list keeps.
    private static let most = 10

    private var saved: Saved

    private init()
    {
      let data = try? Data(contentsOf: Self.file)
      saved = data.flatMap { try? JSONDecoder().decode(Saved.self, from: $0) } ?? Saved()
    }

    private static var file: URL
    {
      Preferences.file.deletingLastPathComponent().appendingPathComponent("file-browser.json")
    }

    private func save()
    {
      let folder = Self.file.deletingLastPathComponent()
      try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      try? JSONEncoder().encode(saved).write(to: Self.file, options: .atomic)
    }

    // MARK: bookmarks

    var bookmarks: [FilePlace]
    {
      saved.bookmarks.map { FilePlace(URL(fileURLWithPath: $0)) }
    }

    func bookmark(_ folder: URL)
    {
      let path = folder.standardizedFileURL.path
      guard !saved.bookmarks.contains(path) else { return }

      saved.bookmarks.append(path)
      save()
    }

    func removeBookmark(_ folder: URL)
    {
      saved.bookmarks.removeAll { $0 == folder.standardizedFileURL.path }
      save()
    }

    /// Moves a bookmark up or down the list by a number of places.
    func moveBookmark(_ folder: URL,
                      by places: Int)
    {
      guard let from = saved.bookmarks.firstIndex(of: folder.standardizedFileURL.path) else { return }

      let to = min(max(from + places, 0), saved.bookmarks.count - 1)
      saved.bookmarks.insert(saved.bookmarks.remove(at: from), at: to)
      save()
    }

    // MARK: recent folders

    var recent: [FilePlace]
    {
      saved.recent.filter { FileManager.default.fileExists(atPath: $0) }.map { FilePlace(URL(fileURLWithPath: $0)) }
    }

    func note(_ folder: URL)
    {
      let path = folder.standardizedFileURL.path
      saved.recent.removeAll { $0 == path }
      saved.recent.insert(path, at: 0)
      saved.recent = Array(saved.recent.prefix(Self.most))
      save()
    }

    func clearRecent()
    {
      saved.recent = []
      save()
    }

    // MARK: the system's own

    var system: [FilePlace]
    {
      let files = FileManager.default
      func place(_ directory: FileManager.SearchPathDirectory,
                 _ symbol: String) -> FilePlace?
      {
        files.urls(for: directory, in: .userDomainMask).first.map { FilePlace($0, symbol: symbol) }
      }

      let home = FilePlace(URL.homeDirectory,
                           name: "Home",
                           symbol: "house.fill")
      let known = [
        FilePlace(URL(fileURLWithPath: "/Applications"), symbol: "folder.fill"),
        place(.desktopDirectory, "menubar.dock.rectangle"),
        place(.documentDirectory, "doc.on.doc.fill"),
        place(.downloadsDirectory, "square.and.arrow.down"),
        place(.picturesDirectory, "photo.fill"),
      ].compactMap(\.self)
      let library = Lib.StageManager.libraryHome.map
      {
        FilePlace($0,
                  name: "Kraken Library",
                  symbol: "books.vertical.fill")
      }
      return [home] + known + [library].compactMap(\.self)
    }

    var volumes: [FilePlace]
    {
      let mounted = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil,
                                                          options: [.skipHiddenVolumes]) ?? []
      let cloud = URL.homeDirectory
        .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs")
      let hasCloud = FileManager.default.fileExists(atPath: cloud.path)
      let disks = mounted.map
      { url in
        FilePlace(url, symbol: url.path == "/" ? "internaldrive.fill" : "externaldrive.fill")
      }
      return (hasCloud ? [FilePlace(cloud,
                                    name: "iCloud Drive",
                                    symbol: "icloud.fill")] : []) + disks
    }

    // MARK: how it was left

    func look(for use: String) -> Look?
    {
      saved.looks[use]
    }

    func remember(_ look: Look,
                  for use: String)
    {
      guard saved.looks[use] != look else { return }

      saved.looks[use] = look
      save()
    }
  }
}
