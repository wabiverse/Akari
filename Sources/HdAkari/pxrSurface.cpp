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

#if __has_include(<pxr/pxrns.h>)
# include <pxr/pxrns.h>
# include <Tf/staticTokens.h>
# include <Gf/vec3d.h>
#else
# include <pxr/pxr.h>
# include <pxr/base/tf/staticTokens.h>
# include <pxr/base/gf/vec3d.h>
#endif

#include "HdAkari/pxrSurface.h"

#include <algorithm>
#include <cmath>

PXR_NAMESPACE_OPEN_SCOPE

TF_DEFINE_PRIVATE_TOKENS(_tokens,
  (clearcoatAnisotropy)
  (clearcoatEdgeColor)
  (clearcoatEnergyCompensation)
  (clearcoatExtinctionCoeff)
  (clearcoatFaceColor)
  (clearcoatFresnelMode)
  (clearcoatFresnelShape)
  (clearcoatIor)
  (clearcoatModelType)
  (clearcoatRoughness)
  (diffuseColor)
  (diffuseExponent)
  (diffuseGain)
  (diffuseRoughness)
  (fuzzColor)
  (fuzzConeAngle)
  (fuzzGain)
  (glassIor)
  (glassRoughness)
  (glowColor)
  (glowGain)
  (iridescenceCurve)
  (iridescenceEdgeGain)
  (iridescenceFaceGain)
  (iridescenceFlip)
  (iridescenceFresnelShape)
  (iridescenceMode)
  (iridescencePrimaryColor)
  (iridescenceRoughness)
  (iridescenceScale)
  (iridescenceSecondaryColor)
  (iridescenceThickness)
  (irradianceTint)
  (presence)
  (reflectionGain)
  (refractionColor)
  (refractionGain)
  (roughSpecularAnisotropy)
  (roughSpecularEdgeColor)
  (roughSpecularExtinctionCoeff)
  (roughSpecularFaceColor)
  (roughSpecularFresnelMode)
  (roughSpecularFresnelShape)
  (roughSpecularIor)
  (roughSpecularModelType)
  (roughSpecularRoughness)
  (singlescatterColor)
  (singlescatterDirectionality)
  (singlescatterGain)
  (singlescatterMfpColor)
  (specularAnisotropy)
  (specularEdgeColor)
  (specularEnergyCompensation)
  (specularExtinctionCoeff)
  (specularFaceColor)
  (specularFresnelMode)
  (specularFresnelShape)
  (specularIor)
  (specularModelType)
  (specularRoughness)
  (subsurfaceColor)
  (subsurfaceGain)
  (thinGlass)
);

