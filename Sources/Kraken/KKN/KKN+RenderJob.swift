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
import HdAkari
import OpenUSDKit
import protocol SwiftCrossUI.ObservableObject
import class SwiftCrossUI.Published

extension Kraken
{
  /// A camera that an output can render through.
  struct CameraChoice: Equatable, CustomStringConvertible
  {
    /// `nil` is the viewport's own view.
    let path: String?

    static let viewport = CameraChoice(path: nil)

    var description: String
    {
      path.map { String($0.split(separator: "/").last ?? Substring($0)) } ?? "Viewport"
    }
  }

  /// The frame rate menu, where each rate is `fps / base`.
  enum FrameRate: Equatable, CaseIterable, CustomStringConvertible
  {
    case fps23_98
    case fps24
    case fps25
    case fps29_97
    case fps30
    case fps50
    case fps59_94
    case fps60
    case fps120
    case fps240
    case custom

    var rate: (fps: Int, base: Double)?
    {
      switch self
      {
        case .fps23_98: (24, 1.001)
        case .fps24: (24, 1)
        case .fps25: (25, 1)
        case .fps29_97: (30, 1.001)
        case .fps30: (30, 1)
        case .fps50: (50, 1)
        case .fps59_94: (60, 1.001)
        case .fps60: (60, 1)
        case .fps120: (120, 1)
        case .fps240: (240, 1)
        case .custom: nil
      }
    }

    var description: String
    {
      switch self
      {
        case .fps23_98: "23.98 fps"
        case .fps29_97: "29.97 fps"
        case .fps59_94: "59.94 fps"
        case .custom: "Custom"
        default: "\(rate?.fps ?? 0) fps"
      }
    }

    static func preset(fps: Int,
                       base: Double) -> FrameRate?
    {
      allCases.first { $0.rate.map { $0.fps == fps && abs($0.base - base) < 1e-6 } ?? false }
    }
  }

  /// A flag that the main thread sets and the frame queue reads.
  final class Watched: @unchecked Sendable
  {
    private let lock = NSLock()
    private var on = false

    var value: Bool
    {
      lock.withLock { on }
    }

    func set(_ on: Bool)
    {
      lock.withLock { self.on = on }
    }
  }

  /// How fast the viewport plays the animation relative to the stage's own rate, for looking at motion slowed down.
  enum PlaybackSpeed: Double, CaseIterable, CustomStringConvertible
  {
    case tenth = 0.1
    case quarter = 0.25
    case half = 0.5
    case threeQuarters = 0.75
    case normal = 1
    case double = 2

    var description: String
    {
      switch self
      {
        case .tenth: "0.1×"
        case .quarter: "0.25×"
        case .half: "0.5×"
        case .threeQuarters: "0.75×"
        case .normal: "Normal"
        case .double: "2×"
      }
    }
  }

  /// Final renders with their output properties, the running job, and its result.
  @MainActor
  final class RenderJob: ObservableObject
  {
    @Published var resolutionX: Int
    {
      didSet { syncAspect() }
    }

    @Published var resolutionY: Int
    {
      didSet { syncAspect() }
    }

    @Published var percentage: Int
    {
      didSet { syncAspect() }
    }

    @Published var frameStart: Int
    {
      didSet
      {
        syncPlayback()
        timelineChanged()
      }
    }

    @Published var frameEnd: Int
    {
      didSet
      {
        syncPlayback()
        timelineChanged()
      }
    }

    @Published var frameStep: Int

    @Published var fps: Int
    {
      didSet
      {
        syncPlayback()
        timelineChanged()
      }
    }

    @Published var fpsBase: Double
    {
      didSet
      {
        syncPlayback()
        timelineChanged()
      }
    }

    /// True while the job reads the range and rate from a newly opened stage, so that reading them doesn't count as an
    /// edit.
    private var adopting = false

    @Published var customFrameRate: Bool

    /// The viewport's playback speed, where 1 is the stage's own rate. It never touches the scene or a render.
    @Published var playbackSpeed = 1.0
    {
      didSet { playback.speed = playbackSpeed }
    }

    @Published var camera: CameraChoice?
    {
      didSet { fitResolution() }
    }

