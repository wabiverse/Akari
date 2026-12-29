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

extension Kraken
{
  /// Cleans up how a clip stands on the floor. A foot that carries weight stays where it stands and rolls from its heel
  /// over its ball, a body that is pushed along takes real steps instead of gliding, and the hips give way as each foot
  /// lands and never go further than the legs reach.
  enum FootPlant
  {
    struct Options: Equatable
    {
      /// How far a standing foot may drift before it takes a step instead, in meters.
      var drift = 0.05
      /// How high the steps are, where 1 is natural.
      var lift = 1.0
      /// How much the body gives as a foot lands and leans onto the foot that stands, where 1 is natural.
      var weight = 1.0
      /// Whether the feet keep the stance the clip starts and ends in, for a blow that only rocks a body where it stands.
      var stays = false
      /// Whether the clip plays in a loop, so its end has to meet its start.
      var loops = false
    }

    /// One foot through a clip, in the body's space where x is to its left, y is up and z is ahead.
    struct Foot
    {
      /// Where the ankle is and how the foot is turned, on every frame.
      var ankle: [SIMD3<Double>]
      var turn: [SIMD4<Double>]
      /// Where the leg hangs from the hips.
      var top: [SIMD3<Double>]
      /// The bottom of the heel and the joint of the toes from the ankle, turned with the foot, and how high that joint
      /// is over the floor when the foot is flat.
      var heel: SIMD3<Double>
      var toe: SIMD3<Double>
      var sole: Double
      /// The way up out of the foot, turned with the foot.
      var up: SIMD3<Double>
      /// How long the leg is.
      var leg: Double
      /// How much of each frame the foot stands, from 0 to 1.
      var stands: [Double] = []
    }

    struct Result
    {
      var feet: [Foot]
      /// How far the hips move on every frame.
      var hips: [SIMD3<Double>]
      /// How far one loop of a gait carries the body, in meters.
      var stride: SIMD3<Double>
    }

    // MARK: planting

    /// Plants the feet of a clip. `travel` is where the clip carries the body, and `rate` how many frames it has a second.
    nonisolated static func plant(_ feet: [Foot],
                                  hips: [SIMD3<Double>],
                                  travel: [SIMD3<Double>],
                                  rate: Double,
                                  _ options: Options) -> Result
    {
      let count = hips.count
      let still = Result(feet: feet,
                         hips: hips.map { _ in SIMD3() },
                         stride: SIMD3())
      guard count > 4, feet.count == 2 else { return still }
      guard options.loops
      else
      {
        return plantOnce(options.stays ? stood(feet, travel: travel) : feet,
                         hips: hips,
                         travel: travel,
                         rate: rate,
                         options)
      }

      // A loop is laid out three times in a row over the ground it covers, and the middle one has both of its ends right.
      let turns = count - 1
      let way = ground(feet, rate: rate)
      let stride = way * (Double(turns) / rate)
      let whole = 0 ..< turns * 3 + 1
      func laid(_ places: [SIMD3<Double>]) -> [SIMD3<Double>]
      {
        whole.map { places[$0 % turns] + way * (Double($0) / rate) }
      }
      let long = feet.map
      { foot -> Foot in
        var out = foot
        out.ankle = laid(foot.ankle)
        out.top = laid(foot.top)
        out.turn = whole.map { foot.turn[$0 % turns] }
        return out
      }
      let made = plantOnce(long,
                           hips: laid(hips),
                           travel: whole.map { way * (Double($0) / rate) },
                           rate: rate,
                           options)
      func middle<T>(_ values: [T]) -> [T]
      {
        Array(values[turns ... turns * 2])
      }
      return Result(feet: made.feet.map
      { foot in
        var out = foot
        out.ankle = (turns ... turns * 2).map { foot.ankle[$0] - way * (Double($0) / rate) }
        out.top = middle(foot.top)
        out.turn = middle(foot.turn)
        out.stands = middle(foot.stands)
        return out
      },
        hips: middle(made.hips),
        stride: stride)
    }

