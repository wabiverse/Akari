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

import Foundation
import SwiftCrossUI
#if os(macOS)
  import AppKit
#endif

extension Kraken
{
  /// What a property's tooltip says about it: its name, what it does, and where a script and the stage can find it.
  struct PropertyHelp: Equatable
  {
    var name: String
    var summary = ""
    /// The typed Swift that reads and writes the property from a script.
    var swift = ""
    /// The usd attribute the property edits, as a path on the stage.
    var dataPath = ""
    /// Whether the control only draws an icon, so its name is worth showing by itself.
    var isIcon = false

    init(name: String,
         summary: String = "",
         swift: String = "",
         dataPath: String = "")
    {
      self.name = name
      self.summary = summary
      self.swift = swift
      self.dataPath = dataPath
    }

    /// The help of a control that has only its row's label to go by.
    init(row label: String)
    {
      self.init(name: label.isEmpty ? "Property" : label)
    }
  }

  /// The property under the pointer. Its control gives this to the right-click menu while the pointer is over it.
  struct PropertyFocus
  {
    /// The control that set the focus, so that a control only clears its own focus when the pointer leaves it.
    let owner: ObjectIdentifier
    /// The usd attribute or transform the property edits. It is nil for a setting that isn't on the stage.
    var key: KeyTarget?
    var help: PropertyHelp?
    /// Copies the value as text, and pastes a value from text. Pasting returns false when the text isn't a valid value.
    var copy: @MainActor () -> String
    var paste: @MainActor (String) -> Bool
    /// Sets a setting that isn't on the stage back to its default. It is nil when the setting has no default.
    var reset: (@MainActor () -> Void)?

    /// The name shown at the top of the menu.
    @MainActor
    var title: String
    {
      help?.name ?? key.map { PropertyDocs.help(for: $0).name } ?? "Property"
    }
  }

  /// The descriptions of usd attributes by their paths. The inspector reads them from the attributes' schemas on the
  /// frame queue.
  @MainActor
  enum PropertyDocs
  {
    static var summaries: [String: String] = [:]

    /// The property under the pointer, which its control sets while the pointer is over it.
    static var hovered: PropertyFocus?

    /// Returns the help for a stage property that a control edits.
    static func help(for key: KeyTarget) -> PropertyHelp
    {
      if key.isTransform
      {
        return PropertyHelp(name: "Transform",
                            summary: "Where the prim sits, how it turns and how large it is, relative to its parent",
                            swift: "scene[\"\(key.path)\"]?.location",
                            dataPath: key.path)
      }

      return PropertyHelp(name: label(key.name),
                          summary: summaries[key.id] ?? "",
                          swift: swift(for: key),
                          dataPath: key.id)
    }

    /// Returns the help for a setting the object tabs show that is a member of a kraken type rather than an attribute,
    /// such as a prim's visibility. A nil type reads it straight off the prim.
    static func member(_ path: String?,
                       _ member: String,
                       name: String,
                       summary: String,
                       type: String? = nil) -> PropertyHelp
    {
      guard let path else { return PropertyHelp(name: name, summary: summary) }

      let prim = type.map { "scene[\"\(path)\", as: \($0).self]" } ?? "scene[\"\(path)\"]"
      return PropertyHelp(name: name,
                          summary: summary,
                          swift: "\(prim)?.\(member)",
                          dataPath: path)
    }

    /// Returns the help for an attribute of the prim at `path`, or a plain name when no prim is shown.
    static func help(_ path: String?,
                     _ name: String,
                     label: String) -> PropertyHelp
    {
      path.map { help(for: KeyTarget(path: $0, name: name)) } ?? PropertyHelp(name: label)
    }

    /// What the inspector found each path to be, which decides the kraken type its properties are read through.
    enum Subject
    {
      case prim
      case camera
      case light
      case pxrSurface(material: String)
      case previewSurface(material: String)
    }

    static var subjects: [String: Subject] = [:]

    /// The kraken api member each attribute is read and written through, for each kind of prim.
    static let cameraMembers: [String: String] = [
      "projection": "projection",
      "focalLength": "focalLength",
      "horizontalApertureOffset": "shiftX",
      "verticalApertureOffset": "shiftY",
      "clippingRange": "clipRange",
      "horizontalAperture": "sensorWidth",
      "verticalAperture": "sensorHeight",
      "focusDistance": "focusDistance",
      "fStop": "fStop",
      "shutter:open": "shutterOpen",
      "shutter:close": "shutterClose",
    ]

