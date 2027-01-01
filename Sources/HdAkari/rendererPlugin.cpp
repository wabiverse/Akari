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
# include <Hd/rendererPluginRegistry.h>
# include <Hd/sceneIndexPlugin.h>
# include <Hd/sceneIndexPluginRegistry.h>
# include <Hd/filteringSceneIndex.h>
# include <Hd/legacyDisplayStyleSchema.h>
# include <Hd/materialBindingsSchema.h>
# include <Hd/meshSchema.h>
# include <Hd/overlayContainerDataSource.h>
# include <Hd/primvarsSchema.h>
# include <Hd/renderSettingDescriptorSchema.h>
# include <Hd/retainedDataSource.h>
# include <Hd/sceneIndexCreateArgsSchema.h>
# include <Hd/visibilitySchema.h>
# include <Hd/xformSchema.h>
# include <Tf/registryManager.h>
# include <Tf/type.h>
#else
# include <pxr/pxr.h>
# include <pxr/imaging/hd/rendererPluginRegistry.h>
# include <pxr/imaging/hd/sceneIndexPlugin.h>
# include <pxr/imaging/hd/sceneIndexPluginRegistry.h>
# include <pxr/imaging/hd/filteringSceneIndex.h>
# include <pxr/imaging/hd/legacyDisplayStyleSchema.h>
# include <pxr/imaging/hd/materialBindingsSchema.h>
# include <pxr/imaging/hd/meshSchema.h>
# include <pxr/imaging/hd/overlayContainerDataSource.h>
# include <pxr/imaging/hd/primvarsSchema.h>
# include <pxr/imaging/hd/renderSettingDescriptorSchema.h>
# include <pxr/imaging/hd/retainedDataSource.h>
# include <pxr/imaging/hd/sceneIndexCreateArgsSchema.h>
# include <pxr/imaging/hd/visibilitySchema.h>
# include <pxr/imaging/hd/xformSchema.h>
# include <pxr/base/tf/registryManager.h>
# include <pxr/base/tf/type.h>
#endif

#include "HdAkari/rendererPlugin.h"
#include "HdAkari/renderDelegate.h"
#include "HdAkari/akariBridge.h"
#include "HdAkari/prototypeMerging.h"
#include "HdAkari/stageInfo.h"

#include <algorithm>
#include <atomic>
#include <cstdlib>
#include <cstring>
#include <mutex>
#include <unordered_map>
#include <vector>

PXR_NAMESPACE_OPEN_SCOPE

// Register Akari with the Hydra renderer plugin registry.
TF_REGISTRY_FUNCTION(TfType)
{
  HdRendererPluginRegistry::Define<HdAkariRendererPlugin>();
}

// Merges each instancer prototype's meshes ahead of the render index. `AKARI_MERGE_PROTOTYPES=0` leaves them as
// authored.
TF_REGISTRY_FUNCTION(HdSceneIndexPlugin)
{
  HdSceneIndexPluginRegistry::GetInstance().RegisterSceneIndexForRenderer(
    "Akari",
    [](std::string const &, HdSceneIndexBaseRefPtr const &input, HdContainerDataSourceHandle const &)
      -> HdSceneIndexBaseRefPtr {
      const char *env = std::getenv("AKARI_MERGE_PROTOTYPES");
      if (env && std::strcmp(env, "0") == 0) return input;

      return HdAkariPrototypeMergingSceneIndex::New(input);
    },
    nullptr, 0, HdSceneIndexPluginRegistry::InsertionOrderAtEnd);
}

namespace {

/// The prims that a running game hid, along with everything under them, read by every Akari scene index as it hands out
/// prims.
struct LiveHidden
{
  std::mutex lock;
  SdfPathSet paths;

  /// The prims that the game showed again. One of them is seen even if the stage leaves it invisible.
  SdfPathSet revealed;

