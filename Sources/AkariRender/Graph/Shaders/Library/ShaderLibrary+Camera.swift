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

extension Akari.RenderGraph.ShaderLibrary
{
  /// View rays and pixel sizes from a projection, for perspective and orthographic projections alike.
  static let cameraMSL = #"""
    // An orthographic projection has no perspective divide, so its view rays run parallel.
    bool isOrthographic(float4x4 proj)
    {
      return proj[2][3] == 0.0;
    }

    // Returns the direction from an eye space point toward the camera.
    float3 towardEye(float3 posEye, float4x4 proj)
    {
      return isOrthographic(proj) ? float3(0.0, 0.0, 1.0) : normalize(-posEye);
    }

    // Returns what a size at a view depth is divided by on screen, which is constant when orthographic.
    float depthDivide(float depth, float4x4 proj, float nearest)
    {
      return isOrthographic(proj) ? 1.0 : max(depth, nearest);
    }

    // Returns how wide one pixel is at a view depth, for a target that is `height` pixels tall.
    float pixelSizeAt(float depth, float4x4 proj, float height)
    {
      float size = 2.0 / max(abs(proj[1][1]) * height, 1e-6);
      return isOrthographic(proj) ? size : size * depth;
    }

    // Returns the view direction through an NDC position, which is the same for every pixel of an orthographic view.
    float3 eyeRay(float2 ndc, float4x4 invProj)
    {
      float4 a = invProj * float4(ndc, 0.5, 1.0);
      float4 b = invProj * float4(ndc, 1.0, 1.0);
      return normalize(b.xyz / b.w - a.xyz / a.w);
    }

    // Returns the eye space point at a view depth under an NDC position.
    float3 eyeAtDepth(float2 ndc, float depth, float4x4 invProj)
    {
      float4 a = invProj * float4(ndc, 0.5, 1.0);
      float4 b = invProj * float4(ndc, 1.0, 1.0);
      float3 near = a.xyz / a.w;
      float3 far = b.xyz / b.w;

      float span = far.z - near.z;
      float t = abs(span) > 1e-9 ? (-depth - near.z) / span : 0.0;
      return mix(near, far, t);
    }
    """#

  /// The same helpers for the GL backend.
  static let cameraGLSL = #"""
    bool isOrthographic(mat4 proj)
    {
      return proj[2][3] == 0.0;
    }

    vec3 towardEye(vec3 posEye, mat4 proj)
    {
      return isOrthographic(proj) ? vec3(0.0, 0.0, 1.0) : normalize(-posEye);
    }

    float depthDivide(float depth, mat4 proj, float nearest)
    {
      return isOrthographic(proj) ? 1.0 : max(depth, nearest);
    }

    float pixelSizeAt(float depth, mat4 proj, float height)
    {
      float size = 2.0 / max(abs(proj[1][1]) * height, 1e-6);
      return isOrthographic(proj) ? size : size * depth;
    }

    vec3 eyeRay(vec2 ndc, mat4 invProj)
    {
      vec4 a = invProj * vec4(ndc, 0.5, 1.0);
      vec4 b = invProj * vec4(ndc, 1.0, 1.0);
      return normalize(b.xyz / b.w - a.xyz / a.w);
    }

    vec3 eyeAtDepth(vec2 ndc, float depth, mat4 invProj)
    {
      vec4 a = invProj * vec4(ndc, 0.5, 1.0);
      vec4 b = invProj * vec4(ndc, 1.0, 1.0);
      vec3 near = a.xyz / a.w;
      vec3 far = b.xyz / b.w;

      float span = far.z - near.z;
      float t = abs(span) > 1e-9 ? (-depth - near.z) / span : 0.0;
      return mix(near, far, t);
    }
    """#
}
