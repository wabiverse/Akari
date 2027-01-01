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
# include <Tf/hash.h>
# include <Tf/stringUtils.h>
# include <Hd/material.h>
# include <Hd/meshUtil.h>
# include <Hd/geomSubset.h>
# include <Hd/meshTopology.h>
# include <Hd/renderIndex.h>
# include <Hd/sceneDelegate.h>
# include <Hd/tokens.h>
# include <Hd/types.h>
# include <Sdf/assetPath.h>
# include <Gf/vec2f.h>
#else
# include <pxr/pxr.h>
# include <pxr/base/tf/staticTokens.h>
# include <pxr/base/tf/hash.h>
# include <pxr/base/tf/stringUtils.h>
# include <pxr/imaging/hd/material.h>
# include <pxr/imaging/hd/meshUtil.h>
# include <pxr/imaging/hd/geomSubset.h>
# include <pxr/imaging/hd/meshTopology.h>
# include <pxr/imaging/hd/renderIndex.h>
# include <pxr/imaging/hd/sceneDelegate.h>
# include <pxr/imaging/hd/tokens.h>
# include <pxr/imaging/hd/types.h>
# include <pxr/usd/sdf/assetPath.h>
# include <pxr/base/gf/vec2f.h>
#endif

#include "HdAkari/materialBinding.h"
#include "HdAkari/mtlxSurface.h"
#include "HdAkari/ptex.h"
#include "HdAkari/marschnerHair.h"
#include "HdAkari/pxrSurface.h"
#include "HdAkari/scene.h"
#include "HdAkari/textureAtlas.h"

#include <algorithm>
#include <cmath>
#include <limits>
#include <shared_mutex>
#include <mutex>
#include <unordered_map>
#include <unordered_set>
#include <vector>

PXR_NAMESPACE_OPEN_SCOPE

TF_DEFINE_PRIVATE_TOKENS(_tokens,
  (bumpNormal)
  (emitColor)
  (presence)
  (specular)
);

namespace {

/// Returns the node that feeds an input through a relationship, and which of its outputs feeds it.
HdMaterialNode const *
FindUpstreamNode(HdMaterialNetwork const &network, SdfPath const &nodePath, TfToken const &inputName,
                 TfToken *outputName = nullptr)
{
  for (HdMaterialRelationship const &rel : network.relationships) {
    if (rel.outputId != nodePath || rel.outputName != inputName) continue;
    for (HdMaterialNode const &node : network.nodes) {
      if (node.path == rel.inputId) {
        if (outputName) *outputName = rel.inputName;
        return &node;
      }
    }
  }

  return nullptr;
}

/// Returns an asset path parameter, like a texture's file input.
std::string
GetAssetPathParam(HdMaterialNode const &node, TfToken const &paramName)
{
  auto it = node.parameters.find(paramName);
  if (it == node.parameters.end() || !it->second.IsHolding<SdfAssetPath>()) return std::string();
  SdfAssetPath const &assetPath = it->second.UncheckedGet<SdfAssetPath>();
  std::string resolved = assetPath.GetResolvedPath();
  return !resolved.empty() ? resolved : assetPath.GetAssetPath();
}

/// Returns the resolved file of the texture that feeds `inputName` on the preview surface, if one does.
std::string
ResolveTextureConnection(HdMaterialNetwork const &network, HdMaterialNode const &previewSurfaceNode,
                         TfToken const &inputName, HdAkariMaterialTextures &textures,
                         int *sourceChannel = nullptr)
{
  static const TfToken kUsdUVTexture("UsdUVTexture");
  static const TfToken kPxrTexture("PxrTexture"), kPxrNormalMap("PxrNormalMap");
  static const TfToken kUsdPrimvarReader("UsdPrimvarReader_float2");
  static const TfToken kFile("file"), kFilename("filename");
  static const TfToken kSt("st");
  static const TfToken kVarname("varname");

  TfToken output;
  HdMaterialNode const *texNode = FindUpstreamNode(network, previewSurfaceNode.path, inputName, &output);
  if (!texNode) return std::string();
  const bool renderman = texNode->identifier == kPxrTexture || texNode->identifier == kPxrNormalMap;
  if (!renderman && texNode->identifier != kUsdUVTexture) return std::string();
  if (sourceChannel) {
    static const TfToken kG("g"), kB("b"), kA("a"), kResultG("resultG"), kResultB("resultB"), kResultA("resultA");
    *sourceChannel = output == kA || output == kResultA ? 3 : output == kB || output == kResultB ? 2
                   : output == kG || output == kResultG ? 1 : 0;
  }

  std::string path = GetAssetPathParam(*texNode, renderman ? kFilename : kFile);
  if (path.empty()) return std::string();

  HdMaterialNode const *uvNode = FindUpstreamNode(network, texNode->path, kSt);
  if (uvNode && uvNode->identifier == kUsdPrimvarReader) {
    auto varIt = uvNode->parameters.find(kVarname);

    // Authored readers carry a string, and generated ones like the draw mode cards carry a token.
    if (varIt != uvNode->parameters.end() && varIt->second.IsHolding<std::string>()) {
      textures.uvVarname = TfToken(varIt->second.UncheckedGet<std::string>());
    } else if (varIt != uvNode->parameters.end() && varIt->second.IsHolding<TfToken>()) {
      textures.uvVarname = varIt->second.UncheckedGet<TfToken>();
    }
  }

  textures.hasAny = true;
  return path;
}

/// Returns whether a node reads a primvar straight off the gprim, the way a painted displayColor is read.
bool
IsPrimvarReader(HdMaterialNode const &node)
{
  static const TfToken kPxrPrimvar("PxrPrimvar");
  return node.identifier == kPxrPrimvar || TfStringStartsWith(node.identifier.GetString(), "UsdPrimvarReader_float3");
}

/// Returns the color that an input takes, through a color correct that linearizes an sRGB pick or map, and records a
/// texture or Ptex source into `textures`.
GfVec3f
ResolveColor(HdMaterialNetwork const &network, HdMaterialNode const &node, TfToken const &input, GfVec3f fallback,
             HdAkariMaterialTextures &textures)
{
  static const TfToken kPxrColorCorrect("PxrColorCorrect"), kPxrPtexture("PxrPtexture");
  static const TfToken kInputRGB("inputRGB"), kGamma("gamma"), kFilename("filename");
  auto param = [](HdMaterialNode const &n, TfToken const &name, GfVec3f fallback) {
    auto it = n.parameters.find(name);
    return it != n.parameters.end() && it->second.IsHolding<GfVec3f>() ? it->second.UncheckedGet<GfVec3f>() : fallback;
  };

  GfVec3f color = param(node, input, fallback), gamma(1.0f);
  HdMaterialNode const *feeding = &node;
  TfToken feedingInput = input;
  HdMaterialNode const *upstream = FindUpstreamNode(network, node.path, input);
  if (upstream && upstream->identifier == kPxrColorCorrect) {
    color = param(*upstream, kInputRGB, color);
    gamma = param(*upstream, kGamma, gamma);
    feeding = upstream;
    feedingInput = kInputRGB;
    upstream = FindUpstreamNode(network, upstream->path, kInputRGB);
  }

  // A primvar reader hands the color over per vertex, so the surface itself stays white under it.
  if (upstream && IsPrimvarReader(*upstream)) return GfVec3f(1.0f);

  if (upstream && upstream->identifier == kPxrPtexture) {
    textures.ptexPath = GetAssetPathParam(*upstream, kFilename);
  } else {
    textures.colorPath = ResolveTextureConnection(network, *feeding, feedingInput, textures);
  }

  if (!textures.ptexPath.empty()) return HdAkariPtexAverageColor(textures.ptexPath);
  for (int k = 0; k < 3; ++k) color[k] = std::pow(std::max(color[k], 0.0f), 1.0f / std::max(gamma[k], 1e-5f));
  return color;
}

/// Finds the surface network of the material bound to a prim. Returns false when it has none.
bool SurfaceNetwork(HdSceneDelegate *sceneDelegate, SdfPath const &id, HdMaterialNetwork *network)
{
  const SdfPath materialId = sceneDelegate->GetMaterialId(id);
  if (materialId.IsEmpty()) return false;

  const VtValue resource = sceneDelegate->GetMaterialResource(materialId);
  if (!resource.IsHolding<HdMaterialNetworkMap>()) return false;

  HdMaterialNetworkMap const &networks = resource.UncheckedGet<HdMaterialNetworkMap>();
  const auto found = networks.map.find(HdMaterialTerminalTokens->surface);
  if (found == networks.map.end()) return false;

  *network = found->second;
  return true;
}

/// Whether anything in a network reads the prim's display color.
bool ReadsDisplayColor(HdMaterialNetwork const &network)
{
  static const TfToken kVarname("varname");
  for (HdMaterialNode const &node : network.nodes) {
    if (!IsPrimvarReader(node)) continue;
    auto it = node.parameters.find(kVarname);
    if (it == node.parameters.end()) continue;
    if (it->second.IsHolding<std::string>() && it->second.UncheckedGet<std::string>() == HdTokens->displayColor.GetString()) return true;
    if (it->second.IsHolding<TfToken>() && it->second.UncheckedGet<TfToken>() == HdTokens->displayColor) return true;
  }

  return false;
}

}  // namespace

