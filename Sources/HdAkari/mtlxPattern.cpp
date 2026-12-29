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
# include <Gf/vec2f.h>
# include <Gf/vec2i.h>
# include <Gf/vec3f.h>
# include <Gf/vec4f.h>
# include <Sdf/assetPath.h>
# include <Tf/hash.h>
# include <Tf/stringUtils.h>
# include <Work/loops.h>
#else
# include <pxr/pxr.h>
# include <pxr/base/gf/vec2f.h>
# include <pxr/base/gf/vec2i.h>
# include <pxr/base/gf/vec3f.h>
# include <pxr/base/gf/vec4f.h>
# include <pxr/base/tf/hash.h>
# include <pxr/base/tf/stringUtils.h>
# include <pxr/base/work/loops.h>
# include <pxr/usd/sdf/assetPath.h>
#endif

#include "HdAkari/mtlxPattern.h"
#include "HdAkari/textureAtlas.h"

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <map>
#include <memory>
#include <mutex>
#include <optional>
#include <set>
#include <unordered_map>

PXR_NAMESPACE_OPEN_SCOPE

namespace {

const std::string kPrefix = "akari-pattern:";
constexpr int kSide = 1024;
/// The most that the math over a sharper image is kept at.
constexpr int kMostSide = 2048;

// MARK: noise, the way MaterialX defines it

uint32_t Rotate(uint32_t x, int k) { return (x << k) | (x >> (32 - k)); }

/// Bob Jenkins' final mix, which MaterialX hashes cells with.
uint32_t Hash(uint32_t a, uint32_t b, uint32_t c)
{
  c ^= b; c -= Rotate(b, 14);
  a ^= c; a -= Rotate(c, 11);
  b ^= a; b -= Rotate(a, 25);
  c ^= b; c -= Rotate(b, 16);
  a ^= c; a -= Rotate(c, 4);
  b ^= a; b -= Rotate(a, 14);
  c ^= b; c -= Rotate(b, 24);
  return c;
}

uint32_t HashCell(int x, int y)
{
  const uint32_t seed = 0xdeadbeefu + (2u << 2) + 13u;
  return Hash(seed + uint32_t(x), seed + uint32_t(y), seed);
}

uint32_t HashCell(int x, int y, int z)
{
  const uint32_t seed = 0xdeadbeefu + (3u << 2) + 13u;
  return Hash(seed + uint32_t(x), seed + uint32_t(y), seed + uint32_t(z));
}

float Unit(uint32_t bits) { return float(bits) / float(0xffffffffu); }

float Gradient(uint32_t hash, float x, float y)
{
  const uint32_t h = hash & 7u;
  const float u = h < 4u ? x : y;
  const float v = 2.0f * (h < 4u ? y : x);
  return ((h & 1u) ? -u : u) + ((h & 2u) ? -v : v);
}

float Fade(float t) { return t * t * t * (t * (t * 6.0f - 15.0f) + 10.0f); }

/// The cell that stands in for one past the end of a noise that repeats after `count` cells. A count of zero never repeats.
int Wrap(int cell, int count) { return count > 0 ? ((cell % count) + count) % count : cell; }

/// Perlin noise in as many channels as asked for, each from its own byte of the hash.
GfVec4f Perlin(float x, float y, int channels, GfVec2i const &repeat)
{
  const float fx = std::floor(x), fy = std::floor(y);
  const int x0 = Wrap(int(fx), repeat[0]), x1 = Wrap(int(fx) + 1, repeat[0]);
  const int y0 = Wrap(int(fy), repeat[1]), y1 = Wrap(int(fy) + 1, repeat[1]);
  const float px = x - fx, py = y - fy;
  const float u = Fade(px), v = Fade(py);
  const uint32_t h[4] = {HashCell(x0, y0), HashCell(x1, y0), HashCell(x0, y1), HashCell(x1, y1)};

  GfVec4f out(0.0f);
  for (int c = 0; c < channels; ++c) {
    const int shift = 8 * c;
    const uint32_t mask = channels > 1 ? 0xffu : 0xffffffffu;
    const float a = Gradient((h[0] >> shift) & mask, px, py);
    const float b = Gradient((h[1] >> shift) & mask, px - 1.0f, py);
    const float d = Gradient((h[2] >> shift) & mask, px, py - 1.0f);
    const float e = Gradient((h[3] >> shift) & mask, px - 1.0f, py - 1.0f);
    out[c] = 0.6616f * ((1.0f - v) * (a * (1.0f - u) + b * u) + v * (d * (1.0f - u) + e * u));
  }
  return channels > 1 ? out : GfVec4f(out[0]);
}

GfVec4f Fractal(float x, float y, int octaves, float lacunarity, float diminish, int channels, GfVec2i repeat)
{
  GfVec4f sum(0.0f);
  float amplitude = 1.0f;
  for (int i = 0; i < octaves; ++i) {
    sum += Perlin(x, y, channels, repeat) * amplitude;
    amplitude *= diminish;
    repeat *= int(lacunarity);
    x *= lacunarity;
    y *= lacunarity;
  }
  return sum;
}

float Worley(float x, float y, float jitter, GfVec2i const &repeat)
{
  const int ix = int(std::floor(x)), iy = int(std::floor(y));
  const float px = x - std::floor(x), py = y - std::floor(y);
  float nearest = 1e6f;
  for (int i = -1; i <= 1; ++i) {
    for (int j = -1; j <= 1; ++j) {
      const int cx = Wrap(ix + i, repeat[0]), cy = Wrap(iy + j, repeat[1]);
      const float ox = (Unit(HashCell(cx, cy, 0)) - 0.5f) * jitter + 0.5f;
      const float oy = (Unit(HashCell(cx, cy, 1)) - 0.5f) * jitter + 0.5f;
      const float dx = float(i) + ox - px, dy = float(j) + oy - py;
      nearest = std::min(nearest, dx * dx + dy * dy);
    }
  }
  return std::sqrt(nearest);
}

// MARK: colors

GfVec4f ToHsv(GfVec4f const &c)
{
  const float high = std::max({c[0], c[1], c[2]}), low = std::min({c[0], c[1], c[2]}), span = high - low;
  if (span <= 0.0f) return GfVec4f(0.0f, 0.0f, high, c[3]);

  float hue = c[0] >= high ? (c[1] - c[2]) / span : c[1] >= high ? 2.0f + (c[2] - c[0]) / span
                                                                 : 4.0f + (c[0] - c[1]) / span;
  hue /= 6.0f;
  return GfVec4f(hue < 0.0f ? hue + 1.0f : hue, high > 0.0f ? span / high : 0.0f, high, c[3]);
}

GfVec4f FromHsv(GfVec4f const &c)
{
  const float hue = 6.0f * (c[0] - std::floor(c[0])), f = hue - std::floor(hue);
  const float v = c[2], p = v * (1.0f - c[1]), q = v * (1.0f - c[1] * f), t = v * (1.0f - c[1] * (1.0f - f));
  switch (int(hue)) {
    case 0: return GfVec4f(v, t, p, c[3]);
    case 1: return GfVec4f(q, v, p, c[3]);
    case 2: return GfVec4f(p, v, t, c[3]);
    case 3: return GfVec4f(p, q, v, c[3]);
    case 4: return GfVec4f(t, p, v, c[3]);
    default: return GfVec4f(v, p, q, c[3]);
  }
}

float Luminance(GfVec4f const &c) { return 0.2722287f * c[0] + 0.6740818f * c[1] + 0.0536895f * c[2]; }

float Smooth(float x, float low, float high)
{
  if (high <= low) return x < low ? 0.0f : 1.0f;
  const float t = std::clamp((x - low) / (high - low), 0.0f, 1.0f);
  return t * t * (3.0f - 2.0f * t);
}

float SafeDivide(float a, float b) { return std::abs(b) < 1e-8f ? 0.0f : a / b; }

// MARK: programs

/// An image that a pattern reads, kept as linear floats.
struct Picture
{
  std::vector<float> pixels;
  int width = 0, height = 0, comps = 0;

