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
# include <Gf/matrix4d.h>
# include <Gf/matrix4f.h>
# include <Gf/quatd.h>
# include <Gf/quatf.h>
# include <Gf/quath.h>
# include <Gf/vec2d.h>
# include <Gf/vec2f.h>
# include <Gf/vec2i.h>
# include <Gf/vec3i.h>
# include <Gf/vec3d.h>
# include <Gf/vec3f.h>
# include <Gf/vec3h.h>
# include <Sdf/abstractData.h>
# include <Sdf/assetPath.h>
# include <Sdf/attributeSpec.h>
# include <Sdf/changeBlock.h>
# include <Sdf/layerStateDelegate.h>
# include <Tf/diagnosticMgr.h>
# include <Tf/stringUtils.h>
# include <Pcp/layerStack.h>
# include <Pcp/primIndex.h>
# include <Usd/attributeQuery.h>
# include <Usd/editTarget.h>
# include <Usd/flattenUtils.h>
# include <Usd/resolveTarget.h>
# include <Usd/stage.h>
# include <Vt/array.h>
# include <Vt/types.h>
#else
# include <pxr/pxr.h>
# include <pxr/base/gf/matrix4d.h>
# include <pxr/base/gf/matrix4f.h>
# include <pxr/base/gf/quatd.h>
# include <pxr/base/gf/quatf.h>
# include <pxr/base/gf/quath.h>
# include <pxr/base/gf/vec2d.h>
# include <pxr/base/gf/vec2f.h>
# include <pxr/base/gf/vec2i.h>
# include <pxr/base/gf/vec3i.h>
# include <pxr/base/gf/vec3d.h>
# include <pxr/base/gf/vec3f.h>
# include <pxr/base/gf/vec3h.h>
# include <pxr/usd/sdf/abstractData.h>
# include <pxr/usd/sdf/assetPath.h>
# include <pxr/usd/sdf/attributeSpec.h>
# include <pxr/usd/sdf/changeBlock.h>
# include <pxr/usd/sdf/layerStateDelegate.h>
# include <pxr/base/tf/diagnosticMgr.h>
# include <pxr/base/tf/stringUtils.h>
# include <pxr/usd/pcp/layerStack.h>
# include <pxr/usd/pcp/primIndex.h>
# include <pxr/usd/usd/attributeQuery.h>
# include <pxr/usd/usd/editTarget.h>
# include <pxr/usd/usd/flattenUtils.h>
# include <pxr/usd/usd/resolveTarget.h>
# include <pxr/usd/usd/stage.h>
# include <pxr/base/vt/array.h>
# include <pxr/base/vt/types.h>
#endif

#include "HdAkari/authoring.h"

#include "Gf/half.h"
#include "Gf/interval.h"
#include "Gf/matrix4d.h"
#include "Gf/quatf.h"
#include "Gf/vec2d.h"
#include "Gf/vec3f.h"
#include "Gf/vec3h.h"
#include "Sdf/types.h"
#include "Ts/knot.h"
#include "Ts/spline.h"
#include "Ts/types.h"
#include "UsdUtils/localizeAsset.h"

#include <algorithm>
#include <cmath>
#include <cstdio>
#include <deque>
#include <filesystem>
#include <functional>
#include <limits>
#include <mutex>
#include <optional>
#include <utility>
#include <vector>

PXR_NAMESPACE_OPEN_SCOPE

namespace {

class Journal;
TF_DECLARE_WEAK_AND_REF_PTRS(Journal);

// One change to a layer, with how to take it back and how to make it again.
struct Change
{
  JournalPtr layer;
  std::function<void(Journal &)> undo, redo;
};

std::recursive_mutex journalMutex;
std::vector<Change> changes;
size_t position = 0;
bool replaying = false;
bool suspended = false;

// Records each change before the layer makes it, while its old value is still there.
class Journal : public SdfLayerStateDelegateBase
{
public:
  static JournalRefPtr New(bool dirty) { return TfCreateRefPtr(new Journal(dirty)); }

protected:
  explicit Journal(bool dirty) : _dirty(dirty) {}

  bool _IsDirty() override { return _dirty; }
  void _MarkCurrentStateAsClean() override { _dirty = false; }
  void _MarkCurrentStateAsDirty() override { _dirty = true; }
  void _OnSetLayer(SdfLayerHandle const &) override {}

  void _OnSetField(SdfPath const &path, TfToken const &field, VtValue const &value) override
  {
    VtValue old = _GetLayer()->GetField(path, field);
    _Record([=](Journal &j) { j.SetField(path, field, old); }, [=](Journal &j) { j.SetField(path, field, value); });
  }

  void _OnSetField(SdfPath const &path, TfToken const &field, SdfAbstractDataConstValue const &value) override
  {
    VtValue v;
    value.GetValue(&v);
    _OnSetField(path, field, v);
  }

  void _OnSetFieldDictValueByKey(SdfPath const &path, TfToken const &field, TfToken const &key,
                                 VtValue const &value) override
  {
    VtValue old = _GetLayer()->GetFieldDictValueByKey(path, field, key);
    _Record([=](Journal &j) { j.SetFieldDictValueByKey(path, field, key, old); },
            [=](Journal &j) { j.SetFieldDictValueByKey(path, field, key, value); });
  }

  void _OnSetFieldDictValueByKey(SdfPath const &path, TfToken const &field, TfToken const &key,
                                 SdfAbstractDataConstValue const &value) override
  {
    VtValue v;
    value.GetValue(&v);
    _OnSetFieldDictValueByKey(path, field, key, v);
  }

  void _OnSetTimeSample(SdfPath const &path, double time, VtValue const &value) override
  {
    VtValue old;
    _GetLayer()->QueryTimeSample(path, time, &old);
    _Record([=](Journal &j) { j.SetTimeSample(path, time, old); }, [=](Journal &j) { j.SetTimeSample(path, time, value); });
  }

  void _OnSetTimeSample(SdfPath const &path, double time, SdfAbstractDataConstValue const &value) override
  {
    VtValue v;
    value.GetValue(&v);
    _OnSetTimeSample(path, time, v);
  }

