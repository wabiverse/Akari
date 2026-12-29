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
import LabAvatar

extension Kraken
{
  /// Meshes as cloth: how one drapes, what it rests on and the plain garments a new one is cut from. Everything in here
  /// is measured in meters in the world.
  enum Cloth
  {
    typealias Pose = Posing.Pose
    typealias Matrix = Pose.Matrix

    /// How a garment drapes.
    struct Settings: Equatable
    {
      var fabric = Preset.cotton.fabric
      /// How hard it is pulled down, where 1 is as on earth.
      var gravity = 1.0
      /// How hard the wind pushes it, in meters per second squared.
      var wind = 0.0
      /// Where the wind blows to, in degrees around the up axis.
      var windTurn = 0.0
      /// How much the wind comes and goes and turns, from 0 to 1.
      var gusts = 0.0
    }

    /// A character's pose while it is posed by hand, which the stage doesn't hold yet.
    struct Stance
    {
      var skeleton: String
      var jointToSkeleton: [Matrix]
    }

    /// Why a mesh can't drape.
    enum Refusal: Error
    {
      case notMesh
      case bound
      case nothingToWear

      nonisolated var why: String
      {
        switch self
        {
          case .notMesh: "pick a mesh to make cloth of"
          case .bound: "this mesh follows a skeleton, unbind it before it drapes"
          case .nothingToWear: "select the mesh or character it goes on first"
        }
      }
    }
  }
}

// MARK: fabrics

extension Kraken.Cloth
{
  /// The fabrics a garment can be made of.
  enum Preset: String, CaseIterable
  {
    case cotton = "Cotton"
    case linen = "Linen"
    case wool = "Wool"
    case silk = "Silk"
    case leather = "Leather"

    nonisolated var fabric: KawaiiCloth.Fabric
    {
      switch self
      {
        case .cotton: .init(stretch: 0.06, fold: 0.75, damping: 0.03, friction: 0.45, thickness: 0.005)
        case .linen: .init(stretch: 0.03, fold: 0.6, damping: 0.03, friction: 0.5, thickness: 0.005)
        case .wool: .init(stretch: 0.1, fold: 0.45, damping: 0.06, friction: 0.65, thickness: 0.009)
        case .silk: .init(stretch: 0.04, fold: 0.97, damping: 0.015, friction: 0.15, thickness: 0.003)
        case .leather: .init(stretch: 0.02, fold: 0.15, damping: 0.08, friction: 0.55, thickness: 0.007)
      }
    }
  }
}

extension Kraken.Cloth.Settings
{
  /// Makes the garment of another fabric, in the size it is cut.
  mutating func wear(_ preset: Kraken.Cloth.Preset)
  {
    let size = fabric.size
    fabric = preset.fabric
    fabric.size = size
  }

  /// The preset the fabric matches, whatever size it is cut.
  var preset: Kraken.Cloth.Preset?
  {
    var plain = fabric
    plain.size = 1
    return Kraken.Cloth.Preset.allCases.first { $0.fabric == plain }
  }

  /// The settings kept on a mesh, or the standard ones for any it doesn't have.
  nonisolated init(of prim: UsdPrim)
  {
    self.init()
    let kept = prim.akari.cloth

    fabric.stretch = kept.stretch ?? fabric.stretch
    fabric.fold = kept.fold ?? fabric.fold
    fabric.damping = kept.damping ?? fabric.damping
    fabric.shape = kept.shape ?? fabric.shape
    fabric.friction = kept.friction ?? fabric.friction
    fabric.thickness = kept.thickness ?? fabric.thickness
    fabric.size = kept.size ?? fabric.size

    gravity = kept.gravity ?? gravity
    wind = kept.wind ?? wind
    windTurn = kept.windTurn ?? windTurn
    gusts = kept.gusts ?? gusts
  }

