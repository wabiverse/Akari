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
import HdAkari
import HydraKit
import LabGL

extension Akari.Geom.Deformer
{
  /// Uploads this frame's points and matrices and deforms them on the GPU. Returns the bounds, along with each mesh's
  /// caster bounds and keys.
  public func update(_ meshes: [Akari.Geom.Recorder.RawMesh]) -> (bounds: (min: SIMD3<Float>, max: SIMD3<Float>)?,
                                                                  casterBounds: [Float], casterKeys: [UInt64])
  {
    castsShadow = []
    glassBounds = []
    glassTints = []
    glassRevisions = []
    glassRows = []
    hasTexturedGlass = false
    guard
      cornerCount > 0,
      !buffers.points.isEmpty
    else { return (nil, [], []) }

    let given = Set(meshes.lazy.map(\.key))
    let hidden = Set(self.meshes.lazy.map(\.key).filter { !given.contains($0) })
    if hidden != undrawn, let capture
    {
      undrawn = hidden
      labgl.captureClear(capture)
      buffers.vertices = record(into: capture,
                                vertexCount: vertexCount,
                                indices: arrays.indices)
      if let shadowCapture
      {
        labgl.captureClear(shadowCapture)
        recordShadow(into: shadowCapture)
      }

      hasHistory = false
    }

    cursor = (cursor + 1) % Self.ring
    guard
      let pointPtr = gl.mapBuffer(buffers.points[cursor])?.assumingMemoryBound(to: Float.self),
      let xfPtr = gl.mapBuffer(buffers.transforms[cursor])?.assumingMemoryBound(to: Float.self)
    else { return (nil, [], []) }
    let palettePtr = buffers.palettes.isEmpty ? nil : gl.mapBuffer(buffers.palettes[cursor])?.assumingMemoryBound(to: Float.self)
    let cagePtr = buffers.cages.isEmpty ? nil : gl.mapBuffer(buffers.cages[cursor])?.assumingMemoryBound(to: Float.self)

    let indexOf = Dictionary(meshes.indices.map { (meshes[$0].key, $0) }, uniquingKeysWith: { a, _ in a })
    var casterBounds: [Float] = []
    var casterKeys: [UInt64] = []
    casterBounds.reserveCapacity(self.meshes.count * 6)
    var lo = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
    var hi = -lo
    let laidOutCount = self.meshes.count
    if written.count != Self.ring * laidOutCount
    {
      written = [UInt64](repeating: .max, count: Self.ring * laidOutCount)
      pointBounds = [Float](repeating: 0, count: laidOutCount * 6)
    }

    // Fresh vertices or a new layout hold nothing yet, so every mesh deforms.
    if deformKeys.count != laidOutCount || !hasHistory
    {
      deformKeys = [UInt64](repeating: 0, count: laidOutCount)
      unchanged = [Int](repeating: 0, count: laidOutCount)
    }
    if collapsed.count != laidOutCount { collapsed = [Bool](repeating: false, count: laidOutCount) }

    let isFresh = deformKeys.allSatisfy { $0 == 0 }
    var deforms = [Bool](repeating: true, count: laidOutCount)

    // A mesh deforms when what its vertices come from changed in this update or the one before. The second pass sets
    // its previous positions to its current ones, and after that it would only write the same vertices again.
    let note =
    { (index: Int, key: UInt64) in
      if isFresh || self.deformKeys[index] != key
      {
        self.deformKeys[index] = key
        self.unchanged[index] = 0
      }
      else { self.unchanged[index] += 1 }

      deforms[index] = self.unchanged[index] < 2
    }

    let glassPtr = buffers.glassDraws.isEmpty ? nil : gl.mapBuffer(buffers.glassDraws[cursor])?.assumingMemoryBound(to: UInt32.self)
    var draw = 0
    drawBounds.removeAll(keepingCapacity: true)
    drawBounded.removeAll(keepingCapacity: true)
    glassDrawIndices.removeAll(keepingCapacity: true)
    drawPrims.removeAll(keepingCapacity: true)
    var local = [Float](repeating: 0, count: 6)
    let shares = Dictionary(meshes.lazy.filter { $0.strandPoints > 1 }.map { ($0.key, self.strandShare($0)) },
                            uniquingKeysWith: { a, _ in a })
    turnedTo = (eye, pixelSize)

    // Copies a mesh's points into this ring slot only when the slot holds an older revision of them.
    let upload =
    { (index: Int, revision: UInt64, copy: (UnsafeMutablePointer<Float>) -> Void) in
      let slot = self.cursor * laidOutCount + index
      self.pointBounds.withUnsafeMutableBufferPointer
      { cached in
        let bounds = cached.baseAddress! + index * 6
        if self.written[slot] != revision
        {
          copy(bounds)
          self.written[slot] = revision
        }

        local.withUnsafeMutableBufferPointer { $0.baseAddress!.update(from: bounds, count: 6) }
      }
    }

    for (index, laidOut) in self.meshes.enumerated()
    {
      let drawn = !undrawn.contains(laidOut.key)

      // A mesh that was laid out but not given this frame collapses to a point, so it draws nothing. One that is scaled
      // down to almost nothing goes the same way, since that is how an animation hides a mesh, and so do the strands
      // that hair does without from afar.
      let share = shares[laidOut.key] ?? .all
      let isThinnedOut = laidOut.strands.map { !share.reaches($0.firstRank) } ?? false
      guard let i = indexOf[laidOut.key], !isThinnedOut, !isVanished(meshes[i])
      else
      {
        collapsed[index] = true
        if drawn
        {
          glassPtr?[draw] = 0
          drawPrims.append(-1)
          drawBounds += Self.nowhere

          // Collapsed to a point, it draws nothing anywhere.
          drawBounded.append(true)
          draw += 1
        }

        (xfPtr + index * Self.xfStride).update(repeating: 0, count: Self.xfStride)
        xfPtr[index * Self.xfStride + 37] = 1
        note(index, Self.vertexKey(xfPtr + index * Self.xfStride, seed: 1))
        continue
      }

      let drawIndex = drawn ? draw : -1
      if drawn
      {
        glassPtr?[draw] = meshes[i].transparent ? 1 : 0
        if meshes[i].transparent { glassDrawIndices.append(draw) }
        drawPrims.append(meshes[i].primId)
        draw += 1
      }

      if laidOut.jointCount > 0, let palettePtr, meshes[i].skinPalette.count == laidOut.jointCount * 12
      {
        meshes[i].skinPalette.withUnsafeBufferPointer
        {
          (palettePtr + laidOut.jointBase * 12).update(from: $0.baseAddress!, count: $0.count)
        }

        local = meshes[i].skinBounds
      }
      else if laidOut.cageCount > 0, let cagePtr, meshes[i].cagePoints.size() == laidOut.cageCount
      {
        // A refined mesh uploads only its cage, and the subdivide kernel builds its points from it.
        upload(index, meshes[i].dataRevision)
        { Pixar.HdAkariCopyPoints(meshes[i].cagePoints, cagePtr + laidOut.cageBase * 3, $0) }
      }
      else if let strands = laidOut.strands, strands.strands.lowerBound > 0
      {
        // The first part of some hair uploads the points of all of it, and its bounds are still in `local`.
      }
      else
      {
        // Its palette changed size since the layout, so relay out rather than skin with the old one.
        if laidOut.jointCount > 0 { relayout = true }
        upload(index, meshes[i].dataRevision)
        { Pixar.HdAkariCopyPoints(meshes[i].points, pointPtr + laidOut.pointBase * 3, $0) }
      }

      let xf = xfPtr + index * Self.xfStride
      let m = meshes[i].worldMatrix
      for k in 0 ..< 16
      {
        xf[k] = m[k]
      }

      for k in 0 ..< 9
      {
        xf[16 + k] = meshes[i].normalMatrix[k]
      }

      xf[25] = Float(meshes[i].primId)

      let (wlo, whi) = Self.placed(local, by: m)
      let assemble = assembly[meshes[i].primId] ?? SIMD4(1, 0, 0, 0)
      let size = assemblySize[meshes[i].primId] ?? -0.4
      let center = size < 0 ? (wlo + whi) * 0.5 : SIMD3(assemble.y, assemble.z, assemble.w)
      xf[26] = assemble.x
      xf[27] = center.x
      xf[28] = center.y
      xf[29] = center.z
      xf[30] = abs(size)
      xf[31] = zUp ? 1 : 0
      xf[32] = eye.x
      xf[33] = eye.y
      xf[34] = eye.z
      xf[35] = Float(laidOut.cornerBase / 3)
      xf[36] = Float(laidOut.cornerCount / 3)
      // Half way to hidden, the mesh draws but has no previous positions to move from.
      xf[37] = collapsed[index] ? 0.5 : 0
      collapsed[index] = false
      xf[38] = Self.shading(meshes[i])

      // A mesh that keeps a vertex per corner counts each triangle's corners from here.
      xf[39] = Float(laidOut.vertexBase % 3)
      if let strands = laidOut.strands
      {
        writeStrands(strands,
                     of: laidOut,
                     share: share,
                     into: xf)
      }

      var seed = meshes[i].dataRevision &+ 2
      if laidOut.jointCount > 0
      {
        for value in meshes[i].skinPalette
        {
          seed = (seed ^ UInt64(value.bitPattern)) &* 1_099_511_628_211
        }
      }

      note(index, Self.vertexKey(xf, seed: seed))
      casterBounds += [
        wlo.x,
        wlo.y,
        wlo.z,
        whi.x,
        whi.y,
        whi.z,
      ]
      if drawIndex >= 0
      {
        drawBounds += [
          wlo.x,
          wlo.y,
          wlo.z,
          whi.x,
          whi.y,
          whi.z,
        ]
        drawBounded.append(assemble.x >= 0.9999)
      }

      // Read this from this frame's mesh, since a material edit can make it glass. A glowing shell is a light and casts
      // no tinted light.
      if meshes[i].transparent, !meshes[i].emitter
      {
        glassBounds.append((wlo, whi))
        glassTints.append(SIMD4(meshes[i].color, meshes[i].opacity))
        glassRevisions.append(meshes[i].dataRevision)

        // An untextured material's uv is minus one past its constants row.
        let u = meshes[i].uvs.size() > 0 ? meshes[i].uvs[0][0] : 0
        if u < 0 { glassRows.insert(Int(-u + 0.5) - 1) }
        else { hasTexturedGlass = true }
      }
      lo = pointwiseMin(lo, wlo)
      hi = pointwiseMax(hi, whi)

      var key = (14_695_981_039_346_656_037 ^ meshes[i].dataRevision) &* 1_099_511_628_211
      for value in m
      {
        key = (key ^ UInt64(value.bitPattern)) &* 1_099_511_628_211
      }

      casterKeys.append(key)
      castsShadow.append(!meshes[i].emitter)
    }

    gl.unmapBuffer(buffers.points[cursor])
    gl.unmapBuffer(buffers.transforms[cursor])
    if glassPtr != nil
    {
      gl.unmapBuffer(buffers.glassDraws[cursor])
      glassDraws = buffers.glassDraws[cursor]
    }
    if palettePtr != nil { gl.unmapBuffer(buffers.palettes[cursor]) }
    if cagePtr != nil { gl.unmapBuffer(buffers.cages[cursor]) }

    dispatch(runs(of: deforms))
    return (lo.x <= hi.x ? (lo, hi) : nil, casterBounds, casterKeys)
  }