  GfVec4f Texel(int x, int y) const
  {
    x = ((x % width) + width) % width;
    y = ((y % height) + height) % height;
    float const *p = &pixels[(size_t(y) * size_t(width) + size_t(x)) * size_t(comps)];
    if (comps < 3) return GfVec4f(p[0]);
    return GfVec4f(p[0], p[1], p[2], comps > 3 ? p[3] : 1.0f);
  }

  GfVec4f At(float u, float v) const
  {
    const float x = u * float(width) - 0.5f, y = v * float(height) - 0.5f;
    const int ix = int(std::floor(x)), iy = int(std::floor(y));
    const float fx = x - std::floor(x), fy = y - std::floor(y);
    return (Texel(ix, iy) * (1.0f - fx) + Texel(ix + 1, iy) * fx) * (1.0f - fy)
         + (Texel(ix, iy + 1) * (1.0f - fx) + Texel(ix + 1, iy + 1) * fx) * fy;
  }
};

/// What one step works out for a texel from the values of the steps before it. A number fills all four channels, so
/// numbers and colors go through the same math.
using Work = GfVec4f (*)(GfVec4f const *in, struct Step const &step);

struct Step
{
  Work work = nullptr;
  /// The steps it reads, by their place in the program.
  std::vector<int> in;
  /// What it gives everywhere when there is nothing to work out.
  GfVec4f constant = GfVec4f(0.0f);
  int channels = 1;
  std::shared_ptr<Picture> picture;
  /// How far its value moves from one tile of the uvs to the next, which is nothing for a pattern that repeats.
  std::optional<GfVec2f> drift;
  /// How many cells a noise has along one tile, so that its last cell meets its first. It is zero when they don't fit.
  GfVec2i repeat = GfVec2i(0);
};

struct Program
{
  std::vector<Step> steps;
  int comps = 1;
  /// How many texels it is along each side.
  int side = kSide;
};

/// An input of a node and what it holds while nothing is given.
struct Input
{
  const char *name;
  GfVec4f fallback;
};

/// A kind of node: its inputs in the order that its work reads them.
struct Rule
{
  std::vector<Input> inputs;
  Work work;
};

template <typename F>
GfVec4f Each(F f)
{
  return GfVec4f(f(0), f(1), f(2), f(3));
}

/// The nodes that a pattern can be made of. An input named texcoord reads the uvs while nothing feeds it.
std::unordered_map<std::string, Rule> const &Rules()
{
  using V = GfVec4f;
  using S = Step;
  const V zero(0.0f), one(1.0f), half(0.5f);

  static const std::unordered_map<std::string, Rule> rules = {
    // patterns
    {"noise2d", {{{"texcoord", zero}, {"amplitude", one}, {"pivot", zero}},
      [](V const *in, S const &s) { return GfCompMult(Perlin(in[0][0], in[0][1], s.channels, s.repeat), in[1]) + in[2]; }}},
    {"fractal2d", {{{"texcoord", zero}, {"amplitude", one}, {"octaves", V(3.0f)}, {"lacunarity", V(2.0f)}, {"diminish", half}},
      [](V const *in, S const &s) {
        return GfCompMult(Fractal(in[0][0], in[0][1], std::clamp(int(in[2][0]), 1, 12), in[3][0], in[4][0], s.channels,
                                  s.repeat), in[1]);
      }}},
    {"cellnoise2d", {{{"texcoord", zero}},
      [](V const *in, S const &s) {
        return V(Unit(HashCell(Wrap(int(std::floor(in[0][0])), s.repeat[0]), Wrap(int(std::floor(in[0][1])), s.repeat[1]))));
      }}},
    {"worleynoise2d", {{{"texcoord", zero}, {"jitter", one}},
      [](V const *in, S const &s) { return V(Worley(in[0][0], in[0][1], in[1][0], s.repeat)); }}},
    {"checkerboard", {{{"texcoord", zero}, {"color1", one}, {"color2", zero}, {"uvtiling", V(8.0f)}, {"uvoffset", zero}},
      [](V const *in, S const &) {
        const int x = int(std::floor(in[0][0] * in[3][0] - in[4][0])), y = int(std::floor(in[0][1] * in[3][1] - in[4][1]));
        return ((x + y) & 1) ? in[2] : in[1];
      }}},
    {"ramplr", {{{"texcoord", zero}, {"valuel", zero}, {"valuer", zero}},
      [](V const *in, S const &) { return GfLerp(std::clamp(in[0][0], 0.0f, 1.0f), in[1], in[2]); }}},
    {"ramptb", {{{"texcoord", zero}, {"valuet", zero}, {"valueb", zero}},
      [](V const *in, S const &) { return GfLerp(std::clamp(in[0][1], 0.0f, 1.0f), in[2], in[1]); }}},
    {"ramp4", {{{"texcoord", zero}, {"valuetl", zero}, {"valuetr", zero}, {"valuebl", zero}, {"valuebr", zero}},
      [](V const *in, S const &) {
        const float u = std::clamp(in[0][0], 0.0f, 1.0f), v = std::clamp(in[0][1], 0.0f, 1.0f);
        return GfLerp(v, GfLerp(u, in[3], in[4]), GfLerp(u, in[1], in[2]));
      }}},
    {"splitlr", {{{"texcoord", zero}, {"valuel", zero}, {"valuer", zero}, {"center", half}},
      [](V const *in, S const &) { return in[0][0] < in[3][0] ? in[1] : in[2]; }}},
    {"splittb", {{{"texcoord", zero}, {"valuet", zero}, {"valueb", zero}, {"center", half}},
      [](V const *in, S const &) { return in[0][1] < in[3][0] ? in[2] : in[1]; }}},
    {"image", {{{"texcoord", zero}},
      [](V const *in, S const &s) { return s.picture ? s.picture->At(in[0][0], in[0][1]) : s.constant; }}},
    {"tiledimage", {{{"texcoord", zero}, {"uvtiling", one}, {"uvoffset", zero}},
      [](V const *in, S const &s) {
        return s.picture ? s.picture->At(in[0][0] * in[1][0] - in[2][0], in[0][1] * in[1][1] - in[2][1]) : s.constant;
      }}},

    // where it is
    {"place2d", {{{"texcoord", zero}, {"pivot", zero}, {"scale", one}, {"rotate", zero}, {"offset", zero}},
      [](V const *in, S const &) {
        const float x = SafeDivide(in[0][0] - in[1][0], in[2][0]), y = SafeDivide(in[0][1] - in[1][1], in[2][1]);
        const float turn = -in[3][0] * float(M_PI) / 180.0f, c = std::cos(turn), s = std::sin(turn);
        return V(c * x + s * y - in[4][0] + in[1][0], -s * x + c * y - in[4][1] + in[1][1], 0.0f, 0.0f);
      }}},
    {"rotate2d", {{{"in", zero}, {"amount", zero}},
      [](V const *in, S const &) {
        const float turn = in[1][0] * float(M_PI) / 180.0f, c = std::cos(turn), s = std::sin(turn);
        return V(c * in[0][0] + s * in[0][1], -s * in[0][0] + c * in[0][1], 0.0f, 0.0f);
      }}},

    // math
    {"add", {{{"in1", zero}, {"in2", zero}}, [](V const *in, S const &) { return in[0] + in[1]; }}},
    {"subtract", {{{"in1", zero}, {"in2", zero}}, [](V const *in, S const &) { return in[0] - in[1]; }}},
    {"multiply", {{{"in1", zero}, {"in2", one}}, [](V const *in, S const &) { return GfCompMult(in[0], in[1]); }}},
    {"divide", {{{"in1", zero}, {"in2", one}},
      [](V const *in, S const &) { return Each([&](int i) { return SafeDivide(in[0][i], in[1][i]); }); }}},
    {"modulo", {{{"in1", zero}, {"in2", one}},
      [](V const *in, S const &) {
        return Each([&](int i) { return in[0][i] - in[1][i] * std::floor(SafeDivide(in[0][i], in[1][i])); });
      }}},
    {"power", {{{"in1", zero}, {"in2", one}},
      [](V const *in, S const &) { return Each([&](int i) { return std::pow(std::max(in[0][i], 0.0f), in[1][i]); }); }}},
    {"min", {{{"in1", zero}, {"in2", zero}},
      [](V const *in, S const &) { return Each([&](int i) { return std::min(in[0][i], in[1][i]); }); }}},
    {"max", {{{"in1", zero}, {"in2", zero}},
      [](V const *in, S const &) { return Each([&](int i) { return std::max(in[0][i], in[1][i]); }); }}},
    {"absval", {{{"in", zero}}, [](V const *in, S const &) { return Each([&](int i) { return std::abs(in[0][i]); }); }}},
    {"floor", {{{"in", zero}}, [](V const *in, S const &) { return Each([&](int i) { return std::floor(in[0][i]); }); }}},
    {"ceil", {{{"in", zero}}, [](V const *in, S const &) { return Each([&](int i) { return std::ceil(in[0][i]); }); }}},
    {"round", {{{"in", zero}}, [](V const *in, S const &) { return Each([&](int i) { return std::round(in[0][i]); }); }}},
    {"sin", {{{"in", zero}}, [](V const *in, S const &) { return Each([&](int i) { return std::sin(in[0][i]); }); }}},
    {"cos", {{{"in", zero}}, [](V const *in, S const &) { return Each([&](int i) { return std::cos(in[0][i]); }); }}},
    {"sqrt", {{{"in", zero}},
      [](V const *in, S const &) { return Each([&](int i) { return std::sqrt(std::max(in[0][i], 0.0f)); }); }}},
    {"invert", {{{"in", zero}, {"amount", one}}, [](V const *in, S const &) { return in[1] - in[0]; }}},
    {"clamp", {{{"in", zero}, {"low", zero}, {"high", one}},
      [](V const *in, S const &) {
        return Each([&](int i) { return std::min(std::max(in[0][i], in[1][i]), in[2][i]); });
      }}},
    {"smoothstep", {{{"in", zero}, {"low", zero}, {"high", one}},
      [](V const *in, S const &) { return Each([&](int i) { return Smooth(in[0][i], in[1][i], in[2][i]); }); }}},
    {"remap", {{{"in", zero}, {"inlow", zero}, {"inhigh", one}, {"outlow", zero}, {"outhigh", one}},
      [](V const *in, S const &) {
        return Each([&](int i) {
          return in[3][i] + SafeDivide(in[0][i] - in[1][i], in[2][i] - in[1][i]) * (in[4][i] - in[3][i]);
        });
      }}},
    {"range", {{{"in", zero}, {"inlow", zero}, {"inhigh", one}, {"gamma", one}, {"outlow", zero}, {"outhigh", one}, {"doclamp", zero}},
      [](V const *in, S const &) {
        return Each([&](int i) {
          const float t = SafeDivide(in[0][i] - in[1][i], in[2][i] - in[1][i]);
          const float bent = std::copysign(std::pow(std::abs(t), SafeDivide(1.0f, in[3][i])), t);
          const float out = in[4][i] + bent * (in[5][i] - in[4][i]);
          return in[6][0] > 0.5f ? std::clamp(out, std::min(in[4][i], in[5][i]), std::max(in[4][i], in[5][i])) : out;
        });
      }}},
    {"contrast", {{{"in", zero}, {"amount", one}, {"pivot", half}},
      [](V const *in, S const &) { return GfCompMult(in[0] - in[2], in[1]) + in[2]; }}},
    {"mix", {{{"bg", zero}, {"fg", zero}, {"mix", zero}},
      [](V const *in, S const &) { return Each([&](int i) { return in[0][i] + (in[1][i] - in[0][i]) * in[2][i]; }); }}},
    {"ifgreater", {{{"value1", one}, {"value2", zero}, {"in1", zero}, {"in2", zero}},
      [](V const *in, S const &) { return in[0][0] > in[1][0] ? in[2] : in[3]; }}},

    // colors and channels
    {"constant", {{{"value", zero}}, [](V const *in, S const &) { return in[0]; }}},
    {"convert", {{{"in", zero}}, [](V const *in, S const &) { return in[0]; }}},
    {"dot", {{{"in", zero}}, [](V const *in, S const &) { return in[0]; }}},
    {"extract", {{{"in", zero}, {"index", zero}},
      [](V const *in, S const &) { return V(in[0][std::clamp(int(in[1][0]), 0, 3)]); }}},
    {"combine2", {{{"in1", zero}, {"in2", zero}}, [](V const *in, S const &) { return V(in[0][0], in[1][0], 0.0f, 0.0f); }}},
    {"combine3", {{{"in1", zero}, {"in2", zero}, {"in3", zero}},
      [](V const *in, S const &) { return V(in[0][0], in[1][0], in[2][0], 1.0f); }}},
    {"luminance", {{{"in", zero}}, [](V const *in, S const &) { return V(Luminance(in[0])); }}},
    {"saturate", {{{"in", zero}, {"amount", one}},
      [](V const *in, S const &) { return GfLerp(in[1][0], V(Luminance(in[0])), in[0]); }}},
    {"hsvadjust", {{{"in", zero}, {"amount", V(0.0f, 1.0f, 1.0f, 0.0f)}},
      [](V const *in, S const &) {
        V c = ToHsv(in[0]);
        c = V(c[0] + in[1][0], std::clamp(c[1] * in[1][1], 0.0f, 1.0f), c[2] * in[1][2], c[3]);
        return FromHsv(c);
      }}},
  };
  return rules;
}

// MARK: reading networks

/// Returns a node's kind without its types, such as noise2d for ND_noise2d_float.
std::string Kind(HdMaterialNode const &node)
{
  std::string id = node.identifier.GetString();
  if (!TfStringStartsWith(id, "ND_")) return std::string();
  id = id.substr(3);
  const size_t cut = id.find('_');
  return cut == std::string::npos ? id : id.substr(0, cut);
}

/// Returns how many channels a node gives, which its last type says.
int Channels(HdMaterialNode const &node, TfToken const &output)
{
  if (TfStringStartsWith(Kind(node), "separate")) return 1;
  std::string const &id = node.identifier.GetString();
  if (TfStringStartsWith(id, "ND_extract_")) return 1;

  static const std::pair<const char *, int> types[] = {
    {"color3", 3}, {"vector3", 3}, {"color4", 4}, {"vector4", 4}, {"vector2", 2}, {"float", 1}, {"integer", 1},
  };
  int found = 1;
  size_t last = 0;
  for (auto const &type : types) {
    const size_t at = id.rfind(type.first);
    if (at != std::string::npos && at > last) {
      last = at;
      found = type.second;
    }
  }
  return found;
}

/// Reads a parameter of any type as four channels, with a number in all of them.
bool Read(HdMaterialNode const &node, std::string const &name, GfVec4f &out)
{
  auto it = node.parameters.find(TfToken(name));
  if (it == node.parameters.end()) return false;

  VtValue const &v = it->second;
  if (v.IsHolding<float>()) out = GfVec4f(v.UncheckedGet<float>());
  else if (v.IsHolding<double>()) out = GfVec4f(float(v.UncheckedGet<double>()));
  else if (v.IsHolding<int>()) out = GfVec4f(float(v.UncheckedGet<int>()));
  else if (v.IsHolding<bool>()) out = GfVec4f(v.UncheckedGet<bool>() ? 1.0f : 0.0f);
  else if (v.IsHolding<GfVec2f>()) out = GfVec4f(v.UncheckedGet<GfVec2f>()[0], v.UncheckedGet<GfVec2f>()[1], 0.0f, 0.0f);
  else if (v.IsHolding<GfVec3f>()) {
    GfVec3f const &c = v.UncheckedGet<GfVec3f>();
    out = GfVec4f(c[0], c[1], c[2], 1.0f);
  }
  else if (v.IsHolding<GfVec4f>()) out = v.UncheckedGet<GfVec4f>();
  else return false;
  return true;
}

/// Returns whether a kind is noise laid out in cells.
bool IsNoise(std::string const &kind)
{
  return kind == "noise2d" || kind == "fractal2d" || kind == "cellnoise2d" || kind == "worleynoise2d";
}

bool IsPicture(std::string const &kind) { return kind == "image" || kind == "tiledimage"; }

/// Returns whether a kind makes a pattern out of nothing but where it is.
bool MakesPattern(std::string const &kind)
{
  static const std::set<std::string> kinds = {
    "noise2d", "fractal2d", "cellnoise2d", "worleynoise2d", "checkerboard", "ramplr", "ramptb", "ramp4", "splitlr",
    "splittb",
  };
  return kinds.count(kind) > 0;
}

/// Returns whether a kind is a whole surface, which takes its numbers without any lobes to follow.
bool IsWhole(std::string const &kind) { return kind == "open_pbr_surface" || kind == "standard_surface"; }

/// Writes the part of a network that leads up to one output as a program.
class Compiler
{
public:
  explicit Compiler(HdMaterialNetwork const &network)
  {
    for (HdMaterialNode const &node : network.nodes) _nodes[node.path] = &node;
    for (HdMaterialRelationship const &rel : network.relationships) _wires[{rel.outputId, rel.outputName}] = &rel;
  }

