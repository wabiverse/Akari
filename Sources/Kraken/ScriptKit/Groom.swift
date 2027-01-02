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

/// What a stroke does to hair.
public enum HairBrush: String, CaseIterable, Sendable
{
  case add
  case comb
  case grow
  case cut
  case smooth
  case puff
  case clump
  case twist
  case select
  case delete
}

/// Which hair to select in one go.
public enum HairPick: String, CaseIterable, Sendable
{
  case all
  case none
  case others
  /// The hair that isn't woven into a braid or gathered into a lock.
  case loose
}

public extension Scene
{
  /// Opens the hair of a mesh to groom it, or gets a mesh without any ready to grow some. `adding` grows another hair
  /// beside the one it has.
  @discardableResult
  func groom(_ prim: Prim,
             adding: Bool = false) -> Groom
  {
    Connection.shared.call("groom.start", [
      "path": prim.path,
      "adding": adding,
    ])
    return Groom()
  }
}

/// The hair that is groomed in the viewport. Lengths and places are in meters, in the world.
public final class Groom
{
  init()
  {}

  private var info: [String: Any]
  {
    Connection.shared.call("groom.info") as? [String: Any] ?? [:]
  }

  /// The prim that holds the hair, once some has grown.
  public var hair: Prim
  {
    Prim.make(path: info["hair"] as? String ?? "", type: "Xform")
  }

  /// How many guides the brushes work on.
  public var guides: Int
  {
    Int(info["guides"] as? Double ?? 0)
  }

  /// How many strands are drawn.
  public var strands: Int
  {
    Int(info["strands"] as? Double ?? 0)
  }

  /// How many guides are selected.
  public var selected: Int
  {
    Int(info["picked"] as? Double ?? 0)
  }

  /// How long the guides are on average.
  public var length: Double
  {
    info["length"] as? Double ?? 0
  }

  /// Sets how the strands between the guides look.
  @discardableResult
  public func look(strands: Double? = nil,
                   width: Double? = nil,
                   tip: Double? = nil,
                   clumping: Double? = nil,
                   lockSize: Double? = nil,
                   parting: Double? = nil,
                   frizz: Double? = nil,
                   curl: Double? = nil,
                   turns: Double? = nil,
                   unevenness: Double? = nil,
                   flyaways: Double? = nil,
                   hairline: Double? = nil,
                   variation: Double? = nil,
                   brightness: Double? = nil,
                   shine: Double? = nil,
                   roughness: Double? = nil,
                   roots: Vec3? = nil,
                   tips: Vec3? = nil) -> Self
  {
    var arguments: [String: Any] = [:]
    arguments["strands"] = strands
    arguments["width"] = width
    arguments["tip"] = tip
    arguments["clumping"] = clumping
    arguments["lockSize"] = lockSize
    arguments["parting"] = parting
    arguments["frizz"] = frizz
    arguments["curl"] = curl
    arguments["turns"] = turns
    arguments["unevenness"] = unevenness
    arguments["flyaways"] = flyaways
    arguments["hairline"] = hairline
    arguments["variation"] = variation
    arguments["brightness"] = brightness
    arguments["shine"] = shine
    arguments["roughness"] = roughness
    arguments["root"] = roots.map { [$0.x, $0.y, $0.z] }
    arguments["end"] = tips.map { [$0.x, $0.y, $0.z] }
    Connection.shared.call("groom.set", arguments)
    return self
  }

  /// Sets how the brushes work: the axes of the mesh they mirror across, how long and how far apart new hair grows, how
  /// much it falls, whether it matches the hair around it, and how many points each hair has.
  @discardableResult
  public func brushes(mirror: [Axis]? = nil,
                      length: Double? = nil,
                      spacing: Double? = nil,
                      fall: Double? = nil,
                      matching: Bool? = nil,
                      points: Int? = nil) -> Self
  {
    var arguments: [String: Any] = [:]
    arguments["mirror"] = mirror.map(switches)
    arguments["length"] = length
    arguments["spacing"] = spacing
    arguments["fall"] = fall
    arguments["matching"] = matching
    arguments["along"] = points.map(Double.init)
    Connection.shared.call("groom.set", arguments)
    return self
  }

  /// Drags a brush through some places. `inverted` does the opposite, as holding shift does.
  @discardableResult
  public func stroke(_ brush: HairBrush,
                     through places: [Vec3],
                     size: Double? = nil,
                     strength: Double? = nil,
                     inverted: Bool = false) -> Self
  {
    var arguments: [String: Any] = [
      "tool": brush.rawValue,
      "through": places.flatMap { [$0.x, $0.y, $0.z] },
      "inverts": inverted,
    ]
    arguments["size"] = size
    arguments["strength"] = strength
    Connection.shared.call("groom.stroke", arguments)
    return self
  }

  @discardableResult
  public func select(_ which: HairPick) -> Self
  {
    Connection.shared.call("groom.pick", ["which": which.rawValue])
    return self
  }

  /// Weaves the selected hair into a braid along a path, or gathers it into a lock when it has no crossings.
  @discardableResult
  public func braid(along path: [Vec3],
                    width: Double? = nil,
                    taper: Double? = nil,
                    crossings: Double? = nil,
                    looseness: Double? = nil,
                    looseEnd: Double? = nil) -> Self
  {
    var arguments: [String: Any] = ["through": path.flatMap { [$0.x, $0.y, $0.z] }]
    arguments["width"] = width
    arguments["taper"] = taper
    arguments["crossings"] = crossings
    arguments["looseness"] = looseness
    arguments["tail"] = looseEnd
    Connection.shared.call("groom.braid", arguments)
    return self
  }

  /// Grows hair along the strips that other meshes are made of, hides those meshes, and moves the hair with their bones.
  /// Strips shorter than `shortest` are left out.
  @discardableResult
  public func grow(alongStrips meshes: [Prim],
                   shortest: Double? = nil) -> Self
  {
    var arguments: [String: Any] = ["meshes": meshes.map(\.path)]
    arguments["shortest"] = shortest
    Connection.shared.call("groom.strips", arguments)
    return self
  }

  /// Lets the selected hair hang loose again.
  @discardableResult
  public func unbraid() -> Self
  {
    Connection.shared.call("groom.unbraid")
    return self
  }

  /// Keeps the hair out of more meshes, and lets its lengths move with the bones of others.
  @discardableResult
  public func rest(on bodies: [Prim]? = nil,
                   movingWith follows: [Prim]? = nil) -> Self
  {
    var arguments: [String: Any] = [:]
    arguments["on"] = bodies?.map(\.path)
    arguments["follow"] = follows?.map(\.path)
    Connection.shared.call("groom.rest", arguments)
    return self
  }

  /// Stops grooming. The hair stays in the scene.
  public func done()
  {
    Connection.shared.call("groom.stop")
  }
}
