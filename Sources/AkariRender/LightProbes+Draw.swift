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

extension Akari.LightProbes
{
  /// rasterizes the views into the capture atlas, a run of amplified faces per replay of the scene capture
  func drawCapture(_ captures: [OpaquePointer],
                   views range: Range<Int>,
                   materials: (material: GLuint, color: GLuint, emissive: GLuint, constants: GLuint))
  {
    let projection = Akari.Matrix4.reversedDepth(.perspective(left: -near,
                                                              right: near,
                                                              bottom: -near,
                                                              top: near,
                                                              near: near,
                                                              far: near * 1e6))
    beginPass(captureTarget,
              size: SIMD2(Self.atlasWidth, Self.atlasHeight),
              sunPass: false,
              materials: materials)

    var start = range.lowerBound
    while start < range.upperBound
    {
      let run = start ..< min(start + Akari.ShadowAtlas.maxAmplificationViews, range.upperBound)
      var transforms: [Float] = []
      var rects: [Int32] = []
      for view in run
      {
        let face = Self.faces[view % 6]
        let eye = probePosition(view / 6)
        let viewMatrix = Akari.Matrix4.lookAt(eye: eye,
                                              target: eye + face.forward,
                                              up: face.up)
        (projection * viewMatrix).withUnsafeFloats { transforms.append(contentsOf: $0) }
        let rect = faceRect(view)
        rects += [rect.x, rect.y, rect.z, rect.w]
      }

      setAmplification(transforms: transforms,
                       viewports: rects,
                       count: run.count)
      setCaptureViews(transforms)
      for capture in captures
      {
        labgl.capturePlaybackIndirectDraws(capture)
      }

      gl.disableVertexAmplification()
      start = run.upperBound
    }

    endPass()
  }

  /// an orthographic sun depth map over the whole scene.
  func drawSunMap(_ captures: [OpaquePointer],
                  sceneBounds: (min: SIMD3<Float>, max: SIMD3<Float>),
                  direction: SIMD3<Float>,
                  materials: (material: GLuint, color: GLuint, emissive: GLuint, constants: GLuint))
  {
    let center = (sceneBounds.min + sceneBounds.max) * 0.5
    let extent = sceneBounds.max - sceneBounds.min
    let radius = max((extent * extent).sum().squareRoot() * 0.5, 1e-3)
    let dir = Akari.Matrix.normalize(direction)
    let up: SIMD3<Float> = abs(dir.y) > 0.99 ? SIMD3(1, 0, 0) : SIMD3(0, 1, 0)
    let view = Akari.Matrix4.lookAt(eye: center + dir * (radius * 2),
                                    target: center,
                                    up: up)
    let projection = Akari.Matrix4.reversedDepth(.ortho(left: -radius,
                                                        right: radius,
                                                        bottom: -radius,
                                                        top: radius,
                                                        near: radius,
                                                        far: radius * 3))
    sunMatrix = projection * view
    sunTexelWorld = 2 * radius / Float(Self.sunResolution)
    sunDepthPerWorld = 1 / (2 * radius)

    clear(sunMap,
          width: Self.sunResolution,
          height: Self.sunResolution,
          format: GLenum(GL_R32F))
    beginPass(sunTarget,
              size: SIMD2(Self.sunResolution, Self.sunResolution),
              sunPass: true,
              materials: materials)
    var transform: [Float] = []
    sunMatrix.withUnsafeFloats { transform.append(contentsOf: $0) }
    setAmplification(transforms: transform,
                     viewports: [
                       0,
                       0,
                       Int32(Self.sunResolution),
                       Int32(Self.sunResolution),
                     ],
                     count: 1)
    setCaptureViews(transform)
    for capture in captures
    {
      labgl.capturePlaybackIndirectDraws(capture)
    }

    gl.disableVertexAmplification()
    endPass()
  }