  HdMaterialNode const *Node(SdfPath const &path) const
  {
    auto it = _nodes.find(path);
    return it == _nodes.end() ? nullptr : it->second;
  }

  /// Returns whether every node up to this one can be worked out across the uvs.
  bool CanBake(SdfPath const &path)
  {
    auto known = _bakes.find(path);
    if (known != _bakes.end()) return known->second;

    _bakes[path] = false;  // a loop never bakes
    HdMaterialNode const *node = Node(path);
    if (!node) return false;

    const std::string kind = Kind(*node);
    bool can = kind == "texcoord" || TfStringStartsWith(kind, "separate") || Rules().count(kind) > 0;
    for (auto const &wire : _wires) {
      if (can && wire.first.first == path) can = CanBake(wire.second->inputId);
    }
    return _bakes[path] = can;
  }

  /// Returns whether what a node gives has a pattern in it. Uvs that only place an image are not one, since an image
  /// keeps all of its own detail.
  bool HasPattern(SdfPath const &path, bool placesImage = false)
  {
    HdMaterialNode const *node = Node(path);
    if (!node) return false;

    const std::string kind = Kind(*node);
    if (MakesPattern(kind)) return true;
    if (kind == "texcoord") return !placesImage;
    for (auto const &wire : _wires) {
      if (wire.first.first == path && HasPattern(wire.second->inputId, placesImage || IsPicture(kind))) return true;
    }
    return false;
  }

