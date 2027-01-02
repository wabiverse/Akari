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
import UniformTypeIdentifiers
#if os(macOS)
  import AppKit
#else
  import UIKit
#endif

extension Kraken.Lib
{
  /// The open, save and confirm dialogs that scenes need, of the native kind on each platform.
  @MainActor
  enum Dialogs
  {
    static let sceneTypes = [
      "usd",
      "usda",
      "usdc",
      "usdz",
    ].compactMap { UTType(filenameExtension: $0) }

    enum Choice
    {
      case save
      case discard
      case cancel
    }

    /// Asks whether to save edits before they would be lost.
    static func confirmDiscard(_ name: String,
                               then answer: @escaping @MainActor (Choice) -> Void)
    {
      let message = "Save changes to \(name) before closing?"
      #if os(macOS)
        // The prompt can come from a scene opened in the Finder, so Kraken has to be in front for it to be seen.
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = message
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Don't Save")
        alert.addButton(withTitle: "Cancel")
        switch alert.runModal()
        {
          case .alertFirstButtonReturn: answer(.save)
          case .alertSecondButtonReturn: answer(.discard)
          default: answer(.cancel)
        }
      #else
        let alert = UIAlertController(title: message,
                                      message: nil,
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Save", style: .default) { _ in answer(.save) })
        alert.addAction(UIAlertAction(title: "Don't Save", style: .destructive) { _ in answer(.discard) })
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in answer(.cancel) })
        present(alert)
      #endif
    }