    /// Where the bottom of the heel and the joint of the toes are on a frame, the second one lowered to the sole.
    private nonisolated static func points(_ foot: Foot,
                                           _ frame: Int) -> (heel: SIMD3<Double>, ball: SIMD3<Double>)
    {
      let turn = foot.turn[frame]
      let ankle = foot.ankle[frame]
      return (ankle + Posing.rotate(turn, foot.heel),
              ankle + Posing.rotate(turn, foot.toe) - SIMD3(0, foot.sole, 0))
    }

    /// How fast a loop goes over the ground in meters per second, read from how fast its feet slide back under it.
    private nonisolated static func ground(_ feet: [Foot],
                                           rate: Double) -> SIMD3<Double>
    {
      var speeds: [SIMD3<Double>] = []
      for foot in feet
      {
        let places = foot.ankle.indices.map { points(foot, $0) }
        let floor = places.map { Swift.min($0.heel.y, $0.ball.y) }.min() ?? 0
        for (a, b) in zip(places, places.dropFirst())
        {
          for (was, now) in [
            (a.heel, b.heel),
            (a.ball, b.ball),
          ]
            where Swift.max(was.y, now.y) < floor + foot.leg * 0.025
          {
            speeds.append((was - now) * rate)
          }
        }
      }
      guard !speeds.isEmpty else { return SIMD3() }

      let x = speeds.map(\.x).sorted()[speeds.count / 2]
      let z = speeds.map(\.z).sorted()[speeds.count / 2]
      return SIMD3(x, 0, z)
    }

    /// The feet held in the stance that the clip starts in, which goes over to the one it ends in as it plays.
    private nonisolated static func stood(_ feet: [Foot],
                                          travel: [SIMD3<Double>]) -> [Foot]
    {
      feet.map
      { foot in
        var out = foot
        let last = foot.ankle.count - 1
        for frame in 0 ... last
        {
          let share = smooth(Double(frame) / Double(last))
          let from = foot.ankle[0] - travel[0]
          let to = foot.ankle[last] - travel[last]
          out.ankle[frame] = travel[frame] + from + (to - from) * share
          out.turn[frame] = blended(foot.turn[0], foot.turn[last], share)
        }
        return out
      }
    }

    /// A stretch of frames in which a foot stands, and how far its place there is from where the clip has it at first.
    private struct Stand
    {
      var frames: ClosedRange<Int>
      var place = SIMD3<Double>()
      /// Whether the clip starts or ends on it.
      var opens = false
      var ends = false
      /// Whether the foot stepped here because the body was pushed along, and not because the clip lifted it.
      var isNew = false
    }

