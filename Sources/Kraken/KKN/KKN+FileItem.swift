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
import UniformTypeIdentifiers

extension Kraken
{
  /// A file or a folder the way the file browser lists it.
  struct FileItem: Equatable
  {
    /// What a file is to Kraken, which picks its symbol.
    enum Kind
    {
      case folder
      case scene
      case picture
      case mesh
      case script
      case sound
      case other
    }

    let url: URL
    let name: String
    let kind: Kind
    let date: Date
    let bytes: Int

    var isFolder: Bool
    {
      kind == .folder
    }

    /// Reads a file or folder off the disk, or returns nil when it is gone.
    init?(_ url: URL)
    {
      guard let values = try? url.resourceValues(forKeys: Self.keys) else { return nil }

      // A package such as an app is one file to the person looking for a scene.
      let isFolder = values.isDirectory == true && values.isPackage != true
      self.url = url
      name = values.localizedName ?? url.lastPathComponent
      kind = isFolder ? .folder : Self.kind(of: url)
      date = values.contentModificationDate ?? .distantPast
      bytes = values.fileSize ?? 0
    }

    private static let keys: Set<URLResourceKey> = [
      .isDirectoryKey,
      .isPackageKey,
      .localizedNameKey,
      .contentModificationDateKey,
      .fileSizeKey,
    ]

    private static func kind(of url: URL) -> Kind
    {
      let ending = url.pathExtension.lowercased()
      if AssetScan.extensions.contains(ending) { return .scene }
      if FileFormat.extensions.contains(ending) { return .mesh }
      if ending == "swift" { return .script }

      // RenderMan's own pictures have no type the system knows.
      let type = UTType(filenameExtension: ending)
      if [
        "tex",
        "exr",
        "ptx",
        "ptex",
      ].contains(ending)
        || type?.conforms(to: .image) == true
      {
        return .picture
      }
      return type?.conforms(to: .audio) == true ? .sound : .other
    }

    /// Reads everything in a folder.
    static func contents(of folder: URL,
                         showsHidden: Bool) -> [FileItem]
    {
      let files = try? FileManager.default.contentsOfDirectory(at: folder,
                                                               includingPropertiesForKeys: Array(keys),
                                                               options: showsHidden ? [] : [.skipsHiddenFiles])
      return (files ?? []).compactMap(FileItem.init)
    }
  }

  /// The files a browser is asked for. The rest can still be shown, by turning the filter off.
  struct FileFilter
  {
    /// What the files are called together, such as "USD Scenes".
    let title: String
    let extensions: Set<String>

    static let scenes = FileFilter(title: "USD Scenes", extensions: AssetScan.extensions)
    static let writableScenes = FileFilter(title: "USD Scenes", extensions: [
      "usd",
      "usda",
      "usdc",
    ])
    static let scripts = FileFilter(title: "Swift Scripts", extensions: ["swift"])
    static let sounds = FileFilter(title: "Sounds", extensions: [
      "wav",
      "mp3",
      "m4a",
      "aac",
      "aif",
      "aiff",
      "caf",
      "flac",
    ])
    /// Everything that the file browser area can open.
    static let assets = FileFilter(title: "Scenes, Pictures and Models",
                                   extensions: scenes.extensions.union(pictures.extensions).union(FileFormat.extensions))
    static let pictures = FileFilter(title: "Pictures", extensions: [
      "png",
      "jpg",
      "jpeg",
      "tif",
      "tiff",
      "exr",
      "hdr",
      "tex",
      "ptx",
      "ptex",
      "webp",
      "heic",
      "tga",
      "bmp",
      "gif",
    ])

    func shows(_ item: FileItem) -> Bool
    {
      item.isFolder || extensions.contains(item.url.pathExtension.lowercased())
    }
  }

  /// The order files are listed in, with folders always first.
  struct FileOrder: Codable, Equatable
  {
    enum Key: String, Codable, CaseIterable
    {
      case name = "Name"
      case date = "Date Modified"
      case size = "Size"
    }

    var key = Key.date
    var isReversed = false

    func sorted(_ items: [FileItem]) -> [FileItem]
    {
      items.sorted
      { a, b in
        guard a.isFolder == b.isFolder else { return a.isFolder }

        let byName = a.name.localizedStandardCompare(b.name) == .orderedAscending
        switch key
        {
          case .name: return byName != isReversed
          case .date where a.date != b.date: return (a.date > b.date) != isReversed
          case .size where a.bytes != b.bytes: return (a.bytes > b.bytes) != isReversed
          default: return byName
        }
      }
    }
  }
}
