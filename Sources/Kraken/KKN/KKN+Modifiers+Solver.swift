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

import CxxStdlib
import Foundation
import HdAkari
import HydraKit

extension Kraken.Modifiers
{
  /// Runs a mesh's stack, node graphs included. The graphs are read once when it is made, so it can run again at another
  /// time without looking at the scene.
  struct Solver
  {
    let path: String
    let stack: [Entry]
    let graphs: [String: Kraken.Nodes.Graph]
    /// Whether any graph gives something else as time passes.
    let followsTime: Bool
    /// Whether a value of the stack or its graphs is animated, so that both have to be read on every frame.
    let isKeyed: Bool

    private nonisolated(unsafe) let stage: UsdStage
    private let isZUp: Bool
    private let rate: Double

    init(_ stage: UsdStage,
         _ path: String,
         _ stack: [Entry],
         at frame: Double)
    {
      self.stage = stage
      self.path = path
      self.stack = stack
      isZUp = UsdGeom.getUpAxis(for: stage) == .z
      rate = max(stage.GetTimeCodesPerSecond(), 1)
      graphs = Kraken.Modifiers.graphs(stage,
                                       path,
                                       stack,
                                       at: frame)
      followsTime = graphs.values.contains(where: \.followsTime)
      isKeyed = stack.contains(where: \.isKeyed) || graphs.values.contains(where: \.isKeyed)
    }

    /// The mesh after every entry that shows, or nil when nothing in the stack changes it.
    func run(_ cage: Geometry,
             at time: Double,
             render: Bool) -> Kraken.Nodes.Shape?
    {
      let shown = stack.filter { $0.shows(render: render) && !$0.kind.isRefinement }
      guard !shown.isEmpty else { return nil }

      return run(shown,
                 Kraken.Nodes.Shape(cage),
                 at: time,
                 render: render)
    }

    func run(_ entries: [Entry],
             _ cage: Kraken.Nodes.Shape,
             at time: Double,
             render: Bool) -> Kraken.Nodes.Shape
    {
      entries.reduce(cage)
      { shape, entry in
        guard entry.kind == .nodes else { return shape.through { apply(entry, to: $0) } }
        guard let graph = graphs[entry.name] else { return shape }

        let outcome = Kraken.Nodes.Runner.shared.run(graph,
                                                     on: shape,
                                                     at: moment(time, render: render))
        Kraken.Nodes.Reports.shared.keep(outcome, of: graph.path)
        return outcome.shape
      }
    }

    private func moment(_ time: Double,
                        render: Bool) -> Kraken.Nodes.Moment
    {
      Kraken.Nodes.Moment(frame: time,
                          seconds: time / rate,
                          isZUp: isZUp,
                          waits: render || Kraken.Nodes.isUnattended,
                          mesh: { other(mesh: $0, time) })
    }

    /// Reads another mesh of the scene in the space of this one.
    private func other(mesh name: String,
                       _ time: Double) -> Kraken.Nodes.Shape?
    {
      guard name != path, let there = Kraken.SceneEdit.prim(stage, name), let here = Kraken.SceneEdit.prim(stage, path)
      else { return nil }

      let mesh = Kraken.SceneEdit.mesh(stage, name, time)
      guard mesh.valid else { return nil }

      var cache = Pixar.UsdGeomXformCache(Pixar.UsdTimeCode(time))
      let across = Kraken.GameStage.multiply(cache.GetLocalToWorldTransform(there).simd,
                                             cache.GetLocalToWorldTransform(here).GetInverse().simd)
      var geometry = Geometry.cage(mesh)
      geometry.points = Kraken.Nodes.fill(geometry.points.count)
      {
        SIMD3<Float>(Kraken.Rigging.place(SIMD3<Double>(geometry.points[$0]), across))
      }

      // its pieces have nothing to do with the cage the graph is on
      geometry.pointSource = [Int32](repeating: -1, count: geometry.points.count)
      geometry.faceSource = [Int32](repeating: -1, count: geometry.counts.count)
      geometry.cornerSource = [Int32](repeating: -1, count: geometry.indices.count)
      return Kraken.Nodes.Shape(geometry)
    }
  }
}

extension Kraken.Modifiers.Geometry
{
  /// A mesh read off the scene, as the cage a stack runs on.
  static func cage(_ mesh: Kraken.SceneEdit.Mesh) -> Self
  {
    cage(points: stride(from: 0,
                        to: mesh.points.count - 2,
                        by: 3)
        .map { SIMD3<Float>(mesh.points[$0], mesh.points[$0 + 1], mesh.points[$0 + 2]) },
      counts: mesh.counts,
      indices: mesh.indices,
      creases: mesh.creases,
      creaseSharpness: mesh.creaseSharpness,
      sharp: mesh.sharp)
  }
}

extension Kraken.Nodes
{
  /// How the last run of every graph went, for the editor to show.
  final class Reports: @unchecked Sendable
  {
    static let shared = Reports()

    struct Report: Equatable
    {
      var faults: [String: String] = [:]
      var ran = 0
      var total = 0
      var points = 0
      var faces = 0
      var copies = 0
    }

    private let lock = NSLock()
    private var held: [String: Report] = [:]

    func keep(_ outcome: Runner.Outcome,
              of graph: String)
    {
      let report = Report(faults: outcome.faults,
                          ran: outcome.ran,
                          total: outcome.total,
                          points: outcome.shape.mesh.points.count,
                          faces: outcome.shape.mesh.counts.count,
                          copies: outcome.shape.copies.reduce(0) { $0 + $1.places.count })
      lock.withLock { held[graph] = report }
    }

    func keep(faults: [String: String],
              of graph: String)
    {
      lock.withLock { held[graph] = Report(faults: faults) }
    }

    subscript(_ graph: String) -> Report?
    {
      lock.withLock { held[graph] }
    }
  }
}

extension Kraken.Nodes.Graph
{
  /// Whether anything in it, however deep, changes with time.
  var followsTime: Bool
  {
    nodes.contains
    { node in
      node.inside?.followsTime
        ?? (Kraken.Nodes.Library.design(node.design ?? "")?.followsTime == true
          || Kraken.Nodes.Script.followsTime(node.code))
    }
  }
}
