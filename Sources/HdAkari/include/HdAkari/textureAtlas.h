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
#include "HdAkari/pxrSurface.h"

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

/// One material's region in the shared material atlas.
struct HdAkariAtlasCell
{
  float u0 = 0.0f, v0 = 0.0f, u1 = 1.0f, v1 = 1.0f;   // atlas-space rect, [0,1].
  float tileU0 = 0.0f, tileV0 = 0.0f;                 // lowest UDIM tile's (u,v) origin.
  float tileUSpan = 1.0f, tileVSpan = 1.0f;           // tile-grid width/height covered.
  float opacityThreshold = 0.0f;                      // >0 means alpha-test/cutout, not blend.
  int constantIndex = -1;                             // untextured: its constants row, the rect unused.
  int rectIndex = -1;                                 // textured: the constants row holding its rect for the shaders.
};

/// The width of each step that a packed UV uses to carry its cell row.
inline constexpr int kAtlasUvStep = 4;

/// The number of steps along v before the row count moves to the next step along u.
inline constexpr int kAtlasUvRows = 64;

/// The furthest a triangle may reach across its texture's tiles before its corners clamp.
inline constexpr float kAtlasUvReach = float(kAtlasUvStep) - 1.0f;

/// The constants rows changed since the last drain, which are `count` rows starting at `first`.
struct HdAkariConstantRange
{
  int first = 0, count = 0;
};

/// A rect of the atlas baked since the last upload, in texels.
struct HdAkariAtlasRegion
{
  int x = 0, y = 0, width = 0, height = 0;
};

/// Which component of each scalar texture feeds it, as a UsdUVTexture's r, g, b or a output.
struct HdAkariScalarSources
{
  int roughness = 0, metallic = 0, opacity = 0;

  // The channel of the color texture that blends colorLow toward colorHigh. Below zero, the texture shows as it is.
  int colorMask = -1;
  GfVec3f colorLow = GfVec3f(0.0f);
  GfVec3f colorHigh = GfVec3f(1.0f);

  // The texture's own color is tinted by colorHigh where the mask is full, for a decal that is its own mask.
  bool colorHighTexture = false;

  // The metallic map reads one minus its channel, for a dielectric decal over metal.
  bool metallicInvert = false;

  // The roughness map's value goes through clamp(x * scale + offset, low, high), for a MaterialX range or clamp after
  // the image.
  GfVec4f roughnessRemap = GfVec4f(1.0f, 0.0f, 0.0f, 1.0f);

  // The roughness map holds a MaterialX alpha, and its square root is the roughness that Akari shades with.
  bool roughnessAlpha = false;

  // Data maps that a MaterialX graph reads through a color image tagged srgb_texture, which are decoded to linear
  // before they bake.
  bool roughnessSRGB = false;
  bool metallicSRGB = false;
  bool normalSRGB = false;
  bool colorMaskSRGB = false;

  // The color map's own color space, which is sRGB unless its graph tags it linear or ACEScg.
  bool colorLinear = false;
  bool colorAcesCg = false;

  // The coat code holds the base roughness and flakes of a coated surface, or marks a cloth. Zero means it is
  // neither.
  int coatCode = 0;

  // The thin film thickness in nanometers and its index. A zero thickness means there is no film.
  float filmThickness = 0.0f;
  float filmIor = 1.5f;

  // The color a cloth's fibers light up in, and how far in from its edges they do, as a sheen's roughness or below zero
  // the cone of standing hairs in radians. A cloth has no thin film.
  GfVec3f fuzz = GfVec3f(0.0f);
  float fuzzSpread = 0.5f;

  // How glass bends and reflects, as HdAkariGlassCode packs it, or zero when it is not glass or takes the default.
  float glass = 0.0f;

  // The separate lobes of a PxrSurface, whose fuzz is one of them.
  HdAkariLobes lobes;

  // When this is above zero, the normal texture is a height map, and this scales its slope per texel into the baked
  // normal.
  float normalHeight = 0.0f;

  // A MaterialX normalmap's scale. The tangent tilt of the normal texture grows or shrinks by it as it bakes.
  float normalScale = 1.0f;

