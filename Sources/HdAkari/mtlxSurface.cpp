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
# include <Tf/stringUtils.h>
# include <Gf/vec2f.h>
# include <Gf/vec4f.h>
# include <Sdf/assetPath.h>
#else
# include <pxr/pxr.h>
# include <pxr/base/tf/stringUtils.h>
# include <pxr/base/gf/vec2f.h>
# include <pxr/base/gf/vec4f.h>
# include <pxr/usd/sdf/assetPath.h>
#endif

#include "HdAkari/mtlxPattern.h"
#include "HdAkari/mtlxSurface.h"

#include <algorithm>
#include <cmath>
#include <limits>
#include <string>
#include <vector>

PXR_NAMESPACE_OPEN_SCOPE

namespace {

constexpr float eps = 1e-6f;
constexpr int maxDepth = 32;

float Saturate(float x) { return std::clamp(x, 0.0f, 1.0f); }
GfVec3f Saturate(GfVec3f const &c) { return GfVec3f(Saturate(c[0]), Saturate(c[1]), Saturate(c[2])); }
float Brightness(GfVec3f const &c) { return (c[0] + c[1] + c[2]) / 3.0f; }
GfVec3f Mul(GfVec3f const &a, GfVec3f const &b) { return GfVec3f(a[0] * b[0], a[1] * b[1], a[2] * b[2]); }
GfVec3f Mix(GfVec3f const &a, GfVec3f const &b, float t) { return a * (1.0f - t) + b * t; }

/// Returns how much a dielectric of index `ior` reflects facing the eye.
float DielectricReflectance(float ior)
{
  const float r = (ior - 1.0f) / (ior + 1.0f);
  return r * r;
}

/// Returns how much a conductor of complex index `n` plus `k` reflects facing the eye, per channel.
GfVec3f ConductorReflectance(GfVec3f const &n, GfVec3f const &k)
{
  GfVec3f f;
  for (int c = 0; c < 3; ++c) {
    const float k2 = k[c] * k[c];
    f[c] = ((n[c] - 1.0f) * (n[c] - 1.0f) + k2) / ((n[c] + 1.0f) * (n[c] + 1.0f) + k2);
  }
  return Saturate(f);
}

/// Returns a MaterialX node's kind, which is its nodedef with the ND_ prefix and the output type suffix taken off.
std::string Kind(HdMaterialNode const &node)
{
  std::string id = node.identifier.GetString();
  if (TfStringStartsWith(id, "ND_")) id = id.substr(3);
  static const char *types[] = {
    "_color3",
    "_color4",
    "_float",
    "_vector2",
    "_vector3",
    "_vector4",
    "_integer",
    "_boolean",
    "_surfaceshader",
    "_color3FA",
    "_color4FA",
    "_vector2FA",
    "_vector3FA",
    "_vector4FA",
    "_color3I",
    "_float_vector2",
  };
  // A conversion names both its types, as in convert_color4_color3, so every type suffix comes off.
  for (bool stripped = true; stripped;) {
    stripped = false;
    for (const char *type : types) {
      if (!TfStringEndsWith(id, type)) continue;
      id = id.substr(0, id.size() - std::string(type).size());
      stripped = true;
      break;
    }
  }
  return id;
}

/// Returns the node that feeds `input` on `node`, and which of its outputs feeds it.
HdMaterialNode const *Upstream(HdMaterialNetwork const &network, HdMaterialNode const &node, TfToken const &input,
                               TfToken *output = nullptr)
{
  for (HdMaterialRelationship const &rel : network.relationships) {
    if (rel.outputId != node.path || rel.outputName != input) continue;
    for (HdMaterialNode const &candidate : network.nodes) {
      if (candidate.path != rel.inputId) continue;
      if (output) *output = rel.inputName;
      return &candidate;
    }
  }
  return nullptr;
}

VtValue const *Param(HdMaterialNode const &node, TfToken const &name)
{
  auto it = node.parameters.find(name);
  return it == node.parameters.end() ? nullptr : &it->second;
}

std::string StringParam(HdMaterialNode const &node, TfToken const &name, std::string const &fallback)
{
  VtValue const *v = Param(node, name);
  if (v && v->IsHolding<std::string>()) return v->UncheckedGet<std::string>();
  if (v && v->IsHolding<TfToken>()) return v->UncheckedGet<TfToken>().GetString();
  return fallback;
}

std::string AssetParam(HdMaterialNode const &node, TfToken const &name)
{
  VtValue const *v = Param(node, name);
  if (v && v->IsHolding<SdfAssetPath>()) {
    SdfAssetPath const &asset = v->UncheckedGet<SdfAssetPath>();
    return !asset.GetResolvedPath().empty() ? asset.GetResolvedPath() : asset.GetAssetPath();
  }
  if (v && v->IsHolding<std::string>()) return v->UncheckedGet<std::string>();
  return std::string();
}

GfVec2f Vec2Param(HdMaterialNode const &node, TfToken const &name, GfVec2f fallback)
{
  VtValue const *v = Param(node, name);
  if (v && v->IsHolding<GfVec2f>()) return v->UncheckedGet<GfVec2f>();
  if (v && v->IsHolding<float>()) return GfVec2f(v->UncheckedGet<float>());
  return fallback;
}

/// Returns whether a node kind is an image node that a color or scalar can come straight from.
bool IsImage(std::string const &kind)
{
  return kind == "image" || kind == "tiledimage" || kind == "hextiledimage" || kind == "UsdUVTexture";
}

/// How a MaterialX color space stores its values, or unknown for an input that nothing tags.
enum class Encoding
{
  unknown,
  srgb,
  linear,
};

/// Returns the color space that MaterialX tags `input` with. Hydra hands it over as a parameter named colorSpace:input.
std::string ColorSpace(HdMaterialNode const &node, TfToken const &input)
{
  return StringParam(node, TfToken("colorSpace:" + input.GetString()), std::string());
}

/// Returns whether a color space keeps linear values or values under a transfer curve.
Encoding ColorEncoding(std::string const &space)
{
  if (space.empty()) return Encoding::unknown;
  if (TfStringStartsWith(space, "lin_") || space == "acescg" || space == "raw" || space == "none") return Encoding::linear;
  return Encoding::srgb;
}

/// Returns how an image's file is encoded. MaterialX only color manages images that give color3 or color4, so a float
/// image reads as it is.
Encoding ImageEncoding(HdMaterialNode const &image)
{
  static const TfToken kFile("file");
  const std::string id = image.identifier.GetString();
  if (id.find("_color3") == std::string::npos && id.find("_color4") == std::string::npos) return Encoding::unknown;
  return ColorEncoding(ColorSpace(image, kFile));
}

/// Returns whether a node kind only reshapes the value running through its `in`. Such nodes are followed upstream to
/// reach a texture.
bool IsPassThrough(std::string const &kind)
{
  static const char *kinds[] = {
    "convert",
    "clamp",
    "remap",
    "range",
    "contrast",
    "smoothstep",
    "normalize",
    "extract",
    "separate3",
    "separate4",
    "luminance",
    "hsvadjust",
    "saturate",
    "invert",
    "power",
    "absval",
  };
  for (const char *k : kinds) {
    if (kind == k) return true;
  }
  return false;
}

/// Returns how many times an image node repeats across the UVs, through a place2d or texcoord scale that feeds it.
GfVec2f ImageTiling(HdMaterialNetwork const &network, HdMaterialNode const &image)
{
  static const TfToken kUvTiling("uvtiling"), kTiling("tiling"), kTexcoord("texcoord"), kScale("scale"), kIn("in");
  const std::string kind = Kind(image);
  GfVec2f tiling(1.0f);
  if (kind == "tiledimage") tiling = Vec2Param(image, kUvTiling, GfVec2f(1.0f));
  if (kind == "hextiledimage") tiling = Vec2Param(image, kTiling, GfVec2f(1.0f));

  // A place2d scales the UVs down, so its scale divides the repeat.
  if (HdMaterialNode const *coord = Upstream(network, image, kTexcoord)) {
    if (Kind(*coord) == "place2d") {
      const GfVec2f s = Vec2Param(*coord, kScale, GfVec2f(1.0f));
      tiling = GfVec2f(tiling[0] / std::max(std::abs(s[0]), eps), tiling[1] / std::max(std::abs(s[1]), eps));
    }
  }
  return tiling;
}

/// Returns how many quarter turns a place2d rotates the image by, or zero when the angle is not a whole quarter.
int ImageQuarterTurns(HdMaterialNetwork const &network,
                      HdMaterialNode const &image)
{
  static const TfToken kTexcoord("texcoord"), kRotate("rotate");
  HdMaterialNode const *coord = Upstream(network, image, kTexcoord);
  if (!coord || Kind(*coord) != "place2d") return 0;

  VtValue const *value = Param(*coord, kRotate);
  if (!value || !(value->IsHolding<float>() || value->IsHolding<double>())) return 0;

  const float degrees = value->IsHolding<float>() ? value->UncheckedGet<float>() : float(value->UncheckedGet<double>());
  const float quarters = degrees / 90.0f;
  const float nearest = std::round(quarters);
  if (std::abs(quarters - nearest) > 1e-3f) return 0;
  return ((int(nearest) % 4) + 4) % 4;
}

/// Returns the linear color of a glowing body at `kelvin`, using the Planckian locus fit that MaterialX's own blackbody
/// node uses.
GfVec3f Blackbody(float kelvin)
{
  const float temperature = std::clamp(kelvin, 1667.0f, 25000.0f);
  const float t = 1000.0f / temperature, t2 = t * t, t3 = t2 * t;
  const float xc = temperature < 4000.0f ? -0.2661239f * t3 - 0.2343589f * t2 + 0.8776956f * t + 0.179910f
                                         : -3.0258469f * t3 + 2.1070379f * t2 + 0.2226347f * t + 0.240390f;
  const float xc2 = xc * xc, xc3 = xc2 * xc;
  float yc = 3.0817580f * xc3 - 5.87338670f * xc2 + 3.75112997f * xc - 0.37001483f;
  if (temperature < 2222.0f) yc = -1.1063814f * xc3 - 1.34811020f * xc2 + 2.18555832f * xc - 0.20219683f;
  else if (temperature < 4000.0f) yc = -0.9549476f * xc3 - 1.37418593f * xc2 + 2.09137015f * xc - 0.16748867f;
  if (yc <= 0.0f) return GfVec3f(1.0f);

  const float x = xc / yc, y = 1.0f, z = (1.0f - xc - yc) / yc;
  return GfVec3f(std::max(3.2406f * x - 1.5372f * y - 0.4986f * z, 0.0f),
                 std::max(-0.9689f * x + 1.8758f * y + 0.0415f * z, 0.0f),
                 std::max(0.0557f * x - 0.2040f * y + 1.0570f * z, 0.0f));
}

/// Walks one MaterialX surface's graph down to the handful of numbers and maps that Akari shades with.
struct Folder
{
  HdMaterialNetwork const &network;
  HdAkariMaterialTextures &textures;

