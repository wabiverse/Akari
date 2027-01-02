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
# include <Ar/asset.h>
# include <Ar/resolvedPath.h>
# include <Ar/resolver.h>
# include <Hd/material.h>
# include <Hd/mesh.h>
# include <Hd/renderIndex.h>
# include <Hd/sceneDelegate.h>
# include <Hio/image.h>
# include <Hio/types.h>
# include <Tf/pathUtils.h>
# include <Work/loops.h>
# include <Work/withScopedParallelism.h>
#else
# include <pxr/pxr.h>
# include <pxr/usd/ar/asset.h>
# include <pxr/usd/ar/resolvedPath.h>
# include <pxr/usd/ar/resolver.h>
# include <pxr/imaging/hd/material.h>
# include <pxr/imaging/hd/mesh.h>
# include <pxr/imaging/hd/renderIndex.h>
# include <pxr/imaging/hd/sceneDelegate.h>
# include <pxr/imaging/hio/image.h>
# include <pxr/imaging/hio/types.h>
# include <pxr/base/tf/pathUtils.h>
# include <pxr/base/work/loops.h>
# include <pxr/base/work/withScopedParallelism.h>
#endif

#include <atomic>
#include "HdAkari/mtlxPattern.h"
#include "HdAkari/textureAtlas.h"
#include "HdAkari/materialBinding.h"
#include "HdAkari/akariImaging.h" // swift to c++ interop, see `Sources/AkariImaging`

#include <nanocolor/nanocolor.h>

#include <algorithm>
#include <array>
#include <climits>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <cstring>
#include <initializer_list>
#include <filesystem>
#include <iterator>
#include <tuple>
#include <unordered_map>
#include <unordered_set>
#include <utility>
#include <vector>

PXR_NAMESPACE_OPEN_SCOPE

namespace {

/// The largest atlas side, held below the most that Metal allows on devices without the memory for it.
std::atomic<int> atlasSideLimit{HdAkariTextureAtlas::kMaxTexturePixels};

/// Counts the films of every atlas together, so the table of one scene never passes for the table of the one before it.
std::atomic<int> filmRevisions{0};

}

void HdAkariSetAtlasSideLimit(int side)
{
  atlasSideLimit.store(std::clamp(side, 1024, HdAkariTextureAtlas::kMaxTexturePixels), std::memory_order_relaxed);
}

