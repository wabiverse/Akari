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
import protocol SwiftCrossUI.ObservableObject
import class SwiftCrossUI.Published
#if os(macOS)
  import AppKit
#endif

extension Kraken
{
  /// Edits the swift script that plays a stage and runs it against the live game. A stage's script sits beside it with
  /// the same name, so Shots.usda plays with Shots.swift. The editor follows the open stage, and running saves the
  /// script, compiles it against the kraken module and plays the game it drives. Stopping the game ends the script's
  /// game.run, so the script finishes with it.
  @MainActor
  final class ScriptEditor: ObservableObject
  {
    enum Phase: Equatable
    {
      case idle
      case starting
      case ready
      case running
      case failed(String)
    }

    @Published private(set) var phase = Phase.idle
    /// The script on disk, or nil until a stage or the open panel gives it a place.
    @Published private(set) var file: URL?
    /// Whether the text has changed since it was last saved or opened.
    @Published private(set) var edited = false

    private(set) var text = ""
    let language = SwiftLanguageServer()
    /// Called when the editor puts a whole new text in place, so the view takes it.
    var onText: (String) -> Void = { _ in }
    /// The stage the script belongs to, so another stage brings its own script.
    private var stage: URL?
    private weak var layout: Layout?

    /// Starts the language server once and opens the script of the open stage.
    func start(layout: Layout)
    {
      self.layout = layout
      follow(layout.sceneURL)
      guard phase == .idle else { return }

      phase = .starting
      Task
      {
        do
        {
          let (tools, module) = try await Task.detached(priority: .userInitiated)
          { () throws -> (ScriptHost.Toolchain, URL) in
            try (ScriptHost.toolchain(), ScriptHost.prepareModule())
          }.value

          language.start(module: module,
                         toolchain: tools,
                         folder: "Script")
          language.update(text)
          if phase == .starting { phase = .ready }
        }
        catch
        {
          phase = .failed("\(error)")
        }
      }
    }

    func stop()
    {
      language.stop()
      phase = .idle
    }

    /// Opens the script beside a stage, or a starter script that saves beside it.
    func follow(_ scene: URL?)
    {
      guard scene != stage, !edited else { return }

      stage = scene
      guard let scene
      else
      {
        put(Self.starter, at: nil)
        return
      }

      let beside = scene.deletingPathExtension().appendingPathExtension("swift")
      if let saved = try? String(contentsOf: beside, encoding: .utf8)
      {
        put(saved, at: beside)
      }
      else
      {
        // Running saves it beside the stage, and until then another stage can take its place.
        put(Self.starter, at: beside)
      }
    }

    /// Takes what was typed and hands it to the language server.
    func changed(_ text: String)
    {
      guard text != self.text else { return }

      self.text = text
      edited = true
      language.update(text)
    }

    /// Writes the script where it lives, asking where to put it first when it has no place yet. `done` runs once it is
    /// written.
    func save(then done: @escaping @MainActor () -> Void = {})
    {
      #if os(macOS)
        guard file != nil else { return askWhere(then: done) }
      #endif
      if write() { done() }
    }

    #if os(macOS)
      private func askWhere(then done: @escaping @MainActor () -> Void)
      {
        let request = FileRequest("Save Script",
                                  action: "Save As",
                                  goal: .save("Game.swift"),
                                  filter: .scripts,
                                  folder: layout?.sceneURL?.deletingLastPathComponent(),
                                  ending: "swift")
        FileBrowser.askOne(request)
        { [weak self] url in
          self?.file = url
          if self?.write() == true { done() }
        }
      }
    #endif

    /// Returns whether the script is on disk the way it reads here.
    private func write() -> Bool
    {
      guard let file else { return false }

      // A showcase's script runs from the app as it is, and an edited one goes with the user's own copy of the scene.
      if Lib.StageManager.isShipped(file.standardizedFileURL.path)
      {
        if edited { saveCopy() }
        return !edited
      }

      do
      {
        try Data(text.utf8).write(to: file, options: .atomic)
        edited = false
        return true
      }
      catch
      {
        layout?.status = "Couldn't save \(file.lastPathComponent): \(error.localizedDescription)"
        return false
      }
    }

    /// Asks where the user's copy of a showcase goes, and writes the script beside it.
    private func saveCopy()
    {
      guard let layout else { return }

      layout.status = "Showcases stay as they are, so save a copy of the scene to keep the script"
      layout.askSaveAs
      { [weak self, weak layout] in
        guard let self, let scene = layout?.sceneURL, layout?.isShowcase == false else { return }

        stage = scene
        file = scene.deletingPathExtension().appendingPathExtension("swift")
        save()
      }
    }

    /// Shows a script in place of this one.
    func open(_ url: URL)
    {
      if let saved = try? String(contentsOf: url, encoding: .utf8) { put(saved, at: url) }
    }

    #if os(macOS)
      /// Opens another script in place of this one.
      func choose()
      {
        let request = FileRequest("Open Script",
                                  action: "Open",
                                  filter: .scripts,
                                  folder: file?.deletingLastPathComponent())
        FileBrowser.askOne(request) { [weak self] in self?.openWithStage($0) }
      }

      private func openWithStage(_ url: URL)
      {
        guard let saved = try? String(contentsOf: url, encoding: .utf8) else { return }

        put(saved, at: url)

        // A script beside a stage with the same name brings that stage up with it.
        guard let layout, let paired = ScriptHost.stage(of: url) else { return }

        stage = paired
        ScriptHost.openStage(of: url,
                             layout: layout) {}
      }
    #endif

    /// Saves the script and runs it, which plays the game it drives.
    func run()
    {
      guard phase != .running else { return }

      save { [weak self] in self?.runSaved() }
    }

    private func runSaved()
    {
      guard let layout, phase != .running, let file else { return }

      phase = .running
      ScriptHost.run([file], layout: layout)
      { [weak self] _ in
        self?.phase = .ready
      }
    }

    /// Stops the game, and the script with it, even a script that loops without a game.
    func halt()
    {
      layout?.game.stop()
      ScriptHost.stopScripts()
    }

    private func put(_ text: String,
                     at url: URL?)
    {
      self.text = text
      file = url
      edited = false
      language.update(text)
      onText(text)
    }

    /// What a stage without a script starts with: a behavior for prims to name, and the loop that runs it.
    static let starter = """
      /// Runs every prim whose akari:game:behavior is "Spinner".
      final class Spinner: Behavior
      {
        let entity: Entity

        init(_ entity: Entity)
        {
          self.entity = entity
        }

        func update(_ frame: Frame)
        {
          entity.rotation.y += entity.setting("speed", 90) * frame.delta
        }
      }

      game.register(Spinner.self)
      game.run
      { frame in
        if frame.wasPressed(.enter) { print("frame \\(frame.number) at \\(frame.time) seconds") }
      }

      """
  }
}
