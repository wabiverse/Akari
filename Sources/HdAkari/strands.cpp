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
# include <Tf/smallVector.h>
# include <Work/loops.h>
#else
# include <pxr/pxr.h>
# include <pxr/base/tf/smallVector.h>
# include <pxr/base/work/loops.h>
#endif

#include "HdAkari/strands.h"

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <numeric>
#include <utility>
#include <vector>

PXR_NAMESPACE_OPEN_SCOPE

namespace {

/// The fewest and the most points along a strand.
constexpr int kFewest = 2, kMost = 192;

/// The most joints that one point follows once two of its neighbors blend.
constexpr int kInfluences = 4;

/// Mixes the bits of a strand's number, which puts the strands in an order that looks random but never changes.
uint32_t Shuffled(uint32_t n)
{
  n = (n ^ (n >> 16)) * 0x7FEB352Du;
  n = (n ^ (n >> 15)) * 0x846CA68Bu;
  return n ^ (n >> 16);
}

/// Three numbers that are worked on at once.
typedef float Float3 __attribute__((__ext_vector_type__(3)));
typedef int Int3 __attribute__((__ext_vector_type__(3)));

/// The place of a strand's point among the points of its curve.
struct Place
{
  size_t from = 0, to = 0;
  float t = 0.0f;
};

/// Where each strand comes from, in the order they are drawn.
struct Layout
{
  std::vector<int> curves;
  std::vector<size_t> starts;
  int along = 0;

  explicit Layout(HdAkariHairCurves const &hair)
  {
    size_t start = 0;
    starts.reserve(hair.counts.size());
    for (size_t c = 0; c < hair.counts.size(); ++c) {
      const int count = hair.counts.cdata()[c];
      starts.push_back(start);
      if (count < 0 || start + size_t(count) > hair.points.size()) break;
      if (count >= 2) {
        curves.push_back(int(c));
        along = std::max(along, count);
      }
      start += size_t(count);
    }

    along = std::clamp(along, kFewest, kMost);
    std::sort(curves.begin(), curves.end(), [](int a, int b) { return Shuffled(uint32_t(a)) < Shuffled(uint32_t(b)); });
  }

  Place At(HdAkariHairCurves const &hair, int curve, int point) const
  {
    const int count = hair.counts.cdata()[curve];
    const float at = float(point) * float(count - 1) / float(along - 1);
    const int from = std::min(int(at), count - 1);
    return {starts[size_t(curve)] + size_t(from), starts[size_t(curve)] + size_t(std::min(from + 1, count - 1)), at - float(from)};
  }
};

template <class T>
T Blend(T const *values, Place const &place) { return values[place.from] * (1.0f - place.t) + values[place.to] * place.t; }

/// Blends the joints that two neighbors follow, and keeps the ones that pull the most.
void BlendInfluences(GfVec2f const *given, int perPoint, Place const &place, GfVec2f *out, int kept)
{
  TfSmallVector<GfVec2f, 16> sum;
  const auto add = [&](size_t point, float share) {
    for (int k = 0; k < perPoint; ++k) {
      const GfVec2f &pull = given[point * size_t(perPoint) + size_t(k)];
      if (pull[1] * share <= 0.0f) continue;

      const auto same = std::find_if(sum.begin(), sum.end(), [&](GfVec2f const &other) { return other[0] == pull[0]; });
      if (same != sum.end()) (*same)[1] += pull[1] * share;
      else sum.emplace_back(pull[0], pull[1] * share);
    }
  };
  add(place.from, 1.0f - place.t);
  add(place.to, place.t);

  std::sort(sum.begin(), sum.end(), [](GfVec2f const &a, GfVec2f const &b) { return a[1] > b[1]; });
  if (sum.size() > size_t(kept)) sum.resize(size_t(kept));

  float total = 0.0f;
  for (GfVec2f const &pull : sum) total += pull[1];
  for (int k = 0; k < kept; ++k) {
    out[k] = size_t(k) < sum.size() ? GfVec2f(sum[size_t(k)][0], sum[size_t(k)][1] / total) : GfVec2f(0.0f);
  }
}

float WidthAt(HdAkariHairCurves const &hair, int curve, Place const &place)
{
  if (hair.widths.empty()) return 0.01f;
  if (hair.widths.size() == hair.points.size()) return Blend(hair.widths.cdata(), place);
  return hair.widths.cdata()[hair.widths.size() == hair.counts.size() ? size_t(curve) : 0];
}

/// Two triangles for each piece of a strand, between the pairs at its ends.
VtVec3iArray Quads(size_t strands, int along)
{
  // Every strand is made like the first one, only further on in the points.
  std::vector<int> first;
  first.reserve(size_t(along - 1) * 6);
  for (int k = 0; k + 1 < along; ++k) {
    const int a = k * 2;
    first.insert(first.end(), {a, a + 1, a + 3, a, a + 3, a + 2});
  }

  VtVec3iArray triangles(strands * size_t(along - 1) * 2);
  int *const corners = triangles.data()->data();
  WorkParallelForN(strands, [&](size_t begin, size_t end) {
    for (size_t s = begin; s < end; ++s) {
      const int offset = int(s * size_t(along) * 2);
      std::transform(first.begin(), first.end(), corners + s * first.size(), [=](int corner) { return corner + offset; });
    }
  });

  return triangles;
}

/// A color as one whole number, with eight bits for each channel.
uint32_t Packed(GfVec3f const &color)
{
  const Float3 channels = {color[0], color[1], color[2]};
  const Float3 held = __builtin_elementwise_min(__builtin_elementwise_max(channels, Float3(0.0f)), Float3(1.0f));
  const Int3 steps = __builtin_convertvector(held * 255.0f + 0.5f, Int3);
  return uint32_t(steps.x << 16 | steps.y << 8 | steps.z);
}

}  // namespace

