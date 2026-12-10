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
import simd

extension Akari.ShadowAtlas
{
  /// what one draw of the atlas renders, the runs each capture plays, and how it's culled to them.
  private struct DrawPlan
  {
    var captures: [OpaquePointer]
    var runs: [[Int]]
    var culled: [Bool]
    var instancesCulled: [[Bool]]
    var instanced: Bool
    var viewProjection: (Int) -> Akari.Matrix4
  }

  /// the forced views and those the gpu reported tiles for, static captures redraw only stale static pages, which seed the dynamic draws
  func drawViews(staticCaptures: [OpaquePointer],
                 dynamicCaptures: [OpaquePointer],
                 dynamicDrawBounds: [[Float]?],
                 directional: [Cascade],
                 directionalSlots: [Int],
                 punctualFaces: [[PunctualFace]],
                 forced: Set<Int>) -> [Int]
  {
    let captures = staticCaptures + dynamicCaptures
    let rects = staticCaptures.map { _ in buffers[.renderRectStatic] } + dynamicCaptures.map { _ in buffers[.renderRect] }
    let drawBounds: [[Float]?] = staticCaptures.map { _ in nil } + dynamicDrawBounds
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

    // draws each mesh once per shadow view it lands in, or into every view of a group when that isn't possible
    let bounded = captures.indices.map
    {
      ensureDrawBounds(capture: captures[$0],
                       culling: $0,
                       bounds: drawBounds[$0])
    }
    var runs: [[Int]] = []
    var culled = [Bool](repeating: true, count: captures.count)
    var instanced = bounded.allSatisfy(\.self)
      && cullPerView(captures: captures,
                     rects: rects,
                     views: views,
                     slot: 0,
                     viewProjection: viewProjection)
    if !instanced
    {
      runs = Self.buildRuns(views.filter { $0 < Self.punctualViewBase })
      culled = cullRuns(captures: captures,
                        rects: rects,
                        drawBounds: drawBounds,
                        runs: runs,
                        viewProjection: viewProjection)
      instanced = culled.allSatisfy(\.self)
        &&
        !punctualSelected.isEmpty
        &&
        cullPerView(captures: captures,
                    rects: rects,
                    views: punctualSelected,
                    slot: runs.count,
                    viewProjection: viewProjection)
      if !instanced, !punctualSelected.isEmpty
      {
        runs += Self.buildRuns(punctualSelected)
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

    // every run's cull of a capture runs as one pass.
    for capture in captures
    {
      labgl.captureFlushInstanceCulls(capture)
    }

    let plan = DrawPlan(captures: captures,
                        runs: runs,
                        culled: culled,
                        instancesCulled: instancesCulled,
                        instanced: instanced,
                        viewProjection: viewProjection)
    dispatchPageClear()
    drawPass(plan,
             0 ..< staticCaptures.count,
             into: staticAtlas,
             renderMap: buffers[.renderMapStatic],
             renderRect: buffers[.renderRectStatic],
             alphaTest: true)
    dispatchPageCopy()
    drawPass(plan,
             staticCaptures.count ..< captures.count,
             into: atlas,
             renderMap: buffers[.renderMap],
             renderRect: buffers[.renderRect],
             alphaTest: false)

    return views
  }

  /// every view, or once the gpu has reported, the forced ones and those with tiles to render.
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

      // the readback trails the gpu by a few frames, so a backlog only counts as cleared once several reports in a row show none
      let backlogged = (0 ..< Self.maxViews).contains { published[$0] != .max && published[$0] & Self.backlogBit != 0 }
      backlogClearReports = backlogged ? 0 : min(backlogClearReports + 1, Self.backlogClearedAfter)

      views = directional.indices.filter
      {
        forced.contains(directionalSlots[$0]) ||
          dirty.contains(UInt32(Self.directionalTilemapBase + directionalSlots[$0]))
      }

      views += punctualViews.filter { published[$0] != .max && published[$0] & Self.waitingBit == 0 }
    }

    return views
  }

  /// a capture of gpu instanced draws has no per draw bounds, its instances are culled to each run instead.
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

