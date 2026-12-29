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
import AkariRender
import Foundation
import LatticeCore
import LatticeUSD

/// Many copies of one prim, held as a single lattice column and drawn as a single set of instances. A new frame writes
/// the column and the renderer's own buffer, so moving a million of them never touches the stage.
final class LatticeInstances: @unchecked Sendable
{
  typealias Placement = Kraken.Nodes.Placement
  typealias Matrix = Kraken.GameStage.Matrix

  /// The path of the prim that every instance draws.
  let prototype: String
  let count: Int

  private let store = LatticeStore()
  private let column = TypedColumn<InstanceXform>()
  private let lock = NSLock()
  /// Where the instancer stands, as rows.
  private var frame = Frame()

  /// This claims the prototype, so it has to run before the renderer first records it.
  init(prototype: String,
       count: Int)
  {
    self.prototype = prototype
    self.count = count

    store.register(InstanceXform.self) { [column] in column }
    for _ in 0 ..< count
    {
      _ = store.spawn(InstanceXform.identity)
    }

    Akari.LiveInstances.register(prototype: prototype, count: count)
    { [weak self] in
      self?.fill($0)
    }
  }

  deinit
  {
    Akari.LiveInstances.unregister(prototype: prototype)
  }

  /// Moves every instance to its place inside the instancer.
  func move(to places: [Placement],
            under world: Matrix)
  {
    guard places.count == count else { return }

    lock.withLock
    {
      frame = Frame(world)
      column.withUnsafeMutableBufferPointer
      { out in
        nonisolated(unsafe) let out = out
        Self.each(places.count) { out[$0] = InstanceXform(places[$0]) }
      }
      column.markWholeColumnChanged(tick: store.currentTick)
      store.advanceChangeTick()
    }

    if let base = Akari.LiveInstances.slot(prototype)?.base { fill(base) }
  }

  /// Writes the renderer's matrices from the column.
  private func fill(_ base: UnsafeMutableRawPointer)
  {
    lock.withLock
    {
      let frame = frame
      nonisolated(unsafe) let rows = base.assumingMemoryBound(to: SIMD4<Float>.self)
      column.withUnsafeBufferPointer
      { xforms in
        nonisolated(unsafe) let xforms = xforms
        Self.each(count) { frame.write(xforms[$0], to: rows + $0 * 4) }
      }
    }
  }

  private static func each(_ count: Int,
                           _ body: (Int) -> Void)
  {
    let stride = 4096
    Kraken.concurrently((count + stride - 1) / stride)
    { part in
      for i in part * stride ..< min((part + 1) * stride, count)
      {
        body(i)
      }
    }
  }
}

extension LatticeInstances
{
  /// A world matrix's rows, which turn a place inside the instancer into one in the world.
  private struct Frame
  {
    var x = SIMD4<Float>(1, 0, 0, 0)
    var y = SIMD4<Float>(0, 1, 0, 0)
    var z = SIMD4<Float>(0, 0, 1, 0)
    var origin = SIMD4<Float>(0, 0, 0, 1)

    init()
    {}

    init(_ world: Matrix)
    {
      func row(_ i: Int) -> SIMD4<Float>
      {
        SIMD4(SIMD4(world[i * 4],
                    world[i * 4 + 1],
                    world[i * 4 + 2],
                    world[i * 4 + 3]))
      }

      x = row(0)
      y = row(1)
      z = row(2)
      origin = row(3)
    }

    private func turned(_ v: SIMD3<Float>) -> SIMD4<Float>
    {
      x * v.x + y * v.y + z * v.z
    }

    /// Writes an instance as four rows, the way the renderer reads them.
    @inline(__always)
    func write(_ i: InstanceXform,
               to rows: UnsafeMutablePointer<SIMD4<Float>>)
    {
      let turn = Kraken.Nodes.Turn(parts: SIMD4(i.rx,
                                                i.ry,
                                                i.rz,
                                                i.rw))
      rows[0] = turned(turn.turning(SIMD3(i.sx, 0, 0)))
      rows[1] = turned(turn.turning(SIMD3(0, i.sy, 0)))
      rows[2] = turned(turn.turning(SIMD3(0, 0, i.sz)))
      rows[3] = turned(SIMD3(i.tx, i.ty, i.tz)) + origin
    }
  }
}

private extension InstanceXform
{
  init(_ place: Kraken.Nodes.Placement)
  {
    let turn = place.turn.parts
    self.init(tx: place.at.x,
              ty: place.at.y,
              tz: place.at.z,
              sx: place.size.x,
              sy: place.size.y,
              sz: place.size.z,
              rx: turn.x,
              ry: turn.y,
              rz: turn.z,
              rw: turn.w)
  }
}
