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
import protocol SwiftCrossUI.ObservableObject
import class SwiftCrossUI.Published

extension Kraken
{
  /// How the sculpt viewport shades the surface.
  enum SculptShading: String, CaseIterable
  {
    case clay = "Clay"
    case studio = "Studio"
    case painterly = "Painterly"

    var symbol: String
    {
      switch self
      {
        case .clay: "circle.fill"
        case .studio: "light.max"
        case .painterly: "paintpalette.fill"
      }
    }
  }

  /// Where pencil and tube strokes land.
  enum SculptPlacement: String, CaseIterable
  {
    case surface = "Surface"
    case view = "View Plane"
  }

  /// The part of the surface that a fill paints.
  enum SculptFill: String, CaseIterable
  {
    case everywhere = "Everywhere"
    case hollows = "Hollows"
    case edges = "Edges"
  }

  /// How fine the sculpt's voxels are.
  enum SculptDetail: String, CaseIterable
  {
    case low = "Low"
    case medium = "Medium"
    case high = "High"
    case ultra = "Ultra"

    /// The level a sculpt starts at, which is the resolution digital clay usually opens with.
    static let standard = SculptDetail.medium

    /// The number of voxels across the widest side of what is sculpted.
    var across: Float
    {
      switch self
      {
        case .low: 64
        case .medium: 128
        case .high: 256
        case .ultra: 512
      }
    }

    /// The voxel size for a sculpt whose unit is half its widest side.
    var voxel: Float
    {
      2 / across
    }

    static func nearest(_ voxel: Float) -> SculptDetail
    {
      allCases.min { abs($0.voxel - voxel) < abs($1.voxel - voxel) } ?? standard
    }
  }

  /// A pointer sample from the viewport, with the camera it was seen through.
  struct SculptPointer
  {
    var origin: SIMD3<Float>
    var direction: SIMD3<Float>
    var eye: SIMD3<Float>
    var forward: SIMD3<Float>
    /// The world size of a pixel one unit in front of the eye, or anywhere for an orthographic view.
    var pixelScale: Float
    var perspective: Bool
    var pressure: Float = 1
    var invert = false
    var smooth = false
    /// Where the pointer is in space, for one that isn't tied to the surface under it.
    var place: SIMD3<Float>?

    func pixelSize(at p: SIMD3<Float>) -> Float
    {
      perspective ? max(Akari.Math.dot(p - eye, forward), 1e-4) * pixelScale : pixelScale
    }

    /// Returns where the ray meets the plane through `point` that faces the camera.
    func onPlane(through point: SIMD3<Float>) -> SIMD3<Float>
    {
      let denominator = Akari.Math.dot(direction, forward)
      guard abs(denominator) > 1e-6 else { return point }
      return origin + direction * (Akari.Math.dot(point - origin, forward) / denominator)
    }
  }

  /// One grease pencil stroke in the sculpt's space.
  struct SculptPencilStroke
  {
    var points: [SIMD3<Float>] = []
    var widths: [Float] = []
    var color = SIMD3<Float>(0.6, 0.05, 0.08)
    var opacity: Float = 1
  }

  /// One undoable sculpt change.
  enum SculptStep
  {
    case volume([SIMD3<Int32>: SculptBrickState])
    case pencil([SculptPencilStroke])
    case whole(SculptVolume, [SculptPencilStroke])
  }

  /// The sculpting session, with its tools and settings, the volume and its mesh, strokes and undo.
  @MainActor
  final class Sculpt: BrushHolder
  {
    /// What every sculpting setting starts at, and what its menu resets it to.
    enum Defaults
    {
      static let brush = SculptBrush.clay
      static let radius = Brush.radius
      static let falloff = SculptFalloff.smooth
      static let mirror = MirrorAxes([.x])
      static let invert = false
      static let lazy = 0.0
      static let pressureSize = true
      static let pressureStrength = true
      static let paintsWhileSculpting = false
      static let fingersSculpt = true

      static let paint = SIMD3<Double>(0.93, 0.89, 0.86)
      static let gloss = 0.15

      static let shading = SculptShading.studio
      static let lightAngle = 35.0
      static let lightHeight = 38.0
      static let rim = 0.55
      static let ambient = 0.22
      static let warmth = 0.45
      static let cavity = 0.6
      static let lighting = 1.0
      static let clayColor = SIMD3<Double>(0.74, 0.62, 0.55)
      static let backgroundColor = SIMD3<Double>(0.24, 0.24, 0.24)
      static let showsBackdrop = false
      static let backdropBrushwork = 1.0
      static let backdropScale = 1.0
      static let backgroundTop = SIMD3<Double>(0.05, 0.06, 0.08)
      static let backgroundBottom = SIMD3<Double>(0.26, 0.31, 0.37)

      static let strokeSize = 7.0
      static let strokeLength = 2.6
      static let strokeDensity = 0.75
      static let abstraction = 3.5
      static let canvasGrain = 0.35
      static let lostEdges = 0.5
      static let bands = 5.0

