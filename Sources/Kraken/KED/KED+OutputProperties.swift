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
import SwiftCrossUI

extension Kraken
{
  enum MediaType: CaseIterable, CustomStringConvertible
  {
    case image
    case video

    var description: String
    {
      self == .image ? "Image" : "Video"
    }
  }

  enum VideoContainer: CaseIterable, CustomStringConvertible
  {
    case mpeg4

    var description: String
    {
      "MPEG-4"
    }
  }

  enum VideoCodec: CaseIterable, CustomStringConvertible
  {
    case h264

    var description: String
    {
      "H.264"
    }
  }

  enum AudioCodec: CaseIterable, CustomStringConvertible
  {
    case noAudio
    case aac

    var description: String
    {
      self == .aac ? "AAC" : "No Audio"
    }
  }

  /// The frame size, rate and range, and where frames are written.
  @MainActor
  struct OutputProperties: View
  {
    @State private var job: RenderJob

    init(job: RenderJob)
    {
      _job = State(wrappedValue: job)
    }

    private var factory: OutputSettings
    {
      RenderJob.factory
    }

    var body: some View
    {
      PropertiesScroll
      {
        VStack(alignment: .leading, spacing: 4)
        {
          PropertiesPanel("Format")
          {
            Properties.row("Resolution X")
            {
              NumberField(value: job.$resolutionX,
                          range: 4 ... 65536,
                          unit: "px",
                          fallback: factory.resolutionX)
            }
            Properties.row("Y")
            {
              NumberField(value: job.$resolutionY,
                          range: 4 ... 65536,
                          unit: "px",
                          fallback: factory.resolutionY)
            }
            Properties.row("%")
            {
              SliderField(value: Binding(get: { Double(job.percentage) }, set: { job.percentage = Int($0) }),
                          range: 1 ... 100,
                          step: 1,
                          fallback: Double(factory.percentage)) { "\(Int($0))%" }
            }

            Spacer().frame(height: 4)
            Properties.row("Frame Rate")
            {
              Dropdown(options: FrameRate.allCases,
                       selection: frameRate,
                       fallback: .fps24)
            }
            Properties.row("Playback Speed")
            {
              Dropdown(options: PlaybackSpeed.allCases,
                       selection: job.playbackSpeedChoice,
                       fallback: .normal)
            }
            if frameRate.wrappedValue == .custom
            {
              Properties.row("FPS")
              {
                NumberField(value: job.$fps,
                            range: 1 ... 1000,
                            fallback: Int(factory.frameRate))
              }
              Properties.row("Base")
              {
                NumberField(value: job.$fpsBase,
                            range: 0.001 ... 1000,
                            step: 0.001,
                            fallback: 1) { String(format: "%.3f", $0) }
              }
            }
          }

          PropertiesPanel("Frame Range")
          {
            Properties.row("Frame Start")
            {
              NumberField(value: job.$frameStart,
                          fallback: factory.frameStart)
            }
            Properties.row("End") { NumberField(value: job.$frameEnd, fallback: factory.frameEnd) }
            Properties.row("Step")
            {
              NumberField(value: job.$frameStep,
                          range: 1 ... 10000,
                          fallback: factory.frameStep)
            }
          }

          PropertiesPanel("Output")
          {
            PathField(text: job.$path, fallback: job.defaultPath)
            Properties.row("Saving")
            {
              Properties.checkbox("File Extensions",
                                  job.$fileExtensions,
                                  fallback: factory.fileExtensions)
            }
            Spacer().frame(height: 4)
            Properties.row("Media Type")
            {
              Dropdown(options: MediaType.allCases,
                       selection: mediaType,
                       fallback: .image)
            }
            if mediaType.wrappedValue == .video
            {
              PropertiesPanel("Encoding", nested: true)
              {
                Properties.row("Container")
                {
                  Dropdown(options: VideoContainer.allCases,
                           selection: constant(.mpeg4),
                           fallback: .mpeg4)
                }
                PropertiesPanel("Video", nested: true)
                {
                  Properties.row("Video Codec")
                  {
                    Dropdown(options: VideoCodec.allCases,
                             selection: constant(.h264),
                             fallback: .h264)
                  }
                }

                PropertiesPanel("Audio", nested: true)
                {
                  Properties.row("Audio Codec")
                  {
                    Dropdown(options: AudioCodec.allCases,
                             selection: audioCodec,
                             fallback: factory.audio ? .aac : .noAudio)
                  }
                }
              }
            }
            else
            {
              Properties.row("File Format")
              {
                Dropdown(options: OutputFormat.allCases.filter(\.isImageSequence),
                         selection: job.$format,
                         fallback: factory.format)
              }
              Properties.row("Color")
              {
                Segmented(options: ColorMode.allCases,
                          selection: job.$colorMode,
                          fallback: factory.colorMode)
              }
              Properties.row("Color Depth")
              {
                let format = job.format ?? .png
                Segmented(options: format.colorDepths,
                          selection: colorDepth,
                          fallback: format.colorDepth(for: factory.colorDepth))
              }
              Spacer().frame(height: 4)
              Properties.row("Image Sequence")
              {
                Properties.checkbox("Overwrite",
                                    job.$overwrite,
                                    fallback: factory.overwrite)
              }
              Properties.check("Placeholders",
                               job.$placeholders,
                               fallback: factory.placeholders)
            }
          }
        }
        .padding(6)
      }
    }

