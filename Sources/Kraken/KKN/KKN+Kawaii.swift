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
import CxxStdlib
import Foundation
import HdAkari
import HydraKit

extension Kraken.Animation
{
  /// The joints a new chain swings from for a mesh picked in the viewport, with the first as its root and any others as
  /// strands beside it, or the reason the mesh can't swing.
  enum ChainPick
  {
    case roots([String], label: String)
    case refused(String)
  }

  /// Works out where a chain starts for a skinned mesh of the character. It picks the deepest joint that carries most
  /// of the mesh's skin weight, so that a cape skinned to the chest and its own bones starts at the cape's bones and
  /// not at the chest. Where that weight splits over a few joints side by side, like the columns of a cape or locks of
  /// hair, each of them swings as a strand of the one chain.
  nonisolated static func chainPick(_ stage: UsdStage,
                                    character: Character,
                                    mesh path: String) -> ChainPick
  {
    let mesh = stage.GetPrimAtPath(Sdf.Path(path))
    let skeleton = stage.GetPrimAtPath(Sdf.Path(character.skeleton))
    guard mesh.isValid, skeleton.isValid else { return .refused("pick a mesh of \(character.name) to swing") }
    guard path.hasPrefix(character.root + "/") else { return .refused("\(mesh.name.string) isn't part of \(character.name)") }

    let names = kawaiiStrings(skeleton, "joints")
    guard let indices = mesh.attribute(named: "primvars:skel:jointIndices"),
          let weights = mesh.attribute(named: "primvars:skel:jointWeights"),
          !names.isEmpty
    else { return .refused("\(mesh.name.string) isn't skinned to \(character.name)'s bones") }

    var index: [String: Int] = [:]
    for (i, name) in names.enumerated()
    {
      index[name] = i
    }
    let parents = names.map
    { name -> Int in
      guard let slash = name.lastIndex(of: "/") else { return -1 }

      return index[String(name[..<slash])] ?? -1
    }

    // A mesh may name its own joint order, which is mapped here onto the skeleton's.
    let own = kawaiiStrings(mesh, "skel:joints")
    let map = own.isEmpty ? Array(names.indices) : own.map { index[$0] ?? -1 }

    let joint = Array(Pixar.HdAkariArrayNumbers(indices, .nan))
    let weight = Array(Pixar.HdAkariArrayNumbers(weights, .nan))
    var held = [Double](repeating: 0, count: names.count)
    for k in 0 ..< min(joint.count, weight.count)
    {
      let local = Int(joint[k])
      guard local >= 0, local < map.count, map[local] >= 0 else { continue }

      held[map[local]] += weight[k]
    }

    // Work out what each joint and the joints below it hold. Usd skel lists parents before their children.
    var below = held
    for i in names.indices.reversed() where parents[i] >= 0
    {
      below[parents[i]] += below[i]
    }
    let total = below.indices.filter { parents[$0] < 0 }.reduce(0) { $0 + below[$1] }
    guard total > 1e-9 else { return .refused("\(mesh.name.string) isn't skinned to \(character.name)'s bones") }

    func depth(_ i: Int) -> Int
    {
      var d = 0
      var p = parents[i]
      while p >= 0
      {
        d += 1
        p = parents[p]
      }
      return d
    }

    guard let start = names.indices
      .filter({ below[$0] >= 0.5 * total })
      .max(by: { depth($0) < depth($1) })
    else { return .refused("\(mesh.name.string) isn't skinned to \(character.name)'s bones") }

    let children = names.indices.filter { parents[$0] == start }
    let heavy = children
      .filter { below[$0] >= 0.1 * total }
      .sorted { below[$0] > below[$1] }
    var roots = heavy.count >= 2 ? heavy : [start]
    roots = roots.filter { r in names.indices.contains { parents[$0] == r } }
    guard !roots.isEmpty
    else { return .refused("\(mesh.name.string) hangs from one bone with none below it, so nothing on it can swing") }

    // A joint that is already swinging stays in its own chain.
    let swinging = Set(kawaiiStrings(skeleton, "akari:kawaii:roots") + kawaiiStrings(skeleton, "akari:kawaii:strands"))
      .compactMap { name in names.firstIndex { $0 == name || $0.hasSuffix("/" + name) } }
    func inside(_ i: Int) -> Bool
    {
      var p = i
      while p >= 0
      {
        if swinging.contains(p) { return true }
        p = parents[p]
      }
      return false
    }
    guard !roots.contains(where: inside) else { return .refused("\(mesh.name.string) swings already") }

    return .roots(roots.map { names[$0] },
                  label: mesh.name.string)
  }

