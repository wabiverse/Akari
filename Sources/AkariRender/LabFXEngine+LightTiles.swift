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

import AkariCore
import LabGL

extension Akari.LabFXEngine
{
  /// Tracks which lights can reach each tile of the gbuffer, so the resolve only walks the lights that can light a
  /// pixel.
  struct LightTiles
  {
    var kernel = Akari.ComputeKernel()

    /// The kernel failed to build, so the resolve walks every light as it did before.
    var failed = false

    /// A row of texels per tile, each holding sixty four lights as bits, sixteen to a channel.
    var texture: GLuint = 0
    var size = SIMD2<Int>(0, 0)

    /// What the resolve was last told about the lists.
    var uploadedInfo = SIMD4<Float>(-1, 0, 0, 0)
  }

  /// The side of a tile in pixels. One threadgroup gathers a tile.
  static let lightTileSize = 16

  /// The texels in a tile's list, one for each sixty four lights. Every thread of a tile tests one light, so a tile
  /// holds as many threads as there are lights.
  static let lightTileTexels = maxPointLights / 64

  /// Lists the lights each tile of this frame's gbuffer can be lit by, using the world space box around the tile's pixels.
  ///
  /// A pixel skips a light once its distance passes the light's reach, so a light whose reach misses the box around a tile's
  /// pixels adds nothing to any of them, and leaving it out of the tile's list leaves every pixel exactly as it was.
  func buildLightTiles(view: Akari.Matrix4)
  {
    let ready = encodeLightTiles(view: view)
    let info = SIMD4<Float>(ready ? 1 : 0,
                            Float(Self.lightTileSize),
                            0,
                            0)
    if info != pointLights.tiles.uploadedInfo
    {
      setVector(.lightTileInfo, info)
      pointLights.tiles.uploadedInfo = info
    }
  }

  private func encodeLightTiles(view: Akari.Matrix4) -> Bool
  {
    guard !pointLights.tiles.failed, !pointLights.lit.isEmpty, pointLights.texture != 0 else { return false }

    if pointLights.tiles.kernel.id == 0
    {
      pointLights.tiles.kernel = Akari.ComputeKernel(label: "akari-light-tiles",
                                                     glsl: Self.lightTilesGLSL,
                                                     msl: Self.lightTilesMSL,
                                                     threadgroup: SIMD3(Self.lightTileSize, Self.lightTileSize, 1))
      guard pointLights.tiles.kernel.wait()
      else
      {
        Akari.Log.error("lighting", "light tile kernel failed to compile, the resolve walks every light")
        pointLights.tiles.failed = true
        return false
      }
    }

    let position = runtime.texture(.gbuffer, named: .position)
    let normal = runtime.texture(.gbuffer, named: .normal)
    let render = sizes.render
    guard position != 0, normal != 0, render.width > 0, render.height > 0 else { return false }

    let tiles = SIMD2((render.width + Self.lightTileSize - 1) / Self.lightTileSize,
                      (render.height + Self.lightTileSize - 1) / Self.lightTileSize)
    guard ensureLightTileTexture(tiles) else { return false }

    let kernel = pointLights.tiles.kernel
    kernel.set(.invView, view.inverse())
    kernel.set(.params, SIMD4<Float>(Float(min(pointLights.lit.count, Self.maxPointLights)),
                                     0,
                                     Float(render.width),
                                     Float(render.height)))
    kernel.image(pointLights.tiles.texture,
                 at: 0,
                 format: GL_RGBA32F)
    kernel.sample(position, at: 1)
    kernel.sample(normal, at: 2)
    kernel.sample(pointLights.texture, at: 3)
    kernel.dispatch(tiles.x, tiles.y)

    return true
  }

  /// Grows the list texture to cover `tiles`. It only shrinks with the engine, since render scales come and go.
  private func ensureLightTileTexture(_ tiles: SIMD2<Int>) -> Bool
  {
    let current = pointLights.tiles.size
    if pointLights.tiles.texture != 0, current.x >= tiles.x, current.y >= tiles.y { return true }

    if pointLights.tiles.texture != 0 { gl.deleteTextures(count: 1, textures: &pointLights.tiles.texture) }
    pointLights.tiles.texture = 0

    let size = SIMD2(max(tiles.x, current.x), max(tiles.y, current.y))
    var texture: GLuint = 0
    gl.genTextures(count: 1, textures: &texture)
    guard texture != 0 else { return false }

    gl.bindTexture(target: GL_TEXTURE_2D, texture: texture)
    gl.texParameter(target: GL_TEXTURE_2D,
                    pname: GL_TEXTURE_MIN_FILTER,
                    param: GLint(GL_NEAREST))
    gl.texParameter(target: GL_TEXTURE_2D,
                    pname: GL_TEXTURE_MAG_FILTER,
                    param: GLint(GL_NEAREST))
    gl.texParameter(target: GL_TEXTURE_2D,
                    pname: GL_TEXTURE_WRAP_S,
                    param: GLint(GL_CLAMP_TO_EDGE))
    gl.texParameter(target: GL_TEXTURE_2D,
                    pname: GL_TEXTURE_WRAP_T,
                    param: GLint(GL_CLAMP_TO_EDGE))
    gl.texImage2D(target: GL_TEXTURE_2D,
                  level: 0,
                  internalFormat: GL_RGBA32F,
                  width: GLsizei(size.x * Self.lightTileTexels),
                  height: GLsizei(size.y),
                  border: 0,
                  format: GL_RGBA,
                  type: GL_FLOAT,
                  pixels: nil)
    gl.bindTexture(target: GL_TEXTURE_2D, texture: 0)

    pointLights.tiles.texture = texture
    pointLights.tiles.size = size
    setSampler(.lightTiles, texture)
    return true
  }

