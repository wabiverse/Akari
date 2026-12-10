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

import AkariCore
import AkariRender
import Foundation
import SwiftCrossUI

extension Kraken
{
  /// the pages of the preferences, grouped down the sidebar
  enum PreferencesCategory: String, CaseIterable, Equatable
  {
    case system = "System"
    case saveLoad = "Save & Load"
    case filePaths = "File Paths"

    /// the categories as the sidebar groups them, a gap between each group
    static let groups: [[PreferencesCategory]] = [
      [
        .system,
        .saveLoad,
        .filePaths,
      ],
    ]
  }

  /// one collapsible panel of a page, and the words a search finds it by
  struct PreferencesSection: Identifiable
  {
    let id: String
    let category: PreferencesCategory
    let keywords: [String]

    func matches(_ search: String) -> Bool
    {
      let query = search.trimmingCharacters(in: .whitespaces).lowercased()
      guard !query.isEmpty else { return true }

      return id.lowercased().contains(query) || keywords.contains { $0.lowercased().contains(query) }
    }

    static let all: [PreferencesSection] = [
      PreferencesSection(id: "Shadow Cache",
                         category: .system,
                         keywords: [
                           "shadow",
                           "pages",
                           "keep between sessions",
                           "max size",
                           "max scenes",
                           "expire",
                           "disk",
                           "clear",
                         ]),
      PreferencesSection(id: "Sculpt Cache",
                         category: .system,
                         keywords: [
                           "sculpt",
                           "volumes",
                           "max size",
                           "max volumes",
                           "expire",
                           "disk",
                           "clear",
                         ]),
      PreferencesSection(id: "Recovery",
                         category: .saveLoad,
                         keywords: [
                           "auto save",
                           "crash",
                           "timer",
                           "check every",
                           "copy",
                         ]),
      PreferencesSection(id: "Data",
                         category: .filePaths,
                         keywords: [
                           "folder",
                           "cache",
                           "preferences",
                           "recovery",
                           "path",
                         ]),
    ]
  }

  /// what the user sets once for every scene, a sidebar of pages beside their panels
  @MainActor
  struct PreferencesView: View
  {
    @State var preferences = Preferences.shared
    @State var category = PreferencesCategory.system
    @State var search = ""
    @State var showsMenu = false

    static let windowID = "preferences"
    static let sidebarWidth = 168
    static let labelWidth = 190
    static let controlWidth = 200
    static let defaultWidth = 720
    static let defaultHeight = 520

    var body: some View
    {
      HStack(alignment: .top, spacing: 0)
      {
        sidebar
        Rectangle()
          .fill(Color(white: 0.09))
          .frame(width: 1)
        ScrollView
        {
          VStack(alignment: .leading, spacing: 6)
          {
            ForEach(shownSections)
            { section in
              panel(section)
            }
          }
          .padding(10)
          .frame(minWidth: 0.0, maxWidth: .infinity, alignment: .leading)
        }
        .frame(minWidth: 0.0, maxWidth: .infinity, maxHeight: .infinity)
        .background(Properties.region)
      }
      .frame(minWidth: 0.0, maxWidth: .infinity, maxHeight: .infinity)
      .background(Properties.tabs)
      .overlay(alignment: .bottomLeading) { menuLayer }
      .onAppear { preferences.measureCaches() }
    }

    /// the sections the panel column shows, every page's matches while searching
    private var shownSections: [PreferencesSection]
    {
      let searching = !search.trimmingCharacters(in: .whitespaces).isEmpty
      return PreferencesSection.all.filter { searching ? $0.matches(search) : $0.category == category }
    }

    // MARK: sidebar

