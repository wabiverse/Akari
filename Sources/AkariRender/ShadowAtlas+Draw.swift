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

extension Akari.ShadowAtlas
{
  /// Where a view draws in the spill depth, in pages, and the group it's drawn with.
  private struct CellPlace
  {
    var group: Int
    var x: Int
    var y: Int

    /// The place as the shaders read it, with five bits for each page and the group above them.
    var packed: Int32
    {
      Int32(group << 10 | y << 5 | x)
    }
  }

  /// What one draw of the atlas renders, the runs each capture plays, and how it's culled to them.
  private struct DrawPlan
  {
    var captures: [OpaquePointer]
    var runs: [[Int]]
    var culled: [Bool]
    var instancesCulled: [[Bool]]
    var instanced: Bool
    /// Whether the cells draw casters without holes with their own shader, from the slots after the groups' first ones.
    var splitsSolid: Bool
    /// The views drawn to cells of the spill depth, one group for each time it's drawn, in cell order. The instanced slots
    /// hold these when there are any.
    var cells: [[Int]]
    var places: [Int: CellPlace]
    var viewProjection: (Int) -> Akari.Matrix4

    /// Where a group's views start in the lists of views.
    static func start(of group: Int,
                      in groups: [[Int]]) -> Int
    {
      groups[..<group].reduce(0) { $0 + $1.count }
    }

    /// The runs that draw to a group of cells, or the ones that write straight to the pages.
    func runs(in group: Int?) -> [(index: Int, views: [Int])]
    {
      runs.enumerated()
        .filter { run in cells.firstIndex { $0.contains(run.element[0]) } == group }
        .map { (index: $0.offset, views: $0.element) }
    }

    func isInstanced(in group: Int?) -> Bool
    {
      instanced && cells.isEmpty == (group == nil)
    }
  }

