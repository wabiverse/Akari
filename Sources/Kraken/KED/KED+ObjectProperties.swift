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
import CxxStdlib
import Foundation
import HdAkari
import HydraKit
import SwiftCrossUI
import protocol SwiftCrossUI.ObservableObject
import class SwiftCrossUI.Published

extension Kraken
{
  /// The object properties for the active prim.
  @MainActor
  struct ObjectProperties: View
  {
    @State private var inspector: Inspector
    /// A new variant, typed as the set and the variant joined by an equals sign.
    @State private var newVariant = ""
    @Environment(\.controlWidth) private var ownControlWidth

    init(inspector: Inspector)
    {
      _inspector = State(wrappedValue: inspector)
    }

    /// The name field, which renames the prim when editing ends.
    @ViewBuilder
    private var nameField: some View
    {
      #if os(macOS)
        NativeTextField(text: Binding(get: { inspector.name }, set: { _ in }),
                        width: Double(ownControlWidth ?? Properties.controlWidth),
                        onCommit:
                        { name in
                          let trimmed = name.trimmingCharacters(in: .whitespaces)
                          guard let path = inspector.path, !trimmed.isEmpty, trimmed != inspector.name else { return }
                          inspector.layout?.rename(path, to: trimmed)
                        })
      #else
        Readout(inspector.name)
      #endif
    }

    /// The prim's variant sets, with a field that adds one.
    @ViewBuilder
    private var variants: some View
    {
      ForEach(Array(inspector.variantSets.indices), id: \.self)
      { i in
        let set = inspector.variantSets[i]
        Properties.row(set.name)
        {
          Dropdown(options: set.variants,
                   selection: Binding(get: { set.selection.isEmpty ? nil : set.selection },
                                      set: {
                                        if let v = $0
                                        {
                                          inspector.layout?.selectVariant(set: set.name,
                                                                          variant: v)
                                        }
                                      }),
                   // an empty pick takes the selection away, so the asset's own one shows again
                   reset: { inspector.layout?.selectVariant(set: set.name, variant: "") })
        }

        Properties.check("Edit Inside Variant",
                         Binding(get: { inspector.layout?.editingVariant?.hasSuffix("{\(set.name)=\(set.selection)}") ?? false },
                                 set: { on in inspector.layout?.editVariant(set: set.name,
                                                                            variant: on ? set.selection : nil) }),
                         fallback: false)
      }

      #if os(macOS)
        Properties.row("Add")
        {
          NativeTextField(text: $newVariant,
                          width: Double(ownControlWidth ?? Properties.controlWidth),
                          onCommit:
                          { text in
                            let parts = text.split(separator: "=",
                                                   maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
                            guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty else { return }
                            inspector.layout?.addVariant(set: parts[0], variant: parts[1])
                            newVariant = ""
                          })
        }
      #endif
    }

    private func vector(_ title: String,
                        _ keyPath: ReferenceWritableKeyPath<Inspector, SIMD3<Double>>,
                        step: Double,
                        _ format: @escaping (Double) -> String) -> some View
    {
      VStack(alignment: .leading, spacing: 2)
      {
        ForEach([0, 1, 2], id: \.self)
        { i in
          KeyedRow(i == 0 ? title : "",
                   inspector.path.map { KeyTarget(path: $0, name: KeyTarget.transform) },
                   inspector: inspector)
          {
            NumberField(value: inspector.transform(keyPath, i),
                        step: step,
                        label: [
                          "X",
                          "Y",
                          "Z",
                        ][i],
                        live: true,
                        key: inspector.path.map { KeyTarget(path: $0, name: KeyTarget.transform) },
                        help: help(title, axis: i),
                        fallback: title == "Scale" ? 1 : 0,
                        format: format)
          }
        }
      }
    }

    /// Returns the help for one axis of the location, rotation or scale. Its Swift line names that axis of the
    /// matching property on the prim, such as `scene["/Cube"]?.rotation.z`.
    private func help(_ title: String,
                      axis: Int) -> PropertyHelp?
    {
      guard let path = inspector.path else { return nil }

      let summaries = [
        "Location": "Where the prim sits relative to its parent, in meters",
        "Rotation": "How the prim is turned relative to its parent, in degrees",
        "Scale": "How large the prim is relative to its parent",
      ]
      let axisName = [
        "x",
        "y",
        "z",
      ][axis]
      return PropertyHelp(name: "\(title) \(axisName.uppercased())",
                          summary: summaries[title] ?? "",
                          swift: "scene[\"\(path)\"]?.\(title.lowercased()).\(axisName)",
                          dataPath: path)
    }

    var body: some View
    {
      PropertiesScroll
      {
        VStack(alignment: .leading, spacing: 4)
        {
          Properties.row("Name") { nameField }
          Properties.row("Path") { Readout(inspector.path ?? "") }
          Properties.row("Edits To") { Readout(inspector.route) }
          PropertiesPanel("Transform")
          {
            vector("Location", \.location, step: 0.1) { String(format: "%.4g", $0) }
            vector("Rotation", \.rotation, step: 1) { String(format: "%.4g°", $0) }
            Properties.row("Mode") { Readout("XYZ Euler") }
            vector("Scale", \.scale, step: 0.1) { String(format: "%.4g", $0) }
          }

          PropertiesPanel("Relations")
          {
            Properties.row("Type") { Readout(inspector.typeName.IsEmpty() ? "—" : inspector.typeName.string) }
            Properties.row("Kind") { Readout(inspector.kind.isEmpty ? "—" : inspector.kind) }
            Properties.row("Parent")
            {
              Readout(inspector.path.map { ($0 as NSString).deletingLastPathComponent } ?? "")
            }

            Properties.row("Purpose")
            {
              Dropdown(options: Inspector.purposes.map(\.string),
                       selection: inspector.$purpose.onChange
                       { p in
                         if let token = Inspector.purposes.first(where: { $0.string == p }) { inspector.token(.purpose, token) }
                       },
                       help: PropertyDocs.member(inspector.path,
                                                 "purpose",
                                                 name: "Purpose",
                                                 summary: "What the prim is for, which decides when it draws"),
                       fallback: Tf.Token.default_.string)
            }
          }

          PropertiesPanel("Visibility")
          {
            Properties.check("Show in Viewports & Renders",
                             inspector.flag(.visible),
                             help: PropertyDocs.member(inspector.path,
                                                       "visible",
                                                       name: "Visible",
                                                       summary: "Whether the prim shows in viewports and renders"),
                             mark: Properties.mark("visibility", inspector),
                             fallback: true)
            Properties.check("Active",
                             inspector.flag(.active),
                             help: PropertyDocs.member(inspector.path,
                                                       "active",
                                                       name: "Active",
                                                       summary: "Whether the prim and everything under it is on the stage"),
                             fallback: true)
          }

          PropertiesPanel("Variants", expanded: !inspector.variantSets.isEmpty)
          {
            variants
          }

          GameRolePanel(inspector: inspector)

          PropertiesPanel("Instancing", expanded: false)
          {
            Properties.check("Instanceable",
                             inspector.flag(.instanceable),
                             help: PropertyDocs.member(inspector.path,
                                                       "instanceable",
                                                       name: "Instanceable",
                                                       summary: "Whether copies of the prim share one instance"),
                             fallback: false)
          }

          PropertiesPanel("Custom Properties", expanded: false)
          {
            ForEach(Array(inspector.attributes.indices), id: \.self)
            { i in
              Properties.row(inspector.attributes[i].name.string) { Readout(inspector.attributes[i].value) }
            }
          }
        }
        .padding(6)
      }
    }
  }

