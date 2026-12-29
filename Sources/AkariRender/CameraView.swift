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
import HydraKit

public extension Akari
{
  /// The viewport looks through a stage camera and follows it as time plays, until it is orbited, panned or zoomed
  /// away.
  final class CameraView: @unchecked Sendable
  {
    public weak var hydra: Hydra.RenderEngine?
    public weak var akari: Akari.RenderEngine?

    /// Called on the main actor once the view has eased into the camera.
    public var onArrive: (@MainActor @Sendable () -> Void)?
    /// Called on the main actor when the viewport is moved off the camera.
    public var onLeave: (@MainActor @Sendable () -> Void)?

    /// Called on the main actor when the titles over the frame change.
    public var onTitles: (@MainActor @Sendable () -> Void)?
    private var _titles: [Title] = []
    /// The titles over the frame that shows, at the time it shows.
    public var titles: [Title]
    {
      lock.withLock { _titles }
    }

    /// How long the view takes to ease between shots.
    public static let smoothView = 0.2

    /// The render frame's width over its height. It is safe to set from any thread.
    public var aspect: Double
    {
      get { lock.withLock { _aspect } }
      set { lock.withLock { _aspect = newValue } }
    }

    private let lock = NSLock()
    private var _aspect = 16.0 / 9.0
    private var request: String??
    /// The up axis of the stage the viewport shows, which is reread whenever it changes.
    private var isZUp: Bool
    private var camera: UsdGeom.Camera?
    {
      didSet
      {
        let path = camera.map { String($0.GetPrim().GetPath().string) }
        lock.withLock { _lookedThrough = path }
      }
    }

    private var _lookedThrough: String?
    /// How far a script has moved each camera the viewport looks through, in stage units. This applies to the view
    /// only.
    private var shifts: [String: SIMD3<Double>] = [:]
    /// The camera the viewport looks through, or nil when it shows its own view.
    public var lookedThrough: String?
    {
      lock.withLock { _lookedThrough }
    }

    private var saved: FinalRender.ViewState?
    /// Fits the orbit view's lens to a tall viewport while the view looks through no camera.
    private let tallView = TallViewFit()
    private var posed: [Double]?
    /// How far off the focus sits while it follows something a game moves, and when it was last pulled.
    private var pulled: (distance: Double, time: Double)?
    private var transition: (from: Shot, start: Double)?

    /// Where a view is and what it sees.
    private struct Shot
    {
      var eye: Pixar.GfVec3d
      var rotation: Pixar.GfQuatd
      var fov: Double
      var near: Double?
      var far: Double?

      init(_ view: Hydra.Camera)
      {
        let transform = view.getTransform()
        eye = transform.ExtractTranslation()
        rotation = transform.ExtractRotationQuat()
        fov = 2 * atan(0.5 * Double(view.gfCamera.horizontalAperture) / Double(view.gfCamera.focalLength))
        near = view.nearClipOverride
        far = view.farClipOverride
      }
    }

    public init(hydra: Hydra.RenderEngine,
                akari: Akari.RenderEngine)
    {
      self.hydra = hydra
      self.akari = akari
      isZUp = UsdGeom.getUpAxis(for: hydra.stage) == .z
    }

    /// Where something like a running game holds a camera, as a row major world matrix that is read in place of the
    /// stage's transform. It is nil when the stage places the camera.
    public var heldTransform: (@Sendable (String) -> SIMD16<Double>?)?

    /// Moves the camera at `path` by `offset` in stage units while the viewport looks through it, keeping its rotation.
    /// Only the view follows it. The stage and a final render keep the camera where it is authored, and the move is
    /// forgotten once the viewport leaves the camera or the stage changes.
    public func shift(_ path: String,
                      by offset: SIMD3<Double>)
    {
      lock.withLock { shifts[path, default: .zero] += offset }
    }

    /// Returns where the camera at `path` stands now in stage units, including its shift. Run it on the frame queue.
    public func eye(of path: String) -> SIMD3<Double>?
    {
      guard let hydra else { return nil }

      let prim = hydra.stage.getPrim(at: path)
      guard prim.isValid else { return nil }

      var transform = UsdGeom.Camera(prim).GetCamera(Usd.TimeCode(hydra.currentTimeCode)).transform
      if let held = heldTransform?(path) { transform.simd = held }
      let t = transform.ExtractTranslation()
      let shift = lock.withLock { shifts[path] } ?? .zero
      return SIMD3(t[0], t[1], t[2]) + shift
    }