  /// The forced views and those the gpu reported tiles for. Static captures redraw only stale static pages, which seed
  /// the dynamic draws.
  func drawViews(staticCaptures: [OpaquePointer],
                 dynamicCaptures: [OpaquePointer],
                 dynamicDrawBounds: [DrawBounds?],
                 solidDraws: [[Bool]],
                 staticTriangles: Int,
                 dynamicTriangles: Int,
                 directional: [Cascade],
                 directionalSlots: [Int],
                 punctualFaces: [[PunctualFace]],
                 forced: Set<Int>) -> [Int]
  {
    let captures = staticCaptures + dynamicCaptures
    let rects = staticCaptures.map { _ in buffers[.renderRectStatic] } + dynamicCaptures.map { _ in buffers[.renderRect] }
    let drawBounds: [DrawBounds?] = staticCaptures.map { _ in nil } + dynamicDrawBounds
    let lightCount = punctualFaces.prefix(while: { $0.count == Self.facesPerLight }).count
    let punctualViews = Self.punctualViewBase ..< Self.punctualViewBase
      + lightCount * Self.facesPerLight * Self.lodCount
    let views = selectViews(directional: directional,
                            directionalSlots: directionalSlots,
                            punctualViews: punctualViews,
                            forced: forced)
    guard !views.isEmpty else { return [] }

    func viewProjection(_ view: Int) -> Akari.Matrix4
    {
      guard view >= Self.punctualViewBase else { return directional[view].viewProjection }
      let slot = (view - Self.punctualViewBase) / Self.lodCount
      return punctualFaces[slot / Self.facesPerLight][slot % Self.facesPerLight].viewProjection
    }

    ensureCulling(count: captures.count)
    let punctualSelected = views.filter { $0 >= Self.punctualViewBase }
    let (cells, places) = assignCells(punctualSelected, triangles: staticTriangles * views.count)
    let groups = cells.isEmpty && !punctualSelected.isEmpty ? [punctualSelected] : cells
    let grouped = Set(groups.joined())

    // Draws each mesh once per shadow view it lands in, or into every view of a group when that isn't possible.
    let bounded = captures.indices.map
    {
      ensureDrawBounds(capture: captures[$0],
                       culling: $0,
                       bounds: drawBounds[$0])
    }
    let splitsSolid = !cells.isEmpty
      && solidCellShader != 0
      && captures.indices.allSatisfy
      {
        bounded[$0] && storeSolid($0 < solidDraws.count ? solidDraws[$0] : [],
                                  culling: $0)
      }
    var runs: [[Int]] = []
    var culled = [Bool](repeating: true, count: captures.count)
    var instanced = cells.isEmpty
      && bounded.allSatisfy(\.self)
      && cullPerView(captures: captures,
                     rects: rects,
                     groups: [views],
                     slot: 0,
                     splitsSolid: false,
                     viewProjection: viewProjection)
    if !instanced
    {
      runs = Self.buildRuns(views.filter { !grouped.contains($0) })
      culled = cullRuns(captures: captures,
                        rects: rects,
                        drawBounds: drawBounds,
                        runs: runs,
                        viewProjection: viewProjection)
      instanced = culled.allSatisfy(\.self)
        &&
        !grouped.isEmpty
        &&
        cullPerView(captures: captures,
                    rects: rects,
                    groups: groups,
                    slot: runs.count,
                    splitsSolid: splitsSolid,
                    viewProjection: viewProjection)
      if !instanced, !grouped.isEmpty
      {
        runs += groups.flatMap(Self.buildRuns)
        culled = cullRuns(captures: captures,
                          rects: rects,
                          drawBounds: drawBounds,
                          runs: runs,
                          viewProjection: viewProjection)
      }
    }

    let instancesCulled = cullInstances(captures: captures,
                                        rects: rects,
                                        runs: runs,
                                        culled: culled,
                                        viewProjection: viewProjection)

    // Every run's cull of a capture runs as one pass.
    for capture in captures
    {
      labgl.captureFlushInstanceCulls(capture)
    }

    let plan = DrawPlan(captures: captures,
                        runs: runs,
                        culled: culled,
                        instancesCulled: instancesCulled,
                        instanced: instanced,
                        splitsSolid: instanced && splitsSolid,
                        cells: cells,
                        places: places,
                        viewProjection: viewProjection)

    uploadViewTransforms(plan)

    // The views in cells have passes of their own, so they don't count toward what these passes hold.
    let direct = views.count(where: { places[$0] == nil })
    let staticIndices = 0 ..< staticCaptures.count
    dispatchPageClear(leavesCells: !cells.isEmpty && !staticIndices.isEmpty)
    drawPass(plan,
             staticIndices,
             into: staticAtlas,
             target: depthTarget(for: staticTriangles * direct),
             renderMap: buffers[.renderMapStatic],
             renderRect: buffers[.renderRectStatic],
             alphaTest: true)
    drawCells(plan,
              staticIndices,
              into: staticAtlas,
              list: frame[.clearListStatic],
              args: buffers[.clearArgsStatic],
              renderRect: buffers[.renderRectStatic],
              alphaTest: true)
    let dynamicIndices = staticCaptures.count ..< captures.count
    dispatchPageCopy(leavesCells: !cells.isEmpty && !dynamicIndices.isEmpty)
    drawPass(plan,
             dynamicIndices,
             into: atlas,
             target: depthTarget(for: dynamicTriangles * direct),
             renderMap: buffers[.renderMap],
             renderRect: buffers[.renderRect],
             alphaTest: false)
    drawCells(plan,
              dynamicIndices,
              into: atlas,
              over: staticAtlas,
              list: frame[.clearList],
              args: buffers[.clearArgs],
              renderRect: buffers[.renderRect],
              alphaTest: false)

    return views
  }

  /// Groups the point and spot views that draw to cells of the spill depth, or returns none when the scene is light
  /// enough that its passes never need that depth.
  private func assignCells(_ punctual: [Int],
                           triangles: Int) -> (groups: [[Int]], places: [Int: CellPlace])
  {
    let none: (groups: [[Int]], places: [Int: CellPlace]) = ([], [:])
    guard
      cellShader != 0,
      kernels[.cellResolve].isBuilt,
      kernels[.buildClearList].isBuilt,
      triangles > Self.maxTileTriangles
    else { return none }

    // A light that moves redraws every caster it has, while a still one only redraws what moved, so the moving ones take
    // the cells first.
    let still = punctualHistory.stillFrames
    let ordered = punctual
      .filter { ($0 - Self.punctualViewBase) % Self.lodCount >= Self.punctualLevel }
      .map { (view: $0, still: still[($0 - Self.punctualViewBase) / Self.lodCount]) }
      .sorted { ($0.still, $0.view) < ($1.still, $1.view) }
      .map(\.view)

    // A coarser level covers less, so the views of each level share cells of their own.
    var places: [Int: CellPlace] = [:]
    var groups: [[Int]] = []
    var cell = 0
    var open: [Int: (cell: Int, used: Int)] = [:]
    for view in ordered
    {
      let level = (view - Self.punctualViewBase) % Self.lodCount - Self.punctualLevel
      let perSide = 1 << level
      var share = open[level] ?? (0, perSide * perSide)
      if share.used == perSide * perSide
      {
        guard cell < Self.cellCount * Self.maxCellGroups else { continue }
        share = (cell, 0)
        cell += 1
      }

      let pages = Self.cellPages >> level
      let inGroup = share.cell % Self.cellCount
      let place = CellPlace(group: share.cell / Self.cellCount,
                            x: inGroup % Self.cellsPerSide * Self.cellPages + share.used % perSide * pages,
                            y: inGroup / Self.cellsPerSide * Self.cellPages + share.used / perSide * pages)
      places[view] = place
      if place.group == groups.count { groups.append([]) }
      groups[place.group].append(view)
      share.used += 1
      open[level] = share
    }

    guard
      !groups.isEmpty,
      depthTarget(for: triangles) == spillTarget,
      let p = gl.mapBuffer(frame[.viewCell])
    else { return none }

    let cellOfView = p.assumingMemoryBound(to: Int32.self)
    cellOfView.update(repeating: -1, count: Self.maxViews)
    for (view, place) in places
    {
      cellOfView[view] = place.packed
    }

    gl.unmapBuffer(frame[.viewCell])
    return (groups, places)
  }

