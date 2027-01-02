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
#include "HdAkari/skinning.h"
#include "HdAkari/stageInfo.h"

#if __has_include(<pxr/pxrns.h>)
# include <Gf/matrix4d.h>
# include <Gf/matrix4f.h>
# include <Gf/range3f.h>
# include <Hd/extComputation.h>
# include <Hd/renderIndex.h>
# include <Hd/sceneDelegate.h>
# include <Hd/tokens.h>
# include <Tf/staticTokens.h>
# include <Work/loops.h>
#else
# include <pxr/base/gf/matrix4d.h>
# include <pxr/base/gf/matrix4f.h>
# include <pxr/base/gf/range3f.h>
# include <pxr/imaging/hd/extComputation.h>
# include <pxr/imaging/hd/renderIndex.h>
# include <pxr/imaging/hd/sceneDelegate.h>
# include <pxr/imaging/hd/tokens.h>
# include <pxr/base/tf/staticTokens.h>
# include <pxr/base/work/loops.h>
#endif

#include <algorithm>
#include <mutex>

PXR_NAMESPACE_OPEN_SCOPE

TF_DEFINE_PRIVATE_TOKENS(_skinTokens,
  (restPoints)
  (restNormals)
  (geomBindXform)
  (influences)
  (numInfluencesPerComponent)
  (hasConstantInfluences)
  (blendShapeOffsets)
  (skinningXforms)
  (skinningDualQuats)
  (skelLocalToWorld)
  (primWorldToLocal)
);

namespace {

// Returns a skinning input, resolved through the aggregator computation that holds the rest data.
VtValue SkinInput(HdSceneDelegate *sceneDelegate, SdfPath const &comp, TfToken const &name)
{
  for (HdExtComputationInputDescriptor const &in : sceneDelegate->GetExtComputationInputDescriptors(comp)) {
    if (in.name == name) return sceneDelegate->GetExtComputationInput(in.sourceComputationId, in.sourceComputationOutputName);
  }

  return sceneDelegate->GetExtComputationInput(comp, name);
}

GfMatrix4f SkinMatrix(VtValue const &value)
{
  if (value.IsHolding<GfMatrix4f>()) return value.UncheckedGet<GfMatrix4f>();
  if (value.IsHolding<GfMatrix4d>()) return GfMatrix4f(value.UncheckedGet<GfMatrix4d>());
  return GfMatrix4f(1.0f);
}

}  // namespace

// Returns the linear skinning computation behind the points. It is recognized by the joint matrices it takes rather
// than by USD's GLSL kernel, which Akari never runs and which goes missing when its shader resource isn't found or CPU
// skinning is forced. Without it, every frame would skin all the points on the CPU and send them over again.
SdfPath HdAkariSkinComputation(HdSceneDelegate *sceneDelegate, SdfPath const &id)
{
  for (HdExtComputationPrimvarDescriptor const &pv : sceneDelegate->GetExtComputationPrimvarDescriptors(id, HdInterpolationVertex)) {
    if (pv.name != HdTokens->points) continue;

    auto const *comp = static_cast<HdExtComputation const *>(
      sceneDelegate->GetRenderIndex().GetSprim(HdPrimTypeTokens->extComputation, pv.sourceComputationId));
    if (!comp) return SdfPath();

    // Dual quaternion skins take their quaternions as an input, and Akari's kernel only blends matrices.
    TfTokenVector const &inputs = comp->GetSceneInputNames();
    const bool joints = std::find(inputs.begin(), inputs.end(), _skinTokens->skinningXforms) != inputs.end();
    const bool dualQuats = std::find(inputs.begin(), inputs.end(), _skinTokens->skinningDualQuats) != inputs.end();
    if (!joints || dualQuats) return SdfPath();
    return pv.sourceComputationId;
  }

  return SdfPath();
}

