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
import SwiftCrossUI

extension Kraken
{
  /// The render settings, docked beside the viewport.
  @MainActor
  struct HUD: View
  {
    @State private var state: Kraken.HUDState
    @State private var job: Kraken.RenderJob
    /// The tab the user opened last, with how many asks for a tab had come before it.
    @State private var opened = (tab: Tab.render, count: 0)
    /// The width the sidebar gives the panel.
    private let panelWidth: Int
    @State private var inspector: Kraken.Inspector

    /// The properties tabs, from top to bottom.
    enum Tab: CaseIterable, Hashable
    {
      case render
      case output
      case scene
      case world
      case object
      case modifiers
      case nodes
      case cloth
      case groom
      case painting
      case data
      case animation
      case material

      var title: String
      {
        switch self
        {
          case .render: "Render"
          case .output: "Output"
          case .scene: "Scene"
          case .world: "World"
          case .object: "Object"
          case .modifiers: "Modifiers"
          case .nodes: "Nodes"
          case .cloth: "Cloth"
          case .groom: "Hair"
          case .painting: "Texture Paint"
          case .data: "Object Data"
          case .animation: "Animation"
          case .material: "Material"
        }
      }
    }

    /// `width` is the space the sidebar gives the panel. Controls stretch to fill it.
    init(state: Kraken.HUDState,
         job: Kraken.RenderJob,
         inspector: Kraken.Inspector,
         width: Int = Properties.width)
    {
      panelWidth = max(width, Properties.narrowest)
      Properties.panelWidth = panelWidth
      _state = State(wrappedValue: state)
      _job = State(wrappedValue: job)
      _inspector = State(wrappedValue: inspector)
    }

    /// A prim's tabs only show while a prim is active. The data tab shows for a camera, a light or a mesh, and the
    /// material tab shows for geometry. A material that is picked on its own shows only its material tab.
    private var tabs: [Tab]
    {
      Tab.allCases.filter
      { t in
        switch t
        {
          case .object: inspector.path != nil && !inspector.isMaterial
          case .modifiers: inspector.path != nil && inspector.isMesh
          case .nodes: inspector.path != nil && !inspector.isMaterial
          // it stays while a garment drapes, whatever is selected meanwhile
          case .cloth: inspector.layout?.cloth.running == true
          || inspector.path != nil && !inspector.isMaterial && (inspector.isMesh
            || inspector.character != nil)
          case .groom: inspector.layout?.tab == .grooming
          || inspector.layout?.groom.running == true
          || inspector.path != nil && inspector.growsHair
          case .painting: inspector.layout?.tab == .painting
          case .data: inspector.path != nil && (inspector.isCamera
              || inspector.isLight
              || inspector.title != nil
              || inspector.sound != nil
              || inspector.isMesh)
          // In the animation workspace it is there with nothing selected too, to pick or add a character.
          case .animation: inspector.layout?.tab == .animation || inspector.path != nil
          && inspector.character != nil
          && !inspector.isMaterial
          case .material: inspector.path != nil && (inspector.geometry || inspector.isMaterial)
          default: true
        }
      }
    }

    /// The newer of what the user opened and what the inspector was asked to open.
    private var tab: Tab
    {
      inspector.asked.count > opened.count ? inspector.asked.tab : opened.tab
    }

    private var shown: Tab
    {
      // When a material is picked in the outliner, the panel opens on the tab that edits it.
      if inspector.path != nil, inspector.isMaterial, !tabs.contains(tab) { return .material }

      return tabs.contains(tab) ? tab : [
        .modifiers,
        .data,
        .animation,
        .material,
      ].contains(tab)
        && tabs.contains(.object) ? .object : .render
    }

