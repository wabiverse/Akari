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
#endif

extension Kraken.ScriptServer
{
  #if os(macOS)

    /// Returns the middle of each character on the screen by its path, which is where a click on its body lands.
    func characterPlaces() async throws -> [String: Any]
    {
      guard let viewport = layout.viewport, let window = viewport.window, let screen = NSScreen.screens.first
      else { throw Failure("the viewport isn't on screen") }

      let paths = layout.characters
      let time = layout.hydra.currentTimeCode
      let boxes = await onStage
      { stage in
        paths.map { Kraken.SceneEdit.worldBounds(stage, $0, time) ?? [] }
      }

      var out: [String: Any] = [:]
      for (path, box) in zip(paths, boxes) where box.count == 6
      {
        let low = SIMD3(box[0], box[1], box[2])
        let high = SIMD3(box[3], box[4], box[5])
        guard let middle = viewport.camera?.project((low + high) / 2) else { continue }

        let local = viewport.isFlipped ? middle : CGPoint(x: middle.x, y: viewport.bounds.height - middle.y)
        let shown = window.convertPoint(toScreen: viewport.convert(local, to: nil))
        out[path] = [
          Double(shown.x),
          Double(screen.frame.height - shown.y),
        ]
      }
      return out
    }

    /// Where the middle of a prim shows, counted from the top left of the main display.
    func projected(_ path: String) async throws -> [String: Any]
    {
      let time = layout.hydra.currentTimeCode
      let box = await onStage { Kraken.SceneEdit.worldBounds($0, path, time) ?? [] }
      guard box.count == 6 else { throw Failure("\(path) has no bounds") }
      let middle = SIMD3(box[0] + box[3], box[1] + box[4], box[2] + box[5]) / 2
      if let clay = layout.sculpt.viewport, let shown = clay.project(middle)
      {
        return try screenPlace(shown,
                               in: clay)
      }

      guard let viewport = layout.viewport, let shown = viewport.camera?.project(middle)
      else { throw Failure("\(path) isn't in view") }

      return try screenPlace(shown, in: viewport)
    }

    /// Turns a point from the top left of a view into one from the top left of the main display.
    private func screenPlace(_ shown: CGPoint,
                             in viewport: NSView) throws -> [String: Any]
    {
      guard let window = viewport.window, let screen = NSScreen.screens.first
      else { throw Failure("the viewport isn't on screen") }

      let local = viewport.isFlipped ? shown : CGPoint(x: shown.x, y: viewport.bounds.height - shown.y)
      let at = window.convertPoint(toScreen: viewport.convert(local, to: nil))
      return [
        "at": [
          Double(at.x),
          Double(screen.frame.height - at.y),
        ],
      ]
    }

