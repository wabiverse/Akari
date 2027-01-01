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
import HydraKit

extension Kraken
{
  /// Node graphs, which build meshes and run game logic. A graph is a NodeGraph prim on the thing it works on, and its
  /// nodes are the Shader prims inside, so layers, references, variants and overrides all work on them.
  enum Nodes {}
}

extension Kraken.Nodes
{
  /// Whether Kraken runs a script with no window, where nobody would see a mesh catch up with its code later.
  nonisolated static let isUnattended = Kraken.parseArgs().render.background

  /// What travels along a wire.
  enum Kind: String
  {
    case geometry
    case number
    case whole
    case vector
    case color
    case flag
    case text
    /// The order things happen in, in a game graph.
    case flow
    /// Something in the game.
    case entity
    /// Two numbers, such as a place on the uvs.
    case pair
    /// A file, such as a picture.
    case file
    /// A model, by its name in the asset library or by its file.
    case model
    /// How something is shaded, in a material.
    case surface

    /// The type its attribute has in the scene.
    var type: Pixar.SdfValueTypeName
    {
      switch self
      {
        case .geometry,
             .flow: Sdf.getValueType(for: .opaque)
        case .number: Sdf.getValueType(for: .float)
        case .whole: Sdf.getValueType(for: .int)
        case .vector: Sdf.getValueType(for: .float3)
        case .color: Sdf.getValueType(for: .color3f)
        case .flag: Sdf.getValueType(for: .bool)
        case .text,
             .entity,
             .model: Sdf.getValueType(for: .string)
        case .pair: Sdf.getValueType(for: .float2)
        case .file: Sdf.getValueType(for: .asset)
        case .surface: Sdf.getValueType(for: .token)
      }
    }

    /// How many numbers one is made of that are edited side by side.
    var parts: Int
    {
      switch self
      {
        case .vector: 3
        case .pair: 2
        default: 1
      }
    }

    /// Whether a value of this kind can go where `other` is wanted.
    func fits(_ other: Kind) -> Bool
    {
      if self == other { return true }
      if self == .color && other == .pair || self == .pair && other == .color { return false }

      let numeric: Set<Kind> = [
        .number,
        .whole,
        .vector,
        .color,
        .flag,
        .pair,
      ]
      return numeric.contains(self) && numeric.contains(other)
    }
  }

  /// What a socket holds while nothing is plugged into it.
  enum Literal: Equatable, Hashable
  {
    case none
    case number(Double)
    case vector(SIMD3<Double>)
    case flag(Bool)
    case text(String)

    var number: Double
    {
      switch self
      {
        case let .number(value): value
        case let .vector(value): (value.x + value.y + value.z) / 3
        case let .flag(value): value ? 1 : 0
        case let .text(value): Double(value) ?? 0
        case .none: 0
      }
    }

    var vector: SIMD3<Double>
    {
      if case let .vector(value) = self { return value }

      return SIMD3(repeating: number)
    }

    var flag: Bool
    {
      number > 0.5
    }

    var text: String
    {
      if case let .text(value) = self { return value }

      return ""
    }
  }

  /// A place on a node that a wire plugs into.
  struct Socket: Equatable
  {
    var name: String
    var title: String
    var kind: Kind
    var fallback = Literal.none
    var range: ClosedRange<Double>?
    /// The values it can be picked from, for a text socket that is a choice.
    var options: [String] = []

    /// Whether a wire may plug into it. A choice is only ever picked.
    var isPluggable: Bool
    {
      options.isEmpty
    }
  }

  /// A kind of node: what it is called, what plugs into it and what it does.
  struct Design
  {
    enum Category: String, CaseIterable
    {
      case input = "Input"
      case surface = "Surface"
      case mesh = "Mesh"
      case shape = "Shape"
      case points = "Points"
      case instances = "Instances"
      case attribute = "Attribute"
      case color = "Color"
      case math = "Math"
      case texture = "Texture"
      case code = "Code"
      case events = "Events"
      case logic = "Logic"
      case actions = "Actions"
      case state = "State"
      case preview = "USD Preview"
    }

