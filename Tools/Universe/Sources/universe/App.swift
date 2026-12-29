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

/// the make universe screen
final class App
{
  enum Item: Equatable
  {
    case openusd
    case dependency(Int)
  }

  /// the editor for one row, a dependency or openusd
  struct Editor
  {
    var item: Item
    var local: Bool
    var url: Field
    var ref: Field
    var path: Field
    var focus = 0

    /// the fields tab moves through, only the switch while a row is remote
    var stops: [Int]
    {
      local ? (item == .openusd ? [0, 1, 2] : [0, 1, 2, 3]) : [0]
    }
  }

  struct Picker
  {
    var refs: [Ref]
    var filter = Field("")
    var selected = 0
    var title: String

    var shown: [Ref]
    {
      let query = filter.text.lowercased()
      return query.isEmpty ? refs : refs.filter { $0.name.lowercased().contains(query) }
    }
  }

  /// what b builds, each one is a make target
  enum Build: CaseIterable
  {
    case kraken
    case plugin

    var key: Character
    {
      self == .kraken ? "k" : "p"
    }

    var name: String
    {
      self == .kraken ? "kraken" : "akari plugin"
    }

    var target: String
    {
      self == .kraken ? "bundle" : "plugin"
    }

    var detail: String
    {
      self == .kraken
        ? "the app, with openusd built from swift-usd's sources"
        : "the hydra plugin for a vanilla openusd, with apple's prebuilt openusd"
    }

    var done: String
    {
      self == .kraken ? "kraken is built, o in make universe opens it" : "the akari plugin is built, it is in .build/plugin/Akari"
    }
  }

  enum Modal
  {
    case build(Build)
    case editor(Editor)
    case picker(Picker, Editor)
    case help
    case quit
    case reset
  }

  let terminal = Terminal()
  let workspace: Workspace
  var universe: Universe
  var saved: Universe
  var dependencies = [Dependency]()
  var resolved = [String: String]()
  var folders = [String: String]()

  var cursor = 0
  var scroll = 0
  var filter = Field("")
  var filtering = false
  var modal: Modal?
  var message = ""
  var messageStyle = Style.muted
  var running = true

  init(_ workspace: Workspace)
  {
    self.workspace = workspace
    universe = workspace.load()
    saved = universe
    reload()
  }

  var unsaved: Bool
  {
    universe != saved
  }

  /// what the list shows, openusd first then every dependency the filter lets through
  var items: [Item]
  {
    let query = filter.text.lowercased()
    let matches = dependencies.indices.filter { query.isEmpty || dependencies[$0].name.lowercased().contains(query) }
    return (query.isEmpty || "openusd".contains(query) ? [.openusd] : []) + matches.map { .dependency($0) }
  }

  func reload()
  {
    dependencies = workspace.dependencies(universe)
    resolved = workspace.resolved()
    refreshFolders()
  }

  /// what each local folder is on right now, read once instead of every frame
  func refreshFolders()
  {
    folders = [:]
    for (key, entry) in universe.dependencies
    {
      let folder = workspace.absolute(entry.path)
      folders[key] = FileManager.default.fileExists(atPath: folder.path) ? Git.describe(folder) : ""
    }
  }

  func say(_ text: String,
           _ style: String = Style.muted)
  {
    message = text
    messageStyle = style
  }

  // MARK: running

  func run()
  {
    terminal.start()
    defer { terminal.stop() }

    say("pick a row and press enter, everything you choose is cloned into ../\(Workspace.folderName)")
    draw()
    var lastSize = terminal.size
    while running
    {
      let keys = terminal.keys()
      for key in keys where running
      {
        handle(key)
      }
      if !keys.isEmpty || terminal.size != lastSize
      {
        lastSize = terminal.size
        draw()
      }
    }
  }

