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
import AkariRender
import CoreGraphics
import Foundation
import HydraKit
import ImageIO
import protocol SwiftCrossUI.ObservableObject
import class SwiftCrossUI.Published

extension Kraken
{
  /// What the image and uv editors show: a picture, and the uvs of the active mesh over it.
  @MainActor
  final class ImageSession: ObservableObject
  {
    /// What a press on the uvs picks.
    enum PickMode: String, CaseIterable
    {
      case vertex = "Vertex"
      case edge = "Edge"
      case face = "Face"
      case island = "Island"

      var symbol: String
      {
        switch self
        {
          case .vertex: "smallcircle.filled.circle"
          case .edge: "line.diagonal"
          case .face: "square.fill"
          case .island: "square.on.square"
        }
      }
    }

    /// A mesh's uvs with what goes along with them.
    struct Chart
    {
      let path: String
      var map: UVMap
      let points: [SIMD3<Float>]
      let seams: Set<Edge>
      /// Whether the mesh has uvs of its own.
      var isLaidOut: Bool
    }

    /// Ways to lay the picked faces out.
    enum Projection: String, CaseIterable
    {
      case unwrap = "Unwrap"
      case smart = "Smart UV Project"
      case cube = "Cube Projection"
      case cylinder = "Cylinder Projection"
      case sphere = "Sphere Projection"
      case view = "Project from View"
      case reset = "Reset"
    }

    weak var layout: Layout?

    @Published private(set) var picture: Picture?
    /// The pictures that the scene's materials read, and the ones that are open.
    @Published private(set) var choices: [URL] = []
    private var inUse: Set<URL> = []
    @Published private(set) var chart: Chart?
    /// The corners of faces that are picked.
    @Published var picked: Set<Int> = []
    {
      didSet { version += 1 }
    }

    @Published var mode: PickMode = .vertex
    /// Whether moving one corner leaves the ones that share its place where they are.
    @Published var splits = false
    /// What the eyedropper last read, and how many texels wide it reads.
    @Published var sampled: SIMD4<Float>?
    @Published var sampleSize = 1.0
    @Published var isSampling = false

    /// Counts each change, for the canvases to redraw on.
    private(set) var version = 0
    /// Pictures that were opened stay, so that paint that isn't saved yet does too.
    private(set) var open: [URL: Picture] = [:]
    private let writer = Layout.Writer()
    private var followed: (active: String?, revision: Int)?
    private(set) var isReading = false
    private var isStale = false
    /// The meshes without uvs that were unwrapped as they showed. Undoing it leaves them as they were.
    private var unwrapped: Set<String> = []
    /// The uvs as they were before a drag.
    private var before: UVMap?

    func redraw()
    {
      version += 1
    }

    // MARK: following the scene

    /// Reads the active mesh again after the selection or the scene changed. The canvases ask for this as they show, and
    /// those that show or paint on uvs have a mesh without any unwrapped.
    func follow(laysOut: Bool = false)
    {
      guard let layout, layout.viewport?.modal == nil else { return }

      if laysOut, let chart, !chart.isLaidOut, chart.path == layout.active, !unwrapped.contains(chart.path) { unwrap(chart) }

      let now = (active: layout.active, revision: layout.surfaceRevision)
      guard followed == nil || followed! != now, before == nil else { return }

      let isNew = followed?.active != now.active
      followed = now
      read(now.active, isNew: isNew)
    }

    private func read(_ path: String?,
                      isNew: Bool)
    {
      guard !isReading
      else
      {
        isStale = true
        return
      }
      guard let layout else { return }

      isReading = true
      let time = layout.hydra.currentTimeCode
      layout.onStage
      { [weak self] stage in
        let chart = path.flatMap { Self.chart(stage, $0, time) }
        let own = path.map { SceneEdit.pictures(stage, on: $0) } ?? []
        let all = SceneEdit.pictures(stage)

        DispatchQueue.main.async
        { [weak self] in
          self?.adopt(chart,
                      own,
                      all,
                      isNew: isNew)
        }
      }
    }