    private nonisolated static func plantOnce(_ feet: [Foot],
                                              hips: [SIMD3<Double>],
                                              travel: [SIMD3<Double>],
                                              rate: Double,
                                              _ options: Options) -> Result
    {
      let count = hips.count
      let size = Swift.max(feet[0].leg, 1e-6)
      var out = feet

      // The feet are laid flat first, since how a foot is turned decides which end of it is down.
      var stands = feet.map { standing($0, travel: travel, rate: rate, loops: options.loops) }
      var rises = [Double](repeating: 0, count: count)
      if options.loops
      {
        // A gait keeps its own height, so all of it comes down together until its feet touch.
        let lows = zip(feet, stands).flatMap
        { foot, found in
          found.flatMap(\.frames).map { low(foot, $0) }
        }.sorted()
        let gap = lows.isEmpty ? 0 : lows[lows.count / 2]
        rises = rises.map { _ in -gap }
        for i in out.indices
        {
          for frame in 0 ..< count
          {
            out[i].ankle[frame].y -= gap
          }
        }
      }
      for i in out.indices
      {
        flatten(&out[i], stands[i], rate: rate)
      }

      // How far each foot slides on the ground while it stands, once its own roll is taken out.
      let rolls = out.indices.map { i in stands[i].map { roll(out[i], $0.frames) } }
      for i in out.indices
      {
        stands[i] = zip(stands[i], rolls[i]).flatMap
        { stand, rolled in
          steps(stand,
                slid: zip(stand.frames, rolled).map { out[i].ankle[$0] - $1 },
                size: size,
                rate: rate,
                options)
        }
      }
      spread(&stands,
             feet: out,
             rate: rate)

      for i in out.indices
      {
        out[i].stands = [Double](repeating: 0, count: count)
        for frame in stands[i].flatMap(\.frames)
        {
          out[i].stands[frame] = 1
        }
      }

      // A foot stands at the middle of where it slid, and where the clip starts or ends it has to be where the clip has it.
      var was = out.map(\.ankle)
      for i in out.indices
      {
        for s in stands[i].indices
        {
          let frames = stands[i][s].frames
          let rolled = roll(out[i], frames)
          let slid = zip(frames, rolled).map { was[i][$0] - $1 }
          var place = slid.reduce(SIMD3<Double>(), +) / Double(slid.count)
          let opens = frames.lowerBound == 0
          let ends = frames.upperBound == count - 1
          if !options.loops, opens != ends || !opens
          {
            // The body goes over a foot that landed ahead of it, and leaves one behind that it pushes off from.
            let share = opens ? 0 : ends ? 1 : 0.6
            place = slid[0] + (slid[slid.count - 1] - slid[0]) * share
          }
          for (frame, at) in zip(frames, rolled)
          {
            var ankle = at + place
            ankle.y = was[i][frame].y - low(out[i], frame)
            out[i].ankle[frame] = ankle
          }
          stands[i][s].place = place
        }
        swing(&out[i],
              from: was[i],
              stands[i],
              rate: rate,
              options)
      }

      // The hips go along with the feet, lean over the one that stands, and give way when the other one lands.
      var moved = [SIMD3<Double>](repeating: SIMD3(), count: count)
      for frame in 0 ..< count
      {
        var shift = SIMD3<Double>()
        for i in out.indices
        {
          shift += (out[i].ankle[frame] - was[i][frame]) / 2
        }
        let isUp = out.map { $0.stands[frame] < 0.5 }
        moved[frame] = options.loops ? SIMD3() : SIMD3(shift.x * 0.6, 0, shift.z * 0.6)
        let down = zip(out, was).map { ($0.ankle[frame].y - $1[frame].y) * $0.stands[frame] }
        let held = out.reduce(0) { $0 + $1.stands[frame] }
        if !options.loops, held > 0.1 { moved[frame].y = down.reduce(0, +) / Swift.max(held, 1) }
        if !options.loops, isUp[0] != isUp[1]
        {
          let on = out[isUp[0] ? 1 : 0].ankle[frame]
          var aside = on - hips[frame] - moved[frame]
          aside.y = 0
          moved[frame] += aside * 0.12 * options.weight
        }
      }
      moved = eased(moved,
                    over: 0.07 * rate,
                    pinned: !options.loops)
      if options.weight > 0, !options.loops
      {
        give(&moved,
             stands,
             feet: out,
             size: size,
             rate: rate,
             options)
      }
      for frame in 0 ..< count
      {
        moved[frame].y += rises[frame]
      }
      if !options.loops
      {
        steady(&moved,
               hips: hips,
               size: size,
               rate: rate)
      }
      sink(&moved,
           feet: out,
           rate: rate)
      was = []
      return Result(feet: out,
                    hips: moved,
                    stride: SIMD3())
    }

    // MARK: standing

    private nonisolated static func low(_ foot: Foot,
                                        _ frame: Int) -> Double
    {
      let at = points(foot, frame)
      return Swift.min(at.heel.y, at.ball.y)
    }