    /// Returns where things stand on the screen, in points from the top left of the main display, the way mouse events
    /// are posted: the posed bones, the dope sheet frames and rows, the spline editor's knots, and the named sliders.
    func screenPlaces(in window: NSWindow) throws -> [String: Any]
    {
      guard let screen = NSScreen.screens.first else { throw Failure("there is no display") }

      // The viewport, when it is the one in this window.
      let viewport = layout.viewport.flatMap { $0.window === window ? $0 : nil }

      /// Cocoa counts up from the bottom of the main display, while mouse events count down from its top.
      func place(_ point: CGPoint,
                 in view: NSView) -> [Double]
      {
        let local = view.isFlipped ? point : CGPoint(x: point.x, y: view.bounds.height - point.y)
        let shown = window.convertPoint(toScreen: view.convert(local, to: nil))
        return [
          Double(shown.x),
          Double(screen.frame.height - shown.y),
        ]
      }

      var out: [String: Any] = [:]
      let frame = window.frame
      out["window"] = [
        Double(frame.minX),
        Double(screen.frame.height - frame.maxY),
        Double(frame.width),
        Double(frame.height),
      ]

      // Where the content starts, which is where the script's own pointer counts from.
      if let content = window.contentView { out["content"] = place(.zero, in: content) }

      // The part in sight of the text that has the caret, which is where typed keys go.
      if let text = window.firstResponder as? NSText
      {
        let sight = text.visibleRect
        let corner = place(CGPoint(x: sight.minX, y: sight.minY), in: text)
        out["caret"] = corner + [
          Double(sight.width),
          Double(sight.height),
        ]
      }

      // Each bone by its last name, with where its joint stands and the point halfway along its bone.
      let posing = layout.posing
      if posing.isActive, let rig = posing.rig, let viewport, let camera = viewport.camera, posing.jointToWorld.count == rig.names.count
      {
        var joints: [String: Any] = [:]
        for joint in rig.names.indices where !rig.inert.contains(joint)
        {
          let world = posing.jointToWorld[joint]
          let lead = joint < posing.leads.count ? posing.leads[joint] : -1
          let end = lead >= 0 && lead < rig.names.count ? posing.jointToWorld[lead] : world
          guard let head = camera.project(world), let middle = camera.project((world + end) / 2) else { continue }

          joints[rig.label(joint)] = [
            "joint": place(head, in: viewport),
            "bone": place(middle, in: viewport),
          ]
        }
        out["joints"] = joints
      }

      // Points spread over the garment that drapes, with where each shows, and which are pinned.
      if layout.cloth.running, let viewport, let camera = viewport.camera
      {
        let cloth = layout.cloth
        let every = max(cloth.surface.points.count / 400, 1)
        out["cloth"] = (0 ..< cloth.surface.points.count).filter { $0 % every == 0 || cloth.pins[$0] != nil }.compactMap
        { point -> [String: Any]? in
          guard let shown = camera.project(cloth.surface.points[point] / layout.metersPerUnit),
                viewport.bounds.contains(CGPoint(x: shown.x, y: shown.y)) else { return nil }

          return [
            "point": point,
            "pinned": cloth.pins[point] != nil,
            "at": place(shown, in: viewport),
          ]
        }
      }

      if let canvas = find(window.contentView, { $0 is Kraken.NodeCanvas }) as? Kraken.NodeCanvas, !canvas.isHiddenOrHasHiddenAncestor
      {
        out["nodes"] = canvas.places.mapValues { $0.mapValues { place($0, in: canvas) } }
      }

      // The dope sheet's frame zero and frame width along x, and the middle of each row by its title.
      if let sheet = find(window.contentView, { $0 is Kraken.DopeSheetView }) as? Kraken.DopeSheetView, !sheet.isHiddenOrHasHiddenAncestor
      {
        let geometry = sheet.geometry
        let zero = place(CGPoint(x: geometry.zero, y: 0), in: sheet)
        let one = place(CGPoint(x: geometry.zero + geometry.perFrame, y: 0), in: sheet)
        out["dopeSheet"] = [
          "zero": zero[0],
          "perFrame": one[0] - zero[0],
          "rows": geometry.rows.map
          {
            [
              "title": $0.title,
              "y": place(CGPoint(x: 0, y: $0.y), in: sheet)[1],
            ] as [String: Any]
          },
        ] as [String: Any]
      }

      // The sequence editor's frame zero and frame width along x, and each strip's left, top, width and height by its
      // track and name.
      if let editor = find(window.contentView, { $0 is Kraken.SequenceTracksView }) as? Kraken.SequenceTracksView, !editor.isHiddenOrHasHiddenAncestor
      {
        let geometry = editor.geometry
        let zero = place(CGPoint(x: geometry.zero, y: 0), in: editor)
        let one = place(CGPoint(x: geometry.zero + geometry.perFrame, y: 0), in: editor)
        out["sequence"] = [
          "zero": zero[0],
          "perFrame": one[0] - zero[0],
          "strips": Dictionary(uniqueKeysWithValues: geometry.strips.map
          { strip in
            let corner = place(CGPoint(x: strip.rect.minX, y: strip.rect.minY), in: editor)
            let far = place(CGPoint(x: strip.rect.maxX, y: strip.rect.maxY), in: editor)
            return (strip.name, [
              min(corner[0], far[0]),
              min(corner[1], far[1]),
              abs(far[0] - corner[0]),
              abs(far[1] - corner[1]),
            ])
          }),
        ] as [String: Any]
      }

      // The spline editor's graph as its left, top, width and height, and each curve in its channel list by its owner
      // and channel, with every knot's frame, value and place and where its two tangent handles stand.
      if let editor = find(window.contentView, { $0 is Kraken.SplineEditorView }) as? Kraken.SplineEditorView, !editor.isHiddenOrHasHiddenAncestor
      {
        let graph = editor.graphRect
        let corner = place(CGPoint(x: graph.minX, y: graph.minY), in: editor)
        let far = place(CGPoint(x: graph.maxX, y: graph.maxY), in: editor)
        out["splines"] = [
          "graph": [
            min(corner[0], far[0]),
            min(corner[1], far[1]),
            abs(far[0] - corner[0]),
            abs(far[1] - corner[1]),
          ],
          "curves": editor.places.map
          { curve in
            [
              "owner": curve.owner,
              "title": curve.title,
              "shown": curve.shown,
              "row": place(curve.row, in: editor),
              "knots": curve.knots.map
              { knot in
                [
                  "frame": knot.frame,
                  "value": knot.value,
                  "at": place(knot.at, in: editor),
                  "pre": place(knot.pre, in: editor),
                  "post": place(knot.post, in: editor),
                ] as [String: Any]
              },
            ] as [String: Any]
          },
        ] as [String: Any]
      }

      // The sliders a script can find by name, each as its left, top, width and height, followed by the low and high
      // ends of its range. A slider scrolled even partly out of its panel, or left in the window with no room, isn't a
      // place to press, so it isn't given until ui.reveal scrolls it into view.
      var sliders: [String: Any] = [:]
      for (name, slider) in namedSliders(in: window) where shows(slider)
      {
        let view: NSView = slider
        let corner = place(.zero, in: view)
        let far = place(CGPoint(x: view.bounds.width, y: view.bounds.height), in: view)
        sliders[name] = [
          min(corner[0], far[0]),
          min(corner[1], far[1]),
          abs(far[0] - corner[0]),
          abs(far[1] - corner[1]),
          slider.range.lowerBound,
          slider.range.upperBound,
        ]
      }
      out["sliders"] = sliders

      // The material preview's picture, with its left, top, width and height.
      if let view = layout.inspector.preview?.viewportRenderer?.drawnView(), view.window === window
      {
        out["preview"] = place(CGPoint(x: 0, y: view.isFlipped ? 0 : view.bounds.height), in: view) + [
          Double(view.bounds.width),
          Double(view.bounds.height),
        ]
      }

      // Every line of text that is showing, which is how a button, a panel's header or a menu's option is found, from
      // the top of the window down. Each has its left, top, width and height.
      var lines: [(text: String, frame: [Double])] = []
      for label in labels(in: window) where shows(label)
      {
        let corner: [Double] = place(.zero, in: label)
        let far: [Double] = place(CGPoint(x: label.bounds.width, y: label.bounds.height), in: label)
        let frame: [Double] = [
          min(corner[0], far[0]),
          min(corner[1], far[1]),
          abs(far[0] - corner[0]),
          abs(far[1] - corner[1]),
        ]
        // an empty search box is found by its placeholder
        lines.append((label.stringValue.isEmpty ? label.placeholderAttributedString?.string ?? "" : label.stringValue, frame))
      }

      // A popup button and the menus that are open draw their own titles.
      let popups = menus(in: window.contentView).filter { shows($0) }.map { ($0.title, $0.bounds, $0 as NSView) }
      let menus = Kraken.MenuPanel.lines.filter { $0.2.window === window }
      for (title, bounds, view) in popups + drawnWords(in: window) + menus
      {
        let corner: [Double] = place(CGPoint(x: bounds.minX, y: bounds.minY), in: view)
        let far: [Double] = place(CGPoint(x: bounds.maxX, y: bounds.maxY), in: view)
        lines.append((title, [
          min(corner[0], far[0]),
          min(corner[1], far[1]),
          abs(far[0] - corner[0]),
          abs(far[1] - corner[1]),
        ]))
      }

      // Every entry of the open menu, the ones in its closed submenus too.
      out["menu"] = Kraken.MenuPanel.entries.map
      { entry -> [String: Any] in
        [
          "titles": entry.titles,
          "icon": entry.hasIcon,
        ]
      }

      // The buttons that are only a picture, by the names their tooltips give them.
      var tips: [[String: Any]] = []
      var views = [window.contentView].compactMap(\.self)
      while let view = views.popLast()
      {
        guard !view.isHidden else { continue }

        views += view.subviews
        guard let anchor = view as? Kraken.PropertyHelpAnchor, let help = anchor.help, help.isIcon, shows(anchor) else { continue }

        let corner: [Double] = place(.zero, in: anchor)
        let far: [Double] = place(CGPoint(x: anchor.bounds.width, y: anchor.bounds.height), in: anchor)
        tips.append([
          "name": help.name,
          "frame": [
            min(corner[0], far[0]),
            min(corner[1], far[1]),
            abs(far[0] - corner[0]),
            abs(far[1] - corner[1]),
          ],
        ])
      }
      out["tips"] = tips

      // the diamonds that key the values beside them
      var marks: [[Double]] = []
      var rows = [window.contentView].compactMap(\.self)
      while let view = rows.popLast()
      {
        guard !view.isHidden else { continue }

        rows += view.subviews
        guard let mark = view as? Kraken.KeyMarkView, shows(mark) else { continue }

        let corner: [Double] = place(.zero, in: mark)
        let far: [Double] = place(CGPoint(x: mark.bounds.width, y: mark.bounds.height), in: mark)
        marks.append([
          min(corner[0], far[0]),
          min(corner[1], far[1]),
          abs(far[0] - corner[0]),
          abs(far[1] - corner[1]),
        ])
      }
      out["marks"] = marks

      // The pictures of clips and poses draw their own titles, so they are given apart from the text.
      var tiles: [[String: Any]] = []
      var stack = [window.contentView].compactMap(\.self)
      while let view = stack.popLast()
      {
        guard !view.isHidden else { continue }

        stack += view.subviews
        guard let grid = view as? Kraken.ThumbnailGridView else { continue }

        for (title, tile) in grid.titled where shows(tile)
        {
          let corner: [Double] = place(.zero, in: tile)
          let far: [Double] = place(CGPoint(x: tile.bounds.width, y: tile.bounds.height), in: tile)
          tiles.append([
            "title": title,
            "frame": [
              min(corner[0], far[0]),
              min(corner[1], far[1]),
              abs(far[0] - corner[0]),
              abs(far[1] - corner[1]),
            ],
          ])
        }
      }
      out["tiles"] = tiles
      lines.sort { ($0.frame[1], $0.frame[0]) < ($1.frame[1], $1.frame[0]) }

      var shown: [[String: Any]] = []
      for line in lines
      {
        shown.append([
          "text": line.text,
          "frame": line.frame,
        ])
      }
      out["labels"] = shown
      out["scrolls"] = scrolls(in: window) { place($0, in: $1) }
      return out
    }

