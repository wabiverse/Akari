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
import Foundation
import HdAkari
import HydraKit
import OpenUSDKit

extension Kraken
{
  /// Clips laid out along time on tracks, where each track moves one character or one object.
  ///
  /// A timeline is a sequence whose children are its tracks, and a track is a sequence whose children are its strips. The
  /// strips of a track are mixed into plain usd motion, which is a skel animation for a character and transform samples
  /// for an object, so games, films and every other usd app play them as they are.
  enum Sequencing
  {
    /// One use of a clip on a track.
    struct Strip: Equatable, Identifiable
    {
      /// When it plays, and which part of its clip.
      var time: Akari.Time.Strip

      /// The path of the clip it plays.
      var source: String

      /// How much it shows, from 0 to 1. A weight with keys has its own value at every moment.
      var weight = 1.0

      var isWeightKeyed = false

      var id: String
      {
        time.name
      }

      var clipName: String
      {
        Sequencing.name(of: source)
      }
    }

    /// Everything that moves one character or object.
    struct Track: Equatable, Identifiable
    {
      /// The path of the sequence that holds the strips.
      var path: String

      /// The path of what it moves, which is the skel root of a character.
      var target: String

      var isCharacter: Bool

      var strips: [Strip] = []

      var gap = Akari.Time.Sequence.Gap.hold

      var id: String
      {
        path
      }

      var name: String
      {
        Sequencing.name(of: target)
      }

      var sequence: Akari.Time.Sequence
      {
        Akari.Time.Sequence(strips: strips.map(\.time), gap: gap)
      }

      /// How many layers hold strips. A track always has at least one.
      var layers: Int
      {
        (strips.map(\.time.track).max() ?? 0) + 1
      }

      subscript(name: String) -> Strip?
      {
        get
        {
          strips.first { $0.id == name }
        }
        set
        {
          guard let i = strips.firstIndex(where: { $0.id == name })
          else
          {
            if let newValue { strips.append(newValue) }
            return
          }

          if let newValue { strips[i] = newValue } else { strips.remove(at: i) }
        }
      }

      /// Returns a strip name that nothing uses yet, made from the name of a clip.
      func freshName(_ wanted: String) -> String
      {
        Sequencing.freshName(wanted, besides: Set(strips.map(\.id)))
      }

      /// Returns the lowest layer at or above `layer` with room for a span.
      func freeLayer(for span: Akari.Time.Interval,
                     from layer: Int = 0) -> Int
      {
        var layer = max(layer, 0)
        while strips.contains(where: { $0.time.track == layer && $0.time.span.intersection(span) != nil })
        {
          layer += 1
        }
        return layer
      }
    }

    /// Tracks that belong together.
    struct Timeline: Equatable, Identifiable
    {
      var path: String
      var tracks: [Track] = []

      var id: String
      {
        path
      }

      var span: Akari.Time.Interval?
      {
        let spans = tracks.compactMap(\.sequence.span)
        return spans.dropFirst().reduce(spans.first) { $0?.union($1) }
      }
    }

    /// Something a strip can play.
    struct Source: Equatable
    {
      var path: String
      var start: Double
      var end: Double

      var name: String
      {
        Sequencing.name(of: path)
      }
    }

    struct Failure: Error, CustomStringConvertible
    {
      var description: String
    }

    // MARK: names

    /// The name of the first timeline of a scene.
    nonisolated static let timelineName = "Timeline"

    /// The name of the motion that a character's strips are mixed into.
    nonisolated static let motionName = "Sequence"

    /// The name of the group that holds the clips of objects.
    nonisolated static let mediaName = "Media"

    nonisolated static func name(of path: String) -> String
    {
      path.split(separator: "/").last.map(String.init) ?? path
    }

    nonisolated static func freshName(_ wanted: String,
                                      besides taken: Set<String>) -> String
    {
      let base = Posing.identifier(wanted)
      guard taken.contains(base) else { return base }

      var number = 2
      while taken.contains("\(base)_\(number)")
      {
        number += 1
      }
      return "\(base)_\(number)"
    }
  }
}