  func handle(_ key: Key)
  {
    if let modal
    {
      handle(key, in: modal)
      return
    }
    if filtering
    {
      switch key
      {
        case .escape:
          filter = Field("")
          filtering = false
        case .enter,
             .down,
             .up: filtering = false
        default: _ = filter.handle(key)
      }
      cursor = min(cursor, max(items.count - 1, 0))
      return
    }

    let list = items
    let selected = list.indices.contains(cursor) ? list[cursor] : nil
    switch key
    {
      case .up,
           .character("k"): cursor = max(cursor - 1, 0)
      case .down,
           .character("j"): cursor = min(cursor + 1, max(list.count - 1, 0))
      case .pageUp: cursor = max(cursor - 10, 0)
      case .pageDown: cursor = min(cursor + 10, max(list.count - 1, 0))
      case .home: cursor = 0
      case .end: cursor = max(list.count - 1, 0)
      case .enter,
           .character("e"),
           .right,
           .character("l"):
        if let selected { modal = .editor(editor(for: selected)) }
      case .character(" "):
        if let selected { toggle(selected) }
      case .character("t"):
        if let selected
        {
          var editor = editor(for: selected)
          editor.local = true
          openPicker(editor)
        }
      case .character("x"),
           .backspace,
           .delete:
        if let selected { makeRemote(selected) }
      case .character("/"):
        filtering = true
        say("type to filter, enter keeps the filter, esc clears it")
      case .character("s"): save()
      case .character("c"): perform(nil)
      case .character("b"): modal = .build(.kraken)
      case .character("o"): openKraken()
      case .character("R"): modal = .reset
      case .character("?"): modal = .help
      case .character("q"),
           .escape,
           .control("c"):
        if unsaved { modal = .quit } else { running = false }
      default: break
    }
  }

  func handle(_ key: Key,
              in modal: Modal)
  {
    switch modal
    {
      case let .build(selected):
        switch key
        {
          case .up,
               .down,
               .tab,
               .backTab:
            self.modal = .build(selected == .kraken ? .plugin : .kraken)
          case .enter:
            self.modal = nil
            perform(selected)
          case let .character(character):
            self.modal = nil
            if let build = Build.allCases.first(where: { $0.key == character }) { perform(build) }
          default: self.modal = nil
        }
      case .help:
        self.modal = nil
      case .quit:
        switch key
        {
          case .character("y"),
               .character("s"),
               .enter:
            save()
            running = false
          case .character("n"),
               .character("d"): running = false
          default: self.modal = nil
        }
      case .reset:
        if key == .character("y") || key == .enter
        {
          universe = Universe()
          reload()
          say("everything is back to akari's manifest, press s to save", Style.gold)
        }
        self.modal = nil
      case let .editor(editor):
        handle(key, editing: editor)
      case let .picker(picker, editor):
        handle(key,
               picking: picker,
               for: editor)
    }
  }

  // MARK: editing

  func editor(for item: Item) -> Editor
  {
    switch item
    {
      case .openusd:
        let openusd = universe.openusd
        return Editor(item: item,
                      local: openusd != nil,
                      url: Field(openusd?.url ?? OpenUSD.pixar),
                      ref: Field(openusd?.ref ?? ""),
                      path: Field(""))
      case let .dependency(index):
        let dependency = dependencies[index]
        if let entry = universe.dependencies[dependency.identity]
        {
          return Editor(item: item,
                        local: true,
                        url: Field(entry.url),
                        ref: Field(entry.ref),
                        path: Field(entry.path))
        }
        // a dependency made local starts on the version it resolves to today
        return Editor(item: item,
                      local: false,
                      url: Field(dependency.url),
                      ref: Field(resolved[dependency.identity] ?? ""),
                      path: Field(Workspace.defaultPath(dependency.name)))
    }
  }

