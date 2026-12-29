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
import HdAkari
import HydraKit
import struct SwiftCrossUI.Binding
import protocol SwiftCrossUI.ObservableObject
import class SwiftCrossUI.Published

extension Kraken
{
  /// The sky, fog and render settings that a scene keeps on its render settings prim, read back at each frame so they
  /// can animate.
  @MainActor
  final class WorldState: ObservableObject
  {
    /// A value of the world, and where the stage and the render settings each keep it.
    struct Property
    {
      let label: String
      let key: KeyPath<Akari.Properties, Usd.Property<Float?>> & Sendable
      let authored: WritableKeyPath<Akari.StageWorld, Float?> & Sendable
      let setting: WritableKeyPath<RenderSettings, Float> & Sendable
      /// What the render settings value is multiplied by on the stage.
      var scale: Float = 1
      var isFog = false
      /// The shorter label its row shows inside a panel that already names it, like Coverage under Clouds.
      var short: String?
      var isCloud = false

      var name: Tf.Token
      {
        Akari.Properties.shared[keyPath: key].name
      }

      /// What the property's row reads.
      var title: String
      {
        short ?? label
      }

      static let sunHeight = Property(label: "Sun Height",
                                      key: \.sun.height,
                                      authored: \.sunHeight,
                                      setting: \.light.sunHeight)
      static let sunAngle = Property(label: "Sun Angle",
                                     key: \.sun.angle,
                                     authored: \.sunAngle,
                                     setting: \.light.sunAngle,
                                     scale: 180 / .pi)
      static let sunAzimuth = Property(label: "Sun Azimuth",
                                       key: \.sun.azimuth,
                                       authored: \.sunAzimuth,
                                       setting: \.light.sunAzimuth,
                                       scale: 180 / .pi)
      static let moonHeight = Property(label: "Moon Height",
                                       key: \.sun.moonHeight,
                                       authored: \.moonHeight,
                                       setting: \.light.highestMoon)
      static let moonStrength = Property(label: "Moon Strength",
                                         key: \.sun.moonStrength,
                                         authored: \.moonStrength,
                                         setting: \.light.moonStrength)
      static let moonTemperature = Property(label: "Moon Temperature",
                                            key: \.sun.moonTemperature,
                                            authored: \.moonTemperature,
                                            setting: \.light.moonTemperature)
      static let density = Property(label: "Density",
                                    key: \.volume.density,
                                    authored: \.density,
                                    setting: \.volume.density,
                                    isFog: true)
      static let anisotropy = Property(label: "Anisotropy",
                                       key: \.volume.anisotropy,
                                       authored: \.anisotropy,
                                       setting: \.volume.anisotropy,
                                       isFog: true)
      static let maxDistance = Property(label: "Max Distance",
                                        key: \.volume.maxDistance,
                                        authored: \.maxDistance,
                                        setting: \.volume.maxDistance,
                                        isFog: true)

      static let cloudCoverage = Property(label: "Cloud Coverage",
                                          key: \.clouds.coverage,
                                          authored: \.cloudCoverage,
                                          setting: \.light.clouds.coverage,
                                          short: "Coverage",
                                          isCloud: true)
      static let cloudAltitude = Property(label: "Cloud Altitude",
                                          key: \.clouds.altitude,
                                          authored: \.cloudAltitude,
                                          setting: \.light.clouds.altitude,
                                          short: "Altitude",
                                          isCloud: true)
      static let cloudSize = Property(label: "Cloud Size",
                                      key: \.clouds.size,
                                      authored: \.cloudSize,
                                      setting: \.light.clouds.size,
                                      short: "Size",
                                      isCloud: true)
      static let cloudDensity = Property(label: "Cloud Density",
                                         key: \.clouds.density,
                                         authored: \.cloudDensity,
                                         setting: \.light.clouds.density,
                                         short: "Density",
                                         isCloud: true)
      static let cloudSoftness = Property(label: "Cloud Softness",
                                          key: \.clouds.softness,
                                          authored: \.cloudSoftness,
                                          setting: \.light.clouds.softness,
                                          short: "Softness",
                                          isCloud: true)
      static let cloudTear = Property(label: "Cloud Tear",
                                      key: \.clouds.tear,
                                      authored: \.cloudTear,
                                      setting: \.light.clouds.tear,
                                      short: "Tear",
                                      isCloud: true)
      static let cloudDrift = Property(label: "Cloud Drift",
                                       key: \.clouds.drift,
                                       authored: \.cloudDrift,
                                       setting: \.light.clouds.drift,
                                       short: "Drift",
                                       isCloud: true)
      static let cloudShadows = Property(label: "Cloud Shadows",
                                         key: \.clouds.shadows,
                                         authored: \.cloudShadows,
                                         setting: \.light.clouds.shadows,
                                         short: "Shadows",
                                         isCloud: true)
      static let cloudGlow = Property(label: "Cloud Glow",
                                      key: \.clouds.glow,
                                      authored: \.cloudGlow,
                                      setting: \.light.clouds.glow,
                                      short: "Glow",
                                      isCloud: true)
      static let cloudDetail = Property(label: "Cloud Detail",
                                        key: \.clouds.detail,
                                        authored: \.cloudDetail,
                                        setting: \.light.clouds.detail,
                                        short: "Detail",
                                        isCloud: true)