  /// Adds a chain to the skeleton, swinging from `roots` with the settings a new chain starts with. It is written the
  /// way the library characters carry one, so that the game swings it the same way.
  nonisolated static func addChain(_ stage: UsdStage,
                                   skeleton path: String,
                                   roots: [String],
                                   label: String,
                                   settings swing: [Double] = newChainSettings,
                                   hang: Double = 0,
                                   isLinked: Bool = true)
  {
    let skeleton = stage.GetPrimAtPath(Sdf.Path(path))
    guard skeleton.isValid, let root = roots.first else { return }

    var chains = kawaiiStrings(skeleton, "akari:kawaii:roots")
    var labels = kawaiiStrings(skeleton, "akari:kawaii:labels")
    var settings = kawaiiNumbers(skeleton, "akari:kawaii:settings")
    var strands = kawaiiStrings(skeleton, "akari:kawaii:strands")
    var owners = kawaiiNumbers(skeleton, "akari:kawaii:strandChains").map { Int32($0) }

    // Chains that come with settings missing keep the settings the reading falls back to.
    while settings.count < chains.count * 6
    {
      settings += newChainSettings
    }
    settings = Array(settings.prefix(chains.count * 6))
    labels += [String](repeating: "", count: max(chains.count - labels.count, 0))
    labels = Array(labels.prefix(chains.count))

    let chain = Int32(chains.count)
    chains.append(root)
    labels.append(label)
    settings += swing
    for strand in roots.dropFirst()
    {
      strands.append(strand)
      owners.append(chain)
    }

    writeTokens(skeleton, "akari:kawaii:roots", chains)
    writeTokens(skeleton, "akari:kawaii:labels", labels)
    writeDoubles(skeleton, "akari:kawaii:settings", settings)
    setHang(skeleton, chain: Int(chain), hang)
    if !strands.isEmpty
    {
      writeTokens(skeleton, "akari:kawaii:strands", strands)
      writeInts(skeleton, "akari:kawaii:strandChains", owners)
      setLinks(stage,
               skeleton: path,
               chain: Int(chain),
               isLinked)
    }
  }

  /// Links every strand of a chain to the strands beside it, all the way down, or takes those links away.
  nonisolated static func setLinks(_ stage: UsdStage,
                                   skeleton path: String,
                                   chain: Int,
                                   _ isLinked: Bool)
  {
    let skeleton = stage.GetPrimAtPath(Sdf.Path(path))
    guard skeleton.isValid else { return }

    // the other chains keep the links they have
    let held = kawaiiStrings(skeleton, "akari:kawaii:links")
    let holders = kawaiiNumbers(skeleton, "akari:kawaii:linkChains").map { Int($0) }
    var links: [String] = []
    var owners: [Int32] = []
    for (i, owner) in holders.enumerated() where owner != chain && i * 2 + 1 < held.count
    {
      links += held[(i * 2) ... (i * 2 + 1)]
      owners.append(Int32(owner))
    }

    if isLinked
    {
      for (a, b) in neighbors(skeleton, chain: chain)
      {
        links += [
          a,
          b,
        ]
        owners.append(Int32(chain))
      }
    }

    writeTokens(skeleton, "akari:kawaii:links", links)
    writeInts(skeleton, "akari:kawaii:linkChains", owners)
  }

