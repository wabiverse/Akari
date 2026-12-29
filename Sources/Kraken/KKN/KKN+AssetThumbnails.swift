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
import protocol SwiftCrossUI.ObservableObject
import class SwiftCrossUI.Published
#if os(macOS)
  import AppKit
#else
  import UIKit
#endif

extension Kraken
{
  #if os(macOS)
    typealias PlatformImage = NSImage
  #else
    typealias PlatformImage = UIImage
  #endif

  /// The asset browser's pictures: an asset's own preview, or one that Akari renders in the background, cached until
  /// the asset changes.
  @MainActor
  final class AssetThumbnails: ObservableObject
  {
    static let shared = AssetThumbnails()

    private(set) var images: [String: PlatformImage] = [:]
    /// The assets waiting for a render, and whether a render is running.
    private var pending: [LibraryAsset] = []
    private var rendering = false
    /// Whether a game has the gpu to itself, which holds the renders back until it stops.
    private var isHeld = false
    #if os(macOS)
      /// The running worker, stopped when a game starts.
      private var worker: Process?
    #endif
    private var failed: Set<String> = []
    /// Whether this run has trimmed the cached thumbnails yet.
    private var pruned = false
    /// The assets the running render is drawing.
    private var inFlight: Set<String> = []
    /// The viewport's hydra engine. A render in the app shares its gpu.
    private weak var host: Hydra.RenderEngine?

    /// The running render's progress, as how many of its thumbnails are done out of how many.
    @Published private(set) var rendered = 0
    @Published private(set) var queued = 0

    nonisolated static let size = 256

    // How many assets one render takes. The app takes a few at a time so that their textures never all load at once.
    #if os(macOS)
      private static let batchSize = Int.max
    #else
      private static let batchSize = 8
    #endif

    nonisolated static var cache: URL
    {
      Akari.CacheFolder.named("Thumbnails")
    }

    /// Raised whenever the pictures are framed or lit differently, so that none of the old ones show.
    private nonisolated static let look = 2

    /// Returns the cached render of an asset, named by what its layers hold.
    nonisolated static func cached(_ asset: LibraryAsset) -> URL
    {
      var hash: UInt64 = 0xCBF2_9CE4_8422_2325
      for byte in "\(look):\(asset.fingerprint)<\(asset.prim)>".utf8
      {
        hash = (hash ^ UInt64(byte)) &* 0x100_0000_01B3
      }

      return cache.appendingPathComponent(String(hash, radix: 16) + ".png")
    }

    /// Lets the renders that failed run again. A worker that was stopped part way leaves its assets marked as failed.
    func retryFailed()
    {
      failed.removeAll()
    }

    func image(_ asset: LibraryAsset) -> PlatformImage?
    {
      images[asset.id]
    }

    /// Returns whether the asset's thumbnail is still waiting to be rendered.
    func waits(_ asset: LibraryAsset) -> Bool
    {
      images[asset.id] == nil && (inFlight.contains(asset.id) || pending.contains { $0.id == asset.id })
    }

    /// Renders in the app beside the viewport, where no worker process can be started.
    func attach(_ hydra: Hydra.RenderEngine)
    {
      host = hydra
      renderPending()
    }

    /// Stops rendering while a game runs, and leaves what is not done for later.
    func hold()
    {
      isHeld = true
      #if os(macOS)
        worker?.terminate()
      #endif
    }

    /// Goes on rendering once the game has stopped.
    func letGo()
    {
      guard isHeld else { return }

      isHeld = false
      renderPending()
    }

    /// Loads what is on disk and renders the rest.
    func prepare(_ assets: [LibraryAsset])
    {
      // The cached renders of assets that changed or went away are never read again. So once per run, the ones nobody
      // has looked at for a while, and the oldest ones past the limits, are removed. Every load below marks its file as
      // used.
      if !pruned
      {
        pruned = true
        let folder = Self.cache
        DispatchQueue.global(qos: .utility).async
        {
          Akari.CacheFolder.prune(folder,
                                  limits: .thumbnails) { $0.pathExtension == "png" && !$0.lastPathComponent.hasPrefix("batch_") }
        }
      }

      var toLoad: [(String, String)] = []
      for asset in assets where images[asset.id] == nil
      {
        if let file = asset.thumbnail, FileManager.default.fileExists(atPath: file) { toLoad.append((asset.id, file)) }
        else if FileManager.default.fileExists(atPath: Self.cached(asset).path)
        {
          Akari.CacheFolder.touch(Self.cached(asset))
          toLoad.append((asset.id, Self.cached(asset).path))
        }
        else if asset.kind == .showcase { continue }
        else if !failed.contains(asset.id), !inFlight.contains(asset.id), !pending.contains(where: { $0.id == asset.id }) { pending.append(asset) }
      }

      load(toLoad)
      renderPending()
    }

