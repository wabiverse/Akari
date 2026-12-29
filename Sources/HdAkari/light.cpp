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
# include <Tf/stringUtils.h>
# include <Hd/changeTracker.h>
# include <Hd/light.h>
# include <Hd/material.h>
# include <Hd/sceneDelegate.h>
# include <Hd/tokens.h>
# include <Sdf/assetPath.h>
# include <UsdLux/blackbody.h>
# include <Vt/array.h>
# include <Vt/value.h>
#else
# include <pxr/pxr.h>
# include <pxr/base/tf/staticTokens.h>
# include <pxr/base/tf/stringUtils.h>
# include <pxr/imaging/hd/changeTracker.h>
# include <pxr/imaging/hd/light.h>
# include <pxr/imaging/hd/material.h>
# include <pxr/imaging/hd/sceneDelegate.h>
# include <pxr/imaging/hd/tokens.h>
# include <pxr/usd/sdf/assetPath.h>
# include <pxr/usd/usdLux/blackbody.h>
# include <pxr/base/vt/array.h>
# include <pxr/base/vt/value.h>
#endif

#include <algorithm>
#include <cmath>
#include <string>

#include "HdAkari/light.h"
#include "HdAkari/domeImage.h"
#include "HdAkari/renderParam.h"
#include "HdAkari/scene.h"
#include "HdAkari/textureAtlas.h"

PXR_NAMESPACE_OPEN_SCOPE

TF_DEFINE_PRIVATE_TOKENS(_tokens,
  ((hero, "akari:hero"))
  ((karmaContribs, "karma:light:contribs"))
  ((lightCameraVisible, "akari:light:cameraVisible"))
  ((lightProbes, "akari:light:probes"))
  ((lightRefractionVisible, "akari:light:refractionVisible"))
  ((primvarsLightCameraVisible, "primvars:akari:light:cameraVisible"))
  ((primvarsLightProbes, "primvars:akari:light:probes"))
  ((primvarsLightRefractionVisible, "primvars:akari:light:refractionVisible"))
  ((primvarsRiVisibilityCamera, "primvars:ri:attributes:visibility:camera"))
  ((riVisibleInRefractionPath, "ri:light:visibleInRefractionPath"))
  ((textureColorSpace, "colorSpace:texture:file"))
  ((userPropertiesAkariHero, "userProperties:akari_hero"))
);

