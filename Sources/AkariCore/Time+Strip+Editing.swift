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

public extension Akari.Time.Strip
{
  /// The shortest that an edit can make a strip.
  static let shortest = 1.0

  /// How many clip times pass for each sequence time, on average.
  var speed: Double
  {
    guard span.duration > 0
    else { return 0 }

    return loops * abs(clipEnd - clipStart) / span.duration
  }

  /// Returns the strip with its span and its fades moved.
  func moved(by delta: Double) -> Self
  {
    mapped(by: Akari.Time.Affine(offset: delta))
  }

  /// Returns the strip stretched over another span, which plays the same poses at another speed.
  func stretched(to span: Akari.Time.Interval) -> Self
  {
    mapped(by: Akari.Time.Affine(from: self.span,
                                 toStart: span.start,
                                 end: max(span.end, span.start + Self.shortest)))
  }

  /// Returns the strip cut or grown to another span at the speed it has. growing it plays more loops.
  func trimmed(to span: Akari.Time.Interval) -> Self
  {
    let span = Akari.Time.Interval(start: span.start,
                                   end: max(span.end, span.start + Self.shortest))

    // a retime has no speed of its own past its ends, so it can only be cut there
    guard warp == nil
    else { return cut(to: span) }

    let toLoops = Akari.Time.Affine(from: self.span,
                                    toStart: played.start,
                                    end: played.end)
    var strip = self
    strip.span = span
    strip.loopOffset = toLoops.applied(to: span.start)
    strip.loops = span.duration * toLoops.scale
    strip.keepFadesInside()
    return strip
  }

  /// Returns the two strips that a cut at `time` makes, or nil when a part would be too short.
  func split(at time: Double,
             naming name: String) -> (Self, Self)?
  {
    guard time - span.start >= Self.shortest,
          span.end - time >= Self.shortest
    else { return nil }

    var first = trimmed(to: Akari.Time.Interval(start: span.start, end: time))
    var second = trimmed(to: Akari.Time.Interval(start: time, end: span.end))
    first.fadeOutStart = fadeOutStart.flatMap { $0 < time ? $0 : nil }
    second.fadeInEnd = fadeInEnd.flatMap { $0 > time ? $0 : nil }
    second.name = name
    return (first, second)
  }

  /// Returns the strip playing the other way around.
  func reversed() -> Self
  {
    var strip = self
    swap(&strip.clipStart, &strip.clipEnd)

    // the last pose comes first, which can be partway through a loop
    let end = played.end
    strip.loopOffset = end.rounded(.up) - end
    strip.warp?.knots = (warp?.knots ?? []).reversed().map
    { knot in
      Akari.Time.Knot(input: 1 - knot.input,
                      output: 1 - knot.output)
    }
    return strip
  }

  private func mapped(by transform: Akari.Time.Affine) -> Self
  {
    var strip = self
    strip.span = transform.applied(to: span)
    strip.fadeInEnd = fadeInEnd.map { transform.applied(to: $0) }
    strip.fadeOutStart = fadeOutStart.map { transform.applied(to: $0) }
    return strip
  }

  /// Returns the part of a retimed strip that lies inside a span.
  private func cut(to span: Akari.Time.Interval) -> Self
  {
    guard let warp, let kept = self.span.intersection(span)
    else { return self }

    let toStrip = Akari.Time.Affine(from: self.span,
                                    toStart: 0,
                                    end: 1)
    let window = toStrip.applied(to: kept)
    let topology = warp.topology
    let inner = warp.knots.filter { $0.input > window.start && $0.input < window.end }
    let ends = [window.start, window.end].compactMap
    { input in
      topology.project(input).time.map { Akari.Time.Knot(input: input, output: $0) }
    }

    var strip = self
    strip.span = kept
    strip.warp?.knots = (ends + inner).sorted { $0.input < $1.input }.map
    { knot in
      Akari.Time.Knot(input: (knot.input - window.start) / window.duration,
                      output: knot.output)
    }
    strip.keepFadesInside()
    return strip
  }

  private mutating func keepFadesInside()
  {
    fadeInEnd = fadeInEnd.map(span.clamped)
    fadeOutStart = fadeOutStart.map(span.clamped)
  }
}
