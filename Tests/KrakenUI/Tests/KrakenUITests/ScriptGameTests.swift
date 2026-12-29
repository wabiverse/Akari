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
import Testing

/// plays a scene whose game is the swift script beside it, and measures what the script does to it
@Suite(.serialized)
struct ScriptGameTests
{
  private func play(_ body: (KrakenApp) throws -> Void) throws
  {
    let app = try KrakenApp(scene: "ScriptGame")
    defer { app.quit() }

    try app.call("game.play")

    // the script is compiled first, which takes a while in a new home
    let isPlaying = try app.until(60) { try app.call("game.state") as? String == "playing" }
    try #require(isPlaying, "the script starts the game")
    try body(app)
  }

  private func place(_ app: KrakenApp,
                     _ name: String) throws -> SIMD3<Double>
  {
    let numbers = try app.info("game.entity", ["path": "/World/" + name])["position"] as? [NSNumber] ?? []
    guard numbers.count == 3 else { throw Failure("the game gives no position for \(name)") }

    return SIMD3(numbers[0].doubleValue, numbers[1].doubleValue, numbers[2].doubleValue)
  }

  /// how far each of them gets in a second
  private func speeds(_ app: KrakenApp,
                      of names: [String],
                      over seconds: Double = 3) throws -> [SIMD3<Double>]
  {
    let before = try names.map { try place(app, $0) }
    let start = Date()
    app.pause(seconds)
    let after = try names.map { try place(app, $0) }
    let passed = Date().timeIntervalSince(start)
    return zip(before, after).map { ($1 - $0) / passed }
  }

  @Test
  func aBehaviorSlidesAtTheSpeedItAsksFor() throws
  {
    try play
    { app in
      let names = [
        "Slider",
        "Solid",
      ]
      for (name, speed) in try zip(names, speeds(app, of: names))
      {
        #expect(abs(speed.x - 2) < 0.2, "\(name) slides \(speed.x) meters a second and was told 2")
        #expect(abs(speed.y) + abs(speed.z) < 0.01, "and in no other direction")
      }
    }
  }

  @Test
  func turningAWalkerNeverSlowsIt() throws
  {
    try play
    { app in
      _ = try app.until { try abs(place(app, "Turned").y - 0.9) < 0.1 }
      let both = try speeds(app, of: [
        "Plain",
        "Turned",
      ])
      #expect(abs(both[0].z + 2) < 0.2, "a walker goes \(-both[0].z) meters a second and was told 2")
      #expect(abs(both[1].z + 2) < 0.2, "one that is turned every frame goes \(-both[1].z) and was told 2")
    }
  }

  @Test
  func whatIsTakenAwayComesBackToItsPlace() throws
  {
    try play
    { app in
      #expect(try app.until { try place(app, "Away").y < -10 }, "it is taken away")
      #expect(try app.until(8) { try place(app, "Away").y > 0 }, "it comes back")
      app.pause(1)
      let now = try place(app, "Away")
      #expect(abs(now.x - 6) < 0.05 && abs(now.z) < 0.05, "it stands at \(now) and stood at 6, 1, 0")
      #expect(now.y > 0.5 && now.y < 1.1, "on the ground, at a height of \(now.y)")
    }
  }

  @Test
  func aPlayingGameShowsNoOutline() throws
  {
    try play
    { app in
      #expect(try app.until { try place(app, "Away").y < -10 }, "it is taken away")
      #expect(try app.until(8) { try place(app, "Away").y > 0 }, "it comes back")
      app.pause(1)

      // nothing moves in a paused game, so only an outline changes the picture
      try app.call("game.pause")

      func change(selecting paths: [String]) throws -> Double
      {
        try app.call("select", ["paths": []])
        try app.call("camera", [
          "pitch": 0,
          "yaw": 0,
          "distance": 6,
          "focus": [6, 1, 0],
        ])
        app.pause(1.5)

        let middle = try app.pictured("/World/Away/Body")
        let before = try app.picture()
        try app.call("select", ["paths": paths])
        app.pause(1)
        return try app.picture().difference(from: before,
                                            around: middle,
                                            radius: 90)
      }

      let playing = try change(selecting: ["/World/Away"])
      try app.call("game.stop")
      app.pause(1)
      let stopped = try change(selecting: ["/World/Away"])

      #expect(playing < 0.003, "selecting changes the game's picture by \(playing)")
      #expect(stopped > 0.01, "the outline is back once the game stops, by \(stopped)")
    }
  }

  @Test
  func turningGoesOnPastNinetyDegrees() throws
  {
    try play
    { app in
      func angle() throws -> Double
      {
        let turn = try app.info("game.entity", ["path": "/World/Wheel"])["rotation"] as? [NSNumber] ?? []
        guard turn.count == 3 else { throw Failure("the game gives no rotation for the wheel") }

        // angles past 90 degrees around y read back as half turns around x and z
        return abs(turn[0].doubleValue) > 90 ? 180 - turn[1].doubleValue : turn[1].doubleValue
      }

      var last = try angle()
      var total = 0.0
      let start = Date()
      while Date().timeIntervalSince(start) < 5
      {
        app.pause(0.05)
        let now = try angle()
        total += (now - last).remainder(dividingBy: 360)
        last = now
      }
      let speed = total / Date().timeIntervalSince(start)
      #expect(abs(speed - 90) < 9, "it turns \(speed) degrees a second and was told 90")
    }
  }
}
