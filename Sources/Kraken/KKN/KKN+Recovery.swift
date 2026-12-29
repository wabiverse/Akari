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

import CxxStdlib
import Foundation
import HdAkari
import HydraKit
#if os(macOS)
  import AppKit
#endif

extension Kraken
{
  /// Keeps a copy of the work that hasn't been saved yet, so a crash never loses it. Every running kraken writes into a
  /// folder of its own, and quitting removes that folder. A folder that outlives its kraken means that kraken crashed,
  /// so the next launch offers to restore what the folder holds. The scene's own files are never written here.
  @MainActor
  final class Recovery
  {
    /// What a recovery folder holds. It is written as manifest.json beside the copies of the layers.
    struct Manifest: Codable
    {
      struct Layer: Codable
      {
        /// Root and session stand for the stage's own layers, because their identifiers change from one launch to the
        /// next. Any other layer is found again by its identifier.
        var role: String
        var identifier: String
        var file: String
      }

      var pid: Int32
      var scene: String?
      var time: Date
      var layers: [Layer] = []
    }

    /// A recovery folder that a crashed kraken left behind.
    struct Leftover
    {
      var folder: URL
      var manifest: Manifest
    }

    /// What has changed in the scene, compared from one check to the next.
    private struct Revision: Equatable
    {
      var actions = 0
      var journal = 0
    }

    private static var shared: Recovery?

    private weak var layout: Layout?
    private var timer: Timer?
    private var subscription: MessageBus.Subscription?
    private var terminate: DispatchSourceSignal?

    /// The number of actions and undos so far, which the message bus counts.
    private var actions = 0

    /// The revision seen on the last check, and the one the last copy holds.
    private var seen = Revision()
    private var copied = Revision()
    private var copiedAt = Date.distantPast

    /// The scene the manifest names. It is nil until the first manifest is written.
    private var scene: String??
    private var holdsLayers = false
    private var writing = false

    /// How often the scene is checked for changes, in seconds, set from the preferences.
    static var interval = 2.0

    /// How long edits can keep going before a copy is made anyway, in seconds, set from the preferences.
    static var longest = 30.0

    /// The folder that holds the recovery folders of every kraken.
    nonisolated static var root: URL
    {
      let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      return support.appendingPathComponent("Kraken/Recovery", isDirectory: true)
    }

    /// The recovery folder of this kraken.
    nonisolated static var folder: URL
    {
      root.appendingPathComponent(String(getpid()), isDirectory: true)
    }

    /// Starts keeping copies of the scene, and offers to restore the work of a kraken that crashed.
    static func start(_ layout: Layout)
    {
      let recovery = Recovery(layout)
      shared = recovery

      // Quitting removes the folder. A crash never gets this far, so its folder stays for the next launch.
      atexit { try? FileManager.default.removeItem(at: Recovery.folder) }

      #if !os(Windows)
        // A kill skips atexit, so it quits the usual way unless there's unsaved work for the next launch to restore.
        signal(SIGTERM, SIG_IGN)
        let terminate = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        terminate.setEventHandler
        { [weak layout] in
          MainActor.assumeIsolated
          {
            guard layout?.edited == true
            else
            {
              #if os(macOS)
                NSApplication.shared.terminate(nil)
              #endif
              exit(0)
            }

            signal(SIGTERM, SIG_DFL)
            raise(SIGTERM)
          }
        }

        terminate.resume()
        recovery.terminate = terminate
      #endif

      // nobody is there to answer a quiet kraken, so the offer waits for the next launch
      guard !Kraken.isQuiet, let newest = leftovers().first else { return }

      DispatchQueue.main.asyncAfter(deadline: .now() + 1)
      {
        MainActor.assumeIsolated { offer(newest, layout) }
      }
    }

    private init(_ layout: Layout)
    {
      self.layout = layout

      subscription = MessageBus.shared.subscribe([.edit, .history])
      { [weak self] _ in
        self?.actions += 1
      }

      schedule()
    }

