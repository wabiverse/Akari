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
#ifndef HDAKARI_TEXTURE_ATLAS_H
#define HDAKARI_TEXTURE_ATLAS_H

#if __has_include(<pxr/pxrns.h>)
# include <pxr/pxrns.h>
# include <Arch/swiftInterop.h>
# include <Gf/vec3f.h>
# include <Gf/vec4f.h>
# include <Sdf/path.h>
# include <Tf/sharedPtrRetainReleaseHelper.h>
#else
# include <pxr/pxr.h>
# include <HdAkari/swiftInterop.h>
# include <pxr/base/gf/vec3f.h>
# include <pxr/base/gf/vec4f.h>
# include <pxr/usd/sdf/path.h>
# include <HdAkari/sharedPtrRetainReleaseHelper.h>
#endif

#include "HdAkari/api.h"

#include <algorithm>
#include <climits>
#include <atomic>
#include <cstdint>
#include <future>
#include <condition_variable>
#include <mutex>
#include <string>
#include <unordered_map>
#include <vector>

PXR_NAMESPACE_OPEN_SCOPE

class HdSceneDelegate;

/// one material's region in the shared material atlas
struct HdAkariAtlasCell
{
  float u0 = 0.0f, v0 = 0.0f, u1 = 1.0f, v1 = 1.0f;   // atlas-space rect, [0,1].
  float tileU0 = 0.0f, tileV0 = 0.0f;                 // lowest UDIM tile's (u,v) origin.
  float tileUSpan = 1.0f, tileVSpan = 1.0f;           // tile-grid width/height covered.
  float opacityThreshold = 0.0f;                      // >0 means alpha-test/cutout, not blend.
  int constantIndex = -1;                             // untextured: its constants row, the rect unused.
  int rectIndex = -1;                                 // textured: the constants row holding its rect for the shaders.
};

/// the width of each step a packed uv uses to carry its cell row
inline constexpr int kAtlasUvStep = 4;

/// the number of steps along v before the row count moves to the next step along u
inline constexpr int kAtlasUvRows = 64;

/// the furthest a triangle may reach across its texture's tiles before its corners clamp
inline constexpr float kAtlasUvReach = float(kAtlasUvStep) - 1.0f;

/// the constants rows changed since the last drain, `count` from `first`.
struct HdAkariConstantRange
{
  int first = 0, count = 0;
};

/// a rect of the atlas baked since the last upload, in texels.
struct HdAkariAtlasRegion
{
  int x = 0, y = 0, width = 0, height = 0;
};

/// which component of each scalar texture feeds it, a UsdUVTexture's r, g, b or a output.
struct HdAkariScalarSources
{
  int roughness = 0, metallic = 0, opacity = 0;

  // the channel of the color texture that blends colorLow toward colorHigh, below zero the texture shows as it is
  int colorMask = -1;
  GfVec3f colorLow = GfVec3f(0.0f);
  GfVec3f colorHigh = GfVec3f(1.0f);

  // the texture's own color tinted by colorHigh where the mask is full, a decal that is its own mask
  bool colorHighTexture = false;

  // the metallic map reads one minus its channel, a dielectric decal over metal
  bool metallicInvert = false;

  // the roughness map's value goes through clamp(x * scale + offset, low, high), a materialx range or clamp after the image
  GfVec4f roughnessRemap = GfVec4f(1.0f, 0.0f, 0.0f, 1.0f);

  // the roughness map holds a materialx alpha, its square root is the roughness akari shades with
  bool roughnessAlpha = false;

  // data maps a materialx graph reads through a color image tagged srgb_texture, decoded to linear before they bake
  bool roughnessSRGB = false;
  bool metallicSRGB = false;
  bool normalSRGB = false;
  bool colorMaskSRGB = false;

  // the color map's own color space, srgb unless its graph tags it linear or acescg
  bool colorLinear = false;
  bool colorAcesCg = false;

  // the coat code holds the base roughness and flakes of a coated surface, zero means no coat
  int coatCode = 0;

  // the thin film thickness in nanometers and its index, a zero thickness means no film
  float filmThickness = 0.0f;
  float filmIor = 1.5f;

  // when this is above zero the normal texture is a height map, and this scales its slope per texel into the baked normal
  float normalHeight = 0.0f;

  // a materialx normalmap's scale, the tangent tilt of the normal texture grows or shrinks by it as it bakes
  float normalScale = 1.0f;

  // the number of quarter turns a place2d rotates the normal texture by
  int normalQuarterTurns = 0;

