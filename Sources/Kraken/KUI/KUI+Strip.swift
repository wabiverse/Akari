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
@_spi(Backends) import SwiftCrossUI

extension Kraken
{
  /// A stack in which one view, or a few that share it, takes the room that the others leave.
  ///
  /// `HStack` and `VStack` find out how far each view stretches by laying it out at no size and at an endless size
  /// before they lay it out for real, and stacks inside stacks multiply that. A strip is told which views stretch, so
  /// it lays every view out once. While an edge drags, the views that don't stretch are left as they are.
  struct Strip<Content: View>: View
  {
    let axis: Orientation
    let alignment: StackAlignment
    let spacing: Int
    /// The places of the views that take the room left over.
    let fill: [Int]
    let body: Content

    init(_ axis: Orientation = .horizontal,
         alignment: StackAlignment = .center,
         spacing: Int = 0,
         fill: Int...,
         @ViewBuilder content: () -> Content)
    {
      self.axis = axis
      self.alignment = alignment
      self.spacing = spacing
      self.fill = fill
      body = content()
    }

    func children(backend: some BaseAppBackend,
                  snapshots: [ViewGraphSnapshotter.NodeSnapshot]?,
                  environment: EnvironmentValues) -> any ViewGraphNodeChildren
    {
      StripContents(defaultChildren(backend: backend,
                                    snapshots: snapshots,
                                    environment: environment))
    }

    func layoutableChildren(backend: some BaseAppBackend,
                            children: any ViewGraphNodeChildren) -> [LayoutSystem.LayoutableChild]
    {
      guard let contents = children as? StripContents else { return [] }

      return defaultLayoutableChildren(backend: backend, children: contents.views)
    }

    func asWidget<Backend: BaseAppBackend>(_ children: any ViewGraphNodeChildren,
                                           backend: Backend) -> Backend.Widget
    {
      let container = backend.createContainer()
      for (i, widget) in children.widgets.enumerated()
      {
        backend.insert(widget.into(),
                       into: container,
                       at: i)
      }
      return container
    }

    func computeLayout<Backend: BaseAppBackend>(_: Backend.Widget,
                                                children: any ViewGraphNodeChildren,
                                                proposedSize: ProposedViewSize,
                                                environment: EnvironmentValues,
                                                backend: Backend) -> ViewLayoutResult
    {
      guard let contents = children as? StripContents else { return .leafView(size: ViewSize(0, 0)) }

      let views = layoutableChildren(backend: backend, children: contents)
      if contents.items.count != views.count
      {
        contents.items = Array(repeating: StripContents.Item(), count: views.count)
      }

      var inside = environment
      inside.layoutOrientation = axis
      inside.layoutAlignment = alignment
      inside.layoutSpacing = spacing
      inside.usesZStackLayout = false

      let across = axis == .horizontal ? proposedSize.height : proposedSize.width
      let room = axis == .horizontal ? proposedSize.width : proposedSize.height

      func proposal(_ length: Double?) -> ProposedViewSize
      {
        axis == .horizontal ? ProposedViewSize(length, across) : ProposedViewSize(across, length)
      }

      func layOut(_ i: Int,
                  _ proposal: ProposedViewSize)
      {
        contents.items[i].proposal = proposal
        contents.items[i].result = views[i].computeLayout(proposedSize: proposal, environment: inside)
        contents.items[i].isCommitted = false
      }

      let isLive = Self.isLive
      let stretching = fill.filter(views.indices.contains)
      var used = Double(max(stretching.count - 1, 0) * spacing)
      for i in views.indices where !stretching.contains(i)
      {
        // an edge that drags only changes sizes, so a view that is offered the same room as before stays as it is
        let item = contents.items[i]
        if !isLive
          || !item.isCommitted
          || item.proposal != proposal(nil)
        {
          layOut(i, proposal(nil))
        }
        if let result = contents.items[i].result, result.participatesInStackLayouts
        {
          used += length(result.size) + Double(spacing)
        }
      }
      for (n, i) in stretching.enumerated()
      {
        layOut(i, proposal(room.map { max($0 - used, 0) / Double(stretching.count - n) }))
        used += contents.items[i].result.map { length($0.size) } ?? 0
      }

      let shown = contents.items.compactMap(\.result).filter(\.participatesInStackLayouts)
      let along = shown.reduce(0) { $0 + length($1.size) } + Double(max(shown.count - 1, 0) * spacing)
      let deep = shown.map { depth($0.size) }.max() ?? 0

      return ViewLayoutResult(size: axis == .horizontal ? ViewSize(along, deep) : ViewSize(deep, along),
                              childResults: contents.items.compactMap(\.result),
                              participateInStackLayoutsWhenEmpty: shown.contains(where: \.participateInStackLayoutsWhenEmpty))
    }

    func commit<Backend: BaseAppBackend>(_ widget: Backend.Widget,
                                         children: any ViewGraphNodeChildren,
                                         layout: ViewLayoutResult,
                                         environment _: EnvironmentValues,
                                         backend: Backend)
    {
      guard let contents = children as? StripContents else { return }

      backend.setSize(of: widget, to: layout.size.vector)

      let views = layoutableChildren(backend: backend, children: contents)
      var along = 0.0
      for i in views.indices where contents.items.indices.contains(i)
      {
        if !contents.items[i].isCommitted
        {
          contents.items[i].result = views[i].commit()
          contents.items[i].isCommitted = true
        }
        guard let result = contents.items[i].result, result.participatesInStackLayouts else { continue }

        let slack = depth(layout.size) - depth(result.size)
        let across = switch alignment
        {
          case .leading: 0.0
          case .center: slack / 2
          case .trailing: slack
        }
        let place = SIMD2(LayoutSystem.roundSize(axis == .horizontal ? along : across),
                          LayoutSystem.roundSize(axis == .horizontal ? across : along))
        if contents.items[i].place != place
        {
          contents.items[i].place = place
          backend.setPosition(ofChildAt: i,
                              in: widget,
                              to: place)
        }
        along += length(result.size) + Double(spacing)
      }
    }

    /// A size along the strip.
    private func length(_ size: ViewSize) -> Double
    {
      axis == .horizontal ? size.width : size.height
    }

    /// A size across the strip.
    private func depth(_ size: ViewSize) -> Double
    {
      axis == .horizontal ? size.height : size.width
    }

    @MainActor
    private static var isLive: Bool
    {
      #if os(macOS)
        AreaLayouts.isLive
      #else
        false
      #endif
    }
  }

  /// Keeps the views of a strip, and how each was last laid out.
  @MainActor
  private final class StripContents: ViewGraphNodeChildren
  {
    struct Item
    {
      var proposal: ProposedViewSize?
      var result: ViewLayoutResult?
      var place: SIMD2<Int>?
      /// Whether the last layout has reached the view on screen.
      var isCommitted = false
    }

    let views: any ViewGraphNodeChildren
    var items: [Item] = []

    init(_ views: any ViewGraphNodeChildren)
    {
      self.views = views
    }

    var widgets: [AnyWidget]
    {
      views.widgets
    }

    var erasedNodes: [ErasedViewGraphNode]
    {
      views.erasedNodes
    }
  }
}