namespace {

/// Empty atlas space reads fully opaque, so filtering into it never dithers an opaque material.
void AssignMaterialPixels(std::vector<uint8_t> &pixels, size_t size)
{
  pixels.assign(size, uint8_t(0));
  for (size_t i = size_t(AkariImaging::Atlas::physicalChannel(2)); i < size; i += 4) pixels[i] = 255;
}

/// Returns whether the asset resolver can open the asset, so package paths like `a.usdz[b.png]` resolve too.
bool AssetExists(std::string const &path)
{
  return ArGetResolver().OpenAsset(ArResolvedPath(path)) != nullptr;
}

/// Finds every UDIM tile that exists on disk for a templated path.
std::vector<std::pair<int, int>> DiscoverUdimTiles(std::string const &templatePath)
{
  std::vector<std::pair<int, int>> tiles;
  if (templatePath.empty()) return tiles;

  const auto pos = templatePath.find("<UDIM>");
  if (pos == std::string::npos) {
    if (HdAkariIsPattern(templatePath) || AssetExists(templatePath)) tiles.push_back({0, 0});
    return tiles;
  }

  const std::filesystem::path full(templatePath);
  const std::string dir = full.parent_path().string();
  const std::string prefix = std::filesystem::path(templatePath.substr(0, pos)).filename().string();
  const std::string suffix = templatePath.substr(pos + 6);

  std::error_code ec;
  for (auto const &entry : std::filesystem::directory_iterator(dir, ec)) {
    if (ec) break;

    const std::string name = entry.path().filename().string();
    if (name.size() < prefix.size() + suffix.size() + 4) continue;
    if (name.compare(0, prefix.size(), prefix) != 0) continue;
    if (name.compare(name.size() - suffix.size(), suffix.size(), suffix) != 0) continue;

    const std::string tileStr = name.substr(prefix.size(), 4);
    if (tileStr.size() != 4 || !std::all_of(tileStr.begin(), tileStr.end(), ::isdigit)) continue;

    const int tileNum = std::stoi(tileStr);
    if (tileNum < 1001) continue;

    tiles.push_back({(tileNum - 1001) % 10, (tileNum - 1001) / 10});
  }

  return tiles;
}

/// Converts a texel of raw bytes into `nComp` floats, decoding sRGB to linear when asked.
void ConvertTexelToFloat(uint8_t const *raw, HioType type, int nComp, bool decodeSRGB, float *out)
{
  switch (type) {
    case HioTypeUnsignedByte:
      for (int c = 0; c < nComp; ++c) out[c] = float(raw[c]) / 255.0f;
      return;
    case HioTypeUnsignedByteSRGB:
      for (int c = 0; c < nComp; ++c) {
        float v = float(raw[c]) / 255.0f;

        // Alpha stays linear.
        if (decodeSRGB && c < 3) {
          v = v <= 0.04045f ? v / 12.92f : std::pow((v + 0.055f) / 1.055f, 2.4f);
        }

        out[c] = v;
      }

      return;
    case HioTypeSignedByte:
      for (int c = 0; c < nComp; ++c) {
        out[c] = std::max(float(reinterpret_cast<int8_t const *>(raw)[c]) / 127.0f, -1.0f);
      }

      return;
    case HioTypeUnsignedShort: {
      auto const *p = reinterpret_cast<uint16_t const *>(raw);
      for (int c = 0; c < nComp; ++c) out[c] = float(p[c]) / 65535.0f;
      return;
    }
    case HioTypeSignedShort: {
      auto const *p = reinterpret_cast<int16_t const *>(raw);
      for (int c = 0; c < nComp; ++c) out[c] = std::max(float(p[c]) / 32767.0f, -1.0f);
      return;
    }
    case HioTypeUnsignedInt: {
      auto const *p = reinterpret_cast<uint32_t const *>(raw);
      for (int c = 0; c < nComp; ++c) out[c] = float(double(p[c]) / 4294967295.0);
      return;
    }
    case HioTypeInt: {
      auto const *p = reinterpret_cast<int32_t const *>(raw);
      for (int c = 0; c < nComp; ++c) out[c] = float(p[c]);
      return;
    }
    case HioTypeHalfFloat: {
      auto const *p = reinterpret_cast<uint16_t const *>(raw);
      for (int c = 0; c < nComp; ++c) {
        const uint16_t h = p[c];
        const uint32_t sign = uint32_t(h & 0x8000) << 16;
        const uint32_t exp = (h >> 10) & 0x1F;
        uint32_t mant = h & 0x3FF;
        uint32_t bits;

        if (exp == 0) {
          if (mant == 0) {
            bits = sign;
          } else {
            // A subnormal half becomes a normalized float.
            int shift = 0;
            while ((mant & 0x400) == 0) { mant <<= 1; ++shift; }
            mant &= 0x3FF;
            const uint32_t fexp = uint32_t(127 - 15 - shift + 1);
            bits = sign | (fexp << 23) | (mant << 13);
          }
        } else if (exp == 0x1F) {
          bits = sign | 0x7F800000u | (mant << 13); // inf or nan
        } else {
          bits = sign | ((exp - 15 + 127) << 23) | (mant << 13);
        }

        float f;
        std::memcpy(&f, &bits, sizeof(f));
        out[c] = f;
      }

      return;
    }
    case HioTypeFloat:
      std::memcpy(out, raw, sizeof(float) * size_t(nComp));
      return;
    case HioTypeDouble: {
      auto const *p = reinterpret_cast<double const *>(raw);
      for (int c = 0; c < nComp; ++c) out[c] = float(p[c]);
      return;
    }
    default:
      for (int c = 0; c < nComp; ++c) out[c] = 0.0f;
      return;
  }
}

/// Fills a rect of one semantic channel with a constant.
void FillChannelRect(uint8_t *pixels, int width, int x0, int y0, int w, int h, int channel, float value)
{
  const uint8_t byte = AkariImaging::Atlas::quantize(value);
  const size_t phys = size_t(AkariImaging::Atlas::physicalChannel(channel));

  for (int y = 0; y < h; ++y) {
    for (int x = 0; x < w; ++x) pixels[(size_t(y0 + y) * width + size_t(x0 + x)) * 4 + phys] = byte;
  }
}

/// Fills a rect of a color atlas with a constant RGB and full alpha. Applies a MaterialX color correct, with hue and
/// saturation turned in HSV, then gamma, lift, gain, contrast and exposure.
void CorrectColor(GfVec3f &c, HdAkariScalarSources const &cc)
{
  // Convert into HSV.
  const float maxc = std::max(c[0], std::max(c[1], c[2]));
  const float minc = std::min(c[0], std::min(c[1], c[2]));
  const float delta = maxc - minc;
  float h = 0.0f;
  if (delta > 1e-6f) {
    if (maxc == c[0]) h = (c[1] - c[2]) / delta;
    else if (maxc == c[1]) h = 2.0f + (c[2] - c[0]) / delta;
    else h = 4.0f + (c[0] - c[1]) / delta;
    h /= 6.0f;
  }
  float s = maxc > 1e-6f ? delta / maxc : 0.0f;
  const float v = maxc;

  h = h + cc.colorHue;
  h -= std::floor(h);
  s = std::clamp(s * cc.colorSaturation, 0.0f, 1.0f);

  // Convert back to RGB.
  const float sector = h * 6.0f;
  const int i = int(std::floor(sector)) % 6;
  const float f = sector - std::floor(sector);
  const float p = v * (1.0f - s), q = v * (1.0f - s * f), t = v * (1.0f - s * (1.0f - f));
  switch (i) {
    case 0: c = GfVec3f(v, t, p); break;
    case 1: c = GfVec3f(q, v, p); break;
    case 2: c = GfVec3f(p, v, t); break;
    case 3: c = GfVec3f(p, q, v); break;
    case 4: c = GfVec3f(t, p, v); break;
    default: c = GfVec3f(v, p, q); break;
  }

  const float exposure = std::exp2(cc.colorExposure);
  for (int k = 0; k < 3; ++k) {
    float x = std::pow(std::max(c[k], 0.0f), 1.0f / std::max(cc.colorGamma, 1e-4f));
    x = x * (1.0f - cc.colorLift) + cc.colorLift;
    x *= cc.colorGain;
    x = (x - cc.colorPivot) * cc.colorContrast + cc.colorPivot;
    c[k] = std::max(x * exposure, 0.0f);
  }
}

void FillColorRect(uint8_t *pixels, int width, int x0, int y0, int w, int h, GfVec3f const &color)
{
  const uint8_t r = AkariImaging::Atlas::quantize(color[0]), g = AkariImaging::Atlas::quantize(color[1]),
                b = AkariImaging::Atlas::quantize(color[2]);
  const size_t pr = size_t(AkariImaging::Atlas::physicalChannel(0)), pb = size_t(AkariImaging::Atlas::physicalChannel(2));

  for (int y = 0; y < h; ++y) {
    for (int x = 0; x < w; ++x) {
      uint8_t *px = pixels + (size_t(y0 + y) * width + size_t(x0 + x)) * 4;
      px[pr] = r;
      px[1] = g;
      px[pb] = b;
      px[3] = 255;
    }
  }
}

/// Copies a region's baked interior out into its padding ring, so mips never bleed between neighbours.
void FillBorderRect(uint8_t *pixels, int width, int height, int cx0, int cy0, int cw, int ch)
{
  const int cx1 = cx0 + cw, cy1 = cy0 + ch;
  if (cw <= 0 || ch <= 0) return;

  for (int py = 0; py < height; ++py) {
    const int sy = std::clamp(py, cy0, cy1 - 1);
    for (int px = 0; px < width; ++px) {
      if (px >= cx0 && px < cx1 && py >= cy0 && py < cy1) continue;

      const int sx = std::clamp(px, cx0, cx1 - 1);
      std::memcpy(pixels + (size_t(py) * width + size_t(px)) * 4, pixels + (size_t(sy) * width + size_t(sx)) * 4, 4);
    }
  }
}

/// Grows the RGB of opaque texels `passes` deep into the transparent ones around them, leaving alpha as baked.
void DilateUnderAlpha(uint8_t const *material, std::initializer_list<uint8_t *> buffers, int stride,
                      int x0, int y0, int w, int h, int passes)
{
  const size_t opacity = size_t(AkariImaging::Atlas::physicalChannel(2));

  std::vector<uint8_t> solid(size_t(w) * size_t(h));
  size_t hollow = 0;
  for (int y = 0; y < h; ++y) {
    for (int x = 0; x < w; ++x) {
      solid[size_t(y) * w + x] = material[(size_t(y0 + y) * stride + size_t(x0 + x)) * 4 + opacity] != 0;
      hollow += solid[size_t(y) * w + x] == 0;
    }
  }

  if (hollow == 0 || hollow == solid.size()) return;

  std::vector<uint8_t> next = solid;
  std::vector<int> source(solid.size(), -1);
  for (int pass = 0; pass < passes; ++pass) {
    bool grew = false;
    for (int y = 0; y < h; ++y) {
      for (int x = 0; x < w; ++x) {
        const size_t i = size_t(y) * w + x;
        if (solid[i]) continue;

        int from = -1;
        if (x > 0 && solid[i - 1]) from = int(i - 1);
        else if (x + 1 < w && solid[i + 1]) from = int(i + 1);
        else if (y > 0 && solid[i - w]) from = int(i - w);
        else if (y + 1 < h && solid[i + w]) from = int(i + w);
        if (from < 0) continue;

        source[i] = from;
        next[i] = 1;
        grew = true;
      }
    }

    if (!grew) break;

    for (size_t i = 0; i < solid.size(); ++i) {
      if (solid[i] || !next[i]) continue;

      const size_t from = size_t(source[i]);
      const size_t dst = (size_t(y0) + i / w) * stride + size_t(x0) + i % w;
      const size_t src = (size_t(y0) + from / w) * stride + size_t(x0) + from % w;
      for (uint8_t *buffer : buffers) std::memcpy(buffer + dst * 4, buffer + src * 4, 3);
    }

    solid = next;
  }
}

/// Returns a texture's native size from its header alone. A UDIM set counts 1024 per tile, and the size is zero when it
/// can't be read.
std::pair<int, int> TextureSize(std::string const &path)
{
  if (path.empty()) return {0, 0};
  if (HdAkariIsPattern(path)) return {HdAkariPatternSide(path), HdAkariPatternSide(path)};

  if (path.find("<UDIM>") != std::string::npos) {
    int minU = INT_MAX, minV = INT_MAX, maxU = INT_MIN, maxV = INT_MIN;
    for (auto const &t : DiscoverUdimTiles(path)) {
      minU = std::min(minU, t.first); maxU = std::max(maxU, t.first);
      minV = std::min(minV, t.second); maxV = std::max(maxV, t.second);
    }

    if (minU == INT_MAX) return {0, 0};

    return {(maxU - minU + 1) * 1024, (maxV - minV + 1) * 1024};
  }

  HioImageSharedPtr image = HioImage::OpenForReading(path);
  if (!image || image->GetWidth() <= 0 || image->GetHeight() <= 0) return {0, 0};

  return {image->GetWidth(), image->GetHeight()};
}

/// Returns a material's padded region for a texture, with its area held to `cap` squared and its sides to `maxSide`, so
/// text strips keep their size.
std::pair<int, int> RegionSize(int w, int h, int cap, int padding, int align, int maxSide = 16384 - 64)
{
  const float area = std::sqrt(float(std::max(w, 1)) * float(std::max(h, 1)));
  const float scale = std::min({1.0f, float(cap) / area, float(maxSide) / float(std::max({w, h, 1}))});
  const int cw = std::max(int(std::lround(float(w) * scale)), 16);
  const int ch = std::max(int(std::lround(float(h) * scale)), 16);

  auto up = [align](int v) { return (v + align - 1) / align * align; };
  return {up(cw + 2 * padding), up(ch + 2 * padding)};
}

/// Shelf packs `sizes` tallest first into `width`. Returns false once they pass `maxHeight`.
bool PackShelves(std::vector<std::pair<int, int>> const &sizes, int width, int maxHeight,
                 std::vector<HdAkariAtlasRegion> &out, int &usedHeight)
{
  std::vector<size_t> order(sizes.size());
  for (size_t i = 0; i < order.size(); ++i) order[i] = i;

  std::sort(order.begin(), order.end(), [&](size_t a, size_t b) {
    return sizes[a].second != sizes[b].second ? sizes[a].second > sizes[b].second : sizes[a].first > sizes[b].first;
  });

  out.assign(sizes.size(), HdAkariAtlasRegion{});

  int x = 0, y = 0, rowH = 0;
  for (size_t i : order) {
    const int w = sizes[i].first, h = sizes[i].second;
    if (w > width) return false;
    if (x + w > width) {
      y += rowH;
      x = 0;
      rowH = 0;
    }

    if (y + h > maxHeight) return false;

    out[i] = {x, y, w, h};
    x += w;
    rowH = std::max(rowH, h);
  }

  usedHeight = y + rowH;
  return true;
}

/// A picture that was painted on, as RGBA8 from its bottom row up.
struct PaintedPicture
{
  int width = 0, height = 0;
  std::vector<uint8_t> texels;
};

std::mutex paintedMutex;
std::unordered_map<std::string, PaintedPicture> paintedPictures;

/// Returns the name that a picture's paint is kept under, which is the same for every way to spell its path.
std::string PaintedName(std::string const &path)
{
  const std::string real = TfRealPath(path);
  return real.empty() ? path : real;
}

/// Returns a byte as a float, taken out of sRGB.
float LinearFromSRGB(uint8_t value)
{
  static const std::array<float, 256> table = [] {
    std::array<float, 256> values;
    for (size_t i = 0; i < values.size(); ++i) {
      const float v = float(i) / 255.0f;
      values[i] = v <= 0.04045f ? v / 12.92f : std::pow((v + 0.055f) / 1.055f, 2.4f);
    }
    return values;
  }();
  return table[value];
}

/// Reads a part of a picture from what was painted on it, or all of it when the part is empty. Returns false for a
/// picture that nobody painted on.
bool ReadPainted(std::string const &path, bool decodeSRGB, HdAkariAtlasRegion part, std::vector<float> &pixels,
                 int &width, int &height, int &comps)
{
  std::lock_guard<std::mutex> lock(paintedMutex);
  if (paintedPictures.empty()) return false;

  const auto found = paintedPictures.find(PaintedName(path));
  if (found == paintedPictures.end()) return false;

  PaintedPicture const &picture = found->second;
  if (part.width <= 0) part = {0, 0, picture.width, picture.height};

  width = part.width;
  height = part.height;
  comps = 4;
  pixels.resize(size_t(width) * size_t(height) * 4);

  float *out = pixels.data();
  for (int y = 0; y < height; ++y) {
    uint8_t const *in = &picture.texels[(size_t(part.y + y) * size_t(picture.width) + size_t(part.x)) * 4];
    for (int x = 0; x < width; ++x, in += 4, out += 4) {
      for (int c = 0; c < 3; ++c) out[c] = decodeSRGB ? LinearFromSRGB(in[c]) : float(in[c]) / 255.0f;
      out[3] = float(in[3]) / 255.0f;
    }
  }
  return true;
}

/// Decodes one UDIM tile file into a flat float buffer with `outComp` components per texel. Only a picture that was
/// painted on is read in parts.
bool DecodeTile(std::string const &tilePath, bool decodeSRGB, std::vector<float> &outPixels,
                int &outW, int &outH, int &outComp, HdAkariAtlasRegion const &part = HdAkariAtlasRegion())
{
  if (ReadPainted(tilePath, decodeSRGB, part, outPixels, outW, outH, outComp)) return true;

  if (HdAkariIsPattern(tilePath)) {
    outW = outH = HdAkariPatternSide(tilePath);
    return HdAkariReadPattern(tilePath, outPixels, outComp);
  }

  HioImageSharedPtr image = HioImage::OpenForReading(
      tilePath, 0, 0, decodeSRGB ? HioImage::SourceColorSpace::Auto : HioImage::SourceColorSpace::Raw);
  if (!image) {
    return false;
  }

  const int srcW = image->GetWidth();
  const int srcH = image->GetHeight();
  if (srcW <= 0 || srcH <= 0) {
    return false;
  }

  const HioFormat srcFormat = image->GetFormat();
  const int nComp = HioGetComponentCount(srcFormat);
  if (nComp <= 0) {
    return false;
  }

  const HioType srcType = HioGetHioType(srcFormat);
  const size_t compBytes = HioGetDataSizeOfType(srcType);
  if (compBytes == 0) {
    return false;
  }

  std::vector<uint8_t> rawPixels(size_t(srcW) * size_t(srcH) * size_t(nComp) * compBytes);

  HioImage::StorageSpec spec;
  spec.width = srcW;
  spec.height = srcH;
  spec.depth = 1;
  spec.format = srcFormat;
  spec.flipped = true;
  spec.data = rawPixels.data();
  if (!image->Read(spec)) {
    return false;
  }

  outPixels.resize(size_t(srcW) * size_t(srcH) * size_t(nComp));

  // An 8 bit color map is sRGB encoded, as USD's auto color space reads it, whether or not the file says so.
  const bool eightBit = srcType == HioTypeUnsignedByte || srcType == HioTypeUnsignedByteSRGB;
  const bool linearize = decodeSRGB && eightBit;

  const size_t texelBytes = size_t(nComp) * compBytes;
  const size_t texelCount = size_t(srcW) * size_t(srcH);
  for (size_t t = 0; t < texelCount; ++t) {
    ConvertTexelToFloat(rawPixels.data() + t * texelBytes, srcType, nComp, decodeSRGB && !linearize,
                        outPixels.data() + t * size_t(nComp));
  }

  // Nanocolor takes the color channels from sRGB to linear Rec.709 and leaves alpha linear.
  if (linearize) {
    static const std::pair<const NcColorSpace *, const NcColorSpace *> spaces = [] {
      NcInitColorSpaceLibrary();
      return std::make_pair(NcGetNamedColorSpace("srgb_rec709_scene"), NcGetNamedColorSpace("lin_rec709_scene"));
    }();

    const NcColorSpace *srgb = spaces.first, *linear = spaces.second;
    if (srgb && linear) {
      if (nComp == 3) {
        NcTransformColors(linear, srgb, reinterpret_cast<NcRGB *>(outPixels.data()), texelCount);
      } else if (nComp == 4) {
        NcTransformColorsWithAlpha(linear, srgb, reinterpret_cast<NcRGBA *>(outPixels.data()), texelCount);
      } else {
        for (size_t t = 0; t < texelCount; ++t) {
          float &v = outPixels[t * size_t(nComp)];
          v = NcTransformColor(linear, srgb, NcRGB{v, v, v}).r;
        }
      }
    }
  }

  outW = srcW;
  outH = srcH;
  outComp = nComp;
  return true;
}

} // namespace