  void _OnCreateSpec(SdfPath const &path, SdfSpecType type, bool inert) override
  {
    _Record([=](Journal &j) { j.DeleteSpec(path, inert); }, [=](Journal &j) { j.CreateSpec(path, type, inert); });
  }

  // A deletion takes the spec's whole subtree, which comes back field by field, parents first.
  void _OnDeleteSpec(SdfPath const &path, bool inert) override
  {
    struct Spec { SdfPath path; SdfSpecType type; std::vector<std::pair<TfToken, VtValue>> fields; };
    std::vector<Spec> subtree;
    SdfLayerHandle layer = _GetLayer();
    layer->Traverse(path, [&](SdfPath const &p) {
      Spec spec{p, layer->GetSpecType(p), {}};
      for (TfToken const &field : layer->ListFields(p)) spec.fields.emplace_back(field, layer->GetField(p, field));
      subtree.push_back(std::move(spec));
    });
    std::sort(subtree.begin(), subtree.end(),
              [](Spec const &a, Spec const &b) { return a.path.GetPathElementCount() < b.path.GetPathElementCount(); });
    _Record(
      [=](Journal &j) {
        for (Spec const &spec : subtree) {
          j.CreateSpec(spec.path, spec.type, inert);
          for (auto const &field : spec.fields) j.SetField(spec.path, field.first, field.second);
        }
      },
      [=](Journal &j) { j.DeleteSpec(path, inert); });
  }

  void _OnMoveSpec(SdfPath const &from, SdfPath const &to) override
  {
    _Record([=](Journal &j) { j.MoveSpec(to, from); }, [=](Journal &j) { j.MoveSpec(from, to); });
  }

  void _OnPushChild(SdfPath const &parent, TfToken const &field, TfToken const &value) override
  {
    _Record([=](Journal &j) { j.PopChild(parent, field, value); }, [=](Journal &j) { j.PushChild(parent, field, value); });
  }

  void _OnPushChild(SdfPath const &parent, TfToken const &field, SdfPath const &value) override
  {
    _Record([=](Journal &j) { j.PopChild(parent, field, value); }, [=](Journal &j) { j.PushChild(parent, field, value); });
  }

  void _OnPopChild(SdfPath const &parent, TfToken const &field, TfToken const &old) override
  {
    _Record([=](Journal &j) { j.PushChild(parent, field, old); }, [=](Journal &j) { j.PopChild(parent, field, old); });
  }

  void _OnPopChild(SdfPath const &parent, TfToken const &field, SdfPath const &old) override
  {
    _Record([=](Journal &j) { j.PushChild(parent, field, old); }, [=](Journal &j) { j.PopChild(parent, field, old); });
  }

private:
  void _Record(std::function<void(Journal &)> undo, std::function<void(Journal &)> redo)
  {
    _dirty = true;
    std::lock_guard<std::recursive_mutex> lock(journalMutex);
    if (replaying || suspended) return;
    changes.resize(position);
    changes.push_back({JournalPtr(this), std::move(undo), std::move(redo)});
    position = changes.size();
  }

  bool _dirty;
};

} // namespace

void
HdAkariJournalWatch(SdfLayerHandle const &layer)
{
  if (!layer || TfDynamic_cast<JournalPtr>(layer->GetStateDelegate())) return;
  layer->SetStateDelegate(Journal::New(layer->IsDirty()));
}

size_t
HdAkariJournalPosition()
{
  std::lock_guard<std::recursive_mutex> lock(journalMutex);
  return position;
}

void
HdAkariJournalSeek(size_t target)
{
  std::lock_guard<std::recursive_mutex> lock(journalMutex);
  target = std::min(target, changes.size());
  replaying = true;
  SdfChangeBlock block;
  while (position > target) {
    Change &change = changes[--position];
    if (change.layer) change.undo(*change.layer);
  }
  while (position < target) {
    Change &change = changes[position++];
    if (change.layer) change.redo(*change.layer);
  }

  replaying = false;
}

void
HdAkariJournalSuspend(bool suspend)
{
  std::lock_guard<std::recursive_mutex> lock(journalMutex);
  suspended = suspend;
}

bool
HdAkariRestoreLayer(SdfLayerHandle const &layer, std::string const &path)
{
  if (!layer) return false;

  SdfLayerRefPtr saved = SdfLayer::OpenAsAnonymous(path);
  if (!saved) return false;

  HdAkariJournalSuspend(true);
  layer->TransferContent(saved);
  HdAkariJournalSuspend(false);

  return true;
}

bool
HdAkariRestoreOpenedLayer(SdfLayerRefPtr const &layer, std::string const &path)
{
  return HdAkariRestoreLayer(SdfLayerHandle(layer), path);
}

void
HdAkariJournalClear()
{
  std::lock_guard<std::recursive_mutex> lock(journalMutex);
  changes.clear();
  position = 0;
}

namespace {

std::mutex diagnosticsMutex;
std::deque<std::pair<int, std::string>> diagnostics;

// USD stops printing errors itself once a delegate is installed, so this delegate prints them the same way and keeps a
// copy for the app.
class Diagnostics : public TfDiagnosticMgr::Delegate
{
public:
  void IssueError(TfError const &error) override { _Keep(2, error); }
  void IssueWarning(TfWarning const &warning) override { _Keep(1, warning); }
  void IssueStatus(TfStatus const &) override {}

  // USD prints a fatal error and aborts by itself after the delegates are told.
  void IssueFatalError(TfCallContext const &, std::string const &) override {}

private:
  void _Keep(int level, TfDiagnosticBase const &diagnostic)
  {
    if (diagnostic.GetQuiet()) return;

    // Crate files are written at 0.8.0 and move up on their own when they hold avar splines, which is expected.
    if (diagnostic.GetContext().GetFunction() == std::string("RequestWriteVersionUpgrade")) return;

    std::string text = TfDiagnosticMgr::FormatDiagnostic(diagnostic.GetDiagnosticCode(), diagnostic.GetContext(),
                                                         diagnostic.GetCommentary(), TfDiagnosticInfo());
    fputs(text.c_str(), stderr);

    while (!text.empty() && (text.back() == '\n' || text.back() == ' ')) text.pop_back();

    std::lock_guard<std::mutex> lock(diagnosticsMutex);
    diagnostics.emplace_back(level, std::move(text));
    if (diagnostics.size() > 500) diagnostics.pop_front();
  }
};

} // namespace