    /// Whether the render takes on the camera's shape instead of the size the stage or the command line gave.
    private var resolutionFollowsCamera = true

    @Published var path: String
    @Published var format: OutputFormat?
    @Published var colorMode: ColorMode?
    @Published var colorDepth: ColorDepth?
    @Published var fileExtensions: Bool
    @Published var overwrite: Bool
    @Published var placeholders: Bool
    @Published var audio: Bool

    @Published var progress: Akari.FinalRender.Progress?
    /// The frame the render view shows, live while its samples add up and complete once they have.
    @Published var result: Akari.FinalRender.Image?
    {
      didSet { resultStamp += 1 }
    }

    /// Counts the pictures, so the view can tell a new one without comparing pixels.
    private(set) var resultStamp = 0
    var shownFrame: Int?

    /// The size of the frames in this job, which the resolution fields may have moved on from.
    private(set) var resultSize = CGSize(width: 1, height: 1)

    @Published var showsResult = false
    {
      didSet { watched.set(showsResult) }
    }

    /// Read on the frame queue, which only makes live pictures while the render view is open.
    let watched = Watched()
    @Published var message: String?
    @Published var lookingThrough = false
    @Published var showsPassepartout = false

    @Published var cameras: [CameraChoice]

    /// What each output property resets to.
    nonisolated static let factory = OutputSettings()

    /// Where frames are written until another path is picked.
    let defaultPath: String

    /// The camera the scene renders through until another is picked.
    var defaultCamera: CameraChoice
    {
      Self.renderCamera(renderer.stageInfo) ?? cameras.first { $0 != .viewport } ?? .viewport
    }

    let renderer: Akari.FinalRender
    let cameraView: Akari.CameraView
    let playback: Akari.Playback
    var soundtrack: String?
    var savesSingleFrameOnCompletion: Bool

    var pendingJob: Akari.FinalRender.Job?
    var keyMonitor: Any?

    init(renderer: Akari.FinalRender,
         cameraView: Akari.CameraView,
         playback: Akari.Playback,
         defaultPath: String,
         arguments: KrakenArgs.Render)
    {
      self.renderer = renderer
      self.cameraView = cameraView
      self.playback = playback
      self.defaultPath = defaultPath
      savesSingleFrameOnCompletion = arguments.background

      // A modifier can be left out of the viewport or out of a render, so the stacks evaluate again either way.
      renderer.onRenderStage =
      { stage, time, render in Kraken.Modifiers.syncAll(stage,
                                                        time,
                                                        render: render) }
      renderer.onFrameTime = { stage, time in Kraken.Modifiers.follow(stage, time) }
      renderer.onSampleTime = { stage, time in Kraken.Modifiers.followInstances(stage, time) }

      let info = renderer.stageInfo
      let stageCameras = info.cameras.map { CameraChoice(path: String($0)) }
      cameras = [.viewport] + stageCameras
      let track = String(info.soundtrack)
      soundtrack = track.isEmpty ? nil : track

      let defaults = OutputSettings()
      let animated = renderer.hasAuthoredTimeCodeRange
      // The stage's render settings size the image unless the command line does.
      let authored = info.renderWidth > 0 && info.renderHeight > 0
      resolutionX = arguments.resolution?.width ?? (authored ? Int(info.renderWidth) : defaults.resolutionX)
      resolutionY = arguments.resolution?.height ?? (authored ? Int(info.renderHeight) : defaults.resolutionY)
      percentage = arguments.percentage ?? defaults.percentage
      frameStart = arguments.frameStart ?? (animated ? Int(info.startTimeCode.rounded()) : defaults.frameStart)
      frameEnd = arguments.frameEnd ?? (animated ? Int(info.endTimeCode.rounded()) : defaults.frameEnd)
      frameStep = arguments.frameStep ?? defaults.frameStep

      let rate = arguments.frameRate ?? (info.framesPerSecond > 0 ? info.framesPerSecond : defaults.frameRate)
      let rounded = max(Int(rate.rounded()), 1)
      let base = abs(Double(rounded) / rate - 1) < 1e-6 ? 1 : Double(rounded) / rate
      fps = rounded
      fpsBase = base
      customFrameRate = FrameRate.preset(fps: rounded, base: base) == nil

      if let path = arguments.camera
      {
        camera = path.lowercased() == "viewport" ? .viewport : CameraChoice(path: path)
      }
      else
      {
        camera = Self.renderCamera(info) ?? stageCameras.first ?? .viewport
      }

      path = arguments.path ?? defaultPath
      format = arguments.format ?? defaults.format
      colorMode = defaults.colorMode
      colorDepth = arguments.colorDepth ?? defaults.colorDepth
      fileExtensions = defaults.fileExtensions
      overwrite = defaults.overwrite
      placeholders = defaults.placeholders
      audio = defaults.audio
      pendingJob = arguments.job

      if let samples = arguments.samples
      {
        renderer.akari?.settings.renderSamples = max(samples, 1)
      }

      if !arguments.background { installKeyMonitor() }
      resolutionFollowsCamera = arguments.resolution == nil && !authored
      fitResolution()
      syncAspect()
      syncPlayback()

      cameraView.onArrive = { [weak self] in self?.showsPassepartout = self?.lookingThrough == true }
      cameraView.onLeave =
      { [weak self] in
        self?.lookingThrough = false
        self?.showsPassepartout = false
      }

      if arguments.camera != nil
        || Self.renderCamera(info) != nil,
        !arguments.background
      {
        lookThrough(camera)
      }
    }