void HdAkariLayOutStrands(HdAkariHairCurves const &hair, HdAkariMeshData &data)
{
  const Layout layout(hair);
  const size_t strands = layout.curves.size();
  const size_t total = strands * size_t(layout.along);
  data.strandPoints = 0;
  data.points = VtVec3fArray();
  data.triangleIndices = VtVec3iArray();
  if (strands == 0) return;

  const GfVec3f *given = hair.points.cdata();
  const bool hasNormals = hair.normals.size() == hair.points.size();
  const GfVec3f middle = std::accumulate(given, given + hair.points.size(), GfVec3f(0.0f)) / float(hair.points.size());

  const int perPoint = data.skinInfluencesPerPoint;
  const bool isSkinned = perPoint > 0 && data.skinInfluences.size() == hair.points.size() * size_t(perPoint);
  const int kept = std::min(perPoint * 2, kInfluences);
  const bool blends = isSkinned && hair.laidOutInfluences.size() != total * 2 * size_t(kept);
  VtVec2fArray influences = hair.laidOutInfluences;
  if (blends) influences = VtVec2fArray(total * 2 * size_t(kept));
  GfVec2f *const pulls = blends ? influences.data() : nullptr;

  VtVec3fArray points(total * 2);
  GfVec3f *const out = points.data();
  std::vector<double> widths(strands);
  WorkParallelForN(strands, [&](size_t begin, size_t end) {
    for (size_t s = begin; s < end; ++s) {
      const int curve = layout.curves[s];
      for (int k = 0; k < layout.along; ++k) {
        const Place place = layout.At(hair, curve, k);
        const GfVec3f point = Blend(given, place);
        GfVec3f outward = hasNormals ? Blend(hair.normals.cdata(), place) : point - middle;
        if (outward.Normalize() < 1e-6f) outward = GfVec3f(0.0f, 1.0f, 0.0f);

        const size_t at = (s * size_t(layout.along) + size_t(k)) * 2;
        const float width = std::max(WidthAt(hair, curve, place), 1e-6f);
        widths[s] += width;
        out[at] = point;
        out[at + 1] = point + outward * (width * 0.5f);

        if (!blends) continue;
        GfVec2f *const pull = pulls + at * size_t(kept);
        BlendInfluences(data.skinInfluences.cdata(), perPoint, place, pull, kept);
        std::copy(pull, pull + kept, pull + kept);
      }
    }
  });

  data.points = std::move(points);
  data.triangleIndices = hair.laidOutTriangles.empty() ? Quads(strands, layout.along) : hair.laidOutTriangles;
  data.strandPoints = layout.along;
  data.strandWidth = float(std::accumulate(widths.begin(), widths.end(), 0.0) / double(total));
  if (isSkinned) {
    data.skinInfluences = std::move(influences);
    data.skinInfluencesPerPoint = kept;
  }
}

void HdAkariColorStrands(HdAkariHairCurves const &hair, HdAkariMeshData &data)
{
  const bool perCurve = hair.colors.size() == hair.counts.size();
  if (data.uvs.empty() || data.uvs[0][0] >= 0.0f || data.strandPoints == 0) return;
  if (!perCurve && hair.colors.size() != hair.points.size()) return;

  const Layout layout(hair);
  VtVec2fArray uvs(data.points.size(), data.uvs[0]);
  GfVec2f *const out = uvs.data();
  WorkParallelForN(layout.curves.size(), [&](size_t begin, size_t end) {
    for (size_t s = begin; s < end; ++s) {
      const int curve = layout.curves[s];
      for (int k = 0; k < layout.along; ++k) {
        const GfVec3f color = perCurve ? hair.colors.cdata()[curve] : Blend(hair.colors.cdata(), layout.At(hair, curve, k));
        GfVec2f *const pair = out + (s * size_t(layout.along) + size_t(k)) * 2;
        pair[0][1] = pair[1][1] = float(Packed(color)) + 1.0f;
      }
    }
  });

  data.uvs = std::move(uvs);
}

PXR_NAMESPACE_CLOSE_SCOPE
