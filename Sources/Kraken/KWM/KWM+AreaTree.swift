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
  /// The areas inside a workspace area. An area is either one editor, or a split into two areas side by side or one
  /// above the other, each of which can be split again.
  indirect enum AreaNode: Equatable
  {
    case leaf(AreaSlot)
    /// Two areas, side by side when `sideBySide` is set and stacked otherwise. `fraction` is the share of the first,
    /// which is the left or the top one.
    case split(sideBySide: Bool, fraction: Double, first: AreaNode, second: AreaNode)

    /// Whether `slot` is one of the areas in this tree.
    func contains(_ slot: AreaSlot) -> Bool
    {
      switch self
      {
        case let .leaf(leaf): leaf == slot
        case let .split(_,
                        _,
                        first,
                        second): first.contains(slot) || second.contains(slot)
      }
    }

    /// This tree with the area `slot` put in place of by `node`.
    func replacing(_ slot: AreaSlot,
                   with node: AreaNode) -> AreaNode
    {
      switch self
      {
        case let .leaf(leaf): leaf == slot ? node : self
        case let .split(sideBySide,
                        fraction,
                        first,
                        second):
          .split(sideBySide: sideBySide,
                 fraction: fraction,
                 first: first.replacing(slot, with: node),
                 second: second.replacing(slot, with: node))
      }
    }

    /// A side of an area.
    enum Side
    {
      case left
      case right
      case top
      case bottom

      /// Whether this side runs up and down, so that the area beside it sits to the left or the right.
      var isUpright: Bool
      {
        self == .left || self == .right
      }

      /// Whether this side is the one that faces the second area of a split, which is the right or the bottom one.
      var facesSecond: Bool
      {
        self == .right || self == .bottom
      }

      /// The side across from this one.
      var opposite: Side
      {
        switch self
        {
          case .left: .right
          case .right: .left
          case .top: .bottom
          case .bottom: .top
        }
      }
    }

    /// Whether `slot` runs along the whole of this area's `side`, so that an area beside that side shares the whole
    /// of an edge with it.
    func spans(_ slot: AreaSlot,
               along side: Side) -> Bool
    {
      switch self
      {
        case let .leaf(leaf): leaf == slot
        case let .split(sideBySide,
                        _,
                        first,
                        second):
          sideBySide == side.isUpright && (side.facesSecond ? second : first).spans(slot, along: side)
      }
    }

    /// The share of this area's length, across `side`, that `slot` takes when it runs along the whole of that side.
    private func share(of slot: AreaSlot,
                       along side: Side) -> Double
    {
      switch self
      {
        case .leaf: 1
        case let .split(_,
                        fraction,
                        first,
                        second):
          side.facesSecond ? (1 - fraction) * second.share(of: slot, along: side)
            : fraction * first.share(of: slot, along: side)
      }
    }

    /// This tree grown from a length of `old` to `new` on its `side`, with `slot` taking all the room that is added
    /// and every other area keeping its size. `slot` runs along the whole of that side.
    func growing(_ slot: AreaSlot,
                 toward side: Side,
                 from old: Double,
                 to new: Double) -> AreaNode
    {
      guard case let .split(sideBySide,
                            fraction,
                            first,
                            second) = self,
        sideBySide == side.isUpright,
        old > 0,
        new > 0
      else { return self }

      if side.facesSecond
      {
        let kept = fraction * old
        return .split(sideBySide: sideBySide,
                      fraction: kept / new,
                      first: first,
                      second: second.growing(slot,
                                             toward: side,
                                             from: old - kept,
                                             to: new - kept))
      }

      let kept = (1 - fraction) * old
      return .split(sideBySide: sideBySide,
                    fraction: (new - kept) / new,
                    first: first.growing(slot,
                                         toward: side,
                                         from: old - kept,
                                         to: new - kept),
                    second: second)
    }

    /// This tree without `slot`, which runs along the whole of its `side`. Every other area keeps its size, so the
    /// tree gets shorter by the length that `slot` had. Nil when `slot` is the whole tree.
    private func removing(_ slot: AreaSlot,
                          along side: Side) -> AreaNode?
    {
      guard case let .split(sideBySide,
                            fraction,
                            first,
                            second) = self else { return nil }

      if side.facesSecond
      {
        guard let rest = second.removing(slot, along: side) else { return first }

        let gone = (1 - fraction) * second.share(of: slot, along: side)
        return .split(sideBySide: sideBySide,
                      fraction: fraction / (1 - gone),
                      first: first,
                      second: rest)
      }

      guard let rest = first.removing(slot, along: side) else { return second }

      let gone = fraction * first.share(of: slot, along: side)
      return .split(sideBySide: sideBySide,
                    fraction: (fraction - gone) / (1 - gone),
                    first: rest,
                    second: second)
    }

    /// This tree with `remove` taken out and `keep` grown over its place, and the side of `keep` that grew. The two
    /// join only when they share the whole of an edge, the way two areas side by side with the same height do, and
    /// every other area keeps its size. Nil when they don't share a whole edge.
    func joined(_ keep: AreaSlot,
                _ remove: AreaSlot) -> (tree: AreaNode, side: Side)?
    {
      guard case let .split(sideBySide,
                            fraction,
                            first,
                            second) = self else { return nil }

      // The edge between the two halves of this split, seen from the first half and from the second.
      let firstSide: Side = sideBySide ? .right : .bottom
      let secondSide = firstSide.opposite

      if first.spans(keep, along: firstSide), second.spans(remove, along: secondSide)
      {
        let added = (1 - fraction) * second.share(of: remove, along: secondSide)
        guard let rest = second.removing(remove, along: secondSide)
        else
        {
          return (first.growing(keep,
                                toward: firstSide,
                                from: fraction,
                                to: 1), firstSide)
        }

        return (.split(sideBySide: sideBySide,
                       fraction: fraction + added,
                       first: first.growing(keep,
                                            toward: firstSide,
                                            from: fraction,
                                            to: fraction + added),
                       second: rest), firstSide)
      }

      if second.spans(keep, along: secondSide), first.spans(remove, along: firstSide)
      {
        let added = fraction * first.share(of: remove, along: firstSide)
        guard let rest = first.removing(remove, along: firstSide)
        else
        {
          return (second.growing(keep,
                                 toward: secondSide,
                                 from: 1 - fraction,
                                 to: 1), secondSide)
        }

        return (.split(sideBySide: sideBySide,
                       fraction: fraction - added,
                       first: rest,
                       second: second.growing(keep,
                                              toward: secondSide,
                                              from: 1 - fraction,
                                              to: 1 - fraction + added)),
                secondSide)
      }

      if let joined = first.joined(keep, remove)
      {
        return (.split(sideBySide: sideBySide,
                       fraction: fraction,
                       first: joined.tree,
                       second: second), joined.side)
      }
      if let joined = second.joined(keep, remove)
      {
        return (.split(sideBySide: sideBySide,
                       fraction: fraction,
                       first: first,
                       second: joined.tree), joined.side)
      }
      return nil
    }

    /// This tree with the share of the split at `path` set to `fraction`. A path lists the turns from the top, false
    /// for the first area and true for the second.
    func setting(fraction: Double,
                 at path: [Bool]) -> AreaNode
    {
      guard case let .split(sideBySide,
                            old,
                            first,
                            second) = self else { return self }
      guard let turn = path.first
      else
      {
        return .split(sideBySide: sideBySide,
                      fraction: fraction,
                      first: first,
                      second: second)
      }

      let rest = Array(path.dropFirst())
      return turn
        ? .split(sideBySide: sideBySide,
                 fraction: old,
                 first: first,
                 second: second.setting(fraction: fraction, at: rest))
        : .split(sideBySide: sideBySide,
                 fraction: old,
                 first: first.setting(fraction: fraction, at: rest),
                 second: second)
    }

    /// The share of the first area of the split at `path`, or a half when there is no split there.
    func fraction(at path: [Bool]) -> Double
    {
      guard case let .split(_,
                            fraction,
                            first,
                            second) = self else { return 0.5 }
      guard let turn = path.first else { return fraction }

      return (turn ? second : first).fraction(at: Array(path.dropFirst()))
    }

    /// This tree, or nil when it is only the area `base`, the way a workspace area that was never split is kept.
    func nonLeaf(of base: AreaSlot) -> AreaNode?
    {
      self == .leaf(base) ? nil : self
    }

    /// Every area in this tree.
    var leaves: [AreaSlot]
    {
      switch self
      {
        case let .leaf(leaf): [leaf]
        case let .split(_,
                        _,
                        first,
                        second): first.leaves + second.leaves
      }
    }
  }
}

