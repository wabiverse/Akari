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
  /// a hydra renderer plugin as the render engine dropdown lists it
  struct Renderer: Equatable, CustomStringConvertible
  {
    var id: String
    var name: String

    var description: String
    {
      name
    }
  }

  /// the live render settings the hud edits, each edit written straight through to the engine.
  @MainActor
  final class HUDState: ObservableObject
  {
    /// the engine's settings as the HUD's last edit left them.
    @Published private(set) var current: RenderSettings
    /// the eyedropper is waiting for a click in the viewport.
    @Published var pickingFocus = false

    private let engine: Akari.RenderEngine
    private let hydra: Hydra.RenderEngine
    let planet: PlanetPropertiesState

    init(engine: Akari.RenderEngine, hydra: Hydra.RenderEngine)
    {
      self.engine = engine
      self.hydra = hydra
      planet = PlanetPropertiesState(hydra: hydra)
      current = engine.settings
      engine.labfx.onAuthoredSun = { [weak self] height, angle in
        DispatchQueue.main.async
        {
          self?.edit
          {
            $0.light.sunHeight = height
            $0.light.sunAngle = angle
            $0.light.overridesStageSun = false
            $0.light.overridesSunAngle = false
          }
        }
      }
    }

    /// rereads the engine's settings after something other than the hud changed them, like a scene adopting its color management
    func refresh()
    {
      current = engine.settings
    }

    /// changes the engine's settings as they are now, so edits made elsewhere stay.
    func edit(_ change: (inout RenderSettings) -> Void)
    {
      var settings = engine.settings
      change(&settings)
      engine.settings = settings
      current = settings
      hydra.complexity = RenderSettings.complexity(subdivision: settings.subdivision)
    }

    /// a control's binding to a setting, `scale` converting units and `marking` a flag the edit sets
    func binding(_ keyPath: WritableKeyPath<RenderSettings, Float>, scale: Double = 1,
                 marking flag: WritableKeyPath<RenderSettings, Bool>? = nil) -> Binding<Double>
    {
      Binding(
        get: { Double(self.current[keyPath: keyPath]) * scale },
        set: { value in
          self.edit
          {
            $0[keyPath: keyPath] = Float(value / scale)
            if let flag { $0[keyPath: flag] = true }
          }
        }
      )
    }

    func binding(_ keyPath: WritableKeyPath<RenderSettings, Int>) -> Binding<Double>
    {
      Binding(
        get: { Double(self.current[keyPath: keyPath]) },
        set: { value in self.edit { $0[keyPath: keyPath] = Int(value) } }
      )
    }

    func binding<Value>(_ keyPath: WritableKeyPath<RenderSettings, Value>) -> Binding<Value>
    {
      Binding(
        get: { self.current[keyPath: keyPath] },
        set: { value in self.edit { $0[keyPath: keyPath] = value } }
      )
    }

    /// a dropdown's binding, clearing it leaves the setting as it is.
    func selection<Value>(_ keyPath: WritableKeyPath<RenderSettings, Value>) -> Binding<Value?>
    {
      Binding(
        get: { self.current[keyPath: keyPath] },
        set: { value in
          guard let value else { return }
          self.edit { $0[keyPath: keyPath] = value }
        }
      )
    }

    /// a binding the hud toggles write through for one feature.
    func binding(for feature: RenderFeatures) -> Binding<Bool>
    {
      Binding(
        get: { self.current.features.contains(feature) },
        set: { on in
          self.edit
          {
            if on { $0.features.insert(feature) }
            else { $0.features.remove(feature) }
          }
        }
      )
    }

    /// volume shadows only tune the fog.
    var volumeShadowsBinding: Binding<Bool>
    {
      Binding(
        get: { self.current.volume.shadows },
        set: { on in
          self.edit
          {
            $0.volume.shadows = on
            if on { $0.features.insert(.volumetrics) }
          }
        }
      )
    }

    /// snap the feature toggles to a quality tier's default feature set.
    func applyPreset(_ quality: RenderQuality)
    {
      edit
      {
        $0.quality = quality
        $0.features = RenderSettings.features(for: quality)
      }
    }

    /// the quality dropdown, picking a tier snaps the features to its defaults.
    var qualitySelection: Binding<RenderQuality?>
    {
      Binding(
        get: { self.current.quality },
        set: { quality in
          guard let quality else { return }
          self.applyPreset(quality)
        }
      )
    }

    /// the hydra renderers this build registered, by the name each plugin gives itself
    let renderers: [Renderer] = Pixar.UsdImagingGLEngine.GetRendererPlugins().map
    {
      Renderer(id: $0.string, name: String(Pixar.UsdImagingGLEngine.GetRendererDisplayName($0)))
    }

    /// the renderer the viewport draws with
    @Published private(set) var renderer = Renderer(id: Akari.rendererPluginId, name: "Akari")

    /// the render engine dropdown, picking one hands the viewport's hydra engine to that renderer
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

    /// a scene open makes a new hydra engine that always starts on akari, so the dropdown follows it there
    func sceneReplaced()
    {
      guard renderer.id != Akari.rendererPluginId else { return }
      renderer = renderers.first { $0.id == Akari.rendererPluginId } ?? Renderer(id: Akari.rendererPluginId, name: "Akari")
      let hydra = hydra
      hydra.performOnFrameQueue { hydra.drawsSelectionOutline = false }
    }

    /// the new renderer starts from a fresh task controller, so presentation and the aovs the viewport reads are set again
    private func use(_ renderer: Renderer)
    {
      let hydra = hydra
      nonisolated(unsafe) let akari = engine
      let id = renderer.id
      hydra.performOnFrameQueue
      {
        let imaging = hydra.getEngine()
        let switched = withAkariRenderer(akari) { imaging.SetRendererPlugin(Tf.Token(id)) }
        guard switched else { return }

        // the viewport presents the color aov itself, left on hydra would hand it to a gl context there isn't
        imaging.setEnablePresentation(false)
        imaging.setRendererAovs([.color, .primId, .instanceId, .depth])
        imaging.setViewportRenderOutput(.color)
        imaging.setSelectionColor(hydra.selectionOutlineColor)

        // every renderer lights the scene with its own usd lights, no light is added at the camera
        let lights = Pixar.GlfSimpleLightVector()
        var material = Pixar.GlfSimpleMaterial()
        material.SetAmbient(Pixar.GfVec4f(0.2, 0.2, 0.2, 1))
        material.SetSpecular(Pixar.GfVec4f(0.1, 0.1, 0.1, 1))
        material.SetShininess(32)
        imaging.setLightingState(lights: lights, material: material, sceneAmbient: Pixar.GfVec4f(0.01, 0.01, 0.01, 1))

        // akari outlines the selection itself, any other renderer gets hydra's outline
        hydra.drawsSelectionOutline = id != Akari.rendererPluginId
      }
    }

    /// the focus object's name, as the field shows it.
    var focusObjectName: String
    {
      current.depthOfField.focusObject.split(separator: "/").last.map(String.init) ?? ""
    }

    /// arms the eyedropper, the next click in the viewport picks the focus object.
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
      hydra.onPick = { [weak self] result in
        MainActor.assumeIsolated
        {
          guard let self else { return }
          self.endPicking()
          if let result
          {
            // an instance holds still in its instancer, so the point follows the instancer.
            let path = String((result.isInstance ? result.instancerPath : result.primPath).GetAsString())

            // a prim hydra made up has no place on the stage, its point stays where it was picked.
            var p = [result.worldPoint[0], result.worldPoint[1], result.worldPoint[2]]
            _ = Pixar.HdAkariPrimTransformPoint(self.hydra.stage, std.string(path), self.hydra.currentTimeCode, true, &p)
            self.setFocusObject(path, at: SIMD3(p[0], p[1], p[2]))
          }
          else
          {
            self.focusOnAovPick(tries: 20)
          }
        }
      }
    }

    /// akari answers a click from its prim id buffer a frame later, focusing on the prim's middle.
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
      _ = Pixar.HdAkariPrimLocalCenter(hydra.stage, std.string(path), hydra.currentTimeCode, &p)
      setFocusObject(path, at: SIMD3(p[0], p[1], p[2]))
    }

    private func setFocusObject(_ path: String, at point: SIMD3<Double>)
    {
      edit
      {
        $0.depthOfField.focusObject = path
        $0.depthOfField.focusPoint = point
        $0.depthOfField.overridesCamera = true
      }
    }

    func clearFocusObject()
    {
      edit
      {
        $0.depthOfField.focusObject = ""
        $0.depthOfField.overridesCamera = true
      }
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

    /// how many frame graph passes the engine currently runs.
    var activePassCount: Int
    {
      engine.activePasses.count
    }
  }
}