/// Reads the preview surface's color, opacity, roughness and metallic from the prim's bound material.
void HdAkariApplyMaterial(HdSceneDelegate *sceneDelegate, SdfPath const &id,
                          GfVec3f &color, float &opacity,
                          float &roughness, float &metallic,
                          float &opacityThreshold,
                          HdAkariMaterialTextures &textures,
                          SdfPath &materialIdOut,
                          VtVec3fArray const *points,
                          std::string *cellKey)
{
  HdAkariApplyMaterialId(sceneDelegate, sceneDelegate->GetMaterialId(id), color, opacity, roughness, metallic,
                         opacityThreshold, textures, materialIdOut, points, cellKey);

  // The gprim's own display opacity dims the material, which is how the viewport ghosts a mesh while its cage is
  // edited.
  const VtValue display = sceneDelegate->Get(id, HdTokens->displayOpacity);
  if (display.IsHolding<VtFloatArray>()) {
    VtFloatArray const &values = display.UncheckedGet<VtFloatArray>();
    if (!values.empty()) opacity *= values[0];
  } else if (display.IsHolding<float>()) {
    opacity *= display.UncheckedGet<float>();
  }
}

namespace {

struct ParsedMaterial
{
  GfVec3f color;
  float opacity, roughness, metallic, opacityThreshold;
  HdAkariMaterialTextures textures;
  /// A mask in its graph reads position, so each mesh folds it over its own points.
  bool spatial = false;
};

/// A material by the render index it is in, since each viewport has one of its own with paths of its own.
using MaterialPlace = std::pair<HdRenderIndex const *, SdfPath>;

std::shared_mutex parsedMutex;
std::unordered_map<MaterialPlace, ParsedMaterial, TfHash> parsedMaterials;

/// Bumped each time a material changes. The cells folded per mesh are keyed by it, so none outlives an edit.
std::unordered_map<MaterialPlace, int, TfHash> spatialRevisions;

void ParseMaterial(HdSceneDelegate *sceneDelegate, SdfPath const &materialId,
                   GfVec3f &color, float &opacity,
                   float &roughness, float &metallic,
                   float &opacityThreshold,
                   HdAkariMaterialTextures &textures,
                   VtVec3fArray const *points = nullptr,
                   std::vector<float> *spatialMeans = nullptr)
{
  const VtValue matResource = sceneDelegate->GetMaterialResource(materialId);
  if (!matResource.IsHolding<HdMaterialNetworkMap>()) {
    return;
  }

  const HdMaterialNetworkMap &networkMap = matResource.UncheckedGet<HdMaterialNetworkMap>();
  auto netIt = networkMap.map.find(HdMaterialTerminalTokens->surface);
  if (netIt == networkMap.map.end()) {
    return;
  }

  const HdMaterialNetwork &network = netIt->second;

  // A MaterialX graph folds down to the same look that a preview surface gives, and no shader is generated for it.
  HdAkariSurfaceLook mtlx;
  auto displacementIt = networkMap.map.find(HdMaterialTerminalTokens->displacement);
  HdMaterialNetwork const *displacement = displacementIt == networkMap.map.end() ? nullptr : &displacementIt->second;
  if (HdAkariApproximateMtlxSurface(network, displacement, mtlx, textures, points, spatialMeans)) {
    color = mtlx.color;
    metallic = mtlx.metallic;
    roughness = mtlx.roughness;
    opacity = mtlx.opacity;
    opacityThreshold = mtlx.opacityThreshold;
    textures.emissiveColor = mtlx.emissive;
    textures.specular = mtlx.specular;
    return;
  }

  static const TfToken kUsdPreviewSurface("UsdPreviewSurface");
  static const TfToken kDiffuseColor("diffuseColor");
  static const TfToken kOpacity("opacity");
  static const TfToken kRoughness("roughness");
  static const TfToken kMetallic("metallic");
  static const TfToken kOpacityThreshold("opacityThreshold");
  static const TfToken kNormal("normal");
  static const TfToken kEmissiveColor("emissiveColor");
  static const TfToken kIor("ior");
  static const TfToken kUseSpecularWorkflow("useSpecularWorkflow");
  static const TfToken kSpecularColor("specularColor");

  static const TfToken kPxrSurface("PxrSurface");
  static const TfToken kSpecularFaceColor("specularFaceColor"), kSpecularRoughness("specularRoughness"),
    kPresence("presence"), kGlowColor("glowColor"), kBumpNormal("bumpNormal");
  for (HdMaterialNode const &node : network.nodes) {
    if (node.identifier != kPxrSurface) continue;
    HdAkariPxrSurface surface;
    for (auto const &[name, value] : node.parameters) HdAkariSetPxrSurfaceInput(surface, name, value);
    surface.diffuseColor = ResolveColor(network, node, kDiffuseColor, surface.diffuseColor, textures);
    bool isPaintedMetal = false;
    if (!node.parameters.count(kSpecularFaceColor)) {
      // what a map reflects tells whether it is a metal, which the black it would fall back to never is
      HdAkariMaterialTextures face;
      face.colorPath = ResolveTextureConnection(network, node, kSpecularFaceColor, face);
      if (!face.colorPath.empty()) {
        surface.specularFaceColor = HdAkariImageMeanColor(face.colorPath, surface.specularFaceColor);

        // A texel holds one color, so a surface that mostly reflects its map gives up what it scatters for it.
        const float reflected = surface.specularFaceColor.GetLength();
        isPaintedMetal = reflected > 0.4f && reflected > (surface.diffuseColor * surface.diffuseGain).GetLength();
      }
    }
    const HdAkariSurfaceLook look = HdAkariApproximatePxrSurface(surface);
    color = look.color;
    metallic = isPaintedMetal ? 1.0f : look.metallic;
    roughness = look.roughness;
    opacity = look.opacity;
    // glass keeps bending light while any of it is there, and a surface with no presence is gone whatever it is made of
    const float presence = std::clamp(surface.presence, 0.0f, 1.0f);
    // a glow is far brighter than what it covers, so it is laid over it instead of being scattered into dots
    const bool isBlended = surface.refractionGain > 0.0f || look.emissive != GfVec3f(0.0f);
    if (presence <= 0.0f || (presence < 1.0f && !isBlended)) opacityThreshold = kHdAkariPresence;
    textures.emissiveColor = look.emissive;
    textures.specular = look.specular;
    if (metallic >= 0.5f) {
      HdAkariMaterialTextures face = textures;
      face.colorPath = ResolveTextureConnection(network, node, kSpecularFaceColor, face);
      if (!face.colorPath.empty()) {
        textures = face;
        textures.ptexPath.clear();
      }
    } else if (!textures.colorPath.empty() && surface.diffuseGain != 1.0f && surface.refractionGain <= 0.0f) {
      // the map stands in for the color, so the gain goes into the map. on glass the map tints what shows through
      textures.sources.colorCorrect = true;
      textures.sources.colorGain = std::max(surface.diffuseGain, 0.0f);
    }

    // a coated surface draws with the coat roughness, and the base roughness rides along in the coat code
    textures.sources.lobes = look.lobes;
    // a highlight is drawn out along the uvs, so the mesh keeps them even when nothing else reads a picture
    if (look.lobes.IsBrushed()) textures.hasAny = true;
    textures.sources.glass = look.glass;
    if (look.coated) {
      if (std::max({look.fuzz[0], look.fuzz[1], look.fuzz[2]}) > 0.004f) {
        textures.sources.lobes.rows[HdAkariLobes::Fuzz] = GfVec4f(look.fuzz[0], look.fuzz[1], look.fuzz[2], look.fuzzSpread);
      }
      textures.sources.coatCode = HdAkariCoatCode(roughness, false);
      roughness = look.coatRoughness;
    } else {
      HdAkariSetFuzz(textures.sources, look.fuzz, look.fuzzSpread);
      textures.roughnessPath = ResolveTextureConnection(network, node, kSpecularRoughness, textures,
                                                        &textures.sources.roughness);
    }
    textures.opacityPath = ResolveTextureConnection(network, node, kPresence, textures, &textures.sources.opacity);
    if (!textures.opacityPath.empty()) {
      // RenderMan averages a presence map over many samples. A frame of a viewport has one, so the map cuts out instead,
      // where the look says to or halfway. Dithering it would make hair and leaves boil.
      auto cut = node.parameters.find(kOpacityThreshold);
      opacityThreshold = cut != node.parameters.end() && cut->second.IsHolding<float>() ? cut->second.UncheckedGet<float>() : 0.5f;
      opacityThreshold = std::max(opacityThreshold, kHdAkariPresence);
    }
    textures.emissivePath = ResolveTextureConnection(network, node, kGlowColor, textures);
    textures.normalPath = ResolveTextureConnection(network, node, kBumpNormal, textures);
    return;
  }

  static const TfToken kPxrMarschnerHair("PxrMarschnerHair"), kSpecularColorTT("specularColorTT"),
    kSpecularColorTRT("specularColorTRT");
  for (HdMaterialNode const &node : network.nodes) {
    if (node.identifier != kPxrMarschnerHair) continue;
    HdAkariMarschnerHair hair;
    for (auto const &[name, value] : node.parameters) HdAkariSetMarschnerHairInput(hair, name, value);

    // one map colors the hair all the way through, from whichever input it is wired into
    color = ResolveColor(network, node, kDiffuseColor, hair.diffuseColor, textures);
    for (TfToken const &name : {kSpecularColorTT, kSpecularColorTRT}) {
      if (textures.colorPath.empty()) textures.colorPath = ResolveTextureConnection(network, node, name, textures);
    }
    const HdAkariLobes::HairTint tint = !textures.colorPath.empty() ? HdAkariLobes::ColorMap
                                      : ReadsDisplayColor(network)  ? HdAkariLobes::DisplayColor
                                                                    : HdAkariLobes::OwnColor;
    if (tint != HdAkariLobes::OwnColor) {
      if (!node.parameters.count(kSpecularColorTT)) hair.specularColorTT = GfVec3f(1.0f);
      if (!node.parameters.count(kSpecularColorTRT)) hair.specularColorTRT = GfVec3f(1.0f);
    }

    metallic = 0.0f;
    roughness = 1.0f;
    opacity = 1.0f;
    textures.specular = GfVec3f(0.0f);
    textures.sources.lobes = HdAkariHairLobes(hair, tint);
    textures.hasAny = textures.sources.lobes.IsBrushed();
    textures.emissiveColor = hair.glowColor * std::max(hair.glowGain, 0.0f);
    if (hair.presence < 1.0f) {
      opacity = std::max(hair.presence, 0.0f);
      opacityThreshold = kHdAkariPresence;
    }

    textures.opacityPath = ResolveTextureConnection(network, node, kPresence, textures, &textures.sources.opacity);
    if (!textures.opacityPath.empty()) {
      auto cut = node.parameters.find(kOpacityThreshold);
      opacityThreshold = cut != node.parameters.end() && cut->second.IsHolding<float>() ? cut->second.UncheckedGet<float>() : 0.5f;
      opacityThreshold = std::max(opacityThreshold, kHdAkariPresence);
    }
    textures.normalPath = ResolveTextureConnection(network, node, kBumpNormal, textures);
    return;
  }

  static const TfToken kPxrDisneyBsdf("PxrDisneyBsdf"), kBaseColor("baseColor");
  for (HdMaterialNode const &node : network.nodes) {
    if (node.identifier != kPxrDisneyBsdf) continue;
    auto param = [](HdMaterialNode const &n, TfToken const &name, auto fallback) {
      auto it = n.parameters.find(name);
      return it != n.parameters.end() && it->second.IsHolding<decltype(fallback)>()
        ? it->second.UncheckedGet<decltype(fallback)>() : fallback;
    };

    color = ResolveColor(network, node, kBaseColor, param(node, kBaseColor, GfVec3f(0.18f)), textures);
    metallic = param(node, kMetallic, 0.0f);
    textures.metallicPath = ResolveTextureConnection(network, node, kMetallic, textures, &textures.sources.metallic);
    roughness = param(node, kRoughness, 0.25f);
    textures.roughnessPath = ResolveTextureConnection(network, node, kRoughness, textures, &textures.sources.roughness);
    opacity = param(node, _tokens->presence, 1.0f);
    textures.opacityPath = ResolveTextureConnection(network, node, _tokens->presence, textures, &textures.sources.opacity);
    if (!textures.opacityPath.empty()) opacityThreshold = param(node, kOpacityThreshold, 0.5f);
    textures.specular = GfVec3f(std::clamp(0.08f * param(node, _tokens->specular, 0.5f), 0.0f, 1.0f));
    textures.emissiveColor = param(node, _tokens->emitColor, GfVec3f(0.0f));
    textures.emissivePath = ResolveTextureConnection(network, node, _tokens->emitColor, textures);
    textures.normalPath = ResolveTextureConnection(network, node, _tokens->bumpNormal, textures);
    return;
  }

  static const TfToken kPxrMayaLambert("PxrMayaLambert"), kPxrMayaBlinn("PxrMayaBlinn");
  static const TfToken kColor("color"), kDiffuse("diffuse"), kTransparency("transparency"),
    kIncandescence("incandescence"), kEccentricity("eccentricity"), kNormalCamera("normalCamera");
  for (HdMaterialNode const &node : network.nodes) {
    const bool blinn = node.identifier == kPxrMayaBlinn;
    if (!blinn && node.identifier != kPxrMayaLambert) continue;
    auto param = [&](TfToken const &name, auto fallback) {
      auto it = node.parameters.find(name);
      return it != node.parameters.end() && it->second.IsHolding<decltype(fallback)>()
        ? it->second.UncheckedGet<decltype(fallback)>() : fallback;
    };

    color = param(kColor, GfVec3f(0.5f)) * param(kDiffuse, 0.8f);
    textures.colorPath = ResolveTextureConnection(network, node, kColor, textures);
    const GfVec3f transparency = param(kTransparency, GfVec3f(0.0f));
    const float clarity = std::clamp((transparency[0] + transparency[1] + transparency[2]) / 3.0f, 0.0f, 1.0f);
    opacity = 1.0f - clarity;

    // An authored transparency tints the light passing through, so clear surfaces take its hue over their diffuse
    // color.
    if (clarity > 0.0f && textures.colorPath.empty()) {
      const float peak = std::max({transparency[0], transparency[1], transparency[2], 1e-6f});
      const GfVec3f tint = transparency / peak;
      color = color * (1.0f - clarity) + tint * clarity;
    }
    roughness = blinn ? std::sqrt(std::clamp(param(kEccentricity, 0.3f), 0.0f, 1.0f)) : 1.0f;
    metallic = 0.0f;
    textures.emissiveColor = param(kIncandescence, GfVec3f(0.0f));
    textures.emissivePath = ResolveTextureConnection(network, node, kIncandescence, textures);
    textures.normalPath = ResolveTextureConnection(network, node, kNormalCamera, textures);
    return;
  }

  bool foundPreviewSurface = false;
  for (HdMaterialNode const &node : network.nodes) {
    if (node.identifier != kUsdPreviewSurface) continue;
    foundPreviewSurface = true;

    auto colorIt = node.parameters.find(kDiffuseColor);
    if (colorIt != node.parameters.end() && colorIt->second.IsHolding<GfVec3f>()) {
      color = colorIt->second.UncheckedGet<GfVec3f>();
    } else {
      textures.colorPath = ResolveTextureConnection(network, node, kDiffuseColor, textures);
      HdMaterialNode const *texNode = textures.colorPath.empty()
        ? FindUpstreamNode(network, node.path, kDiffuseColor, nullptr) : nullptr;

      // A primvar reader hands the color over per vertex, so the surface itself stays white under it.
      if (texNode && IsPrimvarReader(*texNode)) color = GfVec3f(1.0f);
      if (texNode && TfStringContains(texNode->identifier.GetString(), "Ptex")) {
        static const TfToken kFile("file"), kFilename("filename");
        textures.ptexPath = GetAssetPathParam(*texNode, kFile);
        if (textures.ptexPath.empty()) textures.ptexPath = GetAssetPathParam(*texNode, kFilename);
        if (!textures.ptexPath.empty()) color = HdAkariPtexAverageColor(textures.ptexPath);
      }
    }

    auto opacityIt = node.parameters.find(kOpacity);
    if (opacityIt != node.parameters.end() && opacityIt->second.IsHolding<float>()) {
      opacity = opacityIt->second.UncheckedGet<float>();
    } else {
      textures.opacityPath = ResolveTextureConnection(network, node, kOpacity, textures, &textures.sources.opacity);
    }

    auto threshIt = node.parameters.find(kOpacityThreshold);
    if (threshIt != node.parameters.end() && threshIt->second.IsHolding<float>()) {
      opacityThreshold = threshIt->second.UncheckedGet<float>();
    }

    auto roughnessIt = node.parameters.find(kRoughness);
    if (roughnessIt != node.parameters.end() && roughnessIt->second.IsHolding<float>()) {
      roughness = roughnessIt->second.UncheckedGet<float>();
    } else {
      textures.roughnessPath = ResolveTextureConnection(network, node, kRoughness, textures, &textures.sources.roughness);
    }

    auto metallicIt = node.parameters.find(kMetallic);
    if (metallicIt != node.parameters.end() && metallicIt->second.IsHolding<float>()) {
      metallic = metallicIt->second.UncheckedGet<float>();
    } else {
      textures.metallicPath = ResolveTextureConnection(network, node, kMetallic, textures, &textures.sources.metallic);
    }

    // The index of refraction sets what the surface reflects facing the eye, and 1.5 gives the usual four percent.
    float ior = 1.5f;
    auto iorIt = node.parameters.find(kIor);
    if (iorIt != node.parameters.end() && iorIt->second.IsHolding<float>()) {
      ior = std::max(iorIt->second.UncheckedGet<float>(), 1.0f);
    }
    const float facing = (ior - 1.0f) / (ior + 1.0f);
    textures.specular = GfVec3f(std::clamp(facing * facing, 0.0f, 1.0f));

    // The specular workflow names that reflectance outright and leaves metallic unused.
    bool specularWorkflow = false;
    auto workflowIt = node.parameters.find(kUseSpecularWorkflow);
    if (workflowIt != node.parameters.end()) {
      if (workflowIt->second.IsHolding<int>()) specularWorkflow = workflowIt->second.UncheckedGet<int>() != 0;
      else if (workflowIt->second.IsHolding<bool>()) specularWorkflow = workflowIt->second.UncheckedGet<bool>();
    }
    if (specularWorkflow) {
      metallic = 0.0f;
      textures.metallicPath.clear();
      auto specIt = node.parameters.find(kSpecularColor);
      if (specIt != node.parameters.end() && specIt->second.IsHolding<GfVec3f>()) {
        const GfVec3f tint = specIt->second.UncheckedGet<GfVec3f>();
        textures.specular = GfVec3f(std::clamp(tint[0], 0.0f, 1.0f),
                                    std::clamp(tint[1], 0.0f, 1.0f),
                                    std::clamp(tint[2], 0.0f, 1.0f));
      }
    }

    auto emissiveIt = node.parameters.find(kEmissiveColor);
    if (emissiveIt != node.parameters.end() && emissiveIt->second.IsHolding<GfVec3f>()) {
      textures.emissiveColor = emissiveIt->second.UncheckedGet<GfVec3f>();
    } else {
      textures.emissivePath = ResolveTextureConnection(network, node, kEmissiveColor, textures);
    }

    textures.normalPath = ResolveTextureConnection(network, node, kNormal, textures);
    break;
  }
}

}  // namespace