  /// Whether the game touched any, so a scene without a game never takes the lock.
  std::atomic<bool> any{false};
};

LiveHidden &liveHidden()
{
  static LiveHidden hidden;
  return hidden;
}

/// Returns whether a game hid the prim or one above it.
bool isLiveHidden(SdfPath const &path)
{
  LiveHidden &hidden = liveHidden();
  if (!hidden.any.load(std::memory_order_acquire)) return false;

  std::lock_guard<std::mutex> lock(hidden.lock);

  for (SdfPath p = path; !p.IsEmpty() && p != SdfPath::AbsoluteRootPath(); p = p.GetParentPath()) {
    if (hidden.paths.count(p)) return true;
  }
  return false;
}

/// Returns whether a game showed this very prim after the stage or the game itself had it hidden.
bool isLiveRevealed(SdfPath const &path)
{
  LiveHidden &hidden = liveHidden();
  if (!hidden.any.load(std::memory_order_acquire)) return false;

  std::lock_guard<std::mutex> lock(hidden.lock);
  return hidden.revealed.count(path) > 0;
}

/// Returns a data source that says only whether a prim is visible.
HdContainerDataSourceHandle visibilitySource(bool visible)
{
  return HdRetainedContainerDataSource::New(
    HdVisibilitySchema::GetSchemaToken(),
    HdVisibilitySchema::Builder().SetVisibility(HdRetainedTypedSampledDataSource<bool>::New(visible)).Build());
}

TF_DECLARE_WEAK_AND_REF_PTRS(HdAkariMeshDirtyingSceneIndex);

/// Passes the scene through and tells Hydra that a mesh changed when Kraken edits something Hydra does not track. It
/// also keeps whatever a running game hid out of view, without anything written to the stage.
class HdAkariMeshDirtyingSceneIndex final : public HdSingleInputFilteringSceneIndexBase
{
public:
  static HdAkariMeshDirtyingSceneIndexRefPtr New(HdSceneIndexBaseRefPtr const &input)
  {
    return TfCreateRefPtr(new HdAkariMeshDirtyingSceneIndex(input));
  }

  HdSceneIndexPrim GetPrim(SdfPath const &primPath) const override
  {
    HdSceneIndexPrim prim = _GetInputSceneIndex()->GetPrim(primPath);
    if (!prim.dataSource) return prim;

    static const HdContainerDataSourceHandle hidden = visibilitySource(false);
    static const HdContainerDataSourceHandle seen = visibilitySource(true);
    if (isLiveHidden(primPath)) prim.dataSource = HdOverlayContainerDataSource::New(hidden, prim.dataSource);
    else if (isLiveRevealed(primPath)) prim.dataSource = HdOverlayContainerDataSource::New(seen, prim.dataSource);
    return prim;
  }

  /// Tells Hydra that the prim and everything under it changed visibility.
  void DirtyVisibility(SdfPath const &path)
  {
    if (!_IsObserved()) return;

    HdSceneIndexObserver::DirtiedPrimEntries entries;
    std::vector<SdfPath> stack{path};
    while (!stack.empty()) {
      const SdfPath p = stack.back();
      stack.pop_back();
      entries.emplace_back(p, HdDataSourceLocatorSet{HdVisibilitySchema::GetDefaultLocator()});
      for (SdfPath const &child : _GetInputSceneIndex()->GetChildPrimPaths(p)) {
        stack.push_back(child);
      }
    }
    _SendPrimsDirtied(entries);
  }

  SdfPathVector GetChildPrimPaths(SdfPath const &primPath) const override
  {
    return _GetInputSceneIndex()->GetChildPrimPaths(primPath);
  }

  void Dirty(SdfPath const &path, HdDataSourceLocatorSet const &locators, bool meshesOnly)
  {
    if (!_IsObserved()) return;

    const TfToken type = GetPrim(path).primType;
    if (type.IsEmpty() || (meshesOnly && type != HdPrimTypeTokens->mesh)) return;
    _SendPrimsDirtied({{path, locators}});
  }

protected:
  explicit HdAkariMeshDirtyingSceneIndex(HdSceneIndexBaseRefPtr const &input) : HdSingleInputFilteringSceneIndexBase(input) {}

