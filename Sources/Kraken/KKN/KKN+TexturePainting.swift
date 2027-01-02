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
import Foundation
import HydraKit
import protocol SwiftCrossUI.ObservableObject
import class SwiftCrossUI.Published
#if os(macOS)
  import AppKit
#endif

extension Kraken
{
  /// Paints on the pictures that a mesh's material reads, in the viewport and in the image editor.
  @MainActor
  final class TexturePainting: BrushHolder
  {
    /// An input of the active mesh's material that can read a picture.
    struct Slot: Identifiable, Equatable
    {
      let input: ShaderInput
      let shader: String
      let use: SceneEdit.TextureUse
      /// The color that the input has without a picture.
      var color = SIMD3<Float>(repeating: 0.8)
      var file: URL?

      var id: String
      {
        input.rawValue
      }
    }

    weak var layout: Layout?

    @Published var tool = PaintTool.draw
    @Published var blend = PaintBlend.mix
    @Published var falloff = SculptFalloff.smooth
    /// How far the brush reaches on the screen, in points.
    @Published var radius = Brush.radius
    @Published var strength = 1.0
    @Published var showsRing = true
    @Published var color = SIMD3<Float>(0.8, 0.1, 0.08)
    @Published var otherColor = SIMD3<Float>(repeating: 1)
    @Published var mirror = MirrorAxes()
    @Published private(set) var slots: [Slot] = []
    /// The mesh that the slots were read from.
    private var slotted: String?
    /// The slot that the brush paints on.
    @Published private(set) var active: ShaderInput?
    @Published private(set) var hasStrokes = false
    /// Whether one of the viewport's own tools is in hand instead of the brush.
    @Published var isPutDown = false

    /// Whether a press on the mesh paints it.
    var holdsBrush: Bool
    {
      layout?.tab == .painting && !isPutDown
    }

    /// Where the brush is over the mesh, for the viewport to draw.
    private(set) var under: PaintSurface.Spot?
    private(set) var stroke: PaintStroke?
    private var last: (place: SIMD2<Float>, screen: CGPoint)?
    private var surface: (revision: Int, path: String, surface: PaintSurface)?
    private var owned: (picture: ObjectIdentifier, revision: Int, texels: [Bool])?
    private var done: [PaintRecord] = []
    private var undone: [PaintRecord] = []

    private static let undoLimit = 64

    private var images: ImageSession?
    {
      layout?.images
    }

    // MARK: slots

    /// Reads which pictures the active mesh's material reads.
    func follow()
    {
      guard let layout else { return }

      let path = layout.active
      layout.onStage
      { [weak self] stage in
        let found = path.map { SceneEdit.slots(stage, of: $0) } ?? []
        DispatchQueue.main.async { [weak self] in self?.adopt(found, of: path) }
      }
    }

    private func adopt(_ found: [Slot],
                       of path: String?)
    {
      slotted = path
      if slots != found { slots = found }

      let painted = found.filter { $0.file != nil }
      guard active == nil || !painted.contains(where: { $0.input == active }) else { return }

      if let first = painted.first { paint(on: first) } else { active = nil }
    }

    /// Paints on a slot's picture from now on.
    func paint(on slot: Slot)
    {
      guard let file = slot.file else { return }

      active = slot.input
      images?.show(file)
    }