void HdAkariApplyMaterialId(HdSceneDelegate *sceneDelegate, SdfPath const &materialId,
                            GfVec3f &color, float &opacity,
                            float &roughness, float &metallic,
                            float &opacityThreshold,
                            HdAkariMaterialTextures &textures,
                            SdfPath &materialIdOut,
                            VtVec3fArray const *points,
                            std::string *cellKey)
{
  if (materialId.IsEmpty()) {
    return;
  }

  materialIdOut = materialId;
  if (cellKey) *cellKey = materialId.GetString();

  const MaterialPlace place(&sceneDelegate->GetRenderIndex(), materialId);
  ParsedMaterial parsed;
  bool found = false;
  int revision = 0;
  {
    std::shared_lock<std::shared_mutex> lock(parsedMutex);
    const auto it = parsedMaterials.find(place);
    if (it != parsedMaterials.end()) {
      parsed = it->second;
      found = true;
    }
    const auto rev = spatialRevisions.find(place);
    if (rev != spatialRevisions.end()) revision = rev->second;
  }

  const float unset = NAN;
  if (!found) {
    parsed = {GfVec3f(unset), unset, unset, unset, unset, {}};
    std::vector<float> means;
    ParseMaterial(sceneDelegate, materialId, parsed.color, parsed.opacity, parsed.roughness, parsed.metallic,
                  parsed.opacityThreshold, parsed.textures, nullptr, &means);
    parsed.spatial = !means.empty();
    std::unique_lock<std::shared_mutex> lock(parsedMutex);
    parsedMaterials.emplace(place, parsed);
  }

  // A mask that reads position folds over this mesh's own points, and meshes that are covered alike share a cell.
  if (parsed.spatial && points && !points->empty()) {
    ParsedMaterial own = {GfVec3f(unset), unset, unset, unset, unset, {}, true};
    std::vector<float> means;
    ParseMaterial(sceneDelegate, materialId, own.color, own.opacity, own.roughness, own.metallic, own.opacityThreshold,
                  own.textures, points, &means);
    parsed = own;
    if (cellKey) {
      *cellKey += "#" + std::to_string(revision);
      for (float mean : means) *cellKey += "," + std::to_string(int(std::lround(mean * 8.0f)));
    }
  }

  if (!std::isnan(parsed.color[0])) color = parsed.color;
  if (!std::isnan(parsed.opacity)) opacity = parsed.opacity;
  if (!std::isnan(parsed.roughness)) roughness = parsed.roughness;
  if (!std::isnan(parsed.metallic)) metallic = parsed.metallic;
  if (!std::isnan(parsed.opacityThreshold)) opacityThreshold = parsed.opacityThreshold;
  textures = parsed.textures;
}

