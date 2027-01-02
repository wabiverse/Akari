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
# include <Hd/changeTracker.h>
# include <Hd/instancer.h>
# include <Hd/meshTopology.h>
# include <Hd/meshUtil.h>
# include <Hd/renderIndex.h>
# include <Hd/repr.h>
# include <Hd/sceneDelegate.h>
# include <Hd/tokens.h>
# include <PxOsd/tokens.h>
# include <Gf/vec3f.h>
# include <Vt/value.h>
#else
# include <pxr/pxr.h>
# include <pxr/imaging/hd/changeTracker.h>
# include <pxr/imaging/hd/instancer.h>
# include <pxr/imaging/hd/meshTopology.h>
# include <pxr/imaging/hd/meshUtil.h>
# include <pxr/imaging/hd/renderIndex.h>
# include <pxr/imaging/hd/repr.h>
# include <pxr/imaging/hd/sceneDelegate.h>
# include <pxr/imaging/hd/tokens.h>
# include <pxr/imaging/pxOsd/tokens.h>
# include <pxr/base/gf/vec3f.h>
# include <pxr/base/vt/value.h>
#endif

#include "HdAkari/basisCurves.h"
#include "HdAkari/instancer.h"
#include "HdAkari/materialBinding.h"
#include "HdAkari/renderParam.h"
#include "HdAkari/scene.h"
#include "HdAkari/skinning.h"
#include "HdAkari/strands.h"
#include "HdAkari/style.h"
#include "HdAkari/textureAtlas.h"

#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <mutex>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <vector>

PXR_NAMESPACE_OPEN_SCOPE

