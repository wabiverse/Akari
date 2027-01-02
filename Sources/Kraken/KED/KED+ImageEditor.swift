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
import SwiftCrossUI
#if os(macOS)
  import AppKit
#endif

extension Kraken
{
  /// The image editor and the uv editor, which show the same canvas. The uv editor lays the active mesh's uvs over the
  /// picture.
  @MainActor
  struct ImageEditor: View
  {
    @State private var session: ImageSession
    let layout: Layout
    let slot: AreaSlot
    /// The height of the canvas, or nil to fill the area.
    let height: Double?
    let showsUVs: Bool

    init(layout: Layout,
         slot: AreaSlot,
         height: Double?,
         showsUVs: Bool)
    {
      self.layout = layout
      self.slot = slot
      self.height = height
      self.showsUVs = showsUVs
      _session = State(wrappedValue: layout.images)
    }

    var body: some View
    {
      Strip(.vertical,
            alignment: .leading,
            fill: 1)
      {
        header
        #if os(macOS)
          if (height ?? 1) > 0
          {
            NativeView(make: { [layout, showsUVs] in ImageCanvas(layout: layout, showsUVs: showsUVs) })
              .frame(height: height)
          }
        #endif
      }
    }

    private var header: some View
    {
      HStack(spacing: 6)
      {
        AreaKindButton(layout: layout, slot: slot)
        if showsUVs { pickModes }
        menus
        HeaderMenu(session.picture?.file.lastPathComponent ?? "No Picture", width: 140) { pictures }
          .tip("Picture", "Picks one of the pictures in the scene")
        HeaderMenu("New", width: 54) { sizes }
          .tip("New Picture", "Makes a picture in the textures folder beside the scene")
        IconButton("folder") { open() }
          .tip("Open Picture")
        IconButton("square.and.arrow.down",
                   enabled: session.picture?.isEdited == true) { session.savePictures() }
          .tip("Save Picture", "Saves every picture that was painted on")
        if !showsUVs { sampling }
        Spacer()
      }
      .padding(.horizontal, 6)
      .headerRow(height: AreaHeader.height)
      .background(Properties.region)
    }

    // MARK: parts of the header

    private var pickModes: some View
    {
      HStack(spacing: 1)
      {
        ForEach(ImageSession.PickMode.allCases, id: \.self)
        { mode in
          BarToggle(mode.symbol,
                    label: "",
                    on: session.mode == mode) { session.mode = mode }
            .tip("\(mode.rawValue) Select")
        }
      }
    }

    private var menus: some View
    {
      HStack(spacing: 2)
      {
        HeaderMenu("View", width: 50) { viewEntries }
        if showsUVs
        {
          HeaderMenu("Select", width: 58) { selectEntries }
          HeaderMenu("UV", width: 42)
          {
            #if os(macOS)
              Self.uvEntries(session, ImageCanvas.uvs)
            #else
              []
            #endif
          }
        }
      }
    }

    /// The eyedropper, how much it reads at once, and the color it read last.
    private var sampling: some View
    {
      HStack(spacing: 6)
      {
        BarToggle("eyedropper",
                  label: "",
                  on: session.isSampling) { session.isSampling.toggle() }
          .tip("Sample Color", "Reads the color of the picture under the pointer")
        BarSlider("Sample Size",
                  session.$sampleSize,
                  in: 1 ... 64,
                  step: 1,
                  width: 150,
                  fallback: 1) { String(format: "%.0f px", $0) }
        if let color = session.sampled
        {
          RoundedRectangle(cornerRadius: 3)
            .fill(Color(red: Double(color.x),
                        green: Double(color.y),
                        blue: Double(color.z)))
            .frame(width: 22, height: 16)
          Text(String(format: "R %.3f  G %.3f  B %.3f  A %.3f",
                      color.x,
                      color.y,
                      color.z,
                      color.w))
            .font(Properties.font)
            .foregroundColor(Properties.label)
        }
      }
    }