  /// Every view, or, once the gpu has reported, the forced views and those with tiles to render.
  private func selectViews(directional: [Cascade],
                           directionalSlots: [Int],
                           punctualViews: Range<Int>,
                           forced: Set<Int>) -> [Int]
  {
    var views = Array(directional.indices) + Array(punctualViews)

    var size: GLsizei = 0
    if
      let raw = gl.computeReadbackLatest(renderViewReadback, size: &size),
      size == GLsizei(Self.maxViews * MemoryLayout<UInt32>.size)
    {
      let published = raw.assumingMemoryBound(to: UInt32.self)
      var dirty = Set<UInt32>()
      for i in 0 ..< Self.maxDirectionalTilemaps where published[i] != .max
        && published[i] & Self.waitingBit == 0
      {
        dirty.insert(published[i] & ~Self.backlogBit)
      }

      // The readback trails the gpu by a few frames, so a backlog only counts as cleared once several reports in a row
      // show none.
      let backlogged = (0 ..< Self.maxViews).contains { published[$0] != .max && published[$0] & Self.backlogBit != 0 }
      backlogClearReports = backlogged ? 0 : min(backlogClearReports + 1, Self.backlogClearedAfter)

      views = directional.indices.filter
      {
        forced.contains(directionalSlots[$0]) ||
          dirty.contains(UInt32(Self.directionalTilemapBase + directionalSlots[$0]))
      }

      // The report is a few frames old, so a view that was idle in it is drawn too when this frame made its face stale.
      // Its stale pages were emptied already, and without a draw they would hold no shadow until the next report.
      views += punctualViews.filter
      { view in
        guard published[view] != .max, published[view] & Self.waitingBit == 0 else { return false }

        return published[view] & Self.idleBit == 0
          || frameFit.staleFaces.contains((view - Self.punctualViewBase) / Self.lodCount)
      }
    }

    return views
  }

  /// A capture of gpu instanced draws has no per draw bounds, so its instances are culled to each run instead.
  private func cullInstances(captures: [OpaquePointer],
                             rects: [GLuint],
                             runs: [[Int]],
                             culled: [Bool],
                             viewProjection: (Int) -> Akari.Matrix4) -> [[Bool]]
  {
    let res = GLsizei(Self.tilemapRes * Self.pageResolution)
    return captures.indices.map
    { i in
      runs.indices.map
      { r in
        guard !culled[i], r < Self.maxInstanceCullRuns else { return false }

        // Each view keeps what it sees of the pages it redraws at its own texel size, and a run spans many times the
        // finest view's scale.
        let matrices = runs[r].map { viewProjection($0).simd }
        let pixelScales = matrices.map
        {
          runs[r][0] < Self.punctualViewBase
            ? Akari.Math.length(SIMD3($0.columns.0.x, $0.columns.1.x, $0.columns.2.x)) * Float(res) / 2
            : .greatestFiniteMagnitude
        }

        let grids = runs[r].map
        {
          Int32($0 < Self.punctualViewBase ? Self.tilemapRes : Self.tilemapRes >> (($0 - Self.punctualViewBase) % Self.lodCount))
        }

        return matrices.withUnsafeBytes
        { views in
          labgl.captureCullInstances(captures[i],
                                     viewProjections: views.baseAddress!.assumingMemoryBound(to: Float.self),
                                     pixelScales: pixelScales,
                                     viewCount: UInt32(matrices.count),
                                     minPixels: Self.instanceMinTexels,
                                     rects: rects[i],
                                     rectIndices: runs[r].map { Int32($0) },
                                     rectGrids: grids,
                                     slot: UInt32(r + 1)) != 0
        }
      }
    }
  }