  /// Returns whether a number comes from an image through math that the surface can't follow by itself, which is
  /// anything but picking a channel and moving its range.
  bool HasMath(SdfPath const &path) { return HasImage(path) && !IsPlain(path); }

  /// Adds the steps up to a node's output and returns the place of the last.
  int Add(SdfPath const &path, TfToken const &output)
  {
    const std::string key = path.GetString() + "." + output.GetString();
    auto known = _places.find(key);
    if (known != _places.end()) return known->second;

    HdMaterialNode const &node = *Node(path);
    const std::string kind = Kind(node);
    int place = 0;
    if (kind == "texcoord") place = Uvs();
    else if (TfStringStartsWith(kind, "separate")) place = Split(node, output);
    else place = Fill(node, kind);
    return _places[key] = place;
  }

  Program program;

private:
  bool HasImage(SdfPath const &path)
  {
    HdMaterialNode const *node = Node(path);
    if (!node) return false;
    if (IsPicture(Kind(*node))) return true;
    return std::any_of(_wires.begin(), _wires.end(), [&](auto const &wire) {
      return wire.first.first == path && HasImage(wire.second->inputId);
    });
  }

  bool IsPlain(SdfPath const &path)
  {
    static const std::set<std::string> plain = {"extract", "separate2", "separate3", "separate4", "range", "remap",
                                                "clamp", "convert", "dot"};
    HdMaterialNode const *node = Node(path);
    if (!node) return false;

    const std::string kind = Kind(*node);
    if (IsPicture(kind)) return true;
    auto wire = _wires.find({path, TfToken("in")});
    return plain.count(kind) > 0 && wire != _wires.end() && IsPlain(wire->second->inputId);
  }