void
HdAkariDiagnosticsInstall()
{
  static std::once_flag once;
  std::call_once(once, [] { TfDiagnosticMgr::GetInstance().AddDelegate(new Diagnostics()); });
}

std::string
HdAkariDiagnosticsNext(int *level)
{
  std::lock_guard<std::mutex> lock(diagnosticsMutex);
  if (diagnostics.empty()) return std::string();
  auto next = std::move(diagnostics.front());
  diagnostics.pop_front();
  if (level) *level = next.first;
  return next.second;
}

int
HdAkariValueNumbers(VtValue const &v, double *out)
{
  if (v.IsHolding<GfVec3f>()) { GfVec3f x = v.UncheckedGet<GfVec3f>(); out[0] = x[0]; out[1] = x[1]; out[2] = x[2]; return 3; }
  if (v.IsHolding<GfVec3d>()) { GfVec3d x = v.UncheckedGet<GfVec3d>(); out[0] = x[0]; out[1] = x[1]; out[2] = x[2]; return 3; }
  if (v.IsHolding<GfVec2f>()) { GfVec2f x = v.UncheckedGet<GfVec2f>(); out[0] = x[0]; out[1] = x[1]; return 2; }
  if (v.IsHolding<GfVec2d>()) { GfVec2d x = v.UncheckedGet<GfVec2d>(); out[0] = x[0]; out[1] = x[1]; return 2; }
  if (v.IsHolding<GfVec2i>()) { GfVec2i x = v.UncheckedGet<GfVec2i>(); out[0] = x[0]; out[1] = x[1]; return 2; }
  if (v.IsHolding<GfVec3i>()) { GfVec3i x = v.UncheckedGet<GfVec3i>(); out[0] = x[0]; out[1] = x[1]; out[2] = x[2]; return 3; }
  if (v.IsHolding<bool>()) { out[0] = v.UncheckedGet<bool>() ? 1 : 0; return 1; }
  if (v.CanCast<double>()) { out[0] = VtValue::Cast<double>(v).UncheckedGet<double>(); return 1; }
  return 0;
}

bool
HdAkariIsLayer(SdfLayerRefPtr const &layer)
{
  return bool(layer);
}

namespace {

/// Finds the files that relative paths meant in one folder from another.
class AssetMover
{
public:
  AssetMover(std::string const &from, std::string const &to) : _from(from), _to(to) {}

  std::string operator()(std::string const &path) const
  {
    // the part in brackets is a file inside a package, and moves along with it
    const size_t inside = path.find('[');
    const std::filesystem::path file = path.substr(0, inside);
    if (file.empty() || file.is_absolute() || path.find(':') != std::string::npos) return path;
    if (!_Exists(_from / file) || _Exists(_to / file)) return path;

    std::error_code error;
    const std::filesystem::path direct = std::filesystem::relative(_from / file, _to, error);
    std::string moved = (direct.empty() ? _from / file : direct).generic_string();

    // a bare name would be looked for in the library first
    if (!direct.empty() && moved.compare(0, 3, "../") != 0) moved = "./" + moved;
    return inside == std::string::npos ? moved : moved + path.substr(inside);
  }

  VtValue operator()(VtValue const &value) const
  {
    if (value.IsHolding<SdfAssetPath>()) {
      return VtValue(SdfAssetPath((*this)(value.UncheckedGet<SdfAssetPath>().GetAssetPath())));
    }

    VtArray<SdfAssetPath> paths = value.UncheckedGet<VtArray<SdfAssetPath>>();
    for (SdfAssetPath &path : paths) path = SdfAssetPath((*this)(path.GetAssetPath()));
    return VtValue(paths);
  }

private:
  /// The tiles of a udim picture have numbers in their names, so its folder stands in for them.
  static bool _Exists(std::filesystem::path const &file)
  {
    std::error_code error;
    const bool isTiled = file.filename().string().find('<') != std::string::npos;
    return std::filesystem::exists(isTiled ? file.parent_path() : file, error);
  }

  std::filesystem::path _from;
  std::filesystem::path _to;
};

bool
HoldsAssets(VtValue const &value)
{
  return value.IsHolding<SdfAssetPath>() || value.IsHolding<VtArray<SdfAssetPath>>();
}

}  // namespace

void
HdAkariMoveAssetPaths(SdfLayerRefPtr const &layer, std::string const &from, std::string const &to)
{
  if (!layer) return;

  const AssetMover moved(from, to);
  SdfChangeBlock block;

  for (std::string const &path : layer->GetCompositionAssetDependencies()) {
    const std::string now = moved(path);
    if (now != path) layer->UpdateCompositionAssetDependency(path, now);
  }

  layer->Traverse(SdfPath::AbsoluteRootPath(), [&](SdfPath const &path) {
    if (!path.IsPropertyPath()) return;

    const SdfAttributeSpecHandle attribute = layer->GetAttributeAtPath(path);
    if (!attribute) return;

    const VtValue value = attribute->GetDefaultValue();
    if (HoldsAssets(value)) attribute->SetDefaultValue(moved(value));

    for (double time : layer->ListTimeSamplesForPath(path)) {
      VtValue sample;
      if (layer->QueryTimeSample(path, time, &sample) && HoldsAssets(sample)) {
        layer->SetTimeSample(path, time, moved(sample));
      }
    }
  });
}

std::string
HdAkariDescribeValue(VtValue const &v)
{
  if (v.IsEmpty()) return std::string();
  if (v.IsHolding<std::string>()) return v.UncheckedGet<std::string>();
  if (v.IsHolding<TfToken>()) return v.UncheckedGet<TfToken>().GetString();
  if (v.IsHolding<SdfAssetPath>()) return v.UncheckedGet<SdfAssetPath>().GetAssetPath();
  if (v.IsArrayValued()) return "[" + std::to_string(v.GetArraySize()) + " " + v.GetTypeName() + "]";
  std::string s = TfStringify(v);
  return s.size() > 80 ? s.substr(0, 77) + "..." : s;
}