  /// Hashes the transform row that a mesh deforms with on top of `seed`. The eye is included only for hair and while
  /// the mesh assembles, since only then does it turn toward the eye.
  static func vertexKey(_ xf: UnsafeMutablePointer<Float>,
                        seed: UInt64) -> UInt64
  {
    var key = (14_695_981_039_346_656_037 ^ seed) &* 1_099_511_628_211
    let turns = xf[26] < 0.9999 || xf[38] > 4.5
    for k in 0 ..< xfStride where turns
      || k < 32
      || k > 34
    {
      key = (key ^ UInt64(xf[k].bitPattern)) &* 1_099_511_628_211
    }

    return key
  }

  /// Groups the laid out meshes that deform into runs of neighbors, since each run is one range in every buffer. Hair
  /// gets runs of its own, since it has no faces to work normals out from.
  func runs(of deforms: [Bool]) -> [Range<Int>]
  {
    var runs: [Range<Int>] = []
    var start: Int?
    for (index, deforms) in deforms.enumerated()
    {
      if let first = start, (meshes[first].strands == nil) != (meshes[index].strands == nil)
      {
        runs.append(first ..< index)
        start = nil
      }
      if deforms, start == nil { start = index }
      if !deforms, let first = start
      {
        runs.append(first ..< index)
        start = nil
      }
    }

    if let first = start { runs.append(first ..< deforms.count) }
    return runs
  }