  /// Writes the settings on a mesh, wherever the stage is being edited.
  nonisolated func write(on prim: UsdPrim)
  {
    let kept = prim.akari.cloth

    kept.stretch = fabric.stretch
    kept.fold = fabric.fold
    kept.damping = fabric.damping
    kept.shape = fabric.shape
    kept.friction = fabric.friction
    kept.thickness = fabric.thickness
    kept.size = fabric.size

    kept.gravity = gravity
    kept.wind = wind
    kept.windTurn = windTurn
    kept.gusts = gusts
  }

  /// Every setting that can be keyed, by the name its attribute has on the mesh.
  nonisolated static var names: [String: WritableKeyPath<Self, Double>]
  {
    [
      "stretch": \.fabric.stretch,
      "fold": \.fabric.fold,
      "damping": \.fabric.damping,
      "shape": \.fabric.shape,
      "friction": \.fabric.friction,
      "thickness": \.fabric.thickness,
      "size": \.fabric.size,
      "gravity": \.gravity,
      "wind": \.wind,
      "windTurn": \.windTurn,
      "gusts": \.gusts,
    ]
  }

  nonisolated static func attribute(_ name: String) -> Tf.Token
  {
    Tf.Token("akari:cloth:" + name)
  }

  /// Takes the settings that are animated from the mesh as they are on a frame, and returns which ones those are.
  @discardableResult
  nonisolated mutating func follow(_ prim: UsdPrim,
                                   at frame: Double) -> [String: Kraken.KeyState]
  {
    var states: [String: Kraken.KeyState] = [:]
    for (name, key) in Self.names
    {
      guard let attribute = prim.attribute(named: Self.attribute(name)) else { continue }

      let state = Kraken.Nodes.$readingFrame.withValue(frame) { Kraken.Nodes.keyState(attribute) }
      var value = 0.0
      guard state != .none, attribute.Get(&value, Pixar.UsdTimeCode(frame)) else { continue }

      self[keyPath: key] = value
      states[name] = state
    }
    return states
  }

  /// What the wind pushes with at a moment, with y up. The same moment always blows the same way, so a shot can be
  /// recorded again.
  nonisolated func push(at seconds: Double) -> SIMD3<Double>
  {
    let swell = 0.25 * sin(seconds * 0.9 + 1) + 0.2 * sin(seconds * 2.3 + 2) + 0.15 * sin(seconds * 5.1)
    let veer = 28 * sin(seconds * 2.6) + 18 * sin(seconds * 5.9 + 1.3) + 12 * sin(seconds * 10.7 + 0.4)
    let rise = 0.18 + 0.2 * sin(seconds * 3.7)

    let strength = wind * (1 + gusts * swell)
    let turn = (windTurn + gusts * veer) * .pi / 180
    return SIMD3(sin(turn), gusts * rise, cos(turn)) * strength
  }
}

// MARK: space

extension Kraken.Cloth
{
  /// Returns a matrix scaled evenly.
  nonisolated static func scaled(_ matrix: Matrix,
                                 by scale: Double) -> Matrix
  {
    Pose.multiply(matrix, Matrix(scale,
                                 0,
                                 0,
                                 0,
                                 0,
                                 scale,
                                 0,
                                 0,
                                 0,
                                 0,
                                 scale,
                                 0,
                                 0,
                                 0,
                                 0,
                                 1))
  }

  nonisolated static func meters(_ stage: UsdStage) -> Double
  {
    let meters = UsdGeom.getMetersPerUnit(for: stage)
    return meters > 0 ? meters : 1
  }

  nonisolated static func triples(_ flat: [Float]) -> [SIMD3<Float>]
  {
    stride(from: 0,
           to: flat.count - 2,
           by: 3).map { SIMD3(flat[$0], flat[$0 + 1], flat[$0 + 2]) }
  }

  nonisolated static func flat(_ points: [SIMD3<Float>]) -> [Float]
  {
    points.flatMap
    {
      [
        $0.x,
        $0.y,
        $0.z,
      ]
    }
  }
}