  GfVec3f diffuse = GfVec3f(0.0f);
  float diffuseWeight = 0.0f;
  GfVec3f dielectric = GfVec3f(0.0f);
  /// Whether the surface names how much it reflects, so even nothing at all is what it means.
  bool namesSpecular = false;
  GfVec3f metal = GfVec3f(0.0f);
  float metalWeight = 0.0f;
  float roughness = 0.0f, roughnessWeight = 0.0f;
  float transmit = 0.0f;
  GfVec3f transmitTint = GfVec3f(0.0f);
  GfVec3f emission = GfVec3f(0.0f);

  /// Above zero while folding the smaller side of a mix, which lends its numbers but none of its maps.
  int quiet = 0;

  /// The count is above zero while a mix side folds without its bump.
  int bumpQuiet = 0;

  /// The count is above zero while a quiet mix side still binds its bump.
  int bumpLoud = 0;

  /// Set when a diffuse lobe binds the color map, which holds only that lobe's color and none of a metal's.
  bool diffuseMap = false;

  /// Set when a mask reads position, normal or texcoord. Where such a mask lands depends on the shape, and no average
  /// stands for it.
  bool spatial = false;

  /// The object space points of the mesh that the surface is bound to. A mask that reads position averages over them.
  VtVec3fArray const *points = nullptr;

  /// The mean that each mask reading position took over `points`, in the order the graph met them.
  std::vector<float> spatialMeans;

  /// Set when a mask reads position in world space, which the object space points can't stand for.
  bool worldPosition = false;

  /// The index of what lies over a lobe. A metal under a coat reflects against the coat rather than air.
  float medium = 1.0f;

  /// What the shading's coat lobe reflects facing the eye, which is the dielectric it draws every coat as.
  static constexpr float shadedCoat = 0.04f;

  /// Returns a vector input's value at the object space point `p`. A position node reads the point itself.
  GfVec3f VectorAt(HdMaterialNode const &node, TfToken const &input, GfVec3f fallback, GfVec3f const &p, int depth)
  {
    static const TfToken kIn1("in1"), kIn2("in2"), kValue("value"), kSpace("space");
    if (VtValue const *v = Param(node, input)) {
      if (v->IsHolding<GfVec3f>()) fallback = v->UncheckedGet<GfVec3f>();
      else if (v->IsHolding<float>()) fallback = GfVec3f(v->UncheckedGet<float>());
    }
    HdMaterialNode const *up = depth < maxDepth ? Upstream(network, node, input) : nullptr;
    if (!up) return fallback;
    const std::string kind = Kind(*up);
    auto in = [&](TfToken const &name, GfVec3f value) { return VectorAt(*up, name, value, p, depth + 1); };

    if (kind == "position") {
      if (StringParam(*up, kSpace, "object") == "world") worldPosition = true;
      return p;
    }
    if (kind == "constant") return in(kValue, fallback);
    if (kind == "multiply") return GfCompMult(in(kIn1, GfVec3f(1.0f)), in(kIn2, GfVec3f(1.0f)));
    if (kind == "add") return in(kIn1, GfVec3f(0.0f)) + in(kIn2, GfVec3f(0.0f));
    if (kind == "subtract") return in(kIn1, GfVec3f(0.0f)) - in(kIn2, GfVec3f(0.0f));
    return fallback;
  }

  /// Returns what a mask that reads position averages to over the bound mesh's points, using a few thousand of them at
  /// most.
  float SpatialMean(HdMaterialNode const &node, TfToken const &input, int depth)
  {
    const size_t count = points->size();
    if (count == 0) return 0.0f;

    const size_t stride = std::max<size_t>(1, count / 4096);
    double sum = 0.0;
    size_t taken = 0;
    for (size_t i = 0; i < count; i += stride, ++taken) {
      sum += Saturate(MaskMean(node, input, 0.0f, depth, &(*points)[i]));
    }

    // Round to eighths, so meshes that come out alike share one atlas cell and a material makes at most nine.
    const float mean = worldPosition ? 0.0f : std::round(float(sum / double(taken)) * 8.0f) / 8.0f;
    spatialMeans.push_back(mean);
    return mean;
  }