    private var sidebar: some View
    {
      VStack(alignment: .leading, spacing: 10)
      {
        TextField("Search", text: $search)
          .font(Properties.font)
          .frame(width: Double(Self.sidebarWidth - 16))

        ForEach(Array(PreferencesCategory.groups.indices), id: \.self)
        { group in
          VStack(alignment: .leading, spacing: 1)
          {
            ForEach(PreferencesCategory.groups[group], id: \.rawValue)
            { item in
              CategoryButton(title: item.rawValue,
                             selected: search.isEmpty && item == category,
                             width: Double(Self.sidebarWidth - 16))
                .onTapGesture
                {
                  category = item
                  search = ""
                }
            }
          }
          .cornerRadius(4)
        }

        Spacer()

        Text("≡")
          .font(.system(size: 16))
          .foregroundColor(Properties.label)
          .frame(width: 28, height: 22)
          .background(RoundedRectangle(cornerRadius: 4).fill(showsMenu ? Properties.fieldHover : Properties.field))
          .onTapGesture { showsMenu.toggle() }
      }
      .padding(8)
      .frame(width: Double(Self.sidebarWidth), alignment: .topLeading)
      .frame(maxHeight: .infinity)
    }

    /// the menu the button under the sidebar opens
    @ViewBuilder
    private var menuLayer: some View
    {
      if showsMenu
      {
        VStack(alignment: .leading, spacing: 0)
        {
          PreferencesMenuItem(title: "Load Factory Preferences")
          {
            preferences.loadFactory()
            showsMenu = false
          }
          PreferencesMenuItem(title: "Show Preferences File")
          {
            preferences.reveal(Preferences.file)
            showsMenu = false
          }
        }
        .padding(4)
        .background(RoundedRectangle(cornerRadius: 4).fill(Properties.popup))
        .padding(.leading, 8)
        .padding(.bottom, 36)
      }
    }

    // MARK: panels

    @ViewBuilder
    private func panel(_ section: PreferencesSection) -> some View
    {
      switch section.id
      {
        case "Shadow Cache": shadowCache
        case "Sculpt Cache": sculptCache
        case "Recovery": recovery
        case "Data": data
        default: EmptyView()
      }
    }

    private var shadowCache: some View
    {
      PropertiesPanel("Shadow Cache")
      {
        Self.check("Keep Between Sessions", preferences.binding(\.keepsShadowPages))
        Self.row("Max Size")
        {
          NumberField(value: preferences.gigabytes(\.shadowCache),
                      range: 0.25 ... 256,
                      step: 0.25,
                      width: Self.controlWidth) { String(format: "%.2f GB", $0) }
        }
        Self.row("Max Scenes")
        {
          NumberField(value: preferences.count(\.shadowCache),
                      range: 1 ... 512,
                      step: 1,
                      width: Self.controlWidth) { "\(Int($0))" }
        }
        Self.row("Expire After")
        {
          NumberField(value: preferences.days(\.shadowCache),
                      range: 1 ... 365,
                      step: 1,
                      width: Self.controlWidth) { Self.days($0) }
        }
        Self.row("Disk Usage")
        {
          Self.readout("\(Preferences.size(preferences.shadowCacheBytes)) in \(preferences.shadowCacheScenes) "
            + (preferences.shadowCacheScenes == 1 ? "scene" : "scenes"))
        }
        Self.row("")
        {
          PanelButton("Clear Shadow Cache",
                      width: Double(Self.controlWidth)) { preferences.clearShadowCache() }
        }
        Self.note("static shadow pages are drawn once, kept on disk and streamed back")
      }
    }

    private var sculptCache: some View
    {
      PropertiesPanel("Sculpt Cache")
      {
        Self.row("Max Size")
        {
          NumberField(value: preferences.gigabytes(\.sculptCache),
                      range: 0.25 ... 256,
                      step: 0.25,
                      width: Self.controlWidth) { String(format: "%.2f GB", $0) }
        }
        Self.row("Max Volumes")
        {
          NumberField(value: preferences.count(\.sculptCache),
                      range: 1 ... 4096,
                      step: 1,
                      width: Self.controlWidth) { "\(Int($0))" }
        }
        Self.row("Expire After")
        {
          NumberField(value: preferences.days(\.sculptCache),
                      range: 1 ... 365,
                      step: 1,
                      width: Self.controlWidth) { Self.days($0) }
        }
        Self.row("Disk Usage")
        {
          Self.readout(Preferences.size(preferences.sculptCacheBytes))
        }
        Self.row("")
        {
          PanelButton("Clear Sculpt Cache",
                      width: Double(Self.controlWidth)) { preferences.clearSculptCache() }
        }
      }
    }

