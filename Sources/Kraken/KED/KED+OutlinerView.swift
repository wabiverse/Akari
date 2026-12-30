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

import CxxStdlib
import Foundation
import HdAkari
import HydraKit
import SwiftCrossUI
#if os(macOS)
  import AppKit
  import AppKitBackend
#else
  import UIKit
#endif

extension Kraken
{
  final class PrimOutlinerView: CanvasView
  {
    private let layout: Layout
    /// The area it shows in, for its editor button. Touch has none.
    var slot: AreaSlot?
    private var timer: Timer?
    private var rows: [OutlinerRow] = []
    private var expanded: Set<String> = []
    private var seeded = false
    private var revision = -1
    /// Whether the rows were listed with every prim on the stage, or with only the scene.
    private var everything = false
    private var scanning = false
    private var offset: CGFloat = 0
    /// How far the header is scrolled sideways when its buttons need more room than the outliner has.
    private var headerScroll: CGFloat = 0
    private var hovered: CGPoint?
    #if os(macOS)
      private var tracking: NSTrackingArea?
      /// A row that was pressed and where it was pressed. It becomes a drag once the pointer moves a few points.
      private var grab: (path: String, start: CGPoint, dragging: Bool)?
      /// Where a dragged prim lands, which is either a row to nest under or the stage root below every row.
      private var landing: String?
    #endif
    private var revealed: String?
    private var pendingReveal: String?
    /// The text in the search box, and whether the listed rows are the results of a search.
    private var query = ""
    private var searched = false
    #if os(macOS)
      private let searchBox = TextBoxView()
    #else
      private let searchBox = UITextField()
    #endif

    private static let touch = Lib.FormFactor.isTouch
    private static let rowHeight: CGFloat = touch ? 36 : 20
    /// The header holds the title, the search and the view buttons.
    private static let titleHeight: CGFloat = touch ? 34 : 26
    private static let searchHeight: CGFloat = touch ? 26 : 20
    private static let searchWidth: CGFloat = 140
    /// How narrow the search gets before the header runs past the outliner's edge.
    private static let narrowSearchWidth: CGFloat = 80
    private static let header: CGFloat = titleHeight
    private static let indent: CGFloat = touch ? 18 : 16
    /// The width of the eye and checkbox columns, wide enough to tap.
    private static let column: CGFloat = touch ? 40 : 20
    private static let background = PlatformColor(white: 0.157, alpha: 1)
    private static let alternate = PlatformColor(white: 0.172, alpha: 1)
    private static let bar = PlatformColor(white: 0.19, alpha: 1)
    private static let selected = PlatformColor(red: 0.2, green: 0.3, blue: 0.5, alpha: 1)
    private static let active = PlatformColor(red: 0.278, green: 0.447, blue: 0.702, alpha: 1)
    private static let ink = PlatformColor(white: 0.88, alpha: 1)
    private static let dim = PlatformColor(white: 0.5, alpha: 1)
    private static let font = PlatformFont.systemFont(ofSize: touch ? 14 : 11)
    private static let badgeFont = PlatformFont.systemFont(ofSize: 8, weight: .bold)

    init(layout: Layout)
    {
      self.layout = layout
      super.init()
      let timer = Timer(timeInterval: 0.1, repeats: true)
      { [weak self] _ in
        MainActor.assumeIsolated { self?.tick() }
      }

      RunLoop.main.add(timer, forMode: .common)
      self.timer = timer

      #if os(macOS)
        searchBox.searching = true
        searchBox.onChange = { [weak self] in self?.search($0) }
      #else
        searchBox.attributedPlaceholder = SearchField.placeholder(Self.font)
        searchBox.font = Self.font
        searchBox.textColor = Self.ink
        searchBox.backgroundColor = Self.background
        searchBox.layer.cornerRadius = 4
        searchBox.leftView = SearchField.MagnifierGlyph(frame: CGRect(x: 0,
                                                                      y: 0,
                                                                      width: SearchField.inset,
                                                                      height: Self.searchHeight))
        searchBox.leftViewMode = .always
        searchBox.clearButtonMode = .whileEditing
        searchBox.addTarget(self,
                            action: #selector(searchEdited),
                            for: .editingChanged)
      #endif
      addSubview(searchBox)
    }

    #if os(macOS)
      /// The search box is placed again whenever the view's size changes. This overrides setFrameSize, because an
      /// override of layout() would clash with the layout property.
      override func setFrameSize(_ newSize: NSSize)
      {
        super.setFrameSize(newSize)
        placeSearchBox()
      }
    #else
      override func layoutSubviews()
      {
        super.layoutSubviews()
        placeSearchBox()
      }

      @objc private func searchEdited()
      {
        search(searchBox.text ?? "")
      }
    #endif

