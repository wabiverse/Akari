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
import HdAkari
import HydraKit
import LabFX
import LabGL

extension Akari.LabFXEngine
{
  /// The per prim shading flags the record sorts meshes by.
  struct PrimFlags
  {
    /// Prims with stylized shading or assembly, which are drawn through the deformer for their per corner vertices.
    var styled: Set<Int32> = []
    /// Prims the transparency pass draws, which are always drawn by the deformer.
    var transparent: Set<Int32> = []
    var emitters: Set<Int32> = []
    /// Prims that are seen only from the front, so their back faces drop out of the view.
    var singleSided: Set<Int32> = []
    /// Prims whose surface encloses a solid, so a ray that goes behind one can come out past its far side.
    var closed: Set<Int32> = []
    var opacity: [Int32: Float] = [:]
    /// Opaque prims whose materials never cut holes in their shadows.
    var solidShadow: Set<Int32> = []
  }

  /// What the captures last recorded, and when.
  struct RecordState
  {
    var restyled = false
    var count = 0
    var at = Date.distantPast
    /// The records that rebuilt the captures, not counting the deformer moving animated meshes.
    var rebuilds = 0
    /// The unique triangles the last record could hold.
    var budget = 0
    /// Whether the last record simplified meshes past what the view asks for, since there was no room for them.
    var isShort = false
    /// Whether every still mesh draws whole, so a camera that moves has nothing to choose again.
    var isWhole = false
    /// The records that drew the static or instanced captures anew.
    var statics = 0
    /// The triangles each static mesh was last drawn with, which a running game never takes away again.
    var levels: [UInt64: Int] = [:]
    /// The constants rows that the still meshes read.
    var materialRows: Set<Int> = []
    /// What the static and instanced captures last recorded.
    var staticKey: UInt64 = 0
    var instancedKey: UInt64 = 0
    /// The unique triangles the static captures last recorded.
    var triangles = 0
    /// Whether the static captures were last chosen for a final render, which keeps every mesh whole.
    var finalRender = false
    /// Whether the static captures carry the edges that a wireframe leaves out. They keep them once one was drawn.
    var keepsEdges = false
  }

  /// How the instances pick their levels.
  struct InstanceLOD
  {
    /// How much coarser than the camera's own pixels the instances pick their levels at, fit to the drawn budget.
    var detail: Float = 1
    /// The pixels a unit radius covers at unit clip w, for the camera's instance cull.
    var pixelScale: Float = 1
    /// Whether `detail` is a record's fit yet, rather than its starting value.
    var fitted = false
  }

  /// The view the static captures were chosen for, and the viewport's eye since then, so they can be chosen again once
  /// it settles somewhere new.
  struct ViewTracking
  {
    var camera: RecordCamera?
    var lastEye = SIMD3<Float>(repeating: .nan)
    var lastForward = SIMD3<Float>(repeating: .nan)
    var lastPixelSize: Float = .nan
    var eyeMoved = Date.distantPast
    var resized = Date.distantPast
    var reframe = false
    var reframedAt = Date.distantPast
    var reframing: Reframing?
    /// Whether the still world changed again while a reframe was being built, so another follows it.
    var reframesAgain = false
  }

  /// The scene split into animated meshes and the rest, each in its own capture, so animated frames only rerecord what
  /// moves.
  struct SceneGeometry
  {
    var staticCapture: LabGLCaptureBuffer?
    /// Whether the gbuffer also drew the late culled static draws this frame, which the back layer then draws too.
    var lateCulled = false
    /// What the shadows and probes draw for the static meshes, either unwelded or with cages for refined meshes.
    var staticShadowCapture: LabGLCaptureBuffer?
    /// When there are too many static triangles to unweld them all, the shadows draw `staticCapture`.
    var staticShadowShared = false
    /// The static instanced prototypes, each drawn once per instance set.
    var staticInstancedCapture: LabGLCaptureBuffer?
    var dynamicCapture: LabGLCaptureBuffer?
    let staticRecorder = Akari.Geom.Recorder(keepsTopology: false)
    /// Keeps the instanced prototypes' caches apart from the static meshes.
    let instancedRecorder = Akari.Geom.Recorder(keepsTopology: false)
    /// Builds the static shadow capture when refined meshes cast shadows from their cages.
    let shadowRecorder = Akari.Geom.Recorder(keepsTopology: false)
    /// Lays the animated meshes out once and deforms them on the gpu every frame.
    private(set) var deformer = Akari.Geom.Deformer()