namespace {

/// reads an attribute without the value the session layer holds over its keys, or returns nothing when it holds none
std::optional<UsdAttributeQuery> QueryUnderSession(UsdAttribute const &attribute)
{
  UsdStageWeakPtr const stage = attribute.GetStage();
  SdfLayerHandle const session = stage->GetSessionLayer();
  if (!session || !session->HasField(attribute.GetPath(), SdfFieldKeys->Default)) return std::nullopt;

  UsdEditTarget const root(stage->GetRootLayer());
  UsdResolveTarget const under = attribute.GetPrim().MakeResolveTargetUpToEditTarget(root);
  if (under.IsNull()) return std::nullopt;

  return UsdAttributeQuery(attribute, under);
}

}

std::vector<double> HdAkariTimeSamples(UsdAttribute const &attribute)
{
  std::vector<double> times;
  if (!attribute) return times;

  attribute.GetTimeSamples(&times);
  if (!times.empty()) return times;

  if (auto const under = QueryUnderSession(attribute)) under->GetTimeSamples(&times);
  return times;
}

bool HdAkariSetValue(UsdAttribute const &attribute, VtValue const &value, double time)
{
  if (!attribute || value.IsEmpty()) return false;
  return attribute.Set(value, std::isnan(time) ? UsdTimeCode::Default() : UsdTimeCode(time));
}

namespace {

constexpr size_t kSplineHeader = 5;
constexpr size_t kKnotStride = 10;

template <typename T>
T SplineNumber(double v)
{
  return T(v);
}

template <>
GfHalf SplineNumber<GfHalf>(double v)
{
  return GfHalf(float(v));
}

/// Builds a spline of value type `T` from its numbers, with Ts easing the tangents that ask for it.
template <typename T>
TsSpline BuildSpline(std::vector<double> const &data)
{
  TsSpline spline(TfType::Find<T>());
  if (data.size() < kSplineHeader) return spline;

  spline.SetCurveType(data[0] > 0.5 ? TsCurveTypeHermite : TsCurveTypeBezier);
  spline.SetPreExtrapolation(TsExtrapolation(TsExtrapMode(int(data[1])), data[2]));
  spline.SetPostExtrapolation(TsExtrapolation(TsExtrapMode(int(data[3])), data[4]));

  std::vector<TsKnot> knots;
  for (size_t i = kSplineHeader; i + kKnotStride <= data.size(); i += kKnotStride) {
    double const *k = data.data() + i;
    TsKnot knot(TfType::Find<T>());
    knot.SetTime(k[0]);
    knot.SetValue(SplineNumber<T>(k[1]));
    if (!std::isnan(k[2])) knot.SetPreValue(SplineNumber<T>(k[2]));
    knot.SetNextInterpolation(TsInterpMode(int(k[3])));
    knot.SetPreTanWidth(k[4]);
    knot.SetPreTanSlope(SplineNumber<T>(k[5]));
    knot.SetPostTanWidth(k[6]);
    knot.SetPostTanSlope(SplineNumber<T>(k[7]));
    knot.SetPreTanAlgorithm(k[8] > 0.5 ? TsTangentAlgorithmAutoEase : TsTangentAlgorithmNone);
    knot.SetPostTanAlgorithm(k[9] > 0.5 ? TsTangentAlgorithmAutoEase : TsTangentAlgorithmNone);
    knots.push_back(knot);
  }
  std::sort(knots.begin(), knots.end(), [](TsKnot const &a, TsKnot const &b) { return a.GetTime() < b.GetTime(); });

  // Eased tangents are worked out from the knots on either side.
  const TsCurveType curve = spline.GetCurveType();
  for (size_t i = 0; i < knots.size(); ++i) {
    std::optional<TsKnot> before = i > 0 ? std::optional<TsKnot>(knots[i - 1]) : std::nullopt;
    std::optional<TsKnot> after = i + 1 < knots.size() ? std::optional<TsKnot>(knots[i + 1]) : std::nullopt;
    TsKnot knot = knots[i];
    knot.UpdateTangents(before, after, curve);
    spline.SetKnot(knot);
  }
  return spline;
}

/// Returns a spline's numbers, with its knots in time order.
template <typename T>
std::vector<double> ReadSpline(TsSpline const &spline)
{
  std::vector<double> out;
  const TsExtrapolation pre = spline.GetPreExtrapolation();
  const TsExtrapolation post = spline.GetPostExtrapolation();
  out.push_back(spline.GetCurveType() == TsCurveTypeHermite ? 1.0 : 0.0);
  out.push_back(double(pre.mode));
  out.push_back(pre.slope);
  out.push_back(double(post.mode));
  out.push_back(post.slope);
  for (TsKnot const &knot : spline.GetKnots()) {
    T value{};
    T before{};
    T preSlope{};
    T postSlope{};
    knot.GetValue(&value);
    const bool dual = knot.IsDualValued();
    if (dual) knot.GetPreValue(&before);
    knot.GetPreTanSlope(&preSlope);
    knot.GetPostTanSlope(&postSlope);
    out.push_back(knot.GetTime());
    out.push_back(double(value));
    out.push_back(dual ? double(before) : std::nan(""));
    out.push_back(double(knot.GetNextInterpolation()));
    out.push_back(knot.GetPreTanWidth());
    out.push_back(double(preSlope));
    out.push_back(knot.GetPostTanWidth());
    out.push_back(double(postSlope));
    out.push_back(knot.GetPreTanAlgorithm() == TsTangentAlgorithmAutoEase ? 1.0 : 0.0);
    out.push_back(knot.GetPostTanAlgorithm() == TsTangentAlgorithmAutoEase ? 1.0 : 0.0);
  }
  return out;
}

} // namespace

