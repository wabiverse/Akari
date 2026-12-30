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
import HdAkari
import HydraKit

extension Kraken
{
  /// The material tab layout of a hair shader, which shows what akari shades on a panel for each path light takes.
  enum HairShaderLayout
  {
    /// one input as the tab shows it until something is authored
    struct Input
    {
      let name: String
      let label: String
      let page: String
      /// its default, with three numbers for a color
      let standard: [Double]
      var range: ClosedRange<Double>?
    }

    /// the shader's identifier in a stage
    static let identifier = "PxrMarschnerHair"

    static let inputs: [Input] = [
      Input(name: "diffuseColor",
            label: "Color",
            page: "Body",
            standard: [
              0.18,
              0.18,
              0.18,
            ]),
      Input(name: "diffuseGain",
            label: "Gain",
            page: "Body",
            standard: [
              0,
            ],
            range: 0 ... 1),
      Input(name: "specularColorR",
            label: "Color",
            page: "Surface Highlight",
            standard: [
              1,
              1,
              1,
            ]),
      Input(name: "specularGainR",
            label: "Gain",
            page: "Surface Highlight",
            standard: [
              1,
            ],
            range: 0 ... 4),
      Input(name: "specularConeAngleR",
            label: "Cone Angle",
            page: "Surface Highlight",
            standard: [
              8,
            ],
            range: 1 ... 45),
      Input(name: "specularColorTRT",
            label: "Color",
            page: "Inner Highlight",
            standard: [
              0.4,
              0.4,
              0.4,
            ]),
      Input(name: "specularGainTRT",
            label: "Gain",
            page: "Inner Highlight",
            standard: [
              1,
            ],
            range: 0 ... 4),
      Input(name: "specularConeAngleTRT",
            label: "Cone Angle",
            page: "Inner Highlight",
            standard: [
              8,
            ],
            range: 1 ... 45),
      Input(name: "specularGainGLINTS",
            label: "Glint Gain",
            page: "Inner Highlight",
            standard: [
              1,
            ],
            range: 0 ... 4),
      Input(name: "specularGlintWidth",
            label: "Glint Width",
            page: "Inner Highlight",
            standard: [
              10,
            ],
            range: 1 ... 45),
      Input(name: "specularColorTT",
            label: "Color",
            page: "Light Through",
            standard: [
              0.4,
              0.4,
              0.4,
            ]),
      Input(name: "specularGainTT",
            label: "Gain",
            page: "Light Through",
            standard: [
              1,
            ],
            range: 0 ... 4),
      Input(name: "specularConeAngleTT",
            label: "Cone Angle",
            page: "Light Through",
            standard: [
              8,
            ],
            range: 1 ... 45),
      Input(name: "specularOffset",
            label: "Scale Tilt",
            page: "Hair",
            standard: [
              -3,
            ],
            range: -10 ... 10),
      Input(name: "specularIor",
            label: "IOR",
            page: "Hair",
            standard: [
              1.55,
            ]),
      Input(name: "presence",
            label: "Presence",
            page: "Hair",
            standard: [
              1,
            ],
            range: 0 ... 1),
      Input(name: "glowGain",
            label: "Gain",
            page: "Glow",
            standard: [
              0,
            ]),
      Input(name: "glowColor",
            label: "Color",
            page: "Glow",
            standard: [
              0,
              0,
              0,
            ]),
    ]

    static func range(of input: Tf.Token) -> ClosedRange<Double>?
    {
      let namespace = Tf.Token.inputs.string
      return inputs.first { namespace + $0.name == input.string }?.range
    }
  }
}

extension Kraken.SceneEdit
{
  /// Whether `shader` scatters light as hair does.
  nonisolated static func isHair(_ shader: Pixar.UsdShadeShader) -> Bool
  {
    var id = Tf.Token()
    return shader.GetPrim().isValid
      && shader.GetShaderId(&id)
      && id.string == Kraken.HairShaderLayout.identifier
  }

  /// Turns the shader at `path` into a hair shader, or back into a surface. What both have in common stays as it is.
  @discardableResult
  nonisolated static func setHair(_ stage: UsdStage,
                                  _ path: String,
                                  _ on: Bool) -> Bool
  {
    Kraken.Authoring.edit(stage, path)
    { prim, _ in
      let id = on ? Tf.Token(Kraken.HairShaderLayout.identifier) : UsdShade.Shader.ShaderId.pxrSurface.getToken()
      return Pixar.UsdShadeShader(prim).SetShaderId(id)
    }
  }

  /// Returns the hair inputs in the order of their panels, at their defaults until they are authored.
  nonisolated static func hairInputs(of shader: Pixar.UsdShadeShader,
                                     described: (Pixar.UsdShadeInput) -> Attribute) -> [Attribute]
  {
    Kraken.HairShaderLayout.inputs.map
    { layout in
      let input = shader.GetInput(Tf.Token(layout.name))
      var attribute = input.IsDefined() ? described(input) : unset(layout)
      attribute.label = layout.label
      attribute.page = layout.page
      return attribute
    }
  }

  private nonisolated static func unset(_ layout: Kraken.HairShaderLayout.Input) -> Attribute
  {
    let isColor = layout.standard.count == 3
    return Attribute(name: Tf.Token(Tf.Token.inputs.string + layout.name),
                     isColor: isColor,
                     components: layout.standard.count,
                     values: isColor ? layout.standard : [
                       layout.standard[0],
                       0,
                       0,
                     ])
  }
}