      static let all = [
        sunHeight,
        sunAngle,
        sunAzimuth,
        moonHeight,
        moonStrength,
        moonTemperature,
        cloudCoverage,
        cloudAltitude,
        cloudSize,
        cloudDensity,
        cloudSoftness,
        cloudTear,
        cloudDrift,
        cloudShadows,
        cloudGlow,
        cloudDetail,
        density,
        anisotropy,
        maxDistance,
      ]
    }

    /// The kraken api's world value for each attribute the world tab edits, by attribute name.
    static let scriptValues: [String: String] = [
      Property.sunHeight.name.string: "sunHeight",
      Property.sunAngle.name.string: "sunAngle",
      Property.sunAzimuth.name.string: "sunAzimuth",
      Property.moonHeight.name.string: "moonHeight",
      Property.moonStrength.name.string: "moonStrength",
      Property.moonTemperature.name.string: "moonTemperature",
      Property.cloudCoverage.name.string: "cloudCoverage",
      Property.cloudAltitude.name.string: "cloudAltitude",
      Property.cloudSize.name.string: "cloudSize",
      Property.cloudDensity.name.string: "cloudDensity",
      Property.cloudSoftness.name.string: "cloudSoftness",
      Property.cloudTear.name.string: "cloudTear",
      Property.cloudDrift.name.string: "cloudDrift",
      Property.cloudShadows.name.string: "cloudShadows",
      Property.cloudGlow.name.string: "cloudGlow",
      Property.cloudDetail.name.string: "cloudDetail",
      Property.density.name.string: "density",
      Property.anisotropy.name.string: "anisotropy",
      Property.maxDistance.name.string: "maxDistance",
      Akari.Properties.shared.clouds.enable.name.string: "clouds",
    ]

    /// The prim that holds the world, or the one its first edit makes.
    private(set) var path = ""

    /// Whether the stage has the prim yet.
    private var exists = false

    /// What the stage authors on the current frame.
    @Published private var authored = Akari.StageWorld()

    /// Whether the stage turns the fog on, or nil when it leaves that to the render settings.
    @Published private var fog: Bool?

    /// The key state on the current frame for each animated value, by `KeyTarget.id`.
    @Published private(set) var keyStates: [String: KeyState] = [:]

    /// The newest values during playback, unpublished so the panel isn't laid out again every frame.
    private var live: Akari.StageWorld?

    weak var layout: Layout?

    init(layout: Layout)
    {
      self.layout = layout
    }

    func target(_ property: Property) -> KeyTarget
    {
      KeyTarget(path: path, name: property.name.string)
    }

    func keyState(_ property: Property) -> KeyState
    {
      keyStates[target(property).id] ?? .none
    }

    // MARK: reading

    /// Reads the world off the stage after a frame change, a key edit, an undo or a new scene.
    func reload()
    {
      read
      { [weak self] path, exists, world, fog, states in
        guard let self else { return }

        self.live = nil
        self.path = path
        self.exists = exists
        if self.authored != world { self.authored = world }
        if self.fog != fog { self.fog = fog }
        if self.keyStates != states { self.keyStates = states }
        self.layout?.settings?.adopt(world, live: false)
      }
    }

    /// Rereads only what animates, for every frame of playback.
    func reloadAnimated()
    {
      guard !keyStates.isEmpty else { return }

      read
      { [weak self] _, _, world, _, states in
        guard let self else { return }

        self.live = world
        if self.keyStates != states { self.keyStates = states }
        self.layout?.settings?.adopt(world, live: true)
      }
    }

    private func read(_ done: @escaping @MainActor @Sendable (String, Bool, Akari.StageWorld, Bool?, [String: KeyState]) -> Void)
    {
      guard let layout else { return }

      let time = layout.hydra.currentTimeCode
      layout.onStage
      { stage in
        let settings = Akari.StageWorld.settingsPath(stage)
        let world = Akari.StageWorld(stage, settings, at: time)
        let fog = settings.flatMap { stage.GetPrimAtPath($0).at(time).akari.volumetrics }

        let path = (settings ?? Akari.StageWorld.newSettingsPath(stage)).string
        let states = settings == nil ? [:] : Inspector.keyStates(stage, path, time)

        DispatchQueue.main.async { done(path, settings != nil, world, fog, states) }
      }
    }

