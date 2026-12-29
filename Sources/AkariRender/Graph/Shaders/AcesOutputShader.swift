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
  /// Drawn by the `tonemap aces` pass. It applies the Academy's ACES 1.0 RRT and its 100 nit dim surround sRGB ODT. It
  /// follows the reference CTL, so it matches OCIO's `ACES 1.0 - SDR Video` view.
  struct AcesOutputShader: FullscreenShader
  {
    let name = "aces-output"

    var uniforms: [Declaration]
    {
      Sampler(TaaBuffer.final)
      Uniforms.exposure
      Uniforms.gamma
      Uniforms.frameIndex
      Uniforms.displaySlope
    }

    let fragmentGLSL = #"""
      // Converts linear Rec.709 to ACES2065-1, with the D65 to D60 Bradford adaptation folded in.
      const mat3 acesFromRec709 = mat3(vec3(0.4396329819, 0.0897764430, 0.0175411704),
                                       vec3(0.3829886982, 0.8134394287, 0.1115465533),
                                       vec3(0.1773783199, 0.0967841283, 0.8709122763));
      const mat3 acesToAP1 = mat3(vec3(1.4514393161, -0.0765537734, 0.0083161484),
                                  vec3(-0.2365107469, 1.1762296998, -0.0060324498),
                                  vec3(-0.2149285693, -0.0996759264, 0.9977163014));
      const mat3 ap1ToXYZ = mat3(vec3(0.6624541811, 0.2722287168, -0.0055746495),
                                 vec3(0.1340042065, 0.6740817658, 0.0040607335),
                                 vec3(0.1561876870, 0.0536895174, 1.0103391003));
      const mat3 xyzToAP1 = mat3(vec3(1.6410233797, -0.6636628587, 0.0117218943),
                                 vec3(-0.3248032942, 1.6153315917, -0.0082844420),
                                 vec3(-0.2364246952, 0.0167563477, 0.9883948585));

      // Converts AP1 to linear Rec.709, with the D60 to D65 Bradford adaptation folded in.
      const mat3 ap1ToRec709 = mat3(vec3(1.7050509927, -0.1302564175, -0.0240033568),
                                    vec3(-0.6217921207, 1.1408047366, -0.1289689761),
                                    vec3(-0.0832588720, -0.0105483191, 1.1529723329));
      const vec3 ap1Luminance = vec3(0.2722287168, 0.6740817658, 0.0536895174);

      const float rrtLow[6] = float[6](-4.0, -4.0, -3.1573765773, -0.4852499958, 1.8477324706, 1.8477324706);
      const float rrtHigh[6] = float[6](-0.7185482425, 2.0810307172, 3.6681241237, 4.0, 4.0, 4.0);
      const float odtLow[10] = float[10](-1.6989700043, -1.6989700043, -1.4779, -1.2291, -0.8648,
                                         -0.448, 0.00518, 0.4511080334, 0.9113744414, 0.9113744414);
      const float odtHigh[10] = float[10](0.5154386965, 0.8470437783, 1.1358, 1.3802, 1.5197,
                                          1.5985, 1.6467, 1.6746091357, 1.6878733390, 1.6878733390);

      float splineSegment(float t, float c0, float c1, float c2)
      {
        return t * t * (0.5 * c0 - c1 + 0.5 * c2) + t * (c1 - c0) + 0.5 * (c0 + c1);
      }

      // The RRT tone scale, which is segmented_spline_c5_fwd.
      float rrtTonescale(float x)
      {
        float lx = log(max(x, 5.96046448e-8)) / log(10.0);
        if (lx <= -5.2601774299) return 1e-4;
        if (lx < -0.7447274949) {
          float k = 3.0 * (lx + 5.2601774299) / 4.5154499350;
          int j = int(k);
          return pow(10.0, splineSegment(k - float(j), rrtLow[j], rrtLow[j + 1], rrtLow[j + 2]));
        }
        if (lx < 4.6738124271) {
          float k = 3.0 * (lx + 0.7447274949) / 5.4185399220;
          int j = int(k);
          return pow(10.0, splineSegment(k - float(j), rrtHigh[j], rrtHigh[j + 1], rrtHigh[j + 2]));
        }
        return 10000.0;
      }

      // The 48 nit ODT tone scale, which is segmented_spline_c9_fwd.
      float odtTonescale(float x)
      {
        float lx = log(max(x, 5.96046448e-8)) / log(10.0);
        if (lx <= -2.5406236189) return 0.02;
        if (lx < 0.6812412374) {
          float k = 7.0 * (lx + 2.5406236189) / 3.2218648563;
          int j = int(k);
          return pow(10.0, splineSegment(k - float(j), odtLow[j], odtLow[j + 1], odtLow[j + 2]));
        }
        if (lx < 3.0024768101) {
          float k = 7.0 * (lx - 0.6812412374) / 2.3212355727;
          int j = int(k);
          return pow(10.0, splineSegment(k - float(j), odtHigh[j], odtHigh[j + 1], odtHigh[j + 2]));
        }
        return pow(10.0, 0.04 * lx + 1.5611421650);
      }

      float acesSaturation(vec3 c)
      {
        float hi = max(c.r, max(c.g, c.b));
        float lo = min(c.r, min(c.g, c.b));
        return (max(hi, 1e-10) - max(lo, 1e-10)) / max(hi, 1e-2);
      }

      float acesYC(vec3 c)
      {
        float chroma = sqrt(max(c.b * (c.b - c.g) + c.g * (c.g - c.r) + c.r * (c.r - c.b), 0.0));
        return (c.b + c.g + c.r + 1.75 * chroma) / 3.0;
      }

      float sigmoidShaper(float x)
      {
        float t = max(1.0 - abs(x / 2.0), 0.0);
        return (1.0 + sign(x) * (1.0 - t * t)) / 2.0;
      }

      float glowForward(float yc, float gain, float mid)
      {
        if (yc <= 2.0 / 3.0 * mid) return gain;
        if (yc >= 2.0 * mid) return 0.0;
        return gain * (mid / yc - 0.5);
      }

      // Returns the hue in degrees around red, from -180 to 180.
      float centeredHue(vec3 c)
      {
        if (c.r == c.g && c.g == c.b) return 0.0;
        float hue = 57.2957795131 * atan(sqrt(3.0) * (c.g - c.b), 2.0 * c.r - c.g - c.b);
        return hue > 180.0 ? hue - 360.0 : hue < -180.0 ? hue + 360.0 : hue;
      }

      float cubicBasisShaper(float x, float w)
      {
        if (x <= -0.5 * w || x >= 0.5 * w) return 0.0;
        float k = (x + 0.5 * w) * 4.0 / w;
        int j = int(k);
        float t = k - float(j);
        vec4 m = vec4(t * t * t, t * t, t, 1.0);
        vec4 basis = j == 3 ? vec4(-1.0, 3.0, -3.0, 1.0)
                   : j == 2 ? vec4(3.0, -6.0, 0.0, 4.0)
                   : j == 1 ? vec4(-3.0, 3.0, 3.0, 1.0)
                   : vec4(1.0, 0.0, 0.0, 0.0);
        return dot(m, basis) / 6.0 * 1.5;
      }

      vec3 darkToDimSurround(vec3 c)
      {
        vec3 xyz = ap1ToXYZ * c;
        float sum = xyz.x + xyz.y + xyz.z;
        if (sum <= 0.0 || xyz.y <= 0.0) return c;
        float x = xyz.x / sum;
        float y = xyz.y / sum;
        float Y = pow(xyz.y, 0.9811);
        return xyzToAP1 * vec3(x * Y / y, Y, (1.0 - x - y) * Y / y);
      }

      vec3 acesSdrVideo(vec3 rec709)
      {
        vec3 aces = acesFromRec709 * rec709;

        // Apply the RRT's glow and red modifier.
        float saturation = acesSaturation(aces);
        aces *= 1.0 + glowForward(acesYC(aces), 0.05 * sigmoidShaper((saturation - 0.4) / 0.2), 0.08);
        aces.r += cubicBasisShaper(centeredHue(aces), 135.0) * saturation * (0.03 - aces.r) * (1.0 - 0.82);

        vec3 rgb = clamp(acesToAP1 * max(aces, 0.0), 0.0, 65504.0);
        rgb = mix(vec3(dot(rgb, ap1Luminance)), rgb, 0.96);

        // The RRT hands the ODT OCES in AP0, and the ODT takes it straight back to AP1, so both steps fall away.
        vec3 oces = vec3(rrtTonescale(rgb.r), rrtTonescale(rgb.g), rrtTonescale(rgb.b));
        vec3 cinema = vec3(odtTonescale(oces.r), odtTonescale(oces.g), odtTonescale(oces.b));
        vec3 linearCV = darkToDimSurround((cinema - 0.02) / (48.0 - 0.02));
        linearCV = mix(vec3(dot(linearCV, ap1Luminance)), linearCV, 0.93);
        return clamp(ap1ToRec709 * linearCV, 0.0, 1.0);
      }

      float ditherNoise(vec2 fragCoord, int frame)
      {
        vec3 p3 = fract(vec3(fragCoord, float(frame)) * 0.1031);
        p3 += dot(p3, p3.yzx + 33.33);
        return fract((p3.x + p3.y) * p3.z);
      }

      void main()
      {
        vec4 hdr = texture(u_final_texture, var.texCoord);
        vec3 c = acesSdrVideo(exp2(exposure) * hdr.rgb);
        c = pow(max(c, vec3(0.0)), vec3(1.0 / gamma));
        // The image is encoded for the display later, so the dither is as big as one step of the encoded value.
        c += (ditherNoise(gl_FragCoord.xy, frameIndex) - 0.5) / 255.0
           * max(u_display_slope.x * pow(c, u_display_slope.yyy), u_display_slope.z);
        o_tonemap_texture = vec4(c, hdr.a);
      }
      """#

    let fragmentMSL = #"""
      // Converts linear Rec.709 to ACES2065-1, with the D65 to D60 Bradford adaptation folded in.
      constant float3x3 acesFromRec709 = float3x3(float3(0.4396329819, 0.0897764430, 0.0175411704),
                                                  float3(0.3829886982, 0.8134394287, 0.1115465533),
                                                  float3(0.1773783199, 0.0967841283, 0.8709122763));
      constant float3x3 acesToAP1 = float3x3(float3(1.4514393161, -0.0765537734, 0.0083161484),
                                             float3(-0.2365107469, 1.1762296998, -0.0060324498),
                                             float3(-0.2149285693, -0.0996759264, 0.9977163014));
      constant float3x3 ap1ToXYZ = float3x3(float3(0.6624541811, 0.2722287168, -0.0055746495),
                                            float3(0.1340042065, 0.6740817658, 0.0040607335),
                                            float3(0.1561876870, 0.0536895174, 1.0103391003));
      constant float3x3 xyzToAP1 = float3x3(float3(1.6410233797, -0.6636628587, 0.0117218943),
                                            float3(-0.3248032942, 1.6153315917, -0.0082844420),
                                            float3(-0.2364246952, 0.0167563477, 0.9883948585));

      // Converts AP1 to linear Rec.709, with the D60 to D65 Bradford adaptation folded in.
      constant float3x3 ap1ToRec709 = float3x3(float3(1.7050509927, -0.1302564175, -0.0240033568),
                                               float3(-0.6217921207, 1.1408047366, -0.1289689761),
                                               float3(-0.0832588720, -0.0105483191, 1.1529723329));
      constant float3 ap1Luminance = float3(0.2722287168, 0.6740817658, 0.0536895174);

      constant float rrtLow[6] = {-4.0, -4.0, -3.1573765773, -0.4852499958, 1.8477324706, 1.8477324706};
      constant float rrtHigh[6] = {-0.7185482425, 2.0810307172, 3.6681241237, 4.0, 4.0, 4.0};
      constant float odtLow[10] = {-1.6989700043, -1.6989700043, -1.4779, -1.2291, -0.8648,
                                   -0.448, 0.00518, 0.4511080334, 0.9113744414, 0.9113744414};
      constant float odtHigh[10] = {0.5154386965, 0.8470437783, 1.1358, 1.3802, 1.5197,
                                    1.5985, 1.6467, 1.6746091357, 1.6878733390, 1.6878733390};

      float splineSegment(float t, float c0, float c1, float c2)
      {
        return t * t * (0.5 * c0 - c1 + 0.5 * c2) + t * (c1 - c0) + 0.5 * (c0 + c1);
      }

      // The RRT tone scale, which is segmented_spline_c5_fwd.
      float rrtTonescale(float x)
      {
        float lx = log10(max(x, 5.96046448e-8));
        if (lx <= -5.2601774299) return 1e-4;
        if (lx < -0.7447274949) {
          float k = 3.0 * (lx + 5.2601774299) / 4.5154499350;
          int j = int(k);
          return exp10(splineSegment(k - float(j), rrtLow[j], rrtLow[j + 1], rrtLow[j + 2]));
        }
        if (lx < 4.6738124271) {
          float k = 3.0 * (lx + 0.7447274949) / 5.4185399220;
          int j = int(k);
          return exp10(splineSegment(k - float(j), rrtHigh[j], rrtHigh[j + 1], rrtHigh[j + 2]));
        }
        return 10000.0;
      }

      // The 48 nit ODT tone scale, which is segmented_spline_c9_fwd.
      float odtTonescale(float x)
      {
        float lx = log10(max(x, 5.96046448e-8));
        if (lx <= -2.5406236189) return 0.02;
        if (lx < 0.6812412374) {
          float k = 7.0 * (lx + 2.5406236189) / 3.2218648563;
          int j = int(k);
          return exp10(splineSegment(k - float(j), odtLow[j], odtLow[j + 1], odtLow[j + 2]));
        }
        if (lx < 3.0024768101) {
          float k = 7.0 * (lx - 0.6812412374) / 2.3212355727;
          int j = int(k);
          return exp10(splineSegment(k - float(j), odtHigh[j], odtHigh[j + 1], odtHigh[j + 2]));
        }
        return exp10(0.04 * lx + 1.5611421650);
      }

      float acesSaturation(float3 c)
      {
        float hi = max(c.r, max(c.g, c.b));
        float lo = min(c.r, min(c.g, c.b));
        return (max(hi, 1e-10) - max(lo, 1e-10)) / max(hi, 1e-2);
      }

      float acesYC(float3 c)
      {
        float chroma = sqrt(max(c.b * (c.b - c.g) + c.g * (c.g - c.r) + c.r * (c.r - c.b), 0.0));
        return (c.b + c.g + c.r + 1.75 * chroma) / 3.0;
      }

      float sigmoidShaper(float x)
      {
        float t = max(1.0 - abs(x / 2.0), 0.0);
        return (1.0 + sign(x) * (1.0 - t * t)) / 2.0;
      }

      float glowForward(float yc, float gain, float mid)
      {
        if (yc <= 2.0 / 3.0 * mid) return gain;
        if (yc >= 2.0 * mid) return 0.0;
        return gain * (mid / yc - 0.5);
      }

      // Returns the hue in degrees around red, from -180 to 180.
      float centeredHue(float3 c)
      {
        if (c.r == c.g && c.g == c.b) return 0.0;
        float hue = 57.2957795131 * atan2(sqrt(3.0) * (c.g - c.b), 2.0 * c.r - c.g - c.b);
        return hue > 180.0 ? hue - 360.0 : hue < -180.0 ? hue + 360.0 : hue;
      }

      float cubicBasisShaper(float x, float w)
      {
        if (x <= -0.5 * w || x >= 0.5 * w) return 0.0;
        float k = (x + 0.5 * w) * 4.0 / w;
        int j = int(k);
        float t = k - float(j);
        float4 m = float4(t * t * t, t * t, t, 1.0);
        float4 basis = j == 3 ? float4(-1.0, 3.0, -3.0, 1.0)
                     : j == 2 ? float4(3.0, -6.0, 0.0, 4.0)
                     : j == 1 ? float4(-3.0, 3.0, 3.0, 1.0)
                     : float4(1.0, 0.0, 0.0, 0.0);
        return dot(m, basis) / 6.0 * 1.5;
      }

      float3 darkToDimSurround(float3 c)
      {
        float3 xyz = ap1ToXYZ * c;
        float sum = xyz.x + xyz.y + xyz.z;
        if (sum <= 0.0 || xyz.y <= 0.0) return c;
        float x = xyz.x / sum;
        float y = xyz.y / sum;
        float Y = pow(xyz.y, 0.9811);
        return xyzToAP1 * float3(x * Y / y, Y, (1.0 - x - y) * Y / y);
      }

      float3 acesSdrVideo(float3 rec709)
      {
        float3 aces = acesFromRec709 * rec709;

        // Apply the RRT's glow and red modifier.
        float saturation = acesSaturation(aces);
        aces *= 1.0 + glowForward(acesYC(aces), 0.05 * sigmoidShaper((saturation - 0.4) / 0.2), 0.08);
        aces.r += cubicBasisShaper(centeredHue(aces), 135.0) * saturation * (0.03 - aces.r) * (1.0 - 0.82);

        float3 rgb = clamp(acesToAP1 * max(aces, 0.0), 0.0, 65504.0);
        rgb = mix(float3(dot(rgb, ap1Luminance)), rgb, 0.96);

        // The RRT hands the ODT OCES in AP0, and the ODT takes it straight back to AP1, so both steps fall away.
        float3 oces = float3(rrtTonescale(rgb.r), rrtTonescale(rgb.g), rrtTonescale(rgb.b));
        float3 cinema = float3(odtTonescale(oces.r), odtTonescale(oces.g), odtTonescale(oces.b));
        float3 linearCV = darkToDimSurround((cinema - 0.02) / (48.0 - 0.02));
        linearCV = mix(float3(dot(linearCV, ap1Luminance)), linearCV, 0.93);
        return clamp(ap1ToRec709 * linearCV, 0.0, 1.0);
      }

      float ditherNoise(float2 fragCoord, int frame)
      {
        float3 p3 = fract(float3(fragCoord, float(frame)) * 0.1031);
        p3 += dot(p3, p3.yzx + 33.33);
        return fract((p3.x + p3.y) * p3.z);
      }

      //@main
      {
        float4 hdr = u_final_texture.sample(u_final_texture_smp, var.texCoord, level(0.0));
        float3 c = acesSdrVideo(exp2(exposure) * hdr.rgb);
        c = pow(max(c, float3(0.0)), float3(1.0 / gamma));
        // The image is encoded for the display later, so the dither is as big as one step of the encoded value.
        c += (ditherNoise(gl_FragCoord.xy, frameIndex) - 0.5) / 255.0
           * max(u_display_slope.x * pow(c, u_display_slope.yyy), u_display_slope.z);
        o_tonemap_texture = float4(c, hdr.a);
      }
      """#
  }
}
