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

extension Akari.ShadowAtlas
{
  static let depthVertexGLSL = """
    #version 330 core
    layout(location = 0) in vec4 a_position;
    uniform mat4 u_modelviewProjection;
    void main()
    {
      gl_Position = u_modelviewProjection * a_position;
    }
    """

  static let depthFragmentGLSL = """
    #version 330 core
    void main() {}
    """

  static let depthMSL = """
    #include <metal_stdlib>
    using namespace metal;

    struct VertIn
    {
      float4 a_position [[attribute(0)]];
      float4 a_color    [[attribute(1)]];
      float2 a_texcoord [[attribute(2)]];
      float3 a_normal   [[attribute(3)]];
    };
    struct VertOut
    {
      float4 position [[position]];
      uint   view [[user(akari_view)]];
    #if !AKARI_SOLID
      float2 uv [[user(akari_uv)]];
      float  primId [[user(akari_prim)]];
    #endif
      float  clip [[clip_distance]] [4];
    };

    // A solid caster only needs its position, which leaves the rest of the vertex unread.
    #if AKARI_SOLID
    #define CARRY_MATERIAL
    #else
    #define CARRY_MATERIAL out.uv = in.a_texcoord; out.primId = in.a_color.r;
    #endif
    struct FragIn
    {
      float4 position [[position]];
      uint   view [[user(akari_view)]];
      float2 uv [[user(akari_uv)]];
      float  primId [[user(akari_prim)]];
    };
    struct U { int u_viewBase; int u_alphaTest; int u_glassSun; int u_glassSlots; };

    \(Akari.RenderGraph.ShaderLibrary.atlasPlaceMSL)

    inline void clipToRect(thread VertOut& out, const device uint* render_rect, uint view)
    {
      uint rect = render_rect[view];
      if (rect == 0u) { out.clip[0] = out.clip[1] = out.clip[2] = out.clip[3] = -1.0; return; }
      float size = float(view >= \(punctualViewBase)u ? (\(tilemapRes)u >> ((view - \(punctualViewBase)u) % \(lodCount)u))
                                                      : \(tilemapRes)u);
      float w = out.position.w;
      float x0 = float(rect & 31u) / size * 2.0 - 1.0;
      float y0 = float((rect >> 5u) & 31u) / size * 2.0 - 1.0;
      float x1 = float(((rect >> 10u) & 31u) + 1u) / size * 2.0 - 1.0;
      float y1 = float(((rect >> 15u) & 31u) + 1u) / size * 2.0 - 1.0;
      out.clip[0] = out.position.x - x0 * w;
      out.clip[1] = x1 * w - out.position.x;
      out.clip[2] = out.position.y - y0 * w;
      out.clip[3] = y1 * w - out.position.y;
    }
    struct LabGLBuiltins
    {
      float4x4 u_modelview;
      float4x4 u_projection;
      float4x4 u_modelviewProjection;
      float3x3 u_normalMatrix;
    };
    vertex VertOut vert_main(VertIn in [[stage_in]],
                             constant U& u [[buffer(2)]],
                             constant LabGLBuiltins& B [[buffer(3)]])
    {
      VertOut out;
      CARRY_MATERIAL
      out.position = B.u_modelviewProjection * in.a_position;
      out.position.z = (out.position.z + out.position.w) * 0.5;
      out.view = uint(u.u_viewBase);
      out.clip[0] = out.clip[1] = out.clip[2] = out.clip[3] = 1.0;
      return out;
    }

    vertex VertOut vert_instanced_main(VertIn in [[stage_in]],
                                       constant float4x4* instanceXf [[buffer(1)]],
                                       constant U& u [[buffer(2)]],
                                       constant LabGLBuiltins& B [[buffer(3)]],
                                       device const uint* instanceIndex [[buffer(10)]],
                                       uint instance [[instance_id]],
                                                 uint base [[base_instance]])
    {
      VertOut out;
      CARRY_MATERIAL
      out.position = B.u_modelviewProjection * (instanceXf[instanceIndex[instance - base]] * in.a_position);
      out.position.z = (out.position.z + out.position.w) * 0.5;
      out.view = uint(u.u_viewBase);
      out.clip[0] = out.clip[1] = out.clip[2] = out.clip[3] = 1.0;
      return out;
    }

    vertex VertOut vert_amplified_main(VertIn in [[stage_in]],
                                       constant float4x4* viewsXf [[buffer(1)]],
                                       constant U& u [[buffer(2)]],
                                       constant LabGLBuiltins& B [[buffer(3)]],
                                       const device uint* render_rect [[buffer(5)]],
                                       ushort ampId [[amplification_id]])
    {
      VertOut out;
      CARRY_MATERIAL
      out.position = viewsXf[ampId] * in.a_position;
      out.view = uint(u.u_viewBase) + uint(ampId);
      clipToRect(out, render_rect, out.view);
      out.position.z = (out.position.z + out.position.w) * 0.5;
      return out;
    }

    // Amplified instanced draws read instance matrices from buffer 1 and per view matrices from buffer 7, and the
    // culled replay rebinds buffer 4.
    vertex VertOut vert_amplified_instanced_main(VertIn in [[stage_in]],
                                                 constant float4x4* instanceXf [[buffer(1)]],
                                                 constant U& u [[buffer(2)]],
                                                 constant LabGLBuiltins& B [[buffer(3)]],
                                                 const device uint* render_rect [[buffer(5)]],
                                                 const device float4x4* viewsXf [[buffer(7)]],
                                                 device const uint* instanceIndex [[buffer(10)]],
                                                 ushort ampId [[amplification_id]],
                                                 uint instance [[instance_id]],
                                                 uint base [[base_instance]])
    {
      VertOut out;
      CARRY_MATERIAL
      out.view = uint(u.u_viewBase) + uint(ampId);
      out.position = viewsXf[out.view] * (instanceXf[instanceIndex[instance - base]] * in.a_position);
      clipToRect(out, render_rect, out.view);
      out.position.z = (out.position.z + out.position.w) * 0.5;
      return out;
    }

    vertex VertOut vert_amplified_indirect_main(VertIn in [[stage_in]],
                                                constant float4x4* viewsXf [[buffer(1)]],
                                                constant U& u [[buffer(2)]],
                                                constant float4x4& model [[buffer(4)]],
                                                const device uint* render_rect [[buffer(5)]],
                                                const device float4x4* view_xf [[buffer(7)]],
                                                const device uint* instance_view [[buffer(8)]],
    #if AKARI_CELLS
                                                const device int* view_cell [[buffer(9)]],
    #endif
                                                ushort ampId [[amplification_id]],
                                                uint instance [[instance_id]],
                                                 uint base [[base_instance]])
    {
      VertOut out;
      CARRY_MATERIAL
      if (u.u_viewBase < 0)
      {
        out.view = instance_view[instance + uint(-1 - u.u_viewBase)];
        out.position = (view_xf[out.view] * model) * in.a_position;
        clipToRect(out, render_rect, out.view);

        // Point and spot light levels fill only a corner of the atlas view, while sun levels fill all of it.
        if (out.view >= \(punctualViewBase)u)
        {
          float s = 1.0 / float(1u << ((out.view - \(punctualViewBase)u) % \(lodCount)u));
          out.position.xy = (out.position.xy + out.position.w) * s - out.position.w;
    #if AKARI_CELLS
          int cell = view_cell[out.view];
          out.position.xy += float2(cell & 31, (cell >> 5) & 31) * (2.0 / \(tilemapRes).0) * out.position.w;
    #endif
        }
      }
      else
      {
        out.position = (viewsXf[ampId] * model) * in.a_position;
        out.view = uint(u.u_viewBase) + uint(ampId);
        clipToRect(out, render_rect, out.view);
      }
    #if AKARI_CELLS
      // The captures replay the camera's greater test, so the cells keep depth reversed.
      out.position.z = (out.position.w - out.position.z) * 0.5;
    #else
      out.position.z = (out.position.z + out.position.w) * 0.5;
    #endif
      return out;
    }

    vertex VertOut vert_indirect_main(VertIn in [[stage_in]],
                                      constant float4x4* viewsXf [[buffer(1)]],
                                      constant U& u [[buffer(2)]],
                                      constant float4x4& model [[buffer(4)]])
    {
      VertOut out;
      CARRY_MATERIAL
      out.position = (viewsXf[0] * model) * in.a_position;
      out.position.z = (out.position.z + out.position.w) * 0.5;
      out.view = uint(u.u_viewBase);
      out.clip[0] = out.clip[1] = out.clip[2] = out.clip[3] = 1.0;
      return out;
    }

    struct AtlasImages
    {
      texture2d_array<uint, access::read_write,
                      memory_coherence_device> atlas [[texture(0)]];
    };

    struct MaterialImages
    {
      texture2d<float> atlas [[id(0)]];
    };

    // A cell keeps its nearest texel through the depth test, and the rest write straight to the pages.
    #if AKARI_SOLID
    fragment void frag_main()
    {
    }
    #else
    #if AKARI_CELLS
    #define SKIP { discard_fragment(); return; }
    #else
    #define SKIP return
    #endif

    fragment void frag_main(FragIn in [[stage_in]],
    #if !AKARI_CELLS
                            const device uint* render_map [[buffer(0)]],
                            constant AtlasImages& images [[buffer(1)]],
                            const device int* slot_of_view [[buffer(4)]],
    #else
                            const device int* view_cell [[buffer(4)]],
    #endif
                            constant U& u [[buffer(2)]],
                            constant MaterialImages& constants [[buffer(5)]],
                            constant MaterialImages& materials [[buffer(6)]],
                            constant MaterialImages& styles [[buffer(7)]])
    {
      // The uv's derivatives are taken before any branch, so the atlas lookup below picks its level from the whole
      // quad.
      float2 duvX = dfdx(in.uv);
      float2 duvY = dfdy(in.uv);

      // Texel 4's w is 2 for prims whose material never cuts holes, so skip the alpha test.
      bool solid = false;
      if ((u.u_alphaTest & 2) != 0)
      {
        int id = int(in.primId + 0.5);
        int perRow = int(styles.atlas.get_width()) / 8;
        if (id >= 0 && perRow > 0 && id / perRow < int(styles.atlas.get_height()))
        {
          float4 flags = styles.atlas.read(uint2((id % perRow) * 8 + 4, id / perRow));
          if (flags.z > 0.5) SKIP;
          if (flags.y > 0.5)
          {
            // Glass shadows each light once. Lights with glass maps get the tinted shadow there, and the rest block a
            // share of texels here.
            int view = int(in.view);
            bool sun = view < \(punctualViewBase);
            int slot = sun ? -1 : (view - \(punctualViewBase)) / \(lodCount * facesPerLight);
            if (sun ? u.u_glassSun != 0 : ((u.u_glassSlots >> slot) & 1) != 0) SKIP;

            // Refraction bends light out of the shadow even for clear glass, so it blocks at least half.
            float2 at = in.position.xy;
    #if AKARI_CELLS
            int cell = view_cell[int(in.view)];
            at -= float2(cell & 31, (cell >> 5) & 31) * \(pageResolution).0;
    #endif
            if (fract(52.9829189 * fract(dot(at, float2(0.06711056, 0.00583715)))) >= mix(0.5, 1.0, flags.w)) SKIP;
            solid = true;
          }
          else
          {
            solid = flags.w > 1.5;
          }
        }
      }
      if ((u.u_alphaTest & 1) != 0 && !solid)
      {
        // Untextured materials keep their constants row in the uv, and only textured ones sample the atlas.
        int row = int(-in.uv.x + 0.5) - 1;
        float4 mat;
        if (row >= 0)
        {
          // 128 material rows share a scanline.
          uint line = uint(row) >> 7u;
          uint base = uint(row & 127) * 4u;
          mat = float4(0.0, 0.0, constants.atlas.read(uint2(base, line)).a,
                       constants.atlas.read(uint2(base + 1u, line)).b);
        }
        else
        {
          constexpr sampler linear(filter::linear, mip_filter::linear, address::clamp_to_edge);
          float2 scale;
          float2 auv = atlasPlace(in.uv, constants.atlas, scale);
          mat = materials.atlas.sample(linear, auv, gradient2d(duvX * scale, duvY * scale));
        }

        // The least threshold marks presence, which blocks that share of the light.
        float kept = mat.a > 0.01 ? mat.a : 0.5;
        if (mat.a > 0.002 && mat.a <= 0.01)
        {
          float2 at = in.position.xy;
    #if AKARI_CELLS
          int cell = view_cell[int(in.view)];
          at -= float2(cell & 31, (cell >> 5) & 31) * \(pageResolution).0;
    #endif
          kept = max(fract(52.9829189 * fract(dot(at, float2(0.06711056, 0.00583715)))), 1e-3);
        }
        if (mat.b < kept) SKIP;
      }
    #if !AKARI_CELLS
      int2 texel = int2(in.position.xy);
      int2 tile = texel >> \(pageShift);
      int view = int(in.view);
      int size = \(tilemapRes);
      if (view >= \(punctualViewBase))
      {
        size >>= (view - \(punctualViewBase)) % \(lodCount);
      }
      else if (slot_of_view[view] < 0)
      {
        return;
      }
      if (any(tile < int2(0)) || any(tile >= int2(size))) return;
      uint packed = render_map[view * \(tilemapRes * tilemapRes)
                               + tile.y * \(tilemapRes) + tile.x];
      if (packed == 0xFFFFFFFFu) return;
      int page = int(packed);
      uint2 out_texel = uint2(uint(page % \(pagesPerLayer)) * \(pageResolution)
                                + uint(texel.x & \(pageResolution - 1)),
                              uint(texel.y & \(pageResolution - 1)));
      images.atlas.atomic_fetch_min(out_texel, uint(page / \(pagesPerLayer)),
                                    as_type<uint>(in.position.z));
    #endif
    }
    #endif
    """

  /// The same shader for a light's cube faces drawn to cells of a depth buffer, which rejects hidden texels.
  static let depthCellsMSL = "#define AKARI_CELLS 1\n" + depthMSL

  /// The cells shader for casters without holes, which only needs the depth.
  static let solidCellsMSL = "#define AKARI_SOLID 1\n" + depthCellsMSL
}
