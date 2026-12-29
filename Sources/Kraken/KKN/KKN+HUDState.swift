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
import HdAkari
import HydraKit
import struct SwiftCrossUI.Binding
import protocol SwiftCrossUI.ObservableObject
import class SwiftCrossUI.Published
#if os(macOS)
  import AppKit
#endif

extension Kraken
{
  /// A hydra renderer plugin, as the render engine dropdown lists it.
  struct Renderer: Equatable, CustomStringConvertible
  {
    var id: String
    var name: String

    var description: String
    {
      name
    }
  }

  /// The render settings the HUD edits. The ones a scene can keep are authored on its render settings prim, and the
  /// engine's own settings keep the rest, along with the defaults the stage falls back to.
  @MainActor
  final class HUDState: ObservableObject
  {
    /// The settings the frame draws with: the engine's own, with what the stage authors laid over them.
    @Published private(set) var current: RenderSettings
    /// Whether the eyedropper is waiting for a click in the viewport.
    @Published var pickingFocus = false

    /// The world tab's state, which authors the settings on the stage and reads them back at each frame.
    weak var world: WorldState?

    private let engine: Akari.RenderEngine
    private let hydra: Hydra.RenderEngine
    let planet: PlanetPropertiesState

    /// What the stage authors at the current frame, as the world tab last read it.
    private var stageWorld = Akari.StageWorld()

    /// The newest settings during playback, left unpublished so that the panel isn't laid out again every frame.
    private var live: RenderSettings?

    /// The subdivision level hydra was last told about, so that a frame that leaves it alone doesn't touch hydra.
    private var complexitySubdivision: Int?

    /// The sun and its override are the world tab's to author, so the render tab leaves them to the engine. Generated
    /// frames are about this screen rather than the scene, and the engine's own settings reach a running game right away.
    private static let engineOnly: Set<String> = [
      "akari:frameGeneration",
      "akari:sun:override",
      "akari:sun:height",
      "akari:sun:angle",
      "akari:sun:azimuth",
      "akari:sun:moonHeight",
      "akari:sun:moonStrength",
      "akari:sun:moonTemperature",
      "akari:clouds:enable",
      "akari:clouds:coverage",
      "akari:clouds:altitude",
      "akari:clouds:size",
      "akari:clouds:density",
      "akari:clouds:softness",
      "akari:clouds:tear",
      "akari:clouds:drift",
      "akari:clouds:shadows",
      "akari:clouds:glow",
      "akari:clouds:detail",
    ]

    init(engine: Akari.RenderEngine,
         hydra: Hydra.RenderEngine)
    {
      self.engine = engine
      self.hydra = hydra
      planet = PlanetPropertiesState(hydra: hydra)
      current = engine.settings
      engine.labfx.onAuthoredSun =
      { [weak self] height, angle in
        DispatchQueue.main.async
        {
          self?.editEngine
          {
            $0.light.sunHeight = height
            $0.light.sunAngle = angle
            $0.light.overridesStageSun = false
            $0.light.overridesSunAngle = false
          }
        }
      }
    }

    /// The settings the controls show, which are the live ones while playback animates them.
    var shown: RenderSettings
    {
      live ?? current
    }

    /// Rereads the engine's settings after something other than the HUD changed them, like a scene adopting its color
    /// management.
    func refresh()
    {
      adopt(stageWorld, live: false)
    }

    /// Takes what the stage authors at the current frame. `live` is set during playback, so that the panel isn't laid
    /// out every frame.
    func adopt(_ world: Akari.StageWorld,
               live isLive: Bool)
    {
      stageWorld = world

      var settings = engine.settings
      world.apply(to: &settings)
      if isLive { live = settings }
      else
      {
        live = nil
        current = settings
      }

      updateComplexity(settings)
    }