    private static func renderCamera(_ info: Pixar.HdAkariStageInfo) -> CameraChoice?
    {
      let path = String(info.renderCamera)
      return path.isEmpty ? nil : CameraChoice(path: path)
    }

    /// Takes on a newly opened scene's cameras, frame range and rate, and looks through its render camera.
    func adoptStage()
    {
      adopting = true
      timelineEdited = false
      defer { adopting = false }

      renderer.adoptStage()
      cameraView.adoptStage()
      lookingThrough = false
      showsPassepartout = false

      let info = renderer.stageInfo
      let stageCameras = info.cameras.map { CameraChoice(path: String($0)) }
      cameras = [.viewport] + stageCameras
      let track = String(info.soundtrack)
      soundtrack = track.isEmpty ? nil : track

      let defaults = OutputSettings()
      resolutionFollowsCamera = info.renderWidth <= 0 || info.renderHeight <= 0
      if !resolutionFollowsCamera
      {
        resolutionX = Int(info.renderWidth)
        resolutionY = Int(info.renderHeight)
      }

      let animated = renderer.hasAuthoredTimeCodeRange
      frameStart = animated ? Int(info.startTimeCode.rounded()) : defaults.frameStart
      frameEnd = animated ? Int(info.endTimeCode.rounded()) : defaults.frameEnd

      let rate = info.framesPerSecond > 0 ? info.framesPerSecond : defaults.frameRate
      let rounded = max(Int(rate.rounded()), 1)
      let base = abs(Double(rounded) / rate - 1) < 1e-6 ? 1 : Double(rounded) / rate
      fps = rounded
      fpsBase = base
      customFrameRate = FrameRate.preset(fps: rounded, base: base) == nil

      let render = Self.renderCamera(info)
      camera = render ?? stageCameras.first ?? .viewport
      lookThrough(render ?? .viewport)
    }

    /// The output properties as the renderer takes them.
    var output: OutputSettings
    {
      var output = OutputSettings()
      output.resolutionX = max(resolutionX, 1)
      output.resolutionY = max(resolutionY, 1)
      output.percentage = max(percentage, 1)
      output.frameStart = frameStart
      output.frameEnd = max(frameEnd, frameStart)
      output.frameStep = max(frameStep, 1)
      output.frameRate = fpsBase > 0 ? Double(max(fps, 1)) / fpsBase : 24
      output.timeCodesPerSecond = renderer.stageInfo.timeCodesPerSecond > 0 ? renderer.stageInfo.timeCodesPerSecond : output.frameRate
      output.cameraPath = camera?.path
      output.path = path
      output.format = format ?? .png
      output.colorMode = colorMode ?? .rgba
      output.colorDepth = colorDepth ?? .eight
      output.fileExtensions = fileExtensions
      output.overwrite = overwrite
      output.placeholders = placeholders
      output.audio = audio
      return output
    }

