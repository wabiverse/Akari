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
  import AkariGame
  import AppKit

  extension Kraken
  {
    /// The icons of a controller's buttons and sticks, as they are printed on the one that is connected.
    @MainActor
    enum PadIcon
    {
      /// One icon as it was drawn before, since the hints are drawn again and again.
      private struct Drawn: Hashable
      {
        var symbol: String
        var size: CGFloat
        var color: NSColor
      }

      private static var drawn: [Drawn: NSImage] = [:]

      /// Returns the icon of a button by the name a script reads it with, like PadSouth, or nil for any other key. PadLS
      /// and PadRS are the sticks when they are tilted, and PadL3 and PadR3 when they are pressed in.
      static func image(_ key: String,
                        _ family: Game.Pad.Family,
                        size: CGFloat,
                        color: NSColor) -> NSImage?
      {
        guard let symbol = symbol(key, family) else { return nil }

        let icon = Drawn(symbol: symbol,
                         size: size,
                         color: color)
        if let image = drawn[icon] { return image }

        let look = NSImage.SymbolConfiguration(pointSize: size, weight: .regular)
        guard let shape = NSImage(systemSymbolName: symbol,
                                  accessibilityDescription: key)?.withSymbolConfiguration(look)
        else { return nil }

        // The letter is cut out of the shape, so the color only lands around it.
        let image = NSImage(size: shape.size,
                            flipped: false)
        { rect in
          shape.draw(in: rect)
          color.set()
          rect.fill(using: .sourceAtop)
          return true
        }
        drawn[icon] = image
        return image
      }

      private static func symbol(_ key: String,
                                 _ family: Game.Pad.Family) -> String?
      {
        switch key
        {
          case "PadSouth":
            pick(family,
                 xbox: "a.circle.fill",
                 playstation: "xmark.circle.fill",
                 nintendo: "b.circle.fill")
          case "PadEast":
            pick(family,
                 xbox: "b.circle.fill",
                 playstation: "circle.circle.fill",
                 nintendo: "a.circle.fill")
          case "PadWest":
            pick(family,
                 xbox: "x.circle.fill",
                 playstation: "square.circle.fill",
                 nintendo: "y.circle.fill")
          case "PadNorth":
            pick(family,
                 xbox: "y.circle.fill",
                 playstation: "triangle.circle.fill",
                 nintendo: "x.circle.fill")
          case "PadL1":
            pick(family,
                 xbox: "lb.button.roundedbottom.horizontal.fill",
                 playstation: "l1.button.roundedbottom.horizontal.fill",
                 nintendo: "l.button.roundedbottom.horizontal.fill")
          case "PadR1":
            pick(family,
                 xbox: "rb.button.roundedbottom.horizontal.fill",
                 playstation: "r1.button.roundedbottom.horizontal.fill",
                 nintendo: "r.button.roundedbottom.horizontal.fill")
          case "PadL2":
            pick(family,
                 xbox: "lt.button.roundedtop.horizontal.fill",
                 playstation: "l2.button.roundedtop.horizontal.fill",
                 nintendo: "zl.button.roundedtop.horizontal.fill")
          case "PadR2":
            pick(family,
                 xbox: "rt.button.roundedtop.horizontal.fill",
                 playstation: "r2.button.roundedtop.horizontal.fill",
                 nintendo: "zr.button.roundedtop.horizontal.fill")
          case "PadMenu":
            pick(family,
                 xbox: "line.3.horizontal.circle.fill",
                 playstation: "line.3.horizontal.circle.fill",
                 nintendo: "plus.circle.fill")
          case "PadOptions":
            pick(family,
                 xbox: "rectangle.fill.on.rectangle.fill.circle.fill",
                 playstation: "rectangle.fill.on.rectangle.fill.circle.fill",
                 nintendo: "minus.circle.fill")
          case "PadLS":
            "l.joystick.fill"
          case "PadRS":
            "r.joystick.fill"
          case "PadL3":
            "l.joystick.press.down.fill"
          case "PadR3":
            "r.joystick.press.down.fill"
          case "PadUp":
            "dpad.up.filled"
          case "PadDown":
            "dpad.down.filled"
          case "PadLeft":
            "dpad.left.filled"
          case "PadRight":
            "dpad.right.filled"
          case "PadHome":
            "house.circle.fill"
          default:
            nil
        }
      }

      private static func pick(_ family: Game.Pad.Family,
                               xbox: String,
                               playstation: String,
                               nintendo: String) -> String
      {
        switch family
        {
          case .xbox: xbox
          case .playstation: playstation
          case .nintendo: nintendo
        }
      }
    }
  }
#endif