  private func drawPass(_ plan: DrawPlan,
                        _ indices: Range<Int>,
                        into image: GLuint,
                        target: GLuint,
                        renderMap: GLuint,
                        renderRect: GLuint,
                        alphaTest: Bool)
  {
    let hasDraws = plan.isInstanced(in: nil) || !plan.runs(in: nil).isEmpty
    guard !indices.isEmpty, hasDraws else { return }
    beginAtlasPass(target)
    gl.setShaderBuffer(depthShader,
                       index: 0,
                       buffer: renderMap)
    gl.setShaderImageArgument(depthShader,
                              bufferIndex: 1,
                              texture: image)
    gl.setShaderBuffer(depthShader,
                       index: 4,
                       buffer: frame[.slotOfView])
    drawRuns(plan,
             indices,
             group: nil,
             shader: depthShader,
             renderRect: renderRect,
             alphaTest: alphaTest)
    endAtlasPass()
  }

  /// Draws the point and spot views to their cells with a depth test, then fills their pages with what it kept, or with
  /// the nearer of that and `base`. Every texel reaches its page once, however many casters cover it.
  private func drawCells(_ plan: DrawPlan,
                         _ indices: Range<Int>,
                         into image: GLuint,
                         over base: GLuint? = nil,
                         list: GLuint,
                         args: GLuint,
                         renderRect: GLuint,
                         alphaTest: Bool)
  {
    guard !indices.isEmpty else { return }
    for (group, views) in plan.cells.enumerated()
    {
      let rows = views.compactMap { plan.places[$0].map { $0.y / Self.cellPages + 1 } }.max()
      let spill = cellTarget(rows: rows ?? Self.cellsPerSide)
      beginAtlasPass(spill.target)

      // The views clip to their own cells, and a short target is smaller than the scissor would be.
      gl.disable(GLenum(GL_SCISSOR_TEST))
      gl.enable(GL_DEPTH_TEST)
      gl.depthFunc(GLenum(GL_GREATER))
      gl.depthMask(GLboolean(1))

      // The solid casters go first, so they hide what they can from the ones that need the full shader.
      for shader in plan.splitsSolid ? [
        solidCellShader,
        cellShader,
      ] : [cellShader]
      {
        gl.setShaderVertexBuffer(shader,
                                 index: 9,
                                 buffer: frame[.viewCell])
        gl.setShaderBuffer(shader,
                           index: 4,
                           buffer: frame[.viewCell])
        drawRuns(plan,
                 indices,
                 group: group,
                 shader: shader,
                 renderRect: renderRect,
                 alphaTest: alphaTest)
      }
      endAtlasPass()

      let kernel = kernels[.cellResolve]
      kernel.set(.params, SIMD4<Int32>(Int32(group),
                                       base == nil ? 0 : 1,
                                       0,
                                       0))
      kernel.bind(list, frame[.viewCell])
      kernel.sample(spill.depth, at: 0)
      kernel.image(image,
                   at: 1,
                   format: GLenum(GL_R32UI))

      // Without a base the slot still needs a texture, and the kernel leaves it unread.
      kernel.image(base ?? atlas,
                   at: 2,
                   format: GLenum(GL_R32UI))
      kernel.dispatch(indirect: args)
    }
  }

  private func drawRuns(_ plan: DrawPlan,
                        _ indices: Range<Int>,
                        group: Int?,
                        shader: GLuint,
                        renderRect: GLuint,
                        alphaTest: Bool)
  {
    let res = GLsizei(Self.tilemapRes * Self.pageResolution)
    gl.viewport(x: 0,
                y: 0,
                width: res,
                height: res)
    gl.scissor(x: 0,
               y: 0,
               width: res,
               height: res)
    bindDepthShader(shader,
                    renderRect: renderRect,
                    alphaTest: alphaTest)
    for (r, run) in plan.runs(in: group)
    {
      var transforms: [Float] = []
      var viewports: [Int32] = []
      for view in run
      {
        let viewRes = view < Self.punctualViewBase
          ? Int32(res)
          : Int32((Self.tilemapRes >> ((view - Self.punctualViewBase) % Self.lodCount)) * Self.pageResolution)
        let place = group == nil ? nil : plan.places[view]
        plan.viewProjection(view).withUnsafeFloats { transforms.append(contentsOf: $0) }
        viewports += [
          Int32((place?.x ?? 0) * Self.pageResolution),
          Int32((place?.y ?? 0) * Self.pageResolution),
          viewRes,
          viewRes,
        ]
      }

      setAmplification(shader,
                       transforms: transforms,
                       viewports: viewports,
                       viewBase: Int32(run[0]),
                       count: run.count)
      for i in indices
      {
        if plan.culled[i]
        {
          labgl.capturePlaybackCulled(plan.captures[i],
                                      slot: UInt32(r + Self.cullSlotBase))
        }
        else if plan.instancesCulled[i][r]
        {
          labgl.capturePlaybackInstancesCulled(plan.captures[i],
                                               slot: UInt32(r + 1))
        }
        else { labgl.capturePlaybackIndirectDraws(plan.captures[i]) }
      }

      gl.disableVertexAmplification()
    }

    if plan.isInstanced(in: group)
    {
      drawInstanced(plan,
                    indices,
                    group: group ?? 0,
                    shader: shader,
                    res: res)
    }

    gl.useShader(0)
  }

