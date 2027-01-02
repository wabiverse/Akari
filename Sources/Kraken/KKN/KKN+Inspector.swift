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
import CxxStdlib
import Foundation
import HdAkari
import HydraKit
import SwiftCrossUI
import protocol SwiftCrossUI.ObservableObject
import class SwiftCrossUI.Published

extension Kraken
{
  /// The active prim, as the object, object data and material properties tabs show and edit it.
  @MainActor
  final class Inspector: ObservableObject
  {
    struct Field: Equatable
    {
      var name: Tf.Token
      var isColor: Bool
      var value: String
      var components: Int
      var values: SIMD3<Double>
      var texture: String
      var label = ""
      var page = ""
      var options: [SceneEdit.Option] = []
      var checkbox = false
    }

    /// A page of a shader's inputs as its definition groups them, along with its nested pages.
    struct Page
    {
      var title: String
      var inputs: [Int] = []
      var pages: [Page] = []
      /// whether the panel starts open
      var expanded = false
    }

    @Published var path: String?
    /// Counts the reads, so that only the latest one shows.
    private var loads = 0
    /// The prim asked for last, which `path` becomes once it has been read.
    private(set) var wanted: String?
    /// The properties tab that something else asked for, such as the animation tab once posing starts. Every ask counts
    /// up, so a tab the user opens afterward stays open.
    @Published private(set) var asked = (tab: HUD.Tab.render, count: 0)

    func open(_ tab: HUD.Tab)
    {
      asked = (tab, asked.count + 1)
    }

    /// Opens the material's nodes in the node editor.
    func showMaterialNodes()
    {
      layout?.showNodeEditor(material)
    }

    @Published var typeName = Tf.Token()
    @Published var kind = ""
    @Published var purpose: String? = Tf.Token.default_.string
    @Published var active = true
    @Published var instanceable = false
    @Published var visible = true
    @Published var geometry = false
    /// Whether the active prim is a material itself, rather than geometry that is bound to one.
    @Published var isMaterial = false
    @Published var isCamera = false
    @Published var isLight = false
    /// The title the prim lays over the camera's frame, or nil when it is none.
    @Published var title: Akari.Title?
    /// The sound the prim plays, or nil when it plays none.
    @Published var sound: Akari.StageSound?
    @Published var cameraVisible = true
    @Published var refractionVisible = true
    @Published var lightProbes = true
    @Published var lightHero = false
    @Published var gameRole = GameRole()
    @Published var lightTexture = ""
    @Published var lightTextureColorSpace: String? = Inspector.colorSpaces[0].label
    @Published var location = SIMD3<Double>.zero
    @Published var rotation = SIMD3<Double>.zero
    @Published var scale = SIMD3<Double>(repeating: 1)
    /// The newest animated values during playback, left unpublished so that the panel isn't laid out again every frame.
    private var liveValues: [Tf.Token: [Double]] = [:]
    private var liveTransform: [ReferenceWritableKeyPath<Inspector, SIMD3<Double>>: SIMD3<Double>] = [:]
    @Published var attributes: [Field] = []
    @Published var material = ""
    /// The faces that have another material than the mesh itself.
    @Published private(set) var faceMaterials: [String: Set<Int32>] = [:]
    /// Every material on the stage that the material tab can bind.
    @Published var materials: [String] = []
    @Published var variantSets: [SceneEdit.VariantSet] = []
    /// The prim's modifier stack from bottom to top, including the ones already baked and waiting for a save.
    @Published var modifiers: [Modifiers.Entry] = []
    /// The graphs that nodes modifiers run, by the modifier's name.
    @Published var modifierGraphs: [String: Nodes.Graph] = [:]
    /// The same on the frame that plays, left unpublished so that the panel isn't laid out again every frame.
    var liveStack: (modifiers: [Modifiers.Entry], graphs: [String: Nodes.Graph])?
    @Published var appliedModifiers: [String] = []
    /// The usd skel character the prim belongs to, with its clips, or nil when it is not part of one.
    @Published var character: Animation.Character?
    /// Whether the active prim holds groomed hair, or is the hair itself.
    @Published var isGroom = false
    @Published var shader = ""
    /// whether the surface is a pxr surface, which the material tab lays out by its lobes
    @Published var isPxrSurface = false
    @Published var isHair = false
    @Published var inputs: [Field] = []
    @Published var route = ""
    @Published var materialRoute = ""
    @Published var values: [Tf.Token: [Double]] = [:]
    @Published var projection: String? = Inspector.projections[0].label
    /// The key state on the current frame for each animated property, keyed by `KeyTarget.id`.
    @Published var keyStates: [String: KeyState] = [:]

    weak var layout: Layout?
    let hydra: Hydra.RenderEngine
    private(set) var preview: MaterialPreview?
    private var parent = Akari.Math.Double4x4.identity
    private var lastCheckpoint = Date.distantPast
    private var lastCheckpointName = ""

