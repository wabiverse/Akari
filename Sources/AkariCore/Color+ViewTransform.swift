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
import LabGL

public extension Akari.Color
{
  /// The view transform that the tonemap pass applies.
  enum ViewTransform: String, Sendable, CaseIterable
  {
    /// Akari's default transform.
    case agx

    /// The older filmic transform, which is Narkowicz's ACES fit.
    case filmic

    /// The ACES 1.x RRT and ODT.
    case aces

    /// Khronos PBR Neutral, which favors material accuracy over a cinematic look.
    case khronosPBRNeutral

    /// A fitted variant of the ACES 1 RRT.
    case acesGuy

    /// The fitted ACES curve by Stephen Hill.
    case acesHill

    /// Aldridge's filmic tone curve.
    case aldridge

    /// A hard clamp to [0, 1].
    case clamping

    /// The Day photographic operator.
    case day

    /// Drago's logarithmic mapping.
    case drago

    /// Durand and Dorsey's contrast preserving operator.
    case durandDorsey

    /// An exponential exposure curve.
    case exponential

    /// A pure exponentiation curve.
    case exponentiation

    /// Ferwerda's tone mapping.
    case ferwerda

    /// A pure gamma curve.
    case gamma

    /// Hable's filmic curve from Uncharted 2.
    case hable

    /// Hable's updated linear gamma fit.
    case hableUpdated

    /// Hejl and Burgess-Dawson's filmic fit.
    case hejlBurgessDawson

    /// A logarithmic exposure curve.
    case logarithmic

    /// Lottes' filmic curve.
    case lottes

    /// Reinhard division by the max component.
    case maxdivision

    /// Reinhard division by the mean value.
    case meanvalue

    /// The classic Reinhard operator.
    case reinhard

    /// Reinhard extended with a white point curve, in Devlin's version.
    case reinhardDevlin

    /// A brightness-aware variant of extended Reinhard.
    case reinhardExtended

    /// Schlick's rational approximation.
    case schlick

    /// Tony McMapface, a neutral transform that lets bright colors fade to white without shifting their hue.
    case tonyMcMapface

    /// Tumblin and Rushmeier's operator.
    case tumblinRushmeier

    /// Uchimura's tone curve.
    case uchimura

    /// Ward's scale-preserving operator.
    case ward

    /// sRGB with no tone curve, which is the same as Storm's default.
    case sRGB
  }
}

public extension Akari.Color.ViewTransform
{
  /// The tonemap switch value that shaders use.
  var uniform: GLenum
  {
    switch self
    {
      case .agx: GL_TONEMAP_AGX
      case .filmic: GL_TONEMAP_ACES_NARKOWICZ
      case .aces: GL_TONEMAP_ACES
      case .khronosPBRNeutral: GL_TONEMAP_KHRONOS_NEUTRAL
      case .acesGuy: GL_TONEMAP_ACES_GUY
      case .acesHill: GL_TONEMAP_ACES_HILL
      case .aldridge: GL_TONEMAP_ALDRIDGE
      case .clamping: GL_TONEMAP_CLAMPING
      case .day: GL_TONEMAP_DAY
      case .drago: GL_TONEMAP_DRAGO
      case .durandDorsey: GL_TONEMAP_DURAND_DORSEY
      case .exponential: GL_TONEMAP_EXPONENTIAL
      case .exponentiation: GL_TONEMAP_EXPONENTIATION
      case .ferwerda: GL_TONEMAP_FERWERDA
      case .gamma: GL_TONEMAP_GAMMA
      case .hable: GL_TONEMAP_HABLE
      case .hableUpdated: GL_TONEMAP_HABLE_UPDATED
      case .hejlBurgessDawson: GL_TONEMAP_HEJL_BURGESS_DAWSON
      case .logarithmic: GL_TONEMAP_LOGARITHMIC
      case .lottes: GL_TONEMAP_LOTTES
      case .maxdivision: GL_TONEMAP_MAXDIVISION
      case .meanvalue: GL_TONEMAP_MEANVALUE
      case .reinhard: GL_TONEMAP_REINHARD
      case .reinhardDevlin: GL_TONEMAP_REINHARD_DEVLIN
      case .reinhardExtended: GL_TONEMAP_REINHARD_EXTENDED
      case .schlick: GL_TONEMAP_SCHLICK
      case .tonyMcMapface: GLenum(GL_TONEMAP_TONY_MC_MAPFACE)
      case .tumblinRushmeier: GL_TONEMAP_TUMBLIN_RUSHMEIER
      case .uchimura: GL_TONEMAP_UCHIMURA
      case .ward: GL_TONEMAP_WARD
      case .sRGB: GL_TONEMAP_SRGB
    }
  }
}

extension Akari.Color.ViewTransform: CustomStringConvertible
{
  /// The label that pickers and the HUD show.
  public var description: String
  {
    switch self
    {
      case .agx: "AgX"
      case .filmic: "Filmic"
      case .aces: "ACES"
      case .khronosPBRNeutral: "PBR Neutral"
      case .sRGB: "Standard (sRGB)"
      case .acesGuy: "ACES Guy"
      case .acesHill: "ACES Hill"
      case .aldridge: "Aldridge"
      case .clamping: "Clamping"
      case .day: "Day"
      case .drago: "Drago"
      case .durandDorsey: "Durand–Dorsey"
      case .exponential: "Exponential"
      case .exponentiation: "Exponentiation"
      case .ferwerda: "Ferwerda"
      case .gamma: "Gamma"
      case .hable: "Hable"
      case .hableUpdated: "Hable Updated"
      case .hejlBurgessDawson: "Hejl–Burgess–Dawson"
      case .logarithmic: "Logarithmic"
      case .lottes: "Lottes"
      case .maxdivision: "Max Division"
      case .meanvalue: "Mean Value"
      case .reinhard: "Reinhard"
      case .reinhardDevlin: "Reinhard Devlin"
      case .reinhardExtended: "Reinhard Extended"
      case .schlick: "Schlick"
      case .tonyMcMapface: "Tony McMapface"
      case .tumblinRushmeier: "Tumblin–Rushmeier"
      case .uchimura: "Uchimura"
      case .ward: "Ward"
    }
  }
}

public extension Akari.Color.ViewTransform
{
  /// Creates a view transform from its name, as a stage's color management carries it.
  init?(transformName: String)
  {
    switch transformName
    {
      case "AgX": self = .agx
      case "Standard": self = .clamping
      case "Filmic": self = .filmic
      case "ACES",
           "ACES 1.0 - SDR Video",
           "ACES 1.0 SDR-video",
           "ACES 1.0 - SDR Cinema": self = .aces
      case "Khronos PBR Neutral": self = .khronosPBRNeutral
      case "Tony McMapface": self = .tonyMcMapface
      case "sRGB",
           "Standard (sRGB)": self = .sRGB
      default: return nil
    }
  }
}
