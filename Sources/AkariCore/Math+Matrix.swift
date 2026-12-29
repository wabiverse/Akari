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

public extension Akari.Math
{
  /// A 4x4 matrix of floats, 64 bytes column by column, the way shaders read one.
  typealias Float4x4 = Matrix4x4<Float>

  /// A 4x4 matrix of doubles.
  typealias Double4x4 = Matrix4x4<Double>

  /// A 3x3 matrix of floats, 48 bytes with each column padded to 16, the way shaders read one.
  typealias Float3x3 = Matrix3x3<Float>

  /// A 3x3 matrix of doubles.
  typealias Double3x3 = Matrix3x3<Double>
}

// MARK: - 4x4

public extension Akari.Math
{
  /// A 4x4 matrix stored as four columns, which multiplies column vectors from the left.
  @frozen
  struct Matrix4x4<Scalar: BinaryFloatingPoint & SIMDScalar>: Equatable
  {
    public typealias Column = SIMD4<Scalar>

    public var columns: (Column, Column, Column, Column)

    /// Creates a matrix of zeros.
    @inlinable
    public init()
    {
      columns = (.zero, .zero, .zero, .zero)
    }

    @inlinable
    public init(columns: (Column, Column, Column, Column))
    {
      self.columns = columns
    }

    /// Creates a matrix with `diagonal` down its middle and zeros everywhere else.
    @inlinable
    public init(diagonal: Column)
    {
      columns = (Column(diagonal.x,
                        0,
                        0,
                        0),
                 Column(0,
                        diagonal.y,
                        0,
                        0),
                 Column(0,
                        0,
                        diagonal.z,
                        0),
                 Column(0,
                        0,
                        0,
                        diagonal.w))
    }

    /// Creates a matrix from its four rows.
    @inlinable
    public init(rows: [Column])
    {
      precondition(rows.count == 4, "a 4x4 matrix has four rows")
      self = Self(columns: (rows[0], rows[1], rows[2], rows[3])).transpose
    }

    /// Creates a matrix that applies `linear` and leaves the origin where it is.
    @inlinable
    public init(_ linear: Matrix3x3<Scalar>)
    {
      columns = (Column(linear.columns.0, 0),
                 Column(linear.columns.1, 0),
                 Column(linear.columns.2, 0),
                 Column(0, 0, 0, 1))
    }

    /// Creates the matrix that turns the way `rotation` does.
    @inlinable
    public init(_ rotation: Quaternion<Scalar>)
    {
      self.init(Matrix3x3(rotation))
    }

    @inlinable
    public static var identity: Self
    {
      Self(diagonal: Column(repeating: 1))
    }

    @inlinable
    public subscript(column: Int) -> Column
    {
      get
      {
        switch column
        {
          case 0: columns.0
          case 1: columns.1
          case 2: columns.2
          case 3: columns.3
          default: preconditionFailure("a 4x4 matrix has four columns")
        }
      }
      set
      {
        switch column
        {
          case 0: columns.0 = newValue
          case 1: columns.1 = newValue
          case 2: columns.2 = newValue
          case 3: columns.3 = newValue
          default: preconditionFailure("a 4x4 matrix has four columns")
        }
      }
    }

    @inlinable
    public var transpose: Self
    {
      let (a, b, c, d) = columns

      return Self(columns: (Column(a.x,
                                   b.x,
                                   c.x,
                                   d.x),
                            Column(a.y,
                                   b.y,
                                   c.y,
                                   d.y),
                            Column(a.z,
                                   b.z,
                                   c.z,
                                   d.z),
                            Column(a.w,
                                   b.w,
                                   c.w,
                                   d.w)))
    }

    /// The matrix that undoes this one. A matrix that flattens space has none, and gives values that aren't finite.
    @inlinable
    public var inverse: Self
    {
      let (a, b, c, d) = columns

      let s0 = a.x * b.y - b.x * a.y
      let s1 = a.x * b.z - b.x * a.z
      let s2 = a.x * b.w - b.x * a.w
      let s3 = a.y * b.z - b.y * a.z
      let s4 = a.y * b.w - b.y * a.w
      let s5 = a.z * b.w - b.z * a.w

      let c0 = c.x * d.y - d.x * c.y
      let c1 = c.x * d.z - d.x * c.z
      let c2 = c.x * d.w - d.x * c.w
      let c3 = c.y * d.z - d.y * c.z
      let c4 = c.y * d.w - d.y * c.w
      let c5 = c.z * d.w - d.z * c.w

      let first = s0 * c5 - s1 * c4 + s2 * c3
      let scale = 1 / (first + s3 * c2 - s4 * c1 + s5 * c0)

      let x = Column(b.y * c5 - b.z * c4 + b.w * c3,
                     a.z * c4 - a.y * c5 - a.w * c3,
                     d.y * s5 - d.z * s4 + d.w * s3,
                     c.z * s4 - c.y * s5 - c.w * s3)
      let y = Column(b.z * c2 - b.x * c5 - b.w * c1,
                     a.x * c5 - a.z * c2 + a.w * c1,
                     d.z * s2 - d.x * s5 - d.w * s1,
                     c.x * s5 - c.z * s2 + c.w * s1)
      let z = Column(b.x * c4 - b.y * c2 + b.w * c0,
                     a.y * c2 - a.x * c4 - a.w * c0,
                     d.x * s4 - d.y * s2 + d.w * s0,
                     c.y * s2 - c.x * s4 - c.w * s0)
      let w = Column(b.y * c1 - b.x * c3 - b.z * c0,
                     a.x * c3 - a.y * c1 + a.z * c0,
                     d.y * s1 - d.x * s3 - d.z * s0,
                     c.x * s3 - c.y * s1 + c.z * s0)

      return Self(columns: (x * scale, y * scale, z * scale, w * scale))
    }