    /// Changes the settings as they are now. What the stage can keep is authored there, keyed where it animates, and
    /// the engine's own copy of those settings stays as it was, so undoing the stage edit brings the old value back.
    func edit(_ change: (inout RenderSettings) -> Void)
    {
      let before = shown
      var after = before
      change(&after)

      let original = engine.settings
      var changed = original
      change(&changed)

      guard let world, world.layout != nil
      else
      {
        engine.settings = changed
        adopt(stageWorld, live: false)
        return
      }

      var authored: [(key: String, value: Akari.RenderEngine.HydraSetting.Value)] = []
      for setting in Akari.RenderEngine.HydraSetting.all where !Self.engineOnly.contains(setting.key)
      {
        let value = setting.get(after)
        if value != setting.get(before) { authored.append((setting.key, value)) }
      }

      // The settings go back in table order, so that a quality tier that resets the features lands before them.
      let keys = Set(authored.map(\.key))
      var restored = changed
      for setting in Akari.RenderEngine.HydraSetting.all
      {
        let wanted = keys.contains(setting.key) ? setting.get(original) : setting.get(changed)
        if setting.get(restored) != wanted { setting.set(&restored, wanted) }
      }

      engine.settings = restored
      if authored.isEmpty { adopt(stageWorld, live: false) }
      else { world.setSettings(authored) }
    }

    /// Changes only the engine's own settings, for what the stage itself reports, like the sun it authors.
    func editEngine(_ change: (inout RenderSettings) -> Void)
    {
      var settings = engine.settings
      change(&settings)
      engine.settings = settings
      adopt(stageWorld, live: false)
    }

    private func updateComplexity(_ settings: RenderSettings)
    {
      guard complexitySubdivision != settings.subdivision else { return }
      complexitySubdivision = settings.subdivision
      hydra.complexity = RenderSettings.complexity(subdivision: settings.subdivision)
    }

    /// returns a control binding to a setting, where scale converts the units
    func binding(_ keyPath: WritableKeyPath<RenderSettings, Float>,
                 scale: Double = 1) -> Binding<Double>
    {
      Binding(
        get: { Double(self.shown[keyPath: keyPath]) * scale },
        set: { value in self.edit { $0[keyPath: keyPath] = Float(value / scale) } }
      )
    }

    func binding(_ keyPath: WritableKeyPath<RenderSettings, Int>) -> Binding<Double>
    {
      Binding(
        get: { Double(self.shown[keyPath: keyPath]) },
        set: { value in self.edit { $0[keyPath: keyPath] = Int(value) } }
      )
    }

    func binding<Value>(_ keyPath: WritableKeyPath<RenderSettings, Value>) -> Binding<Value>
    {
      Binding(
        get: { self.shown[keyPath: keyPath] },
        set: { value in self.edit { $0[keyPath: keyPath] = value } }
      )
    }

    /// The quality tier Kraken opens with.
    nonisolated static let openingQuality = RenderQuality.high

    /// The engine's own default render settings for the current quality tier, which Reset to Default goes back to.
    var defaults: RenderSettings
    {
      RenderSettings(quality: shown.quality)
    }

    /// Returns the engine's default for a setting a slider edits, in the units the slider shows.
    func fallback(_ keyPath: KeyPath<RenderSettings, Float>,
                  scale: Double = 1) -> Double
    {
      Double(defaults[keyPath: keyPath]) * scale
    }

    /// Returns the engine's default for a setting a slider edits that is kept as a double.
    func fallback(_ keyPath: KeyPath<RenderSettings, Double>) -> Double
    {
      defaults[keyPath: keyPath]
    }

    /// Returns the engine's default for a whole number setting a slider edits.
    func fallback(_ keyPath: KeyPath<RenderSettings, Int>) -> Double
    {
      Double(defaults[keyPath: keyPath])
    }

    /// Returns the engine's default for a setting that is on or off.
    func fallback(_ keyPath: KeyPath<RenderSettings, Bool>) -> Bool
    {
      defaults[keyPath: keyPath]
    }