    private var frameRate: Binding<FrameRate?>
    {
      Binding(get: {
                job.customFrameRate ? .custom : FrameRate.preset(fps: job.fps,
                                                                 base: job.fpsBase) ?? .custom
              },
              set:
              { choice in
                if let rate = choice?.rate
                {
                  job.fps = rate.fps
                  job.fpsBase = rate.base
                  job.customFrameRate = false
                }
                else
                {
                  job.customFrameRate = true
                }
              })
    }

    private var mediaType: Binding<MediaType?>
    {
      Binding(get: { job.format == .mpeg4 ? .video : .image },
              set: { job.format = $0 == .video ? .mpeg4 : (job.format?.isImageSequence == true ? job.format : .png) })
    }

    /// The depth the chosen file format writes, which is the nearest one it stores to the depth that was picked.
    private var colorDepth: Binding<ColorDepth?>
    {
      Binding(get: { (job.format ?? .png).colorDepth(for: job.colorDepth ?? .eight) },
              set: { job.colorDepth = $0 })
    }

    private var audioCodec: Binding<AudioCodec?>
    {
      Binding(get: { job.audio ? .aac : .noAudio }, set: { job.audio = $0 == .aac })
    }

    private func constant<Value>(_ value: Value) -> Binding<Value?>
    {
      Binding(get: { value }, set: { _ in })
    }
  }

  /// The scene's camera, and the stage's up axis and units.
  @MainActor
  struct SceneProperties: View
  {
    @State private var job: RenderJob
    @State private var layout: Layout?

    init(job: RenderJob,
         layout: Layout?)
    {
      _job = State(wrappedValue: job)
      _layout = State(wrappedValue: layout)
    }

    var body: some View
    {
      PropertiesScroll
      {
        VStack(alignment: .leading, spacing: 4)
        {
          PropertiesPanel("Scene")
          {
            Properties.row("Camera")
            {
              Dropdown(options: job.cameras,
                       selection: job.$camera.onChange { job.lookThrough($0) },
                       fallback: job.defaultCamera)
            }
          }

          if let layout
          {
            units(layout)
          }
        }
        .padding(6)
      }
    }