  /// The object data properties, such as a camera's lens or a light's settings.
  @MainActor
  struct DataProperties: View
  {
    @State private var inspector: Inspector

    init(inspector: Inspector)
    {
      _inspector = State(wrappedValue: inspector)
    }

    /// A number row, which is keyable when `name` is set.
    private func field(_ label: String,
                       _ name: Tf.Token,
                       _ binding: Binding<Double>,
                       step: Double,
                       range: ClosedRange<Double> = -1e9 ... 1e9,
                       fallback: Double? = nil,
                       _ format: @escaping (Double) -> String) -> some View
    {
      KeyedRow(label, inspector.path.map { KeyTarget(path: $0, name: name.string) }, inspector: inspector)
      {
        NumberField(value: binding,
                    range: range,
                    step: step,
                    live: true,
                    key: inspector.path.map { KeyTarget(path: $0, name: name.string) },
                    fallback: fallback,
                    format: format)
      }
    }

    var body: some View
    {
      PropertiesScroll
      {
        VStack(alignment: .leading, spacing: 4)
        {
          Properties.row("Name") { Readout(inspector.name) }
          if inspector.isMesh
          {
            RemeshPanel(inspector: inspector)
            DecimatePanel(inspector: inspector)
          }
          else if inspector.isCamera
          {
            camera
          }
          else if inspector.title != nil
          {
            TitleProperties(inspector: inspector)
          }
          else if inspector.sound != nil
          {
            SoundProperties(inspector: inspector)
          }
          else
          {
            light
          }
        }
        .padding(6)
      }
    }