  /// returns the sky view directions spread evenly over the hemisphere around up
  static func skyDirections(up: SIMD3<Float>) -> [SIMD3<Float>]
  {
    let n = Akari.Matrix.normalize(up)
    let side = Akari.Matrix.normalize(Akari.Matrix.cross(abs(n.x) < 0.9 ? SIMD3<Float>(1, 0, 0) : SIMD3<Float>(0, 1, 0), n))
    let other = Akari.Matrix.cross(n, side)
    return (0 ..< skyViews).map
    { i in
      // even steps in height are even steps in solid angle, the golden angle keeps neighbors apart
      let height = 1 - (Float(i) + 0.5) / Float(skyViews)
      let ring = (1 - height * height).squareRoot()
      let angle = Float(i) * 2.399963
      return n * height + (side * cos(angle) + other * sin(angle)) * ring
    }
  }

  /// orthographic depth over the whole scene from each sky direction, a tile apiece
  func drawSkyMaps(_ captures: [OpaquePointer],
                   sceneBounds: (min: SIMD3<Float>, max: SIMD3<Float>),
                   up: SIMD3<Float>,
                   materials: (material: GLuint, color: GLuint, emissive: GLuint, constants: GLuint))
  {
    let center = (sceneBounds.min + sceneBounds.max) * 0.5
    let extent = sceneBounds.max - sceneBounds.min
    let radius = max((extent * extent).sum().squareRoot() * 0.5, 1e-3)
    let projection = Akari.Matrix4.reversedDepth(.ortho(left: -radius,
                                                        right: radius,
                                                        bottom: -radius,
                                                        top: radius,
                                                        near: radius,
                                                        far: radius * 3))
    skyTexelWorld = 2 * radius / Float(Self.skyTile)
    skyDepthPerWorld = 1 / (2 * radius)

    let directions = Self.skyDirections(up: up)
    var transforms: [Float] = []
    var table: [Float] = []
    for dir in directions
    {
      let lookUp = abs(Akari.Matrix.dot(dir, Akari.Matrix.normalize(up))) > 0.99 ? SIMD3<Float>(1, 0, 0) : up
      let view = Akari.Matrix4.lookAt(eye: center + dir * (radius * 2),
                                      target: center,
                                      up: lookUp)
      var floats: [Float] = []
      (projection * view).withUnsafeFloats { floats.append(contentsOf: $0) }
      transforms += floats
      table += floats + [dir.x, dir.y, dir.z, 0]
    }

    gl.bindTexture(target: GL_TEXTURE_2D, texture: skyViewTable)
    gl.texSubImage2D(target: GL_TEXTURE_2D,
                     level: 0,
                     xOffset: 0,
                     yOffset: 0,
                     width: 5,
                     height: GLsizei(Self.skyViews),
                     format: GL_RGBA,
                     type: GL_FLOAT,
                     pixels: table)
    gl.bindTexture(target: GL_TEXTURE_2D, texture: 0)

    clear(skyMap,
          width: Self.skyResolution,
          height: Self.skyResolution,
          format: GLenum(GL_R32F))
    beginPass(skyTarget,
              size: SIMD2(Self.skyResolution, Self.skyResolution),
              sunPass: true,
              materials: materials)
    var start = 0
    while start < directions.count
    {
      let run = start ..< min(start + Akari.ShadowAtlas.maxAmplificationViews, directions.count)
      var rects: [Int32] = []
      for view in run
      {
        rects += [
          Int32((view % Self.skyPerRow) * Self.skyTile),
          Int32((view / Self.skyPerRow) * Self.skyTile),
          Int32(Self.skyTile),
          Int32(Self.skyTile),
        ]
      }

      let runTransforms = Array(transforms[run.lowerBound * 16 ..< run.upperBound * 16])
      setAmplification(transforms: runTransforms,
                       viewports: rects,
                       count: run.count)
      setCaptureViews(runTransforms)
      for capture in captures
      {
        labgl.capturePlaybackIndirectDraws(capture)
      }

      gl.disableVertexAmplification()
      start = run.upperBound
    }

    endPass()
  }

