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

import HydraKit

// graphs that come ready made, so that a common setup is one click away

extension Kraken.Nodes
{
  /// Puts a particle system on a mesh: particles born on its faces, each drawn as a copy of one small ball. The mesh
  /// itself stays, and every part of it can be changed in the node editor.
  static func makeParticles(_ stage: UsdStage,
                            on owner: String,
                            _ time: Double) -> String?
  {
    guard
      let graph = Session.make(stage,
                               .geometry,
                               on: owner,
                               time),
      let particles = starter(stage,
                              graph,
                              "points.particles",
                              SIMD2(-260, -60)),
      let ball = starter(stage,
                         graph,
                         "shape.ball",
                         SIMD2(-260, 330)),
      let copies = starter(stage,
                           graph,
                           "copies.place",
                           SIMD2(0, 60)),
      let join = starter(stage,
                         graph,
                         "mesh.join",
                         SIMD2(230, -40))
    else { return nil }

    for (socket, value) in [
      ("radius", 0.012),
      ("segments", 8),
      ("rings", 6),
    ]
    {
      set(stage,
          End(path: ball, socket: socket),
          socket == "radius" ? .number : .whole,
          .number(value))
    }

    let wires: [(from: Source, to: End)] = [
      (.inlet("geometry"), End(path: particles, socket: "geometry")),
      (.node(particles, "geometry"), End(path: copies, socket: "points")),
      (.node(particles, "size"), End(path: copies, socket: "scale")),
      (.node(ball, "geometry"), End(path: copies, socket: "original")),
      (.inlet("geometry"), End(path: join, socket: "a")),
      (.node(copies, "geometry"), End(path: join, socket: "b")),
      (.node(join, "geometry"), End(path: graph, socket: "geometry")),
    ]
    for wire in wires
    {
      connect(stage,
              in: graph,
              wire.from,
              to: wire.to)
    }

    Kraken.Modifiers.sync(stage, owner, time)
    return graph
  }

  /// Adds solid letters to the scene as a mesh whose shape comes from a text node, and returns the mesh's path.
  static func addText(_ stage: UsdStage,
                      at place: SIMD3<Double>,
                      _ time: Double) -> String?
  {
    let mesh = Kraken.SceneEdit.add(stage, .plane, at: place)
    guard !mesh.isEmpty else { return nil }

    let name = Kraken.SceneEdit.uniqueChild(stage, Sdf.Path(mesh).GetParentPath(), "Text").name
    let path = Kraken.SceneEdit.rename(stage, mesh, name)
    guard
      let graph = Session.make(stage,
                               .geometry,
                               on: path,
                               time),
      let text = starter(stage,
                         graph,
                         "shape.text",
                         SIMD2(0, 0))
    else { return path }

    connect(stage,
            in: graph,
            .node(text, "geometry"),
            to: End(path: graph, socket: "geometry"))
    Kraken.Modifiers.sync(stage, path, time)
    return path
  }

  private static func starter(_ stage: UsdStage,
                              _ graph: String,
                              _ design: String,
                              _ place: SIMD2<Double>) -> String?
  {
    Library.design(design).flatMap
    {
      add(stage,
          to: graph,
          $0,
          at: place)
    }
  }
}
