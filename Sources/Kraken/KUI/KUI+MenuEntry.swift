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
#else
  import UIKit
#endif

extension Kraken
{
  /// A menu command, described once and shown by whichever menu fits the platform and the place.
  struct MenuEntry
  {
    /// A key that a command answers to, shown beside it.
    struct Key
    {
      struct Modifiers: OptionSet
      {
        let rawValue: Int

        static let shift = Modifiers(rawValue: 1)
        static let option = Modifiers(rawValue: 2)
        static let control = Modifiers(rawValue: 4)
        static let command = Modifiers(rawValue: 8)
      }

      var character: String
      var modifiers: Modifiers = []

      var display: String
      {
        let marks = [
          (Modifiers.control, "⌃"),
          (.option, "⌥"),
          (.shift, "⇧"),
          (.command, "⌘"),
        ]
        return marks.filter { modifiers.contains($0.0) }.map(\.1).joined() + character.uppercased()
      }
    }

    var title = ""
    var shortcut = ""
    var key: Key?
    var checked: Bool?
    var isSeparator = false
    var isHeader = false
    var children: [MenuEntry] = []
    var action: () -> Void = {}
    /// Shown in red where the platform marks actions that destroy something.
    var isDestructive = false
    /// A system symbol shown beside the title, or empty for none.
    var symbol = ""
    /// A prim icon drawn beside the title instead of a symbol, so the add menu shows what it adds.
    var icon: PrimIcon?
    /// A mode's icon drawn beside the title, using the mode menu's own drawn icons.
    var modeIcon: ModeIcon?

    static var separator: MenuEntry
    {
      MenuEntry(isSeparator: true)
    }

    init(title: String = "",
         shortcut: String = "",
         checked: Bool? = nil,
         isSeparator: Bool = false,
         action: @escaping () -> Void = {})
    {
      self.title = title
      self.shortcut = shortcut
      self.checked = checked
      self.isSeparator = isSeparator
      self.action = Self.reported(title, action)
    }

    /// A command with the key it answers to, or empty for none.
    init(_ title: String,
         _ character: String = "",
         _ modifiers: Key.Modifiers = [],
         action: @escaping () -> Void)
    {
      self.title = title
      key = character.isEmpty ? nil : Key(character: character, modifiers: modifiers)
      self.action = Self.reported(title, action)
    }

    /// Wraps a command so it posts its title to the message bus every time it runs, from any menu.
    private static func reported(_ title: String,
                                 _ action: @escaping () -> Void) -> () -> Void
    {
      guard !title.isEmpty else { return action }

      let posting: () -> Void =
      {
        Kraken.MessageBus.shared.post(.command, title)
        action()
      }
      return posting
    }

    /// A title over the commands that follow it, not a command itself.
    static func header(_ title: String) -> MenuEntry
    {
      var entry = MenuEntry(title: title)
      entry.isHeader = true
      return entry
    }

    static func submenu(_ title: String,
                        _ children: [MenuEntry]) -> MenuEntry
    {
      var entry = MenuEntry(title: title)
      entry.children = children
      return entry
    }

    var isSubmenu: Bool
    {
      !children.isEmpty
    }

    /// The shortcut as it is shown beside the title.
    var shortcutText: String
    {
      shortcut.isEmpty ? key?.display ?? "" : shortcut
    }
  }
}

#if os(macOS)
  extension Kraken
  {
    /// A menu item that runs a closure, retained by the item.
    final class MenuAction: NSMenuItem
    {
      /// What shows beside the title when there is no key to show.
      let note: String
      private let run: () -> Void

      init(_ title: String,
           _ key: String = "",
           _ modifiers: NSEvent.ModifierFlags = [],
           note: String = "",
           run: @escaping () -> Void)
      {
        self.note = note
        self.run = run
        super.init(title: title,
                   action: #selector(fire),
                   keyEquivalent: key)
        keyEquivalentModifierMask = modifiers
        target = self
      }

      @available(*, unavailable)
      required init(coder _: NSCoder)
      {
        fatalError("init(coder:) is not supported")
      }

      @objc private func fire()
      {
        run()
      }
    }
  }

  extension Kraken.MenuEntry
  {
    private var modifierFlags: NSEvent.ModifierFlags
    {
      var flags: NSEvent.ModifierFlags = []
      let modifiers = key?.modifiers ?? []
      if modifiers.contains(.shift) { flags.insert(.shift) }
      if modifiers.contains(.option) { flags.insert(.option) }
      if modifiers.contains(.control) { flags.insert(.control) }
      if modifiers.contains(.command) { flags.insert(.command) }
      return flags
    }

    var menuItem: NSMenuItem
    {
      if isSeparator { return .separator() }
      if isHeader
      {
        let item = NSMenuItem(title: title,
                              action: nil,
                              keyEquivalent: "")
        item.isEnabled = false
        return item
      }

      if isSubmenu
      {
        let item = NSMenuItem(title: title,
                              action: nil,
                              keyEquivalent: "")
        item.submenu = Self.menu(children, title: title)
        item.image = image
        return item
      }

      let item = Kraken.MenuAction(title,
                                   key?.character ?? "",
                                   modifierFlags,
                                   note: shortcut,
                                   run: action)
      item.state = checked == true ? .on : .off
      item.image = image
      return item
    }

    private var image: NSImage?
    {
      if let icon { return icon.image(color: icon.tint) }
      if let modeIcon { return modeIcon.image() }
      return symbol.isEmpty ? nil : NSImage(systemSymbolName: symbol, accessibilityDescription: title)
    }

    static func menu(_ entries: [Kraken.MenuEntry],
                     title: String = "") -> NSMenu
    {
      let menu = NSMenu(title: title)
      menu.autoenablesItems = false
      entries.forEach { menu.addItem($0.menuItem) }
      return menu
    }
  }