    /// Every panel that scrolls, with its frame, how far down it is scrolled and how far down it goes. The lines of text
    /// and the pictures scrolled out of its sight come with it, placed where they would be if nothing cut them off.
    private func scrolls(in window: NSWindow,
                         _ place: (CGPoint, NSView) -> [Double]) -> [[String: Any]]
    {
      func frame(of view: NSView) -> [Double]
      {
        let corner = place(.zero, view)
        let far = place(CGPoint(x: view.bounds.width, y: view.bounds.height), view)
        return [
          min(corner[0], far[0]),
          min(corner[1], far[1]),
          abs(far[0] - corner[0]),
          abs(far[1] - corner[1]),
        ]
      }

      var found: [[String: Any]] = []
      var stack = [window.contentView].compactMap(\.self)
      while let view = stack.popLast()
      {
        guard !view.isHidden else { continue }

        stack += view.subviews
        guard let panel = view as? NSScrollView, let document = panel.documentView else { continue }

        // Taken from where both stand on the screen, which holds whichever way the views count.
        let sight = frame(of: panel)
        let whole = frame(of: document)
        let down = sight[1] - whole[1]
        let room = max(whole[3] - sight[3], 0)
        var lines: [[String: Any]] = []
        var inside = [document as NSView]
        while let child = inside.popLast()
        {
          guard !child.isHidden else { continue }

          // what is in a panel of its own comes with that one
          if !(child is NSScrollView) { inside += child.subviews }
          if let label = child as? NSTextField, !shows(label)
          {
            let text = label.stringValue.isEmpty ? label.placeholderAttributedString?.string ?? "" : label.stringValue
            if !text.isEmpty
            {
              lines.append([
                "text": text,
                "frame": frame(of: label),
              ])
            }
          }
          if let grid = child as? Kraken.ThumbnailGridView
          {
            for (title, tile) in grid.titled where !shows(tile)
            {
              lines.append([
                "tile": title,
                "frame": frame(of: tile),
              ])
            }
          }
        }

        found.append([
          "frame": sight,
          "at": down,
          "end": room,
          "unseen": lines,
        ])
      }
      return found
    }