namespace {

/// Returns whether the camera sees a light, from Akari's visibility setting or another renderer's, or true when neither
/// is authored.
bool CameraVisible(HdSceneDelegate *sceneDelegate, SdfPath const &id)
{
  for (TfToken const &name : {_tokens->primvarsLightCameraVisible, _tokens->lightCameraVisible,
                              _tokens->primvarsRiVisibilityCamera}) {
    const VtValue v = sceneDelegate->GetLightParamValue(id, name);
    if (v.IsHolding<bool>()) return v.UncheckedGet<bool>();
    if (v.IsHolding<int>()) return v.UncheckedGet<int>() != 0;
    if (v.IsHolding<VtArray<bool>>() && !v.UncheckedGet<VtArray<bool>>().empty()) return v.UncheckedGet<VtArray<bool>>()[0];
  }

  return true;
}

/// Returns a light input that UsdImaging hands over in the light's own network, which holds renderer inputs that its
/// params leave out.
VtValue LightNetworkParam(HdSceneDelegate *sceneDelegate,
                          SdfPath const &id,
                          TfToken const &name)
{
  const VtValue resource = sceneDelegate->GetMaterialResource(id);
  if (!resource.IsHolding<HdMaterialNetworkMap>()) return VtValue();

  for (auto const &terminal : resource.UncheckedGet<HdMaterialNetworkMap>().map) {
    for (HdMaterialNode const &node : terminal.second.nodes) {
      const auto found = node.parameters.find(name);
      if (found != node.parameters.end()) return found->second;
    }
  }

  return VtValue();
}

/// Returns a light input from its params, or from its own network when the params leave it out.
VtValue LightInput(HdSceneDelegate *sceneDelegate,
                   SdfPath const &id,
                   TfToken const &name)
{
  const VtValue value = sceneDelegate->GetLightParamValue(id, name);
  return value.IsEmpty() ? LightNetworkParam(sceneDelegate, id, name) : value;
}

/// Returns whether a light shows through glass, from Akari's setting or another renderer's, or true when none is
/// authored.
bool RefractionVisible(HdSceneDelegate *sceneDelegate,
                       SdfPath const &id)
{
  for (TfToken const &name : {_tokens->primvarsLightRefractionVisible,
                              _tokens->lightRefractionVisible,
                              _tokens->riVisibleInRefractionPath}) {
    const VtValue v = LightInput(sceneDelegate, id, name);
    if (v.IsHolding<bool>()) return v.UncheckedGet<bool>();
    if (v.IsHolding<int>()) return v.UncheckedGet<int>() != 0;
    if (v.IsHolding<VtArray<bool>>() && !v.UncheckedGet<VtArray<bool>>().empty()) return v.UncheckedGet<VtArray<bool>>()[0];
  }

  // One renderer's setting lists the paths a light leaves out, and a minus refract among them hides it from glass.
  const VtValue contribs = LightInput(sceneDelegate, id, _tokens->karmaContribs);
  if (contribs.IsHolding<std::string>()) {
    for (std::string const &word : TfStringTokenize(contribs.UncheckedGet<std::string>())) {
      if (word == "-refract") return false;
    }
  }

  return true;
}

/// Returns whether a light is a viewer's headlight. The task controller puts its GlfSimpleLight in the params, and a
/// USD light never has one.
bool ViewerHeadlight(HdSceneDelegate *sceneDelegate, SdfPath const &id)
{
  const VtValue params = sceneDelegate->GetLightParamValue(id, HdLightTokens->params);
  if (params.IsEmpty()) return false;

  static const std::string glf = "GlfSimpleLight";
  const std::string type = params.GetTypeName();
  return type.size() >= glf.size() && type.compare(type.size() - glf.size(), glf.size(), glf) == 0;
}

/// Returns whether a light's texture is tagged ACEScg. UsdImaging hands the tag over in the light's own network.
bool TextureAcesCg(HdSceneDelegate *sceneDelegate, SdfPath const &id)
{
  // Light images are read as linear data, so only a linear AP1 space converts its primaries.
  const VtValue value = LightNetworkParam(sceneDelegate, id, _tokens->textureColorSpace);
  const std::string space = value.IsHolding<TfToken>() ? value.UncheckedGet<TfToken>().GetString()
                          : value.IsHolding<std::string>() ? value.UncheckedGet<std::string>()
                                                           : std::string();
  return HdAkariHasAp1Primaries(space) && !TfStringStartsWith(space, "srgb");
}

/// Returns a light's color tinted by its blackbody temperature when that is enabled, as UsdLux multiplies the two.
GfVec3f LightColor(HdSceneDelegate *sceneDelegate, SdfPath const &id)
{
  const VtValue colorVal = sceneDelegate->GetLightParamValue(id, HdLightTokens->color);
  GfVec3f color = colorVal.IsHolding<GfVec3f>() ? colorVal.UncheckedGet<GfVec3f>() : GfVec3f(1.0f);

  const VtValue enabled = sceneDelegate->GetLightParamValue(id, HdLightTokens->enableColorTemperature);
  if (enabled.IsHolding<bool>() && enabled.UncheckedGet<bool>())
  {
    const VtValue kelvin = sceneDelegate->GetLightParamValue(id, HdLightTokens->colorTemperature);
    const float temperature = kelvin.IsHolding<float>() ? kelvin.UncheckedGet<float>() : 6500.0f;
    color = GfCompMult(color, UsdLuxBlackbodyTemperatureAsRgb(temperature));
  }

  return color;
}

}

HdAkariLight::HdAkariLight(SdfPath const &id, TfToken const &type)
  : HdLight(id),
    _type(type)
{}

HdAkariLight::~HdAkariLight() = default;

HdDirtyBits
HdAkariLight::GetInitialDirtyBitsMask() const
{
  return HdLight::AllDirty;
}

