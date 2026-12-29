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
import SwiftCrossUI

extension Kraken
{
  /// The swift console editor in the area under the viewport, with a header like the timeline's over the native console
  /// text.
  @MainActor
  struct SwiftConsoleView: View
  {
    @State private var console: SwiftConsole
    @State private var timeline: Timeline
    let layout: Layout
    /// The height below the header, or 0 when it is collapsed to just the header.
    let bodyHeight: Double?
    /// The area it shows in, for its editor button.
    let slot: AreaSlot

    init(console: SwiftConsole,
         timeline: Timeline,
         layout: Layout,
         bodyHeight: Double?,
         slot: AreaSlot = .bottom)
    {
      _console = State(wrappedValue: console)
      _timeline = State(wrappedValue: timeline)
      self.layout = layout
      self.bodyHeight = bodyHeight
      self.slot = slot
    }

    var body: some View
    {
      VStack(spacing: 0)
      {
        HStack(spacing: 6)
        {
          AreaKindButton(layout: layout, slot: slot)
          status
          Spacer()
          HStack(spacing: 1)
          {
            TransportButton(console.phase == .running ? "stop.fill" : "play.fill",
                            name: console.phase == .running ? "Stop" : "Run",
                            active: console.phase == .running)
            {
              if console.phase == .running { console.interrupt() } else { console.runInput() }
            }
            #if os(macOS)
              TransportButton("square.and.arrow.down", name: "Save Script") { console.saveScript() }
            #endif
            TransportButton("trash", name: "Clear") { console.clear() }
            TransportButton("arrow.clockwise", name: "Restart") { console.restart() }
          }
        }
        .padding(.horizontal, 6)
        .headerRow(height: Double(TimelineView.headerHeight))
        // The background stays put behind the row, so only the buttons fade at the edges.
        .background(Properties.region)

        if (bodyHeight ?? 1) > 0
        {
          surface
            .frame(height: bodyHeight)
        }
      }
    }

    /// A dot and the swift version once the session runs, or what it is doing on the way there.
    private var status: some View
    {
      HStack(spacing: 5)
      {
        Circle()
          .fill(dot)
          .frame(width: 7, height: 7)
        Text(label)
          .font(Properties.font)
          .foregroundColor(Properties.label)
      }
      .padding(.horizontal, 8)
      .frame(height: 20)
      .background(RoundedRectangle(cornerRadius: 10).fill(Properties.field))
    }

    private var label: String
    {
      switch console.phase
      {
        case .idle:
          "Stopped"
        case .building:
          "Building the Kraken module"
        case .starting:
          "Starting Swift"
        case .ready:
          "Swift \(console.swiftVersion)"
        case .running:
          "Running"
        case .failed:
          "Couldn't start Swift"
      }
    }

    private var dot: Color
    {
      switch console.phase
      {
        case .idle:
          Color(srgbWhite: 0.5)
        case .building,
             .starting:
          Color(srgbRed: 1, green: 0.86, blue: 0.45)
        case .ready:
          Color(srgbRed: 0.55, green: 0.95, blue: 0.58)
        case .running:
          Color(srgbRed: 0.43, green: 0.82, blue: 1)
        case .failed:
          Color(srgbRed: 1, green: 0.36, blue: 0.5)
      }
    }

    @ViewBuilder
    private var surface: some View
    {
      #if os(macOS)
        NativeView(make: { [console, layout] in
                     console.start(layout: layout)
                     return SwiftConsoleSurface(console: console)
                   },
                   update: { [phase = console.phase] view in
                     _ = phase
                     view.needsDisplay = true
                   },
                   // The frame around it proposes the live height. A captured height goes stale when the area resizes.
                   size: { [bodyHeight] in ViewSize($0.width ?? 400, $0.height ?? bodyHeight ?? 200) })
      #else
        Text("The Swift console runs on a Mac, where Kraken can start the Swift toolchain")
          .font(Properties.font)
          .foregroundColor(Properties.label)
      #endif
    }
  }
}
