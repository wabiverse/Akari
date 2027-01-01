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
import OpenUSDKit

extension Kraken.Cloth
{
  /// How a garment hangs on a character, so that it swings as cloth while a game runs. Bones are laid out over the
  /// part of it that isn't pinned, and what is pinned keeps following the body.
  struct Hanging: Equatable
  {
    /// How many bones lie side by side.
    var columns = 9
    /// How many bones lie below each other.
    var rows = 12
    /// How far from the pins the cloth is free to swing all the way, in meters.
    var ease = 0.1
  }

  /// Why a garment can't hang on a character.
  enum HangRefusal: Error
  {
    case noCharacter
    case notBound
    case noPins
    case noMap

    nonisolated var why: String
    {
      switch self
      {
        case .noCharacter: "this garment isn't on a character"
        case .notBound: "bind the garment to the character first"
        case .noPins: "pin the garment where it is held, and leave the rest loose"
        case .noMap: "the garment needs a uv map to lay its bones out on"
      }
    }
  }

  /// A garment in the space of a skeleton, with what its bones are laid out by.
  private struct Laid
  {
    var points: [SIMD3<Double>]
    /// Where each point lies on the flat cloth.
    var map: [SIMD2<Double>]
    /// How free each point is, from 0 where it is held to 1 where it swings.
    var freedom: [Double]

    /// The corners of the loose part on the flat cloth, the first beside where it is held.
    var low = SIMD2<Double>.zero
    var high = SIMD2<Double>.one
  }
}

// MARK: hanging

extension Kraken.Cloth.Hanging
{
  private typealias Rigging = Kraken.Rigging

  /// Lays bones over a garment that is bound to a character and lets it hang on them. Returns how many there are.
  @discardableResult
  nonisolated func hang(_ path: String,
                        on stage: UsdStage,
                        time: Double) throws(Kraken.Cloth.HangRefusal) -> Int
  {
    guard let character = Kraken.Animation.character(stage, at: path),
          let rig = Kraken.Posing.rig(stage, character: character) else { throw .noCharacter }

    let laid = try lay(path,
                       on: stage,
                       rig: rig,
                       time: time)
    let places = places(laid)

    var bones = Rigging.Bones(rig)
    let skeleton = stage.GetPrimAtPath(Sdf.Path(rig.skeleton))
    let old = Set((skeleton.akari.cloth.bones ?? Vt.TokenArray()).map(\.string))
    bones.remove(Set(bones.names.indices.filter { old.contains(bones.label($0)) }))

    // the weights are read once the old bones are gone, so none of them is left in
    Rigging.apply(bones,
                  to: rig,
                  character: character,
                  stage)
    guard let bare = Kraken.Posing.rig(stage, character: character),
          let held = Rigging.weights(stage.GetPrimAtPath(Sdf.Path(path)), names: bare.names),
          held.count == laid.points.count else { throw .notBound }

    let hung = grow(places,
                    laid,
                    held,
                    on: bare,
                    named: path.split(separator: "/").last.map(String.init) ?? "Cloth")
    Rigging.apply(hung.bones,
                  to: bare,
                  character: character,
                  stage)
    write(hung,
          weights: weights(laid, held, hung.joints),
          to: path,
          skeleton: rig.skeleton,
          on: stage)
    return hung.joints.count
  }

  // MARK: reading

  private nonisolated func lay(_ path: String,
                               on stage: UsdStage,
                               rig: Kraken.Posing.Rig,
                               time: Double) throws(Kraken.Cloth.HangRefusal) -> Kraken.Cloth.Laid
  {
    guard let prim = Kraken.SceneEdit.prim(stage, path), Rigging.isBound(prim) else { throw .notBound }
    guard let shape = Rigging.shape(stage,
                                    mesh: path,
                                    rig: rig,
                                    time: time) else { throw .notBound }

    let pins = Set((prim.akari.cloth.pins as Akari.PointNumbers?)?.numbers ?? [])
    guard !pins.isEmpty, pins.count < shape.points.count else { throw .noPins }

    let points = shape.points.map { SIMD3<Double>($0) }
    guard let map = Self.map(stage, path, shape) else { throw .noMap }

    let steps = Self.steps(from: pins, points, shape)
    let meters = Kraken.Cloth.meters(stage)
    let freedom = steps.map { Self.eased($0 * meters / max(ease, 1e-6)) }

    var laid = Kraken.Cloth.Laid(points: points,
                                 map: map,
                                 freedom: freedom)
    let loose = points.indices.filter { !pins.contains($0) }.map { map[$0] }
    laid.low = loose.reduce(loose[0], pointwiseMin)
    laid.high = loose.reduce(loose[0], pointwiseMax)
    guard all((laid.high - laid.low) .> 1e-6) else { throw .noMap }

    return laid
  }

