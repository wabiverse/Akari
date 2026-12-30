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

/// The clips laid out along time for one character or one object.
///
/// Strips that overlap on a layer fade from one into the other, and a strip on a higher layer lies over the lower ones.
/// What the strips make is written as plain usd motion, so it plays everywhere the scene does.
public final class Track
{
  /// What shows between strips.
  public enum Gap: String, Sendable, CaseIterable
  {
    /// The last pose before the gap.
    case hold
    /// The pose it has without any motion.
    case rest
  }

  /// What the track moves.
  public let prim: Prim

  /// The track of a prim. One that has none yet gets its track with its first strip.
  public init(_ prim: Prim)
  {
    self.prim = prim
  }

  private var info: [String: Any]
  {
    Connection.shared.call("sequence.track", ["path": prim.path]) as? [String: Any] ?? [:]
  }

  /// The path of the track on the stage, or nil before its first strip.
  public var path: String?
  {
    info["path"] as? String
  }

  /// The strips from the first to the last.
  public var strips: [Strip]
  {
    let info = info
    guard let path = info["path"] as? String else { return [] }

    return (info["strips"] as? [[String: Any]] ?? []).compactMap
    { strip in
      (strip["name"] as? String).map { Strip(track: self, path: path, name: $0) }
    }
  }

  public var gap: Gap
  {
    get { Gap(rawValue: info["gap"] as? String ?? "") ?? .hold }
    set
    {
      guard let path else { return }

      Connection.shared.call("sequence.gap", [
        "track": path,
        "gap": newValue.rawValue,
      ])
    }
  }

  /// The names of the clips it can play.
  public var clips: [String]
  {
    (Connection.shared.call("sequence.clips", ["path": prim.path]) as? [[String: Any]] ?? [])
      .compactMap { $0["name"] as? String }
  }

  /// Adds a strip that plays a clip from a frame, by the clip's name or path. Without a clip an object plays the keys it
  /// has, which move into a clip of their own.
  @discardableResult
  public func add(_ clip: String? = nil,
                  at frame: Double,
                  layer: Int = 0) -> Strip
  {
    var arguments: [String: Any] = [
      "path": prim.path,
      "at": frame,
      "layer": layer,
    ]
    if let clip { arguments["clip"] = clip }
    let made = Connection.shared.call("sequence.add", arguments) as? [String: Any] ?? [:]
    return Strip(track: self,
                 path: made["track"] as? String ?? "",
                 name: made["strip"] as? String ?? "")
  }

  /// Removes the track with its strips. The clips stay.
  public func remove()
  {
    guard let path else { return }

    Connection.shared.call("sequence.remove", ["track": path])
  }
}

/// One use of a clip on a track.
public final class Strip
{
  public let track: Track
  public let name: String
  private let path: String

  init(track: Track,
       path: String,
       name: String)
  {
    self.track = track
    self.path = path
    self.name = name
  }

  /// How a strip runs through its clip, as knots that both go from 0 to 1.
  public struct Retime: Equatable, Sendable
  {
    public var knots: [SIMD2<Double>]
    /// Whether it runs smoothly through the knots or straight from one to the next.
    public var isSmooth: Bool

    public init(_ knots: [SIMD2<Double>],
                isSmooth: Bool = true)
    {
      self.knots = knots
      self.isSmooth = isSmooth
    }

    /// The same speed all the way.
    public static let even = Retime([])
    /// Starts slowly.
    public static let easeIn = Retime([
      SIMD2(0, 0),
      SIMD2(0.5, 0.25),
      SIMD2(1, 1),
    ])
    /// Ends slowly.
    public static let easeOut = Retime([
      SIMD2(0, 0),
      SIMD2(0.5, 0.75),
      SIMD2(1, 1),
    ])
    /// Starts and ends slowly.
    public static let easeBoth = Retime([
      SIMD2(0, 0),
      SIMD2(0.25, 0.1),
      SIMD2(0.75, 0.9),
      SIMD2(1, 1),
    ])
  }