  private func bindDepthShader(_ shader: GLuint,
                               renderRect: GLuint,
                               alphaTest: Bool)
  {
    gl.useShader(shader)

    // Labgl lays uniforms out in the order they are first set, which is the order of `U`.
    let test: Int32 = (alphaTest && materialAtlas != 0 ? 1 : 0) | (styles != 0 ? 2 : 0)
    gl.setShaderUniform(shader, .viewBase, Int32(0))
    gl.setShaderUniform(shader, .alphaTest, test)
    gl.setShaderUniform(shader, .glassSun, Int32(glassSun ? 1 : 0))
    gl.setShaderUniform(shader, .glassSlots, Int32(bitPattern: glassSlots))
    if test & 1 != 0
    {
      gl.setShaderImageArgument(shader,
                                bufferIndex: 5,
                                texture: materialConstants != 0 ? materialConstants : materialAtlas)
      gl.setShaderImageArgument(shader,
                                bufferIndex: 6,
                                texture: materialAtlas)
    }

    if test & 2 != 0
    {
      gl.setShaderImageArgument(shader,
                                bufferIndex: 7,
                                texture: styles)
    }

    gl.setShaderVertexBuffer(shader,
                             index: 5,
                             buffer: renderRect)
    gl.setShaderVertexBuffer(shader,
                             index: 7,
                             buffer: frame[.viewXf])
    gl.setShaderVertexBuffer(shader,
                             index: 8,
                             buffer: frame[.viewXf])
  }

  private func uploadViewTransforms(_ plan: DrawPlan)
  {
    if let xfPtr = gl.mapBuffer(frame[.viewXf])
    {
      for run in plan.runs
      {
        for view in run
        {
          (xfPtr + view * 64).storeBytes(of: plan.viewProjection(view).simd, as: Akari.Math.Float4x4.self)
        }
      }

      gl.unmapBuffer(frame[.viewXf])
    }
  }

  /// Views culled per instance, with each instance drawing to its own view.
  private func drawInstanced(_ plan: DrawPlan,
                             _ indices: Range<Int>,
                             group: Int,
                             shader: GLuint,
                             res: GLsizei)
  {
    var identity: [Float] = []
    Akari.Matrix4.identity.withUnsafeFloats { identity.append(contentsOf: $0) }

    // A negative view base tells the shader to read each instance's view, starting at the group's own.
    setAmplification(shader,
                     transforms: identity,
                     viewports: [
                       0,
                       0,
                       Int32(res),
                       Int32(res),
                     ],
                     viewBase: Int32(-1 - (plan.cells.isEmpty ? 0 : DrawPlan.start(of: group,
                                                                                   in: plan.cells))),
                     count: 1)
    let list = shader == solidCellShader ? plan.cells.count + group : group
    for i in indices
    {
      gl.setShaderVertexBuffer(shader,
                               index: 8,
                               buffer: culling[i].instanceView)
      labgl.capturePlaybackCulled(plan.captures[i], slot: UInt32(plan.runs.count + list + Self.cullSlotBase))
    }

    gl.disableVertexAmplification()
  }

  /// Groups consecutive directional levels, or one punctual face's lods, into amplified runs.
  private static func buildRuns(_ views: [Int]) -> [[Int]]
  {
    func face(_ view: Int) -> Int
    {
      view < punctualViewBase
        ? -1
        : (view - punctualViewBase) / lodCount
    }

    var runs: [[Int]] = []
    for view in views
    {
      if
        let last = runs.last?.last,
        view == last + 1,
        face(view) == face(last),
        runs[runs.count - 1].count < maxAmplificationViews
      {
        runs[runs.count - 1].append(view)
      }
      else
      {
        runs.append([view])
      }
    }

    return runs
  }