  /// Marks the draws whose bounds reach into the camera's slightly widened frustum, followed by the same marks for only
  /// the draws that are glass, which start `glassOffset` bytes in. Returns nil when there are none, so replays draw
  /// exactly as before.
  public func cameraVisibility(_ viewProjection: Akari.Matrix4) -> (buffer: GLuint, glassOffset: Int)?
  {
    let count = drawBounds.count / 6
    guard count > 0, drawBounded.count == count else { return nil }

    if buffers.cameraDraws.isEmpty { buffers.cameraDraws = [GLuint](repeating: 0, count: Self.ring) }
    if count > cameraCapacity
    {
      for i in 0 ..< Self.ring
      {
        if buffers.cameraDraws[i] != 0 { gl.deleteBuffer(buffers.cameraDraws[i]) }
        buffers.cameraDraws[i] = gl.createBuffer(usage: LGL_BUFFER_COMPUTE_READ | LGL_BUFFER_MAP_WRITE,
                                                 sizeBytes: GLsizei(2 * count * MemoryLayout<UInt32>.size))
      }

      cameraCapacity = count
    }

    cameraCursor = (cameraCursor + 1) % Self.ring
    let buffer = buffers.cameraDraws[cameraCursor]
    guard buffer != 0, let mask = gl.mapBuffer(buffer)?.assumingMemoryBound(to: UInt32.self) else { return nil }

    let margin: Float = 1.02
    let matrix = viewProjection.simd
    for draw in 0 ..< count
    {
      let b = draw * 6
      let lo = SIMD3(drawBounds[b], drawBounds[b + 1], drawBounds[b + 2])
      let hi = SIMD3(drawBounds[b + 3], drawBounds[b + 4], drawBounds[b + 5])

      // A box is outside when all eight of its corners are past the same plane.
      var outside = [Int](repeating: 0, count: 6)
      for corner in 0 ..< 8
      {
        let point = SIMD4(corner & 1 != 0 ? hi.x : lo.x,
                          corner & 2 != 0 ? hi.y : lo.y,
                          corner & 4 != 0 ? hi.z : lo.z,
                          1)
        let p = matrix * point
        let w = p.w * margin
        if p.x < -w { outside[0] += 1 }
        if p.x > w { outside[1] += 1 }
        if p.y < -w { outside[2] += 1 }
        if p.y > w { outside[3] += 1 }
        if p.z < -w { outside[4] += 1 }
        if p.z > w { outside[5] += 1 }
      }

      let culled = drawBounded[draw] && outside.contains(8)
      mask[draw] = culled ? 0 : 1
      mask[count + draw] = 0
    }

    for draw in glassDrawIndices where draw < count
    {
      mask[count + draw] = mask[draw]
    }

    gl.unmapBuffer(buffer)
    return (buffer, count * MemoryLayout<UInt32>.size)
  }

