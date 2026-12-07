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

extension Kraken
{
  /// the info log window lists every report on the message bus as it comes in, with errors in red and warnings in yellow
  @MainActor
  enum InfoLog
  {
    #if os(macOS)
      private static var window: InfoLogWindow?
    #endif

    /// opens the info log window, or brings it to the front when it is already open
    static func show()
    {
      #if os(macOS)
        let shown = window ?? InfoLogWindow()
        window = shown
        shown.makeKeyAndOrderFront(nil)
      #endif
    }

    /// the color a report is drawn in, shared by the info log and the status bar
    static func color(of report: MessageBus.Report) -> PlatformColor
    {
      switch report.level
      {
        case .error: PlatformColor(red: 1, green: 0.42, blue: 0.38, alpha: 1)
        case .warning: PlatformColor(red: 1, green: 0.8, blue: 0.3, alpha: 1)
        case .info: report.topic == .edit || report.topic == .history
          ? PlatformColor(red: 0.55, green: 0.75, blue: 1, alpha: 1)
          : PlatformColor(white: 0.8, alpha: 1)
      }
    }
  }

  #if os(macOS)
    /// a floating panel with the log text, a filter for errors and a button that clears it
    final class InfoLogWindow: NSPanel
    {
      private let text = NSTextView()
      private let errorsOnly = NSButton(checkboxWithTitle: "Errors and Warnings Only", target: nil, action: nil)
      private var subscription: MessageBus.Subscription?
      private var pending = false

      private static let font = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
      private static let dim = NSColor(white: 0.5, alpha: 1)

      private static let clock: DateFormatter =
      {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter
      }()

      init()
      {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 720, height: 420),
                   styleMask: [.titled, .closable, .resizable, .utilityWindow], backing: .buffered, defer: false)
        title = "Info Log"
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        center()

        let clear = NSButton(title: "Clear", target: self, action: #selector(clearLog))
        clear.bezelStyle = .rounded
        clear.controlSize = .small
        errorsOnly.target = self
        errorsOnly.action = #selector(refilter)
        errorsOnly.controlSize = .small

        let bar = NSStackView(views: [errorsOnly, NSView(), clear])
        bar.orientation = .horizontal
        bar.edgeInsets = NSEdgeInsets(top: 6, left: 10, bottom: 6, right: 10)

        text.isEditable = false
        text.isRichText = true
        text.backgroundColor = NSColor(white: 0.1, alpha: 1)
        text.textContainerInset = NSSize(width: 6, height: 6)
        text.isVerticallyResizable = true
        text.autoresizingMask = [.width]

        let scroll = NSScrollView()
        scroll.documentView = text
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false

        let stack = NSStackView(views: [bar, scroll])
        stack.orientation = .vertical
        stack.spacing = 0
        stack.alignment = .leading
        bar.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        scroll.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        contentView = stack

        subscription = MessageBus.shared.subscribe { [weak self] _ in self?.scheduleRedraw() }
        redraw()
      }

      /// redraws once for a burst of reports instead of once for every report
      private func scheduleRedraw()
      {
        guard !pending else { return }

        pending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1)
        { [weak self] in
          self?.pending = false
          self?.redraw()
        }
      }

      private func redraw()
      {
        let filtered = errorsOnly.state == .on
        let reports = MessageBus.shared.reports.filter { !filtered || $0.level >= .warning }
        let log = NSMutableAttributedString()

        for report in reports
        {
          let time = Self.clock.string(from: report.time)
          let topic = report.topic.rawValue.padding(toLength: 9, withPad: " ", startingAt: 0)
          let repeats = report.count > 1 ? "  ×\(report.count)" : ""

          log.append(NSAttributedString(string: "\(time)  \(topic)", attributes: [.font: Self.font, .foregroundColor: Self.dim]))
          log.append(NSAttributedString(string: report.text + repeats + "\n",
                                        attributes: [.font: Self.font, .foregroundColor: InfoLog.color(of: report)]))
        }

        let atBottom = (text.enclosingScrollView?.verticalScroller?.floatValue ?? 1) > 0.98
        text.textStorage?.setAttributedString(log)

        if atBottom { text.scrollToEndOfDocument(nil) }
      }

      @objc private func clearLog()
      {
        MessageBus.shared.clear()
        redraw()
      }

      @objc private func refilter()
      {
        redraw()
      }
    }
  #endif
}