    // MARK: editing

    func binding(_ property: Property) -> Binding<Double>
    {
      Binding(get: { Double(self.value(property)) }, set: { self.set(property, Float($0)) })
    }

    /// Returns the engine's own default for a value of the world, in the units the stage keeps it in.
    func fallback(_ property: Property) -> Double?
    {
      layout?.settings.map { Double($0.defaults[keyPath: property.setting] * property.scale) }
    }

    /// Sets the value `target` names back to the engine's default. Returns false when it isn't one of the world's.
    func reset(_ target: KeyTarget) -> Bool
    {
      guard target.path == path, let defaults = layout?.settings?.defaults else { return false }

      if let property = Property.all.first(where: { $0.name.string == target.name })
      {
        set(property, defaults[keyPath: property.setting] * property.scale)
        return true
      }

      guard let setting = Akari.RenderEngine.HydraSetting.named(target.name) else { return false }

      setSettings([(key: target.name, value: setting.get(defaults))])
      return true
    }

    /// The fog toggle, which lives on the stage once the stage has a say in it.
    var fogBinding: Binding<Bool>
    {
      Binding(get: { self.fog ?? self.layout?.settings?.current.features.contains(.volumetrics) ?? false },
              set: { self.setFog($0) })
    }

    /// The clouds toggle, which lives on the stage once the stage has a say in it.
    var cloudsBinding: Binding<Bool>
    {
      Binding(get: { (self.live ?? self.authored).clouds ?? self.layout?.settings?.current.light.clouds.enabled ?? false },
              set: { self.setClouds($0) })
    }

    private func value(_ property: Property) -> Float
    {
      (live ?? authored)[keyPath: property.authored] ?? setting(property)
    }

    private func setting(_ property: Property) -> Float
    {
      (layout?.settings?.current[keyPath: property.setting] ?? 0) * property.scale
    }

    private func set(_ property: Property,
                     _ value: Float)
    {
      guard let layout else { return }

      // The stage keeps the world from its first edit, so it is saved with the scene.
      let isAuthored = authored[keyPath: property.authored] != nil
      layout.inspector.checkpoint("Set \(property.label)")
      if !isAuthored { layout.onStage(author(property, value)) }

      live = nil
      authored[keyPath: property.authored] = value
      layout.settings?.adopt(authored, live: false)

      let path = path
      let name = property.name
      let numbers = [Double(value)]
      if layout.keyframes.write(path,
                                name,
                                numbers,
                                type: .float,
                                animated: keyState(property) != .none)
      {
        return
      }

      layout.onStage { SceneEdit.setValue($0, path, name, numbers, type: Sdf.getValueType(for: .float)) }
    }

    private func setFog(_ on: Bool)
    {
      guard let layout else { return }

      layout.inspector.checkpoint("Turn \(on ? "On" : "Off") Volume")
      if !exists { layout.onStage(prepare()) }
      fog = on
      authored.volumetrics = on
      layout.settings?.adopt(authored, live: false)

      let path = path
      layout.onStage
      {
        SceneEdit.setValue($0,
                           path,
                           Akari.Properties.shared.volumetrics.name,
                           [on ? 1 : 0],
                           type: Sdf.getValueType(for: .bool))
      }
    }

    private func setClouds(_ on: Bool)
    {
      guard let layout else { return }

      layout.inspector.checkpoint("Turn \(on ? "On" : "Off") Clouds")
      if !exists { layout.onStage(prepare()) }
      live = nil
      authored.clouds = on
      layout.settings?.adopt(authored, live: false)

      let path = path
      layout.onStage
      {
        SceneEdit.setValue($0,
                           path,
                           Akari.Properties.shared.clouds.enable.name,
                           [on ? 1 : 0],
                           type: Sdf.getValueType(for: .bool))
      }
    }

    func target(_ key: String) -> KeyTarget
    {
      KeyTarget(path: path, name: key)
    }

    func keyState(_ key: String) -> KeyState
    {
      keyStates[target(key).id] ?? .none
    }

