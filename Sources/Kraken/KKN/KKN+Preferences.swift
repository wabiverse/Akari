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
import CxxStdlib
import Foundation
import HdAkari
import HydraKit
import struct SwiftCrossUI.Binding
import protocol SwiftCrossUI.ObservableObject
import class SwiftCrossUI.Published
#if os(macOS)
  import AppKit
#endif

extension Kraken
{
  /// The settings the user sets once for every scene, kept as a usd layer beside the recovery folders and applied as
  /// they change.
  struct PreferenceValues: Equatable
  {
    /// Whether static shadow pages are kept between runs, and how much of them the cache keeps.
    var keepsShadowPages = true
    var shadowCache = Akari.CacheLimits.shadowPages

    /// The limits for the cache of sculpt volumes, which are rebuilt from their surfaces when missing.
    var sculptCache = Akari.CacheLimits.sculpts

    /// How often unsaved work is checked for a recovery copy, and how long edits can go on before one is made anyway.
    var recoveryInterval = 2.0
    var recoveryLongest = 30.0

    /// tells whether the splash screen shows when kraken starts
    var splashScreen = true

    /// Whether hovering a property shows a tooltip that explains what it does, and whether that tooltip also shows the
    /// typed Swift for the property.
    var userTooltips = true
    var swiftTooltips = false

    /// How loud games and soundtracks play.
    var sound = GameSound.Levels()

    /// Whether a game saves itself at the places play can start from and as it ends, unless its script says otherwise.
    var autosavesGames = false

    /// Whether every change is saved as it is made. When this is off, changes last until kraken quits unless they are
    /// saved from the menu under the sidebar.
    var autoSave = true
  }

  /// The preferences window's state. Every edit is applied to the engine and the caches, and saved.
  @MainActor
  final class Preferences: ObservableObject
  {
    static let shared = Preferences()

    @Published private(set) var values: PreferenceValues

    /// The values as the file last had them, so the window can tell whether there are changes to save.
    @Published private(set) var saved: PreferenceValues

    /// How much space the shadow and sculpt caches take on disk, read when the window shows them.
    @Published private(set) var shadowCacheBytes = 0
    @Published private(set) var shadowCacheScenes = 0
    @Published private(set) var sculptCacheBytes = 0

    private init()
    {
      let loaded = Self.load()
      values = loaded
      saved = loaded
      apply()
    }

    /// The file the preferences are kept in. It is a text usd layer with one prim, whose typed attributes are the
    /// settings.
    nonisolated static var file: URL
    {
      folder.appendingPathComponent("preferences.usda")
    }

    private nonisolated static var folder: URL
    {
      let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      return support.appendingPathComponent("Kraken")
    }

    private static func load() -> PreferenceValues
    {
      PreferenceLayer.read(file) ?? PreferenceValues()
    }

    /// Whether some changes are only in memory, because auto-save is turned off.
    var hasUnsavedChanges: Bool
    {
      values != saved
    }

    /// Writes the current values to the preferences file.
    func save()
    {
      guard PreferenceLayer.write(values, to: Self.file) else { return }

      saved = values
    }

    /// Throws away the changes that haven't been saved, and goes back to the values in the preferences file.
    func revert()
    {
      values = Self.load()
      saved = values
      apply()
    }

    /// Hands the values to whatever reads them.
    private func apply()
    {
      let cache = Akari.ShadowAtlas.pageCache
      cache.limits = values.shadowCache
      cache.persists = values.keepsShadowPages
      SculptCache.limits = values.sculptCache
      GameSound.levels = values.sound
      Akari.Playback.volume = Kraken.isQuiet ? 0 : values.sound.master
      Akari.Playback.listening = values.sound.listening
      if Recovery.interval != values.recoveryInterval
      {
        Recovery.interval = values.recoveryInterval
        Recovery.reschedule()
      }
      Recovery.longest = max(values.recoveryLongest, values.recoveryInterval)
    }

    func edit(_ change: (inout PreferenceValues) -> Void)
    {
      var next = values
      change(&next)
      guard next != values else { return }

      // Turning auto-save on or off is saved even while auto-save is off, so that the choice lasts past a relaunch.
      let savesNow = next.autoSave || next.autoSave != values.autoSave
      values = next
      apply()
      if savesNow { save() }
    }

    func binding<Value>(_ keyPath: WritableKeyPath<PreferenceValues, Value>) -> Binding<Value>
    {
      Binding(get: { self.values[keyPath: keyPath] },
              set: { value in self.edit { $0[keyPath: keyPath] = value } })
    }

    /// Shows a byte limit in gigabytes of a billion bytes, the same gigabytes used by the readout of how much the cache
    /// takes.
    func gigabytes(_ keyPath: WritableKeyPath<PreferenceValues, Akari.CacheLimits>) -> Binding<Double>
    {
      Binding(get: { Double(self.values[keyPath: keyPath].bytes) / 1e9 },
              set: { value in self.edit { $0[keyPath: keyPath].bytes = Int(value * 1e9) } })
    }