    static let lightMembers: [String: String] = [
      "inputs:intensity": "intensity",
      "inputs:exposure": "exposure",
      "inputs:color": "color",
      "inputs:enableColorTemperature": "usesColorTemperature",
      "inputs:colorTemperature": "colorTemperature",
      "inputs:normalize": "normalize",
      "inputs:diffuse": "diffuse",
      "inputs:specular": "specular",
      "inputs:angle": "angle",
      "inputs:radius": "radius",
      "inputs:width": "width",
      "inputs:height": "height",
      "inputs:length": "length",
      "inputs:shadow:enable": "castsShadows",
      "inputs:shadow:color": "shadowColor",
      "inputs:shaping:cone:angle": "coneAngle",
      "inputs:shaping:cone:softness": "coneSoftness",
      "inputs:shaping:focus": "focus",
      "inputs:shaping:focusTint": "focusTint",
    ]

    /// The pxr surface inputs whose member reads differently from the input, the rest keep the input's own name.
    static let pxrSurfaceRenames: [String: String] = [
      "specularFresnelMode": "specularFresnel",
      "roughSpecularFresnelMode": "roughSpecularFresnel",
      "clearcoatFresnelMode": "clearcoatFresnel",
      "specularExtinctionCoeff": "specularExtinction",
      "roughSpecularExtinctionCoeff": "roughSpecularExtinction",
      "clearcoatExtinctionCoeff": "clearcoatExtinction",
      "iridescenceFaceGain": "iridescenceGain",
    ]

    /// The pxr surface inputs the kraken api has members for, which are the ones akari shades.
    static let pxrSurfaceInputs: Set<String> = Set(Kraken.PxrSurfaceLayout.lobes.flatMap { $0.artistic + $0.physical + $0.inputs + ($0.fresnel.map { [$0] } ?? []) })
      .subtracting(["bumpNormal"])

    static let previewSurfaceMembers: [String: String] = [
      "diffuseColor": "diffuseColor",
      "emissiveColor": "emissiveColor",
      "useSpecularWorkflow": "usesSpecularWorkflow",
      "specularColor": "specularColor",
      "metallic": "metallic",
      "roughness": "roughness",
      "clearcoat": "clearcoat",
      "clearcoatRoughness": "clearcoatRoughness",
      "opacity": "opacity",
      "opacityThreshold": "opacityThreshold",
      "ior": "ior",
      "displacement": "displacement",
      "occlusion": "occlusion",
    ]

    /// The typed kraken swift that reads and writes a stage property, through the member of the prim's kraken type.
    /// Only a property no kraken type has a member for, like a custom attribute, is read by its name.
    static func swift(for key: KeyTarget) -> String
    {
      if let value = WorldState.scriptValues[key.name] { return "scene.world[.\(value)]" }

      let input = key.name.hasPrefix("inputs:") ? String(key.name.dropFirst("inputs:".count)) : key.name
      switch subjects[key.path]
      {
        case .camera:
          if let member = cameraMembers[key.name] { return "scene[\"\(key.path)\", as: Camera.self]?.\(member)" }
        case .light:
          if let member = lightMembers[key.name] { return "scene[\"\(key.path)\", as: Light.self]?.\(member)" }
        case let .pxrSurface(material):
          if pxrSurfaceInputs.contains(input)
          {
            let member = pxrSurfaceRenames[input] ?? input
            return "scene[\"\(material)\", as: Material.self]?.pxrSurface?.\(member)"
          }
        case let .previewSurface(material):
          if let member = previewSurfaceMembers[input]
          {
            return "scene[\"\(material)\", as: Material.self]?.previewSurface?.\(member)"
          }
        case .prim,
             nil:
          break
      }
      return "scene[\"\(key.path)\"]?[\"\(key.name)\"]"
    }

    /// Returns an attribute's name as words. It takes the last part of the namespaced name and splits it where the case
    /// changes.
    static func label(_ name: String) -> String
    {
      let last = name.split(separator: ":").last.map(String.init) ?? name
      var words = ""
      for character in last
      {
        if character.isUppercase, !words.isEmpty, words.last?.isUppercase == false { words.append(" ") }
        words.append(words.isEmpty ? Character(character.uppercased()) : character)
      }
      return words
    }

