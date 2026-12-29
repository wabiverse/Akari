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

#if os(macOS)
  import AkariRender
  import AppKit

  /// Shows a background render as it goes, with the frame clearing up in a picture over the bar.
  @MainActor
  final class RenderProgressWindow: NSObject, NSWindowDelegate
  {
    private let window: NSWindow
    private let picture = NSView()
    private let waiting = NSTextField(labelWithString: "The first frame will appear here")
    private let title = RenderProgressWindow.label(size: 13, weight: .semibold, color: .labelColor)
    private let percent = RenderProgressWindow.label(size: 13, weight: .regular, color: .secondaryLabelColor)
    private let detail = RenderProgressWindow.label(size: 11, weight: .regular, color: .secondaryLabelColor)
    private let time = RenderProgressWindow.label(size: 11, weight: .regular, color: .secondaryLabelColor)
    private let bar = NSProgressIndicator()
    private let reveal = NSButton()
    private let stop = NSButton()
    private var shown: Date?

    /// The worker leaves its pictures here, as long as the file beside it says that someone is looking.
    private let file: URL
    private var wanted: URL
    {
      URL(filePath: file.path + ".wanted")
    }

    var onCancel: (() -> Void)?
    var onClose: (() -> Void)?
    private var report: Kraken.RenderReport

    var isVisible: Bool
    {
      window.isVisible
    }

    init(report: Kraken.RenderReport,
         file: URL)
    {
      self.report = report
      self.file = file
      window = NSWindow(contentRect: NSRect(x: 0,
                                            y: 0,
                                            width: Self.width,
                                            height: 400),
                        styleMask: [
                          .titled,
                          .closable,
                          .miniaturizable,
                          .resizable,
                        ],
                        backing: .buffered,
                        defer: false)
      super.init()
      build()
      update(report)
    }

    private static let width = 560.0
    private static let narrowest = 380.0

    private static func label(size: Double,
                              weight: NSFont.Weight,
                              color: NSColor) -> NSTextField
    {
      let label = NSTextField(labelWithString: "")
      label.font = .monospacedDigitSystemFont(ofSize: size, weight: weight)
      label.textColor = color
      label.lineBreakMode = .byTruncatingMiddle
      return label
    }

    private func build()
    {
      picture.wantsLayer = true
      picture.layer?.backgroundColor = .black
      picture.layer?.contentsGravity = .resizeAspect
      waiting.textColor = .tertiaryLabelColor
      waiting.translatesAutoresizingMaskIntoConstraints = false
      picture.addSubview(waiting)

      bar.style = .bar
      bar.minValue = 0
      bar.maxValue = 1
      bar.isIndeterminate = true
      bar.startAnimation(nil)

      reveal.title = "Show in Finder"
      reveal.bezelStyle = .rounded
      reveal.target = self
      reveal.action = #selector(revealFile(_:))
      stop.bezelStyle = .rounded
      stop.target = self
      stop.action = #selector(cancelOrClose(_:))

      let content = NSView()
      let rows = NSStackView(views: [
        Self.row(title, percent),
        bar,
        Self.row(detail, time),
        Self.row(reveal, stop),
      ])
      rows.orientation = .vertical
      rows.spacing = 6
      rows.setCustomSpacing(16, after: rows.views[2])
      for view in [
        picture,
        rows,
      ]
      {
        view.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(view)
      }

      NSLayoutConstraint.activate([
        content.widthAnchor.constraint(greaterThanOrEqualToConstant: Self.narrowest),
        picture.heightAnchor.constraint(greaterThanOrEqualToConstant: Self.narrowest / 4),
        picture.topAnchor.constraint(equalTo: content.topAnchor),
        picture.leadingAnchor.constraint(equalTo: content.leadingAnchor),
        picture.trailingAnchor.constraint(equalTo: content.trailingAnchor),
        waiting.centerXAnchor.constraint(equalTo: picture.centerXAnchor),
        waiting.centerYAnchor.constraint(equalTo: picture.centerYAnchor),
        rows.topAnchor.constraint(equalTo: picture.bottomAnchor, constant: 14),
        rows.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
        rows.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
        rows.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -16),
      ] + rows.views.map { $0.widthAnchor.constraint(equalTo: rows.widthAnchor) })
      window.title = report.scene
      window.isReleasedWhenClosed = false
      window.contentView = content
      window.delegate = self
      setShape(9.0 / 16)
    }

    /// Puts one view at each end of a row.
    private static func row(_ left: NSView,
                            _ right: NSView) -> NSStackView
    {
      let row = NSStackView()
      row.orientation = .horizontal
      row.distribution = .fill
      row.addView(left, in: .leading)
      row.addView(right, in: .trailing)
      left.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
      return row
    }

    /// Sizes the window so the picture has the frame's own shape, within reason for a very tall one.
    private func setShape(_ ratio: Double)
    {
      guard let content = window.contentView else { return }

      content.layoutSubtreeIfNeeded()
      let width = content.frame.width
      let below = content.frame.height - picture.frame.height
      let top = corner
      window.setContentSize(NSSize(width: width, height: (width * min(ratio, 1.1)).rounded() + below))
      window.setFrameTopLeftPoint(top)
    }

    func show()
    {
      if !window.isVisible { window.center() }
      FileManager.default.createFile(atPath: wanted.path, contents: nil)
      window.makeKeyAndOrderFront(nil)
      NSApplication.shared.activate(ignoringOtherApps: true)
    }

    /// The window's top left corner on the screen.
    var corner: NSPoint
    {
      NSPoint(x: window.frame.minX, y: window.frame.maxY)
    }

    /// Takes the place of another render's window, leaving whatever the user is typing in alone.
    func show(at corner: NSPoint)
    {
      window.setFrameTopLeftPoint(corner)
      FileManager.default.createFile(atPath: wanted.path, contents: nil)
      window.orderFrontRegardless()
    }

    func close()
    {
      window.close()
    }

    func update(_ report: Kraken.RenderReport)
    {
      self.report = report
      title.stringValue = report.title
      detail.stringValue = report.detail
      time.stringValue = report.time
      percent.stringValue = report.phase == .preparing ? "" : report.percent
      // A script can take the file somewhere else once it is written.
      reveal.isEnabled = report.saved.map(FileManager.default.fileExists(atPath:)) ?? false

      if report.phase != .preparing, bar.isIndeterminate
      {
        bar.stopAnimation(nil)
        bar.isIndeterminate = false
      }
      bar.doubleValue = report.fraction

      stop.title = report.phase.isOver ? "Done" : "Cancel Render"
      stop.keyEquivalent = report.phase.isOver ? "\r" : ""
      stop.isEnabled = report.phase != .stopping
      if window.isVisible { showPicture() }
    }

    private func showPicture()
    {
      let made = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date
      guard let made, made != shown, let image = Kraken.RenderTick.picture(at: file) else { return }

      shown = made
      guard let provider = CGDataProvider(data: Data(image.rgba) as CFData),
            let space = CGColorSpace(name: CGColorSpace.sRGB),
            let frame = CGImage(width: image.width,
                                height: image.height,
                                bitsPerComponent: 8,
                                bitsPerPixel: 32,
                                bytesPerRow: image.width * 4,
                                space: space,
                                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                                provider: provider,
                                decode: nil,
                                shouldInterpolate: true,
                                intent: .defaultIntent)
      else { return }

      if !waiting.isHidden
      {
        waiting.isHidden = true
        setShape(Double(image.height) / Double(image.width))
      }

      CATransaction.begin()
      CATransaction.setDisableActions(true)
      picture.layer?.contents = frame
      CATransaction.commit()
    }

    @objc private func revealFile(_: Any?)
    {
      guard let saved = report.saved else { return }
      NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: saved)])
    }

    @objc private func cancelOrClose(_: Any?)
    {
      if report.phase.isOver { window.close() }
      else { onCancel?() }
    }

    func windowWillClose(_: Notification)
    {
      try? FileManager.default.removeItem(at: wanted)
      onClose?()
    }

    /// Removes the files that the worker and this window share.
    func cleanUp()
    {
      try? FileManager.default.removeItem(at: wanted)
      try? FileManager.default.removeItem(at: file)
    }
  }
#endif
