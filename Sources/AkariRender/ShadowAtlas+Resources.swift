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

extension Akari.ShadowAtlas
{
  enum Buffer: Akari.GPUBufferName
  {
    case tiles
    case pagesFree
    case pagesInfo
    case pagesCached
    case renderMap
    case clearArgs
    case renderRect
    /// The tiles to render whose static depth is stale too, and their dirty rect per view.
    case renderMapStatic
    case clearArgsStatic
    case renderRectStatic
    /// Each tilemap's depth range as ordered ints, for atomic min and max.
    case tilemapsClip
    /// For each view, its stale tiles and how many of them fit this frame's budget.
    case dirtyCount
    case allowance
    /// The tiles handed a stored page this frame, with their pages and staging slots.
    case storeRestoreList
    /// How many tiles still wait on a redraw, counted for the report.
    case storeNeeded
    /// The generation each tile's page was last captured or found on disk under.
    case storeCaptured
    /// The frame each held tile's hold started, and the last frame it held.
    case storeHeld
    /// Running totals of texels checked and mismatched, and of pages restored, waiting, and drawn with their static
    /// casters.
    case storeCounters
    /// Whether light traced against the pages has looked at each tile. See `pageRevision`.
    case readTiles
    /// The same on a grid finer than the tiles, with one bit per cell, so a small caster only counts where it moves.
    case readCells
    /// Running totals of the changes to what was looked at, one for each punctual slot and one for the sun.
    case readCounts

    var usage: GLuint
    {
      switch self
      {
        case .tiles,
             .pagesFree,
             .pagesInfo,
             .pagesCached,
             .storeNeeded,
             .storeCaptured,
             .storeHeld:
          LGL_BUFFER_COMPUTE_READ | LGL_BUFFER_COMPUTE_WRITE | LGL_BUFFER_MAP_WRITE
        case .storeCounters:
          LGL_BUFFER_COMPUTE_READ | LGL_BUFFER_COMPUTE_WRITE | LGL_BUFFER_MAP_WRITE | LGL_BUFFER_MAP_READ
        default:
          LGL_BUFFER_COMPUTE_READ | LGL_BUFFER_COMPUTE_WRITE
      }
    }

    /// Every element is four bytes.
    var bytes: Int
    {
      4 * count
    }

    private var count: Int
    {
      switch self
      {
        case .tiles: maxTiles
        case .pagesFree: maxPage
        case .pagesInfo: 8
        case .pagesCached: maxPage * 2
        case .renderMap,
             .renderMapStatic: maxViews * tilemapRes * tilemapRes
        case .clearArgs,
             .clearArgsStatic: 3
        case .tilemapsClip: maxTilemaps * 2
        case .renderRect,
             .renderRectStatic,
             .dirtyCount,
             .allowance: maxViews
        case .storeRestoreList: stagingPages * 4
        case .storeNeeded: 1
        case .storeCaptured: storeTiles
        case .storeHeld: storeTiles * 2
        case .storeCounters: 5
        case .readTiles: maxTiles
        case .readCells: maxTilemaps * readWordsPerTilemap
        case .readCounts: readCountSlots
      }
    }
  }

  /// Everything the cpu rewrites per frame, with one set per frame in flight.
  struct Frame
  {
    var data: GLuint = 0
    var buffers = Akari.GPUBuffers<FrameBuffer>()

    subscript(buffer: FrameBuffer) -> GLuint
    {
      buffers[buffer]
    }
  }

  enum FrameBuffer: Akari.GPUBufferName
  {
    case gridShift
    case levelParams
    /// Maps a fit order view index to a tilemap slot, for the page table kernel.
    case slotOfView
    /// For each view, nonzero when this frame's draw rendered it.
    case drawnView
    /// The pages about to be redrawn, followed by the render map entry of each.
    case clearList
    case clearListStatic
    /// Each view's cell of the spill depth, or -1 when it draws straight to its pages.
    case viewCell
    case runViews
    case runXf
    case punctualViews
    case viewXf
    /// The old and new boxes of the casters that moved, six floats each, and the same for the static captures.
    case movedBoxes
    case movedStaticBoxes
    /// The staged tiles and their staging slots.
    case storeStaged
    /// Each tilemap's store generation.
    case storeGenerations
    /// The tiles whose pages the store found on disk this frame. The gpu marks them as captured.
    case storeAdopted
    /// The indirect args of the restore and capture copies. The cpu resets the count each frame.
    case storeRestoreArgs
    case storeCaptureArgs
    /// The captured tiles and pages, followed by their static texels for the cpu to write out.
    case storeCapture

