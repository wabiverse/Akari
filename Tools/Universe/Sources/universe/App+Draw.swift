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

extension App
{
  func draw()
  {
    let (width, height) = terminal.size
    var lines = [String]()

    // the banner
    var banner = Line(width)
    // akari means light and 灯 is its lamp, which is two columns wide
    banner.add("  ")
    banner.addStyled(Style.rose + Style.bold + "灯" + Style.reset, width: 2)
    banner.add(" ")
    let title = "A K A R I   U N I V E R S E"
    banner.addStyled(Style.bold + Style.gradient(title), width: title.count)
    banner.add(unsaved ? "   ● unsaved" : "", Style.rose + Style.bold)
    let tagline = "every dependency, any fork, cloned into ../\(Workspace.folderName)  "
    if banner.width + 3 + tagline.count <= width
    {
      banner.pad(to: width - tagline.count)
      banner.add(tagline, Style.muted)
    }
    lines.append(banner.text)
    lines.append(rule(width))

    // column positions shared by the header and every row
    let columns = (name: 4, via: 30, state: 42, ref: 51, folder: width < 80 ? width + 2 : min(78, max(width - 26, 71)))

    let list = items
    let keys = keyBar(width, [
      ("↑↓", "move"),
      ("⏎", "edit"),
      ("space", "local"),
      ("t", "version"),
      ("x", "reset"),
      ("/", "find"),
      ("s", "save"),
      ("c", "clone"),
      ("b", "build"),
      ("o", "open"),
      ("?", "help"),
      ("q", "quit"),
    ])
    let filterShown = filtering || !filter.text.isEmpty
    let messageRows = wrapped(message.split(separator: " ").map(String.init),
                              separator: " ",
                              width: max(width - (filterShown ? 39 : 4), 20))
    let rowsHigh = max(height - 6 - keys.count - max(messageRows.count, 1), 3)
    if cursor < scroll { scroll = cursor }
    if cursor >= scroll + rowsHigh { scroll = cursor - rowsHigh + 1 }

    var header = Line(width)
    header.pad(to: columns.name)
    header.add("NAME", Style.violet + Style.bold)
    header.pad(to: columns.via)
    header.add("ASKED BY", Style.faint + Style.bold)
    header.pad(to: columns.state)
    header.add("FROM", Style.faint + Style.bold)
    header.pad(to: columns.ref)
    header.add("VERSION", Style.faint + Style.bold)
    header.pad(to: columns.folder)
    header.add("FOLDER", Style.faint + Style.bold)
    lines.append(header.text)

    for row in scroll ..< min(scroll + rowsHigh, list.count)
    {
      lines.append(rowLine(list[row],
                           selected: row == cursor,
                           width: width,
                           columns: columns))
    }
    while lines.count < rowsHigh + 3
    {
      lines.append("")
    }

    // the scroll position, when there is more than fits
    if list.count > rowsHigh
    {
      let shown = "\(scroll + 1) to \(min(scroll + rowsHigh, list.count)) of \(list.count)"
      lines.append(String(repeating: " ",
                          count: max(width - shown.count - 2, 0)) + Style.faint + shown + Style.reset)
    }
    else
    {
      lines.append("")
    }

    lines.append(rule(width))

    var status = Line(width)
    if filterShown
    {
      status.add("  / ", Style.gold + Style.bold)
      let (text, visible) = filter.rendered(width: 30,
                                            focused: filtering,
                                            placeholder: "filter by name")
      status.addStyled(text, width: visible)
      status.add("   ")
    }
    else
    {
      status.add("  ")
    }
    let messageStart = status.width
    status.add(messageRows.first ?? "", messageStyle)
    lines.append(status.text)
    for more in messageRows.dropFirst()
    {
      var line = Line(width)
      line.pad(to: messageStart)
      line.add(more, messageStyle)
      lines.append(line.text)
    }

    lines += keys

    if let modal
    {
      overlay(modal,
              on: &lines,
              width: width,
              height: height)
    }
    terminal.draw(lines)
  }