    /// Every visible mesh by path key, kept current from the scene's drained changes.
    var meshes: [UInt64: Akari.Geom.Recorder.RawMesh] = [:]
    /// The instance sets by key, so the meshes of one prototype share one copy.
    var instanceSets: [UInt64: Akari.Geom.Matrices] = [:]
    /// Each cached mesh's prim id, used to pick meshes out without copying them.
    var primIds: [UInt64: Int32] = [:]
    /// For each mesh, a key of its data and transform.
    var changes: [UInt64: UInt64] = [:]
    /// Meshes that changed after they appeared. They stay dynamic, so a pause doesn't rerecord the static capture.
    var animated: Set<UInt64> = []
    /// Animated meshes the scene took away, which are kept laid out but not drawn.
    var hidden: Set<UInt64> = []
    /// Maps a mesh key to the keys of its per instance fallback copies.
    var expansions: [UInt64: [UInt64]] = [:]
    /// Whether the meshes of each content enclose a solid.
    var closed: [UInt64: Bool] = [:]
    /// Simplified meshes by content and triangle count, kept while they're drawn.
    var details: [UInt64: Detail] = [:]
    var flags = PrimFlags()
    var record = RecordState()
    var instanceLOD = InstanceLOD()
    var view = ViewTracking()

    var staticBatch = BatchSummary()
    var instancedBatch = BatchSummary()
    var dynamicBatch = BatchSummary()
    var cameraCull = CameraCull()
    var visible = VisibleTriangles()
    /// This frame's deformed draws are encoded down to the ones that reach into the camera.
    var dynamicCulled = false
    /// The glass among those draws is encoded on its own.
    var dynamicGlassCulled = false
    /// The instanced capture's instances were culled to the camera this frame.
    var instancesCulled = false

    /// The non empty captures, static first.
    var captures: [LabGLCaptureBuffer]
    {
      [
        staticBatch.isEmpty ? nil : staticCapture,
        instancedBatch.isEmpty ? nil : staticInstancedCapture,
        dynamicBatch.isEmpty ? nil : dynamicCapture,
      ].compactMap(\.self)
    }

    /// Draws what another engine recorded. The meshes it was made from stay with that engine, and what this view culled
    /// away stays here.
    mutating func show(_ other: SceneGeometry)
    {
      staticCapture = other.staticCapture
      staticShadowCapture = other.staticShadowCapture
      staticShadowShared = other.staticShadowShared
      staticInstancedCapture = other.staticInstancedCapture
      dynamicCapture = other.dynamicCapture
      deformer = other.deformer

      flags = other.flags
      record = other.record
      record.levels = [:]
      instanceLOD.detail = other.instanceLOD.detail
      instanceLOD.fitted = other.instanceLOD.fitted

      staticBatch = other.staticBatch
      instancedBatch = other.instancedBatch
      dynamicBatch = other.dynamicBatch
    }

    var staticShadow: LabGLCaptureBuffer?
    {
      staticShadowShared ? staticCapture : staticShadowCapture
    }

    /// What the light probes capture, which is the static scene without what animates. A scene where nothing stands
    /// still has no probes, since baking a lone deforming character meant thousands of views of it for light it leaves
    /// behind.
    var probeCaptures: [LabGLCaptureBuffer]
    {
      [
        staticBatch.isEmpty ? nil : staticShadow,
        instancedBatch.isEmpty ? nil : staticInstancedCapture,
      ].compactMap(\.self)
    }

    var shadowCaptures: [LabGLCaptureBuffer]
    {
      [
        staticBatch.isEmpty ? nil : staticShadow,
        instancedBatch.isEmpty ? nil : staticInstancedCapture,
        dynamicBatch.isEmpty ? nil : dynamicCapture,
      ].compactMap(\.self)
    }
  }

  /// The view the static captures are chosen for.
  struct RecordCamera
  {
    var planes: [SIMD4<Float>]
    var eye: SIMD3<Float>
    /// How wide a pixel is at unit distance, or at any distance when the view is orthographic.
    var pixelSize: Float
    var orthographic: Bool
    /// The viewport's view, with its half angle widened by `margin`.
    var forward: SIMD3<Float>
    var cone: Float
    static let margin: Float = 20 * .pi / 180

