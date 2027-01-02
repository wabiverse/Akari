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

import SwiftCrossUI

extension Kraken.Layout
{
  /// The gizmos the viewport draws to be dragged, which the button beside the overlays shows and hides.
  struct Gizmos: Hashable
  {
    var shown = true
    /// The axes in the corner and the buttons under them.
    var navigation = true
    /// The handles of the tool in hand.
    var tools = true
    /// The handles that aim and size a light.
    var lights = true

    var showsNavigation: Bool
    {
      shown && navigation
    }

    var showsTools: Bool
    {
      shown && tools
    }

    var showsLights: Bool
    {
      shown && lights
    }
  }

  /// What the overlays draw over the scene while they are on.
  struct OverlayParts: Hashable
  {
    var grid = true
    var cursor = true
    /// The outlines of lights, cameras and sounds.
    var extras = true
    var origins = true
  }
}

extension Kraken
{
  /// Which gizmos show, under the arrow beside their button in the viewport's header.
  @MainActor
  struct GizmoOptions: View
  {
    @State private var layout: Layout
    let close: @MainActor () -> Void

    init(layout: Layout,
         close: @escaping @MainActor () -> Void)
    {
      _layout = State(wrappedValue: layout)
      self.close = close
    }

    var body: some View
    {
      HeaderPopup(title: "Viewport Gizmos", close: close)
      {
        Properties.checkbox("Navigate", layout.$gizmos.navigation, fallback: true)
        Properties.checkbox("Active Tools", layout.$gizmos.tools, fallback: true)
        Properties.checkbox("Lights", layout.$gizmos.lights, fallback: true)
      }
    }
  }

  /// A small panel that opens under a button of the viewport's header. A press anywhere else closes it.
  @MainActor
  struct HeaderPopup<Content: View>: View
  {
    let title: String
    let close: @MainActor () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View
    {
      VStack(alignment: .leading, spacing: 8)
      {
        Text(title)
          .font(Properties.font)
          .foregroundColor(Properties.text)
        content()
      }
      .padding(10)
      .background(Properties.region)
      .background { closer }
      .cornerRadius(6)
    }

    @ViewBuilder
    private var closer: some View
    {
      #if os(macOS)
        NativeView(make: { ClickAway() }, update: { $0.close = close })
      #else
        EmptyView()
      #endif
    }
  }
}
