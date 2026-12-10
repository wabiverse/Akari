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
import simd
import SwiftCrossUI
import protocol SwiftCrossUI.ObservableObject
import class SwiftCrossUI.Published

extension Kraken
{
  /// the object properties, for the active prim.
  @MainActor
  struct ObjectProperties: View
  {
    @State private var inspector: Inspector
    /// a new variant typed as set and variant joined by an equals sign
    @State private var newVariant = ""

    init(inspector: Inspector)
    {
      _inspector = State(wrappedValue: inspector)
    }

    /// the name field, renaming the prim when editing ends
    @ViewBuilder
    private var nameField: some View
    {
      #if os(macOS)
        NativeTextField(text: Binding(get: { inspector.name }, set: { _ in }),
                        width: Double(Properties.controlWidth),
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

    /// the prims variant sets with a field that adds one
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
                                      }))
        }

        Properties.check("Edit Inside Variant",
                         Binding(get: { inspector.layout?.editingVariant?.hasSuffix("{\(set.name)=\(set.selection)}") ?? false },
                                 set: { on in inspector.layout?.editVariant(set: set.name,
                                                                            variant: on ? set.selection : nil) }))
      }

      #if os(macOS)
        Properties.row("Add")
        {
          NativeTextField(text: $newVariant,
                          width: Double(Properties.controlWidth),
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
                        format: format)
          }
        }
      }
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
                       })
            }
          }

          PropertiesPanel("Visibility")
          {
            Properties.check("Show in Viewports & Renders", inspector.flag(.visible))
            Properties.check("Active", inspector.flag(.active))
          }

          PropertiesPanel("Variants", expanded: !inspector.variantSets.isEmpty)
          {
            variants
          }

          PropertiesPanel("Instancing", expanded: false)
          {
            Properties.check("Instanceable", inspector.flag(.instanceable))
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

  /// the object data properties, a camera's lens or a light's.
  @MainActor
  struct DataProperties: View
  {
    @State private var inspector: Inspector

    init(inspector: Inspector)
    {
      _inspector = State(wrappedValue: inspector)
    }

    /// a number row, keyable when `name` is set.
    private func field(_ label: String,
                       _ name: Tf.Token,
                       _ binding: Binding<Double>,
                       step: Double,
                       range: ClosedRange<Double> = -1e9 ... 1e9,
                       _ format: @escaping (Double) -> String) -> some View
    {
      KeyedRow(label, inspector.path.map { KeyTarget(path: $0, name: name.string) }, inspector: inspector)
      {
        NumberField(value: binding,
                    range: range,
                    step: step,
                    live: true,
                    key: inspector.path.map { KeyTarget(path: $0, name: name.string) },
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
          if inspector.isCamera { camera } else { light }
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
                   })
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
              range: 1e-6 ... 1e9) { String(format: "%.4g", $0) }
        field("End",
              .clippingRange,
              inspector.number(.clippingRange, 1, fallback: 1_000_000),
              step: 10,
              range: 1e-6 ... 1e12) { String(format: "%.4g", $0) }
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
          Checkbox(label: "Use",
                   isOn: inspector.toggle(UsdLux.LightAPI.names.inputs.enableColorTemperature,
                                          fallback: false))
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
          Checkbox(label: "Power by Size",
                   isOn: inspector.toggle(UsdLux.LightAPI.names.inputs.normalize, fallback: false))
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

      if !inspector.lightTexture.isEmpty
      {
        PropertiesPanel("Texture")
        {
          Properties.row("File") { Readout((inspector.lightTexture as NSString).lastPathComponent) }
          Properties.row("Color Space")
          {
            Dropdown(options: Inspector.colorSpaces.map(\.label),
                     selection: inspector.$lightTextureColorSpace.onChange
                     { label in
                       if let label { inspector.pickTextureColorSpace(label) }
                     })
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
            Checkbox(label: "Cast",
                     isOn: inspector.toggle(UsdLux.ShadowAPI.names.inputs.shadow.enable, fallback: true))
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
                       })
          }
        }
      }

      PropertiesPanel("Visibility")
      {
        Properties.row("Ray Visibility") { Checkbox(label: "Camera", isOn: inspector.lightCameraVisible) }
        Properties.row("") { Checkbox(label: "Through Glass", isOn: inspector.lightRefractionVisible) }
        if isPunctual
        {
          Properties.row("Bounce") { Checkbox(label: "Light Probes", isOn: inspector.akariLight(.probes)) }
          Properties.row("Shadows") { Checkbox(label: "Hero Quality", isOn: inspector.akariLight(.hero)) }
        }
      }
    }

    /// the lights that sit somewhere in the scene, the ones usdlux shaping, probes and hero shadows apply to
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
                               fallback: 360),
              step: 1,
              range: 1 ... 360) { String(format: "%.1f°", $0) }
        field("Blend",
              UsdLux.ShapingAPI.names.inputs.shaping.cone.softness,
              inspector.number(UsdLux.ShapingAPI.names.inputs.shaping.cone.softness),
              step: 0.01,
              range: 0 ... 1) { String(format: "%.3f", $0) }
        field("Focus",
              UsdLux.ShapingAPI.names.inputs.shaping.focus,
              inspector.number(UsdLux.ShapingAPI.names.inputs.shaping.focus),
              step: 0.1,
              range: 0 ... 1e3) { String(format: "%.2f", $0) }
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
                     })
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