    private func placeSearchBox()
    {
      headerScroll = min(max(headerScroll, 0), headerWidth - bounds.width)
      searchBox.frame = searchFrame.offsetBy(dx: -headerScroll, dy: 0)
      #if os(macOS)
        // Only a header wider than the outliner fades at its edges, and the search fades along with it.
        if headerWidth > bounds.width
        {
          EdgeFade.mask(searchBox,
                        within: bounds.width)
        }
        else { searchBox.layer?.mask = nil }
      #endif
    }

    /// The width the header's editor button, title, narrowest search and view buttons need side by side, or the
    /// outliner's width when that is more. A narrower outliner keeps them in place and scrolls the header sideways.
    private var headerWidth: CGFloat
    {
      let buttons: CGFloat = Self.touch ? 64 : 46
      return max(bounds.width, lead + 90 + Self.narrowSearchWidth + 8 + buttons * 2 + 8)
    }

    /// The search sits before the view buttons and shrinks to leave room for the title.
    private var searchFrame: CGRect
    {
      let end = viewButtons().scene.minX - 8
      let width = min(Self.searchWidth, max(0, end - lead - 90))
      return CGRect(x: end - width,
                    y: ((Self.titleHeight - Self.searchHeight) / 2).rounded(),
                    width: width,
                    height: Self.searchHeight)
    }

    /// Lists only the prims whose names contain `text`, along with the prims above them. An empty search lists every
    /// row again.
    private func search(_ text: String)
    {
      let text = text.trimmingCharacters(in: .whitespaces)
      guard text != query else { return }

      query = text
      offset = 0
      rescan()
    }

    func stop()
    {
      timer?.invalidate()
      timer = nil
    }

    private func tick()
    {
      if layout.sceneRevision != revision
        || layout.outlinerShowsEverything != everything
        || (rows.isEmpty && !scanning)
      {
        rescan()
      }

      if let active = layout.selection.last, active != revealed
      {
        revealed = active
        reveal(active)
      }

      invalidate()
    }

    /// Opens the parents of a newly selected prim and scrolls to it, so the outliner follows a pick in the viewport.
    private func reveal(_ path: String)
    {
      // A prim that already has a row already has its parents open. A material can also have rows under several meshes.
      if rows.contains(where: { $0.path == path })
      {
        scroll(to: path)
        return
      }

      var parent = ""
      var opened = false
      for component in path.split(separator: "/").dropLast()
      {
        parent += "/" + component
        if !expanded.contains(parent)
        {
          expanded.insert(parent)
          opened = true
        }
      }

      if opened
      {
        pendingReveal = path
        rescan()
      }
      else
      {
        scroll(to: path)
      }
    }

    private func scroll(to path: String)
    {
      let matches = rows.indices.filter { rows[$0].path == path }
      guard let i = matches.first else { return }
      let visible = bounds.height - Self.header
      func shown(_ i: Int) -> Bool
      {
        let top = CGFloat(i) * Self.rowHeight
        return top >= offset && top + Self.rowHeight <= offset + visible
      }

      // The list doesn't scroll while any of the prim's rows is already in view.
      guard !matches.contains(where: shown) else { return }

      offset = CGFloat(i) * Self.rowHeight - (visible - Self.rowHeight) / 2
      clampOffset()
    }

    private func rescan()
    {
      guard !scanning
      else
      {
        revision = -1
        return
      }

      scanning = true
      revision = layout.sceneRevision
      everything = layout.outlinerShowsEverything
      let expanded = expanded
      let seeded = seeded
      let everything = everything
      let query = query
      layout.onStage
      { [self] stage in
        var open = expanded
        if !seeded
        {
          let home = stage.GetDefaultPrim()
          if home.isValid { open.insert(home.path.string) }
          let roots = OutlinerScan.listed(stage.getPseudoRoot(), everything: everything)
          if roots.count == 1, let root = roots.first { open.insert(root.path.string) }
        }

        let rows = OutlinerScan.rows(stage,
                                     expanded: open,
                                     everything: everything,
                                     query: query)
        DispatchQueue.main.async
        { [weak self] in
          guard let self else { return }
          scanning = false
          if !rows.isEmpty, !self.seeded
          {
            self.seeded = true
            self.expanded = open
          }

          self.rows = rows
          searched = !query.isEmpty
          clampOffset()
          if let path = pendingReveal, rows.contains(where: { $0.path == path })
          {
            pendingReveal = nil
            scroll(to: path)
          }

          invalidate()
        }
      }
    }

    private func clampOffset()
    {
      let content = CGFloat(rows.count) * Self.rowHeight
      offset = max(0, min(offset, content - (bounds.height - Self.header)))
    }

