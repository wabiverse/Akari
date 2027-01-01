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
  /// What became of one mesh, with the reason when it was left as it was.
  struct Decimated
  {
    var path: String
    var stats = Kraken.Decimate.Stats()
    var refusal: String?
  }

  /// Thins the meshes at `paths`, or the selection when nil, off the main thread and as one undo step.
  func decimate(options: Kraken.Decimate.Options,
                paths asked: [String]? = nil,
                then done: (@MainActor @Sendable ([Decimated]) -> Void)? = nil)
  {
    let paths = asked ?? selection
    status = "Decimating"

    // strokes that still wait to be written belong to the surface that is thinned
    sculpt.flush(now: true)
    let time = hydra.currentTimeCode
    onStage
    { [self] stage in
      let read = paths.map
      { path -> (path: String, source: Swift.Result<Kraken.Decimate.Source, Kraken.Decimate.Refusal>) in
        Kraken.Modifiers.clearSession(stage, path)
        defer { Kraken.Modifiers.sync(stage, path, time) }

        do throws(Kraken.Decimate.Refusal)
        {
          return try (path, .success(Kraken.Decimate.read(stage, path)))
        }
        catch
        {
          return (path, .failure(error))
        }
      }

      DispatchQueue.global(qos: .userInitiated).async
      { [self] in
        let thinned = Self.thin(read, options: options)
        DispatchQueue.main.async { [self] in write(thinned, at: time, then: done) }
      }
    }
  }

  /// Writes every thinned mesh to the stage, then shows what became of them.
  private func write(_ thinned: [Thinned],
                     at time: Double,
                     then done: (@MainActor @Sendable ([Decimated]) -> Void)?)
  {
    let reports = thinned.map(\.report)
    let changed = reports.filter { $0.refusal == nil }.map(\.path)
    if !changed.isEmpty { checkpoint("Decimate") }

    onStage
    { stage in
      for mesh in thinned
      {
        guard let result = mesh.result, let source = mesh.source else { continue }

        Kraken.Modifiers.clearSession(stage, mesh.report.path)
        Kraken.Decimate.write(stage,
                              mesh.report.path,
                              source,
                              result)
        Kraken.Modifiers.sync(stage, mesh.report.path, time)
      }

      DispatchQueue.main.async
      { [self] in
        status = Self.summary(reports)
        inspector.reload()
        reopenSculpt(changed: changed)
        done?(reports)
      }
    }
  }

  private struct Thinned
  {
    var report: Decimated
    var source: Kraken.Decimate.Source?
    var result: Kraken.Decimate.Result?
  }

  /// Thins every mesh that was read, several at once.
  private nonisolated static func thin(_ read: [(path: String, source: Swift.Result<Kraken.Decimate.Source, Kraken.Decimate.Refusal>)],
                                       options: Kraken.Decimate.Options) -> [Thinned]
  {
    var out = read.map { Thinned(report: Decimated(path: $0.path)) }
    out.withUnsafeMutableBufferPointer
    { buffer in
      nonisolated(unsafe) let slots = buffer
      DispatchQueue.concurrentPerform(iterations: read.count)
      { i in
        switch read[i].source
        {
          case let .failure(refusal):
            slots[i].report.refusal = refusal.rawValue
          case let .success(source):
            guard let result = Kraken.Decimate.run(source.input, options: options)
            else
            {
              slots[i].report.refusal = "has no faces"
              return
            }

            slots[i].source = source
            slots[i].result = result
            slots[i].report.stats = result.stats
        }
      }
    }
    return out
  }

  /// Returns the line the status bar shows.
  private static func summary(_ reports: [Decimated]) -> String
  {
    let thinned = reports.filter { $0.refusal == nil }
    guard !thinned.isEmpty
    else
    {
      return reports.first.map { "\($0.path) \($0.refusal ?? "")" } ?? "Decimate needs a selected mesh"
    }

    let before = thinned.reduce(0) { $0 + $1.stats.inputTriangles }
    let after = thinned.reduce(0) { $0 + $1.stats.triangles }
    let left = reports.count - thinned.count
    return "Decimated \(before) tris to \(after)" + (left > 0 ? ", \(left) left alone" : "")
  }
}
