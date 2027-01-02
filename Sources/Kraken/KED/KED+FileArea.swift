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
  /// The file browser as an area of the workspace. A double click opens a scene, shows a picture or brings in a model,
  /// and a file can be dragged into the viewport.
  @MainActor
  struct FileArea: View
  {
    let layout: Layout
    let slot: AreaSlot
    /// The height of the files, or nil to fill the area.
    let height: Double?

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
            NativeView(make: { [layout] in FileAreaView(layout: layout) })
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
        #if os(macOS)
          HeaderMenu("View", width: 50) { FileAreaView.shown?.viewEntries ?? [] }
          HeaderMenu("Select", width: 58) { FileAreaView.shown?.selectEntries ?? [] }
        #endif
        Spacer()
      }
      .padding(.horizontal, 6)
      .headerRow(height: AreaHeader.height)
      .background(Properties.region)
    }
  }
}

#if os(macOS)
  extension Kraken
  {
    /// The folder that the file browser's area shows, with its buttons over it.
    final class FileAreaView: NSView
    {
      private(set) weak static var shown: FileAreaView?

      private weak var scene: Layout?
      private let session: FileSession
      private let bar: FileToolbar
      private let list: FileListView
      private let files = NSScrollView()

      private static let gap: CGFloat = 6

      init(layout: Layout)
      {
        scene = layout
        session = FileSession(FileRequest("File Browser",
                                          action: "Open",
                                          goal: .openMany,
                                          filter: .assets))
        bar = FileToolbar(session)
        list = FileListView(session)
        super.init(frame: .zero)

        files.drawsBackground = false
        files.hasVerticalScroller = true
        files.autohidesScrollers = true
        files.scrollerStyle = .overlay
        files.documentView = list
        addSubview(files)
        addSubview(bar)
        listen()
        Self.shown = self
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

      private func listen()
      {
        session.onChange = { [weak self] in self?.refresh() }
        session.onPick = { [weak self] in self?.list.needsDisplay = true }
        list.onOpen = { [weak self] in self?.open($0) }
        list.onFail = { MessageBus.shared.post(.file, $0, level: .warning) }
        bar.onNewFolder = { [weak self] in self?.list.makeFolder() }
      }

      private func refresh()
      {
        session.look.folder = session.folder.path
        bar.refresh()
        needsLayout = true
        layoutSubtreeIfNeeded()
        list.fit()
        list.revealPick()
      }

      private func open(_ item: FileItem)
      {
        if item.isFolder { return session.go(to: item.url) }

        let ending = item.url.pathExtension.lowercased()
        if FileFilter.scenes.extensions.contains(ending)
        {
          scene?.replaceStage(with: item.url, asking: true)
        }
        else if FileFilter.pictures.extensions.contains(ending)
        {
          scene?.images.show(item.url)
        }
        else if FileFormat(of: item.url) != nil
        {
          scene?.importMesh(item.url)
        }
      }

      // MARK: menus

      var viewEntries: [MenuEntry]
      {
        let layouts = FilePlaces.Look.Layout.allCases.map
        { layout in
          MenuEntry(title: layout.rawValue, checked: session.look.layout == layout)
          { [session] in session.look.layout = layout }
        }
        return layouts + [
          .separator,
          MenuEntry(title: "Hidden Files", checked: session.look.showsHidden)
          { [session] in session.look.showsHidden.toggle() },
          MenuEntry(title: "Refresh") { [session] in session.read() },
        ]
      }

      var selectEntries: [MenuEntry]
      {
        [
          MenuEntry(title: "All") { [session] in session.pick(session.items.map(\.url)) },
          MenuEntry(title: "None") { [session] in session.pick([]) },
          MenuEntry(title: "Invert")
          { [session] in
            session.pick(session.items.filter { !session.isPicked($0) }.map(\.url))
          },
        ]
      }

      // MARK: layout

      override func resizeSubviews(withOldSize _: NSSize)
      {
        needsLayout = true
      }

      override func layout()
      {
        super.layout()

        let width = max(bounds.width - Self.gap * 2, 0)
        bar.frame = CGRect(x: Self.gap,
                           y: Self.gap,
                           width: width,
                           height: FileToolbar.height(in: width))

        let top = bar.frame.maxY + Self.gap
        files.frame = CGRect(x: 0,
                             y: top,
                             width: bounds.width,
                             height: max(bounds.height - top, 0))
        list.fit()
      }

      override func draw(_: NSRect)
      {
        Box.region.setFill()
        bounds.fill()
      }
    }
  }
#endif