    var usage: GLuint
    {
      switch self
      {
        case .clearList,
             .clearListStatic: LGL_BUFFER_COMPUTE_READ | LGL_BUFFER_COMPUTE_WRITE
        case .gridShift,
             .storeRestoreArgs: LGL_BUFFER_COMPUTE_READ | LGL_BUFFER_COMPUTE_WRITE | LGL_BUFFER_MAP_WRITE
        case .storeCaptureArgs,
             .storeCapture: LGL_BUFFER_COMPUTE_READ | LGL_BUFFER_COMPUTE_WRITE | LGL_BUFFER_MAP_WRITE | LGL_BUFFER_MAP_READ
        default: LGL_BUFFER_COMPUTE_READ | LGL_BUFFER_MAP_WRITE
      }
    }

    /// Every element is four bytes.
    var bytes: Int
    {
      4 * count
    }

    private var count: Int
    {
      switch self
      {
        case .gridShift: maxDirectionalTilemaps * 2
        case .levelParams: maxDirectionalTilemaps * levelParamsStride
        case .slotOfView: maxDirectionalTilemaps
        case .drawnView: maxViews
        case .clearList,
             .clearListStatic: maxPage * 2
        case .viewCell: maxViews
        case .runViews: maxRuns * maxAmplificationViews
        case .runXf: maxRuns * maxAmplificationViews * 16
        case .punctualViews: maxViews
        case .viewXf: maxViews * 16
        case .movedBoxes,
             .movedStaticBoxes: maxMovedCasters * 6
        case .storeStaged: stagingPages * 2
        case .storeGenerations: maxTilemaps
        case .storeAdopted: storeAdoptsPerFrame
        case .storeRestoreArgs,
             .storeCaptureArgs: 3
        case .storeCapture: storeCaptureHeader + storeCapturesPerFrame * storePageTexels
      }
    }
  }

  /// Six floats for each draw of a capture whose draws move, min then max.
  public enum DrawBounds
  {
    case values([Float])
    case buffer(GLuint)
  }

  /// The capture's per draw bounds, and the cull outputs sized to them.
  struct DrawCulling
  {
    var capture: OpaquePointer?
    var bounds: GLuint = 0
    var visibility: GLuint = 0
    var instanceView: GLuint = 0
    var capacity = 0
    var count = 0
    var generation: UInt64 = .max
    /// Bounds that the gpu keeps for draws that move. Whoever made the buffer owns it.
    var movingBounds: GLuint = 0
    /// Which draws cast every texel they cover, and what the gpu was last given of it.
    var solid: GLuint = 0
    var solidDraws: [Bool] = []

    /// The bounds that the culls read.
    var boundsRead: GLuint
    {
      movingBounds != 0 ? movingBounds : bounds
    }

    var buffers: [GLuint]
    {
      [
        bounds,
        visibility,
        instanceView,
        solid,
      ]
    }
  }

  /// One world aabb per shadow caster, as six floats.
  struct CasterBounds
  {
    var buffer: GLuint = 0
    var capacity = 0
  }

  struct Amplification
  {
    var views: GLuint = 0
    var viewports: GLuint = 0
  }

  /// Allocates the atlas and its tables if they don't exist yet.
  @discardableResult
  public func prepare() -> Bool
  {
    ensureResources()
  }

  /// Starts the tile management kernels and the depth shader compiling in the background.
  func precompileShaders()
  {
    guard depthShader == 0 else { return }

    kernels = .precompile()
    depthShader = Akari.ShaderSource.shader("akari-shadow-depth",
                                            vertexGLSL: Self.depthVertexGLSL,
                                            fragmentGLSL: Self.depthFragmentGLSL,
                                            msl: Self.depthMSL,
                                            owner: self)
    { owner, fresh in
      defer { owner.depthShader = fresh }
      return owner.depthShader
    }
    cellShader = Akari.ShaderSource.shader("akari-shadow-depth-cells",
                                           vertexGLSL: Self.depthVertexGLSL,
                                           fragmentGLSL: Self.depthFragmentGLSL,
                                           msl: Self.depthCellsMSL,
                                           owner: self)
    { owner, fresh in
      defer { owner.cellShader = fresh }
      return owner.cellShader
    }
    solidCellShader = Akari.ShaderSource.shader("akari-shadow-depth-cells-solid",
                                                vertexGLSL: Self.depthVertexGLSL,
                                                fragmentGLSL: Self.depthFragmentGLSL,
                                                msl: Self.solidCellsMSL,
                                                owner: self)
    { owner, fresh in
      defer { owner.solidCellShader = fresh }
      return owner.solidCellShader
    }
  }

