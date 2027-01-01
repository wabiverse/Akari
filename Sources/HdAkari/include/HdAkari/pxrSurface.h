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

#ifndef HDAKARI_PXR_SURFACE_H
#define HDAKARI_PXR_SURFACE_H

#if __has_include(<pxr/pxrns.h>)
# include <pxr/pxrns.h>
# include <Gf/vec3f.h>
# include <Gf/vec4f.h>
# include <Tf/token.h>
# include <Vt/value.h>
#else
# include <pxr/pxr.h>
# include <pxr/base/gf/vec3f.h>
# include <pxr/base/gf/vec4f.h>
# include <pxr/base/tf/token.h>
# include <pxr/base/vt/value.h>
#endif

#include "HdAkari/api.h"

#include <algorithm>
#include <array>
#include <cmath>

PXR_NAMESPACE_OPEN_SCOPE

/// The lobes of a `PxrSurface` as the lighting pass reads them, in rows of four floats. The rows hold what one base color,
/// metallic and roughness can't.
struct HdAkariLobes
{
  static constexpr int kRows = 15;

  enum Row
  {
    /// The fuzz color and its spread.
    Fuzz,
    /// The specular edge color and the exponent of its Fresnel curve, which is above zero for every `PxrSurface`.
    Edge,
    /// The face color and roughness of a second specular lobe, whose roughness is zero without one.
    RoughFace,
    RoughEdge,
    /// The hue, saturation, value and gain of the iridescence facing the eye, and then at a glance.
    IridescenceFace,
    IridescenceEdge,
    /// The iridescence's roughness, curve, number of rainbows and film thickness in nanometers.
    IridescenceShape,
    /// The coat's face and edge colors, with its Fresnel exponent and its energy compensation.
    CoatFace,
    CoatEdge,
    /// The diffuse's Oren Nayar variance and exponent, the specular's energy compensation and the iridescence's exponent.
    Diffuse,
    /// The anisotropy of the specular, the rough specular and the coat, then which of the three have GGX's wide tails as
    /// the bits one, two and four.
    Grain,
    /// What a hair reflects off its face and the cone of it in radians, which is zero on everything but hair.
    HairFace,
    /// What bounces once inside a hair, and what goes straight through it, each with its cone.
    HairInside,
    HairThrough,
    /// The tilt of a hair's scales in radians, what it reflects facing the eye, and the gain and width of its glints.
    HairShape,
  };

  std::array<GfVec4f, kRows> rows = {};

  bool operator==(HdAkariLobes const &other) const { return rows == other.rows; }
  bool IsOn() const { return rows[Edge][3] > 0.0f; }

  /// What tints the light inside of a hair, as the exponent of its `Edge`. A plain surface never goes above five.
  enum HairTint
  {
    OwnColor = 5,
    ColorMap = 6,
    DisplayColor = 7,
  };

  bool IsHair() const { return rows[HairFace][3] > 0.0f; }

  /// Whether any highlight is drawn out along the surface's uvs. Hair that takes its color from the prim needs no uvs,
  /// since its strands know which way they grow.
  bool IsBrushed() const
  {
    GfVec4f const &grain = rows[Grain];
    return (IsHair() && rows[Edge][3] < DisplayColor) || grain[0] != 0.0f || grain[1] != 0.0f || grain[2] != 0.0f;
  }
};

/// Packs how glass bends light into one number: its index of refraction, with four added for a thin sheet that bends
/// nothing, eight for one that reflects nothing, and sixteen for every step of its roughness.
inline float HdAkariGlassCode(float ior, bool isThin, bool reflects, float roughness)
{
  // what shows through is only as rough as the glass itself, however rough the lobes on top of it are
  const float rough = std::round(std::clamp(roughness, 0.0f, 1.0f) * 31.0f);
  return std::clamp(ior, 1.0f, 3.9f) + (isThin ? 4.0f : 0.0f) + (reflects ? 0.0f : 8.0f) + 16.0f * rough;
}

/// The `PxrSurface` inputs that shape its look, at their default values.
struct HdAkariPxrSurface
{
  float diffuseGain = 1.0f;
  float diffuseRoughness = 0.0f;
  float diffuseExponent = 1.0f;
  GfVec3f diffuseColor = GfVec3f(0.18f);
  GfVec3f irradianceTint = GfVec3f(1.0f);

  int specularFresnelMode = 0;
  GfVec3f specularFaceColor = GfVec3f(0.0f);
  GfVec3f specularEdgeColor = GfVec3f(0.0f);
  GfVec3f specularIor = GfVec3f(1.5f);
  GfVec3f specularExtinctionCoeff = GfVec3f(0.0f);
  int specularModelType = 0;
  float specularRoughness = 0.2f;
  float specularAnisotropy = 0.0f;
  float specularFresnelShape = 5.0f;
  float specularEnergyCompensation = 0.0f;

