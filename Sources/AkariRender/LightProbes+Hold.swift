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

extension Akari.LightProbes
{
  /// Where the probes stand, and the key that tells one placement from another.
  struct Placement: Equatable
  {
    var overrides: [Override]
    var key: UInt64

    static func == (a: Placement,
                    b: Placement) -> Bool
    {
      a.key == b.key
    }

    /// Whether every place inside the volumes of `other` is inside this placement's volumes too.
    func covers(_ other: Placement) -> Bool
    {
      guard let theirs = other.volume else { return true }
      guard let mine = volume else { return false }

      return all(mine.min .<= theirs.min) && all(mine.max .>= theirs.max)
    }

    private var volume: (min: SIMD3<Float>, max: SIMD3<Float>)?
    {
      let volumes = overrides.filter { !$0.isSphere }
      guard let first = volumes.first else { return nil }

      return (min: volumes.reduce(first.min) { Akari.Math.min($0, $1.min) },
              max: volumes.reduce(first.max) { Akari.Math.max($0, $1.max) })
    }
  }

  /// What the probes were baked from, kept while the timeline plays or is scrubbed. The probes bake once, and again
  /// only for an edit, which is a change that arrives while the frame of the timeline stays the same.
  struct Hold
  {
    private(set) var placement: Placement
    private(set) var lamps: [Lamp]

    /// What the last frame would have baked from.
    private var seenPlacement: Placement
    private var seenLamps: [Lamp]
    private var time: Double

    init(placement: Placement,
         lamps: [Lamp],
         time: Double)
    {
      self.placement = placement
      self.lamps = lamps
      seenPlacement = placement
      seenLamps = lamps
      self.time = time
    }

    /// Takes in what this frame would bake from, and keeps what was baked unless the scene was edited.
    mutating func update(placement next: Placement,
                         lamps nextLamps: [Lamp],
                         time now: Double,
                         isPlaying: Bool)
    {
      let isStill = now == time && !isPlaying
      if isStill
      {
        // Still geometry that turned up outside the volume, like meshes that finished loading, has to be covered.
        if next != seenPlacement || !placement.covers(next) { placement = next }
        if nextLamps != seenLamps { lamps = nextLamps }
      }

      seenPlacement = next
      seenLamps = nextLamps
      time = now
    }
  }
}