  void _PrimsAdded(HdSceneIndexBase const &, HdSceneIndexObserver::AddedPrimEntries const &entries) override
  {
    _SendPrimsAdded(entries);
  }

  void _PrimsRemoved(HdSceneIndexBase const &, HdSceneIndexObserver::RemovedPrimEntries const &entries) override
  {
    _SendPrimsRemoved(entries);
  }

  void _PrimsDirtied(HdSceneIndexBase const &, HdSceneIndexObserver::DirtiedPrimEntries const &entries) override
  {
    _SendPrimsDirtied(entries);
  }
};

std::mutex dirtyingLock;
std::vector<HdAkariMeshDirtyingSceneIndexPtr> dirtying;

}

namespace {

/// Tells every live Akari scene index that these meshes changed where `locators` say.
void markDirty(SdfPathVector const &paths, HdDataSourceLocatorSet const &locators, bool meshesOnly)
{
  std::vector<HdAkariMeshDirtyingSceneIndexPtr> live;
  {
    std::lock_guard<std::mutex> lock(dirtyingLock);
    dirtying.erase(std::remove_if(dirtying.begin(), dirtying.end(), [](auto const &index) { return !index; }),
                   dirtying.end());
    live = dirtying;
  }

  for (auto const &index : live) {
    if (!index) continue;
    for (SdfPath const &path : paths) {
      index->Dirty(path, locators, meshesOnly);
    }
  }
}

}

void
HdAkariMarkMeshDirty(std::string const &path)
{
  if (!SdfPath::IsValidPathString(path)) return;

  HdDataSourceLocatorSet locators;
  locators.insert(HdMeshSchema::GetTopologyLocator());
  locators.insert(HdLegacyDisplayStyleSchema::GetRefineLevelLocator());
  markDirty({SdfPath(path)}, locators, true);
}

namespace {

/// Meshes whose material changed during a sync, held until the sync is over.
std::mutex materialUsersLock;
SdfPathSet materialUsers;

/// The ones of them that lay out their uvs again too.
SdfPathSet materialRebuilds;

}

void
HdAkariMarkMaterialUsersDirty(SdfPathVector const &paths, bool rebuilds)
{
  // A material changes while Hydra syncs it, and a dirty notice sent then reaches a render index in the middle of its
  // sync. So the meshes wait here, and the render delegate sends them once the sync is over.
  std::lock_guard<std::mutex> lock(materialUsersLock);
  materialUsers.insert(paths.begin(), paths.end());
  if (rebuilds) materialRebuilds.insert(paths.begin(), paths.end());
}

void
HdAkariSendMaterialUsersDirty()
{
  SdfPathVector paths, rebuilds;
  {
    std::lock_guard<std::mutex> lock(materialUsersLock);
    if (materialUsers.empty()) return;

    paths.assign(materialUsers.begin(), materialUsers.end());
    rebuilds.assign(materialRebuilds.begin(), materialRebuilds.end());
    materialUsers.clear();
    materialRebuilds.clear();
  }

  markDirty(paths, HdDataSourceLocatorSet{HdMaterialBindingsSchema::GetDefaultLocator()}, false);
  markDirty(rebuilds, HdDataSourceLocatorSet{HdMeshSchema::GetTopologyLocator()}, true);
}

namespace {

/// Prims that a running game moved since Hydra last pulled a frame.
std::mutex movedLock;
SdfPathSet moved;

}

void
HdAkariQueueXformDirty(std::string const &path)
{
  if (!SdfPath::IsValidPathString(path)) return;

  std::lock_guard<std::mutex> lock(movedLock);
  moved.insert(SdfPath(path));
}

void
HdAkariSendXformsDirty()
{
  SdfPathVector paths;
  {
    std::lock_guard<std::mutex> lock(movedLock);
    if (moved.empty()) return;

    paths.assign(moved.begin(), moved.end());
    moved.clear();
  }

  // Every Akari render index hears it, the viewport's as much as a preview's, and any prim that draws takes it.
  markDirty(paths, HdDataSourceLocatorSet{HdXformSchema::GetDefaultLocator()}, false);
}

