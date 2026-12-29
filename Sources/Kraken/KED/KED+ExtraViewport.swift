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
import AkariHydra
import AkariRender
import CxxStdlib
import Foundation
import HdAkari
import HydraKit
import HydraKitUI
import SwiftCrossUI
import protocol SwiftCrossUI.ObservableObject
import class SwiftCrossUI.Published

extension Kraken
{
  /// Another camera on the scene the main viewport has loaded. The meshes, materials and light probes are shared, and
  /// the viewport only keeps its own camera, shading and picture.
  @MainActor
  final class ExtraViewport: ObservableObject
  {
    @Published private(set) var renderer: ViewportRenderer?
    @Published private(set) var shading = ViewportShading.solid

    private let host: Hydra.RenderEngine
    private let engine: Akari.RenderEngine
    private var hydra: Hydra.RenderEngine?
    private var driver: Akari.FrameDriver?
    private var follower: SceneFollower?
    private var observers: [NSObjectProtocol] = []
    private var isClosed = false

    init(host: Hydra.RenderEngine,
         scene: Akari.RenderEngine)
    {
      self.host = host

      var settings = scene.settings
      settings.shading = ViewportShading.solid
      engine = Akari.RenderEngine(settings: settings, viewing: scene)
      start(watching: scene)
    }

    func setShading(_ next: ViewportShading)
    {
      shading = next

      var settings = engine.settings
      settings.shading = next
      engine.settings = settings
    }

    /// Lets go of the picture and everything it was drawn with, once its area shows something else.
    func close()
    {
      isClosed = true
      observers.forEach(NotificationCenter.default.removeObserver)
      observers = []
      renderer = nil

      nonisolated(unsafe) let engine = engine
      nonisolated(unsafe) let kept = (hydra, driver, follower)
      host.performOnFrameQueue
      {
        engine.close()
        _ = kept
      }

      hydra = nil
      driver = nil
      follower = nil
    }

    private func start(watching scene: Akari.RenderEngine)
    {
      nonisolated(unsafe) let engine = engine
      nonisolated(unsafe) let scene = scene
      let host = host
      host.performOnFrameQueue
      { [weak self] in
        nonisolated(unsafe) let standIn = StandInStage()
        standIn.follow(host.stage, bounds: scene.sceneBounds)
        engine.adoptColorManagement(of: host.stage)
        let hydra = withAkariRenderer(engine)
        {
          Hydra.RenderEngine(stage: standIn.stage,
                             rendererPluginId: Tf.Token(Akari.rendererPluginId),
                             sharing: host)
        }

        // Start from the main viewport's view.
        hydra.viewCamera = Hydra.Camera(isZUp: UsdGeom.getUpAxis(for: host.stage) == .z)
        hydra.setupCamera()
        hydra.viewCamera.rotation = host.viewCamera.rotation
        hydra.viewCamera.focus = host.viewCamera.focus
        hydra.viewCamera.distance = host.viewCamera.distance

        DispatchQueue.main.async
        { [weak self] in
          guard let self, !isClosed else { return }

          let driver = Akari.FrameDriver(hydra: hydra, akari: engine)
          driver.outlinesSelection = false
          let follower = SceneFollower(standIn: standIn,
                                       scene: scene,
                                       inner: driver)
          hydra.frameDelegate = follower
          self.driver = driver
          self.follower = follower
          self.hydra = hydra
          renderer = ViewportRenderer(hydra: hydra)
        }
      }

      for name in [
        Kraken.sceneOpened,
        Kraken.stageMetricsChanged,
      ]
      {
        observers.append(NotificationCenter.default.addObserver(forName: name,
                                                                object: nil,
                                                                queue: .main)
        { [weak self] _ in
          MainActor.assumeIsolated { self?.followStage(isNew: name == Kraken.sceneOpened) }
          })
      }
    }

    /// Follows the main viewport to a new stage, or to a new up axis or new units on the one it has.
    private func followStage(isNew: Bool)
    {
      guard let hydra, let follower else { return }

      nonisolated(unsafe) let engine = engine
      nonisolated(unsafe) let watcher = follower
      let host = host
      hydra.performOnFrameQueue
      {
        let stage = host.stage
        let zUp = UsdGeom.getUpAxis(for: stage) == .z
        let turned = zUp != watcher.standIn.isZUp
        watcher.standIn.follow(stage, bounds: watcher.scene?.sceneBounds)
        engine.adoptColorManagement(of: stage)

        // The view camera only orbits around the up axis it was made for, so a new one is made and framed.
        guard isNew || turned else { return }

        hydra.viewCamera = Hydra.Camera(isZUp: zUp)
        watcher.framesNext = true
      }
    }