  func rowLine(_ item: Item,
               selected: Bool,
               width: Int,
               columns: (name: Int, via: Int, state: Int, ref: Int, folder: Int)) -> String
  {
    var line = Line(width, background: selected ? Style.selection : "")
    line.add(selected ? "  ❯ " : "    ", Style.rose + Style.bold)

    switch item
    {
      case .openusd:
        let custom = universe.openusd
        line.add("OpenUSD", Style.gold + Style.bold)
        line.pad(to: columns.via)
        line.add("swift-usd", Style.faint)
        line.pad(to: columns.state)
        if let custom
        {
          line.add("fork", Style.violet + Style.bold)
          line.pad(to: columns.ref)
          line.add(custom.ref, Style.text, until: columns.folder - 2)
          line.pad(to: columns.folder)
          line.add(custom.url.replacingOccurrences(of: "https://github.com/", with: ""), Style.muted)
        }
        else
        {
          line.add("as is", Style.faint)
          line.pad(to: columns.ref)
          line.add(columns.folder - columns.ref < 26 ? "in swift-usd" : "converted into swift-usd",
                   Style.faint + Style.italic,
                   until: columns.folder - 2)
        }

      case let .dependency(index):
        let dependency = dependencies[index]
        let entry = universe.dependencies[dependency.identity]
        line.add(dependency.name, entry == nil ? Style.text : Style.text + Style.bold)
        line.pad(to: columns.via)
        line.add(dependency.via, Style.faint)
        line.pad(to: columns.state)

        if let entry
        {
          let folder = workspace.absolute(entry.path)
          let current = folders[dependency.identity] ?? ""
          let (badge, style) = current.isEmpty ? ("clone", Style.gold)
            : workspace.owns(folder) ? ("local", Style.mint) : ("yours", Style.sky)
          line.add(badge, style + Style.bold)
          line.pad(to: columns.ref)
          if badge == "yours"
          {
            line.add(current, Style.sky, until: columns.folder - 2)
          }
          else
          {
            line.add(entry.ref.isEmpty ? "default branch" : entry.ref,
                     entry.ref.isEmpty ? Style.muted + Style.italic : Style.text,
                     until: columns.folder - 2)
            if !current.isEmpty, current != entry.ref, current != "v" + entry.ref, !entry.ref.isEmpty
            {
              line.add("  now " + current, Style.faint, until: columns.folder - 2)
            }
          }
          line.pad(to: columns.folder)
          line.add(entry.path, Style.muted)
        }
        else
        {
          line.add("remote", Style.faint)
          line.pad(to: columns.ref)
          line.add(dependency.requirement.isEmpty ? "any" : dependency.requirement,
                   Style.muted,
                   until: columns.folder - 2)
          line.pad(to: columns.folder)
          if let pinned = resolved[dependency.identity]
          {
            line.add(width - columns.folder < 20 ? pinned : "resolved " + pinned, Style.faint)
          }
        }
    }
    line.fill()
    return line.text
  }

  /// a divider that fades from pink to cyan
  func rule(_ width: Int) -> String
  {
    "  " + Style.gradient(String(repeating: "─", count: max(width - 4, 0)),
                          from: (150, 40, 110),
                          to: (0, 120, 150))
  }

  /// the keys along the bottom, on as many rows as they need
  func keyBar(_ width: Int,
              _ keys: [(String, String)]) -> [String]
  {
    var rows = [Line]()
    for (key, label) in keys
    {
      let needed = key.count + label.count + 5
      if rows.isEmpty || rows[rows.count - 1].width + needed > width
      {
        rows.append(Line(width))
        rows[rows.count - 1].add("  ")
      }
      rows[rows.count - 1].add(" " + key + " ", Style.chip + Style.mint + Style.bold)
      rows[rows.count - 1].add(" " + label + "  ", Style.muted)
    }
    return rows.map(\.text)
  }

  // MARK: modals