namespace {

using Surface = HdAkariPxrSurface;

struct FloatInput { TfToken name; float Surface::*member; };
struct ColorInput { TfToken name; GfVec3f Surface::*member; };
struct ModeInput { TfToken name; int Surface::*member; };

bool Scalar(VtValue const &value, double &out)
{
  if (value.IsHolding<float>()) out = value.UncheckedGet<float>();
  else if (value.IsHolding<double>()) out = value.UncheckedGet<double>();
  else if (value.IsHolding<int>()) out = value.UncheckedGet<int>();
  else return false;

  return true;
}

GfVec3f Mul(GfVec3f const &a, GfVec3f const &b) { return GfVec3f(a[0] * b[0], a[1] * b[1], a[2] * b[2]); }
GfVec3f Mix(GfVec3f const &a, GfVec3f const &b, float t) { return a + (b - a) * t; }
float Saturate(float x) { return std::clamp(x, 0.0f, 1.0f); }
float MaxOf(GfVec3f const &c) { return std::max({c[0], c[1], c[2]}); }
GfVec3f Saturate(GfVec3f const &c) { return GfVec3f(Saturate(c[0]), Saturate(c[1]), Saturate(c[2])); }

float Brightness(GfVec3f const &c)
{
  return std::sqrt(0.299f * c[0] * c[0] + 0.587f * c[1] * c[1] + 0.114f * c[2] * c[2]);
}

float Reflectance(float n, float k)
{
  return ((n - 1.0f) * (n - 1.0f) + k * k) / ((n + 1.0f) * (n + 1.0f) + k * k);
}

/// Returns a specular lobe's color facing the eye. Physical mode tints its conductor Fresnel by the edge color.
GfVec3f FaceReflectance(int mode, GfVec3f const &face, GfVec3f const &edge, GfVec3f const &ior, GfVec3f const &k)
{
  if (mode == 0) return Saturate(face);

  return Saturate(Mul(GfVec3f(Reflectance(ior[0], k[0]), Reflectance(ior[1], k[1]), Reflectance(ior[2], k[2])), edge));
}

/// Returns the metallic whose base color reflects `specular` and scatters `diffuse`, following the Khronos specular
/// glossiness conversion.
float SolveMetallic(float diffuse, float specular, float oneMinusSpecular, float dielectric)
{
  if (specular < dielectric || dielectric <= 0.0f) return 0.0f;

  const float b = diffuse * oneMinusSpecular / (1.0f - dielectric) + specular - 2.0f * dielectric;
  const float c = dielectric - specular;
  return Saturate((-b + std::sqrt(std::max(b * b - 4.0f * dielectric * c, 0.0f))) / (2.0f * dielectric));
}

GfVec4f Row(GfVec3f const &rgb, float w) { return GfVec4f(rgb[0], rgb[1], rgb[2], w); }

GfVec3f HueSaturationValue(GfVec3f const &c)
{
  const float value = MaxOf(c);
  const float spread = value - std::min({c[0], c[1], c[2]});
  if (value <= 0.0f || spread <= 0.0f) return GfVec3f(0.0f, 0.0f, value);

  const float sixth = value == c[0] ? (c[1] - c[2]) / spread
                    : value == c[1] ? 2.0f + (c[2] - c[0]) / spread
                                    : 4.0f + (c[0] - c[1]) / spread;
  return GfVec3f((sixth < 0.0f ? sixth + 6.0f : sixth) / 6.0f, spread / value, value);
}

/// Writes the rainbow that sweeps from the primary color facing the eye to the secondary one at a glance. RenderMan
/// blends the two hues straight across the wheel, or the other way around it when flipped.
void SetIridescence(Surface const &s, HdAkariLobes &lobes)
{
  const float face = std::max(s.iridescenceFaceGain, 0.0f);
  if (face <= 0.0f && s.iridescenceEdgeGain <= 0.0f) return;

  const GfVec3f primary = HueSaturationValue(Saturate(s.iridescencePrimaryColor));
  GfVec3f secondary = HueSaturationValue(Saturate(s.iridescenceSecondaryColor));
  if (s.iridescenceFlip != 0) secondary[0] += secondary[0] > primary[0] ? -1.0f : 1.0f;

  lobes.rows[HdAkariLobes::IridescenceFace] = Row(primary, face);
  lobes.rows[HdAkariLobes::IridescenceEdge] = Row(secondary, std::max(s.iridescenceEdgeGain, face));
  lobes.rows[HdAkariLobes::IridescenceShape] =
    GfVec4f(std::clamp(s.iridescenceRoughness, 0.01f, 1.0f), std::max(s.iridescenceCurve, 0.01f),
            std::max(s.iridescenceScale, 0.0f), s.iridescenceMode == 0 ? 0.0f : std::max(s.iridescenceThickness, 1.0f));
}

}  // namespace

