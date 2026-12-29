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

extension Kraken
{
  /// Whether Kraken works out of the way, which also keeps it silent.
  @MainActor
  static var isQuiet: Bool
  {
    #if os(macOS)
      QuietApplication.isRunning
    #else
      false
    #endif
  }
}

#if os(macOS)
  import AppKit

  extension Kraken
  {
    /// Kraken working out of the way: no dock icon, no focus, and windows that stay under everyone else's. Tests and
    /// tools launch it this way, so that whoever is at the machine can carry on with what they are doing.
    final class QuietApplication: NSApplication
    {
      private(set) static var isRunning = false

      /// Keeps the app at full speed while its windows are covered.
      private var activity: NSObjectProtocol?

      /// Becomes the shared application, which has to happen before anything else asks for one.
      static func start()
      {
        guard let app = shared as? QuietApplication else { return }

        isRunning = true
        NSWindow.staysUnder()
        NSSound.muteAlerts()
        _ = app.setActivationPolicy(.accessory)
        app.activity = ProcessInfo.processInfo.beginActivity(options: [
          .userInitiatedAllowingIdleSystemSleep,
          .latencyCritical,
        ],
        reason: "driven by a script")
      }

      // MARK: focus

      override func activate(ignoringOtherApps _: Bool) {}

      override func activate() {}

      override func setActivationPolicy(_ policy: NSApplication.ActivationPolicy) -> Bool
      {
        super.setActivationPolicy(policy == .regular ? .accessory : policy)
      }

      // MARK: windows

      /// The window a person would be working in, which an app without focus doesn't name.
      private var workWindow: NSWindow?
      {
        windows.first { $0.isVisible && $0.canBecomeMain }
      }

      override var keyWindow: NSWindow?
      {
        super.keyWindow ?? workWindow
      }

      override var mainWindow: NSWindow?
      {
        super.mainWindow ?? workWindow
      }

      /// The window that was last given the keys.
      private weak var typed: NSWindow?

      /// Sends the keys of a script to a window. AppKit drops every plain key while no window has them, and macOS only
      /// sometimes gives them to an app without focus. A window that got them from macOS keeps them.
      func giveKeys(to window: NSWindow)
      {
        let current = super.keyWindow
        guard current !== window, current == nil || current === typed else { return }

        let selector = NSSelectorFromString("_setKeyWindow:")
        guard responds(to: selector) else { return }

        perform(selector, with: window)
        typed = window
      }

      override func updateWindows()
      {
        for window in windows where window.level > .underneath
        {
          window.level = .underneath
        }
        super.updateWindows()

        // appkit can turn its alerts back on by itself
        NSSound.muteAlerts()
      }
    }
  }

  private extension NSSound
  {
    /// Turns off the alert sound of this app alone. A key that nothing takes beeps from many places in appkit, and they
    /// all read this one setting first.
    static func muteAlerts()
    {
      typealias Setter = @convention(c) (AnyObject, Selector, UInt) -> Void

      let selector = NSSelectorFromString("_setAlertType:")
      guard responds(to: selector), let method = method(for: selector) else { return }

      unsafeBitCast(method, to: Setter.self)(self, selector, 0)
    }
  }

  private extension NSWindow.Level
  {
    /// Just below the windows of every other app.
    static let underneath = NSWindow.Level(rawValue: NSWindow.Level.normal.rawValue - 1)
  }

  private extension NSWindow
  {
    /// Makes every window go to its low level before it first shows, so that none flashes up in front.
    static func staysUnder()
    {
      swap(#selector(makeKeyAndOrderFront(_:)), #selector(showUnder(_:)))
      swap(#selector(orderFrontRegardless), #selector(orderUnder))
    }

    static func swap(_ first: Selector,
                     _ second: Selector)
    {
      guard let first = class_getInstanceMethod(NSWindow.self, first),
            let second = class_getInstanceMethod(NSWindow.self, second) else { return }

      method_exchangeImplementations(first, second)
    }

    /// Stands in for `makeKeyAndOrderFront`, which is what this name calls once the two are swapped.
    @objc func showUnder(_ sender: Any?)
    {
      level = .underneath
      showUnder(sender)
    }

    /// Stands in for `orderFrontRegardless`, which would go over the windows of the app in front.
    @objc func orderUnder()
    {
      level = .underneath
      orderFront(nil)
    }
  }
#endif
