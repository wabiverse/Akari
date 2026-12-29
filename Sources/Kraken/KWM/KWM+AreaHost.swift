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
#if os(macOS)
  import AppKit
  import QuartzCore
#endif

extension Kraken
{
  /// Lays out an area on its own at the size it is given, so a dragged edge only lays out the areas it touches.
  struct AreaHost<Area: View>: View
  {
    let area: @MainActor (ViewSize) -> Area

    init(@ViewBuilder _ area: @escaping @MainActor (ViewSize) -> Area)
    {
      self.area = area
    }

    var body: Never
    {
      // the return keeps the view builder out of it
      // swiftformat:disable:next redundantReturn
      return preconditionFailure("an area host has no body")
    }

    func children(backend _: some BaseAppBackend,
                  snapshots _: [ViewGraphSnapshotter.NodeSnapshot]?,
                  environment _: EnvironmentValues) -> any ViewGraphNodeChildren
    {
      AreaHostContents<Area>()
    }

    func layoutableChildren(backend _: some BaseAppBackend,
                            children _: any ViewGraphNodeChildren) -> [LayoutSystem.LayoutableChild]
    {
      []
    }

    func asWidget<Backend: BaseAppBackend>(_: any ViewGraphNodeChildren,
                                           backend: Backend) -> Backend.Widget
    {
      #if os(macOS)
        if let widget = AreaHostView() as? Backend.Widget { return widget }
      #endif
      return backend.createContainer()
    }

    func computeLayout<Backend: BaseAppBackend>(_: Backend.Widget,
                                                children _: any ViewGraphNodeChildren,
                                                proposedSize: ProposedViewSize,
                                                environment _: EnvironmentValues,
                                                backend _: Backend) -> ViewLayoutResult
    {
      // the area takes the room it is offered, so measuring it costs nothing
      .leafView(size: proposedSize.replacingUnspecifiedDimensions(by: ViewSize(10, 10)))
    }

    func commit<Backend: BaseAppBackend>(_ widget: Backend.Widget,
                                         children: any ViewGraphNodeChildren,
                                         layout: ViewLayoutResult,
                                         environment: EnvironmentValues,
                                         backend: Backend)
    {
      guard let contents = children as? AreaHostContents<Area>,
            layout.size.width.isFinite,
            layout.size.height.isFinite
      else { return }

      contents.area = area
      contents.environment = environment
      backend.setSize(of: widget, to: layout.size.vector)

      #if os(macOS)
        if let host = widget as? AreaHostView
        {
          host.layOut =
          { [weak contents, weak host] size in
            guard let contents, let host = host as? Backend.Widget else { return }

            contents.layOut(size,
                            in: host,
                            backend: backend)
          }

          // an area inside another one waits for its turn while an edge drags
          if AreaLayouts.isLive
          {
            AreaLayouts.resized(host)
            return
          }

          AreaLayouts.layOut(host, size: layout.size)
          return
        }
      #endif
      contents.layOut(layout.size,
                      in: widget,
                      backend: backend)
    }
  }

  /// An area's contents at an exact size. It is a view of its own so that what the contents read is watched here.
  private struct AreaRoom<Area: View>: View
  {
    let size: ViewSize
    let area: @MainActor (ViewSize) -> Area

    var body: some View
    {
      area(size)
        .frame(width: size.width,
               height: size.height,
               alignment: .topLeading)
    }
  }

  /// Keeps the view graph of an area host's contents.
  @MainActor
  private final class AreaHostContents<Area: View>: ViewGraphNodeChildren
  {
    var area: (@MainActor (ViewSize) -> Area)?
    var environment: EnvironmentValues?
    private var node: AnyViewGraphNode<AreaRoom<Area>>?

    var widgets: [AnyWidget]
    {
      node.map { [$0.widget] } ?? []
    }

    var erasedNodes: [ErasedViewGraphNode]
    {
      node.map { [ErasedViewGraphNode(wrapping: $0)] } ?? []
    }

    func layOut<Backend: BaseAppBackend>(_ size: ViewSize,
                                         in widget: Backend.Widget,
                                         backend: Backend)
    {
      guard let area, let environment else { return }

      // the contents always fill the area exactly, so a change inside only ever lays out the area again
      let inside = environment.with(\.onResize) { [weak self] _ in _ = self?.node?.commit() }
      let room = AreaRoom(size: size, area: area)
      let node: AnyViewGraphNode<AreaRoom<Area>>
      if let made = self.node
      {
        node = made
      }
      else
      {
        node = AnyViewGraphNode(for: room,
                                backend: backend,
                                environment: inside)
        self.node = node
        backend.insert(node.widget.into(),
                       into: widget,
                       at: 0)
        backend.setPosition(ofChildAt: 0,
                            in: widget,
                            to: .zero)
      }

      _ = node.computeLayout(with: room,
                             proposedSize: ProposedViewSize(size),
                             environment: inside)
      _ = node.commit()
    }
  }

  #if os(macOS)
    /// The view that holds an area's contents and cuts them off at its edges.
    final class AreaHostView: NSView
    {
      /// Lays out the contents at a size.
      var layOut: ((ViewSize) -> Void)?
      /// The size the contents were last laid out at.
      fileprivate(set) var laidOut: ViewSize?

      init()
      {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        clipsToBounds = true
      }

      @available(*, unavailable)
      required init?(coder _: NSCoder)
      {
        fatalError("init(coder:) is not supported")
      }

      /// The size its constraints give it, which a drag changes before the window moves the view.
      fileprivate var room: ViewSize
      {
        func constant(_ attribute: NSLayoutConstraint.Attribute) -> Double?
        {
          constraints.first
          {
            $0.isActive
              && $0.firstItem === self
              && $0.firstAttribute == attribute
              && $0.secondItem == nil
          }
          .map { Double($0.constant) }
        }

        return ViewSize(constant(.width) ?? Double(bounds.width),
                        constant(.height) ?? Double(bounds.height))
      }

      /// The closest host around `view`.
      static func around(_ view: NSView) -> AreaHostView?
      {
        var next = view.superview
        while let current = next
        {
          if let host = current as? AreaHostView { return host }
          next = current.superview
        }
        return nil
      }
    }

    /// Lays out the areas an edge resizes in the same frame the edge moves, and no other areas.
    @MainActor
    enum AreaLayouts
    {
      /// Whether an edge is laying out areas right now.
      private(set) static var isLive = false
      /// The areas that changed size and wait for this frame's layout.
      private static var waiting: [AreaHostView] = []

      /// Notes that an area changed size. An area whose size stayed the same is left alone unless `always` is set.
      static func resized(_ host: AreaHostView,
                          always: Bool = false)
      {
        guard always || host.laidOut != host.room,
              !waiting.contains(where: { $0 === host })
        else { return }

        waiting.append(host)
      }

      /// Lays out every waiting area, and the areas inside them that change size with them.
      static func layOutWaiting()
      {
        guard !waiting.isEmpty else { return }

        isLive = true
        defer { isLive = false }

        while let host = waiting.first
        {
          waiting.removeFirst()
          guard host.window != nil else { continue }

          layOut(host, size: host.room)
        }
      }

      /// Forgets the waiting areas, since a full layout is about to reach them.
      static func clear()
      {
        waiting = []
      }

      static func layOut(_ host: AreaHostView,
                         size: ViewSize)
      {
        host.laidOut = size
        host.layOut?(size)
      }
    }
  #endif
}