namespace {

/// The joints that a running game poses each skinned mesh with, by mesh path.
struct LiveSkins
{
  std::mutex lock;
  std::unordered_map<SdfPath, std::vector<float>, SdfPath::Hash> matrices;

  /// Meshes with new joints that Hydra hasn't been told about yet.
  SdfPathSet changed;
};

LiveSkins &liveSkins()
{
  static LiveSkins skins;
  return skins;
}

}

void
HdAkariSetLiveSkin(std::string const &path, float const *matrices, size_t count)
{
  if (!matrices || count == 0 || !SdfPath::IsValidPathString(path)) return;

  const SdfPath id(path);
  LiveSkins &skins = liveSkins();
  std::lock_guard<std::mutex> lock(skins.lock);
  skins.matrices[id].assign(matrices, matrices + count * 16);
  skins.changed.insert(id);
}

void
HdAkariClearLiveSkins()
{
  LiveSkins &skins = liveSkins();
  std::lock_guard<std::mutex> lock(skins.lock);

  // Every mesh that was posed syncs once more, to pick its stage joints back up.
  for (auto const &entry : skins.matrices) {
    skins.changed.insert(entry.first);
  }
  skins.matrices.clear();
}

void
HdAkariClearLiveSkin(std::string const &path)
{
  if (!SdfPath::IsValidPathString(path)) return;

  const SdfPath id(path);
  LiveSkins &skins = liveSkins();
  std::lock_guard<std::mutex> lock(skins.lock);

  // The mesh syncs once more to pick its stage joints back up, but only when something posed it live.
  if (skins.matrices.erase(id) > 0) skins.changed.insert(id);
}

void
HdAkariSendLiveSkins()
{
  SdfPathVector paths;
  {
    LiveSkins &skins = liveSkins();
    std::lock_guard<std::mutex> lock(skins.lock);
    if (skins.changed.empty()) return;

    paths.assign(skins.changed.begin(), skins.changed.end());
    skins.changed.clear();
  }

  // To Hydra, a new pose is only moved points, so a mesh keeps its triangles and material. Hair is posed this way too.
  markDirty(paths, HdDataSourceLocatorSet{HdPrimvarsSchema::GetPointsLocator()}, false);
}

bool
HdAkariLiveSkin(SdfPath const &path, std::vector<float> *matrices)
{
  LiveSkins &skins = liveSkins();
  std::lock_guard<std::mutex> lock(skins.lock);
  const auto it = skins.matrices.find(path);
  if (it == skins.matrices.end()) return false;

  if (matrices) *matrices = it->second;
  return true;
}

namespace {

/// Prims that a running game hid or showed since Hydra last pulled a frame.
std::mutex shownLock;
SdfPathSet shown;

}

void
HdAkariSetLiveHidden(std::string const &path, bool hidden)
{
  if (!SdfPath::IsValidPathString(path)) return;

  const SdfPath id(path);
  {
    LiveHidden &live = liveHidden();
    std::lock_guard<std::mutex> lock(live.lock);
    const size_t taken = (hidden ? live.revealed : live.paths).erase(id);
    const bool added = (hidden ? live.paths : live.revealed).insert(id).second;
    live.any.store(true, std::memory_order_release);
    if (taken == 0 && !added) return;
  }

  std::lock_guard<std::mutex> lock(shownLock);
  shown.insert(id);
}

bool
HdAkariIsLiveHidden(SdfPath const &path)
{
  return isLiveHidden(path);
}

void
HdAkariClearLiveHidden()
{
  SdfPathSet paths;
  {
    LiveHidden &live = liveHidden();
    std::lock_guard<std::mutex> lock(live.lock);
    paths.swap(live.paths);
    paths.insert(live.revealed.begin(), live.revealed.end());
    live.revealed.clear();
    live.any.store(false, std::memory_order_release);
  }

  std::lock_guard<std::mutex> lock(shownLock);
  shown.insert(paths.begin(), paths.end());
}

