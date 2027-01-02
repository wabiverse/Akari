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

import Foundation
import HdAkari
import HydraKit

extension Kraken.Layout
{
  /// Rebuilds each selected mesh as clean quads that follow its shape and sharp edges, off the main thread, as one undo
  /// step.
  func remesh(faces: Int,
              mirror: Kraken.MirrorAxes = Kraken.MirrorAxes())
  {
    var options = Kraken.Remesh.Options()
    options.faces = faces
    options.mirror = mirror
    remesh(options: options)
  }

  /// Rebuilds the meshes at `paths`, or the selection when nil, with every remesh option, and reports what each became.
  func remesh(options: Kraken.Remesh.Options,
              paths asked: [String]? = nil,
              then done: (@MainActor @Sendable ([(path: String, stats: Kraken.Remesh.Stats)]) -> Void)? = nil)
  {
    let paths = asked ?? selection
    guard !paths.isEmpty
    else
    {
      done?([])
      return
    }

    status = "Remeshing"
    // strokes that still wait to be written belong to the surface that is remeshed
    sculpt.flush(now: true)
    let time = hydra.currentTimeCode
    onStage
    { [self] stage in
      var inputs: [(path: String, points: [Float], counts: [Int32], indices: [Int32])] = []
      for path in paths where Kraken.SceneEdit.isMesh(stage, path)
      {
        let mesh = Kraken.SceneEdit.mesh(stage, path, time)
        if mesh.valid, !mesh.counts.isEmpty { inputs.append((path, mesh.points, mesh.counts, mesh.indices)) }
      }

      guard !inputs.isEmpty
      else
      {
        DispatchQueue.main.async
        { [weak self] in
          self?.status = "Remesh needs a selected mesh"
          done?([])
        }
        return
      }

      let meshes = inputs
      DispatchQueue.global(qos: .userInitiated).async
      { [self] in
        let built = meshes.map
        { input in
          (path: input.path, result: Kraken.Remesh.run(points: input.points,
                                                       counts: input.counts,
                                                       indices: input.indices,
                                                       options: options))
        }

        let results = built.compactMap { b in b.result.map { (path: b.path, result: $0) } }
        let failed = built.count - results.count

        DispatchQueue.main.async
        { [self] in
          guard !results.isEmpty
          else
          {
            status = "Remesh found nothing to rebuild"
            done?([])
            return
          }

          checkpoint("Remesh")
          onStage
          { [self] stage in
            for (path, result) in results
            {
              let points = result.points.flatMap { [$0.x, $0.y, $0.z] }
              let sharpness = [Float](repeating: 10, count: result.sharp.count / 2)
              Kraken.Modifiers.clearSession(stage, path)
              Kraken.SceneEdit.setMesh(stage,
                                       path,
                                       points,
                                       result.counts,
                                       result.indices,
                                       creases: result.sharp,
                                       creaseSharpness: sharpness,
                                       sharp: result.sharp)
              Kraken.Modifiers.sync(stage, path, time)
            }

            let summary = results.map
            { r in
              "\(r.result.stats.inputTriangles) tris to \(r.result.stats.quads) quads in "
                + String(format: "%.1f s", r.result.stats.seconds)
            }
            .joined(separator: ", ")
            for r in results
            {
              print("remesh \(r.path): \(r.result.stats)")
            }

            DispatchQueue.main.async
            { [weak self] in
              guard let self else { return }

              status = "Remeshed " + summary + (failed > 0 ? ", \(failed) failed" : "")
              inspector.reload()
              reopenSculpt(changed: results.map(\.path))
              done?(results.map { ($0.path, $0.result.stats) })
            }
          }
        }
      }
    }
  }
}
