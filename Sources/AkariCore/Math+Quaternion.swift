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

public extension Akari.Math
{
  /// A rotation in floats, 16 bytes with the real part last.
  typealias QuaternionFloat = Quaternion<Float>

  /// A rotation in doubles.
  typealias QuaternionDouble = Quaternion<Double>

  /// A rotation stored as x, y, z and the real part, in that order.
  @frozen
  struct Quaternion<Scalar: BinaryFloatingPoint & SIMDScalar>: Equatable
  {
    public var vector: SIMD4<Scalar>

    @inlinable
    public init(vector: SIMD4<Scalar>)
    {
      self.vector = vector
    }

    @inlinable
    public init(real: Scalar,
                imag: SIMD3<Scalar>)
    {
      vector = SIMD4(imag, real)
    }

    /// Creates the rotation that does what `matrix` does, which has to be a pure rotation.
    @inlinable
    public init(_ matrix: Matrix3x3<Scalar>)
    {
      let (a, b, c) = matrix.columns
      let trace = a.x + b.y + c.z

      if trace >= 0
      {
        let r = 2 * (1 + trace).squareRoot()
        let s = 1 / r
        vector = SIMD4(s * (b.z - c.y),
                       s * (c.x - a.z),
                       s * (a.y - b.x),
                       r / 4)
      }
      else if a.x >= b.y, a.x >= c.z
      {
        let r = 2 * (1 - b.y - c.z + a.x).squareRoot()
        let s = 1 / r
        vector = SIMD4(r / 4,
                       s * (a.y + b.x),
                       s * (a.z + c.x),
                       s * (b.z - c.y))
      }
      else if b.y >= c.z
      {
        let r = 2 * (1 - a.x - c.z + b.y).squareRoot()
        let s = 1 / r
        vector = SIMD4(s * (a.y + b.x),
                       r / 4,
                       s * (b.z + c.y),
                       s * (c.x - a.z))
      }
      else
      {
        let r = 2 * (1 - a.x - b.y + c.z).squareRoot()
        let s = 1 / r
        vector = SIMD4(s * (a.z + c.x),
                       s * (b.z + c.y),
                       r / 4,
                       s * (a.y - b.x))
      }
    }

    /// Creates the shortest rotation that takes the unit vector `from` onto the unit vector `to`. Opposite vectors turn
    /// half way around an axis square to both.
    @inlinable
    public init(from: SIMD3<Scalar>,
                to: SIMD3<Scalar>)
    {
      let sum = from + to

      if dot(from, to) >= 0
      {
        self.init(from: from, half: unit(sum))
      }
      else if lengthSquared(sum) > Scalar.ulpOfOne * Scalar.ulpOfOne
      {
        // two turns of half the angle land on the target even when the vectors are nearly opposite
        let half = unit(sum)
        self = Self(from: half, half: unit(half + to)) * Self(from: from, half: unit(from + half))
      }
      else
      {
        self.init(real: 0, imag: unit(Self.square(to: from)))
      }
    }

    /// Creates the rotation that turns twice as far as from `from` to `half`.
    @inlinable
    init(from: SIMD3<Scalar>,
         half: SIMD3<Scalar>)
    {
      self.init(real: dot(from, half), imag: cross(from, half))
    }

    /// Returns a vector square to `v`, crossed with the axis `v` leans on least.
    @inlinable
    static func square(to v: SIMD3<Scalar>) -> SIMD3<Scalar>
    {
      let size = v * v

      if size.x <= size.y, size.x <= size.z { return cross(v, SIMD3(1, 0, 0)) }
      if size.y <= size.z { return cross(v, SIMD3(0, 1, 0)) }
      return cross(v, SIMD3(0, 0, 1))
    }

    /// The rotation that turns nothing.
    @inlinable
    public static var identity: Self
    {
      Self(vector: SIMD4(0, 0, 0, 1))
    }

    @inlinable
    public var real: Scalar
    {
      vector.w
    }

    @inlinable
    public var imag: SIMD3<Scalar>
    {
      SIMD3(vector.x, vector.y, vector.z)
    }

    /// Returns `v` turned by this rotation.
    @inlinable
    public func act(_ v: SIMD3<Scalar>) -> SIMD3<Scalar>
    {
      let t = 2 * cross(imag, v)
      return v + real * t + cross(imag, t)
    }

    /// Returns the composed rotation, where `rhs` turns first.
    @inlinable
    public static func * (lhs: Self,
                          rhs: Self) -> Self
    {
      Self(real: lhs.real * rhs.real - dot(lhs.imag, rhs.imag),
           imag: lhs.real * rhs.imag + rhs.real * lhs.imag + cross(lhs.imag, rhs.imag))
    }
  }
}

extension Akari.Math.Quaternion: Sendable where Scalar: Sendable, Scalar.SIMD4Storage: Sendable {}

public extension Akari.Math.Quaternion<Float>
{
  /// Creates a turn of `angle` radians around the unit vector `axis`.
  @inlinable
  init(angle: Float,
       axis: SIMD3<Float>)
  {
    self.init(real: cosf(angle / 2), imag: sinf(angle / 2) * axis)
  }
}

public extension Akari.Math.Quaternion<Double>
{
  /// Creates a turn of `angle` radians around the unit vector `axis`.
  @inlinable
  init(angle: Double,
       axis: SIMD3<Double>)
  {
    self.init(real: cos(angle / 2), imag: sin(angle / 2) * axis)
  }
}
