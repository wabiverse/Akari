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

/// A sound on the stage. It plays with the timeline, and is heard from where it stands as the camera moves.
public final class Sound: Prim
{
  /// When a sound plays, and what makes it stop.
  public enum Plays: String, Sendable, CaseIterable
  {
    /// Once, from its start to the end of the file.
    case once = "onceFromStart"
    /// Once, cut off at its end.
    case onceUntilEnd = "onceFromStartToEnd"
    /// Round and round from its start.
    case looped = "loopFromStart"
    /// Round and round from its start, until its end.
    case loopedUntilEnd = "loopFromStartToEnd"
    /// Round and round for the whole scene, whatever its start is.
    case always = "loopFromStage"
  }

  /// The sound file, as a full path or one from the script's folder. Empty for none.
  public var file: String
  {
    get { panel["soundFile"] as? String ?? "" }
    set { setPanel("soundFile", newValue.isEmpty ? "" : Scene.resolve(newValue)) }
  }

  /// Whether it is heard from where it stands. Turn it off for music and narration, which play the same everywhere.
  public var isSpatial: Bool
  {
    get { panel["soundSpatial"] as? Bool ?? true }
    set { setPanel("soundSpatial", newValue) }
  }

  public var plays: Plays
  {
    get { Plays(rawValue: panel["soundPlays"] as? String ?? "") ?? .once }
    set { setPanel("soundPlays", newValue.rawValue) }
  }

  /// The frame it starts on.
  public var start: Double
  {
    get { number("startTime") }
    set { setPanel("soundStart", newValue) }
  }

  /// The frame it is cut off at, for the ways of playing that have an end.
  public var end: Double
  {
    get { number("endTime") }
    set { setPanel("soundEnd", newValue) }
  }

  /// How many seconds of the start of the file are left out.
  public var skip: Double
  {
    get { number("mediaOffset") }
    set { setPanel("soundSkip", newValue) }
  }

  /// How loud it is, where 1 is as it was recorded.
  public var gain: Double
  {
    get { number("gain") }
    set { self["gain"] = .number(newValue) }
  }

  /// How close the camera hears it at its full loudness, in meters. Past that it gets half as loud each time the
  /// distance doubles.
  public var reach: Double
  {
    get { self["akari:audio:reach"].number ?? 1 }
    set { self["akari:audio:reach"] = .number(newValue) }
  }
}
