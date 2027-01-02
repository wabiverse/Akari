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

  extension Kraken.ImageCanvas
  {
    override func mouseDown(with event: NSEvent)
    {
      mouse = convert(event.locationInWindow, from: nil)
      window?.makeFirstResponder(nil)
      if case .change = modal { return finish(keeps: true) }
      if let button = button(at: mouse)
      {
        modal = button == .zoom ? .zoom(last: mouse) : .pan(last: mouse)
        return
      }

      let flags = event.modifierFlags
      if session.isSampling
      {
        modal = .sample
        return sample()
      }
      if isPainting
      {
        if layout?.painting.begin(on: onPicture(mouse),
                                  reach: reach(Float(layout?.painting.radius ?? 1)),
                                  inverts: flags.contains(.control)) == true
        {
          modal = .paint
        }
        return
      }
      if flags.contains(.option)
      {
        modal = .pan(last: mouse)
        return
      }
      guard showsUVs else { return }

      press(adding: flags.contains(.shift))
    }

    /// Picks what is under the pointer. Over nothing, a drag picks what it goes around.
    private func press(adding: Bool)
    {
      let place = onPicture(mouse)
      let kept = adding ? session.picked : []
      if !session.pick(at: place,
                       within: reach(9),
                       adding: adding)
      {
        session.picked = kept
        modal = .box(from: place,
                     to: place,
                     kept: kept)
      }
    }

    override func mouseDragged(with event: NSEvent)
    {
      mouse = convert(event.locationInWindow, from: nil)
      switch modal
      {
        case nil:
          // what was just picked moves along with the pointer
          if showsUVs, !session.picked.isEmpty { begin(.move, isHeld: true) }
        default: follow(isFine: event.modifierFlags.contains(.shift))
      }
    }

    private func follow(isFine: Bool = false)
    {
      switch modal
      {
        case let .pan(last):
          pan(by: CGPoint(x: mouse.x - last.x, y: mouse.y - last.y))
          modal = .pan(last: mouse)
        case let .zoom(last):
          zoom(by: Float(pow(1.01, last.y - mouse.y)), around: CGPoint(x: bounds.midX, y: bounds.midY))
          modal = .zoom(last: mouse)
        case let .box(from, _, kept):
          let to = onPicture(mouse)
          modal = .box(from: from,
                       to: to,
                       kept: kept)
          session.pick(from: Akari.Math.min(from, to),
                       to: Akari.Math.max(from, to),
                       adding: kept)
        case .paint:
          layout?.painting.move(to: onPicture(mouse), reach: reach(Float(layout?.painting.radius ?? 1)))
        case .sample:
          sample()
        case .change:
          self.isFine = isFine
          apply()
        case nil: break
      }
    }

    override func mouseUp(with _: NSEvent)
    {
      switch modal
      {
        case .change(_,
                     _,
                     _,
                     _,
                     true): finish(keeps: true)
        case .change: break
        case .paint:
          layout?.painting.end()
          modal = nil
        default: modal = nil
      }
    }

    override func otherMouseDown(with event: NSEvent)
    {
      mouse = convert(event.locationInWindow, from: nil)
      if case .change = modal { return }

      modal = .pan(last: mouse)
    }

    override func otherMouseDragged(with event: NSEvent)
    {
      mouse = convert(event.locationInWindow, from: nil)
      follow()
    }

    override func otherMouseUp(with _: NSEvent)
    {
      if case .pan = modal { modal = nil }
    }

    override func rightMouseDown(with event: NSEvent)
    {
      mouse = convert(event.locationInWindow, from: nil)
      if case .change = modal { return finish(keeps: false) }
      guard showsUVs else { return }

      show(Kraken.ImageEditor.uvEntries(session, self))
    }

    private func button(at p: CGPoint) -> ViewButton?
    {
      ViewButton.allCases.first { rect(of: $0).contains(p) }
    }

    private func show(_ entries: [Kraken.MenuEntry])
    {
      Kraken.MenuPanel.show(Kraken.MenuEntry.menu(entries),
                            at: mouse,
                            in: self)
    }

    private func sample()
    {
      guard let color = session.picture?.sample(onPicture(mouse),
                                                size: Int(session.sampleSize)) else { return }

      session.sampled = color
      if isPainting { layout?.painting.color = SIMD3(color.x, color.y, color.z) }
    }

    // MARK: moving what is picked

    /// Has what is picked follow the pointer. A held change ends when the button is let go, and others on a click.
    func begin(_ change: Change,
               isHeld: Bool = false)
    {
      guard showsUVs, !session.picked.isEmpty else { return }

      isFine = false
      modal = .change(change,
                      from: mouse,
                      axis: nil,
                      typed: "",
                      isHeld: isHeld)
    }

    /// How far the change has gone, by the pointer or by the number that was typed.
    func amount(of change: Change,
                _ axis: Axis?,
                _ typed: String) -> (step: Place, turn: Float, scale: Place)
    {
      guard case let .change(_,
                             from,
                             _,
                             _,
                             _) = modal else { return (.zero, 0, .one) }

      let number = Float(typed)
      let slow: Float = isFine ? 0.1 : 1
      let along = axis.map { $0 == .x ? Place(1, 0) : Place(0, 1) }
      switch change
      {
        case .move:
          if let number { return (number * (along ?? Place(1, 0)), 0, .one) }

          let step = (onPicture(mouse) - onPicture(from)) * slow
          return (step * (along ?? .one), 0, .one)
        case .turn:
          if let number { return (.zero, number * .pi / 180, .one) }

          let center = onScreen(session.dragPivot ?? session.pivot ?? .zero)
          let now = atan2(center.y - mouse.y, mouse.x - center.x)
          let then = atan2(center.y - from.y, from.x - center.x)
          let turn = atan2(sin(now - then), cos(now - then))
          return (.zero, Float(turn) * slow, .one)
        case .scale:
          let center = onScreen(session.dragPivot ?? session.pivot ?? .zero)
          let now = hypot(mouse.x - center.x, mouse.y - center.y)
          let then = max(hypot(from.x - center.x, from.y - center.y), 1)
          let factor = number ?? 1 + (Float(now / then) - 1) * slow
          return (.zero, 0, along.map { .one + (factor - 1) * $0 } ?? Place(repeating: factor))
      }
    }

    private func apply()
    {
      guard case let .change(change,
                             _,
                             axis,
                             typed,
                             _) = modal else { return }

      let amount = amount(of: change, axis, typed)
      session.drag(named: change.rawValue + " UVs",
                   turn: amount.turn,
                   scale: amount.scale,
                   by: amount.step)
      needsDisplay = true
    }

    private func finish(keeps: Bool)
    {
      modal = nil
      session.endDrag(keeps: keeps)
    }

    // MARK: keys

    func handle(_ event: NSEvent) -> Bool
    {
      switch event.type
      {
        case .mouseMoved:
          guard event.window === window else { return false }

          moved(event)
          return false
        case .scrollWheel:
          guard isInside, !Kraken.MenuPanel.isOpen else { return false }

          scroll(event)
          return true
        case .magnify:
          guard isInside else { return false }

          zoom(by: Float(1 + event.magnification), around: mouse)
          return true
        case .keyDown:
          guard !Kraken.GameSession.takesInput,
                !Kraken.MenuPanel.isOpen,
                isInside,
                !(window?.firstResponder is NSText) else { return false }

          return key(event)
        default: return false
      }
    }

    private func moved(_ event: NSEvent)
    {
      mouse = convert(event.locationInWindow, from: nil)
      if case .change = modal { return follow(isFine: event.modifierFlags.contains(.shift)) }
      if isPainting { needsDisplay = true }

      let under = bounds.contains(mouse) ? button(at: mouse) : nil
      guard under != hovered else { return }

      hovered = under
      needsDisplay = true
      if let under
      {
        Kraken.PropertyTooltip.shared.schedule(under.help,
                                               over: self,
                                               part: rect(of: under))
      }
      else { Kraken.PropertyTooltip.shared.cancel(for: self) }
    }

    /// A wheel zooms about the pointer, and two fingers move the view unless command is held.
    private func scroll(_ event: NSEvent)
    {
      mouse = convert(event.locationInWindow, from: nil)
      let dx = Double(event.scrollingDeltaX)
      let dy = Double(event.scrollingDeltaY)
      let zooms = event.modifierFlags.contains(.command) || event.modifierFlags.contains(.control)

      if event.hasPreciseScrollingDeltas, !zooms { pan(by: CGPoint(x: dx, y: dy)) }
      else { zoom(by: Float(pow(1.005, event.hasPreciseScrollingDeltas ? dy : dy * 10)), around: mouse) }
    }

    private func key(_ event: NSEvent) -> Bool
    {
      let char = (event.charactersIgnoringModifiers ?? "").lowercased()
      if case .change = modal { return steer(event, char) }

      let flags = event.modifierFlags.intersection([.shift, .command, .option, .control])
      if event.keyCode == 115
      {
        frameAll()
        return true
      }
      if isPainting, let painting = layout?.painting, painting.key(char, flags) { return true }

      return showsUVs && command(char, flags)
    }

    /// Keys while what is picked follows the pointer: an axis, a number, or the end of it.
    private func steer(_ event: NSEvent,
                       _ char: String) -> Bool
    {
      guard case .change(let change,
                         let from,
                         var axis,
                         var typed,
                         let isHeld) = modal else { return false }

      switch (Int(event.keyCode), char)
      {
        case (53, _):
          finish(keeps: false)
          return true
        case (36, _),
             (76, _):
          finish(keeps: true)
          return true
        case (51, _): typed = String(typed.dropLast())
        case (_, "x"): axis = axis == .x ? nil : .x
        case (_, "y"): axis = axis == .y ? nil : .y
        case (_, "-"): typed = typed.hasPrefix("-") ? String(typed.dropFirst()) : "-" + typed
        case (_, _) where char.count == 1 && "0123456789.".contains(char): typed += char
        default: return true
      }

      modal = .change(change,
                      from: from,
                      axis: axis,
                      typed: typed,
                      isHeld: isHeld)
      apply()
      return true
    }

    private func command(_ char: String,
                         _ flags: NSEvent.ModifierFlags) -> Bool
    {
      switch (char, flags)
      {
        case ("g", []): begin(.move)
        case ("r", []): begin(.turn)
        case ("s", []): begin(.scale)
        case ("a", []): session.pickAll()
        case ("a", .option): session.picked = []
        case ("i", .control): session.invertPicked()
        case ("l", .control): session.pickLinked()
        case ("l", []):
          if let face = session.face(at: onPicture(mouse)), let map = session.chart?.map
          {
            session.picked.formUnion(map.corners(of: face))
            session.pickLinked()
          }
        case ("1", []): session.mode = .vertex
        case ("2", []): session.mode = .edge
        case ("3", []): session.mode = .face
        case ("4", []): session.mode = .island
        case ("p", .control): session.pack()
        case ("u", []): show(Kraken.ImageEditor.unwrapEntries(session))
        case ("m", []): session.merge()
        case (".", []),
             ("f", []): framePicked()
        default: return false
      }
      return true
    }
  }

  extension Kraken.ImageCanvas: Kraken.DrawsIcons
  {
    var icons: [(name: String, frame: CGRect)]
    {
      ViewButton.allCases.map { ($0.help.name, rect(of: $0)) }
    }
  }
#endif
