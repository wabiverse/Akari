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
# include <Hd/instancedBySchema.h>
# include <Hd/instancerTopologySchema.h>
# include <Hd/primOriginSchema.h>
# include <Hd/renderIndex.h>
# include <Hd/sceneIndex.h>
#else
# include <pxr/pxr.h>
# include <pxr/imaging/hd/instancedBySchema.h>
# include <pxr/imaging/hd/instancerTopologySchema.h>
# include <pxr/imaging/hd/primOriginSchema.h>
# include <pxr/imaging/hd/renderIndex.h>
# include <pxr/imaging/hd/sceneIndex.h>
#endif

#include "HdAkari/primSources.h"
#include "HdAkari/instancer.h"
#include "HdAkari/scene.h"

#include <algorithm>
#include <memory>
#include <mutex>
#include <unordered_map>

PXR_NAMESPACE_OPEN_SCOPE

namespace {

/// Where the instances of a prototype are on the stage.
struct Places
{
  /// How many instances are drawn.
  size_t count = 0;

  /// The prim that each drawn instance is, or nothing when its instancer makes them all from one prim.
  SdfPathVector paths;
};

using PlacesByPrototype = std::unordered_map<SdfPath, std::shared_ptr<Places const>, SdfPath::Hash>;

/// Where a drawn mesh comes from on the stage.
struct Source
{
  int32_t primId = -1;

  /// The mesh's own path, which starts at each of its places when it has any.
  SdfPath path;
  std::shared_ptr<Places const> places;
};

SdfPath OriginOf(HdContainerDataSourceHandle const &ds)
{
  HdPrimOriginSchema schema = HdPrimOriginSchema::GetFromParent(ds);
  return schema ? schema.GetOriginPath(HdPrimOriginSchemaTokens->scenePath) : SdfPath();
}

/// Puts a path after the place it starts at, or returns an empty path when that place isn't known.
SdfPath Join(SdfPath const &place, SdfPath const &path)
{
  if (path.IsEmpty()) return place;
  if (path.IsAbsolutePath()) return path;
  return place.IsEmpty() ? SdfPath() : place.AppendPath(path);
}

/// Returns the prototype that a prim is in, or the prim itself when its instancer doesn't tell.
SdfPath PrototypeOf(SdfPath const &path, HdInstancedBySchema const &instancedBy)
{
  if (HdPathArrayDataSourceHandle roots = instancedBy.GetPrototypeRoots()) {
    for (SdfPath const &root : roots->GetTypedValue(0.0f)) {
      if (path.HasPrefix(root)) return root;
    }
  }

  return path;
}

/// Returns the instances of a prim in the order that Akari draws them, or null when nothing instances it.
std::shared_ptr<Places const> ReadPlaces(HdSceneIndexBase const &index,
                                         SdfPath const &path,
                                         HdContainerDataSourceHandle const &ds,
                                         PlacesByPrototype &known)
{
  HdInstancedBySchema instancedBy = HdInstancedBySchema::GetFromParent(ds);
  HdPathArrayDataSourceHandle instancers = instancedBy ? instancedBy.GetPaths() : nullptr;
  if (!instancers) return nullptr;

  const VtArray<SdfPath> instancerPaths = instancers->GetTypedValue(0.0f);
  if (instancerPaths.empty()) return nullptr;

  const SdfPath prototype = PrototypeOf(path, instancedBy);
  const auto found = known.find(prototype);
  if (found != known.end()) return found->second;

  auto places = std::make_shared<Places>();
  known.emplace(prototype, places);

  SdfPath const &instancer = instancerPaths.cdata()[0];
  HdContainerDataSourceHandle const instancerSource = index.GetPrim(instancer).dataSource;
  HdInstancerTopologySchema topology = HdInstancerTopologySchema::GetFromParent(instancerSource);
  if (!topology) return places;

  const VtArray<int> indices = topology.ComputeInstanceIndicesForProto(prototype);
  std::shared_ptr<Places const> const outer = ReadPlaces(index, instancer, instancerSource, known);
  const std::vector<size_t> order = HdAkariInstanceOrder(indices.size() * (outer ? outer->count : 1));
  places->count = order.size();

  VtArray<SdfPath> locations;
  if (HdPathArrayDataSourceHandle locationsSource = topology.GetInstanceLocations()) {
    locations = locationsSource->GetTypedValue(0.0f);
  }

  const bool outerNamed = outer && !outer->paths.empty();
  if (locations.empty() && !outerNamed) return places;

  SdfPathVector inner;
  inner.reserve(indices.size());
  for (int i : indices) {
    const bool isListed = i >= 0 && size_t(i) < locations.size();
    inner.push_back(isListed ?OriginOf(index.GetPrim(locations.cdata()[i]).dataSource) : SdfPath());
  }

  places->paths.reserve(order.size());
  for (size_t i : order) {
    const SdfPath place = outerNamed ? outer->paths[i / inner.size()] : SdfPath();
    places->paths.push_back(Join(place, inner[i % inner.size()]));
  }

  return places;
}

/// Finds which of the asked for prims a path is at or under, taking the nearest one.
class Finder
{
public:
  explicit Finder(SdfPathVector const &paths)
  {
    for (size_t i = 0; i < paths.size(); ++i) {
      if (!paths[i].IsAbsolutePath()) continue;

      _labels.emplace(paths[i], int32_t(i) + 1);
      for (SdfPath p = paths[i].GetParentPath(); !p.IsEmpty(); p = p.GetParentPath()) {
        if (!_above.insert(p).second) break;
      }
    }
  }

