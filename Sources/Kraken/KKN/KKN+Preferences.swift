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
import struct SwiftCrossUI.Binding
import protocol SwiftCrossUI.ObservableObject
import class SwiftCrossUI.Published
#if os(macOS)
  import AppKit
#endif

extension Kraken
{
  /// what the user sets once for every scene, kept as json beside the recovery folders and applied as it changes
  struct PreferenceValues: Codable, Equatable
  {
    /// static shadow pages kept between runs, and how much of them the cache keeps
    var keepsShadowPages = true
    var shadowCache = Akari.CacheLimits.shadowPages

    /// the sculpt volumes rebuilt from their surfaces when missing
    var sculptCache = Akari.CacheLimits.sculpts

    /// how often unsaved work is checked for a recovery copy, and how long edits go before one is made anyway
    var recoveryInterval = 2.0
    var recoveryLongest = 30.0

    init()
    {}

    /// a missing key keeps its default, so a file from an older kraken still loads
    init(from decoder: Decoder) throws
    {
      let container = try decoder.container(keyedBy: CodingKeys.self)
      let defaults = PreferenceValues()
      keepsShadowPages = try container.decodeIfPresent(Bool.self,
                                                       forKey: .keepsShadowPages) ?? defaults.keepsShadowPages
      shadowCache = try container.decodeIfPresent(Akari.CacheLimits.self,
                                                  forKey: .shadowCache) ?? defaults.shadowCache
      sculptCache = try container.decodeIfPresent(Akari.CacheLimits.self,
                                                  forKey: .sculptCache) ?? defaults.sculptCache
      recoveryInterval = try container.decodeIfPresent(Double.self,
                                                       forKey: .recoveryInterval) ?? defaults.recoveryInterval
      recoveryLongest = try container.decodeIfPresent(Double.self,
                                                      forKey: .recoveryLongest) ?? defaults.recoveryLongest
    }
  }

  /// the preferences window's state, every edit applied to the engine and the caches and saved
  @MainActor
  final class Preferences: ObservableObject
  {
    static let shared = Preferences()

    @Published private(set) var values: PreferenceValues

    /// what the shadow and sculpt caches take on disk, read when the window shows them
    @Published private(set) var shadowCacheBytes = 0
    @Published private(set) var shadowCacheScenes = 0
    @Published private(set) var sculptCacheBytes = 0

    private init()
    {
      values = Self.load()
      apply()
    }

    /// the file the preferences are kept in
    nonisolated static var file: URL
    {
      let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      return support.appendingPathComponent("Kraken/preferences.json")
    }

    private static func load() -> PreferenceValues
    {
      guard
        let data = try? Data(contentsOf: file),
        let values = try? JSONDecoder().decode(PreferenceValues.self, from: data)
      else { return PreferenceValues() }

      return values
    }

    private func save()
    {
      let encoder = JSONEncoder()
      encoder.outputFormatting = [
        .prettyPrinted,
        .sortedKeys,
      ]
      guard let data = try? encoder.encode(values) else { return }

      try? FileManager.default.createDirectory(at: Self.file.deletingLastPathComponent(),
                                               withIntermediateDirectories: true)
      try? data.write(to: Self.file, options: .atomic)
    }

    /// hands the values to whatever reads them
    private func apply()
    {
      let cache = Akari.ShadowAtlas.pageCache
      cache.limits = values.shadowCache
      cache.persists = values.keepsShadowPages
      SculptCache.limits = values.sculptCache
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

      values = next
      apply()
      save()
    }

    func binding<Value>(_ keyPath: WritableKeyPath<PreferenceValues, Value>) -> Binding<Value>
    {
      Binding(get: { self.values[keyPath: keyPath] },
              set: { value in self.edit { $0[keyPath: keyPath] = value } })
    }

    /// a byte limit shown in gigabytes of a billion bytes, the same gigabytes the readout of what the cache takes uses
    func gigabytes(_ keyPath: WritableKeyPath<PreferenceValues, Akari.CacheLimits>) -> Binding<Double>
    {
      Binding(get: { Double(self.values[keyPath: keyPath].bytes) / 1e9 },
              set: { value in self.edit { $0[keyPath: keyPath].bytes = Int(value * 1e9) } })
    }

    /// an age shown in days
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

    /// measures the cache folders off the main thread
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

    /// empties the shadow cache, the open scene's pages go at the start of the next frame
    func clearShadowCache()
    {
      Akari.ShadowAtlas.pageCache.clear()
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.measureCaches() }
    }

    /// empties the sculpt cache, an open sculpt rebuilds its volume from its surface when it next needs it
    func clearSculptCache()
    {
      Akari.CacheFolder.clear(SculptCache.folder)
      measureCaches()
    }

    /// every preference back to what a fresh install starts with
    func loadFactory()
    {
      edit { $0 = PreferenceValues() }
    }

    /// shows a file or folder in the file browser
    func reveal(_ url: URL)
    {
      #if os(macOS)
        try? FileManager.default.createDirectory(at: url.hasDirectoryPath ? url : url.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        NSWorkspace.shared.activateFileViewerSelecting([url])
      #endif
    }

    /// the cached bytes as the preferences show them
    static func size(_ bytes: Int) -> String
    {
      let formatter = ByteCountFormatter()
      formatter.countStyle = .file
      return formatter.string(fromByteCount: Int64(bytes))
    }
  }
}