extension Kraken.Layout.Tab
{
  /// The areas that the workspace area `base` starts out with in this tab.
  func areas(in base: Kraken.AreaSlot) -> Kraken.AreaNode
  {
    switch (self, base)
    {
      case (.shading, .center):
        .split(sideBySide: false,
               fraction: 0.5,
               first: .leaf(.center),
               second: .leaf(.nodes))
      case (.shading, .left):
        .split(sideBySide: false,
               fraction: 0.5,
               first: .leaf(.left),
               second: .leaf(.image))
      case (.uvs, .center):
        .split(sideBySide: true,
               fraction: 0.5,
               first: .leaf(.uvs),
               second: .leaf(.center))
      case (.painting, .center):
        .split(sideBySide: true,
               fraction: 0.5,
               first: .leaf(.image),
               second: .leaf(.center))
      case (.nodes, .center):
        .split(sideBySide: false,
               fraction: 0.4,
               first: .leaf(.center),
               second: .leaf(.nodes))
      case (.scripting, .center):
        .split(sideBySide: true,
               fraction: 0.45,
               first: .split(sideBySide: false,
                             fraction: 0.45,
                             first: .leaf(.center),
                             second: .split(sideBySide: false,
                                            fraction: 0.65,
                                            first: .leaf(.console),
                                            second: .leaf(.info))),
               second: .leaf(.script))
      default: .leaf(base)
    }
  }

