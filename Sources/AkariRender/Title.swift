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
import Foundation
import HdAkari
import HydraKit
#if canImport(CoreText)
  import CoreGraphics
  import CoreText
  import ImageIO
#endif

public extension Akari
{
  /// Words, a picture or a flat color laid over the camera's finished frame. It is never part of the 3d scene, so
  /// nothing lights it, blurs it or stands in front of it.
  struct Title: Equatable, Sendable
  {
    public enum Kind: String, CaseIterable, Sendable
    {
      case text = "Text"
      case image = "Image"
      case color = "Color"
    }

    public enum Weight: String, CaseIterable, CustomStringConvertible, Sendable
    {
      case light = "Light"
      case regular = "Regular"
      case medium = "Medium"
      case bold = "Bold"

      public var description: String
      {
        rawValue
      }
    }

    public var kind = Kind.text
    public var text = ""
    /// The font's family, or empty for the system's own font.
    public var font = ""
    public var weight = Weight.regular
    /// How tall capitals or the picture are, as a share of the frame's height.
    public var size: Float = 0.08
    /// The extra room between letters, as a share of the letters' height.
    public var tracking: Float = 0
    /// Where its middle sits in the frame, from 0 at the left and the bottom to 1 at the right and the top.
    public var place = SIMD2<Float>(0.5, 0.5)
    public var color = SIMD3<Float>(1, 1, 1)
    public var opacity: Float = 1
    /// The picture's file on this machine, or empty for none.
    public var image = ""

    public init()
    {}
  }
}

// MARK: reading

public extension Akari.Title
{
  /// The group that holds a stage's titles. Later ones are drawn over the ones before them.
  static let home = "/Render/Titles"

  /// The titles a stage shows at a time, without the ones that can't be seen.
  static func read(_ stage: UsdStage,
                   at time: Double) -> [Self]
  {
    let home = stage.GetPrimAtPath(Sdf.Path(home))
    guard home.IsValid() else { return [] }

    // this runs on every frame, so a title that is faded out costs one value instead of all of them
    return IteratorSequence(home.GetChildren()).compactMap
    { prim in
      guard (prim.at(time).akari.title.opacity ?? 1) > 0 else { return nil }

      return Self(prim, at: time)
    }
  }

  /// The title a prim holds, or nil when it holds none.
  init?(_ prim: UsdPrim,
        at time: Double)
  {
    let values = prim.at(time).akari.title
    let named: Tf.Token? = values.kind
    guard let named, let kind = Kind(rawValue: named.string) else { return nil }

    self.init()
    let weight: Tf.Token? = values.weight
    self.kind = kind
    self.weight = weight.flatMap { Weight(rawValue: $0.string) } ?? self.weight
    text = values.text ?? text
    font = values.font ?? font
    size = values.size ?? size
    tracking = values.tracking ?? tracking
    place = SIMD2(values.x ?? place.x, values.y ?? place.y)
    opacity = min(max(values.opacity ?? opacity, 0), 1)

    if let tint: Pixar.GfVec3f = values.color
    {
      color = SIMD3(tint[0], tint[1], tint[2])
    }

    var file = Pixar.SdfAssetPath()
    if let attribute = prim.attribute(named: Tf.Token("akari:title:image")),
       attribute.Get(&file, Pixar.UsdTimeCode(time))
    {
      #if compiler(>=6.4)
        let found = String(file.GetResolvedPathConsuming())
        let authored = String(file.GetAssetPathConsuming())
      #else
        let found = String(file.GetResolvedPath())
        let authored = String(file.GetAssetPath())
      #endif
      image = found.isEmpty ? authored : found
    }
  }
}

// MARK: drawing