    private func load(_ files: [(String, String)])
    {
      guard !files.isEmpty else { return }
      DispatchQueue.global(qos: .utility).async
      {
        let loaded = files.compactMap { id, file in PlatformImage(contentsOfFile: file).map { (id, $0) } }
        let images = loaded
        DispatchQueue.main.async
        {
          for (id, image) in images
          {
            self.images[id] = image
          }
          AssetLibrary.shared.changed()
        }
      }
    }

    // MARK: rendering

    /// Renders every waiting asset as one frame each of an animation, in a worker process on macOS and in the app
    /// elsewhere.
    private func renderPending()
    {
      guard !rendering, !isHeld, !pending.isEmpty else { return }
      #if os(macOS)
        guard let executable = Bundle.main.executableURL else { return }
      #else
        guard let host else { return }
      #endif

      rendering = true
      let batch = Array(pending.prefix(Self.batchSize))
      pending.removeFirst(batch.count)
      inFlight = Set(batch.map(\.id))
      queued = rendered + batch.count + pending.count
      AssetLibrary.shared.changed()

      let folder = Self.cache
      let stamp = String(Int(Date().timeIntervalSince1970 * 1000), radix: 36)
      let stagePath = folder.appendingPathComponent("batch_\(stamp).usda").path
      let output = folder.appendingPathComponent("batch_\(stamp)_####").path

      DispatchQueue.global(qos: .utility).async
      {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        Self.writeBatch(batch, to: stagePath)

        // Each frame moves into the cache and shows as soon as it is written.
        let collect: @Sendable (Int) -> Void =
        { i in
          guard batch.indices.contains(i) else { return }
          let frame = URL(fileURLWithPath: output.replacingOccurrences(of: "####",
                                                                       with: String(format: "%04d",
                                                                                    i + 1)) + ".png")
          let target = Self.cached(batch[i])
          guard FileManager.default.fileExists(atPath: frame.path) else { return }
          try? FileManager.default.removeItem(at: target)
          guard (try? FileManager.default.moveItem(at: frame, to: target)) != nil else { return }

          let loaded = [(batch[i].id, target.path)]
          DispatchQueue.main.async
          {
            self.rendered += 1
            self.load(loaded)
          }
        }

        #if os(macOS)
          Self.renderInWorker(executable,
                              stagePath,
                              output: output,
                              frames: batch.count)
          { process in
            DispatchQueue.main.async
            {
              self.worker = process
              if self.isHeld { process.terminate() }
            }
          }

          // A worker that was stopped can leave its last picture half written.
          let written = batch.indices.filter
          { i in
            let frame = output.replacingOccurrences(of: "####", with: String(format: "%04d", i + 1)) + ".png"
            guard let data = FileManager.default.contents(atPath: frame) else { return false }
            if data.suffix(8).starts(with: Data("IEND".utf8)) { return true }
            try? FileManager.default.removeItem(atPath: frame)
            return false
          }
          for i in written
          {
            collect(i)
          }
        #else
          Self.renderHere(stagePath,
                          output: output,
                          frames: batch.count,
                          sharing: host,
                          written: collect)
        #endif

        try? FileManager.default.removeItem(atPath: stagePath)
        let misses = batch.filter { !FileManager.default.fileExists(atPath: Self.cached($0).path) }
        DispatchQueue.main.async
        {
          self.rendering = false
          self.inFlight = []
          #if os(macOS)
            self.worker = nil
          #endif

          // What a game cut short is not a failure, and it goes on once the game stops.
          if self.isHeld
          {
            self.pending = misses + self.pending
            AssetLibrary.shared.changed()
            return
          }
          if self.pending.isEmpty
          {
            self.rendered = 0
            self.queued = 0
          }

          self.failed.formUnion(misses.map(\.id))
          AssetLibrary.shared.changed()
          self.renderPending()
        }
      }
    }

