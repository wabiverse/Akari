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

/// The plain garments a new one is cut as.
public enum Garment: String, CaseIterable, Sendable
{
  case robe
  case skirt
  case cape
  case hood
  case sheet
}

/// What a garment is made of.
public enum Fabric: String, CaseIterable, Sendable
{
  case cotton
  case linen
  case wool
  case silk
  case leather
}

/// How finely a garment is cut.
public enum Weave: String, CaseIterable, Sendable
{
  case coarse
  case medium
  case fine
}

public extension Scene
{
  /// Turns a mesh into cloth that rests on some others. It drapes until it is kept or cancelled.
  @discardableResult
  func cloth(_ prim: Prim,
             on bodies: [Prim] = []) -> Drape
  {
    Connection.shared.call("cloth.start", [
      "path": prim.path,
      "colliders": bodies.map(\.path),
    ])
    return Drape()
  }

  /// Cuts a new garment around some prims and drapes it on them.
  @discardableResult
  func garment(_ shape: Garment,
               around bodies: [Prim],
               weave: Weave = .medium) -> Drape
  {
    Connection.shared.call("cloth.make", [
      "shape": shape.rawValue,
      "weave": weave.rawValue,
      "around": bodies.map(\.path),
    ])
    return Drape()
  }

  /// Hangs a garment on the character it is bound to, so that it swings while a game runs. Bones are laid out over what
  /// isn't pinned, and it swings freely once it is `ease` meters from its pins. Hanging it again lays them out anew.
  func hang(_ garment: Prim,
            columns: Int = 9,
            rows: Int = 12,
            ease: Double = 0.1)
  {
    Connection.shared.call("cloth.hang", [
      "path": garment.path,
      "columns": columns,
      "rows": rows,
      "ease": ease,
    ])
  }
}

/// The garment that drapes in the viewport. Lengths are in meters.
public final class Drape
{
  init()
  {}

  private var info: [String: Any]
  {
    Connection.shared.call("cloth.info") as? [String: Any] ?? [:]
  }

  /// Where the garment is on the stage.
  public var path: String
  {
    info["path"] as? String ?? ""
  }

  @discardableResult
  public func fabric(_ fabric: Fabric? = nil,
                     size: Double? = nil,
                     stretch: Double? = nil,
                     fold: Double? = nil,
                     damping: Double? = nil,
                     friction: Double? = nil,
                     shape: Double? = nil,
                     thickness: Double? = nil) -> Self
  {
    var arguments: [String: Any] = [:]
    arguments["preset"] = fabric?.rawValue
    arguments["size"] = size
    arguments["stretch"] = stretch
    arguments["fold"] = fold
    arguments["damping"] = damping
    arguments["friction"] = friction
    arguments["shape"] = shape
    arguments["thickness"] = thickness
    Connection.shared.call("cloth.set", arguments)
    return self
  }

  /// Sets what pulls it down, where 1 is as on earth, the wind in meters per second squared, and how much the wind
  /// comes and goes, from 0 to 1.
  @discardableResult
  public func air(gravity: Double? = nil,
                  wind: Double? = nil,
                  turn: Double? = nil,
                  gusts: Double? = nil) -> Self
  {
    var arguments: [String: Any] = [:]
    arguments["gravity"] = gravity
    arguments["wind"] = wind
    arguments["windTurn"] = turn
    arguments["gusts"] = gusts
    Connection.shared.call("cloth.set", arguments)
    return self
  }

  /// Keys what pulls and blows it on a frame, so that the wind can drop and pick up again through a shot.
  @discardableResult
  public func key(_ frame: Double,
                  gravity: Double? = nil,
                  wind: Double? = nil,
                  turn: Double? = nil,
                  gusts: Double? = nil) -> Self
  {
    var arguments: [String: Any] = ["frame": frame]
    arguments["gravity"] = gravity
    arguments["wind"] = wind
    arguments["windTurn"] = turn
    arguments["gusts"] = gusts
    Connection.shared.call("cloth.key", arguments)
    return self
  }

  /// Pins points where they are now.
  @discardableResult
  public func pin(_ points: [Int]) -> Self
  {
    Connection.shared.call("cloth.pin", ["points": points.map(Double.init)])
    return self
  }

  @discardableResult
  public func pinTop() -> Self
  {
    Connection.shared.call("cloth.pin", ["top": true])
    return self
  }

  @discardableResult
  public func unpin() -> Self
  {
    Connection.shared.call("cloth.unpin")
    return self
  }

  /// Rests it on more prims, which are meshes or the characters and groups that hold them.
  @discardableResult
  public func rest(on bodies: [Prim]) -> Self
  {
    Connection.shared.call("cloth.collide", ["add": bodies.map(\.path)])
    return self
  }

  /// Pulls the cloth nearest a place, then lets go.
  @discardableResult
  public func pull(at place: Vec3,
                   by way: Vec3,
                   over seconds: Double = 0.5,
                   hand: Double? = nil) -> Self
  {
    if let hand { Connection.shared.call("cloth.set", ["hand": hand]) }
    Connection.shared.call("cloth.pull", [
      "at": [place.x, place.y, place.z],
      "by": [way.x, way.y, way.z],
      "seconds": seconds,
    ])
    return self
  }

  /// Lets it hang for a while.
  @discardableResult
  public func drape(_ seconds: Double = 2) -> Self
  {
    Connection.shared.call("cloth.run", ["seconds": seconds])
    return self
  }

  /// Lets its pins go along with a prim that moves, such as the pole of a flag, while a shot is recorded.
  @discardableResult
  public func follow(_ carrier: Prim) -> Self
  {
    Connection.shared.call("cloth.follow", ["path": carrier.path])
    return self
  }

  /// Swings it through a shot and writes how it hangs on every frame.
  @discardableResult
  public func record(over frames: ClosedRange<Int>) -> Prim
  {
    let path = Connection.shared.call("cloth.record", ["frames": [
      Double(frames.lowerBound),
      Double(frames.upperBound),
    ]])
    return Prim.make(path: path as? String ?? "", type: "Mesh")
  }

  /// Writes it to the scene the way it hangs.
  @discardableResult
  public func keep() -> Prim
  {
    Prim.make(path: Connection.shared.call("cloth.keep") as? String ?? "", type: "Mesh")
  }

  /// Puts the mesh back how it was.
  public func cancel()
  {
    Connection.shared.call("cloth.stop")
  }
}