  /// Returns the label of a path, or zero when none of the prims hold it.
  int32_t LabelOf(SdfPath const &path) const
  {
    // The parents of a relative path go on forever.
    if (!path.IsAbsolutePath()) return 0;

    for (SdfPath p = path; !p.IsEmpty() && !p.IsAbsoluteRootPath(); p = p.GetParentPath()) {
      const auto found = _labels.find(p);
      if (found != _labels.end()) return found->second;
    }

    return 0;
  }

  /// Whether any of the prims is under a path.
  bool IsAbove(SdfPath const &path) const
  {
    return _above.count(path) > 0;
  }

private:
  std::unordered_map<SdfPath, int32_t, SdfPath::Hash> _labels;
  std::unordered_set<SdfPath, SdfPath::Hash> _above;
};

} // namespace

/// Remembers where the drawn meshes come from until their prim ids change.
class HdAkariPrimSources
{
public:
  void SetSceneIndex(HdSceneIndexBaseRefPtr const &index)
  {
    std::lock_guard<std::mutex> lock(_mutex);
    if (_index == index) return;

    _index = index;
    _isRead = false;
  }

  HdAkariPrimLabels Label(HdAkariScene const &scene, SdfPathVector const &paths, bool refresh)
  {
    std::lock_guard<std::mutex> lock(_mutex);
    _Read(scene, refresh);

    const Finder finder(paths);
    HdAkariPrimLabels out;
    std::vector<bool> seen(paths.size() + 1, false);

    for (Source const &source : _sources) {
      if (source.primId < 0) continue;

      const int32_t label = source.places && !source.places->paths.empty()
        ? _LabelPlaces(source, finder, out.slots, seen)
        : finder.LabelOf(source.path);
      if (label == 0) continue;

      if (size_t(source.primId) >= out.labels.size()) out.labels.resize(size_t(source.primId) + 1, 0);
      out.labels[size_t(source.primId)] = label;
      seen[size_t(label)] = true;
    }

    out.found = size_t(std::count(seen.begin(), seen.end(), true));
    return out;
  }

private:
  void _Read(HdAkariScene const &scene, bool refresh)
  {
    const uint64_t revision = scene.PrimIdRevision();
    if (_isRead && !refresh && revision == _revision) return;

    _sources.clear();
    _revision = revision;
    _isRead = true;

    HdSceneIndexBaseRefPtr const index = _index;
    if (!index) return;

    // Only drawn meshes are looked up. One whose instances are all hidden has no place on the stage to start from.
    PlacesByPrototype known;
    for (auto const &[id, primId] : scene.DrawnPrims()) {
      HdContainerDataSourceHandle const ds = index->GetPrim(id).dataSource;
      Source source;
      source.primId = primId;
      source.places = ReadPlaces(*index, id, ds, known);
      source.path = OriginOf(ds);

      // A mesh that was merged from others stands for the whole prototype it is in.
      if (source.path.IsEmpty()) source.path = OriginOf(index->GetPrim(id.GetParentPath()).dataSource);
      _sources.push_back(std::move(source));
    }
  }

  /// Labels a mesh whose instances are prims of their own, and lists the covered ones when some are left out.
  static int32_t _LabelPlaces(Source const &source,
                              Finder const &finder,
                              std::vector<HdAkariInstanceSlot> &slots,
                              std::vector<bool> &seen)
  {
    SdfPathVector const &places = source.places->paths;
    const size_t start = slots.size();
    int32_t first = 0;

    for (size_t i = 0; i < places.size(); ++i) {
      // The full path is only made for an instance that a prim inside of was asked about.
      const int32_t label = finder.IsAbove(places[i]) ? finder.LabelOf(Join(places[i], source.path))
                                                      : finder.LabelOf(places[i]);
      if (label == 0) continue;

      if (first == 0) first = label;
      seen[size_t(label)] = true;
      slots.push_back({source.primId, int32_t(i)});
    }

    if (slots.size() - start == places.size()) slots.resize(start);
    return first;
  }

  std::mutex _mutex;
  HdSceneIndexBasePtr _index;
  std::vector<Source> _sources;
  uint64_t _revision = 0;
  bool _isRead = false;
};

std::shared_ptr<HdAkariPrimSources>
HdAkariMakePrimSources()
{
  return std::make_shared<HdAkariPrimSources>();
}

void
HdAkariReadSourcesFrom(HdAkariScene *scene, HdRenderIndex const *index)
{
  if (scene && index) scene->PrimSources().SetSceneIndex(index->GetTerminalSceneIndex());
}

HdAkariPrimLabels
HdAkariLabelPrims(HdAkariScene *scene, SdfPathVector const &paths, bool refresh)
{
  return scene ? scene->PrimSources().Label(*scene, paths, refresh) : HdAkariPrimLabels();
}

PXR_NAMESPACE_CLOSE_SCOPE