  /// Returns where each point lies on the flat cloth, or nil when the garment has no map.
  private nonisolated static func map(_ stage: UsdStage,
                                      _ path: String,
                                      _ shape: Kraken.Rigging.Shape) -> [SIMD2<Double>]?
  {
    guard let source = try? Kraken.Decimate.read(stage, path),
          source.input.uvs.count == shape.indices.count else { return nil }

    var map = [SIMD2<Double>](repeating: .zero, count: shape.points.count)
    for (corner, point) in shape.indices.enumerated()
    {
      map[Int(point)] = SIMD2<Double>(source.input.uvs[corner])
    }
    return map
  }

  /// Returns how far each point is from the nearest pin, along the edges of the cloth. A loose thread is far from all.
  private nonisolated static func steps(from pins: Set<Int>,
                                        _ points: [SIMD3<Double>],
                                        _ shape: Kraken.Rigging.Shape) -> [Double]
  {
    var beside = [[Int32]](repeating: [], count: points.count)
    var first = 0
    for count in shape.counts.map(Int.init)
    {
      let face = shape.indices[first ..< first + count]
      first += count
      for (a, b) in zip(face, Array(face.dropFirst()) + face.prefix(1))
      {
        beside[Int(a)].append(b)
        beside[Int(b)].append(a)
      }
    }

    var away = [Double](repeating: .infinity, count: points.count)
    var heap = Kraken.Remesh.Heap()
    for pin in pins where points.indices.contains(pin)
    {
      away[pin] = 0
      heap.push(0, Int32(pin))
    }
    while let (_, next) = heap.pop()
    {
      let p = Int(next)
      for near in beside[p].map(Int.init)
      {
        let step = away[p] + Akari.Math.distance(points[p], points[near])
        guard step < away[near] - 1e-9 else { continue }

        away[near] = step
        heap.push(Float(step), Int32(near))
      }
    }
    return away
  }

  private nonisolated static func eased(_ x: Double) -> Double
  {
    let t = min(max(x, 0), 1)
    return t * t * (3 - 2 * t)
  }

  // MARK: bones

  /// The bones of a garment, once they are on the skeleton.
  private struct Hung
  {
    var bones: Kraken.Rigging.Bones
    /// The joint of each bone, a row at a time from where the garment is held.
    var joints: [Int]
  }

  /// Returns where the flat cloth has a bone, counted from where the garment is held.
  private nonisolated func spot(_ column: Int,
                                _ row: Int,
                                _ laid: Kraken.Cloth.Laid) -> SIMD2<Double>
  {
    let share = SIMD2(Double(column) / Double(columns - 1), 1 - Double(row) / Double(rows - 1))
    return laid.low + (laid.high - laid.low) * share
  }

  /// Returns where each bone goes in the skeleton. Where the hem is torn away, a column carries on the way it hung.
  private nonisolated func places(_ laid: Kraken.Cloth.Laid) -> [SIMD3<Double>]
  {
    let cell = (laid.high - laid.low) / SIMD2(Double(columns - 1), Double(rows - 1))
    var places: [SIMD3<Double>] = []

    for row in 0 ..< rows
    {
      for column in 0 ..< columns
      {
        let near = Self.nearest(to: spot(column, row, laid),
                                in: laid.map,
                                cell: cell)
        if near[0].away > 0.25, row > 1
        {
          let above = places[places.count - columns]
          places.append(above * 2 - places[places.count - columns * 2])
          continue
        }

        let shares = near.map { 1 / ($0.away + 1e-6) }
        let sum = zip(near, shares).reduce(SIMD3<Double>.zero) { $0 + laid.points[$1.0.point] * $1.1 }
        places.append(sum / shares.reduce(0, +))
      }
    }
    return places
  }

  /// Returns the four points of the flat cloth nearest to a spot, with their squared distances in cells.
  private nonisolated static func nearest(to spot: SIMD2<Double>,
                                          in map: [SIMD2<Double>],
                                          cell: SIMD2<Double>) -> [(point: Int, away: Double)]
  {
    var near: [(point: Int, away: Double)] = []
    for (point, place) in map.enumerated()
    {
      let away = Akari.Math.lengthSquared((place - spot) / cell)
      guard near.count < 4 || away < near[3].away else { continue }

      let place = near.firstIndex { away < $0.away } ?? near.count
      near.insert((point, away), at: place)
      if near.count > 4 { near.removeLast() }
    }
    return near
  }

