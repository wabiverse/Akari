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

import CxxStdlib
import Foundation
import HdAkari
import HydraKit

extension Kraken
{
  /// A usd spline as the spline editor works on it. It is the curve an animator shapes knot by knot instead of a run of
  /// baked samples, read from and written back to its attribute through ts.
  struct Spline: Equatable
  {
    /// How the curve runs on from a knot to the next one.
    enum Interpolation: Int, CaseIterable
    {
      case block
      case held
      case linear
      case curve
    }

    /// How the curve continues past its first and last knots.
    enum Extrapolation: Int, CaseIterable
    {
      case block
      case held
      case linear
      case sloped
      case repeating
      case reset
      case oscillate
    }

    struct Knot: Equatable
    {
      var time: Double
      var value: Double
      /// The value just before the knot, for a curve that jumps there, or nil when it has one value.
      var preValue: Double?
      var interpolation = Interpolation.curve
      var preWidth = 0.0
      var preSlope = 0.0
      var postWidth = 0.0
      var postSlope = 0.0
      /// Whether ts eases the tangent on its own, which every new knot does until an animator breaks it.
      var preAuto = true
      var postAuto = true
    }

    var hermite = false
    var preExtrapolation = Extrapolation.held
    var preSlope = 0.0
    var postExtrapolation = Extrapolation.held
    var postSlope = 0.0
    var knots: [Knot] = []

    init(knots: [Knot] = [])
    {
      self.knots = knots
    }

    /// Reads the numbers that the ts helpers lay a spline out as.
    init?(numbers: [Double])
    {
      guard numbers.count >= 5, (numbers.count - 5) % 10 == 0 else { return nil }

      hermite = numbers[0] == 1
      preExtrapolation = Extrapolation(rawValue: Int(numbers[1])) ?? .held
      preSlope = numbers[2]
      postExtrapolation = Extrapolation(rawValue: Int(numbers[3])) ?? .held
      postSlope = numbers[4]
      var read: [Knot] = []
      for i in stride(from: 5,
                      to: numbers.count,
                      by: 10)
      {
        let pre: Double = numbers[i + 2]
        let mode = Interpolation(rawValue: Int(numbers[i + 3])) ?? .curve
        let knot = Knot(time: numbers[i],
                        value: numbers[i + 1],
                        preValue: pre.isNaN ? nil : pre,
                        interpolation: mode,
                        preWidth: numbers[i + 4],
                        preSlope: numbers[i + 5],
                        postWidth: numbers[i + 6],
                        postSlope: numbers[i + 7],
                        preAuto: numbers[i + 8] != 0,
                        postAuto: numbers[i + 9] != 0)
        read.append(knot)
      }
      knots = read
    }

    /// The spline laid out the way the ts helpers read it.
    var numbers: [Double]
    {
      let curve: Double = hermite ? 1 : 0
      var out: [Double] = [
        curve,
        Double(preExtrapolation.rawValue),
        preSlope,
        Double(postExtrapolation.rawValue),
        postSlope,
      ]
      for knot in knots
      {
        let preAuto: Double = knot.preAuto ? 1 : 0
        let postAuto: Double = knot.postAuto ? 1 : 0
        let preValue: Double = knot.preValue ?? .nan
        let row: [Double] = [
          knot.time,
          knot.value,
          preValue,
          Double(knot.interpolation.rawValue),
          knot.preWidth,
          knot.preSlope,
          knot.postWidth,
          knot.postSlope,
          preAuto,
          postAuto,
        ]
        out += row
      }
      return out
    }

    private var data: Overlay.Double_Vector
    {
      var out = Overlay.Double_Vector()
      for number in numbers
      {
        out.push_back(number)
      }
      return out
    }

    // MARK: attributes

    /// Returns whether an attribute holds a spline rather than time samples.
    nonisolated static func has(_ attribute: Usd.Attribute) -> Bool
    {
      Pixar.HdAkariHasSpline(attribute)
    }