  /// Returns what a mask averages to over the surface, with noise at its middle and an image at its mean. Position
  /// marks the mask as spatial. Given a point `at`, it returns the mask at that point instead, with noise still at its
  /// middle.
  float MaskMean(HdMaterialNode const &node, TfToken const &input, float fallback, int depth, GfVec3f const *at = nullptr)
  {
    static const TfToken kIn("in"), kIn1("in1"), kIn2("in2"), kMask("mask"), kFile("file"), kFg("fg"), kBg("bg"),
      kMix("mix"), kValue("value"), kIndex("index"), kOutg("outg"), kOutb("outb"), kOuty("outy"), kOutz("outz");
    if (VtValue const *v = Param(node, input)) {
      if (v->IsHolding<float>()) fallback = v->UncheckedGet<float>();
    }
    TfToken output;
    HdMaterialNode const *up = depth < maxDepth ? Upstream(network, node, input, &output) : nullptr;
    if (!up) return fallback;
    const std::string kind = Kind(*up);
    auto in = [&](TfToken const &name, float value) { return MaskMean(*up, name, value, depth + 1, at); };

    // Read one component of a vector at the point.
    if (at && kind == "extract") {
      int index = 0;
      if (VtValue const *v = Param(*up, kIndex); v && v->IsHolding<int>()) index = std::clamp(v->UncheckedGet<int>(), 0, 2);
      return VectorAt(*up, kIn, GfVec3f(0.0f), *at, depth + 1)[index];
    }
    if (at && kind == "separate3") {
      const int index = output == kOutg || output == kOuty ? 1 : output == kOutb || output == kOutz ? 2 : 0;
      return VectorAt(*up, kIn, GfVec3f(0.0f), *at, depth + 1)[index];
    }

    if (IsImage(kind)) return HdAkariImageMean(AssetParam(*up, kFile), 0, ImageEncoding(*up) == Encoding::srgb);
    if (kind == "constant") return in(kValue, fallback);
    if (kind == "fractal3d" || kind == "fractal2d" || kind == "noise2d" || kind == "noise3d") return 0.0f;
    if (kind == "cellnoise2d" || kind == "cellnoise3d" || kind == "worleynoise2d" || kind == "worleynoise3d") return 0.5f;
    if (kind == "position" || kind == "texcoord" || kind == "normal") {
      spatial = true;
      return 0.5f;
    }
    if (kind == "invert") return First(*up, "amount", 1.0f) - in(kIn, 0.0f);
    if (kind == "contrast") {
      const float pivot = First(*up, "pivot", 0.5f);
      return (in(kIn, 0.0f) - pivot) * First(*up, "amount", 1.0f) + pivot;
    }
    if (kind == "remap" || kind == "range") {
      const float inLow = First(*up, "inlow", 0.0f), inHigh = First(*up, "inhigh", 1.0f);
      const float outLow = First(*up, "outlow", 0.0f), outHigh = First(*up, "outhigh", 1.0f);
      // A range's gamma is left out, since masks are mostly black and white, where a gamma barely moves the mean.
      const float t = (in(kIn, 0.0f) - inLow) / (std::abs(inHigh - inLow) > eps ? inHigh - inLow : 1.0f);
      return outLow + t * (outHigh - outLow);
    }
    if (kind == "smoothstep") {
      const float low = First(*up, "low", 0.0f), high = First(*up, "high", 1.0f);
      const float t = Saturate((in(kIn, 0.0f) - low) / std::max(high - low, eps));
      return t * t * (3.0f - 2.0f * t);
    }
    if (kind == "clamp") return std::clamp(in(kIn, 0.0f), First(*up, "low", 0.0f), First(*up, "high", 1.0f));
    if (kind == "outside") return in(kIn, 1.0f) * (1.0f - in(kMask, 0.0f));
    if (kind == "inside") return in(kIn, 1.0f) * in(kMask, 0.0f);
    if (kind == "multiply") return in(kIn1, 1.0f) * in(kIn2, 1.0f);
    if (kind == "add") return in(kIn1, 0.0f) + in(kIn2, 0.0f);
    if (kind == "subtract") return in(kIn1, 0.0f) - in(kIn2, 0.0f);
    if (kind == "mix") {
      const float t = in(kMix, 0.0f);
      return in(kBg, 0.0f) * (1.0f - t) + in(kFg, 0.0f) * t;
    }
    if (IsPassThrough(kind) || kind == "extract" || kind == "separate3" || kind == "separate4") return in(kIn, 0.5f);
    return 0.5f;
  }

  /// Binds a texture to a channel. Its repeat is taken from whichever channel bound one first.
  void Bind(std::string &slot, HdMaterialNode const &image, TfToken const &file)
  {
    if (quiet > 0 || !slot.empty()) return;
    slot = AssetParam(image, file);
    if (slot.empty()) return;
    if (!textures.hasAny) textures.uvScale = ImageTiling(network, image);
    textures.hasAny = true;

    // A map bakes in the color space that its graph tags it with. A color map is sRGB and a normal map is raw unless
    // told otherwise.
    if (&slot == &textures.colorPath) {
      textures.sources.colorLinear = ImageEncoding(image) == Encoding::linear;
      textures.sources.colorAcesCg = HdAkariHasAp1Primaries(ColorSpace(image, file));
    }
    if (&slot == &textures.normalPath) textures.sources.normalSRGB = ImageEncoding(image) == Encoding::srgb;
  }

  /// Returns the color that an input takes, following color corrects and multiplies upstream to a texture bound as
  /// `slot`.
  GfVec3f Color(HdMaterialNode const &node, TfToken const &input, GfVec3f fallback, std::string *slot, int depth = 0)
  {
    static const TfToken kIn("in"), kIn1("in1"), kIn2("in2"), kFile("file"), kGain("gain"), kValue("value"),
      kFg("fg"), kBg("bg"), kMix("mix"), kOffset("offset"), kTemperature("temperature");
    if (VtValue const *v = Param(node, input)) {
      if (v->IsHolding<GfVec3f>()) fallback = v->UncheckedGet<GfVec3f>();
      else if (v->IsHolding<GfVec4f>()) {
        GfVec4f const &c = v->UncheckedGet<GfVec4f>();
        fallback = GfVec3f(c[0], c[1], c[2]);
      } else if (v->IsHolding<float>()) fallback = GfVec3f(v->UncheckedGet<float>());

      // A constant given in ACEScg is converted to the Rec.709 primaries that Akari shades in.
      if (HdAkariHasAp1Primaries(ColorSpace(node, input))) fallback = HdAkariAcesCgToRec709(fallback);
    }

    HdMaterialNode const *up = depth < maxDepth ? Upstream(network, node, input) : nullptr;
    if (!up) return fallback;
    const std::string kind = Kind(*up);

    // A texture carries the color itself, and the constant only stands in where the atlas has none. A texture that is
    // left unbound, such as the quiet side of a mix or a second map, reads as its mean color.
    if (IsImage(kind)) {
      const std::string path = AssetParam(*up, kFile);
      if (slot) Bind(*slot, *up, kFile);
      if (slot && !path.empty() && *slot == path) return GfVec3f(1.0f);
      const GfVec3f mean = HdAkariImageMeanColor(path, GfVec3f(0.18f), ImageEncoding(*up) != Encoding::linear);
      return HdAkariHasAp1Primaries(ColorSpace(*up, kFile)) ? HdAkariAcesCgToRec709(mean) : mean;
    }
    if (kind == "constant") return Color(*up, kValue, fallback, slot, depth + 1);
    if (kind == "blackbody") return Blackbody(Scalar(*up, kTemperature, 5000.0f, depth + 1));
    if (kind == "colorcorrect") {
      auto number = [&](const char *name, float value) {
        VtValue const *p = Param(*up, TfToken(name));
        return p && p->IsHolding<float>() ? p->UncheckedGet<float>() : value;
      };
      HdAkariScalarSources cc;
      cc.colorHue = number("hue", 0.0f);
      cc.colorSaturation = number("saturation", 1.0f);
      cc.colorGamma = number("gamma", 1.0f);
      cc.colorLift = number("lift", 0.0f);
      cc.colorGain = number("gain", 1.0f);
      cc.colorContrast = number("contrast", 1.0f);
      cc.colorPivot = number("contrastpivot", 0.5f);
      cc.colorExposure = number("exposure", 0.0f);

      // A corrected texture bakes corrected, and a corrected constant is corrected here.
      const bool unbound = slot && slot->empty();
      GfVec3f inner = Color(*up, kIn, fallback, slot, depth + 1);
      if (unbound && !slot->empty() && slot == &textures.colorPath && !textures.sources.colorCorrect) {
        textures.sources.colorCorrect = true;
        textures.sources.colorHue = cc.colorHue;
        textures.sources.colorSaturation = cc.colorSaturation;
        textures.sources.colorGamma = cc.colorGamma;
        textures.sources.colorLift = cc.colorLift;
        textures.sources.colorGain = cc.colorGain;
        textures.sources.colorContrast = cc.colorContrast;
        textures.sources.colorPivot = cc.colorPivot;
        textures.sources.colorExposure = cc.colorExposure;
        return inner;
      }
      HdAkariCorrectColor(inner, cc);
      return inner;
    }
    if (kind == "multiply") {
      return Mul(Color(*up, kIn1, GfVec3f(1.0f), slot, depth + 1), Color(*up, kIn2, GfVec3f(1.0f), slot, depth + 1));
    }
    if (kind == "add") return Color(*up, kIn1, GfVec3f(0.0f), slot, depth + 1) + Color(*up, kIn2, GfVec3f(0.0f), slot, depth + 1);
    if (kind == "mix") {
      const float m = Scalar(*up, kMix, 0.0f, depth + 1);
      return Mix(Color(*up, kBg, fallback, slot, depth + 1), Color(*up, kFg, fallback, slot, depth + 1), m);
    }
    if (IsPassThrough(kind)) return Color(*up, kIn, fallback, slot, depth + 1);
    return fallback;
  }

