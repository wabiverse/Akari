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
import simd

extension Akari.LabFXEngine
{
  /// caustics under the water plane, a grid of sun rays over the visible sea floor refracted by the waves and drawn as the triangles between where they land
  final class WaterCaustics
  {
    /// the most rays per side of the grid, laid over the screen
    static let maxGrid = 512

    fileprivate enum Kernel: Akari.ComputeKernelName
    {
      case trace

      static let label = "water"
      var glsl: String { "" }
      var msl: String { WaterCaustics.traceMSL }
      var threadgroup: SIMD3<Int> { SIMD3(64, 1, 1) }
    }

    private var kernels = Akari.ComputeKernels<Kernel>()
    private var meshShader: GLuint = 0
    private var cells: GLuint = 0
    private var bundles: GLuint = 0
    private var failed = false
    private var frame: UInt32 = 0

    /// the frame's sun, camera, water and gbuffer, set before the graph runs
    var sun = SIMD4<Float>.zero
    var view = Akari.Matrix4(matrix_identity_float4x4)
    var projection = Akari.Matrix4(matrix_identity_float4x4)
    var water = GlassCaustics.Water()
    var gbuffer: (position: GLuint, normal: GLuint) = (0, 0)
    var size = SIMD2<Float>(1, 1)
    var grid = 384
    var final = false

    func precompileShaders()
    {
      guard kernels.isEmpty, !failed else { return }
      kernels = .precompile()
      meshShader = Akari.ShaderSource.shader("akari-water-mesh", msl: GlassCaustics.meshMSL, owner: self)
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

    /// traces the grid's rays through the waves onto the gbuffer
    func trace()
    {
      guard prepare(), gbuffer.position != 0, gbuffer.normal != 0, ensureBuffers() else { return }
      frame &+= 1
      let kernel = kernels[.trace]

      // labgl lays uniforms out in the order they're first set, the order of `U`
      kernel.set(.invView, view.inverse())
      kernel.set(.view, view)
      kernel.set(.params, SIMD4<Float>(Float(grid), water.plane.z, final ? Float(frame % 4096) : 0, final ? 1 : 0))
      kernel.set(.sun, sun)
      kernel.set(.glassWater, water.plane)
      kernel.set(.glassWaterBounds, water.bounds)
      kernel.set(.glassWaterWaves, water.waves)
      kernel.set(.waterOcean, water.ocean)
      kernel.set(.glassWaterTurn, water.turn)
      kernel.bind(bundles)
      kernel.sample(gbuffer.position, at: 0)
      kernel.sample(gbuffer.normal, at: 1)
      for (index, tile) in water.tiles.enumerated()
      {
        kernel.sample(tile, at: 2 + index)
      }
      kernel.dispatch((grid * grid + 63) / 64)
    }

    /// draws the traced grid as triangles into the water caustic texture
    func splat()
    {
      guard meshShader != 0, bundles != 0, cells != 0 else { return }
      gl.useShader(meshShader)
      gl.setShaderUniform(meshShader, .view, view)
      gl.setShaderUniform(meshShader, .proj, projection)
      gl.setShaderUniform(meshShader, .glassLight, SIMD4<Float>(sun.x, sun.y, sun.z, 0))

      // a triangle wider than a few grid cells spans a gap between surfaces, negative strength marks the water
      gl.setShaderUniform(meshShader, .params, SIMD4<Float>(size.x, size.y, 6, Float(grid)))
      gl.setShaderUniform(meshShader, .strength, SIMD4<Float>(1, 1, 1, -1))
      gl.setShaderVertexBuffer(meshShader, index: 5, buffer: bundles)
      gl.setShaderImageArgument(meshShader, bufferIndex: 5, texture: gbuffer.position)
      gl.setShaderImageArgument(meshShader, bufferIndex: 6, texture: gbuffer.normal)

      let stride = GLsizei(Akari.Geom.Batch.vertexStride)
      let floatBytes = MemoryLayout<Float>.stride
      gl.bindBuffer(target: GL_ARRAY_BUFFER, buffer: cells)
      gl.enableClientState(GL_VERTEX_ARRAY)
      gl.enableClientState(GL_COLOR_ARRAY)
      gl.enableClientState(GL_TEXTURE_COORD_ARRAY)
      gl.enableClientState(GL_NORMAL_ARRAY)
      gl.vertexPointer(size: 4, type: GL_FLOAT, stride: stride, pointer: .init(bitPattern: 0))
      gl.colorPointer(size: 4, type: GL_FLOAT, stride: stride, pointer: .init(bitPattern: 4 * floatBytes))
      gl.texCoordPointer(size: 2, type: GL_FLOAT, stride: stride, pointer: .init(bitPattern: 8 * floatBytes))
      gl.normalPointer(type: GL_FLOAT, stride: stride, pointer: .init(bitPattern: 10 * floatBytes))
      gl.drawArrays(mode: GL_TRIANGLES, first: 0, count: GLsizei(grid * grid * GlassCaustics.cellVertices))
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
      for buffer in [bundles, cells] where buffer != 0 { gl.deleteBuffer(buffer) }
      bundles = 0
      cells = 0
    }

    /// one thread per grid corner, the sea floor under a screen point traced up to the surface along calm water and back down through the waves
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
      };