  /// The target for a pass over this many triangles, counted once for each view.
  func depthTarget(for triangles: Int) -> GLuint
  {
    guard triangles > Self.maxTileTriangles else { return atlasTarget }
    if spillTarget != 0 { return spillTarget }

    let spill = makeSpill(rows: Self.cellsPerSide)
    spillDepth = spill.depth
    guard spill.target != 0 else { return atlasTarget }

    spillTarget = spill.target
    return spillTarget
  }

  /// The smallest target that holds this many rows of cells.
  func cellTarget(rows: Int) -> (depth: GLuint, target: GLuint)
  {
    let full = (depth: spillDepth, target: spillTarget)
    var height = 1
    while height < rows
    {
      height *= 2
    }

    guard height < Self.cellsPerSide else { return full }

    let short = shortSpills[height] ?? makeSpill(rows: height)
    shortSpills[height] = short
    return short.target != 0 ? short : full
  }

  /// Makes a depth buffer that is kept in memory and holds this many rows of cells. Its target is zero when that
  /// fails.
  private func makeSpill(rows: Int) -> (depth: GLuint, target: GLuint)
  {
    let depth = makeTexture(width: Self.tilemapRes * Self.pageResolution,
                            height: rows * Self.cellPages * Self.pageResolution,
                            internalFormat: GLint(GL_DEPTH_COMPONENT32F),
                            format: GL_RGBA)
    var target: GLuint = 0
    gl.genRenderTarget(hasDepth: GLboolean(1), target: &target)
    guard depth != 0, target != 0 else { return (depth, 0) }

    gl.renderTargetTexture(target: target,
                           attachment: GLenum(GL_DEPTH_ATTACHMENT),
                           texture: depth)
    return (depth, target)
  }

  func ensureResources() -> Bool
  {
    if resourcesReady { return true }

    precompileShaders()
    let failed = kernels.wait()
    guard
      Kernel.required.isDisjoint(with: failed),
      gl.waitShader(depthShader) != 0
    else { return fail("shader compilation failed") }
    if gl.waitShader(cellShader) == 0
    {
      Akari.Log.error("shadow", "point light cells failed to compile, point lights draw straight to their pages")
      if cellShader != 0 { gl.deleteShader(cellShader) }
      cellShader = 0
    }

    if gl.waitShader(solidCellShader) == 0
    {
      Akari.Log.error("shadow", "solid light cells failed to compile, solid casters run the full shadow shader")
      if solidCellShader != 0 { gl.deleteShader(solidCellShader) }
      solidCellShader = 0
    }

    if failed.contains(.tagUsageVolume)
    {
      Akari.Log.error("shadow", "volume usage tagging failed to compile, fog shadows fall back to surface pages")
    }

    if failed.contains(.tagUpdatePunctual)
    {
      Akari.Log.error("shadow", "point light update tagging failed to compile, moving casters redraw every face")
    }

    if failed.contains(.tagUpdatePunctualStatic)
    {
      Akari.Log.error("shadow", "point light static update tagging failed to compile, changed static casters redraw every face")
    }

    guard makeBuffers() else { return fail("SSBO allocation failed") }

    amplification.views = gl.genInstanceTransforms(count: GLsizei(Self.maxAmplificationViews))
    amplification.viewports = gl.genInstanceViewports(count: GLsizei(Self.maxAmplificationViews))
    guard
      amplification.views != 0,
      amplification.viewports != 0
    else { return fail("amplification handle allocation failed") }

    let viewRes = Self.tilemapRes * Self.pageResolution
    atlasDepth = gl.createMemorylessDepthTexture(width: GLsizei(viewRes),
                                                 height: GLsizei(viewRes),
                                                 layers: 1,
                                                 internalFormat: GLenum(GL_DEPTH_COMPONENT32F))
    guard atlasDepth != 0 else { return fail("shadow raster target allocation failed") }

    atlas = gl.createTextureArray(width: GLsizei(Self.pagesPerLayer * Self.pageResolution),
                                  height: GLsizei(Self.pageResolution),
                                  layers: GLsizei(Self.poolLayers),
                                  format: GLenum(GL_R32UI))
    guard atlas != 0 else { return fail("atlas texture allocation failed") }
    staticAtlas = gl.createTextureArray(width: GLsizei(Self.pagesPerLayer * Self.pageResolution),
                                        height: GLsizei(Self.pageResolution),
                                        layers: GLsizei(Self.poolLayers),
                                        format: GLenum(GL_R32UI))
    guard staticAtlas != 0 else { return fail("static atlas texture allocation failed") }

    var rt: GLuint = 0
    gl.genRenderTarget(hasDepth: GLboolean(1), target: &rt)
    guard rt != 0 else { return fail("glGenRenderTarget failed") }
    gl.renderTargetTexture(target: rt,
                           attachment: GLenum(GL_DEPTH_ATTACHMENT),
                           texture: atlasDepth)
    atlasTarget = rt
    precompileDepthVariants()

    frames = (0 ..< Self.bufferRing).compactMap { _ in makeFrame() }
    pageTable = makeTexture(width: Self.tilesPerTilemap,
                            height: Self.maxTilemaps,
                            internalFormat: GL_RGBA16F,
                            format: GL_RGBA)
    guard
      frames.count == Self.bufferRing,
      pageTable != 0
    else { return fail("frame buffer or page table allocation failed") }
    data = frames[0].data

    renderViewReadback = gl.createComputeReadback(sizeBytes: GLsizei(Self.maxViews * MemoryLayout<UInt32>.size),
                                                  ringSize: 3)
    guard renderViewReadback != 0 else { return fail("render view readback allocation failed") }

    readCountReadback = gl.createComputeReadback(sizeBytes: GLsizei(Self.readCountSlots * MemoryLayout<UInt32>.size),
                                                 ringSize: 3)

    resourcesReady = true

    return true
  }

