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

/// a point or direction in meters
public typealias Vec3 = SIMD3<Double>

public extension SIMD3 where Scalar == Double
{
  static let up = Vec3(0, 0, 1)
  static let down = Vec3(0, 0, -1)
  static let right = Vec3(1, 0, 0)
  static let left = Vec3(-1, 0, 0)
  static let forward = Vec3(0, 1, 0)
  static let back = Vec3(0, -1, 0)

  var length: Double
  {
    (self * self).sum().squareRoot()
  }

  var normalized: Vec3
  {
    length > 0 ? self / length : self
  }

  func dot(_ other: Vec3) -> Double
  {
    (self * other).sum()
  }

  func cross(_ o: Vec3) -> Vec3
  {
    Vec3(y * o.z - z * o.y, z * o.x - x * o.z, x * o.y - y * o.x)
  }

  func distance(to other: Vec3) -> Double
  {
    (self - other).length
  }

  /// distance from the z axis
  var radial: Double
  {
    (x * x + y * y).squareRoot()
  }

  /// degrees around z from x
  var azimuth: Double
  {
    let a = atan2(y, x) * 180 / .pi
    return a < 0 ? a + 360 : a
  }
}

/// Whether x, y and z are among some axes, which is how the ops take what to mirror across.
func switches(_ axes: [Axis]) -> [Bool]
{
  [Axis.x, .y, .z].map(axes.contains)
}

public enum Axis: String, Sendable
{
  case x
  case y
  case z

  public var vector: Vec3
  {
    switch self
    {
      case .x: .right
      case .y: .forward
      case .z: .up
    }
  }
}

public extension ClosedRange where Bound == Double
{
  /// middle and length
  var middle: Double
  {
    (lowerBound + upperBound) / 2
  }

  var span: Double
  {
    upperBound - lowerBound
  }
}
