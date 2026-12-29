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
  /// Caustics from the water plane. A grid of sun rays over the visible surfaces is bent by the waves and drawn as the
  /// triangles between where the rays land. Surfaces under the water get the rays it refracts, and surfaces above it get
  /// the ones it reflects.
  final class WaterCaustics
  {
    /// The most rays per side of the grid, which is laid over the screen.
    static let maxGrid = 512

    fileprivate enum Kernel: Akari.ComputeKernelName
    {
      case trace

      static let label = "water"
      var glsl: String
      {
        ""
      }

      var msl: String
      {
        WaterCaustics.traceMSL
      }

      var threadgroup: SIMD3<Int>
      {
        SIMD3(64, 1, 1)
      }
    }

    /// Draws each grid cell's two triangles between the points where its corners landed on the gbuffer. Rays that
    /// gather together shrink the triangles and make them brighter.
    static let meshMSL = #"""
      #include <metal_stdlib>
      using namespace metal;

      \#(Akari.RenderGraph.ShaderLibrary.cameraMSL)

      struct VertIn
      {
        float4 a_position [[attribute(0)]];
        float4 a_color    [[attribute(1)]];
        float2 a_texcoord [[attribute(2)]];
        float3 a_normal   [[attribute(3)]];
      };

      struct U
      {
        float4x4 view;
        float4x4 proj;
        float4 light;
        float4 params;
        float4 strength;
        float4 water;
      };

      struct Bundle
      {
        float4 hit;
        float4 power;
        float4 normal;
        float4 acrossX;
        float4 acrossY;
      };

      // The cell's corners b, c and d relative to a, in the plane of the surface through a, along with each triangle's
      // sweeps and light.
      struct VertOut
      {
        float4 position [[position]];
        float3 a [[flat]];
        float2 b [[flat]];
        float2 c [[flat]];
        float2 d [[flat]];
        float4 sweep0 [[flat]];
        float4 sweep1 [[flat]];
        float3 planeX [[flat]];
        float3 planeY [[flat]];
        float3 irradiance0 [[flat]];
        float3 irradiance1 [[flat]];
        float2 q;
        float slack [[flat]];
        // How far a point in eye space lies on the cell's own side of the water, or 0 everywhere away from water.
        float4 side [[flat]];
      };

      struct GBufferImage
      {
        texture2d<float> image [[id(0)]];
      };

      constant float2 bounds[6] = { float2(0.0, 0.0), float2(1.0, 0.0), float2(1.0, 1.0),
                                    float2(0.0, 0.0), float2(1.0, 1.0), float2(0.0, 1.0) };

      static float cross2(float2 a, float2 b) { return a.x * b.y - a.y * b.x; }

      // Corners that lie on surfaces facing different ways, or that are spread far apart, straddle a gap instead of
      // lying on one surface.
      static bool onOneSurface(Bundle a, Bundle b, Bundle c, float reach)
      {
        if (min(a.hit.w, min(b.hit.w, c.hit.w)) < 0.5) return false;
        // Rays that went through the water and rays that came off it never share a cell.
        if (a.hit.w != b.hit.w || a.hit.w != c.hit.w) return false;
        if (min(dot(a.normal.xyz, b.normal.xyz), min(dot(a.normal.xyz, c.normal.xyz), dot(b.normal.xyz, c.normal.xyz))) < 0.8) return false;
        return max(distance(a.hit.xyz, b.hit.xyz), max(distance(a.hit.xyz, c.hit.xyz), distance(b.hit.xyz, c.hit.xyz))) <= reach;
      }

      // The corners only sweep when every one of them was traced, so the triangle moves as one piece.
      static float3 sweepOf(float4 a, float4 b, float4 c, float3x3 rotate)
      {
        return min(a.w, min(b.w, c.w)) > 0.5 ? rotate * (a.xyz + b.xyz + c.xyz) / 3.0 : float3(0.0);
      }

      vertex VertOut vert_main(VertIn in [[stage_in]],
                               constant U& u [[buffer(2)]],
                               const device Bundle* bundles [[buffer(5)]])
      {
        VertOut out = {};
        int grid = int(u.params.w);
        int index = int(in.a_position.x);
        int slot = int(in.a_position.y);
        int2 cell = int2(index % grid, index / grid);
        if (cell.x >= grid - 1 || cell.y >= grid - 1) return out;

        int base = cell.y * grid + cell.x;
        Bundle a = bundles[base];
        Bundle b = bundles[base + 1];
        Bundle c = bundles[base + grid + 1];
        Bundle d = bundles[base + grid];
        // Water cells are spaced as far apart as the grid lands them, so a gap is a few of their own widths.
        float reach = u.strength.w < 0.0 ? u.params.z * max(max(a.power.w, b.power.w), max(c.power.w, d.power.w)) : u.params.z;
        bool first = onOneSurface(a, b, c, reach);
        bool second = onOneSurface(a, c, d, reach);
        if (!first && !second) return out;

        // Everything is in eye space, in the plane of the surface the corners landed on.
        float3x3 rotate = float3x3(u.view[0].xyz, u.view[1].xyz, u.view[2].xyz);
        float3 A = (u.view * float4(a.hit.xyz, 1.0)).xyz;
        float3 B = (u.view * float4(b.hit.xyz, 1.0)).xyz;
        float3 C = (u.view * float4(c.hit.xyz, 1.0)).xyz;
        float3 D = (u.view * float4(d.hit.xyz, 1.0)).xyz;
        float3 normal = normalize((first ? b.normal.xyz : float3(0.0)) + (second ? d.normal.xyz : float3(0.0)) + a.normal.xyz + c.normal.xyz);
        float3 helper = abs(normal.y) < 0.99 ? float3(0.0, 1.0, 0.0) : float3(1.0, 0.0, 0.0);
        float3 px = normalize(cross(helper, normal));
        float3 py = cross(normal, px);
        float2 b2 = float2(dot(B - A, px), dot(B - A, py));
        float2 c2 = float2(dot(C - A, px), dot(C - A, py));
        float2 d2 = float2(dot(D - A, px), dot(D - A, py));

        float3 sx0 = first ? sweepOf(a.acrossX, b.acrossX, c.acrossX, rotate) : float3(0.0);
        float3 sy0 = first ? sweepOf(a.acrossY, b.acrossY, c.acrossY, rotate) : float3(0.0);
        float3 sx1 = second ? sweepOf(a.acrossX, c.acrossX, d.acrossX, rotate) : float3(0.0);
        float3 sy1 = second ? sweepOf(a.acrossY, c.acrossY, d.acrossY, rotate) : float3(0.0);
        float4 sweep0 = float4(dot(sx0, px), dot(sx0, py), dot(sy0, px), dot(sy0, py));
        float4 sweep1 = float4(dot(sx1, px), dot(sx1, py), dot(sy1, px), dot(sy1, py));

        // One quad that covers both triangles at every point of their sweep. It is a pixel wider so that no edge gets
        // cut off.
        float pixel = pixelSizeAt(abs(A.z), u.proj, u.params.y);
        float2 spread = 0.5 * max(abs(sweep0.xy) + abs(sweep0.zw), abs(sweep1.xy) + abs(sweep1.zw)) + pixel;
        float2 lo = float2(0.0), hi = float2(0.0);
        if (first) { lo = min(lo, min(b2, c2)); hi = max(hi, max(b2, c2)); }
        if (second) { lo = min(lo, min(c2, d2)); hi = max(hi, max(c2, d2)); }
        float2 corner = mix(lo - spread, hi + spread, bounds[slot]);
        float4 clip = u.proj * float4(A + px * corner.x + py * corner.y, 1.0);
        if (clip.w <= 1e-4) return out;

        // Spreads half of a cell's light over each triangle's area, with a small floor for triangles that have
        // collapsed.
        float minimum = 0.02 * pixel * pixel;
        out.position = clip;
        out.a = A;
        out.b = b2;
        out.c = c2;
        out.d = d2;
        out.sweep0 = sweep0;
        out.sweep1 = sweep1;
        out.planeX = px;
        out.planeY = py;
        out.irradiance0 = first ? (a.power.rgb + b.power.rgb + c.power.rgb) / 6.0 / max(0.5 * abs(cross2(b2, c2)), minimum) : float3(0.0);
        out.q = corner;
        out.slack = 2.0 * pixel;
        out.side = float4(0.0);
        if (u.strength.w < 0.0) {
          float3 up = u.view[u.strength.x > 0.5 ? 2 : 1].xyz;
          out.side = float4(up, -dot(up, u.view[3].xyz) - u.water.x) * (a.hit.w > 1.5 ? 1.0 : -1.0);
        }
        out.irradiance1 = second ? (a.power.rgb + c.power.rgb + d.power.rgb) / 6.0 / max(0.5 * abs(cross2(c2, d2)), minimum) : float3(0.0);
        return out;
      }

      // Narrows a segment's span to the part on the kept side of one line.
      static void keep(thread float& t0, thread float& t1, float a, float b)
      {
        if (abs(b) < 1e-12) { if (a < 0.0) t1 = -1e30; }
        else if (b > 0.0) t0 = max(t0, -a / b);
        else t1 = min(t1, -a / b);
      }

      // The share of the light's square that lies inside all three lines. It is summed along the square's boundary, so
      // nothing that leaves the square is counted.
      static float squareInside(float3 l, float2 g0, float2 g1, float2 g2)
      {
        float2 g[3] = { g0, g1, g2 };
        float area = 0.0;
        const float2 corners[4] = { float2(-0.5, -0.5), float2(0.5, -0.5), float2(0.5, 0.5), float2(-0.5, 0.5) };
        for (int k = 0; k < 4; ++k) {
          float2 p = corners[k], d = corners[(k + 1) & 3] - p;
          float t0 = 0.0, t1 = 1.0;
          for (int i = 0; i < 3; ++i) keep(t0, t1, l[i] + dot(g[i], p), dot(g[i], d));
          if (t1 > t0) area += cross2(p + t0 * d, p + t1 * d);
        }
        for (int i = 0; i < 3; ++i) {
          float gg = dot(g[i], g[i]);
          if (gg < 1e-16) continue;
          float2 p = -l[i] * g[i] / gg, d = float2(g[i].y, -g[i].x);
          float t0 = -1e30, t1 = 1e30;
          keep(t0, t1, 0.5 - p.x, -d.x);
          keep(t0, t1, 0.5 + p.x, d.x);
          keep(t0, t1, 0.5 - p.y, -d.y);
          keep(t0, t1, 0.5 + p.y, d.y);
          for (int j = 0; j < 3; ++j) if (j != i) keep(t0, t1, l[j] + dot(g[j], p), dot(g[j], d));
          if (t1 > t0) area += cross2(p + t0 * d, p + t1 * d);
        }
        return saturate(0.5 * area);
      }

      // The share of the light whose sweeping triangle covers p, as the light's width and height move it.
      static float coverage(float2 p, float2 e1, float2 e2, float4 sweep)
      {
        float det = cross2(e1, e2);
        if (abs(det) < 1e-12) return 0.0;
        float2x2 inverse = float2x2(float2(e2.y, -e1.y), float2(-e2.x, e1.x)) / det;
        float2 at = inverse * p;
        float2 alongX = -(inverse * sweep.xy);
        float2 alongY = -(inverse * sweep.zw);

        // Only pixels on the soft border of a caustic need the exact share.
        float3 edge = float3(at.x, at.y, 1.0 - at.x - at.y);
        float2 gx = float2(alongX.x, alongY.x);
        float2 gy = float2(alongX.y, alongY.y);
        float2 gz = -float2(alongX.x + alongX.y, alongY.x + alongY.y);
        float3 reach = 0.5 * float3(abs(gx.x) + abs(gx.y), abs(gy.x) + abs(gy.y), abs(gz.x) + abs(gz.y));
        if (any(edge + reach < 0.0)) return 0.0;
        if (all(edge - reach >= 0.0)) return 1.0;

        return squareInside(edge, gx, gy, gz);
      }

      // Whether the swept triangle can reach p at all, widened a little on the surface.
      static bool reaches(float2 p, float2 e1, float2 e2, float4 sweep, float slack)
      {
        float det = cross2(e1, e2);
        if (abs(det) < 1e-12) return false;
        float2x2 inverse = float2x2(float2(e2.y, -e1.y), float2(-e2.x, e1.x)) / det;
        float2 at = inverse * p;
        float2 alongX = -(inverse * sweep.xy);
        float2 alongY = -(inverse * sweep.zw);
        float3 edge = float3(at.x, at.y, 1.0 - at.x - at.y);
        float2 gx = float2(alongX.x, alongY.x);
        float2 gy = float2(alongX.y, alongY.y);
        float2 gz = -float2(alongX.x + alongX.y, alongY.x + alongY.y);
        float3 reach = 0.5 * float3(abs(gx.x) + abs(gx.y), abs(gy.x) + abs(gy.y), abs(gz.x) + abs(gz.y));

        // How far the slack moves each barycentric coordinate.
        float2 r0 = float2(inverse[0][0], inverse[1][0]);
        float2 r1 = float2(inverse[0][1], inverse[1][1]);
        float3 widen = slack * float3(length(r0), length(r1), length(r0 + r1));
        return all(edge + reach + widen >= 0.0);
      }

      fragment float4 frag_main(VertOut in [[stage_in]],
                                constant U& u [[buffer(2)]],
                                constant GBufferImage& positions [[buffer(5)]],
                                constant GBufferImage& normals [[buffer(6)]])
      {
        // The caustic texture has its own size and the gbuffer has the render's size. The quad's plane rules out most
        // pixels before any gbuffer read.
        bool may0 = any(in.irradiance0 > 0.0) && reaches(in.q, in.b, in.c, in.sweep0, in.slack);
        bool may1 = any(in.irradiance1 > 0.0) && reaches(in.q, in.c, in.d, in.sweep1, in.slack);
        if (!may0 && !may1) discard_fragment();

        float2 gbufferSize = float2(positions.image.get_width(), positions.image.get_height());
        float2 perCausticPixel = gbufferSize / max(u.params.xy, float2(1.0));
        uint2 pixel = uint2(clamp(in.position.xy * perCausticPixel, float2(0.0), gbufferSize - 1.0));
        float4 n = normals.image.read(pixel);
        if (n.a < 0.5) discard_fragment();
        float3 x = positions.image.read(pixel).xyz;
        float3 offset = x - in.a;

        // Only draws on the surface the cell lies on, not on whatever stands in front of or behind it. The surface may
        // be off by a centimeter plus a little more with distance, and the water's meters per unit turns that
        // centimeter into stage units.
        float centimeter = 0.01 / max(u.water.y, 1e-6);
        if (abs(dot(offset, cross(in.planeX, in.planeY))) > centimeter + 0.02 * abs(x.z)) discard_fragment();

        if (dot(in.side.xyz, x) + in.side.w < 0.0) discard_fragment();

        float2 p = float2(dot(offset, in.planeX), dot(offset, in.planeY));
        float cover0 = may0 ? coverage(p, in.b, in.c, in.sweep0) : 0.0;
        float cover1 = may1 ? coverage(p, in.c, in.d, in.sweep1) : 0.0;
        float3 irradiance = in.irradiance0 * cover0 + in.irradiance1 * cover1;
        if (all(irradiance <= 0.0)) discard_fragment();

        // Water keeps how much of the pixel its cells covered and at what depth, so the shading knows where it has
        // caustics.
        if (u.strength.w < 0.0) {
          float cover = cover0 + cover1;
          return float4(irradiance.r, cover, cover * log2(max(-x.z, 1e-4)), 0.0);
        }

        float3 toLight = u.light.w > 0.5 ? (u.view * float4(u.light.xyz, 1.0)).xyz - x : (u.view * float4(u.light.xyz, 0.0)).xyz;
        float3 light;
        if (u.strength.w > 0.0) {
          // A local light's caustics add up with every other light's as irradiance, faded the same way the lighting
          // pass fades its light.
          float reach = length_squared(toLight) / u.strength.w;
          float window = saturate(1.0 - reach * reach);
          light = irradiance * u.strength.rgb * window * window;
        } else {
          // The sun's caustics are stored as a fraction of the light it would bring without the glass.
          light = irradiance / max(dot(normalize(n.xyz), normalize(toLight)), 0.05);
        }
        return float4(min(light, float3(60000.0)), 0.0);
      }
      """#

    private var kernels = Akari.ComputeKernels<Kernel>()
    private var meshShader: GLuint = 0
    private var cells: GLuint = 0
    private var bundles: GLuint = 0
    private var failed = false
    private var frame: UInt32 = 0

    /// The frame's sun, camera, water and gbuffer, set before the graph runs.
    var sun = SIMD4<Float>.zero
    var view = Akari.Matrix4.identity
    var projection = Akari.Matrix4.identity
    var water = GlassCaustics.Water()
    var gbuffer: (position: GLuint, normal: GLuint) = (0, 0)
    var size = SIMD2<Float>(1, 1)
    var grid = 384
    var final = false
    /// The sun's shadow pages, which say what stands between the sun and the water.
    var pages = GlassCaustics.Pages()

    func precompileShaders()
    {
      guard kernels.isEmpty, !failed else { return }
      kernels = .precompile()
      meshShader = Akari.ShaderSource.shader("akari-water-mesh",
                                             msl: WaterCaustics.meshMSL,
                                             owner: self)
      { owner, fresh in
        defer { owner.meshShader = fresh }
        return owner.meshShader
      }
    }

    private func prepare() -> Bool
    {
      if failed { return false }
      precompileShaders()
      if !kernels.allBuilt
      {
        guard kernels.wait().isEmpty, meshShader != 0
        else
        {
          Akari.Log.error("water", "caustic kernels failed to compile, the water falls back to its own caustics")
          failed = true
          return false
        }
      }

      return true
    }

    /// Traces the grid's rays through the waves onto the gbuffer.
    func trace()
    {
      guard prepare(), gbuffer.position != 0, gbuffer.normal != 0, ensureBuffers() else { return }
      frame &+= 1
      let kernel = kernels[.trace]

      // Labgl lays uniforms out in the order they're first set, which is the order of `U`.
      kernel.set(.invView, view.inverse())
      kernel.set(.view, view)
      kernel.set(.params, SIMD4<Float>(Float(grid),
                                       water.plane.z,
                                       final ? Float(frame % 4096) : 0,
                                       final ? 1 : 0))
      kernel.set(.sun, sun)
      kernel.set(.glassWater, water.plane)
      kernel.set(.glassWaterBounds, water.bounds)
      kernel.set(.glassWaterWaves, water.waves)
      kernel.set(.waterOcean, water.ocean)
      kernel.set(.glassWaterTurn, water.turn)
      kernel.set(.proj, projection)
      kernel.set(.sunMatrix, pages.sun.view)
      kernel.set(.eyeToLightRotation, pages.sun.eyeToLightRotation)
      kernel.set(.directionalRefOffset, SIMD4<Float>(pages.sun.refOffset.x,
                                                     pages.sun.refOffset.y,
                                                     pages.sun.refOffset.z,
                                                     pages.sun.lodBias))
      kernel.set(.lodRange, SIMD4<Float>(Float(pages.sun.lodMin),
                                         Float(pages.sun.lodMax),
                                         pages.sun.isClipmap ? 1 : 0,
                                         Float(pages.sunLevels)))
      kernel.set(.pages, SIMD4<Float>(pages.ready ? 1 : 0,
                                      0,
                                      0,
                                      0))
      kernel.bind(bundles)
      kernel.sample(gbuffer.position, at: 0)
      kernel.sample(gbuffer.normal, at: 1)
      for (index, tile) in water.tiles.enumerated()
      {
        kernel.sample(tile, at: 2 + index)
      }
      kernel.sample(pages.data, at: 5)
      kernel.sample(pages.table, at: 6)
      kernel.image(pages.atlas,
                   at: 7,
                   format: GLenum(GL_R32UI))
      kernel.dispatch((grid * grid + 63) / 64)
    }

    /// Draws the traced grid as triangles into the water caustic texture.
    func splat()
    {
      guard meshShader != 0, bundles != 0, cells != 0 else { return }
      gl.useShader(meshShader)
      gl.setShaderUniform(meshShader, .view, view)
      gl.setShaderUniform(meshShader, .proj, projection)
      gl.setShaderUniform(meshShader, .glassLight, SIMD4<Float>(sun.x,
                                                                sun.y,
                                                                sun.z,
                                                                0))

      // A triangle wider than a few grid cells spans a gap between surfaces. A negative strength marks the water,
      // and the first number is then whether the stage is z up.
      gl.setShaderUniform(meshShader, .params, SIMD4<Float>(size.x,
                                                            size.y,
                                                            6,
                                                            Float(grid)))
      gl.setShaderUniform(meshShader, .strength, SIMD4<Float>(water.waves.y,
                                                              1,
                                                              1,
                                                              -1))
      gl.setShaderUniform(meshShader, .glassWater, water.plane)
      gl.setShaderVertexBuffer(meshShader,
                               index: 5,
                               buffer: bundles)
      gl.setShaderImageArgument(meshShader,
                                bufferIndex: 5,
                                texture: gbuffer.position)
      gl.setShaderImageArgument(meshShader,
                                bufferIndex: 6,
                                texture: gbuffer.normal)

      let stride = GLsizei(Akari.Geom.Batch.vertexStride)
      let floatBytes = MemoryLayout<Float>.stride
      gl.bindBuffer(target: GL_ARRAY_BUFFER, buffer: cells)
      gl.enableClientState(GL_VERTEX_ARRAY)
      gl.enableClientState(GL_COLOR_ARRAY)
      gl.enableClientState(GL_TEXTURE_COORD_ARRAY)
      gl.enableClientState(GL_NORMAL_ARRAY)
      gl.vertexPointer(size: 4,
                       type: GL_FLOAT,
                       stride: stride,
                       pointer: .init(bitPattern: 0))
      gl.colorPointer(size: 4,
                      type: GL_FLOAT,
                      stride: stride,
                      pointer: .init(bitPattern: 4 * floatBytes))
      gl.texCoordPointer(size: 2,
                         type: GL_FLOAT,
                         stride: stride,
                         pointer: .init(bitPattern: 8 * floatBytes))
      gl.normalPointer(type: GL_FLOAT,
                       stride: stride,
                       pointer: .init(bitPattern: 10 * floatBytes))
      gl.drawArrays(mode: GL_TRIANGLES,
                    first: 0,
                    count: GLsizei(grid * grid * GlassCaustics.cellVertices))
      gl.disableClientState(GL_NORMAL_ARRAY)
      gl.disableClientState(GL_TEXTURE_COORD_ARRAY)
      gl.disableClientState(GL_COLOR_ARRAY)
      gl.disableClientState(GL_VERTEX_ARRAY)
      gl.bindBuffer(target: GL_ARRAY_BUFFER, buffer: 0)
      gl.useShader(0)
    }

    private func ensureBuffers() -> Bool
    {
      let count = Self.maxGrid * Self.maxGrid
      if bundles == 0
      {
        bundles = gl.createBuffer(usage: LGL_BUFFER_COMPUTE_READ | LGL_BUFFER_COMPUTE_WRITE,
                                  sizeBytes: GLsizei(count * GlassCaustics.bundleBytes))
      }

      if cells == 0
      {
        let floatsPerVertex = Akari.Geom.Batch.vertexStride / MemoryLayout<Float>.stride
        let vertexCount = count * GlassCaustics.cellVertices
        cells = gl.createBuffer(usage: LGL_BUFFER_VERTEX | LGL_BUFFER_MAP_WRITE,
                                sizeBytes: GLsizei(vertexCount * Akari.Geom.Batch.vertexStride))
        guard cells != 0, let p = gl.mapBuffer(cells)?.assumingMemoryBound(to: Float.self) else { return false }
        p.update(repeating: 0, count: vertexCount * floatsPerVertex)
        for vertex in 0 ..< vertexCount
        {
          p[vertex * floatsPerVertex] = Float(vertex / GlassCaustics.cellVertices)
          p[vertex * floatsPerVertex + 1] = Float(vertex % GlassCaustics.cellVertices)
        }

        gl.unmapBuffer(cells)
      }

      return bundles != 0 && cells != 0
    }

    func release()
    {
      kernels.release()
      if meshShader != 0 { gl.deleteShader(meshShader) }
      meshShader = 0
      for buffer in [
        bundles,
        cells,
      ] where buffer != 0
      {
        gl.deleteBuffer(buffer)
      }
      bundles = 0
      cells = 0
    }

    /// Runs one thread per grid corner. What a screen point shows is traced back to the surface as calm water would have
    /// lit it, and then out again through the waves, or off them for a point above the water.
    fileprivate static let traceMSL = #"""
      #include <metal_stdlib>
      using namespace metal;

      \#(Akari.RenderGraph.ShaderLibrary.waterMSL)

      struct U
      {
        float4x4 invView;
        float4x4 view;
        float4 params;
        float4 sun;
        float4 water;
        float4 waterBounds;
        float4 waterWaves;
        float4 waterOcean;
        float4 waterTurn;
        float4x4 proj;
        float4x4 sunView;
        float4x4 sunRotation;
        float4 sunOffset;
        float4 sunLevels;
        float4 pages;
      };

      struct Pages
      {
        texture2d_array<uint, access::read> atlas;
        texture2d<float> data;
        texture2d<float> table;

        // The water is traced on every frame, so it never needs to know which pages it looked at.
        void look(int, int) const {}
        void lookAt(int, float2) const {}
      };

      \#(GlassCaustics.sunPageMSL)

      struct Bundle
      {
        float4 hit;
        float4 power;
        float4 normal;
        float4 acrossX;
        float4 acrossY;
      };

      // Water space has the up axis in z, so y and z are swapped both ways for a y up stage.
      static float3 swapUp(float3 p, bool zUp)
      {
        return zUp ? p : p.xzy;
      }

      // Returns the surface under a grid corner in water space, with its normal there in water space and in eye space.
      // It has to lie where the water can light it, either under the water or facing the sun's reflection above it.
      static bool floorAt(constant U& u, texture2d<float> positions, texture2d<float> normals, int2 corner, float2 shift,
                          thread float3& bed, thread float3& n, thread float3& eyeNormal)
      {
        int grid = int(u.params.x);
        if (any(corner < 0) || any(corner >= grid)) return false;

        float2 screen = float2(positions.get_width(), positions.get_height());
        float2 at = min((float2(corner) + shift) / float(grid) * screen, screen - 1.0);
        uint2 pixel = uint2(at);
        float4 n4 = normals.read(pixel);
        if (n4.a < 0.5) return false;

        // The floor right under the corner is blended from the four texels around it when they lie on one surface. A
        // corner snapped to its texel spaces the cells unevenly, which shows as a checker of brighter and dimmer cells.
        float3 eye = positions.read(pixel).xyz;
        float2 f = at - 0.5;
        uint2 i0 = uint2(clamp(floor(f), float2(0.0), screen - 2.0));
        float2 t = saturate(f - float2(i0));
        float3 p00 = positions.read(i0).xyz;
        float3 p10 = positions.read(i0 + uint2(1, 0)).xyz;
        float3 p01 = positions.read(i0 + uint2(0, 1)).xyz;
        float3 p11 = positions.read(i0 + uint2(1, 1)).xyz;
        float covered = min(min(normals.read(i0).a, normals.read(i0 + uint2(1, 0)).a),
                            min(normals.read(i0 + uint2(0, 1)).a, normals.read(i0 + uint2(1, 1)).a));
        float spanZ = max(max(p00.z, p10.z), max(p01.z, p11.z)) - min(min(p00.z, p10.z), min(p01.z, p11.z));
        if (covered >= 0.5 && spanZ < 0.02 * abs(eye.z) + 0.01) eye = mix(mix(p00, p10, t.x), mix(p01, p11, t.x), t.y);

        bool zUp = u.waterWaves.y > 0.5;
        bed = swapUp((u.invView * float4(eye, 1.0)).xyz, zUp);
        eyeNormal = normalize(n4.xyz);
        n = normalize(swapUp((u.invView * float4(eyeNormal, 0.0)).xyz, zUp));

        // Past the depth where the shading fades the caustics out, their rays land far apart and would only overdraw.
        if (abs(u.water.x - bed.z) * u.water.y > 8.0) return false;

        float2 over = bed.xy;
        if (bed.z >= u.water.x) {
          float3 up = swapUp(-normalize(u.sun.xyz), zUp) * float3(1.0, 1.0, -1.0);
          if (up.z < 1e-3 || dot(up, n) > -1e-3) return false;
          over -= up.xy * ((bed.z - u.water.x) / up.z);
        }

        float2 along = float2(dot(over, u.waterTurn.xy), over.y * u.waterTurn.x - over.x * u.waterTurn.y);
        return all(along >= u.waterBounds.xy) && all(along <= u.waterBounds.zw);
      }

      // Finds where light coming down along incident at s lands on the plane through bed, once the surface has let it
      // through or reflected it.
      static bool landOn(constant U& u, float2 s, float2 g, float3 incident, float3 bed, float3 n, bool above, thread float3& hit)
      {
        float3 facet = normalize(float3(-g, 1.0));
        float3 r = above ? reflect(incident, facet) : refract(incident, facet, 1.0 / u.params.y);
        float3 top = float3(s, u.water.x);
        float facing = dot(r, n);
        hit = bed;
        if ((above ? -r.z : r.z) > -1e-3 || facing > -1e-3) return false;

        hit = top + r * (dot(bed - top, n) / facing);
        return true;
      }

      // Returns whether the sun reaches the surface at top, and its reflection then reaches hit. The sun's shadow pages
      // answer the first, and what the camera sees between the two answers the second.
      static bool bounces(constant U& u, Pages pages, texture2d<float> positions, texture2d<float> normals, float3 top, float3 hit, bool zUp)
      {
        if (u.pages.x > 0.5) {
          float3 from = swapUp(top, zUp), surface, drawn;
          float texel;
          int found = sunPageSurface(u, pages, from, surface, texel, drawn);
          if (found < 0) return false;
          if (found == 1 && dot(surface - from, normalize(u.sun.xyz)) > 0.03 / u.water.y + 4.0 * texel) return false;
        }

        float2 screen = float2(positions.get_width(), positions.get_height());
        float3 a = (u.view * float4(swapUp(top, zUp), 1.0)).xyz;
        float3 b = (u.view * float4(swapUp(hit, zUp), 1.0)).xyz;
        const int steps = 24;
        for (int i = 1; i < steps; ++i) {
          float3 p = mix(a, b, float(i) / float(steps));
          float4 clip = u.proj * float4(p, 1.0);
          if (clip.w <= 1e-4 || any(abs(clip.xy) >= clip.w)) continue;

          uint2 pixel = uint2((clip.xy / clip.w * 0.5 + 0.5) * screen);
          if (normals.read(pixel).a < 0.5) continue;

          // Something thinner than half a meter is taken to hold the ray up, and anything deeper lets it pass behind.
          float behind = positions.read(pixel).z - p.z;
          if (behind > 0.03 / u.water.y + 0.01 * abs(p.z) && behind < 0.5 / u.water.y) return false;
        }
        return true;
      }

      // Returns the share of light the surface reflects at this cosine, by Schlick's approximation.
      static float mirrored(float cosine, float ior)
      {
        float f0 = pow((ior - 1.0) / (ior + 1.0), 2.0);
        return f0 + (1.0 - f0) * pow(1.0 - saturate(cosine), 5.0);
      }

      // Returns the shorter of the two steps to a corner's neighbors along one grid axis, using the other side when one
      // is missing.
      static bool neighborStep(constant U& u, texture2d<float> positions, texture2d<float> normals, int2 corner, int2 axis, float2 shift,
                       float3 bed, thread float3& d)
      {
        float3 before, after, n, e;
        bool hasBefore = floorAt(u, positions, normals, corner - axis, shift, before, n, e);
        bool hasAfter = floorAt(u, positions, normals, corner + axis, shift, after, n, e);
        if (!hasBefore && !hasAfter) return false;

        float3 a = hasAfter ? after - bed : float3(1e30);
        float3 b = hasBefore ? bed - before : float3(1e30);
        d = length_squared(a) < length_squared(b) ? a : b;
        return true;
      }

      kernel void compute_main(constant U& u [[buffer(0)]],
                               device Bundle* bundles [[buffer(1)]],
                               texture2d<float> positions [[texture(0)]],
                               texture2d<float> normals [[texture(1)]],
                               texture2d<float> ocean0 [[texture(2)]],
                               texture2d<float> ocean1 [[texture(3)]],
                               texture2d<float> ocean2 [[texture(4)]],
                               texture2d<float> pageData [[texture(5)]],
                               texture2d<float> pageTable [[texture(6)]],
                               texture2d_array<uint, access::read> pageAtlas [[texture(7)]],
                               uint id [[thread_position_in_grid]])
      {
        int grid = int(u.params.x);
        if (id >= uint(grid * grid)) return;

        Bundle bundle;
        bundle.hit = float4(0.0);
        bundle.power = float4(0.0);
        bundle.normal = float4(0.0);
        bundle.acrossX = float4(0.0);
        bundle.acrossY = float4(0.0);

        // A final render shifts the grid by a fresh fraction of a cell every sample, while the viewport keeps it still.
        float2 shift = u.params.w > 0.5 ? fract(0.5 + u.params.z * float2(0.7548776662, 0.5698402910)) : float2(0.5);
        int2 corner = int2(int(id) % grid, int(id) / grid);
        bool zUp = u.waterWaves.y > 0.5;
        float3 incident = swapUp(-normalize(u.sun.xyz), zUp);
        float3 calm = refract(incident, float3(0.0, 0.0, 1.0), 1.0 / u.params.y);
        float3 bed, n, eyeNormal, dx, dy;
        if (incident.z > -1e-3 || calm.z > -1e-3 || !floorAt(u, positions, normals, corner, shift, bed, n, eyeNormal)
            || !neighborStep(u, positions, normals, corner, int2(1, 0), shift, bed, dx)
            || !neighborStep(u, positions, normals, corner, int2(0, 1), shift, bed, dy)) {
          bundles[id] = bundle;
          return;
        }

        // The surface point calm water would have sent here, which the waves then bend.
        float mpu = u.water.y;
        bool above = bed.z >= u.water.x;
        if (above) calm = incident * float3(1.0, 1.0, -1.0);
        float2 s = bed.xy - calm.xy * ((bed.z - u.water.x) / calm.z);

        // Light coming off the water keeps its slant, so it travels much farther than the surface is high.
        float depth = above ? distance(bed, float3(s, u.water.x)) : u.water.x - bed.z;

        // Waves shorter than two cells would alias, while waves shorter than the sun's disc at this depth only blur.
        float cell = max(length(dx), length(dy));
        float shortest = waterCausticShortest(depth * mpu, 2.0 * cell * mpu);
        WaterOcean ocean = { ocean0, ocean1, ocean2, u.waterOcean };
        float2 g = waterSlope(ocean, s * mpu, u.waterWaves.x, shortest, u.waterWaves.w);
        float3 hit;
        bool lands = landOn(u, s, g, incident, bed, n, above, hit);

        // The sun's disc sweeps each landing across the floor, which softens the caustics with depth.
        float3 helper = abs(incident.z) < 0.99 ? float3(0.0, 0.0, 1.0) : float3(1.0, 0.0, 0.0);
        float3 ax = normalize(cross(helper, incident));
        float3 ay = cross(incident, ax);
        float spread = tan(u.sun.w) * 0.886;
        float3 x0, x1, y0, y1;
        bool sweeps = landOn(u, s, g, normalize(incident - ax * spread), bed, n, above, x0)
                    & landOn(u, s, g, normalize(incident + ax * spread), bed, n, above, x1)
                    & landOn(u, s, g, normalize(incident - ay * spread), bed, n, above, y0)
                    & landOn(u, s, g, normalize(incident + ay * spread), bed, n, above, y1);
        float3 sweepX = x1 - x0;
        float3 sweepY = y1 - y0;
        if (above) {
          if (!lands || !sweeps) {
            bundles[id] = bundle;
            return;
          }
        }

        // Each corner carries its cell's floor area, so a triangle's light over its landed area is the calm area over
        // the bent one.
        float area = length(cross(dx, dy));
        float power = area;
        if (above) {
          // The shading brings what calm water reflects, so a wave only adds how much more or less it does.
          power *= mirrored(-dot(incident, normalize(float3(-g, 1.0))), u.params.y) / mirrored(-incident.z, u.params.y);
          Pages pages = { pageAtlas, pageData, pageTable };
          if (!bounces(u, pages, positions, normals, float3(s, u.water.x), hit, zUp)) power = 0.0;

          // Waves throw reflected light much farther apart than refracted light.
          cell *= 4.0;
        }

        bundle.hit = float4(swapUp(hit, zUp), above ? 2.0 : 1.0);
        bundle.power = float4(power, power, power, cell);
        bundle.normal = float4(eyeNormal, 0.0);
        bundle.acrossX = float4(swapUp(sweepX, zUp), 1.0);
        bundle.acrossY = float4(swapUp(sweepY, zUp), 1.0);
        bundles[id] = bundle;
      }
      """#
  }

  /// Traces the water's caustics once the gbuffer holds the sea floor.
  fileprivate func traceWater()
  {
    waterCaustics.trace()
  }

  /// Splats them into the water caustic texture.
  fileprivate func splatWater()
  {
    waterCaustics.splat()
  }

  /// Hands the water caustics this frame's sun, camera and gbuffer, and turns their passes on while there is water and
  /// a sun.
  func applyWaterCaustics(sun: SIMD3<Float>,
                          sunAngle: Float,
                          view: Akari.Matrix4,
                          projection: Akari.Matrix4,
                          rendered: Bool)
  {
    let active = water != nil && rendered
    runtime.setPassActive(.waterCausticTrace, active: active)
    runtime.setPassActive(.waterCaustics, active: active)

    // Open water past a pool's size takes its waves from the sea's spectrum, brought to the water's clock every frame.
    let fetch = (water?.fetch ?? 0) * stageMetersPerUnit
    if water != nil
    {
      ocean.update(time: Float(transparency.waterTime.truncatingRemainder(dividingBy: Double(Ocean.period))),
                   fetch: fetch)
    }
    let open = water != nil
      && fetch >= 60
      && ocean.isActive
    oceanState = SIMD4(open ? 1 : 0,
                       1,
                       ocean.variance,
                       0)
    setVector(.waterOcean, oceanState)
    for (index, name) in [Uniform.ocean0, .ocean1, .ocean2].enumerated() where index < ocean.tiles.count
    {
      setSampler(name, ocean.tiles[index])
    }

    // The shading reads the splatted caustics where they landed while y is set.
    let waves = glassWater.waves
    setVector(.waterWaves, SIMD4(waves.x,
                                 active ? 1 : 0,
                                 waves.z,
                                 waves.w))
    shadowAtlas.mirror = active ? (level: glassWater.plane.x, sun: sun, zUp: stageIsZUp) : nil
    guard active else { return }

    waterCaustics.sun = SIMD4(sun, sunAngle)
    waterCaustics.view = view
    waterCaustics.projection = projection
    waterCaustics.water = glassWater
    waterCaustics.gbuffer = (texture(Akari.RenderGraph.GBuffer.position.ref), texture(Akari.RenderGraph.GBuffer.normal.ref))
    waterCaustics.size = SIMD2(Float(sizes.render.width), Float(sizes.render.height))
    waterCaustics.final = causticLightSample != nil
    waterCaustics.pages = causticPages
    waterCaustics.grid = waterCaustics.final ? WaterCaustics.maxGrid : 384
  }

  func attachWaterCaustics()
  {
    let userdata = Unmanaged.passUnretained(self).toOpaque()
    runtime.setPassCallback(.traceWaterCaustics,
                            callback: akariTraceWater,
                            userdata: userdata)
    runtime.setPassCallback(.splatWaterCaustics,
                            callback: akariSplatWater,
                            userdata: userdata)
  }
}

private func akariTraceWater(_ userdata: UnsafeMutableRawPointer?,
                             _: Int32,
                             _: Int32)
{
  userdata.map { Unmanaged<Akari.LabFXEngine>.fromOpaque($0).takeUnretainedValue() }?.traceWater()
}

private func akariSplatWater(_ userdata: UnsafeMutableRawPointer?,
                             _: Int32,
                             _: Int32)
{
  userdata.map { Unmanaged<Akari.LabFXEngine>.fromOpaque($0).takeUnretainedValue() }?.splatWater()
}
