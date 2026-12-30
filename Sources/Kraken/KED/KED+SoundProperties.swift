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
import HydraKit
import SwiftCrossUI

extension Kraken
{
  /// The file a sound plays, when it plays, and how it is heard in the scene.
  @MainActor
  struct SoundProperties: View
  {
    @State private var inspector: Inspector

    init(inspector: Inspector)
    {
      _inspector = State(wrappedValue: inspector)
    }

    private var isSpatial: Bool
    {
      inspector.sound?.isSpatial ?? true
    }

    private var mode: Akari.SoundTiming.Mode
    {
      inspector.sound?.timing.mode ?? .onceFromStart
    }

    var body: some View
    {
      PropertiesPanel("Sound")
      {
        Properties.row("File") { file }
        number("Gain",
               UsdMedia.SpatialAudio.names.gain,
               fallback: 1,
               range: 0 ... 8)
        Properties.check("In the Scene", spatial, fallback: true)
        if isSpatial
        {
          number("Reach",
                 UsdPrim.names.akari.audio.reach,
                 fallback: Akari.SoundFalloff.reach,
                 range: 0.01 ... 10000,
                 format: { String(format: "%.2f m", $0) })
        }
      }
      PropertiesPanel("Timing")
      {
        Properties.row("Plays")
        {
          Dropdown(options: Akari.SoundTiming.Mode.allCases,
                   selection: playbackMode,
                   fallback: .onceFromStart)
        }
        if mode != .loopFromStage { time("Start Frame", \.timing.start) { $0.startTime = Gf.TimeCode($1) } }
        if mode == .onceFromStartToEnd || mode == .loopFromStartToEnd
        {
          time("End Frame", \.timing.end) { $0.endTime = Gf.TimeCode($1) }
        }
        Properties.row("Skip")
        {
          NumberField(value: inspector.sounded(\.timing.mediaOffset,
                                               "Skip",
                                               fallback: 0) { $0.mediaOffset = $1 },
                      range: 0 ... 1e6,
                      step: 0.1,
                      fallback: 0,
                      format: { String(format: "%.2f s", $0) })
        }
      }
    }

    // MARK: rows

    private func number(_ label: String,
                        _ name: Tf.Token,
                        fallback: Double,
                        range: ClosedRange<Double>,
                        format: @escaping (Double) -> String = { String(format: "%.3f", $0) }) -> some View
    {
      let key = inspector.path.map { KeyTarget(path: $0, name: name.string) }
      return KeyedRow(label, key, inspector: inspector)
      {
        NumberField(value: inspector.number(name, fallback: fallback),
                    range: range,
                    step: 0.01,
                    live: true,
                    key: key,
                    fallback: fallback,
                    format: format)
      }
    }

    private func time(_ label: String,
                      _ part: WritableKeyPath<Akari.StageSound, Double> & Sendable,
                      write: @escaping @Sendable (UsdMedia.SpatialAudio, Double) -> Void) -> some View
    {
      Properties.row(label)
      {
        NumberField(value: inspector.sounded(part,
                                             label,
                                             fallback: 0,
                                             write: write),
                    fallback: 0,
                    format: { String(format: "%.0f", $0) })
      }
    }

    private var file: some View
    {
      let name = ((inspector.sound?.file ?? "") as NSString).lastPathComponent
      let shown = Readout(name.isEmpty ? "None" : name)
      #if os(macOS)
        return TextureRow(file: name,
                          name: "Sound",
                          holds: .sound,
                          pick: { [inspector] in inspector.setSoundFile($0) }) { shown }
      #else
        return shown
      #endif
    }

    private var spatial: Binding<Bool>
    {
      inspector.sounded(\.isSpatial,
                        "In the Scene",
                        fallback: true) { $0.auralMode = $1 ? .spatial : .nonSpatial }
    }

    private var playbackMode: Binding<Akari.SoundTiming.Mode?>
    {
      let mode = inspector.sounded(\.timing.mode, "Playback Mode", fallback: .onceFromStart)
      {
        $0.playbackMode = UsdMedia.SpatialAudio.PlaybackMode(Tf.Token($1.rawValue))
      }
      return Binding(get: { mode.wrappedValue }, set: { mode.wrappedValue = $0 ?? .onceFromStart })
    }
  }
}