  /// Forgets what the shadows were drawn from, so the next frame redraws every page for the scene now shown.
  public func forgetScene()
  {
    lastSceneRevision = .max
    casterMotion = CasterMotion()
    staticMotion = CasterMotion()
    casterRedraw = .none
    punctualHistory = PunctualHistory()
    directionalHistory = DirectionalHistory()

    // The scene now shown opens its own folder once its casters settle.
    closeStore()
    storeScene.key = 0
    storeScene.steady = 0
  }

  /// Drops every gpu resource. The next mark or render rebuilds them.
  public func release()
  {
    closeStore()
    storeFailed = false

    for target in [
      atlasTarget,
      spillTarget,
    ] + shortSpills.values.map(\.target) where target != 0
    {
      gl.deleteRenderTarget(target)
    }
    for var tex in [
      atlas,
      staticAtlas,
      atlasDepth,
      spillDepth,
      pageTable,
    ] + shortSpills.values.map(\.depth) + frames.map(\.data) where tex != 0
    {
      gl.deleteTextures(count: 1, textures: &tex)
    }

    buffers.release()
    for var frame in frames
    {
      frame.buffers.release()
    }

    for buf in culling.flatMap(\.buffers) + [casters.buffer] where buf != 0
    {
      gl.deleteBuffer(buf)
    }

    if renderViewReadback != 0 { gl.deleteComputeReadback(renderViewReadback) }
    if readCountReadback != 0 { gl.deleteComputeReadback(readCountReadback) }
    kernels.release()
    if depthShader != 0 { gl.deleteShader(depthShader) }
    if cellShader != 0 { gl.deleteShader(cellShader) }
    if solidCellShader != 0 { gl.deleteShader(solidCellShader) }
    if amplification.views != 0
    {
      var handle = amplification.views
      gl.deleteInstanceTransforms(count: 1, handles: &handle)
    }

    if amplification.viewports != 0
    {
      var handle = amplification.viewports
      gl.deleteInstanceViewports(count: 1, handles: &handle)
    }

    atlasTarget = 0
    spillTarget = 0
    spillDepth = 0
    shortSpills = [:]
    atlas = 0
    staticAtlas = 0
    atlasDepth = 0
    data = 0
    pageTable = 0
    frames = []
    ringCursor = 0
    renderViewReadback = 0
    readCountReadback = 0
    culling = []
    casters = CasterBounds()
    depthShader = 0
    cellShader = 0
    solidCellShader = 0
    amplification = Amplification()

    resourcesReady = false
    lastSceneRevision = .max
    frameFit = FrameFit()
    casterMotion = CasterMotion()
    staticMotion = CasterMotion()
    casterRedraw = .none
    punctualHistory = PunctualHistory()
    directionalHistory = DirectionalHistory()
    sunMotion = SunMotion()
    sun.lodBias = 0
  }