    @ViewBuilder
    private var camera: some View
    {
      PropertiesPanel("Lens")
      {
        Properties.row("Type")
        {
          Dropdown(options: Inspector.projections.map(\.label),
                   selection: inspector.$projection.onChange
                   { p in
                     if let token = Inspector.projections.first(where: { $0.label == p })?.token { inspector.token(.projection, token) }
                   },
                   help: PropertyDocs.member(inspector.path,
                                             "projection",
                                             name: "Projection",
                                             summary: "Whether the camera sees in perspective or orthographic",
                                             type: "Camera"),
                   fallback: Inspector.projections[0].label)
        }

        field("Focal Length",
              .focalLength,
              inspector.number(.focalLength, fallback: 50),
              step: 1,
              range: 1 ... 5000) { String(format: "%.1f mm", $0) }
        field("Shift X",
              .horizontalApertureOffset,
              inspector.number(.horizontalApertureOffset),
              step: 0.1) { String(format: "%.3f mm", $0) }
        field("Y",
              .verticalApertureOffset,
              inspector.number(.verticalApertureOffset),
              step: 0.1) { String(format: "%.3f mm", $0) }
        field("Clip Start",
              .clippingRange,
              inspector.number(.clippingRange, 0, fallback: 1),
              step: 0.1,
              range: 1e-6 ... 1e9,
              fallback: 1) { String(format: "%.4g", $0) }
        field("End",
              .clippingRange,
              inspector.number(.clippingRange, 1, fallback: 1_000_000),
              step: 10,
              range: 1e-6 ... 1e12,
              fallback: 1_000_000) { String(format: "%.4g", $0) }
      }

      PropertiesPanel("Camera")
      {
        Properties.row("Sensor Fit") { Readout("Horizontal") }
        field("Size",
              .horizontalAperture,
              inspector.number(.horizontalAperture, fallback: 20.955),
              step: 0.5,
              range: 0.01 ... 1000) { String(format: "%.2f mm", $0) }
        field("Height",
              .verticalAperture,
              inspector.number(.verticalAperture, fallback: 15.2908),
              step: 0.5,
              range: 0.01 ... 1000) { String(format: "%.2f mm", $0) }
      }

      PropertiesPanel("Depth of Field")
      {
        field("Focus Distance",
              .focusDistance,
              inspector.number(.focusDistance),
              step: 0.1,
              range: 0 ... 1e9) { String(format: "%.3g", $0) }
        field("F-Stop",
              .fStop,
              inspector.number(.fStop),
              step: 0.1,
              range: 0 ... 128) { $0 > 0 ? String(format: "%.1f", $0) : "Off" }
      }

      // the shutter opens and closes in frames around each frame, and a final render blurs what moves in between
      PropertiesPanel("Motion Blur")
      {
        field("Shutter Open",
              UsdGeom.Camera.names.shutter.open,
              inspector.number(UsdGeom.Camera.names.shutter.open),
              step: 0.05,
              range: -1 ... 1) { String(format: "%.2f fr", $0) }
        field("Close",
              UsdGeom.Camera.names.shutter.close,
              inspector.number(UsdGeom.Camera.names.shutter.close),
              step: 0.05,
              range: -1 ... 1) { String(format: "%.2f fr", $0) }
      }
    }