  /// Deforms only the meshes in `runs`, running each kernel over the slice of its buffer that those meshes own.
  private func dispatch(_ runs: [Range<Int>])
  {
    guard !runs.isEmpty else { return }

    let spans = runs.map
    { run in
      let isHair = meshes[run.lowerBound].strands != nil
      let first = meshes[run.lowerBound]
      let last = meshes[run.upperBound - 1]
      return (isHair: isHair,
              points: first.pointBase ..< last.pointBase + last.pointCount,
              faces: first.cornerBase / 3 ..< (last.cornerBase + last.cornerCount) / 3,
              vertices: first.vertexBase ..< last.vertexBase + last.vertexCount,
              stencils: first.stencilBase ..< last.stencilBase + last.stencilRows)
    }

    if !arrays.stencilTargets.isEmpty, !buffers.cages.isEmpty
    {
      kernels[.subdivide].bind(buffers.stencilTargets,
                               buffers.stencilStarts,
                               buffers.stencilIndices,
                               buffers.stencilWeights,
                               buffers.cages[cursor],
                               buffers.points[cursor])
      for span in spans
      {
        run(kernels[.subdivide], over: span.stencils)
      }
    }

    if jointCount > 0
    {
      kernels[.skin].bind(buffers.skinRanges,
                          buffers.skinWeights,
                          buffers.palettes[cursor],
                          buffers.restPoints,
                          buffers.points[cursor])
      for span in spans
      {
        run(kernels[.skin], over: span.points)
      }
    }

    kernels[.face].bind(buffers.faces, buffers.points[cursor], buffers.faceNormals)
    for span in spans where !span.isHair
    {
      run(kernels[.face], over: span.faces)
    }

    kernels[.point].bind(buffers.faceStart,
                         buffers.faceList,
                         buffers.faceNormals,
                         buffers.pointNormals,
                         buffers.pointMesh,
                         buffers.transforms[cursor])
    for span in spans where !span.isHair
    {
      run(kernels[.point], over: span.points)
    }

    kernels[.emit].bind(buffers.corners,
                        buffers.uvs,
                        buffers.points[cursor],
                        buffers.pointNormals,
                        buffers.faceNormals,
                        buffers.pointMesh,
                        buffers.transforms[cursor],
                        buffers.vertices,
                        buffers.cornerNormals,
                        buffers.restNormals,
                        buffers.faceStart,
                        buffers.faceList)
    for span in spans
    {
      run(kernels[.emit],
          over: span.vertices,
          flag: hasHistory)
    }

    hasHistory = true
    settled = false

    guard buffers.shadowVertices != 0 else { return }
    kernels[.shadow].bind(buffers.points[cursor],
                          buffers.pointMesh,
                          buffers.transforms[cursor],
                          buffers.shadowVertices)
    for span in spans
    {
      run(kernels[.shadow], over: span.points)
    }

    shadowPieces.isStale = true
  }