    #if os(macOS)
      /// Renders the batch stage in a background Kraken, writing one png per frame. It runs the app as a renderer of
      /// `stagePath` and writes its output to `log` when one is given. It is stopped once it has run for `timeout`
      /// seconds, so that a stuck worker can't hold the pictures back for good. Returns its exit status, or nil when it
      /// couldn't start or was stopped.
      @discardableResult
      nonisolated static func renderInWorker(_ executable: URL,
                                             _ stagePath: String,
                                             output: String,
                                             frames: Int,
                                             log: URL? = nil,
                                             timeout: TimeInterval? = nil,
                                             started: (Process) -> Void = { _ in }) -> Int32?
      {
        let process = Process()
        process.executableURL = executable
        // going straight to the worker keeps pictures out of the dock and the menu bar
        process.arguments = [
          "--akari-background-worker",
          "--usd",
          stagePath,
          "-b",
          "-a",
          "-s",
          "1",
          "-e",
          "\(frames)",
          "-F",
          "PNG",
          "-o",
          output,
          "--resolution",
          "\(size)x\(size)",
          "--camera",
          "/Thumbs/Camera",
        ]
        // nothing collects the pictures once this app is gone, so the worker leaves with it
        var environment = ProcessInfo.processInfo.environment
        environment["AKARI_OWNER"] = String(getpid())
        process.environment = environment

        let written = log.flatMap
        { url -> FileHandle? in
          FileManager.default.createFile(atPath: url.path, contents: nil)
          return try? FileHandle(forWritingTo: url)
        }
        process.standardOutput = written ?? FileHandle.nullDevice
        process.standardError = written ?? FileHandle.nullDevice
        defer { try? written?.close() }
        // Set this before the worker starts, so that a worker that ends at once still signals.
        let done = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in done.signal() }
        do
        {
          try process.run()
        }
        catch
        {
          Console.warn("couldn't render thumbnails, \(error.localizedDescription)")
          return nil
        }
        started(process)

        guard let timeout
        else
        {
          done.wait()
          return process.terminationStatus
        }

        if done.wait(timeout: .now() + timeout) == .timedOut
        {
          process.terminate()
          process.waitUntilExit()
          return nil
        }
        return process.terminationStatus
      }
    #else
      /// Renders the batch stage in the app with its own Akari engine on the viewport's gpu, reporting each frame once
      /// it is written.
      nonisolated static func renderHere(_ stagePath: String,
                                         output: String,
                                         frames: Int,
                                         sharing host: Hydra.RenderEngine,
                                         written: @escaping @Sendable (Int) -> Void)
      {
        let stage = UsdStage.open(stagePath)
        let engine = Akari.RenderEngine(settings: RenderSettings(quality: .high))
        engine.labfx.setStageUpAxis(isZUp: false)
        engine.labfx.setStageMetersPerUnit(1)
        engine.adoptColorManagement(of: stage)

        // The engine is made on the viewport's frame queue like the material preview, so that the two share its gpu.
        nonisolated(unsafe) var made: Hydra.RenderEngine?
        host.frameQueue.sync
        {
          made = withAkariRenderer(engine)
          {
            Hydra.RenderEngine(stage: stage,
                               rendererPluginId: Tf.Token(Akari.rendererPluginId),
                               sharing: host)
          }
        }

        guard let hydra = made else { return }

        var settings = OutputSettings()
        settings.resolutionX = size
        settings.resolutionY = size
        settings.frameStart = 1
        settings.frameEnd = frames
        settings.cameraPath = "/Thumbs/Camera"
        settings.path = output
        settings.format = .png

        let renderer = Akari.FinalRender(hydra: hydra, akari: engine)
        withExtendedLifetime((engine, hydra))
        {
          renderer.runBlocking(.animation, output: settings)
          { progress in
            if let frame = progress.finishedFrame { written(frame - 1) }
          }
        }
      }
    #endif