  /// The reach test the resolve skips a light with, written once for both languages. A light is kept while its reach
  /// takes in the nearest point of the box, with a thousandth to spare so rounding never drops a light a pixel would
  /// still keep.
  private static let lightTilesBody = """
      int count = int(PARAMS.x);
      IVEC2 screen = IVEC2(PARAMS.zw);
      IVEC2 pixel = IVEC2(GROUP) * \(lightTileSize) + IVEC2(LOCAL);

      // Only pixels with a surface are shaded, so the sky's pixels never reach the light loop.
      VEC3 lo = VEC3(1e30);
      VEC3 hi = VEC3(-1e30);
      if (pixel.x < screen.x && pixel.y < screen.y && FETCH(NORMAL, pixel).w >= 0.5)
      {
        VEC3 p = (INV_VIEW * VEC4(FETCH(POSITION, pixel).xyz, 1.0)).xyz;
        lo = p;
        hi = p;
      }
      boxLo[LI] = lo;
      boxHi[LI] = hi;
      BARRIER;

      for (uint stride = \(lightTileSize * lightTileSize / 2)u; stride > 0u; stride >>= 1)
      {
        if (LI < stride)
        {
          boxLo[LI] = min(boxLo[LI], boxLo[LI + stride]);
          boxHi[LI] = max(boxHi[LI], boxHi[LI + stride]);
        }
        BARRIER;
      }

      // Each thread of the tile tests one light.
      if (LI < \(maxPointLights)u)
      {
        bool keep = false;
        if (int(LI) < count && boxLo[0].x <= boxHi[0].x)
        {
          VEC4 posIntensity = FETCH(LIGHTS, IVEC2(0, int(LI)));
          VEC4 colorRadius = FETCH(LIGHTS, IVEC2(1, int(LI)));
          VEC3 toBox = posIntensity.xyz - clamp(posIntensity.xyz, boxLo[0], boxHi[0]);
          float distSq = max(dot(toBox, toBox), colorRadius.w * colorRadius.w);
          float reach = colorRadius.w * colorRadius.w * posIntensity.w * max(colorRadius.x, max(colorRadius.y, colorRadius.z)) * 1000.0;
          keep = distSq <= reach * 1.001;
        }
        kept[LI] = keep ? 1u : 0u;
      }
      BARRIER;

      // A float holds sixteen bits exactly, so each texel keeps sixty four lights, sixteen to a channel.
      if (LI < \(lightTileTexels)u)
      {
        VEC4 lists = VEC4(0.0);
        for (int channel = 0; channel < 4; ++channel)
        {
          uint bits = 0u;
          for (int bit = 0; bit < 16; ++bit) bits |= kept[int(LI) * 64 + channel * 16 + bit] << uint(bit);
          lists[channel] = float(bits);
        }
        STORE(lists, int(LI));
      }
    """

  private static let lightTilesGLSL = """
    #version 430
    layout(local_size_x = \(lightTileSize), local_size_y = \(lightTileSize), local_size_z = 1) in;
    layout(rgba32f, binding = 0) uniform writeonly image2D o_tiles;
    layout(binding = 1) uniform sampler2D u_position;
    layout(binding = 2) uniform sampler2D u_normal;
    layout(binding = 3) uniform sampler2D u_lights;
    uniform mat4 u_invView;
    uniform vec4 u_params;
    shared vec3 boxLo[\(lightTileSize * lightTileSize)];
    shared vec3 boxHi[\(lightTileSize * lightTileSize)];
    shared uint kept[\(maxPointLights)];
    #define PARAMS u_params
    #define INV_VIEW u_invView
    #define VEC3 vec3
    #define VEC4 vec4
    #define IVEC2 ivec2
    #define FETCH(t, p) texelFetch(t, p, 0)
    #define POSITION u_position
    #define NORMAL u_normal
    #define LIGHTS u_lights
    #define GROUP gl_WorkGroupID.xy
    #define LOCAL gl_LocalInvocationID.xy
    #define LI gl_LocalInvocationIndex
    #define BARRIER barrier()
    #define STORE(v, k) imageStore(o_tiles, ivec2(int(gl_WorkGroupID.x) * \(lightTileTexels) + k, int(gl_WorkGroupID.y)), v)
    void main()
    {
      \(lightTilesBody)
    }
    """

  private static let lightTilesMSL = """
    #include <metal_stdlib>
    using namespace metal;
    struct U { float4x4 invView; float4 params; };
    #define PARAMS u.params
    #define INV_VIEW u.invView
    #define VEC3 float3
    #define VEC4 float4
    #define IVEC2 int2
    #define FETCH(t, p) t.read(uint2(p))
    #define POSITION positionTex
    #define NORMAL normalTex
    #define LIGHTS lightTex
    #define GROUP group
    #define LOCAL lid
    #define LI li
    #define BARRIER threadgroup_barrier(mem_flags::mem_threadgroup)
    #define STORE(v, k) o_tiles.write(v, uint2(group.x * \(lightTileTexels) + uint(k), group.y))
    kernel void compute_main(constant U& u [[buffer(0)]],
                             texture2d<float, access::write> o_tiles [[texture(0)]],
                             texture2d<float> positionTex [[texture(1)]],
                             texture2d<float> normalTex [[texture(2)]],
                             texture2d<float> lightTex [[texture(3)]],
                             uint2 group [[threadgroup_position_in_grid]],
                             uint2 lid [[thread_position_in_threadgroup]],
                             uint li [[thread_index_in_threadgroup]])
    {
      threadgroup float3 boxLo[\(lightTileSize * lightTileSize)];
      threadgroup float3 boxHi[\(lightTileSize * lightTileSize)];
      threadgroup uint kept[\(maxPointLights)];
      \(lightTilesBody)
    }
    """
}