    /// Puts a picture on an input of the active mesh, along with a material and uvs when it has none. Without one to put
    /// there, it gets a new picture.
    func addPicture(to input: ShaderInput,
                    size: Int = 1024,
                    _ given: Picture? = nil)
    {
      guard let layout, let path = layout.active, let images else { return }

      if images.chart?.path == path, images.chart?.isLaidOut == false { images.lay(out: .unwrap) }
      let name = (path.split(separator: "/").last.map(String.init) ?? "Mesh") + " " + input.label
      let slot = slots.first { $0.input == input }
      guard let picture = given ?? images.makePicture(named: name,
                                                      width: size,
                                                      height: size,
                                                      color: Self.start(input, slot?.color)) else { return }

      // the next stroke already finds it, before the scene has it
      slots.removeAll { $0.input == input }
      slots.append(Slot(input: input,
                        shader: slot?.shader ?? "",
                        use: slot?.use ?? .color,
                        file: picture.file))
      active = input

      let file = picture.file
      layout.checkpoint("Add \(input.label) Picture")
      layout.onStage
      { [weak self] stage in
        if SceneEdit.slots(stage, of: path).isEmpty { _ = SceneEdit.newMaterial(stage, path) }
        let found = SceneEdit.slots(stage, of: path)
        if let slot = found.first(where: { $0.input == input })
        {
          SceneEdit.pickTexture(stage,
                                slot.shader,
                                input.attribute,
                                file,
                                as: slot.use)
        }

        let slots = SceneEdit.slots(stage, of: path)
        DispatchQueue.main.async
        { [weak self] in
          self?.adopt(slots, of: path)
          self?.active = input
          self?.layout?.inspector.reload()
        }
      }
    }

    /// The color a new picture starts out as, which leaves the material the way it looked.
    private static func start(_ input: ShaderInput,
                              _ color: SIMD3<Float>?) -> Picture.Texel
    {
      switch input
      {
        case .bumpNormal: SIMD4(128, 128, 255, 255)
        case .specularRoughness: SIMD4(128, 128, 128, 255)
        case .presence: SIMD4(repeating: 255)
        case .glowColor: SIMD4(0, 0, 0, 255)
        default: Picture.Texel(SIMD4(SculptUSD.display(color ?? SIMD3(repeating: 0.8)), 1).clamped(lowerBound: .zero,
                                                                                                   upperBound: .one) * 255,
                               rounding: .toNearestOrAwayFromZero)
      }
    }

    // MARK: strokes

    /// Has a stroke on the mesh land on a picture that its material reads. A mesh without one takes the picture that
    /// shows when nothing else uses it, or gets a new one.
    private func holdPicture() -> Bool
    {
      guard let images, slotted != nil, slotted == layout?.active else { return false }

      let painted = slots.filter { $0.file != nil }
      if let slot = painted.first(where: { $0.input == active }) ?? painted.first
      {
        if images.picture?.file != slot.file || active != slot.input { paint(on: slot) }
        return true
      }

      addPicture(to: .diffuseColor, images.picture.flatMap { images.isRead($0) ? nil : $0 })
      return active != nil
    }

    private func begin() -> Bool
    {
      guard let layout, let picture = images?.picture
      else
      {
        self.layout?.status = "There is no picture to paint on"
        return false
      }
      guard picture.isPaintable
      else
      {
        layout.status = "\(picture.file.lastPathComponent) holds more than 8 bits a channel, so it can't be painted on"
        return false
      }

      stroke = PaintStroke(on: picture,
                           PaintStroke.Brush(tool: tool,
                                             blend: blend,
                                             falloff: falloff,
                                             color: color,
                                             strength: Float(strength)))
      return true
    }

    /// Starts a stroke on the picture itself.
    func begin(on place: SIMD2<Float>,
               reach: SIMD2<Float>,
               inverts: Bool) -> Bool
    {
      if inverts { swapColors() }
      defer { if inverts { swapColors() } }
      guard begin() else { return false }

      if tool == .fill
      {
        stroke?.fill(from: place)
        send(stroke?.touched)
        end()
        return false
      }

      last = (place, .zero)
      send(stroke?.dab(at: place,
                       reach: reach,
                       step: .zero))
      return true
    }

    func move(to place: SIMD2<Float>,
              reach: SIMD2<Float>)
    {
      guard let stroke, let from = last?.place else { return }

      // dabs lie close enough together that the edge of the stroke comes out smooth
      let way = place - from
      let steps = max(Int((Akari.Math.length(way / reach) * 8).rounded(.up)), 1)
      var area: PaintStroke.Area?
      for i in 1 ... steps
      {
        let at = from + way * (Float(i) / Float(steps))
        if let next = stroke.dab(at: at,
                                 reach: reach,
                                 step: way / Float(steps))
        {
          area = next.union(area)
        }
      }
      last = (place, .zero)
      send(area)
    }