  /// Whether the timeline starts out hidden in this tab, where the editors need the room.
  var hidesTimeline: Bool
  {
    switch self
    {
      case .shading,
           .sculpting,
           .uvs,
           .painting,
           .grooming,
           .nodes,
           .scripting: true
      default: false
    }
  }
}

extension Kraken.Layout
{
  private func treeKey(_ base: Kraken.AreaSlot) -> String
  {
    tab.rawValue + "." + base.rawValue
  }

  /// The areas inside the workspace area `base` in the open tab.
  func areaTree(in base: Kraken.AreaSlot) -> Kraken.AreaNode
  {
    draggedTrees[treeKey(base)] ?? areaTrees[treeKey(base)] ?? tab.areas(in: base)
  }

  /// The workspace area whose tree holds `slot` in the open tab.
  func baseArea(of slot: Kraken.AreaSlot) -> Kraken.AreaSlot?
  {
    Kraken.AreaSlot.base.first { areaTree(in: $0).contains(slot) }
  }

  /// Splits `slot` in two, side by side or stacked, with the first area taking `fraction` of it. The new area shows
  /// what `slot` shows, and it is the first one when `newFirst` is set. Returns the new area.
  @discardableResult
  func split(_ slot: Kraken.AreaSlot,
             sideBySide: Bool,
             fraction: Double,
             newFirst: Bool) -> Kraken.AreaSlot?
  {
    guard let base = baseArea(of: slot) else { return nil }

    let made = Kraken.AreaSlot(rawValue: "split\(Kraken.AreaSlot.made.count + 1)")
    Kraken.AreaSlot.made.insert(made, at: 0)

    // A new viewport shows the scene as an extra viewport, and any other editor shows the same editor.
    areaKinds[tab.rawValue + "." + made.rawValue] = areaKind(in: slot)

    let node = Kraken.AreaNode.split(sideBySide: sideBySide,
                                     fraction: fraction.isFinite ? min(max(fraction, 0.05), 0.95) : 0.5,
                                     first: newFirst ? .leaf(made) : .leaf(slot),
                                     second: newFirst ? .leaf(slot) : .leaf(made))
    areaTrees[treeKey(base)] = areaTree(in: base).replacing(slot, with: node)
    return made
  }

