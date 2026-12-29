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
import Foundation
import LabGL

extension Akari.LabFXEngine
{
  /// The open sea's waves from a wind spectrum, as three tiles of different sizes that are evolved and transformed on
  /// the gpu every frame.
  final class Ocean
  {
    /// The texels per side of each tile.
    static let size = 256
    /// Each tile's width in meters, with uneven ratios so their repeats never line up.
    static let lengths: [Float] = [250, 37, 5.3]
    /// How much steeper each tile runs than the wind's spectrum, since short chop is what focuses the sun on a shallow
    /// floor.
    static let steepness: [Float] = [1, 1.5, 2.5]
    /// The waves loop over an hour, the same as the water's clock.
    static let period: Float = 3600

    fileprivate enum Kernel: Akari.ComputeKernelName
    {
      case evolve
      case rows
      case columns

      static let label = "ocean"
      var glsl: String
      {
        ""
      }

      var msl: String
      {
        switch self
        {
          case .evolve: Ocean.evolveMSL
          case .rows: Ocean.rowsMSL
          case .columns: Ocean.columnsMSL
        }
      }

      var threadgroup: SIMD3<Int>
      {
        switch self
        {
          case .evolve: SIMD3(8, 8, 1)
          case .rows,
               .columns: SIMD3(Ocean.size / 2, 1, 1)
        }
      }
    }

    private var kernels = Akari.ComputeKernels<Kernel>()
    private var failed = false
    private var seeds: GLuint = 0
    private var spectrum: GLuint = 0
    private var wind: SIMD3<Float>?

    /// Each tile's slopes in x and y, mipped so a far pixel reads its waves averaged.
    private(set) var tiles: [GLuint] = []
    /// The slope variance of every wave, whether it is shorter than a pixel or not.
    private(set) var variance: Float = 0
    /// True once the tiles hold this frame's waves.
    private(set) var isActive = false

    func precompileShaders()
    {
      guard kernels.isEmpty, !failed else { return }
      kernels = .precompile()
    }

    private func prepare() -> Bool
    {
      if failed { return false }
      precompileShaders()
      if !kernels.allBuilt
      {
        guard kernels.wait().isEmpty
        else
        {
          Akari.Log.error("ocean", "kernels failed to compile, open water keeps its summed waves")
          failed = true
          return false
        }
      }

      return ensureTiles()
    }

    /// The wind over `fetch` meters of open water, with its direction across the water and its speed in meters per
    /// second.
    static func wind(fetch: Float) -> SIMD3<Float>
    {
      let speed = min(max(4 + fetch.squareRoot() / 10, 4), 12)
      return SIMD3(0.866, 0.5, speed)
    }

    /// Brings the tiles to `time` seconds for the wind over `fetch` meters.
    func update(time: Float,
                fetch: Float)
    {
      isActive = false
      guard prepare() else { return }

      let next = Self.wind(fetch: fetch)
      if wind != next
      {
        seed(next)
        wind = next
      }

      let n = Self.size
      let evolve = kernels[.evolve]
      evolve.set(.params, SIMD4<Float>(time,
                                       Float(n),
                                       2 * Float.pi / Self.period,
                                       0))
      evolve.bind(seeds, spectrum)
      evolve.dispatch(n / 8, n / 8, Self.lengths.count)

      let rows = kernels[.rows]
      rows.bind(spectrum)
      rows.dispatch(1, n, Self.lengths.count)

      let columns = kernels[.columns]
      columns.bind(spectrum)
      for (index, tile) in tiles.enumerated()
      {
        columns.image(tile,
                      at: index,
                      format: GLenum(GL_RGBA16F))
      }
      columns.dispatch(1, n, Self.lengths.count)

      for tile in tiles
      {
        gl.bindTexture(target: GL_TEXTURE_2D, texture: tile)
        gl.generateMipmap(GL_TEXTURE_2D)
      }

      gl.bindTexture(target: GL_TEXTURE_2D, texture: 0)
      isActive = true
    }