    nonisolated static let cameraNames: [Tf.Token] = [
      .focalLength,
      .horizontalAperture,
      .verticalAperture,
      .horizontalApertureOffset,
      .verticalApertureOffset,
      .clippingRange,
      .fStop,
      .focusDistance,
      UsdGeom.Camera.names.shutter.open,
      UsdGeom.Camera.names.shutter.close,
    ]

    /// the camera attributes usd stores as doubles, which every other number here stores as a float
    nonisolated static let doubleNames: Set<Tf.Token> = [
      UsdGeom.Camera.names.shutter.open,
      UsdGeom.Camera.names.shutter.close,
      UsdMedia.SpatialAudio.names.gain,
    ]

    nonisolated static let lightNames: [Tf.Token] = [
      UsdLux.LightAPI.names.inputs.intensity,
      UsdLux.LightAPI.names.inputs.exposure,
      UsdLux.LightAPI.names.inputs.color,
      UsdLux.SphereLight.names.inputs.radius,
      UsdLux.RectLight.names.inputs.width,
      UsdLux.RectLight.names.inputs.height,
      UsdLux.DistantLight.names.inputs.angle,
      UsdLux.CylinderLight.names.inputs.length,
      UsdLux.ShapingAPI.names.inputs.shaping.cone.angle,
      UsdLux.ShapingAPI.names.inputs.shaping.cone.softness,
      UsdLux.LightAPI.names.inputs.colorTemperature,
      UsdLux.LightAPI.names.inputs.enableColorTemperature,
      UsdLux.LightAPI.names.inputs.normalize,
      UsdLux.LightAPI.names.inputs.diffuse,
      UsdLux.LightAPI.names.inputs.specular,
      UsdLux.ShapingAPI.names.inputs.shaping.focus,
      UsdLux.ShapingAPI.names.inputs.shaping.focusTint,
      UsdLux.ShadowAPI.names.inputs.shadow.enable,
      UsdLux.ShadowAPI.names.inputs.shadow.color,
    ]
    static let purposes: [Tf.Token] = [.default_, .render, .proxy, .guide]
    static let projections: [(label: String, token: Tf.Token)] = [
      ("Perspective", .perspective),
      ("Orthographic", .orthographic),
    ]
    /// The color spaces Akari reads a light's texture in. Auto leaves the attribute untagged.
    nonisolated static let colorSpaces: [(label: String, token: Tf.Token)] = [
      ("Auto", Tf.Token("")),
      ("Linear Rec.709", Tf.Token("lin_rec709")),
      ("ACEScg", Tf.Token("acescg")),
    ]

    init(hydra: Hydra.RenderEngine)
    {
      self.hydra = hydra
    }

    var name: String
    {
      path.flatMap { $0.split(separator: "/").last.map(String.init) } ?? ""
    }

    var keyframes: Keyframes?
    {
      layout?.keyframes
    }

    func keyState(_ target: KeyTarget) -> KeyState
    {
      keyStates[target.id] ?? .none
    }

    /// Reloads the active prim and the world, for example after a frame change or a key edit.
    func reload()
    {
      layout?.world.reload()
      load(path)
    }