    /// Looks through the camera at `path`, or goes back to the viewport's own view when it is `nil`.
    public func look(through path: String?)
    {
      lock.withLock { request = .some(path) }
    }

    /// Forgets the camera and its saved view, since they belong to a stage that is gone.
    public func adoptStage()
    {
      if let hydra { isZUp = UsdGeom.getUpAxis(for: hydra.stage) == .z }

      camera = nil
      saved = nil
      posed = nil
      transition = nil
      lock.withLock
      {
        request = nil
        shifts = [:]
      }
    }

    /// The fraction of the viewport height that the render frame fills, leaving a margin around it.
    public static func frameHeight(viewAspect: Double,
                                   aspect: Double) -> Double
    {
      0.9 * min(1, viewAspect / max(aspect, 0.001))
    }

    private func show(_ titles: [Title])
    {
      let hasChanged = lock.withLock
      {
        defer { _titles = titles }
        return titles != _titles
      }
      if hasChanged, let onTitles { Task { @MainActor in onTitles() } }
    }

    /// Poses the viewport on the frame queue before each frame.
    func update()
    {
      guard let hydra, let akari else { return }

      let (request, aspect) = lock.withLock
      {
        defer { self.request = nil }
        return (self.request, _aspect)
      }

      Pixar.HdAkariFindMovers(hydra.stage)

      let view = hydra.viewCamera
      let now = ProcessInfo.processInfo.systemUptime

      if let request
      {
        let next = request.map { UsdGeom.Camera(hydra.stage.getPrim(at: $0)) }
        if let next, next.GetPrim().isValid
        {
          if saved == nil { saved = FinalRender.ViewState(view, timeCode: hydra.currentTimeCode) }
          transition = (Shot(view), now)
          camera = next
        }
        else if camera != nil
        {
          transition = (Shot(view), now)
          camera = nil
        }

        posed = nil
      }

      if let posed, posed != Self.placement(view)
      {
        orbitAhead(view)
        leave(notify: camera != nil)
        return
      }

      show(Title.read(hydra.stage, at: hydra.currentTimeCode))
      akari.labfx.syncWorld(hydra.stage, at: hydra.currentTimeCode)
      akari.labfx.usdFogDisturbers = FinalRender.fogDisturbers(hydra.stage, hydra.currentTimeCode)

      let fogSim = akari.labfx.fogSim
      let time = hydra.currentTimeCode
      let zUp = UsdGeom.getUpAxis(for: hydra.stage) == .z
      isZUp = zUp

      let fps = Pixar.HdAkariTimeCodesPerSecond(hydra.stage)
      akari.labfx.waterTime = time / (fps > 0 ? fps : 24) * FinalRender.waterTimeScale(hydra.stage, time)
      akari.labfx.sceneFrameRate = fps > 0 ? fps : 24
      akari.labfx.fogSimRequest =
      { [hydra] in
        FinalRender.advanceFogSim(fogSim,
                                  stage: hydra.stage,
                                  to: time,
                                  zUp: zUp,
                                  framesPerSecond: fps,
                                  preview: true)
      }

      akari.labfx.focusObjectDistance = focusDistance(view,
                                                      settings: akari.authoredSettings.depthOfField,
                                                      stage: hydra.stage,
                                                      time: time,
                                                      now: now)

      if camera == nil, transition == nil { tallView.fit(view, size: akari.viewportSize) }

      guard camera != nil || transition != nil else { return }

      let size = akari.viewportSize
      guard size.width > 1, size.height > 1 else { return }

      if let camera
      {
        let viewAspect = Double(size.width) / Double(size.height)
        let name = camera.GetPrim().GetPath().string
        let path = std.string(name)
        var shot = camera.GetCamera(Usd.TimeCode(hydra.currentTimeCode))
        var fitted = aspect * Self.frameHeight(viewAspect: viewAspect, aspect: aspect)
        if let held = heldTransform?(String(name))
        {
          var transform = Gf.Matrix4d(1)
          transform.simd = held
          shot.SetTransform(transform)

          // A running game fills the view with its lens from top to bottom and leaves no border around a render frame.
          if shot.verticalAperture > 0
          {
            fitted = Double(shot.horizontalAperture) / Double(shot.verticalAperture)
          }
        }

        // A script that moves the camera moves the view with it, without touching the stage.
        if let shift = lock.withLock({ shifts[String(name)] })
        {
          var transform = shot.transform
          let t = transform.ExtractTranslation()
          _ = transform.SetTranslateOnly(Pixar.GfVec3d(t[0] + shift.x, t[1] + shift.y, t[2] + shift.z))
          shot.transform = transform
        }

        FinalRender.pose(view,
                         from: shot,
                         aspect: fitted,
                         isZUp: isZUp)

        let shutter = Pixar.HdAkariCameraShutter(hydra.stage, path, hydra.currentTimeCode)
        akari.labfx.usdCameraShutter = SIMD2(Float(shutter.open), Float(shutter.close))
        akari.labfx.usdCameraLens = Pixar.HdAkariCameraLensAt(hydra.stage, path, hydra.currentTimeCode)
      }
      else
      {
        akari.labfx.usdCameraShutter = nil
        akari.labfx.usdCameraLens = nil
        saved?.restore(hydra, time: false)
      }

      if let transition
      {
        let t = (now - transition.start) / Self.smoothView
        if t < 1
        {
          apply(Self.blend(transition.from, Shot(view), t * t * (3 - 2 * t)), to: view)
        }
        else
        {
          self.transition = nil
          if camera == nil
          {
            leave(notify: false)
            return
          }

          if let onArrive { Task { @MainActor in onArrive() } }
        }
      }

      posed = Self.placement(view)
    }