  /// shades each sphere probe lit by `lights` alone with bounce light from `sh`, so the baked layers sum to the probes lit by everything
  func bakeSpheres(_ lighting: Lighting,
                   lights: LightLayers,
                   environment: GLuint,
                   sh: GLuint,
                   into atlas: GLuint)
  {
    guard !layout.spheres.isEmpty, atlas != 0 else { return }
    let base = kernels[.sphereBase]
    let groups = (Self.octResolution + 2 + 15) / 16
    setUniforms(base,
                lighting,
                param: 0,
                lights: lights)
    base.image(atlas,
               at: 0,
               format: GLenum(GL_RGBA16F))
    base.sample(sphereInfo, at: 1)
    bindScene(base,
              environment: environment,
              sh: sh)
    base.dispatch(groups, groups, layout.spheres.count)

    // the filter is a fixed weighted sum, so filtering layers then summing equals filtering the sum and a color change never refilters
    let filter = kernels[.sphereFilter]
    for level in 1 ..< Self.octLevels
    {
      let levelGroups = ((Self.octResolution >> level) + 2 + 15) / 16
      setUniforms(filter, lighting, param: Float(level))
      filter.image(atlas,
                   at: 0,
                   format: GLenum(GL_RGBA16F))
      filter.dispatch(levelGroups, levelGroups, layout.spheres.count)
    }
  }

  /// bakes every bounce of the probes lit by `lights` alone into `target`.
  func bakeLayer(_ lighting: Lighting,
                 lights: LightLayers,
                 environment: GLuint,
                 bounces: Int,
                 into target: GLuint)
  {
    clear(bounceScratch[1],
          width: Self.shTextureSize.x,
          height: Self.shTextureSize.y)
    let project = kernels[.project]
    let passes = max(bounces, 0) + 1
    var source = bounceScratch[1]
    for pass in 0 ..< passes
    {
      let output = pass == passes - 1 ? target : bounceScratch[pass % 2]
      setUniforms(project,
                  lighting,
                  param: 0,
                  lights: lights)
      project.image(output,
                    at: 0,
                    format: GLenum(GL_RGBA16F))
      project.image(sphereInfo,
                    at: 1,
                    format: GL_RGBA32F)
      bindScene(project,
                environment: environment,
                sh: source)
      project.dispatch(layout.probeCount)
      source = output
    }
  }

  /// combines the baked layers into the probes the resolve samples.
  func combineLayers(sunA: GLuint,
                     sunB: GLuint,
                     blend: Float,
                     sunScale: SIMD3<Float>,
                     skyTint: SIMD3<Float>,
                     into target: GLuint,
                     sky: GLuint? = nil,
                     local: GLuint? = nil,
                     size: SIMD2<Int>? = nil)
  {
    let size = size ?? Self.shTextureSize
    let kernel = kernels[.combine]
    kernel.set(.skyTint, SIMD4(skyTint, 1))
    kernel.set(.sunColor, SIMD4(sunScale, 1))
    kernel.set(.value, SIMD4(blend,
                             0,
                             0,
                             0))
    kernel.image(target,
                 at: 0,
                 format: GLenum(GL_RGBA16F))
    kernel.sample(sky ?? skyLayer, at: 1)
    kernel.sample(sunA, at: 2)
    kernel.sample(sunB, at: 3)
    kernel.sample(local ?? localLayer, at: 4)
    kernel.dispatch((size.x + 15) / 16, (size.y + 15) / 16)
  }

  func clear(_ texture: GLuint,
             width: Int,
             height: Int,
             format: GLenum = GLenum(GL_RGBA16F))
  {
    let kernel = kernels[.clear]
    kernel.set(.value, SIMD4<Float>(repeating: 0))
    kernel.image(texture,
                 at: 0,
                 format: format)
    kernel.dispatch((width + 15) / 16, (height + 15) / 16)
  }

  private func bindScene(_ kernel: Akari.ComputeKernel,
                         environment: GLuint,
                         sh: GLuint)
  {
    kernel.sample(captureTextures[0], at: 2)
    kernel.sample(captureTextures[1], at: 3)
    kernel.sample(captureTextures[2], at: 4)
    kernel.sample(environment, at: 5)
    kernel.sample(sunMap, at: 6)
    kernel.sample(sh, at: 7)
  }