// Reads the bind space rest points, the per point influences and each joint's rest bounds.
bool HdAkariReadSkinRest(HdSceneDelegate *sceneDelegate, SdfPath const &comp, size_t jointCount,
                  HdAkariMeshData &data, std::vector<float> &jointBounds)
{
  const VtValue offsets = SkinInput(sceneDelegate, comp, _skinTokens->blendShapeOffsets);
  if (offsets.IsHolding<VtVec4fArray>() && !offsets.UncheckedGet<VtVec4fArray>().empty()) return false;

  const VtValue restVal = SkinInput(sceneDelegate, comp, _skinTokens->restPoints);
  const VtValue inflVal = SkinInput(sceneDelegate, comp, _skinTokens->influences);
  const VtValue countVal = SkinInput(sceneDelegate, comp, _skinTokens->numInfluencesPerComponent);
  const VtValue constVal = SkinInput(sceneDelegate, comp, _skinTokens->hasConstantInfluences);
  if (!restVal.IsHolding<VtVec3fArray>() || !inflVal.IsHolding<VtVec2fArray>() || !countVal.IsHolding<int>()) return false;

  const VtVec3fArray &rest = restVal.UncheckedGet<VtVec3fArray>();
  const VtVec2fArray &infl = inflVal.UncheckedGet<VtVec2fArray>();
  const int k = countVal.UncheckedGet<int>();
  const bool constant = constVal.IsHolding<bool>() && constVal.UncheckedGet<bool>();
  const size_t n = rest.size();
  if (k <= 0 || n == 0 || infl.size() != (constant ? size_t(k) : n * k)) return false;

  const GfMatrix4f bind = SkinMatrix(SkinInput(sceneDelegate, comp, _skinTokens->geomBindXform));
  VtVec3fArray points(n);
  VtVec2fArray perPoint = infl;
  if (constant) {
    perPoint = VtVec2fArray(n * k);
    for (size_t i = 0; i < n; ++i) std::copy(infl.cbegin(), infl.cend(), perPoint.data() + i * k);
  }

  const GfVec3f *const from = rest.cdata();
  const GfVec2f *const pulls = perPoint.cdata();
  GfVec3f *const to = points.data();
  const GfRange3f nowhere(GfVec3f(3.4e38f), GfVec3f(-3.4e38f));
  std::vector<GfRange3f> bounds(jointCount, nowhere);
  std::mutex merging;
  WorkParallelForN(n, [&](size_t begin, size_t end) {
    std::vector<GfRange3f> own(jointCount, nowhere);
    for (size_t i = begin; i < end; ++i) {
      to[i] = bind.Transform(from[i]);
      for (int c = 0; c < k; ++c) {
        const GfVec2f &pull = pulls[i * k + c];
        const int j = int(pull[0]);
        if (pull[1] > 1e-5f && j >= 0 && size_t(j) < jointCount) own[size_t(j)].UnionWith(to[i]);
      }
    }

    std::lock_guard<std::mutex> lock(merging);
    for (size_t j = 0; j < jointCount; ++j) bounds[j].UnionWith(own[j]);
  }, 16384);

  jointBounds.resize(jointCount * 6);
  for (size_t j = 0; j < jointCount; ++j) {
    std::copy_n(bounds[j].GetMin().data(), 3, &jointBounds[j * 6]);
    std::copy_n(bounds[j].GetMax().data(), 3, &jointBounds[j * 6 + 3]);
  }

  data.points = std::move(points);
  data.skinInfluences = std::move(perPoint);
  data.skinInfluencesPerPoint = k;
  return true;
}