    /// Each wave's starting height and its mirror's, following the wind's spectrum with random phases, and with slopes
    /// held to the wind's roughness.
    private func seed(_ wind: SIMD3<Float>)
    {
      let n = Self.size
      let gravity: Float = 9.81
      let direction = SIMD2(wind.x, wind.y)
      let longest = wind.z * wind.z / gravity
      var heights = [SIMD2<Float>](repeating: .zero, count: n * n * Self.lengths.count)

      // A fixed seed, so every run and every frame sees the same sea.
      var state: UInt64 = 0x9E37_79B9_7F4A_7C15
      func uniform() -> Float
      {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return (Float(state >> 40) + 0.5) / Float(1 << 24)
      }

      func gaussian() -> SIMD2<Float>
      {
        let r = (-2 * log(uniform())).squareRoot()
        let a = 2 * Float.pi * uniform()
        return SIMD2(r * cos(a), r * sin(a))
      }

      var slopes = [Float](repeating: 0, count: Self.lengths.count)
      for (tile, length) in Self.lengths.enumerated()
      {
        // Each tile holds the waves from where the tile before it stops, and the last one goes down to its finest
        // texels.
        let step = 2 * Float.pi / length
        let lo: Float = tile == 0 ? 0 : 2 * Float.pi * 6 / length
        let hi: Float = tile + 1 < Self.lengths.count ? 2 * Float.pi * 6 / Self.lengths[tile + 1] : step * Float(n / 2) * 0.9
        for y in 0 ..< n
        {
          for x in 0 ..< n
          {
            let kx = x < n / 2 ? x : x - n
            let ky = y < n / 2 ? y : y - n
            guard kx != -n / 2, ky != -n / 2, kx != 0 || ky != 0 else { continue }

            let k = SIMD2(Float(kx), Float(ky)) * step
            let magnitude = (k * k).sum().squareRoot()
            guard magnitude >= lo, magnitude < hi else { continue }

            // Waves run along the wind, a few run against it, and none are longer than the wind can raise.
            let along = (k * direction).sum() / magnitude
            let facing = along * along * (along < 0 ? 0.15 : 1)
            let damp = exp(-magnitude * magnitude * 0.0004)
            let power = exp(-1 / (magnitude * longest * magnitude * longest)) / pow(magnitude, 4) * facing * damp
            let amplitude = gaussian() * (power / 2).squareRoot() * step
            heights[(tile * n + y) * n + x] = amplitude
            slopes[tile] += 2 * magnitude * magnitude * (amplitude * amplitude).sum()
          }
        }
      }

      // A clean sea's slopes from its wind, which is what sets how hard the caustics focus. The chop is then steepened
      // on top.
      let target: Float = 0.003 + 0.00512 * wind.z * 0.55
      let total = slopes.reduce(0, +)
      let scale = total > 0 ? (target / total).squareRoot() : 0
      variance = zip(slopes, Self.steepness).reduce(0) { $0 + $1.0 * $1.1 * $1.1 } * scale * scale

      // Each texel carries its wave and the conjugate of its mirror, which is what keeps the transformed slopes real.
      var packed = [SIMD4<Float>](repeating: .zero, count: heights.count)
      for tile in 0 ..< Self.lengths.count
      {
        for y in 0 ..< n
        {
          for x in 0 ..< n
          {
            let mirror = heights[(tile * n + (n - y) % n) * n + (n - x) % n]
            let wave = heights[(tile * n + y) * n + x]
            let gain = scale * Self.steepness[tile]
            packed[(tile * n + y) * n + x] = SIMD4(wave.x * gain,
                                                   wave.y * gain,
                                                   mirror.x * gain,
                                                   -mirror.y * gain)
          }
        }
      }

      if seeds == 0
      {
        seeds = gl.createBuffer(usage: LGL_BUFFER_COMPUTE_READ | LGL_BUFFER_MAP_WRITE,
                                sizeBytes: GLsizei(packed.count * MemoryLayout<SIMD4<Float>>.stride))
      }

      guard seeds != 0, let p = gl.mapBuffer(seeds)?.assumingMemoryBound(to: SIMD4<Float>.self) else { return }
      packed.withUnsafeBufferPointer { p.update(from: $0.baseAddress!, count: packed.count) }
      gl.unmapBuffer(seeds)
    }

    private func ensureTiles() -> Bool
    {
      let n = Self.size
      if spectrum == 0
      {
        spectrum = gl.createBuffer(usage: LGL_BUFFER_COMPUTE_READ | LGL_BUFFER_COMPUTE_WRITE,
                                   sizeBytes: GLsizei(n * n * Self.lengths.count * MemoryLayout<SIMD2<Float>>.stride))
      }

      if tiles.isEmpty
      {
        tiles = Self.lengths.map
        { _ in
          var texture: GLuint = 0
          gl.genTextures(count: 1, textures: &texture)
          gl.bindTexture(target: GL_TEXTURE_2D, texture: texture)
          gl.texParameter(target: GL_TEXTURE_2D,
                          pname: GL_TEXTURE_MIN_FILTER,
                          param: GLint(GL_LINEAR_MIPMAP_LINEAR))
          gl.texParameter(target: GL_TEXTURE_2D,
                          pname: GL_TEXTURE_MAG_FILTER,
                          param: GLint(GL_LINEAR))
          gl.texParameter(target: GL_TEXTURE_2D,
                          pname: GL_TEXTURE_WRAP_S,
                          param: GLint(GL_REPEAT))
          gl.texParameter(target: GL_TEXTURE_2D,
                          pname: GL_TEXTURE_WRAP_T,
                          param: GLint(GL_REPEAT))

          // Labgl sizes the mip chain from the max level set before the texture is allocated.
          gl.texParameter(target: GL_TEXTURE_2D,
                          pname: GL_TEXTURE_MAX_LEVEL,
                          param: GLint(Int(log2(Double(n)))))
          gl.texImage2D(target: GL_TEXTURE_2D,
                        level: 0,
                        internalFormat: GL_RGBA16F,
                        width: GLsizei(n),
                        height: GLsizei(n),
                        border: 0,
                        format: GL_RGBA,
                        type: GLenum(GL_HALF_FLOAT),
                        pixels: nil)
          gl.generateMipmap(GL_TEXTURE_2D)
          return texture
        }
        gl.bindTexture(target: GL_TEXTURE_2D, texture: 0)
      }

      return spectrum != 0 && tiles.allSatisfy { $0 != 0 }
    }