  int roughSpecularFresnelMode = 0;
  GfVec3f roughSpecularFaceColor = GfVec3f(0.0f);
  GfVec3f roughSpecularEdgeColor = GfVec3f(0.0f);
  GfVec3f roughSpecularIor = GfVec3f(1.5f);
  GfVec3f roughSpecularExtinctionCoeff = GfVec3f(0.0f);
  int roughSpecularModelType = 0;
  float roughSpecularRoughness = 0.6f;
  float roughSpecularAnisotropy = 0.0f;
  float roughSpecularFresnelShape = 5.0f;

  int clearcoatFresnelMode = 0;
  GfVec3f clearcoatFaceColor = GfVec3f(0.0f);
  GfVec3f clearcoatEdgeColor = GfVec3f(0.0f);
  GfVec3f clearcoatIor = GfVec3f(1.5f);
  GfVec3f clearcoatExtinctionCoeff = GfVec3f(0.0f);
  int clearcoatModelType = 0;
  float clearcoatRoughness = 0.0f;
  float clearcoatAnisotropy = 0.0f;
  float clearcoatFresnelShape = 5.0f;
  float clearcoatEnergyCompensation = 0.0f;

  int iridescenceMode = 0;
  int iridescenceFlip = 0;
  float iridescenceFaceGain = 0.0f;
  float iridescenceEdgeGain = 0.0f;
  float iridescenceFresnelShape = 5.0f;
  float iridescenceRoughness = 0.2f;
  float iridescenceCurve = 1.0f;
  float iridescenceScale = 1.0f;
  float iridescenceThickness = 800.0f;
  GfVec3f iridescencePrimaryColor = GfVec3f(1.0f, 0.0f, 0.0f);
  GfVec3f iridescenceSecondaryColor = GfVec3f(0.0f, 0.0f, 1.0f);

  float fuzzGain = 0.0f;
  GfVec3f fuzzColor = GfVec3f(1.0f);
  float fuzzConeAngle = 8.0f;

  float subsurfaceGain = 0.0f;
  GfVec3f subsurfaceColor = GfVec3f(0.830f, 0.791f, 0.753f);
  float singlescatterGain = 0.0f;
  GfVec3f singlescatterColor = GfVec3f(0.830f, 0.791f, 0.753f);
  float singlescatterDirectionality = 0.0f;
  GfVec3f singlescatterMfpColor = GfVec3f(0.851f, 0.557f, 0.395f);

  float refractionGain = 0.0f;
  float reflectionGain = 0.0f;
  GfVec3f refractionColor = GfVec3f(1.0f);
  float glassRoughness = 0.1f;
  float glassIor = 1.5f;
  int thinGlass = 0;

  float glowGain = 0.0f;
  GfVec3f glowColor = GfVec3f(1.0f);
  float presence = 1.0f;
};

/// A `PxrSurface` look in Akari's metallic roughness model.
struct HdAkariSurfaceLook
{
  GfVec3f color = GfVec3f(0.18f);
  float metallic = 0.0f;
  float roughness = 0.2f;
  float opacity = 1.0f;
  /// below what opacity the surface is cut away, or zero when it isn't cut
  float opacityThreshold = 0.0f;
  GfVec3f emissive = GfVec3f(0.0f);
  /// What the surface reflects facing the eye while it is not a metal, which is four percent for most things.
  GfVec3f specular = GfVec3f(0.04f);
  /// whether a clear coat lies over the base, which the shading draws as a lobe of its own
  bool coated = false;
  /// the roughness of the coat lobe, while roughness stays the base roughness under it
  float coatRoughness = 0.0f;
  /// the color that the fibers of a cloth light up in where it turns away, which the shading draws as a lobe of its own
  GfVec3f fuzz = GfVec3f(0.0f);
  /// how far that light reaches in from the edges, as a sheen's roughness, or below zero the cone of standing hairs in
  /// radians
  float fuzzSpread = 0.5f;
  /// how glass bends and reflects, as `HdAkariGlassCode` packs it, or zero when it is not glass
  float glass = 0.0f;
  /// the lobes the shading draws one by one, or none on glass, which folds them all together
  HdAkariLobes lobes;
};

/// Sets the input named `name` from `value`. Returns false when it isn't an input that shapes the look.
HDAKARI_API bool HdAkariSetPxrSurfaceInput(HdAkariPxrSurface &surface, TfToken const &name, VtValue const &value);

/// returns whether akari shades the input named name, which the materials panel lists
HDAKARI_API bool HdAkariPxrSurfaceShades(TfToken const &name);

/// Layers the coat, specular, glass, fuzz, subsurface and diffuse lobes down onto one base color, metallic and
/// roughness.
HDAKARI_API HdAkariSurfaceLook HdAkariApproximatePxrSurface(HdAkariPxrSurface const &surface);

PXR_NAMESPACE_CLOSE_SCOPE

#endif // HDAKARI_PXR_SURFACE_H