  /// Every amplified run `drawViews` replays, both direct and indirect.
  private func precompileDepthVariants()
  {
    for count in 1 ... Self.maxAmplificationViews
    {
      for flags in [
        0,
        LGL_SHADER_VARIANT_INDIRECT,
        LGL_SHADER_VARIANT_INSTANCED,
      ]
      {
        gl.precompileShaderVariant(depthShader,
                                   renderTarget: atlasTarget,
                                   blend: GLboolean(0),
                                   blendSource: 0,
                                   blendDestination: 0,
                                   amplification: GLsizei(count),
                                   flags: GLbitfield(flags))
      }
    }

    // Cells mostly draw as one indirect slot, with every face in it.
    for shader in [
      cellShader,
      solidCellShader,
    ] where shader != 0
    {
      gl.precompileShaderVariant(shader,
                                 renderTarget: atlasTarget,
                                 blend: GLboolean(0),
                                 blendSource: 0,
                                 blendDestination: 0,
                                 amplification: 1,
                                 flags: GLbitfield(LGL_SHADER_VARIANT_INDIRECT))
    }
  }

  func makeBuffer<T>(_ usage: GLuint,
                     _: T.Type,
                     count: Int) -> GLuint
  {
    gl.createBuffer(usage: usage, sizeBytes: GLsizei(count * MemoryLayout<T>.size))
  }

  func withMappedBuffer<T>(_ buffer: GLuint,
                           as _: T.Type,
                           _ body: (UnsafeMutablePointer<T>) -> Void)
  {
    guard let p = gl.mapBuffer(buffer) else { return }
    body(p.assumingMemoryBound(to: T.self))
    gl.unmapBuffer(buffer)
  }

  private func fail(_ message: String) -> Bool
  {
    Akari.Log.error("shadow", message)
    release()

    return false
  }

  private func makeBuffers() -> Bool
  {
    guard let made = Akari.GPUBuffers<Buffer>.make() else { return false }
    buffers = made

    withMappedBuffer(buffers[.tiles], as: UInt32.self)
    {
      $0.initialize(repeating: 0, count: Self.maxTiles)
    }

    withMappedBuffer(buffers[.pagesFree], as: UInt32.self)
    { ptr in
      for slot in 0 ..< Self.maxPage
      {
        let page = Self.maxPage - 1 - slot
        let col = UInt32(page % Self.pagePackRadix)
        let z = UInt32(page / Self.pagePackRadix)
        ptr[slot] = (col & 7) | ((col >> 3) << 3) | (z << 6)
      }
    }

    withMappedBuffer(buffers[.pagesInfo], as: Int32.self)
    { ptr in
      ptr[0] = Int32(Self.maxPage)
      ptr[1] = 0
      ptr[2] = 0
      ptr[3] = 0
      ptr[4] = 0
      ptr[5] = 0
      ptr[6] = 0
      ptr[7] = 0
    }

    withMappedBuffer(buffers[.pagesCached], as: UInt32.self)
    {
      $0.initialize(repeating: 0xFFFF_FFFF, count: Self.maxPage * 2)
    }

    // Generation zero never belongs to a store, so every tile starts uncaptured.
    withMappedBuffer(buffers[.storeCaptured], as: UInt32.self)
    {
      $0.initialize(repeating: 0, count: Self.storeTiles)
    }

    withMappedBuffer(buffers[.storeHeld], as: UInt32.self)
    {
      $0.initialize(repeating: 0, count: Self.storeTiles * 2)
    }

    for counter in [
      buffers[.storeNeeded],
      buffers[.storeCounters],
    ]
    {
      withMappedBuffer(counter, as: UInt32.self)
      {
        $0.initialize(repeating: 0, count: counter == buffers[.storeNeeded] ? 1 : 5)
      }
    }

    return true
  }

  private func makeFrame() -> Frame?
  {
    let data = makeTexture(width: Self.dataTextureWidth,
                           height: Self.maxTilemaps,
                           internalFormat: GL_RGBA32F,
                           format: GL_RGBA)
    guard data != 0 else { return nil }
    guard let buffers = Akari.GPUBuffers<FrameBuffer>.make()
    else
    {
      var data = data
      gl.deleteTextures(count: 1, textures: &data)
      return nil
    }

    return Frame(data: data, buffers: buffers)
  }

  private func makeTexture(width: Int,
                           height: Int,
                           internalFormat: GLint,
                           format: GLenum) -> GLuint
  {
    var tex: GLuint = 0
    gl.genTextures(count: 1, textures: &tex)

    guard tex != 0 else { return 0 }

    gl.bindTexture(target: GL_TEXTURE_2D, texture: tex)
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
                  internalFormat: internalFormat,
                  width: GLsizei(width),
                  height: GLsizei(height),
                  border: 0,
                  format: format,
                  type: GL_FLOAT,
                  pixels: nil)

    return tex
  }
}