  func handle(_ key: Key,
              editing original: Editor)
  {
    var editor = original
    let stops = editor.stops
    let position = stops.firstIndex(of: editor.focus) ?? 0

    switch key
    {
      case .escape:
        modal = nil
        say("nothing changed")
        return
      case .enter:
        apply(editor)
        return
      case .tab,
           .down:
        editor.focus = stops[(position + 1) % stops.count]
      case .backTab,
           .up:
        editor.focus = stops[(position + stops.count - 1) % stops.count]
      case .control("t"):
        if editor.local
        {
          openPicker(editor)
          return
        }
      default:
        switch editor.focus
        {
          case 0:
            if [
              .left,
              .right,
              .character(" "),
            ].contains(key)
            {
              editor.local.toggle()
            }
          case 1: _ = editor.url.handle(key)
          case 2: _ = editor.ref.handle(key)
          default: _ = editor.path.handle(key)
        }
    }
    modal = .editor(editor)
  }

  func apply(_ editor: Editor)
  {
    let url = editor.url.text.trimmingCharacters(in: .whitespaces)
    let ref = editor.ref.text.trimmingCharacters(in: .whitespaces)

    switch editor.item
    {
      case .openusd:
        guard editor.local
        else
        {
          universe.openusd = nil
          modal = nil
          say("openusd comes from swift-usd as it is", Style.mint)
          return
        }
        guard !url.isEmpty, !ref.isEmpty
        else
        {
          say("a custom openusd needs a git url and a branch or tag", Style.red)
          return
        }
        universe.openusd = OpenUSD(url: url, ref: ref)
        ensureConvertibleSwiftUsd()

      case let .dependency(index):
        let dependency = dependencies[index]
        guard editor.local
        else
        {
          makeRemote(editor.item)
          modal = nil
          return
        }

        let path = editor.path.text.trimmingCharacters(in: .whitespaces)
        guard !url.isEmpty, !path.isEmpty
        else
        {
          say("a local dependency needs a git url and a folder", Style.red)
          return
        }
        // swiftpm names a folder package after its last path component, it has to match the repository
        guard (path as NSString).lastPathComponent.lowercased() == dependency.identity
        else
        {
          say("the folder has to end in /\(dependency.name) so swiftpm sees the same package", Style.red)
          return
        }
        universe.dependencies[dependency.identity] = Entry(name: dependency.name,
                                                           url: url,
                                                           ref: ref,
                                                           path: path)
        if dependency.identity == "swift-usd", universe.openusd != nil { ensureConvertibleSwiftUsd() }
    }

    modal = nil
    reload()
    say("changed, press s to save, b to build kraken with it", Style.gold)
  }

  /// a custom openusd is converted into its own swift-usd, never into someone's checkout
  func ensureConvertibleSwiftUsd()
  {
    let fallback = dependencies.first { $0.identity == "swift-usd" }
    var entry = universe.dependencies["swift-usd"] ?? Entry(
      name: "swift-usd",
      url: fallback?.url ?? "https://github.com/wabiverse/swift-usd.git",
      ref: resolved["swift-usd"] ?? "",
      path: Workspace.defaultPath("swift-usd")
    )

    let folder = workspace.absolute(entry.path)
    if FileManager.default.fileExists(atPath: folder.path), !workspace.owns(folder)
    {
      entry.path = Workspace.defaultPath("swift-usd")
    }
    universe.dependencies["swift-usd"] = entry
  }

  func toggle(_ item: Item)
  {
    switch item
    {
      case .openusd:
        if universe.openusd == nil
        {
          var editor = editor(for: item)
          editor.local = true
          editor.focus = 2
          modal = .editor(editor)
          say("pick the openusd branch or tag, ctrl t lists them")
        }
        else
        {
          universe.openusd = nil
          say("openusd comes from swift-usd as it is", Style.mint)
        }
      case let .dependency(index):
        if universe.dependencies[dependencies[index].identity] != nil
        {
          makeRemote(item)
        }
        else
        {
          var editor = editor(for: item)
          editor.local = true
          apply(editor)
        }
    }
  }

  func makeRemote(_ item: Item)
  {
    switch item
    {
      case .openusd:
        universe.openusd = nil
      case let .dependency(index):
        let dependency = dependencies[index]
        universe.dependencies[dependency.identity] = nil
        if dependency.identity == "swift-usd", universe.openusd != nil
        {
          universe.openusd = nil
          say("swift-usd and the custom openusd are back to the manifest, press s to save", Style.gold)
          reload()
          return
        }
        say("\(dependency.name) is back to what the manifest asks for, press s to save", Style.gold)
    }
    reload()
  }

