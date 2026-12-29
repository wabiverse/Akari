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
import Foundation

extension Kraken.Nodes
{
  /// One value for every point, or a single one they all share.
  enum Column<Element: Sendable>
  {
    case same(Element)
    case each([Element])

    subscript(_ i: Int) -> Element
    {
      switch self
      {
        case let .same(value): value
        case let .each(values): values[i]
      }
    }

    func values(_ count: Int) -> [Element]
    {
      switch self
      {
        case let .same(value): [Element](repeating: value, count: count)
        case let .each(values): values
      }
    }
  }

  /// The points a field is worked out over. It keeps what it worked out, so a field that feeds many nodes runs once.
  final class Domain: @unchecked Sendable
  {
    let count: Int
    let positions: [SIMD3<Float>]
    let attributes: Attributes
    private let findNormals: @Sendable () -> [SIMD3<Float>]

    private let lock = NSRecursiveLock()
    private var known: [ObjectIdentifier: Any] = [:]
    /// Holds the fields it knows, so that none is let go and its identity taken by another.
    private var held: [AnyObject] = []

    lazy var normals = findNormals()

    init(positions: [SIMD3<Float>],
         attributes: Attributes,
         normals: @escaping @Sendable () -> [SIMD3<Float>])
    {
      count = positions.count
      self.positions = positions
      self.attributes = attributes
      findNormals = normals
    }

    func column<Element>(_ field: Field<Element>) -> Column<Element>
    {
      if case let .same(value) = field.source { return .same(value) }

      return lock.withLock
      {
        if let column = known[ObjectIdentifier(field)] as? Column<Element> { return column }

        let column = field.over(self)
        known[ObjectIdentifier(field)] = column
        held.append(field)
        return column
      }
    }
  }

  /// A value that may differ from point to point. Nothing is worked out until a node asks for it over some points.
  final class Field<Element: Sendable>: Sendable
  {
    enum Source
    {
      case same(Element)
      case each(@Sendable (Domain) -> Column<Element>)
    }

    let source: Source

    init(_ value: Element)
    {
      source = .same(value)
    }

    init(_ work: @escaping @Sendable (Domain) -> Column<Element>)
    {
      source = .each(work)
    }

    fileprivate func over(_ domain: Domain) -> Column<Element>
    {
      switch source
      {
        case let .same(value): .same(value)
        case let .each(work): work(domain)
      }
    }

    /// The value when it is the same everywhere, else what it is at the first point.
    var single: Element?
    {
      if case let .same(value) = source { return value }

      return nil
    }

    @inline(__always)
    func map<Out>(_ change: @escaping @Sendable (Element) -> Out) -> Field<Out>
    {
      if case let .same(value) = source { return Field<Out>(change(value)) }

      return Field<Out>
      { domain in
        switch domain.column(self)
        {
          case let .same(value): .same(change(value))
          case let .each(values): .each(Kraken.Nodes.fill(values.count) { change(values[$0]) })
        }
      }
    }

    @inline(__always)
    func with<Other, Out>(_ other: Field<Other>,
                          _ mix: @escaping @Sendable (Element, Other) -> Out) -> Field<Out>
    {
      if case let .same(a) = source, case let .same(b) = other.source { return Field<Out>(mix(a, b)) }

      return Field<Out>
      { domain in
        let a = domain.column(self)
        let b = domain.column(other)
        if case let .same(x) = a, case let .same(y) = b { return .same(mix(x, y)) }

        return .each(Kraken.Nodes.fill(domain.count) { mix(a[$0], b[$0]) })
      }
    }
  }

  /// The named values that every point carries along.
  struct Attributes
  {
    var numbers: [String: [Float]] = [:]
    var vectors: [String: [SIMD3<Float>]] = [:]

    var isEmpty: Bool
    {
      numbers.isEmpty && vectors.isEmpty
    }

    /// The values of the points in `kept`, in that order. A negative place is a point that is new.
    func picked(_ kept: [Int32]) -> Attributes
    {
      Attributes(numbers: numbers.mapValues { values in kept.map { $0 < 0 ? 0 : values[Int($0)] } },
                 vectors: vectors.mapValues { values in kept.map { $0 < 0 ? .zero : values[Int($0)] } })
    }

    /// These points followed by some others, with zeros where one side lacks a name.
    func joined(_ other: Attributes,
                counts: (Int, Int)) -> Attributes
    {
      func join<T>(_ a: [String: [T]],
                   _ b: [String: [T]],
                   _ zero: T) -> [String: [T]]
      {
        var out: [String: [T]] = [:]
        for name in Set(a.keys).union(b.keys)
        {
          out[name] = (a[name] ?? [T](repeating: zero, count: counts.0))
            + (b[name] ?? [T](repeating: zero, count: counts.1))
        }
        return out
      }

      return Attributes(numbers: join(numbers, other.numbers, 0),
                        vectors: join(vectors, other.vectors, .zero))
    }
  }

  /// Fills an array across the cores. Small ones aren't worth handing out.
  @inline(__always)
  static func fill<Element>(_ count: Int,
                            _ value: (Int) -> Element) -> [Element]
  {
    let stride = 8192
    guard count > stride * 2 else { return (0 ..< count).map(value) }

    return [Element](unsafeUninitializedCapacity: count)
    { buffer, filled in
      let out = buffer
      Kraken.concurrently((count + stride - 1) / stride)
      { part in
        for i in part * stride ..< min((part + 1) * stride, count)
        {
          (out.baseAddress! + i).initialize(to: value(i))
        }
      }
      filled = count
    }
  }
}
