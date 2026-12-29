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
import LabFX
import LabGL

public extension Akari
{
  /// What the viewport outlines.
  struct Selection
  {
    /// For each prim id, the object its outline groups it into, or `0` when it is unselected.
    public var labels: [Int32]

    /// The outlined copies of each instanced mesh that is only outlined in part, by its prim id.
    public var instances: [Int32: [Int]]

    /// Outlines every prim, and `labels` only splits it into objects.
    public var all: Bool

    /// The color as rgba in the 0 to 1 range.
    public var color: SIMD4<Float>

    /// The width in pixels.
    public var width: Int32

    public init(labels: [Int32],
                instances: [Int32: [Int]] = [:],
                all: Bool,
                color: SIMD4<Float>,
                width: Int32)
    {
      self.labels = labels
      self.instances = instances
      self.all = all
      self.color = color
      self.width = width
    }
  }
}

extension Akari.LabFXEngine
{
  /// The selection outline, drawn like an overlay.
  struct Outline
  {
    var labels: [Int32] = []
    var instances: [Int32: [Int]] = [:]
    var texture: GLuint = 0
    var textureWidth = 0
    var all = false
    var passesActive = true

    /// The selected meshes, rerecorded when the selection or one of them changes.
    var capture: LabGLCaptureBuffer?
    let recorder = Akari.Geom.Recorder(keepsTopology: false)
    var batch = BatchSummary()
    var recordedIDs: Set<UInt64> = []

    /// Whether any selected prim is animated, so the mask also needs the animated capture.
    var selectsAnimated = false
    var needsRecord = true
    var projection = Akari.Matrix4.identity
    var sceneProjection = Akari.Matrix4.identity
    var view = Akari.Matrix4.identity
  }

  static let outlinePassNames: [Pass] = [
    .outlineMask,
    .outlineEdge,
    .outlineSpan,
    .outline,
  ]

  /// The texture the outline passes leave the final image in.
  var outlinedTexture: GLuint
  {
    guard outline.passesActive else { return runtime.texture(.tonemap, named: .tonemap) }

    return runtime.texture(.outline, named: .outline)
  }

  func createOutlineCapture() -> Bool
  {
    guard let capture = labgl.captureCreate() else { return false }

    outline.capture = capture
    runtime.setPassCallback(.drawOutlineMask,
                            callback: akariOutlineMaskCallback,
                            userdata: Unmanaged.passUnretained(self).toOpaque())
    return true
  }

  /// Uploads the selection's labels when they changed, and toggles the outline passes.
  func updateOutline(_ selection: Akari.Selection?,
                     view: Akari.Matrix4,
                     projection: Akari.Matrix4,
                     sceneProjection: Akari.Matrix4)
  {
    if (selection != nil) != outline.passesActive
    {
      outline.passesActive = selection != nil
      outline.needsRecord = true
      setPasses(Self.outlinePassNames, active: outline.passesActive)
    }

    guard let selection else { return }

    if outline.texture == 0
      || selection.labels != outline.labels
      || selection.all != outline.all
    {
      uploadOutlineLabels(selection.labels)
      outline.all = selection.all
      outline.needsRecord = true
    }

    if selection.instances != outline.instances
    {
      outline.instances = selection.instances
      outline.needsRecord = true
    }

    outline.view = view
    outline.projection = Akari.Matrix4.reversedDepth(projection)
    outline.sceneProjection = Akari.Matrix4.reversedDepth(sceneProjection)

    setSampler(.outlineLabels, outline.texture)
    setVector(.outline, SIMD4(0,
                              Float(outline.textureWidth),
                              Float(selection.labels.count),
                              Float(selection.width)))
    setVector(.outlineColor, selection.color)
  }

