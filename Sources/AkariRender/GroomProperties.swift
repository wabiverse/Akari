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
import HydraKit

public extension Akari.Properties
{
  /// Hair groomed on a mesh, kept on the prim that holds its guides and strands. Lengths are in the units
  /// of the mesh, like the widths of the strands.
  struct Groom: Usd.Namespace
  {
    /// The mesh it grows on.
    public let scalp = Usd.RelationshipKey()
    /// The other meshes it rests on.
    public let bodies = Usd.RelationshipKey()
    /// The meshes whose joints its lengths follow, rather than the joints at its roots.
    public let follows = Usd.RelationshipKey()

    /// How many strands grow around each guide.
    public let strands = Usd.Property<Double?>()
    /// How thick a strand is at its root.
    public let width = Usd.Property<Double?>()
    /// How much of that thickness is left at the tip, from 0 to 1.
    public let tip = Usd.Property<Double?>()
    /// How much the strands around a guide draw together, from 0 to 1.
    public let clumping = Usd.Property<Double?>()
    /// How wide the locks are that the hair falls into, and how tightly, from 0 to 1.
    public let lockSize = Usd.Property<Double?>()
    public let parting = Usd.Property<Double?>()
    /// How far strands stray sideways at their tips.
    public let frizz = Usd.Property<Double?>()
    /// The radius of the curls.
    public let curl = Usd.Property<Double?>()
    /// How many turns the curls take.
    public let turns = Usd.Property<Double?>()
    /// How much shorter some strands are, from 0 to 1.
    public let unevenness = Usd.Property<Double?>()
    /// How many strands go their own way, from 0 to 1.
    public let flyaways = Usd.Property<Double?>()
    /// How far the hair thins out into short fine ones at the edge of where it grows, from 0 to 1.
    public let hairline = Usd.Property<Double?>()
    /// How much the strands differ in brightness, from 0 to 1.
    public let variation = Usd.Property<Double?>()
    /// The color at the roots and at the tips.
    public let rootColor = Usd.Property<Gf.Vec3f?>()
    public let tipColor = Usd.Property<Gf.Vec3f?>()

    /// On the guides, which strand of a braid each is woven into, or zero when it hangs loose.
    public let parts = Usd.Property<Akari.PointNumbers?>()

    public init()
    {}
  }
}