    @ViewBuilder
    private var light: some View
    {
      PropertiesPanel("Light")
      {
        Properties.row("Type")
        {
          Readout(inspector.typeName.string.replacingOccurrences(of: "Light",
                                                                 with: ""))
        }
        KeyedRow("Color",
                 inspector.path.map { KeyTarget(path: $0, name: UsdLux.LightAPI.names.inputs.color.string) },
                 inspector: inspector)
        {
          ColorField(color: inspector.lightColor,
                     key: inspector.path.map
                     {
                       KeyTarget(path: $0,
                                 name: UsdLux.LightAPI.names.inputs.color.string)
                     })
        }
        Properties.row("Temperature")
        {
          Properties.checkbox("Use",
                              inspector.toggle(UsdLux.LightAPI.names.inputs.enableColorTemperature,
                                               fallback: false),
                              help: PropertyDocs.help(inspector.path,
                                                      UsdLux.LightAPI.names.inputs.enableColorTemperature.string,
                                                      label: "Use Color Temperature"),
                              fallback: false)
        }
        field("Kelvin",
              UsdLux.LightAPI.names.inputs.colorTemperature,
              inspector.number(UsdLux.LightAPI.names.inputs.colorTemperature, fallback: 6500),
              step: 50,
              range: 1000 ... 40000) { String(format: "%.0f K", $0) }
        field("Intensity",
              UsdLux.LightAPI.names.inputs.intensity,
              inspector.number(UsdLux.LightAPI.names.inputs.intensity, fallback: 1),
              step: 1,
              range: 0 ... 1e9) { String(format: "%.4g", $0) }
        field("Exposure",
              UsdLux.LightAPI.names.inputs.exposure,
              inspector.number(UsdLux.LightAPI.names.inputs.exposure),
              step: 0.1,
              range: -32 ... 32) { String(format: "%+.2f EV", $0) }
        Properties.row("Normalize")
        {
          Properties.checkbox("Power by Size",
                              inspector.toggle(UsdLux.LightAPI.names.inputs.normalize, fallback: false),
                              help: PropertyDocs.help(inspector.path,
                                                      UsdLux.LightAPI.names.inputs.normalize.string,
                                                      label: "Normalize"),
                              fallback: false)
        }
        lightShape
      }

      PropertiesPanel("Contribution")
      {
        field("Diffuse",
              UsdLux.LightAPI.names.inputs.diffuse,
              inspector.number(UsdLux.LightAPI.names.inputs.diffuse, fallback: 1),
              step: 0.05,
              range: 0 ... 1e3) { String(format: "%.3f", $0) }
        field("Specular",
              UsdLux.LightAPI.names.inputs.specular,
              inspector.number(UsdLux.LightAPI.names.inputs.specular, fallback: 1),
              step: 0.05,
              range: 0 ... 1e3) { String(format: "%.3f", $0) }
      }

      if inspector.takesLightTexture
      {
        PropertiesPanel("Texture", expanded: !inspector.lightTexture.isEmpty)
        {
          Properties.row("File") { lightTextureFile }
          Properties.row("Color Space")
          {
            Dropdown(options: Inspector.colorSpaces.map(\.label),
                     selection: inspector.$lightTextureColorSpace.onChange
                     { label in
                       if let label { inspector.pickTextureColorSpace(label) }
                     },
                     fallback: Inspector.colorSpaces[0].label)
          }
        }
      }

      if isPunctual
      {
        lightShaping
      }

      if inspector.typeName.string != "DomeLight"
      {
        PropertiesPanel("Shadow")
        {
          Properties.row("Shadow")
          {
            Properties.checkbox("Cast",
                                inspector.toggle(UsdLux.ShadowAPI.names.inputs.shadow.enable, fallback: true),
                                help: PropertyDocs.help(inspector.path,
                                                        UsdLux.ShadowAPI.names.inputs.shadow.enable.string,
                                                        label: "Cast Shadows"),
                                fallback: true)
          }
          KeyedRow("Color",
                   inspector.path.map
                   {
                     KeyTarget(path: $0,
                               name: UsdLux.ShadowAPI.names.inputs.shadow.color.string)
                   },
                   inspector: inspector)
          {
            ColorField(color: inspector.color(UsdLux.ShadowAPI.names.inputs.shadow.color, fallback: .zero),
                       key: inspector.path.map
                       {
                         KeyTarget(path: $0,
                                   name: UsdLux.ShadowAPI.names.inputs.shadow.color.string)
                       },
                       fallback: .zero)
          }
        }
      }

      PropertiesPanel("Visibility")
      {
        Properties.row("Ray Visibility")
        {
          Properties.checkbox("Camera",
                              inspector.lightCameraVisible,
                              help: PropertyDocs.member(inspector.path,
                                                        "cameraVisible",
                                                        name: "Camera Visibility",
                                                        summary: "Whether the camera sees the light itself",
                                                        type: "Light"),
                              fallback: true)
        }
        Properties.row("")
        {
          Properties.checkbox("Through Glass",
                              inspector.lightRefractionVisible,
                              help: PropertyDocs.member(inspector.path,
                                                        "throughGlass",
                                                        name: "Through Glass",
                                                        summary: "Whether glass shows the light",
                                                        type: "Light"),
                              fallback: true)
        }
        if isPunctual
        {
          Properties.row("Bounce")
          {
            Properties.checkbox("Light Probes",
                                inspector.akariLight(.probes),
                                help: PropertyDocs.member(inspector.path,
                                                          "lightProbes",
                                                          name: "Light Probes",
                                                          summary: "Whether the light bounces into the light probes",
                                                          type: "Light"),
                                fallback: true)
          }
          Properties.row("Shadows")
          {
            Properties.checkbox("Hero Quality",
                                inspector.akariLight(.hero),
                                help: PropertyDocs.member(inspector.path,
                                                          "heroShadows",
                                                          name: "Hero Shadows",
                                                          summary: "Whether the light keeps full quality shadows",
                                                          type: "Light"),
                                fallback: false)
          }
        }
      }
    }

