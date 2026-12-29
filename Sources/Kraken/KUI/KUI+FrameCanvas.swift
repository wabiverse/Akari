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

import AkariCore
import AkariRender
import CoreGraphics
import Foundation
#if os(macOS)
  import AppKit
#else
  import UIKit
#endif

extension Kraken
{
  /// Shows a rendered frame on an endless checkerboard. Scrolling or pinching zooms at the pointer, dragging moves the
  /// frame, and a double click fits it back into the view.
  final class FrameCanvas: CanvasView
  {
    private let checkers = CALayer()
    private let frameLayer = CALayer()
    private var stamp: Int?

    /// The size the frame zooms by, which stays the same while smaller live pictures stand in for it.
    private var pixels = CGSize(width: 1, height: 1)

    /// Points per pixel of the frame, or nil while it fits the view.
    private var zoom: Double?

    /// How far the middle of the frame lies from the middle of the view.
    private var offset = CGPoint.zero
    private var grabbed: CGPoint?

    private static let margin = 16.0
    private static let square = 12.0

    override init()
    {
      super.init()
      #if os(macOS)
        let host = layer
      #else
        let host: CALayer? = layer
        isMultipleTouchEnabled = true
        addGestureRecognizer(UIPinchGestureRecognizer(target: self, action: #selector(pinched(_:))))
      #endif
      host?.masksToBounds = true
      checkers.anchorPoint = .zero
      checkers.backgroundColor = Self.checkerboard
      frameLayer.contentsGravity = .resize
      frameLayer.minificationFilter = .trilinear
      host?.addSublayer(checkers)
      host?.addSublayer(frameLayer)
    }

    /// Two by two squares that repeat across the whole view.
    private static let checkerboard: CGColor? =
    {
      let size = Int(square * 2)
      guard let context = CGContext(data: nil,
                                    width: size,
                                    height: size,
                                    bitsPerComponent: 8,
                                    bytesPerRow: 0,
                                    space: CGColorSpaceCreateDeviceRGB(),
                                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
      else { return nil }

      context.setFillColor(gray: 0.12, alpha: 1)
      context.fill(CGRect(x: 0,
                          y: 0,
                          width: size,
                          height: size))
      context.setFillColor(gray: 0.155, alpha: 1)
      for corner in [
        0,
        square,
      ]
      {
        context.fill(CGRect(x: corner,
                            y: corner,
                            width: square,
                            height: square))
      }

      guard let tile = context.makeImage() else { return nil }
      #if os(macOS)
        return NSColor(patternImage: NSImage(cgImage: tile, size: NSSize(width: size, height: size))).cgColor
      #else
        return UIColor(patternImage: UIImage(cgImage: tile)).cgColor
      #endif
    }()

    /// Shows a picture of a frame that is `size` pixels large. A new stamp means a new picture.
    func show(_ image: Akari.FinalRender.Image?,
              stamp: Int,
              size: CGSize)
    {
      if size != pixels
      {
        pixels = size
        fit()
      }

      guard stamp != self.stamp else { return }
      self.stamp = stamp
      let picture = image.flatMap(Self.picture)
      Self.still { frameLayer.contents = picture }
      place()
    }

    private static func picture(_ image: Akari.FinalRender.Image) -> CGImage?
    {
      guard let provider = CGDataProvider(data: Data(image.rgba) as CFData),
            let space = CGColorSpace(name: CGColorSpace.sRGB)
      else { return nil }

      return CGImage(width: image.width,
                     height: image.height,
                     bitsPerComponent: 8,
                     bitsPerPixel: 32,
                     bytesPerRow: image.width * 4,
                     space: space,
                     bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                     provider: provider,
                     decode: nil,
                     shouldInterpolate: true,
                     intent: .defaultIntent)
    }

    private static func still(_ change: () -> Void)
    {
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      change()
      CATransaction.commit()
    }

    /// The zoom that shows the whole frame, which never blows up a small one.
    private var fitted: Double
    {
      let width = max(bounds.width - Self.margin * 2, 1)
      let height = max(bounds.height - Self.margin * 2, 1)
      return min(width / max(pixels.width, 1), height / max(pixels.height, 1), 1)
    }

    private func fit()
    {
      zoom = nil
      offset = .zero
      place()
    }

    private func place()
    {
      let scale = zoom ?? fitted
      let size = CGSize(width: pixels.width * scale, height: pixels.height * scale)
      let corner = CGPoint(x: (bounds.midX + offset.x - size.width / 2).rounded(),
                           y: (bounds.midY + offset.y - size.height / 2).rounded())
      Self.still
      {
        frameLayer.isHidden = frameLayer.contents == nil
        frameLayer.frame = CGRect(origin: corner, size: size)

        // Close up, the frame's own pixels should show as squares.
        frameLayer.magnificationFilter = scale >= 3 ? .nearest : .linear

        // The board moves along with the frame, one repeat at most, so it never runs out.
        let period = Self.square * 2
        let start = CGPoint(x: corner.x.truncatingRemainder(dividingBy: period) - period,
                            y: corner.y.truncatingRemainder(dividingBy: period) - period)
        checkers.frame = CGRect(x: start.x,
                                y: start.y,
                                width: bounds.width + period * 3,
                                height: bounds.height + period * 3)
      }
    }

    /// Zooms by `factor` and keeps the pixel under `point` where it is.
    private func zoom(by factor: Double,
                      at point: CGPoint)
    {
      let old = zoom ?? fitted
      let new = min(max(old * factor, fitted / 8), 64)
      guard new != old else { return }

      let reach = CGPoint(x: point.x - bounds.midX, y: point.y - bounds.midY)
      offset = CGPoint(x: reach.x - (reach.x - offset.x) * new / old,
                       y: reach.y - (reach.y - offset.y) * new / old)
      zoom = new
      place()
    }

    override func pointerDown(at point: CGPoint)
    {
      grabbed = CGPoint(x: point.x - offset.x, y: point.y - offset.y)
    }

    override func pointerDragged(to point: CGPoint)
    {
      guard let grabbed else { return }

      // Moving a frame that fits holds on to its size.
      if zoom == nil { zoom = fitted }
      offset = CGPoint(x: point.x - grabbed.x, y: point.y - grabbed.y)
      place()
    }

    override func pointerUp(at _: CGPoint)
    {
      grabbed = nil
    }

    override func pointerCancelled()
    {
      grabbed = nil
    }

    override func pointerDoubleTapped(at _: CGPoint)
    {
      fit()
    }

    #if os(macOS)
      override func layout()
      {
        super.layout()
        place()
      }

      override func scrollWheel(with event: NSEvent)
      {
        // The glide after a trackpad swipe would zoom on past where the fingers stopped.
        guard event.momentumPhase.isEmpty, event.scrollingDeltaY != 0 else { return }
        let step = event.hasPreciseScrollingDeltas ? 0.006 : 0.12
        zoom(by: exp(event.scrollingDeltaY * step),
             at: convert(event.locationInWindow, from: nil))
      }

      override func magnify(with event: NSEvent)
      {
        zoom(by: max(1 + event.magnification, 0.1),
             at: convert(event.locationInWindow, from: nil))
      }

      override func otherMouseDown(with event: NSEvent)
      {
        pointerDown(at: convert(event.locationInWindow, from: nil))
      }

      override func otherMouseDragged(with event: NSEvent)
      {
        pointerDragged(to: convert(event.locationInWindow, from: nil))
      }

      override func otherMouseUp(with event: NSEvent)
      {
        pointerUp(at: convert(event.locationInWindow, from: nil))
      }
    #else
      override func layoutSubviews()
      {
        super.layoutSubviews()
        place()
      }

      @objc private func pinched(_ pinch: UIPinchGestureRecognizer)
      {
        zoom(by: pinch.scale, at: pinch.location(in: self))
        pinch.scale = 1
      }
    #endif
  }
}