        // each view keeps what it sees of the pages it redraws at its own texel size, a run spans many times the finest's scale.
        let matrices = runs[r].map { viewProjection($0).simd }
        let pixelScales = matrices.map
        {
          runs[r][0] < Self.punctualViewBase
            ? simd_length(SIMD3($0.columns.0.x, $0.columns.1.x, $0.columns.2.x)) * Float(res) / 2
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
                        renderMap: GLuint,
                        renderRect: GLuint,
                        alphaTest: Bool)
  {
    guard !indices.isEmpty else { return }
    let res = GLsizei(Self.tilemapRes * Self.pageResolution)
    beginAtlasPass()
    gl.viewport(x: 0,
                y: 0,
                width: res,
                height: res)
    gl.scissor(x: 0,
               y: 0,
               width: res,
               height: res)
    bindDepthShader(into: image,
                    renderMap: renderMap,
                    renderRect: renderRect,
                    alphaTest: alphaTest)
    uploadViewTransforms(plan)
    for (r, run) in plan.runs.enumerated()
    {
      var transforms: [Float] = []
      var viewports: [Int32] = []
      for view in run
      {
        let viewRes = view < Self.punctualViewBase
          ? Int32(res)
          : Int32((Self.tilemapRes >> ((view - Self.punctualViewBase) % Self.lodCount)) * Self.pageResolution)
        plan.viewProjection(view).withUnsafeFloats { transforms.append(contentsOf: $0) }
        viewports += [
          0,
          0,
          viewRes,
          viewRes,
        ]
      }

      setAmplification(transforms: transforms,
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

    if plan.instanced
    {
      drawInstanced(plan, indices, res: res)
    }

    gl.useShader(0)
    endAtlasPass()
  }

  private func bindDepthShader(into image: GLuint,
                               renderMap: GLuint,
                               renderRect: GLuint,
                               alphaTest: Bool)
  {
    gl.useShader(depthShader)
    gl.setShaderBuffer(depthShader,
                       index: 0,
                       buffer: renderMap)
    gl.setShaderImageArgument(depthShader,
                              bufferIndex: 1,
                              texture: image)

    // labgl lays uniforms out in first set order, the order of `U`
    let test: Int32 = (alphaTest && materialAtlas != 0 ? 1 : 0) | (styles != 0 ? 2 : 0)
    gl.setShaderUniform(depthShader, .viewBase, Int32(0))
    gl.setShaderUniform(depthShader, .alphaTest, test)
    gl.setShaderUniform(depthShader, .glassSun, Int32(glassSun ? 1 : 0))
    gl.setShaderUniform(depthShader, .glassSlots, Int32(bitPattern: glassSlots))
    if test & 1 != 0
    {
      gl.setShaderImageArgument(depthShader,
                                bufferIndex: 5,
                                texture: materialConstants != 0 ? materialConstants : materialAtlas)
      gl.setShaderImageArgument(depthShader,
                                bufferIndex: 6,
                                texture: materialAtlas)
    }

    if test & 2 != 0
    {
      gl.setShaderImageArgument(depthShader,
                                bufferIndex: 7,
                                texture: styles)
    }

    gl.setShaderBuffer(depthShader,
                       index: 4,
                       buffer: frame[.slotOfView])
    gl.setShaderVertexBuffer(depthShader,
                             index: 5,
                             buffer: renderRect)
    gl.setShaderVertexBuffer(depthShader,
                             index: 7,
                             buffer: frame[.viewXf])
    gl.setShaderVertexBuffer(depthShader,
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
          (xfPtr + view * 64).storeBytes(of: plan.viewProjection(view).simd, as: simd_float4x4.self)
        }
      }

      gl.unmapBuffer(frame[.viewXf])
    }
  }

  /// views culled per instance, each instance drawing to its own view.
  private func drawInstanced(_ plan: DrawPlan,
                             _ indices: Range<Int>,
                             res: GLsizei)
  {
    var identity: [Float] = []
    Akari.Matrix4.identity.withUnsafeFloats { identity.append(contentsOf: $0) }
    setAmplification(transforms: identity,
                     viewports: [
                       0,
                       0,
                       Int32(res),
                       Int32(res),
                     ],
                     viewBase: -1,
                     count: 1)
    for i in indices
    {
      gl.setShaderVertexBuffer(depthShader,
                               index: 8,
                               buffer: culling[i].instanceView)
      labgl.capturePlaybackCulled(plan.captures[i], slot: UInt32(plan.runs.count + Self.cullSlotBase))
    }

    gl.disableVertexAmplification()
  }

  /// groups consecutive directional levels or one punctual face's lods into amplified runs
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

  private func setAmplification(transforms: [Float],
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

    gl.setShaderUniform(depthShader, .viewBase, viewBase)
    gl.setVertexAmplification(viewsHandle: amplification.views,
                              viewportsHandle: amplification.viewports,
                              count: GLsizei(count))
  }