    /// Reads the prim at `path`, or clears the tabs when there is none.
    func load(_ path: String?)
    {
      loads += 1
      let load = loads
      wanted = path
      guard let path
      else
      {
        self.path = nil
        return
      }

      let time = hydra.currentTimeCode
      let names = Self.cameraNames + Self.lightNames + Self.titleNames + Self.soundNames
      hydra.performOnFrameQueue
      { [self] in
        let stage = hydra.stage
        let info = SceneEdit.inspect(stage, path, time)
        guard info.valid else { return }
        let values = Self.values(Array(SceneEdit.values(stage,
                                                        path,
                                                        names,
                                                        time)))
        let placement = Layout.placement(stage, path, time)
        let keyStates = Self.keyStates(stage, path, time)
        let attributes = Self.fields(Array(info.attributes))
        let inputs = Self.fields(Array(info.inputs))
        let typeName = info.typeName
        let kind = String(info.kind)
        let purpose = info.purpose
        let camera = info.camera
        let light = info.light
        let projection = info.projection
        let active = info.active
        let instanceable = info.instanceable
        let visible = info.visible
        let geometry = info.geometry
        let isMaterial = info.isMaterial
        let material = info.material
        let shader = info.shader
        let isPxrSurface = info.isPxrSurface
        let isHair = info.isHair
        let route = info.route
        let materialRoute = info.materialRoute
        // Read what each attribute and shader input does, for the tooltips over their fields.
        var docs: [String: String] = [:]
        for source in [
          path,
          shader,
        ] where !source.isEmpty
        {
          for (name, doc) in SceneEdit.documentation(stage, source)
          {
            docs[source + "." + name] = doc
          }
        }
        let materials = SceneEdit.materials(stage)
        let faceMaterials = SceneEdit.faceMaterials(stage.GetPrimAtPath(Sdf.Path(path)), Pixar.UsdTimeCode(time))
        let variantSets = SceneEdit.variantSets(stage, path)
        let modifiers = Modifiers.read(stage, path, at: time)
        let modifierGraphs = Modifiers.graphs(stage,
                                              path,
                                              modifiers,
                                              at: time)
        let appliedModifiers = Modifiers.applied(stage, path)
        let character = Animation.character(stage, at: path)
        let isGroom = Groom.Opened.hair(stage, at: path) != nil

        let prim = stage.GetPrimAtPath(Sdf.Path(path))
        let toggles = Self.lightToggles(prim, time)
        let gameRole = GameRole(prim)
        let (lightTexture, lightTextureColorSpace) = Self.lightTexture(prim, time)
        let title = Akari.Title(prim, at: time)
        let sound = Akari.StageSound(prim)

        DispatchQueue.main.async
        { [weak self] in
          // A prim deleted or left while it was being read doesn't come back.
          guard let self, self.loads == load else { return }
          self.liveValues = [:]
          self.liveTransform = [:]
          self.liveStack = nil
          PropertyDocs.summaries.merge(docs) { $1 }
          PropertyDocs.subjects[path] = camera ? .camera : light ? .light : .prim
          if !shader.isEmpty, !material.isEmpty
          {
            PropertyDocs.subjects[shader] = isPxrSurface ? .pxrSurface(material: material) : .previewSurface(material: material)
          }
          self.path = path
          self.typeName = typeName
          self.kind = kind
          self.purpose = purpose.string
          self.isCamera = camera
          self.isLight = light
          self.title = title
          self.sound = sound
          self.cameraVisible = toggles.camera
          self.refractionVisible = toggles.glass
          self.lightProbes = toggles.probes
          self.lightHero = toggles.hero
          self.gameRole = gameRole
          self.lightTexture = lightTexture
          self.lightTextureColorSpace = lightTextureColorSpace
          self.active = active
          self.instanceable = instanceable
          self.visible = visible
          self.geometry = geometry
          self.isMaterial = isMaterial
          self.attributes = attributes
          self.material = material
          self.materials = materials
          self.faceMaterials = faceMaterials
          self.variantSets = variantSets
          self.modifiers = modifiers
          self.modifierGraphs = modifierGraphs
          self.appliedModifiers = appliedModifiers
          self.isGroom = isGroom
          if self.character != character
          {
            // Playing a clip only changes which clip is bound, so its pictures stay as they are.
            let pictured = self.character?.root != character?.root
              || self.character?.clips != character?.clips
            self.character = character
            // The pictures are wanted wherever the character's clips and poses show, in the properties as much as in
            // the animation tab, and the ones already made come straight from the cache.
            if let character, pictured
            {
              PoseThumbnails.shared.prepare(character: character,
                                            layout: self.layout)
            }
          }
          self.preview?.show(material: material)
          self.shader = shader
          self.isPxrSurface = isPxrSurface
          self.isHair = isHair
          self.inputs = inputs
          self.route = route
          self.materialRoute = materialRoute
          self.values = values
          self.keyStates = keyStates
          self.projection = Self.projections.first { $0.token == projection }?.label ?? Self.projections[0].label
          if let placement { self.follow(placement) }
        }
      }
    }

    /// Rereads only the values that animation can change during playback, since a full reload would lay out the whole
    /// panel again.
    func reloadAnimated()
    {
      layout?.world.reloadAnimated()

      // Any selection rereads, because a material it shows may be keyed on another prim.
      guard let path else { return }
      let time = hydra.currentTimeCode
      let names = Self.cameraNames + Self.lightNames + Self.titleNames + Self.soundNames
      hydra.performOnFrameQueue
      { [self] in
        let stage = hydra.stage
        let values = Self.values(Array(SceneEdit.values(stage,
                                                        path,
                                                        names,
                                                        time)))
        let placement = Layout.placement(stage, path, time)
        let keyStates = Self.keyStates(stage, path, time)

        // Every field reads at this frame, so that anything keyed shows the value playback renders with.
        let info = SceneEdit.inspect(stage, path, time)
        let attributes = info.valid ? Self.fields(Array(info.attributes)) : nil
        let inputs = info.valid ? Self.fields(Array(info.inputs)) : nil
        let visible = info.valid ? info.visible : nil
        let prim = stage.GetPrimAtPath(Sdf.Path(path))
        let toggles = Self.lightToggles(prim, time)
        let (lightTexture, _) = Self.lightTexture(prim, time)
        let stack = Self.keyedStack(stage, path, time)
        DispatchQueue.main.async
        { [weak self] in
          guard let self, self.path == path else { return }
          self.liveValues = values
          self.adopt(stack)

          // Only what changed is assigned, so that the panel keeps its layout while playing.
          if let attributes, !Self.sameValues(attributes, self.attributes) { self.attributes = attributes }
          if let inputs, !Self.sameValues(inputs, self.inputs) { self.inputs = inputs }
          if let visible, visible != self.visible { self.visible = visible }
          if toggles.camera != self.cameraVisible { self.cameraVisible = toggles.camera }
          if toggles.glass != self.refractionVisible { self.refractionVisible = toggles.glass }
          if toggles.probes != self.lightProbes { self.lightProbes = toggles.probes }
          if toggles.hero != self.lightHero { self.lightHero = toggles.hero }
          if lightTexture != self.lightTexture { self.lightTexture = lightTexture }
          if let placement
          {
            let (t, r, s) = Self.euler(placement.local)
            self.liveTransform = [
              \.location: t,
              \.rotation: r,
              \.scale: s,
            ]
          }
          if self.keyStates != keyStates { self.keyStates = keyStates }
        }
      }
    }