    /// Authors the render settings that the render tab changed, held or keyed where they animate, the way the inspector
    /// edits are.
    func setSettings(_ values: [(key: String, value: Akari.RenderEngine.HydraSetting.Value)])
    {
      guard let layout, !values.isEmpty else { return }

      let label = values.count == 1 ? Akari.RenderEngine.HydraSetting.named(values[0].key)?.name ?? "Render Setting" : "Render Settings"
      layout.inspector.checkpoint("Set \(label)")
      if !exists { layout.onStage(prepare()) }

      live = nil
      for (key, value) in values
      {
        guard let setting = Akari.RenderEngine.HydraSetting.named(key) else { continue }
        authored.settings[key] = value

        let assign = Self.assign(path, setting, value)
        if layout.keyframes.write(target(key), animated: keyState(key) != .none, assign) { continue }

        let path = path
        layout.onStage { stage in _ = Authoring.edit(stage, path) { _, stage in assign(stage) } }
      }

      layout.settings?.adopt(authored, live: false)
    }

    /// Writes `value` as the setting's value on the prim at `path`, in whatever layer the caller targets the stage at.
    private nonisolated static func assign(_ path: String,
                                           _ setting: Akari.RenderEngine.HydraSetting,
                                           _ value: Akari.RenderEngine.HydraSetting.Value) -> @Sendable (UsdStage) -> Bool
    {
      let key = setting.key
      let type = setting.type
      let parts = value.parts
      let write: @Sendable (UsdStage) -> Bool =
      { stage in
        Pixar.HdAkariSetRenderSetting(stage,
                                      std.string(path),
                                      std.string(key),
                                      std.string(type),
                                      parts.numbers.x,
                                      parts.numbers.y,
                                      parts.numbers.z,
                                      std.string(parts.text),
                                      .nan)
      }

      return write
    }

    /// Makes the render settings prim when there is none, and names it as the one the stage renders with when the stage
    /// names none, so hosts that read the stage only through hydra find it.
    private func prepare() -> @Sendable (UsdStage) -> Void
    {
      exists = true
      let path = path

      let create: @Sendable (UsdStage) -> Void =
      { [weak self] stage in
        let isNew = !stage.GetPrimAtPath(Sdf.Path(path)).IsValid()
        if isNew { Authoring.inDepartment(stage) { _ = UsdRender.Settings.define(stage, path: path) } }
        _ = Pixar.HdAkariNameStageRenderSettings(stage, std.string(path))

        guard isNew else { return }
        DispatchQueue.main.async { [weak self] in self?.layout?.primsChanged() }
      }

      return create
    }

    /// Puts the value that `target` names on the stage so it can be keyed, and returns nil when it is already there or
    /// doesn't belong to the world.
    func seed(_ target: KeyTarget) -> (@Sendable (UsdStage) -> Void)?
    {
      guard target.path == path else { return nil }

      if let property = Property.all.first(where: { $0.name.string == target.name })
      {
        guard authored[keyPath: property.authored] == nil else { return nil }
        return author(property, setting(property))
      }

      // A render setting that the stage doesn't author yet gets the value the frame draws with.
      guard let setting = Akari.RenderEngine.HydraSetting.named(target.name),
            authored.settings[target.name] == nil,
            let shown = layout?.settings?.shown else { return nil }

      let value = setting.get(shown)
      authored.settings[target.name] = value

      let create = exists ? nil : prepare()
      let assign = Self.assign(path, setting, value)
      let write: @Sendable (UsdStage) -> Void =
      { stage in
        create?(stage)
        _ = Authoring.edit(stage, target.path) { _, stage in assign(stage) }
      }

      return write
    }

    /// Writes `value` as the property's default on the stage, making the render settings prim when there is none.
    private func author(_ property: Property,
                        _ value: Float) -> @Sendable (UsdStage) -> Void
    {
      let path = path
      let key = property.key

      // Fog that is keyed while it shows has to show in the saved scene too.
      let showsFog = property.isFog
        && fog == nil
        && fogBinding.wrappedValue
      let showsClouds = property.isCloud
        && authored.clouds == nil
        && cloudsBinding.wrappedValue

      exists = true
      let write: @Sendable (UsdStage) -> Void =
      { [weak self] stage in
        let isNew = !stage.GetPrimAtPath(Sdf.Path(path)).IsValid()

        Authoring.inDepartment(stage)
        {
          let prim = isNew ? UsdRender.Settings.define(stage,
                                                       path: path).prim : stage.GetPrimAtPath(Sdf.Path(path))

          prim.akari[dynamicMember: key] = value
          if showsFog { prim.akari.volumetrics = true }
          if showsClouds { prim.akari[dynamicMember: \.clouds.enable] = true }
        }

        _ = Pixar.HdAkariNameStageRenderSettings(stage, std.string(path))

        guard isNew else { return }
        DispatchQueue.main.async { [weak self] in self?.layout?.primsChanged() }
      }

      return write
    }
  }
}