    /// Scrolls the first line of text that reads `text` fully into view in its panel.
    func revealLabel(_ text: String) throws -> Bool
    {
      guard let window = layout.viewport?.window else { throw Failure("the viewport isn't on screen") }

      let written: [NSView] = labels(in: window).filter { $0.stringValue == text }
      let popups: [NSView] = menus(in: window.contentView).filter { $0.title == text }
      let found = written + popups
      guard let label = found.first(where: { shows($0) }) ?? found.first else { throw Failure("nothing says \(text)") }

      label.scrollToVisible(label.bounds)
      return shows(label)
    }

    private func labels(in window: NSWindow) -> [NSTextField]
    {
      var found: [NSTextField] = []
      var stack = [window.contentView].compactMap(\.self)
      while let view = stack.popLast()
      {
        guard !view.isHidden else { continue }

        stack += view.subviews
        guard let label = view as? NSTextField else { continue }

        let named = !label.stringValue.isEmpty || !(label.placeholderAttributedString?.string ?? "").isEmpty
        if named { found.append(label) }
      }
      return found
    }

    /// The words that views draw themselves, such as the names in the file browser.
    private func drawnWords(in window: NSWindow) -> [(String, CGRect, NSView)]
    {
      var found: [(String, CGRect, NSView)] = []
      var stack = [window.contentView].compactMap(\.self)
      while let view = stack.popLast()
      {
        guard !view.isHidden else { continue }

        stack += view.subviews
        guard let drawing = view as? any Kraken.DrawsWords else { continue }

        found += drawing.words.filter { view.visibleRect.intersects($0.frame) }.map { ($0.text, $0.frame, view) }
      }
      return found
    }