bool HdAkariHasSpline(UsdAttribute const &attribute)
{
  if (!attribute) return false;
  if (attribute.HasSpline()) return true;

  auto const under = QueryUnderSession(attribute);
  return under && under->HasSpline();
}

std::vector<double> HdAkariSplineData(UsdAttribute const &attribute)
{
  if (!HdAkariHasSpline(attribute)) return {};
  const TsSpline spline = attribute.HasSpline() ? attribute.GetSpline() : QueryUnderSession(attribute)->GetSpline();
  const TfType type = spline.GetValueType();
  if (type == TfType::Find<float>()) return ReadSpline<float>(spline);
  if (type == TfType::Find<GfHalf>()) return ReadSpline<GfHalf>(spline);
  return ReadSpline<double>(spline);
}

bool HdAkariSetSplineData(UsdAttribute const &attribute, std::vector<double> const &data)
{
  if (!attribute) return false;
  const TfType type = attribute.GetTypeName().GetType();
  if (type == TfType::Find<float>()) return attribute.SetSpline(BuildSpline<float>(data));
  if (type == TfType::Find<GfHalf>()) return attribute.SetSpline(BuildSpline<GfHalf>(data));
  if (type == TfType::Find<double>()) return attribute.SetSpline(BuildSpline<double>(data));
  return false;
}

bool HdAkariClearKeys(UsdAttribute const &attribute, VtValue const &value)
{
  if (!attribute) return false;

  // the value goes in as the default first, so the attribute never goes without an opinion and is never removed
  UsdEditTarget const target = attribute.GetStage()->GetEditTarget();
  if (!attribute.Set(value)) return false;

  SdfLayerHandle const layer = target.GetLayer();
  SdfPath const path = target.MapToSpecPath(attribute.GetPath());
  SdfAttributeSpecHandle const spec = layer->GetAttributeAtPath(path);
  if (!spec) return false;

  for (double t : layer->ListTimeSamplesForPath(path)) layer->EraseTimeSample(path, t);
  if (spec->HasInfo(SdfFieldKeys->Spline)) spec->ClearInfo(SdfFieldKeys->Spline);
  return true;
}

std::vector<double> HdAkariSplineNormalized(std::vector<double> const &data)
{
  return ReadSpline<double>(BuildSpline<double>(data));
}

double HdAkariSplineEval(std::vector<double> const &data, double time)
{
  double value = 0.0;
  BuildSpline<double>(data).Eval(time, &value);
  return value;
}

std::vector<double> HdAkariSplineValues(std::vector<double> const &data, std::vector<double> const &times)
{
  TsSpline const spline = BuildSpline<double>(data);
  std::vector<double> out(times.size(), 0.0);
  for (size_t i = 0; i < times.size(); ++i) spline.Eval(times[i], &out[i]);
  return out;
}

std::vector<double> HdAkariSplineBreakdown(std::vector<double> const &data, double time)
{
  TsSpline spline = BuildSpline<double>(data);
  spline.Breakdown(time);
  return ReadSpline<double>(spline);
}

std::vector<double> HdAkariSplineSamples(std::vector<double> const &data,
                                         double start,
                                         double end,
                                         double timeScale,
                                         double valueScale,
                                         double tolerance)
{
  std::vector<double> out;
  if (!(end > start)) return out;
  TsSplineSamples<GfVec2d> samples;
  if (!BuildSpline<double>(data).Sample(GfInterval(start, end), timeScale, valueScale, tolerance, &samples)) return out;
  for (auto const &line : samples.polylines) {
    out.push_back(double(line.size()));
    for (GfVec2d const &p : line) {
      out.push_back(p[0]);
      out.push_back(p[1]);
    }
  }
  return out;
}

namespace {

template <typename Vec>
void AppendVectors(VtArray<Vec> const &array, std::vector<double> &out)
{
  for (Vec const &v : array) {
    for (size_t i = 0; i < Vec::dimension; ++i) out.push_back(double(v[i]));
  }
}

template <typename Quat>
void AppendQuats(VtArray<Quat> const &array, std::vector<double> &out)
{
  for (Quat const &q : array) {
    const auto i = q.GetImaginary();
    out.push_back(double(i[0]));
    out.push_back(double(i[1]));
    out.push_back(double(i[2]));
    out.push_back(double(q.GetReal()));
  }
}

template <typename Matrix>
void AppendMatrices(VtArray<Matrix> const &array, std::vector<double> &out)
{
  for (Matrix const &m : array) {
    for (int r = 0; r < 4; ++r) {
      for (int c = 0; c < 4; ++c) out.push_back(double(m[r][c]));
    }
  }
}

template <typename Number>
void AppendNumbers(VtArray<Number> const &array, std::vector<double> &out)
{
  for (Number const &n : array) out.push_back(double(n));
}

}

std::vector<double>
HdAkariArrayNumbers(UsdAttribute const &attribute, double time)
{
  std::vector<double> out;
  VtValue v;
  if (!attribute || !attribute.Get(&v, std::isnan(time) ? UsdTimeCode::Default() : UsdTimeCode(time))) return out;

  if (v.IsHolding<VtVec3fArray>()) AppendVectors(v.UncheckedGet<VtVec3fArray>(), out);
  else if (v.IsHolding<VtVec3dArray>()) AppendVectors(v.UncheckedGet<VtVec3dArray>(), out);
  else if (v.IsHolding<VtVec3hArray>()) AppendVectors(v.UncheckedGet<VtVec3hArray>(), out);
  else if (v.IsHolding<VtVec2fArray>()) AppendVectors(v.UncheckedGet<VtVec2fArray>(), out);
  else if (v.IsHolding<VtVec2dArray>()) AppendVectors(v.UncheckedGet<VtVec2dArray>(), out);
  else if (v.IsHolding<VtQuatfArray>()) AppendQuats(v.UncheckedGet<VtQuatfArray>(), out);
  else if (v.IsHolding<VtQuathArray>()) AppendQuats(v.UncheckedGet<VtQuathArray>(), out);
  else if (v.IsHolding<VtQuatdArray>()) AppendQuats(v.UncheckedGet<VtQuatdArray>(), out);
  else if (v.IsHolding<VtMatrix4dArray>()) AppendMatrices(v.UncheckedGet<VtMatrix4dArray>(), out);
  else if (v.IsHolding<VtMatrix4fArray>()) AppendMatrices(v.UncheckedGet<VtMatrix4fArray>(), out);
  else if (v.IsHolding<VtFloatArray>()) AppendNumbers(v.UncheckedGet<VtFloatArray>(), out);
  else if (v.IsHolding<VtDoubleArray>()) AppendNumbers(v.UncheckedGet<VtDoubleArray>(), out);
  else if (v.IsHolding<VtIntArray>()) AppendNumbers(v.UncheckedGet<VtIntArray>(), out);
  return out;
}

