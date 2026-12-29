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

import CoreGraphics
import CoreText
import Foundation
import ImageIO

/// A picture that a script reads, draws into and saves. Places are in pixels from the top left corner.
public final class Picture
{
  public let width: Int
  public let height: Int
  private let canvas: CGContext

  /// An empty picture filled with a color, or clear without one.
  public init(width: Int,
              height: Int,
              color: SIMD4<Double> = .zero)
  {
    guard width > 0,
          height > 0,
          let space = CGColorSpace(name: CGColorSpace.sRGB),
          let canvas = CGContext(data: nil,
                                 width: width,
                                 height: height,
                                 bitsPerComponent: 8,
                                 bytesPerRow: width * 4,
                                 space: space,
                                 bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { Connection.die("couldn't make a picture of \(width)x\(height)") }

    self.width = width
    self.height = height
    self.canvas = canvas
    canvas.interpolationQuality = .high
    if color.w > 0
    {
      canvas.setFillColor(red: color.x,
                          green: color.y,
                          blue: color.z,
                          alpha: color.w)
      canvas.fill(CGRect(x: 0,
                         y: 0,
                         width: width,
                         height: height))
    }
  }

  /// Reads a picture file.
  public convenience init(_ path: String) throws
  {
    guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
    else { throw KrakenError(operation: "picture", message: "couldn't read \(path)") }

    self.init(width: image.width, height: image.height)
    canvas.draw(image, in: CGRect(x: 0,
                                  y: 0,
                                  width: width,
                                  height: height))
  }

  /// Draws another picture with its top left corner at a place, scaled to a size.
  public func draw(_ picture: Picture,
                   x: Int,
                   y: Int,
                   width: Int,
                   height: Int,
                   opacity: Double = 1)
  {
    guard let image = picture.canvas.makeImage() else { return }

    canvas.saveGState()
    canvas.setAlpha(opacity)
    canvas.draw(image, in: CGRect(x: x,
                                  y: self.height - y - height,
                                  width: width,
                                  height: height))
    canvas.restoreGState()
  }

  /// Writes a line of text with its top left corner at a place, in the system's font.
  public func write(_ text: String,
                    x: Int,
                    y: Int,
                    size: Double,
                    color: SIMD3<Double> = [1, 1, 1])
  {
    guard let font = CTFontCreateUIFontForLanguage(.system, size, nil) else { return }

    let ink = CGColor(srgbRed: color.x,
                      green: color.y,
                      blue: color.z,
                      alpha: 1)
    let words = NSAttributedString(string: text, attributes: [
      NSAttributedString.Key(kCTFontAttributeName as String): font,
      NSAttributedString.Key(kCTForegroundColorAttributeName as String): ink,
    ])
    canvas.textPosition = CGPoint(x: Double(x), y: Double(height - y) - CTFontGetAscent(font))
    CTLineDraw(CTLineCreateWithAttributedString(words), canvas)
  }

  /// The picture without the clear rows and columns around it.
  public func trimmed() -> Picture
  {
    let bytes = pixels
    var left = width
    var right = -1
    var top = height
    var bottom = -1
    for y in 0 ..< height
    {
      for x in 0 ..< width where bytes[(y * width + x) * 4 + 3] > 0
      {
        left = min(left, x)
        right = max(right, x)
        top = min(top, y)
        bottom = max(bottom, y)
      }
    }
    guard right >= left else { return self }

    let trimmed = Picture(width: right - left + 1, height: bottom - top + 1)
    trimmed.draw(self,
                 x: -left,
                 y: -top,
                 width: width,
                 height: height)
    return trimmed
  }

  /// The picture's shape filled with one color.
  public func tinted(_ color: SIMD3<Double>) -> Picture
  {
    let tinted = Picture(width: width, height: height)
    let whole = CGRect(x: 0,
                       y: 0,
                       width: width,
                       height: height)
    tinted.draw(self,
                x: 0,
                y: 0,
                width: width,
                height: height)
    tinted.canvas.setBlendMode(.sourceIn)
    tinted.canvas.setFillColor(red: color.x,
                               green: color.y,
                               blue: color.z,
                               alpha: 1)
    tinted.canvas.fill(whole)
    tinted.canvas.setBlendMode(.normal)
    return tinted
  }

  /// How far two pictures are apart.
  public struct Difference: Sendable
  {
    /// The average step between them over every color channel, from 0 to 255.
    public var average: Double
    /// The largest step of any pixel, from 0 to 255.
    public var largest: Int
    /// The share of the pixels that a viewer could notice, from 0 to 1.
    public var changed: Double
  }

  /// Compares this picture with another of the same size. A pixel counts as changed when any channel moves by more
  /// than the threshold, which leaves out the last bit of noise.
  public func difference(from other: Picture,
                         threshold: Int = 8) throws -> Difference
  {
    try matchSize(of: other)
    let mine = pixels
    let theirs = other.pixels
    var sum = 0
    var largest = 0
    var changed = 0
    for pixel in stride(from: 0,
                        to: width * height * 4,
                        by: 4)
    {
      var step = 0
      for channel in pixel ..< pixel + 3
      {
        let apart = abs(Int(mine[channel]) - Int(theirs[channel]))
        sum += apart
        step = max(step, apart)
      }
      largest = max(largest, step)
      if step > threshold { changed += 1 }
    }
    let count = Double(width * height)
    return Difference(average: Double(sum) / (count * 3),
                      largest: largest,
                      changed: Double(changed) / count)
  }

  /// This picture in dark gray, with every pixel that changed from another picture of the same size lit up in red. The
  /// ones that moved further are brighter.
  public func changes(from other: Picture,
                      threshold: Int = 8) throws -> Picture
  {
    try matchSize(of: other)
    let map = Picture(width: width,
                      height: height,
                      color: [0, 0, 0, 1])
    guard let out = map.canvas.data?.assumingMemoryBound(to: UInt8.self) else { return map }

    let mine = pixels
    let theirs = other.pixels
    for pixel in stride(from: 0,
                        to: width * height * 4,
                        by: 4)
    {
      var step = 0
      var sum = 0
      for channel in pixel ..< pixel + 3
      {
        step = max(step, abs(Int(mine[channel]) - Int(theirs[channel])))
        sum += Int(mine[channel])
      }
      let gray = UInt8(sum / 9)
      out[pixel] = step > threshold ? UInt8(min(128 + step * 2, 255)) : gray
      out[pixel + 1] = step > threshold ? 0 : gray
      out[pixel + 2] = step > threshold ? 0 : gray
    }
    return map
  }

  private func matchSize(of other: Picture) throws
  {
    guard width == other.width, height == other.height
    else
    {
      throw KrakenError(operation: "picture",
                        message: "can't compare \(width)x\(height) with \(other.width)x\(other.height)")
    }
  }

  /// The brightest channel of any pixel, from 0 to 255. A render that failed quietly is black, so this is near 0.
  public var peak: Int
  {
    let bytes = pixels
    var peak: UInt8 = 0
    for pixel in stride(from: 0,
                        to: width * height * 4,
                        by: 4)
    {
      peak = max(peak,
                 bytes[pixel],
                 bytes[pixel + 1],
                 bytes[pixel + 2])
    }
    return Int(peak)
  }

  /// Writes the picture to a PNG file.
  public func save(to path: String) throws
  {
    let url = URL(fileURLWithPath: path)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                            withIntermediateDirectories: true)
    guard let image = canvas.makeImage(),
          let file = CGImageDestinationCreateWithURL(url as CFURL,
                                                     "public.png" as CFString,
                                                     1,
                                                     nil)
    else { throw KrakenError(operation: "picture", message: "couldn't write \(path)") }

    CGImageDestinationAddImage(file, image, nil)
    guard CGImageDestinationFinalize(file)
    else
    {
      throw KrakenError(operation: "picture",
                        message: "couldn't write \(path)")
    }
  }

  /// The red, green, blue and alpha bytes, row by row from the top.
  private var pixels: UnsafeBufferPointer<UInt8>
  {
    let count = width * height * 4
    return UnsafeBufferPointer(start: canvas.data?.assumingMemoryBound(to: UInt8.self), count: count)
  }
}