    /// Checks the scene every `interval` seconds.
    private func schedule()
    {
      timer?.invalidate()
      let timer = Timer(timeInterval: Self.interval, repeats: true)
      { [weak self] _ in
        MainActor.assumeIsolated { self?.look() }
      }

      RunLoop.main.add(timer, forMode: .common)
      self.timer = timer
    }

    /// Picks up a changed interval from the preferences.
    static func reschedule()
    {
      shared?.schedule()
    }

    // MARK: copies

    private var current: Revision
    {
      Revision(actions: actions, journal: Int(Pixar.HdAkariJournalPosition()))
    }

    /// Writes a new copy once the edits have paused, and drops the copy once the scene is saved.
    private func look()
    {
      guard let layout, !writing else { return }

      let path = layout.sceneURL?.path

      if scene != .some(path)
      {
        // Another scene was opened, so what the folder held belongs to a scene that is gone now.
        scene = .some(path)
        holdsLayers = false
        Self.write(Manifest(pid: getpid(),
                            scene: path,
                            time: Date()), keeping: [])
      }

      let now = current
      defer { seen = now }

      guard layout.edited
      else
      {
        // Everything is saved, so only the scene's name needs to be remembered.
        if holdsLayers
        {
          holdsLayers = false
          Self.write(Manifest(pid: getpid(),
                              scene: path,
                              time: Date()), keeping: [])
        }

        copied = now
        return
      }

      guard now != copied else { return }

      // A copy waits until the edits pause, so a drag isn't copied over and over, but it never waits too long.
      let paused = now == seen
      guard paused || Date().timeIntervalSince(copiedAt) > Self.longest else { return }

      copy(now)
    }

    /// Copies every layer with unsaved changes into the folder, on the frame queue where the stage is edited.
    private func copy(_ revision: Revision,
                      then done: (@MainActor () -> Void)? = nil)
    {
      guard let layout else { return }

      writing = true
      let path = layout.sceneURL?.path

      layout.onStage
      { [weak self] stage in
        let layers = Self.copyLayers(stage)
        Self.write(Manifest(pid: getpid(),
                            scene: path,
                            time: Date(),
                            layers: layers),
                   keeping: layers.map(\.file))

        DispatchQueue.main.async
        { [weak self] in
          guard let self else { return }

          writing = false
          holdsLayers = !layers.isEmpty
          copied = revision
          copiedAt = Date()
          done?()
        }
      }
    }

    /// Writes a copy of each changed layer beside the manifest. Each copy is written to a temporary file first and then
    /// renamed, so a crash in the middle never leaves half a copy behind.
    private nonisolated static func copyLayers(_ stage: UsdStage) -> [Manifest.Layer]
    {
      let folder = Self.folder
      try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

      let root = stage.getRootLayer().identifier
      let session = stage.GetSessionLayer().identifier
      var layers: [Manifest.Layer] = []

      for (index, handle) in stage.GetUsedLayers(true).enumerated()
      {
        let layer = handle.pointee
        let identifier = handle.identifier
        let role = identifier == root ? "root" : identifier == session ? "session" : "layer"

        // A layer that only lives in memory can't be found again after a relaunch, unless it is the root or the session
        // layer.
        if role == "layer", layer.IsAnonymous() { continue }

        let unsaved = layer.IsDirty() || (role == "root" && layer.IsAnonymous())
        guard unsaved else { continue }

        let file = "layer-\(index).usdc"
        let temporary = folder.appendingPathComponent(".\(file).\(UUID().uuidString.prefix(8)).usdc")
        guard layer.Export(std.string(temporary.path), std.string(), Pixar.SdfLayer.FileFormatArguments()) else { continue }

        guard rename(temporary.path, folder.appendingPathComponent(file).path) == 0
        else
        {
          try? FileManager.default.removeItem(at: temporary)
          continue
        }

        layers.append(Manifest.Layer(role: role,
                                     identifier: identifier,
                                     file: file))
      }

      return layers
    }

