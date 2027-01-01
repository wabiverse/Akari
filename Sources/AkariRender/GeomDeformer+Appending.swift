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
import HdAkari
import HydraKit

extension [Int32]
{
  /// Adds indices to the end, each raised by `offset`.
  mutating func append(_ indices: some Collection<Int32>,
                       raisedBy offset: Int32)
  {
    let start = count
    append(contentsOf: indices)
    raise(from: start, by: SIMD16(repeating: offset))
  }

  /// Adds the faces of a mesh, four numbers to each: its points raised by `offset`, or -1 when it is broken, and then
  /// the number of its mesh.
  mutating func append(faces: [Int32],
                       raisedBy offset: Int32,
                       of mesh: Int32)
  {
    let start = count
    append(contentsOf: faces)
    let raised = SIMD4(offset,
                       offset,
                       offset,
                       0)
    withUnsafeMutableBytes
    { bytes in
      for face in stride(from: start * 4,
                         to: bytes.count,
                         by: 16)
      {
        var points = bytes.loadUnaligned(fromByteOffset: face, as: SIMD4<Int32>.self)
        points = points.x >= 0 ? points &+ raised : SIMD4(repeating: -1)
        points.w = mesh
        bytes.storeBytes(of: points,
                         toByteOffset: face,
                         as: SIMD4<Int32>.self)
      }
    }
  }

  /// Adds pairs of numbers to the end, the first of each raised by `points` and the second by `faces`.
  mutating func append(corners: [Int32],
                       raisedBy points: Int32,
                       _ faces: Int32)
  {
    let start = count
    append(contentsOf: corners)
    let both = SIMD2(points, faces)
    let four = SIMD4(lowHalf: both, highHalf: both)
    let eight = SIMD8(lowHalf: four, highHalf: four)
    raise(from: start, by: SIMD16(lowHalf: eight, highHalf: eight))
  }

  /// Adds pairs of numbers, the first of them `first` and each one after it `step` further on.
  mutating func appendPairs(from first: SIMD2<Int32>,
                            by step: SIMD2<Int32>,
                            count pairs: Int)
  {
    let start = count
    append(contentsOf: repeatElement(0, count: pairs * 2))
    withUnsafeMutableBytes
    { bytes in
      var pair = first
      for place in stride(from: start * 4,
                          to: bytes.count,
                          by: 8)
      {
        bytes.storeBytes(of: pair,
                         toByteOffset: place,
                         as: SIMD2<Int32>.self)
        pair &+= step
      }
    }
  }

  /// Raises the numbers from `start` on, sixteen at a time.
  private mutating func raise(from start: Int,
                              by offset: SIMD16<Int32>)
  {
    let whole = start + (count - start) / 16 * 16
    withUnsafeMutableBytes
    { bytes in
      for place in stride(from: start * 4,
                          to: whole * 4,
                          by: 64)
      {
        let numbers = bytes.loadUnaligned(fromByteOffset: place, as: SIMD16<Int32>.self)
        bytes.storeBytes(of: numbers &+ offset,
                         toByteOffset: place,
                         as: SIMD16<Int32>.self)
      }
    }
    for rest in whole ..< count
    {
      self[rest] &+= offset[(rest - start) % 16]
    }
  }
}

extension [Float]
{
  /// Adds the joints that points follow and how much, with the number of each joint raised by `joints`.
  mutating func append(influences: Pixar.VtVec2fArray,
                       raisedBy joints: Int)
  {
    let given: UnsafePointer<Pixar.GfVec2f>? = Overlay.cdata(influences)
    let size = influences.size() * 2
    guard let given, size > 0 else { return }

    let start = count
    given.withMemoryRebound(to: Float.self, capacity: size)
    {
      append(contentsOf: UnsafeBufferPointer(start: $0, count: size))
    }
    let one = SIMD2(Float(joints), 0)
    let two = SIMD4(lowHalf: one, highHalf: one)
    withUnsafeMutableBytes
    { bytes in
      let whole = start + size / 4 * 4
      for place in stride(from: start * 4,
                          to: whole * 4,
                          by: 16)
      {
        let pulls = bytes.loadUnaligned(fromByteOffset: place, as: SIMD4<Float>.self)
        bytes.storeBytes(of: pulls + two,
                         toByteOffset: place,
                         as: SIMD4<Float>.self)
      }
    }
    if size % 4 != 0 { self[count - 2] += one.x }
  }
}