namespace {

/// The most tube vertices that one curve prim expands into. Curves past it are sampled out evenly, so a dense scatter
/// can't exhaust memory.
constexpr size_t HdAkariMaxCurveVertices = 1'000'000;

/// The most tube vertices that all the curve prims in the scene expand into.
constexpr size_t HdAkariMaxSceneCurveVertices = 12'000'000;

/// Returns a prim's share of the scene's curve budget by the square root of its control vertices, so small curve prims
/// keep their detail.
size_t CurveVertexBudget(HdSceneDelegate *delegate, SdfPath const &id)
{
  constexpr size_t minimum = 4096;
  static std::mutex mutex;
  static HdRenderIndex const *cached = nullptr;
  static std::unordered_map<SdfPath, size_t, SdfPath::Hash> shares;
  static size_t fallback = HdAkariMaxCurveVertices;

  HdRenderIndex &index = delegate->GetRenderIndex();
  std::lock_guard<std::mutex> lock(mutex);
  if (cached != &index) {
    cached = &index;
    shares.clear();
    size_t budget = HdAkariMaxSceneCurveVertices;
    if (const char *env = std::getenv("AKARI_CURVE_VERTEX_BUDGET")) {
      budget = std::max<size_t>(1, std::strtoull(env, nullptr, 10));
    }

    std::vector<std::pair<SdfPath, size_t>> counts;
    size_t total = 0;
    for (SdfPath const &rprimId : index.GetRprimIds()) {
      if (!dynamic_cast<HdBasisCurves const *>(index.GetRprim(rprimId))) continue;
      const HdBasisCurvesTopology topology = delegate->GetBasisCurvesTopology(rprimId);
      size_t cvs = 0;
      for (int c : topology.GetCurveVertexCounts()) cvs += size_t(std::max(c, 0));
      const size_t weight = size_t(std::sqrt(double(cvs)) * 1024.0);
      counts.emplace_back(rprimId, weight);
      total += weight;
    }

    const size_t cap = std::max(minimum, std::min(budget, HdAkariMaxCurveVertices));
    fallback = std::clamp(budget / std::max<size_t>(1, counts.size()), std::min(minimum, cap), cap);
    for (auto const &[path, weight] : counts) {
      const size_t share = total ? size_t(double(budget) * double(weight) / double(total)) : fallback;
      shares[path] = std::clamp(share, std::min(minimum, cap), cap);
    }
  }

  const auto found = shares.find(id);
  return found == shares.end() ? fallback : found->second;
}

/// Warns once per prim that its curves were sampled.
void WarnCurvesSampled(SdfPath const &id, size_t total, size_t kept)
{
  static std::mutex mutex;
  static std::unordered_set<std::string> warned;
  std::lock_guard<std::mutex> lock(mutex);
  if (!warned.insert(id.GetString()).second) return;
  std::fprintf(stderr,
               "HdAkari: %s has %zu curves, drawing %zu of them sampled evenly; "
               "the rest would exceed the curve geometry budget.\n",
               id.GetString().c_str(), total, kept);
}

struct CurvePoint
{
  GfVec3f p;
  float width;
};

// Returns a cubic segment's point at t, with the four control points weighted by its basis.
CurvePoint Cubic(TfToken const &basis, CurvePoint const *c, float t)
{
  float w[4];
  const float t2 = t * t, t3 = t2 * t, s = 1.0f - t;
  if (basis == HdTokens->bezier) {
    w[0] = s * s * s; w[1] = 3.0f * s * s * t; w[2] = 3.0f * s * t2; w[3] = t3;
  } else if (basis == HdTokens->catmullRom) {
    w[0] = 0.5f * (-t3 + 2.0f * t2 - t);
    w[1] = 0.5f * (3.0f * t3 - 5.0f * t2 + 2.0f);
    w[2] = 0.5f * (-3.0f * t3 + 4.0f * t2 + t);
    w[3] = 0.5f * (t3 - t2);
  } else {
    w[0] = s * s * s / 6.0f;
    w[1] = (3.0f * t3 - 6.0f * t2 + 4.0f) / 6.0f;
    w[2] = (-3.0f * t3 + 3.0f * t2 + 3.0f * t + 1.0f) / 6.0f;
    w[3] = t3 / 6.0f;
  }

  CurvePoint out{GfVec3f(0.0f), 0.0f};
  for (int k = 0; k < 4; ++k) {
    out.p += c[k].p * w[k];
    out.width += c[k].width * w[k];
  }

  return out;
}

/// Returns how many points `Evaluate` produces for one curve, without evaluating it.
size_t EvaluatedPointCount(int count, TfToken const &type, TfToken const &basis,
                           bool periodic, int samples)
{
  if (count <= 0) return 0;
  if (type != HdTokens->cubic || count < 4) return size_t(count) + (periodic ? 1 : 0);

  const bool bezier = basis == HdTokens->bezier;
  size_t ctrl = size_t(count);
  if (periodic) ctrl += bezier ? 1 : 3;
  else if (!bezier) ctrl += 2;

  const size_t step = bezier ? 3 : 1;
  size_t segments = 0;
  for (size_t s = 0; s + 3 < ctrl; s += step) ++segments;
  return segments == 0 ? 0 : segments * size_t(samples) + 1;
}

// Evaluates the curve into a polyline, with `samples` points for each cubic segment.
std::vector<CurvePoint> Evaluate(std::vector<CurvePoint> const &cv, TfToken const &type,
                                 TfToken const &basis, bool periodic, int samples)
{
  if (type != HdTokens->cubic || cv.size() < 4) {
    std::vector<CurvePoint> out = cv;
    if (periodic && !cv.empty()) out.push_back(cv.front());
    return out;
  }

  std::vector<CurvePoint> ctrl = cv;
  const bool bezier = basis == HdTokens->bezier;
  if (periodic) {
    if (bezier) ctrl.push_back(cv.front());
    else for (int k = 0; k < 3; ++k) ctrl.push_back(cv[k % cv.size()]);
  } else if (!bezier) {
    ctrl.insert(ctrl.begin(), cv.front());
    ctrl.push_back(cv.back());
  }

  const size_t step = bezier ? 3 : 1;
  std::vector<CurvePoint> out;
  out.reserve(EvaluatedPointCount(int(cv.size()), type, basis, periodic, samples));
  for (size_t s = 0; s + 3 < ctrl.size(); s += step) {
    for (int i = (out.empty() ? 0 : 1); i <= samples; ++i) {
      out.push_back(Cubic(basis, &ctrl[s], float(i) / samples));
    }
  }

  return out;
}

// A tube of `sides` around the polyline, with frames carried along it so it doesn't twist.
/// Builds a flat strip along `line`, across the up axis where it can be, with two triangles per segment where a tube
/// takes twelve.
void Ribbon(std::vector<CurvePoint> const &line, VtVec3fArray &points, VtVec3iArray &tris)
{
  const size_t base = points.size();
  points.reserve(base + line.size() * 2);
  for (size_t i = 0; i < line.size(); ++i) {
    const GfVec3f t = (i + 1 < line.size() ? line[i + 1].p - line[i].p : line[i].p - line[i - 1].p).GetNormalized();
    GfVec3f across = GfCross(t, GfVec3f(0, 1, 0));
    if (across.GetLength() < 1e-3f) across = GfCross(t, GfVec3f(1, 0, 0));
    across = across.GetNormalized() * std::max(line[i].width * 0.5f, 1e-5f);
    points.push_back(line[i].p + across);
    points.push_back(line[i].p - across);
  }

  for (size_t i = 0; i + 1 < line.size(); ++i) {
    const int a = int(base + i * 2);
    tris.push_back(GfVec3i(a, a + 1, a + 3));
    tris.push_back(GfVec3i(a, a + 3, a + 2));
  }
}

/// A prim's curve points, widths and vertex counts, with any curve indices and segments spelled out.
struct CurveSource
{
  VtVec3fArray points;
  VtFloatArray widths;
  VtIntArray counts;
};

/// Hydra's guide lines index their points and draw each vertex pair as its own segment.
CurveSource ExpandCurveSource(HdBasisCurvesTopology const &topology, VtVec3fArray const &points,
                              VtFloatArray const &widths, float worldScale)
{
  CurveSource out{points, widths, topology.GetCurveVertexCounts()};
  VtIntArray const &indices = topology.GetCurveIndices();
  const bool segmented = topology.GetCurveWrap() == HdTokens->segmented;
  if (indices.empty() && !segmented) return out;

  const GfVec3f *p = points.cdata();
  const float *w = widths.cdata();
  const bool perVertex = widths.size() == points.size();
  const size_t total = indices.empty() ? points.size() : indices.size();
  std::vector<GfVec3f> gathered;
  std::vector<float> gatheredWidths;
  std::vector<int> counts;
  auto push = [&](size_t i) {
    const int at = indices.empty() ? int(i) : indices.cdata()[i];
    const bool valid = at >= 0 && size_t(at) < points.size();
    gathered.push_back(valid ? p[at] : GfVec3f(0.0f));
    if (perVertex) gatheredWidths.push_back(valid ? w[at] : 0.0f);
  };

  size_t offset = 0;
  for (int count : topology.GetCurveVertexCounts()) {
    if (count <= 0 || offset + size_t(count) > total) break;
    if (segmented) {
      for (int k = 0; k + 1 < count; k += 2) {
        push(offset + size_t(k));
        push(offset + size_t(k) + 1);
        counts.push_back(2);
      }
    } else {
      for (int k = 0; k < count; ++k) push(offset + size_t(k));
      counts.push_back(count);
    }

    offset += size_t(count);
  }

  out.points = VtVec3fArray(gathered.begin(), gathered.end());
  out.counts = VtIntArray(counts.begin(), counts.end());
  if (perVertex) out.widths = VtFloatArray(gatheredWidths.begin(), gatheredWidths.end());
  if (segmented && !gathered.empty()) {
    // Storm draws guide lines a pixel wide whatever their width, so they become a hairline of their span.
    GfVec3f lo = gathered.front(), hi = gathered.front();
    for (GfVec3f const &q : gathered) {
      for (int a = 0; a < 3; ++a) { lo[a] = std::min(lo[a], q[a]); hi[a] = std::max(hi[a], q[a]); }
    }

    // They are never thinner than a few millimetres in the world, or short ones like the origin axes would vanish.
    const float span = (hi - lo).GetLength();
    out.widths = VtFloatArray(1, std::max({span * 0.006f, 0.004f / std::max(worldScale, 1e-6f), 1e-4f}));
  }

  return out;
}

void Tube(std::vector<CurvePoint> const &line, int sides, VtVec3fArray &points, VtVec3iArray &tris)
{
  if (line.size() < 2) return;
  if (sides == 2) {
    Ribbon(line, points, tris);
    return;
  }

  const size_t base = points.size();
  const size_t triBase = tris.size();
  const size_t ringVerts = line.size() * size_t(sides);
  const size_t ringTris = (line.size() - 1) * size_t(sides) * 2;
  points.resize(base + ringVerts);
  tris.resize(triBase + ringTris);
  GfVec3f *dstPoints = points.data() + base;
  GfVec3i *dstTris = tris.data() + triBase;

  GfVec3f tangent = (line[1].p - line[0].p).GetNormalized();
  GfVec3f normal = std::abs(tangent[1]) < 0.9f ? GfCross(tangent, GfVec3f(0, 1, 0)).GetNormalized()
                                               : GfCross(tangent, GfVec3f(1, 0, 0)).GetNormalized();
  for (size_t i = 0; i < line.size(); ++i) {
    const GfVec3f ahead = i + 1 < line.size() ? line[i + 1].p - line[i].p : line[i].p - line[i - 1].p;
    const GfVec3f behind = i > 0 ? line[i].p - line[i - 1].p : ahead;
    GfVec3f t = (ahead.GetNormalized() + behind.GetNormalized());
    if (t.GetLength() < 1e-6f) t = ahead;
    t.Normalize();
    normal = (normal - t * GfDot(normal, t));
    if (normal.GetLength() < 1e-6f) normal = std::abs(t[1]) < 0.9f ? GfCross(t, GfVec3f(0, 1, 0)) : GfCross(t, GfVec3f(1, 0, 0));
    normal.Normalize();
    const GfVec3f binormal = GfCross(t, normal);
    const float r = std::max(line[i].width * 0.5f, 1e-5f);
    GfVec3f *ring = dstPoints + i * size_t(sides);
    for (int k = 0; k < sides; ++k) {
      const float a = 2.0f * float(M_PI) * float(k) / float(sides);
      ring[k] = line[i].p + (normal * std::cos(a) + binormal * std::sin(a)) * r;
    }
  }

  for (size_t i = 0; i + 1 < line.size(); ++i) {
    GfVec3i *quads = dstTris + i * size_t(sides) * 2;
    for (int k = 0; k < sides; ++k) {
      const int a = int(i) * sides + k, b = int(i) * sides + (k + 1) % sides;
      const int c = a + sides, d = b + sides;
      quads[k * 2] = GfVec3i(a, b, d);
      quads[k * 2 + 1] = GfVec3i(a, d, c);
    }
  }
}

} // namespace

