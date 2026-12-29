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

extension Akari.RenderGraph
{
  /// The shader drawn by the glass view passes. It keeps the nearest or farthest glass so the transparent composite can
  /// trace through it.
  struct GlassViewShader: ShaderProgram
  {
    /// The near and far sides of the nearest glass and of the one behind it, followed by the nearest again for the
    /// upscaler.
    enum Side: String
    {
      case front
      case back
      case behindFront
      case behindBack
      case upscale

      var isFar: Bool
      {
        self == .back || self == .behindBack
      }
    }

    let side: Side

    var name: String
    {
      "glass-view-\(side.rawValue)"
    }

    var uniforms: [Declaration]
    {
      Samplers.materialAtlas
      Samplers.colorAtlas
      Samplers.materialConstants
      Samplers.primStyle
      Uniforms.proj
      if side == .upscale
      {
        Uniforms.prevViewProj
        Uniforms.currViewProj
      }
      else
      {
        Sampler(GBuffer.position)
        Sampler(GBuffer.normal)
        Samplers.normalAtlas
      }
      if side == .back || side == .behindFront { Sampler(GlassFrontBuffer.glassFront) }
      if side == .behindBack { Sampler(GlassBehindFrontBuffer.glassBehindFront) }
    }

    var varyings: [Declaration]
    {
      Varying<SIMD3<Float>>("posEye")
      Varying<SIMD3<Float>>("normalEye")
      Varying<SIMD2<Float>>("uv")
      Varying<Float>("primId")
      Varying<SIMD4<Float>>("vcolor")
      if side == .upscale
      {
        Varying<SIMD4<Float>>("currClip")
        Varying<SIMD4<Float>>("prevClip")
      }
    }

    var stages: [Stage]
    {
      Stage(.vertex,
            glsl: ShaderLibrary.metalOnly,
            msl: vertexMSL)
      {
        Attribute<SIMD4<Float>>("a_position", .position)
        Attribute<SIMD4<Float>>("a_color", .color)
        Attribute<SIMD3<Float>>("a_normal", .normal)
        Attribute<SIMD2<Float>>("a_uv", .texcoord)
        Attribute<SIMD4<Float>>("a_tangent", .tangent)
      }
      Stage(.fragment,
            glsl: ShaderLibrary.metalOnly,
            msl: fragmentMSL)
    }

