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
  import AppKitBackend
#endif

extension Kraken
{
  /// Posted once a scene has opened and its panels are refreshed.
  static let sceneOpened = Notification.Name("KrakenSceneOpened")

  #if os(macOS)
    /// A vertical scroll view that keeps its place from the top when its content grows or shrinks.
    ///
    /// It takes the room it is offered and lays its content out once, when that room is settled. `ScrollView` lays the
    /// content out twice for every size a stack asks about, which is too slow to follow a dragged edge.
    @MainActor
    struct PropertiesScroll<Content: View>: View
    {
      let content: Content

      init(@ViewBuilder content: () -> Content)
      {
        self.content = content()
      }

      var body: Never
      {
        // the return keeps the view builder out of it
        // swiftformat:disable:next redundantReturn
        return preconditionFailure("a properties scroll view has no body")
      }

      func children(backend: some BaseAppBackend,
                    snapshots _: [ViewGraphSnapshotter.NodeSnapshot]?,
                    environment _: EnvironmentValues) -> any ViewGraphNodeChildren
      {
        PropertiesScrollContents<Content>(document: AnyWidget(backend.createContainer()))
      }

      func layoutableChildren(backend _: some BaseAppBackend,
                              children _: any ViewGraphNodeChildren) -> [LayoutSystem.LayoutableChild]
      {
        []
      }

      func asWidget<Backend: BaseAppBackend>(_ children: any ViewGraphNodeChildren,
                                             backend: Backend) -> Backend.Widget
      {
        guard let contents = children as? PropertiesScrollContents<Content> else { return backend.createContainer() }

        return backend.createScrollContainer(for: contents.document.into())
      }

      func computeLayout<Backend: BaseAppBackend>(_: Backend.Widget,
                                                  children _: any ViewGraphNodeChildren,
                                                  proposedSize: ProposedViewSize,
                                                  environment _: EnvironmentValues,
                                                  backend _: Backend) -> ViewLayoutResult
      {
        .leafView(size: proposedSize.replacingUnspecifiedDimensions(by: ViewSize(10, 10)))
      }

      func commit<Backend: BaseAppBackend>(_ widget: Backend.Widget,
                                           children: any ViewGraphNodeChildren,
                                           layout: ViewLayoutResult,
                                           environment: EnvironmentValues,
                                           backend: Backend)
      {
        guard let contents = children as? PropertiesScrollContents<Content>,
              layout.size.width.isFinite,
              layout.size.height.isFinite
        else { return }

        contents.content = content
        contents.layOut(layout.size,
                        in: widget,
                        environment: environment,
                        backend: backend)
      }
    }

    /// Keeps the view graph of a properties scroll view's content.
    @MainActor
    private final class PropertiesScrollContents<Content: View>: ViewGraphNodeChildren
    {
      /// The view that scrolls.
      let document: AnyWidget
      var content: Content?
      private var node: AnyViewGraphNode<PropertiesColumn<Content>>?
      private var hasBar = false

