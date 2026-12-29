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

import AppKit
import ScreenCaptureKit

/// What a window shows, taken even while other windows cover it.
struct Picture
{
  private let pixels: NSBitmapImageRep
  private let scale: CGFloat

  /// Takes a picture of a process's window with a title, or of its largest window.
  init(of process: Int32,
       titled title: String? = nil) throws
  {
    _ = NSApplication.shared

    // the system can lose a request while other tests ask too, so one that takes long is asked again
    var taken = Taken()
    for _ in 0 ..< 6 where taken.image == nil
    {
      taken = Self.ask(process, title)
    }
    guard let image = taken.image
    else { throw Failure("the window can't be pictured, \(taken.problem ?? "the system never answered")") }

    pixels = NSBitmapImageRep(cgImage: image)
    scale = taken.scale
  }

  /// Saves the picture as a png.
  func write(to file: URL) throws
  {
    try pixels.representation(using: .png, properties: [:])?.write(to: file)
  }

  /// How far apart this picture and another are within a circle, as the mean difference of a color from 0 to 1.
  func difference(from other: Picture,
                  around center: CGPoint,
                  radius: CGFloat) -> Double
  {
    var sum = 0.0
    var count = 0.0
    for y in stride(from: -radius,
                    through: radius,
                    by: 3)
    {
      for x in stride(from: -radius,
                      through: radius,
                      by: 3) where hypot(x, y) <= radius
      {
        let point = CGPoint(x: center.x + x, y: center.y + y)
        guard let mine = color(point), let theirs = other.color(point) else { continue }

        sum += abs(mine - theirs).sum() / 3
        count += 1
      }
    }
    return count > 0 ? sum / count : 0
  }

  /// How far apart the darkest and the brightest green are within a square, which is what makes words readable.
  func contrast(around center: CGPoint,
                radius: CGFloat) -> Double
  {
    var greens: [Double] = []
    for y in stride(from: -radius,
                    through: radius,
                    by: 0.5)
    {
      for x in stride(from: -radius,
                      through: radius,
                      by: 0.5)
      {
        if let color = color(CGPoint(x: center.x + x, y: center.y + y)) { greens.append(color.y) }
      }
    }
    return (greens.max() ?? 0) - (greens.min() ?? 0)
  }

  private func color(_ point: CGPoint) -> SIMD3<Double>?
  {
    guard let color = pixels.colorAt(x: Int(point.x * scale), y: Int(point.y * scale)) else { return nil }

    return SIMD3(color.redComponent, color.greenComponent, color.blueComponent)
  }

  private func abs(_ color: SIMD3<Double>) -> SIMD3<Double>
  {
    color.replacing(with: -color, where: color .< 0)
  }

  private static func ask(_ process: Int32,
                          _ title: String?) -> Taken
  {
    let taken = Taken()
    let done = DispatchSemaphore(value: 0)
    Task
    {
      do { (taken.image, taken.scale) = try await capture(process, title) }
      catch { taken.problem = "\(error)" }
      done.signal()
    }
    // a task that is left behind keeps what it was given, so the test never sees it change
    guard done.wait(timeout: .now() + 5) == .success else { return Taken() }

    if taken.image == nil { Thread.sleep(forTimeInterval: 0.5) }
    return taken
  }

  private static func capture(_ process: Int32,
                              _ title: String?) async throws -> (CGImage, CGFloat)
  {
    let windows = try await SCShareableContent.excludingDesktopWindows(false,
                                                                       onScreenWindowsOnly: false).windows
    let mine = windows.filter { $0.owningApplication?.processID == process && (title == nil || $0.title == title) }
    guard let window = mine.max(by: { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height })
    else { throw Failure("no window") }

    // a window is never enlarged to fill its picture, so the picture takes the scale of the window's screen
    let filter = SCContentFilter(desktopIndependentWindow: window)
    let scale = CGFloat(filter.pointPixelScale)
    let shape = SCStreamConfiguration()
    shape.width = Int(window.frame.width * scale)
    shape.height = Int(window.frame.height * scale)
    shape.showsCursor = false

    // a window that belongs to another one would be shrunk to fit them both
    shape.includeChildWindows = false
    let image = try await SCScreenshotManager.captureImage(contentFilter: filter,
                                                           configuration: shape)
    return (image, scale)
  }

  /// Holds the image between the task that takes it and the test that waits.
  private final class Taken: @unchecked Sendable
  {
    var image: CGImage?
    var scale: CGFloat = 1
    var problem: String?
  }
}