  private func setAmplification(_ shader: GLuint,
                                transforms: [Float],
                                viewports: [Int32],
                                viewBase: Int32,
                                count: Int)
  {
    transforms.withUnsafeBufferPointer
    { buf in
      gl.instanceTransformsData(handle: amplification.views,
                                size: GLsizei(buf.count * MemoryLayout<Float>.size),
                                transforms: buf.baseAddress,
                                cullRadius: 0,
                                usage: GL_STATIC_DRAW)
    }

    viewports.withUnsafeBufferPointer
    { buf in
      gl.instanceViewportsData(handle: amplification.viewports,
                               size: GLsizei(buf.count * MemoryLayout<Int32>.size),
                               viewports: buf.baseAddress,
                               usage: GL_STATIC_DRAW)
    }

    gl.setShaderUniform(shader, .viewBase, viewBase)
    gl.setVertexAmplification(viewsHandle: amplification.views,
                              viewportsHandle: amplification.viewports,
                              count: GLsizei(count))
  }

  private func cullRuns(captures: [OpaquePointer],
                        rects: [GLuint],
                        drawBounds: [DrawBounds?],
                        runs: [[Int]],
                        viewProjection: (Int) -> Akari.Matrix4) -> [Bool]
  {
    let none = [Bool](repeating: false, count: captures.count)
    guard kernels[.cull].isBuilt, runs.count <= Self.maxRuns else { return none }
    var culled = captures.indices.map
    {
      ensureDrawBounds(capture: captures[$0],
                       culling: $0,
                       bounds: drawBounds[$0])
    }

    guard !runs.isEmpty else { return culled }

    guard let viewsPtr = gl.mapBuffer(frame[.runViews]) else { return none }
    let runViews = viewsPtr.assumingMemoryBound(to: Int32.self)
    runViews.update(repeating: -1, count: Self.maxRuns * Self.maxAmplificationViews)
    for (r, run) in runs.enumerated()
    {
      for (k, view) in run.enumerated()
      {
        runViews[r * Self.maxAmplificationViews + k] = Int32(view)
      }
    }

    gl.unmapBuffer(frame[.runViews])

    guard let xfPtr = gl.mapBuffer(frame[.runXf]) else { return none }
    for (r, run) in runs.enumerated()
    {
      for (k, view) in run.enumerated()
      {
        (xfPtr + (r * Self.maxAmplificationViews + k) * 64).storeBytes(of: viewProjection(view).simd,
                                                                       as: Akari.Math.Float4x4.self)
      }
    }

    gl.unmapBuffer(frame[.runXf])

    let kernel = kernels[.cull]
    for (i, (capture, entry)) in zip(captures, culling).enumerated() where culled[i]
    {
      kernel.set(.params, SIMD4<Int32>(Int32(entry.count),
                                       Int32(runs.count),
                                       0,
                                       0))
      kernel.bind(entry.boundsRead,
                  frame[.runViews],
                  frame[.runXf],
                  rects[i],
                  entry.visibility)
      kernel.dispatch((entry.count * runs.count + 63) / 64)

      for r in runs.indices
      {
        guard labgl.captureEncodeCulled(capture,
                                        visibility: entry.visibility,
                                        offset: Int32(r * entry.count * MemoryLayout<UInt32>.size),
                                        slot: UInt32(r + Self.cullSlotBase),
                                        instanceStride: 0) != 0
        else
        {
          culled[i] = false
          break
        }
      }
    }

    return culled
  }