    /// Writes a stage with each asset alone in view on its own frame, scaled to fit the one camera.
    private nonisolated static func writeBatch(_ batch: [LibraryAsset],
                                               to path: String)
    {
      let stage = UsdStage.createNew(path)
      _ = UsdGeom.setUpAxis(for: stage, to: .y)
      _ = UsdGeom.setMetersPerUnit(for: stage, to: 1)
      stage.SetStartTimeCode(1)
      stage.SetEndTimeCode(Double(batch.count))
      let root = Sdf.Path("/Thumbs")
      _ = UsdGeom.Xform.define(stage, path: root)
      let any = Pixar.VtValue()
      let time = Pixar.UsdTimeCode.Default()

      // Use a three-quarter view from a little above, with the subject as a unit sphere at the origin.
      let camera = UsdGeom.Camera.define(stage, path: root.AppendChild(Tf.Token("Camera")))
      camera.CreateFocalLengthAttr(any, false).set(Float(50))
      camera.CreateHorizontalApertureAttr(any, false).set(Float(24))
      camera.CreateVerticalApertureAttr(any, false).set(Float(24))
      _ = camera.CreateClippingRangeAttr(any, false).Set(Pixar.GfVec2f(0.1, 100), time)
      let distance = 4.7
      let eye = Akari.Math.unit(SIMD3<Double>(0.9, 0.62, 1.25)) * distance
      _ = UsdGeom.Xformable(camera.GetPrim()).addXformOp(type: .transform, precision: .double)
        .Set(SceneEdit.matrix(Layout.array(look(from: eye, at: .zero))), time)

      let sun = UsdLux.DistantLight.define(stage, path: root.AppendChild(Tf.Token("Key")))
      sun.CreateIntensityAttr(any, false).set(Float(1400))
      sun.CreateAngleAttr(any, false).set(Float(4))
      _ = UsdGeom.Xformable(sun.GetPrim()).addXformOp(type: .rotateXYZ, precision: .float)
        .Set(Pixar.GfVec3f(-45, 35, 0), time)
      let dome = UsdLux.DomeLight.define(stage, path: root.AppendChild(Tf.Token("Fill")))
      dome.CreateIntensityAttr(any, false).set(Float(0.35))
      dome.CreateColorAttr(any, false).Set(Pixar.GfVec3f(0.32, 0.33, 0.36), time)

      // A soft light on the shaded side brings a dark asset out of the background without a highlight of its own. The
      // material balls go without it.
      let side = UsdLux.SphereLight.define(stage, path: root.AppendChild(Tf.Token("Side")))
      side.CreateRadiusAttr(any, false).set(Float(1))
      side.CreateSpecularAttr(any, false).set(Float(0.15))
      _ = UsdGeom.Xformable(side.GetPrim()).addXformOp(type: .translate,
                                                       precision: .double).Set(Pixar.GfVec3d(-3, 1.8, 4), time)
      let strength = side.CreateIntensityAttr(any, false)
      for (i, asset) in batch.enumerated()
      {
        _ = strength.Set(Float(asset.kind == .material ? 0 : 36), Pixar.UsdTimeCode(Double(i + 1)))
      }

      for (i, asset) in batch.enumerated()
      {
        let path = root.AppendChild(Tf.Token("Asset\(i)"))
        let holder = UsdGeom.Xform.define(stage, path: path).GetPrim()
        let visibility = Pixar.UsdGeomImageable(holder).CreateVisibilityAttr(any, false)
        _ = visibility.Set(Tf.Token.invisible, Pixar.UsdTimeCode(0))
        _ = visibility.Set(Tf.Token.inherited, Pixar.UsdTimeCode(Double(i + 1)))
        _ = visibility.Set(Tf.Token.invisible, Pixar.UsdTimeCode(Double(i + 2)))

        switch asset.kind
        {
          case .model:
            let model = path.AppendChild(Tf.Token("Model"))
            var references = UsdGeom.Xform.define(stage, path: model).GetPrim().getReferences()
            if asset.prim.isEmpty { references.addReference(assetPath: asset.file) }
            else { references.addReference(assetPath: asset.file, primPath: Sdf.Path(asset.prim)) }

            // A kit asset scanned without its payload is measured here, where its geometry is loaded.
            var sized = asset
            if sized.bounds.count != 6, let measured = SceneEdit.localBounds(stage, model.string, Pixar.UsdTimeCode.Default().GetValue())
            {
              sized.bounds = measured
            }

            let center = (sized.lo + sized.hi) / 2
            var fit = Akari.Math.Double4x4.identity
            fit.columns.3 = SIMD4(-center, 1)
            let upright = asset.isZUp ? AssetPlace.rotation(x: -.pi / 2) : Akari.Math.Double4x4.identity

            // The corners of its box, seen from the camera, scale it until the outermost one reaches the edge of the
            // picture. A corner nearer the camera reaches it sooner.
            let toView = look(from: eye, at: .zero).inverse * upright
            let half = (sized.hi - sized.lo) / 2
            let reach = (0 ..< 8).map
            { corner -> Double in
              let side = SIMD4(corner & 1 == 0 ? -half.x : half.x,
                               corner & 2 == 0 ? -half.y : half.y,
                               corner & 4 == 0 ? -half.z : half.z,
                               0)
              let seen = toView * side
              return max(abs(seen.x), abs(seen.y)) / 1.03 + seen.z / distance
            }
            let radius = max(reach.max() ?? 0, 1e-6)
            var scale = Akari.Math.Double4x4.identity
            scale.columns.0.x = 1 / radius
            scale.columns.1.y = 1 / radius
            scale.columns.2.z = 1 / radius
            let fitted = Pixar.UsdGeomXformable(stage.GetPrimAtPath(model))
            _ = fitted.ClearXformOpOrder()
            _ = fitted.addXformOp(type: .transform,
                                  precision: .double).Set(SceneEdit.matrix(Layout.array(scale * upright * fit)), time)
          case .material:
            let materialPath = path.AppendChild(Tf.Token("Material"))
            var references = stage.DefinePrim(materialPath, .material).getReferences()
            references.addReference(assetPath: asset.file, primPath: Sdf.Path(asset.prim))
            let ball = UsdGeom.Mesh.define(stage, path: path.AppendChild(Tf.Token("Ball")))
            if case let .mesh(m)? = PreviewShape.sphere.parts.first
            {
              let points = SceneEdit.vec3fArray(m.points.map { $0 * 0.82 })
              _ = ball.GetPointsAttr().Set(points, time)
              _ = ball.GetFaceVertexCountsAttr().Set(SceneEdit.intArray(m.faces.map { Int32($0.count) }), time)
              _ = ball.GetFaceVertexIndicesAttr().Set(SceneEdit.intArray(m.faces.flatMap { $0.map(Int32.init) }), time)
              let uvs: Pixar.VtVec2fArray = m.uvs.map { Pixar.GfVec2f($0.x, $0.y) }
                .withUnsafeBufferPointer { Overlay.vtArray($0.baseAddress, $0.count) }
              _ = Pixar.UsdGeomPrimvarsAPI(ball.GetPrim()).CreatePrimvar(.primaryUVSet, .texCoord2fArray, .faceVarying, -1)
                .Set(uvs, time)
              var extent = Pixar.VtVec3fArray()
              if Pixar.UsdGeomPointBased.ComputeExtent(points, &extent) { _ = ball.GetExtentAttr().Set(extent, time) }
            }

            _ = UsdShade.MaterialBindingAPI.apply(ball.GetPrim()).bind(Pixar.UsdShadeMaterial(stage.GetPrimAtPath(materialPath)))
          case .showcase:
            // A showcase ships with its picture and never waits for one.
            break
        }
      }

      _ = stage.GetRootLayer().pointee.Save(false)
    }

    /// Returns a camera transform at `eye` looking at `target`, with y up.
    nonisolated static func look(from eye: SIMD3<Double>,
                                 at target: SIMD3<Double>) -> Akari.Math.Double4x4
    {
      let back = Akari.Math.unit(eye - target)
      let side = Akari.Math.unit(Akari.Math.cross(SIMD3(0, 1, 0), back))
      let up = Akari.Math.cross(back, side)
      return Akari.Math.Double4x4(columns: (SIMD4(side, 0), SIMD4(up, 0), SIMD4(back, 0), SIMD4(eye, 1)))
    }
  }
}