    /// Finds when a foot stands, which is while either end of it is near the floor and hardly moves, on the ground or
    /// along with a body that is pushed over it.
    private nonisolated static func standing(_ foot: Foot,
                                             travel: [SIMD3<Double>],
                                             rate: Double,
                                             loops: Bool) -> [Stand]
    {
      let count = foot.ankle.count
      let places = (0 ..< count).map { points(foot, $0) }
      let floor = loops ? places.map { Swift.min($0.heel.y, $0.ball.y) }.min() ?? 0 : 0
      let near = floor + foot.leg * 0.05
      let slow = 0.75 * (foot.leg / 0.78).squareRoot()

      func speed(_ at: (Int) -> SIMD3<Double>,
                 _ frame: Int) -> Double
      {
        let a = Swift.max(frame - 1, 0)
        let b = Swift.min(frame + 1, count - 1)
        var way = at(b) - at(a)
        way.y = 0
        var carried = travel[b] - travel[a]
        carried.y = 0
        let seconds = Double(b - a) / rate
        return Swift.min(Akari.Math.length(way), Akari.Math.length(way - carried)) / seconds
      }
      var isDown = (0 ..< count).map
      { frame in
        let isOnHeel = places[frame].heel.y < near && speed({ places[$0].heel }, frame) < slow
        let isOnBall = places[frame].ball.y < near && speed({ places[$0].ball }, frame) < slow
        return isOnHeel || isOnBall
      }
      if !loops
      {
        // A clip starts and ends in a pose that other clips meet, so a foot on the floor stands there however fast it goes.
        for frame in [
          0,
          count - 1,
        ] where Swift.min(places[frame].heel.y, places[frame].ball.y) < near
        {
          isDown[frame] = true
        }
      }

      /// Turns every stretch that is too short into what is around it.
      func drop(_ value: Bool,
                shorterThan least: Int)
      {
        var from = 0
        while from < count
        {
          var to = from
          while to + 1 < count, isDown[to + 1] == isDown[from]
          {
            to += 1
          }
          if isDown[from] == value, to - from + 1 < least, from > 0, to < count - 1
          {
            for i in from ... to
            {
              isDown[i] = !value
            }
          }
          from = to + 1
        }
      }
      drop(false, shorterThan: Swift.max(Int((0.08 * rate).rounded()), 2))
      drop(true, shorterThan: Swift.max(Int((0.08 * rate).rounded()), 2))

      var found: [Stand] = []
      for frame in 0 ..< count where isDown[frame]
      {
        if let last = found.last, last.frames.upperBound == frame - 1
        {
          found[found.count - 1].frames = last.frames.lowerBound ... frame
        }
        else { found.append(Stand(frames: frame ... frame)) }
      }
      for s in found.indices where !loops
      {
        found[s].opens = found[s].frames.lowerBound == 0
        found[s].ends = found[s].frames.upperBound == count - 1
      }
      return found
    }

    /// Lays a foot that stands flat on the floor, or only levels it from side to side while its heel is up.
    private nonisolated static func flatten(_ foot: inout Foot,
                                            _ stands: [Stand],
                                            rate: Double)
    {
      let count = foot.ankle.count
      var down = [Double](repeating: 0, count: count)
      for frame in stands.flatMap(\.frames)
      {
        down[frame] = 1
      }
      let near = eased(down.map { SIMD3($0, 0, 0) },
                       over: 0.03 * rate,
                       pinned: false).map(\.x)
      for frame in 0 ..< count where near[frame] > 0.01
      {
        let turn = foot.turn[frame]
        let at = points(foot, frame)
        let up = Posing.rotate(turn, foot.up)
        let ahead = Akari.Math.normalize(at.ball - at.heel)
        let steep = abs(asin(Akari.Math.clamp(ahead.y, -1, 1)))
        // A few degrees off the floor is only a foot that never quite came down.
        let share = 1 - smooth((steep * 180 / .pi - 7) / 10)
        let flat = Posing.between(up, SIMD3(0, 1, 0))
        let side = Akari.Math.cross(ahead, up)
        let level = Posing.between(side, SIMD3(side.x, 0, side.z))
        let to = blended(level, flat, share)
        foot.turn[frame] = Kraken.GameStage.normalized(Posing.multiply(blended(SIMD4(0, 0, 0, 1), to, near[frame]), turn))
      }
    }

