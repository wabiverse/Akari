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
import HydraKit

extension Kraken
{
  /// The material tab layout of a pxr surface. It shows only what akari shades, one panel per lobe in the order a look
  /// is usually built, and a panel opens by itself once its lobe adds something.
  enum PxrSurfaceLayout
  {
    /// one lobe panel and the inputs it shows
    struct Lobe
    {
      /// the title of the panel, which is the page name pxr surface uses for the lobe
      let title: String
      /// the input that picks artistic or physical fresnel, when the lobe has one
      var fresnel: String?
      /// the inputs shown when the fresnel is artistic
      var artistic: [String] = []
      /// the inputs shown when the fresnel is physical
      var physical: [String] = []
      /// the inputs shown whatever the fresnel is
      var inputs: [String] = []
      /// the inputs that turn the lobe on once any of them is above zero, which opens the panel
      var switches: [String] = []
      /// whether the panel is always open
      var alwaysOpen = false
    }

    /// The lobes from the base up to the coat, then light through the surface, then what sits on top.
    static let lobes: [Lobe] = [
      Lobe(title: "Diffuse",
           inputs: [
             "diffuseColor",
             "diffuseGain",
             "diffuseRoughness",
             "diffuseExponent",
           ],
           alwaysOpen: true),
      Lobe(title: "Primary Specular",
           fresnel: "specularFresnelMode",
           artistic: [
             "specularFaceColor",
             "specularEdgeColor",
           ],
           physical: [
             "specularIor",
             "specularExtinctionCoeff",
           ],
           inputs: [
             "specularRoughness",
             "specularAnisotropy",
             "specularModelType",
             "specularFresnelShape",
             "specularEnergyCompensation",
           ],
           alwaysOpen: true),
      Lobe(title: "Rough Specular",
           fresnel: "roughSpecularFresnelMode",
           artistic: [
             "roughSpecularFaceColor",
             "roughSpecularEdgeColor",
           ],
           physical: [
             "roughSpecularIor",
             "roughSpecularExtinctionCoeff",
           ],
           inputs: [
             "roughSpecularRoughness",
             "roughSpecularAnisotropy",
             "roughSpecularModelType",
             "roughSpecularFresnelShape",
           ],
           switches: [
             "roughSpecularFaceColor",
             "roughSpecularEdgeColor",
           ]),
      Lobe(title: "Clear Coat",
           fresnel: "clearcoatFresnelMode",
           artistic: [
             "clearcoatFaceColor",
             "clearcoatEdgeColor",
           ],
           physical: [
             "clearcoatIor",
             "clearcoatExtinctionCoeff",
           ],
           inputs: [
             "clearcoatRoughness",
             "clearcoatAnisotropy",
             "clearcoatModelType",
             "clearcoatFresnelShape",
             "clearcoatEnergyCompensation",
           ],
           switches: [
             "clearcoatFaceColor",
             "clearcoatEdgeColor",
           ]),
      Lobe(title: "Glass",
           inputs: [
             "refractionGain",
             "reflectionGain",
             "refractionColor",
             "glassRoughness",
             "glassIor",
             "thinGlass",
           ],
           switches: [
             "refractionGain",
             "reflectionGain",
           ]),
      Lobe(title: "Subsurface",
           inputs: [
             "subsurfaceGain",
             "subsurfaceColor",
           ],
           switches: ["subsurfaceGain"]),
      Lobe(title: "Single Scatter",
           inputs: [
             "singlescatterGain",
             "singlescatterColor",
             "singlescatterMfpColor",
             "singlescatterDirectionality",
           ],
           switches: ["singlescatterGain"]),
      Lobe(title: "Fuzz",
           inputs: [
             "fuzzGain",
             "fuzzColor",
             "fuzzConeAngle",
           ],
           switches: ["fuzzGain"]),
      Lobe(title: "Iridescence",
           inputs: [
             "iridescenceFaceGain",
             "iridescenceEdgeGain",
             "iridescenceFresnelShape",
             "iridescenceMode",
             "iridescencePrimaryColor",
             "iridescenceSecondaryColor",
             "iridescenceRoughness",
             "iridescenceCurve",
             "iridescenceScale",
             "iridescenceFlip",
             "iridescenceThickness",
           ],
           switches: [
             "iridescenceFaceGain",
             "iridescenceEdgeGain",
           ]),
      Lobe(title: "Glow",
           inputs: [
             "glowGain",
             "glowColor",
           ],
           switches: ["glowGain"]),
      Lobe(title: "Globals",
           inputs: [
             "bumpNormal",
             "presence",
             "irradianceTint",
           ]),
    ]