      static let pencilColor = SIMD3<Double>(0.62, 0.04, 0.09)
      static let pencilWidth = 6.0
      static let pencilOpacity = 1.0
      static let placement = SculptPlacement.surface
      static let fill = SculptFill.everywhere

      static let shape = SculptShape.sphere
      static let combine = SculptCombine.add
      static let detail = SculptDetail.standard
      static let showsMask = true
      static let showsReference = true
      static let referenceOpacity = 0.35
      static let writesSplats = true
    }

    @Published var tool = SculptTool.brush

    @Published var brush = Defaults.brush
    {
      didSet
      {
        strength = strengths[brush] ?? brush.defaultStrength
        tool = .brush
        if !brush.isTool { sculptingBrush = brush }
      }
    }

    /// The brush radius in screen points.
    @Published var radius = Defaults.radius
    @Published var strength = Defaults.brush.defaultStrength
    {
      didSet { strengths[brush] = strength }
    }

    @Published var falloff = Defaults.falloff
    @Published var mirror = Defaults.mirror
    @Published var invert = Defaults.invert
    @Published var lazy = Defaults.lazy
    @Published var pressureSize = Defaults.pressureSize
    @Published var pressureStrength = Defaults.pressureStrength
    @Published var paintsWhileSculpting = Defaults.paintsWhileSculpting
    /// Fingers sculpt until a pencil is seen, and after that they only steer the view.
    @Published var fingersSculpt = Defaults.fingersSculpt

    @Published var paint = Defaults.paint
    @Published var gloss = Defaults.gloss

    @Published var shading = Defaults.shading
    @Published var lightAngle = Defaults.lightAngle
    @Published var lightHeight = Defaults.lightHeight
    @Published var rim = Defaults.rim
    @Published var ambient = Defaults.ambient
    @Published var warmth = Defaults.warmth
    @Published var cavity = Defaults.cavity
    /// How much the lights shade the paint. It is low for paint projected from a picture that already holds its own
    /// lighting.
    @Published var lighting = Defaults.lighting
    @Published var clayColor = Defaults.clayColor
    /// The plain color behind the sculpt while the backdrop is off.
    @Published var backgroundColor = Defaults.backgroundColor
    /// Whether the painted backdrop shows behind the sculpt.
    @Published var showsBackdrop = Defaults.showsBackdrop
    /// How strongly the backdrop's brush strokes show over its two colors.
    @Published var backdropBrushwork = Defaults.backdropBrushwork
    /// How big the backdrop's brush strokes are, where 1 is their usual size.
    @Published var backdropScale = Defaults.backdropScale
    @Published var backgroundTop = Defaults.backgroundTop
    @Published var backgroundBottom = Defaults.backgroundBottom

    /// The stroke size of the painterly look, in points.
    @Published var strokeSize = Defaults.strokeSize
    @Published var strokeLength = Defaults.strokeLength
    @Published var strokeDensity = Defaults.strokeDensity
    @Published var abstraction = Defaults.abstraction
    @Published var canvasGrain = Defaults.canvasGrain
    @Published var lostEdges = Defaults.lostEdges
    @Published var bands = Defaults.bands

    @Published var pencilColor = Defaults.pencilColor
    @Published var pencilWidth = Defaults.pencilWidth
    @Published var pencilOpacity = Defaults.pencilOpacity
    @Published var placement = Defaults.placement
    @Published var fill = Defaults.fill

    @Published var shape = Defaults.shape
    @Published var combine = Defaults.combine
    @Published var detail = Defaults.detail
    /// The voxel size that the next remesh makes, in the sculpt's own units.
    @Published var remeshVoxel = Double(Defaults.detail.voxel)
    /// True while a remesh resamples the volume. Strokes and whole edits wait for it.
    @Published var isRemeshing = false
    /// The number of triangles in the sculpt surface itself, which is far more than the thinned copy the scene gets.
    @Published var surfaceFaces = 0
    @Published var showsMask = Defaults.showsMask

    /// The image the sculpt follows, shown over the viewport and projected as paint.
    @Published var reference: SculptReference?
    @Published var showsReference = Defaults.showsReference
    @Published var referenceOpacity = Defaults.referenceOpacity
    var referenceRevision = 0
    @Published var writesSplats = Defaults.writesSplats
    /// Whether the row of brushes along the bottom of the viewport shows.
    @Published var showsShelf = true
    /// Whether the brush's circle follows the pointer.
    @Published var showsRing = true
    /// The brush to go back to from a tool, which is the last one picked under the viewport.
    private(set) var sculptingBrush = Defaults.brush
    /// The drag of a tool that moves the clay.
    var drag: SculptDrag?
    @Published var status = ""
    {
      didSet { layout?.status = status }
    }

    /// Bumped when the viewport should frame the whole sculpt again.
    var frameRequest = 0

    /// A view that the viewport takes on its next frame instead of framing everything.
    var requestedCamera: SculptCamera?
    /// The height, in the scene viewport's own pixels, that the requested view was seen at, so a shorter viewport
    /// widens it to match.
    var requestedHeight: Float?