    var body: some View
    {
      Strip(fill: 1)
      {
        VStack(spacing: 2)
        {
          ForEach(tabs, id: \.self)
          { t in
            tabIcon(t, selected: shown == t)
              .frame(width: 24, height: 24)
              .background(RoundedRectangle(cornerRadius: 4).fill(shown == t ? Properties.tabActive : Properties.tabButton))
              .tip(t.title)
              .onTapGesture { opened = (t, inspector.asked.count) }
          }

          Spacer()
        }
        .padding(.vertical, 6)
        .frame(width: 30)
        .background(Properties.tabs)

        Strip(.vertical,
              alignment: .leading,
              fill: 1)
        {
          Strip(spacing: 6, fill: 2)
          {
            tabIcon(shown, selected: true)
            Label(title)
              .font(.system(size: 11))
              .foregroundColor(Properties.text)
            Spacer()
            Label("AKARI 灯り")
              .font(.system(size: 10, weight: .semibold))
              .foregroundColor(Properties.label)
          }
          .padding(.horizontal, 12)
          .padding(.vertical, 7)

          if shown == .output
          {
            OutputProperties(job: job)
          }
          else if shown == .scene
          {
            SceneProperties(job: job, layout: inspector.layout)
          }
          else if shown == .world, let world = inspector.layout?.world
          {
            WorldProperties(state: state, world: world)
          }
          else if shown == .object
          {
            ObjectProperties(inspector: inspector)
          }
          else if shown == .modifiers
          {
            ModifierProperties(inspector: inspector)
          }
          else if shown == .nodes, let layout = inspector.layout
          {
            NodeProperties(layout: layout, width: Double(panelWidth))
          }
          else if shown == .cloth, let cloth = inspector.layout?.cloth
          {
            ClothProperties(inspector: inspector,
                            cloth: cloth,
                            width: Double(panelWidth))
          }
          else if shown == .groom, let groom = inspector.layout?.groom
          {
            GroomProperties(inspector: inspector,
                            groom: groom,
                            width: Double(panelWidth))
          }
          else if shown == .painting, let layout = inspector.layout
          {
            PaintProperties(painting: layout.painting, images: layout.images)
          }
          else if shown == .data
          {
            DataProperties(inspector: inspector)
          }
          else if shown == .animation, let layout = inspector.layout
          {
            AnimationBrowser(layout: layout,
                             job: job,
                             width: Double(panelWidth))
          }
          else if shown == .material
          {
            MaterialProperties(inspector: inspector)
          }
          else
          {
            RenderProperties(state: state)
          }
        }
        // Every row sizes its controls from this panel.
        .propertyColumns(in: panelWidth)
        .frame(width: Double(panelWidth), alignment: .leading)
        .background(Properties.region)
      }
    }

    /// The header names the data tab after what it edits.
    private var title: String
    {
      guard shown == .data else { return shown.title }

      if inspector.isMesh { return "Mesh" }
      if inspector.isCamera { return "Camera" }
      if inspector.title != nil { return "Title" }
      if inspector.sound != nil { return "Sound" }
      return "Light"
    }

    @ViewBuilder
    private func tabIcon(_ t: Tab,
                         selected: Bool) -> some View
    {
      switch t
      {
        case .render: TabIcon(kind: .render,
                              background: selected ? Properties.tabActiveWhite : Properties.tabButtonWhite)
        case .output: TabIcon(kind: .output,
                              background: selected ? Properties.tabActiveWhite : Properties.tabButtonWhite)
        case .scene: TabIcon(kind: .scene,
                             background: selected ? Properties.tabActiveWhite : Properties.tabButtonWhite)
        case .world: TabIcon(kind: .world,
                             background: selected ? Properties.tabActiveWhite : Properties.tabButtonWhite)
        case .object: TabIcon(kind: .object,
                              background: selected ? Properties.tabActiveWhite : Properties.tabButtonWhite)
        case .modifiers: TabIcon(kind: .modifiers,
                                 background: selected ? Properties.tabActiveWhite : Properties.tabButtonWhite)
        case .nodes: TabIcon(kind: .nodes,
                             background: selected ? Properties.tabActiveWhite : Properties.tabButtonWhite)
        case .cloth: TabIcon(kind: .cloth,
                             background: selected ? Properties.tabActiveWhite : Properties.tabButtonWhite)
        case .groom: TabIcon(kind: .groom,
                             background: selected ? Properties.tabActiveWhite : Properties.tabButtonWhite)
        case .painting:
          SymbolIcon("paintbrush.pointed.fill",
                     size: 12,
                     white: 0.85)
        case .data where inspector.sound != nil:
          PrimIcon.sound.shape
            .stroke(IconColor.data, style: StrokeStyle(width: 1.1, cap: .round, join: .round))
            .frame(width: 14, height: 14)
        case .data: TabIcon(kind: inspector.isLight ? .light : inspector.isMesh ? .mesh : .camera,
                            background: selected ? Properties.tabActiveWhite : Properties.tabButtonWhite)
        case .animation: TabIcon(kind: .animation,
                                 background: selected ? Properties.tabActiveWhite : Properties.tabButtonWhite)
        case .material: TabIcon(kind: .material,
                                background: selected ? Properties.tabActiveWhite : Properties.tabButtonWhite)
      }
    }
  }