    /// The stage's up axis, its length unit and its mass unit. Each change can be undone and is saved with the scene,
    /// and the viewports, the gizmos and the renderer follow it at once.
    private func units(_ layout: Layout) -> some View
    {
      PropertiesPanel("Units")
      {
        Properties.row("Up Axis")
        {
          Dropdown(options: StageUpAxis.allCases,
                   selection: Binding(get: { layout.isZUp ? .z : .y },
                                      set: { if let axis = $0 { layout.setStageMetadata(upAxis: axis.rawValue) } }),
                   help: PropertyHelp(name: "Up Axis",
                                      summary: "The axis that points up on the stage",
                                      swift: "scene.up",
                                      dataPath: "upAxis"),
                   fallback: .y)
        }

        Properties.row("Length")
        {
          Dropdown(options: LengthUnit.allCases,
                   selection: Binding(get: { LengthUnit(metersPerUnit: layout.metersPerUnit) },
                                      set: { if let meters = $0?.metersPerUnit { layout.setStageUnits(metersPerUnit: meters) } }),
                   help: PropertyHelp(name: "Length",
                                      summary: "The length one unit of the stage stands for",
                                      swift: "scene.metersPerUnit",
                                      dataPath: "metersPerUnit"),
                   fallback: .meters)
        }

        Properties.row("Meters Per Unit")
        {
          NumberField(value: Binding(get: { layout.metersPerUnit },
                                     set: { if $0 > 0 { layout.setStageUnits(metersPerUnit: $0) } }),
                      range: 1e-9 ... 1e9,
                      step: 0.01,
                      help: PropertyHelp(name: "Meters Per Unit",
                                         summary: "How many meters one unit of the stage is",
                                         swift: "scene.metersPerUnit",
                                         dataPath: "metersPerUnit"),
                      fallback: 1) { String(format: "%g", $0) }
        }

        Properties.row("Mass")
        {
          Dropdown(options: MassUnit.allCases,
                   selection: Binding(get: { MassUnit(kilogramsPerUnit: layout.stageMetrics.kilogramsPerUnit) },
                                      set: { if let kilograms = $0?.kilogramsPerUnit { layout.setStageUnits(kilogramsPerUnit: kilograms) } }),
                   help: PropertyHelp(name: "Mass",
                                      summary: "The mass one unit of the stage stands for",
                                      swift: "scene.kilogramsPerUnit",
                                      dataPath: "kilogramsPerUnit"),
                   fallback: .kilograms)
        }

        Properties.row("Kilograms Per Unit")
        {
          NumberField(value: Binding(get: { layout.stageMetrics.kilogramsPerUnit },
                                     set: { if $0 > 0 { layout.setStageUnits(kilogramsPerUnit: $0) } }),
                      range: 1e-9 ... 1e9,
                      step: 0.01,
                      help: PropertyHelp(name: "Kilograms Per Unit",
                                         summary: "How many kilograms one unit of mass on the stage is",
                                         swift: "scene.kilogramsPerUnit",
                                         dataPath: "kilogramsPerUnit"),
                      fallback: 1) { String(format: "%g", $0) }
        }

        Properties.row("Keys Per Second")
        {
          NumberField(value: Binding(get: { layout.stageMetrics.timeCodesPerSecond },
                                     set: { if $0 > 0 { layout.setStageUnits(timeCodesPerSecond: $0) } }),
                      range: 1 ... 960,
                      step: 1,
                      help: PropertyHelp(name: "Keys Per Second",
                                         summary: "How many time codes go by in a second, which sets how fast every key plays",
                                         swift: "scene.timeCodesPerSecond",
                                         dataPath: "timeCodesPerSecond"),
                      fallback: 24) { String(format: "%g", $0) }
        }
      }
    }
  }

  /// The axis that points up on the stage.
  enum StageUpAxis: String, CaseIterable, CustomStringConvertible
  {
    case y = "Y"
    case z = "Z"

    var description: String
    {
      rawValue
    }
  }

  /// The lengths one unit of a stage commonly stands for, and a custom one for any other.
  enum LengthUnit: CaseIterable, CustomStringConvertible
  {
    case kilometers
    case meters
    case centimeters
    case millimeters
    case feet
    case inches
    case custom

    /// How many meters one unit is, or nil for a custom unit.
    var metersPerUnit: Double?
    {
      switch self
      {
        case .kilometers: 1000
        case .meters: 1
        case .centimeters: 0.01
        case .millimeters: 0.001
        case .feet: 0.3048
        case .inches: 0.0254
        case .custom: nil
      }
    }

