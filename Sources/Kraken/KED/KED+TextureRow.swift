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
import SwiftCrossUI

#if os(macOS)
  import AppKit

  extension Kraken
  {
    /// A property's control with a button at its end that puts a picture or a sound in its place, out of the file
    /// browser.
    @MainActor
    struct TextureRow<Control: View>: View
    {
      enum Media: String
      {
        case texture
        case sound

        var symbol: String
        {
          self == .sound ? "music.note" : "photo"
        }
      }

      /// The file it has now, or empty for none.
      let file: String
      let name: String
      let media: Media
      let pick: @MainActor (URL?) -> Void
      let control: Control
      @Environment(\.controlWidth) private var ownControlWidth

      private static var button: Int
      {
        20
      }

      init(file: String,
           name: String,
           holds media: Media = .texture,
           pick: @escaping @MainActor (URL?) -> Void,
           @ViewBuilder control: () -> Control)
      {
        self.file = file
        self.name = name
        self.media = media
        self.pick = pick
        self.control = control()
      }

      var body: some View
      {
        HStack(spacing: 4)
        {
          control
            .environment(\.controlWidth, (ownControlWidth ?? Properties.controlWidth) - Self.button - 4)
          NativeView(make: {
                       BoxButton(symbol: media.symbol,
                                 name: media == .sound ? "Sound File" : "\(name) Texture") { _ in }
                     },
                     update:
                     { button in
                       button.isOn = !file.isEmpty
                       button.action = press
                     },
                     size: { _ in ViewSize(Double(Self.button), Double(Properties.rowHeight)) })
        }
      }

      /// Opens the browser for the first file, and a menu once there is one.
      private func press(_ button: BoxButton)
      {
        guard !file.isEmpty else { return choose() }

        MenuPanel.show(MenuEntry.menu([
          MenuEntry(title: "Change \(media.rawValue.capitalized)…") { choose() },
          MenuEntry(title: "Remove \(media.rawValue.capitalized)") { pick(nil) },
        ]),
        at: CGPoint(x: 0, y: button.bounds.maxY),
        in: button)
      }

      private func choose()
      {
        switch media
        {
          case .texture: Lib.Dialogs.openImage { pick($0) }
          case .sound: Lib.Dialogs.openSound { pick($0) }
        }
      }
    }
  }
#endif