void HdAkariForgetMaterial(HdRenderIndex const &index, SdfPath const &materialId)
{
  const MaterialPlace place(&index, materialId);
  std::unique_lock<std::shared_mutex> lock(parsedMutex);
  parsedMaterials.erase(place);
  ++spatialRevisions[place];
}

bool HdAkariMaterialIsSpatial(HdRenderIndex const &index, SdfPath const &materialId)
{
  std::shared_lock<std::shared_mutex> lock(parsedMutex);
  const auto it = parsedMaterials.find(MaterialPlace(&index, materialId));
  return it != parsedMaterials.end() && it->second.spatial;
}

namespace {

std::mutex usersMutex;
std::unordered_map<std::pair<HdRenderIndex const *, std::string>, std::unordered_set<SdfPath, SdfPath::Hash>, TfHash>
  materialUsers;

void noteUser(HdRenderIndex const &index, std::string const &materialKey, SdfPath const &id)
{
  std::lock_guard<std::mutex> lock(usersMutex);
  materialUsers[{&index, materialKey}].insert(id);
}

} // namespace

std::vector<SdfPath> HdAkariMaterialUsers(HdRenderIndex const &index, std::string const &materialKey)
{
  std::lock_guard<std::mutex> lock(usersMutex);
  auto it = materialUsers.find({&index, materialKey});
  return it == materialUsers.end() ? std::vector<SdfPath>() : std::vector<SdfPath>(it->second.begin(), it->second.end());
}

