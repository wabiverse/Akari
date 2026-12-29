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

/// The storm behind the default sky, whose strikes light its clouds and take over from its sun or moon while they last.
public struct Lightning: Equatable, Sendable
{
  /// Whether the sky has a storm at all.
  public var enabled = false
  /// How many strikes there are in a minute.
  public var rate: Float = 8
  /// How bright a strike is, where 1 is as bright as the moon.
  public var strength: Float = 4
  /// Turns the middle of the storm around the up axis, in radians. Zero is the bearing the sky's sun starts from.
  public var azimuth: Float = 0
  /// How far to either side of the middle the strikes land, in radians.
  public var spread: Float = .pi / 3

  public init()
  {}

  /// One moment of a strike.
  public struct Flash: Equatable, Sendable
  {
    /// Which strike it belongs to, which every random choice about it comes from.
    public var strike: Int
    /// How bright it is right now, from 0 to 1.
    public var level: Float
    /// Where it strikes, in radians around the up axis from the bearing the sky's sun starts from.
    public var azimuth: Float
    /// How high the cloud it comes from is, in radians above the horizon.
    public var elevation: Float
    /// Whether a bolt reaches for the ground, or the strike stays inside the cloud.
    public var isForked: Bool
    /// A number from 0 to 1 that shapes the bolt.
    public var seed: Float
  }

  /// How long after its first stroke a strike has gone dark, in seconds.
  public static let length = 1.1
  /// How fast one stroke dies away, in seconds.
  static let fade = 0.085
  /// The faintest a strike gets before it is over.
  static let faintest: Float = 0.02

  /// Returns the strike lighting the sky at a time, or nil between strikes. The same time always has the same strike,
  /// so a paused frame, a replay and a final render agree.
  public func flash(at seconds: Double) -> Flash?
  {
    guard
      enabled,
      rate > 0,
      strength > 0,
      seconds.isFinite
    else { return nil }

    // each strike has a stretch of time to itself, and lands somewhere inside it
    let stretch = max(60 / Double(rate), Self.length)
    let strike = Int((seconds / stretch).rounded(.down))
    let start = Double(strike) * stretch + (0.1 + 0.9 * Double(Self.chance(strike, 0))) * (stretch - Self.length)
    let since = seconds - start
    guard since >= 0, since < Self.length else { return nil }

    return flash(strike, after: since)
  }

  /// Returns a strike so many seconds after its first stroke, or nil once it is over.
  public func flash(_ strike: Int,
                    after since: Double) -> Flash?
  {
    // the first stroke is followed by up to three more down the same channel, which make it flicker
    var level: Float = 0
    var stroke = 0.0
    for i in 0 ..< 2 + Int(Self.chance(strike, 1) * 2.99)
    {
      let peak = i == 0 ? 1 : 0.35 + 0.6 * Self.chance(strike, 10 + i)
      if since >= stroke { level = max(level, peak * Float(exp(-(since - stroke) / Self.fade))) }
      stroke += 0.07 + 0.16 * Double(Self.chance(strike, 20 + i))
    }
    guard level > Self.faintest else { return nil }

    return Flash(strike: strike,
                 level: level,
                 azimuth: azimuth + (Self.chance(strike, 2) * 2 - 1) * spread,
                 elevation: Akari.Math.radians(20 + 22 * Self.chance(strike, 3)),
                 isForked: Self.chance(strike, 4) < 0.7,
                 seed: Self.chance(strike, 5))
  }

  /// Returns a number from 0 to 1 that is always the same for the same strike and choice.
  private static func chance(_ strike: Int,
                             _ choice: Int) -> Float
  {
    var h = UInt64(bitPattern: Int64(strike)) &* 0x9E37_79B9_7F4A_7C15 &+ UInt64(choice) &* 0xD1B5_4A32_D192_ED03
    h = (h ^ (h >> 30)) &* 0xBF58_476D_1CE4_E5B9
    h = (h ^ (h >> 27)) &* 0x94D0_49BB_1331_11EB
    h ^= h >> 31
    return Float(h >> 40) / Float(1 << 24)
  }
}
