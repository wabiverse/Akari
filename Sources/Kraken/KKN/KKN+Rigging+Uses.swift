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
import CxxStdlib
import Foundation
import HdAkari
import HydraKit

extension Kraken.Rigging
{
  /// What a bone does in a game besides moving the skin.
  struct Use: Equatable
  {
    /// Whether scripts can ask where the bone is, to hold a weapon there or to follow it.
    var isSocket = false
    /// How far from the bone swinging cloth is held, in the skeleton's units.
    var shield: Double?
    /// Whether cloth that hangs around the bone hangs around the one on the other side of the body too, as a robe does
    /// around both legs, so neither can slip out of it.
    var closesGap = false
    /// The part of the body around the bone that can be struck.
    var hit: HitShape?

    static let none = Use()
  }

  /// A capsule from a bone to one further along that a blow can land on, in the skeleton's units.
  struct HitShape: Equatable
  {
    var end: String
    var radius: Double
    /// How far it runs on past the end bone.
    var past = 0.0
  }

  private static let socketsName = "akari:game:sockets"
  private static let hitPrefix = "akari:game:hitbox:"
  private static let shieldsName = "akari:kawaii:colliders"
  private static let radiiName = "akari:kawaii:radii"
  private static let spansName = "akari:kawaii:spans"

  // MARK: reading

  /// Returns what every bone that has a use is for, by the bone's own name.
  nonisolated static func uses(_ skeleton: UsdPrim,
                               names: [String]) -> [String: Use]
  {
    var uses: [String: Use] = [:]
    for socket in Kraken.Posing.strings(skeleton, socketsName)
    {
      uses[label(socket), default: .none].isSocket = true
    }

    let radii = numbers(skeleton, radiiName)
    for (bone, radius) in zip(Kraken.Posing.strings(skeleton, shieldsName), radii)
    {
      uses[label(bone), default: .none].shield = radius
    }
    for bone in Kraken.Posing.strings(skeleton, spansName)
    {
      uses[label(bone), default: .none].closesGap = true
    }

    for (bone, end) in reaches(names)
    {
      let box = numbers(skeleton, hitPrefix + bone + ":" + end)
      guard box.count == 2, uses[bone]?.hit == nil else { continue }

      uses[bone, default: .none].hit = HitShape(end: end,
                                                radius: box[1],
                                                past: box[0])
    }
    return uses
  }

  /// The bones a hit shape can run to from this one, nearest first. Without a bone below it there are none.
  nonisolated static func ends(from bone: String,
                               names: [String]) -> [String]
  {
    reaches(names).filter { $0.bone == bone }.map(\.end)
  }

  /// Every bone with each one a few joints below it.
  private nonisolated static func reaches(_ names: [String]) -> [(bone: String, end: String)]
  {
    let furthest = 3
    return names.flatMap
    { name in
      let parts = name.split(separator: "/").map(String.init)
      return parts.dropLast().suffix(furthest).reversed().map { (bone: $0, end: parts[parts.count - 1]) }
    }
  }

  private nonisolated static func label(_ joint: String) -> String
  {
    joint.split(separator: "/").last.map(String.init) ?? joint
  }

  private nonisolated static func numbers(_ prim: UsdPrim,
                                          _ name: String) -> [Double]
  {
    guard let attribute = prim.attribute(named: name) else { return [] }

    var value = Pixar.VtValue()
    var pair = [Double](repeating: 0, count: 16)
    if attribute.typeName.GetAsToken() == Sdf.getValueType(for: .double2).GetAsToken()
    {
      guard attribute.Get(&value, Pixar.UsdTimeCode.Default()) else { return [] }

      return Array(pair.prefix(Int(Pixar.HdAkariValueNumbers(value, &pair))))
    }
    return Array(Pixar.HdAkariArrayNumbers(attribute, .nan))
  }

  // MARK: writing

  /// Writes what one bone is for, leaving every other bone as it is.
  nonisolated static func setUse(_ use: Use,
                                 of bone: String,
                                 names: [String],
                                 on skeleton: UsdPrim)
  {
    setSocket(use.isSocket,
              bone,
              skeleton)
    setShield(use.shield,
              bone,
              skeleton)
    setSpan(use.closesGap && use.shield != nil,
            bone,
            names,
            skeleton)
    setHit(use.hit,
           bone,
           names,
           skeleton)
  }

