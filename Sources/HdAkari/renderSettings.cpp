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
# include <Gf/half.h>
# include <Gf/vec3d.h>
# include <Gf/vec3f.h>
# include <Gf/vec3h.h>
# include <Sdf/layer.h>
# include <Sdf/schema.h>
# include <Tf/stringUtils.h>
# include <Usd/attribute.h>
# include <Usd/prim.h>
# include <UsdRender/tokens.h>
# include <Vt/dictionary.h>
#else
# include <pxr/pxr.h>
# include <pxr/base/gf/half.h>
# include <pxr/base/gf/vec3d.h>
# include <pxr/base/gf/vec3f.h>
# include <pxr/base/gf/vec3h.h>
# include <pxr/base/tf/stringUtils.h>
# include <pxr/base/vt/dictionary.h>
# include <pxr/usd/sdf/layer.h>
# include <pxr/usd/sdf/schema.h>
# include <pxr/usd/usd/attribute.h>
# include <pxr/usd/usd/prim.h>
# include <pxr/usd/usdRender/tokens.h>
#endif

#include "HdAkari/renderSettings.h"
#include "HdAkari/renderParam.h"
#include "HdAkari/akariBridgeDelegateCalls.h"

#include <cmath>
#include <cstdint>
#include <string>
#include <vector>

PXR_NAMESPACE_OPEN_SCOPE

namespace {

/// The namespace that every Akari render setting is authored in.
constexpr char const *AkariPrefix = "akari:";

/// Writes the value of `value` into `out` when it holds a `T`.
template <typename T>
bool Holding(VtValue const &value, T *out)
{
  if (!value.IsHolding<T>()) return false;
  *out = value.UncheckedGet<T>();
  return true;
}

}  // namespace

bool
HdAkariRenderSettingParts(VtValue const &value, HdAkariRenderSettingValue *out)
{
  if (!out || value.IsEmpty()) return false;

  out->x = out->y = out->z = 0.0;
  out->text.clear();

  bool flag = false;
  if (Holding(value, &flag)) {
    out->kind = 0;
    out->x = flag ? 1.0 : 0.0;
    return true;
  }

  // Whole numbers of every width read the same way.
  int whole = 0;
  int64_t wide = 0;
  unsigned int positive = 0;
  if (Holding(value, &whole) || Holding(value, &wide) || Holding(value, &positive)) {
    out->kind = 1;
    out->x = value.IsHolding<int>() ? double(whole) : value.IsHolding<int64_t>() ? double(wide) : double(positive);
    return true;
  }

  float single = 0;
  double number = 0;
  GfHalf half;
  if (Holding(value, &single) || Holding(value, &number) || Holding(value, &half)) {
    out->kind = 2;
    out->x = value.IsHolding<float>() ? double(single) : value.IsHolding<double>() ? number : double(float(half));
    return true;
  }

  TfToken token;
  std::string text;
  if (Holding(value, &token) || Holding(value, &text)) {
    out->kind = 3;
    out->text = value.IsHolding<TfToken>() ? token.GetString() : text;
    return true;
  }

  // Colors and points are three numbers, whatever precision they were authored in.
  GfVec3d vector;
  if (value.IsHolding<GfVec3f>()) {
    vector = GfVec3d(value.UncheckedGet<GfVec3f>());
  } else if (value.IsHolding<GfVec3h>()) {
    vector = GfVec3d(value.UncheckedGet<GfVec3h>());
  } else if (!Holding(value, &vector)) {
    return false;
  }

  out->kind = 4;
  out->x = vector[0];
  out->y = vector[1];
  out->z = vector[2];
  return true;
}

std::string
HdAkariStageRenderSettingsPath(UsdStage *stage)
{
  if (!stage) return {};

  std::string path;
  if (!stage->GetMetadata(UsdRenderTokens->renderSettingsPrimPath, &path) || path.empty()) return {};
  if (!SdfPath::IsValidPathString(path) || !SdfPath(path).IsAbsolutePath()) return {};

  return path;
}

bool
HdAkariNameStageRenderSettings(UsdStage *stage, std::string const &path)
{
  if (!stage || !SdfPath::IsValidPathString(path)) return false;

  // A stage that already names a render settings prim it has keeps it, since it may render through another one on
  // purpose.
  const std::string named = HdAkariStageRenderSettingsPath(stage);
  if (!named.empty() && stage->GetPrimAtPath(SdfPath(named))) return false;

  // The metadata only counts in the root layer, whatever the edit target is.
  stage->GetRootLayer()->SetField(SdfPath::AbsoluteRootPath(), UsdRenderTokens->renderSettingsPrimPath, VtValue(path));
  return true;
}