    /// Returns a light's on and off settings at a frame. Akari's own visibility wins over RenderMan's, the way the
    /// renderer reads them.
    nonisolated static func lightToggles(_ prim: UsdPrim,
                                         _ time: Double) -> (camera: Bool, glass: Bool, probes: Bool, hero: Bool)
    {
      let keyed = prim.at(time)
      let rays = Akari.StageWorld.rayVisibility(prim, time)
      return (rays.camera, rays.glass, keyed.akari.light.probes ?? true, keyed.akari.hero ?? false)
    }

    /// Returns the name a light's ray visibility is authored under, using the primvar spelling when the light already
    /// has it.
    nonisolated static func rayVisibilityName(_ prim: UsdPrim,
                                              camera: Bool) -> Tf.Token
    {
      let primvar = camera ? Akari.Primvars.shared.light.cameraVisible : Akari.Primvars.shared.light.refractionVisible
      let plain = camera ? Akari.Properties.shared.light.cameraVisible : Akari.Properties.shared.light.refractionVisible
      return prim.attribute(named: primvar.name)?.HasAuthoredValue() == true ? primvar.name : plain.name
    }

    /// Writes a light's ray visibility. While the light is animated, it writes over the keys in the session layer so
    /// that the edit always shows.
    func setRayVisibility(_ on: Bool,
                          camera: Bool,
                          on target: String? = nil)
    {
      guard let path = target ?? path else { return }
      checkpoint(camera ? (on ? "Show Light to Camera" : "Hide Light from Camera")
        : (on ? "Show Light Through Glass" : "Hide Light Through Glass"))
      let hydra = hydra
      let keyframes = keyframes
      hydra.performOnFrameQueue
      {
        let stage = hydra.stage
        let prim = stage.GetPrimAtPath(Sdf.Path(path))
        let name = Self.rayVisibilityName(prim, camera: camera)
        let animated = (prim.attribute(named: name)?.GetNumTimeSamples() ?? 0) > 0
        DispatchQueue.main.async
        {
          // Keyed edits and auto keying go through the keyframe path, which holds them in the session layer.
          if keyframes?.write(path,
                              name,
                              [on ? 1 : 0],
                              type: .bool,
                              animated: animated) == true
          {
            return
          }
          hydra.performOnFrameQueue
          {
            let stage = hydra.stage
            _ = SceneEdit.setValue(stage,
                                   path,
                                   name,
                                   [on ? 1 : 0],
                                   type: Sdf.getValueType(for: .bool))
            Authoring.inDepartment(stage)
            {
              let prim = stage.GetPrimAtPath(Sdf.Path(path))
              if camera, prim.attributes.renderMan.visibility.camera.isValid { prim.renderMan.visibility.camera = on ? 1 : 0 }
              if !camera, prim.attributes.renderManLight.visibleInRefractionPath.isValid
              {
                prim.renderManLight.visibleInRefractionPath = on
              }
            }
          }
        }
      }
    }

    /// Returns a light's texture at a frame and the label of its color space.
    nonisolated static func lightTexture(_ prim: UsdPrim,
                                         _ time: Double) -> (file: String, colorSpace: String)
    {
      let attribute = prim.attribute(named: UsdLux.RectLight.names.inputs.texture.file)
      var value = Pixar.VtValue()
      let file = attribute.map { $0.Get(&value, Pixar.UsdTimeCode(time)) } == true
        ? String(Pixar.HdAkariDescribeValue(value)) : ""
      let space = attribute.map { String($0.GetColorSpace().string) } ?? ""
      return (file, colorSpaceLabel(space))
    }

    /// Returns the panel's fields for a list of attributes or shader inputs.
    nonisolated static func fields(_ list: [SceneEdit.Attribute]) -> [Field]
    {
      list.map
      { a in
        let v = Array(a.values)
        return Field(name: a.name,
                     isColor: a.isColor,
                     value: String(a.value),
                     components: Int(a.components),
                     values: v.count == 3 ? SIMD3(v[0], v[1], v[2]) : .zero,
                     texture: String(a.texture),
                     label: a.label,
                     page: a.page,
                     options: a.options,
                     checkbox: a.checkbox)
      }
    }

    /// Returns whether two field lists show the same names and values, which is what a frame change can alter.
    nonisolated static func sameValues(_ a: [Field],
                                       _ b: [Field]) -> Bool
    {
      a.count == b.count && zip(a, b).allSatisfy
      {
        $0.name == $1.name
          && $0.value == $1.value
          && $0.values == $1.values
          && $0.texture == $1.texture
          && $0.checkbox == $1.checkbox
      }
    }