    /// Where the viewport last looked, kept here since the tab builds a new view every time it shows.
    var viewCamera: SculptCamera?

    /// The camera the reference was last projected from. The viewport reads detail finer than the voxel paint back from
    /// the picture.
    var projection: (camera: SculptCamera, aspect: Float)?

    /// The sculpt's root prim, which is nil until the first write gives it one.
    @Published var primPath: String?
    /// The prim being opened, so an open that finishes after the selection has moved on is dropped.
    var opening: String?
    /// How big the sculpt's space is, so a detail level spans the same share of a small mesh and a large one.
    var unit: Float = 1
    /// The rotation that stands a z up scene upright for the viewport, which keeps y up.
    var upright = Akari.Math.Float4x4.identity
    /// Where the sculpt's own space sits in the viewport's upright world.
    var frame = Akari.Math.Float4x4.identity
    /// The scene's other meshes around the sculpt, as flat shaded triangles in the upright world.
    var scene: [SculptVertex] = []
    /// The mesh that each run of the scene's vertices came from, to find the one under the pointer.
    var scenePieces: [(path: String, vertices: Range<Int>)] = []
    var sceneRevision = 0

    var strengths: [SculptBrush: Double] = [:]
    var volume: SculptVolume
    var chunks: [SIMD3<Int32>: SculptChunk] = [:]
    var dirty: Set<SIMD3<Int32>> = []

    /// Meshes that the renderer has yet to take, with nil for bricks whose surface went away.
    var uploads: [SIMD3<Int32>: SculptChunk?] = [:]
    /// Set when every mesh changed at once, so the renderer starts over.
    var meshReset = true

    var pencil: [SculptPencilStroke] = []
    var pencilRevision = 0

    /// Bumped on every change that the viewport shows.
    var revision = 0

    /// Where the brush ring sits on the surface, and how wide it is.
    typealias Ring = (center: SIMD3<Float>, normal: SIMD3<Float>, radius: Float)

    /// The brush under the pointer, for the ring that the viewport draws.
    var cursor: Ring?

    /// The newest pointer of a stroke that the worker is laying. The ring follows it ahead of the worker.
    private var aim: SculptPointer?

    weak var layout: Layout?
    weak var viewport: SculptView?

    private var undoStack: [SculptStep] = []
    private var redoStack: [SculptStep] = []
    /// A pencil stroke in progress, drawn on the main thread.
    private var stroke: Stroke?
    private var pending: [SculptPointer] = []

    /// Lays volume strokes on a queue of its own. While one runs, the volume belongs to it alone.
    let stroker = SculptStroker()
    private var volumeStroke = false
    private var writeTimer: Timer?
    /// Writes go to the scene through here one at a time, so an older one never lands on top of a newer one.
    let writer = DispatchQueue(label: "kraken.sculpt.write", qos: .userInitiated)

    /// A stroke in progress.
    private struct Stroke
    {
      var brush: SculptBrush
      var invert: Bool
      var record: [SIMD3<Int32>: SculptBrickState] = [:]
      var touched: Set<SIMD3<Int32>> = []
      var anchor: SIMD3<Float>
      var last: SIMD3<Float>
      var steady: SIMD3<Float>
      var radius: Float
      var travelled: Float = 0
      /// Where the last dab went, so tube segments join end to end.
      var dabbed: SIMD3<Float>?
      var pencil: SculptPencilStroke?
      var began = Date()
    }

    init()
    {
      volume = SculptVolume(voxel: SculptDetail.standard.voxel)
      if let path = Kraken.parseArgs().sculptReference { loadReference(URL(fileURLWithPath: path)) }
      stroker.deliver =
      { [weak self] in
        DispatchQueue.main.async { MainActor.assumeIsolated { self?.absorb() } }
      }
    }

    var isStroking: Bool
    {
      stroke != nil
        || volumeStroke
        || drag != nil
    }

    /// Waits for the stroke worker and takes in what it made, before the main thread touches the volume.
    func settle()
    {
      if !stroker.isIdle { stroker.wait() }
      absorb()

      // a whole edit clears the surface until the next frame, and whoever settles is about to read it
      remesh()
    }

    /// The face count as meshes arrive. It is published only once a stroke ends, so panels don't rebuild in the middle
    /// of a stroke.
    private var faceTally = 0

    /// Takes in the meshes, brush ring and undo step that the stroke worker handed over.
    func absorb()
    {
      var settled = !volumeStroke
      for news in stroker.collect()
      {
        for (k, mesh) in news.meshes
        {
          faceTally += (mesh?.indices.count ?? 0) / 3 - (chunks[k]?.indices.count ?? 0) / 3
          chunks[k] = mesh
          uploads.updateValue(mesh, forKey: k)
        }

        if !news.meshes.isEmpty { revision += 1 }
        if let ring = news.cursor { cursor = volumeStroke ? ringUnderPointer(ring) : ring }
        if news.done { settled = true }
        if let record = news.record
        {
          push(.volume(record))
          scheduleWrite()
        }
      }

      if settled, faceTally != surfaceFaces { surfaceFaces = faceTally }
    }