    /// The render frame's width over its height.
    var aspect: Double
    {
      let size = output.pixelSize
      return Double(size.width) / Double(size.height)
    }

    var isRendering: Bool
    {
      renderer.isRunning || progress?.status.isActive == true
    }

    /// The frame the viewport is on, which render image renders.
    var currentFrame: Int
    {
      Int(playback.frame.rounded(.down))
    }

    func renderImage()
    {
      start(.image(frame: currentFrame))
    }

    func renderAnimation()
    {
      start(.animation)
    }

    /// Starts a job that the command line asked for once the window is up.
    func startPendingJob()
    {
      guard let job = pendingJob else { return }

      pendingJob = nil
      start(job)
    }

    func start(_ job: Akari.FinalRender.Job)
    {
      guard !isRendering else { return }

      playback.pause()
      message = nil
      shownFrame = nil
      let size = output.pixelSize
      resultSize = CGSize(width: size.width, height: size.height)
      showsResult = true
      let watched = watched
      renderer.preview = .init(width: 1920,
                               wanted: { watched.value },
                               show: { [weak self] image in DispatchQueue.main.async { self?.result = image } })
      let started = renderer.start(job, output: output)
      { [weak self] progress in
        self?.show(progress)
      }

      if !started { message = "a render is already running" }
    }

    /// Looks the viewport through `choice`, or through its own view for `.viewport`.
    func lookThrough(_ choice: CameraChoice?)
    {
      cameraView.look(through: choice?.path)
      lookingThrough = choice?.path != nil
      showsPassepartout = false
    }

    /// Numpad 0 toggles in and out of the scene camera's view.
    func toggleCameraView()
    {
      lookThrough(lookingThrough ? .viewport : camera)
    }

    /// Makes the timeline play the output's frame range at its frame rate.
    private func syncPlayback()
    {
      playback.range = Double(frameStart) ... Double(max(frameEnd, frameStart))
      playback.frameRate = output.frameRate
    }

    /// Becomes true once the user changes the range or rate, and from then on every save writes them into the scene.
    private(set) var timelineEdited = false

    /// Called when the user changes the range or rate, which leaves the scene with unsaved changes.
    var onTimelineEdit: (@MainActor (String) -> Void)?

    /// The range and rate that a save writes into the scene, or nil when the user hasn't changed them.
    var timelineToSave: Kraken.Authoring.Timeline?
    {
      guard timelineEdited else { return nil }

      return Kraken.Authoring.Timeline(start: Double(frameStart),
                                       end: Double(max(frameEnd, frameStart)),
                                       rate: output.frameRate)
    }

    /// Follows an edit to the stage's time codes per second.
    func adoptTimeCodes(_ perSecond: Double)
    {
      renderer.adoptStage()
      playback.timeCodesPerSecond = perSecond
    }

    /// Records a change to the range or rate. The live stage gets them when the scene is saved, so typing a new rate or
    /// dragging the range never edits the stage once for every step.
    private func timelineChanged()
    {
      guard !adopting else { return }

      timelineEdited = true

      let rate = output.frameRate
      let shown = rate == rate.rounded() ? String(Int(rate)) : String(format: "%.3f", rate)
      onTimelineEdit?("Frame range \(frameStart) to \(max(frameEnd, frameStart)) at \(shown) fps")
    }

    /// Shapes the render like the camera's aperture, keeping its longer side.
    private func fitResolution()
    {
      guard resolutionFollowsCamera, let path = camera?.path, let aspect = renderer.apertureAspect(of: path) else { return }

      // Movie encoders want even sizes.
      let long = max(resolutionX, resolutionY)
      let short = max(2 * Int((Double(long) / max(aspect, 1 / aspect) / 2).rounded()), 2)
      let (x, y) = aspect >= 1 ? (long, short) : (short, long)
      if x != resolutionX { resolutionX = x }
      if y != resolutionY { resolutionY = y }
    }

    private func syncAspect()
    {
      cameraView.aspect = aspect
    }

    func cancel()
    {
      renderer.cancel()
    }

    func toggleResult()
    {
      showsResult.toggle()
    }

    func closeResult()
    {
      guard !isRendering else { return }

      showsResult = false
    }
  }
}
