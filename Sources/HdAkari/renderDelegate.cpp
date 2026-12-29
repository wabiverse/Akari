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
# include <Hd/camera.h>
# include <Hd/driver.h>
# include <Hd/extComputation.h>
# include <Hd/instancer.h>
# include <Hd/tokens.h>
# include <Hd/aov.h>
# include <Hgi/tokens.h>
# include <Gf/vec3d.h>
# include <Gf/vec3f.h>
# include <Gf/vec4f.h>
# include <Tf/diagnostic.h>
#else
# include <pxr/pxr.h>
# include <pxr/base/tf/staticTokens.h>
# include <pxr/imaging/hd/camera.h>
# include <pxr/imaging/hd/driver.h>
# include <pxr/imaging/hd/extComputation.h>
# include <pxr/imaging/hd/instancer.h>
# include <pxr/imaging/hd/tokens.h>
# include <pxr/imaging/hd/aov.h>
# include <pxr/imaging/hgi/tokens.h>
# include <pxr/base/gf/vec3d.h>
# include <pxr/base/gf/vec3f.h>
# include <pxr/base/gf/vec4f.h>
# include <pxr/base/tf/diagnostic.h>
#endif

#include "HdAkari/renderDelegate.h"
#include "HdAkari/renderParam.h"
#include "HdAkari/renderPass.h"
#include "HdAkari/renderSettings.h"
#include "HdAkari/renderBuffer.h"
#include "HdAkari/mesh.h"
#include "HdAkari/instancer.h"
#include "HdAkari/sphere.h"
#include "HdAkari/implicit.h"
#include "HdAkari/volume.h"
#include "HdAkari/basisCurves.h"
#include "HdAkari/cube.h"
#include "HdAkari/light.h"
#include "HdAkari/material.h"
#include "HdAkari/scene.h"
#include "HdAkari/stageInfo.h"
#include "HdAkari/textureAtlas.h"
#include "HdAkari/akariBridge.h"
#include "HdAkari/akariBridgeDelegateCalls.h"

#include <cstdio>
#include <cstring>
#include <mutex>

PXR_NAMESPACE_OPEN_SCOPE

TF_DEFINE_PRIVATE_TOKENS(_tokens,
  (glslfx)
  (mtlx)
  (openvdbAsset)
  (ri)
);

const TfTokenVector HdAkariRenderDelegate::SUPPORTED_RPRIM_TYPES = {
  HdPrimTypeTokens->mesh,
  HdPrimTypeTokens->sphere,
  HdPrimTypeTokens->cube,
  HdPrimTypeTokens->cylinder,
  HdPrimTypeTokens->cone,
  HdPrimTypeTokens->capsule,
  HdPrimTypeTokens->volume,
  HdPrimTypeTokens->basisCurves,
};

const TfTokenVector HdAkariRenderDelegate::SUPPORTED_SPRIM_TYPES = {
  HdPrimTypeTokens->camera,
  HdPrimTypeTokens->material,
  HdPrimTypeTokens->extComputation,
};

const TfTokenVector HdAkariRenderDelegate::SUPPORTED_BPRIM_TYPES = {
  HdPrimTypeTokens->renderBuffer,
  _tokens->openvdbAsset,
};

namespace {

/// Collects the tokens that a Swift delegate query enumerates into `out`.
void FillTokens(TfTokenVector &out, void *delegate,
                void (*enumerate)(void *, AKStringCallback, void *))
{
  out.clear();
  enumerate(delegate, [](const char *value, void *ctx) {
    static_cast<TfTokenVector *>(ctx)->emplace_back(value);
  }, &out);
}

}  // namespace

HdAkariRenderDelegate::HdAkariRenderDelegate()
  : HdRenderDelegate()
{
  _Initialize();
}

HdAkariRenderDelegate::HdAkariRenderDelegate(HdRenderSettingsMap const &settingsMap)
  : HdRenderDelegate(settingsMap)
{
  _Initialize();
}