    private var vertexMSL: String
    {
      #"""
      //@main
      {
        float4 objPos = float4(a_position.xyz, 1.0);
        var.posEye = (u_modelview * objPos).xyz;
        var.normalEye = normalize(u_normalMatrix * a_normal);
        var.uv = a_uv;
        var.primId = a_color.r;

        float packed = a_uv.x < 0.0 ? a_uv.y - 1.0 : -1.0;
        var.vcolor = packed >= 0.0 ? float4(floor(packed / 65536.0), fmod(floor(packed / 256.0), 256.0), fmod(packed, 256.0), 255.0) / 255.0
                                   : float4(0.0);

        \#(side == .upscale ? "var.currClip = u_currViewProj * (u_instance * objPos);\n  var.prevClip = u_prevViewProj * (u_instance * float4(a_color.yzw, 1.0));" : "")

        gl_Position = u_modelviewProjection * objPos;
        \#(side.isFar ? "// flipping reversed depth keeps the farthest glass.\n  gl_Position.z = gl_Position.w - gl_Position.z;" : "")
      }
      """#
    }

    private var fragmentMSL: String
    {
      let (surface, normal) = outputs

      // The opaque scene hides the near sides that lie behind it.
      let hidden = side.isFar || side == .upscale ? "" : """
        bool opaque = u_normal_texture.read(px).a >= 0.5;
          if (opaque && var.posEye.z < u_position_texture.read(px).z - 1e-4 * abs(var.posEye.z)) discard_fragment();
        """

      return #"""
        \#(ShaderLibrary.cameraMSL)
        \#(ShaderLibrary.styleMSL)
        \#(ShaderLibrary.glassSurfaceMSL)

        //@main
        {
          // Only glass is kept, since a glowing shell counts as light rather than glass.
          float4 flags = styleTexel(u_primStyle, var.primId, 4);
          if (flags.y < 0.5 || flags.z > 0.5) discard_fragment();

          float4 surface = glassSurface(var.uv, var.vcolor, u_material_atlas, u_material_atlas_smp,
                                        u_color_atlas, u_color_atlas_smp, u_materialConstants);
          if (surface.a < 0.0) discard_fragment();

          uint2 px = uint2(gl_FragCoord.xy);
          \#(hidden)

          \#(match)

          // The normal faces the camera at the front and away from it at the back. An orthographic camera looks the
          // same way everywhere.
          float3 n = normalize(var.normalEye);
          bool facing = dot(n, towardEye(var.posEye, u_proj)) > 0.0;
          \#(side == .upscale ? "" : "float3 geometric = n; n = glassBentNormal(n, var.posEye, var.uv, u_normal_atlas, u_normal_atlas_smp, u_materialConstants); float bend = length(n - geometric);")
          if (facing != \#(side.isFar ? "false" : "true")) n = -n;

          \#(side == .upscale ? upscaleOutput : surfaceOutput(surface, normal))
        }
        """#
    }

    /// Writes the glass's prim id plus one in w, where zero means no glass. The normal's w holds how the glass looks. On a
    /// near side its whole part is one plus the roughness in thirty seconds, and the rest is how far the normal map bends
    /// it. A far side holds the index of refraction, with four added for a thin sheet and eight for one that never
    /// reflects.
    private func surfaceOutput(_ surface: String,
                               _ normal: String) -> String
    {
      let look = side.isFar
        ? "glass.x + 4.0 * glass.y + 8.0 * (1.0 - glass.z)"
        : "1.0 + floor(glass.w * 31.0 + 0.5) + min(bend, 0.9)"
      return """
        float4 glass = glassBend(var.uv, \(Akari.LabFXEngine.transparencyIOR), u_materialConstants);
          \(surface) = float4(var.posEye, var.primId + 1.0);
          \(normal) = float4(n, \(look));
        """
    }

    /// How far the glass moved on screen, for the upscaler.
    private var upscaleOutput: String
    {
      let velocity = GBuffer.velocity.ref.output
      return """
        float2 moved = (var.prevClip.xy / var.prevClip.w - var.currClip.xy / var.currClip.w) * 0.5;
          \(velocity) = float4(var.prevClip.w > 1e-6 && all(isfinite(moved)) ? clamp(moved, float2(-1.0), float2(1.0)) : float2(0.0), 0.0, 0.0);
        """
    }

    private var outputs: (surface: String, normal: String)
    {
      switch side
      {
        case .upscale: ("", "")
        case .front: (GlassFrontBuffer.glassFront.ref.output, GlassFrontBuffer.glassFrontNormal.ref.output)
        case .back: (GlassBackBuffer.glassBack.ref.output, GlassBackBuffer.glassBackNormal.ref.output)
        case .behindFront: (GlassBehindFrontBuffer.glassBehindFront.ref.output, GlassBehindFrontBuffer.glassBehindFrontNormal.ref.output)
        case .behindBack: (GlassBehindBackBuffer.glassBehindBack.ref.output, GlassBehindBackBuffer.glassBehindBackNormal.ref.output)
      }
    }

    /// Which glass each side keeps, so overlapping glass never pairs one object's near side with another object's far
    /// side.
    private var match: String
    {
      switch side
      {
        case .front,
             .upscale:
          ""
        case .back:
          "if (abs(u_glassFront_texture.read(px).w - (var.primId + 1.0)) > 0.5) discard_fragment();"
        case .behindFront:
          "float nearest = u_glassFront_texture.read(px).w; if (nearest < 0.5 || abs(nearest - (var.primId + 1.0)) < 0.5) discard_fragment();"
        case .behindBack:
          "if (abs(u_glassBehindFront_texture.read(px).w - (var.primId + 1.0)) > 0.5) discard_fragment();"
      }
    }
  }
}
