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
    /// The system menu bar, which holds only the Kraken menu and the Window menu. Every other menu lives in Kraken's
    /// own window, and the background render keeps its own status item beside the clock.
    @MainActor
    enum SystemMenu
    {
      private static var menuBar: NSMenu?
      private static var watcher: NSObjectProtocol?
      private static var keys: Any?
      private static var rightClicks: Any?
      private static var checking = false

      /// Puts Kraken's menu bar up, keeps it up when the UI toolkit builds its own, and keeps the text editing and
      /// window keys working without the menus that used to carry them.
      static func install()
      {
        guard watcher == nil else { return }

        apply()

        // The UI toolkit builds a full menu bar of its own whenever the app's scene refreshes. A new menu fills up
        // item by item, so once it is done and put up, Kraken's menu bar takes its place again.
        watcher = NotificationCenter.default.addObserver(forName: NSMenu.didAddItemNotification,
                                                         object: nil,
                                                         queue: .main)
        { _ in
          MainActor.assumeIsolated
          {
            guard !checking else { return }

            checking = true
            DispatchQueue.main.async
            {
              MainActor.assumeIsolated
              {
                checking = false
                if isToolkitMenuBar(NSApp.mainMenu) { apply() }
              }
            }
          }
        }

        keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown)
        { event in
          MainActor.assumeIsolated { handle(event) } ? nil : event
        }

        rightClicks = NSEvent.addLocalMonitorForEvents(matching: .rightMouseDown)
        { event in
          MainActor.assumeIsolated { contextMenu(event) } ? nil : event
        }
      }

      /// Whether `menu` is the toolkit's own menu bar, which has the File, Edit, View and Help menus that Kraken
      /// leaves out. A game's menu bar, which a running game can put up, is left alone.
      private static func isToolkitMenuBar(_ menu: NSMenu?) -> Bool
      {
        guard let menu, menu !== menuBar else { return false }

        let titles = Set(menu.items.compactMap { $0.submenu?.title })
        return titles.contains("Edit") && titles.contains("Help")
      }

      private static func apply()
      {
        let bar = menuBar ?? makeMenuBar()
        menuBar = bar
        NSApp.mainMenu = bar
        NSApp.windowsMenu = bar.items.last?.submenu
        NSApp.servicesMenu = nil
        NSApp.helpMenu = nil
      }

      private static func makeMenuBar() -> NSMenu
      {
        let name = "Kraken"
        let app = NSMenu(title: name)
        app.addItem(item("About \(name)", #selector(NSApplication.orderFrontStandardAboutPanel(_:))))
        app.addItem(.separator())
        app.addItem(item("Hide \(name)", #selector(NSApplication.hide(_:)), "h"))
        app.addItem(item("Hide Others",
                         #selector(NSApplication.hideOtherApplications(_:)),
                         "h",
                         [.command, .option]))
        app.addItem(item("Show All", #selector(NSApplication.unhideAllApplications(_:))))
        app.addItem(item("Quit \(name)", #selector(NSApplication.terminate(_:)), "q"))

        let window = NSMenu(title: "Window")
        window.addItem(item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"))
        window.addItem(item("Zoom", #selector(NSWindow.performZoom(_:))))
        window.addItem(item("Enter Full Screen",
                            #selector(NSWindow.toggleFullScreen(_:)),
                            "f",
                            [.command, .control]))
        window.addItem(.separator())
        window.addItem(item("Bring All to Front", #selector(NSApplication.arrangeInFront(_:))))

        let bar = NSMenu()
        for menu in [
          app,
          window,
        ]
        {
          let holder = NSMenuItem(title: menu.title,
                                  action: nil,
                                  keyEquivalent: "")
          holder.submenu = menu
          bar.addItem(holder)
        }

        return bar
      }

      private static func item(_ title: String,
                               _ action: Selector,
                               _ key: String = "",
                               _ modifiers: NSEvent.ModifierFlags = .command) -> NSMenuItem
      {
        let item = NSMenuItem(title: title,
                              action: action,
                              keyEquivalent: key)
        item.keyEquivalentModifierMask = modifiers
        return item
      }

      /// Opens Kraken's own popup in place of the system's menu for a right click on a view that would show one, like
      /// a text field. Views that open Kraken's popup themselves offer no system menu, so they keep their own clicks.
      /// Returns whether it handled `event`.
      private static func contextMenu(_ event: NSEvent) -> Bool
      {
        guard let window = event.window,
              let frame = window.contentView?.superview,
              let hit = frame.hitTest(frame.convert(event.locationInWindow, from: nil)),
              let menu = hit.menu(for: event)
        else { return false }

        let editable = hit is NSText || hit is NSTextField
        if editable, window.firstResponder !== hit, !(window.firstResponder is NSText && hit is NSTextField)
        {
          window.makeFirstResponder(hit)
        }

        let point = hit.convert(event.locationInWindow, from: nil)
        MenuPanel.show(editable ? textMenu() : menu,
                       at: point,
                       in: hit)
        return true
      }

      /// The right-click menu of a text field or text view, whose steps go to whatever text has the focus.
      private static func textMenu() -> NSMenu
      {
        let menu = NSMenu()
        for (title, action, key) in [
          ("Cut", #selector(NSText.cut(_:)), "x"),
          ("Copy", #selector(NSText.copy(_:)), "c"),
          ("Paste", #selector(NSText.paste(_:)), "v"),
          ("Select All", #selector(NSText.selectAll(_:)), "a"),
        ]
        {
          menu.addItem(MenuAction(title, key, .command) { NSApp.sendAction(action, to: nil, from: nil) })
        }

        return menu
      }

      /// Runs the keys that the left out Edit and File menus used to carry: cut, copy, paste, select all, undo and
      /// redo in a text field, and Command W to close a window. Returns whether it handled `event`.
      private static func handle(_ event: NSEvent) -> Bool
      {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard let key = event.charactersIgnoringModifiers?.lowercased(),
              flags == .command || flags == [.command, .shift]
        else { return false }

        if flags == .command, key == "w", let window = event.window ?? NSApp.keyWindow
        {
          window.performClose(nil)
          return true
        }

        guard event.window?.firstResponder is NSText else { return false }

        let action: Selector? = switch (key, flags == .shift.union(.command))
        {
          case ("x", false): #selector(NSText.cut(_:))
          case ("c", false): #selector(NSText.copy(_:))
          case ("v", false): #selector(NSText.paste(_:))
          case ("a", false): #selector(NSText.selectAll(_:))
          case ("z", false): Selector(("undo:"))
          case ("z", true): Selector(("redo:"))
          default: nil
        }

        guard let action else { return false }

        return NSApp.sendAction(action,
                                to: nil,
                                from: nil)
      }
    }
  }
#endif
