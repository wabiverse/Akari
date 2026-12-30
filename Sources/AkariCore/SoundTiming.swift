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

public extension Akari
{
  /// When a sound starts and stops along a stage's timeline, as USD's SpatialAudio prims say it.
  struct SoundTiming: Equatable, Sendable
  {
    public enum Mode: String, CaseIterable, CustomStringConvertible, Sendable
    {
      /// It plays once and to its end.
      case onceFromStart
      /// It plays once and is cut off at the end time.
      case onceFromStartToEnd
      /// It goes round from the start time until the stage ends.
      case loopFromStart
      /// It goes round between the start time and the end time.
      case loopFromStartToEnd
      /// It goes round for as long as the stage plays.
      case loopFromStage

      public var description: String
      {
        switch self
        {
          case .onceFromStart: "Once"
          case .onceFromStartToEnd: "Once, Until the End"
          case .loopFromStart: "Looped"
          case .loopFromStartToEnd: "Looped, Until the End"
          case .loopFromStage: "Always Looped"
        }
      }

      public var loops: Bool
      {
        switch self
        {
          case .onceFromStart,
               .onceFromStartToEnd: false
          case .loopFromStart,
               .loopFromStartToEnd,
               .loopFromStage: true
        }
      }
    }

    public var mode = Mode.onceFromStart
    /// The time codes it plays between.
    public var start = 0.0
    public var end = 0.0
    /// How far into the file it starts, in seconds. A sound that goes round only skips this much the first time.
    public var mediaOffset = 0.0

    public init()
    {}

    /// What a player does from one moment on, in seconds of the file.
    public struct Cue: Equatable, Sendable
    {
      /// How long it stays silent first.
      public var wait = 0.0
      /// Where in the file it starts.
      public var place = 0.0
      /// How long it plays from there, or nil when it plays on until it is stopped.
      public var length: Double?
    }

    /// The time codes it can be heard between.
    public func span(in stage: ClosedRange<Double>) -> (first: Double, last: Double)
    {
      switch mode
      {
        case .onceFromStart: (start, .infinity)
        case .onceFromStartToEnd,
             .loopFromStartToEnd: (min(start, end), max(start, end))
        case .loopFromStart: (start, stage.upperBound + 1)
        case .loopFromStage: (stage.lowerBound, stage.upperBound + 1)
      }
    }

    /// Returns what to play from `time` on, or nil when nothing is left to hear. `seconds` is how long the file is.
    public func cue(at time: Double,
                    in stage: ClosedRange<Double>,
                    timeCodesPerSecond: Double,
                    seconds: Double) -> Cue?
    {
      let (first, last) = span(in: stage)
      guard time < last, seconds > 0, timeCodesPerSecond > 0 else { return nil }

      let passed = (time - first) / timeCodesPerSecond
      var place = max(mediaOffset, 0) + max(passed, 0)
      if place >= seconds
      {
        guard mode.loops else { return nil }

        place = (place - seconds).truncatingRemainder(dividingBy: seconds)
      }

      let left = (last - max(time, first)) / timeCodesPerSecond
      return Cue(wait: max(-passed, 0),
                 place: place,
                 length: left.isFinite ? left : nil)
    }
  }

  /// How a sound gets quieter with distance.
  enum SoundFalloff
  {
    /// How close the camera hears a sound at its full loudness when nothing says otherwise, in meters.
    public static let reach = 1.0

    /// Returns the share of its loudness that is left at a distance. It is halved with every doubling past `reach`, as
    /// in open air.
    public static func gain(at distance: Float,
                            reach: Float) -> Float
    {
      let reach = max(reach, 0.001)
      return reach / max(distance, reach)
    }
  }
}