    /// Returns whether the engine turns a render feature on by default at the current quality tier.
    func fallback(for feature: RenderFeatures) -> Bool
    {
      defaults.features.contains(feature)
    }

    /// Returns a dropdown's binding. Clearing it leaves the setting as it is.
    func selection<Value>(_ keyPath: WritableKeyPath<RenderSettings, Value>) -> Binding<Value?>
    {
      Binding(
        get: { self.shown[keyPath: keyPath] },
        set: { value in
          guard let value else { return }
          self.edit { $0[keyPath: keyPath] = value }
        }
      )
    }

    /// Returns a binding that the HUD toggles write through for one feature.
    func binding(for feature: RenderFeatures) -> Binding<Bool>
    {
      Binding(
        get: { self.shown.features.contains(feature) },
        set: { on in
          self.edit
          {
            if on { $0.features.insert(feature) }
            else { $0.features.remove(feature) }
          }
        }
      )
    }

    /// Volume shadows only tune the fog.
    var volumeShadowsBinding: Binding<Bool>
    {
      Binding(
        get: { self.shown.volume.shadows },
        set: { on in
          self.edit
          {
            $0.volume.shadows = on
            if on { $0.features.insert(.volumetrics) }
          }
        }
      )
    }

    /// Snaps the feature toggles to a quality tier's default feature set.
    func applyPreset(_ quality: RenderQuality)
    {
      edit
      {
        $0.quality = quality
        $0.features = RenderSettings.features(for: quality)
      }
    }

    /// The quality dropdown. Picking a tier snaps the features to its defaults.
    var qualitySelection: Binding<RenderQuality?>
    {
      Binding(
        get: { self.shown.quality },
        set: { quality in
          guard let quality else { return }
          self.applyPreset(quality)
        }
      )
    }

    /// The hydra renderers this build registered, by the name each plugin gives itself.
    let renderers: [Renderer] = Pixar.UsdImagingGLEngine.GetRendererPlugins().map
    {
      Renderer(id: $0.string, name: String(Pixar.UsdImagingGLEngine.GetRendererDisplayName($0)))
    }

    /// Akari, as the render engine dropdown lists it.
    var defaultRenderer: Renderer
    {
      renderers.first { $0.id == Akari.rendererPluginId } ?? Renderer(id: Akari.rendererPluginId,
                                                                      name: "Akari")
    }

    /// The renderer the viewport draws with.
    @Published private(set) var renderer = Renderer(id: Akari.rendererPluginId, name: "Akari")

    /// The render engine dropdown. Picking one hands the viewport's hydra engine to that renderer.
    var rendererSelection: Binding<Renderer?>
    {
      Binding(
        get: { self.renderers.first { $0.id == self.renderer.id } ?? self.renderer },
        set: { picked in
          guard let picked, picked != self.renderer else { return }
          self.renderer = picked
          self.use(picked)
        }
      )
    }

    /// Opening a scene makes a new hydra engine that always starts on Akari, so the dropdown follows it there.
    func sceneReplaced()
    {
      guard renderer.id != Akari.rendererPluginId else { return }
      renderer = defaultRenderer
      let hydra = hydra
      hydra.performOnFrameQueue { hydra.drawsSelectionOutline = false }
    }

    /// Whether the viewport outlines the selection, which it doesn't while a game plays.
    var outlinesSelection = true
    {
      didSet
      {
        let hydra = hydra
        let drawn = drawsHydraOutline
        hydra.performOnFrameQueue { hydra.drawsSelectionOutline = drawn }
      }
    }

    /// Akari outlines the selection itself, and any other renderer gets hydra's outline.
    private var drawsHydraOutline: Bool
    {
      outlinesSelection && renderer.id != Akari.rendererPluginId
    }

