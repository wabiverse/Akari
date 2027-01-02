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
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

extension Kraken
{
  /// A picture held in memory, where it can be looked at and painted on.
  @MainActor
  final class Picture
  {
    /// Red, green, blue and alpha as they are in the file, with the color not yet multiplied by the alpha.
    typealias Texel = SIMD4<UInt8>

    let file: URL
    let width: Int
    let height: Int
    /// The rows from the top down.
    nonisolated(unsafe) let texels: UnsafeMutableBufferPointer<Texel>
    /// Whether the file holds no more than the texels do, so that saving them loses nothing.
    let isPaintable: Bool
    /// Whether the texels changed since they were read or saved.
    var isEdited = false
    private var shown: CGImage?

    /// All of the picture.
    var area: PaintStroke.Area
    {
      PaintStroke.Area(x: 0,
                       y: 0,
                       width: width,
                       height: height)
    }

    private init(file: URL,
                 width: Int,
                 height: Int,
                 isPaintable: Bool)
    {
      self.file = file
      self.width = width
      self.height = height
      self.isPaintable = isPaintable
      texels = .allocate(capacity: width * height)
      texels.initialize(repeating: Texel(repeating: 0))
    }

    deinit
    {
      texels.deallocate()
    }

    /// Reads a picture, or returns nil when the file is none.
    static func read(_ file: URL) -> Picture?
    {
      guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
            let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }

      let isPlain = image.bitsPerComponent <= 8
        && [
          "png",
          "jpg",
          "jpeg",
        ].contains(file.pathExtension.lowercased())
      let picture = Picture(file: file,
                            width: image.width,
                            height: image.height,
                            isPaintable: isPlain)
      picture.fill(from: image)
      return picture
    }

    /// Makes a picture of one color, which has no file until it's saved.
    static func plain(_ color: Texel,
                      width: Int,
                      height: Int,
                      file: URL) -> Picture
    {
      let picture = Picture(file: file,
                            width: width,
                            height: height,
                            isPaintable: true)
      picture.texels.update(repeating: color)
      picture.isEdited = true
      return picture
    }

    /// Draws an image into the texels, and takes the alpha back out of its colors.
    private func fill(from image: CGImage)
    {
      let space = image.colorSpace?.model == .rgb ? image.colorSpace : CGColorSpace(name: CGColorSpace.sRGB)
      guard let space,
            let context = CGContext(data: texels.baseAddress,
                                    width: width,
                                    height: height,
                                    bitsPerComponent: 8,
                                    bytesPerRow: width * 4,
                                    space: space,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }

      context.setBlendMode(.copy)
      context.draw(image, in: CGRect(x: 0,
                                     y: 0,
                                     width: width,
                                     height: height))

      for i in texels.indices where texels[i].w > 0 && texels[i].w < 255
      {
        let texel = SIMD4<Float>(texels[i])
        let color = (texel * (255 / texel.w)).rounded(.toNearestOrAwayFromZero)
        let held = color.clamped(lowerBound: .zero, upperBound: SIMD4(repeating: 255))
        texels[i] = Texel(SIMD4(held.x,
                                held.y,
                                held.z,
                                texel.w))
      }
    }

    /// The picture to draw, which is made again after the texels change.
    var image: CGImage?
    {
      if let shown { return shown }

      let bytes = UnsafeRawBufferPointer(texels)
      guard let data = CFDataCreate(nil, bytes.bindMemory(to: UInt8.self).baseAddress, bytes.count),
            let provider = CGDataProvider(data: data),
            let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }

      shown = CGImage(width: width,
                      height: height,
                      bitsPerComponent: 8,
                      bitsPerPixel: 32,
                      bytesPerRow: width * 4,
                      space: space,
                      bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
                      provider: provider,
                      decode: nil,
                      shouldInterpolate: false,
                      intent: .defaultIntent)
      return shown
    }

    /// Has the picture drawn again after its texels changed.
    func changed()
    {
      isEdited = true
      shown = nil
    }

    /// Writes the picture to its file, as the kind of file it is.
    @discardableResult
    func save() -> Bool
    {
      let isPhoto = [
        "jpg",
        "jpeg",
      ].contains(file.pathExtension.lowercased())
      let type = isPhoto ? UTType.jpeg : .png
      try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(),
                                               withIntermediateDirectories: true)

      guard let image,
            let out = CGImageDestinationCreateWithURL(file as CFURL,
                                                      type.identifier as CFString,
                                                      1,
                                                      nil) else { return false }

      CGImageDestinationAddImage(out, image, [kCGImageDestinationLossyCompressionQuality: 0.95] as CFDictionary)
      guard CGImageDestinationFinalize(out) else { return false }

      isEdited = false
      return true
    }

    /// The mean of the texels around a place, which goes from 0 to 1 with v up, or nil off the picture.
    func sample(_ place: SIMD2<Float>,
                size: Int = 1) -> SIMD4<Float>?
    {
      let x = Int((place.x * Float(width)).rounded(.down))
      let y = Int(((1 - place.y) * Float(height)).rounded(.down))
      guard x >= 0, y >= 0, x < width, y < height else { return nil }

      let half = size / 2
      var sum = SIMD4<Float>.zero
      var count: Float = 0
      for row in max(y - half, 0) ... min(y - half + size - 1, height - 1)
      {
        for column in max(x - half, 0) ... min(x - half + size - 1, width - 1)
        {
          sum += SIMD4<Float>(texels[row * width + column])
          count += 1
        }
      }
      return sum / (count * 255)
    }
  }
}
