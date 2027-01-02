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

extension Kraken.LayoutView
{
  /// The buttons under the axes in the corner. The first two are dragged, and the others are clicked.
  enum ViewButton: CaseIterable
  {
    case zoom
    case pan
    case camera
    case projection

    var symbol: String
    {
      switch self
      {
        case .zoom: "plus.magnifyingglass"
        case .pan: "hand.raised.fill"
        case .camera: "video.fill"
        case .projection: "grid"
      }
    }

    var help: Kraken.PropertyHelp
    {
      var help = switch self
      {
        case .zoom: Kraken.PropertyHelp(name: "Zoom",
                                        summary: "Drag up and down to move the view closer and farther")
        case .pan: Kraken.PropertyHelp(name: "Move View", summary: "Drag to slide the view sideways")
        case .camera: Kraken.PropertyHelp(name: "Camera View", summary: "Looks through the scene's camera")
        case .projection: Kraken.PropertyHelp(name: "Orthographic",
                                              summary: "Switches the view between perspective and orthographic")
      }
      help.isIcon = true
      return help
    }
  }

  private static let viewButtonRadius: CGFloat = 14

  private var showsViewButtons: Bool
  {
    layout.gizmos.showsNavigation && !Kraken.Lib.FormFactor.isTouch
  }

  private func viewButtonRect(_ index: Int) -> CGRect
  {
    let r = Self.viewButtonRadius
    return CGRect(x: navigationCenter.x + 50 - r * 2,
                  y: navigationCenter.y + 60 + CGFloat(index) * (r * 2 + 4),
                  width: r * 2,
                  height: r * 2)
  }

  func viewButton(at p: CGPoint) -> ViewButton?
  {
    guard showsViewButtons else { return nil }

    return ViewButton.allCases.enumerated().first { viewButtonRect($0.offset).contains(p) }?.element
  }

  func viewButtonPressBegan(at p: CGPoint) -> Bool
  {
    guard let button = viewButton(at: p) else { return false }

    viewButtonPress = (button, p)
    switch button
    {
      case .zoom,
           .pan: break
      case .camera: toggleCamera()
      case .projection: layout.toggleOrthographic()
    }
    return true
  }

  func viewButtonPressMoved(to p: CGPoint)
  {
    guard let press = viewButtonPress else { return }

    viewButtonPress?.last = p
    switch press.button
    {
      case .zoom: layout.dolly(by: Double(p.y - press.last.y) * 0.01)
      case .pan: layout.hydra.pan(deltaX: Double(p.x - press.last.x),
                                  deltaY: Double(p.y - press.last.y),
                                  viewHeight: Double(bounds.height))
      case .camera,
           .projection: break
    }
  }

  /// Names the button the pointer rests on.
  func viewButtonHover(at p: CGPoint)
  {
    let under = viewButton(at: p)
    guard under != hoveredViewButton else { return }

    hoveredViewButton = under
    #if os(macOS)
      if let under, let index = ViewButton.allCases.firstIndex(of: under)
      {
        Kraken.PropertyTooltip.shared.schedule(under.help,
                                               over: self,
                                               part: viewButtonRect(index))
      }
      else { Kraken.PropertyTooltip.shared.cancel(for: self) }
    #endif
  }

  func drawViewButtons()
  {
    guard showsViewButtons else { return }

    for (i, button) in ViewButton.allCases.enumerated()
    {
      let r = viewButtonRect(i)
      let isOn = button == .camera && isLookingThrough() || button == .projection && layout.orthographic
      let isLit = hoveredViewButton == button || viewButtonPress?.button == button
      dot(CGPoint(x: r.midX, y: r.midY),
          Self.viewButtonRadius,
          isOn ? Self.activeColor.withAlphaComponent(0.55) : PlatformColor(white: isLit ? 0.42 : 0.22,
                                                                           alpha: 0.75))
      drawViewSymbol(button.symbol, in: r)
    }
  }

  private func drawViewSymbol(_ name: String,
                              in r: CGRect)
  {
    #if os(macOS)
      let look = NSImage.SymbolConfiguration(pointSize: 12, weight: .regular)
        .applying(NSImage.SymbolConfiguration(paletteColors: [NSColor(white: 0.95, alpha: 1)]))
      guard let image = NSImage(systemSymbolName: name,
                                accessibilityDescription: nil)?.withSymbolConfiguration(look)
      else { return }

      image.draw(in: CGRect(x: r.midX - image.size.width / 2,
                            y: r.midY - image.size.height / 2,
                            width: image.size.width,
                            height: image.size.height),
                 from: .zero,
                 operation: .sourceOver,
                 fraction: 1,
                 respectFlipped: true,
                 hints: nil)
    #endif
  }
}

#if os(macOS)
  extension Kraken.LayoutView: Kraken.DrawsIcons
  {
    var icons: [(name: String, frame: CGRect)]
    {
      guard showsViewButtons else { return [] }

      return ViewButton.allCases.enumerated().map { ($0.element.help.name, viewButtonRect($0.offset)) }
    }
  }
#endif