  private func cullRuns(captures: [OpaquePointer],
                        rects: [GLuint],
                        drawBounds: [[Float]?],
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
                                                                       as: simd_float4x4.self)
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
      kernel.bind(entry.bounds,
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

  /// culls each draw against `views`, writing its instance count and the view for each instance.
  private func cullPerView(captures: [OpaquePointer],
                           rects: [GLuint],
                           views: [Int],
                           slot: Int,
                           viewProjection: (Int) -> Akari.Matrix4) -> Bool
  {
    guard
      kernels[.cullPunctual].isBuilt,
      culling.allSatisfy({ $0.instanceView != 0 && $0.count > 0 }),
      slot < Self.maxRuns,
      let viewsPtr = gl.mapBuffer(frame[.punctualViews])
    else { return false }

    let list = viewsPtr.assumingMemoryBound(to: Int32.self)
    for (k, view) in views.enumerated()
    {
      list[k] = Int32(view)
    }

    gl.unmapBuffer(frame[.punctualViews])

    guard let xfPtr = gl.mapBuffer(frame[.viewXf]) else { return false }
    for view in views
    {
      (xfPtr + view * 64).storeBytes(of: viewProjection(view).simd, as: simd_float4x4.self)
    }

    gl.unmapBuffer(frame[.viewXf])

    let kernel = kernels[.cullPunctual]
    for (i, (capture, entry)) in zip(captures, culling).enumerated()
    {
      kernel.set(.params, SIMD4<Int32>(Int32(entry.count),
                                       Int32(views.count),
                                       Int32(slot * entry.count),
                                       0))
      kernel.bind(entry.bounds,
                  frame[.punctualViews],
                  frame[.viewXf],
                  rects[i],
                  entry.visibility,
                  entry.instanceView)
      kernel.dispatch((entry.count + 63) / 64)

      guard labgl.captureEncodeCulled(capture,
                                      visibility: entry.visibility,
                                      offset: Int32(slot * entry.count * MemoryLayout<UInt32>.size),
                                      slot: UInt32(slot + Self.cullSlotBase),
                                      instanceStride: UInt32(Self.maxViews)) != 0
      else { return false }
    }

    return true
  }

  /// one culling state per capture drawn, in the same order.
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

  /// `bounds` replaces the capture's own per draw bounds when its draws move.
  private func ensureDrawBounds(capture: OpaquePointer,
                                culling index: Int,
                                bounds override: [Float]?) -> Bool
  {
    var entry = culling[index]
    defer { culling[index] = entry }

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
        entry.capacity = count
      }

      guard
        entry.bounds != 0,
        entry.visibility != 0,
        let p = gl.mapBuffer(entry.bounds)
      else { return false }

      if let override, override.count == count * 6
      {
        override.withUnsafeBytes { p.copyMemory(from: $0.baseAddress!, byteCount: $0.count) }
      }
      else
      {
        memcpy(p, bounds, count * 6 * MemoryLayout<Float>.size)
      }

      gl.unmapBuffer(entry.bounds)
      entry.count = count
    }

    return entry.count > 0
  }

  /// retires every tile to render of the views just drawn, covered by a caster or not.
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

  /// resets the static pages about to be redrawn to the far value.
  private func dispatchPageClear()
  {
    guard
      kernels[.pageClear].isBuilt,
      buildPageList(renderMap: buffers[.renderMapStatic],
                    list: frame[.clearListStatic],
                    args: buffers[.clearArgsStatic])
    else { return }

    kernels[.pageClear].bind(frame[.clearListStatic])
    kernels[.pageClear].image(staticAtlas,
                              at: 0,
                              format: GLenum(GL_R32UI))
    kernels[.pageClear].dispatch(indirect: buffers[.clearArgsStatic])
  }

  /// seeds every page about to be redrawn with its static depth.
  private func dispatchPageCopy()
  {
    guard
      kernels[.pageCopy].isBuilt,
      buildPageList(renderMap: buffers[.renderMap],
                    list: frame[.clearList],
                    args: buffers[.clearArgs])
    else { return }

    kernels[.pageCopy].bind(frame[.clearList])
    kernels[.pageCopy].image(staticAtlas,
                             at: 0,
                             format: GLenum(GL_R32UI))
    kernels[.pageCopy].image(atlas,
                             at: 1,
                             format: GLenum(GL_R32UI))
    kernels[.pageCopy].dispatch(indirect: buffers[.clearArgs])
  }

  /// lists the pages a render map draws into, as the indirect page kernels' z.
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

  private func beginAtlasPass()
  {
    gl.bindRenderTarget(atlasTarget)
    gl.disable(GLenum(GL_BLEND))
    gl.disable(GL_CULL_FACE)
    gl.disable(GL_DEPTH_TEST)
    gl.depthMask(GLboolean(0))
    gl.enable(GLenum(GL_SCISSOR_TEST))
  }

  private func endAtlasPass()
  {
    gl.disable(GLenum(GL_SCISSOR_TEST))
    gl.enable(GL_CULL_FACE)
    gl.enable(GL_DEPTH_TEST)
    gl.depthMask(GLboolean(1))
    gl.bindRenderTarget(gl.rootRenderTarget())
  }
}