  /// The joints of a chain that lie side by side on strands next to each other. Two strands are next to each other when
  /// each is one of the two nearest to the other, which holds for a flat cape and for a skirt that goes all the way round.
  private nonisolated static func neighbors(_ skeleton: UsdPrim,
                                            chain: Int) -> [(String, String)]
  {
    let names = kawaiiStrings(skeleton, "joints")
    let binds = Kraken.Posing.matrices(skeleton, "bindTransforms")
    let roots = kawaiiStrings(skeleton, "akari:kawaii:roots")
    guard binds.count == names.count, roots.indices.contains(chain) else { return [] }

    let owners = kawaiiNumbers(skeleton, "akari:kawaii:strandChains").map { Int($0) }
    let others = zip(kawaiiStrings(skeleton, "akari:kawaii:strands"), owners).filter { $0.1 == chain }.map(\.0)
    let tops = ([roots[chain]] + others).compactMap
    { top in
      names.firstIndex { $0 == top || $0.hasSuffix("/" + top) }
    }

    // each strand from its top down, following its first joint at every step
    let strands = tops.map
    { top -> [Int] in
      var strand = [top]
      while let next = names.firstIndex(where: { $0.hasPrefix(names[strand.last!] + "/") && !$0.dropFirst(names[strand.last!].count + 1).contains("/") })
      {
        strand.append(next)
      }
      return strand
    }

    let places = tops.map { Kraken.Posing.Pose.row(binds[$0], 3) }
    let nearest = places.indices.map
    { i in
      Set(places.indices.filter { $0 != i }
        .sorted { Akari.Math.length(places[$0] - places[i]) < Akari.Math.length(places[$1] - places[i]) }
        .prefix(2))
    }

    return places.indices.flatMap
    { i in
      nearest[i].filter { $0 > i && nearest[$0].contains(i) }.sorted().flatMap
      { j in
        zip(strands[i], strands[j]).map { (names[$0], names[$1]) }
      }
    }
  }

  /// Takes a chain off the skeleton along with its strands and the joints it held apart, and the chains after it move
  /// up one place.
  nonisolated static func removeChain(_ stage: UsdStage,
                                      skeleton path: String,
                                      index: Int)
  {
    let skeleton = stage.GetPrimAtPath(Sdf.Path(path))
    guard skeleton.isValid else { return }

    var chains = kawaiiStrings(skeleton, "akari:kawaii:roots")
    guard index >= 0, index < chains.count else { return }

    var labels = kawaiiStrings(skeleton, "akari:kawaii:labels")
    var settings = kawaiiNumbers(skeleton, "akari:kawaii:settings")
    chains.remove(at: index)
    if index < labels.count { labels.remove(at: index) }
    if settings.count >= (index + 1) * 6 { settings.removeSubrange((index * 6) ..< (index * 6 + 6)) }

    /// Anything that names a chain by its place in the list moves up with the chains after it.
    func renumbered(_ owners: [Double]) -> (keep: [Bool], owners: [Int32])
    {
      let keep = owners.map { Int($0) != index }
      let moved = owners.filter { Int($0) != index }.map { Int32(Int($0) > index ? Int($0) - 1 : Int($0)) }
      return (keep, moved)
    }

    let strands = kawaiiStrings(skeleton, "akari:kawaii:strands")
    let strandOwners = renumbered(kawaiiNumbers(skeleton, "akari:kawaii:strandChains"))
    let keptStrands = zip(strands, strandOwners.keep).filter(\.1).map(\.0)

    let links = kawaiiStrings(skeleton, "akari:kawaii:links")
    let linkOwners = renumbered(kawaiiNumbers(skeleton, "akari:kawaii:linkChains"))
    var keptLinks: [String] = []
    for (k, keep) in linkOwners.keep.enumerated() where keep && k * 2 + 1 < links.count
    {
      keptLinks += [
        links[k * 2],
        links[k * 2 + 1],
      ]
    }

    writeTokens(skeleton, "akari:kawaii:roots", chains)
    writeTokens(skeleton, "akari:kawaii:labels", labels)
    writeDoubles(skeleton, "akari:kawaii:settings", settings)
    var hangs = kawaiiNumbers(skeleton, "akari:kawaii:hang")
    if index < hangs.count
    {
      hangs.remove(at: index)
      writeDoubles(skeleton, "akari:kawaii:hang", hangs)
    }
    if skeleton.attribute(named: "akari:kawaii:strands") != nil
    {
      writeTokens(skeleton, "akari:kawaii:strands", keptStrands)
      writeInts(skeleton, "akari:kawaii:strandChains", strandOwners.owners)
    }
    if skeleton.attribute(named: "akari:kawaii:links") != nil
    {
      writeTokens(skeleton, "akari:kawaii:links", keptLinks)
      writeInts(skeleton, "akari:kawaii:linkChains", linkOwners.owners)
    }
    let guardOwners = renumbered(kawaiiNumbers(skeleton, "akari:kawaii:guardChains"))
    keepGuards(skeleton, guardOwners.keep, owners: guardOwners.owners)
    for name in [
      "akari:kawaii:freeChains",
      "akari:kawaii:overlays",
    ] where skeleton.attribute(named: name) != nil
    {
      writeInts(skeleton, name, renumbered(kawaiiNumbers(skeleton, name)).owners)
    }
  }