    #if os(macOS)
      override func scrollWheel(with event: NSEvent)
      {
        // Over a header wider than the outliner, the wheel and the trackpad scroll the header sideways.
        let p = convert(event.locationInWindow, from: nil)
        let overflow = headerWidth - bounds.width
        if p.y < Self.titleHeight, overflow > 0
        {
          let sideways = abs(event.scrollingDeltaX) >= abs(event.scrollingDeltaY) ? event.scrollingDeltaX : event.scrollingDeltaY
          headerScroll -= event.hasPreciseScrollingDeltas ? sideways : sideways * 12
          placeSearchBox()
          invalidate()
          return
        }

        offset -= event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 1 : Self.rowHeight)
        clampOffset()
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

    private func row(at p: CGPoint) -> Int?
    {
      guard p.y >= Self.header else { return nil }
      let i = Int((p.y - Self.header + offset) / Self.rowHeight)
      return rows.indices.contains(i) ? i : nil
    }

    private func eyeRect(_ y: CGFloat) -> CGRect
    {
      CGRect(x: bounds.maxX - 2 * Self.column - 4,
             y: y,
             width: Self.column,
             height: Self.rowHeight)
    }

    private func checkRect(_ y: CGFloat) -> CGRect
    {
      CGRect(x: bounds.maxX - Self.column - 2,
             y: y,
             width: Self.column,
             height: Self.rowHeight)
    }

    /// The 20 point square a row's glyph is drawn in, centered in a wider tap column.
    private static func glyph(_ r: CGRect) -> CGRect
    {
      CGRect(x: r.midX - 10,
             y: r.midY - 10,
             width: 20,
             height: 20)
    }

    private func rowY(_ i: Int) -> CGFloat
    {
      Self.header + CGFloat(i) * Self.rowHeight - offset
    }

    /// A press on row `i` at `p`, which hits a disclosure, the eye, the checkbox or the row itself.
    private func activate(at p: CGPoint,
                          extend: Bool,
                          recursive: Bool,
                          twice: Bool)
    {
      if p.y < Self.titleHeight
      {
        // The header's buttons sit where its scroll puts them.
        let p = CGPoint(x: p.x + headerScroll, y: p.y)
        #if os(macOS)
          if let slot, kindButton.contains(p)
          {
            AreaKindMenu.show(for: slot,
                              layout: layout,
                              at: CGPoint(x: kindButton.minX - headerScroll + 12, y: kindButton.maxY + 12),
                              in: self)
            return
          }
        #endif
        let buttons = viewButtons()
        if buttons.scene.contains(p) { showEverything(false) }
        else if buttons.everything.contains(p) { showEverything(true) }
        return
      }

      guard let i = row(at: p) else { return }
      let r = rows[i]
      let y = rowY(i)
      let left = CGFloat(r.depth) * Self.indent
      let disclosure = Self.touch ? CGRect(x: left,
                                           y: y,
                                           width: 20 + Self.indent,
                                           height: Self.rowHeight)
        : CGRect(x: 6 + left,
                 y: y,
                 width: 14,
                 height: Self.rowHeight)
      // A search shows every prim it found opened, so its rows can't be closed.
      if r.hasChildren, disclosure.contains(p), !searched
      {
        toggle(r.path, recursive: recursive)
      }
      else if let skeleton = r.skeleton, let joint = r.joint
      {
        // A bone row picks the bone, and starts posing its character if it isn't already being posed.
        layout.pickBone(joint,
                        of: skeleton,
                        extend: extend)
      }
      else if r.holder != nil
      {
        // A material row under its geometry selects the material itself, and the properties panel then edits it.
        layout.select([r.path], extend: extend)
      }
      else if eyeRect(y).contains(p)
      {
        setHidden(r.path, !r.hidden)
      }
      else if checkRect(y).contains(p), !r.proxy
      {
        setActive(r.path, !r.active)
      }
      else if twice, r.kind == .clip
      {
        // A clip has nothing to frame, so a double click plays it on its character instead.
        layout.playClip(r.path)
      }
      else if twice
      {
        layout.select([r.path])
        layout.frameSelected()
      }
      else
      {
        layout.select([r.path], extend: extend)
      }

      invalidate()
    }

    /// Switches between showing only the scene and showing every prim on the stage, including material networks.
    private func showEverything(_ everything: Bool)
    {
      guard layout.outlinerShowsEverything != everything else { return }

      layout.outlinerShowsEverything = everything
      rescan()
      invalidate()
    }

    /// Returns the entries the menu offers over any row, or over the empty space below the rows.
    private func listEntries() -> [MenuEntry]
    {
      let l = layout
      return [
        layout.outlinerShowsEverything ? MenuEntry("Show Scene Only") { [weak self] in self?.showEverything(false) }
          : MenuEntry("Show All Prims") { [weak self] in self?.showEverything(true) },
        MenuEntry("Purge Unused Materials") { l.purgeUnusedMaterials() },
        MenuEntry("Purge Empty Groups") { l.purgeEmptyGroups() },
      ]
    }