    /// Shows an age in days.
    func days(_ keyPath: WritableKeyPath<PreferenceValues, Akari.CacheLimits>) -> Binding<Double>
    {
      Binding(get: { self.values[keyPath: keyPath].age / Akari.CacheLimits.days(1) },
              set: { value in self.edit { $0[keyPath: keyPath].age = Akari.CacheLimits.days(value) } })
    }

    func count(_ keyPath: WritableKeyPath<PreferenceValues, Akari.CacheLimits>) -> Binding<Double>
    {
      Binding(get: { Double(self.values[keyPath: keyPath].count) },
              set: { value in self.edit { $0[keyPath: keyPath].count = Int(value) } })
    }

    /// Measures the cache folders off the main thread.
    func measureCaches()
    {
      Task.detached(priority: .utility)
      {
        let cache = Akari.ShadowAtlas.pageCache
        let shadowBytes = cache.diskBytes
        let shadowScenes = cache.sceneCount
        let sculptBytes = Akari.CacheFolder.allocatedBytes(of: SculptCache.folder)
        await MainActor.run
        {
          self.shadowCacheBytes = shadowBytes
          self.shadowCacheScenes = shadowScenes
          self.sculptCacheBytes = sculptBytes
        }
      }
    }

    /// Empties the shadow cache. The open scene's pages are dropped at the start of the next frame.
    func clearShadowCache()
    {
      Akari.ShadowAtlas.pageCache.clear()
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.measureCaches() }
    }

    /// Empties the sculpt cache. An open sculpt rebuilds its volume from its surface the next time it needs it.
    func clearSculptCache()
    {
      Akari.CacheFolder.clear(SculptCache.folder)
      measureCaches()
    }

    /// Resets every preference to what a fresh install starts with. Auto-save keeps its current setting, so the reset
    /// is saved the same way as any other change.
    func loadFactory()
    {
      edit
      { values in
        let autoSave = values.autoSave
        values = PreferenceValues()
        values.autoSave = autoSave
      }
    }

    /// Shows a file or folder in the file browser.
    func reveal(_ url: URL)
    {
      #if os(macOS)
        try? FileManager.default.createDirectory(at: url.hasDirectoryPath ? url : url.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        NSWorkspace.shared.activateFileViewerSelecting([url])
      #endif
    }

    /// Returns the cached bytes formatted the way the preferences show them.
    static func size(_ bytes: Int) -> String
    {
      let formatter = ByteCountFormatter()
      formatter.countStyle = .file
      return formatter.string(fromByteCount: Int64(bytes))
    }
  }

  /// Reads and writes the preferences as a usd layer. The settings are attributes on the /Preferences prim, and each
  /// cache limit is a small group of attributes that share a namespace, such as shadowCache:bytes.
  enum PreferenceLayer
  {
    private nonisolated static var path: Sdf.Path
    {
      Sdf.Path("/Preferences")
    }

    /// Returns the preferences in a usd file, or nil when the file is missing or can't be read. An attribute that the
    /// file doesn't author keeps its default, so a file from an older version of kraken still loads.
    nonisolated static func read(_ url: URL) -> PreferenceValues?
    {
      guard FileManager.default.fileExists(atPath: url.path), KrakenArgs.usdProblem(url.path) == nil else { return nil }

      let stage = UsdStage.open(url.path)
      let prim = stage.GetPrimAtPath(path)
      guard prim.isValid else { return nil }

      var values = PreferenceValues()
      values.keepsShadowPages = boolean(prim, "keepsShadowPages") ?? values.keepsShadowPages
      values.shadowCache = limits(prim, "shadowCache", values.shadowCache)
      values.sculptCache = limits(prim, "sculptCache", values.sculptCache)
      values.recoveryInterval = number(prim, "recoveryInterval") ?? values.recoveryInterval
      values.recoveryLongest = number(prim, "recoveryLongest") ?? values.recoveryLongest
      values.splashScreen = boolean(prim, "splashScreen") ?? values.splashScreen
      values.userTooltips = boolean(prim, "userTooltips") ?? values.userTooltips
      values.swiftTooltips = boolean(prim, "swiftTooltips") ?? values.swiftTooltips
      values.sound.isMuted = boolean(prim, "sound:isMuted") ?? values.sound.isMuted
      values.sound.volume = number(prim, "sound:volume") ?? values.sound.volume
      values.sound.effects = number(prim, "sound:effects") ?? values.sound.effects
      values.sound.music = number(prim, "sound:music") ?? values.sound.music
      values.sound.vibrates = boolean(prim, "sound:vibrates") ?? values.sound.vibrates
      values.sound.listening = text(prim, "sound:listening").flatMap(Akari.Listening.init) ?? values.sound.listening
      values.autosavesGames = boolean(prim, "autosavesGames") ?? values.autosavesGames
      values.autoSave = boolean(prim, "autoSave") ?? values.autoSave
      return values
    }