    /// Returns camera and light values by name, from the three numbers that `SceneEdit.values` gives each one.
    nonisolated static func values(_ flat: [Double]) -> [Tf.Token: [Double]]
    {
      var values: [Tf.Token: [Double]] = [:]
      for (i, name) in (cameraNames + lightNames).enumerated() where i * 3 + 2 < flat.count
      {
        let v = Array(flat[i * 3 ..< i * 3 + 3])
        if !v[0].isNaN { values[name] = v }
      }
      return values
    }

    /// Returns the key states for the decorators. Any animated transform op counts for the whole transform.
    nonisolated static func keyStates(_ stage: UsdStage,
                                      _ path: String,
                                      _ time: Double) -> [String: KeyState]
    {
      var states: [String: KeyState] = [:]
      for channel in SceneEdit.channels(stage, [path])
      {
        let state: KeyState = channel.times.contains { abs($0 - time) < 1e-6 } ? .keyed : .animated
        states[channel.id] = state
        if channel.name.hasPrefix("xformOp:")
        {
          let id = KeyTarget(path: channel.path, name: KeyTarget.transform).id
          states[id] = max(states[id] ?? .none, state)
        }
      }
      return states
    }

    func follow(_ placement: Layout.Placement)
    {
      parent = placement.parent
      let (t, r, s) = Self.euler(placement.local)
      if Akari.Math.distance(t, location) > 1e-9 { location = t }
      if Akari.Math.distance(r, rotation) > 1e-7 { rotation = r }
      if Akari.Math.distance(s, scale) > 1e-9 { scale = s }
    }

    /// Returns the translation, the xyz euler rotation in degrees, and the scale, the way the properties show a
    /// transform.
    nonisolated static func euler(_ m: Akari.Math.Double4x4) -> (SIMD3<Double>, SIMD3<Double>, SIMD3<Double>)
    {
      let (t, q, s) = Layout.decompose(m)
      let r = Akari.Math.Double3x3(q)
      let y = asin(max(-1, min(1, -r.columns.0.z)))
      let x = atan2(r.columns.1.z, r.columns.2.z)
      let z = atan2(r.columns.0.y, r.columns.0.x)
      return (t, SIMD3(x, y, z) * 180 / .pi, s)
    }

    nonisolated static func compose(_ t: SIMD3<Double>,
                                    _ degrees: SIMD3<Double>,
                                    _ s: SIMD3<Double>) -> Akari.Math.Double4x4
    {
      let r = degrees * .pi / 180
      let qx = Akari.Math.QuaternionDouble(angle: r.x, axis: SIMD3(1, 0, 0))
      let qy = Akari.Math.QuaternionDouble(angle: r.y, axis: SIMD3(0, 1, 0))
      let qz = Akari.Math.QuaternionDouble(angle: r.z, axis: SIMD3(0, 0, 1))
      return Layout.compose(t, qz * qy * qx, s)
    }

    /// Starts an action for a property edit. Edits to the same property less than a second apart, like a drag over a
    /// number field, join the action already started.
    func checkpoint(_ name: String)
    {
      if name != lastCheckpointName
        || Date().timeIntervalSince(lastCheckpoint) > 1
      {
        layout?.checkpoint(name)
      }

      lastCheckpoint = Date()
      lastCheckpointName = name
      preview?.wake()
    }

    /// Reads the material again after something else changed it, such as the node editor, a script or an undo. Returns
    /// false while the panel is making an edit of its own, which is left alone until it is done.
    func followEdits() -> Bool
    {
      guard Date().timeIntervalSince(lastCheckpoint) > 0.3 else { return false }
      guard let path else { return true }

      let load = loads
      let time = hydra.currentTimeCode
      let hydra = hydra
      hydra.performOnFrameQueue
      { [weak self] in
        let info = SceneEdit.inspect(hydra.stage, path, time)
        guard info.valid else { return }

        let inputs = Self.fields(Array(info.inputs))
        let material = info.material
        let shader = info.shader

        DispatchQueue.main.async
        { [weak self] in
          guard let self, loads == load else { return }

          if self.material != material || self.shader != shader { self.load(path) }
          else if self.inputs != inputs { self.inputs = inputs }
        }
      }
      return true
    }

    private func writeTransform()
    {
      guard let path else { return }
      checkpoint("Transform")
      layout?.setLocals([path: Self.compose(location, rotation, scale)])
    }

    func transform(_ keyPath: ReferenceWritableKeyPath<Inspector, SIMD3<Double>>,
                   _ i: Int) -> Binding<Double>
    {
      Binding(get: { (self.liveTransform[keyPath] ?? self[keyPath: keyPath])[i] },
              set:
              { value in
                self.liveTransform = [:]
                self[keyPath: keyPath][i] = value
                self.writeTransform()
              })
    }

