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
#if os(macOS)
  import AppKit
#endif

extension Kraken
{
  /// The editor an area shows, picked from the menu at the start of its header.
  enum AreaKind: String, CaseIterable
  {
    case viewport
    case image
    case uvs
    case assets
    case files
    case timeline
    case dopeSheet
    case graph
    case sequence
    case nodes
    case animation
    case script
    case console
    case info
    case outliner
    case properties
    case preferences

    /// The menu columns and their headings.
    static let groups: [(title: String, kinds: [AreaKind])] = [
      ("General", [
        .viewport,
        .image,
        .uvs,
        .assets,
        .files,
      ]),
      ("Animation", [
        .dopeSheet,
        .timeline,
        .graph,
        .sequence,
        .animation,
      ]),
      ("Scripting", [
        .nodes,
        .script,
        .console,
        .info,
      ]),
      ("Data", [.outliner, .properties, .preferences]),
    ]

    var title: String
    {
      switch self
      {
        case .viewport: "3D Viewport"
        case .image: "Image Editor"
        case .uvs: "UV Editor"
        case .assets: "Asset Browser"
        case .files: "File Browser"
        case .timeline: "Timeline"
        case .dopeSheet: "Dope Sheet"
        case .graph: "Graph Editor"
        case .sequence: "Sequence Editor"
        case .nodes: "Node Editor"
        case .animation: "Animation"
        case .script: "Script Editor"
        case .console: "Swift Console"
        case .info: "Info"
        case .outliner: "Outliner"
        case .properties: "Properties"
        case .preferences: "Preferences"
      }
    }

    var symbol: String
    {
      switch self
      {
        case .viewport: "cube"
        case .image: "photo"
        case .uvs: "squareshape.split.3x3"
        case .assets: "square.grid.2x2"
        case .files: "folder"
        case .timeline: "clock"
        case .dopeSheet: "diamond"
        case .graph: "chart.xyaxis.line"
        case .sequence: "film.stack"
        case .nodes: "point.3.connected.trianglepath.dotted"
        case .animation: "figure.walk"
        case .script: "doc.text"
        case .console: "terminal"
        case .info: "info.circle"
        case .outliner: "list.bullet.indent"
        case .properties: "wrench.and.screwdriver"
        case .preferences: "gearshape"
      }
    }

    /// The function key that shows this editor with shift, or 0 for none.
    var functionKey: Int
    {
      switch self
      {
        case .viewport: 5
        case .image: 10
        case .uvs: 2
        case .assets: 1
        case .dopeSheet: 12
        case .graph: 6
        case .nodes: 3
        case .script: 11
        case .console: 4
        case .outliner: 9
        case .properties: 7
        default: 0
      }
    }

    /// The matching timeline editor, if any.
    var editor: Timeline.Editor?
    {
      switch self
      {
        case .timeline: .ruler
        case .dopeSheet: .dopeSheet
        case .graph: .splines
        case .sequence: .sequence
        case .console: .console
        case .script: .script
        default: nil
      }
    }

    init(_ editor: Timeline.Editor)
    {
      switch editor
      {
        case .ruler: self = .timeline
        case .dopeSheet: self = .dopeSheet
        case .splines: self = .graph
        case .sequence: self = .sequence
        case .console: self = .console
        case .script: self = .script
      }
    }

    /// The console and scripts need the swift toolchain.
    var isAvailable: Bool
    {
      editor.map { Timeline.Editor.available.contains($0) } ?? true
    }
  }

  /// An area of the workspace. The six areas every tab starts with have names of their own, and splitting an area
  /// makes a new one.
  struct AreaSlot: Hashable
  {
    let rawValue: String

    init(rawValue: String)
    {
      self.rawValue = rawValue
    }

    /// The left panel of the assets and animation tabs.
    static let left = AreaSlot(rawValue: "left")
    /// The middle, where the main viewport is.
    static let center = AreaSlot(rawValue: "center")
    /// The assets tab bottom panel, above the timeline.
    static let shelf = AreaSlot(rawValue: "shelf")
    /// The bottom panel.
    static let bottom = AreaSlot(rawValue: "bottom")
    /// The top of the sidebar.
    static let top = AreaSlot(rawValue: "top")
    /// The rest of the sidebar.
    static let side = AreaSlot(rawValue: "side")

    /// The areas every tab starts with.
    static let base: [AreaSlot] = [
      .left,
      .center,
      .shelf,
      .bottom,
      .top,
      .side,
    ]