  /// Returns the scalar that an input takes: its constant, or what a roughness or constant node upstream gives, or
  /// `fallback` past a texture.
  float Scalar(HdMaterialNode const &node, TfToken const &input, float fallback, int depth = 0)
  {
    static const TfToken kRoughness("roughness"), kValue("value"), kIn1("in1"), kIn2("in2");
    if (VtValue const *v = Param(node, input)) {
      if (v->IsHolding<float>()) fallback = v->UncheckedGet<float>();
      else if (v->IsHolding<GfVec2f>()) fallback = v->UncheckedGet<GfVec2f>()[0];
      else if (v->IsHolding<int>()) fallback = float(v->UncheckedGet<int>());
    }

    HdMaterialNode const *up = depth < maxDepth ? Upstream(network, node, input) : nullptr;
    if (!up) return fallback;
    const std::string kind = Kind(*up);
    if (kind == "roughness_anisotropy" || kind == "roughness_dual") return Scalar(*up, kRoughness, fallback, depth + 1);
    if (kind == "constant") return Scalar(*up, kValue, fallback, depth + 1);
    if (kind == "multiply") return Scalar(*up, kIn1, 1.0f, depth + 1) * Scalar(*up, kIn2, 1.0f, depth + 1);
    return fallback;
  }

  /// Takes a normal map or a bump's height that feeds a lobe's normal, for the whole surface.
  void Normal(HdMaterialNode const &node)
  {
    if (bumpQuiet > 0) return;

    // Let the reflecting side of a mix bind its bump even when it is the quiet side.
    const int wasQuiet = quiet;
    if (bumpLoud > 0) quiet = 0;
    NormalOf(node);
    quiet = wasQuiet;
  }

  void NormalOf(HdMaterialNode const &node)
  {
    static const TfToken kNormal("normal"), kIn("in"), kFile("file"), kHeight("height"), kScale("scale");
    static const TfToken kGeometryNormal("geometry_normal");
    HdMaterialNode const *up = Upstream(network, node, kNormal);
    if (!up) up = Upstream(network, node, kGeometryNormal);
    for (int i = 0; up && i < 4; ++i) {
      const std::string kind = Kind(*up);
      if (kind == "normalmap") {
        if (HdMaterialNode const *image = Upstream(network, *up, kIn); image && IsImage(Kind(*image))) {
          const bool unbound = textures.normalPath.empty();
          Bind(textures.normalPath, *image, kFile);
          textures.sources.normalScale = Scalar(*up, kScale, 1.0f);
          if (unbound && !textures.normalPath.empty()) textures.sources.normalQuarterTurns = ImageQuarterTurns(network, *image);
        }
        return;
      }
      if (kind == "bump") {
        Height(network, *up, kHeight, Scalar(*up, kScale, 1.0f) * bumpSlope);
        return;
      }
      if (kind != "normalize") return;
      up = Upstream(network, *up, kIn);
    }
  }

  // How steeply a bump of scale one tilts per texel of height change, matched by eye against reference frames.
  static constexpr float bumpSlope = 8.0f;

  /// Follows a height through arithmetic and channel splits to the first image it reads, which is baked as the normal
  /// map at `slope`.
  void Height(HdMaterialNetwork const &graph, HdMaterialNode const &node, TfToken const &input, float slope)
  {
    static const TfToken kIn("in"), kIn1("in1"), kIn2("in2"), kFile("file");
    if (quiet > 0 || !textures.normalPath.empty() || !(slope > 0.0f)) return;
    HdMaterialNode const *up = Upstream(graph, node, input);
    for (int i = 0; up && i < 8; ++i) {
      const std::string kind = Kind(*up);
      if (IsImage(kind)) {
        const std::string path = AssetParam(*up, kFile);
        if (path.empty()) return;
        GfVec2f tiling = ImageTiling(graph, *up);

        // The atlas repeats every map of a surface alike, so a height tiled its own way is left out.
        if (textures.hasAny && !GfIsClose(tiling, textures.uvScale, 1e-3)) return;
        textures.normalPath = path;
        textures.sources.normalHeight = slope;
        textures.sources.normalSRGB = ImageEncoding(*up) == Encoding::srgb;
        if (!textures.hasAny) textures.uvScale = tiling;
        textures.hasAny = true;
        return;
      }
      if (kind == "multiply" || kind == "add" || kind == "subtract") {
        HdMaterialNode const *a = Upstream(graph, *up, kIn1);
        up = a ? a : Upstream(graph, *up, kIn2);
        continue;
      }
      if (!IsPassThrough(kind) && kind != "separate3" && kind != "separate4" && kind != "extract") return;
      up = Upstream(graph, *up, kIn);
    }
  }

  /// A clear coat over a metal base, which Akari shades as a lobe of its own over the base.
  bool coated = false;
  float coatRoughness = 0.0f;

  /// The color a cloth's fibers light up in at its edges, and how far in from them.
  GfVec3f fuzz = GfVec3f(0.0f);
  float fuzzRoughness = 0.5f;

  void Fuzz(GfVec3f const &color, float roughness)
  {
    if (Brightness(color) > Brightness(fuzz)) fuzzRoughness = roughness;
    fuzz += color;
  }

  /// Metal flakes tilt the base under the coat, each catching the light on its own.
  bool flakes = false;

  /// The thin film over the lobe that reflects the most, with its thickness in nanometers and index, and that lobe's
  /// weight.
  float filmThickness = 0.0f;
  float filmIor = 1.5f;
  float filmWeight = 0.0f;

  /// Keeps a lobe's thin film when that lobe outweighs the one whose film is kept.
  void Film(HdMaterialNode const &node, float lobe)
  {
    static const TfToken kThickness("thinfilm_thickness"), kFilmIor("thinfilm_ior");
    if (quiet != 0 || lobe <= filmWeight) return;

    const float thickness = Scalar(node, kThickness, 0.0f);
    if (!(thickness > 0.0f)) return;

    filmThickness = thickness;
    filmIor = std::max(Scalar(node, kFilmIor, 1.5f), 1.0f);
    filmWeight = lobe;
  }

  /// Returns whether a BSDF graph holds a metal lobe anywhere in it.
  bool HasMetal(HdMaterialNode const &node, int depth = 0) const
  {
    static const TfToken kTop("top"), kBase("base"), kFg("fg"), kBg("bg"), kIn1("in1"), kIn2("in2");
    if (depth > maxDepth) return false;
    const std::string kind = Kind(node);
    if (kind == "conductor_bsdf") return true;
    for (TfToken const &name : {kTop, kBase, kFg, kBg, kIn1, kIn2}) {
      if (HdMaterialNode const *up = Upstream(network, node, name); up && HasMetal(*up, depth + 1)) return true;
    }
    return false;
  }

  /// Returns whether anything upstream of `node` is a flake pattern.
  bool HasFlakes(HdMaterialNode const &node, int depth = 0) const
  {
    if (depth > maxDepth) return false;
    if (Kind(node) == "flake3d" || Kind(node) == "flake2d") return true;
    for (auto const &relationship : network.relationships) {
      if (relationship.outputId != node.path) continue;
      for (HdMaterialNode const &other : network.nodes) {
        if (other.path == relationship.inputId && HasFlakes(other, depth + 1)) return true;
      }
    }
    return false;
  }