  /// Runs `kernel` once for each index in `range`.
  private func run(_ kernel: Akari.ComputeKernel,
                   over range: Range<Int>,
                   flag: Bool = false)
  {
    guard !range.isEmpty else { return }

    kernel.set(.params, SIMD4<Int32>(Int32(range.upperBound),
                                     flag ? 1 : 0,
                                     Int32(range.lowerBound),
                                     0))
    kernel.dispatch((range.count + 63) / 64)
  }

  /// Records one draw per mesh, or the given draws, against a vertex buffer that compute fills, and returns that
  /// buffer. The capture takes it and the index buffer when they are unmapped.
  func record(into capture: OpaquePointer,
              vertexCount: Int,
              indices indexData: [Int32],
              draws: [Range<Int>]? = nil) -> GLuint
  {
    let stride = Akari.Geom.Batch.vertexStride
    let vertices = gl.createBuffer(usage: LGL_BUFFER_VERTEX | LGL_BUFFER_COMPUTE_WRITE | LGL_BUFFER_MAP_WRITE
      | LGL_BUFFER_CAPTURE_ADOPT,
      sizeBytes: GLsizei(max(vertexCount, 1) * stride))
    let indices = gl.createBuffer(usage: LGL_BUFFER_INDEX | LGL_BUFFER_MAP_WRITE | LGL_BUFFER_CAPTURE_ADOPT,
                                  sizeBytes: GLsizei(max(indexData.count, 1) * 4))
    guard vertices != 0, indices != 0 else { return 0 }
    if let p = gl.mapBuffer(indices)
    {
      indexData.withUnsafeBytes { p.copyMemory(from: $0.baseAddress!, byteCount: $0.count) }
    }

    gl.bindTexture(target: GL_TEXTURE_2D, texture: 0)
    labgl.captureStart(capture)
    _ = gl.mapBuffer(vertices)
    gl.unmapBuffer(vertices)
    gl.unmapBuffer(indices)

    gl.enable(GL_DEPTH_TEST)
    gl.depthFunc(GLenum(GL_GREATER))
    gl.disable(GL_CULL_FACE)
    gl.frontFace(GL_CCW)

    gl.bindBuffer(target: GL_ARRAY_BUFFER, buffer: vertices)
    gl.bindBuffer(target: GL_ELEMENT_ARRAY_BUFFER, buffer: indices)
    gl.enableClientState(GL_VERTEX_ARRAY)
    gl.enableClientState(GL_COLOR_ARRAY)
    gl.enableClientState(GL_TEXTURE_COORD_ARRAY)
    gl.enableClientState(GL_NORMAL_ARRAY)
    let floatBytes = MemoryLayout<Float>.stride
    gl.vertexPointer(size: 4,
                     type: GL_FLOAT,
                     stride: GLsizei(stride),
                     pointer: .init(bitPattern: 0 * floatBytes))
    gl.colorPointer(size: 4,
                    type: GL_FLOAT,
                    stride: GLsizei(stride),
                    pointer: .init(bitPattern: 4 * floatBytes))
    gl.texCoordPointer(size: 2,
                       type: GL_FLOAT,
                       stride: GLsizei(stride),
                       pointer: .init(bitPattern: 8 * floatBytes))
    gl.normalPointer(type: GL_FLOAT,
                     stride: GLsizei(stride),
                     pointer: .init(bitPattern: 10 * floatBytes))

    // The real bounds arrive each frame. These only keep the capture from scanning.
    let unbounded: [Float] = [-1e30, -1e30, -1e30, 1e30, 1e30, 1e30]
    let whole = meshes.lazy
      .filter { !self.undrawn.contains($0.key) }
      .map { $0.cornerBase ..< $0.cornerBase + $0.cornerCount }
    for corners in draws ?? Array(whole)
    {
      unbounded.withUnsafeBufferPointer { labgl.captureNextDrawBounds($0.baseAddress!) }
      gl.drawElements(mode: GL_TRIANGLES,
                      count: Int32(corners.count),
                      type: GL_UNSIGNED_INT,
                      indices: .init(bitPattern: corners.lowerBound * 4))
    }

    gl.disableClientState(GL_NORMAL_ARRAY)
    gl.disableClientState(GL_TEXTURE_COORD_ARRAY)
    gl.disableClientState(GL_COLOR_ARRAY)
    gl.disableClientState(GL_VERTEX_ARRAY)
    gl.bindBuffer(target: GL_ARRAY_BUFFER, buffer: 0)
    gl.bindBuffer(target: GL_ELEMENT_ARRAY_BUFFER, buffer: 0)
    labgl.captureStop()
    return vertices
  }

