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
  /// The shader drawn by the `grid overlay` pass.
  struct GridOverlayShader: FullscreenShader
  {
    let name = "grid-overlay"

    var uniforms: [Declaration]
    {
      Sampler(GBuffer.position)
      Sampler(GBuffer.normal)
      Sampler(TransparentResolvedBuffer.tSurface)
      Uniforms.view
      Uniforms.gridInvProj
      Uniforms.viewGrid
      Uniforms.zUp
      Uniforms.renderScale
      Uniforms.taaJitter
    }

    let fragmentGLSL = #"""
      \#(ShaderLibrary.cameraGLSL)
      float gridLine(vec2 g, vec2 w, float spacing)
      {
        vec2 line = abs(fract(g / spacing - 0.5) - 0.5) / (w / spacing);
        return 1.0 - min(min(line.x, line.y), 1.0);
      }

      // Returns the x, y and z axis line colors in Kraken's gizmo colors. The grid draws after tonemapping, so they
      // match on screen.
      vec4 axisLineColor(int axis)
      {
        return axis == 0 ? vec4(1.0, 0.2, 0.32, 1.0) : axis == 1 ? vec4(0.54, 0.86, 0.0, 1.0) : vec4(0.17, 0.56, 1.0, 1.0);
      }

      void main()
      {
        if (u_viewGrid.x < 0.5) discard;

        mat3 invView = transpose(mat3(u_view));
        vec2 ndc = var.texCoord * 2.0 - 1.0;
        vec3 dir = invView * eyeRay(ndc, u_gridInvProj);
        vec3 eye = invView * -u_view[3].xyz;

        // The plane is the floor, or, in an orthographic view looking straight down an axis, the plane across that
        // axis.
        int normalAxis = u_zUp > 0.5 ? 2 : 1;
        vec3 forward = abs(invView * vec3(0.0, 0.0, -1.0));
        float aligned = max(forward.x, max(forward.y, forward.z));
        if (isOrthographic(u_gridInvProj) && aligned > 0.9999)
        {
          normalAxis = forward.x == aligned ? 0 : forward.y == aligned ? 1 : 2;
        }

        vec3 up = vec3(0.0);
        up[normalAxis] = 1.0;
        int across = normalAxis == 0 ? 1 : 0;
        int along = normalAxis == 2 ? 1 : 2;

        // The ray starts on the camera plane under the pixel, which is the eye itself for a perspective camera.
        vec3 start = invView * eyeAtDepth(ndc, 0.0, u_gridInvProj) + eye;
        float facing = dot(dir, up);
        float t = abs(facing) > 1e-6 ? -dot(start, up) / facing : -1.0;

        // The near plane clips the floor as it clips everything else. From an eye at floor level every ray would meet
        // it at the eye, where only rounding is left to tell the lines apart.
        vec4 nearest = u_gridInvProj * vec4(ndc, -1.0, 1.0);
        float clipped = length(nearest.xyz / nearest.w - eyeAtDepth(ndc, 0.0, u_gridInvProj));
        if (t <= clipped) discard;

        vec3 p = start + dir * t;
        vec2 plane = vec2(p[across], p[along]);
        vec2 w = max(fwidth(plane), vec2(1e-6));

        // Geometry above or on the floor hides the grid. A height test with a pixel margin stays steady on coplanar
        // surfaces.
        ivec2 gSize = textureSize(u_position_texture, 0);
        ivec2 g = clamp(ivec2(floor(gl_FragCoord.xy * u_renderScale.xy + u_taaJitter.xy)), ivec2(0), gSize - 1);
        float side = dot(eye, up) < 0.0 ? -1.0 : 1.0;
        float margin = -max(w.x, w.y) * 0.5;
        if (texelFetch(u_normal_texture, g, 0).a >= 0.5)
        {
          vec3 surface = invView * texelFetch(u_position_texture, g, 0).xyz + eye;
          if (dot(surface, up) * side > margin) discard;
        }

        // An edge that lies in the plane, as where an object stands on the floor, often runs along a grid line. The line
        // gives way to it a pixel early, so none of it shows in the steps along the edge.
        for (int n = 0; n < 9; ++n)
        {
          ivec2 beside = clamp(g + ivec2(n % 3, n / 3) - 1, ivec2(0), gSize - 1);
          if (texelFetch(u_normal_texture, beside, 0).a < 0.5) continue;
          vec3 surface = invView * texelFetch(u_position_texture, beside, 0).xyz + eye;
          if (abs(dot(surface, up)) < max(w.x, w.y)) discard;
        }

        // Glass never reaches the gbuffer, so without this the grid would draw straight over it.
        float through = 1.0;
        vec2 tSurface = texelFetch(u_tSurface_texture, g, 0).rg;
        if (tSurface.y > 0.0)
        {
          float depth = 1.0 / max(tSurface.x, 1e-20);
          vec3 surface = invView * eyeAtDepth(ndc, depth, u_gridInvProj) + eye;
          if (dot(surface, up) * side > margin) through = max(1.0 - tSurface.y, 0.0);
        }

        // Squares are a unit wide, and they grow tenfold as they crowd together in the distance. The small ones are gone
        // before their lines run into each other, and the next ones dim to take their place, so nothing jumps where one
        // size hands over to the next.
        float level = clamp(log10(max(w.x, w.y) * 14.0), 0.0, 8.0);
        float fine = pow(10.0, floor(level));
        float blend = fract(level);

        float minor = gridLine(plane, w, fine) * 0.25 * (1.0 - smoothstep(0.0, 0.5, blend));
        float major = gridLine(plane, w, fine * 10.0) * mix(0.45, 0.25, smoothstep(0.5, 1.0, blend));
        float widest = gridLine(plane, w, fine * 100.0) * 0.45 * smoothstep(0.5, 1.0, blend);

        // Each axis line runs where the other in plane coordinate is zero.
        float acrossLine = 1.0 - min(abs(plane.y) / w.y * 0.6, 1.0);
        float alongLine = 1.0 - min(abs(plane.x) / w.x * 0.6, 1.0);

        float height = max(abs(dot(eye, up)), u_viewGrid.y);
        float fade = (1.0 - smoothstep(0.0, 1.0, t / (height * 40.0))) * smoothstep(0.0, 0.3, abs(facing));

        vec4 color = vec4(vec3(0.35), max(max(minor, major), widest));
        color = mix(color, axisLineColor(across), acrossLine);
        color = mix(color, axisLineColor(along), alongLine);
        o_tonemap_texture = vec4(color.rgb, color.a * fade * through);
      }
      """#

    let fragmentMSL = #"""
      \#(ShaderLibrary.cameraMSL)
      inline float gridLine(float2 g, float2 w, float spacing)
      {
        float2 line = abs(fract(g / spacing - 0.5) - 0.5) / (w / spacing);
        return 1.0 - min(min(line.x, line.y), 1.0);
      }

      // Returns the x, y and z axis line colors in Kraken's gizmo colors. The grid draws after tonemapping, so they
      // match on screen.
      float4 axisLineColor(int axis)
      {
        return axis == 0 ? float4(1.0, 0.2, 0.32, 1.0) : axis == 1 ? float4(0.54, 0.86, 0.0, 1.0) : float4(0.17, 0.56, 1.0, 1.0);
      }

      //@main
      {
        if (u_viewGrid.x < 0.5) discard_fragment();

        float3x3 invView = transpose(float3x3(u_view[0].xyz, u_view[1].xyz, u_view[2].xyz));
        float2 ndc = var.texCoord * 2.0 - 1.0;
        float3 dir = invView * eyeRay(ndc, u_gridInvProj);
        float3 eye = invView * -u_view[3].xyz;

        // The plane is the floor, or, in an orthographic view looking straight down an axis, the plane across that
        // axis.
        int normalAxis = u_zUp > 0.5 ? 2 : 1;
        float3 forward = abs(invView * float3(0.0, 0.0, -1.0));
        float aligned = max(forward.x, max(forward.y, forward.z));
        if (isOrthographic(u_gridInvProj) && aligned > 0.9999)
        {
          normalAxis = forward.x == aligned ? 0 : forward.y == aligned ? 1 : 2;
        }

        float3 up = float3(0.0);
        up[normalAxis] = 1.0;
        int across = normalAxis == 0 ? 1 : 0;
        int along = normalAxis == 2 ? 1 : 2;

        // The ray starts on the camera plane under the pixel, which is the eye itself for a perspective camera.
        float3 start = invView * eyeAtDepth(ndc, 0.0, u_gridInvProj) + eye;
        float facing = dot(dir, up);
        float t = abs(facing) > 1e-6 ? -dot(start, up) / facing : -1.0;

        // The near plane clips the floor as it clips everything else. From an eye at floor level every ray would meet
        // it at the eye, where only rounding is left to tell the lines apart.
        float4 nearest = u_gridInvProj * float4(ndc, -1.0, 1.0);
        float clipped = length(nearest.xyz / nearest.w - eyeAtDepth(ndc, 0.0, u_gridInvProj));
        if (t <= clipped) discard_fragment();

        float3 p = start + dir * t;
        float2 plane = float2(p[across], p[along]);
        float2 w = max(fwidth(plane), float2(1e-6));

        // Geometry above or on the floor hides the grid. A height test with a pixel margin stays steady on coplanar
        // surfaces.
        int2 gSize = int2(u_position_texture.get_width(), u_position_texture.get_height());
        uint2 g = uint2(clamp(int2(floor(gl_FragCoord.xy * u_renderScale.xy + u_taaJitter.xy)), int2(0), gSize - 1));
        float side = dot(eye, up) < 0.0 ? -1.0 : 1.0;
        float margin = -max(w.x, w.y) * 0.5;
        if (u_normal_texture.read(g).a >= 0.5)
        {
          float3 surface = invView * u_position_texture.read(g).xyz + eye;
          if (dot(surface, up) * side > margin) discard_fragment();
        }

        // An edge that lies in the plane, as where an object stands on the floor, often runs along a grid line. The line
        // gives way to it a pixel early, so none of it shows in the steps along the edge.
        for (int n = 0; n < 9; ++n)
        {
          uint2 beside = uint2(clamp(int2(g) + int2(n % 3, n / 3) - 1, int2(0), gSize - 1));
          if (u_normal_texture.read(beside).a < 0.5) continue;
          float3 surface = invView * u_position_texture.read(beside).xyz + eye;
          if (abs(dot(surface, up)) < max(w.x, w.y)) discard_fragment();
        }

        // Glass never reaches the gbuffer, so without this the grid would draw straight over it.
        float through = 1.0;
        float2 tSurface = u_tSurface_texture.read(g).rg;
        if (tSurface.y > 0.0)
        {
          float depth = 1.0 / max(tSurface.x, 1e-20);
          float3 surface = invView * eyeAtDepth(ndc, depth, u_gridInvProj) + eye;
          if (dot(surface, up) * side > margin) through = max(1.0 - tSurface.y, 0.0);
        }

        // Squares are a unit wide, and they grow tenfold as they crowd together in the distance. The small ones are gone
        // before their lines run into each other, and the next ones dim to take their place, so nothing jumps where one
        // size hands over to the next.
        float level = clamp(log10(max(w.x, w.y) * 14.0), 0.0, 8.0);
        float fine = pow(10.0, floor(level));
        float blend = fract(level);

        float minor = gridLine(plane, w, fine) * 0.25 * (1.0 - smoothstep(0.0, 0.5, blend));
        float major = gridLine(plane, w, fine * 10.0) * mix(0.45, 0.25, smoothstep(0.5, 1.0, blend));
        float widest = gridLine(plane, w, fine * 100.0) * 0.45 * smoothstep(0.5, 1.0, blend);

        // Each axis line runs where the other in plane coordinate is zero.
        float acrossLine = 1.0 - min(abs(plane.y) / w.y * 0.6, 1.0);
        float alongLine = 1.0 - min(abs(plane.x) / w.x * 0.6, 1.0);

        float height = max(abs(dot(eye, up)), u_viewGrid.y);
        float fade = (1.0 - smoothstep(0.0, 1.0, t / (height * 40.0))) * smoothstep(0.0, 0.3, abs(facing));

        float4 color = float4(float3(0.35), max(max(minor, major), widest));
        color = mix(color, axisLineColor(across), acrossLine);
        color = mix(color, axisLineColor(along), alongLine);
        o_tonemap_texture = float4(color.rgb, color.a * fade * through);
      }
      """#
  }
}