namespace {

template <typename Array>
bool TriangulateFaceVarying(HdMeshUtil &meshUtil, Array const &values, HdType type, Array &out)
{
  VtValue triangulated;
  const HdMeshComputationResult result =
    meshUtil.ComputeTriangulatedFaceVaryingPrimvar(values.cdata(), int(values.size()), type, &triangulated);

  // A mesh made only of triangles already has its values one per corner, so Hydra hands nothing back.
  if (result == HdMeshComputationResult::Unchanged) {
    out = values;
    return true;
  }

  if (result != HdMeshComputationResult::Success || !triangulated.IsHolding<Array>()) return false;
  out = triangulated.UncheckedGet<Array>();
  return true;
}

} // namespace

bool HdAkariTriangulateFaceVarying(HdMeshUtil &meshUtil, VtVec2fArray const &values, VtVec2fArray &out)
{
  return TriangulateFaceVarying(meshUtil, values, HdTypeFloatVec2, out);
}

bool HdAkariTriangulateFaceVarying(HdMeshUtil &meshUtil, VtVec3fArray const &values, VtVec3fArray &out)
{
  return TriangulateFaceVarying(meshUtil, values, HdTypeFloatVec3, out);
}

/// Wraps UVs around the spine of a round shape as RenderMan's quadrics do, with u going around and v going up. Every
/// triangle gets corners of its own, so none stretches back over the seam.
static VtVec2fArray HdAkariWrapUvs(VtVec3fArray const &points, VtVec3iArray const &triangles, GfVec3f const &spine,
                                   bool isBall)
{
  // the axis is one of the three, and the other two follow it around in order
  const int up = spine[0] > 0.5f ? 0 : spine[1] > 0.5f ? 1 : 2;
  const int right = (up + 1) % 3, front = (up + 2) % 3;

  float low = std::numeric_limits<float>::max(), high = std::numeric_limits<float>::lowest();
  for (GfVec3f const &point : points) {
    low = std::min(low, point[up]);
    high = std::max(high, point[up]);
  }
  const float height = std::max(high - low, 1e-6f);

  VtVec2fArray uvs(triangles.size() * 3);
  GfVec2f *out = uvs.data();
  for (GfVec3i const &triangle : triangles) {
    float around[3], first = 0.0f;
    bool isPole[3], found = false;
    for (int c = 0; c < 3; ++c) {
      GfVec3f const &point = points[triangle[c]];
      isPole[c] = std::hypot(point[right], point[front]) < 1e-5f * height;
      around[c] = std::atan2(point[front], point[right]) / (2.0f * float(M_PI));
      if (isPole[c]) continue;
      if (!found) first = around[c];
      found = true;
      around[c] -= std::round(around[c] - first);
    }

    // a pole lies on every meridian, so it takes the middle of the ones that its triangle spans
    float sum = 0.0f;
    int count = 0;
    for (int c = 0; c < 3; ++c) {
      if (isPole[c]) continue;
      sum += around[c];
      ++count;
    }
    for (int c = 0; c < 3; ++c) {
      const float u = isPole[c] && count > 0 ? sum / float(count) : around[c];
      const float climbed = (points[triangle[c]][up] - low) / height;
      *out++ = GfVec2f(u, isBall ? std::acos(std::clamp(1.0f - 2.0f * climbed, -1.0f, 1.0f)) / float(M_PI) : climbed);
    }
  }
  return uvs;
}