  /// Returns a roughness as Akari shades it, with a map read at its mean, for a lobe whose maps the atlas can't carry.
  float MeanLobeRoughness(HdMaterialNode const &lobe)
  {
    static const TfToken kRoughness("roughness"), kIn("in"), kFile("file");
    HdMaterialNode const *up = Upstream(network, lobe, kRoughness);
    bool squared = false;

    // The ranges and clamps between the lobe and the image, applied to the image's mean from the image outward.
    std::vector<GfVec4f> steps;
    for (int i = 0; up && i < 8; ++i) {
      const std::string kind = Kind(*up);
      if (IsImage(kind)) {
        float mean = HdAkariImageMean(AssetParam(*up, kFile), 0, ImageEncoding(*up) == Encoding::srgb);
        for (auto step = steps.rbegin(); step != steps.rend(); ++step) {
          mean = std::clamp(mean * (*step)[0] + (*step)[1], (*step)[2], (*step)[3]);
        }
        return squared ? mean : std::sqrt(std::max(mean, 0.0f));
      }
      if (kind == "range" || kind == "remap") {
        const float inLow = First(*up, "inlow", 0.0f), inHigh = First(*up, "inhigh", 1.0f);
        const float outLow = First(*up, "outlow", 0.0f), outHigh = First(*up, "outhigh", 1.0f);
        const float scale = (outHigh - outLow) / (std::abs(inHigh - inLow) > eps ? inHigh - inLow : 1.0f);
        steps.push_back(GfVec4f(scale, outLow - inLow * scale, -1e9f, 1e9f));
        up = Upstream(network, *up, kIn);
        continue;
      }
      if (kind == "clamp") {
        steps.push_back(GfVec4f(1.0f, 0.0f, First(*up, "low", 0.0f), First(*up, "high", 1.0f)));
        up = Upstream(network, *up, kIn);
        continue;
      }
      if (kind == "roughness_anisotropy" || kind == "roughness_dual") {
        squared = true;
        up = Upstream(network, *up, kRoughness);
        continue;
      }
      if (!IsPassThrough(kind) && kind != "separate3" && kind != "separate4" && kind != "extract") break;
      up = Upstream(network, *up, kIn);
    }
    return LobeRoughness(lobe);
  }

  /// Returns a lobe's roughness as Akari shades it. A MaterialX BSDF takes alpha, and only a roughness node squares a
  /// roughness into one.
  float LobeRoughness(HdMaterialNode const &lobe)
  {
    static const TfToken kRoughness("roughness");
    const float r = Scalar(lobe, kRoughness, 0.05f);
    if (HdMaterialNode const *up = Upstream(network, lobe, kRoughness)) {
      const std::string kind = Kind(*up);
      if (kind == "roughness_anisotropy" || kind == "roughness_dual") return r;
    }
    return std::sqrt(std::max(r, 0.0f));
  }

  void Roughness(float r, float weight)
  {
    roughness += Saturate(r) * weight;
    roughnessWeight += weight;
  }

  /// The roughness map of the lobe that reflects the most, since Akari keeps one roughness for the whole surface.
  std::string roughnessMap;
  int roughnessChannel = 0;
  float roughnessMapWeight = 0.0f;
  GfVec2f roughnessTiling = GfVec2f(1.0f);
  GfVec4f roughnessRemap = GfVec4f(1.0f, 0.0f, 0.0f, 1.0f);
  bool roughnessAlpha = false;
  bool roughnessSRGB = false;

  /// Returns an input's first component, whether it holds a float or a vector.
  float First(HdMaterialNode const &node, const char *name, float fallback) const
  {
    VtValue const *v = Param(node, TfToken(name));
    if (!v) return fallback;
    if (v->IsHolding<float>()) return v->UncheckedGet<float>();
    if (v->IsHolding<GfVec2f>()) return v->UncheckedGet<GfVec2f>()[0];
    if (v->IsHolding<GfVec3f>()) return v->UncheckedGet<GfVec3f>()[0];
    if (v->IsHolding<GfVec4f>()) return v->UncheckedGet<GfVec4f>()[0];
    return fallback;
  }

  /// Follows a lobe's roughness through a roughness node and channel splits to the image it reads, and notes it at
  /// `weight`. A lobe takes an alpha, and a whole surface takes the roughness itself.
  void RoughnessMap(HdMaterialNode const &lobe, float weight, TfToken const &input = TfToken("roughness"),
                    bool isAlpha = true)
  {
    static const TfToken kRoughness("roughness"), kIn("in"), kIndex("index"), kFile("file"), kOutg("outg"), kOutb("outb"),
      kOuta("outa"), kOuty("outy"), kOutz("outz"), kOutw("outw");
    if (weight <= roughnessMapWeight) return;
    TfToken output;
    HdMaterialNode const *up = Upstream(network, lobe, input, &output);
    int channel = 0;

    // The ranges and clamps met on the way, from the lobe back toward the image.
    std::vector<GfVec4f> steps;
    bool squared = false;
    for (int i = 0; up && i < 8; ++i) {
      const std::string kind = Kind(*up);
      if (IsImage(kind)) {
        const std::string path = AssetParam(*up, kFile);
        if (path.empty()) return;
        roughnessMap = path;
        roughnessAlpha = isAlpha && !squared;
        roughnessSRGB = ImageEncoding(*up) == Encoding::srgb;
        roughnessChannel = channel;
        roughnessMapWeight = weight;
        roughnessTiling = ImageTiling(network, *up);

        // Composed from the image outward, with each step a scale and offset with its own clamp.
        GfVec4f remap(1.0f, 0.0f, 0.0f, 1.0f);
        for (auto step = steps.rbegin(); step != steps.rend(); ++step) {
          const float scale = (*step)[0], offset = (*step)[1];
          float low = remap[2] * scale + offset, high = remap[3] * scale + offset;
          if (low > high) std::swap(low, high);
          remap = GfVec4f(remap[0] * scale, remap[1] * scale + offset, std::max(low, (*step)[2]), std::min(high, (*step)[3]));
        }
        roughnessRemap = remap;
        return;
      }
      if (kind == "range" || kind == "remap") {
        const float inLow = First(*up, "inlow", 0.0f), inHigh = First(*up, "inhigh", 1.0f);
        const float outLow = First(*up, "outlow", 0.0f), outHigh = First(*up, "outhigh", 1.0f);
        const float scale = (outHigh - outLow) / (std::abs(inHigh - inLow) > eps ? inHigh - inLow : 1.0f);
        steps.push_back(GfVec4f(scale, outLow - inLow * scale, -1e9f, 1e9f));
        up = Upstream(network, *up, kIn, &output);
        continue;
      }
      if (kind == "clamp") {
        steps.push_back(GfVec4f(1.0f, 0.0f, First(*up, "low", 0.0f), First(*up, "high", 1.0f)));
        up = Upstream(network, *up, kIn, &output);
        continue;
      }
      if (kind == "roughness_anisotropy" || kind == "roughness_dual") {
        squared = true;
        up = Upstream(network, *up, kRoughness, &output);
        continue;
      }

      // A split hands on one channel, and the output it feeds through names which one.
      if (kind == "separate3" || kind == "separate4" || kind == "separate2") {
        channel = output == kOutg || output == kOuty ? 1 : output == kOutb || output == kOutz ? 2
                : output == kOuta || output == kOutw ? 3 : 0;
      } else if (kind == "extract") {
        if (VtValue const *v = Param(*up, kIndex); v && v->IsHolding<int>()) channel = std::clamp(v->UncheckedGet<int>(), 0, 3);
      } else if (!IsPassThrough(kind)) {
        return;
      }
      up = Upstream(network, *up, kIn, &output);
    }
  }