#else
  @MainActor
  extension Kraken.MenuEntry
  {
    /// The entries as a UIKit menu. Headers start a titled inline section.
    static func menu(_ entries: [Kraken.MenuEntry],
                     title: String = "") -> UIMenu
    {
      var sections: [(title: String, items: [UIMenuElement])] = [("", [])]
      for entry in entries
      {
        if entry.isHeader { sections.append((entry.title, [])) }
        else if entry.isSeparator { sections.append(("", [])) }
        else if let element = entry.menuElement { sections[sections.count - 1].items.append(element) }
      }

      let groups = sections.filter { !$0.items.isEmpty }
      guard groups.count > 1 else { return UIMenu(title: title, children: groups.first?.items ?? []) }
      return UIMenu(title: title,
                    children: groups.map
                    {
                      UIMenu(title: $0.title,
                             options: .displayInline,
                             children: $0.items)
                    })
    }

    private var menuElement: UIMenuElement?
    {
      if isSubmenu
      {
        return UIMenu(title: title,
                      image: image,
                      children: Self.menu(children).children)
      }

      // Menus are only built and picked on the main thread.
      nonisolated(unsafe) let run = action
      return UIAction(title: title,
                      image: image,
                      attributes: isDestructive ? .destructive : [],
                      state: checked == true ? .on : .off) { _ in run() }
    }

    private var image: UIImage?
    {
      if let icon { return icon.image(color: icon.tint).withRenderingMode(.alwaysOriginal) }
      if let modeIcon { return modeIcon.image().withRenderingMode(.alwaysTemplate) }
      return symbol.isEmpty ? nil : UIImage(systemName: symbol)
    }

    /// Shows the entries from a point in `view`, as a popover sheet that steps into submenus.
    static func present(_ entries: [Kraken.MenuEntry],
                        from view: UIView,
                        at point: CGPoint,
                        title: String? = nil)
    {
      guard let presenter = view.window?.rootViewController?.topmostPresented else { return }
      let sheet = UIAlertController(title: title,
                                    message: nil,
                                    preferredStyle: .actionSheet)
      for entry in entries where !entry.isSeparator && !entry.isHeader
      {
        let mark = entry.checked == true ? "✓ " : ""
        sheet.addAction(UIAlertAction(title: mark + entry.title + (entry.isSubmenu ? " ›" : ""),
                                      style: entry.isDestructive ? .destructive : .default)
        { _ in
          if entry.isSubmenu
          {
            present(entry.children,
                    from: view,
                    at: point,
                    title: entry.title)
          }
          else { entry.action() }
          })
      }

      sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
      sheet.popoverPresentationController?.sourceView = view
      sheet.popoverPresentationController?.sourceRect = CGRect(origin: point, size: .zero)
      presenter.present(sheet, animated: true)
    }
  }

  extension UIViewController
  {
    /// The controller on top of everything this one presents, skipping one that is on its way out.
    var topmostPresented: UIViewController
    {
      guard let presented = presentedViewController, !presented.isBeingDismissed else { return self }
      return presented.topmostPresented
    }
  }
#endif

extension Kraken
{
  /// An icon button that opens a native menu of entries, read fresh each time it opens.
  @MainActor
  struct MenuButton: View
  {
    /// The icon and title are read on each update, because values captured when the button was made would show forever.
    let symbol: @MainActor () -> String
    let title: @MainActor () -> String
    var size = Lib.FormFactor.hitTarget
    var clear = false
    /// On touch a tap runs this, and the menu waits for a long press.
    var tap: (@MainActor () -> Void)?
    let entries: @MainActor () -> [MenuEntry]

