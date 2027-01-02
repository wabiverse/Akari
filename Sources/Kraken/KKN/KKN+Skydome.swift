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
import CxxStdlib
import Foundation
import HdAkari
import HydraKit
import protocol SwiftCrossUI.ObservableObject
import class SwiftCrossUI.Published
#if os(macOS)
  import AppKit
#else
  import UIKit
#endif

extension Kraken
{
  /// A sky that ships with the app, for the material preview to light the scene with.
  struct Skydome: Hashable
  {
    var name: String
    var file: String

    static let all: [Skydome] =
    {
      guard let folder = Bundle.akariResource("Skydomes", in: "Akari_Kraken") else { return [] }

      let files = (try? FileManager.default.contentsOfDirectory(at: folder,
                                                                includingPropertiesForKeys: nil)) ?? []
      return files.filter { $0.pathExtension == "exr" }
        .map { Skydome(name: $0.deletingPathExtension().lastPathComponent, file: $0.path) }
        .sorted { $0.name < $1.name }
    }()

    /// The sky a new window starts with.
    static let first = all.first { $0.name == "Forest" } ?? all.first
  }

  /// Pictures of a mirror ball under each sky. They are made off the main thread the first time the picker opens.
  @MainActor
  final class SkydomeBalls: ObservableObject
  {
    static let shared = SkydomeBalls()

    @Published private(set) var pictures: [String: CGImage] = [:]

    private init()
    {
      for sky in Skydome.all
      {
        DispatchQueue.global(qos: .userInitiated).async
        {
          guard let picture = Self.ball(under: sky.file) else { return }

          DispatchQueue.main.async { self.pictures[sky.name] = picture }
        }
      }
    }

    private nonisolated static let side = 128

    private nonisolated static func ball(under file: String) -> CGImage?
    {
      var progress: Float = 0
      guard let image = Pixar.HdAkariLoadDomeImage(std.string(file),
                                                   Int32(Pixar.HdAkariDomeSmallWidth),
                                                   Pixar.HdAkariDomeSunThreshold,
                                                   &progress)
      else { return nil }

      defer { Pixar.HdAkariFreeDomeImage(image) }
      let width = Int(Pixar.HdAkariDomeImageWidth(image))
      let height = Int(Pixar.HdAkariDomeImageHeight(image))
      guard let pixels = Pixar.HdAkariDomeImagePixels(image), width > 0, height > 0 else { return nil }

      var texels = [SIMD4<UInt8>](repeating: .zero, count: side * side)
      for y in 0 ..< side
      {
        for x in 0 ..< side
        {
          let (across, cover) = place(x, y)
          guard cover > 0 else { continue }

          let at = spot(mirrored(across), width, height)
          let p = pixels + at * 4
          let light = SIMD3(Float(Float16(bitPattern: p[0])),
                            Float(Float16(bitPattern: p[1])),
                            Float(Float16(bitPattern: p[2])))
          texels[y * side + x] = SIMD4<UInt8>(SIMD4(screen(light), 1) * cover * 255)
        }
      }
      return picture(of: &texels)
    }

    /// Where a texel is on the ball, from -1 to 1 both ways, and how much of it the ball covers.
    private nonisolated static func place(_ x: Int,
                                          _ y: Int) -> (across: SIMD2<Float>, cover: Float)
    {
      let radius = Float(side) / 2
      let middle = SIMD2(Float(x), Float(y)) + 0.5
      let across = middle / radius - 1
      let inside = (1 - Akari.Math.length(across)) * radius
      return (across, min(max(inside, 0), 1))
    }

    /// What the ball mirrors at a place on it. It is seen straight on, so this is the view turned around its surface.
    private nonisolated static func mirrored(_ across: SIMD2<Float>) -> SIMD3<Float>
    {
      let depth = max(1 - Akari.Math.dot(across, across), 0).squareRoot()
      let normal = SIMD3(across.x, -across.y, depth)
      return 2 * depth * normal - SIMD3<Float>(0, 0, 1)
    }

    /// The texel of the sky in a direction.
    private nonisolated static func spot(_ direction: SIMD3<Float>,
                                         _ width: Int,
                                         _ height: Int) -> Int
    {
      let turn = (atan2(direction.z, direction.x) + .pi / 2) / (2 * .pi)
      let across = turn - turn.rounded(.down)
      let down = acos(min(max(direction.y, -1), 1)) / .pi

      let column = min(Int(across * Float(width)), width - 1)
      let row = min(Int(down * Float(height)), height - 1)
      return row * width + column
    }

    private nonisolated static func picture(of texels: inout [SIMD4<UInt8>]) -> CGImage?
    {
      texels.withUnsafeMutableBytes
      { raw in
        CGContext(data: raw.baseAddress,
                  width: side,
                  height: side,
                  bitsPerComponent: 8,
                  bytesPerRow: side * 4,
                  space: CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage()
      }
    }

    /// Brings linear light into what a screen shows, with the brightest parts rolled off.
    private nonisolated static func screen(_ light: SIMD3<Float>) -> SIMD3<Float>
    {
      // a sun can be brighter than the file holds
      let held = light.clamped(lowerBound: .zero, upperBound: SIMD3(repeating: 1000))
      let rolled = held / (held + 0.6)
      return SIMD3(pow(rolled.x, 1 / 2.2), pow(rolled.y, 1 / 2.2), pow(rolled.z, 1 / 2.2))
    }
  }
}

extension Kraken.Layout
{
  /// The sky picked for the material preview.
  var skydome: Kraken.Skydome?
  {
    get { Kraken.Skydome.all.first { $0.file == previewSky.file } }
    set { previewSky.file = newValue?.file ?? "" }
  }

  func applyPreviewSky()
  {
    var sky = previewSky
    sky.showsBalls = sky.showsBalls && overlays
    guard engine.settings.previewSky != sky else { return }

    engine.settings.previewSky = sky
  }
}