  // a materialx color correct over the color texture, applied in its own order as the texture bakes
  bool colorCorrect = false;
  float colorHue = 0.0f;
  float colorSaturation = 1.0f;
  float colorGamma = 1.0f;
  float colorLift = 0.0f;
  float colorGain = 1.0f;
  float colorContrast = 1.0f;
  float colorPivot = 0.5f;
  float colorExposure = 0.0f;
};

/// packs the base roughness and flake flag of a coated surface into one byte with a gap that survives block compression
inline int HdAkariCoatCode(float baseRoughness,
                           bool flakes)
{
  const int level = int(std::lround(std::clamp(baseRoughness, 0.0f, 1.0f) * 104.0f));
  return (flakes ? 136 : 16) + level;
}

/// applies a materialx color correct to a color the same way a texture bakes it
HDAKARI_API void HdAkariCorrectColor(GfVec3f &color,
                                     HdAkariScalarSources const &correct);

/// takes a linear acescg color to the linear rec.709 akari shades in, the bradford adapted matrix materialx uses
inline GfVec3f HdAkariAcesCgToRec709(GfVec3f const &c)
{
  return GfVec3f(1.7050509927f * c[0] - 0.6217921207f * c[1] - 0.0832588720f * c[2],
                 -0.1302564175f * c[0] + 1.1408047366f * c[1] - 0.0105483191f * c[2],
                 -0.0240033568f * c[0] - 0.1289689761f * c[1] + 1.1529723329f * c[2]);
}

/// whether a color space has the ap1 primaries acescg does, linear or with the srgb curve
inline bool HdAkariHasAp1Primaries(std::string const &space)
{
  return space == "acescg" || space == "lin_ap1" || space == "lin_ap1_scene" || space == "srgb_ap1"
      || space == "srgb_ap1_scene";
}

/// the mean of one channel of an image, 0.5 for one that can't be read, decoded from srgb first when asked
HDAKARI_API float HdAkariImageMean(std::string const &path, int channel, bool decodeSRGB = false);

/// the mean linear color of an image, the color a surface reads from far away, the fallback for one that can't be read
HDAKARI_API GfVec3f HdAkariImageMeanColor(std::string const &path, GfVec3f const &fallback = GfVec3f(0.18f),
                                          bool decodeSRGB = true);