    /// The labels that read better than the ones the definition gives, keyed by input name.
    static let labels: [String: String] = [
      "specularFresnelMode": "Fresnel",
      "roughSpecularFresnelMode": "Fresnel",
      "clearcoatFresnelMode": "Fresnel",
      "specularModelType": "Highlight",
      "roughSpecularModelType": "Highlight",
      "clearcoatModelType": "Highlight",
      "specularIor": "IOR",
      "roughSpecularIor": "IOR",
      "clearcoatIor": "IOR",
      "glassIor": "IOR",
      "specularExtinctionCoeff": "Extinction",
      "roughSpecularExtinctionCoeff": "Extinction",
      "clearcoatExtinctionCoeff": "Extinction",
      "specularFresnelShape": "Fresnel Exponent",
      "roughSpecularFresnelShape": "Fresnel Exponent",
      "clearcoatFresnelShape": "Fresnel Exponent",
      "iridescenceFresnelShape": "Fresnel Exponent",
      "specularEnergyCompensation": "Energy Compensation",
      "clearcoatEnergyCompensation": "Energy Compensation",
      "iridescenceFaceGain": "Face Gain",
      "iridescenceEdgeGain": "Edge Gain",
      "singlescatterMfpColor": "Mean Free Path Color",
      "refractionGain": "Refraction",
      "reflectionGain": "Reflection",
      "refractionColor": "Color",
      "irradianceTint": "Irradiance Tint",
    ]

    /// The inputs that only make sense between two values, which get a slider.
    private static let ranges: [String: ClosedRange<Double>] = [
      "fuzzConeAngle": 0 ... 20,
      "specularAnisotropy": -1 ... 1,
      "roughSpecularAnisotropy": -1 ... 1,
      "clearcoatAnisotropy": -1 ... 1,
    ]

    static func range(of input: Tf.Token) -> ClosedRange<Double>?
    {
      let namespace = Tf.Token.inputs.string
      guard input.string.hasPrefix(namespace) else { return nil }

      return ranges[String(input.string.dropFirst(namespace.count))]
    }

    /// physical fresnel reads an index of refraction where artistic reads face and edge colors
    static let physicalFresnel = 1.0
  }
}

extension Kraken.Inspector
{
  /// The pxr surface inputs on their lobe panels, with the fresnel inputs that the picked mode does not use left out.
  var pxrSurfacePages: [Page]
  {
    let namespace = Tf.Token.inputs.string
    func index(_ name: String) -> Int?
    {
      inputs.firstIndex { $0.name.string == namespace + name }
    }

    /// a lobe is on once a switch has a value above zero in any channel
    func on(_ name: String) -> Bool
    {
      guard let i = index(name) else { return false }

      let field = inputs[i]
      return field.components == 3 ? field.values.max() > 0 : field.values.x > 0
    }

    var pages: [Page] = []
    for lobe in Kraken.PxrSurfaceLayout.lobes
    {
      var shown: [String] = []
      var physical = false
      if let fresnel = lobe.fresnel, let i = index(fresnel)
      {
        physical = inputs[i].values.x == Kraken.PxrSurfaceLayout.physicalFresnel
        shown.append(fresnel)
        shown += physical ? lobe.physical : lobe.artistic
      }
      shown += lobe.inputs

      let listed = shown.compactMap(index)
      guard !listed.isEmpty else { continue }

      // a physical fresnel always reflects, so its lobe counts as on
      let expanded = lobe.alwaysOpen
        || (lobe.fresnel != nil
          && physical
          && !lobe.switches.isEmpty)
        || lobe.switches.contains(where: on)
      pages.append(Page(title: lobe.title,
                        inputs: listed,
                        expanded: expanded))
    }

    return pages
  }
}