    init(view: Akari.Matrix4,
         projection: Akari.Matrix4,
         height: Int,
         frustum: Bool,
         around: Bool = false)
    {
      let m = (projection * view).simd
      func row(_ i: Int) -> SIMD4<Float>
      {
        SIMD4(m.columns.0[i],
              m.columns.1[i],
              m.columns.2[i],
              m.columns.3[i])
      }

      planes = !frustum ? [] : [
        row(3) + row(0),
        row(3) - row(0),
        row(3) + row(1),
        row(3) - row(1),
        row(3),
      ].map
      {
        $0 / max(Akari.Math.length(SIMD3($0.x, $0.y, $0.z)), 1e-12)
      }

      let camera = Akari.Camera(view: view, projection: projection)
      pixelSize = max(camera.pixelSize(at: 1, viewportHeight: height), 1e-9)
      orthographic = camera.isOrthographic

      eye = view.inverse().transform(.zero)
      forward = Akari.Math.unit(view.inverse().transform(SIMD3(0, 0, -1)) - eye)

      // A parallel view sees everything in front of its plane, so only a perspective view culls by cone.
      let half = camera.halfSize(at: 1)
      // A game's camera turns all the time, so what stands behind it counts as much as what it sees.
      cone = frustum
        || orthographic
        || around ? .pi : min(atan(Akari.Math.length(half)) + Self.margin, .pi)
    }

    /// Returns the pixels a radius covers at a distance, which an orthographic view ignores.
    func pixelRadius(_ radius: Float,
                     at distance: Float) -> Float
    {
      radius / (orthographic ? pixelSize : pixelSize * distance)
    }

    /// Returns the radius in pixels a sphere covers, which is zero when it's out of view or under half a pixel.
    func pixels(center: SIMD3<Float>,
                radius: Float) -> Float
    {
      for p in planes where Akari.Math.dot(SIMD3(p.x, p.y, p.z), center) + p.w < -radius
      {
        return 0
      }

      let distance = max(Akari.Math.distance(center, eye), 1e-4)
      var px = pixelRadius(radius, at: distance)
      if cone < .pi, acos(min(max(Akari.Math.dot(center - eye, forward) / distance, -1), 1)) - asin(min(radius / distance, 1)) > cone
      {
        px /= 3
      }

      return px < 0.5 ? 0 : px
    }
  }

  /// A mesh simplified to the screen it covers.
  struct Detail
  {
    var points: Pixar.VtVec3fArray
    var tris: Pixar.VtVec3iArray
    var uvs: Pixar.VtVec2fArray
    /// The original of each triangle when the mesh was pruned. It is empty when the mesh was clustered.
    var sources: Pixar.VtIntArray
  }

  /// What a recorded batch leaves behind for bounds and shadow casters.
  struct BatchSummary
  {
    var bounds: (min: SIMD3<Float>, max: SIMD3<Float>)?
    var casterBounds: [Float] = []
    var casterKeys: [UInt64] = []
    /// How many triangles its meshes draw, with an instanced mesh counted once for each copy.
    var triangles = 0
    /// The prims in each draw that the shadows make of it.
    var shadowPrims: [Set<Int32>] = []

    var isEmpty: Bool
    {
      bounds == nil
    }
  }

  func createCaptures() -> Bool
  {
    guard
      let staticCapture = labgl.captureCreate(),
      let staticShadowCapture = labgl.captureCreate(),
      let staticInstancedCapture = labgl.captureCreate(),
      let dynamicCapture = labgl.captureCreate()
    else { return false }

    // A capture made after another one was destroyed can come back still holding that one's draws.
    for capture in [
      staticCapture,
      staticShadowCapture,
      staticInstancedCapture,
      dynamicCapture,
    ]
    {
      labgl.captureClear(capture)
    }

    geometry.staticCapture = staticCapture
    geometry.staticShadowCapture = staticShadowCapture
    geometry.staticInstancedCapture = staticInstancedCapture
    geometry.dynamicCapture = dynamicCapture
    runtime.setMeshCapture(.meshStatic, buffer: staticCapture)
    return true
  }