    private var recovery: some View
    {
      PropertiesPanel("Recovery")
      {
        Self.row("Check Every")
        {
          NumberField(value: preferences.binding(\.recoveryInterval),
                      range: 1 ... 60,
                      step: 1,
                      width: Self.controlWidth) { String(format: "%.0f s", $0) }
        }
        Self.row("Copy At Least Every")
        {
          NumberField(value: preferences.binding(\.recoveryLongest),
                      range: 5 ... 600,
                      step: 5,
                      width: Self.controlWidth) { String(format: "%.0f s", $0) }
        }
        Self.note("unsaved work is copied aside so a crash can restore it")
      }
    }

    private var data: some View
    {
      PropertiesPanel("Data")
      {
        pathRow("Caches", Akari.CacheFolder.root)
        pathRow("Recovery", Recovery.root)
        pathRow("Preferences", Preferences.file.deletingLastPathComponent())
      }
    }

    private func pathRow(_ label: String,
                         _ url: URL) -> some View
    {
      Self.row(label)
      {
        HStack(spacing: 4)
        {
          Self.readout(url.path, width: Self.controlWidth + 60)
          PanelButton("Show", width: 44) { preferences.reveal(url) }
        }
      }
    }

    // MARK: rows

    /// a right aligned label beside its control, wider than the sidebar's rows
    static func row(_ label: String,
                    @ViewBuilder _ control: () -> some View) -> some View
    {
      HStack(spacing: 8)
      {
        Text(label)
          .font(Properties.font)
          .foregroundColor(Properties.label)
          .frame(width: Double(labelWidth), alignment: .trailing)
        control()
      }
    }

    static func check(_ label: String,
                      _ isOn: Binding<Bool>) -> some View
    {
      HStack(spacing: 8)
      {
        Spacer().frame(width: Double(labelWidth))
        Checkbox(label: label, isOn: isOn)
      }
    }

    static func note(_ text: String) -> some View
    {
      HStack(spacing: 8)
      {
        Spacer().frame(width: Double(labelWidth))
        Text(text)
          .font(.system(size: 10))
          .foregroundColor(Color(white: 0.55))
      }
    }

    static func readout(_ text: String,
                        width: Int = controlWidth) -> some View
    {
      Text(text)
        .font(Properties.font)
        .foregroundColor(Properties.label)
        .frame(width: Double(width), alignment: .leading)
    }

    static func days(_ value: Double) -> String
    {
      Int(value) == 1 ? "1 day" : "\(Int(value)) days"
    }
  }

  /// a page in the preferences sidebar, blue while it shows
  @MainActor
  struct CategoryButton: View
  {
    let title: String
    let selected: Bool
    let width: Double

    @State private var hovered = false

    var body: some View
    {
      Text(title)
        .font(Properties.font)
        .foregroundColor(Properties.text)
        .padding(.leading, 8)
        .frame(width: width,
               height: Double(Properties.rowHeight),
               alignment: .leading)
        .background(Rectangle().fill(selected ? Properties.accent : hovered ? Properties.fieldHover : Properties.field))
        .onHover { hovered = $0 }
    }
  }

  /// an entry of the menu under the preferences sidebar
  @MainActor
  struct PreferencesMenuItem: View
  {
    let title: String
    let action: () -> Void

    @State private var hovered = false

    var body: some View
    {
      Text(title)
        .font(Properties.font)
        .foregroundColor(Properties.text)
        .padding(.horizontal, 8)
        .frame(width: 200,
               height: Double(Properties.rowHeight),
               alignment: .leading)
        .background(Rectangle().fill(hovered ? Properties.menuHover : Color.clear))
        .onHover { hovered = $0 }
        .onTapGesture { action() }
    }
  }
}