void
HdAkariRenderDelegate::_Initialize()
{
  // The Swift render engine and render delegate, handed over before the renderer is selected.
  AkariHydraEnsureRenderer();
  _renderEngine = AkariHydraGetRenderEngine();
  _swiftDelegate = AkariHydraGetRenderDelegate();

  _resourceRegistry = std::make_shared<HdResourceRegistry>();
  _scene = std::make_shared<HdAkariScene>();
  _textureAtlas = std::make_shared<HdAkariTextureAtlas>();
  _renderParam = std::make_shared<HdAkariRenderParam>(_renderEngine, _hgi, _scene, _textureAtlas);

  // Swift holds references to these too.
  Tf_SharedPtrRetainReleaseHelper<HdAkariScene>::Register(_scene);
  Tf_SharedPtrRetainReleaseHelper<HdAkariTextureAtlas>::Register(_textureAtlas);
  Tf_SharedPtrRetainReleaseHelper<HdAkariRenderParam>::Register(_renderParam);
}

HdAkariRenderDelegate::~HdAkariRenderDelegate()
{
  _resourceRegistry.reset();
  _renderParam.reset(); // it references the scene and texture atlas so it goes first
  _scene.reset();
  _textureAtlas.reset();
}

void
HdAkariRenderDelegate::SetDrivers(HdDriverVector const &drivers)
{
  for (HdDriver *hdDriver : drivers) {
    if (hdDriver->name == HgiTokens->renderDriver &&
        hdDriver->driver.IsHolding<Hgi *>()) {
      _hgi = hdDriver->driver.UncheckedGet<Hgi *>();
      break;
    }
  }

  // Rebuild the shared param now that Hgi is known.
  if (_renderParam) {
    _renderParam->SetHgi(_hgi);
  }
}

const TfTokenVector &
HdAkariRenderDelegate::GetSupportedRprimTypes() const
{
  if (_swiftDelegate) {
    FillTokens(_supportedRprimTypes, _swiftDelegate, AKRenderDelegateSupportedRprimTypes);
    return _supportedRprimTypes;
  }

  return SUPPORTED_RPRIM_TYPES;
}

const TfTokenVector &
HdAkariRenderDelegate::GetSupportedSprimTypes() const
{
  if (_swiftDelegate) {
    FillTokens(_supportedSprimTypes, _swiftDelegate, AKRenderDelegateSupportedSprimTypes);
    return _supportedSprimTypes;
  }

  return SUPPORTED_SPRIM_TYPES;
}

const TfTokenVector &
HdAkariRenderDelegate::GetSupportedBprimTypes() const
{
  if (_swiftDelegate) {
    FillTokens(_supportedBprimTypes, _swiftDelegate, AKRenderDelegateSupportedBprimTypes);
    return _supportedBprimTypes;
  }

  return SUPPORTED_BPRIM_TYPES;
}

HdResourceRegistrySharedPtr HdAkariRenderDelegate::GetResourceRegistry() const { return _resourceRegistry; }

TfTokenVector HdAkariRenderDelegate::GetMaterialRenderContexts() const
{
  // The ri materials come first, so a look shades the way its own renderer renders it. A MaterialX graph comes next,
  // ahead of its preview fallback.
  return {_tokens->ri, _tokens->mtlx, TfToken(), _tokens->glslfx};
}

HdRenderParam *HdAkariRenderDelegate::GetRenderParam() const { return _renderParam.get(); }

HdRenderPassSharedPtr
HdAkariRenderDelegate::CreateRenderPass(HdRenderIndex *index,
                                        HdRprimCollection const &collection)
{
  return HdRenderPassSharedPtr(new HdAkariRenderPass(index, collection));
}

HdInstancer *
HdAkariRenderDelegate::CreateInstancer(HdSceneDelegate *delegate,
                                       SdfPath const &id)
{
  return new HdAkariInstancer(delegate, id);
}

void HdAkariRenderDelegate::DestroyInstancer(HdInstancer *instancer) { delete instancer; }

