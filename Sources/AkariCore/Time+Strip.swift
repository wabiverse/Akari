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

public extension Akari.Time
{
  /// One use of a clip in a sequence, which maps sequence time onto the time of the clip.
  struct Strip: Equatable, Identifiable, Sendable
  {
    public enum Blend: String, CaseIterable, Sendable
    {
      /// The strip lies over what is below it.
      case over

      /// The strip adds its change since its first pose to what is below it.
      case add
    }

    /// The retime inside a strip, from its own time to its loops, both running from 0 to 1.
    public struct Warp: Equatable, Sendable
    {
      public var knots: [Knot]
      public var isSmooth: Bool

      public init(knots: [Knot],
                  isSmooth: Bool = true)
      {
        self.knots = knots
        self.isSmooth = isSmooth
      }

      public var topology: Topology
      {
        isSmooth ? .smooth(knots) : .linear(knots)
      }
    }

    public var name: String

    /// The strips of a higher track lie over the lower ones.
    public var track = 0

    /// The sequence time that the strip covers.
    public var span: Interval

    /// The clip time at the start of each loop.
    public var clipStart: Double

    /// The clip time at the end of each loop. an end before the start plays the clip backward.
    public var clipEnd: Double

    /// How many times the clip plays inside the strip.
    public var loops = 1.0

    /// How far into its loops the strip starts, so 0.5 starts halfway through the clip.
    public var loopOffset = 0.0

    /// The retime of the strip, or nil when it runs evenly.
    public var warp: Warp?

    /// The sequence time where the strip has faded in, or nil to crossfade over an overlap.
    public var fadeInEnd: Double?

    /// The sequence time where the strip starts to fade out, or nil when it does not.
    public var fadeOutStart: Double?

    public var blend = Blend.over

    /// Whether each loop goes on from where the last one left the character.
    public var carriesMotion = false

    public init(name: String,
                track: Int = 0,
                span: Interval,
                clipStart: Double,
                clipEnd: Double)
    {
      self.name = name
      self.track = track
      self.span = span
      self.clipStart = clipStart
      self.clipEnd = clipEnd
    }

    public var id: String
    {
      name
    }

    /// The loops that the strip plays, where 1 to 2 is the second time through the clip.
    public var played: Interval
    {
      Interval(start: loopOffset,
               end: loopOffset + max(loops, tolerance))
    }

    /// The map from sequence time to loops, where 1.5 is halfway through the second loop.
    public var sequenceToLoops: Topology
    {
      guard let warp, warp.knots.count > 1
      else
      {
        return .affine(Affine(from: span,
                              toStart: played.start,
                              end: played.end),
                       over: span)
      }

      let sequenceToStrip = Topology.affine(Affine(from: span,
                                                   toStart: 0,
                                                   end: 1),
                                            over: span)

      let warpToLoops = Topology.affine(Affine(offset: played.start,
                                               scale: played.duration),
                                        over: Interval(start: 0, end: 1))

      return sequenceToStrip.joined(to: warp.topology).joined(to: warpToLoops)
    }

    /// The map from loops to clip time, with a piece for every loop.
    public var loopsToClip: Topology
    {
      Topology((Self.whole(played.start, .down) ..< Self.whole(played.end, .up)).map
      { loop in
        let whole = Interval(start: Double(loop),
                             end: Double(loop + 1))

        return Mapping(input: whole,
                       transform: Affine(from: whole,
                                         toStart: clipStart,
                                         end: clipEnd))
      })
    }

    /// The map from sequence time to clip time.
    public var sequenceToClip: Topology
    {
      sequenceToLoops.joined(to: loopsToClip)
    }

    /// Returns the loop and the clip time that show at a sequence time. a time on the end shows the last moment.
    public func place(at time: Double) -> (loop: Int, time: Double)?
    {
      let toClip = loopsToClip

      guard let loops = sequenceToLoops.project(span.clamped(time)).time,
            let bounds = toClip.input,
            let clipTime = toClip.project(bounds.clamped(loops)).time
      else { return nil }

      return (loop(at: loops), clipTime)
    }

    /// Returns the loop that a place in the loops is in. the very end belongs to the last loop.
    func loop(at place: Double) -> Int
    {
      min(Self.whole(place, .down), Self.whole(played.end, .up) - 1)
    }

    /// Rounds a place in the loops, where a place on the edge of a loop stays there.
    static func whole(_ place: Double,
                      _ rule: FloatingPointRoundingRule) -> Int
    {
      let nearest = place.rounded()
      return Int(isSame(place, nearest) ? nearest : place.rounded(rule))
    }
  }
}