    var canUndo: Bool
    {
      !undoStack.isEmpty
    }

    /// The paint color that brushes lay down, with gloss in alpha.
    var paintBytes: SIMD4<UInt8>
    {
      let c = Akari.Math.clamp(paint, .zero, SIMD3(repeating: 1)) * 255
      return SIMD4(UInt8(c.x.rounded()),
                   UInt8(c.y.rounded()),
                   UInt8(c.z.rounded()),
                   UInt8((min(max(gloss, 0), 1) * 255).rounded()))
    }

    // MARK: setup

    /// Meshes every brick on whichever queue made the volume, so the sculpt shows as it opens.
    nonisolated static func meshAll(_ volume: SculptVolume) -> [SIMD3<Int32>: SculptChunk]
    {
      let keys = Array(volume.bricks.keys)
      var out: [SIMD3<Int32>: SculptChunk] = [:]
      out.reserveCapacity(keys.count)
      for (k, mesh) in zip(keys, SculptMesher.mesh(volume, keys))
      {
        if let mesh { out[k] = mesh }
      }
      return out
    }

    func adopt(_ next: SculptVolume,
               pencil strokes: [SculptPencilStroke],
               path: String,
               unit: Float = 1,
               frame: Akari.Math.Float4x4 = Akari.Math.Float4x4.identity,
               meshed: [SIMD3<Int32>: SculptChunk]? = nil)
    {
      settle()
      volume = next
      pencil = strokes
      primPath = path
      self.unit = unit
      self.frame = frame
      followVoxel()
      undoStack.removeAll()
      redoStack.removeAll()
      pencilRevision += 1
      guard let meshed else { return remeshAll() }

      chunks = meshed
      faceTally = meshed.values.reduce(0) { $0 + $1.indices.count / 3 }
      surfaceFaces = faceTally
      uploads.removeAll()
      meshReset = true
      dirty.removeAll()
      revision += 1
    }

    /// Lets go of the sculpt without writing it, for when its prim was deleted or its scene was closed.
    func close()
    {
      settle()
      writeTimer?.invalidate()
      writeTimer = nil
      opening = nil
      primPath = nil
      volume = SculptVolume(voxel: SculptDetail.standard.voxel)
      pencil = []
      pencilRevision += 1
      undoStack.removeAll()
      redoStack.removeAll()
      remeshAll()
    }

    func remeshAll()
    {
      chunks.removeAll()
      faceTally = 0
      surfaceFaces = 0
      uploads.removeAll()
      meshReset = true
      dirty = Set(volume.bricks.keys)
      revision += 1
    }

    // MARK: strokes

    /// Returns the brush that a stroke uses, which smooths while shift is held.
    private func activeBrush(_ pointer: SculptPointer) -> SculptBrush
    {
      pointer.smooth && brush != .pencil ? .smooth : brush
    }

    /// Returns where a pencil or tube point lands, either on the surface or on the plane facing the camera.
    private func place(_ pointer: SculptPointer,
                       near: SIMD3<Float>?) -> SIMD3<Float>?
    {
      if let hit = volume.raycast(origin: pointer.origin, direction: pointer.direction)
      {
        return placement == .surface ? hit + volume.normal(hit) * volume.voxel : hit
      }

      guard placement == .view || near != nil else { return nil }
      return pointer.onPlane(through: near ?? .zero)
    }

    /// Starts a stroke. Returns false when the pointer missed and the viewport should rotate instead.
    func begin(_ pointer: SculptPointer) -> Bool
    {
      // An empty viewport rotates the view until a mesh is added or selected, and a remesh holds strokes off.
      guard primPath != nil, !isRemeshing else { return false }

      let brush = activeBrush(pointer)
      let invert = pointer.invert != self.invert

      if brush == .pencil
      {
        if invert { return erasePencil(pointer) }
        guard let p = place(pointer,
                            near: placement == .view ? cursor?.center ?? .zero : nil) else { return false }

        var line = SculptPencilStroke(color: SIMD3<Float>(pencilColor), opacity: Float(pencilOpacity))
        line.points.append(p)
        line.widths.append(pencilWidthAt(pointer, p))
        stroke = Stroke(brush: brush,
                        invert: false,
                        anchor: p,
                        last: p,
                        steady: p,
                        radius: 0,
                        pencil: line)
        pencilRevision += 1
        revision += 1
        return true
      }

      // The last stroke may still be finishing, and edits since then may have changed any brick, so none of them counts
      // as settled.
      settle()
      volume.generation &+= 1

      let hit = pointer.place ?? volume.raycast(origin: pointer.origin, direction: pointer.direction)
      guard let start = hit ?? (brush == .tube
        && placement == .view ? pointer.onPlane(through: cursor?.center ?? .zero) : nil)
      else { return false }

      let settings = SculptStrokeSettings(brush: brush,
                                          invert: invert,
                                          radius: Float(radius),
                                          strength: Float(strength),
                                          falloff: falloff,
                                          mirror: mirror,
                                          lazy: Float(lazy),
                                          pressureSize: pressureSize,
                                          pressureStrength: pressureStrength,
                                          paint: paintBytes,
                                          paintsWhileSculpting: paintsWhileSculpting)
      redoStack.removeAll()
      volumeStroke = true
      aim = pointer
      stroker.start(volume,
                    settings,
                    pointer,
                    at: start)
      return true
    }