  /// Adds a BSDF's lobes at `weight` and returns how much it reflects, so a layer knows what passes under it.
  float Bsdf(HdMaterialNode const &node, float weight, int depth = 0)
  {
    static const TfToken kWeight("weight"), kColor("color"), kTint("tint"), kIor("ior"), kRoughness("roughness"),
      kScatterMode("scatter_mode"), kExtinction("extinction"), kTop("top"), kBase("base"), kFg("fg"), kBg("bg"),
      kMix("mix"), kIn1("in1"), kIn2("in2"), kColor0("color0"), kColor82("color82");
    if (depth > maxDepth || weight <= eps) return 0.0f;
    const std::string kind = Kind(node);
    const float w = weight * Saturate(Scalar(node, kWeight, 1.0f));

    if (kind == "oren_nayar_diffuse_bsdf" || kind == "burley_diffuse_bsdf" || kind == "translucent_bsdf"
        || kind == "subsurface_bsdf")
    {
      const bool unbound = textures.colorPath.empty();
      diffuse += Color(node, kColor, GfVec3f(0.18f), &textures.colorPath) * w;
      diffuseWeight += w;
      if (unbound && !textures.colorPath.empty()) diffuseMap = true;
      Normal(node);
      return 0.0f;
    }

    // Sheen is a thin fuzz over what's under it. The shading draws it as a lobe of its own and takes its light off the
    // rest, so the layers under it keep their whole share here.
    if (kind == "sheen_bsdf") {
      Fuzz(Color(node, kColor, GfVec3f(1.0f), nullptr) * w, Scalar(node, TfToken("roughness"), 0.3f));
      return 0.0f;
    }

    if (kind == "dielectric_bsdf") {
      const std::string mode = StringParam(node, kScatterMode, "R");
      const GfVec3f tint = Color(node, kTint, GfVec3f(1.0f), nullptr);
      const float f0 = DielectricReflectance(std::max(Scalar(node, kIor, 1.5f), 1.0f));
      const float r = MeanLobeRoughness(node);
      Normal(node);
      float reflected = 0.0f;
      if (mode.find('R') != std::string::npos) {
        dielectric += tint * (f0 * w);
        reflected = f0 * w;
      }
      if (mode.find('T') != std::string::npos) {
        transmit += w;
        transmitTint += tint * w;
      }
      const float lobe = std::max(f0 * w, mode.find('T') != std::string::npos ? w : 0.0f);
      Roughness(r, lobe);
      RoughnessMap(node, lobe);

      // Glass draws in its own pass, so only an opaque surface's reflection carries a film.
      if (mode.find('T') == std::string::npos) Film(node, reflected);
      return reflected;
    }

    if (kind == "conductor_bsdf") {
      const GfVec3f n = Color(node, kIor, GfVec3f(0.183f, 0.421f, 1.373f), nullptr);
      const GfVec3f k = Color(node, kExtinction, GfVec3f(3.424f, 2.346f, 1.770f), nullptr);
      GfVec3f f0 = ConductorReflectance(n / medium, k / medium);

      // Under a coat, the metal reflects against the coat, light bounces between them, and the shading's own coat lobe
      // reflects a fixed few percent, so the base carries the rest of what both layers send back facing the eye.
      if (medium > 1.0f) {
        const float rc = DielectricReflectance(medium);
        for (int c = 0; c < 3; ++c) {
          const float both = rc + (1.0f - rc) * (1.0f - rc) * f0[c] / std::max(1.0f - rc * f0[c], eps);
          f0[c] = Saturate((both - shadedCoat) / (1.0f - shadedCoat));
        }
      }
      metal += f0 * w;
      metalWeight += w;
      Film(node, Brightness(f0) * w);
      if (quiet == 0 && HasFlakes(node)) flakes = true;
      Roughness(MeanLobeRoughness(node), w * std::max(Brightness(f0), 0.1f));
      RoughnessMap(node, w * std::max(Brightness(f0), 0.1f));
      Normal(node);
      return w;
    }

    if (kind == "generalized_schlick_bsdf") {
      const GfVec3f f0 = Color(node, kColor0, GfVec3f(1.0f), nullptr);
      const std::string mode = StringParam(node, kScatterMode, "R");
      Normal(node);
      if (mode.find('T') != std::string::npos) {
        transmit += w;
        transmitTint += GfVec3f(1.0f) * w;
      }

      // A Schlick lobe brighter than any dielectric is standing in for a metal.
      if (Brightness(f0) > 0.25f) {
        metal += f0 * w;
        metalWeight += w;
      } else {
        dielectric += f0 * w;
      }
      Roughness(MeanLobeRoughness(node), w * std::max(Brightness(f0), 0.04f));
      RoughnessMap(node, w * std::max(Brightness(f0), 0.04f));
      if (mode.find('T') == std::string::npos) Film(node, Brightness(f0) * w);
      return Brightness(f0) > 0.25f ? w : Brightness(f0) * w;
    }

    // The top lobe takes what it reflects off the light that reaches the base.
    if (kind == "layer_bsdf" || kind == "layer") {
      HdMaterialNode const *top = Upstream(network, node, kTop);
      HdMaterialNode const *base = Upstream(network, node, kBase);

      // A dielectric over a metal is a clear coat, shaded as its own lobe so the base keeps its own roughness under it.
      if (top && base && quiet == 0 && !coated && Kind(*top) == "dielectric_bsdf"
          && StringParam(*top, kScatterMode, "R").find('T') == std::string::npos && HasMetal(*base))
      {
        coated = true;
        coatRoughness = MeanLobeRoughness(*top);
        const float coatIor = std::max(Scalar(*top, kIor, 1.5f), 1.0f);
        const float outside = medium;
        medium = coatIor;
        Bsdf(*base, weight, depth + 1);
        medium = outside;

        // A coated surface's film is the coat's, which is the one its coat lobe shades. A film on the metal under it is
        // left out.
        filmThickness = 0.0f;
        filmWeight = 0.0f;
        Film(*top, std::numeric_limits<float>::max());
        return DielectricReflectance(coatIor) * weight;
      }
      const float reflected = top ? Bsdf(*top, weight, depth + 1) : 0.0f;
      if (base) Bsdf(*base, weight * Saturate(1.0f - reflected / std::max(weight, eps)), depth + 1);
      return reflected;
    }

    // An image mask is a decal, and its two sides bake into the color map as the colors it picks between.
    if ((kind == "mix_bsdf" || kind == "mix") && MaskedMix(node, weight, depth)) return mixReflected;

    // A procedural mask splits the surface by how much of it the mask covers on average, and the larger side binds the
    // maps. A mask driven by position, like dirt gathered low on a body, has no average worth trusting, so the base it
    // lies on stands alone.
    if (kind == "mix_bsdf" || kind == "mix") {
      const bool wasSpatial = spatial;
      spatial = false;
      float m = Saturate(MaskMean(node, kMix, 0.0f, depth + 1));
      if (spatial) {
        // The mesh's own points say how much of it the mask covers. Without them, the base stands alone.
        m = points ? SpatialMean(node, kMix, depth + 1) : 0.0f;
        if (!points) spatialMeans.push_back(-1.0f);
      }
      spatial = wasSpatial;
      HdMaterialNode const *fg = Upstream(network, node, kFg);
      HdMaterialNode const *bg = Upstream(network, node, kBg);
      HdMaterialNode const *major = m >= 0.5f ? fg : bg;
      HdMaterialNode const *minor = m >= 0.5f ? bg : fg;
      const float majorWeight = m >= 0.5f ? m : 1.0f - m;

      // Keep the bump of a metal side, since its mirror is what shows the bump.
      const bool metalMinor = major && minor && HasMetal(*minor) && !HasMetal(*major);
      float reflected = 0.0f;
      if (major) {
        if (metalMinor) ++bumpQuiet;
        reflected += Bsdf(*major, weight * majorWeight, depth + 1);
        if (metalMinor) --bumpQuiet;
      }
      if (minor) {
        ++quiet;
        if (metalMinor) ++bumpLoud;
        reflected += Bsdf(*minor, weight * (1.0f - majorWeight), depth + 1);
        if (metalMinor) --bumpLoud;
        --quiet;
      }
      return reflected;
    }

    if (kind == "add_bsdf" || kind == "add") {
      float reflected = 0.0f;
      if (HdMaterialNode const *a = Upstream(network, node, kIn1)) reflected += Bsdf(*a, weight, depth + 1);
      if (HdMaterialNode const *b = Upstream(network, node, kIn2)) reflected += Bsdf(*b, weight, depth + 1);
      return reflected;
    }

    if (TfStringStartsWith(kind, "multiply_bsdf") || kind == "multiply") {
      const float s = Brightness(Color(node, kIn2, GfVec3f(1.0f), nullptr));
      if (HdMaterialNode const *a = Upstream(network, node, kIn1)) return Bsdf(*a, weight * s, depth + 1);
    }
    return 0.0f;
  }