  /// The largest scale of a mesh that can count as hidden, and the largest size in meters it can have on stage.
  private static let vanishedScale: Float = 5e-4
  private static let vanishedSize: Float = 0.002

  /// Whether a mesh is scaled down so far that nothing of it can be seen, which animations do to hide it.
  private func isVanished(_ mesh: Akari.Geom.Recorder.RawMesh) -> Bool
  {
    let scale = Akari.LabFXEngine.maxScale(mesh.worldMatrix, 0)
    guard scale <= Self.vanishedScale else { return false }

    return unscaledSize(mesh) * scale * metersPerUnit <= Self.vanishedSize
  }

  /// The diagonal of a mesh in its own space. Reading it goes over every point, so it is kept until the points change.
  private func unscaledSize(_ mesh: Akari.Geom.Recorder.RawMesh) -> Float
  {
    if mesh.skinBounds.count == 6 { return Self.diagonal(mesh.skinBounds) }
    if let known = unscaledSizes[mesh.key], known.revision == mesh.dataRevision { return known.size }

    var bounds = [Float](repeating: 0, count: 6)
    bounds.withUnsafeMutableBufferPointer { Pixar.HdAkariPointsBounds(mesh.points, $0.baseAddress!) }
    let size = Self.diagonal(bounds)
    unscaledSizes[mesh.key] = (mesh.dataRevision, size)
    return size
  }