std::vector<std::string>
HdAkariArrayStrings(UsdAttribute const &attribute)
{
  std::vector<std::string> out;
  VtValue v;
  if (!attribute || !attribute.Get(&v)) return out;

  if (v.IsHolding<VtTokenArray>()) {
    for (TfToken const &t : v.UncheckedGet<VtTokenArray>()) out.push_back(t.GetString());
  } else if (v.IsHolding<VtStringArray>()) {
    for (std::string const &t : v.UncheckedGet<VtStringArray>()) out.push_back(t);
  } else if (v.IsHolding<std::string>()) {
    out.push_back(v.UncheckedGet<std::string>());
  } else if (v.IsHolding<TfToken>()) {
    out.push_back(v.UncheckedGet<TfToken>().GetString());
  }
  return out;
}

namespace {

std::string const kAvarPrefix = "akari:avar:";

} // namespace

UsdAttribute
HdAkariAvar(UsdPrim const &prim, std::string const &name)
{
  if (!prim) return UsdAttribute();

  TfToken const token(kAvarPrefix + name);
  if (UsdAttribute const found = prim.GetAttribute(token)) return found;

  return prim.CreateAttribute(token, SdfValueTypeNames->Double, true);
}

std::vector<std::string>
HdAkariAvarNames(UsdPrim const &prim)
{
  std::vector<std::string> out;
  if (!prim) return out;

  for (UsdAttribute const &attribute : prim.GetAuthoredAttributes()) {
    std::string const &name = attribute.GetName().GetString();
    if (name.compare(0, kAvarPrefix.size(), kAvarPrefix) == 0) out.push_back(name.substr(kAvarPrefix.size()));
  }
  return out;
}

bool
HdAkariExportScene(UsdStage *stage, std::string const &path)
{
  if (!stage) return false;

  PcpLayerStackRefPtr const layers = stage->GetPseudoRoot().GetPrimIndex().GetRootNode().GetLayerStack();
  SdfLayerRefPtr const merged = UsdFlattenLayerStack(layers);
  return merged && merged->Export(path);
}

bool
HdAkariWriteSkelPose(UsdPrim const &animation,
                     std::vector<std::string> const &joints,
                     std::vector<double> const &pose,
                     double time)
{
  if (!animation || pose.size() != joints.size() * 10) return false;

  VtTokenArray names(joints.size());
  VtVec3fArray translations(joints.size());
  VtQuatfArray rotations(joints.size());
  VtVec3hArray scales(joints.size());
  for (size_t i = 0; i < joints.size(); ++i) {
    double const *p = pose.data() + i * 10;
    names[i] = TfToken(joints[i]);
    translations[i] = GfVec3f(float(p[0]), float(p[1]), float(p[2]));
    rotations[i] = GfQuatf(float(p[6]), GfVec3f(float(p[3]), float(p[4]), float(p[5])));
    scales[i] = GfVec3h(GfHalf(float(p[7])), GfHalf(float(p[8])), GfHalf(float(p[9])));
  }

  UsdTimeCode const when = std::isnan(time) ? UsdTimeCode::Default() : UsdTimeCode(time);

  // Send one round of change notices for the pose. The joint names are written only when they differ, since imaging
  // takes new names as a new joint order and works out again how every skinned mesh maps to it.
  SdfChangeBlock block;
  bool ok = true;
  UsdAttribute jointsAttr = animation.GetAttribute(TfToken("joints"));
  VtTokenArray held;
  if (!jointsAttr || !jointsAttr.Get(&held, UsdTimeCode::Default()) || held != names) {
    ok = animation.CreateAttribute(TfToken("joints"), SdfValueTypeNames->TokenArray, false)
           .Set(names, UsdTimeCode::Default());
  }
  ok = animation.CreateAttribute(TfToken("translations"), SdfValueTypeNames->Float3Array, false)
         .Set(translations, when) && ok;
  ok = animation.CreateAttribute(TfToken("rotations"), SdfValueTypeNames->QuatfArray, false).Set(rotations, when) && ok;
  ok = animation.CreateAttribute(TfToken("scales"), SdfValueTypeNames->Half3Array, false).Set(scales, when) && ok;
  return ok;
}

/// Clears an attribute at the edit target and makes it again, so none of the samples it held are left between new ones.
static UsdAttribute
_Emptied(UsdPrim const &prim, char const *name, SdfValueTypeName const &type)
{
  UsdAttribute attribute = prim.CreateAttribute(TfToken(name), type, false);
  if (attribute) attribute.Clear();
  return attribute;
}

/// Writes names only when they differ, since imaging takes new names as a new order and maps every skinned mesh again.
static bool
_WriteNames(UsdPrim const &prim, char const *name, std::vector<std::string> const &names)
{
  VtTokenArray wanted(names.size());
  for (size_t i = 0; i < names.size(); ++i) wanted[i] = TfToken(names[i]);

  VtTokenArray held;
  UsdAttribute const attribute = prim.GetAttribute(TfToken(name));
  if (attribute && attribute.Get(&held, UsdTimeCode::Default()) && held == wanted) return true;

  return prim.CreateAttribute(TfToken(name), SdfValueTypeNames->TokenArray, false).Set(wanted, UsdTimeCode::Default());
}