    /// The areas that the tabs split off before anybody does, named after what they show.
    static let nodes = AreaSlot(rawValue: "nodes")
    static let image = AreaSlot(rawValue: "image")
    static let uvs = AreaSlot(rawValue: "uvs")
    static let script = AreaSlot(rawValue: "script")
    static let console = AreaSlot(rawValue: "console")
    static let info = AreaSlot(rawValue: "info")

    /// The areas that splits made. They stay known for the rest of the session, so an area under the pointer can be
    /// found whichever tab made it.
    @MainActor static var made: [AreaSlot] = [
      .nodes,
      .image,
      .uvs,
      .script,
      .console,
      .info,
    ]

    /// Every area, with the ones that splits made first, since they sit inside the areas they were split from.
    @MainActor static var allCases: [AreaSlot]
    {
      made + base
    }

    /// Whether a split made this area.
    var isMade: Bool
    {
      !Self.base.contains(self)
    }

    /// The area names to look for under the pointer.
    var names: [String]
    {
      switch self
      {
        case .left: ["objects"]
        case .center: ["viewport"]
        case .shelf: ["assets"]
        case .bottom: ["timeline"]
        case .top: ["outliner"]
        case .side: ["properties"]
        default: ["area." + rawValue]
      }
    }

    /// Tall slots show object assets, wide ones show materials.
    var isTall: Bool
    {
      self == .left
        || self == .top
        || self == .side
    }
  }
}

extension Kraken.Layout
{
  /// The bottom area shows the same editor in every tab, and every other area has its own in each.
  private static func key(_ slot: Kraken.AreaSlot,
                          _ tab: Tab) -> String
  {
    slot == .bottom ? slot.rawValue : tab.rawValue + "." + slot.rawValue
  }

  /// What an area shows in the open tab. The bottom area follows the timeline editor unless
  /// something else was picked.
  func areaKind(in slot: Kraken.AreaSlot) -> Kraken.AreaKind
  {
    if let kind = areaKinds[Self.key(slot, tab)] { return kind }
    if slot == .bottom, let timeline = keyframes.timeline { return Kraken.AreaKind(timeline.editor) }

    switch slot
    {
      case .left: return .assets
      case .center: return .viewport
      case .shelf: return .assets
      case .bottom: return .timeline
      case .top: return .outliner
      case .side: return .properties
      case .nodes: return .nodes
      case .image: return .image
      case .uvs: return .uvs
      case .script: return .script
      case .console: return .console
      case .info: return .info
      // A new area shows what the area it was split from showed, which is set as it is made.
      default: return .viewport
    }
  }

  /// Whether any area of the open tab shows `kind`.
  func shows(_ kind: Kraken.AreaKind) -> Bool
  {
    shownAreas.contains { areaKind(in: $0) == kind }
  }

  /// Shows `kind` in an area of the open tab. Any editor can show in several areas at once.
  func setAreaKind(_ kind: Kraken.AreaKind,
                   in slot: Kraken.AreaSlot)
  {
    guard kind != areaKind(in: slot) else { return }

    if slot == .bottom, let editor = kind.editor, let timeline = keyframes.timeline
    {
      timeline.editor = editor
      areaKinds[Self.key(slot, tab)] = nil
    }
    else { areaKinds[Self.key(slot, tab)] = kind }
    if kind != .viewport { closeViewport(in: slot) }
  }

  /// Lets go of an area's extra viewport, once the area shows something else or is gone.
  func closeViewport(in slot: Kraken.AreaSlot)
  {
    extraViewports.removeValue(forKey: Self.key(slot, tab))?.close()
  }

  /// The extra viewport for an area, made once and kept.
  func extraViewport(in slot: Kraken.AreaSlot) -> Kraken.ExtraViewport
  {
    let key = Self.key(slot, tab)
    if let viewport = extraViewports[key] { return viewport }

    let viewport = Kraken.ExtraViewport(host: hydra, scene: engine)
    extraViewports[key] = viewport
    return viewport
  }
}

