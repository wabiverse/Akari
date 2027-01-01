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

import AkariRender
import CxxStdlib
import Foundation
import HdAkari
import HydraKit
import lattice
import LatticeCore
import LatticeUSD

extension Kraken
{
  /// Carries what a running game moves to hydra through a lattice store and lattice's scene index, so that a frame
  /// sends hydra only transform dirty bits and the stage is never authored while a game plays.
  ///
  /// The scene index sits after hydra has flattened the stage, so it gives every drawn prim its world matrix. The game
  /// posts those matrices from the main thread, and the frame queue moves them into the store before hydra pulls:
  /// mutate, advance the change tick, tell hydra what moved, then read. Hydra also reads the scene index on the frame
  /// queue outside of a pull, as when it picks, so the store stays readable and only opens for writes while a frame
  /// queues the moves.
  ///
  /// The notice that a prim moved goes out through Akari's own scene index, which sits ahead of lattice's and reaches
  /// every render index that Akari draws. Lattice's own tick hands its pending paths to the first of its scene indices
  /// that drains them. With a material preview or an asset viewer open, that can be a render index other than the
  /// viewport's, so the viewport's prims would never sync again.
  final class GameXforms: Hydra.FrameDelegate, @unchecked Sendable
  {
    /// Retained for the life of the process, because hydra holds its frame delegate weakly and the bridge holds the
    /// source for good.
    static let shared = GameXforms()

    /// The frame delegate that ran before the game's, called after it.
    var inner: (any Hydra.FrameDelegate)?

    private let store = LatticeStore()
    private let paths: LatticePathTable
    private let source: LatticeXformSource
    private var registered = false

    private let lock = NSLock()
    /// World matrices waiting for the next frame, keyed by prim path. Nil hands the prim back to the stage.
    private var pending: [String: GameStage.Matrix?] = [:]
    /// The newest world matrix of every prim the game holds, for readers outside hydra like the viewport camera.
    private var latest: [String: GameStage.Matrix] = [:]
    /// Whether a frame was pulled since the game last asked.
    private var drawn = true

    /// The store entity of every prim the game holds, touched only on the frame queue.
    private var entities: [String: LatticeEntity] = [:]

    /// What shows along with each prim that the stage has invisible, touched only on the main thread.
    private var contents: [String: [String]] = [:]

    /// Whether each prim that the game hid or showed is shown now, touched only on the main thread.
    private(set) var shown: [String: Bool] = [:]

    private init()
    {
      store.register(Xform.self)
      paths = LatticePathTable(framePhase: store.framePhase)
      source = LatticeXformSource(store: store,
                                  paths: paths)
      source.beginReadPhase()
    }

    /// Hands lattice's scene index to hydra. Hydra only looks for scene indices while it builds a render index, so this
    /// runs before the render engine is made.
    func register()
    {
      guard !registered else { return }

      registered = true
      LatticeHydraRegisterSceneIndex(Unmanaged.passRetained(source).toOpaque())
    }

    /// Moves prims to these world matrices on the next frame.
    func post(_ worlds: [String: GameStage.Matrix])
    {
      guard !worlds.isEmpty else { return }

      lock.withLock
      {
        for (path, world) in worlds
        {
          pending[path] = .some(world)
          latest[path] = world
        }
      }
    }

    /// Takes what shows along with each prim that the stage has invisible, as the game starts or puts something new in.
    func adopt(contents: [String: [String]])
    {
      self.contents.merge(contents) { $1 }
    }

    /// Hides the prim and everything under it from drawing and lighting from the next frame on, or shows it again.
    func hide(_ path: String,
              _ hidden: Bool)
    {
      shown[path] = !hidden
      Pixar.HdAkariSetLiveHidden(std.string(path),
                                 hidden)
      guard !hidden, let inside = contents[path] else { return }

      // The stage hands its invisible prim's whole subtree over as invisible, so each prim in it is shown by name. What
      // the game hid in there itself stays hidden.
      for child in inside where !Pixar.HdAkariIsLiveHidden(Sdf.Path(child))
      {
        Pixar.HdAkariSetLiveHidden(std.string(child),
                                   false)
      }
    }

    /// Gives these prims back to the stage on the next frame, for something that is about to be taken off it.
    func release(_ paths: [String])
    {
      for path in paths where shown.removeValue(forKey: path) == false
      {
        Pixar.HdAkariSetLiveHidden(std.string(path),
                                   false)
      }
      lock.withLock
      {
        for path in paths where latest.removeValue(forKey: path) != nil
        {
          pending[path] = .some(nil)
        }
      }
    }

    /// Gives every prim the game moved or hid back to the stage on the next frame.
    func releaseAll()
    {
      contents = [:]
      shown = [:]
      Pixar.HdAkariClearLiveHidden()
      lock.withLock
      {
        for path in latest.keys
        {
          pending[path] = .some(nil)
        }
        latest = [:]
      }
    }

    /// Returns the world matrix the game holds a prim at, or nil when the stage places it.
    func world(_ path: String) -> GameStage.Matrix?
    {
      lock.withLock { latest[path] }
    }

    /// Returns whether hydra drew a frame since this was last asked.
    func takeDrawn() -> Bool
    {
      lock.withLock
      {
        defer { drawn = false }
        return drawn
      }
    }

    // MARK: frame

    func hydraWillPull(deltaTime: Double)
    {
      let taken = lock.withLock
      {
        drawn = true
        defer { pending = [:] }
        return pending
      }

      if !taken.isEmpty
      {
        source.endReadPhase()

        for (path, world) in taken
        {
          let sdf = Sdf.Path(path)

          if let world
          {
            let entity = entities[path] ?? bind(path, sdf)
            store.set(Xform(matrix: Self.lattice(world)),
                      on: entity)
          }
          else if let entity = entities.removeValue(forKey: path)
          {
            // Without an entity, the scene index reads the prim from the stage again.
            paths.unbind(entity)
            store.despawn(entity)
          }

          Pixar.HdAkariQueueXformDirty(std.string(path))
        }

        store.advanceChangeTick()
        source.beginReadPhase()
        Pixar.HdAkariSendXformsDirty()
      }

      // The rigs posed since the last frame sync their skins in this one, and what the game hid or showed goes with
      // them.
      Pixar.HdAkariSendLiveSkins()
      Pixar.HdAkariSendLiveHidden()

      inner?.hydraWillPull(deltaTime: deltaTime)
    }

    func hydraDidPull()
    {
      inner?.hydraDidPull()
    }

    /// Returns a store entity for a prim, keyed the way the scene index looks it up from C++.
    private func bind(_ path: String,
                      _ sdf: Sdf.Path) -> LatticeEntity
    {
      let entity = store.spawn()
      paths.bind(entity,
                 to: path,
                 lookupKey: sdf.GetHash())
      entities[path] = entity
      return entity
    }

    /// Returns the game's row-major matrix in lattice's layout, which is the same.
    static func lattice(_ m: GameStage.Matrix) -> LatticeDouble4x4
    {
      LatticeDouble4x4(m[0],
                       m[1],
                       m[2],
                       m[3],
                       m[4],
                       m[5],
                       m[6],
                       m[7],
                       m[8],
                       m[9],
                       m[10],
                       m[11],
                       m[12],
                       m[13],
                       m[14],
                       m[15])
    }

    /// Returns lattice's matrix as the game's, which has the same layout.
    static func matrix(_ m: LatticeDouble4x4) -> GameStage.Matrix
    {
      unsafeBitCast(m, to: GameStage.Matrix.self)
    }
  }
}