bool
HdAkariWriteSkelPoses(UsdPrim const &animation,
                      std::vector<std::string> const &joints,
                      std::vector<double> const &poses,
                      std::vector<std::string> const &shapes,
                      std::vector<double> const &weights,
                      std::vector<double> const &times)
{
  size_t const n = joints.size();
  size_t const m = shapes.size();
  if (!animation || poses.size() != n * 10 * times.size() || weights.size() != m * times.size()) return false;

  // Send one round of change notices for the whole motion, so imaging updates the joints once.
  SdfChangeBlock block;
  bool ok = _WriteNames(animation, "joints", joints);
  UsdAttribute const translate = _Emptied(animation, "translations", SdfValueTypeNames->Float3Array);
  UsdAttribute const rotate = _Emptied(animation, "rotations", SdfValueTypeNames->QuatfArray);
  UsdAttribute const scale = _Emptied(animation, "scales", SdfValueTypeNames->Half3Array);

  for (size_t frame = 0; frame < times.size(); ++frame) {
    VtVec3fArray translations(n);
    VtQuatfArray rotations(n);
    VtVec3hArray scales(n);
    for (size_t i = 0; i < n; ++i) {
      double const *p = poses.data() + (frame * n + i) * 10;
      translations[i] = GfVec3f(float(p[0]), float(p[1]), float(p[2]));
      rotations[i] = GfQuatf(float(p[6]), GfVec3f(float(p[3]), float(p[4]), float(p[5])));
      scales[i] = GfVec3h(GfHalf(float(p[7])), GfHalf(float(p[8])), GfHalf(float(p[9])));
    }
    UsdTimeCode const when(times[frame]);
    ok = translate.Set(translations, when) && ok;
    ok = rotate.Set(rotations, when) && ok;
    ok = scale.Set(scales, when) && ok;
  }

  // A motion with no blend shapes only touches them when an earlier one left some behind.
  if (m == 0 && !animation.HasAttribute(TfToken("blendShapeWeights"))) return ok;

  ok = _WriteNames(animation, "blendShapes", shapes) && ok;
  UsdAttribute const shape = _Emptied(animation, "blendShapeWeights", SdfValueTypeNames->FloatArray);
  for (size_t frame = 0; frame < times.size() && m > 0; ++frame) {
    VtFloatArray values(m);
    for (size_t i = 0; i < m; ++i) values[i] = float(weights[frame * m + i]);
    ok = shape.Set(values, UsdTimeCode(times[frame])) && ok;
  }
  return ok;
}

size_t
HdAkariPointCount(UsdPrim const &mesh)
{
  if (!mesh) return 0;

  VtVec3fArray points;
  return mesh.GetAttribute(TfToken("points")).Get(&points) ? points.size() : 0;
}

bool
HdAkariDefineSkeleton(UsdPrim const &skeleton,
                      std::vector<std::string> const &joints,
                      std::vector<double> const &rest,
                      std::vector<double> const &bind)
{
  size_t const n = joints.size();
  if (!skeleton || n == 0 || rest.size() != n * 3 || bind.size() != n * 3) return false;

  // without the schema usd ignores the motion that the skeleton is given
  skeleton.AddAppliedSchema(TfToken("SkelBindingAPI"));

  VtTokenArray names(n);
  VtMatrix4dArray rests(n);
  VtMatrix4dArray binds(n);
  for (size_t i = 0; i < n; ++i) {
    names[i] = TfToken(joints[i]);
    rests[i] = GfMatrix4d(1).SetTranslate(GfVec3d(rest[i * 3], rest[i * 3 + 1], rest[i * 3 + 2]));
    binds[i] = GfMatrix4d(1).SetTranslate(GfVec3d(bind[i * 3], bind[i * 3 + 1], bind[i * 3 + 2]));
  }

  bool ok = skeleton.CreateAttribute(TfToken("joints"), SdfValueTypeNames->TokenArray, false)
              .Set(names, UsdTimeCode::Default());
  ok = skeleton.CreateAttribute(TfToken("restTransforms"), SdfValueTypeNames->Matrix4dArray, false)
         .Set(rests, UsdTimeCode::Default()) && ok;
  ok = skeleton.CreateAttribute(TfToken("bindTransforms"), SdfValueTypeNames->Matrix4dArray, false)
         .Set(binds, UsdTimeCode::Default()) && ok;
  return ok;
}

bool
HdAkariCopySkelAnimation(UsdPrim const &from, UsdPrim const &to)
{
  if (!from || !to) return false;

  // Send one round of change notices for the whole clip, so imaging updates the joints once.
  SdfChangeBlock block;
  static TfToken const names[] = {
    TfToken("joints"),
    TfToken("translations"),
    TfToken("rotations"),
    TfToken("scales"),
    TfToken("blendShapes"),
    TfToken("blendShapeWeights"),
  };
  bool ok = true;
  for (TfToken const &name : names) {
    UsdAttribute const source = from.GetAttribute(name);
    UsdAttribute target = to.GetAttribute(name);
    if (!source || !source.HasAuthoredValue()) {
      if (target) target.Clear();
      continue;
    }
    std::vector<double> times;
    source.GetTimeSamples(&times);
    VtValue value;

    // The joint and blend shape names stay as they are when the next clip names the same ones, since imaging takes new
    // names as a new joint order and maps every skinned mesh to it again.
    if (target && times.empty() && source.Get(&value, UsdTimeCode::Default()) && !value.IsEmpty()) {
      std::vector<double> held;
      target.GetTimeSamples(&held);
      VtValue was;
      if (held.empty() && target.Get(&was, UsdTimeCode::Default()) && was == value) continue;
    }

    if (!target) target = to.CreateAttribute(name, source.GetTypeName(), false);
    target.Clear();

    if (source.Get(&value, UsdTimeCode::Default()) && !value.IsEmpty()) ok = target.Set(value, UsdTimeCode::Default()) && ok;

    for (double const time : times) {
      if (source.Get(&value, UsdTimeCode(time))) ok = target.Set(value, UsdTimeCode(time)) && ok;
    }
  }
  return ok;
}