HdAkariBasisCurves::HdAkariBasisCurves(SdfPath const &id) : HdBasisCurves(id) {}

HdAkariBasisCurves::~HdAkariBasisCurves() = default;

HdDirtyBits
HdAkariBasisCurves::GetInitialDirtyBitsMask() const
{
  return HdChangeTracker::Clean | HdChangeTracker::DirtyTopology | HdChangeTracker::DirtyPoints |
         HdChangeTracker::DirtyTransform | HdChangeTracker::DirtyVisibility | HdChangeTracker::DirtyPrimvar |
         HdChangeTracker::DirtyWidths | HdChangeTracker::DirtyMaterialId | HdChangeTracker::DirtyInstancer |
         HdChangeTracker::DirtyInstanceIndex;
}

HdDirtyBits
HdAkariBasisCurves::_PropagateDirtyBits(HdDirtyBits bits) const
{
  return bits;
}

void
HdAkariBasisCurves::_InitRepr(TfToken const &reprToken, HdDirtyBits *dirtyBits)
{
  const auto it = std::find_if(_reprs.begin(), _reprs.end(), _ReprComparator(reprToken));
  if (it == _reprs.end()) {
    _reprs.emplace_back(reprToken, std::make_shared<HdRepr>());
    *dirtyBits |= HdChangeTracker::NewRepr;
  }
}

