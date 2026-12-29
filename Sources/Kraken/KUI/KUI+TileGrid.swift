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
  /// One picture in a thumbnail grid, with its name under it.
  struct ThumbnailItem: Equatable
  {
    /// The key its picture is cached by.
    let key: String
    let title: String
    let detail: String
    /// The file its picture was read from, which changes when the picture is made again.
    let file: URL?
    /// Whether its picture is still being rendered.
    let rendering: Bool
    let lit: Bool

    init(key: String,
         title: String,
         detail: String = "",
         file: URL?,
         rendering: Bool,
         lit: Bool)
    {
      self.key = key
      self.title = title
      self.detail = detail
      self.file = file
      self.rendering = rendering
      self.lit = lit
    }
  }

  /// Lays pictures out in rows across the whole panel, fitting as many to a row as possible and growing them so no gap
  /// is left at the end. More rows than it has room for scroll inside it, so the panels under it stay in reach.
  @MainActor
  struct ThumbnailGrid: View
  {
    let items: [ThumbnailItem]
    /// The width of the panel around the grid.
    let width: Double
    let picture: @MainActor (String) -> PoseThumbnails.Picture?
    let action: @MainActor (Int) -> Void

    /// The rows that show before the grid scrolls. The half row at the end shows that there is more.
    private static var rows: Double
    {
      2.5
    }

    private var plan: ThumbnailPlan
    {
      ThumbnailPlan(width: width - 12,
                    count: items.count,
                    detailed: items.contains { !$0.detail.isEmpty })
    }

    var body: some View
    {
      let plan = plan
      #if os(macOS)
        let height = min(plan.height, plan.stride * Self.rows)
        NativeView(make: { ThumbnailGridView() },
                   update:
                   {
                     $0.picture = picture
                     $0.action = action
                     $0.show(items)
                   },
                   size: { _ in ViewSize(plan.width, height) })
      #else
        VStack(alignment: .leading, spacing: Int(ThumbnailPlan.rowGap))
        {
          ForEach(Array(stride(from: 0,
                               to: items.count,
                               by: plan.columns)),
                  id: \.self)
          { start in
            HStack(spacing: Int(ThumbnailPlan.gap))
            {
              ForEach(Array(start ..< min(start + plan.columns, items.count)), id: \.self)
              { i in
                ThumbnailTile(size: plan.side,
                              title: items[i].title,
                              detail: items[i].detail,
                              picture: picture(items[i].key),
                              rendering: items[i].rendering,
                              lit: items[i].lit) { action(i) }
              }
            }
          }
        }
      #endif
    }
  }

  /// Where the tiles of a thumbnail grid go for the width it has.
  struct ThumbnailPlan: Equatable
  {
    /// The smallest picture allowed before a row takes one tile fewer.
    static let smallest = 92.0
    static let gap = 6.0
    static let rowGap = 8.0
    /// The border around a picture that lights up.
    static let border = 3.0
    static let lineHeight = 16.0

    let width: Double
    let count: Int
    let columns: Int
    /// The side length of a tile's picture.
    let side: Double
    /// The height of a tile, from its picture's border to its last line of text.
    let tileHeight: Double

    init(width: Double,
         count: Int,
         detailed: Bool)
    {
      self.width = max(width, 0)
      self.count = count
      columns = max(2, Int((self.width + Self.gap) / (Self.smallest + 2 * Self.border + Self.gap)))
      let share = (self.width - Double(columns - 1) * Self.gap) / Double(columns)
      side = max((share - 2 * Self.border).rounded(.down), 32)
      tileHeight = side + 2 * Self.border + (detailed ? 2 : 1) * Self.lineHeight
    }

    /// The distance from the top of one row to the top of the next.
    var stride: Double
    {
      tileHeight + Self.rowGap
    }

    var height: Double
    {
      let rows = (count + columns - 1) / columns
      return rows == 0 ? 0 : Double(rows) * stride - Self.rowGap
    }

    func frame(_ i: Int) -> CGRect
    {
      CGRect(x: Double(i % columns) * (side + 2 * Self.border + Self.gap),
             y: Double(i / columns) * stride,
             width: side + 2 * Self.border,
             height: tileHeight)
    }
  }

  #if os(macOS)
    /// Scrolls the tiles of a thumbnail grid. It only has views for the tiles in sight and uses them again as others
    /// scroll in, so a character with hundreds of clips costs no more to lay out than one with ten.
    final class ThumbnailGridView: NSView
    {
      var picture: (String) -> PoseThumbnails.Picture? = { _ in nil }
      var action: (Int) -> Void = { _ in }

      private let scroll = NSScrollView()
      private let document = FlippedView()
      private var items: [ThumbnailItem] = []
      private var tiles: [Int: ThumbnailTileView] = [:]
      private var spare: [ThumbnailTileView] = []
      /// The pictures as the layers draw them, by the file each was read from.
      private var images: [URL: CGImage] = [:]

      /// The tiles that have a view now by their titles, so a script can find one on the screen.
      var titled: [(title: String, tile: NSView)]
      {
        tiles.sorted { $0.key < $1.key }.compactMap
        { i, tile in
          items.indices.contains(i) ? (items[i].title, tile) : nil
        }
      }

      override var isFlipped: Bool
      {
        true
      }

      override init(frame: NSRect)
      {
        super.init(frame: frame)
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.scrollerStyle = .overlay
        scroll.autohidesScrollers = true
        scroll.verticalScrollElasticity = .automatic
        scroll.documentView = document
        scroll.contentView.postsBoundsChangedNotifications = true
        addSubview(scroll)
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(scrolled),
                                               name: NSView.boundsDidChangeNotification,
                                               object: scroll.contentView)
      }

      @available(*, unavailable)
      required init?(coder _: NSCoder)
      {
        fatalError("init(coder:) is not supported")
      }

      func show(_ items: [ThumbnailItem])
      {
        self.items = items
        let files = Set(items.compactMap(\.file))
        images = images.filter { files.contains($0.key) }
        place()
      }

      override func layout()
      {
        super.layout()
        place()
      }

      @objc private func scrolled()
      {
        place()
      }

      /// Puts a view under every tile in sight and takes back the ones that scrolled away.
      private func place()
      {
        let plan = ThumbnailPlan(width: bounds.width,
                                 count: items.count,
                                 detailed: items.contains { !$0.detail.isEmpty })
        scroll.frame = bounds
        let size = NSSize(width: bounds.width, height: max(plan.height, bounds.height))
        if document.frame.size != size { document.setFrameSize(size) }

        let sight = scroll.contentView.bounds
        let first = max(Int(sight.minY / plan.stride), 0) * plan.columns
        let last = min((Int(sight.maxY / plan.stride) + 1) * plan.columns, items.count)
        let shown = first < last ? first ..< last : 0 ..< 0

        for (i, tile) in tiles where !shown.contains(i)
        {
          tile.removeFromSuperview()
          spare.append(tile)
          tiles[i] = nil
        }

        for i in shown
        {
          let tile = tiles[i] ?? spare.popLast() ?? ThumbnailTileView()
          tiles[i] = tile
          tile.frame = plan.frame(i)
          tile.show(items[i], image: image(items[i]))
          tile.action = { [weak self] in self?.action(i) }
          if tile.superview == nil { document.addSubview(tile) }
        }
      }

      private func image(_ item: ThumbnailItem) -> CGImage?
      {
        guard let file = item.file else { return nil }
        if let image = images[file] { return image }

        guard let picture = picture(item.key),
              let provider = CGDataProvider(data: Data(picture.bytes) as CFData)
        else { return nil }

        let image = CGImage(width: picture.width,
                            height: picture.height,
                            bitsPerComponent: 8,
                            bitsPerPixel: 32,
                            bytesPerRow: picture.width * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
                            provider: provider,
                            decode: nil,
                            shouldInterpolate: true,
                            intent: .defaultIntent)
        images[file] = image
        return image
      }
    }

    private final class FlippedView: NSView
    {
      override var isFlipped: Bool
      {
        true
      }
    }

    /// A tile of a thumbnail grid: a rendered picture of a clip or a pose with its name under it, lit while it plays.
    private final class ThumbnailTileView: NSView
    {
      var action: () -> Void = {}

      private var item: ThumbnailItem?
      private var hovered = false
      private var image: CGImage?
      private let picture = CALayer()

      private static let backdrop = NSColor(white: 0.12, alpha: 1)
      private static let field = NSColor(white: 0.349, alpha: 1)
      private static let fieldHover = NSColor(white: 0.41, alpha: 1)
      private static let accent = NSColor(srgbRed: 0.278,
                                          green: 0.447,
                                          blue: 0.702,
                                          alpha: 1)
      private static let text = NSColor(white: 0.894, alpha: 1)
      private static let label = NSColor(white: 0.79, alpha: 1)

      override var isFlipped: Bool
      {
        true
      }

      init()
      {
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        picture.contentsGravity = .resizeAspect
        picture.cornerRadius = 4
        picture.masksToBounds = true
        picture.minificationFilter = .trilinear
        layer?.addSublayer(picture)
      }

      @available(*, unavailable)
      required init?(coder _: NSCoder)
      {
        fatalError("init(coder:) is not supported")
      }

      func show(_ item: ThumbnailItem,
                image: CGImage?)
      {
        if self.item?.key != item.key { hovered = false }
        if self.item != item
        {
          self.item = item
          needsDisplay = true
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if self.image !== image
        {
          self.image = image
          picture.contents = image
          needsDisplay = true
        }
        let side = frame.width - 2 * ThumbnailPlan.border
        picture.frame = CGRect(x: ThumbnailPlan.border,
                               y: ThumbnailPlan.border,
                               width: side,
                               height: side)
        CATransaction.commit()
      }

      override func setFrameSize(_ size: NSSize)
      {
        if size != frame.size { needsDisplay = true }
        super.setFrameSize(size)
      }

      override func draw(_: NSRect)
      {
        guard let item else { return }

        let box = NSRect(x: 0,
                         y: 0,
                         width: bounds.width,
                         height: bounds.width)
        (item.lit ? Self.accent : hovered ? Self.fieldHover : Self.field).setFill()
        NSBezierPath(roundedRect: box,
                     xRadius: 6,
                     yRadius: 6).fill()
        Self.backdrop.setFill()
        NSBezierPath(roundedRect: box.insetBy(dx: ThumbnailPlan.border, dy: ThumbnailPlan.border),
                     xRadius: 4,
                     yRadius: 4).fill()
        if image == nil
        {
          line(item.rendering ? "rendering" : "no picture",
               at: box.midY - ThumbnailPlan.lineHeight / 2,
               color: Self.label)
        }

        line(item.title,
             at: box.maxY + 1,
             color: Self.text)
        line(item.detail,
             at: box.maxY + 1 + ThumbnailPlan.lineHeight,
             color: Self.label)
      }

      private func line(_ string: String,
                        at y: Double,
                        color: NSColor)
      {
        guard !string.isEmpty else { return }

        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.lineBreakMode = .byTruncatingMiddle
        (string as NSString).draw(in: NSRect(x: 0,
                                             y: y,
                                             width: bounds.width,
                                             height: ThumbnailPlan.lineHeight),
                                  withAttributes: [
                                    .font: NSFont.systemFont(ofSize: 11),
                                    .foregroundColor: color,
                                    .paragraphStyle: style,
                                  ])
      }

      override func updateTrackingAreas()
      {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero,
                                       options: [
                                         .mouseEnteredAndExited,
                                         .activeInKeyWindow,
                                         .inVisibleRect,
                                       ],
                                       owner: self,
                                       userInfo: nil))
      }

      override func mouseEntered(with _: NSEvent)
      {
        hovered = true
        needsDisplay = true
        // a title too long for its tile reads in full here
        toolTip = item?.title
      }

      override func mouseExited(with _: NSEvent)
      {
        hovered = false
        needsDisplay = true
      }

      override func mouseDown(with _: NSEvent)
      {}

      override func mouseUp(with event: NSEvent)
      {
        if bounds.contains(convert(event.locationInWindow, from: nil)) { action() }
      }
    }
  #endif
}
