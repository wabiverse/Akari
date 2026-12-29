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

/// A prim to build, with its children and what to do once it is made.
public struct Node: CustomStringConvertible
{
  /// Describes what the node builds, which the console prints for a node.
  let label: String
  let make: (Prim?) -> Prim?
  var children: [Node] = []
  var after: [(Prim) -> Void] = []
  /// What runs once every other step is done, whatever order they were added in.
  var last: [(Prim) -> Void] = []

  init(_ what: String,
       make: @escaping (Prim?) -> Prim?,
       children: [Node] = [])
  {
    let count = children.count
    let holds = count == 0 ? "" : " with \(count) \(count == 1 ? "child" : "children")"
    label = "\(what)\(holds), scene.build { … } makes it"
    self.make = make
    self.children = children
  }

  public var description: String
  {
    label
  }

  /// Builds this node and its children.
  @discardableResult
  func build(in parent: Prim?) -> Prim?
  {
    let prim = make(parent)
    for child in children
    {
      child.build(in: prim ?? parent)
    }
    if let prim
    {
      for body in after + last
      {
        body(prim)
      }
    }
    return prim
  }

  /// Runs body once the node is built.
  public func then(_ body: @escaping (Prim) -> Void) -> Node
  {
    var next = self
    next.after.append(body)
    return next
  }

  /// Binds a material by name.
  public func material(_ name: String) -> Node
  {
    then
    { prim in
      guard let material = scene.material(named: name) else { Connection.die("no material named \(name)") }
      prim.material = material
    }
  }

  /// Edits the mesh once it is built.
  public func edit(_ body: @escaping (EditMesh) -> Void) -> Node
  {
    then
    { prim in
      guard let mesh = prim as? Mesh else { Connection.die("\(prim.path) isn't a mesh to edit") }
      mesh.edit(body)
    }
  }

  /// Subdivides the mesh as it renders, with catmull clark by default, holding edges sharper than `angle` degrees hard.
  public func subdivision(_ scheme: Subdivision = .catmullClark,
                          creasing angle: Double? = nil) -> Node
  {
    var next = then
    { prim in
      guard let mesh = prim as? Mesh else { Connection.die("\(prim.path) isn't a mesh to subdivide") }
      mesh.subdivision(scheme)
    }

    if let angle
    {
      next.last.append
      { prim in
        (prim as? Mesh)?.edit
        { mesh in
          mesh.selectSharp(angle: angle)
          if !mesh.selectedVerts.isEmpty { mesh.crease(1) }
          mesh.deselectAll()
        }
      }
    }

    return next
  }

  public func transform(location: Vec3? = nil,
                        rotation: Vec3? = nil,
                        scale: Vec3? = nil) -> Node
  {
    then { $0.transform(location: location, rotation: rotation, scale: scale) }
  }

  public func set(_ attribute: String,
                  _ value: Value) -> Node
  {
    then { $0[attribute] = value }
  }
}

/// How a material looks.
public struct Look
{
  let apply: (Material) -> Void

  public init(_ apply: @escaping (Material) -> Void)
  {
    self.apply = apply
  }

  public static func metal(_ color: Vec3,
                           roughness: Double) -> Look
  {
    Look { $0.metal(color, roughness: roughness) }
  }

  public static func dielectric(_ color: Vec3,
                                roughness: Double) -> Look
  {
    Look { $0.dielectric(color, roughness: roughness) }
  }

  /// Glows with the color times the strength.
  public static func emissive(_ color: Vec3,
                              strength: Double,
                              opacity: Double = 1) -> Look
  {
    Look { $0.dielectric(.zero, roughness: 1).emission(color, strength: strength).opacity(opacity) }
  }
}

@resultBuilder
public enum SceneBuilder
{
  public static func buildExpression(_ node: Node) -> [Node]
  {
    [node]
  }

  public static func buildExpression(_ nodes: [Node]) -> [Node]
  {
    nodes
  }

  public static func buildBlock(_ parts: [Node]...) -> [Node]
  {
    parts.flatMap(\.self)
  }