    /// Whether every element is a finite number.
    @inlinable
    public var isFinite: Bool
    {
      (0 ..< 4).allSatisfy { column in (0 ..< 4).allSatisfy { self[column][$0].isFinite } }
    }

    @inlinable
    public static func == (lhs: Self,
                           rhs: Self) -> Bool
    {
      lhs.columns == rhs.columns
    }

    @inlinable
    public static func * (lhs: Self,
                          rhs: Column) -> Column
    {
      let left = lhs.columns.0 * rhs.x + lhs.columns.1 * rhs.y
      return left + lhs.columns.2 * rhs.z + lhs.columns.3 * rhs.w
    }

    /// Returns the composed transform, where `rhs` applies first.
    @inlinable
    public static func * (lhs: Self,
                          rhs: Self) -> Self
    {
      Self(columns: (lhs * rhs.columns.0,
                     lhs * rhs.columns.1,
                     lhs * rhs.columns.2,
                     lhs * rhs.columns.3))
    }
  }
}

// MARK: - 3x3

public extension Akari.Math
{
  /// A 3x3 matrix stored as three columns, which multiplies column vectors from the left.
  @frozen
  struct Matrix3x3<Scalar: BinaryFloatingPoint & SIMDScalar>: Equatable
  {
    public typealias Column = SIMD3<Scalar>

    public var columns: (Column, Column, Column)

    /// Creates a matrix of zeros.
    @inlinable
    public init()
    {
      columns = (.zero, .zero, .zero)
    }

    @inlinable
    public init(columns: (Column, Column, Column))
    {
      self.columns = columns
    }

    /// Creates a matrix with `diagonal` down its middle and zeros everywhere else.
    @inlinable
    public init(diagonal: Column)
    {
      columns = (Column(diagonal.x, 0, 0),
                 Column(0, diagonal.y, 0),
                 Column(0, 0, diagonal.z))
    }

    /// Creates a matrix from its three rows.
    @inlinable
    public init(rows: [Column])
    {
      precondition(rows.count == 3, "a 3x3 matrix has three rows")
      self = Self(columns: (rows[0], rows[1], rows[2])).transpose
    }

    /// Creates the matrix that turns the way `rotation` does.
    @inlinable
    public init(_ rotation: Quaternion<Scalar>)
    {
      let v = rotation.vector
      let xx = v.x * v.x
      let yy = v.y * v.y
      let zz = v.z * v.z
      let ww = v.w * v.w

      columns = (Column(xx - yy - zz + ww,
                        2 * (v.x * v.y + v.z * v.w),
                        2 * (v.x * v.z - v.y * v.w)),
                 Column(2 * (v.x * v.y - v.z * v.w),
                        yy - zz + ww - xx,
                        2 * (v.y * v.z + v.x * v.w)),
                 Column(2 * (v.z * v.x + v.y * v.w),
                        2 * (v.y * v.z - v.x * v.w),
                        zz + ww - xx - yy))
    }

    @inlinable
    public static var identity: Self
    {
      Self(diagonal: Column(repeating: 1))
    }

    @inlinable
    public var transpose: Self
    {
      let (a, b, c) = columns

      return Self(columns: (Column(a.x, b.x, c.x),
                            Column(a.y, b.y, c.y),
                            Column(a.z, b.z, c.z)))
    }

    /// How much the matrix scales volume, which is negative when it mirrors.
    @inlinable
    public var determinant: Scalar
    {
      dot(columns.0, cross(columns.1, columns.2))
    }

    /// The matrix that undoes this one. A matrix that flattens space has none, and gives values that aren't finite.
    @inlinable
    public var inverse: Self
    {
      let (a, b, c) = columns
      let scale = 1 / determinant

      return Self(columns: (cross(b, c) * scale,
                            cross(c, a) * scale,
                            cross(a, b) * scale)).transpose
    }

    @inlinable
    public static func == (lhs: Self,
                           rhs: Self) -> Bool
    {
      lhs.columns == rhs.columns
    }

    @inlinable
    public static func += (lhs: inout Self,
                           rhs: Self)
    {
      lhs.columns.0 += rhs.columns.0
      lhs.columns.1 += rhs.columns.1
      lhs.columns.2 += rhs.columns.2
    }

    @inlinable
    public static func + (lhs: Self,
                          rhs: Self) -> Self
    {
      var sum = lhs
      sum += rhs
      return sum
    }

    @inlinable
    public static func * (lhs: Self,
                          rhs: Scalar) -> Self
    {
      Self(columns: (lhs.columns.0 * rhs,
                     lhs.columns.1 * rhs,
                     lhs.columns.2 * rhs))
    }

    @inlinable
    public static func * (lhs: Scalar,
                          rhs: Self) -> Self
    {
      rhs * lhs
    }

    @inlinable
    public static func * (lhs: Self,
                          rhs: Column) -> Column
    {
      lhs.columns.0 * rhs.x + lhs.columns.1 * rhs.y + lhs.columns.2 * rhs.z
    }

    /// Returns the composed transform, where `rhs` applies first.
    @inlinable
    public static func * (lhs: Self,
                          rhs: Self) -> Self
    {
      Self(columns: (lhs * rhs.columns.0,
                     lhs * rhs.columns.1,
                     lhs * rhs.columns.2))
    }
  }
}

// MARK: - Sendable

extension Akari.Math.Matrix4x4: Sendable where Scalar: Sendable, Scalar.SIMD4Storage: Sendable {}

extension Akari.Math.Matrix3x3: Sendable where Scalar: Sendable, Scalar.SIMD4Storage: Sendable {}