  /// The render tab. It is its own view so that the properties body stays small enough for the ios main thread stack.
  @MainActor
  struct RenderProperties: View
  {
    @State private var state: Kraken.HUDState

    init(state: Kraken.HUDState)
    {
      _state = State(wrappedValue: state)
    }

    var body: some View
    {
      PropertiesScroll
      {
        VStack(alignment: .leading, spacing: 4)
        {
          Properties.row("Render Engine")
          {
            Dropdown(options: state.renderers,
                     selection: state.rendererSelection,
                     fallback: state.defaultRenderer)
          }
          .padding(.top, 4)

          Properties.row("Quality")
          {
            Dropdown(options: RenderQuality.allCases,
                     selection: state.qualitySelection,
                     fallback: HUDState.openingQuality)
          }
          .padding(.vertical, 4)

          PropertiesPanel("Sampling")
          {
            PropertiesPanel("Viewport", nested: true)
            {
              Properties.slider("Samples",
                                state.binding(\.samples),
                                in: 1 ... 64,
                                step: 1,
                                fallback: state.fallback(\.samples)) { "\(Int($0))" }
              Properties.check("Temporal Reprojection",
                               state.binding(for: .temporalAA),
                               help: .renderFeature("Temporal Reprojection", "temporalAA", "Blend each frame with the ones before it, which smooths edges and noise while the view holds still"),
                               fallback: state.fallback(for: .temporalAA))
            }

            PropertiesPanel("Render", nested: true)
            {
              Properties.slider("Samples",
                                state.binding(\.renderSamples),
                                in: 1 ... 128,
                                step: 1,
                                keyed: "akari:renderSamples",
                                world: state.world,
                                fallback: state.fallback(\.renderSamples)) { "\(Int($0))" }
              Properties.check("Motion Blur",
                               state.binding(for: .motionBlur),
                               help: .renderFeature("Motion Blur", "motionBlur", "Spread the render samples across the camera shutter so whatever moves while it is open blurs"),
                               fallback: state.fallback(for: .motionBlur))
            }
          }

          PropertiesPanel("Simplify", expanded: false)
          {
            PropertiesPanel("Viewport", nested: true)
            {
              Properties.slider("Max Subdivision",
                                state.binding(\.subdivision),
                                in: 0 ... 6,
                                step: 1,
                                keyed: "akari:subdivision",
                                world: state.world,
                                fallback: state.fallback(\.subdivision)) { "\(Int($0))" }
            }

            PropertiesPanel("Render", nested: true)
            {
              Properties.slider("Max Subdivision",
                                state.binding(\.renderSubdivision),
                                in: 0 ... 6,
                                step: 1,
                                keyed: "akari:renderSubdivision",
                                world: state.world,
                                fallback: state.fallback(\.renderSubdivision)) { "\(Int($0))" }
            }
          }

          PropertiesPanel("Performance")
          {
            Properties.row("Upscaler")
            {
              Dropdown(options: Upscaler.allCases,
                       selection: state.selection(\.upscaler),
                       fallback: state.defaults.upscaler)
            }

            Properties.slider("Sharpening",
                              state.binding(\.sharpening),
                              in: 0 ... 1,
                              step: 0.01,
                              fallback: state.fallback(\.sharpening))
            {
              String(format: "%.2f", $0)
            }

            Properties.slider("Supersampling",
                              state.binding(\.supersampling),
                              in: 1 ... 2,
                              step: 0.01,
                              fallback: state.fallback(\.supersampling))
            {
              String(format: "%.2f×", RenderSettings.supersamplingStep(Float($0)))
            }

            if Akari.FrameDriver.canGenerateFrames
            {
              Properties.check("Frame Generation",
                               state.binding(\.generatesFrames),
                               help: PropertyHelp(name: "Frame Generation",
                                                  summary: "Draw a frame between every two real ones while a game or the timeline plays slowly. Motion looks smoother but reacts a little later, and fast motion can smear. Needs the MetalFX upscaler"),
                               fallback: state.fallback(\.generatesFrames))
            }

            Properties.check("Dynamic Resolution",
                             state.binding(for: .dynamicResolution),
                             help: .renderFeature("Dynamic Resolution", "dynamicResolution", "Lower the drawing resolution while frames run slow, and raise it again when they catch up"),
                             fallback: state.fallback(for: .dynamicResolution))
          }

          PropertiesPanel("Shadows",
                          toggle: state.binding(for: .shadowMaps),
                          fallback: state.fallback(for: .shadowMaps))
          {
            Properties.slider("Clipmap LOD Bias",
                              state.binding(\.light.shadow.levelLodBias),
                              in: -4 ... 4,
                              step: 1,
                              fallback: state.fallback(\.light.shadow.levelLodBias))
            {
              String(format: "%+.0f", $0)
            }

            Properties.slider("Max Distance",
                              state.binding(\.light.shadow.maxDistance),
                              in: 2 ... 200,
                              step: 1,
                              keyed: "akari:shadow:maxDistance",
                              world: state.world,
                              fallback: state.fallback(\.light.shadow.maxDistance))
            {
              String(format: "%.0f m", $0)
            }

            Properties.check("Stream Pages",
                             state.binding(\.streamsShadowPages),
                             help: PropertyHelp(name: "Stream Pages",
                                                summary: "Keep the shadow pages that point lights draw in a file, and stream them back in instead of drawing them again"),
                             fallback: state.fallback(\.streamsShadowPages))
          }

          PropertiesPanel("Raytracing",
                          expanded: false,
                          toggle: state.binding(for: .hardwareRayTracing),
                          fallback: state.fallback(for: .hardwareRayTracing))
          {
            Properties.check("Screen Space Reflections",
                             state.binding(for: .screenSpaceReflections),
                             help: .renderFeature("Screen Space Reflections", "reflections", "Reflect what is on screen in shiny surfaces"),
                             fallback: state.fallback(for: .screenSpaceReflections))
            Properties.slider("Max Roughness",
                              state.binding(\.reflection.maxRoughness),
                              in: 0 ... 1,
                              step: 0.01,
                              keyed: "akari:ssr:maxRoughness",
                              world: state.world,
                              fallback: state.fallback(\.reflection.maxRoughness))
            {
              String(format: "%.2f", $0)
            }

            Properties.check("Screen Space GI",
                             state.binding(for: .screenSpaceGI),
                             help: .renderFeature("Screen Space GI", "globalIllumination", "Bounce light between surfaces that are on screen"),
                             fallback: state.fallback(for: .screenSpaceGI))
          }

          PropertiesPanel("Bloom",
                          expanded: false,
                          toggle: state.binding(for: .bloom),
                          fallback: state.fallback(for: .bloom))
          {
            Properties.slider("Threshold",
                              state.binding(\.bloom.threshold),
                              in: 0 ... 10,
                              step: 0.01,
                              keyed: "akari:bloom:threshold",
                              world: state.world,
                              fallback: state.fallback(\.bloom.threshold)) { String(format: "%.2f", $0) }
            Properties.slider("Smoothness",
                              state.binding(\.bloom.smoothness),
                              in: 0 ... 1,
                              step: 0.01,
                              keyed: "akari:bloom:smoothness",
                              world: state.world,
                              fallback: state.fallback(\.bloom.smoothness)) { String(format: "%.2f", $0) }
            Properties.slider("Maximum",
                              state.binding(\.bloom.maximum),
                              in: 0 ... 100,
                              step: 0.1,
                              keyed: "akari:bloom:maximum",
                              world: state.world,
                              fallback: state.fallback(\.bloom.maximum))
            {
              $0 > 0 ? String(format: "%.1f", $0) : "None"
            }

            Properties.slider("Strength",
                              state.binding(\.bloom.strength),
                              in: 0 ... 4,
                              step: 0.01,
                              keyed: "akari:bloom:strength",
                              world: state.world,
                              fallback: state.fallback(\.bloom.strength)) { String(format: "%.2f", $0) }
            Properties.slider("Saturation",
                              state.binding(\.bloom.saturation),
                              in: 0 ... 2,
                              step: 0.01,
                              keyed: "akari:bloom:saturation",
                              world: state.world,
                              fallback: state.fallback(\.bloom.saturation)) { String(format: "%.2f", $0) }
            Properties.row("Tint")
            {
              ColorField(color: state.binding(\.bloom.tint),
                         fallback: state.defaults.bloom.tint)
            }

            Properties.slider("Streaks",
                              state.binding(\.bloom.streaks),
                              in: 0 ... 1,
                              step: 0.01,
                              keyed: "akari:bloom:streaks",
                              world: state.world,
                              fallback: state.fallback(\.bloom.streaks)) { String(format: "%.2f", $0) }
            Properties.slider("Ghosts",
                              state.binding(\.bloom.ghosts),
                              in: 0 ... 1,
                              step: 0.01,
                              keyed: "akari:bloom:ghosts",
                              world: state.world,
                              fallback: state.fallback(\.bloom.ghosts)) { String(format: "%.2f", $0) }
          }

          PropertiesPanel("Vignette",
                          expanded: false)
          {
            Properties.slider("Strength",
                              state.binding(\.vignette.strength),
                              in: 0 ... 1,
                              step: 0.01,
                              keyed: "akari:vignette:strength",
                              world: state.world,
                              fallback: state.fallback(\.vignette.strength)) { String(format: "%.2f", $0) }
            Properties.slider("Softness",
                              state.binding(\.vignette.softness),
                              in: 0.01 ... 1,
                              step: 0.01,
                              keyed: "akari:vignette:softness",
                              world: state.world,
                              fallback: state.fallback(\.vignette.softness)) { String(format: "%.2f", $0) }
          }

          PropertiesPanel("Depth of Field",
                          expanded: false,
                          toggle: state.binding(for: .depthOfField),
                          fallback: state.fallback(for: .depthOfField))
          {
            Properties.row("Focus Object")
            {
              ObjectField(name: state.focusObjectName,
                          picking: state.pickingFocus,
                          pick: { state.pickFocusObject() },
                          clear: { state.clearFocusObject() })
            }

            // the camera properties hold the focus distance and f stop
            Properties.slider("Max Size",
                              state.binding(\.depthOfField.maxSize),
                              in: 4 ... 48,
                              step: 1,
                              keyed: "akari:dof:maxSize",
                              world: state.world,
                              fallback: state.fallback(\.depthOfField.maxSize))
            {
              String(format: "%.0f px",
                     $0)
            }
          }

          PropertiesPanel("Color Management")
          {
            Properties.row("View")
            {
              Dropdown(options: Akari.Color.ViewTransform.allCases,
                       selection: state.selection(\.color.viewTransform),
                       fallback: state.defaults.color.viewTransform)
            }

            // A look grades agx alone. The other views ignore it.
            if state.shown.color.viewTransform == .agx
            {
              Properties.row("Look")
              {
                Dropdown(options: Akari.Color.Look.allCases,
                         selection: state.selection(\.color.look),
                         fallback: state.defaults.color.look)
              }
            }

            Properties.slider("Exposure",
                              state.binding(\.color.exposure),
                              in: -4 ... 4,
                              step: 0.1,
                              keyed: "akari:exposure",
                              world: state.world,
                              fallback: state.fallback(\.color.exposure))
            {
              String(format: "%+.1f EV", $0)
            }

            Properties.slider("Gamma",
                              state.binding(\.color.gamma),
                              in: 0.4 ... 2.5,
                              step: 0.01,
                              keyed: "akari:gamma",
                              world: state.world,
                              fallback: state.fallback(\.color.gamma))
            {
              String(format: "%.2f", $0)
            }

            PropertiesPanel("Auto Exposure",
                            expanded: false,
                            toggle: state.binding(\.autoExposure.enabled),
                            fallback: state.fallback(\.autoExposure.enabled),
                            nested: true)
            {
              Properties.slider("Strength",
                                state.binding(\.autoExposure.strength),
                                in: 0 ... 1,
                                step: 0.01,
                                keyed: "akari:autoExposure:strength",
                                world: state.world,
                                fallback: state.fallback(\.autoExposure.strength))
              {
                String(format: "%.2f",
                       $0)
              }
              Properties.slider("Speed",
                                state.binding(\.autoExposure.speed),
                                in: 0.1 ... 10,
                                step: 0.1,
                                keyed: "akari:autoExposure:speed",
                                world: state.world,
                                fallback: state.fallback(\.autoExposure.speed)) { String(format: "%.1f", $0) }
              Properties.slider("Minimum",
                                state.binding(\.autoExposure.minimum),
                                in: -10 ... 0,
                                step: 0.1,
                                keyed: "akari:autoExposure:minimum",
                                world: state.world,
                                fallback: state.fallback(\.autoExposure.minimum))
              {
                String(format: "%+.1f EV",
                       $0)
              }
              Properties.slider("Maximum",
                                state.binding(\.autoExposure.maximum),
                                in: 0 ... 10,
                                step: 0.1,
                                keyed: "akari:autoExposure:maximum",
                                world: state.world,
                                fallback: state.fallback(\.autoExposure.maximum))
              {
                String(format: "%+.1f EV",
                       $0)
              }
            }
          }

          Text("\(state.activePassCount) frame graph passes, edits rebuild live")
            .font(.system(size: 10))
            .foregroundColor(Color(srgbWhite: 0.5))
            .padding(.top, 4)
            .padding(.leading, 6)
        }
        .padding(6)
      }
    }
  }