    /// Queues a pointer move. The next frame works through the queued moves.
    func move(_ pointer: SculptPointer)
    {
      if volumeStroke
      {
        aim = pointer
        if let ring = cursor { cursor = ringUnderPointer(ring) }
        return stroker.move(pointer)
      }
      guard stroke != nil
      else
      {
        hover(pointer)
        return
      }

      pending.append(pointer)
    }

    /// Shows the brush ring where the pointer rests.
    func hover(_ pointer: SculptPointer)
    {
      // A stroke that is still finishing owns the volume, so the ring waits for it.
      guard stroker.isIdle else { return }
      guard let hit = volume.raycast(origin: pointer.origin, direction: pointer.direction)
      else
      {
        cursor = nil
        return
      }

      // The ring moves through the view's own uniforms, and is no wider than the volume lets a brush reach.
      let r = min(Float(radius) * pointer.pixelSize(at: hit), volume.widestBrush)
      cursor = (hit, volume.normal(hit), r)
    }

    /// Returns the ring slid across its last surface to the pointer, so it keeps up between the worker's reports.
    private func ringUnderPointer(_ ring: Ring) -> Ring
    {
      guard let aim else { return ring }

      let facing = Akari.Math.dot(aim.direction, ring.normal)
      guard abs(facing) > 0.05 else { return ring }

      // A grazing ray meets the plane far off the surface, so in that case the ring waits where it was.
      let p = aim.origin + aim.direction * (Akari.Math.dot(ring.center - aim.origin, ring.normal) / facing)
      guard Akari.Math.dot(p - aim.origin, aim.direction) > 0, Akari.Math.distance(p, ring.center) < ring.radius * 4 else { return ring }
      return (p, ring.normal, ring.radius)
    }

    /// Finishes the stroke as one undo step.
    func end()
    {
      aim = nil
      if volumeStroke
      {
        // The worker finishes the moves still queued, tidies up and hands back the undo step.
        volumeStroke = false
        stroker.finish()
        return
      }

      step()
      guard let finished = stroke else { return }
      stroke = nil

      if let line = finished.pencil
      {
        guard line.points.count > 1 else { return }
        undoStack.append(.pencil(pencil))
        pencil.append(line)
        pencilRevision += 1
        revision += 1
        scheduleWrite()
        return
      }
    }

    /// Drops the stroke in progress as if it never happened, for a second finger landing late.
    func cancel()
    {
      aim = nil
      if volumeStroke
      {
        volumeStroke = false
        stroker.cancel()
        return
      }

      guard stroke != nil else { return }
      stroke = nil
      pending.removeAll()
      pencilRevision += 1
      revision += 1
    }

    /// The pencil stroke being drawn, shown before it is kept.
    var drawingPencil: SculptPencilStroke?
    {
      stroke?.pencil
    }

    private func pencilWidthAt(_ pointer: SculptPointer,
                               _ p: SIMD3<Float>) -> Float
    {
      let scale = pressureSize ? 0.25 + 0.75 * pointer.pressure : 1
      return Float(pencilWidth) * scale * pointer.pixelSize(at: p)
    }

    /// Removes the pencil strokes under the pointer.
    private func erasePencil(_ pointer: SculptPointer) -> Bool
    {
      let reach = Float(radius) * pointer.pixelSize(at: cursor?.center ?? pointer.origin + pointer.direction * 3)
      let kept = pencil.filter
      { line in
        !line.points.contains
        { p in
          let v = p - pointer.origin
          let along = Akari.Math.dot(v, pointer.direction)
          return Akari.Math.length(v - pointer.direction * along) < reach
        }
      }

      guard kept.count != pencil.count else { return true }
      undoStack.append(.pencil(pencil))
      pencil = kept
      pencilRevision += 1
      revision += 1
      scheduleWrite()
      return true
    }

    // MARK: frames

    /// Works through queued moves and remeshes what changed, once per frame.
    func step()
    {
      absorb()
      followDrag()

      // Pencil points are cheap, so every queued one goes in.
      if !pending.isEmpty
      {
        let moves = pending
        pending.removeAll()
        for pointer in moves
        {
          followPencil(pointer)
        }
      }

      // Edits made on the main thread remesh here, while a running stroke remeshes on its own queue.
      if stroker.isIdle { remesh() }
    }

    /// Adds a pencil point where the pointer lands.
    private func followPencil(_ pointer: SculptPointer)
    {
      guard var current = stroke else { return }
      guard let p = place(pointer,
                          near: current.last),
        Akari.Math.distance(p, current.last) > volume.voxel * 0.5 else { return }
      current.pencil?.points.append(p)
      current.pencil?.widths.append(pencilWidthAt(pointer, p))
      current.last = p
      stroke = current
      revision += 1
    }