  /// Whether the workspace area `base` shows in the open tab: its toggle and the tab show it, and no join took it in.
  func isShown(_ base: Kraken.AreaSlot) -> Bool
  {
    !goneAreas.contains(treeKey(base)) && (showsArea?(base) ?? true)
  }

  /// Shows the workspace areas `bases` again in the open tab after joins took them in.
  func bringBack(_ bases: [Kraken.AreaSlot])
  {
    for base in bases
    {
      goneAreas.remove(treeKey(base))
    }
  }

  /// How the workspace areas that show in the open tab sit in the window, as a tree with one leaf for each of them.
  /// The middle column holds the areas left of and in the middle, with the areas under them, and the sidebar holds
  /// the outliner area above the properties area. Nil when no area shows.
  func workspaceTree() -> Kraken.AreaNode?
  {
    func pair(_ sideBySide: Bool,
              _ first: Kraken.AreaNode?,
              _ second: Kraken.AreaNode?) -> Kraken.AreaNode?
    {
      guard let first else { return second }
      guard let second else { return first }

      return .split(sideBySide: sideBySide,
                    fraction: 0.5,
                    first: first,
                    second: second)
    }

    let shown = { (base: Kraken.AreaSlot) in self.isShown(base) ? Kraken.AreaNode.leaf(base) : nil }
    let upper = pair(true, shown(.left), shown(.center))
    let lower = pair(false, shown(.shelf), shown(.bottom))
    let column = pair(false, upper, lower)
    let sidebar = pair(false, shown(.top), shown(.side))
    return pair(true, column, sidebar)
  }

  /// Every area that shows in the open tab, in the order of the workspace areas that hold them.
  var shownAreas: [Kraken.AreaSlot]
  {
    Kraken.AreaSlot.base.filter(isShown).flatMap { areaTree(in: $0).leaves }
  }

  /// The area that shows the main viewport: the middle area when it shows a viewport, or else the first area that
  /// shows one. Any other area that shows a viewport shows an extra viewport.
  var mainViewportArea: Kraken.AreaSlot?
  {
    let shown = shownAreas
    if shown.contains(.center), areaKind(in: .center) == .viewport { return .center }

    return shown.first { areaKind(in: $0) == .viewport }
  }

  /// Whether `remove` can join `keep`, so that `keep` takes its place. The two join when they share the whole of an
  /// edge: two halves of a split, an area and the areas beside it in the same workspace area, or two workspace areas
  /// side by side or stacked with the same length along the edge between them.
  func canJoin(keep: Kraken.AreaSlot,
               remove: Kraken.AreaSlot) -> Bool
  {
    joinPlan(keep: keep, remove: remove) != nil
  }

  private enum JoinPlan
  {
    /// The two areas are in the same workspace area, whose tree becomes `tree`.
    case within(base: Kraken.AreaSlot, tree: Kraken.AreaNode)
    /// `remove` is the whole of a workspace area, which goes, and the workspace area of `keep` grows on `side`.
    case across(keepBase: Kraken.AreaSlot, removeBase: Kraken.AreaSlot, side: Kraken.AreaNode.Side)
  }

  private func joinPlan(keep: Kraken.AreaSlot,
                        remove: Kraken.AreaSlot) -> JoinPlan?
  {
    guard keep != remove,
          let keepBase = baseArea(of: keep),
          isShown(keepBase),
          let removeBase = baseArea(of: remove),
          isShown(removeBase)
    else { return nil }

    if keepBase == removeBase
    {
      return areaTree(in: keepBase).joined(keep, remove).map { .within(base: keepBase, tree: $0.tree) }
    }

    // An area in another workspace area joins only when it is the whole of it, and when the two workspace areas
    // share a whole edge that `keep` runs along.
    guard areaTree(in: removeBase).leaves == [remove],
          let side = workspaceTree()?.joined(keepBase, removeBase)?.side,
          areaTree(in: keepBase).spans(keep, along: side)
    else { return nil }

    return .across(keepBase: keepBase,
                   removeBase: removeBase,
                   side: side)
  }