  func overlay(_ modal: Modal,
               on lines: inout [String],
               width: Int,
               height: Int)
  {
    // the widest the panel can be, it shrinks to its text below
    var inner = min(96, width - 4) - 4

    func text(_ content: String,
              _ style: String = Style.text) -> String
    {
      var line = Line(inner, background: Style.panel)
      line.add(content, style)
      line.fill()
      return line.text
    }

    /// text broken between words onto as many rows as it needs
    func paragraph(_ content: String,
                   _ style: String = Style.text) -> [String]
    {
      wrapped(content.split(separator: " ").map(String.init),
              separator: " ",
              width: inner).map { text($0, style) }
    }

    /// hints stay whole and only break between one another
    func hints(_ all: [String],
               _ style: String = Style.muted) -> [String]
    {
      wrapped(all,
              separator: "   ",
              width: inner).map { text($0, style) }
    }

    func title(_ name: String,
               _ detail: String) -> [String]
    {
      var line = Line(inner, background: Style.panel)
      line.addStyled(Style.bold + Style.gradient(name), width: name.count)
      line.add("   " + detail, Style.muted)
      line.fill()
      return [
        line.text,
        text(""),
      ]
    }

    func content() -> [String]
    {
      var box = [String]()
      switch modal
      {
        case let .editor(editor):
          box += editorLines(editor,
                             inner: inner,
                             title: title,
                             text: text,
                             paragraph: paragraph,
                             hints: hints)
        case let .picker(picker, _):
          box += title(picker.title, "pick a tag or a branch")
          var search = Line(inner, background: Style.panel)
          search.add("/ ", Style.gold + Style.bold)
          let (rendered, visible) = picker.filter.rendered(width: inner - 4,
                                                           focused: true,
                                                           placeholder: "type to filter")
          search.addStyled(rendered, width: visible)
          search.fill()
          box += [
            search.text,
            text(""),
          ]

          let shown = picker.shown
          let visibleRows = max(min(height - 14, 16), 3)
          let start = max(0, min(picker.selected - visibleRows / 2, shown.count - visibleRows))
          for index in start ..< min(start + visibleRows, shown.count)
          {
            let ref = shown[index]
            var line = Line(inner, background: index == picker.selected ? Style.focused : Style.panel)
            line.add(index == picker.selected ? " ❯ " : "   ", Style.rose + Style.bold)
            line.add(ref.kind == .tag ? "tag     " : "branch  ", ref.kind == .tag ? Style.violet : Style.sky)
            line.add(ref.name, index == picker.selected ? Style.text + Style.bold : Style.text)
            line.fill()
            box.append(line.text)
          }
          if shown.isEmpty { box.append(text("   nothing matches", Style.muted + Style.italic)) }
          box += [text("")] + hints([
            "↑↓ move",
            "⏎ pick",
            "esc back",
          ])
        case let .build(selected):
          box += title("build", "what should be built")
          for build in Build.allCases
          {
            let isSelected = build == selected
            var line = Line(inner, background: isSelected ? Style.focused : Style.panel)
            line.add(isSelected ? " ❯ " : "   ", Style.rose + Style.bold)
            line.add(String(build.key) + "  ", Style.mint + Style.bold)
            line.add(build.name, Style.text + Style.bold)
            line.fill()
            box.append(line.text)
            box += wrapped(build.detail.split(separator: " ").map(String.init),
                           separator: " ",
                           width: inner - 6).map { text("      " + $0, Style.muted) }
            box.append(text(""))
          }
          if universe.openusd != nil { box += paragraph("the custom openusd only goes into kraken", Style.sky) + [text("")] }
          box += hints([
            "↑↓ move",
            "⏎ build",
            "k kraken",
            "p plugin",
            "esc back",
          ])
        case .help:
          box += title("make universe", "how it works")
          let paragraphs = [
            "Each row is a package akari builds with. Remote rows come from github exactly as akari's manifest and swift-usd's ask. "
              + "A local row is cloned from any git url, at any tag, branch or commit, into ../\(Workspace.folderName) and akari builds it from there.",
            "Nothing is ever committed, tagged, pushed or published. "
              + "A folder make universe did not clone is used exactly as it is, git never runs inside it.",
            "A custom OpenUSD converts swift-usd's sources from that fork with swift-usd's own ousd tool, "
              + "into a swift-usd clone in ../\(Workspace.folderName).",
            "Choices live in universe.json, plain make bundle, make run and make plugin honor it too. "
              + "R resets every row, then s saves, which removes universe.json.",
          ]
          for content in paragraphs
          {
            box += paragraph(content) + [text("")]
          }
          box += keyTable([
            ("↑↓ jk", "move"),
            ("⏎ e", "edit a row"),
            ("space", "local or remote"),
            ("t", "pick a version"),
            ("x", "back to remote"),
            ("/", "filter by name"),
            ("s", "save"),
            ("c", "clone and check out"),
            ("b", "build kraken or plugin"),
            ("o", "open kraken"),
            ("R", "reset everything"),
            ("q", "quit"),
          ], width: inner)
          box += [
            text(""),
            text("any key closes this", Style.muted),
          ]
        case .quit:
          box += title("unsaved changes", "")
          box += paragraph("save universe.json before quitting?") + [text("")] + hints([
            "y save",
            "n discard",
            "esc stay",
          ], Style.gold)
        case .reset:
          box += title("reset everything", "")
          box += paragraph("every row goes back to the manifest and openusd to swift-usd's own. folders in ../\(Workspace.folderName) stay on disk.")
          box += [text("")] + hints([
            "y reset",
            "any other key keeps them",
          ], Style.gold)
      }

      // never two blank rows in a row
      let blank = text("")
      return box.enumerated().filter { $0.offset == 0 || $0.element != blank || box[$0.offset - 1] != blank }.map(\.element)
    }

    var box = content()
    let widest = inner
    inner = min((box.map(Terminal.visibleWidth).max() ?? 0) + 1, widest)
    let shrunk = content()
    if shrunk.count > box.count { inner = widest } else { box = shrunk }
    let boxWidth = inner + 4

    // a short window gives up the blank rows first
    if box.count + 2 > height - 1 { box.removeAll { $0 == text("") } }

    // the panel with a rounded border, centered
    let top = max((height - box.count - 2) / 2, 1)
    let left = max((width - boxWidth) / 2, 0)
    let edge = Style.gradient("│",
                              from: Style.pink,
                              to: Style.pink)
    let rightEdge = Style.gradient("│",
                                   from: Style.cyan,
                                   to: Style.cyan)
    var framed = [Style.gradient("╭" + String(repeating: "─", count: boxWidth - 2) + "╮")]
    framed += box.map { edge + Style.panel + " " + $0 + Style.panel + " " + Style.reset + rightEdge }
    framed.append(Style.gradient("╰" + String(repeating: "─", count: boxWidth - 2) + "╯"))

    // the panel sits on top of the rows, what lies beside it stays visible
    for (offset, panel) in framed.enumerated() where top + offset < lines.count
    {
      let row = lines[top + offset]
      lines[top + offset] = Terminal.slice(row,
                                           from: 0,
                                           to: left) + panel + Terminal.slice(row,
                                                                              from: left + boxWidth,
                                                                              to: width)
    }
  }