  // MARK: refs

  func openPicker(_ editor: Editor)
  {
    let url = editor.url.text
    say("asking \(url) for its tags and branches")
    draw()

    let (refs, error) = Git.refs(url)
    if let error
    {
      modal = .editor(editor)
      say("could not list refs, \(error)", Style.red)
      return
    }
    var picker = Picker(refs: refs, title: Workspace.repositoryName(url))
    picker.selected = refs.firstIndex { $0.name == editor.ref.text || $0.name == "v" + editor.ref.text } ?? 0
    modal = .picker(picker, editor)
    say("\(refs.count) refs, type to filter, enter picks one")
  }

  func handle(_ key: Key,
              picking original: Picker,
              for editor: Editor)
  {
    var picker = original
    var editor = editor
    switch key
    {
      case .escape:
        modal = .editor(editor)
        say("nothing picked")
        return
      case .up: picker.selected = max(picker.selected - 1, 0)
      case .down: picker.selected = min(picker.selected + 1, max(picker.shown.count - 1, 0))
      case .pageUp: picker.selected = max(picker.selected - 10, 0)
      case .pageDown: picker.selected = min(picker.selected + 10, max(picker.shown.count - 1, 0))
      case .enter:
        if picker.shown.indices.contains(picker.selected)
        {
          editor.ref = Field(picker.shown[picker.selected].name)
          editor.focus = 2
        }
        modal = .editor(editor)
        say("picked \(editor.ref.text), enter applies it")
        return
      default:
        if picker.filter.handle(key) { picker.selected = 0 }
    }
    modal = .picker(picker, editor)
  }

  // MARK: actions

  func save()
  {
    do
    {
      try workspace.save(universe)
      saved = universe
      let count = universe.dependencies.count
      say(count == 0 && universe.openusd == nil
        ? "saved, akari builds exactly as its manifest says"
        : "saved universe.json, make bundle now builds with \(count) local dependencies", Style.mint)
    }
    catch
    {
      say("could not save, \(error.localizedDescription)", Style.red)
    }
  }

  /// leaves the screen, then clones and builds what was asked for in the plain terminal
  func perform(_ build: Build?)
  {
    save()
    terminal.stop()

    let banner = Style.rose + Style.bold + "灯" + Style.reset + " " + Style.gradient("A K A R I   U N I V E R S E")
    let doing = build.map { "building " + $0.name } ?? "fetching folders"
    print("\n  " + banner + Style.muted + "   " + doing + Style.reset + "\n")

    let operations = Operations(workspace: workspace)
    var ok = operations.syncAll(universe)

    if ok, let build
    {
      print("\n  " + Style.violet + Style.bold + "make " + build.target + Style.reset + "\n")
      ok = operations.stream([
        "make",
        build.target,
      ], in: workspace.root)
    }

    print("")
    if ok
    {
      print("  " + Style.mint + Style.bold + (build?.done ?? "every folder is ready") + Style.reset)
    }
    else
    {
      print("  " + Style.red + Style.bold + "that did not work, the output above says why" + Style.reset)
    }

    print("  " + Style.muted + "press return to go back" + Style.reset, terminator: "")
    fflush(stdout)
    _ = readLine()

    terminal.start()
    reload()
    say(ok ? (build?.done ?? "folders ready") : "the last run failed, its output is above the screen", ok ? Style.mint : Style.red)
  }

  func openKraken()
  {
    let app = workspace.root.appendingPathComponent(".build/bundler/apps/Kraken/Kraken.app")
    guard FileManager.default.fileExists(atPath: app.path)
    else
    {
      say("no kraken built yet, press b to build it", Style.gold)
      return
    }

    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
    process.arguments = [
      "-n",
      app.path,
    ]
    try? process.run()
    say("opened kraken", Style.mint)
  }
}