    /// Where the ankle goes while the lower end of the foot stays where it is, from the place it has on the first of the
    /// frames.
    private nonisolated static func roll(_ foot: Foot,
                                         _ frames: ClosedRange<Int>) -> [SIMD3<Double>]
    {
      let first = foot.ankle[frames.lowerBound]
      var at = SIMD3(first.x, 0, first.z)
      var out: [SIMD3<Double>] = []
      for frame in frames
      {
        if frame > frames.lowerBound
        {
          let was = points(foot, frame - 1)
          let now = points(foot, frame)
          // Both ends share the weight while the foot is about flat.
          let high = (now.heel.y + was.heel.y - now.ball.y - was.ball.y) / 2
          let onBall = smooth(0.5 + high / (foot.leg * 0.02))
          let heel = (was.heel - foot.ankle[frame - 1]) - (now.heel - foot.ankle[frame])
          let ball = (was.ball - foot.ankle[frame - 1]) - (now.ball - foot.ankle[frame])
          let step = heel + (ball - heel) * onBall
          at += SIMD3(step.x, 0, step.z)
        }
        out.append(at)
      }
      return out
    }

    // MARK: stepping

    /// Cuts a stretch in which a foot slides further than it may into the places it steps to on the way.
    private nonisolated static func steps(_ stand: Stand,
                                          slid: [SIMD3<Double>],
                                          size: Double,
                                          rate: Double,
                                          _ options: Options) -> [Stand]
    {
      guard let first = slid.first, let last = slid.last, slid.count > 1 else { return [stand] }

      let way = SIMD3(last.x - first.x, 0, last.z - first.z)
      let far = Akari.Math.length(way)
      let count = stand.frames.count
      let reach = 0.6 * size
      let least = Swift.max(Int((0.1 * rate).rounded()), 2)

      // A foot that comes down in the clip can land where it ends up instead, and one that leaves can stay back for longer.
      let isHeld = stand.opens && stand.ends
      guard far > (isHeld ? options.drift : 0.34 * size), count > least * 3 else { return [stand] }

      let wanted = Swift.max(Int((far / reach).rounded(.up)), 1)
      let step = far / Double(wanted)
      let long = Swift.max(Int(((0.17 + 0.2 * step / size) * (size / 0.78).squareRoot() * rate).rounded()), 4)
      let fits = Swift.max((count - least) / (long + least), 1)
      let taken = Swift.min(wanted, fits)

      // Each step is in the middle of the stretch that it makes up for.
      let gone = slid.map { Akari.Math.dot($0 - first, way) / (far * far) }
      var out: [Stand] = []
      var from = stand.frames.lowerBound
      for k in 0 ..< taken
      {
        let share = (Double(k) + 0.5) / Double(taken)
        let middle = stand.frames.lowerBound + (gone.firstIndex { $0 >= share } ?? count / 2)
        let start = Swift.max(middle - long / 2, from + least - 1)
        let land = start + long
        guard land + least - 1 <= stand.frames.upperBound
        else
        {
          // The last step may have to come early, so that the foot is down again when the clip ends.
          let late = stand.frames.upperBound - least + 1
          let early = late - long
          guard early >= from + least - 1 else { break }

          out.append(Stand(frames: from ... early, isNew: !out.isEmpty || stand.isNew))
          from = late
          break
        }
        out.append(Stand(frames: from ... start, isNew: !out.isEmpty || stand.isNew))
        from = land
      }
      out.append(Stand(frames: from ... stand.frames.upperBound, isNew: !out.isEmpty || stand.isNew))

      let opening = stand.frames.lowerBound

      /// A step that goes hardly anywhere looks like a fidget, so the foot stays where it is instead.
      func place(_ stand: Stand) -> SIMD3<Double>
      {
        stand.frames.reduce(SIMD3()) { $0 + slid[$1 - opening] } / Double(stand.frames.count)
      }
      var kept: [Stand] = []
      for next in out
      {
        if let last = kept.last, Akari.Math.length(place(next) - place(last)) < Swift.max(options.drift * 2, size * 0.14)
        {
          kept[kept.count - 1].frames = last.frames.lowerBound ... next.frames.upperBound
        }
        else { kept.append(next) }
      }
      return kept
    }