  public static func buildOptional(_ part: [Node]?) -> [Node]
  {
    part ?? []
  }

  public static func buildEither(first: [Node]) -> [Node]
  {
    first
  }

  public static func buildEither(second: [Node]) -> [Node]
  {
    second
  }

  public static func buildArray(_ parts: [[Node]]) -> [Node]
  {
    parts.flatMap(\.self)
  }
}

public extension Scene
{
  /// Builds the nodes in order. With no parent, the tree goes inside the selected group, the same as `add`. The group
  /// is found once at the start, so the nodes at the top of the tree stay side by side even though each prim that is
  /// built becomes the selection.
  @discardableResult
  func build(in parent: Prim? = nil,
             @SceneBuilder _ content: () -> [Node]) -> [Prim]
  {
    let target = parent ?? addTarget
    return content().compactMap { $0.build(in: target) }
  }
}

/// A group.
public func Xform(_ name: String,
                  @SceneBuilder _ children: () -> [Node] = { [] }) -> Node
{
  Node("Xform \"\(name)\"",
       make: { scene.add(.empty, name, in: $0, followsSelection: false) },
       children: children())
}

/// A group with no transform.
public func Scope(_ name: String,
                  @SceneBuilder _ children: () -> [Node] = { [] }) -> Node
{
  // An empty turned into a scope.
  Node("Scope \"\(name)\"",
       make: { parent in
         let prim = scene.add(.empty,
                              name,
                              in: parent,
                              followsSelection: false)
         Connection.shared.call("retype", [
           "path": prim.path,
           "type": "Scope",
         ])
         return scene[prim.path]
       },
       children: children())
}

/// Any primitive from the shift+a menu.
public func Primitive(_ kind: Kind,
                      _ name: String,
                      at location: Vec3? = nil,
                      _ options: AddOptions = AddOptions()) -> Node
{
  Node("\(title(kind)) \"\(name)\"",
       make: { scene.add(kind, name, in: $0, at: location, options, followsSelection: false) })
}

/// Returns the builder name of a kind, so a uv sphere is called Sphere.
private func title(_ kind: Kind) -> String
{
  let name = "\(kind)"
  return kind == .uvSphere ? "Sphere" : name.prefix(1).uppercased() + name.dropFirst()
}

/// A cylinder between two heights.
public func Cylinder(_ name: String,
                     radius: Double,
                     z: ClosedRange<Double>,
                     center: (x: Double, y: Double) = (0, 0),
                     vertices: Int = 32) -> Node
{
  Primitive(.cylinder,
            name,
            at: Vec3(center.x, center.y, z.middle),
            AddOptions(radius: radius,
                       depth: z.span,
                       vertices: vertices))
}

/// A cone between two heights.
public func Cone(_ name: String,
                 radius: Double,
                 z: ClosedRange<Double>,
                 center: (x: Double, y: Double) = (0, 0),
                 vertices: Int = 32) -> Node
{
  Primitive(.cone,
            name,
            at: Vec3(center.x, center.y, z.middle),
            AddOptions(radius: radius,
                       depth: z.span,
                       vertices: vertices))
}

public func Cube(_ name: String,
                 size: Double,
                 at location: Vec3 = .zero) -> Node
{
  Primitive(.cube,
            name,
            at: location,
            AddOptions(size: size))
}

public func Sphere(_ name: String,
                   radius: Double,
                   at location: Vec3 = .zero,
                   segments: Int = 32,
                   rings: Int = 16) -> Node
{
  Primitive(.uvSphere,
            name,
            at: location,
            AddOptions(radius: radius,
                       vertices: segments,
                       rings: rings))
}

public func Plane(_ name: String,
                  size: Double,
                  at location: Vec3 = .zero) -> Node
{
  Primitive(.plane,
            name,
            at: location,
            AddOptions(size: size))
}

/// A torus with a tube this thick.
public func Torus(_ name: String,
                  radius: Double,
                  thickness: Double,
                  at location: Vec3 = .zero,
                  segments: Int = 48,
                  sides: Int = 12) -> Node
{
  Primitive(.torus,
            name,
            at: location,
            AddOptions(majorRadius: radius,
                       minorRadius: thickness / 2,
                       majorSegments: segments,
                       minorSegments: sides))
}