    /// Writes numbers to an attribute of the prim, or of `target`.
    /// Writes a property the way its control does: as one undo step, held for keying when it is animated or auto keying
    /// is on, and with the light schema it needs applied first. `animated` is for a writer that read it off the stage,
    /// like a script, and otherwise the panel's key state says.
    func write(_ name: Tf.Token,
               _ numbers: [Double],
               type: Sdf.ValueTypeNameType = .float,
               on target: String? = nil,
               animated known: Bool? = nil)
    {
      guard let path = target ?? path else { return }
      checkpoint("Set \(name.string)")
      let animated = known ?? (keyState(KeyTarget(path: path, name: name.string)) != .none)
      if keyframes?.write(path,
                          name,
                          numbers,
                          type: type,
                          animated: animated) == true
      {
        return
      }
      let hydra = hydra
      hydra.performOnFrameQueue
      {
        SceneEdit.applyLightSchema(hydra.stage, path, for: name)
        SceneEdit.setValue(hydra.stage,
                           path,
                           name,
                           numbers,
                           type: Sdf.getValueType(for: type))
      }
    }

    /// Returns the menu entry for a light texture's color space tag. Any tag that Akari reads with rec.709 primaries
    /// shows as linear rec.709.
    nonisolated static func colorSpaceLabel(_ space: String) -> String
    {
      if space.isEmpty { return colorSpaces[0].label }

      let ap1 = Pixar.HdAkariHasAp1Primaries(std.string(space)) && !space.hasPrefix("srgb")
      return ap1 ? colorSpaces[2].label : colorSpaces[1].label
    }

    /// Whether the light is of a kind that shines through a picture.
    var takesLightTexture: Bool
    {
      typeName == .rectLight
        || typeName == .domeLight
        || !lightTexture.isEmpty
    }

    /// Puts a picture on one of the shader's inputs, or takes it off with no file.
    func setTexture(_ field: Field,
                    _ file: URL?)
    {
      guard !shader.isEmpty else { return }

      checkpoint(file == nil ? "Remove Texture" : "Set Texture")
      let hydra = hydra
      let path = shader
      let name = field.name
      let use: SceneEdit.TextureUse = field.isColor ? .color : field.components == 1 ? .number : .normal
      hydra.performOnFrameQueue
      {
        SceneEdit.pickTexture(hydra.stage,
                              path,
                              name,
                              file,
                              as: use)
      }
    }

    /// Sets the picture the light shines through, or takes it off with no file.
    func setLightTexture(_ file: URL?)
    {
      guard let path else { return }

      checkpoint(file == nil ? "Remove Texture" : "Set Texture")
      let hydra = hydra
      hydra.performOnFrameQueue { SceneEdit.setLightTexture(hydra.stage, path, file) }
    }

    /// Tags the light's texture with the color space picked from the menu.
    func pickTextureColorSpace(_ label: String)
    {
      guard let path, let space = Self.colorSpaces.first(where: { $0.label == label })?.token else { return }
      checkpoint("Set Texture Color Space")
      let hydra = hydra
      hydra.performOnFrameQueue
      {
        SceneEdit.setColorSpace(hydra.stage,
                                path,
                                UsdLux.RectLight.names.inputs.texture.file,
                                space)
      }
    }

    func token(_ name: Tf.Token,
               _ value: Tf.Token,
               on target: String? = nil)
    {
      guard let path = target ?? path else { return }
      checkpoint("Set \(name.string)")
      let hydra = hydra
      hydra.performOnFrameQueue { SceneEdit.setToken(hydra.stage, path, name, value) }
    }

    func number(_ name: Tf.Token,
                _ i: Int = 0,
                scale: Double = 1,
                fallback: Double = 0) -> Binding<Double>
    {
      Binding(get: { ((self.liveValues[name] ?? self.values[name])?[i] ?? fallback) * scale },
              set:
              { value in
                self.liveValues = [:]
                var v = self.values[name] ?? [
                  fallback,
                  fallback,
                  fallback,
                ]
                v[i] = value / scale
                self.values[name] = v

                let range = name == .clippingRange
                let type: Sdf.ValueTypeNameType = range ? .float2 : Self.doubleNames.contains(name) ? .double : .float
                self.write(name,
                           range ? Array(v.prefix(2)) : [v[0]],
                           type: type)
              })
    }

    var lightColor: Binding<SIMD3<Float>>
    {
      Binding(get: { SIMD3<Float>((self.values[UsdLux.LightAPI.names.inputs.color].map { SIMD3($0[0], $0[1], $0[2]) } ?? SIMD3(1, 1, 1))) },
              set:
              { color in
                let v = [
                  Double(color.x),
                  Double(color.y),
                  Double(color.z),
                ]
                self.values[UsdLux.LightAPI.names.inputs.color] = v
                self.write(UsdLux.LightAPI.names.inputs.color, v, type: .color3f)
              })
    }

    enum Flag
    {
      case visible
      case active
      case instanceable
    }

    func flag(_ flag: Flag) -> Binding<Bool>
    {
      let keyPath: ReferenceWritableKeyPath<Inspector, Bool> = switch flag
      {
        case .visible: \.visible
        case .active: \.active
        case .instanceable: \.instanceable
      }

      return Binding(get: { self[keyPath: keyPath] },
                     set:
                     { on in
                       self[keyPath: keyPath] = on
                       self.setFlag(flag, on)
                     })
    }

