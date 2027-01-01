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
  import AppKitBackend
#else
  import UIKit
#endif

#if os(macOS)
  extension NSPasteboard.PasteboardType
  {
    /// A library asset dragged out of the asset browser, encoded as json.
    static let krakenAsset = NSPasteboard.PasteboardType("org.wabi.kraken.asset")
  }
#endif

extension Kraken
{
  /// The asset browser area, which shows the libraries' catalogs and their assets as rendered tiles that can be dragged
  /// into the viewport.
  @MainActor
  struct AssetBrowser: View
  {
    let layout: Layout
    /// A narrow browser without the catalog tree or the shelf's title, used by the touch add panel.
    let compact: Bool
    /// The area it shows in, for its editor button.
    let slot: AreaSlot?
    @State private var shelf: AssetShelf

    init(layout: Layout,
         shelf: AssetShelf,
         compact: Bool = false,
         slot: AreaSlot? = nil)
    {
      self.layout = layout
      self.compact = compact
      self.slot = slot
      _shelf = State(wrappedValue: shelf)
    }

    var body: some View
    {
      VStack(spacing: 0)
      {
        AssetBrowserHeader(layout: layout,
                           shelf: shelf,
                           compact: compact,
                           slot: slot)
          .padding(.horizontal, 8)
          .headerRow(height: 26)
          // The background stays put behind the row, so only the buttons fade at the edges.
          .background(Properties.menu)
        NativeView(make: { [layout, shelf, compact] in AssetBrowserView(layout: layout,
                                                                        shelf: shelf,
                                                                        catalogs: !compact) },
                   size: { ViewSize($0.width ?? 600, $0.height ?? 200) })
      }
    }
  }

  /// The row over the assets, with the search and the ways to bring more in. A narrow area has no room for the buttons, so
  /// there they wait in a menu.
  @MainActor
  private struct AssetBrowserHeader: View
  {
    let layout: Layout
    let shelf: AssetShelf
    let compact: Bool
    let slot: AreaSlot?
    @State private var library = AssetLibrary.shared
    @State private var thumbnails = AssetThumbnails.shared
    @Environment(\.headerWidth) private var width

    private var isNarrow: Bool
    {
      width < 560
    }

    /// What the browser is busy with, or nil when it isn't.
    private var progress: String?
    {
      if library.scanning { return "Scanning…" }
      if thumbnails.queued > 0 { return "\(isNarrow ? "Drawing" : "Rendering thumbnails") \(thumbnails.rendered)/\(thumbnails.queued)" }
      return nil
    }

    /// How many assets are showing. The catalogs have their own counts, so a narrow header leaves it out.
    private var total: String?
    {
      isNarrow && !compact ? nil : "\(shelf.shown.count) of \(shelf.all.count)"
    }

    var body: some View
    {
      HStack(spacing: 8)
      {
        if let slot { AreaKindButton(layout: layout, slot: slot) }
        if !compact, !isNarrow || progress == nil
        {
          Text(shelf.title)
            .font(Properties.font)
            .foregroundColor(Properties.text)
        }
        if let status = progress ?? total
        {
          Text(status)
            .font(Properties.font)
            .foregroundColor(Color(srgbWhite: 0.55))
        }

        Spacer()
        #if os(macOS)
          SearchField(text: Binding(get: { shelf.search }, set: { shelf.search = $0 }),
                      width: isNarrow ? 110 : 140)
          if isNarrow
          {
            menu
          }
          else
          {
            HeaderButton(title: "Import…") { library.askImport() }
            HeaderButton(title: "Add Folder…") { chooseFolder() }
            HeaderButton(title: "Rescan") { library.rescan() }
          }
        #else
          SearchField(text: Binding(get: { shelf.search }, set: { shelf.search = $0 }),
                      width: compact ? 120 : 140) { _ in Kraken.AssetBrowserView.endSearch() }
          menu
        #endif
      }
    }

    private var menu: some View
    {
      MenuButton(symbol: "plus", size: 26)
      {
        var entries = [
          MenuEntry(title: "Import…") { library.askImport() },
          MenuEntry(title: "Add Folder…") { chooseFolder() },
        ]
        #if !os(macOS)
          entries.append(MenuEntry(title: "Open Assets Folder in Files") { Lib.Dialogs.showInFiles(AssetLibrary.mine) })
        #endif
        entries.append(MenuEntry(title: "Rescan") { library.rescan() })
        return entries
      }
    }