    private func menus(in view: NSView?) -> [Kraken.HeaderMenuView]
    {
      guard let view, !view.isHidden else { return [] }
      if let menu = view as? Kraken.HeaderMenuView { return [menu] }

      return view.subviews.flatMap { menus(in: $0) }
    }

    /// Scrolls a named slider fully into view in its panel, the way a person would scroll to reach it.
    func revealSlider(_ name: String) throws -> Bool
    {
      guard let window = layout.viewport?.window else { throw Failure("the viewport isn't on screen") }
      guard let slider = namedSliders(in: window).first(where: { $0.name == name })?.slider
      else { throw Failure("no slider \(name) is showing") }

      slider.scrollToVisible(slider.bounds)
      return shows(slider)
    }

    /// Returns every slider that a script can find by name and that isn't hidden, with the visible one first when two
    /// share a name.
    private func namedSliders(in window: NSWindow) -> [(name: String, slider: Kraken.SliderView)]
    {
      var found: [(name: String, slider: Kraken.SliderView)] = []
      var stack = [window.contentView].compactMap(\.self)
      while let view = stack.popLast()
      {
        stack += view.subviews
        let name = view.accessibilityIdentifier()
        guard !name.isEmpty, let slider = view as? Kraken.SliderView, !view.isHiddenOrHasHiddenAncestor else { continue }

        found.append((name, slider))
      }
      return found.sorted { shows($0.slider) && !shows($1.slider) }
    }

    /// Returns whether the whole view is on screen to be pressed, and not cut off by the panel it scrolls in.
    private func shows(_ view: NSView) -> Bool
    {
      // the visible rect of a view that doesn't clip reaches past its bounds
      let visible = view.visibleRect.intersection(view.bounds)
      return !view.bounds.isEmpty
        && visible.width >= view.bounds.width - 0.5
        && visible.height >= view.bounds.height - 0.5
    }

    private func find(_ view: NSView?,
                      _ test: (NSView) -> Bool) -> NSView?
    {
      guard let view else { return nil }
      if test(view) { return view }

      for child in view.subviews
      {
        if let found = find(child, test) { return found }
      }
      return nil
    }

  #else

    func characterPlaces() async throws -> [String: Any]
    {
      throw Failure("screen places are only on macos")
    }

    func projected(_: String) async throws -> [String: Any]
    {
      throw Failure("screen places are only on macos")
    }

    func screenPlaces(in _: Any?) throws -> [String: Any]
    {
      throw Failure("screen places are only on macos")
    }

    func revealSlider(_: String) throws -> Bool
    {
      throw Failure("screen places are only on macos")
    }

    func revealLabel(_: String) throws -> Bool
    {
      throw Failure("screen places are only on macos")
    }

  #endif
}