/// Fetches the prim's raw UV primvar, remapped into its atlas cell.
void HdAkariComputeAtlasUvs(HdSceneDelegate *sceneDelegate, SdfPath const &id, HdMeshUtil &meshUtil,
                            HdAkariMaterialTextures const &textures, HdAkariAtlasCell const &cell,
                            VtVec3iArray const &triangleIndices, VtVec2fArray &outUvs,
                            HdAkariRefinedPrimvars const *refined, VtVec2fArray const &wrapped)
{
  const size_t cornerCount = triangleIndices.size() * 3;

  // A constant material only needs one UV, and the renderer repeats it over the corners.
  if (cell.constantIndex >= 0) {
    const float row = -float(cell.constantIndex + 1);
    outUvs.assign(cornerCount == 0 ? 0 : 1, GfVec2f(row, row));
    return;
  }

  // An atlas UV drawn as it is sits in the step of row zero, half a unit in like every packed UV.
  const float inset = 0.5f;
  outUvs.assign(cornerCount == 0 ? 0 : 1,
                GfVec2f((cell.u0 + cell.u1) * 0.5f + inset, (cell.v0 + cell.v1) * 0.5f + inset));
  if (!textures.hasAny) return;

  // The cell's rect row plus one, split into the whole steps that the shaders read it back from.
  const int packedRow = cell.rectIndex + 1;
  const bool packs = cell.rectIndex >= 0 && packedRow < kAtlasUvRows * kAtlasUvRows;
  const GfVec2f stepBase(float((packs ? packedRow : 0) / kAtlasUvRows * kAtlasUvStep),
                         float((packs ? packedRow : 0) % kAtlasUvRows * kAtlasUvStep));

  // A mesh without UVs reads the middle of its cell through the row too, so it holds when the atlas grows.
  if (packs && !outUvs.empty()) outUvs[0] = stepBase + GfVec2f(inset + 0.5f, inset + 0.5f);

  auto findInterpolation = [&](TfToken const &varname, HdInterpolation &out) -> bool {
    for (int i = 0; i < HdInterpolationCount; ++i) {
      for (HdPrimvarDescriptor const &pv : sceneDelegate->GetPrimvarDescriptors(id, HdInterpolation(i))) {
        if (pv.name == varname) {
          out = HdInterpolation(i);
          return true;
        }
      }
    }

    return false;
  };

  // Remaps a UV per triangle corner into the atlas cell.
  auto layOut = [&](VtVec2fArray const &rawUvs) {
    outUvs.resize(cornerCount);

    // UDIM materials clamp.
    const bool isUdim = cell.tileUSpan > 1.0f || cell.tileVSpan > 1.0f;
    for (size_t t = 0; t < triangleIndices.size(); ++t) {
      GfVec2f local[3];
      for (int c = 0; c < 3; ++c) {
        const GfVec2f uv(rawUvs[t * 3 + c][0] * textures.uvScale[0], rawUvs[t * 3 + c][1] * textures.uvScale[1]);
        local[c] = GfVec2f((uv[0] - cell.tileU0) / std::max(cell.tileUSpan, 1e-6f),
                           (uv[1] - cell.tileV0) / std::max(cell.tileVSpan, 1e-6f));
      }

      // Shift the whole triangle by the tile that its middle lies in, so corners near a tile edge stay together.
      for (int a = 0; a < 2 && !isUdim; ++a) {
        const float shift = std::floor((local[0][a] + local[1][a] + local[2][a]) / 3.0f);
        for (int c = 0; c < 3; ++c) local[c][a] -= shift;
      }

      // A packed triangle keeps its corners unclamped, and the shaders repeat the texture per pixel across a seam.
      if (packs) {
        for (int a = 0; a < 2; ++a) {
          // UDIM maps clamp to their tiles, and a repeating map moves up whole tiles so its lowest corner is at or
          // above zero.
          float low = 0.0f;
          if (isUdim) {
            for (int c = 0; c < 3; ++c) local[c][a] = std::clamp(local[c][a], 0.0f, 1.0f);
          } else {
            low = std::floor(std::min({local[0][a], local[1][a], local[2][a]}));
          }
          for (int c = 0; c < 3; ++c) {
            const float place = std::clamp(local[c][a] - low, 0.0f, kAtlasUvReach);
            outUvs[t * 3 + c][a] = stepBase[a] + inset + place;
          }
        }
        continue;
      }

      for (int c = 0; c < 3; ++c) {
        const float u = std::clamp(local[c][0], 0.0f, 1.0f), v = std::clamp(local[c][1], 0.0f, 1.0f);
        outUvs[t * 3 + c] = GfVec2f(cell.u0 + u * (cell.u1 - cell.u0) + inset, cell.v0 + v * (cell.v1 - cell.v0) + inset);
      }
    }
  };

  // Looks up one UV primvar, expands it to a UV per triangle corner, and remaps it into the atlas cell.
  auto tryVarname = [&](TfToken const &varname) -> bool {
    HdInterpolation interp;
    if (!findInterpolation(varname, interp)) return false;

    VtIntArray uvIndices;
    VtValue uvVal;
    if (refined) {
      if (!refined->Get(sceneDelegate, id, varname, interp, &uvVal)) return false;
    } else {
      uvVal = sceneDelegate->GetIndexedPrimvar(id, varname, &uvIndices);
    }
    if (!uvVal.IsHolding<VtVec2fArray>()) return false;
    VtVec2fArray const &uvValues = uvVal.UncheckedGet<VtVec2fArray>();
    if (uvValues.empty()) return false;

    VtVec2fArray flatUv;
    if (!uvIndices.empty()) {
      flatUv.resize(uvIndices.size());
      for (size_t i = 0; i < uvIndices.size(); ++i) {
        int idx = uvIndices[i];
        flatUv[i] = (idx >= 0 && size_t(idx) < uvValues.size()) ? uvValues[idx] : GfVec2f(0.0f, 0.0f);
      }
    } else {
      flatUv = uvValues;
    }

    if (flatUv.empty()) return false;

    VtVec2fArray rawUvs;
    if (interp == HdInterpolationVertex || interp == HdInterpolationVarying) {
      rawUvs.resize(cornerCount);
      for (size_t t = 0; t < triangleIndices.size(); ++t) {
        for (int c = 0; c < 3; ++c) {
          int idx = triangleIndices[t][c];
          rawUvs[t * 3 + c] = (idx >= 0 && size_t(idx) < flatUv.size()) ? flatUv[idx] : GfVec2f(0.0f, 0.0f);
        }
      }
    } else if (interp == HdInterpolationFaceVarying) {
      if (!HdAkariTriangulateFaceVarying(meshUtil, flatUv, rawUvs)) return false;
    } else {
      return false;
    }

    if (rawUvs.size() != cornerCount) return false;

    layOut(rawUvs);
    return true;
  };

  // Try the material's UV name first, then the st primvar.
  static const TfToken kSt("st");
  if (tryVarname(textures.uvVarname)) {
    return;
  }

  if (textures.uvVarname != kSt && tryVarname(kSt)) {
    return;
  }

  if (cornerCount > 0 && wrapped.size() == cornerCount) layOut(wrapped);
}

