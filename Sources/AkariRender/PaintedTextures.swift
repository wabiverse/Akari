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

public extension Akari
{
  /// The pictures that are being painted on, which the material atlas takes in place of their files.
  final class PaintedTextures: @unchecked Sendable
  {
    /// A part of a picture that changed, with its rows from the top down.
    public struct Patch: Sendable
    {
      let file: String
      let width: Int
      let height: Int
      let x: Int
      let y: Int
      let columns: Int
      let rows: Int
      let texels: [SIMD4<UInt8>]

      public init(file: String,
                  width: Int,
                  height: Int,
                  x: Int,
                  y: Int,
                  columns: Int,
                  rows: Int,
                  texels: [SIMD4<UInt8>])
      {
        self.file = file
        self.width = width
        self.height = height
        self.x = x
        self.y = y
        self.columns = columns
        self.rows = rows
        self.texels = texels
      }
    }

    public static let shared = PaintedTextures()

    private let lock = NSLock()
    private var patches: [Patch] = []
    /// The pictures the atlas has all of.
    private var known: Set<String> = []

    public func submit(_ patch: Patch)
    {
      lock.withLock
      {
        known.insert(patch.file)
        patches.append(patch)
      }
    }

    /// Whether all of a picture was submitted before. The first patch of one has to cover it.
    public func holds(_ file: String) -> Bool
    {
      lock.withLock { known.contains(file) }
    }

    /// Lets go of all paint, so that pictures are read from their files again.
    public func clear()
    {
      lock.withLock
      {
        known = []
        patches = []
      }
      Pixar.HdAkariForgetPaint()
    }

    /// Whether paint is waiting for the next frame.
    var isWaiting: Bool
    {
      lock.withLock { !patches.isEmpty }
    }

    /// Bakes what was painted since the last frame into the atlas.
    func bake(into atlas: Pixar.HdAkariTextureAtlas)
    {
      let waiting = lock.withLock
      {
        defer { patches = [] }
        return patches
      }
      for patch in waiting
      {
        patch.texels.withUnsafeBytes
        { raw in
          guard let texels = raw.bindMemory(to: UInt8.self).baseAddress else { return }

          atlas.Paint(std.string(patch.file),
                      texels,
                      Int32(patch.width),
                      Int32(patch.height),
                      Pixar.HdAkariAtlasRegion(x: Int32(patch.x),
                                               y: Int32(patch.y),
                                               width: Int32(patch.columns),
                                               height: Int32(patch.rows)))
        }
      }
    }
  }
}