    /// Writes the manifest, then removes the copies it no longer names.
    private nonisolated static func write(_ manifest: Manifest,
                                          keeping files: [String])
    {
      let folder = Self.folder
      try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

      let encoder = JSONEncoder()
      encoder.dateEncodingStrategy = .iso8601
      encoder.outputFormatting = [.prettyPrinted, .sortedKeys]

      guard let data = try? encoder.encode(manifest) else { return }
      guard (try? data.write(to: folder.appendingPathComponent("manifest.json"),
                             options: .atomic)) != nil else { return }

      let kept = Set(files + ["manifest.json"])
      let contents = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []

      for name in contents where !kept.contains(name) && !name.hasPrefix(".")
      {
        try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
      }
    }

    // MARK: restoring

    /// Lists the folders that crashed krakens left behind, newest first.
    static func leftovers() -> [Leftover]
    {
      let decoder = JSONDecoder()
      decoder.dateDecodingStrategy = .iso8601

      let folders = (try? FileManager.default.contentsOfDirectory(at: root,
                                                                  includingPropertiesForKeys: nil)) ?? []
      var found: [Leftover] = []

      for folder in folders
      {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent("manifest.json")),
              let manifest = try? decoder.decode(Manifest.self, from: data),
              manifest.pid != getpid(),
              !running(manifest.pid) else { continue }

        found.append(Leftover(folder: folder, manifest: manifest))
      }

      return found.sorted { $0.manifest.time > $1.manifest.time }
    }

    /// tells whether a crashed kraken left work behind that can be restored
    static var hasLastSession: Bool
    {
      leftovers().contains { $0.manifest.scene != nil || !$0.manifest.layers.isEmpty }
    }

    /// restores the work the last crashed kraken left behind without asking first
    static func restoreLastSession(_ layout: Layout)
    {
      guard let newest = leftovers().first(where: { $0.manifest.scene != nil || !$0.manifest.layers.isEmpty })
      else { return }

      let name = newest.manifest.scene.map { URL(fileURLWithPath: $0).lastPathComponent } ?? "an untitled scene"
      restore(newest, layout, name: name)
    }

    /// Tells whether the kraken that wrote a folder is still running.
    private static func running(_ pid: Int32) -> Bool
    {
      guard kill(pid, 0) == 0 || errno == EPERM else { return false }

      #if os(macOS)
        // The process could be a different program that was given the same number later.
        guard let app = NSRunningApplication(processIdentifier: pid) else { return false }
        return app.executableURL?.lastPathComponent == ProcessInfo.processInfo.processName
      #else
        return true
      #endif
    }

    /// Asks whether to restore what a crashed kraken was working on.
    private static func offer(_ leftover: Leftover,
                              _ layout: Layout)
    {
      let manifest = leftover.manifest

      // A crash before anything was opened or changed leaves nothing worth restoring.
      guard manifest.scene != nil || !manifest.layers.isEmpty
      else
      {
        try? FileManager.default.removeItem(at: leftover.folder)
        return
      }

      let name = manifest.scene.map { URL(fileURLWithPath: $0).lastPathComponent } ?? "an untitled scene"
      let question = manifest.layers.isEmpty ? "Do you want to open it again?" : "Do you want to restore the changes you hadn't saved?"
      let message = "Kraken quit unexpectedly while you were working on \(name). \(question)"

      Lib.Dialogs.choose("Restore your last session?",
                         message: message,
                         yes: "Restore",
                         no: "Discard")
      { restore in
        guard restore
        else
        {
          try? FileManager.default.removeItem(at: leftover.folder)
          return
        }

        Self.restore(leftover, layout, name: name)
      }
    }

    /// Opens the scene again and puts the unsaved changes back into its layers. The scene's files stay untouched until
    /// the next save. The leftover folder is removed only once this kraken holds its own copy of the restored work. The
    /// changes go into the scene's layers before the stage opens, because changing a whole layer under an open stage
    /// makes usd compose the entire scene a second time, which stalls a big scene for as long as opening it did.
    private static func restore(_ leftover: Leftover,
                                _ layout: Layout,
                                name: String)
    {
      let manifest = leftover.manifest
      let folder = leftover.folder
      let url = manifest.scene.map { URL(fileURLWithPath: $0) }.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil }

      // Layers of a saved file are restored before the stage opens. The session layer and an untitled root only exist
      // once the stage does, so they are restored after it opens.
      let early = url == nil ? [] : manifest.layers.filter { $0.role != "session" }
      let late = manifest.layers.filter { url == nil || $0.role == "session" }