  /// Keeps some of the balls that hold chains off the body, with the chain that each of those belongs to.
  private nonisolated static func keepGuards(_ skeleton: UsdPrim,
                                             _ keep: [Bool],
                                             owners: [Int32])
  {
    let names = kawaiiStrings(skeleton, "akari:kawaii:guards")
    let spheres = Kraken.SceneEdit.vectors(kawaiiNumbers(skeleton, "akari:kawaii:guardSpheres"),
                                           as: SIMD4<Double>.self)
    guard keep.contains(false), names.count == keep.count, spheres.count == keep.count else { return }

    let kept = keep.indices.filter { keep[$0] }
    writeTokens(skeleton, "akari:kawaii:guards", kept.map { names[$0] })
    writeInts(skeleton, "akari:kawaii:guardChains", owners)
    writeDoubles(skeleton, "akari:kawaii:guardSpheres", Kraken.SceneEdit.flat(kept.map { spheres[$0] }))
  }

  /// Takes joints that were deleted out of the physics, before what is left is pointed at its new names. Without this the
  /// bone above a deleted chain would swing in its place, and the whole body with it.
  nonisolated static func dropJoints(_ stage: UsdStage,
                                     skeleton path: String,
                                     where isGone: (String) -> Bool)
  {
    let skeleton = stage.GetPrimAtPath(Sdf.Path(path))
    guard skeleton.isValid else { return }

    let roots = kawaiiStrings(skeleton, "akari:kawaii:roots")
    for index in roots.indices.reversed() where isGone(roots[index])
    {
      removeChain(stage,
                  skeleton: path,
                  index: index)
    }

    let strands = zip(kawaiiStrings(skeleton, "akari:kawaii:strands"),
                      kawaiiNumbers(skeleton, "akari:kawaii:strandChains"))
    let heldStrands = strands.filter { !isGone($0.0) }
    if strands.contains(where: { isGone($0.0) })
    {
      writeTokens(skeleton, "akari:kawaii:strands", heldStrands.map(\.0))
      writeInts(skeleton, "akari:kawaii:strandChains", heldStrands.map { Int32($0.1) })
    }

    let spans = kawaiiStrings(skeleton, "akari:kawaii:spans")
    let heldSpans = stride(from: 0,
                           to: spans.count - 1,
                           by: 2).filter { !isGone(spans[$0]) && !isGone(spans[$0 + 1]) }
    if heldSpans.count * 2 < spans.count
    {
      writeTokens(skeleton, "akari:kawaii:spans", heldSpans.flatMap
      {
        [
          spans[$0],
          spans[$0 + 1],
        ]
      })
    }

    let links = kawaiiStrings(skeleton, "akari:kawaii:links")
    let owners = kawaiiNumbers(skeleton, "akari:kawaii:linkChains")
    let heldLinks = owners.indices.filter
    { $0 * 2 + 1 < links.count && !isGone(links[$0 * 2]) && !isGone(links[$0 * 2 + 1]) }
    if heldLinks.count < owners.count
    {
      writeTokens(skeleton, "akari:kawaii:links", heldLinks.flatMap
      {
        [
          links[$0 * 2],
          links[$0 * 2 + 1],
        ]
      })
      writeInts(skeleton, "akari:kawaii:linkChains", heldLinks.map { Int32(owners[$0]) })
    }

    let keptGuards = kawaiiStrings(skeleton, "akari:kawaii:guards").map { !isGone($0) }
    let guardOwners = zip(kawaiiNumbers(skeleton, "akari:kawaii:guardChains"), keptGuards).filter(\.1).map { Int32($0.0) }
    keepGuards(skeleton, keptGuards, owners: guardOwners)
  }