  /// Rerecords the selected static meshes when the selection or what is static changes. Animated ones draw from the
  /// deformed capture.
  func recordOutline(changed: [Akari.Geom.Recorder.RawMesh],
                     removed: [UInt64])
  {
    guard let capture = outline.capture, outline.passesActive else { return }
    guard !outline.all
    else
    {
      outline.needsRecord = false
      return
    }

    func isSelected(_ primId: Int32) -> Bool
    {
      Int(primId) < outline.labels.count
        && primId >= 0
        && outline.labels[Int(primId)] > 0
    }

    guard
      outline.needsRecord
      || changed.contains(where: { isSelected($0.primId) })
      || removed.contains(where: outline.recordedIDs.contains)
    else { return }

    let ids = Set(geometry.primIds.compactMap
    { key, primId in
      isSelected(primId) && !geometry.animated.contains(key) ? key : nil
    })
    outline.selectsAnimated = geometry.animated.contains { key in geometry.primIds[key].map(isSelected) ?? false }
    guard outline.needsRecord || ids != outline.recordedIDs else { return }

    // The outline capture draws with the plain mesh path, so instances are expanded.
    let selected = ids.compactMap { geometry.meshes[$0] }.flatMap
    { mesh in
      mesh.instances.isEmpty ? [mesh] : Self.expandInstances(mesh, only: outline.instances[mesh.primId])
    }

    outline.needsRecord = false
    outline.recordedIDs = ids

    // A reframe building in the background may still be writing the static recorder's cache.
    geometry.view.reframing?.done.wait()
    outline.batch = recordBatch(selected,
                                into: capture,
                                recorder: outline.recorder,
                                reusing: [geometry.staticRecorder])
  }

  func releaseOutline()
  {
    if outline.texture != 0
    {
      gl.deleteTextures(count: 1, textures: &outline.texture)
    }

    if let capture = outline.capture
    {
      labgl.captureDestroy(capture)
    }

    outline = Outline()
  }

  fileprivate func drawOutlineMask()
  {
    let captures = outline.all ? geometry.captures
      : [
        outline.batch.isEmpty ? nil : outline.capture,
        // The animated capture holds every animated mesh, so it is only drawn when one of them is selected.
        geometry.dynamicBatch.isEmpty || !outline.selectsAnimated ? nil : geometry.dynamicCapture,
      ].compactMap(\.self)
    guard !captures.isEmpty else { return }

    // Overlays drawn before this one, like the probe bake progress, leave their own matrices loaded.
    gl.matrixMode(GL_PROJECTION)
    gl.loadMatrix(outline.projection.m)
    gl.matrixMode(GL_MODELVIEW)
    gl.loadMatrix(outline.view.m)
    for capture in captures
    {
      labgl_capturePlaybackIndirect(capture)
    }

    gl.matrixMode(GL_PROJECTION)
    gl.loadMatrix(outline.sceneProjection.m)
    gl.matrixMode(GL_MODELVIEW)
  }

  private func uploadOutlineLabels(_ labels: [Int32])
  {
    outline.labels = labels

    let count = max(labels.count, 1)
    let width = min(count, 4096)
    let height = (count + width - 1) / width
    var pixels = [Float](repeating: 0, count: width * height)
    for (index, label) in labels.enumerated()
    {
      pixels[index] = Float(label)
    }

    if outline.texture == 0
    {
      gl.genTextures(count: 1, textures: &outline.texture)
      gl.bindTexture(target: GL_TEXTURE_2D, texture: outline.texture)
      gl.texParameter(target: GL_TEXTURE_2D,
                      pname: GL_TEXTURE_MIN_FILTER,
                      param: GLint(GL_NEAREST))
      gl.texParameter(target: GL_TEXTURE_2D,
                      pname: GL_TEXTURE_MAG_FILTER,
                      param: GLint(GL_NEAREST))
    }

    gl.bindTexture(target: GL_TEXTURE_2D, texture: outline.texture)

    pixels.withUnsafeBufferPointer
    { buffer in
      gl.texImage2D(target: GL_TEXTURE_2D,
                    level: 0,
                    internalFormat: GLint(GL_R32F),
                    width: GLsizei(width),
                    height: GLsizei(height),
                    border: 0,
                    format: GLenum(GL_RED),
                    type: GL_FLOAT,
                    pixels: buffer.baseAddress)
    }

    gl.bindTexture(target: GL_TEXTURE_2D, texture: 0)
    outline.textureWidth = width
  }
}

/// `Runtime.setPassCallback` takes a plain c function pointer.
private func akariOutlineMaskCallback(_ userdata: UnsafeMutableRawPointer?,
                                      _: Int32,
                                      _: Int32)
{
  guard let userdata else { return }
  Unmanaged<Akari.LabFXEngine>.fromOpaque(userdata).takeUnretainedValue().drawOutlineMask()
}