      // The current scene is closed first, so the scene's layers open fresh instead of being the ones it already shows.
      layout.replaceStage(with: nil, asking: false)
      { [weak layout] in
        guard let layout else { return }

        layout.onStage
        { [weak layout] _ in
          let prepared = Self.prepareLayers(early,
                                            scene: url?.path,
                                            from: folder)

          DispatchQueue.main.async
          { [weak layout] in
            guard let layout else { return }

            layout.replaceStage(with: url, asking: false)
            { [weak layout] in
              // The prepared layers are kept open until the stage holds them.
              withExtendedLifetime(prepared.held) {}
              guard let layout else { return }

              layout.onStage
              { [weak layout] stage in
                let restored = prepared.restored + Self.restoreLayers(late,
                                                                      from: folder,
                                                                      into: stage)

                DispatchQueue.main.async
                { [weak layout] in
                  guard let layout else { return }

                  Self.finish(layout,
                              restored: restored,
                              name: name,
                              folder: folder)
                }
              }
            }
          }
        }
      }
    }

    /// Layers opened ahead of the stage, with the recovered changes already in them.
    private struct Prepared: @unchecked Sendable
    {
      var held: [Pixar.SdfLayerRefPtr] = []
      var restored = 0
    }

    /// Opens each layer of a saved scene and puts its recovered changes into it, before any stage composes it.
    private nonisolated static func prepareLayers(_ layers: [Manifest.Layer],
                                                  scene: String?,
                                                  from folder: URL) -> Prepared
    {
      var prepared = Prepared()

      for entry in layers
      {
        let identifier = entry.role == "root" ? scene ?? entry.identifier : entry.identifier
        let opened = Pixar.SdfLayer.FindOrOpen(std.string(identifier), Pixar.SdfLayer.FileFormatArguments())

        guard Pixar.HdAkariIsLayer(opened)
        else
        {
          MessageBus.shared.post(.file,
                                 "Couldn't restore \(identifier), the file can't be opened",
                                 level: .error)
          continue
        }

        let file = folder.appendingPathComponent(entry.file).path

        guard Pixar.HdAkariRestoreOpenedLayer(opened, std.string(file))
        else
        {
          MessageBus.shared.post(.file, "Couldn't restore \(identifier)", level: .error)
          continue
        }

        prepared.held.append(opened)
        prepared.restored += 1
      }

      return prepared
    }

    /// Marks the restored scene as unsaved and keeps a copy of it before the leftover folder goes away.
    private static func finish(_ layout: Layout,
                               restored: Int,
                               name: String,
                               folder: URL)
    {
      layout.edited = restored > 0
      layout.status = restored > 0 ? "Restored the unsaved changes to \(name)" : "Opened \(name) again"
      layout.primsChanged()

      guard restored > 0, let recovery = shared
      else
      {
        try? FileManager.default.removeItem(at: folder)
        return
      }

      recovery.copy(recovery.current)
      { try? FileManager.default.removeItem(at: folder) }
    }

    /// Puts each copied layer back into the matching layer of the stage, and returns how many were restored.
    private nonisolated static func restoreLayers(_ layers: [Manifest.Layer],
                                                  from folder: URL,
                                                  into stage: UsdStage) -> Int
    {
      let used = stage.GetUsedLayers(true)
      var restored = 0

      for entry in layers
      {
        let target: SdfLayerHandle? = switch entry.role
        {
          case "root": stage.getRootLayer()
          case "session": stage.GetSessionLayer()
          default: used.first { $0.identifier == entry.identifier }
        }

        guard let target
        else
        {
          MessageBus.shared.post(.file,
                                 "Couldn't restore \(entry.identifier), it isn't part of the scene anymore",
                                 level: .warning)
          continue
        }

        let file = folder.appendingPathComponent(entry.file).path

        if Pixar.HdAkariRestoreLayer(target, std.string(file)) { restored += 1 }
        else { MessageBus.shared.post(.file, "Couldn't restore \(entry.identifier)", level: .error) }
      }

      return restored
    }
  }
}
