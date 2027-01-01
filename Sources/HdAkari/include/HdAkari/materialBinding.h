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
#ifndef HDAKARI_MATERIAL_BINDING_H
#define HDAKARI_MATERIAL_BINDING_H

#if __has_include(<pxr/pxrns.h>)
# include <pxr/pxrns.h>
# include <Gf/vec3f.h>
# include <Sdf/path.h>
# include <Tf/token.h>
# include <Vt/types.h>
#else
# include <pxr/pxr.h>
# include <pxr/base/gf/vec3f.h>
# include <pxr/usd/sdf/path.h>
# include <pxr/base/tf/token.h>
# include <pxr/base/vt/types.h>
#endif

#include "HdAkari/api.h"
#include "HdAkari/sceneData.h"
#include "HdAkari/textureAtlas.h"
#include "HdAkari/subdivision.h"

#include <string>
#include <vector>

PXR_NAMESPACE_OPEN_SCOPE

class HdRenderIndex;
class HdSceneDelegate;
class HdMeshUtil;
class HdMeshTopology;
struct HdAkariMeshData;

/// The resolved textures of one material for the channels that Akari samples.
struct HdAkariMaterialTextures
{
  std::string roughnessPath;
  std::string metallicPath;
  std::string opacityPath;
  std::string colorPath;
  std::string normalPath;
  std::string emissivePath;
  std::string ptexPath; // a ptex color map, drawn as each face's average color
  GfVec3f emissiveColor = GfVec3f(0.0f); // used when emissive isn't textured
  GfVec3f specular = GfVec3f(0.04f); // what the surface reflects facing the eye while it is not a metal
  HdAkariScalarSources sources;   // the r, g, b or a output each scalar texture is read through
  TfToken uvVarname = TfToken("st");
  GfVec2f uvScale = GfVec2f(1.0f); // how many times a tiled image repeats across the uvs
  bool hasAny = false;
};

/// Decides how a resolved material draws, the same way for full syncs and look only updates.
/// The cutout threshold that marks an opacity as presence, how much of a surface is there at all. A mesh pass draws that
/// share of its samples with everything they reflect, and none of them when it is zero, rather than turning it to glass.
/// It is the least that a byte of the atlas holds, so no real threshold is mistaken for it.
constexpr float kHdAkariPresence = 1.0f / 255.0f;

HdAkariSurface HdAkariClassifySurface(HdAkariMaterialTextures const &textures, GfVec3f const &color, float opacity,
                                      float opacityThreshold);

/// Whether the prim's bound material shades it as hair.
bool HdAkariIsHair(HdSceneDelegate *sceneDelegate, SdfPath const &id);

/// Reads the preview surface color, opacity, roughness and metallic from the prim's bound material.
void HdAkariApplyMaterial(HdSceneDelegate *sceneDelegate, SdfPath const &id,
                          GfVec3f &color, float &opacity,
                          float &roughness, float &metallic,
                          float &opacityThreshold,
                          HdAkariMaterialTextures &textures,
                          SdfPath &materialIdOut,
                          VtVec3fArray const *points = nullptr,
                          std::string *cellKey = nullptr);

/// Reads the preview surface inputs from a material and folds position masks over the mesh points.
void HdAkariApplyMaterialId(HdSceneDelegate *sceneDelegate, SdfPath const &materialId,
                            GfVec3f &color, float &opacity,
                            float &roughness, float &metallic,
                            float &opacityThreshold,
                            HdAkariMaterialTextures &textures,
                            SdfPath &materialIdOut,
                            VtVec3fArray const *points = nullptr,
                            std::string *cellKey = nullptr);

/// Drops a material's parsed inputs after its network changes. The scene, the material preview and the thumbnails each
/// have a render index, and a path in one says nothing about the same path in another.
void HdAkariForgetMaterial(HdRenderIndex const &index, SdfPath const &materialId);

/// Returns whether a material's masks read position, in which case each mesh bound to it bakes its own cell.
bool HdAkariMaterialIsSpatial(HdRenderIndex const &index, SdfPath const &materialId);

/// Returns the rprims whose triangles last took the material keyed `materialKey`.
std::vector<SdfPath> HdAkariMaterialUsers(HdRenderIndex const &index, std::string const &materialKey);

/// Expands a face varying primvar to one value per triangle corner, and keeps it as is when the mesh is already all
/// triangles.
bool HdAkariTriangulateFaceVarying(HdMeshUtil &meshUtil, VtVec2fArray const &values, VtVec2fArray &out);
bool HdAkariTriangulateFaceVarying(HdMeshUtil &meshUtil, VtVec3fArray const &values, VtVec3fArray &out);

/// Fetches the prim's raw UV primvar, remapped into its atlas cell. `wrapped` holds a UV per corner for a prim that has
/// no such primvar.
void HdAkariComputeAtlasUvs(HdSceneDelegate *sceneDelegate, SdfPath const &id, HdMeshUtil &meshUtil,
                            HdAkariMaterialTextures const &textures, HdAkariAtlasCell const &cell,
                            VtVec3iArray const &triangleIndices, VtVec2fArray &outUvs,
                            HdAkariRefinedPrimvars const *refined = nullptr, VtVec2fArray const &wrapped = {});

/// Returns whether the gprim's bound material reads its displayColor through a primvar reader.
bool HdAkariShowsDisplayColor(HdSceneDelegate *sceneDelegate, SdfPath const &id);

/// Resolves the prim's material into `data`, bakes its atlas cell and fills a UV per corner, honoring face subset
/// bindings.
void HdAkariSyncMaterial(HdSceneDelegate *sceneDelegate, SdfPath const &id,
                         HdAkariTextureAtlas *atlas, HdMeshUtil &meshUtil,
                         HdAkariMeshData &data,
                         HdMeshTopology const *topology = nullptr,
                         VtIntArray const *primitiveParams = nullptr,
                         HdAkariRefinedPrimvars const *refined = nullptr);

PXR_NAMESPACE_CLOSE_SCOPE

#endif // HDAKARI_MATERIAL_BINDING_H