void
HdAkariBasisCurves::Sync(HdSceneDelegate *sceneDelegate,
                         HdRenderParam   *renderParam,
                         HdDirtyBits     *dirtyBits,
                         TfToken const   & /*reprToken*/)
{
  const SdfPath &id = GetId();
  auto *param = static_cast<HdAkariRenderParam *>(renderParam);
  HdAkariScene *scene = param ? param->GetScene() : nullptr;
  if (!scene) {
    *dirtyBits = HdChangeTracker::Clean;
    return;
  }

  HdAkariSyncStyle(sceneDelegate, id, GetPrimId(), scene);
  if (_SyncHair(sceneDelegate, renderParam, *dirtyBits)) {
    *dirtyBits = HdChangeTracker::Clean;
    return;
  }

  HdAkariMeshData data;
  data.id = id;
  data.primId = GetPrimId();
  data.transform = sceneDelegate->GetTransform(id);
  data.visible = sceneDelegate->GetVisible(id);

  const HdDirtyBits geometryBits = HdChangeTracker::DirtyTopology | HdChangeTracker::DirtyPoints |
                                   HdChangeTracker::DirtyWidths;
  const bool rebuildGeometry = !_geometryBuilt || (*dirtyBits & geometryBits) != 0;

  if (rebuildGeometry) {
    const HdBasisCurvesTopology topology = GetBasisCurvesTopology(sceneDelegate);
    const VtValue pointsVal = sceneDelegate->Get(id, HdTokens->points);
    const VtValue widthsVal = sceneDelegate->Get(id, HdTokens->widths);

    // This is const because a non-const VtArray detaches from Hydra's copy on its first element access.
    const VtVec3fArray authoredCv = pointsVal.IsHolding<VtVec3fArray>() ? pointsVal.UncheckedGet<VtVec3fArray>() : VtVec3fArray();
    const VtFloatArray authoredWidths = widthsVal.IsHolding<VtFloatArray>() ? widthsVal.UncheckedGet<VtFloatArray>()
                              : widthsVal.IsHolding<float>() ? VtFloatArray(1, widthsVal.UncheckedGet<float>())
                              : widthsVal.IsHolding<double>() ? VtFloatArray(1, float(widthsVal.UncheckedGet<double>()))
                              : VtFloatArray();

    const GfMatrix4d &xf = data.transform;
    const float worldScale = float(std::cbrt(std::abs(xf.GetDeterminant3())));
    const CurveSource source = ExpandCurveSource(topology, authoredCv, authoredWidths, worldScale);
    const VtVec3fArray cv = source.points;
    const VtFloatArray widths = source.widths;
    const VtIntArray counts = source.counts;
    const bool periodic = topology.GetCurveWrap() == HdTokens->periodic;
    const TfToken &type = topology.GetCurveType();
    const TfToken &basis = topology.GetCurveBasis();
    const float maxWidth = widths.empty() ? 0.01f : *std::max_element(widths.begin(), widths.end());

    // Dense scatters become flat ribbons so thousands of curves stay affordable, while sparse prominent curves keep
    // round tubes.
    const size_t curveCount = counts.size();
    const int samples = curveCount > 1000 ? 1 : 8;
    const int sides = curveCount > 1000 ? 2 : maxWidth > 0.02f ? 8 : 6;

    // Bound one prim's tubes, sampling whole curves evenly when they exceed the budget.
    const size_t vertexBudget = CurveVertexBudget(sceneDelegate, id);
    const size_t triangleBudget = vertexBudget * 2;
    size_t totalVertices = 0, totalTriangles = 0, offset = 0;
    for (int count : counts) {
      if (count <= 0 || offset + size_t(count) > cv.size()) break;
      const size_t n = EvaluatedPointCount(count, type, basis, periodic, samples);
      if (n >= 2) {
        totalVertices += n * size_t(sides);
        totalTriangles += (n - 1) * size_t(sides == 2 ? 1 : sides) * 2;
      }

      offset += size_t(count);
    }

    const size_t stride = std::max<size_t>(
        {1, (totalVertices + vertexBudget - 1) / vertexBudget,
         (totalTriangles + triangleBudget - 1) / triangleBudget});
    const size_t kept = (curveCount + stride - 1) / stride;
    if (stride > 1) WarnCurvesSampled(id, curveCount, kept);

    // Reserve the selected geometry up front, so a dense prim doesn't keep doubling its buffers.
    size_t reserveVertices = 0, reserveTriangles = 0;
    offset = 0;
    for (size_t c = 0; c < counts.size(); ++c) {
      const int count = counts[c];
      if (count <= 0 || offset + size_t(count) > cv.size()) break;
      if (c % stride == 0) {
        const size_t n = EvaluatedPointCount(count, type, basis, periodic, samples);
        if (n >= 2) {
          reserveVertices += n * size_t(sides);
          reserveTriangles += (n - 1) * size_t(sides == 2 ? 1 : sides) * 2;
        }
      }

      offset += size_t(count);
    }

    data.points.reserve(reserveVertices);
    data.triangleIndices.reserve(reserveTriangles);

    offset = 0;
    for (size_t c = 0; c < counts.size(); ++c) {
      const int count = counts[c];
      if (count <= 0 || offset + size_t(count) > cv.size()) break;
      if (c % stride == 0) {
        std::vector<CurvePoint> line(size_t(count), CurvePoint{GfVec3f(0.0f), 0.0f});
        for (int i = 0; i < count; ++i) {
          const size_t v = offset + size_t(i);
          const float w = widths.empty() ? 0.01f
                        : widths.size() == cv.size() ? widths[v]
                        : widths.size() == counts.size() ? widths[c] : widths[0];
          line[size_t(i)] = CurvePoint{cv[v], w};
        }

        Tube(Evaluate(line, type, basis, periodic, samples), sides, data.points, data.triangleIndices);
      }

      offset += size_t(count);
    }

    _tubePoints = data.points;
    _tubeTriangles = data.triangleIndices;
    _geometryBuilt = true;
  } else {
    data.points = _tubePoints;
    data.triangleIndices = _tubeTriangles;
  }

  // Ribbons and tubes are quads, each split from its first corner to its third.
  data.innerEdges.resize(data.triangleIndices.size());
  uint8_t *innerEdges = data.innerEdges.data();
  for (size_t t = 0; t < data.innerEdges.size(); ++t) innerEdges[t] = t % 2 == 0 ? 2 : 4;

  const VtValue colorVal = sceneDelegate->Get(id, HdTokens->displayColor);
  if (colorVal.IsHolding<VtVec3fArray>() && !colorVal.UncheckedGet<VtVec3fArray>().empty()) {
    data.displayColor = colorVal.UncheckedGet<VtVec3fArray>()[0];
  } else if (colorVal.IsHolding<GfVec3f>()) {
    // A draw mode stand-in gives its drawModeColor as one value, not an array.
    data.displayColor = colorVal.UncheckedGet<GfVec3f>();
  }

  VtIntArray faceCounts(data.triangleIndices.size(), 3);
  VtIntArray faceIndices(data.triangleIndices.size() * 3);
  for (size_t t = 0; t < data.triangleIndices.size(); ++t) {
    for (int k = 0; k < 3; ++k) faceIndices[t * 3 + k] = data.triangleIndices.cdata()[t][k];
  }

  HdMeshTopology mesh(PxOsdOpenSubdivTokens->none, HdTokens->rightHanded, faceCounts, faceIndices);
  HdMeshUtil meshUtil(&mesh, id);
  HdAkariTextureAtlas *atlas = param->GetTextureAtlas();
  if (atlas) atlas->EnsureGridSized(sceneDelegate);
  HdAkariSyncMaterial(sceneDelegate, id, atlas, meshUtil, data);
  data.dataRevision = ++_dataGeneration;

  // Moving points keep the revision. Only new triangles or UVs lay the curves out again.
  if (_topologyRevision == 0 || data.triangleIndices != _topologyTriangles || data.uvs != _topologyUvs) {
    _topologyTriangles = data.triangleIndices;
    _topologyUvs = data.uvs;
    _topologyRevision = data.dataRevision;
  }

  data.topologyRevision = _topologyRevision;

  _UpdateInstancer(sceneDelegate, dirtyBits);
  const SdfPath instancerId = GetInstancerId();
  if (!instancerId.IsEmpty()) {
    HdInstancer::_SyncInstancerAndParents(sceneDelegate->GetRenderIndex(), instancerId);
    HdAkariInstanceSet set = HdAkariInstances(sceneDelegate->GetRenderIndex(), instancerId, id);
    data.instances = std::move(set.transforms);
    data.instancesKey = set.key;
  }

  if (data.triangleIndices.empty() || (!instancerId.IsEmpty() && data.instances.empty())) {
    scene->RemoveMesh(id);
  } else {
    data.contentKey = HdAkariMeshContentKey(data);
    scene->UpdateMesh(std::move(data));
  }

  *dirtyBits = HdChangeTracker::Clean;
}