  /// Follows a mix's mask, or another input that takes one number, through channel splits to the image it reads. Returns
  /// false for a procedural mask.
  bool MaskImage(HdMaterialNode const &node, std::string &path, int &channel, GfVec2f &tiling, bool &srgb,
                 TfToken const &input = TfToken("mix")) const
  {
    static const TfToken kIn("in"), kIndex("index"), kFile("file"), kOutg("outg"), kOutb("outb"),
      kOuta("outa"), kOuty("outy"), kOutz("outz"), kOutw("outw");
    TfToken output;
    HdMaterialNode const *up = Upstream(network, node, input, &output);
    channel = 0;
    for (int i = 0; up && i < 8; ++i) {
      const std::string kind = Kind(*up);
      if (IsImage(kind)) {
        path = AssetParam(*up, kFile);
        tiling = ImageTiling(network, *up);
        srgb = ImageEncoding(*up) == Encoding::srgb;
        return !path.empty();
      }
      if (kind == "separate3" || kind == "separate4" || kind == "separate2") {
        channel = output == kOutg || output == kOuty ? 1 : output == kOutb || output == kOutz ? 2
                : output == kOuta || output == kOutw ? 3 : 0;
      } else if (kind == "extract") {
        if (VtValue const *v = Param(*up, kIndex); v && v->IsHolding<int>()) channel = std::clamp(v->UncheckedGet<int>(), 0, 3);
      } else if (!IsPassThrough(kind)) {
        return false;
      }
      up = Upstream(network, *up, kIn, &output);
    }
    return false;
  }

  float mixReflected = 0.0f;

  /// Bakes an image masked mix as the mask blending the background's color toward the foreground's, with the rest split
  /// evenly.
  bool MaskedMix(HdMaterialNode const &node, float weight, int depth)
  {
    static const TfToken kFg("fg"), kBg("bg"), kFile("file");
    std::string path;
    int channel = 0;
    GfVec2f tiling(1.0f);
    bool srgb = false;
    if (!textures.colorPath.empty() || !MaskImage(node, path, channel, tiling, srgb)) return false;
    HdMaterialNode const *fg = Upstream(network, node, kFg);
    HdMaterialNode const *bg = Upstream(network, node, kBg);
    if (!fg || !bg) return false;

    // Each side folded alone gives the color it shows where the mask picks it.
    HdAkariMaterialTextures scratchFg = textures, scratchBg = textures;
    Folder fgFold{network, scratchFg}, bgFold{network, scratchBg};
    fgFold.Bsdf(*fg, 1.0f, depth + 1);
    bgFold.Bsdf(*bg, 1.0f, depth + 1);
    const HdAkariSurfaceLook fgLook = fgFold.Look(1.0f), bgLook = bgFold.Look(1.0f);

    // A decal colored by the very image that masks it keeps that image's color over the foreground's.
    textures.colorPath = path;
    textures.sources.colorMask = channel;
    textures.sources.colorLow = bgLook.color;
    textures.sources.colorHigh = fgLook.color;
    textures.sources.colorHighTexture = scratchFg.colorPath == path;
    textures.sources.colorMaskSRGB = srgb;
    if (!textures.hasAny) textures.uvScale = tiling;
    textures.hasAny = true;

    // A metal decal on a dielectric, or a dielectric one on metal, takes its metalness from the mask too.
    if (textures.metallicPath.empty() && std::abs(fgLook.metallic - bgLook.metallic) > 0.5f) {
      textures.metallicPath = path;
      textures.sources.metallic = channel;
      textures.sources.metallicInvert = fgLook.metallic < bgLook.metallic;
      textures.sources.metallicSRGB = srgb;
    }

    // The scalars average the two sides, and the color slot already holds the mask, so neither side binds over it.
    mixReflected = Bsdf(*fg, weight * 0.5f, depth + 1);
    mixReflected += Bsdf(*bg, weight * 0.5f, depth + 1);
    return true;
  }

  /// Records what the surface gives out, which is a uniform EDF's color.
  void Edf(HdMaterialNode const &node)
  {
    static const TfToken kColor("color"), kIn1("in1"), kIn2("in2"), kTemperature("temperature");
    const std::string kind = Kind(node);
    if (kind == "uniform_edf") {
      emission += Color(node, kColor, GfVec3f(1.0f), &textures.emissivePath);
      return;
    }
    if (kind == "add_edf") {
      if (HdMaterialNode const *a = Upstream(network, node, kIn1)) Edf(*a);
      if (HdMaterialNode const *b = Upstream(network, node, kIn2)) Edf(*b);
    }
  }

  /// Binds the image that a whole surface takes its metalness from.
  void MetalMap(HdMaterialNode const &node, TfToken const &input)
  {
    std::string path;
    int channel = 0;
    GfVec2f tiling(1.0f);
    bool srgb = false;
    if (quiet > 0 || !textures.metallicPath.empty() || !MaskImage(node, path, channel, tiling, srgb, input)) return;

    // the atlas repeats every map of a surface alike
    if (textures.hasAny && !GfIsClose(tiling, textures.uvScale, 1e-3)) return;

    textures.metallicPath = path;
    textures.sources.metallic = channel;
    textures.sources.metallicSRGB = srgb;
    if (!textures.hasAny) textures.uvScale = tiling;
    textures.hasAny = true;
  }

  /// Folds the inputs of a standard surface or OpenPBR surface the same way as a hand built graph.
  void Uber(HdMaterialNode const &node, bool openpbr)
  {
    auto t = [openpbr](const char *standard, const char *pbr) { return TfToken(openpbr ? pbr : standard); };
    const float base = Saturate(Scalar(node, t("base", "base_weight"), 1.0f));
    const GfVec3f color = Color(node, t("base_color", "base_color"), GfVec3f(0.8f), &textures.colorPath);
    const float metalness = Saturate(Scalar(node, t("metalness", "base_metalness"), 0.0f));
    const float transmission = Saturate(Scalar(node, t("transmission", "transmission_weight"), 0.0f));
    const float r = Scalar(node, t("specular_roughness", "specular_roughness"), openpbr ? 0.3f : 0.2f);
    const float coat = Saturate(Scalar(node, t("coat", "coat_weight"), 0.0f));
    const float ior = std::max(Scalar(node, t("specular_IOR", "specular_ior"), 1.5f), 1.0f);
    const float specular = Saturate(Scalar(node, t("specular", "specular_weight"), 1.0f));

    metal += color * (base * metalness);
    metalWeight += metalness;
    diffuse += color * (base * (1.0f - metalness));
    diffuseWeight += 1.0f - metalness;
    dielectric += GfVec3f(DielectricReflectance(ior) * specular + 0.04f * coat);
    namesSpecular = true;
    transmit += transmission * (1.0f - metalness);
    transmitTint += Color(node, t("transmission_color", "transmission_color"), GfVec3f(1.0f), nullptr)
                  * (transmission * (1.0f - metalness));
    Roughness(r, 1.0f);
    RoughnessMap(node, 1.0f, TfToken("specular_roughness"), false);
    MetalMap(node, t("metalness", "base_metalness"));
    Fuzz(Color(node, t("sheen_color", "fuzz_color"), GfVec3f(1.0f), nullptr)
           * Saturate(Scalar(node, t("sheen", "fuzz_weight"), 0.0f)),
         Scalar(node, t("sheen_roughness", "fuzz_roughness"), openpbr ? 0.5f : 0.3f));

    const float glow = Scalar(node, t("emission", "emission_luminance"), 0.0f);
    const GfVec3f glowColor = Color(node, t("emission_color", "emission_color"), GfVec3f(1.0f), &textures.emissivePath);

    // OpenPBR gives its glow in nits, and a thousand of them is about as bright as a lit white wall.
    emission += glowColor * (openpbr ? glow / 1000.0f : glow);
    Normal(node);

    // Standard surface gives its film in nanometers, and OpenPBR gives it in micrometers behind a weight.
    const float film = openpbr ? (Scalar(node, TfToken("thin_film_weight"), 0.0f) > 0.0f
                                    ? Scalar(node, TfToken("thin_film_thickness"), 0.5f) * 1000.0f
                                    : 0.0f)
                               : Scalar(node, TfToken("thin_film_thickness"), 0.0f);
    if (quiet == 0 && film > 0.0f) {
      filmThickness = film;
      filmIor = std::max(Scalar(node, t("thin_film_IOR", "thin_film_ior"), openpbr ? 1.4f : 1.5f), 1.0f);
      filmWeight = 1.0f;
    }
  }