void HdAkariForgetPaint()
{
  std::lock_guard<std::mutex> lock(paintedMutex);
  paintedPictures.clear();
}

void HdAkariCorrectColor(GfVec3f &color, HdAkariScalarSources const &correct)
{
  CorrectColor(color, correct);
}

bool HdAkariReadImage(std::string const &path, bool decodeSRGB, std::vector<float> &pixels, int &width, int &height,
                      int &comps)
{
  return !path.empty() && DecodeTile(path, decodeSRGB, pixels, width, height, comps);
}

float HdAkariImageMean(std::string const &path, int channel, bool decodeSRGB)
{
  // Each image is read once, since many materials share a mask.
  static std::mutex lock;
  static std::unordered_map<std::string, float> means;
  const std::string key = path + "#" + std::to_string(channel) + (decodeSRGB ? "#srgb" : "");
  {
    std::lock_guard<std::mutex> guard(lock);
    if (auto it = means.find(key); it != means.end()) return it->second;
  }

  float mean = 0.5f;
  std::vector<float> pixels;
  int w = 0, h = 0, nComp = 0;
  if (!path.empty() && DecodeTile(path, decodeSRGB, pixels, w, h, nComp) && w > 0 && h > 0) {
    const size_t c = size_t(std::clamp(channel, 0, nComp - 1));
    double sum = 0.0;
    for (size_t i = 0; i < size_t(w) * size_t(h); ++i) sum += pixels[i * size_t(nComp) + c];
    mean = float(sum / (double(w) * double(h)));
  }
  std::lock_guard<std::mutex> guard(lock);
  means[key] = mean;
  return mean;
}

GfVec3f HdAkariImageMeanColor(std::string const &path, GfVec3f const &fallback, bool decodeSRGB)
{
  // An image that can't be read is cached as a negative mean, so each caller still gets its own fallback.
  static std::mutex lock;
  static std::unordered_map<std::string, GfVec3f> means;
  const std::string key = decodeSRGB ? path : path + "#linear";
  {
    std::lock_guard<std::mutex> guard(lock);
    if (auto it = means.find(key); it != means.end()) return it->second[0] < 0.0f ? fallback : it->second;
  }

  GfVec3f mean(-1.0f);
  std::vector<float> pixels;
  int w = 0, h = 0, nComp = 0;
  if (!path.empty() && DecodeTile(path, decodeSRGB, pixels, w, h, nComp) && w > 0 && h > 0 && nComp > 0) {
    double sum[3] = {0.0, 0.0, 0.0};
    const size_t count = size_t(w) * size_t(h);
    for (size_t i = 0; i < count; ++i) {
      for (size_t c = 0; c < 3; ++c) sum[c] += pixels[i * size_t(nComp) + std::min(c, size_t(nComp - 1))];
    }
    mean = GfVec3f(float(sum[0] / double(count)), float(sum[1] / double(count)), float(sum[2] / double(count)));
  }
  std::lock_guard<std::mutex> guard(lock);
  means[key] = mean;
  return mean[0] < 0.0f ? fallback : mean;
}

void
HdAkariTextureAtlas::EnsureGridSized(HdSceneDelegate *sceneDelegate)
{
  if (_sized.load(std::memory_order_acquire)) return;

  std::call_once(_sizeOnce, [this, sceneDelegate]() {
    _sizeMaterials =
      sceneDelegate->GetRenderIndex().GetSprimSubtree(HdPrimTypeTokens->material, SdfPath::AbsoluteRootPath());
  });

  const size_t count = _sizeMaterials.size();
  size_t finished = 0;
  for (size_t i; (i = _sizeNext.fetch_add(1)) < count; ++finished) {
    GfVec3f color(0.0f);
    float opacity = 1.0f, roughness = 0.5f, metallic = 0.0f, opacityThreshold = 0.0f;
    HdAkariMaterialTextures textures;
    SdfPath resolved;

    // This is isolated so waiting here can't steal a sync task.
    WorkWithScopedParallelism([&]() {
      HdAkariApplyMaterialId(sceneDelegate, _sizeMaterials[i], color, opacity, roughness, metallic, opacityThreshold,
                             textures, resolved);
    });

    if (textures.hasAny) {
      ++_sizeTextured;

      std::pair<int, int> size{0, 0};
      for (std::string const *path : {&textures.colorPath, &textures.emissivePath, &textures.opacityPath,
                                      &textures.normalPath, &textures.roughnessPath, &textures.metallicPath}) {
        const std::pair<int, int> next = TextureSize(*path);
        if (next.first * next.second > size.first * size.second) size = next;
      }

      if (size.first <= 0) size = {256, 256};

      std::lock_guard<std::mutex> lock(_sizeMutex);
      _sizeItems.push_back({_sizeMaterials[i].GetString(), HdAkariAtlasRegion{0, 0, size.first, size.second}});
    }
  }

  std::unique_lock<std::mutex> lock(_sizeMutex);
  _sizeFinished += finished;
  if (_sized) return;
  if (_sizeFinished < count) {
    _sizeDone.wait(lock, [&] { return _sized.load(); });
    return;
  }

  // Pick the smallest atlas that holds every material at its own size, capping the largest only when nothing fits.
  std::vector<std::pair<int, int>> sizes;
  std::vector<HdAkariAtlasRegion> placed;

  // A scene with no textures yet still has room for the ones that load later.
  const int limit = atlasSideLimit.load(std::memory_order_relaxed);
  int width = 2048, height = 2048, used = 0, cap = limit;
  bool packed = _sizeItems.empty();
  for (int tryCap : {16384, 8192, 4096, 3072, 2048, 1536, 1024, 768, 512, 256, 128, 64}) {
    if (packed) break;
    if (tryCap > limit) continue;

    sizes.clear();
    for (auto const &item : _sizeItems) {
      sizes.push_back(RegionSize(item.second.width, item.second.height, tryCap, kCellPadding, kRegionAlign));
    }

    for (int tryWidth = 1024; tryWidth <= limit && !packed; tryWidth *= 2) {
      // A sixteenth stays free for materials that load later.
      if (PackShelves(sizes, tryWidth, tryWidth - std::max(tryWidth / 16, 256), placed, used)) {
        packed = true;
        width = tryWidth;
        cap = tryCap;
      }
    }
  }

  if (!_sizeItems.empty() && packed) {
    for (size_t i = 0; i < _sizeItems.size(); ++i) _plan.emplace(_sizeItems[i].first, placed[i]);

    const int headroom = std::max(used / 16, 1024);
    height = std::min((used + headroom + kRegionAlign - 1) / kRegionAlign * kRegionAlign, width);
  }

  _planCap = cap;
  _shelfY = used;
  _width.store(width, std::memory_order_relaxed);
  _height.store(height, std::memory_order_relaxed);

  std::fprintf(stderr, "[akari/atlas] %zu textured materials packed into %dx%d, each held to %d squared texels\n",
               _sizeItems.size(), width, height, cap);

  std::vector<std::pair<std::string, HdAkariAtlasRegion>>().swap(_sizeItems);
  _sized.store(true, std::memory_order_release);
  _sizeDone.notify_all();
}

