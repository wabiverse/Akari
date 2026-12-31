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

extension Akari.LabFXEngine
{
  /// The storm as it stands this frame.
  struct Storm
  {
    /// The strike in the sky right now, with the way to it in world space and what a surface facing it takes from it.
    struct Strike: Equatable
    {
      var flash: Lightning.Flash
      var direction: SIMD3<Float>
      var irradiance: SIMD3<Float>
    }

    var strike: Strike?
    /// The running game's part in the storm.
    let game: Game

    init(game: Game)
    {
      self.game = game
    }

    /// What a running game tells the storm. The game runs on the main thread and the frame is drawn off it.
    final class Game: @unchecked Sendable
    {
      private let lock = NSLock()
      private var clock: Double?
      private var called: Call?

      /// A strike the game asked for, and the second it lands on.
      struct Call
      {
        var strike: Int
        var start: Double
        var azimuth: Float?
      }

      /// The seconds the game has played, which the storm keeps to instead of the timeline, and the strike it asked for
      /// last.
      var state: (seconds: Double?, called: Call?)
      {
        lock.withLock { (seconds: clock, called: called) }
      }

      /// Whether a game is running in the viewport.
      var isRunning: Bool
      {
        lock.withLock { clock != nil }
      }

      /// Whether an area the game just showed or hid, or the detail for a view it just cut to, is still being built. A
      /// game asks for its first areas a frame or two after it starts, so the world only counts as whole once it has
      /// stayed so for a few frames.
      var isStreaming: Bool
      {
        lock.withLock { wholeFrames < Self.steadyFrames }
      }

      /// Whether the game has just started and its first places are not whole yet.
      var isOpening: Bool
      {
        lock.withLock { opens }
      }

      private static let steadyFrames = 6
      private var opens = false
      private var streams = false
      private var wholeFrames = 0

      /// Notes whether the areas asked for so far are still being built.
      func stream(_ isBuilding: Bool)
      {
        lock.withLock
        {
          streams = isBuilding
          if isBuilding { wholeFrames = 0 }
        }
      }

      /// Counts a drawn frame, which is whole when its geometry was chosen for the view it shows.
      func drew(isWhole: Bool)
      {
        lock.withLock
        {
          wholeFrames = isWhole && !streams ? wholeFrames + 1 : 0
          if wholeFrames >= Self.steadyFrames { opens = false }
        }
      }

      func run(to seconds: Double?)
      {
        lock.withLock
        {
          if clock == nil
          {
            wholeFrames = 0
            opens = true
          }
          clock = seconds
          guard seconds == nil else { return }

          called = nil
          streams = false
          opens = false
        }
      }

      func strike(at azimuth: Float?)
      {
        lock.withLock
        {
          guard let clock else { return }

          called = Call(strike: (called?.strike ?? 1 << 20) + 1,
                        start: clock,
                        azimuth: azimuth)
        }
      }
    }
  }

  /// The color of a strike, a blue white far hotter than the sun.
  private static let strikeColor = SIMD3<Float>(0.76, 0.84, 1)
  /// The share of a strike's light that comes down from the clouds it lights up from the inside.
  private static let cloudShare: Float = 0.5

  /// Whether an area that a running game showed or hid, or the detail for a view it cut to, is still being built behind
  /// the one that is drawn.
  public var isStreaming: Bool
  {
    storm.game.isStreaming
  }

  /// Moves the storm along with the game that is running, or hands it back to the timeline when it ends.
  public func setGameSeconds(_ seconds: Double?)
  {
    storm.game.run(to: seconds)
  }

  /// Lets a strike go now in the game that is running. It lands at an azimuth in radians, or anywhere in the storm.
  public func strike(at azimuth: Float?)
  {
    storm.game.strike(at: azimuth)
  }

  /// Finds this frame's strike. It lights the clouds from the inside and they light the ground, so the sun or the moon
  /// keeps its own light and its shadows through it.
  func updateStorm(_ light: LightSettings)
  {
    storm.strike = strike(light)
  }

  private func strike(_ light: LightSettings) -> Storm.Strike?
  {
    guard atmosphere.planet == nil, let flash = flash(light.lightning) else { return nil }

    let level = LightSettings.turn(Akari.Math.normalize(SIMD3(0.4, 0, -0.5)),
                                   by: flash.azimuth,
                                   around: SIMD3(0, 1, 0))
    let way = level * cos(flash.elevation) + SIMD3(0, sin(flash.elevation), 0)
    let peak = Self.strikeColor * Self.skyMoonIrradiance.z * light.moonStrength * light.lightning.strength
    return Storm.Strike(flash: flash,
                        direction: stageIsZUp ? SIMD3(way.x, -way.z, way.y) : way,
                        irradiance: peak * flash.level)
  }

  private func flash(_ lightning: Lightning) -> Lightning.Flash?
  {
    // a strike a game asks for lands whether or not the sky has a storm of its own
    let game = storm.game.state
    if
      let called = game.called,
      let seconds = game.seconds,
      seconds - called.start < Lightning.length,
      var flash = lightning.flash(called.strike, after: seconds - called.start)
    {
      if let azimuth = called.azimuth { flash.azimuth = azimuth }
      return flash
    }
    return lightning.flash(at: game.seconds ?? usdVolume?.seconds ?? 0)
  }

  /// Hands the sky its strike to draw, and the ground the light of the clouds that the strike lights up.
  func applyLightning()
  {
    guard let strike = storm.strike
    else
    {
      setVector(.lightning, .zero)
      setVector(.lightningSky, .zero)
      return
    }

    setVector(.lightning, SIMD4(strike.irradiance, strike.flash.isForked ? 2 : 1))
    setVector(.lightningDirection, SIMD4(strike.direction, strike.flash.seed))
    setVector(.lightningSky, SIMD4(strike.irradiance * Self.cloudShare / .pi, 1))
  }
}