bool HdAkariSetPxrSurfaceInput(HdAkariPxrSurface &surface, TfToken const &name, VtValue const &value)
{
  static FloatInput const kFloats[] = {
    {_tokens->diffuseGain, &Surface::diffuseGain},
    {_tokens->specularRoughness, &Surface::specularRoughness},
    {_tokens->specularAnisotropy, &Surface::specularAnisotropy},
    {_tokens->roughSpecularRoughness, &Surface::roughSpecularRoughness},
    {_tokens->roughSpecularAnisotropy, &Surface::roughSpecularAnisotropy},
    {_tokens->clearcoatRoughness, &Surface::clearcoatRoughness},
    {_tokens->clearcoatAnisotropy, &Surface::clearcoatAnisotropy},
    {_tokens->iridescenceFaceGain, &Surface::iridescenceFaceGain},
    {_tokens->fuzzGain, &Surface::fuzzGain},
    {_tokens->fuzzConeAngle, &Surface::fuzzConeAngle},
    {_tokens->subsurfaceGain, &Surface::subsurfaceGain},
    {_tokens->singlescatterGain, &Surface::singlescatterGain},
    {_tokens->singlescatterDirectionality, &Surface::singlescatterDirectionality},
    {_tokens->refractionGain, &Surface::refractionGain},
    {_tokens->reflectionGain, &Surface::reflectionGain},
    {_tokens->glassRoughness, &Surface::glassRoughness},
    {_tokens->glassIor, &Surface::glassIor},
    {_tokens->glowGain, &Surface::glowGain},
    {_tokens->presence, &Surface::presence},
    {_tokens->diffuseRoughness, &Surface::diffuseRoughness},
    {_tokens->diffuseExponent, &Surface::diffuseExponent},
    {_tokens->specularFresnelShape, &Surface::specularFresnelShape},
    {_tokens->specularEnergyCompensation, &Surface::specularEnergyCompensation},
    {_tokens->roughSpecularFresnelShape, &Surface::roughSpecularFresnelShape},
    {_tokens->clearcoatFresnelShape, &Surface::clearcoatFresnelShape},
    {_tokens->clearcoatEnergyCompensation, &Surface::clearcoatEnergyCompensation},
    {_tokens->iridescenceEdgeGain, &Surface::iridescenceEdgeGain},
    {_tokens->iridescenceFresnelShape, &Surface::iridescenceFresnelShape},
    {_tokens->iridescenceRoughness, &Surface::iridescenceRoughness},
    {_tokens->iridescenceCurve, &Surface::iridescenceCurve},
    {_tokens->iridescenceScale, &Surface::iridescenceScale},
    {_tokens->iridescenceThickness, &Surface::iridescenceThickness},
  };

  static ColorInput const kColors[] = {
    {_tokens->diffuseColor, &Surface::diffuseColor},
    {_tokens->irradianceTint, &Surface::irradianceTint},
    {_tokens->specularFaceColor, &Surface::specularFaceColor},
    {_tokens->specularEdgeColor, &Surface::specularEdgeColor},
    {_tokens->specularIor, &Surface::specularIor},
    {_tokens->specularExtinctionCoeff, &Surface::specularExtinctionCoeff},
    {_tokens->roughSpecularFaceColor, &Surface::roughSpecularFaceColor},
    {_tokens->roughSpecularEdgeColor, &Surface::roughSpecularEdgeColor},
    {_tokens->roughSpecularIor, &Surface::roughSpecularIor},
    {_tokens->roughSpecularExtinctionCoeff, &Surface::roughSpecularExtinctionCoeff},
    {_tokens->clearcoatFaceColor, &Surface::clearcoatFaceColor},
    {_tokens->clearcoatEdgeColor, &Surface::clearcoatEdgeColor},
    {_tokens->clearcoatIor, &Surface::clearcoatIor},
    {_tokens->clearcoatExtinctionCoeff, &Surface::clearcoatExtinctionCoeff},
    {_tokens->iridescencePrimaryColor, &Surface::iridescencePrimaryColor},
    {_tokens->iridescenceSecondaryColor, &Surface::iridescenceSecondaryColor},
    {_tokens->fuzzColor, &Surface::fuzzColor},
    {_tokens->subsurfaceColor, &Surface::subsurfaceColor},
    {_tokens->singlescatterColor, &Surface::singlescatterColor},
    {_tokens->refractionColor, &Surface::refractionColor},
    {_tokens->glowColor, &Surface::glowColor},
    {_tokens->singlescatterMfpColor, &Surface::singlescatterMfpColor},
  };

  static ModeInput const kModes[] = {
    {_tokens->specularFresnelMode, &Surface::specularFresnelMode},
    {_tokens->specularModelType, &Surface::specularModelType},
    {_tokens->roughSpecularFresnelMode, &Surface::roughSpecularFresnelMode},
    {_tokens->roughSpecularModelType, &Surface::roughSpecularModelType},
    {_tokens->clearcoatFresnelMode, &Surface::clearcoatFresnelMode},
    {_tokens->clearcoatModelType, &Surface::clearcoatModelType},
    {_tokens->iridescenceMode, &Surface::iridescenceMode},
    {_tokens->thinGlass, &Surface::thinGlass},
    {_tokens->iridescenceFlip, &Surface::iridescenceFlip},
  };

  double x = 0.0;
  for (FloatInput const &input : kFloats) {
    if (input.name != name) continue;
    if (!Scalar(value, x)) return false;
    surface.*input.member = float(x);
    return true;
  }

  for (ModeInput const &input : kModes) {
    if (input.name != name) continue;
    if (!Scalar(value, x)) return false;
    surface.*input.member = int(std::lround(x));
    return true;
  }

  for (ColorInput const &input : kColors) {
    if (input.name != name) continue;
    if (value.IsHolding<GfVec3f>()) surface.*input.member = value.UncheckedGet<GfVec3f>();
    else if (value.IsHolding<GfVec3d>()) surface.*input.member = GfVec3f(value.UncheckedGet<GfVec3d>());
    else if (Scalar(value, x)) surface.*input.member = GfVec3f(float(x));
    else return false;

    return true;
  }

  return false;
}