  int Push(Step step)
  {
    program.steps.push_back(std::move(step));
    return int(program.steps.size()) - 1;
  }

  /// The first step is always the uvs, which the run fills in by itself.
  int Uvs()
  {
    if (program.steps.empty()) {
      Step uvs;
      uvs.drift = GfVec2f(1.0f);
      Push(std::move(uvs));
    }
    return 0;
  }

  int Constant(GfVec4f const &value)
  {
    Uvs();
    Step step;
    step.constant = value;
    step.drift = GfVec2f(0.0f);
    return Push(std::move(step));
  }

  int Split(HdMaterialNode const &node, TfToken const &output)
  {
    std::string const &name = output.GetString();
    const char last = name.empty() ? 'x' : name.back();
    const int channel = last == 'g' || last == 'y' ? 1 : last == 'b' || last == 'z' ? 2 : last == 'a' || last == 'w' ? 3 : 0;
    Step step;
    step.in = {Read(node, "in", GfVec4f(0.0f)), Constant(GfVec4f(float(channel)))};
    step.work = Rules().at("extract").work;
    return Push(std::move(step));
  }

  int Read(HdMaterialNode const &node, std::string const &name, GfVec4f const &fallback)
  {
    auto wire = _wires.find({node.path, TfToken(name)});
    if (wire != _wires.end()) return Add(wire->second->inputId, wire->second->inputName);
    if (name == "texcoord") return Uvs();

    GfVec4f value = fallback;
    PXR_NS::Read(node, name, value);
    return Constant(value);
  }