    private nonisolated static func chart(_ stage: UsdStage,
                                          _ path: String,
                                          _ time: Double) -> Chart?
    {
      guard let mesh = Layout.readMesh(stage, path, time), !mesh.faces.isEmpty else { return nil }

      let corners = mesh.faces.flatMap { $0.map(Int32.init) }
      var places = SceneEdit.vectors(SceneEdit.uvs(stage, path), as: SIMD2<Float>.self)
      if places.count != corners.count
      {
        let points = SceneEdit.pointUVs(stage,
                                        path,
                                        corners: corners,
                                        count: mesh.points.count)
        places = points.isEmpty ? [] : corners.map { points[Int($0)] }
      }

      return Chart(path: path,
                   map: UVMap(faces: mesh.faces, places: places),
                   points: mesh.points,
                   seams: mesh.seams,
                   isLaidOut: places.count == corners.count)
    }

    private func adopt(_ chart: Chart?,
                       _ own: [URL],
                       _ all: [URL],
                       isNew: Bool)
    {
      isReading = false
      if isStale
      {
        isStale = false
        followed = nil
      }

      if chart?.path != self.chart?.path
        || chart?.map.places.count != self.chart?.map.places.count
      {
        picked = Set(chart.map { Array($0.map.places.indices) } ?? [])
      }
      self.chart = chart
      inUse = Set(all)
      let choices = inUse.union(open.keys).sorted { $0.lastPathComponent < $1.lastPathComponent }
      if self.choices != choices { self.choices = choices }
      if isNew, let first = own.first { show(first) }
      if layout?.tab == .painting { layout?.painting.follow() }
      version += 1
    }

    /// Unwraps a mesh that has no uvs, away from the main thread since it can be a large one.
    private func unwrap(_ chart: Chart)
    {
      unwrapped.insert(chart.path)
      let up = layout?.isZUp == true ? 2 : 1
      DispatchQueue.global(qos: .userInitiated).async
      { [weak self] in
        let map = UVUnwrap(points: chart.points,
                           seams: chart.seams,
                           up: up).run(chart.map, on: Array(chart.map.faces.indices))
        DispatchQueue.main.async
        { [weak self] in
          guard let self, let now = self.chart, now.path == chart.path, now.map == chart.map, !now.isLaidOut else { return }

          self.edit(Projection.unwrap.rawValue) { $0 = map }
          self.pickAll()
        }
      }
    }

    /// Whether a material of the scene reads a picture.
    func isRead(_ picture: Picture) -> Bool
    {
      inUse.contains(picture.file)
    }

    /// Lets go of every picture as another scene opens.
    func reset()
    {
      open = [:]
      unwrapped = []
      picture = nil
      chart = nil
      picked = []
      followed = nil
      Akari.PaintedTextures.shared.clear()
    }

    // MARK: pictures

    /// Opens a picture, or the one that is already open from the same file.
    func show(_ file: URL)
    {
      let file = file.standardizedFileURL
      guard let found = open[file] ?? Picture.read(file)
      else
      {
        layout?.status = "\(file.lastPathComponent) can't be read as a picture"
        return
      }

      open[file] = found
      picture = found
      version += 1
    }

    func closePicture()
    {
      picture = nil
      version += 1
    }

    /// Makes a picture beside the scene and opens it.
    @discardableResult
    func makePicture(named name: String = "Untitled",
                     width: Int = 1024,
                     height: Int = 1024,
                     color: Picture.Texel = SIMD4(204, 204, 204, 255)) -> Picture?
    {
      let folder = (layout?.sceneURL?.deletingLastPathComponent() ?? FileManager.default.temporaryDirectory)
        .appendingPathComponent("textures", isDirectory: true)
      var file = folder.appendingPathComponent(name + ".png")
      var count = 1
      while FileManager.default.fileExists(atPath: file.path)
      {
        file = folder.appendingPathComponent(name + String(format: ".%03d.png", count))
        count += 1
      }

      let made = Picture.plain(color,
                               width: width,
                               height: height,
                               file: file.standardizedFileURL)
      guard made.save()
      else
      {
        layout?.status = "\(file.lastPathComponent) can't be saved in \(folder.path)"
        return nil
      }

      open[made.file] = made
      picture = made
      if !choices.contains(made.file) { choices.append(made.file) }
      version += 1
      return made
    }

    /// Saves the pictures that were painted on.
    func savePictures()
    {
      for picture in open.values where picture.isEdited
      {
        if !picture.save() { layout?.status = "\(picture.file.lastPathComponent) can't be saved" }
      }
      version += 1
    }