HdAkariAtlasCell
HdAkariTextureAtlas::GetOrBakeCell(std::string const &materialKey,
                                   std::string const &roughnessPath, float roughnessConst,
                                   std::string const &metallicPath, float metallicConst,
                                   std::string const &opacityPath, float opacityConst,
                                   float opacityThreshold,
                                   std::string const &colorPath, GfVec3f const &colorConst,
                                   std::string const &normalPath,
                                   std::string const &emissivePath, GfVec3f const &emissiveConst,
                                   HdAkariScalarSources const &sources,
                                   GfVec3f const &specularConst)
{
  HdAkariAtlasCell cell;
  int tileMinU = INT_MAX, tileMinV = INT_MAX, tileMaxU = INT_MIN, tileMaxV = INT_MIN;
  std::promise<HdAkariAtlasCell> promise;

  // With no texture bound anywhere, the material gets a constants row instead of a region. A brushed one keeps a region
  // of its own, since a row takes the place of the uvs that its highlight is drawn out along.
  const bool isConstOnly = roughnessPath.empty() && metallicPath.empty() &&
                     opacityPath.empty() && colorPath.empty() &&
                     normalPath.empty() && emissivePath.empty() && !sources.lobes.IsBrushed();

  int px0 = 0, py0 = 0, regionW = 0, regionH = 0;
  BakeInputs in;

  // Baked content is inset from the region, leaving a border for `FillBorderRect` to replicate into.
  int contentPx0 = 0, contentPy0 = 0, contentW = 0, contentH = 0;
  std::string const &shapePath = !colorPath.empty() ? colorPath : !emissivePath.empty() ? emissivePath
                               : !opacityPath.empty() ? opacityPath : !normalPath.empty() ? normalPath
                               : !roughnessPath.empty() ? roughnessPath : metallicPath;

  bool planned = false;
  {
    // A baked or planned material skips the header read below.
    std::lock_guard<std::mutex> lock(_mutex);
    auto it = _cells.find(materialKey);
    if (it != _cells.end()) return it->second;

    planned = _plan.count(materialKey) != 0;
  }

  std::pair<int, int> lateSize{0, 0};
  if (!isConstOnly && !planned) {
    lateSize = TextureSize(shapePath);
    if (lateSize.first <= 0) lateSize = {256, 256};
  }

  {
    std::unique_lock<std::mutex> lock(_mutex);

    auto it = _cells.find(materialKey);
    if (it != _cells.end()) return it->second;

    auto pendingIt = _pending.find(materialKey);
    if (pendingIt != _pending.end()) {
      std::shared_future<HdAkariAtlasCell> future = pendingIt->second;
      lock.unlock(); // release before the blocking wait below
      return future.get();
    }

    HdAkariAtlasRegion region{};
    bool placedRegion = false;
    if (!isConstOnly) {
      auto plannedIt = _plan.find(materialKey);
      if (plannedIt != _plan.end()) {
        region = plannedIt->second;
        placedRegion = true;
      } else {
        // A material that the plan never saw shelves below it, shrinking only once the atlas can't grow any further.
        auto before = _placed.find(materialKey);
        for (int cap = _planCap; cap >= 64 && !placedRegion; cap /= 2) {
          const std::pair<int, int> size = RegionSize(lateSize.first, lateSize.second, cap, kCellPadding, kRegionAlign);

          // An edited material bakes over its own region again rather than leaving it behind.
          if (before != _placed.end() && before->second.in.regionW == size.first &&
              before->second.in.regionH == size.second) {
            region = {before->second.in.px0, before->second.in.py0, size.first, size.second};
            placedRegion = true;
          } else {
            placedRegion = PlaceLate(size, region);
          }
        }

        if (!placedRegion && !_warnedFull) {
          _warnedFull = true;
          std::fprintf(stderr, "HdAkariTextureAtlas: no room left for late materials, they draw their constants.\n");
        }
      }
    }

    if (!placedRegion) {
      // Textured cells keep their rects in rows of the same table, so the next row is past every row so far.
      const int index = int(_constants.size() / (kConstantTexels * 4));
      _constantIndex.emplace(materialKey, index);
      _constants.resize(size_t(index + 1) * kConstantTexels * 4, 0.0f);
      WriteConstants(index, colorConst, opacityConst, roughnessConst, metallicConst, opacityThreshold, emissiveConst,
                     specularConst, sources.coatCode, FilmCode(materialKey, sources, false), sources.glass);

      cell.constantIndex = index;
      cell.opacityThreshold = opacityThreshold;
      _cells.emplace(materialKey, cell);
      return cell;
    }

    px0 = region.x;
    py0 = region.y;
    regionW = region.width;
    regionH = region.height;
    contentPx0 = px0 + kCellPadding;
    contentPy0 = py0 + kCellPadding;
    contentW = regionW - 2 * kCellPadding;
    contentH = regionH - 2 * kCellPadding;

    // Find the UDIM tile range shared by every map.
    auto scanTiles = [&](std::string const &path) {
      for (auto const &t : DiscoverUdimTiles(path)) {
        tileMinU = std::min(tileMinU, t.first);
        tileMaxU = std::max(tileMaxU, t.first);
        tileMinV = std::min(tileMinV, t.second);
        tileMaxV = std::max(tileMaxV, t.second);
      }
    };

    scanTiles(roughnessPath);
    scanTiles(metallicPath);
    scanTiles(opacityPath);
    scanTiles(colorPath);
    scanTiles(normalPath);
    scanTiles(emissivePath);

    const int width = _width.load(std::memory_order_relaxed);
    const int height = _height.load(std::memory_order_relaxed);
    cell.u0 = float(contentPx0) / float(width);
    cell.v0 = float(contentPy0) / float(height);
    cell.u1 = cell.u0 + float(contentW) / float(width);
    cell.v1 = cell.v0 + float(contentH) / float(height);

    if (tileMinU == INT_MAX) {
      cell.tileU0 = 0.0f;
      cell.tileV0 = 0.0f;
      cell.tileUSpan = 1.0f;
      cell.tileVSpan = 1.0f;
    } else {
      cell.tileU0 = float(tileMinU);
      cell.tileV0 = float(tileMinV);
      cell.tileUSpan = float(tileMaxU - tileMinU + 1);
      cell.tileVSpan = float(tileMaxV - tileMinV + 1);
    }

    // The shaders find the cell's rect in its own constants row, with a negative size for UDIM maps that clamp to their
    // tiles.
    const bool udim = cell.tileUSpan > 1.0f || cell.tileVSpan > 1.0f;

    // A material that bakes over its own region keeps its row, which the uvs of the meshes that wear it already hold.
    const auto last = _placed.find(materialKey);
    if (last != _placed.end() && last->second.in.px0 == px0 && last->second.in.py0 == py0 &&
        last->second.in.regionW == regionW && last->second.in.regionH == regionH) {
      cell.rectIndex = last->second.rectIndex;
    } else {
      cell.rectIndex = int(_constants.size() / (kConstantTexels * 4));
      _constants.resize(size_t(cell.rectIndex + 1) * kConstantTexels * 4, 0.0f);
    }

    in.key = materialKey;
    in.roughnessPath = roughnessPath;
    in.metallicPath = metallicPath;
    in.opacityPath = opacityPath;
    in.colorPath = colorPath;
    in.normalPath = normalPath;
    in.emissivePath = emissivePath;

    in.roughnessConst = roughnessConst;
    in.metallicConst = metallicConst;
    in.specularConst = specularConst;
    in.opacityConst = opacityConst;
    in.opacityThreshold = opacityThreshold;
    in.colorConst = colorConst;
    in.emissiveConst = emissiveConst;

    in.px0 = px0;
    in.py0 = py0;
    in.regionW = regionW;
    in.regionH = regionH;
    in.contentPx0 = contentPx0;
    in.contentPy0 = contentPy0;
    in.contentW = contentW;
    in.contentH = contentH;

    in.tileMinU = tileMinU;
    in.tileMinV = tileMinV;
    in.tileMaxU = tileMaxU;
    in.tileMaxV = tileMaxV;
    in.sources = sources;
    in.filmCode = FilmCode(materialKey, sources, true);

    // An edit that only wrote over the material's own film leaves its texels as they are.
    if (last != _placed.end() && last->second.baked && last->second.rectIndex == cell.rectIndex &&
        last->second.udim == udim && SameBake(last->second.in, in)) {
      cell.opacityThreshold = opacityThreshold;
      _cells.emplace(materialKey, cell);
      return cell;
    }

    // A later growth needs the rect before the bake below is done.
    Placed placed;
    placed.in = in;
    placed.rectIndex = cell.rectIndex;
    placed.udim = udim;
    WriteRect(placed);
    _placed[materialKey] = std::move(placed);
    if (cell.rectIndex + 1 >= kAtlasUvRows * kAtlasUvRows) _pinned = true;

    _pending.emplace(materialKey, promise.get_future().share());
  }

  // The bake itself runs without the lock.
  BakeRegion(in);
  cell.opacityThreshold = opacityThreshold;

  {
    std::lock_guard<std::mutex> lock(_mutex);
    _cells.emplace(materialKey, cell);
    _pending.erase(materialKey);

    Placed &placed = _placed[materialKey];
    placed.in = std::move(in);
    placed.baked = true;
  }

  _dirty.store(true, std::memory_order_release);
  promise.set_value(cell);
  return cell;
}