  int Fill(HdMaterialNode const &node, std::string const &kind)
  {
    Rule const &rule = Rules().at(kind);
    Step step;
    step.work = rule.work;
    step.channels = std::min(Channels(node, TfToken()), 3);
    for (Input const &input : rule.inputs) step.in.push_back(Read(node, input.name, input.fallback));
    if (IsPicture(kind)) Load(node, step);
    if (IsNoise(kind)) step.repeat = Cells(step, kind);
    step.drift = Drift(step, kind);
    return Push(std::move(step));
  }

  Step const &In(Step const &step, size_t k) const { return program.steps[size_t(step.in[k])]; }

  /// Returns whether an input is the same number everywhere.
  bool IsFixed(Step const &step, size_t k) const { return step.in[k] != 0 && !In(step, k).work; }

  /// Counts the cells of a noise along one tile, for a noise that a whole number of them fits. A single cell would look
  /// the same everywhere, so it is left alone.
  GfVec2i Cells(Step const &step, std::string const &kind) const
  {
    std::optional<GfVec2f> const &across = In(step, 0).drift;
    if (!across) return GfVec2i(0);

    // finer noise fits only when every octave is a whole number of times finer
    if (kind == "fractal2d") {
      const float finer = In(step, 3).constant[0];
      if (!IsFixed(step, 3) || finer < 1.0f || finer != std::floor(finer)) return GfVec2i(0);
    }

    const GfVec2i cells(int(std::lround((*across)[0])), int(std::lround((*across)[1])));
    const bool fits = (*across - GfVec2f(cells)).GetLength() < 0.01f && cells[0] > 1 && cells[1] > 1;
    return fits ? cells : GfVec2i(0);
  }