  private static func diagonal(_ bounds: [Float]) -> Float
  {
    Akari.Math.length(SIMD3(bounds[3] - bounds[0], bounds[4] - bounds[1], bounds[5] - bounds[2]))
  }

  /// Returns the first of any meshes that share an id.
  static func unique(_ meshes: [Akari.Geom.Recorder.RawMesh]) -> [Akari.Geom.Recorder.RawMesh]
  {
    var seen = Set<UInt64>()
    return meshes.filter { seen.insert($0.key).inserted }
  }

  /// Zeroes the motion once for a frame in which nothing deformed.
  public func settle()
  {
    guard !settled, hasHistory, kernels[.settle].isBuilt, buffers.vertices != 0, vertexCount > 0 else { return }
    settled = true
    setCount(kernels[.settle], vertexCount)
    kernels[.settle].bind(buffers.vertices)
    kernels[.settle].dispatch((vertexCount + 63) / 64)
  }

  private func setCount(_ kernel: Akari.ComputeKernel,
                        _ count: Int,
                        flag: Bool = false)
  {
    kernel.set(.params, SIMD4<Int32>(Int32(count),
                                     flag ? 1 : 0,
                                     0,
                                     0))
  }

  /// Releases everything except `vertices`, which the capture owns and frees when it is cleared.
  func releaseBuffers()
  {
    for buffer in [
      buffers.faces,
      buffers.corners,
      buffers.uvs,
      buffers.faceStart,
      buffers.faceList,
      buffers.pointMesh,
      buffers.faceNormals,
      buffers.pointNormals,
      buffers.cornerNormals,
      buffers.restNormals,
      buffers.restPoints,
      buffers.skinRanges,
      buffers.skinWeights,
      buffers.stencilTargets,
      buffers.stencilStarts,
      buffers.stencilIndices,
      buffers.stencilWeights,
    ]
      + buffers.points + buffers.transforms + buffers.palettes + buffers.cages + buffers.glassDraws + buffers.cameraDraws where buffer != 0
    {
      gl.deleteBuffer(buffer)
    }

    buffers.faces = 0
    buffers.corners = 0
    buffers.uvs = 0
    buffers.faceStart = 0
    buffers.faceList = 0
    buffers.pointMesh = 0
    buffers.faceNormals = 0
    buffers.pointNormals = 0
    buffers.cornerNormals = 0
    buffers.restNormals = 0
    buffers.points = []
    buffers.transforms = []
    buffers.vertices = 0
    buffers.shadowVertices = 0
    shadowPieces.releaseBuffers()
    buffers.restPoints = 0
    buffers.skinRanges = 0
    buffers.skinWeights = 0
    buffers.palettes = []
    buffers.stencilTargets = 0
    buffers.stencilStarts = 0
    buffers.stencilIndices = 0
    buffers.stencilWeights = 0
    buffers.cages = []
    buffers.glassDraws = []
    glassDraws = 0
    written = []
    deformKeys = []
    buffers.cameraDraws = []
    cameraCapacity = 0
    pointCount = 0
    faceCount = 0
    cornerCount = 0
    vertexCount = 0
    jointCount = 0
    cagePointCount = 0
    capacities = [:]
  }

  func ensureKernels() -> Bool
  {
    if kernels.isEmpty
    {
      kernels = .precompile()
      _ = kernels.wait()
    }

    return kernels.allBuilt
  }
}