    init(symbol: @autoclosure @escaping @MainActor () -> String = "",
         title: @autoclosure @escaping @MainActor () -> String = "",
         size: Double = Lib.FormFactor.hitTarget,
         clear: Bool = false,
         tap: (@MainActor () -> Void)? = nil,
         entries: @escaping @MainActor () -> [MenuEntry])
    {
      self.symbol = symbol
      self.title = title
      self.size = size
      self.clear = clear
      self.tap = tap
      self.entries = entries
    }

    /// Wide enough for the icon and the title beside it, with a little room on either side.
    var width: Double
    {
      Self.width(title: title(), size: size)
    }

    static func width(title: String,
                      size: Double) -> Double
    {
      guard !title.isEmpty else { return size }
      let text = (title as NSString).size(withAttributes: [.font: PlatformFont.systemFont(ofSize: 14,
                                                                                          weight: .semibold)])
      return (size + Double(text.width) + 14).rounded(.up)
    }

    var body: some View
    {
      NativeView(make: { MenuButtonView() },
                 update: { [symbol, title, size, clear, tap, entries] view in
                   view.configure(symbol: symbol(),
                                  title: title(),
                                  corner: clear ? 0 : size * 0.3,
                                  tap: tap,
                                  entries: entries)
                 },
                 size: { [title, size] _ in ViewSize(Self.width(title: title(), size: size), size) })
    }
  }

  #if os(macOS)
    final class MenuButtonView: NSButton
    {
      private var entries: @MainActor () -> [MenuEntry] = { [] }

      func configure(symbol: String,
                     title: String,
                     corner _: Double,
                     tap _: (@MainActor () -> Void)?,
                     entries: @escaping @MainActor () -> [MenuEntry])
      {
        self.entries = entries
        image = symbol.isEmpty ? nil : NSImage(systemSymbolName: symbol, accessibilityDescription: title)
        self.title = title
        imagePosition = title.isEmpty ? .imageOnly : .imageLeading
        bezelStyle = .regularSquare
        isBordered = false
        contentTintColor = NSColor(white: 0.9, alpha: 1)
        target = self
        action = #selector(open)
      }

      @objc private func open()
      {
        // The menu opens under the button, in Kraken's own popup.
        Kraken.MenuPanel.show(Kraken.MenuEntry.menu(entries()),
                              at: CGPoint(x: 12, y: isFlipped ? bounds.maxY + 12 : bounds.minY - 12),
                              in: self)
      }
    }
  #else
    final class MenuButtonView: UIButton
    {
      private var entries: @MainActor () -> [MenuEntry] = { [] }
      private var shown: (symbol: String, title: String, corner: Double)?
      private var tap: (@MainActor () -> Void)?

      func configure(symbol: String,
                     title: String,
                     corner: Double,
                     tap: (@MainActor () -> Void)?,
                     entries: @escaping @MainActor () -> [MenuEntry])
      {
        self.entries = entries

        // A button with its own tap keeps the menu for a long press, the way UIKit buttons offer one.
        if tap != nil, self.tap == nil
        {
          addTarget(self,
                    action: #selector(tapped),
                    for: .primaryActionTriggered)
        }
        self.tap = tap
        showsMenuAsPrimaryAction = tap == nil
        guard shown?.symbol != symbol
          || shown?.title != title
          || shown?.corner != corner else { return }
        shown = (symbol, title, corner)
        var config = UIButton.Configuration.plain()
        if !symbol.isEmpty
        {
          config.image = UIImage(systemName: symbol,
                                 withConfiguration: UIImage.SymbolConfiguration(pointSize: 16,
                                                                                weight: .semibold))
        }

        config.title = title.isEmpty ? nil : title
        config.imagePadding = 6
        config.baseForegroundColor = UIColor(white: 0.9, alpha: 1)
        config.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0)
        config.background.backgroundColor = corner > 0 ? UIColor(white: 0.16, alpha: 0.94) : .clear
        config.background.cornerRadius = corner
        config.cornerStyle = .fixed
        config.titleLineBreakMode = .byClipping
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer
        { attributes in
          var attributes = attributes
          attributes.font = UIFont.systemFont(ofSize: 14, weight: .semibold)
          return attributes
        }
        configuration = config
        menu = UIMenu(children: [UIDeferredMenuElement.uncached
          { [weak self] done in
            MainActor.assumeIsolated
            {
              done(self.map { Kraken.MenuEntry.menu($0.entries()).children } ?? [])
            }
          }])
      }

      @objc private func tapped()
      {
        tap?()
      }
    }
  #endif
}