#if os(macOS)
  extension Kraken
  {
    /// The menu of editors an area can show.
    @MainActor
    enum AreaKindMenu
    {
      static func show(for slot: AreaSlot,
                       layout: Layout,
                       at point: CGPoint,
                       in view: NSView)
      {
        let menus = AreaKind.groups.map
        { group in
          let menu = NSMenu(title: group.title)
          let header = NSMenuItem(title: group.title,
                                  action: nil,
                                  keyEquivalent: "")
          header.isEnabled = false
          menu.addItem(header)
          for kind in group.kinds where kind.isAvailable
          {
            let item = MenuAction(kind.title,
                                  kind.keyEquivalent,
                                  kind.functionKey > 0 ? [.shift] : [])
            { [weak layout] in
              layout?.pickArea(kind, slot)
            }
            item.image = NSImage(systemSymbolName: kind.symbol, accessibilityDescription: kind.title)
            menu.addItem(item)
          }
          return menu
        }

        MenuPanel.show(columns: menus,
                       at: point,
                       in: view)
      }

      private static var monitor: Any?
      private weak static var layout: Layout?

      /// Shift and a function key shows that editor in the area under the pointer. Control and space fills the window
      /// with that area, or brings the others back.
      static func listen(_ layout: Layout)
      {
        self.layout = layout
        guard monitor == nil else { return }

        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown)
        { event in
          let picked = MainActor.assumeIsolated { pick(event) }
          return picked ? nil : event
        }
      }

      private static func pick(_ event: NSEvent) -> Bool
      {
        guard let layout, let window = event.window else { return false }

        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.function, .numericPad])
        if flags == .control, event.charactersIgnoringModifiers == " "
        {
          if layout.maximized != nil
          {
            layout.maximized = nil
            return true
          }
          guard let slot = slot(under: window) else { return false }

          layout.maximized = slot
          return true
        }

        guard flags == .shift,
              let key = event.charactersIgnoringModifiers?.unicodeScalars.first.map({ Int($0.value) }),
              let kind = AreaKind.allCases.first(where: { $0.functionKey > 0 && NSF1FunctionKey + $0.functionKey - 1 == key }),
              kind.isAvailable,
              let slot = slot(under: window)
        else { return false }

        layout.pickArea(kind, slot)
        return true
      }

      /// The area under the pointer in `window`.
      private static func slot(under window: NSWindow) -> AreaSlot?
      {
        let pointer = Kraken.Pointer.location(in: window)
        return AreaSlot.allCases.first
        { slot in
          slot.names.contains
          { name in
            guard let area = AreaChromeView.frame(named: name) else { return false }

            return area.window === window && area.frame.contains(pointer)
          }
        }
      }
    }
  }

  extension Kraken.AreaKind
  {
    /// The function key for the menu, or empty.
    var keyEquivalent: String
    {
      guard functionKey > 0, let scalar = UnicodeScalar(NSF1FunctionKey + functionKey - 1) else { return "" }

      return String(Character(scalar))
    }
  }
#endif

extension Kraken
{
  /// The editor button at the start of an area header.
  @MainActor
  struct AreaKindButton: View
  {
    let layout: Layout
    let slot: AreaSlot

    static let width = 38.0

    var body: some View
    {
      #if os(macOS)
        NativeView(make: { [layout, slot] in AreaKindButtonView(layout: layout, slot: slot) },
                   update: { [slot] view in
                     view.slot = slot
                     view.needsDisplay = true
                   },
                   size: { _ in ViewSize(Self.width, 20) })
          .tip("Editor", "Picks what this area shows")
      #else
        EmptyView()
      #endif
    }
  }

  /// A header with the editor button and name, for editors without their own.
  @MainActor
  struct AreaHeader: View
  {
    let layout: Layout
    let slot: AreaSlot

    static let height = 26.0

    var body: some View
    {
      Strip(spacing: 6, fill: 2)
      {
        AreaKindButton(layout: layout, slot: slot)
        Label(layout.areaKind(in: slot).title)
          .font(Properties.font)
          .foregroundColor(Properties.label)
        Spacer()
      }
      .padding(.horizontal, 6)
      .headerRow(height: Self.height)
      // The background stays put behind the row, so only the buttons fade at the edges.
      .background(Properties.region)
    }
  }

  #if os(macOS)
    final class AreaKindButtonView: NSView
    {
      private let layout: Layout
      var slot: AreaSlot
      private var hovered = false
      private var tracking: NSTrackingArea?

      init(layout: Layout,
           slot: AreaSlot)
      {
        self.layout = layout
        self.slot = slot
        super.init(frame: .zero)
      }

      @available(*, unavailable)
      required init?(coder _: NSCoder)
      {
        fatalError("init(coder:) is not supported")
      }

