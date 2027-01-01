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
import HydraKit

public extension Akari
{
  /// The points of a mesh, by number, as an attribute holds them.
  struct PointNumbers: Usd.Value, Equatable, Sendable
  {
    public var numbers: [Int]

    public init(_ numbers: [Int])
    {
      self.numbers = numbers
    }

    public static var valueType: Sdf.ValueTypeNameType
    {
      .intArray
    }

    public static func read(_ attribute: Usd.Attribute,
                            at time: Usd.TimeCode) -> Self?
    {
      var array = Pixar.VtIntArray()
      guard attribute.Get(&array, time) else { return nil }

      return Self((0 ..< Int(array.size())).map { Int(array[$0]) })
    }

    public func write(_ attribute: Usd.Attribute,
                      at time: Usd.TimeCode) -> Bool
    {
      let array = numbers.map { Int32(clamping: $0) }.withUnsafeBufferPointer { Overlay.vtArray($0.baseAddress, $0.count) } as Pixar.VtIntArray
      return attribute.Set(array, time)
    }
  }

  /// Where every point of a mesh is, as an attribute holds them.
  struct PointPlaces: Usd.Value, Equatable, Sendable
  {
    public var places: [SIMD3<Float>]

    public init(_ places: [SIMD3<Float>])
    {
      self.places = places
    }

    public static var valueType: Sdf.ValueTypeNameType
    {
      .point3fArray
    }

    public static func read(_ attribute: Usd.Attribute,
                            at time: Usd.TimeCode) -> Self?
    {
      var array = Pixar.VtVec3fArray()
      guard attribute.Get(&array, time) else { return nil }

      return Self((0 ..< Int(array.size())).map { SIMD3(array[$0][0], array[$0][1], array[$0][2]) })
    }

    public func write(_ attribute: Usd.Attribute,
                      at time: Usd.TimeCode) -> Bool
    {
      let array = places.map { Pixar.GfVec3f($0.x, $0.y, $0.z) }
        .withUnsafeBufferPointer { Overlay.vtArray($0.baseAddress, $0.count) } as Pixar.VtVec3fArray
      return attribute.Set(array, time)
    }
  }
}

public extension Akari.Properties
{
  /// How a mesh drapes as cloth. Lengths are in meters.
  struct Cloth: Usd.Namespace
  {
    /// How much it stretches, from 0 to 1.
    public let stretch = Usd.Property<Double?>()
    /// How easily it folds, from stiff at 0 to silk at 1.
    public let fold = Usd.Property<Double?>()
    /// How quickly it settles, from 0 to 1.
    public let damping = Usd.Property<Double?>()
    /// How hard it goes back to the shape it was cut in, from 0 to 1.
    public let shape = Usd.Property<Double?>()
    /// How much it sticks to what it touches, from 0 to 1.
    public let friction = Usd.Property<Double?>()
    /// How far it stays off what it touches.
    public let thickness = Usd.Property<Double?>()
    /// How big it is cut, where 1 is the size it was made.
    public let size = Usd.Property<Double?>()
    /// How hard it is pulled down, where 1 is as on earth.
    public let gravity = Usd.Property<Double?>()
    /// How hard the wind pushes it, in meters per second squared.
    public let wind = Usd.Property<Double?>()
    /// Where the wind blows to, in degrees around the up axis.
    public let windTurn = Usd.Property<Double?>()
    /// How much the wind comes and goes and turns, from 0 to 1.
    public let gusts = Usd.Property<Double?>()
    /// The points that hold still.
    public let pins = Usd.Property<Akari.PointNumbers?>()
    /// The shape it was cut in, which its threads keep the lengths of.
    public let cut = Usd.Property<Akari.PointPlaces?>()
    /// The meshes, or groups and characters holding them, that it rests on.
    public let colliders = Usd.RelationshipKey()
    /// What its pins go along with, such as the pole of a flag.
    public let carrier = Usd.RelationshipKey()
    /// On a skeleton, the bones a garment hangs on, a row at a time from where it is held.
    public let bones = Usd.Property<Vt.TokenArray?>()
    /// On a skeleton, how many of those bones lie side by side in a row.
    public let columns = Usd.Property<Int32?>()
    /// On a skeleton, the garment that hangs on those bones.
    public let garment = Usd.RelationshipKey()

    public init()
    {}
  }
}