void
HdAkariSendLiveHidden()
{
  SdfPathVector paths;
  {
    std::lock_guard<std::mutex> lock(shownLock);
    if (shown.empty()) return;

    paths.assign(shown.begin(), shown.end());
    shown.clear();
  }

  std::vector<HdAkariMeshDirtyingSceneIndexPtr> live;
  {
    std::lock_guard<std::mutex> lock(dirtyingLock);
    live = dirtying;
  }

  for (auto const &index : live) {
    if (!index) continue;
    for (SdfPath const &path : paths) {
      index->DirtyVisibility(path);
    }
  }
}

// Lets Kraken resync a mesh after edits that Hydra ignores, like its own subdivision levels.
TF_REGISTRY_FUNCTION(HdSceneIndexPlugin)
{
  HdSceneIndexPluginRegistry::GetInstance().RegisterSceneIndexForRenderer(
    "Akari",
    [](std::string const &, HdSceneIndexBaseRefPtr const &input, HdContainerDataSourceHandle const &)
      -> HdSceneIndexBaseRefPtr {
      HdAkariMeshDirtyingSceneIndexRefPtr index = HdAkariMeshDirtyingSceneIndex::New(input);
      std::lock_guard<std::mutex> lock(dirtyingLock);
      dirtying.push_back(HdAkariMeshDirtyingSceneIndexPtr(index));
      return index;
    },
    nullptr, 0, HdSceneIndexPluginRegistry::InsertionOrderAtEnd);
}

PXR_NAMESPACE_CLOSE_SCOPE

/// When linked statically, nothing references this file, so Swift calls this to keep the linker from dropping its
/// registry functions.
extern "C" void AkariHdEnsureLinked(void) {}

PXR_NAMESPACE_OPEN_SCOPE

HdRenderDelegate *
HdAkariRendererPlugin::CreateRenderDelegate()
{
  return new HdAkariRenderDelegate();
}

HdRenderDelegate *
HdAkariRendererPlugin::CreateRenderDelegate(
    HdRenderSettingsMap const &settingsMap)
{
  return new HdAkariRenderDelegate(settingsMap);
}

void
HdAkariRendererPlugin::DeleteRenderDelegate(HdRenderDelegate *renderDelegate)
{
  delete renderDelegate;
}

HdContainerDataSourceHandle
HdAkariRendererPlugin::GetSceneIndexCreateArgs() const
{
  // The engine that the next delegate draws with, whose live values are the defaults.
  AkariHydraEnsureRenderer();
  const HdRenderSettingDescriptorList descriptors = HdAkariRenderSettingDescriptors(AkariHydraGetRenderEngine());
  if (descriptors.empty()) return {};

  std::vector<TfToken> names;
  std::vector<HdDataSourceBaseHandle> values;
  names.reserve(descriptors.size());
  values.reserve(descriptors.size());
  for (HdRenderSettingDescriptor const &descriptor : descriptors) {
    names.push_back(descriptor.key);
    values.push_back(HdRenderSettingDescriptorSchema::Builder()
                       .SetName(HdRetainedTypedSampledDataSource<std::string>::New(descriptor.name))
                       .SetDefaultValue(HdRetainedSampledDataSource::New(descriptor.defaultValue))
                       .Build());
  }

  return HdSceneIndexCreateArgsSchema::Builder()
    .SetRenderSettingDescriptors(HdRetainedContainerDataSource::New(names.size(), names.data(), values.data()))
    .Build();
}

bool
HdAkariRendererPlugin::IsSupported(
    const HdRendererCreateArgsSchema & /*rendererCreateArgs*/,
    std::string * /*reasonWhyNot*/) const
{
  // Akari is available wherever Hydra runs.
  return true;
}

PXR_NAMESPACE_CLOSE_SCOPE