      struct Bundle
      {
        float4 hit;
        float4 power;
        float4 normal;
        float4 acrossX;
        float4 acrossY;
      };

      // water space has the up axis in z, swapping y and z both ways for a y up stage
      static float3 swapUp(float3 p, bool zUp)
      {
        return zUp ? p : p.xzy;
      }

      // the sea floor under a grid corner in water space, with its normal there in water space and in eye space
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

        // the floor right under the corner, blended from the four texels around it when they lie on one surface
        // a corner snapped to its texel spaces the cells unevenly, which shows as a checker of brighter and dimmer cells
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
        float2 along = float2(dot(bed.xy, u.waterTurn.xy), bed.y * u.waterTurn.x - bed.x * u.waterTurn.y);
        if (bed.z >= u.water.x || any(along < u.waterBounds.xy) || any(along > u.waterBounds.zw)) return false;

        // past the depth the shading fades the caustics out, their rays land far apart and would only overdraw
        if ((u.water.x - bed.z) * u.water.y > 8.0) return false;

        eyeNormal = normalize(n4.xyz);
        n = normalize(swapUp((u.invView * float4(eyeNormal, 0.0)).xyz, zUp));
        return true;
      }

      // where light coming down along incident through the surface at s lands on the floor's plane through bed
      static float3 landOn(constant U& u, float2 s, float2 g, float3 incident, float3 bed, float3 n)
      {
        float3 r = refract(incident, normalize(float3(-g, 1.0)), 1.0 / u.params.y);
        float3 top = float3(s, u.water.x);
        float facing = dot(r, n);
        if (r.z > -1e-3 || facing > -1e-3) return bed;

        return top + r * (dot(bed - top, n) / facing);
      }

      // the shorter of the two steps to a corner's neighbors along one grid axis, the other side when one is missing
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

        // a final render shifts the grid a fresh fraction of a cell every sample, the viewport keeps it still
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

        // the surface point calm water would have sent here, which the waves then bend
        float mpu = u.water.y;
        float depth = u.water.x - bed.z;
        float2 s = bed.xy - calm.xy * (depth / -calm.z);

        // waves shorter than two cells would alias, shorter than the sun's disc at this depth only blur
        float cell = max(length(dx), length(dy));
        float shortest = waterCausticShortest(depth * mpu, 2.0 * cell * mpu);
        WaterOcean ocean = { ocean0, ocean1, ocean2, u.waterOcean };
        float2 g = waterSlope(ocean, s * mpu, u.waterWaves.x, shortest, u.waterWaves.w);
        float3 hit = landOn(u, s, g, incident, bed, n);

