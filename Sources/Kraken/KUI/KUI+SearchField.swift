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
  /// The search box that every list and browser uses. It shows a magnifier at its far left and the word Search while it
  /// is empty, both in a dim white, inside the same dark rounded box as the other text fields.
  @MainActor
  struct SearchField: View
  {
    let text: Binding<String>
    let width: Double
    /// Called with the text when editing ends.
    var onCommit: ((String) -> Void)?

    /// Where the text starts, to the right of the magnifier.
    static let inset: CGFloat = 20
    /// The dim white used for the magnifier and the placeholder.
    static let dim = PlatformColor(white: 1, alpha: 0.45)

    var body: some View
    {
      #if os(macOS)
        NativeTextField(text: text,
                        width: width,
                        onCommit: onCommit,
                        searching: true)
      #else
        HStack(spacing: 5)
        {
          Magnifier()
            .stroke(Color(srgbWhite: 1, opacity: 0.45), style: StrokeStyle(width: 1.2))
            .frame(width: 11, height: 11)
          TextField("Search", text: text)
            .font(Properties.font)
            .onSubmit { onCommit?(text.wrappedValue) }
        }
        .padding(.horizontal, 6)
        .frame(width: width, height: Double(Properties.rowHeight))
        .background(RoundedRectangle(cornerRadius: 4).fill(Color(srgbWhite: 0.157)))
      #endif
    }

    /// Returns the placeholder that a native search box shows while it is empty.
    static func placeholder(_ font: PlatformFont?) -> NSAttributedString
    {
      NSAttributedString(string: "Search",
                         attributes: [
                           .font: font ?? PlatformFont.systemFont(ofSize: 11),
                           .foregroundColor: dim,
                         ])
    }

    /// Strokes the magnifier at the left of a native search box, in its top down coordinates.
    static func drawMagnifier(in box: CGRect)
    {
      #if os(macOS)
        guard let context = NSGraphicsContext.current?.cgContext else { return }
      #else
        guard let context = UIGraphicsGetCurrentContext() else { return }
      #endif

      let side = 11.0
      let rect = Path.Rect(x: Double(box.minX) + 6,
                           y: Double(box.midY) - side / 2,
                           width: side,
                           height: side)
      context.saveGState()
      context.addPath(Magnifier().path(in: rect).cgPath)
      context.setStrokeColor(dim.cgColor)
      context.setLineWidth(1.2)
      context.setLineCap(.round)
      context.strokePath()
      context.restoreGState()
    }

    #if !os(macOS)
      /// The magnifier that a native search box shows at its left.
      final class MagnifierGlyph: UIView
      {
        override init(frame: CGRect)
        {
          super.init(frame: frame)
          isOpaque = false
          backgroundColor = .clear
        }

        @available(*, unavailable)
        required init?(coder _: NSCoder)
        {
          fatalError()
        }

        override func draw(_: CGRect)
        {
          SearchField.drawMagnifier(in: bounds)
        }
      }
    #endif

    /// A magnifying glass, with a round lens and a handle that runs down to the right.
    struct Magnifier: Shape
    {
      nonisolated func path(in b: Path.Rect) -> Path
      {
        let side = min(b.width, b.height)
        let x0 = b.x + (b.width - side) / 2
        let y0 = b.y + (b.height - side) / 2
        let radius = side * 0.34
        let center = SIMD2(x0 + radius + side * 0.06, y0 + radius + side * 0.06)
        let reach = radius * 0.7071
        return Path()
          .addCircle(center: center, radius: radius)
          .move(to: SIMD2(center.x + reach, center.y + reach))
          .addLine(to: SIMD2(x0 + side * 0.94, y0 + side * 0.94))
      }
    }
  }
}