    // MARK: meshing

    /// Marks bricks to remesh, along with the neighbors whose meshes read them.
    func markDirty(_ keys: [SIMD3<Int32>])
    {
      for k in keys
      {
        for z: Int32 in -1 ... 1
        {
          for y: Int32 in -1 ... 1
          {
            for x: Int32 in -1 ... 1
            {
              let n = k &+ SIMD3(x, y, z)
              if volume.bricks[n] != nil || chunks[n] != nil { dirty.insert(n) }
            }
          }
        }
      }

      revision += 1
    }

    private func remesh()
    {
      guard !dirty.isEmpty else { return }

      let keys = Array(dirty)
      dirty.removeAll()
      let meshes = SculptMesher.mesh(volume, keys)
      for (k, mesh) in zip(keys, meshes)
      {
        faceTally += (mesh?.indices.count ?? 0) / 3 - (chunks[k]?.indices.count ?? 0) / 3
        chunks[k] = mesh
        uploads.updateValue(mesh, forKey: k)
      }

      if faceTally != surfaceFaces { surfaceFaces = faceTally }
      revision += 1
    }

    /// The mesh the scene holds for the sculpt, which is its own mesh until the first stroke and the thinned sculpt
    /// after each write.
    @Published var counts = (vertices: 0, faces: 0)

    /// Counts for the status bar.
    var statistics: (bricks: Int, triangles: Int)
    {
      (volume.bricks.count, chunks.values.reduce(0) { $0 + $1.indices.count / 3 })
    }

    // MARK: undo

    /// Keeps a step for undo, for changes made outside this file.
    func pushStep(_ step: SculptStep)
    {
      push(step)
    }

    private func push(_ step: SculptStep)
    {
      undoStack.append(step)
      if undoStack.count > 48 { undoStack.removeFirst() }
      redoStack.removeAll()
    }

    func undo()
    {
      settle()
      guard !isStroking, !isRemeshing, let step = undoStack.popLast()
      else
      {
        status = "Nothing to undo"
        return
      }

      redoStack.append(revert(step))
      scheduleWrite()
    }

    func redo()
    {
      settle()
      guard !isStroking, !isRemeshing, let step = redoStack.popLast()
      else
      {
        status = "Nothing to redo"
        return
      }

      undoStack.append(revert(step))
      scheduleWrite()
    }

    /// Puts a step back and returns the step that would redo it.
    private func revert(_ step: SculptStep) -> SculptStep
    {
      switch step
      {
        case let .volume(states):
          var inverse: [SIMD3<Int32>: SculptBrickState] = [:]
          for (k, state) in states
          {
            inverse[k] = volume.state(k)
            volume.restore(k, state)
          }

          markDirty(Array(states.keys))
          return .volume(inverse)

        case let .pencil(strokes):
          let inverse = SculptStep.pencil(pencil)
          pencil = strokes
          pencilRevision += 1
          revision += 1
          return inverse

        case let .whole(next, strokes):
          let inverse = SculptStep.whole(volume, pencil)
          volume = next
          followVoxel()
          pencil = strokes
          pencilRevision += 1
          remeshAll()
          return inverse
      }
    }

    /// Runs a change to the whole volume as one undo step.
    func wholeEdit(_ body: () -> Void)
    {
      guard !isRemeshing else { return }
      settle()
      let kept = SculptVolume(voxel: volume.voxel)
      kept.base = volume.base
      kept.bricks = volume.bricks.mapValues { SculptBrick(copy: $0) }
      kept.inside = volume.inside
      push(.whole(kept, pencil))
      body()
      scheduleWrite()
    }

    // MARK: operations

    /// Puts the brush in hand back to what it starts at.
    func resetBrush()
    {
      radius = Defaults.radius
      strength = brush.defaultStrength
      falloff = Defaults.falloff
      invert = Defaults.invert
      lazy = Defaults.lazy
      pressureSize = Defaults.pressureSize
      pressureStrength = Defaults.pressureStrength
    }