  /// Culls each draw against each group of views, writing its instance count and the view for each instance. The groups
  /// take the replay slots from `slot` on, and follow each other in the lists of views. With `splitsSolid`, the solid
  /// draws take as many slots again after those.
  private func cullPerView(captures: [OpaquePointer],
                           rects: [GLuint],
                           groups: [[Int]],
                           slot: Int,
                           splitsSolid: Bool,
                           viewProjection: (Int) -> Akari.Matrix4) -> Bool
  {
    let lists = splitsSolid ? 2 : 1
    guard
      kernels[.cullPunctual].isBuilt,
      culling.allSatisfy({ $0.instanceView != 0 && $0.count > 0 }),
      slot + groups.count * lists <= Self.maxRuns,
      let viewsPtr = gl.mapBuffer(frame[.punctualViews])
    else { return false }

    let list = viewsPtr.assumingMemoryBound(to: Int32.self)
    for (k, view) in groups.joined().enumerated()
    {
      list[k] = Int32(view)
    }

    gl.unmapBuffer(frame[.punctualViews])

    guard let xfPtr = gl.mapBuffer(frame[.viewXf]) else { return false }
    for view in groups.joined()
    {
      (xfPtr + view * 64).storeBytes(of: viewProjection(view).simd, as: Akari.Math.Float4x4.self)
    }

    gl.unmapBuffer(frame[.viewXf])

    let kernel = kernels[.cullPunctual]
    for (i, (capture, entry)) in zip(captures, culling).enumerated()
    {
      for (group, views) in groups.enumerated()
      {
        let place = slot + group
        kernel.set(.params, SIMD4<Int32>(Int32(entry.count),
                                         Int32(views.count | (splitsSolid ? groups.count << 16 : 0)),
                                         Int32(place * entry.count),
                                         Int32(DrawPlan.start(of: group, in: groups))))
        kernel.bind(entry.boundsRead,
                    frame[.punctualViews],
                    frame[.viewXf],
                    rects[i],
                    entry.visibility,
                    entry.instanceView,
                    splitsSolid ? entry.solid : entry.boundsRead)
        kernel.dispatch((entry.count + 63) / 64)

        for list in 0 ..< lists
        {
          let place = place + list * groups.count
          guard labgl.captureEncodeCulled(capture,
                                          visibility: entry.visibility,
                                          offset: Int32(place * entry.count * MemoryLayout<UInt32>.size),
                                          slot: UInt32(place + Self.cullSlotBase),
                                          instanceStride: UInt32(Self.maxViews)) != 0
          else { return false }
        }
      }
    }

    return true
  }

  /// One culling state per capture drawn, in the same order.
  private func ensureCulling(count: Int)
  {
    while culling.count > count
    {
      for buf in culling.removeLast().buffers where buf != 0
      {
        gl.deleteBuffer(buf)
      }
    }
    while culling.count < count
    {
      culling.append(DrawCulling())
    }
  }

  /// Gives the gpu which draws are solid. When `solid` doesn't line up with the draws, none of them are.
  private func storeSolid(_ solid: [Bool],
                          culling index: Int) -> Bool
  {
    let count = culling[index].count
    let solid = solid.count == count ? solid : [Bool](repeating: false, count: count)
    if culling[index].solid != 0, culling[index].solidDraws == solid { return true }

    // A frame in flight may still read the old buffer.
    if culling[index].solid != 0 { gl.deleteBuffer(culling[index].solid) }
    culling[index].solid = makeBuffer(LGL_BUFFER_COMPUTE_READ | LGL_BUFFER_MAP_WRITE,
                                      UInt32.self,
                                      count: count)
    guard culling[index].solid != 0 else { return false }

    withMappedBuffer(culling[index].solid, as: UInt32.self)
    { p in
      for (draw, isSolid) in solid.enumerated()
      {
        p[draw] = isSolid ? 1 : 0
      }
    }
    culling[index].solidDraws = solid
    return true
  }

  /// `bounds` replaces the capture's own per draw bounds when its draws move.
  private func ensureDrawBounds(capture: OpaquePointer,
                                culling index: Int,
                                bounds override: DrawBounds?) -> Bool
  {
    var entry = culling[index]
    defer { culling[index] = entry }
    entry.movingBounds = 0

    let generation = labgl.captureGeneration(capture)
    if generation != entry.generation
      || capture != entry.capture
      || override != nil
    {
      entry.generation = generation
      entry.capture = capture
      entry.count = 0

      var bounds: UnsafePointer<Float>? = nil
      let count = Int(labgl.captureIndirectDrawBounds(capture, bounds: &bounds))
      guard
        count > 0,
        let bounds
      else { return false }

      if count > entry.capacity
      {
        for buf in entry.buffers where buf != 0
        {
          gl.deleteBuffer(buf)
        }

        entry.bounds = makeBuffer(LGL_BUFFER_COMPUTE_READ | LGL_BUFFER_MAP_WRITE,
                                  Float.self,
                                  count: count * 6)
        entry.visibility = makeBuffer(LGL_BUFFER_COMPUTE_READ | LGL_BUFFER_COMPUTE_WRITE,
                                      UInt32.self,
                                      count: Self.maxRuns * count)
        entry.instanceView = makeBuffer(LGL_BUFFER_COMPUTE_READ | LGL_BUFFER_COMPUTE_WRITE,
                                        UInt32.self,
                                        count: Self.maxViews * count)
        entry.solid = 0
        entry.capacity = count
      }

      guard entry.bounds != 0, entry.visibility != 0 else { return false }

      if case let .buffer(moving) = override
      {
        entry.movingBounds = moving
      }
      else
      {
        guard let p = gl.mapBuffer(entry.bounds) else { return false }

        if case let .values(values) = override, values.count == count * 6
        {
          values.withUnsafeBytes { p.copyMemory(from: $0.baseAddress!, byteCount: $0.count) }
        }
        else
        {
          memcpy(p, bounds, count * 6 * MemoryLayout<Float>.size)
        }

        gl.unmapBuffer(entry.bounds)
      }

      entry.count = count
    }

    return entry.count > 0
  }