    /// The commands for the row under `p`, which joins the selection first.
    private func menuEntries(at p: CGPoint) -> [MenuEntry]
    {
      guard p.y >= Self.header else { return [] }
      guard let i = row(at: p) else { return listEntries() }
      guard rows[i].kind != .bone else { return [] }
      let r = rows[i]
      if !layout.selection.contains(r.path) { layout.select([r.path]) }
      // A material row under its geometry isn't part of the scene's hierarchy, so it can't be hidden or framed.
      guard r.holder == nil else { return listEntries() }

      let l = layout
      let paths = layout.selection
      let play: [MenuEntry] = r.kind == .clip ? [
        MenuEntry("Play Clip") { l.playClip(r.path) },
        .separator,
      ] : []
      return play + [
        MenuEntry("View Selected") { l.frameSelected() },
        .separator,
        MenuEntry(r.expandedTitle(expanded.contains(r.path))) { [weak self] in self?.toggle(r.path,
                                                                                            recursive: true) },
        MenuEntry("Hide in Viewport") { [weak self] in paths.forEach { self?.setHidden($0, true) } },
        MenuEntry("Show in Viewport") { [weak self] in paths.forEach { self?.setHidden($0, false) } },
        r.active ? MenuEntry("Deactivate") { [weak self] in paths.forEach { self?.setActive($0, false) } }
          : MenuEntry("Activate") { [weak self] in paths.forEach { self?.setActive($0, true) } },
        .separator,
        MenuEntry("Duplicate") { l.duplicateSelected {} },
        MenuEntry("Delete") { l.deletePicked() },
        .separator,
      ] + listEntries()
    }

    #if os(macOS)
      override func mouseDown(with event: NSEvent)
      {
        let flags = event.modifierFlags
        let p = convert(event.locationInWindow, from: nil)
        activate(at: p,
                 extend: flags.contains(.shift) || flags.contains(.command),
                 recursive: flags.contains(.shift),
                 twice: event.clickCount == 2)

        // A press on the name can become a drag, but a press on the eye or checkbox can't.
        grab = nil
        if let i = row(at: p), !rows[i].proxy, rows[i].kind != .bone, rows[i].holder == nil, p.x < eyeRect(rowY(i)).minX
        {
          grab = (rows[i].path, p, false)
        }
      }

      override func mouseDragged(with event: NSEvent)
      {
        guard var grab else { return }
        let p = convert(event.locationInWindow, from: nil)
        if !grab.dragging, hypot(p.x - grab.start.x, p.y - grab.start.y) < 4 { return }
        grab.dragging = true
        self.grab = grab
        landing = landing(at: p, moving: moving(grab.path))
        // The pointer holds the rows while they move, and shows when they can't be dropped where it is.
        (landing == nil ? NSCursor.operationNotAllowed : NSCursor.closedHand).set()
        invalidate()
      }

      override func mouseUp(with _: NSEvent)
      {
        defer
        {
          if grab?.dragging == true { NSCursor.arrow.set() }
          grab = nil
          landing = nil
          invalidate()
        }

        guard let grab, grab.dragging, let landing else { return }
        layout.select(moving(grab.path))
        layout.parentSelected(to: landing)
        { [weak self] moved in
          guard let self, !moved.isEmpty, landing != "/" else { return }
          expanded.insert(landing)
          rescan()
        }
      }

      /// What a drag from `path` carries, which is the whole selection when the row is part of it.
      private func moving(_ path: String) -> [String]
      {
        layout.selection.contains(path) ? layout.selection : [path]
      }

      /// The prim a drag at `p` nests under. It is the stage root below every row, and nil where the drag can't go.
      private func landing(at p: CGPoint,
                           moving paths: [String]) -> String?
      {
        func parent(_ path: String) -> String
        {
          let up = (path as NSString).deletingLastPathComponent
          return up.isEmpty ? "/" : up
        }

        guard p.y >= Self.header else { return nil }
        guard let i = row(at: p) else { return paths.allSatisfy { parent($0) == "/" } ? nil : "/" }

        // A prim never goes into itself or anything under it, nor into an instance's shared prims.
        let target = rows[i]
        if target.proxy
          || paths.contains(where: { target.path == $0 || target.path.hasPrefix($0 + "/") })
        {
          return nil
        }

        return paths.allSatisfy { parent($0) == target.path } ? nil : target.path
      }