    func end()
    {
      if let record = stroke?.record()
      {
        done.append(record)
        if done.count > Self.undoLimit { done.removeFirst() }
        undone = []
        hasStrokes = true
        layout?.edited = true
      }
      stroke = nil
      last = nil
      images?.redraw()
    }

    // MARK: on the mesh

    /// The active mesh as triangles, made again after it changes.
    private func meshSurface() -> PaintSurface?
    {
      guard let layout, let chart = images?.chart, chart.isLaidOut, chart.path == layout.active else { return nil }

      let revision = layout.surfaceRevision
      if let surface, surface.revision == revision, surface.path == chart.path { return surface.surface }
      guard let world = layout.placements[chart.path]?.world else { return nil }

      let made = PaintSurface(chart.map, chart.points, in: world)
      surface = (revision, chart.path, made)
      owned = nil
      return made
    }

    private func ownedTexels(_ surface: PaintSurface,
                             _ picture: Picture) -> [Bool]
    {
      let revision = self.surface?.revision ?? 0
      if let owned, owned.picture == ObjectIdentifier(picture), owned.revision == revision { return owned.texels }

      let texels = surface.owned(picture.width, picture.height)
      owned = (ObjectIdentifier(picture), revision, texels)
      return texels
    }

    /// Finds where a ray meets the mesh, for the ring under the pointer.
    @discardableResult
    func hover(_ origin: SIMD3<Float>,
               _ direction: SIMD3<Float>) -> Bool
    {
      under = meshSurface()?.hit(from: origin, along: direction)
      return under != nil
    }

    func leave()
    {
      under = nil
    }

    /// Starts a stroke on the mesh, which `reach` tells the size of at a point. Returns whether there was mesh there.
    func begin(from origin: SIMD3<Float>,
               along direction: SIMD3<Float>,
               at p: CGPoint,
               reach: (SIMD3<Float>) -> Float,
               inverts: Bool) -> Bool
    {
      guard hover(origin, direction), let spot = under else { return false }

      if inverts { swapColors() }
      defer { if inverts { swapColors() } }
      guard holdPicture(), begin() else { return true }

      if tool == .fill
      {
        stroke?.fill(from: nil)
        send(stroke?.touched)
        end()
        return true
      }

      last = (spot.place, p)
      send(dab(at: spot,
               reach(spot.point),
               step: .zero))
      return true
    }

    /// Goes on with a stroke to a point of the screen, with a dab every little way to it.
    func move(to p: CGPoint,
              ray: (CGPoint) -> (origin: SIMD3<Float>, direction: SIMD3<Float>),
              reach: (SIMD3<Float>) -> Float)
    {
      guard stroke != nil, let from = last?.screen else { return }

      let way = CGPoint(x: p.x - from.x, y: p.y - from.y)
      let gap = max(radius / 6, 1)
      let steps = max(Int((hypot(way.x, way.y) / gap).rounded(.up)), 1)
      var area: PaintStroke.Area?
      for i in 1 ... steps
      {
        let share = Double(i) / Double(steps)
        let at = ray(CGPoint(x: from.x + way.x * share, y: from.y + way.y * share))
        guard hover(at.origin, at.direction), let spot = under else { continue }

        let step = spot.place - (last?.place ?? spot.place)
        last?.place = spot.place
        if let next = dab(at: spot,
                          reach(spot.point),
                          step: step)
        {
          area = next.union(area)
        }
      }
      last?.screen = p
      send(area)
    }