bool
HdAkariTextureAtlas::PlaceLate(std::pair<int, int> const &size, HdAkariAtlasRegion &region)
{
  const int limit = atlasSideLimit.load(std::memory_order_relaxed) / kRegionAlign * kRegionAlign;
  const int width = _width.load(std::memory_order_relaxed);
  const int height = _height.load(std::memory_order_relaxed);

  int x = _shelfX, y = _shelfY, rowH = _shelfRowH, left = _shelfLeft;
  if (x + size.first > width) {
    y += rowH;
    x = left;
    rowH = 0;
  }

  // The shelf widens to the right and runs down, and starts again at the top right once it reaches the bottom.
  if (x + size.first > limit || y + size.second > limit) {
    left = width;
    x = left;
    y = 0;
    rowH = 0;
    if (x + size.first > limit || y + size.second > limit) return false;
  }

  const int right = x + size.first, bottom = y + size.second;
  if (right > width || bottom > height) {
    if (_pinned) return false;

    // The height grows by half again, so a scene that is filling up doesn't upload everything for each material.
    int tall = height;
    if (bottom > height) {
      tall = std::max(bottom, height + std::max(height / 2, 1024));
      tall = std::min((tall + kRegionAlign - 1) / kRegionAlign * kRegionAlign, limit);
    }

    _width.store(std::max(width, right), std::memory_order_relaxed);
    _height.store(tall, std::memory_order_relaxed);
    _grew = true;
    for (auto const &item : _placed) WriteRect(item.second);
  }

  region = {x, y, size.first, size.second};
  _shelfLeft = left;
  _shelfX = right;
  _shelfY = y;
  _shelfRowH = std::max(rowH, size.second);
  return true;
}

void
HdAkariTextureAtlas::WriteRect(Placed const &placed)
{
  const float width = float(_width.load(std::memory_order_relaxed));
  const float height = float(_height.load(std::memory_order_relaxed));

  // A negative size marks UDIM maps, which clamp to their tiles.
  const float sign = placed.udim ? -1.0f : 1.0f;
  float *rect = _constants.data() + size_t(placed.rectIndex) * kConstantTexels * 4;
  rect[0] = float(placed.in.contentPx0) / width;
  rect[1] = float(placed.in.contentPy0) / height;
  rect[2] = float(placed.in.contentW) / width * sign;
  rect[3] = float(placed.in.contentH) / height * sign;
  _constantsDirtyLo = std::min(_constantsDirtyLo, placed.rectIndex);
  _constantsDirtyHi = std::max(_constantsDirtyHi, placed.rectIndex + 1);
}

int
HdAkariTextureAtlas::TakeBakedRegions()
{
  // A grown atlas starts from empty storage, so the cells already on the GPU bake again.
  std::vector<BakeInputs> again;
  {
    std::lock_guard<std::mutex> lock(_mutex);
    if (_grew) {
      for (auto const &item : _placed) {
        if (item.second.baked && item.second.uploaded) again.push_back(item.second.in);
      }
      _grew = false;
    }
  }

  WorkParallelForN(again.size(), [&](size_t begin, size_t end) {
    for (size_t i = begin; i < end; ++i) BakeRegion(again[i]);
  });

  std::lock_guard<std::mutex> lock(_mutex);
  _uploading.clear();
  _uploading.swap(_baked);
  for (Baked const &baked : _uploading) {
    auto it = _placed.find(baked.key);
    if (it != _placed.end()) it->second.uploaded = true;
  }
  return int(_uploading.size());
}

HdAkariAtlasRegion
HdAkariTextureAtlas::BakedRegion(int i) const
{
  return _uploading[size_t(i)].rect;
}

uint8_t const *
HdAkariTextureAtlas::BakedPixels(int i, int atlas) const
{
  std::vector<uint8_t> const &pixels = _uploading[size_t(i)].pixels[atlas];
  return pixels.empty() ? nullptr : pixels.data();
}


void
HdAkariTextureAtlas::ReleaseUploaded()
{
  std::vector<Baked>().swap(_uploading);
}

unsigned
HdAkariTextureAtlas::AtlasesReading(BakeInputs const &in, std::string const &picture)
{
  auto reads = [&](std::string const &path) {
    if (path.empty()) return false;
    if (path.find("<UDIM>") == std::string::npos) return PaintedName(path) == picture;

    for (int v = in.tileMinV; v <= in.tileMaxV; ++v) {
      for (int u = in.tileMinU; u <= in.tileMaxU; ++u) {
        if (PaintedName(AkariImaging::Atlas::resolveUdimTile(path, u, v)) == picture) return true;
      }
    }
    return false;
  };

  // Cut out texels spread their neighbors' colors into every atlas.
  if (reads(in.opacityPath)) return 0xf;

  return (reads(in.roughnessPath) || reads(in.metallicPath) ? 1u : 0u) | (reads(in.colorPath) ? 2u : 0u)
      | (reads(in.normalPath) ? 4u : 0u) | (reads(in.emissivePath) ? 8u : 0u);
}

HdAkariTextureAtlas::BakeInputs
HdAkariTextureAtlas::PaintedPart(BakeInputs in, int width, int height, HdAkariAtlasRegion const &rect)
{
  // The material atlas holds several maps at once, and a part of one only lines up with the others when they are all
  // the same picture.
  auto sameMap = [&](std::string const &path) {
    return path.empty() || path == in.roughnessPath || in.roughnessPath.empty();
  };
  const bool whole = in.contentW != width || in.contentH != height || in.tileMinU != in.tileMaxU
      || in.tileMinV != in.tileMaxV || in.sources.normalHeight > 0.0f || in.sources.normalQuarterTurns != 0
      || ((in.atlases & 1u) && !sameMap(in.metallicPath));
  if (!in.opacityPath.empty()) in.atlases = 0xf;
  if (whole || !in.opacityPath.empty()) return in;

  // The part grows to whole blocks of the smallest mip, and takes the border along where it touches an edge.
  auto cut = [](int start, int length, int region, int &low, int &size) {
    low = (start + kCellPadding) / kRegionAlign * kRegionAlign;
    const int high = (start + length + kCellPadding + kRegionAlign - 1) / kRegionAlign * kRegionAlign;
    size = std::min(high, region) - low;
  };
  int x = 0, y = 0, w = 0, h = 0;
  cut(rect.x, rect.width, in.regionW, x, w);
  cut(rect.y, rect.height, in.regionH, y, h);

  const int left = std::max(x, kCellPadding), right = std::min(x + w, in.regionW - kCellPadding);
  const int low = std::max(y, kCellPadding), high = std::min(y + h, in.regionH - kCellPadding);
  in.part = {left - kCellPadding, low - kCellPadding, right - left, high - low};
  in.contentPx0 = in.px0 + left;
  in.contentPy0 = in.py0 + low;
  in.contentW = right - left;
  in.contentH = high - low;
  in.px0 += x;
  in.py0 += y;
  in.regionW = w;
  in.regionH = h;
  return in;
}

void
HdAkariTextureAtlas::Paint(std::string const &path, uint8_t const *texels, int width, int height,
                           HdAkariAtlasRegion const &rect)
{
  const bool fits = rect.x >= 0 && rect.y >= 0 && rect.width > 0 && rect.height > 0 && rect.x + rect.width <= width
      && rect.y + rect.height <= height;
  if (!texels || !fits) return;

  const std::string name = PaintedName(path);
  {
    std::lock_guard<std::mutex> lock(paintedMutex);
    PaintedPicture &picture = paintedPictures[name];
    picture.width = width;
    picture.height = height;
    picture.texels.resize(size_t(width) * size_t(height) * 4);
    for (int y = 0; y < rect.height; ++y) {
      const size_t row = size_t(height - 1 - rect.y - y);
      std::memcpy(&picture.texels[(row * size_t(width) + size_t(rect.x)) * 4],
                  texels + size_t(y) * size_t(rect.width) * 4,
                  size_t(rect.width) * 4);
    }
  }

  const HdAkariAtlasRegion upright = {rect.x, height - rect.y - rect.height, rect.width, rect.height};
  std::vector<BakeInputs> parts;
  {
    std::lock_guard<std::mutex> lock(_mutex);
    for (auto const &item : _placed) {
      if (!item.second.baked) continue;

      BakeInputs in = item.second.in;
      in.atlases = AtlasesReading(in, name);
      if (in.atlases != 0) parts.push_back(PaintedPart(std::move(in), width, height, upright));
    }
  }
  if (parts.empty()) return;

  for (BakeInputs const &in : parts) BakeRegion(in);
  _dirty.store(true, std::memory_order_release);
}

