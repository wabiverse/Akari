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
    /// Keeps hover highlights right while something scrolls under a resting pointer.
    ///
    /// AppKit only tells a control that the pointer left when the tracking area it entered is still there. Scrolling
    /// makes every control replace its tracking area, so the control that moves away is never told and stays lit. This
    /// follows every scroll view in the app and tells the controls itself.
    @MainActor
    enum ScrollHover
    {
      private static let follower = Follower()
      private static var installed = false

      static func install()
      {
        guard !installed else { return }

        installed = true
        let center = NotificationCenter.default
        center.addObserver(follower,
                           selector: #selector(Follower.scrolled),
                           name: NSView.boundsDidChangeNotification,
                           object: nil)
        center.addObserver(follower,
                           selector: #selector(Follower.arrived),
                           name: NSWindow.didBecomeKeyNotification,
                           object: nil)
        NSApp.windows.forEach(follower.watch)
      }

      /// An event that tells a view of `window` that the pointer came in or left.
      static func event(_ type: NSEvent.EventType,
                        in window: NSWindow) -> NSEvent?
      {
        NSEvent.enterExitEvent(with: type,
                               location: Kraken.Pointer.location(in: window),
                               modifierFlags: [],
                               timestamp: ProcessInfo.processInfo.systemUptime,
                               windowNumber: window.windowNumber,
                               context: nil,
                               eventNumber: 0,
                               trackingNumber: 0,
                               userData: nil)
      }

      /// The controls under `point` that light up under the pointer, looking only into the views that hold the point.
      static func controls(in document: NSView,
                           at point: CGPoint,
                           of space: NSView?) -> [NSView]
      {
        var found: [NSView] = []
        var waiting = [document]
        while let view = waiting.popLast()
        {
          guard !view.isHidden, view.bounds.contains(view.convert(point, from: space)) else { continue }

          waiting.append(contentsOf: view.subviews)
          if hovers(view) { found.append(view) }
        }
        return found
      }

      /// Whether a view shows a point of its own. A view that doesn't clip has a visible rect that reaches past its bounds,
      /// so both have to hold the point.
      static func shows(_ view: NSView,
                        at point: NSPoint) -> Bool
      {
        view.bounds.contains(point) && view.visibleRect.contains(point)
      }

      /// Whether a view tracks the pointer for itself. AppKit's own controls look after themselves.
      private static func hovers(_ view: NSView) -> Bool
      {
        view.trackingAreas.contains { $0.owner === view && $0.options.contains(.mouseEnteredAndExited) }
          && Bundle(for: type(of: view)).bundleIdentifier?.hasPrefix("com.apple.") != true
      }

      @MainActor
      private final class Follower: NSObject
      {
        /// Where each scroll view was scrolled to when it last moved. A scroll view starts out at zero.
        private let origins = NSMapTable<NSClipView, NSValue>.weakToStrongObjects()
        /// The controls that may be lit, which is every one the pointer was over since it was last told to let go.
        private let lit = NSHashTable<NSView>.weakObjects()
        /// The controls that were let go of during this scroll. AppKit can still hand over an older event that lights one
        /// of them again, so once the scroll rests they are told a second time.
        private let left = NSHashTable<NSView>.weakObjects()
        private var scrolls = 0

        @objc func scrolled(_ note: Notification)
        {
          guard let clip = note.object as? NSClipView else { return }

          let origin = clip.bounds.origin
          let last = origins.object(forKey: clip)?.pointValue ?? .zero
          guard origin != last else { return }

          origins.setObject(NSValue(point: origin), forKey: clip)
          guard let window = clip.window, window.isVisible, let document = clip.documentView else { return }

          watch(window)
          let moved = CGPoint(x: origin.x - last.x, y: origin.y - last.y)
          func controls(at place: NSPoint,
                        before: Bool) -> [NSView]
          {
            let point = clip.convert(place, from: nil)
            guard ScrollHover.shows(clip, at: point) else { return [] }

            return ScrollHover.controls(in: document,
                                        at: before ? CGPoint(x: point.x - moved.x,
                                                             y: point.y - moved.y) : point,
                                        of: clip)
          }

          // What is under the pointer now, and what was there before the contents moved.
          let pointer = Kraken.Pointer.location(in: window)
          let now = controls(at: pointer, before: false)
          for view in controls(at: pointer, before: true)
          {
            lit.add(view)
          }

          // AppKit still lights what the real pointer is over while a script has a pointer of its own.
          let real = window.mouseLocationOutsideOfEventStream
          if real != pointer
          {
            for view in controls(at: real, before: true) + controls(at: real, before: false)
            {
              lit.add(view)
            }
          }

          for view in letGo(window)
          {
            left.add(view)
          }
          settle(window)

          let arriving = now.filter { !lit.contains($0) }
          guard !arriving.isEmpty,
                window.isKeyWindow,
                let event = event(.mouseEntered,
                                  in: window) else { return }

          for view in arriving
          {
            view.mouseEntered(with: event)
            lit.add(view)
          }
        }

        /// Tells every control that may be lit and isn't under the pointer that the pointer left.
        @discardableResult
        private func letGo(_ window: NSWindow) -> [NSView]
        {
          let views = lit.allObjects.filter { $0.window !== window || !isUnderPointer($0) }
          for view in views
          {
            lit.remove(view)
          }
          leave(views, window)
          return views
        }

        private func isUnderPointer(_ view: NSView) -> Bool
        {
          guard let window = view.window else { return false }

          return ScrollHover.shows(view, at: view.convert(Kraken.Pointer.location(in: window), from: nil))
        }

        /// Once the scroll has rested for a moment, tells what it let go of once more.
        private func settle(_ window: NSWindow)
        {
          scrolls += 1
          let scroll = scrolls
          DispatchQueue.main.asyncAfter(deadline: .now() + 0.15)
          { [weak self, weak window] in
            guard let self, let window, scrolls == scroll else { return }

            letGo(window)
            leave(left.allObjects.filter { !self.isUnderPointer($0) }, window)
            left.removeAllObjects()
          }
        }

        private func leave(_ views: [NSView],
                           _ window: NSWindow)
        {
          guard !views.isEmpty, let event = event(.mouseExited, in: window) else { return }

          views.forEach { $0.mouseExited(with: event) }
        }

        /// Follows the pointer over a window, to know what AppKit lights up in its scroll views.
        func watch(_ window: NSWindow)
        {
          guard let content = window.contentView,
                !content.trackingAreas.contains(where: { $0.owner === self })
          else { return }

          content.addTrackingArea(NSTrackingArea(rect: .zero,
                                                 options: [
                                                   .mouseMoved,
                                                   .mouseEnteredAndExited,
                                                   .activeInKeyWindow,
                                                   .inVisibleRect,
                                                 ],
                                                 owner: self,
                                                 userInfo: nil))
        }

        @objc func arrived(_ note: Notification)
        {
          if let window = note.object as? NSWindow { watch(window) }
        }

        /// AppKit sends a tracking area's owner these by their Objective-C names. Only a view has them already, and any other
        /// owner that lacks them raises an exception on every move, which takes Kraken down while an open panel is up.
        @objc(mouseMoved:) func mouseMoved(with event: NSEvent)
        {
          guard let window = event.window, let content = window.contentView else { return }

          // The event says where the pointer was when AppKit lit something, which it may have left since.
          for view in ScrollHover.controls(in: content,
                                           at: event.locationInWindow,
                                           of: nil) where view.enclosingScrollView != nil
          {
            lit.add(view)
          }
          letGo(window)
        }

        @objc(mouseEntered:) func mouseEntered(with event: NSEvent)
        {
          mouseMoved(with: event)
        }

        @objc(mouseExited:) func mouseExited(with event: NSEvent)
        {
          if let window = event.window { letGo(window) }
        }
      }
    }
  }
#endif
