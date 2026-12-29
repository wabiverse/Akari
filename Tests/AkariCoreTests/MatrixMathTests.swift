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

import Testing
@testable import AkariCore

@Suite("Akari matrices and quaternions")
struct MatrixMathTests
{
  typealias Matrix = Akari.Math.Double4x4
  typealias Linear = Akari.Math.Double3x3
  typealias Quaternion = Akari.Math.QuaternionDouble

  private let matrix = Matrix(rows: [
    SIMD4(2, 0, 1, 3),
    SIMD4(0, 1, 4, -2),
    SIMD4(1, 0, 3, 5),
    SIMD4(0, 0, 0, 1),
  ])

  private func isClose(_ a: SIMD3<Double>,
                       _ b: SIMD3<Double>) -> Bool
  {
    Akari.Math.distance(a, b) < 1e-9
  }

  private func isClose(_ a: Matrix,
                       _ b: Matrix) -> Bool
  {
    (0 ..< 4).allSatisfy { Akari.Math.distance(a[$0], b[$0]) < 1e-9 }
  }

  @Test("matrices take the same space as the ones the shaders read")
  func layout()
  {
    #expect(MemoryLayout<Akari.Math.Float4x4>.stride == 64)
    #expect(MemoryLayout<Akari.Math.Float3x3>.stride == 48)
    #expect(MemoryLayout<Akari.Math.QuaternionFloat>.stride == 16)
  }

  @Test("a matrix moves points by its last column")
  func translation()
  {
    var move = Matrix.identity
    move.columns.3 = SIMD4(1, 2, 3, 1)

    #expect(move * SIMD4(5, 5, 5, 1) == SIMD4(6, 7, 8, 1))
    #expect(move * SIMD4(5, 5, 5, 0) == SIMD4(5, 5, 5, 0))
  }

  @Test("rows and columns are each other's transpose")
  func transpose()
  {
    #expect(matrix.columns.3 == SIMD4(3, -2, 5, 1))
    #expect(matrix.transpose.columns.0 == SIMD4(2, 0, 1, 3))
    #expect(matrix.transpose.transpose == matrix)
  }

  @Test("the right matrix of a product acts first")
  func productOrder()
  {
    let grow = Matrix(diagonal: SIMD4(2, 2, 2, 1))
    var move = Matrix.identity
    move.columns.3 = SIMD4(1, 0, 0, 1)

    #expect(move * grow * SIMD4(1, 1, 1, 1) == SIMD4(3, 2, 2, 1))
    #expect(grow * move * SIMD4(1, 1, 1, 1) == SIMD4(4, 2, 2, 1))
  }

  @Test("a matrix times its inverse is the identity")
  func inverse()
  {
    #expect(isClose(matrix * matrix.inverse, .identity))
    #expect(isClose(matrix.inverse * matrix, .identity))
    #expect(!Matrix(diagonal: SIMD4(1, 1, 0, 1)).inverse.isFinite)

    let linear = Linear(rows: [
      SIMD3(2, 0, 1),
      SIMD3(0, 1, 4),
      SIMD3(1, 0, 3),
    ])
    #expect(linear.determinant == 5)
    #expect(isClose(linear * (linear.inverse * SIMD3(1, 2, 3)), SIMD3(1, 2, 3)))
  }

  @Test("a quarter turn about y takes z onto x, as a quaternion and as a matrix")
  func turning()
  {
    let turn = Quaternion(angle: .pi / 2, axis: SIMD3(0, 1, 0))
    let z = SIMD3<Double>(0, 0, 1)

    #expect(isClose(turn.act(z), SIMD3(1, 0, 0)))
    #expect(isClose(Linear(turn) * z, SIMD3(1, 0, 0)))
    #expect(isClose((turn * turn).act(z), SIMD3(0, 0, -1)))
    #expect(Quaternion.identity.act(z) == z)
  }

  @Test("a turn survives going through a matrix, whichever axis it is about")
  func roundTrip()
  {
    let axes: [SIMD3<Double>] = [
      SIMD3(1, 0, 0),
      SIMD3(0, 1, 0),
      SIMD3(0, 0, 1),
      Akari.Math.unit(SIMD3(1, -2, 3)),
    ]
    let v = SIMD3<Double>(0.3, -1, 2)

    for axis in axes
    {
      for angle in stride(from: -3.1,
                          through: 3.1,
                          by: 0.31)
      {
        let turn = Quaternion(angle: angle, axis: axis)
        #expect(isClose(Quaternion(Linear(turn)).act(v), turn.act(v)))
      }
    }
  }

  @Test("the turn between two directions lands on the second, even when they are opposite")
  func between()
  {
    let from = Akari.Math.unit(SIMD3<Double>(1, 2, -1))
    let targets = [
      from,
      -from,
      Akari.Math.unit(SIMD3(-1, -2, 1.0001)),
      SIMD3(0, 0, 1),
    ]

    for to in targets
    {
      #expect(isClose(Quaternion(from: from, to: to).act(from), to))
    }
  }
}
