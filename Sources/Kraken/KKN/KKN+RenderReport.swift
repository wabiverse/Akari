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

extension Kraken
{
  /// One line of news from the process that renders in the background to the one that shows it.
  struct RenderTick: Codable, Equatable
  {
    /// The frame being rendered, as a time code.
    var frame: Int?
    /// The position of the frame in the job, counting from 1.
    var number: Int?
    var count: Int?
    var sample: Int?
    var samples: Int?
    /// The file that was just written.
    var saved: String?

    static let marker = "[akari-progress] "

    /// How much of the whole job is done.
    var fraction: Double?
    {
      guard let number, let count, let sample, let samples, count > 0, samples > 0 else { return nil }
      return min((Double(number - 1) + Double(sample) / Double(samples)) / Double(count), 1)
    }

    func send()
    {
      guard let data = try? JSONEncoder().encode(self) else { return }
      print(Self.marker + String(decoding: data, as: UTF8.self))
    }

    /// Splits a line of output into the news at its end and the text before it.
    static func read(_ line: Substring) -> (tick: RenderTick?, text: Substring)
    {
      guard let marker = line.range(of: marker) else { return (nil, line) }
      let tick = try? JSONDecoder().decode(RenderTick.self, from: Data(line[marker.upperBound...].utf8))
      return (tick, line[..<marker.lowerBound])
    }

    /// Leaves a picture for the progress window, as its width and height followed by its pixels.
    static func write(_ image: Akari.FinalRender.Image,
                      to url: URL) throws
    {
      var data = Data(capacity: 8 + image.rgba.count)
      for side in [
        Int32(image.width),
        Int32(image.height),
      ]
      {
        withUnsafeBytes(of: side) { data.append(contentsOf: $0) }
      }
      data.append(contentsOf: image.rgba)
      try data.write(to: url, options: .atomic)
    }

    static func picture(at url: URL) -> Akari.FinalRender.Image?
    {
      guard let data = try? Data(contentsOf: url), data.count > 8 else { return nil }
      let sides = data.withUnsafeBytes
      {
        ($0.loadUnaligned(as: Int32.self), $0.loadUnaligned(fromByteOffset: 4,
                                                            as: Int32.self))
      }
      let width = Int(sides.0)
      let height = Int(sides.1)
      guard width > 0, height > 0, data.count == 8 + width * height * 4 else { return nil }
      return Akari.FinalRender.Image(width: width,
                                     height: height,
                                     rgba: Array(data.dropFirst(8)))
    }
  }

  /// What the menu bar and the progress window say about a background render.
  struct RenderReport
  {
    enum Phase: Equatable
    {
      case preparing
      case rendering
      case stopping
      case finished
      case cancelled
      case failed(String?)

      var isOver: Bool
      {
        switch self
        {
          case .preparing,
               .rendering,
               .stopping: false
          default: true
        }
      }
    }

    let scene: String
    private(set) var phase = Phase.preparing
    private(set) var fraction = 0.0
    private(set) var saved: String?
    private var tick = RenderTick()
    private let began = Date()
    private var ended: Date?
    private var first: (fraction: Double, at: Date)?
    private var last: (fraction: Double, at: Date)?

    init(scene: String)
    {
      self.scene = scene
    }

    mutating func take(_ news: RenderTick)
    {
      if let file = news.saved { saved = file }
      guard let done = news.fraction else { return }

      tick = news
      if phase == .preparing, done > 0 { phase = .rendering }
      fraction = max(fraction, done)
      if done > 0 { first = first ?? (done, Date()) }
      last = (done, Date())
    }

    mutating func enter(_ phase: Phase)
    {
      self.phase = phase
      guard phase.isOver else { return }
      ended = Date()
      if phase == .finished { fraction = 1 }
    }

    /// The headline, such as `Frame 12 of 82`.
    var title: String
    {
      switch phase
      {
        case .preparing: return "Preparing"
        case .rendering: break
        case .stopping: return "Stopping"
        case .finished: return "Finished"
        case .cancelled: return "Cancelled"
        case .failed: return "The render failed"
      }

      guard let number = tick.number, let count = tick.count else { return "Rendering" }
      return count > 1 ? "Frame \(number) of \(count)" : "Frame \(tick.frame ?? number)"
    }

    /// The line under the bar, such as `Sample 40 of 64`.
    var detail: String
    {
      switch phase
      {
        case .preparing: return "Loading the scene"
        case .rendering: break
        case .stopping: return "The current sample is finishing"
        case .finished,
             .cancelled: return saved.map { URL(filePath: $0).lastPathComponent } ?? ""
        case let .failed(reason): return reason ?? ""
      }

      guard let sample = tick.sample, let samples = tick.samples else { return "" }
      return "Sample \(sample) of \(samples)"
    }

    var percent: String
    {
      "\(Int(fraction * 100))%"
    }

    /// How long the rest should take, or how long it all took once it is over.
    var time: String
    {
      if let ended, phase == .finished { return "Took " + Self.words(ended.timeIntervalSince(began)) }
      guard phase == .rendering,
            let first,
            let last,
            last.fraction > first.fraction,
            last.at.timeIntervalSince(first.at) > 1
      else { return "" }

      let pace = last.at.timeIntervalSince(first.at) / (last.fraction - first.fraction)
      let left = (1 - last.fraction) * pace - Date().timeIntervalSince(last.at)
      return left < 2 ? "Almost done" : "About " + Self.words(left) + " left"
    }

    /// Whole seconds under a minute, whole minutes under an hour, then hours and minutes.
    private static func words(_ seconds: TimeInterval) -> String
    {
      func unit(_ value: Int,
                _ name: String) -> String
      {
        "\(value) \(name)\(value == 1 ? "" : "s")"
      }

      if seconds < 59.5 { return unit(max(Int(seconds.rounded()), 1), "second") }
      let minutes = Int((seconds / 60).rounded())
      if minutes < 60 { return unit(minutes, "minute") }
      return unit(minutes / 60, "hour") + (minutes % 60 > 0 ? " " + unit(minutes % 60, "minute") : "")
    }
  }
}