    /// Moves steps apart that both feet would take at the same moment, with the foot that leads going first.
    private nonisolated static func spread(_ stands: inout [[Stand]],
                                           feet: [Foot],
                                           rate _: Double)
    {
      for _ in 0 ..< 6
      {
        var isDone = true
        for a in stands[0].indices.dropFirst() where stands[0][a].isNew
        {
          for b in stands[1].indices.dropFirst() where stands[1][b].isNew
          {
            let left = stands[0][a - 1].frames.upperBound ... stands[0][a].frames.lowerBound
            let right = stands[1][b - 1].frames.upperBound ... stands[1][b].frames.lowerBound
            let over = Swift.min(left.upperBound, right.upperBound) - Swift.max(left.lowerBound, right.lowerBound)
            guard over > 0 else { continue }

            // The one that is already ahead on the way leads.
            let way = feet[0].ankle[left.upperBound] - feet[0].ankle[left.lowerBound]
            let apart = feet[0].ankle[left.lowerBound] - feet[1].ankle[left.lowerBound]
            let leads = left.lowerBound != right.lowerBound && abs(left.lowerBound - right.lowerBound) > 2
              ? left.lowerBound < right.lowerBound
              : Akari.Math.dot(way, apart) >= 0
            let first = leads ? (0, a) : (1, b)
            let second = leads ? (1, b) : (0, a)
            let early = (over + 1) / 2
            isDone = moved(&stands[first.0], first.1, by: -early)
              && moved(&stands[second.0], second.1, by: over - early)
              && isDone
          }
        }
        if isDone { return }
      }
    }

    /// Moves the step onto a stand by some frames, as far as the stands on both sides of it allow. Returns whether it had
    /// nothing to move.
    private nonisolated static func moved(_ stands: inout [Stand],
                                          _ to: Int,
                                          by frames: Int) -> Bool
    {
      let before = stands[to - 1].frames
      let after = stands[to].frames
      let by = frames < 0
        ? -Swift.min(-frames, before.count - 2)
        : Swift.min(frames, after.count - 2)
      guard by != 0, by.signum() == frames.signum() else { return true }

      stands[to - 1].frames = before.lowerBound ... before.upperBound + by
      stands[to].frames = after.lowerBound + by ... after.upperBound
      return false
    }