    /// Turns a prim's visibility, activity or instancing on or off as one undo step, for the prim shown or `target`.
    func setFlag(_ flag: Flag,
                 _ on: Bool,
                 on target: String? = nil)
    {
      guard let path = target ?? path else { return }
      checkpoint("\(on ? "Turn On" : "Turn Off") \("\(flag)".capitalized)")
      if flag == .visible, path == self.path, keysVisibility(on) { return }

      let hydra = hydra
      hydra.performOnFrameQueue
      {
        switch flag
        {
          case .visible: SceneEdit.setVisible(hydra.stage, path, on)
          case .active: _ = SceneEdit.setActive(hydra.stage, path, on)
          case .instanceable: _ = SceneEdit.setInstanceable(hydra.stage, path, on)
        }
      }
      // The outliner shows these on its rows.
      layout?.primsChanged()
    }

    /// Shows or hides a prim whose visibility is animated, or any prim under auto keying.
    private func keysVisibility(_ on: Bool) -> Bool
    {
      guard let layout, let path else { return false }

      let target = KeyTarget(path: path, name: "visibility")
      return layout.keyframes.write(target, animated: keyState(target) != .none)
      { stage in
        guard let prim = SceneEdit.prim(stage, path) else { return false }

        return Pixar.UsdGeomImageable(prim).GetVisibilityAttr()
          .Set(on ? Tf.Token("inherited") : Tf.Token("invisible"), Pixar.UsdTimeCode.Default())
      }
    }

    /// Whether the camera sees the light itself, written to Akari's attribute and to RenderMan's where the light has
    /// one.
    var lightCameraVisible: Binding<Bool>
    {
      Binding(get: { self.cameraVisible },
              set:
              { on in
                self.cameraVisible = on
                self.setRayVisibility(on, camera: true)
              })
    }

    /// Whether glass shows the light's light, written to Akari's attribute and to RenderMan's where the light has one.
    var lightRefractionVisible: Binding<Bool>
    {
      Binding(get: { self.refractionVisible },
              set:
              { on in
                self.refractionVisible = on
                self.setRayVisibility(on, camera: false)
              })
    }

    /// Returns a binding to an on or off attribute of the prim, written as a bool.
    func toggle(_ name: Tf.Token,
                fallback: Bool) -> Binding<Bool>
    {
      Binding(get: { (self.values[name]?[0]).map { $0 != 0 } ?? fallback },
              set:
              { on in
                let v: [Double] = [
                  on ? 1 : 0,
                  on ? 1 : 0,
                  on ? 1 : 0,
                ]
                self.values[name] = v
                self.write(name,
                           [v[0]],
                           type: .bool)
              })
    }

    /// Returns a binding to a color attribute of the prim.
    func color(_ name: Tf.Token,
               fallback: SIMD3<Float>) -> Binding<SIMD3<Float>>
    {
      Binding(get: { self.values[name].map { SIMD3<Float>(Float($0[0]), Float($0[1]), Float($0[2])) } ?? fallback },
              set:
              { color in
                let v = [
                  Double(color.x),
                  Double(color.y),
                  Double(color.z),
                ]
                self.values[name] = v
                self.write(name,
                           v,
                           type: .color3f)
              })
    }

    /// Akari's own light switches: whether a light bounces into the probes, and whether it keeps full quality shadows.
    enum AkariLightFlag
    {
      case probes
      case hero
    }

    func akariLight(_ flag: AkariLightFlag) -> Binding<Bool>
    {
      Binding(get: { flag == .probes ? self.lightProbes : self.lightHero },
              set:
              { on in
                switch flag
                {
                  case .probes: self.lightProbes = on
                  case .hero: self.lightHero = on
                }
                self.setAkariLight(flag, on)
              })
    }

    /// Sets one of akari's own light switches as one undo step, for the light shown or `target`.
    func setAkariLight(_ flag: AkariLightFlag,
                       _ on: Bool,
                       on target: String? = nil)
    {
      guard let path = target ?? path else { return }
      checkpoint(flag == .probes ? "Set Light Probes" : "Set Hero Light")
      let hydra = hydra
      hydra.performOnFrameQueue
      {
        let stage = hydra.stage
        Authoring.inDepartment(stage)
        {
          let prim = stage.GetPrimAtPath(Sdf.Path(path))
          switch flag
          {
            case .probes: prim.akari.light.probes = on
            case .hero: prim.akari.hero = on
          }
        }
      }
    }

    func input(_ i: Int) -> Binding<Double>
    {
      Binding(get: { i < self.inputs.count ? self.inputs[i].values.x : 0 },
              set:
              { value in
                guard i < self.inputs.count else { return }
                self.inputs[i].values.x = value
                self.write(self.inputs[i].name, [value], on: self.shader)
              })
    }

    func inputColor(_ i: Int) -> Binding<SIMD3<Float>>
    {
      Binding(get: { i < self.inputs.count ? SIMD3<Float>(self.inputs[i].values) : .zero },
              set:
              { color in
                guard i < self.inputs.count else { return }
                self.inputs[i].values = SIMD3<Double>(color)
                self.write(self.inputs[i].name,
                           [
                             Double(color.x),
                             Double(color.y),
                             Double(color.z),
                           ],
                           type: .color3f,
                           on: self.shader)
              })
    }