bool HdAkariPxrSurfaceShades(TfToken const &name)
{
  static const TfToken kBumpNormal("bumpNormal");
  if (name == kBumpNormal) return true;

  HdAkariPxrSurface probe;
  return HdAkariSetPxrSurfaceInput(probe, name, VtValue(0.0f));
}

namespace {

/// Returns everything that scatters under the surface or off it. RenderMan adds these up, and none dims another.
GfVec3f Scattered(Surface const &s)
{
  // How much of the light that goes in comes back after one bounce, measured off RenderMan's balls.
  constexpr float once = 0.145f;

  // Henyey and Greenstein's share of it that turns back to the light's side, where most of what is seen is lit from.
  const float g = std::clamp(s.singlescatterDirectionality, -0.95f, 0.95f);
  const float back = (1.0f - g * g) / std::pow(1.0f + g * g + 1.4f * g, 1.5f);

  // The tint colors only the light that scatters under the surface, never the plain diffuse.
  const GfVec3f under = s.subsurfaceColor * std::max(s.subsurfaceGain, 0.0f)
                      + Mul(s.singlescatterColor, s.singlescatterMfpColor) * (once * back * std::max(s.singlescatterGain, 0.0f));
  return s.diffuseColor * std::max(s.diffuseGain, 0.0f) + Mul(under, s.irradianceTint);
}

/// Folds one specular color over the diffuse into a base color and metallic.
void SetBase(HdAkariSurfaceLook &look, GfVec3f const &diffuse, GfVec3f const &specular, float transmit)
{
  constexpr float eps = 1e-6f;
  const float oneMinusSpecular = 1.0f - MaxOf(specular);

  // A dielectric reflects at most a quarter facing the eye. Brighter than that, it is behaving as a metal. A surface
  // with no specular lobe turned on reflects nothing, not even at a glance, as in RenderMan.
  const float least = MaxOf(specular) <= 0.0f ? 0.0f : 0.01f;
  const GfVec3f dielectric(std::clamp(specular[0], least, 0.25f),
                           std::clamp(specular[1], least, 0.25f),
                           std::clamp(specular[2], least, 0.25f));
  const float level = Brightness(dielectric);
  look.specular = dielectric;
  look.metallic = SolveMetallic(Brightness(diffuse), Brightness(specular), oneMinusSpecular, level)
                * (1.0f - transmit);

  const float m = look.metallic;
  const GfVec3f fromDiffuse = diffuse * (oneMinusSpecular / (1.0f - level) / std::max(1.0f - m, eps));
  const GfVec3f fromSpecular = (specular - dielectric * (1.0f - m)) / std::max(m, eps);
  look.color = Saturate(Mix(fromDiffuse, fromSpecular, m * m));
}

/// Glass bends the light of everything behind it, so its lobes fold into one that rides on top.
void FoldGlass(Surface const &s, float transmit, GfVec3f const &primary, GfVec3f const &rough, GfVec3f const &coat,
               GfVec3f const &glass, HdAkariSurfaceLook &look)
{
  constexpr float eps = 1e-6f;
  const GfVec3f lobes[] = {coat, primary, rough, glass};
  const float roughnesses[] = {s.clearcoatRoughness, s.specularRoughness, s.roughSpecularRoughness, s.glassRoughness};

  GfVec3f specular(0.0f);
  float weight = 0.0f, roughness = 0.0f;
  for (int i = 0; i < 4; ++i) {
    specular += lobes[i];
    const float w = Brightness(lobes[i]);
    weight += w;
    roughness += w * roughnesses[i];
  }

  SetBase(look, Saturate(Scattered(s) * (1.0f - transmit)), Saturate(specular), transmit);
  look.color = Saturate(Mix(look.color, s.refractionColor, transmit));
  look.roughness = Saturate(weight > eps ? roughness / weight : 1.0f);
}

}  // namespace