  /// Returns whether a metal shares the surface with a diffuse lobe that owns the color map.
  bool MetalAside() const
  {
    return diffuseMap && !textures.colorPath.empty() && metalWeight > eps;
  }

  HdAkariSurfaceLook Look(float opacity) const
  {
    HdAkariSurfaceLook look;
    const float t = Saturate(transmit);
    // Metal and diffuse split by how much each reflects, not by their weights, so a dark diffuse under a bright metal
    // keeps both its dim diffuse and the metal's facing reflectance once they share one base color.
    const float total = std::max(metalWeight + diffuseWeight, eps);
    const GfVec3f diffusePart = diffuse / total;
    const GfVec3f metalPart = metal / total;
    const float metalLight = Brightness(metalPart), diffuseLight = Brightness(diffusePart);
    const float metallic = metalWeight > eps ? metalLight / std::max(metalLight + diffuseLight, eps) : 0.0f;

    // A metal beside a diffuse color map can't tint the map, so it reflects through the specular untinted.
    const bool aside = MetalAside();
    look.metallic = aside ? 0.0f : Saturate(metallic) * (1.0f - t);
    look.color = Saturate(diffusePart + metalPart);
    if (t > eps) look.color = Saturate(Mix(look.color, transmitTint / std::max(transmit, eps), t));

    // A dielectric reflects at most a quarter facing the eye, and the coat and base lobes together stay inside that. A
    // metal set aside adds its own facing reflectance on top and may go past that.
    const bool isKnown = namesSpecular || dielectric[0] + dielectric[1] + dielectric[2] > eps;
    const GfVec3f facing = isKnown ? dielectric : GfVec3f(0.04f);
    const GfVec3f reflects = aside ? dielectric + metal : facing;
    const float most = aside ? 1.0f : 0.25f;
    const float least = namesSpecular ? 0.0f : 0.02f;
    look.specular = GfVec3f(std::clamp(reflects[0], least, most),
                            std::clamp(reflects[1], least, most),
                            std::clamp(reflects[2], least, most));

    // A surface with only diffuse lobes reflects like chalk.
    look.roughness = roughnessWeight > eps ? Saturate(roughness / roughnessWeight) : 0.9f;
    look.opacity = Saturate(opacity) * (1.0f - t);
    look.emissive = emission;
    return look;
  }
};

/// Points the opacity at the picture that `input` reads, so torn cloth and leaves are cut out where it is dark. Returns
/// false when only a number drives it, or when the picture repeats another way than the surface's other maps.
bool CutsOut(HdMaterialNetwork const &network, HdMaterialNode const &node, TfToken const &input,
             HdAkariMaterialTextures &textures)
{
  static const TfToken kFile("file");

  HdMaterialNode const *image = Upstream(network, node, input);
  if (!image || !IsImage(Kind(*image))) return false;

  const std::string path = AssetParam(*image, kFile);
  const GfVec2f tiling = ImageTiling(network, *image);
  if (path.empty() || (textures.hasAny && !GfIsClose(tiling, textures.uvScale, 1e-3))) return false;

  textures.opacityPath = path;
  if (!textures.hasAny) textures.uvScale = tiling;
  textures.hasAny = true;
  return true;
}

}  // namespace

bool HdAkariApproximateMtlxSurface(HdMaterialNetwork const &original, HdMaterialNetwork const *originalDisplacement,
                                   HdAkariSurfaceLook &look, HdAkariMaterialTextures &textures,
                                   VtVec3fArray const *points, std::vector<float> *spatialMeans)
{
  const HdMaterialNetwork network = HdAkariBakePatterns(original);
  const HdMaterialNetwork heights = originalDisplacement ? HdAkariBakePatterns(*originalDisplacement) : HdMaterialNetwork();
  HdMaterialNetwork const *displacement = originalDisplacement ? &heights : nullptr;

  static const TfToken kBsdf("bsdf"), kEdf("edf"), kOpacity("opacity"), kGeometryOpacity("geometry_opacity"),
    kDisplacement("displacement"), kScale("scale"), kOpacityThreshold("opacityThreshold");

  for (HdMaterialNode const &node : network.nodes) {
    if (!TfStringStartsWith(node.identifier.GetString(), "ND_")) continue;
    const std::string kind = Kind(node);
    const bool surface = kind == "surface";
    const bool standard = kind == "standard_surface";
    const bool openpbr = kind == "open_pbr_surface";
    if (!surface && !standard && !openpbr) continue;

    Folder fold{network, textures};
    fold.points = points;
    float opacity = 1.0f;
    TfToken const &opacityInput = openpbr ? kGeometryOpacity : kOpacity;

    // Displacement carries the big shapes, like a tire's tread, so its height claims the normal map before any bump.
    if (displacement) {
      for (HdMaterialNode const &shader : displacement->nodes) {
        if (Kind(shader) != "displacement") continue;
        fold.Height(*displacement, shader, kDisplacement, fold.Scalar(shader, kScale, 1.0f) * Folder::bumpSlope);
      }
    }
    if (surface) {
      if (HdMaterialNode const *bsdf = Upstream(network, node, kBsdf)) fold.Bsdf(*bsdf, 1.0f);
      if (HdMaterialNode const *edf = Upstream(network, node, kEdf)) fold.Edf(*edf);
    } else {
      fold.Uber(node, openpbr);
    }
    const bool isCutOut = CutsOut(network, node, opacityInput, textures);
    if (!isCutOut) opacity = fold.Scalar(node, opacityInput, 1.0f);
    look = fold.Look(opacity);
    // at zero nothing is cut, and the surface fades with its map like mist
    if (isCutOut) look.opacityThreshold = std::max(fold.Scalar(node, kOpacityThreshold, 0.5f), kHdAkariPresence);
    if (spatialMeans) *spatialMeans = fold.spatialMeans;

    // The diffuse map covers only the share that its lobe holds once a metal beside it reflects through the specular.
    if (fold.MetalAside()) {
      const float share = Brightness(fold.diffuse);
      if (share > eps && share < 1.0f) {
        textures.sources.colorCorrect = true;
        textures.sources.colorExposure += std::log2(share);
      }
    }
    textures.sources.filmThickness = fold.filmThickness;
    textures.sources.filmIor = fold.filmIor;

    // A coated surface draws with its coat's roughness, and the base's roughness rides along in a code that the shading
    // reads back.
    if (fold.coated) {
      textures.sources.coatCode = HdAkariCoatCode(look.roughness, fold.flakes);
      look.roughness = Saturate(fold.coatRoughness);
      return true;
    }
    look.fuzz = Saturate(fold.fuzz);
    look.fuzzSpread = std::max(fold.fuzzRoughness, 0.0f);
    HdAkariSetFuzz(textures.sources, look.fuzz, look.fuzzSpread);

    // A roughness map only stands for the surface when its lobe carries most of the reflection, which a scratched coat
    // over metal does not. The atlas repeats every map of a surface the same number of times, so a map tiled its own
    // way would land wrong.
    const bool sameRepeat = !textures.hasAny || GfIsClose(fold.roughnessTiling, textures.uvScale, 1e-3);
    if (!fold.roughnessMap.empty() && sameRepeat && fold.roughnessMapWeight >= 0.5f * fold.roughnessWeight) {
      textures.roughnessPath = fold.roughnessMap;
      textures.sources.roughness = fold.roughnessChannel;
      textures.sources.roughnessRemap = fold.roughnessRemap;
      textures.sources.roughnessAlpha = fold.roughnessAlpha;
      textures.sources.roughnessSRGB = fold.roughnessSRGB;
      if (!textures.hasAny) textures.uvScale = fold.roughnessTiling;
      textures.hasAny = true;
    }
    return true;
  }
  return false;
}

PXR_NAMESPACE_CLOSE_SCOPE