void
HdAkariTextureAtlas::BakeRegion(BakeInputs const &in)
{
  // Each region bakes into its own buffers, which are uploaded and then freed, so only the GPU holds the full atlas.
  Baked baked;
  baked.rect = {in.px0, in.py0, in.regionW, in.regionH};
  baked.key = in.key;

  const size_t bytes = size_t(in.regionW) * size_t(in.regionH) * 4;
  auto bakes = [&](int atlas) { return (in.atlases & (1u << atlas)) != 0; };
  if (bakes(0)) AssignMaterialPixels(baked.pixels[0], bytes);
  for (int i = 1; i < 4; ++i) {
    if (bakes(i)) baked.pixels[i].assign(bytes, uint8_t(0));
  }

  const int stride = in.regionW, x0 = in.contentPx0 - in.px0, y0 = in.contentPy0 - in.py0;

  if (bakes(0)) {
    uint8_t *material = baked.pixels[0].data();
    BakeChannel(material, stride, x0, y0, in.contentW, in.contentH, /*r*/ 0, in.roughnessPath, in.roughnessConst,
                in.tileMinU, in.tileMinV, in.tileMaxU, in.tileMaxV, in.sources.roughness, false,
                in.sources.roughnessRemap, in.sources.roughnessAlpha, in.sources.roughnessSRGB, in.part);
    BakeChannel(material, stride, x0, y0, in.contentW, in.contentH, /*g*/ 1, in.metallicPath, in.metallicConst,
                in.tileMinU, in.tileMinV, in.tileMaxU, in.tileMaxV, in.sources.metallic, in.sources.metallicInvert,
                GfVec4f(1.0f, 0.0f, 0.0f, 1.0f), false, in.sources.metallicSRGB, in.part);
    BakeChannel(material, stride, x0, y0, in.contentW, in.contentH, /*b*/ 2, in.opacityPath, in.opacityConst,
                in.tileMinU, in.tileMinV, in.tileMaxU, in.tileMaxV, in.sources.opacity);
    BakeChannel(material, stride, x0, y0, in.contentW, in.contentH, /*a*/ 3, std::string(), in.opacityThreshold,
                in.tileMinU, in.tileMinV, in.tileMaxU, in.tileMaxV);
  }

  if (bakes(1)) {
    BakeColorChannel(baked.pixels[1].data(), stride, !in.sources.colorLinear, x0, y0, in.contentW, in.contentH,
                     in.colorPath, in.colorConst, in.tileMinU, in.tileMinV, in.tileMaxU, in.tileMaxV,
                     &in.sources, 0.0f, in.part);

    // The color map's alpha carries the coat code, which is zero for a surface without a coat.
    const uint8_t coatByte = uint8_t(std::clamp(in.sources.coatCode, 0, 255));
    for (int y = 0; y < in.contentH; ++y) {
      for (int x = 0; x < in.contentW; ++x) {
        baked.pixels[1][(size_t(y0 + y) * stride + size_t(x0 + x)) * 4 + 3] = coatByte;
      }
    }
  }

  if (bakes(2)) {
    BakeColorChannel(baked.pixels[2].data(), stride, in.sources.normalSRGB, x0, y0, in.contentW, in.contentH,
                     in.normalPath, GfVec3f(0.5f, 0.5f, 1.0f), in.tileMinU, in.tileMinV, in.tileMaxU, in.tileMaxV,
                     nullptr, in.sources.normalHeight, in.part);

    // Turn the normal texels the way a MaterialX place2d turns the UVs, and keep their tilts as they are.
    const int turns = in.sources.normalQuarterTurns;
    const bool oneTile = in.tileMinU == in.tileMaxU && in.tileMinV == in.tileMaxV;
    if (!in.normalPath.empty() && turns != 0 && oneTile && in.contentW == in.contentH) {
      const int size = in.contentW;
      std::vector<uint8_t> turned(size_t(size) * size_t(size) * 4);
      for (int y = 0; y < size; ++y) {
        for (int x = 0; x < size; ++x) {
          const int sx = turns == 1 ? y : turns == 2 ? size - 1 - x : size - 1 - y;
          const int sy = turns == 1 ? size - 1 - x : turns == 2 ? size - 1 - y : x;
          std::memcpy(&turned[(size_t(y) * size_t(size) + size_t(x)) * 4],
                      &baked.pixels[2][(size_t(y0 + sy) * stride + size_t(x0 + sx)) * 4],
                      4);
        }
      }
      for (int y = 0; y < size; ++y) {
        std::memcpy(&baked.pixels[2][(size_t(y0 + y) * stride + size_t(x0)) * 4],
                    &turned[size_t(y) * size_t(size) * 4], size_t(size) * 4);
      }
    }

    // A scaled normal map tilts by its scale, with its tangent part scaled and the whole renormalized.
    const float normalScale = in.sources.normalScale;
    if (!in.normalPath.empty() && in.sources.normalHeight <= 0.0f && std::abs(normalScale - 1.0f) > 1e-3f) {
      const size_t channels[3] = {
        size_t(AkariImaging::Atlas::physicalChannel(0)),
        size_t(AkariImaging::Atlas::physicalChannel(1)),
        size_t(AkariImaging::Atlas::physicalChannel(2)),
      };
      for (int y = 0; y < in.contentH; ++y) {
        for (int x = 0; x < in.contentW; ++x) {
          uint8_t *texel = &baked.pixels[2][(size_t(y0 + y) * stride + size_t(x0 + x)) * 4];
          GfVec3f n(texel[channels[0]] / 127.5f - 1.0f,
                    texel[channels[1]] / 127.5f - 1.0f,
                    texel[channels[2]] / 127.5f - 1.0f);
          n[0] *= normalScale;
          n[1] *= normalScale;
          n[2] = std::max(n[2], 1e-3f);
          n.Normalize();
          for (int c = 0; c < 3; ++c) {
            texel[channels[c]] = uint8_t(std::clamp(std::lround((n[c] + 1.0f) * 127.5f), 0L, 255L));
          }
        }
      }
    }

    // Write the film code into the physical blue channel, since the shaders rebuild blue from red and green.
    const uint8_t filmByte = uint8_t(std::clamp(in.filmCode, 0, 255));
    const size_t blue = size_t(AkariImaging::Atlas::physicalChannel(2));
    for (int y = 0; y < in.contentH; ++y) {
      for (int x = 0; x < in.contentW; ++x) {
        baked.pixels[2][(size_t(y0 + y) * stride + size_t(x0 + x)) * 4 + blue] = filmByte;
      }
    }

    // The normal map's alpha is free, so a textured material keeps its facing reflectance there.
    const float specularLevel = std::max({in.specularConst[0], in.specularConst[1], in.specularConst[2]});
    const uint8_t specularByte = uint8_t(std::clamp(std::lround(specularLevel * 255.0f), 0L, 255L));
    for (int y = 0; y < in.contentH; ++y) {
      for (int x = 0; x < in.contentW; ++x) {
        baked.pixels[2][(size_t(y0 + y) * stride + size_t(x0 + x)) * 4 + 3] = specularByte;
      }
    }
  }

  if (bakes(3)) {
    // Emission brighter than 1 keeps its scale in alpha and is read back as one over alpha.
    GfVec3f emissive = in.emissiveConst;
    uint8_t emissiveAlpha = 255;
    const float peak = std::max(emissive[0], std::max(emissive[1], emissive[2]));
    if (peak > 1.0f) {
      emissiveAlpha = uint8_t(std::clamp(std::lround(255.0f / peak), 1L, 255L));
      if (in.emissivePath.empty()) emissive *= float(emissiveAlpha) / 255.0f;
    }

    BakeColorChannel(baked.pixels[3].data(), stride, true, x0, y0, in.contentW, in.contentH, in.emissivePath, emissive,
                     in.tileMinU, in.tileMinV, in.tileMaxU, in.tileMaxV, nullptr, 0.0f, in.part);

    if (emissiveAlpha != 255) {
      for (int y = 0; y < in.contentH; ++y) {
        for (int x = 0; x < in.contentW; ++x) {
          baked.pixels[3][(size_t(y0 + y) * stride + size_t(x0 + x)) * 4 + 3] = emissiveAlpha;
        }
      }
    }
  }

  // Cut out texels take their nearest solid neighbor's color, so filtering blends text into its own color rather than
  // black.
  if (!in.opacityPath.empty()) {
    DilateUnderAlpha(baked.pixels[0].data(), {baked.pixels[1].data(), baked.pixels[2].data(), baked.pixels[3].data()},
                     stride, x0, y0, in.contentW, in.contentH, 1 << kMaxMipLevel);
  }

  for (std::vector<uint8_t> &buffer : baked.pixels) {
    if (buffer.empty()) continue;

    FillBorderRect(buffer.data(), stride, in.regionH, x0, y0, in.contentW, in.contentH);
  }

  std::lock_guard<std::mutex> lock(_mutex);
  _baked.push_back(std::move(baked));
}

