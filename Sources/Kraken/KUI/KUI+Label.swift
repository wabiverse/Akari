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
  /// Text that is measured and drawn once, then left alone until it says something else or looks different.
  ///
  /// `Text` sets its string and measures it again every time a stack asks for its size, several times a layout, which
  /// adds up while an edge drags.
  struct Label: View
  {
    let text: String

    init(_ text: String)
    {
      self.text = text
    }

    var body: Never
    {
      // the return keeps the view builder out of it
      // swiftformat:disable:next redundantReturn
      return preconditionFailure("a label has no body")
    }

    func children(backend _: some BaseAppBackend,
                  snapshots _: [ViewGraphSnapshotter.NodeSnapshot]?,
                  environment _: EnvironmentValues) -> any ViewGraphNodeChildren
    {
      LabelMeasure()
    }

    func layoutableChildren(backend _: some BaseAppBackend,
                            children _: any ViewGraphNodeChildren) -> [LayoutSystem.LayoutableChild]
    {
      []
    }

    func asWidget<Backend: BaseAppBackend>(_: any ViewGraphNodeChildren,
                                           backend: Backend) -> Backend.Widget
    {
      backend.createTextView()
    }

    func computeLayout<Backend: BaseAppBackend>(_ widget: Backend.Widget,
                                                children: any ViewGraphNodeChildren,
                                                proposedSize: ProposedViewSize,
                                                environment: EnvironmentValues,
                                                backend: Backend) -> ViewLayoutResult
    {
      guard let measure = children as? LabelMeasure else { return .leafView(size: ViewSize(0, 0)) }

      let look = LabelMeasure.Look(text: text,
                                   font: environment.resolvedFont,
                                   color: environment.suggestedForegroundColor.resolve(in: environment),
                                   scheme: environment.colorScheme,
                                   alignment: environment.multilineTextAlignment,
                                   lines: environment.lineLimitSettings,
                                   selectable: environment.isTextSelectionEnabled)
      if measure.look != look
      {
        measure.look = look
        measure.sizes = [:]
        backend.updateTextView(widget,
                               content: text,
                               environment: environment)
      }

      func size(_ width: Int?,
                _ height: Int?) -> SIMD2<Int>
      {
        let room = LabelMeasure.Room(width: width, height: height)
        if let known = measure.sizes[room] { return known }

        let size = backend.size(of: text,
                                whenDisplayedIn: widget,
                                proposedWidth: width,
                                proposedHeight: height,
                                environment: environment)

        // a dragged edge offers a new width every frame, so old sizes are dropped before they pile up
        if measure.sizes.count > 32 { measure.sizes = [:] }
        measure.sizes[room] = size
        return size
      }

      func room(_ length: Double?) -> Int?
      {
        guard let length, length.isFinite else { return nil }
        return max(1, LayoutSystem.roundSize(length))
      }

      // text that fits takes the same size however much room is left over
      let width = room(proposedSize.width)
      let height = room(proposedSize.height)
      let whole = size(nil, nil)
      if whole.x <= width ?? .max, whole.y <= height ?? .max
      {
        return .leafView(size: ViewSize(Double(whole.x), Double(whole.y)))
      }

      var fitted = size(width, height)
      if proposedSize.width == 0, fitted.x == 1 { fitted.x = 0 }
      return .leafView(size: ViewSize(Double(fitted.x), Double(fitted.y)))
    }

    func commit<Backend: BaseAppBackend>(_ widget: Backend.Widget,
                                         children _: any ViewGraphNodeChildren,
                                         layout: ViewLayoutResult,
                                         environment _: EnvironmentValues,
                                         backend: Backend)
    {
      backend.setSize(of: widget, to: layout.size.vector)
    }
  }

  /// What a label looked like when it was last measured, and the sizes it took.
  @MainActor
  private final class LabelMeasure: ViewGraphNodeChildren
  {
    struct Look: Equatable
    {
      let text: String
      let font: Font.Resolved
      let color: Color.Resolved
      let scheme: ColorScheme
      let alignment: HorizontalAlignment
      let lines: LineLimit?
      let selectable: Bool
    }

    struct Room: Hashable
    {
      let width: Int?
      let height: Int?
    }

    var look: Look?
    var sizes: [Room: SIMD2<Int>] = [:]

    var widgets: [AnyWidget]
    {
      []
    }

    var erasedNodes: [ErasedViewGraphNode]
    {
      []
    }
  }
}