    /// Returns how far ahead of the view the focus object's point sits along its view direction.
    ///
    /// An object that a running game moves is followed where the game has it. The focus is pulled to it over a moment,
    /// and it stays put while the object is beside or behind the camera, so the blur never jumps.
    private func focusDistance(_ view: Hydra.Camera,
                               settings: DepthOfFieldSettings,
                               stage: UsdStage,
                               time: Double,
                               now: Double) -> Double?
    {
      guard !settings.focusObject.isEmpty else { return nil }

      var p = [
        settings.focusPoint.x,
        settings.focusPoint.y,
        settings.focusPoint.z,
      ]
      let held = heldTransform?(settings.focusObject)
      if let held
      {
        let point = settings.focusPoint
        p = (0 ..< 3).map { point.x * held[$0] + point.y * held[4 + $0] + point.z * held[8 + $0] + held[12 + $0] }
      }
      else
      {
        _ = Pixar.HdAkariPrimTransformPoint(stage,
                                            std.string(settings.focusObject),
                                            time,
                                            false,
                                            &p)
      }

      let transform = view.getTransform()
      let eye = transform.ExtractTranslation()
      let ahead = transform.TransformDir(Pixar.GfVec3d(0, 0, -1))
      let length = max((ahead[0] * ahead[0] + ahead[1] * ahead[1] + ahead[2] * ahead[2]).squareRoot(), 1e-9)
      let along = ((p[0] - eye[0]) * ahead[0] + (p[1] - eye[1]) * ahead[1] + (p[2] - eye[2]) * ahead[2]) / length

      guard held != nil
      else
      {
        pulled = nil
        return along > 0 ? along : nil
      }

      let nearest = 0.5 / max(Double(akari?.labfx.stageMetersPerUnit ?? 1), 1e-6)
      guard let last = pulled
      else
      {
        pulled = along > nearest ? (along, now) : nil
        return pulled?.distance
      }

      let ease = along > nearest ? 1 - exp(-5 * (now - last.time)) : 0
      let distance = last.distance + (along - last.distance) * ease
      pulled = (distance, now)
      return distance
    }

    private static func blend(_ a: Shot,
                              _ b: Shot,
                              _ t: Double) -> Shot
    {
      var shot = b
      shot.eye = Pixar.GfVec3d(a.eye[0] + (b.eye[0] - a.eye[0]) * t,
                               a.eye[1] + (b.eye[1] - a.eye[1]) * t,
                               a.eye[2] + (b.eye[2] - a.eye[2]) * t)
      shot.rotation = Pixar.GfSlerp(t, a.rotation, b.rotation)
      shot.fov = a.fov + (b.fov - a.fov) * t
      shot.near = b.near ?? a.near
      shot.far = b.far ?? a.far
      return shot
    }