void
HdAkariLight::Sync(HdSceneDelegate *sceneDelegate,
                   HdRenderParam   *renderParam,
                   HdDirtyBits     *dirtyBits)
{
  const SdfPath &id = GetId();
  auto *param = static_cast<HdAkariRenderParam *>(renderParam);
  HdAkariScene *scene = param ? param->GetScene() : nullptr;
  if (!scene || id.IsEmpty())
  {
    *dirtyBits = HdChangeTracker::Clean;
    return;
  }

  if (_type == HdPrimTypeTokens->domeLight)
  {
    HdAkariDomeData dome;
    dome.id = id;
    dome.transform = sceneDelegate->GetTransform(id);
    dome.visible = sceneDelegate->GetVisible(id);
    dome.cameraVisible = CameraVisible(sceneDelegate, id);
    dome.refractionVisible = RefractionVisible(sceneDelegate, id);

    const VtValue intensity = sceneDelegate->GetLightParamValue(id, HdLightTokens->intensity);
    if (intensity.IsHolding<float>())
    {
      dome.intensity = intensity.UncheckedGet<float>();
    }

    const VtValue exposure = sceneDelegate->GetLightParamValue(id, HdLightTokens->exposure);
    if (exposure.IsHolding<float>())
    {
      dome.exposure = exposure.UncheckedGet<float>();
    }

    const GfVec3f domeColor = LightColor(sceneDelegate, id);
    dome.colorR = domeColor[0];
    dome.colorG = domeColor[1];
    dome.colorB = domeColor[2];

    const VtValue file = sceneDelegate->GetLightParamValue(id, HdLightTokens->textureFile);
    if (file.IsHolding<SdfAssetPath>())
    {
      const SdfAssetPath &asset = file.UncheckedGet<SdfAssetPath>();
      dome.textureFile = asset.GetResolvedPath().empty() ? asset.GetAssetPath() : asset.GetResolvedPath();
      dome.textureAcesCg = TextureAcesCg(sceneDelegate, id);
      HdAkariPrefetchDomeImage(dome.textureFile, HdAkariDomeSmallWidth, HdAkariDomeSunThreshold, dome.textureAcesCg);
    }

    scene->UpdateDome(std::move(dome));
    *dirtyBits = HdChangeTracker::Clean;
    return;
  }

  // Hydra 2.0 hands every renderer except Storm the viewer's camera light as a distant light, and Akari never makes it
  // the sun.
  if (_type == HdPrimTypeTokens->distantLight && ViewerHeadlight(sceneDelegate, id))
  {
    scene->RemoveDistant(id);
    *dirtyBits = HdChangeTracker::Clean;
    return;
  }

  if (_type == HdPrimTypeTokens->distantLight)
  {
    HdAkariDistantData distant;
    distant.id = id;
    distant.transform = sceneDelegate->GetTransform(id);
    distant.visible = sceneDelegate->GetVisible(id);
    distant.refractionVisible = RefractionVisible(sceneDelegate, id);
    const VtValue intensity = sceneDelegate->GetLightParamValue(id, HdLightTokens->intensity);
    if (intensity.IsHolding<float>()) distant.intensity = intensity.UncheckedGet<float>();
    const VtValue exposure = sceneDelegate->GetLightParamValue(id, HdLightTokens->exposure);
    if (exposure.IsHolding<float>()) distant.exposure = exposure.UncheckedGet<float>();
    const VtValue angle = sceneDelegate->GetLightParamValue(id, HdLightTokens->angle);
    if (angle.IsHolding<float>()) distant.angle = angle.UncheckedGet<float>();
    const GfVec3f distantColor = LightColor(sceneDelegate, id);
    distant.colorR = distantColor[0];
    distant.colorG = distantColor[1];
    distant.colorB = distantColor[2];

    // Intensity is the luminance of its disk, normalized or not, since the distant light of UsdLux's reference renderer
    // has no normalize.
    const float halfAngle = std::clamp(distant.angle * float(M_PI) / 360.0f, 0.0f, float(M_PI));
    if (halfAngle > 0.0f)
    {
      const float s = std::sin(halfAngle);
      distant.intensity *= float(M_PI) * (halfAngle <= float(M_PI) / 2 ? s * s : 2.0f - s * s);
    }

    scene->UpdateDistant(std::move(distant));
    *dirtyBits = HdChangeTracker::Clean;
    return;
  }

  HdAkariLightData data;
  data.id = id;
  data.transform = sceneDelegate->GetTransform(id);
  data.visible = sceneDelegate->GetVisible(id);

  const VtValue intensityVal = sceneDelegate->GetLightParamValue(id, HdLightTokens->intensity);
  if (intensityVal.IsHolding<float>())
  {
    data.intensity = intensityVal.UncheckedGet<float>();
  }

  const VtValue exposureVal = sceneDelegate->GetLightParamValue(id, HdLightTokens->exposure);
  if (exposureVal.IsHolding<float>())
  {
    data.exposure = exposureVal.UncheckedGet<float>();
  }

  const GfVec3f color = LightColor(sceneDelegate, id);
  data.colorR = color[0];
  data.colorG = color[1];
  data.colorB = color[2];

  const VtValue diffuseVal = sceneDelegate->GetLightParamValue(id, HdLightTokens->diffuse);
  if (diffuseVal.IsHolding<float>())
  {
    data.diffuse = diffuseVal.UncheckedGet<float>();
  }

  const VtValue specularVal = sceneDelegate->GetLightParamValue(id, HdLightTokens->specular);
  if (specularVal.IsHolding<float>())
  {
    data.specular = specularVal.UncheckedGet<float>();
  }

  const VtValue radiusVal = sceneDelegate->GetLightParamValue(id, HdLightTokens->radius);
  if (radiusVal.IsHolding<float>())
  {
    data.radius = radiusVal.UncheckedGet<float>();
  }

  // A sphere's radius scales with its transform, as UsdLux has it. The other shapes scale by their axes.
  if (_type == HdPrimTypeTokens->sphereLight)
  {
    const GfMatrix4d xf = sceneDelegate->GetTransform(id);
    data.radius *= float(std::cbrt(std::abs(xf.GetDeterminant3())));
  }

  // Cylinders and disks shade as the sphere with the same emitting area.
  float area = 4.0f * float(M_PI) * data.radius * data.radius;
  if (_type == HdPrimTypeTokens->cylinderLight)
  {
    const VtValue lengthVal = sceneDelegate->GetLightParamValue(id, HdLightTokens->length);
    const float length = lengthVal.IsHolding<float>() ? lengthVal.UncheckedGet<float>() : 1.0f;
    area = 2.0f * float(M_PI) * data.radius * length;
    data.length = length;
    data.tubeRadius = data.radius;
    data.radius = std::sqrt(data.radius * length * 0.5f);
  }
  else if (_type == HdPrimTypeTokens->diskLight)
  {
    area = float(M_PI) * data.radius * data.radius;
    data.width = data.height = data.radius * std::sqrt(float(M_PI));
    data.radius *= 0.5f;
  }

  // Scale the width and height of a flat light by its transform, so a scaled softbox stays large.
  float flatScale = 1.0f;
  if (_type == HdPrimTypeTokens->diskLight || _type == HdPrimTypeTokens->rectLight)
  {
    const GfMatrix4d xf = sceneDelegate->GetTransform(id);
    flatScale = float(GfVec3d(xf[0][0], xf[0][1], xf[0][2]).GetLength() * GfVec3d(xf[1][0], xf[1][1], xf[1][2]).GetLength());
    data.radius *= std::sqrt(flatScale);
    area *= flatScale;
  }
  if (_type == HdPrimTypeTokens->rectLight)
  {
    const VtValue widthVal = sceneDelegate->GetLightParamValue(id, HdLightTokens->width);
    const VtValue heightVal = sceneDelegate->GetLightParamValue(id, HdLightTokens->height);
    data.width = widthVal.IsHolding<float>() ? widthVal.UncheckedGet<float>() : 1.0f;
    data.height = heightVal.IsHolding<float>() ? heightVal.UncheckedGet<float>() : 1.0f;
    area = data.width * data.height * flatScale;
    data.radius = std::sqrt(area / (4.0f * float(M_PI)));

    // A textured rect emits its color times the texture. Akari spreads the texture's mean over the whole rect.
    const VtValue file = sceneDelegate->GetLightParamValue(id, HdLightTokens->textureFile);
    if (file.IsHolding<SdfAssetPath>())
    {
      const SdfAssetPath &asset = file.UncheckedGet<SdfAssetPath>();
      const std::string path = asset.GetResolvedPath().empty() ? asset.GetAssetPath() : asset.GetResolvedPath();
      if (!path.empty())
      {
        const GfVec3f texture = HdAkariImageMeanColor(path, GfVec3f(1.0f));
        const GfVec3f mean = TextureAcesCg(sceneDelegate, id) ? HdAkariAcesCgToRec709(texture) : texture;
        data.colorR *= mean[0];
        data.colorG *= mean[1];
        data.colorB *= mean[2];
      }
    }
  }

  // The shaping API only answers when it is applied. A light without it emits everywhere it otherwise would.
  const VtValue coneVal = sceneDelegate->GetLightParamValue(id, HdLightTokens->shapingConeAngle);
  if (coneVal.IsHolding<float>()) data.coneAngle = std::clamp(coneVal.UncheckedGet<float>(), 0.0f, 180.0f);
  const VtValue softnessVal = sceneDelegate->GetLightParamValue(id, HdLightTokens->shapingConeSoftness);
  if (softnessVal.IsHolding<float>()) data.coneSoftness = std::clamp(softnessVal.UncheckedGet<float>(), 0.0f, 1.0f);
  const VtValue focusVal = sceneDelegate->GetLightParamValue(id, HdLightTokens->shapingFocus);
  if (focusVal.IsHolding<float>()) data.focus = std::max(focusVal.UncheckedGet<float>(), 0.0f);
  const VtValue tintVal = sceneDelegate->GetLightParamValue(id, HdLightTokens->shapingFocusTint);
  if (tintVal.IsHolding<GfVec3f>())
  {
    const GfVec3f tint = tintVal.UncheckedGet<GfVec3f>();
    data.focusTintR = tint[0];
    data.focusTintG = tint[1];
    data.focusTintB = tint[2];
  }

  const VtValue shadowEnableVal = sceneDelegate->GetLightParamValue(id, HdLightTokens->shadowEnable);
  if (shadowEnableVal.IsHolding<bool>()) data.shadowEnable = shadowEnableVal.UncheckedGet<bool>();
  const VtValue shadowColorVal = sceneDelegate->GetLightParamValue(id, HdLightTokens->shadowColor);
  if (shadowColorVal.IsHolding<GfVec3f>())
  {
    const GfVec3f shadowColor = shadowColorVal.UncheckedGet<GfVec3f>();
    data.shadowColorR = shadowColor[0];
    data.shadowColorG = shadowColor[1];
    data.shadowColorB = shadowColor[2];
  }

  // A normalized light's intensity is its power, spread over its surface.
  const VtValue normalizeVal = sceneDelegate->GetLightParamValue(id, HdLightTokens->normalize);
  if (normalizeVal.IsHolding<bool>() && normalizeVal.UncheckedGet<bool>() && area > 0.0f)
  {
    data.intensity /= area;
  }

  // A hero light always keeps full quality shadows. It is marked with `akari:hero` in USD or an `akari_hero` user
  // property.
  for (TfToken const &name : {_tokens->hero, _tokens->userPropertiesAkariHero})
  {
    const VtValue heroVal = sceneDelegate->GetLightParamValue(id, name);
    if (heroVal.IsHolding<bool>()) data.hero = heroVal.UncheckedGet<bool>();
    else if (heroVal.IsHolding<int>()) data.hero = heroVal.UncheckedGet<int>() != 0;
    else if (heroVal.IsHolding<float>()) data.hero = heroVal.UncheckedGet<float>() != 0.0f;
    if (data.hero) break;
  }

  data.cameraVisible = CameraVisible(sceneDelegate, id);
  data.refractionVisible = RefractionVisible(sceneDelegate, id);

  for (TfToken const &name : {_tokens->primvarsLightProbes, _tokens->lightProbes})
  {
    const VtValue v = sceneDelegate->GetLightParamValue(id, name);
    if (v.IsHolding<bool>()) { data.probes = v.UncheckedGet<bool>(); break; }
    if (v.IsHolding<int>()) { data.probes = v.UncheckedGet<int>() != 0; break; }
    if (v.IsHolding<VtArray<bool>>() && !v.UncheckedGet<VtArray<bool>>().empty()) { data.probes = v.UncheckedGet<VtArray<bool>>()[0]; break; }
  }

  data.dataRevision = ++_dataGeneration;

  scene->UpdateLight(std::move(data));

  *dirtyBits = HdChangeTracker::Clean;
}

void
HdAkariLight::Finalize(HdRenderParam *renderParam)
{
  if (auto *param = static_cast<HdAkariRenderParam *>(renderParam))
  {
    if (HdAkariScene *scene = param->GetScene())
    {
      if (_type == HdPrimTypeTokens->domeLight) scene->RemoveDome(GetId());
      else if (_type == HdPrimTypeTokens->distantLight) scene->RemoveDistant(GetId());
      else scene->RemoveLight(GetId());
    }
  }
}

PXR_NAMESPACE_CLOSE_SCOPE