    private var pictures: [MenuEntry]
    {
      let files = Set(session.choices).union(session.open.keys).sorted { $0.lastPathComponent < $1.lastPathComponent }
      var entries = files.map
      { file in
        var entry = MenuEntry(file.lastPathComponent) { session.show(file) }
        entry.checked = file == session.picture?.file
        return entry
      }
      if session.picture != nil
      {
        if !entries.isEmpty { entries.append(.separator) }
        entries.append(MenuEntry("Unlink") { session.closePicture() })
      }
      return entries
    }

    private var sizes: [MenuEntry]
    {
      [
        512,
        1024,
        2048,
        4096,
      ].map
      { size in
        MenuEntry("\(size) × \(size)") { session.makePicture(width: size, height: size) }
      }
    }

    private func open()
    {
      Lib.Dialogs.openImage { [session] in session.show($0) }
    }

    private var viewEntries: [MenuEntry]
    {
      #if os(macOS)
        let canvas = showsUVs ? ImageCanvas.uvs : ImageCanvas.image
        return [
          MenuEntry("Frame All", "Home") { canvas?.frameAll() },
          MenuEntry("Frame Selected", ".") { canvas?.framePicked() },
          MenuEntry("Actual Size") { canvas?.showActualSize() },
        ]
      #else
        return []
      #endif
    }

    private var selectEntries: [MenuEntry]
    {
      [
        MenuEntry("All", "A") { session.pickAll() },
        MenuEntry("None", "A", .option) { session.picked = [] },
        MenuEntry("Invert", "I", .control) { session.invertPicked() },
        .separator,
        MenuEntry("Linked", "L", .control) { session.pickLinked() },
      ]
    }

    // MARK: menus that the canvas opens too

    static func unwrapEntries(_ session: ImageSession) -> [MenuEntry]
    {
      let plain = ImageSession.Projection.allCases.map
      { projection in
        MenuEntry(projection.rawValue) { session.lay(out: projection) }
      }
      return Array(plain.prefix(2)) + [.separator] + plain.dropFirst(2)
    }

    #if os(macOS)
      static func uvEntries(_ session: ImageSession,
                            _ canvas: ImageCanvas?) -> [MenuEntry]
      {
        [
          .submenu("Transform", [
            MenuEntry("Move", "G") { canvas?.begin(.move) },
            MenuEntry("Rotate", "R") { canvas?.begin(.turn) },
            MenuEntry("Scale", "S") { canvas?.begin(.scale) },
          ]),
          .submenu("Mirror", [
            MenuEntry("X Axis") { session.mirror(x: true) },
            MenuEntry("Y Axis") { session.mirror(x: false) },
          ]),
          .submenu("Align", [
            MenuEntry("Align X") { session.align(x: true) },
            MenuEntry("Align Y") { session.align(x: false) },
          ]),
          .separator,
          .submenu("Unwrap", unwrapEntries(session)),
          MenuEntry("Pack Islands", "P", .control) { session.pack() },
          MenuEntry("Average Island Scale") { session.averageScale() },
          .separator,
          MenuEntry("Weld") { session.weld() },
          MenuEntry("Merge by Distance", "M") { session.merge() },
          splitEntry(session),
          .separator,
          MenuEntry("Seams from Islands") { session.seamsFromIslands() },
          MenuEntry("Export UV Layout…") { export(session) },
        ]
      }

      private static func splitEntry(_ session: ImageSession) -> MenuEntry
      {
        var entry = MenuEntry("Keep Corners Together") { session.splits.toggle() }
        entry.checked = !session.splits
        return entry
      }

      private static func export(_ session: ImageSession)
      {
        let name = session.chart?.path.split(separator: "/").last.map(String.init) ?? "uvs"
        Lib.Dialogs.saveImage(named: name + " UVs.png") { session.exportLayout(to: $0) }
      }
    #endif
  }
}