    // MARK: what is picked

    /// The faces whose uvs show. In Edit Mode these are the picked ones, or all of them when none is.
    var shownFaces: [Int]
    {
      guard let chart, chart.isLaidOut else { return [] }

      return facesInHand.isEmpty ? Array(chart.map.faces.indices) : facesInHand
    }

    /// The faces that are picked in Edit Mode.
    private var facesInHand: [Int]
    {
      guard let layout, let chart, layout.mode == .edit, let mesh = layout.mesh, mesh.path == chart.path else { return [] }

      return mesh.selectedFaceList.filter { $0 < chart.map.faces.count }
    }

    /// The corners that move together with `corners`.
    private func joined(_ corners: Set<Int>) -> Set<Int>
    {
      guard let map = chart?.map, !splits, !corners.isEmpty else { return corners }

      let welds = map.welds()
      let chosen = Set(corners.map { welds[$0] })
      return Set(shownFaces.flatMap { map.corners(of: $0) }.filter { chosen.contains(welds[$0]) })
    }

    /// Picks the part of the uvs at a place, no further than `reach` from it. Returns whether there was one.
    @discardableResult
    func pick(at place: SIMD2<Float>,
              within reach: SIMD2<Float>,
              adding: Bool) -> Bool
    {
      let found = joined(found(at: place, within: reach))
      guard adding
      else
      {
        picked = found
        return !found.isEmpty
      }

      if found.isSubset(of: picked) { picked.subtract(found) } else { picked.formUnion(found) }
      return !found.isEmpty
    }

    private func found(at place: SIMD2<Float>,
                       within reach: SIMD2<Float>) -> Set<Int>
    {
      guard let map = chart?.map else { return [] }

      switch mode
      {
        case .vertex:
          var best: (corner: Int, distance: Float)?
          for f in shownFaces
          {
            for c in map.corners(of: f)
            {
              let distance = Akari.Math.length((map.places[c] - place) / reach)
              if distance < best?.distance ?? 1 { best = (c, distance) }
            }
          }
          return best.map { [$0.corner] } ?? []
        case .edge:
          var best: (corners: Set<Int>, distance: Float)?
          for f in shownFaces
          {
            let corners = map.corners(of: f)
            for c in corners
            {
              let next = c + 1 == corners.upperBound ? corners.lowerBound : c + 1
              let distance = Self.distance(from: place / reach,
                                           map.places[c] / reach,
                                           map.places[next] / reach)
              if distance < best?.distance ?? 1
              {
                best = ([
                  c,
                  next,
                ], distance)
              }
            }
          }
          return best?.corners ?? []
        case .face:
          return face(at: place).map { Set(map.corners(of: $0)) } ?? []
        case .island:
          guard let face = face(at: place) else { return [] }

          let island = map.islands().first { $0.contains(face) } ?? [face]
          return Set(island.flatMap { map.corners(of: $0) })
      }
    }

    private static func distance(from p: SIMD2<Float>,
                                 _ a: SIMD2<Float>,
                                 _ b: SIMD2<Float>) -> Float
    {
      let along = b - a
      let length = Akari.Math.dot(along, along)
      let t = length > 0 ? min(max(Akari.Math.dot(p - a, along) / length, 0), 1) : 0
      return Akari.Math.length(p - a - along * t)
    }

    func face(at place: SIMD2<Float>) -> Int?
    {
      guard let map = chart?.map else { return nil }

      return shownFaces.last
      { f in
        let corners = map.corners(of: f)
        var isInside = false
        var previous = map.places[corners.upperBound - 1]
        for c in corners
        {
          let p = map.places[c]
          if (p.y > place.y) != (previous.y > place.y),
             place.x < (previous.x - p.x) * (place.y - p.y) / (previous.y - p.y) + p.x
          {
            isInside.toggle()
          }
          previous = p
        }
        return isInside
      }
    }