    /// Returns the focus of a number that a control edits. The value is copied as plain digits and pasted back through
    /// the control's own edit.
    static func number(_ owner: AnyObject,
                       key: KeyTarget?,
                       help: PropertyHelp?,
                       range: ClosedRange<Double>,
                       fallback: Double?,
                       read: @escaping @MainActor () -> Double,
                       write: @escaping @MainActor (Double) -> Void) -> PropertyFocus
    {
      let copy: @MainActor () -> String =
      {
        let value = read()
        return value == value.rounded() && abs(value) < 1e15 ? String(Int(value)) : String(value)
      }

      let paste: @MainActor (String) -> Bool =
      { text in
        guard let typed = NumberField.parse(text, in: range) else { return false }

        write(typed)
        return true
      }

      var reset: (@MainActor () -> Void)?
      if let fallback { reset = { write(fallback) } }

      return PropertyFocus(owner: ObjectIdentifier(owner),
                           key: key,
                           help: help,
                           copy: copy,
                           paste: paste,
                           reset: reset)
    }

    /// The focus of a setting that is on or off. It copies as true or false, pastes either word back, and resets to
    /// `fallback` when the setting has one.
    static func toggle(_ owner: ObjectIdentifier,
                       help: PropertyHelp?,
                       isOn: Binding<Bool>,
                       fallback: Bool?) -> PropertyFocus
    {
      let copy: @MainActor () -> String = { isOn.wrappedValue ? "true" : "false" }

      let paste: @MainActor (String) -> Bool =
      { text in
        switch text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        {
          case "true",
               "on",
               "yes",
               "1":
            isOn.wrappedValue = true
            return true
          case "false",
               "off",
               "no",
               "0":
            isOn.wrappedValue = false
            return true
          default:
            return false
        }
      }

      var reset: (@MainActor () -> Void)?
      if let fallback { reset = { isOn.wrappedValue = fallback } }

      return PropertyFocus(owner: owner,
                           key: nil,
                           help: help,
                           copy: copy,
                           paste: paste,
                           reset: reset)
    }

    /// The focus of a setting picked from a list. It copies the picked option's name, pastes the name of any option
    /// back, and resets to `fallback` when the setting has one.
    static func choice<Value: Equatable>(_ owner: ObjectIdentifier,
                                         help: PropertyHelp?,
                                         options: [Value],
                                         selection: Binding<Value?>,
                                         fallback: Value?,
                                         reset: (@MainActor () -> Void)? = nil) -> PropertyFocus
    {
      let copy: @MainActor () -> String = { selection.wrappedValue.map { "\($0)" } ?? "" }

      let paste: @MainActor (String) -> Bool =
      { text in
        let name = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard let option = options.first(where: { "\($0)".lowercased() == name }) else { return false }

        selection.wrappedValue = option
        return true
      }

      var back = reset
      if let fallback { back = { selection.wrappedValue = fallback } }

      return PropertyFocus(owner: owner,
                           key: nil,
                           help: help,
                           copy: copy,
                           paste: paste,
                           reset: back)
    }

    #if os(macOS)
      /// Called when the pointer enters a control, which then becomes the property that the menu and the tooltip are
      /// about.
      static func entered(_ view: NSView,
                          _ focus: PropertyFocus)
      {
        hovered = focus
        PropertyTooltip.shared.schedule(focus.help ?? focus.key.map(help(for:)), over: view)
      }

      /// Called when the pointer leaves or presses a control. Its tooltip is hidden, and it stops being the property
      /// under the pointer.
      static func exited(_ view: NSView)
      {
        if hovered?.owner == ObjectIdentifier(view) { hovered = nil }
        PropertyTooltip.shared.cancel(for: view)
      }
    #endif

    /// Returns the text of a tooltip, or nil while tooltips are turned off. The Swift line only shows when Swift
    /// tooltips are turned on.
    static func tooltip(_ help: PropertyHelp?) -> (name: String, summary: String, swift: String, path: String)?
    {
      let values = Preferences.shared.values
      guard let help, values.userTooltips else { return nil }

      return (help.name, help.summary.isEmpty ? PropertyNotes.summary(help) : help.summary, values.swiftTooltips ? help.swift : "", help.dataPath)
    }
  }