    /// The stage this viewport's hydra opens, which holds nothing but a box as big as the scene. Hydra frames its camera
    /// by it, while the picture shows the scene that the main viewport has loaded.
    final class StandInStage
    {
      let stage: UsdStage
      private(set) var isZUp = false
      private var bounds: (min: SIMD3<Float>, max: SIMD3<Float>)?

      init()
      {
        stage = UsdStage.createInMemory("viewport.usda")
      }

      /// Takes on the up axis and units of `other`, and the box of its scene when there is one yet.
      func follow(_ other: UsdStage,
                  bounds: (min: SIMD3<Float>, max: SIMD3<Float>)?)
      {
        // None of this is an edit to undo.
        Pixar.HdAkariJournalSuspend(true)
        defer { Pixar.HdAkariJournalSuspend(false) }

        let axis = UsdGeom.getUpAxis(for: other)
        isZUp = axis == .z
        _ = UsdGeom.setUpAxis(for: stage, to: axis)
        _ = UsdGeom.setMetersPerUnit(for: stage, to: UsdGeom.getMetersPerUnit(for: other))
        if let bounds { place(bounds) }
      }

      /// Moves the box once the scene has clearly outgrown it or shrunk inside it.
      func fit(_ next: (min: SIMD3<Float>, max: SIMD3<Float>))
      {
        if let bounds
        {
          let size = max((bounds.max - bounds.min).max(), 1e-6)
          let apart = max(abs(next.min - bounds.min).max(), abs(next.max - bounds.max).max())
          guard apart > size * 0.05 else { return }
        }

        Pixar.HdAkariJournalSuspend(true)
        defer { Pixar.HdAkariJournalSuspend(false) }
        place(next)
      }

      private func place(_ box: (min: SIMD3<Float>, max: SIMD3<Float>))
      {
        bounds = box

        // A cube is two units wide until something sizes it.
        let middle = SIMD3<Double>((box.min + box.max) * 0.5)
        let half = SIMD3<Double>((box.max - box.min) * 0.5)
        let cube = stage.DefinePrim(Sdf.Path("/Scene/Box"), .cube)
        let xformable = Pixar.UsdGeomXformable(cube)
        _ = xformable.ClearXformOpOrder()
        _ = xformable.addXformOp(type: .transform, precision: .double)
          .Set(SceneEdit.matrix([
            half.x,
            0,
            0,
            0,
            0,
            half.y,
            0,
            0,
            0,
            0,
            half.z,
            0,
            middle.x,
            middle.y,
            middle.z,
            1,
          ]), Pixar.UsdTimeCode.Default())
      }

      private func abs(_ v: SIMD3<Float>) -> SIMD3<Float>
      {
        v.replacing(with: -v, where: v .< 0)
      }
    }

    /// Keeps the stand in box around the scene as it changes, between the frames.
    final class SceneFollower: Hydra.FrameDelegate
    {
      let standIn: StandInStage
      private(set) weak var scene: Akari.RenderEngine?
      /// Frames the whole scene once its size is known, which a newly opened stage only has after it is drawn.
      var framesNext = false
      private let inner: Akari.FrameDriver

      init(standIn: StandInStage,
           scene: Akari.RenderEngine,
           inner: Akari.FrameDriver)
      {
        self.standIn = standIn
        self.scene = scene
        self.inner = inner
      }

      func hydraWillPull(deltaTime: Double)
      {
        if let scene, !scene.labfx.isPlaying, let bounds = scene.sceneBounds
        {
          standIn.fit(bounds)
          if framesNext, let hydra = inner.engine
          {
            framesNext = false
            Kraken.Lib.StageManager.frameStartView(hydra)
          }
        }

        inner.hydraWillPull(deltaTime: deltaTime)
      }

      func hydraDidPull()
      {
        inner.hydraDidPull()
      }
    }
  }

  /// An extra viewport with its own header.
  @MainActor
  struct ExtraViewportView: View
  {
    let layout: Layout
    let slot: AreaSlot
    @State private var viewport: ExtraViewport

    init(layout: Layout,
         slot: AreaSlot)
    {
      self.layout = layout
      self.slot = slot
      _viewport = State(wrappedValue: layout.extraViewport(in: slot))
    }

    var body: some View
    {
      VStack(spacing: 0)
      {
        LayoutHeader(layout: layout,
                     slot: slot,
                     extra: viewport)
        Rectangle()
          .fill(Color(srgbWhite: 0.09))
          .frame(height: 1)
        if let renderer = viewport.renderer
        {
          Hydra.Viewport(renderer)
            .frame(minWidth: 40, minHeight: 26)
        }
        else
        {
          Rectangle()
            .fill(Color(srgbWhite: 0.06))
            .frame(minWidth: 40, minHeight: 26)
        }
      }
    }
  }
}