    /// The new renderer starts from a fresh task controller, so presentation and the aovs the viewport reads are set
    /// again.
    private func use(_ renderer: Renderer)
    {
      let hydra = hydra
      nonisolated(unsafe) let akari = engine
      let id = renderer.id
      let drawsOutline = drawsHydraOutline
      hydra.performOnFrameQueue
      {
        let imaging = hydra.getEngine()
        let switched = withAkariRenderer(akari) { imaging.SetRendererPlugin(Tf.Token(id)) }
        guard switched else { return }

        // The viewport presents the color aov itself. Left to hydra, it would be handed to a GL context that doesn't
        // exist.
        imaging.setEnablePresentation(false)
        imaging.setRendererAovs([.color, .primId, .instanceId, .depth])
        imaging.setViewportRenderOutput(.color)
        imaging.setSelectionColor(hydra.selectionOutlineColor)

        // Every renderer lights the scene with its own usd lights, and no light is added at the camera.
        let lights = Pixar.GlfSimpleLightVector()
        var material = Pixar.GlfSimpleMaterial()
        material.SetAmbient(Pixar.GfVec4f(0.2, 0.2, 0.2, 1))
        material.SetSpecular(Pixar.GfVec4f(0.1, 0.1, 0.1, 1))
        material.SetShininess(32)
        imaging.setLightingState(lights: lights,
                                 material: material,
                                 sceneAmbient: Pixar.GfVec4f(0.01, 0.01, 0.01, 1))

        hydra.drawsSelectionOutline = drawsOutline
      }
    }

    /// The focus object's name, as the field shows it.
    var focusObjectName: String
    {
      shown.depthOfField.focusObject.split(separator: "/").last.map(String.init) ?? ""
    }

    /// Arms the eyedropper, so that the next click in the viewport picks the focus object.
    func pickFocusObject()
    {
      guard !pickingFocus
      else
      {
        endPicking()
        return
      }

      pickingFocus = true
      #if os(macOS)
        NSCursor.crosshair.push()
      #endif
      hydra.onPick =
      { [weak self] result in
        MainActor.assumeIsolated
        {
          guard let self else { return }
          self.endPicking()
          if let result
          {
            // An instance holds still in its instancer, so the point follows the instancer.
            let path = String((result.isInstance ? result.instancerPath : result.primPath).GetAsString())

            // A prim that hydra made up has no place on the stage, so its point stays where it was picked.
            var p = [
              result.worldPoint[0],
              result.worldPoint[1],
              result.worldPoint[2],
            ]
            _ = Pixar.HdAkariPrimTransformPoint(self.hydra.stage,
                                                std.string(path),
                                                self.hydra.currentTimeCode,
                                                true,
                                                &p)
            self.setFocusObject(path, at: SIMD3(p[0], p[1], p[2]))
          }
          else
          {
            self.focusOnAovPick(tries: 20)
          }
        }
      }
    }

    /// Akari answers a click from its prim id buffer a frame later, focusing on the prim's middle.
    private func focusOnAovPick(tries: Int)
    {
      guard let path = hydra.lastPickedPath.map({ String($0.GetAsString()) })
      else
      {
        guard tries > 0 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in self?.focusOnAovPick(tries: tries - 1) }
        return
      }

      var p = [0.0, 0.0, 0.0]
      _ = Pixar.HdAkariPrimLocalCenter(hydra.stage,
                                       std.string(path),
                                       hydra.currentTimeCode,
                                       &p)
      setFocusObject(path, at: SIMD3(p[0], p[1], p[2]))
    }

    private func setFocusObject(_ path: String,
                                at point: SIMD3<Double>)
    {
      edit
      {
        $0.depthOfField.focusObject = path
        $0.depthOfField.focusPoint = point
      }
    }

    func clearFocusObject()
    {
      edit { $0.depthOfField.focusObject = "" }
    }

    private func endPicking()
    {
      guard pickingFocus else { return }
      pickingFocus = false
      hydra.onPick = nil
      #if os(macOS)
        NSCursor.pop()
      #endif
    }

    /// The number of frame graph passes the engine currently runs.
    var activePassCount: Int
    {
      engine.activePasses.count
    }
  }
}
