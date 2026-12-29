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
    /// A transparent layer over a window's whole content that holds Kraken's popups, like its menus, tooltips and
    /// area outlines.
    ///
    /// The popups are views inside the window rather than windows of their own, so a recording or screenshot of the
    /// window shows them along with everything else. The layer itself takes no clicks: only the popups on it do, and
    /// a popup that only shows something lets clicks through as well.
    @MainActor
    final class PopupLayer: NSView
    {
      /// The layer over `window`, which is added the first time it is asked for.
      static func layer(for window: NSWindow) -> PopupLayer?
      {
        guard let frame = window.contentView?.superview else { return nil }

        if let layer = frame.subviews.last(where: { $0 is PopupLayer }) as? PopupLayer
        {
          // Views added to the window's frame later go above the layer, so it is moved back on top.
          if frame.subviews.last !== layer
          {
            frame.addSubview(layer,
                             positioned: .above,
                             relativeTo: nil)
          }
          return layer
        }

        let layer = PopupLayer(frame: frame.bounds)
        layer.autoresizingMask = [.width, .height]
        frame.addSubview(layer,
                         positioned: .above,
                         relativeTo: nil)
        return layer
      }

      /// the layer over the main window
      static var main: PopupLayer?
      {
        guard let window = NSApp.mainWindow ?? NSApp.keyWindow else { return nil }

        return layer(for: window)
      }

      /// returns whether a popup sits under the event in its window
      static func holds(_ event: NSEvent) -> Bool
      {
        guard let frame = event.window?.contentView?.superview,
              let layer = frame.subviews.last(where: { $0 is PopupLayer })
        else { return false }

        let point = frame.convert(event.locationInWindow, from: nil)
        return layer.hitTest(point) != nil
      }

      override func hitTest(_ point: NSPoint) -> NSView?
      {
        let hit = super.hitTest(point)
        return hit === self ? nil : hit
      }
    }

    /// A popup view that only shows something, so clicks pass through it to whatever is under it.
    class PassthroughView: NSView
    {
      override func hitTest(_: NSPoint) -> NSView?
      {
        nil
      }
    }
  }
#endif