  /// joins pieces onto rows no wider than the width, a row only breaks between two pieces
  func wrapped(_ pieces: [String],
               separator: String,
               width: Int) -> [String]
  {
    var rows = [String]()
    for piece in pieces
    {
      if let last = rows.last, last.count + separator.count + piece.count <= width
      {
        rows[rows.count - 1] = last + separator + piece
      }
      else
      {
        rows.append(piece)
      }
    }
    return rows
  }

  /// keys beside what they do, in as many evenly aligned columns as fit
  func keyTable(_ keys: [(String, String)],
                width: Int) -> [String]
  {
    let keyWidth = (keys.map(\.0.count).max() ?? 0) + 2
    let cellWidth = keyWidth + (keys.map(\.1.count).max() ?? 0) + 2
    let across = max(min((width + 2) / cellWidth, 3), 1)

    return stride(from: 0,
                  to: keys.count,
                  by: across).map
    { start in
      var line = Line(width, background: Style.panel)
      for (column, key) in keys[start ..< min(start + across, keys.count)].enumerated()
      {
        line.pad(to: column * cellWidth)
        line.add(key.0, Style.mint + Style.bold)
        line.pad(to: column * cellWidth + keyWidth)
        line.add(key.1, Style.text)
      }
      line.fill()
      return line.text
    }
  }

