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
  /// Traces caustics forward from each glass light. Rays leave through the light's glass map and march against the
  /// light's own shadow pages until they land, whether on screen or off it. Their light is then spread over the
  /// triangles between neighboring rays in that light's tile of the caustic atlas.
  final class GlassCaustics
  {
    /// The rays per side of the grid over each light's glass map, which every glass object shares.
    static let grid = 256
    /// The bytes per traced ray. See the trace's `Bundle`.
    static let bundleBytes = 80
    /// The vertices per grid cell, which make one quad around both its triangles and their sweep.
    static let cellVertices = 6
    /// The brightest value a splat writes, so that one cell focused to a point can't swamp the rest of the tile.
    static let brightest: Float = 30000

    fileprivate enum Kernel: Akari.ComputeKernelName
    {
      case trace
      case ranges
      case fade

      static let label = "glass"
      var glsl: String
      {
        ""
      }

      var msl: String
      {
        switch self
        {
          case .trace: GlassCaustics.traceMSL
          case .ranges: GlassCaustics.rangesMSL
          case .fade: GlassCaustics.fadeMSL
        }
      }

      var threadgroup: SIMD3<Int>
      {
        self == .fade ? SIMD3(16, 16, 1) : SIMD3(64, 1, 1)
      }
    }

    /// The shadow pages that a light's rays land on. These are the light's own cube faces for a local light, and the
    /// sun's levels for the sun.
    struct Pages
    {
      var atlas: GLuint = 0
      var data: GLuint = 0
      var table: GLuint = 0
      /// The tiles and the finer cells the rays mark as looked at.
      var read: GLuint = 0
      var cells: GLuint = 0
      /// Whether the shadows are drawn at all this frame.
      var enabled = false
      /// A local light's shadow slot, which is the same as its glass slot, and the lod its pages start at.
      var slot = 0
      var lod: Float = .init(Akari.ShadowAtlas.punctualLevel)
      var sun = Akari.ShadowAtlas.Sun()
      var sunLevels = 0

      var ready: Bool
      {
        enabled
          && atlas != 0
          && data != 0
          && table != 0
          && read != 0
          && cells != 0
      }
    }

    private var kernels = Akari.ComputeKernels<Kernel>()
    private var meshShader: GLuint = 0
    /// There are `cellVertices` per grid cell, each carrying its cell's index and its corner.
    private var cells: GLuint = 0
    /// Each glass light's rays, by its tile.
    private var bundles: [Int: GLuint] = [:]
    private var failed = false
    /// The lowest and highest glass id in either glass layer over each block of the atlas, so a ray skips the blocks
    /// with no other glass.
    private var ranges: GLuint = 0
    /// The caustic matrix and tile that a splat draws through, as one view of the amplified draw.
    private var views: GLuint = 0
    private var viewports: GLuint = 0

    /// The texels on a side of each block of the glass id ranges.
    static let rangeBlock = 8
    static let rangeWidth = Akari.RenderGraph.GlassAtlas.width / rangeBlock
    static let rangeHeight = Akari.RenderGraph.GlassAtlas.height / rangeBlock

    static var bundleCount: Int
    {
      grid * grid
    }

    /// The glass map's matrix, widened across the light by `causticWidening`. A caustic tile is both drawn and read
    /// through this matrix.
    static func causticMatrix(_ glass: Akari.Matrix4) -> Akari.Matrix4
    {
      // A glass map is fit tightly around the glass, so it is often much narrower one way than the other. Both of its
      // axes are scaled to the wider one's texel size, which keeps the tile's texels square and keeps the light that
      // lands to either side on it.
      let m = glass.simd
      let across = SIMD3(m.columns.0.x, m.columns.1.x, m.columns.2.x)
      let up = SIMD3(m.columns.0.y, m.columns.1.y, m.columns.2.y)
      let wide = min(Akari.Math.length(across), Akari.Math.length(up))
      guard wide > 0 else { return glass }

      let target = wide / Akari.RenderGraph.GlassAtlas.causticWidening
      let scale = SIMD4(target / Akari.Math.length(across),
                        target / Akari.Math.length(up),
                        1,
                        1)
      return Akari.Matrix4(Akari.Math.Float4x4(diagonal: scale)) * glass
    }

    /// Gathers each block's glass id range from the glass maps that were just drawn, once per redraw of the maps.
    func buildRanges(_ textures: GlassTextures)
    {
      guard prepare(), textures.near.normal != 0, textures.behindNear.normal != 0 else { return }

      if ranges == 0
      {
        ranges = gl.createBuffer(usage: LGL_BUFFER_COMPUTE_READ | LGL_BUFFER_COMPUTE_WRITE,
                                 sizeBytes: GLsizei(Self.rangeWidth * Self.rangeHeight * MemoryLayout<SIMD2<Float>>.size))
      }
      guard ranges != 0 else { return }

      let kernel = kernels[.ranges]
      kernel.bind(ranges)
      kernel.sample(textures.near.normal, at: 0)
      kernel.sample(textures.behindNear.normal, at: 1)
      kernel.dispatch((Self.rangeWidth * Self.rangeHeight + 63) / 64)
    }

    func precompileShaders()
    {
      guard kernels.isEmpty, !failed else { return }
      kernels = .precompile()
      meshShader = Akari.ShaderSource.shader("akari-glass-caustic-mesh",
                                             msl: Self.meshMSL,
                                             owner: self)
      { owner, fresh in
        defer { owner.meshShader = fresh }
        return owner.meshShader
      }
    }

    /// Waits for the kernels the first time it is called. It returns false from then on if any of them failed.
    private func prepare() -> Bool
    {
      if failed { return false }
      precompileShaders()
      if !kernels.allBuilt
      {
        guard kernels.wait().isEmpty, meshShader != 0
        else
        {
          Akari.Log.error("glass", "caustic kernels failed to compile, glass casts no caustics")
          failed = true
          return false
        }
      }

      if views == 0
      {
        views = gl.genInstanceTransforms(count: 1)
        viewports = gl.genInstanceViewports(count: 1)
        guard views != 0, viewports != 0
        else
        {
          Akari.Log.error("glass", "caustic tile views failed to allocate, glass casts no caustics")
          failed = true
          return false
        }
      }

      return true
    }

    /// Whether the caustics can be traced at all. This becomes false once a kernel fails.
    var usable: Bool
    {
      !failed
    }

    /// The water above the glass: its level, meters per unit, index and switch, followed by its bounds, time and up
    /// axis.
    struct Water
    {
      var plane = SIMD4<Float>.zero
      var bounds = SIMD4<Float>.zero
      var waves = SIMD4<Float>.zero
      var ocean = SIMD4<Float>.zero
      /// The cosine and sine of the water rectangle's heading.
      var turn = SIMD4<Float>(1, 0, 0, 0)
      /// The sea's three slope tiles, or none.
      var tiles: [GLuint] = []
    }

    /// Scales what a light's caustic tile holds by `keep`. A keep of 0 clears the tile for a fresh start, and anything
    /// less than 1 lets new samples take over.
    func fade(tile: Int,
              keep: Float,
              caustic: (color: GLuint, depth: GLuint))
    {
      guard prepare(), caustic.color != 0, caustic.depth != 0 else { return }

      let origin = Akari.RenderGraph.GlassAtlas.origin(tile)
      let kernel = kernels[.fade]
      kernel.set(.params, SIMD4<Float>(Float(origin.x),
                                       Float(origin.y),
                                       keep,
                                       0))
      kernel.image(caustic.color,
                   at: 0,
                   format: GL_RGBA32F)
      kernel.image(caustic.depth,
                   at: 1,
                   format: GLenum(GL_R32F))
      let groups = Akari.RenderGraph.GlassAtlas.tile / 16
      kernel.dispatch(groups, groups)
    }

    /// Reads the sun's shadow pages, for any kernel whose uniforms hold `sunView`, `sunRotation`, `sunOffset` and
    /// `sunLevels` and whose `Pages` hold the atlas, the level data and the page table. Its `look` hears of every tile
    /// that is looked up.
    static let sunPageMSL = #"""
      // Finds the nearest opaque surface that the sun's shadow pages hold on the ray through q. It returns the same as
      // pageSurface.
      static int sunPageSurface(constant U& u, Pages pages, float3 q, thread float3 &surface, thread float &texel, thread float3 &drawn)
      {
        // For the sun, coarser levels stand in where a finer level has no page, just like the hard sun shadow tap in
        // the shading.
        float3 posEye = (u.sunView * float4(q, 1.0)).xyz;
        float3 lightRel = (u.sunRotation * float4(posEye, 0.0)).xyz;
        float3 delta = lightRel - u.sunOffset.xyz;
        int lodMin = int(u.sunLevels.x);
        float lod = u.sunLevels.z > 0.5
          ? log2(length(delta) * (32.0 / (32.0 - 1.0001)) * 2.0)
          : length(delta.xy) * (32.0 / (32.0 - 2.5001)) / exp2(float(lodMin - 1)) + float(lodMin - 1);
        int levelCount = int(u.sunLevels.w);
        int first = clamp(int(ceil(lod + u.sunOffset.w)), lodMin, int(u.sunLevels.y)) - lodMin;
        for (int i = max(min(first, levelCount - 1), 0); i < levelCount; ++i) {
          float4 slotOffset = pages.data.read(uint2(4, 96 + i));
          float levelSize = exp2(u.sunLevels.x + float(i));
          float2 tileFloat = ((lightRel.xy + slotOffset.yz) / (levelSize * 0.5) * 0.5 + 0.5) * 32.0;
          if (any(tileFloat < float2(0.0)) || any(tileFloat >= float2(32.0))) continue;

          int2 tile = int2(tileFloat);
          pages.look(int(slotOffset.x), tile.y * 32 + tile.x);
          pages.lookAt(int(slotOffset.x), tileFloat / 32.0);
          float4 page = pages.table.read(uint2(tile.y * 32 + tile.x, int(slotOffset.x)));
          if (page.z < 0.5) continue;

          float3 levelDepth = pages.data.read(uint2(5, 96 + i)).xyz;
          float2 frac = fract(tileFloat);
          uint v = pages.atlas.read(uint2(uint(page.y) * 256u + uint(frac.x * 256.0), uint(frac.y * 256.0)), uint(page.x)).r;
          if (v == 0xFFFFFFFFu) return 0;

          // Converts the stored depth back to the light's z, then moves back into the world along the light's z axis.
          float z = ((as_type<float>(v) - 0.5) * 2.0 - levelDepth.z) / levelDepth.y - levelDepth.x;
          float3x3 lightRotation = float3x3(u.sunRotation[0].xyz, u.sunRotation[1].xyz, u.sunRotation[2].xyz);
          float3x3 viewRotation = float3x3(u.sunView[0].xyz, u.sunView[1].xyz, u.sunView[2].xyz);
          float3x3 toWorld = transpose(viewRotation) * transpose(lightRotation);
          surface = q + toWorld * float3(0.0, 0.0, z - lightRel.z);
          texel = levelSize / 8192.0;
          drawn = surface + toWorld * float3(floor(frac * 256.0) + 0.5 - frac * 256.0, 0.0) * texel;
          return 1;
        }
        return -1;
      }
      """#

    /// Traces a glass light's rays into its ray buffer. Each ray lands where it passes behind a surface in the light's
    /// shadow pages.
    func trace(_ glass: GlassFrame,
               textures: GlassTextures,
               pages: Pages,
               ior: Float,
               sample: (point: SIMD2<Float>, spread: Float)?,
               jitter: UInt64,
               water: Water)
    {
      let (near, far, transmit) = (textures.near, textures.far, textures.transmit)
      let (behindNear, behindFar) = (textures.behindNear, textures.behindFar)
      guard
        prepare(),
        pages.ready,
        near.surface != 0,
        near.normal != 0,
        far.surface != 0,
        far.normal != 0,
        transmit.near != 0,
        transmit.behind != 0,
        behindNear.surface != 0,
        behindNear.normal != 0,
        behindFar.surface != 0,
        behindFar.normal != 0
      else { return }

      if bundles[glass.tile] == nil
      {
        bundles[glass.tile] = gl.createBuffer(usage: LGL_BUFFER_COMPUTE_READ | LGL_BUFFER_COMPUTE_WRITE,
                                              sizeBytes: GLsizei(Self.bundleCount * Self.bundleBytes))
      }

      guard let buffer = bundles[glass.tile], buffer != 0, ranges != 0 else { return }
      let origin = SIMD2<Float>(Akari.RenderGraph.GlassAtlas.origin(glass.tile))
      let tile = Float(Akari.RenderGraph.GlassAtlas.tile)
      let kernel = kernels[.trace]
      let sun = pages.sun

      // Labgl lays uniforms out in the order they're first set, which is the order of `U`.
      kernel.set(.glassMatrix, glass.matrix)
      kernel.set(.view, sun.view)
      kernel.set(.sunMatrix, sun.eyeToLightRotation)
      kernel.set(.glassLight, glass.light)
      kernel.set(.params, SIMD4<Float>(Float(Self.grid),
                                       ior,
                                       Float(jitter % 4096),
                                       glass.size))
      // A local light has faded to nothing at its reach. The rays carry on a little past it, so the triangles that
      // cross it stay whole.
      kernel.set(.march, SIMD4<Float>(glass.reach,
                                      48,
                                      glass.light.w > 0.5 ? glass.strength.w * 1.5 : 0,
                                      0))
      kernel.set(.tile, SIMD4<Float>(origin.x,
                                     origin.y,
                                     tile,
                                     tile))
      kernel.set(.glassShapeX, glass.shape.x)
      kernel.set(.glassShapeY, glass.shape.y)
      kernel.set(.glassInverse, glass.matrix.inverse())
      kernel.set(.glassLightSample, Self.lightSample(sample,
                                                     round: glass.light.w < 0.5
                                                       || glass.shape.x.x == 0 && glass.shape.x.y == 0 && glass.shape.x.z == 0))
      kernel.set(.glassWater, water.plane)
      kernel.set(.glassWaterBounds, water.bounds)
      kernel.set(.glassWaterWaves, water.waves)
      kernel.set(.waterOcean, water.ocean)
      kernel.set(.glassWaterTurn, water.turn)
      kernel.set(.glassAxisFocus, glass.emission.axisFocus)
      kernel.set(.glassTintCutoff, glass.emission.tintCutoff)
      kernel.set(.glassEdge, glass.emission.edge)
      kernel.set(.directionalRefOffset, SIMD4<Float>(sun.refOffset.x,
                                                     sun.refOffset.y,
                                                     sun.refOffset.z,
                                                     sun.lodBias))
      kernel.set(.lodRange, SIMD4<Float>(Float(sun.lodMin),
                                         Float(sun.lodMax),
                                         sun.isClipmap ? 1 : 0,
                                         Float(pages.sunLevels)))
      kernel.set(.pages, SIMD4<Float>(Float(pages.slot),
                                      pages.lod,
                                      0,
                                      1))
      kernel.bind(buffer,
                  ranges,
                  pages.read,
                  pages.cells)
      let maps = [
        near.surface,
        near.normal,
        far.surface,
        far.normal,
        transmit.near,
        behindNear.surface,
        behindNear.normal,
        behindFar.surface,
        behindFar.normal,
        transmit.behind,
        pages.data,
        pages.table,
      ] + water.tiles
      for (index, texture) in maps.enumerated()
      {
        kernel.sample(texture, at: index)
      }
      kernel.image(pages.atlas,
                   at: 15,
                   format: GLenum(GL_R32UI))

      kernel.dispatch((Self.bundleCount + 63) / 64)
    }

    /// The point on the light a trace starts from, and how much of the light's size still softens it.
    private static func lightSample(_ sample: (point: SIMD2<Float>, spread: Float)?,
                                    round: Bool) -> SIMD4<Float>
    {
      guard let sample else { return SIMD4(0, 0, 1, 0) }

      // A round light spreads its samples over its disc, and the softening reaches 0.886 of its radius.
      if round
      {
        let radius = sample.point.x.squareRoot() / 0.886
        let angle = 2 * Float.pi * sample.point.y
        return SIMD4(radius * cos(angle),
                     radius * sin(angle),
                     sample.spread,
                     1)
      }

      let square = sample.point * 2 - 1
      return SIMD4(square.x,
                   square.y,
                   sample.spread,
                   1)
    }

    /// Draws a glass light's traced grid as triangles into its tile of the caustic atlas, which the current pass adds
    /// to. Each sample is weighted by `weight`, so the tile holds its share of the samples it is meant to sum.
    func splat(_ glass: GlassFrame,
               weight: Float)
    {
      guard let buffer = bundles[glass.tile], prepare(), ensureCells() else { return }
      gl.useShader(meshShader)
      gl.setShaderUniform(meshShader, .glassLight, glass.light)

      // A triangle stretched far past the glass's size spans a gap between surfaces rather than lying on one.
      gl.setShaderUniform(meshShader, .params, SIMD4<Float>(Float(Akari.RenderGraph.GlassAtlas.tile),
                                                            Self.brightest,
                                                            glass.reach * 0.15,
                                                            Float(Self.grid)))
      gl.setShaderUniform(meshShader, .strength, glass.strength)
      gl.setShaderUniform(meshShader, .weight, SIMD4<Float>(weight,
                                                            0,
                                                            0,
                                                            0))
      gl.setShaderVertexBuffer(meshShader,
                               index: 5,
                               buffer: buffer)

      // The triangles are drawn through the caustic matrix into the light's own tile, the same way the glass maps are
      // drawn into theirs.
      let tile = Int32(Akari.RenderGraph.GlassAtlas.tile)
      let origin = Akari.RenderGraph.GlassAtlas.origin(glass.tile)
      var transform: [Float] = []
      Self.causticMatrix(glass.matrix).withUnsafeFloats { transform.append(contentsOf: $0) }
      let rect: [Int32] = [
        Int32(origin.x),
        Int32(origin.y),
        tile,
        tile,
      ]
      transform.withUnsafeBufferPointer
      {
        gl.instanceTransformsData(handle: views,
                                  size: GLsizei($0.count * MemoryLayout<Float>.size),
                                  transforms: $0.baseAddress,
                                  cullRadius: 0,
                                  usage: GL_STATIC_DRAW)
      }
      rect.withUnsafeBufferPointer
      {
        gl.instanceViewportsData(handle: viewports,
                                 size: GLsizei($0.count * MemoryLayout<Int32>.size),
                                 viewports: $0.baseAddress,
                                 usage: GL_STATIC_DRAW)
      }
      gl.setVertexAmplification(viewsHandle: views,
                                viewportsHandle: viewports,
                                count: 1)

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
                    count: GLsizei(Self.bundleCount * Self.cellVertices))
      gl.disableClientState(GL_NORMAL_ARRAY)
      gl.disableClientState(GL_TEXTURE_COORD_ARRAY)
      gl.disableClientState(GL_COLOR_ARRAY)
      gl.disableClientState(GL_VERTEX_ARRAY)
      gl.bindBuffer(target: GL_ARRAY_BUFFER, buffer: 0)
      gl.disableVertexAmplification()
      gl.useShader(0)
    }

    private func ensureCells() -> Bool
    {
      if cells != 0 { return true }
      let floatsPerVertex = Akari.Geom.Batch.vertexStride / MemoryLayout<Float>.stride
      let vertexCount = Self.bundleCount * Self.cellVertices
      cells = gl.createBuffer(usage: LGL_BUFFER_VERTEX | LGL_BUFFER_MAP_WRITE,
                              sizeBytes: GLsizei(vertexCount * Akari.Geom.Batch.vertexStride))
      guard cells != 0, let p = gl.mapBuffer(cells)?.assumingMemoryBound(to: Float.self) else { return false }
      p.update(repeating: 0, count: vertexCount * floatsPerVertex)
      for vertex in 0 ..< vertexCount
      {
        p[vertex * floatsPerVertex] = Float(vertex / Self.cellVertices)
        p[vertex * floatsPerVertex + 1] = Float(vertex % Self.cellVertices)
      }

      gl.unmapBuffer(cells)
      return true
    }

    /// Drops the rays that were traced through the scene shown before.
    func forgetRays()
    {
      for buffer in bundles.values where buffer != 0
      {
        gl.deleteBuffer(buffer)
      }
      bundles = [:]
    }

    func release()
    {
      kernels.release()
      if meshShader != 0 { gl.deleteShader(meshShader) }
      meshShader = 0
      for buffer in Array(bundles.values) + [
        cells,
        ranges,
      ] where buffer != 0
      {
        gl.deleteBuffer(buffer)
      }
      if views != 0 { gl.deleteInstanceTransforms(count: 1, handles: &views) }
      if viewports != 0 { gl.deleteInstanceViewports(count: 1, handles: &viewports) }
      views = 0
      viewports = 0
      bundles = [:]
      cells = 0
      ranges = 0
    }

    // MARK: Shaders

    /// Runs one thread per grid corner, traced from the light's center and edges. Each thread writes where its ray
    /// lands on the light's shadow pages, the light it carries, and how it moves.
    fileprivate static let traceMSL = #"""
      #include <metal_stdlib>
      using namespace metal;

      \#(Akari.RenderGraph.ShaderLibrary.waterMSL)

      struct U
      {
        float4x4 glassMatrix;
        float4x4 sunView;
        float4x4 sunRotation;
        float4 light;
        float4 params;
        float4 march;
        float4 tile;
        float4 shapeX;
        float4 shapeY;
        float4x4 glassInverse;
        float4 lightSample;
        float4 water;
        float4 waterBounds;
        float4 waterWaves;
        float4 waterOcean;
        float4 waterTurn;
        float4 axisFocus;
        float4 tintCutoff;
        float4 edge;
        float4 sunOffset;
        float4 sunLevels;
        float4 pages;
      };

      struct Bundle
      {
        float4 hit;
        float4 power;
        float4 normal;
        float4 acrossX;
        float4 acrossY;
      };

      struct Maps
      {
        texture2d<float> nearMap;
        texture2d<float> nearNormal;
        texture2d<float> farMap;
        texture2d<float> farNormal;
        texture2d<float> behindNear;
        texture2d<float> behindNearNormal;
        texture2d<float> behindFar;
        texture2d<float> behindFarNormal;
        texture2d<float> transmit;
        texture2d<float> transmitBehind;
        const device float2* ranges;
      };

      // These are the light's shadow pages: the same atlas, page table and level data that the shading reads its
      // shadows from.
      struct Pages
      {
        texture2d_array<uint, access::read> atlas;
        texture2d<float> data;
        texture2d<float> table;
        device atomic_uint* read;
        device atomic_uint* cells;

        // Marks a tile the caustics depend on. A tile with no page counts too, since a page that turns up there later
        // changes what the ray finds.
        void look(int tilemap, int tile) const
        {
          device atomic_uint* mark = read + tilemap * \#(Akari.ShadowAtlas.tilesPerTilemap) + tile;
          if (atomic_load_explicit(mark, memory_order_relaxed) == 0u) atomic_store_explicit(mark, 1u, memory_order_relaxed);
        }

        // Marks the finer cell at uv, which runs from 0 to 1 across the tilemap.
        void lookAt(int tilemap, float2 uv) const
        {
          uint2 cell = uint2(clamp(uv, 0.0, 0.999999) * \#(Float(Akari.ShadowAtlas.readCellRes)));
          uint bit = 1u << (cell.x & 31u);
          device atomic_uint* word = cells + tilemap * \#(Akari.ShadowAtlas.readWordsPerTilemap)
            + int(cell.y * \#(Akari.ShadowAtlas.readCellRes / 32)u + (cell.x >> 5u));
          if ((atomic_load_explicit(word, memory_order_relaxed) & bit) == 0u) atomic_fetch_or_explicit(word, bit, memory_order_relaxed);
        }
      };

      // Returns the distance from the light, measured along the light's direction for the sun.
      static float lightDistance(float3 p, float4 light)
      {
        return light.w > 0.5 ? length(p - light.xyz) : -dot(p, normalize(light.xyz));
      }

      // Returns the texel of the light's tile that p falls in, where the tile starts at origin and is size texels wide.
      static uint2 mapTexel(float3 p, float4x4 m, uint2 origin, uint2 size, thread bool &inside)
      {
        float4 c = m * float4(p, 1.0);
        float2 uv = c.xy / max(c.w, 1e-6) * 0.5 + 0.5;
        inside = c.w > 1e-6 && all(uv >= 0.0) && all(uv < 1.0);
        return origin + min(uint2(max(uv, 0.0) * float2(size)), size - 1);
      }

      // Returns how much light reaches p through the water above it, gathered into caustics by the waves. It returns 1
      // when there is no water.
      static float waterAbove(constant U& u, WaterOcean ocean, float3 p, float3 travel)
      {
        if (u.water.w < 0.5) return 1.0;

        bool zUp = u.waterWaves.y > 0.5;
        float2 across = zUp ? p.xy : p.xz;
        float depth = (u.water.x - (zUp ? p.z : p.y)) * u.water.y;
        float3 down = zUp ? travel : float3(travel.x, travel.z, travel.y);
        float2 along = float2(dot(across, u.waterTurn.xy), across.y * u.waterTurn.x - across.x * u.waterTurn.y);
        if (depth <= 0.0 || down.z >= 0.0 || any(along < u.waterBounds.xy) || any(along > u.waterBounds.zw)) return 1.0;

        return waterLight(ocean, across * u.water.y, depth, down, u.water.z, u.waterWaves.x, 0.0, u.waterWaves.w, u.waterWaves.z > 0.5);
      }

      // Returns two axes perpendicular to axis.
      static void across(float3 axis, thread float3 &x, thread float3 &y)
      {
        float3 helper = abs(axis.y) < 0.99 ? float3(0.0, 1.0, 0.0) : float3(1.0, 0.0, 0.0);
        x = normalize(cross(helper, axis));
        y = cross(axis, x);
      }

      // Returns how much light a surface lets through at an angle whose cosine is c, with the rest reflecting away.
      static float transmitted(float c, float ior)
      {
        float f0 = (ior - 1.0) / (ior + 1.0);
        f0 *= f0;
        return 1.0 - (f0 + (1.0 - f0) * pow(1.0 - saturate(c), 5.0));
      }

      // Returns the near and far side of one glass under a texel, from the layer nearest the light or the one behind
      // it.
      static bool glassAt(Maps maps, uint2 t, float id, thread float4 &near, thread float4 &nearNormal,
                          thread float &far, thread float4 &farNormal)
      {
        nearNormal = maps.nearNormal.read(t);
        if (abs(nearNormal.w - id) < 0.5) {
          near = maps.nearMap.read(t);
          far = maps.farMap.read(t).r;
          farNormal = maps.farNormal.read(t);
          return abs(farNormal.w - id) < 0.5;
        }

        nearNormal = maps.behindNearNormal.read(t);
        if (abs(nearNormal.w - id) < 0.5) {
          near = maps.behindNear.read(t);
          far = maps.behindFar.read(t).r;
          farNormal = maps.behindFarNormal.read(t);
          return abs(farNormal.w - id) < 0.5;
        }

        return false;
      }

      // Returns the point a texel's light ray reaches at a distance from the light.
      static float3 texelPoint(constant U& u, uint2 t, uint2 origin, uint2 mapSize, float distance)
      {
        float2 ndc = (float2(t - origin) + 0.5) / float2(mapSize) * 2.0 - 1.0;
        float4 a = u.glassInverse * float4(ndc, 0.25, 1.0);
        float4 b = u.glassInverse * float4(ndc, 0.75, 1.0);
        float3 p0 = a.xyz / a.w;
        float3 p1 = b.xyz / b.w;
        if (u.light.w > 0.5) return u.light.xyz + normalize(p0 - u.light.xyz) * distance;

        float3 ray = normalize(p1 - p0);
        float along = -dot(ray, normalize(u.light.xyz));
        return p0 + ray * (distance - lightDistance(p0, u.light)) / (abs(along) > 1e-4 ? along : 1.0);
      }

      // Returns the outward normal where a ray leaves the glass. At a seam between flat faces, it uses the face the ray
      // crosses first.
      static bool exitFace(constant U& u, Maps maps, float id, float3 from, float3 dir, float3 q, bool farSide,
                           uint2 origin, uint2 mapSize, thread float3 &normal)
      {
        float4 c = u.glassMatrix * float4(q, 1.0);
        float2 p = (c.xy / max(c.w, 1e-6) * 0.5 + 0.5) * float2(mapSize);
        int2 middle = clamp(int2(p), int2(0), int2(mapSize) - 1);
        float4 near, nearNormal, farNormal;
        float far;
        if (!glassAt(maps, origin + uint2(middle), id, near, nearNormal, far, farNormal)) return false;

        float3 center = normalize(farSide ? farNormal.xyz : nearNormal.xyz);
        float facingSign = dot(center, dir) >= 0.0 ? 1.0 : -1.0;
        normal = center * facingSign;

        int2 base = int2(floor(p - 0.5));
        bool seam = false;
        float nearest = 1e30;
        float3 face = normal;
        for (int k = 0; k < 4; ++k) {
          uint2 t = origin + uint2(clamp(base + int2(k & 1, k >> 1), int2(0), int2(mapSize) - 1));
          if (!glassAt(maps, t, id, near, nearNormal, far, farNormal)) continue;

          float3 n = normalize(farSide ? farNormal.xyz : nearNormal.xyz);
          if (dot(n, center) < 0.9) seam = true;

          float3 outward = n * facingSign;
          float facing = dot(dir, outward);
          if (facing <= 1e-4) continue;

          float3 onFace = farSide ? texelPoint(u, t, origin, mapSize, far) : near.xyz;
          float meet = dot(onFace - from, outward) / facing;
          if (meet > 0.0 && meet < nearest) {
            nearest = meet;
            face = outward;
          }
        }

        if (seam && nearest < 1e29) normal = face;
        return true;
      }

      // Returns whether a point is outside the glass, either in front of its near side or past its far side.
      static bool outsideGlass(constant U& u, Maps maps, float id, float3 q, uint2 origin, uint2 mapSize, thread bool &pastFar)
      {
        bool onMap = true;
        uint2 t = mapTexel(q, u.glassMatrix, origin, mapSize, onMap);
        float4 near, nearNormal, farNormal;
        float far;
        if (!onMap || !glassAt(maps, t, id, near, nearNormal, far, farNormal)) return true;

        float d = lightDistance(q, u.light);
        pastFar = d >= far;
        return pastFar || d <= near.w;
      }

      // Returns whether a point inside the glass has passed its far side.
      static bool pastFarSide(constant U& u, Maps maps, float id, float3 q, uint2 origin, uint2 mapSize)
      {
        bool onMap = true;
        uint2 t = mapTexel(q, u.glassMatrix, origin, mapSize, onMap);
        float4 near, nearNormal, farNormal;
        float far;
        if (!onMap || !glassAt(maps, t, id, near, nearNormal, far, farNormal)) return true;

        return lightDistance(q, u.light) >= far;
      }

      // Marches a ray inside the glass to where it leaves, and gives that side's outward normal.
      static bool leaveGlass(constant U& u, Maps maps, float id, float3 from, float3 inside, float span, uint2 origin, uint2 mapSize,
                             thread float3 &exit, thread float3 &normal)
      {
        float lo = 0.0;
        float hi = -1.0;
        bool pastFar = false;
        for (int k = 1; k <= 24; ++k) {
          float d = span * float(k) / 24.0;
          if (outsideGlass(u, maps, id, from + inside * d, origin, mapSize, pastFar)) {
            hi = d;
            break;
          }
          lo = d;
        }

        if (hi < 0.0) return false;

        for (int k = 0; k < 6; ++k) {
          float mid = 0.5 * (lo + hi);
          if (outsideGlass(u, maps, id, from + inside * mid, origin, mapSize, pastFar)) {
            hi = mid;
          } else {
            lo = mid;
          }
        }

        exit = from + inside * lo;
        outsideGlass(u, maps, id, from + inside * hi, origin, mapSize, pastFar);

        return exitFace(u, maps, id, from, inside, exit, pastFar, origin, mapSize, normal);
      }

      // Refracts a ray in through the glass and out its far side, returning false when it reflects back. `kept` is the
      // share of light the surfaces let through.
      static bool through(constant U& u, Maps maps, float id, float3 entry, float3 N0, float thickness, float3 incident,
                          uint2 origin, uint2 mapSize, thread float3 &start, thread float3 &direction, thread float &kept)
      {
        float ior = u.params.y;
        if (dot(N0, incident) > 0.0) N0 = -N0;
        float3 inside = refract(incident, N0, 1.0 / ior);
        start = entry;
        direction = incident;
        kept = transmitted(-dot(incident, N0), ior);
        if (dot(inside, inside) > 1e-6 && thickness > 0.0) {
          // Steps along the refracted ray until it passes the far surface, then halves in on the crossing.
          float along = max(dot(inside, incident), 0.2);
          float reach = 2.5 * thickness / along;
          float lo = 0.0, hi = reach;
          for (int k = 1; k <= 16; ++k) {
            float d = reach * float(k) / 16.0;
            if (pastFarSide(u, maps, id, entry + inside * d, origin, mapSize)) {
              hi = d;
              break;
            }
            lo = d;
          }

          for (int k = 0; k < 6; ++k) {
            float mid = 0.5 * (lo + hi);
            if (pastFarSide(u, maps, id, entry + inside * mid, origin, mapSize)) {
              hi = mid;
            } else {
              lo = mid;
            }
          }

          float3 exit = entry + inside * lo;

          // The ray goes out of the glass at the far surface, unless it reflects back inside.
          float3 N1;
          if (!exitFace(u, maps, id, entry, inside, exit, true, origin, mapSize, N1)) return false;
          float3 out = refract(inside, -N1, ior);

          // Past the critical angle, light reflects and leaves by another side.
          for (int bounce = 0; bounce < 3 && dot(out, out) < 1e-6; ++bounce) {
            inside = reflect(inside, N1);
            if (!leaveGlass(u, maps, id, exit, inside, 4.0 * reach, origin, mapSize, exit, N1)) return false;
            out = refract(inside, -N1, ior);
          }

          if (dot(out, out) < 1e-6) return false;
          start = exit;
          direction = normalize(out);
          kept *= transmitted(dot(direction, N1), ior);
        }
        return true;
      }

      // Finds the first other glass a ray hits within reach, where it enters, the normal there, and how thick the glass
      // is.
      static bool meetsGlass(constant U& u, Maps maps, float id, float3 from, float3 direction, float reach, uint2 origin, uint2 mapSize,
                             thread float &other, thread float3 &entry, thread float3 &normal, thread float &thickness)
      {
        // These are even steps across the glass, a quarter of the trace reach.
        float span = reach * 0.375;
        float before = 0.0;
        float frontOf = 0.0;
        for (int k = 1; k <= 64; ++k) {
          float d = span * float(k) / 64.0;
          float3 q = from + direction * d;
          bool onMap = true;
          uint2 t = mapTexel(q, u.glassMatrix, origin, mapSize, onMap);
          if (!onMap) {
            frontOf = 0.0;
            before = d;
            continue;
          }

          // Finds another glass in either layer over the texels around q, so a ray never slips past its outline.
          float qd = lightDistance(q, u.light);
          float4 cq = u.glassMatrix * float4(q, 1.0);
          int2 base = int2(floor((cq.xy / max(cq.w, 1e-6) * 0.5 + 0.5) * float2(mapSize) - 0.5));

          // A block holding no glass, or only this one, has nothing for the texels below it to find.
          uint2 block = (origin + uint2(clamp(base, int2(0), int2(mapSize) - 1))) / \#(rangeBlock);
          float2 range = maps.ranges[block.y * \#(rangeWidth) + block.x];
          if (range.y < 0.5 || (range.x == range.y && abs(range.x - id) < 0.5)) {
            frontOf = 0.0;
            before = d;
            continue;
          }

          float ahead = 0.0;
          for (int l = 0; l < 8; ++l) {
            t = origin + uint2(clamp(base + int2((l >> 1) & 1, l >> 2), int2(0), int2(mapSize) - 1));
            float candidate = (l & 1) == 0 ? maps.nearNormal.read(t).w : maps.behindNearNormal.read(t).w;
            if (candidate < 0.5 || abs(candidate - id) < 0.5) continue;

            float4 near, nearNormal, farNormal;
            float far;
            if (!glassAt(maps, t, candidate, near, nearNormal, far, farNormal)) continue;

            // The ray is inside the glass, or has passed it since the last step when the glass is thin.
            bool inside = qd >= near.w && qd <= far;
            bool crossed = qd > far && abs(frontOf - candidate) < 0.5;
            if (qd < near.w) ahead = candidate;
            if (!inside && !crossed) continue;

            // Bisect to where the ray passes the near side.
            other = candidate;
            float lo = before, hi = d;
            for (int b = 0; b < 7; ++b) {
              float mid = 0.5 * (lo + hi);
              float3 m = from + direction * mid;
              uint2 tm = mapTexel(m, u.glassMatrix, origin, mapSize, onMap);
              float4 mNear, mNearNormal, mFarNormal;
              float mFar;
              if (onMap && glassAt(maps, tm, other, mNear, mNearNormal, mFar, mFarNormal) && lightDistance(m, u.light) >= mNear.w) {
                hi = mid;
              } else {
                lo = mid;
              }
            }

            entry = from + direction * hi;
            uint2 e = mapTexel(entry, u.glassMatrix, origin, mapSize, onMap);
            if (!glassAt(maps, e, other, near, nearNormal, far, farNormal)) glassAt(maps, t, other, near, nearNormal, far, farNormal);
            normal = normalize(nearNormal.xyz);
            thickness = max(far - near.w, 0.0);
            return true;
          }

          frontOf = ahead;
          before = d;
        }
        return false;
      }

      // Finds where a ray from an edge of the light lands, returning false when it crosses different glass than the
      // center ray.
      static bool edgeLands(constant U& u, Maps maps, float id, float path, float3 entry, float3 N0, float thickness, float3 edge,
                            float3 hit, float3 surface, uint2 origin, uint2 mapSize, thread float3 &moved)
      {
        float3 start, direction;
        float kept;
        if (!through(u, maps, id, entry, N0, thickness, edge, origin, mapSize, start, direction, kept)) return false;

        float other, otherThickness;
        float3 otherEntry, otherNormal;
        bool meets = meetsGlass(u, maps, id, start, direction, u.march.x, origin, mapSize, other, otherEntry, otherNormal, otherThickness);
        if (meets != (path > 0.5) || (meets && abs(other - path) > 0.5)) return false;
        if (meets && !through(u, maps, other, otherEntry, otherNormal, otherThickness, direction, origin, mapSize, start, direction, kept)) return false;

        float facing = dot(direction, surface);
        if (facing > -1e-3) return false;
        moved = start + direction * (dot(hit - start, surface) / facing);
        return true;
      }


      // Finds the cube face that a direction from a local light falls in, and the direction in that face's frame, the
      // same way the point shadows do.
      static int pageFace(float3 l)
      {
        float3 a = abs(l);
        if (a.x > a.y && a.x > a.z) return l.x > 0.0 ? 1 : 2;
        if (a.y > a.x && a.y > a.z) return l.y > 0.0 ? 3 : 4;
        return l.z > 0.0 ? 5 : 0;
      }

      static float3 pageFaceLocal(int face, float3 l)
      {
        if (face == 1) return float3(-l.y, l.z, -l.x);
        if (face == 2) return float3(l.y, l.z, l.x);
        if (face == 3) return float3(l.x, l.z, -l.y);
        if (face == 4) return float3(-l.x, l.z, l.y);
        if (face == 5) return float3(l.x, -l.y, -l.z);
        return l;
      }

      // Turns a direction in a face's frame back into the world's.
      static float3 pageFaceWorld(int face, float3 f)
      {
        if (face == 1) return float3(-f.z, -f.x, f.y);
        if (face == 2) return float3(f.z, f.x, f.y);
        if (face == 3) return float3(f.x, -f.z, f.y);
        if (face == 4) return float3(-f.x, f.z, f.y);
        if (face == 5) return float3(f.x, -f.y, -f.z);
        return f;
      }

      static int pageTileOffset(int2 tile, int lod)
      {
        int base = 0, size = 32;
        for (int l = 0; l < lod; l++) { base += size * size; size >>= 1; }
        return base + tile.y * size + tile.x;
      }

      \#(GlassCaustics.sunPageMSL)

      // Finds the nearest opaque surface that the light's shadow pages hold on the ray through q, and how wide a page
      // texel is there. It returns 1 when it finds a surface, 0 when the pages hold nothing on that ray, and -1 when no
      // resident page can say either way. `drawn` is the point the texel was drawn at, through its own center, which lies
      // exactly on the surface even where the light grazes it.
      static int pageSurface(constant U& u, Pages pages, float3 q, thread float3 &surface, thread float &texel, thread float3 &drawn)
      {
        if (u.pages.w < 0.5) return -1;

        if (u.light.w > 0.5) {
          // A shivering light's pages are held where they were drawn, so the surface lies on a ray from there.
          float3 eye = u.light.xyz - pages.data.read(uint2(4, int(u.pages.x) * 6)).xyz;
          float3 l = q - eye;
          if (max(max(abs(l.x), abs(l.y)), abs(l.z)) < 1e-6) return -1;
          int face = pageFace(l);
          float3 f = pageFaceLocal(face, l);
          float z = max(abs(f.z), 1e-6);
          float2 uv = clamp(f.xy / z * 0.5 + 0.5, 0.0, 0.999999);
          int tilemap = int(u.pages.x) * 6 + face;
          float2 nearFar = pages.data.read(uint2(5, tilemap)).xy;
          pages.lookAt(tilemap, uv);

          // When a page is still streaming in, this falls back to a coarser level, just as the point shadows do.
          for (int lod = min(int(u.pages.y), 5); lod <= 5; ++lod) {
            int side = 32 >> lod;
            float2 tileFloat = uv * float(side);
            int2 tile = min(int2(tileFloat), int2(side - 1));
            pages.look(tilemap, pageTileOffset(tile, lod));
            float4 slot = pages.table.read(uint2(pageTileOffset(tile, lod), tilemap));
            if (slot.z < 0.5) continue;

            float2 frac = tileFloat - float2(tile);
            uint v = pages.atlas.read(uint2(uint(slot.y) * 256u + uint(frac.x * 256.0), uint(frac.y * 256.0)), uint(slot.x)).r;
            if (v == 0xFFFFFFFFu) return 0;

            float depth = as_type<float>(v);
            float linear = nearFar.x * nearFar.y / (nearFar.y - depth * (nearFar.y - nearFar.x));
            surface = eye + l * (linear / z);
            texel = 2.0 * linear / float(side) / 256.0;
            float2 middle = (float2(tile) + (floor(frac * 256.0) + 0.5) / 256.0) / float(side) * 2.0 - 1.0;
            drawn = eye + pageFaceWorld(face, float3(middle, -1.0) * linear);
            return 1;
          }
          return -1;
        }

        return sunPageSurface(u, pages, q, surface, texel, drawn);
      }

      // Estimates the surface's normal from the pages around p. On each axis it uses the side that doesn't step over an
      // edge, and it turns the normal to face the light. `center` is a point on that surface.
      static float3 pageNormal(constant U& u, Pages pages, float3 p, thread float3 &center)
      {
        float3 toLight = u.light.w > 0.5 ? normalize(u.light.xyz - p) : normalize(u.light.xyz);
        float3 along;
        float texel;
        center = p;
        if (pageSurface(u, pages, p, along, texel, center) != 1) return toLight;

        float3 ax, ay;
        across(toLight, ax, ay);
        float step = 3.0 * texel;
        float3 tangents[2];
        for (int a = 0; a < 2; ++a) {
          float3 side = a == 0 ? ax : ay;
          float3 plus, minus;
          float unused;
          bool hasPlus = pageSurface(u, pages, center + side * step, along, unused, plus) == 1;
          bool hasMinus = pageSurface(u, pages, center - side * step, along, unused, minus) == 1;
          if (!hasPlus && !hasMinus) return toLight;

          float jumpPlus = hasPlus ? abs(dot(plus - center, toLight)) : 1e30;
          float jumpMinus = hasMinus ? abs(dot(minus - center, toLight)) : 1e30;
          tangents[a] = jumpPlus <= jumpMinus ? plus - center : center - minus;
        }

        float3 n = cross(tangents[0], tangents[1]);
        if (length_squared(n) < 1e-20) return toLight;
        n = normalize(n);
        return dot(n, toLight) < 0.0 ? -n : n;
      }

      // Returns whether a ray that slips past the edge of something in the light runs into its side. The pages only hold
      // the side that faces the light, so the thing is taken to be about as deep as it is wide. `gap` is how far behind
      // that side the ray slips in at p.
      static bool meetsSide(constant U& u, Pages pages, float3 p, float3 direction, float gap)
      {
        float3 surface, drawn;
        float texel;
        if (pageSurface(u, pages, p, surface, texel, drawn) != 1) return false;

        float front = lightDistance(surface, u.light);
        float3 toLight = u.light.w > 0.5 ? normalize(u.light.xyz - p) : normalize(u.light.xyz);
        float3 inward = direction - toLight * dot(direction, toLight);
        if (length_squared(inward) < 1e-8) return false;

        inward = normalize(inward);

        // A ray that comes down past the far edge of a face lies beside the thing rather than under that face.
        float3 center;
        float3 n = pageNormal(u, pages, p + inward * 4.0 * texel, center);
        float3 above = p + n * max(dot(center - p, n), 0.0);
        float3 over;
        float slack = 8.0 * texel;
        if (pageSurface(u, pages, above, over, texel, drawn) != 1) return false;
        if (abs(lightDistance(above, u.light) - lightDistance(over, u.light)) > slack) return false;

        float width = 0.003 * u.march.x;
        for (int i = 0; i < 5; ++i) {
          int found = pageSurface(u, pages, p + inward * width, surface, texel, drawn);
          if (found == 0 || (found == 1 && lightDistance(surface, u.light) > front + 2.0 * width + 0.25 * gap)) break;
          width *= 2.0;
        }
        return gap < width;
      }

      // Lands a ray on a surface that lies in the shadow of something else. The pages only hold what the light reaches
      // first, so inside a shadow they never hold the surface it falls on. That surface usually carries on past the
      // shadow's edge though, so this looks for it beside the shadow and lands the ray where it crosses its plane. `from`
      // is where the ray slipped into the shadow, and t is how far along it q lies.
      static bool landInShadow(constant U& u, Pages pages, float3 start, float3 direction, float3 q, int k, float from,
                               float t, float stride, thread float3 &hit, thread float3 &surfaceNormal)
      {
        float3 toLight = u.light.w > 0.5 ? normalize(u.light.xyz - q) : normalize(u.light.xyz);
        float3 ax, ay;
        across(toLight, ax, ay);
        float own = lightDistance(q, u.light);
        float radius = 0.0;
        for (int ring = 0; ring < 8; ++ring) {
          for (int spoke = 0; spoke < (ring == 0 ? 1 : 4); ++spoke) {
            float turn = 2.399963 * float(k + ring) + 1.5707963 * float(spoke);
            float3 surface, center, drawn;
            float texel;
            if (pageSurface(u, pages, q + (ax * cos(turn) + ay * sin(turn)) * radius, surface, texel, drawn) != 1) continue;
            if (abs(lightDistance(surface, u.light) - own) > 8.0 * (radius + texel) + 4.0 * stride) continue;

            float3 n = pageNormal(u, pages, surface, center);
            float facing = dot(direction, n);
            if (facing > -1e-3) continue;

            float along = dot(center - start, n) / facing;
            if (along < from || along > t) continue;

            // The surface has to carry on all the way to where the ray lands. Anywhere the light gets past its plane, it
            // has ended, like the top of a box does at the box's edge.
            float3 landed = start + direction * along;
            bool ends = false;
            for (int i = 0; i < 8 && !ends; ++i) {
              float3 p = mix(landed, center, float(i) / 8.0);
              int found = pageSurface(u, pages, p, surface, texel, drawn);
              ends = found == 0 || (found == 1 && lightDistance(surface, u.light) - lightDistance(p, u.light) > 6.0 * texel);
            }
            if (ends) continue;

            hit = landed;
            surfaceNormal = n;
            return true;
          }
          radius = ring == 0 ? 0.002 * u.march.x : 1.8 * radius;
        }
        return false;
      }

      // Whether p has left the light's reach for good, so a ray going on from there can't bring any light.
      static bool spent(constant U& u, float3 p, float3 direction)
      {
        float3 out = p - u.light.xyz;
        return u.march.z > 0.0 && length_squared(out) > u.march.z && dot(out, direction) > 0.0;
      }

      // Refracts a ray through the glass and marches it against the light's shadow pages until it passes behind the
      // surface they hold. This lets it land on surfaces the camera can't see as well as those it can.
      static bool land(constant U& u, Maps maps, Pages pages, float id, float3 entry, float3 N0, float thickness, float3 incident,
                       uint2 origin, uint2 mapSize, thread float3 &hit, thread float3 &surfaceNormal, thread float &kept,
                       thread float &path, thread float3 &depth)
      {
        path = 0.0;
        depth = float3(0.0);
        float3 start, direction;
        if (spent(u, entry, incident)) return false;

        // Glass that something else shades passes no light on.
        float3 surface, drawn;
        float texel;
        if (pageSurface(u, pages, entry, surface, texel, drawn) == 1
            && lightDistance(entry, u.light) - lightDistance(surface, u.light) > 8.0 * texel) return false;
        if (!through(u, maps, id, entry, N0, thickness, incident, origin, mapSize, start, direction, kept)) return false;

        // Light leaving the glass may hit another glass behind it, which bends and tints it again.
        float other, otherThickness;
        float3 otherEntry, otherNormal;
        if (meetsGlass(u, maps, id, start, direction, u.march.x, origin, mapSize, other, otherEntry, otherNormal, otherThickness)) {
          float otherKept;
          if (!through(u, maps, other, otherEntry, otherNormal, otherThickness, direction, origin, mapSize, start, direction, otherKept)) return false;
          kept *= otherKept;
          path = other;

          // The tint comes from whichever layer holds that glass where the light goes in.
          bool onMap = true;
          uint2 e = mapTexel(otherEntry, u.glassMatrix, origin, mapSize, onMap);
          depth = abs(maps.nearNormal.read(e).w - other) < 0.5 ? maps.transmit.read(e).rgb : maps.transmitBehind.read(e).rgb;
        }

        // A ray lands when it crosses a surface from in front of it. The shadow pages are only resident where the camera
        // needs them, so a stretch with no page says nothing either way. The ray keeps whatever it knew before it, rather
        // than being dropped as though it had gone into shadow. The bent light may also cross the shadow of something that
        // stands beside its path, and it keeps going through that until it lands or comes out again.
        int steps = int(u.march.y);
        float reach = u.march.x;
        float before = 0.0;
        float shadowed = -1.0;
        bool unknown = false;
        for (int k = 1; k <= steps; ++k) {
          float t = reach * float(k * k) / float(steps * steps);
          float3 q = start + direction * t;
          if (spent(u, start + direction * before, direction)) return false;

          int found = pageSurface(u, pages, q, surface, texel, drawn);
          if (found < 0) {
            unknown = true;
            continue;
          }
          if (found == 0) {
            unknown = false;
            shadowed = -1.0;
            before = t;
            continue;
          }

          float gap = lightDistance(q, u.light) - lightDistance(surface, u.light);
          float bias = 2.0 * texel;
          if (gap <= bias) {
            unknown = false;
            shadowed = -1.0;
            before = t;
            continue;
          }

          if (shadowed >= 0.0) {
            float stride = reach * float(2 * k - 1) / float(steps * steps);
            if (landInShadow(u, pages, start, direction, q, k, shadowed, t, stride, hit, surfaceNormal)) return true;
            continue;
          }

          // When some of the stretch since the last known step had no resident page, halving it can't tell where the
          // ray crossed. The ray lands where it meets the surface that the pages hold in front of it instead.
          float3 center;
          if (unknown) {
            if (gap > max(2.0 * (t - before), 8.0 * texel)) {
              if (meetsSide(u, pages, q, direction, gap)) return false;

              shadowed = before;
              float stride = t - before;
              if (landInShadow(u, pages, start, direction, q, k, shadowed, t, stride, hit, surfaceNormal)) return true;
              continue;
            }

            float3 n = pageNormal(u, pages, surface, center);
            float facing = dot(direction, n);
            if (facing > -1e-3) return false;

            hit = start + direction * clamp(dot(center - start, n) / facing, before, t);
            surfaceNormal = n;
            return true;
          }

          float lo = before, hi = t;
          float crossed = gap;
          float crossedTexel = texel;
          for (int b = 0; b < 6; ++b) {
            float mid = 0.5 * (lo + hi);
            float3 m = start + direction * mid;
            float3 ms;
            float mt;
            int known = pageSurface(u, pages, m, ms, mt, drawn);
            float behind = known == 1 ? lightDistance(m, u.light) - lightDistance(ms, u.light) : 0.0;
            if (known == 1 && behind > 2.0 * mt) {
              hi = mid;
              crossed = behind;
              crossedTexel = mt;
            } else {
              lo = mid;
            }
          }

          // Where a ray lands, it passes behind the surface little by little. A ray that is far behind it from one point
          // to the next hasn't landed on it. It has gone past its edge, into its shadow.
          if (crossed > 8.0 * crossedTexel + 0.1 * gap) {
            if (meetsSide(u, pages, start + direction * hi, direction, crossed)) return false;

            shadowed = lo;
            float stride = reach * float(2 * k - 1) / float(steps * steps);
            if (landInShadow(u, pages, start, direction, q, k, shadowed, t, stride, hit, surfaceNormal)) return true;
            continue;
          }

          // The ray lands where it meets the surface itself, rather than where it was first found behind it.
          surfaceNormal = pageNormal(u, pages, start + direction * hi, center);
          float facing = dot(direction, surfaceNormal);
          hit = start + direction * (facing < -1e-3 ? clamp(dot(center - start, surfaceNormal) / facing, before, t) : hi);
          return true;
        }
        return false;
      }

      kernel void compute_main(constant U& u [[buffer(0)]],
                               device Bundle* bundles [[buffer(1)]],
                               const device float2* ranges [[buffer(2)]],
                               device atomic_uint* readTiles [[buffer(3)]],
                               device atomic_uint* readCells [[buffer(4)]],
                               texture2d<float> nearMap [[texture(0)]],
                               texture2d<float> nearNormal [[texture(1)]],
                               texture2d<float> farMap [[texture(2)]],
                               texture2d<float> farNormal [[texture(3)]],
                               texture2d<float> transmitMap [[texture(4)]],
                               texture2d<float> behindNear [[texture(5)]],
                               texture2d<float> behindNearNormal [[texture(6)]],
                               texture2d<float> behindFar [[texture(7)]],
                               texture2d<float> behindFarNormal [[texture(8)]],
                               texture2d<float> transmitBehind [[texture(9)]],
                               texture2d<float> shadowData [[texture(10)]],
                               texture2d<float> pageTable [[texture(11)]],
                               texture2d<float> ocean0 [[texture(12)]],
                               texture2d<float> ocean1 [[texture(13)]],
                               texture2d<float> ocean2 [[texture(14)]],
                               texture2d_array<uint, access::read> shadowAtlas [[texture(15)]],
                               uint id [[thread_position_in_grid]])
      {
        uint grid = uint(u.params.x);
        if (id >= grid * grid) return;
        Bundle bundle;
        bundle.hit = float4(0.0);
        bundle.power = float4(0.0);
        bundle.normal = float4(0.0);
        bundle.acrossX = float4(0.0);
        bundle.acrossY = float4(0.0);

        // The grid shifts by a fresh fraction of a cell on each sample and the tile sums the samples, so the caustics
        // come from far more rays than one grid holds.
        float2 shift = fract(0.5 + u.params.z * float2(0.7548776662, 0.5698402910));
        uint2 cell = uint2(id % grid, id / grid);
        float2 uv = (float2(cell) + shift) / float(grid);
        uint2 origin = uint2(u.tile.xy);
        uint2 mapSize = uint2(u.tile.zw);
        uint2 texel = origin + min(uint2(uv * float2(mapSize)), mapSize - 1);
        float4 n0 = nearNormal.read(texel);

        // A thin, flat, clear pane passes its light straight on, which the shading does with the light's own soft
        // shadow. Its alpha counts its surfaces, as the glass maps describe.
        float surfaces = transmitMap.read(texel).a;
        if (n0.w < 0.5 || (surfaces > 0.5 && surfaces < 8.5)) {
          bundles[id] = bundle;
          return;
        }

        float4 near = nearMap.read(texel);
        float3 entry = near.xyz;
        float3 N0 = normalize(n0.xyz);
        float thickness = farMap.read(texel).r - near.w;
        if (thickness <= 1e-4 * max(abs(near.w), 1.0)) thickness = 0.0;
        Maps maps = { nearMap, nearNormal, farMap, farNormal, behindNear, behindNearNormal, behindFar, behindFarNormal,
                      transmitMap, transmitBehind, ranges };
        Pages pages = { shadowAtlas, shadowData, pageTable, readTiles, readCells };
        float glass = n0.w;

        // The light's center, and how far its width and height reach across the glass. For the sun it is a square as
        // big as the disc.
        float3 forward = normalize(float3(u.glassMatrix[0][3], u.glassMatrix[1][3], u.glassMatrix[2][3]));
        float distance = u.light.w > 0.5 ? length(entry - u.light.xyz) : 1.0;
        float3 halfX, halfY;
        float3 ax, ay;
        if (u.light.w > 0.5) {
          float tube = length(u.shapeX.xyz);
          across(tube > 0.0 ? normalize(cross(forward, u.shapeX.xyz / tube)) : forward, ax, ay);
          if (tube > 0.0) {
            halfX = u.shapeX.xyz;
            halfY = length(u.shapeY.xyz) > 0.0 ? u.shapeY.xyz : normalize(cross(forward, halfX)) * u.shapeX.w;
          } else {
            halfX = ax * u.shapeX.w * 0.886;
            halfY = ay * u.shapeX.w * 0.886;
          }
        } else {
          across(normalize(u.light.xyz), ax, ay);
          halfX = ax * u.params.w * 0.886;
          halfY = ay * u.params.w * 0.886;
        }

        // Each sample starts from its own point on the light, and only softens over its own share of the light's area.
        float3 onLight = halfX * u.lightSample.x + halfY * u.lightSample.y;
        halfX *= u.lightSample.z;
        halfY *= u.lightSample.z;
        float3 lamp = u.light.xyz + onLight;
        float3 sunAxis = normalize(normalize(u.light.xyz) + onLight);

        float3 incident = u.light.w > 0.5 ? normalize(entry - lamp) : -sunAxis;
        float3 hit;
        float3 surface;
        float kept = 1.0;
        float path = 0.0;
        float3 depth = float3(0.0);
        if (!land(u, maps, pages, glass, entry, N0, thickness, incident, origin, mapSize, hit, surface, kept, path, depth)) {
          bundles[id] = bundle;
          return;
        }

        // Find where the ray lands from both edges of the light, which is how far the caustic softens.
        for (int axis = 0; axis < 2; ++axis) {
          float3 offset = axis == 0 ? halfX : halfY;
          if (length(offset) < 0.002 * distance) continue;

          // The softening shrinks until both edges of the light pass through the same glass.
          float scale = 1.0;
          float4 sweep = float4(0.0, 0.0, 0.0, 1.0);
          for (; scale > 0.2; scale *= 0.5) {
            float3 edgeShift = offset * scale;
            float3 one = u.light.w > 0.5 ? normalize(entry - lamp - edgeShift) : -normalize(sunAxis + edgeShift);
            float3 two = u.light.w > 0.5 ? normalize(entry - lamp + edgeShift) : -normalize(sunAxis - edgeShift);
            float3 movedOne, movedTwo;
            if (!edgeLands(u, maps, glass, path, entry, N0, thickness, one, hit, surface, origin, mapSize, movedOne)) continue;
            if (!edgeLands(u, maps, glass, path, entry, N0, thickness, two, hit, surface, origin, mapSize, movedTwo)) continue;

            sweep = float4(movedOne - movedTwo, 1.0);
            break;
          }

          // A ray at a shadow's edge still softens a little, so no triangle ends up too sharp.
          if (scale < 0.2) {
            float3 edge = u.light.w > 0.5 ? normalize(entry - lamp - offset * scale) : -normalize(sunAxis + offset * scale);
            float3 start, direction;
            float edgeKept;
            if (through(u, maps, glass, entry, N0, thickness, edge, origin, mapSize, start, direction, edgeKept)) {
              float facing = dot(direction, surface);
              if (facing < -1e-3) sweep = float4(2.0 * (start + direction * (dot(hit - start, surface) / facing) - hit), 1.0);
            }
          }

          // The edges only set the softening. The light they lose to other glass arrives through the rays around them.
          if (axis == 0) {
            bundle.acrossX = sweep;
          } else {
            bundle.acrossY = sweep;
          }
        }

        float3 row0 = float3(u.glassMatrix[0][0], u.glassMatrix[1][0], u.glassMatrix[2][0]);
        float3 row1 = float3(u.glassMatrix[0][1], u.glassMatrix[1][1], u.glassMatrix[2][1]);
        float cell2 = 2.0 / float(grid);

        // The light a grid cell carries through all the glass it crossed. This is its solid angle, or its cross section
        // for the sun.
        float carried = (cell2 / length(row0)) * (cell2 / length(row1));
        float3 emitted = float3(1.0);
        if (u.light.w > 0.5) {
          float facing = max(dot(incident, forward), 0.1);
          carried *= facing * facing * facing;

          // The light's usdlux shaping toward this ray, with the same falloff and cone the lighting pass shades with.
          float cosOff = clamp(dot(u.axisFocus.xyz, incident), -1.0, 1.0);
          float3 shaping = float3(1.0);
          if (u.axisFocus.w > 0.0) shaping = mix(u.tintCutoff.rgb, float3(1.0), pow(abs(cosOff), u.axisFocus.w));
          if (u.tintCutoff.w < 3.14159) {
            float off = acos(cosOff);
            shaping *= off > u.tintCutoff.w ? 0.0
                     : u.edge.x < u.tintCutoff.w ? 1.0 - smoothstep(u.edge.x, u.tintCutoff.w, off) : 1.0;
          }

          // A rect or disc emits from its front face only, falling off with the cosine like any flat emitter.
          if (u.edge.y > 0.5) shaping *= max(cosOff, 0.0);
          emitted = shaping;
        }
        float3 tint = exp(-(transmitMap.read(texel).rgb + depth));

        // The glass bends the water's caustics, since the light came through the water first.
        WaterOcean ocean = { ocean0, ocean1, ocean2, u.waterOcean };
        float water = waterAbove(u, ocean, entry, incident);
        bundle.hit = float4(hit, 1.0);
        bundle.power = float4(tint * emitted * carried * kept * water, 0.0);
        bundle.normal = float4(surface, 0.0);
        bundles[id] = bundle;
      }
      """#

    /// Runs one thread per texel of a caustic tile and scales it by the keep in z. A keep of 0 clears it.
    fileprivate static let fadeMSL = #"""
      #include <metal_stdlib>
      using namespace metal;
      struct U { float4 params; };

      kernel void compute_main(constant U& u [[buffer(0)]],
                               texture2d<float, access::read_write> caustic [[texture(0)]],
                               texture2d<float, access::read_write> depth [[texture(1)]],
                               uint2 gid [[thread_position_in_grid]])
      {
        const uint side = \#(Akari.RenderGraph.GlassAtlas.tile);
        if (gid.x >= side || gid.y >= side) return;
        uint2 t = uint2(u.params.xy) + gid;
        float keep = u.params.z;
        caustic.write(keep > 0.0 ? caustic.read(t) * keep : float4(0.0), t);
        depth.write(keep > 0.0 ? depth.read(t) * keep : float4(0.0), t);
      }
      """#

    /// Runs one thread per block of the atlas, finding the lowest and highest glass id over its texels and the next one
    /// over in either glass layer, with 0 for none.
    fileprivate static let rangesMSL = #"""
      #include <metal_stdlib>
      using namespace metal;

      kernel void compute_main(device float2* ranges [[buffer(1)]],
                               texture2d<float> nearNormal [[texture(0)]],
                               texture2d<float> behindNearNormal [[texture(1)]],
                               uint id [[thread_position_in_grid]])
      {
        const uint block = \#(rangeBlock);
        const uint width = \#(rangeWidth);
        if (id >= width * \#(rangeHeight)) return;

        uint2 start = uint2(id % width, id / width) * block;
        uint2 last = uint2(nearNormal.get_width(), nearNormal.get_height()) - 1;
        float lo = 0.0;
        float hi = 0.0;
        bool any = false;
        for (uint y = 0; y <= block; ++y) {
          for (uint x = 0; x <= block; ++x) {
            uint2 t = min(start + uint2(x, y), last);
            float ids[2] = { nearNormal.read(t).w, behindNearNormal.read(t).w };
            for (int l = 0; l < 2; ++l) {
              if (!(ids[l] >= 0.5)) continue;
              lo = any ? min(lo, ids[l]) : ids[l];
              hi = any ? max(hi, ids[l]) : ids[l];
              any = true;
            }
          }
        }
        ranges[id] = float2(lo, hi);
      }
      """#

    /// Draws each grid cell's two triangles between the points where its corners landed, into the light's tile of the
    /// caustic atlas through the caustic matrix. Rays that gather together shrink the triangles and make them brighter.
    /// Each texel keeps how much of it the triangles cover and how far they are from the light.
    fileprivate static let meshMSL = #"""
      #include <metal_stdlib>
      using namespace metal;

      struct VertIn
      {
        float4 a_position [[attribute(0)]];
        float4 a_color    [[attribute(1)]];
        float2 a_texcoord [[attribute(2)]];
        float3 a_normal   [[attribute(3)]];
      };

      struct U
      {
        float4 light;
        float4 params;
        float4 strength;
        float4 weight;
      };

      struct Bundle
      {
        float4 hit;
        float4 power;
        float4 normal;
        float4 acrossX;
        float4 acrossY;
      };

      // The cell's corners b, c and d relative to a in the plane of the surface through a, along with each triangle's
      // sweeps and light. Everything is in world space.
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
        float3 normal [[flat]];
        float3 irradiance0 [[flat]];
        float3 irradiance1 [[flat]];
        float2 q;
        float slack [[flat]];
      };

      struct Out
      {
        float4 caustic [[color(0)]];
        float depth [[color(1)]];
      };

      constant float2 bounds[6] = { float2(0.0, 0.0), float2(1.0, 0.0), float2(1.0, 1.0),
                                    float2(0.0, 0.0), float2(1.0, 1.0), float2(0.0, 1.0) };

      static float cross2(float2 a, float2 b) { return a.x * b.y - a.y * b.x; }

      static float lightDistance(float3 p, float4 light)
      {
        return light.w > 0.5 ? length(p - light.xyz) : -dot(p, normalize(light.xyz));
      }

      // Corners on differently facing surfaces, or spread far apart, straddle a gap rather than lying on one surface.
      static bool onOneSurface(Bundle a, Bundle b, Bundle c, float reach)
      {
        if (min(a.hit.w, min(b.hit.w, c.hit.w)) < 0.5) return false;
        if (min(dot(a.normal.xyz, b.normal.xyz), min(dot(a.normal.xyz, c.normal.xyz), dot(b.normal.xyz, c.normal.xyz))) < 0.8) return false;
        return max(distance(a.hit.xyz, b.hit.xyz), max(distance(a.hit.xyz, c.hit.xyz), distance(b.hit.xyz, c.hit.xyz))) <= reach;
      }

      // Only sweep when every corner was traced, so the triangle moves as one.
      static float3 sweepOf(float4 a, float4 b, float4 c)
      {
        return min(a.w, min(b.w, c.w)) > 0.5 ? (a.xyz + b.xyz + c.xyz) / 3.0 : float3(0.0);
      }

      static VertOut cellVertex(VertIn in, constant U& u, const device Bundle* bundles, float4x4 toTile)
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
        float reach = u.params.z;
        bool first = onOneSurface(a, b, c, reach);
        bool second = onOneSurface(a, c, d, reach);
        if (!first && !second) return out;

        // Everything is in world space, in the plane of the surface the corners landed on.
        float3 A = a.hit.xyz;
        float3 normal = normalize((first ? b.normal.xyz : float3(0.0)) + (second ? d.normal.xyz : float3(0.0)) + a.normal.xyz + c.normal.xyz);
        float3 helper = abs(normal.y) < 0.99 ? float3(0.0, 1.0, 0.0) : float3(1.0, 0.0, 0.0);
        float3 px = normalize(cross(helper, normal));
        float3 py = cross(normal, px);
        float2 b2 = float2(dot(b.hit.xyz - A, px), dot(b.hit.xyz - A, py));
        float2 c2 = float2(dot(c.hit.xyz - A, px), dot(c.hit.xyz - A, py));
        float2 d2 = float2(dot(d.hit.xyz - A, px), dot(d.hit.xyz - A, py));

        float3 sx0 = first ? sweepOf(a.acrossX, b.acrossX, c.acrossX) : float3(0.0);
        float3 sy0 = first ? sweepOf(a.acrossY, b.acrossY, c.acrossY) : float3(0.0);
        float3 sx1 = second ? sweepOf(a.acrossX, c.acrossX, d.acrossX) : float3(0.0);
        float3 sy1 = second ? sweepOf(a.acrossY, c.acrossY, d.acrossY) : float3(0.0);
        float4 sweep0 = float4(dot(sx0, px), dot(sx0, py), dot(sy0, px), dot(sy0, py));
        float4 sweep1 = float4(dot(sx1, px), dot(sx1, py), dot(sy1, px), dot(sy1, py));

        // How wide one texel of the tile is at a. The quad is made one texel wider so that no edge gets cut off.
        float4 centre = toTile * float4(A, 1.0);
        if (centre.w <= 1e-6) return out;
        float3 row0 = float3(toTile[0][0], toTile[1][0], toTile[2][0]);
        float texel = 2.0 / u.params.x * centre.w / max(length(row0), 1e-12);

        // One quad that covers both triangles at every point of their sweep.
        float2 spread = 0.5 * max(abs(sweep0.xy) + abs(sweep0.zw), abs(sweep1.xy) + abs(sweep1.zw)) + texel;
        float2 lo = float2(0.0), hi = float2(0.0);
        if (first) { lo = min(lo, min(b2, c2)); hi = max(hi, max(b2, c2)); }
        if (second) { lo = min(lo, min(c2, d2)); hi = max(hi, max(c2, d2)); }
        float2 corner = mix(lo - spread, hi + spread, bounds[slot]);
        float4 clip = toTile * float4(A + px * corner.x + py * corner.y, 1.0);
        if (clip.w <= 1e-6) return out;

        // Half a cell's light is spread over each triangle's area, with a small floor for collapsed triangles.
        float minimum = 0.02 * texel * texel;
        // The matrix only spans the depth of the glass, so the depth is flattened. Otherwise light that lands past the
        // glass, like the sun's on a wall behind it, would be clipped away.
        out.position = float4(clip.xy, 0.5 * clip.w, clip.w);
        out.a = A;
        out.b = b2;
        out.c = c2;
        out.d = d2;
        out.sweep0 = sweep0;
        out.sweep1 = sweep1;
        out.planeX = px;
        out.planeY = py;
        out.normal = normal;
        out.irradiance0 = first ? (a.power.rgb + b.power.rgb + c.power.rgb) / 6.0 / max(0.5 * abs(cross2(b2, c2)), minimum) : float3(0.0);
        out.irradiance1 = second ? (a.power.rgb + c.power.rgb + d.power.rgb) / 6.0 / max(0.5 * abs(cross2(c2, d2)), minimum) : float3(0.0);
        out.q = corner;
        out.slack = 2.0 * texel;
        return out;
      }

      vertex VertOut vert_main(VertIn in [[stage_in]],
                               constant float4x4* viewsXf [[buffer(1)]],
                               constant U& u [[buffer(2)]],
                               const device Bundle* bundles [[buffer(5)]])
      {
        return cellVertex(in, u, bundles, viewsXf[0]);
      }

      vertex VertOut vert_amplified_main(VertIn in [[stage_in]],
                                         constant float4x4* viewsXf [[buffer(1)]],
                                         constant U& u [[buffer(2)]],
                                         const device Bundle* bundles [[buffer(5)]],
                                         ushort ampId [[amplification_id]])
      {
        return cellVertex(in, u, bundles, viewsXf[ampId]);
      }

      // Narrows a segment's span to the part on the kept side of one line.
      static void keep(thread float& t0, thread float& t1, float a, float b)
      {
        if (abs(b) < 1e-12) { if (a < 0.0) t1 = -1e30; }
        else if (b > 0.0) t0 = max(t0, -a / b);
        else t1 = min(t1, -a / b);
      }

      // Returns the share of the light's square inside all three lines, summed along its boundary so nothing that
      // leaves is missed.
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

      // Returns the share of the light whose sweeping triangle covers p, as the light's width and height move it.
      static float coverage(float2 p, float2 e1, float2 e2, float4 sweep)
      {
        float det = cross2(e1, e2);
        if (abs(det) < 1e-12) return 0.0;
        float2x2 inverse = float2x2(float2(e2.y, -e1.y), float2(-e2.x, e1.x)) / det;
        float2 at = inverse * p;
        float2 alongX = -(inverse * sweep.xy);
        float2 alongY = -(inverse * sweep.zw);

        // Only pixels on a caustic's soft border need the exact share.
        float3 edge = float3(at.x, at.y, 1.0 - at.x - at.y);
        float2 gx = float2(alongX.x, alongY.x);
        float2 gy = float2(alongX.y, alongY.y);
        float2 gz = -float2(alongX.x + alongX.y, alongY.x + alongY.y);
        float3 reach = 0.5 * float3(abs(gx.x) + abs(gx.y), abs(gy.x) + abs(gy.y), abs(gz.x) + abs(gz.y));
        if (any(edge + reach < 0.0)) return 0.0;
        if (all(edge - reach >= 0.0)) return 1.0;

        return squareInside(edge, gx, gy, gz);
      }


      // Returns whether the swept triangle can reach p at all, widened a little on the surface.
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

      // Finds the cell's light where the texel's ray meets the cell's plane. This needs no gbuffer, because the tile is
      // drawn from the light's own view.
      fragment Out frag_main(VertOut in [[stage_in]],
                             constant U& u [[buffer(2)]])
      {
        bool may0 = any(in.irradiance0 > 0.0) && reaches(in.q, in.b, in.c, in.sweep0, in.slack);
        bool may1 = any(in.irradiance1 > 0.0) && reaches(in.q, in.c, in.d, in.sweep1, in.slack);
        if (!may0 && !may1) discard_fragment();

        float cover0 = may0 ? coverage(in.q, in.b, in.c, in.sweep0) : 0.0;
        float cover1 = may1 ? coverage(in.q, in.c, in.d, in.sweep1) : 0.0;
        float3 irradiance = in.irradiance0 * cover0 + in.irradiance1 * cover1;
        float cover = saturate(cover0 + cover1);
        if (cover <= 0.0) discard_fragment();

        float3 x = in.a + in.planeX * in.q.x + in.planeY * in.q.y;
        float3 toLight = u.light.w > 0.5 ? u.light.xyz - x : normalize(u.light.xyz);
        float3 light;
        if (u.strength.w > 0.0) {
          // A local light's caustics add up with every other light's as irradiance, faded the way the lighting pass
          // fades its light.
          float reach = length_squared(toLight) / u.strength.w;
          float window = saturate(1.0 - reach * reach);
          light = irradiance * u.strength.rgb * window * window;
        } else {
          // The sun's caustics are stored as a share of the light it would bring without the glass.
          light = irradiance / max(dot(in.normal, normalize(toLight)), 0.05);
        }

        // The tile sums its samples with weights that add up to one. It also keeps how far from the light they landed,
        // so the shading only uses them at that distance.
        float weight = u.weight.x;
        Out out;
        out.caustic = float4(min(light, float3(u.params.y)) * weight, cover * weight);
        out.depth = cover * weight * lightDistance(x, u.light);
        return out;
      }
      """#
  }

  /// A graph buffer's texture by reference, used only outside the graph's own run.
  func texture(_ ref: Akari.RenderGraph.TextureRef) -> GLuint
  {
    runtime.texture(ref.buffer, named: ref.texture)
  }

  /// The water plane as the caustic trace reads it.
  var glassWater: GlassCaustics.Water
  {
    guard let water else { return GlassCaustics.Water() }
    return GlassCaustics.Water(plane: SIMD4(water.level,
                                            stageMetersPerUnit,
                                            water.ior,
                                            1),
                               bounds: SIMD4(water.lo.x,
                                             water.lo.y,
                                             water.hi.x,
                                             water.hi.y),
                               waves: SIMD4(Float(transparency.waterTime.truncatingRemainder(dividingBy: 3600)),
                                            stageIsZUp ? 1 : 0,
                                            causticLightSample == nil ? 0 : 1,
                                            water.fetch * stageMetersPerUnit),
                               ocean: oceanState,
                               turn: SIMD4(water.turn.x,
                                           water.turn.y,
                                           0,
                                           0),
                               tiles: ocean.tiles)
  }

  /// What one glass light's tile of the caustic atlas holds.
  struct CausticTile
  {
    /// A key for everything its rays were traced from: the glass and its maps, the light, how many samples it sums and
    /// which ones.
    var key: UInt64 = 0
    /// The key of the file a finished tile is kept in, or 0 when the store can't keep it.
    var storeKey: UInt64 = 0
    /// The revision of the shadow pages its rays looked at, and the revision of the pages the shadow store restored.
    var pages: UInt64 = 0
    var restored: UInt64 = 0
    /// The level its light's pages start at. Rays look at other pages once it changes.
    var lod: Float = 0
    /// The count of the frames that drew any of its light's pages, the frames since it last changed, and the frames it
    /// has kept changing for.
    var drawn: UInt64 = 0
    var sinceDrawn = 0
    var drawing = 0
    /// The samples it holds, each weighted by one over `target`, and how many samples it sums when it is finished.
    var count: Float = 0
    var target: Float = 1
    /// The samples traced since it was cleared. This picks each sample's point on the light and its shift of the ray
    /// grid.
    var steps: UInt64 = 0
    /// The samples still to trace over a finished tile after its shadow pages changed. Each one replaces a share of the
    /// old samples, so the tile keeps its full brightness and settles on the new pages without flickering.
    var refresh = 0
    /// The frames it has stayed finished, so a tile that is still changing never goes to disk.
    var settled = 0
    /// The frames in a row that drew none of the shadow pages its rays looked at. While the atlas still owes the light
    /// pages, it draws some of them every frame.
    var quiet = 0
    /// The frames a refresh it owes has waited on those pages.
    var held = 0
    /// Whether a refresh is under way. Once it has started, it traces all of its samples, however often the pages
    /// change on the way.
    var refreshing = false
    /// Whether it already went ahead with a refresh before its pages went quiet, since the camera last moved.
    var forced = false
    /// Whether it came finished from the store, in which case its caustics landed on the pages an earlier run drew for
    /// the same scene.
    var fromStore = false

    var whole: Bool
    {
      count >= target - 1e-3
    }
  }

  /// The caustic tiles that one frame clears, fades, traces and adds to.
  struct CausticWork
  {
    struct Trace
    {
      var tile: Int
      var sample: (point: SIMD2<Float>, spread: Float)?
      var jitter: UInt64
      var weight: Float
    }

    var fades: [(tile: Int, keep: Float)] = []
    /// The tiles whose shadow pages start over as all looked at or not.
    var reads: [(tile: Int, read: Bool)] = []
    var traces: [Trace] = []
    var pages = GlassCaustics.Pages()
    var caustic: (color: GLuint, depth: GLuint) = (0, 0)
  }

  /// The shadow pages this frame's caustics land on, which are the same pages the lighting pass reads its shadows from.
  var causticPages: GlassCaustics.Pages
  {
    var pages = GlassCaustics.Pages()
    pages.atlas = shadowAtlas.atlas
    pages.data = shadowAtlas.data
    pages.table = shadowAtlas.pageTable
    pages.read = shadowAtlas.buffers[.readTiles]
    pages.cells = shadowAtlas.buffers[.readCells]
    pages.enabled = shadows.ready
    pages.sun = shadowAtlas.sun
    pages.sunLevels = shadows.sunLevels
    return pages
  }

  /// A key for the glass that every light's caustics pass through. It is built the same way the glass store keys its
  /// maps, so it stays the same across launches.
  private func glassCausticContent() -> UInt64
  {
    var content: [UInt64] = [
      CausticStore.version,
      UInt64(Akari.RenderGraph.GlassAtlas.tile),
      UInt64(GlassCaustics.grid),
      UInt64(Self.transparencyIOR.bitPattern),
    ]
    let deformer = geometry.deformer
    for (index, bounds) in deformer.glassBounds.enumerated()
    {
      for lane in 0 ..< 3
      {
        content.append(UInt64(bounds.min[lane].bitPattern))
        content.append(UInt64(bounds.max[lane].bitPattern))
      }
      if index < deformer.glassTints.count
      {
        for lane in 0 ..< 4
        {
          content.append(UInt64(deformer.glassTints[index][lane].bitPattern))
        }
      }
      if index < deformer.glassRevisions.count { content.append(deformer.glassRevisions[index]) }
    }
    return Akari.ShadowAtlas.stableKey(content)
  }

  /// A key for one light's caustic tile, made from everything it is traced and drawn from that stays the same across
  /// launches.
  private func causticStableKey(_ frame: GlassFrame,
                                content: UInt64,
                                target: Float) -> UInt64
  {
    var words: [UInt64] = [
      content,
      UInt64(frame.tile),
      UInt64(target.bitPattern),
      UInt64(frame.size.bitPattern),
      UInt64(frame.reach.bitPattern),
    ]
    func add(_ value: SIMD4<Float>)
    {
      for lane in 0 ..< 4
      {
        words.append(UInt64(value[lane].bitPattern))
      }
    }
    frame.matrix.withUnsafeFloats
    {
      for float in $0
      {
        words.append(UInt64(float.bitPattern))
      }
    }
    add(frame.light)
    add(frame.strength)
    add(frame.shape.x)
    add(frame.shape.y)
    add(frame.emission.axisFocus)
    add(frame.emission.tintCutoff)
    add(frame.emission.edge)
    return Akari.ShadowAtlas.stableKey(words)
  }

  /// How many tiles' worth of samples a refresh traces over a finished tile, enough that the old samples all but fade
  /// away.
  private static let causticRefreshRounds = 3
  /// The frames in a row a light's shadow pages must go undrawn before its tile counts them as all in.
  private static let causticPagesQuiet = 8
  /// The most frames a refresh waits on a light whose pages keep being drawn, such as one over moving casters.
  private static let causticRefreshHold = 60

  /// Decides which caustic tiles this frame clears, fades, streams in, traces and writes out. A tile is only drawn
  /// again when its glass maps or the shadow pages its rays land on change. It returns the bits of the tiles that hold
  /// caustics, for the resolve.
  func planGlassCaustics(_ frames: [GlassFrame],
                         seen: Set<Int>,
                         mapsChanged: Bool,
                         mapsDrawn: Bool,
                         cameraMoving: Bool) -> UInt32
  {
    typealias Atlas = Akari.RenderGraph.GlassAtlas

    if mapsChanged { transparency.causticGeneration &+= 1 }

    let cache = Akari.ShadowAtlas.pageCache
    let scene = shadowAtlas.storeScene.key
    let store = causticStore
    store.flush()
    store.open(scene: scene)
    store.clear(requests: cache.clearRequests)

    // The store only keeps the caustics of a still scene in the viewport. Water moves every frame, and a final render
    // traces each sample separately.
    let storable = scene != 0
      && water == nil
      && causticLightSample == nil

    var work = CausticWork()
    work.pages = causticPages
    work.caustic = (texture(Akari.RenderGraph.GlassCausticBuffer.glassCaustic.ref),
                    texture(Akari.RenderGraph.GlassCausticBuffer.glassCausticDepth.ref))
    let target: Float = causticLightSample == nil ? Float(max(viewportCausticSamples, 1)) : 1
    let content = glassCausticContent()
    let look = materialAtlas.look(ofRows: geometry.deformer.glassRows)
    let restored = shadowAtlas.restoredPageRevision
    if causticLightSample != nil { transparency.causticFrame &+= 1 }

    // A light that is gone this frame keeps its tile as it was. Nothing draws over it until the light comes back.
    var tiles = transparency.causticTiles
    var loads: [(key: UInt64, tile: Int)] = []
    var captures: [(key: UInt64, tile: Int)] = []
    var bits: UInt32 = 0
    var pending = false
    var wantsMaps = false

    // A sample traced while the glass moves always reads glass maps drawn that same frame, and those are the samples
    // that land their light. A still tile traces only on a frame that drew the maps again, and asks for them on the
    // frame before. Water and final renders keep tracing on every frame as before.
    let freshMaps = mapsDrawn
      || water != nil
      || causticLightSample != nil

    // Whether a tile the view can see is still filling in, which goes ahead of refreshing the finished ones.
    let fills = frames.contains
    { frame in
      guard seen.contains(frame.tile), let tile = transparency.causticTiles[frame.tile] else { return false }
      return tile.count > 0 && !tile.whole
    }
    for frame in frames
    {
      let slot = pageSlot(frame.tile)
      let pages = shadowAtlas.pageRevision(slot: slot)
      let drawn = shadowAtlas.drawnRevision(slot: slot)
      let lod = slot.map { shadowAtlas.lodBias(slot: $0) } ?? 0
      let stable = causticStableKey(frame,
                                    content: content,
                                    target: target)

      // When the glass's materials or the water's time change or a final render moves to a new point on the light, the
      // tile starts over. The store never sees these tiles.
      var words: [UInt64] = [
        stable,
        look,
        transparency.causticGeneration,
      ]
      if geometry.deformer.hasTexturedGlass { words.append(materialAtlas.texelUploads) }
      if water != nil { words.append(UInt64(Float(transparency.waterTime).bitPattern)) }
      if let sample = causticLightSample
      {
        words.append(UInt64(sample.point.x.bitPattern))
        words.append(UInt64(sample.point.y.bitPattern))
        words.append(UInt64(sample.spread.bitPattern))
      }
      let key = Akari.ShadowAtlas.stableKey(words)

      var tile = transparency.causticTiles[frame.tile] ?? CausticTile()
      if key != tile.key
      {
        // If a finished tile is on disk, it streams in over the old one. Otherwise the tile is cleared for its first
        // sample.
        tile = CausticTile(key: key,
                           storeKey: storable ? Akari.ShadowAtlas.stableKey([
                             CausticStore.version,
                             scene,
                             stable,
                           ]) : 0,
                           pages: pages,
                           restored: restored,
                           lod: lod,
                           drawn: drawn,
                           target: target)
        if tile.storeKey != 0, store.exists(tile.storeKey)
        {
          loads.append((tile.storeKey, frame.tile))
          tile.count = target
          tile.fromStore = true

          // An earlier run traced it, so which pages it looked at isn't known.
          work.reads.append((frame.tile, true))
        }
        else
        {
          work.fades.append((frame.tile, 0))
          work.reads.append((frame.tile, false))
        }
      }
      else if pages != tile.pages || restored != tile.restored && !tile.fromStore
      {
        // The pages its rays landed on have changed. The shadow pages are redrawn and streamed in all the time as the camera moves,
        // so the tile isn't cleared. Instead it traces new samples over the old ones, a share at a time. Each one only fades the
        // old samples by one share, so after one tile's worth of samples more than a third of the old light would still be there.
        // Three tiles' worth leaves about a twentieth of it.
        //
        // A tile that streamed in from its file was traced over pages that have changed since, so its file is written over once the
        // refreshed tile settles. Otherwise a file traced over pages that weren't drawn yet would come back empty every time the tile
        // streams in again.
        //
        // A refresh that is already under way isn't started over. Its samples still to come land on the newer pages anyway, and pages
        // that keep changing, such as the sun's while the atlas streams them in, would otherwise keep it tracing forever.
        if tile.fromStore { store.replace(tile.storeKey) }
        if !tile.refreshing { tile.refresh = Self.causticRefreshRounds * Int(target) }
        tile.settled = 0
        tile.fromStore = false
        tile.quiet = 0
      }
      else
      {
        tile.quiet = min(tile.quiet + 1, Self.causticPagesQuiet)
      }
      if lod != tile.lod { work.reads.append((frame.tile, true)) }
      tile.sinceDrawn = drawn == tile.drawn ? min(tile.sinceDrawn + 1, Self.causticPagesQuiet) : 0
      tile.drawing = tile.sinceDrawn < Self.causticPagesQuiet ? tile.drawing + 1 : 0
      tile.pages = pages
      tile.restored = restored
      tile.lod = lod
      tile.drawn = drawn

      // A tile the view can't see keeps what it holds and waits. A tile the view can see takes one sample per frame until it is
      // finished, and then one per frame while it is refreshing.
      //
      // The caustics are traced from the lights, so a moving camera alone never changes them. The shadow pages under the rays stream
      // in and out with the view, though, so while the camera moves a finished tile holds what it has and refreshes once the view
      // settles. A change to the glass, a light or the scene starts the tile over, and that is traced right away.
      //
      // A ray that crosses only shadow pages the atlas hasn't drawn yet finds no surface and its light is lost. Right after the pages
      // change, such as when playback stops and the pages are drawn finer again, most of the new pages are still waiting on the atlas,
      // so a refresh then would trade the finished samples for empty ones and the caustics would fade away. The refresh waits until
      // the atlas has stopped drawing this light's pages for a few frames. That is told by this light alone, because some other view
      // can keep stale pages it never gets to draw, and a wait on every view could then hold the tile forever. A light whose pages
      // are drawn every frame never goes quiet, so its refresh goes ahead after a second or two of waiting.
      //
      // A tile that is still filling in waits the same way once it holds its first sample. Its brightness is the average of its
      // samples, so the samples traced while moved glass or casters come to rest, or while the pages stream in after the scene
      // opens, would otherwise land on missing pages and dim the whole tile. The first sample of a new tile is always traced, so
      // glass that is being moved still shows its caustics on every frame.
      //
      // A still view only goes ahead without waiting once. A light whose pages keep being drawn after that, like the sun's while the
      // atlas keeps streaming pages in, holds its caustics until its pages go quiet or the camera moves again. Its shadows barely
      // change between those pages, and tracing over them on every frame would never end. Playback keeps going ahead, since casters
      // that move with the animation change the shadows the caustics land on.
      if cameraMoving { tile.forced = false }
      let pagesDrawn = tile.quiet >= Self.causticPagesQuiet
      let due = tile.whole
        && tile.refresh > 0
        && !cameraMoving
      let filling = !tile.whole && tile.count > 0
      let mayForce = filling
        || isPlaying
        || !tile.forced
      tile.held = (due || filling)
        && !pagesDrawn
        && !tile.refreshing ? tile.held + 1 : 0
      let forcing = !pagesDrawn
        && mayForce
        && tile.held > Self.causticRefreshHold
      let pagesSettled = pagesDrawn || forcing
      let refreshing = due && (tile.refreshing || pagesSettled)
      let deferred = due
        && !refreshing
        && !pagesDrawn
        && !mayForce
      let adds = tile.count == 0 || filling && pagesSettled

      // While a game runs, the lights take turns, so a refresh never puts all of their rays on one frame. A tile's first
      // sample doesn't wait for its turn, and the tiles still filling in go two at a time, ahead of any refresh.
      let takesTurn = tile.count > 0
        && storm.game.isRunning
        && (filling ? work.traces.count > 1 : !work.traces.isEmpty || fills)
      let traces = (adds || refreshing)
        && !takesTurn
        && seen.contains(frame.tile)
        && work.pages.ready
      if traces { wantsMaps = true }
      if traces, freshMaps
      {
        // A finished tile makes room for the new sample by keeping all but one sample's share of what it holds.
        if refreshing
        {
          if !tile.refreshing
          {
            if forcing { tile.forced = true }

            // The old samples are on their way out, so only what the new ones look at counts from here on.
            work.reads.append((frame.tile, false))
          }
          work.fades.append((frame.tile, 1 - 1 / target))
          tile.count -= 1
          tile.refresh -= 1
          tile.refreshing = tile.refresh > 0
        }

        let sample: (point: SIMD2<Float>, spread: Float)?
        if let final = causticLightSample
        {
          sample = final
        }
        else if target > 1
        {
          let step = tile.steps + 1
          sample = (SIMD2(Akari.RenderEngine.halton(step, 5), Akari.RenderEngine.halton(step, 7)), 1 / target.squareRoot())
        }
        else
        {
          sample = nil
        }
        work.traces.append(CausticWork.Trace(tile: frame.tile,
                                             sample: sample,
                                             jitter: causticLightSample == nil ? tile.steps : transparency.causticFrame,
                                             weight: 1 / target))
        tile.steps &+= 1
        tile.count = min(tile.count + 1, target)
        tile.settled = 0
      }
      else if tile.whole, tile.refresh == 0
      {
        tile.settled += 1
        if tile.settled >= CausticStore.settleFrames, !tile.fromStore, pagesDrawn
        {
          captures.append((tile.storeKey, frame.tile))
        }
      }

      if tile.count > 0 { bits |= 1 << UInt32(frame.tile) }
      // The count of the pages it looked at trails the gpu, so a still view waits for it before it is done. It doesn't
      // wait on pages that never stop being drawn.
      if !tile.whole
        || tile.refresh > 0
        || (1 ... Self.causticRefreshHold).contains(tile.drawing),
        !deferred,
        seen.contains(frame.tile),
        work.pages.ready
      {
        pending = true
      }
      tiles[frame.tile] = tile
    }

    // Any tile that can't be streamed in is cleared and traced like any other new tile.
    if !loads.isEmpty, !store.load(loads)
    {
      for (_, index) in loads
      {
        guard var tile = tiles[index] else { continue }
        tile.count = 0
        tile.fromStore = false
        tiles[index] = tile
        work.fades.append((index, 0))
        work.reads.append((index, false))
      }
      bits = frames.reduce(0) { (tiles[$1.tile]?.count ?? 0) > 0 ? $0 | 1 << UInt32($1.tile) : $0 }
    }
    store.queue(storable ? captures : [])

    transparency.causticTiles = tiles
    transparency.causticWork = work
    transparency.causticsPending = pending
    transparency.causticsWantMaps = wantsMaps
      && water == nil
      && causticLightSample == nil
    return bits
  }

  /// Returns the punctual slot whose shadow pages a glass tile's rays land on, or nil for the sun.
  private func pageSlot(_ tile: Int) -> Int?
  {
    tile == Akari.RenderGraph.GlassAtlas.sunTile ? nil : tile - Akari.RenderGraph.GlassAtlas.localTile(slot: 0)
  }

  /// Forgets what every caustic tile holds, after the atlas is rebuilt or the scene changes.
  func forgetGlassCaustics()
  {
    transparency.causticTiles = [:]
    transparency.causticWork = CausticWork()
    transparency.causticsPending = false
    transparency.causticsWantMaps = false
  }

  /// Whether the caustics the view can see are still being traced. A view that stops drawing frames once it has
  /// converged would otherwise keep tiles that are half filled in, or that wait on a refresh, for as long as it stays
  /// still.
  var causticsPending: Bool
  {
    transparency.causticsPending
  }

  /// The store pass. It clears and fades this frame's tiles, streams in the tiles that have files, and copies out the
  /// tiles that have settled.
  fileprivate func storeGlassCaustics()
  {
    let work = transparency.causticWork
    for mark in work.reads
    {
      shadowAtlas.markRead(slot: pageSlot(mark.tile), read: mark.read)
    }
    for fade in work.fades
    {
      glassCaustics.fade(tile: fade.tile,
                         keep: fade.keep,
                         caustic: work.caustic)
    }
    causticStore.restore(work.caustic)
    causticStore.capture(work.caustic)
  }

  /// Traces the sun's rays, or the rays of every local light that is due a sample this frame.
  fileprivate func traceGlass(sun: Bool)
  {
    // The id ranges follow the glass maps, and are gathered once after each redraw before the first trace reads them.
    if transparency.glassRangesStale
    {
      glassCaustics.buildRanges(transparency.glassTextures)
      transparency.glassRangesStale = false
    }

    let work = transparency.causticWork
    for trace in work.traces where (trace.tile == Akari.RenderGraph.GlassAtlas.sunTile) == sun
    {
      guard let glass = transparency.glass.first(where: { $0.tile == trace.tile }) else { continue }
      var pages = work.pages
      if !sun
      {
        pages.slot = trace.tile - Akari.RenderGraph.GlassAtlas.localTile(slot: 0)
        pages.lod = min(Float(Akari.ShadowAtlas.punctualLevel) + shadowAtlas.lodBias(slot: pages.slot), 5)
      }
      glassCaustics.trace(glass,
                          textures: transparency.glassTextures,
                          pages: pages,
                          ior: Self.transparencyIOR,
                          sample: trace.sample,
                          jitter: trace.jitter,
                          water: glassWater)
    }
  }

  /// Draws the sun's traced rays, or every local light's, into their tiles of the caustic atlas.
  fileprivate func splatGlass(sun: Bool)
  {
    let work = transparency.causticWork
    for trace in work.traces where (trace.tile == Akari.RenderGraph.GlassAtlas.sunTile) == sun
    {
      guard let glass = transparency.glass.first(where: { $0.tile == trace.tile }) else { continue }
      glassCaustics.splat(glass, weight: trace.weight)
    }
  }

  func attachGlassCaustics()
  {
    let userdata = Unmanaged.passUnretained(self).toOpaque()
    runtime.setPassCallback(.storeGlassCaustics,
                            callback: akariStoreGlassCaustics,
                            userdata: userdata)
    runtime.setPassCallback(.traceGlassSun,
                            callback: akariTraceGlassSun,
                            userdata: userdata)
    runtime.setPassCallback(.traceGlassLocal,
                            callback: akariTraceGlassLocal,
                            userdata: userdata)
    runtime.setPassCallback(.splatGlassSun,
                            callback: akariSplatGlassSun,
                            userdata: userdata)
    runtime.setPassCallback(.splatGlassLocal,
                            callback: akariSplatGlassLocal,
                            userdata: userdata)
  }
}

/// `Runtime.setPassCallback` takes plain c function pointers, one per stage for the sun and for the local lights.
private func engine(_ userdata: UnsafeMutableRawPointer?) -> Akari.LabFXEngine?
{
  userdata.map { Unmanaged<Akari.LabFXEngine>.fromOpaque($0).takeUnretainedValue() }
}

private func akariStoreGlassCaustics(_ userdata: UnsafeMutableRawPointer?,
                                     _: Int32,
                                     _: Int32)
{
  engine(userdata)?.storeGlassCaustics()
}

private func akariTraceGlassSun(_ userdata: UnsafeMutableRawPointer?,
                                _: Int32,
                                _: Int32)
{
  engine(userdata)?.traceGlass(sun: true)
}

private func akariTraceGlassLocal(_ userdata: UnsafeMutableRawPointer?,
                                  _: Int32,
                                  _: Int32)
{
  engine(userdata)?.traceGlass(sun: false)
}

private func akariSplatGlassSun(_ userdata: UnsafeMutableRawPointer?,
                                _: Int32,
                                _: Int32)
{
  engine(userdata)?.splatGlass(sun: true)
}

private func akariSplatGlassLocal(_ userdata: UnsafeMutableRawPointer?,
                                  _: Int32,
                                  _: Int32)
{
  engine(userdata)?.splatGlass(sun: false)
}