      /// Outlines the row a drag lands in, or draws a line under every row for the stage root.
      private func drawLanding(_ target: String)
      {
        Self.active.setStroke()
        if target == "/"
        {
          let y = min(rowY(rows.count), bounds.maxY - 2)
          let line = PlatformBezierPath(rect: CGRect(x: 4,
                                                     y: y,
                                                     width: bounds.width - 8,
                                                     height: 0))
          line.lineWidth = 2
          line.stroke()
          return
        }

        guard let i = rows.firstIndex(where: { $0.path == target }) else { return }
        let box = PlatformBezierPath(roundedRect: CGRect(x: 1,
                                                         y: rowY(i) + 1,
                                                         width: bounds.width - 2,
                                                         height: Self.rowHeight - 2),
                                     xRadius: 3,
                                     yRadius: 3)
        box.lineWidth = 1.5
        box.stroke()
      }

      override func rightMouseDown(with event: NSEvent)
      {
        let p = convert(event.locationInWindow, from: nil)
        let entries = menuEntries(at: p)
        guard !entries.isEmpty else { return }
        MenuPanel.show(MenuEntry.menu(entries),
                       at: CGPoint(x: p.x, y: p.y + 4),
                       in: self)
      }
    #else
      /// Where a finger landed and how far the list was scrolled at that moment, so that a drag scrolls instead of
      /// picking.
      private var drag: (start: CGPoint, offset: CGFloat, scrolling: Bool)?

      override func pointerDown(at point: CGPoint)
      {
        drag = (point, offset, false)
      }

      override func pointerDragged(to point: CGPoint)
      {
        guard var drag else { return }
        drag.scrolling = drag.scrolling || abs(point.y - drag.start.y) > 6
        if drag.scrolling
        {
          offset = drag.offset - (point.y - drag.start.y)
          clampOffset()
          invalidate()
        }

        self.drag = drag
      }

      override func pointerUp(at _: CGPoint)
      {
        defer { drag = nil }
        guard let drag, !drag.scrolling else { return }
        activate(at: drag.start,
                 extend: false,
                 recursive: false,
                 twice: false)
      }

      override func pointerCancelled()
      {
        drag = nil
      }

      override func pointerDoubleTapped(at point: CGPoint)
      {
        activate(at: point,
                 extend: false,
                 recursive: false,
                 twice: true)
      }

      override func didMoveToWindow()
      {
        super.didMoveToWindow()
        if interactions.isEmpty { addInteraction(UIContextMenuInteraction(delegate: self)) }
      }
    #endif

    private func toggle(_ path: String,
                        recursive: Bool)
    {
      if expanded.contains(path)
      {
        expanded = expanded.filter { $0 != path && !(recursive && $0.hasPrefix(path + "/")) }
        // A material row closes with the geometry it is listed under, wherever the material itself lives.
        rows = rows.filter
        { row in
          guard let holder = row.holder else { return !row.path.hasPrefix(path + "/") }

          return holder != path && !holder.hasPrefix(path + "/")
        }
        clampOffset()
        return
      }

      expanded.insert(path)
      if recursive
      {
        for r in rows where r.path.hasPrefix(path + "/") && r.hasChildren
        {
          expanded.insert(r.path)
        }
      }

      rescan()
    }

    private func setHidden(_ path: String,
                           _ hidden: Bool)
    {
      layout.checkpoint(hidden ? "Hide" : "Unhide")
      layout.onStage { stage in SceneEdit.setHidden(stage, path, hidden) }
      layout.primsChanged()
    }

    private func setActive(_ path: String,
                           _ active: Bool)
    {
      layout.checkpoint(active ? "Activate" : "Deactivate")
      layout.onStage { stage in SceneEdit.setActive(stage, path, active) }
      layout.primsChanged()
    }

    // MARK: drawing