  private nonisolated static func setSocket(_ isSocket: Bool,
                                            _ bone: String,
                                            _ skeleton: UsdPrim)
  {
    var sockets = Kraken.Posing.strings(skeleton, socketsName)
    guard sockets.contains(where: { label($0) == bone }) != isSocket else { return }

    if isSocket { sockets.append(bone) } else { sockets.removeAll { label($0) == bone } }
    write(tokens: sockets,
          to: skeleton,
          socketsName)
  }

  private nonisolated static func setShield(_ radius: Double?,
                                            _ bone: String,
                                            _ skeleton: UsdPrim)
  {
    var bones = Kraken.Posing.strings(skeleton, shieldsName)
    var radii = Array(numbers(skeleton, radiiName).prefix(bones.count))
    bones = Array(bones.prefix(radii.count))

    let held = bones.firstIndex { label($0) == bone }
    switch (held, radius)
    {
      case (nil, nil): return
      case let (i?, radius?): radii[i] = radius
      case let (i?, nil):
        bones.remove(at: i)
        radii.remove(at: i)
      case let (nil, radius?):
        bones.append(bone)
        radii.append(radius)
    }

    write(tokens: bones,
          to: skeleton,
          shieldsName)
    write(doubles: radii,
          to: skeleton,
          radiiName)
  }

  /// Closes or opens the gap between a bone and its partner on the other side, which are listed as a pair.
  private nonisolated static func setSpan(_ isClosed: Bool,
                                          _ bone: String,
                                          _ names: [String],
                                          _ skeleton: UsdPrim)
  {
    let spans = Kraken.Posing.strings(skeleton, spansName).map(label)
    guard spans.contains(bone) != isClosed else { return }

    var pairs = stride(from: 0,
                       to: spans.count - 1,
                       by: 2).map
    {
      [
        spans[$0],
        spans[$0 + 1],
      ]
    }
    if isClosed
    {
      guard let partner = partner(of: bone, in: names) else { return }

      pairs.append([
        bone,
        partner,
      ])
    }
    else { pairs.removeAll { $0.contains(bone) } }
    write(tokens: pairs.flatMap(\.self),
          to: skeleton,
          spansName)
  }

  /// Returns the bone on the other side of the body by its own name, or nil for one down the middle.
  nonisolated static func partner(of bone: String,
                                  in names: [String]) -> String?
  {
    guard let joint = names.firstIndex(where: { label($0) == bone }) else { return nil }

    return partner(of: joint, in: names).map { label(names[$0]) }
  }

  private nonisolated static func setHit(_ hit: HitShape?,
                                         _ bone: String,
                                         _ names: [String],
                                         _ skeleton: UsdPrim)
  {
    var skeleton = skeleton
    for end in ends(from: bone, names: names) where end != hit?.end
    {
      let name = hitPrefix + bone + ":" + end
      if skeleton.attribute(named: name) != nil { _ = skeleton.RemoveProperty(Tf.Token(name)) }
    }

    guard let hit else { return }

    let name = hitPrefix + bone + ":" + hit.end
    guard let attribute = skeleton.attribute(named: name)
      ?? skeleton.createAttribute(name: Tf.Token(name),
                                  typeName: Sdf.getValueType(for: .double2),
                                  custom: true,
                                  variability: .uniform) else { return }

    _ = attribute.Set(Pixar.GfVec2d(hit.past, hit.radius), Pixar.UsdTimeCode.Default())
  }

  private nonisolated static func write(doubles: [Double],
                                        to prim: UsdPrim,
                                        _ name: String)
  {
    guard let attribute = prim.attribute(named: name)
      ?? prim.createAttribute(name: Tf.Token(name),
                              typeName: Sdf.getValueType(for: .doubleArray),
                              custom: true,
                              variability: .uniform) else { return }

    let array: Pixar.VtDoubleArray = doubles.withUnsafeBufferPointer { Overlay.vtArray($0.baseAddress, $0.count) }
    _ = attribute.Set(array, Pixar.UsdTimeCode.Default())
  }
}