    /// Picks what lies in a box.
    func pick(from low: SIMD2<Float>,
              to high: SIMD2<Float>,
              adding kept: Set<Int>)
    {
      guard let map = chart?.map else { return }

      func holds(_ c: Int) -> Bool
      {
        let p = map.places[c]
        return all(p .>= low) && all(p .<= high)
      }

      var found: Set<Int> = []
      for f in shownFaces
      {
        let corners = map.corners(of: f)
        switch mode
        {
          case .vertex:
            found.formUnion(corners.filter(holds))
          case .edge:
            for c in corners
            {
              let next = c + 1 == corners.upperBound ? corners.lowerBound : c + 1
              if holds(c), holds(next)
              {
                found.formUnion([
                  c,
                  next,
                ])
              }
            }
          case .face,
               .island:
            let (low2, high2) = map.bounds(of: [f])
            let middle = (low2 + high2) * 0.5
            if all(middle .>= low), all(middle .<= high) { found.formUnion(corners) }
        }
      }

      if mode == .island, !found.isEmpty
      {
        let islands = map.islands().filter { island in island.contains { found.contains(map.starts[$0]) } }
        found = Set(islands.flatMap { $0.flatMap { map.corners(of: $0) } })
      }
      picked = kept.union(joined(found))
    }

    func pickAll()
    {
      guard let map = chart?.map else { return }

      picked = Set(shownFaces.flatMap { map.corners(of: $0) })
    }

    func invertPicked()
    {
      guard let map = chart?.map else { return }

      picked = Set(shownFaces.flatMap { map.corners(of: $0) }).subtracting(picked)
    }

    /// Grows what is picked to the whole islands it is on.
    func pickLinked()
    {
      guard let map = chart?.map else { return }

      let islands = map.islands().filter { island in island.contains { map.corners(of: $0).contains(where: picked.contains) } }
      picked = Set(islands.flatMap { $0.flatMap { map.corners(of: $0) } })
    }

    // MARK: edits

    /// The middle of the box around what is picked.
    var pivot: SIMD2<Float>?
    {
      guard let map = chart?.map, let first = picked.first else { return nil }

      var low = map.places[first]
      var high = low
      for c in picked
      {
        low = Akari.Math.min(low, map.places[c])
        high = Akari.Math.max(high, map.places[c])
      }
      return (low + high) * 0.5
    }

    /// Changes the uvs as one step of undo.
    func edit(_ name: String,
              _ change: (inout UVMap) -> Void)
    {
      guard var chart, let layout else { return }

      layout.checkpoint(name)
      change(&chart.map)
      chart.isLaidOut = true
      self.chart = chart
      version += 1
      write()
    }

    private func write()
    {
      guard let chart, let layout else { return }

      let path = chart.path
      let places = chart.map.places.flatMap { [$0.x, $0.y] }
      writer.submit(layout.hydra) { stage in SceneEdit.setUVs(stage, path, places) }
    }

    /// Moves what is picked from where it was when the drag began. The scene follows along.
    func drag(named name: String,
              turn: Float = 0,
              scale: SIMD2<Float> = .one,
              by step: SIMD2<Float> = .zero)
    {
      guard var chart, let layout, let pivot = dragPivot ?? pivot else { return }

      if before == nil
      {
        before = chart.map
        dragPivot = pivot
        layout.checkpoint(name)
      }
      chart.map = before ?? chart.map
      chart.map.move(picked,
                     around: pivot,
                     turn: turn,
                     scale: scale,
                     by: step)
      self.chart = chart
      version += 1
      write()
    }

    private(set) var dragPivot: SIMD2<Float>?

    func endDrag(keeps: Bool)
    {
      if !keeps, let before
      {
        chart?.map = before
        write()
        layout?.cancelAction()
      }
      before = nil
      dragPivot = nil
      version += 1
    }

    /// Lays the picked faces out, or all of them outside of Edit Mode.
    func lay(out projection: Projection,
             angle: Float = 66 * .pi / 180,
             margin: Float = 0.005)
    {
      guard let chart, let layout else { return }

      let faces = facesInHand.isEmpty ? Array(chart.map.faces.indices) : facesInHand
      let points = chart.points
      let up = layout.stageMetrics.isZUp ? 2 : 1
      edit(projection.rawValue)
      { map in
        switch projection
        {
          case .unwrap:
            map = UVUnwrap(points: points,
                           seams: chart.seams,
                           up: up).run(map,
                                       on: faces,
                                       margin: margin)
          case .smart:
            map = UVProjection.smart(map,
                                     points,
                                     on: faces,
                                     angle: angle,
                                     margin: margin)
          case .cube:
            map = UVProjection.cube(map, points, on: faces)
          case .cylinder,
               .sphere:
            map = UVProjection.round(map,
                                     points,
                                     on: faces,
                                     isBall: projection == .sphere,
                                     up: up)
          case .view:
            guard let place = layout.viewPlace else { return }

            map = UVProjection.seen(map,
                                    points,
                                    on: faces,
                                    place)
          case .reset:
            map = UVProjection.reset(map, on: faces)
        }
      }
      picked = Set(faces.flatMap { chart.map.corners(of: $0) })
    }