// Reads this frame's per joint matrices from bind space to prim local space, or the ones a running game poses the mesh
// with when it does.
bool HdAkariReadSkinXforms(HdSceneDelegate *sceneDelegate, SdfPath const &id, SdfPath const &comp,
                    std::vector<float> const &jointBounds, VtMatrix4fArray &out, GfVec3f &lo, GfVec3f &hi)
{
  VtMatrix4fArray skin;
  std::vector<float> live;
  if (HdAkariLiveSkin(id, &live) && live.size() * 6 == jointBounds.size() * 16) {
    skin.resize(live.size() / 16);
    for (size_t j = 0; j < skin.size(); ++j) {
      std::copy(live.begin() + j * 16, live.begin() + (j + 1) * 16, skin[j].data());
    }
  } else {
    const VtValue xfVal = SkinInput(sceneDelegate, comp, _skinTokens->skinningXforms);
    if (!xfVal.IsHolding<VtMatrix4fArray>()) return false;
    skin = xfVal.UncheckedGet<VtMatrix4fArray>();
  }
  if (skin.size() * 6 != jointBounds.size()) return false;

  const VtValue skelVal = SkinInput(sceneDelegate, comp, _skinTokens->skelLocalToWorld);
  const VtValue primVal = SkinInput(sceneDelegate, comp, _skinTokens->primWorldToLocal);
  const GfMatrix4d skel = skelVal.IsHolding<GfMatrix4d>() ? skelVal.UncheckedGet<GfMatrix4d>() : GfMatrix4d(1.0);
  const GfMatrix4d prim = primVal.IsHolding<GfMatrix4d>() ? primVal.UncheckedGet<GfMatrix4d>() : GfMatrix4d(1.0);
  const GfMatrix4f toLocal(skel * prim);

  out.resize(skin.size());
  lo = GfVec3f(3.4e38f); hi = GfVec3f(-3.4e38f);
  for (size_t j = 0; j < skin.size(); ++j) {
    out[j] = skin[j] * toLocal;
    const float *b = &jointBounds[j * 6];
    if (b[0] > b[3]) continue;
    for (int corner = 0; corner < 8; ++corner) {
      const GfVec3f p = out[j].Transform(GfVec3f(corner & 1 ? b[3] : b[0], corner & 2 ? b[4] : b[1], corner & 4 ? b[5] : b[2]));
      for (int a = 0; a < 3; ++a) { lo[a] = std::min(lo[a], p[a]); hi[a] = std::max(hi[a], p[a]); }
    }
  }

  if (lo[0] > hi[0]) lo = hi = GfVec3f(0.0f);
  return true;
}

VtVec3fArray HdAkariSkinRestPoints(HdSceneDelegate *sceneDelegate, SdfPath const &comp)
{
  const VtValue rest = SkinInput(sceneDelegate, comp, _skinTokens->restPoints);
  return rest.IsHolding<VtVec3fArray>() ? rest.UncheckedGet<VtVec3fArray>() : VtVec3fArray();
}

// A skinned prim has no normals of its own left, but the computation that holds its rest points holds them too.
VtVec3fArray HdAkariSkinRestNormals(HdSceneDelegate *sceneDelegate, SdfPath const &comp)
{
  for (HdExtComputationInputDescriptor const &in : sceneDelegate->GetExtComputationInputDescriptors(comp)) {
    if (in.name != _skinTokens->restPoints) continue;

    const VtValue rest = sceneDelegate->GetExtComputationInput(in.sourceComputationId, _skinTokens->restNormals);
    return rest.GetWithDefault<VtVec3fArray>();
  }

  return VtVec3fArray();
}

GfMatrix4f HdAkariSkinBind(HdSceneDelegate *sceneDelegate, SdfPath const &comp)
{
  return SkinMatrix(SkinInput(sceneDelegate, comp, _skinTokens->geomBindXform));
}

size_t HdAkariSkinJointCount(HdSceneDelegate *sceneDelegate, SdfPath const &comp)
{
  const VtValue xforms = SkinInput(sceneDelegate, comp, _skinTokens->skinningXforms);
  return xforms.IsHolding<VtMatrix4fArray>() ? xforms.UncheckedGet<VtMatrix4fArray>().size() : 0;
}

PXR_NAMESPACE_CLOSE_SCOPE