  /// Follows how far a value moves from one tile to the next through the nodes that place and bend the uvs.
  std::optional<GfVec2f> Drift(Step const &step, std::string const &kind) const
  {
    if (IsNoise(kind) && step.repeat[0] > 0) return GfVec2f(0.0f);

    for (int k : step.in) {
      if (!program.steps[size_t(k)].drift) return std::nullopt;
    }

    const auto drift = [&](size_t k) { return *In(step, k).drift; };
    if (kind == "add") return drift(0) + drift(1);
    if (kind == "subtract") return drift(0) - drift(1);
    if (kind == "place2d" && IsFixed(step, 2) && IsFixed(step, 3) && In(step, 3).constant[0] == 0.0f) {
      GfVec4f const &size = In(step, 2).constant;
      return GfVec2f(SafeDivide(drift(0)[0], size[0]), SafeDivide(drift(0)[1], size[1])) - drift(4);
    }

    // anything else repeats only when all that goes into it does
    for (int k : step.in) {
      if (*program.steps[size_t(k)].drift != GfVec2f(0.0f)) return std::nullopt;
    }
    return GfVec2f(0.0f);
  }

  void Load(HdMaterialNode const &node, Step &step)
  {
    PXR_NS::Read(node, "default", step.constant);
    auto file = node.parameters.find(TfToken("file"));
    if (file == node.parameters.end() || !file->second.IsHolding<SdfAssetPath>()) return;

    SdfAssetPath const &asset = file->second.UncheckedGet<SdfAssetPath>();
    std::string const &path = asset.GetResolvedPath().empty() ? asset.GetAssetPath() : asset.GetResolvedPath();
    const bool isColor = node.identifier.GetString().find("_color") != std::string::npos;
    auto picture = std::make_shared<Picture>();
    if (HdAkariReadImage(path, isColor && !IsLinear(node), picture->pixels, picture->width, picture->height, picture->comps)) {
      program.side = std::clamp(std::max(picture->width, picture->height), program.side, kMostSide);
      step.picture = std::move(picture);
    }
  }

  static bool IsLinear(HdMaterialNode const &node)
  {
    auto it = node.parameters.find(TfToken("colorSpace:file"));
    if (it == node.parameters.end()) return false;

    const std::string space = it->second.IsHolding<TfToken>() ? it->second.UncheckedGet<TfToken>().GetString()
                            : it->second.IsHolding<std::string>() ? it->second.UncheckedGet<std::string>() : "";
    return TfStringStartsWith(space, "lin_") || space == "acescg" || space == "raw" || space == "none";
  }

  std::map<SdfPath, HdMaterialNode const *> _nodes;
  std::map<std::pair<SdfPath, TfToken>, HdMaterialRelationship const *> _wires;
  std::map<SdfPath, bool> _bakes;
  std::unordered_map<std::string, int> _places;
};

/// Sums up everything a program does, so that the same pattern always has the same name.
size_t Sum(Program const &program)
{
  size_t sum = TfHash::Combine(program.comps, program.side);
  for (Step const &step : program.steps) {
    sum = TfHash::Combine(sum, reinterpret_cast<uintptr_t>(step.work), step.in, step.constant, step.channels);
    if (step.picture) sum = TfHash::Combine(sum, step.picture->width, step.picture->height, step.picture->pixels);
  }
  return sum;
}

/// Every pattern met so far by its path. They are small, since only their steps are kept.
struct Shelf
{
  std::mutex lock;
  std::unordered_map<std::string, std::shared_ptr<Program const>> programs;