    private func dab(at spot: PaintSurface.Spot,
                     _ radius: Float,
                     step: SIMD2<Float>) -> PaintStroke.Area?
    {
      guard let stroke, let surface = meshSurface() else { return nil }

      let owned = ownedTexels(surface, stroke.picture)
      var area: PaintStroke.Area?
      for spot in mirrored(spot)
      {
        let next = stroke.dab(at: spot,
                              radius: radius,
                              step: step,
                              on: surface,
                              owned: owned)
        if let next { area = next.union(area) }
      }
      return area
    }

    /// A spot and its mirror images across the mesh's own axes.
    private func mirrored(_ spot: PaintSurface.Spot) -> [PaintSurface.Spot]
    {
      guard mirror != MirrorAxes(), let layout, let path = layout.active, let world = layout.placements[path]?.world else { return [spot] }

      let inverse = world.inverse
      let point = inverse * SIMD4(SIMD3<Double>(spot.point), 1)
      let normal = inverse * SIMD4(SIMD3<Double>(spot.normal), 0)
      return mirror.sides.map
      { side in
        let flip = SIMD4(SIMD3<Double>(side), 1)
        let p = world * (point * flip)
        let n = world * (normal * flip)
        var other = spot
        other.point = SIMD3(Float(p.x), Float(p.y), Float(p.z))
        other.normal = UVProjection.unit(SIMD3(Float(n.x), Float(n.y), Float(n.z)), or: spot.normal)
        return other
      }
    }

    // MARK: showing the paint

    /// Hands what changed to the renderer, which draws it on its next frame.
    private func send(_ area: PaintStroke.Area?)
    {
      guard let area, let picture = stroke?.picture ?? images?.picture else { return }

      send(area, of: picture)
      images?.redraw()
    }

    private func send(_ area: PaintStroke.Area,
                      of picture: Picture)
    {
      let painted = Akari.PaintedTextures.shared
      let area = painted.holds(picture.file.path) ? area : picture.area
      var texels: [Picture.Texel] = []
      texels.reserveCapacity(area.width * area.height)
      for y in area.y ..< area.y + area.height
      {
        let row = y * picture.width + area.x
        texels += picture.texels[row ..< row + area.width]
      }

      Akari.PaintedTextures.shared.submit(Akari.PaintedTextures.Patch(file: picture.file.path,
                                                                      width: picture.width,
                                                                      height: picture.height,
                                                                      x: area.x,
                                                                      y: area.y,
                                                                      columns: area.width,
                                                                      rows: area.height,
                                                                      texels: texels))
    }

    // MARK: undo

    /// Forgets every stroke as another scene opens.
    func reset()
    {
      slots = []
      slotted = nil
      active = nil
      under = nil
      stroke = nil
      last = nil
      surface = nil
      owned = nil
      done = []
      undone = []
      hasStrokes = false
    }

    /// Takes the last stroke back. Returns false when there is none, so that the scene's own undo runs.
    func undo() -> Bool
    {
      guard let record = done.popLast() else { return false }

      undone.append(record)
      put(record, back: true)
      return true
    }

    func redo() -> Bool
    {
      guard let record = undone.popLast() else { return false }

      done.append(record)
      put(record, back: false)
      return true
    }

    private func put(_ record: PaintRecord,
                     back: Bool)
    {
      record.put(back: back)
      hasStrokes = !done.isEmpty
      send(record.area, of: record.picture)
      images?.redraw()
    }

    // MARK: keys

    func swapColors()
    {
      (color, otherColor) = (otherColor, color)
    }

    #if os(macOS)
      /// The keys that every brush has, and X, which swaps the colors.
      func key(_ char: String,
               _ flags: NSEvent.ModifierFlags) -> Bool
      {
        let flags = flags.intersection([.shift, .control, .option, .command])
        switch char
        {
          case _ where brushKey(char, shift: flags.contains(.shift)):
            break
          case "x" where flags.isEmpty:
            swapColors()
          case "s" where flags == .option:
            images?.savePictures()
          default: return false
        }
        images?.redraw()
        return true
      }
    #endif
  }
}