  func editorLines(_ editor: Editor,
                   inner: Int,
                   title: (String, String) -> [String],
                   text: (String, String) -> String,
                   paragraph: (String, String) -> [String],
                   hints: ([String], String) -> [String]) -> [String]
  {
    var box = [String]()
    let isOpenUSD = editor.item == .openusd
    var name = "OpenUSD"
    var detail = "the openusd swift-usd's sources are converted from"
    if case let .dependency(index) = editor.item
    {
      let dependency = dependencies[index]
      name = dependency.name
      detail = "asked for by \(dependency.via)" + (dependency.requirement.isEmpty ? "" : ", \(dependency.requirement)")
    }
    box += title(name, detail)

    func row(_ label: String,
             focused: Bool,
             enabled: Bool,
             content: (inout Line) -> Void) -> String
    {
      var line = Line(inner, background: Style.panel)
      line.add(focused ? "❯ " : "  ", Style.rose + Style.bold)
      line.add(label.padding(toLength: 10,
                             withPad: " ",
                             startingAt: 0), enabled ? (focused ? Style.gold + Style.bold : Style.text) : Style.faint)
      content(&line)
      line.fill()
      return line.text
    }

    let choices = isOpenUSD ? ("as is", "fork") : ("remote", "local")
    box.append(row("from",
                   focused: editor.focus == 0,
                   enabled: true)
    { line in
      line.add("◀ ", Style.faint)
      line.add(" " + choices.0 + " ", !editor.local ? Style.focused + Style.text + Style.bold : Style.muted)
      line.add(" ")
      line.add(" " + choices.1 + " ", editor.local ? Style.background(0, 104, 128) + Style.sky + Style.bold : Style.muted)
      line.add(" ▶", Style.faint)
      })
    box.append(row("",
                   focused: false,
                   enabled: true)
    { line in
      line.add(editor.local
        ? (isOpenUSD ? "converted from the fork below" : "cloned into the folder below")
        : (isOpenUSD ? "swift-usd's openusd as it is" : "as the manifest asks"), Style.muted + Style.italic)
      })
    box.append(text("", Style.text))

    let fields: [(String, Field, String)] = [
      ("git url", editor.url, "https://github.com/you/fork.git"),
      ("version", editor.ref, isOpenUSD ? "a branch or tag, ctrl t lists them" : "tag, branch or commit, empty for default"),
    ] + (isOpenUSD ? [] : [("folder", editor.path, Workspace.defaultPath(name))])

    for (offset, field) in fields.enumerated()
    {
      let index = offset + 1
      let focused = editor.focus == index
      let rows = field.1.rows(width: inner - 12,
                              focused: focused,
                              enabled: editor.local,
                              placeholder: field.2)
      for (number, piece) in rows.enumerated()
      {
        box.append(row(number == 0 ? field.0 : "",
                       focused: focused && number == 0,
                       enabled: editor.local)
        { line in
          // an editable field is filled to its whole width, not only behind its text
          let blank = Style.field + String(repeating: " ", count: max(inner - 12 - piece.1, 0))
          line.addStyled((editor.local ? Style.field : "") + piece.0 + (editor.local ? blank : "") + Style.reset + Style.panel,
                         width: editor.local ? max(inner - 12, piece.1) : piece.1)
          })
      }
    }

    box.append(text("", Style.text))
    if !isOpenUSD, editor.local
    {
      let folder = workspace.absolute(editor.path.text)
      let exists = FileManager.default.fileExists(atPath: folder.path)
      let note = !exists ? "the folder is cloned when you press c to clone or b to build"
        : workspace.owns(folder) ? "make universe cloned this folder, it moves to the version above"
        : "this folder is yours, it is used as it is and git never runs in it"
      box += paragraph(note, exists && !workspace.owns(folder) ? Style.sky : Style.muted)
    }
    if isOpenUSD, editor.local
    {
      box += paragraph("building converts ../\(Workspace.folderName)/swift-usd from this fork", Style.muted)
    }
    box.append(text("", Style.text))
    box += hints([
      "tab next",
      "←→ switch",
      "ctrl t versions",
      "ctrl u clear",
      "⏎ apply",
      "esc cancel",
    ], Style.muted)
    return box
  }
}
