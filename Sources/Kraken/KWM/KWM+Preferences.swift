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
  /// The pages of the preferences, grouped down the sidebar.
  enum PreferencesCategory: String, CaseIterable, Equatable
  {
    case interface = "Interface"
    case system = "System"
    case saveLoad = "Save & Load"
    case filePaths = "File Paths"

    /// The categories as the sidebar groups them, with a gap between each group. How the app looks and reads comes
    /// first, and how it runs and keeps its files comes after.
    static let groups: [[PreferencesCategory]] = [
      [
        .interface,
      ],
      [
        .system,
        .saveLoad,
        .filePaths,
      ],
    ]
  }

  /// One collapsible panel of a page, and the words a search finds it by.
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
      PreferencesSection(id: "Display",
                         category: .interface,
                         keywords: [
                           "splash screen",
                           "startup",
                           "launch",
                           "welcome",
                           "recent files",
                         ]),
      PreferencesSection(id: "Tooltips",
                         category: .interface,
                         keywords: [
                           "tooltips",
                           "hover",
                           "help",
                           "swift",
                           "script",
                         ]),
      PreferencesSection(id: "Sound",
                         category: .system,
                         keywords: [
                           "volume",
                           "mute",
                           "audio",
                           "effects",
                           "music",
                           "game",
                         ]),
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
      PreferencesSection(id: "Games",
                         category: .saveLoad,
                         keywords: [
                           "autosave",
                           "auto save",
                           "saved games",
                           "progress",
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

  /// What the user sets once for every scene, shown as a sidebar of pages beside their panels.
  @MainActor
  struct PreferencesView: View
  {
    @State var preferences = Preferences.shared
    @State var category = PreferencesCategory.interface
    @State var search = ""
    @State var showsMenu = false

    static let windowID = "preferences"
    static let sidebarWidth = 168
    static let labelWidth = 190
    /// The width of the control column, which stretches with the window so every control fills it. The panel column
    /// sets it from its own width before it lays out its rows.
    static var controlWidth = 200
    static let defaultWidth = 720
    static let defaultHeight = 520

    var body: some View
    {
      HStack(alignment: .top, spacing: 0)
      {
        sidebar
        Rectangle()
          .fill(Color(srgbWhite: 0.09))
          .frame(width: 1)
        GeometryReader
        { proxy in
          let _ = Self.controlWidth = Self.controlWidth(in: proxy.size.width)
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
        }
        .frame(minWidth: 0.0, maxWidth: .infinity, maxHeight: .infinity)
        .background(Properties.region)
      }
      .frame(minWidth: 0.0, maxWidth: .infinity, maxHeight: .infinity)
      .background(Properties.tabs)
      .overlay(alignment: .bottomLeading) { menuLayer }
      .onAppear { preferences.measureCaches() }
    }

    /// The controls fill what the column leaves after its padding, the panel's inset, the label and the gap. While a
    /// window opens, its first layouts can ask with no real width, and the column keeps the one it has.
    private static func controlWidth(in column: Double) -> Int
    {
      guard column.isFinite else { return controlWidth }

      return max(Int(column) - 20 - 12 - labelWidth - 8 - 8, 80)
    }

    /// The sections the panel column shows. While searching, these are every page's matches.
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
        SearchField(text: $search,
                    width: Double(Self.sidebarWidth - 16))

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

    /// The menu that the button under the sidebar opens.
    @ViewBuilder
    private var menuLayer: some View
    {
      if showsMenu
      {
        VStack(alignment: .leading, spacing: 0)
        {
          PreferencesMenuItem(title: "Auto-Save Preferences",
                              checked: preferences.values.autoSave,
                              help: PropertyHelp(name: "Auto-Save Preferences",
                                                 summary: "Save every change to the preferences as it is made",
                                                 swift: "preferences.autoSave"))
          {
            preferences.binding(\.autoSave).wrappedValue.toggle()
          }

          Rectangle()
            .fill(Color(srgbWhite: 0.25))
            .frame(height: 1)
            .padding(.vertical, 3)

          PreferencesMenuItem(title: "Save Preferences",
                              enabled: preferences.hasUnsavedChanges,
                              help: PropertyHelp(name: "Save Preferences",
                                                 summary: "Save the changes made while auto-save is turned off",
                                                 swift: "preferences.save()"))
          {
            preferences.save()
            showsMenu = false
          }
          PreferencesMenuItem(title: "Revert to Saved Preferences",
                              enabled: preferences.hasUnsavedChanges,
                              help: PropertyHelp(name: "Revert to Saved Preferences",
                                                 summary: "Throw away the changes that haven't been saved",
                                                 swift: "preferences.revert()"))
          {
            preferences.revert()
            showsMenu = false
          }
          PreferencesMenuItem(title: "Load Factory Preferences",
                              help: PropertyHelp(name: "Load Factory Preferences",
                                                 summary: "Set every preference back to what a fresh install starts with",
                                                 swift: "preferences.loadFactory()"))
          {
            preferences.loadFactory()
            showsMenu = false
          }

          Rectangle()
            .fill(Color(srgbWhite: 0.25))
            .frame(height: 1)
            .padding(.vertical, 3)

          PreferencesMenuItem(title: "Show Preferences File",
                              help: PropertyHelp(name: "Show Preferences File",
                                                 summary: "Show the usd file that the preferences are saved in"))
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
        case "Display": display
        case "Tooltips": tooltips
        case "Sound": sound
        case "Shadow Cache": shadowCache
        case "Sculpt Cache": sculptCache
        case "Recovery": recovery
        case "Games": games
        case "Data": data
        default: EmptyView()
      }
    }

    private var display: some View
    {
      PropertiesPanel("Display")
      {
        Self.check("Splash Screen",
                   preferences.binding(\.splashScreen),
                   help: PropertyHelp(name: "Splash Screen",
                                      summary: "Show the splash screen, with new scenes and recent files, when Kraken starts",
                                      swift: "preferences.splashScreen"),
                   fallback: Self.factory.splashScreen)
      }
    }

    private var tooltips: some View
    {
      PropertiesPanel("Tooltips")
      {
        Self.check("User Tooltips",
                   preferences.binding(\.userTooltips),
                   help: PropertyHelp(name: "User Tooltips",
                                      summary: "Explain what a property or setting does when the pointer rests on it",
                                      swift: "preferences.userTooltips"),
                   fallback: Self.factory.userTooltips)
        Self.check("Swift Tooltips",
                   preferences.binding(\.swiftTooltips),
                   help: PropertyHelp(name: "Swift Tooltips",
                                      summary: "Show the typed Swift a script reads and writes a property with in its tooltip",
                                      swift: "preferences.swiftTooltips"),
                   fallback: Self.factory.swiftTooltips)
      }
    }

    private var sound: some View
    {
      PropertiesPanel("Sound")
      {
        Self.check("Mute",
                   preferences.binding(\.sound.isMuted),
                   help: PropertyHelp(name: "Mute",
                                      summary: "Silence games and soundtracks",
                                      swift: "preferences.isMuted"),
                   fallback: Self.factory.sound.isMuted)
        Self.check("Vibration",
                   preferences.binding(\.sound.vibrates),
                   help: PropertyHelp(name: "Vibration",
                                      summary: "Shake the controller along with the game",
                                      swift: "preferences.vibrates"),
                   fallback: Self.factory.sound.vibrates)
        Self.row("Listening On")
        {
          Dropdown(options: Akari.Listening.allCases,
                   selection: listening,
                   help: PropertyHelp(name: "Listening On",
                                      summary: "Headphones also tell apart what is above, below and behind you. Automatic asks the system what is plugged in",
                                      swift: "preferences.listening"),
                   fallback: Self.factory.sound.listening)
            .environment(\.controlWidth, Self.controlWidth)
        }
        volume("Volume",
               \.sound.volume,
               help: PropertyHelp(name: "Volume",
                                  summary: "How loud games and soundtracks play",
                                  swift: "preferences.volume"))
        volume("Effects",
               \.sound.effects,
               help: PropertyHelp(name: "Effects",
                                  summary: "How loud a game's sound effects are",
                                  swift: "preferences.effectsVolume"))
        volume("Music",
               \.sound.music,
               help: PropertyHelp(name: "Music",
                                  summary: "How loud a game's music is",
                                  swift: "preferences.musicVolume"))
      }
    }

    private var listening: Binding<Akari.Listening?>
    {
      let chosen = preferences.binding(\.sound.listening)
      return Binding(get: { chosen.wrappedValue }, set: { chosen.wrappedValue = $0 ?? .automatic })
    }

    private func volume(_ label: String,
                        _ keyPath: WritableKeyPath<PreferenceValues, Double>,
                        help: PropertyHelp) -> some View
    {
      Self.row(label)
      {
        NumberField(value: preferences.binding(keyPath),
                    range: 0 ... 1,
                    step: 0.05,
                    width: Self.controlWidth,
                    help: help,
                    fallback: Self.factory[keyPath: keyPath]) { String(format: "%.0f%%", $0 * 100) }
      }
    }

    /// The values a fresh install starts with, which every setting's reset goes back to.
    static let factory = PreferenceValues()

    private var shadowCache: some View
    {
      PropertiesPanel("Shadow Cache")
      {
        Self.check("Keep Between Sessions",
                   preferences.binding(\.keepsShadowPages),
                   help: PropertyHelp(name: "Keep Between Sessions",
                                      summary: "Keep the shadow pages drawn for a scene on disk, so the next session streams them back",
                                      swift: "preferences.keepsShadowPages"),
                   fallback: Self.factory.keepsShadowPages)
        Self.row("Max Size")
        {
          NumberField(value: preferences.gigabytes(\.shadowCache),
                      range: 0.25 ... 256,
                      step: 0.25,
                      width: Self.controlWidth,
                      help: PropertyHelp(name: "Max Size",
                                         summary: "The most disk space the shadow cache takes before it drops its oldest scenes",
                                         swift: "preferences.shadowCacheSize"),
                      fallback: Double(Self.factory.shadowCache.bytes) / 1e9)
          {
            String(format: "%.2f GB",
                   $0)
          }
        }
        Self.row("Max Scenes")
        {
          NumberField(value: preferences.count(\.shadowCache),
                      range: 1 ... 512,
                      step: 1,
                      width: Self.controlWidth,
                      help: PropertyHelp(name: "Max Scenes",
                                         summary: "How many scenes the shadow cache keeps pages for",
                                         swift: "preferences.shadowCacheScenes"),
                      fallback: Double(Self.factory.shadowCache.count)) { "\(Int($0))" }
        }
        Self.row("Expire After")
        {
          NumberField(value: preferences.days(\.shadowCache),
                      range: 1 ... 365,
                      step: 1,
                      width: Self.controlWidth,
                      help: PropertyHelp(name: "Expire After",
                                         summary: "How long a scene's shadow pages stay on disk after it was last opened",
                                         swift: "preferences.shadowCacheDays"),
                      fallback: Self.factory.shadowCache.age / Akari.CacheLimits.days(1)) { Self.days($0) }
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
                      width: Self.controlWidth,
                      help: PropertyHelp(name: "Max Size",
                                         summary: "The most disk space the sculpt cache takes before it drops its oldest volumes",
                                         swift: "preferences.sculptCacheSize"),
                      fallback: Double(Self.factory.sculptCache.bytes) / 1e9)
          {
            String(format: "%.2f GB",
                   $0)
          }
        }
        Self.row("Max Volumes")
        {
          NumberField(value: preferences.count(\.sculptCache),
                      range: 1 ... 4096,
                      step: 1,
                      width: Self.controlWidth,
                      help: PropertyHelp(name: "Max Volumes",
                                         summary: "How many sculpt volumes the cache keeps before it rebuilds them from their surfaces",
                                         swift: "preferences.sculptCacheVolumes"),
                      fallback: Double(Self.factory.sculptCache.count)) { "\(Int($0))" }
        }
        Self.row("Expire After")
        {
          NumberField(value: preferences.days(\.sculptCache),
                      range: 1 ... 365,
                      step: 1,
                      width: Self.controlWidth,
                      help: PropertyHelp(name: "Expire After",
                                         summary: "How long a sculpt volume stays on disk after it was last used",
                                         swift: "preferences.sculptCacheDays"),
                      fallback: Self.factory.sculptCache.age / Akari.CacheLimits.days(1)) { Self.days($0) }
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
                      width: Self.controlWidth,
                      help: PropertyHelp(name: "Check Every",
                                         summary: "How often unsaved work is checked for a recovery copy",
                                         swift: "preferences.recoveryInterval"),
                      fallback: Self.factory.recoveryInterval) { String(format: "%.0f s", $0) }
        }
        Self.row("Copy At Least Every")
        {
          NumberField(value: preferences.binding(\.recoveryLongest),
                      range: 5 ... 600,
                      step: 5,
                      width: Self.controlWidth,
                      help: PropertyHelp(name: "Copy At Least Every",
                                         summary: "The longest edits go without a recovery copy, even while they keep coming",
                                         swift: "preferences.recoveryLongest"),
                      fallback: Self.factory.recoveryLongest) { String(format: "%.0f s", $0) }
        }
        Self.note("unsaved work is copied aside so a crash can restore it")
      }
    }

    private var games: some View
    {
      PropertiesPanel("Games")
      {
        Self.check("Autosave Games",
                   preferences.binding(\.autosavesGames),
                   help: PropertyHelp(name: "Autosave Games",
                                      summary: "Save a game when the player reaches a place that play can start from, and when it stops",
                                      swift: "preferences.autosavesGames"),
                   fallback: Self.factory.autosavesGames)
        Self.note("a save goes into a Saves folder beside its scene")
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
          Self.readout(url.path, width: Self.controlWidth - 48)
          PanelButton("Show", width: 44) { preferences.reveal(url) }
        }
      }
    }

    // MARK: rows

    /// A right aligned label beside its control, wider than the sidebar's rows.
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

    /// A checkbox in the control column. Its tooltip says what it does, and its menu can set it back to `fallback`.
    static func check(_ label: String,
                      _ isOn: Binding<Bool>,
                      help: PropertyHelp? = nil,
                      fallback: Bool? = nil) -> some View
    {
      HStack(spacing: 8)
      {
        Spacer().frame(width: Double(labelWidth))
        Checkbox(label: label, isOn: isOn)
          .propertyHelp(help) { PropertyDocs.toggle($0, help: help, isOn: isOn, fallback: fallback) }
      }
    }

    static func note(_ text: String) -> some View
    {
      HStack(spacing: 8)
      {
        Spacer().frame(width: Double(labelWidth))
        Text(text)
          .font(.system(size: 10))
          .foregroundColor(Color(srgbWhite: 0.55))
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

  /// A page in the preferences sidebar, blue while it shows.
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

  /// An entry of the menu under the preferences sidebar.
  @MainActor
  struct PreferencesMenuItem: View
  {
    let title: String
    /// Whether the item shows a check mark. It is nil for an item that only runs an action.
    var checked: Bool?
    var enabled = true
    var help: PropertyHelp?
    let action: () -> Void

    @State private var hovered = false

    var body: some View
    {
      HStack(spacing: 6)
      {
        // Every item leaves room for the check mark, so that the titles line up.
        ZStack
        {
          if checked == true
          {
            CheckMark()
              .stroke(Properties.text, style: StrokeStyle(width: 1.6))
              .frame(width: 8, height: 7)
          }
        }
        .frame(width: 14, height: 14)

        Text(title)
          .font(Properties.font)
          .foregroundColor(enabled ? Properties.text : Color(srgbWhite: 0.45))
      }
      .padding(.horizontal, 6)
      .frame(width: 220,
             height: Double(Properties.rowHeight),
             alignment: .leading)
      .background(Rectangle().fill(hovered && enabled ? Properties.menuHover : Color.clear))
      .propertyHelp(help)
      .onHover { hovered = $0 }
      .onTapGesture { if enabled { action() } }
    }
  }
}