void
HdAkariTextureAtlas::WriteConstants(int index, GfVec3f const &color, float opacity, float roughness, float metallic,
                                    float opacityThreshold, GfVec3f const &emissive, GfVec3f const &specular,
                                    int coatCode, int filmCode, float glass)
{
  // The last slot holds the film code, which the uploader adds one to for a glow that lights the scene.
  // The one before it holds the Ptex map id of a solid surface, and how a glass one bends light below zero.
  float *row = _constants.data() + size_t(index) * kConstantTexels * 4;
  const float values[kConstantTexels * 4] = {color[0], color[1], color[2], opacity,
                                             roughness, metallic, opacityThreshold, float(coatCode) / 255.0f,
                                             emissive[0], emissive[1], emissive[2], -glass,
                                             specular[0], specular[1], specular[2], float(filmCode)};

  std::copy(values, values + kConstantTexels * 4, row);
  _constantsDirtyLo = std::min(_constantsDirtyLo, index);
  _constantsDirtyHi = std::max(_constantsDirtyHi, index + 1);
}

int
HdAkariTextureAtlas::FilmCode(std::string const &materialKey, HdAkariScalarSources const &sources, bool textured)
{
  // Films that read the same to a small step share a slot.
  auto rounded = [](float value, float steps) { return std::round(value * steps) / steps; };
  HdAkariLobes film = sources.lobes;
  for (GfVec4f &row : film.rows) {
    for (int i = 0; i < 4; ++i) row[i] = rounded(row[i], 1024.0f);
  }

  GfVec4f &first = film.rows[HdAkariLobes::Fuzz];
  if (sources.coatCode == HdAkariClothCode) {
    first = GfVec4f(rounded(sources.fuzz[0], 256.0f), rounded(sources.fuzz[1], 256.0f), rounded(sources.fuzz[2], 256.0f),
                    rounded(sources.fuzzSpread, 1024.0f));
  } else if (sources.filmThickness > 0.0f) {
    first = GfVec4f(rounded(sources.filmThickness, 100.0f), rounded(std::max(sources.filmIor, 1.0f), 1000.0f), 0.0f, 0.0f);
  } else if (!film.IsOn()) {
    _filmSlots.erase(materialKey);
    return 0;
  }

  const auto held = _filmSlots.find(materialKey);
  const int mine = held == _filmSlots.end() ? -1 : held->second;
  const size_t reach = std::min(_films.size(), size_t(textured ? kMaxTexturedFilms : kMaxFilms));
  int slot = int(std::find(_films.begin(), _films.begin() + reach, film) - _films.begin());

  if (slot == int(reach)) {
    slot = FreeFilmSlot(mine, textured);
    if (slot < 0) {
      if (!_warnedFilms) {
        _warnedFilms = true;
        std::fprintf(stderr, "HdAkariTextureAtlas: no room for more kinds of film, cloth and lobes, the rest draw plain.\n");
      }
      _filmSlots.erase(materialKey);
      return 0;
    }

    if (slot >= int(_films.size())) _films.resize(size_t(slot) + 1);
    _films[size_t(slot)] = film;

    // The materials that hold this film draw differently now, though none of their own rows changed.
    if (!_constants.empty()) {
      _constantsDirtyLo = std::min(_constantsDirtyLo, 0);
      _constantsDirtyHi = std::max(_constantsDirtyHi, 1);
    }
    _filmRevision.store(filmRevisions.fetch_add(1, std::memory_order_relaxed) + 1, std::memory_order_release);
  }

  _filmSlots[materialKey] = slot;
  return (slot + 1) * kFilmStep;
}

int
HdAkariTextureAtlas::FreeFilmSlot(int mine, bool textured) const
{
  std::vector<int> holders(size_t(kMaxFilms), 0);
  for (auto const &held : _filmSlots) ++holders[size_t(held.second)];

  auto firstFree = [&](int from, int to) {
    const auto end = holders.begin() + to;
    const auto it = std::find(holders.begin() + from, end, 0);
    return it == end ? -1 : int(it - holders.begin());
  };

  if (mine >= 0 && holders[size_t(mine)] == 1 && (!textured || mine < kMaxTexturedFilms)) return mine;
  if (textured) return firstFree(0, kMaxTexturedFilms);

  const int late = firstFree(kMaxTexturedFilms, kMaxFilms);
  return late >= 0 ? late : firstFree(0, kMaxTexturedFilms);
}

bool
HdAkariTextureAtlas::SameBake(BakeInputs const &a, BakeInputs const &b)
{
  // The film's own values are in the table, and the texels only hold its code.
  auto maps = [](BakeInputs const &in) {
    return std::tie(in.roughnessPath, in.metallicPath, in.opacityPath, in.colorPath, in.normalPath, in.emissivePath);
  };
  auto constants = [](BakeInputs const &in) {
    return std::tie(in.roughnessConst, in.metallicConst, in.opacityConst, in.opacityThreshold, in.specularConst,
                    in.colorConst, in.emissiveConst, in.sources.coatCode, in.filmCode);
  };
  auto place = [](BakeInputs const &in) {
    return std::tie(in.px0, in.py0, in.regionW, in.regionH, in.tileMinU, in.tileMinV, in.tileMaxU, in.tileMaxV);
  };
  auto channels = [](HdAkariScalarSources const &from) {
    return std::tie(from.roughness, from.metallic, from.opacity, from.metallicInvert, from.roughnessRemap,
                    from.roughnessAlpha, from.roughnessSRGB, from.metallicSRGB, from.normalSRGB, from.normalHeight,
                    from.normalScale, from.normalQuarterTurns);
  };
  auto mask = [](HdAkariScalarSources const &from) {
    return std::tie(from.colorMask, from.colorLow, from.colorHigh, from.colorHighTexture, from.colorMaskSRGB,
                    from.colorLinear, from.colorAcesCg);
  };
  auto correct = [](HdAkariScalarSources const &from) {
    return std::tie(from.colorCorrect, from.colorHue, from.colorSaturation, from.colorGamma, from.colorLift,
                    from.colorGain, from.colorContrast, from.colorPivot, from.colorExposure);
  };

  return maps(a) == maps(b) && constants(a) == constants(b) && place(a) == place(b)
      && channels(a.sources) == channels(b.sources) && mask(a.sources) == mask(b.sources)
      && correct(a.sources) == correct(b.sources);
}

bool
HdAkariTextureAtlas::UpdateConstants(std::string const &materialKey, GfVec3f const *emissive, float const *opacity)
{
  std::lock_guard<std::mutex> lock(_mutex);
  auto it = _constantIndex.find(materialKey);
  if (it == _constantIndex.end()) return false;

  float *row = _constants.data() + size_t(it->second) * kConstantTexels * 4;
  const bool emissiveChanged = emissive && GfVec3f(row[8], row[9], row[10]) != *emissive;
  const bool opacityChanged = opacity && row[3] != *opacity;
  if (!emissiveChanged && !opacityChanged) return false;

  if (emissiveChanged) { row[8] = (*emissive)[0]; row[9] = (*emissive)[1]; row[10] = (*emissive)[2]; }
  if (opacityChanged) row[3] = *opacity;

  _constantsDirtyLo = std::min(_constantsDirtyLo, it->second);
  _constantsDirtyHi = std::max(_constantsDirtyHi, it->second + 1);
  return true;
}

bool
HdAkariTextureAtlas::UpdateConstantMaterial(std::string const &materialKey, GfVec3f const &color, float opacity,
                                            float roughness, float metallic, float opacityThreshold,
                                            GfVec3f const &emissive, GfVec3f const &specular,
                                            HdAkariScalarSources const &sources)
{
  std::lock_guard<std::mutex> lock(_mutex);
  auto it = _constantIndex.find(materialKey);
  if (it == _constantIndex.end()) return false;

  // The Ptex map id lives in a spare constant slot and survives a rewrite.
  const float ptexMap = _constants[size_t(it->second) * kConstantTexels * 4 + 11];
  WriteConstants(it->second, color, opacity, roughness, metallic, opacityThreshold, emissive, specular,
                 sources.coatCode, FilmCode(materialKey, sources, false), sources.glass);
  if (ptexMap > 0.0f) _constants[size_t(it->second) * kConstantTexels * 4 + 11] = ptexMap;

  auto cell = _cells.find(materialKey);
  if (cell != _cells.end()) cell->second.opacityThreshold = opacityThreshold;
  return true;
}

bool
HdAkariTextureAtlas::GetConstants(std::string const &materialKey, float *out)
{
  std::lock_guard<std::mutex> lock(_mutex);
  auto it = _constantIndex.find(materialKey);
  if (it == _constantIndex.end()) return false;

  const float *row = _constants.data() + size_t(it->second) * kConstantTexels * 4;
  std::copy(row, row + kConstantTexels * 4, out);
  return true;
}

void
HdAkariTextureAtlas::ForgetCell(std::string const &materialKey)
{
  std::lock_guard<std::mutex> lock(_mutex);
  _cells.erase(materialKey);
  _constantIndex.erase(materialKey);

  // The cells that a material folded over each mesh's points go by its name and what covers the mesh.
  const std::string folded = materialKey + "#";
  auto isFolded = [&](std::string const &key) { return key.compare(0, folded.size(), folded) == 0; };
  for (auto it = _filmSlots.begin(); it != _filmSlots.end();) {
    it = isFolded(it->first) ? _filmSlots.erase(it) : std::next(it);
  }
}

