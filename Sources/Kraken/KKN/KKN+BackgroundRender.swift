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
  import AkariCore
  import AkariRender
  import AppKit
  import Foundation
  import SwiftCrossUI

  /// Starts the normal app, or a windowless render session with a dock and status bar icon.
  @main
  @MainActor
  enum KrakenEntry
  {
    static func main()
    {
      // Prints or checks the Swift-declared render graph, then exits.
      if let code = Akari.RenderGraph.runCommandLine(CommandLine.arguments) { exit(code) }

      Kraken.Lib.StageManager.raiseOpenFileLimit()

      let args = Kraken.parseArgs()
      let render = args.render
      if render.backgroundWorker
      {
        runBackgroundRenderWorker()
      }

      if render.backgroundMenu
      {
        runBackgroundRenderMenu()
      }

      if args.help
      {
        Console.usage(KrakenArgs.usage)
        exit(0)
      }

      for warning in args.warnings
      {
        Console.warn(warning)
      }

      if args.noFocus || (render.background && render.job == nil) { Kraken.QuietApplication.start() }

      // A wrong flag stops here, before any window opens or a background render relaunches.
      if let first = args.problems.first
      {
        for problem in args.problems
        {
          Console.error(problem.message)
        }
        Console.detail(KrakenArgs.hint)
        exit(first.code)
      }

      if args.scripts.sdk
      {
        do
        {
          let module = try Kraken.ScriptHost.prepareModule()
          Console.success("the script module is built in \(module.path)")
          Console.info("compile a script against it with")
          Console.info(Console.paint("  swiftc script.swift " + (Kraken.ScriptHost.implicitImport + Kraken.ScriptHost.sdkFlags(module))
              .joined(separator: " "), .cyan))
          exit(0)
        }
        catch
        {
          Console.error("\(error)")
          exit(1)
        }
      }

      guard render.background
      else
      {
        Kraken.main()
        return
      }

      guard render.job != nil
      else
      {
        // A background run with scripts and nothing to render runs the scripts and then quits. It stays out of the dock and
        // never comes to the front.
        if !args.scripts.files.isEmpty
        {
          NSApplication.shared.setActivationPolicy(.prohibited)
          Kraken.main()
          return
        }

        Console.error("-b needs -a to render the animation or -f <frame> for one frame", from: .akari)
        Console.detail(KrakenArgs.hint)
        exit(2)
      }

      // macOS only shows an app as running in the background when it is launched through Launch Services, which command
      // line rendering needs.
      if getppid() != 1
      {
        relaunchThroughLaunchServices()
      }

      runBackgroundRender()
    }

    /// Waits on the relaunched app like a batch render, relaying its output and exit status.
    private static func relaunchThroughLaunchServices() -> Never
    {
      let session = URL(filePath: NSTemporaryDirectory()).appendingPathComponent("akari-\(getpid())")
      let output = session.appendingPathExtension("out")
      let status = session.appendingPathExtension("status")
      let menu = session.appendingPathExtension("pid")
      guard mkfifo(output.path, 0o600) == 0
      else
      {
        Console.error("could not start background render: \(String(cString: strerror(errno)))", from: .akari)
        exit(1)
      }

      let configuration = NSWorkspace.OpenConfiguration()
      configuration.arguments = Array(CommandLine.arguments.dropFirst())
      configuration.createsNewApplicationInstance = true
      configuration.activates = false
      configuration.addsToRecentItems = false
      var environment = ProcessInfo.processInfo.environment
      environment["AKARI_CWD"] = FileManager.default.currentDirectoryPath

      // The relaunched render writes through a pipe, so it colors its output when this terminal can show colors.
      if Console.colors { environment["AKARI_COLOR"] = "1" }
      environment["AKARI_OUTPUT"] = output.path
      environment["AKARI_STATUS"] = status.path
      environment["AKARI_PID"] = menu.path
      configuration.environment = environment

      nonisolated(unsafe) var observation: NSKeyValueObservation?
      nonisolated(unsafe) var interrupt: DispatchSourceSignal?
      NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration)
      { app, error in
        guard let app
        else
        {
          Console.error("could not start background render: \(error?.localizedDescription ?? "unknown error")",
                        from: .akari)
          finish(output: output,
                 status: status,
                 code: 1)
        }

        signal(SIGINT, SIG_IGN)
        interrupt = DispatchSource.makeSignalSource(signal: SIGINT, queue: .global())
        interrupt?.setEventHandler
        { @Sendable in
          let running = (try? String(contentsOf: menu, encoding: .utf8)).flatMap { pid_t($0) }
          kill(running ?? app.processIdentifier, SIGTERM)
        }
        interrupt?.resume()

        // The app quits as soon as the menu bar item has the render, and the pipe closes when the render is over. An app
        // that quits before it opens the pipe would leave the reader waiting, so opening it here once lets go of it.
        observation = app.observe(\.isTerminated, options: [.initial])
        { app, _ in
          guard app.isTerminated else { return }
          let pipe = open(output.path, O_WRONLY | O_NONBLOCK)
          if pipe >= 0 { close(pipe) }
        }
      }

      Thread.detachNewThread
      {
        if let fifo = FileHandle(forReadingAtPath: output.path)
        {
          while case let data = fifo.availableData, !data.isEmpty
          {
            try? FileHandle.standardOutput.write(contentsOf: data)
          }
        }

        // A render that ends without leaving a status was stopped from outside.
        unlink(menu.path)
        finish(output: output,
               status: status,
               code: 1)
      }

      _ = (observation, interrupt)
      RunLoop.main.run()
      exit(0)
    }

    private nonisolated static func finish(output: URL,
                                           status: URL,
                                           code: Int32) -> Never
    {
      unlink(output.path)
      let reported = (try? String(contentsOf: status, encoding: .utf8)).flatMap { Int32($0) }
      unlink(status.path)
      exit(reported ?? code)
    }

    private static func runBackgroundRender()
    {
      let environment = ProcessInfo.processInfo.environment
      if let cwd = environment["AKARI_CWD"] { FileManager.default.changeCurrentDirectoryPath(cwd) }
      if let output = environment["AKARI_OUTPUT"]
      {
        signal(SIGPIPE, SIG_IGN)
        freopen(output, "w", stdout)
        dup2(fileno(stdout), STDERR_FILENO)
        setvbuf(stdout,
                nil,
                _IOLBF,
                0)
      }

      let application = NSApplication.shared
      application.setActivationPolicy(.regular)
      application.mainMenu = makeMainMenu(for: application)

      let delegate = BackgroundRenderLauncher()
      application.delegate = delegate
      application.run()
    }

    /// Runs the child process that keeps the render in the menu bar after the dock app has quit.
    private static func runBackgroundRenderMenu() -> Never
    {
      signal(SIGPIPE, SIG_IGN)
      setvbuf(stdout,
              nil,
              _IOLBF,
              0)
      if let path = ProcessInfo.processInfo.environment["AKARI_PID"]
      {
        try? String(getpid()).write(toFile: path,
                                    atomically: true,
                                    encoding: .utf8)
      }

      let application = NSApplication.shared
      application.setActivationPolicy(.accessory)

      let delegate = BackgroundRenderHost()
      application.delegate = delegate
      application.run()
      exit(0)
    }

    /// Runs the child process that the host spawns. It stays in the app's process after a quit.
    private static func runBackgroundRenderWorker() -> Never
    {
      signal(SIGPIPE, SIG_IGN)
      setvbuf(stdout,
              nil,
              _IOLBF,
              0)
      let owner = leaveWithOwner()
      defer { owner?.cancel() }

      let demo = Kraken()
      guard let job = demo.renderJob.pendingJob else { exit(1) }

      signal(SIGTERM, SIG_IGN)
      let renderer = demo.renderJob.renderer
      let terminate = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .global())
      terminate.setEventHandler { @Sendable in renderer.cancel() }
      terminate.resume()

      exit(demo.renderJob.renderInBackground(job) == .finished ? 0 : 1)
    }

    /// Ends this process as soon as the app that wants its pictures is gone. A render of its own has no owner and goes
    /// on. It leaves without the closing work, since the folders it would write to can be gone by then too.
    private static func leaveWithOwner() -> DispatchSourceProcess?
    {
      guard let owner = ProcessInfo.processInfo.environment["AKARI_OWNER"].flatMap({ pid_t($0) }) else { return nil }

      let watch = DispatchSource.makeProcessSource(identifier: owner,
                                                   eventMask: .exit,
                                                   queue: .global(qos: .userInteractive))
      watch.setEventHandler { @Sendable in _exit(0) }
      watch.resume()

      // the owner can be gone before the watch starts
      if getppid() != owner { _exit(0) }

      return watch
    }

    private static func makeMainMenu(for application: NSApplication) -> NSMenu
    {
      let mainMenu = NSMenu()
      let appMenuItem = NSMenuItem(title: ProcessInfo.processInfo.processName,
                                   action: nil,
                                   keyEquivalent: "")
      let appMenu = NSMenu()
      let quit = NSMenuItem(title: "Quit Kraken",
                            action: #selector(NSApplication.terminate(_:)),
                            keyEquivalent: "q")
      quit.target = application
      appMenu.addItem(quit)
      appMenuItem.submenu = appMenu
      mainMenu.addItem(appMenuItem)
      return mainMenu
    }
  }

  /// Puts the app in the dock, hands the render to the menu bar item's process, and quits. macOS then shows Kraken as
  /// running in the background, and a click on its icon opens it normally beside the render.
  @MainActor
  private final class BackgroundRenderLauncher: NSObject, NSApplicationDelegate
  {
    func applicationDidFinishLaunching(_: Notification)
    {
      let menu = Process()
      menu.executableURL = Bundle.main.executableURL
      menu.arguments = Array(CommandLine.arguments.dropFirst()) + ["--akari-background-menu"]
      do
      {
        try menu.run()
      }
      catch
      {
        Console.error("could not start render: \(error)", from: .akari)
        if let path = ProcessInfo.processInfo.environment["AKARI_STATUS"]
        {
          try? "1".write(toFile: path,
                         atomically: true,
                         encoding: .utf8)
        }
      }

      // The dock needs a moment to show the icon, or it has nothing to mark as running in the background.
      DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { NSApplication.shared.terminate(nil) }
    }
  }

  /// Shows a background render in the menu bar while a child process renders it.
  @MainActor
  private final class BackgroundRenderHost: NSObject, NSApplicationDelegate
  {
    private let worker = Process()
    private var pendingOutput = Data()
    private var terminate: DispatchSourceSignal?
    private var statusItem: NSStatusItem!
    private let headline = NSMenuItem()
    private let detail = NSMenuItem()
    private var cancelMenuItem: NSMenuItem!
    private var progress: RenderProgressWindow!
    private var report = Kraken.RenderReport(scene: "Render")
    private var clock: Timer?
    private var failure: String?
    private var cancelRequested = false
    private var opening = false
    private var settled = false

    func applicationDidFinishLaunching(_: Notification)
    {
      let scene = Kraken.parseArgs().scene.map { URL(filePath: $0).deletingPathExtension().lastPathComponent }
      report = Kraken.RenderReport(scene: scene ?? "Untitled")
      let preview = URL(filePath: NSTemporaryDirectory()).appendingPathComponent("akari-preview-\(getpid())")
      progress = RenderProgressWindow(report: report, file: preview)
      progress.onCancel = { [weak self] in self?.cancelRender(nil) }
      progress.onClose = { [weak self] in self?.leaveWhenDone() }
      makeStatusItem()
      refresh()
      takeOver()

      signal(SIGTERM, SIG_IGN)
      terminate = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
      terminate?.setEventHandler { [weak self] in self?.cancelRender(nil) }
      terminate?.resume()

      let output = Pipe()
      worker.executableURL = Bundle.main.executableURL
      worker.arguments = CommandLine.arguments.dropFirst().filter { $0 != "--akari-background-menu" } + ["--akari-background-worker"]
      var environment = ProcessInfo.processInfo.environment
      environment["AKARI_PREVIEW"] = preview.path
      worker.environment = environment
      worker.standardOutput = output
      worker.standardError = output
      output.fileHandleForReading.readabilityHandler =
      { [weak self] handle in
        let data = handle.availableData
        guard !data.isEmpty
        else
        {
          // A closed pipe is always ready to read, so this would be called over and over while the window stays open.
          handle.readabilityHandler = nil
          return
        }
        DispatchQueue.main.async { self?.relay(data) }
      }

      worker.terminationHandler =
      { [weak self] worker in
        DispatchQueue.main.async { self?.finish(worker.terminationStatus) }
      }

      do
      {
        try worker.run()
        cancelMenuItem.isEnabled = true

        // The time left counts down and the picture clears up between the lines the worker prints.
        let clock = Timer(timeInterval: 0.25, repeats: true)
        { [weak self] _ in
          MainActor.assumeIsolated { self?.refresh() }
        }
        RunLoop.main.add(clock, forMode: .common)
        self.clock = clock
      }
      catch
      {
        Console.error("could not start render: \(error)", from: .akari)
        finish(1)
      }
    }

    /// Told by a render to the ones before it when it starts.
    private static let began = Notification.Name("foundation.wabi.kraken.render.began")
    /// The answer of a finished render whose window is still open, which holds where that window stands.
    private static let handedOver = Notification.Name("foundation.wabi.kraken.render.handedOver")

    /// Keeps one window for renders that follow each other, such as a batch from a script. A finished render gives its
    /// window's place to the one that starts after it.
    private func takeOver()
    {
      let center = DistributedNotificationCenter.default()
      let mine = String(getpid())
      center.addObserver(forName: Self.began,
                         object: nil,
                         queue: .main)
      { [weak self] news in
        guard let other = news.object as? String, other != mine else { return }
        MainActor.assumeIsolated { self?.handOver(to: other) }
      }
      center.addObserver(forName: Self.handedOver,
                         object: mine,
                         queue: .main)
      { [weak self] news in
        guard let x = (news.userInfo?["x"] as? String).flatMap(Double.init),
              let y = (news.userInfo?["y"] as? String).flatMap(Double.init) else { return }
        MainActor.assumeIsolated { self?.progress.show(at: NSPoint(x: x, y: y)) }
      }
      center.postNotificationName(Self.began,
                                  object: mine,
                                  userInfo: nil,
                                  deliverImmediately: true)
    }

    /// A render that failed keeps its window, so that the reason can still be read.
    private func handOver(to other: String)
    {
      guard report.phase == .finished || report.phase == .cancelled, progress.isVisible else { return }

      let corner = progress.corner
      DistributedNotificationCenter.default().postNotificationName(Self.handedOver,
                                                                   object: other,
                                                                   userInfo: [
                                                                     "x": "\(corner.x)",
                                                                     "y": "\(corner.y)",
                                                                   ],
                                                                   deliverImmediately: true)
      progress.close()
    }

    /// Quitting this process means that macOS or the user wants the background work to stop.
    func applicationWillTerminate(_: Notification)
    {
      if worker.isRunning { worker.terminate() }
      progress.cleanUp()
    }

    /// Opening Kraken from the dock or the Finder reaches this process first, because it already runs from the same app.
    func applicationShouldHandleReopen(_: NSApplication,
                                       hasVisibleWindows _: Bool) -> Bool
    {
      openKraken(nil)
      return false
    }

    /// Brings the open Kraken forward, or opens one beside the render.
    @objc private func openKraken(_: Any?)
    {
      let running = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
      if let app = running.first(where: { $0.activationPolicy == .regular && !$0.isTerminated })
      {
        app.activate()
        return
      }

      guard !opening else { return }
      opening = true
      let configuration = NSWorkspace.OpenConfiguration()
      configuration.createsNewApplicationInstance = true
      NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration)
      { [weak self] _, error in
        if let error { Console.error("could not open Kraken: \(error.localizedDescription)", from: .akari) }
        DispatchQueue.main.async { self?.opening = false }
      }
    }

    /// The wabi logo from `Branding/Akari.icon`, as a menu bar template image.
    private static let orca: NSImage? =
    {
      let svg = #"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 34 50"><path fill-rule="evenodd" d="m4.87,33.98S1.37,31.13.3,24.1c-.31-2.73.01-5.38,1.02-7.94,1.15-2.93,2.99-5.33,5.51-7.22.5-.38,1.05-.69,1.46-1.18.6-.71.79-1.52.68-2.42-.09-.68-.33-1.3-.59-1.92-.16-.39-.34-.77-.39-1.19-.1-.79.33-1.48,1.07-1.77.78-.31,1.59-.3,2.4-.17,1.26.21,2.48.59,3.67,1.04,2.19.81,4.27,1.85,6.25,3.09,2.3,1.44,4.41,3.11,6.27,5.1,1.34,1.44,2.51,3,3.44,4.73,1.81,3.37,2.41,6.95,1.76,10.73-.23,1.32-.62,2.58-1.3,3.74-1.22,2.09-3.05,3.12-5.46,3.16-1.32.02-2.55-.3-3.75-.81-1.13-.48-2.21-1.05-3.26-1.67-1.17-.69-9.85-6.99-12.05-7.47-1.8.32-3.36.8-4.12,2.47-3.46,3.39,1.97,9.55,1.97,9.55h0Zm17.95-8.31c0-.82-.98-1.62-1.82-1.49-.66.11-.99.67-.76,1.3.23.63.88,1.1,1.55,1.11.59.01,1.03-.38,1.03-.92h0Z"/><path fill-rule="evenodd" d="m21.49,33.4c.27-.15-7.4,8.63-16.65.59-2.3-2-6.77-12.09.52-12.29,4.64-.13,11.83,6.48,11.83,6.48-2.9-1.96-8.72-5.94-12.24-2.8-4.78,4.27,2.44,15.66,16.53,8.02h0Z"/><path fill-rule="evenodd" d="m14.91,35.81c1.07-.31,2.07-.81,3.09-1.24,1.07-.46,2.15-.9,3.3-1.14.71-.15,1.49-.14,1.99.01-.56.82-1.03,1.68-1.56,2.52-.21.34-.46.66-.73.95-1.19,1.26-2.65,1.79-4.28,1.81-.41,0-.83,0-1.32,0,.73.15,1.38.31,2.01.55,1.59.6,2.53,1.76,2.92,3.38.42,1.77.69,3.57,1.15,5.34.14.55.27,1.1.46,1.63.05.13.05.18-.12.16-1.76-.24-3.47-.66-5.02-1.56-1.39-.8-2.48-1.92-3.33-3.28-.8-1.27-1.36-2.65-1.97-4.01-.32-.71-.53-1.29-.95-1.92-.45-.68-1.06-1.25-1.75-1.7-2.84-1.82-4.47-3.89-4.52-3.94,0,0,2.96,3.58,8.5,3.04.73-.15,1.46-.3,2.15-.6h0Z"/></svg>"#
      let image = NSImage(data: Data(svg.utf8))
      image?.size = NSSize(width: 18 * 34 / 50, height: 18)
      image?.isTemplate = true
      return image
    }()

    private func makeStatusItem()
    {
      let menu = NSMenu()
      menu.autoenablesItems = false
      menu.addItem(headline)
      menu.addItem(detail)
      headline.isEnabled = false
      detail.isEnabled = false
      menu.addItem(.separator())

      let showProgress = NSMenuItem(title: "Show Render Progress",
                                    action: #selector(showProgress(_:)),
                                    keyEquivalent: "")
      showProgress.target = self
      menu.addItem(showProgress)

      let open = NSMenuItem(title: "Open Kraken",
                            action: #selector(openKraken(_:)),
                            keyEquivalent: "")
      open.target = self
      menu.addItem(open)
      menu.addItem(.separator())

      let cancel = NSMenuItem(title: "Cancel Render",
                              action: #selector(cancelRender(_:)),
                              keyEquivalent: "")
      cancel.target = self
      cancel.isEnabled = false
      cancelMenuItem = cancel
      menu.addItem(cancel)

      statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
      statusItem.button?.image = Self.orca
      statusItem.button?.imagePosition = .imageLeading
      statusItem.button?.font = .monospacedDigitSystemFont(ofSize: NSFont.menuBarFont(ofSize: 0).pointSize,
                                                           weight: .regular)
      statusItem.menu = menu
    }

    @objc private func cancelRender(_: Any?)
    {
      guard worker.isRunning, !cancelRequested else { return }
      cancelRequested = true
      cancelMenuItem.isEnabled = false
      report.enter(.stopping)
      refresh()
      worker.terminate()
    }

    @objc private func showProgress(_: Any?)
    {
      progress.show()
    }

    /// Writes the report into the menu bar and the progress window.
    private func refresh()
    {
      let parts = [
        report.phase == .rendering ? report.title : report.detail,
        report.time,
      ].filter { !$0.isEmpty }
      headline.title = report.phase == .rendering ? "Rendering \(report.scene)" : "\(report.title) \(report.scene)"
      detail.title = parts.joined(separator: ", ")
      detail.isHidden = parts.isEmpty
      statusItem?.button?.title = report.phase == .preparing ? "" : " " + report.percent
      statusItem?.button?.toolTip = headline.title
      progress.update(report)
    }

    /// Forwards the worker's output, keeping its news for the menu bar and the window.
    private func relay(_ data: Data)
    {
      pendingOutput.append(data)
      guard let end = pendingOutput.lastIndex(of: UInt8(ascii: "\n")) else { return }
      let lines = String(decoding: pendingOutput[...end], as: UTF8.self).split(separator: "\n")
      pendingOutput.removeSubrange(...end)

      var forwarded = ""
      for line in lines
      {
        let (tick, text) = Kraken.RenderTick.read(line)
        if let tick { report.take(tick) }
        if tick != nil, text.isEmpty { continue }

        forwarded += text + "\n"
        if let reason = text.range(of: "render failed: ") { failure = String(text[reason.upperBound...]) }
      }

      try? FileHandle.standardOutput.write(contentsOf: Data(forwarded.utf8))
    }

    private func finish(_ status: Int32)
    {
      try? FileHandle.standardOutput.write(contentsOf: pendingOutput)
      pendingOutput.removeAll()
      if let path = ProcessInfo.processInfo.environment["AKARI_STATUS"]
      {
        try? String(cancelRequested ? 130 : status).write(toFile: path,
                                                          atomically: true,
                                                          encoding: .utf8)
      }

      // The command line waits for this pipe to close, and the window may stay open for longer than that.
      freopen("/dev/null", "w", stdout)
      dup2(fileno(stdout), STDERR_FILENO)

      clock?.invalidate()
      cancelMenuItem.isEnabled = false
      report.enter(cancelRequested ? .cancelled : status == 0 ? .finished : .failed(failure))
      refresh()
      DispatchQueue.main.asyncAfter(deadline: .now() + 2)
      { [weak self] in
        guard let self else { return }
        settled = true
        NSStatusBar.system.removeStatusItem(statusItem)
        leaveWhenDone()
      }
    }

    /// Quits once the render is over and nobody has its window open.
    private func leaveWhenDone()
    {
      DispatchQueue.main.async
      { [weak self] in
        guard let self, settled, !progress.isVisible else { return }
        NSApplication.shared.terminate(nil)
      }
    }
  }
#endif