    /// Carries a foot from each place it stands to the next, high enough to clear the floor, with its heel peeling off
    /// first and its toes up as it lands.
    private nonisolated static func swing(_ foot: inout Foot,
                                          from was: [SIMD3<Double>],
                                          _ stands: [Stand],
                                          rate: Double,
                                          _ options: Options)
    {
      let count = foot.ankle.count
      guard let first = stands.first, let last = stands.last else { return }

      func shift(_ frame: Int) -> SIMD3<Double>
      {
        foot.ankle[frame] - was[frame]
      }

      // Before the first stand and after the last one the foot keeps the clip's way, and only fades into its place.
      let fade = Swift.max(Int((0.25 * rate).rounded()), 1)
      let opening = shift(first.frames.lowerBound)
      let closing = shift(last.frames.upperBound)
      for frame in 0 ..< first.frames.lowerBound
      {
        let left = Double(first.frames.lowerBound - frame) / Double(fade)
        foot.ankle[frame] += opening * (1 - smooth(left))
        foot.ankle[frame].y -= Swift.min(low(foot, frame), 0)
      }
      for frame in last.frames.upperBound + 1 ..< Swift.max(count, last.frames.upperBound + 1)
      {
        let gone = Double(frame - last.frames.upperBound) / Double(fade)
        foot.ankle[frame] += closing * (1 - smooth(gone))
        foot.ankle[frame].y -= Swift.min(low(foot, frame), 0)
      }

      for (a, b) in zip(stands, stands.dropFirst())
      {
        let start = a.frames.upperBound
        let land = b.frames.lowerBound
        guard land - start > 1 else { continue }

        let from = foot.ankle[start]
        let to = foot.ankle[land]
        let before = shift(start)
        let after = shift(land)
        var way = to - from
        way.y = 0
        let far = Akari.Math.length(way)
        let clears = (start + 1 ..< land).map { low(foot, $0) + before.y }.max() ?? 0
        let glides = 1 - smooth((clears / foot.leg - 0.02) / 0.03)
        let height = Swift.min(foot.leg * 0.03 + far * 0.09, foot.leg * 0.15) * options.lift * (b.isNew ? 1 : glides)
        let ahead = Posing.rotate(foot.turn[start], foot.toe - foot.heel)
        let along = far > 1e-6
          ? Akari.Math.dot(Akari.Math.normalize(SIMD3(ahead.x, 0, ahead.z)), way / far)
          : 0
        for frame in start + 1 ..< land
        {
          let u = Double(frame - start) / Double(land - start)
          let share = u * u * u * (u * (u * 6 - 15) + 10)
          var at = b.isNew ? from + (to - from) * share : was[frame] + before + (after - before) * share
          at.y = was[frame].y + before.y + (after.y - before.y) * share
          foot.ankle[frame] = at

          // How much of the height the clip already gives it decides how much of a step it still needs.
          let arc = pow(sin(.pi * pow(u, 0.85)), 1.5)
          let clear = low(foot, frame)
          let missing = Swift.max(height * arc - Swift.max(clear, 0), 0)
          let need = missing / Swift.max(height * arc, foot.leg * 0.01)
          let bend = Swift.min(far / (foot.leg * 0.6), 1) * need
          let peel = bump(u, 0.3, 0.3) * 26 * bend * Swift.max(along, 0.35)
          let toes = bump(u, 0.82, 0.18) * 14 * bend * along
          let across = Akari.Math.cross(SIMD3(0, 1, 0), SIMD3(ahead.x, 0, ahead.z))
          if Akari.Math.length(across) > 1e-9, bend > 1e-3
          {
            let pitch = Posing.axis(Akari.Math.normalize(across), (peel - toes) * .pi / 180)
            foot.turn[frame] = Kraken.GameStage.normalized(Posing.multiply(pitch, foot.turn[frame]))
          }
          let lowest = low(foot, frame)
          let soft = foot.leg * 0.012
          // However low it comes in, it never skims along the floor on its way.
          let gone = Akari.Math.length(SIMD3(at.x - from.x, 0, at.z - from.z))
          let left = Akari.Math.length(SIMD3(to.x - at.x, 0, to.z - at.z))
          let skim = Swift.min(Swift.min(gone, left) * 0.25, foot.leg * 0.028) * options.lift
          let want = Swift.max(height * arc, skim)
          let raised = (lowest + want + ((lowest - want) * (lowest - want) + soft * soft).squareRoot()) / 2
          // It meets the floor exactly where it leaves and lands.
          let ends = Swift.min(u, 1 - u) * Double(land - start)
          foot.ankle[frame].y += (raised - lowest) * Swift.min(ends / 2, 1)
          foot.ankle[frame].y -= Swift.min(low(foot, frame), 0)
        }
      }
    }

    // MARK: weight

    /// Lets the hips give a little as each foot lands, the further it stepped the more, and come back up slower.
    private nonisolated static func give(_ hips: inout [SIMD3<Double>],
                                         _ stands: [[Stand]],
                                         feet: [Foot],
                                         size: Double,
                                         rate: Double,
                                         _ options: Options)
    {
      let quick = 0.075 * (size / 0.78).squareRoot() * rate
      for (foot, stands) in zip(feet, stands)
      {
        for (a, b) in zip(stands, stands.dropFirst())
        {
          var way = foot.ankle[b.frames.lowerBound] - foot.ankle[a.frames.upperBound]
          way.y = 0
          let far = Swift.min(Akari.Math.length(way) / size, 1.2)
          let deep = (0.008 + 0.03 * far) * size * options.weight
          for frame in b.frames.lowerBound ..< hips.count
          {
            let t = Double(frame - b.frames.lowerBound) / quick
            let left = Swift.min(Double(hips.count - 1 - frame) / (0.12 * rate), 1)
            hips[frame].y -= deep * t * exp(1 - t) * left
          }
        }
      }
    }

