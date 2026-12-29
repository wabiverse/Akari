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

import SwiftCrossUI
#if os(macOS)
  import AppKit
  import AppKitBackend
#else
  import UIKit
#endif

extension Kraken
{
  /// The key decorator, drawn natively and reading its own state, so a value that keys and unkeys as the playhead moves
  /// lights its diamond without redrawing the panel it sits in.
  @MainActor
  struct LiveKeyMark: View
  {
    let read: @MainActor () -> KeyState
    let toggle: @MainActor () -> Void
    /// Whether the mark stays hidden until the value has a key, for values that are rarely animated.
    let isQuiet: Bool

    init(isQuiet: Bool = false,
         read: @escaping @MainActor () -> KeyState,
         toggle: @escaping @MainActor () -> Void)
    {
      self.read = read
      self.toggle = toggle
      self.isQuiet = isQuiet
    }

    var body: some View
    {
      NativeView(make: { KeyMarkView() },
                 update: { [read, toggle, isQuiet] view in
                   view.isQuiet = isQuiet
                   view.onToggle = toggle
                   view.read = read
                 },
                 size: { _ in ViewSize(14, Double(Properties.rowHeight)) })
    }
  }

  /// A diamond that is yellow on a key, green between keys, and a dot when the value isn't animated. It is polled about
  /// thirty times a second.
  final class KeyMarkView: CanvasView
  {
    var isQuiet = false
    var onToggle: (() -> Void)?
    var read: (() -> KeyState)?
    {
      didSet
      {
        follow()
        poll()
      }
    }

    private var state = KeyState.none
    private let ticker = Ticker()

    private static let keyed = PlatformColor(srgbRed: 0.87, green: 0.76, blue: 0.24, alpha: 1)
    private static let animated = PlatformColor(srgbRed: 0.42, green: 0.74, blue: 0.40, alpha: 1)
    private static let dot = PlatformColor(white: 0.79, alpha: 1)

    #if os(macOS)
      override func viewDidMoveToWindow()
      {
        super.viewDidMoveToWindow()
        follow()
      }
    #else
      override func didMoveToWindow()
      {
        super.didMoveToWindow()
        follow()
      }
    #endif

    private func follow()
    {
      ticker.run(read != nil && window != nil) { [weak self] in self?.poll() }
    }

    private func poll()
    {
      guard let read else { return }

      let now = read()
      guard now != state else { return }

      state = now
      invalidate()
    }

    override func pointerUp(at point: CGPoint)
    {
      guard bounds.contains(point), !isQuiet || state != .none else { return }

      onToggle?()
      poll()
    }

    override func draw(_: CGRect)
    {
      guard !isQuiet || state != .none else { return }

      let side = min(bounds.width, bounds.height, 14)
      let c = CGPoint(x: bounds.midX, y: bounds.midY)
      let r = (state == .none ? 0.18 : 0.42) * side
      let diamond = PlatformBezierPath()
      diamond.move(to: CGPoint(x: c.x, y: c.y - r))
      diamond.line(to: CGPoint(x: c.x + r, y: c.y))
      diamond.line(to: CGPoint(x: c.x, y: c.y + r))
      diamond.line(to: CGPoint(x: c.x - r, y: c.y))
      diamond.close()
      switch state
      {
        case .keyed: Self.keyed.setFill()
        case .animated: Self.animated.setFill()
        case .none: Self.dot.setFill()
      }
      diamond.fill()
    }
  }
}