/// Returns whether a material can cut holes in a mesh's shadow.
static bool HdAkariShadowCutout(HdAkariMaterialTextures const &textures, float opacity, float opacityThreshold)
{
  return !textures.opacityPath.empty() || !textures.ptexPath.empty() || opacityThreshold > 0.0f || opacity < 0.98f;
}

HdAkariSurface HdAkariClassifySurface(HdAkariMaterialTextures const &textures, GfVec3f const &color, float opacity,
                                      float opacityThreshold)
{
  const bool constantOpacity = textures.opacityPath.empty();
  const GfVec3f &e = textures.emissiveColor;
  HdAkariSurface surface;
  surface.transparent = opacityThreshold <= 0.0f && constantOpacity && opacity < 0.98f;
  surface.hidden = opacityThreshold > 0.0f && constantOpacity && textures.ptexPath.empty() && opacity < opacityThreshold;
  surface.shadowCutout = HdAkariShadowCutout(textures, opacity, opacityThreshold);

  // A black glowing surface, or a glowing shell you see through like a blade's sheath, is light that casts no shadow.
  const bool glowing = !textures.emissivePath.empty() || std::max({e[0], e[1], e[2]}) > 0.5f;
  const bool black = textures.colorPath.empty() && std::max({color[0], color[1], color[2]}) < 0.02f;

  // So is a surface that gives out far more than it reflects, or a blade's core would shut its own lights inside it.
  const float glow = std::max({e[0], e[1], e[2]});
  const float albedo = std::max({color[0], color[1], color[2]});
  const bool outshines = textures.colorPath.empty() && textures.emissivePath.empty()
                      && glow > 1.0f && glow > 8.0f * albedo;
  surface.emitter = glowing && (black || surface.transparent || outshines);

  // An emitter that glows one constant color lights the scene with it.
  if (surface.emitter && textures.emissivePath.empty()) surface.emission = e;
  return surface;
}

bool HdAkariShowsDisplayColor(HdSceneDelegate *sceneDelegate, SdfPath const &id)
{
  HdMaterialNetwork network;
  return SurfaceNetwork(sceneDelegate, id, &network) && ReadsDisplayColor(network);
}

bool HdAkariIsHair(HdSceneDelegate *sceneDelegate, SdfPath const &id)
{
  HdMaterialNetwork network;
  if (!SurfaceNetwork(sceneDelegate, id, &network)) return false;

  static const TfToken kHair("PxrMarschnerHair");
  return std::any_of(network.nodes.begin(), network.nodes.end(),
                     [](HdMaterialNode const &node) { return node.identifier == kHair; });
}

