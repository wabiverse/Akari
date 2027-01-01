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
  /// The play, pause and stop buttons over the game tab's viewport.
  @MainActor
  struct GameBar: View
  {
    @State private var game: GameSession
    @State private var preferences = Preferences.shared

    @State private var settings: HUDState

    init(game: GameSession,
         settings: HUDState)
    {
      _game = State(wrappedValue: game)
      _settings = State(wrappedValue: settings)
    }

    var body: some View
    {
      HStack(spacing: 8)
      {
        HStack(spacing: 1)
        {
          TransportButton(game.state == .playing ? "pause.fill" : "play.fill",
                          name: game.state == .playing ? "Pause" : "Play",
                          active: game.state == .playing)
          {
            game.state == .playing ? game.pause() : game.play()
          }
          TransportButton("stop.fill", name: "Stop") { game.stop() }

          // Fills the screen with the game, the same as control command f does while it plays.
          if game.state != .stopped
          {
            TransportButton(game.fullscreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                            name: "Full Screen",
                            active: game.fullscreen)
            {
              game.toggleFullscreen()
            }
          }

          if Akari.FrameDriver.canGenerateFrames
          {
            TransportButton("rectangle.stack.badge.plus",
                            name: settings.current.generatesFrames ? "Frame Generation On" : "Frame Generation Off",
                            active: settings.current.generatesFrames)
            {
              settings.edit { $0.generatesFrames.toggle() }
            }
          }
        }

        // Control command M mutes the same sound while the game has the mouse.
        HStack(spacing: 4)
        {
          TransportButton(preferences.values.sound.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                          name: preferences.values.sound.isMuted ? "Unmute" : "Mute",
                          active: preferences.values.sound.isMuted)
          {
            preferences.binding(\.sound.isMuted).wrappedValue.toggle()
          }
          SliderField(value: preferences.binding(\.sound.volume),
                      range: 0 ... 1,
                      step: 0.05,
                      width: 96,
                      name: "Volume",
                      fallback: 1) { String(format: "%.0f%%", $0 * 100) }
        }

        // The controller that plays the game, and whether it shakes.
        if let pad = game.pad?.name
        {
          TransportButton("gamecontroller.fill",
                          name: preferences.values.sound.vibrates ? "\(pad): Vibration On" : "\(pad): Vibration Off",
                          active: preferences.values.sound.vibrates)
          {
            preferences.binding(\.sound.vibrates).wrappedValue.toggle()
          }
        }

        // Where play starts from, for a scene that names such places. Picking one in a paused game plays from there.
        if game.state == .stopped || game.state == .paused, !game.starts.isEmpty
        {
          HeaderMenu(game.startPoint ?? Self.beginning, width: 142) { places }
        }

        // The button saves the running game, and the menu beside it lists the saves to go on from.
        HStack(spacing: 1)
        {
          if game.isRunning
          {
            TransportButton("square.and.arrow.down", name: "Save Game") { game.saveNew() }
          }
          HeaderMenu("Saves", width: 74) { saving }
        }

        if let warning = game.warning
        {
          Text(warning)
            .font(.system(size: 11))
            .foregroundColor(Self.warningColor)
        }
        else if !hint.isEmpty
        {
          Text(hint)
            .font(.system(size: 11))
            .foregroundColor(Properties.label)
        }
      }
      .padding(.horizontal, 8)
      .padding(.vertical, 5)
      .background(RoundedRectangle(cornerRadius: 6).fill(Color(srgbWhite: 0.16, opacity: 0.92)))
      .padding(8)
      .onAppear
      {
        game.watchPads()
        game.findStarts()
      }
    }

    /// The places that play can start from, with the chosen one checked.
    private var places: [MenuEntry]
    {
      [
        MenuEntry(title: Self.beginning, checked: game.startPoint == nil) { game.choose(nil) },
        .separator,
      ] + game.starts.map
      { name in
        MenuEntry(title: name, checked: game.startPoint == name) { game.choose(name) }
      }
    }

    /// The saved games, newest first, each with when it was saved. Older ones wait in a menu of their own.
    private var continues: [MenuEntry]
    {
      guard !game.saves.isEmpty else { return [.header("No Saved Games Yet")] }

      let saves = game.saves.map
      { save in
        MenuEntry(title: save.name, shortcut: Self.when(save.date)) { game.goOn(from: save) }
      }
      let older = Array(saves.dropFirst(Self.recent))
      return [.header("Continue From")]
        + saves.prefix(Self.recent)
        + (older.isEmpty ? [] : [.submenu("Older", older)])
        + [.separator]
    }

    /// How many saves the menu shows before the older ones.
    private static let recent = 8

    private static func when(_ date: Date) -> String
    {
      Calendar.current.isDateInToday(date)
        ? date.formatted(date: .omitted, time: .shortened)
        : date.formatted(date: .abbreviated, time: .omitted)
    }

    /// What can be done with the running game and the saved ones.
    private var saving: [MenuEntry]
    {
      let autosaves = preferences.values.autosavesGames
      var entries: [MenuEntry] = []
      if game.isRunning
      {
        entries = [
          MenuEntry(title: "Save Game") { game.saveNew() },
          MenuEntry(title: "Keep Changes in Scene") { game.keep() },
          .separator,
        ]
      }
      entries += continues
      entries.append(MenuEntry(title: "Autosave Games",
                               shortcut: autosaves ? "On" : "Off",
                               checked: autosaves)
      {
        preferences.binding(\.autosavesGames).wrappedValue.toggle()
        })
      #if os(macOS)
        if let save = game.saves.first
        {
          entries.append(MenuEntry(title: "Show Saves in Finder") { preferences.reveal(save.file) })
        }
      #endif
      return entries
    }

    /// What the menu calls starting where the scene has everyone.
    private static let beginning = "From the Beginning"

    private static let warningColor = Color(srgbRed: 1, green: 0.68, blue: 0.26)

    /// What the bar tells the player beside its buttons.
    private var hint: String
    {
      switch game.state
      {
        case .stopped:
          game.status.isEmpty ? "Play the stage as a game" : game.status
        case .starting:
          game.status
        case .playing:
          game.status
        case .paused:
          "Paused"
      }
    }
  }
}