std::vector<HdAkariRenderSettingValue>
HdAkariRenderSettingValues(UsdStage *stage, SdfPath const &settings, double timeCode)
{
  std::vector<HdAkariRenderSettingValue> values;
  if (!stage || settings.IsEmpty()) return values;

  const UsdPrim prim = stage->GetPrimAtPath(settings);
  if (!prim) return values;

  const UsdTimeCode time = std::isnan(timeCode) ? UsdTimeCode::Default() : UsdTimeCode(timeCode);
  for (UsdAttribute const &attribute : prim.GetAuthoredAttributes()) {
    const std::string &name = attribute.GetName().GetString();
    if (!TfStringStartsWith(name, AkariPrefix)) continue;

    VtValue value;
    HdAkariRenderSettingValue setting;
    if (!attribute.Get(&value, time) || !HdAkariRenderSettingParts(value, &setting)) continue;

    setting.name = name;
    values.push_back(std::move(setting));
  }

  return values;
}

bool
HdAkariSetRenderSetting(UsdStage *stage, std::string const &settings, std::string const &name, std::string const &type,
                        double x, double y, double z, std::string const &text, double timeCode)
{
  if (!stage || !SdfPath::IsValidPathString(settings) || !TfStringStartsWith(name, AkariPrefix)) return false;

  const UsdPrim prim = stage->GetPrimAtPath(SdfPath(settings));
  if (!prim) return false;

  // An attribute that the file already has keeps the type it was authored with.
  const TfToken token(name);
  UsdAttribute attribute = prim.GetAttribute(token);
  SdfValueTypeName typeName = attribute ? attribute.GetTypeName() : SdfSchema::GetInstance().FindType(type);
  if (!typeName) return false;
  if (!attribute) attribute = prim.CreateAttribute(token, typeName, /*custom*/ true);
  if (!attribute) return false;

  VtValue value;
  const TfType held = typeName.GetType();
  if (held == TfType::Find<bool>()) {
    value = VtValue(x != 0.0);
  } else if (held == TfType::Find<int>()) {
    value = VtValue(int(std::lround(x)));
  } else if (held == TfType::Find<float>()) {
    value = VtValue(float(x));
  } else if (held == TfType::Find<double>()) {
    value = VtValue(x);
  } else if (held == TfType::Find<TfToken>()) {
    value = VtValue(TfToken(text));
  } else if (held == TfType::Find<std::string>()) {
    value = VtValue(text);
  } else if (held == TfType::Find<GfVec3f>()) {
    value = VtValue(GfVec3f(float(x), float(y), float(z)));
  } else if (held == TfType::Find<GfVec3d>()) {
    value = VtValue(GfVec3d(x, y, z));
  } else {
    return false;
  }

  return attribute.Set(value, std::isnan(timeCode) ? UsdTimeCode::Default() : UsdTimeCode(timeCode));
}

HdAkariRenderSettings::HdAkariRenderSettings(SdfPath const &id)
  : HdRenderSettings(id)
{}

void
HdAkariRenderSettings::Finalize(HdRenderParam *renderParam)
{
  if (_engine) AKRenderEngineSetStageSettings(_engine, 0, nullptr, nullptr, nullptr, nullptr);
  _engine = nullptr;

  HdRenderSettings::Finalize(renderParam);
}

void
HdAkariRenderSettings::_Sync(HdSceneDelegate * /*sceneDelegate*/, HdRenderParam *renderParam, HdDirtyBits const *dirtyBits)
{
  if (!renderParam || !dirtyBits) return;
  if (!(*dirtyBits & (DirtyActive | DirtyNamespacedSettings))) return;

  _Apply(static_cast<HdAkariRenderParam *>(renderParam)->GetRenderEngine());
}

void
HdAkariRenderSettings::_Apply(void *engine)
{
  // A prim that isn't the stage's active one takes back what it handed the engine.
  if (!engine || !IsActive()) {
    if (_engine) AKRenderEngineSetStageSettings(_engine, 0, nullptr, nullptr, nullptr, nullptr);
    _engine = nullptr;
    return;
  }

  std::vector<std::string> keys;
  std::vector<int32_t> kinds;
  std::vector<double> numbers;
  std::vector<std::string> texts;

  for (auto const &[key, value] : GetNamespacedSettings()) {
    HdAkariRenderSettingValue setting;
    if (!HdAkariRenderSettingParts(value, &setting)) continue;

    // Hydra may hand over the names with or without the namespace they were authored in.
    keys.push_back(TfStringStartsWith(key, AkariPrefix) ? key : std::string(AkariPrefix) + key);
    kinds.push_back(setting.kind);
    numbers.insert(numbers.end(), {setting.x, setting.y, setting.z});
    texts.push_back(setting.text);
  }

  std::vector<char const *> keyPointers;
  std::vector<char const *> textPointers;
  for (size_t i = 0; i < keys.size(); i++) {
    keyPointers.push_back(keys[i].c_str());
    textPointers.push_back(texts[i].c_str());
  }

  AKRenderEngineSetStageSettings(engine, int32_t(keys.size()), keyPointers.data(), kinds.data(), numbers.data(),
                                 textPointers.data());
  _engine = engine;
}

PXR_NAMESPACE_CLOSE_SCOPE
