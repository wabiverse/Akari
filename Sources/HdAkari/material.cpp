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
# include <Hd/material.h>
# include <Hd/materialNetworkSchema.h>
# include <Hd/materialNodeSchema.h>
# include <Hd/materialNodeParameterSchema.h>
# include <Hd/materialSchema.h>
# include <Hd/renderDelegate.h>
# include <Hd/renderIndex.h>
# include <Hd/sceneDelegate.h>
# include <Hd/sceneIndex.h>
# include <Vt/value.h>
#else
# include <pxr/pxr.h>
# include <pxr/imaging/hd/changeTracker.h>
# include <pxr/imaging/hd/material.h>
# include <pxr/imaging/hd/materialNetworkSchema.h>
# include <pxr/imaging/hd/materialNodeSchema.h>
# include <pxr/imaging/hd/materialNodeParameterSchema.h>
# include <pxr/imaging/hd/materialSchema.h>
# include <pxr/imaging/hd/renderDelegate.h>
# include <pxr/imaging/hd/renderIndex.h>
# include <pxr/imaging/hd/sceneDelegate.h>
# include <pxr/imaging/hd/sceneIndex.h>
# include <pxr/base/vt/value.h>
#endif

#include "HdAkari/material.h"
#include "HdAkari/materialBinding.h"
#include "HdAkari/renderParam.h"
#include "HdAkari/stageInfo.h"
#include "HdAkari/textureAtlas.h"

#include <algorithm>
#include <cmath>

PXR_NAMESPACE_OPEN_SCOPE

HdAkariMaterial::HdAkariMaterial(SdfPath const &id)
  : HdMaterial(id)
{}

HdDirtyBits
HdAkariMaterial::GetInitialDirtyBitsMask() const
{
  return HdMaterial::AllDirty;
}

void
HdAkariMaterial::Sync(HdSceneDelegate *sceneDelegate,
                      HdRenderParam   *renderParam,
                      HdDirtyBits     *dirtyBits)
{
  auto *param = static_cast<HdAkariRenderParam *>(renderParam);
  HdAkariTextureAtlas *atlas = param ? param->GetTextureAtlas() : nullptr;
  const bool changed = *dirtyBits & (HdMaterial::DirtyResource | HdMaterial::DirtyParams);
  *dirtyBits = HdChangeTracker::Clean;
  if (!atlas || !changed) return;
  HdRenderIndex &index = sceneDelegate->GetRenderIndex();
  HdAkariForgetMaterial(index, GetId());

  // The meshes bake a new material as they sync. One that takes the place of another at the same path finds the old
  // one's surface still there, and has to replace it like an edit does.
  const std::string key = GetId().GetString();
  const HdAkariAtlasCell held = atlas->FindCell(key);
  const bool isNew = !_baked && held.constantIndex < 0 && held.rectIndex < 0;
  _baked = true;
  if (isNew) return;

  float row[HdAkariTextureAtlas::kConstantTexels * 4] = {0.18f, 0.18f, 0.18f, 1.0f, 0.5f, 0.0f, 0.0f, 0.0f};
  const bool constant = atlas->GetConstants(key, row);
  if (!constant) atlas->GetBakedConstants(key, row);

  // What the network leaves unset is each mesh's to fill in, and never what the material that was here before had.
  const float unset = NAN;
  GfVec3f color(unset);
  float opacity = unset, roughness = unset, metallic = unset, opacityThreshold = 0.0f;
  HdAkariMaterialTextures textures;
  SdfPath resolved;
  HdAkariApplyMaterialId(sceneDelegate, GetId(), color, opacity, roughness, metallic, opacityThreshold, textures,
                         resolved);
  const bool whole = !std::isnan(color[0]) && !std::isnan(opacity) && !std::isnan(roughness) && !std::isnan(metallic);
  const bool untextured = textures.roughnessPath.empty() && textures.metallicPath.empty()
                       && textures.opacityPath.empty() && textures.colorPath.empty()
                       && textures.normalPath.empty() && textures.emissivePath.empty()
                       && !textures.sources.lobes.IsBrushed();

  // A material folded over each mesh's points has a cell per mesh, so its meshes sync again to bake fresh ones.
  const bool perMesh = HdAkariMaterialIsSpatial(index, GetId()) || !whole;
  bool moved = perMesh;
  if (constant && untextured && !perMesh) {
    // The meshes classify on these, so only a change of class needs them synced again.
    HdAkariMaterialTextures plain;
    plain.emissiveColor = GfVec3f(row[8], row[9], row[10]);
    const HdAkariSurface before = HdAkariClassifySurface(plain, GfVec3f(row[0], row[1], row[2]), row[3], row[6]);
    const HdAkariSurface now = HdAkariClassifySurface(textures, color, opacity, opacityThreshold);
    const bool sameClass = before.transparent == now.transparent && before.hidden == now.hidden
                        && before.shadowCutout == now.shadowCutout && before.emitter == now.emitter;
    atlas->UpdateConstantMaterial(key, color, opacity, roughness, metallic, opacityThreshold, textures.emissiveColor,
                                  textures.specular, textures.sources);
    if (sameClass) return;
  }
  else {
    // It bakes here, once for every mesh and subset that wears it. They only lay out their uvs again when it ends up
    // somewhere else, such as when it gets its first texture.
    atlas->ForgetCell(key);
    if (!perMesh) {
      const HdAkariAtlasCell now =
        atlas->GetOrBakeCell(key, textures.roughnessPath, roughness, textures.metallicPath, metallic,
                             textures.opacityPath, opacity, opacityThreshold, textures.colorPath, color,
                             textures.normalPath, textures.emissivePath, textures.emissiveColor, textures.sources,
                             textures.specular);
      moved = now.constantIndex != held.constantIndex || now.rectIndex != held.rectIndex
           || now.tileUSpan != held.tileUSpan || now.tileVSpan != held.tileVSpan;
    }
  }

  // Hydra's scene indices take dirty notices, not the legacy change tracker.
  SdfPathVector users;
  for (SdfPath const &id : HdAkariMaterialUsers(index, key)) {
    if (index.HasRprim(id)) users.push_back(id);
  }

  HdAkariMarkMaterialUsersDirty(users, moved);
}

PXR_NAMESPACE_CLOSE_SCOPE