bool
HdAkariTextureAtlas::GetBakedConstants(std::string const &materialKey, float *out) const
{
  std::lock_guard<std::mutex> lock(_mutex);
  const auto it = _placed.find(materialKey);
  if (it == _placed.end()) return false;

  BakeInputs const &in = it->second.in;
  const float values[7] = {in.colorConst[0], in.colorConst[1], in.colorConst[2], in.opacityConst,
                           in.roughnessConst, in.metallicConst, in.opacityThreshold};
  std::copy(values, values + 7, out);
  return true;
}

HdAkariAtlasCell
HdAkariTextureAtlas::FindCell(std::string const &materialKey) const
{
  std::lock_guard<std::mutex> lock(_mutex);
  const auto it = _cells.find(materialKey);
  return it == _cells.end() ? HdAkariAtlasCell() : it->second;
}

void
HdAkariTextureAtlas::SetConstantsPtexMap(std::string const &materialKey, int map)
{
  std::lock_guard<std::mutex> lock(_mutex);
  auto it = _constantIndex.find(materialKey);
  if (it == _constantIndex.end()) return;

  float *row = _constants.data() + size_t(it->second) * kConstantTexels * 4;
  if (row[11] == float(map + 1)) return;

  row[11] = float(map + 1);
  _constantsDirtyLo = std::min(_constantsDirtyLo, it->second);
  _constantsDirtyHi = std::max(_constantsDirtyHi, it->second + 1);
}

void
HdAkariTextureAtlas::BakeChannel(uint8_t *target, int stride, int px0, int py0, int regionW, int regionH,
                                 int channelIndex, std::string const &texPath, float fallbackConst,
                                 int tileMinU, int tileMinV, int tileMaxU, int tileMaxV, int sourceChannel,
                                 bool invert, GfVec4f remap, bool squareRoot, bool decodeSRGB,
                                 HdAkariAtlasRegion const &part)
{
  FillChannelRect(target, stride, px0, py0, regionW, regionH, channelIndex, fallbackConst);
  if (texPath.empty() || tileMinU == INT_MAX) return;

  const int spanU = tileMaxU - tileMinU + 1;
  const int spanV = tileMaxV - tileMinV + 1;

  for (int tv = tileMinV; tv <= tileMaxV; ++tv) {
    for (int tu = tileMinU; tu <= tileMaxU; ++tu) {
      std::string tilePath = AkariImaging::Atlas::resolveUdimTile(texPath, tu, tv);
      std::vector<float> srcPixels;
      int srcW = 0, srcH = 0, nComp = 0;
      if (!DecodeTile(tilePath, decodeSRGB, srcPixels, srcW, srcH, nComp, part)) continue;

      // An alpha read from a texture without one is opaque, so the constant stands.
      if (sourceChannel >= nComp && nComp != 1) continue;

      // Apply an inverted mask, then a range or clamp that a graph puts after the image.
      const bool remapped = remap != GfVec4f(1.0f, 0.0f, 0.0f, 1.0f);
      if (invert || remapped || squareRoot) {
        const size_t channel = size_t(std::min(sourceChannel, nComp - 1));
        for (size_t i = 0; i < size_t(srcW) * size_t(srcH); ++i) {
          float &v = srcPixels[i * size_t(nComp) + channel];
          if (invert) v = 1.0f - v;
          if (remapped) v = std::clamp(v * remap[0] + remap[1], remap[2], remap[3]);
          if (squareRoot) v = std::sqrt(std::max(v, 0.0f));
        }
      }

      const int subX0 = px0 + ((tu - tileMinU) * regionW) / spanU;
      const int subX1 = px0 + ((tu - tileMinU + 1) * regionW) / spanU;
      const int subY0 = py0 + ((tv - tileMinV) * regionH) / spanV;
      const int subY1 = py0 + ((tv - tileMinV + 1) * regionH) / spanV;
      const int subW = std::max(1, subX1 - subX0);
      const int subH = std::max(1, subY1 - subY0);

      AkariImaging::Atlas::bakeChannelTile(target, stride, srcPixels.data(),
                                           srcW, srcH, nComp,
                                           sourceChannel, channelIndex,
                                           subX0, subY0, subW, subH);
    }
  }
}

void
HdAkariTextureAtlas::BakeColorChannel(uint8_t *target, int stride, bool decodeSRGB,
                                      int px0, int py0, int regionW, int regionH,
                                      std::string const &texPath, GfVec3f const &fallbackConst,
                                      int tileMinU, int tileMinV, int tileMaxU, int tileMaxV,
                                      HdAkariScalarSources const *mask, float heightSlope,
                                      HdAkariAtlasRegion const &part)
{
  FillColorRect(target, stride, px0, py0, regionW, regionH, fallbackConst);
  if (texPath.empty() || tileMinU == INT_MAX) return;

  // A mask is data, not color, so it reads raw unless its graph tags it sRGB, and it blends the two colors it picks
  // between.
  const bool masked = mask && mask->colorMask >= 0;
  if (masked && !mask->colorHighTexture) decodeSRGB = mask->colorMaskSRGB;

  const int spanU = tileMaxU - tileMinU + 1;
  const int spanV = tileMaxV - tileMinV + 1;

  for (int tv = tileMinV; tv <= tileMaxV; ++tv) {
    for (int tu = tileMinU; tu <= tileMaxU; ++tu) {
      std::string tilePath = AkariImaging::Atlas::resolveUdimTile(texPath, tu, tv);
      std::vector<float> srcPixels;
      int srcW = 0, srcH = 0, nComp = 0;
      if (!DecodeTile(tilePath, decodeSRGB, srcPixels, srcW, srcH, nComp, part)) continue;

      if (masked) {
        const int channel = std::min(mask->colorMask, nComp - 1);
        std::vector<float> blended(size_t(srcW) * size_t(srcH) * 3);
        for (size_t i = 0; i < size_t(srcW) * size_t(srcH); ++i) {
          float const *px = srcPixels.data() + i * size_t(nComp);
          const float t = std::clamp(px[channel], 0.0f, 1.0f);
          for (int c = 0; c < 3; ++c) {
            const float own = mask->colorHighTexture ? px[std::min(c, std::min(nComp, 3) - 1)] : 1.0f;
            const float high = mask->colorHigh[c] * own;
            blended[i * 3 + size_t(c)] = mask->colorLow[c] + (high - mask->colorLow[c]) * t;
          }
        }
        srcPixels.swap(blended);
        nComp = 3;
      }

      // An ACEScg map is converted to the Rec.709 primaries that Akari shades in.
      if (mask && mask->colorAcesCg && !masked && !(heightSlope > 0.0f) && nComp >= 3) {
        for (size_t i = 0; i < size_t(srcW) * size_t(srcH); ++i) {
          float *px = srcPixels.data() + i * size_t(nComp);
          const GfVec3f c = HdAkariAcesCgToRec709(GfVec3f(px[0], px[1], px[2]));
          for (int k = 0; k < 3; ++k) px[k] = std::max(c[k], 0.0f);
        }
      }

      // A gray image comes out in color once its hue and saturation turn.
      if (mask && mask->colorCorrect && !masked && !(heightSlope > 0.0f)) {
        const int count = std::min(nComp, 3);
        std::vector<float> corrected(size_t(srcW) * size_t(srcH) * 3);
        for (size_t i = 0; i < size_t(srcW) * size_t(srcH); ++i) {
          float const *px = srcPixels.data() + i * size_t(nComp);
          GfVec3f c(px[0], px[std::min(1, count - 1)], px[std::min(2, count - 1)]);
          CorrectColor(c, *mask);
          for (int k = 0; k < 3; ++k) corrected[i * 3 + size_t(k)] = c[k];
        }
        srcPixels.swap(corrected);
        nComp = 3;
      }

      // A height map tilts the normal down its slope, wrapping at the edges since it tiles. Rows run down while v runs
      // up.
      if (heightSlope > 0.0f) {
        auto height = [&](int x, int y) {
          x = (x % srcW + srcW) % srcW;
          y = (y % srcH + srcH) % srcH;
          return srcPixels[(size_t(y) * size_t(srcW) + size_t(x)) * size_t(nComp)];
        };
        std::vector<float> normals(size_t(srcW) * size_t(srcH) * 3);
        for (int y = 0; y < srcH; ++y) {
          for (int x = 0; x < srcW; ++x) {
            const float du = 0.5f * (height(x + 1, y) - height(x - 1, y)) * heightSlope;
            const float dv = 0.5f * (height(x, y - 1) - height(x, y + 1)) * heightSlope;
            const float len = std::sqrt(du * du + dv * dv + 1.0f);
            float *n = normals.data() + (size_t(y) * size_t(srcW) + size_t(x)) * 3;
            n[0] = (128.0f - 127.0f * du / len) / 255.0f;
            n[1] = (128.0f - 127.0f * dv / len) / 255.0f;
            n[2] = 0.5f + 0.5f / len;
          }
        }
        srcPixels.swap(normals);
        nComp = 3;
      }

      const int subX0 = px0 + ((tu - tileMinU) * regionW) / spanU;
      const int subX1 = px0 + ((tu - tileMinU + 1) * regionW) / spanU;
      const int subY0 = py0 + ((tv - tileMinV) * regionH) / spanV;
      const int subY1 = py0 + ((tv - tileMinV + 1) * regionH) / spanV;
      const int subW = std::max(1, subX1 - subX0);
      const int subH = std::max(1, subY1 - subY0);

      AkariImaging::Atlas::bakeColorTile(target, stride,
                                         srcPixels.data(), srcW, srcH, nComp,
                                         subX0, subY0, subW, subH);
    }
  }
}

PXR_NAMESPACE_CLOSE_SCOPE