HdRprim *
HdAkariRenderDelegate::CreateRprim(TfToken const &typeId, SdfPath const &rprimId)
{
  const char *className = _swiftDelegate
      ? AKRenderDelegateRprimClassName(_swiftDelegate, typeId.GetText())
      : nullptr;

  using RprimFactoryFunc = HdRprim*(*)(const SdfPath&);
  static const std::unordered_map<TfToken, RprimFactoryFunc, TfToken::HashFunctor> factoryMap = {
    { HdPrimTypeTokens->mesh,   [](const SdfPath& id) -> HdRprim* { return new HdAkariMesh(id);   } },
    { HdPrimTypeTokens->sphere, [](const SdfPath& id) -> HdRprim* { return new HdAkariSphere(id); } },
    { HdPrimTypeTokens->cube,   [](const SdfPath& id) -> HdRprim* { return new HdAkariCube(id);   } },
    { HdPrimTypeTokens->cylinder, [](const SdfPath& id) -> HdRprim* { return new HdAkariImplicit(id, HdPrimTypeTokens->cylinder); } },
    { HdPrimTypeTokens->cone,   [](const SdfPath& id) -> HdRprim* { return new HdAkariImplicit(id, HdPrimTypeTokens->cone); } },
    { HdPrimTypeTokens->capsule, [](const SdfPath& id) -> HdRprim* { return new HdAkariImplicit(id, HdPrimTypeTokens->capsule); } },
    { HdPrimTypeTokens->volume, [](const SdfPath& id) -> HdRprim* { return new HdAkariVolume(id); } },
    { HdPrimTypeTokens->basisCurves, [](const SdfPath& id) -> HdRprim* { return new HdAkariBasisCurves(id); } }
  };

  const TfToken lookupToken(className);

  auto it = factoryMap.find(lookupToken);
  if (it != factoryMap.end()) {
    fprintf(stderr, "[akari] CreateRprim %s %s\n", lookupToken.GetText(), rprimId.GetText());
    return it->second(rprimId);
  }

  fprintf(stderr, "[akari] CreateRprim UNSUPPORTED type '%s' (%s)\n",
          typeId.GetText(), rprimId.GetText());

  return nullptr;
}

void HdAkariRenderDelegate::DestroyRprim(HdRprim *rPrim) { delete rPrim; }

HdSprim *
HdAkariRenderDelegate::CreateSprim(TfToken const &typeId, SdfPath const &sprimId)
{
  const char *className = _swiftDelegate
      ? AKRenderDelegateSprimClassName(_swiftDelegate, typeId.GetText())
      : nullptr;

  auto is = [className](const char *name) { return className && strcmp(className, name) == 0; };

  if (is("sphereLight") || is("cylinderLight") || is("diskLight") ||
      is("rectLight") || is("domeLight") || is("distantLight")) {
    return new HdAkariLight(sprimId, typeId);
  }

  if (is("camera")) {
    return new HdCamera(sprimId);
  }

  if (is("extComputation")) {
    return new HdExtComputation(sprimId);
  }

  if (is("material")) {
    return new HdAkariMaterial(sprimId);
  }

  // Anything else is accepted so bindings resolve, but nothing reads it.
  return new HdCamera(sprimId);
}

HdSprim *
HdAkariRenderDelegate::CreateFallbackSprim(TfToken const &typeId)
{
  const char *className = _swiftDelegate
      ? AKRenderDelegateSprimClassName(_swiftDelegate, typeId.GetText())
      : nullptr;

  auto is = [className](const char *name) { return className && strcmp(className, name) == 0; };

  if (is("sphereLight") || is("cylinderLight") || is("diskLight") ||
      is("rectLight") || is("domeLight") || is("distantLight")) {
    return new HdAkariLight(SdfPath::EmptyPath(), typeId);
  }

  if (is("camera")) {
    return new HdCamera(SdfPath::EmptyPath());
  }

  if (is("extComputation")) {
    return new HdExtComputation(SdfPath::EmptyPath());
  }

  if (is("material")) {
    return new HdAkariMaterial(SdfPath::EmptyPath());
  }

  return new HdCamera(SdfPath::EmptyPath());
}

void HdAkariRenderDelegate::DestroySprim(HdSprim *sPrim) { delete sPrim; }

HdBprim *
HdAkariRenderDelegate::CreateBprim(TfToken const &typeId, SdfPath const &bprimId)
{
  const char *className = _swiftDelegate
      ? AKRenderDelegateBprimClassName(_swiftDelegate, typeId.GetText())
      : nullptr;

  auto is = [className](const char *name) { return className && strcmp(className, name) == 0; };

  if (is("renderBuffer")) {
    return new HdAkariRenderBuffer(bprimId);
  }

  if (is("openvdbAsset")) {
    return new HdAkariField(bprimId);
  }

  if (is("renderSettings")) {
    return new HdAkariRenderSettings(bprimId);
  }

  return nullptr;
}

HdBprim *
HdAkariRenderDelegate::CreateFallbackBprim(TfToken const &typeId)
{
  const char *className = _swiftDelegate
      ? AKRenderDelegateBprimClassName(_swiftDelegate, typeId.GetText())
      : nullptr;

  auto is = [className](const char *name) { return className && strcmp(className, name) == 0; };

  if (is("renderBuffer")) {
    return new HdAkariRenderBuffer(SdfPath::EmptyPath());
  }

  if (is("openvdbAsset")) {
    return new HdAkariField(SdfPath::EmptyPath());
  }

  if (is("renderSettings")) {
    return new HdAkariRenderSettings(SdfPath::EmptyPath());
  }

  return nullptr;
}

