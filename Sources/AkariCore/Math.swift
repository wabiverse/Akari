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

public extension Akari
{
  /// Scalar math shared by the engine and its settings. SIMD isn't available on every platform, so the shading math
  /// lives here for all of them.
  enum Math {}
}

public extension Akari.Math
{
  /// Returns the smaller element of `a` and `b` in each place.
  @inlinable
  static func min<V: SIMD>(_ a: V,
                           _ b: V) -> V where V.Scalar: Comparable
  {
    pointwiseMin(a, b)
  }

  /// Returns the larger element of `a` and `b` in each place.
  @inlinable
  static func max<V: SIMD>(_ a: V,
                           _ b: V) -> V where V.Scalar: Comparable
  {
    pointwiseMax(a, b)
  }

  /// Returns the smaller element of `a` and `b` in each place. A number wins over one that isn't, which a ray that runs
  /// along the side of a box depends on.
  @inlinable
  static func min<V: SIMD>(_ a: V,
                           _ b: V) -> V where V.Scalar: FloatingPoint
  {
    a.replacing(with: b, where: (b .< a) .| (a .!= a))
  }

  /// Returns the larger element of `a` and `b` in each place. A number wins over one that isn't.
  @inlinable
  static func max<V: SIMD>(_ a: V,
                           _ b: V) -> V where V.Scalar: FloatingPoint
  {
    a.replacing(with: b, where: (b .> a) .| (a .!= a))
  }

  /// Returns the smallest element of `v`, passing over what isn't a number.
  @inlinable
  static func smallest<V: SIMD>(_ v: V) -> V.Scalar where V.Scalar: FloatingPoint
  {
    v.indices.reduce(v[0]) { V.Scalar.minimum($0, v[$1]) }
  }

  /// Returns the largest element of `v`, passing over what isn't a number.
  @inlinable
  static func largest<V: SIMD>(_ v: V) -> V.Scalar where V.Scalar: FloatingPoint
  {
    v.indices.reduce(v[0]) { V.Scalar.maximum($0, v[$1]) }
  }

  /// Returns `value` limited to `lower ... upper`.
  @inlinable
  static func clamp<V: SIMD>(_ value: V,
                             _ lower: V,
                             _ upper: V) -> V where V.Scalar: Comparable
  {
    Self.min(Self.max(value, lower), upper)
  }

  /// Returns `value` limited to `lower ... upper`, and `lower` for what isn't a number.
  @inlinable
  static func clamp<V: SIMD>(_ value: V,
                             _ lower: V,
                             _ upper: V) -> V where V.Scalar: FloatingPoint
  {
    Self.min(Self.max(value, lower), upper)
  }

  /// Returns `value` limited to `lower ... upper`, and `lower` for what isn't a number.
  @inlinable
  static func clamp<Value: Comparable>(_ value: Value,
                                       _ lower: Value,
                                       _ upper: Value) -> Value
  {
    Swift.min(Swift.max(lower, value), upper)
  }

  /// Returns `value` limited to `range`.
  @inlinable
  static func clamp<Value: Comparable>(_ value: Value,
                                       to range: ClosedRange<Value>) -> Value
  {
    clamp(value, range.lowerBound, range.upperBound)
  }

  /// Returns `value` limited to `0 ... 1`.
  @inlinable
  static func saturate(_ value: Float) -> Float
  {
    clamp(value, 0, 1)
  }

  /// Returns the linear interpolation from `a` to `b` by `t`.
  @inlinable
  static func mix(_ a: Float,
                  _ b: Float,
                  _ t: Float) -> Float
  {
    a + (b - a) * t
  }

  /// Returns the linear interpolation from `a` to `b` by `t`.
  @inlinable
  static func mix<V: SIMD>(_ a: V,
                           _ b: V,
                           _ t: V.Scalar) -> V where V.Scalar: FloatingPoint
  {
    a + (b - a) * t
  }

  /// Returns the Hermite interpolation of `x` between `edge0` and `edge1`.
  @inlinable
  static func smoothstep(_ edge0: Float,
                         _ edge1: Float,
                         _ x: Float) -> Float
  {
    guard edge0 != edge1 else { return x < edge0 ? 0 : 1 }
    let t = saturate((x - edge0) / (edge1 - edge0))
    return t * t * (3 - 2 * t)
  }

  /// Returns `degrees` converted to radians.
  @inlinable
  static func radians(_ degrees: Float) -> Float
  {
    degrees * .pi / 180
  }

  /// Returns `radians` converted to degrees.
  @inlinable
  static func degrees(_ radians: Float) -> Float
  {
    radians * 180 / .pi
  }

  /// Returns the squared length of `v`.
  @inlinable
  static func lengthSquared<V: SIMD>(_ v: V) -> V.Scalar where V.Scalar: FloatingPoint
  {
    (v * v).sum()
  }

  /// Returns the length of `v`.
  @inlinable
  static func length<V: SIMD>(_ v: V) -> V.Scalar where V.Scalar: FloatingPoint
  {
    lengthSquared(v).squareRoot()
  }

  /// Returns the squared distance between `a` and `b`.
  @inlinable
  static func distanceSquared<V: SIMD>(_ a: V,
                                       _ b: V) -> V.Scalar where V.Scalar: FloatingPoint
  {
    lengthSquared(a - b)
  }

  /// Returns the distance between `a` and `b`.
  @inlinable
  static func distance<V: SIMD>(_ a: V,
                                _ b: V) -> V.Scalar where V.Scalar: FloatingPoint
  {
    length(a - b)
  }

  /// Returns `v` scaled to unit length, however short it is. Zero has no direction, so check for it first where it can
  /// happen.
  @inlinable
  static func unit<V: SIMD>(_ v: V) -> V where V.Scalar: FloatingPoint
  {
    v * (1 / length(v))
  }

  /// Returns `v` scaled to unit length, or unchanged when it is nearly zero.
  @inlinable
  static func normalize<T: FloatingPoint & SIMDScalar>(_ v: SIMD3<T>) -> SIMD3<T>
  {
    let length = length(v)
    let epsilon = T.ulpOfOne * 10

    return length > epsilon ? v / length : v
  }

  /// Returns the dot product of `a` and `b`.
  @inlinable
  static func dot<V: SIMD>(_ a: V,
                           _ b: V) -> V.Scalar where V.Scalar: FloatingPoint
  {
    (a * b).sum()
  }

  /// Returns the cross product of `a` and `b`.
  @inlinable
  static func cross<T: FloatingPoint & SIMDScalar>(_ a: SIMD3<T>,
                                                   _ b: SIMD3<T>) -> SIMD3<T>
  {
    SIMD3(a.y * b.z - a.z * b.y,
          a.z * b.x - a.x * b.z,
          a.x * b.y - a.y * b.x)
  }

  /// Returns the `index`th value of the Halton sequence in `base`, in `0 ..< 1`.
  static func halton(_ index: UInt64,
                     base: UInt64) -> Float
  {
    guard base > 1 else { return 0 }
    var result: Float = 0
    var fraction: Float = 1
    var i = index
    while i > 0
    {
      fraction /= Float(base)
      result += fraction * Float(i % base)
      i /= base
    }

    return result
  }
}
