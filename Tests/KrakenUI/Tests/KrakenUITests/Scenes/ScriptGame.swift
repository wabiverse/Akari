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

import Kraken

/// slides along x by setting its position every frame
final class Slide: Behavior
{
  static let name = "Slide"

  private let entity: Entity

  init(_ entity: Entity)
  {
    self.entity = entity
  }

  func update(_ frame: Frame)
  {
    entity.position.x += 2 * frame.delta
  }
}

/// turns around y, which is the axis whose angles read back differently past 90 degrees
final class Spin: Behavior
{
  static let name = "Spin"

  private let entity: Entity

  init(_ entity: Entity)
  {
    self.entity = entity
  }

  func update(_ frame: Frame)
  {
    entity.turn(by: Vec3(0, 90 * frame.delta, 0))
  }
}

let plain = game["/World/Plain"]
let turned = game["/World/Turned"]
let away = game["/World/Away"]
let stand = Vec3(6, 1, 0)

game.register(Slide.self)
game.register(Spin.self)
game.run
{ frame in
  let course = Vec3(0, 0, -1)
  plain.drive(along: course, at: 2)
  turned.drive(along: course, at: 2)
  turned.rotation = Vec3(0, 40 * frame.time, 0)

  // it is taken down under the ground for two seconds and then stood back where it was
  if frame.time < 2
  {
    away.position = stand + Vec3(0, -20, 0)
  }
  else if frame.time - frame.delta < 2
  {
    away.position = stand
    away.velocity = .zero
  }
}