  /// Points the graph's geometry passes at this engine.
  func attachGeometryPasses()
  {
    let userdata = Unmanaged.passUnretained(self).toOpaque()
    runtime.setPassCallback(.drawDynamicGeometry,
                            callback: akariDynamicGeometryCallback,
                            userdata: userdata)
    runtime.setPassCallback(.drawDynamicGlass,
                            callback: akariDynamicGlassCallback,
                            userdata: userdata)
    runtime.setPassCallback(.drawStaticInstancedGeometry,
                            callback: akariStaticInstancedGeometryCallback,
                            userdata: userdata)
    runtime.setPassCallback(.drawStaticGeometryBack,
                            callback: akariStaticGeometryBackCallback,
                            userdata: userdata)
    runtime.setPassCallback(.drawStaticInstancedGeometryBack,
                            callback: akariStaticInstancedGeometryBackCallback,
                            userdata: userdata)
    runtime.setPassCallback(.drawDynamicGeometryBack,
                            callback: akariDynamicGeometryBackCallback,
                            userdata: userdata)
  }

  func destroyCaptures()
  {
    releaseVisibleTriangles()

    for capture in [
      geometry.staticCapture,
      geometry.staticShadowCapture,
      geometry.staticInstancedCapture,
      geometry.dynamicCapture,
    ].compactMap(\.self)
    {
      labgl.captureDestroy(capture)
    }

    geometry = SceneGeometry()
  }

  /// Drops what the scene that went away cached, since its meshes would otherwise stay recorded under the new stage.
  func adoptScene(_ id: UInt64)
  {
    // The first scene of a session has nothing cached yet, and only a replacement does.
    let previous = lastSceneId
    lastSceneId = id
    guard previous != 0 else { return }

    if ownsScene { destroyCaptures() }
    releaseOutline()
    guard ownsScene ? createCaptures() : true, createOutlineCapture()
    else
    {
      // Keeping the old id makes the next frame try again, instead of drawing nothing for the whole scene.
      lastSceneId = previous
      return
    }

    lastGeometryRevision = 0
    sceneBounds = nil
    probes.automaticBox = nil
    water = nil
    waterKeys = []
    waterSheets = [:]
    waterBeds = [:]
    styles.revision = .max
    styles.transparent = []
    styles.emitters = []
    styles.singleSided = []
    styles.closed = []
    styles.opacity = [:]
    styles.solidShadow = []
    pointLights.slots = []
    pointLights.meshLights = [:]
    pointLights.mains = []
    pointLights.mainSince = [:]
    pointLights.importance = [:]
    pointLights.positions = [:]
    pointLights.following = []
    shadowAtlas.mainSlots = []
    forgetGlassCaustics()
    transparency.glassMapKey = 0
    transparency.glassMapsDrawn = false

    // A new scene counts its revisions from the start again, so each sync below is made to run rather than trusted to
    // see a change.
    forceDomeReload = true
    atmosphere.revision = .max
    volumes.revision = .max
    probes.overrideRevision = .max
    probes.overrides = []
    probes.structuralRevision = 0
    environment.sunSceneBounds = nil
    environment.authoredSun = .dome("\u{0}")
    shadowAtlas.forgetScene()
    if ownsScene { lightProbes.forgetScene() }
    glassCaustics.forgetRays()
    resetHistory()
  }

  /// Every pass that replays the deformed draws looks through the camera, so it skips the ones wholly outside it.
  fileprivate func drawDynamicGeometry()
  {
    guard !geometry.dynamicBatch.isEmpty, let dynamicCapture = geometry.dynamicCapture else { return }
    guard geometry.dynamicCulled else { return labgl_capturePlaybackIndirect(dynamicCapture) }
    labgl.capturePlaybackIndirectCulled(dynamicCapture, slot: Self.dynamicCameraSlot)
  }

  /// The transparent passes throw away everything that isn't glass, so they only draw the glass.
  fileprivate func drawDynamicGlass()
  {
    guard
      geometry.dynamicGlassCulled,
      !geometry.dynamicBatch.isEmpty,
      let dynamicCapture = geometry.dynamicCapture
    else { return drawDynamicGeometry() }
    labgl.capturePlaybackIndirectCulled(dynamicCapture, slot: Self.dynamicCameraGlassSlot)
  }