    /// Puts the chosen shape where the brush last was, facing the surface.
    func insertShape()
    {
      guard primPath != nil else { return }
      settle()

      let center = cursor?.center ?? .zero
      let normal = cursor?.normal ?? SIMD3(0, 1, 0)
      let size = max(cursor?.radius ?? 0.15, volume.voxel * 4)
      let up = SIMD3<Float>(0, 1, 0)
      let facing = Akari.Math.unit(normal)
      let turn = Akari.Math.dot(facing, up) < -0.999 ? Akari.Math.QuaternionFloat(angle: .pi,
                                                                                  axis: SIMD3(1, 0, 0)) : Akari.Math.QuaternionFloat(from: up,
                                                                                                                                     to: facing)
      var world = Akari.Math.Float4x4(turn)
      world.columns.3 = SIMD4(center + (combine == .add ? normal * size * 0.4 : .zero), 1)

      var record: [SIMD3<Int32>: SculptBrickState] = [:]
      let dims: SIMD3<Float> = switch shape
      {
        case .box: SIMD3(size, size * 0.5, size)
        case .cylinder,
             .capsule: SIMD3(size * 0.5, size, size * 0.5)
        case .torus: SIMD3(size, size * 0.25, size)
        case .sphere: SIMD3(repeating: size)
      }

      var placements = [world]
      for axis in mirror.ordered.map(\.rawValue)
      {
        placements += placements.map
        { m in
          var flip = Akari.Math.Float4x4.identity
          flip[axis][axis] = -1
          return flip * m * flip
        }
      }

      var touched: [SIMD3<Int32>] = []
      for m in placements
      {
        touched += volume.insert(shape,
                                 size: dims,
                                 world: m,
                                 combine: combine,
                                 color: paintBytes,
                                 paints: paintsWhileSculpting)
        { k, make in
          if record[k] == nil { record[k] = make() }
        }
      }

      volume.compact(touched)
      markDirty(touched)
      push(.volume(record))
      status = "Added \(shape.rawValue)"
      scheduleWrite()
    }

    // MARK: remesh

    /// The finest and coarsest voxel a remesh makes, as a share of the sculpt's unit. A phone holds fewer bricks.
    static let finest: Float = Lib.FormFactor.current == .touch ? 0.0025 : 0.0015
    static let coarsest: Float = 0.05

    /// How far one step of more or less detail moves the voxel size.
    static let detailStep: Float = 1.5

    /// The voxel sizes a remesh can make, in the sculpt's own units.
    var voxelRange: ClosedRange<Double>
    {
      Double(Self.finest * unit) ... Double(Self.coarsest * unit)
    }

    /// The detail level the sculpt is at, or custom when it is between levels.
    var detailName: String
    {
      let share = volume.voxel / unit
      return SculptDetail.allCases.first { abs($0.voxel / share - 1) < 0.02 }?.rawValue ?? "Custom"
    }

    /// Returns a voxel size written short enough for a header.
    static func format(voxel: Double) -> String
    {
      String(format: "%.3g", voxel)
    }

    /// Keeps the detail readouts on the volume's voxel after it changed under them.
    private func followVoxel()
    {
      detail = SculptDetail.nearest(volume.voxel / unit)
      remeshVoxel = Double(volume.voxel)
    }

    /// Remeshes at one of the detail levels.
    func setDetail(_ next: SculptDetail)
    {
      remesh(voxel: next.voxel * unit)
    }

    /// Remeshes with smaller voxels, for more surface everywhere.
    func addDetail()
    {
      remesh(voxel: volume.voxel / Self.detailStep)
    }

    /// Remeshes with bigger voxels, for a lighter surface.
    func reduceDetail()
    {
      remesh(voxel: volume.voxel * Self.detailStep)
    }

    /// Remeshes at the voxel size set in the remesh panel.
    func remeshAtPanelSize()
    {
      remesh(voxel: Float(remeshVoxel))
    }

    /// Resamples the sculpt at another voxel size as one undo step, off the main thread while strokes wait.
    func remesh(voxel wanted: Float)
    {
      guard primPath != nil, !isRemeshing else { return }
      settle()
      guard !isStroking else { return }

      let next = min(max(wanted, Self.finest * unit), Self.coarsest * unit)
      remeshVoxel = Double(next)
      guard abs(next / volume.voxel - 1) > 0.001
      else
      {
        status = wanted < next ? "Already at the finest detail" : wanted > next ? "Already at the coarsest detail"
          : "Already at voxel size \(Self.format(voxel: Double(next)))"
        return
      }

      let old = volume
      isRemeshing = true
      status = "Remeshing at voxel size \(Self.format(voxel: Double(next)))"

      DispatchQueue.global(qos: .userInitiated).async
      { [weak self] in
        let out = old.resampled(voxel: next)
        DispatchQueue.main.async
        {
          MainActor.assumeIsolated
          {
            guard let self else { return }
            self.isRemeshing = false

            // Another mesh was picked in the meantime, so the old one keeps its volume.
            guard self.volume === old else { return }
            self.push(.whole(old, self.pencil))
            self.volume = out
            self.followVoxel()
            self.remeshAll()
            self.scheduleWrite()
            self.status = "Remeshed at voxel size \(Self.format(voxel: Double(next))), \(self.detailName) detail"
          }
        }
      }
    }

    /// Smooths the whole surface a little.
    func smoothAll()
    {
      wholeEdit
      {
        let keys = Array(volume.bricks.keys)
        let source = volume.snapshot(keys)
        volume.edit(keys)
        { v in
          guard v.mask < 255 else { return }
          let g = v.g
          let sum = source.distance(g &+ SIMD3(1, 0, 0)) + source.distance(g &- SIMD3(1, 0, 0))
            + source.distance(g &+ SIMD3(0, 1, 0)) + source.distance(g &- SIMD3(0, 1, 0))
            + source.distance(g &+ SIMD3(0, 0, 1)) + source.distance(g &- SIMD3(0, 0, 1))
          v.d += (sum / 6 - v.d) * 0.5 * (1 - Float(v.mask) / 255)
        }

        remeshAll()
      }
    }