    /// The unit that `metersPerUnit` is, or custom when it is none of them.
    init(metersPerUnit: Double)
    {
      self = Self.allCases.first { $0.metersPerUnit.map { abs($0 - metersPerUnit) <= $0 * 1e-6 } ?? false } ?? .custom
    }

    /// What is written after a length, which is nothing for a custom unit.
    var symbol: String
    {
      switch self
      {
        case .kilometers: " km"
        case .meters: " m"
        case .centimeters: " cm"
        case .millimeters: " mm"
        case .feet: " ft"
        case .inches: " in"
        case .custom: ""
      }
    }

    /// Writes a length in this unit with three digits, however small it is.
    func text(_ length: Double) -> String
    {
      guard abs(length) > 1e-9 else { return "0" + symbol }

      let places = max(2 - Int(log10(abs(length)).rounded(.down)), 0)
      var digits = String(format: "%.*f", places, length)
      if places > 0
      {
        while digits.hasSuffix("0")
        {
          digits.removeLast()
        }
        if digits.hasSuffix(".") { digits.removeLast() }
      }
      return digits + symbol
    }

    var description: String
    {
      switch self
      {
        case .kilometers: "Kilometers"
        case .meters: "Meters"
        case .centimeters: "Centimeters"
        case .millimeters: "Millimeters"
        case .feet: "Feet"
        case .inches: "Inches"
        case .custom: "Custom"
      }
    }
  }

  /// A slider for a length that is kept in meters and shown in the units of the stage.
  @MainActor
  struct LengthSlider: View
  {
    let label: String
    let meters: Binding<Double>
    let range: ClosedRange<Double>
    let step: Double
    let fallback: Double
    let metersPerUnit: Double

    init(_ label: String,
         _ meters: Binding<Double>,
         in range: ClosedRange<Double>,
         step: Double,
         fallback: Double,
         on layout: Layout?)
    {
      self.label = label
      self.meters = meters
      self.range = range
      self.step = step
      self.fallback = fallback
      metersPerUnit = layout?.metersPerUnit ?? 1
    }

    var body: some View
    {
      Properties.slider(label,
                        Binding(get: { meters.wrappedValue / metersPerUnit },
                                set: { meters.wrappedValue = $0 * metersPerUnit }),
                        in: range.lowerBound / metersPerUnit ... range.upperBound / metersPerUnit,
                        step: step / metersPerUnit,
                        fallback: fallback / metersPerUnit,
                        LengthUnit(metersPerUnit: metersPerUnit).text)
    }
  }

  /// The masses one unit of a stage commonly stands for, and a custom one for any other.
  enum MassUnit: CaseIterable, CustomStringConvertible
  {
    case kilograms
    case grams
    case pounds
    case custom

    /// How many kilograms one unit is, or nil for a custom unit.
    var kilogramsPerUnit: Double?
    {
      switch self
      {
        case .kilograms: 1
        case .grams: 0.001
        case .pounds: 0.45359237
        case .custom: nil
      }
    }

    /// The unit that `kilogramsPerUnit` is, or custom when it is none of them.
    init(kilogramsPerUnit: Double)
    {
      self = Self.allCases.first { $0.kilogramsPerUnit.map { abs($0 - kilogramsPerUnit) <= $0 * 1e-6 } ?? false } ?? .custom
    }

    var description: String
    {
      switch self
      {
        case .kilograms: "Kilograms"
        case .grams: "Grams"
        case .pounds: "Pounds"
        case .custom: "Custom"
      }
    }
  }
}

extension Kraken.RenderJob
{
  /// The speed picker's view of `playbackSpeed`. It is nil for a speed that a script set and that isn't one of the
  /// presets.
  @MainActor
  var playbackSpeedChoice: Binding<Kraken.PlaybackSpeed?>
  {
    Binding(get: { Kraken.PlaybackSpeed(rawValue: self.playbackSpeed) },
            set: { if let speed = $0 { self.playbackSpeed = speed.rawValue } })
  }
}