    /// Asks before doing something that can't be undone.
    static func confirm(_ title: String,
                        message: String,
                        action: String,
                        then go: @escaping @MainActor () -> Void)
    {
      #if os(macOS)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.addButton(withTitle: action).hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn { go() }
      #else
        let alert = UIAlertController(title: title,
                                      message: message,
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: action, style: .destructive) { _ in go() })
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        present(alert)
      #endif
    }

    /// Asks a question with two answers. The answer is true when the first one was picked.
    static func choose(_ title: String,
                       message: String,
                       yes: String,
                       no: String,
                       then answer: @escaping @MainActor (Bool) -> Void)
    {
      #if os(macOS)
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: yes)
        alert.addButton(withTitle: no)
        answer(alert.runModal() == .alertFirstButtonReturn)
      #else
        let alert = UIAlertController(title: title,
                                      message: message,
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: yes, style: .default) { _ in answer(true) })
        alert.addAction(UIAlertAction(title: no, style: .destructive) { _ in answer(false) })
        present(alert)
      #endif
    }

    /// Picks a scene to open. On ios it picks a folder too, so the scene's layers and textures open with it.
    static func openScene(near folder: URL?,
                          then open: @escaping @MainActor (URL) -> Void)
    {
      #if os(macOS)
        let request = Kraken.FileRequest("Open Scene",
                                         action: "Open",
                                         filter: .scenes,
                                         folder: folder)
        Kraken.FileBrowser.askOne(request, then: open)
      #else
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: sceneTypes + [.folder],
                                                    asCopy: false)
        picker.directoryURL = folder
        Picker.shared.run(picker)
        { url in
          Access.hold(url)
          guard url.hasDirectoryPath else { return askForFolder(of: url, then: open) }
          let scenes = Access.scenes(in: url)
          switch scenes.count
          {
            case 0: alert("No USD scenes in \(url.lastPathComponent)")
            case 1: open(scenes[0])
            default: chooseScene(scenes, then: open)
          }
        }
      #endif
    }

    /// Picks files to import, with the settings of their format beside the files.
    static func importMesh(_ format: Kraken.FileFormat,
                           near folder: URL?,
                           then pick: @escaping @MainActor (URL, Kraken.MeshImport.Options) -> Void)
    {
      #if os(macOS)
        let settings = ImportSettings(format)
        let grid = NSGridView(views: settings.rows)
        grid.rowSpacing = 8
        grid.columnSpacing = 8
        grid.translatesAutoresizingMaskIntoConstraints = false

        let options = NSView()
        options.addSubview(grid)
        NSLayoutConstraint.activate([
          grid.leadingAnchor.constraint(equalTo: options.leadingAnchor, constant: 12),
          grid.trailingAnchor.constraint(lessThanOrEqualTo: options.trailingAnchor, constant: -12),
          grid.topAnchor.constraint(equalTo: options.topAnchor, constant: 8),
        ])

        let request = Kraken.FileRequest("Import \(format.label)",
                                         action: "Import",
                                         goal: .openMany,
                                         filter: Kraken.FileFilter(title: format.label,
                                                                   extensions: Set(format.extensions)),
                                         folder: folder,
                                         options: options)
        Kraken.FileBrowser.ask(request)
        { files in
          let chosen = settings.options
          files.forEach { pick($0, chosen) }
        }
      #else
        let types = format.extensions.sorted().compactMap { UTType(filenameExtension: $0) }
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
        Picker.shared.run(picker) { url in pick(url, Kraken.MeshImport.Options()) }
      #endif
    }

    /// Opens a scene handed over by the Files app or another app, asking for its folder the way a picked scene does.
    static func openHanded(_ url: URL,
                           then open: @escaping @MainActor (URL) -> Void)
    {
      #if os(macOS)
        open(url)
      #else
        Access.hold(url)
        askForFolder(of: url, then: open)
      #endif
    }

    /// Picks an image to sculpt and paint from.
    static func openImage(then open: @escaping @MainActor (URL) -> Void)
    {
      #if os(macOS)
        let request = Kraken.FileRequest("Open Picture",
                                         action: "Open",
                                         filter: .pictures)
        Kraken.FileBrowser.askOne(request, then: open)
      #else
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.image], asCopy: true)
        Picker.shared.run(picker) { url in open(url) }
      #endif
    }

    #if os(macOS)
      /// Picks where to save a picture.
      static func saveImage(named name: String,
                            then save: @escaping @MainActor (URL) -> Void)
      {
        let request = Kraken.FileRequest("Save Picture",
                                         action: "Save",
                                         goal: .save(name),
                                         filter: .pictures,
                                         ending: "png")
        Kraken.FileBrowser.askOne(request, then: save)
      }
    #endif

    /// Picks models to copy into the asset library.
    static func openModels(then open: @escaping @MainActor ([URL]) -> Void)
    {
      let endings = Kraken.AssetImport.extensions
      #if os(macOS)
        let request = Kraken.FileRequest("Import Models into My Assets",
                                         action: "Import",
                                         goal: .openMany,
                                         filter: Kraken.FileFilter(title: "Models", extensions: endings))
        Kraken.FileBrowser.ask(request, then: open)
      #else
        let types = endings.sorted().compactMap { UTType(filenameExtension: $0) }
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
        Picker.shared.run(picker) { url in open([url]) }
      #endif
    }

    /// Picks a sound for the scene to play.
    static func openSound(then open: @escaping @MainActor (URL) -> Void)
    {
      #if os(macOS)
        let request = Kraken.FileRequest("Open Sound",
                                         action: "Open",
                                         filter: .sounds)
        Kraken.FileBrowser.askOne(request, then: open)
      #else
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.audio], asCopy: true)
        Picker.shared.run(picker) { url in open(url) }
      #endif
    }

    /// Picks where to save a new scene. On ios new scenes are kept in the app's documents.
    static func saveScene(named name: String,
                          near folder: URL?,
                          then save: @escaping @MainActor (URL) -> Void)
    {
      #if os(macOS)
        let request = Kraken.FileRequest("Save Scene As",
                                         action: "Save As",
                                         goal: .save(name),
                                         filter: .writableScenes,
                                         folder: folder,
                                         ending: "usda")
        Kraken.FileBrowser.askOne(request, then: save)
      #else
        let documents = URL.documentsDirectory
        let base = (name as NSString).deletingPathExtension
        var url = documents.appendingPathComponent(base + ".usda")
        var copy = 1
        while FileManager.default.fileExists(atPath: url.path)
        {
          copy += 1
          url = documents.appendingPathComponent("\(base) \(copy).usda")
        }

        save(url)
      #endif
    }

    #if !os(macOS)
      /// The window Kraken shows in.
      static var window: UIWindow?
      {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.flatMap(\.windows).first { $0.isKeyWindow } ?? scenes.first?.windows.first
      }

      /// Shows a controller over whatever is on screen.
      static func present(_ controller: UIViewController)
      {
        guard let root = window?.rootViewController else { return }
        let top = root.topmostPresented

        // The picker is still leaving when it hands back a pick, and uikit drops whatever is presented over it, so this
        // waits.
        if let leaving = top.presentedViewController, leaving.isBeingDismissed, let coordinator = leaving.transitionCoordinator
        {
          coordinator.animate(alongsideTransition: nil) { _ in MainActor.assumeIsolated { present(controller) } }
          return
        }

        top.present(controller, animated: true)
      }

      /// Picks a folder to keep reading from, like a library of assets.
      static func chooseFolder(then pick: @escaping @MainActor (URL) -> Void)
      {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder], asCopy: false)
        Picker.shared.run(picker) { url in pick(url) }
      }

      /// Shows a folder of Kraken's documents in the Files app.
      static func showInFiles(_ folder: URL)
      {
        guard let url = URL(string: "shareddocuments://" + folder.path) else { return }
        UIApplication.shared.open(url)
      }

      static func alert(_ title: String)
      {
        let alert = UIAlertController(title: title,
                                      message: nil,
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        present(alert)
      }

      /// Asks for a scene's folder first so the layers it references can be read, unless it is a usdz or the folder is
      /// already readable.
      private static func askForFolder(of url: URL,
                                       then open: @escaping @MainActor (URL) -> Void)
      {
        let folder = url.deletingLastPathComponent()
        guard url.pathExtension.lowercased() != "usdz", !Access.readable(folder) else { return open(url) }

        let alert = UIAlertController(title: "Open the scene's folder?",
                                      message: "\(url.lastPathComponent) can only bring in the files it references once Kraken can read \(folder.lastPathComponent).",
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Choose Folder", style: .default)
        { _ in
          let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder], asCopy: false)
          picker.directoryURL = folder
          Picker.shared.run(picker, cancelled: { open(url) })
          { picked in
            Access.hold(picked, keeping: true)
            let inside = picked.appendingPathComponent(url.lastPathComponent)
            open(FileManager.default.fileExists(atPath: inside.path) ? inside : url)
          }
        })
        alert.addAction(UIAlertAction(title: "Open Alone", style: .cancel) { _ in open(url) })
        present(alert)
      }

      private static func chooseScene(_ scenes: [URL],
                                      then open: @escaping @MainActor (URL) -> Void)
      {
        let sheet = UIAlertController(title: "Open Scene",
                                      message: nil,
                                      preferredStyle: .actionSheet)
        for scene in scenes
        {
          sheet.addAction(UIAlertAction(title: scene.lastPathComponent, style: .default) { _ in open(scene) })
        }

        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        sheet.popoverPresentationController?.sourceView = sheet.view
        present(sheet)
      }

      /// Keeps the document picker's delegate alive while the picker is up.
      private final class Picker: NSObject, UIDocumentPickerDelegate
      {
        static let shared = Picker()
        private var picked: (@MainActor (URL) -> Void)?
        private var cancelled: (@MainActor () -> Void)?

        func run(_ picker: UIDocumentPickerViewController,
                 cancelled: (@MainActor () -> Void)? = nil,
                 then picked: @escaping @MainActor (URL) -> Void)
        {
          self.picked = picked
          self.cancelled = cancelled
          picker.delegate = self
          Dialogs.present(picker)
        }

        func documentPicker(_: UIDocumentPickerViewController,
                            didPickDocumentsAt urls: [URL])
        {
          guard let url = urls.first else { return }
          MainActor.assumeIsolated { picked?(url) }
          picked = nil
          cancelled = nil
        }

        func documentPickerWasCancelled(_: UIDocumentPickerViewController)
        {
          MainActor.assumeIsolated { cancelled?() }
          picked = nil
          cancelled = nil
        }
      }

      /// Holds a picked file or folder open while the app needs it, and lets go of the previous one.
      private enum Access
      {
        @MainActor private static var held: [URL] = []

        /// Keeping holds a scene's folder alongside the scene picked before it. Otherwise the last pick is let go.
        @MainActor static func hold(_ url: URL,
                                    keeping: Bool = false)
        {
          if !keeping
          {
            for old in held
            {
              old.stopAccessingSecurityScopedResource()
            }
            held.removeAll()
          }

          if url.startAccessingSecurityScopedResource() { held.append(url) }
        }

        /// Whether Kraken may list a folder, which it can for its own documents and for folders it was given.
        static func readable(_ folder: URL) -> Bool
        {
          (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) != nil
        }

        /// The scenes at the top level of a folder, with the one named after the folder first.
        static func scenes(in folder: URL) -> [URL]
        {
          let names = (try? FileManager.default.contentsOfDirectory(at: folder,
                                                                    includingPropertiesForKeys: nil)) ?? []
          let extensions: Set = [
            "usd",
            "usda",
            "usdc",
            "usdz",
          ]
          return names.filter { extensions.contains($0.pathExtension.lowercased()) }
            .sorted
            { lhs, rhs in
              let named = { (url: URL) in url.deletingPathExtension().lastPathComponent == folder.lastPathComponent }
              return named(lhs) != named(rhs) ? named(lhs) : lhs.lastPathComponent < rhs.lastPathComponent
            }
        }
      }
    #endif
  }
}