    func clearMask()
    {
      editMask { _ in 0 }
    }

    func invertMask()
    {
      editMask { 255 - $0 }
    }

    private func editMask(_ change: @escaping (UInt8) -> UInt8)
    {
      wholeEdit
      {
        volume.edit(Array(volume.bricks.keys)) { v in v.mask = change(v.mask) }
        remeshAll()
      }
    }

    /// Paints the whole surface the current color, or only its hollows or edges, as strongly as `amount`.
    func fillPaint(_ amount: Float = 1)
    {
      let color = paintBytes
      let fill = fill
      wholeEdit
      {
        let keys = Array(volume.bricks.keys)
        let source = volume.snapshot(keys)
        let reach = volume.voxel * 2.5
        volume.edit(keys)
        { v in
          var free = (1 - Float(v.mask) / 255) * amount
          if fill != .everywhere
          {
            // What is around a hollow is nearer the clay than it is, and what is around an edge is farther.
            var around: Float = 0
            for axis in 0 ..< 3
            {
              var step = SIMD3<Float>.zero
              step[axis] = reach
              around += source.blended(v.p + step) + source.blended(v.p - step)
            }
            let bend = (around / 6 - v.d) / source.voxel
            free *= min(max((fill == .hollows ? -bend : bend) * 3 - 0.15, 0), 1)
          }
          guard free > 0 else { return }

          let kept = SIMD4<Float>(v.color) * (1 - free)
          let laid = SIMD4<Float>(color) * free
          v.color = SIMD4<UInt8>((kept + laid).rounded(.toNearestOrAwayFromZero))
        }

        if fill == .everywhere, amount >= 1 { volume.base = color }
        remeshAll()
      }
    }

    /// Swaps the pencil strokes, as one undo step.
    func replacePencil(_ strokes: [SculptPencilStroke])
    {
      undoStack.append(.pencil(pencil))
      pencil = strokes
      pencilRevision += 1
      revision += 1
      scheduleWrite()
    }

    func clearPencil()
    {
      guard !pencil.isEmpty else { return }
      undoStack.append(.pencil(pencil))
      pencil = []
      pencilRevision += 1
      revision += 1
      scheduleWrite()
    }

    /// Replaces the sculpt with a volume made elsewhere, as one undo step.
    func replace(with next: SculptVolume)
    {
      wholeEdit
      {
        volume = next
        followVoxel()
        frameRequest += 1
        remeshAll()
      }
    }

    // MARK: writing

    /// Writes the sculpt into the scene shortly after the last change.
    func scheduleWrite()
    {
      writeTimer?.invalidate()
      let timer = Timer(timeInterval: 0.6, repeats: false)
      { [weak self] _ in
        MainActor.assumeIsolated { self?.write() }
      }

      RunLoop.main.add(timer, forMode: .common)
      writeTimer = timer
    }

    /// Writes a change that is still waiting, for saving and leaving the tab. `now` does the work before returning, along
    /// with any write that is still under way.
    func flush(now: Bool = false)
    {
      guard writeTimer != nil
      else
      {
        if now { writer.sync {} }
        return
      }

      writeTimer?.invalidate()
      write(now: now)
    }

    /// Writes immediately, from the panel's button or a script. `now` does the work before returning.
    func writeNow(now: Bool = false)
    {
      writeTimer?.invalidate()
      write(now: now)
    }

    private func write(now: Bool = false)
    {
      // The write reads the volume and its meshes, so a stroke that is still finishing goes in first.
      settle()
      writeTimer = nil
      guard let layout, primPath != nil else { return }
      layout.writeSculpt(self, now: now)
    }
  }
}

extension Kraken.SculptVolume
{
  /// Returns the surface direction averaged over the patch a brush covers, which is steadier than a gradient that would
  /// read past the band.
  func normal(_ p: SIMD3<Float>,
              scale: Float) -> SIMD3<Float>
  {
    let center = normal(p)
    guard scale > voxel * 2 else { return center }

    let a = Akari.Math.unit(abs(center.x) < 0.9 ? Akari.Math.cross(center, SIMD3(1, 0, 0)) : Akari.Math.cross(center, SIMD3(0, 1, 0)))
    let b = Akari.Math.cross(center, a)
    var sum = center
    for ring in 1 ... 3
    {
      let out = scale * Float(ring) / 3
      let count = 6 * ring
      for k in 0 ..< count
      {
        let turn = Float(k) / Float(count) * 2 * .pi
        let q = p + (a * cos(turn) + b * sin(turn)) * out
        let d = sample(q)
        guard abs(d) < band * 0.99 else { continue }
        sum += normal(q - center * d) * (1 - Float(ring) / 4)
      }
    }

    let length = Akari.Math.length(sum)
    return length > 1e-9 ? sum / length : center
  }
}