  #if os(macOS)
    /// A view placed behind a control that isn't native, like a checkbox or a row's label. It shows the control's
    /// tooltip and gives the right-click menu its focus, and it lets every click through to the control.
    final class PropertyHelpAnchor: NSView
    {
      var help: PropertyHelp?
      var focus: (@MainActor (ObjectIdentifier) -> PropertyFocus)?

      override func hitTest(_: NSPoint) -> NSView?
      {
        nil
      }

      override func updateTrackingAreas()
      {
        super.updateTrackingAreas()
        for area in trackingAreas where area.owner === self
        {
          removeTrackingArea(area)
        }
        addTrackingArea(NSTrackingArea(rect: bounds,
                                       options: [
                                         .mouseEnteredAndExited,
                                         .activeInKeyWindow,
                                         .inVisibleRect,
                                       ],
                                       owner: self,
                                       userInfo: nil))
      }

      override func mouseEntered(with _: NSEvent)
      {
        if let focus { PropertyDocs.entered(self, focus(ObjectIdentifier(self))) }
        else { PropertyTooltip.shared.schedule(help, over: self) }
      }

      override func mouseExited(with _: NSEvent)
      {
        PropertyDocs.exited(self)
      }

      override func viewDidMoveToWindow()
      {
        super.viewDidMoveToWindow()
        if window == nil { PropertyDocs.exited(self) }
      }
    }

    /// The tooltip over a property, which shows a moment after the pointer rests on it. It shows the property's name, a
    /// lighter line that says what it does, the typed Swift for it in a dim monospaced line, and the attribute's path
    /// on the stage.
    @MainActor
    final class PropertyTooltip
    {
      static let shared = PropertyTooltip()

      /// The tooltip's box, a view on the window's popup layer so recordings of the window show it.
      private let content = PassthroughView()
      private let label = NSTextField(labelWithAttributedString: NSAttributedString())
      private var timer: Timer?
      private weak var owner: NSView?
      private var monitor: Any?

      /// The words of the tooltip that shows.
      var shown: String?
      {
        content.superview == nil || content.isHidden ? nil : label.stringValue
      }

      private init()
      {
        content.wantsLayer = true
        content.layer?.backgroundColor = NSColor(white: 0.1, alpha: 0.97).cgColor
        content.layer?.cornerRadius = 5
        content.layer?.borderWidth = 1
        content.layer?.borderColor = NSColor(white: 1, alpha: 0.08).cgColor
        label.maximumNumberOfLines = 0
        label.lineBreakMode = .byWordWrapping
        content.addSubview(label)

        let shadow = NSShadow()
        shadow.shadowColor = NSColor(white: 0, alpha: 0.5)
        shadow.shadowBlurRadius = 10
        shadow.shadowOffset = CGSize(width: 0, height: -3)
        content.shadow = shadow
      }

