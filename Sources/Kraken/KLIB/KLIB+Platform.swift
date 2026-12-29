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
import Nanocolor
import SwiftCrossUI
#if os(macOS)
  import AppKit
#else
  import UIKit
#endif

// The native types Kraken draws its custom views with, so one drawing body serves AppKit and UIKit.
#if os(macOS)
  typealias PlatformView = NSView
  typealias PlatformColor = NSColor
  typealias PlatformFont = NSFont
  typealias PlatformBezierPath = NSBezierPath
#else
  typealias PlatformView = UIView
  typealias PlatformColor = UIColor
  typealias PlatformFont = UIFont
  typealias PlatformBezierPath = UIBezierPath
#endif

extension Kraken.Lib
{
  /// How Kraken is held and pointed at, which picks the workspace layout and the control sizes.
  enum FormFactor
  {
    /// A mouse or trackpad, with a keyboard close by.
    case desktop
    /// Fingers on glass.
    case touch

    static let current: FormFactor =
    {
      #if os(macOS)
        .desktop
      #else
        .touch
      #endif
    }()

    static var isTouch: Bool
    {
      current == .touch
    }

    /// The smallest side that a control a finger has to hit should have.
    static var hitTarget: Double
    {
      isTouch ? 44 : 22
    }
  }
}

extension PlatformView
{
  /// Asks the view to draw again.
  func invalidate()
  {
    #if os(macOS)
      needsDisplay = true
    #else
      setNeedsDisplay()
    #endif
  }

  /// The context the view is drawing into, inside `draw(_:)`.
  var drawingContext: CGContext?
  {
    #if os(macOS)
      NSGraphicsContext.current?.cgContext
    #else
      UIGraphicsGetCurrentContext()
    #endif
  }

  /// Runs `draw` with the graphics state saved, so a clip or transform inside it stays inside it.
  func withSavedState(_ draw: () -> Void)
  {
    drawingContext?.saveGState()
    draw()
    drawingContext?.restoreGState()
  }
}

extension Path
{
  /// The path for core graphics in a top down view, so a native view draws the same shape that a SwiftCrossUI view
  /// does.
  var cgPath: CGPath
  {
    Self.build(actions)
  }

  private static func point(_ p: SIMD2<Double>) -> CGPoint
  {
    CGPoint(x: p.x, y: p.y)
  }

  private static func build(_ actions: [Action]) -> CGMutablePath
  {
    var path = CGMutablePath()
    for action in actions
    {
      switch action
      {
        case let .moveTo(p):
          path.move(to: point(p))
        case let .lineTo(p):
          path.addLine(to: point(p))
        case let .quadCurve(control, end):
          path.addQuadCurve(to: point(end), control: point(control))
        case let .cubicCurve(control1, control2, end):
          path.addCurve(to: point(end),
                        control1: point(control1),
                        control2: point(control2))
        case let .rectangle(r):
          path.addRect(CGRect(x: r.x,
                              y: r.y,
                              width: r.width,
                              height: r.height))
        case let .circle(center, radius):
          path.addEllipse(in: CGRect(x: center.x - radius,
                                     y: center.y - radius,
                                     width: radius * 2,
                                     height: radius * 2))
        case let .arc(center,
                      radius,
                      start,
                      end,
                      clockwise):
          // Core graphics turns the other way in a top down view, as UIBezierPath does for its own arcs.
          path.addArc(center: point(center),
                      radius: radius,
                      startAngle: start,
                      endAngle: end,
                      clockwise: !clockwise)
        case let .transform(t):
          var matrix = CGAffineTransform(a: t.linearTransform.x,
                                         b: t.linearTransform.z,
                                         c: t.linearTransform.y,
                                         d: t.linearTransform.w,
                                         tx: t.translation.x,
                                         ty: t.translation.y)
          if let moved = path.mutableCopy(using: &matrix) { path = moved }
        case let .subpath(inner):
          path.addPath(build(inner))
        case .closeSubpath:
          path.closeSubpath()
      }
    }

    return path
  }
}

extension Color
{
  #if os(macOS)
    /// The color spaces a color is given in and drawn from. The AppKit backend makes its colors in gamma 1.8, where a
    /// dark gray comes out lighter than the same gray in AppKit.
    private nonisolated(unsafe) static let spaces: (srgb: OpaquePointer, gamma18: OpaquePointer)? =
    {
      initColorSpaceLibrary()
      guard let srgb = namedColorSpace("srgb_rec709_scene"),
            let gamma18 = namedColorSpace("g18_rec709_scene")
      else { return nil }

      return (srgb, gamma18)
    }()
  #endif

  /// A gray that draws the same as `NSColor(white:)` does.
  init(srgbWhite white: Double,
       opacity: Double = 1)
  {
    self.init(srgbRed: white,
              green: white,
              blue: white,
              opacity: opacity)
  }

  /// A color that draws the same as `NSColor(srgbRed:green:blue:alpha:)` does.
  init(srgbRed red: Double,
       green: Double,
       blue: Double,
       opacity: Double = 1)
  {
    #if os(macOS)
      if let spaces = Self.spaces
      {
        let rgb = transformColor(to: spaces.gamma18,
                                 from: spaces.srgb,
                                 RGB(r: Float(red),
                                     g: Float(green),
                                     b: Float(blue)))
        self.init(red: Double(rgb.r),
                  green: Double(rgb.g),
                  blue: Double(rgb.b),
                  opacity: opacity)
        return
      }
    #endif
    self.init(red: red,
              green: green,
              blue: blue,
              opacity: opacity)
  }
}

#if !os(macOS)
  // UIKit spellings of the AppKit drawing calls that the shared views use.

  extension UIBezierPath
  {
    convenience init(roundedRect rect: CGRect,
                     xRadius: CGFloat,
                     yRadius _: CGFloat)
    {
      self.init(roundedRect: rect, cornerRadius: xRadius)
    }

    func line(to point: CGPoint)
    {
      addLine(to: point)
    }

    func curve(to point: CGPoint,
               controlPoint1: CGPoint,
               controlPoint2: CGPoint)
    {
      addCurve(to: point,
               controlPoint1: controlPoint1,
               controlPoint2: controlPoint2)
    }

    /// Angles are in degrees, sweeping the way AppKit does in a flipped view.
    func appendArc(withCenter center: CGPoint,
                   radius: CGFloat,
                   startAngle: CGFloat,
                   endAngle: CGFloat,
                   clockwise: Bool = false)
    {
      addArc(withCenter: center,
             radius: radius,
             startAngle: startAngle * .pi / 180,
             endAngle: endAngle * .pi / 180,
             clockwise: !clockwise)
    }
  }

  extension UIColor
  {
    /// The color mixed toward white by `level`, from 0 to 1.
    func highlight(withLevel level: CGFloat) -> UIColor?
    {
      var r: CGFloat = 0
      var g: CGFloat = 0
      var b: CGFloat = 0
      var a: CGFloat = 0
      guard getRed(&r,
                   green: &g,
                   blue: &b,
                   alpha: &a) else { return nil }
      return UIColor(red: r + (1 - r) * level,
                     green: g + (1 - g) * level,
                     blue: b + (1 - b) * level,
                     alpha: a)
    }

    convenience init(srgbRed red: CGFloat,
                     green: CGFloat,
                     blue: CGFloat,
                     alpha: CGFloat)
    {
      self.init(red: red,
                green: green,
                blue: blue,
                alpha: alpha)
    }
  }

  extension CGRect
  {
    /// Fills the rectangle with the current fill color.
    func fill()
    {
      UIRectFill(self)
    }
  }
#endif