/// bakes preview surface maps into shared rgba8 atlases, each material packed at its own texture size
class SWIFT_SHARED_REFERENCE(HdAkariTextureAtlasRetain, HdAkariTextureAtlasRelease)
HdAkariTextureAtlas
{
public:
  // the largest atlas side, which every metal device supports.
  static constexpr int kMaxTexturePixels = 16384;

  // the border inside each region so mips only sample their own region
  static constexpr int kCellPadding = 16;
  static constexpr int kMaxMipLevel = 3;

  // regions start and size on this, so every mip level stays on whole BC7 blocks.
  static constexpr int kRegionAlign = 4 << kMaxMipLevel;

  /// whether a prim has given this material a constants row yet.
  bool HasConstants(std::string const &materialKey)
  {
    std::lock_guard<std::mutex> lock(_mutex);
    return _constantIndex.count(materialKey) != 0;
  }

  /// packs every material the scene has at its texture's own size, before the first bake.
  void EnsureGridSized(HdSceneDelegate *sceneDelegate);

  /// finds or bakes on first use one material's atlas cell
  HdAkariAtlasCell GetOrBakeCell(std::string const &materialKey,
                                 std::string const &roughnessPath, float roughnessConst,
                                 std::string const &metallicPath, float metallicConst,
                                 std::string const &opacityPath, float opacityConst,
                                 float opacityThreshold,
                                 std::string const &colorPath, GfVec3f const &colorConst,
                                 std::string const &normalPath,
                                 std::string const &emissivePath, GfVec3f const &emissiveConst,
                                 HdAkariScalarSources const &sources = HdAkariScalarSources(),
                                 GfVec3f const &specularConst = GfVec3f(0.04f));

  /// rewrites an untextured material's constants row when its emission or opacity animates, false when there's nothing to do
  bool UpdateConstants(std::string const &materialKey, GfVec3f const *emissive, float const *opacity);

  /// rewrites an untextured material's row in place, false when it has none.
  bool UpdateConstantMaterial(std::string const &materialKey, GfVec3f const &color, float opacity, float roughness,
                              float metallic, float opacityThreshold, GfVec3f const &emissive,
                              GfVec3f const &specular = GfVec3f(0.04f));

  /// an untextured material's row, false when it has none.
  bool GetConstants(std::string const &materialKey, float *out);

  /// drops a material's cell, so its next use bakes it again.
  void ForgetCell(std::string const &materialKey);

  /// marks an untextured material's row with the ptex map its color streams from, one past its id.
  void SetConstantsPtexMap(std::string const &materialKey, int map);

  /// untextured materials read constants from a small float table by index instead of the atlas
  static constexpr int kConstantTexels = 4;

  int ConstantCount() const
  {
    std::lock_guard<std::mutex> lock(_mutex);
    return int(_constants.size() / (kConstantTexels * 4));
  }

  /// copies `count` rows from `first` into `dst`
  void CopyConstants(int first, int count, float *dst) const
  {
    std::lock_guard<std::mutex> lock(_mutex);
    const size_t row = kConstantTexels * 4;
    std::copy(_constants.begin() + first * row, _constants.begin() + (first + count) * row, dst);
  }

  /// the rows written since the last call, empty when none were.
  HdAkariConstantRange DrainDirtyConstants()
  {
    std::lock_guard<std::mutex> lock(_mutex);
    HdAkariConstantRange out;
    if (_constantsDirtyHi > _constantsDirtyLo) out = {_constantsDirtyLo, _constantsDirtyHi - _constantsDirtyLo};
    _constantsDirtyLo = INT_MAX;
    _constantsDirtyHi = INT_MIN;
    return out;
  }

  /// the film table holds at most this many thin films
  static constexpr int kMaxFilms = 31;

  /// the film codes are spaced this far apart so block compression never picks a neighboring film
  static constexpr int kFilmStep = 8;

  /// copies the film table rows into the destination, four floats a row starting with the empty row zero
  void CopyFilms(float *dst, int rows) const
  {
    std::lock_guard<std::mutex> lock(_mutex);
    if (rows <= 0) return;
    std::fill(dst, dst + size_t(rows) * 4, 0.0f);
    for (size_t i = 0; i < _films.size() / 2 && int(i) + 1 < rows; ++i) {
      dst[(i + 1) * 4 + 0] = _films[i * 2];
      dst[(i + 1) * 4 + 1] = _films[i * 2 + 1];
      dst[(i + 1) * 4 + 2] = 0.0f;
      dst[(i + 1) * 4 + 3] = 0.0f;
    }
  }

  /// bumps whenever a film joins the table
  int FilmRevision() const { return _filmRevision.load(std::memory_order_acquire); }

  /// true once new cells have been baked since the last call.
  bool ConsumeDirty() { return _dirty.exchange(false, std::memory_order_acq_rel); }

  /// whether baked cells or changed constants are waiting for the uploader, without taking them
  bool HasPendingUploads() const
  {
    if (_dirty.load(std::memory_order_acquire)) return true;
    std::lock_guard<std::mutex> lock(_mutex);
    return _constantsDirtyHi > _constantsDirtyLo;
  }

  /// hands the regions baked since the last call to the uploader, so the atlas never holds a full size copy
  int TakeBakedRegions();

  HdAkariAtlasRegion BakedRegion(int i) const;

  /// one taken region's texels for the material, color, normal or emissive atlas
  uint8_t const SWIFT_RETURNS_INDEPENDENT_VALUE *BakedPixels(int i, int atlas) const;

  /// frees the regions the uploader took once they're on the gpu.
  void ReleaseUploaded();

  int Width() const { return _width.load(std::memory_order_relaxed); }
  int Height() const { return _height.load(std::memory_order_relaxed); }

private:
  /// what a cell bakes from.
  struct BakeInputs
  {
    std::string roughnessPath, metallicPath, opacityPath, colorPath, normalPath, emissivePath;
    float roughnessConst = 0.0f, metallicConst = 0.0f, opacityConst = 1.0f, opacityThreshold = 0.0f;
    GfVec3f specularConst{0.04f};
    GfVec3f colorConst{0.0f}, emissiveConst{0.0f};
    int px0 = 0, py0 = 0, regionW = 0, regionH = 0, contentPx0 = 0, contentPy0 = 0, contentW = 0, contentH = 0;
    int tileMinU = INT_MAX, tileMinV = INT_MAX, tileMaxU = INT_MIN, tileMaxV = INT_MIN;
    HdAkariScalarSources sources;

    // the normal map's blue byte, which a shader rebuilds from the other two, carries the film code
    int filmCode = 0;
  };

  /// bakes a region into its own buffers and queues them for upload.
  void BakeRegion(BakeInputs const &in);
  /// writes one untextured material's row, the lock held.
  void WriteConstants(int index, GfVec3f const &color, float opacity, float roughness, float metallic,
                      float opacityThreshold, GfVec3f const &emissive, GfVec3f const &specular, int coatCode = 0,
                      int filmCode = 0);

  /// returns the film code byte for a material with the lock held, zero means no film
  int FilmCode(HdAkariScalarSources const &sources);
  void BakeChannel(uint8_t *target, int stride, int px0, int py0, int regionW, int regionH, int channelIndex,
                    std::string const &texPath, float fallbackConst,
                    int tileMinU, int tileMinV, int tileMaxU, int tileMaxV, int sourceChannel = 0,
                    bool invert = false, GfVec4f remap = GfVec4f(1.0f, 0.0f, 0.0f, 1.0f), bool squareRoot = false,
                    bool decodeSRGB = false);
  void BakeColorChannel(uint8_t *target, int stride, bool decodeSRGB,
                         int px0, int py0, int regionW, int regionH,
                         std::string const &texPath, GfVec3f const &fallbackConst,
                         int tileMinU, int tileMinV, int tileMaxU, int tileMaxV,
                         HdAkariScalarSources const *mask = nullptr, float heightSlope = 0.0f);

  mutable std::mutex _mutex;
  std::unordered_map<std::string, HdAkariAtlasCell> _cells;

  // materials currently being baked by some other thread.
  std::unordered_map<std::string, std::shared_future<HdAkariAtlasCell>> _pending;

  // each planned material's region, and the shelf later materials pack onto below them.
  std::unordered_map<std::string, HdAkariAtlasRegion> _plan;
  int _planCap = kMaxTexturePixels;
  int _shelfX = 0, _shelfY = 0, _shelfRowH = 0;
  bool _warnedFull = false;
  /// a baked region's texels for each of the four atlases, held only until uploaded.
  struct Baked
  {
    HdAkariAtlasRegion rect;
    std::vector<uint8_t> pixels[4];
  };

  std::vector<Baked> _baked;     // waiting for the uploader.
  std::vector<Baked> _uploading; // taken by the uploader.
  std::unordered_map<std::string, int> _constantIndex;
  std::vector<float> _constants;
  int _constantsDirtyLo = INT_MAX, _constantsDirtyHi = INT_MIN;

  // each film's thickness and index in slot order, slot one first
  std::vector<float> _films;
  std::atomic<int> _filmRevision{0};
  bool _warnedFilms = false;
  std::atomic<bool> _dirty{false};
  std::once_flag _sizeOnce;
  SdfPathVector _sizeMaterials;
  std::atomic<size_t> _sizeNext{0};
  std::atomic<size_t> _sizeTextured{0};

  // each textured material's key and native texture size, gathered for the plan.
  std::vector<std::pair<std::string, HdAkariAtlasRegion>> _sizeItems;
  size_t _sizeFinished = 0;
  std::atomic<bool> _sized{false};
  std::mutex _sizeMutex;
  std::condition_variable _sizeDone;
  std::atomic<int> _width{256};
  std::atomic<int> _height{256};
};

/// the rgba texels in each row of the atlas's constants table.
inline int HdAkariConstantTexels() { return HdAkariTextureAtlas::kConstantTexels; }

/// the most thin films the atlas's film table holds, past its empty row zero
inline int HdAkariMaxFilms() { return HdAkariTextureAtlas::kMaxFilms; }

/// the largest atlas side this device's memory allows, at most `kMaxTexturePixels`, set once before anything renders
HDAKARI_API void HdAkariSetAtlasSideLimit(int side);

PXR_NAMESPACE_CLOSE_SCOPE

inline void HdAkariTextureAtlasRetain(PXR_INTERNAL_NS::HdAkariTextureAtlas *atlas)
{
  PXR_INTERNAL_NS::Tf_SharedPtrRetainReleaseHelper<PXR_INTERNAL_NS::HdAkariTextureAtlas>::Retain(atlas);
}

inline void HdAkariTextureAtlasRelease(PXR_INTERNAL_NS::HdAkariTextureAtlas *atlas)
{
  PXR_INTERNAL_NS::Tf_SharedPtrRetainReleaseHelper<PXR_INTERNAL_NS::HdAkariTextureAtlas>::Release(atlas);
}

#endif // HDAKARI_TEXTURE_ATLAS_H