      /// Shows `help` under `view` once the pointer has rested on the view for a moment.
      /// `part` is the part of the view that it belongs to, for a view that draws several buttons.
      func schedule(_ help: PropertyHelp?,
                    over view: NSView,
                    part: CGRect? = nil)
      {
        cancel()
        guard Self.text(help) != nil else { return }

        // The timer only captures the help, which is plain strings. The attributed text is built again on the main
        // actor when the timer fires, because an attributed string can't be sent across to the timer's closure.
        owner = view
        let timer = Timer(timeInterval: 0.6, repeats: false)
        { [weak self, weak view] _ in
          MainActor.assumeIsolated
          {
            guard let self, let view, self.owner === view, let text = Self.text(help) else { return }

            self.show(text,
                      under: view,
                      part: part)
          }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        watch(view, part)
      }

      /// Hides the tooltip with any press, key or scroll, and as soon as the pointer moves somewhere else. A control that
      /// is replaced under the pointer, or a game that takes the pointer, never says that the pointer left it.
      private func watch(_ view: NSView,
                         _ part: CGRect?)
      {
        let leaves: NSEvent.EventTypeMask = [
          .mouseMoved,
          .leftMouseDown,
          .rightMouseDown,
          .otherMouseDown,
          .keyDown,
          .scrollWheel,
        ]
        monitor = NSEvent.addLocalMonitorForEvents(matching: leaves)
        { [weak self, weak view] event in
          MainActor.assumeIsolated
          {
            let isOver = view.map
            {
              event.type == .mouseMoved
                && event.window == $0.window
                && (part ?? $0.bounds).contains($0.convert(event.locationInWindow, from: nil))
            } ?? false
            if !isOver { self?.cancel() }
          }
          return event
        }
      }

      /// Hides the tooltip. When a view is given, it only hides the tooltip if it is showing for that view.
      func cancel(for view: NSView? = nil)
      {
        if let view, owner !== view { return }

        timer?.invalidate()
        timer = nil
        owner = nil
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        content.removeFromSuperview()
      }

      private func show(_ text: NSAttributedString,
                        under view: NSView,
                        part: CGRect?)
      {
        guard let window = view.window, let layer = PopupLayer.layer(for: window) else { return }

        label.attributedStringValue = text
        label.preferredMaxLayoutWidth = 340
        let size = label.fittingSize
        let box = NSSize(width: ceil(size.width) + 16, height: ceil(size.height) + 12)
        // The tooltip hangs under the view, and moves over it or inward where the window ends.
        let anchor = layer.convert(view.convert(part ?? view.bounds, to: nil), from: nil)
        var origin = CGPoint(x: anchor.minX, y: anchor.minY - box.height - 4)
        if origin.y < layer.bounds.minY { origin.y = anchor.maxY + 4 }
        origin.x = min(max(origin.x, layer.bounds.minX), layer.bounds.maxX - box.width)
        label.frame = NSRect(x: 8,
                             y: 6,
                             width: ceil(size.width),
                             height: ceil(size.height))
        content.frame = NSRect(origin: origin, size: box)
        if content.superview !== layer { layer.addSubview(content) }
      }

      private static func text(_ help: PropertyHelp?) -> NSAttributedString?
      {
        // A tooltip that would only repeat the control's own label adds nothing, so it doesn't show.
        guard let tip = PropertyDocs.tooltip(help),
              help?.isIcon == true
              || !(tip.summary + tip.swift + tip.path).isEmpty
        else { return nil }

        let out = NSMutableAttributedString()
        func line(_ string: String,
                  _ font: NSFont,
                  _ color: NSColor)
        {
          guard !string.isEmpty else { return }

          if out.length > 0 { out.append(NSAttributedString(string: "\n")) }
          out.append(NSAttributedString(string: string, attributes: [
            .font: font,
            .foregroundColor: color,
          ]))
        }

        line(tip.name, .boldSystemFont(ofSize: 11), NSColor(white: 0.95, alpha: 1))
        line(tip.summary, .systemFont(ofSize: 11), NSColor(white: 0.78, alpha: 1))
        line(tip.swift.isEmpty ? "" : "Swift: \(tip.swift)",
             .monospacedSystemFont(ofSize: 10, weight: .regular),
             NSColor(white: 1, alpha: 0.45))
        line(tip.path, .systemFont(ofSize: 10), NSColor(white: 1, alpha: 0.45))
        return out
      }
    }
  #endif
}

extension View
{
  /// Shows `help` as a tooltip while the pointer rests on this view, and gives the right-click menu the focus that
  /// `focus` makes. This is for controls that have no native view of their own to do it.
  @MainActor
  func propertyHelp(_ help: Kraken.PropertyHelp?,
                    focus: (@MainActor (ObjectIdentifier) -> Kraken.PropertyFocus)? = nil) -> some View
  {
    #if os(macOS)
      background(Kraken.NativeView(make: { Kraken.PropertyHelpAnchor() },
                                   update:
                                   { anchor in
                                     anchor.help = help
                                     anchor.focus = focus
                                   },
                                   size: { ViewSize($0.width ?? 0, $0.height ?? 0) }))
    #else
      self
    #endif
  }

  /// Names a control that only draws an icon once the pointer rests on it, and says what it does.
  @MainActor
  func tip(_ name: String,
           _ summary: String = "") -> some View
  {
    var help = Kraken.PropertyHelp(name: name, summary: summary)
    help.isIcon = true
    return propertyHelp(help)
  }
}
