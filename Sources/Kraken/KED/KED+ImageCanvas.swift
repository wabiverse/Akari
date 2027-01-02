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

import AkariCore
import Foundation
#if os(macOS)
  import AppKit

  extension Kraken
  {
    /// Shows a picture with the uvs of the active mesh over it, and lets them be moved and painted on.
    final class ImageCanvas: NSView
    {
      typealias Place = SIMD2<Float>

      /// The ways that what is picked can be changed by the pointer.
      enum Change: String
      {
        case move = "Move"
        case turn = "Rotate"
        case scale = "Scale"
      }

      enum Axis
      {
        case x
        case y
      }

      /// What the pointer is in the middle of.
      enum Modal
      {
        case pan(last: CGPoint)
        case zoom(last: CGPoint)
        case box(from: Place, to: Place, kept: Set<Int>)
        case change(Change, from: CGPoint, axis: Axis?, typed: String, isHeld: Bool)
        case paint
        case sample
      }

      /// The buttons in the corner, which are dragged.
      enum ViewButton: CaseIterable
      {
        case zoom
        case pan

        var symbol: String
        {
          self == .zoom ? "plus.magnifyingglass" : "hand.raised.fill"
        }

        var help: PropertyHelp
        {
          var help = self == .zoom ? PropertyHelp(name: "Zoom", summary: "Drag up and down to zoom")
            : PropertyHelp(name: "Move View", summary: "Drag to slide the view")
          help.isIcon = true
          return help
        }
      }

      weak var layout: Layout?
      let session: ImageSession
      let showsUVs: Bool

      /// The place in the middle of the view, and how many points a picture's texel takes.
      var middle = Place(repeating: 0.5)
      var zoom: Float = 1
      var mouse = CGPoint.zero
      /// The circle around the pointer while it holds the paint brush.
      let ring = BrushRing()
      var hovered: ViewButton?
      var modal: Modal?
      {
        didSet
        {
          Cursors.show(cursor, over: self)
          needsDisplay = true
        }
      }

      /// The lines between the corners, kept until the uvs or what shows of them changes.
      var lines: [(a: Int, b: Int)] = []
      private var shownVersion = -1
      private var shownFaces: [Int] = []
      private var isFitted = false
      private var monitor: Any?
      private let ticker = Ticker()

      /// Whether the change under way follows the pointer slowly.
      var isFine = false

      /// The canvas of each kind that is on screen, which the header's menus and the scripts act on.
      private(set) weak static var image: ImageCanvas?
      private(set) weak static var uvs: ImageCanvas?

      init(layout: Layout,
           showsUVs: Bool)
      {
        self.layout = layout
        self.showsUVs = showsUVs
        session = layout.images
        super.init(frame: .zero)
        clipsToBounds = true
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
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

      override func acceptsFirstMouse(for _: NSEvent?) -> Bool
      {
        true
      }

      /// Whether the lines of the uvs show, which they also do under the paint.
      var showsLines: Bool
      {
        showsUVs || isPainting
      }

      /// Whether the pointer paints on the picture.
      var isPainting: Bool
      {
        !showsUVs && layout?.tab == .painting
      }

      private var cursor: NSCursor
      {
        switch modal
        {
          case .pan: Cursors.move
          case .zoom: .resizeUpDown
          case .change: Cursors.move
          case .box: Cursors.edit
          case .paint,
               .sample: Cursors.edit
          case nil: session.isSampling || isPainting ? Cursors.edit : .arrow
        }
      }

      override func viewDidMoveToWindow()
      {
        super.viewDidMoveToWindow()
        window?.acceptsMouseMovedEvents = true
        if window != nil
        {
          if showsUVs { Self.uvs = self } else { Self.image = self }
        }
        ticker.run(window != nil) { [weak self] in self?.poll() }
        listen(window != nil)
      }

      private func listen(_ listens: Bool)
      {
        if let monitor, !listens
        {
          NSEvent.removeMonitor(monitor)
          self.monitor = nil
        }
        guard listens, monitor == nil else { return }

        monitor = NSEvent.addLocalMonitorForEvents(matching: [
          .keyDown,
          .scrollWheel,
          .magnify,
          .mouseMoved,
        ])
        { [weak self] event in
          let consumed = MainActor.assumeIsolated { self?.handle(event) ?? false }
          return consumed ? nil : event
        }
      }

      /// Follows the selection, undo and the session's changes.
      private func poll()
      {
        session.follow(laysOut: showsLines)
        let faces = showsLines ? session.shownFaces : []
        guard session.version != shownVersion || faces != shownFaces else { return }

        shownVersion = session.version
        shownFaces = faces
        lines = session.chart.map { Self.lines(of: $0.map, faces) } ?? []
        needsDisplay = true
      }

      /// The sides of some faces, each once where two faces lie against each other.
      private static func lines(of map: UVMap,
                                _ faces: [Int]) -> [(a: Int, b: Int)]
      {
        struct Side: Hashable
        {
          var a: Place
          var b: Place
        }
        var known = Set<Side>()
        var lines: [(a: Int, b: Int)] = []
        for f in faces
        {
          let corners = map.corners(of: f)
          for c in corners
          {
            let next = c + 1 == corners.upperBound ? corners.lowerBound : c + 1
            let (a, b) = (map.places[c], map.places[next])
            let side = (a.x, a.y) < (b.x, b.y) ? Side(a: a, b: b) : Side(a: b, b: a)
            if known.insert(side).inserted { lines.append((c, next)) }
          }
        }
        return lines
      }

      // MARK: the view

      /// How many texels wide and high the picture is, or a plain square without one.
      var size: Place
      {
        session.picture.map { Place(Float($0.width), Float($0.height)) } ?? Place(repeating: 1024)
      }

      func onPicture(_ p: CGPoint) -> Place
      {
        let across = Place(Float(p.x - bounds.midX), Float(bounds.midY - p.y))
        return middle + across / (size * zoom)
      }

      func onScreen(_ place: Place) -> CGPoint
      {
        let across = (place - middle) * size * zoom
        return CGPoint(x: bounds.midX + CGFloat(across.x), y: bounds.midY - CGFloat(across.y))
      }

      /// How far `points` on the screen reach on the picture.
      func reach(_ points: Float) -> Place
      {
        points / (size * zoom)
      }

      /// Fits a part of the picture into the view.
      func frame(_ low: Place,
                 _ high: Place)
      {
        guard bounds.width > 1, bounds.height > 1 else { return }

        let room = Place(Float(bounds.width), Float(bounds.height)) - 48
        let fit = Akari.Math.max(room, Place(repeating: 16)) / Akari.Math.max((high - low) * size, Place(repeating: 1e-3))
        zoom = fit.min().clamped(to: 0.02 ... 64)
        middle = (low + high) * 0.5
        needsDisplay = true
      }

      func frameAll()
      {
        frame(.zero, .one)
      }

      func framePicked()
      {
        guard showsUVs, let map = session.chart?.map else { return frameAll() }

        let corners = session.picked.isEmpty ? session.shownFaces.flatMap { Array(map.corners(of: $0)) } : Array(session.picked)
        guard let first = corners.first else { return frameAll() }

        var low = map.places[first]
        var high = low
        for c in corners
        {
          low = Akari.Math.min(low, map.places[c])
          high = Akari.Math.max(high, map.places[c])
        }
        frame(low, high)
      }

      func zoom(by factor: Float,
                around p: CGPoint)
      {
        let held = onPicture(p)
        zoom = (zoom * factor).clamped(to: 0.02 ... 64)
        middle += held - onPicture(p)
        needsDisplay = true
      }

      /// Shows each texel as one point of the screen.
      func showActualSize()
      {
        zoom = 1
        needsDisplay = true
      }

      func pan(by step: CGPoint)
      {
        middle -= Place(Float(step.x), -Float(step.y)) / (size * zoom)
        needsDisplay = true
      }

      override func setFrameSize(_ newSize: NSSize)
      {
        super.setFrameSize(newSize)
        if !isFitted, newSize.width > 20, newSize.height > 20
        {
          isFitted = true
          frameAll()
        }
        needsDisplay = true
      }

      var isInside: Bool
      {
        guard let window, !isHiddenOrHasHiddenAncestor else { return false }

        return bounds.contains(convert(window.convertPoint(fromScreen: Pointer.location), from: nil))
      }

      static let buttonRadius: CGFloat = 14

      func rect(of button: ViewButton) -> CGRect
      {
        let r = Self.buttonRadius
        return CGRect(x: bounds.maxX - 12 - r * 2,
                      y: 12 + (button == .zoom ? 0 : r * 2 + 4),
                      width: r * 2,
                      height: r * 2)
      }
    }
  }
#endif