  static Shelf &Shared()
  {
    static Shelf shelf;
    return shelf;
  }

  std::shared_ptr<Program const> Find(std::string const &path)
  {
    std::lock_guard<std::mutex> guard(lock);
    auto it = programs.find(path);
    return it == programs.end() ? nullptr : it->second;
  }
};

/// Runs a program over a row of texels, one step at a time, which keeps each step's loop tight.
void RunRow(Program const &program, int row, std::vector<GfVec4f> &values, float *out)
{
  const int side = program.side;
  const float v = (float(row) + 0.5f) / float(side);
  std::vector<GfVec4f> in;
  for (size_t i = 0; i < program.steps.size(); ++i) {
    Step const &step = program.steps[i];
    GfVec4f *mine = &values[i * size_t(side)];
    if (i == 0) {
      for (int x = 0; x < side; ++x) mine[x] = GfVec4f((float(x) + 0.5f) / float(side), v, 0.0f, 0.0f);
      continue;
    }
    if (!step.work) continue;

    in.resize(step.in.size());
    for (int x = 0; x < side; ++x) {
      for (size_t k = 0; k < step.in.size(); ++k) in[k] = values[size_t(step.in[k]) * size_t(side) + size_t(x)];
      mine[x] = step.work(in.data(), step);
    }
  }

  GfVec4f const *last = &values[(program.steps.size() - 1) * size_t(side)];
  for (int x = 0; x < side; ++x) {
    for (int c = 0; c < program.comps; ++c) out[x * program.comps + c] = last[x][c];
  }
}

}  // namespace

bool HdAkariIsPattern(std::string const &path) { return TfStringStartsWith(path, kPrefix); }

int HdAkariPatternSide(std::string const &path)
{
  const std::shared_ptr<Program const> program = Shelf::Shared().Find(path);
  return program ? program->side : 0;
}

bool HdAkariReadPattern(std::string const &path, std::vector<float> &pixels, int &comps)
{
  const std::shared_ptr<Program const> program = Shelf::Shared().Find(path);
  if (!program) return false;

  const int side = program->side;
  comps = program->comps;
  pixels.resize(size_t(side) * size_t(side) * size_t(comps));
  WorkParallelForN(size_t(side), [&](size_t begin, size_t end) {
    // what never changes is filled in once for all of this worker's rows
    std::vector<GfVec4f> values(program->steps.size() * size_t(side));
    for (size_t i = 0; i < program->steps.size(); ++i) {
      std::fill_n(values.begin() + long(i * size_t(side)), side, program->steps[i].constant);
    }
    for (size_t row = begin; row < end; ++row) {
      RunRow(*program, int(row), values, &pixels[row * size_t(side) * size_t(comps)]);
    }
  });
  return true;
}

HdMaterialNetwork HdAkariBakePatterns(HdMaterialNetwork const &network)
{
  // most materials have no pattern, and they are told apart by a glance at their nodes
  const bool worthLooking = std::any_of(network.nodes.begin(), network.nodes.end(), [](HdMaterialNode const &node) {
    const std::string kind = Kind(node);
    return MakesPattern(kind) || kind == "texcoord" || IsWhole(kind);
  });
  if (!worthLooking) return network;

  HdMaterialNetwork out = network;
  std::set<SdfPath> made;
  for (HdMaterialRelationship &rel : out.relationships) {
    Compiler compiler(network);
    HdMaterialNode const *user = compiler.Node(rel.outputId);
    if (!user || compiler.CanBake(rel.outputId) || !compiler.CanBake(rel.inputId)) continue;

    const int channels = Channels(*compiler.Node(rel.inputId), rel.inputName);
    const bool hasMath = channels == 1 && IsWhole(Kind(*user)) && compiler.HasMath(rel.inputId);
    if (!hasMath && !compiler.HasPattern(rel.inputId)) continue;

    // image nodes that the renderer reads as they are keep their placement
    if (rel.outputName == TfToken("texcoord")) continue;

    compiler.program.comps = channels == 1 ? 1 : 3;
    compiler.Add(rel.inputId, rel.inputName);
    const std::string path = kPrefix + TfStringPrintf("%016zx", Sum(compiler.program));
    {
      Shelf &shelf = Shelf::Shared();
      std::lock_guard<std::mutex> guard(shelf.lock);
      shelf.programs.emplace(path, std::make_shared<Program const>(std::move(compiler.program)));
    }

    const SdfPath image = rel.inputId.AppendProperty(TfToken("baked_" + rel.inputName.GetString()));
    if (made.insert(image).second) {
      HdMaterialNode node;
      node.path = image;
      node.identifier = TfToken(channels == 1 ? "ND_image_float" : "ND_image_color3");
      node.parameters[TfToken("file")] = VtValue(SdfAssetPath(path, path));
      node.parameters[TfToken("colorSpace:file")] = VtValue(TfToken("lin_rec709"));
      out.nodes.push_back(std::move(node));
    }
    rel.inputId = image;
    rel.inputName = TfToken("out");
  }
  return out;
}

PXR_NAMESPACE_CLOSE_SCOPE