  /// Writes how much of a deep lean a chain leaves out. A skeleton that never had one keeps none until it is raised.
  nonisolated static func setHang(_ skeleton: UsdPrim,
                                  chain index: Int,
                                  _ hang: Double)
  {
    var hangs = kawaiiNumbers(skeleton, "akari:kawaii:hang")
    let count = kawaiiStrings(skeleton, "akari:kawaii:roots").count
    guard index >= 0, index < count, hang > 0 || !hangs.isEmpty else { return }

    hangs = Array((hangs + [Double](repeating: 0, count: max(count - hangs.count, 0))).prefix(count))
    hangs[index] = hang
    writeDoubles(skeleton, "akari:kawaii:hang", hangs)
  }

  /// Returns how many chains the skeleton swings.
  nonisolated static func chainCount(_ stage: UsdStage,
                                     skeleton path: String) -> Int
  {
    let skeleton = stage.GetPrimAtPath(Sdf.Path(path))
    return skeleton.isValid ? kawaiiStrings(skeleton, "akari:kawaii:roots").count : 0
  }

  /// The damping, stiffness, radius, limit angle and two world dampings a chain starts with. The reading falls back to
  /// these for a chain written with none.
  nonisolated static let newChainSettings: [Double] = [
    0.1,
    0.05,
    0.03,
    0,
    0.8,
    0.8,
  ]

  private nonisolated static func kawaiiStrings(_ prim: UsdPrim,
                                                _ name: String) -> [String]
  {
    guard let attribute = prim.attribute(named: name) else { return [] }

    return Pixar.HdAkariArrayStrings(attribute).map { String($0) }
  }

  private nonisolated static func kawaiiNumbers(_ prim: UsdPrim,
                                                _ name: String) -> [Double]
  {
    prim.attribute(named: name).map { Array(Pixar.HdAkariArrayNumbers($0, .nan)) } ?? []
  }

  private nonisolated static func writeTokens(_ prim: UsdPrim,
                                              _ name: String,
                                              _ values: [String])
  {
    guard let attribute = prim.attribute(named: name)
      ?? prim.createAttribute(name: Tf.Token(name),
                              typeName: Sdf.getValueType(for: .tokenArray),
                              custom: true,
                              variability: .uniform) else { return }

    let tokens = values.map { Tf.Token($0) }
    let array: Pixar.VtTokenArray = tokens.withUnsafeBufferPointer { Overlay.vtArray($0.baseAddress, $0.count) }
    _ = attribute.Set(array, Pixar.UsdTimeCode.Default())
  }

  private nonisolated static func writeDoubles(_ prim: UsdPrim,
                                               _ name: String,
                                               _ values: [Double])
  {
    guard let attribute = prim.attribute(named: name)
      ?? prim.createAttribute(name: Tf.Token(name),
                              typeName: Sdf.getValueType(for: .doubleArray),
                              custom: true,
                              variability: .uniform) else { return }

    let array: Pixar.VtDoubleArray = values.withUnsafeBufferPointer { Overlay.vtArray($0.baseAddress, $0.count) }
    _ = attribute.Set(array, Pixar.UsdTimeCode.Default())
  }

  private nonisolated static func writeInts(_ prim: UsdPrim,
                                            _ name: String,
                                            _ values: [Int32])
  {
    guard let attribute = prim.attribute(named: name)
      ?? prim.createAttribute(name: Tf.Token(name),
                              typeName: Sdf.getValueType(for: .intArray),
                              custom: true,
                              variability: .uniform) else { return }

    _ = attribute.Set(Kraken.SceneEdit.intArray(values), Pixar.UsdTimeCode.Default())
  }
}
