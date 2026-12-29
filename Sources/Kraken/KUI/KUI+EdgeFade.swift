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
  import ObjectiveC
  import QuartzCore
#endif

#if os(macOS)
  extension Kraken
  {
    /// The soft edges of a row that scrolls sideways. Where the row runs past an edge, its contents fade into the
    /// background there instead of stopping at a hard cut, which shows that there is more to scroll to.
    enum EdgeFade
    {
      /// How far in from the edge the fade reaches.
      static let width: CGFloat = 24

      /// Fades the left and right edges of `rect` into `color`, which is the solid background the row is drawn on.
      static func draw(in rect: NSRect,
                       color: NSColor,
                       leading: Bool,
                       trailing: Bool)
      {
        let gradient = NSGradient(starting: color, ending: color.withAlphaComponent(0))
        if leading
        {
          gradient?.draw(in: NSRect(x: rect.minX,
                                    y: rect.minY,
                                    width: min(width, rect.width),
                                    height: rect.height),
                         angle: 0)
        }

        if trailing
        {
          gradient?.draw(in: NSRect(x: rect.maxX - min(width, rect.width),
                                    y: rect.minY,
                                    width: min(width, rect.width),
                                    height: rect.height),
                         angle: 180)
        }
      }

      /// Fades `view`, a control on a row that scrolls sideways, where it reaches into the row's fading edges. The
      /// row runs from 0 to `width` in the coordinates of the view's superview.
      @MainActor
      static func mask(_ view: NSView,
                       within width: CGFloat)
      {
        let frame = view.frame
        guard frame.width > 0, frame.minX < Self.width || frame.maxX > width - Self.width
        else
        {
          view.layer?.mask = nil
          return
        }

        view.wantsLayer = true
        let mask = (view.layer?.mask as? CAGradientLayer) ?? CAGradientLayer()
        mask.startPoint = CGPoint(x: 0, y: 0.5)
        mask.endPoint = CGPoint(x: 1, y: 0.5)
        mask.frame = view.bounds

        /// How opaque the row is at a point, from clear at its edges to solid a fade's width in.
        func alpha(_ x: CGFloat) -> CGFloat
        {
          min(max(min(x, width - x) / Self.width, 0), 1)
        }

        let stops: [CGFloat] = [0, 0.25, 0.5, 0.75, 1]
        mask.colors = stops.map { NSColor(white: 0, alpha: alpha(frame.minX + $0 * frame.width)).cgColor }
        mask.locations = stops.map { NSNumber(value: Double($0)) }
        view.layer?.mask = mask
      }

      /// Fades the edges of `scroll` wherever its contents run past them, and keeps the fade up to date as it
      /// scrolls and resizes. Calling it again on the same scroll view does nothing more.
      @MainActor
      static func attach(to scroll: NSScrollView)
      {
        guard objc_getAssociatedObject(scroll, &Fader.key) == nil else { return }

        let fader = Fader(scroll)
        objc_setAssociatedObject(scroll,
                                 &Fader.key,
                                 fader,
                                 .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
      }

      /// Masks a scroll view's layer with a gradient whose ends are clear where its contents run past an edge.
      @MainActor
      private final class Fader: NSObject
      {
        nonisolated(unsafe) static var key = 0

        private weak var scroll: NSScrollView?
        private let mask = CAGradientLayer()

        init(_ scroll: NSScrollView)
        {
          self.scroll = scroll
          super.init()

          scroll.wantsLayer = true
          mask.startPoint = CGPoint(x: 0, y: 0.5)
          mask.endPoint = CGPoint(x: 1, y: 0.5)
          scroll.layer?.mask = mask

          scroll.contentView.postsBoundsChangedNotifications = true
          scroll.postsFrameChangedNotifications = true
          let center = NotificationCenter.default
          center.addObserver(self,
                             selector: #selector(update),
                             name: NSView.boundsDidChangeNotification,
                             object: scroll.contentView)
          center.addObserver(self,
                             selector: #selector(update),
                             name: NSView.frameDidChangeNotification,
                             object: scroll)
          update()
        }

        @objc private func update()
        {
          guard let scroll, let document = scroll.documentView else { return }

          let visible = scroll.contentView.bounds
          let leading = visible.minX > 0.5
          let trailing = visible.maxX < document.frame.width - 0.5
          let edge = Double(min(EdgeFade.width / max(scroll.bounds.width, 1), 0.5))

          CATransaction.begin()
          CATransaction.setDisableActions(true)
          mask.frame = scroll.bounds
          mask.colors = [
            leading ? NSColor.clear.cgColor : NSColor.black.cgColor,
            NSColor.black.cgColor,
            NSColor.black.cgColor,
            trailing ? NSColor.clear.cgColor : NSColor.black.cgColor,
          ]
          mask.locations = [
            0,
            NSNumber(value: edge),
            NSNumber(value: 1 - edge),
            1,
          ]
          CATransaction.commit()
        }
      }
    }
  }
#endif