    override func draw(_: CGRect)
    {
      Self.background.setFill()
      bounds.fill()
      // The picked bones light their rows, as the selected prims do.
      let selection = Set(layout.selection).union(pickedBones())
      let first = max(0, Int(offset / Self.rowHeight))
      let last = min(rows.count, first + Int(bounds.height / Self.rowHeight) + 2)
      if first < last
      {
        for i in first ..< last
        {
          let r = rows[i]
          let inside = !expanded.contains(r.path) && selection.contains { $0.hasPrefix(r.path + "/") }
          drawRow(r,
                  at: rowY(i),
                  index: i,
                  selected: selection.contains(r.path),
                  holdsSelection: inside)
        }
      }

      #if os(macOS)
        if let landing, grab?.dragging == true { drawLanding(landing) }
      #endif

      Self.bar.setFill()
      CGRect(x: 0,
             y: 0,
             width: bounds.width,
             height: Self.header).fill()
      PlatformColor(white: 0.09, alpha: 1).setFill()
      CGRect(x: 0,
             y: Self.header - 1,
             width: bounds.width,
             height: 1).fill()
      let middle = Self.titleHeight / 2
      let context = drawingContext
      context?.saveGState()
      context?.clip(to: CGRect(x: 0,
                               y: 0,
                               width: bounds.width,
                               height: Self.titleHeight))
      context?.translateBy(x: -headerScroll, y: 0)
      #if os(macOS)
        if let slot
        {
          let hot = hovered.map { kindButton.contains(CGPoint(x: $0.x + headerScroll, y: $0.y)) } ?? false
          AreaKindButtonView.draw(layout.areaKind(in: slot),
                                  in: kindButton,
                                  hovered: hot)
        }
      #endif
      drawStageIcon(in: CGRect(x: lead + 10,
                               y: middle - 6,
                               width: 12,
                               height: 12))
      let buttons = viewButtons()
      let title = layout.departmentName.isEmpty ? "Stage" : "Stage · \(layout.departmentName)"
      let line = Self.font.pointSize + 4
      (title as NSString).draw(with: CGRect(x: lead + 28,
                                            y: (middle - line / 2).rounded(.up),
                                            width: max(0, searchFrame.minX - lead - 34),
                                            height: line),
                               options: [
                                 .usesLineFragmentOrigin,
                                 .truncatesLastVisibleLine,
                               ],
                               attributes: [
                                 .font: Self.font,
                                 .foregroundColor: Self.ink,
                               ],
                               context: nil)
      drawViewButton("Scene",
                     in: buttons.scene,
                     on: !layout.outlinerShowsEverything)
      drawViewButton("All",
                     in: buttons.everything,
                     on: layout.outlinerShowsEverything)
      context?.restoreGState()

      #if os(macOS)
        EdgeFade.draw(in: CGRect(x: 0,
                                 y: 0,
                                 width: bounds.width,
                                 height: Self.titleHeight - 1),
                      color: Self.bar,
                      leading: headerScroll > 0,
                      trailing: headerScroll < headerWidth - bounds.width)
      #endif
    }

    /// Where the title starts, after the editor button if there is one.
    private var lead: CGFloat
    {
      slot == nil ? 0 : kindButton.maxX + 4
    }

    /// The editor button at the start of the header.
    private var kindButton: CGRect
    {
      CGRect(x: 6,
             y: 3,
             width: AreaKindButton.width,
             height: Self.titleHeight - 6)
    }

    /// Returns the two view buttons at the right edge of the header. One shows only the scene, and the other shows
    /// every prim on the stage.
    private func viewButtons() -> (scene: CGRect, everything: CGRect)
    {
      let width: CGFloat = Self.touch ? 64 : 46
      let everything = CGRect(x: headerWidth - 8 - width,
                              y: 4,
                              width: width,
                              height: Self.titleHeight - 8)
      return (everything.offsetBy(dx: -width, dy: 0), everything)
    }

    private func drawViewButton(_ label: String,
                                in r: CGRect,
                                on: Bool)
    {
      (on ? Self.active : PlatformColor(white: 0.24, alpha: 1)).setFill()
      PlatformBezierPath(roundedRect: r.insetBy(dx: 0.5, dy: 0),
                         xRadius: 3,
                         yRadius: 3).fill()
      let attributes: [NSAttributedString.Key: Any] = [
        .font: Self.font,
        .foregroundColor: on ? PlatformColor.white : Self.ink,
      ]
      let size = (label as NSString).size(withAttributes: attributes)
      (label as NSString).draw(at: CGPoint(x: r.midX - size.width / 2, y: r.midY - size.height / 2),
                               withAttributes: attributes)
    }

    private func drawRow(_ r: OutlinerRow,
                         at y: CGFloat,
                         index: Int,
                         selected: Bool,
                         holdsSelection: Bool)
    {
      let rect = CGRect(x: 0,
                        y: y,
                        width: bounds.width,
                        height: Self.rowHeight)
      if selected
      {
        (layout.selection.last == r.path ? Self.active : Self.selected).setFill()
        rect.fill()
      }
      else if holdsSelection
      {
        Self.selected.withAlphaComponent(0.45).setFill()
        rect.fill()
      }
      else if index % 2 == 1
      {
        Self.alternate.setFill()
        rect.fill()
      }

      if let hovered, rect.contains(hovered), !selected
      {
        PlatformColor(white: 1, alpha: 0.04).setFill()
        rect.fill()
      }

      // The row's glyphs sit on a 20 point line in the middle of the row.
      let y = y + (Self.rowHeight - 20) / 2
      var x = 6 + CGFloat(r.depth) * Self.indent
      if r.hasChildren
      {
        drawDisclosure(open: searched || expanded.contains(r.path),
                       in: CGRect(x: x + 2,
                                  y: y + 6,
                                  width: 8,
                                  height: 8))
      }
      x += 14
      drawTypeIcon(r, in: CGRect(x: x,
                                 y: y + 4,
                                 width: 12,
                                 height: 12))
      x += 18

      let faded = !r.active
        || !r.defined
        || r.hidden
        || r.bare
      let color = r.proxy ? PlatformColor(red: 0.55, green: 0.65, blue: 0.8, alpha: 1)
        : r.instance ? PlatformColor(red: 0.6, green: 0.78, blue: 1, alpha: 1) : Self.ink
      let attributes: [NSAttributedString.Key: Any] = [
        .font: Self.font,
        .foregroundColor: faded ? color.withAlphaComponent(0.45) : color,
      ]
      let nameRight = bounds.maxX - 2 * Self.column - 10 - CGFloat(r.arcs.count) * 11
      let name = r.name as NSString
      let line = Self.font.pointSize + 4
      name.draw(with: CGRect(x: x,
                             y: (y + 10 - line / 2).rounded(.up),
                             width: max(0, nameRight - x),
                             height: line),
                options: [
                  .usesLineFragmentOrigin,
                  .truncatesLastVisibleLine,
                ],
                attributes: attributes,
                context: nil)

      var bx = nameRight + 2
      for arc in r.arcs
      {
        drawBadge(arc, in: CGRect(x: bx,
                                  y: y + 5,
                                  width: 10,
                                  height: 10))
        bx += 11
      }

      // A bone isn't a prim and a material isn't drawn, so neither one can be hidden or deactivated.
      guard r.kind != .bone, r.holder == nil else { return }

      drawEye(open: !r.hidden, in: Self.glyph(eyeRect(y)).insetBy(dx: 3, dy: 5))
      if !r.proxy { drawCheck(on: r.active, in: Self.glyph(checkRect(y)).insetBy(dx: 4, dy: 4)) }
    }