    /// Writes the preferences to a usd file. The layer is exported to a temporary file first and then moved into
    /// place, so a crash while saving never leaves half a file behind.
    @discardableResult
    nonisolated static func write(_ values: PreferenceValues,
                                  to url: URL) -> Bool
    {
      let stage = UsdStage.createInMemory("preferences.usda")
      let prim = stage.DefinePrim(path, Tf.Token())

      set(prim, "keepsShadowPages", values.keepsShadowPages)
      set(prim, "shadowCache", values.shadowCache)
      set(prim, "sculptCache", values.sculptCache)
      set(prim, "recoveryInterval", values.recoveryInterval)
      set(prim, "recoveryLongest", values.recoveryLongest)
      set(prim, "splashScreen", values.splashScreen)
      set(prim, "userTooltips", values.userTooltips)
      set(prim, "swiftTooltips", values.swiftTooltips)
      set(prim, "sound:isMuted", values.sound.isMuted)
      set(prim, "sound:volume", values.sound.volume)
      set(prim, "sound:effects", values.sound.effects)
      set(prim, "sound:music", values.sound.music)
      set(prim, "sound:vibrates", values.sound.vibrates)
      set(prim, "sound:listening", values.sound.listening.rawValue)
      set(prim, "autosavesGames", values.autosavesGames)
      set(prim, "autoSave", values.autoSave)

      let folder = url.deletingLastPathComponent()
      try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

      let temporary = folder.appendingPathComponent(".\(url.lastPathComponent).\(UUID().uuidString.prefix(8)).usda")
      guard stage.getRootLayer().pointee.Export(std.string(temporary.path),
                                                std.string(),
                                                Pixar.SdfLayer.FileFormatArguments())
      else { return false }

      guard rename(temporary.path, url.path) == 0
      else
      {
        try? FileManager.default.removeItem(at: temporary)
        return false
      }

      return true
    }

    private nonisolated static func boolean(_ prim: UsdPrim,
                                            _ name: String) -> Bool?
    {
      var value = false
      guard let attribute = prim.attribute(named: Tf.Token(name)), attribute.Get(&value, Pixar.UsdTimeCode.Default())
      else { return nil }

      return value
    }

    private nonisolated static func text(_ prim: UsdPrim,
                                         _ name: String) -> String?
    {
      var value = Tf.Token()
      guard let attribute = prim.attribute(named: Tf.Token(name)), attribute.Get(&value, Pixar.UsdTimeCode.Default())
      else { return nil }

      return value.string
    }

    private nonisolated static func set(_ prim: UsdPrim,
                                        _ name: String,
                                        _ value: String)
    {
      _ = prim.createAttribute(name: Tf.Token(name),
                               typeName: Sdf.getValueType(for: .token),
                               custom: true,
                               variability: .uniform)?.Set(Tf.Token(value), Pixar.UsdTimeCode.Default())
    }

    private nonisolated static func number(_ prim: UsdPrim,
                                           _ name: String) -> Double?
    {
      var value = 0.0
      guard let attribute = prim.attribute(named: Tf.Token(name)), attribute.Get(&value, Pixar.UsdTimeCode.Default())
      else { return nil }

      return value
    }

    private nonisolated static func count(_ prim: UsdPrim,
                                          _ name: String) -> Int?
    {
      var value = Int32(0)
      guard let attribute = prim.attribute(named: Tf.Token(name)), attribute.Get(&value, Pixar.UsdTimeCode.Default())
      else { return nil }

      return Int(value)
    }

    /// Reads a cache limit from its group of attributes. The byte count is kept as a double, because a cache can hold
    /// more bytes than a usd int can count.
    private nonisolated static func limits(_ prim: UsdPrim,
                                           _ name: String,
                                           _ fallback: Akari.CacheLimits) -> Akari.CacheLimits
    {
      Akari.CacheLimits(count: count(prim, "\(name):count") ?? fallback.count,
                        bytes: number(prim, "\(name):bytes").map { Int($0) } ?? fallback.bytes,
                        age: number(prim, "\(name):age") ?? fallback.age)
    }

    private nonisolated static func set(_ prim: UsdPrim,
                                        _ name: String,
                                        _ value: Bool)
    {
      _ = prim.createAttribute(name: Tf.Token(name),
                               typeName: Sdf.getValueType(for: .bool),
                               custom: true,
                               variability: .uniform)?.set(value)
    }

    private nonisolated static func set(_ prim: UsdPrim,
                                        _ name: String,
                                        _ value: Double)
    {
      _ = prim.createAttribute(name: Tf.Token(name),
                               typeName: Sdf.getValueType(for: .double),
                               custom: true,
                               variability: .uniform)?.set(value)
    }

    private nonisolated static func set(_ prim: UsdPrim,
                                        _ name: String,
                                        _ value: Akari.CacheLimits)
    {
      _ = prim.createAttribute(name: Tf.Token("\(name):count"),
                               typeName: Sdf.getValueType(for: .int),
                               custom: true,
                               variability: .uniform)?.set(Int32(clamping: value.count))
      set(prim, "\(name):bytes", Double(value.bytes))
      set(prim, "\(name):age", value.age)
    }
  }
}