    private func chooseFolder()
    {
      #if os(macOS)
        let request = FileRequest("Add a Library of Assets",
                                  action: "Add Library",
                                  goal: .folder)
        FileBrowser.askOne(request) { AssetLibrary.shared.add(folder: $0) }
      #else
        Lib.Dialogs.chooseFolder { AssetLibrary.shared.add(folder: $0) }
      #endif
    }
  }

  @MainActor
  struct HeaderButton: View
  {
    let title: String
    let tap: () -> Void
    @State private var hovered = false

    init(title: String,
         tap: @escaping () -> Void)
    {
      self.title = title
      self.tap = tap
    }

    var body: some View
    {
      Text(title)
        .font(Properties.font)
        .foregroundColor(Properties.text)
        .padding(.horizontal, 8)
        .frame(height: 18)
        .background(RoundedRectangle(cornerRadius: 4).fill(hovered ? Properties.fieldHover : Properties.field))
        .onHover { hovered = $0 }
        .onTapGesture { tap() }
    }
  }

  /// Draws the catalog tree and the asset tiles, and starts the drags that carry an asset into the viewport.
  final class AssetBrowserView: CanvasView
  {
    private let layout: Layout
    private let library = AssetLibrary.shared
    private let shelf: AssetShelf
    private let catalogWidth: CGFloat
    private var timer: Timer?
    private var drawn = -1
    private var drawnFilter = ""
    private var collapsed: Set<[String]> = []
    private var selected: String?
    private var hovered: CGPoint?
    private var tileOffset: CGFloat = 0
    private var catalogOffset: CGFloat = 0
    private var press: (point: CGPoint, tile: Int?, row: Int?, offset: CGFloat, dragging: Bool, scrolling: Bool)?
    #if os(macOS)
      private var tracking: NSTrackingArea?
    #else
      /// Lifts a held tile so it can be carried into the viewport.
      private var lift: Timer?
      /// The drop a lifted tile makes once it is over the viewport.
      private var carried: AssetDrop?
      /// Drives the scrolling of the tiles.
      private let scroller = TileScroller()
    #endif

    private static let touch = Lib.FormFactor.isTouch
    private static let catalogSide: CGFloat = touch ? 200 : 170
    private static let rowHeight: CGFloat = touch ? 34 : 20
    private static let tileWidth: CGFloat = touch ? 120 : 104
    private static let tileHeight: CGFloat = touch ? 142 : 122
    private static let gap: CGFloat = 6
    private static let background = PlatformColor(white: 0.157, alpha: 1)
    private static let side = PlatformColor(white: 0.135, alpha: 1)
    private static let tileColor = PlatformColor(white: 0.2, alpha: 1)
    private static let hoverColor = PlatformColor(white: 0.25, alpha: 1)
    private static let selectedColor = PlatformColor(red: 0.278, green: 0.447, blue: 0.702, alpha: 1)
    private static let ink = PlatformColor(white: 0.88, alpha: 1)
    private static let dim = PlatformColor(white: 0.55, alpha: 1)
    private static let font = PlatformFont.systemFont(ofSize: touch ? 13 : 11)
    private static let small = PlatformFont.systemFont(ofSize: touch ? 11 : 9)

    init(layout: Layout,
         shelf: AssetShelf,
         catalogs: Bool)
    {
      self.layout = layout
      self.shelf = shelf
      catalogWidth = catalogs ? Self.catalogSide : 0
      super.init()
      AssetThumbnails.shared.attach(layout.hydra)

      // Tiles scrolled past the top would otherwise draw over the header above the canvas.
      clipsToBounds = true

      #if !os(macOS)
        // The scroller draws nothing and takes no touches. Its pan moves the canvas and its offset moves the tiles.
        scroller.isUserInteractionEnabled = false
        scroller.alwaysBounceVertical = true
        scroller.catalogWidth = catalogWidth
        scroller.delegate = self
        addSubview(scroller)
        addGestureRecognizer(scroller.panGestureRecognizer)
      #endif
      let timer = Timer(timeInterval: 0.2, repeats: true)
      { [weak self] _ in
        MainActor.assumeIsolated { self?.tick() }
      }

      RunLoop.main.add(timer, forMode: .common)
      self.timer = timer
    }