  fileprivate func drawStaticInstancedGeometry()
  {
    guard !geometry.instancedBatch.isEmpty, let capture = geometry.staticInstancedCapture else { return }
    if geometry.instancesCulled { labgl.capturePlaybackInstancesCulled(capture, slot: 0) }
    else { labgl.capturePlayback(capture) }
  }

  // Culls front faces for the back layer, then turns culling off again, as every later pass expects.

  private func withFrontFacesCulled(_ draw: () -> Void)
  {
    // The gl face names, spelled out since two modules both declare the back one.
    let front = GLenum(0x0404)
    let back = GLenum(0x0405)

    gl.enable(GL_CULL_FACE)
    gl.cullFace(front)
    draw()
    gl.cullFace(back)
    gl.disable(GL_CULL_FACE)
  }

  fileprivate func drawStaticGeometryBack()
  {
    guard let capture = geometry.staticCapture else { return }
    withFrontFacesCulled
    {
      // The same camera culled draws the gbuffer replayed, early and late, or every draw when culling failed.
      guard geometry.cameraCull.encoded else { return labgl_capturePlaybackIndirect(capture) }
      labgl.capturePlaybackIndirectCulled(capture, slot: UInt32(Self.cameraCullSlot))
      drawVisibleTriangles(slot: Self.visibleBackSlot)
      if geometry.lateCulled
      {
        labgl.capturePlaybackIndirectCulled(capture,
                                            slot: UInt32(Self.cameraLateCullSlot))
      }
    }
  }

  fileprivate func drawStaticInstancedGeometryBack()
  {
    withFrontFacesCulled { drawStaticInstancedGeometry() }
  }

  fileprivate func drawDynamicGeometryBack()
  {
    withFrontFacesCulled { drawDynamicGeometry() }
  }
}

/// `Runtime.setPassCallback` takes a plain c function pointer.
private func akariDynamicGeometryCallback(_ userdata: UnsafeMutableRawPointer?,
                                          _: Int32,
                                          _: Int32)
{
  guard let userdata else { return }
  Unmanaged<Akari.LabFXEngine>.fromOpaque(userdata).takeUnretainedValue().drawDynamicGeometry()
}

/// `Runtime.setPassCallback` takes a plain c function pointer.
private func akariDynamicGlassCallback(_ userdata: UnsafeMutableRawPointer?,
                                       _: Int32,
                                       _: Int32)
{
  guard let userdata else { return }
  Unmanaged<Akari.LabFXEngine>.fromOpaque(userdata).takeUnretainedValue().drawDynamicGlass()
}

/// `Runtime.setPassCallback` takes a plain c function pointer.
private func akariStaticGeometryBackCallback(_ userdata: UnsafeMutableRawPointer?,
                                             _: Int32,
                                             _: Int32)
{
  guard let userdata else { return }
  Unmanaged<Akari.LabFXEngine>.fromOpaque(userdata).takeUnretainedValue().drawStaticGeometryBack()
}

/// `Runtime.setPassCallback` takes a plain c function pointer.
private func akariStaticInstancedGeometryBackCallback(_ userdata: UnsafeMutableRawPointer?,
                                                      _: Int32,
                                                      _: Int32)
{
  guard let userdata else { return }
  Unmanaged<Akari.LabFXEngine>.fromOpaque(userdata).takeUnretainedValue().drawStaticInstancedGeometryBack()
}

/// `Runtime.setPassCallback` takes a plain c function pointer.
private func akariDynamicGeometryBackCallback(_ userdata: UnsafeMutableRawPointer?,
                                              _: Int32,
                                              _: Int32)
{
  guard let userdata else { return }
  Unmanaged<Akari.LabFXEngine>.fromOpaque(userdata).takeUnretainedValue().drawDynamicGeometryBack()
}

/// `Runtime.setPassCallback` takes a plain c function pointer.
private func akariStaticInstancedGeometryCallback(_ userdata: UnsafeMutableRawPointer?,
                                                  _: Int32,
                                                  _: Int32)
{
  guard let userdata else { return }
  Unmanaged<Akari.LabFXEngine>.fromOpaque(userdata).takeUnretainedValue().drawStaticInstancedGeometry()
}