  /// Joins `remove` into `keep`, which takes its place. `keepLength` and `removeLength` are how long the workspace
  /// area of `keep` and the area `remove` are across the edge between them, in points, so that the areas beside
  /// `keep` keep their sizes as it grows.
  func join(keep: Kraken.AreaSlot,
            remove: Kraken.AreaSlot,
            keepLength: Double = 0,
            removeLength: Double = 0)
  {
    let plan = joinPlan(keep: keep, remove: remove)
    if plan != nil { closeViewport(in: remove) }
    switch plan
    {
      case let .within(base, tree):
        areaTrees[treeKey(base)] = tree

      case let .across(keepBase, removeBase, side):
        let grown = keepLength + removeLength + Kraken.AreaEdge.thickness
        if keepLength > 0
        {
          areaTrees[treeKey(keepBase)] = areaTree(in: keepBase).growing(keep,
                                                                        toward: side,
                                                                        from: keepLength,
                                                                        to: grown)
            .nonLeaf(of: keepBase)
        }

        // The areas under the viewport keep their own heights, so one that takes in the other grows by its height.
        if keepBase == .bottom, removeBase == .shelf { areas.timelineBody += removeLength + Kraken.AreaEdge.thickness }
        if keepBase == .shelf, removeBase == .bottom { areas.assetsHeight += removeLength + Kraken.AreaEdge.thickness }

        // An area with a toggle is hidden the way its toggle hides it, so the toggle shows it again. Any other area
        // goes until something brings it back.
        areaTrees[treeKey(removeBase)] = nil
        if hidesArea?(removeBase) != true { goneAreas.insert(treeKey(removeBase)) }

      case nil:
        break
    }
  }

  /// The share of the first area of the split at `path` inside `base`.
  func splitFraction(in base: Kraken.AreaSlot,
                     at path: [Bool]) -> Double
  {
    areaTree(in: base).fraction(at: path)
  }

  /// Sets the share of the first area of the split at `path` inside `base`.
  func resizeSplit(in base: Kraken.AreaSlot,
                   at path: [Bool],
                   to fraction: Double)
  {
    guard fraction.isFinite else { return }

    areaTrees[treeKey(base)] = areaTree(in: base).setting(fraction: min(max(fraction, 0.05), 0.95), at: path)
  }

  /// Sets the share of a split while its edge drags, without telling the whole workspace.
  func dragSplit(in base: Kraken.AreaSlot,
                 at path: [Bool],
                 to fraction: Double)
  {
    guard fraction.isFinite else { return }

    draggedTrees[treeKey(base)] = areaTree(in: base).setting(fraction: min(max(fraction, 0.05), 0.95),
                                                             at: path)
  }

  /// Keeps the shares a drag set, or puts back the ones from before it when it was cancelled.
  func endSplitDrag(cancelled: Bool)
  {
    let dragged = draggedTrees
    draggedTrees = [:]
    guard !dragged.isEmpty, !cancelled else { return }

    areaTrees.merge(dragged) { $1 }
  }
}