    /// Returns the attribute's spline, or nil when it holds none.
    nonisolated static func read(_ attribute: Usd.Attribute) -> Spline?
    {
      guard has(attribute) else { return nil }

      return Spline(numbers: Array(Pixar.HdAkariSplineData(attribute)))
    }

    /// Writes the spline to the attribute, which takes it in its own value type.
    @discardableResult
    nonisolated func write(_ attribute: Usd.Attribute) -> Bool
    {
      Pixar.HdAkariSetSplineData(attribute, data)
    }

    /// Returns a spline through an attribute's time samples, with each sample a knot whose tangents ease on their own,
    /// the way an animator takes baked keys into the spline editor.
    nonisolated static func from(samples: [(time: Double, value: Double)]) -> Spline
    {
      Spline(knots: samples.map { Knot(time: $0.time, value: $0.value) }).normalized
    }

    // MARK: shape

    /// The spline as ts keeps it, with its eased tangents worked out and its knots in time order.
    var normalized: Spline
    {
      Spline(numbers: Array(Pixar.HdAkariSplineNormalized(data))) ?? self
    }

    func value(at time: Double) -> Double
    {
      Pixar.HdAkariSplineEval(data, time)
    }

    /// Returns the curve at many times, which is far quicker than asking for them one by one, since that rebuilds the
    /// spline each time.
    func values(at times: [Double]) -> [Double]
    {
      if let keyed = keyedValues(at: times) { return keyed }

      return Array(Pixar.HdAkariSplineValues(data, Posing.doubles(times)))
    }

    /// The values of the knots at some rising times, or nil when any time falls between two of them. A clip keyed on
    /// every frame is read this way, since looking each time up in thousands of knots takes minutes.
    private func keyedValues(at times: [Double]) -> [Double]?
    {
      guard times.count > 1 else { return nil }

      var values: [Double] = []
      values.reserveCapacity(times.count)

      let knots = knots
      var next = 0
      for time in times
      {
        while next < knots.count, knots[next].time < time - 1e-6
        {
          next += 1
        }
        guard next < knots.count, abs(knots[next].time - time) <= 1e-6 else { return nil }

        values.append(knots[next].value)
      }
      return values
    }

    /// Returns the spline with a knot added at a time that keeps its shape.
    func breakdown(at time: Double) -> Spline
    {
      Spline(numbers: Array(Pixar.HdAkariSplineBreakdown(data, time))) ?? self
    }

    /// Returns the curve between two times as polylines in time and value, accurate to within `tolerance` pixels at the
    /// given scales in pixels per unit.
    func polylines(from start: Double,
                   to end: Double,
                   timeScale: Double,
                   valueScale: Double,
                   tolerance: Double = 0.5) -> [[SIMD2<Double>]]
    {
      let flat = Array(Pixar.HdAkariSplineSamples(data,
                                                  start,
                                                  end,
                                                  timeScale,
                                                  valueScale,
                                                  tolerance))
      var lines: [[SIMD2<Double>]] = []
      var i = 0
      while i < flat.count
      {
        let count = Int(flat[i])
        i += 1
        guard i + count * 2 <= flat.count else { break }

        lines.append((0 ..< count).map { SIMD2(flat[i + $0 * 2], flat[i + $0 * 2 + 1]) })
        i += count * 2
      }
      return lines
    }

    /// Returns the lowest and highest values the curve reaches between two times, for framing it.
    func range(from start: Double,
               to end: Double) -> (lo: Double, hi: Double)?
    {
      let points = polylines(from: start,
                             to: end,
                             timeScale: 1,
                             valueScale: 1,
                             tolerance: 0.05).flatMap(\.self)
      var values: [Double] = points.map(\.y)
      for knot in knots
      {
        values.append(knot.value)
        if let pre = knot.preValue { values.append(pre) }
      }
      guard let lo = values.min(), let hi = values.max() else { return nil }

      return (lo, hi)
    }
  }
}