    func release()
    {
      kernels.release()
      for buffer in [
        seeds,
        spectrum,
      ] where buffer != 0
      {
        gl.deleteBuffer(buffer)
      }
      for var texture in tiles where texture != 0
      {
        gl.deleteTextures(count: 1, textures: &texture)
      }
      seeds = 0
      spectrum = 0
      tiles = []
      wind = nil
      isActive = false
    }

    // MARK: Shaders

    private static let commonMSL = #"""
      #include <metal_stdlib>
      using namespace metal;

      constant float oceanLengths[3] = { 250.0, 37.0, 5.3 };

      static float2 cmul(float2 a, float2 b)
      {
        return float2(a.x * b.x - a.y * b.y, a.x * b.y + a.y * b.x);
      }

      // An inverse transform of the 256 values in a, which arrive in bit reversed order, with half a butterfly per
      // thread at each stage.
      static void inverse256(threadgroup float2* a, uint t)
      {
        for (uint span = 1; span < 256; span <<= 1) {
          threadgroup_barrier(mem_flags::mem_threadgroup);
          uint j = t % span;
          uint i0 = (t / span) * span * 2 + j;
          uint i1 = i0 + span;
          float angle = 3.14159265 * float(j) / float(span);
          float2 y = cmul(float2(cos(angle), sin(angle)), a[i1]);
          float2 x = a[i0];
          a[i0] = x + y;
          a[i1] = x - y;
        }
        threadgroup_barrier(mem_flags::mem_threadgroup);
      }

      static uint reversed8(uint i)
      {
        return reverse_bits(i) >> 24;
      }
      """#

    /// Each wave at time t, turned into the slope spectrum, with the x slope in the real part and the y slope in the
    /// imaginary part.
    fileprivate static let evolveMSL = commonMSL + #"""

      struct U
      {
        float4 params;
      };

      kernel void compute_main(constant U& u [[buffer(0)]],
                               const device float4* seeds [[buffer(1)]],
                               device float2* spectrum [[buffer(2)]],
                               uint3 id [[thread_position_in_grid]])
      {
        int n = int(u.params.y);
        uint index = (id.z * uint(n) + id.y) * uint(n) + id.x;
        int2 k = int2(id.xy);
        k = select(k, k - n, k >= n / 2);
        float2 kv = float2(k) * (6.2831853 / oceanLengths[id.z]);

        // Deep water's dispersion is held to whole turns over the loop, so the hour wraps without a seam.
        float step = u.params.z;
        float omega = floor(sqrt(9.81 * length(kv)) / step) * step;
        float phase = fmod(omega * u.params.x, 6.2831853);
        float2 turn = float2(cos(phase), sin(phase));
        float4 seed = seeds[index];
        float2 h = cmul(seed.xy, turn) + cmul(seed.zw, float2(turn.x, -turn.y));
        spectrum[index] = cmul(h, float2(-kv.y, kv.x));
      }
      """#

    /// Transforms every row of every tile in place.
    fileprivate static let rowsMSL = commonMSL + #"""

      kernel void compute_main(device float2* spectrum [[buffer(1)]],
                               uint3 group [[threadgroup_position_in_grid]],
                               uint t [[thread_index_in_threadgroup]])
      {
        threadgroup float2 a[256];
        uint base = (group.z * 256 + group.y) * 256;
        a[reversed8(t)] = spectrum[base + t];
        a[reversed8(t + 128)] = spectrum[base + t + 128];
        inverse256(a, t);
        spectrum[base + t] = a[t];
        spectrum[base + t + 128] = a[t + 128];
      }
      """#

    /// Transforms every column and writes the slopes into each tile's texture.
    fileprivate static let columnsMSL = commonMSL + #"""

      kernel void compute_main(device float2* spectrum [[buffer(1)]],
                               texture2d<float, access::write> tile0 [[texture(0)]],
                               texture2d<float, access::write> tile1 [[texture(1)]],
                               texture2d<float, access::write> tile2 [[texture(2)]],
                               uint3 group [[threadgroup_position_in_grid]],
                               uint t [[thread_index_in_threadgroup]])
      {
        threadgroup float2 a[256];
        uint x = group.y;
        uint base = group.z * 256 * 256 + x;
        a[reversed8(t)] = spectrum[base + t * 256];
        a[reversed8(t + 128)] = spectrum[base + (t + 128) * 256];
        inverse256(a, t);

        for (uint y = t; y < 256; y += 128) {
          float4 slope = float4(a[y], 0.0, 0.0);
          if (group.z == 0) tile0.write(slope, uint2(x, y));
          else if (group.z == 1) tile1.write(slope, uint2(x, y));
          else tile2.write(slope, uint2(x, y));
        }
      }
      """#
  }
}
