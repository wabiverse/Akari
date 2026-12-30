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
import SwiftCrossUI

extension Kraken
{
  /// The settings of the strip picked in the sequence editor.
  struct StripPanel: View
  {
    @State private var session: SequenceSession

    init(session: SequenceSession)
    {
      _session = State(wrappedValue: session)
    }

    /// How a strip runs through its clip.
    enum Retime: String, CaseIterable
    {
      case even = "Even"
      case easeIn = "Ease In"
      case easeOut = "Ease Out"
      case easeBoth = "Ease In and Out"
      case custom = "Custom"

      /// The knots of the retime, or nil for one that needs none.
      var warp: Akari.Time.Strip.Warp?
      {
        let points: [(Double, Double)]
        switch self
        {
          case .even,
               .custom: return nil
          case .easeIn: points = [
              (0, 0),
              (0.5, 0.25),
              (1, 1),
            ]
          case .easeOut: points = [
              (0, 0),
              (0.5, 0.75),
              (1, 1),
            ]
          case .easeBoth: points = [
              (0, 0),
              (0.25, 0.1),
              (0.75, 0.9),
              (1, 1),
            ]
        }
        return .init(knots: points.map { Akari.Time.Knot(input: $0.0, output: $0.1) })
      }

      init(_ warp: Akari.Time.Strip.Warp?)
      {
        guard let warp
        else
        {
          self = .even
          return
        }

        self = [.easeIn, .easeOut, .easeBoth].first { $0.warp == warp } ?? .custom
      }
    }

    var body: some View
    {
      if let strip = session.strip(session.active)
      {
        PropertiesPanel("Strip")
        {
          Properties.row("Clip") { Text(strip.clipName).font(Properties.font).foregroundColor(Properties.text) }
          number("Start", { $0.time.span.start }) { $0.time = $0.time.moved(by: $1 - $0.time.span.start) }
          number("End", { $0.time.span.end })
          { strip, end in
            let start = strip.time.span.start
            strip.time = strip.time.stretched(to: .init(start: start,
                                                        end: max(end, start + Akari.Time.Strip.shortest)))
          }
          number("Clip Start", { $0.time.clipStart }) { $0.time.clipStart = $1 }
          number("Clip End", { $0.time.clipEnd }) { $0.time.clipEnd = $1 }
          number("Loops",
                 { $0.time.loops },
                 in: 0.01 ... 1000,
                 step: 0.1,
                 digits: 2)
          { $0.time.loops = $1 }

          Properties.row("Retime")
          {
            Dropdown(options: Retime.allCases.filter { $0 != .custom }.map(\.rawValue),
                     selection: Binding(get: { Retime(session.strip(session.active)?.time.warp).rawValue },
                                        set: { name in
                                          guard let retime = name.flatMap(Retime.init(rawValue:)) else { return }

                                          change("Retime Strip") { $0.time.warp = retime.warp }
                                        }))
          }
          Properties.row("Blend")
          {
            Dropdown(options: [
              "Over",
              "Add",
            ],
            selection: Binding(get: { strip.time.blend == .add ? "Add" : "Over" },
                               set: { name in
                                 change("Blend Strip") { $0.time.blend = name == "Add" ? .add : .over }
                               }))
          }
          if !strip.isWeightKeyed
          {
            number("Weight",
                   { $0.weight },
                   in: 0 ... 1,
                   step: 0.05,
                   digits: 2)
            { $0.weight = $1 }
          }
          number("Fade In", { ($0.time.fadeInEnd ?? $0.time.span.start) - $0.time.span.start }, in: 0 ... 1e6)
          { $0.time.fadeInEnd = $1 > 0 ? min($0.time.span.start + $1, $0.time.span.end) : nil }
          number("Fade Out", { $0.time.span.end - ($0.time.fadeOutStart ?? $0.time.span.end) }, in: 0 ... 1e6)
          { $0.time.fadeOutStart = $1 > 0 ? max($0.time.span.end - $1, $0.time.span.start) : nil }
          Properties.check("Carry Motion",
                           Binding(get: { session.strip(session.active)?.time.carriesMotion ?? false },
                                   set: { carries in change("Carry Motion") { $0.time.carriesMotion = carries } }))
        }
      }
    }

    private func change(_ title: String,
                        _ body: (inout Sequencing.Strip) -> Void)
    {
      guard let active = session.active else { return }

      session.change(title, [active], body)
    }

    private func number(_ label: String,
                        _ read: @escaping (Sequencing.Strip) -> Double,
                        in range: ClosedRange<Double> = -1e6 ... 1e6,
                        step: Double = 1,
                        digits: Int = 0,
                        _ write: @escaping (inout Sequencing.Strip, Double) -> Void) -> some View
    {
      Properties.row(label)
      {
        NumberField(value: Binding(get: { session.strip(session.active).map(read) ?? 0 },
                                   set: { value in change("\(label) of Strip") { write(&$0, value) } }),
                    range: range,
                    step: step,
                    format: { String(format: "%.\(digits)f", $0) })
      }
    }
  }
}