private func lamp(_ kind: Kind,
                  _ name: String,
                  _ location: Vec3?,
                  _ inputs: [(String, Value?)]) -> Node
{
  Node("\(title(kind)) \"\(name)\"", make: { parent in
    let light = scene.add(kind,
                          name,
                          in: parent,
                          at: location,
                          followsSelection: false)
    for (input, value) in inputs
    {
      guard let value else { continue }

      // Sizes are given in meters, and the light keeps them in the stage's own units.
      if case let .number(meters) = value,
         [
           "radius",
           "length",
           "width",
           "height",
         ].contains(input)
      {
        light["inputs:" + input] = .number(meters / max(scene.metersPerUnit, 1e-9))
      }
      else
      {
        light["inputs:" + input] = value
      }
    }
    return light
  })
}

/// A tube of light along x.
public func CylinderLight(_ name: String,
                          at location: Vec3? = nil,
                          radius: Double? = nil,
                          length: Double? = nil,
                          intensity: Double? = nil,
                          color: Vec3? = nil) -> Node
{
  lamp(.cylinderLight,
       name,
       location,
       [
         ("radius", radius.map(Value.number)),
         ("length", length.map(Value.number)),
         ("intensity", intensity.map(Value.number)),
         ("color", color.map(Value.vector)),
       ])
}

public func PointLight(_ name: String,
                       at location: Vec3? = nil,
                       radius: Double? = nil,
                       intensity: Double? = nil,
                       color: Vec3? = nil) -> Node
{
  lamp(.pointLight,
       name,
       location,
       [
         ("radius", radius.map(Value.number)),
         ("intensity", intensity.map(Value.number)),
         ("color", color.map(Value.vector)),
       ])
}

public func SunLight(_ name: String,
                     intensity: Double? = nil,
                     color: Vec3? = nil) -> Node
{
  lamp(.sunLight,
       name,
       nil,
       [
         ("intensity", intensity.map(Value.number)),
         ("color", color.map(Value.vector)),
       ])
}

public func AreaLight(_ name: String,
                      at location: Vec3? = nil,
                      width: Double? = nil,
                      height: Double? = nil,
                      intensity: Double? = nil,
                      color: Vec3? = nil) -> Node
{
  lamp(.areaLight,
       name,
       location,
       [
         ("width", width.map(Value.number)),
         ("height", height.map(Value.number)),
         ("intensity", intensity.map(Value.number)),
         ("color", color.map(Value.vector)),
       ])
}

/// A material made from a look.
public func Surface(_ name: String,
                    _ look: Look) -> Node
{
  Node("Surface \"\(name)\"", make: { parent in
    let material = scene.material(name, in: parent)
    look.apply(material)
    return material
  })
}

/// Builds inside an existing child.
public func Within(_ name: String,
                   @SceneBuilder _ children: () -> [Node]) -> Node
{
  Node("Within \"\(name)\"",
       make: { parent in
         let path = (parent?.path ?? "") + "/" + name
         guard let prim = scene[path] else { Connection.die("\(path) isn't on the stage to build within") }
         return prim
       },
       children: children())
}

/// Builds inside a variant.
public func Variant(_ set: String,
                    _ variant: String,
                    @SceneBuilder _ children: () -> [Node]) -> Node
{
  let content = children()
  return Node("Variant \"\(variant)\" of \(set)", make: { parent in
    guard let parent else { Connection.die("a Variant needs a prim to be built under") }
    parent.variantSet(set).edit(variant)
    {
      for child in content
      {
        child.build(in: parent)
      }
    }
    return nil
  })
}

/// Picks a variant.
public func SelectVariant(_ set: String,
                          _ variant: String) -> Node
{
  Node("SelectVariant \"\(variant)\" of \(set)", make: { parent in
    parent?.variantSet(set).selection = variant
    return nil
  })
}