  /// every relight kernel shares `U` fields set in declaration order.
  private func setUniforms(_ kernel: Akari.ComputeKernel,
                           _ lighting: Lighting,
                           param: Float,
                           lights: LightLayers = .all)
  {
    kernel.set(.sunMatrix, sunMatrix)
    kernel.set(.sun, SIMD4(lighting.sunDirection, lighting.sunHeight))
    kernel.set(.sky, SIMD4(lighting.zUp ? 1 : 0,
                           lighting.iblEnabled ? 1 : 0,
                           near,
                           0))
    kernel.set(.sunColor, lighting.sunColor)
    kernel.set(.sunMap, SIMD4(Float(Self.sunResolution),
                              sunTexelWorld,
                              sunDepthPerWorld,
                              0))
    kernel.set(.gridMin, SIMD4(layout.gridMin, Float(layout.volumeCount)))
    kernel.set(.gridMax, SIMD4(layout.gridMax, Float(layout.spheres.count)))
    kernel.set(.gridSize, SIMD4(SIMD3<Float>(layout.dims), layout.normalBias))
    let lightCount = min(lighting.lights.count / 2, 4)
    for i in 0 ..< 4
    {
      kernel.set(.lightPos, index: i, i < lightCount ? lighting.lights[i * 2] : .zero)
    }

    for i in 0 ..< 4
    {
      kernel.set(.lightColor, index: i, i < lightCount ? lighting.lights[i * 2 + 1] : .zero)
    }

    kernel.set(.params, SIMD4(Float(lightCount),
                              param,
                              Float(lights.rawValue),
                              0))
    kernel.set(.skyTint, SIMD4(lighting.skyTint, 1))
  }

  /// uploads the run's projections for the combined instanced entry point
  private func setCaptureViews(_ transforms: [Float])
  {
    guard
      captureViewXf != 0,
      let ptr = gl.mapBuffer(captureViewXf)
    else { return }
    transforms.withUnsafeBytes
    {
      UnsafeMutableRawPointer(ptr).copyMemory(from: $0.baseAddress!, byteCount: $0.count)
    }

    gl.unmapBuffer(captureViewXf)
    gl.setShaderVertexBuffer(captureShader,
                             index: 4,
                             buffer: captureViewXf)
  }

  private func setAmplification(transforms: [Float],
                                viewports: [Int32],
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

    gl.setVertexAmplification(viewsHandle: amplification.views,
                              viewportsHandle: amplification.viewports,
                              count: GLsizei(count))
  }

  private func beginPass(_ target: GLuint,
                         size: SIMD2<Int>,
                         sunPass: Bool,
                         materials: (material: GLuint, color: GLuint, emissive: GLuint, constants: GLuint))
  {
    gl.bindRenderTarget(target)

    // the depth left by the last draw into this target would otherwise load and reject the same scene drawn again
    gl.clearDepth(0)
    gl.clear(mask: GLbitfield(GL_DEPTH_BUFFER_BIT))
    gl.disable(GLenum(GL_BLEND))
    gl.disable(GL_CULL_FACE)
    gl.enable(GL_DEPTH_TEST)
    gl.depthFunc(GLenum(GL_GREATER))
    gl.depthMask(GLboolean(1))
    gl.enable(GLenum(GL_SCISSOR_TEST))
    gl.viewport(x: 0,
                y: 0,
                width: GLsizei(size.x),
                height: GLsizei(size.y))
    gl.scissor(x: 0,
               y: 0,
               width: GLsizei(size.x),
               height: GLsizei(size.y))

    gl.useShader(captureShader)
    gl.setShaderUniform(captureShader, .mode, SIMD4<Float>(sunPass ? 1 : 0,
                                                           0,
                                                           0,
                                                           0))
    gl.setShaderImageArgument(captureShader,
                              bufferIndex: 0,
                              texture: materials.material)
    gl.setShaderImageArgument(captureShader,
                              bufferIndex: 1,
                              texture: materials.color)
    gl.setShaderImageArgument(captureShader,
                              bufferIndex: 4,
                              texture: materials.emissive)
    gl.setShaderImageArgument(captureShader,
                              bufferIndex: 5,
                              texture: materials.constants != 0 ? materials.constants : materials.material)
  }

  private func endPass()
  {
    gl.useShader(0)
    gl.disable(GLenum(GL_SCISSOR_TEST))
    gl.enable(GL_CULL_FACE)
    gl.bindRenderTarget(gl.rootRenderTarget())
  }
}