    /// The rows of the bones picked in pose mode, found by their paths under the skeleton.
    private func pickedBones() -> [String]
    {
      guard let rig = layout.posing.rig else { return [] }

      return layout.posing.picked.compactMap { rig.names.indices.contains($0) ? rig.skeleton + "/" + rig.names[$0] : nil }
    }

    private func drawDisclosure(open: Bool,
                                in r: CGRect)
    {
      let path = PlatformBezierPath()
      if open
      {
        path.move(to: CGPoint(x: r.minX, y: r.minY + 1))
        path.line(to: CGPoint(x: r.maxX, y: r.minY + 1))
        path.line(to: CGPoint(x: r.midX, y: r.maxY - 1))
      }
      else
      {
        path.move(to: CGPoint(x: r.minX + 1, y: r.minY))
        path.line(to: CGPoint(x: r.maxX - 1, y: r.midY))
        path.line(to: CGPoint(x: r.minX + 1, y: r.maxY))
      }

      path.close()
      Self.dim.setFill()
      path.fill()
    }

    private func drawStageIcon(in r: CGRect)
    {
      PlatformColor(white: 0.85, alpha: 1).setStroke()
      for k in 0 ..< 3
      {
        let layer = PlatformBezierPath(roundedRect: CGRect(x: r.minX,
                                                           y: r.minY + CGFloat(k) * 4,
                                                           width: r.width,
                                                           height: 3),
                                       xRadius: 1,
                                       yRadius: 1)
        layer.lineWidth = 1
        layer.stroke()
      }
    }

    /// Draws a row's icon from the same line drawings that the add menu and the Swift console use, in the same colors.
    private func drawTypeIcon(_ row: OutlinerRow,
                              in r: CGRect)
    {
      let icon = Self.icon(row)
      icon.draw(in: r,
                color: icon.tint,
                width: Self.touch ? 1.3 : 1.15)
    }

    /// Returns the icon that fits a row's prim type. Each icon is drawn in its own tint, the color the script editor
    /// gives the word that makes that kind of prim.
    private static func icon(_ row: OutlinerRow) -> PrimIcon
    {
      switch row.type
      {
        case _ where row.kind == .bone: .bone
        case "SkelAnimation": .clip
        case "SkelRoot": .character
        case "Skeleton": .armature
        case "SphereLight": .pointLight
        case "DistantLight": .sunLight
        case "RectLight",
             "DiskLight",
             "PortalLight": .areaLight
        case "CylinderLight": .tubeLight
        case "SpatialAudio": .sound
        case "DomeLight",
             "DomeLight_1": .domeLight
        case "Material": .material
        case "Shader": .shader
        case "NodeGraph": .nodeGraph
        case "Mesh",
             "TetMesh": .mesh
        case "Cube": .cube
        case "Sphere": .uvSphere
        case "Cylinder",
             "Cylinder_1",
             "Capsule",
             "Capsule_1": .cylinder
        case "Cone": .cone
        case "Plane": .plane
        case "NurbsPatch": .grid
        case "BasisCurves",
             "NurbsCurves",
             "HermiteCurves": .curves
        case "Points": .points
        case "PointInstancer": .instancer
        case "GeomSubset": .subset
        case "Volume": .volume
        case "Scope",
             "": .scope
        default: fallback(row)
      }
    }

