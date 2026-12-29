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

#if os(macOS)
  import AppKit

  extension Kraken
  {
    /// What the file browser is opened for, such as a scene to open or a name to save one under.
    @MainActor
    struct FileRequest
    {
      enum Goal: Equatable
      {
        case open
        case openMany
        case folder
        /// Saving under a name, which starts out as the one given.
        case save(String)
      }

      /// The window's title, and what its main button says.
      let title: String
      let action: String
      let goal: Goal
      /// The files to show, or nil for every file.
      var filter: FileFilter?
      /// The folder to start in, or nil for the one this kind of request was last left in.
      var folder: URL?
      /// The ending a saved name gets when it is typed without one.
      var ending = ""
      /// Settings that go with the files, shown beside them.
      var options: NSView?

      init(_ title: String,
           action: String,
           goal: Goal = .open,
           filter: FileFilter? = nil,
           folder: URL? = nil,
           ending: String = "",
           options: NSView? = nil)
      {
        self.title = title
        self.action = action
        self.goal = goal
        self.filter = filter
        self.folder = folder
        self.ending = ending
        self.options = options
      }

      var isSaving: Bool
      {
        if case .save = goal { return true }
        return false
      }
    }

    /// One use of the file browser: the folder it shows, what is picked in it and the way back.
    @MainActor
    final class FileSession
    {
      let request: FileRequest

      private(set) var folder: URL
      /// The files that show, after the filter, the search and the order.
      private(set) var items: [FileItem] = []
      private(set) var picked: Set<URL> = []
      /// Why the folder can't be shown, or nil when it can.
      private(set) var problem: String?

      private var contents: [FileItem] = []
      private var behind: [URL] = []
      private var ahead: [URL] = []
      /// Counts the reads, so that a slow one of a folder since left is dropped.
      private var reads = 0

      /// Runs when the files or the folder change.
      var onChange: () -> Void = {}
      /// Runs when only the pick does.
      var onPick: () -> Void = {}

      var look: FilePlaces.Look
      {
        didSet
        {
          guard look != oldValue else { return }

          FilePlaces.shared.remember(look, for: request.title)
          if look.showsHidden != oldValue.showsHidden { read() } else { arrange() }
        }
      }

      var search = ""
      {
        didSet { if search != oldValue { arrange() } }
      }

      init(_ request: FileRequest)
      {
        self.request = request

        let last = FilePlaces.shared.look(for: request.title)
        var look = last ?? FilePlaces.Look()
        if last == nil, request.filter?.extensions == FileFilter.pictures.extensions { look.layout = .pictures }
        self.look = look
        folder = request.folder
          ?? look.folder.map { URL(fileURLWithPath: $0) }.flatMap(Self.standing)
          ?? FileManager.default.homeDirectoryForCurrentUser
        read()
      }

      /// The folder, or nil when it is gone.
      private static func standing(_ folder: URL) -> URL?
      {
        FileManager.default.fileExists(atPath: folder.path) ? folder : nil
      }

      // MARK: going places

      var canGoBack: Bool
      {
        !behind.isEmpty
      }

      var canGoAhead: Bool
      {
        !ahead.isEmpty
      }

      func go(to place: URL)
      {
        let place = place.standardizedFileURL
        guard place != folder.standardizedFileURL else { return read() }

        behind.append(folder)
        ahead = []
        enter(place)
      }

      func goBack()
      {
        guard let place = behind.popLast() else { return }

        ahead.append(folder)
        enter(place)
      }

      func goAhead()
      {
        guard let place = ahead.popLast() else { return }

        behind.append(folder)
        enter(place)
      }

      /// Goes to the folder this one is in, with this one picked there.
      func goUp()
      {
        guard folder.path != "/" else { return }

        let left = folder.standardizedFileURL
        go(to: left.deletingLastPathComponent())
        picked = [left]
      }

      private func enter(_ place: URL)
      {
        folder = place
        picked = []
        contents = []
        search = ""
        FileThumbnails.shared.letGo()
        arrange()
        read()
      }

      // MARK: the files

      /// Reads the folder again, away from the main thread, since a disk can take a while to answer.
      func read()
      {
        reads += 1
        let turn = reads
        let place = folder
        let showsHidden = look.showsHidden

        DispatchQueue.global(qos: .userInitiated).async
        { [weak self] in
          let isReadable = FileManager.default.isReadableFile(atPath: place.path)
          let found = FileItem.contents(of: place, showsHidden: showsHidden)

          DispatchQueue.main.async
          {
            guard let self, turn == self.reads else { return }

            self.problem = isReadable ? nil : "Kraken can't look in this folder"
            self.contents = found
            self.arrange()
          }
        }
      }

      private func arrange()
      {
        let filter = look.isFiltered ? request.filter : nil
        let onlyFolders = request.goal == .folder
        let shown = contents.filter
        { item in
          guard !onlyFolders || item.isFolder else { return false }
          guard search.isEmpty || item.name.localizedCaseInsensitiveContains(search) else { return false }

          return filter?.shows(item) ?? true
        }

        items = look.order.sorted(shown)
        if !contents.isEmpty { picked.formIntersection(contents.map(\.url.standardizedFileURL)) }
        onChange()
      }

      func isPicked(_ item: FileItem) -> Bool
      {
        picked.contains(item.url.standardizedFileURL)
      }

      var pickedItems: [FileItem]
      {
        items.filter(isPicked)
      }

      func pick(_ urls: [URL])
      {
        picked = Set(urls.map(\.standardizedFileURL))
        onPick()
      }

      /// Adds a file to the pick, or takes it back out.
      func toggle(_ item: FileItem)
      {
        guard request.goal == .openMany else { return pick([item.url]) }

        picked.formSymmetricDifference([item.url.standardizedFileURL])
        onPick()
      }

      // MARK: changing the disk

      /// Makes a folder here, with a number after its name when there already is one.
      func makeFolder() throws -> FileItem?
      {
        var made = folder.appendingPathComponent("New Folder")
        var count = 1
        while FileManager.default.fileExists(atPath: made.path)
        {
          count += 1
          made = folder.appendingPathComponent("New Folder \(count)")
        }

        try FileManager.default.createDirectory(at: made, withIntermediateDirectories: false)
        return replace(nil, with: made)
      }

      func rename(_ item: FileItem,
                  to name: String) throws
      {
        guard !name.isEmpty, name != item.url.lastPathComponent else { return }

        let renamed = item.url.deletingLastPathComponent().appendingPathComponent(name)
        try FileManager.default.moveItem(at: item.url, to: renamed)
        _ = replace(item, with: renamed)
      }

      /// Lists a file in the place of another and picks it, without waiting for the disk to be read again.
      private func replace(_ item: FileItem?,
                           with url: URL) -> FileItem?
      {
        contents.removeAll { $0 == item }
        let new = FileItem(url)
        if let new { contents.append(new) }
        picked = [url.standardizedFileURL]
        arrange()
        return new
      }

      /// Moves files to the trash, where they can be taken back out.
      func trash(_ gone: [FileItem])
      {
        NSWorkspace.shared.recycle(gone.map(\.url))
        { [weak self] _, _ in
          DispatchQueue.main.async { self?.read() }
        }
      }

      // MARK: names

      /// The file a typed name stands for, with the ending it should have.
      func file(named name: String) -> URL
      {
        let typed = (name as NSString).expandingTildeInPath
        let file = typed.hasPrefix("/") ? URL(fileURLWithPath: typed) : folder.appendingPathComponent(typed)
        guard request.isSaving, !request.ending.isEmpty else { return file }

        let isKnown = request.filter?.extensions.contains(file.pathExtension.lowercased()) ?? !file.pathExtension.isEmpty
        return isKnown ? file : file.appendingPathExtension(request.ending)
      }

      /// Counts the number at the end of a name up or down, so `Shot.usda` becomes `Shot1.usda` and then `Shot2.usda`.
      static func step(_ name: String,
                       by count: Int) -> String
      {
        let ending = (name as NSString).pathExtension
        let stem = (name as NSString).deletingPathExtension
        let digits = String(stem.reversed().prefix { $0.isASCII && $0.isNumber }.reversed())
        let next = (Int(digits) ?? 0) + count
        guard next >= 0 else { return name }

        let number = String(next)
        let padding = String(repeating: "0", count: max(digits.count - number.count, 0))
        let isPlain = next == 0 && digits.count < 2
        return stem.dropLast(digits.count) + (isPlain ? "" : padding + number) + (ending.isEmpty ? "" : "." + ending)
      }
    }
  }
#endif