        // the sun's disc sweeps each landing across the floor, which softens the caustics with depth
        float3 helper = abs(incident.z) < 0.99 ? float3(0.0, 0.0, 1.0) : float3(1.0, 0.0, 0.0);
        float3 ax = normalize(cross(helper, incident));
        float3 ay = cross(incident, ax);
        float spread = tan(u.sun.w) * 0.886;
        float3 sweepX = landOn(u, s, g, normalize(incident + ax * spread), bed, n) - landOn(u, s, g, normalize(incident - ax * spread), bed, n);
        float3 sweepY = landOn(u, s, g, normalize(incident + ay * spread), bed, n) - landOn(u, s, g, normalize(incident - ay * spread), bed, n);

        // each corner carries its cell's floor area, so a triangle's light over its landed area is the calm area over the bent one
        float area = length(cross(dx, dy));
        bundle.hit = float4(swapUp(hit, zUp), 1.0);
        bundle.power = float4(area, area, area, cell);
        bundle.normal = float4(eyeNormal, 0.0);
        bundle.acrossX = float4(swapUp(sweepX, zUp), 1.0);
        bundle.acrossY = float4(swapUp(sweepY, zUp), 1.0);
        bundles[id] = bundle;
      }
      """#
  }

  /// traces the water's caustics, once the gbuffer holds the sea floor
  fileprivate func traceWater()
  {
    waterCaustics.trace()
  }

  /// splats them into the water caustic texture
  fileprivate func splatWater()
  {
    waterCaustics.splat()
  }

  /// hands the water caustics this frame's sun, camera and gbuffer, and turns their passes on while there is water and a sun
  func applyWaterCaustics(sun: SIMD3<Float>, sunAngle: Float, view: Akari.Matrix4, projection: Akari.Matrix4, rendered: Bool)
  {
    let active = water != nil && rendered
    runtime.setPassActive(.waterCausticTrace, active: active)
    runtime.setPassActive(.waterCaustics, active: active)

    // open water past a pool's size takes its waves from the sea's spectrum, brought to the water's clock every frame
    let fetch = (water?.fetch ?? 0) * stageMetersPerUnit
    if water != nil { ocean.update(time: Float(transparency.waterTime.truncatingRemainder(dividingBy: Double(Ocean.period))), fetch: fetch) }
    let open = water != nil && fetch >= 60 && ocean.isActive
    oceanState = SIMD4(open ? 1 : 0, 1, ocean.variance, 0)
    setVector(.waterOcean, oceanState)
    for (index, name) in [Uniform.ocean0, .ocean1, .ocean2].enumerated() where index < ocean.tiles.count
    {
      setSampler(name, ocean.tiles[index])
    }

    // the shading reads the splatted caustics where they landed while y is set
    let waves = glassWater.waves
    setVector(.waterWaves, SIMD4(waves.x, active ? 1 : 0, waves.z, waves.w))
    guard active else { return }

    waterCaustics.sun = SIMD4(sun, sunAngle)
    waterCaustics.view = view
    waterCaustics.projection = projection
    waterCaustics.water = glassWater
    waterCaustics.gbuffer = (texture(Akari.RenderGraph.GBuffer.position.ref), texture(Akari.RenderGraph.GBuffer.normal.ref))
    waterCaustics.size = SIMD2(Float(sizes.render.width), Float(sizes.render.height))
    waterCaustics.final = causticLightSample != nil
    waterCaustics.grid = waterCaustics.final ? WaterCaustics.maxGrid : 384
  }

  func attachWaterCaustics()
  {
    let userdata = Unmanaged.passUnretained(self).toOpaque()
    runtime.setPassCallback(.traceWaterCaustics, callback: akariTraceWater, userdata: userdata)
    runtime.setPassCallback(.splatWaterCaustics, callback: akariSplatWater, userdata: userdata)
  }
}

private func akariTraceWater(_ userdata: UnsafeMutableRawPointer?, _: Int32, _: Int32)
{
  userdata.map { Unmanaged<Akari.LabFXEngine>.fromOpaque($0).takeUnretainedValue() }?.traceWater()
}

private func akariSplatWater(_ userdata: UnsafeMutableRawPointer?, _: Int32, _: Int32)
{
  userdata.map { Unmanaged<Akari.LabFXEngine>.fromOpaque($0).takeUnretainedValue() }?.splatWater()
}