      init(document: AnyWidget)
      {
        self.document = document
      }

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
                                           environment: EnvironmentValues,
                                           backend: Backend)
      {
        guard let content else { return }

        // a panel that opens or closes changes how far the column scrolls, never the room around it
        let inside = environment.with(\.onResize)
        { [weak self] _ in
          self?.layOut(size,
                       in: widget,
                       environment: environment,
                       backend: backend)
        }

        let column = PropertiesColumn(content: content)
        let document: Backend.Widget = document.into()
        let node: AnyViewGraphNode<PropertiesColumn<Content>>
        if let made = self.node
        {
          node = made
        }
        else
        {
          node = AnyViewGraphNode(for: column,
                                  backend: backend,
                                  environment: inside)
          self.node = node
          backend.insert(node.widget.into(),
                         into: document,
                         at: 0)
        }

        let bar = Double(backend.scrollBarWidth)
        func measure() -> ViewSize
        {
          node.computeLayout(with: column,
                             proposedSize: ProposedViewSize(size.width - (hasBar ? bar : 0), nil),
                             environment: inside)
            .size
        }

        // the bar rarely comes or goes, so the column is laid out for the way it was and again only if that changed
        var inner = measure()
        if hasBar != (inner.height > size.height)
        {
          hasBar.toggle()
          if bar > 0 { inner = measure() }
        }
        _ = node.commit()

        backend.setSize(of: widget, to: size.vector)
        backend.setSize(of: document,
                        to: SIMD2(max(inner.vector.x, size.vector.x),
                                  max(inner.vector.y, size.vector.y)))
        let room = size.width - (hasBar ? bar : 0)
        backend.setPosition(ofChildAt: 0,
                            in: document,
                            to: SIMD2(LayoutSystem.roundSize(max((room - inner.width) / 2, 0)), 0))
        backend.updateScrollContainer(widget,
                                      environment: environment,
                                      bounceHorizontally: false,
                                      bounceVertically: true,
                                      hasHorizontalScrollBar: false,
                                      hasVerticalScrollBar: hasBar)
      }
    }

    /// The content of a properties scroll view. It is a view of its own so that what the content reads is watched here.
    private struct PropertiesColumn<Content: View>: View
    {
      let content: Content

      var body: some View
      {
        VStack { content.background(ScrollTopAnchor()) }
      }
    }
  #else
    /// Touch scroll views already hold their place from the top, and the main thread's small stack can't spare another
    /// layer.
    typealias PropertiesScroll<Content: View> = ScrollView<Content>
  #endif
}

#if os(macOS)
  extension Kraken
  {
    /// The backend's scroll document isn't flipped, so AppKit holds its place from the bottom, and a taller panel
    /// pushes the top out of view.
    struct ScrollTopAnchor: NSViewRepresentable
    {
      func makeNSView(context _: Context) -> ScrollTopAnchorView
      {
        ScrollTopAnchorView()
      }

      func updateNSView(_: ScrollTopAnchorView,
                        context _: Context)
      {}

      func sizeThatFits(_: ProposedViewSize,
                        nsView _: ScrollTopAnchorView,
                        context _: Context) -> ViewSize
      {
        ViewSize(0, 0)
      }
    }

    /// Flips its scroll view's document so it holds its place from the top, and goes back to the top whenever a scene
    /// opens.
    final class ScrollTopAnchorView: NSView
    {
      private nonisolated(unsafe) var observer: NSObjectProtocol?

      override func viewDidMoveToWindow()
      {
        super.viewDidMoveToWindow()
        guard window != nil, let scrollView = enclosingScrollView else { return }

        if let document = scrollView.documentView as? NSStackView, !document.isFlipped
        {
          object_setClass(document, FlippedStackView.self)
          document.needsLayout = true

          if type(of: scrollView.contentView) == NSClipView.self
          {
            object_setClass(scrollView.contentView, SteadyClipView.self)
          }
        }

        scrollToTop()
        guard observer == nil else { return }
        observer = NotificationCenter.default.addObserver(forName: Kraken.sceneOpened,
                                                          object: nil,
                                                          queue: .main)
        { [weak self] _ in
          // The panels lay out again for the new scene first, so this waits a turn of the run loop.
          DispatchQueue.main.async { self?.scrollToTop() }
        }
      }

      private func scrollToTop()
      {
        guard let scrollView = enclosingScrollView else { return }
        scrollView.contentView.scroll(to: .zero)
        scrollView.reflectScrolledClipView(scrollView.contentView)
      }

      deinit
      {
        if let observer { NotificationCenter.default.removeObserver(observer) }
      }
    }

    /// Keeps the place it is scrolled to while its panel changes height. AppKit checks the place before the document has
    /// moved to its new spot, which scrolls the panel a little on every step of a dragged edge.
    final class SteadyClipView: NSClipView
    {
      override func constrainBoundsRect(_ proposed: NSRect) -> NSRect
      {
        var bounds = super.constrainBoundsRect(proposed)
        guard let documentView, !isFlipped else { return bounds }

        // the document hangs from the top, so zero is the top and lower is further down
        bounds.origin.y = min(0, max(proposed.minY, proposed.height - documentView.frame.height))
        return bounds
      }
    }

    /// The same stack view, with its origin at the top.
    final class FlippedStackView: NSStackView
    {
      override var isFlipped: Bool
      {
        true
      }
    }
  }
#endif