    private var lightTextureFile: some View
    {
      let file = (inspector.lightTexture as NSString).lastPathComponent
      let shown = Readout(file.isEmpty ? "None" : file)
      #if os(macOS)
        return TextureRow(file: file,
                          name: "Light Texture",
                          pick: { [inspector] in inspector.setLightTexture($0) }) { shown }
      #else
        return shown
      #endif
    }

    /// Whether this is a light that sits at a place in the scene. Those are the lights that usdlux shaping, probes and
    /// hero shadows apply to.
    private var isPunctual: Bool
    {
      inspector.typeName == .sphereLight
        || inspector.typeName == .diskLight
        || inspector.typeName == .rectLight
        || inspector.typeName == .cylinderLight
    }

    private var lightShaping: some View
    {
      PropertiesPanel("Spot Shape")
      {
        field("Spot Size",
              UsdLux.ShapingAPI.names.inputs.shaping.cone.angle,
              inspector.number(UsdLux.ShapingAPI.names.inputs.shaping.cone.angle,
                               scale: 2,
                               fallback: 180),
              step: 1,
              range: 1 ... 360,
              fallback: 360) { String(format: "%.1f°", $0) }
        field("Blend",
              UsdLux.ShapingAPI.names.inputs.shaping.cone.softness,
              inspector.number(UsdLux.ShapingAPI.names.inputs.shaping.cone.softness),
              step: 0.01,
              range: 0 ... 1,
              fallback: 0) { String(format: "%.3f", $0) }
        field("Focus",
              UsdLux.ShapingAPI.names.inputs.shaping.focus,
              inspector.number(UsdLux.ShapingAPI.names.inputs.shaping.focus),
              step: 0.1,
              range: 0 ... 1e3,
              fallback: 0) { String(format: "%.2f", $0) }
        KeyedRow("Focus Tint",
                 inspector.path.map
                 {
                   KeyTarget(path: $0,
                             name: UsdLux.ShapingAPI.names.inputs.shaping.focusTint.string)
                 },
                 inspector: inspector)
        {
          ColorField(color: inspector.color(UsdLux.ShapingAPI.names.inputs.shaping.focusTint,
                                            fallback: .zero),
                     key: inspector.path.map
                     {
                       KeyTarget(path: $0,
                                 name: UsdLux.ShapingAPI.names.inputs.shaping.focusTint.string)
                     },
                     fallback: .zero)
        }
      }
    }

    @ViewBuilder
    private var lightShape: some View
    {
      switch inspector.typeName
      {
        case .sphereLight,
             .diskLight:
          field("Radius",
                UsdLux.SphereLight.names.inputs.radius,
                inspector.number(UsdLux.SphereLight.names.inputs.radius, fallback: 0.5),
                step: 0.01,
                range: 0 ... 1e6) { String(format: "%.4g", $0) }
        case .rectLight:
          field("Size X",
                UsdLux.RectLight.names.inputs.width,
                inspector.number(UsdLux.RectLight.names.inputs.width, fallback: 1),
                step: 0.1,
                range: 0 ... 1e6) { String(format: "%.4g", $0) }
          field("Y",
                UsdLux.RectLight.names.inputs.height,
                inspector.number(UsdLux.RectLight.names.inputs.height, fallback: 1),
                step: 0.1,
                range: 0 ... 1e6) { String(format: "%.4g", $0) }
        case .distantLight:
          field("Angle",
                UsdLux.DistantLight.names.inputs.angle,
                inspector.number(UsdLux.DistantLight.names.inputs.angle, fallback: 0.53),
                step: 0.1,
                range: 0 ... 180) { String(format: "%.2f°", $0) }
        case .cylinderLight:
          field("Radius",
                UsdLux.SphereLight.names.inputs.radius,
                inspector.number(UsdLux.SphereLight.names.inputs.radius, fallback: 0.5),
                step: 0.01,
                range: 0 ... 1e6) { String(format: "%.4g", $0) }
          field("Length",
                UsdLux.CylinderLight.names.inputs.length,
                inspector.number(UsdLux.CylinderLight.names.inputs.length, fallback: 1),
                step: 0.1,
                range: 0 ... 1e6) { String(format: "%.4g", $0) }
        default:
          EmptyView()
      }
    }
  }
}