  /// The world tab, which holds the sky, surface lighting, volume and planet.
  @MainActor
  struct WorldProperties: View
  {
    @State private var state: Kraken.HUDState
    @State private var world: Kraken.WorldState

    init(state: Kraken.HUDState,
         world: Kraken.WorldState)
    {
      _state = State(wrappedValue: state)
      _world = State(wrappedValue: world)
    }

    var body: some View
    {
      PropertiesScroll
      {
        VStack(alignment: .leading, spacing: 4)
        {
          PropertiesPanel("Sky",
                          toggle: state.binding(\.light.showsSky),
                          fallback: state.fallback(\.light.showsSky))
          {
            Properties.slider(world,
                              .sunHeight,
                              in: -1 ... 1,
                              step: 0.01) { String(format: "%.2f", $0) }
            Properties.slider(world,
                              .sunAngle,
                              in: 0 ... 20,
                              step: 0.1) { String(format: "%.1f°", $0) }
            Properties.slider(world,
                              .sunAzimuth,
                              in: -180 ... 180,
                              step: 1) { String(format: "%.0f°", $0) }
            Properties.slider(world,
                              .moonHeight,
                              in: 0 ... 85,
                              step: 1) { String(format: "%.0f°", $0) }
            Properties.slider(world,
                              .moonStrength,
                              in: 0 ... 150,
                              step: 0.1) { String(format: "%.1f", $0) }
            Properties.slider(world,
                              .moonTemperature,
                              in: 1000 ... 10000,
                              step: 100) { String(format: "%.0f K", $0) }
            Properties.row("Sky Color")
            {
              ColorField(color: state.binding(\.light.skyColor),
                         fallback: state.defaults.light.skyColor)
            }

            Properties.slider("Sky Light",
                              state.binding(\.light.skyLight),
                              in: 0 ... 2,
                              step: 0.01,
                              keyed: "akari:sky:light",
                              world: state.world,
                              fallback: state.fallback(\.light.skyLight)) { String(format: "%.2f", $0) }
          }

          // a layer of cloud over the sky, which its sun or moon lights through
          PropertiesPanel("Clouds",
                          toggle: world.cloudsBinding,
                          fallback: state.fallback(\.light.clouds.enabled))
          {
            Properties.slider(world,
                              .cloudCoverage,
                              in: 0 ... 1,
                              step: 0.01) { String(format: "%.2f", $0) }
            Properties.slider(world,
                              .cloudAltitude,
                              in: 0.1 ... 12,
                              step: 0.1) { String(format: "%.1f km", $0) }
            Properties.slider(world,
                              .cloudSize,
                              in: 0.1 ... 20,
                              step: 0.1) { String(format: "%.1f km", $0) }
            Properties.slider(world,
                              .cloudDensity,
                              in: 0 ... 4,
                              step: 0.01) { String(format: "%.2f", $0) }
            Properties.slider(world,
                              .cloudSoftness,
                              in: 0 ... 1,
                              step: 0.01) { String(format: "%.2f", $0) }
            Properties.slider(world,
                              .cloudTear,
                              in: 0 ... 2,
                              step: 0.01) { String(format: "%.2f", $0) }
            Properties.slider(world,
                              .cloudDrift,
                              in: -100 ... 100,
                              step: 0.1) { String(format: "%.1f km", $0) }
            Properties.slider(world,
                              .cloudShadows,
                              in: 0 ... 1,
                              step: 0.01) { String(format: "%.2f", $0) }
            Properties.slider(world,
                              .cloudGlow,
                              in: 0 ... 20,
                              step: 0.1) { String(format: "%.1f", $0) }
            Properties.slider(world,
                              .cloudDetail,
                              in: 0 ... 1,
                              step: 0.01) { String(format: "%.2f", $0) }
          }

          // strikes that light the clouds and throw their own shadows
          PropertiesPanel("Lightning",
                          toggle: state.binding(\.light.lightning.enabled),
                          fallback: state.fallback(\.light.lightning.enabled))
          {
            Properties.slider("Rate",
                              state.binding(\.light.lightning.rate),
                              in: 0 ... 50,
                              step: 1,
                              keyed: "akari:lightning:rate",
                              world: state.world,
                              fallback: state.fallback(\.light.lightning.rate))
            {
              String(format: "%.0f/min",
                     $0)
            }
            Properties.slider("Strength",
                              state.binding(\.light.lightning.strength),
                              in: 0 ... 20,
                              step: 0.1,
                              keyed: "akari:lightning:strength",
                              world: state.world,
                              fallback: state.fallback(\.light.lightning.strength))
            {
              String(format: "%.1f",
                     $0)
            }
            Properties.slider("Azimuth",
                              state.binding(\.light.lightning.azimuth, scale: 180 / .pi),
                              in: -180 ... 180,
                              step: 1,
                              keyed: "akari:lightning:azimuth",
                              world: state.world,
                              fallback: state.fallback(\.light.lightning.azimuth,
                                                       scale: 180 / .pi))
            {
              String(format: "%.0f°",
                     $0)
            }
            Properties.slider("Spread",
                              state.binding(\.light.lightning.spread, scale: 180 / .pi),
                              in: 0 ... 180,
                              step: 1,
                              keyed: "akari:lightning:spread",
                              world: state.world,
                              fallback: state.fallback(\.light.lightning.spread,
                                                       scale: 180 / .pi))
            {
              String(format: "%.0f°",
                     $0)
            }
          }

          PropertiesPanel("Surface")
          {
            Properties.check("Image Based Lighting",
                             state.binding(for: .imageBasedLighting),
                             help: .renderFeature("Image Based Lighting", "imageBasedLighting", "Light surfaces from the sky and the environment map"),
                             fallback: state.fallback(for: .imageBasedLighting))
            Properties.check("Light Probes",
                             state.binding(for: .lightProbes),
                             help: .renderFeature("Light Probes", "lightProbes", "Light surfaces from the light probes placed in the scene"),
                             fallback: state.fallback(for: .lightProbes))
          }

          PropertiesPanel("Volume",
                          toggle: world.fogBinding,
                          fallback: state.fallback(for: .volumetrics))
          {
            Properties.slider(world,
                              .density,
                              in: 0 ... 0.2,
                              step: 0.001) { String(format: "%.3f", $0) }
            Properties.slider(world,
                              .anisotropy,
                              in: -0.9 ... 0.9,
                              step: 0.01) { String(format: "%+.2f", $0) }
            Properties.slider(world,
                              .maxDistance,
                              in: 5 ... 500,
                              step: 1) { String(format: "%.0f m", $0) }
            Properties.slider("Haze Start",
                              state.binding(\.volume.hazeStart),
                              in: 0 ... 500,
                              step: 1,
                              keyed: "akari:volume:hazeStart",
                              world: state.world,
                              fallback: state.fallback(\.volume.hazeStart)) { String(format: "%.0f m", $0) }

            Properties.check("Shadows",
                             state.volumeShadowsBinding,
                             help: PropertyHelp(name: "Volume Shadows",
                                                summary: "Let lights cast shadows through the fog"),
                             fallback: state.fallback(\.volume.shadows))
          }

          PlanetProperties(state: state.planet, renderSettings: state)
        }
        .padding(6)
      }
    }
  }

  /// The viewport's corner readout, drawn as overlay text.
  @MainActor
  struct ViewportOverlay: View
  {
    let driver: any Akari.HydraFrameDriver

    var body: some View
    {
      VStack(alignment: .leading, spacing: 0)
      {
        FPSCounter(driver: driver)
      }
      .padding(.vertical, 16)
      .padding(.trailing, 16)
      .padding(.leading, 48)
    }
  }
}

extension Kraken.PropertyHelp
{
  /// Returns the help for a render feature's checkbox. Its Swift line turns the feature on from a script, through the
  /// feature of the same name in the scripting module.
  static func renderFeature(_ name: String,
                            _ feature: String,
                            _ summary: String) -> Kraken.PropertyHelp
  {
    Kraken.PropertyHelp(name: name,
                        summary: summary,
                        swift: "scene.feature(.\(feature), true)")
  }
}