  /// Retires every tile to render of the views just drawn, whether a caster covered it or not.
  func retireDrawn(views: [Int])
  {
    guard
      !views.isEmpty,
      kernels[.retireDrawn].isBuilt,
      let p = gl.mapBuffer(frame[.drawnView])
    else { return }

    let drawn = p.assumingMemoryBound(to: Int32.self)
    drawn.update(repeating: 0, count: Self.maxViews)
    for view in views
    {
      drawn[view] = 1
    }

    gl.unmapBuffer(frame[.drawnView])

    let kernel = kernels[.retireDrawn]
    kernel.bind(buffers[.tiles],
                frame[.slotOfView],
                frame[.drawnView],
                buffers[.renderRect],
                buffers[.renderRectStatic])
    kernel.dispatch((Self.maxViews * Self.tilemapRes * Self.tilemapRes + 63) / 64)
  }

  /// Resets the static pages that are about to be redrawn to the far value.
  private func dispatchPageClear(leavesCells: Bool)
  {
    guard
      kernels[.pageClear].isBuilt,
      buildPageList(renderMap: buffers[.renderMapStatic],
                    list: frame[.clearListStatic],
                    args: buffers[.clearArgsStatic])
    else { return }

    kernels[.pageClear].set(.params, SIMD4<Int32>(leavesCells ? 1 : 0,
                                                  0,
                                                  0,
                                                  0))
    kernels[.pageClear].bind(frame[.clearListStatic], frame[.viewCell])
    kernels[.pageClear].image(staticAtlas,
                              at: 0,
                              format: GLenum(GL_R32UI))
    kernels[.pageClear].dispatch(indirect: buffers[.clearArgsStatic])
  }

  /// Seeds every page that is about to be redrawn with its static depth. `leavesCells` leaves out the ones that the
  /// cells fill whole.
  private func dispatchPageCopy(leavesCells: Bool)
  {
    guard
      kernels[.pageCopy].isBuilt,
      buildPageList(renderMap: buffers[.renderMap],
                    list: frame[.clearList],
                    args: buffers[.clearArgs])
    else { return }

    kernels[.pageCopy].set(.params, SIMD4<Int32>(leavesCells ? 1 : 0,
                                                 0,
                                                 0,
                                                 0))
    kernels[.pageCopy].bind(frame[.clearList], frame[.viewCell])
    kernels[.pageCopy].image(staticAtlas,
                             at: 0,
                             format: GLenum(GL_R32UI))
    kernels[.pageCopy].image(atlas,
                             at: 1,
                             format: GLenum(GL_R32UI))
    kernels[.pageCopy].dispatch(indirect: buffers[.clearArgs])
  }

  /// Lists the pages a render map draws into, as the indirect page kernels' z.
  private func buildPageList(renderMap: GLuint,
                             list: GLuint,
                             args: GLuint) -> Bool
  {
    guard
      kernels[.buildClearList].isBuilt,
      list != 0,
      args != 0
    else { return false }

    kernels[.buildClearList].bind(renderMap, list, args)
    kernels[.buildClearList].dispatch((Self.maxViews * Self.tilemapRes * Self.tilemapRes + 63) / 64)
    return true
  }

  private func beginAtlasPass(_ target: GLuint)
  {
    gl.bindRenderTarget(target)

    // The captures turn the depth test back on, so depth left by an earlier pass would reject this one's casters.
    gl.clearDepth(0)
    gl.clear(mask: GLbitfield(GL_DEPTH_BUFFER_BIT))
    gl.disable(GLenum(GL_BLEND))
    gl.disable(GL_CULL_FACE)
    gl.disable(GL_DEPTH_TEST)
    gl.depthMask(GLboolean(0))
    gl.enable(GLenum(GL_SCISSOR_TEST))
  }

  /// Culling stays off, because the static replays take it as they find it and draw both sides of a mesh.
  private func endAtlasPass()
  {
    gl.disable(GLenum(GL_SCISSOR_TEST))
    gl.enable(GL_DEPTH_TEST)
    gl.depthMask(GLboolean(1))
    gl.bindRenderTarget(gl.rootRenderTarget())
  }
}