#if canImport(CoreText)
  public extension Akari.Title
  {
    /// Draws titles into the part of a drawing that shows the camera's frame, with y going up. A color covers all of
    /// `surroundings`, so a card in a viewport reaches past the frame to the edges of the view.
    static func draw(_ titles: [Self],
                     in context: CGContext,
                     frame: CGRect,
                     surroundings: CGRect? = nil)
    {
      for title in titles
      {
        context.saveGState()
        if title.kind != .color { context.clip(to: frame) }
        title.draw(in: context,
                   frame: frame,
                   surroundings: surroundings ?? frame)
        context.restoreGState()
      }
    }

    private func draw(in context: CGContext,
                      frame: CGRect,
                      surroundings: CGRect)
    {
      switch kind
      {
        case .color:
          context.setFillColor(ink)
          context.fill(surroundings)
        case .image:
          drawImage(in: context, frame: frame)
        case .text:
          drawText(in: context, frame: frame)
      }
    }

    private var ink: CGColor
    {
      CGColor(srgbRed: Double(color.x),
              green: Double(color.y),
              blue: Double(color.z),
              alpha: Double(opacity))
    }

    private func middle(of frame: CGRect) -> CGPoint
    {
      CGPoint(x: frame.minX + frame.width * Double(place.x),
              y: frame.minY + frame.height * Double(place.y))
    }

    private func drawImage(in context: CGContext,
                           frame: CGRect)
    {
      guard let picture = Pictures.shared.picture(at: image) else { return }

      let height = frame.height * Double(size)
      let width = height * Double(picture.width) / Double(max(picture.height, 1))
      let middle = middle(of: frame)

      context.saveGState()
      context.interpolationQuality = .high
      context.setAlpha(Double(opacity))
      context.draw(picture,
                   in: CGRect(x: middle.x - width / 2,
                              y: middle.y - height / 2,
                              width: width,
                              height: height))
      context.restoreGState()
    }

    private func drawText(in context: CGContext,
                          frame: CGRect)
    {
      let capitals = frame.height * Double(size)
      guard capitals > 0 else { return }

      let font = typeface(capitals: capitals)
      let lines = text.components(separatedBy: "\n").compactMap { line($0, font, capitals: capitals) }
      let step = capitals * 1.75
      let middle = middle(of: frame)
      let top = middle.y - capitals / 2 + step * Double(lines.count - 1) / 2

      context.saveGState()
      context.textMatrix = .identity
      for (row, line) in lines.enumerated()
      {
        // the ink is centered, not the room the font leaves around it
        let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        context.textPosition = CGPoint(x: middle.x - ink.midX,
                                       y: top - step * Double(row))
        CTLineDraw(line, context)
      }
      context.restoreGState()
    }

    private func line(_ words: String,
                      _ font: CTFont,
                      capitals: Double) -> CTLine?
    {
      // tracking keeps the font's own kerning
      let attributes: [CFString: Any] = [
        kCTFontAttributeName: font,
        kCTForegroundColorAttributeName: ink,
        kCTTrackingAttributeName: capitals * Double(tracking),
      ]
      return CFAttributedStringCreate(nil, words as CFString, attributes as CFDictionary)
        .map(CTLineCreateWithAttributedString)
    }

    /// The font at the size that makes its capitals as tall as asked.
    private func typeface(capitals: Double) -> CTFont
    {
      let shade = switch weight
      {
        case .light: -0.4
        case .regular: 0.0
        case .medium: 0.23
        case .bold: 0.4
      }

      let base: CTFontDescriptor = if font.isEmpty,
                                      let system = CTFontCreateUIFontForLanguage(.system, 100, nil)
      {
        CTFontCopyFontDescriptor(system)
      }
      else
      {
        CTFontDescriptorCreateWithAttributes([kCTFontFamilyNameAttribute: font] as CFDictionary)
      }

      let traits: [CFString: Any] = [kCTFontTraitsAttribute: [kCTFontWeightTrait: shade]]
      let descriptor = CTFontDescriptorCreateCopyWithAttributes(base, traits as CFDictionary)
      let sample = CTFontCreateWithFontDescriptor(descriptor, 100, nil)
      let size = 100 * capitals / max(CTFontGetCapHeight(sample), 1)
      return CTFontCreateWithFontDescriptor(descriptor, size, nil)
    }
  }

  // MARK: pictures

  private extension Akari.Title
  {
    /// The pictures that titles show, read from disk once.
    final class Pictures: @unchecked Sendable
    {
      static let shared = Pictures()

      private let lock = NSLock()
      private var pictures: [String: CGImage] = [:]

      func picture(at file: String) -> CGImage?
      {
        guard !file.isEmpty else { return nil }

        return lock.withLock
        {
          if let known = pictures[file] { return known }

          guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: file) as CFURL, nil),
                let picture = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }

          pictures[file] = picture
          return picture
        }
      }
    }
  }

  // MARK: final frames

  extension Akari.FinalRender.Frame
  {
    /// The frame with titles laid over it. Its scene light stays as it was, since a title is no part of the scene.
    func adding(_ titles: [Akari.Title]) -> Self
    {
      guard !titles.isEmpty else { return self }

      var over = [UInt8](repeating: 0, count: width * height * 4)
      let isDrawn = over.withUnsafeMutableBytes
      { bytes -> Bool in
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: bytes.baseAddress,
                                      width: width,
                                      height: height,
                                      bitsPerComponent: 8,
                                      bytesPerRow: width * 4,
                                      space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return false }

        Akari.Title.draw(titles,
                         in: context,
                         frame: CGRect(x: 0,
                                       y: 0,
                                       width: width,
                                       height: height))
        return true
      }
      guard isDrawn else { return self }

      var pixels = display.rgba
      var deep = wide
      for pixel in stride(from: 0,
                          to: pixels.count,
                          by: 4) where over[pixel + 3] > 0
      {
        let through = 1 - Float(over[pixel + 3]) / 255
        for channel in pixel ..< pixel + 3
        {
          let added = Float(over[channel])
          pixels[channel] = UInt8(min(Float(pixels[channel]) * through + added, 255).rounded())
          if let value = deep?[channel]
          {
            deep?[channel] = UInt16(min(Float(value) * through + added * 257, 65535).rounded())
          }
        }
      }

      let image = Akari.FinalRender.Image(width: width,
                                          height: height,
                                          rgba: pixels)
      return Self(display: image,
                  wide: deep,
                  linear: linear)
    }
  }
#endif