    /// Works out a geometry node's outputs.
    typealias Work = @Sendable (Call) throws -> [Value]

    let id: String
    let title: String
    let category: Category
    /// One plain line on what it is for.
    let summary: String
    var inputs: [Socket] = []
    var outputs: [Socket] = []
    /// Whether its result changes as time passes.
    var followsTime = false
    /// Whether it reads something else in the scene, so it has to look every time.
    var readsScene = false
    var work: Work?
    /// How it reads in Swift, for a node of a game graph.
    var phrase: Phrase?
    /// whether what follows it in a game graph happens at one moment instead of on every frame
    var isMoment = false

    /// What it goes by in the scene. A shading node keeps the name that every other renderer knows it by.
    var name: String
    {
      isShading ? id : Name.prefix + id
    }

    var isShading: Bool
    {
      id.hasPrefix("ND_") || id.hasPrefix("Usd")
    }
  }

  /// What a graph is for.
  enum Purpose: String
  {
    case geometry
    case game
    case material

    var title: String
    {
      switch self
      {
        case .geometry: "Mesh Nodes"
        case .game: "Game Logic"
        case .material: "Material Nodes"
      }
    }

    var designs: [Design]
    {
      switch self
      {
        case .geometry: Library.geometry
        case .game: Library.game
        case .material: Library.material
      }
    }
  }

  /// A number the way nodes show it, short and never with an exponent for the sizes a scene has.
  static func text(_ number: Double) -> String
  {
    String(format: abs(number) >= 1000 ? "%.0f" : "%.4g", number)
  }

  /// Something wrong with a node, in words for the person who made it.
  struct Fault: Error, Equatable
  {
    let why: String
  }
}

extension Kraken.Nodes.Socket
{
  static func geometry(_ name: String = "geometry",
                       _ title: String = "Geometry") -> Self
  {
    Self(name: name,
         title: title,
         kind: .geometry)
  }

  static func number(_ name: String,
                     _ title: String,
                     _ fallback: Double = 0,
                     in range: ClosedRange<Double>? = nil) -> Self
  {
    Self(name: name,
         title: title,
         kind: .number,
         fallback: .number(fallback),
         range: range)
  }

  static func whole(_ name: String,
                    _ title: String,
                    _ fallback: Int = 0,
                    in range: ClosedRange<Double>? = nil) -> Self
  {
    Self(name: name,
         title: title,
         kind: .whole,
         fallback: .number(Double(fallback)),
         range: range)
  }

  static func vector(_ name: String,
                     _ title: String,
                     _ fallback: SIMD3<Double> = .zero) -> Self
  {
    Self(name: name,
         title: title,
         kind: .vector,
         fallback: .vector(fallback))
  }

  static func color(_ name: String,
                    _ title: String,
                    _ fallback: SIMD3<Double> = SIMD3(0.8, 0.8, 0.8)) -> Self
  {
    Self(name: name,
         title: title,
         kind: .color,
         fallback: .vector(fallback))
  }

  static func flag(_ name: String,
                   _ title: String,
                   _ fallback: Bool = false) -> Self
  {
    Self(name: name,
         title: title,
         kind: .flag,
         fallback: .flag(fallback))
  }

  static func text(_ name: String,
                   _ title: String,
                   _ fallback: String = "") -> Self
  {
    Self(name: name,
         title: title,
         kind: .text,
         fallback: .text(fallback))
  }

  static func choice(_ name: String,
                     _ title: String,
                     _ options: [String]) -> Self
  {
    Self(name: name,
         title: title,
         kind: .text,
         fallback: .text(options.first ?? ""),
         options: options)
  }

  static func flow(_ name: String,
                   _ title: String) -> Self
  {
    Self(name: name,
         title: title,
         kind: .flow)
  }

  static func entity(_ name: String = "entity",
                     _ title: String = "Who") -> Self
  {
    Self(name: name,
         title: title,
         kind: .entity,
         fallback: .text(""))
  }

  static func model(_ name: String = "model",
                    _ title: String = "Model") -> Self
  {
    Self(name: name,
         title: title,
         kind: .model,
         fallback: .text(""))
  }
}
