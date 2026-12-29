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
import HdAkari
import LabGL
import OpenUSDKit

extension Akari.LabFXEngine
{
  /// The box each prim fills, indexed by prim id, so a ray through glass never lands on a floor past where it ends.
  struct PrimBoxes
  {
    /// Three rows for each prim, which take a place in the world to the box's own space, where it spans -1 to 1. They
    /// are zero for a prim whose box is unknown, which holds every place.
    var rows: [SIMD4<Float>] = []
    var texture: GLuint = 0
    var changed = true
  }

  /// Keeps the box of a mesh that changed.
  func placeBox(_ mesh: Akari.Geom.Recorder.RawMesh)
  {
    let id = Int(mesh.primId)
    guard id >= 0 else { return }

    let box = Self.box(of: mesh)
    if primBoxes.rows.count < (id + 1) * 3
    {
      guard box != nil else { return }
      let lines = id / Self.stylePrimsPerRow + 1
      let missing = lines * Self.stylePrimsPerRow * 3 - primBoxes.rows.count
      primBoxes.rows += [SIMD4<Float>](repeating: .zero, count: missing)
    }

    let rows = box ?? [SIMD4<Float>](repeating: .zero, count: 3)
    guard primBoxes.rows[id * 3 ..< id * 3 + 3] != rows[...] else { return }
    primBoxes.rows.replaceSubrange(id * 3 ..< id * 3 + 3, with: rows)
    primBoxes.changed = true
  }

  /// Returns the rows that take a place in the world into the box of a mesh, or nil when the mesh is drawn in several
  /// places or its points are moved on the GPU.
  private static func box(of mesh: Akari.Geom.Recorder.RawMesh) -> [SIMD4<Float>]?
  {
    guard mesh.instances.isEmpty,
          !mesh.isCopy,
          !mesh.transparent,
          !mesh.refinesOnGPU,
          mesh.skinInfluencesPerPoint == 0,
          !mesh.points.empty() else { return nil }

    var bounds = [Float](repeating: 0, count: 6)
    bounds.withUnsafeMutableBufferPointer { Pixar.HdAkariPointsBounds(mesh.points, $0.baseAddress!) }
    let lo = SIMD3(bounds[0], bounds[1], bounds[2])
    let hi = SIMD3(bounds[3], bounds[4], bounds[5])
    let middle = (lo + hi) * 0.5
    var half = (hi - lo) * 0.5

    let m = mesh.worldMatrix
    let axes = (0 ..< 3).map { SIMD3(m[$0 * 4], m[$0 * 4 + 1], m[$0 * 4 + 2]) }
    let scales = SIMD3(Akari.Math.length(axes[0]), Akari.Math.length(axes[1]), Akari.Math.length(axes[2]))
    let longest = (half * scales).max()
    guard longest > 0, scales.min() > 0, longest.isFinite else { return nil }

    // A flat mesh still gets a box with some depth, since a spot on it is only found to within a small error.
    half = pointwiseMax(half, 0.05 * longest / scales)

    let x = axes[0] * half.x
    let y = axes[1] * half.y
    let z = axes[2] * half.z
    let volume = Akari.Math.dot(x, Akari.Math.cross(y, z))
    guard volume != 0, volume.isFinite else { return nil }

    let center = axes[0] * middle.x + axes[1] * middle.y + axes[2] * middle.z + SIMD3(m[12], m[13], m[14])
    let inverse = [
      Akari.Math.cross(y, z) / volume,
      Akari.Math.cross(z, x) / volume,
      Akari.Math.cross(x, y) / volume,
    ]
    return inverse.map { SIMD4($0, -Akari.Math.dot($0, center)) }
  }

  /// Uploads the boxes when they changed and the scene has glass to look through.
  func syncPrimBoxes()
  {
    defer { setSampler(.primBoxes, primBoxes.texture) }
    guard primBoxes.changed, primBoxes.texture == 0 || !geometry.flags.transparent.isEmpty else { return }
    primBoxes.changed = false

    let width = Self.stylePrimsPerRow * 3
    if primBoxes.rows.isEmpty { primBoxes.rows = [SIMD4<Float>](repeating: .zero, count: width) }
    if primBoxes.texture == 0 { gl.genTextures(count: 1, textures: &primBoxes.texture) }

    gl.bindTexture(target: GL_TEXTURE_2D, texture: primBoxes.texture)
    gl.texParameter(target: GL_TEXTURE_2D,
                    pname: GL_TEXTURE_MIN_FILTER,
                    param: GLint(GL_NEAREST))
    gl.texParameter(target: GL_TEXTURE_2D,
                    pname: GL_TEXTURE_MAG_FILTER,
                    param: GLint(GL_NEAREST))
    gl.texImage2D(target: GL_TEXTURE_2D,
                  level: 0,
                  internalFormat: GL_RGBA32F,
                  width: GLsizei(width),
                  height: GLsizei(primBoxes.rows.count / width),
                  border: 0,
                  format: GL_RGBA,
                  type: GL_FLOAT,
                  pixels: primBoxes.rows)
  }
}