void HdAkariRenderDelegate::DestroyBprim(HdBprim *bPrim) { delete bPrim; }

void
HdAkariRenderDelegate::CommitResources(HdChangeTracker * /*tracker*/)
{
  // The engine uploads resources each frame, so here the array bins only age.
  HdAkariPruneArrayBins();

  // The sync is over here, so the meshes that a material sync asked for can be sent to Hydra safely.
  HdAkariSendMaterialUsersDirty();
}

HdAovDescriptor
HdAkariRenderDelegate::GetDefaultAovDescriptor(TfToken const &name) const
{
  int32_t formatCode = AK_AOV_FORMAT_INVALID;
  if (_swiftDelegate) {
    formatCode = AKRenderDelegateDefaultAovDescriptor(_swiftDelegate, name.GetText());
  }

  switch (formatCode) {
    case AK_AOV_FORMAT_COLOR:
      return HdAovDescriptor(HdFormatFloat16Vec4, /*multiSampled*/ false,
                             VtValue(GfVec4f(0.0f, 0.0f, 0.0f, 1.0f)));
    case AK_AOV_FORMAT_DEPTH:
      return HdAovDescriptor(HdFormatFloat32, false, VtValue(1.0f));
    case AK_AOV_FORMAT_ID:
      return HdAovDescriptor(HdFormatInt32, false, VtValue(-1));
    default:
      return HdAovDescriptor();
  }
}

namespace {

/// Returns a setting value that the Swift engine reported, as the VtValue that Hydra hosts expect.
VtValue SettingValue(int32_t kind, const double *numbers, const char *text)
{
  const double number = numbers ? numbers[0] : 0.0;
  switch (kind) {
    case 0: return VtValue(number != 0.0);
    case 1: return VtValue(int(number));
    case 2: return VtValue(float(number));
    case 4: return numbers ? VtValue(GfVec3f(float(numbers[0]), float(numbers[1]), float(numbers[2]))) : VtValue(GfVec3f(0.0f));
    default: return VtValue(std::string(text ? text : ""));
  }
}

}  // namespace

HdRenderSettingDescriptorList
HdAkariRenderSettingDescriptors(void *engine)
{
  HdRenderSettingDescriptorList descriptors;
  if (!engine) return descriptors;

  AKRenderEngineSettingDescriptors(engine, [](const char *key, const char *name, int32_t kind,
                                              const double *numbers, const char *text, void *ctx) {
    static_cast<HdRenderSettingDescriptorList *>(ctx)->push_back({name, TfToken(key), SettingValue(kind, numbers, text)});
  }, &descriptors);

  return descriptors;
}

HdRenderSettingDescriptorList
HdAkariRenderDelegate::GetRenderSettingDescriptors() const
{
  return HdAkariRenderSettingDescriptors(_renderEngine);
}

void
HdAkariRenderDelegate::SetRenderSetting(TfToken const &key, VtValue const &value)
{
  // The base keeps the map and bumps the settings version either way.
  HdRenderDelegate::SetRenderSetting(key, value);
  if (!_renderEngine) return;

  HdAkariRenderSettingValue setting;
  if (!HdAkariRenderSettingParts(value, &setting)) return;

  const double numbers[3] = {setting.x, setting.y, setting.z};
  AKRenderEngineSetSetting(_renderEngine, key.GetText(), setting.kind, numbers, setting.text.c_str());
}

TfTokenVector
HdAkariRenderDelegate::GetRenderSettingsNamespaces() const
{
  // Only the Akari attributes on a render settings prim reach the engine.
  return {TfToken("akari")};
}

VtValue
HdAkariRenderDelegate::GetRenderSetting(TfToken const &key) const
{
  VtValue live;
  if (_renderEngine && AKRenderEngineGetSetting(_renderEngine, key.GetText(), [](const char *, const char *, int32_t kind,
                                                                                  const double *numbers, const char *text, void *ctx) {
        *static_cast<VtValue *>(ctx) = SettingValue(kind, numbers, text);
      }, &live)) {
    return live;
  }

  return HdRenderDelegate::GetRenderSetting(key);
}

PXR_NAMESPACE_CLOSE_SCOPE