      override var isFlipped: Bool
      {
        true
      }

      override func updateTrackingAreas()
      {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero,
                                  options: [
                                    .mouseEnteredAndExited,
                                    .activeInKeyWindow,
                                    .inVisibleRect,
                                  ],
                                  owner: self,
                                  userInfo: nil)
        addTrackingArea(area)
        tracking = area
      }

      override func mouseEntered(with _: NSEvent)
      {
        hovered = true
        needsDisplay = true
      }

      override func mouseExited(with _: NSEvent)
      {
        hovered = false
        needsDisplay = true
      }

      override func mouseDown(with _: NSEvent)
      {
        AreaKindMenu.show(for: slot,
                          layout: layout,
                          at: CGPoint(x: 12, y: bounds.maxY + 12),
                          in: self)
      }

      override func draw(_: NSRect)
      {
        Self.draw(layout.areaKind(in: slot),
                  in: bounds,
                  hovered: hovered)
      }

      private static let ink = NSColor(white: 0.88, alpha: 1)
      private static var icons: [AreaKind: NSImage] = [:]

      /// Returns the editor's icon as a picture made once, since drawing a symbol from its outline takes far longer.
      private static func icon(of kind: AreaKind) -> NSImage?
      {
        if let made = icons[kind] { return made }

        let configuration = NSImage.SymbolConfiguration(pointSize: 11, weight: .regular)
          .applying(NSImage.SymbolConfiguration(paletteColors: [ink]))
        guard let symbol = NSImage(systemSymbolName: kind.symbol, accessibilityDescription: kind.title)?
          .withSymbolConfiguration(configuration)
        else { return nil }

        // four pixels a point stays sharp on every screen
        let size = symbol.size
        guard let pixels = NSBitmapImageRep(bitmapDataPlanes: nil,
                                            pixelsWide: Int((size.width * 4).rounded(.up)),
                                            pixelsHigh: Int((size.height * 4).rounded(.up)),
                                            bitsPerSample: 8,
                                            samplesPerPixel: 4,
                                            hasAlpha: true,
                                            isPlanar: false,
                                            colorSpaceName: .deviceRGB,
                                            bytesPerRow: 0,
                                            bitsPerPixel: 0)
        else { return symbol }

        pixels.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: pixels)
        symbol.draw(in: NSRect(origin: .zero, size: size))
        NSGraphicsContext.restoreGraphicsState()

        let made = NSImage(size: size)
        made.addRepresentation(pixels)
        icons[kind] = made
        return made
      }

      /// Draws the editor's icon in the middle of `r`, no larger than it is.
      static func drawIcon(_ kind: AreaKind,
                           in r: CGRect)
      {
        guard let image = icon(of: kind) else { return }

        let size = image.size
        let scale = min(r.width / size.width, r.height / size.height, 1)
        let drawn = CGSize(width: size.width * scale, height: size.height * scale)
        image.draw(in: CGRect(x: r.midX - drawn.width / 2,
                              y: r.midY - drawn.height / 2,
                              width: drawn.width,
                              height: drawn.height),
                   from: .zero,
                   operation: .sourceOver,
                   fraction: 1,
                   respectFlipped: true,
                   hints: nil)
      }

      /// Draws the editor icon and a small arrow. The viewport header uses it too.
      static func draw(_ kind: AreaKind,
                       in r: CGRect,
                       hovered: Bool)
      {
        (hovered ? NSColor(white: 0.22, alpha: 1) : NSColor(white: 0.157, alpha: 1)).setFill()
        NSBezierPath(roundedRect: r,
                     xRadius: 4,
                     yRadius: 4).fill()

        drawIcon(kind,
                 in: CGRect(x: r.minX + 6,
                            y: r.midY - 7,
                            width: 14,
                            height: 14))

        drawArrow(at: CGPoint(x: r.maxX - 9, y: r.midY), color: ink)
      }

      /// Draws the small arrow of a button that opens a menu.
      static func drawArrow(at center: CGPoint,
                            color: NSColor)
      {
        let arrow = NSBezierPath()
        arrow.move(to: CGPoint(x: center.x - 3, y: center.y - 1.5))
        arrow.line(to: CGPoint(x: center.x, y: center.y + 1.5))
        arrow.line(to: CGPoint(x: center.x + 3, y: center.y - 1.5))
        arrow.lineWidth = 1.2
        color.setStroke()
        arrow.stroke()
      }
    }
  #endif
}
