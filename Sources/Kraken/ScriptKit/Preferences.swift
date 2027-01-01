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

/// The app's preferences, the same settings the Preferences window shows.
public var preferences: Preferences
{
  Preferences.current
}

/// The app's preferences. Every change applies at once and is saved, the same way an edit in the Preferences window is.
public final class Preferences
{
  public static let current = Preferences()

  private init() {}

  /// Reads every preference, or changes the ones given and reads them all back.
  @discardableResult
  private func change(_ arguments: [String: Any] = [:]) -> [String: Any]
  {
    Connection.shared.call("preferences", arguments) as? [String: Any] ?? [:]
  }

  /// tells whether the splash screen shows when kraken starts
  public var splashScreen: Bool
  {
    get { change()["splashScreen"] as? Bool ?? true }
    set { change(["splashScreen": newValue]) }
  }

  /// Whether hovering a property shows a tooltip that explains what it does.
  public var userTooltips: Bool
  {
    get { change()["userTooltips"] as? Bool ?? true }
    set { change(["userTooltips": newValue]) }
  }

  /// Whether a property's tooltip also shows the typed Swift that reads and writes it.
  public var swiftTooltips: Bool
  {
    get { change()["swiftTooltips"] as? Bool ?? false }
    set { change(["swiftTooltips": newValue]) }
  }

  /// Whether the shadow pages drawn for a scene are kept on disk between sessions.
  public var keepsShadowPages: Bool
  {
    get { change()["keepsShadowPages"] as? Bool ?? true }
    set { change(["keepsShadowPages": newValue]) }
  }

  /// The most disk space the shadow cache takes, in gigabytes of a billion bytes.
  public var shadowCacheSize: Double
  {
    get { number(change()["shadowCacheSize"]) }
    set { change(["shadowCacheSize": newValue]) }
  }

  /// How many scenes the shadow cache keeps pages for.
  public var shadowCacheScenes: Int
  {
    get { Int(number(change()["shadowCacheScenes"])) }
    set { change(["shadowCacheScenes": newValue]) }
  }

  /// How many days a scene's shadow pages stay on disk after it was last opened.
  public var shadowCacheDays: Double
  {
    get { number(change()["shadowCacheDays"]) }
    set { change(["shadowCacheDays": newValue]) }
  }

  /// The most disk space the sculpt cache takes, in gigabytes of a billion bytes.
  public var sculptCacheSize: Double
  {
    get { number(change()["sculptCacheSize"]) }
    set { change(["sculptCacheSize": newValue]) }
  }

  /// How many sculpt volumes the cache keeps before it rebuilds them from their surfaces.
  public var sculptCacheVolumes: Int
  {
    get { Int(number(change()["sculptCacheVolumes"])) }
    set { change(["sculptCacheVolumes": newValue]) }
  }

  /// How many days a sculpt volume stays on disk after it was last used.
  public var sculptCacheDays: Double
  {
    get { number(change()["sculptCacheDays"]) }
    set { change(["sculptCacheDays": newValue]) }
  }

  /// How often unsaved work is checked for a recovery copy, in seconds.
  public var recoveryInterval: Double
  {
    get { number(change()["recoveryInterval"]) }
    set { change(["recoveryInterval": newValue]) }
  }

  /// The longest that edits go without a recovery copy, in seconds, even while they keep coming.
  public var recoveryLongest: Double
  {
    get { number(change()["recoveryLongest"]) }
    set { change(["recoveryLongest": newValue]) }
  }

  /// Whether games and soundtracks are muted.
  public var isMuted: Bool
  {
    get { change()["isMuted"] as? Bool ?? false }
    set { change(["isMuted": newValue]) }
  }

  /// Whether a controller shakes along with the game.
  public var vibrates: Bool
  {
    get { change()["vibrates"] as? Bool ?? true }
    set { change(["vibrates": newValue]) }
  }

  /// Whether games save themselves at the places play can start from and as they end. A script can say otherwise for its
  /// own game with `game.autosave`.
  public var autosavesGames: Bool
  {
    get { change()["autosavesGames"] as? Bool ?? false }
    set { change(["autosavesGames": newValue]) }
  }

  /// What sounds in the scene are placed for: automatic, headphones or speakers.
  public var listening: String
  {
    get { change()["listening"] as? String ?? "automatic" }
    set { change(["listening": newValue]) }
  }

  /// How loud games and soundtracks play, from 0 to 1.
  public var volume: Double
  {
    get { number(change()["volume"]) }
    set { change(["volume": newValue]) }
  }

  /// How loud a game's sound effects are under the volume, from 0 to 1.
  public var effectsVolume: Double
  {
    get { number(change()["effectsVolume"]) }
    set { change(["effectsVolume": newValue]) }
  }

  /// How loud a game's music is under the volume, from 0 to 1.
  public var musicVolume: Double
  {
    get { number(change()["musicVolume"]) }
    set { change(["musicVolume": newValue]) }
  }

  /// Whether every change is saved as it is made. When this is off, changes last until Kraken quits unless `save()` is
  /// called.
  public var autoSave: Bool
  {
    get { change()["autoSave"] as? Bool ?? true }
    set { change(["autoSave": newValue]) }
  }

  /// Whether some changes haven't been saved yet, which only happens while auto-save is off.
  public var hasUnsavedChanges: Bool
  {
    change()["unsaved"] as? Bool ?? false
  }

  /// Saves the preferences to the preferences file.
  public func save()
  {
    change(["save": true])
  }

  /// Throws away the changes that haven't been saved, and goes back to the preferences in the preferences file.
  public func revert()
  {
    change(["revert": true])
  }

  /// Sets every preference back to what a fresh install starts with. Auto-save keeps its current setting.
  public func loadFactory()
  {
    change(["factory": true])
  }
}