    /// Returns the icon for a prim type that the list above doesn't name, based on what kind of prim it is.
    private static func fallback(_ row: OutlinerRow) -> PrimIcon
    {
      if row.instance || row.proxy { return .instance }

      return switch row.kind
      {
        case .camera: .camera
        case .light: .pointLight
        case .shading: .shader
        case .geometry: .mesh
        case .group: .scope
        case .bone: .bone
        case .clip: .clip
        case .other where row.type == "Xform": .empty
        case .other: .prim
      }
    }

    /// A composition arc's letter, colored by its kind: references, payloads, variants, inherits and specializes.
    private func drawBadge(_ arc: OutlinerArc,
                           in r: CGRect)
    {
      let color = switch arc
      {
        case .references: PlatformColor(red: 0.45, green: 0.62, blue: 0.95, alpha: 1)
        case .payloads: PlatformColor(red: 0.62, green: 0.48, blue: 0.9, alpha: 1)
        case .variants: PlatformColor(red: 0.4, green: 0.75, blue: 0.6, alpha: 1)
        case .inherits: PlatformColor(red: 0.9, green: 0.62, blue: 0.35, alpha: 1)
        case .specializes: PlatformColor(red: 0.85, green: 0.5, blue: 0.6, alpha: 1)
      }

      color.withAlphaComponent(0.85).setFill()
      let letter = arc.letter
      PlatformBezierPath(roundedRect: r,
                         xRadius: 2,
                         yRadius: 2).fill()
      let attributes: [NSAttributedString.Key: Any] = [
        .font: Self.badgeFont,
        .foregroundColor: PlatformColor(white: 0.08, alpha: 1),
      ]
      let size = (letter as NSString).size(withAttributes: attributes)
      (letter as NSString).draw(at: CGPoint(x: r.midX - size.width / 2, y: r.midY - size.height / 2),
                                withAttributes: attributes)
    }

    private func drawEye(open: Bool,
                         in r: CGRect)
    {
      let color = open ? Self.ink : Self.dim
      color.setStroke()
      let lid = PlatformBezierPath()
      lid.move(to: CGPoint(x: r.minX, y: r.midY))
      lid.curve(to: CGPoint(x: r.maxX, y: r.midY),
                controlPoint1: CGPoint(x: r.minX + r.width * 0.3, y: r.minY - 2),
                controlPoint2: CGPoint(x: r.maxX - r.width * 0.3, y: r.minY - 2))
      if open
      {
        lid.curve(to: CGPoint(x: r.minX, y: r.midY),
                  controlPoint1: CGPoint(x: r.maxX - r.width * 0.3, y: r.maxY + 2),
                  controlPoint2: CGPoint(x: r.minX + r.width * 0.3, y: r.maxY + 2))
      }

      lid.lineWidth = 1.1
      lid.stroke()
      if open
      {
        color.setFill()
        PlatformBezierPath(ovalIn: CGRect(x: r.midX - 2,
                                          y: r.midY - 2,
                                          width: 4,
                                          height: 4)).fill()
      }
    }

    private func drawCheck(on: Bool,
                           in r: CGRect)
    {
      let box = PlatformBezierPath(roundedRect: r,
                                   xRadius: 2.5,
                                   yRadius: 2.5)
      (on ? Self.active : PlatformColor(white: 0.33, alpha: 1)).setFill()
      box.fill()
      guard on else { return }
      PlatformColor.white.setStroke()
      let tick = PlatformBezierPath()
      tick.move(to: CGPoint(x: r.minX + 2.5, y: r.midY))
      tick.line(to: CGPoint(x: r.midX - 0.5, y: r.maxY - 2.5))
      tick.line(to: CGPoint(x: r.maxX - 2, y: r.minY + 2.5))
      tick.lineWidth = 1.5
      tick.stroke()
    }
  }
}

extension Kraken.PrimOutlinerView: Kraken.Dismantling
{
  func dismantle()
  {
    stop()
  }
}

#if !os(macOS)
  extension Kraken.PrimOutlinerView: UIContextMenuInteractionDelegate
  {
    func contextMenuInteraction(_: UIContextMenuInteraction,
                                configurationForMenuAtLocation location: CGPoint) -> UIContextMenuConfiguration?
    {
      let entries = menuEntries(at: location)
      guard !entries.isEmpty else { return nil }
      return UIContextMenuConfiguration(identifier: nil,
                                        previewProvider: nil) { _ in Kraken.MenuEntry.menu(entries) }
    }
  }
#endif

extension Kraken.PrimOutliner: View
{
  var body: some View
  {
    Kraken.NativeView(make: { [layout] in Kraken.PrimOutlinerView(layout: layout) },
                      update: { [slot] view in
                        view.slot = slot
                        view.invalidate()
                      },
                      size: { ViewSize($0.width ?? Double(Kraken.Properties.width + 30), $0.height ?? Self.height) })
  }
}