  private var info: [String: Any]
  {
    let track = Connection.shared.call("sequence.track", ["path": track.prim.path]) as? [String: Any]
    return (track?["strips"] as? [[String: Any]])?.first { $0["name"] as? String == name } ?? [:]
  }

  private func set(_ values: [String: Any])
  {
    var arguments = values
    arguments["track"] = path
    arguments["strip"] = name
    Connection.shared.call("sequence.set", arguments)
  }

  /// The path of the clip it plays.
  public var clip: String
  {
    info["clip"] as? String ?? ""
  }

  /// The frame it starts on. Setting it moves the strip.
  public var start: Double
  {
    get { number(info["start"]) }
    set { set(["start": newValue]) }
  }

  /// The frame it ends on. Setting it stretches the strip, which changes its speed.
  public var end: Double
  {
    get { number(info["end"]) }
    set { set(["end": newValue]) }
  }

  /// Changes where the strip starts and ends and keeps its speed.
  public func trim(from start: Double? = nil,
                   to end: Double? = nil)
  {
    var values: [String: Any] = [:]
    if let start { values["trimStart"] = start }
    if let end { values["trimEnd"] = end }
    set(values)
  }

  /// How fast it plays, where 1 is the speed of the clip. Setting it moves the end of the strip.
  public var speed: Double
  {
    get { number(info["speed"]) }
    set
    {
      let info = info
      let start = number(info["start"])
      let length = number(info["end"]) - start
      guard newValue > 0 else { return }

      set(["end": start + length * number(info["speed"]) / newValue])
    }
  }

  /// The frame of the clip that the strip starts on.
  public var clipStart: Double
  {
    get { number(info["clipStart"]) }
    set { set(["clipStart": newValue]) }
  }

  /// The frame of the clip that the strip ends on. One before the start plays the clip backward.
  public var clipEnd: Double
  {
    get { number(info["clipEnd"]) }
    set { set(["clipEnd": newValue]) }
  }

  /// How many times the clip plays in the strip.
  public var loops: Double
  {
    get { number(info["loops"]) }
    set { set(["loops": newValue]) }
  }

  /// The layer it is on. Higher layers lie over lower ones.
  public var layer: Int
  {
    get { Int(number(info["layer"])) }
    set { set(["layer": newValue]) }
  }

  /// How much it shows, from 0 to 1.
  public var weight: Double
  {
    get { number(info["weight"]) }
    set { set(["weight": newValue]) }
  }

  /// How many frames it takes to fade in.
  public var fadeIn: Double
  {
    get { number(info["fadeIn"]) }
    set { set(["fadeIn": newValue]) }
  }

  /// How many frames it takes to fade out.
  public var fadeOut: Double
  {
    get { number(info["fadeOut"]) }
    set { set(["fadeOut": newValue]) }
  }

  /// Whether it adds its motion to the layers below it and doesn't cover them.
  public var isAdded: Bool
  {
    get { info["add"] as? Bool ?? false }
    set { set(["add": newValue]) }
  }

  /// Whether it goes on from where the strip before it ended, and each loop from where the last one did.
  public var carriesMotion: Bool
  {
    get { info["carriesMotion"] as? Bool ?? false }
    set { set(["carriesMotion": newValue]) }
  }

  public var retime: Retime
  {
    get
    {
      let info = info
      let knots = (info["warp"] as? [[Any]] ?? []).map { SIMD2(number($0.first), number($0.last)) }
      return Retime(knots, isSmooth: info["smooth"] as? Bool ?? true)
    }
    set
    {
      set([
        "warp": newValue.knots.map { [$0.x, $0.y] },
        "smooth": newValue.isSmooth,
      ])
    }
  }

  /// Cuts the strip in two at a frame, and returns the second part.
  @discardableResult
  public func split(at frame: Double) -> Strip?
  {
    let before = Set(track.strips.map(\.name))
    Connection.shared.call("sequence.split", [
      "track": path,
      "strip": name,
      "at": frame,
    ])
    return track.strips.first { !before.contains($0.name) }
  }

  public func remove()
  {
    Connection.shared.call("sequence.remove", [
      "track": path,
      "strip": name,
    ])
  }
}