  // The number of quarter turns that a place2d rotates the normal texture by.
  int normalQuarterTurns = 0;

  // A MaterialX color correct over the color texture, applied in its own order as the texture bakes.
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

/// Packs the base roughness and flake flag of a coated surface into one byte, with a gap that survives block
/// compression.
inline int HdAkariCoatCode(float baseRoughness,
                           bool flakes)
{
  const int level = int(std::lround(std::clamp(baseRoughness, 0.0f, 1.0f) * 104.0f));
  return (flakes ? 136 : 16) + level;
}

/// The coat code of a cloth, which is above every coat. Its fuzz is in the film table.
constexpr int HdAkariClothCode = 252;

/// Gives a surface a cloth's fuzz, or none when the color is black.
inline void HdAkariSetFuzz(HdAkariScalarSources &sources,
                           GfVec3f const &color,
                           float spread)
{
  const bool shows = std::max({color[0], color[1], color[2]}) > 0.004f;
  sources.coatCode = shows ? HdAkariClothCode : 0;
  sources.fuzz = shows ? color : GfVec3f(0.0f);
  sources.fuzzSpread = spread < 0.0f ? spread : std::clamp(spread, 0.15f, 1.0f);
}

/// Applies a MaterialX color correct to a color the same way a texture bakes it.
HDAKARI_API void HdAkariCorrectColor(GfVec3f &color,
                                     HdAkariScalarSources const &correct);

/// Takes a linear ACEScg color to the linear Rec.709 that Akari shades in, using the Bradford adapted matrix that
/// MaterialX uses.
inline GfVec3f HdAkariAcesCgToRec709(GfVec3f const &c)
{
  return GfVec3f(1.7050509927f * c[0] - 0.6217921207f * c[1] - 0.0832588720f * c[2],
                 -0.1302564175f * c[0] + 1.1408047366f * c[1] - 0.0105483191f * c[2],
                 -0.0240033568f * c[0] - 0.1289689761f * c[1] + 1.1529723329f * c[2]);
}

/// Returns whether a color space has the AP1 primaries that ACEScg has, either linear or with the sRGB curve.
inline bool HdAkariHasAp1Primaries(std::string const &space)
{
  return space == "acescg" || space == "lin_ap1" || space == "lin_ap1_scene" || space == "srgb_ap1"
      || space == "srgb_ap1_scene";
}

/// Reads an image as floats from its bottom row up, taking it out of sRGB when asked.
HDAKARI_API bool HdAkariReadImage(std::string const &path, bool decodeSRGB, std::vector<float> &pixels, int &width,
                                  int &height, int &comps);

/// Returns the mean of one channel of an image, or 0.5 for an image that can't be read. It is decoded from sRGB first
/// when asked.
HDAKARI_API float HdAkariImageMean(std::string const &path, int channel, bool decodeSRGB = false);

/// Returns the mean linear color of an image, which is the color a surface reads as from far away, or the fallback for
/// an image that can't be read.
HDAKARI_API GfVec3f HdAkariImageMeanColor(std::string const &path, GfVec3f const &fallback = GfVec3f(0.18f),
                                          bool decodeSRGB = true);

/// Lets go of everything that was painted, so that pictures are read from their files again.
HDAKARI_API void HdAkariForgetPaint();

/// Bakes preview surface maps into shared RGBA8 atlases, with each material packed at its own texture size.
class SWIFT_SHARED_REFERENCE(HdAkariTextureAtlasRetain, HdAkariTextureAtlasRelease)
HdAkariTextureAtlas
{
public:
  // The largest atlas side, which every Metal device supports.
  static constexpr int kMaxTexturePixels = 16384;

  // The border inside each region, so mips only sample their own region.
  static constexpr int kCellPadding = 16;
  static constexpr int kMaxMipLevel = 3;

  // Regions start and are sized on multiples of this, so every mip level stays on whole BC7 blocks.
  static constexpr int kRegionAlign = 4 << kMaxMipLevel;

  /// Returns whether a prim has given this material a constants row yet.
  bool HasConstants(std::string const &materialKey)
  {
    std::lock_guard<std::mutex> lock(_mutex);
    return _constantIndex.count(materialKey) != 0;
  }

  /// Packs every material that the scene has at its texture's own size, before the first bake.
  void EnsureGridSized(HdSceneDelegate *sceneDelegate);

  /// Finds one material's atlas cell, or bakes it on first use.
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

  /// Rewrites an untextured material's constants row when its emission or opacity animates. Returns false when there's
  /// nothing to do.
  bool UpdateConstants(std::string const &materialKey, GfVec3f const *emissive, float const *opacity);

  /// Rewrites an untextured material's row in place. Returns false when it has none.
  bool UpdateConstantMaterial(std::string const &materialKey, GfVec3f const &color, float opacity, float roughness,
                              float metallic, float opacityThreshold, GfVec3f const &emissive,
                              GfVec3f const &specular, HdAkariScalarSources const &sources);

  /// Reads the values that a textured material last baked with into the same places as an untextured material's row.
  /// Returns false when it has none.
  bool GetBakedConstants(std::string const &materialKey, float *out) const;

  /// Returns the cell a material has now, which has no rows when it has none.
  HdAkariAtlasCell FindCell(std::string const &materialKey) const;

  /// Reads an untextured material's row. Returns false when it has none.
  bool GetConstants(std::string const &materialKey, float *out);

  /// Takes RGBA8 texels painted onto a picture, and bakes them again wherever a material reads it. The picture counts
  /// from now on in place of its file, so the first texels for it must cover all of it. `rect` and the texels count
  /// from the picture's top row down.
  void Paint(std::string const &path, uint8_t const *texels, int width, int height, HdAkariAtlasRegion const &rect);

  /// Drops a material's cell, so its next use bakes it again.
  void ForgetCell(std::string const &materialKey);

  /// Marks an untextured material's row with the Ptex map that its color streams from, stored as one past its id.
  void SetConstantsPtexMap(std::string const &materialKey, int map);

  /// Untextured materials read constants from a small float table by index instead of the atlas.
  static constexpr int kConstantTexels = 4;

  int ConstantCount() const
  {
    std::lock_guard<std::mutex> lock(_mutex);
    return int(_constants.size() / (kConstantTexels * 4));
  }

  /// Copies `count` rows from `first` into `dst`.
  void CopyConstants(int first, int count, float *dst) const
  {
    std::lock_guard<std::mutex> lock(_mutex);
    const size_t row = kConstantTexels * 4;
    std::copy(_constants.begin() + first * row, _constants.begin() + (first + count) * row, dst);
  }

  /// Returns the rows written since the last call, or an empty range when none were.
  HdAkariConstantRange DrainDirtyConstants()
  {
    std::lock_guard<std::mutex> lock(_mutex);
    HdAkariConstantRange out;
    if (_constantsDirtyHi > _constantsDirtyLo) out = {_constantsDirtyLo, _constantsDirtyHi - _constantsDirtyLo};
    _constantsDirtyLo = INT_MAX;
    _constantsDirtyHi = INT_MIN;
    return out;
  }

  /// The film table holds at most this many thin films, cloths and sets of PxrSurface lobes.
  static constexpr int kMaxFilms = 254;

  /// A textured material holds its film code in a byte of its texels, which only reaches this many of them.
  static constexpr int kMaxTexturedFilms = 31;

  /// The film codes are spaced this far apart, so block compression never picks a neighboring film.
  static constexpr int kFilmStep = 8;

  /// Copies the film table into the destination as an image. Each film is a column, from the empty column zero on, with
  /// four floats for each of its lobe rows.
  void CopyFilms(float *dst, int columns) const
  {
    std::lock_guard<std::mutex> lock(_mutex);
    if (columns <= 0) return;

    std::fill(dst, dst + size_t(columns) * HdAkariLobes::kRows * 4, 0.0f);
    for (size_t i = 0; i < _films.size() && int(i) + 1 < columns; ++i) {
      for (size_t row = 0; row < HdAkariLobes::kRows; ++row) {
        GfVec4f const &texel = _films[i].rows[row];
        std::copy(texel.data(), texel.data() + 4, dst + (row * size_t(columns) + i + 1) * 4);
      }
    }
  }

  /// Bumped whenever a film joins the table or changes in it.
  int FilmRevision() const { return _filmRevision.load(std::memory_order_acquire); }

  /// Returns true once new cells have been baked since the last call.
  bool ConsumeDirty() { return _dirty.exchange(false, std::memory_order_acq_rel); }

  /// Returns whether baked cells or changed constants are waiting for the uploader, without taking them.
  bool HasPendingUploads() const
  {
    if (_dirty.load(std::memory_order_acquire)) return true;
    std::lock_guard<std::mutex> lock(_mutex);
    return _constantsDirtyHi > _constantsDirtyLo;
  }

  /// Hands the regions baked since the last call to the uploader, so the atlas never holds a full size copy.
  int TakeBakedRegions();

  HdAkariAtlasRegion BakedRegion(int i) const;

  /// Returns one taken region's texels for the material, color, normal or emissive atlas.
  uint8_t const SWIFT_RETURNS_INDEPENDENT_VALUE *BakedPixels(int i, int atlas) const;

  /// Frees the regions that the uploader took once they're on the GPU.
  void ReleaseUploaded();

  int Width() const { return _width.load(std::memory_order_relaxed); }
  int Height() const { return _height.load(std::memory_order_relaxed); }

private:
  /// What a cell bakes from.
  struct BakeInputs
  {
    std::string roughnessPath, metallicPath, opacityPath, colorPath, normalPath, emissivePath;
    float roughnessConst = 0.0f, metallicConst = 0.0f, opacityConst = 1.0f, opacityThreshold = 0.0f;
    GfVec3f specularConst{0.04f};
    GfVec3f colorConst{0.0f}, emissiveConst{0.0f};
    int px0 = 0, py0 = 0, regionW = 0, regionH = 0, contentPx0 = 0, contentPy0 = 0, contentW = 0, contentH = 0;
    int tileMinU = INT_MAX, tileMinV = INT_MAX, tileMaxU = INT_MIN, tileMaxV = INT_MIN;
    HdAkariScalarSources sources;

    // The normal map's blue byte, which a shader rebuilds from the other two, carries the film code.
    int filmCode = 0;

    // The material that the region belongs to.
    std::string key;

    // Which of the four atlases it bakes into, one bit each, and the part of the picture it bakes when it isn't all of
    // it.
    unsigned atlases = 0xf;
    HdAkariAtlasRegion part;
  };

  /// A textured material's place in the atlas, kept so its rect and texels can be written again when the atlas grows.
  struct Placed
  {
    BakeInputs in;
    int rectIndex = -1;
    bool udim = false;
    bool baked = false;
    bool uploaded = false;
  };

  /// Finds room for a material that the plan never saw, growing the atlas up to its limit. The lock must be held.
  bool PlaceLate(std::pair<int, int> const &size, HdAkariAtlasRegion &region);

  /// Writes the constants row that the shaders find a material's rect in. The lock must be held.
  void WriteRect(Placed const &placed);

  /// Returns which atlases a picture shows in for a bake, one bit each.
  static unsigned AtlasesReading(BakeInputs const &in, std::string const &picture);

  /// Cuts a bake down to the blocks around `rect`, which counts from the picture's bottom row up. A bake that resizes
  /// its picture, or that looks at the texels around each one, stays whole.
  static BakeInputs PaintedPart(BakeInputs in, int width, int height, HdAkariAtlasRegion const &rect);

  /// Bakes a region into its own buffers and queues them for upload.
  void BakeRegion(BakeInputs const &in);
  /// Writes one untextured material's row. The lock must be held.
  void WriteConstants(int index, GfVec3f const &color, float opacity, float roughness, float metallic,
                      float opacityThreshold, GfVec3f const &emissive, GfVec3f const &specular, int coatCode = 0,
                      int filmCode = 0, float glass = 0.0f);

  /// Returns the film code for a material, with the lock held. Zero means there is no film.
  int FilmCode(std::string const &materialKey, HdAkariScalarSources const &sources, bool textured);

  /// Returns the slot that a new film goes in, reusing `mine` or another that no material holds, or below zero when none
  /// is free. Untextured materials leave the first slots to the textured ones while they can. The lock must be held.
  int FreeFilmSlot(int mine, bool textured) const;

  /// Returns whether two bakes would leave the same texels in the same place.
  static bool SameBake(BakeInputs const &a, BakeInputs const &b);

  void BakeChannel(uint8_t *target, int stride, int px0, int py0, int regionW, int regionH, int channelIndex,
                    std::string const &texPath, float fallbackConst,
                    int tileMinU, int tileMinV, int tileMaxU, int tileMaxV, int sourceChannel = 0,
                    bool invert = false, GfVec4f remap = GfVec4f(1.0f, 0.0f, 0.0f, 1.0f), bool squareRoot = false,
                    bool decodeSRGB = false, HdAkariAtlasRegion const &part = HdAkariAtlasRegion());
  void BakeColorChannel(uint8_t *target, int stride, bool decodeSRGB,
                         int px0, int py0, int regionW, int regionH,
                         std::string const &texPath, GfVec3f const &fallbackConst,
                         int tileMinU, int tileMinV, int tileMaxU, int tileMaxV,
                         HdAkariScalarSources const *mask = nullptr, float heightSlope = 0.0f,
                         HdAkariAtlasRegion const &part = HdAkariAtlasRegion());

  mutable std::mutex _mutex;
  std::unordered_map<std::string, HdAkariAtlasCell> _cells;

  // Materials currently being baked by some other thread.
  std::unordered_map<std::string, std::shared_future<HdAkariAtlasCell>> _pending;

  // Each planned material's region, and the shelf below them that later materials pack onto.
  std::unordered_map<std::string, HdAkariAtlasRegion> _plan;
  int _planCap = kMaxTexturePixels;
  int _shelfX = 0, _shelfY = 0, _shelfRowH = 0;

  // Where the late shelf's rows start from the left. It moves right when the atlas can only widen.
  int _shelfLeft = 0;
  std::unordered_map<std::string, Placed> _placed;

  // Set when the atlas grew since the last upload, since its new storage needs every cell again.
  bool _grew = false;

  // Set once a mesh holds atlas UVs of its own rather than a row, which pins the atlas to its size.
  bool _pinned = false;
  bool _warnedFull = false;
  /// A baked region's texels for each of the four atlases, held only until they are uploaded.
  struct Baked
  {
    HdAkariAtlasRegion rect;
    std::string key;
    std::vector<uint8_t> pixels[4];
  };

  std::vector<Baked> _baked;     // waiting for the uploader.
  std::vector<Baked> _uploading; // taken by the uploader.
  std::unordered_map<std::string, int> _constantIndex;
  std::vector<float> _constants;
  int _constantsDirtyLo = INT_MAX, _constantsDirtyHi = INT_MIN;

  // The films in slot order, with slot one first. A thin film keeps its thickness and index in the first row.
  std::vector<HdAkariLobes> _films;

  // The slot each material's film is in, so an edit can write over its own and a slot is free once nothing holds it.
  std::unordered_map<std::string, int> _filmSlots;
  std::atomic<int> _filmRevision{0};
  bool _warnedFilms = false;
  std::atomic<bool> _dirty{false};
  std::once_flag _sizeOnce;
  SdfPathVector _sizeMaterials;
  std::atomic<size_t> _sizeNext{0};
  std::atomic<size_t> _sizeTextured{0};

  // Each textured material's key and native texture size, gathered for the plan.
  std::vector<std::pair<std::string, HdAkariAtlasRegion>> _sizeItems;
  size_t _sizeFinished = 0;
  std::atomic<bool> _sized{false};
  std::mutex _sizeMutex;
  std::condition_variable _sizeDone;
  std::atomic<int> _width{256};
  std::atomic<int> _height{256};
};

/// The RGBA texels in each row of the atlas's constants table.
inline int HdAkariConstantTexels() { return HdAkariTextureAtlas::kConstantTexels; }

/// The most thin films that the atlas's film table holds, past its empty row zero.
inline int HdAkariMaxFilms() { return HdAkariTextureAtlas::kMaxFilms; }
inline int HdAkariFilmRows() { return HdAkariLobes::kRows; }

/// The largest atlas side that this device's memory allows, at most `kMaxTexturePixels`. It is set once before anything
/// renders.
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
