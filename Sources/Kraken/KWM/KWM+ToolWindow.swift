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
    /// A window of its own beside the workspace, such as the file browser or the info log. It is a real window of the
    /// system's, so it has the system's shadow, resizes from every edge and can sit on another display.
    ///
    /// It never becomes the main window, so menus and popups still know the workspace as the one being worked in.
    final class ToolWindow: NSWindow, NSWindowDelegate
    {
      /// Runs once the window has closed, however it was closed.
      var onClose: () -> Void = {}

      /// Makes a window around `content`. It opens where it was left the last time, which it remembers by its `name`.
      init(_ title: String,
           name: String,
           content: NSView,
           size: NSSize,
           smallest: NSSize)
      {
        super.init(contentRect: NSRect(origin: .zero, size: size),
                   styleMask: [
                     .titled,
                     .closable,
                     .miniaturizable,
                     .resizable,
                   ],
                   backing: .buffered,
                   defer: true)
        self.title = title
        isReleasedWhenClosed = false
        tabbingMode = .disallowed
        collectionBehavior = [.fullScreenAuxiliary]
        contentMinSize = smallest
        contentView = content
        delegate = self
        WindowChrome.style(self)

        if !setFrameUsingName(name) { centerOverWorkspace() }
        setFrameAutosaveName(name)
      }

      override var canBecomeKey: Bool
      {
        true
      }

      override var canBecomeMain: Bool
      {
        false
      }

      /// Brings the window up in front, back on a display when the one it was left on is gone. Over an `owner` it stays
      /// in front of it until it closes.
      func show(over owner: NSWindow? = nil)
      {
        if !NSScreen.screens.contains(where: { $0.visibleFrame.intersects(frame) }) { centerOverWorkspace() }
        if isMiniaturized { deminiaturize(nil) }
        if let owner, owner !== self { owner.addChildWindow(self, ordered: .above) }
        makeKeyAndOrderFront(nil)
      }

      /// Closes the window on esc, once nothing in it wants the key.
      override func cancelOperation(_ sender: Any?)
      {
        performClose(sender)
      }

      func windowWillClose(_: Notification)
      {
        parent?.removeChildWindow(self)
        onClose()
      }

      private func centerOverWorkspace()
      {
        guard let workspace = NSApp.mainWindow, workspace !== self else { return center() }

        setFrameOrigin(NSPoint(x: workspace.frame.midX - frame.width / 2,
                               y: workspace.frame.midY - frame.height / 2))
      }
    }
  }
#endif
