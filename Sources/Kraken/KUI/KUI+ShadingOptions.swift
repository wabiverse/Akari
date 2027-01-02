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
import SwiftCrossUI
#if os(macOS)
  import AppKit
#else
  import UIKit
#endif

extension Kraken
{
  /// The light of the material preview, under the arrow beside the shading buttons.
  @MainActor
  struct ShadingOptions: View
  {
    @State private var layout: Layout
    let close: @MainActor () -> Void

    private static let width = 228.0

    init(layout: Layout,
         close: @escaping @MainActor () -> Void)
    {
      _layout = State(wrappedValue: layout)
      self.close = close
    }

    var body: some View
    {
      HeaderPopup(title: "Viewport Shading", close: close)
      {
        Properties.checkbox("Scene Lights", layout.$previewSky.usesSceneLights, fallback: false)
        Properties.checkbox("Scene World", layout.$previewSky.usesSceneWorld, fallback: false)
        if !layout.previewSky.usesSceneWorld
        {
          SkydomePicker(layout: layout, width: Self.width)
          slider("Strength",
                 layout.$previewSky.strength,
                 0 ... 4,
                 1) { String(format: "%.2f", $0) }
          slider("Rotation",
                 turn,
                 -180 ... 180,
                 0) { String(format: "%.0f°", $0) }
          slider("World Opacity",
                 layout.$previewSky.opacity,
                 0 ... 1,
                 1) { String(format: "%.2f", $0) }
          slider("Blur",
                 layout.$previewSky.blur,
                 0 ... 1,
                 0.5) { String(format: "%.2f", $0) }
        }
        Properties.checkbox("Reference Spheres", layout.$previewSky.showsBalls, fallback: true)
      }
    }

    private var turn: Binding<Float>
    {
      let layout = layout
      return Binding(get: { layout.previewSky.rotation * 180 / .pi },
                     set: { layout.previewSky.rotation = $0 * .pi / 180 })
    }

    private func slider(_ title: String,
                        _ value: Binding<Float>,
                        _ range: ClosedRange<Double>,
                        _ fallback: Double,
                        _ format: @escaping (Double) -> String) -> some View
    {
      BarSlider(title,
                Binding(get: { Double(value.wrappedValue) },
                        set: { value.wrappedValue = Float($0) }),
                in: range,
                step: (range.upperBound - range.lowerBound) / 400,
                width: Self.width,
                live: true,
                fallback: fallback,
                format: format)
    }
  }

  /// The skies to pick from, each as a mirror ball under it.
  @MainActor
  private struct SkydomePicker: View
  {
    @State private var layout: Layout
    @State private var balls = SkydomeBalls.shared
    let width: Double

    private static let columns = 4

    init(layout: Layout,
         width: Double)
    {
      _layout = State(wrappedValue: layout)
      self.width = width
    }

    var body: some View
    {
      let side = width / Double(Self.columns)
      let rows = (Skydome.all.count + Self.columns - 1) / Self.columns
      return VStack(spacing: 2)
      {
        ForEach(Array(0 ..< rows), id: \.self)
        { row in
          HStack(spacing: 0)
          {
            ForEach(Array(Skydome.all.dropFirst(row * Self.columns).prefix(Self.columns)), id: \.self)
            { sky in
              ball(sky, side)
            }
          }
        }
      }
    }

    private func ball(_ sky: Skydome,
                      _ side: Double) -> some View
    {
      let isPicked = layout.skydome == sky
      return NativeView(make: { SkydomeBallView() },
                        update: { [balls] view in
                          view.picture = balls.pictures[sky.name]
                        },
                        size: { _ in ViewSize(side - 6, side - 6) })
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 5).fill(isPicked ? Properties.accent : Color.clear))
        .onTapGesture { layout.skydome = sky }
        .tip(sky.name)
    }
  }

  private final class SkydomeBallView: CanvasView
  {
    var picture: CGImage?
    {
      didSet { if picture !== oldValue { invalidate() } }
    }

    override func draw(_: CGRect)
    {
      guard let picture else { return }

      #if os(macOS)
        NSImage(cgImage: picture, size: bounds.size).draw(in: bounds)
      #else
        UIImage(cgImage: picture).draw(in: bounds)
      #endif
    }
  }
}
