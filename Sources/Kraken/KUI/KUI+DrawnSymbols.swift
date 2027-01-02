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
#if os(macOS)
  import AppKit
#else
  import UIKit
#endif

extension Kraken
{
  /// Icons that the system has no symbol for, drawn here and used by name like the symbols are.
  enum DrawnSymbol: String
  {
    /// Strands that are wavy at the top and straight further down.
    case smoothHair = "kraken.hair.smooth"

    func image(size: Double) -> PlatformImage
    {
      let box = CGSize(width: size, height: size)
      let draw =
      { (context: CGContext) in
        context.setLineWidth(size * 0.085)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.addPath(path(size))
        context.strokePath()
      }

      #if os(macOS)
        let image = NSImage(size: box, flipped: true)
        { _ in
          guard let context = NSGraphicsContext.current?.cgContext else { return false }

          draw(context)
          return true
        }
        image.isTemplate = true
        return image
      #else
        return UIGraphicsImageRenderer(size: box).image { draw($0.cgContext) }.withRenderingMode(.alwaysTemplate)
      #endif
    }

    private func path(_ size: Double) -> CGPath
    {
      let path = CGMutablePath()
      switch self
      {
        case .smoothHair:
          for x in [
            0.2,
            0.5,
            0.8,
          ]
          {
            let steps = 96
            for i in 0 ... steps
            {
              let t = Double(i) / Double(steps)
              // the waves die out halfway down
              let wave = sin(t * 2 * .pi * 2.4) * 0.11 * max(1 - t / 0.6, 0)
              let point = CGPoint(x: (x + wave) * size, y: (0.06 + t * 0.88) * size)
              if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
          }
      }
      return path
    }
  }
}
