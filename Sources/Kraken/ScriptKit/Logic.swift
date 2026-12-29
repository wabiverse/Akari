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

/// What a game graph turns into. Each graph is one of these on the prim it belongs to, with a method for every event.
open class Logic
{
  /// The prim the graph is on.
  public let entity: Entity

  private static let isZUp = scene.up == .z
  private var waiting: [(time: Double, work: (Frame) -> Void)] = []

  public init(_ path: String)
  {
    entity = game[path]
  }

  /// Runs once, before the first update.
  open func start(_: Frame) {}

  /// Runs every frame the game plays.
  open func update(_: Frame) {}

  /// Runs some work at a time in the game.
  public func later(_ time: Double,
                    _ work: @escaping (Frame) -> Void)
  {
    waiting.append((time, work))
  }

  /// Finds something in the scene by its path, which is the prim the graph is on when there is none.
  public func found(_ path: String) -> Entity
  {
    path.isEmpty ? entity : game[path]
  }

  /// tells whether two things touch, or whether one touches anything at all when both are the same
  public func touching(_ entity: Entity,
                       _ other: Entity) -> Bool
  {
    entity == other ? !entity.touching.isEmpty : entity.touches(other)
  }

  /// Which way the player steers along the ground, from WASD or the left stick.
  public func steering(_ frame: Frame) -> Vec3
  {
    let stick = frame.pad?.left ?? .zero
    let x = (frame.isHeld(.d) ? 1.0 : 0) - (frame.isHeld(.a) ? 1.0 : 0) + stick.x
    let ahead = (frame.isHeld(.w) ? 1.0 : 0) - (frame.isHeld(.s) ? 1.0 : 0) + stick.y
    let way = Self.isZUp ? Vec3(x, ahead, 0) : Vec3(x, 0, -ahead)
    return way.length > 1 ? way.normalized : way
  }

  /// Shows a bar in the corner of the screen, or changes the one with the same label.
  public func show(bar label: String,
                   _ value: Double,
                   _ color: Vec3)
  {
    let meter = HUD.Meter(label, value, color: color)
    if let i = game.hud.meters.firstIndex(where: { $0.label == label }) { game.hud.meters[i] = meter }
    else { game.hud.meters.append(meter) }
  }

  /// tints the edges of the screen, which then clears by itself
  public func flash(_ color: Vec3,
                    _ amount: Double)
  {
    game.hud.flashColor = color
    game.hud.flash = amount
    Self.fadeSpeed = amount / Self.flashSeconds
  }

  /// how long a flash takes to clear
  private static let flashSeconds = 0.5

  /// how much of the flash clears each second, which is zero when no graph has flashed the screen
  private static var fadeSpeed = 0.0

  private static func fadeFlash(_ frame: Frame)
  {
    guard fadeSpeed > 0 else { return }

    game.hud.flash = max(game.hud.flash - fadeSpeed * frame.delta, 0)
    if game.hud.flash == 0 { fadeSpeed = 0 }
  }

  /// something that keeps going at a speed for each second
  private typealias Motion = (entity: Entity, speed: Vec3)

  private static var moves: [String: Motion] = [:]
  private static var turns: [String: Motion] = [:]

  /// keeps something moving at a speed until it is given another one, where zero stops it
  public func keepMoving(_ entity: Entity,
                         at speed: Vec3)
  {
    Self.moves[entity.path] = speed == .zero ? nil : (entity, speed)
  }

  /// keeps something turning by degrees each second until it is given another speed, where zero stops it
  public func keepTurning(_ entity: Entity,
                          at speed: Vec3)
  {
    Self.turns[entity.path] = speed == .zero ? nil : (entity, speed)
  }

  /// something on its way to a place, at a speed for each second
  private typealias Walk = (entity: Entity, place: Vec3, speed: Double)

  /// the walks that go on until they get there, and the ones asked for on this frame alone
  private static var walks: [String: Walk] = [:]
  private static var strides: [String: Walk] = [:]

  /// the characters that walked on the last frame, whose keys are held off until they stop
  private static var walkers: Set<String> = []

  /// walks something toward a place for one frame
  public func walk(_ entity: Entity,
                   to place: Vec3,
                   at speed: Double)
  {
    Self.strides[entity.path] = (entity, place, speed)
  }

  /// walks something to a place, however long it takes to get there
  public func keepWalking(_ entity: Entity,
                          to place: Vec3,
                          at speed: Double)
  {
    Self.walks[entity.path] = (entity, place, speed)
  }

  private static func carryOn(_ frame: Frame)
  {
    for (entity, speed) in moves.values
    {
      entity.move(by: speed * frame.delta)
    }

    for (entity, speed) in turns.values
    {
      entity.turn(by: speed * frame.delta)
    }

    stride(frame)
  }

  private static func stride(_ frame: Frame)
  {
    let now = walks.merging(strides) { _, stride in stride }
    strides = [:]

    var walking: Set<String> = []
    for (path, walk) in now
    {
      let isCharacter = game.behaviors[path] == "AkariPlayer"
      if advance(walk, isCharacter, frame.delta) { walking.insert(path) } else { walks[path] = nil }
    }

    for path in walkers.subtracting(walking) where game.behaviors[path] == "AkariPlayer"
    {
      game[path].drive(along: nil)
    }
    walkers = walking
  }

  /// takes something one step of its way along the ground, and tells whether it still has some way to go
  private static func advance(_ walk: Walk,
                              _ isCharacter: Bool,
                              _ delta: Double) -> Bool
  {
    var way = walk.place - walk.entity.position
    if isZUp { way.z = 0 } else { way.y = 0 }
    let step = walk.speed * delta

    // a character takes a moment to stop, so it counts as there from a hand's width away
    let near = isCharacter ? 0.1 / scene.metersPerUnit : 0
    guard way.length > max(step, near)
    else
    {
      if !isCharacter { walk.entity.move(by: way) }
      return false
    }

    if isCharacter { walk.entity.drive(along: way.normalized, at: walk.speed) }
    else { walk.entity.move(by: way.normalized * step) }
    return true
  }

  private func step(_ frame: Frame,
                    isFirst: Bool)
  {
    if isFirst { start(frame) }
    update(frame)

    let due = waiting.filter { $0.time <= frame.time }
    waiting.removeAll { $0.time <= frame.time }
    due.forEach { $0.work(frame) }
  }

  /// Plays the stage with every graph on it, until the game stops.
  public static func run(_ graphs: [Logic])
  {
    var isFirst = true
    game.run
    { frame in
      fadeFlash(frame)
      graphs.forEach { $0.step(frame, isFirst: isFirst) }
      carryOn(frame)
      isFirst = false
    }
  }
}