    /// The inputs on their pages in the order the definition gives them, or none when it has no pages.
    var pages: [Page]
    {
      if isPxrSurface { return pxrSurfacePages }
      guard inputs.contains(where: { !$0.page.isEmpty }) else { return [] }
      func slot(_ title: String,
                in pages: inout [Page]) -> Int
      {
        if let i = pages.firstIndex(where: { $0.title == title }) { return i }
        pages.append(Page(title: title))
        return pages.count - 1
      }

      var pages: [Page] = []
      for (i, field) in inputs.enumerated()
      {
        let path = field.page.isEmpty ? ["Other"] : field.page.split(separator: ":").map(String.init)
        let top = slot(path[0], in: &pages)
        if path.count == 1
        {
          pages[top].inputs.append(i)
        }
        else
        {
          let sub = slot(path[1...].joined(separator: " "), in: &pages[top].pages)
          pages[top].pages[sub].inputs.append(i)
        }
      }

      if !pages.isEmpty { pages[0].expanded = true }
      return pages
    }

    func inputOption(_ i: Int) -> Binding<SceneEdit.Option?>
    {
      Binding(get: { i < self.inputs.count ? self.inputs[i].options.first { $0.value == self.inputs[i].values.x } : nil },
              set:
              { option in
                guard let option, i < self.inputs.count else { return }
                self.inputs[i].values.x = option.value
                self.write(self.inputs[i].name,
                           [option.value],
                           type: .int,
                           on: self.shader)
              })
    }

    func inputFlag(_ i: Int) -> Binding<Bool>
    {
      Binding(get: { i < self.inputs.count && self.inputs[i].values.x != 0 },
              set:
              { on in
                guard i < self.inputs.count else { return }
                self.inputs[i].values.x = on ? 1 : 0
                self.write(self.inputs[i].name,
                           [on ? 1 : 0],
                           type: .int,
                           on: self.shader)
              })
    }

    func materialPreview() -> MaterialPreview
    {
      if let preview { return preview }
      let made = MaterialPreview(host: hydra)
      made.show(material: material)
      preview = made
      return made
    }

    /// Binds the stage's material at `material` to the active prim.
    func bind(material: String)
    {
      guard let path, material != self.material else { return }
      layout?.checkpoint("Bind Material")
      let hydra = hydra
      hydra.performOnFrameQueue
      {
        SceneEdit.bindMaterial(hydra.stage, path, material)
        DispatchQueue.main.async { [weak self = self] in self?.load(path) }
      }
    }

    /// The material of a face of the mesh.
    func material(ofFace face: Int) -> String
    {
      faceMaterials.first { $0.value.contains(Int32(face)) }?.key ?? material
    }

    /// Gives the faces that are selected in edit mode a material.
    func assign(material: String)
    {
      guard let layout,
            layout.mode == .edit,
            let mesh = layout.mesh else { return }

      let faces = Set(mesh.selectedFaceList.map(Int32.init))
      guard !faces.isEmpty else { return }

      layout.checkpoint("Assign Material")
      let hydra = hydra
      let path = mesh.path
      hydra.performOnFrameQueue
      {
        _ = SceneEdit.assign(hydra.stage,
                             path,
                             faces: faces,
                             material: material)
        DispatchQueue.main.async { [weak self = self] in self?.load(path) }
      }
    }

    /// Makes the material shade as hair, or as a surface again.
    func shadeAsHair(_ on: Bool)
    {
      guard let path, !shader.isEmpty, on != isHair else { return }
      layout?.checkpoint(on ? "Shade as Hair" : "Shade as Surface")
      let hydra = hydra
      let shader = shader
      hydra.performOnFrameQueue
      {
        SceneEdit.setHair(hydra.stage, shader, on)
        DispatchQueue.main.async { [weak self = self] in self?.load(path) }
      }
    }

    func newMaterial()
    {
      guard let path else { return }
      layout?.checkpoint("New Material")
      let hydra = hydra
      hydra.performOnFrameQueue
      {
        _ = SceneEdit.newMaterial(hydra.stage, path)
        DispatchQueue.main.async { [weak self = self] in self?.load(path) }
      }
    }

    /// Returns the UI's name for a shader input, or its own name spelled out in words.
    nonisolated static func label(_ input: Tf.Token) -> String
    {
      let namespace = Tf.Token.inputs.string
      let name = input.string.hasPrefix(namespace) ? String(input.string.dropFirst(namespace.count)) : input.string
      if let known = ShaderInput(rawValue: name) { return known.label }

      var words = ""
      for c in name
      {
        if c.isUppercase, words.last?.isLowercase == true { words.append(" ") }
        words.append(words.isEmpty ? Character(c.uppercased()) : c)
      }

      return words
    }
  }
}

#if !canImport(Usd)
  extension Pixar.SdfValueTypeNameType: @unchecked Sendable {}
#endif