bool
HdAkariBasisCurves::_PoseHair(HdSceneDelegate *sceneDelegate, HdAkariScene *scene, HdDirtyBits bits)
{
  const HdDirtyBits rebuilds = HdChangeTracker::DirtyTopology | HdChangeTracker::DirtyPrimvar |
                               HdChangeTracker::DirtyNormals | HdChangeTracker::DirtyWidths |
                               HdChangeTracker::DirtyMaterialId | HdChangeTracker::DirtyInstancer;
  if (_skinComputation.IsEmpty() || (bits & rebuilds)) return false;
  if (HdAkariSkinRestPoints(sceneDelegate, _skinComputation) != _skinRestPoints) return false;

  SdfPath const &id = GetId();
  VtMatrix4fArray xforms;
  GfVec3f lo, hi;
  if (!HdAkariReadSkinXforms(sceneDelegate, id, _skinComputation, _skinJointBounds, xforms, lo, hi)) return false;
  return scene->UpdateMeshSkin(id, xforms, lo, hi, sceneDelegate->GetTransform(id), sceneDelegate->GetVisible(id),
                               ++_dataGeneration);
}

bool
HdAkariBasisCurves::_SyncHair(HdSceneDelegate *sceneDelegate, HdRenderParam *renderParam, HdDirtyBits bits)
{
  SdfPath const &id = GetId();
  auto *param = static_cast<HdAkariRenderParam *>(renderParam);
  HdAkariScene *scene = param->GetScene();
  if (_PoseHair(sceneDelegate, scene, bits)) return true;

  _skinComputation = SdfPath();
  if (!GetInstancerId().IsEmpty() || !HdAkariIsHair(sceneDelegate, id)) return false;

  HdAkariMeshData data;
  data.id = id;
  data.primId = GetPrimId();
  data.transform = sceneDelegate->GetTransform(id);
  data.visible = sceneDelegate->GetVisible(id);

  HdAkariHairCurves hair;
  hair.counts = GetBasisCurvesTopology(sceneDelegate).GetCurveVertexCounts();
  hair.points = sceneDelegate->Get(id, HdTokens->points).GetWithDefault<VtVec3fArray>();
  hair.normals = sceneDelegate->Get(id, HdTokens->normals).GetWithDefault<VtVec3fArray>();
  hair.widths = sceneDelegate->Get(id, HdTokens->widths).GetWithDefault<VtFloatArray>();
  hair.colors = sceneDelegate->Get(id, HdTokens->displayColor).GetWithDefault<VtVec3fArray>();

  const SdfPath skin = HdAkariSkinComputation(sceneDelegate, id);
  const size_t joints = skin.IsEmpty() ? 0 : HdAkariSkinJointCount(sceneDelegate, skin);
  if (joints > 0 && HdAkariReadSkinRest(sceneDelegate, skin, joints, data, _skinJointBounds) &&
      HdAkariReadSkinXforms(sceneDelegate, id, skin, _skinJointBounds, data.skinXforms, data.skinMin, data.skinMax)) {
    _skinComputation = skin;
    _skinRestPoints = HdAkariSkinRestPoints(sceneDelegate, skin);
    hair.points = data.points;
    hair.normals = HdAkariSkinRestNormals(sceneDelegate, skin);
    data.skinRevision = ++_skinRevision;

    const GfMatrix4f bind = HdAkariSkinBind(sceneDelegate, skin);
    for (GfVec3f &normal : hair.normals) normal = bind.TransformDir(normal);
  }

  // While hair is combed its strands only move, and everything laid out for them before still fits.
  const HdDirtyBits moves = HdChangeTracker::DirtyPoints | HdChangeTracker::DirtyNormals | HdChangeTracker::DirtyTransform |
                            HdChangeTracker::DirtyExtent | HdChangeTracker::DirtyVisibility;
  const HdDirtyBits changes = bits & HdChangeTracker::AllSceneDirtyBits;
  const bool keepsCounts = _hairLayout != 0 && (changes & HdChangeTracker::DirtyTopology) == 0;
  const bool onlyMoved = keepsCounts && (changes & ~moves) == 0;
  if (keepsCounts) hair.laidOutTriangles = _topologyTriangles;
  if (keepsCounts && data.skinInfluences == _hairInfluences) hair.laidOutInfluences = _laidOutInfluences;
  else _hairInfluences = data.skinInfluences;

  HdAkariLayOutStrands(hair, data);
  _topologyTriangles = data.triangleIndices;
  _laidOutInfluences = data.skinInfluences;
  if (data.triangleIndices.empty()) {
    scene->RemoveMesh(id);
    return true;
  }

  HdMeshTopology topology(PxOsdOpenSubdivTokens->none, HdTokens->rightHanded, VtIntArray(), VtIntArray());
  HdMeshUtil meshUtil(&topology, id);
  HdAkariTextureAtlas *atlas = param->GetTextureAtlas();
  if (atlas) atlas->EnsureGridSized(sceneDelegate);
  HdAkariSyncMaterial(sceneDelegate, id, atlas, meshUtil, data);
  if (onlyMoved) data.uvs = _topologyUvs;
  else HdAkariColorStrands(hair, data);

  // A primvar that changed may only have been the skin's weights, which leaves the colors as they were.
  data.dataRevision = ++_dataGeneration;
  if (!keepsCounts || data.uvs != _topologyUvs) _hairLayout = data.dataRevision;
  _topologyUvs = data.uvs;
  data.topologyRevision = _hairLayout;
  scene->UpdateMesh(std::move(data));
  return true;
}

void
HdAkariBasisCurves::Finalize(HdRenderParam *renderParam)
{
  if (auto *param = static_cast<HdAkariRenderParam *>(renderParam)) {
    if (HdAkariScene *scene = param->GetScene()) {
      scene->RemoveMesh(GetId(), GetPrimId());
      scene->RemoveStyle(GetPrimId());
    }
  }
}

PXR_NAMESPACE_CLOSE_SCOPE