#if os(macOS)
  extension Kraken
  {
    /// Splits and joins areas by dragging from their corners.
    ///
    /// The pointer over an area's corner shows a crosshair. Dragging from the corner into the area splits it, side by
    /// side for a drag across and stacked for a drag up or down, with a line where the split will be. Dragging out
    /// of the area onto the area beside it joins that area into this one: the pointer turns into a
    /// chevron that points the way this area grows, with a tooltip beside it. Releasing does it, and Esc or a right click leaves
    /// everything as it was. Holding control snaps a split to eighths of the area.
    @MainActor
    enum AreaCorners
    {
      private enum Action: Equatable
      {
        case split(sideBySide: Bool, fraction: Double, newFirst: Bool)
        case join(remove: AreaSlot, direction: Cursors.JoinDirection)
        case refused
      }

      private struct Drag
      {
        let slot: AreaSlot
        let frame: NSRect
        let start: NSPoint
        var action: Action?
      }

      private weak static var layout: Layout?
      private static var monitor: Any?
      private static var drag: Drag?
      private static var overCorner = false
      private static let overlay = AreaActionOverlay()
      /// How far into an area its corner reaches for the pointer.
      private static let corner: CGFloat = 10
      /// The least an area keeps along the side a split cuts.
      private static let smallest: CGFloat = 26

      /// Whether a corner holds the pointer's shape, while the pointer is over one or drags from one.
      static var holdsCursor: Bool
      {
        overCorner || drag != nil
      }

      /// Whether a corner gesture wants `event`, a press on an area's corner or anything while one drags, so an editor
      /// that watches every event in its window leaves it for the gesture
      static func wants(_ event: NSEvent) -> Bool
      {
        if drag != nil { return true }
        guard event.type == .leftMouseDown,
              !MenuPanel.isOpen,
              !PopupLayer.holds(event),
              let window = event.window
        else { return false }

        return corner(at: event.locationInWindow, in: window) != nil
      }

      /// The status bar's keys while a corner drags.
      static var hints: [StatusView.Hint]?
      {
        guard let drag else { return nil }

        switch drag.action
        {
          case .join: return [
              ([.click], "Select Area"),
              ([.key("Esc")], "Cancel"),
            ]
          default: return [
              ([.click], "Select Split"),
              ([.key("Esc")], "Cancel"),
              ([.key("⌃")], "Snap"),
            ]
        }
      }

      static func listen(_ layout: Layout)
      {
        self.layout = layout
        guard monitor == nil else { return }

        monitor = NSEvent.addLocalMonitorForEvents(matching: [
          .mouseMoved,
          .leftMouseDown,
          .leftMouseDragged,
          .leftMouseUp,
          .rightMouseDown,
          .keyDown,
          .flagsChanged,
        ])
        { event in
          MainActor.assumeIsolated { handle(event) } ? nil : event
        }
      }

      /// Follows `event`, and returns whether a corner took it.
      private static func handle(_ event: NSEvent) -> Bool
      {
        guard let window = event.window else { return false }

        switch event.type
        {
          case .mouseMoved:
            let over = drag == nil && corner(at: event.locationInWindow, in: window) != nil
            if over { Cursors.edit.set() } else if overCorner { NSCursor.arrow.set() }
            overCorner = over
            return false

          case .leftMouseDown:
            guard drag == nil,
                  !MenuPanel.isOpen,
                  !PopupLayer.holds(event),
                  let hit = corner(at: event.locationInWindow, in: window)
            else { return false }

            drag = Drag(slot: hit.slot,
                        frame: hit.frame,
                        start: event.locationInWindow)
            return true

          case .leftMouseDragged:
            guard drag != nil else { return false }

            update(to: event.locationInWindow,
                   in: window,
                   snapped: event.modifierFlags.contains(.control))
            return true

          case .flagsChanged:
            guard drag != nil else { return false }

            update(to: Kraken.Pointer.location(in: window),
                   in: window,
                   snapped: event.modifierFlags.contains(.control))
            return false

          case .leftMouseUp:
            guard let done = drag else { return false }

            finish()
            apply(done, in: window)
            return true

          case .rightMouseDown:
            guard drag != nil else { return false }

            finish()
            return true

          case .keyDown:
            guard drag != nil, event.keyCode == 53 else { return false }

            finish()
            return true

          default:
            return false
        }
      }

      /// The areas shown in `window`, each with its frame in window coordinates.
      static func areas(in window: NSWindow) -> [(slot: AreaSlot, frame: NSRect)]
      {
        guard let layout else { return [] }

        return layout.shownAreas.compactMap
        { slot in
          // A workspace area that was split has a frame of its own inside the frame of everything split from it.
          let split = !slot.isMade && layout.areaTree(in: slot) != .leaf(slot)
          let names = split ? ["area." + slot.rawValue] : slot.names
          for name in names
          {
            if let found = AreaChromeView.frame(named: name), found.window === window, !found.frame.isEmpty
            {
              return (slot, found.frame)
            }
          }
          return nil
        }
      }

      /// The area whose corner is under `point`.
      private static func corner(at point: NSPoint,
                                 in window: NSWindow) -> (slot: AreaSlot, frame: NSRect)?
      {
        areas(in: window).first
        { area in
          let f = area.frame
          guard f.contains(point), f.width > corner * 3, f.height > corner * 3 else { return false }

          let nearX = point.x - f.minX < corner || f.maxX - point.x < corner
          let nearY = point.y - f.minY < corner || f.maxY - point.y < corner
          return nearX && nearY
        }
      }

      /// Works out what releasing at `point` would do, and shows it.
      private static func update(to point: NSPoint,
                                 in window: NSWindow,
                                 snapped: Bool)
      {
        guard var current = drag, let layout else { return }

        let f = current.frame
        let dx = point.x - current.start.x
        let dy = point.y - current.start.y
        if hypot(dx, dy) < 6
        {
          current.action = nil
        }
        else if f.contains(point)
        {
          // A drag across splits side by side, and a drag up or down splits one above the other.
          let sideBySide = abs(dx) >= abs(dy)
          let size = sideBySide ? f.width : f.height
          var fraction = Double(sideBySide ? (point.x - f.minX) / f.width : (f.maxY - point.y) / f.height)
          if snapped { fraction = (fraction * 8).rounded() / 8 }
          let least = Double(smallest / max(size, 1))
          fraction = min(max(fraction, least), 1 - least)
          let newFirst = sideBySide ? current.start.x < f.midX : current.start.y > f.midY
          current.action = .split(sideBySide: sideBySide,
                                  fraction: fraction,
                                  newFirst: newFirst)
        }
        else if let other = areas(in: window).first(where: { $0.slot != current.slot && $0.frame.contains(point) }),
                let direction = side(of: other.frame, from: f)
        {
          current.action = layout.canJoin(keep: current.slot, remove: other.slot)
            ? .join(remove: other.slot, direction: direction)
            : .refused
        }
        else
        {
          current.action = .refused
        }

        drag = current
        show(current,
             at: point,
             in: window)
      }

      /// The side of `frame` that `other` sits on, when the two share an edge.
      private static func side(of other: NSRect,
                               from frame: NSRect) -> Cursors.JoinDirection?
      {
        let slack: CGFloat = AreaEdge.thickness + 2
        let overlapsAcross = other.minY < frame.maxY && other.maxY > frame.minY
        let overlapsAlong = other.minX < frame.maxX && other.maxX > frame.minX
        if overlapsAcross, abs(other.maxX - frame.minX) <= slack { return .left }
        if overlapsAcross, abs(other.minX - frame.maxX) <= slack { return .right }
        if overlapsAlong, abs(other.minY - frame.maxY) <= slack { return .up }
        if overlapsAlong, abs(other.maxY - frame.minY) <= slack { return .down }
        return nil
      }

      /// Draws what releasing would do, and shows the pointer for it.
      private static func show(_ current: Drag,
                               at point: NSPoint,
                               in window: NSWindow)
      {
        guard let layer = PopupLayer.layer(for: window) else { return }

        if overlay.superview !== layer
        {
          overlay.frame = layer.bounds
          overlay.autoresizingMask = [.width, .height]
          layer.addSubview(overlay)
        }

        switch current.action
        {
          case let .split(sideBySide, fraction, _):
            let f = layer.convert(current.frame, from: nil)
            overlay.shown = sideBySide
              ? .line(NSRect(x: f.minX + f.width * fraction - 1,
                             y: f.minY,
                             width: 2,
                             height: f.height))
              : .line(NSRect(x: f.minX,
                             y: f.maxY - f.height * fraction - 1,
                             width: f.width,
                             height: 2))
            (sideBySide ? Cursors.columns : Cursors.rows).set()

          case let .join(_, direction):
            overlay.shown = layout.map
            {
              .join(pointer: layer.convert(point, from: nil), editor: $0.areaKind(in: current.slot))
            }
            Cursors.join(direction).set()

          case .refused:
            overlay.shown = nil
            NSCursor.operationNotAllowed.set()

          case nil:
            overlay.shown = nil
            Cursors.edit.set()
        }
      }

      /// Takes the drag's drawing down and gives the pointer back.
      private static func finish()
      {
        drag = nil
        overlay.shown = nil
        overlay.removeFromSuperview()
        NSCursor.arrow.set()
      }

      private static func apply(_ done: Drag,
                                in window: NSWindow)
      {
        guard let layout else { return }

        switch done.action
        {
          case let .split(sideBySide, fraction, newFirst):
            layout.split(done.slot,
                         sideBySide: sideBySide,
                         fraction: fraction,
                         newFirst: newFirst)

          case let .join(remove, direction):
            // The areas beside the one that grows keep their sizes, so the join needs how long the workspace area
            // that grows and the area that goes are across the edge between them.
            let shown = areas(in: window)
            let upright = direction == .left || direction == .right
            let length = { (frame: NSRect) in Double(upright ? frame.width : frame.height) }
            let keepBase = layout.baseArea(of: done.slot)
            let region = shown.filter { keepBase.map(layout.areaTree(in:))?.contains($0.slot) == true }
              .map(\.frame)
              .reduce(NSRect.null) { $0.union($1) }
            let removed = shown.first { $0.slot == remove }?.frame ?? .zero
            layout.join(keep: done.slot,
                        remove: remove,
                        keepLength: region.isNull ? 0 : length(region),
                        removeLength: length(removed))

          case .refused,
               nil:
            break
        }
      }
    }

    /// What a corner drag would do, drawn over the window: the line a split would cut along, or a tooltip beside the
    /// pointer that names the join and the editor that grows.
    final class AreaActionOverlay: PassthroughView
    {
      enum Shown
      {
        case line(NSRect)
        case join(pointer: NSPoint, editor: AreaKind)
      }

      var shown: Shown?
      {
        didSet { needsDisplay = true }
      }

      private static let writing: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 12),
        .foregroundColor: NSColor(white: 0.85, alpha: 1),
      ]

      override func draw(_: NSRect)
      {
        switch shown
        {
          case let .line(rect):
            NSColor(white: 1, alpha: 0.85).setFill()
            rect.fill()

          case let .join(pointer, editor):
            drawTip("Join Areas",
                    editor,
                    beside: pointer)

          case nil:
            break
        }
      }

      /// A small tooltip under the pointer with the action above the editor's icon and name. It stays in the window.
      private func drawTip(_ action: String,
                           _ editor: AreaKind,
                           beside pointer: NSPoint)
      {
        let title = action as NSString
        let name = editor.title as NSString
        let titleSize = title.size(withAttributes: Self.writing)
        let nameSize = name.size(withAttributes: Self.writing)

        let margin: CGFloat = 7
        let icon: CGFloat = 14
        let line: CGFloat = 20
        let size = NSSize(width: max(titleSize.width, icon + 5 + nameSize.width) + margin * 2,
                          height: line * 2 + margin)
        let box = NSRect(x: min(max(pointer.x + 9, 4), bounds.maxX - size.width - 4),
                         y: min(max(pointer.y - 9 - size.height, 4), bounds.maxY - size.height - 4),
                         width: size.width,
                         height: size.height)

        NSColor(white: 0.11, alpha: 1).setFill()
        NSBezierPath(roundedRect: box,
                     xRadius: 4,
                     yRadius: 4).fill()

        let upper = box.maxY - margin / 2 - line / 2
        title.draw(at: NSPoint(x: box.minX + margin, y: upper - titleSize.height / 2),
                   withAttributes: Self.writing)

        let lower = upper - line
        AreaKindButtonView.drawIcon(editor,
                                    in: NSRect(x: box.minX + margin,
                                               y: lower - icon / 2,
                                               width: icon,
                                               height: icon))
        name.draw(at: NSPoint(x: box.minX + margin + icon + 5, y: lower - nameSize.height / 2),
                  withAttributes: Self.writing)
      }
    }
  }
#endif
