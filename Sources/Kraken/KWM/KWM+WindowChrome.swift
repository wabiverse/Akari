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
    /// Gives every titled window a dark title bar that matches the menu row under it. The
    /// title bar is transparent over the dark window background, so the traffic lights and
    /// title still work.
    @MainActor
    enum WindowChrome
    {
      /// The menu row color, which the title bar matches.
      static let background = NSColor(white: 0.094, alpha: 1)

      private static var observers: [NSObjectProtocol] = []
      private static var doubleClicks: Any?

      /// Gives every panel the thin scroll bar that floats over its content, for Kraken alone. With a mouse plugged in
      /// macOS picks a wide white one, which covers the buttons at the edge of a panel. This has to run before the first
      /// window is laid out.
      static func useThinScrollBars()
      {
        let defaults = UserDefaults.standard
        var arguments = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        arguments["AppleShowScrollBars"] = "WhenScrolling"
        defaults.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
      }

      /// Styles open windows, and new ones as they come forward.
      static func install()
      {
        NSApplication.shared.appearance = NSAppearance(named: .darkAqua)
        NSApplication.shared.windows.forEach(style)
        SystemMenu.install()
        ScrollHover.install()
        guard observers.isEmpty else { return }

        // A transparent title bar only zooms on its title, so handle double clicks on the rest of
        // the bar using the system setting.
        doubleClicks = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown)
        { event in
          MainActor.assumeIsolated { titleBarDoubleClick(event) } ? nil : event
        }

        for name in [
          NSWindow.didBecomeKeyNotification,
          NSWindow.didBecomeMainNotification,
        ]
        {
          observers.append(NotificationCenter.default.addObserver(forName: name,
                                                                  object: nil,
                                                                  queue: .main)
          { note in
            let window = note.object as? NSWindow
            MainActor.assumeIsolated
            {
              if let window { style(window) }
            }
            })
        }
      }

      /// Zooms, fills or minimizes on a title bar double click outside the buttons. Returns
      /// whether it handled the click.
      private static func titleBarDoubleClick(_ event: NSEvent) -> Bool
      {
        guard event.clickCount == 2,
              let window = event.window,
              window.styleMask.contains(.titled),
              window.titlebarAppearsTransparent,
              let content = window.contentView,
              let frame = content.superview
        else { return false }

        let point = event.locationInWindow
        guard point.y > content.frame.maxY, point.y <= frame.frame.maxY else { return false }

        // Buttons in the bar keep their own clicks.
        if frame.hitTest(frame.convert(point, from: nil)) is NSControl { return false }

        let defaults = UserDefaults.standard
        switch defaults.string(forKey: "AppleActionOnDoubleClick")
        {
          case "None":
            break
          case "Minimize":
            window.miniaturize(nil)
          case "Fill":
            if let screen = window.screen
            {
              window.setFrame(screen.visibleFrame,
                              display: true,
                              animate: true)
            }
          case nil where defaults.bool(forKey: "AppleMiniaturizeOnDoubleClick"):
            window.miniaturize(nil)
          default:
            window.zoom(nil)
        }
        return true
      }

      /// Makes a titled window dark. Untitled panels like tooltips and menus are left alone.
      static func style(_ window: NSWindow)
      {
        guard window.styleMask.contains(.titled) else { return }

        window.appearance = NSAppearance(named: .darkAqua)
        window.titlebarAppearsTransparent = true
        window.backgroundColor = background
      }
    }
  }
#endif