    private func apply(_ shot: Shot,
                       to view: Hydra.Camera)
    {
      var transform = Pixar.GfMatrix4d(1.0)
      _ = transform.SetRotate(shot.rotation)
      _ = transform.SetTranslateOnly(shot.eye)

      var lens = Gf.Camera()
      lens.transform = transform
      lens.focalLength = 50
      lens.horizontalAperture = Float(100 * tan(shot.fov / 2))

      FinalRender.pose(view,
                       from: lens,
                       aspect: 1,
                       isZUp: isZUp)
      view.nearClipOverride = shot.near
      view.farClipOverride = shot.far
    }

    /// Leaves the view where the camera was, with the viewport's own lens, orbiting the point ahead that is nearest to
    /// the old orbit.
    private func orbitAhead(_ view: Hydra.Camera)
    {
      guard let saved else { return }

      let transform = view.getTransform()
      let eye = transform.ExtractTranslation()
      let ahead = transform.TransformDir(Pixar.GfVec3d(0, 0, -1))
      let length = max((ahead[0] * ahead[0] + ahead[1] * ahead[1] + ahead[2] * ahead[2]).squareRoot(), 1e-9)
      let along = ((saved.focus[0] - eye[0]) * ahead[0] + (saved.focus[1] - eye[1]) * ahead[1]
        + (saved.focus[2] - eye[2]) * ahead[2]) / length
      let distance = along > 0.01 ? along : 1

      view.focus = Pixar.GfVec3d(eye[0] + ahead[0] / length * distance,
                                 eye[1] + ahead[1] / length * distance,
                                 eye[2] + ahead[2] / length * distance)
      view.distance = distance
      view.gfCamera = saved.lens
      view.orthographicFraming = saved.framing
      view.nearClipOverride = saved.near
      view.farClipOverride = saved.far
    }

    private func leave(notify: Bool)
    {
      // The free view takes no shutter or lens from the camera it left.
      akari?.labfx.usdCameraShutter = nil
      akari?.labfx.usdCameraLens = nil

      camera = nil
      saved = nil
      posed = nil
      transition = nil
      lock.withLock { shifts = [:] }

      guard notify, let onLeave else { return }
      Task { @MainActor in onLeave() }
    }

    private static func placement(_ view: Hydra.Camera) -> [Double]
    {
      [
        view.rotation[0],
        view.rotation[1],
        view.rotation[2],
        view.focus[0],
        view.focus[1],
        view.focus[2],
        view.distance,
      ]
    }
  }

  /// Widens the orbit view's lens while its viewport is taller than it is wide.
  ///
  /// Every viewport keeps one, the main one through its camera view and every other one through its frame driver, so
  /// each viewport fits its own width.
  final class TallViewFit: @unchecked Sendable
  {
    /// The orbit view's lens as it was last set, before `fit` widened it for a tall viewport.
    private var setLens: (aperture: Float, framing: Double?)?
    /// What `fit` last widened the lens to, and by how much, which tells its own change apart from a new setting.
    private var fittedLens: (aperture: Float, framing: Double?, widen: Double)?

    public init()
    {}

    /// Widens the orbit view's lens while the viewport is taller than it is wide.
    ///
    /// Hydra holds the lens's angle from top to bottom, so a narrow viewport would keep the height of the scene and
    /// cut off its sides. A tall viewport holds the same angle from side to side instead, so it shows the width of
    /// the scene that a square one does and gains height. Viewports wider than they are tall keep the lens as set.
    public func fit(_ view: Hydra.Camera,
                    size: (width: Int, height: Int))
    {
      guard size.width > 1, size.height > 1 else { return }

      var lens = view.gfCamera
      let aperture = lens.horizontalAperture
      let framing = view.orthographicFraming

      // A lens that something else changed since the last fit is taken as the new setting. A change made from the
      // widened lens, like a zoom, is narrowed back by the widening it was made from.
      let last = fittedLens?.widen ?? 1
      var set = setLens ?? (aperture, framing)
      if aperture != fittedLens?.aperture { set.aperture = Float(Double(aperture) / last) }
      if fittedLens == nil || framing != fittedLens?.framing { set.framing = framing.map { $0 / last } }
      setLens = set

      let widen = max(1, Double(size.height) / Double(size.width))
      let widened = Float(Double(set.aperture) * widen)
      let framed = set.framing.map { $0 * widen }
      if widened != aperture
      {
        lens.horizontalAperture = widened
        view.gfCamera = lens
      }

      if framed != framing { view.orthographicFraming = framed }
      fittedLens = (widened, framed, widen)
    }
  }
}
