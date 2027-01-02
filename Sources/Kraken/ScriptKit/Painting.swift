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

import Foundation

/// A way to lay a mesh's uvs out.
public enum UVLayout: String, CaseIterable, Sendable
{
  /// Cuts the mesh along its seams and lays each part flat.
  case unwrap
  /// Cuts the mesh where it bends sharply.
  case smart
  case cube
  case cylinder
  case sphere
  /// As the viewport sees it.
  case view
  /// Every face across the whole picture.
  case reset
}

/// An input of a material that a picture can be painted for.
public enum PaintedInput: String, CaseIterable, Sendable
{
  case color = "diffuseColor"
  case roughness = "specularRoughness"
  case specular = "specularFaceColor"
  case normal = "bumpNormal"
  case presence
  case glow = "glowColor"
}

/// A brush that paints on pictures.
public enum PaintBrush: String, CaseIterable, Sendable
{
  case draw
  case soften
  case smear
  case fill
}

public extension Prim
{
  /// Lays the mesh's uvs out. `angle` is how far faces may bend apart before the smart layout cuts between them.
  @discardableResult
  func layOutUVs(_ how: UVLayout = .smart,
                 angle: Double = 66,
                 margin: Double = 0.005) -> Prim
  {
    Connection.shared.call("uv.layout", [
      "path": path,
      "how": how.rawValue,
      "angle": angle,
      "margin": margin,
    ])
    return self
  }

  /// Fills the picture with the mesh's islands.
  @discardableResult
  func packUVs(margin: Double = 0.005) -> Prim
  {
    Connection.shared.call("uv.pack", [
      "path": path,
      "margin": margin,
    ])
    return self
  }

  /// Saves the mesh's uvs as a picture of lines.
  @discardableResult
  func exportUVs(to file: String,
                 size: Int = 1024) -> Prim
  {
    Connection.shared.call("uv.export", [
      "path": path,
      "file": file,
      "size": size,
    ])
    return self
  }

  /// Draws a stroke on the picture of one of the mesh's material inputs, which is made first when there is none. The
  /// points and the radius count from 0 to 1 across the picture.
  @discardableResult
  func paint(_ input: PaintedInput = .color,
             with brush: PaintBrush = .draw,
             color: SIMD3<Double> = SIMD3(0.8, 0.1, 0.08),
             strength: Double = 1,
             radius: Double = 0.05,
             through points: [SIMD2<Double>]) -> Prim
  {
    Connection.shared.call("paint.slot", [
      "path": path,
      "input": input.rawValue,
    ])
    Connection.shared.call("paint.brush", [
      "tool": brush.rawValue,
      "color": [color.x, color.y, color.z],
      "strength": strength,
    ])
    Connection.shared.call("paint.stroke", [
      "points": points.map { [$0.x, $0.y] },
      "radius": radius,
    ])
    return self
  }
}

public extension Kraken
{
  /// Saves every picture that was painted on.
  static func savePictures()
  {
    Connection.shared.call("image.save", [:])
  }
}
