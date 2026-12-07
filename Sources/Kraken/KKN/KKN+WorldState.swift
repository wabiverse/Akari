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
  /// the sky and fog the world tab edits, in the render settings until they are keyed and on the stage from then on
  @MainActor
  final class WorldState: ObservableObject
  {
    /// a value of the world and where the stage and the render settings each keep it
    struct Property: Sendable
    {
      let label: String
      let key: KeyPath<Akari.Properties, Usd.Property<Float?>> & Sendable
      let authored: WritableKeyPath<Akari.StageWorld, Float?> & Sendable
      let setting: WritableKeyPath<RenderSettings, Float> & Sendable
      /// makes an edit in the render settings win over the stage's own sun
      var override: @Sendable (inout RenderSettings) -> Void = { _ in }
      /// what the render settings value is multiplied by on the stage
      var scale: Float = 1
      var isFog = false

      var name: Tf.Token
      {
        Akari.Properties.shared[keyPath: key].name
      }

      static let sunHeight = Property(label: "Sun Height", key: \.sun.height, authored: \.sunHeight,
                                      setting: \.light.sunHeight, override: { $0.light.overridesStageSun = true })
      static let sunAngle = Property(label: "Sun Angle", key: \.sun.angle, authored: \.sunAngle,
                                     setting: \.light.sunAngle, override: { $0.light.overridesSunAngle = true }, scale: 180 / .pi)
      static let sunAzimuth = Property(label: "Sun Azimuth", key: \.sun.azimuth, authored: \.sunAzimuth,
                                       setting: \.light.sunAzimuth, override: { $0.light.overridesStageSun = true }, scale: 180 / .pi)
      static let density = Property(label: "Density", key: \.volume.density, authored: \.density,
                                    setting: \.volume.density, isFog: true)
      static let anisotropy = Property(label: "Anisotropy", key: \.volume.anisotropy, authored: \.anisotropy,
                                       setting: \.volume.anisotropy, isFog: true)
      static let maxDistance = Property(label: "Max Distance", key: \.volume.maxDistance, authored: \.maxDistance,
                                        setting: \.volume.maxDistance, isFog: true)

      static let all = [sunHeight, sunAngle, sunAzimuth, density, anisotropy, maxDistance]
    }

    /// the prim that holds the world, or the one its first key makes
    private(set) var path = ""

    /// what the stage authors on the current frame
    @Published private var authored = Akari.StageWorld()

    /// whether the stage turns the fog on, nil when it leaves that to the render settings
    @Published private var fog: Bool?

    /// key state on the current frame for each animated value, by `KeyTarget.id`
    @Published private(set) var keyStates: [String: KeyState] = [:]

    /// the newest values during playback, unpublished so the panel isn't laid out again every frame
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

    /// reads the world off the stage, after a frame change, a key edit, an undo or a new scene
    func reload()
    {
      read
      { [weak self] path, world, fog, states in
        guard let self else { return }

        self.live = nil
        self.path = path
        if self.authored != world { self.authored = world }
        if self.fog != fog { self.fog = fog }
        if self.keyStates != states { self.keyStates = states }
      }
    }

    /// rereads only what animates, for every frame of playback
    func reloadAnimated()
    {
      guard !keyStates.isEmpty else { return }

      read
      { [weak self] _, world, _, states in
        guard let self else { return }

        self.live = world
        if self.keyStates != states { self.keyStates = states }
      }
    }

    private func read(_ done: @escaping @MainActor @Sendable (String, Akari.StageWorld, Bool?, [String: KeyState]) -> Void)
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

        DispatchQueue.main.async { done(path, world, fog, states) }
      }
    }

    // MARK: editing

    func binding(_ property: Property) -> Binding<Double>
    {
      Binding(get: { Double(self.value(property)) }, set: { self.set(property, Float($0)) })
    }

    /// the fog toggle, on the stage once the stage has a say in it
    var fogBinding: Binding<Bool>
    {
      Binding(get: { self.fog ?? self.layout?.settings?.current.features.contains(.volumetrics) ?? false },
              set: { self.setFog($0) })
    }

    private func value(_ property: Property) -> Float
    {
      (live ?? authored)[keyPath: property.authored] ?? setting(property)
    }

    private func setting(_ property: Property) -> Float
    {
      (layout?.settings?.current[keyPath: property.setting] ?? 0) * property.scale
    }

    private func set(_ property: Property, _ value: Float)
    {
      guard let layout else { return }

      let isAuthored = authored[keyPath: property.authored] != nil
      guard isAuthored || layout.keyframes.autoKey else
      {
        layout.settings?.edit
        {
          $0[keyPath: property.setting] = value / property.scale
          property.override(&$0)
        }

        return
      }

      layout.inspector.checkpoint("Set \(property.label)")
      if !isAuthored { layout.onStage(author(property, value)) }

      live = nil
      authored[keyPath: property.authored] = value

      let path = path, name = property.name, numbers = [Double(value)]
      if layout.keyframes.write(path, name, numbers, type: .float, animated: keyState(property) != .none) { return }

      layout.onStage { SceneEdit.setValue($0, path, name, numbers, type: Sdf.getValueType(for: .float)) }
    }

    private func setFog(_ on: Bool)
    {
      guard let layout else { return }

      guard fog != nil else
      {
        layout.settings?.edit { if on { $0.features.insert(.volumetrics) } else { $0.features.remove(.volumetrics) } }
        return
      }

      layout.inspector.checkpoint("Turn \(on ? "On" : "Off") Volume")
      fog = on

      let path = path
      layout.onStage { SceneEdit.setValue($0, path, Akari.Properties.shared.volumetrics.name, [on ? 1 : 0], type: Sdf.getValueType(for: .bool)) }
    }

    /// puts the value `target` names on the stage so it can be keyed, nil when it is already there or isn't the world's
    func seed(_ target: KeyTarget) -> (@Sendable (UsdStage) -> Void)?
    {
      guard target.path == path,
            let property = Property.all.first(where: { $0.name.string == target.name }),
            authored[keyPath: property.authored] == nil else { return nil }

      return author(property, setting(property))
    }

    /// writes `value` as the property's default on the stage, making the render settings prim when there is none
    private func author(_ property: Property, _ value: Float) -> @Sendable (UsdStage) -> Void
    {
      let path = path, key = property.key

      // fog that is keyed while it shows has to show in the saved scene too
      let showsFog = property.isFog && fog == nil && fogBinding.wrappedValue

      let write: @Sendable (UsdStage) -> Void =
      { [weak self] stage in
        let isNew = !stage.GetPrimAtPath(Sdf.Path(path)).IsValid()

        Authoring.inDepartment(stage)
        {
          let prim = isNew ? UsdRender.Settings.define(stage, path: path).prim : stage.GetPrimAtPath(Sdf.Path(path))

          prim.akari[dynamicMember: key] = value
          if showsFog { prim.akari.volumetrics = true }
        }

        guard isNew else { return }
        DispatchQueue.main.async { [weak self] in self?.layout?.primsChanged() }
      }

      return write
    }
  }
}