    /// The islands that anything is picked on, or all of them when nothing is.
    private var islandsInHand: [[Int]]
    {
      guard let map = chart?.map else { return [] }

      let shown = Set(shownFaces)
      let islands = map.islands().map { $0.filter(shown.contains) }.filter { !$0.isEmpty }
      guard !picked.isEmpty else { return islands }

      return islands.filter { island in island.contains { map.corners(of: $0).contains(where: picked.contains) } }
    }

    func pack(margin: Float = 0.005)
    {
      let islands = islandsInHand
      edit("Pack Islands") { $0.pack(islands, margin: margin) }
    }

    func averageScale()
    {
      guard let points = chart?.points else { return }

      let islands = islandsInHand
      edit("Average Island Scale") { $0.average(islands, over: points) }
    }

    func mirror(x: Bool)
    {
      guard let pivot else { return }

      let corners = picked
      edit(x ? "Mirror X" : "Mirror Y")
      {
        $0.move(corners,
                around: pivot,
                scale: x ? SIMD2(-1, 1) : SIMD2(1, -1))
      }
    }

    /// Lines what is picked up along x or y.
    func align(x: Bool)
    {
      guard let pivot else { return }

      let corners = picked
      edit(x ? "Align X" : "Align Y")
      {
        $0.move(corners,
                around: pivot,
                scale: x ? SIMD2(0, 1) : SIMD2(1, 0))
      }
    }

    /// Brings every picked corner to the middle of the others.
    func weld()
    {
      guard let pivot else { return }

      let corners = picked
      edit("Weld") { $0.move(corners, around: pivot, scale: .zero) }
    }

    /// Brings picked corners that are close together to one place.
    func merge(within distance: Float = 0.02)
    {
      let corners = picked.sorted()
      edit("Merge by Distance")
      { map in
        var heads: [SIMD2<Float>] = []
        for c in corners
        {
          if let head = heads.first(where: { Akari.Math.length($0 - map.places[c]) < distance }) { map.places[c] = head }
          else { heads.append(map.places[c]) }
        }
      }
    }

    /// Marks the edges around each island as seams, so that unwrapping cuts the mesh where its uvs are cut now.
    func seamsFromIslands()
    {
      guard let chart, let layout else { return }

      let edges = UVMap.borders(of: chart.map)
      layout.setSeams(edges, on: chart.path)
    }

    /// Saves the uvs as a picture of lines to paint over.
    func exportLayout(to file: URL,
                      size: Int = 1024)
    {
      guard let map = chart?.map else { return }

      let side = CGFloat(size)
      guard let space = CGColorSpace(name: CGColorSpace.sRGB),
            let context = CGContext(data: nil,
                                    width: size,
                                    height: size,
                                    bitsPerComponent: 8,
                                    bytesPerRow: size * 4,
                                    space: space,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }

      for f in shownFaces
      {
        context.addLines(between: map.corners(of: f).map
        {
          CGPoint(x: CGFloat(map.places[$0].x) * side,
                  y: CGFloat(map.places[$0].y) * side)
        })
        context.closePath()
      }
      context.setFillColor(CGColor(gray: 0.5, alpha: 0.25))
      context.setStrokeColor(CGColor(gray: 0, alpha: 1))
      context.drawPath(using: .fillStroke)

      guard let image = context.makeImage(),
            let out = CGImageDestinationCreateWithURL(file as CFURL,
                                                      "public.png" as CFString,
                                                      1,
                                                      nil) else { return }

      CGImageDestinationAddImage(out, image, nil)
      if !CGImageDestinationFinalize(out) { layout?.status = "\(file.lastPathComponent) can't be saved" }
    }
  }
}