bool
HdAkariWriteGhostMesh(UsdPrim const &ghost,
                      UsdPrim const &mesh,
                      std::vector<std::string> const &joints,
                      std::vector<double> const &skinning,
                      std::vector<double> const &skeletonToWorld,
                      std::vector<double> const &tint)
{
  if (!ghost || !mesh || skinning.size() != joints.size() * 16) return false;
  if (skeletonToWorld.size() != 16 || tint.size() != 4) return false;

  VtVec3fArray points;
  VtIntArray indices;
  VtFloatArray weights;
  if (!mesh.GetAttribute(TfToken("points")).Get(&points) || points.empty()) return false;
  mesh.GetAttribute(TfToken("primvars:skel:jointIndices")).Get(&indices);
  mesh.GetAttribute(TfToken("primvars:skel:jointWeights")).Get(&weights);
  if (indices.empty() || indices.size() != weights.size()) return false;

  // A constant binding gives every point the same influences. Otherwise each point has its own.
  bool const constant = indices.size() < points.size();
  size_t const influences = constant ? indices.size() : indices.size() / points.size();
  if (influences == 0) return false;

  GfMatrix4d geomBind(1);
  mesh.GetAttribute(TfToken("primvars:skel:geomBindTransform")).Get(&geomBind);

  // The mesh may name its own joint order, so each joint is mapped back to the skeleton's order.
  std::vector<int> remap;
  VtTokenArray own;
  if (mesh.GetAttribute(TfToken("skel:joints")).Get(&own) && !own.empty()) {
    for (TfToken const &name : own) {
      auto found = std::find(joints.begin(), joints.end(), name.GetString());
      remap.push_back(found == joints.end() ? -1 : int(found - joints.begin()));
    }
  }

  std::vector<GfMatrix4d> skin(joints.size());
  for (size_t j = 0; j < joints.size(); ++j) {
    double const *m = skinning.data() + j * 16;
    skin[j] = GfMatrix4d(m[0], m[1], m[2], m[3], m[4], m[5], m[6], m[7], m[8], m[9], m[10], m[11], m[12], m[13], m[14],
                         m[15]);
  }

  VtVec3fArray skinned(points.size());
  GfVec3f lo(std::numeric_limits<float>::max());
  GfVec3f hi(-std::numeric_limits<float>::max());
  for (size_t p = 0; p < points.size(); ++p) {
    GfVec3d const bound = geomBind.Transform(GfVec3d(points[p]));
    GfVec3d sum(0);
    double total = 0;
    size_t const first = constant ? 0 : p * influences;
    for (size_t k = 0; k < influences; ++k) {
      int joint = indices[first + k];
      double const weight = weights[first + k];
      if (!remap.empty()) joint = joint >= 0 && size_t(joint) < remap.size() ? remap[joint] : -1;
      if (weight <= 0 || joint < 0 || size_t(joint) >= skin.size()) continue;
      sum += skin[joint].Transform(bound) * weight;
      total += weight;
    }
    GfVec3f const out = total > 0 ? GfVec3f(sum / total) : GfVec3f(bound);
    skinned[p] = out;
    for (int a = 0; a < 3; ++a) {
      lo[a] = std::min(lo[a], out[a]);
      hi[a] = std::max(hi[a], out[a]);
    }
  }

  bool ok = ghost.CreateAttribute(TfToken("points"), SdfValueTypeNames->Point3fArray, false).Set(skinned);
  VtVec3fArray extent(2);
  extent[0] = lo;
  extent[1] = hi;
  ok = ghost.CreateAttribute(TfToken("extent"), SdfValueTypeNames->Float3Array, false).Set(extent) && ok;

  double const *w = skeletonToWorld.data();
  GfMatrix4d const place(w[0], w[1], w[2], w[3], w[4], w[5], w[6], w[7], w[8], w[9], w[10], w[11], w[12], w[13], w[14],
                         w[15]);
  ok = ghost.CreateAttribute(TfToken("xformOp:transform"), SdfValueTypeNames->Matrix4d, false).Set(place) && ok;
  VtTokenArray order(1, TfToken("xformOp:transform"));
  ok = ghost.CreateAttribute(TfToken("xformOpOrder"), SdfValueTypeNames->TokenArray, false).Set(order) && ok;

  VtVec3fArray color(1, GfVec3f(float(tint[0]), float(tint[1]), float(tint[2])));
  VtFloatArray opacity(1, float(tint[3]));
  ok = ghost.CreateAttribute(TfToken("primvars:displayColor"), SdfValueTypeNames->Color3fArray, false).Set(color) && ok;
  ok = ghost.CreateAttribute(TfToken("primvars:displayOpacity"), SdfValueTypeNames->FloatArray, false).Set(opacity) &&
       ok;

  // The faces only need writing once, since a ghost keeps them while only its points move.
  UsdAttribute counts = ghost.CreateAttribute(TfToken("faceVertexCounts"), SdfValueTypeNames->IntArray, false);
  if (!counts.HasAuthoredValue()) {
    VtIntArray faceCounts;
    VtIntArray faceIndices;
    TfToken orientation;
    mesh.GetAttribute(TfToken("faceVertexCounts")).Get(&faceCounts);
    mesh.GetAttribute(TfToken("faceVertexIndices")).Get(&faceIndices);
    counts.Set(faceCounts);
    ghost.CreateAttribute(TfToken("faceVertexIndices"), SdfValueTypeNames->IntArray, false).Set(faceIndices);
    ghost.CreateAttribute(TfToken("subdivisionScheme"), SdfValueTypeNames->Token, false).Set(TfToken("none"));
    ghost.CreateAttribute(TfToken("doubleSided"), SdfValueTypeNames->Bool, false).Set(true);
    if (mesh.GetAttribute(TfToken("orientation")).Get(&orientation)) {
      ghost.CreateAttribute(TfToken("orientation"), SdfValueTypeNames->Token, false).Set(orientation);
    }
  }
  return ok;
}

bool HdAkariCopyWithDependencies(std::string const &file, std::string const &folder)
{
  return UsdUtilsLocalizeAsset(SdfAssetPath(file), folder);
}

PXR_NAMESPACE_CLOSE_SCOPE
