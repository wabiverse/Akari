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

#if os(macOS)
  import AppKit

  extension Kraken.Lib
  {
    /// The settings under the file list of the import dialog, with the ones that the format has.
    @MainActor
    final class ImportSettings
    {
      typealias Axis = Kraken.MeshImport.Axis
      typealias Shading = Kraken.MeshImport.Shading

      private let format: Kraken.FileFormat
      private let scale = NSTextField(string: "1.0")
      private let clamp = NSTextField(string: "0.0")
      private let forward = ImportSettings.menu(Axis.allCases.map { $0.rawValue.uppercased() })
      private let up = ImportSettings.menu(Axis.allCases.map { $0.rawValue.uppercased() })
      private let shading = ImportSettings.menu(Shading.allCases.map(\.label))
      private let objects = ImportSettings.check("Objects", on: true)
      private let groups = ImportSettings.check("Groups", on: false)
      private let facets = ImportSettings.check("Facet Normals", on: false)
      private let merge = ImportSettings.check("Merge Vertices", on: false)
      private let meshes = ImportSettings.check("Meshes", on: true)
      private let materials = ImportSettings.check("Materials", on: true)
      private let animations = ImportSettings.check("Animations", on: true)

      init(_ format: Kraken.FileFormat)
      {
        self.format = format
        forward.selectItem(withTitle: format.axes.forward.rawValue.uppercased())
        up.selectItem(withTitle: format.axes.up.rawValue.uppercased())
        for field in [
          scale,
          clamp,
        ]
        {
          field.widthAnchor.constraint(equalToConstant: 90).isActive = true
        }
      }

      /// The rows to show, each with its name, its control and a word about it.
      var rows: [[NSView]]
      {
        let size = row("Scale", scale, "meters in one file unit, 0.001 for millimeters")
        let axes = [
          row("Forward Axis", forward),
          row("Up Axis", up),
        ]
        return switch format
        {
          case .gltf:
            [
              size,
              row("Shading", shading),
              row("Import", meshes),
              row("", materials, "with their textures"),
              row("", animations, "each one becomes a clip of the character"),
              row("", merge, "joins the points along the seams"),
            ]
          case .bvh: [size]
          case .obj:
            [
              size,
              row("Clamp Bounding Box", clamp, "the longest side in meters, 0 for any size"),
            ] + axes + [
              row("Split By", objects),
              row("", groups),
            ]
          case .stl:
            [size] + axes + [row("", facets, "flat faces, with every edge sharp")]
        }
      }

      /// What the controls are set to.
      var options: Kraken.MeshImport.Options
      {
        var chosen = Kraken.MeshImport.Options()
        if let size = Float(scale.stringValue), size.isFinite, size > 0 { chosen.scale = size }
        if let most = Float(clamp.stringValue), most.isFinite, most > 0 { chosen.clamp = most }
        switch format
        {
          case .gltf:
            chosen.shading = Shading.allCases[max(shading.indexOfSelectedItem, 0)]
            chosen.takesMeshes = meshes.state == .on
            chosen.takesMaterials = materials.state == .on
            chosen.takesAnimations = animations.state == .on
            chosen.mergesVertices = merge.state == .on
          case .bvh: break
          case .obj:
            chosen.splitsObjects = objects.state == .on
            chosen.splitsGroups = groups.state == .on
          case .stl:
            chosen.shading = facets.state == .on ? .flat : .normals
        }
        if format == .obj || format == .stl
        {
          chosen.forward = Axis.allCases[max(forward.indexOfSelectedItem, 0)]
          chosen.up = Axis.allCases[max(up.indexOfSelectedItem, 0)]
        }
        return chosen
      }

      private func row(_ name: String,
                       _ control: NSView,
                       _ hint: String = "") -> [NSView]
      {
        let words = NSTextField(labelWithString: hint)
        words.textColor = .secondaryLabelColor
        return [
          NSTextField(labelWithString: name),
          control,
          words,
        ]
      }

      private static func menu(_ titles: [String]) -> NSPopUpButton
      {
        let menu = NSPopUpButton(frame: .zero, pullsDown: false)
        menu.addItems(withTitles: titles)
        return menu
      }

      private static func check(_ title: String,
                                on: Bool) -> NSButton
      {
        let box = NSButton(checkboxWithTitle: title,
                           target: nil,
                           action: nil)
        box.state = on ? .on : .off
        return box
      }
    }
  }
#endif