    func stop()
    {
      timer?.invalidate()
      timer = nil
    }

    private func tick()
    {
      let filter = shelf.search + "|" + shelf.catalog.joined(separator: "/")
      guard library.revision != drawn || filter != drawnFilter else { return }
      drawn = library.revision
      if filter != drawnFilter { tileOffset = 0 }
      drawnFilter = filter
      #if !os(macOS)
        syncScroller()
      #endif
      invalidate()
    }

    #if !os(macOS)
      override func layoutSubviews()
      {
        super.layoutSubviews()
        syncScroller()
      }

      /// Sizes the scroller to the tiles, and moves it to their offset when something other than a finger moved them.
      private func syncScroller()
      {
        scroller.frame = bounds
        let tileRows = (shelf.shown.count + columns - 1) / columns
        let content = Self.gap + CGFloat(tileRows) * (tileSize.height + Self.gap)
        let size = CGSize(width: bounds.width, height: max(content, bounds.height))
        if scroller.contentSize != size { scroller.contentSize = size }
        if !scroller.isTracking, !scroller.isDecelerating, scroller.contentOffset.y != tileOffset
        {
          scroller.contentOffset = CGPoint(x: 0, y: tileOffset)
        }
      }

      /// Puts the search keyboard away.
      static func endSearch()
      {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),
                                        to: nil,
                                        from: nil,
                                        for: nil)
      }
    #endif

    // MARK: layout

    /// The catalog rows that show, with the children of collapsed catalogs hidden.
    private var rows: [AssetShelf.CatalogRow]
    {
      shelf.catalogs.filter
      { row in
        !(1 ..< max(row.path.count, 1)).contains { collapsed.contains(Array(row.path.prefix($0))) }
      }
    }

    private var tileArea: CGRect
    {
      CGRect(x: catalogWidth,
             y: 0,
             width: max(bounds.width - catalogWidth, 0),
             height: bounds.height)
    }

    private var columns: Int
    {
      max(Int((tileArea.width - Self.gap) / (Self.tileWidth + Self.gap)), 1)
    }

    /// Tiles stretch to fill each row and keep their pictures square.
    private var tileSize: CGSize
    {
      let width = max((tileArea.width - Self.gap * CGFloat(columns + 1)) / CGFloat(columns), Self.tileWidth)
      return CGSize(width: width, height: width + Self.tileHeight - Self.tileWidth)
    }

    private func tileRect(_ i: Int) -> CGRect
    {
      let column = i % columns
      let row = i / columns
      let size = tileSize
      return CGRect(x: tileArea.minX + Self.gap + CGFloat(column) * (size.width + Self.gap),
                    y: Self.gap + CGFloat(row) * (size.height + Self.gap) - tileOffset,
                    width: size.width,
                    height: size.height)
    }

    private func tile(at p: CGPoint) -> Int?
    {
      guard p.x >= tileArea.minX else { return nil }
      let count = shelf.shown.count
      return (0 ..< count).first { tileRect($0).contains(p) }
    }

    private func row(at p: CGPoint) -> Int?
    {
      guard p.x < catalogWidth else { return nil }
      let i = Int((p.y + catalogOffset - 4) / Self.rowHeight)
      return i >= 0 && i <= rows.count ? i : nil
    }

    private func clampOffsets()
    {
      let tileRows = (shelf.shown.count + columns - 1) / columns
      let content = Self.gap + CGFloat(tileRows) * (tileSize.height + Self.gap)
      tileOffset = max(0, min(tileOffset, content - bounds.height))
      let catalogContent = CGFloat(rows.count + 1) * Self.rowHeight + 8
      catalogOffset = max(0, min(catalogOffset, catalogContent - bounds.height))
    }

    // MARK: pointer

    #if os(macOS)
      override func scrollWheel(with event: NSEvent)
      {
        let p = convert(event.locationInWindow, from: nil)
        let delta = event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 1 : 24)
        if p.x < catalogWidth { catalogOffset -= delta } else { tileOffset -= delta }
        clampOffsets()
        invalidate()
      }

      override func updateTrackingAreas()
      {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds,
                                  options: [
                                    .mouseMoved,
                                    .mouseEnteredAndExited,
                                    .activeInActiveApp,
                                    .inVisibleRect,
                                  ],
                                  owner: self)
        addTrackingArea(area)
        tracking = area
      }

      override func mouseMoved(with event: NSEvent)
      {
        hovered = convert(event.locationInWindow, from: nil)
        invalidate()
      }

      override func mouseExited(with _: NSEvent)
      {
        hovered = nil
        invalidate()
      }
    #endif

    override func pointerDown(at point: CGPoint)
    {
      press = (point, tile(at: point), row(at: point), point.x < catalogWidth ? catalogOffset : tileOffset, false, false)
      #if !os(macOS)
        Self.endSearch()
      #endif

      #if !os(macOS)
        lift?.invalidate()
        if press?.tile != nil
        {
          lift = Timer.scheduledTimer(withTimeInterval: 0.35, repeats: false)
          { [weak self] _ in
            MainActor.assumeIsolated { self?.liftTile() }
          }
        }
      #endif
    }

    override func pointerDragged(to point: CGPoint)
    {
      guard var press else { return }
      defer { self.press = press }

      #if !os(macOS)
        // Viewing an asset leaves the scene alone, so a held tile only carries into the scene while adding.
        if press.dragging, let i = press.tile, i < shelf.shown.count
        {
          if !layout.viewsAssets, shelf.shown[i].kind != .showcase { carry(shelf.shown[i], to: point) }
          return
        }
      #endif

      let moved = hypot(point.x - press.point.x, point.y - press.point.y) > 5
      guard moved, !press.dragging
      else
      {
        if press.scrolling { scrollBy(press, point) }
        return
      }

      #if os(macOS)
        if let i = press.tile, i < shelf.shown.count
        {
          // A showcase opens rather than being placed, so there is nothing to carry into the viewport.
          guard shelf.shown[i].kind != .showcase else { return }

          press.dragging = true
          startDrag(shelf.shown[i], from: tileRect(i))
          return
        }
      #endif

      // On glass, a drag scrolls whichever side it is on.
      #if !os(macOS)
        lift?.invalidate()
      #endif
      press.scrolling = true
      scrollBy(press, point)
    }

    #if !os(macOS)
      /// A tile held still lifts, ready to be carried into the viewport.
      private func liftTile()
      {
        guard var press, !press.scrolling, !press.dragging, let i = press.tile, i < shelf.shown.count else { return }
        press.dragging = true
        self.press = press
        scroller.panGestureRecognizer.isEnabled = false
        selected = shelf.shown[i].id
        #if os(iOS)
          UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        #endif
        invalidate()
      }

      /// The lifted tile's drop follows the finger over the viewport and is taken back when the finger leaves it.
      private func carry(_ asset: LibraryAsset,
                         to point: CGPoint)
      {
        guard let viewport = layout.viewport else { return }
        let inside = convert(point, to: viewport)
        guard viewport.bounds.contains(inside)
        else
        {
          putBack(viewport)
          return
        }

        if carried == nil
        {
          let drop = AssetDrop(layout: layout, asset: asset)
          drop.view = viewport
          drop.point = inside
          viewport.assetDrop = drop
          carried = drop
          drop.begin()
        }

        carried?.move(to: inside, in: viewport)
        viewport.invalidate()
      }

      private func putBack(_ viewport: LayoutView?)
      {
        carried?.cancel()
        carried = nil
        viewport?.assetDrop = nil
        viewport?.invalidate()
      }
    #endif

    private func scrollBy(_ press: (point: CGPoint, tile: Int?, row: Int?, offset: CGFloat, dragging: Bool, scrolling: Bool),
                          _ point: CGPoint)
    {
      if press.point.x < catalogWidth { catalogOffset = press.offset - (point.y - press.point.y) }
      else
      {
        // On touch, the scroller moves the tiles.
        #if os(macOS)
          tileOffset = press.offset - (point.y - press.point.y)
        #else
          return
        #endif
      }
      clampOffsets()
      invalidate()
    }

    override func pointerUp(at _: CGPoint)
    {
      defer { press = nil }

      #if !os(macOS)
        scroller.panGestureRecognizer.isEnabled = true
        lift?.invalidate()
        if let drop = carried
        {
          carried = nil
          drop.release()
          return
        }

        // A tile that is held and let go where it was offers what can be done with it.
        if let press, press.dragging, let i = press.tile, i < shelf.shown.count
        {
          MenuEntry.present(actions(for: shelf.shown[i]),
                            from: self,
                            at: CGPoint(x: tileRect(i).midX, y: tileRect(i).midY),
                            title: shelf.shown[i].name)
          return
        }
      #endif

      guard let press, !press.dragging, !press.scrolling else { return }
      if let i = press.tile, i < shelf.shown.count
      {
        selected = shelf.shown[i].id

        // On touch a tap adds or views the asset, while a click only picks it.
        if Self.touch { layout.tap(shelf.shown[i]) }
      }
      else if let r = press.row
      {
        if r == 0 { shelf.catalog = [] }
        else
        {
          let row = rows[r - 1]
          let arrow = CGFloat(row.path.count - 1) * 12 + 8
          if row.hasChildren, press.point.x < arrow + 14
          {
            if collapsed.contains(row.path) { collapsed.remove(row.path) } else { collapsed.insert(row.path) }
          }
          else
          {
            shelf.catalog = row.path
          }
        }
      }

      clampOffsets()
      invalidate()
    }

    /// Whether a script sits beside a showcase and plays it.
    private static func isPlayable(_ asset: LibraryAsset) -> Bool
    {
      ScriptHost.script(of: URL(fileURLWithPath: asset.file)) != nil
    }

    /// The things that can be done with an asset from its tile, which are using it and taking it out of the library.
    private func actions(for asset: LibraryAsset) -> [MenuEntry]
    {
      let layout = layout
      let library = library
      let use = asset.kind == .showcase ? "Open" : layout.viewsAssets
        && asset.kind == .model ? "View" : "Add to Scene"
      var entries = [MenuEntry(title: use) { layout.tap(asset) }]
      if asset.kind == .showcase, Self.isPlayable(asset)
      {
        entries.append(MenuEntry(title: "Open and Play")
        { [layout] in
          layout.replaceStage(with: URL(fileURLWithPath: asset.file),
                              asking: true)
          { [weak layout] in
            if layout?.sceneURL?.path == asset.file { layout?.game.play() }
          }
        })
      }
      switch library.removal(for: asset)
      {
        case let .delete(url)?:
          var delete = MenuEntry(title: "Delete \(url.lastPathComponent)…")
          {
            Lib.Dialogs.confirm("Delete \(url.lastPathComponent)?",
                                message: "It's deleted from Kraken's assets folder with everything imported with it. This can't be undone.",
                                action: "Delete") { library.remove(.delete(url)) }
          }
          delete.isDestructive = true
          entries.append(delete)
        case let .forget(folder)?:
          var forget = MenuEntry(title: "Remove \(folder.lastPathComponent) from Library") { library.remove(.forget(folder)) }
          forget.isDestructive = true
          entries.append(forget)
        case nil:
          break
      }

      return entries
    }

    #if os(macOS)
      override func rightMouseDown(with event: NSEvent)
      {
        let point = convert(event.locationInWindow, from: nil)
        guard let i = tile(at: point), i < shelf.shown.count else { return }
        selected = shelf.shown[i].id
        invalidate()
        MenuPanel.show(MenuEntry.menu(actions(for: shelf.shown[i])),
                       at: point,
                       in: self)
      }
    #endif

    override func pointerCancelled()
    {
      press = nil
      #if !os(macOS)
        scroller.panGestureRecognizer.isEnabled = true
        lift?.invalidate()
        putBack(layout.viewport)
      #endif
    }

    override func pointerDoubleTapped(at point: CGPoint)
    {
      guard !Self.touch, let i = tile(at: point), i < shelf.shown.count else { return }
      let asset = shelf.shown[i]
      selected = asset.id
      layout.use(asset)
      invalidate()
    }

    // MARK: drawing

    override func draw(_: CGRect)
    {
      Self.background.setFill()
      bounds.fill()
      drawTiles()
      if catalogWidth > 0 { drawCatalogs() }
    }

    private func drawCatalogs()
    {
      Self.side.setFill()
      CGRect(x: 0,
             y: 0,
             width: catalogWidth,
             height: bounds.height).fill()
      let entries: [(title: String, depth: Int, count: Int, children: Bool, path: [String])] =
        [("All", 0, shelf.all.count, false, [])]
          + rows.map { ($0.path.last ?? "", $0.path.count, $0.count, $0.hasChildren, $0.path) }
      for (i, entry) in entries.enumerated()
      {
        let y = 4 + CGFloat(i) * Self.rowHeight - catalogOffset
        guard y > -Self.rowHeight, y < bounds.height else { continue }
        let rect = CGRect(x: 4,
                          y: y,
                          width: catalogWidth - 8,
                          height: Self.rowHeight - 2)
        let chosen = entry.path == shelf.catalog
        if chosen || (hovered.map(rect.contains) ?? false)
        {
          (chosen ? Self.selectedColor : Self.hoverColor).setFill()
          PlatformBezierPath(roundedRect: rect,
                             xRadius: 4,
                             yRadius: 4).fill()
        }

        let x = 8 + CGFloat(max(entry.depth - 1, 0)) * 12
        if entry.children
        {
          let open = !collapsed.contains(entry.path)
          let arrow = PlatformBezierPath()
          let c = CGPoint(x: x + 4, y: rect.midY)
          if open
          {
            arrow.move(to: CGPoint(x: c.x - 3.5, y: c.y - 2))
            arrow.line(to: CGPoint(x: c.x + 3.5, y: c.y - 2))
            arrow.line(to: CGPoint(x: c.x, y: c.y + 2.5))
          }
          else
          {
            arrow.move(to: CGPoint(x: c.x - 2, y: c.y - 3.5))
            arrow.line(to: CGPoint(x: c.x - 2, y: c.y + 3.5))
            arrow.line(to: CGPoint(x: c.x + 2.5, y: c.y))
          }

          arrow.close()
          Self.dim.setFill()
          arrow.fill()
        }

        let title = entry.title as NSString
        let attributes: [NSAttributedString.Key: Any] = [
          .font: Self.font,
          .foregroundColor: Self.ink,
        ]
        let height = title.size(withAttributes: attributes).height
        title.draw(in: CGRect(x: x + 14,
                              y: rect.midY - height / 2,
                              width: rect.maxX - x - 44,
                              height: height),
                   withAttributes: attributes)
        let count = "\(entry.count)" as NSString
        let countAttributes: [NSAttributedString.Key: Any] = [
          .font: Self.small,
          .foregroundColor: Self.dim,
        ]
        let size = count.size(withAttributes: countAttributes)
        count.draw(at: CGPoint(x: rect.maxX - size.width - 6, y: rect.midY - size.height / 2),
                   withAttributes: countAttributes)
      }
    }

    private func drawTiles()
    {
      let shown = shelf.shown
      if shown.isEmpty
      {
        let message = (library.scanning ? "Scanning libraries…" : library.assets.isEmpty
          ? "No assets yet, add a folder of USD assets" : shelf.all.isEmpty ? "No \(shelf.title.lowercased()) in the libraries" : "Nothing matches") as NSString
        let attributes: [NSAttributedString.Key: Any] = [
          .font: Self.font,
          .foregroundColor: Self.dim,
        ]
        let size = message.size(withAttributes: attributes)
        message.draw(at: CGPoint(x: tileArea.midX - size.width / 2, y: bounds.midY - size.height / 2),
                     withAttributes: attributes)
        return
      }

      let paragraph = NSMutableParagraphStyle()
      paragraph.alignment = .center
      paragraph.lineBreakMode = .byTruncatingTail
      let attributes: [NSAttributedString.Key: Any] = [
        .font: Self.font,
        .foregroundColor: Self.ink,
        .paragraphStyle: paragraph,
      ]
      let captionAttributes: [NSAttributedString.Key: Any] = [
        .font: Self.small,
        .foregroundColor: Self.dim,
        .paragraphStyle: paragraph,
      ]
      for (i, asset) in shown.enumerated()
      {
        let rect = tileRect(i)
        guard rect.maxY > 0, rect.minY < bounds.height else { continue }
        let chosen = asset.id == selected
        let hover = hovered.map(rect.contains) ?? false
        (chosen ? Self.selectedColor : hover ? Self.hoverColor : Self.tileColor).setFill()
        PlatformBezierPath(roundedRect: rect,
                           xRadius: 5,
                           yRadius: 5).fill()
        let side = rect.width - 12
        let picture = CGRect(x: rect.minX + 6,
                             y: rect.minY + 6,
                             width: side,
                             height: side)
        if let image = AssetThumbnails.shared.image(asset)
        {
          withSavedState
          {
            PlatformBezierPath(roundedRect: picture,
                               xRadius: 4,
                               yRadius: 4).addClip()

            // A wide picture fills the square and loses its sides instead of being squeezed.
            let short = max(min(image.size.width, image.size.height), 1)
            let wide = side * image.size.width / short
            let tall = side * image.size.height / short
            let filled = CGRect(x: picture.midX - wide / 2,
                                y: picture.midY - tall / 2,
                                width: wide,
                                height: tall)
            #if os(macOS)
              image.draw(in: filled,
                         from: .zero,
                         operation: .sourceOver,
                         fraction: 1,
                         respectFlipped: true,
                         hints: nil)
            #else
              image.draw(in: filled)
            #endif
          }
        }
        else
        {
          PlatformColor(white: 0.13, alpha: 1).setFill()
          PlatformBezierPath(roundedRect: picture,
                             xRadius: 4,
                             yRadius: 4).fill()
          let glyph = (asset.kind == .material ? "●" : asset.kind == .showcase ? "▶" : "▣") as NSString
          let glyphAttributes: [NSAttributedString.Key: Any] = [
            .font: PlatformFont.systemFont(ofSize: 28),
            .foregroundColor: Self.dim,
            .paragraphStyle: paragraph,
          ]
          glyph.draw(in: CGRect(x: picture.minX,
                                y: picture.midY - 18,
                                width: picture.width,
                                height: 36),
                     withAttributes: glyphAttributes)
        }

        (asset.name as NSString).draw(in: CGRect(x: rect.minX + 3,
                                                 y: picture.maxY + 2,
                                                 width: rect.width - 6,
                                                 height: 15),
                                      withAttributes: attributes)
        let kind = switch asset.kind
        {
          case .material: "Material"
          case .showcase: "Showcase"
          case .model: asset.modelKind.isEmpty ? "Scene" : asset.modelKind.capitalized
        }
        let caption = AssetThumbnails.shared.waits(asset) ? "Rendering…" : kind
        (caption as NSString).draw(in: CGRect(x: rect.minX + 3,
                                              y: picture.maxY + 16,
                                              width: rect.width - 6,
                                              height: 12),
                                   withAttributes: captionAttributes)
      }
    }
  }
}