HdAkariSurfaceLook HdAkariApproximatePxrSurface(HdAkariPxrSurface const &s)
{
  const GfVec3f coat = FaceReflectance(s.clearcoatFresnelMode, s.clearcoatFaceColor, s.clearcoatEdgeColor,
                                       s.clearcoatIor, s.clearcoatExtinctionCoeff);
  const GfVec3f primary = FaceReflectance(s.specularFresnelMode, s.specularFaceColor, s.specularEdgeColor,
                                          s.specularIor, s.specularExtinctionCoeff);
  const GfVec3f rough = FaceReflectance(s.roughSpecularFresnelMode, s.roughSpecularFaceColor, s.roughSpecularEdgeColor,
                                        s.roughSpecularIor, s.roughSpecularExtinctionCoeff);
  const float transmit = Saturate(s.refractionGain);
  const GfVec3f glass(Reflectance(s.glassIor, 0.0f) * std::max(Saturate(s.reflectionGain), transmit));

  HdAkariSurfaceLook look;
  look.opacity = Saturate(s.presence) * (1.0f - transmit);
  look.emissive = s.glowColor * std::max(s.glowGain, 0.0f);
  look.coatRoughness = Saturate(s.clearcoatRoughness);
  // RenderMan adds fuzz on top without a limit, so a gain past one keeps getting brighter
  look.fuzz = s.fuzzColor * std::max(s.fuzzGain, 0.0f);
  // RenderMan takes a cone of up to twenty degrees, and one of zero would be a rim too thin to see
  look.fuzzSpread = -GfDegreesToRadians(std::clamp(s.fuzzConeAngle, 1.0f, 20.0f));
  if (transmit > 0.0f) {
    FoldGlass(s, transmit, primary, rough, coat, glass, look);
    look.glass = HdAkariGlassCode(s.glassIor, s.thinGlass != 0, s.reflectionGain > 0.0f, s.glassRoughness);
    return look;
  }

  auto shaped = [](float exponent) { return std::max(exponent, 0.05f); };
  auto shows = [](GfVec3f const &face, GfVec3f const &edge) { return MaxOf(face) > 0.0f || MaxOf(edge) > 0.0f; };

  // A surface that scatters next to nothing is a metal, whose color is its reflection. Every other one keeps what it
  // scatters and what it reflects apart, since neither dims the other.
  const GfVec3f scattered = Saturate(Scattered(s));
  const bool isMetal = Brightness(scattered) < 0.04f * Brightness(primary);
  look.metallic = isMetal ? 1.0f : 0.0f;
  look.color = isMetal ? primary : scattered;
  look.specular = primary;
  look.roughness = Saturate(s.specularRoughness);
  look.coated = shows(coat, Saturate(s.clearcoatEdgeColor));

  HdAkariLobes &lobes = look.lobes;
  lobes.rows[HdAkariLobes::Edge] = Row(Saturate(s.specularEdgeColor), shaped(s.specularFresnelShape));

  // A reflection with nothing refracted is one more specular lobe, and takes the second one's place when that is free.
  const GfVec3f roughEdge = Saturate(s.roughSpecularEdgeColor);
  if (shows(rough, roughEdge)) {
    lobes.rows[HdAkariLobes::RoughFace] = Row(rough, std::clamp(s.roughSpecularRoughness, 0.01f, 1.0f));
    lobes.rows[HdAkariLobes::RoughEdge] = Row(roughEdge, shaped(s.roughSpecularFresnelShape));
  } else if (MaxOf(glass) > 0.0f) {
    lobes.rows[HdAkariLobes::RoughFace] = Row(glass, std::clamp(s.glassRoughness, 0.01f, 1.0f));
    lobes.rows[HdAkariLobes::RoughEdge] = Row(GfVec3f(Saturate(s.reflectionGain)), 5.0f);
  }

  SetIridescence(s, lobes);
  if (look.coated) {
    lobes.rows[HdAkariLobes::CoatFace] = Row(coat, shaped(s.clearcoatFresnelShape));
    lobes.rows[HdAkariLobes::CoatEdge] = Row(Saturate(s.clearcoatEdgeColor), Saturate(s.clearcoatEnergyCompensation));
  }

  // The variance that brings Oren and Nayar's model to RenderMan's at a roughness of a half and of one.
  const float variance = 0.5f * std::pow(Saturate(s.diffuseRoughness), 1.7f);
  lobes.rows[HdAkariLobes::Diffuse] = GfVec4f(variance, std::clamp(s.diffuseExponent, 0.05f, 50.0f),
                                              Saturate(s.specularEnergyCompensation), shaped(s.iridescenceFresnelShape));

  // A highlight that is drawn out fully would be a line too thin to see.
  auto drawnOut = [](float anisotropy) { return std::clamp(anisotropy, -0.98f, 0.98f); };
  const int wideTails = (s.specularModelType == 1 ? 1 : 0) | (s.roughSpecularModelType == 1 ? 2 : 0)
                      | (s.clearcoatModelType == 1 ? 4 : 0);
  lobes.rows[HdAkariLobes::Grain] = GfVec4f(drawnOut(s.specularAnisotropy), drawnOut(s.roughSpecularAnisotropy),
                                            drawnOut(s.clearcoatAnisotropy), float(wideTails));
  return look;
}

PXR_NAMESPACE_CLOSE_SCOPE
