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

import HydraKit
import HydraKitUI
import SwiftCrossUI
#if os(macOS)
  import AppKit
  import MetalKit
#endif

extension Kraken
{
  /// One engine's viewport renderer, made once and kept by whoever owns the engine.
  ///
  /// `Hydra.Viewport(engine:)` makes a new renderer every time it is called, and a viewport is called again
  /// every time its parent's body runs. Only the first renderer ever draws, because the platform view is made
  /// once, but every one of them builds its pipelines and listens for the app quitting. When the app quits, each
  /// renderer waits out its frames in flight and keeps the frame slots it took, so a renderer released after
  /// that point aborts in libdispatch. A viewport built from this always draws with the same renderer, and the
  /// owner keeps that renderer alive while the app quits.
  final class ViewportRenderer
  {
    let hydra: Hydra.RenderEngine

    #if os(macOS) || os(iOS) || os(visionOS)
      let renderer: Hydra.MTLRenderer
    #endif

    init(hydra: Hydra.RenderEngine)
    {
      self.hydra = hydra

      #if os(macOS) || os(iOS) || os(visionOS)
        renderer = Hydra.MTLRenderer(hydra: hydra)
      #endif
    }

    #if os(macOS)
      /// The view this renderer draws in, and the size it had when it was put to rest.
      private weak var view: MTKView?
      private var restedAt = CGSize.zero

      /// Whether the view keeps the picture it has instead of drawing more. One that changes size draws anyway.
      @MainActor var isResting: Bool
      {
        get { view?.isPaused ?? false }
        set
        {
          // A view held still during a resize belongs to the splitter until it lets go.
          guard let view = drawnView(), view.autoResizeDrawable else { return }

          let rests = newValue && (!view.isPaused || view.drawableSize == restedAt)
          guard view.isPaused != rests else { return }

          restedAt = view.drawableSize
          view.isPaused = rests
        }
      }

      /// The view that shows this renderer's picture, once a window has one.
      @MainActor
      func drawnView() -> MTKView?
      {
        if let view, view.window != nil { return view }

        var waiting = NSApp.windows.compactMap(\.contentView)
        while let next = waiting.popLast()
        {
          if let found = next as? MTKView, found.delegate === renderer
          {
            view = found
            return found
          }

          waiting += next.subviews
        }
        return nil
      }
    #else
      var isResting = false
    #endif
  }
}

extension Hydra.Viewport
{
  /// A viewport drawn by the renderer that `viewport` keeps, so rebuilding the view never makes a new renderer.
  init(_ viewport: Kraken.ViewportRenderer,
       framesPerSecond: Int? = nil)
  {
    #if os(macOS)
      self.init(hydra: viewport.hydra,
                renderer: viewport.renderer,
                framesPerSecond: framesPerSecond)
    #elseif os(iOS) || os(visionOS)
      self.init(hydra: viewport.hydra,
                renderer: viewport.renderer)
    #else
      self.init(engine: viewport.hydra,
                framesPerSecond: framesPerSecond)
    #endif
  }
}