void HdAkariSyncMaterial(HdSceneDelegate *sceneDelegate, SdfPath const &id,
                         HdAkariTextureAtlas *atlas, HdMeshUtil &meshUtil,
                         HdAkariMeshData &data,
                         HdMeshTopology const *topology,
                         VtIntArray const *primitiveParams,
                         HdAkariRefinedPrimvars const *refined)
{
  HdAkariMaterialTextures textures;
  SdfPath materialId;
  float opacityThreshold = 0.0f;
  std::string ownKey;
  HdAkariApplyMaterial(sceneDelegate, id, data.displayColor, data.opacity,
                       data.roughness, data.metallic, opacityThreshold, textures, materialId, &data.points, &ownKey);
  const HdAkariSurface surface = HdAkariClassifySurface(textures, data.displayColor, data.opacity, opacityThreshold);
  data.transparent = surface.transparent;
  data.unbound = materialId.IsEmpty();
  data.shadowCutout = surface.shadowCutout;
  data.emitter = surface.emitter;
  data.emission = surface.emission;
  if (surface.hidden) data.visible = false;

  // Bake or look up this material's shared atlas cell.
  if (atlas) {
    const std::string cellKey = materialId.IsEmpty() ? id.GetString() : ownKey;
    noteUser(sceneDelegate->GetRenderIndex(), materialId.IsEmpty() ? id.GetString() : materialId.GetString(), id);
    HdAkariAtlasCell cell = atlas->GetOrBakeCell(cellKey,
                                                 textures.roughnessPath, data.roughness,
                                                 textures.metallicPath, data.metallic,
                                                 textures.opacityPath, data.opacity,
                                                 opacityThreshold,
                                                 textures.colorPath, data.displayColor,
                                                 textures.normalPath,
                                                 textures.emissivePath, textures.emissiveColor, textures.sources,
                                                 textures.specular);
    VtVec2fArray wrapped;
    if (textures.hasAny && data.spine != GfVec3f(0.0f)) {
      wrapped = HdAkariWrapUvs(data.points, data.triangleIndices, data.spine, data.isBall);
    }
    HdAkariComputeAtlasUvs(sceneDelegate, id, meshUtil, textures, cell,
                           data.triangleIndices, data.uvs, refined, wrapped);
  }

  if (!atlas || !topology || !primitiveParams) return;

  // Each triangle's Ptex face, which its streamed tiles key on.
  if (!textures.ptexPath.empty() && primitiveParams->size() == data.triangleIndices.size()) {
    VtIntArray faceRes = HdAkariPtexFaceRes(textures.ptexPath);
    VtIntArray const &counts = topology->GetFaceVertexCounts();
    VtIntArray const &indices = topology->GetFaceVertexIndices();
    if (HdAkariPtexMapId(textures.ptexPath) >= 0 && faceRes.size() == counts.size()) {
      std::vector<int> starts(counts.size() + 1, 0);
      for (size_t f = 0; f < counts.size(); ++f) starts[f + 1] = starts[f] + counts[f];

      // The face goes in the low bits, with each corner's place on it in two bits apiece above.
      VtIntArray triangleFaces(primitiveParams->size());
      for (size_t t = 0; t < primitiveParams->size(); ++t) {
        const int face = HdMeshUtil::DecodeFaceIndexFromCoarseFaceParam((*primitiveParams)[t]);
        int code = 0;
        for (int c = 0; c < 3 && face >= 0 && size_t(face) < counts.size(); ++c) {
          for (int k = 0; k < std::min(counts[face], 4); ++k) {
            const size_t at = size_t(starts[face] + k);
            if (at < indices.size() && indices[at] == data.triangleIndices.cdata()[t][c]) { code |= k << (c * 2); break; }
          }
        }

        triangleFaces[t] = face | (code << 24);
      }

      data.triangleFaces = std::move(triangleFaces);
      data.faceRes = std::move(faceRes);
      data.ptexMap = HdAkariPtexMapId(textures.ptexPath);
      if (data.ptexMap >= 0) {
        atlas->SetConstantsPtexMap(materialId.IsEmpty() ? id.GetString() : materialId.GetString(), data.ptexMap);
      }
    }
  }

  // For material bound face subsets, their triangles take their own material's cell or constants row.
  HdGeomSubsets const &subsets = topology->GetGeomSubsets();
  const size_t cornerCount = data.triangleIndices.size() * 3;
  if (subsets.empty() || primitiveParams->size() != data.triangleIndices.size() || cornerCount == 0) {
    return;
  }

  std::vector<int> faceSubset(size_t(topology->GetNumFaces()), -1);
  bool bound = false;
  for (size_t s = 0; s < subsets.size(); ++s) {
    if (subsets[s].type != HdGeomSubset::TypeFaceSet || subsets[s].materialId.IsEmpty()) continue;
    for (int face : subsets[s].indices) {
      if (face >= 0 && size_t(face) < faceSubset.size()) { faceSubset[size_t(face)] = int(s); bound = true; }
    }
  }

  // A constant mesh material spreads its one UV over every corner, so the subsets can take theirs.
  if (!bound) return;
  if (data.uvs.size() == 1) data.uvs = VtVec2fArray(cornerCount, data.uvs[0]);
  if (data.uvs.size() != cornerCount) return;

  std::unordered_map<SdfPath, VtVec2fArray, SdfPath::Hash> subsetUvs;
  for (size_t t = 0; t < data.triangleIndices.size(); ++t) {
    const int face = HdMeshUtil::DecodeFaceIndexFromCoarseFaceParam((*primitiveParams)[t]);
    if (face < 0 || size_t(face) >= faceSubset.size() || faceSubset[size_t(face)] < 0) continue;
    SdfPath const &materialId = subsets[size_t(faceSubset[size_t(face)])].materialId;
    auto it = subsetUvs.find(materialId);
    if (it == subsetUvs.end()) {
      GfVec3f color = data.displayColor;
      float opacity = 1.0f, roughness = 0.5f, metallic = 0.0f, opacityThreshold = 0.0f;
      HdAkariMaterialTextures textures;
      SdfPath resolved;
      HdAkariApplyMaterialId(sceneDelegate, materialId, color, opacity, roughness, metallic,
                             opacityThreshold, textures, resolved);

      // A subset with its own material makes the mesh more than its display color.
      if (!resolved.IsEmpty()) data.unbound = false;

      // If any subset's material cuts holes, the whole mesh keeps the alpha test.
      data.shadowCutout = data.shadowCutout || HdAkariShadowCutout(textures, opacity, opacityThreshold);
      noteUser(sceneDelegate->GetRenderIndex(), materialId.GetString(), id);
      HdAkariAtlasCell cell = atlas->GetOrBakeCell(materialId.GetString(),
                                                   textures.roughnessPath, roughness,
                                                   textures.metallicPath, metallic,
                                                   textures.opacityPath, opacity,
                                                   opacityThreshold,
                                                   textures.colorPath, color,
                                                   textures.normalPath,
                                                   textures.emissivePath, textures.emissiveColor, textures.sources,
                                                   textures.specular);
      VtVec2fArray uvs;
      HdAkariComputeAtlasUvs(sceneDelegate, id, meshUtil, textures, cell, data.triangleIndices, uvs, refined);
      it = subsetUvs.emplace(materialId, std::move(uvs)).first;
    }

    VtVec2fArray const &uvs = it->second;
    if (uvs.size() == 1) {
      for (size_t c = 0; c < 3; ++c) data.uvs[t * 3 + c] = uvs[0];
      continue;
    }

    if (uvs.size() != cornerCount) continue;
    for (size_t c = 0; c < 3; ++c) data.uvs[t * 3 + c] = uvs[t * 3 + c];
  }

}

PXR_NAMESPACE_CLOSE_SCOPE