#if os(macOS)
  extension Kraken.AssetBrowserView: NSDraggingSource
  {
    /// Hands the asset to a drag that the viewport accepts, with its thumbnail following the pointer.
    fileprivate func startDrag(_ asset: Kraken.LibraryAsset,
                               from rect: CGRect)
    {
      guard let event = NSApp.currentEvent, let data = try? JSONEncoder().encode(asset) else { return }
      let item = NSPasteboardItem()
      item.setData(data, forType: .krakenAsset)
      let dragging = NSDraggingItem(pasteboardWriter: item)
      let image = Kraken.AssetThumbnails.shared.image(asset) ?? NSImage(size: NSSize(width: 64, height: 64))
      let side: CGFloat = 72
      dragging.setDraggingFrame(CGRect(x: rect.midX - side / 2,
                                       y: rect.minY + 6,
                                       width: side,
                                       height: side),
                                contents: image)
      beginDraggingSession(with: [dragging],
                           event: event,
                           source: self)
    }

    func draggingSession(_: NSDraggingSession,
                         sourceOperationMaskFor _: NSDraggingContext) -> NSDragOperation
    {
      .copy
    }
  }

  extension Kraken.AssetBrowserView: Kraken.Dismantling
  {
    func dismantle()
    {
      stop()
    }
  }
#else
  extension Kraken.AssetBrowserView: Kraken.Dismantling
  {
    func dismantle()
    {
      stop()
    }
  }

  extension Kraken.AssetBrowserView: UIScrollViewDelegate
  {
    func scrollViewDidScroll(_ scrollView: UIScrollView)
    {
      tileOffset = scrollView.contentOffset.y
      invalidate()
    }
  }

  extension Kraken
  {
    /// The asset browser's scroller.
    final class TileScroller: UIScrollView
    {
      var catalogWidth: CGFloat = 0

      override func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool
      {
        guard recognizer === panGestureRecognizer, let host = recognizer.view else { return super.gestureRecognizerShouldBegin(recognizer) }
        return recognizer.location(in: host).x >= catalogWidth
          && super.gestureRecognizerShouldBegin(recognizer)
      }
    }
  }
#endif
