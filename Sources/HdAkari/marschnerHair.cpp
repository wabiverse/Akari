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

#include "HdAkari/marschnerHair.h"

#if __has_include(<pxr/pxrns.h>)
# include <Gf/math.h>
# include <Gf/vec3d.h>
#else
# include <pxr/base/gf/math.h>
# include <pxr/base/gf/vec3d.h>
#endif

#include <algorithm>
#include <map>

PXR_NAMESPACE_OPEN_SCOPE

namespace {

using Hair = HdAkariMarschnerHair;

/// Returns `value` as a number, or false when it holds something else.
bool Number(VtValue const &value, float &out)
{
  if (!value.CanCast<double>()) return false;
  out = float(VtValue::Cast<double>(value).UncheckedGet<double>());
  return true;
}

GfVec4f Row(GfVec3f const &color, float w) { return GfVec4f(color[0], color[1], color[2], w); }

/// Returns a cone in radians, which is never so narrow that a light falls between two pixels of it.
float Cone(float degrees) { return float(GfDegreesToRadians(std::clamp(degrees, 1.0f, 60.0f))); }

}  // namespace

bool HdAkariSetMarschnerHairInput(Hair &hair, TfToken const &name, VtValue const &value)
{
  static std::map<TfToken, float Hair::*> const floats = {
    {TfToken("diffuseGain"), &Hair::diffuseGain},
    {TfToken("specularGainR"), &Hair::specularGainR},
    {TfToken("specularGainTRT"), &Hair::specularGainTRT},
    {TfToken("specularGainTT"), &Hair::specularGainTT},
    {TfToken("specularGainGLINTS"), &Hair::specularGainGLINTS},
    {TfToken("specularConeAngleR"), &Hair::specularConeAngleR},
    {TfToken("specularConeAngleTRT"), &Hair::specularConeAngleTRT},
    {TfToken("specularConeAngleTT"), &Hair::specularConeAngleTT},
    {TfToken("specularOffset"), &Hair::specularOffset},
    {TfToken("specularIor"), &Hair::specularIor},
    {TfToken("specularGlintWidth"), &Hair::specularGlintWidth},
    {TfToken("glowGain"), &Hair::glowGain},
    {TfToken("presence"), &Hair::presence},
  };
  static std::map<TfToken, GfVec3f Hair::*> const colors = {
    {TfToken("diffuseColor"), &Hair::diffuseColor},
    {TfToken("specularColorR"), &Hair::specularColorR},
    {TfToken("specularColorTRT"), &Hair::specularColorTRT},
    {TfToken("specularColorTT"), &Hair::specularColorTT},
    {TfToken("glowColor"), &Hair::glowColor},
  };

  if (auto it = floats.find(name); it != floats.end()) return Number(value, hair.*it->second);

  auto it = colors.find(name);
  if (it == colors.end()) return false;

  float gray = 0.0f;
  if (value.IsHolding<GfVec3f>()) hair.*it->second = value.UncheckedGet<GfVec3f>();
  else if (value.IsHolding<GfVec3d>()) hair.*it->second = GfVec3f(value.UncheckedGet<GfVec3d>());
  else if (Number(value, gray)) hair.*it->second = GfVec3f(gray);
  else return false;

  return true;
}

bool HdAkariMarschnerHairShades(TfToken const &name)
{
  static const TfToken kBumpNormal("bumpNormal");
  Hair probe;
  return name == kBumpNormal || HdAkariSetMarschnerHairInput(probe, name, VtValue(0.0f));
}

HdAkariLobes HdAkariHairLobes(Hair const &hair, bool isMapped)
{
  HdAkariLobes lobes;

  // Nothing is left for the lobes of a plain surface, and the exponent only says that the lobes are on. Above five it
  // also tells that the color map tints the hair.
  lobes.rows[HdAkariLobes::Edge] = GfVec4f(0.0f, 0.0f, 0.0f, isMapped ? 6.0f : 5.0f);
  lobes.rows[HdAkariLobes::Diffuse] = GfVec4f(0.0f, 1.0f, 0.0f, std::max(hair.diffuseGain, 0.0f));

  const float ior = std::clamp(hair.specularIor, 1.0f, 3.0f);
  const float facing = (ior - 1.0f) / (ior + 1.0f);
  lobes.rows[HdAkariLobes::HairFace] = Row(hair.specularColorR * std::max(hair.specularGainR, 0.0f),
                                           Cone(hair.specularConeAngleR));
  lobes.rows[HdAkariLobes::HairInside] = Row(hair.specularColorTRT * std::max(hair.specularGainTRT, 0.0f),
                                             Cone(hair.specularConeAngleTRT));
  lobes.rows[HdAkariLobes::HairThrough] = Row(hair.specularColorTT * std::max(hair.specularGainTT, 0.0f),
                                              Cone(hair.specularConeAngleTT));
  lobes.rows[HdAkariLobes::HairShape] = GfVec4f(float(GfDegreesToRadians(hair.specularOffset)), facing * facing,
                                                std::max(hair.specularGainGLINTS, 0.0f), Cone(hair.specularGlintWidth));
  return lobes;
}

PXR_NAMESPACE_CLOSE_SCOPE