    /// Spreads a jolt of the hips over the moments around it, since a body with weight never starts or stops in one frame.
    private nonisolated static func steady(_ moved: inout [SIMD3<Double>],
                                           hips: [SIMD3<Double>],
                                           size: Double,
                                           rate: Double)
    {
      let most = 42 * (size / 0.78) / (rate * rate) / 2
      var path = zip(hips, moved).map { $0 + $1 }
      for _ in 0 ..< 60
      {
        let was = path
        var worst = 0.0
        for i in 1 ..< path.count - 1
        {
          let off = (was[i - 1] + was[i + 1]) / 2 - was[i]
          let far = Akari.Math.length(off)
          guard far > most else { continue }

          worst = Swift.max(worst, far)
          path[i] += off * (0.6 * (far - most) / far)
        }
        if worst < most * 1.05 { break }
      }
      moved = zip(path, hips).map { $0 - $1 }
    }

    /// Brings the hips down wherever a foot is further off than its leg reaches, since a leg pulled straight locks its
    /// knee and drags its foot along. They ease down and up again around it.
    private nonisolated static func sink(_ hips: inout [SIMD3<Double>],
                                         feet: [Foot],
                                         rate: Double)
    {
      let count = hips.count
      for _ in 0 ..< 3
      {
        var short = [Double](repeating: 0, count: count)
        for foot in feet
        {
          let most = foot.leg * 0.994
          for frame in 0 ..< count
          {
            let way = foot.ankle[frame] - foot.top[frame] - hips[frame]
            let below = Swift.max(most * most - way.x * way.x - way.z * way.z, foot.leg * foot.leg * 0.2).squareRoot()
            short[frame] = Swift.max(short[frame], -way.y - below)
          }
        }
        guard short.contains(where: { $0 > 1e-5 }) else { return }

        let span = Swift.max(Int((0.08 * rate).rounded()), 1)
        let deepest = (0 ..< count).map { frame in short[Swift.max(frame - span, 0) ... Swift.min(frame + span, count - 1)].max() ?? 0 }
        for frame in 0 ..< count
        {
          let near = deepest[Swift.max(frame - span, 0) ... Swift.min(frame + span, count - 1)]
          hips[frame].y -= near.reduce(0, +) / Double(near.count)
        }
      }
    }

    // MARK: helpers

    private nonisolated static func smooth(_ x: Double) -> Double
    {
      let t = Akari.Math.clamp(x, 0, 1)
      return t * t * (3 - 2 * t)
    }

    /// A smooth hill that is 1 at `middle` and 0 further than `width` away from it.
    private nonisolated static func bump(_ x: Double,
                                         _ middle: Double,
                                         _ width: Double) -> Double
    {
      1 - smooth(abs(x - middle) / width)
    }

    private nonisolated static func blended(_ a: SIMD4<Double>,
                                            _ b: SIMD4<Double>,
                                            _ share: Double) -> SIMD4<Double>
    {
      let to = (a * b).sum() < 0 ? -b : b
      return Kraken.GameStage.normalized(a + (to - a) * share)
    }

    /// Evens out a path over about `span` frames on both sides. A pinned one keeps its first and last place.
    private nonisolated static func eased(_ values: [SIMD3<Double>],
                                          over span: Double,
                                          pinned: Bool) -> [SIMD3<Double>]
    {
      let reach = Int((span * 3).rounded(.up))
      guard reach > 0, values.count > 2 else { return values }

      let shares = (-reach ... reach).map { exp(-0.5 * Double($0 * $0) / (span * span)) }
      let last = values.count - 1
      return values.indices.map
      { i in
        var sum = SIMD3<Double>()
        var total = 0.0
        for k in -reach ... reach
        {
          sum += values[Swift.min(Swift.max(i + k, 0), last)] * shares[k + reach]
          total += shares[k + reach]
        }
        let even = sum / total
        guard pinned else { return even }

        let edge = smooth(Double(Swift.min(i, last - i)) / Double(reach))
        return values[i] + (even - values[i]) * edge
      }
    }
  }
}