  /// Adds the bones. Each column hangs from the joint that carries most of the cloth where that column is held.
  private nonisolated func grow(_ places: [SIMD3<Double>],
                                _ laid: Kraken.Cloth.Laid,
                                _ held: Kraken.SkinWeights,
                                on rig: Kraken.Posing.Rig,
                                named name: String) -> Hung
  {
    var bones = Kraken.Rigging.Bones(rig)
    let holders = laid.points.indices.filter { laid.freedom[$0] < 0.5 }
    let parents = places.prefix(columns).map
    { place -> Int in
      func away(_ point: Int) -> Double
      {
        Akari.Math.distanceSquared(laid.points[point], place)
      }

      let holder = holders.min { away($0) < away($1) }
      return holder.flatMap { held.shares($0).max { $0.weight < $1.weight }?.joint } ?? 0
    }

    let joints = places.enumerated().map
    { i, place in
      bones.add(under: parents[i % columns],
                at: place,
                named: "\(name)\(i % columns)_\(i / columns)")
    }
    return Hung(bones: bones, joints: joints)
  }

  /// Returns the weights that go from the body to the bones of the cloth as it gets further from its pins.
  private nonisolated func weights(_ laid: Kraken.Cloth.Laid,
                                   _ held: Kraken.SkinWeights,
                                   _ joints: [Int]) -> Kraken.SkinWeights
  {
    let last = SIMD2(Double(columns - 1), Double(rows - 1))
    return Kraken.SkinWeights(points: laid.points.indices.map
    { point in
      let free = laid.freedom[point]
      let share = (laid.map[point] - laid.low) / (laid.high - laid.low)
      let at = (SIMD2(share.x, 1 - share.y) * last).clamped(lowerBound: .zero, upperBound: last)
      let cell = pointwiseMin(at.rounded(.down), last - 1)
      let part = at - cell
      let first = Int(cell.y) * columns + Int(cell.x)

      let near = [
        (joints[first], (1 - part.x) * (1 - part.y)),
        (joints[first + 1], part.x * (1 - part.y)),
        (joints[first + columns], (1 - part.x) * part.y),
        (joints[first + columns + 1], part.x * part.y),
      ]
      let body = held.shares(point)
        .sorted { $0.weight > $1.weight }
        .prefix(4)
        .map { (joint: $0.joint, weight: $0.weight * Float(1 - free)) }
      return body + near.map { (joint: $0.0, weight: Float($0.1 * free)) }
    })
  }

  private nonisolated func write(_ hung: Hung,
                                 weights: Kraken.SkinWeights,
                                 to path: String,
                                 skeleton: String,
                                 on stage: UsdStage)
  {
    Kraken.Authoring.inDepartment(stage, for: Sdf.Path(path))
    {
      Kraken.Rigging.write(weights,
                           to: stage.GetPrimAtPath(Sdf.Path(path)),
                           names: hung.bones.names)
    }
    Kraken.Authoring.inDepartment(stage, for: Sdf.Path(skeleton))
    {
      let cloth = stage.GetPrimAtPath(Sdf.Path(skeleton)).akari.cloth
      cloth.bones = Vt.TokenArray(hung.joints.map { Tf.Token(hung.bones.label($0)) })
      cloth.columns = Int32(columns)
      cloth.garment = [Sdf.Path(path)]
    }
  }
}

// MARK: the panel

extension Kraken.Cloth.Session
{
  /// Lets a garment that was kept swing with the character it is bound to, as one undo step.
  func hang(_ path: String) async throws(Kraken.Cloth.HangRefusal)
  {
    guard let layout else { return }

    if running { keep() }
    let time = layout.hydra.currentTimeCode
    let hanging = hanging

    layout.checkpoint("Hang Garment")
    let done = await onStage(layout)
    { stage in
      Result
      { () throws(Kraken.Cloth.HangRefusal) in
        try hanging.hang(path,
                         on: stage,
                         time: time)
      }
    }
    layout.primsChanged()
    layout.keyframes.changed(reload: false)
    layout.posing.reload()
    layout.refresh()

    do
    {
      layout.status = try "hung the garment on \(done.get()) bones"
    }
    catch
    {
      layout.status = error.why
      throw error
    }
  }
}
